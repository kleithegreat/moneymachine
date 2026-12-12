(* Pod E, E2: top-of-book imbalance versus 60 s mid direction on synthetic
   books. Pure library: no file, network or clock access. Receipt lag is
   simulated; nothing here supports a claim about real-time availability,
   real replay or trading. *)

type quote =
  { seq : int (** source sequence id; equal seq = duplicate delivery *)
  ; event_ms : int (** exchange timestamp *)
  ; receipt_ms : int option (** None = receipt missing: never known *)
  ; mid_ticks : int
  ; bid_sz : float
  ; ask_sz : float
  }

type day =
  { day_index : int
  ; start_ms : int
  ; quotes : quote list
  }

type config =
  { horizon_ms : int
  ; step_ms : int (** decision spacing; must be >= horizon_ms *)
  ; warmup_ms : int (** first decision at day start + warmup *)
  ; session_ms : int
  ; lag_ms : int (** injected receipt lag *)
  ; stale_ms : int (** max age of a feature, prior or outcome snapshot *)
  ; settle_ms : int (** outcome must be known by t + horizon + settle *)
  ; p_up_after_up : float (** prespecified lagged-direction probabilities *)
  ; p_up_after_down : float
  }

let default_config =
  { horizon_ms = 60_000
  ; step_ms = 60_000
  ; warmup_ms = 60_000
  ; session_ms = 7_200_000
  ; lag_ms = 0
  ; stale_ms = 5_000
  ; settle_ms = 5_000
  ; p_up_after_up = 0.6
  ; p_up_after_down = 0.4
  }
;;

let rules =
  [ "decisions every step_ms >= horizon_ms from day start + warmup while t + horizon <= \
     session end; label windows (t, t+h] never overlap; days are independent books"
  ; "known = max(event, receipt + lag); missing receipt = never known"
  ; "duplicates (same seq): keep the earliest-known copy; differing payloads are counted \
     as conflicts and ignored"
  ; "feature = one snapshot: latest event <= t among quotes known <= t (ties: higher \
     seq), never the latest arrival"
  ; "no such snapshot = missing_feature; age > stale_ms = stale_feature; negative or \
     zero total depth = invalid_book"
  ; "p_imbalance = bid/(bid+ask); constant = 0.5; lagged = p_up_after_up / \
     p_up_after_down / 0.5 by sign of feature mid minus the snapshot at t-h known by t; \
     absent or stale prior = 0.5, counted as lag_fallback"
  ; "outcome = latest event <= t+h known by t+h+settle; age > stale_ms = stale_outcome; \
     equal mid = unchanged (excluded)"
  ; "all three forecasts are scored on the same matched decisions"
  ; "paired Brier difference SE: cluster-robust with days as blocks"
  ]
;;

let validate c =
  let prob x = x >= 0. && x <= 1. in
  if c.horizon_ms <= 0
  then Error "horizon_ms must be positive"
  else if c.step_ms > 86_400_000 || c.lag_ms > 86_400_000
  then Error "step and injected lag must not exceed one day"
  else if c.step_ms < c.horizon_ms
  then Error "step_ms < horizon_ms: label windows would overlap"
  else if c.stale_ms < 0 || c.stale_ms >= c.horizon_ms
  then Error "stale_ms must be in [0, horizon_ms)"
  else if c.lag_ms < 0 || c.settle_ms < 0 || c.warmup_ms < 0
  then Error "lag_ms, settle_ms and warmup_ms must be nonnegative"
  else if c.session_ms < c.warmup_ms + c.horizon_ms
  then Error "session too short for one decision"
  else if not (prob c.p_up_after_up && prob c.p_up_after_down)
  then Error "lagged probabilities must be in [0, 1]"
  else Ok ()
;;

let known_ms c q = Option.map (fun r -> max q.event_ms (r + c.lag_ms)) q.receipt_ms

type prepared =
  { book : (quote * int) array (** (quote, known_ms), sorted by event, seq *)
  ; n_raw : int
  ; n_dup : int
  ; n_conflict : int
  ; n_missing_receipt : int
  ; n_out_of_order : int (** arrivals older than an earlier arrival *)
  }

let same_payload a b =
  a.event_ms = b.event_ms
  && a.mid_ticks = b.mid_ticks
  && a.bid_sz = b.bid_sz
  && a.ask_sz = b.ask_sz
;;

let prepare c d =
  let tbl = Hashtbl.create 4096 in
  let dup = ref 0
  and conflict = ref 0
  and missing = ref 0 in
  List.iter
    (fun q ->
       match known_ms c q with
       | None -> incr missing
       | Some k ->
         (match Hashtbl.find_opt tbl q.seq with
          | None -> Hashtbl.replace tbl q.seq (q, k)
          | Some (q0, k0) ->
            incr dup;
            if not (same_payload q0 q) then incr conflict;
            if k < k0 then Hashtbl.replace tbl q.seq (q, k)))
    d.quotes;
  let kept = Hashtbl.fold (fun _ v acc -> v :: acc) tbl [] in
  let book = Array.of_list kept in
  Array.sort (fun (a, _) (b, _) -> compare (a.event_ms, a.seq) (b.event_ms, b.seq)) book;
  let arrivals =
    List.sort (fun (a, ka) (b, kb) -> compare (ka, a.seq) (kb, b.seq)) kept
  in
  let ooo, _ =
    List.fold_left
      (fun (n, mx) (q, _) -> if q.event_ms < mx then n + 1, mx else n, q.event_ms)
      (0, min_int)
      arrivals
  in
  { book
  ; n_raw = List.length d.quotes
  ; n_dup = !dup
  ; n_conflict = !conflict
  ; n_missing_receipt = !missing
  ; n_out_of_order = ooo
  }
;;

(* Largest index with event <= t, or -1. *)
let last_at_or_before book t =
  let lo = ref 0
  and hi = ref (Array.length book) in
  while !lo < !hi do
    let m = (!lo + !hi) / 2 in
    if (fst book.(m)).event_ms <= t then lo := m + 1 else hi := m
  done;
  !lo - 1
;;

let lookup book ~max_event ~cutoff =
  let rec go i =
    if i < 0
    then None
    else (
      let q, k = book.(i) in
      if k <= cutoff then Some q else go (i - 1))
  in
  go (last_at_or_before book max_event)
;;

type exclusion =
  | Missing_feature
  | Stale_feature
  | Invalid_book
  | Stale_outcome
  | Unchanged

let exclusions =
  [ Missing_feature; Stale_feature; Invalid_book; Stale_outcome; Unchanged ]
;;

let exclusion_name = function
  | Missing_feature -> "missing_feature"
  | Stale_feature -> "stale_feature"
  | Invalid_book -> "invalid_book"
  | Stale_outcome -> "stale_outcome"
  | Unchanged -> "unchanged"
;;

type forecast =
  { t_ms : int
  ; feature_seq : int
  ; feature_event_ms : int
  ; mid0 : int
  ; p_imbalance : float
  ; p_lagged : float
  ; lag_fallback : bool
  }

(* Uses only quotes known by t. *)
let forecast_at c p t =
  match lookup p.book ~max_event:t ~cutoff:t with
  | None -> Error Missing_feature
  | Some q when t - q.event_ms > c.stale_ms -> Error Stale_feature
  | Some q
    when not
           (Float.is_finite (q.bid_sz +. q.ask_sz)
            && q.bid_sz >= 0.
            && q.ask_sz >= 0.
            && q.bid_sz +. q.ask_sz > 0.) -> Error Invalid_book
  | Some q ->
    let ref_t = t - c.horizon_ms in
    let p_lagged, lag_fallback =
      match lookup p.book ~max_event:ref_t ~cutoff:t with
      | Some r when ref_t - r.event_ms <= c.stale_ms ->
        if q.mid_ticks > r.mid_ticks
        then c.p_up_after_up, false
        else if q.mid_ticks < r.mid_ticks
        then c.p_up_after_down, false
        else 0.5, false
      | _ -> 0.5, true
    in
    Ok
      { t_ms = t
      ; feature_seq = q.seq
      ; feature_event_ms = q.event_ms
      ; mid0 = q.mid_ticks
      ; p_imbalance = q.bid_sz /. (q.bid_sz +. q.ask_sz)
      ; p_lagged
      ; lag_fallback
      }
;;

(* 1 if mid rose over the horizon. A feature snapshot always qualifies as a
   candidate, so an absent later quote surfaces as stale_outcome. *)
let resolve c p f =
  let th = f.t_ms + c.horizon_ms in
  match lookup p.book ~max_event:th ~cutoff:(th + c.settle_ms) with
  | None -> Error Stale_outcome
  | Some q when th - q.event_ms > c.stale_ms -> Error Stale_outcome
  | Some q when q.mid_ticks = f.mid0 -> Error Unchanged
  | Some q -> Ok (if q.mid_ticks > f.mid0 then 1 else 0)
;;

let grid c d =
  let last = d.start_ms + c.session_ms - c.horizon_ms in
  let rec go t acc = if t > last then List.rev acc else go (t + c.step_ms) (t :: acc) in
  go (d.start_ms + c.warmup_ms) []
;;

type delta =
  { mean : float
  ; se : float option
  }

(* Mean over all decisions; SE treats each day as one block. *)
let block per_day =
  let sums =
    List.filter_map
      (function
        | [] -> None
        | xs -> Some (List.length xs, List.fold_left ( +. ) 0. xs))
      per_day
  in
  let n = List.fold_left (fun a (k, _) -> a + k) 0 sums in
  let g = List.length sums in
  if n = 0
  then { mean = nan; se = None }
  else (
    let m = List.fold_left (fun a (_, s) -> a +. s) 0. sums /. float_of_int n in
    let ss =
      List.fold_left
        (fun a (k, s) ->
           let r = s -. (float_of_int k *. m) in
           a +. (r *. r))
        0.
        sums
    in
    let se =
      if g < 2
      then None
      else Some (sqrt (float_of_int g /. float_of_int (g - 1) *. ss) /. float_of_int n)
    in
    { mean = m; se })
;;

type summary =
  { n_days : int
  ; n_quotes_raw : int
  ; n_duplicates : int
  ; n_conflicting_duplicates : int
  ; n_missing_receipt : int
  ; n_out_of_order : int
  ; n_grid : int
  ; excluded : (exclusion * int) list
  ; n_matched : int
  ; n_lag_fallback : int (** among matched decisions *)
  ; brier_imbalance : float
  ; brier_constant : float
  ; brier_lagged : float
  ; imbalance_minus_constant : delta
  ; imbalance_minus_lagged : delta
  }

let brier p y =
  let e = p -. float_of_int y in
  e *. e
;;

let run c days =
  match validate c with
  | Error e -> Error e
  | Ok () ->
    let ex = Hashtbl.create 8 in
    let bump e =
      Hashtbl.replace ex e (1 + Option.value ~default:0 (Hashtbl.find_opt ex e))
    in
    let raw = ref 0
    and dup = ref 0
    and conflict = ref 0 in
    let missing = ref 0
    and ooo = ref 0
    and n_grid = ref 0
    and lagfb = ref 0 in
    let per_day =
      List.map
        (fun d ->
           let p = prepare c d in
           raw := !raw + p.n_raw;
           dup := !dup + p.n_dup;
           conflict := !conflict + p.n_conflict;
           missing := !missing + p.n_missing_receipt;
           ooo := !ooo + p.n_out_of_order;
           List.filter_map
             (fun t ->
                incr n_grid;
                match forecast_at c p t with
                | Error e ->
                  bump e;
                  None
                | Ok f ->
                  (match resolve c p f with
                   | Error e ->
                     bump e;
                     None
                   | Ok y ->
                     if f.lag_fallback then incr lagfb;
                     Some (f, y)))
             (grid c d))
        days
    in
    let all = List.concat per_day in
    let n = List.length all in
    let mean g =
      if n = 0
      then nan
      else List.fold_left (fun a (f, y) -> a +. g f y) 0. all /. float_of_int n
    in
    let bi f y = brier f.p_imbalance y
    and bc _ y = brier 0.5 y
    and bl f y = brier f.p_lagged y in
    let paired g h = block (List.map (List.map (fun (f, y) -> g f y -. h f y)) per_day) in
    Ok
      { n_days = List.length days
      ; n_quotes_raw = !raw
      ; n_duplicates = !dup
      ; n_conflicting_duplicates = !conflict
      ; n_missing_receipt = !missing
      ; n_out_of_order = !ooo
      ; n_grid = !n_grid
      ; excluded =
          List.map
            (fun e -> e, Option.value ~default:0 (Hashtbl.find_opt ex e))
            exclusions
      ; n_matched = n
      ; n_lag_fallback = !lagfb
      ; brier_imbalance = mean bi
      ; brier_constant = mean bc
      ; brier_lagged = mean bl
      ; imbalance_minus_constant = paired bi bc
      ; imbalance_minus_lagged = paired bi bl
      }
;;

(* ---- Synthetic fixtures ---- *)

type control =
  | Planted
  | Noise

type synth =
  { seed : int
  ; days : int
  ; control : control
  ; quote_ms : int
  ; p_duplicate : float
  ; p_missing_receipt : float
  ; p_late : float
  ; late_ms : int
  ; gap_ms : int (** one quote-free gap per day *)
  }

let default_synth =
  { seed = 1
  ; days = 32
  ; control = Planted
  ; quote_ms = 500
  ; p_duplicate = 0.005
  ; p_missing_receipt = 0.002
  ; p_late = 0.01
  ; late_ms = 5_000
  ; gap_ms = 180_000
  }
;;

let validate_synth c s =
  let prob x = x >= 0. && x <= 1. in
  if s.days < 1 || s.days > 1000
  then Error "days must be in [1, 1000]"
  else if s.quote_ms <= 0 || c.session_ms / s.quote_ms >= 1_000_000
  then Error "quote_ms must be positive and give < 1e6 quotes per day"
  else if not (prob s.p_duplicate && prob s.p_missing_receipt && prob s.p_late)
  then Error "synthetic probabilities must be in [0, 1]"
  else if s.late_ms < 0 || s.gap_ms < 0
  then Error "late_ms and gap_ms must be nonnegative"
  else Ok ()
;;

let base_ms = 1_577_880_000_000 (* 2020-01-01T12:00:00Z *)
let day_ms = 86_400_000

(* Hidden pressure regime (+1/-1, mean duration 2 min) drifts the mid. Under
   Planted it also tilts top sizes; under Noise sizes ignore it. The random
   stream does not depend on control, so the two are paired twins with the
   same mids, timestamps, receipts, duplicates and gaps. *)
let synthetic_day c s d =
  let rng = Random.State.make [| 0x4532; s.seed; d |] in
  let start = base_ms + (d * day_ms) in
  let n = c.session_ms / s.quote_ms in
  let span = max 1 (c.session_ms - c.warmup_ms - s.gap_ms) in
  let gap_start = start + c.warmup_ms + Random.State.int rng span in
  let regime = ref (if Random.State.bool rng then 1 else -1) in
  let mid = ref 10_000 in
  let acc = ref [] in
  for i = 0 to n - 1 do
    let ev = start + (i * s.quote_ms) in
    if Random.State.float rng 1.0 < 1.0 /. 240.0 then regime := - !regime;
    let r = float_of_int !regime in
    let u = Random.State.float rng 1.0 in
    if u < 0.3 +. (0.03 *. r) then incr mid else if u < 0.6 then decr mid;
    let a = Random.State.float rng 9.0 in
    let b = Random.State.float rng 9.0 in
    let tilt =
      match s.control with
      | Planted -> 4.0
      | Noise -> 0.0
    in
    let bid_sz = 1.0 +. a +. if r > 0. then tilt else 0. in
    let ask_sz = 1.0 +. b +. if r < 0. then tilt else 0. in
    let lat = 50 + Random.State.int rng 250 in
    let late = Random.State.float rng 1.0 < s.p_late in
    let miss = Random.State.float rng 1.0 < s.p_missing_receipt in
    let dup = Random.State.float rng 1.0 < s.p_duplicate in
    let receipt =
      if miss then None else Some (ev + lat + if late then s.late_ms else 0)
    in
    let q =
      { seq = (d * 1_000_000) + i
      ; event_ms = ev
      ; receipt_ms = receipt
      ; mid_ticks = !mid
      ; bid_sz
      ; ask_sz
      }
    in
    if not (ev >= gap_start && ev < gap_start + s.gap_ms)
    then (
      acc := q :: !acc;
      if dup
      then acc := { q with receipt_ms = Option.map (fun x -> x + 1_000) receipt } :: !acc)
  done;
  { day_index = d; start_ms = start; quotes = List.rev !acc }
;;

let synthetic c s = List.init s.days (synthetic_day c s)

(* ---- JSON ---- *)

let jf x : Yojson.Safe.t = if Float.is_finite x then `Float x else `Null

let delta_json d : Yojson.Safe.t =
  `Assoc
    [ "mean", jf d.mean
    ; ( "block_se_by_day"
      , match d.se with
        | Some s -> jf s
        | None -> `Null )
    ]
;;

let config_json c : Yojson.Safe.t =
  `Assoc
    [ "horizon_ms", `Int c.horizon_ms
    ; "step_ms", `Int c.step_ms
    ; "warmup_ms", `Int c.warmup_ms
    ; "session_ms", `Int c.session_ms
    ; "injected_receipt_lag_ms", `Int c.lag_ms
    ; "stale_ms", `Int c.stale_ms
    ; "settle_ms", `Int c.settle_ms
    ; "p_up_after_up", `Float c.p_up_after_up
    ; "p_up_after_down", `Float c.p_up_after_down
    ]
;;

let synth_json s : Yojson.Safe.t =
  `Assoc
    [ "seed", `Int s.seed
    ; "days", `Int s.days
    ; ( "control"
      , `String
          (match s.control with
           | Planted -> "planted"
           | Noise -> "noise") )
    ; "quote_ms", `Int s.quote_ms
    ; "p_duplicate", `Float s.p_duplicate
    ; "p_missing_receipt", `Float s.p_missing_receipt
    ; "p_late", `Float s.p_late
    ; "late_ms", `Int s.late_ms
    ; "gap_ms", `Int s.gap_ms
    ]
;;

(* Counts and exclusions precede scores. *)
let summary_json s : Yojson.Safe.t =
  `Assoc
    [ ( "counts"
      , `Assoc
          [ "days", `Int s.n_days
          ; "quotes_raw", `Int s.n_quotes_raw
          ; "duplicates_dropped", `Int s.n_duplicates
          ; "conflicting_duplicates", `Int s.n_conflicting_duplicates
          ; "missing_receipt", `Int s.n_missing_receipt
          ; "out_of_order_arrivals", `Int s.n_out_of_order
          ; "decision_grid", `Int s.n_grid
          ] )
    ; "exclusions", `Assoc (List.map (fun (e, k) -> exclusion_name e, `Int k) s.excluded)
    ; "matched_decisions", `Int s.n_matched
    ; "lag_fallback_among_matched", `Int s.n_lag_fallback
    ; ( "brier"
      , `Assoc
          [ "imbalance", jf s.brier_imbalance
          ; "constant_0_5", jf s.brier_constant
          ; "lagged_direction", jf s.brier_lagged
          ] )
    ; ( "paired_delta"
      , `Assoc
          [ "imbalance_minus_constant", delta_json s.imbalance_minus_constant
          ; "imbalance_minus_lagged", delta_json s.imbalance_minus_lagged
          ] )
    ]
;;

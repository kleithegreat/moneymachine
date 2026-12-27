(* Deliberately simple reference implementations of the H-1 historical IBIT machinery,
   written from the registered text (directive section 5 and Phase 2 sections 2, 3.3,
   4.1, 6, 7; audit/context/2026-12-15-astra-p2-hl-ibit-bip.md) without reading the
   production modules. They share no code or types with them: exact thresholds use Zarith
   rationals, searches are linear, and every rule is applied in the order the text states
   it. Slow on purpose; see oracle.mli. *)

(* Test-only: [mutant] names one deliberately wrong boundary, so that oracle_diff --self-test
   can show each boundary is reached by its generator and caught. Empty in normal use. *)
let mutant = ref ""
let off name = if !mutant = name then 1 else 0
let is name = !mutant = name

(* {1 Calendar} *)

let day_ms = 86_400_000
let hour_ms = 3_600_000
let minute_ms = 60_000
let floor_div a b = if a >= 0 then a / b else -((-a + b - 1) / b)

(* Proleptic Gregorian day number, counted from 1970-01-01. *)
let days_of_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = floor_div y 400 in
  let yoe = y - (era * 400) in
  let mp = (m + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146_097) + doe - 719_468
;;

(* By search, so it cannot share an error with the closed form above. *)
let civil_of_days days =
  let y = ref (1969 + floor_div days 366) in
  while days_of_civil (!y + 1) 1 1 <= days do
    incr y
  done;
  let m = ref 1 in
  while !m < 12 && days_of_civil !y (!m + 1) 1 <= days do
    incr m
  done;
  !y, !m, days - days_of_civil !y !m 1 + 1
;;

(* 0 = Sunday; 1970-01-01 was a Thursday. *)
let weekday days = (((days + 4) mod 7) + 7) mod 7

let nth_sunday y m n =
  let first = days_of_civil y m 1 in
  first + ((7 - weekday first) mod 7) + (7 * (n - 1))
;;

(* US rules since 2007: EDT from 02:00 EST on the second Sunday of March (07:00 UTC) to
   02:00 EDT on the first Sunday of November (06:00 UTC). *)
let et_offset_ms t =
  let y, _, _ = civil_of_days (floor_div t day_ms) in
  let start = (nth_sunday y 3 2 * day_ms) + (7 * hour_ms) in
  let stop = (nth_sunday y 11 1 * day_ms) + (6 * hour_ms) in
  if start <= t && t < stop then -4 * hour_ms else -5 * hour_ms
;;

let et_day t = floor_div (t + et_offset_ms t) day_ms
let et_ms_of_day t = t + et_offset_ms t - (et_day t * day_ms)

(* UTC instant of an ET wall-clock time; unambiguous away from the 2 a.m. transitions. *)
let utc_of_et day ms =
  let local = (day * day_ms) + ms in
  let edt = local + (4 * hour_ms) in
  if et_offset_ms edt = -4 * hour_ms then edt else local + (5 * hour_ms)
;;

let embargo_ms = days_of_civil 2026 11 1 * day_ms

(* Phase 2 section 4.1's table, typed from the text. *)
let closed_2026 =
  List.map (fun (m, d) -> days_of_civil 2026 m d) [ 4, 3; 5, 25; 6, 19; 7, 3; 9, 7 ]
;;

let fast_lo = days_of_civil 2026 4 3
let slow_lo = days_of_civil 2026 6 16
let archive_hi = days_of_civil 2026 11 1 (* exclusive *)

type era =
  | Fast
  | Slow

let era_of_date d =
  if d >= fast_lo && d < slow_lo
  then Some Fast
  else if d >= slow_lo && d < archive_hi
  then Some Slow
  else None
;;

(* Monday-start weeks: 1970-01-05 was a Monday. *)
let week_of_date d = floor_div (d - 4) 7
let dedup_ints l = List.sort_uniq compare l
let count p l = List.length (List.filter p l)

(* {1 Detector (directive section 5 DETECTOR; Phase 2 sections 2.1-2.3)} *)

type trade =
  { t_event : int
  ; t_receipt : int option
  ; px : float
  ; sz : float
  ; buy : bool
  ; tid : int
  }

type book =
  { b_event : int
  ; b_receipt : int option
  ; bids : (float * float) array (** best first *)
  ; asks : (float * float) array
  }

type record =
  | Trade of trade
  | Book of book

type shock =
  { decision : int
  ; trigger : int
  ; up : bool
  ; flow : Q.t (** signed F(u) *)
  ; opp0 : Q.t
  ; opp1 : Q.t
  }

type dcounts =
  { mutable stale_prior : int
  ; mutable candidates : int
  ; mutable refilled : int
  ; mutable not_aligned : int
  ; mutable expired : int (** stale first check, no check by u + 16 s, or day end *)
  ; mutable cross_day_prior : int (** fresh prior book with event time on another day *)
  ; mutable cross_day_check : int (** fresh check book with event time on another day *)
  ; mutable labelled_at : int list (** known times of retained checks, latest first *)
  ; mutable shocks : int
  ; mutable conflict : bool (** a tid seen with two contents or event times *)
  ; mutable trigger_list : (int * bool) list
    (** candidate trigger times and directions, latest first *)
  ; mutable outcomes : (int * bool * string) list
    (** (trigger, direction, how its check ended), oldest first once [detect] returns:
        "S", "R" (shadow only), "refilled" (registered only), "misaligned", "stale",
        "expired" *)
  }

(* Spec 7.2: the shadow detector uses the primary rules and differs only in the label:
   a fresh aligned check is S below 0.80 of prior opposing depth and R at or above it.
   Either label is retained and starts the 60 s shadow cooldown, from its check. *)
type policy =
  | Registered
  | Shadow

let q = Q.of_float

(* Exchange prices and sizes are decimal quantities (the spec's 0.80 boundary is
   decimal), so read each as the shortest decimal that parses back to the same float, not
   as the binary value of the float. The search tries 1, 2, ... significant digits. *)
let qd x =
  if is "binary_depth"
  then Q.of_float x
  else (
    let rec go p =
      let s = Printf.sprintf "%.*e" (p - 1) x in
      if p >= 17 || float_of_string s = x then s else go (p + 1)
    in
    let s = go 1 in
    let i = String.index s 'e' in
    let mant = String.sub s 0 i in
    let ex = String.sub s (i + 1) (String.length s - i - 1) in
    let ex =
      int_of_string (if ex.[0] = '+' then String.sub ex 1 (String.length ex - 1) else ex)
    in
    let neg = mant.[0] = '-' in
    let mant = if neg then String.sub mant 1 (String.length mant - 1) else mant in
    let digits = String.concat "" (String.split_on_char '.' mant) in
    let z = Z.of_string digits in
    let z = if neg then Z.neg z else z in
    let e = ex - (String.length digits - 1) in
    if e >= 0
    then Q.of_bigint (Z.mul z (Z.pow (Z.of_int 10) e))
    else Q.make z (Z.pow (Z.of_int 10) (-e)))
;;

let qsum = List.fold_left Q.add Q.zero
let finite_pos x = Float.is_finite x && x > 0.

let rec strictly ok = function
  | a :: (b :: _ as rest) -> ok a b && strictly ok rest
  | _ -> true
;;

(* Five valid, finite, positive, strictly ordered levels on each side, uncrossed. *)
let valid_book b =
  let side lv =
    Array.length lv >= 5
    && Array.for_all (fun (p, s) -> finite_pos p && finite_pos s) (Array.sub lv 0 5)
  in
  side b.bids
  && side b.asks
  && strictly (fun (p1, _) (p2, _) -> p1 > p2) (Array.to_list (Array.sub b.bids 0 5))
  && strictly (fun (p1, _) (p2, _) -> p1 < p2) (Array.to_list (Array.sub b.asks 0 5))
  && fst b.bids.(0) < fst b.asks.(0)
;;

let depth lv = qsum (List.init 5 (fun k -> Q.mul (qd (fst lv.(k))) (qd (snd lv.(k)))))
let known ev rc = Option.map (fun r -> max ev r) rc

(* Canonical order: known time, event time, fills before books, input position. *)
let canonical records =
  let keyed =
    records
    |> List.mapi (fun i r ->
      match r with
      | Trade t ->
        Option.map (fun k -> (k, t.t_event, 0, i), r) (known t.t_event t.t_receipt)
      | Book b ->
        Option.map (fun k -> (k, b.b_event, 1, i), r) (known b.b_event b.b_receipt))
    |> List.filter_map Fun.id
  in
  List.stable_sort (fun (a, _) (b, _) -> compare a b) keyed
  |> List.map (fun ((k, _, _, _), r) -> k, r)
;;

let window_ms = 60_000
let refill_ms = 10_000
let deadline_ms = 16_000
let stale_ms = 6_000
let cooldown_ms = 900_000
let min_usd = Q.of_int 3_000_000

type pending =
  { pu : int
  ; pup : bool
  ; pflow : Q.t
  ; popp : Q.t
  }

(* Whole-tape replay. Spec 3.1 resets the detector at UTC midnight: each UTC day of known
   time is replayed as by a fresh detector (flow, books, warm-up, cooldown, pending check),
   except that a trade identity whose event time is on the previous UTC date or later is
   still recognised as a duplicate. Returns shocks in decision order. *)
let detect ?(policy = Registered) records =
  let c =
    { stale_prior = 0
    ; candidates = 0
    ; refilled = 0
    ; not_aligned = 0
    ; expired = 0
    ; cross_day_prior = 0
    ; cross_day_check = 0
    ; labelled_at = []
    ; shocks = 0
    ; conflict = false
    ; trigger_list = []
    ; outcomes = []
    }
  in
  let seen = Hashtbl.create 64 in
  let shocks = ref [] in
  let day_of t = floor_div t day_ms in
  let run_day ordered =
    (* Deduplicate by (event time, tid), keeping the earliest-known copy. *)
    let admitted =
      List.filter
        (fun (_, r) ->
           match r with
           | Book _ -> true
           | Trade t ->
             (match Hashtbl.find_opt seen t.tid with
              | None ->
                Hashtbl.add seen t.tid t;
                true
              | Some t0 ->
                if
                  t0.t_event <> t.t_event
                  || t0.px <> t.px
                  || t0.sz <> t.sz
                  || t0.buy <> t.buy
                then c.conflict <- true;
                false))
        ordered
    in
    let times = dedup_ints (List.map fst ordered) in
    let trades =
      List.filter_map
        (function
          | k, Trade t -> Some (k, t)
          | _ -> None)
        admitted
    in
    let books =
      List.filter_map
        (function
          | k, Book b when valid_book b -> Some (k, b)
          | _ -> None)
        admitted
    in
    let pending = ref None in
    let last_shock = ref None in
    let ended p how = c.outcomes <- (p.pu, p.pup, how) :: c.outcomes in
    let resolve k =
      match !pending with
      | None -> ()
      | Some p when k > p.pu + deadline_ms - off "deadline" ->
        c.expired <- c.expired + 1;
        ended p "expired";
        pending := None
      | Some p when k >= p.pu + refill_ms ->
        (* First valid book at this known time, by event time then input order. *)
        (match List.filter (fun (k', _) -> k' = k) books with
         | [] -> ()
         | (_, b) :: _ ->
           pending := None;
           if k - b.b_event > stale_ms - off "check_age"
           then (
             c.expired <- c.expired + 1;
             ended p "stale")
           else if day_of b.b_event <> day_of p.pu || day_of k <> day_of p.pu
           then (
             c.cross_day_check <- c.cross_day_check + 1;
             ended p "cross_day")
           else if policy = Shadow
           then (
             let opp, same =
               if p.pup then depth b.asks, depth b.bids else depth b.bids, depth b.asks
             in
             if Q.lt (Q.mul (Q.of_int 2) same) (Q.mul (Q.of_int 3) opp)
             then (
               c.not_aligned <- c.not_aligned + 1;
               ended p "misaligned")
             else (
               let depleted =
                 (if is "shadow_label" then Q.leq else Q.lt)
                   (Q.mul (Q.of_int 5) opp)
                   (Q.mul (Q.of_int 4) p.popp)
               in
               ended p (if depleted then "S" else "R");
               c.shocks <- c.shocks + 1;
               last_shock := Some k;
               c.labelled_at <- k :: c.labelled_at))
           else (
             let opp, same =
               if p.pup then depth b.asks, depth b.bids else depth b.bids, depth b.asks
             in
             (* opp < 0.8 prior  <=>  5 opp < 4 prior, exactly. *)
             if
               (if is "refill" then Q.gt else Q.geq)
                 (Q.mul (Q.of_int 5) opp)
                 (Q.mul (Q.of_int 4) p.popp)
             then (
               c.refilled <- c.refilled + 1;
               ended p "refilled")
             else if
               (* (same - opp)/(same + opp) >= 0.2  <=>  2 same >= 3 opp. *)
               Q.lt (Q.mul (Q.of_int 2) same) (Q.mul (Q.of_int 3) opp)
             then (
               c.not_aligned <- c.not_aligned + 1;
               ended p "misaligned")
             else (
               c.shocks <- c.shocks + 1;
               ended p "S";
               last_shock := Some k;
               c.labelled_at <- k :: c.labelled_at;
               shocks
               := { decision = k
                  ; trigger = p.pu
                  ; up = p.pup
                  ; flow = p.pflow
                  ; opp0 = p.popp
                  ; opp1 = opp
                  }
                  :: !shocks)))
      | Some _ -> ()
    in
    let evaluate k =
      let cooling =
        match !last_shock with
        | Some d ->
          if policy = Shadow
          then k - d < 60_000 + off "shadow_cd"
          else k - d < cooldown_ms + off "cooldown"
        | None -> false
      in
      (* Spec 3.1: "Require 60 seconds of flow warm-up". Read here as 60 s since the
       replay's first known record, the start of what the detector has observed. *)
      let warm =
        match times with
        | k0 :: _ -> k - k0 >= window_ms + off "warm"
        | [] -> false
      in
      if !pending = None && (not cooling) && warm
      then (
        let f =
          qsum
            (List.filter_map
               (fun (k', t) ->
                  if k' > k - window_ms && k' <= k
                  then (
                    let v = Q.mul (qd t.px) (qd t.sz) in
                    Some (if t.buy then v else Q.neg v))
                  else None)
               trades)
        in
        if Q.geq (Q.abs f) min_usd
        then (
          let reference = k - window_ms in
          match List.rev (List.filter (fun (k', _) -> k' <= reference) books) with
          | (k0, b0) :: _ when reference - b0.b_event <= stale_ms - off "prior_age" ->
            if day_of b0.b_event <> day_of k || day_of k0 <> day_of k
            then c.cross_day_prior <- c.cross_day_prior + 1
            else (
              let up = Q.sign f > 0 in
              let opp = if up then depth b0.asks else depth b0.bids in
              if Q.geq (Q.abs f) (Q.mul (Q.of_int 16) opp)
              then (
                c.candidates <- c.candidates + 1;
                c.trigger_list <- (k, up) :: c.trigger_list;
                pending := Some { pu = k; pup = up; pflow = f; popp = opp }))
          | _ -> c.stale_prior <- c.stale_prior + 1))
    in
    List.iter
      (fun k ->
         resolve k;
         if List.exists (fun (k', _) -> k' = k) trades then evaluate k)
      times;
    match !pending with
    | Some p ->
      c.expired <- c.expired + 1;
      ended p "expired"
    | None -> ()
  in
  let ordered = canonical records in
  let days =
    dedup_ints (List.map (fun (k, _) -> if is "reset" then 0 else day_of k) ordered)
  in
  List.iter
    (fun d ->
       (* Identities with an event time before the previous UTC date are forgotten. *)
       Hashtbl.filter_map_inplace
         (fun _ t -> if is "reset" || day_of t.t_event >= d - 1 then Some t else None)
         seen;
       run_day (List.filter (fun (k, _) -> is "reset" || day_of k = d) ordered))
    days;
  c.outcomes <- List.rev c.outcomes;
  List.rev !shocks, c
;;

(* {1 Admissions (directive ADMISSIONS; Phase 2 section 2.5)} *)

type block =
  | Am
  | Pm

type refusal =
  | Not_buy
  | Outside_universe
  | Outside_blocks
  | Crosses_close
  | Block_filled

type conf =
  { cid : int
  ; dec : int
  ; buy_conf : bool
  }

let am_lo = ((9 * 60) + 35) * minute_ms
let pm_lo = ((12 * 60) + 40) * minute_ms
let pm_hi = ((15 * 60) + 45) * minute_ms
let close_ms = 16 * hour_ms
let exit_after_ms = 5_000 + (12 * minute_ms)

let block_of t =
  let m = et_ms_of_day t in
  let pm_lo = pm_lo + off "block" in
  if m >= am_lo && m < pm_lo
  then Some Am
  else if m >= pm_lo && m < pm_hi
  then Some Pm
  else None
;;

type universe_error =
  | U_duplicate of int
  | U_weekend of int
  | U_closed of int
  | U_embargoed of int

let universe_errors days =
  let rec dups seen = function
    | [] -> []
    | d :: rest ->
      if List.mem d seen then U_duplicate d :: dups seen rest else dups (d :: seen) rest
  in
  dups [] days
  @ List.concat_map
      (fun d ->
         (if weekday d = 0 || weekday d = 6 then [ U_weekend d ] else [])
         @ (if List.mem d closed_2026 then [ U_closed d ] else [])
         @ if utc_of_et d close_ms >= embargo_ms then [ U_embargoed d ] else [])
      days
;;

type admit_error =
  | A_unsorted of int
  | A_embargoed of int

let admit universe confs =
  let rec check prev = function
    | [] -> None
    | c :: rest ->
      if c.dec >= embargo_ms
      then Some (A_embargoed c.cid)
      else (
        match prev with
        | Some p when c.dec < p -> Some (A_unsorted c.cid)
        | _ -> check (Some c.dec) rest)
  in
  match check None confs with
  | Some e -> Error e
  | None ->
    let filled = ref [] in
    Ok
      (List.map
         (fun c ->
            let day = et_day c.dec in
            let fate =
              if not c.buy_conf
              then Error Not_buy
              else if not (List.mem day universe)
              then Error Outside_universe
              else (
                match block_of c.dec with
                | None -> Error Outside_blocks
                | Some b ->
                  if c.dec + exit_after_ms >= utc_of_et day close_ms
                  then Error Crosses_close
                  else if List.mem (day, b) !filled
                  then Error Block_filled
                  else (
                    filled := (day, b) :: !filled;
                    Ok (day, b)))
            in
            c, fate)
         confs)
;;

(* Inventory: candidate sessions whose UTC date is a complete fill day and book day inside
   the archival interval. *)
type inventory =
  { dates : int list
  ; fast : int
  ; slow : int
  ; weeks : int
  }

let intersect ~fill_days ~book_days ~candidates =
  let dates =
    dedup_ints candidates
    |> List.filter (fun d ->
      List.mem d fill_days && List.mem d book_days && era_of_date d <> None)
  in
  { dates
  ; fast = count (fun d -> era_of_date d = Some Fast) dates
  ; slow = count (fun d -> era_of_date d = Some Slow) dates
  ; weeks = List.length (dedup_ints (List.map week_of_date dates))
  }
;;

(* {1 Support gates (directive SOURCE SUPPORT, SLOW-ERA QUALITY; Phase 2 3.3, 7.5, 10.4)} *)

type sevent =
  { eid : int
  ; date : int
  ; m_b0 : bool
  ; m_b1 : bool
  ; m_r : bool
  }

type measurement =
  { triggers : int
  ; timely : int
  ; s_admitted : int
  ; s_j : int
  }

type endpoint =
  | E_net
  | E_baselines
  | E_replenished

type hold =
  | H_invalid_event
  | H_invalid_measurement
  | H_few_admissions
  | H_few_admission_dates
  | H_baseline_share
  | H_replenished_share
  | H_few_pairs
  | H_few_pair_dates
  | H_few_slow_pair_dates
  | H_endpoint_dates of endpoint
  | H_endpoint_weeks of endpoint
  | H_empty_slow_triggers
  | H_slow_timely
  | H_empty_slow_admissions
  | H_slow_j

let support m events =
  let ids = List.map (fun e -> e.eid) events in
  let invalid =
    List.length (dedup_ints ids) <> List.length ids
    || List.exists (fun e -> era_of_date e.date = None) events
  in
  let dates es = List.length (dedup_ints (List.map (fun e -> e.date) es)) in
  let weeks es = List.length (dedup_ints (List.map (fun e -> week_of_date e.date) es)) in
  let n = List.length events in
  let both = List.filter (fun e -> e.m_b0 && e.m_b1) events in
  let r = List.filter (fun e -> e.m_r) events in
  let nr = List.length r in
  let slow_r = List.filter (fun e -> era_of_date e.date = Some Slow) r in
  let holds =
    [ invalid, H_invalid_event
    ; ( m.triggers < 0
        || m.timely < 0
        || m.s_admitted < 0
        || m.s_j < 0
        || m.timely > m.triggers
        || m.s_j > m.s_admitted
      , H_invalid_measurement )
    ; n < 100, H_few_admissions
    ; dates events < 70, H_few_admission_dates
    ; 10 * List.length both < (7 * n) + off "share", H_baseline_share
    ; 2 * nr < n, H_replenished_share
    ; nr < 75, H_few_pairs
    ; dates r < 50, H_few_pair_dates
    ; dates slow_r < 25, H_few_slow_pair_dates
    ]
    @ List.concat_map
        (fun (ep, es) ->
           [ dates es < 50, H_endpoint_dates ep; weeks es < 20, H_endpoint_weeks ep ])
        [ E_net, events; E_baselines, both; E_replenished, r ]
    @ [ m.triggers = 0, H_empty_slow_triggers
      ; m.triggers > 0 && 2 * m.timely < m.triggers, H_slow_timely
      ; m.s_admitted = 0, H_empty_slow_admissions
      ; m.s_admitted > 0 && 4 * m.s_j < m.s_admitted, H_slow_j
      ]
  in
  List.filter_map (fun (b, h) -> if b then Some h else None) holds
;;

(* J: E(b1) >= u + 10 s, E(b1) - E(b0) >= 70 s, and a distinct valid book other than b0
   and b1 known strictly inside (u, d). *)
let strict_j ~u ~d ~e_b0 ~e_b1 ~intermediate_known =
  e_b1 >= u + 10_000
  && e_b1 - e_b0 >= 70_000
  && List.exists (fun k -> u - off "j" < k && k < d) intermediate_known
;;

(* {1 Point-in-time BTC features (Phase 2 sections 6.1-6.2)} *)

type tick =
  { tk : int
  ; tpx : float
  ; usd : float
  ; aggr : int
  }

type tape =
  { lo : int
  ; hi : int
  ; ticks : tick array (** sorted by known time *)
  }

(* Latest index with known time <= t, by binary search over the sorted array. *)
let last_at_or_before tape t =
  let a = tape.ticks in
  let rec go lo hi =
    (* invariant: a.(lo-1).tk <= t < a.(hi).tk *)
    if lo >= hi
    then lo - 1
    else (
      let mid = (lo + hi) / 2 in
      if a.(mid).tk <= t then go (mid + 1) hi else go lo mid)
  in
  go 0 (Array.length a)
;;

let price tape t =
  if t < tape.lo || t > tape.hi
  then None
  else (
    let i = last_at_or_before tape t in
    if i < 0
    then None
    else if t - tape.ticks.(i).tk <= 6_000
    then Some tape.ticks.(i).tpx
    else None)
;;

let m60 tape t =
  match price tape t, price tape (t - window_ms) with
  | Some p, Some p0 -> Some (10_000. *. log (p /. p0))
  | _ -> None
;;

let f60 tape t =
  let s = ref 0. in
  Array.iter
    (fun x ->
       if x.tk > t - window_ms && x.tk <= t then s := !s +. (float x.aggr *. x.usd))
    tape.ticks;
  !s
;;

let vol tape t =
  let ms = List.init 15 (fun k -> m60 tape (t - (window_ms * (k + 1)))) in
  if List.for_all Option.is_some ms
  then Some (sqrt (List.fold_left (fun a m -> a +. (Option.get m ** 2.)) 0. ms /. 15.))
  else None
;;

let floor1 v = Float.max v 1.

let vol_bin v =
  let _, e = Float.frexp (floor1 v) in
  e - 1
;;

(* {1 Baseline grids and policies (Phase 2 6.3, 6.4, 6.6A)} *)

type point =
  { t : int
  ; p_up : bool
  ; bin : int option
  }

let block_seconds day =
  let span lo hi =
    List.init ((hi - lo) / 1000) (fun i -> utc_of_et day lo + (i * 1000))
  in
  span am_lo pm_lo @ span pm_lo pm_hi
;;

(* Qualifying points only, ascending. *)
let grid_b0 tape day =
  List.filter_map
    (fun t ->
       match m60 tape t, vol tape t with
       | Some m, Some v when Float.abs m >= floor1 v ->
         Some { t; p_up = m > 0.; bin = Some (vol_bin v) }
       | _ -> None)
    (block_seconds day)
;;

let grid_b1 tape day =
  List.filter_map
    (fun t ->
       let f = f60 tape t in
       if Float.abs f >= 3_000_000.
       then Some { t; p_up = f > 0.; bin = Option.map vol_bin (vol tape t) }
       else None)
    (block_seconds day)
;;

(* 15-minute all-sign cooldown over qualifying points, then first buy per block. *)
let policy ~all_sign universe points =
  let last = ref None in
  let cooled =
    List.filter
      (fun p ->
         if (not all_sign) && not p.p_up
         then false
         else (
           match !last with
           | Some l when p.t - l < cooldown_ms + off "policy" -> false
           | _ ->
             last := Some p.t;
             true))
      points
  in
  match
    admit
      universe
      (List.map (fun p -> { cid = p.t; dec = p.t; buy_conf = p.p_up }) cooled)
  with
  | Error _ -> []
  | Ok fates ->
    List.filter_map (fun (c, f) -> if Result.is_ok f then Some c.dec else None) fates
;;

(* {1 Shadow cohort and matching (Phase 2 7.2, 7.3, 6.6B; directive MATCHING)} *)

type structural =
  { sid : int
  ; su : int
  ; sd : int
  ; s_up : bool
  ; sflow : float
  ; sratio : float
  ; opp_prior : (float * float) array (** opposing levels (price, size), best first *)
  ; opp_now : (float * float) array
  ; fresh : bool
  ; aligned : bool
  }

(* Replenished iff depth(opp_now) >= 0.80 depth(opp_prior), exactly on the decimals. *)
let replenished s =
  Q.geq (Q.mul (Q.of_int 5) (depth s.opp_now)) (Q.mul (Q.of_int 4) (depth s.opp_prior))
;;

type shadow_fate =
  | Retained of bool (** replenished? *)
  | Dropped_below
  | Dropped_suppressed
  | Dropped_stale
  | Dropped_misaligned

let shadow ~anchor_check structurals =
  let anchor = ref None in
  List.map
    (fun s ->
       let fate =
         if Q.lt (q s.sflow) min_usd || s.sratio < 16.
         then Dropped_below
         else (
           match !anchor with
           | Some a when s.su < a + 60_000 + off "shadow" -> Dropped_suppressed
           | _ ->
             if not s.fresh
             then Dropped_stale
             else if not s.aligned
             then Dropped_misaligned
             else (
               anchor := Some (if anchor_check then s.sd else s.su);
               Retained (replenished s)))
       in
       s, fate)
    structurals
;;

let holding_ms = exit_after_ms
let block_len_ms = pm_lo - am_lo

type feat =
  { lf : float
  ; lq : float
  ; mom : float
  ; ret : float
  ; dbin : int
  }

let features tape s =
  let sg = if s.s_up then 1. else -1. in
  match vol tape s.su, m60 tape s.su, price tape s.su, price tape s.sd, vol tape s.sd with
  | Some vu, Some mu, Some pu, Some pd, Some vd ->
    Some
      { lf = log s.sflow
      ; lq = log s.sratio
      ; mom = sg *. mu /. floor1 vu
      ; ret = 10_000. *. sg *. log (pd /. pu) /. floor1 vu
      ; dbin = vol_bin vd
      }
  | _ -> None
;;

let within_calipers sa fa sb fb =
  let two = Q.of_int 2 in
  let factor2 x y = Q.leq (q x) (Q.mul two (q y)) && Q.leq (q y) (Q.mul two (q x)) in
  factor2 sa.sflow sb.sflow
  && factor2 sa.sratio sb.sratio
  && Float.abs (fa.mom -. fb.mom) <= 1.
;;

let distance fa da fb db =
  let c = float (da - db) /. float block_len_ms in
  ((fa.lf -. fb.lf) ** 2.)
  +. ((fa.lq -. fb.lq) ** 2.)
  +. ((fa.mom -. fb.mom) ** 2.)
  +. ((fa.ret -. fb.ret) ** 2.)
  +. (c *. c)
;;

type pairing =
  | Pair of int * float (** control id (grid t or sid) and its distance *)
  | No_bin
  | No_features
  | Emptied

let overlaps a b = abs (a - b) <= holding_ms - off "overlap"

(* One ET session. [s]: admitted S events in decision order. [all_s]: whether every S
   holding interval in the session excludes a control (H-1 "no overlap with S holdings")
   or only the matched event's own. *)
let match_session ~all_s tape ~s ~b0 ~b1 ~r =
  let used_b0 = ref []
  and used_b1 = ref []
  and used_r = ref [] in
  let s_starts = List.map (fun x -> x.sd) s in
  let same_cell a b = et_day a = et_day b && block_of a = block_of b in
  let free used own t =
    let excl = if all_s then s_starts else [ own ] in
    (not (List.exists (overlaps t) excl))
    && not (List.exists (fun (_, u) -> overlaps t u) !used)
  in
  let nearest used ev sbin points =
    let cands =
      List.filter
        (fun p ->
           p.p_up = ev.s_up
           && same_cell p.t ev.sd
           && p.bin = Some sbin
           && (not (List.exists (fun (id, _) -> id = p.t) !used))
           && free used ev.sd p.t)
        points
    in
    let better a b =
      let da = abs (a.t - ev.sd)
      and db = abs (b.t - ev.sd) in
      da < db || (da = db && if is "tie" then a.t > b.t else a.t < b.t)
    in
    match cands with
    | [] -> Emptied
    | c :: rest ->
      let best = List.fold_left (fun b x -> if better x b then x else b) c rest in
      used := (best.t, best.t) :: !used;
      Pair (best.t, float (abs (best.t - ev.sd)))
  in
  List.map
    (fun ev ->
       match vol tape ev.sd with
       | None -> ev, No_bin, No_bin, No_bin
       | Some vd ->
         let sbin = vol_bin vd in
         let pb0 = nearest used_b0 ev sbin b0 in
         let pb1 = nearest used_b1 ev sbin b1 in
         let pr =
           match features tape ev with
           | None -> No_features
           | Some fs ->
             let cands =
               List.filter_map
                 (fun x ->
                    match features tape x with
                    | Some fx
                      when x.s_up = ev.s_up
                           && same_cell x.sd ev.sd
                           && fx.dbin = sbin
                           && (not (List.exists (fun (id, _) -> id = x.sid) !used_r))
                           && free used_r ev.sd x.sd
                           && within_calipers ev fs x fx ->
                      Some (x, distance fs ev.sd fx x.sd)
                    | _ -> None)
                 r
             in
             (match cands with
              | [] -> Emptied
              | c :: rest ->
                let better (a, da) (b, db) = da < db || (da = db && a.sd < b.sd) in
                let x, dist =
                  List.fold_left (fun b c -> if better c b then c else b) c rest
                in
                used_r := (x.sid, x.sd) :: !used_r;
                Pair (x.sid, dist))
         in
         ev, pb0, pb1, pr)
    s
;;

(* {1 Quote labels (PR 29)}

   Phase 2 sections 4.3-4.5, 5.1-5.5 and 5.8 with the H-1 QUOTE LABELS override. A mark at
   [x] may use only events known by [x], where known means [max(event, availability)] (or
   the event time under the exchange-time proxy) and settlement grace is zero. The latest
   known state event in documented order is the state; a correction counts from its own
   known time. A missing availability is never imputed: if letting any one such event,
   dated by [x], be known would change the mark, the mark is refused. Prices are integer
   micro-dollars; refusals are returned as the set of every rule that fails, so that this
   reference fixes no precedence among them. *)

type qquote =
  { bid : int
  ; ask : int
  ; bid_size : int option
  ; ask_size : int option
  ; firm : bool
  }

type qkind =
  | Q_quote of qquote
  | Q_withdrawal
  | Q_halt
  | Q_resume
  | Q_correction of int * qquote option

type qevent =
  { seq : int
  ; ev : int
  ; av : int option
  ; qk : qkind
  }

type qclock =
  | Receipt
  | Proxy

type qrefusal =
  | R_none_known
  | R_availability of int
  | R_withdrawn
  | R_halted
  | R_awaiting
  | R_invalidated of int
  | R_stale of int
  | R_crossed
  | R_not_firm
  | R_size_unknown of bool (** true for the ask side *)
  | R_short of bool * int

type qmark =
  { m_quote : qquote
  ; m_seq : int
  ; m_corrected : int option
  ; m_known : int (** when both the quote and any applied correction were known *)
  ; m_known_alt : int (** the applied correction's own known time, else the quote's *)
  ; m_age : int
  }

let q_stale_ms = 2_000
let q_shares = 100
let latencies = [ 500; 2_000; 5_000 ]
let horizons = [ 300_000; 720_000; 1_800_000 ]

(* Feed validation, every error in feed order (an event's own errors in the order below). *)
let q_feed_errors events =
  let rec go prev seen acc = function
    | [] -> List.rev acc
    | e :: rest ->
      let errs =
        (match prev with
         | Some p when e.seq <= p -> [ Printf.sprintf "unsorted %d" e.seq ]
         | _ -> [])
        @ (if e.ev < 0 || Option.fold ~none:false ~some:(fun a -> a < 0) e.av
           then [ Printf.sprintf "negative %d" e.seq ]
           else [])
        @ (if
             e.ev >= embargo_ms
             || Option.fold ~none:false ~some:(fun a -> a >= embargo_ms) e.av
           then [ Printf.sprintf "embargoed %d" e.seq ]
           else [])
        @
        match e.qk with
        | Q_correction (t, r) ->
          (if List.mem t seen then [] else [ Printf.sprintf "target %d->%d" e.seq t ])
          @
            (match r with
            | Some q when neg q -> [ Printf.sprintf "size %d" e.seq ]
            | _ -> [])
        | Q_quote q when neg q -> [ Printf.sprintf "size %d" e.seq ]
        | _ -> []
      in
      let seen =
        match e.qk with
        | Q_quote _ -> e.seq :: seen
        | _ -> seen
      in
      go (Some e.seq) seen (List.rev_append errs acc) rest
  and neg q =
    Option.fold ~none:false ~some:(fun n -> n < 0) q.bid_size
    || Option.fold ~none:false ~some:(fun n -> n < 0) q.ask_size
  in
  go None [] [] events
;;

(* One evaluation with a fixed knowledge rule [known : qevent -> int option]. *)
let q_eval known events ~ask x =
  let by_x =
    List.filter
      (fun e ->
         match known e with
         | Some k -> if is "q_corr_time" then e.ev <= x else k <= x - off "q_settle"
         | None -> false)
      events
  in
  let latest l =
    List.fold_left (fun b e -> if e.seq > b.seq then e else b) (List.hd l) l
  in
  let states =
    List.filter
      (fun e ->
         match e.qk with
         | Q_correction _ -> false
         | _ -> true)
      by_x
  in
  if states = []
  then Error [ R_none_known ]
  else (
    let halts =
      List.filter
        (fun e ->
           match e.qk with
           | Q_halt | Q_resume -> true
           | _ -> false)
        by_x
    in
    let halted = halts <> [] && (latest halts).qk = Q_halt && not (is "q_halt") in
    let st =
      let s = latest states in
      if is "q_resume" && s.qk = Q_resume
      then (
        match
          List.filter
            (fun e ->
               match e.qk with
               | Q_quote _ -> true
               | _ -> false)
            states
        with
        | [] -> s
        | qs -> latest qs)
      else s
    in
    let own =
      match st.qk with
      | Q_halt -> Error [ R_halted ]
      | Q_resume -> Error [ R_awaiting ]
      | Q_withdrawal -> Error [ R_withdrawn ]
      | Q_correction _ -> assert false
      | Q_quote q0 ->
        let fixes =
          List.filter
            (fun e ->
               match e.qk with
               | Q_correction (t, _) -> t = st.seq
               | _ -> false)
            by_x
        in
        let content =
          match fixes with
          | [] -> Ok (q0, None, Option.get (known st), Option.get (known st))
          | _ ->
            let c = latest fixes in
            (match c.qk with
             | Q_correction (_, None) -> Error [ R_invalidated c.seq ]
             | Q_correction (_, Some q) ->
               let kc = Option.get (known c) in
               Ok (q, Some c.seq, max (Option.get (known st)) kc, kc)
             | _ -> assert false)
        in
        (match content with
         | Error r -> Error r
         | Ok (q, corrected, k, k_alt) ->
           let age = x - st.ev in
           let size need =
             match need with
             | None -> [ R_size_unknown ask ]
             | Some n when n < q_shares - off "q_size" -> [ R_short (ask, n) ]
             | Some _ -> []
           in
           let r =
             (if age > q_stale_ms + off "q_stale" then [ R_stale age ] else [])
             @ (if if is "q_cross" then q.ask < q.bid else q.ask <= q.bid
                then [ R_crossed ]
                else [])
             @ (if q.firm then [] else [ R_not_firm ])
             @ size (if ask then q.ask_size else q.bid_size)
           in
           if r = []
           then
             Ok
               { m_quote = q
               ; m_seq = st.seq
               ; m_corrected = corrected
               ; m_known = k
               ; m_known_alt = k_alt
               ; m_age = age
               }
           else Error r)
    in
    if halted
    then (
      match own with
      | Ok _ -> Error [ R_halted ]
      | Error r -> Error (R_halted :: r))
    else own)
;;

(* The mark at [x] for a purchase ([ask]) or a sale. *)
let q_mark clock events ~ask x =
  let known e =
    match clock, e.av with
    | Proxy, _ -> Some e.ev
    | Receipt, Some a -> Some (max e.ev a)
    | Receipt, None -> None
  in
  let base = q_eval known events ~ask x in
  let hidden =
    if clock = Proxy || is "q_hidden"
    then []
    else List.filter (fun e -> e.av = None && e.ev <= x) events
  in
  let changers =
    List.filter_map
      (fun h ->
         let known' e = if e.seq = h.seq then Some e.ev else known e in
         if q_eval known' events ~ask x <> base then Some (R_availability h.seq) else None)
      hidden
  in
  match base, changers with
  | Ok m, [] -> Ok m
  | Ok _, c -> Error c
  | Error r, c -> Error (r @ c)
;;

type qcost =
  { gross : Q.t
  ; touch : Q.t
  ; spread : Q.t
  ; slip : Q.t
  ; reg : Q.t
  ; extra : Q.t
  ; net : Q.t
  }

(* Long round trip in bp of entry midpoint: buy the entry ask, sell the exit bid. *)
let q_cost ~primary ~additions (e : qquote) (x : qquote) =
  let q = Q.of_int in
  let mid a b = Q.div (Q.add (q a) (q b)) (q 2) in
  let em = mid e.bid e.ask in
  let bp v = Q.div (Q.mul (q 10_000) v) em in
  let gross = bp (Q.sub (mid x.bid x.ask) em) in
  let touch = bp (q (x.bid - e.ask)) in
  let slip = if primary then Q.add (q 4) (Q.of_ints (off "q_cost") 100) else Q.zero in
  let reg = Q.of_ints 24 100 in
  let extra = List.fold_left Q.add Q.zero additions in
  { gross
  ; touch
  ; spread = Q.sub gross touch
  ; slip
  ; reg
  ; extra
  ; net = Q.sub (Q.sub (Q.sub touch slip) reg) extra
  }
;;

type qlabel =
  | L_bad_schedule
  | L_embargoed of int
  | L_negative_addition
  | L_no_fill of qrefusal list
  | L_unresolved of qmark * qrefusal list
  | L_complete of qmark * qmark * qcost * qcost

(* The label for one decision at latency [l] and horizon [h]. *)
let q_label clock events ~additions ~d ~l ~h =
  if d < 0 || l < 0 || h < 0 || l > embargo_ms || h > embargo_ms
  then L_bad_schedule
  else if d >= embargo_ms
  then L_embargoed d
  else if d + l + h >= embargo_ms + off "q_embargo"
  then L_embargoed (d + l + h)
  else (
    match q_mark clock events ~ask:true (d + l) with
    | Error r -> L_no_fill r
    | Ok entry ->
      (match q_mark clock events ~ask:false (d + l + h) with
       | Error r -> L_unresolved (entry, r)
       | Ok exit ->
         if List.exists (fun a -> Q.lt a Q.zero) additions
         then L_negative_addition
         else
           L_complete
             ( entry
             , exit
             , q_cost ~primary:true ~additions entry.m_quote exit.m_quote
             , q_cost ~primary:false ~additions entry.m_quote exit.m_quote )))
;;

let q_opportunity = function
  | L_complete (_, _, c, _) -> Some (Some c.net)
  | L_no_fill _ -> Some (Some Q.zero)
  | L_unresolved _ -> Some None
  | L_bad_schedule | L_embargoed _ | L_negative_addition -> None
;;

(* {1 F3 stress certificate (PR 22)}

   Astra Run 1 Phase 2 sections 1.2, 2.1 and 3.1 (audit/context/2026-12-15-astra-run1-phase2-f3.md),
   in exact rationals over the decimal inputs:

   dS_j = sum_i [A_i b_i (L_i - 1)(1 + r_a) r_late + L_i (dM_i + dF_i) - dK_i] / ADV_j
   S^N_j = sum_i A_i L_i (L_i - 1) r_late / ADV_j
   J_j = 0.01 sum_i |L_i| A_i / ADV_j

   and X above Y survives every independent adverse 1%-of-AUM shock only if
   dS_X - dS_Y > J_X + J_Y. Exact equality is not survival. *)

type f3fund =
  { f_ticker : string
  ; f_lev : Q.t
  ; f_a0 : Q.t
  ; f_beta : Q.t
  ; f_dm : Q.t
  ; f_df : Q.t
  ; f_dk : Q.t
  }

type f3leg =
  { g_name : string
  ; g_adv : Q.t
  ; g_ra : Q.t
  ; g_rlate : Q.t
  ; g_funds : f3fund list
  }

let f3_scores g =
  let sum f = List.fold_left (fun a x -> Q.add a (f x)) Q.zero g.g_funds in
  let one = Q.one in
  let ds =
    sum (fun f ->
      Q.sub
        (Q.add
           (Q.mul
              (Q.mul (Q.mul f.f_a0 f.f_beta) (Q.sub f.f_lev one))
              (Q.mul (if is "f3_ra" then one else Q.add one g.g_ra) g.g_rlate))
           (Q.mul f.f_lev (Q.add f.f_dm f.f_df)))
        f.f_dk)
  in
  let naive =
    sum (fun f -> Q.mul (Q.mul f.f_a0 f.f_lev) (Q.mul (Q.sub f.f_lev one) g.g_rlate))
  in
  let j =
    Q.mul
      (Q.of_ints (1 + off "f3_radius") 100)
      (sum (fun f -> Q.mul (Q.abs f.f_lev) f.f_a0))
  in
  Q.div ds g.g_adv, Q.div naive g.g_adv, Q.div j g.g_adv
;;

(* A synthetic leg the module must refuse: no funds, a repeated ticker, or a
   non-positive ADV or net assets. *)
let f3_leg_invalid g =
  g.g_funds = []
  || Q.leq g.g_adv Q.zero
  || List.exists (fun f -> Q.leq f.f_a0 Q.zero) g.g_funds
  || List.length (List.sort_uniq compare (List.map (fun f -> f.f_ticker) g.g_funds))
     <> List.length g.g_funds
;;

type f3issue =
  | I_duplicate_leg of string
  | I_unknown_leg of string
  | I_self of string
  | I_duplicate_comparison of string * string
  | I_contradictory of string * string
  | I_blank_selector
  | I_duplicate_position of string

(* Every contract defect, as a set. *)
let f3_issues ~selector ~comparisons ~positions legs =
  let names = List.map (fun g -> g.g_name) legs in
  let dup l = List.filter (fun x -> List.length (List.filter (( = ) x) l) > 1) l in
  List.sort_uniq
    compare
    (List.map (fun n -> I_duplicate_leg n) (dup names)
     @ List.concat_map
         (fun (a, b) ->
            (if a = b then [ I_self a ] else [])
            @ List.filter_map
                (fun n -> if List.mem n names then None else Some (I_unknown_leg n))
                [ a; b ])
         comparisons
     @ List.map (fun (a, b) -> I_duplicate_comparison (a, b)) (dup comparisons)
     @ List.filter_map
         (fun (a, b) ->
            if a <> b && List.mem (b, a) comparisons
            then (
              let c = (if is "f3_contra" then max else min) (a, b) (b, a) in
              Some (I_contradictory (fst c, snd c)))
            else None)
         comparisons
     @ (if String.trim selector = "" then [ I_blank_selector ] else [])
     @
     match positions with
     | None -> []
     | Some (n, s) ->
       List.map
         (fun u -> I_duplicate_position u)
         (dup (List.map fst n) @ dup (List.map fst s)))
;;

(* Positions as a map: an underlying left out holds zero. *)
let f3_same_positions a b =
  let norm l =
    List.sort compare (List.filter (fun (_, q) -> q <> 0 || is "f3_positions") l)
  in
  norm a = norm b
;;

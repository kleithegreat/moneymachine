(* Differential checks: the production H-1 modules against the independent oracles in
   oracle.ml, on deterministic generated synthetic cases. Every mismatch is shrunk to a
   minimal case and printed. Usage: oracle_diff [--cases N] [--seed S] [--only NAME]
   [--heavy], NAME one of detector, replay, admit, support, session. The default run is
   small enough for the pod build; --heavy multiplies the case counts and adds
   full-session grid comparisons. *)

module O = Oracle
module H = Hl_flow_shock
module A = Ibit_admit
module S = Ibit_support
module M = Ibit_match

let cases = ref 1
let seed = ref 1
let only = ref ""
let heavy = ref false
let self_test = ref false
let mismatches = ref []

(* Coverage counters, printed at the end so a vacuous generator is visible. *)
let tally : (string, int) Hashtbl.t = Hashtbl.create 32

let bump ?(by = 1) k =
  Hashtbl.replace tally k (by + Option.value ~default:0 (Hashtbl.find_opt tally k))
;;

exception Found

let quiet = ref false

let report name case_seed lines =
  if !quiet then raise Found;
  mismatches := name :: !mismatches;
  Printf.printf "MISMATCH %s (seed %d)\n" name case_seed;
  List.iter (Printf.printf "  %s\n") lines
;;

(* Greedy delta debugging: drop chunks, then single elements, while [bad] still holds. *)
let shrink bad l =
  if !quiet
  then l
  else (
    let rec pass chunk l =
      if chunk = 0
      then l
      else (
        let n = List.length l in
        let rec try_at i l =
          if i >= List.length l
          then l
          else (
            let cand = List.filteri (fun j _ -> j < i || j >= i + chunk) l in
            if cand <> [] && bad cand then try_at i cand else try_at (i + chunk) l)
        in
        let l' = try_at 0 l in
        if List.length l' < n then pass chunk l' else pass (chunk / 2) l')
    in
    pass (max 1 (List.length l / 2)) l)
;;

let pick st a = a.(Random.State.int st (Array.length a))
let chance st p = Random.State.float st 1. < p
let range st lo hi = lo + Random.State.int st (hi - lo + 1)

(* {1 Detector} *)

let primary : H.config =
  { window_ms = 60_000
  ; ratio_min = 16.
  ; min_usd = 3_000_000.
  ; imbalance_min = 0.20
  ; refill_ms = 10_000
  ; refill_frac = 0.80
  ; stale_ms = 6_000
  ; cooldown_ms = 900_000
  ; lag_ms = 0
  }
;;

let to_module = function
  | O.Trade t ->
    H.Trade
      { coin = "BTC"
      ; px = t.px
      ; sz = t.sz
      ; aggressor = (if t.buy then H.Buy else H.Sell)
      ; event_ms = t.t_event
      ; receipt_ms = t.t_receipt
      ; tid = t.tid
      ; tsource = H.Archive_fills
      }
  | O.Book b ->
    let lv a = Array.map (fun (p, s) -> { H.lpx = p; lsz = s }) a in
    H.Book
      { bcoin = "BTC"
      ; bevent_ms = b.b_event
      ; breceipt_ms = b.b_receipt
      ; bids = lv b.bids
      ; asks = lv b.asks
      ; bsource = H.Archive_book
      }
;;

(* A short tape on one UTC day: books at a fast- or slow-era cadence, background fills,
   and one-minute aggressive sweeps against thin opposing depth. Values are dyadic, so
   every depth and flow sum is exact in floating point. *)
let gen_tape st =
  let day = O.days_of_civil 2026 (range st 4 10) (range st 1 28) in
  let t0 = (day * O.day_ms) + (range st 13 20 * O.hour_ms) in
  let span = range st 18 45 * O.minute_ms in
  let slow = chance st 0.5 in
  let conflicts = chance st 0.1 in
  let mid = ref 65_000. in
  let recs = ref [] in
  let add r = recs := r :: !recs in
  let delay () =
    if chance st 0.03
    then None
    else if chance st 0.06
    then Some (range st 4_000 9_000)
    else Some (range st 0 2_500)
  in
  (* Sizes in 1/32 BTC; multiples of 5/32 let a later book carry exactly 4/5 of them. *)
  let level_sizes scale =
    Array.init 5 (fun _ -> float (5 * range st 1 (4 * scale)) /. 32.)
  in
  let prev_asks = ref None
  and prev_bids = ref None in
  let tb = ref (t0 - (3 * O.minute_ms)) in
  while !tb < t0 + span + O.minute_ms do
    tb := !tb + if slow then range st 1_500 8_500 else range st 300 1_500;
    mid := !mid +. float (range st (-3) 3);
    let ask_sz, bid_sz =
      match !prev_asks, !prev_bids with
      | Some a, Some b when chance st 0.15 ->
        (* Exact replenishment boundary: one side at 4/5 of the previous book. *)
        if chance st 0.5
        then Array.map (fun s -> s *. 0.8) a, b
        else a, Array.map (fun s -> s *. 0.8) b
      | _ -> level_sizes (range st 1 6), level_sizes (range st 1 6)
    in
    prev_asks := Some ask_sz;
    prev_bids := Some bid_sz;
    let asks = Array.init 5 (fun k -> !mid +. 0.5 +. float k, ask_sz.(k)) in
    let bids = Array.init 5 (fun k -> !mid -. 0.5 -. float k, bid_sz.(k)) in
    let bids, asks =
      if chance st 0.04
      then (
        match range st 0 4 with
        | 0 -> Array.sub bids 0 4, asks
        | 1 -> bids, Array.map (fun (p, s) -> p -. 3., s) asks (* crossed *)
        | 2 ->
          let a = Array.copy asks in
          a.(2) <- fst a.(2), 0.;
          bids, a
        | 3 ->
          let b = Array.copy bids in
          b.(3) <- Float.nan, snd b.(3);
          b, asks
        | _ ->
          let b = Array.copy bids in
          let x = b.(1) in
          b.(1) <- b.(2);
          b.(2) <- x;
          b, asks)
      else bids, asks
    in
    let e = !tb - range st 0 400 in
    add
      (O.Book
         { b_event = e; b_receipt = Option.map (fun d -> e + d) (delay ()); bids; asks })
  done;
  let tid = ref 1000 in
  let fills = ref [] in
  let tf = ref t0 in
  let sweep_until = ref 0
  and sweep_buy = ref true in
  while !tf < t0 + span do
    if !tf >= !sweep_until && chance st 0.08
    then (
      sweep_until := !tf + range st 40_000 90_000;
      sweep_buy := chance st 0.6);
    let sweeping = !tf < !sweep_until in
    tf := !tf + if sweeping then range st 500 3_000 else range st 1_500 9_000;
    let e = !tf in
    let rc = Option.map (fun d -> e + min d 1_500) (delay ()) in
    for _ = 1 to range st 1 5 do
      incr tid;
      let buy = if sweeping then chance st 0.92 = !sweep_buy else chance st 0.5 in
      let sz = float (range st 1 (if sweeping then 32 else 6)) /. 8. in
      let f =
        { O.t_event = e
        ; t_receipt = rc
        ; px = !mid +. float (range st (-20) 20)
        ; sz
        ; buy
        ; tid = !tid
        }
      in
      fills := f :: !fills;
      add (O.Trade f)
    done;
    (* Exact repeat known later, or a conflicting copy. *)
    if chance st 0.03 && !fills <> []
    then (
      let f = List.nth !fills (Random.State.int st (min 10 (List.length !fills))) in
      let later = Option.map (fun r -> r + range st 1 3_000) f.t_receipt in
      if (not conflicts) || chance st 0.85
      then add (O.Trade { f with t_receipt = later })
      else add (O.Trade { f with t_receipt = later; sz = f.sz +. 0.125 }))
  done;
  (* Source order: by event time, as files are read. *)
  List.stable_sort
    (fun a b ->
       let ev = function
         | O.Trade t -> t.t_event
         | O.Book b -> b.b_event
       in
       compare (ev a) (ev b))
    (List.rev !recs)
;;

let fmt_o (s : O.shock) =
  Printf.sprintf
    "d=%d u=%d %s F=%.4f opp0=%.5f opp1=%.5f"
    s.decision
    s.trigger
    (if s.up then "+" else "-")
    (Q.to_float s.flow)
    (Q.to_float s.opp0)
    (Q.to_float s.opp1)
;;

let fmt_m (s : H.shock) =
  Printf.sprintf
    "d=%d u=%d %s F=%.4f opp0=%.5f opp1=%.5f"
    s.decision_ms
    s.trigger_ms
    (if s.sign > 0 then "+" else "-")
    s.signed_usd
    s.opp_prior_usd
    s.opp_now_usd
;;

let detector_diff records =
  let oshocks, oc = O.detect records in
  let mshocks, mt = H.detect primary (List.map to_module records) in
  let diffs = ref [] in
  let note fmt = Printf.ksprintf (fun s -> diffs := s :: !diffs) fmt in
  if oc.conflict
  then (if mt.conflicts = [] then note "oracle sees a tid conflict; module reports none")
  else (
    if mt.conflicts <> []
    then note "module reports %d conflicts; oracle none" (List.length mt.conflicts);
    let os = List.map fmt_o oshocks
    and ms = List.map fmt_m mshocks in
    if os <> ms
    then (
      note "shocks differ";
      List.iter (note "  oracle %s") os;
      List.iter (note "  module %s") ms);
    let pairs =
      [ "candidates", oc.candidates, mt.candidates
      ; "stale_prior", oc.stale_prior, mt.stale_prior
      ; "refilled", oc.refilled, mt.refilled
      ; "not_aligned", oc.not_aligned, mt.not_aligned
      ; "expired", oc.expired, mt.no_check_book + mt.pending_at_end
      ; "shocks", oc.shocks, mt.shocks
      ]
    in
    List.iter
      (fun (n, a, b) -> if a <> b then note "%s: oracle %d, module %d" n a b)
      pairs);
  List.rev !diffs
;;

let show_record t0 = function
  | O.Trade t ->
    Printf.sprintf
      "fill tid=%d ev=+%d rc=%s %s px=%.2f sz=%g"
      t.tid
      (t.t_event - t0)
      (match t.t_receipt with
       | None -> "none"
       | Some r -> Printf.sprintf "+%d" (r - t0))
      (if t.buy then "B" else "S")
      t.px
      t.sz
  | O.Book b ->
    let side a =
      String.concat
        " "
        (Array.to_list (Array.map (fun (p, s) -> Printf.sprintf "%g@%g" s p) a))
    in
    Printf.sprintf
      "book ev=+%d rc=%s bids[%s] asks[%s]"
      (b.b_event - t0)
      (match b.b_receipt with
       | None -> "none"
       | Some r -> Printf.sprintf "+%d" (r - t0))
      (side b.bids)
      (side b.asks)
;;

(* Random tapes almost never put a record on an exact boundary, so half the tapes are
   sharpened: one confirmation book is placed exactly at, or 1 ms either side of, the
   refill wait, the 16 s deadline and the 6 s check age, with opposing depth at exactly
   4/5 of the prior book's; or a second sweep lands exactly one cooldown after a shock;
   or a sweep lands exactly at the end of the 60 s warm-up. *)
let sharpen st recs =
  let shocks, c = O.detect recs in
  let known_of = function
    | O.Trade t -> O.known t.t_event t.t_receipt
    | O.Book b -> O.known b.b_event b.b_receipt
  in
  let ordered = O.canonical recs in
  let prior u =
    List.rev ordered
    |> List.find_map (function
      | k, O.Book b when k <= u - 60_000 && O.valid_book b -> Some b
      | _ -> None)
  in
  let first_known =
    match ordered with
    | (k, _) :: _ -> k
    | [] -> 0
  in
  match c.trigger_list, shocks with
  | _ when chance st 0.15 ->
    (* Warm-up edge: a new first record (a thin-ask book) and a large buy exactly
       60 s later, or 1 ms either side. *)
    let a = first_known - range st 1 5_000 in
    let t = a + 60_000 + pick st [| -1; 0; 0; 1 |] in
    let thin = Array.init 5 (fun k -> 70_000. +. float k, 1. /. 32.) in
    let deep = Array.init 5 (fun k -> 69_999. -. float k, 8.) in
    O.Book { b_event = a; b_receipt = Some a; bids = deep; asks = thin }
    :: O.Trade
         { t_event = t
         ; t_receipt = Some t
         ; px = 65_000.
         ; sz = 64.
         ; buy = true
         ; tid = 9_999_998
         }
    :: recs
  | (_ :: _ as trig), _ when chance st 0.6 ->
    let u, up = List.nth trig (Random.State.int st (List.length trig)) in
    (match prior u with
     | None -> recs
     | Some b0 ->
       let k = u + pick st [| 9_999; 10_000; 10_001; 15_999; 16_000; 16_001 |] in
       let age = pick st [| 0; 5_999; 6_000; 6_001 |] in
       let scale f = Array.map (fun (p, s) -> p, s *. f) in
       let f = pick st [| 0.8; 0.5; 1.0 |] in
       let bids, asks =
         if up
         then scale 2. b0.bids, scale f b0.asks
         else scale f b0.bids, scale 2. b0.asks
       in
       let window x =
         match known_of x with
         | Some kx -> kx >= u + 10_000 && kx <= u + 16_001
         | None -> false
       in
       List.filter
         (function
           | O.Book _ as x -> not (window x)
           | _ -> true)
         recs
       @ [ O.Book { b_event = k - age; b_receipt = Some k; bids; asks } ])
  | _, (s0 : O.shock) :: _ ->
    let t = s0.decision + 900_000 + pick st [| -1; 0; 0; 1 |] in
    let thin = Array.init 5 (fun k -> 70_000. +. float k, 1. /. 32.) in
    let deep = Array.init 5 (fun k -> 69_999. -. float k, 8.) in
    let r = t - 60_000 in
    recs
    @ [ O.Book { b_event = r; b_receipt = Some r; bids = deep; asks = thin }
      ; O.Trade
          { t_event = t
          ; t_receipt = Some t
          ; px = 65_000.
          ; sz = 64.
          ; buy = true
          ; tid = 9_999_999
          }
      ]
  | _ -> recs
;;

let run_detector n =
  let tot = Array.make 7 0 in
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0xde7; s |] in
    let recs = gen_tape st in
    let recs = if i mod 2 = 1 then sharpen st recs else recs in
    let _, c = O.detect recs in
    List.iteri
      (fun j v -> tot.(j) <- tot.(j) + v)
      [ c.candidates
      ; c.stale_prior
      ; c.refilled
      ; c.not_aligned
      ; c.expired
      ; c.shocks
      ; Bool.to_int c.conflict
      ];
    match detector_diff recs with
    | [] -> ()
    | d ->
      let small = shrink (fun r -> detector_diff r <> []) recs in
      let t0 =
        List.fold_left
          (fun a r ->
             min
               a
               (match r with
                | O.Trade t -> t.t_event
                | O.Book b -> b.b_event))
          max_int
          small
      in
      report
        "detector"
        s
        ((Printf.sprintf
            "%d records -> %d; times relative to %d"
            (List.length recs)
            (List.length small)
            t0
          :: List.map (show_record t0) small)
         @ detector_diff small
         @ ("(full case:)" :: d))
  done;
  Printf.printf
    "detector: %d tapes; oracle totals: %d candidates, %d stale priors, %d refilled, %d \
     not aligned, %d expired, %d shocks, %d tapes with tid conflicts\n"
    n
    tot.(0)
    tot.(1)
    tot.(2)
    tot.(3)
    tot.(4)
    tot.(5)
    tot.(6)
;;

(* {1 Hourly archive replay (PR 34)} *)

(* The same tapes rendered as archive hour files ([l2Book] book lines and
   [node_fills_by_block] lines, one line per block) and replayed by [Ibit_replay.batch].
   Its registered signals and per-trigger outcomes are compared with [O.detect], and its
   shadow trace with [O.detect ~policy:Shadow]. Records the archive cannot carry (no
   receipt, a non-finite level) are left out of both sides. *)

module RP = Ibit_replay

let iso t =
  let z = t / O.day_ms in
  let y, m, d = O.civil_of_days z in
  let r = t - (z * O.day_ms) in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ"
    y
    m
    d
    (r / 3_600_000)
    (r / 60_000 mod 60)
    (r / 1000 mod 60)
    (r mod 1000)
;;

let file_of kind e = { RP.kind; date = e / O.day_ms; hour = e mod O.day_ms / O.hour_ms }

let render_levels a =
  String.concat
    ","
    (Array.to_list
       (Array.map
          (fun (p, s) -> Printf.sprintf {|{"px":"%.4f","sz":"%.6f","n":1}|} p s)
          a))
;;

let fill_json ~side ~crossed ~t ~tid ~px ~sz =
  Printf.sprintf
    {|["0xuser",{"coin":"BTC","px":"%.4f","sz":"%.6f","side":"%s","time":%d,"startPosition":"0.0","dir":"Open Long","closedPnl":"0.0","hash":"0x1","oid":1,"crossed":%b,"fee":"0.01","tid":%d,"feeToken":"USDC","twapId":null}]|}
    px
    sz
    side
    t
    crossed
    tid
;;

(* Archive-representable records, in source order. *)
let archivable recs =
  List.filter
    (function
      | O.Trade t -> t.t_receipt <> None
      | O.Book b ->
        let fin a =
          Array.for_all (fun (p, s) -> Float.is_finite p && Float.is_finite s) a
        in
        b.b_receipt <> None && fin b.bids && fin b.asks)
    recs
;;

(* One line per book; one fills line per (event, receipt) block, taker leg first. *)
let render recs =
  let lines = ref [] in
  let add f l = lines := (f, l) :: !lines in
  let rec go = function
    | [] -> ()
    | O.Book b :: rest ->
      let k = Option.get b.b_receipt in
      add
        (file_of RP.Books b.b_event)
        (Printf.sprintf
           {|{"time":"%s","ver_num":1,"raw":{"channel":"l2Book","data":{"coin":"BTC","time":%d,"levels":[[%s],[%s]]}}}|}
           (iso k)
           b.b_event
           (render_levels b.bids)
           (render_levels b.asks));
      go rest
    | O.Trade t :: _ as l ->
      let same = function
        | O.Trade u -> u.t_event = t.t_event && u.t_receipt = t.t_receipt
        | O.Book _ -> false
      in
      let rec split acc = function
        | x :: r when same x -> split (x :: acc) r
        | r -> List.rev acc, r
      in
      let block, rest = split [] l in
      let evs =
        List.concat_map
          (function
            | O.Trade u ->
              let side, other = if u.buy then "B", "A" else "A", "B" in
              [ fill_json ~side ~crossed:true ~t:u.t_event ~tid:u.tid ~px:u.px ~sz:u.sz
              ; fill_json
                  ~side:other
                  ~crossed:false
                  ~t:u.t_event
                  ~tid:u.tid
                  ~px:u.px
                  ~sz:u.sz
              ]
            | O.Book _ -> [])
          block
      in
      add
        (file_of RP.Fills t.t_event)
        (Printf.sprintf
           {|{"local_time":"%s","block_time":"%s","block_number":1,"events":[%s]}|}
           (iso (Option.get t.t_receipt))
           (iso t.t_event)
           (String.concat "," evs));
      go rest
  in
  go recs;
  let files = Hashtbl.create 8 in
  List.iter
    (fun (f, l) ->
       Hashtbl.replace files f (l :: Option.value ~default:[] (Hashtbl.find_opt files f)))
    !lines;
  Hashtbl.fold (fun f ls acc -> (f, ls) :: acc) files [] |> List.sort compare
;;

let outcome_name = function
  | RP.Event RP.S -> "S"
  | RP.Event RP.R -> "R"
  | RP.Refilled -> "refilled"
  | RP.Misaligned -> "misaligned"
  | RP.Stale_check -> "stale"
  | RP.Expired | RP.Day_reset _ -> "expired"
  | RP.Cross_day_check -> "cross_day"
  | RP.Conflict_dropped -> "conflict"
;;

let show_outcome (u, up, how) =
  Printf.sprintf "u=%d %s %s" u (if up then "+" else "-") how
;;

let replay_diff recs =
  let diffs = ref [] in
  let note fmt = Printf.ksprintf (fun s -> diffs := s :: !diffs) fmt in
  let oshocks, oc = O.detect recs in
  let _, osh = O.detect ~policy:O.Shadow recs in
  (match RP.batch ~config:primary (render recs) with
   | Error e -> note "replay refused the input: %s" (RP.error_name e)
   | Ok r ->
     (match r.validity, oc.conflict with
      | Ok (), true -> note "oracle sees a tid conflict; replay is valid"
      | Error issues, false ->
        note "replay invalid: %s" (String.concat ", " (List.map RP.issue_name issues))
      | _ -> ());
     if not oc.conflict
     then (
       let os = List.map fmt_o oshocks
       and ms = List.map (fun (s : RP.signal) -> fmt_m s.shock) r.signals in
       if os <> ms
       then (
         note "signals differ";
         List.iter (note "  oracle %s") os;
         List.iter (note "  replay %s") ms);
       let outcomes pick =
         List.concat_map
           (fun (d : RP.day) ->
              List.map
                (fun (t : RP.trigger) -> t.u, t.sign > 0, outcome_name t.outcome)
                (pick d))
           r.days
       in
       let cmp name o m =
         if o <> m
         then (
           note "%s triggers differ" name;
           List.iter (fun x -> note "  oracle %s" (show_outcome x)) o;
           List.iter (fun x -> note "  replay %s" (show_outcome x)) m)
       in
       cmp "registered" oc.outcomes (outcomes (fun d -> d.registered));
       cmp "shadow" osh.outcomes (outcomes (fun d -> d.shadow))));
  List.rev !diffs
;;

let run_replay n =
  let tapes = ref 0 in
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0xde7; s |] in
    let recs = gen_tape st in
    let recs = if i mod 2 = 1 then sharpen st recs else recs in
    let recs = archivable recs in
    let day =
      match recs with
      | (O.Trade { t_event = e; _ } | O.Book { b_event = e; _ }) :: _ -> e / O.day_ms
      | [] -> 0
    in
    (* The archive interval of the registration: 2026-04-03 to 2026-10-31. *)
    if day >= O.days_of_civil 2026 4 3 && day <= O.days_of_civil 2026 10 31
    then (
      incr tapes;
      let _, osh = O.detect ~policy:O.Shadow recs in
      List.iter (fun (_, _, how) -> bump ("replay shadow " ^ how)) osh.outcomes;
      match replay_diff recs with
      | [] -> ()
      | d ->
        let small = shrink (fun r -> replay_diff r <> []) recs in
        let t0 =
          List.fold_left
            (fun a r ->
               min
                 a
                 (match r with
                  | O.Trade t -> t.t_event
                  | O.Book b -> b.b_event))
            max_int
            small
        in
        report
          "replay"
          s
          ((Printf.sprintf
              "%d records -> %d; times relative to %d"
              (List.length recs)
              (List.length small)
              t0
            :: List.map (show_record t0) small)
           @ replay_diff small
           @ ("(full case:)" :: d)))
  done;
  Printf.printf "replay: %d tapes through Ibit_replay.batch\n" !tapes
;;

(* {1 Admissions, universe and inventory} *)

let archival_weekdays =
  List.init (O.archive_hi - O.fast_lo) (fun i -> O.fast_lo + i)
  |> List.filter (fun d ->
    O.weekday d <> 0 && O.weekday d <> 6 && not (List.mem d O.closed_2026))
;;

let gen_confs st universe =
  let days = Array.of_list (universe @ [ O.fast_lo + 1; O.days_of_civil 2026 3 2 ]) in
  let edges =
    [| 0
     ; ((9 * 60) + 35) * 60_000
     ; ((12 * 60) + 40) * 60_000
     ; ((15 * 60) + 45) * 60_000
    |]
  in
  let n = range st 1 40 in
  let confs =
    List.init n (fun i ->
      let day = pick st days in
      let ms =
        if chance st 0.3
        then max 0 (pick st edges + range st (-2) 1)
        else range st (9 * 60 * 60_000) (((16 * 60) + 30) * 60_000)
      in
      { O.cid = i; dec = O.utc_of_et day ms; buy_conf = chance st 0.7 })
  in
  let confs = List.stable_sort (fun (a : O.conf) b -> compare a.dec b.dec) confs in
  if chance st 0.03
  then (
    match confs with
    | a :: b :: rest -> b :: a :: rest
    | l -> l)
  else confs
;;

let admit_diff universe confs =
  let mconfs =
    List.map
      (fun (c : O.conf) ->
         { A.cid = c.cid
         ; decision_ms = c.dec
         ; sign = (if c.buy_conf then A.Up else A.Down)
         })
      confs
  in
  let diffs = ref [] in
  let note fmt = Printf.ksprintf (fun s -> diffs := s :: !diffs) fmt in
  (match A.universe universe with
   | Error _ -> note "module rejects a valid universe"
   | Ok u ->
     (match A.admit u mconfs, O.admit universe confs with
      | Error e, Error oe ->
        let same =
          match e, oe with
          | A.Unsorted a, O.A_unsorted b | A.Embargoed_decision a, O.A_embargoed b ->
            a = b
          | _ -> false
        in
        if not same then note "different input errors"
      | Error _, Ok _ -> note "module errors, oracle admits"
      | Ok _, Error _ -> note "oracle errors, module admits"
      | Ok r, Ok fates ->
        let blk = function
          | A.Am -> O.Am
          | A.Pm -> O.Pm
        in
        let ref_ = function
          | A.Not_buy -> O.Not_buy
          | A.Outside_universe -> O.Outside_universe
          | A.Outside_blocks -> O.Outside_blocks
          | A.Crosses_close -> O.Crosses_close
          | A.Block_filled -> O.Block_filled
        in
        let mfate cid =
          match List.find_opt (fun (a : A.admission) -> a.conf.cid = cid) r.admitted with
          | Some a -> Ok (a.session, blk a.block)
          | None ->
            (match
               List.find_opt (fun ((c : A.confirmation), _) -> c.cid = cid) r.refused
             with
             | Some (_, x) -> Error (ref_ x)
             | None -> Error O.Crosses_close (* placeholder: reported as missing below *))
        in
        List.iter
          (fun ((c : O.conf), f) ->
             let present =
               List.exists (fun (a : A.admission) -> a.conf.cid = c.cid) r.admitted
               || List.exists (fun ((x : A.confirmation), _) -> x.cid = c.cid) r.refused
             in
             if not present
             then note "cid %d missing from module report" c.cid
             else if mfate c.cid <> f
             then
               note
                 "cid %d (dec %d, ET day %d, ET ms %d, %s): fates differ"
                 c.cid
                 c.dec
                 (O.et_day c.dec)
                 (O.et_ms_of_day c.dec)
                 (if c.buy_conf then "buy" else "sell"))
          fates;
        let oadm = List.filter (fun (_, f) -> Result.is_ok f) fates in
        bump ~by:(List.length oadm) "admit admitted";
        let ocap =
          List.length (List.filter (fun (_, f) -> f = Error O.Block_filled) fates)
        in
        let in_mask =
          List.length
            (List.filter
               (fun ((c : O.conf), _) ->
                  c.buy_conf
                  && List.mem (O.et_day c.dec) universe
                  && O.block_of c.dec <> None)
               fates)
        in
        let zero =
          List.length
            (List.filter
               (fun d ->
                  not
                    (List.exists
                       (fun (_, f) ->
                          match f with
                          | Ok (d', _) -> d' = d
                          | _ -> false)
                       oadm))
               universe)
        in
        if r.confirmations <> List.length confs then note "confirmations count";
        if r.removed_by_cap <> ocap
        then note "removed_by_cap: oracle %d module %d" ocap r.removed_by_cap;
        if r.buys_in_mask <> in_mask
        then note "buys_in_mask: oracle %d module %d" in_mask r.buys_in_mask;
        if r.zero_event_sessions <> zero
        then note "zero_event_sessions: oracle %d module %d" zero r.zero_event_sessions;
        if List.length r.admitted > 2 * List.length universe
        then note "more than two admissions per session"));
  List.rev !diffs
;;

let run_admit n =
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0xad; s |] in
    let pool =
      Array.of_list
        (archival_weekdays @ [ O.days_of_civil 2026 3 6; O.days_of_civil 2026 3 9 ])
    in
    let universe = O.dedup_ints (List.init (range st 1 12) (fun _ -> pick st pool)) in
    let confs = gen_confs st universe in
    match admit_diff universe confs with
    | [] -> ()
    | d ->
      let small = shrink (fun c -> admit_diff universe c <> []) confs in
      report
        "admit"
        s
        ((Printf.sprintf
            "universe %s"
            (String.concat "," (List.map string_of_int universe))
          :: List.map
               (fun (c : O.conf) ->
                  Printf.sprintf
                    "cid=%d dec=%d (ET day %d, %d ms) %s"
                    c.cid
                    c.dec
                    (O.et_day c.dec)
                    (O.et_ms_of_day c.dec)
                    (if c.buy_conf then "buy" else "sell"))
               small)
         @ admit_diff universe small
         @ ("(full case:)" :: d))
  done;
  (* Universe validation on arbitrary day lists. *)
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0xa0; s |] in
    let days =
      List.init (range st 1 8) (fun _ ->
        O.days_of_civil 2026 (range st 3 11) (range st 1 28))
    in
    let days = if chance st 0.2 then days @ [ List.hd days ] else days in
    let tag = function
      | A.Duplicate_session d -> Some ("dup", d)
      | A.Not_weekday d -> Some ("weekend", d)
      | A.Exchange_closed d -> Some ("closed", d)
      | A.Embargoed_session d -> Some ("embargo", d)
      | A.Wrong_session_count _ -> None
    in
    let otag = function
      | O.U_duplicate d -> "dup", d
      | O.U_weekend d -> "weekend", d
      | O.U_closed d -> "closed", d
      | O.U_embargoed d -> "embargo", d
    in
    let m =
      match A.universe days with
      | Ok _ -> []
      | Error es -> List.sort_uniq compare (List.filter_map tag es)
    in
    let o = List.sort_uniq compare (List.map otag (O.universe_errors days)) in
    if m <> o
    then
      report
        "universe"
        s
        [ Printf.sprintf "days %s" (String.concat "," (List.map string_of_int days))
        ; "oracle "
          ^ String.concat " " (List.map (fun (k, d) -> Printf.sprintf "%s:%d" k d) o)
        ; "module "
          ^ String.concat " " (List.map (fun (k, d) -> Printf.sprintf "%s:%d" k d) m)
        ]
  done;
  (* Inventory intersection. *)
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0x1e; s |] in
    let lo = O.days_of_civil 2026 3 20
    and hi = O.days_of_civil 2026 11 12 in
    let sub p =
      List.filter (fun _ -> chance st p) (List.init (hi - lo) (fun k -> lo + k))
    in
    let fill_days = sub 0.9
    and book_days = sub 0.85 in
    let candidates =
      List.filter (fun d -> O.weekday d <> 0 && O.weekday d <> 6) (sub 0.8)
    in
    let o = O.intersect ~fill_days ~book_days ~candidates in
    let m = A.intersect ~fill_days ~book_days ~candidates in
    let same_weeks =
      List.for_all
        (fun a ->
           List.for_all
             (fun b ->
                A.week_of_date a = A.week_of_date b = (O.week_of_date a = O.week_of_date b))
             m.dates)
        m.dates
    in
    if
      m.dates <> o.dates
      || m.fast <> o.fast
      || m.slow <> o.slow
      || m.weeks <> o.weeks
      || not same_weeks
    then
      report
        "inventory"
        s
        [ Printf.sprintf
            "oracle %d dates %d/%d %d weeks"
            (List.length o.dates)
            o.fast
            o.slow
            o.weeks
        ; Printf.sprintf
            "module %d dates %d/%d %d weeks"
            (List.length m.dates)
            m.fast
            m.slow
            m.weeks
        ]
  done
;;

(* {1 Support gates} *)

let tag_of_hold = function
  | S.Invalid_event _ -> O.H_invalid_event
  | S.Invalid_measurement -> O.H_invalid_measurement
  | S.Few_admissions _ -> O.H_few_admissions
  | S.Few_admission_dates _ -> O.H_few_admission_dates
  | S.Baseline_share _ -> O.H_baseline_share
  | S.Replenished_share _ -> O.H_replenished_share
  | S.Few_pairs _ -> O.H_few_pairs
  | S.Few_pair_dates _ -> O.H_few_pair_dates
  | S.Few_slow_pair_dates _ -> O.H_few_slow_pair_dates
  | S.Few_endpoint_dates (e, _) ->
    O.H_endpoint_dates
      (match e with
       | S.Net_s -> O.E_net
       | S.Baselines -> O.E_baselines
       | S.Replenished -> O.E_replenished)
  | S.Few_endpoint_weeks (e, _) ->
    O.H_endpoint_weeks
      (match e with
       | S.Net_s -> O.E_net
       | S.Baselines -> O.E_baselines
       | S.Replenished -> O.E_replenished)
  | S.Empty_slow_triggers -> O.H_empty_slow_triggers
  | S.Slow_timely_share _ -> O.H_slow_timely
  | S.Empty_slow_admissions -> O.H_empty_slow_admissions
  | S.Slow_j_share _ -> O.H_slow_j
;;

let support_diff (m : O.measurement) (es : O.sevent list) =
  let mm =
    { S.accepted_triggers = m.triggers
    ; timely_fresh = m.timely
    ; admitted = m.s_admitted
    ; admitted_j = m.s_j
    }
  in
  let me =
    List.map
      (fun (e : O.sevent) ->
         { S.eid = e.eid; date = e.date; b0 = e.m_b0; b1 = e.m_b1; r = e.m_r })
      es
  in
  let o = List.sort_uniq compare (O.support m es) in
  bump (if o = [] then "support adequate" else "support hold");
  let r = S.assess mm me in
  let mh =
    match r.verdict with
    | S.Support_adequate -> []
    | S.Hold hs -> List.sort_uniq compare (List.map tag_of_hold hs)
  in
  (* With an invalid event, only require that both hold on it. *)
  if List.mem O.H_invalid_event o || List.mem O.H_invalid_event mh
  then List.mem O.H_invalid_event o = List.mem O.H_invalid_event mh
  else o = mh
;;

let gen_support st =
  let n = range st 80 170 in
  let ndates = range st 40 130 in
  let pool = Array.of_list archival_weekdays in
  let dates = Array.init ndates (fun _ -> pick st pool) in
  let pb = Random.State.float st 1.
  and pr = Random.State.float st 1. in
  let es =
    List.init n (fun i ->
      let both = chance st (0.62 +. (0.25 *. pb)) in
      { O.eid = (if chance st 0.005 then 0 else i)
      ; date =
          (if chance st 0.003 then O.days_of_civil 2026 11 2 else dates.(i mod ndates))
      ; m_b0 = both || chance st 0.5
      ; m_b1 = both
      ; m_r = chance st (0.45 +. (0.3 *. pr))
      })
  in
  let tr = range st 0 40
  and adm = range st 0 40 in
  let m =
    { O.triggers = tr
    ; timely = (if tr = 0 then 0 else min tr (max 0 ((tr / 2) + range st (-2) (tr / 2))))
    ; s_admitted = adm
    ; s_j = (if adm = 0 then 0 else min adm (max 0 ((adm / 4) + range st (-2) adm)))
    }
  in
  m, es
;;

(* Counts placed on or 1 off each registered threshold: 70% both baselines, 50% R, 70
   admission dates, 50 pair dates, 50% timely slow checks and 25% J. *)
let gen_support_exact st =
  let n = pick st [| 100; 110; 120; 99 |] in
  let pool = Array.of_list archival_weekdays in
  let nd = pick st [| 69; 70; 71 |] in
  let step = Array.length pool / nd in
  let dates = Array.init nd (fun k -> pool.(k * step)) in
  let nboth = (7 * n / 10) + pick st [| -1; 0; 0; 1 |] in
  let nr = (n / 2) + pick st [| -1; 0; 0; 1 |] in
  let pd = pick st [| 49; 50; 51 |] in
  let es =
    List.init n (fun i ->
      let r = i < nr in
      { O.eid = i
      ; date = (if r then dates.(nd - 1 - (i mod pd)) else dates.(i mod nd))
      ; m_b0 = i < nboth || chance st 0.5
      ; m_b1 = i < nboth
      ; m_r = r
      })
  in
  let tr = pick st [| 10; 20; 40 |]
  and adm = pick st [| 8; 20; 40 |] in
  let m =
    { O.triggers = tr
    ; timely = (tr / 2) + pick st [| -1; 0; 0 |]
    ; s_admitted = adm
    ; s_j = (adm / 4) + pick st [| -1; 0; 0 |]
    }
  in
  m, es
;;

let run_support n =
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0x55; s |] in
    let m, es = if i mod 2 = 1 then gen_support_exact st else gen_support st in
    if not (support_diff m es)
    then (
      let small = shrink (fun es -> not (support_diff m es)) es in
      report
        "support"
        s
        [ Printf.sprintf
            "%d events -> %d still disagree"
            (List.length es)
            (List.length small)
        ])
  done;
  (* The registered counterexample: 76 of 108 admissions matched to R on only 38 dates. *)
  let pool = Array.of_list archival_weekdays in
  let es =
    List.init 108 (fun i ->
      { O.eid = i
      ; date = (if i < 76 then pool.(i mod 38 * 3) else pool.(120 + (i mod 20)))
      ; m_b0 = true
      ; m_b1 = true
      ; m_r = i < 76
      })
  in
  let m = { O.triggers = 10; timely = 10; s_admitted = 10; s_j = 10 } in
  if not (support_diff m es)
  then report "support-76/108" 0 [ "oracle and module disagree" ];
  if O.support m es = []
  then report "support-76/108" 0 [ "oracle passes the registered counterexample" ];
  (* J indicator. *)
  for i = 0 to n - 1 do
    let st = Random.State.make [| 0x7; !seed + i |] in
    let u = 1_000_000 in
    let d = u + range st 9_000 17_000 in
    let e_b1 =
      if chance st 0.5
      then u + pick st [| 9_999; 10_000; 10_001 |]
      else d - range st 0 7_000
    in
    let e_b0 =
      e_b1
      -
      if chance st 0.5
      then pick st [| 69_999; 70_000; 70_001 |]
      else range st 60_000 80_000
    in
    let inter =
      List.init (range st 0 3) (fun _ ->
        if chance st 0.4
        then pick st [| u; d; u + 1; d - 1 |]
        else u + range st (-2_000) 18_000)
    in
    let o = O.strict_j ~u ~d ~e_b0 ~e_b1 ~intermediate_known:inter in
    let m = S.strict_j { S.u; d; e_b0; e_b1; intermediate_known = inter } in
    if o <> m
    then
      report
        "strict_j"
        (!seed + i)
        [ Printf.sprintf "u=%d d=%d e_b0=%d e_b1=%d" u d e_b0 e_b1 ]
  done
;;

(* {1 Features, grids, policies, shadow and matching} *)

let get_ok = function
  | Ok x -> x
  | Error _ -> failwith "unexpected Error"
;;

let gen_ticks st ~lo ~hi =
  let px = ref 65_000. in
  let t = ref lo in
  let out = ref [] in
  while !t <= hi do
    px := !px *. exp (Random.State.float st 6e-4 -. 3e-4);
    out
    := { O.tk = !t
       ; tpx = !px
       ; usd = float (range st 1 400_000)
       ; aggr = (if chance st 0.5 then 1 else -1)
       }
       :: !out;
    t
    := !t
       +
       if chance st 0.0005
       then range st 7_000 40_000
       else if chance st 0.1
       then 0
       else range st 200 2_500
  done;
  List.rev !out
;;

let module_tape lo hi ticks =
  get_ok
    (M.tape
       ~lo
       ~hi
       (List.map
          (fun (x : O.tick) -> { M.tk = x.tk; px = x.tpx; usd = x.usd; aggr = x.aggr })
          ticks))
;;

let close a b = Float.abs (a -. b) <= 1e-9 *. (1. +. Float.abs a)

let feature_diff s otape mtape lo hi =
  let st = Random.State.make [| 0xfe; s |] in
  for _ = 1 to 200 do
    (* Features are only read from [lo + lookback_ms]; nearer the span start the module
       declines a price whose 6 s freshness window starts before [lo]. *)
    let t = range st (lo + M.lookback_ms) (hi + 5_000) in
    let opt_eq a b =
      match a, b with
      | None, None -> true
      | Some a, Some b -> close a b
      | _ -> false
    in
    let checks =
      [ "price", opt_eq (O.price otape t) (M.price mtape t)
      ; "m60", opt_eq (O.m60 otape t) (M.m60 mtape t)
      ; "f60", close (O.f60 otape t) (M.f60 mtape t)
      ; "vol", opt_eq (O.vol otape t) (M.vol mtape t)
      ]
    in
    let shw = function
      | None -> "none"
      | Some x -> Printf.sprintf "%.17g" x
    in
    List.iter
      (fun (n, ok) ->
         if not ok
         then
           report
             ("feature-" ^ n)
             s
             [ Printf.sprintf "t=lo+%d (hi=lo+%d)" (t - lo) (hi - lo)
             ; Printf.sprintf
                 "oracle price %s m60 %s vol %s"
                 (shw (O.price otape t))
                 (shw (O.m60 otape t))
                 (shw (O.vol otape t))
             ; Printf.sprintf
                 "module price %s m60 %s vol %s"
                 (shw (M.price mtape t))
                 (shw (M.m60 mtape t))
                 (shw (M.vol mtape t))
             ; Printf.sprintf
                 "price at t-960 s: oracle %s module %s; first tick at lo+%d"
                 (shw (O.price otape (t - 960_000)))
                 (shw (M.price mtape (t - 960_000)))
                 (otape.ticks.(0).tk - lo)
             ])
      checks
  done
;;

let show_points ps =
  String.concat
    " "
    (List.map
       (fun (p : O.point) -> Printf.sprintf "%d%s" p.t (if p.p_up then "+" else "-"))
       ps)
;;

let grid_diff s day otape mtape =
  List.iter
    (fun (cmp, og) ->
       match M.grid cmp mtape ~day with
       | Error _ -> report "grid" s [ "module: tape short" ]
       | Ok (mg, _) ->
         let mq =
           List.map
             (fun (p : M.point) -> { O.t = p.t; p_up = p.sign = A.Up; bin = p.bin })
             mg
         in
         if mq <> og
         then (
           let only_o = List.filter (fun p -> not (List.mem p mq)) og in
           let only_m = List.filter (fun p -> not (List.mem p og)) mq in
           report
             ("grid-" ^ M.comparator_name cmp)
             s
             [ Printf.sprintf
                 "oracle-only %d: %s"
                 (List.length only_o)
                 (show_points (List.filteri (fun i _ -> i < 8) only_o))
             ; Printf.sprintf
                 "module-only %d: %s"
                 (List.length only_m)
                 (show_points (List.filteri (fun i _ -> i < 8) only_m))
             ]))
    [ M.B0, O.grid_b0 otape day; M.B1, O.grid_b1 otape day ]
;;

let gen_points st day =
  let secs = Array.of_list (O.block_seconds day) in
  let n = range st 5 120 in
  let base = List.init n (fun _ -> pick st secs) in
  (* Pairs exactly one cooldown apart, and 1 s either side. *)
  let gaps =
    List.concat_map
      (fun t ->
         if chance st 0.3 then [ t + pick st [| 899_000; 900_000; 901_000 |] ] else [])
      base
  in
  base @ gaps
  |> List.filter (fun t -> O.block_of t <> None)
  |> O.dedup_ints
  |> List.map (fun t ->
    { O.t
    ; p_up = chance st 0.6
    ; bin = (if chance st 0.1 then None else Some (range st 2 4))
    })
;;

let policy_diff s day points =
  let u = get_ok (A.universe [ day ]) in
  let mpoints =
    List.map
      (fun (p : O.point) ->
         { M.t = p.t; sign = (if p.p_up then A.Up else A.Down); bin = p.bin })
      points
  in
  List.iter
    (fun (pc, all_sign) ->
       let o = O.policy ~all_sign [ day ] points in
       bump ~by:(List.length o) "policy admissions";
       match M.policy pc u mpoints with
       | Error _ -> report "policy" s [ "module input error" ]
       | Ok r ->
         let m = List.map (fun (a : A.admission) -> a.conf.decision_ms) r.admitted in
         if m <> o
         then (
           let bad ps =
             let mp =
               List.map
                 (fun (p : O.point) ->
                    { M.t = p.t; sign = (if p.p_up then A.Up else A.Down); bin = p.bin })
                 ps
             in
             match M.policy pc u mp with
             | Ok r ->
               List.map (fun (a : A.admission) -> a.conf.decision_ms) r.admitted
               <> O.policy ~all_sign [ day ] ps
             | Error _ -> true
           in
           let small = shrink bad points in
           let b0 = A.block_start_ms day A.Am in
           report
             ("policy-" ^ if all_sign then "all_sign" else "buy_only")
             s
             [ Printf.sprintf
                 "points (s after 09:35 ET): %s"
                 (String.concat
                    " "
                    (List.map
                       (fun (p : O.point) ->
                          Printf.sprintf
                            "%d%s"
                            ((p.t - b0) / 1000)
                            (if p.p_up then "+" else "-"))
                       small))
             ; Printf.sprintf
                 "oracle admits %s"
                 (String.concat
                    " "
                    (List.map
                       (fun t -> string_of_int ((t - b0) / 1000))
                       (O.policy ~all_sign [ day ] small)))
             ; Printf.sprintf
                 "module admits %s"
                 (match
                    M.policy
                      pc
                      u
                      (List.map
                         (fun (p : O.point) ->
                            { M.t = p.t
                            ; sign = (if p.p_up then A.Up else A.Down)
                            ; bin = p.bin
                            })
                         small)
                  with
                  | Ok r ->
                    String.concat
                      " "
                      (List.map
                         (fun (a : A.admission) ->
                            string_of_int ((a.conf.decision_ms - b0) / 1000))
                         r.admitted)
                  | Error _ -> "error")
             ]))
    [ M.All_sign, true; M.Buy_only, false ]
;;

let to_mstruct (x : O.structural) =
  { M.sid = x.sid
  ; u = x.su
  ; d = x.sd
  ; ssign = (if x.s_up then A.Up else A.Down)
  ; flow_usd = x.sflow
  ; ratio = x.sratio
  ; opp_prior = x.opp_prior
  ; opp_now = x.opp_now
  ; fresh = x.fresh
  ; aligned = x.aligned
  }
;;

let gen_structural st ~sid ~d ~up ~depleted =
  let prior = float (range st 20 400) *. 1000. in
  let now =
    match depleted with
    | Some true -> prior *. (0.3 +. Random.State.float st 0.49)
    | Some false ->
      if chance st 0.1 then prior *. 0.8 else prior *. (0.8 +. Random.State.float st 0.6)
    | None ->
      if chance st 0.1 then prior *. 0.8 else prior *. (0.3 +. Random.State.float st 1.)
  in
  { O.sid
  ; su = d - range st 10_000 16_000
  ; sd = d
  ; s_up = up
  ; sflow =
      (if chance st 0.05
       then 3e6
       else if chance st 0.03
       then Float.pred 3e6
       else 3e6 *. (1. +. Random.State.float st 3.))
  ; sratio =
      (if chance st 0.05
       then 16.
       else if chance st 0.03
       then Float.pred 16.
       else 16. *. (1. +. Random.State.float st 3.))
  ; opp_prior = prior
  ; opp_now = now
  ; fresh = true
  ; aligned = true
  }
;;

let shadow_diff s structs =
  List.iter
    (fun (anchor, anchor_check) ->
       let o = O.shadow ~anchor_check structs in
       List.iter
         (fun (_, f) ->
            bump
              (match f with
               | O.Retained true -> "shadow retained R"
               | O.Retained false -> "shadow retained S-like"
               | O.Dropped_below -> "shadow below trigger"
               | O.Dropped_suppressed -> "shadow suppressed"
               | O.Dropped_stale -> "shadow not fresh"
               | O.Dropped_misaligned -> "shadow not aligned"))
         o;
       match M.shadow anchor (List.map to_mstruct structs) with
       | Error _ -> report "shadow" s [ "module input error" ]
       | Ok (kept, dropped) ->
         let fate (x : O.structural) =
           match List.find_opt (fun ((k : M.structural), _) -> k.sid = x.sid) kept with
           | Some (_, M.Replenished) -> Some (O.Retained true)
           | Some (_, M.Depleted) -> Some (O.Retained false)
           | None ->
             (match
                List.find_opt (fun ((k : M.structural), _) -> k.sid = x.sid) dropped
              with
              | Some (_, M.Below_trigger) -> Some O.Dropped_below
              | Some (_, M.Suppressed) -> Some O.Dropped_suppressed
              | Some (_, M.Not_fresh) -> Some O.Dropped_stale
              | Some (_, M.Not_aligned) -> Some O.Dropped_misaligned
              | None -> None)
         in
         let diffs = List.filter (fun (x, f) -> fate x <> Some f) o in
         if diffs <> []
         then
           report
             "shadow"
             s
             (List.map
                (fun ((x : O.structural), _) ->
                   Printf.sprintf
                     "sid=%d u=%d d=%d flow=%.17g ratio=%.17g prior=%.17g now=%.17g \
                      fresh=%b aligned=%b (%s)"
                     x.sid
                     x.su
                     x.sd
                     x.sflow
                     x.sratio
                     x.opp_prior
                     x.opp_now
                     x.fresh
                     x.aligned
                     (if anchor_check then "check anchor" else "trigger anchor"))
                diffs))
    [ M.Anchor_check, true; M.Anchor_trigger, false ]
;;

let match_diff ~all_s otape mtape day ~ss ~b0 ~b1 ~rs =
  let cfg =
    { M.registered with s_overlap = (if all_s then M.All_s_holdings else M.Own_holding) }
  in
  let mp =
    List.map (fun (p : O.point) ->
      { M.t = p.t; sign = (if p.p_up then A.Up else A.Down); bin = p.bin })
  in
  match
    M.match_session
      cfg
      mtape
      ~day
      ~s:(List.map to_mstruct ss)
      ~b0:(mp b0)
      ~b1:(mp b1)
      ~r:(List.map to_mstruct rs)
  with
  | Error e -> [ "module error: " ^ M.match_error_name e ]
  | Ok rep ->
    let o = O.match_session ~all_s otape ~s:ss ~b0 ~b1 ~r:rs in
    List.iter
      (fun (_, a, b, c) ->
         List.iter2
           (fun n p ->
              bump
                (n
                 ^
                 match p with
                 | O.Pair _ -> " matched"
                 | O.No_bin -> " S unbinned"
                 | O.No_features -> " S features missing"
                 | O.Emptied -> " no candidate"))
           [ "match B0"; "match B1"; "match R" ]
           [ a; b; c ])
      o;
    let conv (c : M.comparison) =
      match c.pairing with
      | M.Matched m -> O.Pair (m.cid, m.dist)
      | M.Unmatched M.S_unbinned -> O.No_bin
      | M.Unmatched M.S_features_missing -> O.No_features
      | M.Unmatched (M.Emptied_at _) -> O.Emptied
    in
    let same a b =
      match a, b with
      | O.Pair (x, dx), O.Pair (y, dy) ->
        x = y || close dx dy (* exact ties at FP resolution *)
      | a, b -> a = b
    in
    let show = function
      | O.Pair (x, d) -> Printf.sprintf "%d (%.6g)" x d
      | O.No_bin -> "unbinned"
      | O.No_features -> "features missing"
      | O.Emptied -> "no candidate"
    in
    List.concat
      (List.map2
         (fun ((ev : O.structural), ob0, ob1, orr) (res : M.s_result) ->
            List.filter_map
              (fun (name, o, m) ->
                 if same o m
                 then None
                 else
                   Some
                     (Printf.sprintf
                        "S sid=%d d=%d %s: oracle %s, module %s"
                        ev.sid
                        ev.sd
                        name
                        (show o)
                        (show m)))
              [ "B0", ob0, conv res.b0; "B1", ob1, conv res.b1; "R", orr, conv res.r ])
         o
         rep.results)
;;

let run_session n =
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0x3a; s |] in
    let pool = Array.of_list archival_weekdays in
    let day = pick st pool in
    let lo, hi = M.required_span day in
    let ticks = gen_ticks st ~lo ~hi in
    let otape = { O.lo; hi; ticks = Array.of_list ticks } in
    let mtape = module_tape lo hi ticks in
    feature_diff s otape mtape lo hi;
    if !heavy || i = 0 then grid_diff s day otape mtape;
    policy_diff s day (gen_points st day);
    (* Shadow: triggers sorted by u, with ties and exact boundaries. *)
    let secs = Array.of_list (O.block_seconds day) in
    let structs =
      List.init (range st 5 40) (fun k ->
        let d = pick st secs + range st 0 999 in
        let x = gen_structural st ~sid:k ~d ~up:(chance st 0.7) ~depleted:None in
        { x with fresh = chance st 0.85; aligned = chance st 0.85 })
      |> List.stable_sort (fun (a : O.structural) b -> compare a.su b.su)
    in
    let structs =
      (* A trigger exactly one cooldown after a retained check's known time. *)
      match structs with
      | a :: b :: rest when chance st 0.5 ->
        a :: { b with su = a.sd + 60_000; sd = a.sd + 72_000 } :: rest
      | l -> l
    in
    let structs =
      List.stable_sort (fun (a : O.structural) b -> compare a.su b.su) structs
    in
    shadow_diff s structs;
    (* Matching: S events 15+ minutes apart; bins drawn from the S events' own bins. *)
    let nsev = range st 1 8 in
    let ds = O.dedup_ints (List.init nsev (fun _ -> pick st secs)) in
    let rec spaced last = function
      | [] -> []
      | d :: rest ->
        (match last with
         | Some l when d - l < 900_000 -> spaced last rest
         | _ -> d :: spaced (Some d) rest)
    in
    let ds = spaced None ds in
    let ss =
      List.mapi
        (fun k d -> gen_structural st ~sid:(1000 + k) ~d ~up:true ~depleted:(Some true))
        ds
    in
    let bins =
      Array.of_list
        (2
         :: List.filter_map
              (fun (x : O.structural) -> Option.map O.vol_bin (O.vol otape x.sd))
              ss)
    in
    let point () =
      let t = pick st secs in
      { O.t
      ; p_up = chance st 0.8
      ; bin = (if chance st 0.05 then None else Some (pick st bins))
      }
    in
    let near () =
      (* Controls clustered around S events so overlap and nearest-time rules bind. *)
      match ss with
      | [] -> point ()
      | _ ->
        let x = List.nth ss (Random.State.int st (List.length ss)) in
        let t = x.sd + (1000 * range st (-1500) 1500) in
        let t = if O.block_of t = None || O.et_day t <> day then x.sd + 1000 else t in
        { O.t; p_up = chance st 0.85; bin = Some (pick st bins) }
    in
    let edge () =
      (* Exactly one holding interval from an S event, 1 s beyond, or a clock-time tie. *)
      match ss with
      | [] -> point ()
      | _ ->
        let x = List.nth ss (Random.State.int st (List.length ss)) in
        let off = pick st [| 725_000; 726_000; 1_000 * range st 1 3_000 |] in
        let t = if chance st 0.5 then x.sd + off else x.sd - off in
        let t = if O.block_of t = None || O.et_day t <> day then x.sd + 1000 else t in
        { O.t; p_up = true; bin = Some (pick st bins) }
    in
    let pts k =
      List.init k (fun _ ->
        if chance st 0.3 then edge () else if chance st 0.6 then near () else point ())
      |> fun l ->
      (* Mirror some points about an S event so equal clock distances occur. *)
      l
      @ List.filter_map
          (fun (p : O.point) ->
             match ss with
             | x :: _ when chance st 0.3 ->
               let t = (2 * x.sd) - p.t in
               if O.block_of t <> None && O.et_day t = day
               then Some { p with t }
               else None
             | _ -> None)
          l
      @ List.concat_map
          (fun (x : O.structural) ->
             match O.vol otape x.sd with
             | Some v when chance st 0.5 ->
               let o = 1_000 * range st 726 800 in
               List.filter_map
                 (fun t ->
                    if O.block_of t <> None && O.et_day t = day
                    then Some { O.t; p_up = true; bin = Some (O.vol_bin v) }
                    else None)
                 [ x.sd - o; x.sd + o ]
             | _ -> [])
          ss
      |> List.sort_uniq (fun (a : O.point) b -> compare a.t b.t)
    in
    let b0 = pts (range st 0 60)
    and b1 = pts (range st 0 60) in
    let rs =
      List.init (range st 0 50) (fun k ->
        let base =
          match ss with
          | [] -> pick st secs
          | _ -> (List.nth ss (Random.State.int st (List.length ss))).sd
        in
        let d =
          if chance st 0.7
          then base + (1000 * range st (-2000) 2000) + range st 0 999
          else pick st secs
        in
        let d = if O.block_of d = None || O.et_day d <> day then pick st secs else d in
        gen_structural st ~sid:k ~d ~up:(chance st 0.85) ~depleted:(Some false))
      |> List.filter (fun (x : O.structural) -> O.replenished x)
    in
    List.iter
      (fun all_s ->
         match match_diff ~all_s otape mtape day ~ss ~b0 ~b1 ~rs with
         | [] -> ()
         | d ->
           let bad_b0 l = match_diff ~all_s otape mtape day ~ss ~b0:l ~b1 ~rs <> [] in
           let b0' = shrink bad_b0 b0 in
           let bad_b1 l = match_diff ~all_s otape mtape day ~ss ~b0:b0' ~b1:l ~rs <> [] in
           let b1' = shrink bad_b1 b1 in
           let bad_r l =
             match_diff ~all_s otape mtape day ~ss ~b0:b0' ~b1:b1' ~rs:l <> []
           in
           let rs' = shrink bad_r rs in
           report
             ("match-" ^ if all_s then "all_s" else "own")
             s
             ((Printf.sprintf
                 "day %d; S d=%s; |b0|=%d->%d |b1|=%d->%d |r|=%d->%d"
                 day
                 (String.concat
                    ","
                    (List.map (fun (x : O.structural) -> string_of_int x.sd) ss))
                 (List.length b0)
                 (List.length b0')
                 (List.length b1)
                 (List.length b1')
                 (List.length rs)
                 (List.length rs')
               :: match_diff ~all_s otape mtape day ~ss ~b0:b0' ~b1:b1' ~rs:rs')
              @ ("(full case:)" :: d)))
      [ true; false ]
  done
;;

let () =
  Arg.parse
    [ "--cases", Arg.Set_int cases, "N  case multiplier (default 1)"
    ; "--seed", Arg.Set_int seed, "S  first seed (default 1)"
    ; "--only", Arg.Set_string only, "NAME  detector|replay|admit|support|session"
    ; "--heavy", Arg.Set heavy, " larger counts and full-session grids every case"
    ; "--self-test", Arg.Set self_test, " check each oracle boundary mutant is caught"
    ]
    (fun _ -> ())
    "oracle_diff";
  let k = !cases * if !heavy then 20 else 1 in
  if !self_test
  then (
    quiet := true;
    let survived =
      List.filter
        (fun (mutant, f, n) ->
           Oracle.mutant := mutant;
           let killed =
             try
               f (n * k);
               false
             with
             | Found -> true
           in
           Printf.printf
             "mutant %-10s %s\n"
             mutant
             (if killed then "caught" else "SURVIVED");
           not killed)
        [ "deadline", run_detector, 300
        ; "check_age", run_detector, 300
        ; "refill", run_detector, 300
        ; "cooldown", run_detector, 300
        ; "prior_age", run_detector, 300
        ; "warm", run_detector, 300
        ; "shadow_label", run_replay, 40
        ; "shadow_cd", run_replay, 40
        ; "block", run_admit, 300
        ; "share", run_support, 300
        ; "j", run_support, 300
        ; "overlap", run_session, 5
        ; "tie", run_session, 5
        ; "shadow", run_session, 5
        ; "policy", run_session, 5
        ]
    in
    Oracle.mutant := "";
    exit (if survived = [] then 0 else 1));
  let run name f n = if !only = "" || !only = name then f n in
  run "detector" run_detector (150 * k);
  run "replay" run_replay (40 * k);
  run "admit" run_admit (300 * k);
  run "support" run_support (300 * k);
  run "session" run_session (3 * k);
  Hashtbl.fold (fun k v acc -> (k, v) :: acc) tally []
  |> List.sort compare
  |> List.iter (fun (k, v) -> Printf.printf "coverage %-28s %d\n" k v);
  let names = List.sort_uniq compare !mismatches in
  Printf.printf
    "oracle_diff: %d mismatch(es)%s\n"
    (List.length !mismatches)
    (if names = [] then "" else " in " ^ String.concat ", " names);
  exit (if !mismatches = [] then 0 else 1)
;;

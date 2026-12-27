(* Checks for Funding on synthetic messages only. Times are ms after an
   arbitrary synthetic day start ("12:15" = hm 12 15); rates are invented bps
   per funding interval. No venue data, calendar dates or outcomes. Exits
   nonzero on any failed check. *)

open Funding

let failures = ref 0
let n_checks = ref 0

let check name ok =
  incr n_checks;
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let section s = Printf.printf "\n== %s\n" s
let hms h m s = ((((h * 60) + m) * 60) + s) * 1_000
let hm h m = hms h m 0
let sym0 = "SYN-USDT"
let r8 = { interval_h = 8; cap_bps = 75.; formula = "synthetic" }
let r4 = { r8 with interval_h = 4 }
let cfg = { default_config with reconciled = [ Binance, r8; Okx, r8; Bybit, r8 ] }

(* Capture 20 ms and receipt 50 ms after the exchange stamp. *)
let mk ?(sym = sym0) ?(status = Normal) ?(quote = true) ?funding venue seq e =
  { venue
  ; sym
  ; seq
  ; ts_exch_ms = Native e
  ; ts_cap_ms = Native (e + 20)
  ; ts_recv_ms = Native (e + 50)
  ; quote
  ; funding
  ; status
  }
;;

let pub ?(prov = Original) ?(rule = r8) x =
  { field = Predicted x; provenance = prov; rule }
;;

let raw field = { field; provenance = Original; rule = r8 }

(* One sequenced ticker message every [every] ms from 11:50 to 12:30; the
   funding field is present only where [fund] says so. *)
let stream ?(from = hm 11 50) ?(until = hm 12 30) ~every ~fund venue =
  List.init
    (((until - from) / every) + 1)
    (fun i ->
       let e = from + (i * every) in
       mk ?funding:(fund e) venue i e)
;;

let at_every period offset x e = if e mod period = offset then Some (pub x) else None
let at_times ts x e = if List.mem e ts then Some (pub x) else None

let exch_of m =
  match m.ts_exch_ms with
  | Native e | Fallback e -> e
  | Missing -> min_int
;;

let flag e status msgs =
  List.map (fun m -> if exch_of m = e then { m with status; quote = false } else m) msgs
;;

let cut lo hi msgs =
  List.filter
    (fun m ->
       let e = exch_of m in
       e <= lo || e >= hi)
    msgs
;;

let leg d v =
  match List.assoc_opt v d.legs with
  | Some (Ok l) -> Some l
  | Some (Error _) | None -> None
;;

let leg_err d v =
  match List.assoc_opt v d.legs with
  | Some (Error e) -> Some e
  | Some (Ok _) | None -> None
;;

let ingest_excl p e =
  List.fold_left
    (fun a g -> a + Option.value ~default:0 (List.assoc_opt e g.excluded))
    0
    p.ingest
;;

let seen = ref []

let report ?(c = cfg) msgs times =
  match run c (prepare c msgs) ~syms:[ sym0 ] ~times with
  | Ok r ->
    seen := r :: !seen;
    r
  | Error e -> failwith e
;;

let gate r name = List.find (fun g -> g.name = name) r.gates
let excl r name e = Option.value ~default:0 (List.assoc_opt e (gate r name).excluded)

let print_report title r =
  Printf.printf "-- report: %s\n" title;
  List.iter print_endline (render r)
;;

let accounted r =
  let total g = List.fold_left (fun a (_, n) -> a + n) 0 g.excluded in
  List.for_all (fun g -> g.available = g.matched + total g) r.gates
;;

let family g = List.hd (String.split_on_char '.' g.name)

let rec chained = function
  | a :: (b :: _ as rest) ->
    (family a <> family b || b.available = a.matched) && chained rest
  | _ -> true
;;

let bits x = Marshal.to_string x [ Marshal.No_sharing ]

(* Shared three-venue fixture: constant rates, so true dispersion change is 0.
   OKX publishes 125 s and 8 s before each decision; Bybit 3 s before. *)
let decisions = [ hm 12 0; hm 12 15; hm 12 30 ]
let binance_base = stream ~every:500 ~fund:(at_every 1_000 0 8.) Binance
let okx_pubs = List.concat_map (fun d -> [ d - 125_000; d - 8_000 ]) decisions
let okx_base = stream ~every:500 ~fund:(at_times okx_pubs 6.) Okx
let bybit_base = stream ~every:250 ~fund:(at_every 20_000 17_000 10.) Bybit
let base_feed = binance_base @ okx_base @ bybit_base

let () =
  section "protocol";
  List.iter (Printf.printf "rule: %s\n") rules;
  check "default config valid" (validate default_config = Ok ());
  check
    "invalid config rejected"
    (Result.is_error (validate { cfg with quote_cap_ms = 0 })
     && Result.is_error (validate { cfg with peers = [ Binance ] })
     && Result.is_error (validate (with_symmetric_delay cfg (-1))))
;;

(* R1: three clocks. *)
let () =
  section "R1 exchange, capture and receipt clocks";
  let t = hm 12 0
  and e1 = hms 11 59 59 in
  let edit f = List.map (fun m -> if exch_of m = e1 then f m else m) binance_base in
  let age_at msgs t =
    Option.map
      (fun l -> l.l_funding_age)
      (leg (decide cfg (prepare cfg msgs) sym0 t) Binance)
  in
  check "baseline: original publication age 1000 ms" (age_at binance_base t = Some 1_000);
  check
    "baseline: every message passes the clock gate"
    (ingest_excl (prepare cfg binance_base) Missing_clock = 0
     && ingest_excl (prepare cfg binance_base) Fallback_clock = 0);
  List.iter
    (fun (name, f, reason) ->
       let msgs = edit f in
       check
         (name ^ ": rejected, older publication used (age 2000 ms)")
         (age_at msgs t = Some 2_000 && ingest_excl (prepare cfg msgs) reason = 1))
    [ "missing exchange clock", (fun m -> { m with ts_exch_ms = Missing }), Missing_clock
    ; "missing capture clock", (fun m -> { m with ts_cap_ms = Missing }), Missing_clock
    ; "missing receipt clock", (fun m -> { m with ts_recv_ms = Missing }), Missing_clock
    ; ( "fallback exchange clock (copied capture)"
      , (fun m -> { m with ts_exch_ms = Fallback (e1 + 20) })
      , Fallback_clock )
    ; ( "fallback receipt clock"
      , (fun m -> { m with ts_recv_ms = Fallback (e1 + 20) })
      , Fallback_clock )
    ; ( "receipt before capture beyond skew"
      , (fun m -> { m with ts_recv_ms = Native (e1 - 2_000) })
      , Clock_order )
    ];
  let early m =
    { m with
      ts_exch_ms = Native (t + 400)
    ; ts_cap_ms = Native (t + 300)
    ; ts_recv_ms = Native (t - 100)
    }
  in
  check
    "early receipt stamp cannot make a message known before its exchange time"
    (age_at (edit early) t = Some 2_000 && age_at (edit early) (t + 400) = Some 0)
;;

(* R2 + R3a: feasibility section 3, stale or forward-filled peer. *)
let () =
  section "R2/R3a stale peer funding: spurious +1.0 bp/h";
  let truth e = if e < hm 12 14 then 8. else 16. in
  let binance =
    stream
      ~every:500
      ~fund:(fun e -> if e mod 1_000 = 0 then Some (pub (truth e)) else None)
      Binance
  in
  let pubs_at = [ hms 11 59 50; hms 12 13 30 ] in
  let delta = stream ~every:100 ~fund:(at_times pubs_at 8.) Bybit in
  let csv =
    stream
      ~every:100
      ~fund:(fun e ->
        Some (pub ~prov:(if List.mem e pubs_at then Original else Carried) 8.))
      Bybit
  in
  let slow = stream ~every:1_000 ~fund:(at_times pubs_at 8.) Bybit in
  let c1 = { cfg with peers = [ Bybit ] } in
  let t0 = hm 12 0
  and t1 = hm 12 15 in
  let show = function
    | Some (a, b) -> Printf.sprintf "age=%dms %+.2fbp/h" a b
    | None -> "none"
  in
  List.iter
    (fun (name, feed) ->
       let p = prepare c1 (binance @ feed) in
       List.iter
         (fun t ->
            Printf.printf
              "%-5s t=%d naive binance %s bybit %s | original-field bybit %s\n"
              name
              t
              (show (naive_leg c1 p sym0 t Binance))
              (show (naive_leg c1 p sym0 t Bybit))
              (match leg (decide c1 p sym0 t) Bybit with
               | Some l -> Printf.sprintf "age=%dms %+.2fbp/h" l.l_funding_age (bph l)
               | None -> "excluded"))
         [ t0; t1 ])
    [ "delta", delta; "csv", csv ];
  let jump feed =
    let p = prepare c1 (binance @ feed) in
    match naive_dispersion c1 p sym0 t0, naive_dispersion c1 p sym0 t1 with
    | Some a, Some b -> Some (b -. a)
    | _ -> None
  in
  check "naive, 100 ms delta last-update age: +1.0 bp/h jump" (jump delta = Some 1.0);
  check "naive, CSV forward-fill: +1.0 bp/h jump" (jump csv = Some 1.0);
  check
    "naive age at 12:15 is the last unrelated row (100 ms)"
    (naive_leg c1 (prepare c1 csv) sym0 t1 Bybit = Some (100, 1.0)
     && naive_leg c1 (prepare c1 delta) sym0 t1 Bybit = Some (100, 1.0));
  let age feed =
    Option.map
      (fun l -> l.l_funding_age)
      (leg (decide c1 (prepare c1 (binance @ feed)) sym0 t1) Bybit)
  in
  check
    "original-field age at 12:15 is 90 s for delta, CSV and 1 s ticker alike"
    (age delta = Some 90_000 && age csv = Some 90_000 && age slow = Some 90_000);
  check
    "deltas omitting fundingRate are not publications"
    (ingest_excl (prepare c1 delta) Field_omitted = List.length delta - 2);
  check
    "forward-filled CSV values are not publications"
    (ingest_excl (prepare c1 csv) Carried_value = List.length csv - 2);
  let times = [ t0; t1 ] in
  let r = report ~c:c1 (binance @ delta) times in
  print_report "stale peer, baseline caps" r;
  check
    "120 s cap admits the 90 s peer at both endpoints"
    ((gate r "pair.peer").matched = 2);
  check
    "change flagged unrefreshed (skew 89 s), coverage failure not metric"
    (excl r "change.age_skew" Unrefreshed = 1
     && r.outcome = Coverage_failure "change.age_skew");
  let loose = report ~c:{ c1 with age_skew_ms = max_int } (binance @ delta) times in
  check
    "without the skew flag the 120 s cap alone keeps the +1.0 bp/h jump"
    (loose.changes = [ sym0, t1, Ok 1.0 ]);
  let tight = report ~c:{ c1 with funding_cap_ms = 60_000 } (binance @ delta) times in
  print_report "stale peer, 60 s funding cap" tight;
  check
    "60 s funding cap rejects the 90 s peer at 12:15"
    (excl tight "leg.funding_age" Funding_stale = 1
     && excl tight "pair.peer" No_valid_peer = 1
     && tight.outcome = Coverage_failure "change.endpoints")
;;

(* R3b: interval change with unchanged quoted rate. *)
let () =
  section "R3b interval change 8h -> 4h, quoted rate stays +8 bps";
  let okx =
    stream
      ~every:500
      ~fund:(fun e ->
        if e mod 30_000 = 0
        then Some (pub ~rule:(if e < hm 12 7 then r8 else r4) 8.)
        else None)
      Okx
  in
  let feed = binance_base @ okx in
  let c2 = { cfg with peers = [ Okx ] } in
  let p = prepare c2 feed in
  let nb t = Option.map snd (naive_leg c2 p sym0 t Okx) in
  Printf.printf
    "naive okx rate/N: 12:00 %s, 12:15 %s bp/h\n"
    (Option.fold ~none:"none" ~some:(Printf.sprintf "%+.2f") (nb (hm 12 0)))
    (Option.fold ~none:"none" ~some:(Printf.sprintf "%+.2f") (nb (hm 12 15)));
  check
    "naive rate/N jumps +1.0 -> +2.0 bp/h"
    (nb (hm 12 0) = Some 1.0 && nb (hm 12 15) = Some 2.0);
  let r = report ~c:c2 feed decisions in
  print_report "interval change, unreconciled" r;
  check
    "rule change logged once and isolated"
    (r.rule_log
     = [ { rc_venue = Okx
         ; rc_sym = sym0
         ; rc_known = hm 12 7 + 50
         ; rc_from = r8
         ; rc_to = r4
         ; rc_reconciled = false
         }
       ]);
  check
    "unreconciled 4h rule excludes okx legs; no metric"
    (excl r "leg.rule" Rule_unreconciled = 2
     && r.outcome = Coverage_failure "change.endpoints");
  let c2r = { c2 with reconciled = (Okx, r4) :: c2.reconciled } in
  let rr = report ~c:c2r feed decisions in
  print_report "interval change, 4h rule reconciled" rr;
  check
    "reconciled: straddling change isolated, same-rule change = 0.0"
    (rr.changes = [ sym0, hm 12 15, Error Rule_straddle; sym0, hm 12 30, Ok 0.0 ]
     && List.map (fun x -> x.rc_reconciled) rr.rule_log = [ true ])
;;

(* R4: no substitution. *)
let () =
  section "R4 invalid funding substitutions";
  let c3 = { cfg with peers = [ Okx ] } in
  let t = hm 12 0 in
  let with_okx fund = binance_base @ stream ~every:500 ~fund Okx in
  List.iter
    (fun (name, f, reason) ->
       let only e = if e mod 30_000 = 0 then Some (raw f) else None in
       let p = prepare c3 (with_okx only) in
       check
         (name ^ " never substitutes for predicted")
         (leg_err (decide c3 p sym0 t) Okx = Some Missing_predicted
          && ingest_excl p reason > 0))
    [ "okx nextFundingRate", Okx_next 8., Unsupported_next
    ; "okx settFundingRate", Okx_settled 8., Settlement_rate
    ; "final funding", Final 8., Final_substitution
    ];
  let mixed e =
    if e mod 60_000 = 0
    then Some (pub 8.)
    else if e mod 60_000 = 30_000
    then Some (raw (Okx_settled 20.))
    else None
  in
  check
    "later settlement rate neither replaces nor refreshes the predicted rate"
    (match leg (decide c3 (prepare c3 (with_okx mixed)) sym0 t) Okx with
     | Some l -> l.l_rate = 8. && l.l_funding_age = 60_000
     | None -> false);
  let blank e =
    if e = hms 11 59 0
    then Some (pub 8.)
    else if e = hms 11 59 30
    then Some (raw Predicted_blank)
    else None
  in
  let pb = prepare c3 (with_okx blank) in
  check
    "blank predicted stays missing, no fallback to the older value"
    (leg_err (decide c3 pb sym0 t) Okx = Some Missing_predicted
     && Option.is_some (leg (decide c3 pb sym0 (hms 11 59 15)) Okx))
;;

(* R5: quote-age gating decoupled from funding delay. *)
let () =
  section "R5 quote-age gating vs funding-delay stress";
  let base = report base_feed decisions in
  print_report "three-venue baseline" base;
  check
    "baseline: 9/9 legs matched, 2 changes computed"
    ((gate base "leg.rule").matched = 9
     &&
     match base.outcome with
     | Computed s -> s.n_changes = 2 && s.max_abs_change_bph = 0.
     | Coverage_failure _ -> false);
  List.iter
    (fun (shift, cap, expect) ->
       let c = { cfg with feed_shift_ms = shift; quote_cap_ms = cap } in
       let r = report ~c base_feed decisions in
       let q = gate r "leg.quote_age" in
       Printf.printf "full-feed shift=+%dms quote_cap=%dms: %s\n" shift cap (gate_line q);
       check
         (Printf.sprintf "shift +%d ms, cap %d ms: %d/9 quotes" shift cap expect)
         (q.available = 9 && q.matched = expect);
       if shift >= cap
       then
         check
           (Printf.sprintf "shift %d >= cap %d: 100%% disqualified" shift cap)
           (excl r "leg.quote_age" Quote_stale = 9
            && r.outcome = Coverage_failure "leg.quote_age"))
    [ 0, 2_000, 9
    ; 0, stress_quote_cap_ms, 9
    ; 500, 2_000, 9
    ; 500, stress_quote_cap_ms, 3
    ; 1_000, 2_000, 9
    ; 1_000, stress_quote_cap_ms, 0
    ; 2_000, 2_000, 0
    ; 2_000, stress_quote_cap_ms, 0
    ];
  let same r g = gate r g = gate base g in
  check "symmetric delay grid is 0.5/2/10 s" (symmetric_delays_ms = [ 500; 2_000; 10_000 ]);
  List.iter2
    (fun d stale ->
       let r = report ~c:(with_symmetric_delay cfg d) base_feed decisions in
       Printf.printf
         "funding delay +%dms symmetric: %s | %s\n"
         d
         (gate_line (gate r "leg.funding_age"))
         (outcome_line r.outcome);
       check
         (Printf.sprintf "+%d ms funding delay: quote gates unchanged" d)
         (same r "leg.venue_status" && same r "leg.quote_age");
       check
         (Printf.sprintf "+%d ms funding delay: %d stale publications" d stale)
         (excl r "leg.funding_age" Funding_stale = stale
          &&
          match r.outcome with
          | Computed s -> s.max_abs_change_bph = 0.
          | Coverage_failure _ -> false))
    symmetric_delays_ms
    [ 0; 0; 3 ];
  let ca = with_peer_delay cfg Bybit asymmetric_delay_ms in
  let ra = report ~c:ca base_feed decisions in
  let legs_of r v = List.map (fun d -> List.assoc v d.legs) r.decisions in
  let ages r =
    List.map
      (function
        | Ok l -> l.l_funding_age, l.l_quote_age
        | Error _ -> -1, -1)
      (legs_of r Bybit)
  in
  Printf.printf
    "funding delay +%dms bybit only: %s\n"
    asymmetric_delay_ms
    (gate_line (gate ra "leg.funding_age"));
  check
    "asymmetric +5 s on bybit: binance and okx legs bit-identical"
    (bits (legs_of ra Binance) = bits (legs_of base Binance)
     && bits (legs_of ra Okx) = bits (legs_of base Okx));
  check
    "asymmetric +5 s: bybit funding age 3 s -> 23 s, quote age unchanged"
    (ages base = [ 3_000, 250; 3_000, 250; 3_000, 250 ]
     && ages ra = [ 23_000, 250; 23_000, 250; 23_000, 250 ])
;;

(* R6: causal outages. *)
let () =
  section "R6 causal venue outages";
  let silent = cut (hms 12 14 30) (hms 12 14 35 + 500) okx_base in
  let up msgs t = venue_up cfg (prepare cfg msgs) Okx t in
  let lq = hms 12 14 30 + 50
  and r0 = hms 12 14 35 + 550 in
  let s0 = hm 11 50 + 50 in
  check
    "cold start needs 60 s sequenced history"
    ((not (up okx_base (s0 + 59_999))) && up okx_base (s0 + 60_000));
  check "quote silence 4999 ms: still up" (up silent (lq + 4_999));
  check "quote silence 5000 ms: excluded" (not (up silent (lq + 5_000)));
  check "recovery 59999 ms: still excluded" (not (up silent (r0 + 59_999)));
  check "recovery 60000 ms: re-entered" (up silent (r0 + 60_000));
  check
    "decision at 12:15 during recovery: okx excluded as outage"
    (leg_err (decide cfg (prepare cfg silent) sym0 (hm 12 15)) Okx = Some Outage);
  let gapped = List.filter (fun m -> exch_of m <> hm 12 15) silent in
  let r1 = hm 12 15 + 550 in
  check
    "sequence gap during recovery restarts the 60 s clock"
    ((not (up gapped (r0 + 60_000)))
     && (not (up gapped (r1 + 59_999)))
     && up gapped (r1 + 60_000));
  let f0 = hm 12 20 in
  List.iter
    (fun (name, st) ->
       let msgs = flag f0 st okx_base in
       check
         (name ^ ": excluded on receipt, 60 s recovery")
         (up msgs (f0 + 49)
          && (not (up msgs (f0 + 50)))
          && (not (up msgs (f0 + 550 + 59_999)))
          && up msgs (f0 + 550 + 60_000)))
    [ "disconnect", Disconnect; "auction", Auction; "suspension", Suspended ];
  let one = flag f0 Error_flag okx_base in
  let two = flag (f0 + 500) Error_flag one in
  check "single error flag: no outage" (up one (f0 + 50) && up one (f0 + 1_000));
  check
    "two consecutive error flags: outage, 60 s recovery"
    (up two (f0 + 50)
     && (not (up two (f0 + 550)))
     && (not (up two (f0 + 1_050 + 59_999)))
     && up two (f0 + 1_050 + 60_000));
  let sym2 = "SYN2-USDT" in
  let two_sym =
    List.init
      (((hm 12 30 - hm 11 50) / 250) + 1)
      (fun i ->
         let e = hm 11 50 + (i * 250) in
         let sym = if i mod 2 = 0 then sym0 else sym2 in
         let quiet = sym = sym0 && e > hms 12 14 50 && e < hms 12 15 10 in
         mk
           ~sym
           ~quote:(not quiet)
           ?funding:(if sym = sym0 && e mod 30_000 = 0 then Some (pub 6.) else None)
           Okx
           i
           e)
  in
  let p2 = prepare cfg two_sym in
  check
    "venue-wide: one quiet symbol is quote staleness, not an outage"
    (venue_up cfg p2 Okx (hm 12 15)
     && leg_err (decide cfg p2 sym0 (hm 12 15)) Okx = Some Quote_stale
     && Option.is_some (leg (decide cfg p2 sym0 (hm 12 16)) Okx));
  (* Zero lookahead on a feed with silence, recovery and a disconnect. *)
  let lk = binance_base @ flag (hm 12 20) Disconnect silent @ bybit_base in
  let probes =
    [ hm 12 0
    ; hm 12 5
    ; hms 12 14 33
    ; hms 12 14 36
    ; hm 12 15
    ; hms 12 15 36
    ; hm 12 20 + 50
    ; hm 12 21
    ; hm 12 30
    ]
  in
  let known_raw m =
    match m.ts_exch_ms, m.ts_cap_ms, m.ts_recv_ms with
    | Native e, Native k, Native r -> Some (max e (max k r))
    | _ -> None
  in
  let future t m =
    match known_raw m with
    | Some k -> k > t
    | None -> true
  in
  let mutate t =
    List.map
      (fun m ->
         if future t m
         then
           { m with
             seq = m.seq + 7
           ; quote = not m.quote
           ; status = Disconnect
           ; funding = Some (pub ~rule:r4 99.)
           }
         else m)
      lk
  in
  let drop t = List.filter (fun m -> not (future t m)) lk in
  let snapshot c msgs ts =
    let p = prepare c msgs in
    let ups t = List.map (fun v -> venue_up c p v t) all_venues in
    List.map (fun t -> t, bits (decide c p sym0 t, ups t)) ts
  in
  List.iter
    (fun (name, c) ->
       let full = snapshot c lk probes in
       let upto t = List.filter (fun t' -> t' <= t) probes in
       let past t = List.filter (fun (t', _) -> t' <= t) full in
       check
         (name ^ ": mutating or deleting messages after t: decisions <= t bit-identical")
         (List.for_all
            (fun t ->
               snapshot c (mutate t) (upto t) = past t
               && snapshot c (drop t) (upto t) = past t)
            probes);
       check
         (name ^ ": mutation changes some later decision (not vacuous)")
         (List.exists (fun t -> snapshot c (mutate t) probes <> full) probes))
    [ "baseline", cfg
    ; "funding delay +2000", with_symmetric_delay cfg 2_000
    ; "feed shift +1000", { cfg with feed_shift_ms = 1_000 }
    ]
;;

(* R7: accounting and structured coverage failure. *)
let () =
  section "R7 gate accounting and coverage failure";
  let fallback =
    List.map
      (fun m ->
         if m.venue = Binance then { m with ts_exch_ms = Fallback (exch_of m) } else m)
      base_feed
  in
  let r = report fallback decisions in
  print_report "binance clocks all fallback" r;
  check
    "all-fallback binance: coverage failure at pair.binance, all messages counted"
    (r.outcome = Coverage_failure "pair.binance"
     && excl r "ingest.clocks" Fallback_clock = List.length binance_base);
  let short =
    List.filter (fun m -> m.venue <> Binance || exch_of m <= hm 12 5) base_feed
  in
  let r2 = report short decisions in
  print_report "disjoint endpoints" r2;
  check
    "disjoint endpoints: coverage failure at change.endpoints, not a zero metric"
    (r2.outcome = Coverage_failure "change.endpoints" && (gate r2 "pair.peer").matched = 1);
  let r3 = report [] decisions in
  check
    "empty feed: coverage failure at ingest.clocks"
    (r3.outcome = Coverage_failure "ingest.clocks");
  check
    "every gate reported, in order, before the metric"
    (List.map (fun g -> g.name) r.gates = gate_names);
  check
    "deterministic report"
    (render (report base_feed decisions) = render (report base_feed decisions))
;;

let () =
  section "summary";
  check
    "available = matched + excluded at every gate of every report"
    (List.for_all accounted !seen);
  check
    "each gate's available = previous gate's matched within a stage"
    (List.for_all (fun r -> chained r.gates) !seen);
  Printf.printf
    "%d report(s) audited, %d check(s), %d failure(s)\n"
    (List.length !seen)
    !n_checks
    !failures;
  if !failures > 0 then exit 1
;;

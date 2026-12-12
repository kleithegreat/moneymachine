(* Checks for Imbalance: timing rules on hand fixtures, then planted/noise
   controls and stresses on fixed-seed synthetic books. *)

open Imbalance

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let c = default_config
let t = 1_000_000

let mk seq ev rcv mid bid ask =
  { seq; event_ms = ev; receipt_ms = rcv; mid_ticks = mid; bid_sz = bid; ask_sz = ask }
;;

let prep ?(cfg = c) qs = prepare cfg { day_index = 0; start_ms = 0; quotes = qs }
let fc ?(cfg = c) qs = forecast_at cfg (prep ~cfg qs) t

let outcome qs =
  let p = prep qs in
  match forecast_at c p t with
  | Ok f -> Some (resolve c p f)
  | Error _ -> None
;;

let seq_of = function
  | Ok f -> Some f.feature_seq
  | Error _ -> None
;;

let q0 = mk 0 (t - 3_000) (Some (t - 2_900)) 100 2. 2.
let q1 = mk 1 (t - 1_000) (Some (t - 900)) 100 3. 1.
let q2 = mk 2 (t + 60_000) (Some (t + 60_100)) 102 1. 3.
let q3 = mk 3 (t - 200) (Some (t - 100)) 100 1. 9.

let () =
  check "validate default" (validate c = Ok ());
  check
    "reject overlapping labels"
    (Result.is_error (validate { c with step_ms = 30_000 }));
  check
    "reject stale >= horizon"
    (Result.is_error (validate { c with stale_ms = 60_000 }));
  (* E1 replay: only the later frame differs. *)
  check
    "single-snapshot imbalance"
    (match fc [ q1 ] with
     | Ok f -> f.p_imbalance = 0.75 && f.mid0 = 100 && f.lag_fallback && f.p_lagged = 0.5
     | Error _ -> false);
  check
    "later frame change or removal leaves forecast"
    (fc [ q1; q2 ] = fc [ q1; { q2 with mid_ticks = 98 } ] && fc [ q1; q2 ] = fc [ q1 ]);
  check
    "outcome follows settlement"
    (outcome [ q1; q2 ] = Some (Ok 1)
     && outcome [ q1; { q2 with mid_ticks = 98 } ] = Some (Ok 0));
  check "missing settlement is stale_outcome" (outcome [ q1 ] = Some (Error Stale_outcome));
  check
    "late settlement is stale_outcome"
    (outcome [ q1; { q2 with receipt_ms = Some (t + 66_000) } ]
     = Some (Error Stale_outcome));
  check
    "unchanged outcome excluded"
    (outcome [ q1; { q2 with mid_ticks = 100 } ] = Some (Error Unchanged));
  (* Delayed feature. *)
  check
    "quote received after t ignored"
    (fc [ q1; { q3 with receipt_ms = Some (t + 500) } ] = fc [ q1 ]);
  check "quote received before t used" (seq_of (fc [ q1; q3 ]) = Some 3);
  check
    "injected lag defers known"
    (seq_of (fc ~cfg:{ c with lag_ms = 1_000 } [ q0; q1; q3 ]) = Some 0);
  check
    "negative clock skew cannot consume the added lag"
    (fc ~cfg:{ c with lag_ms = 1_000 } [ { q3 with receipt_ms = Some (t - 2_000) } ]
     = Error Missing_feature);
  (* Out of order: q4 arrives last but is older than q3. *)
  let q4 = mk 4 (t - 500) (Some (t - 50)) 100 5. 5. in
  check "latest by event, not latest arrival" (seq_of (fc [ q1; q3; q4 ]) = Some 3);
  check "out-of-order arrival counted" ((prep [ q1; q3; q4 ]).n_out_of_order = 1);
  (* Missing receipt. *)
  let nr = { q1 with receipt_ms = None } in
  check
    "missing receipt never known"
    (fc [ nr ] = Error Missing_feature && (prep [ nr ]).n_missing_receipt = 1);
  check "missing receipt falls back to older known" (seq_of (fc [ q0; nr ]) = Some 0);
  (* Stale and invalid. *)
  check
    "stale feature"
    (fc [ mk 5 (t - 6_000) (Some (t - 5_900)) 100 1. 1. ] = Error Stale_feature);
  check
    "invalid book"
    (fc [ { q1 with bid_sz = 0.; ask_sz = 0. } ] = Error Invalid_book
     && fc [ { q1 with bid_sz = -1.; ask_sz = 3. } ] = Error Invalid_book);
  (* Duplicates. *)
  let pd = prep [ q1; { q1 with receipt_ms = Some (t - 500) } ] in
  check "duplicate dropped" (pd.n_dup = 1 && pd.n_conflict = 0 && Array.length pd.book = 1);
  let early = { q1 with receipt_ms = Some (t - 950); mid_ticks = 101 } in
  let pc = prep [ q1; early ] in
  check "conflicting duplicate counted" (pc.n_dup = 1 && pc.n_conflict = 1);
  let mid_of = function
    | Ok f -> f.mid0
    | Error _ -> -1
  in
  check
    "earliest-known copy kept"
    (mid_of (fc [ q1; early ]) = 101
     && mid_of (fc [ q1; { early with receipt_ms = Some (t + 10) } ]) = 100);
  (* Lagged direction. *)
  let prior mid ev rcv = mk 6 ev (Some rcv) mid 1. 1. in
  let pl qs =
    match fc qs with
    | Ok f -> Some (f.p_lagged, f.lag_fallback)
    | Error _ -> None
  in
  check
    "lagged after up"
    (pl [ prior 99 (t - 61_000) (t - 60_900); q1 ] = Some (0.6, false));
  check
    "lagged after down"
    (pl [ prior 101 (t - 61_000) (t - 60_900); q1 ] = Some (0.4, false));
  check
    "stale prior falls back"
    (pl [ prior 99 (t - 70_000) (t - 69_900); q1 ] = Some (0.5, true));
  check
    "prior known after t falls back"
    (pl [ prior 99 (t - 61_000) (t + 1); q1 ] = Some (0.5, true))
;;

let summ ?(cfg = c) s =
  match run cfg (synthetic c s) with
  | Ok x -> x
  | Error e -> failwith e
;;

let exc s e = List.assoc e s.excluded

let accounted s =
  s.n_grid = s.n_matched + List.fold_left (fun a (_, k) -> a + k) 0 s.excluded
;;

let beats d k =
  match d.se with
  | Some se -> d.mean +. (k *. se) < 0.
  | None -> false
;;

let () =
  let s = default_synth in
  let planted = summ s in
  let noise = summ { s with control = Noise } in
  check "grid accounting" (accounted planted && accounted noise);
  check
    "defects exercised"
    (planted.n_duplicates > 0
     && planted.n_missing_receipt > 0
     && planted.n_out_of_order > 0
     && exc planted Stale_feature > 0
     && exc planted Unchanged > 0);
  check
    "noise twin paired"
    (planted.excluded = noise.excluded && planted.n_matched = noise.n_matched);
  check
    "planted: imbalance beats constant by 3 SE"
    (beats planted.imbalance_minus_constant 3.);
  check
    "noise: imbalance does not beat constant by 2 SE"
    (not (beats noise.imbalance_minus_constant 2.));
  check "deterministic seed" (summ s = planted);
  check "seed matters" (summ { s with seed = 2 } <> planted);
  (* Delay stresses. *)
  let lagged = summ ~cfg:{ c with lag_ms = 6_000 } s in
  check
    "lag beyond stale leaves no forecast"
    (lagged.n_matched = 0 && exc lagged Stale_feature = lagged.n_grid);
  let lag2 = { c with lag_ms = 2_000 } in
  let d0 = List.hd (synthetic c s) in
  let p2 = prepare lag2 d0 in
  check
    "lagged features predate t - lag"
    (List.for_all
       (fun t ->
          match forecast_at lag2 p2 t with
          | Ok f -> f.feature_event_ms <= t - 2_000
          | Error _ -> true)
       (grid lag2 d0));
  check
    "planted survives 2 s lag by 2 SE"
    (beats (summ ~cfg:lag2 s).imbalance_minus_constant 2.);
  let none = summ { s with p_missing_receipt = 1.0; days = 2 } in
  check
    "all receipts missing"
    (none.n_matched = 0 && exc none Missing_feature = none.n_grid);
  (* Future mutation and deletion: anything not known by t. *)
  let p0 = prepare c d0 in
  let ts = List.filteri (fun i _ -> i mod 10 = 0) (grid c d0) in
  let future t q =
    match known_ms c q with
    | Some k -> k > t
    | None -> true
  in
  let mutate t =
    { d0 with
      quotes =
        List.map
          (fun q ->
             if future t q
             then
               { q with
                 mid_ticks = q.mid_ticks + 1_000
               ; bid_sz = q.ask_sz
               ; ask_sz = q.bid_sz +. 5.
               }
             else q)
          d0.quotes
    }
  in
  let drop t = { d0 with quotes = List.filter (fun q -> not (future t q)) d0.quotes } in
  check
    "future mutation/deletion leaves forecasts"
    (List.for_all
       (fun t ->
          let f = forecast_at c p0 t in
          f = forecast_at c (prepare c (mutate t)) t
          && f = forecast_at c (prepare c (drop t)) t)
       ts);
  check
    "mutation test is not vacuous"
    (List.exists
       (fun t ->
          match forecast_at c p0 t with
          | Ok f -> resolve c p0 f <> resolve c (prepare c (mutate t)) f
          | Error _ -> false)
       ts)
;;

let () =
  Printf.printf "%d failure(s)\n" !failures;
  if !failures > 0 then exit 1
;;

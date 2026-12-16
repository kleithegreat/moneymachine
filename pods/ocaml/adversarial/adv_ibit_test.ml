(* Generated hostile cases for the H-1 IBIT admission, cost and quote-label modules
   (Ibit_admit, Ibit_cost, Ibit_quotes): decimal text damage, scale invariance, equal
   timestamps, duplicates, permutations, DST and close boundaries and clock overflow.
   Every timestamp and price is constructed here. *)

open Adv
module H = Hl_flow_shock
module A = Ibit_admit
module C = Ibit_cost
module Qt = Ibit_quotes

let day = 86_400_000
let d y m dd = H.days_of_civil y m dd

(* ---- Ibit_cost ---- *)

let price s =
  match C.price_of_string s with
  | Ok p -> p
  | Error e -> failwith (C.price_error_name e)
;;

let test_price_text () =
  let st = rng "cost-price-text" in
  (* Random valid decimals round-trip to their exact micros. *)
  check
    "3000 random decimals up to $10,000 parse to exact micro-dollars"
    (List.for_all
       (fun _ ->
          let whole = 1 + Random.State.int st 9_999 in
          let digits = Random.State.int st 7 in
          let frac = Random.State.int st (int_of_float (10. ** float_of_int digits)) in
          let s =
            if digits = 0
            then string_of_int whole
            else Printf.sprintf "%d.%0*d" whole digits frac
          in
          let scale = int_of_float (10. ** float_of_int (6 - digits)) in
          C.price_of_string s = Ok (price s)
          && C.micros (price s) = (whole * 1_000_000) + (frac * scale))
       (List.init 3_000 Fun.id));
  List.iter
    (fun s ->
       check
         (Printf.sprintf "price %S refused" s)
         (no_raise (fun () -> C.price_of_string s)
          && Result.is_error (C.price_of_string s)))
    [ ""
    ; "."
    ; ".5"
    ; "-1"
    ; "+1"
    ; "1e2"
    ; "1.2.3"
    ; " 1"
    ; "1 "
    ; "0x10"
    ; "1_0"
    ; "nan"
    ; "inf"
    ; "0"
    ; "0.000000"
    ; "0.0000001"
    ; "1.0000001"
    ; "9999999999"
    ; "99999999999999999999"
    ; "1,5"
    ; "١"
    ];
  (* Damaged valid prices: never an exception, and any accepted text is plain decimal. *)
  let base = [ "100.01"; "99.99"; "0.000001"; "999999999.999999"; "45.5" ] in
  let plain s =
    s <> ""
    && String.for_all (fun c -> (c >= '0' && c <= '9') || c = '.') s
    && List.length (String.split_on_char '.' s) <= 2
    && s.[0] <> '.'
  in
  check
    "2000 damaged price texts never raise; accepted ones are plain decimals"
    (List.for_all
       (fun _ ->
          let s = pick st base in
          let b = Bytes.of_string s in
          let i = Random.State.int st (Bytes.length b) in
          Bytes.set b i "0123456789.-+e x".[Random.State.int st 16];
          let s = Bytes.to_string b in
          no_raise (fun () -> C.price_of_string s)
          &&
          match C.price_of_string s with
          | Ok _ -> plain s
          | Error _ -> true)
       (List.init 2_000 Fun.id));
  check
    "prices above $10,000 are refused as too large, never clamped"
    (List.for_all
       (fun s ->
          match C.price_of_string s with
          | Error (C.Too_large _) -> true
          | _ -> false)
       [ "10000.000001"; "10001"; "975936.9"; "9999999999" ]
     && Result.is_ok (C.price_of_string "10000"))
;;

let mark bid ask = { C.bid = price bid; ask = price ask }

(* Exact bp arithmetic is invariant to a common price scale: x10 and x100 the micros of
   every quote leave every term unchanged. *)
let test_cost_scale () =
  let st = rng "cost-scale" in
  let rand_mark () =
    (* x100 must stay within the $10,000 price cap. *)
    let bid = 1 + Random.State.full_int st ((C.max_micros / 100) - 50_001) in
    let spread = 1 + Random.State.int st 50_000 in
    bid, bid + spread
  in
  let of_micros (b, a) k =
    { C.bid = price (Printf.sprintf "%d.%06d" (b * k / 1_000_000) (b * k mod 1_000_000))
    ; ask = price (Printf.sprintf "%d.%06d" (a * k / 1_000_000) (a * k mod 1_000_000))
    }
  in
  check
    "2000 random round trips equal under x10 and x100 price scaling"
    (List.for_all
       (fun _ ->
          let e = rand_mark ()
          and x = rand_mark () in
          let r k =
            C.round_trip ~entry:(of_micros e k) ~exit:(of_micros x k) ~additions:[]
          in
          r 1 = r 10 && r 1 = r 100)
       (List.init 2_000 Fun.id));
  check
    "spec example 99.99/100.01 -> 100.11/100.13 is 10 bp touch, 5.76 bp net"
    (match
       C.round_trip
         ~entry:(mark "99.99" "100.01")
         ~exit:(mark "100.11" "100.13")
         ~additions:[]
     with
     | Ok b -> Q.equal b.touch (Q.of_int 10) && Q.equal b.net (Q.of_ints 576 100)
     | Error _ -> false);
  check
    "locked and crossed quotes refused on either leg"
    (Result.is_error
       (C.round_trip ~entry:(mark "100" "100") ~exit:(mark "100" "100.01") ~additions:[])
     && Result.is_error
          (C.round_trip
             ~entry:(mark "100" "100.01")
             ~exit:(mark "100.02" "100.01")
             ~additions:[]))
;;

(* ---- Ibit_quotes ---- *)

let t0 = (d 2026 6 22 * day) + (14 * 3_600_000)

let quote ?(bs = Some 500) ?(as_ = Some 500) ?(ex = true) bid ask =
  { Qt.bid = price bid; ask = price ask; bid_size = bs; ask_size = as_; executable = ex }
;;

let ev seq event_ms ?(avail = Some event_ms) kind =
  { Qt.seq; event_ms; avail_ms = avail; kind }
;;

let feed evs =
  match Qt.feed evs with
  | Ok f -> f
  | Error es -> failwith (String.concat "," (List.map Qt.feed_error_name es))
;;

let test_quote_staleness () =
  let f = feed [ ev 1 t0 (Qt.Quote (quote "99.99" "100.01")) ] in
  let at k = Qt.mark_at Qt.Receipt_causal f ~side:Qt.Ask (t0 + k) in
  check
    "age 0 and exactly 2000 ms accepted"
    (Result.is_ok (at 0) && Result.is_ok (at Qt.quote_stale_ms));
  check
    "age 2001 ms stale"
    (at (Qt.quote_stale_ms + 1) = Error (Qt.Stale (Qt.quote_stale_ms + 1)));
  check "1 ms before the quote nothing is known" (at (-1) = Error Qt.No_quote_known);
  let late =
    feed [ ev 1 t0 ~avail:(Some (t0 + 1)) (Qt.Quote (quote "99.99" "100.01")) ]
  in
  check
    "a quote available 1 ms after the mark is unknown at it"
    (Qt.mark_at Qt.Receipt_causal late ~side:Qt.Ask t0 = Error Qt.No_quote_known
     && Result.is_ok (Qt.mark_at Qt.Receipt_causal late ~side:Qt.Ask (t0 + 1)))
;;

(* Many quotes sharing an event time: the documented order (seq) decides, whatever the
   prices, and the last one at or before the mark wins. *)
let test_quote_ties () =
  let st = rng "quotes-ties" in
  let ok =
    List.for_all
      (fun _ ->
         let n = 2 + Random.State.int st 6 in
         let times =
           List.sort compare (List.init n (fun _ -> t0 + (Random.State.int st 4 * 500)))
         in
         let evs =
           List.mapi
             (fun i t ->
                let bid = 9_000 + Random.State.int st 2_000 in
                ev
                  (10 * (i + 1))
                  t
                  (Qt.Quote
                     (quote
                        (Printf.sprintf "%d.%02d" (bid / 100) (bid mod 100))
                        (Printf.sprintf "%d.%02d" ((bid + 2) / 100) ((bid + 2) mod 100)))))
             times
         in
         let f = feed evs in
         List.for_all
           (fun at ->
              let expected =
                List.fold_left
                  (fun acc (e : Qt.event) -> if e.event_ms <= at then Some e.seq else acc)
                  None
                  evs
              in
              match Qt.mark_at Qt.Receipt_causal f ~side:Qt.Ask at, expected with
              | Ok m, Some s -> m.quote_seq = s
              | Error Qt.No_quote_known, None -> true
              | Error (Qt.Stale _), Some s ->
                at - (List.find (fun (e : Qt.event) -> e.seq = s) evs).event_ms
                > Qt.quote_stale_ms
              | _ -> false)
           (List.init 12 (fun k -> t0 - 1 + (k * 250))))
      (List.init 500 Fun.id)
  in
  check "500 generated equal-time feeds: the mark is the last quote in seq order" ok
;;

let test_quote_feed_hostile () =
  let q = Qt.Quote (quote "99.99" "100.01") in
  let rejects evs = Result.is_error (Qt.feed evs) in
  check "a duplicated event (same seq) is refused" (rejects [ ev 1 t0 q; ev 1 t0 q ]);
  check "a decreasing seq is refused" (rejects [ ev 2 t0 q; ev 1 t0 q ]);
  check "an event at the embargo is refused" (rejects [ ev 1 H.embargo_ms q ]);
  check
    "availability at the embargo is refused"
    (rejects [ ev 1 (H.embargo_ms - 5) ~avail:(Some H.embargo_ms) q ]);
  check "negative time is refused" (rejects [ ev 1 (-1) q ]);
  check
    "negative size is refused"
    (rejects [ ev 1 t0 (Qt.Quote (quote ~bs:(Some (-1)) "99.99" "100.01")) ]);
  check
    "a correction of a later seq is refused"
    (rejects [ ev 1 t0 (Qt.Correction { target = 2; replacement = None }); ev 2 t0 q ]);
  check
    "a correction of a withdrawal is refused"
    (rejects
       [ ev 1 t0 Qt.Withdrawal
       ; ev 2 t0 (Qt.Correction { target = 1; replacement = None })
       ]);
  let f =
    feed
      [ ev 1 t0 (Qt.Quote (quote ~bs:(Some max_int) ~as_:(Some max_int) "99.99" "100.01"))
      ]
  in
  check
    "max_int displayed sizes are sufficient, not wrapped"
    (Result.is_ok (Qt.mark_at Qt.Receipt_causal f ~side:Qt.Ask t0)
     && Result.is_ok (Qt.mark_at Qt.Receipt_causal f ~side:Qt.Bid t0));
  let shown n side =
    let f =
      feed [ ev 1 t0 (Qt.Quote (quote ~bs:(Some n) ~as_:(Some n) "99.99" "100.01")) ]
    in
    Qt.mark_at Qt.Receipt_causal f ~side t0
  in
  check
    "99 shares refused on both sides, 100 accepted"
    (Result.is_error (shown 99 Qt.Ask)
     && Result.is_error (shown 99 Qt.Bid)
     && Result.is_ok (shown 100 Qt.Ask)
     && Result.is_ok (shown 100 Qt.Bid))
;;

(* A decision so late its exit overflows: the label must refuse the schedule (embargo or
   bad schedule), never wrap to a mark before 1970. *)
let test_quote_overflow () =
  let f = feed [ ev 1 t0 (Qt.Quote (quote "99.99" "100.01")) ] in
  let s =
    { Qt.decision_ms = max_int - 1_000
    ; latency_ms = Qt.primary_latency_ms
    ; horizon_ms = Qt.primary_horizon_ms
    }
  in
  check
    "decision near max_int: label refuses, exit does not wrap"
    (match Qt.label Qt.Receipt_causal f ~additions:[] s with
     | Error (Qt.Embargoed_mark _ | Qt.Bad_schedule) -> true
     | _ -> false);
  check
    "huge but non-overflowing horizon is refused (embargoed or bad schedule)"
    (match
       Qt.label
         Qt.Receipt_causal
         f
         ~additions:[]
         { s with decision_ms = t0; horizon_ms = max_int / 4 }
     with
     | Error (Qt.Embargoed_mark _ | Qt.Bad_schedule) -> true
     | _ -> false)
;;

(* ---- Ibit_admit ---- *)

(* Sessions across both DST regimes and the last pre-embargo Friday. *)
let sessions = [ d 2026 3 6; d 2026 3 9; d 2026 6 22; d 2026 6 23; d 2026 10 30 ]

let u =
  match A.universe sessions with
  | Ok u -> u
  | Error _ -> failwith "universe"
;;

let et z hh mm = A.session_open_ms z + (((hh * 60) + mm - 570) * 60_000)

(* Boundary instants on every session: block edges and the close guard, +-1 ms. *)
let boundary_times =
  List.concat_map
    (fun z ->
       List.concat_map
         (fun t -> [ t - 1; t; t + 1 ])
         [ A.session_open_ms z
         ; et z 9 35
         ; et z 12 40
         ; et z 15 45
         ; A.session_close_ms z - A.horizon_latency_ms - A.horizon_ms
         ; A.session_close_ms z
         ; z * day
         ; (z + 1) * day
         ])
    sessions
;;

let test_universe () =
  let err l = Result.is_error (A.universe l) in
  check "Good Friday 2026-04-03 refused" (err [ d 2026 4 3 ]);
  check "a Saturday refused" (err [ d 2026 6 20 ]);
  check "a duplicate session refused" (err [ d 2026 6 22; d 2026 6 22 ]);
  check "the first post-embargo session refused" (err [ d 2026 11 2 ]);
  check
    "16:00 ET close is 20:00Z in EDT and 21:00Z in EST"
    (A.session_close_ms (d 2026 6 22) = (d 2026 6 22 * day) + (20 * 3_600_000)
     && A.session_close_ms (d 2026 3 6) = (d 2026 3 6 * day) + (21 * 3_600_000));
  check
    "the Monday after spring forward opens at 13:30Z"
    (A.session_open_ms (d 2026 3 9) = (d 2026 3 9 * day) + (13 * 3_600_000) + (30 * 60_000)
    )
;;

let confs st =
  let n = 4 + Random.State.int st 30 in
  let times = List.init n (fun _ -> pick st boundary_times) in
  let times = List.sort compare (times @ List.filteri (fun i _ -> i mod 3 = 0) times) in
  List.mapi
    (fun cid t ->
       { A.cid
       ; decision_ms = t
       ; sign = (if Random.State.int st 4 = 0 then A.Down else A.Up)
       })
    times
;;

let admit cs =
  match A.admit u cs with
  | Ok r -> r
  | Error e -> failwith (A.input_error_name e)
;;

let test_admit_generated () =
  let st = rng "admit-boundaries" in
  let cases = List.init 800 (fun _ -> confs st) in
  let all name f =
    check (Printf.sprintf "%s (800 generated streams)" name) (List.for_all f cases)
  in
  all "every input is either admitted or refused once" (fun cs ->
    let r = admit cs in
    List.length r.admitted + List.length r.refused = List.length cs
    && r.confirmations = List.length cs);
  all
    "admissions are buys inside a block, at most one per session block, exit before close"
    (fun cs ->
       let r = admit cs in
       let keys = List.map (fun (a : A.admission) -> a.session, a.block) r.admitted in
       List.length (List.sort_uniq compare keys) = List.length keys
       && List.for_all
            (fun (a : A.admission) ->
               a.conf.sign = A.Up
               && A.block_of a.conf.decision_ms = Some a.block
               && a.offset_ms = a.conf.decision_ms - A.block_start_ms a.session a.block
               && a.conf.decision_ms + A.horizon_latency_ms + A.horizon_ms
                  < A.session_close_ms a.session)
            r.admitted);
  all
    "each admission is its block's first buy in input order; later ones are Block_filled"
    (fun cs ->
       let r = admit cs in
       List.for_all
         (fun (c : A.confirmation) ->
            match c.sign, A.block_of c.decision_ms with
            | A.Up, Some b when List.mem (H.et_day c.decision_ms) sessions ->
              let first =
                List.find
                  (fun (x : A.confirmation) ->
                     x.sign = A.Up
                     && A.block_of x.decision_ms = Some b
                     && H.et_day x.decision_ms = H.et_day c.decision_ms)
                  cs
              in
              if first.cid = c.cid
              then List.exists (fun (a : A.admission) -> a.conf.cid = c.cid) r.admitted
              else List.assoc_opt c r.refused = Some A.Block_filled
            | _ ->
              not (List.exists (fun (a : A.admission) -> a.conf.cid = c.cid) r.admitted))
         cs);
  all "every prefix admits a prefix of the admissions (causal cap)" (fun cs ->
    let full = List.map (fun (a : A.admission) -> a.conf.cid) (admit cs).admitted in
    List.for_all
      (fun k ->
         let pre = List.filteri (fun i _ -> i < k) cs in
         let got = List.map (fun (a : A.admission) -> a.conf.cid) (admit pre).admitted in
         got = List.filter (fun c -> c < k) full)
      (List.init (List.length cs + 1) Fun.id));
  check
    "a permutation that breaks time order is refused, never re-sorted"
    (List.for_all
       (fun cs ->
          let p = shuffle st cs in
          let sorted =
            List.for_all2
              (fun (a : A.confirmation) (b : A.confirmation) ->
                 a.decision_ms <= b.decision_ms)
              (List.filteri (fun i _ -> i < List.length p - 1) p)
              (List.tl p)
          in
          sorted || Result.is_error (A.admit u p))
       cases);
  check
    "a decision at the embargo is refused"
    (Result.is_error
       (A.admit u [ { A.cid = 0; decision_ms = H.embargo_ms; sign = A.Up } ]))
;;

let test_admit_overflow () =
  let close = A.session_close_ms (d 2026 6 22) in
  check
    "fits_before_close: exactly at the guard refused, 1 ms earlier fits"
    (let g = close - A.horizon_latency_ms - A.horizon_ms in
     (not (A.fits_before_close ~close_ms:close g))
     && A.fits_before_close ~close_ms:close (g - 1));
  check
    "fits_before_close: a decision near max_int does not wrap into fitting"
    (not (A.fits_before_close ~close_ms:close (max_int - 1_000)))
;;

let () =
  test_price_text ();
  test_cost_scale ();
  test_quote_staleness ();
  test_quote_ties ();
  test_quote_feed_hostile ();
  test_quote_overflow ();
  test_universe ();
  test_admit_generated ();
  test_admit_overflow ();
  finish "adv_ibit"
;;

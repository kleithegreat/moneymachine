(* Checks for Hl_flow_shock on synthetic fixtures only: calendar and embargo, the three
   line schemas, detector timing, sessions and cadence, and the paired evaluator's
   verdicts. Field layouts copy the real schemas; every value is invented. *)

open Hl_flow_shock

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let close a b = Float.abs (a -. b) < 1e-6
let day = 86_400_000
let utc y m d hh mm = (days_of_civil y m d * day) + (((hh * 60) + mm) * 60_000)

(* ---- Calendar and embargo ---- *)

let () =
  check "embargo instant" (embargo_ms = 1_793_491_200_000);
  check
    "embargo check edges"
    (embargo_check (embargo_ms - 1) = Ok () && Result.is_error (embargo_check embargo_ms));
  check
    "date_allowed last pre-window day"
    (date_allowed "20261031" && date_allowed "2026-10-31");
  check
    "date_allowed refuses window and later"
    (not
       (date_allowed "20261101" || date_allowed "2026-11-01" || date_allowed "20270201"));
  check
    "date_allowed refuses unparsable"
    (not
       (date_allowed "20261301"
        || date_allowed "20260230"
        || date_allowed "2026/10/01"
        || date_allowed ""));
  check
    "civil round trip"
    (List.for_all
       (fun (y, m, d) -> civil_of_days (days_of_civil y m d) = (y, m, d))
       [ 1970, 1, 1; 2000, 2, 29; 2026, 4, 3; 2026, 10, 31; 2026, 11, 1; 1969, 12, 31 ]);
  check "weekday" (weekday (days_of_civil 2026 4 3) = 5 && weekday 0 = 4);
  check
    "iso exact ms"
    (ms_of_iso "2026-04-03T14:00:00.336" = Some 1_775_224_800_336
     && ms_of_iso "2026-04-03T14:00:00.336Z" = Some 1_775_224_800_336
     && ms_of_iso "2026-04-03T14:00:00" = Some 1_775_224_800_000);
  check
    "iso sub-ms rounds up"
    (ms_of_iso "2026-04-03T13:59:59.932160934" = Some 1_775_224_799_933
     && ms_of_iso "2026-04-03T13:59:59.932000000" = Some 1_775_224_799_932);
  check
    "iso rounding can reach the embargo"
    (ms_of_iso "2026-10-31T23:59:59.9995" = Some embargo_ms);
  check
    "iso rejects junk"
    (List.for_all
       (fun s -> ms_of_iso s = None)
       [ "2026-04-03"
       ; "2026-04-03T25:00:00"
       ; "2026-04-03T14:00:00."
       ; "2026-04-03T14:00:00+01:00"
       ; "2026-02-30T00:00:00"
       ]);
  check
    "DST start 2026-03-08 07:00 UTC"
    (et_offset_ms (utc 2026 3 8 7 0 - 1) = -5 * 3_600_000
     && et_offset_ms (utc 2026 3 8 7 0) = -4 * 3_600_000);
  check
    "DST end 2026-11-01 06:00 UTC"
    (et_offset_ms (utc 2026 11 1 6 0 - 1) = -4 * 3_600_000
     && et_offset_ms (utc 2026 11 1 6 0) = -5 * 3_600_000);
  check
    "et day and minute"
    (et_day (utc 2026 6 2 3 0) = days_of_civil 2026 6 1
     && et_minute (utc 2026 6 1 13 30) = 570
     && et_minute (utc 2026 1 5 14 30) = 570);
  check
    "NYSE closes are weekdays"
    (List.length nyse_2026_closed = 8
     && List.for_all (fun z -> weekday z >= 1 && weekday z <= 5) nyse_2026_closed)
;;

(* ---- Parsers ---- *)

let t0 = utc 2026 6 1 14 0
let post = embargo_ms + 5

let mmrec_trades ?(recv = t0 + 120) times =
  Printf.sprintf
    {|{"recv":%d,"conn":3,"msg":{"channel":"trades","data":[%s]}}|}
    recv
    (String.concat
       ","
       (List.mapi
          (fun i (coin, side, t) ->
             Printf.sprintf
               {|{"coin":"%s","side":"%s","px":"100.5","sz":"2.0","time":%d,"hash":"0x00","tid":%d,"users":["0xa","0xb"]}|}
               coin
               side
               t
               (900 + i))
          times))
;;

let levels n px0 step =
  String.concat
    ","
    (List.init n (fun i ->
       Printf.sprintf {|{"px":"%.1f","sz":"1.5","n":2}|} (px0 +. (float_of_int i *. step))))
;;

let book_data ?(coin = "BTC") t =
  Printf.sprintf
    {|{"coin":"%s","time":%d,"levels":[[%s],[%s]]}|}
    coin
    t
    (levels 7 100. (-1.))
    (levels 7 101. 1.)
;;

let iso t =
  let z = t / day in
  let y, m, d = civil_of_days z in
  let r = t - (z * day) in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d.%03d123456"
    y
    m
    d
    (r / 3_600_000)
    (r / 60_000 mod 60)
    (r / 1000 mod 60)
    (r mod 1000)
;;

let archive_book ?(local = t0 + 50) t =
  Printf.sprintf
    {|{"time":"%s","ver_num":1,"raw":{"channel":"l2Book","data":%s}}|}
    (iso local)
    (book_data t)
;;

let fill ?(px = "100.0") ?(sz = "0.5") ~coin ~side ~crossed ~t ~tid () =
  Printf.sprintf
    {|["0xuser",{"coin":"%s","px":"%s","sz":"%s","side":"%s","time":%d,"startPosition":"0.0","dir":"Open Long","closedPnl":"0.0","hash":"0x1","oid":1,"crossed":%b,"fee":"0.01","tid":%d,"feeToken":"USDC","twapId":null}]|}
    coin
    px
    sz
    side
    t
    crossed
    tid
;;

let fills_line ?(local = t0 + 80) ?(block = t0 + 10) evs =
  Printf.sprintf
    {|{"local_time":"%s","block_time":"%s","block_number":1,"events":[%s]}|}
    (iso local)
    (iso block)
    (String.concat "," evs)
;;

let trades_of = function
  | Ok rs ->
    List.filter_map
      (function
        | Trade t -> Some t
        | Book _ -> None)
      rs
  | Error _ -> []
;;

let books_of = function
  | Ok rs ->
    List.filter_map
      (function
        | Book b -> Some b
        | Trade _ -> None)
      rs
  | Error _ -> []
;;

let is_embargoed = function
  | Error (Embargoed _) -> true
  | _ -> false
;;

let () =
  let r =
    parse_mmrec
      ~coin:"BTC"
      (mmrec_trades [ "BTC", "B", t0; "ETH", "A", t0; "BTC", "A", t0 + 1 ])
  in
  check
    "mmrec trades: coin filter, aggressor, receipt"
    (match trades_of r with
     | [ a; b ] ->
       a.aggressor = Buy
       && b.aggressor = Sell
       && a.receipt_ms = Some (t0 + 120)
       && a.event_ms = t0
       && close a.px 100.5
       && close a.sz 2.0
       && a.tsource = Mmrec
     | _ -> false);
  check
    "mmrec trades: other coin only gives nothing"
    (parse_mmrec ~coin:"BTC" (mmrec_trades [ "ETH", "B", t0 ]) = Ok []);
  check
    "mmrec trades: embargoed recv"
    (is_embargoed (parse_mmrec ~coin:"BTC" (mmrec_trades ~recv:post [ "BTC", "B", t0 ])));
  check
    "mmrec trades: embargoed time of any coin drops the line"
    (is_embargoed
       (parse_mmrec ~coin:"BTC" (mmrec_trades [ "BTC", "B", t0; "ETH", "B", post ])));
  let bl =
    Printf.sprintf
      {|{"recv":%d,"conn":1,"msg":{"channel":"l2Book","data":%s}}|}
      (t0 + 7)
      (book_data t0)
  in
  check
    "mmrec book keeps 5 levels best first"
    (match books_of (parse_mmrec ~coin:"BTC" bl) with
     | [ b ] ->
       Array.length b.bids = keep_levels
       && Array.length b.asks = keep_levels
       && close b.bids.(0).lpx 100.
       && close b.asks.(0).lpx 101.
       && close b.bids.(4).lpx 96.
       && b.breceipt_ms = Some (t0 + 7)
     | _ -> false);
  check
    "mmrec book: embargoed data time"
    (is_embargoed
       (parse_mmrec
          ~coin:"BTC"
          (Printf.sprintf
             {|{"recv":%d,"conn":1,"msg":{"channel":"l2Book","data":%s}}|}
             t0
             (book_data post))));
  check
    "mmrec event line ignored"
    (match
       parse_mmrec
         ~coin:"BTC"
         (Printf.sprintf {|{"recv":%d,"conn":null,"msg":{"event":"start"}}|} t0)
     with
     | Error (Ignored _) -> true
     | _ -> false);
  check
    "mmrec event line after embargo is embargoed, not ignored"
    (is_embargoed
       (parse_mmrec
          ~coin:"BTC"
          (Printf.sprintf {|{"recv":%d,"conn":null,"msg":{"event":"start"}}|} post)));
  check
    "archive book: receipt from local time, rounded up"
    (match books_of (parse_archive_book ~coin:"BTC" (archive_book t0)) with
     | [ b ] ->
       b.breceipt_ms = Some (t0 + 51) && b.bevent_ms = t0 && b.bsource = Archive_book
     | _ -> false);
  check
    "archive book: embargoed local time"
    (is_embargoed (parse_archive_book ~coin:"BTC" (archive_book ~local:post t0)));
  check
    "archive book: embargoed exchange time"
    (is_embargoed (parse_archive_book ~coin:"BTC" (archive_book post)));
  let pair tid coin t taker =
    [ fill ~coin ~side:taker ~crossed:true ~t ~tid ()
    ; fill ~coin ~side:(if taker = "B" then "A" else "B") ~crossed:false ~t ~tid ()
    ]
  in
  let fl =
    fills_line
      (pair 11 "XRP" t0 "B" @ pair 12 "BTC" (t0 + 3) "A" @ pair 13 "BTC" (t0 + 4) "B")
  in
  check
    "fills: one taker fill per match, aggressor = taker side"
    (match trades_of (parse_fills_block ~coin:"BTC" fl) with
     | [ a; b ] ->
       a.tid = 12
       && a.aggressor = Sell
       && b.tid = 13
       && b.aggressor = Buy
       && a.receipt_ms = Some (t0 + 81)
       && a.event_ms = t0 + 3
       && a.tsource = Archive_fills
     | _ -> false);
  (let dup =
     fills_line
       [ fill ~coin:"BTC" ~side:"B" ~crossed:true ~t:t0 ~tid:5 ()
       ; fill ~coin:"BTC" ~side:"B" ~crossed:true ~t:t0 ~tid:5 ()
       ]
   in
   let tl = new_tally () in
   check
     "fills: the parser keeps every crossed copy; ingest keeps one"
     (List.length (trades_of (parse_fills_block ~coin:"BTC" dup)) = 2
      && List.length (ingest ~coin:"BTC" tl ~dedup:(new_dedup ()) dup) = 1
      && tl.dup_tid = 1));
  check
    "fills: an embargoed fill of another coin drops the whole line"
    (is_embargoed
       (parse_fills_block
          ~coin:"BTC"
          (fills_line (pair 12 "BTC" t0 "A" @ pair 14 "XRP" post "B"))));
  check
    "fills: embargoed local or block time"
    (is_embargoed
       (parse_fills_block ~coin:"BTC" (fills_line ~local:post (pair 1 "BTC" t0 "B")))
     && is_embargoed
          (parse_fills_block ~coin:"BTC" (fills_line ~block:post (pair 1 "BTC" t0 "B"))));
  check
    "dispatch matches each schema"
    (parse_line ~coin:"BTC" fl = parse_fills_block ~coin:"BTC" fl
     && parse_line ~coin:"BTC" bl = parse_mmrec ~coin:"BTC" bl
     && parse_line ~coin:"BTC" (archive_book t0)
        = parse_archive_book ~coin:"BTC" (archive_book t0));
  check
    "dispatch rejects unknown and invalid lines"
    (match parse_line ~coin:"BTC" {|{"a":1}|}, parse_line ~coin:"BTC" "{not json" with
     | Error (Malformed _), Error (Malformed _) -> true
     | _ -> false);
  check
    "malformed levels rejected"
    (match
       parse_mmrec
         ~coin:"BTC"
         (Printf.sprintf
            {|{"recv":%d,"conn":1,"msg":{"channel":"l2Book","data":{"coin":"BTC","time":%d,"levels":[[{"px":"-1","sz":"1"}],[]]}}}|}
            t0
            t0)
     with
     | Error (Malformed _) -> true
     | _ -> false);
  (* Ingest: tallies, cross-source dedupe on (coin, event time, tid), and nothing at/after
     the embargo leaks. The fill repeats the recorder trade exactly (same price, size and
     side), so it is a duplicate, not a conflict; it is received after the recorder copy, so
     it is dropped. *)
  let tl = new_tally () in
  let dedup = new_dedup () in
  let lines =
    [ mmrec_trades [ "BTC", "B", t0 ]
    ; fills_line
        ~local:(t0 + 200)
        [ fill ~px:"100.5" ~sz:"2.0" ~coin:"BTC" ~side:"B" ~crossed:true ~t:t0 ~tid:900 ()
        ]
    ; mmrec_trades ~recv:post [ "BTC", "B", t0 ]
    ; archive_book post
    ; archive_book t0
    ; "garbage"
    ; Printf.sprintf {|{"recv":%d,"conn":null,"msg":{"event":"stop"}}|} t0
    ]
  in
  let recs = List.concat_map (ingest ~coin:"BTC" tl ~dedup) lines in
  check
    "ingest tallies"
    (tl.lines = 7
     && tl.records = 2
     && tl.embargoed = 2
     && tl.malformed = 1
     && tl.ignored = 1
     && tl.dup_tid = 1
     && tl.conflicts = []);
  (* Same identity with other content: recorded as a conflict, then passed on. *)
  let tl = new_tally () in
  let dedup = new_dedup () in
  let recs2 =
    List.concat_map
      (ingest ~coin:"BTC" tl ~dedup)
      [ mmrec_trades [ "BTC", "B", t0 ]
      ; fills_line [ fill ~coin:"BTC" ~side:"B" ~crossed:true ~t:t0 ~tid:900 () ]
      ]
  in
  check
    "ingest: a cross-source conflict is reported and passed on"
    (List.length recs2 = 2
     && tl.dup_tid = 0
     &&
     match tl.conflicts with
     | [ { key; kind = Content; copies = [ a; b ] } ] ->
       key = { kcoin = "BTC"; kevent_ms = t0; ktid = 900 }
       && a.tsource = Mmrec
       && b.tsource = Archive_fills
     | _ -> false);
  check
    "replay check: a conflict in the ingest tally alone invalidates"
    (Result.is_error (replay_check tl (snd (detect default_config []))));
  check
    "ingest: the same tid at another event time is a conflict, reported and passed on"
    (let tl = new_tally () in
     let dedup = new_dedup () in
     List.length
       (List.concat_map
          (ingest ~coin:"BTC" tl ~dedup)
          [ fills_line [ fill ~coin:"BTC" ~side:"B" ~crossed:true ~t:t0 ~tid:77 () ]
          ; fills_line [ fill ~coin:"BTC" ~side:"B" ~crossed:true ~t:(t0 + 1) ~tid:77 () ]
          ])
     = 2
     && List.length tl.conflicts = 1
     && tl.dup_tid = 0);
  check
    "admit_trades: one tid under two event times is not two fills"
    (let tr ev =
       { coin = "BTC"
       ; px = 100.
       ; sz = 31_000.
       ; aggressor = Buy
       ; event_ms = ev
       ; receipt_ms = Some (ev + 20)
       ; tid = 7
       ; tsource = Archive_fills
       }
     in
     let a = admit_trades (new_dedup ()) [ tr (t0 + 1); tr (t0 + 2) ] in
     a.fresh = []
     && List.length a.conflicted = 2
     &&
     match a.conflicts with
     | [ { kind = Event_time; copies = [ _; _ ]; _ } ] -> true
     | _ -> false);
  check
    "ingest: no record at or after the embargo"
    (List.for_all
       (fun r ->
          match r with
          | Trade t -> t.event_ms < embargo_ms && Option.get t.receipt_ms < embargo_ms
          | Book b -> b.bevent_ms < embargo_ms && Option.get b.breceipt_ms < embargo_ms)
       recs)
;;

(* ---- Detector ---- *)

(* Five levels from [px0], [step] apart, splitting [usd] equally. *)
let five px0 step usd =
  Array.init 5 (fun i ->
    let lpx = px0 +. (float_of_int i *. step) in
    { lpx; lsz = usd /. 5. /. lpx })
;;

let mk_book ?(rcv = 50) ev ~bid_usd ~ask_usd =
  Book
    { bcoin = "BTC"
    ; bevent_ms = ev
    ; breceipt_ms = Some (ev + rcv)
    ; bids = five 99. (-1.) bid_usd
    ; asks = five 101. 1. ask_usd
    ; bsource = Archive_book
    }
;;

let tid = ref 0

let mk_trade ?(rcv = 50) ev side usd =
  incr tid;
  Trade
    { coin = "BTC"
    ; px = 100.
    ; sz = usd /. 100.
    ; aggressor = side
    ; event_ms = ev
    ; receipt_ms = Some (ev + rcv)
    ; tid = !tid
    ; tsource = Archive_fills
    }
;;

(* Books every 500 ms for [span] ms from [start]: depth (bid, ask) from [depth t]. Trades:
   [n] aggressive prints of [usd] each, one per second from [start + at]. *)
let scenario
      ?(start = t0)
      ?(span = 150_000)
      ?(at = 61_000)
      ?(n = 10)
      ?(usd = 100_000.)
      ?(side = Buy)
      depth
  =
  let books =
    List.init (span / 500) (fun i ->
      let ev = start + (i * 500) in
      let b, a = depth ev in
      mk_book ev ~bid_usd:b ~ask_usd:a)
  in
  let trades = List.init n (fun i -> mk_trade (start + at + (i * 1000)) side usd) in
  books @ trades
;;

let trigger_end = t0 + 61_000 + 9_000

(* Balanced 1M/1M until the flow, then the ask stays thin (no refill). *)
let depleted ev = if ev >= t0 + 61_000 then 1e6, 3e5 else 1e6, 1e6
let cfg = default_config

let () =
  check "validate default" (validate cfg = Ok ());
  check
    "validate rejects bad settings"
    (List.for_all
       (fun c -> Result.is_error (validate c))
       [ { cfg with window_ms = 0 }
       ; { cfg with refill_frac = 0. }
       ; { cfg with imbalance_min = 2. }
       ; { cfg with ratio_min = 0. }
       ; { cfg with lag_ms = -1 }
       ]);
  let shocks, t = detect cfg (scenario depleted) in
  check
    "planted buy sweep with failed refill gives one shock"
    (match shocks with
     | [ s ] ->
       s.sign = 1
       && close s.signed_usd 1e6
       && close s.ratio 1.0
       && close s.opp_prior_usd 1e6
       && close s.opp_now_usd 3e5
       && s.trigger_ms = trigger_end + 50
       && s.decision_ms >= s.trigger_ms + cfg.refill_ms
       && s.decision_ms < s.trigger_ms + cfg.refill_ms + 500
       && t.shocks = 1
       && t.candidates = 1
     | _ -> false);
  let shocks, t =
    detect
      cfg
      (scenario (fun ev ->
         if ev >= t0 + 61_000 && ev < trigger_end + 2_000 then 1e6, 3e5 else 1e6, 1e6))
  in
  check "refill within the wait: no shock" (shocks = [] && t.refilled >= 1);
  let shocks, t =
    detect cfg (scenario (fun ev -> if ev >= t0 + 61_000 then 2e5, 3e5 else 1e6, 1e6))
  in
  check "both sides thin (not aligned): no shock" (shocks = [] && t.not_aligned >= 1);
  let shocks, t = detect cfg (scenario ~usd:50_000. depleted) in
  check "flow below ratio: no candidate" (shocks = [] && t.candidates = 0);
  let shocks, _ = detect { cfg with min_usd = 2e6 } (scenario depleted) in
  check "flow below min_usd: no shock" (shocks = []);
  let shocks, _ =
    detect
      cfg
      (scenario ~side:Sell (fun ev -> if ev >= t0 + 61_000 then 3e5, 1e6 else 1e6, 1e6))
  in
  check
    "planted sell sweep: sign -1"
    (match shocks with
     | [ s ] -> s.sign = -1 && close s.signed_usd (-1e6)
     | _ -> false);
  let base, _ = detect cfg (scenario depleted) in
  let lagged, _ = detect { cfg with lag_ms = 700 } (scenario depleted) in
  check
    "injected lag delays the decision"
    (match base, lagged with
     | [ a ], [ b ] -> b.decision_ms >= a.decision_ms + 700
     | _ -> false);
  (* Future invariance: drop or alter everything known after the decision. *)
  let rs = scenario depleted in
  let cut =
    match base with
    | [ s ] -> s.decision_ms
    | _ -> 0
  in
  let known_le r =
    match known_ms ~lag_ms:0 r with
    | Some k -> k <= cut
    | None -> false
  in
  let truncated, _ = detect cfg (List.filter known_le rs) in
  let altered, _ =
    detect
      cfg
      (List.map
         (fun r ->
            if known_le r
            then r
            else (
              match r with
              | Book b -> Book { b with asks = [| { lpx = 101.; lsz = 1e9 } |] }
              | Trade t -> Trade { t with aggressor = Sell }))
         rs)
  in
  check
    "records known after the decision cannot change it"
    (truncated = base && altered = base);
  (* A prior book known late (receipt after k - window) is not usable. *)
  let late_prior =
    List.map
      (function
        | Book b when b.bevent_ms >= t0 + 5_000 && b.bevent_ms <= t0 + 12_000 ->
          Book { b with breceipt_ms = Some (b.bevent_ms + 400_000) }
        | r -> r)
      rs
  in
  let shocks, t = detect cfg late_prior in
  check "prior depth must be known by the window start" (shocks = [] && t.stale_prior > 0);
  let shocks, t = detect cfg (scenario ~at:10_000 depleted) in
  check "no trigger inside the warm-up window" (shocks = [] && t.candidates = 0);
  (* Two episodes 5 minutes apart: the 15 minute cooldown keeps one. *)
  let two =
    scenario ~span:600_000 (fun ev ->
      if (ev >= t0 + 61_000 && ev < t0 + 100_000) || ev >= t0 + 361_000
      then 1e6, 3e5
      else 1e6, 1e6)
    @ List.init 10 (fun i -> mk_trade (t0 + 361_000 + (i * 1000)) Buy 150_000.)
  in
  let one, _ = detect cfg two in
  let both, _ = detect { cfg with cooldown_ms = 0 } two in
  check "cooldown spaces shocks" (List.length one = 1 && List.length both = 2);
  let d = detector cfg in
  ignore (step d (mk_book (t0 + 1000) ~bid_usd:1e6 ~ask_usd:1e6));
  ignore (step d (mk_book t0 ~bid_usd:1e6 ~ask_usd:1e6));
  ignore
    (step
       d
       (Trade
          { coin = "BTC"
          ; px = 1.
          ; sz = 1.
          ; aggressor = Buy
          ; event_ms = t0 + 2000
          ; receipt_ms = None
          ; tid = 0
          ; tsource = Mmrec
          }));
  ignore
    (step
       d
       (Book
          { bcoin = "BTC"
          ; bevent_ms = t0 + 3000
          ; breceipt_ms = Some (t0 + 3000)
          ; bids = [| { lpx = 102.; lsz = 1. } |]
          ; asks = [| { lpx = 101.; lsz = 1. } |]
          ; bsource = Mmrec
          }));
  ignore (flush d);
  let t = dtally d in
  check
    "step counts out-of-order, never-known and crossed books"
    (t.out_of_order = 1 && t.never_known = 1 && t.bad_book = 1 && t.books = 2);
  check
    "order_by_known sorts by known time and drops unknown"
    (match
       order_by_known
         ~lag_ms:0
         [ mk_book ~rcv:5_000 t0 ~bid_usd:1. ~ask_usd:1.
         ; mk_book (t0 + 1_000) ~bid_usd:2. ~ask_usd:2.
         ; Trade
             { coin = "BTC"
             ; px = 1.
             ; sz = 1.
             ; aggressor = Buy
             ; event_ms = t0
             ; receipt_ms = None
             ; tid = 1
             ; tsource = Mmrec
             }
         ]
     with
     | [ Book a; Book b ] -> a.bevent_ms = t0 + 1_000 && b.bevent_ms = t0
     | _ -> false)
;;

(* ---- Known-time groups (W18 regression) ----
   Phase 2 spec §2.1-2.3 (audit/context/2026-12-15-astra-p2-hl-ibit-bip.md): flow F(u) sums
   every trade known by u, so a block of fills sharing one known time is one observation.
   Thresholds below copy the frozen primary configuration (§2.2) as fixture values only. *)

let p2 =
  { default_config with
    ratio_min = 16.
  ; min_usd = 3_000_000.
  ; refill_ms = 10_000
  ; stale_ms = 6_000
  }
;;

let u = t0 + 120_000

(* $100k per side known at u - 60 s; one fills block (event u - 20 ms, node receipt u);
   at u + 10 s $100k bids and $50k asks. *)
let block_case usds =
  [ mk_book ~rcv:0 (u - 60_000) ~bid_usd:1e5 ~ask_usd:1e5 ]
  @ List.map
      (fun usd ->
         mk_trade ~rcv:20 (u - 20) (if usd > 0. then Buy else Sell) (Float.abs usd))
      usds
  @ [ mk_book ~rcv:0 (u + 10_000) ~bid_usd:1e5 ~ask_usd:5e4 ]
;;

let () =
  let shocks, _ = detect p2 (block_case [ 3.1e6 ]) in
  check
    "group control: lone +$3.1M block still gives a buy"
    (match shocks with
     | [ s ] ->
       s.sign = 1
       && close s.signed_usd 3.1e6
       && s.trigger_ms = u
       && s.decision_ms = u + 10_000
       && close s.opp_prior_usd 1e5
       && close s.opp_now_usd 5e4
     | _ -> false);
  let shocks, _ = detect p2 (block_case [ 3.1e6; -3.1e6 ]) in
  check "group: +$3.1M then -$3.1M in one block nets to no buy" (shocks = []);
  let shocks, _ = detect p2 (block_case [ 3.1e6; -6.5e6 ]) in
  check "group: +$3.1M then -$6.5M in one block gives no buy" (shocks = []);
  let shocks, _ = detect p2 (block_case [ -6.5e6; 3.1e6 ]) in
  check "group: the same block in the other order gives no buy" (shocks = [])
;;

(* Deterministic shuffle (LCG), so a failure reproduces exactly. *)
let shuffle seed xs =
  let a = Array.of_list xs in
  let st = ref seed in
  for i = Array.length a - 1 downto 1 do
    st := ((!st * 1_103_515_245) + 12_345) land 0x3fff_ffff;
    let j = !st mod (i + 1) in
    let x = a.(i) in
    a.(i) <- a.(j);
    a.(j) <- x
  done;
  Array.to_list a
;;

(* Stream records one at a time in known order, finishing at the end. *)
let stream cfg rs =
  let d = detector cfg in
  let shocks = List.filter_map (step d) (order_by_known ~lag_ms:cfg.lag_ms rs) in
  shocks @ Option.to_list (finish d), dtally d
;;

let () =
  let control = block_case [ 1.0e6; 1.1e6; 1.0e6 ] in
  let netted = block_case [ 3.1e6; -3.1e6 ] in
  let base_c = detect p2 control
  and base_n = detect p2 netted in
  check
    "group control split across three fills still gives one buy"
    (match fst base_c with
     | [ s ] -> s.sign = 1 && close s.signed_usd 3.1e6 && (snd base_c).groups = 3
     | _ -> false);
  check
    "permuting input never changes shocks or counters"
    (List.for_all
       (fun seed ->
          detect p2 (shuffle seed control) = base_c
          && detect p2 (shuffle seed netted) = base_n
          && detect cfg (shuffle seed (scenario depleted))
             = detect cfg (scenario depleted))
       [ 1; 2; 3; 17; 99; 2026 ]);
  check
    "streaming step and flush equal detect"
    (stream p2 control = base_c && stream p2 netted = base_n);
  (* The confirming book is the last record: its group completes only at flush. *)
  let d = detector p2 in
  let mid = List.filter_map (step d) (order_by_known ~lag_ms:0 control) in
  check
    "a group's shock waits for the group to be complete"
    (mid = []
     &&
     match flush d with
     | Some s -> s.decision_ms = u + 10_000
     | None -> false);
  (* Chunked feed: flush at a group boundary (after the block), then continue. *)
  let ordered = order_by_known ~lag_ms:0 control in
  let first, rest = List.partition (fun r -> known_ms ~lag_ms:0 r <= Some u) ordered in
  let d = detector p2 in
  let a = List.filter_map (step d) first in
  let b = Option.to_list (flush d) in
  let c = List.filter_map (step d) rest in
  let e = Option.to_list (flush d) in
  check "flush at a group boundary splits a stream exactly" (a @ b @ c @ e = fst base_c);
  (* A record joining an already flushed group is refused, not evaluated twice. *)
  let d = detector p2 in
  List.iter (fun r -> ignore (step d r)) (order_by_known ~lag_ms:0 (block_case [ 3.1e6 ]));
  ignore (flush d);
  ignore (step d (mk_trade ~rcv:20 (u + 9_980) Sell 3.1e6));
  ignore (flush d);
  check
    "a late member of a flushed group is out of order"
    ((dtally d).out_of_order = 1 && (dtally d).trades = 1);
  (* Same-time book: a book known at u cannot be the prior for a trigger at u. *)
  (* The only earlier book is 7 s old at the reference instant u - 60 s. *)
  let shocks, t =
    detect
      p2
      [ mk_book ~rcv:0 (u - 67_000) ~bid_usd:1e5 ~ask_usd:1e5
      ; mk_book ~rcv:20 (u - 20) ~bid_usd:1e5 ~ask_usd:1e5
      ; mk_trade ~rcv:20 (u - 20) Buy 3.1e6
      ; mk_book ~rcv:0 (u + 10_000) ~bid_usd:1e5 ~ask_usd:5e4
      ]
  in
  check
    "a book in the trigger's own group is not prior depth"
    (shocks = [] && t.stale_prior = 1 && t.candidates = 0);
  (* Same-time book and trades at u + 10 s: the book first resolves the buy raised at u
     (refilled), then the group's -$6.5M is evaluated as a fresh sell, whatever the input
     order of book and trades. *)
  let books5 =
    List.init 12 (fun i ->
      mk_book ~rcv:0 (u - 60_000 + (i * 5_000)) ~bid_usd:1e5 ~ask_usd:1e5)
  in
  let same_time book_first =
    let bk = mk_book ~rcv:0 (u + 10_000) ~bid_usd:1e5 ~ask_usd:1e5
    and tr = mk_trade ~rcv:20 (u + 9_980) Sell 6.5e6 in
    books5
    @ [ mk_trade ~rcv:20 (u - 20) Buy 3.1e6 ]
    @ (if book_first then [ bk; tr ] else [ tr; bk ])
    @ [ mk_book ~rcv:0 (u + 20_000) ~bid_usd:5e4 ~ask_usd:1e5 ]
  in
  let r1 = detect p2 (same_time true)
  and r2 = detect p2 (same_time false) in
  check
    "same-time book and trades: book resolves first, trades trigger after"
    (match fst r1 with
     | [ s ] ->
       s.sign = -1
       && s.trigger_ms = u + 10_000
       && s.decision_ms = u + 20_000
       && close s.signed_usd (-3.4e6)
       && (snd r1).refilled = 1
     | _ -> false);
  check "same-time book and trades: input order does not matter" (r1 = r2)
;;

(* Duplicate tids (spec §2.1: deduplicate by tid), fed straight to the detector. *)
let with_tid id = function
  | Trade t -> Trade { t with tid = id }
  | r -> r
;;

let () =
  let half = mk_trade ~rcv:20 (u - 20) Buy 1.6e6 in
  let rs = block_case [] in
  let dup_block = List.hd rs :: half :: half :: List.tl rs in
  let shocks, t = detect p2 dup_block in
  check
    "an exact duplicate fill is counted once ($1.6M twice is not $3.2M)"
    (shocks = [] && t.candidates = 0 && t.dup_tid = 1 && t.trades = 2);
  let full = mk_trade ~rcv:20 (u - 20) Buy 3.1e6 in
  let late_copy =
    match full with
    | Trade tr -> Trade { tr with receipt_ms = Some (u + 5_000); tsource = Mmrec }
    | r -> r
  in
  let shocks, t =
    detect p2 (List.hd rs :: full :: late_copy :: List.tl rs |> shuffle 5)
  in
  check
    "a later copy from another feed is dropped, the buy keeps its size"
    (t.dup_tid = 1
     &&
     match shocks with
     | [ s ] -> close s.signed_usd 3.1e6
     | _ -> false);
  (* One tid seen as both +$3.1M buy and -$3.1M sell in one block, plus a distinct
     +$3.1M five seconds later: neither copy can be chosen, so the window is ambiguous. *)
  let books =
    List.init 40 (fun i ->
      let ev = u - 60_000 + (i * 5_000) in
      mk_book ~rcv:0 ev ~bid_usd:1e5 ~ask_usd:(if ev >= u + 75_000 then 5e4 else 1e5))
  in
  let conflict =
    [ with_tid 900_001 (mk_trade ~rcv:20 (u - 20) Buy 3.1e6)
    ; with_tid 900_001 (mk_trade ~rcv:20 (u - 20) Sell 3.1e6)
    ; mk_trade ~rcv:20 (u + 4_980) Buy 3.1e6
    ]
  in
  let shocks, t = detect p2 (books @ conflict) in
  check
    "conflicting duplicate tid blocks triggers for the window"
    (shocks = [] && t.dup_conflict = 2 && t.ambiguous = 1 && t.candidates = 0);
  let resumed = books @ conflict @ [ mk_trade ~rcv:20 (u + 64_980) Buy 3.1e6 ] in
  let shocks, t = detect p2 resumed in
  check
    "triggers resume once the conflicting group leaves the window"
    (t.ambiguous = 1
     &&
     match shocks with
     | [ s ] -> s.trigger_ms = u + 65_000 && s.decision_ms = u + 75_000
     | _ -> false);
  check
    "duplicate handling is permutation invariant"
    (List.for_all
       (fun seed ->
          detect p2 (shuffle seed resumed) = detect p2 resumed
          && detect p2 (shuffle seed dup_block) = detect p2 dup_block)
       [ 3; 11; 4242 ]);
  (* A copy of the same identity (event u - 20 ms) known 1 s later disagrees with the
     admitted fill: it does not rewrite it, but the pending trigger built on that flow is
     dropped before its confirmation. *)
  let block = block_case [ 3.1e6 ] in
  let id =
    match List.nth block 1 with
    | Trade tr -> tr.tid
    | _ -> -1
  in
  let shocks, t =
    detect p2 (block @ [ with_tid id (mk_trade ~rcv:1_020 (u - 20) Sell 1.) ])
  in
  check
    "a later conflicting copy cancels the pending trigger"
    (shocks = [] && t.candidates = 1 && t.dup_conflict = 1 && t.ambiguous = 1)
;;

(* Conflicting crossed fills through the parser and ingest (PR 19 review): two crossed
   fills in one node line share (coin, event time, tid) but disagree on side. Neither copy
   can be chosen, so the order inside the line must not decide the result. *)
let hl_fill ?(t = u - 20) side px sz tid =
  fill ~px ~sz ~coin:"BTC" ~side ~crossed:true ~t ~tid ()
;;

(* Returns the shocks and whether the replay is valid (no conflict in ingest or detector). *)
let via_ingest lines =
  let tl = new_tally () in
  let dedup = new_dedup () in
  let trades = List.concat_map (ingest ~coin:"BTC" tl ~dedup) lines in
  let rs = block_case [] in
  let shocks, t = detect p2 ((List.hd rs :: trades) @ List.tl rs) in
  shocks, Result.is_ok (replay_check tl t)
;;

let () =
  (* The node's local time carries microseconds that round up: u - 1 is received at u. *)
  let line evs = fills_line ~local:(u - 1) ~block:(u - 20) evs in
  let buy = hl_fill "B" "100000.0" "31.0" 7
  and sell = hl_fill "A" "100000.0" "31.0" 7 in
  let control, ok = via_ingest [ line [ buy ] ] in
  check
    "ingest control: one crossed $3.1M buy still gives a buy"
    (ok
     &&
     match control with
     | [ s ] -> s.sign = 1 && close s.signed_usd 3.1e6
     | _ -> false);
  let exact, ok = via_ingest [ line [ buy; buy ] ] in
  check "exact copy in one line: counted once, replay valid" (ok && List.length exact = 1);
  let none name r = check name (r = ([], false)) in
  none
    "conflicting crossed fills in one line: no buy, buy first"
    (via_ingest [ line [ buy; sell ] ]);
  none
    "conflicting crossed fills in one line: no buy, sell first"
    (via_ingest [ line [ sell; buy ] ]);
  none
    "conflicting crossed fills across lines: no buy, buy first"
    (via_ingest [ line [ buy ]; line [ sell ] ]);
  none
    "conflicting crossed fills across lines: no buy, sell first"
    (via_ingest [ line [ sell ]; line [ buy ] ]);
  (* Across lines known 5 s apart: the later copy cancels the pending trigger either way. *)
  let late evs = fills_line ~local:(u + 4_999) ~block:(u - 20) evs in
  none
    "conflict known 5 s later: no buy, buy first"
    (via_ingest [ line [ buy ]; late [ sell ] ]);
  none
    "conflict known 5 s later: no sell, sell first"
    (via_ingest [ line [ sell ]; late [ buy ] ]);
  (* Only the price differs: still the same identity, still a conflict. *)
  let cheap = hl_fill "B" "99000.0" "31.0" 7 in
  none "conflicting price in one line: no buy" (via_ingest [ line [ buy; cheap ] ]);
  none
    "conflicting price in one line: no buy, reversed"
    (via_ingest [ line [ cheap; buy ] ]);
  (* One tid under two event times 1 ms apart: not two fills ($6.2M), a conflict. *)
  let shifted = hl_fill ~t:(u - 21) "B" "100000.0" "31.0" 7 in
  none
    "one tid at two event times in one line: no buy"
    (via_ingest [ line [ buy; shifted ] ]);
  none
    "one tid at two event times in one line: no buy, reversed"
    (via_ingest [ line [ shifted; buy ] ]);
  none
    "one tid at two event times across lines: no buy"
    (via_ingest [ line [ buy ]; line [ shifted ] ]);
  none
    "one tid at two event times across lines: no buy, reversed"
    (via_ingest [ line [ shifted ]; line [ buy ] ]);
  (* The same fill from a late feed read first and a prompt feed read second: the copy
     known first decides the trigger time, whatever order the sources are read in. *)
  let slow evs = fills_line ~local:(u + 2_999) ~block:(u - 20) evs in
  let first_read_late = via_ingest [ slow [ buy ]; line [ buy ] ]
  and first_read_prompt = via_ingest [ line [ buy ]; slow [ buy ] ] in
  check
    "exact copies from two feeds: earliest known copy kept, read order irrelevant"
    (first_read_late = first_read_prompt
     &&
     match first_read_late with
     | [ s ], true -> s.trigger_ms = u
     | _ -> false)
;;

(* Direct detector input, both orders, and tied books keep source order. *)
let () =
  let buy = with_tid 7 (mk_trade ~rcv:20 (u - 20) Buy 3.1e6)
  and sell = with_tid 7 (mk_trade ~rcv:20 (u - 20) Sell 3.1e6) in
  let rs = block_case [] in
  let run ts = detect p2 ((List.hd rs :: ts) @ List.tl rs) in
  let direct ts =
    let d = detector p2 in
    let shocks = List.filter_map (step d) ((List.hd rs :: ts) @ List.tl rs) in
    let shocks = shocks @ Option.to_list (flush d) in
    shocks, dtally d
  in
  List.iter
    (fun (name, ts) ->
       let shocks, t = run ts in
       let shocks', t' = direct ts in
       check
         ("direct detector conflict: " ^ name)
         (shocks = []
          && shocks' = []
          && t = t'
          && t.dup_conflict = 2
          && List.length t.conflicts = 1
          && Result.is_error (replay_check (new_tally ()) t)))
    [ "buy first", [ buy; sell ]; "sell first", [ sell; buy ] ];
  let early = with_tid 7 (mk_trade ~rcv:21 (u - 21) Buy 3.1e6) in
  List.iter
    (fun (name, ts) ->
       let shocks, t = run ts in
       let shocks', t' = direct ts in
       check
         ("direct detector, one tid at two event times: " ^ name)
         (shocks = []
          && shocks' = []
          && t = t'
          && t.dup_conflict = 2
          && List.length t.conflicts = 1))
    [ "later first", [ buy; early ]; "earlier first", [ early; buy ] ];
  (* Two books with the same event and receipt: the first received is the definitive
     check, whatever its content. *)
  let thin = mk_book ~rcv:0 (u + 10_000) ~bid_usd:1e5 ~ask_usd:5e4
  and full = mk_book ~rcv:0 (u + 10_000) ~bid_usd:1e5 ~ask_usd:1e5 in
  let tied books =
    detect
      p2
      ([ mk_book ~rcv:0 (u - 60_000) ~bid_usd:1e5 ~ask_usd:1e5
       ; mk_trade ~rcv:20 (u - 20) Buy 3.1e6
       ]
       @ books)
  in
  check
    "tied books keep source order: thin first confirms"
    (match tied [ thin; full ] with
     | [ _ ], t -> t.refilled = 0
     | _ -> false);
  check
    "tied books keep source order: full first refills"
    (match tied [ full; thin ] with
     | [], t -> t.refilled = 1
     | _ -> false)
;;

(* Invalid levels (spec §2.2-2.3): five levels per side, each finite and positive,
   prices in order. *)
let raw_book ev bids asks =
  Book
    { bcoin = "BTC"
    ; bevent_ms = ev
    ; breceipt_ms = Some ev
    ; bids = Array.of_list (List.map (fun (lpx, lsz) -> { lpx; lsz }) bids)
    ; asks = Array.of_list (List.map (fun (lpx, lsz) -> { lpx; lsz }) asks)
    ; bsource = Archive_book
    }
;;

let () =
  let good_bids = [ 99., 1000.; 98., 500.; 97., 500.; 96., 500.; 95., 500. ]
  and good_asks = [ 101., 1000.; 102., 500.; 103., 500.; 104., 500.; 105., 500. ] in
  let set i lv l = List.mapi (fun j x -> if j = i then lv else x) l in
  let bad =
    [ "negative size", set 1 (98., -500.) good_bids, good_asks
    ; "zero size", set 4 (95., 0.) good_bids, good_asks
    ; "nan price", good_bids, set 1 (Float.nan, 500.) good_asks
    ; "infinite size", good_bids, set 0 (101., Float.infinity) good_asks
    ; "bids out of order", set 1 (99.5, 500.) good_bids, good_asks
    ; "asks out of order", good_bids, set 3 (102.5, 500.) good_asks
    ; "repeated price level", set 1 (99., 500.) good_bids, good_asks
    ; "crossed", List.map (fun (px, sz) -> px +. 2.5, sz) good_bids, good_asks
    ; "empty side", good_bids, []
    ; "one level per side", [ 99., 1000. ], [ 101., 1000. ]
    ; "four bid levels", List.filteri (fun j _ -> j < 4) good_bids, good_asks
    ; "four ask levels", good_bids, List.filteri (fun j _ -> j < 4) good_asks
    ]
  in
  List.iter
    (fun (name, bids, asks) ->
       let d = detector p2 in
       ignore (step d (raw_book t0 bids asks));
       ignore (flush d);
       let t = dtally d in
       check ("invalid level rejected: " ^ name) (t.bad_book = 1 && t.books = 1))
    bad;
  let d = detector p2 in
  ignore (step d (raw_book t0 good_bids good_asks));
  ignore (flush d);
  check "valid five-level book accepted" ((dtally d).bad_book = 0);
  (* A sixth level is outside the best five: not validated and not counted as depth, as
     the parser would have dropped it. *)
  let sixth = good_bids @ [ 94., -1. ] in
  let prior_with ~bids =
    detect
      p2
      [ raw_book
          (u - 60_000)
          bids
          [ 101., 1e5 /. 101. /. 5.; 102., 1.; 103., 1.; 104., 1.; 105., 1. ]
      ; mk_trade ~rcv:20 (u - 20) Sell 3.1e6
      ]
  in
  check
    "a bad sixth level is ignored"
    (let d = detector p2 in
     ignore (step d (raw_book t0 sixth good_asks));
     ignore (flush d);
     (dtally d).bad_book = 0);
  check
    "depth counts only the best five levels"
    (let thin = Array.to_list (Array.map (fun l -> l.lpx, l.lsz) (five 99. (-1.) 1e5)) in
     let _, t1 = prior_with ~bids:thin
     and _, t2 = prior_with ~bids:(thin @ [ 94., 1e9 ]) in
     t1.candidates = 1 && t2.candidates = 1);
  (* An invalid book is skipped, not taken as the definitive check: the next valid book
     inside the deadline confirms. *)
  let thin_invalid =
    raw_book
      (u + 10_000)
      [ 99., 1e4 /. 99.; 98., -1.; 97., 1.; 96., 1.; 95., 1. ]
      [ 101., 10.; 102., 1.; 103., 1.; 104., 1.; 105., 1. ]
  in
  let shocks, t =
    detect
      p2
      [ mk_book ~rcv:0 (u - 60_000) ~bid_usd:1e5 ~ask_usd:1e5
      ; mk_trade ~rcv:20 (u - 20) Buy 3.1e6
      ; thin_invalid
      ; mk_book ~rcv:0 (u + 11_000) ~bid_usd:1e5 ~ask_usd:1e5
      ]
  in
  check
    "invalid confirmation book is skipped: the next valid book refills"
    (shocks = [] && t.bad_book = 1 && t.refilled = 1);
  (* An invalid book cannot be prior depth either. *)
  let shocks, t =
    detect
      p2
      [ mk_book ~rcv:0 (u - 66_000) ~bid_usd:1e5 ~ask_usd:1e5
      ; raw_book
          (u - 60_000)
          [ 99., 1000.; 99.5, 1.; 97., 1.; 96., 1.; 95., 1. ]
          [ 101., 990.; 102., 1.; 103., 1.; 104., 1.; 105., 1. ]
      ; mk_trade ~rcv:20 (u - 20) Buy 3.1e6
      ; mk_book ~rcv:0 (u + 10_000) ~bid_usd:1e5 ~ask_usd:5e4
      ]
  in
  check
    "invalid book is never prior depth"
    (match shocks with
     | [ s ] -> close s.opp_prior_usd 1e5 && t.bad_book = 1
     | _ -> false)
;;

(* ---- Round-3 review regressions (each reproduced on a82da9e) ---- *)
let () =
  (* (a) One level per side passes every threshold but is not a five-level book. *)
  let one ev bid ask =
    Book
      { bcoin = "BTC"
      ; bevent_ms = ev
      ; breceipt_ms = Some ev
      ; bids = [| { lpx = 99.; lsz = bid /. 99. } |]
      ; asks = [| { lpx = 101.; lsz = ask /. 101. } |]
      ; bsource = Archive_book
      }
  in
  let shocks, t =
    detect
      p2
      [ one (u - 60_000) 1e5 1e5
      ; mk_trade ~rcv:20 (u - 20) Buy 3.1e6
      ; one (u + 10_000) 1e5 5e4
      ]
  in
  check "one level per side gives no shock" (shocks = [] && t.bad_book = 2);
  (* (b) Documented tid reuse is resolved by composite identity before admission. *)
  let tr ?(tid = 4242) ev side =
    { coin = "BTC"
    ; px = 100.
    ; sz = 16_000.
    ; aggressor = side
    ; event_ms = ev
    ; receipt_ms = Some u
    ; tid
    ; tsource = Archive_fills
    }
  in
  let e1 = u - 40
  and e2 = u - 20 in
  let reuse = [ trade_key (tr e1 Buy); trade_key (tr e2 Buy) ] in
  let dd = new_dedup ~reuse () in
  let a1 = admit_trades dd [ tr e1 Buy; tr e2 Buy ] in
  check
    "documented reuse: both composite identities admitted, no conflict"
    (List.length a1.fresh = 2 && a1.conflicts = []);
  let a2 = admit_trades dd [ tr e1 Sell ] in
  check
    "documented reuse never waives a conflicting aggressor"
    (a2.fresh = []
     &&
     match a2.conflicts with
     | [ { kind = Content; key; _ } ] -> key = trade_key (tr e1 Buy)
     | _ -> false);
  let a3 = admit_trades dd [ tr (u - 30) Buy ] in
  check
    "documented reuse never waives an undocumented event time"
    (a3.fresh = []
     &&
     match a3.conflicts with
     | [ { kind = Event_time; _ } ] -> true
     | _ -> false);
  let half = new_dedup ~reuse:[ trade_key (tr e1 Buy) ] () in
  check
    "reuse needs both composite identities documented"
    (let a = admit_trades half [ tr e1 Buy; tr e2 Buy ] in
     a.fresh = []
     &&
     match a.conflicts with
     | [ { kind = Event_time; _ } ] -> true
     | _ -> false);
  (* The documented fills are recovered as flow: $1.6M + $1.6M is a $3.2M buy. *)
  let rs = block_case [] in
  let with_fills ts = (List.hd rs :: List.map (fun t -> Trade t) ts) @ List.tl rs in
  let shocks, t = detect ~reuse p2 (with_fills [ tr e2 Buy; tr e1 Buy ]) in
  check
    "documented reuse: both fills count toward the flow"
    (t.conflicts = []
     &&
     match shocks with
     | [ s ] -> close s.signed_usd 3.2e6
     | _ -> false);
  let shocks, t = detect p2 (with_fills [ tr e1 Buy; tr e2 Buy ]) in
  check
    "undocumented reuse: a conflict, no shock"
    (shocks = [] && List.length t.conflicts = 1);
  (* Through the parser and ingest, then the detector: both tallies are checked. *)
  let line ?(local = u - 1) evs = fills_line ~local ~block:(u - 50) evs in
  let leg t side = hl_fill ~t side "100000.0" "16.0" 4242 in
  let pipeline lines =
    let tl = new_tally () in
    let dedup = new_dedup ~reuse () in
    let trades = List.concat_map (ingest ~coin:"BTC" tl ~dedup) lines in
    let shocks, t = detect ~reuse p2 ((List.hd rs :: trades) @ List.tl rs) in
    shocks, tl, t
  in
  let shocks, tl, t = pipeline [ line [ leg e1 "B"; leg e2 "B" ] ] in
  check
    "ingest + detector, documented reuse: buy recovered, replay valid"
    (List.length shocks = 1 && replay_check tl t = Ok ());
  let shocks, tl, t =
    pipeline [ line [ leg e1 "B"; leg e2 "B" ]; line ~local:(u + 999) [ leg e1 "A" ] ]
  in
  check
    "ingest + detector, conflicting aggressor after documented reuse: both tallies report"
    (shocks = []
     && List.length tl.conflicts = 1
     && List.length t.conflicts = 1
     &&
     match replay_check tl t with
     | Error [ _; _ ] -> true
     | _ -> false);
  check
    "replay check reads the detector tally too"
    (Result.is_error (replay_check (new_tally ()) t))
;;

(* A pending check or expiry is resolved before a new trigger in the same millisecond. *)
let () =
  let books =
    List.init 12 (fun i ->
      mk_book ~rcv:0 (u - 60_000 + (i * 5_000)) ~bid_usd:1e5 ~ask_usd:1e5)
  in
  let refill_and_trigger =
    books
    @ [ mk_trade ~rcv:20 (u - 20) Buy 3.1e6
      ; mk_book ~rcv:0 (u + 10_000) ~bid_usd:1e5 ~ask_usd:1e5
      ; mk_trade ~rcv:20 (u + 9_980) Buy 3.1e6
      ; mk_book ~rcv:0 (u + 20_000) ~bid_usd:1e5 ~ask_usd:1e5
      ]
  in
  let shocks, t = detect p2 refill_and_trigger in
  check
    "same ms: the pending check refills first, then a new trigger is considered"
    (shocks = [] && t.refilled = 2 && t.candidates = 2 && t.no_check_book = 0);
  let expire_and_trigger =
    books
    @ [ mk_trade ~rcv:20 (u - 20) Buy 3.1e6; mk_trade ~rcv:20 (u + 15_981) Buy 3.1e6 ]
  in
  let _, t = detect p2 expire_and_trigger in
  check
    "same ms: an expired pending is counted first, then a new trigger is considered"
    (t.no_check_book = 1 && t.candidates = 2);
  let confirm_and_trigger =
    books
    @ [ mk_trade ~rcv:20 (u - 20) Buy 3.1e6
      ; mk_book ~rcv:0 (u + 10_000) ~bid_usd:1e5 ~ask_usd:5e4
      ; mk_trade ~rcv:20 (u + 9_980) Buy 3.1e6
      ]
  in
  let shocks, t = detect p2 confirm_and_trigger in
  check
    "same ms: a confirmed shock starts the cooldown before the new trades"
    (List.length shocks = 1 && t.candidates = 1)
;;

(* ---- Integration-review open points on 075a9a4 ---- *)
let () =
  let books =
    List.init 12 (fun i ->
      mk_book ~rcv:0 (u - 60_000 + (i * 5_000)) ~bid_usd:1e5 ~ask_usd:1e5)
  in
  let trig = mk_trade ~rcv:20 (u - 20) Buy 3.1e6 in
  let _, t = detect p2 (books @ [ trig ]) in
  check
    "R4 repro: a check pending at end of stream is accounted for"
    (t.candidates = 1
     && t.refilled + t.not_aligned + t.no_check_book + t.shocks + t.pending_at_end = 1);
  check
    "a check pending at the end is counted apart from no_check_book"
    (t.pending_at_end = 1 && t.no_check_book = 0);
  (* Streaming: finish drops the pending check, so a later book cannot confirm it. *)
  let d = detector p2 in
  List.iter (fun r -> ignore (step d r)) (order_by_known ~lag_ms:0 (books @ [ trig ]));
  ignore (finish d);
  let late = step d (mk_book ~rcv:0 (u + 10_000) ~bid_usd:1e5 ~ask_usd:5e4) in
  let late =
    match late with
    | None -> flush d
    | s -> s
  in
  check
    "after finish a pending check cannot be confirmed by a later book"
    (late = None && (dtally d).pending_at_end = 1 && (dtally d).shocks = 0);
  (* Flush is only a chunk boundary: the pending check survives it and is confirmed. *)
  let d = detector p2 in
  List.iter (fun r -> ignore (step d r)) (order_by_known ~lag_ms:0 (books @ [ trig ]));
  ignore (flush d);
  let confirm = step d (mk_book ~rcv:0 (u + 10_000) ~bid_usd:1e5 ~ask_usd:5e4) in
  let confirm =
    match confirm with
    | None -> finish d
    | s -> s
  in
  check
    "flush keeps a pending check; a later book confirms it"
    (Option.is_some confirm && (dtally d).pending_at_end = 0);
  (* No pending at the end: nothing counted. *)
  let _, t = detect p2 books in
  check "no pending at the end, nothing counted" (t.pending_at_end = 0);
  (* A pending check expired before the end is no_check_book, not pending_at_end. *)
  let _, t = detect p2 (books @ [ trig; mk_trade ~rcv:20 (u + 70_001) Sell 1. ]) in
  check
    "a check past its deadline before the end is no_check_book"
    (t.candidates = 1 && t.no_check_book = 1 && t.pending_at_end = 0)
;;

(* Same known time, two books: a stale one and a fresh depleted one. Spec §2.1 orders by
   event time, so the stale book is the check whatever the source order. Pinned reading
   (see the [detector] doc): freshness is a requirement on the first check. *)
let () =
  let books =
    List.init 12 (fun i ->
      mk_book ~rcv:0 (u - 60_000 + (i * 5_000)) ~bid_usd:1e5 ~ask_usd:1e5)
  in
  let trig = mk_trade ~rcv:20 (u - 20) Buy 3.1e6 in
  let k = u + 10_000 in
  let stale = mk_book ~rcv:7_000 (k - 7_000) ~bid_usd:1e5 ~ask_usd:5e4 in
  let fresh = mk_book ~rcv:100 (k - 100) ~bid_usd:1e5 ~ask_usd:5e4 in
  let run order =
    let d = detector p2 in
    let out =
      List.filter_map (step d) (order_by_known ~lag_ms:0 (books @ [ trig ]) @ order)
    in
    out @ Option.to_list (flush d), dtally d
  in
  let a, ta = run [ fresh; stale ] in
  let b, tb = run [ stale; fresh ] in
  check
    "same ms: a stale first check ends the pending check before a fresher book"
    (a = [] && ta.no_check_book = 1 && ta.shocks = 0);
  check "same ms: source order does not change the stale-first result" (a = b && ta = tb);
  let c, _ = run [ fresh ] in
  check "control: the fresh book alone confirms" (List.length c = 1)
;;

(* Identity lifetime: no time eviction. A copy repeated long after the window is still a
   repeat; a new detector (the daily reset) starts empty. *)
let () =
  let books =
    List.init 12 (fun i ->
      mk_book ~rcv:0 (u - 60_000 + (i * 5_000)) ~bid_usd:1e5 ~ask_usd:1e5)
  in
  let first =
    { coin = "BTC"
    ; px = 100.
    ; sz = 100.
    ; aggressor = Buy
    ; event_ms = u - 20
    ; receipt_ms = Some u
    ; tid = 777_777
    ; tsource = Archive_fills
    }
  in
  let late = { first with receipt_ms = Some (u + 7_200_000) } in
  let d = detector p2 in
  List.iter
    (fun r -> ignore (step d r))
    (order_by_known ~lag_ms:0 (books @ [ Trade first; Trade late ]));
  ignore (flush d);
  let t = dtally d in
  check
    "a copy repeated two hours later is still dropped (no time eviction)"
    (t.dup_tid = 1 && identities d = 1);
  check "a new detector starts with an empty identity table" (identities (detector p2) = 0);
  let dd = new_dedup () in
  ignore (admit_trades dd [ first; late ]);
  check "dedup_size counts (coin, tid) entries" (dedup_size dd = 1)
;;

(* ---- Trigger traces (observation only) ---- *)
let () =
  let books =
    List.init 12 (fun i ->
      mk_book ~rcv:0 (u - 60_000 + (i * 5_000)) ~bid_usd:1e5 ~ask_usd:1e5)
  in
  let trig = mk_trade ~rcv:20 (u - 20) Buy 3.1e6 in
  let k = u + 10_000 in
  let one rs =
    let shocks, t, tr = detect_traced p2 rs in
    shocks, t, tr, detect p2 rs
  in
  let agrees (shocks, t, _, (s2, t2)) = shocks = s2 && t = t2 in
  let count r tr = List.length (List.filter (fun x -> x.result = r) tr) in
  let consistent (_, t, tr, _) =
    List.length tr = t.candidates
    && count Confirmed tr = t.shocks
    && count Refilled tr = t.refilled
    && count Not_aligned tr = t.not_aligned
    && count Stale_check tr + count No_book_by_deadline tr = t.no_check_book
    && count Open_at_end tr = t.pending_at_end
  in
  let confirm = one (books @ [ trig; mk_book ~rcv:0 k ~bid_usd:1e5 ~ask_usd:5e4 ]) in
  let refill = one (books @ [ trig; mk_book ~rcv:0 k ~bid_usd:1e5 ~ask_usd:1e5 ]) in
  let stale =
    one
      (books
       @ [ trig
         ; mk_book ~rcv:100 (k - 100) ~bid_usd:1e5 ~ask_usd:5e4
         ; mk_book ~rcv:7_000 (k - 7_000) ~bid_usd:1e5 ~ask_usd:5e4
         ])
  in
  let expired = one (books @ [ trig; mk_trade ~rcv:20 (u + 70_001) Sell 1. ]) in
  let open_end = one (books @ [ trig ]) in
  let cases = [ confirm; refill; stale; expired; open_end ] in
  check "traced detect gives the same shocks and counters" (List.for_all agrees cases);
  check "one trace per candidate, results match counters" (List.for_all consistent cases);
  (* b_0 is the latest book known by u - window: the one at u - 60 s. *)
  let prior_ev = u - 60_000 in
  (match confirm with
   | [ _ ], _, [ x ], _ ->
     check
       "trace of a confirmation: prior and check book times"
       (x.trigger_ms = u
        && x.trigger_sign = 1
        && x.prior_event_ms = prior_ev
        && x.prior_known_ms = prior_ev
        && x.check_known_ms = Some k
        && x.check_event_ms = Some k
        && x.result = Confirmed)
   | _ -> check "trace of a confirmation: prior and check book times" false);
  (match refill with
   | _, _, [ x ], _ -> check "trace of a refill" (x.result = Refilled)
   | _ -> check "trace of a refill" false);
  (match stale with
   | _, _, [ x ], _ ->
     check
       "trace of a stale first check names the stale book"
       (x.result = Stale_check
        && x.check_known_ms = Some k
        && x.check_event_ms = Some (k - 7_000))
   | _ -> check "trace of a stale first check names the stale book" false);
  (match expired, open_end with
   | (_, _, [ x ], _), (_, _, [ y ], _) ->
     check
       "trace of an expiry and of a check open at the end have no check book"
       (x.result = No_book_by_deadline
        && x.check_known_ms = None
        && y.result = Open_at_end
        && y.check_event_ms = None)
   | _ ->
     check "trace of an expiry and of a check open at the end have no check book" false);
  (* A conflicting copy of the trigger's own trade cancels the pending check. *)
  let tr0 =
    { coin = "BTC"
    ; px = 100.
    ; sz = 31_000.
    ; aggressor = Buy
    ; event_ms = u - 20
    ; receipt_ms = Some u
    ; tid = 888_888
    ; tsource = Archive_fills
    }
  in
  let clash = { tr0 with aggressor = Sell; receipt_ms = Some (u + 1_000) } in
  let _, t, tr = detect_traced p2 (books @ [ Trade tr0; Trade clash ]) in
  check
    "trace of a check cancelled by a conflict"
    (t.candidates = 1
     &&
     match tr with
     | [ x ] -> x.result = Cancelled_by_conflict && x.check_known_ms = None
     | _ -> false);
  (* A check still pending is listed only once it ends. *)
  let d = detector p2 in
  List.iter (fun r -> ignore (step d r)) (order_by_known ~lag_ms:0 (books @ [ trig ]));
  ignore (flush d);
  let before = traces d in
  ignore (finish d);
  check
    "a pending check is traced only when it ends"
    (before = [] && List.length (traces d) = 1)
;;

(* ---- UTC day boundary (W21C leakage audit) ---- *)
let midnight = days_of_civil 2026 6 2 * day

(* The same fixture as the trigger tests, shifted so the trigger is [at]. *)
let day_case ?(check_ask = 5e4) at =
  let books =
    List.init 12 (fun i ->
      mk_book ~rcv:0 (at - 60_000 + (i * 5_000)) ~bid_usd:1e5 ~ask_usd:1e5)
  in
  books
  @ [ mk_trade ~rcv:20 (at - 20) Buy 3.1e6
    ; mk_book ~rcv:0 (at + 10_000) ~bid_usd:1e5 ~ask_usd:check_ask
    ]
;;

let () =
  let shocks, t, tr = detect_traced p2 (day_case (midnight - 5_000)) in
  check "R6 repro: a check book from the next UTC day cannot confirm" (shocks = []);
  check
    "a check still pending at UTC midnight is dropped by the reset"
    (t.pending_at_end = 1
     && t.day_resets = 1
     && t.cross_day_check = 0
     && t.no_check_book = 0
     && t.candidates = 1
     &&
     match tr with
     | [ x ] -> x.result = Open_at_end && x.check_known_ms = None
     | _ -> false);
  (* Trigger 30 s after midnight: the reset re-arms the 60 s warm-up at the first group
     of the new day, so nothing is raised and no previous-day book is consulted. *)
  let shocks, t = detect p2 (day_case (midnight + 30_000)) in
  check
    "a trigger within the re-armed warm-up after midnight raises nothing"
    (shocks = []
     && t.candidates = 0
     && t.cross_day_prior = 0
     && t.stale_prior = 0
     && t.day_resets = 1);
  (* A check book known after midnight with an event time before it is still cross-day. *)
  let at = midnight - 9_000 in
  let rs =
    List.init 12 (fun i ->
      mk_book ~rcv:0 (at - 60_000 + (i * 5_000)) ~bid_usd:1e5 ~ask_usd:1e5)
    @ [ mk_trade ~rcv:20 (at - 20) Buy 3.1e6
      ; mk_book ~rcv:2_000 (midnight - 1_000) ~bid_usd:1e5 ~ask_usd:5e4
      ]
  in
  let shocks, t = detect p2 rs in
  check
    "a check book known after midnight cannot confirm even with a same-day event time"
    (shocks = [] && t.pending_at_end = 1 && t.cross_day_check = 0);
  (* Within one day the guard never fires: the same fixture away from midnight. *)
  let day_shift at = detect p2 (day_case at) in
  let a, ta = day_shift (midnight + 43_200_000) in
  let b, tb = day_shift (midnight - 43_200_000) in
  check
    "same-day controls confirm, with no cross-day counts"
    (List.length a = 1
     && List.length b = 1
     && ta.cross_day_prior + ta.cross_day_check + tb.cross_day_prior + tb.cross_day_check
        = 0);
  (* The last check that fits in one day: trigger 10.001 s before midnight. *)
  let shocks, t = detect p2 (day_case (midnight - 10_001)) in
  check
    "a check whose book lands just before midnight still confirms"
    (List.length shocks = 1 && t.cross_day_check = 0)
;;

(* ---- Numerics (PR 39 audit, D1 and D2) ---- *)
let h1 = { p2 with refill_frac = 0.8 }
let lv lpx lsz = { lpx; lsz }

let nbook t bids asks =
  Book
    { bcoin = "BTC"
    ; bevent_ms = t
    ; breceipt_ms = Some t
    ; bids
    ; asks
    ; bsource = Archive_book
    }
;;

let nbuy t tid px sz =
  Trade
    { coin = "BTC"
    ; px
    ; sz
    ; aggressor = Buy
    ; event_ms = t
    ; receipt_ms = Some t
    ; tid
    ; tsource = Archive_fills
    }
;;

let deep_bids = Array.init 5 (fun i -> lv (999. -. float_of_int i) 100.)

(* D1: every check size is exactly 4/5 of the prior size in decimal, so the depth ratio
   is exactly 0.80 (refilled), but the float sums land about 1e-16 below. *)
let asks_prior =
  [| lv 1018.53 9.720
   ; lv 1026.15 8.740
   ; lv 1041.45 6.365
   ; lv 1079.74 6.250
   ; lv 1091.42 0.110
  |]
;;

let asks_check =
  [| lv 1018.53 7.776
   ; lv 1026.15 6.992
   ; lv 1041.45 5.092
   ; lv 1079.74 5.000
   ; lv 1091.42 0.088
  |]
;;

let () =
  let _, t =
    detect
      h1
      [ nbook 0 deep_bids asks_prior
      ; nbuy 60_000 900_001 100000. 30.
      ; nbook 70_000 deep_bids asks_check
      ]
  in
  check
    "D1 repro: a refill of exactly 0.80 in decimal is refilled, not a shock"
    (t.candidates = 1 && t.refilled = 1 && t.shocks = 0)
;;

(* D2: the window at 60.5 s holds $2,983,140.32 + $16,859.68 = $3,000,000.00 in both
   streams; stream A also had a trade at 0 that left the window first. *)
let () =
  let cents t tid c = nbuy t tid (float_of_int c /. 100.) 1. in
  let gate rs =
    let _, t = detect { h1 with stale_ms = 0 } rs in
    t.stale_prior
  in
  let window = [ cents 30_000 900_102 298_314_032; cents 60_500 900_103 1_685_968 ] in
  let a = gate (nbook 0 deep_bids deep_bids :: cents 0 900_101 130_577_138 :: window) in
  let b = gate (nbook 0 deep_bids deep_bids :: window) in
  check "D2 repro: a trade that left the window cannot change the flow gate" (a = b);
  check "D2: the window's $3,000,000.00 passes the gate in both streams" (a = 1 && b = 1)
;;

(* D1 boundary neighbours: clearly below 0.80 still confirms, clearly above refills. *)
let () =
  let scaled f = Array.map (fun l -> { l with lsz = l.lsz *. f }) asks_prior in
  let run asks =
    snd
      (detect
         h1
         [ nbook 0 deep_bids asks_prior
         ; nbuy 60_000 900_201 100000. 30.
         ; nbook 70_000 deep_bids asks
         ])
  in
  let t = run (scaled 0.7999) in
  check "a refill of 0.7999 is still a shock" (t.shocks = 1 && t.refilled = 0);
  let t = run (scaled 0.8001) in
  check "a refill of 0.8001 is refilled" (t.shocks = 0 && t.refilled = 1);
  (* Kevin's rule at the boundary, one size changed by one float step: below 0.80 is
     depleted, exactly 0.80 replenished, with no tolerance either way. *)
  let nudge f =
    Array.mapi (fun i l -> if i = 3 then { l with lsz = f l.lsz } else l) asks_check
  in
  let t = run (nudge Float.pred) in
  check
    "one float step below exactly 0.80 is depleted: a shock"
    (t.shocks = 1 && t.refilled = 0);
  let t = run (nudge Float.succ) in
  check "one float step above exactly 0.80 is refilled" (t.shocks = 0 && t.refilled = 1);
  let t = run asks_check in
  check "exactly 0.80 in decimal is refilled" (t.shocks = 0 && t.refilled = 1)
;;

(* ---- UTC-midnight reset inside the detector (closeout) ---- *)
let () =
  (* One detector over two days equals a fresh detector per UTC day: a shock 10 min
     before midnight would hold a 15 min cooldown past the second trigger, but the
     reset clears it. *)
  let day1 = day_case (midnight - 600_000)
  and day2 = day_case (midnight + 120_000) in
  let both, t = detect p2 (day1 @ day2) in
  let a, _ = detect p2 day1
  and b, _ = detect p2 day2 in
  check
    "one detector across midnight equals a fresh detector per UTC day"
    (List.length both = 2 && both = a @ b && t.day_resets = 1);
  (* Deduplication covers the previous UTC date: a copy of a pre-midnight print known
     after midnight is still a duplicate, and a conflicting one is still a conflict. *)
  let print ?(px = 100.) rcv =
    Trade
      { coin = "BTC"
      ; px
      ; sz = 10.
      ; aggressor = Buy
      ; event_ms = midnight - 1_000
      ; receipt_ms = Some (midnight - 1_000 + rcv)
      ; tid = 7_777_001
      ; tsource = Archive_fills
      }
  in
  let _, t = detect p2 [ print 500; print 5_000 ] in
  check
    "a copy known after midnight is still deduplicated"
    (t.dup_tid = 1 && t.day_resets = 1);
  let _, t = detect p2 [ print 500; print ~px:101. 5_000 ] in
  check
    "a conflicting copy known after midnight is still a conflict"
    (t.dup_conflict >= 1 && t.conflicts <> []);
  (* Identities older than the previous UTC date are dropped at the reset. *)
  let d = detector p2 in
  let at day_off =
    Trade
      { coin = "BTC"
      ; px = 100.
      ; sz = 1.
      ; aggressor = Buy
      ; event_ms = midnight + (day_off * day)
      ; receipt_ms = Some (midnight + (day_off * day))
      ; tid = 7_777_100 + day_off
      ; tsource = Archive_fills
      }
  in
  ignore (step d (at 0));
  ignore (step d (at 1));
  ignore (flush d);
  let after_one = identities d in
  ignore (step d (at 2));
  ignore (flush d);
  check
    "the reset keeps the previous date's identities and drops older ones"
    (after_one = 2 && identities d = 2)
;;

(* PR 33's edge case: the rounded [0.8 *. prior] lies below 4/5 of the prior, so a plain
   [opp < 0.8 *. prior] calls this check refilled; exactly, it is depleted, as PR 33's
   label says. *)
let () =
  let p = Float.of_string "0x1.43d70a3d70a26p+1" in
  let side px = Array.init 5 (fun _ -> { lpx = px; lsz = 1. }) in
  check
    "PR 33 edge: a check at the rounded 0.8 * prior is depleted"
    (Hl_flow_shock.depleted h1 ~opp:(side (0.8 *. p)) ~prior:(side p))
;;

(* ---- Hostile trade values (PR 43 adversarial suite) ---- *)
let () =
  let books =
    List.init 12 (fun i ->
      mk_book ~rcv:0 (u - 60_000 + (i * 5_000)) ~bid_usd:1e5 ~ask_usd:1e5)
  in
  let world =
    books
    @ [ mk_trade ~rcv:20 (u - 20) Buy 3.1e6
      ; mk_book ~rcv:0 (u + 10_000) ~bid_usd:1e5 ~ask_usd:5e4
      ]
  in
  let base, _ = detect p2 world in
  let raw ?(side = Buy) ev rcv tid px sz =
    Trade
      { coin = "BTC"
      ; px
      ; sz
      ; aggressor = side
      ; event_ms = ev
      ; receipt_ms = Some (ev + rcv)
      ; tid
      ; tsource = Archive_fills
      }
  in
  let finite_shock (x : shock) =
    Float.is_finite x.signed_usd && Float.is_finite x.ratio
  in
  List.iter
    (fun (name, px, sz) ->
       let shocks, _ = detect p2 (world @ [ raw (u - 21) 20 910_001 px sz ]) in
       check
         (Printf.sprintf
            "R8 repro: a %s print leaves the shock unchanged and finite"
            name)
         (List.for_all finite_shock shocks && shocks = base))
    [ "NaN price", nan, 1.
    ; "NaN size", 100., nan
    ; "infinite size", 100., infinity
    ; "negative size", 100., -1e9
    ; "zero price", 0., 1e9
    ; "overflowing", 1e10, 1e300
    ];
  (* A NaN print five minutes earlier must not hide the shock. *)
  let shocks, _ = detect p2 (raw (u - 300_000) 0 910_002 nan 1. :: world) in
  check "R8 repro: a NaN print 5 min earlier does not hide a later shock" (shocks = base);
  List.iter
    (fun x ->
       let pair =
         (* event after the trigger's trade, so the canonical order sums it last *)
         [ raw (u - 10) 10 910_003 1. x; raw ~side:Sell (u - 10) 10 910_004 1. x ]
       in
       let shocks, _ = detect p2 (world @ pair) in
       check
         (Printf.sprintf
            "R8 repro: an offsetting $%g pair in the trigger block changes no shock"
            x)
         (shocks = base))
    [ 1e9; 1e12; 1e22; 1e300 ]
;;

let () =
  let books =
    List.init 12 (fun i ->
      mk_book ~rcv:0 (u - 60_000 + (i * 5_000)) ~bid_usd:1e5 ~ask_usd:1e5)
  in
  let raw ?(side = Buy) ev rcv tid px sz =
    Trade
      { coin = "BTC"
      ; px
      ; sz
      ; aggressor = side
      ; event_ms = ev
      ; receipt_ms = Some (ev + rcv)
      ; tid
      ; tsource = Archive_fills
      }
  in
  let world =
    books
    @ [ mk_trade ~rcv:20 (u - 20) Buy 3.1e6
      ; mk_book ~rcv:0 (u + 10_000) ~bid_usd:1e5 ~ask_usd:5e4
      ]
  in
  let base, _ = detect p2 world in
  let _, t =
    detect
      p2
      (world
       @ [ raw (u - 21) 20 920_001 nan 1.
         ; raw (u - 21) 20 920_002 100. infinity
         ; raw (u - 21) 20 920_003 100. (-1.)
         ; raw (u - 21) 20 920_004 0. 1.
         ; raw (u - 21) 20 920_005 1e10 1e300
         ])
  in
  check
    "refused prints are counted as bad_trade, not flow"
    (t.bad_trade = 5 && t.dup_tid = 0);
  (* Offsetting $1e22 prints in two different groups inside the window. *)
  let shocks, _ =
    detect
      p2
      (world
       @ [ raw (u - 30_000) 0 920_011 1. 1e22
         ; raw ~side:Sell (u - 29_000) 0 920_012 1. 1e22
         ])
  in
  check "offsetting $1e22 prints in separate groups change no shock" (shocks = base);
  check
    "fsum is exact on cancelling values in any order"
    (fsum [ 3.1e6; 1e22; -1e22 ] = 3.1e6
     && fsum [ 1e22; 3.1e6; -1e22 ] = 3.1e6
     && fsum [ 0.1; 0.2; -0.3 ] = 2.7755575615628914e-17
     && fsum [] = 0.)
;;

(* ---- Exported eligibility rules (for PR 34's replay) ---- *)
let () =
  let book bids asks =
    { bcoin = "BTC"
    ; bevent_ms = 0
    ; breceipt_ms = Some 0
    ; bids
    ; asks
    ; bsource = Archive_book
    }
  in
  let asks5 = Array.init 5 (fun i -> lv (1001. +. float_of_int i) 1.) in
  let good = book deep_bids asks5 in
  let usd5 a = Array.fold_left (fun acc l -> acc +. (l.lpx *. l.lsz)) 0. a in
  check "book_valid accepts five ordered levels per side" (book_valid good);
  check
    "book_depth sums the best five levels per side"
    (book_depth good = Some (usd5 deep_bids, usd5 asks5));
  check
    "book_valid refuses one level, misordered, crossed or invalid books"
    ((not (book_valid (book [| lv 999. 100. |] asks5)))
     && (not
           (book_valid (book deep_bids (Array.of_list (List.rev (Array.to_list asks5))))))
     && (not
           (book_valid (book deep_bids (Array.map (fun l -> lv (l.lpx -. 10.) 1.) asks5))))
     && (not
           (book_valid
              (book
                 deep_bids
                 (Array.mapi (fun i l -> if i = 2 then lv l.lpx nan else l) asks5))))
     && book_depth (book [| lv 999. 100. |] asks5) = None);
  let tr px sz =
    { coin = "BTC"
    ; px
    ; sz
    ; aggressor = Buy
    ; event_ms = 0
    ; receipt_ms = Some 0
    ; tid = 1
    ; tsource = Archive_fills
    }
  in
  check
    "trade_ok refuses non-finite, non-positive and overflowing prints"
    (trade_ok (tr 1000. 1.)
     && trade_ok (tr 1. 1e22)
     && (not (trade_ok (tr nan 1.)))
     && (not (trade_ok (tr 1000. infinity)))
     && (not (trade_ok (tr 0. 1.)))
     && (not (trade_ok (tr 1000. (-1.))))
     && not (trade_ok (tr 1e10 1e300)));
  check
    "depleted decides 0.80 exactly on decimal depths"
    (let sz f = Array.map (fun l -> { l with lsz = l.lsz *. f }) asks_prior in
     (not (Hl_flow_shock.depleted h1 ~opp:asks_check ~prior:asks_prior))
     && Hl_flow_shock.depleted h1 ~opp:(sz 0.79) ~prior:asks_prior
     && (not (Hl_flow_shock.depleted h1 ~opp:(sz 0.81) ~prior:asks_prior))
     && (not (Hl_flow_shock.depleted h1 ~opp:asks_prior ~prior:asks_prior))
     && Hl_flow_shock.depleted
          h1
          ~opp:
            (Array.mapi
               (fun i l -> if i = 0 then { l with lsz = Float.pred l.lsz } else l)
               asks_check)
          ~prior:asks_prior)
;;

(* ---- Incremental exact window sum (21E perf patch) ---- *)
let () =
  let module E = Exact_sum in
  (* CPython's math.fsum vectors, including the half-way correction cases. *)
  check
    "Exact_sum total is correctly rounded on math.fsum vectors"
    (List.for_all
       (fun (xs, want) -> E.total (E.of_list xs) = want && fsum xs = want)
       [ [ 1.0; 1e100; 1.0; -1e100 ], 2.0
       ; [ ldexp 1. 53; -0.5; -.ldexp 1. (-54) ], ldexp 1. 53 -. 1.
       ; [ ldexp 1. 53; 1.0; ldexp 1. (-100) ], ldexp 1. 53 +. 2.
       ; [ ldexp 1. 53 +. 10.; 1.0; ldexp 1. (-100) ], ldexp 1. 53 +. 12.
       ; [ ldexp 1. 53 -. 4.; 0.5; ldexp 1. (-54) ], ldexp 1. 53 -. 3.
       ; [], 0.
       ]);
  (* Random pushes and evictions: the running partials give the same total as a rebuild
     from the values still in the window, so the total depends only on the window. *)
  let seed = ref 12345 in
  let next () =
    seed := ((!seed * 1103515245) + 12345) land 0x3FFFFFFF;
    !seed
  in
  let value () =
    let m = float_of_int (next () mod 1_000_000) /. 100. in
    let e = float_of_int (next () mod 17) in
    let v = m *. (10. ** e) in
    if next () mod 2 = 0 then v else -.v
  in
  let ps = ref E.empty
  and win = Queue.create ()
  and ok = ref true in
  for _ = 1 to 5_000 do
    if Queue.length win > 0 && next () mod 3 = 0
    then ps := E.add !ps (-.Queue.pop win)
    else (
      let v = value () in
      Queue.push v win;
      ps := E.add !ps v);
    let xs = List.of_seq (Queue.to_seq win) in
    if E.total !ps <> E.total (E.of_list xs) || E.total !ps <> fsum (List.rev xs)
    then ok := false
  done;
  check "incremental window total equals a rebuild from the window, 5000 steps" !ok;
  check
    "an emptied window has total exactly 0"
    (let p = E.of_list [ 0.1; 0.2; 1e22 ] in
     E.total (E.add (E.add (E.add p (-0.1)) (-1e22)) (-0.2)) = 0.);
  let huge = E.add (E.of_list [ 3.1e6 ]) max_float in
  let over = E.add huge max_float in
  check
    "an overflowing intermediate is flagged, and the rebuild recovers once it leaves"
    (E.finite huge
     && (not (E.finite over))
     && E.total (E.of_list [ 3.1e6; max_float ]) = max_float
     && E.total (E.of_list [ 3.1e6 ]) = 3.1e6)
;;

(* ---- Sessions and cadence ---- *)

let rth = Rth_equity nyse_2026_closed
let mon = days_of_civil 2026 6 1

let () =
  check
    "RTH summer open/close edges"
    (session_id rth (utc 2026 6 1 13 30) = Some mon
     && session_id rth (utc 2026 6 1 13 30 - 1) = None
     && session_id rth (utc 2026 6 1 20 0 - 1) = Some mon
     && session_id rth (utc 2026 6 1 20 0) = None);
  check
    "RTH winter open (EST)"
    (session_id rth (utc 2026 1 5 14 30) = Some (days_of_civil 2026 1 5)
     && session_id rth (utc 2026 1 5 13 30) = None);
  check
    "RTH closed on Good Friday and weekends"
    (session_id rth (utc 2026 4 3 15 0) = None
     && session_id rth (utc 2026 6 6 15 0) = None);
  check
    "24/5 opens Sunday 18:00 ET for Monday"
    (session_id Weekly_24_5 (utc 2026 6 7 22 0) = Some (mon + 7)
     && session_id Weekly_24_5 (utc 2026 6 7 22 0 - 1) = None);
  check
    "24/5 daily break and Friday close"
    (session_id Weekly_24_5 (utc 2026 6 1 21 30) = None
     && session_id Weekly_24_5 (utc 2026 6 1 22 0) = Some (mon + 1)
     && session_id Weekly_24_5 (utc 2026 6 5 20 59) = Some (mon + 4)
     && session_id Weekly_24_5 (utc 2026 6 5 21 0) = None
     && session_id Weekly_24_5 (utc 2026 6 6 12 0) = None);
  check "24x7 always open" (session_id Always (utc 2026 6 6 3 0) = Some (mon + 5));
  let sh t =
    { decision_ms = t
    ; trigger_ms = t
    ; sign = 1
    ; signed_usd = 1.
    ; ratio = 1.
    ; opp_prior_usd = 1.
    ; opp_now_usd = 1.
    ; imbalance_now = 1.
    ; mid = 1.
    ; spread_bps = 1.
    }
  in
  let shocks =
    [ sh (utc 2026 6 1 14 0)
    ; sh (utc 2026 6 1 15 0)
    ; sh (utc 2026 6 1 3 0)
    ; sh (utc 2026 6 3 19 0)
    ; sh (utc 2026 6 6 15 0)
    ]
  in
  let c = cadence rth ~observed:(List.init 7 (fun i -> mon + i)) shocks in
  check
    "RTH cadence: weekdays only, zeros kept, outside counted"
    (c.sessions_observed = 5
     && c.n_shocks = 3
     && c.outside = 2
     && c.max = 2
     && c.sessions_with_shock = 2
     && close c.mean 0.6
     && close c.variance 0.8
     && close c.n_eff_astra 2.
     && close c.n_eff_session 2.
     && List.assoc mon c.per_session = 2
     && List.assoc (mon + 1) c.per_session = 0);
  let c = cadence Always ~observed:(List.init 7 (fun i -> mon + i)) shocks in
  check
    "24x7 cadence counts every day"
    (c.sessions_observed = 7 && c.n_shocks = 5 && c.outside = 0)
;;

(* ---- Evaluator ---- *)

let base_shock t sign =
  { decision_ms = t
  ; trigger_ms = t - 5_000
  ; sign
  ; signed_usd = 1e6 *. float_of_int sign
  ; ratio = 1.5
  ; opp_prior_usd = 1e6
  ; opp_now_usd = 3e5
  ; imbalance_now = 0.5
  ; mid = 1e5
  ; spread_bps = 0.1
  }
;;

(* One shock per trading day at 11:00 ET from 2026-06-01. Quotes each second from
   decision - 13 min to decision + 14 min, receipt +100 ms; mid 50.00, half-spread
   0.005, then [pre] bp over the pre-decision horizon and [drift + noise] bp after entry. *)
let rec trading_days z n acc =
  if n = 0
  then List.rev acc
  else if session_id rth ((z * day) + (15 * 3_600_000)) <> None
  then trading_days (z + 1) (n - 1) (z :: acc)
  else trading_days (z + 1) n acc
;;

let fixture ?(pre = 0.) ?(noise = 0.) ?(sign = 1) ?(drop = fun _ -> false) ~days drift =
  let rng = Random.State.make [| 42 |] in
  let ds = trading_days mon days [] in
  let quotes = ref [] in
  let shocks =
    List.mapi
      (fun i z ->
         let dec = (z * day) + (15 * 3_600_000) in
         let e = noise *. (Random.State.float rng 2.0 -. 1.0) in
         let entry = dec + 500 in
         if not (drop i)
         then
           for s = -780 to 840 do
             let t = dec + (s * 1000) in
             let frac x a b =
               Float.max 0. (Float.min 1. (float_of_int (x - a) /. float_of_int (b - a)))
             in
             let bp =
               (pre *. frac t (entry - 720_000) entry)
               +. ((drift +. e) *. frac t entry (entry + 720_000))
             in
             let m = 50. *. (1. +. (float_of_int sign *. bp /. 1e4)) in
             quotes
             := { q_event_ms = t
                ; q_receipt_ms = Some (t + 100)
                ; bid = m -. 0.005
                ; ask = m +. 0.005
                }
                :: !quotes
           done;
         base_shock dec sign)
      ds
  in
  !quotes, shocks
;;

let free =
  { fee_bps_per_side = 0.
  ; fixed_usd_per_side = 0.
  ; notional_usd = 5_000.
  ; slippage_bps_per_side = 0.
  }
;;

let ecfg = { ibit_eval_config with costs = free }

let () =
  check
    "cost floor matches Astra's E key (4 bp spread -> 8.24 bp)"
    (close (cost_floor_bps ibit_eval_config.costs ~spread_bps:4.) 8.24);
  check
    "cost floor: per-contract fixed fee on a synthetic $800 nano contract"
    (close
       (cost_floor_bps
          { fee_bps_per_side = 0.
          ; fixed_usd_per_side = 0.40
          ; notional_usd = 800.
          ; slippage_bps_per_side = 0.
          }
          ~spread_bps:1.)
       11.);
  let q, s = fixture ~days:60 ~noise:10. 20. in
  let ev = evaluate ecfg ~target:q s in
  check
    "planted signal survives to review"
    (ev.verdict = Survives_to_review
     && ev.n_traded = 60
     && close ev.coverage 1.
     && ev.n_days = 60
     && ev.n_eff > 50.
     && ev.mean_gross_bps > 15.);
  check
    "net = gross - cost on every result"
    (List.for_all (fun r -> close r.net_bps (r.gross_mid_bps -. r.cost_bps)) ev.results);
  let q, s = fixture ~days:60 0. in
  check
    "no movement: kill_no_signal"
    ((evaluate ecfg ~target:q s).verdict = Kill_no_signal);
  let q, s = fixture ~days:60 3. in
  check
    "gross below the cost floor: kill_cost_floor"
    ((evaluate ibit_eval_config ~target:q s).verdict = Kill_cost_floor);
  let q, s = fixture ~days:60 ~pre:5. ~noise:4. 20. in
  let ev = evaluate ecfg ~target:q s in
  check
    "momentum baseline takes the same trade: kill_baseline"
    (ev.verdict = Kill_baseline
     && List.for_all (fun r -> close r.paired_bps 0.) ev.results
     && ev.mean_net_bps > 0.);
  let q, s = fixture ~days:60 ~noise:300. 5. in
  check
    "noisy small edge: underpowered or killed, never survives"
    ((evaluate ecfg ~target:q s).verdict <> Survives_to_review);
  let q, s = fixture ~days:60 ~noise:10. ~drop:(fun i -> i mod 10 = 0) 20. in
  let ev = evaluate ecfg ~target:q s in
  check
    "missing target quotes: machinery failure on coverage"
    (match ev.verdict with
     | Machinery_failure _ ->
       (* Day 0 has no earlier quote; later dropped days find the previous day's. *)
       List.assoc Missing_entry_quote ev.excluded = 1
       && List.assoc Stale_entry_quote ev.excluded = 5
       && ev.n_traded = 54
     | _ -> false);
  let q, s = fixture ~days:20 ~noise:10. 20. in
  check
    "too few sessions: inconclusive_insufficient_n"
    ((evaluate ecfg ~target:q s).verdict = Inconclusive_insufficient_n);
  let q, s = fixture ~days:60 ~sign:(-1) ~noise:10. 20. in
  let ev = evaluate ecfg ~target:q s in
  check
    "long-only refuses sell shocks as out of scope"
    (ev.n_traded = 0 && List.assoc Short_not_allowed ev.excluded = 60);
  let ev = evaluate { ecfg with direction = Long_short; session = Always } ~target:q s in
  check
    "long-short trades sell shocks profitably"
    (ev.n_traded = 60 && ev.mean_net_bps > 15.);
  (* Session, overlap and receipt causality on single shocks. *)
  let q, _ = fixture ~days:1 20. in
  let open_ = utc 2026 6 1 13 30 in
  let one t = evaluate ecfg ~target:q [ base_shock t 1 ] in
  check
    "decision before the open: out_of_session"
    (List.assoc Out_of_session (one (open_ - 60_000)).excluded = 1);
  check
    "exit after the close: exit_outside_session"
    (List.assoc Exit_outside_session (one (utc 2026 6 1 19 50)).excluded = 1);
  let dec = utc 2026 6 1 15 0 in
  let ev = evaluate ecfg ~target:q [ base_shock dec 1; base_shock (dec + 300_000) 1 ] in
  check
    "overlapping position refused"
    (ev.n_traded = 1 && List.assoc Overlap ev.excluded = 1);
  let entry = dec + 500 in
  let late =
    [ { q_event_ms = entry - 100
      ; q_receipt_ms = Some (entry + 50)
      ; bid = 49.995
      ; ask = 50.005
      }
    ]
  in
  check
    "entry quote received after entry is unusable"
    (List.assoc
       Missing_entry_quote
       (evaluate ecfg ~target:late [ base_shock dec 1 ]).excluded
     = 1);
  let nor =
    [ { q_event_ms = entry - 100; q_receipt_ms = None; bid = 49.995; ask = 50.005 } ]
  in
  check
    "quote with no receipt is never known"
    (List.assoc
       Missing_entry_quote
       (evaluate ecfg ~target:nor [ base_shock dec 1 ]).excluded
     = 1);
  let old =
    [ { q_event_ms = entry - 3_000
      ; q_receipt_ms = Some (entry - 2_900)
      ; bid = 49.995
      ; ask = 50.005
      }
    ]
  in
  check
    "stale entry quote refused"
    (List.assoc
       Stale_entry_quote
       (evaluate ecfg ~target:old [ base_shock dec 1 ]).excluded
     = 1);
  let bar =
    quote_of_bar ~close_ms:entry ~delay_ms:60_000 ~half_spread_bps:1. ~close:50.
  in
  check
    "bar quote: known only after its delay, widened by the half-spread"
    (bar.q_receipt_ms = Some (entry + 60_000)
     && close bar.ask 50.005
     && close bar.bid 49.995
     && List.assoc
          Missing_entry_quote
          (evaluate ecfg ~target:[ bar ] [ base_shock dec 1 ]).excluded
        = 1);
  check
    "exclusion coverage roles"
    (counts_against_coverage Missing_exit_quote
     && not
          (counts_against_coverage Short_not_allowed
           || counts_against_coverage Out_of_session));
  check
    "verdict names"
    (verdict_name Kill_cost_floor = "kill_cost_floor"
     && exclusion_name Overlap = "overlap")
;;

(* Conflicts keep their order in {!replay_check}, and recording one does not copy the
   ones before it: twice as many allocate about twice as much, not four times. *)
let () =
  let t0 = 1_780_000_000_000 in
  let trade i px =
    { coin = "BTC"
    ; px
    ; sz = 0.01
    ; aggressor = Buy
    ; event_ms = t0 + (i * 1000)
    ; receipt_ms = Some (t0 + (i * 1000) + 40)
    ; tid = i
    ; tsource = Archive_fills
    }
  in
  let run n =
    let d = detector p2 in
    let before = Gc.allocated_bytes () in
    for i = 1 to n do
      ignore (step d (Trade (trade i 100_000.)));
      ignore (step d (Trade (trade i 100_001.)))
    done;
    ignore (finish d);
    let used = Gc.allocated_bytes () -. before in
    match replay_check (new_tally ()) (dtally d) with
    | Ok () -> [], used
    | Error cs -> List.map (fun c -> c.key.ktid) cs, used
  in
  let ids, small = run 3_000 in
  check "conflicts are listed oldest first" (ids = List.init 3_000 (fun i -> i + 1));
  let ids, large = run 6_000 in
  check "every conflict is listed once" (List.length ids = 6_000);
  check "recording conflicts allocates linearly" (large < 3. *. small)
;;

let () =
  if !failures > 0
  then (
    Printf.printf "%d failure(s)\n" !failures;
    exit 1)
  else print_endline "all hl_flow_shock checks passed"
;;

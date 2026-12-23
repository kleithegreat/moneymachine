(* Synthetic checks for Ibit_witness: leg pairing, block and order-id checks, repeats and
   documented retransmissions, dir/side agreement, side inversion, bare tid reuse, order
   pairs across blocks, archive dating and the H-1 witness criteria at and one step past
   each threshold. Every leg is constructed here; nothing is read from disk. *)

open Ibit_witness

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

(* Every fixture below also goes through the bounded witness: at spill sizes 1 to 7, or
   at 5,000 for the criteria's large streams. *)
let run config legs =
  let module S = Ibit_witness_stream in
  let r = run config legs in
  let want = Result.map S.summarize r in
  List.iter
    (fun spill ->
       let dir = Filename.temp_dir "ibit_witness" "" in
       let w = S.create ~spill ~fan_in:2 (Ibit_spill.Store.create dir) config in
       List.iter (S.add w) legs;
       if Result.map fst (S.finish w) <> want
       then check (Printf.sprintf "bounded witness agrees at spill %d" spill) false;
       Array.iter (fun n -> Sys.remove (Filename.concat dir n)) (Sys.readdir dir);
       Sys.rmdir dir)
    (if List.length legs > 500 then [ 5_000 ] else [ 1; 2; 3; 4; 5; 6; 7 ]);
  r
;;

let day_ms = 86_400_000
let fast_day = days_of_civil 2026 5 12
let slow_day = days_of_civil 2026 6 22
let slow_day2 = days_of_civil 2026 8 4
let src day line pos = { date = Printf.sprintf "%08d" day; hour = 0; line; pos }

(* The two legs of trade [n] at [ms]: a crossed taker and its resting maker. Order ids,
   block and line are derived from [n], so distinct [n] never share them. *)
let trade ?(sign = Buy) ?(tid = None) ms n =
  let day = utc_day_of_ms ms in
  let tside, tdir, mside, mdir =
    match sign with
    | Buy -> "B", "Open Long", "A", "Close Long"
    | Sell -> "A", "Open Short", "B", "Close Short"
  in
  let base =
    { coin = "BTC"
    ; user = "0xtaker"
    ; oid = string_of_int ((2 * n) + 1)
    ; block_number = string_of_int (1000 + n)
    ; block_time = Printf.sprintf "bt%d" n
    ; side = tside
    ; dir = tdir
    ; crossed = true
    ; px = "100000.5"
    ; sz = "0.01"
    ; time = string_of_int ms
    ; tid = string_of_int (Option.value ~default:(7000 + n) tid)
    ; hash = Printf.sprintf "0xh%d" n
    ; receipt_ms = Some (ms + 40)
    ; source = src day n 0
    }
  in
  ( base
  , { base with
      user = "0xmaker"
    ; oid = string_of_int ((2 * n) + 2)
    ; side = mside
    ; dir = mdir
    ; crossed = false
    ; source = src day n 1
    } )
;;

let legs (t, m) = [ t; m ]
let at day s = (day * day_ms) + (s * 1000)

let run_ok ?(config = h1_config) ls =
  match run config ls with
  | Ok r -> r
  | Error e -> failwith (error_name e)
;;

let names r = List.map discrepancy_name r.discrepancies
let holds r = r.verdict <> Pass
let one = trade (at slow_day 100) 1
let doc_of (t : leg) = { h1_config with documented = [ t.block_number, t.block_time ] }

(* ---- pairing ---- *)

let () =
  let r = run_ok (legs one) in
  check "clean pair: one match" (List.length r.matches = 1);
  check "clean pair: second leg is not a duplicate" (r.discrepancies = []);
  check "clean pair: taker buy sign" ((List.hd r.matches).sign = Buy);
  check
    "clean pair: known = max(event, receipt)"
    ((List.hd r.matches).known_ms = at slow_day 100 + 40);
  check "clean pair: slow era" ((List.hd r.matches).era = Slow);
  let s = run_ok (legs (trade ~sign:Sell (at slow_day 5) 2)) in
  check "sell trade: taker sell sign" ((List.hd s.matches).sign = Sell);
  let lag = run_ok ~config:{ h1_config with lag_ms = 250 } (legs one) in
  check "lag added after max" ((List.hd lag.matches).known_ms = at slow_day 100 + 290);
  let t, m = one in
  let late = run_ok [ t; { m with receipt_ms = Some (at slow_day 100 + 900) } ] in
  check
    "trade known when both legs known"
    ((List.hd late.matches).known_ms = at slow_day 100 + 900);
  let early = run_ok [ t; { m with receipt_ms = Some (at slow_day 90) } ] in
  check "receipt before event: K is the event time" (List.length early.matches = 1)
;;

(* ---- block identity and order ids ---- *)

let () =
  let t, m = one in
  let mis name m' faults =
    let r = run_ok [ t; m' ] in
    check (name ^ ": HOLD and no match") (holds r && r.matches = [] && names r = faults)
  in
  mis "block number differs" { m with block_number = "999999" } [ "pair_block" ];
  mis "block time differs" { m with block_time = "other" } [ "pair_block" ];
  mis "both legs carry the same oid" { m with oid = t.oid } [ "pair_same_oid" ];
  mis "resting oid missing" { m with oid = "" } [ "malformed"; "missing_leg" ];
  mis "resting oid not decimal" { m with oid = "0x12" } [ "malformed"; "missing_leg" ];
  let r = run_ok [ { t with oid = "" }; m ] in
  check "crossed oid missing: HOLD" (holds r && r.matches = []);
  mis "same side" { m with side = "B"; dir = "Open Long" } [ "pair_same_side" ];
  mis "price in another native precision" { m with px = "100000.50" } [ "pair_price" ];
  mis "size differs" { m with sz = "0.02" } [ "pair_size" ];
  let r = run_ok [ t ] in
  check "missing resting leg: HOLD" (holds r && names r = [ "missing_leg" ]);
  let r = run_ok [ m ] in
  check "missing crossed leg: HOLD" (holds r && names r = [ "missing_leg" ]);
  let r = run_ok [ t; { m with crossed = true } ] in
  check "two crossed legs, no resting: HOLD" (holds r && r.matches = [])
;;

(* ---- direction witness ---- *)

let flip = function
  | "B" -> "A"
  | _ -> "B"
;;

let () =
  let ts = List.init 5 (fun n -> trade (at slow_day (10 * n)) n) in
  let ok = run_ok (List.concat_map legs ts) in
  check "five clean trades match" (List.length ok.matches = 5 && ok.discrepancies = []);
  let inverted =
    List.concat_map
      (fun (t, m) -> [ { t with side = flip t.side }; { m with side = flip m.side } ])
      ts
  in
  let r = run_ok inverted in
  check
    "both legs' sides inverted: pairs still oppose"
    (not (List.mem "pair_same_side" (names r)));
  check
    "both legs' sides inverted: fails with every leg disagreeing"
    (holds r
     && r.matches = []
     && List.length (List.filter (( = ) "side_disagreement") (names r)) = 10);
  let t, m = one in
  let r = run_ok [ t; { m with dir = "Open Long" } ] in
  check "resting dir disagrees: HOLD" (holds r && r.matches = []);
  let r = run_ok [ { t with dir = "Liquidated Cross Long" }; m ] in
  check
    "other crossed action: counted, not a match, not a discrepancy"
    (r.matches = []
     && r.discrepancies = []
     && r.other_actions = [ "Liquidated Cross Long", 1 ]);
  let r = run_ok [ t; { m with dir = "Auto-Deleveraging" } ] in
  check "other resting action: crossed leg still witnesses" (List.length r.matches = 1);
  check "decode: Close Short is a buy" (decode_dir "Close Short" = Some Buy);
  check "decode: Close Long is a sell" (decode_dir "Close Long" = Some Sell);
  check
    "decode: exact strings only"
    (decode_dir "open long" = None && decode_dir "Buy" = None)
;;

(* ---- repeats and documented retransmissions ---- *)

let () =
  let t, m = one in
  let retx l = { l with source = { l.source with hour = 5; line = 77 } } in
  let r = run_ok [ t; m; retx t; retx m ] in
  check
    "undocumented repeat across lines: HOLD"
    (holds r && names r = [ "repeat_across_lines"; "repeat_across_lines" ]);
  let r = run_ok ~config:(doc_of t) [ t; m; retx t; retx m ] in
  check
    "documented retransmission counts once"
    (List.length r.matches = 1 && r.discrepancies = [] && r.explained_retransmissions = 2);
  let earlier l = { (retx l) with receipt_ms = Some (at slow_day 100 + 5) } in
  let r = run_ok ~config:(doc_of t) [ t; m; earlier t; earlier m ] in
  check
    "documented retransmission kept at earliest known time"
    ((List.hd r.matches).known_ms = at slow_day 100 + 5);
  let same_line l = { l with source = { l.source with pos = 9 } } in
  let r = run_ok ~config:(doc_of t) [ t; m; same_line t ] in
  check
    "repeat within a line is never a block retransmission"
    (holds r && names r = [ "repeat_within_line" ]);
  let r = run_ok ~config:(doc_of t) [ t; m; { (retx t) with oid = "424242" } ] in
  check
    "documentation never waives a content conflict"
    (holds r && r.matches = [] && names r = [ "content_conflict" ]);
  let r = run_ok ~config:(doc_of t) [ t; m; { (retx t) with hash = "0xother" } ] in
  check "differing hash is a conflict" (names r = [ "content_conflict" ]);
  let other_doc = { h1_config with documented = [ "1", "elsewhere" ] } in
  let r = run_ok ~config:other_doc [ t; m; retx t ] in
  check "documenting another block explains nothing" (names r = [ "repeat_across_lines" ])
;;

(* ---- bare tid reuse and order pairs ---- *)

let () =
  let a = trade ~tid:(Some 5) (at slow_day 10) 1 in
  let b = trade ~tid:(Some 5) (at slow_day 500) 2 in
  let r = run_ok (legs a @ legs b) in
  check
    "bare tid at another time: both trades kept"
    (List.length r.matches = 2 && r.discrepancies = [] && r.tid_reuse = [ "BTC", "5" ]);
  (* Same order pair and economics in a later block under a new trade key. *)
  let t, m = one in
  let later l =
    { l with
      time = string_of_int (at slow_day 130)
    ; tid = "99999"
    ; block_number = "5555"
    ; block_time = "bt5555"
    ; receipt_ms = Some (at slow_day 130 + 40)
    ; source = src slow_day 5555 l.source.pos
    }
  in
  let r = run_ok [ t; m; later t; later m ] in
  check
    "order pair repeated across blocks: HOLD, counted once"
    (holds r
     && List.length r.matches = 1
     && names r = [ "repeated_order_pair" ]
     && r.order_pairs_across_blocks = 1);
  let lt = later t in
  let r =
    run_ok
      ~config:{ h1_config with documented = [ lt.block_number, lt.block_time ] }
      [ t; m; lt; later m ]
  in
  check
    "documented order-pair repeat counts once at earliest"
    (r.discrepancies = []
     && List.length r.matches = 1
     && (List.hd r.matches).known_ms = at slow_day 100 + 40);
  let partial l = { (later l) with sz = "0.004" } in
  let r = run_ok [ t; m; partial t; partial m ] in
  check
    "order pair across blocks with other size: reported only"
    (List.length r.matches = 2 && r.discrepancies = [] && r.order_pairs_across_blocks = 1)
;;

(* ---- dating, receipts and malformed legs ---- *)

let () =
  let t, m = one in
  let last = (embargo_day * day_ms) - 1 in
  let receipt r (t, m) =
    [ { t with receipt_ms = Some r }; { m with receipt_ms = Some r } ]
  in
  let r = run_ok (receipt last (trade last 3)) in
  check "last archival millisecond accepted" (List.length r.matches = 1);
  let refused name ?(config = h1_config) ls =
    match run config ls with
    | Error e -> check name (error_name e = "embargoed_receipt")
    | Ok _ -> check name false
  in
  (* Event before the embargo, receipt at it: known only in the protected window. *)
  refused
    "receipt exactly at the embargo instant refused"
    (receipt (embargo_day * day_ms) (trade (last - 999) 3));
  refused
    "receipt after the embargo refused"
    (receipt (last + 5_000) (trade (last - 999) 3));
  refused
    "one embargoed receipt refuses the input"
    (legs one @ [ { t with receipt_ms = Some (embargo_day * day_ms) } ]);
  refused
    "lag carrying K exactly to the embargo refused"
    ~config:{ h1_config with lag_ms = 1 }
    (receipt last (trade (last - 999) 3));
  let r =
    run_ok
      ~config:{ h1_config with lag_ms = 1 }
      (receipt (last - 1) (trade (last - 999) 3))
  in
  check "lag leaving K one ms short accepted" (List.length r.matches = 1);
  (* No receipt, so only the event day can refuse it. *)
  (match
     run
       h1_config
       (List.map
          (fun l -> { l with receipt_ms = None })
          (legs (trade (embargo_day * day_ms) 3)))
   with
   | Error e -> check "protected day refused" (error_name e = "embargoed_leg")
   | Ok _ -> check "protected day refused" false);
  (match
     run h1_config (legs one @ [ { t with time = string_of_int (embargo_day * day_ms) } ])
   with
   | Error _ -> check "one protected leg refuses the input" true
   | Ok _ -> check "one protected leg refuses the input" false);
  (match run h1_config (legs (trade ((first_day * day_ms) - 1) 3)) with
   | Error e -> check "before the archive refused" (error_name e = "before_archive")
   | Ok _ -> check "before the archive refused" false);
  check
    "first archival day accepted"
    (Result.is_ok (run h1_config (legs (trade (first_day * day_ms) 3))));
  let r = run_ok [ t; { m with receipt_ms = None } ] in
  check
    "missing receipt never imputed: HOLD"
    (holds r && names r = [ "never_known"; "missing_leg" ]);
  let r = run_ok [ { t with time = "17x" }; m ] in
  check "malformed time: HOLD" (holds r && List.mem "malformed" (names r));
  let r = run_ok [ { t with px = "-1" }; { m with px = "-1" } ] in
  check "negative price malformed" (holds r && r.matches = []);
  let r = run_ok [ { t with sz = "0.000" }; { m with sz = "0.000" } ] in
  check "zero size malformed" (holds r && r.matches = []);
  check "era boundary: June 15 fast" (era_of_day (days_of_civil 2026 6 15) = Fast);
  check "era boundary: June 16 slow" (era_of_day (days_of_civil 2026 6 16) = Slow);
  check "civil anchor" (days_of_civil 1970 1 1 = 0 && days_of_civil 2026 11 1 = 20_758)
;;

(* ---- determinism and later records ---- *)

let () =
  let ts =
    List.concat_map
      legs
      (List.init 40 (fun n ->
         trade ~sign:(if n mod 3 = 0 then Sell else Buy) (at slow_day n) n))
  in
  let t, _ = one in
  let ts = ts @ [ { t with source = { t.source with line = 3; pos = 4 } } ] in
  let base = run_ok ts in
  let shuffled =
    List.mapi (fun i l -> i * 7919 mod 97, l) ts |> List.sort compare |> List.map snd
  in
  check "input order irrelevant" (run_ok (List.rev ts) = base && run_ok shuffled = base);
  let prefix = List.concat_map legs (List.init 10 (fun n -> trade (at slow_day n) n)) in
  let later =
    List.concat_map
      legs
      (List.init 10 (fun n -> trade (at slow_day (1000 + n)) (100 + n)))
  in
  let p = run_ok prefix in
  let pl = run_ok (prefix @ later) in
  check
    "later unrelated trades leave earlier matches unchanged"
    (List.filteri (fun i _ -> i < 10) pl.matches = p.matches)
;;

(* ---- H-1 witness criteria ---- *)

let fixture ~n ~buys ~days =
  let k = List.length days in
  List.concat
    (List.init n (fun i ->
       let day = List.nth days (i mod k) in
       legs (trade ~sign:(if i < buys then Buy else Sell) (at day (3600 + i)) i)))
;;

let three = [ fast_day; slow_day; slow_day2 ]

let verdict_is r v =
  match r.verdict, v with
  | Pass, `Pass -> true
  | Hold { unexplained = 0; shortfalls }, `Short s -> shortfalls = [ s ]
  | Hold { unexplained; shortfalls = [] }, `Unexplained u -> unexplained = u
  | _ -> false
;;

let () =
  let r = run_ok (fixture ~n:10_000 ~buys:1_000 ~days:three) in
  check "criteria exactly met (1,000 buys): PASS" (verdict_is r `Pass);
  check
    "criteria fixture: 3 dates, both eras"
    (List.length r.dates = 3 && r.fast > 0 && r.slow > 0);
  let r = run_ok (fixture ~n:10_000 ~buys:9_000 ~days:three) in
  check "criteria exactly met (1,000 sells): PASS" (verdict_is r `Pass);
  let r = run_ok (fixture ~n:9_999 ~buys:1_000 ~days:three) in
  check "9,999 matches: HOLD" (verdict_is r (`Short (Too_few_matches 9_999)));
  let r = run_ok (fixture ~n:10_000 ~buys:1_000 ~days:[ fast_day; slow_day ]) in
  check "2 dates: HOLD" (verdict_is r (`Short (Too_few_dates 2)));
  let r = run_ok (fixture ~n:10_000 ~buys:999 ~days:three) in
  check "999 buys: HOLD" (verdict_is r (`Short (Too_few_buys 999)));
  let r = run_ok (fixture ~n:10_000 ~buys:9_001 ~days:three) in
  check "999 sells: HOLD" (verdict_is r (`Short (Too_few_sells 999)));
  let r =
    run_ok (fixture ~n:10_000 ~buys:1_000 ~days:[ slow_day; slow_day2; slow_day2 + 1 ])
  in
  check "slow era only: HOLD" (verdict_is r (`Short (Missing_era Fast)));
  let r =
    run_ok (fixture ~n:10_000 ~buys:1_000 ~days:[ fast_day; fast_day + 1; fast_day + 2 ])
  in
  check "fast era only: HOLD" (verdict_is r (`Short (Missing_era Slow)));
  let extra = fst (trade (at slow_day 80_000) 20_000) in
  let r = run_ok (extra :: fixture ~n:10_000 ~buys:1_000 ~days:three) in
  check "one unexplained discrepancy: HOLD" (verdict_is r (`Unexplained 1))
;;

let () =
  if !failures > 0
  then (
    Printf.printf "%d failure(s)\n" !failures;
    exit 1)
  else print_endline "all ibit_witness checks passed"
;;

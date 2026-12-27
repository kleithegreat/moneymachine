(* The December 26 desktop review of the cut-off grid (audit/context/2026-12-26-wave27-desktop.md, "24H"). *)

open Support
module P = Forced_power

let event date issuer size =
  { P.trade_date = date
  ; issuer
  ; security = issuer
  ; sector = Some ("s" ^ date)
  ; funds = [ "f" ^ date ]
  ; lead_fund = "f" ^ date
  ; net = size *. 0.003
  ; gross = size *. 0.003
  ; sessions = 1
  ; size_low = size *. 0.15
  ; size_high = size
  }
;;

(* Thirteen separate weeks: five issuers at [high] in each of twelve, a hundred at 0.38 in the last. *)
let year y high =
  let day w = Nport_io.add_days (y ^ "-01-05") (14 * w) in
  let some w n size =
    List.init n (fun i -> event (day w) (Printf.sprintf "%s-%d-%d" y w i) size)
  in
  let events = List.concat (some 12 100 0.38 :: List.init 12 (fun w -> some w 5 high)) in
  { P.year = y
  ; complete = true
  ; tally = { events; unknown_size = 0; unknown_issuer = 0 }
  ; cuts = P.cuts P.wave24 events
  ; scheduled = 13
  ; unmeasured = 0
  ; hidden = 0
  }
;;

let judge high = P.judge P.wave24 [ year "2024" high; year "2025" high ]

let () =
  let y = year "2024" 0.48 in
  let near a b = Float.abs (a -. b) < 0.001 in
  let all = P.n_eff P.wave24 Lead_fund y.tally.events
  and sixty =
    P.n_eff
      P.wave24
      Lead_fund
      (List.filter (fun (e : P.event) -> e.size_high >= 0.48) y.tally.events)
  in
  expect "effective counts as the review has them" (near all 21.255 && near sixty 42.493);
  expect
    "required size at 0.48"
    (near (P.required P.wave24 ~capture:1. ~n_eff:sixty) 0.42005);
  expect
    "a design that passes between two printed cut-offs is not impossible"
    (match judge 0.48 with
     | Passes_this_gate _ -> true
     | _ -> false);
  expect
    "one that passes at no observed size still is"
    (judge 0.3 = Impossible_under_favourable_assumptions);
  let insufficient x =
    match P.judge P.wave24 [ y; x ] with
    | Insufficient_evidence _ -> true
    | _ -> false
  in
  let next = year "2025" 0.48 in
  expect "a missing intervening year cannot pass" (insufficient (year "2026" 0.48));
  expect
    "a missing final year cannot kill"
    (insufficient { next with scheduled = 0; tally = { next.tally with events = [] } });
  expect
    "unmeasured events block a size pass"
    (insufficient { next with scheduled = 130; unmeasured = 117 });
  expect
    "exactly ten percent missing stays within the provisional limit"
    (match P.judge P.wave24 [ y; { next with scheduled = 20; unmeasured = 2 } ] with
     | Passes_this_gate _ -> true
     | _ -> false);
  expect
    "measurement gaps also block a negative verdict"
    (insufficient { (year "2025" 0.3) with unmeasured = 2 });
  expect "hidden trades block a size pass" (insufficient { next with hidden = 2 });
  expect
    "missing counts block a size pass"
    (insufficient { next with tally = { next.tally with unknown_size = 40 } });
  (* One pass over the sizes gives the same counts as filtering at each of them. *)
  let a = P.wave24 in
  let rng = Random.State.make [| 56 |] in
  let agree = ref true in
  for _ = 1 to 60 do
    let events =
      List.init
        (1 + Random.State.int rng 80)
        (fun i ->
           let date = Nport_io.add_days "2024-01-01" (Random.State.int rng 40) in
           let e =
             event
               date
               (string_of_int (Random.State.int rng 25))
               (float (1 + Random.State.int rng 60) /. 40.)
           in
           if i mod 4 = 0 then { e with sector = None; lead_fund = "g" } else e)
    in
    let sizes =
      List.sort_uniq compare (List.map (fun (e : P.event) -> e.size_high) events)
    in
    let tried =
      List.map
        (fun x ->
           let l = List.filter (fun (e : P.event) -> e.size_high >= x) events in
           let eff = P.n_eff a Lead_fund l in
           let mean =
             List.fold_left (fun s (e : P.event) -> s +. sqrt e.size_high) 0. l
             /. float (List.length l)
           in
           ( eff
           , x >= P.required a ~capture:1. ~n_eff:eff
           , a.sigma_bp *. mean >= a.cost_bp +. (a.z *. a.sigma_bp /. sqrt eff) ))
        sizes
    in
    let most pick =
      List.fold_left
        (fun m t ->
           let eff, _, _ = t in
           if pick t then Float.max m eff else m)
        0.
        tried
    in
    let got = Option.fold ~none:0. ~some:snd in
    let s = P.scan a events in
    agree
    := !agree
       && s.sizes = List.length sizes
       && near (got s.memo_at) (most (fun (_, m, _) -> m))
       && near (got s.mean_at) (most (fun (_, _, m) -> m))
  done;
  expect "the one-pass scan equals filtering at every size, 60 random samples" !agree
;;

let () =
  (* A report dated by clocks that contradict each other is neither measured nor decided on. *)
  let root = tmp_dir () in
  let ( // ) = Filename.concat in
  let series = "S000000001" in
  let report n date =
    { Nport_world.accession = Printf.sprintf "0000000005-24-%06d" n
    ; form = "NPORT-P"
    ; filed = Nport_io.add_days date 60
    ; report_date = date
    ; series
    ; cik = "5"
    ; final = false
    ; holdings =
        List.init 12 (fun i ->
          Nport_world.stock (Printf.sprintf "FIX%05dQ" i) (string_of_int (1000 + (n * i))))
    }
  in
  Nport_world.write
    ~dir:(root // "a")
    (List.to_seq [ report 1 "2024-03-31"; report 2 "2024-06-30" ]);
  let rules = root // "rules.tsv" in
  write_file
    rules
    ("event\tseries\ttrade_date\tsessions\treference_date\tmethod\tcap\tenter_rank\tkeep_rank\tstatus\tknown_at\tsource\n"
     ^ "e1\t"
     ^ series
     ^ "\t2024-06-21\t1\t?\tequal\t?\t?\t?\tscheduled\t2024-04-01\tx\n");
  let rules = Forced_rules.load rules in
  let run label receipt =
    let rc = root // (label ^ ".tsv") in
    write_file rc ("ACCESSION_NUMBER\tACCEPTED_AT\tPUBLIC_AT\n" ^ receipt);
    let l = root // label in
    ignore (Nport_ingest.run ~receipts:rc ~ledger:l (root // "a"));
    let l = Nport_ledger.open_dir l in
    let none = Nport_refs.no_actions
    and quiet = Nport_refs.no_fund_events in
    let r =
      Forced_measure.measure
        l
        ~rules
        ~actions:none
        ~fund_events:quiet
        ~at:(Nport_io.end_of_day "2024-09-30")
    in
    let found, skipped =
      Forced_decision.candidates
        l
        ~rules
        ~actions:none
        ~fund_events:quiet
        ~lead:1
        ~from:"2024-06-01"
        ~until:"2024-06-30"
    in
    ( List.map (fun (_, _, w) -> w) r.unmeasured
    , List.length found
    , List.map (fun (s : Forced_decision.skipped) -> s.why) skipped )
  in
  expect "sound clocks: measured, and 12 candidates" (run "sound" "" = ([], 12, []));
  expect
    "a contradictory March report"
    (run "march" "0000000005-24-000001\t2024-06-03T15:00:00Z\t\n"
     = ([ "contradictory_clock" ], 0, [ "contradictory_clock" ]));
  expect
    "a contradictory June report"
    (run "june" "0000000005-24-000002\t\t2024-07-04T15:00:00Z\n"
     = ([ "contradictory_clock" ], 12, []));
  finish ()
;;

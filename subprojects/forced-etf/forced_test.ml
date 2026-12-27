(* 24H on synthetic markets: the Wave 24 fixture first, then lookahead attempts, rules, counting and exports. *)

open Support
module W = Nport_world
module I = Nport_ingest
module L = Nport_ledger
module R = Nport_refs
module FR = Forced_rules
module M = Forced_measure
module D = Forced_decision
module P = Forced_power
module S = Forced_sim
module T = Forced_stress
open Nport_io

let ( // ) = Filename.concat
let root = tmp_dir ()

let refuses name f =
  expect
    name
    (match f () with
     | _ -> false
     | exception Refused _ -> true)
;;

let clock s = known_at ~name:"test" ~line:0 s
let close a b = Float.abs (a -. b) <= 1e-6 *. Float.max 1. (Float.abs b)

let file =
  let n = ref 0 in
  fun header rows ->
    incr n;
    let p = root // Printf.sprintf "f%d.tsv" !n in
    Out_channel.with_open_bin p (fun oc ->
      List.iter (fun l -> output_string oc (String.concat "\t" l ^ "\n")) (header :: rows));
    p
;;

let rules_header =
  [ "event"
  ; "series"
  ; "trade_date"
  ; "sessions"
  ; "reference_date"
  ; "method"
  ; "cap"
  ; "enter_rank"
  ; "keep_rank"
  ; "status"
  ; "known_at"
  ; "source"
  ]
;;

let rules rows = FR.load (file rules_header rows)

let notice
      ?(event = "e1")
      ?(cap = "0.10")
      ?(status = "scheduled")
      ?(known = "2024-04-01")
      series
      trade
  =
  [ event; series; trade; "1"; "?"; "cap"; cap; "?"; "?"; status; known; "notice" ]
;;

let () =
  let funds =
    R.load_funds
      (file
         [ "series"; "family"; "kind"; "known_at"; "source" ]
         (List.map
            (fun (s, d) -> [ s; "Sponsor"; "thematic"; d; "sample" ])
            [ "A", "2023-12-31"; "B", "2023-12-31"; "C", "2024-01-01" ]))
  in
  let fund_events =
    R.load_fund_events
      (file
         [ "series"; "kind"; "successor"; "effective"; "known_at"; "source" ]
         [ [ "B"; "closure"; ""; "2024-05-30"; "2024-05-01"; "sample" ] ])
  in
  let row
        ?(series = "A")
        ?(date = "2024-06-17")
        ?(sessions = "1")
        ?(status = "scheduled")
        ?(reference = "2024-06-10")
        ?(weights = "?")
        known
    =
    [ "e"
    ; series
    ; date
    ; sessions
    ; reference
    ; "cap"
    ; "0.1"
    ; "?"
    ; "?"
    ; status
    ; known
    ; "notice"
    ; weights
    ]
  in
  let report ?(from = "2024-01-01") ?(until = "2024-12-31") rows =
    let rules = FR.load (file (rules_header @ [ "weights_source" ]) rows) in
    Forced_calendar.report
      ~funds
      ~fund_events
      ~rules
      ~from
      ~until
      ~at:(clock "2025-01-02")
      ~lead:1
  in
  let open Yojson.Safe.Util in
  let n r k = member k r |> to_int in
  let total r k = n (member k r) "fund_events" in
  let first = row "2024-05-01" in
  let on_time = "2024-06-14T04:00:00Z"
  and late = "2024-06-14T04:00:01Z" in
  let r = report [ first; row ~series:"C" "2024-05-01" ] in
  expect
    "fixed cohort includes a closure but no later addition"
    (n r "roster" = 2
     && n r "closures_or_mergers" = 1
     && n (member "advance_schedule" r) "funds_not_represented" = 1
     && total r "final_schedule" = 1);
  expect
    "a cap and reference date supply no target weights"
    (total r "weights_at_entry" = 0);
  let missing = report ~until:"2025-01-01" [ first ] |> member "years" |> index 1 in
  expect
    "a missing calendar year retains every fund"
    (n missing "year" = 2025
     && n (member "advance_schedule" missing) "funds_not_represented" = 2);
  expect
    "a decision before roster selection is excluded"
    (total (report ~from:"2024-06-17" [ first ]) "advance_schedule" = 0);
  let r = report [ first; row ~series:"B" "2024-05-01" ] in
  expect
    "known closure excludes a stale notice at entry"
    (total r "advance_schedule" = 1
     && n (member "final_schedule" r) "max_events_on_one_date" = 2);
  let release = row ~weights:"weights" in
  let ready r = total r "one_session_with_dated_weights" in
  expect
    "a Monday trade uses Friday midnight Eastern inclusive"
    (ready (report [ first; release on_time ]) = 1);
  let r = report [ first; release late ] in
  expect
    "one second later cannot supply Friday weights"
    (ready r = 0
     && total r "weights_at_review" = 1
     && total r "reissued_after_decision" = 1);
  expect
    "late notice, timely for measurement only"
    (total (report [ row late ]) "final_only" = 1);
  expect
    "an early cancellation removes the decision"
    (total (report [ first; row ~status:"cancelled" on_time ]) "advance_schedule" = 0);
  expect
    "a late cancellation cannot erase the decision"
    (total (report [ first; row ~status:"cancelled" late ]) "advance_only" = 1);
  let moved = report [ first; row ~date:"2024-06-21" late ] in
  expect
    "rescheduling after entry keeps both decision dates"
    (total moved "advance_only" = 1 && n (member "advance_schedule" moved) "dates" = 2);
  expect
    "unknown sessions cannot establish a single session"
    (ready (report [ row ~sessions:"?" ~weights:"weights" on_time ]) = 0);
  expect
    "a future reference cannot support a decision"
    (ready (report [ row ~reference:"2024-06-14" ~weights:"weights" on_time ]) = 0);
  expect
    "a retraction removes weights"
    (ready (report [ release "2024-06-12"; row on_time ]) = 0);
  expect
    "a later retraction preserves entry weights"
    (ready (report [ release on_time; row late ]) = 1);
  refuses "calendar: future review period" (fun () ->
    report ~until:"2025-06-30" [ first ]);
  refuses "calendar: protected end" (fun () -> report ~until:"2026-11-01" [ first ])
;;

let next = ref 0

let report ?(form = "NPORT-P") ?(final = false) ?filed series date holdings =
  incr next;
  { W.accession = Printf.sprintf "0000000005-24-%06d" !next
  ; form
  ; filed = Option.value ~default:(add_days date 60) filed
  ; report_date = date
  ; series
  ; cik = "5"
  ; final
  ; holdings = List.map (fun (s, n) -> W.stock s (Printf.sprintf "%.6f" n)) holdings
  }
;;

let ledger =
  let n = ref 0 in
  fun reports ->
    incr n;
    let d = root // Printf.sprintf "a%d" !n
    and l = root // Printf.sprintf "l%d" !n in
    W.write ~dir:d (List.to_seq reports);
    ignore (I.run ~ledger:l d);
    L.open_dir l
;;

let sec i = Printf.sprintf "FIX%05dQ" i
let q1 = "2024-03-31"
let q2 = "2024-06-30"
let trade = "2024-06-21"
let after = clock "2024-09-30"

let measure
      ?(actions = R.no_actions)
      ?(fund_events = R.no_fund_events)
      ?flows
      ?(at = after)
      l
      r
  =
  M.measure ?flows l ~rules:r ~actions ~fund_events ~at
;;

let out (r : M.report) k = Option.value ~default:0 (List.assoc_opt k r.out)

(* --- The Wave 24 fixture: a cap trade, a flow-only quarter, a split and a closed fund -------------------- *)

(* Twelve names worth one unit each a share. Name 0 has drifted to 22% of the fund and is cut to 10%. *)
let capped = "S000000101"
let flowing = "S000000102"
let splitting = "S000000103"
let closing = "S000000104"

let before =
  (0, 220.) :: List.init 11 (fun i -> i + 1, 780. /. 11.)
  |> List.map (fun (i, n) -> sec i, n *. 1000.)
;;

let cut flow =
  List.mapi
    (fun i (s, n) -> s, flow *. if i = 0 then 100_000. else n *. 900. /. 780.)
    before
;;

let even = List.init 12 (fun i -> sec i, 5000. +. float i)
let other = List.init 12 (fun i -> sec (i + 20), 7000. +. float i)
let scale f = List.map (fun (s, n) -> s, n *. f)

let fixture =
  [ report capped q1 before
  ; report capped q2 (cut 1.3)
  ; report flowing q1 even
  ; report flowing q2 (scale 0.7 even)
  ; report splitting q1 other
  ; report
      splitting
      q2
      (List.map (fun (s, n) -> s, if s = sec 24 then 3. *. n else n) other)
  ; report closing q1 even
  ; report closing q2 [ sec 1, 10. ] ~final:true
  ]
;;

let fixture_rules =
  rules (List.map (fun s -> notice s trade) [ capped; flowing; splitting; closing ])
;;

let () =
  let l = ledger fixture in
  let r = measure l fixture_rules in
  let of_ s = List.filter (fun (d : M.difference) -> d.series = s) r.differences in
  expect
    "fixture: four events are scheduled, three measured"
    (r.scheduled = 4 && r.measured = 3);
  (match of_ capped with
   | first :: rest ->
     expect
       "the planted cut is found at its size, with money coming in"
       (first.security = sec 0
        && close first.share_of_position (-6. /. 11.)
        && close (float first.traded /. 1e6) (-1.3 *. 120_000.)
        && close first.flow 1.3
        && first.flow_from = Cap_identity);
     expect
       "and the eleven purchases it paid for"
       (List.length rest = 11
        && List.for_all
             (fun (d : M.difference) -> close d.share_of_position (2. /. 13.))
             rest)
   | [] -> expect "the planted cut is found" false);
  expect "a quarter of redemptions alone shows no trade" (of_ flowing = []);
  expect
    "an unlisted split is left out and counted"
    (of_ splitting = [] && out r "holding_split_suspected" = 1);
  expect
    "a closed fund is counted, not dropped"
    (of_ closing = [] && List.mem (closing, "e1", "fund_closed") r.unmeasured);
  let actions =
    R.load_actions
      (file
         [ "security"
         ; "kind"
         ; "new_security"
         ; "ratio"
         ; "effective"
         ; "known_at"
         ; "source"
         ]
         [ [ sec 24; "split"; ""; "3:1"; "2024-05-10"; "2024-05-01"; "x" ] ])
  in
  let r = measure ~actions l fixture_rules in
  expect
    "a listed split needs no suspicion"
    (out r "holding_split_suspected" = 0
     && not (List.exists (fun (d : M.difference) -> d.series = splitting) r.differences));
  (* The same trades with the method left out of the notice: what the memo's plain median reads. *)
  let blind =
    rules
      [ [ "e1"
        ; capped
        ; trade
        ; "?"
        ; "?"
        ; "unstated"
        ; "?"
        ; "?"
        ; "?"
        ; "scheduled"
        ; "2024-04-01"
        ; "x"
        ]
      ]
  in
  let r = measure l blind in
  expect
    "the plain median loses every purchase and overstates the sale"
    (match r.differences with
     | [ d ] ->
       d.security = sec 0
       && d.flow_from = Median
       && close d.share_of_position ((10. /. 22. *. 78. /. 90.) -. 1.)
     | _ -> false);
  expect "and says so" (r.spread_hidden = [ capped, "e1" ]);
  let flows =
    M.load_flows
      (file
         [ "series"; "from"; "until"; "ratio"; "known_at"; "source" ]
         [ [ capped; q1; q2; "1.3"; "2024-07-01"; "x" ] ])
  in
  let r = measure ~flows l blind in
  expect
    "a share count repairs it"
    (List.length r.differences = 12
     && List.for_all (fun (d : M.difference) -> d.flow_from = Share_count) r.differences)
;;

(* --- Lookahead attempts ---------------------------------------------------------------------------------- *)

let () =
  let l = ledger fixture in
  let decided = D.decision_clock ~lead:1 trade in
  expect "entry the session before" (D.entry_date ~lead:1 trade = "2024-06-20");
  expect "over a weekend" (D.entry_date ~lead:1 "2024-06-24" = "2024-06-21");
  expect "decided before that session opens" (decided = clock "2024-06-19");
  refuses "a decision on the trade date" (fun () -> D.entry_date ~lead:0 trade);
  (* 1. The deliberate attempt: use the measured trade to pick names before it. *)
  let r = measure l fixture_rules in
  expect
    "every after-the-fact difference is refused before its publication"
    (r.differences <> []
     && List.for_all
          (fun (d : M.difference) ->
             d.both_public > decided
             &&
             match D.admit ~at:decided d with
             | Error e -> e.known_from = after && e.decided_at = decided
             | Ok _ -> false)
          r.differences);
  expect
    "even one second early"
    (List.for_all (fun d -> Result.is_error (D.admit ~at:(after - 1) d)) r.differences);
  expect
    "and admitted from its clock"
    (List.for_all (fun d -> Result.is_ok (D.admit ~at:after d)) r.differences);
  expect
    "measuring at the decision itself finds nothing"
    ((measure ~at:decided l fixture_rules).differences = []);
  (* 2. Admitted for a later clock, then slipped into an earlier decision. *)
  let candidates ?history ?(rules = fixture_rules) l =
    D.candidates
      ?history
      l
      ~rules
      ~actions:R.no_actions
      ~fund_events:R.no_fund_events
      ~lead:1
      ~from:"2024-06-01"
      ~until:"2024-06-30"
  in
  let honest = candidates l in
  let smuggled =
    List.concat_map
      (fun d ->
         match D.admit ~at:after d with
         | Ok e -> [ e; e ]
         | Error _ -> [])
      r.differences
  in
  expect "smuggled evidence changes no candidate" (candidates ~history:smuggled l = honest);
  expect
    "candidates come from the March report"
    (fst honest <> []
     && List.for_all
          (fun (c : D.candidate) ->
             c.report_date = q1 && c.known_at <= c.decided_at && c.decided_at = decided)
          (fst honest));
  (* 3. Change everything published after the decision. *)
  let vandalised =
    ledger
      (List.map
         (fun (r : W.report) ->
            if r.report_date = q2
            then { r with holdings = [ W.stock (sec 99) "7" ] }
            else r)
         fixture
       @ [ report ~form:"NPORT-P/A" ~filed:"2024-06-20" capped q1 [ sec 98, 1. ] ])
  in
  expect
    "later reports and a later amendment change no candidate"
    (candidates vandalised = honest);
  (* 4. A rule rewritten after the decision, and one announced after its trade. *)
  let base = List.map (fun s -> notice s trade) [ capped; flowing; splitting; closing ] in
  let rewritten =
    rules
      (base
       @ [ notice ~cap:"0.04" ~known:"2024-06-20" capped trade
         ; notice ~status:"cancelled" ~known:"2024-06-20" flowing trade
         ])
  in
  expect
    "a rule changed after the decision is not used"
    (candidates ~rules:rewritten l = honest);
  let early =
    rules (base @ [ notice ~status:"cancelled" ~known:"2024-06-10" flowing trade ])
  in
  expect
    "a cancellation known in time is"
    (not
       (List.exists
          (fun (c : D.candidate) -> c.series = flowing)
          (fst (candidates ~rules:early l))));
  let late = rules [ notice ~known:"2024-06-21" capped trade ] in
  expect
    "a notice from the trade date gives no candidate"
    (candidates ~rules:late l = ([], []));
  let r = measure l late in
  expect
    "and is not measured as a scheduled trade"
    (r.differences = [] && r.unmeasured = [ capped, "e1", "announced_after_the_trade" ]);
  (match FR.changes rewritten ~at:after with
   | [ a; b ] ->
     expect
       "announced changes are their own thing"
       (a.before.method_ = Cap 0.10 && a.after.method_ = Cap 0.04 && b.after.cancelled)
   | _ -> expect "announced changes are their own thing" false);
  expect "none before they were announced" (FR.changes rewritten ~at:decided = []);
  (* 5. The types: a difference is not evidence, a notice or a candidate, and none can be forged. *)
  let compiles name body =
    let p = root // (name ^ ".ml") in
    write_file p body;
    Sys.command
      (Printf.sprintf
         "ocamlc -I .forced_etf.objs/byte -I \
          ../../services/filings/nport/.nport.objs/byte -c %s > %s 2>&1"
         (Filename.quote p)
         (Filename.quote (root // (name ^ ".log"))))
    = 0
  in
  expect
    "control: the honest call compiles"
    (compiles
       "honest"
       "let f at d = match Forced_decision.admit ~at d with Ok e -> [ (e : \
        Forced_decision.evidence) ] | Error _ -> []");
  List.iter
    (fun (name, body) -> expect ("does not compile: " ^ name) (not (compiles name body)))
    [ ( "difference_as_evidence"
      , "let f (d : Forced_measure.difference) = [ (d : Forced_decision.evidence) ]" )
    ; ( "difference_as_notice"
      , "let f (d : Forced_measure.difference) : Forced_rules.notice = d" )
    ; ( "back_dated_difference"
      , "let f (d : Forced_measure.difference) = { d with as_of = 0 }" )
    ; ( "back_dated_filing"
      , "let f (s : Nport_ledger.snapshot) = { s.filing with known_at = 0 }" )
    ; "back_dated_notice", "let f (n : Forced_rules.notice) = { n with known_at = 0 }"
    ; ( "forged_candidate"
      , "let f (c : Forced_decision.candidate) = { c with share_low = 0.5 }" )
    ]
;;

(* --- History admitted in time ---------------------------------------------------------------------------- *)

let () =
  let l, _ = T.build ~dir:(root // "hist") { S.base with funds = 6; universe = 200 } in
  let from = "2025-06-01"
  and until = "2025-06-30" in
  let run history =
    fst
      (D.candidates
         ~history
         l.ledger
         ~rules:l.rules
         ~actions:R.no_actions
         ~fund_events:R.no_fund_events
         ~lead:1
         ~from
         ~until)
  in
  let past = clock "2025-05-01" in
  let evidence =
    List.filter_map
      (fun d -> Result.to_option (D.admit ~at:past d))
      (M.measure
         l.ledger
         ~rules:l.rules
         ~actions:R.no_actions
         ~fund_events:R.no_fund_events
         ~at:past)
        .differences
  in
  let plain = run []
  and informed = run evidence in
  expect
    "past trades, public in time, set the assumed share"
    (List.length plain = List.length informed
     && List.for_all (fun (c : D.candidate) -> not c.from_history) plain
     && List.for_all
          (fun (c : D.candidate) ->
             c.from_history && c.share_low > 0. && c.share_high < 1.)
          informed);
  expect
    "every report was public and none is of the trade's own quarter"
    (List.for_all
       (fun (c : D.candidate) ->
          c.known_at <= c.decided_at && c.report_date < "2025-06-01")
       plain)
;;

(* --- What a pair of reports cannot carry ------------------------------------------------------------------ *)

let () =
  let a = "S000000201" in
  let one = rules [ notice a trade ] in
  let reason l r =
    match (measure l r).unmeasured with
    | [ (_, _, w) ] -> w
    | _ -> "?"
  in
  expect
    "two rebalances between two reports"
    ((measure
        (ledger [ report a q1 even; report a q2 even ])
        (rules [ notice a trade; notice ~event:"e2" a "2024-05-17" ]))
       .unmeasured
     = [ a, "e1", "several_rebalances"; a, "e2", "several_rebalances" ]);
  expect
    "a missing quarter"
    (reason (ledger [ report a "2023-12-31" even; report a q2 even ]) one
     = "a_quarter_is_missing");
  expect
    "no later report"
    (reason (ledger [ report a q1 even ]) one = "no_pair_of_reports");
  expect
    "too few names for a median"
    (reason
       (ledger
          [ report a q1 (List.filteri (fun i _ -> i < 9) even)
          ; report a q2 (List.filteri (fun i _ -> i < 9) even)
          ])
       one
     = "too_few_names");
  expect
    "two unlike originals"
    (reason
       (ledger
          [ report a q1 even
          ; report a q2 even
          ; report ~filed:(add_days q2 61) a q2 (scale 2. even)
          ])
       one
     = "conflicting_versions");
  let unread =
    let r = report a q2 even in
    { r with holdings = { (W.stock (sec 50) "x") with balance = "ten" } :: r.holdings }
  in
  expect
    "an unreadable row"
    (reason (ledger [ report a q1 even; unread ]) one = "unread_rows");
  let events rows =
    R.load_fund_events
      (file [ "series"; "kind"; "successor"; "effective"; "known_at"; "source" ] rows)
  in
  let absorbed =
    events [ [ "S000000202"; "merger"; a; "2024-05-31"; "2024-05-01"; "x" ] ]
  in
  let l = ledger [ report a q1 even; report a q2 (scale 2. even) ] in
  expect
    "a fund that absorbed another"
    ((measure ~fund_events:absorbed l one).unmeasured
     = [ a, "e1", "absorbed_another_fund" ]);
  (* A fund that moved to a new series is followed across it, once the change is public. *)
  let fresh = "S000000301" in
  let l = ledger [ report capped q1 before; report fresh q2 (cut 1.) ] in
  let renamed known =
    events [ [ capped; "successor"; fresh; "2024-05-31"; known; "x" ] ]
  in
  let r = measure ~fund_events:(renamed "2024-05-01") l (rules [ notice capped trade ]) in
  expect
    "a fund under a new series is one fund"
    (List.length r.differences = 12 && r.measured = 1);
  let r = measure ~fund_events:(renamed "2024-10-15") l (rules [ notice capped trade ]) in
  expect "but not before that was public" (r.differences = [] && r.measured = 0);
  (* Splits across funds: two holders, one ratio. A real halving in one of three funds is kept. *)
  let b = "S000000203"
  and c = "S000000204" in
  let halve = List.map (fun (s, n) -> s, if s = sec 4 then n /. 2. else n) even in
  let rs = rules [ notice a trade; notice b trade; notice c trade ] in
  let l x y z =
    ledger
      [ report a q1 even
      ; report b q1 even
      ; report c q1 even
      ; report a q2 x
      ; report b q2 y
      ; report c q2 z
      ]
  in
  let count r = List.length r.M.differences, out r "holding_split_suspected" in
  expect
    "one ratio in every fund is a split"
    (count (measure (l halve halve halve) rs) = (0, 3));
  expect
    "a halving in one fund of three is a trade"
    (count (measure (l halve even even) rs) = (12, 0)
     || count (measure (l halve even even) rs) = (1, 0));
  let r = measure (ledger [ report a q1 even; report a q2 halve ]) one in
  expect "with one holder it stays in doubt and is counted" (count r = (0, 1));
  (* Entries and exits *)
  let swap = List.map (fun (s, n) -> if s = sec 3 then sec 60, 900. else s, n) even in
  let r = measure (ledger [ report a q1 even; report a q2 (scale 1.1 swap) ]) one in
  expect
    "an exit and an entry"
    (match r.differences with
     | [ x; y ] ->
       x.move = Left
       && y.move = Entered
       && x.traded < 0
       && y.traded > 0
       && x.security = sec 3
     | _ -> false);
  let renamed = List.map (fun (s, n) -> (if s = sec 3 then sec 60 else s), n) even in
  let r = measure (ledger [ report a q1 even; report a q2 (scale 1.1 renamed) ]) one in
  expect
    "the same balance under a new name is not a trade"
    (r.differences = [] && out r "holding_identifier_change_suspected" = 1)
;;

(* --- Rules files ----------------------------------------------------------------------------------------- *)

let () =
  let ok = notice "S1" trade in
  let set i v = List.mapi (fun j x -> if i = j then v else x) ok in
  List.iter
    (fun (name, row) -> refuses ("rules: " ^ name) (fun () -> rules [ row ]))
    [ "a protected trade date", set 2 "2026-11-20"
    ; "a reference after the trade", set 4 "2024-06-22"
    ; "a cap of 100%", set 6 "1"
    ; "a cap rule without a cap", set 6 "?"
    ; "an unknown method", set 5 "discretion"
    ; "a protected announcement", set 10 "2026-12-01"
    ; "no source", set 11 "?"
    ; "zero sessions", set 3 "0"
    ];
  refuses "two versions known at one time" (fun () -> rules [ ok; set 6 "0.05" ])
;;

(* --- Rule arithmetic ------------------------------------------------------------------------------------- *)

let () =
  let rng = Random.State.make [| 27 |] in
  let sum = Array.fold_left ( +. ) 0. in
  let good = ref true
  and exact = ref true in
  for _ = 1 to 500 do
    let n = 12 + Random.State.int rng 60 in
    let cap = (1.05 +. Random.State.float rng 2.) /. float n in
    let w = Array.init n (fun _ -> exp (Random.State.float rng 4.)) in
    let total = sum w in
    let t = S.cap_weights ~cap w in
    good
    := !good
       && close (sum t) 1.
       && Array.for_all (fun x -> x <= cap +. 1e-9) t
       && Array.for_all
            Fun.id
            (Array.mapi (fun i x -> x >= Float.min cap (w.(i) /. total) -. 1e-9) t);
    (* The identity: from ratios alone, the factor by which every uncut name grew. *)
    let ratio = Array.mapi (fun i x -> x /. (w.(i) /. total)) t in
    let grew = Array.fold_left Float.max 0. ratio in
    let below =
      List.filter
        (fun r -> r < 1. -. 1e-9)
        (Array.to_list (Array.map (fun r -> r /. grew) ratio))
    in
    (* Names lifted onto the cap by the spreading are cut relative to the rest too, and the identity covers them. *)
    match M.cap_factor ~cap below with
    | Some x -> exact := !exact && close x grew
    | None ->
      exact
      := !exact && (grew > 2. -. 1e-6 || cap *. float (List.length below) >= 1. -. 1e-6)
  done;
  expect "capped weights sum to one, stay under the cap and cut only what is over" !good;
  expect "the cap identity is exact on 500 random funds" !exact;
  refuses "a cap too small for the fund" (fun () ->
    S.cap_weights ~cap:0.05 (Array.make 10 1.));
  let size = [| 9.; 8.; 7.; 6.; 5.; 4. |] in
  let held = [| true; false; false; true; false; true |] in
  expect
    "a buffer keeps a member and admits no newcomer"
    (S.members ~enter:2 ~keep:4 ~size held = [| true; true; false; true; false; false |]);
  expect
    "no buffer"
    (S.members ~enter:2 ~keep:2 ~size held = [| true; true; false; false; false; false |])
;;

(* --- Counting -------------------------------------------------------------------------------------------- *)

let event ?(issuer = "i") ?(date = trade) ?(fund = "f") ?(funds = []) ?sector size =
  { P.trade_date = date
  ; issuer
  ; security = issuer
  ; sector
  ; funds = (if funds = [] then [ fund ] else funds)
  ; lead_fund = fund
  ; net = size *. 0.003
  ; gross = size *. 0.003
  ; sessions = 1
  ; size_low = size *. 0.15
  ; size_high = size
  }
;;

let () =
  let a = P.wave24 in
  (* The table in wiki/research/wave24/index.md, in whole percent *)
  List.iter
    (fun (capture, n, want) ->
       let got = 100. *. P.required a ~capture ~n_eff:n in
       expect
         (Printf.sprintf "Wave 24 table: capture %g, N_eff %g" capture n)
         (Float.abs (got -. want) <= 0.6))
    [ 1., 50., 37.
    ; 1., 100., 22.
    ; 1., 200., 13.
    ; 1., 400., 9.
    ; 0.5, 50., 148.
    ; 0.5, 100., 87.
    ; 0.5, 200., 54.
    ; 0.5, 400., 35.
    ];
  expect
    "no events, no power"
    (P.n_eff a Lead_fund [] = 0. && P.required a ~capture:1. ~n_eff:0. = infinity);
  expect "one event" (P.n_eff a Connected [ event 1. ] = 1.);
  let same n = List.init n (fun i -> event ~issuer:(string_of_int i) 1.) in
  expect
    "one fund-date: day, week and batch"
    (close
       (P.n_eff a Lead_fund (same 11))
       (11. /. (1. +. (10. *. (0.01 +. 0.003 +. 0.05)))));
  let issuer_only =
    List.init 50 (fun i ->
      event ~date:(add_days "2020-01-06" (7 * i)) ~fund:(string_of_int i) 1.)
  in
  expect "one issuer stays below 1/0.18" (P.n_eff a Lead_fund issuer_only < 1. /. 0.18);
  (* Funds chained through shared names are one shock *)
  let chain =
    [ event ~issuer:"a" ~fund:"f1" ~funds:[ "f1"; "f2" ] 1.
    ; event ~issuer:"b" ~fund:"f2" ~funds:[ "f2"; "f3" ] 1.
    ; event ~issuer:"c" ~fund:"f4" 1.
    ; event ~issuer:"d" ~fund:"f3" ~date:"2024-06-14" 1.
    ]
  in
  (match List.map snd (P.shocks chain) with
   | [ x; y; z; w ] ->
     expect "shared names join funds, dates do not" (x = y && z <> x && w <> x && w <> z)
   | _ -> expect "shocks" false);
  expect
    "the connected count is never the larger"
    (P.n_eff a Connected chain <= P.n_eff a Lead_fund chain);
  (* Two funds trading one name against each other cancel; one issuer with two classes is one event *)
  let l =
    ledger
      [ report capped q1 before
      ; report capped q2 (cut 1.)
      ; report flowing q1 before
      ; report flowing q2 (cut 1.)
      ]
  in
  let r = measure l fixture_rules in
  let securities rows =
    R.load_securities (file [ "security"; "issuer"; "sector"; "known_at"; "source" ] rows)
  and shares rows =
    R.load_shares_out (file [ "security"; "as_of"; "shares"; "known_at"; "source" ] rows)
  in
  let sec_rows =
    [ [ sec 0; "Co"; "tech"; "2020-01-01"; "x" ]
    ; [ sec 1; "Co"; "tech"; "2020-01-01"; "x" ]
    ]
  in
  let count at rows =
    P.events
      a
      ~securities:(securities sec_rows)
      ~shares_out:(shares rows)
      ~actions:R.no_actions
      ~at
      r.differences
  in
  let t =
    count
      after
      [ [ sec 0; "2024-01-31"; "30000000"; "2024-02-15"; "x" ]
      ; [ sec 1; "2024-01-31"; "30000000"; "2024-02-15"; "x" ]
      ]
  in
  (match t.events with
   | [ e ] ->
     expect
       "two funds add up, two classes are one issuer"
       (e.issuer = "Co"
        && e.security = sec 0
        && close e.net 0.008
        && e.funds = [ capped; flowing ]
        && close e.size_high (0.008 /. 0.003)
        && close e.size_low (0.008 /. 0.02))
   | _ -> expect "two funds add up, two classes are one issuer" false);
  expect
    "a name without a share count is unknown, not small"
    (t.unknown_size = 10 && t.unknown_issuer = 10);
  let t = count after [ [ sec 0; "2023-05-01"; "30000000"; "2023-05-15"; "x" ] ] in
  expect "nor one more than 400 days old" (t.events = [] && t.unknown_size = 11);
  let t = count after [ [ sec 0; "2024-01-31"; "30000000"; "2024-12-15"; "x" ] ] in
  expect "a count published later is not used" (t.events = [] && t.unknown_size = 11);
  (* A 2-for-1 split after the share count: trades are in new shares, so the count must be too. *)
  let split =
    R.load_actions
      (file
         [ "security"
         ; "kind"
         ; "new_security"
         ; "ratio"
         ; "effective"
         ; "known_at"
         ; "source"
         ]
         [ [ sec 0; "split"; ""; "2:1"; "2024-05-10"; "2024-05-01"; "x" ] ])
  in
  let double = List.map (fun (s, n) -> s, if s = sec 0 then 2. *. n else n) in
  let r =
    measure
      ~actions:split
      (ledger [ report capped q1 before; report capped q2 (double (cut 1.)) ])
      fixture_rules
  in
  let t =
    P.events
      a
      ~securities:(securities sec_rows)
      ~shares_out:(shares [ [ sec 0; "2024-01-31"; "15000000"; "2024-02-15"; "x" ] ])
      ~actions:split
      ~at:after
      r.differences
  in
  expect
    "a share count from before a split is carried through it"
    (match t.events with
     | [ e ] -> close e.net 0.008
     | _ -> false)
;;

(* --- Whole synthetic markets ------------------------------------------------------------------------------ *)

let judge
      ?(shares_out = fun (l : T.loaded) -> l.shares_out)
      ?(at = T.clock)
      (l : T.loaded)
  =
  let r =
    M.measure
      l.ledger
      ~flows:l.flows
      ~rules:l.rules
      ~actions:R.no_actions
      ~fund_events:R.no_fund_events
      ~at
  in
  let years =
    P.by_year
      P.wave24
      ~securities:l.securities
      ~shares_out:(shares_out l)
      ~actions:R.no_actions
      ~rules:l.rules
      ~at
      r
  in
  r, years, P.judge P.wave24 years
;;

let small = { S.base with funds = 16; universe = 320 }

let () =
  let l, truth = T.build ~dir:(root // "cap") small in
  let r, years, outcome = judge l in
  let a = T.accuracy truth r in
  let all (s : T.side) =
    float s.found >= 0.97 *. float s.true_trades && Float.abs (s.size_ratio -. 1.) < 0.01
  in
  expect
    "cap market: both sides found at their size"
    (all a.sales && all a.purchases && a.spurious = 0);
  expect
    "years up to 2025 are complete"
    (List.map (fun (y : P.year) -> y.year, y.complete) years
     = [ "2023", true; "2024", true; "2025", true ]);
  expect
    "owning 2% of each issuer passes this gate, with its caveats"
    (match outcome with
     | Passes_this_gate l -> List.length l >= 3
     | _ -> false);
  let _, years, _ = judge ~at:(clock "2026-04-29") l in
  expect
    "a year is not complete before its last interval can be public"
    (not (List.nth years 2).complete);
  let empty = { l with rules = rules [] } in
  let _, missing, verdict = judge empty in
  expect
    "clock requires 2024 and 2025 even with no notices"
    (List.map (fun (y : P.year) -> y.year) missing = [ "2024"; "2025" ]
     &&
     match verdict with
     | Insufficient_evidence _ -> true
     | _ -> false);
  expect
    "no share counts: insufficient, never impossible"
    (match
       judge l ~shares_out:(fun _ ->
         R.load_shares_out
           (file [ "security"; "as_of"; "shares"; "known_at"; "source" ] []))
     with
     | _, _, Insufficient_evidence _ -> true
     | _ -> false);
  let l', truth' = T.build ~dir:(root // "blind") { small with stated = false } in
  let r', _, _ = judge l' in
  let a' = T.accuracy truth' r' in
  expect
    "the plain median finds no purchase and overstates sales"
    (a'.purchases.found = 0
     && a'.sales.size_ratio > 1.1
     && List.length r'.spread_hidden = r'.measured);
  let l0, _ = T.build ~dir:(root // "tiny") { small with ownership = 0.0002 } in
  let _, _, o = judge l0 in
  expect
    "owning 0.02% of each issuer is impossible"
    (o = Impossible_under_favourable_assumptions);
  let l0, _ =
    T.build ~dir:(root // "tinyblind") { small with ownership = 0.0002; stated = false }
  in
  expect
    "the same without the cap is insufficient: purchases may be hidden"
    (match judge l0 with
     | _, _, Insufficient_evidence _ -> true
     | _ -> false);
  let lt, _ = T.build ~dir:(root // "trip") { small with round_trip = true } in
  let r, _, _ = judge lt in
  expect
    "a trade undone before the report leaves no trace"
    (r.differences = [] && r.measured > 0);
  let l5, _ = T.build ~dir:(root // "five") { small with sessions = 5 } in
  let r5, y5, _ = judge l5
  and r1, y1, _ = judge l in
  expect
    "spreading over five sessions changes no measured trade"
    (List.map (fun (d : M.difference) -> d.security, d.traded) r5.differences
     = List.map (fun (d : M.difference) -> d.security, d.traded) r1.differences);
  let low (y : P.year) =
    List.fold_left (fun s (e : P.event) -> s +. e.size_low) 0. y.tally.events
  in
  expect "only the notice says so" (close (5. *. low (List.hd y5)) (low (List.hd y1)));
  (* Exports *)
  let c =
    { Forced_export.funds = l.funds
    ; securities = l.securities
    ; shares_out = l.shares_out
    ; actions = R.no_actions
    ; synthetic = true
    ; lead = 1
    }
  in
  let cands, _ =
    D.candidates
      l.ledger
      ~rules:l.rules
      ~actions:R.no_actions
      ~fund_events:R.no_fund_events
      ~lead:1
      ~from:"2024-01-01"
      ~until:"2024-12-31"
  in
  let fields = List.map (String.split_on_char '\t') in
  let ahead = fields (Forced_export.prospects c P.wave24 cands)
  and behind = fields (Forced_export.measured c P.wave24 ~at:T.clock r1) in
  let width = List.length (String.split_on_char '\t' Forced_export.header) in
  let whole l =
    l <> []
    && List.for_all (fun f -> List.length f = width && not (List.mem "" f)) l
    && List.length (List.sort_uniq compare (List.map List.hd l)) = List.length l
  in
  expect "exports: whole rows and unique names" (whole ahead && whole behind);
  let before_entry f = String.sub (List.nth f 6) 0 10 <= List.nth f 7 in
  expect "every prospect was public before its entry" (List.for_all before_entry ahead);
  expect "no measured event was" (not (List.exists before_entry behind))
;;

let () =
  (* The command line *)
  let sh fmt =
    Printf.ksprintf (fun c -> Sys.command (c ^ " > " ^ (root // "out") ^ " 2>&1")) fmt
  in
  let d = root // "cap" in
  let files =
    Printf.sprintf
      "--ledger %s --rules %s --securities %s --shares-out %s --funds %s --synthetic"
      (d // "ledger")
      (d // "rules.tsv")
      (d // "securities.tsv")
      (d // "shares_out.tsv")
      (d // "funds.tsv")
  in
  expect
    "gate"
    (sh "./mmforced.exe gate %s --at 2026-06-30 --out %s" files (root // "gate") = 0);
  expect
    "gate keeps an existing directory"
    (sh "./mmforced.exe gate %s --at 2026-06-30 --out %s" files (root // "gate") = 2);
  expect
    "gate refuses the protected window"
    (sh "./mmforced.exe gate %s --at 2026-11-20 --out %s" files (root // "g2") = 2);
  expect
    "prospects"
    (sh
       "./mmforced.exe prospects %s --from 2024-01-01 --until 2024-12-31 --out %s"
       files
       (root // "p.tsv")
     = 0);
  expect
    "calendar"
    (sh
       "./mmforced.exe calendar --funds %s --rules %s --from 2024-01-01 --until \
        2025-12-31 --at 2026-06-30 --synthetic"
       (d // "funds.tsv")
       (d // "rules.tsv")
     = 0);
  expect "bad arguments" (sh "./mmforced.exe gate --at 2026-06-30" = 2);
  Support.finish ()
;;

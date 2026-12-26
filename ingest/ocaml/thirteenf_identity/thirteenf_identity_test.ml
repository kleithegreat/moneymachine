(* Family identity and duplicate reporting across decisions, on synthetic filings only. Each case plants the
   filings and lets Thirteenf_pairs make the decisions. *)

open Support
module T = Thirteenf
module F = Thirteenf_family
module P = Thirteenf_pairs
module G = Thirteenf_gates
module I = Thirteenf_identity

let et date h = Result.get_ok (T.utc_of_eastern date h 0 0)
let cik n = Printf.sprintf "%010d" n
let pt t = { T.basis = T.Local_receipt; lo = t; hi = t }
let n_acc = ref 0

let sub ?(amend = false) who at =
  incr n_acc;
  { T.accession = Printf.sprintf "s-%05d" !n_acc
  ; cik = cik who
  ; submission_type = (if amend then "13F-HR/A" else "13F-HR")
  ; period = "2024-12-31"
  ; filing_date = String.sub (T.iso_of_utc (at - (5 * 3600))) 0 10
  ; report_type = T.Holdings_report
  ; amendment =
      (if amend then T.Amendment { number = Some 1; kind = T.Restatement } else T.Original)
  ; file_number = ""
  ; crd = ""
  ; availability = pt at
  ; edgar_accepted = None
  ; local_received = Some at
  ; s_flags = []
  }
;;

let says ?amend who date issuer direction =
  { P.sub = sub ?amend who (et date 10); cusip = issuer; issuer = Some issuer; direction }
;;

let config ?(clock = P.Known_at) () =
  let first = "2025-01-01"
  and last = "2025-03-25" in
  match clock with
  | P.Known_at ->
    { P.clock
    ; threshold = 2
    ; decide_from = et first 0
    ; decide_until = et last 23
    ; outcome_span = 7 * 86400
    }
  | P.Filing_day ->
    let label d = Option.get (F.parse_utc (d ^ "T00:00:00Z")) in
    { P.clock
    ; threshold = 2
    ; decide_from = label first
    ; decide_until = label last
    ; outcome_span = 7 * 86400
    }
;;

let link ?(known = et "2025-01-01" 0) id x y =
  { F.id
  ; relation = F.Shared_discretion { a = cik x; b = cik y }
  ; valid_from = et "2024-12-31" 0
  ; valid_until = None
  ; known = pt known
  ; source = "synthetic"
  }
;;

let build ?clock facts ds =
  let g = F.build facts in
  let families = Thirteenf_family_pairs.families g in
  families, (P.build (config ?clock ()) ~families ds).events
;;

let up = P.Increase
let down = P.Decrease

(* --- Duplicate reporting ------------------------------------------------------------------------------- *)

let test_duplicates () =
  (* 1 and 2 are one family filing the same positions (a joint report); 3 is independent. *)
  let ds = [ says 1 "2025-02-03" "X" up; says 2 "2025-02-04" "X" up ] in
  let _, events = build [ link "j" 1 2 ] ds in
  expect "duplicate report: two filers of one family are one vote" (events = []);
  let _, events = build [] ds in
  expect
    "duplicate report: unlinked, the same rows make a decision"
    (List.length events = 1);
  let _, events = build [ link "j" 1 2 ] (ds @ [ says 3 "2025-02-05" "X" up ]) in
  (match events with
   | [ e ] ->
     expect
       "duplicate report: an independent filer completes it, with both filers under one \
        family"
       (e.breadth.up = 2
        && e.managers = 3
        && List.map (fun (f : P.family_vote) -> f.f_ciks) e.families
           = [ [ cik 1; cik 2 ]; [ cik 3 ] ])
   | _ -> expect "duplicate report: one decision" false);
  (* the co-filer reports again after the decision: it is not a new independent disclosure *)
  let ds =
    [ says 1 "2025-02-03" "X" up
    ; says 3 "2025-02-04" "X" up
    ; says 2 "2025-02-06" "X" up
    ; says 4 "2025-02-07" "X" down
    ]
  in
  let outcome facts =
    match build facts ds with
    | _, [ e ] -> Some (e.outcome, e.outcome_votes.up, e.outcome_votes.down)
    | _ -> None
  in
  expect
    "duplicate report: a co-filer's later copy does not confirm its own family"
    (outcome [ link "j" 1 2 ] = Some (P.Negative, 0, 1) && outcome [] = Some (P.Zero, 1, 1)
    )
;;

let test_amendments () =
  let base =
    [ says 1 "2025-02-03" "X" up; says 2 "2025-02-04" "X" up; says 3 "2025-02-06" "X" up ]
  in
  let key (e : P.event) = e.decided_at, e.side, e.breadth, e.outcome, e.outcome_votes in
  let _, before = build [] base in
  let _, after =
    build
      []
      (base
       @ [ says ~amend:true 1 "2025-02-05" "X" down
         ; says ~amend:true 3 "2025-03-20" "X" down
         ])
  in
  expect
    "amendment: one filed later neither revises the decision nor takes back an outcome \
     vote"
    (List.map key before = List.map key after);
  let _, early =
    build
      []
      (says ~amend:true 1 "2025-02-03" "X" down
       :: says ~amend:true 9 "2025-02-02" "X" up
       :: base)
  in
  expect
    "amendment: one known before is no vote either"
    (List.map (fun (e : P.event) -> e.breadth) early
     = List.map (fun (e : P.event) -> e.breadth) before)
;;

(* --- Out-of-window disclosures ------------------------------------------------------------------------- *)

let test_out_of_window () =
  let decision = [ says 1 "2025-02-03" "X" up; says 2 "2025-02-04" "X" up ] in
  let inside = says 3 "2025-02-05" "X" up in
  let votes facts ds =
    match build facts ds with
    | _, [ e ] -> Some (e.outcome, e.outcome_votes)
    | _ -> None
  in
  let kept facts late =
    let a = votes facts (decision @ [ inside ])
    and b = votes facts (decision @ (inside :: late)) in
    a = b
    &&
    match a with
    | Some (P.Positive, _) -> true
    | _ -> false
  in
  expect
    "out of window: the same filer's opposite vote on day 30 erases nothing"
    (kept [] [ says 3 "2025-03-06" "X" down ]);
  expect
    "out of window: nor does its family's, through another filer"
    (kept [ link "f" 3 4 ] [ says 4 "2025-03-06" "X" down ]);
  expect
    "out of window: nor a merger with an early voter learned after the decision"
    (let facts = [ link ~known:(et "2025-02-20" 9) "m" 1 3 ] in
     kept facts [ says 5 "2025-03-06" "X" down ]);
  expect
    "in window: the family's opposite vote on day 7 does count, as a split"
    (match
       votes [ link "f" 3 4 ] (decision @ [ inside; says 4 "2025-02-10" "X" down ])
     with
     | Some (P.Zero, v) -> v.split = 1 && v.up = 0
     | _ -> false)
;;

(* Clocks go forward on 2025-03-09. The filing-day window is seven Eastern dates whatever the hour count. *)
let test_seven_eastern_days () =
  let outcome ?clock last =
    match
      build
        ?clock
        []
        [ says 1 "2025-03-05" "X" up; says 2 "2025-03-05" "X" up; says 3 last "X" up ]
    with
    | _, [ e ] -> Some e.outcome
    | _ -> None
  in
  let day = outcome ~clock:P.Filing_day in
  expect
    "seven days: the seventh filing date is in, the eighth is out, across the clock \
     change"
    (day "2025-03-12" = Some P.Positive && day "2025-03-13" = Some P.Zero);
  expect
    "seven days: the decision's own date is the decision, not the outcome"
    (match
       build
         ~clock:P.Filing_day
         []
         [ says 1 "2025-03-05" "X" up
         ; says 2 "2025-03-05" "X" up
         ; says 3 "2025-03-05" "X" up
         ]
     with
     | _, [ e ] -> e.breadth.up = 3 && e.outcome = P.Zero
     | _ -> false);
  let t = et "2025-03-05" 10 in
  expect
    "seven days: the calendar end is the last second of the seventh date"
    (P.eastern_days_after 7 t = et "2025-03-13" 0 - 1
     && P.eastern_days_after 7 (et "2025-03-05" 0) = et "2025-03-13" 0 - 1
     && P.eastern_days_after 7 (et "2025-03-06" 0 - 1) = et "2025-03-13" 0 - 1
     && P.eastern_days_after 0 (et "2025-03-09" 12) = et "2025-03-10" 0 - 1
     && P.eastern_days_after 7 (et "2025-10-30" 23) = et "2025-11-07" 0 - 1)
;;

(* --- Identity across decisions ------------------------------------------------------------------------- *)

let conventions =
  { G.decision_count = Some G.Count_events
  ; tie_credit = Some G.Half_credit
  ; family_rank = Some G.By_attributed_decisions
  ; busiest_day = Some G.By_decision_count
  ; removal = Some G.Each_separately
  ; survival = Some G.Positive_improvement
  }
;;

let concentration ?attribution events =
  let all p = List.map (fun (e : P.event) -> e.issuer, p e) events in
  let w =
    { G.label = "w"
    ; timing = P.Received_known_at
    ; events
    ; baseline = "raw", all (fun _ -> P.Abstain)
    ; structural =
        "s", all (fun e -> if e.side = P.Up then P.Predict_up else P.Predict_down)
    ; attribution
    }
  in
  let r = G.evaluate conventions ~n_eff:None [ w ] in
  List.find (fun (g : G.gate) -> g.gate = G.Concentration) r.gates
;;

(* 5 is acquired by 1 between two decisions, so 5 votes first as itself and then as 1. *)
let merging =
  [ says 5 "2025-02-03" "X" up
  ; says 6 "2025-02-03" "X" up
  ; says 5 "2025-02-18" "Y" up
  ; says 6 "2025-02-18" "Y" up
  ]
;;

let merger = link ~known:(et "2025-02-10" 9) "m" 1 5

let test_unstable_labels () =
  let families, events = build [ merger ] merging in
  expect "identity: two decisions" (List.length events = 2);
  let i = I.instability events in
  expect
    "identity: the acquired filer moved between labels"
    (i.moved_ciks = [ cik 5, [ cik 1; cik 5 ] ] && i.split_labels = []);
  expect
    "identity: labels are refused across the merger"
    (match I.attribute I.Label_at_decision ~families events with
     | Error (I.Unstable_labels _) -> true
     | _ -> false);
  let g = concentration events in
  expect
    "identity: and the concentration gate holds instead of counting labels"
    (g.status = G.Hold && List.mem (G.Unresolved "family_identity") g.reasons);
  let families', stable = build [] merging in
  expect
    "identity: with no merger, labels are safe and the gate does not ask"
    (Result.is_ok (I.attribute I.Label_at_decision ~families:families' stable)
     && not (List.mem (G.Unresolved "family_identity") (concentration stable).reasons))
;;

let ids (a : I.attributed) =
  List.map (fun (x : G.attribution) -> x.families) a.attribution
;;

let test_bases () =
  let families, events = build [ merger ] merging in
  let get basis = Result.get_ok (I.attribute basis ~families events) in
  let before = get (I.Snapshot (et "2025-02-01" 0))
  and after = get (I.Snapshot (et "2025-03-01" 0))
  and lineage = get I.Lineage in
  expect
    "snapshot: before the merger, the filer is itself in both decisions"
    (ids before = [ [ cik 5; cik 6 ]; [ cik 5; cik 6 ] ] && not before.later_knowledge);
  expect
    "snapshot: after it, the acquirer in both, and marked as later knowledge"
    (ids after = [ [ cik 1; cik 6 ]; [ cik 1; cik 6 ] ] && after.later_knowledge);
  expect
    "lineage: one identity throughout, whichever label it had"
    (ids lineage = [ [ cik 1; cik 6 ]; [ cik 1; cik 6 ] ] && lineage.later_knowledge);
  expect
    "lineage: the gate accepts it"
    (not
       (List.mem
          (G.Unresolved "family_identity")
          (concentration ~attribution:lineage.attribution events).reasons));
  let lost ~known_at c = if c = cik 6 then P.Unlabeled else families ~known_at c in
  expect
    "snapshot: a filer with no family there refuses, by name"
    (I.attribute (I.Snapshot (et "2025-03-01" 0)) ~families:lost events
     = Error (I.No_family_at_snapshot { issuer = "X"; ciks = [ cik 6 ] }))
;;

(* One label, two disjoint sets of voters: the family graph's label is a member, so they are one lineage; for a
   lookup whose labels are arbitrary text nothing says so. *)
let test_split_label () =
  let facts = [ link "a" 1 2; link "b" 1 3 ] in
  let ds =
    [ says 2 "2025-02-03" "X" up
    ; says 6 "2025-02-03" "X" up
    ; says 3 "2025-02-04" "Y" up
    ; says 6 "2025-02-04" "Y" up
    ]
  in
  let families, events = build facts ds in
  let i = I.instability events in
  expect
    "split label: named with both sets"
    (i.split_labels = [ cik 1, [ [ cik 2 ]; [ cik 3 ] ] ]);
  let lineage ?label_is_cik () =
    ids (Result.get_ok (I.attribute ?label_is_cik I.Lineage ~families events))
  in
  expect
    "split label: one lineage through the member that names it"
    (lineage () = [ [ cik 1; cik 6 ]; [ cik 1; cik 6 ] ]);
  expect
    "split label: two when a label is only text"
    (lineage ~label_is_cik:false () = [ [ cik 2; cik 6 ]; [ cik 3; cik 6 ] ])
;;

let test_rankings () =
  (* Six families: 11 votes with everyone, 12 to 16 once each; 11 has two filers. *)
  let day = "2025-02-03" in
  let pair x n = [ says 11 day x up; says n day x up; says 21 day x up ] in
  let ds =
    List.concat [ pair "A" 12; pair "B" 13; pair "C" 14; pair "D" 15; pair "E" 16 ]
  in
  let families, events = build [ link "f" 11 21 ] ds in
  let a = Result.get_ok (I.attribute I.Lineage ~families events) in
  let r = I.rankings ~threshold:2 a events in
  let find m = List.find (fun (x : I.ranking) -> x.measure = m) r in
  expect
    "rankings: decisions, rows and filers each count their own thing"
    (List.assoc (cik 11) (find I.Decisions).order = 5
     && List.assoc (cik 11) (find I.Rows).order = 10
     && List.assoc (cik 11) (find I.Voting_filers).order = 2
     && List.assoc (cik 12) (find I.Rows).order = 1);
  expect
    "rankings: a two-family crossing is pivotal for both"
    (List.assoc (cik 12) (find I.Pivotal_decisions).order = 1
     && List.assoc (cik 11) (find I.Pivotal_decisions).order = 5);
  expect
    "rankings: a tie at the fifth place is reported, not broken"
    (List.for_all (fun (x : I.ranking) -> x.tied_at_cutoff && List.length x.top = 5) r)
;;

let () =
  test_duplicates ();
  test_amendments ();
  test_out_of_window ();
  test_seven_eastern_days ();
  test_unstable_labels ();
  test_bases ();
  test_split_label ();
  test_rankings ();
  finish ()
;;

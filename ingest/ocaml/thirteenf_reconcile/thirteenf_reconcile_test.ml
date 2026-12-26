(* Thirteenf_reconcile on synthetic fixtures only: invented accessions, CIKs, CUSIPs, issuers and families; no
   SEC data, no prices, nothing on or after the protected window. *)

open Support
module T = Thirteenf
module P = Thirteenf_pairs
module R = Thirteenf_reconcile

let et date h = Result.get_ok (T.utc_of_eastern date h 0 0)
let pe = "2025-03-31"
let prior_pe = "2024-12-31"
let acc_n = ref 0

let sub ?(amend = false) ?(basis = T.Local_receipt) ?interval ~cik ~period ~fd at =
  incr acc_n;
  let lo, hi = Option.value interval ~default:(at, at) in
  { T.accession = Printf.sprintf "0009999999-25-%06d" !acc_n
  ; cik = Printf.sprintf "%010d" cik
  ; submission_type = (if amend then "13F-HR/A" else "13F-HR")
  ; period
  ; filing_date = fd
  ; report_type = T.Holdings_report
  ; amendment =
      (if amend then T.Amendment { number = Some 1; kind = T.Restatement } else T.Original)
  ; file_number = ""
  ; crd = ""
  ; availability = { T.basis; lo; hi }
  ; edgar_accepted = None
  ; local_received = (if basis = T.Local_receipt then Some at else None)
  ; s_flags = []
  }
;;

let row ?(disc = T.Sole) ?(other = "") ?(title = "COM") s (cusip, shares) =
  { T.sub = s
  ; line = 0
  ; row_sk = ""
  ; issuer = "SYNTHETIC"
  ; class_title = title
  ; cusip
  ; figi = ""
  ; shares
  ; principal = false
  ; put_call = T.No_option
  ; discretion = disc
  ; other_managers_raw = other
  ; other_managers = Some []
  ; flags = []
  }
;;

(* A position: CUSIP, prior shares, current shares, and the discretion of both rows. *)
type pos =
  { c : string
  ; p : string option
  ; n : string option
  ; disc : T.discretion
  }

let pos ?(disc = T.Sole) c p n = { c; p; n; disc }

(* [k] unmapped filler positions held in both quarters at [prior] then [cur] shares. *)
let filler ?(k = 20) ?(prior = "1000") ?(cur = "1000") cik =
  List.init k (fun i -> pos (Printf.sprintf "F%04d%03d" cik i) (Some prior) (Some cur))
;;

let fd_of date = date
let cur_day d = Printf.sprintf "2025-04-%02d" d

(* One manager: a prior original on 2025-02-10 and a current original on April [day] at 10:00 ET. *)
let mgr
      ?(basis = T.Local_receipt)
      ?interval
      ?(prior_at = et "2025-02-10" 10)
      ~cik
      ~day
      positions
  =
  let ps = sub ~cik ~period:prior_pe ~fd:"2025-02-10" prior_at in
  let date = cur_day day in
  let cs = sub ~basis ?interval ~cik ~period:pe ~fd:(fd_of date) (et date 10) in
  let rows s pick =
    List.filter_map
      (fun x -> Option.map (fun sh -> row ~disc:x.disc s (x.c, sh)) (pick x))
      positions
  in
  { R.cik = Printf.sprintf "%010d" cik
  ; prior = [ ps, rows ps (fun x -> x.p) ]
  ; current = [ cs, rows cs (fun x -> x.n) ]
  }
;;

let issuers = List.map (fun x -> x, "ISS-" ^ x) [ "XXXXXXXX"; "YYYYYYYY"; "ZZZZZZZZ" ]
let x = "XXXXXXXX"
let y = "YYYYYYYY"
let z = "ZZZZZZZZ"

(* Synthetic families, all taken as known from the start of 2025, before any instant asked. *)
let input ?(families = []) managers =
  { R.period_end = pe
  ; managers
  ; issuers
  ; family_at = Some (P.families_known_since ~known_at:(et "2025-01-01" 0) families)
  ; family_changes = Some []
  }
;;

(* Every dimension at a frozen or first-listed variant: departs from nothing. *)
let base =
  { R.share_class = R.Sh_no_option
  ; row_filter = R.Sole_blank_other
  ; row_count_basis = R.Qualifying_cusips
  ; duplicate_rows = R.Sum_as_filed
  ; original_choice = R.Certain_order
  ; prior_baseline = R.Prior_original
  ; prior_rows = R.Any_prior_rows
  ; entries_exits = R.Continuing_only
  ; even_median = R.Mean_of_middle
  ; change_rule = R.Excess_over_median
  ; boundary = R.Strict
  ; below_threshold = R.Omitted
  ; clock = P.Known_at
  ; outcome_window = R.Elapsed_seconds
  ; families = R.Cik_is_family
  ; tie_credit = R.Tie_wrong
  }
;;

let decided (s : R.step) =
  List.fold_left
    (fun a (st : P.stratum) -> a + st.positive + st.negative)
    0
    s.report.strata
;;

let events (s : R.step) =
  List.fold_left (fun a (st : P.stratum) -> a + st.events) 0 s.report.strata
;;

let excluded (s : R.step) r = List.assoc r s.screen.excluded

let invalid name f =
  expect
    name
    (match f () with
     | _ -> false
     | exception Invalid_argument _ -> true)
;;

(* --- Exact thresholds ------------------------------------------------------------------------------------ *)

(* One tracked position against a filler median of exactly 1. *)
let one_change prior cur =
  input [ mgr ~cik:1 ~day:3 (pos x (Some prior) (Some cur) :: filler 1) ]
;;

let test_boundaries () =
  let adj c i = (R.run i c).screen.adjusted
  and raw c i = (R.run i c).screen.raw in
  let incl = { base with boundary = R.Inclusive } in
  let up = one_change "100" "110"
  and down = one_change "100" "90" in
  expect "exactly +10% is no change under strict" (adj base up = (0, 0, 21));
  expect "exactly +10% is an increase under inclusive" (adj incl up = (1, 0, 20));
  expect "exactly -10% is no change under strict" (adj base down = (0, 0, 21));
  expect "exactly -10% is a decrease under inclusive" (adj incl down = (0, 1, 20));
  expect
    "raw breadth uses the same boundary"
    (raw incl up = (1, 0, 20) && raw base up = (0, 0, 21));
  (* Exactly 10% on share counts with 4 and 5 decimals: beyond float precision, exact here. *)
  let big = one_change "123456789012345.6789" "135802467913580.24679" in
  expect "exact 10% on large fractional shares, strict" (adj base big = (0, 0, 21));
  expect "exact 10% on large fractional shares, inclusive" (adj incl big = (1, 0, 20));
  let just = one_change "123456789012345.6789" "135802467913580.24680" in
  expect "one unit above 10% is an increase under strict" (adj base just = (1, 0, 20));
  let ratio = { base with change_rule = R.Ratio_to_median } in
  expect
    "ratio rule at m = 1 equals raw breadth"
    (adj ratio up = (0, 0, 21) && adj ratio just = (1, 0, 20))
;;

(* Sixteen continuing positions: eight at 1.0, seven at 1.2 and one at 1.25 (the middle pair 1.0 and 1.2), plus
   four entries to reach twenty rows. *)
let even_manager =
  let ps =
    List.init 8 (fun i -> pos (Printf.sprintf "A%07d" i) (Some "1000") (Some "1000"))
    @ List.init 7 (fun i -> pos (Printf.sprintf "B%07d" i) (Some "1000") (Some "1200"))
    @ [ pos x (Some "1000") (Some "1250") ]
    @ List.init 4 (fun i -> pos (Printf.sprintf "E%07d" i) None (Some "10"))
  in
  input [ mgr ~cik:2 ~day:3 ps ]
;;

let test_even_median () =
  let adj c = (R.run even_manager c).screen.adjusted in
  expect
    "lower middle median 1.0"
    (adj { base with even_median = R.Lower_middle } = (8, 0, 8));
  expect
    "upper middle median 1.2"
    (adj { base with even_median = R.Upper_middle } = (0, 8, 8));
  (* The mean 1.1 puts 1.0 and 1.2 exactly 0.1 away: strict keeps them, inclusive moves them. *)
  expect "mean of middle 1.1, strict" (adj base = (1, 0, 15));
  expect
    "mean of middle 1.1, inclusive"
    (adj { base with boundary = R.Inclusive } = (8, 8, 0));
  expect
    "ratio rule against the mean"
    (adj { base with change_rule = R.Ratio_to_median } = (1, 0, 15));
  let s = R.run even_manager { base with entries_exits = R.Entries_exits } in
  expect
    "entries counted and voted"
    (s.screen.entries = 4 && s.screen.adjusted = (5, 0, 15));
  expect
    "entries counted but not used under continuing_only"
    ((R.run even_manager base).screen.entries = 4)
;;

(* --- Eligibility ----------------------------------------------------------------------------------------- *)

let test_eligibility () =
  let sized cik k = mgr ~cik ~day:3 (filler ~k cik) in
  let s = R.run (input [ sized 1 19; sized 2 20; sized 3 300; sized 4 301 ]) base in
  expect "19 rows too few" (excluded s R.Too_few_rows = 1);
  expect "301 rows too many" (excluded s R.Too_many_rows = 1);
  expect "20 and 300 rows eligible" (s.screen.eligible = 2);
  let few =
    mgr
      ~cik:5
      ~day:3
      (filler ~k:14 5
       @ List.init 6 (fun i -> pos (Printf.sprintf "N%07d" i) None (Some "5")))
  in
  expect
    "14 continuing too few"
    (excluded (R.run (input [ few ]) base) R.Too_few_continuing = 1);
  (* 18 sole rows and 5 rows under shared discretion. *)
  let mixed =
    mgr
      ~cik:6
      ~day:3
      (filler ~k:18 6
       @ List.init 5 (fun i ->
         pos ~disc:T.Defined (Printf.sprintf "D%07d" i) (Some "5") (Some "5")))
  in
  let i = input [ mixed ] in
  expect "qualifying CUSIPs count 18" (excluded (R.run i base) R.Too_few_rows = 1);
  expect
    "all filed rows count 23"
    ((R.run i { base with row_count_basis = R.All_filed_rows }).screen.eligible = 1);
  expect
    "any discretion qualifies the shared rows"
    ((R.run i { base with row_filter = R.Any_discretion }).screen.eligible = 1);
  (* Twenty COM rows and one CL A row: an allowlist of COM drops the CL A row. *)
  let ps = filler 7 in
  let m = mgr ~cik:7 ~day:3 ps in
  let cs, rows = List.hd m.current in
  let ps_, prows = List.hd m.prior in
  let m =
    { m with
      current = [ cs, row ~title:" cl a " cs (x, "200") :: rows ]
    ; prior = [ ps_, row ~title:"CL A" ps_ (x, "100") :: prows ]
    }
  in
  let titles = { base with share_class = R.Sh_no_option_titles [ "COM" ] } in
  expect "any title keeps CL A" ((R.run (input [ m ]) base).screen.continuing = 21);
  expect "allowlist drops CL A" ((R.run (input [ m ]) titles).screen.continuing = 20);
  expect
    "allowlist matches trimmed upper case"
    ((R.run
        (input [ m ])
        { base with share_class = R.Sh_no_option_titles [ "COM"; "CL A" ] })
       .screen
       .continuing
     = 21)
;;

(* --- Prior baseline -------------------------------------------------------------------------------------- *)

let with_prior_amendment ~amend_at =
  let m = mgr ~cik:8 ~day:10 (pos x (Some "1000") (Some "1500") :: filler 8) in
  let _, prows = List.hd m.prior in
  let a = sub ~amend:true ~cik:8 ~period:prior_pe ~fd:"2025-03-01" amend_at in
  let restated =
    List.map
      (fun (h : T.holding) ->
         let h = { h with sub = a } in
         if h.cusip = x then { h with shares = "2000" } else h)
      prows
  in
  input [ { m with prior = m.prior @ [ a, restated ] } ]
;;

let test_prior_baseline () =
  let known = { base with prior_baseline = R.Prior_as_known } in
  let early = with_prior_amendment ~amend_at:(et "2025-03-01" 10) in
  expect
    "original prior: 1500/1000 is an increase"
    ((R.run early base).screen.adjusted = (1, 0, 20));
  expect
    "restated prior known first: 1500/2000 is a decrease"
    ((R.run early known).screen.adjusted = (0, 1, 20));
  (* The same restatement filed after the current report is never applied (future-mutation invariance). *)
  let late = with_prior_amendment ~amend_at:(et "2025-04-20" 10) in
  expect
    "a later restatement is not applied"
    ((R.run late known).screen.adjusted = (1, 0, 20));
  let not_yet = input [ mgr ~prior_at:(et "2025-04-20" 10) ~cik:9 ~day:10 (filler 9) ] in
  expect
    "prior original filed after the current one"
    (excluded (R.run not_yet base) R.Prior_not_yet_known = 1);
  expect
    "the same under prior_as_known"
    (excluded (R.run not_yet known) R.Prior_not_yet_known = 1);
  let none = { (mgr ~cik:10 ~day:3 (filler 10)) with prior = [] } in
  expect "no prior" (excluded (R.run (input [ none ]) base) R.No_prior = 1);
  let two = mgr ~cik:11 ~day:3 (filler 11) in
  let two = { two with current = two.current @ two.current } in
  expect
    "two current originals"
    (excluded (R.run (input [ two ]) base) R.Multiple_current_originals = 1)
;;

(* --- Decisions, ties and scoring ------------------------------------------------------------------------- *)

(* Issuer X: managers 21 and 22 increase on April 3 and 4; manager 23 increases on April 6 (the outcome).
   Manager 22's filler sits at 0.5, so its X ratio 0.85 is an adjusted increase and a raw decrease: raw breadth
   ties at the decision. *)
let tie_input =
  input
    [ mgr ~cik:21 ~day:3 (pos x (Some "100") (Some "200") :: filler 21)
    ; mgr ~cik:22 ~day:4 (pos x (Some "100") (Some "85") :: filler ~cur:"500" 22)
    ; mgr ~cik:23 ~day:6 (pos x (Some "100") (Some "200") :: filler 23)
    ]
;;

let test_tie_scoring () =
  let s = R.run tie_input base in
  (match s.report.strata, s.scores with
   | [ st ], [ sc ] ->
     expect "one decision, positive outcome" (st.events = 1 && st.positive = 1);
     expect "adjusted correct" (st.a.correct = 1);
     expect "raw ties" (st.b.abstain = 1);
     expect "tie wrong: 0/1" (sc.raw.percent = Some "0.00");
     expect "known-at stratum" (st.s_timing = P.Received_known_at)
   | _ -> expect "one stratum" false);
  let pct tc =
    (List.hd (R.run tie_input { base with tie_credit = tc }).scores).raw.percent
  in
  expect "tie half: 0.5/1" (pct R.Tie_half = Some "50.00");
  expect "tie dropped: nothing decided" (pct R.Tie_dropped = None);
  let t = { P.correct = 608; wrong = 502; abstain = 1 } in
  let p tc = (R.score_of_tally tc t).percent in
  expect "608.5/1111 is 54.77" (p R.Tie_half = Some "54.77");
  expect "608/1110 is also 54.77" (p R.Tie_dropped = Some "54.77");
  expect "608/1111 is 54.73" (p R.Tie_wrong = Some "54.73");
  expect
    "605/1111 is 54.46"
    ((R.score_of_tally R.Tie_wrong { P.correct = 605; wrong = 506; abstain = 0 }).percent
     = Some "54.46")
;;

(* Family F5 has two managers: 31 holds X unchanged before the decision, 32 increases X in the outcome window. A
   zero vote makes F5 disclosed at the decision, so it cannot be an outcome vote. *)
let test_below_threshold () =
  let ms =
    [ mgr ~cik:21 ~day:3 (pos x (Some "100") (Some "200") :: filler 21)
    ; mgr ~cik:24 ~day:4 (pos x (Some "100") (Some "200") :: filler 24)
    ; mgr ~cik:31 ~day:2 (pos x (Some "100") (Some "100") :: filler 31)
    ; mgr ~cik:32 ~day:6 (pos x (Some "100") (Some "200") :: filler 32)
    ]
  in
  let families =
    List.map (fun n -> Printf.sprintf "%010d" n, Printf.sprintf "F%d" n) [ 21; 24 ]
    @ [ Printf.sprintf "%010d" 31, "F5"; Printf.sprintf "%010d" 32, "F5" ]
  in
  let i = input ~families ms in
  let c = { base with families = R.Supplied_families } in
  let omitted = R.run i c
  and zero = R.run i { c with below_threshold = R.Zero_vote } in
  expect "omitted: F5 votes in the outcome" (decided omitted = 1);
  expect
    "zero vote: F5 already disclosed, outcome zero"
    (decided zero = 0 && events zero = 1);
  expect
    "disclosure counts differ by the zero votes"
    (zero.screen.disclosures > omitted.screen.disclosures);
  (* Under CIK families, 31 and 32 are separate: 32 votes in the outcome either way. *)
  expect "cik families" (decided (R.run i { base with below_threshold = R.Zero_vote }) = 1)
;;

(* --- The closest-to-target convention is the wrong one --------------------------------------------------- *)

(* Y and Z cross under every convention. X crosses only if manager 25's row for X, held under shared
   discretion, counts: that breaks the fixed row filter. A published figure of three decisions is matched only by
   the convention that breaks it. *)
let target_input =
  input
    [ mgr
        ~cik:21
        ~day:3
        (pos x (Some "100") (Some "200")
         :: pos y (Some "100") (Some "200")
         :: pos z (Some "100") (Some "200")
         :: filler 21)
    ; mgr
        ~cik:24
        ~day:4
        (pos y (Some "100") (Some "200") :: pos z (Some "100") (Some "200") :: filler 24)
    ; mgr ~cik:25 ~day:4 (pos ~disc:T.Defined x (Some "100") (Some "200") :: filler 25)
    ; mgr
        ~cik:23
        ~day:6
        (pos x (Some "100") (Some "200")
         :: pos y (Some "100") (Some "200")
         :: pos z (Some "100") (Some "200")
         :: filler 23)
    ]
;;

let published decided =
  { R.label = "synthetic published"
  ; events = None
  ; decided = Some decided
  ; percents = []
  }
;;

let test_closest_is_wrong () =
  let wrong = { base with row_filter = R.Any_discretion } in
  let steps = R.waterfall target_input [ base; wrong ] in
  let s0, s1 = List.nth steps 0, List.nth steps 1 in
  expect "admissible convention: two decisions" (decided s0 = 2 && s0.departs = []);
  expect
    "row filter broken: three decisions"
    (decided s1 = 3 && s1.departs = [ "row_filter" ]);
  let r0 = R.reproduces (published 3) s0
  and r1 = R.reproduces (published 3) s1 in
  expect
    "only the departing convention matches the target"
    (r1.r_decided = Some true && r0.r_decided = Some false);
  expect
    "the step says what moved"
    (s1.changed = Some ("row_filter", "sole_blank_other", "any_discretion"));
  (* Every admissible variation of the open dimensions keeps X out: none reaches the target. *)
  let admissible =
    [ base
    ; { base with clock = P.Filing_day }
    ; { base with entries_exits = R.Entries_exits }
    ; { base with row_count_basis = R.Qualifying_rows }
    ; { base with below_threshold = R.Zero_vote }
    ; { base with boundary = R.Inclusive }
    ]
  in
  expect
    "no admissible convention reproduces three"
    (List.for_all
       (fun c ->
          let s = R.run target_input c in
          s.departs = [] && (R.reproduces (published 3) s).r_decided = Some false)
       admissible);
  (* The output does not depend on the target: only the reproduction fields change with it. *)
  let strip j =
    match j with
    | `Assoc l ->
      `Assoc
        (List.filter_map
           (fun (k, v) ->
              match k, v with
              | "published", _ -> None
              | "steps", `List ss ->
                Some
                  ( k
                  , `List
                      (List.map
                         (function
                           | `Assoc l -> `Assoc (List.remove_assoc "reproduces" l)
                           | v -> v)
                         ss) )
              | _ -> Some (k, v))
           l)
    | v -> v
  in
  let j a =
    Yojson.Safe.to_string (strip (R.waterfall_to_json ~published:(published a) steps))
  in
  expect
    "target-independent output"
    (j 3 = j 2 && j 2 = Yojson.Safe.to_string (strip (R.waterfall_to_json steps)));
  let full = Yojson.Safe.to_string (R.waterfall_to_json ~published:(published 3) steps) in
  let contains s sub =
    let n = String.length sub in
    let rec go i = i + n <= String.length s && (String.sub s i n = sub || go (i + 1)) in
    go 0
  in
  expect "the caution travels with a published figure" (contains full "no evidence")
;;

(* --- Waterfall structure --------------------------------------------------------------------------------- *)

let test_path () =
  let target =
    { base with
      clock = P.Filing_day
    ; row_filter = R.Any_discretion
    ; tie_credit = R.Tie_half
    }
  in
  let p = R.path base target in
  expect "path length" (List.length p = 4);
  let steps = R.waterfall target_input p in
  expect
    "path follows the dimension order, not the results"
    (List.map (fun (s : R.step) -> Option.map (fun (k, _, _) -> k) s.changed) steps
     = [ None; Some "row_filter"; Some "clock"; Some "tie_credit" ]);
  expect "path ends at the target" (List.nth p 3 = target);
  invalid "two dimensions in one step" (fun () ->
    R.waterfall target_input [ base; target ]);
  invalid "identical consecutive conventions" (fun () ->
    R.waterfall target_input [ base; base ]);
  invalid "empty waterfall" (fun () -> R.waterfall target_input []);
  expect "path to itself" (R.path base base = [ base ]);
  expect
    "share-class titles are part of the variant"
    (List.length (R.path base { base with share_class = R.Sh_no_option_titles [ "COM" ] })
     = 2);
  expect
    "every dimension listed once, in convention order"
    (List.map (fun (d : R.dimension) -> d.key) R.dimensions = List.map fst (R.codes base));
  expect
    "fixed row filter"
    (List.exists
       (fun (d : R.dimension) ->
          d.key = "row_filter" && d.status = R.Fixed "sole_blank_other")
       R.dimensions);
  expect
    "dropping ties departs from identical events"
    (R.departures { base with tie_credit = R.Tie_dropped } = [ "tie_credit" ]
     && R.departures { base with tie_credit = R.Tie_half } = []);
  expect
    "counting unfiltered rows departs from qualifying rows"
    (R.departures { base with row_count_basis = R.All_filed_rows } = [ "row_count_basis" ]);
  (* Title lists compare as normalized sets: a reordered or re-cased list is no step. *)
  let t1 = { base with share_class = R.Sh_no_option_titles [ "COM"; "CL A" ] }
  and t2 = { base with share_class = R.Sh_no_option_titles [ " cl a"; "com" ] } in
  expect "reordered titles are no step" (R.path t1 t2 = [ t1 ]);
  invalid "reordered titles cannot be a waterfall step" (fun () ->
    R.waterfall target_input [ t1; t2 ]);
  let t3 = { base with share_class = R.Sh_no_option_titles [ "COM" ] } in
  expect
    "a changed title list is named in the step"
    (match (List.nth (R.waterfall target_input [ t1; t3 ]) 1).changed with
     | Some ("share_class", a, b) -> a <> b
     | _ -> false)
;;

(* --- Later filings never change earlier results ---------------------------------------------------------- *)

let late_original (m : R.manager) ~day =
  let s0, rows = List.hd m.current in
  let s = sub ~cik:(int_of_string m.cik) ~period:pe ~fd:day (et day 10) in
  ignore s0;
  { m with
    current = m.current @ [ s, List.map (fun (h : T.holding) -> { h with sub = s }) rows ]
  }
;;

let late_prior (m : R.manager) ~day =
  let _, rows = List.hd m.prior in
  let s = sub ~cik:(int_of_string m.cik) ~period:prior_pe ~fd:day (et day 10) in
  { m with
    prior = m.prior @ [ s, List.map (fun (h : T.holding) -> { h with sub = s }) rows ]
  }
;;

let tie_managers () =
  [ mgr ~cik:21 ~day:3 (pos x (Some "100") (Some "200") :: filler 21)
  ; mgr ~cik:22 ~day:4 (pos x (Some "100") (Some "85") :: filler ~cur:"500" 22)
  ; mgr ~cik:23 ~day:6 (pos x (Some "100") (Some "200") :: filler 23)
  ]
;;

let test_later_filings () =
  let j (s : R.step) =
    Yojson.Safe.to_string
      (match R.step_to_json s with
       | `Assoc l ->
         `Assoc
           (List.map
              (function
                | "screen", `Assoc sc ->
                  "screen", `Assoc (List.remove_assoc "later_originals" sc)
                | kv -> kv)
              l)
       | v -> v)
  in
  let ms = tie_managers () in
  let before = R.run (input ms) base in
  let with_late =
    R.run (input (late_original (List.hd ms) ~day:"2025-06-20" :: List.tl ms)) base
  in
  expect "a later current original is counted" (with_late.screen.later_originals = 1);
  expect "a later current original changes nothing else" (j before = j with_late);
  let with_prior =
    R.run (input (late_prior (List.hd ms) ~day:"2025-06-20" :: List.tl ms)) base
  in
  expect
    "a prior original filed after the current one changes nothing"
    (j before = j with_prior);
  let known = { base with prior_baseline = R.Prior_as_known } in
  expect
    "nor under prior_as_known"
    (j (R.run (input ms) known)
     = j (R.run (input (late_prior (List.hd ms) ~day:"2025-06-20" :: List.tl ms)) known));
  (* A second prior original known before the current one is a real ambiguity at that time. *)
  let amb =
    R.run (input (late_prior (List.hd ms) ~day:"2025-03-01" :: List.tl ms)) base
  in
  expect "two prior originals known first" (excluded amb R.Prior_ambiguous = 1);
  invalid "shares that are not decimal digits" (fun () ->
    let m = List.hd ms in
    let s, rows = List.hd m.current in
    R.run
      (input
         [ { m with
             current = [ s, List.map (fun h -> { h with T.shares = "1e3" }) rows ]
           }
         ])
      base)
;;

(* --- Raw breadth counts families, as the decision side does ---------------------------------------------- *)

let fam pairs = List.map (fun (n, f) -> Printf.sprintf "%010d" n, f) pairs

let test_raw_arm () =
  let sup = { base with families = R.Supplied_families } in
  let one_stratum (s : R.step) =
    match s.report.strata with
    | [ st ] -> st
    | _ -> failwith "one stratum"
  in
  (* F1 has two managers, both raw up; F2's one manager is raw down. Families net zero, managers would not. *)
  let ms =
    [ mgr ~cik:21 ~day:3 (pos x (Some "100") (Some "200") :: filler 21)
    ; mgr ~cik:29 ~day:2 (pos x (Some "100") (Some "200") :: filler 29)
    ; mgr ~cik:22 ~day:4 (pos x (Some "100") (Some "85") :: filler ~cur:"500" 22)
    ; mgr ~cik:23 ~day:6 (pos x (Some "100") (Some "200") :: filler 23)
    ]
  in
  let fs = fam [ 21, "F1"; 29, "F1"; 22, "F2"; 23, "F3" ] in
  let st = one_stratum (R.run (input ~families:fs ms) sup) in
  expect "raw breadth: one vote per family" (st.events = 1 && st.b.abstain = 1);
  (* F1 splits on raw (up and down); F2 is raw down: raw net -1, a wrong call on a positive outcome. *)
  let ms =
    [ mgr ~cik:21 ~day:3 (pos x (Some "100") (Some "200") :: filler 21)
    ; mgr ~cik:29 ~day:2 (pos x (Some "100") (Some "85") :: filler ~cur:"500" 29)
    ; mgr ~cik:22 ~day:4 (pos x (Some "100") (Some "85") :: filler ~cur:"500" 22)
    ; mgr ~cik:23 ~day:6 (pos x (Some "100") (Some "200") :: filler 23)
    ]
  in
  let st = one_stratum (R.run (input ~families:fs ms) sup) in
  expect "a split family adds nothing to raw breadth" (st.b.wrong = 1 && st.a.correct = 1);
  (* Manager 30 is proxy-dated over the decision: raw up, adjusted unchanged (its median is 1.3). It may not
     have been known at the decision, so it is not counted. *)
  let iv = et "2025-04-01" 0, et "2025-04-10" 23 in
  let ms =
    tie_managers ()
    @ [ mgr
          ~basis:T.Filing_date_proxy
          ~interval:iv
          ~cik:30
          ~day:10
          (pos x (Some "100") (Some "125") :: filler ~cur:"1300" 30)
      ]
  in
  let st = one_stratum (R.run (input ms) base) in
  expect
    "a raw disclosure possibly known at the decision is not counted"
    (st.b.abstain = 1);
  let st =
    one_stratum (R.run (input (tie_managers ())) { base with clock = P.Filing_day })
  in
  expect
    "filing-day raw breadth uses filing days"
    (st.s_timing = P.Filing_day_only && st.b.abstain = 1 && st.a.correct = 1)
;;

(* --- Families as known at each decision ----------------------------------------------------------------------- *)

(* Managers 29 and 21 increase X on April 2 and 3, 22 on April 4, 23 on April 6. Linked as one family, they cross
   on April 4; separate, on April 3. A link first known on April 5 must leave the April 3 decision alone, on both
   arms: a single time-free map holding it would move the decision (the leakage audit's case). *)
let test_families_as_known () =
  let ms =
    [ mgr ~cik:29 ~day:2 (pos x (Some "100") (Some "200") :: filler 29)
    ; mgr ~cik:21 ~day:3 (pos x (Some "100") (Some "200") :: filler 21)
    ; mgr ~cik:22 ~day:4 (pos x (Some "100") (Some "85") :: filler ~cur:"500" 22)
    ; mgr ~cik:23 ~day:6 (pos x (Some "100") (Some "200") :: filler 23)
    ]
  in
  let sup = { base with families = R.Supplied_families } in
  let own = List.map (fun n -> n, Printf.sprintf "F%d" n) [ 21; 22; 23; 29 ] in
  let linked = fam [ 21, "F1"; 29, "F1"; 22, "F22"; 23, "F23" ] in
  let learned = et "2025-04-05" 0 in
  let late_link : P.families =
    fun ~known_at cik ->
    match List.assoc_opt cik linked with
    | Some l when known_at >= learned -> P.Family l
    | _ -> P.Family ("own-" ^ cik)
  in
  let decided_at (s : R.step) = List.map (fun (e : P.event) -> e.decided_at) s.events in
  let separate = R.run (input ~families:(fam own) ms) sup in
  let merged = R.run (input ~families:linked ms) sup in
  let late_input =
    { (input ms) with family_at = Some late_link; family_changes = Some [ learned ] }
  in
  let late = R.run late_input sup in
  expect
    "separate families cross on April 3"
    (decided_at separate = [ et "2025-04-03" 10 ]);
  expect "linked families cross on April 4" (decided_at merged = [ et "2025-04-04" 10 ]);
  expect
    "a link learned after the decision moves nothing"
    (decided_at late = decided_at separate);
  let st (s : R.step) = List.hd s.report.strata in
  expect
    "nor raw breadth, which counts two families up at the decision"
    ((st late).b = (st separate).b && (st late).b.correct = 1);
  expect
    "events carry their families and filing day"
    (match late.events with
     | [ e ] ->
       e.filing_day = "2025-04-03"
       && List.map (fun (f : P.family_vote) -> f.f_ciks) e.families
          = [ [ "0000000021" ]; [ "0000000029" ] ]
     | _ -> false);
  (* Change instants only speed Thirteenf_pairs up: every output is the same without them. *)
  let same i c =
    let j i = Yojson.Safe.to_string (R.step_to_json (R.run i c)) in
    j i = j { i with family_changes = None }
  in
  expect
    "family change instants change no output"
    (same (input ~families:(fam own) ms) sup
     && same (input ~families:linked ms) sup
     && same late_input sup
     && same late_input { sup with clock = P.Filing_day }
     && same tie_input base
     && same tie_input { base with clock = P.Filing_day });
  invalid "supplied families need a lookup" (fun () ->
    R.run { (input ms) with family_at = None; family_changes = None } sup);
  expect
    "CIK families need none"
    (R.run { (input ms) with family_at = None } base |> ignore;
     true)
;;

(* --- Dates are read strictly and compared as numbers ------------------------------------------------------- *)

let with_filing_date (m : R.manager) fd =
  { m with
    current =
      List.map
        (fun ((s : T.submission), rows) ->
           let s = { s with filing_date = fd } in
           s, List.map (fun (h : T.holding) -> { h with sub = s }) rows)
        m.current
  }
;;

let test_dates () =
  let fatal name i =
    expect
      name
      (match R.run i base with
       | _ -> false
       | exception T.Fatal _ -> true)
  in
  let m = mgr ~cik:40 ~day:3 (filler 40) in
  fatal "a protected filing date" (input [ with_filing_date m "2026-11-01" ]);
  (* An impossible date is no date: never refused for itself, even if a rolling reader would land in the window,
     but still refused when its availability reaches the window. *)
  let near =
    R.run
      (input
         [ with_filing_date
             (mgr ~cik:44 ~day:3 (pos x (Some "100") (Some "200") :: filler 44))
             "2026-10-32"
         ])
      base
  in
  expect
    "an impossible date near the window is set aside on both arms, not refused"
    (near.screen.eligible = 1
     && near.pairs_exclusions = 1
     && near.raw_unreadable_dates = 1);
  fatal
    "an impossible date with availability in the window"
    (input
       [ with_filing_date
           (mgr
              ~basis:T.Filing_date_proxy
              ~interval:(et "2025-04-03" 0, et "2026-11-01" 0)
              ~cik:43
              ~day:3
              (filler 43))
           "2026-10-32"
       ]);
  expect
    "the day before the window is read"
    ((R.run (input [ with_filing_date m "2026-10-31" ]) base).screen.eligible = 1);
  fatal
    "a filing no arm uses still counts"
    (input
       [ m
       ; { (mgr ~cik:41 ~day:3 (filler 41)) with
           prior =
             [ sub ~cik:41 ~period:prior_pe ~fd:"2026-11-02" (et "2025-02-10" 10), [] ]
         }
       ]);
  fatal
    "an availability reaching the window"
    (input
       [ mgr
           ~basis:T.Filing_date_proxy
           ~interval:(et "2025-04-03" 0, et "2026-11-01" 0)
           ~cik:42
           ~day:3
           (filler 42)
       ]);
  (* Manager 30 is raw up and adjusted unchanged (omitted), filed "2025-03-32". A reader that rolls it puts it on
     April 1, before the April 4 decision, and breaks the raw tie; read strictly it is not placed. *)
  let m30 =
    with_filing_date
      (mgr ~cik:30 ~day:1 (pos x (Some "100") (Some "125") :: filler ~cur:"1300" 30))
      "2025-03-32"
  in
  let s = R.run (input (tie_managers () @ [ m30 ])) { base with clock = P.Filing_day } in
  expect
    "an impossible filing date places no raw disclosure"
    (s.raw_unreadable_dates = 1
     &&
     match s.report.strata with
     | [ st ] -> st.b.abstain = 1 && st.events = 1
     | _ -> false);
  (* Thirteenf_pairs sets such a disclosure aside on either clock; so does the raw arm. *)
  let s = R.run (input (tie_managers () @ [ m30 ])) base in
  expect
    "nor on the known-at clock"
    (match s.report.strata with
     | [ st ] -> st.b.abstain = 1 && st.events = 1
     | _ -> false);
  fatal
    "a protected date in the data sets' spelling"
    (input [ with_filing_date m "01-NOV-2026" ])
;;

(* The ratio rule's down threshold is 9/10 of the median, not 10/11: with a median of 0.8, 0.725 is 0.90625 of
   it (between the two) and 0.72 is exactly 0.9. *)
let test_ratio_down () =
  let ratio = { base with change_rule = R.Ratio_to_median } in
  let one cur =
    input [ mgr ~cik:1 ~day:3 (pos x (Some "1000") (Some cur) :: filler ~cur:"800" 1) ]
  in
  let adj c i = (R.run i c).screen.adjusted in
  expect "0.725 / 0.8 is no decrease" (adj ratio (one "725") = (0, 0, 21));
  expect "exactly 9/10, strict" (adj ratio (one "720") = (0, 0, 21));
  expect
    "exactly 9/10, inclusive"
    (adj { ratio with boundary = R.Inclusive } (one "720") = (0, 1, 20));
  expect "excess rule: 0.725 - 0.8 is no decrease" (adj base (one "725") = (0, 0, 21));
  expect "excess rule: 0.69 - 0.8 is a decrease" (adj base (one "690") = (0, 1, 20))
;;

(* --- Clocks, strata and determinism ---------------------------------------------------------------------- *)

let test_strata () =
  (* Y's managers are proxy-dated: an interval, a separate stratum from X's received filings. *)
  let iv d = et (cur_day d) 0 - (7 * 86400), et (cur_day d) 23 in
  let ms =
    [ mgr ~cik:21 ~day:3 (pos x (Some "100") (Some "200") :: filler 21)
    ; mgr ~cik:24 ~day:4 (pos x (Some "100") (Some "200") :: filler 24)
    ; mgr
        ~basis:T.Filing_date_proxy
        ~interval:(iv 10)
        ~cik:26
        ~day:10
        (pos y (Some "100") (Some "200") :: filler 26)
    ; mgr
        ~basis:T.Filing_date_proxy
        ~interval:(iv 11)
        ~cik:27
        ~day:11
        (pos y (Some "100") (Some "200") :: filler 27)
    ]
  in
  let i = input ms in
  let k = R.run i base in
  expect "two strata under known-at" (List.length k.report.strata = 2);
  expect "no single total to compare" ((R.reproduces (published 2) k).r_decided = None);
  let f = R.run i { base with clock = P.Filing_day } in
  expect
    "one filing-day stratum"
    (List.map (fun (s : P.stratum) -> s.s_timing) f.report.strata = [ P.Filing_day_only ]);
  expect "filing-day events" (events f = 2);
  let j m = Yojson.Safe.to_string (R.step_to_json (R.run (input m) base)) in
  expect "manager order does not matter" (j ms = j (List.rev ms))
;;

let test_validation () =
  let m = mgr ~cik:40 ~day:3 (filler 40) in
  invalid "repeated CIK" (fun () -> R.run (input [ m; m ]) base);
  invalid "bad period end" (fun () ->
    R.run { (input [ m ]) with period_end = "2025-3-31" } base);
  invalid "filing of another CIK" (fun () ->
    R.run (input [ { m with cik = "0000000041" } ]) base);
  let late =
    { m with
      prior = List.map (fun ((s : T.submission), r) -> { s with period = pe }, r) m.prior
    }
  in
  invalid "prior period not before current" (fun () -> R.run (input [ late ]) base);
  let embargoed =
    { R.period_end = "2026-09-30"
    ; managers = []
    ; issuers = []
    ; family_at = None
    ; family_changes = None
    }
  in
  expect
    "a window reaching the protected period is refused"
    (match R.run embargoed base with
     | _ -> false
     | exception T.Fatal _ -> true)
;;

(* The conventions wave 23K opened, one planted case each. *)
let test_opened_dimensions () =
  let up ?(day = 1) ?(prior_at = et "2025-02-10" 10) cik =
    mgr ~cik ~day ~prior_at (pos x (Some "1000") (Some "2000") :: filler cik)
  in
  let two = [ up 1; up ~day:2 2 ] in
  let run ?dated_issuers ?(ms = two) c = R.run ?dated_issuers (input ms) c in
  let n (s : R.step) = List.length s.events in
  expect "opened: two increases make one decision" (n (run base) = 1);
  (* a substring title test keeps COM NEW, which the exact list drops *)
  let retitle title (m : R.manager) =
    { m with
      current =
        List.map
          (fun (s, rows) ->
             s, List.map (fun (h : T.holding) -> { h with class_title = title }) rows)
          m.current
    }
  in
  let com_new = List.map (retitle " com new ") two in
  let titled v = n (run ~ms:com_new { base with share_class = v }) in
  expect
    "opened: COM as a substring keeps COM NEW and the exact title does not"
    (titled (R.Sh_no_option_title_contains [ "com" ]) = 1
     && titled (R.Sh_no_option_titles [ "COM" ]) = 0
     && titled (R.Sh_no_option_title_contains [ "PFD" ]) = 0);
  (* entries and exits apart *)
  let enter cik = mgr ~cik ~day:cik (pos y None (Some "500") :: filler cik)
  and leave cik = mgr ~cik ~day:cik (pos z (Some "500") None :: filler cik) in
  let ms = [ enter 1; enter 2; leave 3; leave 4 ] in
  let issuers v =
    List.map
      (fun (e : P.event) -> e.issuer)
      (run ~ms { base with entries_exits = v }).events
  in
  expect
    "opened: entries alone, exits alone and both"
    (issuers R.Continuing_only = []
     && issuers R.Entries_only = [ "ISS-" ^ y ]
     && issuers R.Exits_only = [ "ISS-" ^ z ]
     && issuers R.Entries_exits = [ "ISS-" ^ y; "ISS-" ^ z ]);
  (* the prior report's own row bound *)
  let s = run { base with prior_rows = R.Prior_rows_at_most 20 } in
  expect
    "opened: a prior report over the bound leaves with its own reason"
    (List.assoc R.Prior_rows_out_of_bounds s.screen.excluded = 2 && n s = 0);
  expect
    "opened: at the bound it stays"
    (n (run { base with prior_rows = R.Prior_rows_at_most 21 }) = 1);
  (* a verbatim repeat doubles a position only when rows are separate lots *)
  let repeat (m : R.manager) =
    { m with
      current =
        List.map
          (fun (s, rows) ->
             ( s
             , List.concat_map
                 (fun (h : T.holding) ->
                    if h.cusip = y
                    then [ h; { h with row_sk = "9"; line = 9 } ]
                    else [ h ])
                 rows ))
          m.current
    }
  in
  let flat cik =
    repeat (mgr ~cik ~day:cik (pos y (Some "1000") (Some "1000") :: filler cik))
  in
  let ms = [ flat 1; flat 2 ] in
  expect
    "opened: a row reported twice reads as buying only when summed as filed"
    (n (run ~ms base) = 1 && n (run ~ms { base with duplicate_rows = R.Count_once }) = 0);
  (* two originals on one date *)
  let twice =
    match up 1 with
    | { current = [ (s, rows) ]; _ } as m ->
      { m with current = [ s, rows; { s with accession = "0009999999-25-999999" }, [] ] }
    | m -> m
  in
  let ms = [ twice; up ~day:2 2 ] in
  let by_date = { base with original_choice = R.Filing_date_then_accession } in
  expect
    "opened: originals in no certain order exclude the filer, or the lower accession is \
     read"
    (n (run ~ms base) = 0 && n (run ~ms by_date) = 1);
  expect
    "opened: under date order a later original never replaces the first"
    (match R.screen_managers by_date [ twice ] with
     | [ { result = Ok (s, _); _ } ] -> s.accession <> "0009999999-25-999999"
     | _ -> false);
  (* Dates order the reports, but one received after the decision cannot be part of it. *)
  let shift by ((s : T.submission), rows) =
    ( { s with
        availability =
          { s.availability with lo = s.availability.lo + by; hi = s.availability.hi + by }
      }
    , rows )
  in
  let late (m : R.manager) = { m with prior = List.map (shift (400 * 86400)) m.prior } in
  let unseen = [ late (up 1); late (up ~day:2 2) ] in
  expect
    "opened: date order cannot use a prior report received after the current one"
    (excluded (run ~ms:unseen by_date) R.Prior_not_yet_known = 2);
  expect
    "opened: the filing-day clock takes the dates as they stand"
    (n (run ~ms:unseen { by_date with clock = P.Filing_day }) = 1);
  (* Dated before the report on file and received after the decision that used it. *)
  let replaced =
    match up 1 with
    | { current = [ (s, rows) ]; _ } as m ->
      let known = { (up 1) with current = [ s, rows ] } in
      let late = shift (30 * 86400) ({ s with filing_date = "2025-04-01" }, rows) in
      ( known
      , { m with
          current =
            [ s, rows; { (fst late) with accession = "0000000001-25-000001" }, [] ]
        } )
    | m -> m, m
  in
  let seen (s : R.step) =
    List.map (fun (e : P.event) -> e.issuer, e.decided_at, e.side) s.events
  in
  let before = run ~ms:[ fst replaced; up ~day:2 2 ] by_date
  and after = run ~ms:[ snd replaced; up ~day:2 2 ] by_date in
  expect
    "retroactive: an earlier-dated original received later leaves the decision in place"
    (seen before <> [] && seen before = seen after);
  let prior_twice (m : R.manager) =
    match m.prior with
    | [ ((s : T.submission), rows) ] ->
      let late, _ =
        shift
          (100 * 86400)
          ({ s with accession = "0000000001-25-000002"; filing_date = "2025-02-01" }, rows)
      in
      { m with prior = [ s, rows; late, [] ] }
    | _ -> m
  in
  let p1 = up 1 in
  expect
    "retroactive: so does an earlier-dated prior report received later"
    (let before = run ~ms:[ p1; up ~day:2 2 ] by_date
     and after = run ~ms:[ prior_twice p1; up ~day:2 2 ] by_date in
     seen before <> [] && seen before = seen after)
;;

(* Whatever is received after an instant, decisions up to it are those of a world without it. Random filers with
   up to three originals a period, dates in no relation to the order of receipt, and unresolved intervals. *)
let differing ~intervals convention =
  let rng = Random.State.make [| 20250630 |] in
  let int n = Random.State.int rng n in
  let world () =
    List.init 6 (fun k ->
      let cik = k + 1 in
      let report period start =
        List.init
          (1 + int 3)
          (fun _ ->
             let at = et start (int 20) + (86400 * int 25) in
             let interval =
               if intervals && int 3 = 0 then Some (at - (86400 * int 4), at) else None
             in
             let fd = Printf.sprintf "%s-%02d" (String.sub start 0 7) (1 + int 25) in
             let s = sub ?interval ~cik ~period ~fd at in
             let shares () = [| "500"; "1000"; "2000" |].(int 3) in
             ( s
             , List.map
                 (row s)
                 ([ x, shares (); y, shares (); z, shares () ]
                  @ List.init 20 (fun i -> Printf.sprintf "F%04d%03d" cik i, "1000")) ))
      in
      { R.cik = Printf.sprintf "%010d" cik
      ; prior = report prior_pe "2025-03-20"
      ; current = report pe "2025-04-01"
      })
  in
  let decisions ms =
    List.map
      (fun (e : P.event) -> e.issuer, e.decided_at, e.side, e.managers)
      (R.run (input ms) convention).events
  in
  let compared = ref 0
  and bad = ref 0 in
  for _ = 1 to 800 do
    let ms = world () in
    let all = decisions ms in
    let cut = et "2025-04-04" 0 + (86400 * int 20) in
    let known =
      let keep = List.filter (fun ((s : T.submission), _) -> s.availability.hi <= cut) in
      List.filter_map
        (fun (m : R.manager) ->
           match keep m.current with
           | [] -> None
           | current -> Some { m with current; prior = keep m.prior })
        ms
    in
    let upto = List.filter (fun (_, at, _, _) -> at <= cut) in
    compared := !compared + List.length (upto all);
    if upto all <> upto (decisions known) then incr bad
  done;
  !compared, !bad
;;

let test_no_later_filing_moves_a_decision () =
  let never name (compared, bad) =
    Printf.printf "     %d decisions in 800 worlds, %d worlds differ\n" compared bad;
    expect name (bad = 0 && compared > 200)
  in
  let by_date = { base with original_choice = R.Filing_date_then_accession } in
  never
    "retroactive: under date order on the known-at clock no later filing moves a decision"
    (differing ~intervals:true by_date);
  never
    "retroactive: nor with the prior report as known"
    (differing ~intervals:false { by_date with prior_baseline = R.Prior_as_known });
  never
    "retroactive: nor under certain order when every time of receipt is known"
    (differing ~intervals:false base);
  (* Stated in the wiki, not hidden: doubt about the order removes the filer, also doubt that arrives later. *)
  let _, bad = differing ~intervals:true base in
  expect
    "retroactive: certain order with unresolved times can still withdraw a decision"
    (bad > 0)
;;

(* A notice names who reports for the filer. It holds no positions, so it is not the filer's original report. *)
let test_notice_is_not_the_original () =
  let with_notice (m : R.manager) =
    match m.current with
    | [ (s, rows) ] ->
      let notice =
        { s with
          accession = "0009999999-25-888888"
        ; submission_type = "13F-NT"
        ; report_type = T.Notice
        ; availability =
            { s.availability with
              lo = s.availability.lo - 3600
            ; hi = s.availability.hi - 3600
            }
        }
      in
      { m with current = [ notice, []; s, rows ] }
    | _ -> m
  in
  let m k = mgr ~cik:k ~day:k (pos x (Some "1000") (Some "2000") :: filler k) in
  let s = R.run (input [ with_notice (m 1); m 2 ]) base in
  expect
    "notice: an earlier notice does not displace the holdings report"
    (s.screen.eligible = 2 && List.length s.events = 1)
;;

(* On known_at, a vote late on the seventh Eastern day after a morning decision is inside the calendar window and
   outside 7 x 86,400 seconds. On filing_day both readings are the seven filing dates after the decision's. *)
let test_outcome_window () =
  let at cik date hour dir =
    let m = mgr ~cik ~day:1 (pos x (Some "1000") (Some dir) :: filler cik) in
    { m with
      current =
        List.map
          (fun ((s : T.submission), rows) ->
             let t = et date hour in
             let s =
               { s with
                 filing_date = date
               ; availability = { s.availability with lo = t; hi = t }
               }
             in
             s, List.map (fun (h : T.holding) -> { h with sub = s }) rows)
          m.current
    }
  in
  let world last =
    input [ at 1 "2025-04-02" 10 "2000"; at 2 "2025-04-02" 10 "2000"; last ]
  in
  let outcome c last =
    match (R.run (world last) c).events with
    | [ e ] -> Some e.outcome
    | _ -> None
  in
  let days = { base with outcome_window = R.Eastern_days } in
  let late = at 3 "2025-04-09" 16 "2000"
  and after = at 3 "2025-04-10" 9 "2000" in
  expect
    "window: 16:00 on the seventh day is in the calendar window only"
    (outcome base late = Some P.Zero && outcome days late = Some P.Positive);
  expect
    "window: the eighth day is in neither"
    (outcome base after = Some P.Zero && outcome days after = Some P.Zero);
  let fd c = { c with R.clock = P.Filing_day } in
  expect
    "window: on filing_day both read seven Eastern filing dates"
    (outcome (fd base) late = Some P.Positive
     && outcome (fd days) late = Some P.Positive
     && outcome (fd base) after = Some P.Zero
     && outcome (fd days) after = Some P.Zero)
;;

(* Red team, 99d4bcd7 (redteam_13f_test): a mapping with no known time let a merger learned later make an earlier
   decision, and a CUSIP given two issuers was settled by list order. *)
let test_issuer_mapping () =
  let up cik day c = mgr ~cik ~day (pos c (Some "1000") (Some "2000") :: filler cik) in
  let ms = [ up 1 3 x; up 2 4 y; up 3 20 x; up 4 21 y ] in
  let dated learned =
    let e c i t = { R.d_cusip = c; d_issuer = i; d_known_at = t } in
    [ e x "OLD-X" 0; e y "OLD-Y" 0; e x "NEW" learned; e y "NEW" learned ]
  in
  let bare ms = { (input ms) with issuers = [] } in
  let run learned = R.run ~dated_issuers:(dated learned) (bare ms) base in
  let day (e : P.event) = e.issuer, e.filing_day in
  expect
    "issuers: a merger known at the start joins the first two filings"
    (List.map day (run 1).events = [ "NEW", cur_day 4 ]);
  expect
    "issuers: learned on day 10, it joins only later filings"
    (List.map day (run (et (cur_day 10) 0)).events = [ "NEW", cur_day 21 ]);
  expect
    "issuers: a step says whether its mapping was dated"
    ((run 1).issuer_mapping = R.Dated_issuers
     && (R.run (input ms) base).issuer_mapping = R.Undated_issuers);
  let refused f =
    match f () with
    | (_ : R.step) -> false
    | exception Invalid_argument _ -> true
  in
  let twice = [ x, "A"; x, "B" ] in
  expect
    "issuers: a CUSIP with two issuers is refused in either order"
    (refused (fun () -> R.run { (input ms) with issuers = twice } base)
     && refused (fun () -> R.run { (input ms) with issuers = List.rev twice } base));
  expect
    "issuers: repeating one issuer is one entry"
    (not
       (refused (fun () -> R.run { (input ms) with issuers = [ x, "A"; x, "A" ] } base)));
  let clash =
    [ { R.d_cusip = x; d_issuer = "A"; d_known_at = 5 }
    ; { R.d_cusip = x; d_issuer = "B"; d_known_at = 5 }
    ]
  in
  expect
    "issuers: two issuers at one time, or both kinds of mapping, are refused"
    (refused (fun () -> R.run ~dated_issuers:clash (bare ms) base)
     && refused (fun () -> R.run ~dated_issuers:(dated 1) (input ms) base))
;;

let test_codes_round_trip () =
  let c =
    { base with
      share_class = R.Sh_no_option_title_contains [ "COM"; "ORD" ]
    ; prior_rows = R.Prior_rows_at_most 1000
    ; entries_exits = R.Exits_only
    ; outcome_window = R.Eastern_days
    }
  in
  expect
    "codes: every convention reads back"
    (R.convention_of_codes (R.codes c) = Ok c
     && R.convention_of_codes (List.rev (R.codes base)) = Ok base);
  let bad l = Result.is_error (R.convention_of_codes l) in
  expect
    "codes: a missing, repeated, unknown or misspelt dimension is refused"
    (bad (List.tl (R.codes c))
     && bad (List.hd (R.codes c) :: R.codes c)
     && bad (("value", "yes") :: R.codes c)
     && bad (List.map (fun (k, v) -> k, if k = "clock" then "wall" else v) (R.codes c)))
;;

let () =
  test_boundaries ();
  test_even_median ();
  test_eligibility ();
  test_prior_baseline ();
  test_tie_scoring ();
  test_below_threshold ();
  test_closest_is_wrong ();
  test_path ();
  test_later_filings ();
  test_raw_arm ();
  test_families_as_known ();
  test_dates ();
  test_ratio_down ();
  test_strata ();
  test_validation ();
  test_opened_dimensions ();
  test_no_later_filing_moves_a_decision ();
  test_notice_is_not_the_original ();
  test_outcome_window ();
  test_issuer_mapping ();
  test_codes_round_trip ();
  finish ()
;;

(* Thirteenf_pairs on synthetic fixtures only: invented accessions, CIKs, CUSIPs, issuers and families; no SEC
   data, no prices, nothing on or after the protected window. *)

open Support
module T = Thirteenf
module P = Thirteenf_pairs

let et date h = Result.get_ok (T.utc_of_eastern date h 0 0)
let day = 86400

(* The Filing_day clock's label for a date: its UTC midnight. Noon Eastern is the same UTC date. *)
let lbl date = et date 12 / day * day
let t0 = et "2025-02-10" 10
let acc_n = ref 0

let sub ?(amend = false) ?(basis = T.Local_receipt) ?interval ?(fd = "2025-02-14") ~cik at
  =
  incr acc_n;
  let lo, hi = Option.value interval ~default:(at, at) in
  { T.accession = Printf.sprintf "0009999999-25-%06d" !acc_n
  ; cik = Printf.sprintf "%010d" cik
  ; submission_type = (if amend then "13F-HR/A" else "13F-HR")
  ; period = "2024-12-31"
  ; filing_date = fd
  ; report_type = T.Holdings_report
  ; amendment =
      (if amend then T.Amendment { number = Some 1; kind = T.Restatement } else T.Original)
  ; file_number = ""
  ; crd = ""
  ; availability = { T.basis; lo; hi }
  ; edgar_accepted = (if basis = T.Edgar_acceptance then Some at else None)
  ; local_received = (if basis = T.Local_receipt then Some at else None)
  ; s_flags = []
  }
;;

let dis ?(cusip = "AAAAAAAA8") ?(issuer = Some "ISSUER-A") s direction =
  { P.sub = s; cusip; issuer; direction }
;;

(* One filing, several rows. *)
let filing ?amend ?basis ?interval ?fd ~cik at rows =
  let s = sub ?amend ?basis ?interval ?fd ~cik at in
  List.map (fun (cusip, issuer, dir) -> dis ~cusip ~issuer:(Some issuer) s dir) rows
;;

let one ?amend ?basis ?interval ?fd ?(issuer = "ISSUER-A") ~cik at dir =
  filing ?amend ?basis ?interval ?fd ~cik at [ "AAAAAAAA8", issuer, dir ]
;;

let cfg
      ?(clock = P.Known_at)
      ?(threshold = 2)
      ?(from = t0 - day)
      ?(until = t0 + (42 * day))
      ?(span = 7 * day)
      ()
  =
  { P.clock; threshold; decide_from = from; decide_until = until; outcome_span = span }
;;

(* CIK n is family "F<n>" unless overridden. *)
let fams ciks = List.map (fun n -> Printf.sprintf "%010d" n, Printf.sprintf "F%d" n) ciks

(* Every fixture is built twice: answering at each instant (exact for any lookup) and with [~family_changes:[]]
   (the snapshot never changes). The two must agree exactly; the count of disagreements is checked at the end. *)
let builds = ref 0
let disagreements = ref 0

let build ?(families = fams (List.init 50 succ)) c ds =
  let f = P.families_known_since ~known_at:min_int families in
  let exact = P.build c ~families:f (List.concat ds) in
  let fast = P.build ~family_changes:[] c ~families:f (List.concat ds) in
  incr builds;
  if exact <> fast then incr disagreements;
  exact
;;

let only (b : P.built) =
  match b.events with
  | [ e ] -> Some e
  | _ -> None
;;

let has f (e : P.event) = List.mem f e.e_flags

let fatal name f =
  expect
    name
    (match f () with
     | _ -> false
     | exception T.Fatal _ -> true)
;;

let invalid name f =
  expect
    name
    (match f () with
     | _ -> false
     | exception Invalid_argument _ -> true)
;;

let json_events (b : P.built) =
  List.map (fun e -> Yojson.Safe.to_string (P.event_to_json e)) b.events
;;

let () =
  (* --- The reported percentage that no shared denominator can produce. ------------------------------------ *)
  expect
    "54.77% is no count out of 1,111"
    (P.consistent_numerators ~percent:"54.77" ~denominator:1111 = []);
  expect
    "54.46% of 1,111 is 605"
    (P.consistent_numerators ~percent:"54.46" ~denominator:1111 = [ 605 ]);
  expect
    "58.18% of 1,143 is 665"
    (P.consistent_numerators ~percent:"58.18" ~denominator:1143 = [ 665 ]);
  expect
    "58.01% of 1,143 is 663"
    (P.consistent_numerators ~percent:"58.01" ~denominator:1143 = [ 663 ]);
  expect
    "54.77% fits 609 of 1,112"
    (P.consistent_numerators ~percent:"54.77" ~denominator:1112 = [ 609 ]);
  expect
    "neighbours of 1,111 round elsewhere"
    (P.percent 608 1111 = "54.73" && P.percent 609 1111 = "54.82");
  expect "percent 605/1111" (P.percent 605 1111 = "54.46");
  expect
    "percent half up"
    (P.percent 1 8 = "12.50" && P.percent 1 1600 = "0.06" && P.percent 1 3 = "33.33");
  expect "percent bounds" (P.percent 0 7 = "0.00" && P.percent 7 7 = "100.00");
  raises "percent refuses num > den" (fun () -> P.percent 2 1);
  raises "percent refuses den 0" (fun () -> P.percent 0 0);
  raises "malformed percent refused" (fun () ->
    P.consistent_numerators ~percent:"54,77" ~denominator:10);
  expect
    "every computed percent is consistent with its own count"
    (List.for_all
       (fun n ->
          List.for_all
            (fun m ->
               List.mem
                 m
                 (P.consistent_numerators ~percent:(P.percent m n) ~denominator:n))
            (List.init (n + 1) Fun.id))
       [ 1; 3; 7; 97; 1111 ]);
  (* --- Identical decisions for both arms: 1,111 synthetic issuers, one decision each. -------------------- *)
  let n = 1111 in
  let issuer i = Printf.sprintf "ISSUER-%04d" i in
  let ds =
    List.init n (fun i ->
      let at = t0 + (i * 60) in
      (* two families up at [at], one more up or down a day later (undisclosed at the decision) *)
      one ~issuer:(issuer i) ~cik:1 at P.Increase
      @ one ~issuer:(issuer i) ~cik:2 at P.Increase
      @ one
          ~issuer:(issuer i)
          ~cik:3
          (at + day)
          (if i mod 2 = 0 then P.Increase else P.Decrease))
  in
  let b = build (cfg ()) ds in
  expect "1,111 decisions" (List.length b.events = n);
  expect
    "all up, all received known-at"
    (List.for_all
       (fun (e : P.event) -> e.side = P.Up && e.timing = P.Received_known_at)
       b.events);
  let arm_a =
    List.mapi
      (fun i (e : P.event) ->
         ( e.issuer
         , if i < 605
           then if e.outcome = P.Positive then P.Predict_up else P.Predict_down
           else if e.outcome = P.Positive
           then P.Predict_down
           else P.Predict_up ))
      b.events
  in
  let arm_b = List.map (fun (e : P.event) -> e.issuer, P.Predict_up) b.events in
  (match
     P.pair
       b.events
       ~a:("adjusted", arm_a)
       ~b:("raw", ("ISSUER-EXTRA", P.Predict_up) :: arm_b)
   with
   | Error [ P.Unknown_event { arm = "raw"; issuer = "ISSUER-EXTRA" } ] ->
     expect "1,112th prediction refused" true
   | _ -> expect "1,112th prediction refused" false);
  (match P.pair b.events ~a:("adjusted", List.tl arm_a) ~b:("raw", arm_b) with
   | Error [ P.Missing { arm = "adjusted"; _ } ] ->
     expect "missing prediction refused" true
   | _ -> expect "missing prediction refused" false);
  (match P.pair b.events ~a:("adjusted", List.hd arm_a :: arm_a) ~b:("raw", arm_b) with
   | Error [ P.Duplicate { arm = "adjusted"; _ } ] ->
     expect "repeated prediction refused" true
   | _ -> expect "repeated prediction refused" false);
  raises "arms need distinct names" (fun () ->
    P.pair b.events ~a:("x", arm_a) ~b:("x", arm_b));
  (match P.pair b.events ~a:("adjusted", arm_a) ~b:("raw", arm_b) with
   | Ok { strata = [ s ]; _ } ->
     let decided = s.positive + s.negative in
     expect
       "one denominator for both arms"
       (decided = n
        && s.a.correct + s.a.wrong + s.a.abstain = decided
        && s.b.correct + s.b.wrong + s.b.abstain = decided);
     expect
       "arm a 605 of 1,111"
       (s.a.correct = 605 && P.percent s.a.correct decided = "54.46");
     expect "arm b scores the same events" (s.b.correct = s.positive);
     expect
       "concordance partitions the decided"
       (s.both_correct + s.a_only + s.b_only + s.neither = decided)
   | _ -> expect "paired report" false);
  (* --- Explicit zeros and abstentions. --------------------------------------------------------------------- *)
  let z =
    build
      (cfg ())
      [ one ~cik:1 t0 P.Increase
      ; one ~cik:2 t0 P.Increase
      ; one ~cik:3 (t0 + day) P.Increase
      ; one ~cik:4 (t0 + day) P.Decrease
      ; one ~cik:5 (t0 + day) P.Unchanged
      ]
  in
  (match only z with
   | Some e ->
     expect "balanced outcome is Zero" (e.outcome = P.Zero);
     expect
       "outcome votes counted"
       (e.outcome_votes = { P.up = 1; down = 1; zero = 1; split = 0 })
   | None -> expect "zero event" false);
  let none_after =
    build (cfg ()) [ one ~cik:1 t0 P.Increase; one ~cik:2 t0 P.Increase ]
  in
  expect
    "no later disclosure is Zero, not dropped"
    (match only none_after with
     | Some e -> e.outcome = P.Zero
     | None -> false);
  (match
     P.pair
       z.events
       ~a:("a", [ "ISSUER-A", P.Predict_up ])
       ~b:("b", [ "ISSUER-A", P.Abstain ])
   with
   | Ok { strata = [ s ]; _ } ->
     expect
       "zero outcome scored apart"
       (s.zero = 1
        && s.positive + s.negative = 0
        && s.a_zero.z_up = 1
        && s.b_zero.z_abstain = 1)
   | _ -> expect "zero stratum" false);
  (match
     P.pair b.events ~a:("a", List.map (fun (i, _) -> i, P.Abstain) arm_a) ~b:("b", arm_b)
   with
   | Ok { strata = [ s ]; _ } ->
     expect
       "abstention stays in the denominator"
       (s.a.abstain = n && s.a.correct = 0 && s.b_only = s.b.correct)
   | _ -> expect "abstain stratum" false);
  let unch =
    build
      (cfg ())
      [ one ~cik:1 t0 P.Increase; one ~cik:2 t0 P.Unchanged; one ~cik:3 t0 P.Increase ]
  in
  expect
    "unchanged is a counted zero vote"
    (match only unch with
     | Some e -> e.breadth = { P.up = 2; down = 0; zero = 1; split = 0 }
     | None -> false);
  (* --- One first crossing. ------------------------------------------------------------------------------- *)
  let fc =
    build
      (cfg ())
      [ one ~cik:1 t0 P.Increase
      ; one ~cik:2 t0 P.Increase
      ; one ~cik:3 (t0 + day) P.Decrease
      ; one ~cik:4 (t0 + (2 * day)) P.Increase
      ]
  in
  (match fc.events with
   | [ e ] ->
     expect "first crossing kept" (e.decided_at = t0 && e.side = P.Up);
     expect "re-crossing flagged, not a second event" (has P.Later_crossing_suppressed e)
   | _ -> expect "one event per issuer" false);
  let stay =
    build
      (cfg ())
      [ one ~cik:1 t0 P.Increase
      ; one ~cik:2 t0 P.Increase
      ; one ~cik:3 (t0 + day) P.Increase
      ]
  in
  expect
    "staying above is no re-crossing"
    (match only stay with
     | Some e -> not (has P.Later_crossing_suppressed e)
     | None -> false);
  let early =
    build (cfg ~from:(t0 + day) ()) [ one ~cik:1 t0 P.Increase; one ~cik:2 t0 P.Increase ]
  in
  expect
    "crossing before the window is no decision"
    (early.events = [] && early.before_window = [ "ISSUER-A" ]);
  let never = build (cfg ()) [ one ~cik:1 t0 P.Increase; one ~cik:2 t0 P.Decrease ] in
  expect "no crossing listed" (never.events = [] && never.no_crossing = [ "ISSUER-A" ]);
  let late =
    build
      (cfg ~until:(t0 - 1) ~from:(t0 - day) ())
      [ one ~cik:1 t0 P.Increase; one ~cik:2 t0 P.Increase ]
  in
  expect
    "crossing after the window is no decision"
    (late.events = [] && late.no_crossing = [ "ISSUER-A" ]);
  (* --- Rows and CUSIPs never vote. ----------------------------------------------------------------------- *)
  let rows =
    build
      (cfg ())
      [ filing
          ~cik:1
          t0
          [ "AAAAAAAA8", "ISSUER-A", P.Increase
          ; "BBBBBBBB6", "ISSUER-A", P.Increase
          ; "CCCCCCCC4", "ISSUER-A", P.Increase
          ]
      ]
  in
  expect
    "three CUSIPs of one manager are one vote"
    (rows.events = [] && rows.no_crossing = [ "ISSUER-A" ]);
  let fam =
    build
      ~families:[ "0000000001", "F"; "0000000002", "F" ]
      (cfg ())
      [ one ~cik:1 t0 P.Increase; one ~cik:2 t0 P.Increase ]
  in
  expect "two managers of one family are one vote" (fam.events = []);
  let fam3 =
    build
      ~families:[ "0000000001", "F"; "0000000002", "F"; "0000000003", "G" ]
      (cfg ())
      [ one ~cik:1 t0 P.Increase; one ~cik:2 t0 P.Increase; one ~cik:3 t0 P.Increase ]
  in
  (match only fam3 with
   | Some e ->
     expect
       "two families, three managers"
       (e.breadth.up = 2 && e.managers = 3 && e.rows = 3 && e.cusips = 1)
   | None -> expect "family event" false);
  let split =
    build
      ~families:
        [ "0000000001", "F"; "0000000002", "F"; "0000000003", "G"; "0000000004", "H" ]
      (cfg ())
      [ one ~cik:1 t0 P.Increase
      ; one ~cik:2 t0 P.Decrease
      ; one ~cik:3 t0 P.Increase
      ; one ~cik:4 t0 P.Increase
      ]
  in
  (match only split with
   | Some e ->
     expect
       "family split counted, adds nothing"
       (e.breadth = { P.up = 2; down = 0; zero = 0; split = 1 } && has P.Family_split e)
   | None -> expect "split event" false);
  let mgr_split =
    build
      (cfg ())
      [ filing
          ~cik:1
          t0
          [ "AAAAAAAA8", "ISSUER-A", P.Increase; "BBBBBBBB6", "ISSUER-A", P.Decrease ]
      ; one ~cik:2 t0 P.Increase
      ]
  in
  expect "a manager's disagreeing CUSIPs split its vote" (mgr_split.events = []);
  (* --- Family labels. ------------------------------------------------------------------------------------ *)
  let lab =
    build
      ~families:
        [ "0000000001", "F1"
        ; "0000000002", "F2"
        ; "0000000003", "X"
        ; "0000000003", "Y"
        ; "0000000002", "F2"
        ]
      (cfg ())
      [ one ~cik:1 t0 P.Increase
      ; one ~cik:2 t0 P.Increase
      ; one ~cik:3 t0 P.Decrease
      ; one ~cik:9 t0 P.Decrease
      ; [ dis ~issuer:None (sub ~cik:1 t0) P.Increase ]
      ]
  in
  expect
    "label and mapping exclusions"
    (List.sort
       compare
       (List.map (fun (x : P.exclusion) -> P.reason_code x.reason) lab.exclusions)
     = [ "conflicting_family_label"; "unlabeled_manager"; "unmapped_cusip" ]);
  expect
    "a repeated identical label is one label"
    (match only lab with
     | Some e -> e.breadth.up = 2 && e.breadth.down = 0
     | None -> false);
  (* --- Amendments are never backdated. ------------------------------------------------------------------- *)
  let base =
    [ one ~cik:1 t0 P.Increase
    ; one ~cik:2 t0 P.Increase
    ; one ~cik:3 (t0 + day) P.Increase
    ]
  in
  let plain = build (cfg ()) base in
  let amended =
    build (cfg ()) (base @ [ one ~amend:true ~cik:1 (t0 + 3600) P.Decrease ])
  in
  (match only plain, only amended with
   | Some p, Some a ->
     expect "late amendment flagged" (has P.Late_amendment a);
     expect
       "late amendment changes nothing"
       (a.decided_at = p.decided_at
        && a.side = p.side
        && a.breadth = p.breadth
        && a.outcome = p.outcome)
   | _ -> expect "amendment events" false);
  let in_out = build (cfg ()) (base @ [ one ~amend:true ~cik:4 (t0 + day) P.Decrease ]) in
  (match only in_out with
   | Some e ->
     expect
       "amendment in the outcome window is not a vote"
       (has P.Amendment_in_outcome e && e.outcome_votes.down = 0 && e.outcome = P.Positive)
   | None -> expect "amendment in outcome" false);
  let before = build (cfg ()) (one ~amend:true ~cik:5 (t0 - 60) P.Decrease :: base) in
  (match only before with
   | Some e ->
     expect
       "amendment before the decision flagged, not counted"
       (has P.Amendment_before_decision e && e.breadth.down = 0)
   | None -> expect "amendment before" false);
  let amend_only =
    build
      (cfg ())
      [ one ~amend:true ~cik:1 t0 P.Increase; one ~amend:true ~cik:2 t0 P.Increase ]
  in
  expect "amendments alone make no decision" (amend_only.events = []);
  (* --- Clocks and strata. -------------------------------------------------------------------------------- *)
  let acc_ev =
    build
      (cfg ())
      [ one ~basis:T.Edgar_acceptance ~cik:1 t0 P.Increase; one ~cik:2 t0 P.Increase ]
  in
  expect
    "acceptance is not receipt"
    (match only acc_ev with
     | Some e -> e.timing = P.Acceptance_time
     | None -> false);
  let proxy = et "2025-02-06" 0, et "2025-02-13" 23 + 3599 in
  let iv =
    build
      (cfg ())
      [ one ~basis:T.Filing_date_proxy ~interval:proxy ~cik:1 (snd proxy) P.Increase
      ; one ~cik:2 (snd proxy) P.Increase
      ]
  in
  expect
    "filing-date proxy leaves timing unresolved"
    (match only iv with
     | Some e -> e.timing = P.Interval_unresolved && e.decided_at = snd proxy
     | None -> false);
  let possibly =
    build
      (cfg ())
      [ one ~cik:1 t0 P.Increase
      ; one ~cik:2 t0 P.Increase
      ; one
          ~basis:T.Filing_date_proxy
          ~interval:(t0 - day, t0 + day)
          ~cik:3
          (t0 + day)
          P.Decrease
      ]
  in
  (match only possibly with
   | Some e ->
     expect
       "possibly known at the decision: outcome uncertain"
       (e.outcome = P.Uncertain
        && has P.Possibly_disclosed_at_decision e
        && e.timing = P.Interval_unresolved)
   | None -> expect "possibly event" false);
  let straddle =
    build
      (cfg ())
      [ one ~cik:1 t0 P.Increase
      ; one ~cik:2 t0 P.Increase
      ; one
          ~basis:T.Filing_date_proxy
          ~interval:(t0 + (6 * day), t0 + (8 * day))
          ~cik:3
          (t0 + (8 * day))
          P.Decrease
      ]
  in
  (match only straddle with
   | Some e ->
     expect
       "straddling the window end: outcome uncertain"
       (e.outcome = P.Uncertain
        && has P.Outcome_boundary_uncertain e
        && e.timing = P.Received_known_at)
   | None -> expect "straddle event" false);
  let fd =
    build
      (cfg ~clock:P.Filing_day ())
      [ one
          ~fd:"2025-02-10"
          ~basis:T.Filing_date_proxy
          ~interval:proxy
          ~cik:1
          0
          P.Increase
      ; one ~fd:"2025-02-10" ~cik:2 t0 P.Increase
      ; one ~fd:"2025-02-11" ~cik:3 t0 P.Decrease
      ]
  in
  (match only fd with
   | Some e ->
     expect
       "filing-day clock is its own timing"
       (e.timing = P.Filing_day_only && e.decided_at = lbl "2025-02-10");
     expect "filing-day outcome by filing date" (e.outcome = P.Negative)
   | None -> expect "filing-day event" false);
  let mixed =
    { P.issuer = "ISSUER-B"
    ; decided_at = t0
    ; side = P.Up
    ; timing = P.Filing_day_only
    ; breadth = P.{ up = 2; down = 0; zero = 0; split = 0 }
    ; rows = 2
    ; cusips = 1
    ; managers = 2
    ; outcome = P.Positive
    ; outcome_votes = P.{ up = 1; down = 0; zero = 0; split = 0 }
    ; e_flags = []
    ; families = []
    ; filing_day = "2025-02-14"
    }
  in
  let evs =
    List.hd plain.events
    :: (List.hd iv.events |> fun e -> { e with P.issuer = "ISSUER-C" })
    :: [ mixed ]
  in
  let pr = List.map (fun (e : P.event) -> e.issuer, P.Predict_up) evs in
  (match P.pair evs ~a:("a", pr) ~b:("b", pr) with
   | Ok r ->
     expect
       "one stratum per timing, no total"
       (List.map (fun (s : P.stratum) -> s.s_timing) r.strata
        = [ P.Received_known_at; P.Interval_unresolved; P.Filing_day_only ]
        && List.for_all (fun (s : P.stratum) -> s.events = 1) r.strata);
     expect
       "report json has no total"
       (not (contains (Yojson.Safe.to_string (P.report_to_json r)) "total"))
   | Error _ -> expect "strata report" false);
  raises "repeated issuer in events refused" (fun () ->
    P.pair [ mixed; mixed ] ~a:("a", []) ~b:("b", []));
  (* --- Same instant: order of input does not matter. ----------------------------------------------------- *)
  let grp =
    [ one ~cik:1 t0 P.Increase
    ; one ~cik:2 t0 P.Decrease
    ; one ~cik:3 t0 P.Increase
    ; one ~cik:4 t0 P.Increase
    ; one ~cik:5 (t0 + day) P.Decrease
    ]
  in
  let fwd = build (cfg ()) grp
  and rev = build (cfg ()) (List.rev_map List.rev grp) in
  expect "input order does not change decisions" (json_events fwd = json_events rev);
  (match only fwd with
   | Some e ->
     expect
       "same-instant group applied whole"
       (has P.Same_instant_group e
        && e.breadth = { P.up = 3; down = 1; zero = 0; split = 0 })
   | None -> expect "group event" false);
  (* --- Review regressions. ------------------------------------------------------------------------------ *)
  let two_up = [ one ~cik:1 t0 P.Increase; one ~cik:2 t0 P.Increase ] in
  let g =
    fams [ 1; 2 ]
    @ [ "0000000003", "G"; "0000000004", "G"; "0000000005", "F"; "0000000006", "F" ]
  in
  let part =
    build
      ~families:g
      (cfg ())
      (two_up
       @ [ one ~cik:3 (t0 + day) P.Increase; one ~cik:4 (t0 + (30 * day)) P.Decrease ])
  in
  (match only part with
   | Some e ->
     expect
       "day +1 up, day +30 down: the in-window vote stands"
       (e.outcome = P.Positive
        && e.outcome_votes = { P.up = 1; down = 0; zero = 0; split = 0 })
   | None -> expect "partial event" false);
  let whole =
    build
      ~families:g
      (cfg ())
      (two_up
       @ [ one ~cik:3 (t0 + day) P.Increase; one ~cik:4 (t0 + (2 * day)) P.Increase ])
  in
  expect
    "a family wholly in the window counts once"
    (match only whole with
     | Some e -> e.outcome = P.Positive && e.outcome_votes.up = 1
     | None -> false);
  let amended_family =
    build
      ~families:g
      (cfg ())
      (two_up
       @ [ one ~amend:true ~cik:5 (t0 - 60) P.Increase; one ~cik:6 (t0 + day) P.Decrease ]
      )
  in
  expect
    "a family seen through an amendment is not undisclosed"
    (match only amended_family with
     | Some e -> e.outcome = P.Zero && has P.Amendment_before_decision e
     | None -> false);
  let amended_interval =
    build
      ~families:g
      (cfg ())
      (two_up
       @ [ one
             ~amend:true
             ~basis:T.Filing_date_proxy
             ~interval:(t0 - day, t0 + day)
             ~cik:5
             (t0 + day)
             P.Increase
         ; one ~cik:6 (t0 + (2 * day)) P.Decrease
         ])
  in
  expect
    "an amendment possibly known at the decision is flagged and its family left out"
    (match only amended_interval with
     | Some e -> e.outcome = P.Zero && has P.Amendment_before_decision e
     | None -> false);
  let flip =
    build
      (cfg ())
      (two_up @ List.map (fun c -> one ~cik:c (t0 + day) P.Decrease) [ 3; 4; 5; 6 ])
  in
  expect
    "flipping side at one instant is a later crossing"
    (match only flip with
     | Some e -> e.side = P.Up && has P.Later_crossing_suppressed e
     | None -> false);
  let mixed_input =
    [ [ dis ~issuer:None (sub ~cik:1 t0) P.Increase ]
    ; one ~cik:9 t0 P.Increase
    ; one ~cik:8 t0 P.Decrease
    ]
  in
  let fams_x = fams [ 1 ] in
  expect
    "exclusions independent of input order"
    ((build ~families:fams_x (cfg ()) mixed_input).exclusions
     = (build ~families:fams_x (cfg ()) (List.rev mixed_input)).exclusions);
  let multi =
    List.concat_map
      (fun i ->
         let issuer = Printf.sprintf "ISSUER-%d" i in
         [ one ~issuer ~cik:1 (t0 + (i * 60)) P.Increase
         ; one ~issuer ~cik:2 (t0 + (i * 60)) P.Increase
         ; one ~issuer ~cik:3 (t0 + day) (if i mod 2 = 0 then P.Increase else P.Decrease)
         ])
      [ 3; 1; 2 ]
  in
  expect
    "several issuers: input order does not change decisions"
    (json_events (build (cfg ()) multi)
     = json_events (build (cfg ()) (List.rev_map List.rev multi)));
  (* --- Round 3: future-mutation invariance. ------------------------------------------------------------- *)
  let decision_fields (e : P.event) =
    e.issuer, e.decided_at, e.side, e.timing, e.breadth, e.rows, e.cusips, e.managers
  in
  let outcome_fields (e : P.event) = e.issuer, e.outcome, e.outcome_votes in
  let fam_m = fams (List.init 30 succ) @ [ "0000000031", "F3"; "0000000032", "F4" ] in
  let base_m =
    List.concat_map
      (fun i ->
         let issuer = Printf.sprintf "ISSUER-M%d" i in
         let at = t0 + (i * 3600) in
         [ one ~issuer ~cik:1 at P.Increase
         ; one ~issuer ~cik:2 at P.Increase
         ; one ~issuer ~cik:3 (at + day) P.Decrease
         ; one ~issuer ~cik:4 (at + (2 * day)) P.Increase
         ; one ~issuer ~cik:5 (at + (3 * day)) P.Decrease
         ])
      [ 0; 1; 2 ]
  in
  let b0 = build ~families:fam_m (cfg ()) base_m in
  let tof issuer =
    (List.find (fun (e : P.event) -> e.issuer = issuer) b0.events).decided_at
  in
  (* Later filings: existing voters, undisclosed managers, a new family, a manager of a voting family, amendments,
     opposite directions, and intervals that start after the decision. *)
  let after_decision issuer t =
    [ one ~issuer ~cik:1 (t + 1) P.Decrease
    ; one ~issuer ~cik:31 (t + 2) P.Decrease
    ; one ~issuer ~cik:20 (t + day) P.Decrease
    ; one ~issuer ~cik:21 (t + day) P.Decrease
    ; one ~amend:true ~issuer ~cik:2 (t + 60) P.Decrease
    ; one
        ~basis:T.Filing_date_proxy
        ~interval:(t + 1, t + (9 * day))
        ~issuer
        ~cik:22
        (t + (9 * day))
        P.Decrease
    ]
  in
  let after_window issuer t =
    let w = t + (7 * day) in
    [ one ~issuer ~cik:3 (w + 1) P.Increase
    ; one ~issuer ~cik:32 (w + 1) P.Decrease
    ; one ~issuer ~cik:23 (w + (30 * day)) P.Decrease
    ; one ~amend:true ~issuer ~cik:4 (w + day) P.Decrease
    ; one
        ~basis:T.Filing_date_proxy
        ~interval:(w + 1, w + (8 * day))
        ~issuer
        ~cik:24
        (w + (8 * day))
        P.Decrease
    ]
  in
  let mutate f =
    List.concat_map (fun (e : P.event) -> f e.issuer (tof e.issuer)) b0.events
  in
  let b1 = build ~families:fam_m (cfg ()) (base_m @ mutate after_decision) in
  let b2 = build ~families:fam_m (cfg ()) (base_m @ mutate after_window) in
  expect "three base decisions" (List.length b0.events = 3);
  expect
    "filings unknown at the decision change no decision field"
    (List.map decision_fields b1.events = List.map decision_fields b0.events);
  expect
    "filings after the window change no decision or outcome field"
    (List.map decision_fields b2.events = List.map decision_fields b0.events
     && List.map outcome_fields b2.events = List.map outcome_fields b0.events);
  expect
    "each later filing alone leaves the decision unchanged"
    (List.for_all
       (fun extra ->
          List.map
            decision_fields
            (build ~families:fam_m (cfg ()) (base_m @ [ extra ])).events
          = List.map decision_fields b0.events)
       (mutate after_decision @ mutate after_window));
  (* --- Round 3: boundaries. ------------------------------------------------------------------------------ *)
  let w = t0 + (7 * day) in
  let with_ extra = only (build (cfg ()) (two_up @ extra)) in
  let outcome_of extra = Option.map (fun (e : P.event) -> e.outcome) (with_ extra) in
  expect
    "a point at t + span counts"
    (outcome_of [ one ~cik:3 w P.Decrease ] = Some P.Negative);
  expect
    "a point at t + span + 1 is not read"
    (outcome_of [ one ~cik:3 (w + 1) P.Decrease ] = Some P.Zero);
  expect
    "an interval ending exactly at t + span counts"
    (outcome_of
       [ one ~basis:T.Filing_date_proxy ~interval:(t0 + 1, w) ~cik:3 w P.Decrease ]
     = Some P.Negative);
  expect
    "an interval from t + span straddles: uncertain"
    (outcome_of
       [ one ~basis:T.Filing_date_proxy ~interval:(w, w + 10) ~cik:3 (w + 10) P.Decrease ]
     = Some P.Uncertain);
  expect
    "an interval from t + span + 1 is not read"
    (outcome_of
       [ one
           ~basis:T.Filing_date_proxy
           ~interval:(w + 1, w + 10)
           ~cik:3
           (w + 10)
           P.Decrease
       ]
     = Some P.Zero);
  expect
    "an interval starting at t is possibly known: uncertain"
    (match
       with_
         [ one
             ~basis:T.Filing_date_proxy
             ~interval:(t0, t0 + 10)
             ~cik:3
             (t0 + 10)
             P.Decrease
         ]
     with
     | Some e -> e.outcome = P.Uncertain && has P.Possibly_disclosed_at_decision e
     | None -> false);
  expect
    "an interval ending exactly at t is known at t"
    (match
       only
         (build
            (cfg ())
            [ one ~cik:1 t0 P.Increase
            ; one ~basis:T.Filing_date_proxy ~interval:(t0 - 10, t0) ~cik:2 t0 P.Increase
            ])
     with
     | Some e -> e.decided_at = t0 && e.breadth.up = 2 && e.timing = P.Interval_unresolved
     | None -> false);
  expect
    "a later filing by an in-window family's other manager does not erase the vote"
    (match
       only
         (build
            ~families:g
            (cfg ())
            (two_up @ [ one ~cik:3 (t0 + day) P.Increase; one ~cik:4 (w + 1) P.Decrease ]))
     with
     | Some e -> e.outcome = P.Positive
     | None -> false);
  expect
    "a family split inside the window stays a counted split"
    (match
       only
         (build
            ~families:g
            (cfg ())
            (two_up
             @ [ one ~cik:3 (t0 + day) P.Increase
               ; one ~cik:4 (t0 + (2 * day)) P.Decrease
               ]))
     with
     | Some e -> e.outcome = P.Zero && e.outcome_votes.split = 1
     | None -> false);
  (* --- Round 3: calendar and daylight saving. ------------------------------------------------------------ *)
  let fday ~from ~until ds =
    only (build (cfg ~clock:P.Filing_day ~from:(lbl from) ~until:(lbl until) ()) ds)
  in
  let fd_case decide later =
    fday
      ~from:decide
      ~until:decide
      [ one ~fd:decide ~cik:1 t0 P.Increase
      ; one ~fd:decide ~cik:2 t0 P.Increase
      ; one ~fd:later ~cik:3 t0 P.Decrease
      ]
  in
  expect
    "filing day is a date label"
    (match fd_case "2025-03-07" "2025-03-14" with
     | Some e -> T.iso_of_utc e.decided_at = "2025-03-07T00:00:00Z"
     | None -> false);
  expect
    "filing day: seventh calendar day across the spring change counts"
    (match fd_case "2025-03-07" "2025-03-14" with
     | Some e -> e.outcome = P.Negative
     | None -> false);
  expect
    "filing day: eighth calendar day across the spring change is not read"
    (match fd_case "2025-03-07" "2025-03-15" with
     | Some e -> e.outcome = P.Zero
     | None -> false);
  expect
    "filing day: seventh calendar day across the autumn change counts"
    (match fd_case "2025-10-31" "2025-11-07" with
     | Some e -> e.outcome = P.Negative
     | None -> false);
  expect
    "filing day: eighth calendar day across the autumn change is not read"
    (match fd_case "2025-10-31" "2025-11-08" with
     | Some e -> e.outcome = P.Zero
     | None -> false);
  expect
    "filing day: across a year end"
    (match fd_case "2025-12-29" "2026-01-05" with
     | Some e -> e.outcome = P.Negative
     | None -> false);
  let ka decide_h later =
    let td = et "2025-03-07" decide_h in
    only
      (build
         (cfg ~from:(td - 1) ~until:(td + 1) ())
         [ one ~cik:1 td P.Increase
         ; one ~cik:2 td P.Increase
         ; one ~cik:3 later P.Decrease
         ])
  in
  let td = et "2025-03-07" 10 in
  expect
    "known-at: elapsed seven days across the spring change counts"
    (match ka 10 (td + (7 * day)) with
     | Some e -> e.outcome = P.Negative
     | None -> false);
  expect
    "known-at: same wall-clock hour seven days later is one hour early, counts"
    (et "2025-03-14" 10 = td + (7 * day) - 3600
     &&
     match ka 10 (et "2025-03-14" 10) with
     | Some e -> e.outcome = P.Negative
     | None -> false);
  expect
    "known-at: one second past seven elapsed days is not read"
    (match ka 10 (td + (7 * day) + 1) with
     | Some e -> e.outcome = P.Zero
     | None -> false);
  (* --- Fractional tie credit could produce the reported figure: 608.5 of 1,111. -------------------------- *)
  expect "half credit: 1,217/2,222 prints 54.77" (P.percent 1217 2222 = "54.77");
  invalid "huge percent refused as invalid" (fun () ->
    P.consistent_numerators ~percent:"99999999999999999999.5" ~denominator:10);
  (* --- Families as known at each decision (leakage audit, PR 36). ----------------------------------------- *)
  (* Managers 1, 2 and 3 buy on 2025-02-10, 11 and 12 at 10:00 ET, threshold 2. A shared-discretion link between
     1 and 2, valid all along, is first known at [t_link]. *)
  let ta = et "2025-02-10" 10
  and tb = et "2025-02-11" 10
  and tc = et "2025-02-12" 10 in
  let pit_input =
    [ one ~cik:1 ta P.Increase; one ~cik:2 tb P.Increase; one ~cik:3 tc P.Increase ]
  in
  let cik n = Printf.sprintf "%010d" n in
  let linked ~t_link : P.families =
    fun ~known_at c ->
    if known_at >= t_link && (c = cik 1 || c = cik 2)
    then P.Family "F1+2"
    else P.Family ("F" ^ c)
  in
  let pit ?(c = cfg ()) families ds = P.build c ~families (List.concat ds) in
  let decided b = Option.map (fun (e : P.event) -> e.decided_at) (only b) in
  let after = pit (linked ~t_link:(et "2025-02-13" 10)) pit_input in
  expect
    "audit fixture: a link first known after the crossing leaves the 2025-02-11 decision"
    (decided after = Some tb);
  expect
    "audit fixture: same decision as with no link at all"
    (json_events after
     = json_events (pit (fun ~known_at:_ c -> P.Family ("F" ^ c)) pit_input));
  expect
    "audit fixture: a link known before 2025-02-11 merges 1 and 2, so the decision moves \
     to 2025-02-12"
    (decided (pit (linked ~t_link:(et "2025-02-11" 9)) pit_input) = Some tc);
  invalid
    "a snapshot taken at the period end is refused for the earlier decisions"
    (fun () ->
       P.build
         (cfg ())
         ~families:
           (P.families_known_since
              ~known_at:(et "2025-02-28" 0)
              [ cik 1, "F1"; cik 2, "F1"; cik 3, "F3" ])
         (List.concat pit_input));
  (* A lookup that rewrites every family after the decision (all one family) changes no decision or outcome
     field: only the later-crossing flag may read later family knowledge. *)
  let fields (b : P.built) =
    List.map
      (fun (e : P.event) ->
         ( e.decided_at
         , e.side
         , e.timing
         , e.breadth
         , e.rows
         , e.cusips
         , e.managers
         , e.outcome
         , e.outcome_votes
         , e.families
         , e.filing_day ))
      b.events
  in
  let outcome_input = pit_input @ [ one ~cik:4 (tb + day) P.Decrease ] in
  let honest : P.families = fun ~known_at:_ c -> P.Family ("F" ^ c) in
  let rewritten : P.families =
    fun ~known_at c -> if known_at > tb then P.Family "ALL" else P.Family ("F" ^ c)
  in
  expect
    "family knowledge after the decision changes no decision or outcome field"
    (fields (pit rewritten outcome_input) = fields (pit honest outcome_input)
     && fields (pit honest outcome_input) <> []);
  (* The outcome uses families as known at the decision: a link between manager 4 (outcome window) and voter 1
     learned after the decision leaves 4 an independent outcome vote; one known before makes 4's family a voter. *)
  let link14 ~t_link : P.families =
    fun ~known_at c ->
    if known_at >= t_link && (c = cik 1 || c = cik 4)
    then P.Family "F1+4"
    else P.Family ("F" ^ c)
  in
  let two_up = [ one ~cik:1 ta P.Increase; one ~cik:2 tb P.Increase ] in
  let with4 = two_up @ [ one ~cik:4 (tb + day) P.Decrease ] in
  expect
    "outcome: a link learned in the window leaves the outcome vote"
    (match only (pit (link14 ~t_link:(tb + (2 * day))) with4) with
     | Some e -> e.outcome = P.Negative && e.outcome_votes.down = 1
     | None -> false);
  expect
    "outcome: a link known before the decision makes the family a voter, not an outcome \
     vote"
    (match only (pit (link14 ~t_link:(ta - day)) with4) with
     | Some e ->
       e.outcome = P.Zero && e.outcome_votes = { P.up = 0; down = 0; zero = 0; split = 0 }
     | None -> false);
  (* A filer without a family at first gets one later: it does not vote while unlabeled, and its exclusion
     records the first instant the build needed its family. *)
  let late_label : P.families =
    fun ~known_at c ->
    if c = cik 2 && known_at < tc then P.Unlabeled else P.Family ("F" ^ c)
  in
  let ll = pit late_label pit_input in
  expect
    "unlabeled until 2025-02-12: manager 2 counts only once its family is known"
    (decided ll = Some tc
     &&
     match only ll with
     | Some e -> e.breadth.up = 3
     | None -> false);
  expect
    "its exclusion is dated at the first instant it was needed"
    (match ll.exclusions with
     | [ x ] -> x.reason = P.Unlabeled_manager && x.x_at = Some tb && x.x_cik = cik 2
     | _ -> false);
  expect
    "mapping exclusions carry no instant"
    (List.for_all
       (fun (x : P.exclusion) -> x.x_at = None)
       (build (cfg ()) [ [ dis ~issuer:None (sub ~cik:1 t0) P.Increase ] ]).exclusions);
  (* Family-change instants between filings take effect at the next filing instant. *)
  let split_late : P.families =
    fun ~known_at c ->
    if (c = cik 1 || c = cik 2) && known_at < tb + 3600
    then P.Family "F1+2"
    else P.Family ("F" ^ c)
  in
  expect
    "a split known between filings takes effect at the next filing"
    (decided (pit split_late pit_input) = Some tc);
  invalid "families_known_since refuses an earlier instant" (fun () ->
    (P.families_known_since ~known_at:tb [ cik 1, "F1" ]) ~known_at:(tb - 1) (cik 1));
  expect
    "families_known_since maps two labels to Conflicting and an absent CIK to Unlabeled"
    (let f =
       P.families_known_since
         ~known_at:0
         [ cik 1, "A"; cik 1, "B"; cik 2, "C"; cik 2, "C" ]
     in
     f ~known_at:1 (cik 1) = P.Conflicting
     && f ~known_at:1 (cik 2) = P.Family "C"
     && f ~known_at:1 (cik 3) = P.Unlabeled);
  (* --- The families and filing day behind each decision (for PR 37 and PR 32). --------------------------- *)
  let fd_input =
    [ one ~fd:"2025-02-10" ~cik:1 ta P.Increase
    ; filing
        ~fd:"2025-02-11"
        ~cik:2
        tb
        [ "AAAAAAAA8", "ISSUER-A", P.Increase; "BBBBBBBB6", "ISSUER-A", P.Increase ]
    ; one ~fd:"2025-02-11" ~cik:5 tb P.Decrease
    ; one ~fd:"2025-02-11" ~cik:3 tb P.Increase
    ]
  in
  let fd_fams : P.families =
    fun ~known_at:_ c -> if c = cik 5 then P.Family ("F" ^ cik 1) else P.Family ("F" ^ c)
  in
  expect
    "event families: one entry per family, managers and rows as counted at the decision"
    (match only (pit ~c:(cfg ~threshold:1 ()) fd_fams fd_input) with
     | Some e ->
       e.decided_at = ta
       && e.families
          = [ { P.f_label = "F" ^ cik 1
              ; f_ciks = [ cik 1 ]
              ; f_rows = 1
              ; f_vote = P.Vote_up
              }
            ]
       && e.filing_day = "2025-02-10"
     | None -> false);
  expect
    "event families at a later crossing include a split family and the crossing filing's \
     day"
    (match only (pit fd_fams fd_input) with
     | Some e ->
       e.decided_at = tb
       && e.families
          = [ { P.f_label = "F" ^ cik 1
              ; f_ciks = [ cik 1; cik 5 ]
              ; f_rows = 2
              ; f_vote = P.Vote_split
              }
            ; { P.f_label = "F" ^ cik 2
              ; f_ciks = [ cik 2 ]
              ; f_rows = 2
              ; f_vote = P.Vote_up
              }
            ; { P.f_label = "F" ^ cik 3
              ; f_ciks = [ cik 3 ]
              ; f_rows = 1
              ; f_vote = P.Vote_up
              }
            ]
       && e.filing_day = "2025-02-11"
     | None -> false);
  expect
    "filing-day clock: the event's filing day is its own date"
    (match
       only
         (build
            (cfg
               ~clock:P.Filing_day
               ~from:(lbl "2025-02-01")
               ~until:(lbl "2025-03-01")
               ())
            [ one ~fd:"2025-02-12" ~cik:1 ta P.Increase
            ; one ~fd:"2025-02-13" ~cik:2 ta P.Increase
            ])
     with
     | Some e -> e.filing_day = "2025-02-13" && e.decided_at = lbl "2025-02-13"
     | None -> false);
  expect
    "event JSON carries families and filing day"
    (match json_events (pit fd_fams fd_input) with
     | [ j ] ->
       let has s = contains j s in
       has {|"filing_day":"2025-02-11"|} && has {|"vote":"split"|} && has {|"rows":2|}
     | _ -> false);
  (* --- Dates are read as real calendar days; percents above 100 have no count (numerics review, PR 39). --- *)
  let fdc =
    cfg
      ~clock:P.Filing_day
      ~threshold:1
      ~from:(lbl "2025-09-01")
      ~until:(lbl "2025-11-01")
      ()
  in
  let unconvertible (b : P.built) =
    b.events = []
    && List.exists
         (fun (x : P.exclusion) -> x.reason = P.Filing_day_unconvertible)
         b.exclusions
  in
  expect
    "D8: 2025-09-31 is excluded on the filing-day clock, never a 2025-10-01 decision"
    (unconvertible
       (build fdc [ one ~fd:"2025-09-31" ~cik:1 (et "2025-10-01" 10) P.Increase ]));
  expect
    "D8: 2025-09-31 is excluded on the known-at clock too"
    (unconvertible
       (build
          (cfg ~threshold:1 ~from:(et "2025-09-01" 0) ~until:(et "2025-10-30" 0) ())
          [ one ~fd:"2025-09-31" ~cik:1 (et "2025-10-01" 10) P.Increase ]));
  expect
    "D9: 2026-10-32 is excluded, never read as 2026-11-01"
    (unconvertible
       (build fdc [ one ~fd:"2026-10-32" ~cik:1 (et "2025-10-01" 10) P.Increase ]));
  expect
    "non-canonical spellings are excluded"
    (List.for_all
       (fun fd ->
          unconvertible (build fdc [ one ~fd ~cik:1 (et "2025-10-01" 10) P.Increase ]))
       [ "2025-9-30"; "2025-09-30 "; "30-SEP-2025"; "2025-02-29"; "" ]);
  expect
    "a leap day is a date"
    (match
       only
         (build
            (cfg
               ~clock:P.Filing_day
               ~threshold:1
               ~from:(lbl "2024-02-01")
               ~until:(lbl "2024-03-31")
               ())
            [ one ~fd:"2024-02-29" ~cik:1 t0 P.Increase ])
     with
     | Some e -> e.decided_at = lbl "2024-02-29" && e.filing_day = "2024-02-29"
     | None -> false);
  fatal "D9: a protected day in the data sets' spelling is refused" (fun () ->
    build (cfg ()) [ one ~fd:"01-NOV-2026" ~cik:1 t0 P.Increase ]);
  fatal "D9: 2026-12-01 is refused" (fun () ->
    build (cfg ()) [ one ~fd:"2026-12-01" ~cik:1 t0 P.Increase ]);
  expect
    "2026-10-31 is a date before the protected day, not refused"
    (match build (cfg ()) [ one ~fd:"2026-10-31" ~cik:1 t0 P.Increase ] with
     | _ -> true
     | exception T.Fatal _ -> false);
  expect
    "D11: 922337.203685478% of 5,000 has no count (no overflow)"
    (P.consistent_numerators ~percent:"922337.203685478" ~denominator:5000 = []);
  expect
    "D11: just above 100% has no count"
    (P.consistent_numerators ~percent:"100.01" ~denominator:10 = []
     && P.consistent_numerators ~percent:"100.000000001" ~denominator:3 = []);
  expect
    "100% is the whole count"
    (P.consistent_numerators ~percent:"100" ~denominator:10 = [ 10 ]
     && P.consistent_numerators ~percent:"100.000000000" ~denominator:7 = [ 7 ]);
  expect
    "999999.999999999% at the largest denominator is empty without overflow"
    (P.consistent_numerators ~percent:"999999.999999999" ~denominator:10_000_000 = []);
  invalid "denominator above ten million refused" (fun () ->
    P.consistent_numerators ~percent:"50" ~denominator:10_000_001);
  (* --- One issuer with many filers is not quadratic (perf review, PR 46). --------------------------------- *)
  let many n =
    List.init n (fun i -> one ~cik:(i + 1) (et "2025-02-03" 10 + (30 * i)) P.Increase)
  in
  let calls = ref 0 in
  let counting : P.families =
    fun ~known_at:_ c ->
    incr calls;
    P.Family c
  in
  let many_cfg =
    cfg ~threshold:2 ~from:(et "2025-02-01" 0) ~until:(et "2025-03-31" 0) ()
  in
  let big = 4000 in
  calls := 0;
  let b_fast =
    P.build ~family_changes:[] many_cfg ~families:counting (List.concat (many big))
  in
  expect
    "4,000 filers of one issuer: the decision is the second filing"
    (match only b_fast with
     | Some e ->
       e.decided_at = et "2025-02-03" 10 + 30
       && e.breadth.up = 2
       && not (has P.Later_crossing_suppressed e)
     | None -> false);
  expect
    (Printf.sprintf
       "4,000 filers: lookups grow linearly (%d asked, at most 3 per filing)"
       !calls)
    (!calls <= 3 * big);
  (* The exact path asks every known filing at every instant; on 300 filers both paths agree exactly. *)
  let small = List.concat (many 300) in
  calls := 0;
  let b_exact = P.build many_cfg ~families:counting small in
  let exact_calls = !calls in
  calls := 0;
  let b_small = P.build ~family_changes:[] many_cfg ~families:counting small in
  expect
    (Printf.sprintf
       "300 filers: same result, %d lookups exact vs %d with no changes"
       exact_calls
       !calls)
    (b_exact = b_small && exact_calls > 100 * !calls);
  (* A family change between filings: listing its instant gives the exact answer; answers are reused only
     within a stretch and never moved earlier. *)
  let tchange = tb + 3600 in
  expect
    "a listed change instant gives the same result as asking at every instant"
    (P.build
       ~family_changes:[ tchange ]
       (cfg ())
       ~families:split_late
       (List.concat pit_input)
     = pit split_late pit_input
     && P.build
          ~family_changes:[ et "2025-02-13" 10 ]
          (cfg ())
          ~families:(linked ~t_link:(et "2025-02-13" 10))
          (List.concat pit_input)
        = after
     && P.build
          ~family_changes:[ et "2025-02-11" 9 ]
          (cfg ())
          ~families:(linked ~t_link:(et "2025-02-11" 9))
          (List.concat pit_input)
        = pit (linked ~t_link:(et "2025-02-11" 9)) pit_input);
  expect
    "an unlisted change leaves the earlier answer in use: stale, never a later link"
    (decided
       (P.build
          ~family_changes:[]
          (cfg ())
          ~families:(linked ~t_link:(et "2025-02-11" 9))
          (List.concat pit_input))
     = Some tb);
  (* --- Refusals. ----------------------------------------------------------------------------------------- *)
  fatal "protected filing date refused" (fun () ->
    build (cfg ()) [ one ~fd:"2026-11-01" ~cik:1 t0 P.Increase ]);
  fatal "protected availability refused" (fun () ->
    build (cfg ()) [ one ~cik:1 (et "2026-11-03" 12) P.Increase ]);
  fatal "2026-10-31T12:00Z is 1 November in UTC+14: refused" (fun () ->
    build (cfg ()) [ one ~cik:1 (et "2026-10-31" 8) P.Increase ]);
  fatal "window reaching the protected window refused" (fun () ->
    build (cfg ~until:(et "2026-10-30" 0) ()) []);
  fatal "overflowing outcome span refused" (fun () -> build (cfg ~span:max_int ()) []);
  invalid "threshold below one refused" (fun () -> build (cfg ~threshold:0 ()) []);
  invalid "two periods refused" (fun () ->
    build
      (cfg ())
      [ one ~cik:1 t0 P.Increase
      ; [ dis { (sub ~cik:2 t0) with T.period = "2024-09-30" } P.Increase ]
      ]);
  expect
    (Printf.sprintf "both paths agree on every fixture (%d builds)" !builds)
    (!disagreements = 0 && !builds > 50);
  finish ()
;;

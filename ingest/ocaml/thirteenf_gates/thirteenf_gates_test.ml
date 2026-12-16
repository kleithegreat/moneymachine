(* Thirteenf_gates on synthetic fixtures only: invented issuers, families and day labels; no SEC data, no
   prices, nothing on or after the protected window. Floors are tested at the floor and one decision past it. *)

open Support
module T = Thirteenf
module P = Thirteenf_pairs
module G = Thirteenf_gates

let all =
  { G.decision_count = Some G.Count_decided
  ; tie_credit = Some G.No_credit
  ; family_rank = Some G.By_attributed_decisions
  ; busiest_day = Some G.By_decision_count
  ; removal = Some G.Each_and_jointly
  ; survival = Some G.At_registered_margin
  }
;;

(* --- Fixtures ------------------------------------------------------------------------------------------ *)

let next = ref 0

type spec =
  { count : int
  ; outcome : P.outcome
  ; a : P.prediction
  ; b : P.prediction
  ; timing : P.timing
  ; fams : int -> string list
  ; day : int -> string
  }

(* Fixture events carry their families and filing day, so windows leave [attribution] to the events.
   [count] events with one outcome and one prediction per arm. By default each event is its own family and the
   days cycle over 28 labels. [k] passed to [fams] and [day] counts within the group. *)
let g ?(timing = P.Received_known_at) ?fams ?day count outcome a b =
  let fams = Option.value fams ~default:(fun _ -> [ Printf.sprintf "S%d" !next ]) in
  let day =
    Option.value day ~default:(fun k -> Printf.sprintf "2025-03-%02d" (1 + (k mod 28)))
  in
  { count; outcome; a; b; timing; fams; day }
;;

let votes = { P.up = 0; down = 0; zero = 0; split = 0 }

let event i timing outcome fams day : P.event =
  { issuer = Printf.sprintf "ISSUER-%06d" i
  ; decided_at = 1_740_000_000 + i
  ; side = P.Up
  ; timing
  ; breadth = { votes with up = 2 }
  ; rows = 2
  ; cusips = 1
  ; managers = 2
  ; outcome
  ; outcome_votes = votes
  ; e_flags = []
  ; families =
      List.map
        (fun l -> { P.f_label = l; f_ciks = []; f_rows = 1; f_vote = P.Vote_up })
        (List.sort compare fams)
  ; filing_day = day
  }
;;

let window ?(label = "W1") ?(timing = P.Received_known_at) specs =
  let rows =
    List.concat_map
      (fun s ->
         List.init s.count (fun k ->
           incr next;
           let e = event !next s.timing s.outcome (s.fams k) (s.day k) in
           e, (e.issuer, s.a), (e.issuer, s.b)))
      specs
  in
  { G.label
  ; timing
  ; events = List.map (fun (e, _, _) -> e) rows
  ; baseline = "raw", List.map (fun (_, a, _) -> a) rows
  ; structural = "graph", List.map (fun (_, _, b) -> b) rows
  ; attribution = None
  }
;;

(* The same attribution, given explicitly. *)
let explicit (w : G.window) =
  List.map
    (fun (e : P.event) ->
       { G.a_issuer = e.issuer
       ; families = List.map (fun (f : P.family_vote) -> f.f_label) e.families
       ; day = e.filing_day
       })
    w.events
;;

let up = P.Predict_up
let down = P.Predict_down
let abstain = P.Abstain
let pos = P.Positive

let find ?window gate (r : G.report) =
  List.find (fun (x : G.gate) -> x.gate = gate && x.window = window) r.gates
;;

let run ?(c = all) ?n_eff ws = G.evaluate c ~n_eff ws
let status ?(window = "W1") gate r = (find ~window gate r).status
let value ?(window = "W1") gate r = (find ~window gate r).value
let margin ?(window = "W1") gate r = (find ~window gate r).margin
let neff v = Some { G.formula = "caller formula"; value = G.Pooled v }

(* Both arms right on [n] positive outcomes. *)
let agreed n = g n pos up up

(* --- Decisions (line 182) ------------------------------------------------------------------------------ *)

let () =
  let r = run [ window [ agreed 1150 ] ] in
  expect "1,150 decided decisions pass" (status G.Decisions r = G.Pass);
  expect "margin at the floor is zero" (margin G.Decisions r = Some "0");
  let r = run [ window [ agreed 1149 ] ] in
  expect "1,149 decided decisions fail" (status G.Decisions r = G.Fail);
  expect "margin one short is -1" (margin G.Decisions r = Some "-1");
  (* 1,148 decided, one zero outcome, one uncertain: each count convention reads a different number *)
  let w = window [ agreed 1148; g 1 P.Zero up up; g 1 P.Uncertain up up ] in
  let by dc = run ~c:{ all with decision_count = Some dc } [ w ] in
  expect
    "Count_events counts zero and uncertain"
    (value G.Decisions (by G.Count_events) = Some "1150");
  expect "Count_events passes" (status G.Decisions (by G.Count_events) = G.Pass);
  expect
    "Count_scored drops uncertain"
    (value G.Decisions (by G.Count_scored) = Some "1149");
  expect "Count_scored fails" (status G.Decisions (by G.Count_scored) = G.Fail);
  expect "Count_decided drops zero" (value G.Decisions (by G.Count_decided) = Some "1148");
  let r = run ~c:{ all with decision_count = None } [ w ] in
  expect "no count convention holds" (status G.Decisions r = G.Hold);
  expect "and names it" (List.mem "decision_count" r.unresolved_conventions);
  (* another timing's decisions never count toward the scored stratum *)
  let w =
    window
      ~timing:P.Interval_unresolved
      [ agreed 1150; g ~timing:P.Interval_unresolved 500 pos up up ]
  in
  let r = run [ w ] in
  expect "only the named stratum counts" (value G.Decisions r = Some "500")
;;

(* --- Improvement (line 183) ---------------------------------------------------------------------------- *)

let () =
  let w b_only =
    window [ g 50 pos up up; g b_only pos down up; g (50 - b_only) pos down down ]
  in
  let r = run [ w 3 ] in
  expect "exactly 3.00 points pass" (status G.Improvement r = G.Pass);
  expect "value 3.00" (value G.Improvement r = Some "3.00");
  expect "margin 0.00" (margin G.Improvement r = Some "0.00");
  let r = run [ w 2 ] in
  expect "one decision short fails" (status G.Improvement r = G.Fail);
  expect "margin -1.00" (margin G.Improvement r = Some "-1.00");
  (* 1,150 decided: 3 points is 34.5 decisions, so only tie credit can land exactly on the floor *)
  let w = window [ g 1115 pos up up; g 34 pos down up; g 1 pos down abstain ] in
  let nc = run [ w ] in
  let hc = run ~c:{ all with tie_credit = Some G.Half_credit } [ w ] in
  expect "no credit: 34/1150 is 2.96" (value G.Improvement nc = Some "2.96");
  expect "no credit fails" (status G.Improvement nc = G.Fail);
  expect "half credit: 34.5/1150 is exactly 3.00" (value G.Improvement hc = Some "3.00");
  expect "half credit passes at the floor" (status G.Improvement hc = G.Pass);
  let d = List.hd nc.diagnostics in
  expect
    "diagnostics show both credits whatever is chosen"
    (d.improvement_no_credit = Some "2.96" && d.improvement_half_credit = Some "3.00");
  let r = run [ window [ g 1132 pos up up; g 35 pos down up ] ] in
  expect
    "a hair below the floor shows -0.00 and fails"
    (value G.Improvement r = Some "3.00"
     && margin G.Improvement r = Some "-0.00"
     && status G.Improvement r = G.Fail);
  let r = run [ window [ g 1115 pos up up; g 35 pos down up ] ] in
  expect
    "35/1150 passes at 3.04"
    (status G.Improvement r = G.Pass && value G.Improvement r = Some "3.04");
  let r = run ~c:{ all with tie_credit = None } [ w ] in
  expect "no tie convention holds" (status G.Improvement r = G.Hold);
  (* zero outcomes are scored apart: they move neither arm's accuracy *)
  let r =
    run
      [ window
          [ g 50 pos up up; g 3 pos down up; g 47 pos down down; g 20 P.Zero down up ]
      ]
  in
  expect "zero outcomes leave the improvement" (value G.Improvement r = Some "3.00");
  let r = run [ window [ g 50 pos up up; g 3 pos up down; g 47 pos down down ] ] in
  expect "a worse structural arm is negative" (value G.Improvement r = Some "-3.00");
  expect "and its margin" (margin G.Improvement r = Some "-6.00");
  let r = run [ window [ g 10 P.Zero up up ] ] in
  expect "no decided outcome holds" (status G.Improvement r = G.Hold);
  expect
    "as an empty denominator"
    (List.exists
       (function
         | G.Empty_denominator _ -> true
         | _ -> false)
       (find ~window:"W1" G.Improvement r).reasons)
;;

(* --- Concentration (line 184) -------------------------------------------------------------------------- *)

(* 370 neutral decisions (10 a day, own families); 15 structural wins in five families F1..F5 (3 each); 15
   structural wins all on day "Y-day". 30/400 = 7.50; either removal alone leaves 15/385 = 3.90; both leave 0. *)
let concentrated ?(extra = []) () =
  window
    ([ g 370 pos up up ~day:(fun k -> Printf.sprintf "N-%02d" (k / 10))
     ; g
         15
         pos
         down
         up
         ~fams:(fun k -> [ Printf.sprintf "F%d" (1 + (k / 3)) ])
         ~day:(fun k -> Printf.sprintf "X-%d" k)
     ; g 15 pos down up ~day:(fun _ -> "Y-day")
     ]
     @ extra)
;;

let () =
  let w = concentrated () in
  let r = run [ w ] in
  let d = List.hd r.diagnostics in
  expect "full improvement 7.50" (value G.Improvement r = Some "7.50");
  expect "top families F1..F5" (d.top_families = [ "F1"; "F2"; "F3"; "F4"; "F5" ]);
  expect "not tied at the cutoff" (not d.families_tied_at_cutoff);
  expect "busiest day is Y-day" (d.busiest = Some "Y-day" && not d.busiest_tied);
  expect
    "each removal reported"
    (List.map
       (fun (x : G.removal_result) -> x.removed, x.dropped_events, x.improvement)
       d.removals
     = [ "families", 15, Some "3.90"
       ; "day", 15, Some "3.90"
       ; "families+day", 30, Some "0.00"
       ]);
  let by rm sv = run ~c:{ all with removal = Some rm; survival = Some sv } [ w ] in
  let sep = by G.Each_separately G.At_registered_margin in
  expect "each removal alone survives" (status G.Concentration sep = G.Pass);
  expect "worst removal is the value" (value G.Concentration sep = Some "3.90");
  expect "margin over 3 points" (margin G.Concentration sep = Some "0.90");
  expect
    "joint removal fails"
    (status G.Concentration (by G.Jointly G.At_registered_margin) = G.Fail);
  expect
    "each and jointly fails"
    (status G.Concentration (by G.Each_and_jointly G.At_registered_margin) = G.Fail);
  expect
    "zero is not a positive survival"
    (status G.Concentration (by G.Jointly G.Positive_improvement) = G.Fail);
  (* one more structural win on another day keeps a sliver after both removals *)
  let w2 = concentrated ~extra:[ g 1 pos down up ~day:(fun _ -> "Z-day") ] () in
  expect
    "positive survival passes on a sliver"
    (status
       G.Concentration
       (run
          ~c:{ all with removal = Some G.Jointly; survival = Some G.Positive_improvement }
          [ w2 ])
     = G.Pass);
  expect
    "the sliver still fails the 3-point survival"
    (status G.Concentration (run ~c:{ all with removal = Some G.Jointly } [ w2 ]) = G.Fail);
  (* a sixth family of three ties at the cutoff: flagged, broken by label *)
  let w3 =
    concentrated
      ~extra:[ g 3 pos up up ~fams:(fun _ -> [ "F6" ]) ~day:(fun _ -> "F6-day") ]
      ()
  in
  let d3 = List.hd (run [ w3 ]).diagnostics in
  expect "tie at the fifth family flagged" d3.families_tied_at_cutoff;
  expect "tie broken by label" (d3.top_families = [ "F1"; "F2"; "F3"; "F4"; "F5" ]);
  let r =
    run
      ~c:{ all with family_rank = Some (G.Ranked [ "F6"; "F1"; "F2"; "F3"; "F4"; "F5" ]) }
      [ w3 ]
  in
  expect
    "caller ranking takes its first five"
    ((List.hd r.diagnostics).top_families = [ "F6"; "F1"; "F2"; "F3"; "F4" ]);
  let r = run ~c:{ all with family_rank = Some (G.Ranked [ "F1"; "F1" ]) } [ w3 ] in
  expect "a repeated ranked family is invalid" (status G.Concentration r = G.Invalid);
  let r = run ~c:{ all with busiest_day = Some (G.Named_day "N-00") } [ w ] in
  expect "a named day is used" ((List.hd r.diagnostics).busiest = Some "N-00");
  (* a cutoff decided only by label order cannot pass or fail *)
  let is_tie (r : G.report) =
    List.exists
      (function
        | G.Tie _ -> true
        | _ -> false)
      (find ~window:"W1" G.Concentration r).reasons
  in
  let r = run [ w3 ] in
  expect "a tie at the fifth family holds" (status G.Concentration r = G.Hold && is_tie r);
  let r =
    run
      ~c:{ all with family_rank = Some (G.Ranked [ "F1"; "F2"; "F3"; "F4"; "F6" ]) }
      [ w3 ]
  in
  expect "a caller ranking resolves the tie" (status G.Concentration r <> G.Hold);
  let w5 = concentrated ~extra:[ g 15 pos up up ~day:(fun _ -> "Y2-day") ] () in
  let r = run ~c:{ all with removal = Some G.Each_separately } [ w5 ] in
  expect "a tie for the busiest day holds" (status G.Concentration r = G.Hold && is_tie r);
  let r =
    run
      ~c:
        { all with
          removal = Some G.Each_separately
        ; busiest_day = Some (G.Named_day "Y-day")
        }
      [ w5 ]
  in
  expect "a named day resolves it" (status G.Concentration r = G.Pass);
  (* labels the stratum never attributes cannot quietly remove nothing *)
  let r =
    run
      ~c:{ all with family_rank = Some (G.Ranked [ "F1"; "F2"; "F3"; "F4"; "typo" ]) }
      [ w ]
  in
  expect "an absent ranked family is invalid" (status G.Concentration r = G.Invalid);
  let r = run ~c:{ all with family_rank = Some (G.Ranked [ "F1"; "F2" ]) } [ w ] in
  expect
    "fewer than five ranked families is invalid"
    (status G.Concentration r = G.Invalid);
  let r = run ~c:{ all with busiest_day = Some (G.Named_day "nope") } [ w ] in
  expect "an absent named day is invalid" (status G.Concentration r = G.Invalid);
  let few = window [ g 4 pos down up ~fams:(fun k -> [ Printf.sprintf "Q%d" k ]) ] in
  let r =
    run ~c:{ all with family_rank = Some (G.Ranked [ "Q0"; "Q1"; "Q2"; "Q3" ]) } [ few ]
  in
  expect "four ranked of four families is enough" (status G.Concentration r <> G.Invalid);
  (* removing everything leaves nothing to measure *)
  let w4 = window [ g 20 pos down up ~fams:(fun _ -> [ "ONE" ]) ] in
  let r = run ~c:{ all with removal = Some G.Each_separately } [ w4 ] in
  expect "nothing left after removal holds" (status G.Concentration r = G.Hold);
  (* each unset convention the gate needs is named *)
  let r = run ~c:{ all with survival = None; busiest_day = None } [ w ] in
  expect "unset conventions hold the gate" (status G.Concentration r = G.Hold);
  expect
    "and are named"
    (List.mem "survival" r.unresolved_conventions
     && List.mem "busiest_day" r.unresolved_conventions);
  expect
    "the other gates still score"
    (status G.Decisions r = G.Fail && status G.Improvement r = G.Pass)
;;

(* --- Attribution problems touch the concentration gate only --------------------------------------------- *)

let () =
  let w = concentrated () in
  let given = explicit w in
  let r0 = run [ w ] in
  let r1 = run [ { w with attribution = Some given } ] in
  expect
    "explicit attribution equal to the events' changes nothing"
    (G.report_to_json r0 = G.report_to_json r1);
  (* a caller identity that merges two event labels across time *)
  let merged =
    List.map
      (fun (a : G.attribution) ->
         { a with families = List.map (fun f -> if f = "F2" then "F1" else f) a.families })
      given
  in
  let r = run [ { w with attribution = Some merged } ] in
  expect
    "explicit attribution overrides event labels"
    (match (List.hd r.diagnostics).top_families with
     | "F1" :: "F3" :: "F4" :: "F5" :: _ as top -> not (List.mem "F2" top)
     | _ -> false);
  let missing = { w with attribution = Some (List.tl given) } in
  let r = run [ missing ] in
  expect
    "missing attribution invalidates concentration"
    (status G.Concentration r = G.Invalid);
  expect "improvement still scored" (status G.Improvement r = G.Pass);
  let extra =
    { w with
      attribution = Some ({ G.a_issuer = "NOPE"; families = [ "X" ]; day = "d" } :: given)
    }
  in
  expect
    "unknown attributed issuer invalid"
    (status G.Concentration (run [ extra ]) = G.Invalid);
  let dup = { w with attribution = Some (List.hd given :: given) } in
  expect "repeated attribution invalid" (status G.Concentration (run [ dup ]) = G.Invalid);
  let empty_fams =
    { w with
      attribution =
        Some
          (match given with
           | a :: rest -> { a with families = [] } :: rest
           | [] -> [])
    }
  in
  expect
    "an empty family list invalid"
    (status G.Concentration (run [ empty_fams ]) = G.Invalid);
  (* an event outside the scored stratum needs no attribution *)
  let other = window [ g 1 pos up up ~timing:P.Acceptance_time; agreed 5 ] in
  let other =
    { other with
      attribution =
        Some
          (List.filter
             (fun a -> a.G.a_issuer <> (List.hd other.events).issuer)
             (explicit other))
    }
  in
  expect
    "other strata need no attribution"
    (status G.Concentration (run ~c:{ all with removal = Some G.Jointly } [ other ])
     <> G.Invalid)
;;

(* --- Planning N_eff (line 185) ------------------------------------------------------------------------- *)

let () =
  let w = window [ agreed 500 ] in
  let at v = run ?n_eff:(neff v) [ w ] in
  let s r = (find G.Planning_n_eff r).status in
  expect "450 passes" (s (at 450.) = G.Pass);
  expect "450 margin zero" ((find G.Planning_n_eff (at 450.)).margin = Some "0");
  expect "just below 450 fails" (s (at (Float.pred 450.)) = G.Fail);
  expect "NaN invalid" (s (at Float.nan) = G.Invalid);
  expect "infinity invalid" (s (at Float.infinity) = G.Invalid);
  expect "negative invalid" (s (at (-1.)) = G.Invalid);
  expect "negative zero invalid" (s (at (-0.)) = G.Invalid);
  expect "N_eff at the event count is accepted" (s (at 500.) = G.Pass);
  expect "N_eff above the event count is invalid" (s (at (Float.succ 500.)) = G.Invalid);
  let r = run ?n_eff:(Some { G.formula = " "; value = G.Pooled 500. }) [ w ] in
  expect "an empty formula is invalid" (s r = G.Invalid);
  let r = run [ w ] in
  expect "no N_eff holds" (s r = G.Hold);
  expect "and names it" (List.mem "planning N_eff" r.unresolved_conventions);
  let w2 = window ~label:"W2" [ agreed 500 ] in
  let per vs = run ?n_eff:(Some { G.formula = "f"; value = G.Per_window vs }) [ w; w2 ] in
  let r = per [ "W1", 451.; "W2", 449. ] in
  expect
    "per-window values gate each window"
    ((find ~window:"W1" G.Planning_n_eff r).status = G.Pass
     && (find ~window:"W2" G.Planning_n_eff r).status = G.Fail);
  expect "a missing window is invalid" (s (per [ "W1", 500. ]) = G.Invalid);
  expect
    "an unknown window is invalid"
    (s (per [ "W1", 500.; "W2", 500.; "W3", 500. ]) = G.Invalid);
  expect
    "a repeated window is invalid"
    (s (per [ "W1", 500.; "W1", 500.; "W2", 500. ]) = G.Invalid);
  expect
    "pooled N_eff may use every window's events"
    ((find G.Planning_n_eff (run ?n_eff:(neff 1000.) [ w; w2 ])).status = G.Pass)
;;

(* --- Precedence, windows and input problems ------------------------------------------------------------ *)

(* 1,150 decided with [b_only] structural wins: five families of two events and one busiest day (11 events), so
   neither removal set is tied; everything else is its own family, ten or fewer a day. *)
let passing ?(b_only = 35) label =
  window
    ~label
    [ g
        11
        pos
        up
        up
        ~fams:(fun k -> [ Printf.sprintf "P%d" (k / 2) ])
        ~day:(fun _ -> label ^ "-busy")
    ; g (1139 - b_only) pos up up ~day:(fun k -> Printf.sprintf "%s-%03d" label (k / 10))
    ; g b_only pos down up ~day:(fun k -> Printf.sprintf "%s-w%02d" label k)
    ]
;;

let () =
  let sv =
    { all with removal = Some G.Each_separately; survival = Some G.Positive_improvement }
  in
  let r = run ~c:sv ?n_eff:(neff 500.) [ passing "A"; passing "B" ] in
  expect "every gate passing summarises as pass" (r.summary = G.Pass);
  expect "nothing unresolved" (r.unresolved_conventions = []);
  let fail_b = passing ~b_only:34 "B" in
  let r = run ~c:sv ?n_eff:(neff 500.) [ passing "A"; fail_b ] in
  expect "each window must pass: one failure fails" (r.summary = G.Fail);
  let r = run ~c:sv [ passing "A"; fail_b ] in
  expect "hold outranks fail" (r.summary = G.Hold);
  let broken = passing "C" in
  let broken = { broken with structural = "graph", List.tl (snd broken.structural) } in
  let r = run ~c:sv [ passing "A"; fail_b; broken ] in
  expect "invalid outranks hold and fail" (r.summary = G.Invalid);
  expect
    "a missing prediction invalidates its window"
    (List.for_all
       (fun gid -> status ~window:"C" gid r = G.Invalid)
       [ G.Decisions; G.Improvement; G.Concentration ]);
  expect "other windows keep their results" (status ~window:"A" G.Improvement r = G.Pass);
  expect "invalid windows have no diagnostics" (List.length r.diagnostics = 2);
  let same = { (passing "D") with baseline = "graph", snd (passing "D").baseline } in
  expect
    "equal arm names invalid"
    (status ~window:"D" G.Decisions (run [ same ]) = G.Invalid);
  raises "no windows" (fun () -> run []);
  raises "repeated window label" (fun () -> run [ passing "A"; passing "A" ]);
  raises "empty window label" (fun () -> run [ passing "" ])
;;

(* --- Input order --------------------------------------------------------------------------------------- *)

let () =
  let w =
    concentrated ~extra:[ g 3 pos up up ~fams:(fun _ -> [ "F6" ]); g 5 P.Zero up down ] ()
  in
  let rev =
    { w with
      events = List.rev w.events
    ; baseline = fst w.baseline, List.rev (snd w.baseline)
    ; structural = fst w.structural, List.rev (snd w.structural)
    ; attribution = Option.map List.rev (Some (explicit w))
    }
  in
  let j w = Yojson.Safe.to_string (G.report_to_json (run ?n_eff:(neff 460.5) [ w ])) in
  expect "input order changes nothing" (j w = j rev)
;;

(* --- From Thirteenf_pairs.build ------------------------------------------------------------------------ *)

(* Two families cross the threshold for one issuer; a third family discloses up within the window. The built
   event feeds the gates unchanged. *)
let () =
  let et date h = Result.get_ok (T.utc_of_eastern date h 0 0) in
  let sub n at =
    { T.accession = Printf.sprintf "0009999998-25-%06d" n
    ; cik = Printf.sprintf "%010d" n
    ; submission_type = "13F-HR"
    ; period = "2024-12-31"
    ; filing_date = "2025-02-14"
    ; report_type = T.Holdings_report
    ; amendment = T.Original
    ; file_number = ""
    ; crd = ""
    ; availability = { T.basis = T.Local_receipt; lo = at; hi = at }
    ; edgar_accepted = None
    ; local_received = Some at
    ; s_flags = []
    }
  in
  let d n at =
    { P.sub = sub n at
    ; cusip = "BBBBBBBB1"
    ; issuer = Some "ISSUER-B"
    ; direction = P.Increase
    }
  in
  let t0 = et "2025-02-10" 10 in
  let cfg =
    { P.clock = P.Known_at
    ; threshold = 2
    ; decide_from = t0 - 86400
    ; decide_until = t0 + (42 * 86400)
    ; outcome_span = 7 * 86400
    }
  in
  let families =
    List.map (fun n -> Printf.sprintf "%010d" n, Printf.sprintf "F%d" n) [ 1; 2; 3 ]
  in
  let families = P.families_known_since ~known_at:(t0 - 86400) families in
  let input = [ d 1 t0; d 2 (t0 + 60); d 3 (t0 + 86400) ] in
  let built = P.build cfg ~families input in
  expect
    "a snapshot lookup needs no change instants"
    (P.build ~family_changes:[] cfg ~families input = built);
  (* The same disclosures through a family graph that joins managers 1 and 2 from t0 + 30, passing the graph's
     change instants to build: same events and same gate report as without them. *)
  let g =
    Thirteenf_family.build
      [ { Thirteenf_family.id = "s12"
        ; relation =
            Thirteenf_family.Shared_discretion
              { a = Printf.sprintf "%010d" 1; b = Printf.sprintf "%010d" 2 }
        ; valid_from = et "2024-01-02" 0
        ; valid_until = None
        ; known = { T.basis = T.Local_receipt; lo = t0 + 30; hi = t0 + 30 }
        ; source = "synthetic"
        }
      ]
  in
  let graph_families () = Thirteenf_family_pairs.families g in
  let plain = P.build cfg ~families:(graph_families ()) input in
  let swept =
    P.build
      ~family_changes:(Thirteenf_family_pairs.change_instants g)
      cfg
      ~families:(graph_families ())
      input
  in
  expect "graph change instants build the same events" (plain = swept);
  let report (b : P.built) =
    let w =
      { G.label = "G"
      ; timing = P.Received_known_at
      ; events = b.events
      ; baseline = "raw", List.map (fun (e : P.event) -> e.issuer, P.Predict_up) b.events
      ; structural =
          "graph", List.map (fun (e : P.event) -> e.issuer, P.Predict_up) b.events
      ; attribution = None
      }
    in
    Yojson.Safe.to_string
      (G.report_to_json (run ~c:{ all with removal = Some G.Each_separately } [ w ]))
  in
  expect "the graph build has an event" (plain.events <> []);
  expect "and the same gate report" (report plain = report swept);
  match built.events with
  | [ e ] ->
    let w =
      { G.label = "B"
      ; timing = e.timing
      ; events = built.events
      ; baseline = "raw", [ e.issuer, P.Predict_up ]
      ; structural = "graph", [ e.issuer, P.Predict_up ]
      ; attribution = None
      }
    in
    let r = run ~c:{ all with removal = Some G.Each_separately } [ w ] in
    expect "a built event is one decision" (status ~window:"B" G.Decisions r = G.Fail);
    expect "counted as one" (value ~window:"B" G.Decisions r = Some "1");
    expect "with no improvement" (value ~window:"B" G.Improvement r = Some "0.00");
    let d = List.hd r.diagnostics in
    expect "families come from the built event" (d.top_families = [ "F1"; "F2" ]);
    expect "the day is the crossing filing's date" (d.busiest = Some "2025-02-14")
  | _ -> expect "build yields one event" false
;;

let () = finish ()

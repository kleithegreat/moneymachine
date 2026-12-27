(* The predictor by hand, then the whole path from raw synthetic archives to gates: separation of the two stages,
   invariance to later filings, planted and empty markets. Invented filings only. *)

open Support
module T = Thirteenf
module D = Thirteenf_data
module G = Thirteenf_gates
module H = Thirteenf_harness
module P = Thirteenf_pairs
module R = Thirteenf_reconcile
module Rel = Thirteenf_relations
module V = Thirteenf_develop
module W = Thirteenf_world
module X = Thirteenf_predict

let et date h = Result.get_ok (T.utc_of_eastern date h 0 0)

(* --- The predictor ------------------------------------------------------------------------------------- *)

let report ?(at = et "2025-02-10" 9) ?(filed = "2025-02-10") filer votes =
  { X.filer
  ; report =
      { T.accession = "a-" ^ filer
      ; cik = filer
      ; submission_type = "13F-HR"
      ; period = "2024-12-31"
      ; filing_date = filed
      ; report_type = T.Holdings_report
      ; amendment = T.Original
      ; file_number = ""
      ; crd = ""
      ; availability = { T.basis = T.Local_receipt; lo = at; hi = at }
      ; edgar_accepted = None
      ; local_received = Some at
      ; s_flags = []
      }
  ; votes
  }
;;

let up = P.Increase
let down = P.Decrease
let freeze_at = et "2025-04-01" 0
let params = { X.min_shared = 2; shrink = 1; lag_slack = 0 }

(* F moved with A three times out of three and against B three times; L files on day 41, late. *)
let learn ?(params = params) ?(node_of = Option.some) ?(reports = []) () =
  X.learn
    params
    ~freeze_at
    ~node_of
    ~quarters:
      [ { X.period = "2024-12-31"
        ; reports =
            [ report "A" [ "p", up; "q", down; "r", up ]
            ; report "B" [ "p", down; "q", up; "r", down ]
            ; report ~filed:"2025-01-30" "F" [ "p", up; "q", down; "r", up; "x", down ]
            ; report ~filed:"2025-02-10" "L" [ "p", down; "q", up; "r", down ]
            ]
            @ reports
        }
      ]
    ~holdings:[ "A", [ "x" ]; "B", [ "x" ]; "F", [ "x" ]; "L", [ "x" ]; "N", [ "x" ] ]
;;

let view ?(lag_day = 25) ?(reported = []) known =
  { X.issuer = "x"
  ; lag_day
  ; known
  ; reported = (fun f -> List.mem_assoc f known || List.mem f reported)
  }
;;

let test_by_hand () =
  let g = learn () in
  (* 2024-12-31 to 2025-01-30 is 30 days, to 2025-02-10 is 41: at day 25 only F is due within seven days. *)
  let a = X.predict g X.full (view [ "A", up; "B", down ]) in
  (* each weight is (6 - 3) / (3 + 1) = 0.75 in size: 0.75 up from A, and B's down reversed is 0.75 up *)
  expect
    "graph: F follows A and opposes B, and only F is due"
    (a = { X.prediction = P.Predict_up; score = 1_000_000; candidates = 1; informed = 1 });
  let b = X.predict g X.full (view [ "A", down; "B", up ]) in
  expect "graph: the mirror image is the exact opposite" (b.score = -a.score);
  let late = X.predict g X.full (view ~lag_day:35 [ "A", up ]) in
  expect
    "graph: at day 35 the late filers B and L decide, and both oppose A"
    (late
     = { X.prediction = P.Predict_down; score = -1_500_000; candidates = 2; informed = 2 }
    );
  let any = X.predict g { X.full with reporting_order = false } (view [ "A", up ]) in
  expect
    "graph: without reporting order F, B, L and N all count, and N has no past to follow"
    (any
     = { X.prediction = P.Predict_down; score = -750_000; candidates = 4; informed = 3 });
  let uniform =
    X.predict g { X.full with weights = X.Uniform } (view [ "A", up; "B", down ])
  in
  expect "graph: uniform weights cancel a split vote" (uniform.prediction = P.Abstain);
  let told = X.predict g X.full (view ~reported:[ "F" ] [ "A", up ]) in
  expect
    "graph: a filer that has reported has nothing left to say"
    (told.prediction = P.Abstain && told.candidates = 0);
  let few = learn ~params:{ params with min_shared = 4 } () in
  expect
    "graph: too few shared moves give no weight"
    ((X.predict few X.full (view [ "A", up ])).prediction = P.Abstain);
  expect
    "graph: the digest follows what was learned"
    (X.digest g = X.digest (learn ()) && X.digest g <> X.digest few);
  let joined = learn ~node_of:(fun f -> Some (if f = "B" then "A" else f)) () in
  expect
    "graph: a node whose filers disagree has no past vote"
    ((X.size joined).past_votes = (X.size g).past_votes - 6
     && (X.predict joined X.full (view [ "A", up; "B", up ])).prediction = P.Abstain)
;;

let test_controls () =
  let g = learn () in
  let v = view [ "A", up ] in
  let c k = X.control g (List.assoc k X.controls) v in
  expect
    "controls: constants, the issuer's last net vote, and the waiting filers' own last \
     votes"
    (c "always_up" = P.Predict_up
     && c "always_down" = P.Predict_down
     && c "issuer_persistence" = P.Predict_down
     && c "undisclosed_persistence" = P.Predict_down
     (* p, q, r net to zero and x to -1 *)
     && c "past_majority" = P.Predict_down)
;;

let test_learn_refuses_the_future () =
  let refused at =
    match learn ~reports:[ report ~at "Z" [ "p", up ] ] () with
    | _ -> false
    | exception X.Not_yet_known _ -> true
  in
  expect
    "learn: a report known at the freeze or after it is refused"
    (refused freeze_at && not (refused (freeze_at - 1)))
;;

let test_effective_sample () =
  let near a b =
    match a with
    | Some a -> Float.abs (a -. b) < 1e-9
    | None -> false
  in
  let e clusters d =
    H.effective_sample ~clusters:(Array.of_list clusters) (Array.of_list d)
  in
  let two = [ [ "a" ]; [ "a" ]; [ "b" ]; [ "b" ] ] in
  expect
    "n_eff: two clusters of identical pairs are worth two"
    (near (e two [ 1.; 1.; -1.; -1. ]) 2.);
  expect
    "n_eff: opposite members never raise it above N"
    (near (e two [ 1.; -1.; 1.; -1. ]) 4.);
  expect
    "n_eff: no shared key is N, one shared by all of them is not defined away"
    (near (e [ [ "a" ]; [ "b" ]; [ "c" ] ] [ 1.; 0.; 2. ]) 3.
     && e two [ 1.; 1.; 1.; 1. ] = None);
  (* 1-2 share x and 2-3 share y: pairs count once each, 1-3 not at all *)
  expect
    "n_eff: overlapping keys count each pair once"
    (near
       (e [ [ "x" ]; [ "x"; "y" ]; [ "y" ]; [] ] [ 1.; 1.; 1.; -3. ])
       (4. *. 12. /. (12. +. 4.)))
;;

(* --- The whole path ------------------------------------------------------------------------------------ *)

let spring = "2025-03-31"
let summer = "2025-06-30"

let settings =
  { H.windows =
      [ { H.label = "spring"; period = spring }; { H.label = "summer"; period = summer } ]
  ; history_quarters = 2
  ; convention =
      { (Option.get (V.profile "point_in_time")) with families = R.Supplied_families }
  ; issuers = V.Cusip6
  ; family_policy =
      { Rel.shared_crd = true
      ; notice_manager = Rel.Any_listing
      ; included_manager = Rel.Any_listing
      ; shared_discretion = Rel.Mutual_listing
      }
  ; near_identical =
      Some { Rel.measure = Rel.Same_cusips; num = 9; den = 10; min_positions = 15 }
  ; ambiguous_families = H.Set_aside
  ; graph = { X.min_shared = 3; shrink = 4; lag_slack = 2 }
  ; votes = `Adjusted
  ; when_silent = H.Abstain
  ; identity = H.Lineage
  ; timing = P.Acceptance_time
  ; gates = G.unresolved
  ; n_eff = None
  }
;;

let load config =
  let dir = tmp_dir () in
  let paths = W.write ~zip:false (W.generate config) dir in
  let out = tmp_dir () in
  ignore (Thirteenf_extract.run ~receipts:(Filename.concat dir "receipts.tsv") ~out paths);
  out, D.load out ~periods:(H.periods settings)
;;

let world ?(follow = 95) ?(irregular = true) seed =
  { W.default with
    W.seed
  ; families = 150
  ; herds = 4
  ; securities = 200
  ; follow_pct = follow
  ; irregular
  }
;;

let text f = Yojson.Safe.to_string (H.frozen_to_json f)

let test_two_stages dir data =
  let f = H.freeze data settings in
  let t = text f in
  let n =
    List.fold_left
      (fun a (w : H.frozen_window) -> a + List.length w.f_decisions)
      0
      f.f_windows
  in
  expect "freeze: decisions in both windows" (n > 200);
  expect
    "freeze: every arm answers every decision"
    (List.for_all
       (fun (w : H.frozen_window) ->
          List.for_all
            (fun (d : H.decision) -> List.map fst d.d_predictions = H.arms)
            w.f_decisions)
       f.f_windows);
  expect
    "freeze: the file says nothing of outcomes"
    (not
       (List.exists
          (contains t)
          [ "outcome\""; "positive"; "negative"; "correct"; "decided\"" ]));
  expect
    "freeze: the same input gives the same bytes"
    (t = text (H.freeze (D.load dir ~periods:(H.periods settings)) settings));
  let r = H.score data settings ~frozen_text:t in
  expect "score: bound to the frozen file" (r.r_frozen_digest = H.frozen_digest f);
  let refused ?(data = data) ?(settings = settings) t =
    match H.score data settings ~frozen_text:t with
    | _ -> false
    | exception H.Frozen_differs _ -> true
  in
  let flip =
    let from = "\"graph\":\"up\""
    and into = "\"graph\":\"down\"" in
    let k = String.length from in
    let rec at i = if String.sub t i k = from then i else at (i + 1) in
    let i = at 0 in
    String.sub t 0 i ^ into ^ String.sub t (i + k) (String.length t - i - k)
  in
  expect "score: one prediction changed after the freeze is refused" (refused flip);
  expect
    "score: other settings, other inputs or no frozen file are refused"
    (refused ~settings:{ settings with graph = { settings.graph with shrink = 5 } } t
     && refused ~data:{ data with digests = [ "holdings.tsv", "0" ] } t
     && refused "{}"
     && refused "not json");
  r
;;

(* Everything decided by [cut] must come out the same from the filings known by [cut], and from a world where
   every later filing reports the opposite. *)
let test_later_filings_change_nothing data =
  let decisions data =
    List.concat_map
      (fun (w : H.frozen_window) -> List.map (fun d -> w.f_label, d) w.f_decisions)
      (H.freeze data settings).f_windows
  in
  let all = decisions data in
  let opposite cut =
    let flip period h =
      let t = Hashtbl.copy h in
      Hashtbl.filter_map_inplace
        (fun _ l ->
           Some
             (List.map
                (fun ((s : T.submission), rows) ->
                   if s.availability.lo > cut
                   then
                     ( s
                     , List.mapi
                         (fun i (h : T.holding) ->
                            { h with
                              shares =
                                (if i mod 2 = 0
                                 then h.shares ^ "0"
                                 else string_of_int (1 + (int_of_string h.shares / 10)))
                            })
                         rows )
                   else s, rows)
                l))
        t;
      period, t
    in
    let by_period = Hashtbl.create 8 in
    Hashtbl.iter
      (fun p h ->
         let p, t = flip p h in
         Hashtbl.replace by_period p t)
      data.D.by_period;
    { data with by_period }
  in
  let checked = ref 0
  and moved = ref 0
  and bad = ref 0 in
  List.iter
    (fun cut ->
       let early l = List.filter (fun (_, (d : H.decision)) -> d.d_at <= cut) l in
       let want = early all in
       checked := !checked + List.length want;
       let flipped = decisions (opposite cut) in
       if flipped <> all then incr moved;
       if early (decisions (D.known_by data cut)) <> want then incr bad;
       if early flipped <> want then incr bad)
    [ et "2025-04-14" 12; et "2025-05-02" 12; et "2025-07-12" 12; et "2025-07-28" 12 ];
  Printf.printf "     %d decisions checked at four cuts\n" !checked;
  expect
    "later filings: no earlier decision or prediction moves, though later ones do"
    (!bad = 0 && !checked > 300 && !moved = 4)
;;

(* A filer outside the screen (too few rows) whose acceptance time is unknown casts no vote, so the decisions
   around its filing day stay in the scored stratum. They may not count it as having reported before that is
   certain. *)
let test_unknown_acceptance_is_not_read_early data =
  let vague (s : T.submission) =
    s.period = summer && int_of_string s.cik mod 6 = 0 && s.amendment = T.Original
  in
  let blur (s : T.submission) =
    if vague s
    then (
      let lo = et s.filing_date 0 in
      { s with
        availability =
          { T.basis = T.Filing_date_proxy; lo; hi = P.eastern_days_after 0 lo }
      })
    else s
  in
  let by_period = Hashtbl.copy data.D.by_period in
  let filings = Hashtbl.copy (Hashtbl.find by_period summer) in
  Hashtbl.filter_map_inplace
    (fun _ l ->
       Some
         (List.map
            (fun (s, rows) ->
               blur s, if vague s then List.filteri (fun i _ -> i < 5) rows else rows)
            l))
    filings;
  Hashtbl.replace by_period summer filings;
  let data = { data with by_period; submissions = List.map blur data.submissions } in
  let decisions data =
    List.concat_map
      (fun (w : H.frozen_window) ->
         List.filter (fun (d : H.decision) -> d.d_timing = settings.timing) w.f_decisions)
      (H.freeze
         data
         { settings with windows = [ { H.label = "summer"; period = summer } ] })
        .f_windows
  in
  let all = decisions data in
  let instants = List.sort_uniq compare (List.map (fun (d : H.decision) -> d.d_at) all) in
  let cuts = List.filteri (fun i _ -> i mod 4 = 0) instants in
  let checked = ref 0
  and bad = ref 0 in
  List.iter
    (fun cut ->
       let early = List.filter (fun (d : H.decision) -> d.d_at <= cut) in
       let want = early all in
       checked := !checked + List.length want;
       if early (decisions (D.known_by data cut)) <> want then incr bad)
    cuts;
  Printf.printf
    "     %d decisions checked at %d cuts, %d cuts differ\n"
    !checked
    (List.length cuts)
    !bad;
  expect
    "unknown acceptance: a filing not certainly known moves no scored prediction"
    (!bad = 0 && !checked > 100)
;;

let sum f l = List.fold_left (fun a x -> a + f x) 0 l

let test_report (r : H.report) =
  List.iter
    (fun (w : H.scored_window) ->
       let arm n = List.find (fun (a : H.arm_score) -> a.arm = n) w.s_arms in
       expect
         (w.s_label ^ ": one denominator for every arm")
         (List.for_all
            (fun (a : H.arm_score) -> a.correct + a.wrong + a.abstain = w.s_decided)
            w.s_arms
          && w.s_events = w.s_decided + w.s_zero + w.s_uncertain
          && w.s_decided > 50);
       let raw = arm H.baseline_arm in
       expect
         (w.s_label ^ ": the baseline gains nothing on itself, and paired counts add up")
         (raw.gain_no_credit = Some "0.00"
          && raw.only_arm = 0
          && List.for_all
               (fun (a : H.arm_score) ->
                  a.correct - raw.correct = a.only_arm - a.only_baseline)
               w.s_arms);
       let diag =
         List.find
           (fun (d : G.diagnostics) -> d.d_window = w.s_label)
           r.r_gates.diagnostics
       in
       let g = arm H.structural_arm in
       expect
         (w.s_label ^ ": the gates see the same gain")
         (diag.improvement_no_credit = g.gain_no_credit
          && diag.improvement_half_credit = g.gain_half_credit);
       expect
         (w.s_label ^ ": no effective sample exceeds the decided outcomes")
         (List.for_all
            (fun (c : H.n_eff_candidate) ->
               match c.n_value with
               | Some v -> v > 0. && v <= float_of_int w.s_decided
               | None -> true)
            w.s_n_eff
          && List.map (fun (c : H.n_eff_candidate) -> c.n_name) w.s_n_eff
             = H.n_eff_candidates);
       expect
         (w.s_label ^ ": the grid covers each gate")
         (List.for_all (fun (_, l) -> sum snd l > 0) w.s_grid.g_statuses
          && List.length w.s_grid.g_statuses = 4))
    r.r_windows;
  expect
    "gates: every one holds while its definitions are open"
    (r.r_gates.summary = G.Hold
     && r.r_gates.unresolved_conventions
        = [ "busiest_day"
          ; "decision_count"
          ; "family_rank"
          ; "planning N_eff"
          ; "removal"
          ; "survival"
          ; "tie_credit"
          ])
;;

let test_chosen_gates data =
  let s =
    { settings with
      gates =
        { G.decision_count = Some G.Count_decided
        ; tie_credit = Some G.Half_credit
        ; family_rank = Some G.By_attributed_decisions
        ; busiest_day = Some G.By_decision_count
        ; removal = Some G.Each_and_jointly
        ; survival = Some G.Positive_improvement
        }
    ; n_eff = Some "day_or_family_clusters"
    }
  in
  let r = H.score data s ~frozen_text:(text (H.freeze data s)) in
  let status gate =
    List.filter_map
      (fun (g : G.gate) -> if g.gate = gate then Some g.status else None)
      r.r_gates.gates
  in
  expect
    "gates: a small market fails on decisions and sample size, however well the graph \
     does"
    (List.for_all (( = ) G.Fail) (status G.Decisions @ status G.Planning_n_eff)
     && r.r_gates.unresolved_conventions = [])
;;

(* Pooled over seeds, half credit for a tie: the graph gains where herds were planted and its permuted copy does
   not; with nothing planted neither does. Seeds 11 to 22 in threes gave 1.9 to 4.4 points over raw breadth and 4.8
   to 6.7 over the permuted copy, so this checks the machinery, not how large an edge to expect. *)
let test_planted_and_empty () =
  let pooled follow =
    let totals = Hashtbl.create 4 in
    List.iter
      (fun seed ->
         let _, data = load (world ~follow ~irregular:false seed) in
         let r = H.score data settings ~frozen_text:(text (H.freeze data settings)) in
         List.iter
           (fun (w : H.scored_window) ->
              List.iter
                (fun (a : H.arm_score) ->
                   let x, n =
                     Option.value (Hashtbl.find_opt totals a.arm) ~default:(0, 0)
                   in
                   Hashtbl.replace
                     totals
                     a.arm
                     (x + (2 * a.correct) + a.abstain, n + (2 * w.s_decided)))
                w.s_arms)
           r.r_windows)
      [ 11; 12; 13 ];
    fun arm ->
      let x, n = Hashtbl.find totals arm in
      100. *. float_of_int x /. float_of_int n
  in
  let planted = pooled 95
  and empty = pooled 0 in
  let show name f =
    Printf.printf
      "     %s: raw %.1f%%, graph %.1f%%, permuted %.1f%%, uniform %.1f%%\n"
      name
      (f "raw_breadth")
      (f "graph")
      (f "graph_permuted_weights")
      (f "graph_uniform_weights")
  in
  show "planted" planted;
  show "empty" empty;
  expect
    "planted: the graph beats raw breadth by more than its permuted copy does"
    (planted "graph" > planted "raw_breadth" +. 1.
     && planted "graph" > planted "graph_permuted_weights" +. 3.);
  expect
    "empty: every arm is near one half"
    (List.for_all (fun a -> Float.abs (empty a -. 50.) < 5.) H.arms)
;;

let test_settings () =
  let j = H.settings_to_json settings in
  let read j = H.settings_of_json ~dir:"." j in
  expect "settings: read back" (read j = Ok settings);
  let l =
    match j with
    | `Assoc l -> l
    | _ -> []
  in
  expect
    "settings: a missing, unknown or repeated field is refused"
    (List.for_all
       (fun (k, _) -> Result.is_error (read (`Assoc (List.remove_assoc k l))))
       l
     && Result.is_error (read (`Assoc (("alpha", `Int 1) :: l)))
     && Result.is_error (read (`Assoc (List.hd l :: l))));
  let summer_alone =
    { settings with
      windows = [ { H.label = "summer_2025"; period = summer } ]
    ; history_quarters = 1
    }
  in
  let example f = read (Yojson.Safe.from_string (read_file f)) in
  expect
    "settings: the 2025 examples are these on the summer alone, every gate definition \
     open"
    (example "summer-2025.settings.json" = Ok summer_alone
     && example "summer-2025-filing-day.settings.json"
        = Ok
            { summer_alone with
              convention = { settings.convention with clock = P.Filing_day }
            ; timing = P.Filing_day_only
            });
  expect
    "settings: the filing-day clock and its stratum go together"
    (Result.is_error
       (read (H.settings_to_json { settings with timing = P.Filing_day_only })));
  expect
    "settings: a 2026 window cannot be loaded"
    (match
       D.load
         "/nonexistent"
         ~periods:
           (H.periods
              { settings with windows = [ { H.label = "w"; period = "2025-12-31" } ] })
     with
     | _ -> false
     | exception D.Refused _ -> true)
;;

let test_cli dir =
  let out = tmp_dir () in
  let file n = Filename.concat out n in
  write_file (file "s.json") (Yojson.Safe.to_string (H.settings_to_json settings));
  let run args =
    Sys.command
      (Filename.quote_command
         ~stdout:"/dev/null"
         ~stderr:"/dev/null"
         "./mm13fharness.exe"
         (args @ [ "--data"; dir; "--settings"; file "s.json"; "--frozen"; file "f.json" ]))
  in
  let score = [ "score"; "--out"; file "r.json"; "--summary"; file "r.md" ] in
  expect "cli: score needs a frozen file" (run score = 2);
  expect "cli: freeze, then score" (run [ "freeze" ] = 0 && run score = 0);
  expect "cli: a frozen file is never replaced" (run [ "freeze" ] = 2);
  write_file (file "f.json") (read_file (file "f.json") ^ " ");
  expect "cli: whitespace is not a change" (run score = 0);
  write_file (file "f.json") "{\"schema\":\"thirteenf_frozen/1\"}";
  expect "cli: a changed frozen file exits 3" (run score = 3)
;;

let () =
  test_by_hand ();
  test_controls ();
  test_learn_refuses_the_future ();
  test_effective_sample ();
  test_settings ();
  let dir, data = load (world 11) in
  let r = test_two_stages dir data in
  test_report r;
  test_chosen_gates data;
  test_later_filings_change_nothing data;
  test_unknown_acceptance_is_not_read_early data;
  test_cli dir;
  test_planted_and_empty ();
  finish ()
;;

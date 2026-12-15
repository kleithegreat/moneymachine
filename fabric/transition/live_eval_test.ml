(* Synthetic-only tests for Live_eval. Every number comes from a closed-form fixture or
   a fixed-seed generator below; no data files, no network. *)

open Live_eval

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let approx ?(tol = 1e-12) a b = Float.abs (a -. b) <= tol

let approx_opt ?(tol = 1e-12) actual expected =
  match actual with
  | Some v -> approx ~tol v expected
  | None -> false
;;

let ok_exn label = function
  | Ok v -> v
  | Error e -> failwith (label ^ ": " ^ error_to_string e)
;;

let expect_err name pred = function
  | Ok _ -> check (name ^ " (unexpectedly succeeded)") false
  | Error e ->
    let ok = pred e in
    check (if ok then name else name ^ " (got: " ^ error_to_string e ^ ")") ok
;;

let mk
      ?(cluster = -1)
      ?(baseline = None)
      ?(c_risk = 1.0)
      ?(b_risk = 1.0)
      ?(complete = true)
      ~session
      ~selected
      y
  =
  (* F1 shape: the baseline trades every eligible episode; the challenger trades the
     selected subset with the identical position, so positions differ exactly on the
     rejected episodes. *)
  let b = Option.value baseline ~default:y in
  { session
  ; cluster = (if cluster < 0 then session else cluster)
  ; challenger = (if selected then y else 0.0)
  ; baseline = b
  ; challenger_risk = (if selected then c_risk else 0.0)
  ; baseline_risk = b_risk
  ; challenger_active = selected
  ; baseline_active = true
  ; positions_differ = not selected
  ; complete
  }
;;

let sample ?(attestations = []) ~sessions ~elapsed_days obs =
  { obs; sessions; elapsed_days; attestations }
;;

(* Deterministic LCG (Numerical Recipes constants), independent of Stdlib.Random. *)
let lcg seed =
  let s = ref seed in
  fun () ->
    s := ((!s * 1664525) + 1013904223) land 0xFFFFFFFF;
    float_of_int !s /. 4294967296.0
;;

(* Roughly unit-variance noise: centred sum of three uniforms, scaled. *)
let noise rng = (rng () +. rng () +. rng () -. 1.5) *. 2.0

let test_constants () =
  check "wall_z is 3.41" (wall_z = 3.41);
  (* F1 section 2.6 table: MDE in endpoint SDs. The tables print three decimals and
     round 3.41 / sqrt 20 = 0.76249 up to 0.763, hence the 1e-3 tolerance. *)
  List.iter
    (fun (n, want) ->
       check
         (Printf.sprintf "F1 MDE table N_eff=%d" n)
         (approx_opt ~tol:1e-3 (mde ~sigma:1.0 ~n_eff:(float_of_int n)) want))
    [ 20, 0.763; 30, 0.623; 45, 0.508; 90, 0.359; 180, 0.254; 360, 0.180; 720, 0.127 ];
  (* F2 section 2.4 table. *)
  List.iter
    (fun (n, want) ->
       check
         (Printf.sprintf "F2 MDE table N_eff=%d" n)
         (approx_opt ~tol:1e-3 (mde ~sigma:1.0 ~n_eff:(float_of_int n)) want))
    [ 25, 0.682; 50, 0.482; 90, 0.359; 180, 0.254; 360, 0.180 ];
  check "mde exact" (approx_opt (mde ~sigma:20.0 ~n_eff:100.0) 6.82);
  check "mde undefined at n_eff 0" (mde ~sigma:1.0 ~n_eff:0.0 = None);
  check "mde undefined for negative sigma" (mde ~sigma:(-1.0) ~n_eff:4.0 = None);
  (* F3 section 2.4 table: minimum actionable disagreement frequency. *)
  List.iter
    (fun (n, want) ->
       check
         (Printf.sprintf "F3 q_min table N_eff=%d" n)
         (approx ~tol:5e-5 (q_min ~n_eff:(float_of_int n)) want))
    [ 35, 0.2494; 69, 0.1442; 70, 0.1425; 138, 0.0777 ];
  check
    "q_min closed form"
    (approx (q_min ~n_eff:100.0) (3.41 *. 3.41 /. (100.0 +. (3.41 *. 3.41))));
  (* F1 section 2.6 worked examples. *)
  check "N_required 20/4 = 291" (n_required ~sigma:20.0 ~mean:4.0 = Some 291);
  check "N_required 20/2 = 1163" (n_required ~sigma:20.0 ~mean:2.0 = Some 1163);
  check "N_required undefined for mean 0" (n_required ~sigma:20.0 ~mean:0.0 = None);
  check
    "N_required undefined for negative mean"
    (n_required ~sigma:1.0 ~mean:(-1.0) = None);
  check "N_required undefined for sigma 0" (n_required ~sigma:0.0 ~mean:1.0 = None);
  check "N_required 3.41/1 rounds up to 12" (n_required ~sigma:1.0 ~mean:1.0 = Some 12)
;;

let test_bartlett () =
  let b = bartlett_n_eff ~lags:5 in
  (* Two same-sign pairs eleven sessions apart: no cross-session terms. V = 4 + 4. *)
  check
    "bartlett: clustered sessions halve N_eff"
    (approx_opt (b ~n:4 [ 0, 1.0; 0, 1.0; 11, -1.0; 11, -1.0 ]) 2.0);
  (* Adjacent sessions: V = 4 + 2 * (5/6) * 2 = 22/3, N_eff = 4 * 4 / (22/3) = 24/11. *)
  check
    "bartlett: lag-1 term with weight 5/6"
    (approx_opt (b ~n:4 [ 0, 1.0; 1, 1.0; 10, -1.0; 11, -1.0 ]) (24.0 /. 11.0));
  (* Lag 5 still counts (weight 1/6); lag 6 does not. *)
  check
    "bartlett: lag 5 weight 1/6"
    (approx_opt (b ~n:2 [ 0, 1.0; 5, 1.0 ]) (2.0 *. 2.0 /. (2.0 +. (2.0 /. 6.0))));
  check "bartlett: lag 6 ignored" (approx_opt (b ~n:2 [ 0, 1.0; 6, 1.0 ]) 2.0);
  (* Alternating signs: V = 2/3 < sum x^2 = 4, so N_eff is capped at n. *)
  check
    "bartlett: negative autocorrelation capped at n"
    (approx_opt (b ~n:4 [ 0, -1.0; 1, 1.0; 2, -1.0; 3, 1.0 ]) 4.0);
  check "bartlett: all-zero contributions undefined" (b ~n:3 [ 0, 0.0; 1, 0.0 ] = None);
  check "bartlett: n = 0 undefined" (b ~n:0 [ 0, 1.0 ] = None);
  (* lags = 0 is the plain daily-clustered ratio. *)
  check
    "bartlett: lags 0 is daily clustering only"
    (approx_opt (bartlett_n_eff ~lags:0 ~n:4 [ 0, 1.0; 0, 1.0; 1, -1.0; 1, -1.0 ]) 2.0);
  (* Input order does not matter. *)
  let xs = [ 3, 0.5; 0, -1.25; 1, 2.0; 3, -0.25; 7, -1.0 ] in
  check
    "bartlett: order invariant"
    (match b ~n:5 xs, b ~n:5 (List.rev xs) with
     | Some a, Some c -> approx ~tol:1e-12 a c
     | _ -> false)
;;

(* Hand-computable F1 risk-matched fixture.
   Episodes (session, selected, Y, v):
     s0: (sel, 10, 1), (rej, -4, 1)
     s1: (sel,  6, 2), (rej,  2, 2)
   n_C = 2, k = (1 + 2) / 6 = 0.5, sum Y = 14, sum JY = 16.
   mu_+ = 8, mu_Delta = (16 - 7) / 2 = 4.5, theta_B = 14 / 6. *)
let f1_fixture () =
  [ mk ~session:0 ~selected:true 10.0
  ; mk ~session:0 ~selected:false (-4.0)
  ; mk ~session:1 ~selected:true ~c_risk:2.0 ~b_risk:2.0 6.0
  ; mk ~session:1 ~selected:false ~b_risk:2.0 2.0
  ]
;;

let test_f1_means () =
  let s = sample ~sessions:(0, 2) ~elapsed_days:2.0 (f1_fixture ()) in
  let st = ok_exn "f1 stats" (compute_stats default_config s) in
  check "f1: n_units = n_C" (st.n_units = 2 && st.n_challenger = 2 && st.n_obs = 4);
  check "f1: k" (approx_opt st.k 0.5);
  check "f1: mu_+" (approx_opt st.standalone.mean 8.0);
  check "f1: mu_Delta" (approx_opt st.incremental.mean 4.5);
  (* X_+ = J (Y - 8): s0 = 2, s1 = -2, rejected 0. sigma = sqrt (8 / 2) = 2. *)
  check "f1: sigma_+" (approx_opt st.standalone.bartlett.sigma 2.0);
  (* U = (2, -2): V = 8 + 2 (5/6)(-4) = 4/3 < 8, capped: N_eff = 2. *)
  check "f1: N_eff_+ capped" (approx_opt st.standalone.bartlett.n_eff 2.0);
  (* X_Delta = J (Y - th v - mu_D) - k (Y - th v), th = 7/3:
     s0 sel: (10 - 7/3 - 4.5) - 0.5 (10 - 7/3) = 19/6 - 23/6 = -2/3
     s0 rej: -0.5 (-4 - 7/3) = 19/6
     s1 sel: (6 - 14/3 - 4.5) - 0.5 (6 - 14/3) = -19/6 - 2/3 = -23/6
     s1 rej: -0.5 (2 - 14/3) = 4/3 *)
  let xs = [ -2.0 /. 3.0; 19.0 /. 6.0; -23.0 /. 6.0; 4.0 /. 3.0 ] in
  check "f1: X_Delta sums to zero" (approx ~tol:1e-12 (List.fold_left ( +. ) 0.0 xs) 0.0);
  let ss = List.fold_left (fun a x -> a +. (x *. x)) 0.0 xs in
  check
    "f1: sigma_Delta"
    (approx_opt st.incremental.bartlett.sigma (Float.sqrt (ss /. 2.0)));
  let want = bartlett_n_eff ~lags:5 ~n:2 (List.combine [ 0; 0; 1; 1 ] xs) |> Option.get in
  check
    "f1: N_eff_Delta from the documented contributions"
    (approx_opt st.incremental.bartlett.n_eff want);
  check "f1: q_obs" (approx st.q_obs 0.5);
  check "f1: clusters" (st.baseline_clusters = 2 && st.selected_clusters = 2);
  (* Overhead hits the standalone mean only. *)
  let st' =
    ok_exn
      "f1 overhead"
      (compute_stats { default_config with standalone_overhead_bp = 0.66 } s)
  in
  check "overhead: standalone mean reduced" (approx_opt st'.standalone.mean (8.0 -. 0.66));
  check "overhead: incremental unchanged" (approx_opt st'.incremental.mean 4.5);
  check "overhead: sigma_+ unchanged" (approx_opt st'.standalone.bartlett.sigma 2.0)
;;

let test_unit_matching () =
  let cfg = { default_config with normalization = Per_observation; matching = Unit } in
  let s = sample ~sessions:(0, 2) ~elapsed_days:2.0 (f1_fixture ()) in
  let st = ok_exn "unit stats" (compute_stats cfg s) in
  check "unit: n_units = all observations" (st.n_units = 4);
  check "unit: k = 1" (approx_opt st.k 1.0);
  check "unit: standalone per observation" (approx_opt st.standalone.mean 4.0);
  (* Differences: 0, 4, 0, -2 -> mean 0.5. *)
  check "unit: plain paired difference" (approx_opt st.incremental.mean 0.5);
  (* Population SD of the differences. *)
  let d = [ 0.0; 4.0; 0.0; -2.0 ] in
  let v = List.fold_left (fun a x -> a +. ((x -. 0.5) ** 2.0)) 0.0 d /. 4.0 in
  check "unit: sigma_Delta" (approx_opt st.incremental.bartlett.sigma (Float.sqrt v));
  (* Risk matching with no baseline risk leaves the incremental endpoint undefined. *)
  let zero_risk =
    List.map
      (fun o -> { o with baseline_risk = 0.0; challenger_risk = 0.0 })
      (f1_fixture ())
  in
  let st0 =
    ok_exn
      "zero baseline risk"
      (compute_stats default_config (sample ~sessions:(0, 2) ~elapsed_days:2.0 zero_risk))
  in
  check "risk-matched: zero baseline risk gives undefined k" (st0.k = None);
  check "risk-matched: incremental undefined" (st0.incremental.mean = None)
;;

let test_weekly_blocks () =
  let cfg = { default_config with normalization = Per_observation; matching = Unit } in
  (* Sessions [0, 12): two complete blocks; sessions 10 and 11 are outside every block.
     Block sums of challenger P&L: 10 + 2 = 12 and 4 = 4, mean 8, sample SD
     sqrt ((16 + 16) / 1) = sqrt 32. *)
  let one session y = mk ~session ~selected:true y in
  let obs = [ one 0 10.0; one 4 2.0; one 7 4.0; one 10 1000.0; one 11 (-1000.0) ] in
  let st =
    ok_exn
      "weekly stats"
      (compute_stats cfg (sample ~sessions:(0, 12) ~elapsed_days:16.0 obs))
  in
  let w = st.standalone.weekly in
  check "weekly: complete blocks only" (w.blocks = 2);
  check "weekly: block mean" (approx_opt w.block_mean 8.0);
  check "weekly: block sd (n - 1)" (approx_opt w.block_sd (Float.sqrt 32.0));
  check
    "weekly: block mde"
    (approx_opt w.block_mde (3.41 *. Float.sqrt 32.0 /. Float.sqrt 2.0));
  (* (3.41 sqrt 32 / 8)^2 = 5.81405 -> 6 blocks -> 42 days. *)
  check "weekly: n_required" (w.block_n_required = Some 6);
  check "weekly: t_required = 7 days per block" (approx_opt w.block_t_required_days 42.0);
  (* Identical paired sides: every incremental block is 0, so the SD is degenerate. *)
  check
    "weekly: zero-variance incremental is undefined"
    (st.incremental.weekly.block_sd = None);
  check
    "weekly: undefined estimator leaves t_required undefined"
    (st.incremental.t_required_days = None);
  (* The conservative projection is the larger of the two estimators. *)
  check
    "conservative t_required = max of both"
    (match
       st.standalone.bartlett.t_required_days, st.standalone.weekly.block_t_required_days
     with
     | Some a, Some b -> approx_opt st.standalone.t_required_days (Float.max a b)
     | _ -> false);
  (* One complete block: below min_blocks, no dispersion. *)
  let st1 =
    ok_exn
      "one block"
      (compute_stats
         cfg
         (sample ~sessions:(0, 9) ~elapsed_days:9.0 [ one 0 1.0; one 6 2.0 ]))
  in
  check
    "weekly: one block is undefined"
    (st1.standalone.weekly.block_sd = None && st1.standalone.weekly.blocks = 1)
;;

let test_validation () =
  let good = mk ~session:0 ~selected:true 1.0 in
  let s obs = sample ~sessions:(0, 5) ~elapsed_days:7.0 obs in
  let st c x = compute_stats c x in
  let d = default_config in
  expect_err "empty sample" (( = ) Empty_sample) (st d (s []));
  expect_err
    "bad session range"
    (( = ) (Bad_sessions (3, 3)))
    (st d { (s [ good ]) with sessions = 3, 3 });
  expect_err
    "session out of range"
    (( = ) (Session_out_of_range 9))
    (st d (s [ { good with session = 9 } ]));
  expect_err
    "nan P&L"
    (function
      | Non_finite _ -> true
      | _ -> false)
    (st d (s [ { good with challenger = Float.nan; baseline = Float.nan } ]));
  expect_err
    "negative risk"
    (( = ) (Negative_risk 0))
    (st d (s [ { good with challenger_risk = -1.0; baseline_risk = -1.0 } ]));
  expect_err
    "flat side with P&L"
    (( = ) (Flat_with_exposure 1))
    (st d (s [ good; { (mk ~session:0 ~selected:false 2.0) with challenger = 2.0 } ]));
  expect_err
    "identical positions but different P&L"
    (( = ) (Identical_positions_differ 0))
    (st d (s [ { good with baseline = 3.0 } ]));
  expect_err
    "bad elapsed days"
    (function
      | Bad_elapsed_days _ -> true
      | _ -> false)
    (st d { (s [ good ]) with elapsed_days = 0.0 });
  expect_err
    "duplicate attestation"
    (( = ) (Duplicate_attestation "borrow"))
    (st d { (s [ good ]) with attestations = [ "borrow", Some true; "borrow", None ] });
  expect_err
    "bad config"
    (function
      | Bad_config _ -> true
      | _ -> false)
    (st { d with min_blocks = 1 } (s [ good ]));
  expect_err
    "bad completeness floor"
    (function
      | Bad_config _ -> true
      | _ -> false)
    (st { d with completeness_floor = Float.nan } (s [ good ]));
  let one = s [ good ] in
  expect_err
    "week2 without gate"
    (( = ) (Missing_prior_stage Gate_48h))
    (run d ~week2:one ());
  expect_err
    "week6 without week2"
    (( = ) (Missing_prior_stage Week2_checkpoint))
    (run d ~gate:one ~week6:one ())
;;

let attest = [ "borrow", Some true; "execution", Some true; "identifiable", Some true ]

(* 48-hour gate: two sessions, eight distinct episodes, five selected (+), three
   rejected (-). *)
let gate_obs () =
  List.mapi
    (fun i (sel, y) -> mk ~session:(i / 4) ~cluster:i ~selected:sel y)
    [ true, 8.0
    ; false, -3.0
    ; true, 5.0
    ; true, 7.0
    ; false, -6.0
    ; true, 4.0
    ; false, 1.0
    ; true, 9.0
    ]
;;

let gate_sample ?(attestations = attest) obs =
  sample ~attestations ~sessions:(0, 2) ~elapsed_days:2.0 obs
;;

let test_gate () =
  let r = ok_exn "gate" (evaluate default_config Gate_48h (gate_sample (gate_obs ()))) in
  check "gate: passes to CONTINUE" (r.verdict = Continue && r.failed = []);
  check
    "gate: clause order"
    (List.map (fun c -> c.name) r.clauses
     = [ "incidence_baseline"
       ; "incidence_selected"
       ; "incidence_disagreement"
       ; "completeness"
       ; "nominal_economics"
       ; "incremental_economics"
       ; "attest:borrow"
       ; "attest:execution"
       ; "attest:identifiable"
       ]);
  check "gate: no t_confirm before week 6" (r.t_confirm_days = None);
  (* Missing evidence is not verification. *)
  let r =
    ok_exn
      "gate missing borrow"
      (evaluate
         default_config
         Gate_48h
         (gate_sample
            ~attestations:
              [ "borrow", None; "execution", Some false; "identifiable", Some true ]
            (gate_obs ())))
  in
  check
    "gate: unverified borrow and failed execution kill"
    (r.verdict = Kill && r.failed = [ "attest:borrow"; "attest:execution" ]);
  (* One overlapping market shock counts once (F1 3.2). *)
  let merged = List.map (fun o -> { o with cluster = 0 }) (gate_obs ()) in
  let r = ok_exn "gate merged" (evaluate default_config Gate_48h (gate_sample merged)) in
  check
    "gate: merged clusters fail every incidence clause"
    (r.failed = [ "incidence_baseline"; "incidence_selected"; "incidence_disagreement" ]);
  (* 7 of 8 complete = 87.5% < 95%. *)
  let incomplete =
    List.mapi (fun i o -> if i = 3 then { o with complete = false } else o) (gate_obs ())
  in
  let r =
    ok_exn "gate incomplete" (evaluate default_config Gate_48h (gate_sample incomplete))
  in
  check "gate: completeness" (r.failed = [ "completeness" ]);
  (* Positive standalone, but the challenger rejects the winners. *)
  let bad_selection =
    List.mapi
      (fun i (sel, y) -> mk ~session:(i / 4) ~cluster:i ~selected:sel y)
      [ true, 1.0
      ; false, 20.0
      ; true, 1.0
      ; true, 1.0
      ; false, 20.0
      ; true, 1.0
      ; false, 20.0
      ; true, 1.0
      ]
  in
  let r =
    ok_exn
      "gate bad selection"
      (evaluate default_config Gate_48h (gate_sample bad_selection))
  in
  check
    "gate: baseline beats challenger -> incremental kill only"
    (r.verdict = Kill && r.failed = [ "incremental_economics" ])
;;

(* Shadow-run generator: [sessions] sessions, [per] episodes each, distinct clusters.
   Selected episodes earn [sel_mean], rejected ones [rej_mean], plus noise of [sd]. *)
let shadow ~seed ~sessions ~per ~p_select ~sel_mean ~rej_mean ~sd =
  let rng = lcg seed in
  List.init (sessions * per) (fun i ->
    let session = i / per in
    let selected = rng () < p_select in
    let v = 0.5 +. rng () in
    let y = (if selected then sel_mean else rej_mean) +. (sd *. noise rng) in
    mk ~session ~cluster:i ~selected ~c_risk:v ~b_risk:v y)
;;

let test_week2 () =
  let obs =
    shadow
      ~seed:7
      ~sessions:10
      ~per:4
      ~p_select:0.6
      ~sel_mean:10.0
      ~rej_mean:(-5.0)
      ~sd:8.0
  in
  let s = sample ~attestations:attest ~sessions:(0, 10) ~elapsed_days:14.0 obs in
  let r = ok_exn "week2" (evaluate default_config Week2_checkpoint s) in
  check "week2: strong sample continues (no early promotion)" (r.verdict = Continue);
  check
    "week2: clause names"
    (List.map (fun c -> c.name) r.clauses
     = [ "min_selected_episodes"
       ; "nominal_economics"
       ; "incremental_economics"
       ; "projected_n_eff_standalone"
       ; "projected_n_eff_incremental"
       ; "attest:borrow"
       ; "attest:execution"
       ; "attest:identifiable"
       ]);
  (* Sparse incidence: three challenger episodes cannot extrapolate to 30 by week 6. *)
  let sparse =
    [ mk ~session:0 ~selected:true 5.0
    ; mk ~session:3 ~selected:true 9.0
    ; mk ~session:6 ~selected:true 2.0
    ; mk ~session:8 ~selected:false (-4.0)
    ]
  in
  let r =
    ok_exn
      "week2 sparse"
      (evaluate
         default_config
         Week2_checkpoint
         (sample ~attestations:attest ~sessions:(0, 10) ~elapsed_days:14.0 sparse))
  in
  check
    "week2: sparse incidence kills"
    (r.verdict = Kill
     && List.mem "min_selected_episodes" r.failed
     && List.mem "projected_n_eff_standalone" r.failed)
;;

let positive_means (st : stats) =
  match st.standalone.mean, st.incremental.mean with
  | Some a, Some b -> a > 0.0 && b > 0.0
  | _ -> false
;;

let test_week6 () =
  let obs =
    shadow
      ~seed:11
      ~sessions:30
      ~per:4
      ~p_select:0.6
      ~sel_mean:10.0
      ~rej_mean:(-5.0)
      ~sd:8.0
  in
  let s = sample ~attestations:attest ~sessions:(0, 30) ~elapsed_days:42.0 obs in
  let r = ok_exn "week6" (evaluate default_config Week6_decision s) in
  check "week6: strong sample promotes" (r.verdict = Promote && r.failed = []);
  check "week6: confirmation length floored at 90 days" (r.t_confirm_days = Some 90);
  check
    "week6: clause names"
    (List.map (fun c -> c.name) r.clauses
     = [ "completeness"
       ; "n_eff_standalone"
       ; "n_eff_incremental"
       ; "nominal_economics"
       ; "incremental_economics"
       ; "confirm_standalone"
       ; "confirm_incremental"
       ; "disagreement_ceiling"
       ; "attest:borrow"
       ; "attest:execution"
       ; "attest:identifiable"
       ]);
  let st = r.stats in
  (* T_required = N_required / (N_eff / T_s) for the Bartlett projection. *)
  let b = st.incremental.bartlett in
  check
    "week6: T_required identity"
    (match b.n_required, b.n_eff, b.t_required_days with
     | Some nr, Some ne, Some t -> approx ~tol:1e-9 t (float_of_int nr *. 42.0 /. ne)
     | _ -> false);
  check "week6: six weekly blocks" (st.standalone.weekly.blocks = 6);
  (* Weak edge: both means positive (about 4.1 and 1.1 bp) but far too noisy to
     confirm within 180 days (Bartlett projections about 377 and 2210 days). *)
  let weak =
    shadow
      ~seed:11
      ~sessions:30
      ~per:4
      ~p_select:0.6
      ~sel_mean:5.5
      ~rej_mean:(-3.0)
      ~sd:30.0
  in
  let r =
    ok_exn
      "week6 weak"
      (evaluate
         default_config
         Week6_decision
         (sample ~attestations:attest ~sessions:(0, 30) ~elapsed_days:42.0 weak))
  in
  check "week6: weak edge kills" (r.verdict = Kill && r.t_confirm_days = None);
  check
    "week6: positive but unconfirmable edge fails only the confirmation clauses"
    (positive_means r.stats && r.failed = [ "confirm_standalone"; "confirm_incremental" ]);
  check
    "week6: weak projections exceed the horizon"
    (match r.stats.standalone.t_required_days, r.stats.incremental.t_required_days with
     | Some a, Some b -> a > 180.0 && b > 180.0
     | _ -> false)
;;

(* F3 shape: per-observation paired difference, positions rarely differ. *)
let rare_disagreement ~seed ~sessions ~differ_every =
  let rng = lcg seed in
  List.init sessions (fun session ->
    let common = 6.0 +. (4.0 *. noise rng) in
    if session mod differ_every = 0
    then
      { session
      ; cluster = session
      ; challenger = common +. 15.0
      ; baseline = common
      ; challenger_risk = 1.0
      ; baseline_risk = 1.0
      ; challenger_active = true
      ; baseline_active = true
      ; positions_differ = true
      ; complete = true
      }
    else
      { session
      ; cluster = session
      ; challenger = common
      ; baseline = common
      ; challenger_risk = 1.0
      ; baseline_risk = 1.0
      ; challenger_active = true
      ; baseline_active = true
      ; positions_differ = false
      ; complete = true
      })
;;

let f3_config = { default_config with normalization = Per_observation; matching = Unit }

let test_disagreement () =
  let obs = rare_disagreement ~seed:3 ~sessions:30 ~differ_every:15 in
  let r =
    ok_exn
      "f3 rare"
      (evaluate
         f3_config
         Week6_decision
         (sample ~attestations:attest ~sessions:(0, 30) ~elapsed_days:42.0 obs))
  in
  check "f3: q_obs = 2/30" (approx r.stats.q_obs (2.0 /. 30.0));
  check
    "f3: rare disagreement fails the ceiling and the confirmation"
    (r.verdict = Kill
     && List.mem "disagreement_ceiling" r.failed
     && List.mem "confirm_incremental" r.failed);
  check
    "f3: q_min uses the horizon projection"
    (match r.stats.q_n_eff_horizon, r.stats.incremental.bartlett.n_eff with
     | Some h, Some ne -> approx ~tol:1e-9 h (ne *. 180.0 /. 42.0)
     | _ -> false);
  (* Property: under per-observation paired differences, failing the Cauchy-Schwarz
     ceiling implies failing the incremental confirmation (F3 2.4). *)
  let violations = ref 0
  and ceiling_failures = ref 0 in
  for seed = 1 to 200 do
    let rng = lcg (seed * 7919) in
    let differ_every = 2 + int_of_float (rng () *. 20.0) in
    let obs = rare_disagreement ~seed ~sessions:30 ~differ_every in
    match
      evaluate f3_config Week6_decision (sample ~sessions:(0, 30) ~elapsed_days:42.0 obs)
    with
    | Error _ -> incr violations
    | Ok r ->
      if List.mem "disagreement_ceiling" r.failed
      then (
        incr ceiling_failures;
        if not (List.mem "confirm_incremental" r.failed) then incr violations)
  done;
  check "f3: ceiling failures exercised" (!ceiling_failures > 0);
  check "f3: ceiling failure implies confirmation failure" (!violations = 0)
;;

let test_invariance () =
  let obs =
    shadow
      ~seed:5
      ~sessions:30
      ~per:3
      ~p_select:0.5
      ~sel_mean:6.0
      ~rej_mean:(-2.0)
      ~sd:10.0
  in
  let s = sample ~attestations:attest ~sessions:(0, 30) ~elapsed_days:42.0 obs in
  let a = ok_exn "inv a" (evaluate default_config Week6_decision s) in
  let b =
    ok_exn "inv b" (evaluate default_config Week6_decision { s with obs = List.rev obs })
  in
  let close x y =
    match x, y with
    | Some x, Some y -> approx ~tol:1e-9 x y
    | None, None -> true
    | _ -> false
  in
  check
    "invariance: verdict under reordering"
    (a.verdict = b.verdict && a.failed = b.failed);
  check
    "invariance: statistics under reordering"
    (close a.stats.standalone.mean b.stats.standalone.mean
     && close a.stats.incremental.mean b.stats.incremental.mean
     && close a.stats.standalone.bartlett.n_eff b.stats.standalone.bartlett.n_eff
     && close a.stats.incremental.bartlett.n_eff b.stats.incremental.bartlett.n_eff
     && close a.stats.incremental.weekly.block_sd b.stats.incremental.weekly.block_sd)
;;

let test_run () =
  let g = gate_sample (gate_obs ()) in
  let w6 =
    sample
      ~attestations:attest
      ~sessions:(0, 30)
      ~elapsed_days:42.0
      (shadow
         ~seed:11
         ~sessions:30
         ~per:4
         ~p_select:0.6
         ~sel_mean:10.0
         ~rej_mean:(-5.0)
         ~sd:8.0)
  in
  let w2 =
    sample
      ~attestations:attest
      ~sessions:(0, 10)
      ~elapsed_days:14.0
      (shadow
         ~seed:7
         ~sessions:10
         ~per:4
         ~p_select:0.6
         ~sel_mean:10.0
         ~rej_mean:(-5.0)
         ~sd:8.0)
  in
  let r = ok_exn "run full" (run default_config ~gate:g ~week2:w2 ~week6:w6 ()) in
  check "run: final PROMOTE" (r.final = Some Promote);
  let r = ok_exn "run gate only" (run default_config ~gate:g ()) in
  check "run: gate only is CONTINUE" (r.final = Some Continue && r.week2 = None);
  let r = ok_exn "run none" (run default_config ()) in
  check "run: nothing reached" (r.final = None);
  (* A killed gate stops evaluation; later stages report the prior-stage clause. *)
  let killed = gate_sample (List.map (fun o -> { o with cluster = 0 }) (gate_obs ())) in
  let r = ok_exn "run killed" (run default_config ~gate:killed ~week2:w2 ~week6:w6 ()) in
  check "run: killed gate -> final KILL" (r.final = Some Kill);
  check
    "run: later stages skipped"
    (r.week2 = Some (Skipped_after Gate_48h) && r.week6 = Some (Skipped_after Gate_48h));
  let j = run_to_string default_config r in
  check "run: deterministic JSON" (j = run_to_string default_config r);
  let contains s sub =
    let n = String.length s
    and m = String.length sub in
    let rec go i = i + m <= n && (String.sub s i m = sub || go (i + 1)) in
    go 0
  in
  check
    "run: skipped stage names the prior stage"
    (contains
       j
       {|"week6_decision":{"stage":"week6_decision","verdict":"KILL","evaluated":false,"failed":["prior_stage:48h_gate"]}|})
;;

(* Golden output for the F1 fixture at the gate: pins the schema, key order, null
   handling and float formatting. Hand check (see f1_fixture): standalone mean 8,
   sigma 2, N_eff 2, MDE 3.41 * 2 / sqrt 2, N_required ceil 0.727 = 1, r_eff 1/day;
   incremental mean 4.5, sigma sqrt (970/72), N_eff 2 (capped), N_required
   ceil 7.74 = 8; q horizon N_eff 2/2 * 4 * 180/2 = 360; no complete weekly block. *)
let golden =
  {|{"schema":"live_eval/1","config":{"normalization":"per_challenger_trade","matching":"risk_matched","wall_z":3.41,"bartlett_lags":5,"block_sessions":5,"block_calendar_days":7.0,"horizon_days":180.0,"min_confirm_days":90.0,"shadow_days":42.0,"min_n_eff":30.0,"min_blocks":2,"completeness_floor":0.95,"gate_min_baseline_clusters":6,"gate_min_selected_clusters":3,"gate_min_disagreement_clusters":2,"week2_min_selected_clusters":10,"standalone_overhead_bp":0.0},"48h_gate":{"stage":"48h_gate","verdict":"KILL","evaluated":true,"failed":["incidence_baseline","incidence_selected","attest:borrow"],"clauses":[{"name":"incidence_baseline","pass":false},{"name":"incidence_selected","pass":false},{"name":"incidence_disagreement","pass":true},{"name":"completeness","pass":true},{"name":"nominal_economics","pass":true},{"name":"incremental_economics","pass":true},{"name":"attest:borrow","pass":false}],"t_confirm_days":null,"stats":{"n_obs":4,"n_challenger":2,"n_units":2,"completeness":1.0,"k":0.5,"baseline_clusters":2,"selected_clusters":2,"disagreement_clusters":2,"q_obs":0.5,"q_n_eff_horizon":360.0,"q_min":0.031289614536683316,"standalone":{"mean":8.0,"bartlett":{"sigma":2.0,"n_eff":2.0,"mde":4.822468247692254,"r_eff":1.0,"n_required":1,"t_required_days":1.0},"weekly_block":{"n_eff":0,"mean":null,"sd":null,"mde":null,"n_required":null,"t_required_days":null},"t_required_days":null},"incremental":{"mean":4.5,"bartlett":{"sigma":3.670452590924207,"n_eff":2.0,"mde":8.850320537195877,"r_eff":1.0,"n_required":8,"t_required_days":8.0},"weekly_block":{"n_eff":0,"mean":null,"sd":null,"mde":null,"n_required":null,"t_required_days":null},"t_required_days":null}}},"week2_checkpoint":null,"week6_decision":null,"final":"KILL"}|}
;;

let test_golden () =
  let s =
    { (sample ~sessions:(0, 2) ~elapsed_days:2.0 (f1_fixture ())) with
      attestations = [ "borrow", None ]
    }
  in
  let r = ok_exn "golden" (run default_config ~gate:s ()) in
  let got = run_to_string default_config r in
  if got <> golden then Printf.printf "got:  %s\n" got;
  check "golden: gate JSON" (got = golden);
  let inp = { stage = Gate_48h; config = default_config; sample = s } in
  let scored = ok_exn "golden score_json" (score_json (input_to_json inp)) in
  check "golden: score_json matches run_to_string" (Yojson.Safe.to_string scored = golden)
;;

let assoc_member key = function
  | `Assoc kvs -> List.assoc key kvs
  | _ -> failwith ("expected object for key " ^ key)
;;

let test_json_roundtrip () =
  (* Every field differs from [default_config], so a dropped key cannot round-trip. *)
  let custom_cfg =
    { normalization = Per_observation
    ; matching = Unit
    ; bartlett_lags = 3
    ; block_sessions = 4
    ; block_calendar_days = 6.5
    ; horizon_days = 150.0
    ; min_confirm_days = 75.0
    ; shadow_days = 35.0
    ; min_n_eff = 25.0
    ; min_blocks = 3
    ; completeness_floor = 0.9
    ; gate_min_baseline_clusters = 5
    ; gate_min_selected_clusters = 2
    ; gate_min_disagreement_clusters = 1
    ; week2_min_selected_clusters = 8
    ; standalone_overhead_bp = 0.75
    }
  in
  let s =
    sample
      ~attestations:[ "borrow", Some true; "execution", Some false; "pending", None ]
      ~sessions:(0, 2)
      ~elapsed_days:2.0
      (f1_fixture ())
  in
  List.iter
    (fun (label, inp) ->
       let raw = Yojson.Safe.to_string (input_to_json inp) in
       let parsed = ok_exn label (input_of_json (Yojson.Safe.from_string raw)) in
       check (label ^ ": input round-trip") (parsed = inp);
       let direct =
         ok_exn (label ^ " direct") (evaluate inp.config inp.stage inp.sample)
       in
       let via_json =
         ok_exn (label ^ " eval_json") (evaluate_json (Yojson.Safe.from_string raw))
       in
       check (label ^ ": evaluate_json matches evaluate") (via_json = direct);
       let scored =
         ok_exn (label ^ " score_json") (score_json (Yojson.Safe.from_string raw))
       in
       check
         (label ^ ": score_json schema and final")
         (assoc_member "schema" scored = `String "live_eval/1"
          && assoc_member "final" scored = `String (verdict_to_string direct.verdict)
          && assoc_member (stage_to_string inp.stage) scored = result_to_json direct))
    [ "roundtrip gate default", { stage = Gate_48h; config = default_config; sample = s }
    ; ( "roundtrip week2 custom"
      , { stage = Week2_checkpoint; config = custom_cfg; sample = s } )
    ; ( "roundtrip week6 custom"
      , { stage = Week6_decision; config = custom_cfg; sample = s } )
    ];
  (* Omitted config and attestations inherit default_config and []; int literals parse as floats. *)
  let minimal =
    Yojson.Safe.from_string
      {|{"stage":"48h_gate","sample":{"obs":[{"session":0,"cluster":0,"challenger":10,"baseline":10,"challenger_risk":1,"baseline_risk":1,"challenger_active":true,"baseline_active":true,"positions_differ":false,"complete":true}],"sessions":[0,1],"elapsed_days":1}}|}
  in
  let inp = ok_exn "minimal standalone" (input_of_json minimal) in
  check "minimal: defaults config" (inp.config = default_config);
  check "minimal: defaults attestations" (inp.sample.attestations = []);
  check "minimal: int literals to float" (inp.sample.elapsed_days = 1.0);
  (* Partial config (as emitted by F1_f2_replay) inherits remaining default_config fields. *)
  let partial =
    Yojson.Safe.from_string
      {|{"stage":"48h_gate","config":{"normalization":"per_observation","matching":"unit"},"sample":{"obs":[{"session":0,"cluster":0,"challenger":2.5,"baseline":1.0,"challenger_risk":1.0,"baseline_risk":1.0,"challenger_active":true,"baseline_active":true,"positions_differ":true,"complete":true}],"sessions":[0,2],"elapsed_days":2.0,"attestations":[]}}|}
  in
  let inp_p = ok_exn "partial config" (input_of_json partial) in
  check
    "partial config: overrides only specified keys"
    (inp_p.config
     = { default_config with normalization = Per_observation; matching = Unit });
  (* Week 6 promotion through score_json. *)
  let w6_sample =
    sample
      ~attestations:attest
      ~sessions:(0, 30)
      ~elapsed_days:42.0
      (shadow
         ~seed:11
         ~sessions:30
         ~per:4
         ~p_select:0.6
         ~sel_mean:10.0
         ~rej_mean:(-5.0)
         ~sd:8.0)
  in
  let w6_inp = { stage = Week6_decision; config = default_config; sample = w6_sample } in
  let w6_scored = ok_exn "week6 score_json" (score_json (input_to_json w6_inp)) in
  check
    "week6 score_json: final PROMOTE and earlier stages null"
    (assoc_member "final" w6_scored = `String "PROMOTE"
     && assoc_member "48h_gate" w6_scored = `Null
     && assoc_member "week2_checkpoint" w6_scored = `Null)
;;

let test_json_validation () =
  let valid_obs =
    `Assoc
      [ "session", `Int 0
      ; "cluster", `Int 0
      ; "challenger", `Float 1.0
      ; "baseline", `Float 1.0
      ; "challenger_risk", `Float 1.0
      ; "baseline_risk", `Float 1.0
      ; "challenger_active", `Bool true
      ; "baseline_active", `Bool true
      ; "positions_differ", `Bool false
      ; "complete", `Bool true
      ]
  in
  let valid_sample =
    `Assoc
      [ "obs", `List [ valid_obs ]
      ; "sessions", `List [ `Int 0; `Int 2 ]
      ; "elapsed_days", `Float 2.0
      ; "attestations", `List [ `Assoc [ "name", `String "borrow"; "value", `Bool true ] ]
      ]
  in
  let valid_standalone =
    `Assoc
      [ "stage", `String "48h_gate"
      ; "config", `Assoc [ "wall_z", `Float 3.41 ]
      ; "sample", valid_sample
      ]
  in
  let is_invalid = function
    | Invalid_json _ -> true
    | _ -> false
  in
  let is_non_finite = function
    | Non_finite _ -> true
    | _ -> false
  in
  let is_bad_config = function
    | Bad_config _ -> true
    | _ -> false
  in
  check "json valid baseline parses" (Result.is_ok (input_of_json valid_standalone));
  (* Frozen wall_z checks. *)
  expect_err
    "json: wall_z tampered (2.0)"
    is_bad_config
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; "config", `Assoc [ "wall_z", `Float 2.0 ]
           ; "sample", valid_sample
           ]));
  expect_err
    "json: wall_z tampered (3.42)"
    is_bad_config
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; "config", `Assoc [ "wall_z", `Float 3.42 ]
           ; "sample", valid_sample
           ]));
  expect_err
    "json: wall_z NaN"
    is_non_finite
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; "config", `Assoc [ "wall_z", `Float Float.nan ]
           ; "sample", valid_sample
           ]));
  expect_err
    "json: wall_z wrong type"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; "config", `Assoc [ "wall_z", `String "3.41" ]
           ; "sample", valid_sample
           ]));
  (* Duplicate keys at every level. *)
  expect_err
    "json: duplicate root key"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; "stage", `String "week2_checkpoint"
           ; "sample", valid_sample
           ]));
  expect_err
    "json: duplicate config key"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; "config", `Assoc [ "bartlett_lags", `Int 5; "bartlett_lags", `Int 3 ]
           ; "sample", valid_sample
           ]));
  expect_err
    "json: duplicate sample key"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; ( "sample"
             , `Assoc
                 [ "obs", `List [ valid_obs ]
                 ; "sessions", `List [ `Int 0; `Int 2 ]
                 ; "elapsed_days", `Float 2.0
                 ; "elapsed_days", `Float 3.0
                 ] )
           ]));
  expect_err
    "json: duplicate obs key"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; ( "sample"
             , `Assoc
                 [ ( "obs"
                   , `List
                       [ `Assoc
                           [ "session", `Int 0
                           ; "session", `Int 1
                           ; "cluster", `Int 0
                           ; "challenger", `Float 1.0
                           ; "baseline", `Float 1.0
                           ; "challenger_risk", `Float 1.0
                           ; "baseline_risk", `Float 1.0
                           ; "challenger_active", `Bool true
                           ; "baseline_active", `Bool true
                           ; "positions_differ", `Bool false
                           ; "complete", `Bool true
                           ]
                       ] )
                 ; "sessions", `List [ `Int 0; `Int 2 ]
                 ; "elapsed_days", `Float 2.0
                 ] )
           ]));
  expect_err
    "json: duplicate attestation key"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; ( "sample"
             , `Assoc
                 [ "obs", `List [ valid_obs ]
                 ; "sessions", `List [ `Int 0; `Int 2 ]
                 ; "elapsed_days", `Float 2.0
                 ; ( "attestations"
                   , `List
                       [ `Assoc
                           [ "name", `String "borrow"
                           ; "value", `Bool true
                           ; "value", `Bool false
                           ]
                       ] )
                 ] )
           ]));
  expect_err
    "json: duplicate wrapper key"
    is_invalid
    (input_of_json
       (`Assoc
           [ "schema", `String "f1_f2_replay/1"
           ; "live_eval", valid_standalone
           ; "live_eval", valid_standalone
           ]));
  (* Unknown keys at every level. *)
  expect_err
    "json: unknown root key"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"; "sample", valid_sample; "extra", `Bool true ]));
  expect_err
    "json: unknown config key"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; "config", `Assoc [ "bogus", `Int 1 ]
           ; "sample", valid_sample
           ]));
  expect_err
    "json: unknown sample key"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; ( "sample"
             , `Assoc
                 [ "obs", `List [ valid_obs ]
                 ; "sessions", `List [ `Int 0; `Int 2 ]
                 ; "elapsed_days", `Float 2.0
                 ; "extra", `Null
                 ] )
           ]));
  expect_err
    "json: unknown obs key"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; ( "sample"
             , `Assoc
                 [ ( "obs"
                   , `List
                       [ `Assoc
                           [ "session", `Int 0
                           ; "cluster", `Int 0
                           ; "challenger", `Float 1.0
                           ; "baseline", `Float 1.0
                           ; "challenger_risk", `Float 1.0
                           ; "baseline_risk", `Float 1.0
                           ; "challenger_active", `Bool true
                           ; "baseline_active", `Bool true
                           ; "positions_differ", `Bool false
                           ; "complete", `Bool true
                           ; "extra", `Int 0
                           ]
                       ] )
                 ; "sessions", `List [ `Int 0; `Int 2 ]
                 ; "elapsed_days", `Float 2.0
                 ] )
           ]));
  expect_err
    "json: unknown attestation key"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; ( "sample"
             , `Assoc
                 [ "obs", `List [ valid_obs ]
                 ; "sessions", `List [ `Int 0; `Int 2 ]
                 ; "elapsed_days", `Float 2.0
                 ; ( "attestations"
                   , `List
                       [ `Assoc
                           [ "name", `String "borrow"
                           ; "value", `Bool true
                           ; "extra", `String "x"
                           ]
                       ] )
                 ] )
           ]));
  expect_err
    "json: unknown wrapper key"
    is_invalid
    (input_of_json
       (`Assoc
           [ "schema", `String "f1_f2_replay/1"
           ; "finalist", `String "F1"
           ; "live_eval", valid_standalone
           ; "bogus", `Int 1
           ]));
  expect_err
    "json: wrapper F1 rejects F2-only key"
    is_invalid
    (input_of_json
       (`Assoc
           [ "schema", `String "f1_f2_replay/1"
           ; "finalist", `String "F1"
           ; "live_eval", valid_standalone
           ; "calibration", `Assoc []
           ]));
  expect_err
    "json: unsupported wrapper schema"
    is_invalid
    (input_of_json
       (`Assoc [ "schema", `String "other/1"; "live_eval", valid_standalone ]));
  expect_err
    "json: live_eval without schema"
    is_invalid
    (input_of_json (`Assoc [ "live_eval", valid_standalone ]));
  (* Wrapper finalist and outcome. *)
  let wrapper ?(finalist = Some (`String "F1")) ?(outcome = `String "pass") le =
    `Assoc
      ([ "schema", `String "f1_f2_replay/1" ]
       @ Option.fold ~none:[] ~some:(fun f -> [ "finalist", f ]) finalist
       @ [ "outcome", outcome; "live_eval", le ])
  in
  check
    "json: minimal F1 wrapper parses like its live_eval"
    (input_of_json (wrapper valid_standalone) = input_of_json valid_standalone);
  expect_err
    "json: wrapper without finalist"
    is_invalid
    (input_of_json (wrapper ~finalist:None valid_standalone));
  expect_err
    "json: wrapper unknown finalist"
    is_invalid
    (input_of_json (wrapper ~finalist:(Some (`String "F3")) valid_standalone));
  expect_err
    "json: wrapper unknown outcome"
    is_invalid
    (input_of_json (wrapper ~outcome:(`String "maybe") valid_standalone));
  expect_err
    "json: wrapper F2 with F1 endpoint definitions"
    is_bad_config
    (input_of_json (wrapper ~finalist:(Some (`String "F2")) valid_standalone));
  expect_err
    "json: wrapper with tampered live_eval wall_z"
    is_bad_config
    (input_of_json
       (wrapper
          (`Assoc
              [ "stage", `String "48h_gate"
              ; "config", `Assoc [ "wall_z", `Float 3.4 ]
              ; "sample", valid_sample
              ])));
  (* Non-finite floats in config, sample and obs. *)
  expect_err
    "json: non-finite config horizon_days"
    is_non_finite
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; "config", `Assoc [ "horizon_days", `Float Float.infinity ]
           ; "sample", valid_sample
           ]));
  expect_err
    "json: non-finite elapsed_days"
    is_non_finite
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; ( "sample"
             , `Assoc
                 [ "obs", `List [ valid_obs ]
                 ; "sessions", `List [ `Int 0; `Int 2 ]
                 ; "elapsed_days", `Float Float.neg_infinity
                 ] )
           ]));
  expect_err
    "json: non-finite obs challenger"
    is_non_finite
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; ( "sample"
             , `Assoc
                 [ ( "obs"
                   , `List
                       [ `Assoc
                           [ "session", `Int 0
                           ; "cluster", `Int 0
                           ; "challenger", `Float Float.nan
                           ; "baseline", `Float 1.0
                           ; "challenger_risk", `Float 1.0
                           ; "baseline_risk", `Float 1.0
                           ; "challenger_active", `Bool true
                           ; "baseline_active", `Bool true
                           ; "positions_differ", `Bool false
                           ; "complete", `Bool true
                           ]
                       ] )
                 ; "sessions", `List [ `Int 0; `Int 2 ]
                 ; "elapsed_days", `Float 2.0
                 ] )
           ]));
  expect_err
    "json: null obs baseline (the emitters' non-finite) is Non_finite"
    is_non_finite
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; ( "sample"
             , `Assoc
                 [ ( "obs"
                   , `List
                       [ `Assoc
                           [ "session", `Int 0
                           ; "cluster", `Int 0
                           ; "challenger", `Float 1.0
                           ; "baseline", `Null
                           ; "challenger_risk", `Float 1.0
                           ; "baseline_risk", `Float 1.0
                           ; "challenger_active", `Bool true
                           ; "baseline_active", `Bool true
                           ; "positions_differ", `Bool false
                           ; "complete", `Bool true
                           ]
                       ] )
                 ; "sessions", `List [ `Int 0; `Int 2 ]
                 ; "elapsed_days", `Float 2.0
                 ] )
           ]));
  (* Type & enum errors. *)
  expect_err
    "json: unknown stage"
    is_invalid
    (input_of_json (`Assoc [ "stage", `String "week99"; "sample", valid_sample ]));
  expect_err
    "json: null config rejected"
    is_invalid
    (input_of_json
       (`Assoc [ "stage", `String "48h_gate"; "config", `Null; "sample", valid_sample ]));
  expect_err
    "json: float where int required"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; "config", `Assoc [ "bartlett_lags", `Float 5.0 ]
           ; "sample", valid_sample
           ]));
  expect_err
    "json: bad sessions length"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; ( "sample"
             , `Assoc
                 [ "obs", `List [ valid_obs ]
                 ; "sessions", `List [ `Int 0 ]
                 ; "elapsed_days", `Float 2.0
                 ] )
           ]));
  expect_err
    "json: bad attestation value type"
    is_invalid
    (input_of_json
       (`Assoc
           [ "stage", `String "48h_gate"
           ; ( "sample"
             , `Assoc
                 [ "obs", `List [ valid_obs ]
                 ; "sessions", `List [ `Int 0; `Int 2 ]
                 ; "elapsed_days", `Float 2.0
                 ; ( "attestations"
                   , `List [ `Assoc [ "name", `String "borrow"; "value", `String "yes" ] ]
                   )
                 ] )
           ]));
  (* Domain error propagated through evaluate_json and score_json. *)
  let empty_obs_json =
    `Assoc
      [ "stage", `String "48h_gate"
      ; ( "sample"
        , `Assoc
            [ "obs", `List []
            ; "sessions", `List [ `Int 0; `Int 2 ]
            ; "elapsed_days", `Float 2.0
            ] )
      ]
  in
  check "json: empty obs parses as input" (Result.is_ok (input_of_json empty_obs_json));
  expect_err
    "json: empty obs evaluate_json"
    (( = ) Empty_sample)
    (evaluate_json empty_obs_json);
  expect_err "json: empty obs score_json" (( = ) Empty_sample) (score_json empty_obs_json)
;;

(* End-to-end round-trip against Mmfabric.F1_f2_replay's exact F1 and F2 report JSONs. *)
let test_f1_f2_replay_payloads () =
  let module R = Mmfabric.F1_f2_replay in
  let module W = Mmfabric.Alpaca_wire in
  let module G = W.Receipt_gate in
  let module F1 = Mmfabric.F1_exhaustion in
  let module F2 = Mmfabric.F2_options in
  let s_ns = W.ns_per_s in
  let ms_ns = s_ns / 1000 in
  let ts str =
    match W.parse_rfc3339 str with
    | Ok ns -> ns
    | Error e -> failwith ("bad test timestamp: " ^ e)
  in
  let mk_quote ?(bid_size = 10) ?(ask_size = 10) symbol ~t ~mid ~half : W.quote_obs =
    { symbol
    ; exchange_ns = t
    ; receipt_ns = t + ms_ns
    ; bid = mid -. half
    ; bid_size
    ; ask = mid +. half
    ; ask_size
    }
  in
  let mk_trade ?(cond = "I") ?(venue = "C") symbol ~t ~price ~size : W.trade_obs =
    { symbol
    ; exchange_ns = t
    ; receipt_ns = t + ms_ns
    ; price
    ; size
    ; conditions = [ cond ]
    ; venue
    }
  in
  let healthy_tally ?subscribed_quotes () : R.tally =
    { lines = 1
    ; envelopes = 1
    ; malformed_envelopes = 0
    ; undecodable_frames = 0
    ; quotes = 0
    ; trades = 0
    ; corrections = 0
    ; cancels = 0
    ; controls = 0
    ; server_errors = []
    ; disconnects = 0
    ; outside_sessions = 0
    ; mono_regressions = 0
    ; subscribed_quotes
    }
  in
  let healthy_stats = G.stats (G.create ()) in
  (* ---- F1 exact payload from F1_f2_replay.f1_gate ---- *)
  let open1 = ts "2024-06-03T13:30:00Z" in
  let open2 = ts "2024-06-04T13:30:00Z" in
  let minute open_ m = open_ + (m * 60 * s_ns) in
  let f1_plan_json =
    {|{"sessions":[{"open":"2024-06-03T13:30:00Z"},{"open":"2024-06-04T13:30:00Z"}],
       "params":{"half_life_s":60,"kappa":0.5,"kappa_f":6,"lambda_a":2,"lambda_e":0.5,"sigma_a":1,"sigma_e":1,"sigma_f":1,
                 "theta_a":3,"theta_e":0.5,"theta_f":1,"r_a":0.2,"r_e":0.8,"r_f":0.5},
       "vbar":{"CAT":3000,"JPM":3000},"risk_scale":{"CAT":1,"JPM":1},
       "borrow":{"XLI":"verified","XLF":"verified"},"execution_capacity":"verified"}|}
  in
  let f1_plan =
    match R.f1_plan_of_json (Yojson.Safe.from_string f1_plan_json) with
    | Ok p -> p
    | Error e -> failwith ("f1_plan_of_json: " ^ e)
  in
  let f1_cfg = F1.default_config in
  let vbar = 3000.0 in
  let half = 0.005 in
  let n_plan = 206 in
  let rho = F1.rho f1_plan.params in
  let step_plan scen j : F1.regime * float * int * bool =
    let a_r = j mod 5 = 0 in
    match scen with
    | `Exhaustion ->
      if j <= 48
      then Active, 0.2, 3, a_r
      else if j <= 66
      then Active, 1.5, 3, a_r
      else if j mod 2 = 1
      then Exhausted, 0.1, 1, j mod 5 <> 0
      else Exhausted, 0.0, 0, false
    | `Permanent ->
      let q = if j >= 37 && j <= 60 then 0.3 else 0.0 in
      Fundamental, q, 1, j mod 2 = 1
    | `Ongoing ->
      let q = if (j >= 49 && j <= 60) || (j >= 85 && j <= 114) then 1.5 else 0.2 in
      Active, q, 3, a_r
  in
  let d_path scen =
    let p = ref 0.0
    and i = ref 0.0 in
    Array.init n_plan (fun j0 ->
      let z, q, _, _ = step_plan scen (j0 + 1) in
      let kappa, lambda =
        match z with
        | Active -> f1_plan.params.kappa, f1_plan.params.lambda_a
        | Exhausted -> f1_plan.params.kappa, f1_plan.params.lambda_e
        | Fundamental -> f1_plan.params.kappa_f, 0.0
      in
      p := !p +. (kappa *. q);
      i := (rho *. !i) +. (lambda *. q);
      !p +. !i)
  in
  let px (pair : F1.pair) = if pair.stock = "CAT" then 350.0, 130.0 else 200.0, 45.0 in
  let f1_episode_obs scen (pair : F1.pair) ~t0 =
    let stock_px, hedge_px = px pair in
    let a = t0 - f1_cfg.lookback_ns in
    let n_s = int_of_float (Float.floor (f1_cfg.notional /. stock_px)) in
    let to_mid d = stock_px -. (d *. f1_cfg.notional /. (10_000.0 *. float_of_int n_s)) in
    let path = d_path scen in
    let tick = s_ns / 2 in
    let qs =
      List.init 140 (fun k ->
        mk_quote pair.stock ~t:(a - (70 * s_ns) + (k * tick)) ~mid:stock_px ~half)
      @ List.concat
          (List.init n_plan (fun j0 ->
             let _, _, _, r = step_plan scen (j0 + 1) in
             let lo = a + (j0 * f1_cfg.bin_ns) in
             List.init 10 (fun k ->
               let bid_size = if r && k >= 3 then 15 else 10 in
               mk_quote
                 ~bid_size
                 pair.stock
                 ~t:(lo + (k * tick))
                 ~mid:(to_mid path.(j0))
                 ~half)))
    in
    let qh =
      List.init
        (140 + (n_plan * 10))
        (fun k ->
           mk_quote pair.hedge ~t:(a - (70 * s_ns) + (k * tick)) ~mid:hedge_px ~half)
    in
    let ts =
      List.concat
        (List.init n_plan (fun j0 ->
           let _, q, n, _ = step_plan scen (j0 + 1) in
           let lo = a + (j0 * f1_cfg.bin_ns) in
           let m = to_mid path.(j0) in
           let sell_vol = int_of_float (Float.round (q *. vbar)) in
           if n = 0
           then []
           else if sell_vol = 0
           then
             [ mk_trade pair.stock ~t:(lo + s_ns) ~price:(m -. half) ~size:100
             ; mk_trade pair.stock ~t:(lo + (1500 * ms_ns)) ~price:(m +. half) ~size:100
             ]
           else
             List.init n (fun k ->
               mk_trade
                 pair.stock
                 ~t:(lo + s_ns + (k * 100 * ms_ns))
                 ~price:(m -. half)
                 ~size:(sell_vol / n))))
    in
    qs @ qh, ts
  in
  let f1_parts =
    List.map
      (fun (scen, pair, t0) -> f1_episode_obs scen pair ~t0)
      [ `Exhaustion, F1.cat_xli, minute open1 60
      ; `Permanent, F1.jpm_xlf, minute open1 120
      ; `Ongoing, F1.cat_xli, minute open1 210
      ; `Exhaustion, F1.jpm_xlf, minute open1 300
      ; `Exhaustion, F1.jpm_xlf, minute open2 60
      ; `Permanent, F1.cat_xli, minute open2 150
      ; `Ongoing, F1.jpm_xlf, minute open2 240
      ]
  in
  let f1_sip : R.stream =
    { feed = Sip
    ; quotes = List.concat_map fst f1_parts
    ; trades = List.concat_map snd f1_parts
    ; health = healthy_stats
    ; tally = healthy_tally ()
    ; problems = []
    }
  in
  let f1_report = R.f1_gate f1_plan ~sip:f1_sip in
  check "F1 replay: report outcome pass" (f1_report.outcome = R.Pass);
  let f1_raw = Yojson.Safe.to_string f1_report.json in
  let f1_wrapper = Yojson.Safe.from_string f1_raw in
  let f1_standalone = assoc_member "live_eval" f1_wrapper in
  let f1_inp_wrap = ok_exn "F1 wrapper input" (input_of_json f1_wrapper) in
  let f1_inp_only = ok_exn "F1 standalone input" (input_of_json f1_standalone) in
  check "F1 replay: wrapper and standalone parse identically" (f1_inp_wrap = f1_inp_only);
  check
    "F1 replay: config is Per_challenger_trade + Risk_matched"
    (f1_inp_wrap.config = default_config && f1_inp_wrap.stage = Gate_48h);
  let f1_res_wrap = ok_exn "F1 wrapper eval" (evaluate_json f1_wrapper) in
  let f1_res_only = ok_exn "F1 standalone eval" (evaluate_json f1_standalone) in
  check "F1 replay: evaluate_json agrees wrapper vs standalone" (f1_res_wrap = f1_res_only);
  check
    "F1 replay: 48h gate passes to CONTINUE with 7/3/4 episodes"
    (f1_res_wrap.verdict = Continue
     && f1_res_wrap.failed = []
     && f1_res_wrap.stats.n_obs = 7
     && f1_res_wrap.stats.n_challenger = 3
     && f1_res_wrap.stats.baseline_clusters = 7
     && f1_res_wrap.stats.selected_clusters = 3
     && f1_res_wrap.stats.disagreement_clusters = 4);
  let f1_scored_wrap = ok_exn "F1 wrapper score" (score_json f1_wrapper) in
  let f1_scored_only = ok_exn "F1 standalone score" (score_json f1_standalone) in
  check
    "F1 replay: score_json wrapper matches standalone"
    (Yojson.Safe.to_string f1_scored_wrap = Yojson.Safe.to_string f1_scored_only);
  check
    "F1 replay: score_json matches run_to_json"
    (let r =
       ok_exn "F1 direct run" (run f1_inp_wrap.config ~gate:f1_inp_wrap.sample ())
     in
     Yojson.Safe.to_string f1_scored_wrap = run_to_string f1_inp_wrap.config r);
  (* Tampering with the emitted live_eval: a mismatched frozen wall_z, or F2's endpoint
     definitions under an F1 report. *)
  let with_live_eval_config extra =
    match f1_wrapper with
    | `Assoc kvs ->
      `Assoc
        (List.map
           (fun (k, v) ->
              match k, v with
              | "live_eval", `Assoc le ->
                ( k
                , `Assoc
                    (List.map
                       (fun (k', v') ->
                          match k', v' with
                          | "config", `Assoc c -> k', `Assoc (c @ extra)
                          | _ -> k', v')
                       le) )
              | _ -> k, v)
           kvs)
    | _ -> failwith "F1 report is not an object"
  in
  check
    "F1 replay: explicit frozen wall_z still parses"
    (input_of_json (with_live_eval_config [ "wall_z", `Float wall_z ]) = Ok f1_inp_wrap);
  expect_err
    "F1 replay: mismatched wall_z rejected"
    (function
      | Bad_config _ -> true
      | _ -> false)
    (score_json (with_live_eval_config [ "wall_z", `Float 3.0 ]));
  expect_err
    "F1 replay: duplicated live_eval normalization rejected"
    (function
      | Invalid_json _ -> true
      | _ -> false)
    (input_of_json (with_live_eval_config [ "normalization", `String "per_observation" ]));
  (* Unhealthy SIP feed yields outcome=machinery_failed and attest:feed_health Kill. *)
  let f1_unhealthy =
    R.f1_gate
      f1_plan
      ~sip:{ f1_sip with health = { healthy_stats with slow_client_407 = 1 } }
  in
  check
    "F1 unhealthy: outcome machinery_failed"
    (f1_unhealthy.outcome = R.Machinery_failed);
  let f1_bad_res = ok_exn "F1 unhealthy eval" (evaluate_json f1_unhealthy.json) in
  check
    "F1 unhealthy: live_eval kills on attest:feed_health"
    (f1_bad_res.verdict = Kill && f1_bad_res.failed = [ "attest:feed_health" ]);
  (* ---- F2 exact payload from F1_f2_replay.f2_gate_windows ---- *)
  let f2_cfg = F2.default_config in
  let expiry = ts "2024-07-03T20:00:00Z" in
  let tau_ref = F2.year_fraction ~from_ns:open1 ~to_ns:expiry in
  let mk_contract symbol right strike : F2.contract =
    { symbol; underlying = "AAPL"; strike; expiry_ns = expiry; right; multiplier = 100.0 }
  in
  let c200 = mk_contract "AAPL240703C00200000" Call 200.0 in
  let c210 = mk_contract "AAPL240703C00210000" Call 210.0 in
  let p190 = mk_contract "AAPL240703P00190000" Put 190.0 in
  let contracts = [ c200; c210; p190 ] in
  let window_at day k =
    F2.make_window
      f2_cfg
      ~t0:(day + ((60 + (k * 15)) * 60 * s_ns))
      ~underlying:"AAPL"
      ~etf:"XLK"
  in
  let f2_schedule =
    [ `Directional, window_at open1 0
    ; `Directional, window_at open1 2
    ; `Directional, window_at open2 0
    ; `Disguised, window_at open2 1
    ; `Fast_hedge, window_at open2 2
    ]
  in
  let f2_sessions =
    List.map
      (fun day ->
         let ws =
           List.filter_map
             (fun (_, (w : F2.window)) ->
                if w.t0 >= day && w.t0 < day + (86_400 * s_ns) then Some w else None)
             f2_schedule
         in
         let first = List.hd ws in
         let last = List.hd (List.rev ws) in
         { R.open_ns = first.t0 - (10 * s_ns); close_ns = last.exit_ + (10 * s_ns) })
      [ open1; open2 ]
  in
  let jumps =
    List.filter_map
      (fun (kind, (w : F2.window)) ->
         match kind with
         | `Directional -> Some (w.entry + (60 * s_ns))
         | `Fast_hedge -> Some (w.t0 + (201 * s_ns) + (s_ns / 2))
         | `Disguised -> None)
      f2_schedule
  in
  let spot t =
    let k = List.length (List.filter (fun j -> j <= t) jumps) in
    200.0 *. (1.005 ** float_of_int k)
  in
  let opt_mid (c : F2.contract) t =
    let raw =
      F2.bs_price c.right ~spot:(spot t) ~strike:c.strike ~tau:tau_ref ~sigma:0.3
    in
    Float.round (raw *. 100.0) /. 100.0
  in
  let f2_ticks =
    let tick = s_ns / 2 in
    List.concat_map
      (fun (ses : R.session) ->
         List.init
           ((ses.close_ns - ses.open_ns) / tick)
           (fun k -> ses.open_ns + (k * tick)))
      f2_sessions
  in
  let f2_sip_q =
    List.concat_map
      (fun t ->
         [ mk_quote "AAPL" ~t ~mid:(spot t) ~half:0.005
         ; mk_quote "XLK" ~t ~mid:220.0 ~half:0.005
         ])
      f2_ticks
  in
  let f2_opra_q =
    List.concat_map
      (fun t ->
         List.map
           (fun c -> mk_quote c.F2.symbol ~t ~mid:(opt_mid c t) ~half:0.05)
           contracts)
      f2_ticks
  in
  let opt_trade ?(cond = "I") ?(venue = "C") (c : F2.contract) t ~side =
    let m = opt_mid c t in
    let price =
      match side with
      | `Buy -> m +. 0.05
      | `Sell -> m -. 0.05
      | `Mid -> m
    in
    mk_trade ~cond ~venue c.symbol ~t ~price ~size:10
  in
  let f2_opra_t =
    List.concat_map
      (fun (kind, (w : F2.window)) ->
         let at k = w.t0 + (10 * s_ns) + (k * 7 * s_ns) in
         match kind with
         | `Directional | `Fast_hedge ->
           List.init 40 (fun k ->
             opt_trade ~cond:(if k mod 8 = 0 then "S" else "I") c200 (at k) ~side:`Buy)
         | `Disguised ->
           List.concat
             (List.init 20 (fun k ->
                [ opt_trade c200 (at k) ~side:`Buy
                ; opt_trade ~venue:"X" c210 (at k + (10 * ms_ns)) ~side:`Sell
                ; opt_trade ~cond:"f" c200 (at k + (3 * s_ns)) ~side:`Buy
                ; opt_trade ~cond:"k" ~venue:"X" p190 (at k + (3 * s_ns)) ~side:`Sell
                ]))
           @ [ opt_trade ~cond:"A" c200 (at 30) ~side:`Buy
             ; opt_trade ~cond:"a" c200 (at 31) ~side:`Buy
             ; opt_trade c200 (at 32) ~side:`Mid
             ])
      f2_schedule
  in
  let f2_plan : R.f2_plan =
    { sessions = f2_sessions; pairs = [ "AAPL", "XLK" ]; contracts; notional = 10_000.0 }
  in
  let f2_sip : R.stream =
    { feed = Sip
    ; quotes = f2_sip_q
    ; trades = []
    ; health = healthy_stats
    ; tally = healthy_tally ()
    ; problems = []
    }
  in
  let f2_opra : R.stream =
    { feed = Opra
    ; quotes = f2_opra_q
    ; trades = f2_opra_t
    ; health = healthy_stats
    ; tally = healthy_tally ~subscribed_quotes:960 ()
    ; problems = []
    }
  in
  let windows day =
    List.filter_map
      (fun (_, (w : F2.window)) ->
         if w.t0 >= day && w.t0 < day + (86_400 * s_ns) then Some w else None)
      f2_schedule
  in
  let f2_report =
    R.f2_gate_windows
      f2_plan
      ~session1:(windows open1)
      ~session2:(windows open2)
      ~sip:f2_sip
      ~opra:f2_opra
  in
  check "F2 replay: report outcome pass" (f2_report.outcome = R.Pass);
  let f2_raw = Yojson.Safe.to_string f2_report.json in
  let f2_wrapper = Yojson.Safe.from_string f2_raw in
  let f2_standalone = assoc_member "live_eval" f2_wrapper in
  let f2_inp_wrap = ok_exn "F2 wrapper input" (input_of_json f2_wrapper) in
  let f2_inp_only = ok_exn "F2 standalone input" (input_of_json f2_standalone) in
  check "F2 replay: wrapper and standalone parse identically" (f2_inp_wrap = f2_inp_only);
  check
    "F2 replay: config is Per_observation + Unit"
    (f2_inp_wrap.config
     = { default_config with normalization = Per_observation; matching = Unit }
     && f2_inp_wrap.stage = Gate_48h);
  let f2_res = ok_exn "F2 wrapper eval" (evaluate_json f2_wrapper) in
  check
    "F2 replay: 3 session-two obs, 1 selected, 2 disagreements, positive economics"
    (f2_res.stats.n_obs = 3
     && f2_res.stats.n_challenger = 1
     && f2_res.stats.disagreement_clusters = 2
     && positive_means f2_res.stats);
  check
    "F2 replay: small 3-window fixture fails only incidence floors, all attestations pass"
    (f2_res.verdict = Kill
     && f2_res.failed = [ "incidence_baseline"; "incidence_selected" ]);
  let f2_scored_wrap = ok_exn "F2 wrapper score" (score_json f2_wrapper) in
  let f2_scored_only = ok_exn "F2 standalone score" (score_json f2_standalone) in
  check
    "F2 replay: score_json wrapper matches standalone"
    (Yojson.Safe.to_string f2_scored_wrap = Yojson.Safe.to_string f2_scored_only);
  (* Short OPRA roster fails attest:subscribed_all in live_eval as well as Gate A. *)
  let f2_short =
    R.f2_gate_windows
      f2_plan
      ~session1:(windows open1)
      ~session2:(windows open2)
      ~sip:f2_sip
      ~opra:{ f2_opra with tally = healthy_tally ~subscribed_quotes:959 () }
  in
  let f2_short_res = ok_exn "F2 short eval" (evaluate_json f2_short.json) in
  check
    "F2 short roster: attest:subscribed_all fails"
    (List.mem "attest:subscribed_all" f2_short_res.failed)
;;

let () =
  test_constants ();
  test_bartlett ();
  test_f1_means ();
  test_unit_matching ();
  test_weekly_blocks ();
  test_validation ();
  test_gate ();
  test_week2 ();
  test_week6 ();
  test_disagreement ();
  test_invariance ();
  test_run ();
  test_golden ();
  test_json_roundtrip ();
  test_json_validation ();
  test_f1_f2_replay_payloads ();
  if !failures > 0
  then (
    Printf.printf "%d failure(s)\n" !failures;
    exit 1)
  else print_endline "all live_eval checks passed"
;;

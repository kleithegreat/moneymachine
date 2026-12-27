(* Study D: GEFS .idx Parser, Provenance Receipt Separation, & Synthetic Calibration Probe.
   Offline synthetic checks per wiki/research/weather-markets/index.md and
   audit/context/2026-12-13-wave10-probes.md.
   Zero real weather outcomes, zero network calls, zero post-2026-10-31 data. *)

open Gefs_idx

(* Synthetic 31-member ensemble calibration check:
   Raw empirical GEFS bracket probabilities vs causal EMOS / variance-inflated Gaussian.
   Zero real weather outcomes. *)

let gauss rng =
  let s = ref 0.0 in
  for _ = 1 to 12 do
    s := !s +. Random.State.float rng 1.0
  done;
  !s -. 6.0
;;

let norm_cdf x = 0.5 *. Float.erfc (-.x /. sqrt 2.0)

type station_day =
  { day_idx : int
  ; members_f : float array (* 31 members: gec00 + gep01..30 *)
  ; bracket_edges_f : float array (* 5 interior cutpoints -> 6 exhaustive brackets *)
  ; observed_tmax_f : float
  }

let ensemble_stats members =
  let n = float (Array.length members) in
  let mean = Array.fold_left ( +. ) 0.0 members /. n in
  let var =
    Array.fold_left
      (fun acc x ->
         let d = x -. mean in
         acc +. (d *. d))
      0.0
      members
    /. (n -. 1.0)
  in
  mean, var
;;

let bracket_index edges y =
  let k = Array.length edges in
  let rec loop i = if i >= k then k else if y < edges.(i) then i else loop (i + 1) in
  loop 0
;;

let raw_empirical_probs ~edges members =
  let k = Array.length edges + 1 in
  let counts = Array.make k 0.0 in
  let n = float (Array.length members) in
  Array.iter
    (fun x ->
       let idx = bracket_index edges x in
       counts.(idx) <- counts.(idx) +. 1.0)
    members;
  Array.map (fun c -> c /. n) counts
;;

type emos_model =
  { a : float
  ; b : float
  ; c : float
  ; d : float
  }

let fit_emos (train : station_day array) =
  let n = float (Array.length train) in
  let stats = Array.map (fun d -> ensemble_stats d.members_f) train in
  let mx = Array.fold_left (fun acc (m, _) -> acc +. m) 0.0 stats /. n in
  let my = Array.fold_left (fun acc d -> acc +. d.observed_tmax_f) 0.0 train /. n in
  let sxx = ref 0.0 in
  let sxy = ref 0.0 in
  for i = 0 to Array.length train - 1 do
    let dx = fst stats.(i) -. mx in
    let dy = train.(i).observed_tmax_f -. my in
    sxx := !sxx +. (dx *. dx);
    sxy := !sxy +. (dx *. dy)
  done;
  let b = if !sxx < 1e-9 then 1.0 else !sxy /. !sxx in
  let a = my -. (b *. mx) in
  (* Variance-inflated Gaussian calibration: sigma^2 = c + d * s^2, fit by OLS of
     squared residuals on ensemble variance with positive-variance floors. *)
  let mv = Array.fold_left (fun acc (_, v) -> acc +. v) 0.0 stats /. n in
  let r2 =
    Array.init (Array.length train) (fun i ->
      let err = train.(i).observed_tmax_f -. (a +. (b *. fst stats.(i))) in
      err *. err)
  in
  let mr2 = Array.fold_left ( +. ) 0.0 r2 /. n in
  let svv = ref 0.0 in
  let svr = ref 0.0 in
  for i = 0 to Array.length train - 1 do
    let dv = snd stats.(i) -. mv in
    let dr = r2.(i) -. mr2 in
    svv := !svv +. (dv *. dv);
    svr := !svr +. (dv *. dr)
  done;
  let d_raw = if !svv < 1e-9 then 1.0 else !svr /. !svv in
  let d = max 1.0 d_raw in
  let c = max 0.25 (mr2 -. (d *. mv)) in
  { a; b; c; d }
;;

let emos_probs model ~edges members =
  let mean, var = ensemble_stats members in
  let mu = model.a +. (model.b *. mean) in
  let sigma = sqrt (max 0.25 (model.c +. (model.d *. var))) in
  let n_edges = Array.length edges in
  let probs = Array.make (n_edges + 1) 0.0 in
  let prev = ref 0.0 in
  for i = 0 to n_edges - 1 do
    let cdf = norm_cdf ((edges.(i) -. mu) /. sigma) in
    probs.(i) <- max 0.0 (cdf -. !prev);
    prev := cdf
  done;
  probs.(n_edges) <- max 0.0 (1.0 -. !prev);
  probs
;;

type calibration_scores =
  { n_days : int
  ; brier : float
  ; log_score : float
  }

let evaluate_probs ~eps prob_fn (days : station_day array) =
  let n = Array.length days in
  let sum_brier = ref 0.0 in
  let sum_nll = ref 0.0 in
  Array.iter
    (fun day ->
       let probs = prob_fn ~edges:day.bracket_edges_f day.members_f in
       let k_true = bracket_index day.bracket_edges_f day.observed_tmax_f in
       let day_brier = ref 0.0 in
       for k = 0 to Array.length probs - 1 do
         let yk = if k = k_true then 1.0 else 0.0 in
         let diff = probs.(k) -. yk in
         day_brier := !day_brier +. (diff *. diff)
       done;
       sum_brier := !sum_brier +. !day_brier;
       let p_true = max eps probs.(k_true) in
       sum_nll := !sum_nll -. log p_true)
    days;
  let fn = float n in
  { n_days = n; brier = !sum_brier /. fn; log_score = !sum_nll /. fn }
;;

let generate_synthetic_station_days ~seed ~n_days =
  let rng = Random.State.make [| seed; 31 |] in
  Array.init n_days (fun idx ->
    (* Synthetic KORD-like seasonal daily high around 58F +/- 14F. *)
    let climo = 58.0 +. (14.0 *. gauss rng) in
    let true_sd = 1.6 +. (0.9 *. Random.State.float rng 1.0) in
    let obs = climo +. (true_sd *. gauss rng) in
    (* Raw uncalibrated GEFS: systematic -1.1F cold bias and ~0.5x underdispersion. *)
    let raw_center = climo -. 1.1 +. (0.85 *. true_sd *. gauss rng) in
    let raw_spread = 0.52 *. true_sd in
    let members_f = Array.init 31 (fun _ -> raw_center +. (raw_spread *. gauss rng)) in
    (* 2-degree Kalshi-style brackets centered on rounded climatology anchor. *)
    let anchor = Float.round climo in
    let bracket_edges_f =
      [| anchor -. 4.0; anchor -. 2.0; anchor; anchor +. 2.0; anchor +. 4.0 |]
    in
    { day_idx = idx; members_f; bracket_edges_f; observed_tmax_f = obs })
;;

type calibration_report =
  { model : emos_model
  ; raw_oos : calibration_scores
  ; emos_oos : calibration_scores
  }

let run_synthetic_calibration () =
  let train = generate_synthetic_station_days ~seed:20261015 ~n_days:180 in
  let test = generate_synthetic_station_days ~seed:20261031 ~n_days:180 in
  let model = fit_emos train in
  let eps = 1e-6 in
  let raw_oos = evaluate_probs ~eps raw_empirical_probs test in
  let emos_oos = evaluate_probs ~eps (emos_probs model) test in
  { model; raw_oos; emos_oos }
;;

let run_tests () =
  let assert_ok label = function
    | Ok v -> v
    | Error e -> failwith (Printf.sprintf "FAIL [%s]: unexpected error: %s" label e)
  in
  let assert_err label = function
    | Ok _ -> failwith (Printf.sprintf "FAIL [%s]: expected error, got Ok" label)
    | Error _ -> ()
  in
  (* 1. Exact .idx parsing and 06Z-06Z window assembly on canonical gec00 fixture. *)
  let manifest =
    assert_ok
      "canonical_gec00"
      (build_cst_window_manifest
         ~member_id:"gec00"
         ~decision_lock_utc:syn_lock_utc
         canonical_gec00_files)
  in
  assert (List.length manifest.slices = 4);
  let f24 = List.hd manifest.slices in
  assert (f24.slice_fhour = 24);
  assert (f24.slice_offset = 6_067_456);
  assert (f24.slice_length = 736_118);
  assert (f24.slice_http_range = "bytes=6067456-6803573");
  assert (manifest.max_client_receipt_utc > manifest.max_s3_last_modified_utc);
  assert (manifest.max_client_receipt_utc < syn_lock_utc);
  (* 2. Reject missing f042 (incomplete 06Z-06Z window). *)
  let missing_f42 = List.filter (fun f -> f.fhour <> 42) canonical_gec00_files in
  assert_err
    "reject_missing_f042"
    (build_cst_window_manifest
       ~member_id:"gec00"
       ~decision_lock_utc:syn_lock_utc
       missing_f42);
  (* 3. Reject NBM-like daytime-only 12Z-00Z partial window (f030 + f036 only). *)
  let nbm_partial =
    List.filter (fun f -> f.fhour = 30 || f.fhour = 36) canonical_gec00_files
  in
  assert_err
    "reject_nbm_12z_00z_partial"
    (build_cst_window_manifest
       ~member_id:"nbm_partial"
       ~decision_lock_utc:syn_lock_utc
       nbm_partial);
  (* 4. Reject provenance conflation: client_receipt_utc = s3_last_modified_utc. *)
  let conflated =
    List.map
      (fun f ->
         if f.fhour = 24
         then { f with client_receipt_utc = Some f.s3_last_modified_utc }
         else f)
      canonical_gec00_files
  in
  assert_err
    "reject_receipt_eq_last_modified"
    (build_cst_window_manifest
       ~member_id:"gec00_eq"
       ~decision_lock_utc:syn_lock_utc
       conflated);
  (* 5. Reject client_receipt_utc < s3_last_modified_utc. *)
  let inverted =
    List.map
      (fun f ->
         if f.fhour = 30
         then { f with client_receipt_utc = Some (f.s3_last_modified_utc - 5) }
         else f)
      canonical_gec00_files
  in
  assert_err
    "reject_receipt_lt_last_modified"
    (build_cst_window_manifest
       ~member_id:"gec00_lt"
       ~decision_lock_utc:syn_lock_utc
       inverted);
  (* 6. Reject missing client_receipt_utc. *)
  let missing_rcpt =
    List.map
      (fun f -> if f.fhour = 36 then { f with client_receipt_utc = None } else f)
      canonical_gec00_files
  in
  assert_err
    "reject_missing_receipt"
    (build_cst_window_manifest
       ~member_id:"gec00_none"
       ~decision_lock_utc:syn_lock_utc
       missing_rcpt);
  (* 7. Reject post-lock client_receipt_utc >= decision_lock_utc. *)
  let late_rcpt =
    List.map
      (fun f ->
         if f.fhour = 42 then { f with client_receipt_utc = Some syn_lock_utc } else f)
      canonical_gec00_files
  in
  assert_err
    "reject_post_lock_receipt"
    (build_cst_window_manifest
       ~member_id:"gec00_late"
       ~decision_lock_utc:syn_lock_utc
       late_rcpt);
  (* 8. Synthetic 31-member calibration check: EMOS strictly improves Brier & Log score. *)
  let cal = run_synthetic_calibration () in
  let sample_day = (generate_synthetic_station_days ~seed:1 ~n_days:1).(0) in
  let p_raw =
    raw_empirical_probs ~edges:sample_day.bracket_edges_f sample_day.members_f
  in
  let p_emos =
    emos_probs cal.model ~edges:sample_day.bracket_edges_f sample_day.members_f
  in
  let sum_arr a = Array.fold_left ( +. ) 0.0 a in
  assert (Float.abs (sum_arr p_raw -. 1.0) < 1e-9);
  assert (Float.abs (sum_arr p_emos -. 1.0) < 1e-9);
  assert (cal.emos_oos.brier < cal.raw_oos.brier);
  assert (cal.emos_oos.log_score < cal.raw_oos.log_score);
  Printf.printf
    "gefs_probe --test OK: idx=4/4 fhours (f024=%s), provenance_gates=6/6, \
     raw_brier=%.4f emos_brier=%.4f, raw_nll=%.4f emos_nll=%.4f\n"
    f24.slice_http_range
    cal.raw_oos.brier
    cal.emos_oos.brier
    cal.raw_oos.log_score
    cal.emos_oos.log_score
;;

let print_report () =
  match
    build_cst_window_manifest
      ~member_id:"gec00"
      ~decision_lock_utc:syn_lock_utc
      canonical_gec00_files
  with
  | Error e ->
    Printf.eprintf "Manifest error: %s\n" e;
    exit 1
  | Ok m ->
    Printf.printf "Study D · GEFS .idx & Synthetic Calibration Probe\n";
    Printf.printf
      "Member=%s lock_utc=%d max_s3_lm=%d max_rcpt=%d (margin=%ds)\n"
      m.member_id
      m.decision_lock_utc
      m.max_s3_last_modified_utc
      m.max_client_receipt_utc
      (m.decision_lock_utc - m.max_client_receipt_utc);
    List.iter
      (fun sl ->
         Printf.printf
           "  f%03d %-20s offset=%d len=%d Range: %s\n"
           sl.slice_fhour
           sl.slice_fcst_range
           sl.slice_offset
           sl.slice_length
           sl.slice_http_range)
      m.slices;
    let cal = run_synthetic_calibration () in
    Printf.printf
      "Synthetic 31-member OOS (n=%d): EMOS(a=%.3f b=%.3f c=%.3f d=%.3f)\n"
      cal.raw_oos.n_days
      cal.model.a
      cal.model.b
      cal.model.c
      cal.model.d;
    Printf.printf
      "  Raw empirical GEFS : Brier=%.4f  LogScore(NLL)=%.4f\n"
      cal.raw_oos.brier
      cal.raw_oos.log_score;
    Printf.printf
      "  EMOS Gaussian      : Brier=%.4f  LogScore(NLL)=%.4f\n"
      cal.emos_oos.brier
      cal.emos_oos.log_score
;;

let () =
  match Array.to_list Sys.argv with
  | [ _; "--test" ] -> run_tests ()
  | _ -> print_report ()
;;

(* Study A: Payroll Revisions & 2Y Treasury Futures (ZT) Intraday Drift Probe.
   Offline synthetic PIT clock & falsification check per:
   wiki/research/payroll-revisions/feasibility.md
   Pre-2026-11-01 synthetic fixtures only; reads no real market/BLS data. *)

let hms h m s = ((h * 3600) + (m * 60) + s) * 1000
let hms_ms h m s ms = hms h m s + ms

let format_ny_ms ms =
  let neg = ms < 0 in
  let a = abs ms in
  let total_s = a / 1000 in
  let rem_ms = a mod 1000 in
  let h = total_s / 3600 in
  let m = total_s mod 3600 / 60 in
  let s = total_s mod 60 in
  let sign = if neg then "-" else "" in
  if rem_ms = 0
  then Printf.sprintf "%s%02d:%02d:%02d" sign h m s
  else Printf.sprintf "%s%02d:%02d:%02d.%03d" sign h m s rem_ms
;;

(* NY wall-clock PIT constants (milliseconds from midnight). *)
let t_reaction_start = hms 8 29 0
let t_consensus_cutoff = hms 8 30 0
let t_bls_scheduled = hms 8 30 0
let t_lock = hms 8 45 0
let t_close = hms 15 0 0
let t0_delay_cap_ms = 60_000
let t1_tolerance_ms = 60_000
let reaction_fresh_cap_ms = 120_000
let default_dv01_price_per_bp = 0.019

type consensus_snapshot =
  { cs_receipt_ms : int
  ; cs_date_only : bool
  ; cs_post_0830_edit : bool
  ; exp_payrolls_k : float
  ; exp_unemp_pct : float
  ; exp_ahe_pct : float
  }

type prior_momentum =
  { locked_prior_day : bool
  ; mom_5d_bps : float
  ; mom_20d_bps : float
  ; mom_60d_bps : float
  }

type bls_packet =
  { packet_id : string
  ; is_erratum : bool
  ; bls_pub_ms : int
  ; bls_receipt_ms : int
  ; headline_payrolls_k : float
  ; unemp_pct : float
  ; ahe_pct : float
  ; net_2m_revision_k : float
  ; rev_streak_3m : float
  ; rev_streak_6m : float
  ; table_b1_diffusion : float
  ; collection_rate_delta : float
  ; strike_note_flag : float
  }

type zt_quote =
  { q_ts_ms : int
  ; bid : float
  ; ask : float
  ; fresh : bool
  }

type macro_event =
  { event_name : string
  ; event_ts_ms : int
  ; known_ts_ms : int
  }

type release_day =
  { day_id : string
  ; is_release_friday : bool
  ; consensus : consensus_snapshot
  ; momentum : prior_momentum
  ; bls_packets : bls_packet list
  ; quotes : zt_quote list
  ; scheduled_events : macro_event list
  ; dv01_price_per_bp : float
  }

type pit_policy =
  { allow_erratum_overwrite : bool
  ; allow_post_lock_reaction_quote : bool
  ; allow_post_1500_exit_quote : bool
  }

let strict_policy =
  { allow_erratum_overwrite = false
  ; allow_post_lock_reaction_quote = false
  ; allow_post_1500_exit_quote = false
  }
;;

type pit_features =
  { f_day_id : string
  ; f_consensus_receipt_ms : int
  ; f_bls_packet_id : string
  ; f_bls_is_erratum : bool
  ; f_bls_pub_ms : int
  ; f_bls_receipt_ms : int
  ; f_feature_quote_timestamps : int list
  ; f_reaction_start_ms : int
  ; f_reaction_end_ms : int
  ; f_reaction_bps : float
  ; f_prelock_macro_flags : string list
  ; f_sensitivity_errata_ids : string list
  ; f_vec : float array
  }

type pit_target =
  { t0_ts_ms : int
  ; t1_ts_ms : int
  ; t0_mid : float
  ; t1_mid : float
  ; drift_bps : float
  }

let feature_names =
  [| "payroll_surprise_k"
   ; "unemp_surprise_pct"
   ; "ahe_surprise_pct"
   ; "net_2m_revision_k"
   ; "reaction_bps"
   ; "mom_5d_bps"
   ; "mom_20d_bps"
   ; "mom_60d_bps"
   ; "rev_streak_3m"
   ; "rev_streak_6m"
   ; "table_b1_diffusion"
   ; "collection_rate_delta"
   ; "strike_note_flag"
  |]
;;

let revision_indices = [ 3; 8; 9; 10; 11; 12 ]

let mid_price q =
  if (not (Float.is_finite q.bid)) || (not (Float.is_finite q.ask)) || q.bid > q.ask
  then Error "invalid quote bid/ask"
  else Ok (0.5 *. (q.bid +. q.ask))
;;

(* Pre-frozen DV01 sign convention: higher price implies lower yield. *)
let yield_change_bps ~dv01 ~p_start ~p_end = -.((p_end -. p_start) /. dv01)

let validate_consensus c =
  if c.cs_date_only
  then Error "date-only consensus snapshot disqualified"
  else if c.cs_post_0830_edit
  then Error "post-08:30 edited consensus snapshot disqualified"
  else if c.cs_receipt_ms >= t_consensus_cutoff
  then
    Error
      (Printf.sprintf
         "consensus receipt %s not strictly < 08:30:00"
         (format_ny_ms c.cs_receipt_ms))
  else Ok c
;;

let validate_momentum m =
  if not m.locked_prior_day then Error "momentum not locked on prior day" else Ok m
;;

let select_bls_packet ~policy packets =
  let eligible_strict p =
    (not p.is_erratum) && p.bls_pub_ms >= t_bls_scheduled && p.bls_receipt_ms < t_lock
  in
  let eligible_leaky p = p.bls_pub_ms >= t_bls_scheduled in
  let pool =
    if policy.allow_erratum_overwrite
    then List.filter eligible_leaky packets
    else List.filter eligible_strict packets
  in
  let sorted =
    List.sort (fun a b -> Int.compare b.bls_receipt_ms a.bls_receipt_ms) pool
  in
  let sensitivity =
    List.filter_map
      (fun p ->
         if p.is_erratum || p.bls_receipt_ms >= t_lock then Some p.packet_id else None)
      packets
  in
  match sorted with
  | [] -> Error "no receipt-certified BLS release packet strictly < 08:45:00"
  | chosen :: _ -> Ok (chosen, sensitivity)
;;

let select_reaction_quotes ~policy quotes =
  let sorted = List.sort (fun a b -> Int.compare a.q_ts_ms b.q_ts_ms) quotes in
  let fresh_in_window =
    List.filter
      (fun q ->
         q.fresh
         && q.q_ts_ms >= t_reaction_start
         &&
         if policy.allow_post_lock_reaction_quote
         then q.q_ts_ms <= hms 8 46 0
         else q.q_ts_ms < t_lock)
      sorted
  in
  match fresh_in_window with
  | [] -> Error "no fresh reaction quotes in [08:29:00, 08:45:00)"
  | first_q :: rest ->
    let rec last_of x = function
      | [] -> x
      | y :: ys -> last_of y ys
    in
    let last_q = last_of first_q rest in
    if last_q.q_ts_ms <= first_q.q_ts_ms
    then Error "need at least two distinct reaction timestamps strictly < 08:45:00"
    else if
      (not policy.allow_post_lock_reaction_quote)
      && t_lock - last_q.q_ts_ms > reaction_fresh_cap_ms
    then Error "last pre-lock reaction quote stale past freshness cap"
    else Ok (first_q, last_q)
;;

let build_features_with_policy ~policy day =
  match validate_consensus day.consensus, validate_momentum day.momentum with
  | Error e, _ | _, Error e -> Error e
  | Ok cs, Ok mom ->
    (match
       ( select_bls_packet ~policy day.bls_packets
       , select_reaction_quotes ~policy day.quotes )
     with
     | Error e, _ | _, Error e -> Error e
     | Ok (bls, sensitivity_ids), Ok (q_start, q_end) ->
       (match mid_price q_start, mid_price q_end with
        | Error e, _ | _, Error e -> Error e
        | Ok p_start, Ok p_end ->
          let reaction_bps =
            yield_change_bps ~dv01:day.dv01_price_per_bp ~p_start ~p_end
          in
          let prelock_flags =
            List.filter_map
              (fun ev -> if ev.known_ts_ms < t_lock then Some ev.event_name else None)
              day.scheduled_events
          in
          let vec =
            [| bls.headline_payrolls_k -. cs.exp_payrolls_k
             ; bls.unemp_pct -. cs.exp_unemp_pct
             ; bls.ahe_pct -. cs.exp_ahe_pct
             ; bls.net_2m_revision_k
             ; reaction_bps
             ; mom.mom_5d_bps
             ; mom.mom_20d_bps
             ; mom.mom_60d_bps
             ; bls.rev_streak_3m
             ; bls.rev_streak_6m
             ; bls.table_b1_diffusion
             ; bls.collection_rate_delta
             ; bls.strike_note_flag
            |]
          in
          Ok
            { f_day_id = day.day_id
            ; f_consensus_receipt_ms = cs.cs_receipt_ms
            ; f_bls_packet_id = bls.packet_id
            ; f_bls_is_erratum = bls.is_erratum
            ; f_bls_pub_ms = bls.bls_pub_ms
            ; f_bls_receipt_ms = bls.bls_receipt_ms
            ; f_feature_quote_timestamps = [ q_start.q_ts_ms; q_end.q_ts_ms ]
            ; f_reaction_start_ms = q_start.q_ts_ms
            ; f_reaction_end_ms = q_end.q_ts_ms
            ; f_reaction_bps = reaction_bps
            ; f_prelock_macro_flags = prelock_flags
            ; f_sensitivity_errata_ids = sensitivity_ids
            ; f_vec = vec
            }))
;;

let build_features day = build_features_with_policy ~policy:strict_policy day

let evaluate_target_with_policy ~policy day =
  let sorted = List.sort (fun a b -> Int.compare a.q_ts_ms b.q_ts_ms) day.quotes in
  let t0_candidates =
    List.filter
      (fun q -> q.fresh && q.q_ts_ms >= t_lock && q.q_ts_ms <= t_lock + t0_delay_cap_ms)
      sorted
  in
  let t1_candidates =
    List.filter
      (fun q ->
         q.fresh
         && q.q_ts_ms >= t_close - t1_tolerance_ms
         &&
         if policy.allow_post_1500_exit_quote
         then q.q_ts_ms <= t_close + 60_000
         else q.q_ts_ms <= t_close)
      (List.rev sorted)
  in
  match t0_candidates, t1_candidates with
  | [], _ -> Error "missing fresh t0 quote at/after 08:45:00 within delay cap"
  | _, [] -> Error "missing fresh t1 quote <= 15:00:00 within tolerance"
  | q0 :: _, q1 :: _ ->
    if q1.q_ts_ms <= q0.q_ts_ms
    then Error "t1 quote does not follow t0 quote"
    else (
      match mid_price q0, mid_price q1 with
      | Error e, _ | _, Error e -> Error e
      | Ok t0_mid, Ok t1_mid ->
        let drift_bps =
          yield_change_bps ~dv01:day.dv01_price_per_bp ~p_start:t0_mid ~p_end:t1_mid
        in
        Ok { t0_ts_ms = q0.q_ts_ms; t1_ts_ms = q1.q_ts_ms; t0_mid; t1_mid; drift_bps })
;;

let evaluate_target day = evaluate_target_with_policy ~policy:strict_policy day

(* Standardized Ridge regression: closed-form Gaussian elimination with partial pivoting. *)
type ridge_model =
  { means : float array
  ; scales : float array
  ; weights : float array
  ; bias : float
  }

let solve_linear a b =
  let n = Array.length b in
  let m = Array.init n (fun i -> Array.copy a.(i)) in
  let rhs = Array.copy b in
  for col = 0 to n - 1 do
    let pivot = ref col in
    let best = ref (Float.abs m.(col).(col)) in
    for row = col + 1 to n - 1 do
      let v = Float.abs m.(row).(col) in
      if v > !best
      then (
        best := v;
        pivot := row)
    done;
    if !best < 1e-12 then failwith "singular matrix in ridge solver";
    if !pivot <> col
    then (
      let tmp_r = m.(col) in
      m.(col) <- m.(!pivot);
      m.(!pivot) <- tmp_r;
      let tmp_b = rhs.(col) in
      rhs.(col) <- rhs.(!pivot);
      rhs.(!pivot) <- tmp_b);
    let diag = m.(col).(col) in
    for row = col + 1 to n - 1 do
      let factor = m.(row).(col) /. diag in
      for k = col to n - 1 do
        m.(row).(k) <- m.(row).(k) -. (factor *. m.(col).(k))
      done;
      rhs.(row) <- rhs.(row) -. (factor *. rhs.(col))
    done
  done;
  let x = Array.make n 0.0 in
  for row = n - 1 downto 0 do
    let acc = ref rhs.(row) in
    for col = row + 1 to n - 1 do
      acc := !acc -. (m.(row).(col) *. x.(col))
    done;
    x.(row) <- !acc /. m.(row).(row)
  done;
  x
;;

let fit_ridge ~lambda xs ys =
  let n = Array.length xs in
  let d = Array.length xs.(0) in
  let fn = float n in
  let means =
    Array.init d (fun j -> Array.fold_left (fun s row -> s +. row.(j)) 0.0 xs /. fn)
  in
  let scales =
    Array.init d (fun j ->
      let var =
        Array.fold_left
          (fun s row ->
             let diff = row.(j) -. means.(j) in
             s +. (diff *. diff))
          0.0
          xs
        /. fn
      in
      let sd = sqrt var in
      if sd < 1e-9 then 1.0 else sd)
  in
  let bias = Array.fold_left ( +. ) 0.0 ys /. fn in
  let xtx = Array.make_matrix d d 0.0 in
  let xty = Array.make d 0.0 in
  for i = 0 to n - 1 do
    let z = Array.init d (fun j -> (xs.(i).(j) -. means.(j)) /. scales.(j)) in
    let yc = ys.(i) -. bias in
    for a = 0 to d - 1 do
      xty.(a) <- xty.(a) +. (z.(a) *. yc);
      for b = 0 to d - 1 do
        xtx.(a).(b) <- xtx.(a).(b) +. (z.(a) *. z.(b))
      done
    done
  done;
  for j = 0 to d - 1 do
    xtx.(j).(j) <- xtx.(j).(j) +. lambda
  done;
  let weights = solve_linear xtx xty in
  { means; scales; weights; bias }
;;

let predict_ridge model vec =
  let acc = ref model.bias in
  for j = 0 to Array.length vec - 1 do
    let z = (vec.(j) -. model.means.(j)) /. model.scales.(j) in
    acc := !acc +. (model.weights.(j) *. z)
  done;
  !acc
;;

(* Canonical synthetic PIT timeline matching wiki/research/payroll-revisions/feasibility.md *)
let canonical_day =
  { day_id = "SYN-CANONICAL"
  ; is_release_friday = true
  ; consensus =
      { cs_receipt_ms = hms 8 20 0
      ; cs_date_only = false
      ; cs_post_0830_edit = false
      ; exp_payrolls_k = 175.0
      ; exp_unemp_pct = 4.1
      ; exp_ahe_pct = 0.30
      }
  ; momentum =
      { locked_prior_day = true
      ; mom_5d_bps = 2.40
      ; mom_20d_bps = -4.10
      ; mom_60d_bps = 6.80
      }
  ; bls_packets =
      [ { packet_id = "BLS-083002-LOCKED"
        ; is_erratum = false
        ; bls_pub_ms = hms 8 30 2
        ; bls_receipt_ms = hms 8 30 2
        ; headline_payrolls_k = 190.0
        ; unemp_pct = 4.1
        ; ahe_pct = 0.32
        ; net_2m_revision_k = -18.0
        ; rev_streak_3m = -2.0
        ; rev_streak_6m = -4.0
        ; table_b1_diffusion = 0.44
        ; collection_rate_delta = -0.80
        ; strike_note_flag = 1.0
        }
      ; { packet_id = "BLS-091200-ERRATUM"
        ; is_erratum = true
        ; bls_pub_ms = hms 9 12 0
        ; bls_receipt_ms = hms 9 12 0
        ; headline_payrolls_k = 190.0
        ; unemp_pct = 4.1
        ; ahe_pct = 0.32
        ; net_2m_revision_k = -46.0
        ; rev_streak_3m = -3.0
        ; rev_streak_6m = -6.0
        ; table_b1_diffusion = 0.28
        ; collection_rate_delta = -1.90
        ; strike_note_flag = 1.0
        }
      ]
  ; quotes =
      [ { q_ts_ms = hms 8 29 0; bid = 102.500000; ask = 102.5078125; fresh = true }
      ; { q_ts_ms = hms 8 31 15; bid = 102.4765625; ask = 102.484375; fresh = true }
      ; { q_ts_ms = hms 8 38 30; bid = 102.4609375; ask = 102.468750; fresh = true }
      ; { q_ts_ms = hms 8 44 58; bid = 102.453125; ask = 102.4609375; fresh = true }
        (* Note: no 08:45:00 quote; first fresh post-lock quote is at 08:45:04. *)
      ; { q_ts_ms = hms 8 45 4; bid = 102.4453125; ask = 102.453125; fresh = true }
      ; { q_ts_ms = hms 14 59 59; bid = 102.406250; ask = 102.4140625; fresh = true }
        (* 15:00:03 quote must never enter t1 or fill a gap. *)
      ; { q_ts_ms = hms 15 0 3; bid = 102.3515625; ask = 102.359375; fresh = true }
      ]
  ; scheduled_events =
      [ { event_name = "ISM_1000_ET"; event_ts_ms = hms 10 0 0; known_ts_ms = hms 8 0 0 }
      ; { event_name = "EMERGENCY_1115_ET"
        ; event_ts_ms = hms 11 15 0
        ; known_ts_ms = hms 11 15 0
        }
      ]
  ; dv01_price_per_bp = default_dv01_price_per_bp
  }
;;

(* Falsification Check 1: Post-lock masking / perturbation bit-identity. *)
let perturb_post_lock day =
  { day with
    bls_packets =
      List.map
        (fun p ->
           if p.is_erratum || p.bls_receipt_ms >= t_lock
           then
             { p with
               headline_payrolls_k = p.headline_payrolls_k +. 250.0
             ; net_2m_revision_k = p.net_2m_revision_k -. 120.0
             ; rev_streak_3m = 3.0
             ; rev_streak_6m = 6.0
             ; table_b1_diffusion = 0.99
             ; collection_rate_delta = 5.5
             ; strike_note_flag = 0.0
             }
           else p)
        day.bls_packets
  ; quotes =
      List.map
        (fun q ->
           if q.q_ts_ms >= t_lock
           then { q with bid = q.bid +. 2.5; ask = q.ask +. 2.5 }
           else q)
        day.quotes
  ; scheduled_events =
      List.map
        (fun ev ->
           if ev.known_ts_ms >= t_lock
           then { ev with event_name = "PERTURBED_POST_LOCK" }
           else ev)
        day.scheduled_events
  }
;;

let check_post_lock_bit_identity ~policy model day =
  let day_pert = perturb_post_lock day in
  match
    build_features_with_policy ~policy day, build_features_with_policy ~policy day_pert
  with
  | Error e, _ | _, Error e -> Error ("masking check build failed: " ^ e)
  | Ok f_orig, Ok f_pert ->
    let p_orig = predict_ridge model f_orig.f_vec in
    let p_pert = predict_ridge model f_pert.f_vec in
    let b_orig = Int64.bits_of_float p_orig in
    let b_pert = Int64.bits_of_float p_pert in
    let vecs_identical =
      Array.length f_orig.f_vec = Array.length f_pert.f_vec
      && Array.for_all2
           (fun a b -> Int64.bits_of_float a = Int64.bits_of_float b)
           f_orig.f_vec
           f_pert.f_vec
    in
    if b_orig = b_pert && vecs_identical
    then Ok (p_orig, p_pert, b_orig)
    else
      Error
        (Printf.sprintf
           "post-lock perturbation altered forecast: orig=%.8f pert=%.8f (delta=%+.8f)"
           p_orig
           p_pert
           (p_pert -. p_orig))
;;

(* Falsification Check 2: Boundary audit on every evaluated release. *)
let audit_boundaries feat tgt =
  let max_feat_q_ts = List.fold_left max min_int feat.f_feature_quote_timestamps in
  let errors = ref [] in
  let fail msg = errors := msg :: !errors in
  if feat.f_consensus_receipt_ms >= t_consensus_cutoff
  then
    fail
      (Printf.sprintf
         "consensus receipt %s >= 08:30:00"
         (format_ny_ms feat.f_consensus_receipt_ms));
  if feat.f_bls_is_erratum
  then fail ("erratum packet " ^ feat.f_bls_packet_id ^ " leaked into PIT features");
  if feat.f_bls_receipt_ms >= t_lock
  then
    fail
      (Printf.sprintf "BLS receipt %s >= 08:45:00" (format_ny_ms feat.f_bls_receipt_ms));
  if max_feat_q_ts >= t_lock
  then
    fail
      (Printf.sprintf
         "max(feature_quote_ts)=%s violates < 08:45:00"
         (format_ny_ms max_feat_q_ts));
  if tgt.t0_ts_ms < t_lock
  then fail (Printf.sprintf "t0_ts=%s violates >= 08:45:00" (format_ny_ms tgt.t0_ts_ms));
  if tgt.t0_ts_ms > t_lock + t0_delay_cap_ms
  then fail (Printf.sprintf "t0_ts=%s exceeds delay cap" (format_ny_ms tgt.t0_ts_ms));
  if tgt.t1_ts_ms > t_close
  then fail (Printf.sprintf "t1_ts=%s violates <= 15:00:00" (format_ny_ms tgt.t1_ts_ms));
  if tgt.t1_ts_ms <= tgt.t0_ts_ms then fail "t1_ts <= t0_ts";
  match !errors with
  | [] -> Ok max_feat_q_ts
  | errs -> Error (String.concat "; " (List.rev errs))
;;

(* Synthetic multi-Friday generator & statistical helpers for Falsification Check 3. *)
let gauss rng =
  (* Sum of 12 Uniform(0,1) - 6 gives mean 0, std 1, bounded and deterministic. *)
  let s = ref 0.0 in
  for _ = 1 to 12 do
    s := !s +. Random.State.float rng 1.0
  done;
  !s -. 6.0
;;

let make_synthetic_friday ~rng ~idx ~is_release =
  let id =
    if is_release
    then Printf.sprintf "SYN-R%02d" (idx + 1)
    else Printf.sprintf "SYN-NR%02d" (idx + 1)
  in
  let exp_payrolls = 170.0 +. (18.0 *. gauss rng) in
  let exp_unemp = 4.1 in
  let exp_ahe = 0.30 in
  let mom_5d = 3.0 *. gauss rng in
  let mom_20d = 5.0 *. gauss rng in
  let mom_60d = 7.0 *. gauss rng in
  let headline_surp = if is_release then 32.0 *. gauss rng else 0.0 in
  let unemp_surp = if is_release then 0.09 *. gauss rng else 0.0 in
  let ahe_surp = if is_release then 0.06 *. gauss rng else 0.0 in
  let net_rev = 22.0 *. gauss rng in
  let streak_3m = float (Random.State.int rng 7 - 3) in
  let streak_6m = streak_3m +. float (Random.State.int rng 5 - 2) in
  let diffusion = max 0.20 (min 0.80 (0.50 +. (0.10 *. gauss rng))) in
  let coll_delta = 0.9 *. gauss rng in
  let strike_flag = if Random.State.int rng 5 = 0 then 1.0 else 0.0 in
  (* Pre-lock 08:29..08:44:58 reaction reflects headline surprise + noise. *)
  let p_pre = 102.50 in
  let reaction_bps = (0.12 *. headline_surp) +. (1.2 *. gauss rng) in
  let p_last_pre = p_pre -. (reaction_bps *. default_dv01_price_per_bp) in
  (* Post-lock drift: on release Fridays, planted signal from pre-lock revision details + noise;
     on non-release Fridays, pure noise independent of all features. *)
  let drift_bps =
    if is_release
    then
      (0.55 *. streak_3m)
      +. (4.5 *. (diffusion -. 0.50))
      -. (0.45 *. coll_delta)
      +. (0.025 *. net_rev)
      +. (0.85 *. gauss rng)
    else 2.2 *. gauss rng
  in
  let p_t0 = p_last_pre -. (0.4 *. gauss rng *. default_dv01_price_per_bp) in
  let p_t1 = p_t0 -. (drift_bps *. default_dv01_price_per_bp) in
  let p_post_close = p_t1 -. (3.2 *. gauss rng *. default_dv01_price_per_bp) in
  let half_spread = 0.00390625 in
  let q ts p =
    { q_ts_ms = ts; bid = p -. half_spread; ask = p +. half_spread; fresh = true }
  in
  let cs_jit = Random.State.int rng 40_000 in
  let pre_end_ms = hms 8 44 55 + (Random.State.int rng 4 * 1000) in
  let t0_ms = hms 8 45 1 + (Random.State.int rng 8 * 1000) in
  let t1_ms = hms 14 59 55 + (Random.State.int rng 5 * 1000) in
  { day_id = id
  ; is_release_friday = is_release
  ; consensus =
      { cs_receipt_ms = hms 8 19 30 + cs_jit
      ; cs_date_only = false
      ; cs_post_0830_edit = false
      ; exp_payrolls_k = exp_payrolls
      ; exp_unemp_pct = exp_unemp
      ; exp_ahe_pct = exp_ahe
      }
  ; momentum =
      { locked_prior_day = true
      ; mom_5d_bps = mom_5d
      ; mom_20d_bps = mom_20d
      ; mom_60d_bps = mom_60d
      }
  ; bls_packets =
      [ { packet_id = id ^ "-LOCKED"
        ; is_erratum = false
        ; bls_pub_ms = hms 8 30 2
        ; bls_receipt_ms = hms 8 30 2
        ; headline_payrolls_k = exp_payrolls +. headline_surp
        ; unemp_pct = exp_unemp +. unemp_surp
        ; ahe_pct = exp_ahe +. ahe_surp
        ; net_2m_revision_k = net_rev
        ; rev_streak_3m = streak_3m
        ; rev_streak_6m = streak_6m
        ; table_b1_diffusion = diffusion
        ; collection_rate_delta = coll_delta
        ; strike_note_flag = strike_flag
        }
      ; { packet_id = id ^ "-ERRATUM"
        ; is_erratum = true
        ; bls_pub_ms = hms 9 12 0
        ; bls_receipt_ms = hms 9 12 0
        ; headline_payrolls_k = exp_payrolls +. headline_surp
        ; unemp_pct = exp_unemp +. unemp_surp
        ; ahe_pct = exp_ahe +. ahe_surp
        ; net_2m_revision_k = net_rev -. 30.0
        ; rev_streak_3m = -.streak_3m
        ; rev_streak_6m = -.streak_6m
        ; table_b1_diffusion = 1.0 -. diffusion
        ; collection_rate_delta = coll_delta +. 1.5
        ; strike_note_flag = 1.0 -. strike_flag
        }
      ]
  ; quotes =
      [ q (hms 8 29 0) p_pre
      ; q (hms 8 32 0) (0.5 *. (p_pre +. p_last_pre))
      ; q pre_end_ms p_last_pre
      ; q t0_ms p_t0
      ; q t1_ms p_t1
      ; q (hms 15 0 3) p_post_close
      ]
  ; scheduled_events =
      [ { event_name = "ISM_1000_ET"; event_ts_ms = hms 10 0 0; known_ts_ms = hms 8 0 0 }
      ]
  ; dv01_price_per_bp = default_dv01_price_per_bp
  }
;;

let generate_synthetic_cohort ~n_release ~n_non_release =
  let rng_rel = Random.State.make [| 20261001; 42 |] in
  let rng_nr = Random.State.make [| 20261001; 99 |] in
  let releases =
    Array.init n_release (fun idx ->
      make_synthetic_friday ~rng:rng_rel ~idx ~is_release:true)
  in
  let non_releases =
    Array.init n_non_release (fun idx ->
      make_synthetic_friday ~rng:rng_nr ~idx ~is_release:false)
  in
  releases, non_releases
;;

let pearson_ic xs ys =
  let n = Array.length xs in
  if n < 4 || n <> Array.length ys then invalid_arg "pearson_ic: need n >= 4";
  let fn = float n in
  let mx = Array.fold_left ( +. ) 0.0 xs /. fn in
  let my = Array.fold_left ( +. ) 0.0 ys /. fn in
  let sxy = ref 0.0 in
  let sxx = ref 0.0 in
  let syy = ref 0.0 in
  for i = 0 to n - 1 do
    let dx = xs.(i) -. mx in
    let dy = ys.(i) -. my in
    sxy := !sxy +. (dx *. dy);
    sxx := !sxx +. (dx *. dx);
    syy := !syy +. (dy *. dy)
  done;
  let denom = sqrt (!sxx *. !syy) in
  if denom < 1e-12 then 0.0 else !sxy /. denom
;;

(* One-sided Fisher-z p-value for H1: IC > 0. *)
let ic_one_sided_p ~n ic =
  let r = max (-0.999999) (min 0.999999 ic) in
  let z = Float.atanh r *. sqrt (float (n - 3)) in
  0.5 *. Float.erfc (z /. sqrt 2.0)
;;

type placebo_eval =
  { n : int
  ; ic : float
  ; p_one_sided : float
  ; pass : bool
  }

let eval_placebo_stats preds ys =
  let n = Array.length preds in
  let ic = pearson_ic preds ys in
  let p_one_sided = ic_one_sided_p ~n ic in
  { n; ic; p_one_sided; pass = p_one_sided >= 0.10 }
;;

type cohort_summary =
  { oos_n : int
  ; oos_ic : float
  ; oos_p : float
  ; resampled_placebo : placebo_eval
  ; non_release_placebo : placebo_eval
  ; boundary_audited : int
  ; masking_checked : int
  ; canonical_model : ridge_model
  }

let run_cohort_checks () =
  let n_rel = 120 in
  let n_non_rel = 120 in
  let warmup = 48 in
  let releases, non_releases =
    generate_synthetic_cohort ~n_release:n_rel ~n_non_release:n_non_rel
  in
  let extract arr =
    Array.map
      (fun d ->
         match build_features d, evaluate_target d with
         | Ok f, Ok t ->
           (match audit_boundaries f t with
            | Ok _ -> f, t
            | Error e -> failwith ("boundary audit failed on " ^ d.day_id ^ ": " ^ e))
         | Error e, _ | _, Error e -> failwith ("extract failed on " ^ d.day_id ^ ": " ^ e))
      arr
  in
  let rel_pairs = extract releases in
  let non_rel_pairs = extract non_releases in
  let eval_n = n_rel - warmup in
  let oos_preds = Array.make eval_n 0.0 in
  let resampled_preds = Array.make eval_n 0.0 in
  let oos_ys = Array.make eval_n 0.0 in
  let rng_placebo = Random.State.make [| 20261001; 777 |] in
  let last_model = ref None in
  let masking_ok = ref 0 in
  for i = warmup to n_rel - 1 do
    let train_xs = Array.init i (fun k -> (fst rel_pairs.(k)).f_vec) in
    let train_ys = Array.init i (fun k -> (snd rel_pairs.(k)).drift_bps) in
    let model = fit_ridge ~lambda:12.0 train_xs train_ys in
    last_model := Some model;
    let f_i, t_i = rel_pairs.(i) in
    (match check_post_lock_bit_identity ~policy:strict_policy model releases.(i) with
     | Ok _ -> incr masking_ok
     | Error e -> failwith e);
    let idx = i - warmup in
    oos_preds.(idx) <- predict_ridge model f_i.f_vec;
    oos_ys.(idx) <- t_i.drift_bps;
    (* Past-only placebo: hold reaction/momentum/headline fixed; resample revision
       features strictly from earlier release Fridays k < i. *)
    let past_k = Random.State.int rng_placebo i in
    let past_vec = (fst rel_pairs.(past_k)).f_vec in
    let placebo_vec = Array.copy f_i.f_vec in
    List.iter (fun j -> placebo_vec.(j) <- past_vec.(j)) revision_indices;
    resampled_preds.(idx) <- predict_ridge model placebo_vec
  done;
  let frozen_model = Option.get !last_model in
  let nr_preds =
    Array.map (fun (f, _) -> predict_ridge frozen_model f.f_vec) non_rel_pairs
  in
  let nr_ys = Array.map (fun (_, t) -> t.drift_bps) non_rel_pairs in
  let oos_ic = pearson_ic oos_preds oos_ys in
  { oos_n = eval_n
  ; oos_ic
  ; oos_p = ic_one_sided_p ~n:eval_n oos_ic
  ; resampled_placebo = eval_placebo_stats resampled_preds oos_ys
  ; non_release_placebo = eval_placebo_stats nr_preds nr_ys
  ; boundary_audited = n_rel + n_non_rel
  ; masking_checked = eval_n
  ; canonical_model = frozen_model
  }
;;

let print_report () =
  let summary = run_cohort_checks () in
  let feat =
    match build_features canonical_day with
    | Ok f -> f
    | Error e -> failwith e
  in
  let tgt =
    match evaluate_target canonical_day with
    | Ok t -> t
    | Error e -> failwith e
  in
  let max_fq_ts =
    match audit_boundaries feat tgt with
    | Ok ts -> ts
    | Error e -> failwith e
  in
  let p_orig, p_pert, bits =
    match
      check_post_lock_bit_identity
        ~policy:strict_policy
        summary.canonical_model
        canonical_day
    with
    | Ok v -> v
    | Error e -> failwith e
  in
  let erratum =
    List.find (fun p -> p.packet_id = "BLS-091200-ERRATUM") canonical_day.bls_packets
  in
  print_endline
    "Study A (Payroll Revisions -> ZT 08:45-15:00 Drift) Synthetic PIT Probe [offline \
     synthetic]";
  print_endline "Timeline (NY Time):";
  Printf.printf
    "  08:20:00 consensus snapshot frozen (receipt=%s, exp_payrolls=%.1fk)\n"
    (format_ny_ms canonical_day.consensus.cs_receipt_ms)
    canonical_day.consensus.exp_payrolls_k;
  Printf.printf
    "  %s-%s initial ZT reaction window (last_prelock=%s < 08:45:00, reaction=%+.4f bps)\n"
    (format_ny_ms feat.f_reaction_start_ms)
    (format_ny_ms feat.f_reaction_end_ms)
    (format_ny_ms feat.f_reaction_end_ms)
    feat.f_reaction_bps;
  Printf.printf
    "  %s BLS release + Table B-1 + notes locked (id=%s, net_2m=%.1fk, diff=%.2f)\n"
    (format_ny_ms feat.f_bls_receipt_ms)
    feat.f_bls_packet_id
    feat.f_vec.(3)
    feat.f_vec.(10);
  Printf.printf "  %s lock cutoff (no 08:45:00 quote)\n" (format_ny_ms t_lock);
  Printf.printf
    "  %s late t0 entry quote (mid=%.7f; excluded from reaction)\n"
    (format_ny_ms tgt.t0_ts_ms)
    tgt.t0_mid;
  Printf.printf
    "  %s post-lock Table B-1 erratum (id=%s, net_2m=%.1fk, diff=%.2f; sensitivity only)\n"
    (format_ny_ms erratum.bls_receipt_ms)
    erratum.packet_id
    erratum.net_2m_revision_k
    erratum.table_b1_diffusion;
  Printf.printf
    "  10:00:00 scheduled macro flag known pre-lock: [%s]\n"
    (String.concat ", " feat.f_prelock_macro_flags);
  Printf.printf
    "  %s last eligible t1 exit quote (mid=%.7f; 15:00:03 ignored)\n"
    (format_ny_ms tgt.t1_ts_ms)
    tgt.t1_mid;
  Printf.printf
    "Canonical forecast=%+.6f bps | realized_drift=%+.6f bps (DV01=%.3f pts/bp, higher \
     price -> lower yield)\n"
    p_orig
    tgt.drift_bps
    canonical_day.dv01_price_per_bp;
  print_endline "Falsification Checks:";
  Printf.printf
    "  1. Post-lock masking bit-identity: PASS (orig=%.6f pert=%.6f delta=%.1f \
     ieee754=0x%016Lx; cohort=%d/%d)\n"
    p_orig
    p_pert
    (p_pert -. p_orig)
    bits
    summary.masking_checked
    summary.masking_checked;
  Printf.printf
    "  2. Boundary audit: PASS (max_feature_quote_ts=%s < 08:45:00 <= t0_ts=%s, t1_ts=%s \
     <= 15:00:00; audited=%d/%d)\n"
    (format_ny_ms max_fq_ts)
    (format_ny_ms tgt.t0_ts_ms)
    (format_ny_ms tgt.t1_ts_ms)
    summary.boundary_audited
    summary.boundary_audited;
  Printf.printf
    "  3a. Past-only resampled placebo (release Fridays): %s (n=%d, IC=%+.4f, p=%.4f, \
     gate p>=0.10)\n"
    (if summary.resampled_placebo.pass then "PASS" else "FAIL")
    summary.resampled_placebo.n
    summary.resampled_placebo.ic
    summary.resampled_placebo.p_one_sided;
  Printf.printf
    "  3b. Matched non-release Fridays placebo: %s (n=%d, IC=%+.4f, p=%.4f, gate p>=0.10)\n"
    (if summary.non_release_placebo.pass then "PASS" else "FAIL")
    summary.non_release_placebo.n
    summary.non_release_placebo.ic
    summary.non_release_placebo.p_one_sided;
  Printf.printf
    "  [Synthetic planted-signal OOS context: n=%d, IC=%+.4f, p=%.4f; synthetic \
     apparatus check only]\n"
    summary.oos_n
    summary.oos_ic
    summary.oos_p
;;

let expect_error label = function
  | Ok _ -> failwith ("expected rejection but succeeded: " ^ label)
  | Error msg -> Printf.printf "  ok rejected %-42s -> %s\n" label msg
;;

let run_tests () =
  print_endline "Running payroll_probe unit tests and lookahead negative controls...";
  (* 1. Clock formatting & DV01 sign convention. *)
  assert (format_ny_ms (hms 8 44 58) = "08:44:58");
  assert (format_ny_ms (hms_ms 8 45 4 250) = "08:45:04.250");
  let higher_price_yield_move =
    yield_change_bps ~dv01:default_dv01_price_per_bp ~p_start:102.5 ~p_end:102.519
  in
  assert (Float.abs (higher_price_yield_move +. 1.0) < 1e-12);
  (* 2. Canonical day strict PIT timeline. *)
  let feat = Result.get_ok (build_features canonical_day) in
  let tgt = Result.get_ok (evaluate_target canonical_day) in
  assert (feat.f_consensus_receipt_ms = hms 8 20 0);
  assert (feat.f_bls_packet_id = "BLS-083002-LOCKED");
  assert (not feat.f_bls_is_erratum);
  assert (feat.f_bls_receipt_ms = hms 8 30 2);
  assert (feat.f_reaction_start_ms = hms 8 29 0);
  assert (feat.f_reaction_end_ms = hms 8 44 58);
  assert (feat.f_sensitivity_errata_ids = [ "BLS-091200-ERRATUM" ]);
  assert (feat.f_prelock_macro_flags = [ "ISM_1000_ET" ]);
  assert (tgt.t0_ts_ms = hms 8 45 4);
  assert (tgt.t1_ts_ms = hms 14 59 59);
  assert (Array.length feat.f_vec = Array.length feature_names);
  assert (Result.is_ok (audit_boundaries feat tgt));
  (* 3. Cohort & all 3 falsification checks pass on strict PIT pipeline. *)
  let summary = run_cohort_checks () in
  assert (summary.masking_checked = summary.oos_n);
  assert (summary.boundary_audited = 240);
  assert (summary.oos_ic > 0.30 && summary.oos_p < 0.01);
  assert summary.resampled_placebo.pass;
  assert summary.non_release_placebo.pass;
  assert (
    Result.is_ok
      (check_post_lock_bit_identity
         ~policy:strict_policy
         summary.canonical_model
         canonical_day));
  (* 4. Strict PIT builder & evaluator reject invalid/late inputs directly. *)
  expect_error
    "date-only consensus"
    (build_features
       { canonical_day with
         consensus = { canonical_day.consensus with cs_date_only = true }
       });
  expect_error
    "late consensus (>=08:30:00)"
    (build_features
       { canonical_day with
         consensus = { canonical_day.consensus with cs_receipt_ms = hms 8 30 0 }
       });
  expect_error
    "erratum-only BLS stream (09:12:00)"
    (build_features
       { canonical_day with
         bls_packets = List.filter (fun p -> p.is_erratum) canonical_day.bls_packets
       });
  expect_error
    "08:45:04 only (no post-08:29 pre-lock quote)"
    (build_features
       { canonical_day with
         quotes =
           List.filter
             (fun q -> q.q_ts_ms = hms 8 29 0 || q.q_ts_ms >= t_lock)
             canonical_day.quotes
       });
  expect_error
    "t0 delay exceeds 60s cap (08:46:30)"
    (evaluate_target
       { canonical_day with
         quotes =
           List.map
             (fun q ->
                if q.q_ts_ms = hms 8 45 4 then { q with q_ts_ms = hms 8 46 30 } else q)
             canonical_day.quotes
       });
  expect_error
    "missing 14:59:59 exit (15:00:03 cannot fill gap)"
    (evaluate_target
       { canonical_day with
         quotes = List.filter (fun q -> q.q_ts_ms <> hms 14 59 59) canonical_day.quotes
       });
  (* 5. Negative controls: inject post-lock lookahead bugs and assert falsification rejection. *)
  let erratum_leak_policy = { strict_policy with allow_erratum_overwrite = true } in
  expect_error
    "neg-ctrl 1a: masking catches erratum overwrite"
    (check_post_lock_bit_identity
       ~policy:erratum_leak_policy
       summary.canonical_model
       canonical_day);
  let erratum_feat =
    Result.get_ok (build_features_with_policy ~policy:erratum_leak_policy canonical_day)
  in
  assert (erratum_feat.f_bls_packet_id = "BLS-091200-ERRATUM");
  expect_error
    "neg-ctrl 1b: boundary catches erratum overwrite"
    (audit_boundaries erratum_feat tgt);
  let reaction_leak_policy =
    { strict_policy with allow_post_lock_reaction_quote = true }
  in
  expect_error
    "neg-ctrl 2a: masking catches 08:45:04 reaction leak"
    (check_post_lock_bit_identity
       ~policy:reaction_leak_policy
       summary.canonical_model
       canonical_day);
  let reaction_leak_feat =
    Result.get_ok (build_features_with_policy ~policy:reaction_leak_policy canonical_day)
  in
  assert (List.mem (hms 8 45 4) reaction_leak_feat.f_feature_quote_timestamps);
  expect_error
    "neg-ctrl 2b: boundary catches 08:45:04 in reaction"
    (audit_boundaries reaction_leak_feat tgt);
  let exit_leak_policy = { strict_policy with allow_post_1500_exit_quote = true } in
  let gap_day =
    { canonical_day with
      quotes = List.filter (fun q -> q.q_ts_ms <> hms 14 59 59) canonical_day.quotes
    }
  in
  let exit_leak_tgt =
    Result.get_ok (evaluate_target_with_policy ~policy:exit_leak_policy gap_day)
  in
  assert (exit_leak_tgt.t1_ts_ms = hms 15 0 3);
  expect_error
    "neg-ctrl 3: boundary catches 15:00:03 exit quote"
    (audit_boundaries feat exit_leak_tgt);
  (* Negative control 4: placebo leakage flags p < 0.10. *)
  let _, non_releases = generate_synthetic_cohort ~n_release:1 ~n_non_release:40 in
  let leaky_ys =
    Array.map (fun d -> (Result.get_ok (evaluate_target d)).drift_bps) non_releases
  in
  let leaky_preds = Array.map (fun y -> (0.8 *. y) +. 0.1) leaky_ys in
  let leaky_placebo = eval_placebo_stats leaky_preds leaky_ys in
  assert (
    (not leaky_placebo.pass) && leaky_placebo.ic > 0.5 && leaky_placebo.p_one_sided < 0.10);
  Printf.printf
    "  ok rejected %-42s -> IC=%+.4f p=%.6f (< 0.10)\n"
    "neg-ctrl 4: leaked placebo signal"
    leaky_placebo.ic
    leaky_placebo.p_one_sided;
  print_endline "payroll_probe tests passed (all unit tests & lookahead rejections ok)"
;;

let () =
  match Sys.argv with
  | [| _ |] -> print_report ()
  | [| _; "--test" |] -> run_tests ()
  | _ ->
    prerr_endline "usage: payroll-probe [--test]";
    exit 2
;;

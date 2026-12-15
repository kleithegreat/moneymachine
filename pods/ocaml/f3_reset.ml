(* F3 late leveraged-ETF reset surprise: Astra Run 1 Phase 2 equations.

   Source: audit/context/2026-12-15-astra-run1-phase2-f3.md (sections 1-3).
   Reconciliation evidence: audit/context/2026-12-15-f3-hours0-6-reconciliation.md.

   Pure arithmetic on synthetic fixtures only: no market data, no holdings files,
   no network. Every quantity is in dollars or a plain ratio; returns are simple
   (not log) returns; [adv] is dollar ADV of the underlying so scores are
   dimensionless.

   Invariants (checked by [--test]):
   - [reset_need] equals L * A^-(t) - E^-(t) for the defined residuals M, F, K
     (section 1.1), and collapses to A0 * L * (L - 1) * R when beta0 = L and
     M = F = K = 0.
   - [delta_s] minus [naive] equals the boxed structural correction (section 1.2).
   - The +/-1%-of-AUM AP-flow stress radius J is attained at a corner of the
     perturbation box, so the deterministic ranking test
     dS_X - dS_Y > J_X + J_Y is exact (section 2.1).
   - [q_min] solves sqrt (q / (1 - q)) = z / sqrt n_eff with z = 3.41
     (section 2.4), and the Cauchy-Schwarz ceiling holds with equality when every
     differing observation earns the same increment. *)

(* ---- Fund-level accounting (section 1.1) ---- *)

type fund =
  { ticker : string
  ; lev : float (* signed target leverage L_i: 2, -1, -2 *)
  ; a0 : float (* prior-close net assets A_i0 *)
  ; beta0 : float (* actual starting exposure ratio E_i0 / A_i0 *)
  }

(* Residual changes between the two signal timestamps: valuation/financing (M),
   recognized net creation capital (F) and exposure-changing transactions (K). *)
type innovation =
  { dm : float
  ; df : float
  ; dk : float
  }

let no_innovation = { dm = 0.; df = 0.; dk = 0. }

(* A_i^-(t) and E_i^-(t) immediately before a hypothetical reset. *)
let assets_before f ~r ~m ~flow = f.a0 +. (f.a0 *. f.beta0 *. r) +. m +. flow
let exposure_before f ~r ~k = (f.a0 *. f.beta0 *. (1. +. r)) +. k

(* B_i(t), boxed form. *)
let reset_need f ~r ~m ~flow ~k =
  (f.a0 *. (f.lev -. f.beta0))
  +. (f.a0 *. f.beta0 *. (f.lev -. 1.) *. r)
  +. (f.lev *. (m +. flow))
  -. k
;;

(* Textbook special case: beta0 = L and no residuals. *)
let reset_need_standard f ~r = f.a0 *. f.lev *. (f.lev -. 1.) *. r

(* ---- 15:25 versus 15:45 surprise (section 1.2) ---- *)

let late_return ~p_a ~p_b = (p_b /. p_a) -. 1.
let sum_by xs g = List.fold_left (fun acc x -> acc +. g x) 0. xs

(* Exact change in the cross-issuer normalized reset requirement for one stock.
   [innov f] gives that fund's (dM, dF, dK) between a = 15:25 and b = 15:45. *)
let delta_s ~adv ~r_a ~r_late ?(innov = fun _ -> no_innovation) funds =
  sum_by funds (fun f ->
    let i = innov f in
    (f.a0 *. f.beta0 *. (f.lev -. 1.) *. (1. +. r_a) *. r_late)
    +. (f.lev *. (i.dm +. i.df))
    -. i.dk)
  /. adv
;;

(* Naive baseline S^N: the unchanged L (L - 1) multiplication. *)
let naive ~adv ~r_late funds =
  sum_by funds (fun f -> f.a0 *. f.lev *. (f.lev -. 1.) *. r_late) /. adv
;;

(* Boxed closed form of delta_s - naive. *)
let correction ~adv ~r_a ~r_late ?(innov = fun _ -> no_innovation) funds =
  sum_by funds (fun f ->
    let i = innov f in
    (f.a0 *. (f.lev -. 1.) *. ((f.beta0 *. (1. +. r_a)) -. f.lev) *. r_late)
    +. (f.lev *. (i.dm +. i.df))
    -. i.dk)
  /. adv
;;

(* ---- Observable AP-flow proxy F_hat (section 1.3) ---- *)

(* Modeled linear indicative NAV; not an official NAV. *)
let nav_tilde ~n0 ~beta0 ~r = n0 *. (1. +. (beta0 *. r))

type etf_trade =
  { price : float
  ; size : float (* shares *)
  ; r_under : float (* underlying return from prior close at the trade *)
  }

let sgn x = if x > 0. then 1. else if x < 0. then -1. else 0.

(* Returns (q_hat, F_hat, bound) where bound = n_tilde(t) * V(t). The bound
   limits the proxy only, never actual AP flows. *)
let ap_proxy ~n0 ~beta0 ~r_now trades =
  let q_hat =
    sum_by trades (fun t ->
      let d = (t.price /. nav_tilde ~n0 ~beta0 ~r:t.r_under) -. 1. in
      t.size *. sgn d)
  in
  let n_now = nav_tilde ~n0 ~beta0 ~r:r_now in
  q_hat, n_now *. q_hat, n_now *. sum_by trades (fun t -> t.size)
;;

(* ---- Synthetic +/-1% AUM AP-flow stress (sections 2.1 and 3.1) ---- *)

let shock_fraction = 0.01

(* Late move at which a 1%-of-AUM adverse flow equals the mechanical reset,
   assuming beta0 = L and R(15:25) = 0. *)
let critical_late_move lev = shock_fraction *. Float.abs lev /. (lev *. (lev -. 1.))

(* J_j = 0.01 * sum |L_i| A_i0 / ADV_j. *)
let stress_radius ~adv funds =
  shock_fraction *. sum_by funds (fun f -> Float.abs f.lev *. f.a0) /. adv
;;

(* dS_j^stress = dS_hat_j + sum L_i eps_i / ADV_j, with |eps_i| <= 0.01 A_i0. *)
let stressed ~adv ~ds_hat funds eps =
  if List.length eps <> List.length funds
  then invalid_arg "stressed: one perturbation per fund";
  List.iter2
    (fun f e ->
       if Float.abs e > (shock_fraction *. f.a0) +. 1e-9
       then invalid_arg "stressed: perturbation outside +/-1% of AUM")
    funds
    eps;
  ds_hat +. (List.fold_left2 (fun acc f e -> acc +. (f.lev *. e)) 0. funds eps /. adv)
;;

(* Deterministic robustness test, not a confidence interval. *)
let rank_survives ~ds_x ~j_x ~ds_y ~j_y = ds_x -. ds_y > j_x +. j_y

(* ---- Anticipatory hedging attenuation (section 2.2) ---- *)

let captured ~h ~o = (1. -. h) *. (1. -. o)

(* ---- Confirmation wall and disagreement ceiling (sections 2.3-2.4) ---- *)

let z_wall = 3.41

(* Required standardized mean per endpoint: m / sigma = z / sqrt N_eff. *)
let wall n_eff = z_wall /. sqrt n_eff

(* G_S >= C_S + max (m_S, G_B - C_B + m_D). *)
let gross_hurdle ~c_s ~m_s ~g_b ~c_b ~m_d = c_s +. Float.max m_s (g_b -. c_b +. m_d)

(* Cauchy-Schwarz ceiling on the standardized incremental mean when a fraction
   1 - q of scheduled observations has D = 0. *)
let ceiling q = sqrt (q /. (1. -. q))

(* Minimum actionable disagreement frequency: q >= z^2 / (N_eff + z^2). *)
let q_min n_eff =
  let z2 = z_wall *. z_wall in
  z2 /. (n_eff +. z2)
;;

let q_trade_feasible ~n_eff ~q = q >= q_min n_eff

(* Population mean and standard deviation, as in E[D] and sigma_D. *)
let mean_sd xs =
  let n = float_of_int (Array.length xs) in
  let mu = Array.fold_left ( +. ) 0. xs /. n in
  let var = Array.fold_left (fun a x -> a +. ((x -. mu) *. (x -. mu))) 0. xs /. n in
  mu, sqrt var
;;

(* ---- Disagreement rates (section 3.1) ---- *)

let ratio num den = if den = 0 then 0. else float_of_int num /. float_of_int den

(* q_rank over comparable stock pairs: pairs where both scores are strictly
   ordered under each model. *)
let q_rank naive_scores structural_scores =
  let a = Array.of_list naive_scores
  and b = Array.of_list structural_scores in
  if Array.length a <> Array.length b then invalid_arg "q_rank: length mismatch";
  let rev = ref 0
  and cmp = ref 0 in
  for i = 0 to Array.length a - 1 do
    for j = i + 1 to Array.length a - 1 do
      let s = sgn (a.(i) -. a.(j))
      and t = sgn (b.(i) -. b.(j)) in
      if s <> 0. && t <> 0.
      then (
        incr cmp;
        if s <> t then incr rev)
    done
  done;
  ratio !rev !cmp
;;

(* q_sign over comparable (both nonzero) stock scores. *)
let q_sign naive_scores structural_scores =
  let pairs = List.combine naive_scores structural_scores in
  let comparable = List.filter (fun (a, b) -> a <> 0. && b <> 0.) pairs in
  let opposite = List.filter (fun (a, b) -> sgn a <> sgn b) comparable in
  ratio (List.length opposite) (List.length comparable)
;;

(* q_trade over all scheduled observations; only this rate supports the
   incremental confirmation ceiling. *)
let q_trade ~equal naive_positions structural_positions =
  let pairs = List.combine naive_positions structural_positions in
  let differ = List.filter (fun (a, b) -> not (equal a b)) pairs in
  ratio (List.length differ) (List.length pairs)
;;

(* ---- Issuer-specific swap exposure (reconciliation finding, rows 3 and 7) ----

   Pre-window N-PORT filings encode the same swap differently by issuer
   (see the reconciliation audit): GraniteShares reports valUSD = notional at
   inception + unrealized appreciation (the marked exposure), with notionalAmt
   left at inception; Direxion reports signed notionalAmt = current exposure and
   valUSD = unrealized appreciation (fair value). Summing one field across
   issuers therefore mixes exposure with fair value. *)

type issuer =
  | Graniteshares
  | Direxion

type swap_line =
  { val_usd : float
  ; notional : float
  ; unrealized : float
  }

let swap_exposure issuer s =
  match issuer with
  | Graniteshares -> s.val_usd
  | Direxion -> s.notional
;;

let swap_fair_value issuer s =
  match issuer with
  | Graniteshares -> s.unrealized
  | Direxion -> s.val_usd
;;

let beta_of ~issuer ~net_assets ~direct_equity swaps =
  (direct_equity +. sum_by swaps (swap_exposure issuer)) /. net_assets
;;

(* ---- Report (synthetic only) ---- *)

let pct x = 100. *. x

let print_report () =
  print_endline "F3 reset equations: synthetic report (no market data)";
  print_endline "";
  print_endline "Section 2.1: 1%-of-AUM AP shock vs 50 bp late move (beta0 = L, R_a = 0)";
  Printf.printf
    "  %4s  %6s  %10s  %10s  %10s\n"
    "L"
    "L(L-1)"
    "reset%AUM"
    "shock%AUM"
    "crit_bp";
  List.iter
    (fun l ->
       Printf.printf
         "  %+4.0f  %6.0f  %10.2f  %10.2f  %10.1f\n"
         l
         (l *. (l -. 1.))
         (pct (l *. (l -. 1.) *. 0.005))
         (pct (shock_fraction *. Float.abs l))
         (1e4 *. critical_late_move l))
    [ 2.; -1.; -2. ];
  print_endline "";
  print_endline "Section 2.4: minimum actionable disagreement q >= 3.41^2 / (N + 3.41^2)";
  List.iter
    (fun n ->
       Printf.printf
         "  N_eff=%4.0f  q_min=%6.2f%%  wall=%.3f SD\n"
         n
         (pct (q_min n))
         (wall n))
    [ 35.; 69.; 70.; 138. ];
  print_endline "";
  print_endline "Section 2.2: capturable fraction (1-h)(1-o)";
  List.iter
    (fun (h, o) ->
       Printf.printf
         "  h=%3.0f%% o=%3.0f%% -> %5.1f%%\n"
         (pct h)
         (pct o)
         (pct (captured ~h ~o)))
    [ 0., 0.; 0.5, 0.; 0.5, 0.5; 0.75, 0.5; 0.9, 0.5; 1., 0.5 ]
;;

(* ---- Tests ---- *)

let close ?(tol = 1e-12) a b = Float.abs (a -. b) <= tol *. Float.max 1. (Float.abs b)

let check name ok =
  if not ok then failwith ("FAIL " ^ name);
  Printf.printf "  ok %s\n" name
;;

let check_close ?tol name a b =
  if not (close ?tol a b)
  then failwith (Printf.sprintf "FAIL %s: %.17g <> %.17g" name a b);
  Printf.printf "  ok %s\n" name
;;

let fund ?(ticker = "X") ?beta0 lev a0 =
  { ticker; lev; a0; beta0 = Option.value beta0 ~default:lev }
;;

let test_identity () =
  (* Exact identity B = L A^- - E^- over a deterministic grid of inputs. *)
  let worst = ref 0. in
  List.iter
    (fun lev ->
       List.iter
         (fun beta0 ->
            List.iter
              (fun r ->
                 List.iter
                   (fun (m, flow, k) ->
                      let f = fund ~beta0 lev 1e8 in
                      let direct =
                        (lev *. assets_before f ~r ~m ~flow) -. exposure_before f ~r ~k
                      in
                      let boxed = reset_need f ~r ~m ~flow ~k in
                      worst
                      := Float.max !worst (Float.abs (direct -. boxed) /. Float.abs f.a0))
                   [ 0., 0., 0.; 1e5, -2e6, 3e5; -4e5, 1e6, -7e5 ])
              [ -0.12; -0.05; 0.; 0.031 ])
         [ lev; lev *. 0.97; lev *. 1.04 ])
    [ 2.; -1.; -2. ];
  check "1.1 boxed B equals L*A^- - E^- (grid of 108 cases)" (!worst < 1e-12);
  let f = fund 2. 5e7 in
  check_close
    "1.1 standard case reduces to A0*L*(L-1)*R"
    (reset_need f ~r:0.013 ~m:0. ~flow:0. ~k:0.)
    (reset_need_standard f ~r:0.013)
;;

let test_late_identity () =
  let p0 = 100.
  and pa = 95.
  and pb = 95.475 in
  let ra = (pa /. p0) -. 1.
  and rb = (pb /. p0) -. 1. in
  let rl = late_return ~p_a:pa ~p_b:pb in
  check_close "1.2 R(b) - R(a) = (1 + R(a)) r_late" (rb -. ra) ((1. +. ra) *. rl)
;;

let test_correction () =
  let funds =
    [ fund ~ticker:"A" ~beta0:2.06 2. 3e8
    ; fund ~ticker:"B" ~beta0:(-0.98) (-1.) 4e7
    ; fund ~ticker:"C" ~beta0:(-2.1) (-2.) 1e7
    ]
  in
  let innov f =
    match f.ticker with
    | "A" -> { dm = 1e5; df = 2e6; dk = 5e5 }
    | "B" -> { dm = -3e4; df = -4e5; dk = 0. }
    | _ -> no_innovation
  in
  let adv = 2e10
  and r_a = -0.021
  and r_late = 0.0043 in
  check_close
    ~tol:1e-10
    "1.2 delta_s - naive equals boxed correction"
    (delta_s ~adv ~r_a ~r_late ~innov funds -. naive ~adv ~r_late funds)
    (correction ~adv ~r_a ~r_late ~innov funds);
  (* Differencing B(b) - B(a) fund by fund reproduces delta_s. *)
  let by_reset =
    sum_by funds (fun f ->
      let i = innov f in
      let pa = 1. +. r_a in
      let r_b = (pa *. (1. +. r_late)) -. 1. in
      let b_a = reset_need f ~r:r_a ~m:0. ~flow:0. ~k:0. in
      let b_b = reset_need f ~r:r_b ~m:i.dm ~flow:i.df ~k:i.dk in
      b_b -. b_a)
    /. adv
  in
  check_close
    ~tol:1e-10
    "1.2 delta_s equals differenced B(b) - B(a)"
    by_reset
    (delta_s ~adv ~r_a ~r_late ~innov funds)
;;

let test_wrong_ranking () =
  (* Section 1.4 table 1: equal A0/ADV, exact leverage, zero residuals. *)
  let x = [ fund ~ticker:"X" 2. 1. ]
  and y = [ fund ~ticker:"Y" 2. 1. ] in
  let nx = naive ~adv:1. ~r_late:0.005 x
  and ny = naive ~adv:1. ~r_late:0.0049 y
  and sx = delta_s ~adv:1. ~r_a:(-0.05) ~r_late:0.005 x
  and sy = delta_s ~adv:1. ~r_a:0. ~r_late:0.0049 y in
  check_close "1.4 X naive reset +1.00% AUM" nx 0.0100;
  check_close "1.4 Y naive reset +0.98% AUM" ny 0.0098;
  check_close "1.4 X exact surprise +0.95% AUM" sx 0.0095;
  check_close "1.4 Y exact surprise +0.98% AUM" sy 0.0098;
  check "1.4 naive ranks X > Y" (nx > ny);
  check "1.4 structural ranks Y > X (wrong ranking)" (sy > sx);
  check "1.4 q_rank = 1 on the pair" (q_rank [ nx; ny ] [ sx; sy ] = 1.)
;;

let test_wrong_sign () =
  (* Section 1.4 table 2: synthetic +1% AUM net creation into the -2x fund. *)
  let fx = fund ~ticker:"X" (-2.) 1.
  and fy = fund ~ticker:"Y" 2. 1. in
  let innov f =
    if f.ticker = "X" then { dm = 0.; df = 0.01 *. f.a0; dk = 0. } else no_innovation
  in
  let nx = naive ~adv:1. ~r_late:0.002 [ fx ]
  and ny = naive ~adv:1. ~r_late:0.005 [ fy ]
  and sx = delta_s ~adv:1. ~r_a:0. ~r_late:0.002 ~innov [ fx ]
  and sy = delta_s ~adv:1. ~r_a:0. ~r_late:0.005 ~innov [ fy ] in
  check_close "1.4 X naive reset +1.20% AUM" nx 0.0120;
  check_close "1.4 Y naive reset +1.00% AUM" ny 0.0100;
  check_close "1.4 X structural reset -0.80% AUM" sx (-0.0080);
  check_close "1.4 Y structural reset +1.00% AUM" sy 0.0100;
  check "1.4 naive buys X harder than Y" (nx > ny);
  check "1.4 structural sells X (wrong sign)" (sx < 0.);
  check "1.4 q_sign = 1/2" (q_sign [ nx; ny ] [ sx; sy ] = 0.5);
  check
    "1.4 L(L-1) > 0 for every leverage"
    (List.for_all (fun l -> l *. (l -. 1.) > 0.) [ 2.; -1.; -2. ])
;;

let test_section_2_1 () =
  check_close "2.1 critical move +2x = 100 bp" (critical_late_move 2.) 0.0100;
  check_close "2.1 critical move -1x = 50 bp" (critical_late_move (-1.)) 0.0050;
  check_close "2.1 critical move -2x = 33.3 bp" (critical_late_move (-2.)) (0.01 /. 3.);
  (* At the critical move the reset equals the adverse shock exposure. *)
  List.iter
    (fun l ->
       let f = fund l 1. in
       let r = critical_late_move l in
       let reset = delta_s ~adv:1. ~r_a:0. ~r_late:r [ f ] in
       let shock = Float.abs l *. shock_fraction in
       check_close
         (Printf.sprintf "2.1 reset = shock at critical move (L=%+.0f)" l)
         reset
         shock)
    [ 2.; -1.; -2. ];
  (* J and its attainment at the corners of the +/-1% box. *)
  let funds =
    [ fund ~ticker:"A" 2. 3e8; fund ~ticker:"B" (-1.) 5e7; fund ~ticker:"C" (-2.) 2e7 ]
  in
  let adv = 4e9 in
  let j = stress_radius ~adv funds in
  check_close "2.1 J = 0.01 * sum |L| A0 / ADV" j (0.01 *. (6e8 +. 5e7 +. 4e7) /. adv);
  let ds_hat = 0.0021 in
  let corners =
    List.fold_left
      (fun acc f ->
         List.concat_map
           (fun eps -> [ eps @ [ 0.01 *. f.a0 ]; eps @ [ -0.01 *. f.a0 ] ])
           acc)
      [ [] ]
      funds
  in
  let scores = List.map (stressed ~adv ~ds_hat funds) corners in
  let hi = List.fold_left Float.max neg_infinity scores
  and lo = List.fold_left Float.min infinity scores in
  check_close "2.1 max over corners = dS_hat + J" hi (ds_hat +. j);
  check_close "2.1 min over corners = dS_hat - J" lo (ds_hat -. j);
  check
    "2.1 stressed rejects |eps| > 1% AUM"
    (match stressed ~adv ~ds_hat funds [ 0.011 *. 3e8; 0.; 0. ] with
     | _ -> false
     | exception Invalid_argument _ -> true);
  (* Ranking robustness: exact boundary behaviour. *)
  (* Dyadic values so the equality boundary is exact in binary floating point. *)
  let j_x = 0.25
  and j_y = 0.125 in
  check
    "2.1 separation > J_X + J_Y survives"
    (rank_survives ~ds_x:0.75 ~j_x ~ds_y:0.25 ~j_y);
  check
    "2.1 separation = J_X + J_Y fails"
    (not (rank_survives ~ds_x:0.5 ~j_x ~ds_y:0.125 ~j_y));
  (* The worst joint shock (X down, Y up) is what the test guards against. *)
  let worst_gap = 0.75 -. j_x -. (0.25 +. j_y) in
  check "2.1 worst joint shock keeps X above Y" (worst_gap > 0.)
;;

let test_section_2_4 () =
  List.iter
    (fun (n, expect) ->
       check_close
         ~tol:5e-5
         (Printf.sprintf "2.4 q_min(N=%.0f) = %.2f%%" n (100. *. expect))
         (q_min n)
         expect)
    [ 35., 0.2494; 69., 0.1442; 70., 0.1425; 138., 0.0777 ];
  (* q_min is exactly where the ceiling meets the wall. *)
  List.iter
    (fun n ->
       check_close
         (Printf.sprintf "2.4 ceiling(q_min) = 3.41/sqrt(%.0f)" n)
         (ceiling (q_min n))
         (wall n))
    [ 35.; 69.; 70.; 138. ];
  check "2.4 q = 7.0% infeasible at N=138" (not (q_trade_feasible ~n_eff:138. ~q:0.070));
  check "2.4 q = 8.0% feasible at N=138" (q_trade_feasible ~n_eff:138. ~q:0.080);
  check "2.4 q = 14.0% infeasible at N=70" (not (q_trade_feasible ~n_eff:70. ~q:0.140));
  (* Cauchy-Schwarz: equality when all nonzero D are equal, strict otherwise. *)
  let n = 200
  and k = 30 in
  let q = float_of_int k /. float_of_int n in
  let flat = Array.init n (fun i -> if i < k then 0.0042 else 0.) in
  let mu, sd = mean_sd flat in
  check_close ~tol:1e-9 "2.4 equal increments attain sqrt(q/(1-q))" (mu /. sd) (ceiling q);
  let mixed =
    Array.init n (fun i -> if i < k then 0.001 *. float_of_int (1 + (i mod 7)) else 0.)
  in
  let mu, sd = mean_sd mixed in
  check "2.4 variable increments stay below the ceiling" (mu /. sd < ceiling q);
  let signed =
    Array.init n (fun i -> if i < k then if i mod 3 = 0 then -0.004 else 0.006 else 0.)
  in
  let mu, sd = mean_sd signed in
  check "2.4 negative increments stay below the ceiling" (mu /. sd < ceiling q);
  (* Section 2.3 boxed hurdle. *)
  check_close
    "2.3 G_S >= C_S + max(m_S, G_B - C_B + m_D)"
    (gross_hurdle ~c_s:0.0012 ~m_s:0.00163 ~g_b:0.0015 ~c_b:0.0012 ~m_d:0.00113)
    (0.0012 +. 0.00163);
  check_close "2.2 50%/50% attenuation captures 25%" (captured ~h:0.5 ~o:0.5) 0.25
;;

let test_rates () =
  check
    "3.1 q_trade counts identical-position observations in the denominator"
    (q_trade ~equal:( = ) [ 1; 0; -1; 1; 0 ] [ 1; 0; 1; 1; -1 ] = 0.4);
  check "3.1 q_rank ignores ties" (q_rank [ 1.; 1.; 2. ] [ 3.; 2.; 1. ] = 1.);
  check "3.1 q_sign ignores zero scores" (q_sign [ 0.; 1.; -1. ] [ 1.; -1.; -1. ] = 0.5)
;;

let test_proxy () =
  let n0 = 50.
  and beta0 = 2. in
  let trades =
    [ { price = 51.2; size = 1000.; r_under = 0.01 } (* nav 51.0: premium *)
    ; { price = 50.8; size = 400.; r_under = 0.01 } (* discount *)
    ; { price = 51.0; size = 900.; r_under = 0.01 } (* at nav: zero *)
    ; { price = 49.0; size = 300.; r_under = -0.02 } (* nav 48.0: premium *)
    ]
  in
  let q_hat, f_hat, bound = ap_proxy ~n0 ~beta0 ~r_now:0.005 trades in
  check_close "1.3 n_tilde = n0 (1 + beta0 R)" (nav_tilde ~n0 ~beta0 ~r:0.01) 51.;
  check_close "1.3 q_hat = sum v sgn(d)" q_hat 900.;
  check_close "1.3 F_hat = n_tilde(t) q_hat" f_hat (50.5 *. 900.);
  check "1.3 |F_hat| <= n_tilde V" (Float.abs f_hat <= bound);
  check_close "1.3 bound = n_tilde(t) * V(t)" bound (50.5 *. 2600.)
;;

let test_issuer_mapping () =
  (* Synthetic lines shaped like each issuer's N-PORT convention, same economics:
     net assets 100, target 2x, inception notional 150, unrealized +50. *)
  let gs = [ { val_usd = 200.; notional = 150.; unrealized = 50. } ] in
  let dx = [ { val_usd = 50.; notional = 200.; unrealized = 50. } ] in
  check_close
    "7 GraniteShares beta from valUSD = 2"
    (beta_of ~issuer:Graniteshares ~net_assets:100. ~direct_equity:0. gs)
    2.;
  check_close
    "7 Direxion beta from notionalAmt = 2"
    (beta_of ~issuer:Direxion ~net_assets:100. ~direct_equity:0. dx)
    2.;
  check_close
    "7 fair value agrees across conventions"
    (sum_by gs (swap_fair_value Graniteshares))
    (sum_by dx (swap_fair_value Direxion));
  let naive_sum = sum_by gs (fun s -> s.val_usd) +. sum_by dx (fun s -> s.val_usd) in
  check
    "7 summing valUSD across issuers mixes exposure with fair value"
    (naive_sum <> 400.);
  (* Direxion bear funds carry negative notional: sign survives aggregation. *)
  let bear = [ { val_usd = 1.; notional = -100.; unrealized = 1. } ] in
  check_close
    "7 Direxion -1x beta keeps its sign"
    (beta_of ~issuer:Direxion ~net_assets:100. ~direct_equity:0. bear)
    (-1.)
;;

let run_tests () =
  test_identity ();
  test_late_identity ();
  test_correction ();
  test_wrong_ranking ();
  test_wrong_sign ();
  test_section_2_1 ();
  test_section_2_4 ();
  test_rates ();
  test_proxy ();
  test_issuer_mapping ();
  print_endline "f3_reset tests passed"
;;

let () =
  match Sys.argv with
  | [| _ |] -> print_report ()
  | [| _; "--test" |] -> run_tests ()
  | _ ->
    prerr_endline "usage: f3-reset [--test]";
    exit 2
;;

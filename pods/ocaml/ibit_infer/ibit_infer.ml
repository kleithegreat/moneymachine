(* Frozen H-1 inference; see ibit_infer.mli. Every open convention takes the less
   favorable candidate and is listed in [unresolved]. *)

let parent_seed = "moneymachine|85c5ab32|astra-p2-hl-ibit-bip|v1"
let replications = 9999
let placebo_alpha = 0.025
let min_dates = 50
let min_weeks = 20
let min_slow_dates = 25
let min_n_eff = 50.
let min_coverage = 0.95
let max_pool_unavailable = 0.05

let unresolved =
  [ ( "n_eff standard deviation divisor"
    , "sd(Z) in N_eff = min(N, sd^2/SE*^2) is unspecified; gates use divisor N (smaller \
       N_eff) and also report divisor N-1" )
  ; ( "regression cluster correction"
    , "\"finite-sample-corrected\" sandwich is unspecified; uses CR1, G/(G-1) \
       (N-1)/(N-K), the larger common choice, which reduces to the paired-mean formula \
       without controls" )
  ; ( "wild bootstrap cluster level"
    , "11.4 does not say day or week clusters for the regression bootstrap; computes \
       both and gates on the larger p" )
  ; ( "wild bootstrap statistic"
    , "11.4 says recompute the structural coefficient; gates on the unstudentized \
       coefficient and reports the CR1-studentized week p as a diagnostic" )
  ; ( "draw hash message"
    , "11.1 names the hashed fields, not their serialization; uses \
       seed|placebo|replication|cluster (sign) and seed|placebo|replication|session|ms \
       (ranking), the cluster being the day or the week_of_day id (Ibit_admit's \
       convention, so changing it changes the draws), replications numbered 1..B, \
       placebo ids structural-week-sign-flip, structural-wild-week and \
       structural-wild-day" )
  ; "Rademacher bit", "uses the low bit of the first SHA-256 byte: even is +1, odd is -1"
  ; ( "column scaling"
    , "7.4 says standardize without moving the intercept; divides each raw paired \
       difference by its sample standard deviation without centering (1 if zero). Point \
       estimates and standard errors are invariant; only conditioning is affected" )
  ; ( "numerical rank tolerance"
    , "largest singular value x max(rows, cols) x machine epsilon on the scaled design" )
  ; ( "coverage cells"
    , "5.8 says separately by strategy, comparator, latency and era; requires 95% in \
       every full four-key cell and in every one-key marginal" )
  ; ( "best calendar week"
    , "11.5 does not define best; removes each week in turn and requires the smallest \
       remaining mean to be positive" )
  ; ( "wrong-sign contrast"
    , "11.3 asks for a day-clustered bound on buy minus sell; uses independent samples \
       on common days with the 10.2 cluster form. Common block support is upstream's" )
  ; ( "Holm family level"
    , "10.5 requires Holm for promoted secondaries without fixing the family level; \
       adjusted p-values are returned and the level is the caller's" )
  ; ( "ties"
    , "draws equal to the observed statistic count as at least as extreme. Sign-flip \
       draws within 2 (G+1) eps sum_g |c_g| of it count as ties too, since sums of the \
       same terms in another sign pattern can differ by rounding (e.g. 2/3+1/3-1/3 vs \
       2/3-1/3+1/3); this can only raise p" )
  ]
;;

let floor_div a b = if a >= 0 then a / b else -((-a + b - 1) / b)

(* Week 0 starts Monday 1970-01-05 (day 4), matching Ibit_admit.week_of_date (PR 24),
   so week ids agree across modules. *)
let week_of_day d = floor_div (d - 4) 7

(* --- Student t ---------------------------------------------------------- *)

(* Lanczos, g = 7, n = 9. *)
let lanczos =
  [| 0.99999999999980993
   ; 676.5203681218851
   ; -1259.1392167224028
   ; 771.32342877765313
   ; -176.61502916214059
   ; 12.507343278686905
   ; -0.13857109526572012
   ; 9.9843695780195716e-6
   ; 1.5056327351493116e-7
  |]
;;

let rec log_gamma x =
  if x < 0.5
  then log (Float.pi /. Float.abs (sin (Float.pi *. x))) -. log_gamma (1. -. x)
  else (
    let x = x -. 1. in
    let a = ref lanczos.(0) in
    let t = x +. 7.5 in
    for i = 1 to 8 do
      a := !a +. (lanczos.(i) /. (x +. float i))
    done;
    (0.5 *. log (2. *. Float.pi)) +. ((x +. 0.5) *. log t) -. t +. log !a)
;;

(* Continued fraction for the incomplete beta (modified Lentz). *)
let beta_cf a b x =
  let tiny = 1e-300 in
  let qab = a +. b
  and qap = a +. 1.
  and qam = a -. 1. in
  let c = ref 1. in
  let d = ref (1. -. (qab *. x /. qap)) in
  if Float.abs !d < tiny then d := tiny;
  d := 1. /. !d;
  let h = ref !d in
  let m = ref 1 in
  let fin = ref false in
  while (not !fin) && !m <= 10_000 do
    let mf = float !m in
    let m2 = 2. *. mf in
    let aa = mf *. (b -. mf) *. x /. ((qam +. m2) *. (a +. m2)) in
    d := 1. +. (aa *. !d);
    if Float.abs !d < tiny then d := tiny;
    c := 1. +. (aa /. !c);
    if Float.abs !c < tiny then c := tiny;
    d := 1. /. !d;
    h := !h *. !d *. !c;
    let aa = -.(a +. mf) *. (qab +. mf) *. x /. ((a +. m2) *. (qap +. m2)) in
    d := 1. +. (aa *. !d);
    if Float.abs !d < tiny then d := tiny;
    c := 1. +. (aa /. !c);
    if Float.abs !c < tiny then c := tiny;
    d := 1. /. !d;
    let del = !d *. !c in
    h := !h *. del;
    if Float.abs (del -. 1.) < 1e-16 then fin := true;
    incr m
  done;
  !h
;;

let inc_beta a b x =
  if x <= 0.
  then 0.
  else if x >= 1.
  then 1.
  else (
    let bt =
      exp
        (log_gamma (a +. b)
         -. log_gamma a
         -. log_gamma b
         +. (a *. log x)
         +. (b *. log (1. -. x)))
    in
    if x < (a +. 1.) /. (a +. b +. 2.)
    then bt *. beta_cf a b x /. a
    else 1. -. (bt *. beta_cf b a (1. -. x) /. b))
;;

let t_cdf ~df t =
  if df < 1 then invalid_arg "t_cdf: df < 1";
  if Float.is_nan t
  then Float.nan
  else if t = Float.infinity
  then 1.
  else if t = Float.neg_infinity
  then 0.
  else (
    let v = float df in
    let tail = 0.5 *. inc_beta (v /. 2.) 0.5 (v /. (v +. (t *. t))) in
    if t >= 0. then 1. -. tail else tail)
;;

let t_quantile ~df p =
  if df < 1 then invalid_arg "t_quantile: df < 1";
  if not (p > 0. && p < 1.) then invalid_arg "t_quantile: p outside (0, 1)";
  let upper q =
    let hi = ref 1. in
    while t_cdf ~df !hi < q do
      hi := !hi *. 2.
    done;
    let lo = ref 0.
    and hi = ref !hi in
    for _ = 1 to 200 do
      let mid = 0.5 *. (!lo +. !hi) in
      if t_cdf ~df mid < q then lo := mid else hi := mid
    done;
    0.5 *. (!lo +. !hi)
  in
  if p = 0.5 then 0. else if p > 0.5 then upper p else -.upper (1. -. p)
;;

let t975 g = t_quantile ~df:(g - 1) 0.975

(* --- Status --------------------------------------------------------------- *)

type status =
  | Met
  | Not_met of string list
  | Unmeasurable of string list

let all ss =
  let unm =
    List.concat_map
      (function
        | Unmeasurable r -> r
        | _ -> [])
      ss
  and nm =
    List.concat_map
      (function
        | Not_met r -> r
        | _ -> [])
      ss
  in
  if unm <> [] then Unmeasurable (unm @ nm) else if nm <> [] then Not_met nm else Met
;;

let status_to_string = function
  | Met -> "met"
  | Not_met r -> "not met: " ^ String.concat "; " r
  | Unmeasurable r -> "unmeasurable: " ^ String.concat "; " r
;;

(* --- Types ---------------------------------------------------------------- *)

type era =
  | Fast
  | Slow

type obs =
  { z : float
  ; day : int
  ; week : int
  ; era : era
  }

type failure =
  | Invalid_input of string
  | Too_few_clusters of string * int
  | Degenerate_se of string
  | Rank_deficient of design

and design =
  { rows : int
  ; cols : int
  ; rank : int
  ; scales : float array
  ; singular_values : float array
  ; condition : float
  ; rank_tol : float
  ; leverage : float array
  ; max_leverage : float
  ; intercept_weights : float array
  ; max_abs_weight : float
  ; negative_weight_sum : float
  }

let failure_to_string = function
  | Invalid_input s -> "invalid input: " ^ s
  | Too_few_clusters (l, g) -> Printf.sprintf "%d %s cluster(s), need 2" g l
  | Degenerate_se s -> "degenerate standard error: " ^ s
  | Rank_deficient d ->
    Printf.sprintf
      "rank-deficient design: rank %d of %d columns (condition %g)"
      d.rank
      d.cols
      d.condition
;;

type cluster =
  { g : int
  ; se : float
  ; lcb : float
  }

let ( let* ) = Result.bind

(* Distinct keys, ascending, each with its members' indices in input order. *)
let groups keys =
  let tbl = Hashtbl.create 64 in
  Array.iteri
    (fun i k ->
       let prev = Option.value ~default:[] (Hashtbl.find_opt tbl k) in
       Hashtbl.replace tbl k (i :: prev))
    keys;
  Hashtbl.fold (fun k is acc -> (k, Array.of_list (List.rev is)) :: acc) tbl []
  |> List.sort (fun (a, _) (b, _) -> compare a b)
  |> Array.of_list
;;

let distinct keys = Array.length (groups keys)
let finite x = Float.is_finite x

(* Finite inputs can still overflow in float sums (|z| near 1e155 squares past
   max_float). Such a result is refused like a non-finite input, never returned. *)
let require_finite what fields =
  match List.filter (fun (_, x) -> not (finite x)) fields with
  | [] -> Ok ()
  | bad ->
    Error
      (Invalid_input
         (Printf.sprintf
            "%s overflows floating point: %s not finite"
            what
            (String.concat ", " (List.map fst bad))))
;;

(* A day must sit in its own Monday-start week and in one era. *)
let check_calendar days weeks eras =
  let n = Array.length days in
  let era_of = Hashtbl.create 64 in
  let rec go i =
    if i = n
    then Ok ()
    else if weeks.(i) <> week_of_day days.(i)
    then
      Error
        (Invalid_input
           (Printf.sprintf
              "day %d is in week %d, not %d"
              days.(i)
              (week_of_day days.(i))
              weeks.(i)))
    else (
      match Hashtbl.find_opt era_of days.(i) with
      | Some e when e <> eras.(i) ->
        Error (Invalid_input (Printf.sprintf "day %d has two eras" days.(i)))
      | _ ->
        Hashtbl.replace era_of days.(i) eras.(i);
        go (i + 1))
  in
  go 0
;;

let cluster_of ~level ~estimate ~g ~var =
  if g < 2
  then Error (Too_few_clusters (level, g))
  else (
    let se = sqrt var in
    if (not (finite se)) || se <= 0.
    then Error (Degenerate_se (Printf.sprintf "%s-cluster SE %g" level se))
    else Ok { g; se; lcb = estimate -. (t975 g *. se) })
;;

(* --- Clustered paired means ----------------------------------------------- *)

type mean_inference =
  { n : int
  ; mean : float
  ; sd : float
  ; sd_pop : float
  ; by_day : cluster
  ; by_week : cluster
  ; se_star : float
  ; lcb95 : float
  ; n_eff : float
  ; n_eff_sample_sd : float
  ; mde_bps : float
  ; dates : int
  ; weeks : int
  ; slow_dates : int
  }

let sum a = Array.fold_left ( +. ) 0. a

(* 10.2: SE^2 = G/(G-1) sum_g U_g^2 / N^2, with U_g = sum_{i in g} (z_i - mean). *)
(* Cluster sums of squares are taken in exact rationals over the inputs' binary values:
   in floats, clusters whose deviations cancel exactly leave a rounding residue that
   reads as a small positive SE (numerics audit D7). [contrib] holds each observation's
   exact contribution to its cluster sum. *)
let exact_cluster_var ~level ~estimate ~scale keys (contrib : Q.t array) =
  let gs = groups keys in
  let g = Array.length gs in
  let ss =
    Array.fold_left
      (fun acc (_, is) ->
         let u = Array.fold_left (fun a i -> Q.add a contrib.(i)) Q.zero is in
         Q.add acc (Q.mul u u))
      Q.zero
      gs
  in
  if g < 2
  then Error (Too_few_clusters (level, g))
  else if Q.sign ss = 0
  then Error (Degenerate_se (level ^ "-cluster SE is exactly zero"))
  else (
    let var = Q.to_float (Q.mul (Q.of_ints g (g - 1)) (Q.mul scale ss)) in
    cluster_of ~level ~estimate ~g ~var)
;;

let mean_cluster ~level z mean keys =
  let n = Array.length z in
  let zq = Array.map Q.of_float z in
  let mq = Q.div (Array.fold_left Q.add Q.zero zq) (Q.of_int n) in
  exact_cluster_var
    ~level
    ~estimate:mean
    ~scale:(Q.of_ints 1 (n * n))
    keys
    (Array.map (fun x -> Q.sub x mq) zq)
;;

let mean_inference (os : obs list) =
  let a = Array.of_list os in
  let n = Array.length a in
  let z = Array.map (fun o -> o.z) a
  and days = Array.map (fun o -> o.day) a
  and weeks = Array.map (fun (o : obs) -> o.week) a
  and eras = Array.map (fun (o : obs) -> o.era) a in
  let* () = if n < 2 then Error (Invalid_input "fewer than 2 observations") else Ok () in
  let* () =
    if Array.for_all finite z then Ok () else Error (Invalid_input "non-finite outcome")
  in
  let* () = check_calendar days weeks eras in
  let fn = float n in
  let mean = sum z /. fn in
  let ss = Array.fold_left (fun acc x -> acc +. ((x -. mean) *. (x -. mean))) 0. z in
  let sd = sqrt (ss /. (fn -. 1.))
  and sd_pop = sqrt (ss /. fn) in
  let* () = require_finite "mean" [ "mean", mean; "sd", sd; "sd_pop", sd_pop ] in
  let* by_day = mean_cluster ~level:"day" z mean days in
  let* by_week = mean_cluster ~level:"week" z mean weeks in
  let se_star = Float.max by_day.se by_week.se in
  let n_eff_of s = Float.min fn (s *. s /. (se_star *. se_star)) in
  let n_eff_sample_sd = n_eff_of sd in
  let slow_days =
    Array.to_list a
    |> List.filter (fun (o : obs) -> o.era = Slow)
    |> List.map (fun o -> o.day)
  in
  let lcb95 = Float.min by_day.lcb by_week.lcb
  and n_eff = n_eff_of sd_pop
  and mde_bps = 2.80 *. sd /. sqrt n_eff_sample_sd in
  let* () =
    require_finite
      "mean"
      [ "se_star", se_star
      ; "lcb95", lcb95
      ; "n_eff", n_eff
      ; "n_eff_sample_sd", n_eff_sample_sd
      ; "mde_bps", mde_bps
      ]
  in
  Ok
    { n
    ; mean
    ; sd
    ; sd_pop
    ; by_day
    ; by_week
    ; se_star
    ; lcb95
    ; n_eff
    ; n_eff_sample_sd
    ; mde_bps
    ; dates = distinct days
    ; weeks = distinct weeks
    ; slow_dates = distinct (Array.of_list slow_days)
    }
;;

type difference =
  { theta : float
  ; n_a : int
  ; n_b : int
  ; dropped_a : int
  ; dropped_b : int
  ; diff_day : cluster
  ; diff_week : cluster
  }

let difference_inference ~a ~b =
  let all_obs = a @ b in
  let* () =
    if List.for_all (fun (o : obs) -> finite o.z) all_obs
    then Ok ()
    else Error (Invalid_input "non-finite outcome")
  in
  let* () =
    check_calendar
      (Array.of_list (List.map (fun (o : obs) -> o.day) all_obs))
      (Array.of_list (List.map (fun (o : obs) -> o.week) all_obs))
      (Array.of_list (List.map (fun (o : obs) -> o.era) all_obs))
  in
  let has l d = List.exists (fun (o : obs) -> o.day = d) l in
  let a' = List.filter (fun (o : obs) -> has b o.day) a
  and b' = List.filter (fun (o : obs) -> has a o.day) b in
  let n_a = List.length a'
  and n_b = List.length b' in
  let* () =
    if n_a = 0 || n_b = 0 then Error (Invalid_input "no common days") else Ok ()
  in
  let mean l =
    List.fold_left (fun s (o : obs) -> s +. o.z) 0. l /. float (List.length l)
  in
  let ma = mean a'
  and mb = mean b' in
  let theta = ma -. mb in
  let* () = require_finite "difference" [ "mean_a", ma; "mean_b", mb; "theta", theta ] in
  let contrib =
    List.map (fun (o : obs) -> o, (o.z -. ma) /. float n_a) a'
    @ List.map (fun (o : obs) -> o, -.(o.z -. mb) /. float n_b) b'
  in
  let exact_mean l =
    Q.div
      (List.fold_left (fun s (o : obs) -> Q.add s (Q.of_float o.z)) Q.zero l)
      (Q.of_int (List.length l))
  in
  let qa = exact_mean a'
  and qb = exact_mean b' in
  let exact =
    Array.of_list
      (List.map (fun (o : obs) -> Q.div (Q.sub (Q.of_float o.z) qa) (Q.of_int n_a)) a'
       @ List.map (fun (o : obs) -> Q.div (Q.sub qb (Q.of_float o.z)) (Q.of_int n_b)) b')
  in
  let level name key =
    let c = Array.of_list contrib in
    exact_cluster_var
      ~level:name
      ~estimate:theta
      ~scale:Q.one
      (Array.map (fun (o, _) -> key o) c)
      exact
  in
  let* diff_day = level "day" (fun (o : obs) -> o.day) in
  let* diff_week = level "week" (fun (o : obs) -> o.week) in
  let* () =
    require_finite
      "difference"
      [ "day se", diff_day.se
      ; "day lcb", diff_day.lcb
      ; "week se", diff_week.se
      ; "week lcb", diff_week.lcb
      ]
  in
  Ok
    { theta
    ; n_a
    ; n_b
    ; dropped_a = List.length a - n_a
    ; dropped_b = List.length b - n_b
    ; diff_day
    ; diff_week
    }
;;

(* --- Linear algebra -------------------------------------------------------- *)

(* One-sided Jacobi (Hestenes) SVD of an m x n matrix given as n columns of length m.
   Returns U columns (zero where the singular value is zero), singular values and V
   columns, sorted by descending singular value. *)
let svd cols =
  let n = Array.length cols in
  let m = if n = 0 then 0 else Array.length cols.(0) in
  let a = Array.map Array.copy cols in
  let v = Array.init n (fun j -> Array.init n (fun i -> if i = j then 1. else 0.)) in
  let dot x y =
    let s = ref 0. in
    for i = 0 to Array.length x - 1 do
      s := !s +. (x.(i) *. y.(i))
    done;
    !s
  in
  let rotate x y c s =
    for i = 0 to Array.length x - 1 do
      let xi = x.(i)
      and yi = y.(i) in
      x.(i) <- (c *. xi) -. (s *. yi);
      y.(i) <- (s *. xi) +. (c *. yi)
    done
  in
  let sweep () =
    let changed = ref false in
    for p = 0 to n - 2 do
      for q = p + 1 to n - 1 do
        let alpha = dot a.(p) a.(p)
        and beta = dot a.(q) a.(q)
        and gamma = dot a.(p) a.(q) in
        if gamma <> 0. && Float.abs gamma > epsilon_float *. sqrt (alpha *. beta)
        then (
          changed := true;
          let zeta = (beta -. alpha) /. (2. *. gamma) in
          let t =
            Float.copy_sign 1. zeta /. (Float.abs zeta +. sqrt (1. +. (zeta *. zeta)))
          in
          let c = 1. /. sqrt (1. +. (t *. t)) in
          let s = c *. t in
          rotate a.(p) a.(q) c s;
          rotate v.(p) v.(q) c s)
      done
    done;
    !changed
  in
  let k = ref 0 in
  while sweep () && !k < 100 do
    incr k
  done;
  let sigma = Array.map (fun c -> sqrt (dot c c)) a in
  let order = Array.init n Fun.id in
  Array.sort (fun i j -> compare sigma.(j) sigma.(i)) order;
  let u =
    Array.map
      (fun j ->
         let s = sigma.(j) in
         if s > 0. then Array.map (fun x -> x /. s) a.(j) else Array.make m 0.)
      order
  in
  u, Array.map (fun j -> sigma.(j)) order, Array.map (fun j -> v.(j)) order
;;

(* --- Structural regression ------------------------------------------------- *)

type pair =
  { d : float
  ; dx : float array
  ; pday : int
  ; pweek : int
  ; pera : era
  }

type regression =
  { beta : float
  ; gamma : float array
  ; design : design
  ; resid_sd : float
  ; reg_day : cluster
  ; reg_week : cluster
  ; reg_lcb95 : float
  }

type fit =
  { design_ : design
  ; u : float array array (* retained left singular vectors, length rows *)
  ; coef_scaled : float array -> float array
  ; resid : float array -> float array (* y - X b *)
  }

let sample_sd x =
  let n = float (Array.length x) in
  let m = sum x /. n in
  sqrt (Array.fold_left (fun a v -> a +. ((v -. m) *. (v -. m))) 0. x /. (n -. 1.))
;;

let validate_pairs (ps : pair list) =
  let a = Array.of_list ps in
  let n = Array.length a in
  let* () = if n = 0 then Error (Invalid_input "no pairs") else Ok () in
  let k = Array.length a.(0).dx in
  let* () =
    if Array.for_all (fun p -> Array.length p.dx = k) a
    then Ok ()
    else Error (Invalid_input "control vectors of different lengths")
  in
  let* () =
    if Array.for_all (fun p -> finite p.d && Array.for_all finite p.dx) a
    then Ok ()
    else Error (Invalid_input "non-finite pair value")
  in
  let* () =
    check_calendar
      (Array.map (fun p -> p.pday) a)
      (Array.map (fun p -> p.pweek) a)
      (Array.map (fun p -> p.pera) a)
  in
  Ok (a, k)
;;

(* Column-scaled design with or without the intercept, factored once. *)
let factor ~intercept (a : pair array) k =
  let rows = Array.length a in
  let raw = Array.init k (fun j -> Array.map (fun p -> p.dx.(j)) a) in
  let sc =
    Array.map
      (fun c ->
         let s = if rows > 1 then sample_sd c else 0. in
         if finite s && s > 0. then s else 1.)
      raw
  in
  let scaled = Array.mapi (fun j c -> Array.map (fun x -> x /. sc.(j)) c) raw in
  let cols, scales =
    if intercept
    then Array.append [| Array.make rows 1. |] scaled, Array.append [| 1. |] sc
    else scaled, sc
  in
  let ncol = Array.length cols in
  let u, sigma, v = svd cols in
  let smax = if ncol = 0 then 0. else sigma.(0) in
  let rank_tol = smax *. float (max rows ncol) *. epsilon_float in
  let keep =
    Array.to_list (Array.init ncol Fun.id) |> List.filter (fun j -> sigma.(j) > rank_tol)
  in
  let rank = List.length keep in
  let ukeep = Array.of_list (List.map (fun j -> u.(j)) keep) in
  let dot x y =
    let s = ref 0. in
    Array.iteri (fun i xi -> s := !s +. (xi *. y.(i))) x;
    !s
  in
  (* Pseudo-inverse row r of the scaled design: sum_j V[r][j] / sigma_j * U_j. *)
  let pinv_row r =
    let w = Array.make rows 0. in
    List.iter
      (fun j ->
         let f = v.(j).(r) /. sigma.(j) in
         Array.iteri (fun i x -> w.(i) <- w.(i) +. (f *. x)) u.(j))
      keep;
    w
  in
  let leverage =
    Array.init rows (fun i -> Array.fold_left (fun s c -> s +. (c.(i) *. c.(i))) 0. ukeep)
  in
  let iw = if intercept && ncol > 0 then pinv_row 0 else Array.make rows 0. in
  let design_ =
    { rows
    ; cols = ncol
    ; rank
    ; scales
    ; singular_values = sigma
    ; condition =
        (if ncol = 0
         then 1.
         else if sigma.(ncol - 1) > 0.
         then smax /. sigma.(ncol - 1)
         else Float.infinity)
    ; rank_tol
    ; leverage
    ; max_leverage = Array.fold_left Float.max 0. leverage
    ; intercept_weights = iw
    ; max_abs_weight = Array.fold_left (fun m x -> Float.max m (Float.abs x)) 0. iw
    ; negative_weight_sum =
        Array.fold_left (fun s x -> if x < 0. then s +. x else s) 0. iw
    }
  in
  let coef_scaled y =
    Array.init ncol (fun r ->
      List.fold_left (fun s j -> s +. (v.(j).(r) /. sigma.(j) *. dot u.(j) y)) 0. keep)
  in
  let resid y =
    let r = Array.copy y in
    Array.iter
      (fun c ->
         let p = dot c y in
         Array.iteri (fun i x -> r.(i) <- r.(i) -. (p *. x)) c)
      ukeep;
    r
  in
  { design_; u = ukeep; coef_scaled; resid }
;;

(* CR1 intercept variance from per-cluster sums of a_i u_i. *)
(* Rounding floor for a float sum of [n] terms: 16 n eps times the sum of magnitudes. *)
let rounding_floor n mag = 16. *. float n *. epsilon_float *. mag

(* CR1 intercept variance, or [None] when every cluster sum of a_i u_i is within its
   rounding floor: the clusters cancel and the SE is zero in exact arithmetic (D7). *)
let cr1 ~rows ~cols ~gs ~(w : float array) ~(u : float array) =
  let g = Array.length gs in
  let s, floor =
    Array.fold_left
      (fun (acc, fl) (_, is) ->
         let t = Array.fold_left (fun t i -> t +. (w.(i) *. u.(i))) 0. is in
         let mag = Array.fold_left (fun m i -> m +. Float.abs (w.(i) *. u.(i))) 0. is in
         let b = rounding_floor rows mag in
         acc +. (t *. t), fl +. (b *. b))
      (0., 0.)
      gs
  in
  if g < 2 || rows <= cols
  then Some Float.nan
  else if s <= floor
  then None
  else Some (float g /. float (g - 1) *. (float (rows - 1) /. float (rows - cols)) *. s)
;;

let fit_full (ps : pair list) =
  let* a, k = validate_pairs ps in
  let f = factor ~intercept:true a k in
  let ds = f.design_ in
  let* () = if ds.rank < ds.cols then Error (Rank_deficient ds) else Ok () in
  let* () =
    if ds.rows <= ds.cols
    then Error (Degenerate_se "no residual degrees of freedom")
    else Ok ()
  in
  Ok (a, k, f)
;;

let design_of (rows : float array list) =
  match rows with
  | [] -> Error (Invalid_input "no pairs")
  | x :: _ ->
    let k = Array.length x in
    if not (List.for_all (fun r -> Array.length r = k && Array.for_all finite r) rows)
    then Error (Invalid_input "control vectors of different lengths or non-finite")
    else (
      (* [d] is unused by the factorization: the diagnostics read no outcome. *)
      let a =
        Array.of_list
          (List.map (fun dx -> { d = 0.; dx; pday = 0; pweek = 0; pera = Fast }) rows)
      in
      Ok (factor ~intercept:true a k).design_)
;;

let structural_regression ps =
  let* a, k, f = fit_full ps in
  let ds = f.design_ in
  let y = Array.map (fun p -> p.d) a in
  let b = f.coef_scaled y in
  let u = f.resid y in
  let beta = b.(0) in
  let gamma = Array.init k (fun j -> b.(j + 1) /. ds.scales.(j + 1)) in
  let resid_sd =
    sqrt (Array.fold_left (fun s x -> s +. (x *. x)) 0. u /. float (ds.rows - ds.cols))
  in
  let norm v = sqrt (Array.fold_left (fun s x -> s +. (x *. x)) 0. v) in
  let* () =
    require_finite
      "regression"
      ((("beta", beta)
        :: Array.to_list (Array.mapi (fun j g -> Printf.sprintf "gamma%d" j, g) gamma))
       @ [ "resid_sd", resid_sd; "norm d", norm y; "norm resid", norm u ])
  in
  let* () =
    if norm u <= rounding_floor ds.rows (norm y)
    then Error (Degenerate_se "residuals are rounding noise: d is exactly fitted")
    else Ok ()
  in
  let level name key =
    let gs = groups (Array.map key a) in
    let g = Array.length gs in
    match cr1 ~rows:ds.rows ~cols:ds.cols ~gs ~w:ds.intercept_weights ~u with
    | None when g >= 2 ->
      Error (Degenerate_se (name ^ "-cluster sums cancel to rounding: SE is zero"))
    | None -> cluster_of ~level:name ~estimate:beta ~g ~var:0.
    | Some var ->
      cluster_of ~level:name ~estimate:beta ~g ~var:(if Float.is_nan var then 0. else var)
  in
  let* reg_day = level "day" (fun p -> p.pday) in
  let* reg_week = level "week" (fun p -> p.pweek) in
  let* () =
    require_finite
      "regression"
      [ "day se", reg_day.se
      ; "day lcb", reg_day.lcb
      ; "week se", reg_week.se
      ; "week lcb", reg_week.lcb
      ]
  in
  Ok
    { beta
    ; gamma
    ; design = ds
    ; resid_sd
    ; reg_day
    ; reg_week
    ; reg_lcb95 = Float.min reg_day.lcb reg_week.lcb
    }
;;

(* --- Deterministic draws --------------------------------------------------- *)

let sha s = Digestif.SHA256.(to_raw_string (digest_string s))

let rank_key ?(seed = parent_seed) ~placebo ~rep ~session ms =
  sha
    (String.concat
       "|"
       [ seed; placebo; string_of_int rep; string_of_int session; string_of_int ms ])
;;

let sign ?(seed = parent_seed) ~placebo ~rep cluster =
  let h =
    sha (String.concat "|" [ seed; placebo; string_of_int rep; string_of_int cluster ])
  in
  if Char.code h.[0] land 1 = 0 then 1. else -1.
;;

let plus_one_p ?(tol = 0.) ~actual draws =
  (* Counted by what is not below, so a NaN on either side can only raise p. *)
  let ge = Array.fold_left (fun c x -> if x < actual -. tol then c else c + 1) 0 draws in
  float (1 + ge) /. float (Array.length draws + 1)
;;

type placebo =
  { stat : float
  ; draws : float array
  ; p : float
  }

(* Weight matrix: weights.(b).(g) for replication b + 1 and cluster index g. *)
let weights ~seed ~placebo ~reps ids =
  Array.init reps (fun b -> Array.map (fun id -> sign ~seed ~placebo ~rep:(b + 1) id) ids)
;;

let flip_sum c w =
  let s = ref 0. in
  Array.iteri (fun g x -> s := !s +. (w.(g) *. x)) c;
  !s
;;

(* Bound on the rounding gap between two signed sums of the same terms. *)
let tie_tol c =
  2.
  *. float (Array.length c + 1)
  *. epsilon_float
  *. Array.fold_left (fun a x -> a +. Float.abs x) 0. c
;;

(* Exact enumeration of sum_g (+/-) c_g >= sum_g c_g over all sign vectors. *)
let exact_count c =
  let g = Array.length c in
  if g > 20
  then
    Error
      (Invalid_input (Printf.sprintf "%d clusters: exact enumeration limited to 20" g))
  else if g < 2
  then Error (Too_few_clusters ("enumerated", g))
  else (
    let ones = Array.make g 1. in
    let stat = flip_sum c ones in
    let w = Array.make g 1. in
    let tol = tie_tol c in
    let cnt = ref 0 in
    for mask = 0 to (1 lsl g) - 1 do
      for j = 0 to g - 1 do
        w.(j) <- (if mask land (1 lsl j) = 0 then 1. else -1.)
      done;
      if flip_sum c w >= stat -. tol then incr cnt
    done;
    Ok (float !cnt /. float (1 lsl g)))
;;

let week_sums (a : pair array) =
  let n = float (Array.length a) in
  let gs = groups (Array.map (fun p -> p.pweek) a) in
  ( Array.map fst gs
  , Array.map (fun (_, is) -> Array.fold_left (fun s i -> s +. a.(i).d) 0. is /. n) gs )
;;

let week_sign_flip ?(seed = parent_seed) ?(reps = replications) ps =
  let* a, _ = validate_pairs ps in
  let ids, c = week_sums a in
  let* () =
    if Array.length ids < 2
    then Error (Too_few_clusters ("week", Array.length ids))
    else Ok ()
  in
  let stat = flip_sum c (Array.make (Array.length c) 1.) in
  let draws =
    Array.map (flip_sum c) (weights ~seed ~placebo:"structural-week-sign-flip" ~reps ids)
  in
  Ok { stat; draws; p = plus_one_p ~tol:(tie_tol c) ~actual:stat draws }
;;

let week_sign_flip_exact ps =
  let* a, _ = validate_pairs ps in
  exact_count (snd (week_sums a))
;;

type wild =
  { week_coef : placebo
  ; day_coef : placebo
  ; week_t : placebo
  ; p_wild : float
  }

(* Restricted residuals and, per cluster, c_g = sum_{i in g} a_i e_i. Since a is
   orthogonal to every control column, beta* = sum_g w_g c_g exactly in arithmetic. *)
let restricted ps =
  let* a, k, full = fit_full ps in
  let y = Array.map (fun p -> p.d) a in
  let e = if k = 0 then Array.copy y else (factor ~intercept:false a k).resid y in
  Ok (a, full, e)
;;

let cluster_terms (a : pair array) key (w : float array) e =
  let gs = groups (Array.map key a) in
  ( gs
  , Array.map fst gs
  , Array.map (fun (_, is) -> Array.fold_left (fun s i -> s +. (w.(i) *. e.(i))) 0. is) gs
  )
;;

let wild_bootstrap ?(seed = parent_seed) ?(reps = replications) ps =
  let* a, full, e = restricted ps in
  let ds = full.design_ in
  let iw = ds.intercept_weights in
  let coef level key placebo =
    let gs, ids, c = cluster_terms a key iw e in
    if Array.length ids < 2
    then Error (Too_few_clusters (level, Array.length ids))
    else (
      let ws = weights ~seed ~placebo ~reps ids in
      let stat = flip_sum c (Array.make (Array.length c) 1.) in
      let draws = Array.map (flip_sum c) ws in
      Ok ({ stat; draws; p = plus_one_p ~tol:(tie_tol c) ~actual:stat draws }, gs, ws))
  in
  let* week_coef, wgs, wws = coef "week" (fun p -> p.pweek) "structural-wild-week" in
  let* day_coef, _, _ = coef "day" (fun p -> p.pday) "structural-wild-day" in
  (* Studentized by CR1 week SE of each bootstrap sample; the identity draw reproduces
     the observed fit because M fitted_r = 0. *)
  let rows = ds.rows
  and cols = ds.cols in
  let t_of wg =
    let ystar = Array.make rows 0. in
    Array.iteri
      (fun gi (_, is) -> Array.iter (fun i -> ystar.(i) <- wg.(gi) *. e.(i)) is)
      wgs;
    let b =
      flip_sum
        (Array.map
           (fun (_, is) -> Array.fold_left (fun s i -> s +. (iw.(i) *. ystar.(i))) 0. is)
           wgs)
        (Array.make (Array.length wgs) 1.)
    in
    let u = full.resid ystar in
    let var = Option.value ~default:0. (cr1 ~rows ~cols ~gs:wgs ~w:iw ~u) in
    let se = sqrt var in
    if finite se && se > 0. then b /. se else Float.nan
  in
  let t_stat = t_of (Array.make (Array.length wgs) 1.) in
  let t_draws = Array.map t_of wws in
  let week_t =
    { stat = t_stat; draws = t_draws; p = plus_one_p ~actual:t_stat t_draws }
  in
  Ok { week_coef; day_coef; week_t; p_wild = Float.max week_coef.p day_coef.p }
;;

let wild_exact ~level ps =
  let* a, full, e = restricted ps in
  let key =
    match level with
    | `Week -> fun p -> p.pweek
    | `Day -> fun p -> p.pday
  in
  let _, _, c = cluster_terms a key full.design_.intercept_weights e in
  exact_count c
;;

(* --- Gates ------------------------------------------------------------------ *)

let lcb_gate name lcb =
  if not (finite lcb)
  then Unmeasurable [ Printf.sprintf "%s: non-finite lower bound" name ]
  else if lcb > 0.
  then Met
  else Not_met [ Printf.sprintf "%s: 95%% lower bound %.4g <= 0" name lcb ]
;;

let support_gate ~structural name (m : mean_inference) =
  let need cond msg = if cond then [] else [ Printf.sprintf "%s: %s" name msg ] in
  let r =
    need (m.dates >= min_dates) (Printf.sprintf "%d dates < %d" m.dates min_dates)
    @ need (m.weeks >= min_weeks) (Printf.sprintf "%d weeks < %d" m.weeks min_weeks)
    @ need (m.n_eff >= min_n_eff) (Printf.sprintf "N_eff %.2f < %.0f" m.n_eff min_n_eff)
    @
    if structural
    then
      need
        (m.slow_dates >= min_slow_dates)
        (Printf.sprintf "%d slow dates < %d" m.slow_dates min_slow_dates)
    else []
  in
  if r = [] then Met else Unmeasurable r
;;

let design_gate (d : design) =
  if d.rank < d.cols
  then Unmeasurable [ Printf.sprintf "design rank %d < %d columns" d.rank d.cols ]
  else if not (finite d.condition)
  then Unmeasurable [ "non-finite condition number" ]
  else Met
;;

let p_ok name p =
  if not (finite p && p > 0. && p <= 1.)
  then Error (Printf.sprintf "%s: invalid p %g" name p)
  else Ok (p <= placebo_alpha)
;;

let clock_gate ~p ~draws ~tested ~pool_unavailable =
  if draws <> replications
  then
    Unmeasurable [ Printf.sprintf "clock placebo: %d draws, not %d" draws replications ]
  else if tested <= 0
  then Unmeasurable [ "clock placebo: no tested events" ]
  else if pool_unavailable < 0 || pool_unavailable > tested
  then Unmeasurable [ "clock placebo: inconsistent pool counts" ]
  else if pool_unavailable * 100 > 5 * tested
  then
    Unmeasurable
      [ Printf.sprintf
          "clock placebo: pool missing for %d of %d events (> 5%%)"
          pool_unavailable
          tested
      ]
  else (
    match p_ok "clock" p with
    | Error e -> Unmeasurable [ e ]
    | Ok true -> Met
    | Ok false -> Not_met [ Printf.sprintf "p_clock %.4f > 0.025" p ])
;;

let structural_gate ~(sign_flip : placebo) ~(wild : wild) =
  let one name (pl : placebo) =
    if Array.length pl.draws <> replications
    then
      Unmeasurable
        [ Printf.sprintf "%s: %d draws, not %d" name (Array.length pl.draws) replications
        ]
    else (
      match p_ok name pl.p with
      | Error e -> Unmeasurable [ e ]
      | Ok true -> Met
      | Ok false -> Not_met [ Printf.sprintf "%s p %.4f > 0.025" name pl.p ])
  in
  all
    [ one "week sign flip" sign_flip
    ; one "wild bootstrap (week)" wild.week_coef
    ; one "wild bootstrap (day)" wild.day_coef
    ]
;;

type coverage_cell =
  { arm : string
  ; comparison : string
  ; latency_ms : int
  ; cell_era : era
  ; eligible : int
  ; complete : int
  }

let era_name = function
  | Fast -> "fast"
  | Slow -> "slow"
;;

let coverage_gate cells =
  if cells = []
  then Unmeasurable [ "coverage: no cells" ]
  else (
    let bad =
      List.filter
        (fun c -> c.eligible < 0 || c.complete < 0 || c.complete > c.eligible)
        cells
    in
    if bad <> []
    then Unmeasurable [ "coverage: inconsistent counts" ]
    else (
      let tally label key =
        let tbl = Hashtbl.create 16 in
        List.iter
          (fun c ->
             let k = key c in
             let e, m = Option.value ~default:(0, 0) (Hashtbl.find_opt tbl k) in
             Hashtbl.replace tbl k (e + c.eligible, m + c.complete))
          cells;
        Hashtbl.fold (fun k v acc -> (k, v) :: acc) tbl []
        |> List.sort compare
        |> List.map (fun (k, (e, m)) ->
          let name = label ^ " " ^ k in
          if e = 0
          then Unmeasurable [ name ^ ": empty denominator" ]
          else if m * 100 >= 95 * e
          then Met
          else Not_met [ Printf.sprintf "%s: coverage %d/%d < 95%%" name m e ])
      in
      all
        (tally "arm" (fun c -> c.arm)
         @ tally "comparison" (fun c -> c.comparison)
         @ tally "latency" (fun c -> string_of_int c.latency_ms)
         @ tally "era" (fun c -> era_name c.cell_era)
         @ tally "cell" (fun c ->
           Printf.sprintf
             "%s/%s/%dms/%s"
             c.arm
             c.comparison
             c.latency_ms
             (era_name c.cell_era)))))
;;

let best_week_removed (os : obs list) =
  let a = Array.of_list os in
  let gs = groups (Array.map (fun (o : obs) -> o.week) a) in
  if Array.length gs < 2
  then None
  else (
    let total = Array.fold_left (fun s (o : obs) -> s +. o.z) 0. a in
    let n = Array.length a in
    Array.fold_left
      (fun best (w, is) ->
         let s = Array.fold_left (fun s i -> s +. a.(i).z) 0. is in
         let m = (total -. s) /. float (n - Array.length is) in
         match best with
         | Some (_, bm) when bm <= m -> best
         | _ -> Some (w, m))
      None
      gs)
;;

let concentration_gate name (os : obs list) =
  let slow = List.filter (fun (o : obs) -> o.era = Slow) os in
  let slow_r =
    match slow with
    | [] -> Unmeasurable [ name ^ ": no slow-era observations" ]
    | _ ->
      let m =
        List.fold_left (fun s (o : obs) -> s +. o.z) 0. slow /. float (List.length slow)
      in
      if not (finite m)
      then Unmeasurable [ name ^ ": non-finite slow-era mean" ]
      else if m > 0.
      then Met
      else Not_met [ Printf.sprintf "%s: slow-era mean %.4g <= 0" name m ]
  in
  let week_r =
    match best_week_removed os with
    | None -> Unmeasurable [ name ^ ": fewer than two weeks" ]
    | Some (w, m) ->
      if not (finite m)
      then Unmeasurable [ name ^ ": non-finite mean" ]
      else if m > 0.
      then Met
      else Not_met [ Printf.sprintf "%s: mean %.4g <= 0 without week %d" name m w ]
  in
  all [ slow_r; week_r ]
;;

let valid_p p = Float.is_finite p && p >= 0. && p <= 1.

let holm_checked ps =
  let a = Array.of_list (List.mapi (fun i (name, p) -> i, name, p) ps) in
  let m = Array.length a in
  (* Refused p-values sort after every valid one (polymorphic [compare] would put NaN
     first and the running max would carry it to every hypothesis). *)
  let key p = if valid_p p then 0, p else 1, 0. in
  let sorted = Array.copy a in
  Array.stable_sort (fun (_, _, p) (_, _, q) -> compare (key p) (key q)) sorted;
  let adj = Array.make m None in
  let run = ref 0. in
  Array.iteri
    (fun j (i, _, p) ->
       if valid_p p
       then (
         run := Float.max !run (Float.min 1. (float (m - j) *. p));
         adj.(i) <- Some !run))
    sorted;
  Array.to_list (Array.map (fun (i, name, p) -> name, p, adj.(i)) a)
;;

let holm_invalid ps =
  List.filter_map (fun (name, p) -> if valid_p p then None else Some name) ps
;;

let holm ps =
  List.map (fun (name, p, a) -> name, p, Option.value ~default:1. a) (holm_checked ps)
;;

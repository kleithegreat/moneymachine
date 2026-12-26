(* Synthetic checks for Ibit_infer. Oracles here are deliberately different algorithms:
   closed-form t distributions, hand-computed cluster sums, normal equations by Gaussian
   elimination and brute-force refits over every sign vector. *)

open Ibit_infer

let failures = ref 0

let check name cond =
  if not cond
  then (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let close ?(tol = 1e-12) name a b =
  let ok = Float.abs (a -. b) <= tol *. Float.max 1. (Float.abs b) in
  if not ok then Printf.printf "  %s: got %.17g want %.17g\n" name a b;
  check name ok
;;

let ok name = function
  | Ok x -> x
  | Error f -> failwith (name ^ ": " ^ failure_to_string f)
;;

let is_met = function
  | Met -> true
  | _ -> false
;;

let is_not_met = function
  | Not_met _ -> true
  | _ -> false
;;

let is_unm = function
  | Unmeasurable _ -> true
  | _ -> false
;;

let reasons = function
  | Met -> []
  | Not_met r | Unmeasurable r -> r
;;

let has_sub s sub =
  let n = String.length s
  and m = String.length sub in
  let rec go i = i + m <= n && (String.sub s i m = sub || go (i + 1)) in
  go 0
;;

(* 2026-04-06 is a Monday. *)
let monday = 20549
let () = assert (week_of_day monday = week_of_day (monday + 6))
let ob ?(era = Slow) z day = { z; day; week = week_of_day day; era }
let pr ?(era = Slow) d dx day = { d; dx; pday = day; pweek = week_of_day day; pera = era }

(* --- Student t ---------------------------------------------------------- *)

let () =
  List.iter
    (fun t ->
       close "t_cdf df=1 is Cauchy" (t_cdf ~df:1 t) (0.5 +. (atan t /. Float.pi));
       close
         "t_cdf df=2 closed form"
         (t_cdf ~df:2 t)
         (0.5 +. (t /. (2. *. sqrt (2. +. (t *. t))))))
    [ -30.; -3.; -0.5; 0.; 0.25; 1.; 4.; 100. ];
  close "t_{0.975,1}" (t_quantile ~df:1 0.975) (tan (0.475 *. Float.pi));
  close
    "t_{0.975,2}"
    (t_quantile ~df:2 0.975)
    (0.95 *. sqrt (2. /. (4. *. 0.975 *. 0.025)));
  List.iter
    (fun (df, v) ->
       close ~tol:5e-5 (Printf.sprintf "t table df=%d" df) (t_quantile ~df 0.975) v)
    [ 5, 2.5706; 10, 2.2281; 19, 2.0930; 28, 2.0484; 49, 2.0096; 100, 1.9840 ];
  List.iter
    (fun df ->
       List.iter
         (fun p ->
            close ~tol:1e-11 "t round trip" (t_cdf ~df (t_quantile ~df p)) p;
            close ~tol:1e-11 "t symmetry" (t_quantile ~df p) (-.t_quantile ~df (1. -. p)))
         [ 0.001; 0.025; 0.3; 0.975; 0.999 ])
    [ 1; 2; 3; 7; 20; 136; 1000 ]
;;

(* --- Calendar ------------------------------------------------------------- *)

let () =
  check "Thursday 1970-01-01 in week -1" (week_of_day 0 = -1);
  check "Sunday 1970-01-04 in week -1" (week_of_day 3 = -1);
  check "Monday 1970-01-05 starts week 0" (week_of_day 4 = 0);
  check "Monday 1969-12-29 in week -1" (week_of_day (-3) = -1);
  check "Sunday 1969-12-28 in week -2" (week_of_day (-4) = -2);
  (* Copy of Ibit_admit.week_of_date at PR 24 eedf5a2 (not a dependency of this
     branch); ids must agree everywhere. *)
  let admit_week d =
    let x = d - 4 in
    if x >= 0 then x / 7 else -((-x + 6) / 7)
  in
  for d = -1000 to 30000 do
    if week_of_day d <> admit_week d
    then check (Printf.sprintf "day %d matches Ibit_admit" d) false
  done;
  (* Independent oracle: from Monday 1970-01-05 (week 0), each later Monday up to d
     adds one; each Monday from 1970-01-05 back to just after d takes one away. *)
  let rec count_up acc k d = if k > d then acc else count_up (acc + 1) (k + 7) d in
  let rec count_down acc k d = if k <= d then acc else count_down (acc + 1) (k - 7) d in
  let mondays_since d = if d >= 4 then count_up 0 11 d else -count_down 0 4 d in
  List.iter
    (fun d ->
       check
         (Printf.sprintf "day %d matches Monday count" d)
         (week_of_day d = mondays_since d))
    (List.init 60 (fun i -> i - 30));
  List.iter
    (fun (label, d) ->
       check (label ^ " matches Ibit_admit") (week_of_day d = admit_week d);
       check (label ^ " matches Monday count") (week_of_day d = mondays_since d))
    [ "Sat 2026-03-07", 20519
    ; "Sun 2026-03-08 (US DST start)", 20520
    ; "Mon 2026-03-09", 20521
    ; "Sat 2026-10-31", 20757
    ; "Sun 2026-11-01 (US DST end)", 20758
    ; "Mon 2026-11-02", 20759
    ; "Sun 2025-12-28", 20450
    ; "Mon 2025-12-29", 20451
    ; "Sun 2026-12-27", 20814
    ; "Mon 2026-12-28", 20815
    ; "Thu 2026-12-31", 20818
    ; "Fri 2027-01-01", 20819
    ; "Sun 2027-01-03", 20821
    ; "Mon 2027-01-04", 20822
    ];
  check "Sunday and the next Monday differ" (week_of_day 20821 + 1 = week_of_day 20822);
  check "Monday and its Sunday share" (week_of_day 20815 = week_of_day 20821);
  check "year boundary inside one week" (week_of_day 20818 = week_of_day 20819)
;;

(* --- Clustered mean: hand computation -------------------------------------- *)

let () =
  let os = [ ob 1. monday; ob 2. monday; ob 3. (monday + 1); ob 6. (monday + 7) ] in
  let m = ok "hand mean" (mean_inference os) in
  close "mean" m.mean 3.;
  (* Day clusters {1,2},{3},{6}: U = -3, 0, 3; SE^2 = 3/2 * 18 / 16. *)
  close "SE day" m.by_day.se (sqrt (1.5 *. 18. /. 16.));
  check "G day" (m.by_day.g = 3);
  (* Week clusters {1,2,3},{6}: U = -3, 3; SE^2 = 2 * 18 / 16. *)
  close "SE week" m.by_week.se 1.5;
  close "SE*" m.se_star 1.5;
  close "sd" m.sd (sqrt (14. /. 3.));
  close "sd_pop" m.sd_pop (sqrt 3.5);
  close "N_eff uses divisor N" m.n_eff (3.5 /. 2.25);
  close "N_eff sample sd" m.n_eff_sample_sd (14. /. 3. /. 2.25);
  close "LCB day" m.by_day.lcb (3. -. (t_quantile ~df:2 0.975 *. sqrt 1.6875));
  close "LCB week" m.by_week.lcb (3. -. (tan (0.475 *. Float.pi) *. 1.5));
  close "LCB is the less favorable" m.lcb95 m.by_week.lcb;
  close "MDE" m.mde_bps (2.80 *. 1.5);
  check "dates/weeks" (m.dates = 3 && m.weeks = 2 && m.slow_dates = 3)
;;

(* N_eff is capped at N when clustering lowers the variance. *)
let () =
  let os =
    List.init 20 (fun i ->
      let d = monday + (7 * (i / 2)) + (i mod 2) in
      ob (if i mod 2 = 0 then 1. +. (0.1 *. float i) else -1.) d)
  in
  let m = ok "negative correlation" (mean_inference os) in
  check "week SE below day SE" (m.by_week.se < m.by_day.se);
  check "N_eff capped at N" (m.n_eff <= 20. && m.n_eff_sample_sd <= 20.);
  close ~tol:1e-9 "singleton days give N_eff = N" m.n_eff_sample_sd 20.
;;

let () =
  let fails name os pred =
    match mean_inference os with
    | Error f -> check name (pred f)
    | Ok _ -> check name false
  in
  fails
    "nan rejected"
    [ ob 1. monday; ob Float.nan (monday + 7) ]
    (function
      | Invalid_input _ -> true
      | _ -> false);
  fails
    "wrong week rejected"
    [ ob 1. monday; { z = 2.; day = monday + 7; week = 0; era = Slow } ]
    (function
      | Invalid_input _ -> true
      | _ -> false);
  fails
    "two eras on one day rejected"
    [ ob 1. monday; ob ~era:Fast 2. monday; ob 3. (monday + 7) ]
    (function
      | Invalid_input _ -> true
      | _ -> false);
  fails
    "one day"
    [ ob 1. monday; ob 2. monday ]
    (function
      | Too_few_clusters ("day", 1) -> true
      | _ -> false);
  fails
    "one week"
    [ ob 1. monday; ob 2. (monday + 1) ]
    (function
      | Too_few_clusters ("week", 1) -> true
      | _ -> false);
  fails
    "constant outcomes"
    [ ob 2. monday; ob 2. (monday + 7) ]
    (function
      | Degenerate_se _ -> true
      | _ -> false)
;;

(* Numerics audit D7: every day and week holds {0.1, 0.3}, so each cluster's deviations
   cancel exactly and the clustered SE is zero. Float sums leave a ~6e-17 residue that
   used to read as a positive SE and a finite N_eff. *)
let d7 =
  List.concat_map
    (fun w ->
       List.concat_map
         (fun dd ->
            let day = monday + (7 * w) + dd in
            let era = if w mod 2 = 0 then Fast else Slow in
            [ ob ~era 0.1 day; ob ~era 0.3 day ])
         [ 0; 1 ])
    (List.init 30 Fun.id)
;;

let () =
  (match mean_inference d7 with
   | Error (Degenerate_se _) -> ()
   | Error f -> check ("D7 mean: " ^ failure_to_string f) false
   | Ok m -> check (Printf.sprintf "D7 mean accepted with SE %g" m.se_star) false);
  (match
     structural_regression
       (List.map
          (fun o -> { d = o.z; dx = [||]; pday = o.day; pweek = o.week; pera = o.era })
          d7)
   with
   | Error (Degenerate_se _) -> ()
   | Error f -> check ("D7 regression: " ^ failure_to_string f) false
   | Ok r ->
     check (Printf.sprintf "D7 regression accepted with SE %g" r.reg_week.se) false);
  (* Cluster means equal across sides: buy-minus-sell SE is zero too. *)
  (match
     difference_inference ~a:d7 ~b:(List.map (fun o -> { o with z = o.z +. 1. }) d7)
   with
   | Error (Degenerate_se _) -> ()
   | Error f -> check ("D7 difference: " ^ failure_to_string f) false
   | Ok r ->
     check (Printf.sprintf "D7 difference accepted with SE %g" r.diff_day.se) false);
  (* A tiny but genuine SE is still measured. *)
  let nudged =
    List.mapi (fun i o -> if i = 0 then { o with z = o.z +. 1e-9 } else o) d7
  in
  check "tiny genuine SE kept" (Result.is_ok (mean_inference nudged))
;;

(* d exactly linear in one control: residuals are rounding noise. *)
let () =
  let ps =
    List.init 40 (fun i ->
      let x = float (i mod 7) -. 3.25 in
      pr (0.5 +. (0.1 *. x)) [| x |] (monday + (7 * (i / 5)) + (i mod 5)))
  in
  match structural_regression ps with
  | Error (Degenerate_se _) -> ()
  | Error f -> check ("exact fit: " ^ failure_to_string f) false
  | Ok r -> check (Printf.sprintf "exact fit accepted with SE %g" r.reg_week.se) false
;;

(* PR 43 adversarial: finite outcomes near 1e155 square past max_float. The exact
   cluster sums stay finite, so the float sd and MDE used to come back infinite in an
   Ok result. Every outcome must be an error or a result with every field finite. *)
let () =
  let big c =
    List.init 100 (fun i ->
      let day = monday + (7 * (i / 4)) + (i mod 4) in
      ob (if i mod 2 = 0 then c else 1. +. (0.01 *. float i)) day)
  in
  let all_finite (m : mean_inference) =
    List.for_all
      Float.is_finite
      [ m.mean
      ; m.sd
      ; m.sd_pop
      ; m.by_day.se
      ; m.by_day.lcb
      ; m.by_week.se
      ; m.by_week.lcb
      ; m.se_star
      ; m.lcb95
      ; m.n_eff
      ; m.n_eff_sample_sd
      ; m.mde_bps
      ]
  in
  let refused name r =
    match r with
    | Error (Invalid_input _) -> ()
    | Error f -> check (name ^ ": " ^ failure_to_string f) false
    | Ok _ -> check (name ^ ": overflow accepted") false
  in
  List.iter
    (fun c ->
       refused (Printf.sprintf "mean of %g" c) (mean_inference (big c));
       (* No sd here: theta and the exact cluster SEs fit in a float at 1e155, so the
          contract is an error or a result with every field finite. *)
       (match
          difference_inference
            ~a:(big c)
            ~b:(List.mapi (fun i o -> { o with z = float (i * i mod 7) }) (big 0.))
        with
        | Error _ -> ()
        | Ok r ->
          check
            (Printf.sprintf "difference of %g has finite fields" c)
            (List.for_all
               Float.is_finite
               [ r.theta; r.diff_day.se; r.diff_day.lcb; r.diff_week.se; r.diff_week.lcb ]));
       refused
         (Printf.sprintf "regression of %g" c)
         (structural_regression
            (List.mapi
               (fun i o ->
                  { d = o.z
                  ; dx = [| float (i mod 3) |]
                  ; pday = o.day
                  ; pweek = o.week
                  ; pera = o.era
                  })
               (big c))))
    [ -1e155; 1e155; 1.7e308 ];
  (* Large but representable outcomes are still measured, with every field finite. *)
  match mean_inference (big 1e150) with
  | Ok m -> check "1e150 outcomes give finite fields" (all_finite m)
  | Error f -> check ("1e150 outcomes: " ^ failure_to_string f) false
;;

(* --- Wrong-sign difference -------------------------------------------------- *)

let () =
  let d1 = monday
  and d2 = monday + 7
  and d3 = monday + 14 in
  let a = [ ob 1. d1; ob 3. d1; ob 5. d2 ]
  and b = [ ob 0. d1; ob 2. d2; ob 10. d3 ] in
  let r = ok "difference" (difference_inference ~a ~b) in
  close "theta" r.theta 2.;
  check "dropped b-only day" (r.dropped_a = 0 && r.dropped_b = 1 && r.n_b = 2);
  (* U_1 = -2/3 + 0 + 1/2, U_2 = 2/3 - 1/2: SE^2 = 2 (1/36 + 1/36). *)
  close "difference SE" r.diff_day.se (1. /. 3.);
  close "difference week SE" r.diff_week.se (1. /. 3.)
;;

(* --- Synthetic regressions --------------------------------------------------- *)

let rng = Random.State.make [| 20261216 |]

let gauss () =
  let u = Random.State.float rng 1. +. 1e-300
  and v = Random.State.float rng 1. in
  sqrt (-2. *. log u) *. cos (2. *. Float.pi *. v)
;;

(* [n] pairs over [days] trading days (Mon-Fri), controls with the given scales. *)
let synth ?(beta = 0.) ?(noise = 1.) ~n ~days scales =
  List.init n (fun i ->
    let k = i mod days in
    let day = monday + (7 * (k / 5)) + (k mod 5) in
    let dx = Array.map (fun s -> s *. gauss ()) scales in
    let signal =
      Array.fold_left
        (fun acc (x, s) -> acc +. (0.3 *. x /. s))
        0.
        (Array.map2 (fun x s -> x, s) dx scales)
    in
    pr
      ~era:(if k < days / 3 then Fast else Slow)
      (beta +. signal +. (noise *. gauss ()))
      dx
      day)
;;

(* Oracle: normal equations by Gaussian elimination with partial pivoting. *)
let solve a b =
  let n = Array.length b in
  let a = Array.map Array.copy a
  and b = Array.copy b in
  for c = 0 to n - 1 do
    let p = ref c in
    for r = c + 1 to n - 1 do
      if Float.abs a.(r).(c) > Float.abs a.(!p).(c) then p := r
    done;
    let t = a.(c) in
    a.(c) <- a.(!p);
    a.(!p) <- t;
    let t = b.(c) in
    b.(c) <- b.(!p);
    b.(!p) <- t;
    for r = c + 1 to n - 1 do
      let f = a.(r).(c) /. a.(c).(c) in
      for k = c to n - 1 do
        a.(r).(k) <- a.(r).(k) -. (f *. a.(c).(k))
      done;
      b.(r) <- b.(r) -. (f *. b.(c))
    done
  done;
  let x = Array.make n 0. in
  for r = n - 1 downto 0 do
    let s = ref b.(r) in
    for k = r + 1 to n - 1 do
      s := !s -. (a.(r).(k) *. x.(k))
    done;
    x.(r) <- !s /. a.(r).(r)
  done;
  x
;;

let rows_of ~intercept ps =
  Array.of_list
    (List.map
       (fun p -> if intercept then Array.append [| 1. |] p.dx else Array.copy p.dx)
       ps)
;;

let ols x y =
  let k = Array.length x.(0) in
  let xtx =
    Array.init k (fun i ->
      Array.init k (fun j -> Array.fold_left (fun s r -> s +. (r.(i) *. r.(j))) 0. x))
  in
  let xty =
    Array.init k (fun i ->
      Array.fold_left ( +. ) 0. (Array.mapi (fun r row -> row.(i) *. y.(r)) x))
  in
  solve xtx xty, xtx
;;

let predict x b = Array.map (fun r -> Array.fold_left ( +. ) 0. (Array.map2 ( *. ) r b)) x

let () =
  let ps = synth ~beta:0.7 ~n:90 ~days:45 [| 0.1; 1.; 10. |] in
  let r = ok "regression" (structural_regression ps) in
  let x = rows_of ~intercept:true ps
  and y = Array.of_list (List.map (fun p -> p.d) ps) in
  let b, xtx = ols x y in
  close ~tol:1e-9 "beta vs normal equations" r.beta b.(0);
  Array.iteri (fun j g -> close ~tol:1e-9 "gamma vs normal equations" g b.(j + 1)) r.gamma;
  (* CR1 sandwich [0][0] built explicitly. *)
  let k = Array.length b in
  let n = Array.length y in
  let u = Array.map2 ( -. ) y (predict x b) in
  let inv =
    Array.init k (fun j -> solve xtx (Array.init k (fun i -> if i = j then 1. else 0.)))
  in
  let cr1 key =
    let tbl = Hashtbl.create 64 in
    List.iteri
      (fun i p ->
         let s = Option.value ~default:(Array.make k 0.) (Hashtbl.find_opt tbl (key p)) in
         Hashtbl.replace tbl (key p) (Array.mapi (fun c v -> v +. (x.(i).(c) *. u.(i))) s))
      ps;
    let g = Hashtbl.length tbl in
    let row0 = Array.init k (fun c -> inv.(c).(0)) in
    let meat =
      Hashtbl.fold
        (fun _ s acc ->
           let t = Array.fold_left ( +. ) 0. (Array.map2 ( *. ) row0 s) in
           acc +. (t *. t))
        tbl
        0.
    in
    sqrt (float g /. float (g - 1) *. float (n - 1) /. float (n - k) *. meat)
  in
  close ~tol:1e-8 "CR1 day SE vs explicit sandwich" r.reg_day.se (cr1 (fun p -> p.pday));
  close
    ~tol:1e-8
    "CR1 week SE vs explicit sandwich"
    r.reg_week.se
    (cr1 (fun p -> p.pweek));
  close "LCB is the less favorable" r.reg_lcb95 (Float.min r.reg_day.lcb r.reg_week.lcb);
  let d = r.design in
  check "full rank" (d.rank = 4 && d.cols = 4 && d.rows = 90 && is_met (design_gate d));
  close ~tol:1e-10 "leverage sums to rank" (Array.fold_left ( +. ) 0. d.leverage) 4.;
  close
    ~tol:1e-10
    "intercept weights sum to 1"
    (Array.fold_left ( +. ) 0. d.intercept_weights)
    1.;
  for j = 0 to 2 do
    let s =
      List.fold_left
        ( +. )
        0.
        (List.mapi (fun i p -> d.intercept_weights.(i) *. p.dx.(j)) ps)
    in
    close
      ~tol:1e-10
      "intercept weights orthogonal to controls"
      (s /. if j = 2 then 10. else 1.)
      0.
  done;
  (* Scaling a raw control leaves the estimate, its errors and conditioning unchanged. *)
  let big =
    List.map (fun p -> { p with dx = [| p.dx.(0) *. 1e6; p.dx.(1); p.dx.(2) |] }) ps
  in
  let r2 = ok "rescaled" (structural_regression big) in
  close ~tol:1e-9 "beta scale invariant" r2.beta r.beta;
  close ~tol:1e-9 "SE scale invariant" r2.reg_week.se r.reg_week.se;
  close ~tol:1e-9 "gamma rescales" (r2.gamma.(0) *. 1e6) r.gamma.(0);
  close ~tol:1e-9 "condition scale invariant" r2.design.condition r.design.condition
;;

(* Without controls the CR1 regression is the frozen paired mean. *)
let () =
  let ps = synth ~beta:1. ~n:40 ~days:20 [||] in
  let r = ok "no controls" (structural_regression ps) in
  let m =
    ok
      "no-control mean"
      (mean_inference
         (List.map (fun p -> { z = p.d; day = p.pday; week = p.pweek; era = p.pera }) ps))
  in
  close ~tol:1e-12 "beta = mean" r.beta m.mean;
  close ~tol:1e-10 "day SE = paired-mean SE" r.reg_day.se m.by_day.se;
  close ~tol:1e-10 "week SE = paired-mean SE" r.reg_week.se m.by_week.se;
  check "no negative weights" (r.design.negative_weight_sum = 0.)
;;

let () =
  let base = synth ~n:30 ~days:15 [| 1.; 1. |] in
  let dup = List.map (fun p -> { p with dx = [| p.dx.(0); 2. *. p.dx.(0) |] }) base in
  (match structural_regression dup with
   | Error (Rank_deficient d) ->
     check "collinear controls rank" (d.rank = 2 && d.cols = 3);
     check "rank-deficient design gate" (is_unm (design_gate d))
   | _ -> check "collinear controls rejected" false);
  let const = List.map (fun p -> { p with dx = [| p.dx.(0); 5. |] }) base in
  (match structural_regression const with
   | Error (Rank_deficient d) -> check "constant control rank" (d.rank = 2)
   | _ -> check "constant control collinear with intercept" false);
  match structural_regression (List.filteri (fun i _ -> i < 3) base) with
  | Error (Degenerate_se _) -> ()
  | _ -> check "no residual degrees of freedom" false
;;

(* --- Draws ------------------------------------------------------------------- *)

let () =
  let plus = ref 0 in
  for rep = 1 to 10_000 do
    if sign ~placebo:"balance" ~rep 7 > 0. then incr plus
  done;
  check "Rademacher balance within 4 SE" (abs (!plus - 5000) < 200);
  check
    "draws deterministic"
    (sign ~placebo:"x" ~rep:3 11 = sign ~placebo:"x" ~rep:3 11
     && rank_key ~placebo:"clock" ~rep:1 ~session:monday 5
        = rank_key ~placebo:"clock" ~rep:1 ~session:monday 5);
  check
    "rank key depends on time"
    (rank_key ~placebo:"clock" ~rep:1 ~session:monday 5
     <> rank_key ~placebo:"clock" ~rep:1 ~session:monday 6);
  check
    "rank key depends on seed"
    (rank_key ~seed:"other" ~placebo:"clock" ~rep:1 ~session:monday 5
     <> rank_key ~placebo:"clock" ~rep:1 ~session:monday 5);
  close "plus-one p" (plus_one_p ~actual:0. [| -1.; 0.; 1. |]) 0.75;
  close
    "plus-one p: NaN draws count against"
    (plus_one_p ~actual:0. [| nan; nan; -1. |])
    0.75;
  close "plus-one p: NaN statistic" (plus_one_p ~actual:nan [| -1.; 0.; 1. |]) 1.
;;

(* --- Structural placebos: exact enumeration ---------------------------------- *)

let weekly ds = List.mapi (fun i d -> pr d [||] (monday + (7 * i))) ds

let () =
  close
    "flip exact [3,1,1]"
    (ok "e1" (week_sign_flip_exact (weekly [ 3.; 1.; 1. ])))
    0.125;
  close
    "flip exact [2,1,-1]"
    (ok "e2" (week_sign_flip_exact (weekly [ 2.; 1.; -1. ])))
    0.375;
  (* Two pairs in one week act as one block. *)
  let ps =
    [ pr 1. [||] monday
    ; pr 2. [||] (monday + 1)
    ; pr 1. [||] (monday + 7)
    ; pr 1. [||] (monday + 14)
    ]
  in
  close "flip exact blocks by week" (ok "e3" (week_sign_flip_exact ps)) 0.125;
  match week_sign_flip_exact (weekly (List.init 21 float)) with
  | Error (Invalid_input _) -> ()
  | _ -> check "exact enumeration capped at 20 weeks" false
;;

let () =
  let ps = synth ~beta:0.2 ~n:30 ~days:50 [||] in
  let exact = ok "exact" (week_sign_flip_exact ps) in
  let mc = ok "mc" (week_sign_flip ps) in
  check "9,999 draws" (Array.length mc.draws = replications);
  if Float.abs (mc.p -. exact) >= 0.02
  then Printf.printf "  flip mc %.4f exact %.4f\n" mc.p exact;
  check "sign-flip Monte Carlo near exact" (Float.abs (mc.p -. exact) < 0.02);
  check
    "wild without controls = week sign flips"
    (ok "wild exact" (wild_exact ~level:`Week ps) = exact)
;;

(* Brute force: refit both models by normal equations for every week sign vector. *)
let () =
  let ps = synth ~beta:0.15 ~noise:0.8 ~n:28 ~days:35 [| 1.; 3. |] in
  let weeks = List.sort_uniq compare (List.map (fun p -> p.pweek) ps) in
  let g = List.length weeks in
  check "brute-force fixture size" (g >= 4 && g <= 10);
  let y = Array.of_list (List.map (fun p -> p.d) ps) in
  let xr = rows_of ~intercept:false ps
  and xf = rows_of ~intercept:true ps in
  let br, _ = ols xr y in
  let fitted = predict xr br in
  let e = Array.map2 ( -. ) y fitted in
  let bhat = (fst (ols xf y)).(0) in
  let idx =
    Array.of_list
      (List.map
         (fun p ->
            let rec f i = function
              | [] -> assert false
              | w :: t -> if w = p.pweek then i else f (i + 1) t
            in
            f 0 weeks)
         ps)
  in
  let cnt = ref 0 in
  for mask = 0 to (1 lsl g) - 1 do
    let ystar =
      Array.mapi
        (fun i f -> f +. ((if mask land (1 lsl idx.(i)) = 0 then 1. else -1.) *. e.(i)))
        fitted
    in
    if (fst (ols xf ystar)).(0) >= bhat -. 1e-9 then incr cnt
  done;
  close
    ~tol:1e-15
    "wild exact vs brute-force refits"
    (ok "wild exact" (wild_exact ~level:`Week ps))
    (float !cnt /. float (1 lsl g))
;;

let () =
  let ps = synth ~beta:3. ~noise:1. ~n:160 ~days:100 [| 1.; 2. |] in
  let w = ok "wild" (wild_bootstrap ps) in
  let w' = ok "wild again" (wild_bootstrap ps) in
  check
    "wild deterministic"
    (w.week_coef.draws = w'.week_coef.draws && w.p_wild = w'.p_wild);
  check "wild draws" (Array.length w.day_coef.draws = replications);
  check "p_wild is the larger" (w.p_wild = Float.max w.week_coef.p w.day_coef.p);
  let r = ok "planted regression" (structural_regression ps) in
  close ~tol:1e-9 "observed stat is beta_hat" w.week_coef.stat r.beta;
  check
    "studentized identity equals observed t"
    (Float.abs (w.week_t.stat -. (r.beta /. r.reg_week.se)) < 1e-6);
  let flip = ok "flip" (week_sign_flip ps) in
  check
    "planted effect passes structural gate"
    (is_met (structural_gate ~sign_flip:flip ~wild:w));
  let other = ok "other seed" (wild_bootstrap ~seed:"other" ps) in
  check "seed changes draws" (other.week_coef.draws <> w.week_coef.draws);
  let neg = List.map (fun p -> { p with d = p.d -. 6. }) ps in
  let wn = ok "negative" (wild_bootstrap ~reps:999 neg) in
  check "negative planted effect gives large p" (wn.p_wild > 0.9);
  check "short run is unmeasurable" (is_unm (structural_gate ~sign_flip:flip ~wild:wn))
;;

(* --- Gates ----------------------------------------------------------------------- *)

let () =
  check "lcb > 0" (is_met (lcb_gate "S" 0.1));
  check "lcb = 0 fails" (is_not_met (lcb_gate "S" 0.));
  check "lcb nan" (is_unm (lcb_gate "S" Float.nan));
  check
    "clock at threshold"
    (is_met (clock_gate ~p:0.025 ~draws:9999 ~tested:100 ~pool_unavailable:5));
  check
    "clock pool > 5%"
    (is_unm (clock_gate ~p:0.001 ~draws:9999 ~tested:100 ~pool_unavailable:6));
  check
    "clock above threshold"
    (is_not_met (clock_gate ~p:0.0251 ~draws:9999 ~tested:100 ~pool_unavailable:0));
  check
    "clock wrong draws"
    (is_unm (clock_gate ~p:0.001 ~draws:999 ~tested:100 ~pool_unavailable:0));
  check
    "all: unmeasurable dominates"
    (match all [ Met; Not_met [ "a" ]; Unmeasurable [ "b" ] ] with
     | Unmeasurable [ "b"; "a" ] -> true
     | _ -> false)
;;

let () =
  (* 76 events on 38 dates, the H-1 counterexample, fails the endpoint floor. *)
  let os =
    List.init 76 (fun i ->
      let k = i mod 38 in
      ob (gauss ()) (monday + (7 * (k / 5)) + (k mod 5)))
  in
  let m = ok "76/38" (mean_inference os) in
  let s = support_gate ~structural:false "net S" m in
  check "76 on 38 dates unmeasurable" (is_unm s);
  check "names the 38 dates" (List.exists (fun r -> has_sub r "38 dates") (reasons s));
  let big era =
    List.init 120 (fun i ->
      let k = i mod 120 in
      ob ~era (gauss ()) (monday + (7 * (k / 5)) + (k mod 5)))
  in
  let m = ok "120" (mean_inference (big Slow)) in
  check "adequate support" (is_met (support_gate ~structural:true "S-R" m));
  let mf = ok "120 fast" (mean_inference (big Fast)) in
  check "structural needs slow dates" (is_unm (support_gate ~structural:true "S-R" mf));
  check "non-structural ignores era" (is_met (support_gate ~structural:false "net S" mf))
;;

let () =
  let cell
        ?(arm = "S")
        ?(comparison = "B0")
        ?(latency_ms = 2000)
        ?(cell_era = Slow)
        eligible
        complete
    =
    { arm; comparison; latency_ms; cell_era; eligible; complete }
  in
  check "95% passes" (is_met (coverage_gate [ cell 100 95; cell ~cell_era:Fast 20 19 ]));
  check "94% fails" (is_not_met (coverage_gate [ cell 100 94 ]));
  check
    "empty denominator"
    (is_unm (coverage_gate [ cell 0 0; cell ~cell_era:Fast 10 10 ]));
  check "complete > eligible" (is_unm (coverage_gate [ cell 10 11 ]));
  let mixed =
    coverage_gate
      [ cell ~arm:"A" ~comparison:"x" ~latency_ms:2000 ~cell_era:Slow 10 9
      ; cell ~arm:"B" ~comparison:"y" ~latency_ms:5000 ~cell_era:Slow 1000 1000
      ; cell ~arm:"A" ~comparison:"y" ~latency_ms:5000 ~cell_era:Fast 1000 1000
      ; cell ~arm:"B" ~comparison:"x" ~latency_ms:5000 ~cell_era:Fast 1000 1000
      ; cell ~arm:"B" ~comparison:"y" ~latency_ms:2000 ~cell_era:Fast 1000 1000
      ]
  in
  check
    "full cell enforced though marginals pass"
    (match mixed with
     | Not_met [ r ] -> has_sub r "cell A/x/2000ms/slow"
     | _ -> false)
;;

let () =
  let os =
    [ ob 10. monday; ob (-1.) (monday + 7); ob (-1.) (monday + 8); ob (-1.) (monday + 9) ]
  in
  (match best_week_removed os with
   | Some (w, m) -> check "best week" (w = week_of_day monday && m = -1.)
   | None -> check "best week found" false);
  check "best-week removal fails" (is_not_met (concentration_gate "S" os));
  check
    "no slow era"
    (is_unm (concentration_gate "S" (List.map (fun o -> { o with era = Fast }) os)));
  let good = [ ob 2. monday; ob 1. (monday + 7); ob 3. (monday + 14) ] in
  check "concentration passes" (is_met (concentration_gate "S" good))
;;

let () =
  let h = holm [ "a", 0.01; "b", 0.04; "c", 0.03; "d", 0.005 ] in
  List.iter2
    (fun (n, _, adj) (n', want) ->
       check "holm order" (n = n');
       close "holm adjusted" adj want)
    h
    [ "a", 0.03; "b", 0.06; "c", 0.06; "d", 0.02 ];
  check
    "holm caps at 1"
    (match holm [ "x", 0.6; "y", 0.7 ] with
     | [ (_, _, a); (_, _, b) ] -> a = 1. && b = 1.
     | _ -> false);
  (* PR 43 adversarial repro: one NaN made every adjusted p NaN. A refused p is
     unmeasurable, counts in m = 3 and ranks last, so a gets 3 * 0.01 and c gets
     max(0.03, 2 * 0.03), exactly as with b's p set to 1. *)
  let bad = [ "a", 0.01; "b", nan; "c", 0.03 ] in
  (match holm_checked bad with
   | [ ("a", _, Some a); ("b", _, None); ("c", _, Some c) ] ->
     close "holm with NaN: a" a 0.03;
     close "holm with NaN: c" c 0.06
   | _ -> check "holm with NaN flags only b" false);
  List.iter2
    (fun (_, _, x) (_, _, y) -> close "refused p adjusts like p = 1" x y)
    (List.filter (fun (n, _, _) -> n <> "b") (holm bad))
    (List.filter (fun (n, _, _) -> n <> "b") (holm [ "a", 0.01; "b", 1.; "c", 0.03 ]));
  check
    "holm never rejects a refused p"
    (List.for_all (fun (n, _, a) -> n <> "b" || a = 1.) (holm bad));
  let odd =
    [ "n", -0.5; "i", infinity; "j", neg_infinity; "o", 1.5; "v", 0.04; "z", 0. ]
  in
  check "holm_invalid lists every refused p" (holm_invalid odd = [ "n"; "i"; "j"; "o" ]);
  check "boundary p-values 0 and 1 are valid" (holm_invalid [ "z", 0.; "u", 1. ] = []);
  check
    "every valid adjusted p is finite and in [0, 1]"
    (List.for_all
       (fun (_, _, a) ->
          match a with
          | None -> true
          | Some a -> Float.is_finite a && a >= 0. && a <= 1.)
       (holm_checked odd));
  check
    "all refused gives all None"
    (List.for_all (fun (_, _, a) -> a = None) (holm_checked [ "x", nan; "y", nan ]))
;;

let () =
  check "unresolved conventions listed" (List.length unresolved >= 10);
  if !failures > 0
  then (
    Printf.printf "ibit_infer_test: %d failure(s)\n" !failures;
    exit 1)
  else print_endline "ibit_infer_test: ok"
;;

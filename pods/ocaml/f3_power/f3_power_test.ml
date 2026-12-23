(* Tests of the sample-size arithmetic against direct computation. *)

open F3_power

let checks = ref 0

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  incr checks
;;

let near ?(tol = 1e-9) name a b =
  if Float.abs (a -. b) > tol *. Float.max 1. (Float.abs b)
  then failwith (Printf.sprintf "FAIL %s: %.12g <> %.12g" name a b);
  incr checks
;;

(* A finite population with the stated mixture hits the wall exactly at the
   MDE: the mean over the standard deviation equals z / sqrt N_eff. *)
let test_mde_is_the_wall () =
  List.iter
    (fun (n_eff, q) ->
       match conditional_mde ~n_eff ~q ~sigma:40. with
       | None -> expect "infeasible exactly below q_min" (q <= F3_reset.q_min n_eff)
       | Some mu ->
         expect "feasible exactly above q_min" (q > F3_reset.q_min n_eff);
         let n = 1000 in
         let k = int_of_float (Float.round (q *. float_of_int n)) in
         let xs =
           Array.init n (fun i ->
             if i < k then if i mod 2 = 0 then mu +. 40. else mu -. 40. else 0.)
         in
         let mean, sd = F3_reset.mean_sd xs in
         near ~tol:1e-6 "standardized mean = wall" (mean /. sd) (F3_reset.wall n_eff);
         near
           ~tol:1e-6
           "n_eff_needed inverts it"
           (n_eff_needed ~q ~mean:mu ~sigma:40.)
           n_eff)
    [ 35., 0.2
    ; 35., 0.3
    ; 70., 0.14
    ; 70., 0.2
    ; 138., 0.07
    ; 138., 0.08
    ; 138., 0.5
    ; 138., 1.
    ];
  near
    "q = 1 is the registered MDE"
    (Option.get (conditional_mde ~n_eff:138. ~q:1. ~sigma:40.))
    (40. *. F3_reset.wall 138.)
;;

let test_collection () =
  let c unchecked =
    { checked_share = 0.8; units_per_session = 1.; design_effect = 1.; unchecked }
  in
  let q = 0.2
  and mean = 40.
  and sigma = 40. in
  let ex = sessions_needed (c Excluded) ~q ~mean ~sigma
  and zero = sessions_needed (c Zero_difference) ~q ~mean ~sigma in
  near "excluded" ex (n_eff_needed ~q ~mean ~sigma /. 0.8);
  near
    "keeping refused sessions costs z^2 (1 - c) / c more"
    (zero -. ex)
    (3.41 *. 3.41 *. 0.2 /. 0.8);
  let full = { (c Excluded) with checked_share = 1. } in
  near "ceiling, one per session" (q_min_after full ~sessions:138.) (F3_reset.q_min 138.);
  near
    "ceiling, design effect two"
    (q_min_after { full with design_effect = 2. } ~sessions:138.)
    (F3_reset.q_min 69.);
  expect
    "refused sessions kept as zeros raise the needed frequency"
    (q_min_after (c Zero_difference) ~sessions:138.
     > q_min_after (c Excluded) ~sessions:138.);
  (* 180 calendar days hold about 124 sessions, fewer than the 138 effective
     observations of the optimistic scenario. *)
  expect
    "180 days < 138 sessions"
    (sessions_in_days 180. < 125. && sessions_in_days 180. > 124.)
;;

let brute n k q =
  let rec c n k =
    if k = 0 then 1. else c (n - 1) (k - 1) *. float_of_int n /. float_of_int k
  in
  let rec go i acc =
    if i > n
    then acc
    else
      go
        (i + 1)
        (acc +. (c n i *. (q ** float_of_int i) *. ((1. -. q) ** float_of_int (n - i))))
  in
  go k 0.
;;

let test_binomial () =
  List.iter
    (fun (n, k, q) -> near ~tol:1e-10 "tail" (binomial_tail ~n ~k ~q) (brute n k q))
    [ 10, 3, 0.2; 30, 3, 0.0777; 30, 9, 0.28; 60, 1, 0.01; 5, 5, 0.9 ];
  near "tail at 0" (binomial_tail ~n:10 ~k:0 ~q:0.3) 1.;
  expect
    "3 of 30 reaches 7.77%"
    (count_reaching ~n:30 ~threshold:(F3_reset.q_min 138.) = 3);
  expect
    "9 of 30 reaches the 30-session ceiling"
    (count_reaching ~n:30 ~threshold:(F3_reset.q_min 30.) = 9);
  List.iter
    (fun (n, k) ->
       let u = upper_bound ~n ~k ~level:0.05
       and l = lower_bound ~n ~k ~level:0.05 in
       if k < n then near ~tol:1e-6 "upper" (1. -. binomial_tail ~n ~k:(k + 1) ~q:u) 0.05;
       if k > 0 then near ~tol:1e-6 "lower" (binomial_tail ~n ~k ~q:l) 0.05;
       expect
         "ordered"
         (l <= float_of_int k /. float_of_int n && float_of_int k /. float_of_int n <= u))
    [ 30, 0; 30, 3; 10, 10; 200, 17 ];
  let n = agreeing_run_to_reject ~threshold:0.0777 ~level:0.05 in
  expect "38 straight agreements" (n = 38);
  expect
    "and that is the first"
    (upper_bound ~n ~k:0 ~level:0.05 < 0.0777
     && upper_bound ~n:(n - 1) ~k:0 ~level:0.05 > 0.0777)
;;

let test_ranges () =
  let raises f =
    match f () with
    | _ -> false
    | exception Invalid_argument _ -> true
  in
  expect "q above 1" (raises (fun () -> conditional_mde ~n_eff:1. ~q:1.1 ~sigma:1.));
  expect "q nan" (raises (fun () -> conditional_mde ~n_eff:1. ~q:nan ~sigma:1.));
  expect "zero q has no size" (raises (fun () -> n_eff_needed ~q:0. ~mean:1. ~sigma:1.));
  expect "k above n" (raises (fun () -> upper_bound ~n:3 ~k:4 ~level:0.05))
;;

let () =
  test_mde_is_the_wall ();
  test_collection ();
  test_binomial ();
  test_ranges ();
  Printf.printf "f3_power: %d checks passed\n" !checks
;;

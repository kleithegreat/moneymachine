(* Generated hostile cases for the H-1 inference and support gates (Ibit_infer,
   Ibit_support): permutations, duplicates, location and scale changes, collinear and
   nonfinite inputs, and gate arguments outside their domain. Synthetic numbers only; no
   output here says anything about returns. *)

open Adv
module I = Ibit_infer
module S = Ibit_support

let d0 = Hl_flow_shock.days_of_civil 2026 4 6

let rel tol a b =
  Float.abs (a -. b) <= tol *. Float.max 1. (Float.max (Float.abs a) (Float.abs b))
;;

(* Weekday sessions from 2026-04-06, era by the H-1 split (2026-06-16). *)
let session st =
  let k = Random.State.int st 140 in
  let day = d0 + (k / 5 * 7) + (k mod 5) in
  ( day
  , I.week_of_day day
  , if day < Hl_flow_shock.days_of_civil 2026 6 16 then I.Fast else I.Slow )
;;

let sample st n =
  List.init n (fun _ ->
    let day, week, era = session st in
    { I.z = Random.State.float st 40. -. 15.; day; week; era })
;;

let pairs st n k =
  List.init n (fun _ ->
    let pday, pweek, pera = session st in
    { I.d = Random.State.float st 40. -. 15.
    ; dx = Array.init k (fun _ -> Random.State.float st 6. -. 3.)
    ; pday
    ; pweek
    ; pera
    })
;;

let finite_mean (m : I.mean_inference) =
  List.for_all
    Float.is_finite
    [ m.mean; m.sd; m.by_day.se; m.by_week.se; m.se_star; m.lcb95; m.n_eff; m.mde_bps ]
;;

let same_mean tol (a : I.mean_inference) (b : I.mean_inference) =
  a.n = b.n
  && a.dates = b.dates
  && a.weeks = b.weeks
  && rel tol a.mean b.mean
  && rel tol a.se_star b.se_star
  && rel tol a.lcb95 b.lcb95
  && rel tol a.n_eff b.n_eff
;;

let get = function
  | Ok x -> x
  | Error f -> failwith (I.failure_to_string f)
;;

let test_mean () =
  let st = rng "infer-mean" in
  let cases = List.init 300 (fun _ -> sample st (30 + Random.State.int st 120)) in
  check
    "300 samples: permuting observations changes no estimate (1e-9)"
    (List.for_all
       (fun s ->
          same_mean
            1e-9
            (get (I.mean_inference s))
            (get (I.mean_inference (shuffle st s))))
       cases);
  check
    "300 samples: a common shift moves mean and bound, not the standard error"
    (List.for_all
       (fun s ->
          let c = 1000. *. (Random.State.float st 2. -. 1.) in
          let a = get (I.mean_inference s)
          and b =
            get
              (I.mean_inference (List.map (fun (o : I.obs) -> { o with z = o.z +. c }) s))
          in
          rel 1e-6 b.mean (a.mean +. c)
          && rel 1e-6 b.se_star a.se_star
          && rel 1e-6 b.lcb95 (a.lcb95 +. c))
       cases);
  check
    "300 samples: scaling by k scales mean, error and bound by k"
    (List.for_all
       (fun s ->
          let k = 0.001 +. Random.State.float st 1000. in
          let a = get (I.mean_inference s)
          and b =
            get
              (I.mean_inference (List.map (fun (o : I.obs) -> { o with z = o.z *. k }) s))
          in
          rel 1e-9 b.mean (a.mean *. k)
          && rel 1e-9 b.se_star (a.se_star *. k)
          && rel 1e-9 b.n_eff a.n_eff)
       cases);
  let s = List.hd cases in
  List.iter
    (fun z ->
       let bad = List.mapi (fun i (o : I.obs) -> if i = 3 then { o with z } else o) s in
       check
         (Printf.sprintf "outcome %g: Invalid_input" z)
         (match I.mean_inference bad with
          | Error (I.Invalid_input _) -> true
          | _ -> false))
    [ nan; infinity; neg_infinity ];
  List.iter
    (fun z ->
       let big =
         List.mapi (fun i (o : I.obs) -> if i mod 2 = 0 then { o with z } else o) s
       in
       let name =
         Printf.sprintf "outcomes of magnitude %g: an error or every field finite" z
       in
       let ok =
         match I.mean_inference big with
         | Ok m -> finite_mean m
         | Error _ -> true
       in
       (* Since the exact cluster SE (PR31 6202324), squares past max_float no longer
          refuse the input: the float sd and MDE come back infinite in an Ok. *)
       if z = -1e155 then known ~pr:"PR31 ibit-infer" name ok else check name ok)
    [ 1e150; -1e155; 1e300; Float.max_float ];
  let o = List.hd s in
  check
    "a day filed under a different week is refused"
    (match I.mean_inference ({ o with week = o.week + 1 } :: s) with
     | Error (I.Invalid_input _) -> true
     | _ -> false);
  check
    "a day filed under two eras is refused"
    (match
       I.mean_inference ({ o with era = (if o.era = I.Fast then I.Slow else I.Fast) } :: s)
     with
     | Error (I.Invalid_input _) -> true
     | _ -> false);
  check
    "one cluster is not inference"
    (let one =
       List.map (fun (x : I.obs) -> { x with day = o.day; week = o.week; era = o.era }) s
     in
     Result.is_error (I.mean_inference one))
;;

let test_difference () =
  let st = rng "infer-difference" in
  check
    "200 sample pairs: swapping a and b negates theta and keeps both errors"
    (List.for_all
       (fun _ ->
          let a = sample st 80
          and b = sample st 80 in
          match I.difference_inference ~a ~b, I.difference_inference ~a:b ~b:a with
          | Ok x, Ok y ->
            rel 1e-9 x.theta (-.y.theta)
            && rel 1e-9 x.diff_day.se y.diff_day.se
            && rel 1e-9 x.diff_week.se y.diff_week.se
            && x.dropped_a = y.dropped_b
          | Error _, Error _ -> true
          | _ -> false)
       (List.init 200 Fun.id))
;;

let test_regression () =
  let st = rng "infer-regression" in
  let cases =
    List.init 200 (fun _ ->
      pairs st (60 + Random.State.int st 100) (1 + Random.State.int st 3))
  in
  let beta ps = (get (I.structural_regression ps)).beta in
  check
    "200 designs: permuting pairs changes no coefficient or bound (1e-8)"
    (List.for_all
       (fun ps ->
          let a = get (I.structural_regression ps)
          and b = get (I.structural_regression (shuffle st ps)) in
          rel 1e-8 a.beta b.beta
          && rel 1e-8 a.reg_lcb95 b.reg_lcb95
          && a.design.rank = b.design.rank)
       cases);
  check
    "200 designs: rescaling a control column leaves the intercept unchanged"
    (List.for_all
       (fun ps ->
          let k = 1e-3 +. Random.State.float st 1e3 in
          let ps' =
            List.map
              (fun (p : I.pair) ->
                 { p with dx = Array.mapi (fun i x -> if i = 0 then x *. k else x) p.dx })
              ps
          in
          rel 1e-8 (beta ps) (beta ps'))
       cases);
  check
    "200 designs: a duplicated control column is Rank_deficient"
    (List.for_all
       (fun ps ->
          let ps' =
            List.map
              (fun (p : I.pair) -> { p with dx = Array.append p.dx [| p.dx.(0) |] })
              ps
          in
          match I.structural_regression ps' with
          | Error (I.Rank_deficient _) -> true
          | _ -> false)
       cases);
  check
    "200 designs: a control equal to a multiple of another plus noise of 1e-14 is \
     Rank_deficient"
    (List.for_all
       (fun ps ->
          let ps' =
            List.map
              (fun (p : I.pair) ->
                 { p with
                   dx =
                     Array.append
                       p.dx
                       [| (3. *. p.dx.(0)) +. (1e-14 *. Random.State.float st 1.) |]
                 })
              ps
          in
          match I.structural_regression ps' with
          | Error (I.Rank_deficient _) -> true
          | Ok _ | Error _ -> false)
       cases);
  let ps = List.hd cases in
  List.iter
    (fun x ->
       let bad =
         List.mapi
           (fun i (p : I.pair) ->
              if i = 2 then { p with dx = Array.map (fun _ -> x) p.dx } else p)
           ps
       in
       check
         (Printf.sprintf "control %g: Invalid_input" x)
         (match I.structural_regression bad with
          | Error (I.Invalid_input _) -> true
          | _ -> false))
    [ nan; infinity ];
  List.iter
    (fun x ->
       let big =
         List.mapi (fun i (p : I.pair) -> if i mod 2 = 0 then { p with d = x } else p) ps
       in
       check
         (Printf.sprintf "differences of magnitude %g: an error or a finite bound" x)
         (match I.structural_regression big with
          | Ok r -> Float.is_finite r.beta && Float.is_finite r.reg_lcb95
          | Error _ -> true))
    [ 1e150; 1e300 ];
  check
    "ragged control vectors are refused"
    (match I.structural_regression ({ (List.hd ps) with dx = [||] } :: ps) with
     | Error (I.Invalid_input _) -> true
     | Ok _ -> Array.length (List.hd ps).dx = 0
     | Error _ -> false)
;;

let met = function
  | I.Met -> true
  | _ -> false
;;

let test_gates () =
  List.iter
    (fun x ->
       check (Printf.sprintf "lcb_gate %g is not Met" x) (not (met (I.lcb_gate "x" x))))
    [ nan; 0.; -0.; -1e-300 ];
  List.iter
    (fun p ->
       check
         (Printf.sprintf "clock_gate p=%g is not Met" p)
         (not
            (met (I.clock_gate ~p ~draws:I.replications ~tested:100 ~pool_unavailable:0))))
    [ nan; -0.01; 1.5; 0.0251 ];
  check
    "clock_gate exactly 0.025 with full pool is Met"
    (met (I.clock_gate ~p:0.025 ~draws:I.replications ~tested:100 ~pool_unavailable:5));
  check
    "clock_gate 6% pool missing is not Met"
    (not
       (met (I.clock_gate ~p:0.01 ~draws:I.replications ~tested:100 ~pool_unavailable:6)));
  check
    "clock_gate with one draw fewer is not Met"
    (not
       (met
          (I.clock_gate
             ~p:0.01
             ~draws:(I.replications - 1)
             ~tested:100
             ~pool_unavailable:0)));
  let cell e c =
    { I.arm = "S"
    ; comparison = "net"
    ; latency_ms = 2_000
    ; cell_era = I.Slow
    ; eligible = e
    ; complete = c
    }
  in
  check
    "coverage 95/100 is Met, 94/100 is not"
    (met (I.coverage_gate [ cell 100 95 ]) && not (met (I.coverage_gate [ cell 100 94 ])));
  check
    "coverage with a zero-eligible cell is not Met"
    (not (met (I.coverage_gate [ cell 100 100; { (cell 0 0) with cell_era = I.Fast } ])));
  (* A p-value outside [0, 1] is machinery failure; it must not reach the other
     hypotheses or come out promotable. *)
  check
    "holm: a NaN p leaves the valid adjusted p-values finite"
    (List.for_all
       (fun (_, p, a) -> Float.is_nan p || Float.is_finite a)
       (I.holm [ "a", 0.01; "b", nan; "c", 0.03 ]));
  check
    "holm: a negative p is never adjusted below 0"
    (List.for_all (fun (_, _, a) -> a >= 0.) (I.holm [ "a", -0.5; "c", 0.03 ]))
;;

(* ---- Ibit_support ---- *)

let events st n =
  List.init n (fun eid ->
    let date, _, _ = session st in
    { S.eid
    ; date
    ; b0 = Random.State.int st 10 < 8
    ; b1 = Random.State.int st 10 < 8
    ; r = Random.State.bool st
    })
;;

let m = { S.accepted_triggers = 100; timely_fresh = 60; admitted = 40; admitted_j = 12 }

let test_support () =
  let st = rng "support" in
  let cases = List.init 300 (fun _ -> events st (40 + Random.State.int st 200)) in
  check
    "300 event sets: permutation changes nothing"
    (List.for_all (fun es -> S.assess m es = S.assess m (shuffle st es)) cases);
  check
    "300 event sets: a repeated event id holds the whole assessment"
    (List.for_all
       (fun es ->
          match (S.assess m (es @ [ List.hd es ])).verdict with
          | S.Hold hs ->
            List.exists
              (function
                | S.Invalid_event _ -> true
                | _ -> false)
              hs
          | S.Support_adequate -> false)
       cases);
  List.iter
    (fun (name, m) ->
       check
         (name ^ ": Invalid_measurement")
         (match (S.assess m (List.hd cases)).verdict with
          | S.Hold hs -> List.mem S.Invalid_measurement hs
          | S.Support_adequate -> false))
    [ "negative triggers", { m with accepted_triggers = -1 }
    ; "timely above triggers", { m with timely_fresh = 101 }
    ; "J above admitted", { m with admitted_j = 41 }
    ; "negative J", { m with admitted_j = -1 }
    ];
  check
    "exactly 50% timely and 25% J pass their gates"
    (let m =
       { S.accepted_triggers = 10; timely_fresh = 5; admitted = 8; admitted_j = 2 }
     in
     match (S.assess m (List.hd cases)).verdict with
     | S.Hold hs ->
       not
         (List.exists
            (function
              | S.Slow_timely_share _ | S.Slow_j_share _ -> true
              | _ -> false)
            hs)
     | S.Support_adequate -> true);
  check
    "J at u+10 s with a 6 s old check is fresh but not J"
    (not
       (S.strict_j
          { S.u = 0
          ; d = 10_000
          ; e_b0 = -60_000
          ; e_b1 = 4_000
          ; intermediate_known = [ 5_000 ]
          }));
  check
    "J needs an intermediate strictly inside (u, d)"
    (let t =
       { S.u = 0
       ; d = 12_000
       ; e_b0 = -60_000
       ; e_b1 = 11_000
       ; intermediate_known = [ 0; 12_000 ]
       }
     in
     (not (S.strict_j t)) && S.strict_j { t with intermediate_known = [ 1 ] })
;;

let () =
  test_mean ();
  test_difference ();
  test_regression ();
  test_gates ();
  test_support ();
  finish "adv_infer"
;;

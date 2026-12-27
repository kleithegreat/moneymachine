(* Thirteenf_power against direct computation, known values and planted truths. Synthetic only. *)

open Support
module P = Thirteenf_power
module W = Thirteenf_power_worlds
module H = Thirteenf_harness

let close ?(tol = 1e-9) a b = Float.abs (a -. b) <= tol *. Float.max 1. (Float.abs b)
let rng = Random.State.make [| 2026 |]
let pick n = Random.State.int rng n

let some = function
  | Some v -> v
  | None -> nan
;;

let kernel (s : P.source) i j =
  Array.fold_left
    (fun a (k, w) ->
       Array.fold_left
         (fun a (k', w') -> if k = k' then a +. (w *. w') else a)
         a
         s.rows.(j))
    0.
    s.rows.(i)
;;

let pairs n f =
  let t = ref 0. in
  for i = 0 to n - 1 do
    for j = 0 to n - 1 do
      if i <> j then t := !t +. f i j
    done
  done;
  !t
;;

let structure () =
  let n = 40 in
  let keys = Array.init n (fun _ -> string_of_int (pick 6)) in
  let many =
    Array.init n (fun _ ->
      List.sort_uniq compare (List.init (pick 5) (fun _ -> string_of_int (pick 9))))
  in
  let side = Array.init n (fun _ -> if pick 2 = 0 then 1. else -1.) in
  let day = P.partition "day" keys
  and family = P.membership "family" many in
  List.iter
    (fun (s : P.source) ->
       expect
         (s.name ^ ": k is the mean kernel of the other events")
         (close (P.mean_others s) (pairs n (kernel s) /. float_of_int n)
          && Array.for_all (fun i -> close (kernel s i i) 1.) (Array.init n Fun.id)))
    [ day; family; P.signed day side; P.signed family side ];
  let k = P.mean_others day in
  expect
    "k of a partition is the mean number of others in the group"
    (close
       k
       (pairs n (fun i j -> if keys.(i) = keys.(j) then 1. else 0.) /. float_of_int n));
  let c = P.concentration (P.partition "d" [| "a"; "a"; "a"; "b" |]) in
  expect
    "three and one make 1.6 equal groups"
    (c.clusters = 2 && close c.largest_share 0.75 && close c.effective_clusters 1.6);
  raises "a repeated key" (fun () -> P.membership "f" [| [ "a"; "a" ] |]);
  raises "bunching of a source with several keys" (fun () -> P.concentration family);
  (* Run 3's own line for this idea: 1,150 events, others (0, 47, 7, 75, 3), 541 effective. *)
  let extra = (0.01 *. 47.) +. (0.04 *. 7.) +. (0.003 *. 75.) +. (0.05 *. 3.) in
  expect "Run 3's arithmetic" (Float.round (1150. /. (1. +. extra)) = 541.);
  let even = P.partition "d" (Array.init 1150 (fun i -> string_of_int (i mod 23))) in
  expect
    "the same formula from a layout"
    (close (P.planned [ 0.01, even ] 1150) (1150. /. 1.49));
  let more = P.partition "d" (Array.init 115000 (fun i -> string_of_int (i mod 23))) in
  expect
    "more events on the same days approach the ceiling and never pass it"
    (close (P.ceiling [ 0.01, even ] 1150) 2300.
     && P.planned [ 0.01, more ] 115000 < 2300.
     && P.planned [ 0.01, more ] 115000 > 2200.)
;;

let measured () =
  let n = 60 in
  let keys = Array.init n (fun _ -> string_of_int (pick 7)) in
  let day = P.partition "day" keys in
  for trial = 1 to 5 do
    let x = Array.init n (fun _ -> Random.State.float rng 2. -. 1.) in
    let harness =
      some (H.effective_sample ~clusters:(Array.map (fun k -> [ k ]) keys) x)
    in
    let mine = float_of_int n /. Float.max 1. (some (P.inflation day x)) in
    if trial = 1 || not (close harness mine)
    then
      expect "the harness's day clusters are this inflation, capped" (close harness mine)
  done;
  let x = Array.init n (fun _ -> Random.State.float rng 2. -. 1.) in
  let groups = List.sort_uniq compare (Array.to_list keys) in
  let g = float_of_int (List.length groups) in
  let mean l = List.fold_left ( +. ) 0. l /. float_of_int (List.length l) in
  let without k = mean (List.filteri (fun i _ -> keys.(i) <> k) (Array.to_list x)) in
  let ms = List.map without groups in
  let m = mean ms in
  let v = (g -. 1.) /. g *. List.fold_left (fun a w -> a +. ((w -. m) ** 2.)) 0. ms in
  let mx = mean (Array.to_list x) in
  let s2 = mean (List.map (fun a -> (a -. mx) ** 2.) (Array.to_list x)) in
  expect
    "the jackknife is the leave-one-out variance"
    (close (some (P.jackknife_inflation day x)) (v /. (s2 /. float_of_int n)));
  expect
    "constant outcomes measure nothing"
    (P.inflation day (Array.make n 1.) = None
     && P.jackknife_inflation day (Array.make n 1.) = None
     && P.jackknife_inflation (P.partition "one" (Array.make n "a")) x = None);
  (* The fit against least squares over all pairs, checked by its normal equations. *)
  let family =
    P.membership
      "family"
      (Array.init n (fun _ -> [ string_of_int (pick 5); "x" ^ string_of_int (pick 5) ]))
  in
  let f = P.prepare [ day; family ] in
  let r = Array.map some (Array.of_list (P.fitted_correlations f x)) in
  let e = Array.map (fun a -> (a -. mx) /. sqrt s2) x in
  let resid0 i j =
    (e.(i) *. e.(j)) -. (r.(0) *. kernel day i j) -. (r.(1) *. kernel family i j)
  in
  let c = pairs n resid0 /. float_of_int (n * (n - 1)) in
  let resid i j = resid0 i j -. c in
  expect
    "fitted correlations leave residuals orthogonal to every kernel"
    (List.for_all
       (fun s -> Float.abs (pairs n (fun i j -> resid i j *. kernel s i j)) < 1e-6)
       [ day; family ]);
  let shifted = Array.map (( +. ) 5.) x in
  expect
    "adding a constant changes no count"
    (close ~tol:1e-7 (some (P.fitted f x)) (some (P.fitted f shifted))
     && close ~tol:1e-7 (some (P.inflation day x)) (some (P.inflation day shifted)));
  let twice = P.prepare [ day; day ] in
  expect
    "a source that repeats another is left out, not divided by zero"
    (match P.fitted_correlations twice x with
     | [ Some _; None ] -> true
     | _ -> false);
  expect
    "a floor never raises the count"
    (some (P.fitted_or_planned [ 0.05, day ] f x)
     <= Float.min (some (P.fitted f x)) (P.planned [ 0.05, day ] n) +. 1e-9)
;;

let distributions () =
  (* Table values. *)
  List.iter
    (fun (df, t, p) ->
       expect
         (Printf.sprintf "t, %g degrees of freedom" df)
         (Float.abs (P.student_cdf ~df t -. p) < 2e-5
          && Float.abs (P.student_cdf ~df (-.t) -. (1. -. p)) < 2e-5))
    [ 1., 12.7062, 0.975
    ; 2., 4.30265, 0.975
    ; 10., 2.22814, 0.975
    ; 30., 2.04227, 0.975
    ; 5., 0., 0.5
    ];
  List.iter
    (fun (df, p, x) ->
       expect
         (Printf.sprintf "chi-squared, %g degrees of freedom" df)
         (Float.abs (P.chi2_quantile ~df p -. x) < 1e-3))
    [ 1., 0.05, 0.003932; 5., 0.05, 1.145476; 10., 0.05, 3.940299; 20., 0.95, 31.41043 ];
  expect
    "normal quantiles"
    (Float.abs (P.normal_quantile 0.975 -. 1.959964) < 1e-5
     && Float.abs (P.normal_quantile 0.5) < 1e-6);
  expect
    "a lower bound falls with fewer degrees of freedom"
    (P.lower_bound ~df:3. ~n:1000 ~inflation:2.
     < P.lower_bound ~df:15. ~n:1000 ~inflation:2.
     && P.lower_bound ~df:15. ~n:1000 ~inflation:2. < 500.)
;;

let flips () =
  let day = P.partition "day" (Array.init 8 string_of_int) in
  let x = [| 1.; 2.; 3.; 4.; 5.; 6.; 7.; 8. |] in
  let p = P.sign_flip_p (Random.State.make [| 1 |]) ~flips:20_000 day x in
  expect
    "all sums positive: one sign pattern in 256"
    (Float.abs (p -. (1. /. 256.)) < 0.002);
  let p = P.sign_flip_p (Random.State.make [| 1 |]) ~flips:400 day (Array.make 8 0.) in
  expect "nothing found is never significant" (p = 1.)
;;

(* The planted truth against the spread of simulated means, and what the counts make of it. *)
let worlds () =
  let l =
    W.layout (Random.State.make [| 26 |]) W.Synthetic_market ~events:600 ~buys:0.5
  in
  expect
    "a layout and a run repeat exactly"
    (l = W.layout (Random.State.make [| 26 |]) W.Synthetic_market ~events:600 ~buys:0.5
     &&
     let s = List.nth W.scenarios 1 in
     W.run ~seed:1 ~reps:20 l s = W.run ~seed:1 ~reps:20 l s);
  let find label = List.find (fun (s : W.scenario) -> s.label = label) W.scenarios in
  let independent = W.run ~seed:3 ~reps:400 l (find "independent") in
  let rate n (r : W.row) = List.assoc n r.false_positives in
  expect
    "independent events: the plain test keeps its level"
    (Float.abs (rate "z_independent" independent -. 0.025) < 0.025);
  let day = W.run ~seed:3 ~reps:400 l (find "day_0.05") in
  expect
    "a planted day shock breaks the plain test and not the day-clustered ones"
    (rate "z_independent" day > 0.08
     && rate "t_day" day < 0.06
     && rate "flip_day" day < 0.06);
  let window = W.run ~seed:3 ~reps:400 l (find "window_0.003") in
  let middle n (r : W.row) = (List.assoc n r.counts : W.spread).middle in
  expect
    "a shock common to the window is invisible to every measured count"
    (window.true_n_eff < 250.
     && middle "harness_day" window > 500.
     && middle "fitted" window > 500.);
  let signed = find "run3_weights_on_price" in
  expect
    "price shocks nearly cancel over balanced sides"
    (W.truth l signed > 0.9 *. 600. && W.truth l (find "run3_weights") < 0.6 *. 600.)
;;

let paired () =
  let go buys =
    W.paired
      ~seed:5
      ~reps:1500
      W.Synthetic_market
      ~events:800
      ~buys
      ~day_rho:0.05
      ~disagree:0.2
  in
  let one_sided = go 1. in
  let l =
    W.layout (Random.State.make [| 5; 7 |]) W.Synthetic_market ~events:800 ~buys:1.
  in
  let day = List.assoc "day" l.sources in
  let implied = 800. /. (1. +. (0.05 *. P.mean_others day)) in
  expect
    "simulated trades have the effective sample the shocks imply"
    (Float.abs ((one_sided.trades /. implied) -. 1.) < 0.12);
  expect
    "on one market the trades can be worth far less than the accuracy differences"
    (one_sided.differences > 1.8 *. one_sided.trades
     && one_sided.measured_low > one_sided.trades);
  let balanced = go 0.5 in
  expect "balanced sides bring the trades back" (balanced.trades > 2. *. one_sided.trades)
;;

let command () =
  let d = tmp_dir () in
  let p = Filename.concat d in
  let run args =
    Sys.command
      (Filename.quote_command "./mm13fpower.exe" args ~stdout:(p "o") ~stderr:(p "e"))
  in
  let decision day side at =
    Printf.sprintf
      {|{"issuer":"SECRET","filing_day":"%s","side":"%s","decided_at":%d,"timing":"acceptance_time","families":["1","2"]}|}
      day
      side
      at
  in
  write_file
    (p "f.json")
    (Printf.sprintf
       {|{"windows":[{"label":"summer","decisions":[%s]}]}|}
       (String.concat
          ","
          [ decision "2025-08-08" "up" 1
          ; decision "2025-08-11" "up" 2
          ; decision "2025-08-11" "down" 2
          ; decision "2025-08-11" "up" 3
          ]));
  expect
    "a frozen file is laid out without naming an issuer"
    (run [ "layout"; "--frozen"; p "f.json" ] = 0
     &&
     let o = read_file (p "o") in
     contains o "| filing day | 2 | 75.0% | 1.6 | 1.5 | -0.5 |"
     && contains o "| one filing | 3 | 50.0% | 2.7 | 0.5 | -0.5 |"
     && not (contains o "SECRET"));
  write_file (p "bad.json") "{}";
  expect
    "other input is refused"
    (run [ "layout"; "--frozen"; p "bad.json" ] = 2
     && run [ "layout" ] = 2
     && run [ "simulate"; "--reps"; "1" ] = 2
     && run [ "simulate"; "--bunching"; "even"; "--events"; "200"; "--reps"; "10" ] = 0)
;;

let () =
  structure ();
  measured ();
  distributions ();
  flips ();
  worlds ();
  paired ();
  command ();
  finish ()
;;

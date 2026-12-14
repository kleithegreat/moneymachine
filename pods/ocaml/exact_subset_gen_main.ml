(* exact-subset-gen: certify the general Project F subset solver against brute
   force, then measure how often cheap policies miss the exact optimum on
   grammars larger than exact_subset_ext.ml. See
   wiki/research/learned-discovery/solver.md. *)

module G = Exact_subset_gen

let check name cond = if not cond then failwith ("check failed: " ^ name)

let compare_brute ?(subsets = []) cfg =
  let t = G.create cfg in
  let idxs =
    if subsets = []
    then List.init (Array.length t.subsets) Fun.id
    else List.map (G.subset_index t) subsets
  in
  let worst = ref 0.0 in
  List.iter
    (fun si ->
       let bf = G.brute_force_v t t.subsets.(si) in
       Array.iteri
         (fun d x ->
            let err = abs_float (x -. G.v_entry t si d) in
            if err > !worst then worst := err)
         bf)
    idxs;
  Printf.printf
    "  brute force n=%d s=%d k=%d additions=%d subsets checked=%d: max |dV| = %.2e\n"
    cfg.signs
    cfg.sel_rows
    cfg.max_budget
    t.num_additions
    (List.length idxs)
    !worst;
  check "brute force agreement" (!worst < 1e-13);
  t
;;

(* Deterministic splitmix64 stream for reproducible draws in this binary. *)
let rng seed =
  let s = ref (Int64.of_int seed) in
  fun () ->
    s := Int64.add !s 0x9E3779B97F4A7C15L;
    let z = ref !s in
    z := Int64.mul (Int64.logxor !z (Int64.shift_right_logical !z 30)) 0xBF58476D1CE4E5B9L;
    z := Int64.mul (Int64.logxor !z (Int64.shift_right_logical !z 27)) 0x94D049BB133111EBL;
    Int64.logxor !z (Int64.shift_right_logical !z 31)
;;

let uniform next =
  Int64.to_float (Int64.shift_right_logical (next ()) 11) /. 9007199254740992.0
;;

let int_below next n = int_of_float (uniform next *. float n)

let draw_driver next prior =
  let x = uniform next in
  let n = Array.length prior in
  let rec go d acc =
    if d = n - 1
    then d
    else if x < acc +. prior.(d)
    then d
    else go (d + 1) (acc +. prior.(d))
  in
  go 0 0.0
;;

let draw_rows (t : G.t) next d m =
  Array.init m (fun _ ->
    let st = int_below next t.num_states in
    let y =
      if d <> t.noise && uniform next < G.copy_prob
      then t.exprs.(d).table.(st)
      else if uniform next < 0.5
      then 1
      else -1
    in
    G.make_row st y)
;;

let run_tests () =
  Printf.printf "exact-subset-gen --test\n";
  (* Full brute force on small grammars, every family, several row counts. *)
  let all = G.[ Neg_single; Neg_pair; Majority; Product3 ] in
  ignore (compare_brute { signs = 3; sel_rows = 3; max_budget = 4; families = all });
  ignore (compare_brute { signs = 3; sel_rows = 4; max_budget = 2; families = all });
  ignore
    (compare_brute
       { signs = 2; sel_rows = 5; max_budget = 3; families = G.default_families });
  ignore (compare_brute { signs = 4; sel_rows = 2; max_budget = 3; families = all });
  (* The 4-sign exact_subset_ext.ml grammar at s=4 on a few subsets, including
     a mixed size-4 set. *)
  let t4 =
    compare_brute
      ~subsets:[ 0b1100000001; 0b10000100000011; 0b11110000000000 ]
      { signs = 4; sel_rows = 4; max_budget = 4; families = G.default_families }
  in
  check "ext grammar size" (t4.num_exprs = 18 && G.budget_count t4 4 = 1471);
  check
    "ext grammar order"
    (t4.exprs.(8).name = "-X1*X2" && t4.exprs.(17).name = "M(X2,X3,X4)");
  check "partition" (t4.max_partition_err < 1e-12);
  (* Majority identities: corr(M(Xi,Xj,Xk), Xi) = 1/2, corr(M, Xi Xj Xk) = -1/2. *)
  let t3 = G.create { signs = 3; sel_rows = 1; max_budget = 1; families = all } in
  let find name =
    let rec go i = if t3.exprs.(i).name = name then i else go (i + 1) in
    go 0
  in
  check "maj-single" (t3.corr_int.(find "M(X1,X2,X3)").(find "+X1") = 4);
  check "maj-product" (t3.corr_int.(find "M(X1,X2,X3)").(find "X1*X2*X3") = -4);
  (* Exact >= Greedy + 1-swap >= Greedy on random tasks; Bayes utility of the
     exact set matches a direct posterior-weighted sum. *)
  let next = rng 7 in
  let prior = G.uniform_prior t4 in
  for _ = 1 to 400 do
    let d = draw_driver next prior in
    let rows = draw_rows t4 next d 16 in
    let post = G.posterior t4 ~prior ~m:16 (G.scores_of_rows t4 rows) in
    let us = G.utilities t4 4 post in
    let sol = G.solve t4 4 post in
    let g = G.greedy t4 4 us
    and g1 = G.greedy_1swap t4 4 us in
    check "ordering" (sol.best_u >= us.(g1) && us.(g1) >= us.(g));
    check "runner" (sol.runner_up_u <= sol.best_u)
  done;
  (* Withholding zeroes and renormalizes. *)
  let w = G.withhold prior [ 14; 15 ] in
  check
    "withhold"
    (w.(14) = 0.0 && abs_float (Array.fold_left ( +. ) 0.0 w -. 1.0) < 1e-12);
  Printf.printf "exact-subset-gen --test: ok\n"
;;

let summarize ~signs ~sel_rows ~families ~m ~n_tasks ~seed =
  let k_max = 4 in
  let t0 = Unix.gettimeofday () in
  let t = G.create { signs; sel_rows; max_budget = k_max; families } in
  let t1 = Unix.gettimeofday () in
  Printf.printf
    "\n== n=%d signs, s=%d selection rows, %d additions (%s), %d drivers ==\n"
    signs
    sel_rows
    t.num_additions
    (String.concat "+" (List.map G.family_name families))
    t.num_drivers;
  Printf.printf
    "%d selection multisets; %d subsets with k<=%d; max partition err %.2e; build %.1fs\n"
    t.multisets
    (G.budget_count t k_max)
    k_max
    t.max_partition_err
    (t1 -. t0);
  let prior = G.uniform_prior t in
  let next = rng seed in
  let tasks =
    Array.init n_tasks (fun _ ->
      let d = draw_driver next prior in
      draw_rows t next d m)
  in
  Printf.printf "Uniform prior, m=%d discovery rows, N=%d tasks, seed=%d\n" m n_tasks seed;
  Printf.printf
    "%-3s %-16s %10s %10s %10s %12s\n"
    "k"
    "policy"
    "meanU"
    "subopt%"
    "meanRegret"
    "maxRegret";
  for k = 2 to k_max do
    let names =
      [| "Exact"; "Greedy"; "Greedy+1swap"; "Screen Top-k"; "Posterior Top-k" |]
    in
    let sum_u = Array.make 5 0.0
    and sub = Array.make 5 0
    and sum_r = Array.make 5 0.0
    and max_r = Array.make 5 0.0 in
    let ties = ref 0 in
    Array.iter
      (fun rows ->
         let scores = G.scores_of_rows t rows in
         let post = G.posterior t ~prior ~m scores in
         let us = G.utilities t k post in
         let sol = G.exact_of_utilities us in
         if sol.ties > 0 then incr ties;
         let picks =
           [| sol.best
            ; G.greedy t k us
            ; G.greedy_1swap t k us
            ; G.screen_topk t k scores
            ; G.posterior_topk t k post
           |]
         in
         Array.iteri
           (fun i p ->
              let r = sol.best_u -. us.(p) in
              sum_u.(i) <- sum_u.(i) +. us.(p);
              if r > 1e-12 then sub.(i) <- sub.(i) + 1;
              sum_r.(i) <- sum_r.(i) +. r;
              if r > max_r.(i) then max_r.(i) <- r)
           picks)
      tasks;
    let n = float n_tasks in
    Array.iteri
      (fun i name ->
         Printf.printf
           "%-3d %-16s %10.6f %9.3f%% %10.6f %12.8f\n"
           k
           name
           (sum_u.(i) /. n)
           (100.0 *. float sub.(i) /. n)
           (sum_r.(i) /. n)
           max_r.(i))
      names;
    Printf.printf "%-3d tasks with an exact tie at the optimum: %d\n" k !ties
  done
;;

let usage =
  "usage: exact-subset-gen [--test | --signs N --sel-rows S --tasks N --product3]"
;;

let () =
  match Array.to_list Sys.argv |> List.tl with
  | [ "--test" ] -> run_tests ()
  | args ->
    let signs = ref 5
    and sel_rows = ref 4
    and n_tasks = ref 4000
    and product3 = ref false in
    let rec parse = function
      | [] -> ()
      | "--signs" :: v :: rest ->
        signs := int_of_string v;
        parse rest
      | "--sel-rows" :: v :: rest ->
        sel_rows := int_of_string v;
        parse rest
      | "--tasks" :: v :: rest ->
        n_tasks := int_of_string v;
        parse rest
      | "--product3" :: rest ->
        product3 := true;
        parse rest
      | _ -> failwith usage
    in
    parse args;
    let families = G.default_families @ if !product3 then [ G.Product3 ] else [] in
    summarize
      ~signs:!signs
      ~sel_rows:!sel_rows
      ~families
      ~m:16
      ~n_tasks:!n_tasks
      ~seed:20261214
;;

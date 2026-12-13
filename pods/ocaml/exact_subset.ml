(* F0 tiny independent exact-subset reference solver.
   See wiki/research/learned-discovery/feasibility.md ("Next check"). *)

let num_states = 8
let num_base = 3
let num_additions = 7
let num_exprs = num_base + num_additions
let num_drivers = num_exprs + 1
let noise_driver = num_exprs
let num_rows = 16
let sel_rows = 4
let copy_prob = 0.30
let match_prob = 0.65
let mismatch_prob = 0.35
let entry_cost = 0.01

let signs_of_state state =
  let x1 = if state land 1 = 0 then 1 else -1 in
  let x2 = if state land 2 = 0 then 1 else -1 in
  let x3 = if state land 4 = 0 then 1 else -1 in
  x1, x2, x3
;;

type expr =
  { name : string
  ; eval : int -> int
  }

(* Grammar order: 3 positive-single Base incumbents, then 7 eligible Additions
   (3 negative singles, 3 negative pairs, 1 three-way positive majority). *)
let grammar =
  let eval_with f state =
    let x1, x2, x3 = signs_of_state state in
    f x1 x2 x3
  in
  [| { name = "+X1"; eval = eval_with (fun x1 _ _ -> x1) }
   ; { name = "+X2"; eval = eval_with (fun _ x2 _ -> x2) }
   ; { name = "+X3"; eval = eval_with (fun _ _ x3 -> x3) }
   ; { name = "-X1"; eval = eval_with (fun x1 _ _ -> -x1) }
   ; { name = "-X2"; eval = eval_with (fun _ x2 _ -> -x2) }
   ; { name = "-X3"; eval = eval_with (fun _ _ x3 -> -x3) }
   ; { name = "-X1*X2"; eval = eval_with (fun x1 x2 _ -> -(x1 * x2)) }
   ; { name = "-X1*X3"; eval = eval_with (fun x1 _ x3 -> -(x1 * x3)) }
   ; { name = "-X2*X3"; eval = eval_with (fun _ x2 x3 -> -(x2 * x3)) }
   ; { name = "M(X1,X2,X3)"
     ; eval = eval_with (fun x1 x2 x3 -> if x1 + x2 + x3 > 0 then 1 else -1)
     }
  |]
;;

let addition_indices = [ 3; 4; 5; 6; 7; 8; 9 ]
let driver_name d = if d = noise_driver then "Noise" else grammar.(d).name

let truth_table =
  Array.init num_exprs (fun e -> Array.init num_states (fun s -> grammar.(e).eval s))
;;

(* Exact expectation E_X[d(X) * e(X)] over the 8 equally likely sign states. *)
let corr =
  Array.init num_exprs (fun d ->
    Array.init num_exprs (fun e ->
      let sum = ref 0 in
      for s = 0 to num_states - 1 do
        sum := !sum + (truth_table.(d).(s) * truth_table.(e).(s))
      done;
      float !sum /. float num_states))
;;

(* Fresh payoff u(d, e) for an entering candidate e; 0.0 on pass. *)
let u_table =
  Array.init num_drivers (fun d ->
    Array.init num_exprs (fun e ->
      if d = noise_driver then -.entry_cost else (copy_prob *. corr.(d).(e)) -. entry_cost))
;;

let fresh_payoff d = function
  | None -> 0.0
  | Some e -> u_table.(d).(e)
;;

(* All 29 subsets of the 7 eligible additions with size <= 2, in canonical order. *)
let subsets =
  let size1 = List.map (fun a -> [ a ]) addition_indices in
  let rec pairs = function
    | [] -> []
    | a :: rest -> List.map (fun b -> [ a; b ]) rest @ pairs rest
  in
  Array.of_list ([] :: (size1 @ pairs addition_indices))
;;

let num_subsets = Array.length subsets

let subset_to_string = function
  | [] -> "{}"
  | sub -> "{" ^ String.concat ", " (List.map (fun e -> grammar.(e).name) sub) ^ "}"
;;

let subset_index_table =
  let tbl = Hashtbl.create 64 in
  Array.iteri (fun i sub -> Hashtbl.add tbl sub i) subsets;
  tbl
;;

let subset_index sub = Hashtbl.find subset_index_table sub
let row_state row = row lsr 1
let row_y row = if row land 1 = 0 then 1 else -1

let make_row state y =
  assert (state >= 0 && state < num_states);
  assert (y = 1 || y = -1);
  (state lsl 1) lor if y = 1 then 0 else 1
;;

let row_expr_score =
  Array.init num_exprs (fun e ->
    Array.init num_rows (fun row -> row_y row * truth_table.(e).(row_state row)))
;;

let row_prob =
  Array.init num_drivers (fun d ->
    Array.init num_rows (fun row ->
      if d = noise_driver
      then 1.0 /. float num_rows
      else (
        let p_y =
          if row_y row = truth_table.(d).(row_state row)
          then match_prob
          else mismatch_prob
        in
        p_y /. float num_states)))
;;

(* Base incumbents first (0, 1, 2), then additions in grammar order; strict '>'
   gives Base tie-win against Additions and grammar order within each.
   Entry occurs iff mean signed score > 0.20, i.e., 5 * score_sum > 4. *)
let select_from_scores scores additions =
  let best_idx = ref 0 in
  let best_score = ref scores.(0) in
  for idx = 1 to num_base - 1 do
    if scores.(idx) > !best_score
    then (
      best_idx := idx;
      best_score := scores.(idx))
  done;
  List.iter
    (fun idx ->
       if scores.(idx) > !best_score
       then (
         best_idx := idx;
         best_score := scores.(idx)))
    additions;
  if 5 * !best_score > sel_rows then Some !best_idx else None
;;

let kahan_accum sum_arr comp_arr idx x =
  let y = x -. comp_arr.(idx) in
  let t = sum_arr.(idx) +. y in
  comp_arr.(idx) <- t -. sum_arr.(idx) -. y;
  sum_arr.(idx) <- t
;;

(* Exact payoff matrix V[subset][driver] over all 16^4 = 65,536 selection rows. *)
let v_matrix, driver_prob_mass =
  let v_sum = Array.make_matrix num_subsets num_drivers 0.0 in
  let v_comp = Array.make_matrix num_subsets num_drivers 0.0 in
  let mass_sum = Array.make num_drivers 0.0 in
  let mass_comp = Array.make num_drivers 0.0 in
  let scores = Array.make num_exprs 0 in
  let seq_prob = Array.make num_drivers 0.0 in
  for seq = 0 to 65535 do
    let r0 = seq land 15 in
    let r1 = (seq lsr 4) land 15 in
    let r2 = (seq lsr 8) land 15 in
    let r3 = (seq lsr 12) land 15 in
    for d = 0 to num_drivers - 1 do
      let p =
        row_prob.(d).(r0) *. row_prob.(d).(r1) *. row_prob.(d).(r2) *. row_prob.(d).(r3)
      in
      seq_prob.(d) <- p;
      kahan_accum mass_sum mass_comp d p
    done;
    for e = 0 to num_exprs - 1 do
      let rs = row_expr_score.(e) in
      scores.(e) <- rs.(r0) + rs.(r1) + rs.(r2) + rs.(r3)
    done;
    for sub_idx = 0 to num_subsets - 1 do
      let pick = select_from_scores scores subsets.(sub_idx) in
      for d = 0 to num_drivers - 1 do
        kahan_accum
          v_sum.(sub_idx)
          v_comp.(sub_idx)
          d
          (seq_prob.(d) *. fresh_payoff d pick)
      done
    done
  done;
  Array.iter
    (fun m ->
       if abs_float (m -. 1.0) > 1e-12
       then failwith (Printf.sprintf "probability mass %.16f <> 1.0" m))
    mass_sum;
  v_sum, mass_sum
;;

let scores_of_counts counts =
  let scores = Array.make num_exprs 0 in
  for r = 0 to num_rows - 1 do
    let c = counts.(r) in
    if c <> 0
    then
      for e = 0 to num_exprs - 1 do
        scores.(e) <- scores.(e) + (c * row_expr_score.(e).(r))
      done
  done;
  scores
;;

let scores_of_table rows =
  let counts = Array.make num_rows 0 in
  Array.iter (fun r -> counts.(r) <- counts.(r) + 1) rows;
  scores_of_counts counts
;;

(* Exact Bayes posterior p(d | D) under uniform 1/11 prior from match counts. *)
let posterior_of_scores m scores =
  let log_lik = Array.make num_drivers 0.0 in
  let log_match = log match_prob in
  let log_mismatch = log mismatch_prob in
  for e = 0 to num_exprs - 1 do
    let s = scores.(e) in
    if s < -m || s > m || (m + s) land 1 <> 0
    then failwith (Printf.sprintf "invalid score %d for m=%d" s m);
    let w = (m + s) / 2 in
    log_lik.(e) <- (float w *. log_match) +. (float (m - w) *. log_mismatch)
  done;
  log_lik.(noise_driver) <- float m *. log 0.5;
  let max_ll = Array.fold_left Float.max neg_infinity log_lik in
  let weights = Array.map (fun ll -> exp (ll -. max_ll)) log_lik in
  let total = Array.fold_left ( +. ) 0.0 weights in
  Array.map (fun w -> w /. total) weights
;;

let bayes_utility posterior sub_idx =
  let v = v_matrix.(sub_idx) in
  let acc = ref 0.0 in
  for d = 0 to num_drivers - 1 do
    acc := !acc +. (posterior.(d) *. v.(d))
  done;
  !acc
;;

let insert_sorted x xs = List.sort compare (x :: xs)

(* Policy 1: Exact Bayes Optimum across all 29 subsets. *)
let policy_exact posterior =
  let best_idx = ref 0 in
  let best_u = ref (bayes_utility posterior 0) in
  for i = 1 to num_subsets - 1 do
    let u = bayes_utility posterior i in
    if u > !best_u
    then (
      best_idx := i;
      best_u := u)
  done;
  !best_idx
;;

(* Policy 2: Greedy Addition (0 -> 1 -> 2 slots while strictly improving Bayes utility). *)
let policy_greedy posterior =
  let rec step cur cur_u =
    if List.length cur >= 2
    then cur
    else (
      let best_sub = ref None in
      let best_u = ref cur_u in
      List.iter
        (fun a ->
           if not (List.mem a cur)
           then (
             let cand = insert_sorted a cur in
             let u = bayes_utility posterior (subset_index cand) in
             if u > !best_u
             then (
               best_sub := Some cand;
               best_u := u)))
        addition_indices;
      match !best_sub with
      | None -> cur
      | Some next_sub -> step next_sub !best_u)
  in
  subset_index (step [] (bayes_utility posterior 0))
;;

let neighbors_of sub =
  let drops = List.map (fun x -> List.filter (fun y -> y <> x) sub) sub in
  let adds =
    if List.length sub >= 2
    then []
    else
      List.filter_map
        (fun a -> if List.mem a sub then None else Some (insert_sorted a sub))
        addition_indices
  in
  let swaps =
    List.concat_map
      (fun x ->
         let rest = List.filter (fun y -> y <> x) sub in
         List.filter_map
           (fun a -> if List.mem a sub then None else Some (insert_sorted a rest))
           addition_indices)
      sub
  in
  let seen = Hashtbl.create 32 in
  List.filter
    (fun s ->
       if Hashtbl.mem seen s
       then false
       else (
         Hashtbl.add seen s ();
         true))
    (drops @ adds @ swaps)
;;

(* Policy 3: Greedy Addition followed by steepest-ascent 1-swap local search
   (add/drop/swap neighbors of size <= 2) until reaching a local maximum. *)
let policy_greedy_1swap posterior =
  let rec ascend cur_idx cur_u =
    let best_idx = ref cur_idx in
    let best_u = ref cur_u in
    List.iter
      (fun nbr ->
         let nbr_idx = subset_index nbr in
         let u = bayes_utility posterior nbr_idx in
         if u > !best_u
         then (
           best_idx := nbr_idx;
           best_u := u))
      (neighbors_of subsets.(cur_idx));
    if !best_idx = cur_idx then cur_idx else ascend !best_idx !best_u
  in
  let start_idx = policy_greedy posterior in
  ascend start_idx (bayes_utility posterior start_idx)
;;

let top2_by key =
  let ranked =
    List.stable_sort (fun a b -> Float.compare (key b) (key a)) addition_indices
  in
  match ranked with
  | a :: b :: _ -> subset_index (List.sort compare [ a; b ])
  | _ -> assert false
;;

(* Policy 4: Top 2 additions by marginal posterior probability. *)
let policy_posterior_top2 posterior = top2_by (fun a -> posterior.(a))

(* Policy 5: Top 2 additions by discovery score. *)
let policy_screen_top2 scores = top2_by (fun a -> float scores.(a))

let draw_table rng driver m =
  Array.init m (fun _ ->
    let state = Random.State.int rng num_states in
    let y =
      if driver <> noise_driver && Random.State.float rng 1.0 < copy_prob
      then truth_table.(driver).(state)
      else if Random.State.bool rng
      then 1
      else -1
    in
    make_row state y)
;;

type policy_info =
  { name : string
  ; choose : int array -> float array -> int
  }

let policies =
  [| { name = "Exact Bayes Optimum"; choose = (fun _ p -> policy_exact p) }
   ; { name = "Greedy Addition"; choose = (fun _ p -> policy_greedy p) }
   ; { name = "Greedy + 1-swap"; choose = (fun _ p -> policy_greedy_1swap p) }
   ; { name = "Posterior Top-2"; choose = (fun _ p -> policy_posterior_top2 p) }
   ; { name = "Screen Top-2"; choose = (fun s _ -> policy_screen_top2 s) }
  |]
;;

let evaluate_tables label tables_with_drivers =
  let n = Array.length tables_with_drivers in
  let k = Array.length policies in
  let sum_bayes = Array.make k 0.0 in
  let sum_regret = Array.make k 0.0 in
  let max_regret = Array.make k 0.0 in
  let subopt_count = Array.make k 0 in
  let sum_true = Array.make k 0.0 in
  let has_true = ref true in
  Array.iter
    (fun (driver_opt, rows) ->
       let m = Array.length rows in
       let scores = scores_of_table rows in
       let posterior = posterior_of_scores m scores in
       let exact_idx = policy_exact posterior in
       let exact_u = bayes_utility posterior exact_idx in
       for j = 0 to k - 1 do
         let idx = policies.(j).choose scores posterior in
         let u = bayes_utility posterior idx in
         let regret = exact_u -. u in
         sum_bayes.(j) <- sum_bayes.(j) +. u;
         sum_regret.(j) <- sum_regret.(j) +. regret;
         if regret > max_regret.(j) then max_regret.(j) <- regret;
         if regret > 1e-12 then subopt_count.(j) <- subopt_count.(j) + 1;
         match driver_opt with
         | None -> has_true := false
         | Some d -> sum_true.(j) <- sum_true.(j) +. v_matrix.(idx).(d)
       done)
    tables_with_drivers;
  Printf.printf "\n=== %s (N=%d) ===\n" label n;
  Printf.printf
    "%-22s  %10s  %10s  %10s  %10s%s\n"
    "Policy"
    "MeanBayesU"
    "MeanRegret"
    "MaxRegret"
    "SuboptRate"
    (if !has_true then "  MeanTrueV" else "");
  for j = 0 to k - 1 do
    let fn = float n in
    Printf.printf
      "%-22s  %10.6f  %10.6f  %10.6f  %9.4f%%%s\n"
      policies.(j).name
      (sum_bayes.(j) /. fn)
      (sum_regret.(j) /. fn)
      max_regret.(j)
      (100.0 *. float subopt_count.(j) /. fn)
      (if !has_true then Printf.sprintf "  %9.6f" (sum_true.(j) /. fn) else "")
  done
;;

type counterexample =
  { label : string
  ; m : int
  ; scores : int array
  ; posterior : float array
  ; exact_idx : int
  ; greedy_idx : int
  ; ls_idx : int
  ; u_exact : float
  ; u_greedy : float
  ; u_ls : float
  }

let check_counterexample label m scores =
  let posterior = posterior_of_scores m scores in
  let exact_idx = policy_exact posterior in
  let greedy_idx = policy_greedy posterior in
  let ls_idx = policy_greedy_1swap posterior in
  let u_exact = bayes_utility posterior exact_idx in
  let u_greedy = bayes_utility posterior greedy_idx in
  let u_ls = bayes_utility posterior ls_idx in
  if u_exact -. u_ls > 1e-12
  then
    Some
      { label
      ; m
      ; scores
      ; posterior
      ; exact_idx
      ; greedy_idx
      ; ls_idx
      ; u_exact
      ; u_greedy
      ; u_ls
      }
  else None
;;

let print_counterexample heading ce =
  Printf.printf "\n=== %s (%s, m=%d) ===\n" heading ce.label ce.m;
  print_string "Scores:";
  for e = 0 to num_exprs - 1 do
    Printf.printf " %s=%d" grammar.(e).name ce.scores.(e)
  done;
  print_newline ();
  print_string "Posterior:";
  for d = 0 to num_drivers - 1 do
    Printf.printf " %s=%.4f" (driver_name d) ce.posterior.(d)
  done;
  print_newline ();
  Printf.printf
    "Greedy         : %-24s  U=%.8f\n"
    (subset_to_string subsets.(ce.greedy_idx))
    ce.u_greedy;
  Printf.printf
    "Greedy + 1-swap: %-24s  U=%.8f\n"
    (subset_to_string subsets.(ce.ls_idx))
    ce.u_ls;
  Printf.printf
    "Exact Optimum  : %-24s  U=%.8f  (regret=%.8f)\n"
    (subset_to_string subsets.(ce.exact_idx))
    ce.u_exact
    (ce.u_exact -. ce.u_ls)
;;

(* Deterministic / hand-crafted tables covering ties, noise, incumbent, and
   correlated substitutes (-X1,-X2,-X3 vs M vs pairs). *)
let crafted_tables () =
  let tie_rows =
    Array.init 16 (fun i ->
      match i mod 4 with
      | 0 -> make_row 0 (-1)
      | 1 -> make_row 4 (-1)
      | 2 -> make_row 3 1
      | _ -> make_row 7 1)
  in
  let noise16_rows = Array.init 16 Fun.id in
  let noise128_rows = Array.init 128 (fun i -> i mod num_rows) in
  let incumbent_rows =
    Array.init 16 (fun i ->
      let state = i mod num_states in
      make_row state truth_table.(0).(state))
  in
  let neg_m_rows =
    Array.init 16 (fun i ->
      let state = i mod num_states in
      make_row state (-truth_table.(9).(state)))
  in
  let pos_m_rows =
    Array.init 16 (fun i ->
      let state = i mod num_states in
      let m_val = truth_table.(9).(state) in
      make_row state (if i < 11 then m_val else -m_val))
  in
  let mix_corr_rows =
    Array.init 16 (fun i ->
      let state = i mod num_states in
      let d = if i < 6 then 3 else if i < 12 then 6 else 9 in
      make_row state truth_table.(d).(state))
  in
  [| "crafted-tie(-X1,-X2)", tie_rows
   ; "crafted-noise(16-balanced)", noise16_rows
   ; "crafted-noise(128-balanced)", noise128_rows
   ; "crafted-incumbent(+X1=16)", incumbent_rows
   ; "crafted-corr(-M=>neg-singles)", neg_m_rows
   ; "crafted-corr(M-vs-+X3)", pos_m_rows
   ; "crafted-corr(-X1,-X1*X2,M)", mix_corr_rows
  |]
;;

(* Exhaustive search over all row-count compositions of size m <= max_m. *)
let search_exhaustive_small max_m =
  let total = ref 0 in
  let ce_count = ref 0 in
  let first_ce = ref None in
  for m = 1 to max_m do
    let counts = Array.make num_rows 0 in
    let rec dfs r rem =
      if r = num_rows - 1
      then (
        counts.(r) <- rem;
        incr total;
        let scores = scores_of_counts counts in
        match check_counterexample "exhaustive-small" m scores with
        | None -> ()
        | Some ce ->
          incr ce_count;
          if !first_ce = None then first_ce := Some ce)
      else
        for c = 0 to rem do
          counts.(r) <- c;
          dfs (r + 1) (rem - c)
        done
    in
    dfs 0 m
  done;
  !total, !ce_count, !first_ce
;;

(* Extended deterministic stream of m=16 draws from the 11-driver generative law. *)
let search_m16_stream seed n_draws =
  let rng = Random.State.make [| seed |] in
  let greedy_fail = ref 0 in
  let ls_fail = ref 0 in
  let first_ce = ref None in
  let max_ce = ref None in
  for i = 0 to n_draws - 1 do
    let d = i mod num_drivers in
    let rows = draw_table rng d 16 in
    let scores = scores_of_table rows in
    let posterior = posterior_of_scores 16 scores in
    let exact_idx = policy_exact posterior in
    let greedy_idx = policy_greedy posterior in
    let ls_idx = policy_greedy_1swap posterior in
    let u_exact = bayes_utility posterior exact_idx in
    let u_greedy = bayes_utility posterior greedy_idx in
    let u_ls = bayes_utility posterior ls_idx in
    if u_exact -. u_greedy > 1e-12 then incr greedy_fail;
    if u_exact -. u_ls > 1e-12
    then (
      incr ls_fail;
      let ce =
        { label = Printf.sprintf "m16-draw-%d(d=%s)" i (driver_name d)
        ; m = 16
        ; scores
        ; posterior
        ; exact_idx
        ; greedy_idx
        ; ls_idx
        ; u_exact
        ; u_greedy
        ; u_ls
        }
      in
      if !first_ce = None then first_ce := Some ce;
      match !max_ce with
      | None -> max_ce := Some ce
      | Some prev ->
        if ce.u_exact -. ce.u_ls > prev.u_exact -. prev.u_ls then max_ce := Some ce)
  done;
  !greedy_fail, !ls_fail, !first_ce, !max_ce
;;

let run_tests () =
  (* 1. Mass conservation across all 65,536 selection draws and matrix dimension. *)
  assert (num_subsets = 29);
  Array.iteri
    (fun d m ->
       if abs_float (m -. 1.0) > 1e-12
       then failwith (Printf.sprintf "mass conservation failed for driver %d: %.16f" d m))
    driver_prob_mass;
  (* 2. Independent closed-form checks on V[subset][Noise] and tie-break structure. *)
  assert (abs_float (v_matrix.(0).(noise_driver) -. (-0.01 *. 2765.0 /. 4096.0)) < 1e-14);
  assert (
    abs_float (v_matrix.(subset_index [ 3 ]).(noise_driver) -. (-0.01 *. 3370.0 /. 4096.0))
    < 1e-14);
  assert (v_matrix.(0).(0) > v_matrix.(0).(1));
  assert (v_matrix.(0).(1) > v_matrix.(0).(2));
  assert (
    abs_float (v_matrix.(subset_index [ 6 ]).(6) -. v_matrix.(subset_index [ 7 ]).(7))
    < 1e-14);
  assert (
    abs_float (v_matrix.(subset_index [ 7 ]).(7) -. v_matrix.(subset_index [ 8 ]).(8))
    < 1e-14);
  (* 3. Majority identity 2*M = X1+X2+X3-X1*X2*X3 across all 8 input states. *)
  for state = 0 to num_states - 1 do
    let x1, x2, x3 = signs_of_state state in
    let m_val = truth_table.(9).(state) in
    assert (2 * m_val = x1 + x2 + x3 - (x1 * x2 * x3));
    for e = 0 to num_exprs - 1 do
      assert (truth_table.(e).(state) = 1 || truth_table.(e).(state) = -1)
    done
  done;
  (* 4. Threshold equivalence: > 0.20 strict iff 5 * score_sum > 4. *)
  for s = -4 to 4 do
    assert (5 * s > 4 = (float s /. 4.0 > 0.20))
  done;
  (* 5. Tie-breaking & strict threshold checks on select_from_scores. *)
  let tie_base_vs_add = Array.make num_exprs 0 in
  tie_base_vs_add.(2) <- 2;
  tie_base_vs_add.(3) <- 2;
  tie_base_vs_add.(9) <- 2;
  assert (select_from_scores tie_base_vs_add [ 3; 9 ] = Some 2);
  let tie_base_order = Array.make num_exprs 0 in
  tie_base_order.(0) <- 2;
  tie_base_order.(1) <- 2;
  assert (select_from_scores tie_base_order [ 3; 9 ] = Some 0);
  let tie_add_order = Array.make num_exprs 0 in
  tie_add_order.(3) <- 2;
  tie_add_order.(9) <- 2;
  assert (select_from_scores tie_add_order [ 3; 9 ] = Some 3);
  assert (select_from_scores (Array.make num_exprs 0) [ 3; 9 ] = None);
  assert (select_from_scores (Array.make num_exprs (-2)) [ 3; 9 ] = None);
  (* 6. Ordering invariant Exact >= Greedy+1-swap >= Greedy, posterior sum, determinism. *)
  let check_scores m scores =
    let post = posterior_of_scores m scores in
    let p_sum = Array.fold_left ( +. ) 0.0 post in
    assert (abs_float (p_sum -. 1.0) < 1e-12);
    let exact_idx = policy_exact post in
    let ls_idx = policy_greedy_1swap post in
    let greedy_idx = policy_greedy post in
    let u_exact = bayes_utility post exact_idx in
    let u_ls = bayes_utility post ls_idx in
    let u_greedy = bayes_utility post greedy_idx in
    assert (u_exact >= u_ls);
    assert (u_ls >= u_greedy);
    assert (policy_exact post = exact_idx);
    assert (policy_greedy_1swap post = ls_idx);
    post, exact_idx, ls_idx, u_exact, u_ls
  in
  let check_table rows =
    ignore (check_scores (Array.length rows) (scores_of_table rows))
  in
  Array.iter (fun (_, rows) -> check_table rows) (crafted_tables ());
  let rng1 = Random.State.make [| 90125 |] in
  let rng2 = Random.State.make [| 90125 |] in
  for i = 0 to 219 do
    let d = i mod num_drivers in
    let t1 = draw_table rng1 d 16 in
    let t2 = draw_table rng2 d 16 in
    assert (t1 = t2);
    check_table t1
  done;
  (* 7. Verify concrete m=5 and m=16 counterexamples are genuine 1-swap local optima
     strictly below Exact Bayes Optimum. *)
  let ce_cases =
    [ 5, [| -1; -1; 1; 1; 1; -1; -1; 1; 1; -3 |]
    ; 16, [| 2; -2; 10; -2; 2; -10; 4; 4; 4; 4 |]
    ]
  in
  List.iter
    (fun (m, scores) ->
       let post, exact_idx, ls_idx, u_exact, u_ls = check_scores m scores in
       assert (u_exact -. u_ls > 1e-5);
       assert (exact_idx <> ls_idx);
       List.iter
         (fun nbr -> assert (bayes_utility post (subset_index nbr) <= u_ls))
         (neighbors_of subsets.(ls_idx)))
    ce_cases;
  print_endline "exact-subset tests passed"
;;

let run () =
  let seed = 20261213 in
  let per_driver = 200 in
  let m = 16 in
  let rng = Random.State.make [| seed |] in
  let batch =
    Array.init (num_drivers * per_driver) (fun i ->
      let d = i / per_driver in
      Some d, draw_table rng d m)
  in
  Printf.printf
    "F0 tiny exact-subset reference: 3 signs, 3 Base, 7 Additions, 11 drivers, 29 \
     subsets (|A|<=2), 65,536 selection draws\n";
  Printf.printf
    "Batch config: seed=%d m=%d per_driver=%d total_draws=%d\n"
    seed
    m
    per_driver
    (Array.length batch);
  evaluate_tables "Deterministic Synthetic Batch" batch;
  let crafted = crafted_tables () in
  let crafted_eval = Array.map (fun (_lbl, rows) -> None, rows) crafted in
  evaluate_tables "Hand-Crafted Fixture Tables" crafted_eval;
  print_endline "\nHand-crafted table details:";
  Array.iter
    (fun (lbl, rows) ->
       let scores = scores_of_table rows in
       let post = posterior_of_scores (Array.length rows) scores in
       let ex = policy_exact post in
       let gr = policy_greedy post in
       let ls = policy_greedy_1swap post in
       let pt = policy_posterior_top2 post in
       let sc = policy_screen_top2 scores in
       Printf.printf
         "  %-30s Exact=%-16s (U=%.5f) Greedy=%-16s 1Swap=%-16s Post2=%-16s Screen2=%-16s\n"
         lbl
         (subset_to_string subsets.(ex))
         (bayes_utility post ex)
         (subset_to_string subsets.(gr))
         (subset_to_string subsets.(ls))
         (subset_to_string subsets.(pt))
         (subset_to_string subsets.(sc)))
    crafted;
  let find_in_labeled arr =
    Array.find_map
      (fun (lbl, rows) ->
         check_counterexample lbl (Array.length rows) (scores_of_table rows))
      arr
  in
  let batch_labeled =
    Array.mapi
      (fun i (d_opt, rows) ->
         Printf.sprintf "batch-%d(d=%s)" i (driver_name (Option.get d_opt)), rows)
      batch
  in
  let direct_ce =
    match find_in_labeled batch_labeled with
    | Some _ as ce -> ce
    | None -> find_in_labeled crafted
  in
  (match direct_ce with
   | Some ce -> print_counterexample "FIRST COUNTEREXAMPLE IN BATCH/FIXTURES" ce
   | None ->
     print_endline
       "\nNo Greedy+1-swap counterexample in the 2,200-draw batch or crafted fixtures.";
     let total_small, ce_small, first_small = search_exhaustive_small 5 in
     Printf.printf
       "Exhaustive small-table search (m=1..5, %d row-count tables): %d \
        counterexample(s) found.\n"
       total_small
       ce_small;
     (match first_small with
      | Some ce -> print_counterexample "FIRST SMALL-TABLE COUNTEREXAMPLE" ce
      | None -> ());
     let n_stream = 220_000 in
     let gr_fail, ls_fail, first_m16, max_m16 = search_m16_stream seed n_stream in
     Printf.printf
       "\n\
        Extended m=16 generative stream (seed=%d, N=%d): Greedy subopt=%d (%.4f%%), \
        Greedy+1-swap subopt=%d (%.4f%%).\n"
       seed
       n_stream
       gr_fail
       (100.0 *. float gr_fail /. float n_stream)
       ls_fail
       (100.0 *. float ls_fail /. float n_stream);
     Option.iter (print_counterexample "FIRST m=16 GENERATIVE COUNTEREXAMPLE") first_m16;
     Option.iter
       (print_counterexample "LARGEST-GAP m=16 GENERATIVE COUNTEREXAMPLE")
       max_m16);
  print_endline
    "\n\
     Note: under uniform 1/11 driver prior across all 7 additions, Posterior Top-2 and \
     Screen Top-2 produce identical rankings."
;;

let () =
  match Sys.argv with
  | [| _ |] -> run ()
  | [| _; "--test" |] -> run_tests ()
  | _ -> failwith "usage: exact-subset [--test]"
;;

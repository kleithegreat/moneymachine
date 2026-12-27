(* Project F extended exact-subset solver (4-sign grammar, budgets k in {2,3,4}).
   See wiki/research/learned-discovery/feasibility.md. *)

let num_states = 16
let num_base = 4
let num_additions = 14
let num_exprs = num_base + num_additions
let num_drivers = num_exprs + 1
let noise_driver = num_exprs
let num_rows = 32
let sel_rows = 4
let copy_prob = 0.30
let match_prob = 0.65
let mismatch_prob = 0.35
let entry_cost = 0.01
let num_masks = 1 lsl num_additions
let full_mask = num_masks - 1
let max_budget = 4

let signs_of_state state =
  let x1 = if state land 1 = 0 then 1 else -1 in
  let x2 = if state land 2 = 0 then 1 else -1 in
  let x3 = if state land 4 = 0 then 1 else -1 in
  let x4 = if state land 8 = 0 then 1 else -1 in
  x1, x2, x3, x4
;;

type expr =
  { name : string
  ; eval : int -> int
  }

(* Grammar order: 4 positive-single Base incumbents (0..3), then 14 eligible
   Additions: 4 negative singles (4..7), 6 negative pairs (8..13), and
   4 three-way positive majorities (14..17). Driver 18 is pure Noise. *)
let grammar =
  let eval_with f state =
    let x1, x2, x3, x4 = signs_of_state state in
    f x1 x2 x3 x4
  in
  let maj a b c = if a + b + c > 0 then 1 else -1 in
  [| { name = "+X1"; eval = eval_with (fun x1 _ _ _ -> x1) }
   ; { name = "+X2"; eval = eval_with (fun _ x2 _ _ -> x2) }
   ; { name = "+X3"; eval = eval_with (fun _ _ x3 _ -> x3) }
   ; { name = "+X4"; eval = eval_with (fun _ _ _ x4 -> x4) }
   ; { name = "-X1"; eval = eval_with (fun x1 _ _ _ -> -x1) }
   ; { name = "-X2"; eval = eval_with (fun _ x2 _ _ -> -x2) }
   ; { name = "-X3"; eval = eval_with (fun _ _ x3 _ -> -x3) }
   ; { name = "-X4"; eval = eval_with (fun _ _ _ x4 -> -x4) }
   ; { name = "-X1*X2"; eval = eval_with (fun x1 x2 _ _ -> -(x1 * x2)) }
   ; { name = "-X1*X3"; eval = eval_with (fun x1 _ x3 _ -> -(x1 * x3)) }
   ; { name = "-X1*X4"; eval = eval_with (fun x1 _ _ x4 -> -(x1 * x4)) }
   ; { name = "-X2*X3"; eval = eval_with (fun _ x2 x3 _ -> -(x2 * x3)) }
   ; { name = "-X2*X4"; eval = eval_with (fun _ x2 _ x4 -> -(x2 * x4)) }
   ; { name = "-X3*X4"; eval = eval_with (fun _ _ x3 x4 -> -(x3 * x4)) }
   ; { name = "M(X1,X2,X3)"; eval = eval_with (fun x1 x2 x3 _ -> maj x1 x2 x3) }
   ; { name = "M(X1,X2,X4)"; eval = eval_with (fun x1 x2 _ x4 -> maj x1 x2 x4) }
   ; { name = "M(X1,X3,X4)"; eval = eval_with (fun x1 _ x3 x4 -> maj x1 x3 x4) }
   ; { name = "M(X2,X3,X4)"; eval = eval_with (fun _ x2 x3 x4 -> maj x2 x3 x4) }
  |]
;;

let addition_indices = List.init num_additions (fun a -> num_base + a)
let driver_name d = if d = noise_driver then "Noise" else grammar.(d).name

let truth_table =
  Array.init num_exprs (fun e -> Array.init num_states (fun s -> grammar.(e).eval s))
;;

(* Exact integer inner product and correlation over the 16 equally likely sign states. *)
let corr_int =
  Array.init num_exprs (fun d ->
    Array.init num_exprs (fun e ->
      let sum = ref 0 in
      for s = 0 to num_states - 1 do
        sum := !sum + (truth_table.(d).(s) * truth_table.(e).(s))
      done;
      !sum))
;;

let corr =
  Array.init num_exprs (fun d ->
    Array.init num_exprs (fun e -> float corr_int.(d).(e) /. float num_states))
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

let popcount_tbl =
  let a = Array.make num_masks 0 in
  for m = 1 to num_masks - 1 do
    a.(m) <- a.(m lsr 1) + (m land 1)
  done;
  a
;;

let ctz_pow2 =
  let a = Array.make num_masks (-1) in
  for bit = 0 to num_additions - 1 do
    a.(1 lsl bit) <- bit
  done;
  a
;;

let rec combinations k xs =
  if k = 0
  then [ [] ]
  else (
    match xs with
    | [] -> []
    | x :: rest ->
      List.map (fun tail -> x :: tail) (combinations (k - 1) rest) @ combinations k rest)
;;

let mask_of_subset sub =
  List.fold_left (fun acc e -> acc lor (1 lsl (e - num_base))) 0 sub
;;

(* All 1,471 subsets of the 14 eligible additions with size <= 4, ordered by
   size (0, 1, 2, 3, 4) and lexicographically within each size. *)
let subsets, subset_masks, mask_to_idx, budget_counts =
  let by_size =
    Array.init (max_budget + 1) (fun sz -> combinations sz addition_indices)
  in
  let counts = Array.make (max_budget + 1) 0 in
  let running = ref 0 in
  for sz = 0 to max_budget do
    running := !running + List.length by_size.(sz);
    counts.(sz) <- !running
  done;
  let all_list = List.concat (Array.to_list by_size) in
  let arr = Array.of_list all_list in
  let masks = Array.map mask_of_subset arr in
  let lookup = Array.make num_masks (-1) in
  Array.iteri (fun idx m -> lookup.(m) <- idx) masks;
  arr, masks, lookup, counts
;;

let num_subsets = Array.length subsets

let budget_count k =
  assert (k >= 0 && k <= max_budget);
  budget_counts.(k)
;;

let subset_index sub =
  let idx = mask_to_idx.(mask_of_subset sub) in
  assert (idx >= 0);
  idx
;;

let subset_to_string = function
  | [] -> "{}"
  | sub -> "{" ^ String.concat ", " (List.map (fun e -> grammar.(e).name) sub) ^ "}"
;;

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

(* Base incumbents first (0..3), then additions in grammar order; strict '>'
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

let multiset_mult r0 r1 r2 r3 =
  if r0 = r3
  then 1.0
  else if r0 = r2 || r1 = r3
  then 4.0
  else if r0 = r1 && r2 = r3
  then 6.0
  else if r0 = r1 || r1 = r2 || r2 = r3
  then 12.0
  else 24.0
;;

(* Unordered 4-row multisets over the 32 row types: C(32 + 4 - 1, 4) = 52,360
   compositions covering all 32^4 = 1,048,576 ordered selection draws. *)
type multiset_table =
  { count : int
  ; r0 : int array
  ; r1 : int array
  ; r2 : int array
  ; r3 : int array
  ; mult : float array
  ; base_slot : int array
  ; s4 : int array
  ; s2 : int array
  ; total_ordered : float
  }

let multisets =
  let n = 52_360 in
  let r0_arr = Array.make n 0 in
  let r1_arr = Array.make n 0 in
  let r2_arr = Array.make n 0 in
  let r3_arr = Array.make n 0 in
  let mult_arr = Array.make n 0.0 in
  let base_slot_arr = Array.make n 0 in
  let s4_arr = Array.make n 0 in
  let s2_arr = Array.make n 0 in
  let scores = Array.make num_exprs 0 in
  let k = ref 0 in
  let total_ord = ref 0.0 in
  for r0 = 0 to num_rows - 1 do
    for r1 = r0 to num_rows - 1 do
      for r2 = r1 to num_rows - 1 do
        for r3 = r2 to num_rows - 1 do
          let idx = !k in
          incr k;
          r0_arr.(idx) <- r0;
          r1_arr.(idx) <- r1;
          r2_arr.(idx) <- r2;
          r3_arr.(idx) <- r3;
          let m = multiset_mult r0 r1 r2 r3 in
          mult_arr.(idx) <- m;
          total_ord := !total_ord +. m;
          for e = 0 to num_exprs - 1 do
            let rs = row_expr_score.(e) in
            scores.(e) <- rs.(r0) + rs.(r1) + rs.(r2) + rs.(r3)
          done;
          let best_b = ref 0 in
          let best_sc = ref scores.(0) in
          for b = 1 to num_base - 1 do
            if scores.(b) > !best_sc
            then (
              best_b := b;
              best_sc := scores.(b))
          done;
          (* Slot 0 = pass (None), slots 1..4 = Base incumbents 0..3. *)
          base_slot_arr.(idx) <- (if 5 * !best_sc > sel_rows then !best_b + 1 else 0);
          let m4 = ref 0 in
          let m2 = ref 0 in
          for a = 0 to num_additions - 1 do
            let sc = scores.(num_base + a) in
            if sc > !best_sc && 5 * sc > sel_rows
            then
              if sc = 4
              then m4 := !m4 lor (1 lsl a)
              else if sc = 2
              then m2 := !m2 lor (1 lsl a)
              else assert false
          done;
          s4_arr.(idx) <- !m4;
          s2_arr.(idx) <- !m2
        done
      done
    done
  done;
  assert (!k = n);
  { count = n
  ; r0 = r0_arr
  ; r1 = r1_arr
  ; r2 = r2_arr
  ; r3 = r3_arr
  ; mult = mult_arr
  ; base_slot = base_slot_arr
  ; s4 = s4_arr
  ; s2 = s2_arr
  ; total_ordered = !total_ord
  }
;;

(* In-place superset sum-over-subsets DP: arr[m] <- sum_{sup >= m} arr[sup]. *)
let superset_sos_inplace arr =
  for bit = 0 to num_additions - 1 do
    let step = 1 lsl bit in
    let mask = ref 0 in
    while !mask < num_masks do
      for j = 0 to step - 1 do
        let m = !mask + j in
        arr.(m) <- arr.(m) +. arr.(m lor step)
      done;
      mask := !mask + (step lsl 1)
    done
  done
;;

(* Exact payoff matrix V[subset][driver] over all 32^4 = 1,048,576 selection draws.
   For each driver, accumulate non-negative outcome probabilities by maximal
   allowed addition mask, run superset SOS DP, and contract with fresh_payoff. *)
let v_matrix, driver_prob_mass, max_partition_err =
  let v = Array.make_matrix num_subsets num_drivers 0.0 in
  let mass_sum = Array.make num_drivers 0.0 in
  let mass_comp = Array.make num_drivers 0.0 in
  let max_part_err = ref 0.0 in
  let p_base = Array.init (num_base + 1) (fun _ -> Array.make num_masks 0.0) in
  let p_add = Array.init num_additions (fun _ -> Array.make num_masks 0.0) in
  let r0_arr = multisets.r0 in
  let r1_arr = multisets.r1 in
  let r2_arr = multisets.r2 in
  let r3_arr = multisets.r3 in
  let mult_arr = multisets.mult in
  let base_slot_arr = multisets.base_slot in
  let s4_arr = multisets.s4 in
  let s2_arr = multisets.s2 in
  for d = 0 to num_drivers - 1 do
    for b = 0 to num_base do
      Array.fill p_base.(b) 0 num_masks 0.0
    done;
    for a = 0 to num_additions - 1 do
      Array.fill p_add.(a) 0 num_masks 0.0
    done;
    let rp = row_prob.(d) in
    for i = 0 to multisets.count - 1 do
      let p =
        mult_arr.(i)
        *. rp.(r0_arr.(i))
        *. rp.(r1_arr.(i))
        *. rp.(r2_arr.(i))
        *. rp.(r3_arr.(i))
      in
      kahan_accum mass_sum mass_comp d p;
      let s4 = s4_arr.(i) in
      let s2 = s2_arr.(i) in
      let base_allowed = full_mask lxor (s4 lor s2) in
      let pb = p_base.(base_slot_arr.(i)) in
      pb.(base_allowed) <- pb.(base_allowed) +. p;
      let rem4 = ref s4 in
      while !rem4 <> 0 do
        let low = !rem4 land - !rem4 in
        let a = ctz_pow2.(low) in
        let allowed = full_mask lxor (s4 land (low - 1)) in
        let pa = p_add.(a) in
        pa.(allowed) <- pa.(allowed) +. p;
        rem4 := !rem4 lxor low
      done;
      let rem2 = ref s2 in
      while !rem2 <> 0 do
        let low = !rem2 land - !rem2 in
        let a = ctz_pow2.(low) in
        let allowed = full_mask lxor (s4 lor (s2 land (low - 1))) in
        let pa = p_add.(a) in
        pa.(allowed) <- pa.(allowed) +. p;
        rem2 := !rem2 lxor low
      done
    done;
    for b = 0 to num_base do
      superset_sos_inplace p_base.(b)
    done;
    for a = 0 to num_additions - 1 do
      superset_sos_inplace p_add.(a)
    done;
    let u_d = u_table.(d) in
    for sub_idx = 0 to num_subsets - 1 do
      let m = subset_masks.(sub_idx) in
      let prob_sum = ref p_base.(0).(m) in
      let val_sum = ref 0.0 in
      for b = 0 to num_base - 1 do
        let pb = p_base.(b + 1).(m) in
        prob_sum := !prob_sum +. pb;
        val_sum := !val_sum +. (pb *. u_d.(b))
      done;
      let rem = ref m in
      while !rem <> 0 do
        let low = !rem land - !rem in
        let a = ctz_pow2.(low) in
        let pa = p_add.(a).(m) in
        prob_sum := !prob_sum +. pa;
        val_sum := !val_sum +. (pa *. u_d.(num_base + a));
        rem := !rem lxor low
      done;
      let err = abs_float (!prob_sum -. 1.0) in
      if err > !max_part_err then max_part_err := err;
      v.(sub_idx).(d) <- !val_sum
    done
  done;
  Array.iteri
    (fun d m ->
       if abs_float (m -. 1.0) > 1e-12
       then failwith (Printf.sprintf "driver %d mass %.16f <> 1.0" d m))
    mass_sum;
  if !max_part_err > 1e-12
  then failwith (Printf.sprintf "subset partition error %.16e > 1e-12" !max_part_err);
  v, mass_sum, !max_part_err
;;

(* Direct multiset verification for a single subset (no SOS DP), used in --test. *)
let direct_v_for_subset sub =
  let v_sum = Array.make num_drivers 0.0 in
  let v_comp = Array.make num_drivers 0.0 in
  let scores = Array.make num_exprs 0 in
  for i = 0 to multisets.count - 1 do
    let r0 = multisets.r0.(i) in
    let r1 = multisets.r1.(i) in
    let r2 = multisets.r2.(i) in
    let r3 = multisets.r3.(i) in
    let mult = multisets.mult.(i) in
    for e = 0 to num_exprs - 1 do
      let rs = row_expr_score.(e) in
      scores.(e) <- rs.(r0) + rs.(r1) + rs.(r2) + rs.(r3)
    done;
    let pick = select_from_scores scores sub in
    for d = 0 to num_drivers - 1 do
      let rp = row_prob.(d) in
      let p = mult *. rp.(r0) *. rp.(r1) *. rp.(r2) *. rp.(r3) in
      kahan_accum v_sum v_comp d (p *. fresh_payoff d pick)
    done
  done;
  v_sum
;;

(* Driver priors over the 5 families:
   Base (4), Neg-Single (4), Neg-Pair (6), Majority (4), Noise (1). *)
let make_family_prior ~base ~neg_single ~neg_pair ~majority ~noise =
  let total = base +. neg_single +. neg_pair +. majority +. noise in
  assert (abs_float (total -. 1.0) < 1e-12);
  let p = Array.make num_drivers 0.0 in
  for i = 0 to 3 do
    p.(i) <- base /. 4.0
  done;
  for i = 4 to 7 do
    p.(i) <- neg_single /. 4.0
  done;
  for i = 8 to 13 do
    p.(i) <- neg_pair /. 6.0
  done;
  for i = 14 to 17 do
    p.(i) <- majority /. 4.0
  done;
  p.(noise_driver) <- noise;
  p
;;

let prior_uniform = Array.make num_drivers (1.0 /. float num_drivers)

(* Skewed training prior where negative pairs (10%) and 3-way majorities (5%)
   are rare compared to positive/negative singles and noise. *)
let prior_train_skew =
  make_family_prior ~base:0.30 ~neg_single:0.35 ~neg_pair:0.10 ~majority:0.05 ~noise:0.20
;;

(* Shifted test priors where rare-in-train families dominate at test time. *)
let prior_test_majority =
  make_family_prior ~base:0.05 ~neg_single:0.05 ~neg_pair:0.10 ~majority:0.70 ~noise:0.10
;;

let prior_test_negpair =
  make_family_prior ~base:0.05 ~neg_single:0.05 ~neg_pair:0.70 ~majority:0.10 ~noise:0.10
;;

let prior_test_hard_mix =
  make_family_prior ~base:0.05 ~neg_single:0.05 ~neg_pair:0.40 ~majority:0.40 ~noise:0.10
;;

let scores_of_table rows =
  let counts = Array.make num_rows 0 in
  Array.iter (fun r -> counts.(r) <- counts.(r) + 1) rows;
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

(* Exact Bayes posterior p(d | D) under an arbitrary driver prior. *)
let posterior_of_scores ~prior m scores =
  let log_post = Array.make num_drivers neg_infinity in
  let log_match = log match_prob in
  let log_mismatch = log mismatch_prob in
  for e = 0 to num_exprs - 1 do
    let s = scores.(e) in
    if s < -m || s > m || (m + s) land 1 <> 0
    then failwith (Printf.sprintf "invalid score %d for m=%d" s m);
    if prior.(e) > 0.0
    then (
      let w = (m + s) / 2 in
      log_post.(e)
      <- log prior.(e) +. (float w *. log_match) +. (float (m - w) *. log_mismatch))
  done;
  if prior.(noise_driver) > 0.0
  then log_post.(noise_driver) <- log prior.(noise_driver) +. (float m *. log 0.5);
  let max_lp = Array.fold_left Float.max neg_infinity log_post in
  let weights =
    Array.map (fun lp -> if lp = neg_infinity then 0.0 else exp (lp -. max_lp)) log_post
  in
  let total = Array.fold_left ( +. ) 0.0 weights in
  Array.map (fun w -> w /. total) weights
;;

let utilities_for_budget k posterior =
  let n = budget_count k in
  let out = Array.make n 0.0 in
  let p0 = posterior.(0)
  and p1 = posterior.(1)
  and p2 = posterior.(2)
  and p3 = posterior.(3)
  and p4 = posterior.(4)
  and p5 = posterior.(5)
  and p6 = posterior.(6)
  and p7 = posterior.(7)
  and p8 = posterior.(8)
  and p9 = posterior.(9)
  and p10 = posterior.(10)
  and p11 = posterior.(11)
  and p12 = posterior.(12)
  and p13 = posterior.(13)
  and p14 = posterior.(14)
  and p15 = posterior.(15)
  and p16 = posterior.(16)
  and p17 = posterior.(17)
  and p18 = posterior.(18) in
  for i = 0 to n - 1 do
    let v = v_matrix.(i) in
    out.(i)
    <- (p0 *. v.(0))
       +. (p1 *. v.(1))
       +. (p2 *. v.(2))
       +. (p3 *. v.(3))
       +. (p4 *. v.(4))
       +. (p5 *. v.(5))
       +. (p6 *. v.(6))
       +. (p7 *. v.(7))
       +. (p8 *. v.(8))
       +. (p9 *. v.(9))
       +. (p10 *. v.(10))
       +. (p11 *. v.(11))
       +. (p12 *. v.(12))
       +. (p13 *. v.(13))
       +. (p14 *. v.(14))
       +. (p15 *. v.(15))
       +. (p16 *. v.(16))
       +. (p17 *. v.(17))
       +. (p18 *. v.(18))
  done;
  out
;;

(* Policy 1: Exact Bayes Optimum over all subsets of size <= k. *)
let policy_exact_u k u_all =
  let n = budget_count k in
  let best_idx = ref 0 in
  let best_u = ref u_all.(0) in
  for i = 1 to n - 1 do
    let u = u_all.(i) in
    if u > !best_u
    then (
      best_idx := i;
      best_u := u)
  done;
  !best_idx
;;

(* Policy 2: Greedy Addition (0 -> 1 -> ... -> k while strictly improving utility). *)
let policy_greedy_u k u_all =
  let rec step cur_mask cur_sz cur_u =
    if cur_sz >= k
    then mask_to_idx.(cur_mask)
    else (
      let best_mask = ref (-1) in
      let best_u = ref cur_u in
      for a = 0 to num_additions - 1 do
        let bit = 1 lsl a in
        if cur_mask land bit = 0
        then (
          let next_mask = cur_mask lor bit in
          let u = u_all.(mask_to_idx.(next_mask)) in
          if u > !best_u
          then (
            best_mask := next_mask;
            best_u := u))
      done;
      if !best_mask < 0
      then mask_to_idx.(cur_mask)
      else step !best_mask (cur_sz + 1) !best_u)
  in
  step 0 0 u_all.(0)
;;

(* Steepest-ascent 1-swap local search (direct neighbor enumeration, breaking
   ties by smallest canonical subset index to match linear scan order). *)
let local_search_1swap_u k u_all start_idx =
  let rec ascend cur_idx cur_u =
    let cur_mask = subset_masks.(cur_idx) in
    let cur_sz = popcount_tbl.(cur_mask) in
    let best_idx = ref cur_idx in
    let best_u = ref cur_u in
    let consider m =
      let idx = mask_to_idx.(m) in
      let u = u_all.(idx) in
      if u > !best_u || (u = !best_u && u > cur_u && idx < !best_idx)
      then (
        best_idx := idx;
        best_u := u)
    in
    (* Drops (size - 1) and 1-swaps (same size). *)
    let rem = ref cur_mask in
    while !rem <> 0 do
      let low = !rem land - !rem in
      let dropped = cur_mask lxor low in
      consider dropped;
      let avail = ref (full_mask lxor cur_mask) in
      while !avail <> 0 do
        let bit = !avail land - !avail in
        consider (dropped lor bit);
        avail := !avail lxor bit
      done;
      rem := !rem lxor low
    done;
    (* Adds (size + 1) when below budget k. *)
    if cur_sz < k
    then (
      let avail = ref (full_mask lxor cur_mask) in
      while !avail <> 0 do
        let bit = !avail land - !avail in
        consider (cur_mask lor bit);
        avail := !avail lxor bit
      done);
    if !best_idx = cur_idx then cur_idx else ascend !best_idx !best_u
  in
  ascend start_idx u_all.(start_idx)
;;

(* Steepest-ascent r-swap local search over all subsets of size <= k with
   |cur \ nbr| <= r and |nbr \ cur| <= r (covers drops, adds, and up to r swaps). *)
let local_search_u ~max_edit k u_all start_idx =
  let n = budget_count k in
  let rec ascend cur_idx cur_u =
    let cur_mask = subset_masks.(cur_idx) in
    let not_cur = full_mask lxor cur_mask in
    let best_idx = ref cur_idx in
    let best_u = ref cur_u in
    for i = 0 to n - 1 do
      if i <> cur_idx
      then (
        let m = subset_masks.(i) in
        let rem = popcount_tbl.(cur_mask land (full_mask lxor m)) in
        if rem <= max_edit
        then (
          let add = popcount_tbl.(m land not_cur) in
          if add <= max_edit
          then (
            let u = u_all.(i) in
            if u > !best_u
            then (
              best_idx := i;
              best_u := u))))
    done;
    if !best_idx = cur_idx then cur_idx else ascend !best_idx !best_u
  in
  ascend start_idx u_all.(start_idx)
;;

(* Policy 3: Greedy + 1-swap steepest ascent. *)
let policy_greedy_1swap_u k u_all =
  let start = policy_greedy_u k u_all in
  local_search_1swap_u k u_all start
;;

(* Policy 4: Greedy + 2-swap steepest ascent (seeded from Greedy + 1-swap,
   guaranteeing Exact >= Greedy+2-swap >= Greedy+1-swap >= Greedy). *)
let policy_greedy_2swap_u k u_all =
  let start = policy_greedy_1swap_u k u_all in
  local_search_u ~max_edit:2 k u_all start
;;

(* Policy 5 & 6: Beam Search of width B across depths 0..k, deduplicating
   expanded subsets and returning the best subset visited across all depths. *)
let policy_beam_u ~width k u_all =
  let best_idx = ref 0 in
  let best_u = ref u_all.(0) in
  let seen = Array.make num_masks 0 in
  let stamp = ref 0 in
  let rec expand depth beam =
    if depth >= k || beam = []
    then !best_idx
    else (
      incr stamp;
      let s = !stamp in
      let cands = ref [] in
      List.iter
        (fun cur_mask ->
           for a = 0 to num_additions - 1 do
             let bit = 1 lsl a in
             if cur_mask land bit = 0
             then (
               let m = cur_mask lor bit in
               if seen.(m) <> s
               then (
                 seen.(m) <- s;
                 let idx = mask_to_idx.(m) in
                 let u = u_all.(idx) in
                 cands := (idx, m, u) :: !cands))
           done)
        beam;
      let sorted =
        List.sort
          (fun (i1, _, u1) (i2, _, u2) ->
             let c = Float.compare u2 u1 in
             if c <> 0 then c else Int.compare i1 i2)
          !cands
      in
      let rec take n acc = function
        | _ when n <= 0 -> List.rev acc
        | [] -> List.rev acc
        | (idx, m, u) :: rest ->
          if u > !best_u
          then (
            best_idx := idx;
            best_u := u);
          take (n - 1) (m :: acc) rest
      in
      let next_beam = take width [] sorted in
      expand (depth + 1) next_beam)
  in
  expand 0 [ 0 ]
;;

let take_k k xs =
  let rec aux n acc = function
    | _ when n <= 0 -> List.rev acc
    | [] -> List.rev acc
    | x :: rest -> aux (n - 1) (x :: acc) rest
  in
  aux k [] xs
;;

let topk_by k key =
  let ranked =
    List.stable_sort (fun a b -> Float.compare (key b) (key a)) addition_indices
  in
  subset_index (List.sort Int.compare (take_k k ranked))
;;

(* Policy 7: Top-k additions by marginal posterior probability. *)
let policy_posterior_topk k posterior = topk_by k (fun e -> posterior.(e))

(* Policy 8: Top-k additions by discovery score. *)
let policy_screen_topk k scores = topk_by k (fun e -> float scores.(e))

(* Policy 9: Diverse Top-k additions by discovery score with |corr(i, j)| < 0.5
   (|corr_int| < 8 over 16 states), matching S4b's diversity rule. *)
let policy_diverse_topk k scores =
  let ranked =
    List.stable_sort (fun a b -> Int.compare scores.(b) scores.(a)) addition_indices
  in
  let rec pick chosen = function
    | _ when List.length chosen = k -> List.sort Int.compare chosen
    | [] -> failwith "not enough diverse additions"
    | i :: rest ->
      if List.for_all (fun j -> abs corr_int.(i).(j) < num_states / 2) chosen
      then pick (i :: chosen) rest
      else pick chosen rest
  in
  subset_index (pick [] ranked)
;;

let draw_driver rng prior =
  let u = Random.State.float rng 1.0 in
  let rec loop d acc =
    if d >= num_drivers - 1
    then num_drivers - 1
    else (
      let acc' = acc +. prior.(d) in
      if u < acc' then d else loop (d + 1) acc')
  in
  loop 0 0.0
;;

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

type eval_policy =
  { name : string
  ; choose :
      scores:int array
      -> post_true:float array
      -> u_true:float array
      -> post_plan:float array
      -> u_plan:float array
      -> int
  }

let uniform_policies k =
  [| { name = "Exact Bayes"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true ~post_plan:_ ~u_plan:_ ->
           policy_exact_u k u_true)
     }
   ; { name = "Greedy"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true ~post_plan:_ ~u_plan:_ ->
           policy_greedy_u k u_true)
     }
   ; { name = "Greedy + 1-swap"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true ~post_plan:_ ~u_plan:_ ->
           policy_greedy_1swap_u k u_true)
     }
   ; { name = "Greedy + 2-swap"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true ~post_plan:_ ~u_plan:_ ->
           policy_greedy_2swap_u k u_true)
     }
   ; { name = "Beam(B=4)"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true ~post_plan:_ ~u_plan:_ ->
           policy_beam_u ~width:4 k u_true)
     }
   ; { name = "Beam(B=8)"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true ~post_plan:_ ~u_plan:_ ->
           policy_beam_u ~width:8 k u_true)
     }
   ; { name = Printf.sprintf "Posterior Top-%d" k
     ; choose =
         (fun ~scores:_ ~post_true ~u_true:_ ~post_plan:_ ~u_plan:_ ->
           policy_posterior_topk k post_true)
     }
   ; { name = Printf.sprintf "Screen Top-%d" k
     ; choose =
         (fun ~scores ~post_true:_ ~u_true:_ ~post_plan:_ ~u_plan:_ ->
           policy_screen_topk k scores)
     }
   ; { name = Printf.sprintf "Diverse Top-%d" k
     ; choose =
         (fun ~scores ~post_true:_ ~u_true:_ ~post_plan:_ ~u_plan:_ ->
           policy_diverse_topk k scores)
     }
  |]
;;

let ood_policies k =
  [| { name = "Exact (true prior)"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true ~post_plan:_ ~u_plan:_ ->
           policy_exact_u k u_true)
     }
   ; { name = "Greedy+1-swap (true)"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true ~post_plan:_ ~u_plan:_ ->
           policy_greedy_1swap_u k u_true)
     }
   ; { name = "Greedy+2-swap (true)"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true ~post_plan:_ ~u_plan:_ ->
           policy_greedy_2swap_u k u_true)
     }
   ; { name = "Beam(B=8, true)"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true ~post_plan:_ ~u_plan:_ ->
           policy_beam_u ~width:8 k u_true)
     }
   ; { name = Printf.sprintf "Post Top-%d (true)" k
     ; choose =
         (fun ~scores:_ ~post_true ~u_true:_ ~post_plan:_ ~u_plan:_ ->
           policy_posterior_topk k post_true)
     }
   ; { name = "Exact (uniform)"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true:_ ~post_plan:_ ~u_plan ->
           policy_exact_u k u_plan)
     }
   ; { name = "Greedy+1-swap (unif)"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true:_ ~post_plan:_ ~u_plan ->
           policy_greedy_1swap_u k u_plan)
     }
   ; { name = "Exact (train skew)"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true:_ ~post_plan:_ ~u_plan ->
           policy_exact_u k u_plan)
     }
   ; { name = "Greedy (train skew)"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true:_ ~post_plan:_ ~u_plan ->
           policy_greedy_u k u_plan)
     }
   ; { name = "1-swap (train skew)"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true:_ ~post_plan:_ ~u_plan ->
           policy_greedy_1swap_u k u_plan)
     }
   ; { name = "2-swap (train skew)"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true:_ ~post_plan:_ ~u_plan ->
           policy_greedy_2swap_u k u_plan)
     }
   ; { name = "Beam(B=8, train)"
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true:_ ~post_plan:_ ~u_plan ->
           policy_beam_u ~width:8 k u_plan)
     }
   ; { name = Printf.sprintf "Post Top-%d (train)" k
     ; choose =
         (fun ~scores:_ ~post_true:_ ~u_true:_ ~post_plan ~u_plan:_ ->
           policy_posterior_topk k post_plan)
     }
   ; { name = Printf.sprintf "Screen Top-%d" k
     ; choose =
         (fun ~scores ~post_true:_ ~u_true:_ ~post_plan:_ ~u_plan:_ ->
           policy_screen_topk k scores)
     }
   ; { name = Printf.sprintf "Diverse Top-%d" k
     ; choose =
         (fun ~scores ~post_true:_ ~u_true:_ ~post_plan:_ ~u_plan:_ ->
           policy_diverse_topk k scores)
     }
  |]
;;

let evaluate_uniform label k batch =
  let n = Array.length batch in
  let pols = uniform_policies k in
  let np = Array.length pols in
  let sum_bayes = Array.make np 0.0 in
  let sum_regret = Array.make np 0.0 in
  let max_regret = Array.make np 0.0 in
  let subopt_count = Array.make np 0 in
  let sum_true = Array.make np 0.0 in
  Array.iter
    (fun (d, rows) ->
       let m = Array.length rows in
       let scores = scores_of_table rows in
       let post = posterior_of_scores ~prior:prior_uniform m scores in
       let u_all = utilities_for_budget k post in
       let exact_idx = policy_exact_u k u_all in
       let exact_u = u_all.(exact_idx) in
       for j = 0 to np - 1 do
         let idx =
           pols.(j).choose
             ~scores
             ~post_true:post
             ~u_true:u_all
             ~post_plan:post
             ~u_plan:u_all
         in
         let u = u_all.(idx) in
         let regret = exact_u -. u in
         sum_bayes.(j) <- sum_bayes.(j) +. u;
         sum_regret.(j) <- sum_regret.(j) +. regret;
         if regret > max_regret.(j) then max_regret.(j) <- regret;
         if regret > 1e-12 then subopt_count.(j) <- subopt_count.(j) + 1;
         sum_true.(j) <- sum_true.(j) +. v_matrix.(idx).(d)
       done)
    batch;
  Printf.printf "\n=== %s (k=%d, %d subsets, N=%d) ===\n" label k (budget_count k) n;
  Printf.printf
    "%-22s  %10s  %10s  %10s  %10s  %9s\n"
    "Policy"
    "MeanBayesU"
    "MeanRegret"
    "MaxRegret"
    "SuboptRate"
    "MeanTrueV";
  let fn = float n in
  for j = 0 to np - 1 do
    Printf.printf
      "%-22s  %10.6f  %10.6f  %10.6f  %9.4f%%  %9.6f\n"
      pols.(j).name
      (sum_bayes.(j) /. fn)
      (sum_regret.(j) /. fn)
      max_regret.(j)
      (100.0 *. float subopt_count.(j) /. fn)
      (sum_true.(j) /. fn)
  done
;;

let evaluate_ood label k ~test_prior ~train_prior batch =
  let n = Array.length batch in
  let pols = ood_policies k in
  let np = Array.length pols in
  let sum_bayes = Array.make np 0.0 in
  let sum_regret = Array.make np 0.0 in
  let max_regret = Array.make np 0.0 in
  let subopt_count = Array.make np 0 in
  let sum_true = Array.make np 0.0 in
  Array.iter
    (fun (d, rows) ->
       let m = Array.length rows in
       let scores = scores_of_table rows in
       let post_true = posterior_of_scores ~prior:test_prior m scores in
       let u_true = utilities_for_budget k post_true in
       let post_unif = posterior_of_scores ~prior:prior_uniform m scores in
       let u_unif = utilities_for_budget k post_unif in
       let post_train = posterior_of_scores ~prior:train_prior m scores in
       let u_train = utilities_for_budget k post_train in
       let exact_idx = policy_exact_u k u_true in
       let exact_u = u_true.(exact_idx) in
       for j = 0 to np - 1 do
         let post_plan, u_plan =
           if j = 5 || j = 6 then post_unif, u_unif else post_train, u_train
         in
         let idx = pols.(j).choose ~scores ~post_true ~u_true ~post_plan ~u_plan in
         let u = u_true.(idx) in
         let regret = exact_u -. u in
         sum_bayes.(j) <- sum_bayes.(j) +. u;
         sum_regret.(j) <- sum_regret.(j) +. regret;
         if regret > max_regret.(j) then max_regret.(j) <- regret;
         if regret > 1e-12 then subopt_count.(j) <- subopt_count.(j) + 1;
         sum_true.(j) <- sum_true.(j) +. v_matrix.(idx).(d)
       done)
    batch;
  Printf.printf "\n=== %s (k=%d, N=%d) ===\n" label k n;
  Printf.printf
    "%-22s  %10s  %10s  %10s  %10s  %9s\n"
    "Policy"
    "MeanBayesU"
    "MeanRegret"
    "MaxRegret"
    "SuboptRate"
    "MeanTrueV";
  let fn = float n in
  for j = 0 to np - 1 do
    Printf.printf
      "%-22s  %10.6f  %10.6f  %10.6f  %9.4f%%  %9.6f\n"
      pols.(j).name
      (sum_bayes.(j) /. fn)
      (sum_regret.(j) /. fn)
      max_regret.(j)
      (100.0 *. float subopt_count.(j) /. fn)
      (sum_true.(j) /. fn)
  done
;;

type counterexample =
  { label : string
  ; k : int
  ; m : int
  ; scores : int array
  ; posterior : float array
  ; exact_idx : int
  ; greedy_idx : int
  ; ls1_idx : int
  ; ls2_idx : int
  ; b4_idx : int
  ; b8_idx : int
  ; u_exact : float
  ; u_greedy : float
  ; u_ls1 : float
  ; u_ls2 : float
  ; u_b4 : float
  ; u_b8 : float
  }

let print_counterexample heading ce =
  Printf.printf "\n=== %s (%s, k=%d, m=%d) ===\n" heading ce.label ce.k ce.m;
  print_string "Scores:";
  for e = 0 to num_exprs - 1 do
    Printf.printf " %s=%d" grammar.(e).name ce.scores.(e)
  done;
  print_newline ();
  print_string "Top posterior:";
  let ranked_d =
    List.sort
      (fun a b -> Float.compare ce.posterior.(b) ce.posterior.(a))
      (List.init num_drivers Fun.id)
  in
  List.iter
    (fun d ->
       if ce.posterior.(d) >= 0.02
       then Printf.printf " %s=%.4f" (driver_name d) ce.posterior.(d))
    ranked_d;
  print_newline ();
  Printf.printf
    "Greedy         : %-40s  U=%.8f (regret=%.8f)\n"
    (subset_to_string subsets.(ce.greedy_idx))
    ce.u_greedy
    (ce.u_exact -. ce.u_greedy);
  Printf.printf
    "Greedy + 1-swap: %-40s  U=%.8f (regret=%.8f)\n"
    (subset_to_string subsets.(ce.ls1_idx))
    ce.u_ls1
    (ce.u_exact -. ce.u_ls1);
  Printf.printf
    "Greedy + 2-swap: %-40s  U=%.8f (regret=%.8f)\n"
    (subset_to_string subsets.(ce.ls2_idx))
    ce.u_ls2
    (ce.u_exact -. ce.u_ls2);
  Printf.printf
    "Beam(B=4)      : %-40s  U=%.8f (regret=%.8f)\n"
    (subset_to_string subsets.(ce.b4_idx))
    ce.u_b4
    (ce.u_exact -. ce.u_b4);
  Printf.printf
    "Beam(B=8)      : %-40s  U=%.8f (regret=%.8f)\n"
    (subset_to_string subsets.(ce.b8_idx))
    ce.u_b8
    (ce.u_exact -. ce.u_b8);
  Printf.printf
    "Exact Bayes    : %-40s  U=%.8f\n"
    (subset_to_string subsets.(ce.exact_idx))
    ce.u_exact
;;

type stream_stats =
  { greedy_fail : int array
  ; ls1_fail : int array
  ; ls2_fail : int array
  ; b4_fail : int array
  ; b8_fail : int array
  ; max_ls1_ce : counterexample option array
  ; max_ls2_ce : counterexample option array
  }

let search_stream ~seed ~prior ~m ~n_draws =
  let rng = Random.State.make [| seed |] in
  let greedy_fail = Array.make (max_budget + 1) 0 in
  let ls1_fail = Array.make (max_budget + 1) 0 in
  let ls2_fail = Array.make (max_budget + 1) 0 in
  let b4_fail = Array.make (max_budget + 1) 0 in
  let b8_fail = Array.make (max_budget + 1) 0 in
  let max_ls1_ce = Array.make (max_budget + 1) None in
  let max_ls2_ce = Array.make (max_budget + 1) None in
  for i = 0 to n_draws - 1 do
    let d = i mod num_drivers in
    let rows = draw_table rng d m in
    let scores = scores_of_table rows in
    let posterior = posterior_of_scores ~prior m scores in
    let u_all = utilities_for_budget max_budget posterior in
    for k = 2 to max_budget do
      let exact_idx = policy_exact_u k u_all in
      let greedy_idx = policy_greedy_u k u_all in
      let ls1_idx = policy_greedy_1swap_u k u_all in
      let ls2_idx = policy_greedy_2swap_u k u_all in
      let b4_idx = policy_beam_u ~width:4 k u_all in
      let b8_idx = policy_beam_u ~width:8 k u_all in
      let u_exact = u_all.(exact_idx) in
      let u_greedy = u_all.(greedy_idx) in
      let u_ls1 = u_all.(ls1_idx) in
      let u_ls2 = u_all.(ls2_idx) in
      let u_b4 = u_all.(b4_idx) in
      let u_b8 = u_all.(b8_idx) in
      if u_exact -. u_greedy > 1e-12 then greedy_fail.(k) <- greedy_fail.(k) + 1;
      if u_exact -. u_b4 > 1e-12 then b4_fail.(k) <- b4_fail.(k) + 1;
      if u_exact -. u_b8 > 1e-12 then b8_fail.(k) <- b8_fail.(k) + 1;
      let make_ce () =
        { label = Printf.sprintf "stream-%d(d=%s)" i (driver_name d)
        ; k
        ; m
        ; scores = Array.copy scores
        ; posterior
        ; exact_idx
        ; greedy_idx
        ; ls1_idx
        ; ls2_idx
        ; b4_idx
        ; b8_idx
        ; u_exact
        ; u_greedy
        ; u_ls1
        ; u_ls2
        ; u_b4
        ; u_b8
        }
      in
      if u_exact -. u_ls1 > 1e-12
      then (
        ls1_fail.(k) <- ls1_fail.(k) + 1;
        let gap = u_exact -. u_ls1 in
        match max_ls1_ce.(k) with
        | Some prev when prev.u_exact -. prev.u_ls1 >= gap -> ()
        | _ -> max_ls1_ce.(k) <- Some (make_ce ()));
      if u_exact -. u_ls2 > 1e-12
      then (
        ls2_fail.(k) <- ls2_fail.(k) + 1;
        let gap = u_exact -. u_ls2 in
        match max_ls2_ce.(k) with
        | Some prev when prev.u_exact -. prev.u_ls2 >= gap -> ()
        | _ -> max_ls2_ce.(k) <- Some (make_ce ()))
    done
  done;
  { greedy_fail; ls1_fail; ls2_fail; b4_fail; b8_fail; max_ls1_ce; max_ls2_ce }
;;

let run_tests () =
  (* 1. Dimension, multiset count, and mass conservation across all 32^4 draws. *)
  assert (num_exprs = 18);
  assert (num_drivers = 19);
  assert (budget_count 2 = 106);
  assert (budget_count 3 = 470);
  assert (budget_count 4 = 1471);
  assert (num_subsets = 1471);
  assert (multisets.count = 52_360);
  assert (abs_float (multisets.total_ordered -. 1_048_576.0) < 1e-9);
  Array.iteri
    (fun d m ->
       if abs_float (m -. 1.0) > 1e-12
       then failwith (Printf.sprintf "mass conservation failed for driver %d: %.16f" d m))
    driver_prob_mass;
  assert (max_partition_err < 1e-12);
  (* 2. Independent direct-enumeration check against SOS DP on representative subsets. *)
  let check_subsets =
    [ []; [ 4 ]; [ 8 ]; [ 14 ]; [ 4; 14 ]; [ 8; 13 ]; [ 4; 8; 14 ]; [ 5; 9; 15; 17 ] ]
  in
  List.iter
    (fun sub ->
       let idx = subset_index sub in
       let direct = direct_v_for_subset sub in
       for d = 0 to num_drivers - 1 do
         let diff = abs_float (v_matrix.(idx).(d) -. direct.(d)) in
         if diff > 1e-12
         then
           failwith
             (Printf.sprintf
                "SOS vs direct mismatch on %s driver %d: %.16e"
                (subset_to_string sub)
                d
                diff)
       done)
    check_subsets;
  (* Base tie-break ordering and negative-pair symmetry checks on V. *)
  assert (v_matrix.(0).(0) > v_matrix.(0).(1));
  assert (v_matrix.(0).(1) > v_matrix.(0).(2));
  assert (v_matrix.(0).(2) > v_matrix.(0).(3));
  for d = 8 to 12 do
    assert (
      abs_float
        (v_matrix.(subset_index [ d ]).(d) -. v_matrix.(subset_index [ d + 1 ]).(d + 1))
      < 1e-13)
  done;
  (* 3. Majority & orthogonality identities across all 16 states. *)
  let maj_triples = [ 14, (0, 1, 2); 15, (0, 1, 3); 16, (0, 2, 3); 17, (1, 2, 3) ] in
  for s = 0 to num_states - 1 do
    for e = 0 to num_exprs - 1 do
      assert (truth_table.(e).(s) = 1 || truth_table.(e).(s) = -1)
    done;
    List.iter
      (fun (m_idx, (i, j, k)) ->
         let xi = truth_table.(i).(s) in
         let xj = truth_table.(j).(s) in
         let xk = truth_table.(k).(s) in
         assert (2 * truth_table.(m_idx).(s) = xi + xj + xk - (xi * xj * xk)))
      maj_triples
  done;
  (* Orthogonality: distinct singles = 0, same-var opposite = -16, pairs pairwise = 0,
     single vs pair = 0, pair vs majority = 0, distinct majorities = +8. *)
  for i = 0 to 3 do
    assert (corr_int.(i).(i + 4) = -num_states);
    for j = 0 to 3 do
      if i <> j
      then (
        assert (corr_int.(i).(j) = 0);
        assert (corr_int.(i + 4).(j + 4) = 0);
        assert (corr_int.(i).(j + 4) = 0))
    done
  done;
  for p = 8 to 13 do
    for q = 8 to 13 do
      if p <> q then assert (corr_int.(p).(q) = 0)
    done;
    for s = 0 to 7 do
      assert (corr_int.(s).(p) = 0)
    done;
    for m = 14 to 17 do
      assert (corr_int.(p).(m) = 0)
    done
  done;
  for m1 = 14 to 17 do
    for m2 = 14 to 17 do
      if m1 <> m2 then assert (corr_int.(m1).(m2) = num_states / 2)
    done
  done;
  List.iter
    (fun (m_idx, (i, j, k)) ->
       for s = 0 to 3 do
         let expected = if s = i || s = j || s = k then num_states / 2 else 0 in
         assert (corr_int.(s).(m_idx) = expected);
         assert (corr_int.(s + 4).(m_idx) = -expected)
       done)
    maj_triples;
  (* 4. Ordering invariants Exact >= Greedy+2-swap >= Greedy+1-swap >= Greedy,
     k=2 exactness of 2-swap, diversity invariant, posterior sum, and determinism. *)
  let check_priors = [ prior_uniform; prior_train_skew; prior_test_majority ] in
  let rng1 = Random.State.make [| 20261214 |] in
  let rng2 = Random.State.make [| 20261214 |] in
  for i = 0 to 94 do
    let d = i mod num_drivers in
    let t1 = draw_table rng1 d 16 in
    let t2 = draw_table rng2 d 16 in
    assert (t1 = t2);
    let scores = scores_of_table t1 in
    for k = 2 to max_budget do
      let div_idx = policy_diverse_topk k scores in
      let div_sub = subsets.(div_idx) in
      assert (List.length div_sub = k);
      List.iter
        (fun a ->
           List.iter
             (fun b -> if a <> b then assert (abs corr_int.(a).(b) < num_states / 2))
             div_sub)
        div_sub
    done;
    List.iter
      (fun prior ->
         let post = posterior_of_scores ~prior 16 scores in
         let p_sum = Array.fold_left ( +. ) 0.0 post in
         assert (abs_float (p_sum -. 1.0) < 1e-12);
         let u_all = utilities_for_budget max_budget post in
         for k = 2 to max_budget do
           let ex = policy_exact_u k u_all in
           let gr = policy_greedy_u k u_all in
           let ls1 = policy_greedy_1swap_u k u_all in
           let ls2 = policy_greedy_2swap_u k u_all in
           assert (u_all.(ex) >= u_all.(ls2));
           assert (u_all.(ls2) >= u_all.(ls1));
           assert (u_all.(ls1) >= u_all.(gr));
           if k = 2 then assert (abs_float (u_all.(ex) -. u_all.(ls2)) < 1e-15);
           assert (policy_exact_u k u_all = ex);
           assert (policy_greedy_1swap_u k u_all = ls1);
           assert (local_search_u ~max_edit:1 k u_all gr = ls1);
           assert (policy_greedy_2swap_u k u_all = ls2)
         done)
      check_priors
  done;
  (* 5. Concrete counterexample verification:
     - Genuine 1-swap local optima strictly below Exact Bayes for k=2, 3, 4.
     - Genuine 2-swap local optimum strictly below Exact Bayes for k=4. *)
  let verify_local_opt ~max_edit k u_all idx =
    let cur_mask = subset_masks.(idx) in
    let not_cur = full_mask lxor cur_mask in
    let cur_u = u_all.(idx) in
    for i = 0 to budget_count k - 1 do
      let m = subset_masks.(i) in
      let rem = popcount_tbl.(cur_mask land (full_mask lxor m)) in
      let add = popcount_tbl.(m land not_cur) in
      if rem <= max_edit && add <= max_edit then assert (u_all.(i) <= cur_u)
    done
  in
  let ce_1swap =
    [ 2, 16, [| -2; -2; 4; 4; 2; 2; -4; -4; -2; -4; -4; 0; 0; -10; -2; -2; 2; 2 |]
    ; 3, 16, [| -4; -4; 0; -8; 4; 4; 0; 8; 0; -4; 0; -4; -4; 0; -6; -4; -8; -6 |]
    ; 4, 16, [| 0; 0; 0; 0; 0; 0; 0; 0; -2; -6; 2; 2; 2; 6; 0; 0; 0; 0 |]
    ]
  in
  List.iter
    (fun (k, m, scores) ->
       let post = posterior_of_scores ~prior:prior_uniform m scores in
       let u_all = utilities_for_budget k post in
       let ex = policy_exact_u k u_all in
       let ls1 = policy_greedy_1swap_u k u_all in
       assert (ex <> ls1);
       assert (u_all.(ex) -. u_all.(ls1) > 1e-5);
       verify_local_opt ~max_edit:1 k u_all ls1)
    ce_1swap;
  let ce_2swap_scores =
    [| 12; 2; 4; -2; -12; -2; -4; 2; -2; 4; 2; 6; 4; -6; 6; 6; 6; 2 |]
  in
  let post_2sw = posterior_of_scores ~prior:prior_uniform 16 ce_2swap_scores in
  let u_2sw = utilities_for_budget 4 post_2sw in
  let ex_2sw = policy_exact_u 4 u_2sw in
  let ls2_2sw = policy_greedy_2swap_u 4 u_2sw in
  assert (ex_2sw <> ls2_2sw);
  assert (u_2sw.(ex_2sw) -. u_2sw.(ls2_2sw) > 1e-5);
  verify_local_opt ~max_edit:2 4 u_2sw ls2_2sw;
  print_endline "exact-subset-ext tests passed"
;;

let run () =
  let seed = 20261214 in
  let m = 16 in
  let per_driver = 200 in
  let rng_unif = Random.State.make [| seed |] in
  let uniform_batch =
    Array.init (num_drivers * per_driver) (fun i ->
      let d = i / per_driver in
      d, draw_table rng_unif d m)
  in
  Printf.printf
    "Project F extended exact-subset solver: 4 signs (16 states), 4 Base, 14 Additions \
     (4 neg-singles, 6 neg-pairs, 4 3-way majorities), 19 drivers\n";
  Printf.printf
    "Subsets: k=2 -> %d, k=3 -> %d, k=4 -> %d; exact 32^4 = 1,048,576 selection draws \
     via %d multisets (max partition err = %.2e)\n"
    (budget_count 2)
    (budget_count 3)
    (budget_count 4)
    multisets.count
    max_partition_err;
  (* Part 1: Matched Uniform Prior across budgets k in {2, 3, 4}. *)
  for k = 2 to max_budget do
    evaluate_uniform "Matched Uniform Prior" k uniform_batch
  done;
  (* Part 2: Prior-shifted OOD test distributions (rare-in-train families dominate). *)
  let n_ood = 3800 in
  let draw_ood_batch ood_seed prior =
    let rng = Random.State.make [| ood_seed |] in
    Array.init n_ood (fun _ ->
      let d = draw_driver rng prior in
      d, draw_table rng d m)
  in
  let maj_batch = draw_ood_batch (seed + 101) prior_test_majority in
  let pair_batch = draw_ood_batch (seed + 202) prior_test_negpair in
  let mix_batch = draw_ood_batch (seed + 303) prior_test_hard_mix in
  for k = 2 to max_budget do
    evaluate_ood
      "OOD Shift: Majority-Dominated Test (70% Maj vs 5% Train)"
      k
      ~test_prior:prior_test_majority
      ~train_prior:prior_train_skew
      maj_batch
  done;
  evaluate_ood
    "OOD Shift: NegPair-Dominated Test (70% NegPair vs 10% Train)"
    4
    ~test_prior:prior_test_negpair
    ~train_prior:prior_train_skew
    pair_batch;
  evaluate_ood
    "OOD Shift: Hard-Mix Test (40% NegPair + 40% Maj vs 15% Train)"
    4
    ~test_prior:prior_test_hard_mix
    ~train_prior:prior_train_skew
    mix_batch;
  (* Part 3: Counterexample search for Greedy+1-swap and Greedy+2-swap. *)
  let n_stream = 25_000 in
  let stats =
    search_stream ~seed:(seed + 999) ~prior:prior_uniform ~m ~n_draws:n_stream
  in
  Printf.printf
    "\n=== Counterexample Search (Uniform prior, seed=%d, m=%d, N=%d) ===\n"
    (seed + 999)
    m
    n_stream;
  Printf.printf
    "%-4s  %12s  %12s  %12s  %12s  %12s\n"
    "k"
    "Greedy"
    "Greedy+1sw"
    "Greedy+2sw"
    "Beam(B=4)"
    "Beam(B=8)";
  let fmt_cnt c = Printf.sprintf "%d (%.3f%%)" c (100.0 *. float c /. float n_stream) in
  for k = 2 to max_budget do
    Printf.printf
      "k=%-2d  %12s  %12s  %12s  %12s  %12s\n"
      k
      (fmt_cnt stats.greedy_fail.(k))
      (fmt_cnt stats.ls1_fail.(k))
      (fmt_cnt stats.ls2_fail.(k))
      (fmt_cnt stats.b4_fail.(k))
      (fmt_cnt stats.b8_fail.(k))
  done;
  for k = 2 to max_budget do
    Option.iter
      (print_counterexample
         (Printf.sprintf "LARGEST-GAP GREEDY+1-SWAP COUNTEREXAMPLE (k=%d)" k))
      stats.max_ls1_ce.(k);
    Option.iter
      (print_counterexample
         (Printf.sprintf "LARGEST-GAP GREEDY+2-SWAP COUNTEREXAMPLE (k=%d)" k))
      stats.max_ls2_ce.(k)
  done
;;

let () =
  match Sys.argv with
  | [| _ |] -> run ()
  | [| _; "--test" |] -> run_tests ()
  | _ -> failwith "usage: exact-subset-ext [--test]"
;;

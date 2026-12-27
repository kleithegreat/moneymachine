(* Project F general exact-subset solver: n fair signs, configurable selection
   rows and addition families. Generalizes exact_subset.ml (3 signs) and
   exact_subset_ext.ml (4 signs); see wiki/research/learned-discovery/solver.md.

   Invariants:
   - Expressions are +/-1 truth tables over 2^n equally likely sign states;
     state bit i set means X_(i+1) = -1.
   - Row r encodes (state, y) as (state lsl 1) lor (1 if y = -1).
   - Drivers are the grammar expressions plus a final Noise driver. A driver
     copies its expression into y with probability copy_prob, else y is a fair
     coin, so P(y = f(x)) = match_prob.
   - The selector scores Base incumbents and the submitted additions on the
     hidden selection rows. Base wins ties against additions; within a group the
     earlier grammar index wins. Entry requires mean signed score > 0.20, i.e.
     5 * score_sum > sel_rows. Entering e pays copy_prob * corr(d, e) - entry_cost. *)

let copy_prob = 0.30
let match_prob = 0.5 +. (copy_prob /. 2.0)
let mismatch_prob = 1.0 -. match_prob
let entry_cost = 0.01

module IntTbl = Hashtbl.Make (Int)

type family =
  | Base
  | Neg_single
  | Neg_pair
  | Majority
  | Product3
  | Noise

let family_name = function
  | Base -> "base"
  | Neg_single -> "neg_single"
  | Neg_pair -> "neg_pair"
  | Majority -> "majority"
  | Product3 -> "product3"
  | Noise -> "noise"
;;

let family_of_name = function
  | "base" -> Base
  | "neg_single" -> Neg_single
  | "neg_pair" -> Neg_pair
  | "majority" -> Majority
  | "product3" -> Product3
  | "noise" -> Noise
  | s -> invalid_arg ("unknown family " ^ s)
;;

let addition_families = [ Neg_single; Neg_pair; Majority; Product3 ]

type expr =
  { name : string
  ; postfix : string list
  ; family : family
  ; table : int array
  }

type config =
  { signs : int
  ; sel_rows : int
  ; max_budget : int
  ; families : family list
  }

let default_families = [ Neg_single; Neg_pair; Majority ]

let rec combinations k xs =
  if k = 0
  then [ [] ]
  else (
    match xs with
    | [] -> []
    | x :: rest ->
      List.map (fun tail -> x :: tail) (combinations (k - 1) rest) @ combinations k rest)
;;

let sign_of_state state i = if state land (1 lsl i) = 0 then 1 else -1
let var i = Printf.sprintf "X%d" (i + 1)

(* Grammar order: Base +X_i, then each requested family in the canonical order
   Neg_single, Neg_pair, Majority, Product3, each lexicographic in sign indices.
   With families = default_families and signs = 3 or 4 this reproduces the
   expression order of exact_subset.ml and exact_subset_ext.ml. *)
let build_grammar cfg =
  let n = cfg.signs in
  let states = 1 lsl n in
  let mk name postfix family f =
    { name; postfix; family; table = Array.init states (fun s -> f (sign_of_state s)) }
  in
  let idx = List.init n Fun.id in
  let base = List.map (fun i -> mk ("+" ^ var i) [ var i ] Base (fun x -> x i)) idx in
  let family_exprs = function
    | Neg_single ->
      List.map (fun i -> mk ("-" ^ var i) [ var i; "NEG" ] Neg_single (fun x -> -x i)) idx
    | Neg_pair ->
      List.map
        (function
          | [ i; j ] ->
            mk
              (Printf.sprintf "-%s*%s" (var i) (var j))
              [ var i; var j; "MUL"; "NEG" ]
              Neg_pair
              (fun x -> -(x i * x j))
          | _ -> assert false)
        (combinations 2 idx)
    | Majority ->
      List.map
        (function
          | [ i; j; k ] ->
            mk
              (Printf.sprintf "M(%s,%s,%s)" (var i) (var j) (var k))
              [ var i; var j; var k; "MAJ3" ]
              Majority
              (fun x -> if x i + x j + x k > 0 then 1 else -1)
          | _ -> assert false)
        (combinations 3 idx)
    | Product3 ->
      List.map
        (function
          | [ i; j; k ] ->
            mk
              (Printf.sprintf "%s*%s*%s" (var i) (var j) (var k))
              [ var i; var j; "MUL"; var k; "MUL" ]
              Product3
              (fun x -> x i * x j * x k)
          | _ -> assert false)
        (combinations 3 idx)
    | Base | Noise -> invalid_arg "not an addition family"
  in
  let additions =
    List.concat_map
      (fun fam -> if List.mem fam cfg.families then family_exprs fam else [])
      addition_families
  in
  Array.of_list (base @ additions)
;;

type t =
  { cfg : config
  ; exprs : expr array
  ; num_states : int
  ; num_base : int
  ; num_additions : int
  ; num_exprs : int
  ; num_drivers : int
  ; noise : int
  ; corr_int : int array array
  ; u : float array array (* driver -> expression -> fresh payoff on entry *)
  ; subsets : int array (* addition masks ordered by size, then lexicographically *)
  ; budget_counts : int array (* number of subsets with size <= k *)
  ; mask_index : int IntTbl.t
  ; v : float array (* subset * num_drivers + driver *)
  ; multisets : int
  ; max_partition_err : float
  }

let subset_members t mask =
  List.filter (fun a -> mask land (1 lsl a) <> 0) (List.init t.num_additions Fun.id)
;;

let subset_exprs t mask = List.map (fun a -> t.num_base + a) (subset_members t mask)

let subset_to_string t mask =
  match subset_exprs t mask with
  | [] -> "{}"
  | es -> "{" ^ String.concat ", " (List.map (fun e -> t.exprs.(e).name) es) ^ "}"
;;

let driver_name t d = if d = t.noise then "Noise" else t.exprs.(d).name
let driver_family t d = if d = t.noise then Noise else t.exprs.(d).family
let driver_postfix t d = if d = t.noise then [ "STOP" ] else t.exprs.(d).postfix
let budget_count t k = t.budget_counts.(k)
let subset_index t mask = IntTbl.find t.mask_index mask
let row_state row = row lsr 1
let row_y row = if row land 1 = 0 then 1 else -1
let make_row state y = (state lsl 1) lor if y = 1 then 0 else 1

let popcount m =
  let rec go m acc = if m = 0 then acc else go (m land (m - 1)) (acc + 1) in
  go m 0
;;

(* Calls f on every submask of [mask] with popcount <= limit (including 0). *)
let iter_small_submasks mask limit f =
  let rec go rem acc size =
    if rem = 0
    then f acc size
    else (
      let low = rem land -rem in
      let rest = rem lxor low in
      go rest acc size;
      if size < limit then go rest (acc lor low) (size + 1))
  in
  go mask 0 0
;;

let log_factorial =
  let tbl = Array.make 64 0.0 in
  for i = 1 to 63 do
    tbl.(i) <- tbl.(i - 1) +. log (float i)
  done;
  tbl
;;

let create cfg =
  if cfg.signs < 2 || cfg.signs > 6 then invalid_arg "signs must be in 2..6";
  if cfg.sel_rows < 1 || cfg.sel_rows > 12 then invalid_arg "sel_rows must be in 1..12";
  let exprs = build_grammar cfg in
  let num_exprs = Array.length exprs in
  let num_base = cfg.signs in
  let num_additions = num_exprs - num_base in
  (* Outcome keys pack (forbidden mask, slot) into one int: 55 + 7 bits. *)
  if num_additions > 55 then invalid_arg "too many additions for an int key";
  if cfg.max_budget < 0 || cfg.max_budget > min 6 num_additions
  then invalid_arg "max_budget out of range";
  let num_states = 1 lsl cfg.signs in
  let num_rows = 2 * num_states in
  let num_drivers = num_exprs + 1 in
  let noise = num_exprs in
  (* Distinct truth tables guard against disguised duplicates. *)
  let seen = Hashtbl.create 97 in
  Array.iter
    (fun e ->
       if Hashtbl.mem seen e.table then failwith ("duplicate truth table: " ^ e.name);
       Hashtbl.add seen e.table ())
    exprs;
  let corr_int =
    Array.init num_exprs (fun d ->
      Array.init num_exprs (fun e ->
        let s = ref 0 in
        for st = 0 to num_states - 1 do
          s := !s + (exprs.(d).table.(st) * exprs.(e).table.(st))
        done;
        !s))
  in
  let u =
    Array.init num_drivers (fun d ->
      Array.init num_exprs (fun e ->
        if d = noise
        then -.entry_cost
        else (copy_prob *. float corr_int.(d).(e) /. float num_states) -. entry_cost))
  in
  (* Subsets of additions with size <= max_budget. *)
  let by_size =
    Array.init (cfg.max_budget + 1) (fun sz ->
      combinations sz (List.init num_additions Fun.id))
  in
  let budget_counts = Array.make (cfg.max_budget + 1) 0 in
  let running = ref 0 in
  Array.iteri
    (fun sz l ->
       running := !running + List.length l;
       budget_counts.(sz) <- !running)
    by_size;
  let subsets =
    Array.of_list
      (List.map
         (List.fold_left (fun acc a -> acc lor (1 lsl a)) 0)
         (List.concat (Array.to_list by_size)))
  in
  let num_subsets = Array.length subsets in
  let mask_index = IntTbl.create (2 * num_subsets) in
  Array.iteri (fun i m -> IntTbl.replace mask_index m i) subsets;
  (* Per-driver probability of a selection multiset depends only on that
     driver's score: mult * match^w * mismatch^(s-w) / 2^(n s), w = (s+score)/2. *)
  let s = cfg.sel_rows in
  let n = cfg.signs in
  let log_state = float (n * s) *. log 2.0 in
  let score_weight =
    Array.init
      ((2 * s) + 1)
      (fun i ->
         let sc = i - s in
         if (s + sc) land 1 <> 0
         then 0.0
         else (
           let w = (s + sc) / 2 in
           exp
             ((float w *. log match_prob)
              +. (float (s - w) *. log mismatch_prob)
              -. log_state)))
  in
  let noise_weight = exp (-.float ((n + 1) * s) *. log 2.0) in
  let row_score =
    Array.init num_rows (fun r ->
      let st = row_state r
      and y = row_y r in
      Array.init num_exprs (fun e -> y * exprs.(e).table.(st)))
  in
  (* Aggregate selection outcomes by (slot, forbidden additions). Slot 0 is a
     pass, 1..num_base a Base incumbent, num_base + 1 + a addition a; an
     addition outcome needs a in S and S disjoint from the forbidden set (the
     additions ranked ahead of it); a Base or pass outcome needs S disjoint
     from every addition that would beat the best incumbent. *)
  (* Kahan-compensated sums: n = 6 has ~1.2e7 multisets per driver. *)
  let outcomes = IntTbl.create 4096 in
  let add_outcome slot forbid p =
    let key = (forbid lsl 7) lor slot in
    let sum, comp =
      match IntTbl.find_opt outcomes key with
      | Some acc -> acc
      | None ->
        let acc = Array.make num_drivers 0.0, Array.make num_drivers 0.0 in
        IntTbl.add outcomes key acc;
        acc
    in
    for d = 0 to num_drivers - 1 do
      let y = p.(d) -. comp.(d) in
      let t = sum.(d) +. y in
      comp.(d) <- t -. sum.(d) -. y;
      sum.(d) <- t
    done
  in
  let scores = Array.make num_exprs 0 in
  let chosen = Array.make s 0 in
  let p = Array.make num_drivers 0.0 in
  let count = ref 0 in
  let total_mass = ref 0.0
  and mass_comp = ref 0.0 in
  let elig = Array.make num_additions 0 in
  let leaf () =
    incr count;
    (* Multinomial multiplicity s! / prod(run lengths)!. *)
    let lm = ref log_factorial.(s) in
    let run = ref 1 in
    for i = 1 to s - 1 do
      if chosen.(i) = chosen.(i - 1)
      then incr run
      else (
        lm := !lm -. log_factorial.(!run);
        run := 1)
    done;
    lm := !lm -. log_factorial.(!run);
    let mult = Float.round (exp !lm) in
    for d = 0 to num_exprs - 1 do
      p.(d) <- mult *. score_weight.(scores.(d) + s)
    done;
    p.(noise) <- mult *. noise_weight;
    (let y = p.(0) -. !mass_comp in
     let t = !total_mass +. y in
     mass_comp := t -. !total_mass -. y;
     total_mass := t);
    let best_b = ref 0 in
    for b = 1 to num_base - 1 do
      if scores.(b) > scores.(!best_b) then best_b := b
    done;
    let best = scores.(!best_b) in
    let base_slot = if 5 * best > s then !best_b + 1 else 0 in
    let ne = ref 0 in
    for a = 0 to num_additions - 1 do
      let sc = scores.(num_base + a) in
      if sc > best && 5 * sc > s
      then (
        elig.(!ne) <- a;
        incr ne)
    done;
    (* Rank eligible additions by score desc, grammar order asc (insertion sort). *)
    for i = 1 to !ne - 1 do
      let a = elig.(i) in
      let sa = scores.(num_base + a) in
      let j = ref (i - 1) in
      while !j >= 0 && scores.(num_base + elig.(!j)) < sa do
        elig.(!j + 1) <- elig.(!j);
        decr j
      done;
      elig.(!j + 1) <- a
    done;
    let forbid = ref 0 in
    for i = 0 to !ne - 1 do
      let a = elig.(i) in
      add_outcome (num_base + 1 + a) !forbid p;
      forbid := !forbid lor (1 lsl a)
    done;
    add_outcome base_slot !forbid p
  in
  let rec enum depth start =
    if depth = s
    then leaf ()
    else
      for r = start to num_rows - 1 do
        chosen.(depth) <- r;
        let rs = row_score.(r) in
        for e = 0 to num_exprs - 1 do
          scores.(e) <- scores.(e) + rs.(e)
        done;
        enum (depth + 1) r;
        for e = 0 to num_exprs - 1 do
          scores.(e) <- scores.(e) - rs.(e)
        done
      done
  in
  enum 0 0;
  (* Total mass is checked for driver 0 here and for every driver and subset
     by the partition check below. *)
  if abs_float (!total_mass -. 1.0) > 1e-12
  then failwith (Printf.sprintf "driver 0 mass %.17g <> 1" !total_mass);
  (* Truncated Moebius transform: V[S] = sum_{U subset S} H[U], where H gathers
     (-1)^|T| P(outcome) for T inside the outcome's forbidden set; addition
     outcomes are filed under T + {a}. Only |U| <= max_budget is needed. *)
  let k = cfg.max_budget in
  let h_val = Array.make (num_subsets * num_drivers) 0.0 in
  let h_prob = Array.make (num_subsets * num_drivers) 0.0 in
  IntTbl.iter
    (fun key (pv, _) ->
       let slot = key land 127
       and forbid = key lsr 7 in
       let extra, limit, payoff =
         if slot = 0
         then 0, k, None
         else if slot <= num_base
         then 0, k, Some (slot - 1)
         else (
           let a = slot - num_base - 1 in
           1 lsl a, k - 1, Some (num_base + a))
       in
       if limit >= 0
       then
         iter_small_submasks forbid limit (fun tmask size ->
           let sign = if size land 1 = 0 then 1.0 else -1.0 in
           let base = IntTbl.find mask_index (tmask lor extra) * num_drivers in
           for d = 0 to num_drivers - 1 do
             let q = sign *. pv.(d) in
             h_prob.(base + d) <- h_prob.(base + d) +. q;
             match payoff with
             | None -> ()
             | Some e -> h_val.(base + d) <- h_val.(base + d) +. (q *. u.(d).(e))
           done))
    outcomes;
  let v = Array.make (num_subsets * num_drivers) 0.0 in
  let max_err = ref 0.0 in
  let prob = Array.make num_drivers 0.0 in
  Array.iteri
    (fun si mask ->
       Array.fill prob 0 num_drivers 0.0;
       let vb = si * num_drivers in
       iter_small_submasks mask k (fun umask _ ->
         let hb = IntTbl.find mask_index umask * num_drivers in
         for d = 0 to num_drivers - 1 do
           v.(vb + d) <- v.(vb + d) +. h_val.(hb + d);
           prob.(d) <- prob.(d) +. h_prob.(hb + d)
         done);
       Array.iter
         (fun x ->
            let err = abs_float (x -. 1.0) in
            if err > !max_err then max_err := err)
         prob)
    subsets;
  if !max_err > 1e-11
  then failwith (Printf.sprintf "subset partition error %.3e > 1e-11" !max_err);
  { cfg
  ; exprs
  ; num_states
  ; num_base
  ; num_additions
  ; num_exprs
  ; num_drivers
  ; noise
  ; corr_int
  ; u
  ; subsets
  ; budget_counts
  ; mask_index
  ; v
  ; multisets = !count
  ; max_partition_err = !max_err
  }
;;

let v_entry t subset_idx d = t.v.((subset_idx * t.num_drivers) + d)

(* Reference selector on explicit scores, used by the brute-force checks. *)
let select_from_scores t scores additions =
  let best = ref 0 in
  for b = 1 to t.num_base - 1 do
    if scores.(b) > scores.(!best) then best := b
  done;
  List.iter (fun e -> if scores.(e) > scores.(!best) then best := e) additions;
  if 5 * scores.(!best) > t.cfg.sel_rows then Some !best else None
;;

(* Direct V over all ordered selection draws (exponential; tests only). *)
let brute_force_v t mask =
  let s = t.cfg.sel_rows in
  let num_rows = 2 * t.num_states in
  let additions = subset_exprs t mask in
  let out = Array.make t.num_drivers 0.0 in
  let comp = Array.make t.num_drivers 0.0 in
  let row_prob d r =
    let st = row_state r
    and y = row_y r in
    let base = 1.0 /. float t.num_states in
    if d = t.noise
    then base /. 2.0
    else if y = t.exprs.(d).table.(st)
    then base *. match_prob
    else base *. mismatch_prob
  in
  let rows = Array.make s 0 in
  let scores = Array.make t.num_exprs 0 in
  let rec go depth =
    if depth = s
    then (
      Array.fill scores 0 t.num_exprs 0;
      Array.iter
        (fun r ->
           let st = row_state r
           and y = row_y r in
           for e = 0 to t.num_exprs - 1 do
             scores.(e) <- scores.(e) + (y * t.exprs.(e).table.(st))
           done)
        rows;
      match select_from_scores t scores additions with
      | None -> ()
      | Some e ->
        for d = 0 to t.num_drivers - 1 do
          let pr = Array.fold_left (fun acc r -> acc *. row_prob d r) 1.0 rows in
          (* Kahan summation: up to 2^((n+1)s) ordered terms. *)
          let y = (pr *. t.u.(d).(e)) -. comp.(d) in
          let s = out.(d) +. y in
          comp.(d) <- s -. out.(d) -. y;
          out.(d) <- s
        done)
    else
      for r = 0 to num_rows - 1 do
        rows.(depth) <- r;
        go (depth + 1)
      done
  in
  go 0;
  out
;;

(* Discovery: m rows drawn from the driver law; scores are sufficient. *)
let scores_of_rows t rows =
  let scores = Array.make t.num_exprs 0 in
  Array.iter
    (fun r ->
       let st = row_state r
       and y = row_y r in
       for e = 0 to t.num_exprs - 1 do
         scores.(e) <- scores.(e) + (y * t.exprs.(e).table.(st))
       done)
    rows;
  scores
;;

let posterior t ~prior ~m scores =
  let lp = Array.make t.num_drivers neg_infinity in
  for e = 0 to t.num_exprs - 1 do
    let sc = scores.(e) in
    if sc < -m || sc > m || (m + sc) land 1 <> 0
    then invalid_arg (Printf.sprintf "invalid score %d for m=%d" sc m);
    if prior.(e) > 0.0
    then (
      let w = (m + sc) / 2 in
      lp.(e)
      <- log prior.(e)
         +. (float w *. log match_prob)
         +. (float (m - w) *. log mismatch_prob))
  done;
  if prior.(t.noise) > 0.0 then lp.(t.noise) <- log prior.(t.noise) +. (float m *. log 0.5);
  let mx = Array.fold_left Float.max neg_infinity lp in
  let w = Array.map (fun x -> if x = neg_infinity then 0.0 else exp (x -. mx)) lp in
  let z = Array.fold_left ( +. ) 0.0 w in
  Array.map (fun x -> x /. z) w
;;

(* Bayes utility of every subset with size <= k under a driver distribution. *)
let utilities t k post =
  let n = budget_count t k in
  Array.init n (fun i ->
    let base = i * t.num_drivers in
    let acc = ref 0.0 in
    for d = 0 to t.num_drivers - 1 do
      acc := !acc +. (post.(d) *. t.v.(base + d))
    done;
    !acc)
;;

type solution =
  { best : int (* subset index; ties go to the smaller canonical index *)
  ; best_u : float
  ; runner_up_u : float (* best utility among other subsets; neg_infinity if none *)
  ; ties : int (* other subsets within 1e-12 of the best *)
  }

let exact_of_utilities us =
  let best = ref 0 in
  for i = 1 to Array.length us - 1 do
    if us.(i) > us.(!best) then best := i
  done;
  let runner = ref neg_infinity in
  let ties = ref 0 in
  Array.iteri
    (fun i x ->
       if i <> !best
       then (
         if x > !runner then runner := x;
         if us.(!best) -. x <= 1e-12 then incr ties))
    us;
  { best = !best; best_u = us.(!best); runner_up_u = !runner; ties = !ties }
;;

let solve t k post = exact_of_utilities (utilities t k post)

(* Greedy addition while strictly improving, then optional steepest 1-swap ascent
   over drops, adds and single swaps. Heuristic baselines, not certified. *)
let greedy t k us =
  let rec step mask size cur =
    if size >= k
    then mask
    else (
      let best = ref (-1)
      and best_u = ref cur in
      for a = 0 to t.num_additions - 1 do
        let bit = 1 lsl a in
        if mask land bit = 0
        then (
          let x = us.(subset_index t (mask lor bit)) in
          if x > !best_u
          then (
            best := mask lor bit;
            best_u := x))
      done;
      if !best < 0 then mask else step !best (size + 1) !best_u)
  in
  subset_index t (step 0 0 us.(0))
;;

let greedy_1swap t k us =
  let full = (1 lsl t.num_additions) - 1 in
  let rec ascend idx =
    let mask = t.subsets.(idx) in
    let cur = us.(idx) in
    let best = ref idx
    and best_u = ref cur in
    let consider m =
      let j = subset_index t m in
      if us.(j) > !best_u || (us.(j) = !best_u && us.(j) > cur && j < !best)
      then (
        best := j;
        best_u := us.(j))
    in
    let rem = ref mask in
    while !rem <> 0 do
      let low = !rem land - !rem in
      let dropped = mask lxor low in
      consider dropped;
      let avail = ref (full lxor mask) in
      while !avail <> 0 do
        let bit = !avail land - !avail in
        consider (dropped lor bit);
        avail := !avail lxor bit
      done;
      rem := !rem lxor low
    done;
    if popcount mask < k
    then (
      let avail = ref (full lxor mask) in
      while !avail <> 0 do
        let bit = !avail land - !avail in
        consider (mask lor bit);
        avail := !avail lxor bit
      done);
    if !best = idx then idx else ascend !best
  in
  ascend (greedy t k us)
;;

let topk_by t k key =
  let ranked =
    List.stable_sort
      (fun a b -> Float.compare (key b) (key a))
      (List.init t.num_additions Fun.id)
  in
  let rec take n acc = function
    | x :: rest when n > 0 -> take (n - 1) (acc lor (1 lsl x)) rest
    | _ -> acc
  in
  subset_index t (take k 0 ranked)
;;

let screen_topk t k scores = topk_by t k (fun a -> float scores.(t.num_base + a))
let posterior_topk t k post = topk_by t k (fun a -> post.(t.num_base + a))

(* Family-weighted driver prior; weights of families absent from the grammar
   must be zero. Mass within a family is uniform. *)
let family_prior t weights =
  let w fam =
    try List.assoc fam weights with
    | Not_found -> 0.0
  in
  let size fam =
    if fam = Noise
    then 1
    else Array.fold_left (fun acc e -> if e.family = fam then acc + 1 else acc) 0 t.exprs
  in
  List.iter
    (fun (fam, x) ->
       if x < 0.0 then invalid_arg "negative prior weight";
       if x > 0.0 && size fam = 0
       then invalid_arg ("prior weight on absent family " ^ family_name fam))
    weights;
  let total = List.fold_left (fun acc (_, x) -> acc +. x) 0.0 weights in
  if total <= 0.0 then invalid_arg "prior has no mass";
  Array.init t.num_drivers (fun d ->
    let fam = driver_family t d in
    w fam /. total /. float (size fam))
;;

let uniform_prior t = Array.make t.num_drivers (1.0 /. float t.num_drivers)

(* Zero the given drivers and renormalize (composition withholding). *)
let withhold prior drivers =
  let p = Array.copy prior in
  List.iter (fun d -> p.(d) <- 0.0) drivers;
  let z = Array.fold_left ( +. ) 0.0 p in
  if z <= 0.0 then invalid_arg "withholding removed all prior mass";
  Array.map (fun x -> x /. z) p
;;

(* discovery-gen: synthetic Project F training tasks with exact set-level
   targets. Each task is a raw discovery table drawn from a planted driver (or
   a null), the driver as a postfix formula with STOP for nulls, and the exact
   Bayes-optimal submission set from Exact_subset_gen under a disclosed prior.
   See wiki/research/learned-discovery/generator.md.

   Invariants:
   - Task i of (split, seed) depends only on (split, seed, i): streams are
     prefix-stable and splits never share a stream.
   - Withheld drivers have zero prior mass in train and tune splits.
   - The confirm split takes no default seed (seed custody); headers record a
     SHA-256 of the seed instead of the seed itself for confirm.
   - Hidden selection rows are emitted only on request and under their own key,
     so a trainer can keep them away from model inputs. *)

module G = Exact_subset_gen

type split =
  | Train
  | Tune
  | Confirm

let split_name = function
  | Train -> "train"
  | Tune -> "tune"
  | Confirm -> "confirm"
;;

let split_of_name = function
  | "train" -> Train
  | "tune" -> Tune
  | "confirm" -> Confirm
  | s -> invalid_arg ("unknown split " ^ s)
;;

let split_salt = function
  | Train -> 0x7472L
  | Tune -> 0x7475L
  | Confirm -> 0x636fL
;;

(* splitmix64: fixed-width, platform-independent stream. *)
let mix64 z =
  let z =
    Int64.mul (Int64.logxor z (Int64.shift_right_logical z 30)) 0xBF58476D1CE4E5B9L
  in
  let z =
    Int64.mul (Int64.logxor z (Int64.shift_right_logical z 27)) 0x94D049BB133111EBL
  in
  Int64.logxor z (Int64.shift_right_logical z 31)
;;

let golden = 0x9E3779B97F4A7C15L

let task_stream split seed index =
  let s =
    ref
      (mix64
         (Int64.add
            (mix64
               (Int64.add
                  (mix64 (Int64.of_int seed))
                  (Int64.mul golden (split_salt split))))
            (Int64.of_int index)))
  in
  fun () ->
    s := Int64.add !s golden;
    mix64 !s
;;

(* A salted sibling of [task_stream] for draws that must not perturb the base
   task (augmentations, other grammars). Salt 0 is reserved for task_stream. *)
let derived_stream salt split seed index =
  if salt = 0L then invalid_arg "salt 0 is task_stream";
  let s =
    ref
      (mix64
         (Int64.logxor
            salt
            (mix64
               (Int64.add
                  (mix64
                     (Int64.add
                        (mix64 (Int64.of_int seed))
                        (Int64.mul golden (split_salt split))))
                  (Int64.of_int index)))))
  in
  fun () ->
    s := Int64.add !s golden;
    mix64 !s
;;

let augment_salt j = Int64.add 0x6175670000L (Int64.of_int j)
let compositional_salt = 0x636f6d70L

let uniform next =
  Int64.to_float (Int64.shift_right_logical (next ()) 11) /. 9007199254740992.0
;;

let int_below next n = min (n - 1) (int_of_float (uniform next *. float n))

(* Fisher-Yates over 0..n-1. *)
let shuffle next n =
  let a = Array.init n Fun.id in
  for i = n - 1 downto 1 do
    let j = int_below next (i + 1) in
    let x = a.(i) in
    a.(i) <- a.(j);
    a.(j) <- x
  done;
  a
;;

let draw_index next weights =
  let x = uniform next in
  let n = Array.length weights in
  let rec go i acc =
    if i = n - 1
    then i
    else if x < acc +. weights.(i)
    then i
    else go (i + 1) (acc +. weights.(i))
  in
  (* Never land on a zero-mass tail entry through rounding. *)
  let rec back i = if weights.(i) > 0.0 || i = 0 then i else back (i - 1) in
  back (go 0 0.0)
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

let max_eval_signs = 16

let var_index signs tok =
  if String.length tok >= 2 && tok.[0] = 'X'
  then (
    match int_of_string_opt (String.sub tok 1 (String.length tok - 1)) with
    | Some i when i >= 1 && i <= signs && tok = Printf.sprintf "X%d" i -> Some (i - 1)
    | _ -> None)
  else None
;;

(* Postfix evaluation over truth tables on 2^signs states (the state encoding
   of Exact_subset_gen); rejects malformed sequences. *)
let eval_postfix_signs signs tokens =
  if signs < 1 || signs > max_eval_signs then invalid_arg "signs out of range";
  let n = 1 lsl signs in
  let var_index = var_index signs in
  let rec go stack = function
    | [] ->
      (match stack with
       | [ x ] -> Ok x
       | _ -> Error "postfix leaves other than one value")
    | tok :: rest ->
      (match var_index tok, tok, stack with
       | Some i, _, _ -> go (Array.init n (fun s -> G.sign_of_state s i) :: stack) rest
       | None, "NEG", a :: st -> go (Array.map (fun x -> -x) a :: st) rest
       | None, "MUL", b :: a :: st -> go (Array.map2 ( * ) a b :: st) rest
       | None, "MAJ3", c :: b :: a :: st ->
         go
           (Array.init n (fun s -> if a.(s) + b.(s) + c.(s) > 0 then 1 else -1) :: st)
           rest
       | None, ("NEG" | "MUL" | "MAJ3"), _ -> Error ("stack underflow at " ^ tok)
       | None, _, _ -> Error ("unknown token " ^ tok))
  in
  if tokens = [ "STOP" ] then Error "STOP is not a formula" else go [] tokens
;;

let eval_postfix (t : G.t) tokens = eval_postfix_signs t.cfg.signs tokens
let count_leaves signs tokens = List.length (List.filter_map (var_index signs) tokens)

(* Truth tables are compared by this key (one character per state). *)
let table_key tbl =
  String.init (Array.length tbl) (fun s -> if tbl.(s) = 1 then '1' else '0')
;;

(* ---- Column and row permutation augmentation ----

   Relabeling columns maps the grammar onto itself, but the selector breaks
   score ties by grammar order (Base first, then canonical index), so the
   relabeled task under the canonical order is not the same task. The semantic
   tie rule keeps the original order: an augmented task is evaluated with
   [tie_rank], where each relabeled expression keeps the canonical index of its
   preimage. Under that rule the augmented task is isomorphic to the original,
   so every subset keeps its utility and the target set is the image of the
   original one (subset ties included). Row order never matters: scores are
   sufficient statistics. *)

(* perm.(i) = j sends old X_(i+1) to new X_(j+1). *)
let permute_state perm st =
  let r = ref 0 in
  Array.iteri (fun i j -> if st land (1 lsl i) <> 0 then r := !r lor (1 lsl j)) perm;
  !r
;;

let is_permutation perm =
  let n = Array.length perm in
  let seen = Array.make n false in
  Array.for_all
    (fun j ->
       if j < 0 || j >= n || seen.(j)
       then false
       else (
         seen.(j) <- true;
         true))
    perm
;;

type relabel =
  { perm : int array
  ; expr_perm : int array (* old expression -> relabeled expression *)
  ; tie_rank : int array (* relabeled expression -> canonical index of its preimage *)
  }

let relabel (t : G.t) perm =
  if Array.length perm <> t.cfg.signs || not (is_permutation perm)
  then invalid_arg "bad column permutation";
  let index = Hashtbl.create 97 in
  Array.iteri (fun e (x : G.expr) -> Hashtbl.replace index (table_key x.table) e) t.exprs;
  let expr_perm =
    Array.map
      (fun (x : G.expr) ->
         let tbl = Array.make t.num_states 0 in
         Array.iteri (fun st v -> tbl.(permute_state perm st) <- v) x.table;
         match Hashtbl.find_opt index (table_key tbl) with
         | Some e -> e
         | None -> invalid_arg ("grammar not closed under relabeling: " ^ x.name))
      t.exprs
  in
  (* Base maps to Base, so Base still wins ties against additions. *)
  Array.iteri
    (fun e e' ->
       if e < t.num_base <> (e' < t.num_base)
       then invalid_arg "relabeling mixes Base and additions")
    expr_perm;
  let tie_rank = Array.make t.num_exprs 0 in
  Array.iteri (fun e e' -> tie_rank.(e') <- e) expr_perm;
  { perm; expr_perm; tie_rank }
;;

let relabel_driver (t : G.t) r d = if d = t.noise then d else r.expr_perm.(d)

let relabel_mask (t : G.t) r mask =
  List.fold_left
    (fun acc a -> acc lor (1 lsl (r.expr_perm.(t.num_base + a) - t.num_base)))
    0
    (G.subset_members t mask)
;;

let relabel_row r row = G.make_row (permute_state r.perm (G.row_state row)) (G.row_y row)

(* Expression names in tie priority order under the semantic rule. *)
let tie_order (t : G.t) r =
  List.init t.num_exprs (fun rank -> t.exprs.(r.expr_perm.(rank)).name)
;;

(* Augmented targets transfer only if the prior is relabeling-invariant. The
   transpositions (0 i) generate every column permutation. *)
let prior_invariant (t : G.t) prior =
  List.for_all
    (fun i ->
       let perm = Array.init t.cfg.signs Fun.id in
       perm.(0) <- i;
       perm.(i) <- 0;
       let r = relabel t perm in
       List.for_all
         (fun d -> prior.(relabel_driver t r d) = prior.(d))
         (List.init t.num_drivers Fun.id))
    (List.init (t.cfg.signs - 1) (fun i -> i + 1))
;;

let presets =
  G.
    [ ( "train-skew"
      , [ Base, 0.30; Neg_single, 0.35; Neg_pair, 0.10; Majority, 0.05; Noise, 0.20 ] )
    ; ( "test-majority"
      , [ Base, 0.05; Neg_single, 0.05; Neg_pair, 0.10; Majority, 0.70; Noise, 0.10 ] )
    ; ( "test-negpair"
      , [ Base, 0.05; Neg_single, 0.05; Neg_pair, 0.70; Majority, 0.10; Noise, 0.10 ] )
    ; ( "hard-mix"
      , [ Base, 0.05; Neg_single, 0.05; Neg_pair, 0.40; Majority, 0.40; Noise, 0.10 ] )
    ]
;;

(* "uniform" (over drivers), a preset name, or "family=weight,...". *)
let prior_of_spec t spec =
  if spec = "uniform"
  then G.uniform_prior t
  else (
    match List.assoc_opt spec presets with
    | Some w -> G.family_prior t w
    | None ->
      let parse item =
        match String.split_on_char '=' item with
        | [ fam; w ] -> G.family_of_name fam, float_of_string w
        | _ -> invalid_arg ("bad prior item " ^ item)
      in
      G.family_prior t (List.map parse (String.split_on_char ',' spec)))
;;

(* Comma-separated family names or expression names. *)
let drivers_of_withhold (t : G.t) spec =
  if spec = ""
  then []
  else
    List.concat_map
      (fun item ->
         let by_family =
           match G.family_of_name item with
           | fam ->
             List.filter
               (fun d -> G.driver_family t d = fam)
               (List.init t.num_drivers Fun.id)
           | exception Invalid_argument _ -> []
         in
         if by_family <> []
         then by_family
         else (
           match
             List.find_opt
               (fun d -> G.driver_name t d = item)
               (List.init t.num_drivers Fun.id)
           with
           | Some d -> [ d ]
           | None -> invalid_arg ("unknown withheld driver or family " ^ item)))
      (String.split_on_char ',' spec)
;;

type params =
  { split : split
  ; seed : int
  ; count : int
  ; m : int
  ; k : int
  ; prior_spec : string
  ; target_prior_spec : string option (* None: targets use the generating prior *)
  ; withhold_spec : string
  ; selection : bool
  ; augment : int (* relabeled copies per task; 0 keeps the format-1 output *)
  }

let row_json (t : G.t) r =
  let st = G.row_state r in
  `List
    (List.init t.cfg.signs (fun i -> `Int (G.sign_of_state st i)) @ [ `Int (G.row_y r) ])
;;

let strings l = `List (List.map (fun s -> `String s) l)
let sha256_hex s = Digestif.SHA256.(to_hex (digest_string s))

let v_digest (t : G.t) =
  let b = Buffer.create (Array.length t.v * 24) in
  Array.iter (fun x -> Buffer.add_string b (Printf.sprintf "%h\n" x)) t.v;
  sha256_hex (Buffer.contents b)
;;

type dataset =
  { header : Yojson.Safe.t
  ; tasks : Yojson.Safe.t list
  ; footer : Yojson.Safe.t
  ; drivers : int list (* planted driver per task, for tests *)
  }

let generate (t : G.t) p =
  if p.k > t.cfg.max_budget then invalid_arg "k exceeds the solver's max budget";
  let withheld = drivers_of_withhold t p.withhold_spec in
  let base_prior = prior_of_spec t p.prior_spec in
  let gen_prior =
    match p.split with
    | Train | Tune -> if withheld = [] then base_prior else G.withhold base_prior withheld
    | Confirm -> base_prior
  in
  let target_prior =
    match p.target_prior_spec with
    | None -> gen_prior
    | Some s -> prior_of_spec t s
  in
  if p.augment < 0 then invalid_arg "augment must be >= 0";
  if p.augment > 0 && not (prior_invariant t gen_prior && prior_invariant t target_prior)
  then
    invalid_arg
      "augmentation needs a relabeling-invariant prior (withhold families, not names)";
  let columns = List.init t.cfg.signs G.var in
  let relabel_driver_inv relabeled d =
    match relabeled with
    | None -> d
    | Some (r, _, _) -> if d = t.noise then d else r.tie_rank.(d)
  in
  (* One task record; [relabeled] is the augmentation block, if any. *)
  let task_json ~id ~index ~relabeled rows sel d mask (sol : G.solution) =
    let set_exprs = G.subset_exprs t mask in
    let sel =
      match sel with
      | Some s -> [ "selection", `List (Array.to_list (Array.map (row_json t) s)) ]
      | None -> []
    in
    `Assoc
      ([ "kind", `String "task"
       ; "id", `String id
       ; "split", `String (split_name p.split)
       ; "index", `Int index
       ; "discovery", `List (Array.to_list (Array.map (row_json t) rows))
       ; ( "target"
         , `Assoc
             [ "driver", `String (G.driver_name t d)
             ; "family", `String (G.family_name (G.driver_family t d))
             ; "postfix", strings (G.driver_postfix t d)
             ; "null", `Bool (d = t.noise)
             ; "withheld", `Bool (List.mem d withheld)
             ] )
       ; ( "set_target"
         , `Assoc
             [ "exprs", strings (List.map (fun e -> t.exprs.(e).name) set_exprs)
             ; ( "postfix"
               , `List (List.map (fun e -> strings t.exprs.(e).postfix) set_exprs) )
             ; "bayes_utility", `Float sol.best_u
             ; "runner_up_utility", `Float sol.runner_up_u
             ; "margin", `Float (sol.best_u -. sol.runner_up_u)
             ; "ties", `Int sol.ties
             ] )
         (* Under the semantic tie rule V[r(S)][r(d)] = V[S][d]. *)
       ; "true_value", `Float (G.v_entry t sol.best (relabel_driver_inv relabeled d))
       ]
       @ sel
       @
       match relabeled with
       | None -> []
       | Some (r, of_id, row_perm) ->
         [ ( "augmentation"
           , `Assoc
               [ "of", `String of_id
               ; "column_perm", `List (Array.to_list (Array.map (fun j -> `Int j) r.perm))
               ; "row_perm", `List (Array.to_list (Array.map (fun j -> `Int j) row_perm))
               ; "tie_order", strings (tie_order t r)
               ] )
         ])
  in
  let tasks_and_drivers =
    List.init p.count (fun i ->
      let next = task_stream p.split p.seed i in
      let d = draw_index next gen_prior in
      let rows = draw_rows t next d p.m in
      let scores = G.scores_of_rows t rows in
      let post = G.posterior t ~prior:target_prior ~m:p.m scores in
      let sol = G.solve t p.k post in
      let mask = t.subsets.(sol.best) in
      let sel = if p.selection then Some (draw_rows t next d t.cfg.sel_rows) else None in
      let id = Printf.sprintf "%s-%06d" (split_name p.split) i in
      let task = task_json ~id ~index:i ~relabeled:None rows sel d mask sol in
      let augmented =
        List.init p.augment (fun j ->
          let j = j + 1 in
          let next = derived_stream (augment_salt j) p.split p.seed i in
          let r = relabel t (shuffle next t.cfg.signs) in
          let row_perm = shuffle next p.m in
          let sel_perm = shuffle next t.cfg.sel_rows in
          let rows' = Array.map (fun k -> relabel_row r rows.(k)) row_perm in
          let sel' =
            Option.map (Array.map (fun k -> relabel_row r k)) sel
            |> Option.map (fun s -> Array.map (fun k -> s.(k)) sel_perm)
          in
          task_json
            ~id:(Printf.sprintf "%s-a%02d" id j)
            ~index:i
            ~relabeled:(Some (r, id, row_perm))
            rows'
            sel'
            (relabel_driver t r d)
            (relabel_mask t r mask)
            sol)
      in
      task :: augmented, d)
  in
  let tasks = List.concat_map fst tasks_and_drivers in
  let lines = String.concat "\n" (List.map Yojson.Safe.to_string tasks) in
  let prior_json pr =
    `Assoc (List.init t.num_drivers (fun d -> G.driver_name t d, `Float pr.(d)))
  in
  let seed_fields =
    match p.split with
    | Confirm -> [ "seed_sha256", `String (sha256_hex (string_of_int p.seed)) ]
    | Train | Tune -> [ "seed", `Int p.seed ]
  in
  let header =
    `Assoc
      ([ "kind", `String "header"
       ; "generator", `String "discovery-gen"
       ; "format", `Int 1
       ; "split", `String (split_name p.split)
       ]
       @ seed_fields
       @ [ "columns", strings columns
         ; "signs", `Int t.cfg.signs
         ; "discovery_rows", `Int p.m
         ; "selection_rows", `Int t.cfg.sel_rows
         ; "budget", `Int p.k
         ; "families", strings (List.map G.family_name t.cfg.families)
         ; "copy_prob", `Float G.copy_prob
         ; "entry_cost", `Float G.entry_cost
         ; "entry_hurdle", `Float 0.20
         ; "prior_spec", `String p.prior_spec
         ; "generating_prior", prior_json gen_prior
         ; ( "target_prior_spec"
           , match p.target_prior_spec with
             | None -> `String "generating"
             | Some s -> `String s )
         ; "withheld", strings (List.map (G.driver_name t) withheld)
         ; "selection_hidden", `Bool p.selection
         ; "v_sha256", `String (v_digest t)
         ]
       @
       if p.augment = 0
       then []
       else
         [ "augment", `Int p.augment
         ; ( "augment_tie_rule"
           , `String
               "semantic: selector and subset ties break by augmentation.tie_order \
                (canonical index of the unrelabeled expression); Base still wins ties" )
         ])
  in
  let footer =
    `Assoc
      [ "kind", `String "footer"
      ; "tasks", `Int (List.length tasks)
      ; "tasks_sha256", `String (sha256_hex lines)
      ]
  in
  { header; tasks; footer; drivers = List.map snd tasks_and_drivers }
;;

(* ---- Compositional grammar (supervised driver targets only) ----

   The proposal's first compositional task: n signs (12), formulas built from
   NEG, MUL and MAJ3 with at most [max_leaves] (7) variable leaves. Sampled
   formulas are read-once (distinct leaf variables), so every leaf is relevant
   and no formula is constant. No exact set target exists for this grammar
   (solver.md#limits); tasks carry the planted driver only.

   Targets are emitted in a canonical form that is a function of the truth
   table on read-once formulas: products are flattened with their factor
   signs pulled out, MAJ3 keeps at most one negated child (M(-a,-b,c) =
   -M(a,b,-c)), and children are sorted. The tests check uniqueness by
   grouping random formulas and random rewritings by truth table. *)

type node =
  | Leaf of int
  | Neg of node
  | Mul of node * node
  | Maj of node * node * node

type canon =
  { negated : bool
  ; body : body
  }

and body =
  | Var of int
  | Prod of canon list (* >= 2 unsigned factors, none a Prod *)
  | Maj3 of canon * canon * canon (* at most one negated child *)

let rec canon_postfix c =
  let body =
    match c.body with
    | Var i -> [ G.var i ]
    | Prod [] -> assert false
    | Prod (c1 :: rest) ->
      List.fold_left
        (fun acc x -> acc @ canon_postfix x @ [ "MUL" ])
        (canon_postfix c1)
        rest
    | Maj3 (a, b, c) -> canon_postfix a @ canon_postfix b @ canon_postfix c @ [ "MAJ3" ]
  in
  if c.negated then body @ [ "NEG" ] else body
;;

let rec canon_infix c =
  let body =
    match c.body with
    | Var i -> G.var i
    | Prod cs -> String.concat "*" (List.map canon_infix cs)
    | Maj3 (a, b, c) ->
      Printf.sprintf "M(%s,%s,%s)" (canon_infix a) (canon_infix b) (canon_infix c)
  in
  if c.negated
  then (
    match c.body with
    | Prod _ -> "-(" ^ body ^ ")"
    | _ -> "-" ^ body)
  else body
;;

let flip c = { c with negated = not c.negated }
let compare_canon a b = compare (canon_postfix a) (canon_postfix b)

let rec canonicalize = function
  | Leaf i -> { negated = false; body = Var i }
  | Neg x -> flip (canonicalize x)
  | Mul (a, b) ->
    let ca = canonicalize a in
    let cb = canonicalize b in
    let factors c =
      match c.body with
      | Prod cs -> cs
      | _ -> [ { c with negated = false } ]
    in
    { negated = ca.negated <> cb.negated
    ; body = Prod (List.sort compare_canon (factors ca @ factors cb))
    }
  | Maj (a, b, c) ->
    let cs = List.map canonicalize [ a; b; c ] in
    let negs = List.length (List.filter (fun c -> c.negated) cs) in
    let out, cs = if negs >= 2 then true, List.map flip cs else false, cs in
    (match List.sort compare_canon cs with
     | [ x; y; z ] -> { negated = out; body = Maj3 (x, y, z) }
     | _ -> assert false)
;;

let node_of_postfix signs tokens =
  let rec go stack = function
    | [] ->
      (match stack with
       | [ x ] -> Ok x
       | _ -> Error "postfix leaves other than one value")
    | tok :: rest ->
      (match var_index signs tok, tok, stack with
       | Some i, _, _ -> go (Leaf i :: stack) rest
       | None, "NEG", a :: st -> go (Neg a :: st) rest
       | None, "MUL", b :: a :: st -> go (Mul (a, b) :: st) rest
       | None, "MAJ3", c :: b :: a :: st -> go (Maj (a, b, c) :: st) rest
       | None, ("NEG" | "MUL" | "MAJ3"), _ -> Error ("stack underflow at " ^ tok)
       | None, _, _ -> Error ("unknown token " ^ tok))
  in
  go [] tokens
;;

let rec node_postfix = function
  | Leaf i -> [ G.var i ]
  | Neg x -> node_postfix x @ [ "NEG" ]
  | Mul (a, b) -> node_postfix a @ node_postfix b @ [ "MUL" ]
  | Maj (a, b, c) -> node_postfix a @ node_postfix b @ node_postfix c @ [ "MAJ3" ]
;;

let rec canon_leaves c =
  match c.body with
  | Var _ -> 1
  | Prod cs -> List.fold_left (fun acc x -> acc + canon_leaves x) 0 cs
  | Maj3 (a, b, c) -> canon_leaves a + canon_leaves b + canon_leaves c
;;

let canon_root c =
  match c.body with
  | Var _ -> "var"
  | Prod _ -> "mul"
  | Maj3 _ -> "maj3"
;;

(* Withheld class: products of two or more majorities (disjoint, since sampled
   formulas are read-once), with any renaming and signs and any arguments.
   With <= 7 leaves a product of two majorities cannot sit under a MAJ3 (that
   needs 8 leaves) and nested products flatten, so the class is a root product
   with >= 2 MAJ3 factors: +-M*M, +-M*M*l, or +-M*M with one argument a
   two-leaf product. *)
let is_majority_product c =
  match c.body with
  | Prod cs ->
    List.length
      (List.filter
         (fun x ->
            match x.body with
            | Maj3 _ -> true
            | _ -> false)
         cs)
    >= 2
  | Var _ | Maj3 _ -> false
;;

let support signs tbl =
  List.filter
    (fun i ->
       let bit = 1 lsl i in
       let rec go st =
         st < Array.length tbl && (tbl.(st) <> tbl.(st lxor bit) || go (st + 1))
       in
       go 0)
    (List.init signs Fun.id)
;;

(* The same class (for <= 7 leaves) decided from a truth table alone, so it
   also covers formulas of any shape, e.g. model outputs that repeat
   variables. f must equal +-M(a1,a2,a3)*M(a4,a5,a6)[*x] where the atoms a_i
   are signed variables or one signed two-variable product, all variables
   distinct. A function depends only on its support, so checking every
   assignment of the support is complete. *)
let is_majority_product_table signs tbl =
  let maj a b c = if a + b + c > 0 then 1 else -1 in
  let sup = Array.of_list (support signs tbl) in
  let ns = Array.length sup in
  let states =
    Array.init (1 lsl ns) (fun a ->
      let st = ref 0 in
      Array.iteri (fun k v -> if a land (1 lsl k) <> 0 then st := !st lor (1 lsl v)) sup;
      !st)
  in
  let prod a ks =
    List.fold_left (fun acc k -> if (a lsr k) land 1 = 0 then acc else -acc) 1 ks
  in
  let splits =
    List.map
      (fun (p, q) ->
         ( [| 0; p; q |]
         , Array.of_list (List.filter (fun k -> k <> p && k <> q) [ 1; 2; 3; 4; 5 ]) ))
      [ 1, 2; 1, 3; 1, 4; 1, 5; 2, 3; 2, 4; 2, 5; 3, 4; 3, 5; 4, 5 ]
  in
  (* atoms: six lists of support positions; extra: positions multiplied in. *)
  let fits atoms extra =
    List.exists
      (fun (ta, tb) ->
         let rec signs_from s =
           s < 64
           &&
           let atom a i =
             if (s lsr i) land 1 = 0 then prod a atoms.(i) else -prod a atoms.(i)
           in
           let g a =
             maj (atom a ta.(0)) (atom a ta.(1)) (atom a ta.(2))
             * maj (atom a tb.(0)) (atom a tb.(1)) (atom a tb.(2))
             * prod a extra
           in
           let out = tbl.(states.(0)) * g 0 in
           let rec all a =
             a >= Array.length states || (tbl.(states.(a)) = out * g a && all (a + 1))
           in
           all 1 || signs_from (s + 1)
         in
         signs_from 0)
      splits
  in
  let positions = List.init ns Fun.id in
  let singles except =
    Array.of_list
      (List.filter_map
         (fun k -> if List.mem k except then None else Some [ k ])
         positions)
  in
  match ns with
  | 6 -> fits (singles []) []
  | 7 ->
    List.exists (fun v -> fits (singles [ v ]) [ v ]) positions
    || List.exists
         (fun u ->
            List.exists
              (fun v -> v > u && fits (Array.append (singles [ u; v ]) [| [ u; v ] |]) [])
              positions)
         positions
  | _ -> false
;;

type comp_params =
  { c_split : split
  ; c_seed : int
  ; c_count : int
  ; c_signs : int
  ; c_m : int
  ; c_sel_rows : int
  ; c_incumbents : int
  ; c_k : int
  ; max_leaves : int
  ; leaf_weights : float array (* index L-1: relative mass of L leaves *)
  ; neg_prob : float (* each node independently wrapped in NEG *)
  ; maj_prob : float (* MAJ3 versus MUL at a node with >= 3 leaves *)
  ; null_prob : float
  ; withhold_majority_products : bool (* zero mass in train and tune *)
  ; c_selection : bool
  }

let default_comp =
  { c_split = Train
  ; c_seed = 1
  ; c_count = 1000
  ; c_signs = 12
  ; c_m = 128
  ; c_sel_rows = 96
  ; c_incumbents = 8
  ; c_k = 4
  ; max_leaves = 7
  ; leaf_weights = Array.make 7 1.0
  ; neg_prob = 0.25
  ; maj_prob = 0.5
  ; null_prob = 0.2
  ; withhold_majority_products = false
  ; c_selection = false
  }
;;

(* A random tree shape with exactly [leaves] leaves; constructor arguments are
   bound in order so the stream use is explicit. *)
let rec draw_shape next cp leaves =
  let core =
    if leaves = 1
    then Leaf 0
    else if leaves = 2 || uniform next >= cp.maj_prob
    then (
      let a = 1 + int_below next (leaves - 1) in
      let x = draw_shape next cp a in
      let y = draw_shape next cp (leaves - a) in
      Mul (x, y))
    else (
      (* Uniform composition into three positive parts: two distinct cuts. *)
      let c1 = 1 + int_below next (leaves - 1) in
      let rec other () =
        let c = 1 + int_below next (leaves - 1) in
        if c = c1 then other () else c
      in
      let c2 = other () in
      let lo = min c1 c2
      and hi = max c1 c2 in
      let x = draw_shape next cp lo in
      let y = draw_shape next cp (hi - lo) in
      let z = draw_shape next cp (leaves - hi) in
      Maj (x, y, z))
  in
  if uniform next < cp.neg_prob then Neg core else core
;;

(* Distinct leaf variables by a partial Fisher-Yates over the signs. *)
let assign_vars next signs shape =
  let pool = Array.init signs Fun.id in
  let k = ref 0 in
  let rec go = function
    | Leaf _ ->
      let j = !k + int_below next (signs - !k) in
      let v = pool.(j) in
      pool.(j) <- pool.(!k);
      pool.(!k) <- v;
      incr k;
      Leaf v
    | Neg x -> Neg (go x)
    | Mul (a, b) ->
      let a = go a in
      let b = go b in
      Mul (a, b)
    | Maj (a, b, c) ->
      let a = go a in
      let b = go b in
      let c = go c in
      Maj (a, b, c)
  in
  go shape
;;

let draw_formula next cp ~reject_withheld =
  let rec attempt n =
    if n = 0 then failwith "withholding rejected 10000 draws";
    let leaves = 1 + draw_index next cp.leaf_weights in
    let c = canonicalize (assign_vars next cp.c_signs (draw_shape next cp leaves)) in
    if reject_withheld && is_majority_product c then attempt (n - 1) else c
  in
  attempt 10000
;;

let canon_table signs c = Result.get_ok (eval_postfix_signs signs (canon_postfix c))

type comp_dataset =
  { c_header : Yojson.Safe.t
  ; c_tasks : Yojson.Safe.t list
  ; c_footer : Yojson.Safe.t
  ; formulas : canon option list (* planted formula per task; None = null *)
  }

let validate_comp cp =
  if cp.c_signs < 3 || cp.c_signs > 16 then invalid_arg "signs must be in 3..16";
  (* Leaves are distinct variables; the withheld-class argument needs <= 7. *)
  if cp.max_leaves < 1 || cp.max_leaves > min 7 cp.c_signs
  then invalid_arg "max_leaves must be in 1..min(7, signs)";
  if Array.length cp.leaf_weights <> cp.max_leaves
  then invalid_arg "need one leaf weight per leaf count";
  if
    Array.exists (fun w -> w < 0.0) cp.leaf_weights
    || Array.fold_left ( +. ) 0.0 cp.leaf_weights <= 0.0
  then invalid_arg "leaf weights must be >= 0 with positive mass";
  List.iter
    (fun x -> if x < 0.0 || x > 1.0 then invalid_arg "probabilities must be in [0, 1]")
    [ cp.neg_prob; cp.maj_prob; cp.null_prob ];
  if cp.c_incumbents < 0 || cp.c_incumbents > cp.c_signs
  then invalid_arg "incumbents must be in 0..signs";
  if cp.c_m < 1 || cp.c_sel_rows < 0 || cp.c_k < 1 then invalid_arg "bad m, sel_rows or k"
;;

let generate_compositional cp =
  validate_comp cp;
  let total = Array.fold_left ( +. ) 0.0 cp.leaf_weights in
  let cp = { cp with leaf_weights = Array.map (fun w -> w /. total) cp.leaf_weights } in
  let reject_withheld =
    cp.withhold_majority_products
    &&
    match cp.c_split with
    | Train | Tune -> true
    | Confirm -> false
  in
  let n_states = 1 lsl cp.c_signs in
  let row_json r =
    let st = G.row_state r in
    `List
      (List.init cp.c_signs (fun i -> `Int (G.sign_of_state st i)) @ [ `Int (G.row_y r) ])
  in
  let draw_rows next table count =
    Array.init count (fun _ ->
      let st = int_below next n_states in
      let y =
        match table with
        | Some tbl when uniform next < G.copy_prob -> tbl.(st)
        | _ -> if uniform next < 0.5 then 1 else -1
      in
      G.make_row st y)
  in
  let tasks_and_formulas =
    List.init cp.c_count (fun i ->
      let next = derived_stream compositional_salt cp.c_split cp.c_seed i in
      let formula =
        if uniform next < cp.null_prob
        then None
        else Some (draw_formula next cp ~reject_withheld)
      in
      let table = Option.map (canon_table cp.c_signs) formula in
      let rows = draw_rows next table cp.c_m in
      let sel =
        if cp.c_selection
        then
          [ ( "selection"
            , `List
                (Array.to_list (Array.map row_json (draw_rows next table cp.c_sel_rows)))
            )
          ]
        else []
      in
      let target =
        match formula, table with
        | Some c, Some tbl ->
          [ "driver", `String (canon_infix c)
          ; "family", `String "composition"
          ; "root", `String (canon_root c)
          ; "leaves", `Int (canon_leaves c)
          ; "postfix", strings (canon_postfix c)
          ; "null", `Bool false
          ; "withheld", `Bool (is_majority_product c)
          ; "table_sha256", `String (sha256_hex (table_key tbl))
          ]
        | _ ->
          [ "driver", `String "Noise"
          ; "family", `String "noise"
          ; "postfix", strings [ "STOP" ]
          ; "null", `Bool true
          ; "withheld", `Bool false
          ]
      in
      let task =
        `Assoc
          ([ "kind", `String "task"
           ; "id", `String (Printf.sprintf "%s-c%06d" (split_name cp.c_split) i)
           ; "split", `String (split_name cp.c_split)
           ; "index", `Int i
           ; "discovery", `List (Array.to_list (Array.map row_json rows))
           ; "target", `Assoc target
           ; "set_target", `Null
           ]
           @ sel)
      in
      task, formula)
  in
  let tasks = List.map fst tasks_and_formulas in
  let lines = String.concat "\n" (List.map Yojson.Safe.to_string tasks) in
  let seed_fields =
    match cp.c_split with
    | Confirm -> [ "seed_sha256", `String (sha256_hex (string_of_int cp.c_seed)) ]
    | Train | Tune -> [ "seed", `Int cp.c_seed ]
  in
  let header =
    `Assoc
      ([ "kind", `String "header"
       ; "generator", `String "discovery-gen"
       ; "format", `Int 1
       ; "grammar", `String "compositional"
       ; "split", `String (split_name cp.c_split)
       ]
       @ seed_fields
       @ [ "columns", strings (List.init cp.c_signs G.var)
         ; "signs", `Int cp.c_signs
         ; "incumbents", strings (List.init cp.c_incumbents G.var)
         ; "discovery_rows", `Int cp.c_m
         ; "selection_rows", `Int cp.c_sel_rows
         ; "budget", `Int cp.c_k
         ; "operators", strings [ "NEG"; "MUL"; "MAJ3" ]
         ; "max_leaves", `Int cp.max_leaves
         ; "read_once", `Bool true
         ; ( "leaf_weights"
           , `List (Array.to_list (Array.map (fun w -> `Float w) cp.leaf_weights)) )
         ; "neg_prob", `Float cp.neg_prob
         ; "maj_prob", `Float cp.maj_prob
         ; "null_prob", `Float cp.null_prob
         ; "copy_prob", `Float G.copy_prob
         ; "entry_cost", `Float G.entry_cost
         ; "entry_hurdle", `Float 0.20
         ; ( "withheld_class"
           , if cp.withhold_majority_products then `String "majority-product" else `Null
           )
         ; "selection_hidden", `Bool cp.c_selection
         ; ( "set_target"
           , `String "none: no exact solver for this grammar (solver.md#limits)" )
         ])
  in
  let footer =
    `Assoc
      [ "kind", `String "footer"
      ; "tasks", `Int (List.length tasks)
      ; "tasks_sha256", `String (sha256_hex lines)
      ]
  in
  { c_header = header
  ; c_tasks = tasks
  ; c_footer = footer
  ; formulas = List.map snd tasks_and_formulas
  }
;;

(* ---- Duplicate-function checks on model outputs ----

   A model submits up to [budget] postfix formulas. Failures consume slots:
   every output counts against the budget, in order. A slot is effective only
   if it parses, has at most [max_leaves] leaves, is not constant, differs
   from every incumbent sign and has a truth table unlike every earlier
   effective slot. Negations of earlier slots are distinct functions (they are
   reported, not removed). *)

type slot_status =
  | Effective
  | Invalid of string
  | Over_budget
  | Constant
  | Incumbent of int (* 0-based sign index *)
  | Duplicate of int (* earlier slot with the same truth table *)

type slot_report =
  { slot : int
  ; status : slot_status
  ; leaves : int option
  ; negation_of : int option
  ; table_sha256 : string option
  }

let check_outputs ~signs ~max_leaves ~incumbents ~budget outputs =
  let n = 1 lsl signs in
  let inc_keys =
    List.init incumbents (fun i ->
      table_key (Array.init n (fun s -> G.sign_of_state s i)), i)
  in
  let seen = Hashtbl.create 8 in
  List.mapi
    (fun slot tokens ->
       let report ?leaves ?negation_of ?key status =
         { slot; status; leaves; negation_of; table_sha256 = Option.map sha256_hex key }
       in
       if slot >= budget
       then report Over_budget
       else (
         match eval_postfix_signs signs tokens with
         | Error msg -> report (Invalid msg)
         | Ok tbl ->
           let leaves = count_leaves signs tokens in
           let key = table_key tbl in
           if leaves > max_leaves
           then
             report
               ~leaves
               ~key
               (Invalid (Printf.sprintf "%d leaves > %d" leaves max_leaves))
           else if Array.for_all (fun x -> x = tbl.(0)) tbl
           then report ~leaves ~key Constant
           else (
             match List.assoc_opt key inc_keys, Hashtbl.find_opt seen key with
             | Some i, _ -> report ~leaves ~key (Incumbent i)
             | None, Some j -> report ~leaves ~key (Duplicate j)
             | None, None ->
               let negation_of =
                 Hashtbl.find_opt seen (table_key (Array.map (fun x -> -x) tbl))
               in
               Hashtbl.replace seen key slot;
               report ~leaves ?negation_of ~key Effective)))
    outputs
;;

let slot_json r =
  let status, extra =
    match r.status with
    | Effective -> "effective", []
    | Invalid msg -> "invalid", [ "reason", `String msg ]
    | Over_budget -> "over_budget", []
    | Constant -> "constant", []
    | Incumbent i -> "incumbent", [ "incumbent", `String (G.var i) ]
    | Duplicate j -> "duplicate", [ "duplicate_of", `Int j ]
  in
  let opt name f = function
    | Some x -> [ name, f x ]
    | None -> []
  in
  `Assoc
    ([ "slot", `Int r.slot; "status", `String status ]
     @ extra
     @ opt "negation_of" (fun j -> `Int j) r.negation_of
     @ opt "leaves" (fun l -> `Int l) r.leaves
     @ opt "table_sha256" (fun s -> `String s) r.table_sha256)
;;

let check_outputs_json ~signs ~max_leaves ~incumbents ~budget outputs =
  let reports = check_outputs ~signs ~max_leaves ~incumbents ~budget outputs in
  let count p = List.length (List.filter p reports) in
  `Assoc
    [ "slots", `List (List.map slot_json reports)
    ; "effective", `Int (count (fun r -> r.status = Effective))
    ; ( "duplicates"
      , `Int
          (count (fun r ->
             match r.status with
             | Duplicate _ -> true
             | _ -> false)) )
    ; ( "failed"
      , `Int
          (count (fun r ->
             match r.status with
             | Effective | Duplicate _ -> false
             | Invalid _ | Over_budget | Constant | Incumbent _ -> true)) )
    ]
;;

let check name cond = if not cond then failwith ("check failed: " ^ name)
let member k j = Yojson.Safe.Util.member k j

(* Brute-force V over ordered selection draws with ties broken by [rank]
   (lower wins; Base must rank ahead of additions). With the identity rank this
   is Exact_subset_gen.brute_force_v. Tests only: (2^(n+1))^s draws. *)
let brute_v_ranked (t : G.t) rank mask =
  let s = t.cfg.sel_rows in
  let num_rows = 2 * t.num_states in
  let additions = G.subset_exprs t mask in
  let out = Array.make t.num_drivers 0.0 in
  let rows = Array.make s 0 in
  let scores = Array.make t.num_exprs 0 in
  let better e b =
    scores.(e) > scores.(b) || (scores.(e) = scores.(b) && rank.(e) < rank.(b))
  in
  let row_prob d r =
    let base = 1.0 /. float t.num_states in
    if d = t.noise
    then base /. 2.0
    else if G.row_y r = t.exprs.(d).table.(G.row_state r)
    then base *. G.match_prob
    else base *. G.mismatch_prob
  in
  let rec go depth =
    if depth = s
    then (
      Array.fill scores 0 t.num_exprs 0;
      Array.iter
        (fun r ->
           for e = 0 to t.num_exprs - 1 do
             scores.(e) <- scores.(e) + (G.row_y r * t.exprs.(e).table.(G.row_state r))
           done)
        rows;
      let best_b = ref 0 in
      for b = 1 to t.num_base - 1 do
        if better b !best_b then best_b := b
      done;
      (* Additions must strictly beat the best incumbent (Base wins ties). *)
      let best = ref !best_b in
      List.iter
        (fun e ->
           if scores.(e) > scores.(!best_b) && (!best = !best_b || better e !best)
           then best := e)
        additions;
      if 5 * scores.(!best) > s
      then
        for d = 0 to t.num_drivers - 1 do
          let pr = Array.fold_left (fun acc r -> acc *. row_prob d r) 1.0 rows in
          out.(d) <- out.(d) +. (pr *. t.u.(d).(!best))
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

let rec permutations = function
  | [] -> [ [] ]
  | xs ->
    List.concat_map
      (fun x -> List.map (fun p -> x :: p) (permutations (List.filter (( <> ) x) xs)))
      xs
;;

let test_augmentation () =
  let t =
    G.create { signs = 3; sel_rows = 3; max_budget = 4; families = G.default_families }
  in
  let nsub = G.budget_count t 4 in
  let identity = Array.init t.num_exprs Fun.id in
  (* The ranked brute force reproduces the solver under the canonical order. *)
  let err = ref 0.0 in
  for si = 0 to nsub - 1 do
    let bv = brute_v_ranked t identity t.subsets.(si) in
    Array.iteri (fun d x -> err := Float.max !err (abs_float (x -. G.v_entry t si d))) bv
  done;
  check "ranked brute force = solver" (!err < 1e-14);
  (* For every column permutation: V is invariant under the semantic rule and
     not under the canonical order (so the remap is needed). *)
  let perms = List.map Array.of_list (permutations [ 0; 1; 2 ]) in
  let needs_remap = ref false in
  let v_aug =
    List.map
      (fun perm ->
         let r = relabel t perm in
         let tbl =
           Array.init nsub (fun si' -> brute_v_ranked t r.tie_rank t.subsets.(si'))
         in
         for si = 0 to nsub - 1 do
           let si' = G.subset_index t (relabel_mask t r t.subsets.(si)) in
           let canon = brute_v_ranked t identity t.subsets.(si') in
           for d = 0 to t.num_drivers - 1 do
             let d' = relabel_driver t r d in
             check
               "semantic tie rule keeps V"
               (abs_float (tbl.(si').(d') -. G.v_entry t si d) < 1e-14);
             if abs_float (canon.(d') -. G.v_entry t si d) > 1e-6 then needs_remap := true
           done
         done;
         Array.to_list perm, tbl)
      perms
  in
  check "canonical order breaks relabeled ties" !needs_remap;
  (* Augmented records: the target set is optimal for the relabeled table under
     the semantic rule, with the same utility, ties and planted driver. *)
  let p =
    { split = Train
    ; seed = 5
    ; count = 25
    ; m = 16
    ; k = 4
    ; prior_spec = "train-skew"
    ; target_prior_spec = None
    ; withhold_spec = "majority"
    ; selection = true
    ; augment = 3
    }
  in
  let ds = generate t p in
  let plain = generate t { p with augment = 0 } in
  check "augment adds records" (List.length ds.tasks = 4 * List.length plain.tasks);
  check
    "augment keeps base records"
    (List.for_all2
       Yojson.Safe.equal
       plain.tasks
       (List.filteri (fun i _ -> i mod 4 = 0) ds.tasks));
  let prior =
    G.withhold (prior_of_spec t "train-skew") (drivers_of_withhold t "majority")
  in
  let open Yojson.Safe.Util in
  let by_id = Hashtbl.create 64 in
  List.iter (fun j -> Hashtbl.replace by_id (to_string (member "id" j)) j) ds.tasks;
  let name_index name =
    let rec go e = if t.exprs.(e).name = name then e else go (e + 1) in
    go 0
  in
  let rows_of j =
    to_list (member "discovery" j)
    |> List.map (fun r ->
      let v = Array.of_list (List.map to_int (to_list r)) in
      let st = ref 0 in
      for i = 0 to 2 do
        if v.(i) = -1 then st := !st lor (1 lsl i)
      done;
      G.make_row !st v.(3))
    |> Array.of_list
  in
  let n_aug = ref 0 in
  List.iter
    (fun j ->
       match member "augmentation" j with
       | `Null -> ()
       | aug ->
         incr n_aug;
         let base = Hashtbl.find by_id (to_string (member "of" aug)) in
         let perm = List.map to_int (to_list (member "column_perm" aug)) in
         let r = relabel t (Array.of_list perm) in
         check
           "tie order"
           (List.map to_string (to_list (member "tie_order" aug)) = tie_order t r);
         let tbl = List.assoc perm v_aug in
         let post = G.posterior t ~prior ~m:16 (G.scores_of_rows t (rows_of j)) in
         let us =
           Array.init nsub (fun si' ->
             let acc = ref 0.0 in
             Array.iteri (fun d x -> acc := !acc +. (x *. post.(d))) tbl.(si');
             !acc)
         in
         let best_u = Array.fold_left Float.max neg_infinity us in
         let st = member "set_target" j in
         let mask' =
           List.fold_left
             (fun acc nm -> acc lor (1 lsl (name_index nm - t.num_base)))
             0
             (List.map to_string (to_list (member "exprs" st)))
         in
         let u' = us.(G.subset_index t mask') in
         let rec_u = to_number (member "bayes_utility" st) in
         check "augmented target optimal" (abs_float (u' -. best_u) < 1e-12);
         check "augmented utility" (abs_float (rec_u -. best_u) < 1e-12);
         let ties =
           Array.fold_left
             (fun acc x -> if best_u -. x <= 1e-12 then acc + 1 else acc)
             0
             us
           - 1
         in
         check "augmented ties" (ties = to_int (member "ties" st));
         let st0 = member "set_target" base in
         check
           "same utility as base"
           (Yojson.Safe.equal (member "bayes_utility" st0) (member "bayes_utility" st));
         check
           "same true value"
           (Yojson.Safe.equal (member "true_value" base) (member "true_value" j));
         let tgt = member "target" j
         and tgt0 = member "target" base in
         let d0 =
           match to_string (member "driver" tgt0) with
           | "Noise" -> t.noise
           | nm -> name_index nm
         in
         check
           "relabeled driver"
           (to_string (member "driver" tgt) = G.driver_name t (relabel_driver t r d0));
         check
           "row multiset"
           (List.sort compare (Array.to_list (rows_of j))
            = List.sort compare (Array.to_list (Array.map (relabel_row r) (rows_of base)))
           );
         check "selection rows" (List.length (to_list (member "selection" j)) = 3))
    ds.tasks;
  check "augmented count" (!n_aug = 75);
  (* Name-level withholding is not relabeling-invariant and is refused. *)
  check
    "invariant name withhold accepted"
    (match
       generate t { p with withhold_spec = "-X1,-X2,-X3"; prior_spec = "uniform" }
     with
     | _ -> true
     | exception Invalid_argument _ -> false);
  check
    "name withhold refused"
    (match generate t { p with withhold_spec = "-X1" } with
     | _ -> false
     | exception Invalid_argument _ -> true);
  Printf.printf
    "  augmentation: %d perms, %d subsets, %d relabeled tasks checked\n"
    (List.length perms)
    nsub
    !n_aug
;;

(* Random rewritings that preserve the function of a read-once formula. *)
let rec rewrite next x =
  let coin () = uniform next < 0.5 in
  let x =
    match x with
    | Leaf _ -> x
    | Neg y -> Neg (rewrite next y)
    | Mul (a, b) ->
      let a = rewrite next a in
      let b = rewrite next b in
      (match int_below next 4, a with
       | 0, _ -> Mul (b, a)
       | 1, _ -> Neg (Mul (Neg a, b))
       | 2, Mul (a1, a2) -> Mul (a1, Mul (a2, b))
       | _ -> Mul (a, b))
    | Maj (a, b, c) ->
      let a = rewrite next a in
      let b = rewrite next b in
      let c = rewrite next c in
      (match int_below next 3 with
       | 0 -> Maj (c, a, b)
       | 1 -> Neg (Maj (Neg a, Neg b, Neg c))
       | _ -> Maj (b, a, c))
  in
  if coin () && coin () then Neg (Neg x) else x
;;

let test_compositional () =
  let open Yojson.Safe.Util in
  (* Canonical forms are unique per truth table: (1) random read-once formulas
     on few signs collide often; (2) random rewritings on 12 signs. *)
  let small =
    { default_comp with c_signs = 5; max_leaves = 5; leaf_weights = Array.make 5 1.0 }
  in
  let by_table = Hashtbl.create 1024 in
  let next = derived_stream compositional_salt Train 77 0 in
  for _ = 1 to 20000 do
    let raw = assign_vars next 5 (draw_shape next small (1 + int_below next 5)) in
    let c = canonicalize raw in
    let tbl = Result.get_ok (eval_postfix_signs 5 (node_postfix raw)) in
    check "canonical keeps function" (canon_table 5 c = tbl);
    let key = table_key tbl in
    match Hashtbl.find_opt by_table key with
    | Some pf -> check "canonical unique per table" (pf = canon_postfix c)
    | None -> Hashtbl.add by_table key (canon_postfix c)
  done;
  let distinct_small = Hashtbl.length by_table in
  check "small grammar collides" (distinct_small < 20000);
  let next = derived_stream compositional_salt Tune 78 0 in
  for _ = 1 to 2000 do
    let raw = assign_vars next 12 (draw_shape next default_comp (1 + int_below next 7)) in
    let alt = rewrite next raw in
    let tr = Result.get_ok (eval_postfix_signs 12 (node_postfix raw)) in
    check
      "rewrite keeps function"
      (Result.get_ok (eval_postfix_signs 12 (node_postfix alt)) = tr);
    check
      "rewrite keeps canonical form"
      (canon_postfix (canonicalize raw) = canon_postfix (canonicalize alt))
  done;
  (* Generated tasks. *)
  let cp = { default_comp with c_count = 1500; c_selection = true } in
  let ds = generate_compositional cp in
  let ds' = generate_compositional cp in
  let digest f = to_string (member "tasks_sha256" f) in
  check "comp deterministic" (digest ds.c_footer = digest ds'.c_footer);
  let short = generate_compositional { cp with c_count = 20 } in
  check
    "comp prefix stable"
    (List.for_all2
       Yojson.Safe.equal
       short.c_tasks
       (List.filteri (fun i _ -> i < 20) ds.c_tasks));
  let tune = generate_compositional { cp with c_split = Tune; c_count = 20 } in
  check "comp splits differ" (digest tune.c_footer <> digest short.c_footer);
  let matches = ref 0
  and rows_total = ref 0
  and nulls = ref 0
  and mp = ref 0 in
  List.iter2
    (fun j formula ->
       let tgt = member "target" j in
       let pf = List.map to_string (to_list (member "postfix" tgt)) in
       check "comp rows" (List.length (to_list (member "discovery" j)) = 128);
       check "comp selection" (List.length (to_list (member "selection" j)) = 96);
       match formula with
       | None ->
         incr nulls;
         check "comp null token" (pf = [ "STOP" ] && to_bool (member "null" tgt))
       | Some c ->
         let tbl = Result.get_ok (eval_postfix_signs 12 pf) in
         let leaves = count_leaves 12 pf in
         check
           "comp leaves"
           (leaves >= 1 && leaves <= 7 && leaves = to_int (member "leaves" tgt));
         check "comp read-once support" (List.length (support 12 tbl) = leaves);
         check
           "comp target canonical"
           (canon_postfix (canonicalize (Result.get_ok (node_of_postfix 12 pf))) = pf);
         check
           "comp table hash"
           (to_string (member "table_sha256" tgt) = sha256_hex (table_key tbl));
         let structural = is_majority_product c in
         if structural then incr mp;
         check "withheld flag" (to_bool (member "withheld" tgt) = structural);
         check "table detector agrees" (is_majority_product_table 12 tbl = structural);
         List.iter
           (fun r ->
              let v = Array.of_list (List.map to_int (to_list r)) in
              let st = ref 0 in
              for i = 0 to 11 do
                if v.(i) = -1 then st := !st lor (1 lsl i)
              done;
              incr rows_total;
              if v.(12) = tbl.(!st) then incr matches)
           (to_list (member "discovery" j)))
    ds.c_tasks
    ds.formulas;
  (* null_prob 0.2 over 1500: mean 300, sd ~15.5. *)
  check "comp null rate" (!nulls > 238 && !nulls < 362);
  (* P(y = f(x)) = 0.65; ~154k rows, sd ~0.0012. *)
  let rate = float !matches /. float !rows_total in
  check "comp copy rate" (abs_float (rate -. G.match_prob) < 0.006);
  check "majority products occur" (!mp > 0);
  (* Detector cross-check on a sample concentrated on 6-7 leaves. *)
  let heavy =
    { default_comp with leaf_weights = [| 0.; 0.; 0.; 0.; 0.; 1.; 1. |]; maj_prob = 0.8 }
  in
  let next = derived_stream compositional_salt Train 79 0 in
  let heavy_mp = ref 0 in
  for _ = 1 to 600 do
    let c = draw_formula next heavy ~reject_withheld:false in
    let structural = is_majority_product c in
    if structural then incr heavy_mp;
    check
      "heavy detector agrees"
      (is_majority_product_table 12 (canon_table 12 c) = structural)
  done;
  check "heavy sample has majority products" (!heavy_mp > 0);
  (* Constructed members with random names, signs, an optional extra literal
     or two-leaf argument, and random rewritings: both detectors fire. *)
  for _ = 1 to 200 do
    let vars = shuffle next 12 in
    let lit k = if uniform next < 0.5 then Neg (Leaf vars.(k)) else Leaf vars.(k) in
    let a0 = lit 0 in
    let a1 = lit 1 in
    let a2 = lit 2 in
    let b0 = lit 3 in
    let b1 = lit 4 in
    let b2 = lit 5 in
    let x =
      match int_below next 3 with
      | 0 -> Mul (Maj (a0, a1, a2), Maj (b0, b1, b2))
      | 1 -> Mul (Maj (a0, a1, a2), Mul (lit 6, Maj (b0, b1, b2)))
      | _ -> Mul (Maj (a0, Mul (a1, lit 6), a2), Maj (b0, b1, b2))
    in
    let x = rewrite next x in
    check "constructed mp structural" (is_majority_product (canonicalize x));
    check
      "constructed mp table"
      (is_majority_product_table
         12
         (Result.get_ok (eval_postfix_signs 12 (node_postfix x))))
  done;
  (* Withholding: none in train or tune, prior rate in confirm. *)
  let wp =
    { cp with c_count = 3000; c_selection = false; withhold_majority_products = true }
  in
  let count_mp d =
    List.length
      (List.filter
         (function
           | Some c -> is_majority_product c
           | None -> false)
         d.formulas)
  in
  check "comp train withheld" (count_mp (generate_compositional wp) = 0);
  check
    "comp tune withheld"
    (count_mp (generate_compositional { wp with c_split = Tune }) = 0);
  let conf = generate_compositional { wp with c_split = Confirm; c_seed = 99 } in
  let free =
    generate_compositional { wp with withhold_majority_products = false; c_seed = 3 }
  in
  let a = float (count_mp conf) /. 3000.0
  and b = float (count_mp free) /. 3000.0 in
  let sd = sqrt (2.0 *. ((a +. b) /. 2.0) *. (1.0 -. ((a +. b) /. 2.0)) /. 3000.0) in
  check "comp confirm at prior rate" (a > 0.0 && abs_float (a -. b) < 4.0 *. sd);
  check
    "comp confirm hides seed"
    (member "seed" conf.c_header = `Null && member "seed_sha256" conf.c_header <> `Null);
  (* Renamed and signed equivalents of a majority product are caught by both
     detectors, and a near miss (overlapping majorities) is not. *)
  let lit v s = if s then Neg (Leaf v) else Leaf v in
  let mm =
    Mul
      ( Maj (lit 0 false, lit 1 true, lit 2 false)
      , Neg (Maj (lit 3 false, lit 4 false, lit 5 true)) )
  in
  let renamed =
    Neg
      (Mul
         ( Maj (lit 11 true, lit 7 false, lit 9 true)
         , Maj (lit 2 true, lit 5 false, lit 6 false) ))
  in
  let with_leaf = Mul (Leaf 10, mm) in
  let compound_arg =
    Mul (Maj (Leaf 0, Neg (Mul (Leaf 9, Leaf 2)), Leaf 4), Maj (Leaf 11, Leaf 1, Leaf 5))
  in
  List.iter
    (fun x ->
       let tbl = Result.get_ok (eval_postfix_signs 12 (node_postfix x)) in
       check "mp structural" (is_majority_product (canonicalize x));
       check "mp table" (is_majority_product_table 12 tbl))
    [ mm
    ; renamed
    ; with_leaf
    ; rewrite next with_leaf
    ; compound_arg
    ; rewrite next compound_arg
    ];
  (* A non-read-once spelling (repeated X4 cancels) is caught by the table. *)
  let repeated =
    Mul (Mul (Leaf 3, Leaf 3), mm)
    |> node_postfix
    |> eval_postfix_signs 12
    |> Result.get_ok
  in
  check "mp table, repeated variables" (is_majority_product_table 12 repeated);
  let overlap = Mul (Maj (Leaf 0, Leaf 1, Leaf 2), Maj (Leaf 2, Leaf 3, Leaf 4)) in
  let tbl = Result.get_ok (eval_postfix_signs 12 (node_postfix overlap)) in
  check "overlap not mp" (not (is_majority_product_table 12 tbl));
  let maj_of_mul = Maj (Mul (Leaf 0, Leaf 1), Leaf 2, Mul (Leaf 3, Leaf 4)) in
  let tbl = Result.get_ok (eval_postfix_signs 12 (node_postfix maj_of_mul)) in
  check "maj of products not mp" (not (is_majority_product_table 12 tbl));
  Printf.printf
    "  compositional: %d distinct small tables, %d tasks, %d nulls, %d majority products \
     (%d/600 heavy), copy rate %.4f\n"
    distinct_small
    (List.length ds.c_tasks)
    !nulls
    !mp
    !heavy_mp
    rate
;;

let test_output_checks () =
  let chk outputs =
    check_outputs ~signs:12 ~max_leaves:7 ~incumbents:8 ~budget:4 outputs
  in
  let status l = List.map (fun r -> r.status) l in
  let tok s = String.split_on_char ' ' s in
  check
    "disguised duplicates"
    (status
       (chk
          [ tok "X9 X10 MUL"
          ; tok "X10 X9 MUL"
          ; tok "X10 NEG X9 MUL NEG"
          ; tok "X9 X10 X11 MAJ3"
          ; tok "X12"
          ])
     = [ Effective; Duplicate 0; Duplicate 0; Effective; Over_budget ]);
  check
    "majority sign identity"
    (status (chk [ tok "X9 X10 X11 MAJ3"; tok "X9 NEG X10 NEG X11 NEG MAJ3 NEG" ])
     = [ Effective; Duplicate 0 ]);
  check
    "incumbents, constants, invalid"
    (status
       (chk
          [ tok "X1 X1 MUL X3 MUL"
          ; tok "X9 X9 MUL"
          ; tok "X9 MUL"
          ; tok "X1 X2 MUL X3 MUL X4 MUL X5 MUL X6 MUL X7 MUL X8 MUL"
          ])
     = [ Incumbent 2; Constant; Invalid "stack underflow at MUL"; Invalid "8 leaves > 7" ]
    );
  let negs = chk [ tok "X9"; tok "X9 NEG"; tok "X13" ] in
  check
    "negation reported, not removed"
    (status negs = [ Effective; Effective; Invalid "unknown token X13" ]
     && (List.nth negs 1).negation_of = Some 0);
  (* A finite-grammar check: Base incumbents are all the signs. *)
  let fin = check_outputs ~signs:5 ~max_leaves:3 ~incumbents:5 ~budget:4 in
  check
    "finite grammar incumbents"
    (status (fin [ tok "X1 NEG NEG"; tok "X1 NEG"; [ "STOP" ] ])
     = [ Incumbent 0; Effective; Invalid "STOP is not a formula" ]);
  let j =
    check_outputs_json
      ~signs:12
      ~max_leaves:7
      ~incumbents:8
      ~budget:4
      [ tok "X9"; tok "X9" ]
  in
  check
    "check json counts"
    (member "effective" j = `Int 1
     && member "duplicates" j = `Int 1
     && member "failed" j = `Int 0);
  Printf.printf "  output checks: ok\n"
;;

let run_tests () =
  Printf.printf "discovery-gen --test\n";
  let t =
    G.create { signs = 4; sel_rows = 4; max_budget = 4; families = G.default_families }
  in
  let base =
    { split = Train
    ; seed = 11
    ; count = 40
    ; m = 16
    ; k = 4
    ; prior_spec = "uniform"
    ; target_prior_spec = None
    ; withhold_spec = ""
    ; selection = true
    ; augment = 0
    }
  in
  let digest ds = Yojson.Safe.Util.to_string (member "tasks_sha256" ds.footer) in
  (* Determinism and prefix stability. *)
  let a = generate t base
  and b = generate t base in
  check "deterministic" (digest a = digest b);
  let short = generate t { base with count = 10 } in
  check
    "prefix stable"
    (List.for_all2
       (fun x y -> Yojson.Safe.equal x y)
       short.tasks
       (List.filteri (fun i _ -> i < 10) a.tasks));
  (* Splits draw from separate streams. *)
  let tune = generate t { base with split = Tune } in
  check "split streams differ" (digest a <> digest tune);
  let discovery ds =
    List.map (fun j -> Yojson.Safe.to_string (member "discovery" j)) ds.tasks
  in
  check
    "no shared discovery tables"
    (List.for_all (fun x -> not (List.mem x (discovery tune))) (discovery a));
  (* Postfix round-trip for every expression; malformed sequences fail. *)
  Array.iter
    (fun (e : G.expr) ->
       match eval_postfix t e.postfix with
       | Ok tbl -> check ("postfix " ^ e.name) (tbl = e.table)
       | Error msg -> failwith msg)
    t.exprs;
  List.iter
    (fun toks -> check "malformed postfix" (Result.is_error (eval_postfix t toks)))
    [ []; [ "MUL" ]; [ "X1"; "X2" ]; [ "X5" ]; [ "X01" ]; [ "X1"; "MAJ3" ]; [ "STOP" ] ];
  (* Every task's set target is exactly optimal and its fields agree. *)
  List.iter
    (fun j ->
       let st = member "set_target" j in
       let names = Yojson.Safe.Util.(to_list (member "exprs" st) |> List.map to_string) in
       check "budget" (List.length names <= 4);
       let ties = Yojson.Safe.Util.to_int (member "ties" st) in
       let margin = Yojson.Safe.Util.to_number (member "margin" st) in
       check "margin sign" (if ties = 0 then margin > 1e-12 else margin <= 1e-12);
       let tgt = member "target" j in
       let null = Yojson.Safe.Util.to_bool (member "null" tgt) in
       let pf = Yojson.Safe.Util.(to_list (member "postfix" tgt) |> List.map to_string) in
       check "null token" (null = (pf = [ "STOP" ]));
       check
         "hidden selection rows"
         (List.length (Yojson.Safe.Util.to_list (member "selection" j)) = 4))
    a.tasks;
  (* Independent re-solve of task 0 by scanning all subsets. *)
  let j0 = List.hd a.tasks in
  let rows =
    Yojson.Safe.Util.to_list (member "discovery" j0)
    |> List.map (fun r ->
      let v = Yojson.Safe.Util.(to_list r |> List.map to_int) |> Array.of_list in
      let st = ref 0 in
      for i = 0 to 3 do
        if v.(i) = -1 then st := !st lor (1 lsl i)
      done;
      G.make_row !st v.(4))
    |> Array.of_list
  in
  let post = G.posterior t ~prior:(G.uniform_prior t) ~m:16 (G.scores_of_rows t rows) in
  let best = ref neg_infinity in
  for si = 0 to G.budget_count t 4 - 1 do
    let u = ref 0.0 in
    for d = 0 to t.num_drivers - 1 do
      u := !u +. (post.(d) *. G.v_entry t si d)
    done;
    if !u > !best then best := !u
  done;
  check
    "re-solve"
    (abs_float
       (!best
        -. Yojson.Safe.Util.to_number (member "bayes_utility" (member "set_target" j0)))
     < 1e-15);
  (* Withholding: no majority drivers in train or tune, present in confirm. *)
  let wp =
    { base with
      count = 3000
    ; prior_spec = "hard-mix"
    ; withhold_spec = "majority"
    ; selection = false
    }
  in
  let is_maj d = G.driver_family t d = G.Majority in
  check "train withheld" (not (List.exists is_maj (generate t wp).drivers));
  check
    "tune withheld"
    (not (List.exists is_maj (generate t { wp with split = Tune }).drivers));
  let conf = generate t { wp with split = Confirm; seed = 99 } in
  let n_maj = List.length (List.filter is_maj conf.drivers) in
  (* hard-mix puts 0.40 on majorities: 1200 expected, sd ~27. *)
  check "confirm has withheld family" (n_maj > 1050 && n_maj < 1350);
  check
    "confirm header hides seed"
    (member "seed" conf.header = `Null && member "seed_sha256" conf.header <> `Null);
  (* Family frequencies follow the prior (train-skew: 0.20 noise). *)
  let sk = generate t { wp with prior_spec = "train-skew"; withhold_spec = "" } in
  let n_null = List.length (List.filter (fun d -> d = t.noise) sk.drivers) in
  check "noise frequency" (n_null > 520 && n_null < 680);
  (* A disclosed target prior changes targets, not draws. *)
  let alt = generate t { base with target_prior_spec = Some "test-majority" } in
  check
    "target prior keeps draws"
    (List.for_all2
       (fun x y -> Yojson.Safe.equal (member "discovery" x) (member "discovery" y))
       a.tasks
       alt.tasks);
  test_augmentation ();
  test_compositional ();
  test_output_checks ();
  Printf.printf "discovery-gen --test: ok\n"
;;

let usage =
  "usage: discovery-gen --split train|tune|confirm [--seed N] [--count N] [--signs N] \
   [--sel-rows S] [--m M] [--k K] [--product3] [--prior SPEC] [--target-prior SPEC] \
   [--withhold LIST] [--selection] [--augment N]\n\
  \  discovery-gen --grammar compositional --split ... [--seed N] [--count N] [--signs \
   12] [--m 128] [--sel-rows 96] [--k 4] [--incumbents 8] [--max-leaves 7] \
   [--leaf-weights W1,..] [--neg-prob P] [--maj-prob P] [--null-prob P] [--withhold \
   majority-product] [--selection]\n\
  \  discovery-gen --check-outputs [--signs N] [--max-leaves L] [--incumbents K] [--k K] \
   < outputs.jsonl\n\
  \  discovery-gen --test"
;;

(* Each input line is a JSON list of postfix token lists, or an object with
   "outputs" (and optionally "id", echoed back). *)
let run_check_outputs ~signs ~max_leaves ~incumbents ~budget =
  let open Yojson.Safe.Util in
  let rec loop () =
    match input_line stdin with
    | exception End_of_file -> ()
    | "" -> loop ()
    | line ->
      let j = Yojson.Safe.from_string line in
      let id, outs =
        match j with
        | `List _ -> `Null, j
        | _ -> member "id" j, member "outputs" j
      in
      let outputs = List.map (fun o -> List.map to_string (to_list o)) (to_list outs) in
      let report = check_outputs_json ~signs ~max_leaves ~incumbents ~budget outputs in
      let report =
        match id, report with
        | `Null, r -> r
        | id, `Assoc fields -> `Assoc (("id", id) :: fields)
        | _, r -> r
      in
      print_endline (Yojson.Safe.to_string report);
      loop ()
  in
  loop ()
;;

let () =
  match List.tl (Array.to_list Sys.argv) with
  | [ "--test" ] -> run_tests ()
  | args ->
    let split = ref None
    and seed = ref None
    and count = ref 1000
    and signs = ref None
    and sel_rows = ref None
    and m = ref None
    and k = ref 4
    and product3 = ref false
    and prior = ref "uniform"
    and target_prior = ref None
    and withhold = ref ""
    and selection = ref false
    and augment = ref 0
    and grammar = ref "finite"
    and check_mode = ref false
    and incumbents = ref None
    and max_leaves = ref None
    and leaf_weights = ref None
    and neg_prob = ref default_comp.neg_prob
    and maj_prob = ref default_comp.maj_prob
    and null_prob = ref default_comp.null_prob in
    let floats v =
      Array.of_list (List.map float_of_string (String.split_on_char ',' v))
    in
    let rec parse = function
      | [] -> ()
      | "--split" :: v :: r ->
        split := Some (split_of_name v);
        parse r
      | "--seed" :: v :: r ->
        seed := Some (int_of_string v);
        parse r
      | "--count" :: v :: r ->
        count := int_of_string v;
        parse r
      | "--signs" :: v :: r ->
        signs := Some (int_of_string v);
        parse r
      | "--sel-rows" :: v :: r ->
        sel_rows := Some (int_of_string v);
        parse r
      | "--m" :: v :: r ->
        m := Some (int_of_string v);
        parse r
      | "--augment" :: v :: r ->
        augment := int_of_string v;
        parse r
      | "--grammar" :: (("finite" | "compositional") as v) :: r ->
        grammar := v;
        parse r
      | "--check-outputs" :: r ->
        check_mode := true;
        parse r
      | "--incumbents" :: v :: r ->
        incumbents := Some (int_of_string v);
        parse r
      | "--max-leaves" :: v :: r ->
        max_leaves := Some (int_of_string v);
        parse r
      | "--leaf-weights" :: v :: r ->
        leaf_weights := Some (floats v);
        parse r
      | "--neg-prob" :: v :: r ->
        neg_prob := float_of_string v;
        parse r
      | "--maj-prob" :: v :: r ->
        maj_prob := float_of_string v;
        parse r
      | "--null-prob" :: v :: r ->
        null_prob := float_of_string v;
        parse r
      | "--k" :: v :: r ->
        k := int_of_string v;
        parse r
      | "--product3" :: r ->
        product3 := true;
        parse r
      | "--prior" :: v :: r ->
        prior := v;
        parse r
      | "--target-prior" :: v :: r ->
        target_prior := Some v;
        parse r
      | "--withhold" :: v :: r ->
        withhold := v;
        parse r
      | "--selection" :: r ->
        selection := true;
        parse r
      | _ ->
        prerr_endline usage;
        exit 2
    in
    parse args;
    let get r default = Option.value !r ~default in
    if !check_mode
    then (
      let signs = get signs 5 in
      run_check_outputs
        ~signs
        ~max_leaves:(get max_leaves 7)
        ~incumbents:(get incumbents signs)
        ~budget:!k;
      exit 0);
    let split =
      match !split with
      | Some s -> s
      | None ->
        prerr_endline usage;
        exit 2
    in
    let seed =
      match split, !seed with
      | _, Some s -> s
      | Train, None -> 1
      | Tune, None -> 2
      | Confirm, None ->
        prerr_endline
          "discovery-gen: the confirm split needs an explicit --seed from its custodian";
        exit 2
    in
    let print header tasks footer =
      print_endline (Yojson.Safe.to_string header);
      List.iter (fun j -> print_endline (Yojson.Safe.to_string j)) tasks;
      print_endline (Yojson.Safe.to_string footer)
    in
    if !grammar = "compositional"
    then (
      if !augment <> 0 || !product3 || !prior <> "uniform" || !target_prior <> None
      then (
        prerr_endline
          "discovery-gen: --augment, --product3 and priors apply to the finite grammar";
        exit 2);
      let withhold_mp =
        match !withhold with
        | "" -> false
        | "majority-product" -> true
        | w ->
          prerr_endline
            ("discovery-gen: compositional --withhold takes majority-product, not " ^ w);
          exit 2
      in
      let max_leaves = get max_leaves default_comp.max_leaves in
      let ds =
        generate_compositional
          { c_split = split
          ; c_seed = seed
          ; c_count = !count
          ; c_signs = get signs default_comp.c_signs
          ; c_m = get m default_comp.c_m
          ; c_sel_rows = get sel_rows default_comp.c_sel_rows
          ; c_incumbents = get incumbents default_comp.c_incumbents
          ; c_k = !k
          ; max_leaves
          ; leaf_weights = get leaf_weights (Array.make max_leaves 1.0)
          ; neg_prob = !neg_prob
          ; maj_prob = !maj_prob
          ; null_prob = !null_prob
          ; withhold_majority_products = withhold_mp
          ; c_selection = !selection
          }
      in
      print ds.c_header ds.c_tasks ds.c_footer)
    else (
      let families = G.default_families @ if !product3 then [ G.Product3 ] else [] in
      let t =
        G.create
          { signs = get signs 5; sel_rows = get sel_rows 4; max_budget = !k; families }
      in
      let ds =
        generate
          t
          { split
          ; seed
          ; count = !count
          ; m = get m 16
          ; k = !k
          ; prior_spec = !prior
          ; target_prior_spec = !target_prior
          ; withhold_spec = !withhold
          ; selection = !selection
          ; augment = !augment
          }
      in
      print ds.header ds.tasks ds.footer)
;;

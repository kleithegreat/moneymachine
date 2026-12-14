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

let uniform next =
  Int64.to_float (Int64.shift_right_logical (next ()) 11) /. 9007199254740992.0
;;

let int_below next n = min (n - 1) (int_of_float (uniform next *. float n))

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

(* Postfix evaluation over truth tables; rejects malformed sequences. *)
let eval_postfix (t : G.t) tokens =
  let n = t.num_states in
  let var_index tok =
    if String.length tok >= 2 && tok.[0] = 'X'
    then (
      match int_of_string_opt (String.sub tok 1 (String.length tok - 1)) with
      | Some i when i >= 1 && i <= t.cfg.signs && tok = Printf.sprintf "X%d" i ->
        Some (i - 1)
      | _ -> None)
    else None
  in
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
  let columns = List.init t.cfg.signs G.var in
  let tasks_and_drivers =
    List.init p.count (fun i ->
      let next = task_stream p.split p.seed i in
      let d = draw_index next gen_prior in
      let rows = draw_rows t next d p.m in
      let scores = G.scores_of_rows t rows in
      let post = G.posterior t ~prior:target_prior ~m:p.m scores in
      let sol = G.solve t p.k post in
      let mask = t.subsets.(sol.best) in
      let set_exprs = G.subset_exprs t mask in
      let sel =
        if p.selection
        then
          [ ( "selection"
            , `List
                (Array.to_list
                   (Array.map (row_json t) (draw_rows t next d t.cfg.sel_rows))) )
          ]
        else []
      in
      let task =
        `Assoc
          ([ "kind", `String "task"
           ; "id", `String (Printf.sprintf "%s-%06d" (split_name p.split) i)
           ; "split", `String (split_name p.split)
           ; "index", `Int i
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
           ; "true_value", `Float (G.v_entry t sol.best d)
           ]
           @ sel)
      in
      task, d)
  in
  let tasks = List.map fst tasks_and_drivers in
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
         ])
  in
  let footer =
    `Assoc
      [ "kind", `String "footer"
      ; "tasks", `Int p.count
      ; "tasks_sha256", `String (sha256_hex lines)
      ]
  in
  { header; tasks; footer; drivers = List.map snd tasks_and_drivers }
;;

let check name cond = if not cond then failwith ("check failed: " ^ name)
let member k j = Yojson.Safe.Util.member k j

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
  Printf.printf "discovery-gen --test: ok\n"
;;

let usage =
  "usage: discovery-gen --split train|tune|confirm [--seed N] [--count N] [--signs N] \
   [--sel-rows S] [--m M] [--k K] [--product3] [--prior SPEC] [--target-prior SPEC] \
   [--withhold LIST] [--selection]\n\
  \  discovery-gen --test"
;;

let () =
  match List.tl (Array.to_list Sys.argv) with
  | [ "--test" ] -> run_tests ()
  | args ->
    let split = ref None
    and seed = ref None
    and count = ref 1000
    and signs = ref 5
    and sel_rows = ref 4
    and m = ref 16
    and k = ref 4
    and product3 = ref false
    and prior = ref "uniform"
    and target_prior = ref None
    and withhold = ref ""
    and selection = ref false in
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
        signs := int_of_string v;
        parse r
      | "--sel-rows" :: v :: r ->
        sel_rows := int_of_string v;
        parse r
      | "--m" :: v :: r ->
        m := int_of_string v;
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
    let families = G.default_families @ if !product3 then [ G.Product3 ] else [] in
    let t =
      G.create { signs = !signs; sel_rows = !sel_rows; max_budget = !k; families }
    in
    let ds =
      generate
        t
        { split
        ; seed
        ; count = !count
        ; m = !m
        ; k = !k
        ; prior_spec = !prior
        ; target_prior_spec = !target_prior
        ; withhold_spec = !withhold
        ; selection = !selection
        }
    in
    print_endline (Yojson.Safe.to_string ds.header);
    List.iter (fun j -> print_endline (Yojson.Safe.to_string j)) ds.tasks;
    print_endline (Yojson.Safe.to_string ds.footer)
;;

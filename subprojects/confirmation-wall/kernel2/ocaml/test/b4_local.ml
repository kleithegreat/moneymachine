(* Step 4 test 1 / step 5 test 13 / step 5a test 1 (B4): every item against an MPFR reference. LOCAL: it
   reads data the Nix sandbox cannot see, so it is an executable and not part of @runtest.

     b4_local.exe REF_DIR OLD_DIR [AUDIT_DIR [LIMIT [SHARD COUNT]]]

   REF_DIR is the NEW MPFR reference (out/<N1|N2|N3>/<name>.json.zst and .bin.zst, each market's mk-*.json,
   SHA256SUMS, manifest.json); OLD_DIR is stage 6's stored glibc reference, never rerun.
   manifest.json must say numeric_policy="mpfr-binary64" and reference_source_sha256 (the frozen source
   tree). Its `machine` names the reference and what B4 asks of it (step 5a test 1's two parts):
   - absent: stage 6 + MPFR (data/stage6/c64-reference-mpfr), built by x4_reference_local with test 12's
     C stub (oracle_stub_sha256) beside raw-sha256.json. Since step 5a, programs with a `sum`, `mean` or
     `std` window are left to the v2 reference and counted; every other item must be bit-identical.
   - "v2": B4's v2 reference, stage 6 + MPFR + SWAG/Chan (reference/replay, `refreplay seal`), with its
     own MPFR binding, refmm_sha256, corpus_sha256 equal to AUDIT_DIR's, and market_exports_sha256 equal to
     each market's mk-*.json in REF_DIR and OLD_DIR. Every item, windows included, must be bit-identical.
   The manifest's old_reference_sha256 pins OLD_DIR/SHA256SUMS, so old evidence cannot move; a v2
   manifest without one is pinned to stage 6's stored hash (decisions, 2026-11-16).
   AUDIT_DIR holds c64-corpus.jsonl and c64-manifest.json (default
   audit/stage6). LIMIT bounds the items taken from each market before sharding (default all). Exit 0 and one summary line when every
   stream compared is bit-identical; exit 1 and the first divergence otherwise. Separately
   prints the count of OLD/NEW stream ITEMS differing, and each old exp/log
   argument whose stored glibc result is not MPFR's AT THAT SAME ARGUMENT.
   Arguments are read from OLD_DIR's argument-node streams, never new-engine
   values. No taint/reach marking or exception from B4's comparison remains.

   Checked first: SHA256SUMS over REF_DIR (covering manifest.json) and OLD_DIR, the corpus's hash against
   its manifest, and the provenance above.

   Builder supplies Mm2_lean.Machine.start : string -> string -> (state,string) result,
   feed : state -> chunk -> state * rows; finish : state -> rows * string,
   chunk/rows as events_support.ml; trace ticks carry probes in program order.
   No new engine export. X4_oracle.eval : int -> int64 -> int64 is TEST-OWNED.

   The conversion of a stage 6 program (DSL version 1, reference/SEMANTICS.md) into a version 2 program is the test's:
   - nodes are the reference's, in its order: the program's lets in order, then the weight, then the prediction's
     condition, each expression's arguments before it, equal nodes interned as the reference's checker interns them
     (a constant by the bits of its value plus +0 and its unit, a convert by its target unit);
   - node i is the let `n<i>`, whose arguments are `ref`s to earlier lets, and the probe `p<i>` is `{"ref":"n<i>"}`;
   - an input is the declared source `s_<name>` (so that `high` and `low` do not take the built-in inputs' names),
     in the unit the reference gives it, a `state` source but the two event counts, which are `flow`;
   - `hours` is `ticks`, the program's tick is 3600 seconds, and `hours_since(c)` is
     `mul(ticks_since(c), const 1 [h/tick])`;
   - parameters keep their JSON numbers.
   The market is the reference's export (mk-*.json) as observations of coin `c<i>`: a funding row's rate and premium,
   a bar's open, high, low, close and volume, and an event count, each at its event time and at its reference
   `known` less the reference's delta, since the reference's tick at H reads what is known by H + delta and version
   2's reads what is known by H. The horizon is [0, the last tick + 1 ms). Events of a slot the market does not bind
   are not given, so a program that reads one meets `start`'s E_UNKNOWN_INPUT where the reference met
   R_INPUT_UNAVAILABLE. *)

open Events_support
module J = Yojson.Safe

let hour = 3_600_000L
let fail fmt = Printf.ksprintf failwith fmt

let sha256_of path =
  let status, out = command "sha256sum" [ path ] in
  if status <> Unix.WEXITED 0 then fail "sha256sum failed on %s" path;
  List.hd (String.split_on_char ' ' out)
;;

let u64 = function
  | `Int i -> Int64.of_int i
  | `Intlit text -> Int64.of_string ("0u" ^ text)
  | _ -> failwith "expected an integer"
;;

let int_of = function
  | `Int i -> i
  | _ -> failwith "expected a small integer"
;;

let bits_float value = Int64.float_of_bits (u64 value)

let items = function
  | `List values -> values
  | _ -> failwith "expected an array"
;;

let member = J.Util.member

let number = function
  | `Float f -> f
  | `Int i -> float_of_int i
  | `Intlit text -> float_of_string text
  | _ -> failwith "expected a number"
;;

let units_of_name =
  [ "funding", "1/h"
  ; "premium", "1"
  ; "open", "usd/coin"
  ; "high", "usd/coin"
  ; "low", "usd/coin"
  ; "close", "usd/coin"
  ; "volume", "coin"
  ; "forum_posts", "ev"
  ; "gov_proposals", "ev"
  ]
;;

let bases = [ "usd"; "coin"; "h"; "d"; "y"; "ev" ]

let index_of value list =
  let rec go i = function
    | [] -> failwith "no such base unit"
    | x :: rest -> if x = value then i else go (i + 1) rest
  in
  go 0 list
;;

let canonical_unit text =
  let text = String.concat "" (String.split_on_char ' ' text) in
  let product factors =
    let exponents = Array.make 6 0 in
    if factors <> "1"
    then
      List.iter
        (fun factor ->
           let name, power =
             match String.split_on_char '^' factor with
             | [ name ] -> name, 1
             | [ name; power ] -> name, int_of_string power
             | _ -> failwith "unit"
           in
           let i = index_of name bases in
           exponents.(i) <- exponents.(i) + power)
        (String.split_on_char '*' factors);
    exponents
  in
  let exponents =
    match String.split_on_char '/' text with
    | [ numerator ] -> product numerator
    | [ numerator; denominator ] ->
      Array.map2 ( - ) (product numerator) (product denominator)
    | _ -> failwith "unit"
  in
  String.concat "," (Array.to_list (Array.map string_of_int exponents))
;;

type compiled =
  { text : string
  ; nodes : int
  ; unbound_slot : bool
  ; transcendentals : (int * int * int) list
  }

let compile ~present program_text =
  let program = J.from_string program_text in
  let table : (string, int) Hashtbl.t = Hashtbl.create 64 in
  let nodes : string list ref = ref [] in
  let count = ref 0 in
  let lets : (string * int) list ref = ref [] in
  let used : string list ref = ref [] in
  let transcendentals = ref [] in
  let intern key expression =
    match Hashtbl.find_opt table key with
    | Some i -> i
    | None ->
      let i = !count in
      incr count;
      Hashtbl.add table key i;
      nodes := expression :: !nodes;
      i
  in
  let reference i = Printf.sprintf {|{"ref":"n%d"}|} i in
  let rec walk = function
    | `Assoc fields ->
      let field name = List.assoc name fields in
      if List.mem_assoc "input" fields
      then (
        let name = J.Util.to_string (field "input") in
        if not (List.mem name !used) then used := !used @ [ name ];
        intern ("i:" ^ name) (Printf.sprintf {|{"input":"s_%s"}|} name))
      else if List.mem_assoc "const" fields
      then (
        let value = field "const" in
        let unit = J.Util.to_string (field "unit") in
        let bits = Int64.bits_of_float (number value +. 0.0) in
        intern
          (Printf.sprintf "c:%Ld:%s" bits (canonical_unit unit))
          (Printf.sprintf {|{"const":%s,"unit":"%s"}|} (J.to_string value) unit))
      else if List.mem_assoc "param" fields
      then (
        let name = J.Util.to_string (field "param") in
        intern ("p:" ^ name) (Printf.sprintf {|{"param":"%s"}|} name))
      else if List.mem_assoc "ref" fields
      then List.assoc (J.Util.to_string (field "ref")) !lets
      else (
        let op = J.Util.to_string (field "op") in
        let args = List.map walk (items (field "args")) in
        let arguments = String.concat "," (List.map reference args) in
        let numbers = String.concat "," (List.map string_of_int args) in
        match op with
        | "hours_since" ->
          intern
            (Printf.sprintf "o:%s:%s" op numbers)
            (Printf.sprintf
               {|{"op":"mul","args":[{"op":"ticks_since","args":[%s]},{"const":1.0,"unit":"h/tick"}]}|}
               arguments)
        | _ when List.mem_assoc "hours" fields ->
          let hours = int_of (field "hours") in
          intern
            (Printf.sprintf "o:%s:h%d:%s" op hours numbers)
            (Printf.sprintf {|{"op":"%s","args":[%s],"ticks":%d}|} op arguments hours)
        | _ when List.mem_assoc "to" fields ->
          let target = J.Util.to_string (field "to") in
          intern
            (Printf.sprintf "o:%s:to%s:%s" op (canonical_unit target) numbers)
            (Printf.sprintf {|{"op":"%s","args":[%s],"to":"%s"}|} op arguments target)
        | _ ->
          let i =
            intern
              (Printf.sprintf "o:%s:%s" op numbers)
              (Printf.sprintf {|{"op":"%s","args":[%s]}|} op arguments)
          in
          (match op, args with
           | ("exp" | "log"), [ argument ] ->
             let item = i, (if op = "exp" then 0 else 1), argument in
             if not (List.mem item !transcendentals)
             then transcendentals := item :: !transcendentals
           | _ -> ());
          i)
    | _ -> failwith "expected an expression"
  in
  let params =
    match member "params" program with
    | `Assoc entries ->
      List.map
        (fun (name, spec) ->
           Printf.sprintf
             {|{"name":"%s","value":%s,"unit":"%s"}|}
             name
             (J.to_string (member "value" spec))
             (J.Util.to_string (member "unit" spec)))
        entries
    | _ -> []
  in
  (match member "let" program with
   | `Assoc entries ->
     List.iter
       (fun (name, expression) -> lets := (name, walk expression) :: !lets)
       entries
   | _ -> ());
  ignore (walk (member "weight" program) : int);
  (match member "prediction" program with
   | `Assoc _ as prediction -> ignore (walk (member "condition" prediction) : int)
   | _ -> ());
  let nodes = List.rev !nodes in
  let slot_of name =
    match name with
    | "forum_posts" -> Some 0
    | "gov_proposals" -> Some 1
    | _ -> None
  in
  let unbound_slot =
    List.exists
      (fun name ->
         match slot_of name with
         | Some slot -> not (List.mem slot present)
         | None -> false)
      !used
  in
  let sources =
    List.map
      (fun name ->
         Printf.sprintf
           {|{"name":"s_%s","unit":"%s"}|}
           name
           (List.assoc name units_of_name))
      !used
  in
  let lets_json =
    List.mapi
      (fun i expression -> Printf.sprintf {|{"name":"n%d","is":%s}|} i expression)
      nodes
  in
  let probes =
    List.mapi (fun i _ -> Printf.sprintf {|{"name":"p%d","is":%s}|} i (reference i)) nodes
  in
  let text =
    Printf.sprintf
      {|{"version":2,"tick":3600,"decide_every":1,"leverage":1,"sources":[%s],"params":[%s],"let":[%s],"slots":[],"probes":[%s]}|}
      (String.concat "," sources)
      (String.concat "," params)
      (String.concat "," lets_json)
      (String.concat "," probes)
  in
  { text
  ; nodes = List.length nodes
  ; unbound_slot
  ; transcendentals = List.rev !transcendentals
  }
;;

(* Whether a stage 6 program has a `sum`, `mean` or `std` window, the windows step 5a moves to SWAG + Chan.
   The whole program is searched, so a window the walk above never reaches still counts. *)
let rec has_window = function
  | `Assoc fields ->
    (match List.assoc_opt "op" fields with
     | Some (`String ("sum" | "mean" | "std")) when List.mem_assoc "hours" fields -> true
     | _ -> List.exists (fun (_, value) -> has_window value) fields)
  | `List values -> List.exists has_window values
  | _ -> false
;;

let uses_windows program_text = has_window (J.from_string program_text)

type market =
  { coins : int
  ; ticks : int
  ; header : string
  ; chunks : M.chunk list
  }

let load_market path =
  let mk = J.from_file path in
  let policy = member "policy" mk in
  let delta = Int64.of_int (int_of (member "delta" policy)) in
  let stop = Int64.of_int (int_of (member "end" policy)) in
  let start = int_of (member "w_start" policy) in
  let bar = int_of (member "bar" policy) in
  if start <> 0 then fail "%s: the horizon must start at 0" path;
  List.iter
    (fun interval ->
       match items interval with
       | [ first; last ] ->
         if int_of first <> 0 || Int64.of_int (int_of last) <> stop
         then fail "%s: a coin lists late or ends" path
       | _ -> failwith "interval")
    (items (member "intervals" mk));
  let coins = List.length (items (member "intervals" mk)) in
  let steps =
    if Int64.to_int stop >= 2 * bar
    then ((Int64.to_int stop - (2 * bar)) / bar) + 1
    else 0
  in
  let ticks = 1 + (steps * (bar / Int64.to_int hour)) in
  let horizon_end = Int64.add (Int64.mul (Int64.of_int (ticks - 1)) hour) 1L in
  let present = List.map int_of (items (member "present" mk)) in
  let source_names =
    [ "funding"; "premium"; "open"; "high"; "low"; "close"; "volume" ]
    @ List.map (fun slot -> if slot = 0 then "forum_posts" else "gov_proposals") present
  in
  let observation_specs =
    List.mapi
      (fun i name ->
         Printf.sprintf
           {|{"name":"s_%s","unit":"%s","kind":"%s","lag":0}|}
           name
           (List.assoc name units_of_name)
           (if i >= 7 then "flow" else "state"))
      source_names
  in
  let coin_specs =
    List.mapi
      (fun i sz ->
         Printf.sprintf
           {|{"name":"c%d","sz_decimals":%d,"figures":5,"decimals":%d,"tiers":[{"from":"0","max_leverage":10}]}|}
           i
           (int_of sz)
           (6 - int_of sz))
      (items (member "sz_decimals" (member "venue" mk)))
  in
  let header =
    Printf.sprintf
      {|{"horizon":{"start":0,"end":%Ld},"venue":{"fill":"optimistic","lambda":0,"delta":0,"stale":60000,"cap":"10000","minimum":"10"},"cash":"10000","coins":[%s],"fees":[{"from":0,"tier":"base","maker":"0.00015","taker":"0.00045"}],"sources":{"listings":{"lag":0},"funding":{"encoding":"string","lag":0,"late":1000},"quotes":{"encoding":"double"},"trades":{"encoding":"string"},"observations":[%s]},"aliases":{"coins":{},"sources":{}}}|}
      horizon_end
      (String.concat "," coin_specs)
      (String.concat "," observation_specs)
  in
  let observations = ref [] in
  let add ~coin ~source ~time ~known value =
    let known = Int64.sub known delta in
    if known < time
    then fail "%s: a row known before it happened, after the delta is taken off" path;
    if time < horizon_end
    then observations := (time, coin, source, known, value) :: !observations
  in
  List.iter
    (fun row ->
       match items row with
       | [ coin; event; known; rate; premium ] ->
         let coin = int_of coin
         and time = u64 event
         and known = u64 known in
         add ~coin ~source:0 ~time ~known (bits_float rate);
         add ~coin ~source:1 ~time ~known (bits_float premium)
       | _ -> failwith "funding row")
    (items (member "funding" mk));
  List.iter
    (fun row ->
       match items row with
       | [ coin; _open_time; event; known; o; h; l; c; v; _trades ] ->
         let coin = int_of coin
         and time = u64 event
         and known = u64 known in
         List.iteri
           (fun i value -> add ~coin ~source:(2 + i) ~time ~known (bits_float value))
           [ o; h; l; c; v ]
       | _ -> failwith "bar row")
    (items (member "bars" mk));
  List.iter
    (fun row ->
       match items row with
       | [ slot; coin; event; known; count ] ->
         let rec place i = function
           | [] -> None
           | s :: rest -> if s = int_of slot then Some i else place (i + 1) rest
         in
         (match place 0 present with
          | Some position ->
            add
              ~coin:(int_of coin)
              ~source:(7 + position)
              ~time:(u64 event)
              ~known:(u64 known)
              (bits_float count)
          | None -> ())
       | _ -> failwith "event row")
    (items (member "events" mk));
  let ordered =
    List.stable_sort
      (fun (t1, c1, s1, _, _) (t2, c2, s2, _, _) -> compare (t1, c1, s1) (t2, c2, s2))
      (List.rev !observations)
  in
  let events =
    List.map
      (fun (time, coin, source, known, value) ->
         observation ~coin ~source ~known time value)
      ordered
  in
  let rec cut acc current n = function
    | [] -> List.rev (if current = [] then acc else List.rev current :: acc)
    | e :: rest ->
      if n = 20_000
      then cut (List.rev current :: acc) [ e ] 1 rest
      else cut acc (e :: current) (n + 1) rest
  in
  { coins; ticks; header; chunks = List.map chunk (cut [] [] 0 events) }, present
;;

let read_head = Local_support.zstd_prefix

let read_entry ic =
  match input_char ic with
  | '\000' -> None
  | _ -> Some (String.get_int64_le (really_input_string ic 8) 0)
;;

let decode = function
  | "-" -> None
  | "1" -> Some 0x3FF0000000000000L
  | "0" -> Some 0L
  | text when String.length text = 16 -> Some (Int64.of_string ("0x" ^ text))
  | text -> fail "an unreadable probe field %S" text
;;

let show = function
  | None -> "undefined"
  | Some bits -> Printf.sprintf "%016Lx" bits
;;

type walk =
  { mutable current : int64
  ; mutable pending : (string * string array) list
  ; mutable index : int
  }

let compare_item ~market ~name ~nodes ~stream state =
  let ic = Unix.open_process_args_in "zstd" [| "zstd"; "-dc"; stream |] in
  let walker = { current = -1L; pending = []; index = 0 } in
  let flush () =
    if walker.pending <> []
    then (
      if walker.index < market.ticks
      then (
        if walker.current <> Int64.mul (Int64.of_int walker.index) hour
        then fail "%s: tick %d is at %Ld" name walker.index walker.current;
        for node = 0 to nodes - 1 do
          for coin = 0 to market.coins - 1 do
            let expected = read_entry ic in
            let got =
              match List.assoc_opt (Printf.sprintf "c%d" coin) walker.pending with
              | None -> None
              | Some probes ->
                if Array.length probes <> nodes
                then fail "%s: %d probes, %d nodes" name (Array.length probes) nodes;
                decode probes.(node)
            in
            if expected <> got
            then
              fail
                "%s: first divergence at tick %d, node %d, coin %d: the reference has \
                 %s, version 2 has %s"
                name
                walker.index
                node
                coin
                (show expected)
                (show got)
          done
        done);
      walker.index <- walker.index + 1;
      walker.pending <- [])
  in
  let take (rows : M.rows) =
    List.iter
      (fun line ->
         match String.split_on_char '\t' line with
         | "tick" :: time :: coin :: _price :: _world :: _view :: probes ->
           let time = Int64.of_string time in
           if time <> walker.current
           then (
             flush ();
             walker.current <- time);
           walker.pending <- (coin, Array.of_list probes) :: walker.pending
         | _ -> ())
      (lines rows.trace)
  in
  let state =
    List.fold_left
      (fun state next ->
         let state, rows = M.feed state next in
         take rows;
         state)
      state
      market.chunks
  in
  let last, summary = M.finish state in
  take last;
  flush ();
  success (json summary);
  if walker.index <> market.ticks
  then fail "%s: %d ticks read, %d expected" name walker.index market.ticks;
  (match input_char ic with
   | exception End_of_file -> ()
   | _ -> fail "%s: the reference's stream is longer than version 2's" name);
  check "reference decompression succeeds" (Unix.close_process_in ic = Unix.WEXITED 0)
;;

let reference_difference ~market ~name ~compiled ~old_stream ~new_stream =
  let open_stream path = Unix.open_process_args_in "zstd" [| "zstd"; "-dc"; path |] in
  let old_input = open_stream old_stream in
  let new_input = open_stream new_stream in
  let different = ref 0 in
  for tick = 0 to market.ticks - 1 do
    let old_values =
      Array.init compiled.nodes (fun _ ->
        Array.init market.coins (fun _ -> read_entry old_input))
    in
    for node = 0 to compiled.nodes - 1 do
      for coin = 0 to market.coins - 1 do
        if old_values.(node).(coin) <> read_entry new_input then incr different
      done
    done;
    List.iter
      (fun (node, op, argument) ->
         for coin = 0 to market.coins - 1 do
           match old_values.(argument).(coin) with
           | None -> ()
           | Some bits ->
             let rounded = X4_oracle.eval op bits in
             let expected =
               if Int64.logand rounded 0x7FF0000000000000L = 0x7FF0000000000000L
               then None
               else Some rounded
             in
             let glibc = old_values.(node).(coin) in
             if glibc <> expected
             then
               Printf.printf
                 "glibc-argument\t%s\t%d\t%d\t%d\t%s\t%016Lx\t%s\t%s\n%!"
                 name
                 tick
                 coin
                 node
                 (if op = 0 then "exp" else "log")
                 bits
                 (show glibc)
                 (show expected)
         done)
      compiled.transcendentals
  done;
  List.iter
    (fun ic ->
       (match input_char ic with
        | exception End_of_file -> ()
        | _ -> fail "%s: reference stream longer than its tick/node/coin shape" name);
       check "reference decompression succeeds" (Unix.close_process_in ic = Unix.WEXITED 0))
    [ old_input; new_input ];
  !different
;;

type machine =
  | Stage6_mpfr
  | V2

(* stage 6's stored glibc reference, data/stage6/c64-reference/SHA256SUMS (decisions, 2026-11-16). *)
let stage6_sums_sha256 =
  "1d5456ed24b78ba99c13f935c69b1b99fada0211d356a2ec54e75681881229d3"
;;

let markets = [ "N1"; "N2"; "N3" ]

let is_hash text =
  String.length text = 64
  && String.for_all
       (function
         | '0' .. '9' | 'a' .. 'f' -> true
         | _ -> false)
       text
;;

let hash_field provenance key =
  match member key provenance with
  | `String text when is_hash text -> text
  | _ -> fail "missing provenance: %s" key
;;

let market_export dir market =
  let out = Filename.concat (Filename.concat dir "out") market in
  match
    List.filter
      (fun f -> String.length f > 3 && String.sub f 0 3 = "mk-")
      (Array.to_list (Sys.readdir out))
  with
  | [ one ] -> Filename.concat out one
  | _ -> fail "%s must hold exactly one mk-*.json" out
;;

let sha256_text text =
  let file = Filename.temp_file "b4-local" ".txt" in
  Fun.protect
    ~finally:(fun () -> Sys.remove file)
    (fun () ->
       write file text;
       sha256_of file)
;;

(* The reference's provenance (see the head of this file), checked before any item runs. *)
let provenance ~dir ~old_dir ~corpus_sha256 =
  let required file =
    if not (Sys.file_exists (Filename.concat dir file))
    then fail "%s is missing: the reference's run is not finished" file
  in
  List.iter required [ "SHA256SUMS"; "manifest.json" ];
  List.iter (fun root -> Local_support.verify root "SHA256SUMS") [ dir; old_dir ];
  let provenance = J.from_file (Filename.concat dir "manifest.json") in
  let machine =
    match member "machine" provenance with
    | `Null -> Stage6_mpfr
    | `String "v2" -> V2
    | other -> fail "manifest.json names an unknown machine %s" (J.to_string other)
  in
  check
    "B4 requires the MPFR reference, not the old glibc streams"
    (member "numeric_policy" provenance = `String "mpfr-binary64");
  let source = hash_field provenance "reference_source_sha256" in
  let old_pin =
    match machine, member "old_reference_sha256" provenance with
    | V2, `Null -> stage6_sums_sha256
    | _ -> hash_field provenance "old_reference_sha256"
  in
  check
    "stage-6 evidence is pinned"
    (old_pin = sha256_of (Filename.concat old_dir "SHA256SUMS"));
  (match machine with
   | Stage6_mpfr ->
     required "raw-sha256.json";
     check
       "test-12 stub is the reference oracle"
       (hash_field provenance "oracle_stub_sha256"
        = sha256_of
            (Filename.concat (Local_support.kernel ()) "ocaml/test/x4_mpfr_stubs.c"))
   | V2 ->
     let sealed =
       List.map
         (fun line -> String.sub line 66 (String.length line - 66))
         (List.filter
            (fun line -> String.length line > 66)
            (lines (read (Filename.concat dir "SHA256SUMS"))))
     in
     check "SHA256SUMS covers manifest.json" (List.mem "manifest.json" sealed);
     ignore (hash_field provenance "refmm_sha256" : string);
     check
       "the reference's source list is the one it hashed"
       (match member "reference_source" provenance with
        | `String text -> sha256_text text = source
        | _ -> false);
     check
       "the reference ran this corpus"
       (hash_field provenance "corpus_sha256" = corpus_sha256);
     let exports =
       match member "market_exports_sha256" provenance with
       | `Assoc _ as exports -> exports
       | _ -> fail "missing provenance: market_exports_sha256"
     in
     List.iter
       (fun market ->
          let pinned =
            match member market exports with
            | `String text when is_hash text -> text
            | _ -> fail "missing provenance: market_exports_sha256.%s" market
          in
          check
            ("market export pinned: " ^ market)
            (sha256_of (market_export dir market) = pinned);
          check
            ("stage 6 ran the same market: " ^ market)
            (sha256_of (market_export old_dir market) = pinned))
       markets);
  machine
;;

let () =
  let usage () =
    prerr_endline "usage: b4_local.exe REF_DIR OLD_DIR [AUDIT_DIR [LIMIT [SHARD COUNT]]]";
    exit 2
  in
  let dir, old_dir, audit, limit, shard, count =
    match Array.to_list Sys.argv with
    | [ _; dir; old_dir ] -> dir, old_dir, "audit/stage6", max_int, 0, 1
    | [ _; dir; old_dir; audit ] -> dir, old_dir, audit, max_int, 0, 1
    | [ _; dir; old_dir; audit; limit ] -> dir, old_dir, audit, int_of_string limit, 0, 1
    | [ _; dir; old_dir; audit; limit; shard; count ] ->
      dir, old_dir, audit, int_of_string limit, int_of_string shard, int_of_string count
    | _ -> usage ()
  in
  if count <= 0 || shard < 0 || shard >= count then usage ();
  let corpus_path = Filename.concat audit "c64-corpus.jsonl" in
  let manifest = J.from_file (Filename.concat audit "c64-manifest.json") in
  let corpus_sha256 = J.Util.to_string (member "corpus_sha256" manifest) in
  let machine = provenance ~dir ~old_dir ~corpus_sha256 in
  X4_oracle.selfcheck ();
  if sha256_of corpus_path <> corpus_sha256
  then fail "the corpus differs from its manifest";
  let corpus = List.map (fun line -> J.from_string line) (lines (read corpus_path)) in
  let compared = ref 0
  and aborted = ref 0
  and ticks_total = ref 0
  and changed_items = ref 0
  and left_to_v2 = ref 0
  and changed_windows = ref 0 in
  List.iter
    (fun name ->
       let out = Filename.concat (Filename.concat dir "out") name in
       let market, present = load_market (market_export dir name) in
       let taken = ref 0 in
       List.iter
         (fun item ->
            let markets = List.map J.Util.to_string (items (member "markets" item)) in
            if List.mem name markets && !taken < limit
            then (
              let position = !taken in
              incr taken;
              let program = J.Util.to_string (member "program" item) in
              let windows = uses_windows program in
              if position mod count <> shard
              then ()
              else if machine = Stage6_mpfr && windows
              then incr left_to_v2
              else (
                let item_name = J.Util.to_string (member "name" item) in
                let compiled = compile ~present program in
                let stream = Filename.concat out (item_name ^ ".bin.zst") in
                let json_path = Filename.concat out (item_name ^ ".json.zst") in
                let head = read_head json_path 9 in
                let label = name ^ "/" ^ item_name in
                match M.start compiled.text market.header with
                | Error code ->
                  if head = {|{"trace":|}
                  then
                    fail
                      "%s: the reference ran it and version 2's start refused it: %s"
                      label
                      code
                  else if not (compiled.unbound_slot && code = "E_UNKNOWN_INPUT")
                  then
                    fail
                      "%s: the reference did not run it (%s) and start gave %s"
                      label
                      (read_head json_path 80)
                      code
                  else incr aborted
                | Ok state ->
                  if head <> {|{"trace":|}
                  then fail "%s: the reference did not run it and version 2 started" label;
                  compare_item ~market ~name:label ~nodes:compiled.nodes ~stream state;
                  let old_stream =
                    Filename.concat
                      (Filename.concat (Filename.concat old_dir "out") name)
                      (item_name ^ ".bin.zst")
                  in
                  let changed =
                    reference_difference
                      ~market
                      ~name:label
                      ~compiled
                      ~old_stream
                      ~new_stream:stream
                  in
                  changed_items := !changed_items + changed;
                  if windows then changed_windows := !changed_windows + changed;
                  incr compared;
                  ticks_total := !ticks_total + market.ticks)))
         corpus;
       Printf.printf "%s: %d items taken\n%!" name !taken)
    markets;
  let reference, short =
    match machine with
    | Stage6_mpfr -> "stage 6 + MPFR", "MPFR"
    | V2 -> "the v2 reference (stage 6 + MPFR + SWAG/Chan)", "v2"
  in
  Printf.printf
    "b4 against %s: shard %d of %d: %d streams bit-identical over %d ticks, %d refused \
     alike by start and the reference, %d with sum/mean/std left to the v2 reference\n"
    reference
    shard
    count
    !compared
    !ticks_total
    !aborted
    !left_to_v2;
  Printf.printf
    "stage6-vs-%s: %d stream items differ, %d of them in programs with sum/mean/std \
     (reported separately from arguments)\n"
    short
    !changed_items
    !changed_windows
;;

(* Replay of the frozen C6.4 corpus through refmm, the Lean reference, into a stored reference
   directory, and the checks of one against another. See wiki/research/confirmation-wall/b4-v2-reference.md for
   the layout and the desktop procedure; the corpus and its markets never enter the Nix sandbox. *)

let fail fmt = Printf.ksprintf failwith fmt
let check what ok = if not ok then fail "check failed: %s" what
let path = Filename.concat

(* Files *)

let read file = In_channel.with_open_bin file In_channel.input_all
let write file text = Out_channel.with_open_bin file (fun oc -> output_string oc text)

let lines text =
  String.split_on_char '\n' text |> List.filter (fun line -> String.trim line <> "")
;;

let rec mkdir_p dir =
  if not (Sys.file_exists dir)
  then (
    mkdir_p (Filename.dirname dir);
    Unix.mkdir dir 0o755)
;;

let rec remove_tree p =
  if Sys.file_exists p
  then
    if Sys.is_directory p
    then (
      Array.iter (fun name -> remove_tree (path p name)) (Sys.readdir p);
      Unix.rmdir p)
    else Sys.remove p
;;

(* Every regular file under [dir], as paths relative to it, in byte order. *)
let files dir =
  let rec walk rel acc =
    let here = if rel = "" then dir else path dir rel in
    Array.fold_left
      (fun acc name ->
         let rel = if rel = "" then name else path rel name in
         if Sys.is_directory (path dir rel) then walk rel acc else rel :: acc)
      acc
      (Sys.readdir here)
  in
  List.sort String.compare (walk "" [])
;;

let sha256_file file =
  In_channel.with_open_bin file (fun ic ->
    let buf = Bytes.create 65536 in
    let rec go ctx =
      match In_channel.input ic buf 0 (Bytes.length buf) with
      | 0 -> Digestif.SHA256.(to_hex (get ctx))
      | n -> go (Digestif.SHA256.feed_bytes ctx ~off:0 ~len:n buf)
    in
    go Digestif.SHA256.empty)
;;

let sha256_string s = Digestif.SHA256.(to_hex (digest_string s))

(* Processes *)

let run ?stdout prog args =
  let out =
    match stdout with
    | Some file -> Unix.openfile file [ O_WRONLY; O_CREAT; O_TRUNC; O_CLOEXEC ] 0o644
    | None -> Unix.dup ~cloexec:true Unix.stderr
  in
  let pid =
    Fun.protect
      ~finally:(fun () -> Unix.close out)
      (fun () ->
         Unix.create_process
           prog
           (Array.of_list (prog :: args))
           Unix.stdin
           out
           Unix.stderr)
  in
  match snd (Unix.waitpid [] pid) with
  | WEXITED 0 -> ()
  | WEXITED n -> fail "%s exited %d" prog n
  | WSIGNALED n | WSTOPPED n -> fail "%s killed by signal %d" prog n
;;

(* A program's standard output, with [input] on its standard input. *)
let capture ?(input = "") prog args =
  let tmp = Filename.temp_file "refreplay" ".in" in
  let out = Filename.temp_file "refreplay" ".out" in
  Fun.protect
    ~finally:(fun () -> List.iter Sys.remove [ tmp; out ])
    (fun () ->
       write tmp input;
       let fd = Unix.openfile tmp [ O_RDONLY; O_CLOEXEC ] 0 in
       let o = Unix.openfile out [ O_WRONLY; O_TRUNC; O_CLOEXEC ] 0o600 in
       let pid =
         Fun.protect
           ~finally:(fun () -> List.iter Unix.close [ fd; o ])
           (fun () ->
              Unix.create_process prog (Array.of_list (prog :: args)) fd o Unix.stderr)
       in
       match snd (Unix.waitpid [] pid) with
       | WEXITED 0 -> read out
       | _ -> fail "%s failed" prog)
;;

let compress source target = run ~stdout:target "zstd" [ "-q"; "-c"; "--"; source ]
let decompress file = capture "zstd" [ "-q"; "-d"; "-c"; "--"; file ]

(* SHA256SUMS in sha256sum's format, so `sha256sum --check --strict` reads it too. *)
let write_sums dir names =
  let names = List.sort String.compare names in
  write
    (path dir "SHA256SUMS")
    (String.concat
       ""
       (List.map (fun name -> sha256_file (path dir name) ^ "  " ^ name ^ "\n") names))
;;

let verify_sums dir =
  let entries = lines (read (path dir "SHA256SUMS")) in
  check "SHA256SUMS is not empty" (entries <> []);
  List.iter
    (fun line ->
       check ("SHA256SUMS line: " ^ line) (String.length line > 66 && line.[64] = ' ');
       let want = String.sub line 0 64 in
       let name = String.sub line 66 (String.length line - 66) in
       check
         ("relative path in SHA256SUMS: " ^ name)
         (Filename.is_relative name && not (List.mem ".." (String.split_on_char '/' name)));
       check ("sha256 of " ^ name) (sha256_file (path dir name) = want))
    entries;
  List.map (fun line -> String.sub line 66 (String.length line - 66)) entries
;;

(* The corpus *)

type item =
  { name : string
  ; program : string
  ; markets : string list
  }

let member = Yojson.Safe.Util.member
let to_string = Yojson.Safe.Util.to_string

let corpus audit =
  let file = path audit "c64-corpus.jsonl" in
  let manifest = Yojson.Safe.from_file (path audit "c64-manifest.json") in
  let corpus_sha256 = to_string (member "corpus_sha256" manifest) in
  check "corpus hash matches its manifest" (sha256_file file = corpus_sha256);
  let items =
    List.map
      (fun line ->
         let j = Yojson.Safe.from_string line in
         let name = to_string (member "name" j) in
         check
           ("safe item name " ^ name)
           (name <> ""
            && Filename.basename name = name
            && name <> "."
            && name <> ".."
            && not (String.contains name '/'));
         { name
         ; program = to_string (member "program" j)
         ; markets = List.map to_string (Yojson.Safe.Util.to_list (member "markets" j))
         })
      (lines (read file))
  in
  let names = List.map (fun i -> i.name) items in
  check
    "item names are unique"
    (List.length (List.sort_uniq compare names) = List.length names);
  corpus_sha256, items
;;

(* Whether a program has a `sum`, `mean` or `std` window, the windows A17 changes. A program
   without one must be bit-identical to stage 6 + MPFR (V2.tickV2_eq_tick). *)
let uses_swag program =
  let rec walk = function
    | `Assoc fields ->
      (match List.assoc_opt "op" fields, List.assoc_opt "hours" fields with
       | Some (`String ("sum" | "mean" | "std")), Some _ -> true
       | _ -> List.exists (fun (_, v) -> walk v) fields)
    | `List xs -> List.exists walk xs
    | _ -> false
  in
  walk (Yojson.Safe.from_string program)
;;

(* Markets: MARKETS/<market>/mk-*.json, exactly one each. *)
let market_file dir market =
  let dir = path dir market in
  match
    List.filter
      (fun name ->
         String.starts_with ~prefix:"mk-" name && Filename.check_suffix name ".json")
      (Array.to_list (Sys.readdir dir))
  with
  | [ name ] -> path dir name
  | _ -> fail "%s must hold exactly one mk-*.json" dir
;;

let corpus_markets items =
  List.sort_uniq String.compare (List.concat_map (fun i -> i.markets) items)
;;

(* refmm-mpfr, as reference/default.nix installs it. *)
type refmm =
  { exe : string
  ; numeric_policy : string
  ; source_sums : string
  }

let refmm dir =
  let exe = path dir "bin/refmm" in
  let share = path dir "share/refmm" in
  check ("refmm at " ^ exe) (Sys.file_exists exe);
  { exe
  ; numeric_policy = String.trim (read (path share "numeric-policy"))
  ; source_sums = path share "SOURCE_SHA256SUMS"
  }
;;

(* Writing a reference *)

(* Items in run order: markets in byte order, then corpus order. Shard [k] of [n] takes every
   n-th, from the k-th. *)
let jobs items markets ~shard ~count =
  List.concat_map
    (fun market ->
       List.filter_map
         (fun i -> if List.mem market i.markets then Some (market, i) else None)
         items)
    markets
  |> List.filteri (fun k _ -> k mod count = shard)
;;

let batch_size = 32

(* Runs [command] ("run" or "run-v2") of [exe] on [jobs], storing OUT/out/<market>/<name>.json.zst
   (and .bin.zst when refmm writes streams) and each market's export. One refmm process per
   market and batch of programs: refmm evaluates each program alone. *)
let replay ~exe ~command ~markets_dir ~out jobs =
  let scratch = path out "scratch" in
  remove_tree scratch;
  mkdir_p scratch;
  let by_market =
    List.fold_left
      (fun acc (market, item) ->
         match acc with
         | (m, xs) :: rest when m = market -> (m, item :: xs) :: rest
         | _ -> (market, [ item ]) :: acc)
      []
      jobs
    |> List.rev_map (fun (m, xs) -> m, List.rev xs)
  in
  List.iter
    (fun (market, items) ->
       let mk = market_file markets_dir market in
       let target = path (path out "out") market in
       mkdir_p target;
       let mk_copy = path target (Filename.basename mk) in
       if not (Sys.file_exists mk_copy) then write mk_copy (read mk);
       let rec go = function
         | [] -> ()
         | items ->
           let batch = List.take batch_size items in
           let programs =
             List.mapi
               (fun k item ->
                  let file = path scratch (Printf.sprintf "p%d.json" k) in
                  write file item.program;
                  file)
               batch
           in
           let list = path scratch "programs.txt" in
           write list (String.concat "\n" programs ^ "\n");
           let outputs = path scratch "out" in
           remove_tree outputs;
           Unix.mkdir outputs 0o755;
           run exe [ command; list; mk; outputs ];
           List.iteri
             (fun k item ->
                let json = path outputs (Printf.sprintf "%d.json" k) in
                check ("refmm verdict for " ^ item.name) (Sys.file_exists json);
                List.iter
                  (fun ext ->
                     let generated = path outputs (Printf.sprintf "%d.%s" k ext) in
                     if Sys.file_exists generated
                     then
                       compress generated (path target (item.name ^ "." ^ ext ^ ".zst")))
                  [ "json"; "bin" ])
             batch;
           go (List.drop batch_size items)
       in
       go items)
    by_market;
  remove_tree scratch
;;

(* Seals OUT: manifest.json and SHA256SUMS over out/ and the manifest, after checking that every
   (market, item) of the corpus has its verdict. Returns SHA256SUMS's own hash. *)
let seal ~out ~manifest ~items ~markets =
  List.iter
    (fun market ->
       List.iter
         (fun i ->
            if List.mem market i.markets
            then
              check
                (Printf.sprintf "%s/%s present" market i.name)
                (Sys.file_exists
                   (path out (Printf.sprintf "out/%s/%s.json.zst" market i.name))))
         items)
    markets;
  write (path out "manifest.json") (Yojson.Safe.pretty_to_string manifest ^ "\n");
  let names = List.map (path "out") (files (path out "out")) @ [ "manifest.json" ] in
  write_sums out names;
  sha256_file (path out "SHA256SUMS")
;;

(* [stage6] is stage 6's stored glibc reference (data/stage6/c64-reference): the hash of its
   SHA256SUMS is recorded as old_reference_sha256, the old evidence B4's diff counts are against,
   so kernel2's b4_local need not assume it. *)
let manifest ~refmm ~corpus_sha256 ~markets ~markets_dir ~stage6 =
  let stage6_sums = path stage6 "SHA256SUMS" in
  check
    ("stage 6's reference has SHA256SUMS: " ^ stage6_sums)
    (Sys.file_exists stage6_sums);
  `Assoc
    [ "numeric_policy", `String refmm.numeric_policy
    ; "machine", `String "v2"
    ; "windows", `String "sum, mean, std: SWAG + Chan (KERNEL.md A17, Ref/SwagV2.lean)"
    ; "refmm_sha256", `String (sha256_file refmm.exe)
    ; "reference_source_sha256", `String (sha256_file refmm.source_sums)
    ; "reference_source", `String (read refmm.source_sums)
    ; "corpus_sha256", `String corpus_sha256
    ; "old_reference_sha256", `String (sha256_file stage6_sums)
    ; ( "market_exports_sha256"
      , `Assoc
          (List.map
             (fun m -> m, `String (sha256_file (market_file markets_dir m)))
             markets) )
    ]
;;

(* Comparing a reference with another *)

type comparison =
  { equal_plain : int (* items without sum/mean/std, bit-identical *)
  ; differ_plain : (string * string) list (* the same, differing: B4 part 1 fails *)
  ; equal_swag : int
  ; differ_swag : int
    (* items with sum/mean/std whose streams moved: printed, not judged *)
  }

let compare_refs ~v2 ~old ~items ~markets =
  let read_item dir market name ext =
    let file = path dir (Printf.sprintf "out/%s/%s.%s.zst" market name ext) in
    if Sys.file_exists file then Some (decompress file) else None
  in
  List.fold_left
    (fun acc market ->
       check
         ("market export unchanged: " ^ market)
         (read (market_file (path v2 "out") market)
          = read (market_file (path old "out") market));
       List.fold_left
         (fun acc i ->
            if not (List.mem market i.markets)
            then acc
            else (
              let same =
                List.for_all
                  (fun ext ->
                     read_item v2 market i.name ext = read_item old market i.name ext)
                  [ "json"; "bin" ]
              in
              match uses_swag i.program, same with
              | false, true -> { acc with equal_plain = acc.equal_plain + 1 }
              | false, false ->
                { acc with differ_plain = (market, i.name) :: acc.differ_plain }
              | true, true -> { acc with equal_swag = acc.equal_swag + 1 }
              | true, false -> { acc with differ_swag = acc.differ_swag + 1 }))
         acc
         items)
    { equal_plain = 0; differ_plain = []; equal_swag = 0; differ_swag = 0 }
    markets
;;

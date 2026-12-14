(* Integration tests of the deployer in the flake, ported from ops/test-workloads.sh (plan, step 1a, points 1 to 5).
   Run from the repository root (nix run .#workload-tests) with nix, git and jq on PATH. It drives the flake from outside;
   nothing reaches the cluster or the registry. Each case prints ok or FAIL; the program exits nonzero on any FAIL.

   Deployment children (the flake's apply and push apps) run with a minimal environment: HOME, TMPDIR
   and STUBLOG in a private scratch directory, and PATH = stubs. The stubs (kubectl, skopeo, nix, git) are symlinks to
   this binary, which acts as a stub when run under one of those names and never executes the real tool; outside the harness
   (no STUBLOG or MM_WORKLOAD_STUB) a stub refuses.

   INTERFACE ASSUMED (unchanged from the shell script):
   - `.#manifests` (packages.x86_64-linux.manifests): a directory with one `<name>.json` per workload, each the bare manifest
     with a placeholder digest in the image.
   - `.#apps.x86_64-linux.apply` and `.push`: programs that find `kubectl`, `skopeo`, `nix` and `git` on the caller's PATH and
     read $HOME for ~/.kube/moneymachine-live.yaml and ~/.config/containers/auth.json. `apply <digest> <name>...` runs
     `kubectl -n moneymachine-live apply -f -` with KUBECONFIG=$HOME/.kube/moneymachine-live.yaml. `push` carries the flake's
     own revision (its short form is the first 7 characters), refuses a tree with none before running anything, runs
     `nix build ... --print-out-paths` for the image, then `skopeo copy --digestfile <file> ... docker://<registry>:<rev>`.
   - `ops/check-workloads.nix`: the boundary check over a directory of manifests: exit 0 if every clause holds, else nonzero
     naming the offending workload. Flake checks `workload-boundaries` and `volume-table` (the table against
     `volumes` in ops/ocaml/mirror.ml). *)

(* ---- stub mode: must run before anything else ---- *)

let stub_names = [ "kubectl"; "skopeo"; "nix"; "git" ]

let stub name =
  let dir =
    match Sys.getenv_opt "STUBLOG", Sys.getenv_opt "MM_WORKLOAD_STUB" with
    | Some d, Some "1"
      when (not (Filename.is_relative d)) && Sys.file_exists d && Sys.is_directory d -> d
    | _ ->
      prerr_endline (name ^ ": workload-test stub run outside its harness; refusing");
      exit 97
  in
  let put flag file text =
    Out_channel.with_open_gen
      [ Open_wronly; Open_creat; Open_binary; flag ]
      0o600
      file
      (fun oc -> Out_channel.output_string oc text)
  in
  let args = List.tl (Array.to_list Sys.argv) in
  let line =
    if args = [] then "<>" else String.concat "" (List.map (fun a -> "<" ^ a ^ ">") args)
  in
  put Open_append (Filename.concat dir (name ^ ".args")) (line ^ "\n");
  if Sys.getenv_opt "MM_FAIL_TOOL" = Some name then exit 33;
  (match name with
   | "kubectl" ->
     put
       Open_append
       (Filename.concat dir "kubectl.config")
       (Option.value ~default:"" (Sys.getenv_opt "KUBECONFIG") ^ "\n");
     let input = In_channel.input_all stdin in
     put Open_trunc (Filename.concat dir "kubectl.stdin") input
   | "skopeo" ->
     let rec go = function
       | "--digestfile" :: (f :: _ as rest) ->
         put Open_trunc f "sha256:feedfeedfeed\n";
         go rest
       | _ :: rest -> go rest
       | [] -> ()
     in
     go args
   | "nix" -> print_string "/nix/store/fake-image\n"
   | "git" ->
     (match args with
      | "rev-parse" :: _ -> print_string "deadbee\n"
      | _ -> ())
   | _ -> ());
  exit 0
;;

let () =
  let b = Filename.basename Sys.argv.(0) in
  if List.mem b stub_names then stub b
;;

(* ---- helpers ---- *)

let starts_with ~prefix s = String.starts_with ~prefix s

let index_of s sub =
  let n = String.length sub
  and m = String.length s in
  let rec go i =
    if i + n > m then None else if String.sub s i n = sub then Some i else go (i + 1)
  in
  go 0
;;

let contains s sub = index_of s sub <> None

let strip_nl s =
  let n = ref (String.length s) in
  while !n > 0 && s.[!n - 1] = '\n' do
    decr n
  done;
  String.sub s 0 !n
;;

let last_lines n s =
  let ls = String.split_on_char '\n' (strip_nl s) in
  let len = List.length ls in
  List.filteri (fun i _ -> i >= len - n) ls
;;

let count_char c s = String.fold_left (fun n ch -> if ch = c then n + 1 else n) 0 s

let exists p =
  match Unix.lstat p with
  | _ -> true
  | exception Unix.Unix_error _ -> false
;;

let is_dir p =
  try Sys.is_directory p with
  | Sys_error _ -> false
;;

let is_exe p =
  match Unix.stat p with
  | { Unix.st_kind = Unix.S_REG; _ } ->
    (try
       Unix.access p [ Unix.X_OK ];
       true
     with
     | Unix.Unix_error _ -> false)
  | _ -> false
  | exception Unix.Unix_error _ -> false
;;

let read_file p = In_channel.with_open_bin p In_channel.input_all

let read_opt p =
  try read_file p with
  | Sys_error _ -> ""
;;

let write ?(append = false) ?(perm = 0o644) p text =
  Out_channel.with_open_gen
    [ Open_wronly; Open_creat; Open_binary; (if append then Open_append else Open_trunc) ]
    perm
    p
    (fun oc -> Out_channel.output_string oc text)
;;

let path_dirs =
  String.split_on_char ':' (Option.value ~default:"" (Sys.getenv_opt "PATH"))
  |> List.filter (fun d -> d <> "" && not (Filename.is_relative d))
;;

let which name =
  List.find_map
    (fun d ->
       let p = Filename.concat d name in
       if is_exe p then Some p else None)
    path_dirs
;;

let need name =
  match which name with
  | Some p -> p
  | None ->
    prerr_endline ("workload tests: " ^ name ^ " is not on PATH");
    exit 2
;;

(* the real tools, resolved once from the caller's PATH; the harness never runs anything by bare name *)
let git = need "git"
let nix = need "nix"
let jq = need "jq"

let nix_instantiate =
  match which "nix-instantiate" with
  | Some p -> p
  | None ->
    let p = Filename.concat (Filename.dirname (Unix.realpath nix)) "nix-instantiate" in
    if is_exe p then p else need "nix-instantiate"
;;

(* ---- scratch: one private directory; nothing outside it is ever deleted ---- *)

let scratch = Unix.realpath (Filename.temp_dir "mm-test-workloads." "")
let at = Filename.concat scratch

let rec rm_tree p =
  match Unix.lstat p with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ()
  | { Unix.st_kind = Unix.S_DIR; _ } ->
    (try Unix.chmod p 0o700 with
     | Unix.Unix_error _ -> ());
    Array.iter (fun e -> rm_tree (Filename.concat p e)) (Sys.readdir p);
    Unix.rmdir p
  | _ -> Unix.unlink p
;;

let remove p =
  if p = scratch || starts_with ~prefix:(scratch ^ "/") p
  then rm_tree p
  else failwith ("refusing to delete outside the scratch directory: " ^ p)
;;

let () =
  at_exit (fun () ->
    (try Unix.chdir "/" with
     | Unix.Unix_error _ -> ());
    try remove scratch with
    | _ -> prerr_endline ("workload tests: could not remove " ^ scratch));
  List.iter
    (fun s -> Sys.set_signal s (Sys.Signal_handle (fun _ -> exit 130)))
    [ Sys.sigint; Sys.sigterm; Sys.sighup ]
;;

let rec mkdir_p d =
  if not (Sys.file_exists d)
  then (
    mkdir_p (Filename.dirname d);
    Sys.mkdir d 0o755)
;;

(* ---- processes ---- *)

(* never pass a worktree, index or config override, nor stub settings, to the harness's own children *)
let base_env =
  Unix.environment ()
  |> Array.to_list
  |> List.filter (fun e ->
    not
      (starts_with ~prefix:"GIT_" e
       || starts_with ~prefix:"STUBLOG=" e
       || starts_with ~prefix:"MM_WORKLOAD_STUB=" e))
  |> Array.of_list
;;

let rec wait pid =
  match Unix.waitpid [] pid with
  | _, Unix.WEXITED n -> n
  | _, (Unix.WSIGNALED _ | Unix.WSTOPPED _) -> -1
  | exception Unix.Unix_error (Unix.EINTR, _, _) -> wait pid
;;

(* Runs argv (argv.(0) an absolute path) in cwd with stdin from /dev/null; returns exit code, stdout and stderr (with
   ~merge, stderr goes to stdout and the third is empty). *)
let run ?(env = base_env) ?(merge = false) ~cwd argv =
  let out_p = at "run.out"
  and err_p = at "run.err" in
  let openw p =
    Unix.openfile p [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_TRUNC; Unix.O_CLOEXEC ] 0o600
  in
  let out = openw out_p in
  let err = if merge then out else openw err_p in
  let null = Unix.openfile "/dev/null" [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0 in
  let spawned =
    try
      Unix.chdir cwd;
      Ok (Unix.create_process_env (List.hd argv) (Array.of_list argv) env null out err)
    with
    | Unix.Unix_error (e, _, _) -> Error (Unix.error_message e)
  in
  Unix.close null;
  Unix.close out;
  if not merge then Unix.close err;
  match spawned with
  | Error m -> 127, "", Printf.sprintf "%s: %s" (List.hd argv) m
  | Ok pid ->
    let code = wait pid in
    code, read_file out_p, if merge then "" else read_file err_p
;;

let must ~cwd argv =
  match run ~cwd argv with
  | 0, out, _ -> out
  | code, out, err ->
    failwith (Printf.sprintf "%s: exit %d: %s%s" (String.concat " " argv) code out err)
;;

(* ---- reporting ---- *)

let fails = ref 0
let pass name = Printf.printf "ok   %s\n%!" name

let fail name details =
  incr fails;
  Printf.printf "FAIL %s\n%!" name;
  List.iter (fun d -> Printf.printf "       %s\n%!" d) details
;;

let check ?fail_as ok name details =
  if ok then pass name else fail (Option.value ~default:name fail_as) details
;;

(* ---- JSON ---- *)

let load p =
  try Some (Yojson.Safe.from_file p) with
  | _ -> None
;;

let member k (j : Yojson.Safe.t) : Yojson.Safe.t option =
  match j with
  | `Assoc l -> List.assoc_opt k l
  | _ -> None
;;

let index i (j : Yojson.Safe.t) : Yojson.Safe.t option =
  match j with
  | `List l -> if i >= 0 then List.nth_opt l i else None
  | _ -> None
;;

let get (j : Yojson.Safe.t) steps : Yojson.Safe.t option =
  List.fold_left
    (fun acc s ->
       Option.bind acc (fun j ->
         match s with
         | `K k -> member k j
         | `I i -> index i j))
    (Some j)
    steps
;;

(* jq -S: keys sorted, every number a double *)
let rec norm (j : Yojson.Safe.t) : Yojson.Safe.t =
  match j with
  | `Assoc l ->
    `Assoc
      (List.stable_sort
         (fun (a, _) (b, _) -> String.compare a b)
         (List.map (fun (k, v) -> k, norm v) l))
  | `List l -> `List (List.map norm l)
  | `Int n -> `Float (float_of_int n)
  | `Intlit s -> `Float (float_of_string s)
  | other -> other
;;

let truthy (j : Yojson.Safe.t option) =
  match j with
  | None | Some `Null | Some (`Bool false) -> false
  | Some _ -> true
;;

(* jq -S -e: the normalised value, or None where jq -e fails *)
let jq_e j = if truthy j then Option.map norm j else None

let show = function
  | Some j -> Yojson.Safe.to_string j
  | None -> "(none)"
;;

(* ---- deployment children: only stubs, private HOME ---- *)

let names = [ "sources"; "datalayer"; "ws"; "vault"; "mirror"; "mirror-verify" ]
let registry = "git.home.lab/admin/moneymachine"
let stubs = at "stubs"
let log = at "log"
let home = at "home"
let tmp = at "tmp"
let logged = Filename.concat log

let () =
  let self = Unix.realpath Sys.executable_name in
  Sys.mkdir stubs 0o700;
  List.iter (fun n -> Unix.symlink self (Filename.concat stubs n)) stub_names
;;

let deploy_env =
  [| "PATH=" ^ stubs
   ; "HOME=" ^ home
   ; "TMPDIR=" ^ tmp
   ; "STUBLOG=" ^ log
   ; "MM_WORKLOAD_STUB=1"
  |]
;;

let newlog () =
  List.iter
    (fun d ->
       remove d;
       Sys.mkdir d 0o700)
    [ log; home; tmp ]
;;

let deploy ?(merge = false) ?fail_tool argv =
  let env =
    match fail_tool with
    | None -> deploy_env
    | Some tool -> Array.append deploy_env [| "MM_FAIL_TOOL=" ^ tool |]
  in
  run ~env ~merge ~cwd:home argv
;;

let nonempty p =
  match Unix.stat p with
  | { Unix.st_size; _ } -> st_size > 0
  | exception Unix.Unix_error _ -> false
;;

(* the program of a flake app, built (nix eval alone does not build it); None on any failure *)
let eval_err = ref ""

let app_program dir attr =
  let nix_safe = String.for_all (fun ch -> not (String.contains "\"\\$\n" ch)) dir in
  if not nix_safe
  then (
    eval_err := "path unsafe to splice into a Nix expression: " ^ dir;
    None)
  else (
    let code, out, err =
      run ~cwd:dir [ nix; "eval"; "--raw"; ".#apps.x86_64-linux." ^ attr ^ ".program" ]
    in
    eval_err := err;
    let path = strip_nl out in
    if code <> 0 || path = ""
    then None
    else (
      let expr =
        Printf.sprintf
          {|let f = builtins.getFlake "git+file://%s"; in f.inputs.nixpkgs.legacyPackages.x86_64-linux.runCommand "app-built" { p = f.apps.x86_64-linux.%s.program; } "echo $p > $out"|}
          dir
          attr
      in
      let code, _, err =
        run ~cwd:dir [ nix; "build"; "--no-link"; "--impure"; "--expr"; expr ]
      in
      eval_err := !eval_err ^ err;
      if code = 0 && starts_with ~prefix:"/nix/store/" path && is_exe path
      then Some path
      else None))
;;

let repo = strip_nl (must ~cwd:(Sys.getcwd ()) [ git; "rev-parse"; "--show-toplevel" ])

(* ---- 1. apply sends the built manifests, by digest ---- *)

(* The flake's own `.#manifests`, which the boundary check (3) judges; the Python they were first checked against is
   gone (wiki/cluster.md). *)
let manifests_dir =
  match
    run ~cwd:repo [ nix; "build"; "--no-link"; "--print-out-paths"; ".#manifests" ]
  with
  | 0, out, _ when is_dir (strip_nl out) -> Some (strip_nl out)
  | _, out, err ->
    fail "1. .#manifests builds" (last_lines 3 (out ^ err));
    None
;;

(* a built manifest with every "image" string set to the registry's image at sha256:0 *)
let expected name =
  let rec image (j : Yojson.Safe.t) : Yojson.Safe.t =
    match j with
    | `Assoc l ->
      `Assoc
        (List.map
           (fun (k, v) ->
              match k, v with
              | "image", `String _ -> k, `String (registry ^ "@sha256:0")
              | _ -> k, image v)
           l)
    | `List l -> `List (List.map image l)
    | other -> other
  in
  Option.bind manifests_dir (fun d ->
    Option.map image (load (Filename.concat d (name ^ ".json"))))
;;

let app_apply, apply_ok, app_json =
  newlog ();
  match app_program repo "apply" with
  | None ->
    fail "1. the flake's apply app exists" (last_lines 2 !eval_err);
    None, false, None
  | Some p ->
    let code, out, _ = deploy ~merge:true (p :: "sha256:0" :: names) in
    let sent = code = 0 && nonempty (logged "kubectl.stdin") in
    if not sent then fail "1. the flake's apply sent a List" (last_lines 3 out);
    Some p, sent, if sent then load (logged "kubectl.stdin") else None
;;

let () =
  if apply_ok
  then (
    let envelope =
      match app_json with
      | Some (`Assoc l) -> Some (norm (`Assoc (List.remove_assoc "items" l)))
      | _ -> None
    in
    check
      (envelope
       = Some (norm (`Assoc [ "apiVersion", `String "v1"; "kind", `String "List" ])))
      "1a. apply sends one v1 List"
      [ show envelope ];
    let items = Option.bind app_json (member "items") in
    let count =
      match items with
      | Some (`List l) -> Some (List.length l)
      | _ -> None
    in
    check
      (count = Some 6)
      "1b. the list holds six items"
      [ Option.fold ~none:"null" ~some:string_of_int count ];
    List.iteri
      (fun i name ->
         let a = jq_e (expected name)
         and b = jq_e (Option.bind items (index i)) in
         check
           (a <> None && a = b)
           (Printf.sprintf "1c. item %d is .#manifests' %s at the digest" i name)
           [])
      names;
    (* the mirror's two jobs run the OCaml mirror (ops/ocaml/mirror.ml), not a Python program *)
    List.iter
      (fun (name, want) ->
         let command =
           Option.bind (expected name) (fun j ->
             get
               j
               [ `K "spec"
               ; `K "jobTemplate"
               ; `K "spec"
               ; `K "template"
               ; `K "spec"
               ; `K "containers"
               ; `I 0
               ; `K "command"
               ])
         in
         check
           (command = Some (`List (List.map (fun a -> `String a) want)))
           (Printf.sprintf "1d. %s runs `%s`" name (String.concat " " want))
           [ show command ])
      [ "mirror", [ "mirror"; "mirror" ]; "mirror-verify", [ "mirror"; "verify" ] ];
    let args = strip_nl (read_opt (logged "kubectl.args"))
    and conf = strip_nl (read_opt (logged "kubectl.config")) in
    check
      ~fail_as:"1e. kubectl applies the list from stdin in the live namespace"
      (args = "<-n><moneymachine-live><apply><-f><->"
       && conf = Filename.concat home ".kube/moneymachine-live.yaml")
      "1e. kubectl applies the list from stdin in the live namespace, under \
       ~/.kube/moneymachine-live.yaml"
      [ args; conf ])
  else fail "1. the flake's apply output (missing)" []
;;

(* ---- 2. The volume table equals mirror.ml's volumes (flake check volume-table) ---- *)

let t = at "t"

(* Only the tracked build inputs needed for the fixture's volume check and image drv. *)
let fresh () =
  try
    remove t;
    Sys.mkdir t 0o755;
    let files =
      String.split_on_char
        '\000'
        (must
           ~cwd:repo
           [ git
           ; "ls-files"
           ; "-z"
           ; "--"
           ; "flake.nix"
           ; "flake.lock"
           ; "ops/*.nix"
           ; "ops/deploy"
           ; "ops/ocaml/mirror.ml"
           ; "venue/sources.toml"
           ; "venue/sources/datalayer.json"
           ; "recorder"
           ])
      |> List.filter (fun f -> f <> "")
    in
    List.iter
      (fun rel ->
         let src = Filename.concat repo rel
         and dst = Filename.concat t rel in
         mkdir_p (Filename.dirname dst);
         match Unix.lstat src with
         | { Unix.st_kind = Unix.S_REG; st_perm; _ } ->
           write
             ~perm:(if st_perm land 0o111 <> 0 then 0o755 else 0o644)
             dst
             (read_file src)
         | { Unix.st_kind = Unix.S_LNK; _ } ->
           let target = Unix.readlink src in
           if not (Filename.is_relative target) then failwith ("absolute symlink: " ^ rel);
           Unix.symlink target dst
         | _ -> failwith ("not a regular file or symlink: " ^ rel))
      files;
    let g args = ignore (must ~cwd:t (git :: args)) in
    g [ "init"; "-q" ];
    g [ "add"; "-A" ];
    g
      [ "-c"
      ; "user.name=t"
      ; "-c"
      ; "user.email=t@t"
      ; "-c"
      ; "commit.gpgsign=false"
      ; "-c"
      ; "core.hooksPath=/dev/null"
      ; "commit"
      ; "-q"
      ; "--no-verify"
      ; "-m"
      ; "fixture"
      ];
    true
  with
  | Failure m | Sys_error m ->
    prerr_endline ("fixture: " ^ m);
    false
  | Unix.Unix_error (e, f, a) ->
    prerr_endline (Printf.sprintf "fixture: %s %s: %s" f a (Unix.error_message e));
    false
;;

(* rewrites a file of the fixture, refusing one that resolves outside it *)
let edit_inside rel f =
  try
    let p = Unix.realpath (Filename.concat t rel) in
    if not (starts_with ~prefix:(Unix.realpath t ^ "/") p)
    then failwith ("refusing to edit outside the fixture: " ^ rel);
    write p (f (read_file p));
    true
  with
  | Failure m | Sys_error m ->
    prerr_endline m;
    false
  | Unix.Unix_error (e, _, _) ->
    prerr_endline (rel ^ ": " ^ Unix.error_message e);
    false
;;

let edit_lines rel f =
  edit_inside rel (fun s ->
    String.concat "\n" (List.concat_map f (String.split_on_char '\n' s)))
;;

let build args =
  match run ~cwd:t [ git; "add"; "-A" ] with
  | 0, _, _ -> run ~merge:true ~cwd:t (nix :: "build" :: "--no-link" :: args)
  | code, out, err -> code, out ^ err, ""
;;

(* nix's refusal for a missing attribute (as the script's grep) *)
let says_missing ~table out =
  contains out "does not provide attribute"
  || (table
      && List.exists
           (fun l ->
              let key = "attribute 'volume-table' " in
              match index_of l key with
              | Some i ->
                let r = i + String.length key in
                contains (String.sub l r (String.length l - r)) " missing"
              | None -> false)
           (String.split_on_char '\n' out))
;;

let () =
  let volume_table = ".#checks.x86_64-linux.volume-table" in
  let mirror = "ops/ocaml/mirror.ml" in
  let original = read_opt (Filename.concat repo mirror) in
  let changed () = read_opt (Filename.concat t mirror) <> original in
  if not (fresh ())
  then (
    fail "fixture" [];
    exit 1);
  let code, out, _ = build [ volume_table ] in
  check (code = 0) "2a. volume-table passes on this tree" (last_lines 3 out);
  let agent = "  ; \"agent\", \"data/agent\"" in
  ignore
    (edit_lines mirror (fun l ->
       if l = agent then [ l; "  ; \"extra\", \"data/extra\"" ] else [ l ]));
  if not (changed ())
  then fail "2b. mutation applied (a volume added to mirror.ml's volumes)" [];
  let name = "2b. volume-table rejects a volume the mirror has and the table lacks" in
  (match build [ volume_table ] with
   | 0, _, _ -> fail name []
   | _, out, _ ->
     check ~fail_as:"2b. volume-table exists" (not (says_missing ~table:true out)) name []);
  ignore (fresh ());
  ignore
    (edit_lines mirror (fun l ->
       if l = "  ; \"thesis\", \"data/thesis\"" then [] else [ l ]));
  if not (changed ())
  then fail "2c. mutation applied (a volume removed from mirror.ml's volumes)" [];
  let name = "2c. volume-table rejects a volume the table has and the mirror lacks" in
  match build [ volume_table ] with
  | 0, _, _ -> fail name []
  | _, out, _ ->
    check ~fail_as:"2c. volume-table exists" (not (says_missing ~table:false out)) name []
;;

(* ---- 3. The boundaries ---- *)

let check_dir d =
  let code, out, _ =
    run
      ~merge:true
      ~cwd:repo
      [ nix_instantiate
      ; "--eval"
      ; "--strict"
      ; "ops/check-workloads.nix"
      ; "--argstr"
      ; "dir"
      ; d
      ]
  in
  code, out
;;

(* copies a flat directory of regular files into a fresh writable dst inside the scratch directory *)
let copy_flat src dst =
  remove dst;
  Sys.mkdir dst 0o755;
  Array.iter
    (fun e ->
       let s = Filename.concat src e in
       match Unix.lstat s with
       | { Unix.st_kind = Unix.S_REG; _ } -> write (Filename.concat dst e) (read_file s)
       | _ -> failwith ("not a regular file: " ^ s))
    (Sys.readdir src)
;;

let base = at "base"
let base_ok = ref false

let () =
  let code, out, _ =
    run
      ~merge:true
      ~cwd:repo
      [ nix; "build"; "--no-link"; ".#checks.x86_64-linux.workload-boundaries" ]
  in
  check (code = 0) "3a. workload-boundaries passes on this tree" (last_lines 3 out);
  let _, out, err =
    run ~cwd:repo [ nix; "build"; "--no-link"; "--print-out-paths"; ".#manifests" ]
  in
  let built = strip_nl out in
  if built = "" || (not (starts_with ~prefix:"/nix/store/" built)) || not (is_dir built)
  then fail "3b. .#manifests builds" (last_lines 2 err)
  else (
    let have = List.sort compare (Array.to_list (Sys.readdir built)) in
    let want = List.sort compare (List.map (fun n -> n ^ ".json") names) in
    if have <> want
    then fail "3b. .#manifests holds exactly the six workloads" [ String.concat " " have ]
    else (
      pass "3b. .#manifests holds exactly the six workloads";
      match copy_flat built base with
      | exception (Failure m | Sys_error m) -> fail "3c. the built manifests copy" [ m ]
      | () ->
        let code, out = check_dir base in
        if code = 0
        then (
          base_ok := true;
          pass "3c. the boundary check passes the built manifests")
        else fail "3c. the boundary check passes the built manifests" (last_lines 3 out);
        let empty = at "empty" in
        remove empty;
        Sys.mkdir empty 0o755;
        let code, _ = check_dir empty in
        check (code <> 0) "3d. the boundary check refuses an empty directory" []))
;;

type want =
  | Accept
  | Reject

let p_def =
  {|def P: if .kind=="CronJob" then .spec.jobTemplate.spec.template.spec else .spec.template.spec end;|}
;;

let c = "P.containers[0]"
let sel n = "(" ^ c ^ {|.volumeMounts[] | select(.name=="|} ^ n ^ {|"))|}

let cases =
  [ (* claims *)
    ( "a claim named inputs"
    , Reject
    , "ws"
    , {|P.volumes |= map(if .name=="ws" then .persistentVolumeClaim.claimName="inputs" else . end)|}
    )
  ; ( "a claim named results"
    , Reject
    , "mirror"
    , {|P.volumes |= map(if .name=="hl" then .persistentVolumeClaim.claimName="results" else . end)|}
    )
  ; ( "an extra inputs volume"
    , Reject
    , "vault"
    , {|P.volumes += [{name:"inputs",persistentVolumeClaim:{claimName:"inputs"}}]|} )
  ; (* env, hostUsers, secret *)
    "an env on a container", Reject, "ws", c ^ {|.env=[{name:"A",value:"b"}]|}
  ; "hostUsers set", Reject, "ws", "P.hostUsers=false"
  ; ( "the datalayer-keys Secret in vault"
    , Reject
    , "vault"
    , {|P.volumes += [{name:"keys",secret:{secretName:"datalayer-keys"}}]|} )
  ; (* pod *)
    "no seccomp profile", Reject, "ws", "del(P.securityContext.seccompProfile)"
  ; ( "seccomp Unconfined"
    , Reject
    , "ws"
    , {|P.securityContext.seccompProfile.type="Unconfined"|} )
  ; "no AppArmor profile", Reject, "ws", "del(P.securityContext.appArmorProfile)"
  ; ( "AppArmor Unconfined"
    , Reject
    , "mirror"
    , {|P.securityContext.appArmorProfile.type="Unconfined"|} )
  ; "runAsUser 0", Reject, "vault", "P.securityContext.runAsUser=0"
  ; "runAsGroup 0", Reject, "vault", "P.securityContext.runAsGroup=0"
  ; "runAsNonRoot false", Reject, "vault", "P.securityContext.runAsNonRoot=false"
  ; "no runAsNonRoot", Reject, "sources", "del(P.securityContext.runAsNonRoot)"
  ; ( "another node"
    , Reject
    , "sources"
    , {|P.nodeSelector={"kubernetes.io/hostname":"prodesk5"}|} )
  ; "no node selector", Reject, "sources", "del(P.nodeSelector)"
  ; ( "another priority class"
    , Reject
    , "datalayer"
    , {|P.priorityClassName="system-node-critical"|} )
  ; "no priority class", Reject, "datalayer", "del(P.priorityClassName)"
  ; "a service-account token", Reject, "ws", "P.automountServiceAccountToken=true"
  ; "no automount setting", Reject, "ws", "del(P.automountServiceAccountToken)"
  ; (* container *)
    "a writable root", Reject, "ws", c ^ ".securityContext.readOnlyRootFilesystem=false"
  ; ( "privilege escalation"
    , Reject
    , "ws"
    , c ^ ".securityContext.allowPrivilegeEscalation=true" )
  ; ( "a capability not dropped"
    , Reject
    , "ws"
    , c ^ {|.securityContext.capabilities.drop=["NET_RAW"]|} )
  ; "no capabilities dropped", Reject, "ws", c ^ ".securityContext.capabilities.drop=[]"
  ; "no container security context", Reject, "ws", "del(" ^ c ^ ".securityContext)"
  ; "an image by tag", Reject, "ws", c ^ {|.image="|} ^ registry ^ {|:latest"|}
  ; ( "an image of another registry"
    , Reject
    , "ws"
    , c ^ {|.image="docker.io/library/busybox@sha256:0"|} )
  ; (* recording volumes *)
    "hl writable in mirror", Reject, "mirror", sel "hl" ^ ".readOnly=false"
  ; "datalayer writable in mirror", Reject, "mirror", sel "datalayer" ^ ".readOnly=false"
  ; ( "sources writable in mirror-verify"
    , Reject
    , "mirror-verify"
    , sel "sources" ^ ".readOnly=false" )
  ; ( "thesis writable in mirror-verify"
    , Reject
    , "mirror-verify"
    , sel "thesis" ^ ".readOnly=false" )
  ; ( "mirror writable in mirror-verify"
    , Reject
    , "mirror-verify"
    , sel "mirror" ^ ".readOnly=false" )
  ; ( "mirror writable in vault"
    , Reject
    , "vault"
    , {|P.volumes += [{name:"mirror",persistentVolumeClaim:{claimName:"mirror"}}] | P.containers[0].volumeMounts += [{name:"mirror",mountPath:"/mirror",readOnly:false}]|}
    )
  ; ( "a recording volume mounted with no readOnly in mirror"
    , Reject
    , "mirror"
    , "del(" ^ sel "sources" ^ ".readOnly)" )
  ; (* mirror-verify *)
    ( "grace 599 in mirror-verify"
    , Reject
    , "mirror-verify"
    , "P.terminationGracePeriodSeconds=599" )
  ; ( "pod deadline 1199 in mirror-verify"
    , Reject
    , "mirror-verify"
    , "P.activeDeadlineSeconds=1199" )
  ; ( "job deadline 1199 in mirror-verify"
    , Reject
    , "mirror-verify"
    , ".spec.jobTemplate.spec.activeDeadlineSeconds=1199" )
  ; ( "grace 601 in mirror-verify"
    , Accept
    , "mirror-verify"
    , "P.terminationGracePeriodSeconds=601" )
  ; ( "pod deadline 1200 in mirror-verify"
    , Accept
    , "mirror-verify"
    , "P.activeDeadlineSeconds=1200" )
  ; ( "job deadline 1200 in mirror-verify"
    , Accept
    , "mirror-verify"
    , ".spec.jobTemplate.spec.activeDeadlineSeconds=1200" )
  ; (* escapes of an enumeration *)
    "container runAsUser 0", Reject, "ws", c ^ ".securityContext.runAsUser=0"
  ; ( "container runAsNonRoot false"
    , Reject
    , "ws"
    , c ^ ".securityContext.runAsNonRoot=false" )
  ; "container privileged", Reject, "ws", c ^ ".securityContext.privileged=true"
  ; ( "container seccomp Unconfined"
    , Reject
    , "ws"
    , c ^ {|.securityContext.seccompProfile={type:"Unconfined"}|} )
  ; ( "container AppArmor Unconfined"
    , Reject
    , "ws"
    , c ^ {|.securityContext.appArmorProfile={type:"Unconfined"}|} )
  ; ( "container capability SYS_ADMIN added"
    , Reject
    , "ws"
    , c ^ {|.securityContext.capabilities.add=["SYS_ADMIN"]|} )
  ; "hostNetwork", Reject, "ws", "P.hostNetwork=true"
  ; "hostPID", Reject, "ws", "P.hostPID=true"
  ; "hostIPC", Reject, "ws", "P.hostIPC=true"
  ; "an unknown pod-level key", Reject, "ws", "P.shareProcessNamespace=true"
  ; ( "an extra container without hardening"
    , Reject
    , "ws"
    , {|P.containers += [{name:"x",image:"|} ^ registry ^ {|@sha256:0"}]|} )
  ; ( "an init container without hardening"
    , Reject
    , "ws"
    , {|P.initContainers=[{name:"i",image:"|} ^ registry ^ {|@sha256:0"}]|} )
  ; ( "a container envFrom"
    , Reject
    , "datalayer"
    , c ^ {|.envFrom=[{secretRef:{name:"datalayer-keys"}}]|} )
  ; "a pod supplemental group", Reject, "ws", "P.securityContext.supplementalGroups=[0]"
  ; ( "a pod sysctl"
    , Reject
    , "ws"
    , {|P.securityContext.sysctls=[{name:"net.ipv4.ip_forward",value:"1"}]|} )
  ; ( "claim hl writable under a volume named x"
    , Reject
    , "mirror"
    , {|P.volumes |= map(if .name=="hl" then .name="x" else . end) | |}
      ^ sel "hl"
      ^ {| |= (.name="x" | .readOnly=false)|} )
  ; ( "claim hl read-only under an alias, writable through a second mount"
    , Reject
    , "mirror"
    , {|P.volumes += [{name:"x",persistentVolumeClaim:{claimName:"hl"}},{name:"y",persistentVolumeClaim:{claimName:"hl"}}] | |}
      ^ c
      ^ {|.volumeMounts += [{name:"x",mountPath:"/x",readOnly:true},{name:"y",mountPath:"/y",readOnly:false}]|}
    )
  ; ( "claim hl mounted a second time, writable"
    , Reject
    , "mirror"
    , c ^ {|.volumeMounts += [{name:"hl",mountPath:"/other",readOnly:false}]|} )
  ; ( "a readOnly claim source with a writable mount beside it"
    , Reject
    , "mirror"
    , {|(P.volumes[] | select(.name=="hl")).persistentVolumeClaim.readOnly=true | |}
      ^ sel "hl"
      ^ ".readOnly=false" )
  ; (* what the boundaries do not constrain *)
    ( "another image digest"
    , Accept
    , "ws"
    , c ^ {|.image="|} ^ registry ^ {|@sha256:abcdef"|} )
  ; "another command", Accept, "ws", c ^ {|.command=["mmrec","run","data/other"]|}
  ; ( "other resources"
    , Accept
    , "ws"
    , c ^ {|.resources={requests:{cpu:"1",memory:"1Gi"},limits:{memory:"2Gi"}}|} )
  ; "another schedule", Accept, "mirror", {|.spec.schedule="1 * * * *"|}
  ; (* the controller and metadata *)
    "a recorder StatefulSet with two replicas", Reject, "ws", ".spec.replicas=2"
  ; "a recorder StatefulSet with no replicas", Reject, "ws", "del(.spec.replicas)"
  ; ( "a CronJob with concurrencyPolicy Allow"
    , Reject
    , "mirror"
    , {|.spec.concurrencyPolicy="Allow"|} )
  ; ( "a CronJob with no concurrencyPolicy"
    , Reject
    , "mirror"
    , "del(.spec.concurrencyPolicy)" )
  ; "a CronJob pod restartPolicy Always", Reject, "vault", {|P.restartPolicy="Always"|}
  ; "serviceAccountName admin", Reject, "ws", {|P.serviceAccountName="admin"|}
  ; "metadata.name other than the file's", Reject, "ws", {|.metadata.name="other"|}
  ; "metadata.namespace set", Reject, "ws", {|.metadata.namespace="default"|}
  ; "an annotation on metadata", Reject, "ws", {|.metadata.annotations={"a":"b"}|}
  ; ( "an annotation on the pod template"
    , Reject
    , "ws"
    , {|if .kind=="CronJob" then .spec.jobTemplate.spec.template.metadata.annotations={"a":"b"} else .spec.template.metadata.annotations={"a":"b"} end|}
    )
  ; "a recording mount with subPath", Reject, "mirror", sel "hl" ^ {|.subPath="x"|}
  ]
;;

let mutated (name, want, workload, filter) =
  let m = at "m" in
  if not !base_ok
  then fail ("3. " ^ name ^ " (no passing baseline)") []
  else (
    copy_flat base m;
    let src = Filename.concat base (workload ^ ".json")
    and dst = Filename.concat m (workload ^ ".json") in
    match run ~cwd:scratch [ jq; p_def ^ " " ^ filter; src ] with
    | 0, out, _ ->
      write dst out;
      let same =
        match
          ( load src
          , try Some (Yojson.Safe.from_string out) with
            | _ -> None )
        with
        | Some a, Some b -> norm a = norm b
        | _ -> out = read_file src
      in
      if same
      then fail ("3. " ^ name ^ " (the mutation changed nothing)") []
      else (
        let code, out = check_dir m in
        match want with
        | Reject ->
          if code <> 0 && contains out workload
          then pass ("3. rejects: " ^ name)
          else
            fail
              (Printf.sprintf
                 "3. rejects: %s (exit %d, output must name %s)"
                 name
                 code
                 workload)
              (last_lines 2 out)
        | Accept ->
          check
            ~fail_as:("3. accepts: " ^ name)
            (code = 0)
            ("3. accepts: " ^ name)
            (last_lines 2 out))
    | _, _, err -> fail ("3. " ^ name ^ " (the mutation filter fails)") [ strip_nl err ])
;;

let () =
  List.iter mutated cases;
  let total = List.length cases in
  let rejects = List.length (List.filter (fun (_, w, _, _) -> w = Reject) cases) in
  Printf.printf
    "mutation cases: %d (%d must-refuse, %d must-accept)\n%!"
    total
    rejects
    (total - rejects);
  check
    (total = 74 && rejects = 67)
    "3. the mutation table holds 74 cases (67 must-refuse, 7 must-accept)"
    []
;;

(* ---- 4. apply applies what it is named ---- *)

let () =
  match app_apply with
  | Some p when apply_ok ->
    newlog ();
    let code, _, _ = deploy ~merge:true [ p; "sha256:abc"; "ws"; "vault" ] in
    let summary (j : Yojson.Safe.t) : Yojson.Safe.t option =
      match member "items" j with
      | Some (`List items) ->
        let pair it =
          let name = Option.value ~default:`Null (get it [ `K "metadata"; `K "name" ]) in
          let image steps =
            get it (steps @ [ `K "spec"; `K "containers"; `I 0; `K "image" ])
          in
          let first = image [ `K "spec"; `K "template" ] in
          let image =
            if truthy first
            then Option.get first
            else
              Option.value
                ~default:`Null
                (image [ `K "spec"; `K "jobTemplate"; `K "spec"; `K "template" ])
          in
          `List [ name; image ]
        in
        Some
          (`List
              [ Option.value ~default:`Null (member "kind" j)
              ; `List (List.map pair items)
              ])
      | _ -> None
    in
    let got = Option.bind (load (logged "kubectl.stdin")) summary in
    let at_digest n = `List [ `String n; `String (registry ^ "@sha256:abc") ] in
    let want : Yojson.Safe.t =
      `List [ `String "List"; `List [ at_digest "ws"; at_digest "vault" ] ]
    in
    check
      (code = 0 && got = Some want)
      "4a. apply sha256:abc ws vault sends exactly those two at that digest"
      [ Printf.sprintf "exit %d" code; show got ];
    List.iter
      (fun bad ->
         newlog ();
         let code, _, _ = deploy ~merge:true (p :: "sha256:abc" :: bad) in
         let called = exists (logged "kubectl.args") in
         check
           (code <> 0 && not called)
           ("4b. apply " ^ String.concat " " bad ^ " fails before any kubectl call")
           [ Printf.sprintf
               "exit %d, kubectl called: %s"
               code
               (if called then "yes" else "no")
           ])
      [ [ "ws"; "nosuch" ]; [ "nosuch" ]; [ "nosuch"; "ws" ] ];
    newlog ();
    let code, _, _ = deploy ~fail_tool:"kubectl" [ p; "sha256:abc"; "ws" ] in
    check (code = 33) "4c. apply propagates kubectl failure" []
  | _ -> fail "4. apply (the app is missing)" []
;;

(* ---- 5. push ---- *)

let () =
  ignore (fresh ());
  let push = app_program t "push" in
  let rev =
    match run ~cwd:t [ git; "rev-parse"; "HEAD" ] with
    | 0, out, _ when String.length (strip_nl out) >= 7 -> String.sub out 0 7
    | _ -> ""
  in
  let yes_no b = if b then "yes" else "no" in
  match push with
  | None -> fail "5. the flake's push app exists" (last_lines 2 !eval_err)
  | Some p ->
    newlog ();
    let code, out, _ = deploy [ p ] in
    let lines = count_char '\n' out in
    let skopeo = read_opt (logged "skopeo.args") in
    let printed =
      match Yojson.Safe.from_string out with
      | j ->
        member "tag" j = Some (`String rev)
        && member "digest" j = Some (`String "sha256:feedfeedfeed")
        && member "image" j = Some (`String "/nix/store/fake-image")
      | exception Yojson.Json_error _ -> false
    in
    check
      ~fail_as:
        "5a. a clean tree prints {tag, digest, image} and tags with the flake's revision"
      (code = 0
       && lines = 1
       && rev <> ""
       && printed
       && contains skopeo ("<docker://" ^ registry ^ ":" ^ rev ^ ">")
       && contains skopeo "<docker-archive:/nix/store/fake-image>"
       && not (contains skopeo "deadbee"))
      "5a. a clean tree prints {tag, digest, image} and tags with the flake's revision, \
       not HEAD's"
      [ Printf.sprintf "exit %d, lines %d, want tag %s" code lines rev
      ; strip_nl out
      ; strip_nl skopeo
      ];
    check
      (contains (read_opt (logged "nix.args")) "<build>")
      "5b. a clean tree builds the image with nix"
      [];
    List.iter
      (fun tool ->
         newlog ();
         let code, out, _ = deploy ~fail_tool:tool [ p ] in
         check
           (code = 33 && out = "" && (tool <> "nix" || not (exists (logged "skopeo.args")))
           )
           ("5b. push propagates " ^ tool ^ " failure")
           [])
      [ "nix"; "skopeo" ];
    if not (edit_inside "flake.nix" (fun s -> s ^ "\n# dirty\n"))
    then fail "5c. the fixture can be made dirty" []
    else (
      match app_program t "push" with
      | None -> fail "5c. the push app of a dirty tree evaluates" (last_lines 2 !eval_err)
      | Some d ->
        newlog ();
        let code, out, _ = deploy [ d ] in
        let built = exists (logged "nix.args")
        and copied = exists (logged "skopeo.args") in
        check
          (code <> 0 && (not built) && (not copied) && out = "")
          "5c. a dirty tree is refused before anything is built or copied"
          [ Printf.sprintf "exit %d" code
          ; "nix called: " ^ yes_no built
          ; "skopeo called: " ^ yes_no copied
          ])
;;

let () =
  if !fails > 0
  then (
    Printf.printf "%d failed\n%!" !fails;
    exit 1)
  else (
    print_endline "all passed";
    exit 0)
;;

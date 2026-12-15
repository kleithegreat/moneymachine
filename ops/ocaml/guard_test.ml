(* Integration test for guard, ported from ops/test-hooks.sh. Run from the repository root.
   It clones this repository into a temporary directory and probes guard
   there. Time strings are assembled so that this file holds no bare time. Run under the name "git" (the PATH
   stub of 3f), it fails any ls-files call and hands everything else to the real git. *)

let () =
  if Filename.basename Sys.argv.(0) = "git"
  then
    if Array.mem "ls-files" Sys.argv
    then exit 128
    else (
      let real = Sys.getenv "MM_REAL_GIT" in
      Unix.execv
        real
        (Array.append [| real |] (Array.sub Sys.argv 1 (Array.length Sys.argv - 1))))
;;

let rec rm_rf p =
  match Unix.lstat p with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ()
  | { Unix.st_kind = Unix.S_DIR; _ } ->
    Array.iter (fun e -> rm_rf (Filename.concat p e)) (Sys.readdir p);
    Unix.rmdir p
  | _ -> Unix.unlink p
;;

let rec mkdir_p d =
  if not (Sys.file_exists d)
  then (
    mkdir_p (Filename.dirname d);
    Sys.mkdir d 0o755)
;;

let write ?(append = false) path text =
  mkdir_p (Filename.dirname path);
  let mode = if append then Open_append else Open_trunc in
  Out_channel.with_open_gen
    [ Open_wronly; Open_creat; Open_binary; mode ]
    0o644
    path
    (fun oc -> Out_channel.output_string oc text)
;;

let contains s sub =
  let n = String.length sub in
  let rec go i = i + n <= String.length s && (String.sub s i n = sub || go (i + 1)) in
  go 0
;;

let tail s =
  let n = String.length s in
  if n <= 400 then s else String.sub s (n - 400) 400
;;

let guard = Filename.concat (Filename.dirname (Unix.realpath Sys.executable_name)) "guard"

let real_git =
  String.split_on_char ':' (Sys.getenv "PATH")
  |> List.map (fun d -> Filename.concat d "git")
  |> List.find (fun p -> Sys.file_exists p && not (Sys.is_directory p))
;;

let scratch = Unix.realpath (Filename.temp_dir "mm-guard-test." "")
let () = at_exit (fun () -> rm_rf scratch)
let at_scratch = Filename.concat scratch
let fails = ref 0

let environment extra =
  (* Never inherit a worktree or index override when resetting a scratch clone. *)
  let overridden e =
    String.starts_with ~prefix:"GIT_" e
    || List.exists (fun (k, _) -> String.starts_with ~prefix:(k ^ "=") e) extra
  in
  Array.append
    (Array.of_list
       (List.filter (fun e -> not (overridden e)) (Array.to_list (Unix.environment ()))))
    (Array.of_list (List.map (fun (k, v) -> k ^ "=" ^ v) extra))
;;

(* Runs argv directly in cwd; returns the exit code (-1 if killed or stopped) and stdout+stderr. *)
let run ?(env = []) ~cwd args =
  let log = at_scratch "log" in
  let out =
    Unix.openfile log [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_TRUNC; Unix.O_CLOEXEC ] 0o600
  in
  let null = Unix.openfile "/dev/null" [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0 in
  Unix.chdir cwd;
  let pid =
    Unix.create_process_env
      (List.hd args)
      (Array.of_list args)
      (environment env)
      null
      out
      out
  in
  Unix.close out;
  Unix.close null;
  let code =
    match snd (Unix.waitpid [] pid) with
    | Unix.WEXITED n -> n
    | Unix.WSIGNALED _ | Unix.WSTOPPED _ -> -1
  in
  code, In_channel.with_open_bin log In_channel.input_all
;;

let must ~cwd args =
  match run ~cwd args with
  | 0, out -> String.trim out
  | code, out ->
    failwith (Printf.sprintf "%s: exit %d: %s" (String.concat " " args) code out)
;;

let report ok name detail =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr fails;
    Printf.printf "FAIL %s%s\n%!" name detail)
;;

type want =
  | Accept
  | Refuse

(* A refusal is a clean nonzero exit; with ~needle, its output must also name the offending text. *)
let probe ?env ?needle ~cwd name args want =
  let code, out = run ?env ~cwd (guard :: args) in
  let ok =
    match want with
    | Accept -> code = 0
    | Refuse -> code > 0 && Option.fold ~none:true ~some:(contains out) needle
  in
  report ok name (Printf.sprintf " (exit %d: %s)" code (tail out))
;;

let repo = must ~cwd:(Sys.getcwd ()) [ "git"; "rev-parse"; "--show-toplevel" ]
let c = at_scratch "c"

let head =
  ignore (must ~cwd:repo [ "git"; "clone"; "-q"; "--no-hardlinks"; repo; c ]);
  ignore (must ~cwd:c [ "git"; "config"; "user.name"; "t" ]);
  ignore (must ~cwd:c [ "git"; "config"; "user.email"; "t@t" ]);
  must ~cwd:c [ "git"; "rev-parse"; "HEAD" ]
;;

let utc = "UTC"
let est = "EDT"
let bare = Printf.sprintf "note at 20:13 %s" utc

(* file_case <message|times> name want text: guard's verdict on a file holding text; a refusal names the line. *)
let file_case sub name want text =
  let f = at_scratch sub in
  write f (text ^ "\n");
  probe ~cwd:c ?needle:(if want = Refuse then Some text else None) name [ sub; f ] want
;;

let () =
  let msg = file_case "message" in
  msg "1a. a UTC time alone is refused" Refuse (Printf.sprintf "at 20:13 %s" utc);
  msg
    "1b. two UTC times against one Eastern are refused"
    Refuse
    (Printf.sprintf "20:13 %s (16:13 %s) and 21:00 %s" utc est utc);
  msg
    "1c. a UTC time with its Eastern time is accepted"
    Accept
    (Printf.sprintf "at 20:13 %s (16:13 %s)" utc est);
  msg "1d. no time is accepted" Accept "no time here";
  msg "1e. a line beginning with # is ignored" Accept (Printf.sprintf "# at 20:13 %s" utc);
  msg "1f. seconds count as a time" Refuse (Printf.sprintf "at 20:13:05 %s" utc);
  msg "1g. no space before UTC counts as a time" Refuse (Printf.sprintf "at 20:13%s" utc);
  msg
    "1h. three digits before the colon are no time"
    Accept
    (Printf.sprintf "at 120:13 %s" utc);
  msg
    "1i. a letter straight after UTC is no time"
    Accept
    (Printf.sprintf "at 20:13 %sx" utc);
  file_case
    "times"
    "1j. guard times FILE refuses a bare time"
    Refuse
    (Printf.sprintf "at 20:13 %s" utc);
  file_case
    "times"
    "1k. guard times FILE accepts a paired time"
    Accept
    (Printf.sprintf "at 20:13 %s (16:13 %s)" utc est);
  probe ~cwd:repo "2a. guard times passes on this tree's history" [ "times" ] Accept
;;

type action =
  | Write of string * string
  | Append of string * string
  | Remove of string
  | Chmod of string * int
  | Git of string list

let apply action =
  let at = Filename.concat c in
  match action with
  | Write (p, s) -> write (at p) s
  | Append (p, s) -> write ~append:true (at p) s
  | Remove p -> Sys.remove (at p)
  | Chmod (p, m) -> Unix.chmod (at p) m
  | Git args -> ignore (must ~cwd:c ("git" :: args))
;;

(* case name actions probes: set up the clone, take each guard verdict, then reset the clone to its clone state. *)
let case ?env name actions probes =
  List.iter apply actions;
  List.iter
    (fun (args, want) ->
       probe
         ?env
         ~cwd:c
         (Printf.sprintf "%s [%s]" name (String.concat " " args))
         args
         want)
    probes;
  ignore (must ~cwd:c [ "git"; "reset"; "-q"; "--hard"; head ]);
  ignore (must ~cwd:c [ "git"; "clean"; "-qfd" ])
;;

let pc = [ "pre-commit" ]
let ck = [ "check" ]
let tm = [ "times" ]
let add p = Git [ "add"; "-f"; p ]
let line = bare ^ "\n"

let () =
  case "2b. a clean tree is accepted" [] [ pc, Accept; ck, Accept; tm, Accept ];
  case
    "2c. a staged wiki/progress.md over 12,288 bytes is refused"
    [ Append ("wiki/progress.md", String.make 13000 'x' ^ "\n"); add "wiki/progress.md" ]
    [ pc, Refuse ];
  case
    "2d. a staged unpaired line of audit/decisions.md is refused"
    [ Append ("audit/decisions.md", line); add "audit/decisions.md" ]
    [ pc, Refuse; tm, Refuse ];
  case
    "2e. the same line in audit/reviews/ is accepted"
    [ Write ("audit/reviews/x-test.md", line); add "audit/reviews/x-test.md" ]
    [ pc, Accept; tm, Accept ];
  case
    "2f. an untracked unpaired line under audit/ is refused"
    [ Write ("audit/untracked-test.md", line) ]
    [ pc, Refuse; tm, Refuse ];
  case
    "2g. historical rewrites fail"
    [ Write ("audit/decisions.md", "replaced\n"); add "audit/decisions.md" ]
    [ pc, Refuse; ck, Refuse ];
  case
    "2h. deleting an audit file fails"
    [ Git [ "rm"; "-q"; "audit/criteria.md" ] ]
    [ pc, Refuse; ck, Refuse ];
  case
    "2i. appended corrections pass"
    [ Append ("audit/decisions.md", "correction\n"); add "audit/decisions.md" ]
    [ pc, Accept; ck, Accept ];
  case
    "2j. divergent agent instructions fail"
    [ Remove "CLAUDE.md"; Write ("CLAUDE.md", "divergent\n"); add "CLAUDE.md" ]
    [ pc, Refuse; ck, Refuse ];
  case
    "2k. a forced data commit fails"
    [ Write ("data/fixture", ""); add "data/fixture" ]
    [ pc, Refuse; ck, Refuse ];
  case
    "2l. a forced credentials commit fails"
    [ Write (".keys.env", "x\n"); add ".keys.env" ]
    [ pc, Refuse; ck, Refuse ];
  case
    "2m. check compares against its base"
    [ Write ("audit/decisions.md", "replaced\n")
    ; Git
        [ "-c"; "commit.gpgsign=false"; "commit"; "-q"; "--no-verify"; "-am"; "rewrite" ]
    ]
    [ [ "check"; "HEAD~1" ], Refuse; ck, Accept ];
  (* The archive migration (wiki/adrs/0010-*.md): a byte-identical move into audit/archive/ passes. *)
  let mv dst = Git [ "mv"; "audit/criteria.md"; dst ] in
  case
    "2n. a byte-identical move into audit/archive/ passes"
    [ Write ("audit/archive/.keep", ""); mv "audit/archive/criteria.md" ]
    [ pc, Accept; ck, Accept ];
  case
    "2o. a move into audit/archive/ that edits the file fails"
    [ Write ("audit/archive/.keep", "")
    ; mv "audit/archive/criteria.md"
    ; Append ("audit/archive/criteria.md", "edited\n")
    ; add "audit/archive/criteria.md"
    ]
    [ pc, Refuse; ck, Refuse ];
  case
    "2p. a move elsewhere under audit/ fails"
    [ mv "audit/criteria-moved.md" ]
    [ pc, Refuse; ck, Refuse ];
  case
    "2q. a move to a different archive path fails"
    [ Write ("audit/archive/x/.keep", ""); mv "audit/archive/x/criteria.md" ]
    [ pc, Refuse; ck, Refuse ];
  case
    "2r. deleting an archived file fails"
    [ Write ("audit/archive/.keep", "")
    ; mv "audit/archive/criteria.md"
    ; Git [ "-c"; "commit.gpgsign=false"; "commit"; "-q"; "--no-verify"; "-m"; "archive" ]
    ; Git [ "rm"; "-q"; "audit/archive/criteria.md" ]
    ]
    [ pc, Refuse; ck, Refuse ]
;;

let () =
  let shallow = at_scratch "shallow" in
  ignore
    (must
       ~cwd:repo
       [ "git"
       ; "clone"
       ; "-q"
       ; "--no-hardlinks"
       ; "--depth"
       ; "1"
       ; "file://" ^ repo
       ; shallow
       ]);
  probe ~cwd:shallow "3a. the scan in a clone without the marked commit fails" tm Refuse;
  let nogit = at_scratch "nogit" in
  Sys.mkdir nogit 0o755;
  probe
    ~env:[ "GIT_CEILING_DIRECTORIES", scratch ]
    ~cwd:nogit
    "3b. the scan outside a git repository fails"
    tm
    Refuse;
  let missing = Filename.concat c "no-such-file" in
  probe
    ~cwd:c
    "3c. guard times FILE with a missing path fails"
    [ "times"; missing ]
    Refuse;
  probe ~cwd:c "3d. guard message with a missing path fails" [ "message"; missing ] Refuse;
  let unreadable = "audit/unreadable-test.md" in
  if Unix.geteuid () = 0
  then report false "3e. cannot be tested as root: mode 000 still reads" ""
  else
    case
      "3e. an unreadable untracked audit/ file fails"
      [ Write (unreadable, "line " ^ line); Chmod (unreadable, 0) ]
      [ tm, Refuse; pc, Refuse ];
  let stub = at_scratch "stub" in
  Sys.mkdir stub 0o755;
  Unix.symlink (Unix.realpath Sys.executable_name) (Filename.concat stub "git");
  case
    ~env:[ "PATH", stub ^ ":" ^ Sys.getenv "PATH"; "MM_REAL_GIT", real_git ]
    "3f. the scan with git ls-files failing fails"
    []
    [ tm, Refuse; pc, Refuse ];
  case
    "3g. an untracked audit/ file with a space in its name is caught"
    [ Write ("audit/with space-test.md", line) ]
    [ tm, Refuse; pc, Refuse ];
  case
    "3h. an untracked audit/ file with a newline in its name is caught"
    [ Write ("audit/with\nnewline-test.md", line) ]
    [ tm, Refuse; pc, Refuse ];
  exit (if !fails > 0 then 1 else 0)
;;

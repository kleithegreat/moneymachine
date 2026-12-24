(* The ibit_handoff command under interruption: real child processes, killed with SIGKILL
   before each checkpoint, spill and output step in turn, then resumed. The outputs must be
   the bytes of an uninterrupted run. Also the refusals that keep runs apart. Synthetic
   hours only. *)

module G = Ibit_handoff_gen
module S = Ibit_source
module Cli = Ibit_handoff_cli

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let ( / ) = Filename.concat
let read p = In_channel.with_open_bin p In_channel.input_all
let write p s = Out_channel.with_open_bin p (fun oc -> output_string oc s)
let temp () = Filename.temp_dir "ibit_restart" ""

(* ---- Fixture: two June days with one session, as a tree and as tars ---- *)

let shape =
  { G.small with btc_trades = 60; quiet_trades = 3; other_trades = 4; book_ms = 60_000 }
;;

let first = Hl_flow_shock.days_of_civil 2026 6 15
let hours = G.hours ~first ~days:2
let root = temp ()

let () =
  let rec mk p =
    if not (Sys.file_exists p)
    then (
      mk (Filename.dirname p);
      Sys.mkdir p 0o755)
  in
  List.iter
    (fun h ->
       let p = root / S.canonical_path h in
       mk (Filename.dirname p);
       write p (G.text shape h))
    hours;
  write (root / "sessions.txt") "2026-06-15\n";
  write (root / "other_sessions.txt") "2026-06-16\n";
  write (root / "reuse.txt") "BTC\t1\t2\n";
  write (root / "documented.txt") "7\t2026-06-15T14:00:00.000Z\n"
;;

let tar_dir = temp ()

let tars =
  Ibit_archive_synth.write
    ~part_bytes:60_000
    ~dir:tar_dir
    ~coin:"BTC"
    ~hours
    (G.text shape)
;;

let tree = [ "--root"; root ]
let archive = List.concat_map (fun parts -> [ "--tar"; String.concat "," parts ]) tars

let common out =
  [ "--sessions"
  ; root / "sessions.txt"
  ; "--out"
  ; out
  ; "--rev"
  ; "0123456789abcdef0123456789abcdef01234567"
  ; "--target"
  ; ".#mmpods"
  ; "--license"
  ; "synthetic"
  ]
;;

(* ---- Runs in child processes ---- *)

type ending =
  | Exit of int
  | Killed

(* [kill_at n]: SIGKILL before the n-th step, 0 for never. *)
let spawn ?(kill_at = 0) args =
  flush_all ();
  match Unix.fork () with
  | 0 ->
    let null = Unix.openfile "/dev/null" [ O_WRONLY ] 0 in
    Unix.dup2 null Unix.stdout;
    Unix.dup2 null Unix.stderr;
    let n = ref 0 in
    let on_event _ =
      incr n;
      if !n = kill_at then Unix.kill (Unix.getpid ()) Sys.sigkill
    in
    let code =
      try Cli.run ~on_event (Array.of_list ("ibit_handoff" :: args)) with
      | _ -> 99
    in
    flush_all ();
    Unix._exit code
  | pid -> pid
;;

let wait pid =
  match snd (Unix.waitpid [] pid) with
  | Unix.WEXITED c -> Exit c
  | _ -> Killed
;;

let run ?kill_at args = wait (spawn ?kill_at args)
let files = [ "manifest.txt"; "report.json"; "source.json" ]

let outputs out =
  List.map
    (fun f ->
       ( f
       , try Some (read (out / f)) with
         | Sys_error _ -> None ))
    files
;;

(* Tiny spill runs, so that killing hits merges as well as saves. *)
let small_work work =
  [ "--work"; work; "--spill"; "40"; "--fan-in"; "3"; "--checkpoint-hours"; "7" ]
;;

let reference input =
  let out = temp () in
  let code = run (input @ common out) in
  code, outputs out
;;

let tree_code, tree_out = reference tree
let tar_code, tar_out = reference archive

let test_reference () =
  check
    "uninterrupted runs end in a HOLD with all outputs"
    (tree_code = Exit 3
     && tar_code = Exit 3
     && List.for_all (fun (_, s) -> s <> None) (tree_out @ tar_out));
  check
    "report and manifest are the same bytes from the tree and the tars"
    (List.assoc "report.json" tree_out = List.assoc "report.json" tar_out
     && List.assoc "manifest.txt" tree_out = List.assoc "manifest.txt" tar_out);
  let out = temp () in
  let work = temp () in
  check
    "with checkpoints the outputs do not change"
    (run (tree @ common out @ small_work work) = Exit 3 && outputs out = tree_out);
  check "and the work directory is empty again" (Sys.readdir work = [| "lock" |])
;;

(* Kill before step n, resume, and compare; every [stride]-th step, on four children at a
   time. *)
let test_kill name input want stride =
  let steps = ref 0 in
  let bad = ref [] in
  let twice = ref 0 in
  let one n =
    let out = temp () in
    let work = temp () in
    let args = input @ common out @ small_work work in
    n, out, args, spawn ~kill_at:n args
  in
  let finish (n, out, args, pid) =
    match wait pid with
    | Exit _ -> false
    | Killed ->
      incr steps;
      (* Inside publication: source.json, then manifest.txt, then report.json. *)
      let ordered =
        let there f = List.assoc f (outputs out) <> None in
        List.for_all (fun (f, s) -> s = None || s = List.assoc f want) (outputs out)
        && ((not (there "manifest.txt")) || there "source.json")
        && ((not (there "report.json")) || there "manifest.txt")
      in
      (* Kill the resumed run too, a few steps in, then resume again. *)
      let again = run ~kill_at:(1 + (n mod 11)) (args @ [ "--resume" ]) in
      if again = Killed then incr twice;
      let final = if again = Killed then run (args @ [ "--resume" ]) else again in
      let ok =
        match final with
        | Exit 3 -> outputs out = want
        | Exit 2 when outputs out = want -> true (* killed after the outputs, finishing *)
        | Exit 2 ->
          (* killed inside the very first save: nothing to resume *)
          n <= 4 && run (args @ [ "--restart" ]) = Exit 3 && outputs out = want
        | _ -> false
      in
      if not (ordered && ok) then bad := n :: !bad;
      true
  in
  let rec go n =
    let batch = List.init 4 (fun i -> one (n + (i * stride))) in
    let alive = List.map finish batch in
    if List.for_all Fun.id alive then go (n + (4 * stride))
  in
  go 1;
  check
    (Printf.sprintf
       "%s: killed at %d steps, %d of them killed again on resuming: same bytes %s"
       name
       !steps
       !twice
       (String.concat "," (List.map string_of_int !bad)))
    (!bad = [] && !steps > 10 && !twice > 5)
;;

(* ---- Refusals ---- *)

(* A run killed halfway, for each refusal to start from. *)
let half ?(input = tree) () =
  let out = temp () in
  let work = temp () in
  let args = input @ common out @ small_work work in
  assert (run ~kill_at:60 args = Killed);
  out, work, args
;;

let replace flag value args =
  let rec go = function
    | f :: _ :: rest when f = flag -> f :: value :: rest
    | x :: rest -> x :: go rest
    | [] -> [ flag; value ]
  in
  go args
;;

let test_mixed () =
  let out, work, args = half () in
  let before = read (work / "checkpoint") in
  let resume args = run (args @ [ "--resume" ]) in
  check "without --resume or --restart an unfinished run is refused" (run args = Exit 2);
  List.iter
    (fun (flag, value) ->
       check
         (Printf.sprintf "resuming with another %s is refused" flag)
         (resume (replace flag value args) = Exit 2))
    [ "--lag-ms", "5"
    ; "--coin", "ETH"
    ; "--license", "other"
    ; "--rev", "1123456789abcdef0123456789abcdef01234567"
    ; "--target", ".#other"
    ; "--documented", root / "documented.txt"
    ; "--sessions", root / "other_sessions.txt"
    ; "--reuse", root / "reuse.txt"
    ; "--spill", "41"
    ; "--fan-in", "4"
    ; "--witness", "memory"
    ; "--leading-legs", "exclude"
    ; "--pool-step-ms", "5000"
    ];
  check
    "resuming on the tars a run that began on the tree is refused"
    (resume (archive @ common out @ small_work work) = Exit 2);
  check "none of these touched the checkpoint" (read (work / "checkpoint") = before);
  check
    "and the right command still finishes"
    (resume args = Exit 3 && outputs out = tree_out);
  check
    "after which there is nothing to resume, and the outputs stay"
    (resume args = Exit 2 && outputs out = tree_out)
;;

let test_inputs () =
  (* The first hour was consumed long before the kill. *)
  let consumed = root / "books/20260615/00.jsonl" in
  let whole = read consumed in
  let with_file p s f =
    let old = read p in
    write p s;
    Fun.protect ~finally:(fun () -> write p old) f
  in
  let out, _, args = half () in
  let resume () = run (args @ [ "--resume" ]) in
  with_file
    consumed
    (String.map (fun c -> if c = '1' then '2' else c) whole)
    (fun () ->
       check
         "a consumed file altered at equal size stops the resumed run"
         (resume () = Exit 1));
  with_file consumed (whole ^ "\n") (fun () ->
    check "a file of another size is another input" (resume () = Exit 2));
  check
    "with the file restored the run finishes"
    (resume () = Exit 3 && outputs out = tree_out);
  let out, work, args = half () in
  let spool = work / "spool" in
  let runs =
    List.filter
      (fun n -> Filename.check_suffix n ".run")
      (Array.to_list (Sys.readdir spool))
  in
  (* Every run the checkpoint names must be whole; others are leftovers and are swept. *)
  let victim =
    List.find_opt
      (fun n ->
         let name = n in
         let s = read (work / "checkpoint") in
         let rec has i =
           i + String.length name <= String.length s
           && (String.sub s i (String.length name) = name || has (i + 1))
         in
         has 0)
      runs
  in
  match victim with
  | None -> check "the checkpoint names spill files" false
  | Some n ->
    let s = read (spool / n) in
    write (spool / n) (String.sub s 0 (String.length s - 1));
    check "a damaged spill file is refused" (run (args @ [ "--resume" ]) = Exit 2);
    check
      "and --restart starts over, to the same bytes"
      (run (args @ [ "--restart" ]) = Exit 3 && outputs out = tree_out)
;;

let test_arguments () =
  let out = temp () in
  let refused l = run (l @ common out) = Exit 2 in
  check
    "contradictory or missing arguments are refused"
    (refused []
     && refused (tree @ archive)
     && refused (tree @ [ "--resume" ])
     && refused (tree @ [ "--sums"; root / "sessions.txt" ])
     && refused (tree @ [ "--work"; temp (); "--resume"; "--restart" ])
     && refused (tree @ [ "--work"; out ])
     && refused (tree @ [ "--spill"; "0" ])
     && refused (tree @ [ "--fan-in"; "1" ])
     && refused (tree @ [ "--checkpoint-hours"; "0" ])
     && refused (tree @ [ "--work"; temp (); "--resume" ]));
  let sums = temp () / "SHA256SUMS" in
  let line p =
    Digestif.SHA256.(to_hex (digest_string (read p))) ^ "  " ^ Filename.basename p ^ "\n"
  in
  let parts = List.concat tars in
  write sums (String.concat "" (List.map line parts));
  check
    "parts that match their published hashes run"
    (run (archive @ [ "--sums"; sums ] @ common out) = Exit 3);
  write sums (String.concat "" (List.map line (List.tl parts)));
  check
    "a part without a published hash is refused"
    (refused (archive @ [ "--sums"; sums ]))
;;

(* ---- Files the command does not own ---- *)

let rec listing dir =
  Sys.readdir dir
  |> Array.to_list
  |> List.sort compare
  |> List.concat_map (fun n ->
    let p = dir / n in
    match (Unix.lstat p).st_kind with
    | S_DIR -> (n ^ "/") :: List.map (fun q -> n / q) (listing p)
    | S_REG ->
      [ (n
         ^ "="
         ^
         try read p with
         | Sys_error _ -> "unreadable")
      ]
    | S_LNK -> [ n ^ "@" ^ Unix.readlink p ]
    | _ -> [ n ^ "?" ])
;;

(* An --out holding the outputs of an earlier, finished run. *)
let finished () =
  let out = temp () in
  assert (run (tree @ common out) = Exit 3);
  out
;;

(* The command is refused, and nothing in [dirs] changes. *)
let refuses name dirs args =
  let before = List.map listing dirs in
  let code = run args in
  check name (code = Exit 2 && List.map listing dirs = before)
;;

let test_foreign () =
  let spool_with_stranger dir =
    Sys.mkdir (dir / "spool") 0o755;
    write (dir / "spool" / "unrelated.run") "mine"
  in
  let out = finished () in
  let work = temp () in
  spool_with_stranger work;
  let args = tree @ common out in
  refuses
    "--restart over a directory that is not a run's deletes nothing"
    [ out; work ]
    (args @ small_work work @ [ "--restart" ]);
  refuses
    "nor does a plain start there, and earlier outputs stay"
    [ out; work ]
    (args @ small_work work);
  refuses "nor --resume" [ out; work ] (args @ small_work work @ [ "--resume" ]);
  let work = temp () in
  write (work / "notes.txt") "mine";
  refuses
    "a work directory with any other file is refused before outputs are cleared"
    [ out; work ]
    (args @ small_work work);
  let work = temp () in
  write (work / "lock") "mine";
  refuses "a stranger's lock file is refused" [ out; work ] (args @ small_work work);
  let work = temp () in
  write (work / "checkpoint") "mine";
  refuses
    "a stranger's checkpoint file is refused under --restart"
    [ out; work ]
    (args @ small_work work @ [ "--restart" ]);
  (* A real run's directory with one stranger in its spool. *)
  let out2, work, args2 = half () in
  write (work / "spool" / "unrelated.run") "mine";
  refuses
    "a stranger inside a real spool stops --restart"
    [ out2; work ]
    (args2 @ [ "--restart" ]);
  refuses "and --resume" [ out2; work ] (args2 @ [ "--resume" ]);
  Sys.remove (work / "spool" / "unrelated.run");
  check
    "with it gone the run resumes to the same bytes"
    (run (args2 @ [ "--resume" ]) = Exit 3 && outputs out2 = tree_out);
  (* Without --work. *)
  let out = temp () in
  spool_with_stranger out;
  check
    "a plain run beside a stranger's spool leaves it alone"
    (run (tree @ common out) = Exit 3
     && outputs out = tree_out
     && read (out / "spool" / "unrelated.run") = "mine");
  check
    "and leaves nothing of its own but the outputs"
    (List.sort compare (Array.to_list (Sys.readdir out))
     = List.sort compare ("spool" :: files));
  (* Output names taken by files of another kind. *)
  List.iter
    (fun f ->
       let out = temp () in
       write (out / f) "mine";
       refuses ("a " ^ f ^ " of another kind is refused") [ out ] (tree @ common out))
    files;
  let out = temp () in
  let elsewhere = temp () / "kept.json" in
  write elsewhere "mine";
  Unix.symlink elsewhere (out / "report.json");
  refuses "an output name that is a link is refused" [ out ] (tree @ common out)
;;

let test_aliases () =
  let out = finished () in
  let alias = temp () / "alias" in
  Unix.symlink out alias;
  refuses
    "--work that is --out under another name is refused"
    [ out ]
    (tree @ common out @ small_work alias);
  refuses "or with a slash after it" [ out ] (tree @ common out @ small_work (out ^ "/"));
  refuses
    "or through the link with one"
    [ out ]
    (tree @ common out @ small_work (alias ^ "/"));
  let outer = temp () in
  let inner = outer / "spool" in
  Sys.mkdir inner 0o755;
  refuses
    "--out inside --work is refused"
    [ outer ]
    (tree @ common inner @ small_work outer);
  refuses
    "--out inside the input tree is refused"
    [ root / "fills" ]
    (tree @ common (root / "fills"));
  let work = root / "books" / "scratch" in
  Sys.mkdir work 0o755;
  let out = temp () in
  refuses
    "--work inside the input tree is refused"
    [ root / "books"; out ]
    (tree @ common out @ small_work work);
  Sys.rmdir work;
  (* An option file under an output's name. *)
  let out = temp () in
  Unix.link (root / "sessions.txt") (out / "manifest.txt");
  refuses "an output name that is an input is refused" [ out ] (tree @ common out)
;;

let test_locked () =
  let out = finished () in
  let work = temp () in
  let busy = finished () in
  (* Another process, since reading a lock file here would drop a lock held here. *)
  let held, ready = Unix.pipe () in
  flush_all ();
  let holder =
    match Unix.fork () with
    | 0 ->
      let ok = Result.is_ok (Ibit_checkpoint.start ~dir:work [ "held", "here" ]) in
      let ok = ok && Result.is_ok (Ibit_checkpoint.reserve busy) in
      ignore (Unix.write_substring ready (if ok then "y" else "n") 0 1);
      Unix.sleep 100;
      Unix._exit 0
    | pid -> pid
  in
  let b = Bytes.create 1 in
  assert (Unix.read held b 0 1 = 1 && Bytes.get b 0 = 'y');
  refuses
    "a work directory in use is refused with outputs untouched"
    [ out; work ]
    (tree @ common out @ small_work work @ [ "--restart" ]);
  refuses
    "so is an output directory that another run is using"
    [ busy ]
    (tree @ common busy);
  let out = temp () in
  let runs = List.init 3 (fun _ -> spawn (tree @ common out)) |> List.map wait in
  check
    "of runs started together into one directory, each finishes whole or is refused"
    (List.for_all (fun e -> e = Exit 3 || e = Exit 2) runs
     && (outputs out = tree_out || not (List.mem (Exit 3) runs))
     && List.for_all (fun n -> List.mem n files) (Array.to_list (Sys.readdir out)));
  Unix.kill holder Sys.sigkill;
  ignore (Unix.waitpid [] holder)
;;

(* A run without --work, killed: its private directory is recognized and removed by the
   next run into the same --out, a stranger's look-alike is not. *)
let test_leftovers () =
  let out = temp () in
  let args = tree @ common out @ [ "--spill"; "40"; "--fan-in"; "3" ] in
  assert (run ~kill_at:60 args = Killed);
  let left = Array.to_list (Sys.readdir out) in
  let twin =
    match left with
    | [ n ] -> String.mapi (fun i c -> if i > 20 then 'f' else c) n
    | _ -> "no leftover"
  in
  Sys.mkdir (out / twin) 0o700;
  write (out / twin / "unrelated.run") "mine";
  check "a killed plain run leaves one private directory" (List.length left = 1);
  check
    "the next run removes it, and only it"
    (run args = Exit 3
     && outputs out = tree_out
     && List.sort compare (Array.to_list (Sys.readdir out))
        = List.sort compare (twin :: files)
     && read (out / twin / "unrelated.run") = "mine")
;;

(* The order of steps, since a test cannot cut the power: outputs written and synced, then
   their names synced, and only then the first deletion of recovery state. *)
let test_publication () =
  let out = temp () in
  let work = temp () in
  let log = ref [] in
  let args = tree @ common out @ small_work work in
  let quiet = Unix.openfile "/dev/null" [ O_WRONLY ] 0 in
  let saved = Unix.dup Unix.stdout, Unix.dup Unix.stderr in
  flush_all ();
  Unix.dup2 quiet Unix.stdout;
  Unix.dup2 quiet Unix.stderr;
  let code =
    Cli.run
      ~on_event:(fun e ->
        log := (e, List.map (fun (_, s) -> s <> None) (outputs out)) :: !log)
      (Array.of_list ("ibit_handoff" :: args))
  in
  flush_all ();
  Unix.dup2 (fst saved) Unix.stdout;
  Unix.dup2 (snd saved) Unix.stderr;
  let l = List.rev !log in
  let index p =
    let rec go i = function
      | [] -> -1
      | x :: tl -> if p x then i else go (i + 1) tl
    in
    go 0 l
  in
  let named = index (fun (e, _) -> e = "outputs synced") in
  let finish = index (fun (e, _) -> e = "checkpoint finish") in
  check
    "outputs are durable under their final names before recovery state goes"
    (code = 3
     && named >= 0
     && finish > named
     && List.for_all Fun.id (snd (List.nth l named)));
  check
    "report.json appears only after the other two are durable"
    (List.for_all
       (fun (e, on) ->
          e = "outputs synced"
          || e = "checkpoint finish"
          || on = [ false; false; false ]
          || on = [ true; false; true ]
          || on = [ false; false; true ]
          || on = [ true; true; true ])
       l
     && index (fun (e, on) -> e = "others synced" && on = [ true; false; true ]) >= 0);
  check
    "source.json is durable before manifest.txt appears"
    (index (fun (e, on) -> e = "source synced" && on = [ false; false; true ]) >= 0)
;;

(* ---- What counts as this tool's own output ---- *)

(* SIGKILL when a step with this label is reached. *)
let run_until label args =
  flush_all ();
  match Unix.fork () with
  | 0 ->
    let null = Unix.openfile "/dev/null" [ O_WRONLY ] 0 in
    Unix.dup2 null Unix.stdout;
    Unix.dup2 null Unix.stderr;
    let on_event e = if e = label then Unix.kill (Unix.getpid ()) Sys.sigkill in
    let code = Cli.run ~on_event (Array.of_list ("ibit_handoff" :: args)) in
    flush_all ();
    Unix._exit code
  | pid -> wait pid
;;

let halfway = lazy (half ())
let cut_last l = List.filteri (fun i _ -> i < List.length l - 1) l
let genuine f = Option.get (List.assoc f tree_out)

let filled l =
  let out = temp () in
  List.iter (fun (f, s) -> write (out / f) s) l;
  out
;;

(* Every way to start, each against [out]: refused, with --out and --work unchanged. The
   checkpoint is that of a run killed halfway, which --resume would continue and
   --restart discard. *)
let every_mode name out =
  let _, work, _ = Lazy.force halfway in
  let fresh = temp () in
  let args = tree @ common out in
  let modes =
    [ "plain", args
    ; "with a new work directory", args @ small_work fresh
    ; "--resume", args @ small_work work @ [ "--resume" ]
    ; "--restart", args @ small_work work @ [ "--restart" ]
    ]
  in
  let before = List.map listing [ out; work; fresh ] in
  let bad =
    List.filter
      (fun (_, args) ->
         run args <> Exit 2 || List.map listing [ out; work; fresh ] <> before)
      modes
    |> List.map fst
  in
  check
    (name
     ^ ": refused in every mode, every byte kept"
     ^ if bad = [] then "" else " NOT " ^ String.concat ", " bad)
    (bad = [])
;;

let cut n s = String.sub s 0 (String.length s - n)

let test_ownership () =
  (* Reported from the desktop: another tool's files that mention these schemas. *)
  let reported =
    [ "report.json", {|{"schema":"desktop-summary/1","input_schema":"mm-ibit-handoff/1"}|}
    ; "source.json", {|{"schema":"desktop-summary/1","input_schema":"mm-ibit-source/1"}|}
    ; "manifest.txt", "backup of mm-ibit-manifest/1\nnotes: keep\n"
    ]
  in
  let empty_root = temp () in
  List.iter (fun d -> Sys.mkdir (empty_root / d) 0o755) [ "fills"; "books" ];
  let sessions = temp () / "sessions.txt" in
  write sessions "2026-04-06\n";
  let out = filled reported in
  refuses
    "the three reported files are kept when the archive is empty"
    [ out ]
    ([ "--root"; empty_root ] @ replace "--sessions" sessions (common out));
  every_mode "the three reported files together" (filled reported);
  List.iter (fun (f, s) -> every_mode ("the reported " ^ f) (filled [ f, s ])) reported;
  (* One file that is nearly ours, beside two that are. *)
  let nearly f name s =
    every_mode
      (Printf.sprintf "%s, %s" f name)
      (filled (List.map (fun g -> g, if g = f then s else genuine g) files))
  in
  let schema f = if f = "report.json" then "mm-ibit-handoff/1" else "mm-ibit-source/1" in
  List.iter
    (fun f ->
       let whole = genuine f in
       let json = Yojson.Safe.from_string whole in
       let fields = Yojson.Safe.Util.to_assoc json in
       let pretty j = Yojson.Safe.pretty_to_string j ^ "\n" in
       nearly f "empty" "";
       nearly f "cut short" (cut 3 whole);
       nearly f "with text after it" (whole ^ "notes: keep\n");
       nearly f "the schema alone" (pretty (`Assoc [ "schema", `String (schema f) ]));
       nearly f "a list" (pretty (`List [ json ]));
       nearly f "with the schema given twice" (pretty (`Assoc (List.hd fields :: fields)));
       nearly
         f
         "with another schema given after ours"
         (pretty (`Assoc (fields @ [ "schema", `String "desktop-summary/1" ])));
       nearly f "with a field added" (pretty (`Assoc (fields @ [ "note", `String "x" ])));
       nearly f "with a field missing" (pretty (`Assoc (cut_last fields)));
       nearly f "respaced by another program" (Yojson.Safe.to_string json))
    [ "report.json"; "source.json" ];
  let manifest = genuine "manifest.txt" in
  nearly "manifest.txt" "empty" "";
  nearly "manifest.txt" "the first line alone" "mm-ibit-manifest/1\n";
  nearly "manifest.txt" "our first line over notes" "mm-ibit-manifest/1\nnotes: keep\n";
  nearly "manifest.txt" "cut short" (cut 3 manifest);
  nearly "manifest.txt" "with text after it" (manifest ^ "notes: keep\n");
  nearly
    "manifest.txt"
    "with other line ends"
    (String.concat "\r\n" (String.split_on_char '\n' manifest));
  (* Each whole, but of different runs: whose they are together is unclear. *)
  let other = temp () in
  assert (run (tree @ replace "--rev" (String.make 40 'c') (common other)) = Exit 3);
  List.iter
    (fun f ->
       every_mode
         (f ^ " of another run beside two of one run")
         (filled
            (List.map (fun g -> g, if g = f then read (other / g) else genuine g) files)))
    files
;;

(* Our own JSON after a change that keeps its fields, their order and its spacing: only a
   check of every value can tell. The first three were reported from the desktop. *)
let test_edited () =
  let swap a b s =
    let n = String.length a in
    let rec at i = if String.sub s i n = a then i else at (i + 1) in
    let i = at 0 in
    String.sub s 0 i ^ b ^ String.sub s (i + n) (String.length s - i - n)
  in
  let next_digit key s =
    (* The first hexadecimal digit of this field's value, changed. *)
    let key = Printf.sprintf "\"%s\": \"" key in
    let n = String.length key in
    let rec at i = if String.sub s i n = key then i + n else at (i + 1) in
    let i = at 0 in
    String.mapi (fun j c -> if j <> i then c else if c = '0' then '1' else '0') s
  in
  let more_bytes s =
    (* A logical byte count, one higher. *)
    let j = Yojson.Safe.from_string s in
    let member k j = Yojson.Safe.Util.member k j in
    let first = List.hd (Yojson.Safe.Util.to_list (member "hours" j)) in
    let n = Yojson.Safe.Util.to_int (member "bytes" (member "logical" first)) in
    swap (Printf.sprintf "\"bytes\": %d\n" n) (Printf.sprintf "\"bytes\": %d\n" (n + 1)) s
  in
  let report = genuine "report.json"
  and source = genuine "source.json" in
  let edits =
    [ ( "report.json with another license"
      , [ "report.json", swap {|"license": "synthetic"|} {|"license": "local-use"|} report
        ] )
    ; ( "source.json with a digit of its witness digest changed"
      , [ "source.json", next_digit "match_digest" source ] )
    ; "source.json with a byte count changed", [ "source.json", more_bytes source ]
    ; ( "both JSON files edited"
      , [ "report.json", swap {|"license": "synthetic"|} {|"license": "local-use"|} report
        ; "source.json", more_bytes source
        ] )
    ]
  in
  let hash = "output_sha256" in
  let unhashed f =
    List.remove_assoc
      hash
      (Yojson.Safe.Util.to_assoc (Yojson.Safe.from_string (genuine f)))
  in
  let text l = Yojson.Safe.pretty_to_string (`Assoc l) ^ "\n" in
  let hashed l =
    text (l @ [ hash, `String Digestif.SHA256.(to_hex (digest_string (text l))) ])
  in
  List.iter
    (fun f ->
       check (f ^ " ends with the hash of the rest") (genuine f = hashed (unhashed f)))
    [ "report.json"; "source.json" ];
  let edits =
    edits
    @ List.concat_map
        (fun f ->
           let l = unhashed f in
           let foreign = ("schema", `String "desktop-summary/1") :: List.tl l in
           let twice = l @ [ "schema", `String "desktop-summary/1" ] in
           [ f ^ " without its hash, as before this format", [ f, text l ]
           ; f ^ " of another schema, rightly hashed", [ f, hashed foreign ]
           ; f ^ " with a second schema, rightly hashed", [ f, hashed twice ]
           ])
        [ "report.json"; "source.json" ]
  in
  List.iter
    (fun (name, edited) ->
       assert (List.for_all (fun (f, s) -> s <> genuine f) edited);
       every_mode (name ^ ", alone") (filled edited);
       every_mode
         (name ^ ", in a complete set")
         (filled
            (List.map
               (fun f -> f, Option.value ~default:(genuine f) (List.assoc_opt f edited))
               files)))
    edits
;;

(* A valid manifest says nothing about who left it here. Only a JSON output beside it that
   names its digest does. *)
let test_lone_manifest () =
  let manifest = genuine "manifest.txt" in
  let relicensed =
    (* Every input row's license, so that the rows still agree. *)
    String.split_on_char '\n' manifest
    |> List.map (fun row ->
      String.split_on_char '\t' row
      |> List.map (fun cell -> if cell = "synthetic" then "local-use" else cell)
      |> String.concat "\t")
    |> String.concat "\n"
  in
  assert (relicensed <> manifest);
  check
    "the edited manifest is itself a valid one"
    (match Ibit_manifest.parse relicensed with
     | Ok m -> Ibit_manifest.render m = relicensed
     | Error _ -> false);
  let other = temp () in
  assert (run (tree @ replace "--rev" (String.make 40 'c') (common other)) = Exit 3);
  every_mode "a valid edited manifest.txt alone" (filled [ "manifest.txt", relicensed ]);
  every_mode
    "another run's manifest.txt alone"
    (filled [ "manifest.txt", read (other / "manifest.txt") ]);
  every_mode "this run's own manifest.txt alone" (filled [ "manifest.txt", manifest ]);
  every_mode
    "a manifest.txt beside an unrelated file"
    (filled [ "manifest.txt", manifest; "notes.txt", "keep\n" ]);
  List.iter
    (fun f ->
       every_mode
         ("a valid edited manifest.txt beside " ^ f)
         (filled [ "manifest.txt", relicensed; f, genuine f ]))
    [ "source.json"; "report.json" ]
;;

(* A sealed freeze holds true copies of this tool's outputs, so only its marker tells. *)
let test_sealed () =
  let sealed mark =
    let out =
      filled (("config.json", "{}\n") :: List.map (fun f -> f, genuine f) files)
    in
    mark (out / "pretarget.json");
    out
  in
  let record = {|{"schema":"mm-ibit-pretarget/1"}|} in
  let kept = temp () / "kept.json" in
  write kept record;
  let marks =
    [ ("a record", fun p -> write p record)
    ; ("an empty marker", fun p -> write p "")
    ; ("a marker that is not a record", fun p -> write p "notes: keep\n")
    ; ( "a marker that cannot be read"
      , fun p ->
          write p record;
          Unix.chmod p 0o000 )
    ; ("a directory for a marker", fun p -> Sys.mkdir p 0o755)
    ; ("a link for a marker", fun p -> Unix.symlink kept p)
    ; ("a dangling link for a marker", fun p -> Unix.symlink (kept ^ ".gone") p)
    ]
  in
  List.iter
    (fun (name, mark) ->
       let out = sealed mark in
       every_mode ("sealed freeze with " ^ name) out)
    marks;
  let out = temp () in
  write (out / "pretarget.json") record;
  every_mode "a marker alone" out;
  (* The record lost: what the freeze step wrote before it still tells. *)
  List.iter
    (fun n ->
       every_mode
         ("a freeze without its record, by its " ^ n)
         (filled ((n, "x\n") :: List.map (fun f -> f, genuine f) files)))
    [ "freeze.json"; "freeze.md" ];
  let out = filled (("config.json", "{}\n") :: List.map (fun f -> f, genuine f) files) in
  check
    "an unrelated config.json beside a run's own outputs stays and stops nothing"
    (run (tree @ common out) = Exit 3 && read (out / "config.json") = "{}\n");
  (* The same directory under other names. *)
  let out = sealed (fun p -> write p record) in
  let alias = temp () / "alias" in
  Unix.symlink out alias;
  every_mode "sealed freeze through a link" alias;
  every_mode "sealed freeze through a link with a slash" (alias ^ "/");
  every_mode "sealed freeze with a roundabout path" (out / ".." / Filename.basename out);
  let plain = temp () in
  refuses
    "a sealed freeze as the work directory is refused"
    [ out; plain ]
    (tree @ common plain @ small_work out);
  refuses
    "and under --restart"
    [ out; plain ]
    (tree @ common plain @ small_work out @ [ "--restart" ])
;;

(* Whatever a run or its interruption leaves is still recognized. *)
let test_recovery () =
  let rec subsets = function
    | [] -> [ [] ]
    | x :: l ->
      let s = subsets l in
      s @ List.map (fun t -> x :: t) s
  in
  let bad =
    List.filter
      (fun l ->
         let out = filled (List.map (fun f -> f, genuine f) l) in
         not (run (tree @ common out) = Exit 3 && outputs out = tree_out))
      (List.filter (( <> ) [ "manifest.txt" ]) (subsets files))
  in
  check
    "a new run replaces any part of an earlier run's outputs but a lone manifest"
    (bad = []);
  List.iter
    (fun label ->
       let killed () =
         let out = temp () in
         let work = temp () in
         let args = tree @ common out @ small_work work in
         let ended = run_until label args in
         out, args, ended
       in
       let ends name f =
         let out, args, ended = killed () in
         check
           (Printf.sprintf "killed at %S, then %s: the same bytes" label name)
           (ended = Killed && f out args && outputs out = tree_out)
       in
       ends "--resume" (fun _ args -> run (args @ [ "--resume" ]) = Exit 3);
       ends "--restart" (fun _ args -> run (args @ [ "--restart" ]) = Exit 3);
       ends "a plain run" (fun out _ -> run (tree @ common out) = Exit 3))
    [ "outputs write"
    ; "outputs rename"
    ; "source synced"
    ; "others synced"
    ; "report renamed"
    ; "outputs synced"
    ; "checkpoint finish"
    ];
  (* The next run's cleanup of a whole set, killed at each step. *)
  List.iter
    (fun label ->
       let killed () =
         let out = filled (List.map (fun f -> f, genuine f) files) in
         let args = tree @ common out @ small_work (temp ()) in
         out, args, run_until label args
       in
       List.iter
         (fun (name, again) ->
            let out, args, ended = killed () in
            let alone =
              Sys.readdir out |> Array.to_list |> List.mem "manifest.txt"
              && not (Sys.file_exists (out / "source.json"))
            in
            check
              (Printf.sprintf "cleanup killed at %S, then %s: the same bytes" label name)
              (ended = Killed
               && (not alone)
               && run (again out args) = Exit 3
               && outputs out = tree_out))
         [ ("--resume", fun _ args -> args @ [ "--resume" ])
         ; ("--restart", fun _ args -> args @ [ "--restart" ])
         ; ("a plain run", fun out _ -> tree @ common out)
         ])
    [ "report removed"; "manifest removed"; "cleanup synced"; "source removed" ]
;;

(* A run lasts hours: what appears in --out meanwhile is not overwritten at its end. *)
let test_late_stranger () =
  List.iter
    (fun (f, s) ->
       let out = temp () in
       let work = temp () in
       let args = tree @ common out @ small_work work in
       flush_all ();
       let ended =
         match Unix.fork () with
         | 0 ->
           let null = Unix.openfile "/dev/null" [ O_WRONLY ] 0 in
           Unix.dup2 null Unix.stdout;
           Unix.dup2 null Unix.stderr;
           let on_event e = if e = "outputs write" then write (out / f) s in
           Unix._exit (Cli.run ~on_event (Array.of_list ("ibit_handoff" :: args)))
         | pid -> wait pid
       in
       let kept = listing out = [ f ^ "=" ^ s ] in
       Sys.remove (out / f);
       check
         (f ^ " appearing during the run is kept, and the run can be resumed without it")
         (ended = Exit 1
          && kept
          && run (args @ [ "--resume" ]) = Exit 3
          && outputs out = tree_out))
    [ "report.json", "mine"
    ; "manifest.txt", "mine"
    ; "pretarget.json", "{}"
    ; "freeze.md", "mine"
    ]
;;

(* ---- Fills dated before the archive, across a restart ---- *)

let test_leading_restart () =
  let first = Hl_flow_shock.days_of_civil 2026 4 3 in
  let midnight = first * 86_400_000 in
  let block ~k ~e =
    let iso ms =
      Printf.sprintf
        "%s:%02d.%03dZ"
        (if ms < midnight then "2026-04-02T23:59" else "2026-04-03T00:00")
        (Stdlib.( / ) ms 1000 mod 60)
        (ms mod 1000)
    in
    let leg user side dir crossed =
      Printf.sprintf
        {|["%s",{"coin":"BTC","px":"100000.0","sz":"32.0","side":"%s","time":%d,"dir":"%s","hash":"0xh","oid":%d,"crossed":%b,"tid":424242}]|}
        user
        side
        e
        dir
        (900 + Bool.to_int crossed)
        crossed
    in
    Printf.sprintf
      {|{"local_time":"%s","block_time":"%s","block_number":%d,"events":[%s,%s]}|}
      (iso k)
      (iso e)
      (e mod 1000)
      (leg "0xa" "B" "Open Long" true)
      (leg "0xb" "A" "Close Long" false)
    ^ "\n"
  in
  let hours = G.hours ~first ~days:2 in
  let text h =
    let s = G.text shape h in
    if h = List.hd hours
    then
      block ~k:(midnight + 40) ~e:(midnight - 300)
      ^ block ~k:(midnight + 900) ~e:(midnight + 700)
      ^ s
    else s
  in
  let root' = temp () in
  let rec mk p =
    if not (Sys.file_exists p)
    then (
      mk (Filename.dirname p);
      Sys.mkdir p 0o755)
  in
  List.iter
    (fun h ->
       let p = root' / S.canonical_path h in
       mk (Filename.dirname p);
       write p (text h))
    hours;
  let tars = Ibit_archive_synth.write ~dir:(temp ()) ~coin:"BTC" ~hours text in
  let exclude = [ "--leading-legs"; "exclude" ] in
  let tree = [ "--root"; root' ] @ exclude in
  let tar =
    List.concat_map (fun parts -> [ "--tar"; String.concat "," parts ]) tars @ exclude
  in
  let code, want = reference tree in
  let code', want' = reference tar in
  let report l = Option.get (List.assoc "report.json" l) in
  let holds l =
    Yojson.Safe.Util.(
      Yojson.Safe.from_string (report l)
      |> member "holds"
      |> to_list
      |> List.map (fun h -> member "kind" h |> to_string))
  in
  check
    "leading, excluded: tree and tars agree and the replay stays valid"
    (code = Exit 3
     && code' = Exit 3
     && report want = report want'
     && (not (List.mem "replay_invalid" (holds want)))
     && not (List.mem "witness_outside_archive" (holds want)));
  test_kill "leading, excluded, tree" tree want 13;
  test_kill "leading, excluded, tars" tar want' 23
;;

let () =
  test_reference ();
  test_kill "tree" tree tree_out 7;
  test_kill "tars" archive tar_out 19;
  test_mixed ();
  test_inputs ();
  test_arguments ();
  test_foreign ();
  test_aliases ();
  test_locked ();
  test_leftovers ();
  test_publication ();
  test_ownership ();
  test_edited ();
  test_lone_manifest ();
  test_sealed ();
  test_recovery ();
  test_late_stranger ();
  test_leading_restart ();
  if !failures > 0
  then (
    Printf.printf "%d ibit_handoff_restart checks FAILED\n" !failures;
    exit 1)
  else print_endline "all ibit_handoff_restart checks passed"
;;

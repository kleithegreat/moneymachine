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
      let clean = List.for_all (fun (_, s) -> s = None) (outputs out) in
      let ordered = clean || outputs out = want in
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
    | S_REG -> [ n ^ "=" ^ read p ]
    | _ -> [ n ^ "@" ])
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
          || on = [ true; false; false ]
          || on = [ true; true; true ])
       l
     && index (fun (e, on) -> e = "others synced" && on = [ true; false; true ]) >= 0)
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
  test_leading_restart ();
  if !failures > 0
  then (
    Printf.printf "%d ibit_handoff_restart checks FAILED\n" !failures;
    exit 1)
  else print_endline "all ibit_handoff_restart checks passed"
;;

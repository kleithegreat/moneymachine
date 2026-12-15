(* Crash recovery of [mmingest datalayer-record] on real processes (wiki/systems/ingest-ocaml.md), restating
   what the Python's local SIGKILL tests check (test_crash_recovery.py, test_datalayer.py,
   test_recorder_spec.py):
   - body before row: after any SIGKILL, every poll row names a body on disk that decompresses to its
     sha256 and length, and no body under its final name is damaged (a cut write stays a [.tmp]);
   - torn lines: a cut log line is skipped on restart, kept byte for byte, and the next row starts on a line
     of its own; the rows after it are still read;
   - the writer lock: a second recorder on a held directory exits 1 without recording; a SIGKILL releases
     the lock to the next one; SIGTERM stops a recorder with status 0.
   The real binary has only HTTPS and so here only refused connections (its bodies are the transport's
   error, a few dozen bytes), so the kills inside a large body write go to datalayer_crash_child, the same
   recorder over a synthetic transport. A kill is not a power cut: the page cache survives it, so these
   tests show the order of the writes, not that fsync reached the disk. Kill times are random; the seed is
   printed. *)

open Support
module D = Ingest.Datalayer
module L = Ingest.Live

let here = Filename.dirname Sys.executable_name
let mmingest = Filename.concat here "mmingest.exe"
let child = Filename.concat here "datalayer_crash_child.exe"

let () =
  Random.self_init ();
  let seed = Random.bits () in
  Printf.printf "seed %d\n%!" seed;
  Random.init seed
;;

let rec waitpid flags pid =
  try Unix.waitpid flags pid with
  | Unix.Unix_error (Unix.EINTR, _, _) -> waitpid flags pid
;;

let until ?(timeout = 20.) p =
  let deadline = Unix.gettimeofday () +. timeout in
  let rec go () =
    p ()
    ||
    if Unix.gettimeofday () > deadline
    then false
    else (
      Unix.sleepf 0.02;
      go ())
  in
  go ()
;;

(* The exit status of [pid] within [timeout] seconds, else None. *)
let exited ?(timeout = 10.) pid =
  let status = ref None in
  ignore
    (until ~timeout (fun () ->
       match waitpid [ Unix.WNOHANG ] pid with
       | 0, _ -> false
       | _, s ->
         status := Some s;
         true)
     : bool);
  !status
;;

let running pid = fst (waitpid [ Unix.WNOHANG ] pid) = 0

(* [prog args], its stdout and stderr appended to [log]. *)
let spawn ~log prog args =
  let null = Unix.openfile "/dev/null" [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0 in
  let out =
    Unix.openfile log [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_APPEND; Unix.O_CLOEXEC ] 0o644
  in
  let pid = Unix.create_process prog (Array.of_list (prog :: args)) null out out in
  Unix.close null;
  Unix.close out;
  pid
;;

let kill9 pid =
  Unix.kill pid Sys.sigkill;
  exited pid
;;

let stop pid =
  Unix.kill pid Sys.sigterm;
  exited pid
;;

let killed = Some (Unix.WSIGNALED Sys.sigkill)

let rows dir =
  fst (capture_stderr (fun () -> L.read dir "datalayer"))
  |> List.map (fun r ->
    Yojson.Safe.Util.(member "feed" r |> to_string, member "sha256" r |> to_string, r))
;;

let sha256_hex s = Digestif.SHA256.(to_hex (digest_string s))

let raw_names dir =
  match Sys.readdir (D.raw_dir dir) with
  | exception Sys_error _ -> []
  | a -> Array.to_list a
;;

let count suffix dir =
  List.length (List.filter (fun n -> Filename.check_suffix n suffix) (raw_names dir))
;;

(* Bodies found intact under their final names, by path, with their lengths. Every body here is new (a
   synthetic pid and counter, or a timed error), so none is quarantined and rewritten in a test, and one
   found intact stays so: rechecking only the rest keeps the per-kill check linear. *)
let intact : (string, int) Hashtbl.t = Hashtbl.create 256

let body_length dir sha =
  let path = D.raw_path dir sha in
  match Hashtbl.find_opt intact path with
  | Some n -> Some n
  | None ->
    (match D.body dir sha with
     | b when sha256_hex b = sha ->
       Hashtbl.replace intact path (String.length b);
       Some (String.length b)
     | _ | (exception _) -> None)
;;

(* What breaks body-before-row: a row whose body is missing or not its content, or a damaged [.gz]. *)
let problems dir =
  let rowed =
    List.filter_map
      (fun (_, sha, r) ->
         let bytes = Yojson.Safe.Util.(member "bytes" r |> to_int) in
         match body_length dir sha with
         | Some n when n = bytes -> None
         | Some _ -> Some ("row whose body is not its length: " ^ sha)
         | None -> Some ("row without its intact body: " ^ sha))
      (rows dir)
  in
  let stored =
    List.filter_map
      (fun n ->
         if
           Filename.check_suffix n ".gz"
           && body_length dir (Filename.chop_suffix n ".gz") = None
         then Some ("damaged body under its final name: " ^ n)
         else None)
      (raw_names dir)
  in
  rowed @ stored
;;

(* Bodies on disk that no row names: a kill between a body's rename and its row. *)
let orphans dir =
  let named = List.map (fun (_, sha, _) -> sha ^ ".gz") (rows dir) in
  List.length
    (List.filter
       (fun n -> Filename.check_suffix n ".gz" && not (List.mem n named))
       (raw_names dir))
;;

let logs dir = L.files dir "datalayer" |> List.map (fun p -> p, read_file p)

(* Each log as it was is a prefix of the log as it is: nothing recorded was rewritten. *)
let appended_only before =
  List.for_all
    (fun (p, old) -> Sys.file_exists p && String.starts_with ~prefix:old (read_file p))
    before
;;

let report_problems name dir =
  let ps = problems dir in
  List.iter (fun p -> Printf.eprintf "  %s\n%!" p) ps;
  expect name (ps = [])
;;

(* Append [text] to the newest log; whether there was one. *)
let tear dir text =
  match List.rev (L.files dir "datalayer") with
  | [] -> false
  | newest :: _ ->
    Out_channel.with_open_gen
      [ Open_append; Open_wronly; Open_binary ]
      0o644
      newest
      (fun oc -> output_string oc text);
    true
;;

(* Kills inside large body writes, with a torn line injected before every third restart. *)
let () =
  let dir = tmp_dir () in
  let log = Filename.concat (tmp_dir ()) "child.log" in
  let cycles = 24 in
  let landed = ref 0
  and torn = ref 0
  and ok = ref true
  and before = ref [] in
  for i = 1 to cycles do
    let tmps = count ".tmp" dir
    and orphaned = orphans dir in
    let pid = spawn ~log child [ dir ] in
    Unix.sleepf (0.05 +. Random.float 0.6);
    let alive = running pid in
    let status = kill9 pid in
    if (not alive) || status <> killed
    then (
      ok := false;
      Printf.eprintf
        "cycle %d: child not killed while recording\n%s\n%!"
        i
        (read_file log));
    if not (appended_only !before)
    then (
      ok := false;
      Printf.eprintf "cycle %d: a log was rewritten\n%!" i);
    if problems dir <> [] then ok := false;
    if count ".tmp" dir > tmps || orphans dir > orphaned then incr landed;
    if
      i mod 3 = 0
      && tear dir ({|{"feed":"synthetic-0","url":"https://synthetic.invalid/caf|} ^ "\xc3")
    then incr torn;
    before := logs dir
  done;
  report_problems "SIGKILL during body writes: every row has its intact body" dir;
  expect
    "SIGKILL during body writes: each kill hit a running recorder, logs append-only"
    !ok;
  Printf.printf
    "  %d of %d kills landed inside a write; %d torn lines injected\n"
    !landed
    cycles
    !torn;
  expect "SIGKILL during body writes: some kills landed inside a write" (!landed > 0);
  let n = List.length (rows dir) in
  let pid = spawn ~log child [ dir ] in
  let grew = until (fun () -> List.length (rows dir) > n + 4) in
  expect "after the kills a restarted recorder records" grew;
  expect
    "SIGTERM stops the restarted recorder with status 0"
    (stop pid = Some (Unix.WEXITED 0));
  report_problems "after the restart every row has its intact body" dir;
  let _, err = capture_stderr (fun () -> L.read dir "datalayer") in
  let skipped =
    List.length
      (List.filter
         (fun l -> String.starts_with ~prefix:"torn record skipped" l)
         (String.split_on_char '\n' err))
  in
  (* A kill can also cut a row itself, rarely: rows are single small writes. *)
  expect "every injected torn line is skipped on reading" (!torn > 0 && skipped >= !torn);
  let newest = List.rev (L.files dir "datalayer") |> List.hd |> read_file in
  expect
    "the log ends on a whole row after the restart"
    (String.ends_with ~suffix:"}\n" newest)
;;

(* The real command against refused connections: a bound socket that never listens. *)
let refused_port =
  let s = Unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
  Unix.bind s (Unix.ADDR_INET (Unix.inet_addr_loopback, 0));
  match Unix.getsockname s with
  | Unix.ADDR_INET (_, port) -> port
  | _ -> assert false
;;

let feeds_file every =
  let path = Filename.concat (tmp_dir ()) "feeds.json" in
  write_file
    path
    (Printf.sprintf
       {|{"user_agent": "mm-crash-test", "feeds": [%s]}|}
       (String.concat
          ", "
          (List.map
             (fun (name, every_h) ->
                Printf.sprintf
                  {|{"name": "%s", "every_h": %d, "url": "https://127.0.0.1:%d/%s"}|}
                  name
                  every_h
                  refused_port
                  name)
             every)));
  path
;;

let no_keys = Filename.concat (tmp_dir ()) "absent.keys.env"

let record ~log feeds dir =
  spawn ~log mmingest [ "datalayer-record"; dir; "--feeds"; feeds; "--keys"; no_keys ]
;;

let three = feeds_file [ "f0", 0; "f1", 0; "f2", 0 ]

let () =
  let dir = tmp_dir () in
  let log = Filename.concat (tmp_dir ()) "mmingest.log" in
  let ok = ref true
  and before = ref [] in
  for i = 1 to 6 do
    let n = List.length (rows dir) in
    let pid = record ~log three dir in
    if i = 1 && not (until (fun () -> List.length (rows dir) > n)) then ok := false;
    Unix.sleepf (0.1 +. Random.float 2.4);
    let alive = running pid in
    if (not alive) || kill9 pid <> killed
    then (
      ok := false;
      Printf.eprintf
        "cycle %d: mmingest not killed while recording\n%s\n%!"
        i
        (read_file log));
    if not (appended_only !before) then ok := false;
    before := logs dir
  done;
  expect
    "mmingest datalayer-record: each SIGKILL hit a running recorder, logs append-only"
    !ok;
  report_problems
    "mmingest datalayer-record: after SIGKILLs every row has its intact body"
    dir;
  let rs = rows dir in
  expect
    "mmingest datalayer-record: restarts after SIGKILL keep recording"
    (List.length rs >= 6);
  expect
    "mmingest datalayer-record: a refused connection is a null status and a \
     CurlException body"
    (rs <> []
     && List.for_all
          (fun (_, sha, r) ->
             Yojson.Safe.Util.member "status" r = `Null
             && String.starts_with ~prefix:"CurlException(" (D.body dir sha))
          rs)
;;

let can_lock dir =
  let fd = Unix.openfile (Filename.concat dir ".writer.lock") [ Unix.O_RDWR ] 0 in
  Fun.protect ~finally:(fun () -> Unix.close fd) (fun () -> L.flock_exclusive fd)
;;

let () =
  let dir = tmp_dir () in
  let logs_dir = tmp_dir () in
  let log name = Filename.concat logs_dir name in
  let a = record ~log:(log "a") three dir in
  expect "flock: the first recorder records" (until (fun () -> rows dir <> []));
  expect "flock: its directory's lock is held" (not (can_lock dir));
  let b = record ~log:(log "b") three dir in
  expect "flock: a second recorder exits 1" (exited b = Some (Unix.WEXITED 1));
  expect
    "flock: and says the directory has a running writer"
    (contains (read_file (log "b")) "has a running writer");
  expect "flock: the first recorder runs on" (running a);
  expect "flock: SIGKILL ends the first recorder" (kill9 a = killed);
  let n = List.length (rows dir) in
  let c = record ~log:(log "c") three dir in
  expect
    "flock: the lock passes to the next recorder"
    (until (fun () -> List.length (rows dir) > n));
  expect "flock: which holds it" (not (can_lock dir));
  expect "flock: SIGTERM stops it with status 0" (stop c = Some (Unix.WEXITED 0));
  expect "flock: and frees the lock" (can_lock dir)
;;

(* A log cut twice, once mid-file and once at its end, as a kill inside a row's write leaves it. *)
let () =
  let dir = tmp_dir () in
  let log = Filename.concat (tmp_dir ()) "mmingest.log" in
  let t0 = L.now_ms () in
  let seed name body =
    ignore
      (D.get
         { D.http = (fun _ _ -> { D.status = Some 200; body })
         ; out_dir = dir
         ; now = (fun () -> t0)
         }
         name
         (Printf.sprintf "https://127.0.0.1:%d/%s" refused_port name)
         None
         ([], [])
       : D.record)
  in
  let path = L.day_file dir "datalayer" t0 in
  let cut text = ignore (tear dir text : bool) in
  seed "f0" "seeded f0";
  cut ({|{"feed":"f1","url":"https://example.invalid/caf|} ^ "\xc3");
  seed "f2" "seeded f2";
  cut {|{"feed":"f2","url":"htt|};
  let seeded = read_file path in
  let pid = record ~log (feeds_file [ "f0", 1; "f1", 0; "f2", 1 ]) dir in
  let recorded = until (fun () -> List.length (rows dir) > 2) in
  expect "torn lines: the recorder starts and records" recorded;
  expect "torn lines: SIGTERM stops it with status 0" (stop pid = Some (Unix.WEXITED 0));
  let err = read_file log in
  expect
    "torn lines: both cut lines are named on stderr"
    (contains err (path ^ ":2") && contains err (path ^ ":4"));
  let now = read_file path in
  expect "torn lines: the cut bytes are kept" (String.starts_with ~prefix:seeded now);
  if L.day t0 = L.day (L.now_ms ())
  then
    expect
      "torn lines: the next row starts on a line of its own"
      (String.length now > String.length seeded && now.[String.length seeded] = '\n');
  let after =
    String.sub now (String.length seeded) (String.length now - String.length seeded)
  in
  expect
    "torn lines: every row after them parses"
    (List.for_all
       (fun l ->
          l = ""
          ||
          match Yojson.Safe.from_string l with
          | _ -> true
          | exception Yojson.Json_error _ -> false)
       (String.split_on_char '\n' after));
  expect
    "torn lines: the rows beyond the cut line were read (only the due feed was polled)"
    (List.map (fun (f, _, _) -> f) (rows dir)
     |> List.filter (fun f -> f <> "f0" && f <> "f2")
     |> fun fs -> fs <> [] && List.for_all (( = ) "f1") fs);
  expect
    "torn lines: the seeded rows are still read"
    (List.length (List.filter (fun (f, _, _) -> f = "f0" || f = "f2") (rows dir)) = 2);
  report_problems "torn lines: every row has its intact body" dir
;;

let () = finish ()

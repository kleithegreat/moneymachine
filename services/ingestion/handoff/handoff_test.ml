(* The datalayer cutover's store handoff, rehearsed offline (wiki/systems/ingest-ocaml.md, Cutover;
   audit/program/python-extinction.md, step 5e): one disposable directory is recorded by the deployed
   Python recorder, then by the OCaml one, then by the Python again, as the cut and its way back would.
   Each side runs as a real process with its own writer and reader; nothing is reimplemented here:
   - Python: ingest.datalayer.main itself, its feeds, keys, HTTP transport, spacing and tick replaced
     by synthetic ones (httpx.MockTransport, as ingest/tests do), and ingest.live.recording alone for
     the lock;
   - OCaml: mmingest datalayer-record (HTTPS only, so here refused connections) and
     datalayer_crash_child (the same Datalayer.run over a synthetic transport, never installed).
   What crosses the cut must survive it, checked after every phase:
   - every byte either side wrote stays a prefix of its log, and every stored body keeps its bytes;
   - body before row: every row, whoever wrote it, names an intact body both readers decompress to its
     sha256 and length, also after SIGKILLs inside body writes on both sides;
   - a torn tail left by one side is skipped by both readers, named identically, and the other side's
     next row starts on a line of its own;
   - each side schedules from the other's rows: a feed the other polled within its period is not
     polled again;
   - the writer lock excludes the other language's recorder, and a SIGKILL releases it to the other;
   - at the end both readers give the same rows and the same last polls.
   No network, no recording, no production configuration: synthetic feeds only (hosts under .invalid, and a
   loopback port that refuses). A kill is not a power cut (crash_test.ml's header). Kill times are random;
   the seed is printed. Rows are ASCII (json.dumps with ensure_ascii), so the torn tails here are ASCII:
   live.py raises on a cut UTF-8 sequence (the deliberate difference in the wiki), which no row of either
   recorder can contain. *)

open Support
module D = Ingest.Datalayer
module L = Ingest.Live

(* The kill schedule's seed: $HANDOFF_SEED to rerun a printed one, else random. It fixes the test's own
   choices (when each kill comes after the rows it waits for), not the processes' timing, so a rerun
   repeats the schedule and its landing points only roughly. *)
let () =
  let seed =
    match Sys.getenv_opt "HANDOFF_SEED" with
    | None | Some "" ->
      Random.self_init ();
      Random.bits ()
    | Some s ->
      (match int_of_string_opt s with
       | Some n -> n
       | None ->
         Printf.eprintf "HANDOFF_SEED is not an integer: %S\n%!" s;
         exit 2)
  in
  Printf.printf "seed %d\n%!" seed;
  Random.init seed
;;

let up = Filename.concat (Filename.dirname Sys.executable_name) Filename.parent_dir_name
let mmingest = Filename.concat up "mmingest.exe"
let child = Filename.concat up "datalayer_crash_child.exe"
let python = Option.value (Sys.getenv_opt "MM_PYTHON") ~default:"python3"

(* The repository, for ingest/*.py: $INGEST_REPO (the Nix check), else the checkout around
   _build/default/services/ingestion/handoff. *)
let repo =
  match Sys.getenv_opt "INGEST_REPO" with
  | Some r -> r
  | None -> Unix.realpath (Filename.concat (Sys.getcwd ()) "../../../../..")
;;

let py_env =
  Array.append
    [| "PYTHONPATH=" ^ repo; "PYTHONDONTWRITEBYTECODE=1" |]
    (Array.of_list
       (List.filter
          (fun v ->
             not
               (String.starts_with ~prefix:"PYTHONPATH=" v
                || String.starts_with ~prefix:"PYTHONDONTWRITEBYTECODE=" v))
          (Array.to_list (Unix.environment ()))))
;;

(* The Python recorder: datalayer.main on [OUT_DIR] over the feeds of the JSON [SPEC], every response a
   fresh synthetic body (its pid and call in its first line, then [size] random bytes). *)
let py_main =
  {|import json, os, random, sys
import httpx
from ingest import datalayer as d
out, spec = sys.argv[1], json.loads(sys.argv[2])
n = [0]
def respond(request):
    n[0] += 1
    head = f"python pid={os.getpid()} call={n[0]} {request.url}\n".encode()
    return httpx.Response(200, content=head + random.Random(os.getpid() * 1_000_003 + n[0]).randbytes(spec["size"]))
client = httpx.Client
httpx.Client = lambda **kw: client(transport=httpx.MockTransport(respond), **kw)
d.feeds = lambda: spec
d.secrets = lambda: {}
d.SPACING = 0
d.TICK = 0.05
d.main(out)
|}
;;

(* The Python writer lock alone: live.recording, then wait. *)
let py_lock =
  {|import sys, time
from ingest.live import recording
stop = recording(sys.argv[1])
print("held", flush=True)
stop.wait(600)
|}
;;

(* The Python readers over the whole store: a line a row (feed, sha256, sent, bytes, whether
   datalayer.body gives its digest and length), then last_polls as JSON. *)
let py_verify =
  {|import hashlib, json, sys
from ingest import datalayer as d, live
out = sys.argv[1]
for r in live.read(out, "datalayer"):
    try:
        b = d.body(out, r["sha256"])
        ok = hashlib.sha256(b).hexdigest() == r["sha256"] and len(b) == r["bytes"]
    except Exception:
        ok = False
    print(r["feed"], r["sha256"], r["sent"], r["bytes"], "ok" if ok else "BAD", sep="\t")
print("last", json.dumps(d.last_polls(out), sort_keys=True), sep="\t")
|}
;;

let rec waitpid flags pid =
  try Unix.waitpid flags pid with
  | Unix.Unix_error (Unix.EINTR, _, _) -> waitpid flags pid
;;

let until ?(timeout = 30.) p =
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

let exited ?(timeout = 20.) pid =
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

(* Every process spawned here: killed at exit (below), so a failed check leaves no recorder running. *)
let spawned = ref []

(* [prog args] in [env], stdout to [out] and stderr to [err] (appended). *)
let spawn ?(env = Unix.environment ()) ~out ~err prog args =
  let null = Unix.openfile "/dev/null" [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0 in
  let open_log p =
    Unix.openfile p [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_APPEND; Unix.O_CLOEXEC ] 0o644
  in
  let o = open_log out in
  let e = if err = out then o else open_log err in
  let pid = Unix.create_process_env prog (Array.of_list (prog :: args)) env null o e in
  spawned := pid :: !spawned;
  Unix.close null;
  Unix.close o;
  if err <> out then Unix.close e;
  pid
;;

let logs_dir = tmp_dir ()
let log name = Filename.concat logs_dir name

let spawn_py ~out ~err script args =
  spawn ~env:py_env ~out ~err python ("-c" :: script :: args)
;;

let killed = Some (Unix.WSIGNALED Sys.sigkill)
let terminated_ok = Some (Unix.WEXITED 0)

let kill9 pid =
  Unix.kill pid Sys.sigkill;
  exited pid
;;

let stop pid =
  Unix.kill pid Sys.sigterm;
  exited pid
;;

(* [script args] to completion: its status, stdout and stderr. *)
let run_py ~name script args =
  let out = log (name ^ ".out")
  and err = log (name ^ ".err") in
  List.iter (fun p -> if Sys.file_exists p then Sys.remove p) [ out; err ];
  let status = exited ~timeout:60. (spawn_py ~out ~err script args) in
  status, read_file out, read_file err
;;

(* The store's rows by the OCaml reader, with what it says on stderr. *)
let read_rows dir = capture_stderr (fun () -> L.read dir "datalayer")
let field k r = Yojson.Safe.Util.member k r
let feed r = Yojson.Safe.Util.(to_string (field "feed" r))
let sha r = Yojson.Safe.Util.(to_string (field "sha256" r))
let rows dir = fst (read_rows dir)
let feeds_of rs = List.sort_uniq compare (List.map feed rs)

let drop n l =
  let rec go n l = if n <= 0 then l else go (n - 1) (List.tl l) in
  go n l
;;

let sha256_hex s = Digestif.SHA256.(to_hex (digest_string s))

(* What breaks body before row for the OCaml reader: a row whose body is missing, damaged or not its
   length, or a damaged body under its final name. *)
let problems dir =
  let raw =
    try Array.to_list (Sys.readdir (D.raw_dir dir)) with
    | Sys_error _ -> []
  in
  let good digest n =
    match D.body dir digest with
    | b -> sha256_hex b = digest && (n < 0 || String.length b = n)
    | exception _ -> false
  in
  List.filter_map
    (fun r ->
       if good (sha r) Yojson.Safe.Util.(to_int (field "bytes" r))
       then None
       else Some ("row without its intact body: " ^ sha r))
    (rows dir)
  @ List.filter_map
      (fun n ->
         if
           Filename.check_suffix n ".gz" && not (good (Filename.chop_suffix n ".gz") (-1))
         then Some ("damaged body under its final name: " ^ n)
         else None)
      raw
;;

let report_problems name dir =
  let ps = problems dir in
  List.iter (fun p -> Printf.eprintf "  %s\n%!" p) ps;
  expect name (ps = [])
;;

(* What has been written, to hold every later phase to: each log's bytes and each stored body's
   digest of its file bytes. *)
type snapshot =
  { logs : (string * string) list
  ; bodies : (string * string) list
  }

let snapshot dir =
  let raw =
    try Array.to_list (Sys.readdir (D.raw_dir dir)) with
    | Sys_error _ -> []
  in
  { logs = List.map (fun p -> p, read_file p) (L.files dir "datalayer")
  ; bodies =
      List.filter_map
        (fun n ->
           if Filename.check_suffix n ".gz"
           then (
             let p = Filename.concat (D.raw_dir dir) n in
             Some (p, sha256_hex (read_file p)))
           else None)
        raw
  }
;;

let kept s =
  List.for_all
    (fun (p, old) -> Sys.file_exists p && String.starts_with ~prefix:old (read_file p))
    s.logs
  && List.for_all
       (fun (p, h) -> Sys.file_exists p && sha256_hex (read_file p) = h)
       s.bodies
;;

(* Append [text] to the newest log, as a kill inside a row's write leaves it; the log's path. *)
let tear dir text =
  let newest = List.hd (List.rev (L.files dir "datalayer")) in
  Out_channel.with_open_gen
    [ Open_append; Open_wronly; Open_binary ]
    0o644
    newest
    (fun oc -> output_string oc text);
  newest
;;

(* After a torn tail at the end of [path] (its bytes [before]), the next row starts on a line of its own:
   if [path] grew, the byte after [before] is a newline. A new day file would leave it as it was. *)
let separated path before =
  let now = read_file path in
  String.starts_with ~prefix:before now
  && (String.length now = String.length before || now.[String.length before] = '\n')
;;

let torn_lines err =
  List.filter
    (fun l -> String.starts_with ~prefix:"torn record skipped: " l)
    (String.split_on_char '\n' err)
;;

(* The loopback port that refuses: bound, never listening. *)
let refused_port =
  let s = Unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
  Unix.bind s (Unix.ADDR_INET (Unix.inet_addr_loopback, 0));
  match Unix.getsockname s with
  | Unix.ADDR_INET (_, port) -> port
  | _ -> assert false
;;

let feeds_json ~host every =
  Printf.sprintf
    {|{"user_agent": "mm-handoff-test", "size": 300000, "feeds": [%s]}|}
    (String.concat
       ", "
       (List.map
          (fun (name, every_h) ->
             Printf.sprintf
               {|{"name": "%s", "every_h": %d, "url": "https://%s/%s"}|}
               name
               every_h
               host
               name)
          every))
;;

(* The Python's feeds: two hourly ones it polls once, and one due at every tick with large bodies.
   synthetic-0 is also a feed of datalayer_crash_child, which polls it at every tick. *)
let py_spec =
  feeds_json ~host:"synthetic.invalid" [ "f-hourly", 1; "synthetic-0", 1; "py-big", 0 ]
;;

(* mmingest's feeds: the Python's two hourly ones, and one of its own due at every tick. *)
let mm_feeds =
  let path = log "feeds.json" in
  write_file
    path
    (feeds_json
       ~host:(Printf.sprintf "127.0.0.1:%d" refused_port)
       [ "f-hourly", 1; "synthetic-0", 1; "f-due", 0 ]);
  path
;;

let no_keys = log "absent.keys.env"
let dir = tmp_dir ()

(* Registered after the temporary directories, so it runs before their removal. *)
let () =
  at_exit (fun () ->
    List.iter
      (fun pid ->
         try
           Unix.kill pid Sys.sigkill;
           ignore (waitpid [] pid : int * Unix.process_status)
         with
         | Unix.Unix_error _ -> ())
      !spawned)
;;

(* Phase 1: the Python recorder, killed with SIGKILL three times at random, mostly inside its body
   writes, then a torn tail on its log. *)
let after_python, python_tear =
  let ok = ref true in
  for i = 1 to 3 do
    let n = List.length (rows dir) in
    let pid = spawn_py ~out:(log "py1") ~err:(log "py1") py_main [ dir; py_spec ] in
    let started =
      until (fun () ->
        let rs = rows dir in
        List.length rs >= n + 4
        && (i > 1
            || List.for_all
                 (fun f -> List.mem f (feeds_of rs))
                 [ "f-hourly"; "synthetic-0" ]))
    in
    Unix.sleepf (Random.float 0.3);
    let alive = running pid in
    if (not started) || (not alive) || kill9 pid <> killed
    then (
      ok := false;
      Printf.eprintf
        "python cycle %d: not killed while recording\n%s\n%!"
        i
        (read_file (log "py1")))
  done;
  expect "python: three SIGKILLs each hit a running recorder" !ok;
  let rs = rows dir in
  expect
    "python: the hourly feeds were polled once, across its restarts"
    (List.length (List.filter (fun r -> feed r = "f-hourly" || feed r = "synthetic-0") rs)
     = 2);
  report_problems "python: the OCaml reader finds every python row's body intact" dir;
  let path = tear dir {|{"feed":"py-big","url":"https://synthetic.invalid/py-b|} in
  snapshot dir, (path, read_file path)
;;

(* The two readers' views of the store must agree; [name] labels the phase. *)
let readers_agree name =
  let status, out, err = run_py ~name:("verify-" ^ name) py_verify [ dir ] in
  expect (name ^ ": the python readers run") (status = terminated_ok);
  let lines = List.filter (( <> ) "") (String.split_on_char '\n' out) in
  let py_rows, py_last =
    List.partition (fun l -> not (String.starts_with ~prefix:"last\t" l)) lines
  in
  let rs, ml_err = read_rows dir in
  let ml_rows =
    List.map
      (fun r ->
         Printf.sprintf
           "%s\t%s\t%d\t%d\tok"
           (feed r)
           (sha r)
           Yojson.Safe.Util.(to_int (field "sent" r))
           Yojson.Safe.Util.(to_int (field "bytes" r)))
      rs
  in
  expect
    (name ^ ": python reads every row's body intact")
    (List.for_all (fun l -> String.ends_with ~suffix:"\tok" l) py_rows);
  expect (name ^ ": both readers give the same rows, in order") (py_rows = ml_rows);
  (* Both read the logs twice, rows then last polls, so each names every torn line twice. *)
  let last, last_err = capture_stderr (fun () -> D.last_polls dir) in
  let ml_last =
    Hashtbl.to_seq last
    |> List.of_seq
    |> List.sort compare
    |> List.map (fun (k, v) -> k, `Int v)
  in
  let py_last =
    match py_last with
    | [ l ] ->
      (match Yojson.Safe.from_string (String.sub l 5 (String.length l - 5)) with
       | `Assoc kv -> Some (List.sort compare kv)
       | _ | (exception _) -> None)
    | _ -> None
  in
  expect (name ^ ": both give the same last polls") (py_last = Some ml_last);
  expect
    (name ^ ": both name the same torn lines")
    (torn_lines err <> [] && torn_lines err = torn_lines (ml_err ^ last_err))
;;

let () = readers_agree "after the python"

(* Phase 2: the writer lock across languages, a python holding it. *)
let () =
  let holder = spawn_py ~out:(log "lock1") ~err:(log "lock1") py_lock [ dir ] in
  expect
    "lock: the python recorder holds the directory"
    (until (fun () -> contains (read_file (log "lock1")) "held"));
  let n = List.length (rows dir) in
  let mm =
    spawn
      ~out:(log "mm-locked")
      ~err:(log "mm-locked")
      mmingest
      [ "datalayer-record"; dir; "--feeds"; mm_feeds; "--keys"; no_keys ]
  in
  expect
    "lock: mmingest exits 1 on the python's directory"
    (exited mm = Some (Unix.WEXITED 1));
  expect
    "lock: and says it has a running writer"
    (contains (read_file (log "mm-locked")) "has a running writer");
  expect "lock: having recorded nothing" (List.length (rows dir) = n && kept after_python);
  expect "lock: the python holder runs on" (running holder);
  expect "lock: SIGKILL ends the python holder" (kill9 holder = killed)
;;

(* Phase 3a: mmingest takes the store over, schedules from the python's rows: of its feeds only f-due,
   which the python never polled, is due; the hourly ones the python polled are not. *)
let () =
  let n = List.length (rows dir) in
  let mm =
    spawn
      ~out:(log "mm")
      ~err:(log "mm")
      mmingest
      [ "datalayer-record"; dir; "--feeds"; mm_feeds; "--keys"; no_keys ]
  in
  let polled = until (fun () -> List.mem "f-due" (feeds_of (drop n (rows dir)))) in
  expect "mmingest: takes the lock the python held and records" polled;
  Unix.sleepf 0.3;
  expect "mmingest: SIGTERM stops it with status 0" (stop mm = terminated_ok);
  let fresh = drop n (rows dir) in
  expect
    "mmingest: polls only the feed the python left due"
    (fresh <> [] && feeds_of fresh = [ "f-due" ]);
  expect
    "mmingest: names the python's torn line"
    (contains (read_file (log "mm")) ("torn record skipped: " ^ fst python_tear));
  expect "mmingest: every python byte is kept, every body unchanged" (kept after_python);
  expect
    "mmingest: its first row starts on a line of its own after the torn tail"
    (separated (fst python_tear) (snd python_tear));
  report_problems "mmingest: every row has its intact body" dir
;;

(* Phase 3b: the OCaml recorder over a synthetic transport, killed inside its large body writes; on its
   first run, a python recorder is refused the lock it holds. Then a torn tail on its log. *)
let after_ocaml, ocaml_tear =
  let ok = ref true in
  for i = 1 to 4 do
    let n = List.length (rows dir) in
    let pid = spawn ~out:(log "child") ~err:(log "child") child [ dir ] in
    if not (until (fun () -> List.length (rows dir) >= n + 4)) then ok := false;
    if i = 1
    then (
      let status, _, err = run_py ~name:"lock2" py_lock [ dir ] in
      expect
        "lock: a python recorder exits 1 on the OCaml's directory"
        (status = Some (Unix.WEXITED 1));
      expect
        "lock: and says it has a running writer"
        (contains err "has a running writer"));
    Unix.sleepf (Random.float 0.4);
    let alive = running pid in
    if (not alive) || kill9 pid <> killed
    then (
      ok := false;
      Printf.eprintf
        "ocaml cycle %d: not killed while recording\n%s\n%!"
        i
        (read_file (log "child")))
  done;
  expect "ocaml: four SIGKILLs each hit a running recorder" !ok;
  expect "ocaml: every earlier byte is kept, every body unchanged" (kept after_python);
  expect
    "ocaml: it polled synthetic-0, which the python polled first"
    (List.length (List.filter (fun r -> feed r = "synthetic-0") (rows dir)) > 1);
  report_problems "ocaml: every row has its intact body" dir;
  let path =
    tear dir {|{"feed":"synthetic-1","url":"https://synthetic.invalid/feed-1","sent":|}
  in
  snapshot dir, (path, read_file path)
;;

let () = readers_agree "after the ocaml"

(* Phase 4: the way back: the python recorder resumes on the OCaml's store, schedules from its rows (only
   py-big is due; synthetic-0, polled by the OCaml moments ago, and f-hourly are not), and stops cleanly. *)
let () =
  let n = List.length (rows dir) in
  let pid = spawn_py ~out:(log "py2") ~err:(log "py2") py_main [ dir; py_spec ] in
  let polled = until (fun () -> List.length (drop n (rows dir)) >= 3) in
  expect "python again: takes the lock and records" polled;
  expect "python again: SIGTERM stops it with status 0" (stop pid = terminated_ok);
  let fresh = drop n (rows dir) in
  expect
    "python again: polls only the feed the OCaml left due"
    (fresh <> [] && feeds_of fresh = [ "py-big" ]);
  expect
    "python again: names both torn lines"
    (let err = read_file (log "py2") in
     contains err ("torn record skipped: " ^ fst python_tear)
     && contains err ("torn record skipped: " ^ fst ocaml_tear));
  expect
    "python again: every earlier byte is kept, every body unchanged"
    (kept after_python && kept after_ocaml);
  expect
    "python again: its first row starts on a line of its own after the torn tail"
    (separated (fst ocaml_tear) (snd ocaml_tear));
  report_problems "python again: every row has its intact body" dir
;;

let () = readers_agree "after the way back"
let () = finish ()

(* Tests for OCaml mirror and verify parity (invariants of the retired ops/live.py; wiki/cluster.md §5). *)

let failures = ref 0

let expect name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.eprintf "FAIL %s\n%!" name)
;;

let contains s sub =
  let n = String.length s
  and m = String.length sub in
  let rec go i = i + m <= n && (String.sub s i m = sub || go (i + 1)) in
  go 0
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
    Unix.mkdir d 0o755)
;;

let write_file ?(append = false) path data =
  mkdir_p (Filename.dirname path);
  let flag = if append then Open_append else Open_trunc in
  Out_channel.with_open_gen
    [ Open_wronly; Open_creat; Open_binary; flag ]
    0o644
    path
    (fun oc -> Out_channel.output_string oc data)
;;

let read_file path = In_channel.with_open_bin path In_channel.input_all

let truncate_file path len =
  let fd = Unix.openfile path [ Unix.O_WRONLY ] 0o644 in
  Fun.protect
    ~finally:(fun () -> Unix.close fd)
    (fun () -> Unix.LargeFile.ftruncate fd len)
;;

let sha256_string s = Digestif.SHA256.(to_hex (digest_string s))
let mirror_bin = Filename.concat (Filename.dirname Sys.executable_name) "mirror_main.exe"

let faults_bin =
  Filename.concat (Filename.dirname Sys.executable_name) "mirror_faults.exe"
;;

let scratch = Unix.realpath (Filename.temp_dir "mm-mirror-test." "")
let () = at_exit (fun () -> rm_rf scratch)

let spawn_mirror args =
  let out_file = Filename.temp_file ~temp_dir:scratch "stdout." ".log" in
  let err_file = Filename.temp_file ~temp_dir:scratch "stderr." ".log" in
  let out_fd =
    Unix.openfile
      out_file
      [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_TRUNC; Unix.O_CLOEXEC ]
      0o600
  in
  let err_fd =
    Unix.openfile
      err_file
      [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_TRUNC; Unix.O_CLOEXEC ]
      0o600
  in
  let null = Unix.openfile "/dev/null" [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0 in
  let argv = Array.of_list (mirror_bin :: args) in
  let pid = Unix.create_process mirror_bin argv null out_fd err_fd in
  Unix.close out_fd;
  Unix.close err_fd;
  Unix.close null;
  pid, out_file, err_file
;;

let wait_mirror (pid, out_file, err_file) =
  let rec wait () =
    try snd (Unix.waitpid [] pid) with
    | Unix.Unix_error (Unix.EINTR, _, _) -> wait ()
  in
  let code =
    match wait () with
    | Unix.WEXITED n -> n
    | Unix.WSIGNALED _ | Unix.WSTOPPED _ -> -1
  in
  code, read_file out_file, read_file err_file
;;

let run_mirror args = wait_mirror (spawn_mirror args)
let fst3 (a, _, _) = a

let volume_paths =
  [ "hl", "data/live"
  ; "sources", "data/sources_live"
  ; "datalayer", "data/datalayer"
  ; "thesis", "data/thesis"
  ; "agent", "data/agent"
  ]
;;

let make_env name =
  let root = Filename.concat scratch name in
  rm_rf root;
  let app = Filename.concat root "app"
  and out = Filename.concat root "mirror" in
  List.iter (fun (_, p) -> mkdir_p (Filename.concat app p)) volume_paths;
  app, out
;;

let with_db path f =
  let db = Sqlite3.db_open path in
  Fun.protect ~finally:(fun () -> ignore (Sqlite3.db_close db)) (fun () -> f db)
;;

let exec_ok db sql =
  match Sqlite3.exec db sql with
  | Sqlite3.Rc.OK -> ()
  | rc -> failwith (Printf.sprintf "sql %s failed (%s)" sql (Sqlite3.Rc.to_string rc))
;;

let integrity_check_ok path =
  with_db path (fun db ->
    let stmt = Sqlite3.prepare db "PRAGMA integrity_check" in
    Fun.protect
      ~finally:(fun () -> ignore (Sqlite3.finalize stmt))
      (fun () ->
         Sqlite3.step stmt = Sqlite3.Rc.ROW
         && Sqlite3.column stmt 0 = Sqlite3.Data.TEXT "ok"
         && Sqlite3.step stmt = Sqlite3.Rc.DONE))
;;

let select_ints path query =
  with_db path (fun db ->
    let stmt = Sqlite3.prepare db query in
    Fun.protect
      ~finally:(fun () -> ignore (Sqlite3.finalize stmt))
      (fun () ->
         let rec loop acc =
           match Sqlite3.step stmt with
           | Sqlite3.Rc.ROW ->
             let v =
               match Sqlite3.column stmt 0 with
               | Sqlite3.Data.INT i -> Int64.to_int i
               | _ -> failwith "expected int"
             in
             loop (v :: acc)
           | Sqlite3.Rc.DONE -> List.rev acc
           | _ -> failwith "step error"
         in
         loop []))
;;

let manifest_files path =
  let json = Yojson.Safe.from_string (read_file path) in
  match json with
  | `Assoc kv ->
    (match List.assoc_opt "files" kv with
     | Some (`Assoc files) -> files
     | _ -> failwith "missing files object")
  | _ -> failwith "manifest not object"
;;

let manifest_entry_size path rel =
  match List.assoc_opt rel (manifest_files path) with
  | Some (`Assoc fields) ->
    (match List.assoc_opt "size" fields with
     | Some (`Int i) -> Int64.of_int i
     | Some (`Intlit s) -> Int64.of_string s
     | _ -> failwith "bad size")
  | _ -> failwith ("missing manifest entry " ^ rel)
;;

(* 1. Initial mirror + verify pass across all 5 volumes, excluding transient artifacts,
      including WAL-mode SQLite ledger backup & capacity report schema. *)
let test_initial_and_append () =
  let app, out = make_env "initial_and_append" in
  let hl = Filename.concat app "data/live"
  and dl = Filename.concat app "data/datalayer"
  and thesis = Filename.concat app "data/thesis"
  and agent = Filename.concat app "data/agent" in
  write_file (Filename.concat hl "polls-1.jsonl") "{\"a\":1}\n";
  write_file (Filename.concat hl "scratch.tmp") "transient";
  write_file (Filename.concat hl ".writer.lock") "";
  let body = "raw-body-bytes" in
  let body_sha = sha256_string body in
  write_file (Filename.concat dl ("raw/" ^ body_sha ^ ".gz")) body;
  write_file
    (Filename.concat dl "datalayer-20261020.jsonl")
    (Printf.sprintf "{\"sha256\":%S}\n" body_sha);
  write_file (Filename.concat thesis "other") "original";
  let thesis_db = Filename.concat thesis "ledger.sqlite" in
  with_db thesis_db (fun db ->
    exec_ok db "CREATE TABLE t (x INTEGER)";
    exec_ok db "INSERT INTO t VALUES (1)");
  let agent_db = Filename.concat agent "agent.sqlite" in
  with_db agent_db (fun db ->
    exec_ok db "PRAGMA journal_mode=WAL";
    exec_ok db "CREATE TABLE runs (id INTEGER)";
    exec_ok db "INSERT INTO runs VALUES (10)");
  let c1, _, e1 = run_mirror [ "mirror"; app; out ] in
  expect "initial mirror exits 0" (c1 = 0 && e1 = "");
  let c2, o2, e2 = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
  expect
    "initial verify exits 0 and prints verified"
    (c2 = 0 && String.trim o2 = "verified" && e2 = "");
  expect
    "all five volume manifests exist"
    (List.for_all
       (fun (v, _) -> Sys.file_exists (Filename.concat out (v ^ "/MANIFEST.json")))
       volume_paths);
  let hl_files = manifest_files (Filename.concat out "hl/MANIFEST.json") in
  expect "hl excludes .tmp and .writer.lock" (List.map fst hl_files = [ "polls-1.jsonl" ]);
  expect
    "hl scratch.tmp not copied"
    (not (Sys.file_exists (Filename.concat out "hl/scratch.tmp")));
  expect
    "agent wal/shm sidecars excluded from mirror"
    ((not (Sys.file_exists (Filename.concat out "agent/agent.sqlite-wal")))
     && not (Sys.file_exists (Filename.concat out "agent/agent.sqlite-shm")));
  expect
    "mirrored thesis ledger passes integrity_check"
    (integrity_check_ok (Filename.concat out "thesis/ledger.sqlite"));
  expect
    "mirrored WAL agent ledger passes integrity_check"
    (integrity_check_ok (Filename.concat out "agent/agent.sqlite"));
  expect
    "mirrored agent ledger has row 10"
    (select_ints (Filename.concat out "agent/agent.sqlite") "SELECT id FROM runs" = [ 10 ]);
  (* Verify MANIFEST.json is accepted by Capacity.report_problems *)
  let hl_manifest_text = read_file (Filename.concat out "hl/MANIFEST.json") in
  let cap_ok =
    match
      Capacity.report_problems ~now:(Unix.gettimeofday () +. 1.0) hl_manifest_text
    with
    | Ok _ -> true
    | Error _ -> false
  in
  expect "manifest passes Capacity.report_problems schema" cap_ok;
  (* Grow append-only .jsonl, update plain file, update SQLite ledger *)
  write_file ~append:true (Filename.concat hl "polls-1.jsonl") "{\"a\":2}\n";
  write_file (Filename.concat thesis "other") "replacement";
  with_db thesis_db (fun db -> exec_ok db "INSERT INTO t VALUES (2)");
  with_db agent_db (fun db -> exec_ok db "INSERT INTO runs VALUES (20)");
  let c3, _, e3 = run_mirror [ "mirror"; app; out ] in
  expect "append + update mirror exits 0" (c3 = 0 && e3 = "");
  expect
    "appended day file contents match"
    (read_file (Filename.concat out "hl/polls-1.jsonl") = "{\"a\":1}\n{\"a\":2}\n");
  expect
    "manifest day file size updated to 16"
    (manifest_entry_size (Filename.concat out "hl/MANIFEST.json") "polls-1.jsonl" = 16L);
  expect
    "plain file updated to replacement"
    (read_file (Filename.concat out "thesis/other") = "replacement");
  expect
    "mirrored thesis ledger has rows [1; 2]"
    (select_ints (Filename.concat out "thesis/ledger.sqlite") "SELECT x FROM t ORDER BY x"
     = [ 1; 2 ]);
  expect
    "mirrored agent ledger has rows [10; 20]"
    (select_ints
       (Filename.concat out "agent/agent.sqlite")
       "SELECT id FROM runs ORDER BY id"
     = [ 10; 20 ]);
  let c4, _, _ = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
  expect "verify after append + update exits 0" (c4 = 0)
;;

(* 2. Refusal cases on day files: shrinking, altered historical prefix, vanished source, lost mirror bytes *)
let test_day_refusals () =
  let app, out = make_env "day_refusals" in
  let hl = Filename.concat app "data/live" in
  let day = Filename.concat hl "polls-1.jsonl" in
  write_file day "{\"a\":1}\n{\"a\":2}\n";
  expect
    "setup mirror ok"
    (let c, _, _ = run_mirror [ "mirror"; app; out ] in
     c = 0);
  let hl_manifest = Filename.concat out "hl/MANIFEST.json" in
  let saved_manifest = read_file hl_manifest in
  (* Shrinking day file refused *)
  truncate_file day 4L;
  let c_shrink, _, err_shrink = run_mirror [ "mirror"; app; out ] in
  expect
    "shrinking day file refused"
    (c_shrink <> 0 && contains err_shrink "changed below");
  expect "shrinking preserves manifest" (read_file hl_manifest = saved_manifest);
  (* Altered historical prefix (same/longer length) refused by mirror AND verify *)
  write_file day "{\"a\":9}\n{\"a\":2}\n{\"a\":3}\n";
  let c_alt, _, err_alt = run_mirror [ "mirror"; app; out ] in
  expect
    "altered historical day file refused by mirror"
    (c_alt <> 0 && contains err_alt "changed below");
  expect "altered prefix preserves manifest" (read_file hl_manifest = saved_manifest);
  let c_ver_src, _, err_ver_src = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
  expect
    "altered source day prefix refused by verify"
    (c_ver_src <> 0 && contains err_ver_src "source hl/polls-1.jsonl differs");
  (* Restore valid content -> verify and mirror recover *)
  write_file day "{\"a\":1}\n{\"a\":2}\n";
  expect
    "restored day file verifies"
    (let c, _, _ = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
     c = 0);
  (* Vanished day file from source refused *)
  Unix.unlink day;
  let c_van, _, err_van = run_mirror [ "mirror"; app; out ] in
  expect "vanished day file refused by mirror" (c_van <> 0 && contains err_van "vanished");
  expect "vanished day preserves manifest" (read_file hl_manifest = saved_manifest);
  let c_ver_van, _, _ = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
  expect "vanished source day file refused by verify" (c_ver_van <> 0);
  (* Restore source; test mirror lost bytes (mirrored target shrank or vanished) *)
  write_file day "{\"a\":1}\n{\"a\":2}\n";
  let dst_day = Filename.concat out "hl/polls-1.jsonl" in
  truncate_file dst_day 2L;
  let c_lost, _, err_lost = run_mirror [ "mirror"; app; out ] in
  expect "shrunk mirrored target refused" (c_lost <> 0 && contains err_lost "lost bytes");
  Unix.unlink dst_day;
  let c_lost2, _, err_lost2 = run_mirror [ "mirror"; app; out ] in
  expect
    "missing mirrored target refused"
    (c_lost2 <> 0 && contains err_lost2 "lost bytes")
;;

(* 3. Vanished source ledger refused; corrupted source SQLite ledger refused *)
let test_ledger_refusals () =
  let app, out = make_env "ledger_refusals" in
  let thesis = Filename.concat app "data/thesis" in
  let db_path = Filename.concat thesis "ledger.sqlite" in
  with_db db_path (fun db ->
    exec_ok db "CREATE TABLE t (x INTEGER)";
    exec_ok db "INSERT INTO t VALUES (1)");
  expect
    "ledger setup mirror ok"
    (let c, _, _ = run_mirror [ "mirror"; app; out ] in
     c = 0);
  let manifest_path = Filename.concat out "thesis/MANIFEST.json" in
  let saved_manifest = read_file manifest_path in
  (* Vanished ledger refused *)
  Unix.unlink db_path;
  let c_van, _, err_van = run_mirror [ "mirror"; app; out ] in
  expect "vanished source ledger refused" (c_van <> 0 && contains err_van "vanished");
  expect "vanished ledger preserves manifest" (read_file manifest_path = saved_manifest);
  (* Restore valid ledger, introduce a corrupt bad.sqlite file *)
  with_db db_path (fun db ->
    exec_ok db "CREATE TABLE t (x INTEGER)";
    exec_ok db "INSERT INTO t VALUES (1)");
  let bad_db = Filename.concat thesis "bad.sqlite" in
  write_file bad_db "not a real sqlite database file";
  let c_bad, _, _ = run_mirror [ "mirror"; app; out ] in
  expect "corrupted source sqlite refused" (c_bad <> 0);
  expect
    "corrupted bad.sqlite not published"
    (not (Sys.file_exists (Filename.concat out "thesis/bad.sqlite")));
  expect "corrupted sqlite preserves manifest" (read_file manifest_path = saved_manifest);
  (* Also test B-tree corrupted SQLite DB (valid header, corrupt page payload) *)
  Unix.unlink bad_db;
  with_db bad_db (fun db ->
    exec_ok db "CREATE TABLE items (k INTEGER PRIMARY KEY, v TEXT)";
    for i = 1 to 200 do
      exec_ok
        db
        (Printf.sprintf "INSERT INTO items VALUES (%d, '%s')" i (String.make 64 'a'))
    done);
  let raw_db = Bytes.of_string (read_file bad_db) in
  let len = Bytes.length raw_db in
  if len > 4096 then Bytes.fill raw_db (len - 512) 256 '\xff';
  write_file bad_db (Bytes.to_string raw_db);
  let c_btree, _, _ = run_mirror [ "mirror"; app; out ] in
  expect "btree-corrupted source sqlite refused" (c_btree <> 0);
  expect
    "btree-corrupted sqlite not published"
    (not (Sys.file_exists (Filename.concat out "thesis/bad.sqlite")));
  expect
    "btree-corrupted sqlite preserves manifest"
    (read_file manifest_path = saved_manifest)
;;

(* 4. Verify refusals: missing volume manifest, corrupted mirrored flat file, corrupted mirrored sqlite *)
let test_verify_refusals () =
  let app, out = make_env "verify_refusals" in
  let thesis = Filename.concat app "data/thesis" in
  write_file (Filename.concat thesis "other") "original";
  let db_path = Filename.concat thesis "ledger.sqlite" in
  with_db db_path (fun db ->
    exec_ok db "CREATE TABLE t (x INTEGER)";
    exec_ok db "INSERT INTO t VALUES (1)");
  (* Empty mirror refused *)
  let c_empty, _, err_empty = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
  expect
    "empty mirror refused by verify"
    (c_empty <> 0 && contains err_empty "missing manifest");
  expect
    "verify setup mirror ok"
    (let c, _, _ = run_mirror [ "mirror"; app; out ] in
     c = 0);
  (* Corrupted mirrored flat file detected *)
  write_file (Filename.concat out "thesis/other") "corrupt!";
  let c_corrupt, _, err_corrupt = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
  expect
    "corrupted mirrored flat file detected by verify"
    (c_corrupt <> 0 && contains err_corrupt "thesis/other");
  (* Restore via fresh mirror *)
  write_file (Filename.concat thesis "other") "original2";
  expect
    "re-mirror restores clean file"
    (let c, _, _ = run_mirror [ "mirror"; app; out ] in
     c = 0);
  expect
    "re-verify ok"
    (let c, _, _ = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
     c = 0);
  (* Corrupted mirrored SQLite even if manifest matches size/sha256 -> caught by PRAGMA integrity_check *)
  let bad_bytes = String.make 4096 '\000' in
  write_file (Filename.concat out "thesis/ledger.sqlite") bad_bytes;
  let bad_sha = sha256_string bad_bytes in
  let manifest_path = Filename.concat out "thesis/MANIFEST.json" in
  let orig_json = Yojson.Safe.from_string (read_file manifest_path) in
  let patched_json =
    match orig_json with
    | `Assoc kv ->
      let files' =
        match List.assoc "files" kv with
        | `Assoc entries ->
          `Assoc
            (List.map
               (fun (k, v) ->
                  if k = "ledger.sqlite"
                  then
                    ( k
                    , `Assoc
                        [ "size", `Int 4096; "mtime", `Int 0; "sha256", `String bad_sha ]
                    )
                  else k, v)
               entries)
        | _ -> assert false
      in
      `Assoc (List.map (fun (k, v) -> if k = "files" then "files", files' else k, v) kv)
    | _ -> assert false
  in
  write_file manifest_path (Yojson.Safe.to_string patched_json);
  let c_bad_sql, _, err_bad_sql = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
  expect
    "corrupted mirrored sqlite caught by integrity_check even with matching sha256"
    (c_bad_sql <> 0 && contains err_bad_sql "integrity check");
  (* Missing single volume manifest refused *)
  expect
    "repair mirror"
    (let c, _, _ = run_mirror [ "mirror"; app; out ] in
     c = 0);
  Unix.unlink (Filename.concat out "sources/MANIFEST.json");
  let c_miss, _, err_miss = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
  expect
    "missing volume manifest refused by verify"
    (c_miss <> 0 && contains err_miss "sources" && contains err_miss "missing manifest")
;;

(* 5. Workspace (`work/`) files are plain (can rewrite shorter and unlink) & malformed datalayer bytes *)
let test_workspace_and_malformed_jsonl () =
  let app, out = make_env "workspace_and_malformed" in
  let thesis = Filename.concat app "data/thesis"
  and dl = Filename.concat app "data/datalayer" in
  let work = Filename.concat thesis "sessions/t0/m0/work/nested" in
  write_file (Filename.concat work "notes.jsonl") "a long original note\n";
  write_file (Filename.concat work "notes.sqlite") "initial note sqlite";
  write_file (Filename.concat dl "day.jsonl") "{\"sha256\":\n\xff\n";
  (* Stale staging files in destination do not break mirror *)
  write_file (Filename.concat out "thesis/stale.tmp") "leftover";
  write_file
    (Filename.concat out "thesis/sessions/t0/m0/work/nested/notes.jsonl.tmp")
    "leftover";
  expect
    "workspace initial mirror ok"
    (let c, _, _ = run_mirror [ "mirror"; app; out ] in
     c = 0);
  expect
    "agent manifest created after malformed datalayer line"
    (Sys.file_exists (Filename.concat out "agent/MANIFEST.json"));
  write_file (Filename.concat work "notes.jsonl") "new\n";
  write_file (Filename.concat work "notes.sqlite") "x\n";
  expect
    "verify passes before mirror updates workspace notes"
    (let c, _, _ = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
     c = 0);
  expect
    "mirror allows shrinking/rewritten work/ files"
    (let c, _, _ = run_mirror [ "mirror"; app; out ] in
     c = 0);
  expect
    "work/ notes updated"
    (read_file (Filename.concat out "thesis/sessions/t0/m0/work/nested/notes.jsonl")
     = "new\n");
  Unix.unlink (Filename.concat work "notes.jsonl");
  Unix.unlink (Filename.concat work "notes.sqlite");
  expect
    "mirror allows unlinking work/ files"
    (let c, _, _ = run_mirror [ "mirror"; app; out ] in
     c = 0);
  let thesis_files = manifest_files (Filename.concat out "thesis/MANIFEST.json") in
  expect "unlinked work/ files removed from manifest" (thesis_files = []);
  expect
    "verify ok after work/ unlink"
    (let c, _, _ = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
     c = 0)
;;

(* 6. Verify wait behavior: waits for concurrent healthy manifest, fails fast on preserved corruption *)
let test_verify_wait_behavior () =
  let app, out = make_env "verify_wait" in
  let thesis = Filename.concat app "data/thesis" in
  write_file (Filename.concat thesis "other") "original";
  expect
    "wait test setup ok"
    (let c, _, _ = run_mirror [ "mirror"; app; out ] in
     c = 0);
  (* Simulate mid-mirror state: target replaced, manifest not yet published *)
  write_file (Filename.concat thesis "other") "replacement";
  write_file (Filename.concat out "thesis/other") "replacement";
  let child1 = spawn_mirror [ "verify"; "--wait"; "5"; app; out ] in
  Unix.sleepf 0.2;
  let c_pub, _, _ = run_mirror [ "mirror"; app; out ] in
  expect "background mirror publish ok" (c_pub = 0);
  let c_ver1, out_ver1, _ = wait_mirror child1 in
  expect
    "verify waiting for next manifest exits 0"
    (c_ver1 = 0 && String.trim out_ver1 = "verified");
  (* Now corrupt thesis/other, run verify --wait 20, publish unrelated file -> fails after 1st poll (< 10s, well before 20s) *)
  write_file (Filename.concat out "thesis/other") "corrupt_len1";
  let t0 = Unix.gettimeofday () in
  let child2 = spawn_mirror [ "verify"; "--wait"; "20"; app; out ] in
  Unix.sleepf 0.2;
  write_file (Filename.concat thesis "unrelated") "new file";
  let c_pub2, _, _ = run_mirror [ "mirror"; app; out ] in
  expect "unrelated mirror publish ok" (c_pub2 = 0);
  let c_ver2, _, err_ver2 = wait_mirror child2 in
  let elapsed = Unix.gettimeofday () -. t0 in
  expect
    "verify fails fast on corruption preserved across new manifest"
    (c_ver2 <> 0 && contains err_ver2 "thesis/other" && elapsed < 10.0)
;;

(* 7. Read-only mirror mount verify (including WAL-backed ledger) and missing source volume rules *)
let test_readonly_verify_and_missing_source_vol () =
  let app, out = make_env "ro_and_missing_src" in
  let agent = Filename.concat app "data/agent" in
  let agent_db = Filename.concat agent "agent.sqlite" in
  with_db agent_db (fun db ->
    exec_ok db "PRAGMA journal_mode=WAL";
    exec_ok db "CREATE TABLE runs (id INTEGER)";
    exec_ok db "INSERT INTO runs VALUES (7)");
  expect
    "setup ok"
    (let c, _, _ = run_mirror [ "mirror"; app; out ] in
     c = 0);
  let agent_out = Filename.concat out "agent" in
  let agent_out_db = Filename.concat agent_out "agent.sqlite" in
  Unix.chmod agent_out_db 0o444;
  Unix.chmod agent_out 0o555;
  let c_ro, _, _ = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
  Unix.chmod agent_out 0o755;
  Unix.chmod agent_out_db 0o644;
  expect "verify succeeds on read-only mirror mount with WAL-origin ledger" (c_ro = 0);
  (* Missing source dir with prior recording refused *)
  rm_rf agent;
  let c_gone, _, err_gone = run_mirror [ "mirror"; app; out ] in
  expect
    "missing source volume with prior recording refused"
    (c_gone <> 0 && contains err_gone "vanished");
  (* Missing source dir without prior recording skipped *)
  let hl_src = Filename.concat app "data/live" in
  rm_rf hl_src;
  rm_rf (Filename.concat out "hl");
  mkdir_p agent;
  with_db agent_db (fun db ->
    exec_ok db "CREATE TABLE runs (id INTEGER)";
    exec_ok db "INSERT INTO runs VALUES (7)");
  let c_skip, _, _ = run_mirror [ "mirror"; app; out ] in
  expect
    "missing source volume without prior recording skipped"
    (c_skip = 0 && not (Sys.file_exists (Filename.concat out "hl")))
;;

(* 8. Manifest mtimes are exact nanoseconds, as the retired ops/live.py wrote them (st_mtime_ns): a
   float-rounded mtime never matches an existing manifest and recopies every plain file. *)
let test_exact_mtime_ns () =
  let app, out = make_env "exact_mtime" in
  let plain = Filename.concat app "data/live/notes.txt"
  and day = Filename.concat app "data/live/2026-10-01.jsonl" in
  write_file plain "note\n";
  write_file day "{}\n";
  let touch path stamp =
    let pid =
      Unix.create_process
        "touch"
        [| "touch"; "-d"; stamp; path |]
        Unix.stdin
        Unix.stdout
        Unix.stderr
    in
    ignore (Unix.waitpid [] pid)
  in
  touch plain "@1797273612.622927195";
  touch day "@1797273612.000000001";
  let c, _, err = run_mirror [ "mirror"; app; out ] in
  expect ("exact mtime mirror ok " ^ err) (c = 0);
  let mtime rel =
    match
      List.assoc_opt rel (manifest_files (Filename.concat out "hl/MANIFEST.json"))
    with
    | Some (`Assoc fields) -> List.assoc_opt "mtime" fields
    | _ -> None
  in
  let is v = function
    | Some (`Int i) -> Int64.equal (Int64.of_int i) v
    | Some (`Intlit s) -> Int64.equal (Int64.of_string s) v
    | _ -> false
  in
  expect
    "plain file mtime is exact nanoseconds"
    (is 1797273612622927195L (mtime "notes.txt"));
  expect
    "day file mtime is exact nanoseconds"
    (is 1797273612000000001L (mtime "2026-10-01.jsonl"))
;;

(* 9. A mirror killed (SIGKILL) at any point leaves a mirror the next run accepts and completes, and verify then
   passes: copies publish by rename and the manifest last. Kill points are timing-based, so this samples the run
   rather than enumerating its steps; the invariant holds at every point. *)
let test_killed_mirror_recovers () =
  let app, out = make_env "killed" in
  let big = Filename.concat app "data/live/big.bin"
  and day = Filename.concat app "data/live/polls.jsonl"
  and db = Filename.concat app "data/thesis/ledger.sqlite" in
  with_db db (fun db -> exec_ok db "CREATE TABLE t (x INTEGER)");
  let change i =
    write_file big (String.make ((16 lsl 20) + i) (Char.chr (65 + (i mod 26))));
    write_file ~append:true day (Printf.sprintf "{\"i\":%d}\n" i);
    with_db db (fun db -> exec_ok db (Printf.sprintf "INSERT INTO t VALUES (%d)" i))
  in
  change 0;
  let c0, _, _ = run_mirror [ "mirror"; app; out ] in
  expect "killed: baseline mirror ok" (c0 = 0);
  let killed = ref 0 in
  List.iteri
    (fun i delay ->
       change (i + 1);
       let pid, _, _ = spawn_mirror [ "mirror"; app; out ] in
       Unix.sleepf delay;
       (try Unix.kill pid Sys.sigkill with
        | Unix.Unix_error (Unix.ESRCH, _, _) -> ());
       (match Unix.waitpid [] pid with
        | _, Unix.WSIGNALED _ -> incr killed
        | _ -> ());
       let c, _, err = run_mirror [ "mirror"; app; out ] in
       expect (Printf.sprintf "killed after %gs: next mirror ok %s" delay err) (c = 0);
       let c, _, err = run_mirror [ "verify"; "--wait"; "0"; app; out ] in
       expect (Printf.sprintf "killed after %gs: verify ok %s" delay err) (c = 0);
       expect
         (Printf.sprintf "killed after %gs: big.bin is the latest" delay)
         (manifest_entry_size (Filename.concat out "hl/MANIFEST.json") "big.bin"
          = Int64.of_int ((16 lsl 20) + i + 1)))
    [ 0.; 0.002; 0.01; 0.03; 0.06; 0.1; 0.2; 0.4 ];
  Printf.printf "killed: %d of 8 runs died by the signal\n%!" !killed;
  expect "killed: some runs died mid-run" (!killed > 0)
;;

(* 10. Source churn and faults mid-run, injected through mirror_faults (ported from the retired
   ops/test_live_churn.py and the mirror cases of ops/test_live.py / ingest/tests/test_recorder_spec.py). *)

let run_fault ~point ~path ~action ?(target = path) args =
  let pid, o, e =
    let out_file = Filename.temp_file ~temp_dir:scratch "stdout." ".log" in
    let err_file = Filename.temp_file ~temp_dir:scratch "stderr." ".log" in
    let openw f =
      Unix.openfile f [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_TRUNC; Unix.O_CLOEXEC ] 0o600
    in
    let out_fd = openw out_file
    and err_fd = openw err_file in
    let null = Unix.openfile "/dev/null" [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0 in
    let argv =
      Array.of_list (faults_bin :: point :: path :: action :: target :: "--" :: args)
    in
    let pid = Unix.create_process faults_bin argv null out_fd err_fd in
    Unix.close out_fd;
    Unix.close err_fd;
    Unix.close null;
    pid, out_file, err_file
  in
  let code, out, err = wait_mirror (pid, o, e) in
  code, out, err, contains err "fault: fired"
;;

let plain_rel = "swarm-null-3-N2-3/swarm/A4/home/.claude/.last-cleanup"

let put root rel content =
  let path = Filename.concat root rel in
  mkdir_p (Filename.dirname path);
  write_file path content;
  path
;;

(* a fresh environment whose agent volume holds a complete "survivor" *)
let churn_env name =
  let app, out = make_env name in
  let root = Filename.concat app "data/agent" in
  ignore (put root "survivor" "complete");
  app, out, root
;;

let agent_manifest out = Filename.concat out "agent/MANIFEST.json"
let mirror_ok app out = fst3 (run_mirror [ "mirror"; app; out ]) = 0
let verify_ok app out = fst3 (run_mirror [ "verify"; "--wait"; "0"; app; out ]) = 0

let test_plain_source_disappearing () =
  List.iter
    (fun (published, phase, rel) ->
       let what = Printf.sprintf "churn %s %s (published %b)" phase rel published in
       let app, out, root = churn_env "plain_vanish" in
       let source = put root rel "original" in
       if published then expect (what ^ ": setup") (mirror_ok app out);
       write_file source "a longer replacement";
       let point = if phase = "comparison" then "hash" else phase in
       let c, _, err, fired =
         run_fault ~point ~path:source ~action:"unlink" [ "mirror"; app; out ]
       in
       expect (what ^ ": mirror succeeds and the fault fired " ^ err) (c = 0 && fired);
       let files = manifest_files (agent_manifest out) in
       expect
         (what ^ ": omitted, survivor kept")
         ((not (List.mem_assoc rel files))
          && List.mem_assoc "survivor" files
          && read_file (Filename.concat out "agent/survivor") = "complete");
       let target = Filename.concat out ("agent/" ^ rel) in
       expect
         (what ^ ": published copy unchanged")
         (if published
          then read_file target = "original"
          else not (Sys.file_exists target));
       expect (what ^ ": verify") (verify_ok app out))
    (List.concat_map
       (fun published ->
          List.concat_map
            (fun phase ->
               List.map
                 (fun rel -> published, phase, rel)
                 [ plain_rel
                 ; "campaign/swarm/A4/work/nested/notes.jsonl"
                 ; "campaign/swarm/A4/work/nested/notes.sqlite"
                 ])
            [ "stat"; "copy"; "comparison" ])
       [ false; true ])
;;

let test_plain_directory_disappearing () =
  List.iter
    (fun phase ->
       let what = "directory vanishes at " ^ phase in
       let app, out, root = churn_env "dir_vanish" in
       let rel = "scratch/nested/note" in
       let source = put root rel "original" in
       expect (what ^ ": setup") (mirror_ok app out);
       write_file source "a longer replacement";
       let point, path = if phase = "listing" then "listed", root else "copy", source in
       let c, _, err, fired =
         run_fault
           ~point
           ~path
           ~action:"unlink-dirs"
           ~target:source
           [ "mirror"; app; out ]
       in
       expect (what ^ ": mirror succeeds and the fault fired " ^ err) (c = 0 && fired);
       expect
         (what ^ ": omitted, published copy unchanged")
         ((not (List.mem_assoc rel (manifest_files (agent_manifest out))))
          && read_file (Filename.concat out ("agent/" ^ rel)) = "original");
       expect (what ^ ": verify") (verify_ok app out))
    [ "listing"; "copy" ]
;;

let test_recording_disappearance_alarms () =
  List.iter
    (fun (name, phase) ->
       let what = Printf.sprintf "recording %s vanishes (%s)" name phase in
       let app, out, root = churn_env "rec_vanish" in
       expect (what ^ ": setup") (mirror_ok app out);
       let source = Filename.concat root name in
       if Filename.check_suffix name ".sqlite"
       then
         with_db source (fun db ->
           exec_ok db "CREATE TABLE recording (id INTEGER)";
           exec_ok db "INSERT INTO recording VALUES (1)")
       else write_file source "recorded bytes\n";
       if phase = "previously manifested"
       then expect (what ^ ": second setup") (mirror_ok app out);
       let before = read_file (agent_manifest out) in
       let c, fired =
         if phase = "observed"
         then (
           let c, _, _, fired =
             run_fault ~point:"stat" ~path:source ~action:"unlink" [ "mirror"; app; out ]
           in
           c, fired)
         else (
           Unix.unlink source;
           fst3 (run_mirror [ "mirror"; app; out ]), true)
       in
       expect (what ^ ": alarms") (c <> 0 && fired);
       expect (what ^ ": manifest kept") (read_file (agent_manifest out) = before))
    [ "day.jsonl", "observed"
    ; "day.jsonl", "previously manifested"
    ; "ledger.sqlite", "observed"
    ; "ledger.sqlite", "previously manifested"
    ]
;;

let test_day_vanishing_after_snapshot () =
  let app, out, root = churn_env "day_after_snapshot" in
  expect "day vanishes after the size snapshot: setup" (mirror_ok app out);
  let before = read_file (agent_manifest out) in
  let source = put root "day.jsonl" "recorded bytes\n" in
  let c, _, _, fired =
    run_fault
      ~point:"snapshot"
      ~path:root
      ~action:"unlink"
      ~target:source
      [ "mirror"; app; out ]
  in
  expect "day vanishes after the size snapshot: alarms" (c <> 0 && fired);
  expect
    "day vanishes after the size snapshot: manifest kept"
    (read_file (agent_manifest out) = before)
;;

let test_verify_source_churn_vs_missing_mirror () =
  List.iter
    (fun (rel, missing) ->
       let what = Printf.sprintf "verify, %s missing for %s" missing rel in
       let app, out, root = churn_env "verify_churn" in
       let source = put root rel "recorded bytes\n" in
       expect (what ^ ": setup") (mirror_ok app out);
       let before = read_file (agent_manifest out) in
       if missing = "source" || missing = "both" then Unix.unlink source;
       if missing = "mirror" || missing = "both"
       then Unix.unlink (Filename.concat out ("agent/" ^ rel));
       let c, fired =
         if missing = "source at hash"
         then (
           let c, _, _, fired =
             run_fault
               ~point:"hash"
               ~path:source
               ~action:"unlink"
               [ "verify"; "--wait"; "0"; app; out ]
           in
           c, fired)
         else fst3 (run_mirror [ "verify"; "--wait"; "0"; app; out ]), false
       in
       let plain = rel = plain_rel in
       let source_only = missing = "source" || missing = "source at hash" in
       expect
         (what ^ if plain && source_only then ": passes" else ": refuses")
         (if plain && source_only then c = 0 else c <> 0);
       if missing = "source at hash"
       then expect (what ^ ": only a day source is hashed") (fired = not plain);
       expect (what ^ ": manifest kept") (read_file (agent_manifest out) = before))
    (List.concat_map
       (fun rel ->
          List.map (fun m -> rel, m) [ "source"; "mirror"; "both"; "source at hash" ])
       [ plain_rel; "day.jsonl" ])
;;

let test_missing_destination_is_not_churn () =
  List.iter
    (fun (published, phase) ->
       let what =
         Printf.sprintf "destination vanishes at %s (published %b)" phase published
       in
       let app, out, root = churn_env "dst_missing" in
       let source = put root plain_rel "original" in
       if not published then Unix.unlink source;
       expect (what ^ ": setup") (mirror_ok app out);
       let before = read_file (agent_manifest out) in
       ignore (put root plain_rel "a longer replacement");
       let target = Filename.concat out ("agent/" ^ plain_rel) in
       let tmp = target ^ ".tmp" in
       let point, action =
         if phase = "copy" then "copy-dst", "enoent" else "hash", "unlink"
       in
       let c, _, err, fired = run_fault ~point ~path:tmp ~action [ "mirror"; app; out ] in
       expect
         (what ^ ": refuses, naming the destination")
         (c <> 0 && fired && contains err tmp && not (Sys.file_exists tmp));
       expect
         (what ^ ": source, manifest and published copy unchanged")
         (read_file source = "a longer replacement"
          && read_file (agent_manifest out) = before
          &&
          if published
          then read_file target = "original"
          else not (Sys.file_exists target)))
    [ false, "copy"; false, "comparison"; true, "copy"; true, "comparison" ]
;;

let test_io_errors_are_not_churn () =
  List.iter
    (fun (error, phase) ->
       let what = Printf.sprintf "%s at %s" error phase in
       let app, out, root = churn_env "io_errors" in
       let source = put root plain_rel "original" in
       expect (what ^ ": setup") (mirror_ok app out);
       let before = read_file (agent_manifest out) in
       write_file source "a longer replacement";
       let point, path, cmd =
         match phase with
         | "stat" -> "stat", source, [ "mirror"; app; out ]
         | "copy" -> "copy", source, [ "mirror"; app; out ]
         | "comparison" -> "hash", source, [ "mirror"; app; out ]
         | _ ->
           ( "hash"
           , Filename.concat out ("agent/" ^ plain_rel)
           , [ "verify"; "--wait"; "0"; app; out ] )
       in
       let c, _, _, fired = run_fault ~point ~path ~action:error cmd in
       expect (what ^ ": refuses") (c <> 0 && fired);
       expect (what ^ ": manifest kept") (read_file (agent_manifest out) = before))
    (List.concat_map
       (fun e -> List.map (fun p -> e, p) [ "stat"; "copy"; "comparison"; "verify" ])
       [ "eacces"; "eio" ])
;;

(* A row and its body arriving mid-run wait for the next run; the captured prefix stays exact. *)
let test_day_growth_mid_run () =
  List.iter
    (fun (point, initial) ->
       let what = Printf.sprintf "day grows at %s (initial %b)" point initial in
       let app, out = make_env "day_growth" in
       let root = Filename.concat app "data/datalayer" in
       let day = put root "datalayer-20261020.jsonl" "{\"n\":1}\n" in
       ignore (put root "raw/old.gz" "old");
       if not initial then expect (what ^ ": setup") (mirror_ok app out);
       let path = if point = "hash" then day else root in
       let c, _, err, fired =
         run_fault ~point ~path ~action:"grow-day:abc" ~target:day [ "mirror"; app; out ]
       in
       expect (what ^ ": mirror ok " ^ err) (c = 0 && fired);
       let copied = Filename.concat out "datalayer/datalayer-20261020.jsonl"
       and manifest = Filename.concat out "datalayer/MANIFEST.json" in
       expect
         (what ^ ": only the captured prefix, no new body")
         (read_file copied = "{\"n\":1}\n"
          && not (List.mem_assoc "raw/new.gz" (manifest_files manifest)));
       expect (what ^ ": verify") (verify_ok app out);
       expect (what ^ ": next mirror") (mirror_ok app out);
       expect
         (what ^ ": next run catches up")
         (read_file copied = "{\"n\":1}\n{\"n\":2}\n"
          && read_file (Filename.concat out "datalayer/raw/new.gz") = "abc"
          && List.mem_assoc "raw/new.gz" (manifest_files manifest));
       expect (what ^ ": verify again") (verify_ok app out))
    [ "listed", true; "listed", false; "hash", true ]
;;

let () =
  test_initial_and_append ();
  test_day_refusals ();
  test_ledger_refusals ();
  test_verify_refusals ();
  test_workspace_and_malformed_jsonl ();
  test_verify_wait_behavior ();
  test_readonly_verify_and_missing_source_vol ();
  test_exact_mtime_ns ();
  test_killed_mirror_recovers ();
  test_plain_source_disappearing ();
  test_plain_directory_disappearing ();
  test_recording_disappearance_alarms ();
  test_day_vanishing_after_snapshot ();
  test_verify_source_churn_vs_missing_mirror ();
  test_missing_destination_is_not_churn ();
  test_io_errors_are_not_churn ();
  test_day_growth_mid_run ();
  if !failures > 0
  then (
    Printf.eprintf "%d failure(s)\n%!" !failures;
    exit 1)
  else print_endline "mirror_test: ok"
;;

(* Live recording mirror and verifier; invariants and deployment: wiki/cluster.md §5. *)

external statvfs : string -> int64 * int64 * int64 * int64 = "mm_statvfs"

(* stat's exact st_mtim in nanoseconds (Python's st_mtime_ns); raises Unix_error. The float
   st_mtime cannot hold it, so manifests the retired ops/live.py wrote would never match. *)
external mtime_ns : string -> int64 = "mm_mtime_ns"

let default_app = "/app/repo"
let default_out = "/mirror"
let default_verify_wait = 2. *. 10. *. 60.

let volumes =
  [ "hl", "data/live"
  ; "sources", "data/sources_live"
  ; "datalayer", "data/datalayer"
  ; "thesis", "data/thesis"
  ; "agent", "data/agent"
  ]
;;

type kind =
  | Day
  | Ledger
  | Plain

type entry =
  { size : int64
  ; mtime : int64
  ; sha256 : string
  }

module StringSet = Set.Make (String)
module StringMap = Map.Make (String)

exception Mirror_error of string

(* Test-only fault injection (mirror_test.ml via mirror_faults.ml): called with a named point and the path it is
   about to touch. The deployed program (mirror_main.ml) never sets it. Points: "stat" (a source stat'd),
   "snapshot" (a volume's day sizes captured, before the general listing), "listed" (the listing done), "copy"
   (a source about to be opened for copying), "copy-dst" (a copy's destination about to be opened), "hash" (a
   file about to be hashed). Each call sits where the real system call would fail, so an injected error meets the
   same handlers. *)
let fault : (string -> string -> unit) ref = ref (fun _ _ -> ())
let fail fmt = Printf.ksprintf (fun msg -> raise (Mirror_error msg)) fmt

let string_of_kind = function
  | Day -> "day"
  | Ledger -> "ledger"
  | Plain -> "plain"
;;

let contains_substring s sub =
  let n = String.length s
  and m = String.length sub in
  let rec go i = i + m <= n && (String.sub s i m = sub || go (i + 1)) in
  go 0
;;

(* Match Python Path.suffix: ignore leading dots, return empty when none or trailing dot. *)
let suffix_of_name name =
  let len = String.length name in
  if len = 0 || name = "." || name = ".."
  then ""
  else (
    let first_non_dot =
      let i = ref 0 in
      while !i < len && name.[!i] = '.' do
        incr i
      done;
      !i
    in
    if first_non_dot >= len
    then ""
    else (
      match String.rindex_opt name '.' with
      | Some idx when idx > first_non_dot && idx < len - 1 ->
        String.sub name idx (len - idx)
      | _ -> ""))
;;

(* Writer contract for a volume-relative path; anything under a `work/` workspace is plain. *)
let kind_of_rel rel =
  let parts = String.split_on_char '/' rel in
  let rec has_work_parent = function
    | [] | [ _ ] -> false
    | "work" :: _ -> true
    | _ :: rest -> has_work_parent rest
  in
  if has_work_parent parts
  then Plain
  else (
    match suffix_of_name (Filename.basename rel) with
    | ".jsonl" -> Day
    | ".sqlite" -> Ledger
    | _ -> Plain)
;;

let valid_rel rel =
  rel <> ""
  && rel.[0] <> '/'
  && (not (String.contains rel '\000'))
  && List.for_all
       (fun seg -> seg <> "" && seg <> "." && seg <> "..")
       (String.split_on_char '/' rel)
;;

let lstat_opt path =
  match Unix.LargeFile.lstat path with
  | st -> Some st
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> None
;;

let stat_opt path =
  match Unix.LargeFile.stat path with
  | st -> Some st
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> None
;;

let stat_source ~kind path =
  match
    let st = Unix.LargeFile.stat path in
    let ns = mtime_ns path in
    !fault "stat" path;
    st, ns
  with
  | sample -> Some sample
  | exception Unix.Unix_error (Unix.ENOENT, _, _) ->
    (match kind with
     | Plain -> None
     | Day | Ledger -> fail "source %s: %s file vanished" path (string_of_kind kind))
;;

let unlink_if_exists path =
  try Unix.unlink path with
  | Unix.Unix_error (Unix.ENOENT, _, _) -> ()
;;

let rec mkdir_p dir =
  match Unix.LargeFile.stat dir with
  | { st_kind = Unix.S_DIR; _ } -> ()
  | _ -> fail "%s exists and is not a directory" dir
  | exception Unix.Unix_error (Unix.ENOENT, _, _) ->
    let parent = Filename.dirname dir in
    if parent <> dir then mkdir_p parent;
    (try Unix.mkdir dir 0o755 with
     | Unix.Unix_error (Unix.EEXIST, _, _) ->
       (match Unix.LargeFile.stat dir with
        | { st_kind = Unix.S_DIR; _ } -> ()
        | _ -> fail "%s exists and is not a directory" dir))
;;

let write_all fd buf len =
  let rec loop off left =
    if left > 0
    then (
      match Unix.write fd buf off left with
      | n -> loop (off + n) (left - n)
      | exception Unix.Unix_error (Unix.EINTR, _, _) -> loop off left)
  in
  loop 0 len
;;

let fsync_best_effort fd =
  try Unix.fsync fd with
  | Unix.Unix_error (Unix.EINVAL, _, _) -> ()
;;

let buf_size = 1 lsl 20

let sha256_fd ?limit fd =
  let buf = Bytes.create buf_size in
  let ctx = ref (Digestif.SHA256.init ()) in
  let total = ref 0L in
  let rec loop () =
    let want =
      match limit with
      | None -> buf_size
      | Some lim ->
        let rem = Int64.sub lim !total in
        if rem <= 0L then 0 else Int64.to_int (Int64.min rem (Int64.of_int buf_size))
    in
    if want > 0
    then (
      match Unix.read fd buf 0 want with
      | 0 -> ()
      | n ->
        ctx := Digestif.SHA256.feed_bytes !ctx ~off:0 ~len:n buf;
        total := Int64.add !total (Int64.of_int n);
        loop ()
      | exception Unix.Unix_error (Unix.EINTR, _, _) -> loop ())
  in
  loop ();
  Digestif.SHA256.(to_hex (get !ctx)), !total
;;

let sha256_source ~kind ?limit path =
  match
    !fault "hash" path;
    Unix.openfile path [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0
  with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) ->
    (match kind with
     | Plain -> None
     | Day | Ledger -> fail "source %s: %s file vanished" path (string_of_kind kind))
  | fd ->
    Fun.protect ~finally:(fun () -> Unix.close fd) (fun () -> Some (sha256_fd ?limit fd))
;;

let sha256_target ?limit path =
  !fault "hash" path;
  let fd = Unix.openfile path [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0 in
  Fun.protect ~finally:(fun () -> Unix.close fd) (fun () -> sha256_fd ?limit fd)
;;

let copy_fd ?exact_len src_fd dst_fd =
  let buf = Bytes.create buf_size in
  let copied = ref 0L in
  let rec loop () =
    let want =
      match exact_len with
      | None -> buf_size
      | Some expected ->
        let rem = Int64.sub expected !copied in
        if rem <= 0L then 0 else Int64.to_int (Int64.min rem (Int64.of_int buf_size))
    in
    if want = 0
    then Ok ()
    else (
      match Unix.read src_fd buf 0 want with
      | 0 ->
        (match exact_len with
         | None -> Ok ()
         | Some expected when Int64.compare !copied expected < 0 -> Error `Shrank
         | Some _ -> Ok ())
      | n ->
        write_all dst_fd buf n;
        copied := Int64.add !copied (Int64.of_int n);
        loop ()
      | exception Unix.Unix_error (Unix.EINTR, _, _) -> loop ())
  in
  loop ()
;;

let copy_whole ~kind ~vol ~rel ~src ~dst_tmp ~exact_len ~perm =
  match
    !fault "copy" src;
    Unix.openfile src [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0
  with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) ->
    (match kind with
     | Plain -> false
     | Day | Ledger -> fail "source %s: %s file vanished" src (string_of_kind kind))
  | src_fd ->
    let ok = ref false in
    Fun.protect
      ~finally:(fun () ->
        Unix.close src_fd;
        if not !ok then unlink_if_exists dst_tmp)
      (fun () ->
         !fault "copy-dst" dst_tmp;
         let dst_fd =
           Unix.openfile
             dst_tmp
             [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_TRUNC; Unix.O_CLOEXEC ]
             perm
         in
         Fun.protect
           ~finally:(fun () -> Unix.close dst_fd)
           (fun () ->
              match copy_fd ?exact_len src_fd dst_fd with
              | Error `Shrank -> fail "%s/%s: source shrank during the copy" vol rel
              | Ok () ->
                fsync_best_effort dst_fd;
                ok := true;
                true))
;;

let append_day ~vol ~rel ~src ~target ~start ~expected_end =
  let src_fd =
    try
      !fault "copy" src;
      Unix.openfile src [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0
    with
    | Unix.Unix_error (Unix.ENOENT, _, _) -> fail "source %s: day file vanished" src
  in
  Fun.protect
    ~finally:(fun () -> Unix.close src_fd)
    (fun () ->
       ignore (Unix.LargeFile.lseek src_fd start Unix.SEEK_SET);
       let dst_fd = Unix.openfile target [ Unix.O_RDWR; Unix.O_CLOEXEC ] 0o644 in
       Fun.protect
         ~finally:(fun () -> Unix.close dst_fd)
         (fun () ->
            ignore (Unix.LargeFile.lseek dst_fd start Unix.SEEK_SET);
            Unix.LargeFile.ftruncate dst_fd start;
            let need = Int64.sub expected_end start in
            match copy_fd ~exact_len:need src_fd dst_fd with
            | Error `Shrank -> fail "%s/%s: source shrank during the copy" vol rel
            | Ok () -> fsync_best_effort dst_fd))
;;

let check_integrity_ok db =
  let stmt = Sqlite3.prepare db "PRAGMA integrity_check" in
  Fun.protect
    ~finally:(fun () -> ignore (Sqlite3.finalize stmt))
    (fun () ->
       match Sqlite3.step stmt with
       | Sqlite3.Rc.ROW ->
         (match Sqlite3.column stmt 0 with
          | Sqlite3.Data.TEXT "ok" -> Sqlite3.step stmt = Sqlite3.Rc.DONE
          | _ -> false)
       | _ -> false)
;;

let sqlite_uri_escape path =
  let b = Buffer.create (String.length path) in
  String.iter
    (function
      | '%' -> Buffer.add_string b "%25"
      | '?' -> Buffer.add_string b "%3F"
      | '#' -> Buffer.add_string b "%23"
      | c -> Buffer.add_char b c)
    path;
  "file:" ^ Buffer.contents b ^ "?mode=ro&immutable=1"
;;

let verify_sqlite_ro path =
  try
    let db = Sqlite3.db_open ~mode:`READONLY ~uri:true (sqlite_uri_escape path) in
    Fun.protect
      ~finally:(fun () -> ignore (Sqlite3.db_close db))
      (fun () -> check_integrity_ok db)
  with
  | Sqlite3.SqliteError _ | Sqlite3.Error _ -> false
;;

let snapshot_sqlite ~vol ~rel ~src ~dst_tmp =
  let cleanup_tmp () =
    unlink_if_exists dst_tmp;
    unlink_if_exists (dst_tmp ^ "-wal");
    unlink_if_exists (dst_tmp ^ "-shm");
    unlink_if_exists (dst_tmp ^ "-journal")
  in
  cleanup_tmp ();
  if not (Sys.file_exists src) then fail "source %s: ledger file vanished" src;
  let published = ref false in
  Fun.protect
    ~finally:(fun () -> if not !published then cleanup_tmp ())
    (fun () ->
       let src_db =
         try Sqlite3.db_open ~mode:`READONLY src with
         | Sqlite3.SqliteError m | Sqlite3.Error m ->
           if not (Sys.file_exists src)
           then fail "source %s: ledger file vanished" src
           else fail "%s/%s: cannot open source ledger: %s" vol rel m
       in
       Fun.protect
         ~finally:(fun () -> ignore (Sqlite3.db_close src_db))
         (fun () ->
            Sqlite3.busy_timeout src_db 5000;
            let dst_db = Sqlite3.db_open dst_tmp in
            Fun.protect
              ~finally:(fun () -> ignore (Sqlite3.db_close dst_db))
              (fun () ->
                 Sqlite3.busy_timeout dst_db 5000;
                 let backup =
                   Sqlite3.Backup.init
                     ~dst:dst_db
                     ~dst_name:"main"
                     ~src:src_db
                     ~src_name:"main"
                 in
                 let rec step_loop tries =
                   match Sqlite3.Backup.step backup 100 with
                   | Sqlite3.Rc.DONE -> ()
                   | Sqlite3.Rc.OK -> step_loop 0
                   | (Sqlite3.Rc.BUSY | Sqlite3.Rc.LOCKED) when tries < 100 ->
                     ignore (Sqlite3.sleep 50);
                     step_loop (tries + 1)
                   | rc ->
                     fail
                       "%s/%s: sqlite backup failed (%s: %s)"
                       vol
                       rel
                       (Sqlite3.Rc.to_string rc)
                       (Sqlite3.errmsg dst_db)
                 in
                 Fun.protect
                   ~finally:(fun () -> ignore (Sqlite3.Backup.finish backup))
                   (fun () -> step_loop 0);
                 (* Convert WAL-mode snapshots to rollback-journal mode so read-only readers
                    (such as mirror-verify) never require sidecar creation on a RO mount. *)
                 (match Sqlite3.exec dst_db "PRAGMA journal_mode=DELETE" with
                  | Sqlite3.Rc.OK -> ()
                  | rc ->
                    fail
                      "%s/%s: failed to normalize snapshot journal mode (%s)"
                      vol
                      rel
                      (Sqlite3.Rc.to_string rc));
                 let ok =
                   try check_integrity_ok dst_db with
                   | Sqlite3.SqliteError _ | Sqlite3.Error _ -> false
                 in
                 if not ok
                 then fail "%s/%s: the snapshot fails SQLite's integrity check" vol rel);
            (* Sync before atomic rename; WAL/SHM sidecars were cleaned when dst_db closed. *)
            let fd = Unix.openfile dst_tmp [ Unix.O_RDONLY; Unix.O_CLOEXEC ] 0 in
            Fun.protect
              ~finally:(fun () -> Unix.close fd)
              (fun () -> fsync_best_effort fd);
            published := true))
;;

let walk_tree ~src ~on_file =
  let rec walk dir rel_prefix =
    let entries =
      match Unix.opendir dir with
      | exception Unix.Unix_error (Unix.ENOENT, _, _) when rel_prefix <> "" -> [||]
      | dh ->
        Fun.protect
          ~finally:(fun () -> Unix.closedir dh)
          (fun () ->
             let acc = ref [] in
             let rec read_all () =
               match Unix.readdir dh with
               | "." | ".." -> read_all ()
               | name ->
                 acc := name :: !acc;
                 read_all ()
               | exception End_of_file -> ()
             in
             read_all ();
             Array.of_list !acc)
    in
    Array.iter
      (fun name ->
         let full = Filename.concat dir name in
         let rel = if rel_prefix = "" then name else rel_prefix ^ "/" ^ name in
         match lstat_opt full with
         | None -> ()
         | Some { st_kind = Unix.S_DIR; _ } -> walk full rel
         | Some ({ st_kind = Unix.S_REG; _ } as st) -> on_file ~rel ~full ~name ~st
         | Some { st_kind = Unix.S_LNK; _ } ->
           (match stat_opt full with
            | Some ({ st_kind = Unix.S_REG; _ } as st) -> on_file ~rel ~full ~name ~st
            | _ -> ())
         | Some _ -> ())
      entries
  in
  walk src ""
;;

let json_int64 n =
  if n >= Int64.of_int min_int && n <= Int64.of_int max_int
  then `Int (Int64.to_int n)
  else `Intlit (Int64.to_string n)
;;

let parse_json_file path =
  let text = In_channel.with_open_bin path In_channel.input_all in
  try Yojson.Safe.from_string text with
  | Yojson.Json_error msg | Failure msg -> fail "%s: invalid JSON (%s)" path msg
;;

let rec json_equal a b =
  match a, b with
  | `Null, `Null -> true
  | `Bool x, `Bool y -> x = y
  | `Int x, `Int y -> x = y
  | `Intlit x, `Intlit y -> x = y
  | `Int x, `Intlit y | `Intlit y, `Int x -> Int64.to_string (Int64.of_int x) = y
  | `Float x, `Float y -> Float.equal x y
  | `String x, `String y -> String.equal x y
  | `List xs, `List ys ->
    List.length xs = List.length ys && List.for_all2 json_equal xs ys
  | `Assoc xs, `Assoc ys ->
    let sort = List.sort (fun (k1, _) (k2, _) -> String.compare k1 k2) in
    let xs = sort xs
    and ys = sort ys in
    List.length xs = List.length ys
    && List.for_all2
         (fun (k1, v1) (k2, v2) -> String.equal k1 k2 && json_equal v1 v2)
         xs
         ys
  | _ -> false
;;

let require_nonneg_int64 ~ctx field obj =
  match Capacity.field field obj with
  | Error e -> fail "%s: %s" ctx e
  | Ok v ->
    (match Capacity.integer v with
     | Some n when Int64.compare n 0L >= 0 -> n
     | _ -> fail "%s: %s must be a non-negative integer" ctx field)
;;

let require_int64 ~ctx field obj =
  match Capacity.field field obj with
  | Error e -> fail "%s: %s" ctx e
  | Ok v ->
    (match Capacity.integer v with
     | Some n -> n
     | None -> fail "%s: %s must be an integer" ctx field)
;;

let require_string ~ctx field obj =
  match Capacity.field field obj with
  | Error e -> fail "%s: %s" ctx e
  | Ok (`String s) -> s
  | Ok _ -> fail "%s: %s must be a string" ctx field
;;

let parse_manifest_files ~vol ~require_mtime path =
  let json = parse_json_file path in
  let files_obj =
    match Capacity.field "files" json with
    | Error e -> fail "mirror %s: invalid manifest (%s)" vol e
    | Ok (`Assoc kv) -> kv
    | Ok _ -> fail "mirror %s: manifest files must be an object" vol
  in
  let tbl = Hashtbl.create (List.length files_obj) in
  let map =
    List.fold_left
      (fun acc (rel, meta) ->
         if not (valid_rel rel) then fail "mirror %s: invalid manifest path %S" vol rel;
         if Hashtbl.mem tbl rel then fail "mirror %s: duplicate manifest path %S" vol rel;
         Hashtbl.add tbl rel ();
         let ctx = Printf.sprintf "mirror %s/%s" vol rel in
         let size = require_nonneg_int64 ~ctx "size" meta in
         let sha256 = require_string ~ctx "sha256" meta in
         let mtime = if require_mtime then require_int64 ~ctx "mtime" meta else 0L in
         StringMap.add rel { size; mtime; sha256 } acc)
      StringMap.empty
      files_obj
  in
  json, map
;;

let capacity_json src =
  let raw =
    try statvfs src with
    | Sys_error e -> fail "cannot measure capacity for %s: %s" src e
    | Unix.Unix_error (e, _, _) ->
      fail "cannot measure capacity for %s: %s" src (Unix.error_message e)
  in
  match Capacity.of_statvfs raw with
  | Error e -> fail "invalid capacity for %s: %s" src e
  | Ok s ->
    `Assoc
      [ ( "bytes"
        , `Assoc [ "free", json_int64 s.bytes.free; "total", json_int64 s.bytes.total ] )
      ; ( "inodes"
        , `Assoc [ "free", json_int64 s.inodes.free; "total", json_int64 s.inodes.total ]
        )
      ]
;;

let write_atomic_text ~tmp ~dst text =
  let fd =
    Unix.openfile tmp [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_TRUNC; Unix.O_CLOEXEC ] 0o644
  in
  let ok = ref false in
  Fun.protect
    ~finally:(fun () ->
      Unix.close fd;
      if not !ok then unlink_if_exists tmp)
    (fun () ->
       write_all fd (Bytes.unsafe_of_string text) (String.length text);
       fsync_best_effort fd;
       ok := true);
  Unix.rename tmp dst
;;

let mirror_volume ~app ~out (vol, path) =
  let src = Filename.concat app path
  and dst = Filename.concat out vol in
  let manifest_path = Filename.concat dst "MANIFEST.json" in
  let old =
    match lstat_opt manifest_path with
    | None -> StringMap.empty
    | Some _ -> snd (parse_manifest_files ~vol ~require_mtime:true manifest_path)
  in
  let has_recording = StringMap.exists (fun rel _ -> kind_of_rel rel <> Plain) old in
  match lstat_opt src with
  | None when not has_recording -> ()
  | Some { st_kind = Unix.S_DIR; _ } | None ->
    mkdir_p dst;
    let days = Hashtbl.create 32 in
    let others = Hashtbl.create 128 in
    (match lstat_opt src with
     | None -> ()
     | Some _ ->
       (* Pass 1: capture day-file sizes before enumerating raw bodies or other files. *)
       walk_tree ~src ~on_file:(fun ~rel ~full ~name ~st:_ ->
         if suffix_of_name name = ".jsonl" && kind_of_rel rel = Day
         then (
           match stat_source ~kind:Day full with
           | Some sample -> Hashtbl.replace days rel (full, sample)
           | None -> ()));
       !fault "snapshot" src;
       (* Pass 2: list remaining files excluding transient writer artifacts. *)
       walk_tree ~src ~on_file:(fun ~rel ~full ~name ~st:_ ->
         if
           kind_of_rel rel <> Day
           && suffix_of_name name <> ".tmp"
           && name <> ".writer.lock"
           && (not (contains_substring name "-wal"))
           && not (String.ends_with ~suffix:"-shm" name)
         then Hashtbl.replace others rel full);
       !fault "listed" src);
    let rels =
      let keys =
        Hashtbl.fold (fun rel _ acc -> rel :: acc) days []
        @ Hashtbl.fold (fun rel _ acc -> rel :: acc) others []
      in
      List.sort_uniq String.compare keys
    in
    let updated =
      List.fold_left
        (fun acc rel ->
           let kind = kind_of_rel rel in
           let full, st_opt =
             match Hashtbl.find_opt days rel with
             | Some (f, sample) -> f, Some sample
             | None ->
               let f = Hashtbl.find others rel in
               f, stat_source ~kind f
           in
           match st_opt with
           | None -> acc
           | Some (st, src_mtime) ->
             let prev = StringMap.find_opt rel old in
             let target = Filename.concat dst rel in
             (match prev with
              | Some p ->
                (match lstat_opt target with
                 | Some { st_kind = Unix.S_REG; st_size; _ }
                   when Int64.compare st_size p.size >= 0 -> ()
                 | _ -> fail "%s/%s: the mirror lost bytes its manifest lists" vol rel)
              | None -> ());
             mkdir_p (Filename.dirname target);
             let tmp = target ^ ".tmp" in
             (match kind with
              | Ledger ->
                snapshot_sqlite ~vol ~rel ~src:full ~dst_tmp:tmp;
                Unix.rename tmp target;
                let target_st = Unix.LargeFile.stat target in
                let digest, _ = sha256_target target in
                StringMap.add
                  rel
                  { size = target_st.st_size; mtime = src_mtime; sha256 = digest }
                  acc
              | Day | Plain ->
                (match prev, kind with
                 | Some p, Day ->
                   if Int64.compare st.st_size p.size < 0
                   then fail "%s/%s changed below its mirrored length %Ld" vol rel p.size;
                   let prefix_ok =
                     match sha256_source ~kind:Day ~limit:p.size full with
                     | None -> false
                     | Some (d, n) -> Int64.equal n p.size && String.equal d p.sha256
                   in
                   if not prefix_ok
                   then fail "%s/%s changed below its mirrored length %Ld" vol rel p.size
                 | _ -> ());
                (match prev with
                 | Some p
                   when Int64.equal st.st_size p.size && Int64.equal src_mtime p.mtime ->
                   StringMap.add rel p acc
                 | _ ->
                   let copy_ok =
                     match kind, prev with
                     | Day, Some p ->
                       append_day
                         ~vol
                         ~rel
                         ~src:full
                         ~target
                         ~start:p.size
                         ~expected_end:st.st_size;
                       true
                     | Day, None ->
                       copy_whole
                         ~kind:Day
                         ~vol
                         ~rel
                         ~src:full
                         ~dst_tmp:tmp
                         ~exact_len:(Some st.st_size)
                         ~perm:0o644
                     | Plain, _ ->
                       let perm = st.st_perm land 0o777 lor 0o600 in
                       copy_whole
                         ~kind:Plain
                         ~vol
                         ~rel
                         ~src:full
                         ~dst_tmp:tmp
                         ~exact_len:None
                         ~perm
                     | Ledger, _ -> assert false
                   in
                   if not copy_ok
                   then acc
                   else (
                     let copied =
                       match kind, prev with
                       | Day, Some _ -> target
                       | _ -> tmp
                     in
                     let copied_size = (Unix.LargeFile.stat copied).st_size in
                     match sha256_source ~kind ~limit:copied_size full with
                     | None ->
                       if copied <> target then unlink_if_exists tmp;
                       acc
                     | Some (src_digest, src_bytes) ->
                       let dst_digest, dst_bytes = sha256_target copied in
                       if
                         (not (Int64.equal src_bytes copied_size))
                         || (not (Int64.equal dst_bytes copied_size))
                         || not (String.equal src_digest dst_digest)
                       then (
                         if copied <> target then unlink_if_exists tmp;
                         fail "%s/%s: the copy differs from its source" vol rel);
                       if copied <> target then Unix.rename tmp target;
                       StringMap.add
                         rel
                         { size = copied_size; mtime = src_mtime; sha256 = dst_digest }
                         acc))))
        StringMap.empty
        rels
    in
    let gone =
      StringMap.fold
        (fun rel _ acc ->
           if kind_of_rel rel <> Plain && not (StringMap.mem rel updated)
           then rel :: acc
           else acc)
        old
        []
      |> List.rev
    in
    if gone <> []
    then
      fail
        "%s: recording files vanished from the source: %s"
        vol
        (String.concat ", " gone);
    let usage = capacity_json src in
    let files_json =
      `Assoc
        (StringMap.bindings updated
         |> List.map (fun (rel, e) ->
           ( rel
           , `Assoc
               [ "size", json_int64 e.size
               ; "mtime", json_int64 e.mtime
               ; "sha256", `String e.sha256
               ] )))
    in
    let taken_ms = Int64.of_float (Unix.gettimeofday () *. 1000.) in
    let manifest_json =
      `Assoc [ "taken", json_int64 taken_ms; "files", files_json; "capacity", usage ]
    in
    let tmp_manifest = Filename.concat dst "MANIFEST.json.tmp" in
    write_atomic_text
      ~tmp:tmp_manifest
      ~dst:manifest_path
      (Yojson.Safe.to_string manifest_json)
  | Some _ -> fail "source %s is not a directory" src
;;

let mirror ~app ~out = List.iter (mirror_volume ~app ~out) volumes

let verify_target_entry ~dst rel exp =
  let target = Filename.concat dst rel in
  match lstat_opt target with
  | None -> Some "differs from its manifest"
  | Some { st_kind; st_size; _ } ->
    if st_kind <> Unix.S_REG
    then Some "differs from its manifest"
    else (
      let kind = kind_of_rel rel in
      let size_ok =
        match kind with
        | Day -> Int64.compare st_size exp.size >= 0
        | Plain | Ledger -> Int64.equal st_size exp.size
      in
      if not size_ok
      then Some "differs from its manifest"
      else (
        let hash_ok =
          match sha256_target ~limit:exp.size target with
          | digest, bytes_read ->
            Int64.equal bytes_read exp.size && String.equal digest exp.sha256
          | exception Unix.Unix_error (Unix.ENOENT, _, _) -> false
        in
        if not hash_ok
        then Some "differs from its manifest"
        else if kind = Ledger && not (verify_sqlite_ro target)
        then Some "fails SQLite's integrity check"
        else None))
;;

let verify_volume ~app ~out ~wait_s (vol, path) =
  let dst = Filename.concat out vol in
  let manifest_path = Filename.concat dst "MANIFEST.json" in
  if lstat_opt manifest_path = None then fail "mirror %s: missing manifest" vol;
  let record_json, files = parse_manifest_files ~vol ~require_mtime:false manifest_path in
  let record_ref = ref record_json
  and files_ref = ref files
  and pending = ref StringSet.empty
  and deadline = Unix.gettimeofday () +. wait_s in
  let rec loop () =
    let mismatches =
      StringMap.fold
        (fun rel exp acc ->
           if kind_of_rel rel = Day
           then (
             let source = Filename.concat (Filename.concat app path) rel in
             match sha256_source ~kind:Day ~limit:exp.size source with
             | Some (digest, bytes_read)
               when Int64.equal bytes_read exp.size && String.equal digest exp.sha256 ->
               ()
             | _ -> fail "source %s/%s differs from its manifest" vol rel);
           match verify_target_entry ~dst rel exp with
           | None -> acc
           | Some reason -> (rel, reason) :: acc)
        !files_ref
        []
      |> List.rev
    in
    match mismatches with
    | [] -> ()
    | (first_rel, first_reason) :: _ ->
      if lstat_opt manifest_path = None then fail "mirror %s: missing manifest" vol;
      let latest_json, latest_files =
        parse_manifest_files ~vol ~require_mtime:false manifest_path
      in
      if not (json_equal latest_json !record_ref)
      then (
        List.iter (fun (rel, _) -> pending := StringSet.add rel !pending) mismatches;
        record_ref := latest_json;
        files_ref := latest_files;
        loop ())
      else (
        let repeated =
          List.find_opt (fun (rel, _) -> StringSet.mem rel !pending) mismatches
        in
        match repeated with
        | Some (rel, reason) -> fail "mirror %s/%s %s" vol rel reason
        | None ->
          let remaining = deadline -. Unix.gettimeofday () in
          if remaining <= 0.
          then fail "mirror %s/%s %s" vol first_rel first_reason
          else (
            Unix.sleepf (Float.min 5.0 remaining);
            loop ()))
  in
  loop ()
;;

let verify ~app ~out ~wait_s =
  List.iter (verify_volume ~app ~out ~wait_s) volumes;
  print_endline "verified"
;;

let usage () = "usage: mirror mirror [APP [OUT]] | verify [--wait SECONDS] [APP [OUT]]"

let parse_positional ~cmd = function
  | [] -> default_app, default_out
  | [ app ] -> app, default_out
  | [ app; out ] -> app, out
  | _ ->
    prerr_endline (Printf.sprintf "%s: too many positional arguments\n%s" cmd (usage ()));
    exit 2
;;

let parse_verify_args args =
  let wait_s = ref default_verify_wait in
  let pos = ref [] in
  let rec go = function
    | [] -> ()
    | "--wait" :: s :: rest ->
      (match float_of_string_opt s with
       | Some w when Float.is_finite w && w >= 0. ->
         wait_s := w;
         go rest
       | _ ->
         prerr_endline (Printf.sprintf "invalid --wait value: %S" s);
         exit 2)
    | "--wait" :: [] ->
      prerr_endline "--wait requires a numeric argument";
      exit 2
    | arg :: _ when String.starts_with ~prefix:"-" arg ->
      prerr_endline (Printf.sprintf "unknown option %S\n%s" arg (usage ()));
      exit 2
    | arg :: rest ->
      pos := arg :: !pos;
      go rest
  in
  go args;
  let app, out = parse_positional ~cmd:"verify" (List.rev !pos) in
  app, out, !wait_s
;;

(* [args]: the command line without the program name. *)
let main args =
  try
    match args with
    | [ "--help" ] | [ "-h" ] ->
      print_endline (usage ());
      exit 0
    | "mirror" :: rest ->
      let rest =
        match List.find_opt (String.starts_with ~prefix:"-") rest with
        | Some flag ->
          prerr_endline (Printf.sprintf "unknown option %S\n%s" flag (usage ()));
          exit 2
        | None -> rest
      in
      let app, out = parse_positional ~cmd:"mirror" rest in
      mirror ~app ~out
    | "verify" :: rest ->
      let app, out, wait_s = parse_verify_args rest in
      verify ~app ~out ~wait_s
    | _ ->
      prerr_endline (usage ());
      exit 2
  with
  | Mirror_error msg ->
    prerr_endline msg;
    exit 1
  | Unix.Unix_error (e, fn, arg) ->
    Printf.eprintf "%s(%s): %s\n%!" fn arg (Unix.error_message e);
    exit 1
  | Sys_error msg ->
    prerr_endline msg;
    exit 1
  | Sqlite3.SqliteError msg | Sqlite3.Error msg ->
    Printf.eprintf "sqlite error: %s\n%!" msg;
    exit 1
;;

(* Live recordings (ingest/live.py): the clock the recorders stamp with, the writer and reader of their day
   JSONL files, and each recorder's writer lock and stop signal. *)

let now_ms () = int_of_float (Unix.gettimeofday () *. 1000.)

let day t =
  let tm = Unix.gmtime (Float.floor (float_of_int t /. 1000.)) in
  Printf.sprintf "%04d%02d%02d" (tm.tm_year + 1900) (tm.tm_mon + 1) tm.tm_mday
;;

let day_file dir prefix t =
  Filename.concat dir (Printf.sprintf "%s-%s.jsonl" prefix (day t))
;;

let rec write_all fd s off len =
  if len > 0
  then (
    let n = Unix.write_substring fd s off len in
    write_all fd s (off + n) (len - n))
;;

(* Append [rec] to [<dir>/<prefix>-<UTC day of t ms>.jsonl], on a line of its own after a torn record. *)
let append dir prefix t (record : Yojson.Safe.t) =
  let fd =
    Unix.openfile
      (day_file dir prefix t)
      [ Unix.O_RDWR; Unix.O_APPEND; Unix.O_CREAT; Unix.O_CLOEXEC ]
      0o644
  in
  Fun.protect
    ~finally:(fun () -> Unix.close fd)
    (fun () ->
       let size = (Unix.fstat fd).st_size in
       let separate =
         size > 0
         &&
         let b = Bytes.create 1 in
         ignore (Unix.lseek fd (size - 1) Unix.SEEK_SET : int);
         Unix.read fd b 0 1 = 1 && Bytes.get b 0 <> '\n'
       in
       let line = (if separate then "\n" else "") ^ Pyjson.to_string record ^ "\n" in
       write_all fd line 0 (String.length line))
;;

let files dir prefix =
  match Sys.readdir dir with
  | exception Sys_error _ -> []
  | names ->
    let p = prefix ^ "-" in
    Array.to_list names
    |> List.filter (fun n ->
      String.starts_with ~prefix:p n && Filename.check_suffix n ".jsonl")
    |> List.sort String.compare
    |> List.map (Filename.concat dir)
;;

(* [f] over every record of [<dir>/<prefix>-*.jsonl], in file order, one line in memory at a time; a line
   that does not parse (a write cut short) is named on stderr and skipped. Unlike live.py, a torn UTF-8
   sequence is skipped too, not raised. *)
let fold dir prefix ~init ~f =
  List.fold_left
    (fun acc path ->
       In_channel.with_open_bin path (fun ic ->
         let rec go acc n =
           match In_channel.input_line ic with
           | None -> acc
           | Some line ->
             (match Yojson.Safe.from_string line with
              | v -> go (f acc v) (n + 1)
              | exception Yojson.Json_error _ ->
                Printf.eprintf "torn record skipped: %s:%d\n%!" path n;
                go acc (n + 1))
         in
         go acc 1))
    init
    (files dir prefix)
;;

let read dir prefix = List.rev (fold dir prefix ~init:[] ~f:(fun acc v -> v :: acc))

let mkdir_p dir =
  let rec go d =
    if not (Sys.file_exists d)
    then (
      go (Filename.dirname d);
      try Unix.mkdir d 0o755 with
      | Unix.Unix_error (Unix.EEXIST, _, _) -> ())
  in
  go dir
;;

(* flock(2), not fcntl locks, so that the lock excludes the Python recorder's [fcntl.flock] too. *)
external flock_exclusive : Unix.file_descr -> bool = "mm_flock_exclusive"

type recording =
  { lock : Unix.file_descr
  ; wake_r : Unix.file_descr
  ; stopped : bool Atomic.t
  }

let stopped r = Atomic.get r.stopped

(* Wait up to [seconds], waking at once on SIGTERM; whether the recorder is stopped. *)
let wait r seconds =
  let deadline = Unix.gettimeofday () +. seconds in
  let rec go () =
    if stopped r
    then true
    else (
      let left = deadline -. Unix.gettimeofday () in
      if left <= 0.
      then false
      else (
        (match Unix.select [ r.wake_r ] [] [] left with
         | _ -> ()
         | exception Unix.Unix_error (Unix.EINTR, _, _) -> ());
        go ()))
  in
  go ()
;;

(* Hold [dir]'s writer lock, exiting if another recorder holds it; SIGTERM stops the returned recording. *)
let recording dir =
  mkdir_p dir;
  let wake_r, wake_w = Unix.pipe ~cloexec:true () in
  Unix.set_nonblock wake_w;
  let stopped = Atomic.make false in
  Sys.set_signal
    Sys.sigterm
    (Sys.Signal_handle
       (fun _ ->
         Atomic.set stopped true;
         try ignore (Unix.write_substring wake_w "x" 0 1 : int) with
         | Unix.Unix_error _ -> ()));
  let lock =
    Unix.openfile
      (Filename.concat dir ".writer.lock")
      [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_TRUNC; Unix.O_CLOEXEC ]
      0o644
  in
  if not (flock_exclusive lock)
  then (
    prerr_endline (dir ^ " has a running writer");
    exit 1);
  { lock; wake_r; stopped }
;;

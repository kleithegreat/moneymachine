(* Durable checkpoint; contract in ibit_checkpoint.mli.

   Layout of the work directory:
     lock             ownership line with this directory's token; held with lockf while open
     checkpoint       schema line, SHA-256 of the rest, binding, payload
     checkpoint.tmp   an unfinished save, ignored
     spool/           the run's own files, each named TOKEN-*.run
     TOKEN-*          the run's own temporary files

   The lock file is written before anything else and removed after everything else, so a
   directory without a valid one is not ours, and in a directory with one, only the names
   above are. Whatever else is found, nothing is deleted. *)

type binding = (string * string) list

type refusal =
  | Occupied of string
  | Foreign of string
  | Missing
  | Locked
  | Mixed of (string * string * string) list
  | Damaged of string
  | Failed of string

let brief s = if String.length s <= 80 then s else String.sub s 0 77 ^ "..."

let refusal_name = function
  | Occupied s -> "occupied: " ^ s
  | Foreign s -> "holds files that are not this tool's, nothing was changed: " ^ s
  | Missing -> "no checkpoint to resume"
  | Locked -> "locked by another process"
  | Mixed l ->
    "checkpoint of another run: "
    ^ String.concat
        "; "
        (List.map
           (fun (n, was, now) ->
              Printf.sprintf "%s was %s, is %s" n (brief was) (brief now))
           l)
  | Damaged s -> "damaged checkpoint: " ^ s
  | Failed s -> "failed: " ^ s
;;

let schema = "mm-ibit-checkpoint/1"
let ( / ) = Filename.concat

type t =
  { dir : string
  ; lock : Unix.file_descr
  ; token : string
  ; binding : binding
  ; on_event : string -> unit
  }

let spool t = t.dir / "spool"
let file_prefix t = t.token ^ "-"
let temporary t name = t.dir / (file_prefix t ^ name)

let sync path =
  let fd = Unix.openfile path [ O_RDONLY; O_CLOEXEC ] 0 in
  Fun.protect ~finally:(fun () -> Unix.close fd) (fun () -> Unix.fsync fd)
;;

let sha256 s = Digestif.SHA256.(to_hex (digest_string s))

let encode binding payload =
  let b = Buffer.create (String.length payload + 4096) in
  let field s = Buffer.add_string b (Printf.sprintf "%d:%s" (String.length s) s) in
  field (string_of_int (List.length binding));
  List.iter
    (fun (n, v) ->
       field n;
       field v)
    binding;
  field payload;
  Buffer.contents b
;;

exception Bad of string

let decode s =
  let pos = ref 0 in
  let field () =
    match String.index_from_opt s !pos ':' with
    | None -> raise (Bad "missing field")
    | Some i ->
      (match int_of_string_opt (String.sub s !pos (i - !pos)) with
       | Some n when n >= 0 && n <= String.length s - i - 1 ->
         pos := i + 1 + n;
         String.sub s (i + 1) n
       | _ -> raise (Bad "bad field length"))
  in
  let n =
    match int_of_string_opt (field ()) with
    | Some n when n >= 0 && n <= 1000 -> n
    | _ -> raise (Bad "bad binding count")
  in
  let binding =
    List.init n (fun _ ->
      let name = field () in
      let value = field () in
      name, value)
  in
  let payload = field () in
  if !pos <> String.length s then raise (Bad "trailing bytes");
  binding, payload
;;

let save t payload =
  let body = encode t.binding payload in
  let final = t.dir / "checkpoint" in
  let tmp = final ^ ".tmp" in
  t.on_event "checkpoint write";
  (* A leftover of ours: replaced, never written through. *)
  if Sys.file_exists tmp then Sys.remove tmp;
  let oc =
    Unix.out_channel_of_descr
      (Unix.openfile tmp [ O_WRONLY; O_CREAT; O_EXCL; O_CLOEXEC ] 0o600)
  in
  set_binary_mode_out oc true;
  (match
     output_string oc schema;
     output_char oc '\n';
     output_string oc (sha256 body);
     output_char oc '\n';
     t.on_event "checkpoint body";
     output_string oc body;
     flush oc;
     Unix.fsync (Unix.descr_of_out_channel oc)
   with
   | () -> close_out oc
   | exception e ->
     close_out_noerr oc;
     raise e);
  t.on_event "checkpoint rename";
  Sys.rename tmp final;
  t.on_event "checkpoint sync";
  sync t.dir
;;

let load dir =
  match In_channel.with_open_bin (dir / "checkpoint") In_channel.input_all with
  | exception Sys_error e ->
    if Sys.file_exists (dir / "checkpoint") then Error (Failed e) else Error Missing
  | s ->
    let head = String.length schema + 1 in
    if String.length s < head + 65 || String.sub s 0 head <> schema ^ "\n"
    then Error (Damaged "not a checkpoint of this schema")
    else (
      let sum = String.sub s head 64 in
      let body = String.sub s (head + 65) (String.length s - head - 65) in
      if s.[head + 64] <> '\n' || sha256 body <> sum
      then Error (Damaged "hash differs")
      else (
        match decode body with
        | v -> Ok v
        | exception Bad m -> Error (Damaged m)))
;;

(* ---- Ownership ---- *)

let owner = "mm-ibit-work/1 "

let is_token s =
  String.length s = 32
  && String.for_all
       (function
         | '0' .. '9' | 'a' .. 'f' -> true
         | _ -> false)
       s
;;

let new_token () =
  In_channel.with_open_bin "/dev/urandom" (fun ic ->
    match In_channel.really_input_string ic 16 with
    | Some s ->
      String.concat
        ""
        (List.map
           (fun c -> Printf.sprintf "%02x" (Char.code c))
           (List.of_seq (String.to_seq s)))
    | None -> raise (Sys_error "/dev/urandom is empty"))
;;

let kind path =
  match Unix.lstat path with
  | st -> Some st.st_kind
  | exception Unix.Unix_error (ENOENT, _, _) -> None
;;

let entries dir = Sys.readdir dir |> Array.to_list |> List.sort compare

(* Whether an entry is one this module or its caller made in a directory of [token]. *)
let own_name token n = String.starts_with ~prefix:(token ^ "-") n

let own_entry dir token n =
  match n, kind (dir / n) with
  | ("lock" | "checkpoint" | "checkpoint.tmp"), Some S_REG -> true
  | "spool", Some S_DIR -> true
  | _, Some S_REG -> own_name token n
  | _ -> false
;;

let own_run spool token n =
  own_name token n && Filename.check_suffix n ".run" && kind (spool / n) = Some S_REG
;;

let strangers dir token =
  let top = List.filter (fun n -> not (own_entry dir token n)) (entries dir) in
  let spool = dir / "spool" in
  let below =
    if kind spool = Some S_DIR
    then
      List.filter_map
        (fun n -> if own_run spool token n then None else Some ("spool" / n))
        (entries spool)
    else []
  in
  top @ below
;;

let foreign l =
  let shown = List.filteri (fun i _ -> i < 5) l in
  let more = List.length l - List.length shown in
  Foreign
    (String.concat ", " shown
     ^ if more > 0 then Printf.sprintf " and %d more" more else "")
;;

(* The ownership line, read through the locked descriptor: closing another one would drop
   the lock. *)
let read_owner fd =
  let b = Bytes.create 256 in
  ignore (Unix.lseek fd 0 SEEK_SET);
  let n = Unix.read fd b 0 256 in
  let s = Bytes.sub_string b 0 n in
  let l = String.length owner in
  if s = ""
  then `Unmarked
  else if n = l + 33 && String.sub s 0 l = owner && s.[n - 1] = '\n'
  then (
    let token = String.sub s l 32 in
    if is_token token then `Token token else `Stranger)
  else `Stranger
;;

let write_owner dir fd token =
  let s = owner ^ token ^ "\n" in
  ignore (Unix.lseek fd 0 SEEK_SET);
  let n = Unix.write_substring fd s 0 (String.length s) in
  if n <> String.length s then raise (Sys_error (dir ^ ": short write"));
  Unix.fsync fd;
  sync dir
;;

let guard f =
  match f () with
  | r -> r
  | exception Sys_error e -> Error (Failed e)
  | exception Unix.Unix_error (e, f, p) ->
    Error (Failed (Printf.sprintf "%s %s: %s" f p (Unix.error_message e)))
;;

let failing fd f =
  match guard f with
  | Ok _ as r -> r
  | Error _ as r ->
    Unix.close fd;
    r
;;

(* Lock an existing regular lock file. The file may have been replaced or removed while
   we waited for nothing: then it is not the directory's lock. *)
let lock_file path flags =
  let fd = Unix.openfile path (O_RDWR :: O_CLOEXEC :: flags) 0o600 in
  match Unix.lockf fd F_TLOCK 0 with
  | () ->
    let a = Unix.fstat fd in
    (match Unix.lstat path with
     | b when b.st_ino = a.st_ino && b.st_dev = a.st_dev -> Ok fd
     | _ | (exception Unix.Unix_error (ENOENT, _, _)) ->
       Unix.close fd;
       Error Locked)
  | exception Unix.Unix_error ((EAGAIN | EACCES), _, _) ->
    Unix.close fd;
    Error Locked
  | exception e ->
    Unix.close fd;
    raise e
;;

(* Lock a directory of ours, or with [claim] an empty one, which becomes ours. Refused
   with nothing written when it holds anything else. *)
let hold ~claim dir =
  guard (fun () ->
    let path = dir / "lock" in
    let others = List.filter (( <> ) "lock") (entries dir) in
    let opened =
      match kind path with
      | None when others <> [] -> Error (foreign others)
      | None when not claim -> Error Missing
      | None -> lock_file path [ O_CREAT; O_EXCL ]
      | Some S_REG -> lock_file path []
      | Some _ -> Error (foreign [ "lock" ])
    in
    Result.bind opened (fun fd ->
      failing fd (fun () ->
        match read_owner fd with
        | `Token token ->
          (match strangers dir token with
           | [] -> Ok (fd, token)
           | l -> Error (foreign l))
        | `Unmarked when others = [] && claim ->
          let token = new_token () in
          write_owner dir fd token;
          Ok (fd, token)
        | `Unmarked when others = [] -> Error Missing
        | `Unmarked | `Stranger -> Error (foreign ("lock" :: others)))))
;;

(* The checkpoint goes first, durably: runs without a checkpoint are plainly leftovers, a
   checkpoint without its runs would look damaged. Only our own names are removed; the
   spool stays if anything else has appeared in it. *)
let remove_own dir token =
  let remove p = if kind p = Some S_REG then Sys.remove p in
  if kind (dir / "checkpoint") = Some S_REG
  then (
    remove (dir / "checkpoint");
    sync dir);
  remove (dir / "checkpoint.tmp");
  List.iter (fun n -> if own_name token n then remove (dir / n)) (entries dir);
  let spool = dir / "spool" in
  if kind spool = Some S_DIR
  then (
    List.iter
      (fun n -> if own_run spool token n then Sys.remove (spool / n))
      (entries spool);
    if entries spool = [] then Unix.rmdir spool)
;;

(* ---- Runs ---- *)

let start ?(on_event = ignore) ?(replace = false) ~dir binding =
  Result.bind (hold ~claim:true dir) (fun (lock, token) ->
    failing lock (fun () ->
      if (not replace) && kind (dir / "checkpoint") <> None
      then Error (Occupied "holds a checkpoint")
      else (
        remove_own dir token;
        let t = { dir; lock; token; binding; on_event } in
        Unix.mkdir (spool t) 0o700;
        save t "";
        Ok t)))
;;

let compare_bindings saved now =
  let names =
    List.map fst saved
    @ List.filter (fun n -> not (List.mem_assoc n saved)) (List.map fst now)
  in
  let get n l = Option.value ~default:"absent" (List.assoc_opt n l) in
  List.filter_map
    (fun n ->
       let was = get n saved
       and is = get n now in
       if was = is then None else Some (n, was, is))
    names
;;

let resume ?(on_event = ignore) ~dir binding =
  Result.bind (hold ~claim:false dir) (fun (lock, token) ->
    failing lock (fun () ->
      Result.bind (load dir) (fun (saved, payload) ->
        match compare_bindings saved binding with
        | [] ->
          if kind (dir / "spool") <> Some S_DIR
          then Error (Damaged "spool directory is missing")
          else Ok ({ dir; lock; token; binding; on_event }, payload)
        | l -> Error (Mixed l))))
;;

let clear ~dir =
  match hold ~claim:false dir with
  | Error Missing -> Ok ()
  | Error _ as r -> Result.map ignore r
  | Ok (lock, token) ->
    failing lock (fun () ->
      remove_own dir token;
      Unix.close lock;
      Ok ())
;;

let close t = Unix.close t.lock

let finish t =
  t.on_event "checkpoint finish";
  remove_own t.dir t.token;
  close t
;;

(* ---- A private directory inside a shared one ---- *)

let private_prefix = ".ibit-handoff-"

(* The lock file last: until it goes the directory is recognizably ours. *)
let release t =
  remove_own t.dir t.token;
  if entries t.dir = [ "lock" ]
  then (
    Sys.remove (t.dir / "lock");
    Unix.rmdir t.dir);
  close t
;;

(* The other private directories in [parent], each with the token in its name. *)
let siblings t =
  let l = String.length private_prefix in
  let parent = Filename.dirname t.dir in
  List.filter_map
    (fun n ->
       if
         n <> Filename.basename t.dir
         && String.starts_with ~prefix:private_prefix n
         && kind (parent / n) = Some S_DIR
       then Some (parent / n, String.sub n l (String.length n - l))
       else None)
    (entries parent)
;;

let reserve ?(on_event = ignore) parent =
  guard (fun () ->
    let token = new_token () in
    let dir = parent / (private_prefix ^ token) in
    Unix.mkdir dir 0o700;
    Result.bind
      (lock_file (dir / "lock") [ O_CREAT; O_EXCL ])
      (fun lock ->
         let t = { dir; lock; token; binding = []; on_event } in
         failing lock (fun () ->
           write_owner dir lock token;
           Unix.mkdir (spool t) 0o700;
           sync parent;
           (* Whoever else is here now either sees our lock or is seen by us. *)
           let live (other, _) =
             match hold ~claim:false other with
             | Error Locked -> true
             | Error _ -> false
             | Ok (lock, _) ->
               Unix.close lock;
               false
           in
           if List.exists live (siblings t)
           then (
             release { t with lock = Unix.dup lock };
             Error Locked)
           else Ok t)))
;;

let remove_leftovers t =
  List.iter
    (fun (other, named) ->
       match hold ~claim:false other with
       | Ok (lock, token) when token = named ->
         release { t with dir = other; lock; token }
       | Ok (lock, _) -> Unix.close lock
       | Error _ -> ())
    (siblings t)
;;

let executable_sha256 () =
  let path =
    if Sys.file_exists "/proc/self/exe" then "/proc/self/exe" else Sys.executable_name
  in
  In_channel.with_open_bin path (fun ic ->
    let b = Bytes.create 65_536 in
    let rec go ctx =
      match In_channel.input ic b 0 (Bytes.length b) with
      | 0 -> Digestif.SHA256.(to_hex (get ctx))
      | n -> go (Digestif.SHA256.feed_bytes ctx ~off:0 ~len:n b)
    in
    go (Digestif.SHA256.init ()))
;;

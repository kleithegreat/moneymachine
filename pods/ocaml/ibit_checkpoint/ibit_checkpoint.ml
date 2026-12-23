(* Durable checkpoint; contract in ibit_checkpoint.mli.

   Layout of the work directory:
     lock             held with lockf while open
     checkpoint       schema line, SHA-256 of the rest, binding, payload
     checkpoint.tmp   an unfinished save, ignored
     spool/           the run's own files *)

type binding = (string * string) list

type refusal =
  | Occupied of string
  | Missing
  | Locked
  | Mixed of (string * string * string) list
  | Damaged of string
  | Failed of string

let brief s = if String.length s <= 80 then s else String.sub s 0 77 ^ "..."

let refusal_name = function
  | Occupied s -> "occupied: " ^ s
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
  ; binding : binding
  ; on_event : string -> unit
  }

let spool t = t.dir / "spool"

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
  let oc = open_out_bin tmp in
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

let take_lock dir =
  match Unix.openfile (dir / "lock") [ O_RDWR; O_CREAT; O_CLOEXEC ] 0o600 with
  | exception Unix.Unix_error (e, _, _) ->
    Error (Failed (dir ^ ": " ^ Unix.error_message e))
  | fd ->
    (match Unix.lockf fd F_TLOCK 0 with
     | () -> Ok fd
     | exception Unix.Unix_error ((EAGAIN | EACCES), _, _) ->
       Unix.close fd;
       Error Locked
     | exception Unix.Unix_error (e, _, _) ->
       Unix.close fd;
       Error (Failed (Unix.error_message e)))
;;

let failing fd f =
  let fail m =
    Unix.close fd;
    Error (Failed m)
  in
  match f () with
  | Ok _ as r -> r
  | Error _ as r ->
    Unix.close fd;
    r
  | exception Sys_error e -> fail e
  | exception Unix.Unix_error (e, f, p) ->
    fail (Printf.sprintf "%s %s: %s" f p (Unix.error_message e))
;;

let entries dir =
  Sys.readdir dir |> Array.to_list |> List.sort compare |> List.filter (( <> ) "lock")
;;

let start ?(on_event = ignore) ~dir binding =
  Result.bind (take_lock dir) (fun lock ->
    failing lock (fun () ->
      match entries dir with
      | [] ->
        let t = { dir; lock; binding; on_event } in
        Sys.mkdir (spool t) 0o700;
        save t "";
        Ok t
      | l when List.mem "checkpoint" l -> Error (Occupied "holds a checkpoint")
      | l -> Error (Occupied ("not empty: " ^ String.concat ", " l))))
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
  if not (Sys.file_exists (dir / "checkpoint"))
  then Error Missing
  else
    Result.bind (take_lock dir) (fun lock ->
      failing lock (fun () ->
        Result.bind (load dir) (fun (saved, payload) ->
          match compare_bindings saved binding with
          | [] ->
            if not (Sys.file_exists (dir / "spool"))
            then Error (Damaged "spool directory is missing")
            else Ok ({ dir; lock; binding; on_event }, payload)
          | l -> Error (Mixed l))))
;;

(* The checkpoint goes first: runs without a checkpoint are plainly leftovers, a
   checkpoint without its runs would look damaged. The spool holds run files only; anything
   else in it stops the removal. *)
let remove_own dir =
  List.iter
    (fun n -> if Sys.file_exists (dir / n) then Sys.remove (dir / n))
    [ "checkpoint.tmp"; "checkpoint" ];
  let spool = dir / "spool" in
  if Sys.file_exists spool
  then (
    Array.iter
      (fun n -> if Filename.check_suffix n ".run" then Sys.remove (spool / n))
      (Sys.readdir spool);
    Sys.rmdir spool)
;;

let clear ~dir =
  Result.bind (take_lock dir) (fun lock ->
    failing lock (fun () ->
      remove_own dir;
      Unix.close lock;
      Ok ()))
;;

let close t = Unix.close t.lock

let finish t =
  t.on_event "checkpoint finish";
  remove_own t.dir;
  close t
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

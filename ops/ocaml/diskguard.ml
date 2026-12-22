(* Recording capacity alarm; policy, limitations and deployment: wiki/cluster.md §5. *)

(* bytes available, bytes total, inodes available, inodes total; raises Sys_error. *)
external statvfs : string -> int64 * int64 * int64 * int64 = "mm_statvfs"

(* Substituted by Nix. *)
let volumes = "@volumes@"
let notify = "@notify@"
let timeout = "@timeout@"

let measure path =
  try Ok (statvfs path) with
  | Sys_error e -> Error e
  | Unix.Unix_error (e, _, _) -> Error (Unix.error_message e)
;;

let read path =
  try Ok (In_channel.with_open_bin path In_channel.input_all) with
  | Sys_error e -> Error e
;;

let rec wait pid =
  try snd (Unix.waitpid [] pid) with
  | Unix.Unix_error (Unix.EINTR, _, _) -> wait pid
;;

let send body =
  match Capacity.command ~timeout ~notify body with
  | Error e -> Error e
  | Ok argv ->
    (match Unix.create_process argv.(0) argv Unix.stdin Unix.stdout Unix.stderr with
     | exception Unix.Unix_error (e, _, _) ->
       Error (argv.(0) ^ ": " ^ Unix.error_message e)
     | pid ->
       (match wait pid with
        | Unix.WEXITED 0 -> Ok ()
        | Unix.WEXITED n -> Error (Printf.sprintf "exit status %d" n)
        | Unix.WSIGNALED s | Unix.WSTOPPED s ->
          Error (Printf.sprintf "terminated by signal %d" s)))
;;

let () =
  if Sys.argv = [| Sys.argv.(0); "--test-alarm" |]
  then
    exit
      (Capacity.run
         ~alarms:[ "SYNTHETIC TEST: filesystem at 19% available" ]
         ~log:prerr_endline
         ~notify:send);
  let verified = ref None in
  let data = ref "data"
  and mirror = ref "/srv/moneymachine/mirror" in
  Arg.parse
    [ "--data", Arg.Set_string data, "PATH this PC's data directory (default data)"
    ; ( "--verified"
      , Arg.String (fun path -> verified := Some path)
      , "PATH last successful local verification stamp" )
    ; ( "--mirror"
      , Arg.Set_string mirror
      , "PATH mirror directory (default /srv/moneymachine/mirror)" )
    ]
    (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
    "diskguard [--data PATH] [--mirror PATH] [--verified PATH]";
  let verification =
    match !verified with
    | None -> []
    | Some path ->
      let stamp =
        match Unix.lstat path with
        | { st_kind = Unix.S_REG; st_mtime; _ } -> Some st_mtime
        | _ | (exception Unix.Unix_error _) -> None
      in
      Capacity.verification_problems ~now:(Unix.gettimeofday ()) stamp
  in
  let alarms =
    Capacity.check
      ~measure
      ~read
      ~volumes
      ~now:(Unix.gettimeofday ())
      ~data:!data
      ~mirror:!mirror
  in
  exit (Capacity.run ~alarms:(verification @ alarms) ~log:prerr_endline ~notify:send)
;;

(* Only push the image of this exact clean revision. Nix substitutes all three. *)
let rev = "@rev@"
let image_drv = "@imageDrv@"
let registry = "@registry@"

let die code msg =
  prerr_endline ("push: " ^ msg);
  exit code
;;

let finish = function
  | Unix.WEXITED 0 -> ()
  | Unix.WEXITED n -> exit n
  | Unix.WSIGNALED s | Unix.WSTOPPED s ->
    Sys.set_signal s Sys.Signal_default;
    Unix.kill (Unix.getpid ()) s;
    exit 1
;;

let rec wait pid =
  match Unix.waitpid [] pid with
  | _, status -> status
  | exception Unix.Unix_error (Unix.EINTR, _, _) -> wait pid
;;

let run () =
  if rev = "" || rev.[0] = '@'
  then die 1 "this flake has no revision (a dirty tree); commit first";
  let home =
    match Sys.getenv_opt "HOME" with
    | Some h -> h
    | None -> die 1 "HOME unset"
  in
  let ic =
    Unix.open_process_args_in
      "nix"
      [| "nix"; "build"; "--no-link"; "--print-out-paths"; image_drv ^ "^*" |]
  in
  let image = String.trim (In_channel.input_all ic) in
  finish (Unix.close_process_in ic);
  if image = "" || String.contains image '\n' then die 1 "expected one image path";
  let dir = Filename.temp_dir "mm-push-" "" in
  let path = Filename.concat dir "digest" in
  let cleanup () =
    (try Unix.unlink path with
     | Unix.Unix_error (Unix.ENOENT, _, _) -> ());
    Unix.rmdir dir
  in
  at_exit cleanup;
  let args =
    [| "skopeo"
     ; "copy"
     ; "--authfile"
     ; home ^ "/.config/containers/auth.json"
     ; "--digestfile"
     ; path
     ; "docker-archive:" ^ image
     ; "docker://" ^ registry ^ ":" ^ rev
    |]
  in
  let null = Unix.openfile "/dev/null" [ Unix.O_WRONLY; Unix.O_CLOEXEC ] 0 in
  let pid = Unix.create_process "skopeo" args Unix.stdin null Unix.stderr in
  Unix.close null;
  let status = wait pid in
  (match status with
   | Unix.WSIGNALED _ -> cleanup ()
   | _ -> ());
  finish status;
  let digest = String.trim (In_channel.with_open_bin path In_channel.input_all) in
  if digest = "" then die 1 "missing image digest";
  print_endline
    (Yojson.Safe.to_string
       (`Assoc [ "tag", `String rev; "digest", `String digest; "image", `String image ]))
;;

let () =
  try run () with
  | Sys_error msg -> die 1 msg
  | Unix.Unix_error (e, _, tool) ->
    die (if e = Unix.ENOENT then 127 else 126) (tool ^ ": " ^ Unix.error_message e)
;;

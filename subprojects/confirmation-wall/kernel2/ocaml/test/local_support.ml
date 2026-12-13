(* Local gates take paths from the operator. Pass them as individual argv
   entries, including when a tool needs a different working directory. *)
let path = Filename.concat

let in_dir dir f =
  let cwd = Sys.getcwd () in
  Unix.chdir dir;
  Fun.protect ~finally:(fun () -> Unix.chdir cwd) f
;;

let kernel () =
  let dir = "subprojects/confirmation-wall/kernel2" in
  Unix.realpath (if Sys.file_exists dir then dir else "kernel2")
;;

let check_status exe = function
  | Unix.WEXITED 0 -> ()
  | Unix.WEXITED code -> failwith (Printf.sprintf "%s exited %d" exe code)
  | _ -> failwith (exe ^ " interrupted")
;;

let run ?(stdout = Unix.stdout) ?(stderr = Unix.stderr) exe args =
  let pid =
    Unix.create_process exe (Array.of_list (exe :: args)) Unix.stdin stdout stderr
  in
  check_status exe (snd (Unix.waitpid [] pid))
;;

let capture exe args =
  let ic = Unix.open_process_args_in exe (Array.of_list (exe :: args)) in
  Fun.protect
    ~finally:(fun () -> check_status exe (Unix.close_process_in ic))
    (fun () -> In_channel.input_all ic)
;;

let output file f =
  let fd =
    Unix.openfile file [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_EXCL; Unix.O_CLOEXEC ] 0o600
  in
  Fun.protect ~finally:(fun () -> Unix.close fd) (fun () -> f fd)
;;

let rec mkdir_p dir =
  if not (Sys.file_exists dir)
  then (
    mkdir_p (Filename.dirname dir);
    Unix.mkdir dir 0o700)
  else if not (Sys.is_directory dir)
  then failwith ("not a directory: " ^ dir)
;;

let verify dir manifest =
  in_dir dir (fun () -> run "sha256sum" [ "--check"; "--strict"; "--quiet"; manifest ])
;;

let rec files dir =
  Sys.readdir dir
  |> Array.to_list
  |> List.concat_map (fun name ->
    let file = path dir name in
    match (Unix.lstat file).st_kind with
    | Unix.S_DIR -> files file
    | Unix.S_REG -> [ file ]
    | _ -> [])
;;

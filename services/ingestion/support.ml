(* Shared helpers for the ingest port's tests. *)

let failures = ref 0

let expect name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.eprintf "FAIL %s\n%!" name)
;;

let raises name f =
  expect
    name
    (match f () with
     | _ -> false
     | exception _ -> true)
;;

let finish () = if !failures > 0 then exit 1

let rec rm_rf p =
  match Unix.lstat p with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ()
  | { Unix.st_kind = Unix.S_DIR; _ } ->
    Array.iter (fun e -> rm_rf (Filename.concat p e)) (Sys.readdir p);
    Unix.rmdir p
  | _ -> Unix.unlink p
;;

let tmp_dir () =
  let d = Filename.temp_file "ingest" "" in
  Sys.remove d;
  Unix.mkdir d 0o755;
  at_exit (fun () -> rm_rf d);
  d
;;

let write_file path data =
  Out_channel.with_open_bin path (fun oc -> output_string oc data)
;;

let read_file path = In_channel.with_open_bin path In_channel.input_all

(* The repository root: $INGEST_REPO (set by the Nix check), else the checkout around dune's build dir. *)
let repo () =
  match Sys.getenv_opt "INGEST_REPO" with
  | Some r -> r
  | None -> Filename.concat (Sys.getcwd ()) "../../../.."
;;

let in_repo rel = Filename.concat (repo ()) rel

let contains s sub =
  let n = String.length s
  and m = String.length sub in
  let rec go i = i + m <= n && (String.sub s i m = sub || go (i + 1)) in
  go 0
;;

(* stderr of [f ()], captured through a file. *)
let capture_stderr f =
  let path = Filename.temp_file "stderr" "" in
  let saved = Unix.dup Unix.stderr in
  let fd = Unix.openfile path [ Unix.O_WRONLY; Unix.O_TRUNC ] 0o600 in
  flush stderr;
  Unix.dup2 fd Unix.stderr;
  Unix.close fd;
  let result =
    Fun.protect
      ~finally:(fun () ->
        flush stderr;
        Unix.dup2 saved Unix.stderr;
        Unix.close saved)
      f
  in
  let text = read_file path in
  Sys.remove path;
  result, text
;;

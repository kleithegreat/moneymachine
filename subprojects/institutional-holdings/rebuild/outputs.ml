exception Refused of string

let refuse fmt = Printf.ksprintf (fun m -> raise (Refused m)) fmt

(* One name per place, whatever way the folder was written. *)
let place path =
  let folder = Filename.dirname path in
  match Unix.realpath folder with
  | f -> f, Filename.basename path
  | exception Unix.Unix_error _ -> refuse "%s: no such folder" folder
;;

let check ?(inputs = []) outputs =
  let inputs =
    List.map (fun d -> d, Unix.realpath d) (List.filter Sys.file_exists inputs)
  in
  ignore
    (List.fold_left
       (fun seen (flag, path) ->
          let folder, base = place path in
          (match base with
           | "." | ".." | "/" -> refuse "%s %s names no new file" flag path
           | _ -> ());
          (match Unix.lstat path with
           | _ -> refuse "%s %s already exists and is left as it is" flag path
           | exception Unix.Unix_error (ENOENT, _, _) -> ());
          (match List.assoc_opt (folder, base) seen with
           | Some other -> refuse "%s and %s name the same file" other flag
           | None -> ());
          List.iter
            (fun (d, real) ->
               if folder = real then refuse "%s %s is inside the input %s" flag path d)
            inputs;
          ((folder, base), flag) :: seen)
       []
       outputs)
;;

let create path f =
  Out_channel.with_open_gen
    [ Open_wronly; Open_creat; Open_excl; Open_binary ]
    0o644
    path
    f
;;

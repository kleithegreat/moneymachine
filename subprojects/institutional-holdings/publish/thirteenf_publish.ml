(* See thirteenf_publish.mli. *)

exception Refused of string

let refuse fmt = Printf.ksprintf (fun m -> raise (Refused m)) fmt
let partial p = p ^ ".partial"

let exists p =
  match Unix.lstat p with
  | _ -> true
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> false
  | exception Unix.Unix_error (e, _, _) -> refuse "%s: %s" p (Unix.error_message e)
;;

let resolved p =
  match Unix.realpath (Filename.dirname p) with
  | dir -> Filename.concat dir (Filename.basename p)
  | exception Unix.Unix_error (e, _, _) ->
    refuse "%s: %s" (Filename.dirname p) (Unix.error_message e)
;;

let check paths =
  let names = List.concat_map (fun p -> [ p; partial p ]) paths in
  ignore
    (List.fold_left
       (fun seen p ->
          let r = resolved p in
          if List.mem r seen then refuse "%s would be written twice" p;
          r :: seen)
       []
       names);
  List.iter
    (fun p -> if exists p then refuse "%s already exists; move it or name another" p)
    names
;;

let publish files =
  check (List.map fst files);
  let created = ref [] in
  let own p =
    let s = Unix.lstat p in
    created := (p, (s.st_dev, s.st_ino)) :: !created
  in
  let remove (p, id) =
    match Unix.lstat p with
    | s when (s.st_dev, s.st_ino) = id -> Unix.unlink p
    | _ -> ()
    | exception Unix.Unix_error _ -> ()
  in
  try
    List.iter
      (fun (p, text) ->
         let oc =
           open_out_gen
             [ Open_wronly; Open_creat; Open_excl; Open_binary ]
             0o644
             (partial p)
         in
         own (partial p);
         Fun.protect
           ~finally:(fun () -> close_out_noerr oc)
           (fun () ->
              output_string oc text;
              close_out oc))
      files;
    List.iter
      (fun (p, _) ->
         Unix.link (partial p) p;
         own p)
      files;
    List.iter (fun (p, _) -> Unix.unlink (partial p)) files
  with
  | e ->
    List.iter remove !created;
    (match e with
     | Unix.Unix_error (e, _, p) -> refuse "%s: %s" p (Unix.error_message e)
     | Sys_error m -> refuse "%s" m
     | e -> raise e)
;;

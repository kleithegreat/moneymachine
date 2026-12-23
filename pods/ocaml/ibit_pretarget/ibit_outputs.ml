type owned = string -> bool

let schema name text =
  match Yojson.Safe.from_string text with
  | `Assoc l -> List.assoc_opt "schema" l = Some (`String name)
  | _ | (exception _) -> false
;;

let sys f x =
  try f x with
  | Unix.Unix_error (e, _, p) -> raise (Sys_error (p ^ ": " ^ Unix.error_message e))
;;

let lstat p =
  match Unix.lstat p with
  | s -> Some s
  | exception Unix.Unix_error (ENOENT, _, _) -> None
;;

let taken p = sys lstat p <> None

let same a b =
  match Unix.stat a, Unix.stat b with
  | a, b -> a.st_dev = b.st_dev && a.st_ino = b.st_ino
  | exception Unix.Unix_error _ -> false
;;

let refusals ~freeze ~dir names =
  if Option.fold ~none:false ~some:(same dir) freeze
  then [ dir ^ " is the sealed freeze, which no command writes to" ]
  else
    List.filter_map
      (fun (name, owned) ->
         let p = Filename.concat dir name in
         match lstat p with
         | None -> None
         | Some { st_kind = S_REG; _ }
           when owned (In_channel.with_open_bin p In_channel.input_all) -> None
         | Some _ | (exception (Unix.Unix_error _ | Sys_error _)) ->
           Some (p ^ " is there and is not this command's own output"))
      names
;;

let write path text =
  let tmp =
    Filename.temp_file ~temp_dir:(Filename.dirname path) ".ibit-" (Filename.basename path)
  in
  match
    Out_channel.with_open_bin tmp (fun o -> output_string o text);
    sys (Unix.chmod tmp) 0o644;
    Sys.rename tmp path
  with
  | () -> ()
  | exception e ->
    if Sys.file_exists tmp then Sys.remove tmp;
    raise e
;;

let create path text =
  let o = open_out_gen [ Open_wronly; Open_creat; Open_excl; Open_binary ] 0o644 path in
  try
    output_string o text;
    close_out o
  with
  | e ->
    close_out_noerr o;
    Sys.remove path;
    raise e
;;

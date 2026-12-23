type owned = string -> bool

let sha256 s = Digestif.SHA256.(to_hex (digest_string s))
let hash_field = "output_sha256"
let render l = Yojson.Safe.pretty_to_string (`Assoc l) ^ "\n"
let json l = render (l @ [ hash_field, `String (sha256 (render l)) ])

(* Rendering the fields again finds what parsing would forgive: comments, spacing and
   anything after the object. *)
let own_json schema text =
  match Yojson.Safe.from_string text with
  | `Assoc l ->
    let fields = List.filter (fun (k, _) -> k <> hash_field) l in
    List.assoc_opt "schema" fields = Some (`String schema) && json fields = text
  | _ | (exception _) -> false
;;

let comment h = Printf.sprintf "\n<!-- SHA-256 of the text above: %s -->\n" h
let markdown text = text ^ comment (sha256 text)

let own_markdown text =
  let n = String.length text - String.length (comment (sha256 "")) in
  n >= 0 && markdown (String.sub text 0 n) = text
;;

let seal = "pretarget.json"
let markers = [ seal; "freeze.json"; "freeze.md" ]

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

let refusals ?(markers = markers) ~freeze ~dir names =
  let there n =
    match taken (Filename.concat dir n) with
    | b -> b
    | exception Sys_error _ -> true
  in
  if List.exists there markers || Option.fold ~none:false ~some:(same dir) freeze
  then [ dir ^ " is a freeze, which no later step writes to" ]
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

let publish ?markers ~freeze ~dir files =
  match
    refusals ?markers ~freeze ~dir (List.map (fun (n, owned, _) -> n, owned) files)
  with
  | [] ->
    List.iter (fun (n, _, text) -> write (Filename.concat dir n) text) files;
    Ok ()
  | l -> Error l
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

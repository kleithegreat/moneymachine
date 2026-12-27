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

type held = (string * string) list

let nothing = []

let survey ?(markers = markers) ~freeze ~dir names =
  let there n =
    match taken (Filename.concat dir n) with
    | b -> b
    | exception Sys_error _ -> true
  in
  if List.exists there markers || Option.fold ~none:false ~some:(same dir) freeze
  then Error [ dir ^ " is a freeze, which no later step writes to" ]
  else (
    let found =
      List.filter_map
        (fun (name, owned) ->
           let p = Filename.concat dir name in
           let theirs =
             Some (Error (p ^ " is there and is not this command's to replace"))
           in
           match lstat p with
           | None -> None
           | Some { st_kind = S_REG; _ } ->
             (match In_channel.with_open_bin p In_channel.input_all with
              | text when owned text -> Some (Ok (name, sha256 text))
              | _ | (exception Sys_error _) -> theirs)
           | Some _ | (exception Unix.Unix_error _) -> theirs)
        names
    in
    match
      List.partition_map
        (function
          | Ok h -> Left h
          | Error e -> Right e)
        found
    with
    | held, [] -> Ok held
    | _, l -> Error l)
;;

(* Being this command's own is not enough by now: only the very bytes the first look found
   may go. *)
let still held name text = List.assoc_opt name held = Some (sha256 text)

let recheck ?markers ~freeze ~dir held names =
  survey ?markers ~freeze ~dir (List.map (fun n -> n, still held n) names)
;;

let clear ~freeze ~dir held names =
  Result.map
    (List.iter (fun (n, _) -> Sys.remove (Filename.concat dir n)))
    (recheck ~freeze ~dir held names)
;;

let remove_written path sha =
  match sys lstat path with
  | Some { st_kind = S_REG; _ }
    when sha256 (In_channel.with_open_bin path In_channel.input_all) = sha ->
    Sys.remove path
  | _ -> ()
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

let publish ?markers ~freeze ~dir held files =
  Result.map
    (fun _ -> List.iter (fun (n, text) -> write (Filename.concat dir n) text) files)
    (recheck ?markers ~freeze ~dir held (List.map fst files))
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

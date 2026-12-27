open Core

type broken =
  { source : string
  ; line : int
  ; dest : string
  ; reason : string
  }
[@@deriving sexp_of, equal]

type report =
  { docs : int
  ; links : int
  ; broken : broken list
  }
[@@deriving sexp_of]

(* Same options as [Render.render_markdown_html], plus locations for line numbers. *)
let parse md = Cmarkit.Doc.of_string ~locs:true ~heading_auto_ids:true ~strict:false md

let destinations md =
  let doc = parse md in
  let defs = Cmarkit.Doc.defs doc in
  let add acc (l, meta) =
    match Cmarkit.Inline.Link.reference_definition defs l with
    | Some (Cmarkit.Link_definition.Def (ld, _)) ->
      (match Cmarkit.Link_definition.dest ld with
       | Some (dest, _) ->
         let line, _ = Cmarkit.Textloc.first_line (Cmarkit.Meta.textloc meta) in
         (line, dest) :: acc
       | None -> acc)
    | Some _ | None -> acc
  in
  let inline folder acc = function
    | Cmarkit.Inline.Link ((l, _) as node) | Cmarkit.Inline.Image ((l, _) as node) ->
      Cmarkit.Folder.ret
        (Cmarkit.Folder.fold_inline folder (add acc node) (Cmarkit.Inline.Link.text l))
    | _ -> Cmarkit.Folder.default
  in
  Cmarkit.Folder.fold_doc (Cmarkit.Folder.make ~inline ()) [] doc |> List.rev
;;

(* cmarkit writes heading ids unescaped, so the attribute text is the id. *)
let anchors md =
  let html = Render.render_markdown_html md in
  let marker = {| id="|} in
  String.substr_index_all html ~may_overlap:false ~pattern:marker
  |> List.filter_map ~f:(fun i ->
    let start = i + String.length marker in
    Option.map (String.index_from html start '"') ~f:(fun stop ->
      String.sub html ~pos:start ~len:(stop - start)))
;;

let hex_value = function
  | '0' .. '9' as c -> Some (Char.to_int c - Char.to_int '0')
  | 'a' .. 'f' as c -> Some (Char.to_int c - Char.to_int 'a' + 10)
  | 'A' .. 'F' as c -> Some (Char.to_int c - Char.to_int 'A' + 10)
  | _ -> None
;;

let pct_decode s =
  let n = String.length s in
  let buf = Buffer.create n in
  let rec go i =
    if i < n
    then (
      match s.[i] with
      | '%' when i + 2 < n ->
        (match hex_value s.[i + 1], hex_value s.[i + 2] with
         | Some hi, Some lo ->
           Buffer.add_char buf (Char.of_int_exn ((hi * 16) + lo));
           go (i + 3)
         | _ ->
           Buffer.add_char buf '%';
           go (i + 1))
      | c ->
        Buffer.add_char buf c;
        go (i + 1))
  in
  go 0;
  Buffer.contents buf
;;

let scheme dest =
  match String.index dest ':' with
  | Some i when i > 0 && Char.is_alpha dest.[0] ->
    let s = String.prefix dest i in
    if
      String.for_all s ~f:(fun c ->
        Char.is_alphanum c || Char.equal c '+' || Char.equal c '-' || Char.equal c '.')
    then Some s
    else None
  | Some _ | None -> None
;;

(* [None] when the path climbs above the repository root. *)
let resolve ~source rel =
  let dir = Filename.dirname source in
  let segments = String.split dir ~on:'/' @ String.split rel ~on:'/' in
  List.fold segments ~init:(Some []) ~f:(fun acc seg ->
    match acc, seg with
    | None, _ -> None
    | Some stack, ("" | ".") -> Some stack
    | Some [], ".." -> None
    | Some (_ :: rest), ".." -> Some rest
    | Some stack, seg -> Some (seg :: stack))
  |> Option.map ~f:(fun stack -> String.concat ~sep:"/" (List.rev stack))
;;

(* GitHub line anchors: [L12] or [L12-L20]; the result is the last line named. *)
let line_anchor frag =
  let num s =
    if (not (String.is_empty s)) && String.for_all s ~f:Char.is_digit
    then Int.of_string_opt s
    else None
  in
  match String.chop_prefix frag ~prefix:"L" with
  | None -> None
  | Some rest ->
    (match String.lsplit2 rest ~on:'-' with
     | None -> num rest
     | Some (a, b) ->
       (match num a, Option.bind (String.chop_prefix b ~prefix:"L") ~f:num with
        | Some x, Some y -> Some (Int.max x y)
        | _ -> None))
;;

let kind abs =
  match Core_unix.stat abs with
  | { st_kind = S_DIR; _ } -> `Dir
  | { st_kind = S_REG; _ } -> `File
  | _ -> `Other
  | exception Core_unix.Unix_error _ -> `Missing
;;

let check_fragment ~root ~anchors_of ~target frag =
  let lines () = List.length (In_channel.read_lines (Filename.concat root target)) in
  let line_ok () =
    match line_anchor frag with
    | Some n -> n >= 1 && n <= lines ()
    | None -> false
  in
  if String.is_suffix (String.lowercase target) ~suffix:".md"
  then
    if List.mem (anchors_of target) frag ~equal:String.equal || line_ok ()
    then Ok ()
    else Error (sprintf "no anchor #%s in %s" frag target)
  else if Option.is_none (line_anchor frag) || line_ok ()
  then Ok ()
  else Error (sprintf "line anchor #%s is past the end of %s" frag target)
;;

let check_dest ~root ~source ~anchors_of dest =
  let dest = String.strip dest in
  if String.is_empty dest
  then `Broken "empty destination"
  else (
    match scheme dest with
    | Some s when String.Caseless.equal s "file" ->
      `Broken "file URL points outside the repository"
    | Some _ -> `External
    | None when String.is_prefix dest ~prefix:"//" -> `External
    | None ->
      let path_part, frag =
        match String.lsplit2 dest ~on:'#' with
        | None -> dest, None
        | Some (p, f) -> p, Some (pct_decode f)
      in
      let path_part =
        Option.value_map (String.lsplit2 path_part ~on:'?') ~default:path_part ~f:fst
      in
      if String.is_prefix path_part ~prefix:"/"
      then `Broken "absolute path"
      else (
        let target =
          if String.is_empty path_part
          then Some source
          else resolve ~source (pct_decode path_part)
        in
        match target with
        | None -> `Broken "climbs above the repository root"
        | Some target ->
          (match kind (Filename.concat root target) with
           | `Missing -> `Broken "no such file or directory"
           | `Other -> `Broken "not a file or directory"
           | `Dir -> `Checked
           | `File when String.is_suffix path_part ~suffix:"/" ->
             `Broken "not a directory"
           | `File ->
             (match frag with
              | None | Some "" -> `Checked
              | Some frag ->
                (match check_fragment ~root ~anchors_of ~target frag with
                 | Ok () -> `Checked
                 | Error reason -> `Broken reason)))))
;;

let in_scope ~scopes path =
  List.exists scopes ~f:(fun scope ->
    let scope = String.strip scope ~drop:(Char.equal '/') in
    String.is_empty scope
    || String.equal path scope
    || String.is_prefix path ~prefix:(scope ^ "/"))
;;

let check ~root ~scopes =
  let docs =
    Catalog.discover_docs ~root
    |> List.filter ~f:(fun (d : Catalog.doc_entry) -> in_scope ~scopes d.path)
    |> List.map ~f:(fun (d : Catalog.doc_entry) -> d.path)
    |> List.sort ~compare:String.compare
  in
  let anchor_cache = Hashtbl.create (module String) in
  let anchors_of target =
    Hashtbl.find_or_add anchor_cache target ~default:(fun () ->
      anchors (In_channel.read_all (Filename.concat root target)))
  in
  let links = ref 0 in
  let broken =
    List.concat_map docs ~f:(fun source ->
      destinations (In_channel.read_all (Filename.concat root source))
      |> List.filter_map ~f:(fun (line, dest) ->
        match check_dest ~root ~source ~anchors_of dest with
        | `External -> None
        | `Checked ->
          incr links;
          None
        | `Broken reason ->
          incr links;
          Some { source; line; dest; reason }))
  in
  { docs = List.length docs; links = !links; broken }
;;

let to_string_broken b = sprintf "%s:%d: %s (%s)" b.source b.line b.dest b.reason

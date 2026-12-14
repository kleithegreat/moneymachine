open! Core

type doc = Search_exec.doc =
  { doc_id : string
  ; entity_id : string option
  ; source_id : string
  ; doc_type : string
  ; title : string
  ; body : string
  ; known_at : Ts.t
  ; raw_hash : string
  ; license_class : string
  }
[@@deriving sexp_of, equal]

type hit =
  { doc_id : string
  ; entity_id : string option
  ; source_id : string
  ; doc_type : string
  ; title : string
  ; known_at : string
  ; known_at_us : Ts.t
  ; score : float
  ; snippet : string
  ; raw_hash : string
  ; license_class : string
  }
[@@deriving sexp_of, equal]

let hit_to_json (h : hit) : Yojson.Safe.t =
  `Assoc
    [ "doc_id", `String h.doc_id
    ; ( "entity_id"
      , match h.entity_id with
        | Some e -> `String e
        | None -> `Null )
    ; "source_id", `String h.source_id
    ; "doc_type", `String h.doc_type
    ; "title", `String h.title
    ; "known_at", `String h.known_at
    ; "known_at_us", `Int h.known_at_us
    ; "score", `Float h.score
    ; "snippet", `String h.snippet
    ; "raw_hash", `String h.raw_hash
    ; "license_class", `String h.license_class
    ]
;;

(* Segments in creation order; a segment with no live document is dropped,
   as tantivy does at commit. *)
type t = { mutable segments : Search_exec.segment list }

let create () = { segments = [] }

let documents t =
  List.concat_map t.segments ~f:(fun seg ->
    let alive = Search_exec.alive seg in
    Array.filteri (Search_exec.docs seg) ~f:(fun i _ -> alive.(i)) |> Array.to_list)
;;

let index_document t (doc : doc) =
  List.iter t.segments ~f:(fun seg ->
    let alive = Search_exec.alive seg in
    Array.iteri (Search_exec.docs seg) ~f:(fun i (d : doc) ->
      if String.equal d.doc_id doc.doc_id then alive.(i) <- false));
  t.segments
  <- List.filter t.segments ~f:(fun seg -> Array.exists (Search_exec.alive seg) ~f:Fn.id)
     @ [ Search_exec.segment_of_docs [| doc |] ]
;;

let replace_all t docs =
  t.segments
  <- (match docs with
      | [] -> []
      | _ -> [ Search_exec.segment_of_docs (Array.of_list docs) ]);
  List.length docs
;;

let snippet_limit = 200

let search ?(top_k = 10) ?pod_view ?doc_types ?entity_ids t ~as_of query =
  let cleaned = Search_text.python_strip query in
  if String.is_empty cleaned
  then Error "search query cannot be empty"
  else if top_k <= 0
  then Ok []
  else (
    match Search_query.parse cleaned with
    | Error _ as e -> e
    | Ok q ->
      let sources, licenses =
        match (pod_view : Views.pod_view option) with
        | Some v -> v.allowed_sources, v.allowed_licenses
        | None -> None, None
      in
      let filters =
        List.filter_opt
          [ Option.map sources ~f:(fun v -> Search_exec.Source_ids v)
          ; Option.map licenses ~f:(fun v -> Search_exec.License_classes v)
          ; Option.map doc_types ~f:(fun v -> Search_exec.Doc_types v)
          ; Option.map entity_ids ~f:(fun v -> Search_exec.Entity_ids v)
          ]
      in
      let empty_filter =
        List.exists filters ~f:(function
          | Source_ids [] | License_classes [] | Doc_types [] | Entity_ids [] -> true
          | Source_ids _ | License_classes _ | Doc_types _ | Entity_ids _ -> false)
      in
      if empty_filter
      then Ok []
      else (
        let segments = Array.of_list t.segments in
        Search_exec.search t.segments q ~as_of ~filters ~top_k
        |> List.map ~f:(fun (seg_ord, i, score) ->
          let (d : doc) = (Search_exec.docs segments.(seg_ord)).(i) in
          let fragment =
            Search_text.python_strip (Search_exec.snippet t.segments q d.body)
          in
          { doc_id = d.doc_id
          ; entity_id = d.entity_id
          ; source_id = d.source_id
          ; doc_type = d.doc_type
          ; title = d.title
          ; known_at = Ts.to_iso d.known_at
          ; known_at_us = d.known_at
          ; score
          ; snippet =
              (if String.is_empty fragment
               then Search_text.python_prefix d.body snippet_limit
               else fragment)
          ; raw_hash = d.raw_hash
          ; license_class = d.license_class
          })
        |> Ok))
;;

let format_tag = "mmcatalog.search.v1"

let doc_to_json ~segment ~alive (d : doc) : Yojson.Safe.t =
  `Assoc
    [ "segment", `Int segment
    ; "alive", `Bool alive
    ; "doc_id", `String d.doc_id
    ; ( "entity_id"
      , match d.entity_id with
        | Some e -> `String e
        | None -> `Null )
    ; "source_id", `String d.source_id
    ; "doc_type", `String d.doc_type
    ; "title", `String d.title
    ; "body", `String d.body
    ; "known_at_us", `Int d.known_at
    ; "raw_hash", `String d.raw_hash
    ; "license_class", `String d.license_class
    ]
;;

let save t path =
  Out_channel.with_file path ~f:(fun oc ->
    Out_channel.output_line
      oc
      (Yojson.Safe.to_string (`Assoc [ "format", `String format_tag ]));
    List.iteri t.segments ~f:(fun segment seg ->
      let alive = Search_exec.alive seg in
      Array.iteri (Search_exec.docs seg) ~f:(fun i d ->
        Out_channel.output_line
          oc
          (Yojson.Safe.to_string (doc_to_json ~segment ~alive:alive.(i) d)))))
;;

let doc_of_json (json : Yojson.Safe.t) =
  match json with
  | `Assoc fields ->
    let str k =
      match List.Assoc.find fields k ~equal:String.equal with
      | Some (`String s) -> Ok s
      | Some _ | None -> Error (sprintf "missing string field %S" k)
    in
    let int k =
      match List.Assoc.find fields k ~equal:String.equal with
      | Some (`Int n) -> Ok n
      | Some _ | None -> Error (sprintf "missing integer field %S" k)
    in
    let open Result.Let_syntax in
    let%bind segment = int "segment" in
    let%bind alive =
      match List.Assoc.find fields "alive" ~equal:String.equal with
      | Some (`Bool b) -> Ok b
      | Some _ | None -> Error "missing boolean field \"alive\""
    in
    let%bind entity_id =
      match List.Assoc.find fields "entity_id" ~equal:String.equal with
      | Some (`String s) -> Ok (Some s)
      | Some `Null -> Ok None
      | Some _ | None -> Error "missing field \"entity_id\""
    in
    let%bind doc_id = str "doc_id" in
    let%bind source_id = str "source_id" in
    let%bind doc_type = str "doc_type" in
    let%bind title = str "title" in
    let%bind body = str "body" in
    let%bind known_at = int "known_at_us" in
    let%bind raw_hash = str "raw_hash" in
    let%map license_class = str "license_class" in
    ( segment
    , alive
    , { doc_id
      ; entity_id
      ; source_id
      ; doc_type
      ; title
      ; body
      ; known_at
      ; raw_hash
      ; license_class
      } )
  | _ -> Error "expected a JSON object"
;;

let load path =
  match In_channel.read_lines path with
  | exception Sys_error msg -> Error msg
  | [] -> Error "empty search index file"
  | header :: lines ->
    let parse line =
      match Yojson.Safe.from_string line with
      | json -> Ok json
      | exception Yojson.Json_error msg -> Error msg
    in
    let open Result.Let_syntax in
    let%bind header = parse header in
    let%bind () =
      if Yojson.Safe.equal header (`Assoc [ "format", `String format_tag ])
      then Ok ()
      else Error "not a search index file"
    in
    let%bind rows = Result.all (List.map lines ~f:(fun l -> parse l >>= doc_of_json)) in
    (* Rows are grouped by segment, numbered from 0 in order. *)
    let groups = List.group rows ~break:(fun (a, _, _) (b, _, _) -> a <> b) in
    let%map segments =
      Result.all
        (List.mapi groups ~f:(fun expected group ->
           match group with
           | (segment, _, _) :: _ when segment = expected ->
             let seg =
               Search_exec.segment_of_docs
                 (Array.of_list (List.map group ~f:(fun (_, _, d) -> d)))
             in
             List.iteri group ~f:(fun i (_, alive, _) ->
               (Search_exec.alive seg).(i) <- alive);
             Ok seg
           | _ -> Error "segments out of order"))
    in
    { segments }
;;

open Core

type stats =
  { records : int
  ; skipped : int
  ; observations : int
  ; documents : int
  }
[@@deriving sexp_of, equal]

let stats_to_json s =
  `Assoc
    [ "records", `Int s.records
    ; "skipped", `Int s.skipped
    ; "observations", `Int s.observations
    ; "documents", `Int s.documents
    ]
;;

let max_metrics = 32

let numeric_metrics payload =
  let found = Queue.create () in
  let rec walk node path =
    if Queue.length found < max_metrics
    then (
      let leaf v =
        if Float.is_finite v
        then Queue.enqueue found ((if String.is_empty path then "value" else path), v)
      in
      match node with
      | `Bool _ -> ()
      | `Int n -> leaf (Float.of_int n)
      | `Intlit s ->
        let v = Float.of_string s in
        if not (Float.is_finite v)
        then raise (Catalog.Rejected "int too large to convert to float");
        leaf v
      | `Float f -> leaf f
      | `Assoc kvs ->
        Pyfmt.dict_of_pairs kvs
        |> List.sort ~compare:(fun (a, _) (b, _) -> String.compare a b)
        |> List.iter ~f:(fun (k, v) ->
          walk v (if String.is_empty path then k else path ^ "." ^ k))
      | `List items when List.length items <= 8 ->
        List.iteri items ~f:(fun i item -> walk item (sprintf "%s[%d]" path i))
      | `List _ | `Null | `String _ -> ())
  in
  walk payload "";
  Queue.to_list found
;;

let parse_timestamp : Yojson.Safe.t -> Ts.t option = function
  | (`Int _ | `Intlit _ | `Float _) as v ->
    Option.bind (Pyval.float_of_value v) ~f:(fun f ->
      Pyval.fromtimestamp (if Float.(abs f > 1e11) then f /. 1000. else f))
  | `String s -> Result.ok (Ts.of_iso s)
  | _ -> None
;;

(* [urllib.parse.urlsplit(url)]: an https scheme and a non-empty hostname. *)
let valid_https url =
  match String.lsplit2 url ~on:':' with
  | Some (scheme, rest) when String.Caseless.equal scheme "https" ->
    (match String.chop_prefix rest ~prefix:"//" with
     | None -> false
     | Some rest ->
       let netloc =
         String.take_while rest ~f:(fun c ->
           not (Char.equal c '/' || Char.equal c '?' || Char.equal c '#'))
       in
       let hostport =
         match String.rsplit2 netloc ~on:'@' with
         | Some (_, h) -> h
         | None -> netloc
       in
       let host =
         if String.is_prefix hostport ~prefix:"["
         then
           String.take_while (String.drop_prefix hostport 1) ~f:(fun c ->
             not (Char.equal c ']'))
         else String.take_while hostport ~f:(fun c -> not (Char.equal c ':'))
       in
       not (String.is_empty host))
  | _ -> false
;;

let missing key = failwith (sprintf "KeyError: %s" (Pyfmt.str_repr key))

let key key v =
  match Pyval.get key v with
  | Some x -> x
  | None -> missing key
;;

(* [datalayer.feeds()]: the declared feeds by name, each URL validated. *)
let load_feeds path =
  let spec = Yojson.Safe.from_file path in
  let feeds = Yojson.Safe.Util.to_list (key "feeds" spec) in
  List.iter feeds ~f:(fun f ->
    let url =
      if Pyval.mem "discover" f then key "url" (key "discover" f) else key "url" f
    in
    if
      not
        (match url with
         | `String u -> valid_https u
         | _ -> false)
    then
      raise
        (Catalog.Rejected
           (sprintf
              "%s: invalid or non-HTTPS url %s"
              (Pyval.str (key "name" f))
              (Pyval.repr url))));
  Pyfmt.dict_of_pairs (List.map feeds ~f:(fun f -> Pyval.str (key "name" f), f))
;;

(* [ingest.live.read]: every parseable line of [<dir>/<prefix>-*.jsonl] in
   file order, universal newlines; torn lines are named on stderr. *)
let iter_live dir prefix ~f =
  let names =
    match Stdlib.Sys.readdir dir with
    | names -> Array.to_list names
    | exception Sys_error _ -> []
  in
  let wanted name =
    String.length name >= String.length prefix + 7
    && String.is_prefix name ~prefix:(prefix ^ "-")
    && String.is_suffix name ~suffix:".jsonl"
  in
  List.filter names ~f:wanted
  |> List.sort ~compare:String.compare
  |> List.iter ~f:(fun name ->
    let path = Pyval.path_str (dir ^ "/" ^ name) in
    let text = In_channel.read_all path in
    if Pyval.decode_replace text |> String.equal text |> not
    then failwith (sprintf "UnicodeDecodeError: %s is not UTF-8" path);
    let text =
      String.substr_replace_all text ~pattern:"\r\n" ~with_:"\n"
      |> String.tr ~target:'\r' ~replacement:'\n'
    in
    let lines = String.split text ~on:'\n' in
    let lines =
      if String.is_suffix text ~suffix:"\n" then List.drop_last_exn lines else lines
    in
    List.iteri lines ~f:(fun i line ->
      match Pyval.json_loads line with
      | Some item -> f item
      | None -> eprintf "torn record skipped: %s:%d\n%!" path (i + 1)))
;;

let daily_feeds = [ "boc-fx"; "bcb-selic" ]

type point =
  { metric : string
  ; value_num : float option
  ; unit_ : string option
  ; event_time : Ts.t
  }

let decode_daily ~feed ~known body =
  let date = String.prefix (Ts.to_iso known) 10 in
  let r = Proc.run "mmfabric" [ "daily"; feed; date ] ~stdin:body in
  if r.status = 2
  then None
  else if r.status <> 0
  then
    failwith
      (sprintf
         "Command '['mmfabric', 'daily', %s, %s]' returned non-zero exit status %d."
         (Pyfmt.str_repr feed)
         (Pyfmt.str_repr date)
         r.status)
  else (
    let points = Yojson.Safe.Util.to_list (Yojson.Safe.from_string r.stdout) in
    Some
      (List.map points ~f:(fun p ->
         { metric = Yojson.Safe.Util.to_string (key "metric" p)
         ; value_num = Pyval.float_of_value (key "value_num" p)
         ; unit_ = Option.bind (Pyval.get "unit" p) ~f:Yojson.Safe.Util.to_string_option
         ; event_time = Ts.of_iso_exn (Yojson.Safe.Util.to_string (key "event_time" p))
         })))
;;

let exists cat sql id =
  let _, rows = Duckdb.query (Catalog.db cat) sql [ Duckdb.Text id ] in
  rows
;;

let ms_int v =
  match v with
  | Some (`Int n) -> n > 100_000_000_000
  | _ -> false
;;

exception Skip

let guard ok = if not ok then raise Skip

let record_observation cat ~feed ~entity_id ~source_id ~known ~license ~digest ~raw_hash p
  =
  let oid =
    Ids.canonical_uuid
      [ "obs"
      ; entity_id
      ; source_id
      ; p.metric
      ; Ts.to_iso p.event_time
      ; Ts.to_iso known
      ; "1"
      ]
  in
  match
    exists
      cat
      "SELECT raw_hash FROM core.fact_observations WHERE obs_id = CAST(? AS UUID)"
      oid
  with
  | [| prior |] :: _ ->
    if not (Duckdb.equal_value prior (Duckdb.Text digest))
    then
      raise
        (Catalog.Rejected
           (sprintf
              "Conflicting poll evidence for %s at %s"
              feed
              (Pyval.datetime_str known)));
    false
  | _ ->
    ignore
      (Catalog.add_observation
         cat
         ~obs_id:oid
         ~entity_id
         ~source_id
         ~metric:p.metric
         ?value_num:p.value_num
         ?unit_:p.unit_
         ~event_time:p.event_time
         ~known_at:known
         ~license_class:license
         ~raw_hash
         ()
       : string);
    true
;;

(* One poll record, mirroring the Python loop body: [Skip] where it
   [continue]s with [skipped += 1]; [None] for a feed outside the filter. *)
let ingest_one ?feeds ?search_index ~configured ~license_class ~cas ~root cat item =
  let feed =
    match Pyval.get "feed" item with
    | Some (`String feed) when not (String.is_empty feed) -> feed
    | _ -> raise Skip
  in
  if not (Option.for_all feeds ~f:(fun l -> List.mem l feed ~equal:String.equal))
  then None
  else (
    let text_of k =
      match Pyval.get k item with
      | Some v when Pyval.truthy v -> Pyval.str v
      | _ -> ""
    in
    let digest = text_of "sha256" in
    let url = text_of "url" in
    (* Failed polls (including error bodies and partial responses) stay in
       the recorder log, never in the pod's evidence or document search. *)
    guard (Option.exists (Pyval.get "status" item) ~f:(fun s -> Pyval.equals_int s 200));
    guard
      (String.length digest = 64
       && String.for_all digest ~f:(fun c ->
         Char.is_digit c || Char.between c ~low:'a' ~high:'f'));
    let body =
      match Proc.gunzip (In_channel.read_all (sprintf "%s/raw/%s.gz" root digest)) with
      | Some body -> body
      | None | (exception Sys_error _) -> raise Skip
    in
    guard (String.equal (Cas_client.sha256_hex body) digest);
    guard
      (Option.for_all (Pyval.get "bytes" item) ~f:(fun b ->
         Pyval.equals_int b (String.length body)));
    let parse raw =
      match Option.bind raw ~f:parse_timestamp with
      | Some t -> t
      | None -> raise Skip
    in
    let recv = Pyval.get "recv" item in
    let known = parse recv in
    let event_ts = parse (Option.first_some (Pyval.get "sent" item) recv) in
    guard (known >= event_ts);
    let spec =
      List.Assoc.find
        configured
        ~equal:String.equal
        (Option.value (String.chop_suffix feed ~suffix:"/index") ~default:feed)
      |> Option.filter ~f:Pyval.truthy
    in
    let license =
      license_class
        (match spec with
         | Some s -> Pyval.str (key "source" s)
         | None -> feed)
    in
    let source_id = "datalayer." ^ feed in
    let text_body = Pyval.decode_replace body in
    let points =
      if List.mem daily_feeds feed ~equal:String.equal
      then (
        match spec with
        | Some s
          when String.equal url (Pyval.str (key "url" s))
               && ms_int (Pyval.get "sent" item)
               && ms_int recv ->
          (match decode_daily ~feed ~known body with
           | Some points -> points
           | None -> raise Skip)
        | _ -> raise Skip)
      else (
        match Pyval.json_loads text_body with
        | None -> []
        | Some parsed ->
          List.map (numeric_metrics parsed) ~f:(fun (metric, v) ->
            { metric; value_num = Some v; unit_ = None; event_time = event_ts }))
    in
    let rec_ = Cas_client.put cas body in
    Catalog.record_artifact cat ~source_id ~license_class:license ~ingested_at:known rec_;
    let url_pairs = Option.some_if (not (String.is_empty url)) [ "url", url ] in
    let entity_id =
      Catalog.upsert_entity
        cat
        ~entity_type:"DATA_FEED"
        ~canonical_name:feed
        ?external_ids:url_pairs
        ~updated_at:known
        ~source_id
        ~license_class:license
        ()
    in
    let status =
      { metric = "http_status"
      ; value_num = Some 200.
      ; unit_ = Some "CODE"
      ; event_time = event_ts
      }
    in
    let written =
      List.count (status :: points) ~f:(fun p ->
        record_observation
          cat
          ~feed
          ~entity_id
          ~source_id
          ~known
          ~license
          ~digest
          ~raw_hash:rec_.sha256
          p)
    in
    let doc_id =
      Ids.canonical_uuid
        [ "doc"
        ; source_id
        ; entity_id
        ; "datalayer_payload"
        ; Ts.to_iso event_ts
        ; Ts.to_iso known
        ; rec_.sha256
        ; "1"
        ]
    in
    let new_doc =
      List.is_empty
        (exists
           cat
           "SELECT 1 FROM core.fact_documents WHERE doc_id = CAST(? AS UUID)"
           doc_id)
    in
    if new_doc
    then (
      let body_excerpt = Pyval.take_codepoints 20_000 text_body in
      let title = sprintf "%s snapshot @ %s" feed (Ts.to_iso event_ts) in
      ignore
        (Catalog.add_document
           cat
           ~doc_id
           ~entity_id
           ~source_id
           ~doc_type:"datalayer_payload"
           ~title
           ~body_text:body_excerpt
           ?sections:url_pairs
           ~event_time:event_ts
           ~known_at:known
           ~license_class:license
           ~raw_hash:rec_.sha256
           ()
         : string);
      Option.iter search_index ~f:(fun idx ->
        Search.index_document
          idx
          { doc_id
          ; entity_id = Some entity_id
          ; source_id
          ; doc_type = "datalayer_payload"
          ; title
          ; body = body_excerpt
          ; known_at = known
          ; raw_hash = rec_.sha256
          ; license_class = license
          }));
    Some (written, new_doc))
;;

let ingest
      ?(prefix = "datalayer")
      ?feeds
      ?limit
      ?search_index
      ~feeds_path
      ~license_class
      ~cas
      cat
      live_dir
  =
  let root = Pyval.path_str live_dir in
  let configured = load_feeds feeds_path in
  let stats = ref { records = 0; skipped = 0; observations = 0; documents = 0 } in
  let exception Stop in
  let handle item =
    let s = !stats in
    if Option.exists limit ~f:(fun l -> s.records >= l) then raise Stop;
    match
      ingest_one ?feeds ?search_index ~configured ~license_class ~cas ~root cat item
    with
    | None -> ()
    | Some (written, new_doc) ->
      stats
      := { s with
           records = s.records + 1
         ; observations = s.observations + written
         ; documents = (s.documents + if new_doc then 1 else 0)
         }
    | exception Skip -> stats := { s with skipped = s.skipped + 1 }
  in
  (try iter_live root prefix ~f:handle with
   | Stop -> ());
  let s = !stats in
  if s.records = 0
  then
    raise
      (Catalog.Rejected
         (sprintf
            "No usable polls in %s/%s-*.jsonl (feeds=%s, skipped=%d)"
            root
            prefix
            (match feeds with
             | None -> "None"
             | Some l ->
               "[" ^ String.concat ~sep:", " (List.map l ~f:Pyfmt.str_repr) ^ "]")
            s.skipped));
  s
;;

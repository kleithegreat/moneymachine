open Core

exception Rejected of string
exception Not_visible of string

let reject fmt = ksprintf (fun msg -> raise (Rejected msg)) fmt

type revision_state =
  | Original
  | Restated
  | Retracted
[@@deriving sexp, compare, equal]

type polarity =
  | Obs
  | Fcst
  | Sched
[@@deriving sexp, compare, equal]

let revision_state_to_string = function
  | Original -> "ORIGINAL"
  | Restated -> "RESTATED"
  | Retracted -> "RETRACTED"
;;

let revision_state_of_string = function
  | "ORIGINAL" -> Original
  | "RESTATED" -> Restated
  | "RETRACTED" -> Retracted
  | other -> reject "invalid revision_state: %s" (Pyfmt.str_repr other)
;;

let polarity_to_string = function
  | Obs -> "OBS"
  | Fcst -> "FCST"
  | Sched -> "SCHED"
;;

let polarity_of_string = function
  | "OBS" -> Obs
  | "FCST" -> Fcst
  | "SCHED" -> Sched
  | other -> reject "invalid polarity: %s" (Pyfmt.str_repr other)
;;

type artifact =
  { sha256 : string
  ; uri : string
  ; byte_size : int
  ; compressed_size : int
  }

type observation =
  { obs_id : string
  ; entity_id : string
  ; source_id : string
  ; metric : string
  ; value_num : float option
  ; value_text : string option
  ; unit_ : string option
  ; event_time : Ts.t
  ; known_at : Ts.t
  ; revision_id : int
  ; revision_state : revision_state
  ; polarity : polarity
  ; quality_score : float
  ; license_class : string
  ; raw_hash : string
  }
[@@deriving sexp_of, equal]

type document =
  { doc_id : string
  ; entity_id : string option
  ; source_id : string
  ; doc_type : string
  ; title : string
  ; body_text : string
  ; sections_json : string
  ; event_time : Ts.t
  ; known_at : Ts.t
  ; revision_id : int
  ; revision_state : revision_state
  ; polarity : polarity
  ; quality_score : float
  ; license_class : string
  ; raw_hash : string
  }
[@@deriving sexp_of, equal]

type edge =
  { edge_id : string
  ; src_entity_id : string
  ; dst_entity_id : string
  ; rel_type : string
  ; valid_from : Ts.t
  ; valid_to : Ts.t option
  ; known_at : Ts.t
  ; confidence : float
  ; source_id : string
  ; license_class : string
  ; revision_id : int
  ; revision_state : revision_state
  ; raw_hash : string
  }
[@@deriving sexp_of, equal]

type expectation =
  { expectation_id : string
  ; entity_id : string
  ; source_id : string
  ; target_event : string
  ; horizon_end : Ts.t
  ; prob_or_value : float
  ; unit_ : string
  ; polarity : polarity
  ; known_at : Ts.t
  ; revision_id : int
  ; revision_state : revision_state
  ; quality_score : float
  ; license_class : string
  ; raw_hash : string
  }
[@@deriving sexp_of, equal]

type entity_info =
  { entity_type : string
  ; canonical_name : string
  ; aliases : string list
  ; external_ids : (string * string) list
  }
[@@deriving sexp_of, equal]

type asof_row =
  { left_event_time : Ts.t
  ; left_known_at : Ts.t
  ; left_value_num : float option
  ; left_value_text : string option
  ; right_event_time : Ts.t option
  ; right_known_at : Ts.t option
  ; right_value_num : float option
  ; right_value_text : string option
  }
[@@deriving sexp_of, equal]

type document_diff =
  { from_doc_id : string
  ; to_doc_id : string
  ; entity_id : string option
  ; source_id : string
  ; doc_type : string
  ; unified_diff : string
  ; added_lines : string list
  ; removed_lines : string list
  ; section_diffs : (string * (Yojson.Safe.t * Yojson.Safe.t)) list
  }

type audit =
  { passed : bool
  ; checked_at : Ts.t
  ; future_known_at_violations : int
  ; lookahead_obs_violations : int
  ; orphan_raw_hash_violations : int
  ; unverified_provenance : int
  ; resurrected_retractions : int
  ; out_of_bounds_scores : int
  ; counts : (string * int) list
  }
[@@deriving sexp_of, equal]

type t = { db : Duckdb.t }

let db t = t.db
let now () = Int63.to_int_exn (Time_ns.to_int63_ns_since_epoch (Time_ns.now ())) / 1000

(* SQL string literal, as Python's str.replace("'", "''") builds it. *)
let sql_quote s = String.substr_replace_all s ~pattern:"'" ~with_:"''"

let open_ ?ducklake_data_path ?(read_only = false) ?(path = ":memory:") () =
  if (not (String.equal path ":memory:")) && not read_only
  then Core_unix.mkdir_p (Filename.dirname path);
  let db = Duckdb.open_ ~read_only path in
  let t = { db } in
  (* Release the file lock now if initialization fails, not at finalization. *)
  try
    Duckdb.exec db "SET TimeZone = 'UTC';";
    Option.iter ducklake_data_path ~f:(fun data_path ->
      Core_unix.mkdir_p data_path;
      Duckdb.exec db "LOAD ducklake;";
      let meta = Filename.concat data_path "catalog.ducklake" in
      Duckdb.exec
        db
        (sprintf
           "ATTACH 'ducklake:%s' AS core_lake (DATA_PATH '%s', DATA_INLINING_ROW_LIMIT \
            100);"
           (sql_quote meta)
           (sql_quote data_path));
      Duckdb.exec db "USE core_lake;");
    if not read_only
    then (
      Duckdb.exec db Catalog_sql.schema;
      Duckdb.exec db Catalog_sql.macros;
      if Option.is_some ducklake_data_path
      then (
        Duckdb.exec
          db
          "ALTER TABLE core.fact_observations SET SORTED BY (entity_id, metric, \
           event_time, known_at);";
        Duckdb.exec
          db
          "ALTER TABLE core.fact_documents SET SORTED BY (entity_id, source_id, \
           event_time, known_at);";
        Duckdb.exec
          db
          "ALTER TABLE core.fact_expectations SET SORTED BY (entity_id, target_event, \
           known_at);"));
    t
  with
  | exn ->
    Duckdb.close db;
    raise exn
;;

let close t = Duckdb.close t.db

let with_catalog ?ducklake_data_path ?read_only ?path f =
  let t = open_ ?ducklake_data_path ?read_only ?path () in
  Exn.protect ~f:(fun () -> f t) ~finally:(fun () -> close t)
;;

(* Parameter and row helpers. *)

module P = struct
  let text s = Duckdb.Text s
  let opt f = Option.value_map ~default:Duckdb.Null ~f
  let ts t = Duckdb.Timestamp t
  let int i = Duckdb.Int i
  let float f = Duckdb.Float f
  let list l = opt (fun l -> Duckdb.Text_list l) l
end

module Row = struct
  type t =
    { names : string array
    ; cells : Duckdb.value array
    }

  let get r name =
    match Array.findi r.names ~f:(fun _ n -> String.equal n name) with
    | Some (i, _) -> r.cells.(i)
    | None -> failwithf "catalog: result has no column %s" name ()
  ;;

  let bad name v =
    failwithf !"catalog: column %s has unexpected value %{sexp:Duckdb.value}" name v ()
  ;;

  let text_opt r name =
    match get r name with
    | Duckdb.Null -> None
    | Text s | Uuid s -> Some s
    | v -> bad name v
  ;;

  let text r name =
    match text_opt r name with
    | Some s -> s
    | None -> bad name Null
  ;;

  let ts_opt r name =
    match get r name with
    | Duckdb.Null -> None
    | Timestamp t -> Some t
    | v -> bad name v
  ;;

  let ts r name =
    match ts_opt r name with
    | Some t -> t
    | None -> bad name Null
  ;;

  let float_opt r name =
    match get r name with
    | Duckdb.Null -> None
    | Float f -> Some f
    | Int i -> Some (Float.of_int i)
    | v -> bad name v
  ;;

  let float r name =
    match float_opt r name with
    | Some f -> f
    | None -> bad name Null
  ;;

  let int r name =
    match get r name with
    | Duckdb.Int i -> i
    | v -> bad name v
  ;;
end

let rows t sql params =
  let names, rows = Duckdb.query t.db sql params in
  List.map rows ~f:(fun cells -> { Row.names; cells })
;;

let scalar_count t ?(params = []) sql =
  match rows t sql params with
  | [ r ] when Array.length r.cells = 1 ->
    (match r.cells.(0) with
     | Int i -> i
     | v -> Row.bad "count" v)
  | _ -> 0
;;

let observation_of_row r : observation =
  { obs_id = Row.text r "obs_id"
  ; entity_id = Row.text r "entity_id"
  ; source_id = Row.text r "source_id"
  ; metric = Row.text r "metric"
  ; value_num = Row.float_opt r "value_num"
  ; value_text = Row.text_opt r "value_text"
  ; unit_ = Row.text_opt r "unit"
  ; event_time = Row.ts r "event_time"
  ; known_at = Row.ts r "known_at"
  ; revision_id = Row.int r "revision_id"
  ; revision_state = revision_state_of_string (Row.text r "revision_state")
  ; polarity = polarity_of_string (Row.text r "polarity")
  ; quality_score = Row.float r "quality_score"
  ; license_class = Row.text r "license_class"
  ; raw_hash = Row.text r "raw_hash"
  }
;;

let document_of_row r : document =
  { doc_id = Row.text r "doc_id"
  ; entity_id = Row.text_opt r "entity_id"
  ; source_id = Row.text r "source_id"
  ; doc_type = Row.text r "doc_type"
  ; title = Row.text r "title"
  ; body_text = Row.text r "body_text"
  ; sections_json = Row.text r "sections_json"
  ; event_time = Row.ts r "event_time"
  ; known_at = Row.ts r "known_at"
  ; revision_id = Row.int r "revision_id"
  ; revision_state = revision_state_of_string (Row.text r "revision_state")
  ; polarity = polarity_of_string (Row.text r "polarity")
  ; quality_score = Row.float r "quality_score"
  ; license_class = Row.text r "license_class"
  ; raw_hash = Row.text r "raw_hash"
  }
;;

let edge_of_row r : edge =
  { edge_id = Row.text r "edge_id"
  ; src_entity_id = Row.text r "src_entity_id"
  ; dst_entity_id = Row.text r "dst_entity_id"
  ; rel_type = Row.text r "rel_type"
  ; valid_from = Row.ts r "valid_from"
  ; valid_to = Row.ts_opt r "valid_to"
  ; known_at = Row.ts r "known_at"
  ; confidence = Row.float r "confidence"
  ; source_id = Row.text r "source_id"
  ; license_class = Row.text r "license_class"
  ; revision_id = Row.int r "revision_id"
  ; revision_state = revision_state_of_string (Row.text r "revision_state")
  ; raw_hash = Row.text r "raw_hash"
  }
;;

let expectation_of_row r : expectation =
  { expectation_id = Row.text r "expectation_id"
  ; entity_id = Row.text r "entity_id"
  ; source_id = Row.text r "source_id"
  ; target_event = Row.text r "target_event"
  ; horizon_end = Row.ts r "horizon_end"
  ; prob_or_value = Row.float r "prob_or_value"
  ; unit_ = Row.text r "unit"
  ; polarity = polarity_of_string (Row.text r "polarity")
  ; known_at = Row.ts r "known_at"
  ; revision_id = Row.int r "revision_id"
  ; revision_state = revision_state_of_string (Row.text r "revision_state")
  ; quality_score = Row.float r "quality_score"
  ; license_class = Row.text r "license_class"
  ; raw_hash = Row.text r "raw_hash"
  }
;;

(* Validation, with the Python messages. *)

let validate_unit_interval name v =
  if (not (Float.is_finite v)) || Float.( < ) v 0.0 || Float.( > ) v 1.0
  then reject "%s must be finite in [0.0, 1.0], got %s" name (Pyfmt.float_repr v);
  v
;;

let validate_causal_times ~event_time ~known_at ~polarity ~max_known_at =
  if equal_polarity polarity Obs && known_at < event_time
  then
    reject
      "causal violation for OBS: known_at %s < event_time %s"
      (Ts.to_iso known_at)
      (Ts.to_iso event_time);
  Option.iter max_known_at ~f:(fun m ->
    if known_at > m
    then
      reject
        "future known_at rejected: %s > max_known_at %s"
        (Ts.to_iso known_at)
        (Ts.to_iso m))
;;

let pod_filters (pod_view : Views.pod_view option) =
  match pod_view with
  | None -> None, None, 0.0
  | Some v -> v.allowed_sources, v.allowed_licenses, v.min_quality
;;

(* Writes. *)

let record_artifact t ?(license_class = "PERSONAL_RESEARCH") ?ingested_at ~source_id a =
  let ts = Option.value_or_thunk ingested_at ~default:now in
  ignore
    (rows
       t
       {|
            INSERT OR IGNORE INTO core.raw_artifacts (
                raw_hash, source_id, uri, byte_size, compressed_size, ingested_at, license_class
            ) VALUES (?, ?, ?, ?, ?, ?, ?)
            |}
       [ P.text a.sha256
       ; P.text source_id
       ; P.text a.uri
       ; P.int a.byte_size
       ; P.int a.compressed_size
       ; P.ts ts
       ; P.text license_class
       ]
     : Row.t list);
  ignore
    (rows
       t
       "INSERT OR IGNORE INTO core.artifact_receipts VALUES (?, ?, ?, ?)"
       [ P.text a.sha256; P.text source_id; P.text license_class; P.ts ts ]
     : Row.t list)
;;

let json_strings name json =
  match json with
  | `List items ->
    List.map items ~f:(function
      | `String s -> s
      | _ -> failwithf "catalog: %s holds a non-string alias" name ())
  | _ -> failwithf "catalog: %s is not a JSON list" name ()
;;

let json_string_pairs name json =
  match json with
  | `Assoc pairs ->
    List.map pairs ~f:(function
      | k, `String v -> k, v
      | k, _ -> failwithf "catalog: %s.%s is not a string" name k ())
  | _ -> failwithf "catalog: %s is not a JSON object" name ()
;;

let append_new acc items =
  List.fold items ~init:acc ~f:(fun acc a ->
    if String.is_empty a || List.mem acc a ~equal:String.equal then acc else acc @ [ a ])
;;

let dict_update base updates = Pyfmt.dict_of_pairs (base @ updates)

let upsert_entity
      t
      ?entity_id
      ?(aliases = [])
      ?(external_ids = [])
      ?updated_at
      ?source_id
      ?license_class
      ~entity_type
      ~canonical_name
      ()
  =
  let eid =
    match entity_id with
    | Some e when not (String.is_empty e) -> e
    | _ -> Ids.canonical_uuid [ "entity"; entity_type; canonical_name ]
  in
  let ts = Option.value_or_thunk updated_at ~default:now in
  let external_ids = Pyfmt.dict_of_pairs external_ids in
  let aliases_json = Pyfmt.json_string_list aliases in
  let ext_json = Pyfmt.json_string_dict ~sort_keys:true external_ids in
  let uid =
    Ids.canonical_uuid
      [ "metadata"
      ; eid
      ; Ts.to_iso ts
      ; Option.value source_id ~default:""
      ; Option.value license_class ~default:""
      ; entity_type
      ; canonical_name
      ; aliases_json
      ; ext_json
      ]
  in
  ignore
    (rows
       t
       "INSERT OR IGNORE INTO core.entity_updates VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)"
       [ P.text uid
       ; P.text eid
       ; P.ts ts
       ; P.opt P.text source_id
       ; P.opt P.text license_class
       ; P.text entity_type
       ; P.text canonical_name
       ; P.text aliases_json
       ; P.text ext_json
       ]
     : Row.t list);
  let existing =
    rows
      t
      "SELECT aliases_json, external_ids_json, created_at FROM core.dim_entity WHERE \
       entity_id = CAST(? AS UUID)"
      [ P.text eid ]
  in
  let merged_aliases, merged_ext, created_at =
    match existing with
    | r :: _ ->
      ( json_strings "aliases_json" (Yojson.Safe.from_string (Row.text r "aliases_json"))
      , json_string_pairs
          "external_ids_json"
          (Yojson.Safe.from_string (Row.text r "external_ids_json"))
      , Row.ts r "created_at" )
    | [] -> [], [], ts
  in
  let merged_aliases = append_new merged_aliases aliases in
  let merged_ext = dict_update merged_ext external_ids in
  ignore
    (rows
       t
       {|
            INSERT OR REPLACE INTO core.dim_entity (
                entity_id, entity_type, canonical_name, aliases_json, external_ids_json, created_at, updated_at
            ) VALUES (CAST(? AS UUID), ?, ?, CAST(? AS JSON), CAST(? AS JSON), ?, ?)
            |}
       [ P.text eid
       ; P.text entity_type
       ; P.text canonical_name
       ; P.text (Pyfmt.json_string_list merged_aliases)
       ; P.text (Pyfmt.json_string_dict merged_ext)
       ; P.ts created_at
       ; P.ts ts
       ]
     : Row.t list);
  eid
;;

let pit_entities t ~as_of (pod_view : Views.pod_view) =
  let sources, licenses, _ = pod_filters (Some pod_view) in
  let rs =
    rows
      t
      {|
            SELECT entity_id, entity_type, canonical_name, aliases_json, external_ids_json
            FROM core.entity_updates
            WHERE known_at <= ?
              AND (? IS NULL OR list_contains(CAST(? AS VARCHAR[]), source_id))
              AND (? IS NULL OR list_contains(CAST(? AS VARCHAR[]), license_class))
            ORDER BY known_at, update_id
            |}
      [ P.ts as_of; P.list sources; P.list sources; P.list licenses; P.list licenses ]
  in
  let order = Queue.create () in
  let table = Hashtbl.create (module String) in
  List.iter rs ~f:(fun r ->
    let eid = Row.text r "entity_id" in
    let aliases =
      json_strings "aliases_json" (Yojson.Safe.from_string (Row.text r "aliases_json"))
    in
    let ext =
      json_string_pairs
        "external_ids_json"
        (Yojson.Safe.from_string (Row.text r "external_ids_json"))
    in
    let prev =
      match Hashtbl.find table eid with
      | Some info -> info
      | None ->
        Queue.enqueue order eid;
        { entity_type = ""; canonical_name = ""; aliases = []; external_ids = [] }
    in
    Hashtbl.set
      table
      ~key:eid
      ~data:
        { entity_type = Row.text r "entity_type"
        ; canonical_name = Row.text r "canonical_name"
        ; aliases = append_new prev.aliases aliases
        ; external_ids = dict_update prev.external_ids ext
        });
  Queue.to_list order |> List.map ~f:(fun eid -> eid, Hashtbl.find_exn table eid)
;;

let resolve_entity_aliases ?entity_ids t =
  let rs =
    match entity_ids with
    | Some [] -> []
    | None ->
      rows
        t
        "SELECT entity_id, canonical_name, aliases_json, external_ids_json FROM \
         core.dim_entity"
        []
    | Some ids ->
      rows
        t
        {|
                SELECT entity_id, canonical_name, aliases_json, external_ids_json
                FROM core.dim_entity
                WHERE list_contains(CAST(? AS VARCHAR[]), CAST(entity_id AS VARCHAR))
                |}
        [ P.list (Some ids) ]
  in
  List.map rs ~f:(fun r ->
    (* Python skips non-string items here rather than failing. *)
    let strings = function
      | `List items ->
        List.filter_map items ~f:(function
          | `String s -> Some s
          | _ -> None)
      | `Assoc pairs ->
        List.filter_map pairs ~f:(function
          | _, `String s -> Some s
          | _ -> None)
      | _ -> []
    in
    let aliases = strings (Yojson.Safe.from_string (Row.text r "aliases_json")) in
    let ext = strings (Yojson.Safe.from_string (Row.text r "external_ids_json")) in
    Row.text r "entity_id", append_new [ Row.text r "canonical_name" ] (aliases @ ext))
;;

let add_edge
      t
      ?valid_to
      ?(confidence = 1.0)
      ?(license_class = "PERSONAL_RESEARCH")
      ?(revision_id = 1)
      ?(revision_state = Original)
      ?edge_id
      ?max_known_at
      ~src_entity_id
      ~dst_entity_id
      ~rel_type
      ~valid_from
      ~known_at
      ~raw_hash
      ~source_id
      ()
  =
  let conf = validate_unit_interval "confidence" confidence in
  Option.iter valid_to ~f:(fun vt ->
    if vt < valid_from
    then reject "valid_to %s precedes valid_from %s" (Ts.to_iso vt) (Ts.to_iso valid_from));
  Option.iter max_known_at ~f:(fun m ->
    if known_at > m then reject "future known_at rejected: %s" (Ts.to_iso known_at));
  let eid =
    match edge_id with
    | Some e when not (String.is_empty e) -> e
    | _ ->
      Ids.canonical_uuid
        [ "edge"
        ; src_entity_id
        ; dst_entity_id
        ; rel_type
        ; Ts.to_iso valid_from
        ; Ts.to_iso known_at
        ; Int.to_string revision_id
        ]
  in
  ignore
    (rows
       t
       {|
            INSERT INTO core.rel_entity_edge (
                edge_id, src_entity_id, dst_entity_id, rel_type, valid_from, valid_to, known_at,
                confidence, source_id, license_class, revision_id, revision_state, raw_hash
            ) VALUES (
                CAST(? AS UUID), CAST(? AS UUID), CAST(? AS UUID), ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
            )
            |}
       [ P.text eid
       ; P.text src_entity_id
       ; P.text dst_entity_id
       ; P.text rel_type
       ; P.ts valid_from
       ; P.opt P.ts valid_to
       ; P.ts known_at
       ; P.float conf
       ; P.text source_id
       ; P.text license_class
       ; P.int revision_id
       ; P.text (revision_state_to_string revision_state)
       ; P.text raw_hash
       ]
     : Row.t list);
  eid
;;

let add_observation
      t
      ?value_num
      ?value_text
      ?unit_
      ?(revision_id = 1)
      ?(revision_state = Original)
      ?(polarity = Obs)
      ?(quality_score = 1.0)
      ?(license_class = "PERSONAL_RESEARCH")
      ?obs_id
      ?max_known_at
      ~entity_id
      ~source_id
      ~metric
      ~event_time
      ~known_at
      ~raw_hash
      ()
  =
  let q = validate_unit_interval "quality_score" quality_score in
  Option.iter value_num ~f:(fun v ->
    if not (Float.is_finite v)
    then reject "value_num must be finite, got %s" (Pyfmt.float_repr v));
  validate_causal_times ~event_time ~known_at ~polarity ~max_known_at;
  (* Observation ids keep the "obs" prefix; forecasts and schedules use their polarity. *)
  let oid =
    match obs_id with
    | Some o when not (String.is_empty o) -> o
    | _ ->
      Ids.canonical_uuid
        [ (match polarity with
           | Obs -> "obs"
           | Fcst | Sched -> polarity_to_string polarity)
        ; entity_id
        ; source_id
        ; metric
        ; Ts.to_iso event_time
        ; Ts.to_iso known_at
        ; Int.to_string revision_id
        ]
  in
  ignore
    (rows
       t
       {|
            INSERT INTO core.fact_observations (
                obs_id, entity_id, source_id, metric, value_num, value_text, unit,
                event_time, known_at, revision_id, revision_state, polarity,
                quality_score, license_class, raw_hash
            ) VALUES (
                CAST(? AS UUID), CAST(? AS UUID), ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
            )
            |}
       [ P.text oid
       ; P.text entity_id
       ; P.text source_id
       ; P.text metric
       ; P.opt P.float value_num
       ; P.opt P.text value_text
       ; P.opt P.text unit_
       ; P.ts event_time
       ; P.ts known_at
       ; P.int revision_id
       ; P.text (revision_state_to_string revision_state)
       ; P.text (polarity_to_string polarity)
       ; P.float q
       ; P.text license_class
       ; P.text raw_hash
       ]
     : Row.t list);
  oid
;;

let add_document
      t
      ?entity_id
      ?(sections = [])
      ?(revision_id = 1)
      ?(revision_state = Original)
      ?(polarity = Obs)
      ?(quality_score = 1.0)
      ?(license_class = "PERSONAL_RESEARCH")
      ?doc_id
      ?max_known_at
      ~source_id
      ~doc_type
      ~title
      ~body_text
      ~event_time
      ~known_at
      ~raw_hash
      ()
  =
  let q = validate_unit_interval "quality_score" quality_score in
  validate_causal_times ~event_time ~known_at ~polarity ~max_known_at;
  let did =
    match doc_id with
    | Some d when not (String.is_empty d) -> d
    | _ ->
      Ids.canonical_uuid
        [ "doc"
        ; source_id
        ; (match entity_id with
           | Some e when not (String.is_empty e) -> e
           | _ -> "*")
        ; doc_type
        ; Ts.to_iso event_time
        ; Ts.to_iso known_at
        ; raw_hash
        ; Int.to_string revision_id
        ]
  in
  ignore
    (rows
       t
       {|
            INSERT INTO core.fact_documents (
                doc_id, entity_id, source_id, doc_type, title, body_text, sections_json,
                event_time, known_at, revision_id, revision_state, polarity,
                quality_score, license_class, raw_hash
            ) VALUES (
                CAST(? AS UUID), CAST(? AS UUID), ?, ?, ?, ?, CAST(? AS JSON),
                ?, ?, ?, ?, ?, ?, ?, ?
            )
            |}
       [ P.text did
       ; P.opt P.text entity_id
       ; P.text source_id
       ; P.text doc_type
       ; P.text title
       ; P.text body_text
       ; P.text (Pyfmt.json_string_dict (Pyfmt.dict_of_pairs sections))
       ; P.ts event_time
       ; P.ts known_at
       ; P.int revision_id
       ; P.text (revision_state_to_string revision_state)
       ; P.text (polarity_to_string polarity)
       ; P.float q
       ; P.text license_class
       ; P.text raw_hash
       ]
     : Row.t list);
  did
;;

let add_expectation
      t
      ?(unit_ = "PROBABILITY")
      ?(polarity = Fcst)
      ?(revision_id = 1)
      ?(revision_state = Original)
      ?(quality_score = 1.0)
      ?(license_class = "PERSONAL_RESEARCH")
      ?expectation_id
      ?max_known_at
      ~entity_id
      ~source_id
      ~target_event
      ~horizon_end
      ~prob_or_value
      ~known_at
      ~raw_hash
      ()
  =
  let q = validate_unit_interval "quality_score" quality_score in
  if not (Float.is_finite prob_or_value)
  then reject "prob_or_value must be finite, got %s" (Pyfmt.float_repr prob_or_value);
  Option.iter max_known_at ~f:(fun m ->
    if known_at > m then reject "future known_at rejected: %s" (Ts.to_iso known_at));
  let xid =
    match expectation_id with
    | Some x when not (String.is_empty x) -> x
    | _ ->
      Ids.canonical_uuid
        [ "exp"
        ; entity_id
        ; source_id
        ; target_event
        ; Ts.to_iso horizon_end
        ; Ts.to_iso known_at
        ; Int.to_string revision_id
        ]
  in
  ignore
    (rows
       t
       {|
            INSERT INTO core.fact_expectations (
                expectation_id, entity_id, source_id, target_event, horizon_end,
                prob_or_value, unit, polarity, known_at, revision_id,
                revision_state, quality_score, license_class, raw_hash
            ) VALUES (
                CAST(? AS UUID), CAST(? AS UUID), ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
            )
            |}
       [ P.text xid
       ; P.text entity_id
       ; P.text source_id
       ; P.text target_event
       ; P.ts horizon_end
       ; P.float prob_or_value
       ; P.text unit_
       ; P.text (polarity_to_string polarity)
       ; P.ts known_at
       ; P.int revision_id
       ; P.text (revision_state_to_string revision_state)
       ; P.float q
       ; P.text license_class
       ; P.text raw_hash
       ]
     : Row.t list);
  xid
;;

(* Reads. Optional filters append clauses and parameters in the Python order. *)

let filters init =
  let clauses = Queue.of_list init in
  let params = Queue.create () in
  let add clause ps =
    Queue.enqueue clauses clause;
    List.iter ps ~f:(Queue.enqueue params)
  in
  clauses, params, add
;;

let joined clauses = String.concat ~sep:" AND " (Queue.to_list clauses)

let pit_latest
      ?pod_view
      ?entity_id
      ?metric
      ?(polarity = Some Obs)
      ?(include_fcst = false)
      ?bar_span_ms
      ?max_lag_ms
      t
      ~as_of
  =
  let sources, licenses, min_q = pod_filters pod_view in
  let effective_polarity = if include_fcst then None else polarity in
  let cutoff = ref "CAST(? AS TIMESTAMPTZ)" in
  let head = Queue.of_list [ P.ts as_of ] in
  Option.iter bar_span_ms ~f:(fun span ->
    if span <= 0 || Option.is_some max_lag_ms
    then reject "choose a positive bar span or an event lag, not both";
    cutoff
    := sprintf
         {|least(%s,
                time_bucket(to_milliseconds(?), event_time, TIMESTAMPTZ '1970-01-01 00:00:00+00')
                + to_milliseconds(?))|}
         !cutoff;
    Queue.enqueue head (P.int span);
    Queue.enqueue head (P.int span));
  Option.iter max_lag_ms ~f:(fun lag ->
    if lag < 0 then reject "max_lag_ms must be nonnegative";
    cutoff := sprintf "least(%s, event_time + to_milliseconds(?))" !cutoff;
    Queue.enqueue head (P.int lag));
  let clauses, params, add = filters [ "1 = 1" ] in
  Option.iter entity_id ~f:(fun e -> add "entity_id = CAST(? AS UUID)" [ P.text e ]);
  Option.iter metric ~f:(fun m -> add "metric = ?" [ P.text m ]);
  let sql =
    sprintf
      {|
            SELECT *
            FROM core.pit_latest(
                %s,
                CAST(? AS VARCHAR[]),
                CAST(? AS VARCHAR[]),
                ?,
                CAST(? AS VARCHAR)
            )
            WHERE %s
            ORDER BY entity_id, metric, event_time, source_id, polarity
        |}
      !cutoff
      (joined clauses)
  in
  rows
    t
    sql
    (Queue.to_list head
     @ [ P.list sources
       ; P.list licenses
       ; P.float min_q
       ; P.opt (fun p -> P.text (polarity_to_string p)) effective_polarity
       ]
     @ Queue.to_list params)
  |> List.map ~f:observation_of_row
;;

let pit_edges ?valid_at ?pod_view ?src_entity_id ?dst_entity_id ?rel_type t ~as_of =
  let valid_ts = Option.value valid_at ~default:as_of in
  let sources, licenses, _ = pod_filters pod_view in
  let min_conf =
    Option.value_map pod_view ~default:0.0 ~f:(fun (v : Views.pod_view) ->
      v.min_confidence)
  in
  let clauses, params, add = filters [ "1 = 1" ] in
  Option.iter src_entity_id ~f:(fun e ->
    add "src_entity_id = CAST(? AS UUID)" [ P.text e ]);
  Option.iter dst_entity_id ~f:(fun e ->
    add "dst_entity_id = CAST(? AS UUID)" [ P.text e ]);
  Option.iter rel_type ~f:(fun r -> add "rel_type = ?" [ P.text r ]);
  let sql =
    sprintf
      {|
            SELECT *
            FROM core.pit_edges(
                CAST(? AS TIMESTAMPTZ),
                CAST(? AS TIMESTAMPTZ),
                CAST(? AS VARCHAR[]),
                CAST(? AS VARCHAR[]),
                ?
            )
            WHERE %s
            ORDER BY src_entity_id, dst_entity_id, rel_type
        |}
      (joined clauses)
  in
  rows
    t
    sql
    ([ P.ts as_of; P.ts valid_ts; P.list sources; P.list licenses; P.float min_conf ]
     @ Queue.to_list params)
  |> List.map ~f:edge_of_row
;;

let pit_expectations ?pod_view ?entity_id ?target_event t ~as_of =
  let sources, licenses, min_q = pod_filters pod_view in
  let clauses, params, add = filters [ "1 = 1" ] in
  Option.iter entity_id ~f:(fun e -> add "entity_id = CAST(? AS UUID)" [ P.text e ]);
  Option.iter target_event ~f:(fun e -> add "target_event = ?" [ P.text e ]);
  let sql =
    sprintf
      {|
            SELECT *
            FROM core.pit_expectations(
                CAST(? AS TIMESTAMPTZ),
                CAST(? AS VARCHAR[]),
                CAST(? AS VARCHAR[]),
                ?
            )
            WHERE %s
            ORDER BY entity_id, target_event, horizon_end
        |}
      (joined clauses)
  in
  rows
    t
    sql
    ([ P.ts as_of; P.list sources; P.list licenses; P.float min_q ] @ Queue.to_list params)
  |> List.map ~f:expectation_of_row
;;

let revision_diff_observations
      ?source_id
      ?event_time
      ?as_of
      ?pod_view
      t
      ~entity_id
      ~metric
  =
  let sources, licenses, min_q = pod_filters pod_view in
  let clauses, params, add = filters [] in
  add "entity_id = CAST(? AS UUID)" [ P.text entity_id ];
  add "metric = ?" [ P.text metric ];
  add "quality_score >= ?" [ P.float min_q ];
  Option.iter source_id ~f:(fun s -> add "source_id = ?" [ P.text s ]);
  Option.iter event_time ~f:(fun e -> add "event_time = ?" [ P.ts e ]);
  Option.iter as_of ~f:(fun a -> add "known_at <= ?" [ P.ts a ]);
  Option.iter sources ~f:(fun s ->
    add "list_contains(CAST(? AS VARCHAR[]), source_id)" [ P.list (Some s) ]);
  Option.iter licenses ~f:(fun l ->
    add "list_contains(CAST(? AS VARCHAR[]), license_class)" [ P.list (Some l) ]);
  let sql =
    sprintf
      {|
                SELECT *
                FROM core.fact_observations
                WHERE %s
                ORDER BY event_time, known_at, revision_id, obs_id
                |}
      (joined clauses)
  in
  let last = Hashtbl.Poly.create () in
  rows t sql (Queue.to_list params)
  |> List.map ~f:(fun r ->
    let o = observation_of_row r in
    let key = o.source_id, o.event_time, o.polarity in
    let delta =
      match o.value_num, Hashtbl.find last key with
      | Some curr, Some prev -> Some (curr -. prev)
      | _ -> None
    in
    (match o.revision_state, o.value_num with
     | Retracted, _ -> Hashtbl.remove last key
     | _, Some v -> Hashtbl.set last ~key ~data:v
     | _, None -> ());
    o, delta)
;;

let pit_documents ?as_of ?pod_view t =
  let sources, licenses, min_q = pod_filters pod_view in
  rows
    t
    {|
            SELECT *
            FROM core.pit_documents(?, ?, ?, ?)
            ORDER BY known_at, doc_id
            |}
    [ P.opt P.ts as_of; P.list sources; P.list licenses; P.float min_q ]
  |> List.map ~f:document_of_row
;;

let fetch_document_by_id t doc_id as_of pod_view =
  let sources, licenses, min_q = pod_filters pod_view in
  match
    rows
      t
      "SELECT * FROM core.pit_documents(?, ?, ?, ?) WHERE doc_id = CAST(? AS UUID)"
      [ P.opt P.ts as_of; P.list sources; P.list licenses; P.float min_q; P.text doc_id ]
  with
  | r :: _ -> document_of_row r
  | [] ->
    raise (Not_visible (sprintf "document not visible at requested as_of: %s" doc_id))
;;

let fetch_latest_doc_at t ~as_of ~source_id ~entity_id ~doc_type ~pod_view =
  let sources, licenses, min_q = pod_filters pod_view in
  let clauses, params, add = filters [ "1 = 1" ] in
  Option.iter source_id ~f:(fun s -> add "source_id = ?" [ P.text s ]);
  Option.iter entity_id ~f:(fun e -> add "entity_id = CAST(? AS UUID)" [ P.text e ]);
  Option.iter doc_type ~f:(fun d -> add "doc_type = ?" [ P.text d ]);
  let sql =
    sprintf
      {|
                SELECT *
                FROM core.pit_documents(?, ?, ?, ?)
                WHERE %s
                ORDER BY known_at DESC, event_time DESC, revision_id DESC, doc_id DESC
                LIMIT 1
                |}
      (joined clauses)
  in
  match
    rows
      t
      sql
      ([ P.ts as_of; P.list sources; P.list licenses; P.float min_q ]
       @ Queue.to_list params)
  with
  | r :: _ -> document_of_row r
  | [] ->
    raise (Not_visible (sprintf "no visible document found at %s" (Ts.to_iso as_of)))
;;

(* Python compares json.loads values: 1 == 1.0, and dict equality ignores key order. *)
let rec py_json_equal (a : Yojson.Safe.t) (b : Yojson.Safe.t) =
  match a, b with
  | `Int x, `Float y | `Float y, `Int x -> Float.equal (Float.of_int x) y
  | `Bool x, `Int y | `Int y, `Bool x -> y = Bool.to_int x
  | `List xs, `List ys ->
    List.length xs = List.length ys && List.for_all2_exn xs ys ~f:py_json_equal
  | `Assoc xs, `Assoc ys ->
    let xs = Pyfmt.dict_of_pairs xs
    and ys = Pyfmt.dict_of_pairs ys in
    List.length xs = List.length ys
    && List.for_all xs ~f:(fun (k, v) ->
      match List.Assoc.find ys k ~equal:String.equal with
      | Some w -> py_json_equal v w
      | None -> false)
  | _ -> Yojson.Safe.equal a b
;;

let sections_of (d : document) =
  match Yojson.Safe.from_string d.sections_json with
  | `Assoc pairs -> Pyfmt.dict_of_pairs pairs
  | _ -> failwithf "catalog: sections_json of %s is not an object" d.doc_id ()
;;

let diff_document_versions
      ?doc_ids
      ?source_id
      ?entity_id
      ?doc_type
      ?t_prev
      ?t_curr
      ?as_of
      ?pod_view
      t
  =
  let doc_a, doc_b =
    match doc_ids, t_prev, t_curr with
    | Some [ a; b ], _, _ ->
      let a = fetch_document_by_id t a as_of pod_view in
      a, fetch_document_by_id t b as_of pod_view
    | Some _, _, _ -> reject "doc_ids must contain exactly 2 document IDs"
    | None, Some prev, Some curr ->
      Option.iter as_of ~f:(fun a ->
        if prev > a || curr > a then reject "t_prev and t_curr cannot exceed as_of");
      let fetch at =
        fetch_latest_doc_at t ~as_of:at ~source_id ~entity_id ~doc_type ~pod_view
      in
      let a = fetch prev in
      a, fetch curr
    | None, _, _ ->
      reject "provide either doc_ids=[old_id, new_id] or both t_prev and t_curr"
  in
  let label (d : document) = sprintf "%s@%s" d.doc_id (Ts.to_iso d.known_at) in
  let diff_lines =
    Pydiff.unified_diff
      ~fromfile:(label doc_a)
      ~tofile:(label doc_b)
      ~lineterm:""
      (Pydiff.splitlines doc_a.body_text)
      (Pydiff.splitlines doc_b.body_text)
  in
  let marked c skip =
    List.filter_map diff_lines ~f:(fun line ->
      if String.is_prefix line ~prefix:c && not (String.is_prefix line ~prefix:skip)
      then Some (String.drop_prefix line 1)
      else None)
  in
  let sec_a = sections_of doc_a
  and sec_b = sections_of doc_b in
  let get secs k =
    Option.value (List.Assoc.find secs k ~equal:String.equal) ~default:`Null
  in
  let keys =
    List.dedup_and_sort (List.map (sec_a @ sec_b) ~f:fst) ~compare:String.compare
  in
  let section_diffs =
    List.filter_map keys ~f:(fun k ->
      let old_v = get sec_a k
      and new_v = get sec_b k in
      if py_json_equal old_v new_v then None else Some (k, (old_v, new_v)))
  in
  { from_doc_id = doc_a.doc_id
  ; to_doc_id = doc_b.doc_id
  ; entity_id = doc_b.entity_id
  ; source_id = doc_b.source_id
  ; doc_type = doc_b.doc_type
  ; unified_diff = String.concat ~sep:"\n" diff_lines
  ; added_lines = marked "+" "+++"
  ; removed_lines = marked "-" "---"
  ; section_diffs
  }
;;

let bitemporal_asof_join
      ?tolerance_seconds
      ?start_time
      ?end_time
      ?pod_view
      t
      ~left_entity_id
      ~left_source_id
      ~left_metric
      ~right_entity_id
      ~right_source_id
      ~right_metric
      ~as_of
  =
  let sources, licenses, min_q = pod_filters pod_view in
  let left_clauses, left_params, add =
    filters [ "entity_id = CAST(? AS UUID)"; "source_id = ?"; "metric = ?" ]
  in
  Option.iter start_time ~f:(fun s -> add "event_time >= ?" [ P.ts s ]);
  Option.iter end_time ~f:(fun e -> add "event_time <= ?" [ P.ts e ]);
  let tolerance_clause, tolerance_params =
    match tolerance_seconds with
    | None -> "", []
    | Some s ->
      ( "AND (r.event_time IS NULL OR EXTRACT(EPOCH FROM (l.event_time - r.event_time)) \
         <= ?)"
      , [ P.float s ] )
  in
  let sql =
    sprintf
      {|
            WITH left_pit AS (
                SELECT *
                FROM core.pit_latest(
                    CAST(? AS TIMESTAMPTZ),
                    CAST(? AS VARCHAR[]),
                    CAST(? AS VARCHAR[]),
                    ?,
                    'OBS'
                )
                WHERE %s
            ),
            right_pit AS (
                SELECT *
                FROM core.pit_latest(
                    CAST(? AS TIMESTAMPTZ),
                    CAST(? AS VARCHAR[]),
                    CAST(? AS VARCHAR[]),
                    ?,
                    'OBS'
                )
                WHERE entity_id = CAST(? AS UUID)
                  AND source_id = ?
                  AND metric = ?
            )
            SELECT
                l.event_time AS left_event_time,
                l.known_at AS left_known_at,
                l.value_num AS left_value_num,
                l.value_text AS left_value_text,
                r.event_time AS right_event_time,
                r.known_at AS right_known_at,
                r.value_num AS right_value_num,
                r.value_text AS right_value_text
            FROM left_pit l
            ASOF LEFT JOIN right_pit r
              ON l.event_time >= r.event_time
            WHERE 1 = 1
              %s
            ORDER BY l.event_time ASC
        |}
      (joined left_clauses)
      tolerance_clause
  in
  let pit_params = [ P.ts as_of; P.list sources; P.list licenses; P.float min_q ] in
  rows
    t
    sql
    (pit_params
     @ [ P.text left_entity_id; P.text left_source_id; P.text left_metric ]
     @ Queue.to_list left_params
     @ pit_params
     @ [ P.text right_entity_id; P.text right_source_id; P.text right_metric ]
     @ tolerance_params)
  |> List.map ~f:(fun r ->
    { left_event_time = Row.ts r "left_event_time"
    ; left_known_at = Row.ts r "left_known_at"
    ; left_value_num = Row.float_opt r "left_value_num"
    ; left_value_text = Row.text_opt r "left_value_text"
    ; right_event_time = Row.ts_opt r "right_event_time"
    ; right_known_at = Row.ts_opt r "right_known_at"
    ; right_value_num = Row.float_opt r "right_value_num"
    ; right_value_text = Row.text_opt r "right_value_text"
    })
;;

let orphan_hash_count t table =
  scalar_count
    t
    (sprintf
       {|
            SELECT COUNT(*)
            FROM %s t
            LEFT JOIN core.raw_artifacts a ON t.raw_hash = a.raw_hash
            WHERE a.raw_hash IS NULL OR t.raw_hash = ''
            |}
       table)
;;

let audit_invariants ?now:ref_now t =
  let ref_now = Option.value_or_thunk ref_now ~default:now in
  let count = scalar_count t in
  let future table =
    count
      ~params:[ P.ts ref_now ]
      (sprintf "SELECT COUNT(*) FROM %s WHERE known_at > ?" table)
  in
  let future_known_at_violations =
    future "core.fact_observations"
    + future "core.fact_documents"
    + future "core.rel_entity_edge"
    + future "core.fact_expectations"
  in
  let lookahead_obs_violations =
    count
      "SELECT COUNT(*) FROM core.fact_observations WHERE polarity = 'OBS' AND known_at < \
       event_time"
    + count
        "SELECT COUNT(*) FROM core.fact_documents WHERE polarity = 'OBS' AND known_at < \
         event_time"
  in
  let orphan_hashes =
    orphan_hash_count t "core.rel_entity_edge"
    + orphan_hash_count t "core.fact_observations"
    + orphan_hash_count t "core.fact_documents"
    + orphan_hash_count t "core.fact_expectations"
    + count
        {|SELECT count(*) FROM core.book_lineage
                   WHERE file_hash NOT IN (SELECT raw_hash FROM core.raw_artifacts)
                      OR payload_hash NOT IN (SELECT raw_hash FROM core.raw_artifacts)
                      OR evidence_hash NOT IN (SELECT raw_hash FROM core.raw_artifacts)|}
  in
  (* Containers can include later records: check their tags but only impose
     the decision deadline on the evidence cited by each fact. *)
  let unverified_provenance =
    count
      {|
            WITH citations AS (
                SELECT raw_hash, source_id, license_class, known_at FROM core.fact_observations
                UNION ALL SELECT raw_hash, source_id, license_class, known_at FROM core.fact_documents
                UNION ALL SELECT raw_hash, source_id, license_class, known_at FROM core.fact_expectations
                UNION ALL SELECT raw_hash, source_id, license_class, known_at FROM core.rel_entity_edge
                UNION ALL SELECT unnest([file_hash, payload_hash, evidence_hash]), source_id, license_class, NULL
                    FROM core.book_lineage
            ), origins AS (
                SELECT raw_hash, source_id, license_class, min(ingested_at) AS first_seen
                FROM core.artifact_receipts GROUP BY raw_hash, source_id, license_class
            )
            SELECT count(*) FROM citations
            LEFT JOIN origins USING (raw_hash, source_id, license_class)
            WHERE first_seen IS NULL OR first_seen > known_at
            |}
  in
  let resurrected_retractions =
    count
      ~params:[ P.ts ref_now; P.ts ref_now ]
      {|
            WITH retracted_keys AS (
                SELECT DISTINCT entity_id, source_id, metric, event_time, polarity
                FROM core.fact_observations
                WHERE revision_state = 'RETRACTED' AND known_at <= ?
            ),
            pit AS (
                SELECT entity_id, source_id, metric, event_time, polarity
                FROM core.pit_latest(?, NULL, NULL, 0.0, NULL)
            )
            SELECT COUNT(*)
            FROM retracted_keys r
            JOIN pit p
              ON r.entity_id = p.entity_id
             AND r.source_id = p.source_id
             AND r.metric = p.metric
             AND r.polarity = p.polarity
             AND r.event_time = p.event_time
            |}
  in
  let out_of_bounds_scores =
    count
      "SELECT COUNT(*) FROM core.fact_observations WHERE quality_score < 0.0 OR \
       quality_score > 1.0"
    + count
        "SELECT COUNT(*) FROM core.fact_documents WHERE quality_score < 0.0 OR \
         quality_score > 1.0"
    + count
        "SELECT COUNT(*) FROM core.rel_entity_edge WHERE confidence < 0.0 OR confidence \
         > 1.0"
  in
  let counts =
    List.map
      [ "raw_artifacts"
      ; "artifact_receipts"
      ; "entity_updates"
      ; "dim_entity"
      ; "rel_entity_edge"
      ; "fact_observations"
      ; "fact_documents"
      ; "fact_expectations"
      ]
      ~f:(fun table -> table, count (sprintf "SELECT COUNT(*) FROM core.%s" table))
  in
  { passed =
      future_known_at_violations = 0
      && lookahead_obs_violations = 0
      && orphan_hashes = 0
      && unverified_provenance = 0
      && resurrected_retractions = 0
      && out_of_bounds_scores = 0
  ; checked_at = ref_now
  ; future_known_at_violations
  ; lookahead_obs_violations
  ; orphan_raw_hash_violations = orphan_hashes
  ; unverified_provenance
  ; resurrected_retractions
  ; out_of_bounds_scores
  ; counts
  }
;;

module Json = struct
  let ts t = `String (Ts.to_iso t)
  let opt f = Option.value_map ~default:`Null ~f
  let str s = `String s
  let num f = `Float f

  let observation ?delta_from_prev (o : observation) : Yojson.Safe.t =
    `Assoc
      ([ "obs_id", str o.obs_id
       ; "entity_id", str o.entity_id
       ; "source_id", str o.source_id
       ; "metric", str o.metric
       ; "value_num", opt num o.value_num
       ; "value_text", opt str o.value_text
       ; "unit", opt str o.unit_
       ; "event_time", ts o.event_time
       ; "known_at", ts o.known_at
       ; "revision_id", `Int o.revision_id
       ; "revision_state", str (revision_state_to_string o.revision_state)
       ; "polarity", str (polarity_to_string o.polarity)
       ; "quality_score", num o.quality_score
       ; "license_class", str o.license_class
       ; "raw_hash", str o.raw_hash
       ]
       @
       match delta_from_prev with
       | None -> []
       | Some d -> [ "delta_from_prev", opt num d ])
  ;;

  let document (d : document) : Yojson.Safe.t =
    `Assoc
      [ "doc_id", str d.doc_id
      ; "entity_id", opt str d.entity_id
      ; "source_id", str d.source_id
      ; "doc_type", str d.doc_type
      ; "title", str d.title
      ; "body_text", str d.body_text
      ; "sections_json", str d.sections_json
      ; "event_time", ts d.event_time
      ; "known_at", ts d.known_at
      ; "revision_id", `Int d.revision_id
      ; "revision_state", str (revision_state_to_string d.revision_state)
      ; "polarity", str (polarity_to_string d.polarity)
      ; "quality_score", num d.quality_score
      ; "license_class", str d.license_class
      ; "raw_hash", str d.raw_hash
      ]
  ;;

  let edge (e : edge) : Yojson.Safe.t =
    `Assoc
      [ "edge_id", str e.edge_id
      ; "src_entity_id", str e.src_entity_id
      ; "dst_entity_id", str e.dst_entity_id
      ; "rel_type", str e.rel_type
      ; "valid_from", ts e.valid_from
      ; "valid_to", opt ts e.valid_to
      ; "known_at", ts e.known_at
      ; "confidence", num e.confidence
      ; "source_id", str e.source_id
      ; "license_class", str e.license_class
      ; "revision_id", `Int e.revision_id
      ; "revision_state", str (revision_state_to_string e.revision_state)
      ; "raw_hash", str e.raw_hash
      ]
  ;;

  let expectation (x : expectation) : Yojson.Safe.t =
    `Assoc
      [ "expectation_id", str x.expectation_id
      ; "entity_id", str x.entity_id
      ; "source_id", str x.source_id
      ; "target_event", str x.target_event
      ; "horizon_end", ts x.horizon_end
      ; "prob_or_value", num x.prob_or_value
      ; "unit", str x.unit_
      ; "polarity", str (polarity_to_string x.polarity)
      ; "known_at", ts x.known_at
      ; "revision_id", `Int x.revision_id
      ; "revision_state", str (revision_state_to_string x.revision_state)
      ; "quality_score", num x.quality_score
      ; "license_class", str x.license_class
      ; "raw_hash", str x.raw_hash
      ]
  ;;

  let entities l : Yojson.Safe.t =
    `Assoc
      (List.map l ~f:(fun (eid, (i : entity_info)) ->
         ( eid
         , `Assoc
             [ "aliases", `List (List.map i.aliases ~f:str)
             ; ( "external_ids"
               , `Assoc (List.map i.external_ids ~f:(fun (k, v) -> k, str v)) )
             ; "entity_type", str i.entity_type
             ; "canonical_name", str i.canonical_name
             ] )))
  ;;

  let aliases l : Yojson.Safe.t =
    `Assoc (List.map l ~f:(fun (eid, terms) -> eid, `List (List.map terms ~f:str)))
  ;;

  let asof_row (r : asof_row) : Yojson.Safe.t =
    `Assoc
      [ "left_event_time", ts r.left_event_time
      ; "left_known_at", ts r.left_known_at
      ; "left_value_num", opt num r.left_value_num
      ; "left_value_text", opt str r.left_value_text
      ; "right_event_time", opt ts r.right_event_time
      ; "right_known_at", opt ts r.right_known_at
      ; "right_value_num", opt num r.right_value_num
      ; "right_value_text", opt str r.right_value_text
      ]
  ;;

  let document_diff (d : document_diff) : Yojson.Safe.t =
    `Assoc
      [ "from_doc_id", str d.from_doc_id
      ; "to_doc_id", str d.to_doc_id
      ; "entity_id", opt str d.entity_id
      ; "source_id", str d.source_id
      ; "doc_type", str d.doc_type
      ; "unified_diff", str d.unified_diff
      ; "added_lines", `List (List.map d.added_lines ~f:str)
      ; "removed_lines", `List (List.map d.removed_lines ~f:str)
      ; ( "section_diffs"
        , `Assoc
            (List.map d.section_diffs ~f:(fun (k, (o, n)) ->
               k, `Assoc [ "old", o; "new", n ])) )
      ]
  ;;

  let audit (a : audit) : Yojson.Safe.t =
    `Assoc
      [ "passed", `Bool a.passed
      ; "checked_at", ts a.checked_at
      ; "future_known_at_violations", `Int a.future_known_at_violations
      ; "lookahead_obs_violations", `Int a.lookahead_obs_violations
      ; "orphan_raw_hash_violations", `Int a.orphan_raw_hash_violations
      ; "unverified_provenance", `Int a.unverified_provenance
      ; "resurrected_retractions", `Int a.resurrected_retractions
      ; "out_of_bounds_scores", `Int a.out_of_bounds_scores
      ; "counts", `Assoc (List.map a.counts ~f:(fun (k, v) -> k, `Int v))
      ]
  ;;
end

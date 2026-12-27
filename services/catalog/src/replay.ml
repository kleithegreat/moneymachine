open Core

(* Argument decoding. A missing key or JSON null means "not given". *)

exception Bad_args of string

let bad fmt = ksprintf (fun m -> raise (Bad_args m)) fmt

type args = (string * Yojson.Safe.t) list

let find (a : args) k =
  match List.Assoc.find a k ~equal:String.equal with
  | None | Some `Null -> None
  | Some v -> Some v
;;

let str_of k = function
  | `String s -> s
  | _ -> bad "%s must be a string" k
;;

let float_of k = function
  | `Float f -> f
  | `Int i -> Float.of_int i
  | `String "nan" -> Float.nan
  | `String "inf" -> Float.infinity
  | `String "-inf" -> Float.neg_infinity
  | _ -> bad "%s must be a number" k
;;

let int_of k = function
  | `Int i -> i
  | _ -> bad "%s must be an integer" k
;;

let ts_of k v =
  match Ts.of_iso (str_of k v) with
  | Ok t -> t
  | Error e -> raise (Catalog.Rejected e)
;;

let strings_of k = function
  | `List l -> List.map l ~f:(str_of k)
  | _ -> bad "%s must be a list of strings" k
;;

let pairs_of k = function
  | `Assoc l -> List.map l ~f:(fun (key, v) -> key, str_of k v)
  | _ -> bad "%s must be an object of strings" k
;;

let opt f a k = Option.map (find a k) ~f:(f k)

let req f a k =
  match find a k with
  | Some v -> f k v
  | None -> bad "missing argument %s" k
;;

let pod_view a =
  Option.map (find a "pod_view") ~f:(fun v ->
    match Views.pod_view_of_json v with
    | Ok p -> p
    | Error e -> raise (Catalog.Rejected e))
;;

let state a =
  Option.map (opt str_of a "revision_state") ~f:Catalog.revision_state_of_string
;;

let polarity a = Option.map (opt str_of a "polarity") ~f:Catalog.polarity_of_string
let ok v : Yojson.Safe.t = `Assoc [ "ok", v ]
let str s : Yojson.Safe.t = `String s

let run_op cat op (a : args) : Yojson.Safe.t =
  match op with
  | "record_artifact" ->
    let r =
      match find a "record" with
      | Some (`Assoc r) -> r
      | _ -> bad "record must be an object"
    in
    Catalog.record_artifact
      cat
      { sha256 = req str_of r "sha256"
      ; uri = req str_of r "uri"
      ; byte_size = req int_of r "byte_size"
      ; compressed_size = req int_of r "compressed_size"
      }
      ~source_id:(req str_of a "source_id")
      ?license_class:(opt str_of a "license_class")
      ?ingested_at:(opt ts_of a "ingested_at");
    `Null
  | "upsert_entity" ->
    str
      (Catalog.upsert_entity
         cat
         ?entity_id:(opt str_of a "entity_id")
         ~entity_type:(req str_of a "entity_type")
         ~canonical_name:(req str_of a "canonical_name")
         ?aliases:(opt strings_of a "aliases")
         ?external_ids:(opt pairs_of a "external_ids")
         ?updated_at:(opt ts_of a "updated_at")
         ?source_id:(opt str_of a "source_id")
         ?license_class:(opt str_of a "license_class")
         ())
  | "pit_entities" ->
    let view =
      match pod_view a with
      | Some v -> v
      | None -> bad "pit_entities needs a pod_view"
    in
    Catalog.Json.entities (Catalog.pit_entities cat ~as_of:(req ts_of a "as_of") view)
  | "resolve_entity_aliases" ->
    Catalog.Json.aliases
      (Catalog.resolve_entity_aliases ?entity_ids:(opt strings_of a "entity_ids") cat)
  | "add_edge" ->
    str
      (Catalog.add_edge
         cat
         ~src_entity_id:(req str_of a "src_entity_id")
         ~dst_entity_id:(req str_of a "dst_entity_id")
         ~rel_type:(req str_of a "rel_type")
         ~valid_from:(req ts_of a "valid_from")
         ~known_at:(req ts_of a "known_at")
         ~raw_hash:(req str_of a "raw_hash")
         ~source_id:(req str_of a "source_id")
         ?valid_to:(opt ts_of a "valid_to")
         ?confidence:(opt float_of a "confidence")
         ?license_class:(opt str_of a "license_class")
         ?revision_id:(opt int_of a "revision_id")
         ?revision_state:(state a)
         ?edge_id:(opt str_of a "edge_id")
         ?max_known_at:(opt ts_of a "max_known_at")
         ())
  | "add_observation" ->
    str
      (Catalog.add_observation
         cat
         ~entity_id:(req str_of a "entity_id")
         ~source_id:(req str_of a "source_id")
         ~metric:(req str_of a "metric")
         ~event_time:(req ts_of a "event_time")
         ~known_at:(req ts_of a "known_at")
         ~raw_hash:(req str_of a "raw_hash")
         ?value_num:(opt float_of a "value_num")
         ?value_text:(opt str_of a "value_text")
         ?unit_:(opt str_of a "unit")
         ?revision_id:(opt int_of a "revision_id")
         ?revision_state:(state a)
         ?polarity:(polarity a)
         ?quality_score:(opt float_of a "quality_score")
         ?license_class:(opt str_of a "license_class")
         ?obs_id:(opt str_of a "obs_id")
         ?max_known_at:(opt ts_of a "max_known_at")
         ())
  | "add_document" ->
    str
      (Catalog.add_document
         cat
         ~source_id:(req str_of a "source_id")
         ~doc_type:(req str_of a "doc_type")
         ~title:(req str_of a "title")
         ~body_text:(req str_of a "body_text")
         ~event_time:(req ts_of a "event_time")
         ~known_at:(req ts_of a "known_at")
         ~raw_hash:(req str_of a "raw_hash")
         ?entity_id:(opt str_of a "entity_id")
         ?sections:(opt pairs_of a "sections")
         ?revision_id:(opt int_of a "revision_id")
         ?revision_state:(state a)
         ?polarity:(polarity a)
         ?quality_score:(opt float_of a "quality_score")
         ?license_class:(opt str_of a "license_class")
         ?doc_id:(opt str_of a "doc_id")
         ?max_known_at:(opt ts_of a "max_known_at")
         ())
  | "add_expectation" ->
    str
      (Catalog.add_expectation
         cat
         ~entity_id:(req str_of a "entity_id")
         ~source_id:(req str_of a "source_id")
         ~target_event:(req str_of a "target_event")
         ~horizon_end:(req ts_of a "horizon_end")
         ~prob_or_value:(req float_of a "prob_or_value")
         ~known_at:(req ts_of a "known_at")
         ~raw_hash:(req str_of a "raw_hash")
         ?unit_:(opt str_of a "unit")
         ?polarity:(polarity a)
         ?revision_id:(opt int_of a "revision_id")
         ?revision_state:(state a)
         ?quality_score:(opt float_of a "quality_score")
         ?license_class:(opt str_of a "license_class")
         ?expectation_id:(opt str_of a "expectation_id")
         ?max_known_at:(opt ts_of a "max_known_at")
         ())
  | "pit_latest" ->
    (* Python's default polarity is "OBS"; an explicit null admits every polarity. *)
    let polarity =
      match List.Assoc.find a "polarity" ~equal:String.equal with
      | None -> None
      | Some `Null -> Some None
      | Some v -> Some (Some (Catalog.polarity_of_string (str_of "polarity" v)))
    in
    `List
      (List.map
         ~f:(fun o -> Catalog.Json.observation o)
         (Catalog.pit_latest
            cat
            ~as_of:(req ts_of a "as_of")
            ?pod_view:(pod_view a)
            ?entity_id:(opt str_of a "entity_id")
            ?metric:(opt str_of a "metric")
            ?polarity
            ?include_fcst:
              (Option.map (find a "include_fcst") ~f:(function
                 | `Bool b -> b
                 | _ -> bad "include_fcst must be a boolean"))
            ?bar_span_ms:(opt int_of a "bar_span_ms")
            ?max_lag_ms:(opt int_of a "max_lag_ms")))
  | "pit_edges" ->
    `List
      (List.map
         ~f:Catalog.Json.edge
         (Catalog.pit_edges
            cat
            ~as_of:(req ts_of a "as_of")
            ?valid_at:(opt ts_of a "valid_at")
            ?pod_view:(pod_view a)
            ?src_entity_id:(opt str_of a "src_entity_id")
            ?dst_entity_id:(opt str_of a "dst_entity_id")
            ?rel_type:(opt str_of a "rel_type")))
  | "pit_expectations" ->
    `List
      (List.map
         ~f:Catalog.Json.expectation
         (Catalog.pit_expectations
            cat
            ~as_of:(req ts_of a "as_of")
            ?pod_view:(pod_view a)
            ?entity_id:(opt str_of a "entity_id")
            ?target_event:(opt str_of a "target_event")))
  | "revision_diff_observations" ->
    `List
      (List.map
         ~f:(fun (o, d) -> Catalog.Json.observation ~delta_from_prev:d o)
         (Catalog.revision_diff_observations
            cat
            ~entity_id:(req str_of a "entity_id")
            ~metric:(req str_of a "metric")
            ?source_id:(opt str_of a "source_id")
            ?event_time:(opt ts_of a "event_time")
            ?as_of:(opt ts_of a "as_of")
            ?pod_view:(pod_view a)))
  | "diff_document_versions" ->
    Catalog.Json.document_diff
      (Catalog.diff_document_versions
         cat
         ?doc_ids:(opt strings_of a "doc_ids")
         ?source_id:(opt str_of a "source_id")
         ?entity_id:(opt str_of a "entity_id")
         ?doc_type:(opt str_of a "doc_type")
         ?t_prev:(opt ts_of a "t_prev")
         ?t_curr:(opt ts_of a "t_curr")
         ?as_of:(opt ts_of a "as_of")
         ?pod_view:(pod_view a))
  | "bitemporal_asof_join" ->
    `List
      (List.map
         ~f:Catalog.Json.asof_row
         (Catalog.bitemporal_asof_join
            cat
            ~left_entity_id:(req str_of a "left_entity_id")
            ~left_source_id:(req str_of a "left_source_id")
            ~left_metric:(req str_of a "left_metric")
            ~right_entity_id:(req str_of a "right_entity_id")
            ~right_source_id:(req str_of a "right_source_id")
            ~right_metric:(req str_of a "right_metric")
            ~as_of:(req ts_of a "as_of")
            ?tolerance_seconds:(opt float_of a "tolerance_seconds")
            ?start_time:(opt ts_of a "start_time")
            ?end_time:(opt ts_of a "end_time")
            ?pod_view:(pod_view a)))
  | "audit_invariants" ->
    Catalog.Json.audit (Catalog.audit_invariants cat ?now:(opt ts_of a "now"))
  | "search" ->
    (match
       Catalog_search.search
         cat
         ~as_of:(req ts_of a "as_of")
         ?top_k:(opt int_of a "top_k")
         ?pod_view:(pod_view a)
         ?doc_types:(opt strings_of a "doc_types")
         ?entity_ids:(opt strings_of a "entity_ids")
         (req str_of a "query")
     with
     | Ok hits -> `List (List.map hits ~f:Search.hit_to_json)
     | Error e -> raise (Catalog.Rejected e))
  | "redact_text" ->
    let blinder = Views.Blinder.create ~salt:(req str_of a "salt") in
    let entity_aliases =
      match find a "entity_aliases" with
      | Some (`List l) ->
        List.map l ~f:(function
          | `List [ `String k; `String v ] -> k, v
          | _ -> bad "entity_aliases must be [term, alias] pairs")
      | _ -> []
    in
    str
      (Views.Blinder.redact_text
         blinder
         ~entity_aliases
         ?extra_terms:(opt strings_of a "extra_terms")
         ?mask_dates:
           (Option.map (find a "mask_dates") ~f:(function
              | `Bool b -> b
              | _ -> bad "mask_dates must be a boolean"))
         (req str_of a "text"))
  | other -> bad "unknown op %s" other
;;

let run cat (json : Yojson.Safe.t) : Yojson.Safe.t =
  let error kind msg = `Assoc [ "error", `String kind; "message", `String msg ] in
  try
    match json with
    | `Assoc fields ->
      let op = Option.value_map (find fields "op") ~default:"" ~f:(str_of "op") in
      let args =
        match find fields "args" with
        | Some (`Assoc a) -> a
        | None -> []
        | Some _ -> bad "args must be an object"
      in
      ok (run_op cat op args)
    | _ -> bad "each line must be a JSON object"
  with
  | Catalog.Rejected m -> error "ValueError" m
  | Catalog.Not_visible m -> error "KeyError" m
  | Duckdb.Error m -> error "DuckDBError" m
  | Bad_args m -> error "BadArgs" m
;;

open! Core

type modality =
  | Tabular
  | Event_log
  | Document
  | Document_and_structured_diff
  | Spatial_stream
  | Tensor_virtual
  | L3_book
[@@deriving sexp_of, equal, enumerate]

type storage_tier =
  | Local_hot_ducklake
  | Local_cold_parquet
  | Remote_virtual_icechunk
  | On_demand_ephemeral
[@@deriving sexp_of, equal, enumerate]

type temporal_semantics =
  | Append_only
  | Restatable_vintage
  | Prospective_forecast
  | Snapshot_diff
[@@deriving sexp_of, equal, enumerate]

type temporal_polarity =
  | Obs
  | Fcst
  | Sched
[@@deriving sexp_of, equal, enumerate]

type license_class =
  | Public_domain
  | Cc_by
  | Personal_research
  | Non_commercial
  | Commercial_api
  | Restricted_internal
[@@deriving sexp_of, equal, enumerate]

let modality_to_string = function
  | Tabular -> "tabular"
  | Event_log -> "event_log"
  | Document -> "document"
  | Document_and_structured_diff -> "document_and_structured_diff"
  | Spatial_stream -> "spatial_stream"
  | Tensor_virtual -> "tensor_virtual"
  | L3_book -> "l3_book"
;;

let storage_tier_to_string = function
  | Local_hot_ducklake -> "local_hot_ducklake"
  | Local_cold_parquet -> "local_cold_parquet"
  | Remote_virtual_icechunk -> "remote_virtual_icechunk"
  | On_demand_ephemeral -> "on_demand_ephemeral"
;;

let temporal_semantics_to_string = function
  | Append_only -> "append_only"
  | Restatable_vintage -> "restatable_vintage"
  | Prospective_forecast -> "prospective_forecast"
  | Snapshot_diff -> "snapshot_diff"
;;

let temporal_polarity_to_string = function
  | Obs -> "OBS"
  | Fcst -> "FCST"
  | Sched -> "SCHED"
;;

let license_class_to_string = function
  | Public_domain -> "PUBLIC_DOMAIN"
  | Cc_by -> "CC_BY"
  | Personal_research -> "PERSONAL_RESEARCH"
  | Non_commercial -> "NON_COMMERCIAL"
  | Commercial_api -> "COMMERCIAL_API"
  | Restricted_internal -> "RESTRICTED_INTERNAL"
;;

type entity_resolver =
  { local_key : string
  ; target_node_type : string
  ; resolver_pipeline : string
  }
[@@deriving sexp_of, equal]

type quality_sla =
  { max_freshness_lag_hours : float option
  ; require_raw_cas_hash : bool
  ; reject_future_known_at : bool
  }
[@@deriving sexp_of, equal]

type t =
  { source_id : string
  ; domain : string
  ; modality : modality
  ; storage_tier : storage_tier
  ; temporal_semantics : temporal_semantics
  ; temporal_polarity : temporal_polarity
  ; license_class : license_class
  ; retroactive_history_start : Time_ns.t option
  ; live_collection_start : Time_ns.t option
  ; cadence : string
  ; entity_resolvers : entity_resolver list
  ; quality_sla : quality_sla
  }
[@@deriving equal]

let time_to_string time = Time_ns.to_string_iso8601_basic time ~zone:Time_float.Zone.utc

let to_yojson t : Yojson.Safe.t =
  let time = Option.value_map ~default:`Null ~f:(fun x -> `String (time_to_string x)) in
  `Assoc
    [ "source_id", `String t.source_id
    ; "domain", `String t.domain
    ; "modality", `String (modality_to_string t.modality)
    ; "storage_tier", `String (storage_tier_to_string t.storage_tier)
    ; "temporal_semantics", `String (temporal_semantics_to_string t.temporal_semantics)
    ; "temporal_polarity", `String (temporal_polarity_to_string t.temporal_polarity)
    ; "license_class", `String (license_class_to_string t.license_class)
    ; "retroactive_history_start", time t.retroactive_history_start
    ; "live_collection_start", time t.live_collection_start
    ; "cadence", `String t.cadence
    ; ( "entity_resolvers"
      , `List
          (List.map t.entity_resolvers ~f:(fun r ->
             `Assoc
               [ "local_key", `String r.local_key
               ; "target_node_type", `String r.target_node_type
               ; "resolver_pipeline", `String r.resolver_pipeline
               ])) )
    ; ( "quality_sla"
      , `Assoc
          [ ( "max_freshness_lag_hours"
            , Option.value_map
                t.quality_sla.max_freshness_lag_hours
                ~default:`Null
                ~f:(fun x -> `Float x) )
          ; "require_raw_cas_hash", `Bool t.quality_sla.require_raw_cas_hash
          ; "reject_future_known_at", `Bool t.quality_sla.reject_future_known_at
          ] )
    ]
;;

(* PyYAML SafeLoader implicit resolvers (YAML 1.1), which decide what a plain
   scalar becomes before Pydantic sees it. Each alternative must match the
   whole scalar. *)
let full_match regexes s =
  List.exists regexes ~f:(fun r ->
    Str.string_match r s 0 && Str.match_end () = String.length s)
;;

let res = List.map ~f:Str.regexp

let yaml_int =
  res
    [ "[-+]?0b[0-1_]+$"
    ; "[-+]?0[0-7_]+$"
    ; "[-+]?\\(0\\|[1-9][0-9_]*\\)$"
    ; "[-+]?0x[0-9a-fA-F_]+$"
    ; "[-+]?[1-9][0-9_]*\\(:[0-5]?[0-9]\\)+$"
    ]
;;

(* The second alternative is [\.[0-9_]+] in older PyYAML and [\.[0-9][0-9_]*]
   in newer releases; the looser one keeps the classification conservative. *)
let yaml_float =
  res
    [ "[-+]?[0-9][0-9_]*\\.[0-9_]*\\([eE][-+][0-9]+\\)?$"
    ; "\\.[0-9_]+\\([eE][-+][0-9]+\\)?$"
    ; "[-+]?[0-9][0-9_]*\\(:[0-5]?[0-9]\\)+\\.[0-9_]*$"
    ; "[-+]?\\.\\(inf\\|Inf\\|INF\\)$"
    ; "\\.\\(nan\\|NaN\\|NAN\\)$"
    ]
;;

let yaml_timestamp =
  res
    [ "[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$"
    ; String.concat
        [ "[0-9][0-9][0-9][0-9]-[0-9][0-9]?-[0-9][0-9]?"
        ; "\\([Tt]\\|[ \t]+\\)"
        ; "[0-9][0-9]?:[0-9][0-9]:[0-9][0-9]\\(\\.[0-9]*\\)?"
        ; "\\([ \t]*\\(Z\\|[-+][0-9][0-9]?\\(:[0-9][0-9]\\)?\\)\\)?$"
        ]
    ]
;;

let yaml_bool_true = [ "yes"; "Yes"; "YES"; "true"; "True"; "TRUE"; "on"; "On"; "ON" ]
let yaml_bool_false = [ "no"; "No"; "NO"; "false"; "False"; "FALSE"; "off"; "Off"; "OFF" ]
let yaml_null = [ ""; "~"; "null"; "Null"; "NULL" ]

let plain_may_be_non_string s =
  List.mem yaml_null s ~equal:String.equal
  || List.mem yaml_bool_true s ~equal:String.equal
  || List.mem yaml_bool_false s ~equal:String.equal
  || String.equal s "<<"
  || String.equal s "="
  || full_match yaml_int s
  || full_match yaml_float s
  || full_match yaml_timestamp s
;;

let max_seconds = (Int.max_value - 999_999_999) / 1_000_000_000

(* RFC 3339 with seconds and an explicit offset; at most microseconds, as
   Python's datetime holds. *)
let parse_timestamp s =
  let n = String.length s in
  let digits pos len =
    if pos + len > n
    then None
    else (
      let sub = String.sub s ~pos ~len in
      if String.for_all sub ~f:Char.is_digit then Some (Int.of_string sub) else None)
  in
  let char_at pos c = pos < n && Char.equal s.[pos] c in
  let open Option.Let_syntax in
  let%bind year = digits 0 4 in
  let%bind () = Option.some_if (char_at 4 '-') () in
  let%bind month = digits 5 2 in
  let%bind () = Option.some_if (char_at 7 '-') () in
  let%bind day = digits 8 2 in
  let%bind () = Option.some_if (char_at 10 'T') () in
  let%bind hour = digits 11 2 in
  let%bind () = Option.some_if (char_at 13 ':') () in
  let%bind minute = digits 14 2 in
  let%bind () = Option.some_if (char_at 16 ':') () in
  let%bind second = digits 17 2 in
  let frac_end =
    if char_at 19 '.'
    then (
      let rec go i = if i < n && Char.is_digit s.[i] then go (i + 1) else i in
      go 20)
    else 19
  in
  let frac_digits = if frac_end = 19 then 0 else frac_end - 20 in
  let%bind () =
    Option.some_if (frac_end = 19 || (frac_digits >= 1 && frac_digits <= 6)) ()
  in
  let frac_ns =
    if frac_digits = 0
    then 0
    else
      Int.of_string (String.sub s ~pos:20 ~len:frac_digits) * Int.pow 10 (9 - frac_digits)
  in
  let%bind offset_s =
    if frac_end = n - 1 && char_at frac_end 'Z'
    then Some 0
    else if
      frac_end = n - 6
      && (char_at frac_end '+' || char_at frac_end '-')
      && char_at (frac_end + 3) ':'
    then (
      let%bind oh = digits (frac_end + 1) 2 in
      let%bind om = digits (frac_end + 4) 2 in
      let%bind () = Option.some_if (oh <= 23 && om <= 59) () in
      let sign = if char_at frac_end '-' then -1 else 1 in
      Some (sign * ((oh * 3600) + (om * 60))))
    else None
  in
  let%bind () =
    Option.some_if (year >= 1 && hour <= 23 && minute <= 59 && second <= 59) ()
  in
  let%bind month = Option.try_with (fun () -> Month.of_int_exn month) in
  let%bind date = Option.try_with (fun () -> Date.create_exn ~y:year ~m:month ~d:day) in
  let days = Date.diff date Date.unix_epoch in
  let seconds = (days * 86_400) + (hour * 3600) + (minute * 60) + second - offset_s in
  (* [Time_ns.t] counts nanoseconds in a 63-bit int, about 1823-11-12 to
     2116-02-20. Python's datetime reaches year 9999, so refuse what we
     cannot hold rather than let the product wrap. *)
  let%bind () = Option.some_if (Int.abs seconds <= max_seconds) () in
  Some (Time_ns.of_int_ns_since_epoch ((seconds * 1_000_000_000) + frac_ns))
;;

(* A YAML tree restricted to what manifests need: no anchors, aliases or tags. *)
type node =
  | Scalar of
      { value : string
      ; plain : bool
      ; line : int
      }
  | Seq of
      { items : node list
      ; line : int
      }
  | Map of
      { members : (node * node) list
      ; line : int
      }

let parse_yaml text : (node option, string) Result.t =
  let open Yaml.Stream in
  let open Result.Let_syntax in
  let%bind parser = parser text |> Result.map_error ~f:(fun (`Msg m) -> m) in
  let next () =
    match do_parse parser with
    | Ok (event, pos) -> Ok (event, pos.Event.start_mark.Mark.line + 1)
    | Error (`Msg m) -> Error ("invalid YAML: " ^ m)
  in
  let no_anchor_or_tag ~line anchor tag =
    match anchor, tag with
    | None, None -> Ok ()
    | Some _, _ -> Error (sprintf "line %d: YAML anchors are not supported" line)
    | _, Some _ -> Error (sprintf "line %d: explicit YAML tags are not supported" line)
  in
  let rec node (event, line) =
    match (event : Event.t) with
    | Scalar { anchor; tag; value; style; _ } ->
      let%map () = no_anchor_or_tag ~line anchor tag in
      let plain =
        match style with
        | `Plain | `Any -> true
        | `Single_quoted | `Double_quoted | `Literal | `Folded -> false
      in
      Scalar { value; plain; line }
    | Sequence_start { anchor; tag; _ } ->
      let%bind () = no_anchor_or_tag ~line anchor tag in
      let rec items acc =
        match%bind next () with
        | Sequence_end, _ -> Ok (List.rev acc)
        | ev ->
          let%bind item = node ev in
          items (item :: acc)
      in
      let%map items = items [] in
      Seq { items; line }
    | Mapping_start { anchor; tag; _ } ->
      let%bind () = no_anchor_or_tag ~line anchor tag in
      let rec members acc =
        match%bind next () with
        | Mapping_end, _ -> Ok (List.rev acc)
        | ev ->
          let%bind key = node ev in
          let%bind value = next () >>= node in
          members ((key, value) :: acc)
      in
      let%map members = members [] in
      Map { members; line }
    | Alias _ -> Error (sprintf "line %d: YAML aliases are not supported" line)
    | _ -> Error (sprintf "line %d: unexpected YAML event" line)
  in
  match%bind next () with
  | Stream_start _, _ ->
    (match%bind next () with
     | Stream_end, _ -> Ok None
     | Document_start _, _ ->
       let%bind root = next () >>= node in
       let%bind () =
         match%bind next () with
         | Document_end _, _ -> Ok ()
         | _, line -> Error (sprintf "line %d: expected end of YAML document" line)
       in
       (match%bind next () with
        | Stream_end, _ -> Ok (Some root)
        | _, line ->
          Error (sprintf "line %d: expected a single document in the stream" line))
     | _, line -> Error (sprintf "line %d: expected a YAML document" line))
  | _ -> Error "invalid YAML stream"
;;

(* Field decoding. Errors accumulate so one run reports every problem. *)

type errors = string Queue.t

let fail (errors : errors) ~path ~line fmt =
  let path = if String.is_empty path then "document" else path in
  ksprintf
    (fun msg -> Queue.enqueue errors (sprintf "%s (line %d): %s" path line msg))
    fmt
;;

let node_line = function
  | Scalar { line; _ } | Seq { line; _ } | Map { line; _ } -> line
;;

let join path field = if String.is_empty path then field else path ^ "." ^ field

(* Returns the known fields present, by name. Unknown, non-string and repeated
   keys are errors: Pydantic's [extra="forbid"], plus no silent last-wins. *)
let fields errors ~path ~known node =
  match node with
  | Map { members; _ } ->
    List.fold members ~init:String.Map.empty ~f:(fun acc (key, value) ->
      match key with
      | Scalar { value = name; plain; line }
        when (not (plain && plain_may_be_non_string name))
             && List.mem known name ~equal:String.equal ->
        (match Map.add acc ~key:name ~data:value with
         | `Ok acc -> acc
         | `Duplicate ->
           fail errors ~path:(join path name) ~line "duplicate key";
           acc)
      | Scalar { value = name; line; _ } ->
        fail errors ~path:(join path name) ~line "extra inputs are not permitted";
        acc
      | Seq { line; _ } | Map { line; _ } ->
        fail errors ~path ~line "mapping keys must be field names";
        acc)
    |> Some
  | node ->
    fail errors ~path ~line:(node_line node) "expected a mapping";
    None
;;

let is_null = function
  | Scalar { value; plain = true; _ } -> List.mem yaml_null value ~equal:String.equal
  | Scalar _ | Seq _ | Map _ -> false
;;

let string_value errors ~path node =
  match node with
  | Scalar { value; plain; line } ->
    if plain && plain_may_be_non_string value
    then (
      fail errors ~path ~line "expected a string; YAML reads %S as another type" value;
      None)
    else Some (value, line)
  | Seq { line; _ } | Map { line; _ } ->
    fail errors ~path ~line "expected a string";
    None
;;

let non_empty_string errors ~path node =
  Option.bind (string_value errors ~path node) ~f:(fun (value, line) ->
    if String.is_empty value
    then (
      fail errors ~path ~line "string should have at least 1 character";
      None)
    else Some value)
;;

let literal (type a) errors ~path ~(all : a list) ~(to_string : a -> string) node =
  Option.bind (string_value errors ~path node) ~f:(fun (value, line) ->
    match List.find all ~f:(fun x -> String.equal (to_string x) value) with
    | Some x -> Some x
    | None ->
      fail
        errors
        ~path
        ~line
        "expected one of %s, got %S"
        (String.concat ~sep:", " (List.map all ~f:to_string))
        value;
      None)
;;

let bool_value errors ~path node =
  match node with
  | Scalar { value; plain = true; _ }
    when List.mem yaml_bool_true value ~equal:String.equal -> Some true
  | Scalar { value; plain = true; _ }
    when List.mem yaml_bool_false value ~equal:String.equal -> Some false
  | node ->
    fail errors ~path ~line:(node_line node) "expected a YAML boolean (true or false)";
    None
;;

(* Plain decimal ints and floats only: no hex, octal, sexagesimal, inf or nan. *)
let yaml_decimal =
  res
    [ "[-+]?\\(0\\|[1-9][0-9_]*\\)$"
    ; "[-+]?[0-9][0-9_]*\\.[0-9_]*\\([eE][-+][0-9]+\\)?$"
    ; "\\.[0-9][0-9_]*\\([eE][-+][0-9]+\\)?$"
    ]
;;

let positive_float errors ~path node =
  let parsed =
    match node with
    | Scalar { value; plain = true; _ } when full_match yaml_decimal value ->
      Float.of_string_opt (String.filter value ~f:(fun c -> not (Char.equal c '_')))
    | Scalar _ | Seq _ | Map _ -> None
  in
  match parsed with
  | Some x when Float.is_finite x && Float.( > ) x 0. -> Some x
  | Some _ ->
    fail errors ~path ~line:(node_line node) "expected a finite number greater than 0";
    None
  | None ->
    fail errors ~path ~line:(node_line node) "expected a plain decimal number";
    None
;;

let timestamp errors ~path node =
  match node with
  | Scalar { value; line; _ } ->
    (match parse_timestamp value with
     | Some time -> Some time
     | None ->
       fail
         errors
         ~path
         ~line
         "expected an RFC 3339 timestamp with seconds and an offset, such as \
          2026-10-28T00:00:00Z";
       None)
  | Seq { line; _ } | Map { line; _ } ->
    fail errors ~path ~line "expected a timestamp";
    None
;;

(* [present] fields decode with [f]; [null] means [None] only where allowed. *)
let optional errors ~path fields name ~f =
  match Map.find fields name with
  | None -> `Absent
  | Some node when is_null node -> `Null (node_line node)
  | Some node ->
    (match f errors ~path:(join path name) node with
     | Some x -> `Value x
     | None -> `Invalid)
;;

let with_default errors ~path fields name ~default ~f =
  match optional errors ~path fields name ~f with
  | `Absent -> Some default
  | `Value x -> Some x
  | `Invalid -> None
  | `Null line ->
    fail errors ~path:(join path name) ~line "null is not allowed";
    None
;;

let nullable errors ~path fields name ~f =
  match optional errors ~path fields name ~f with
  | `Absent | `Null _ -> Some None
  | `Value x -> Some (Some x)
  | `Invalid -> None
;;

let required errors ~path ~line fields name ~f =
  match optional errors ~path fields name ~f with
  | `Absent ->
    fail errors ~path:(join path name) ~line "field required";
    None
  | `Value x -> Some x
  | `Invalid -> None
  | `Null line ->
    fail errors ~path:(join path name) ~line "null is not allowed";
    None
;;

let entity_resolver errors ~path node =
  let open Option.Let_syntax in
  let%bind fields =
    fields
      errors
      ~path
      ~known:[ "local_key"; "target_node_type"; "resolver_pipeline" ]
      node
  in
  let line = node_line node in
  let str errors ~path node = Option.map (string_value errors ~path node) ~f:fst in
  let local_key = required errors ~path ~line fields "local_key" ~f:str in
  let target_node_type = required errors ~path ~line fields "target_node_type" ~f:str in
  let resolver_pipeline = required errors ~path ~line fields "resolver_pipeline" ~f:str in
  let%map local_key
  and target_node_type
  and resolver_pipeline in
  { local_key; target_node_type; resolver_pipeline }
;;

let entity_resolvers errors ~path node =
  match node with
  | Seq { items; _ } ->
    let decoded =
      List.mapi items ~f:(fun i item ->
        entity_resolver errors ~path:(join path (Int.to_string i)) item)
    in
    Option.all decoded
  | Scalar { line; _ } | Map { line; _ } ->
    fail errors ~path ~line "expected a list";
    None
;;

let default_sla =
  { max_freshness_lag_hours = None
  ; require_raw_cas_hash = true
  ; reject_future_known_at = true
  }
;;

let quality_sla errors ~path node =
  let open Option.Let_syntax in
  let%bind fields =
    fields
      errors
      ~path
      ~known:
        [ "max_freshness_lag_hours"; "require_raw_cas_hash"; "reject_future_known_at" ]
      node
  in
  let max_freshness_lag_hours =
    nullable errors ~path fields "max_freshness_lag_hours" ~f:positive_float
  in
  let require_raw_cas_hash =
    with_default errors ~path fields "require_raw_cas_hash" ~default:true ~f:bool_value
  in
  let reject_future_known_at =
    with_default errors ~path fields "reject_future_known_at" ~default:true ~f:bool_value
  in
  let%map max_freshness_lag_hours
  and require_raw_cas_hash
  and reject_future_known_at in
  { max_freshness_lag_hours; require_raw_cas_hash; reject_future_known_at }
;;

let known_fields =
  [ "source_id"
  ; "domain"
  ; "modality"
  ; "storage_tier"
  ; "temporal_semantics"
  ; "temporal_polarity"
  ; "license_class"
  ; "retroactive_history_start"
  ; "live_collection_start"
  ; "cadence"
  ; "entity_resolvers"
  ; "quality_sla"
  ]
;;

let decode errors root =
  let open Option.Let_syntax in
  let path = "" in
  let%bind fields = fields errors ~path ~known:known_fields root in
  let line = node_line root in
  let lit all to_string errors ~path node = literal errors ~path ~all ~to_string node in
  let source_id = required errors ~path ~line fields "source_id" ~f:non_empty_string in
  let domain = required errors ~path ~line fields "domain" ~f:non_empty_string in
  let modality =
    required
      errors
      ~path
      ~line
      fields
      "modality"
      ~f:(lit all_of_modality modality_to_string)
  in
  let storage_tier =
    required
      errors
      ~path
      ~line
      fields
      "storage_tier"
      ~f:(lit all_of_storage_tier storage_tier_to_string)
  in
  let temporal_semantics =
    required
      errors
      ~path
      ~line
      fields
      "temporal_semantics"
      ~f:(lit all_of_temporal_semantics temporal_semantics_to_string)
  in
  let temporal_polarity =
    with_default
      errors
      ~path
      fields
      "temporal_polarity"
      ~default:Obs
      ~f:(lit all_of_temporal_polarity temporal_polarity_to_string)
  in
  let license_class =
    with_default
      errors
      ~path
      fields
      "license_class"
      ~default:Personal_research
      ~f:(lit all_of_license_class license_class_to_string)
  in
  let retroactive_history_start =
    nullable errors ~path fields "retroactive_history_start" ~f:timestamp
  in
  let live_collection_start =
    nullable errors ~path fields "live_collection_start" ~f:timestamp
  in
  let cadence = required errors ~path ~line fields "cadence" ~f:non_empty_string in
  let entity_resolvers =
    with_default errors ~path fields "entity_resolvers" ~default:[] ~f:entity_resolvers
  in
  let quality_sla =
    with_default errors ~path fields "quality_sla" ~default:default_sla ~f:quality_sla
  in
  let%map source_id
  and domain
  and modality
  and storage_tier
  and temporal_semantics
  and temporal_polarity
  and license_class
  and retroactive_history_start
  and live_collection_start
  and cadence
  and entity_resolvers
  and quality_sla in
  { source_id
  ; domain
  ; modality
  ; storage_tier
  ; temporal_semantics
  ; temporal_polarity
  ; license_class
  ; retroactive_history_start
  ; live_collection_start
  ; cadence
  ; entity_resolvers
  ; quality_sla
  }
;;

(* The libyaml binding hands scalars over as C strings, so a NUL from an
   escape would silently truncate one. Refuse every spelling of it. *)
let nul_escape = Str.regexp_case_fold "\\\\\\(0\\|x00\\|u0000\\|u00000000\\)"

let may_contain_nul text =
  String.mem text '\000'
  ||
  match Str.search_forward nul_escape text 0 with
  | (_ : int) -> true
  | exception Stdlib.Not_found -> false
;;

let of_yaml_string text =
  if may_contain_nul text
  then Error [ "NUL characters and \\0-style escapes are not supported" ]
  else (
    match parse_yaml text with
    | Error msg -> Error [ msg ]
    | Ok None -> Error [ "empty document: expected a mapping" ]
    | Ok (Some root) ->
      let errors = Queue.create () in
      (match decode errors root with
       | Some t when Queue.is_empty errors -> Ok t
       | Some _ | None -> Error (Queue.to_list errors)))
;;

let load path =
  let prefix = List.map ~f:(fun msg -> path ^ ": " ^ msg) in
  match In_channel.read_all path with
  | exception Sys_error msg -> Error [ msg ]
  | text -> Result.map_error (of_yaml_string text) ~f:prefix
;;

let load_all dir =
  match Sys_unix.readdir dir with
  | exception Sys_error msg -> Error [ msg ]
  | entries ->
    let files =
      Array.to_list entries
      |> List.filter ~f:(fun name ->
        String.is_suffix name ~suffix:".yaml" || String.is_suffix name ~suffix:".yml")
      |> List.sort ~compare:String.compare
      |> List.map ~f:(fun name -> Filename.concat dir name)
    in
    let errors = Queue.create () in
    let manifests =
      List.fold files ~init:[] ~f:(fun acc file ->
        match load file with
        | Error msgs ->
          Queue.enqueue_all errors msgs;
          acc
        | Ok m ->
          if List.Assoc.mem acc m.source_id ~equal:String.equal
          then (
            Queue.enqueue errors (sprintf "duplicate source_id %S in %s" m.source_id file);
            acc)
          else (m.source_id, m) :: acc)
    in
    if Queue.is_empty errors
    then Ok (List.rev manifests)
    else Error (Queue.to_list errors)
;;

let summary manifests : Yojson.Safe.t =
  `Assoc
    [ "count", `Int (List.length manifests)
    ; ( "sources"
      , `Assoc
          (List.map manifests ~f:(fun (sid, m) ->
             ( sid
             , `Assoc
                 [ "domain", `String m.domain
                 ; "modality", `String (modality_to_string m.modality)
                 ; "storage_tier", `String (storage_tier_to_string m.storage_tier)
                 ; ( "temporal_semantics"
                   , `String (temporal_semantics_to_string m.temporal_semantics) )
                 ; "license_class", `String (license_class_to_string m.license_class)
                 ] ))) )
    ]
;;

module For_testing = struct
  let plain_may_be_non_string = plain_may_be_non_string
  let parse_timestamp = parse_timestamp
end

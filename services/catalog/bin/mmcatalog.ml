open Core
open Mmcatalog

let db_flag =
  Command.Param.flag
    "--db"
    (Command.Param.optional_with_default ":memory:" Command.Param.string)
    ~doc:"PATH DuckDB catalog file (default: a private in-memory database)"
;;

let replay =
  Command.basic
    ~summary:"run catalog operations from JSON lines on stdin, one JSON result per line"
    ~readme:(fun () ->
      "Each input line is {\"op\": <FabricCatalog method>, \"args\": {...}}. See \
       services/catalog/src/replay.mli.")
    (let%map_open.Command path = db_flag in
     fun () ->
       Catalog.with_catalog ~path (fun cat ->
         In_channel.iter_lines In_channel.stdin ~f:(fun line ->
           if not (String.is_empty (String.strip line))
           then (
             let result =
               match Yojson.Safe.from_string line with
               | json -> Replay.run cat json
               | exception Yojson.Json_error msg ->
                 `Assoc [ "error", `String "BadArgs"; "message", `String msg ]
             in
             print_endline (Yojson.Safe.to_string result);
             Out_channel.flush stdout))))
;;

let audit =
  Command.basic
    ~summary:"run the catalog QA invariants and print the report as JSON"
    (let%map_open.Command path = db_flag
     and now =
       flag "--now" (optional string) ~doc:"ISO-8601 reference time (default: now)"
     in
     fun () ->
       let now = Option.map now ~f:Ts.of_iso_exn in
       let report =
         Catalog.with_catalog
           ~read_only:(not (String.equal path ":memory:"))
           ~path
           (fun cat -> Catalog.audit_invariants ?now cat)
       in
       print_endline (Yojson.Safe.pretty_to_string (Catalog.Json.audit report));
       if not report.passed then exit 1)
;;

let sql =
  Command.basic
    ~summary:
      "print the schema and macro SQL as JSON, to check it against fabric/catalog.py"
    (Command.Param.return (fun () ->
       print_endline
         (Yojson.Safe.to_string
            (`Assoc
                [ "schema", `String Catalog_sql.schema
                ; "macros", `String Catalog_sql.macros
                ]))))
;;

(* Adapter results as {"ok": ...}; Python's exception kinds as
   {"error": kind, "message": ...} with exit status 1. *)
let respond f =
  let fail kind msg =
    print_endline
      (Yojson.Safe.to_string (`Assoc [ "error", `String kind; "message", `String msg ]));
    exit 1
  in
  match f () with
  | json -> print_endline (Yojson.Safe.to_string (`Assoc [ "ok", json ]))
  | exception Catalog.Rejected msg -> fail "ValueError" msg
  | exception Catalog.Not_visible msg -> fail "KeyError" msg
  | exception Duckdb.Error msg -> fail "DuckDBError" msg
  | exception Failure msg -> fail "Error" msg
  | exception Sys_error msg -> fail "OSError" msg
  | exception (Yojson.Json_error msg | Yojson.Safe.Util.Type_error (msg, _)) ->
    fail "Error" msg
;;

let cas_param =
  let%map_open.Command root =
    flag "--cas-root" (required string) ~doc:"DIR CAS root (fabric.cas.CASStore root)"
  and uri_prefix =
    flag "--cas-uri-prefix" (optional string) ~doc:"URI prefix for CAS object URIs"
  and level = flag "--cas-level" (optional_with_default 9 int) ~doc:"N zstd level" in
  Cas_client.create ?uri_prefix ~level root
;;

let license_classes =
  [ "PUBLIC_DOMAIN"
  ; "CC_BY"
  ; "PERSONAL_RESEARCH"
  ; "NON_COMMERCIAL"
  ; "COMMERCIAL_API"
  ; "RESTRICTED_INTERNAL"
  ]
;;

(* A table when given (every source must be in it), else
   [mmingest license-class], the OCaml port of ingest.terms. *)
let license_resolver ~licenses ~registry =
  let table =
    Option.map licenses ~f:(fun path ->
      Yojson.Safe.Util.to_assoc (Yojson.Safe.from_file path)
      |> List.map ~f:(fun (k, v) -> k, Yojson.Safe.Util.to_string v))
  in
  let cache = String.Table.create () in
  fun source ->
    Hashtbl.find_or_add cache source ~default:(fun () ->
      let cls =
        match table with
        | Some t ->
          (match List.Assoc.find t source ~equal:String.equal with
           | Some c -> c
           | None ->
             raise (Catalog.Rejected (sprintf "no license class for source %s" source)))
        | None ->
          let args =
            [ "license-class"; source ]
            @ Option.value_map registry ~default:[] ~f:(fun r -> [ "--registry"; r ])
          in
          let r = Proc.run "mmingest" args ~stdin:"" in
          if r.status <> 0
          then
            raise
              (Catalog.Rejected
                 (sprintf "mmingest license-class %s: %s" source (String.strip r.stderr)));
          String.strip r.stdout
      in
      if not (List.mem license_classes cls ~equal:String.equal)
      then raise (Catalog.Rejected (sprintf "unknown license class %s for %s" cls source));
      cls)
;;

let load_search_index path =
  if Stdlib.Sys.file_exists path
  then (
    match Search.load path with
    | Ok idx -> idx
    | Error msg -> failwith msg)
  else Search.create ()
;;

let datalayer =
  Command.basic
    ~summary:"ingest data layer poll logs and gzipped bodies (ingest_datalayer)"
    (let%map_open.Command path = db_flag
     and cas = cas_param
     and live_dir = anon ("LIVE_DIR" %: string)
     and prefix =
       flag "--prefix" (optional_with_default "datalayer" string) ~doc:"P poll log prefix"
     and feeds = flag "--feed" (listed string) ~doc:"FEED only this feed (repeatable)"
     and limit = flag "--limit" (optional int) ~doc:"N stop after N usable polls"
     and feeds_path =
       flag
         "--feeds-file"
         (optional_with_default "venue/sources/datalayer.json" string)
         ~doc:"FILE declared feeds"
     and licenses =
       flag
         "--licenses"
         (optional string)
         ~doc:"FILE JSON object of source -> license class (default: mmingest)"
     and registry =
       flag "--registry" (optional string) ~doc:"FILE sources.toml for mmingest"
     and search_path =
       flag "--search-index" (optional string) ~doc:"FILE search index to update"
     in
     fun () ->
       respond (fun () ->
         let search_index = Option.map search_path ~f:load_search_index in
         Catalog.with_catalog ~path (fun cat ->
           Exn.protect
             ~finally:(fun () ->
               match search_index, search_path with
               | Some idx, Some p -> Search.save idx p
               | _ -> ())
             ~f:(fun () ->
               Datalayer_bridge.ingest
                 ~prefix
                 ?feeds:(Option.some_if (not (List.is_empty feeds)) feeds)
                 ?limit
                 ?search_index
                 ~feeds_path
                 ~license_class:(license_resolver ~licenses ~registry)
                 ~cas
                 cat
                 live_dir
               |> Datalayer_bridge.stats_to_json))))
;;

let hyperliquid =
  Command.basic
    ~summary:"ingest Hyperliquid L2 Parquet / WS JSONL books (ingest_hyperliquid_path)"
    (let%map_open.Command path = db_flag
     and cas = cas_param
     and input = anon ("PATH" %: string)
     and coin = flag "--coin" (optional string) ~doc:"COIN default coin"
     and known_lag_ms =
       flag "--known-lag-ms" (optional_with_default 0 int) ~doc:"MS receipt latency"
     and stride =
       flag "--stride" (optional_with_default 1 int) ~doc:"N keep every Nth book"
     and as_ =
       flag
         "--as"
         (optional (Arg_type.of_alist_exn [ "parquet", `Parquet; "ws", `Ws ]))
         ~doc:"KIND one file as an archive Parquet or a WS JSONL file"
     and source_id = flag "--source-id" (optional string) ~doc:"ID with --as only"
     and license_class =
       flag "--license-class" (optional string) ~doc:"CLASS with --as only"
     in
     fun () ->
       respond (fun () ->
         Catalog.with_catalog ~path (fun cat ->
           match as_ with
           | None ->
             if Option.is_some source_id || Option.is_some license_class
             then failwith "--source-id and --license-class need --as";
             Hyperliquid_bridge.ingest_path ?coin ~known_lag_ms ~stride ~cas cat input
             |> Hyperliquid_bridge.totals_to_json
           | Some `Parquet ->
             Hyperliquid_bridge.ingest_archive_parquet
               ?coin
               ~known_lag_ms
               ~stride
               ?source_id
               ?license_class
               ~cas
               cat
               input
             |> Hyperliquid_bridge.result_to_json
           | Some `Ws ->
             Hyperliquid_bridge.ingest_ws_jsonl
               ?default_coin:coin
               ~known_lag_ms
               ~stride
               ?source_id
               ?license_class
               ~cas
               cat
               input
             |> Hyperliquid_bridge.result_to_json)))
;;

let kernel2_export =
  Command.basic
    ~summary:"stage kernel2 A18 bars from the catalog (export_kernel2_bar_market)"
    ~readme:(fun () ->
      "stdin holds the keyword arguments as one JSON object: see \
       services/catalog/src/kernel2_pod.mli.")
    (let%map_open.Command path = db_flag
     and output_dir = anon ("OUTPUT_DIR" %: string) in
     fun () ->
       respond (fun () ->
         let request =
           Kernel2_pod.request_of_json (Yojson.Safe.from_channel In_channel.stdin)
         in
         Catalog.with_catalog
           ~read_only:(not (String.equal path ":memory:"))
           ~path
           (fun cat ->
              Kernel2_pod.export cat ~output_dir request |> Kernel2_pod.export_to_json)))
;;

let () =
  Command_unix.run
    (Command.group
       ~summary:"OCaml bitemporal catalog, pod views, point-in-time search and adapters"
       [ "replay", replay
       ; "audit", audit
       ; "sql", sql
       ; "datalayer", datalayer
       ; "hyperliquid", hyperliquid
       ; "kernel2-export", kernel2_export
       ])
;;

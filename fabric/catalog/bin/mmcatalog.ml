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
       fabric/catalog/src/replay.mli.")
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

let () =
  Command_unix.run
    (Command.group
       ~summary:"OCaml bitemporal catalog, pod views and point-in-time search"
       [ "replay", replay; "audit", audit; "sql", sql ])
;;

open Core
module Capture_b = Mmfabric.Capture_b

let die ?(code = 1) msg =
  eprintf "error: %s\n" msg;
  exit code
;;

let or_die ?(code = 1) = function
  | Ok x -> x
  | Error msg -> die ~code msg
;;

let parse_ts_arg raw =
  let s = String.strip raw in
  if (not (String.is_empty s)) && String.for_all s ~f:Char.is_digit
  then (
    try Ok (Int64.of_string s) with
    | _ -> Error (sprintf "invalid nanosecond integer: %S" raw))
  else Capture_b.parse_timestamp_utc_ns s
;;

let parse_cutoff_arg raw =
  let s = String.strip raw in
  if String.length s = 10 && Char.(s.[4] = '-' && s.[7] = '-')
  then (
    try Capture_b.monday_cutoff_utc_ns (Date.of_string s) with
    | _ -> Error (sprintf "invalid Monday date for cutoff: %S" raw))
  else parse_ts_arg s
;;

let ctgov_version_to_yojson (v : Capture_b.ctgov_version) =
  `Assoc
    [ "api_version", `String v.api_version; "data_timestamp", `String v.data_timestamp ]
;;

let opt_string_json = function
  | None -> `Null
  | Some s -> `String s
;;

let ctgov_study_to_yojson (s : Capture_b.ctgov_study) =
  `Assoc
    [ "nct_id", `String s.nct_id
    ; "last_update_post_date", `String s.last_update_post_date
    ; "primary_completion_date", opt_string_json s.primary_completion_date
    ; "primary_completion_date_type", opt_string_json s.primary_completion_date_type
    ; "overall_status", `String s.overall_status
    ; "brief_title", `String s.brief_title
    ]
;;

let edgar_entry_to_yojson (e : Capture_b.edgar_entry) =
  `Assoc
    [ "accession", `String e.accession
    ; "cik", `String e.cik
    ; "form", `String e.form
    ; "updated", `String e.updated
    ; "acceptance_datetime", opt_string_json e.acceptance_datetime
    ]
;;

let parse_ctgov_version_cmd =
  Command.basic
    ~summary:"parse a ClinicalTrials.gov /api/v2/version JSON payload from stdin"
    (Command.Param.return (fun () ->
       let raw = In_channel.input_all In_channel.stdin in
       let v = Capture_b.parse_ctgov_version raw |> or_die ~code:2 in
       print_endline (Yojson.Safe.pretty_to_string (ctgov_version_to_yojson v))))
;;

let parse_ctgov_study_cmd =
  Command.basic
    ~summary:"parse a ClinicalTrials.gov v2 study (or --page) JSON payload from stdin"
    (let%map_open.Command page =
       flag "--page" no_arg ~doc:"parse a /api/v2/studies sweep page instead of one study"
     in
     fun () ->
       let raw = In_channel.input_all In_channel.stdin in
       if page
       then (
         let p = Capture_b.parse_ctgov_studies_page raw |> or_die ~code:2 in
         let json =
           `Assoc
             [ "studies", `List (List.map p.studies ~f:ctgov_study_to_yojson)
             ; "next_page_token", opt_string_json p.next_page_token
             ]
         in
         print_endline (Yojson.Safe.pretty_to_string json))
       else (
         let s = Capture_b.parse_ctgov_study raw |> or_die ~code:2 in
         print_endline (Yojson.Safe.pretty_to_string (ctgov_study_to_yojson s))))
;;

let parse_edgar_atom_cmd =
  Command.basic
    ~summary:"parse an SEC EDGAR getcurrent Atom XML feed from stdin"
    (Command.Param.return (fun () ->
       let raw = In_channel.input_all In_channel.stdin in
       let feed = Capture_b.parse_edgar_atom raw |> or_die ~code:2 in
       let json =
         `Assoc
           [ "feed_updated", opt_string_json feed.feed_updated
           ; "entries", `List (List.map feed.entries ~f:edgar_entry_to_yojson)
           ]
       in
       print_endline (Yojson.Safe.pretty_to_string json)))
;;

let print_rows rows =
  List.iter rows ~f:(fun row ->
    print_endline (Yojson.Safe.to_string (Capture_b.ledger_row_to_yojson row)))
;;

let ingest_cmd =
  Command.basic
    ~summary:
      "store raw stdin bytes into CAS and append Study B ledger row(s) with state \
       transition"
    (let%map_open.Command root =
       flag
         "--root"
         (optional_with_default "data/fabric" string)
         ~doc:"DIR fabric CAS root"
     and ledger_path = flag "--ledger" (required string) ~doc:"PATH JSONL ledger file"
     and source_arg =
       flag
         "--source"
         (required string)
         ~doc:"SRC ctgov_version | ctgov_study | ctgov_page | edgar_getcurrent"
     and fetch_start_arg =
       flag "--fetch-start" (required string) ~doc:"TS UTC ns or ISO-8601 timestamp"
     and receipt_complete_arg =
       flag "--receipt-complete" (required string) ~doc:"TS UTC ns or ISO-8601 timestamp"
     and uri_prefix =
       flag "--uri-prefix" (optional string) ~doc:"URI optional CAS URI prefix"
     and level = flag "--level" (optional int) ~doc:"N zstd compression level"
     and http_status =
       flag "--http-status" (optional int) ~doc:"CODE HTTP status (use 404 for missing)"
     and entity_key =
       flag "--entity-key" (optional string) ~doc:"KEY entity key (required for 404)"
     in
     fun () ->
       let lab_fetch_start_utc_ns = parse_ts_arg fetch_start_arg |> or_die ~code:2 in
       let lab_receipt_complete_utc_ns =
         parse_ts_arg receipt_complete_arg |> or_die ~code:2
       in
       let raw = In_channel.input_all In_channel.stdin in
       match http_status with
       | Some 404 ->
         let source = Capture_b.source_of_string source_arg |> or_die ~code:2 in
         let key =
           match entity_key with
           | Some k when not (String.is_empty (String.strip k)) -> String.strip k
           | _ -> die ~code:2 "--entity-key is required when --http-status 404"
         in
         let raw_body = Option.some_if (not (String.is_empty raw)) raw in
         let row, _ =
           Capture_b.capture_http_404
             ?uri_prefix
             ?level
             ?raw_body
             ~root
             ~ledger_path
             ~source
             ~entity_key:key
             ~lab_fetch_start_utc_ns
             ~lab_receipt_complete_utc_ns
             ()
           |> or_die
         in
         print_rows [ row ]
       | Some code when code <> 200 ->
         die ~code:2 (sprintf "unsupported --http-status %d (expected 200 or 404)" code)
       | None | Some 200 ->
         (match source_arg with
          | "ctgov_version" ->
            let row, _ =
              Capture_b.capture_ctgov_version
                ?uri_prefix
                ?level
                ~root
                ~ledger_path
                ~lab_fetch_start_utc_ns
                ~lab_receipt_complete_utc_ns
                raw
              |> or_die
            in
            print_rows [ row ]
          | "ctgov_study" ->
            let row, _ =
              Capture_b.capture_ctgov_study
                ?uri_prefix
                ?level
                ~root
                ~ledger_path
                ~lab_fetch_start_utc_ns
                ~lab_receipt_complete_utc_ns
                raw
              |> or_die
            in
            print_rows [ row ]
          | "ctgov_page" ->
            let rows, _ =
              Capture_b.capture_ctgov_studies_page
                ?uri_prefix
                ?level
                ~root
                ~ledger_path
                ~lab_fetch_start_utc_ns
                ~lab_receipt_complete_utc_ns
                raw
              |> or_die
            in
            print_rows rows
          | "edgar_getcurrent" ->
            let rows, _ =
              Capture_b.capture_edgar_feed
                ?uri_prefix
                ?level
                ~root
                ~ledger_path
                ~lab_fetch_start_utc_ns
                ~lab_receipt_complete_utc_ns
                raw
              |> or_die
            in
            print_rows rows
          | other -> die ~code:2 (sprintf "unknown --source %S" other))
       | _ -> assert false)
;;

let sweep_missing_cmd =
  Command.basic
    ~summary:
      "emit MISSING_OR_WITHDRAWN ledger rows for active entities absent from stdin \
       observed key list"
    (let%map_open.Command ledger_path =
       flag "--ledger" (required string) ~doc:"PATH JSONL ledger file"
     and source_arg =
       flag
         "--source"
         (required string)
         ~doc:"SRC ctgov_version | ctgov_study | edgar_getcurrent"
     and fetch_start_arg =
       flag "--fetch-start" (required string) ~doc:"TS UTC ns or ISO-8601 timestamp"
     and receipt_complete_arg =
       flag "--receipt-complete" (required string) ~doc:"TS UTC ns or ISO-8601 timestamp"
     in
     fun () ->
       let source = Capture_b.source_of_string source_arg |> or_die ~code:2 in
       let lab_fetch_start_utc_ns = parse_ts_arg fetch_start_arg |> or_die ~code:2 in
       let lab_receipt_complete_utc_ns =
         parse_ts_arg receipt_complete_arg |> or_die ~code:2
       in
       let observed_entity_keys =
         In_channel.input_lines In_channel.stdin
         |> List.filter_map ~f:(fun line ->
           let s = String.strip line in
           Option.some_if (not (String.is_empty s)) s)
       in
       let rows =
         Capture_b.capture_sweep_missing
           ~ledger_path
           ~source
           ~observed_entity_keys
           ~lab_fetch_start_utc_ns
           ~lab_receipt_complete_utc_ns
         |> or_die
       in
       print_rows rows)
;;

let check_eligibility_cmd =
  Command.basic
    ~summary:
      "evaluate Study B PIT cutoff and Reg S-T Rule 13 eligibility over ledger rows"
    (let%map_open.Command cutoff_arg =
       flag
         "--cutoff"
         (required string)
         ~doc:"TS UTC ns, ISO-8601 timestamp, or Monday YYYY-MM-DD (10:00 ET)"
     and ledger_path =
       flag "--ledger" (optional string) ~doc:"PATH read ledger file instead of stdin"
     in
     fun () ->
       let cutoff_utc_ns = parse_cutoff_arg cutoff_arg |> or_die ~code:2 in
       let rows =
         match ledger_path with
         | Some path -> Capture_b.read_ledger ~path |> or_die
         | None ->
           In_channel.input_lines In_channel.stdin
           |> List.filter_map ~f:(fun line ->
             let trimmed = String.strip line in
             if String.is_empty trimmed
             then None
             else (
               match Yojson.Safe.from_string trimmed with
               | exception Yojson.Json_error msg -> die ~code:2 msg
               | json -> Some (Capture_b.ledger_row_of_yojson json |> or_die ~code:2)))
       in
       List.iter rows ~f:(fun row ->
         let elig = Capture_b.check_row_eligibility ~cutoff_utc_ns row in
         let verdict =
           match Capture_b.eligibility_to_yojson elig with
           | `Assoc kvs ->
             `Assoc
               ([ "source", `String (Capture_b.source_to_string row.source)
                ; "entity_key", `String row.entity_key
                ; "state", `String (Capture_b.state_to_string row.state)
                ]
                @ kvs)
           | other -> other
         in
         print_endline (Yojson.Safe.to_string verdict)))
;;

let () =
  Command_unix.run
    ~version:"0.1.0"
    (Command.group
       ~summary:"Study B offline prospective capture, CAS/ledger, and Reg S-T CLI"
       [ "parse-ctgov-version", parse_ctgov_version_cmd
       ; "parse-ctgov-study", parse_ctgov_study_cmd
       ; "parse-edgar-atom", parse_edgar_atom_cmd
       ; "ingest", ingest_cmd
       ; "sweep-missing", sweep_missing_cmd
       ; "check-eligibility", check_eligibility_cmd
       ])
;;

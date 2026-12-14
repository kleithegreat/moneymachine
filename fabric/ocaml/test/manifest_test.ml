open! Core
module M = Mmfabric.Manifest

let base =
  {|source_id: src
domain: macro
modality: tabular
storage_tier: local_hot_ducklake
temporal_semantics: append_only
cadence: hourly
|}
;;

let show text =
  match M.of_yaml_string text with
  | Ok t -> print_endline (Yojson.Safe.pretty_to_string (M.to_yojson t))
  | Error errors -> List.iter errors ~f:print_endline
;;

let accepts text = Result.is_ok (M.of_yaml_string text)

let%expect_test "full manifest, as shipped for a forecast source" =
  show
    {|source_id: "polymarket_clob"
domain: "prediction_markets"
modality: "event_log"
storage_tier: "local_hot_ducklake"
temporal_semantics: "append_only"
temporal_polarity: "FCST"
license_class: "PERSONAL_RESEARCH"
retroactive_history_start: "2022-01-01T00:00:00Z"
live_collection_start: 2026-11-27T00:00:00Z
cadence: "realtime_ws"
entity_resolvers:
  - local_key: "condition_id"
    target_node_type: "PREDICTION_MARKET"
    resolver_pipeline: "deterministic_polymarket_condition"
quality_sla:
  max_freshness_lag_hours: 1
  require_raw_cas_hash: true
  reject_future_known_at: true
|};
  [%expect
    {|
    {
      "source_id": "polymarket_clob",
      "domain": "prediction_markets",
      "modality": "event_log",
      "storage_tier": "local_hot_ducklake",
      "temporal_semantics": "append_only",
      "temporal_polarity": "FCST",
      "license_class": "PERSONAL_RESEARCH",
      "retroactive_history_start": "2022-01-01T00:00:00.000000000Z",
      "live_collection_start": "2026-11-27T00:00:00.000000000Z",
      "cadence": "realtime_ws",
      "entity_resolvers": [
        {
          "local_key": "condition_id",
          "target_node_type": "PREDICTION_MARKET",
          "resolver_pipeline": "deterministic_polymarket_condition"
        }
      ],
      "quality_sla": {
        "max_freshness_lag_hours": 1.0,
        "require_raw_cas_hash": true,
        "reject_future_known_at": true
      }
    }
    |}]
;;

let%expect_test "defaults match the Pydantic model" =
  show base;
  [%expect
    {|
    {
      "source_id": "src",
      "domain": "macro",
      "modality": "tabular",
      "storage_tier": "local_hot_ducklake",
      "temporal_semantics": "append_only",
      "temporal_polarity": "OBS",
      "license_class": "PERSONAL_RESEARCH",
      "retroactive_history_start": null,
      "live_collection_start": null,
      "cadence": "hourly",
      "entity_resolvers": [],
      "quality_sla": {
        "max_freshness_lag_hours": null,
        "require_raw_cas_hash": true,
        "reject_future_known_at": true
      }
    }
    |}]
;;

let%expect_test "extra fields are rejected at every level" =
  show (base ^ "unexpected_flag: true\n");
  show (base ^ "quality_sla:\n  max_lag: 3\n");
  show (base ^ "entity_resolvers:\n  - local_key: k\n    target_node_type: T\n");
  [%expect
    {|
    unexpected_flag (line 7): extra inputs are not permitted
    quality_sla.max_lag (line 8): extra inputs are not permitted
    entity_resolvers.0.resolver_pipeline (line 8): field required
    |}]
;;

let%expect_test "every error is reported, with its path" =
  show
    {|source_id: ""
modality: tabular_v2
storage_tier: [local_hot_ducklake]
temporal_semantics: append_only
temporal_polarity: null
cadence: 15
quality_sla:
  max_freshness_lag_hours: 0
  require_raw_cas_hash: "true"
|};
  [%expect
    {|
    source_id (line 1): string should have at least 1 character
    domain (line 1): field required
    modality (line 2): expected one of tabular, event_log, document, document_and_structured_diff, spatial_stream, tensor_virtual, l3_book, got "tabular_v2"
    storage_tier (line 3): expected a string
    temporal_polarity (line 5): null is not allowed
    cadence (line 6): expected a string; YAML reads "15" as another type
    quality_sla.max_freshness_lag_hours (line 8): expected a finite number greater than 0
    quality_sla.require_raw_cas_hash (line 9): expected a YAML boolean (true or false)
    |}]
;;

let%expect_test "YAML 1.1 reads these plain scalars as non-strings, as PyYAML does" =
  List.iter
    [ "cadence: 60"
    ; "cadence: 1:30"
    ; "cadence: 0x1F"
    ; "cadence: 2026-01-01"
    ; "cadence: .inf"
    ; "cadence: ~"
    ; "cadence:"
    ; "cadence: yes"
    ; "cadence: off"
    ; "cadence: 1_000"
    ; "cadence: \"60\""
    ; "cadence: '1:30'"
    ; "cadence: 1d"
    ; "cadence: 15m_to_weekly"
    ; "cadence: y"
    ]
    ~f:(fun line ->
      let text =
        String.substr_replace_first base ~pattern:"cadence: hourly" ~with_:line
      in
      printf "%-24s %s\n" line (if accepts text then "accepted" else "rejected"));
  [%expect
    {|
    cadence: 60              rejected
    cadence: 1:30            rejected
    cadence: 0x1F            rejected
    cadence: 2026-01-01      rejected
    cadence: .inf            rejected
    cadence: ~               rejected
    cadence:                 rejected
    cadence: yes             rejected
    cadence: off             rejected
    cadence: 1_000           rejected
    cadence: "60"            accepted
    cadence: '1:30'          accepted
    cadence: 1d              accepted
    cadence: 15m_to_weekly   accepted
    cadence: y               accepted
    |}]
;;

let%expect_test "freshness lag and booleans" =
  List.iter
    [ "max_freshness_lag_hours: 48"
    ; "max_freshness_lag_hours: 0.5"
    ; "max_freshness_lag_hours: 1_000"
    ; "max_freshness_lag_hours: null"
    ; "max_freshness_lag_hours: 0"
    ; "max_freshness_lag_hours: -1"
    ; "max_freshness_lag_hours: .inf"
    ; "max_freshness_lag_hours: .nan"
    ; "max_freshness_lag_hours: \"48\""
    ; "max_freshness_lag_hours: 0x10"
    ; "require_raw_cas_hash: false"
    ; "require_raw_cas_hash: off"
    ; "require_raw_cas_hash: 0"
    ; "require_raw_cas_hash: null"
    ]
    ~f:(fun line ->
      let text = base ^ "quality_sla:\n  " ^ line ^ "\n" in
      let verdict =
        match M.of_yaml_string text with
        | Ok t -> Sexp.to_string (M.sexp_of_quality_sla t.quality_sla)
        | Error _ -> "rejected"
      in
      printf "%-34s %s\n" line verdict);
  [%expect
    {|
    max_freshness_lag_hours: 48        ((max_freshness_lag_hours(48))(require_raw_cas_hash true)(reject_future_known_at true))
    max_freshness_lag_hours: 0.5       ((max_freshness_lag_hours(0.5))(require_raw_cas_hash true)(reject_future_known_at true))
    max_freshness_lag_hours: 1_000     ((max_freshness_lag_hours(1000))(require_raw_cas_hash true)(reject_future_known_at true))
    max_freshness_lag_hours: null      ((max_freshness_lag_hours())(require_raw_cas_hash true)(reject_future_known_at true))
    max_freshness_lag_hours: 0         rejected
    max_freshness_lag_hours: -1        rejected
    max_freshness_lag_hours: .inf      rejected
    max_freshness_lag_hours: .nan      rejected
    max_freshness_lag_hours: "48"      rejected
    max_freshness_lag_hours: 0x10      rejected
    require_raw_cas_hash: false        ((max_freshness_lag_hours())(require_raw_cas_hash false)(reject_future_known_at true))
    require_raw_cas_hash: off          ((max_freshness_lag_hours())(require_raw_cas_hash false)(reject_future_known_at true))
    require_raw_cas_hash: 0            rejected
    require_raw_cas_hash: null         rejected
    |}]
;;

let%expect_test "timestamps need seconds and an explicit offset" =
  List.iter
    [ "2026-10-28T00:00:00Z"
    ; "2026-10-28T05:30:00+05:30"
    ; "2026-10-27T23:00:00.123456-01:00"
    ; "2000-02-29T00:00:00Z"
    ; "2026-10-28T00:00:00"
    ; "2026-10-28"
    ; "2026-10-28 00:00:00Z"
    ; "2026-10-28T00:00Z"
    ; "2026-10-28T00:00:00+0000"
    ; "2026-10-28T00:00:00.1234567Z"
    ; "2026-02-29T00:00:00Z"
    ; "2026-10-28T24:00:00Z"
    ; "0000-01-01T00:00:00Z"
    ; "1823-11-13T00:00:00Z"
    ; "2116-02-19T00:00:00Z"
    ; "1800-01-01T00:00:00Z"
    ; "1823-11-11T00:00:00Z"
    ; "2116-02-21T00:00:00Z"
    ; "2200-01-01T00:00:00Z"
    ; "9999-12-31T23:59:59Z"
    ]
    ~f:(fun s ->
      printf
        "%-34s %s\n"
        s
        (match M.For_testing.parse_timestamp s with
         | Some t -> Time_ns.to_string_iso8601_basic t ~zone:Time_float.Zone.utc
         | None -> "rejected"));
  [%expect
    {|
    2026-10-28T00:00:00Z               2026-10-28T00:00:00.000000000Z
    2026-10-28T05:30:00+05:30          2026-10-28T00:00:00.000000000Z
    2026-10-27T23:00:00.123456-01:00   2026-10-28T00:00:00.123456000Z
    2000-02-29T00:00:00Z               2000-02-29T00:00:00.000000000Z
    2026-10-28T00:00:00                rejected
    2026-10-28                         rejected
    2026-10-28 00:00:00Z               rejected
    2026-10-28T00:00Z                  rejected
    2026-10-28T00:00:00+0000           rejected
    2026-10-28T00:00:00.1234567Z       rejected
    2026-02-29T00:00:00Z               rejected
    2026-10-28T24:00:00Z               rejected
    0000-01-01T00:00:00Z               rejected
    1823-11-13T00:00:00Z               1823-11-13T00:00:00.000000000Z
    2116-02-19T00:00:00Z               2116-02-19T00:00:00.000000000Z
    1800-01-01T00:00:00Z               rejected
    1823-11-11T00:00:00Z               rejected
    2116-02-21T00:00:00Z               rejected
    2200-01-01T00:00:00Z               rejected
    9999-12-31T23:59:59Z               rejected
    |}]
;;

let%expect_test "YAML features outside the manifest contract" =
  show (base ^ "x: &a 1\n");
  show (base ^ "entity_resolvers: !!seq []\n");
  show (base ^ "---\n" ^ base);
  show (base ^ "cadence: daily\n");
  show "";
  show "- a\n";
  show "source_id: [unclosed\n";
  [%expect
    {|
    line 7: YAML anchors are not supported
    line 7: explicit YAML tags are not supported
    line 7: expected a single document in the stream
    cadence (line 7): duplicate key
    empty document: expected a mapping
    document (line 1): expected a mapping
    invalid YAML: error calling parser: did not find expected ',' or ']' character 0 position 0 returned: 0
    |}]
;;

let with_dir files ~f =
  let dir = Core_unix.mkdtemp (Filename.concat Filename.temp_dir_name "manifest_test") in
  List.iter files ~f:(fun (name, text) ->
    Out_channel.write_all (Filename.concat dir name) ~data:text);
  Exn.protect
    ~f:(fun () -> f dir)
    ~finally:(fun () ->
      List.iter files ~f:(fun (name, _) -> Core_unix.unlink (Filename.concat dir name));
      Core_unix.rmdir dir)
;;

let show_all dir =
  match M.load_all dir with
  | Ok manifests -> print_endline (Yojson.Safe.pretty_to_string (M.summary manifests))
  | Error errors ->
    List.iter errors ~f:(fun e ->
      print_endline (String.substr_replace_all e ~pattern:dir ~with_:"$DIR"))
;;

let%expect_test "directory loading: order, suffixes and duplicate source_id" =
  let other = String.substr_replace_first base ~pattern:"src" ~with_:"a_src" in
  with_dir [ "b.yml", base; "a.yaml", other; "notes.txt", "not yaml: [" ] ~f:show_all;
  with_dir
    [ "dup1.yaml", base; "dup2.yaml", base; "bad.yaml", base ^ "x: 1\n" ]
    ~f:show_all;
  with_dir [] ~f:show_all;
  (match M.load_all "/nonexistent/manifests" with
   | Ok _ -> print_endline "accepted"
   | Error errors -> List.iter errors ~f:print_endline);
  [%expect
    {|
    {
      "count": 2,
      "sources": {
        "a_src": {
          "domain": "macro",
          "modality": "tabular",
          "storage_tier": "local_hot_ducklake",
          "temporal_semantics": "append_only",
          "license_class": "PERSONAL_RESEARCH"
        },
        "src": {
          "domain": "macro",
          "modality": "tabular",
          "storage_tier": "local_hot_ducklake",
          "temporal_semantics": "append_only",
          "license_class": "PERSONAL_RESEARCH"
        }
      }
    }
    $DIR/bad.yaml: x (line 7): extra inputs are not permitted
    duplicate source_id "src" in $DIR/dup2.yaml
    { "count": 0, "sources": {} }
    /nonexistent/manifests: No such file or directory
    |}]
;;

let%expect_test "NUL escapes are refused rather than truncated by the C binding" =
  List.iter
    [ {|cadence: "a\0b"|}
    ; {|cadence: "a\x00b"|}
    ; {|cadence: "a\u0000b"|}
    ; "cadence: a\000b"
    ]
    ~f:(fun line ->
      show (String.substr_replace_first base ~pattern:"cadence: hourly" ~with_:line));
  [%expect
    {|
    NUL characters and \0-style escapes are not supported
    NUL characters and \0-style escapes are not supported
    NUL characters and \0-style escapes are not supported
    NUL characters and \0-style escapes are not supported
    |}]
;;

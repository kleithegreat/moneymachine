(* Pure parts of the adapter ports. End-to-end parity (CAS, mmfabric, zstd)
   is in fabric/tests/test_ocaml_adapters_parity.py; values here were checked
   against CPython 3.13. *)

open Core
open Mmcatalog

let%expect_test "float(str) follows Python's grammar" =
  List.iter
    [ "3000"
    ; " 12 "
    ; "1_000.5"
    ; "1__0"
    ; "_1"
    ; "1_"
    ; ".5"
    ; "5."
    ; "."
    ; "-0"
    ; "+4E-2"
    ; "1e"
    ; "0x10"
    ; "inf"
    ; "-Infinity"
    ; "nan"
    ; ""
    ; "1_0e1_0"
    ]
    ~f:(fun s ->
      printf
        "%S -> %s\n"
        s
        (Option.value_map (Pyval.float_of_string s) ~default:"error" ~f:Pyfmt.float_repr));
  [%expect
    {|
    "3000" -> 3000.0
    " 12 " -> 12.0
    "1_000.5" -> 1000.5
    "1__0" -> error
    "_1" -> error
    "1_" -> error
    ".5" -> 0.5
    "5." -> 5.0
    "." -> error
    "-0" -> -0.0
    "+4E-2" -> 0.04
    "1e" -> error
    "0x10" -> error
    "inf" -> inf
    "-Infinity" -> -inf
    "nan" -> nan
    "" -> error
    "1_0e1_0" -> 100000000000.0
    |}]
;;

let%expect_test "fromtimestamp rounds microseconds half to even" =
  List.iter
    [ 1777636802.123
    ; 0.0000005
    ; 0.0000015
    ; -0.0000005
    ; -1.5
    ; 253402300799.9999995
    ; 253402300800.
    ; -62135596800.
    ; -62135596801.
    ; Float.nan
    ]
    ~f:(fun d ->
      printf
        "%s -> %s\n"
        (Pyfmt.float_repr d)
        (Option.value_map (Pyval.fromtimestamp d) ~default:"error" ~f:Ts.to_iso));
  [%expect
    {|
    1777636802.123 -> 2026-05-01T12:00:02.123000+00:00
    5e-07 -> 1970-01-01T00:00:00+00:00
    1.5e-06 -> 1970-01-01T00:00:00.000002+00:00
    -5e-07 -> 1970-01-01T00:00:00+00:00
    -1.5 -> 1969-12-31T23:59:58.500000+00:00
    253402300800.0 -> error
    253402300800.0 -> error
    -62135596800.0 -> 0001-01-01T00:00:00+00:00
    -62135596801.0 -> error
    nan -> error
    |}]
;;

let%expect_test "UTF-8 decoding replaces maximal invalid subparts" =
  List.iter
    [ "ok"
    ; "a\xffb"
    ; "\xe2\x82"
    ; "\xe2\x82x"
    ; "\xed\xa0\x80"
    ; "\xf0\x9f\x98\x80"
    ; "\xf4\x90\x80\x80"
    ; "\xc0\xaf"
    ]
    ~f:(fun s -> printf "%S\n" (Pyval.decode_replace s));
  [%expect
    {|
    "ok"
    "a\239\191\189b"
    "\239\191\189"
    "\239\191\189x"
    "\239\191\189\239\191\189\239\191\189"
    "\240\159\152\128"
    "\239\191\189\239\191\189\239\191\189\239\191\189"
    "\239\191\189\239\191\189"
    |}];
  print_endline (Pyval.take_codepoints 3 "aé€😀b");
  print_endline (Pyval.take_codepoints 9 "aé");
  [%expect
    {|
    aé€
    aé
    |}]
;;

let%expect_test "str, repr and equality of JSON values" =
  List.iter
    [ `Int 5
    ; `Float 2.
    ; `Bool true
    ; `Null
    ; `List [ `String "a'b"; `Float 1e300 ]
    ; `Assoc [ "k", `Int 1; "k", `Int 2 ]
    ]
    ~f:(fun v ->
      printf "%s | %b %b\n" (Pyval.str v) (Pyval.truthy v) (Pyval.equals_int v 1));
  [%expect
    {|
    5 | true false
    2.0 | true false
    True | true true
    None | false false
    ["a'b", 1e+300] | true false
    {'k': 2} | true false
    |}]
;;

let%expect_test "paths behave like pathlib" =
  List.iter
    [ "a/b/c.jsonl.zst"; "c.jsonl"; "/x/.hidden"; "./d//e/"; "f.parquet" ]
    ~f:(fun p ->
      printf "%s %S %S\n" (Pyval.path_str p) (Pyval.parent_name p) (Pyval.suffix p));
  [%expect
    {|
    a/b/c.jsonl.zst "b" ".zst"
    c.jsonl "" ".jsonl"
    /x/.hidden "x" ""
    d/e "d" ""
    f.parquet "" ".parquet"
    |}]
;;

let%expect_test "json.dumps(indent=2)" =
  print_endline
    (Pyval.dumps_indent2
       (`Assoc
           [ "a", `List []
           ; "b", `Assoc []
           ; "c", `List [ `Int 1; `Assoc [ "d", `String "é" ] ]
           ; "e", `Null
           ]));
  [%expect
    {|
    {
      "a": [],
      "b": {},
      "c": [
        1,
        {
          "d": "\u00e9"
        }
      ],
      "e": null
    }
    |}]
;;

let%expect_test "numeric metrics: sorted paths, short lists, finite leaves, at most 32" =
  let show json =
    Datalayer_bridge.numeric_metrics (Yojson.Safe.from_string json)
    |> List.iter ~f:(fun (k, v) -> printf "%s=%s " k (Pyfmt.float_repr v));
    print_endline ""
  in
  show {|{"gdp": 2.4, "nested": {"cpi": 3.1}, "flag": true, "s": "1"}|};
  show {|[1, [2, NaN, Infinity], {"": 3}]|};
  show
    {|{"long": [1,2,3,4,5,6,7,8,9], "ok": [1,2,3,4,5,6,7,8], "big": 100000000000000000000}|};
  show {|5|};
  show {|{"a": 1, "a": 2}|};
  printf
    "%d\n"
    (List.length
       (Datalayer_bridge.numeric_metrics
          (`List (List.init 8 ~f:(fun _ -> `List (List.init 8 ~f:(fun i -> `Int i)))))));
  [%expect
    {|
    gdp=2.4 nested.cpi=3.1
    [0]=1.0 [1][0]=2.0 [2].=3.0
    big=1e+20 ok[0]=1.0 ok[1]=2.0 ok[2]=3.0 ok[3]=4.0 ok[4]=5.0 ok[5]=6.0 ok[6]=7.0 ok[7]=8.0
    value=5.0
    a=2.0
    32
    |}]
;;

let%expect_test "datalayer timestamps" =
  List.iter
    [ `Int 1777636802000
    ; `Int 1777636802
    ; `Float 1777636802.5
    ; `String "2026-05-01T12:00:02Z"
    ; `Bool true
    ; `Null
    ; `String "x"
    ]
    ~f:(fun v ->
      printf
        "%s\n"
        (Option.value_map
           (Datalayer_bridge.parse_timestamp v)
           ~default:"skip"
           ~f:Ts.to_iso));
  [%expect
    {|
    2026-05-01T12:00:02+00:00
    2026-05-01T12:00:02+00:00
    2026-05-01T12:00:02.500000+00:00
    2026-05-01T12:00:02+00:00
    skip
    skip
    skip
    |}]
;;

let%expect_test "books: receipt-gated known time and Python's skips" =
  let show record =
    match Hyperliquid_bridge.parse_book record ~default_coin:"dflt" ~known_lag_ms:50 with
    | None -> print_endline "skip"
    | Some b ->
      print_s [%sexp (b : Hyperliquid_bridge.book)];
      print_endline (Hyperliquid_bridge.evidence record b ~known_lag_ms:50)
  in
  let frame =
    {|{"recv": 1777629600500, "msg": {"channel": "l2Book", "data": {"coin": "eth", "time": 1777629600000, "levels": [[{"px": "3000", "sz": "4"}], [{"px": "3002", "sz": "5"}]]}}}|}
  in
  show (Line (frame ^ "\n"));
  show (Line {|{"msg": {"channel": "trades", "data": {}}, "recv": 1}|});
  show
    (Line
       {|{"coin": "", "time": 1777629600000, "levels": [[{"px": 1, "sz": 2}], [{"px": 3, "sz": 4}]]}|});
  show
    (Line
       {|{"coin": "", "recv": 1777629599000, "time": 1777629600000, "levels": [[{"px": 1, "sz": 2}], [{"px": 3, "sz": 4}]]}|});
  show
    (Row
       (`Assoc
           [ "time", `Int 1777629600000
           ; "bid_px", `List [ `Float 99. ]
           ; "ask_px", `List [ `Float 101. ]
           ; "mid", `Null
           ]));
  show (Row (`Assoc [ "time", `Int 1777629600000; "recv", `Null; "mid", `Float 100. ]));
  show (Row (`Assoc [ "time", `Float 1777629600000.; "mid", `Float 100. ]));
  [%expect
    {|
    ((symbol ETH) (event 1777629600000000) (known 1777629600550000) (mid 3001)
     (bid_px (3000)) (bid_sz (4)) (ask_px (3002)) (ask_sz (5)))
    {"recv": 1777629600500, "msg": {"channel": "l2Book", "data": {"coin": "eth", "time": 1777629600000, "levels": [[{"px": "3000", "sz": "4"}], [{"px": "3002", "sz": "5"}]]}}}

    skip
    skip
    ((symbol DFLT) (event 1777629600000000) (known 1777629600050000) (mid 2)
     (bid_px (1)) (bid_sz (2)) (ask_px (3)) (ask_sz (4)))
    {"coin": "", "recv": 1777629599000, "time": 1777629600000, "levels": [[{"px": 1, "sz": 2}], [{"px": 3, "sz": 4}]]}
    ((symbol DFLT) (event 1777629600000000) (known 1777629600050000) (mid 100)
     (bid_px (99)) (bid_sz ()) (ask_px (101)) (ask_sz ()))
    {"book": {"ask_px": 101.0, "ask_sz": null, "bid_px": 99.0, "bid_sz": null, "event": "2026-05-01T10:00:00+00:00", "known": "2026-05-01T10:00:00.050000+00:00", "mid": 100.0, "symbol": "DFLT"}, "lag_ms": 50, "recv": null}
    skip
    skip
    |}];
  (match
     Hyperliquid_bridge.parse_book
       (Line {|{"coin": "éth", "recv": 1, "time": 1, "mid": 1}|})
       ~default_coin:"x"
       ~known_lag_ms:0
   with
   | _ -> print_endline "accepted"
   | exception Catalog.Rejected msg -> print_endline msg);
  [%expect {| non-ASCII book symbol 'éth' is not supported |}]
;;

let%expect_test "bars bucket [open, close) and keep the first extreme" =
  let obs t v : Catalog.observation =
    { obs_id = ""
    ; entity_id = ""
    ; source_id = "s"
    ; metric = "mid_px"
    ; value_num = v
    ; value_text = None
    ; unit_ = None
    ; event_time = t * 1000
    ; known_at = t * 1000
    ; revision_id = 1
    ; revision_state = Original
    ; polarity = Obs
    ; quality_score = 1.
    ; license_class = "PUBLIC_DOMAIN"
    ; raw_hash = ""
    }
  in
  Kernel2_pod.bucket_bars
    [ obs 0 (Some 100.)
    ; obs 10_000 (Some 105.)
    ; obs 59_999 (Some 99.)
    ; obs 60_000 (Some 104.)
    ; obs 5 None
    ; obs 120_000 (Some 1.)
    ; obs (-1) (Some 7.)
    ]
    ~start_ms:0
    ~end_ms:120_000
    ~bar_span_ms:60_000
  |> List.iter ~f:(fun b -> print_s [%sexp (b : Kernel2_pod.bar)]);
  [%expect
    {|
    ((time 60000) (open_ 100) (high 105) (low 99) (close 99))
    ((time 120000) (open_ 104) (high 104) (low 104) (close 104))
    |}]
;;

let%expect_test "subprocess pipes neither deadlock nor die on an early exit" =
  let big = String.init 3_000_000 ~f:(fun i -> Char.of_int_exn (i % 251)) in
  let r = Proc.run "cat" [] ~stdin:big in
  printf "%d %b\n" r.status (String.equal r.stdout big);
  let r = Proc.run "true" [] ~stdin:big in
  printf "%d %S\n" r.status r.stdout;
  printf "%b\n" (Option.is_none (Proc.gunzip "not gzip"));
  (match Proc.run "mmcatalog-no-such-tool" [] ~stdin:"" with
   | _ -> print_endline "ran"
   | exception Failure msg -> print_endline msg);
  [%expect
    {|
    0 true
    0 ""
    true
    cannot run mmcatalog-no-such-tool: No such file or directory
    |}]
;;

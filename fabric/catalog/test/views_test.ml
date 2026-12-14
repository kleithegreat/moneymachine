open Core
open Mmcatalog

let%expect_test "timestamps round-trip through the Python isoformat" =
  List.iter
    [ "2026-01-05T13:30:00Z"
    ; "2026-01-05"
    ; "2026-01-05 13:30:00.1234567"
    ; "2026-01-05T13:30+0530"
    ; "1969-12-31T23:59:59.5Z"
    ; "2024-02-29T00:00:00-08:00"
    ]
    ~f:(fun s -> print_endline (Ts.to_iso (Ts.of_iso_exn s)));
  [%expect
    {|
    2026-01-05T13:30:00+00:00
    2026-01-05T00:00:00+00:00
    2026-01-05T13:30:00.123456+00:00
    2026-01-05T08:00:00+00:00
    1969-12-31T23:59:59.500000+00:00
    2024-02-29T08:00:00+00:00
    |}];
  List.iter
    [ "2026-02-30"; "2026-01-05T24:00"; "20260105"; "2026-01-05T13:30:00 +00:00" ]
    ~f:(fun s -> print_s [%sexp (Result.is_error (Ts.of_iso s) : bool)]);
  [%expect
    {|
    true
    true
    true
    true
    |}]
;;

let%expect_test "canonical_uuid matches uuid.uuid5(NAMESPACE_URL, ...)" =
  print_endline (Ids.canonical_uuid [ "entity"; "COUNTRY"; "USA" ]);
  [%expect {| 10f97b3f-95dd-56e9-b8d1-3b580cab27d5 |}]
;;

let%expect_test "blinder is deterministic and redacts names and dates" =
  let blinder = Views.Blinder.create ~salt:"salt-alpha" in
  let a1 = Views.Blinder.entity_alias blinder "uuid-nvda" in
  print_endline a1;
  print_endline
    (Views.Blinder.entity_alias (Views.Blinder.create ~salt:"salt-beta") "uuid-nvda");
  print_endline (Views.Blinder.doc_alias blinder "doc-123");
  print_endline
    (Views.Blinder.redact_text
       blinder
       ~entity_aliases:[ "NVIDIA", a1; "NVDA", a1 ]
       ~extra_terms:[ "TSMC" ]
       "On 2026-04-12T08:00:00Z, NVIDIA (NVDA) expanded capacity at TSMC.");
  [%expect
    {|
    ENT_7046163fd554
    ENT_7488b7ac3449
    DOC_ad510d5cbcad
    On [DATE], ENT_7046163fd554 (ENT_7046163fd554) expanded capacity at TERM_9cad32bc9ea6.
    |}]
;;

let%expect_test "pod view validation" =
  print_s [%sexp (Result.is_ok (Views.create ~min_confidence:0.8 "macro_pod") : bool)];
  print_s
    [%sexp (Views.create ~min_quality:1.5 "bad" : (Views.pod_view, string) Result.t)];
  print_s [%sexp (Views.create "" : (Views.pod_view, string) Result.t)];
  [%expect
    {|
    true
    (Error "min_quality must be in [0.0, 1.0], got 1.5")
    (Error "pod_id must be nonempty")
    |}]
;;

let%expect_test "date masking needs four digits after 19 or 20" =
  let blinder = Views.Blinder.create ~salt:"s" in
  List.iter
    [ "19"
    ; "199"
    ; "page 19"
    ; "COVID-19."
    ; "19.5%"
    ; "1999"
    ; "20"
    ; "2026-04-12 08:00"
    ; "x19990"
    ]
    ~f:(fun text ->
      print_endline (Views.Blinder.redact_text blinder ~entity_aliases:[] text));
  [%expect
    {|
    19
    199
    page 19
    COVID-19.
    19.5%
    [DATE]
    20
    [DATE]
    x19990
    |}]
;;

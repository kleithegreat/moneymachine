(* Ports of fabric/tests/test_catalog.py and the catalog half of test_search.py. *)

open Core
open Mmcatalog

let ts = Ts.of_iso_exn

let artifact data : Catalog.artifact =
  let sha256 = Digestif.SHA256.(to_hex (digest_string data)) in
  { sha256
  ; uri = "cas://sha256/" ^ sha256
  ; byte_size = String.length data
  ; compressed_size = 0
  }
;;

let register cat ~source_id data =
  let a = artifact data in
  Catalog.record_artifact cat a ~source_id ~ingested_at:(ts "2026-01-01T00:00:00Z");
  a.sha256
;;

let values rows =
  List.map rows ~f:(fun (o : Catalog.observation) -> o.value_num)
  |> [%sexp_of: float option list]
  |> print_s
;;

let print_rejected f =
  match f () with
  | (_ : string) -> print_endline "accepted"
  | exception Catalog.Rejected msg -> print_endline msg
;;

let%expect_test "vintages and non-resurrecting retraction" =
  Catalog.with_catalog (fun cat ->
    let h1 = register cat ~source_id:"fred_macro" "v1" in
    let h2 = register cat ~source_id:"fred_macro" "v2" in
    let h3 = register cat ~source_id:"fred_macro" "v3-retract" in
    let eid =
      Catalog.upsert_entity
        cat
        ~entity_type:"COUNTRY"
        ~canonical_name:"USA"
        ~external_ids:[ "iso", "US" ]
        ()
    in
    print_endline eid;
    let add ?value_num ?quality_score ~known_at ~revision_id ~revision_state raw_hash =
      ignore
        (Catalog.add_observation
           cat
           ?value_num
           ?quality_score
           ~entity_id:eid
           ~source_id:"fred_macro"
           ~metric:"payems"
           ~event_time:(ts "2026-01-01T00:00:00Z")
           ~known_at:(ts known_at)
           ~revision_id
           ~revision_state
           ~raw_hash
           ()
         : string)
    in
    add
      ~value_num:150.0
      ~known_at:"2026-01-05T13:30:00Z"
      ~revision_id:1
      ~revision_state:Original
      h1;
    add
      ~value_num:165.0
      ~known_at:"2026-02-05T13:30:00Z"
      ~revision_id:2
      ~revision_state:Restated
      h2;
    add
      ~quality_score:0.0
      ~known_at:"2026-03-01T00:00:00Z"
      ~revision_id:3
      ~revision_state:Retracted
      h3;
    let at s = Catalog.pit_latest cat ~as_of:(ts s) ~entity_id:eid in
    values (at "2026-01-04T00:00:00Z");
    values (at "2026-01-10T00:00:00Z");
    values (at "2026-02-10T00:00:00Z");
    values (at "2026-03-10T00:00:00Z");
    let strict = Views.create_exn ~min_quality:0.9 "strict" in
    values
      (Catalog.pit_latest
         cat
         ~pod_view:strict
         ~as_of:(ts "2026-03-10T00:00:00Z")
         ~entity_id:eid);
    Catalog.revision_diff_observations
      cat
      ~entity_id:eid
      ~metric:"payems"
      ~as_of:(ts "2026-02-10T00:00:00Z")
    |> List.map ~f:(fun ((o : Catalog.observation), d) -> o.revision_id, d)
    |> [%sexp_of: (int * float option) list]
    |> print_s;
    print_s
      [%sexp
        ((Catalog.audit_invariants cat ~now:(ts "2026-03-10T00:00:00Z")).passed : bool)]);
  [%expect
    {|
    10f97b3f-95dd-56e9-b8d1-3b580cab27d5
    ()
    ((150))
    ((165))
    ()
    ()
    ((1 ()) (2 (15)))
    true
    |}]
;;

let%expect_test "OBS vs FCST polarity and the lookahead guard" =
  Catalog.with_catalog (fun cat ->
    let h = register cat ~source_id:"pm_src" "polarity" in
    let eid =
      Catalog.upsert_entity cat ~entity_type:"COMPANY" ~canonical_name:"ACME" ()
    in
    print_rejected (fun () ->
      Catalog.add_observation
        cat
        ~entity_id:eid
        ~source_id:"pm_src"
        ~metric:"revenue"
        ~value_num:10.0
        ~event_time:(ts "2026-05-01T00:00:00Z")
        ~known_at:(ts "2026-04-01T00:00:00Z")
        ~raw_hash:h
        ());
    let add ~polarity ~known_at value_num =
      ignore
        (Catalog.add_observation
           cat
           ~entity_id:eid
           ~source_id:"pm_src"
           ~metric:"approval_prob"
           ~value_num
           ~event_time:(ts "2026-08-01T00:00:00Z")
           ~known_at:(ts known_at)
           ~polarity
           ~raw_hash:h
           ()
         : string)
    in
    add ~polarity:Fcst ~known_at:"2026-04-01T00:00:00Z" 0.72;
    values (Catalog.pit_latest cat ~as_of:(ts "2026-04-10T00:00:00Z") ~entity_id:eid);
    values
      (Catalog.pit_latest
         cat
         ~as_of:(ts "2026-04-10T00:00:00Z")
         ~entity_id:eid
         ~include_fcst:true);
    add ~polarity:Obs ~known_at:"2026-08-01T00:00:00Z" 1.0;
    add ~polarity:Fcst ~known_at:"2026-08-01T00:00:00Z" 0.8;
    Catalog.pit_latest
      cat
      ~as_of:(ts "2026-08-02T00:00:00Z")
      ~entity_id:eid
      ~include_fcst:true
    |> List.map ~f:(fun (o : Catalog.observation) ->
      Catalog.polarity_to_string o.polarity, o.value_num)
    |> [%sexp_of: (string * float option) list]
    |> print_s;
    Catalog.revision_diff_observations cat ~entity_id:eid ~metric:"approval_prob"
    |> List.filter_map ~f:(fun ((o : Catalog.observation), d) ->
      Option.some_if (Catalog.equal_polarity o.polarity Obs) d)
    |> [%sexp_of: float option list]
    |> print_s);
  [%expect
    {|
    causal violation for OBS: known_at 2026-04-01T00:00:00+00:00 < event_time 2026-05-01T00:00:00+00:00
    ()
    ((0.72))
    ((FCST (0.8)) (OBS (1)))
    (())
    |}]
;;

let%expect_test "bitemporal ASOF join and edge validity windows" =
  Catalog.with_catalog (fun cat ->
    let h = register cat ~source_id:"market_src" "asof" in
    let entity name =
      Catalog.upsert_entity cat ~entity_type:"ASSET" ~canonical_name:name ()
    in
    let btc = entity "BTC"
    and eth = entity "ETH"
    and macro = entity "DGS10" in
    let obs entity_id metric value_num event_time known_at =
      ignore
        (Catalog.add_observation
           cat
           ~entity_id
           ~source_id:"market_src"
           ~metric
           ~value_num
           ~event_time:(ts event_time)
           ~known_at:(ts known_at)
           ~raw_hash:h
           ()
         : string)
    in
    obs btc "mid_px" 100_000.0 "2026-05-01T10:00:00Z" "2026-05-01T10:00:01Z";
    obs btc "mid_px" 100_500.0 "2026-05-01T10:05:00Z" "2026-05-01T10:05:01Z";
    obs macro "yield_10y" 4.15 "2026-05-01T09:50:00Z" "2026-05-01T09:55:00Z";
    obs macro "yield_10y" 9.99 "2026-05-01T10:02:00Z" "2026-05-01T11:00:00Z";
    let join ?tolerance_seconds () =
      Catalog.bitemporal_asof_join
        cat
        ?tolerance_seconds
        ~left_entity_id:btc
        ~left_source_id:"market_src"
        ~left_metric:"mid_px"
        ~right_entity_id:macro
        ~right_source_id:"market_src"
        ~right_metric:"yield_10y"
        ~as_of:(ts "2026-05-01T10:10:00Z")
      |> List.map ~f:(fun (r : Catalog.asof_row) -> r.right_value_num)
      |> [%sexp_of: float option list]
      |> print_s
    in
    join ();
    join ~tolerance_seconds:600.0 ();
    ignore
      (Catalog.add_edge
         cat
         ~src_entity_id:btc
         ~dst_entity_id:eth
         ~rel_type:"CORRELATED_CLUSTER"
         ~valid_from:(ts "2026-01-01T00:00:00Z")
         ~valid_to:(ts "2026-06-01T00:00:00Z")
         ~known_at:(ts "2026-01-02T00:00:00Z")
         ~confidence:0.85
         ~source_id:"market_src"
         ~raw_hash:h
         ()
       : string);
    let edges ?pod_view s = List.length (Catalog.pit_edges cat ?pod_view ~as_of:(ts s)) in
    let hi_conf = Views.create_exn ~min_confidence:0.9 "hi_conf" in
    let counts =
      [ edges "2026-05-01T00:00:00Z"
      ; edges "2026-07-01T00:00:00Z"
      ; edges ~pod_view:hi_conf "2026-05-01T00:00:00Z"
      ]
    in
    print_s [%sexp (counts : int list)]);
  [%expect
    {|
    ((4.15) (4.15))
    ((4.15))
    (1 0 0)
    |}]
;;

let%expect_test "shared bytes need a matching source, license and timely receipt" =
  let a = artifact "identical response" in
  let early = ts "2024-02-01T00:00:00Z"
  and late = ts "2024-02-02T00:00:00Z" in
  Catalog.with_catalog (fun cat ->
    let eid =
      Catalog.upsert_entity
        cat
        ~entity_type:"DATA_FEED"
        ~canonical_name:"shared"
        ~updated_at:early
        ()
    in
    ignore
      (Catalog.add_observation
         cat
         ~entity_id:eid
         ~source_id:"alpha"
         ~license_class:"PUBLIC_DOMAIN"
         ~metric:"rate"
         ~event_time:early
         ~known_at:early
         ~raw_hash:a.sha256
         ~value_num:1.0
         ()
       : string);
    let report () =
      let r = Catalog.audit_invariants cat ~now:late in
      print_s
        [%sexp
          (r.passed : bool)
        , (r.unverified_provenance : int)
        , (r.orphan_raw_hash_violations : int)]
    in
    List.iter
      [ "beta", "PUBLIC_DOMAIN", early
      ; "alpha", "RESTRICTED_INTERNAL", early
      ; "alpha", "PUBLIC_DOMAIN", late
      ]
      ~f:(fun (source_id, license_class, ingested_at) ->
        Catalog.record_artifact cat a ~source_id ~license_class ~ingested_at;
        report ());
    for _ = 1 to 2 do
      Catalog.record_artifact
        cat
        a
        ~source_id:"alpha"
        ~license_class:"PUBLIC_DOMAIN"
        ~ingested_at:early
    done;
    report ();
    print_s
      [%sexp ((Catalog.audit_invariants cat ~now:late).counts : (string * int) list)]);
  [%expect
    {|
    (false 1 0)
    (false 1 0)
    (false 1 0)
    (true 0 0)
    ((raw_artifacts 1) (artifact_receipts 4) (entity_updates 1) (dim_entity 1)
     (rel_entity_edge 0) (fact_observations 1) (fact_documents 0)
     (fact_expectations 0))
    |}]
;;

let%expect_test "audit detects an orphan raw hash" =
  Catalog.with_catalog (fun cat ->
    let eid =
      Catalog.upsert_entity cat ~entity_type:"COMPANY" ~canonical_name:"ORPHAN_CORP" ()
    in
    ignore
      (Catalog.add_observation
         cat
         ~entity_id:eid
         ~source_id:"unregistered"
         ~metric:"px"
         ~value_num:1.0
         ~event_time:(ts "2026-01-01T00:00:00Z")
         ~known_at:(ts "2026-01-01T00:01:00Z")
         ~raw_hash:Digestif.SHA256.(to_hex (digest_string "never-registered"))
         ()
       : string);
    let r = Catalog.audit_invariants cat ~now:(ts "2026-01-02T00:00:00Z") in
    print_s [%sexp (r.passed : bool), (r.orphan_raw_hash_violations : int)]);
  [%expect {| (false 1) |}]
;;

let%expect_test "validation messages follow Python" =
  Catalog.with_catalog (fun cat ->
    let eid = Catalog.upsert_entity cat ~entity_type:"COMPANY" ~canonical_name:"X" () in
    let obs ?quality_score ?value_num () =
      Catalog.add_observation
        cat
        ?quality_score
        ?value_num
        ~entity_id:eid
        ~source_id:"s"
        ~metric:"m"
        ~event_time:(ts "2026-01-01")
        ~known_at:(ts "2026-01-02")
        ~raw_hash:"h"
        ()
    in
    print_rejected (fun () -> obs ~quality_score:1.5 ());
    print_rejected (fun () -> obs ~value_num:Float.nan ());
    print_rejected (fun () ->
      Catalog.add_edge
        cat
        ~src_entity_id:eid
        ~dst_entity_id:eid
        ~rel_type:"r"
        ~valid_from:(ts "2026-02-01")
        ~valid_to:(ts "2026-01-01")
        ~known_at:(ts "2026-01-01")
        ~raw_hash:"h"
        ~source_id:"s"
        ());
    match Catalog.pit_latest cat ~as_of:(ts "2026-01-03") ~bar_span_ms:0 with
    | _ -> print_endline "accepted"
    | exception Catalog.Rejected msg -> print_endline msg);
  [%expect
    {|
    quality_score must be finite in [0.0, 1.0], got 1.5
    value_num must be finite, got nan
    valid_to 2026-01-01T00:00:00+00:00 precedes valid_from 2026-02-01T00:00:00+00:00
    choose a positive bar span or an event lag, not both
    |}]
;;

let%expect_test "document diffs and causal search rebuilt from the catalog" =
  Catalog.with_catalog (fun cat ->
    let h = register cat ~source_id:"sec_edgar" "filing" in
    let eid =
      Catalog.upsert_entity cat ~entity_type:"COMPANY" ~canonical_name:"NVDA" ()
    in
    let doc ~known_at ~revision_id body sections =
      Catalog.add_document
        cat
        ~entity_id:eid
        ~source_id:"sec_edgar"
        ~doc_type:"10K"
        ~title:"Supply Constraints"
        ~body_text:body
        ~sections
        ~event_time:(ts "2026-01-10T00:00:00Z")
        ~known_at:(ts known_at)
        ~revision_id
        ~raw_hash:h
        ()
    in
    let d1 =
      doc
        ~known_at:"2026-01-11T00:00:00Z"
        ~revision_id:1
        "TSMC CoWoS packaging capacity expanded materially.\nDemand stays strong."
        [ "risk", "supply"; "mdna", "flat" ]
    in
    let d2 =
      doc
        ~known_at:"2026-02-11T00:00:00Z"
        ~revision_id:2
        "TSMC CoWoS packaging capacity expanded materially.\nDemand softened."
        [ "risk", "supply"; "mdna", "down" ]
    in
    let diff = Catalog.diff_document_versions cat ~doc_ids:[ d1; d2 ] in
    print_endline (Yojson.Safe.pretty_to_string (Catalog.Json.document_diff diff));
    let by_time =
      Catalog.diff_document_versions
        cat
        ~source_id:"sec_edgar"
        ~t_prev:(ts "2026-01-20T00:00:00Z")
        ~t_curr:(ts "2026-02-20T00:00:00Z")
    in
    print_s [%sexp (String.equal by_time.unified_diff diff.unified_diff : bool)];
    (match
       Catalog_search.search cat ~as_of:(ts "2026-01-12T00:00:00Z") "CoWoS packaging"
     with
     | Ok hits -> List.iter hits ~f:(fun (h : Search.hit) -> print_endline h.doc_id)
     | Error e -> print_endline e);
    match Catalog_search.search cat ~as_of:(ts "2026-01-12T00:00:00Z") "   " with
    | Ok _ -> print_endline "accepted"
    | Error e -> print_endline e);
  [%expect
    {|
    {
      "from_doc_id": "46f3df81-bf13-530a-afdf-efa8963bbb39",
      "to_doc_id": "1384689c-610b-57d9-8814-2a54156e0f9a",
      "entity_id": "e946cc48-4030-5be9-91ff-f3071ad57542",
      "source_id": "sec_edgar",
      "doc_type": "10K",
      "unified_diff": "--- 46f3df81-bf13-530a-afdf-efa8963bbb39@2026-01-11T00:00:00+00:00\n+++ 1384689c-610b-57d9-8814-2a54156e0f9a@2026-02-11T00:00:00+00:00\n@@ -1,2 +1,2 @@\n TSMC CoWoS packaging capacity expanded materially.\n-Demand stays strong.\n+Demand softened.",
      "added_lines": [ "Demand softened." ],
      "removed_lines": [ "Demand stays strong." ],
      "section_diffs": { "mdna": { "old": "flat", "new": "down" } }
    }
    true
    46f3df81-bf13-530a-afdf-efa8963bbb39
    search query cannot be empty
    |}]
;;

open! Core
open Mmcatalog

(* Expected values were cross-checked against fabric/search.py running on
   tantivy-py 0.26.0 (glibc 2.42 logf, x86-64 with FMA); see
   [Search_exec.F32.ln]. Lines print: doc_id entity known_at score snippet. *)

let show result =
  match result with
  | Error e -> print_endline ("error: " ^ e)
  | Ok [] -> print_endline "(no hits)"
  | Ok hits ->
    List.iter hits ~f:(fun (h : Search.hit) ->
      printf
        "%s %s %s %.9g '%s'\n"
        h.doc_id
        (Option.value h.entity_id ~default:"None")
        h.known_at
        h.score
        h.snippet)
;;

let ts = Ts.of_iso_exn

let doc
      ?entity_id
      ?(license_class = "PUBLIC_DOMAIN")
      ~doc_id
      ~source_id
      ~doc_type
      ~title
      ~body
      ~known_at
      ~raw_hash
      ()
  : Search.doc
  =
  { doc_id
  ; entity_id
  ; source_id
  ; doc_type
  ; title
  ; body
  ; known_at = ts known_at
  ; raw_hash
  ; license_class
  }
;;

(* fabric/tests/test_search.py, first test. Each [index_document] makes its
   own segment, so the time range is trivially satisfied per segment and adds
   nothing to the score; the source filter adds 1.0. *)
let%expect_test "as_of ceiling, pod filters and reopen" =
  let idx = Search.create () in
  Search.index_document
    idx
    (doc
       ~entity_id:"ent-1"
       ~doc_id:"doc-early"
       ~title:"Biotech Phase 3 Enrollment Complete"
       ~body:"AlphaBio announced completed enrollment for trial NCT001."
       ~source_id:"clinicaltrials_v2"
       ~doc_type:"trial_update"
       ~known_at:"2026-02-01T12:00:00Z"
       ~raw_hash:"early"
       ());
  Search.index_document
    idx
    (doc
       ~entity_id:"ent-1"
       ~doc_id:"doc-future"
       ~title:"Biotech Phase 3 Primary Endpoint Met"
       ~body:"AlphaBio achieved statistical significance in trial NCT001 topline readout."
       ~source_id:"sec_edgar"
       ~doc_type:"8k"
       ~known_at:"2026-06-15T12:00:00Z"
       ~raw_hash:"future"
       ());
  show
    (Search.search idx ~as_of:(ts "2026-03-01T00:00:00Z") "AlphaBio enrollment readout");
  [%expect
    {| doc-early ent-1 2026-02-01T12:00:00+00:00 1.64257097 'AlphaBio announced completed enrollment for trial NCT001' |}];
  let july = ts "2026-07-01T00:00:00Z" in
  show (Search.search idx ~as_of:july "AlphaBio");
  [%expect
    {|
    doc-early ent-1 2026-02-01T12:00:00+00:00 0.192147315 'AlphaBio announced completed enrollment for trial NCT001'
    doc-future ent-1 2026-06-15T12:00:00+00:00 0.1734519 'AlphaBio achieved statistical significance in trial NCT001 topline readout'
    |}];
  let pod_view = Views.create_exn ~allowed_sources:[ "clinicaltrials_v2" ] "ct_only" in
  show (Search.search idx ~pod_view ~as_of:july "AlphaBio");
  [%expect
    {| doc-early ent-1 2026-02-01T12:00:00+00:00 1.19214725 'AlphaBio announced completed enrollment for trial NCT001' |}];
  let path = Stdlib.Filename.temp_file "search" ".jsonl" in
  Search.save idx path;
  (match Search.load path with
   | Ok reopened -> show (Search.search reopened ~as_of:july "significance")
   | Error e -> print_endline e);
  Stdlib.Sys.remove path;
  [%expect
    {| doc-future ent-1 2026-06-15T12:00:00+00:00 0.65942651 'AlphaBio achieved statistical significance in trial NCT001 topline readout' |}]
;;

(* fabric/tests/test_search.py, second test, with [replace_all] standing in
   for [index_from_catalog]. *)
let%expect_test "rebuild from rows and reject an empty query" =
  let idx = Search.create () in
  let n =
    Search.replace_all
      idx
      [ doc
          ~entity_id:"ent-nvda"
          ~license_class:"PERSONAL_RESEARCH"
          ~doc_id:"doc-nvda"
          ~source_id:"sec_edgar"
          ~doc_type:"10K"
          ~title:"Supply Constraints"
          ~body:"TSMC CoWoS packaging capacity expanded materially."
          ~known_at:"2026-01-11T00:00:00Z"
          ~raw_hash:(String.concat (List.init 32 ~f:(fun _ -> "ab")))
          ()
      ]
  in
  print_s [%sexp (n : int)];
  let as_of = ts "2026-01-12T00:00:00Z" in
  show (Search.search idx ~as_of "CoWoS packaging");
  show (Search.search idx ~as_of "   ");
  [%expect
    {|
    1
    doc-nvda ent-nvda 2026-01-11T00:00:00+00:00 0.575364232 'TSMC CoWoS packaging capacity expanded materially'
    error: search query cannot be empty
    |}]
;;

let corpus () =
  let d ?entity_id ~doc_id ~source_id ~doc_type ~title ~body ~known_at () =
    doc
      ?entity_id
      ~license_class:
        (if String.( < ) doc_id "c" then "PUBLIC_DOMAIN" else "PERSONAL_RESEARCH")
      ~doc_id
      ~source_id
      ~doc_type
      ~title
      ~body
      ~known_at
      ~raw_hash:("h-" ^ doc_id)
      ()
  in
  let repeat s n = String.concat (List.init n ~f:(fun _ -> s)) in
  let same_body = "Capacity expanded. Supply constraints remain on CoWoS capacity." in
  [ d
      ~entity_id:"ent-1"
      ~doc_id:"a"
      ~source_id:"sec_edgar"
      ~doc_type:"10K"
      ~title:"Capacity update"
      ~body:same_body
      ~known_at:"2026-03-01T00:00:00Z"
      ()
  ; d
      ~doc_id:"b"
      ~source_id:"news"
      ~doc_type:"8k"
      ~title:"Capacity update"
      ~body:same_body
      ~known_at:"2026-03-01T00:00:00Z"
      ()
  ; d
      ~entity_id:"ent-2"
      ~doc_id:"c"
      ~source_id:"news"
      ~doc_type:"10K"
      ~title:"Long filing"
      ~body:
        (repeat "Quarterly filing. " 12
         ^ "Supply constraints eased as TSMC capacity grew; capacity guidance raised. "
         ^ repeat "Boilerplate text. " 10)
      ~known_at:"2026-03-02T00:00:00.250000Z"
      ()
  ; d
      ~entity_id:"ent-2"
      ~doc_id:"d"
      ~source_id:"sec_edgar"
      ~doc_type:"8k"
      ~title:"İstanbul Straße ΣΊΣΥΦΟΣ"
      ~body:"Delay: STRASSE vs straße; istanbul plant (ΣΊΣΥΦΟΣ) capacity delay."
      ~known_at:"2026-03-03T00:00:00Z"
      ()
  ; d
      ~doc_id:"e"
      ~source_id:"sec_edgar"
      ~doc_type:"10K"
      ~title:""
      ~body:""
      ~known_at:"2026-09-01T00:00:00Z"
      ()
  ]
;;

(* One segment holding a document after [as_of], so the time range adds 1.0
   to every score; equal scores keep insertion order; the snippet is the best
   150-byte window of the body. *)
let%expect_test "ranking, phrases, filters and query errors" =
  let idx = Search.create () in
  ignore (Search.replace_all idx (corpus ()) : int);
  let as_of = ts "2026-06-01T00:00:00Z" in
  let run ?top_k ?pod_view ?doc_types ?entity_ids q =
    show (Search.search idx ?top_k ?pod_view ?doc_types ?entity_ids ~as_of q)
  in
  run {|capacity "supply constraints" -delay|};
  [%expect
    {|
    a ent-1 2026-03-01T00:00:00+00:00 3.64753938 'Capacity expanded. Supply constraints remain on CoWoS capacity'
    b None 2026-03-01T00:00:00+00:00 3.64753938 'Capacity expanded. Supply constraints remain on CoWoS capacity'
    c ent-2 2026-03-02T00:00:00.250000+00:00 1.77741528 'Quarterly filing. Quarterly filing. Quarterly filing. Quarterly filing. Supply constraints eased as TSMC capacity grew; capacity guidance raised'
    |}];
  run "straße İSTANBUL σίσυφος";
  [%expect
    {| d ent-2 2026-03-03T00:00:00+00:00 4.86099005 'Delay: STRASSE vs straße; istanbul plant (ΣΊΣΥΦΟΣ) capacity delay' |}];
  run ~top_k:1 "CoWoS";
  [%expect
    {| a ent-1 2026-03-01T00:00:00+00:00 2.09701872 'Capacity expanded. Supply constraints remain on CoWoS capacity' |}];
  run ~doc_types:[ "8k" ] "capacity";
  run ~entity_ids:[ "__NONE__" ] "capacity";
  [%expect
    {|
    b None 2026-03-01T00:00:00+00:00 3.29674482 'Capacity expanded. Supply constraints remain on CoWoS capacity'
    d ent-2 2026-03-03T00:00:00+00:00 2.34915614 'Delay: STRASSE vs straße; istanbul plant (ΣΊΣΥΦΟΣ) capacity delay'
    b None 2026-03-01T00:00:00+00:00 3.29674482 'Capacity expanded. Supply constraints remain on CoWoS capacity'
    |}];
  run ~pod_view:(Views.create_exn ~allowed_licenses:[] "p") "capacity";
  run ~top_k:0 "capacity";
  [%expect
    {|
    (no hits)
    (no hits)
    |}];
  (* tantivy-py accepts field queries; this port does not. *)
  run "title:capacity";
  run "-capacity";
  run {|"capacity|};
  [%expect
    {|
    error: unsupported query syntax: character ':'
    error: Invalid query: Only excluding terms given
    error: Syntax Error: "capacity
    |}]
;;

(* The replaced document stays in the first segment as a deleted document
   and still counts in N, document frequencies and average lengths. *)
let%expect_test "index_document after replace_all keeps deleted statistics" =
  let idx = Search.create () in
  let docs = corpus () in
  ignore (Search.replace_all idx docs : int);
  let a = List.hd_exn docs in
  Search.index_document
    idx
    { a with body = "Capacity expanded again."; known_at = ts "2026-03-05T00:00:00Z" };
  show (Search.search idx ~as_of:(ts "2026-06-01T00:00:00Z") "capacity expanded");
  [%expect
    {|
    b None 2026-03-01T00:00:00+00:00 2.87840343 'Capacity expanded. Supply constraints remain on CoWoS capacity'
    a ent-1 2026-03-05T00:00:00+00:00 2.04084539 'Capacity expanded again'
    d ent-2 2026-03-03T00:00:00+00:00 1.28031981 'Delay: STRASSE vs straße; istanbul plant (ΣΊΣΥΦΟΣ) capacity delay'
    c ent-2 2026-03-02T00:00:00.250000+00:00 1.181198 'Quarterly filing. Quarterly filing. Quarterly filing. Quarterly filing. Supply constraints eased as TSMC capacity grew; capacity guidance raised'
    |}];
  print_s [%sexp (List.map (Search.documents idx) ~f:(fun d -> d.doc_id) : string list)];
  [%expect {| (b c d e a) |}]
;;

(* glibc's logf is not correctly rounded: ln(1.5254238f) is 0x3ed83411, one
   ulp below the nearest float. Rust's f32::ln inherits this. *)
let%expect_test "f32 ln matches glibc logf" =
  let x = Int32.float_of_bits 0x3fc34116l in
  printf "%.9g %lx\n" x (Int32.bits_of_float (Search_exec.Private.ln x));
  [%expect {| 1.52542377 3ed83411 |}]
;;

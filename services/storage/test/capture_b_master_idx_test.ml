open Core
module Capture_b = Mmfabric.Capture_b

(* Synthetic fixtures only: invented CIKs, accessions and companies, dated before the forward window. *)

let ts s = Capture_b.parse_timestamp_utc_ns s |> Result.ok_or_failwith
let et ns = Capture_b.format_et_iso ns

let daily_index =
  String.concat
    ~sep:"\r\n"
    [ "Description:           Daily Index of EDGAR Dissemination Feed by Company Name"
    ; "Last Data Received:    October 19, 2026"
    ; "Comments:              webmaster@sec.gov"
    ; "Anonymous FTP:         ftp://ftp.sec.gov/edgar/"
    ; " "
    ; " "
    ; "CIK|Company Name|Form Type|Date Filed|File Name"
    ; "--------------------------------------------------------------------------------"
    ; "1000001|ALPHA THERAPEUTICS \
       INC|8-K|20261019|edgar/data/1000001/0001000001-26-000011.txt"
    ; "1000002|BETA BIO|PHARMA \
       CORP|10-Q|20261019|edgar/data/1000002/0000950170-26-000222.txt"
    ; "1000003|GAMMA HOLDINGS \
       LLC|8-K|20261019|edgar/data/1000003/0000950170-26-000333.txt"
    ; "1000004|GAMMA OPERATING \
       CO|8-K|20261019|edgar/data/1000004/0000950170-26-000333.txt"
    ; "1000005|DELTA INSIDER JANE|4|20261019|edgar/data/1000005/0001000005-26-000055.txt"
    ; "1000006|EPSILON MEDICAL \
       INC|10-K/A|20261019|edgar/data/1000006/0001000006-26-000066.txt"
    ; ""
    ]
;;

let print_rows (idx : Capture_b.master_index) =
  printf
    "last_data_received=%s rows=%d\n"
    (Option.value_map idx.last_data_received ~default:"none" ~f:Date.to_string)
    (List.length idx.rows);
  List.iter idx.rows ~f:(fun (r : Capture_b.master_index_row) ->
    printf
      "%s|%s|%s|%s|%s\n"
      r.cik
      r.company
      r.form
      (Date.to_string r.date_filed)
      r.accession)
;;

let%expect_test "parse a daily master index (YYYYMMDD, CRLF, '|' in a company name)" =
  print_rows (Capture_b.parse_master_index daily_index |> Result.ok_or_failwith);
  [%expect
    {|
    last_data_received=2026-10-19 rows=6
    0001000001|ALPHA THERAPEUTICS INC|8-K|2026-10-19|0001000001-26-000011
    0001000002|BETA BIO|PHARMA CORP|10-Q|2026-10-19|0000950170-26-000222
    0001000003|GAMMA HOLDINGS LLC|8-K|2026-10-19|0000950170-26-000333
    0001000004|GAMMA OPERATING CO|8-K|2026-10-19|0000950170-26-000333
    0001000005|DELTA INSIDER JANE|4|2026-10-19|0001000005-26-000055
    0001000006|EPSILON MEDICAL INC|10-K/A|2026-10-19|0001000006-26-000066
    |}]
;;

let%expect_test "parse a full-index master.idx (YYYY-MM-DD dates)" =
  let raw =
    {|Description:           Master Index of EDGAR Dissemination Feed
Last Data Received:    October 16, 2026
Comments:              webmaster@sec.gov
Anonymous FTP:         ftp://ftp.sec.gov/edgar/




CIK|Company Name|Form Type|Date Filed|File Name
--------------------------------------------------------------------------------
1000001|ALPHA THERAPEUTICS INC|10-Q|2026-10-01|edgar/data/1000001/0001000001-26-000009.txt
42|ZETA TRUST|8-K|2026-10-16|edgar/data/42/0000000042-26-000001.txt
|}
  in
  print_rows (Capture_b.parse_master_index raw |> Result.ok_or_failwith);
  [%expect
    {|
    last_data_received=2026-10-16 rows=2
    0001000001|ALPHA THERAPEUTICS INC|10-Q|2026-10-01|0001000001-26-000009
    0000000042|ZETA TRUST|8-K|2026-10-16|0000000042-26-000001
    |}]
;;

let%expect_test "malformed master indexes fail closed with a line number" =
  let header =
    "CIK|Company Name|Form Type|Date Filed|File Name\n--------------------------------\n"
  in
  let cases =
    [ "no header", "1000001|A|8-K|20261019|edgar/data/1000001/0001000001-26-000011.txt\n"
    ; ( "no rule"
      , "CIK|Company Name|Form Type|Date Filed|File Name\n\
         1000001|A|8-K|20261019|edgar/data/1000001/0001000001-26-000011.txt\n" )
    ; "bad received date", "Last Data Received:    Octember 19, 2026\n" ^ header
    ; "short row", header ^ "1000001|A|20261019|edgar/data/1000001/x.txt\n"
    ; ( "bad CIK"
      , header
        ^ "10000011234|A|8-K|20261019|edgar/data/1000001/0001000001-26-000011.txt\n" )
    ; ( "bad date"
      , header ^ "1000001|A|8-K|20261032|edgar/data/1000001/0001000001-26-000011.txt\n" )
    ; ( "empty form"
      , header ^ "1000001|A||20261019|edgar/data/1000001/0001000001-26-000011.txt\n" )
    ; ( "path CIK differs"
      , header ^ "1000001|A|8-K|20261019|edgar/data/1000009/0001000001-26-000011.txt\n" )
    ; ( "bad accession"
      , header ^ "1000001|A|8-K|20261019|edgar/data/1000001/0001000001-26-00001.txt\n" )
    ; ( "not edgar/data"
      , header ^ "1000001|A|8-K|20261019|edgar/vprr/1000001/0001000001-26-000011.txt\n" )
    ; ( "duplicate row"
      , header
        ^ "1000001|A|8-K|20261019|edgar/data/1000001/0001000001-26-000011.txt\n\
           1000001|A|8-K|20261019|edgar/data/1000001/0001000001-26-000011.txt\n" )
    ]
  in
  List.iter cases ~f:(fun (name, raw) ->
    match Capture_b.parse_master_index raw with
    | Ok _ -> printf "%s: accepted\n" name
    | Error msg -> printf "%s: %s\n" name msg);
  [%expect
    {|
    no header: missing master index header "CIK|Company Name|Form Type|Date Filed|File Name"
    no rule: line 2: expected a dashed rule after the header
    bad received date: line 1: invalid date: "    Octember 19, 2026"
    short row: line 3: expected 5 '|'-separated fields, got 4
    bad CIK: line 3: invalid CIK "10000011234"
    bad date: line 3: invalid ISO date: "2026-10-32"
    empty form: line 3: empty form type
    path CIK differs: line 3: file name CIK differs from row CIK 0001000001: "edgar/data/1000009/0001000001-26-000011.txt"
    bad accession: line 3: file name is not edgar/data/<CIK>/<accession>.txt: "edgar/data/1000001/0001000001-26-00001.txt"
    not edgar/data: line 3: file name is not edgar/data/<CIK>/<accession>.txt: "edgar/vprr/1000001/0001000001-26-000011.txt"
    duplicate row: duplicate master index row for 0001000001-26-000011, CIK 0001000001
    |}]
;;

let%expect_test "Reg S-T Rule 13 deemed filing dates (17:30 and 22:00 ET deadlines)" =
  let show form acc =
    printf
      "%-5s accepted %s -> filed %s\n"
      form
      (et (ts acc))
      (Date.to_string (Capture_b.reg_st_deemed_filing_date ~form (ts acc)))
  in
  (* Fri 2026-10-09 precedes Columbus Day, Mon 2026-10-12. *)
  show "8-K" "2026-10-09T17:30:00-04:00";
  show "8-K" "2026-10-09T17:30:00.000000001-04:00";
  show "10-Q" "2026-10-10T11:00:00-04:00";
  show "4" "2026-10-16T21:59:59-04:00";
  show "4/A" "2026-10-16T22:00:01-04:00";
  show "40-F" "2026-10-16T21:00:00-04:00";
  (* EST: Fri 2026-03-06, before the 2026-03-08 change to EDT. *)
  show "10-K" "2026-03-06T22:31:00Z";
  show "10-K" "2026-03-06T22:29:59Z";
  [%expect
    {|
    8-K   accepted 2026-10-09T17:30:00-04:00 -> filed 2026-10-09
    8-K   accepted 2026-10-09T17:30:00.000000001-04:00 -> filed 2026-10-13
    10-Q  accepted 2026-10-10T11:00:00-04:00 -> filed 2026-10-13
    4     accepted 2026-10-16T21:59:59-04:00 -> filed 2026-10-16
    4/A   accepted 2026-10-16T22:00:01-04:00 -> filed 2026-10-19
    40-F  accepted 2026-10-16T21:00:00-04:00 -> filed 2026-10-19
    10-K  accepted 2026-03-06T17:31:00-05:00 -> filed 2026-03-09
    10-K  accepted 2026-03-06T17:29:59-05:00 -> filed 2026-03-06
    |}]
;;

let%test_unit "getcurrent type matching is a case-insensitive prefix" =
  let m type_ form = Capture_b.getcurrent_type_matches ~type_ form in
  assert (m "8-K" "8-K");
  assert (m "8-K" "8-k/a");
  assert (m "10-K" "10-KT");
  assert (not (m "10-K" "10-Q"));
  assert (not (m "8-K" "18-K"))
;;

let edgar_row
      ~receipt
      ?(state = Capture_b.Modified)
      ~accession
      ~form
      ~updated
      ?acceptance
      ()
  : Capture_b.ledger_row
  =
  { lab_fetch_start_utc_ns = Int64.(ts receipt - 500_000_000L)
  ; lab_receipt_complete_utc_ns = ts receipt
  ; source = Edgar_getcurrent
  ; entity_key = accession
  ; sha256_raw = Some (String.make 64 'a')
  ; state
  ; summary =
      Summary_edgar_entry
        { accession; cik = "0001000001"; form; updated; acceptance_datetime = acceptance }
  }
;;

let ledger =
  [ (* Seen twice: the earlier receipt wins. *)
    edgar_row
      ~receipt:"2026-10-19T13:02:30Z"
      ~accession:"0001000001-26-000011"
      ~form:"8-K"
      ~updated:"2026-10-19T09:01:10-04:00"
      ~acceptance:"20261019090110"
      ()
  ; edgar_row
      ~receipt:"2026-10-19T13:01:30Z"
      ~accession:"0001000001-26-000011"
      ~form:"8-K"
      ~updated:"2026-10-19T09:01:10-04:00"
      ~acceptance:"20261019090110"
      ()
  ; (* Accepted after 17:30 on Friday: Rule 13 holds it until Monday 06:00 ET. *)
    edgar_row
      ~receipt:"2026-10-16T21:46:00Z"
      ~accession:"0000950170-26-000333"
      ~form:"8-K"
      ~updated:"2026-10-16T17:45:00-04:00"
      ~acceptance:"2026-10-16T17:45:00-04:00"
      ()
  ; (* Accepted Monday 18:00, deemed filed Tuesday, yet indexed under Monday. *)
    edgar_row
      ~receipt:"2026-10-19T22:01:00Z"
      ~accession:"0001000006-26-000066"
      ~form:"10-K/A"
      ~updated:"2026-10-19T18:00:00-04:00"
      ~acceptance:"20261019180000"
      ()
  ; (* In the feed on Monday, missing from Monday's index. *)
    edgar_row
      ~receipt:"2026-10-19T15:30:00Z"
      ~accession:"0001000007-26-000077"
      ~form:"10-Q"
      ~updated:"2026-10-19T11:29:00-04:00"
      ()
  ; (* Deemed filed Friday: outside this index, so not reconciled. *)
    edgar_row
      ~receipt:"2026-10-16T14:00:00Z"
      ~accession:"0001000008-26-000088"
      ~form:"8-K"
      ~updated:"2026-10-16T09:59:00-04:00"
      ()
  ; (* Not a present sighting. *)
    edgar_row
      ~receipt:"2026-10-19T14:00:00Z"
      ~state:Missing_or_withdrawn
      ~accession:"0001000009-26-000099"
      ~form:"8-K"
      ~updated:"2026-10-19T09:30:00-04:00"
      ()
  ; (* An untracked form in the feed is ignored on both sides. *)
    edgar_row
      ~receipt:"2026-10-19T14:10:00Z"
      ~accession:"0001000010-26-000100"
      ~form:"S-1"
      ~updated:"2026-10-19T10:05:00-04:00"
      ()
  ]
;;

let print_finding = function
  | Capture_b.Seen { filing; first_receipt_utc_ns; effective_public_utc_ns } ->
    printf
      "seen     %s %s ciks=%s receipt=%s public=%s\n"
      filing.accession
      filing.form
      (String.concat ~sep:"," filing.ciks)
      (et first_receipt_utc_ns)
      (et effective_public_utc_ns)
  | Missed_by_feed { filing; recovered_public_utc_ns } ->
    printf
      "missed   %s %s filed=%s public=%s\n"
      filing.accession
      filing.form
      (Date.to_string filing.date_filed)
      (et recovered_public_utc_ns)
  | Filing_date_mismatch { filing; expected_date_filed; first_receipt_utc_ns } ->
    printf
      "mismatch %s %s indexed=%s rule13=%s receipt=%s\n"
      filing.accession
      filing.form
      (Date.to_string filing.date_filed)
      (Date.to_string expected_date_filed)
      (et first_receipt_utc_ns)
  | Absent_from_index { sighting; deemed_filing_date } ->
    printf
      "absent   %s %s deemed=%s receipt=%s\n"
      sighting.entry.accession
      sighting.entry.form
      (Date.to_string deemed_filing_date)
      (et sighting.first_receipt_utc_ns)
;;

let%expect_test "reconcile a daily index against getcurrent sightings" =
  let index = Capture_b.parse_master_index daily_index |> Result.ok_or_failwith in
  let sightings = Capture_b.feed_sightings_of_ledger ledger |> Result.ok_or_failwith in
  printf "sightings=%d\n" (List.length sightings);
  let r =
    Capture_b.reconcile_master_index
      ~tracked_types:[ "8-K"; "10-Q"; "10-K" ]
      ~index_receipt_utc_ns:(ts "2026-10-20T03:15:00Z")
      index
      sightings
    |> Result.ok_or_failwith
  in
  printf
    "covered=%s off_calendar=%d tracked=%d seen=%d missed=%d mismatches=%d absent=%d\n"
    (String.concat ~sep:"," (List.map r.covered_dates ~f:Date.to_string))
    (List.length r.off_calendar_dates)
    r.tracked_filings
    r.seen
    r.missed
    r.date_mismatches
    r.absent_from_index;
  List.iter r.findings ~f:print_finding;
  (* Order-free, and a later duplicate sighting does not displace the earliest. *)
  let late_duplicate =
    List.map sightings ~f:(fun (s : Capture_b.feed_sighting) ->
      { s with first_receipt_utc_ns = Int64.(s.first_receipt_utc_ns + 60_000_000_000L) })
  in
  let r' =
    Capture_b.reconcile_master_index
      ~tracked_types:[ "8-K"; "10-Q"; "10-K" ]
      ~index_receipt_utc_ns:(ts "2026-10-20T03:15:00Z")
      index
      (late_duplicate @ List.rev sightings)
    |> Result.ok_or_failwith
  in
  printf "order_free=%b\n" (Capture_b.equal_reconciliation r r');
  [%expect
    {|
    sightings=6
    covered=2026-10-19 off_calendar=0 tracked=4 seen=2 missed=1 mismatches=1 absent=1
    missed   0000950170-26-000222 10-Q filed=2026-10-19 public=2026-10-19T23:15:00-04:00
    seen     0000950170-26-000333 8-K ciks=0001000003,0001000004 receipt=2026-10-16T17:46:00-04:00 public=2026-10-19T06:00:00-04:00
    seen     0001000001-26-000011 8-K ciks=0001000001 receipt=2026-10-19T09:01:30-04:00 public=2026-10-19T09:01:30-04:00
    mismatch 0001000006-26-000066 10-K/A indexed=2026-10-19 rule13=2026-10-20 receipt=2026-10-19T18:01:00-04:00
    absent   0001000007-26-000077 10-Q deemed=2026-10-19 receipt=2026-10-19T11:30:00-04:00
    order_free=true
    |}]
;;

let%expect_test "an index received before 06:00 ET on its date is a clock fault" =
  let index = Capture_b.parse_master_index daily_index |> Result.ok_or_failwith in
  let show receipt =
    match
      Capture_b.reconcile_master_index
        ~tracked_types:[ "8-K" ]
        ~index_receipt_utc_ns:(ts receipt)
        index
        []
    with
    | Ok r -> printf "ok missed=%d\n" r.missed
    | Error msg -> print_endline msg
  in
  show "2026-10-19T09:59:59Z";
  show "2026-10-19T10:00:00Z";
  [%expect
    {|
    index received at 2026-10-19T09:59:59Z, before 06:00 ET on 2026-10-19, its latest filing date
    ok missed=2
    |}]
;;

let%expect_test "off-calendar dates and disagreeing co-registrant rows" =
  let header = "CIK|Company Name|Form Type|Date Filed|File Name\n-----\n" in
  let holiday =
    header ^ "1000001|A|8-K|20261012|edgar/data/1000001/0001000001-26-000011.txt\n"
  in
  let index = Capture_b.parse_master_index holiday |> Result.ok_or_failwith in
  let r =
    Capture_b.reconcile_master_index
      ~tracked_types:[ "8-K" ]
      ~index_receipt_utc_ns:(ts "2026-10-13T03:00:00Z")
      index
      []
    |> Result.ok_or_failwith
  in
  printf
    "off_calendar=%s\n"
    (String.concat ~sep:"," (List.map r.off_calendar_dates ~f:Date.to_string));
  let disagree =
    header
    ^ "1000001|A|8-K|20261019|edgar/data/1000001/0000950170-26-000333.txt\n\
       1000002|B|8-K/A|20261019|edgar/data/1000002/0000950170-26-000333.txt\n"
  in
  let index = Capture_b.parse_master_index disagree |> Result.ok_or_failwith in
  (match
     Capture_b.reconcile_master_index
       ~tracked_types:[ "8-K" ]
       ~index_receipt_utc_ns:(ts "2026-10-20T03:00:00Z")
       index
       []
   with
   | Ok _ -> print_endline "accepted"
   | Error msg -> print_endline msg);
  [%expect
    {|
    off_calendar=2026-10-12
    master index rows for 0000950170-26-000333 disagree on form or date filed (8-K 2026-10-19, 8-K/A 2026-10-19)
    |}]
;;

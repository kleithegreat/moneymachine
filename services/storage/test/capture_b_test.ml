open Core
module Capture_b = Mmfabric.Capture_b

let with_temp_dir f =
  let base =
    Filename.concat
      Filename.temp_dir_name
      (sprintf
         "mmfabric-capb-%d-%f"
         (Core_unix.getpid () |> Pid.to_int)
         (Core_unix.gettimeofday ()))
  in
  Core_unix.mkdir_p base;
  Exn.protect
    ~f:(fun () -> f base)
    ~finally:(fun () ->
      ignore
        (Core_unix.system (sprintf "rm -rf %s" (Filename.quote base))
         : Core_unix.Exit_or_signal.t))
;;

let ts s = Capture_b.parse_timestamp_utc_ns s |> Result.ok_or_failwith

let ctgov_version_json =
  {|{"apiVersion": "2.0.5", "dataTimestamp": "2026-10-19T13:45:00Z"}|}
;;

let ctgov_study_v1 =
  {|{
  "protocolSection": {
    "identificationModule": {
      "nctId": "NCT04123456",
      "briefTitle": "Randomized Phase 3 Study of Compound B in Oncology"
    },
    "statusModule": {
      "overallStatus": "ACTIVE_NOT_RECRUITING",
      "primaryCompletionDateStruct": {
        "date": "2026-11-30",
        "type": "ESTIMATED"
      },
      "lastUpdatePostDateStruct": {
        "date": "2026-10-19",
        "type": "ACTUAL"
      }
    }
  },
  "hasResults": false
}|}
;;

let ctgov_study_v2 =
  {|{
  "protocolSection": {
    "identificationModule": {
      "nctId": "NCT04123456",
      "briefTitle": "Randomized Phase 3 Study of Compound B in Oncology"
    },
    "statusModule": {
      "overallStatus": "ACTIVE_NOT_RECRUITING",
      "primaryCompletionDateStruct": {
        "date": "2027-03-15",
        "type": "ESTIMATED"
      },
      "lastUpdatePostDateStruct": {
        "date": "2026-10-26",
        "type": "ACTUAL"
      }
    }
  },
  "hasResults": false
}|}
;;

let ctgov_study_2_flat =
  {|{
  "nctId": "NCT04999999",
  "briefTitle": "Phase 2 Extension Study",
  "overallStatus": "RECRUITING",
  "lastUpdatePostDate": "2026-10-19"
}|}
;;

let edgar_atom_sample =
  {|<?xml version="1.0" encoding="ISO-8859-1" ?>
<!-- synthetic SEC EDGAR getcurrent Atom feed -->
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:edgar="https://www.sec.gov/edgar">
  <title>Latest Filings - Mon, 19 Oct 2026 10:01:05 EDT</title>
  <updated>2026-10-19T10:01:05-04:00</updated>
  <entry>
    <title>8-K - ACME BIOPHARMA (USA) INC (0001234567) (Filer)</title>
    <link rel="alternate" type="text/html" href="https://www.sec.gov/Archives/edgar/data/1234567/000123456726000042/0001234567-26-000042-index.htm"/>
    <summary type="html">&lt;b&gt;Filed:&lt;/b&gt; 2026-10-19 &lt;b&gt;AccNo:&lt;/b&gt; 0001234567-26-000042 &lt;b&gt;Size:&lt;/b&gt; 123 KB</summary>
    <updated>2026-10-19T09:44:12-04:00</updated>
    <category scheme="https://www.sec.gov/" label="form type" term="8-K"/>
    <id>urn:tag:sec.gov,2008:accession-number=0001234567-26-000042</id>
  </entry>
  <entry>
    <title>10-Q - BETA THERAPEUTICS &amp; CO (Filer)</title>
    <link rel="alternate" type="text/html" href="https://www.sec.gov/Archives/edgar/data/987654/000098765426000108/0000987654-26-000108-index.htm"/>
    <summary type="html"><![CDATA[<b>Filed:</b> 2026-10-19 <b>AccNo:</b> 0000987654-26-000108]]></summary>
    <updated>2026-10-19T06:00:05-04:00</updated>
    <edgar:acceptanceDatetime>2026-10-16T17:31:00-04:00</edgar:acceptanceDatetime>
    <category scheme="https://www.sec.gov/" label="form type" term="10-Q"/>
    <id>urn:tag:sec.gov,2008:accession-number=0000987654-26-000108</id>
  </entry>
</feed>|}
;;

let%expect_test "parse ClinicalTrials.gov v2 version and study snapshots" =
  let ver = Capture_b.parse_ctgov_version ctgov_version_json |> Result.ok_or_failwith in
  let s1 = Capture_b.parse_ctgov_study ctgov_study_v1 |> Result.ok_or_failwith in
  let s2 = Capture_b.parse_ctgov_study ctgov_study_2_flat |> Result.ok_or_failwith in
  let page_json =
    sprintf
      {|{"studies": [%s, %s], "nextPageToken": "tok-2"}|}
      ctgov_study_v1
      ctgov_study_2_flat
  in
  let page = Capture_b.parse_ctgov_studies_page page_json |> Result.ok_or_failwith in
  printf "version=%s|%s\n" ver.api_version ver.data_timestamp;
  printf
    "s1=%s|%s|%s|%s|%s|%s\n"
    s1.nct_id
    s1.last_update_post_date
    (Option.value s1.primary_completion_date ~default:"none")
    (Option.value s1.primary_completion_date_type ~default:"none")
    s1.overall_status
    s1.brief_title;
  printf
    "s2=%s|%s|%s|%s\n"
    s2.nct_id
    s2.last_update_post_date
    (Option.value s2.primary_completion_date ~default:"none")
    s2.overall_status;
  printf
    "page_count=%d next=%s\n"
    (List.length page.studies)
    (Option.value page.next_page_token ~default:"none");
  [%expect
    {|
    version=2.0.5|2026-10-19T13:45:00Z
    s1=NCT04123456|2026-10-19|2026-11-30|ESTIMATED|ACTIVE_NOT_RECRUITING|Randomized Phase 3 Study of Compound B in Oncology
    s2=NCT04999999|2026-10-19|none|RECRUITING
    page_count=2 next=tok-2
    |}]
;;

let%expect_test "parse SEC EDGAR getcurrent Atom XML entries" =
  let feed = Capture_b.parse_edgar_atom edgar_atom_sample |> Result.ok_or_failwith in
  printf
    "feed_updated=%s entries=%d\n"
    (Option.value feed.feed_updated ~default:"none")
    (List.length feed.entries);
  List.iter feed.entries ~f:(fun e ->
    printf
      "%s|cik=%s|form=%s|updated=%s|acc_dt=%s\n"
      e.accession
      e.cik
      e.form
      e.updated
      (Option.value e.acceptance_datetime ~default:"none"));
  [%expect
    {|
    feed_updated=2026-10-19T10:01:05-04:00 entries=2
    0001234567-26-000042|cik=0001234567|form=8-K|updated=2026-10-19T09:44:12-04:00|acc_dt=none
    0000987654-26-000108|cik=0000987654|form=10-Q|updated=2026-10-19T06:00:05-04:00|acc_dt=2026-10-16T17:31:00-04:00
    |}]
;;

let%test_unit "reject malformed CT.gov JSON and EDGAR XML" =
  let bad_ctgov_version =
    [ "{}"
    ; {|{"apiVersion": "2.0.5"}|}
    ; {|{"apiVersion": "", "dataTimestamp": "2026-10-19T13:45:00Z"}|}
    ; {|{"apiVersion": "2.0.5", "dataTimestamp": "not-a-date"}|}
    ]
  in
  List.iter bad_ctgov_version ~f:(fun s ->
    assert (Result.is_error (Capture_b.parse_ctgov_version s)));
  let bad_ctgov_study =
    [ "{}"
    ; {|{"nctId": "BAD123", "lastUpdatePostDate": "2026-10-19", "overallStatus": "RECRUITING", "briefTitle": "T"}|}
    ; {|{"nctId": "NCT04123456", "lastUpdatePostDate": "2026-02-30", "overallStatus": "RECRUITING", "briefTitle": "T"}|}
    ; {|{"nctId": "NCT04123456", "lastUpdatePostDate": "2026-10-19", "primaryCompletionDate": "2026-13", "overallStatus": "RECRUITING", "briefTitle": "T"}|}
    ]
  in
  List.iter bad_ctgov_study ~f:(fun s ->
    assert (Result.is_error (Capture_b.parse_ctgov_study s)));
  let bad_xml =
    [ ""
    ; "<notfeed/>"
    ; "<feed><entry><title>8-K - X (0001234567)</title></entry></feed>"
    ; "<feed><updated>2026-10-19T10:00:00Z</updated><entry><id>urn:tag:sec.gov,2008:accession-number=0001234567-26-000042</id><title>8-K \
       - X (0001234567)</title></entry></feed>"
    ; "<feed><entry><updated>2026-10-19T10:00:00-04:00</updated></mismatched></feed>"
    ]
  in
  List.iter bad_xml ~f:(fun x -> assert (Result.is_error (Capture_b.parse_edgar_atom x)))
;;

let%expect_test
    "CAS round-trip and append-only ledger UNCHANGED -> MODIFIED -> MISSING_OR_WITHDRAWN \
     transitions"
  =
  with_temp_dir (fun root ->
    let ledger_path = Filename.concat root "ledger/study_b.jsonl" in
    let t0_start = ts "2026-10-19T09:40:00-04:00" in
    let t0_done = ts "2026-10-19T09:40:02-04:00" in
    let t1_start = ts "2026-10-19T09:45:00-04:00" in
    let t1_done = ts "2026-10-19T09:45:01-04:00" in
    let t2_start = ts "2026-10-26T09:45:00-04:00" in
    let t2_done = ts "2026-10-26T09:45:03-04:00" in
    let t3_start = ts "2026-11-02T09:45:00-05:00" in
    let t3_done = ts "2026-11-02T09:45:02-05:00" in
    let t4_start = ts "2026-11-09T09:45:00-05:00" in
    let t4_done = ts "2026-11-09T09:45:01-05:00" in
    let r0, c0 =
      Capture_b.capture_ctgov_study
        ~root
        ~ledger_path
        ~lab_fetch_start_utc_ns:t0_start
        ~lab_receipt_complete_utc_ns:t0_done
        ctgov_study_v1
      |> Result.ok_or_failwith
    in
    let r1, c1 =
      Capture_b.capture_ctgov_study
        ~root
        ~ledger_path
        ~lab_fetch_start_utc_ns:t1_start
        ~lab_receipt_complete_utc_ns:t1_done
        ctgov_study_v1
      |> Result.ok_or_failwith
    in
    let r2, c2 =
      Capture_b.capture_ctgov_study
        ~root
        ~ledger_path
        ~lab_fetch_start_utc_ns:t2_start
        ~lab_receipt_complete_utc_ns:t2_done
        ctgov_study_v2
      |> Result.ok_or_failwith
    in
    let r2_flat, _ =
      Capture_b.capture_ctgov_study
        ~root
        ~ledger_path
        ~lab_fetch_start_utc_ns:t2_start
        ~lab_receipt_complete_utc_ns:t2_done
        ctgov_study_2_flat
      |> Result.ok_or_failwith
    in
    let r3_404, c3_opt =
      Capture_b.capture_http_404
        ~raw_body:{|{"status":404,"message":"Study not found"}|}
        ~root
        ~ledger_path
        ~source:Ctgov_study
        ~entity_key:"NCT04123456"
        ~lab_fetch_start_utc_ns:t3_start
        ~lab_receipt_complete_utc_ns:t3_done
        ()
      |> Result.ok_or_failwith
    in
    let r4_sweep =
      Capture_b.capture_sweep_missing
        ~ledger_path
        ~source:Ctgov_study
        ~observed_entity_keys:[]
        ~lab_fetch_start_utc_ns:t4_start
        ~lab_receipt_complete_utc_ns:t4_done
      |> Result.ok_or_failwith
    in
    let cas_v1 = Mmfabric.Cas.get ~root c0.sha256 |> Result.ok_or_failwith in
    let cas_v2 = Mmfabric.Cas.get ~root c2.sha256 |> Result.ok_or_failwith in
    let all_rows = Capture_b.read_ledger ~path:ledger_path |> Result.ok_or_failwith in
    printf
      "cas_v1_ok=%b cas_v2_ok=%b dedup=(%b,%b) same_hash=%b diff_hash=%b 404_cas=%b\n"
      (String.equal cas_v1 ctgov_study_v1 && Mmfabric.Cas.verify ~root c0.sha256)
      (String.equal cas_v2 ctgov_study_v2 && Mmfabric.Cas.verify ~root c2.sha256)
      c0.existed
      c1.existed
      (String.equal c0.sha256 c1.sha256)
      (not (String.equal c1.sha256 c2.sha256))
      (Option.is_some c3_opt);
    printf
      "transitions=%s -> %s -> %s -> %s | flat_init=%s sweep_missing=%d:%s\n"
      (Capture_b.state_to_string r0.state)
      (Capture_b.state_to_string r1.state)
      (Capture_b.state_to_string r2.state)
      (Capture_b.state_to_string r3_404.state)
      (Capture_b.state_to_string r2_flat.state)
      (List.length r4_sweep)
      (List.map r4_sweep ~f:(fun r ->
         sprintf "%s:%s" r.entity_key (Capture_b.state_to_string r.state))
       |> String.concat ~sep:",");
    printf "ledger_rows=%d\n" (List.length all_rows);
    (* Reappearance after MISSING_OR_WITHDRAWN is MODIFIED even if hash matches prior live blob *)
    let reappear_state =
      Capture_b.next_state ~prev:(Some r3_404) (Present { sha256_raw = c0.sha256 })
    in
    printf "reappear=%s\n" (Capture_b.state_to_string reappear_state));
  [%expect
    {|
    cas_v1_ok=true cas_v2_ok=true dedup=(false,true) same_hash=true diff_hash=true 404_cas=true
    transitions=MODIFIED -> UNCHANGED -> MODIFIED -> MISSING_OR_WITHDRAWN | flat_init=MODIFIED sweep_missing=1:NCT04999999:MISSING_OR_WITHDRAWN
    ledger_rows=6
    reappear=MODIFIED
    |}]
;;

let%expect_test "UTC/ET (EST and EDT) cutoffs and Monday 09:45/10:00 checks" =
  let edt_monday = Date.create_exn ~y:2026 ~m:Month.Oct ~d:19 in
  let est_monday = Date.create_exn ~y:2026 ~m:Month.Nov ~d:9 in
  let edt_cutoff = Capture_b.monday_cutoff_utc_ns edt_monday |> Result.ok_or_failwith in
  let est_cutoff = Capture_b.monday_cutoff_utc_ns est_monday |> Result.ok_or_failwith in
  printf
    "edt_cutoff=%s est_cutoff=%s\n"
    (Capture_b.format_utc_ns_iso edt_cutoff)
    (Capture_b.format_utc_ns_iso est_cutoff);
  let mk_ctgov ~start_s ~done_s : Capture_b.ledger_row =
    let study = Capture_b.parse_ctgov_study ctgov_study_v1 |> Result.ok_or_failwith in
    { lab_fetch_start_utc_ns = ts start_s
    ; lab_receipt_complete_utc_ns = ts done_s
    ; source = Ctgov_study
    ; entity_key = study.nct_id
    ; sha256_raw = Some (Mmfabric.Cas.sha256_hex ctgov_study_v1)
    ; state = Modified
    ; summary = Summary_ctgov_study study
    }
  in
  let r_0945 =
    mk_ctgov ~start_s:"2026-10-19T09:44:50-04:00" ~done_s:"2026-10-19T09:45:00-04:00"
  in
  let r_0959 =
    mk_ctgov
      ~start_s:"2026-10-19T09:59:50-04:00"
      ~done_s:"2026-10-19T09:59:59.999999999-04:00"
  in
  let r_1000 =
    mk_ctgov ~start_s:"2026-10-19T09:59:55-04:00" ~done_s:"2026-10-19T10:00:00-04:00"
  in
  let r_est_0945 =
    mk_ctgov ~start_s:"2026-11-09T09:44:55-05:00" ~done_s:"2026-11-09T09:45:00-05:00"
  in
  let r_est_1000 =
    mk_ctgov ~start_s:"2026-11-09T09:59:55-05:00" ~done_s:"2026-11-09T10:00:00-05:00"
  in
  let show_elig cutoff row =
    match Capture_b.check_row_eligibility ~cutoff_utc_ns:cutoff row with
    | Eligible _ -> "eligible"
    | Ineligible { reason; _ } -> "ineligible:" ^ reason
  in
  printf
    "edt_0945=%s edt_0959=%s edt_1000=%s\n"
    (show_elig edt_cutoff r_0945)
    (show_elig edt_cutoff r_0959)
    (show_elig edt_cutoff r_1000);
  printf
    "est_0945=%s est_1000=%s\n"
    (show_elig est_cutoff r_est_0945)
    (show_elig est_cutoff r_est_1000);
  [%expect
    {|
    edt_cutoff=2026-10-19T14:00:00Z est_cutoff=2026-11-09T15:00:00Z
    edt_0945=eligible edt_0959=eligible edt_1000=ineligible:receipt_not_before_cutoff
    est_0945=eligible est_1000=ineligible:receipt_not_before_cutoff
    |}]
;;

let%expect_test
    "Reg S-T Rule 13 counterexamples: post-17:30 ET deferral and 09:58->10:01 lag"
  =
  let show_edgar ~cutoff ~fetch_start ~receipt_complete ~updated ~acceptance =
    let res =
      Capture_b.check_edgar_eligibility
        ~cutoff_utc_ns:(ts cutoff)
        ~lab_fetch_start_utc_ns:(ts fetch_start)
        ~lab_receipt_complete_utc_ns:(ts receipt_complete)
        ~updated_utc_ns:(ts updated)
        ~acceptance_datetime_utc_ns:
          (Option.map acceptance ~f:(fun a ->
             Capture_b.parse_acceptance_datetime_utc_ns a |> Result.ok_or_failwith))
        ()
    in
    match res with
    | Eligible { effective_public_utc_ns } ->
      sprintf "eligible@%s" (Capture_b.format_et_iso effective_public_utc_ns)
    | Ineligible { reason; _ } -> "ineligible:" ^ reason
  in
  (* Counterexample 1a: Thursday 17:31 ET acceptance -> cannot be publicly disseminated before Friday 06:00 ET *)
  let thu_1731_at_thu_1800 =
    show_edgar
      ~cutoff:"2026-10-15T18:00:00-04:00"
      ~fetch_start:"2026-10-15T17:31:50-04:00"
      ~receipt_complete:"2026-10-15T17:32:00-04:00"
      ~updated:"2026-10-15T17:31:30-04:00"
      ~acceptance:(Some "2026-10-15T17:31:00-04:00")
  in
  let thu_1731_at_fri_0559 =
    show_edgar
      ~cutoff:"2026-10-16T05:59:59-04:00"
      ~fetch_start:"2026-10-15T17:31:50-04:00"
      ~receipt_complete:"2026-10-15T17:32:00-04:00"
      ~updated:"2026-10-15T17:31:30-04:00"
      ~acceptance:(Some "2026-10-15T17:31:00-04:00")
  in
  let thu_1731_at_fri_0900 =
    show_edgar
      ~cutoff:"2026-10-16T09:00:00-04:00"
      ~fetch_start:"2026-10-16T06:01:00-04:00"
      ~receipt_complete:"2026-10-16T06:01:05-04:00"
      ~updated:"2026-10-16T06:00:02-04:00"
      ~acceptance:(Some "2026-10-15T17:31:00-04:00")
  in
  (* Counterexample 1b: Friday 17:31 EDT across DST fall-back weekend -> Monday 06:00 EST *)
  let fri_dst_1731 =
    Capture_b.reg_st_earliest_dissemination_utc_ns
      (Capture_b.parse_acceptance_datetime_utc_ns "20261030173100"
       |> Result.ok_or_failwith)
    |> Result.ok_or_failwith
  in
  (* Counterexample 1c: Exactly 17:30:00 ET is NOT after 17:30 *)
  let thu_1730_exact =
    show_edgar
      ~cutoff:"2026-10-15T18:00:00-04:00"
      ~fetch_start:"2026-10-15T17:30:50-04:00"
      ~receipt_complete:"2026-10-15T17:31:00-04:00"
      ~updated:"2026-10-15T17:30:10-04:00"
      ~acceptance:(Some "2026-10-15T17:30:00-04:00")
  in
  (* Counterexample 2: 09:58 ET acceptance whose lab_receipt_complete is 10:01 ET -> ineligible for Monday 10:00 ET *)
  let mon_0958_to_1001 =
    show_edgar
      ~cutoff:"2026-10-19T10:00:00-04:00"
      ~fetch_start:"2026-10-19T10:00:55-04:00"
      ~receipt_complete:"2026-10-19T10:01:00-04:00"
      ~updated:"2026-10-19T10:00:45-04:00"
      ~acceptance:(Some "2026-10-19T09:58:00-04:00")
  in
  (* Holiday check: Friday 2026-09-04 17:31 EDT before Labor Day 2026-09-07 -> Tuesday 2026-09-08 06:00 EDT *)
  let labor_day_deferred =
    Capture_b.reg_st_earliest_dissemination_utc_ns (ts "2026-09-04T17:31:00-04:00")
    |> Result.ok_or_failwith
  in
  printf "thu_1731_at_thu_1800=%s\n" thu_1731_at_thu_1800;
  printf "thu_1731_at_fri_0559=%s\n" thu_1731_at_fri_0559;
  printf "thu_1731_at_fri_0900=%s\n" thu_1731_at_fri_0900;
  printf "fri_dst_1731_earliest=%s\n" (Capture_b.format_et_iso fri_dst_1731);
  printf "thu_1730_exact=%s\n" thu_1730_exact;
  printf "mon_0958_to_1001=%s\n" mon_0958_to_1001;
  printf "labor_day_deferred=%s\n" (Capture_b.format_et_iso labor_day_deferred);
  [%expect
    {|
    thu_1731_at_thu_1800=ineligible:reg_st_rule_13_deferred
    thu_1731_at_fri_0559=ineligible:reg_st_rule_13_deferred
    thu_1731_at_fri_0900=eligible@2026-10-16T06:01:05-04:00
    fri_dst_1731_earliest=2026-11-02T06:00:00-05:00
    thu_1730_exact=eligible@2026-10-15T17:31:00-04:00
    mon_0958_to_1001=ineligible:receipt_not_before_cutoff
    labor_day_deferred=2026-09-08T06:00:00-04:00
    |}]
;;

let%expect_test "capture-b CLI end-to-end ingest, sweep-missing, and check-eligibility" =
  with_temp_dir (fun root ->
    let cli = "../bin/capture_b_cli.exe" in
    let ledger = Filename.concat root "ledger/cli.jsonl" in
    let study_file = Filename.concat root "study1.json" in
    let edgar_file = Filename.concat root "edgar.xml" in
    Out_channel.write_all study_file ~data:ctgov_study_v1;
    Out_channel.write_all edgar_file ~data:edgar_atom_sample;
    let run_ok cmd =
      let ic = Core_unix.open_process_in cmd in
      let out = In_channel.input_all ic in
      match Core_unix.close_process_in ic with
      | Ok () -> out
      | Error _ as status ->
        failwith
          (sprintf
             "command failed (%s): %s"
             cmd
             (Core_unix.Exit_or_signal.to_string_hum status))
    in
    let run_step cmd = ignore (run_ok cmd : string) in
    let ver_parsed =
      run_ok
        (sprintf
           "printf %%s %s | %s parse-ctgov-version"
           (Filename.quote ctgov_version_json)
           cli)
      |> Yojson.Safe.from_string
    in
    let api_v = Yojson.Safe.Util.(member "api_version" ver_parsed |> to_string) in
    run_step
      (sprintf
         "%s ingest --root %s --ledger %s --source ctgov_study --fetch-start \
          2026-10-19T09:44:55-04:00 --receipt-complete 2026-10-19T09:45:00-04:00 < %s"
         cli
         (Filename.quote root)
         (Filename.quote ledger)
         (Filename.quote study_file));
    run_step
      (sprintf
         "%s ingest --root %s --ledger %s --source ctgov_study --fetch-start \
          2026-10-19T09:50:00-04:00 --receipt-complete 2026-10-19T09:50:02-04:00 < %s"
         cli
         (Filename.quote root)
         (Filename.quote ledger)
         (Filename.quote study_file));
    run_step
      (sprintf
         "%s ingest --root %s --ledger %s --source edgar_getcurrent --fetch-start \
          2026-10-19T10:01:05-04:00 --receipt-complete 2026-10-19T10:01:06-04:00 < %s"
         cli
         (Filename.quote root)
         (Filename.quote ledger)
         (Filename.quote edgar_file));
    run_step
      (sprintf
         "printf '' | %s sweep-missing --ledger %s --source ctgov_study --fetch-start \
          2026-10-26T09:45:00-04:00 --receipt-complete 2026-10-26T09:45:01-04:00"
         cli
         (Filename.quote ledger));
    let verdicts =
      run_ok
        (sprintf
           "%s check-eligibility --cutoff 2026-10-19 --ledger %s"
           cli
           (Filename.quote ledger))
      |> String.split_lines
      |> List.map ~f:(fun line ->
        let j = Yojson.Safe.from_string line in
        let open Yojson.Safe.Util in
        sprintf
          "%s:%s:%b:%s"
          (member "entity_key" j |> to_string)
          (member "state" j |> to_string)
          (member "eligible" j |> to_bool)
          (member "reason" j |> to_string))
    in
    printf "cli_api_version=%s\n" api_v;
    List.iter verdicts ~f:print_endline);
  [%expect
    {|
    cli_api_version=2.0.5
    NCT04123456:MODIFIED:true:eligible
    NCT04123456:UNCHANGED:true:eligible
    0001234567-26-000042:MODIFIED:false:receipt_not_before_cutoff
    0000987654-26-000108:MODIFIED:false:receipt_not_before_cutoff
    NCT04123456:MISSING_OR_WITHDRAWN:false:receipt_not_before_cutoff
    |}]
;;

let%test_unit "DST boundaries, unzoned CT.gov timestamp, and EDGAR CAS dedup" =
  (* CT.gov /api/v2/version often omits Z in dataTimestamp *)
  assert (
    Result.is_ok
      (Capture_b.parse_ctgov_version
         {|{"apiVersion":"2.0.5","dataTimestamp":"2026-10-19T13:45:00"}|}));
  assert (
    Result.is_error
      (Capture_b.parse_ctgov_version
         {|{"apiVersion":"2.0.5","dataTimestamp":"2026-10-19T99:45:00"}|}));
  (* Spring forward: 2026-03-08 01:59:59 EST + 1s = 03:00:00 EDT; 02:30 is non-existent *)
  let spring_day = Date.create_exn ~y:2026 ~m:Month.Mar ~d:8 in
  let pre_spring =
    Capture_b.et_to_utc_ns ~date:spring_day ~hour:1 ~minute:59 ~second:59 ()
    |> Result.ok_or_failwith
  in
  let post_spring =
    Capture_b.et_to_utc_ns ~date:spring_day ~hour:3 ~minute:0 ~second:0 ()
    |> Result.ok_or_failwith
  in
  assert (Int64.(post_spring - pre_spring = 1_000_000_000L));
  assert (Result.is_error (Capture_b.et_to_utc_ns ~date:spring_day ~hour:2 ~minute:30 ()));
  (* Fall back: 2026-11-01 01:30 bare ET is ambiguous; explicit offsets are 1h apart *)
  let fall_day = Date.create_exn ~y:2026 ~m:Month.Nov ~d:1 in
  assert (Result.is_error (Capture_b.et_to_utc_ns ~date:fall_day ~hour:1 ~minute:30 ()));
  let fall_edt = ts "2026-11-01T01:30:00-04:00" in
  let fall_est = ts "2026-11-01T01:30:00-05:00" in
  assert (Int64.(fall_est - fall_edt = 3_600_000_000_000L));
  (* EDGAR Atom feed CAS capture + dedup + ledger reload *)
  with_temp_dir (fun root ->
    let ledger_path = Filename.concat root "edgar.jsonl" in
    let rows1, cas1 =
      Capture_b.capture_edgar_feed
        ~root
        ~ledger_path
        ~lab_fetch_start_utc_ns:(ts "2026-10-19T09:45:00-04:00")
        ~lab_receipt_complete_utc_ns:(ts "2026-10-19T09:45:01-04:00")
        edgar_atom_sample
      |> Result.ok_or_failwith
    in
    let rows2, cas2 =
      Capture_b.capture_edgar_feed
        ~root
        ~ledger_path
        ~lab_fetch_start_utc_ns:(ts "2026-10-19T09:46:00-04:00")
        ~lab_receipt_complete_utc_ns:(ts "2026-10-19T09:46:01-04:00")
        edgar_atom_sample
      |> Result.ok_or_failwith
    in
    assert (not cas1.existed);
    assert cas2.existed;
    assert (String.equal cas1.sha256 cas2.sha256);
    assert (
      List.for_all rows1 ~f:(fun r -> Capture_b.equal_state r.state Capture_b.Modified));
    assert (
      List.for_all rows2 ~f:(fun r -> Capture_b.equal_state r.state Capture_b.Unchanged)))
;;

(* Incremental ledger index: cost bounded by new rows, equivalence with a full
   reread, and fail-closed append-only checks. *)

let sample_sha = String.make 64 'a'

let sample_summary : Capture_b.source -> Capture_b.summary = function
  | Ctgov_version ->
    Summary_ctgov_version
      (Capture_b.parse_ctgov_version ctgov_version_json |> Result.ok_or_failwith)
  | Ctgov_study ->
    Summary_ctgov_study
      (Capture_b.parse_ctgov_study ctgov_study_v1 |> Result.ok_or_failwith)
  | Edgar_getcurrent ->
    (match Capture_b.parse_edgar_atom edgar_atom_sample with
     | Ok { entries = e :: _; _ } -> Summary_edgar_entry e
     | _ -> failwith "sample feed")
;;

let synthetic_row ~source ~key ~receipt_s ~state : Capture_b.ledger_row =
  let ns = Int64.(of_int receipt_s * 1_000_000_000L) in
  let present = not (Capture_b.equal_state state Missing_or_withdrawn) in
  { lab_fetch_start_utc_ns = ns
  ; lab_receipt_complete_utc_ns = ns
  ; source
  ; entity_key = key
  ; sha256_raw = (if present then Some sample_sha else None)
  ; state
  ; summary =
      (if present
       then sample_summary source
       else Summary_absent { reason = "absent_from_sweep"; http_status = None })
  }
;;

let all_sources = Capture_b.[ Ctgov_version; Ctgov_study; Edgar_getcurrent ]

(* The index agrees with folding over a full [read_ledger] for every key. *)
let index_matches_full_read index ~path ~keys =
  let rows = Capture_b.read_ledger ~path |> Result.ok_or_failwith in
  List.for_all all_sources ~f:(fun source ->
    [%equal: string list]
      (Capture_b.active_entities rows ~source)
      (Capture_b.Ledger_index.active_entities index ~source)
    && List.for_all keys ~f:(fun entity_key ->
      [%equal: Capture_b.ledger_row option]
        (Capture_b.latest_for_entity rows ~source ~entity_key)
        (Capture_b.Ledger_index.latest index ~source ~entity_key)))
;;

let%expect_test "ledger index equals a full reread under random appends" =
  with_temp_dir (fun root ->
    let path = Filename.concat root "ledger.jsonl" in
    let rng = Random.State.make [| 20261214 |] in
    let keys = List.init 8 ~f:(sprintf "k%d") in
    let long_lived = Capture_b.Ledger_index.create ~path in
    let checks = ref 0 in
    for _ = 1 to 200 do
      let batch =
        List.init (Random.State.int rng 4) ~f:(fun _ ->
          synthetic_row
            ~source:(List.random_element_exn ~random_state:rng all_sources)
            ~key:(List.random_element_exn ~random_state:rng keys)
              (* A narrow clock range forces ties and out-of-order receipts. *)
            ~receipt_s:(1_800_000_000 + Random.State.int rng 20)
            ~state:
              (List.random_element_exn
                 ~random_state:rng
                 Capture_b.[ Unchanged; Modified; Missing_or_withdrawn ]))
      in
      Capture_b.append_ledger_rows ~path batch |> Result.ok_or_failwith;
      if Random.State.int rng 3 = 0
      then (
        Capture_b.Ledger_index.refresh long_lived |> Result.ok_or_failwith;
        assert (index_matches_full_read long_lived ~path ~keys);
        incr checks)
    done;
    Capture_b.Ledger_index.refresh long_lived |> Result.ok_or_failwith;
    let fresh = Capture_b.Ledger_index.create ~path in
    Capture_b.Ledger_index.refresh fresh |> Result.ok_or_failwith;
    printf
      "checks=%d long_lived_matches=%b fresh_matches=%b same_rows=%b\n"
      (!checks + 1)
      (index_matches_full_read long_lived ~path ~keys)
      (index_matches_full_read fresh ~path ~keys)
      (Capture_b.Ledger_index.rows long_lived = Capture_b.Ledger_index.rows fresh));
  [%expect {| checks=62 long_lived_matches=true fresh_matches=true same_rows=true |}]
;;

let%expect_test "per-capture ledger cost does not grow with ledger size" =
  let measure n =
    with_temp_dir (fun root ->
      let ledger_path = Filename.concat root "ledger.jsonl" in
      (* Prior history written by another process, not through this index. *)
      Capture_b.append_ledger_rows
        ~path:ledger_path
        (List.init n ~f:(fun i ->
           synthetic_row
             ~source:Edgar_getcurrent
             ~key:(sprintf "h%08d" i)
             ~receipt_s:(1_700_000_000 + i)
             ~state:Modified))
      |> Result.ok_or_failwith;
      let index = Capture_b.Ledger_index.shared ~path:ledger_path in
      let capture minute =
        let before = Capture_b.Ledger_index.bytes_read index in
        let rows, _ =
          Capture_b.capture_edgar_feed
            ~root
            ~ledger_path
            ~lab_fetch_start_utc_ns:(ts (sprintf "2026-10-19T10:%02d:00-04:00" minute))
            ~lab_receipt_complete_utc_ns:
              (ts (sprintf "2026-10-19T10:%02d:01-04:00" minute))
            edgar_atom_sample
          |> Result.ok_or_failwith
        in
        ( Capture_b.Ledger_index.bytes_read index - before
        , List.map rows ~f:(fun r -> Capture_b.state_to_string r.state) )
      in
      let cold, cold_states = capture 0 in
      let warm = List.init 5 ~f:(fun i -> fst (capture (i + 1))) in
      (* One foreign row appended between captures is read, and nothing else. *)
      let foreign =
        synthetic_row
          ~source:Edgar_getcurrent
          ~key:"foreign0"
          ~receipt_s:1_900_000_000
          ~state:Modified
      in
      Capture_b.append_ledger_row ~path:ledger_path foreign |> Result.ok_or_failwith;
      let after_foreign, last_states = capture 10 in
      let foreign_len =
        String.length (Yojson.Safe.to_string (Capture_b.ledger_row_to_yojson foreign)) + 1
      in
      let full = Capture_b.read_ledger ~path:ledger_path |> Result.ok_or_failwith in
      assert (
        index_matches_full_read
          index
          ~path:ledger_path
          ~keys:
            [ "0001234567-26-000042"; "0000987654-26-000108"; "foreign0"; "h00000000" ]);
      assert (Capture_b.Ledger_index.rows index = List.length full);
      cold, cold_states, warm, after_foreign - foreign_len, last_states)
  in
  let small_cold, s_states, small_warm, small_foreign, s_last = measure 10 in
  let large_cold, l_states, large_warm, large_foreign, l_last = measure 20_000 in
  printf
    "cold read grows: %b (%d -> %d bytes)\n"
    (large_cold > 100 * small_cold)
    small_cold
    large_cold;
  printf
    "warm bytes per capture, 10 vs 20000 rows: %s vs %s\n"
    (List.map small_warm ~f:Int.to_string |> String.concat ~sep:",")
    (List.map large_warm ~f:Int.to_string |> String.concat ~sep:",");
  printf
    "foreign append overhead equal: %b; states %s/%s\n"
    (small_foreign = large_foreign)
    (String.concat ~sep:"," s_states)
    (String.concat ~sep:"," s_last);
  assert ([%equal: string list] s_states l_states);
  assert ([%equal: string list] s_last l_last);
  assert ([%equal: int list] small_warm large_warm);
  [%expect
    {|
    cold read grows: true (3930 -> 7860000 bytes)
    warm bytes per capture, 10 vs 20000 rows: 429,429,429,429,428 vs 429,429,429,429,428
    foreign append overhead equal: true; states MODIFIED,MODIFIED/UNCHANGED,UNCHANGED
    |}]
;;

let%expect_test "ledger index fails closed when history is altered" =
  let scenario name alter =
    with_temp_dir (fun root ->
      let ledger_path = Filename.concat root "ledger.jsonl" in
      let capture minute =
        Capture_b.capture_edgar_feed
          ~root
          ~ledger_path
          ~lab_fetch_start_utc_ns:(ts (sprintf "2026-10-19T10:%02d:00-04:00" minute))
          ~lab_receipt_complete_utc_ns:(ts (sprintf "2026-10-19T10:%02d:01-04:00" minute))
          edgar_atom_sample
      in
      ignore (capture 0 |> Result.ok_or_failwith : _ * _);
      ignore (capture 1 |> Result.ok_or_failwith : _ * _);
      alter ledger_path;
      let size_before = (Core_unix.stat ledger_path).st_size in
      let result = capture 2 in
      let size_after = (Core_unix.stat ledger_path).st_size in
      let msg =
        match result with
        | Ok _ -> "accepted"
        | Error e ->
          (* Drop the temp path so the expectation is stable. *)
          (match String.substr_index e ~pattern:"ledger.jsonl" with
           | Some i ->
             String.drop_prefix e (i + String.length "ledger.jsonl")
             |> String.lstrip ~drop:(fun c -> Char.equal c ':' || Char.equal c ' ')
           | None -> e)
      in
      printf "%s: %s (appended=%b)\n" name msg (Int64.( <> ) size_after size_before))
  in
  let rewrite path f =
    let contents = In_channel.read_all path in
    Out_channel.with_file path ~f:(fun oc -> Out_channel.output_string oc (f contents))
  in
  scenario "untouched" (fun _ -> ());
  scenario "foreign append" (fun path ->
    Capture_b.append_ledger_row
      ~path
      (synthetic_row
         ~source:Ctgov_study
         ~key:"x"
         ~receipt_s:1_800_000_000
         ~state:Missing_or_withdrawn)
    |> Result.ok_or_failwith);
  scenario "truncated" (fun path ->
    rewrite path (fun s ->
      String.prefix s (String.rindex_exn (String.drop_suffix s 1) '\n' + 1)));
  scenario "last row edited in place" (fun path ->
    (* Same length, still valid: only the indexed tail bytes can reveal it. *)
    rewrite path (fun s ->
      let start = String.rindex_exn (String.drop_suffix s 1) '\n' + 1 in
      String.prefix s start
      ^ String.substr_replace_all
          (String.drop_prefix s start)
          ~pattern:"26-000108"
          ~with_:"26-000109"));
  scenario "replaced by a copy" (fun path ->
    let tmp = path ^ ".tmp" in
    Out_channel.write_all tmp ~data:(In_channel.read_all path);
    Core_unix.rename ~src:tmp ~dst:path);
  scenario "torn trailing row" (fun path ->
    Out_channel.with_file path ~append:true ~f:(fun oc ->
      Out_channel.output_string oc {|{"lab_fetch_start_utc_ns":|}));
  [%expect
    {|
    untouched: accepted (appended=true)
    foreign append: accepted (appended=true)
    truncated: shrank from 1666 to 1237 bytes since it was indexed (appended=false)
    last row edited in place: line 4 changed since it was indexed (appended=false)
    replaced by a copy: was replaced since it was indexed (appended=false)
    torn trailing row: ends with an incomplete row (appended=false)
    |}]
;;

(* Thirteenf on synthetic fixtures only: invented accessions, CIKs, CUSIPs, issuers and share counts; no SEC data. *)

open Support
open Thirteenf

let sub_header =
  "ACCESSION_NUMBER\tFILING_DATE\tSUBMISSIONTYPE\tCIK\tPERIODOFREPORT\tISAMENDMENT\tAMENDMENTNO\tAMENDMENTTYPE\tREPORTTYPE\tACCEPTANCE_DATETIME\tRECEIVED_AT"
;;

let sub
      ?(fd = "14-FEB-2025")
      ?(ty = "13F-HR")
      ?(cik = "1000001")
      ?(per = "31-DEC-2024")
      ?(isa = "N")
      ?(ano = "")
      ?(aty = "")
      ?(rt = "13F HOLDINGS REPORT")
      ?(acc_dt = "")
      ?(recv = "")
      acc
  =
  String.concat "\t" [ acc; fd; ty; cik; per; isa; ano; aty; rt; acc_dt; recv ]
;;

let hold_header =
  "ACCESSION_NUMBER\tINFOTABLE_SK\tNAMEOFISSUER\tTITLEOFCLASS\tCUSIP\tSSHPRNAMT\tSSHPRNAMTTYPE\tPUTCALL\tINVESTMENTDISCRETION\tOTHERMANAGER"
;;

let sk = ref 0

let hold
      ?(name = "EXAMPLE ONE INC")
      ?(cls = "COM")
      ?(cusip = "AAAAAAAA8")
      ?(sh = "100")
      ?(st = "SH")
      ?(pc = "")
      ?(disc = "SOLE")
      ?(om = "")
      ?id
      acc
  =
  incr sk;
  let id =
    match id with
    | Some i -> i
    | None -> string_of_int !sk
  in
  String.concat "\t" [ acc; id; name; cls; cusip; sh; st; pc; disc; om ]
;;

let tsv header rows = String.concat "\n" (header :: rows) ^ "\n"
let a1 = "0009999999-25-000001"
let a2 = "0009999999-25-000002"
let a3 = "0009999999-25-000003"

let run ?splits subs holds =
  let xs = ref [] in
  let on_exclusion x = xs := x :: !xs in
  let s = load_submissions (source_of_string (tsv sub_header subs)) ~on_exclusion in
  let rows = ref [] in
  let summary =
    stream_holdings
      s
      ?splits
      (source_of_string (tsv hold_header holds))
      ~on_holding:(fun h -> rows := h :: !rows)
      ~on_exclusion
  in
  s, List.rev !rows, List.rev !xs, summary
;;

let has f (h : holding) = List.mem f h.flags
let reasons xs = List.map (fun x -> reason_code x.reason) xs
let fatal name f = raises name f

let contains s sub =
  let n = String.length sub in
  let rec go i = i + n <= String.length s && (String.sub s i n = sub || go (i + 1)) in
  go 0
;;

let utc s =
  (* "YYYY-MM-DDTHH:MM:SSZ" to seconds, through the module's own Eastern conversion of a UTC-equivalent check. *)
  Scanf.sscanf s "%4d-%2d-%2dT%2d:%2d:%2dZ" (fun y mo d h mi se ->
    let days =
      (* days since 1970 by direct count; independent of the module *)
      let n = ref 0 in
      for yy = 1970 to y - 1 do
        n := !n + if (yy mod 4 = 0 && yy mod 100 <> 0) || yy mod 400 = 0 then 366 else 365
      done;
      let ml = [| 31; 28; 31; 30; 31; 30; 31; 31; 30; 31; 30; 31 |] in
      if (y mod 4 = 0 && y mod 100 <> 0) || y mod 400 = 0 then ml.(1) <- 29;
      for m = 1 to mo - 1 do
        n := !n + ml.(m - 1)
      done;
      !n + d - 1
    in
    (days * 86400) + (h * 3600) + (mi * 60) + se)
;;

let () =
  (* --- Counterexample 1: a correction must not be backdated. ----------------------------------------------- *)
  let subs =
    [ sub ~recv:"2025-02-10T15:00:00Z" a1
    ; sub
        ~ty:"13F-HR/A"
        ~isa:"Y"
        ~ano:"1"
        ~aty:"RESTATEMENT"
        ~fd:"20-MAR-2025"
        ~recv:"2025-03-20T15:00:00Z"
        a2
    ]
  in
  let _, rows, xs, _ = run subs [ hold ~sh:"100" a1; hold ~sh:"150" a2 ] in
  expect "backdate: no exclusions" (xs = []);
  let of_acc a = List.filter (fun (h : holding) -> h.sub.accession = a) rows in
  let filings =
    [ (List.hd (of_acc a1)).sub, of_acc a1; (List.hd (of_acc a2)).sub, of_acc a2 ]
  in
  let shares_at t =
    match view_at (utc t) filings with
    | Known { rows; _ } -> List.map (fun (h : holding) -> h.shares) rows
    | _ -> [ "?" ]
  in
  expect
    "backdate: before the restatement only the original is known"
    (shares_at "2025-03-01T00:00:00Z" = [ "100" ]);
  expect
    "backdate: after the restatement it replaces the original"
    (shares_at "2025-03-21T00:00:00Z" = [ "150" ]);
  expect
    "backdate: amended row keeps the amendment's own known-at"
    (List.for_all
       (fun (h : holding) -> h.sub.availability.hi = utc "2025-03-20T15:00:00Z")
       (of_acc a2));
  expect "backdate: amended row flagged" (List.for_all (has Is_amendment) (of_acc a2));
  expect
    "backdate: nothing known before the original"
    (match view_at (utc "2025-02-01T00:00:00Z") filings with
     | Nothing_known _ -> true
     | _ -> false);
  (* --- Counterexample 2: duplicate and ambiguous identities must not pass silently. ----------------------- *)
  let _, rows, _, _ =
    run
      [ sub ~recv:"2025-02-10T15:00:00Z" a1 ]
      [ hold ~sh:"100" a1
      ; hold ~sh:"100" a1
      ; hold ~cusip:"BBBBBBBB6" ~name:"EXAMPLE TWO" ~sh:"10" a1
      ; hold ~cusip:"BBBBBBBB6" ~name:"EXAMPLE TWO" ~sh:"20" a1
      ; hold ~cusip:"CCCCCCCC4" ~name:"EXAMPLE THREE" ~cls:"COM" a1
      ; hold ~cusip:"CCCCCCCC4" ~name:"EXAMPLE THREE" ~cls:"CL A" ~disc:"DFND" a1
      ; hold ~cusip:"000000018" ~name:"EXAMPLE FOUR" a1
      ]
  in
  let nth i = List.nth rows i in
  expect "dup: seven rows emitted, none dropped" (List.length rows = 7);
  expect
    "dup: identical rows flagged"
    (has Duplicate_row (nth 0) && has Duplicate_row (nth 1));
  expect
    "dup: same key, other shares flagged"
    (has Duplicate_key (nth 2) && has Duplicate_key (nth 3));
  expect "dup: identical rows are not key conflicts" (not (has Duplicate_key (nth 0)));
  expect
    "dup: one CUSIP, two classes in a filing is an identity conflict"
    (has Identity_conflict (nth 4) && has Identity_conflict (nth 5));
  expect
    "dup: different discretion is not a key duplicate"
    (not (has Duplicate_key (nth 4)));
  expect
    "dup: a clean row stays clean"
    (not
       (List.exists
          (fun f -> has f (nth 6))
          [ Duplicate_row; Duplicate_key; Identity_conflict ]));
  let _, rows, _, _ =
    run
      [ sub ~recv:"2025-02-10T15:00:00Z" a1 ]
      [ hold ~id:"7" a1; hold ~id:"7" ~cusip:"BBBBBBBB6" a1 ]
  in
  expect "dup: repeated INFOTABLE_SK flagged" (List.for_all (has Duplicate_row_id) rows);
  (* --- Headers are allowlisted. -------------------------------------------------------------------------- *)
  let load_h header =
    ignore (load_submissions (source_of_string (header ^ "\n")) ~on_exclusion:ignore)
  in
  let stream_h header =
    let s =
      load_submissions (source_of_string (sub_header ^ "\n")) ~on_exclusion:ignore
    in
    ignore
      (stream_holdings
         s
         (source_of_string (header ^ "\n"))
         ~on_holding:ignore
         ~on_exclusion:ignore)
  in
  fatal "header: VALUE refuses the holdings" (fun () ->
    stream_h (hold_header ^ "\tVALUE"));
  fatal "header: voting columns are not allowlisted" (fun () ->
    stream_h (hold_header ^ "\tVOTING_AUTH_SOLE"));
  fatal "header: missing CUSIP refuses" (fun () ->
    stream_h
      "ACCESSION_NUMBER\tINFOTABLE_SK\tNAMEOFISSUER\tTITLEOFCLASS\tSSHPRNAMT\tSSHPRNAMTTYPE\tPUTCALL\tINVESTMENTDISCRETION\tOTHERMANAGER");
  fatal "header: unknown submission column refuses" (fun () ->
    load_h (sub_header ^ "\tFILINGMANAGER_NAME"));
  fatal "header: duplicate column refuses" (fun () -> load_h (sub_header ^ "\tCIK"));
  fatal "header: empty input refuses" (fun () -> load_h "");
  expect
    "header: optional FIGI accepted"
    (match stream_h (hold_header ^ "\tFIGI") with
     | () -> true
     | exception _ -> false);
  (* --- The protected window is never read. --------------------------------------------------------------- *)
  fatal "embargo: filing date in the window" (fun () ->
    run [ sub ~fd:"02-NOV-2026" ~per:"30-SEP-2026" a1 ] []);
  fatal "embargo: receipt in the window (UTC)" (fun () ->
    run [ sub ~fd:"31-OCT-2026" ~per:"30-SEP-2026" ~recv:"2026-11-01T00:30:00Z" a1 ] []);
  fatal "embargo: acceptance in the window" (fun () ->
    run [ sub ~fd:"30-OCT-2026" ~per:"30-SEP-2026" ~acc_dt:"20261102090000" a1 ] []);
  fatal "embargo: split ex-date in the window" (fun () ->
    load_splits
      (source_of_string
         "CUSIP\tEX_DATE\tRATIO_NUM\tRATIO_DEN\nAAAAAAAA8\t2026-11-03\t2\t1\n")
      ~on_exclusion:ignore);
  (match run [ sub ~fd:"02-NOV-2026" a1 ] [] with
   | _ -> expect "embargo: message" false
   | exception Fatal m -> expect "embargo: message names no content" (not (contains m a1)));
  let _, rows, xs, _ = run [ sub ~recv:"2025-02-10T15:00:00Z" a1 ] [ hold a2 ] in
  expect
    "unknown accession excluded, nothing read"
    (rows = [] && reasons xs = [ "unknown_accession" ]);
  (* --- Streaming groups. ------------------------------------------------------------------------------- *)
  fatal "stream: accession groups must be contiguous" (fun () ->
    run
      [ sub ~recv:"2025-02-10T15:00:00Z" a1
      ; sub ~cik:"1000002" ~recv:"2025-02-10T16:00:00Z" a2
      ]
      [ hold a1; hold a2; hold a1 ]);
  let _, rows, _, summary =
    run
      [ sub ~recv:"2025-02-10T15:00:00Z" a1
      ; sub ~cik:"1000002" ~recv:"2025-02-10T16:00:00Z" a2
      ; sub ~cik:"1000003" ~recv:"2025-02-10T17:00:00Z" a3
      ]
      [ hold a1; hold a2; hold ~cusip:"BBBBBBBB6" a2 ]
  in
  expect "stream: last group flushed at end of input" (List.length rows = 3);
  let j = summary_to_json summary in
  expect
    "stream: holdings report with no rows listed"
    (match Yojson.Safe.Util.member "holdings_reports_without_rows" j with
     | `List [ `String a ] -> a = a3
     | _ -> false);
  let _, rows, _, _ = run [ sub ~recv:"2025-02-10T15:00:00Z" a1 ] [] in
  expect "stream: header-only holdings" (rows = []);
  (* --- Field validation. -------------------------------------------------------------------------------- *)
  let _, rows, xs, _ =
    run
      [ sub ~recv:"2025-02-10T15:00:00Z" a1 ]
      [ hold ~sh:"1234.5678" a1
      ; hold ~sh:"-5" ~cusip:"BBBBBBBB6" a1
      ; hold ~sh:"1e5" ~cusip:"BBBBBBBB6" a1
      ; hold ~cusip:"AAAAAAAA7" a1
      ; hold ~cusip:"AAAA" a1
      ; hold ~st:"XX" a1
      ; hold ~pc:"Put" ~cusip:"CCCCCCCC4" a1
      ; hold ~pc:"STRADDLE" a1
      ; hold ~disc:"SHARED" a1
      ; hold ~om:"3, 1" ~cusip:"000000018" a1
      ; hold ~om:"x" ~cusip:"000000018" ~sh:"7" a1
      ; hold ~cusip:"000000000" a1
      ; hold ~cusip:"aaaaaaaa8" ~sh:"1" a1
      ]
  in
  expect
    "fields: exclusion codes"
    (reasons xs
     = [ "shares_malformed"
       ; "shares_malformed"
       ; "cusip_malformed"
       ; "share_type_malformed"
       ; "put_call_malformed"
       ; "discretion_malformed"
       ]);
  let pick p = List.find p rows in
  expect
    "fields: native share precision kept"
    (List.exists (fun (h : holding) -> h.shares = "1234.5678") rows);
  expect
    "fields: bad check digit flagged, kept"
    (has Cusip_check_digit (pick (fun h -> h.cusip = "AAAAAAAA7")));
  expect
    "fields: valid check digit clean"
    (not (has Cusip_check_digit (pick (fun h -> h.shares = "1234.5678"))));
  expect
    "fields: placeholder CUSIP flagged"
    (has Cusip_placeholder (pick (fun h -> h.cusip = "000000000")));
  expect
    "fields: CUSIP upper-cased"
    (List.exists (fun (h : holding) -> h.cusip = "AAAAAAAA8" && h.shares = "1") rows);
  expect "fields: put parsed" ((pick (fun h -> h.cusip = "CCCCCCCC4")).put_call = Put);
  expect
    "fields: other managers parsed and sorted"
    ((pick (fun h -> h.other_managers_raw = "3, 1")).other_managers = Some [ 1; 3 ]);
  let om = pick (fun h -> h.other_managers_raw = "x") in
  expect
    "fields: unparsed other manager flagged, raw kept"
    (om.other_managers = None && has Other_manager_unparsed om);
  (* --- Exclusions are machine-readable. ---------------------------------------------------------------- *)
  (match xs with
   | x :: _ ->
     let j = exclusion_to_json x in
     expect
       "exclusion json"
       (Yojson.Safe.Util.(member "reason" j = `String "shares_malformed")
        && Yojson.Safe.Util.member "stage" j = `String "holding")
   | [] -> expect "exclusion json" false);
  (* --- Availability. ------------------------------------------------------------------------------------ *)
  let s, rows, _, _ = run [ sub ~fd:"14-FEB-2025" a1 ] [ hold a1 ] in
  let s1 = Option.get (find s a1) in
  expect "proxy: unknown receipt flagged" (List.for_all (has Unknown_receipt) rows);
  expect "proxy: basis" (s1.availability.basis = Filing_date_proxy);
  expect
    "proxy: known at end of filing date ET"
    (iso_of_utc s1.availability.hi = "2025-02-15T04:59:59Z");
  expect
    "proxy: window opens seven days earlier ET"
    (iso_of_utc s1.availability.lo = "2025-02-07T05:00:00Z");
  let s, _, xs, _ =
    run
      [ sub ~acc_dt:"20250214163000" a1
      ; sub ~fd:"14-AUG-2025" ~per:"30-JUN-2025" ~acc_dt:"2025-08-14 16:30:00" a2
      ; sub ~fd:"14-FEB-2025" ~acc_dt:"20250215090000" a3
      ]
      []
  in
  expect
    "acceptance: winter ET to UTC"
    ((Option.get (find s a1)).availability
     = { basis = Edgar_acceptance
       ; lo = utc "2025-02-14T21:30:00Z"
       ; hi = utc "2025-02-14T21:30:00Z"
       });
  expect
    "acceptance: summer ET to UTC"
    (iso_of_utc (Option.get (find s a2)).availability.hi = "2025-08-14T20:30:00Z");
  expect
    "acceptance after the filing date excluded"
    (reasons xs = [ "acceptance_inconsistent" ] && find s a3 = None);
  let s, _, xs, _ =
    run
      [ sub ~acc_dt:"20250214163000" ~recv:"2025-02-14T21:00:00Z" a1
      ; sub ~recv:"2025-01-01T00:00:00Z" a2
      ; sub ~acc_dt:"20250214163000" ~recv:"2025-02-14T21:30:05Z" a3
      ]
      []
  in
  expect
    "receipt before acceptance excluded"
    (reasons xs = [ "receipt_inconsistent"; "receipt_inconsistent" ]);
  expect
    "receipt beats acceptance as known-at"
    ((Option.get (find s a3)).availability.basis = Local_receipt
     && iso_of_utc (Option.get (find s a3)).availability.hi = "2025-02-14T21:30:05Z");
  expect "dst: skipped hour" (Result.is_error (utc_of_eastern "2025-03-09" 2 30 0));
  expect "dst: repeated hour" (Result.is_error (utc_of_eastern "2025-11-02" 1 30 0));
  expect "dst: before 2007" (Result.is_error (utc_of_eastern "2006-06-01" 12 0 0));
  expect
    "dst: after fall back"
    (utc_of_eastern "2025-11-02" 2 0 0 = Ok (utc "2025-11-02T07:00:00Z"));
  expect
    "dst: after spring forward"
    (utc_of_eastern "2025-03-09" 3 0 0 = Ok (utc "2025-03-09T07:00:00Z"));
  expect "date: data-set form" (parse_date "14-feb-2025" = Some "2025-02-14");
  expect
    "date: invalid day"
    (parse_date "29-FEB-2025" = None && parse_date "2024-02-29" = Some "2024-02-29");
  expect "date: junk" (parse_date "2025/02/14" = None);
  (* --- Ties. -------------------------------------------------------------------------------------------- *)
  let s, _, _, _ =
    run
      [ sub ~acc_dt:"20250214163000" a1
      ; sub ~cik:"1000002" ~acc_dt:"20250214163000" a2
      ; sub ~cik:"1000003" ~acc_dt:"20250214163001" a3
      ]
      []
  in
  let has_s f a = List.mem f (Option.get (find s a)).s_flags in
  expect
    "simultaneous: same second flagged both ways"
    (has_s Simultaneous_filing a1 && has_s Simultaneous_filing a2);
  expect "simultaneous: one second later is not" (not (has_s Simultaneous_filing a3));
  expect "tie: other filers do not make an order tie" (not (has_s Availability_tie a1));
  let s2, _, _, _ =
    run
      [ sub ~fd:"14-FEB-2025" a1
      ; sub ~ty:"13F-HR/A" ~isa:"Y" ~ano:"1" ~aty:"RESTATEMENT" ~fd:"18-FEB-2025" a2
      ; sub ~cik:"1000002" ~fd:"14-FEB-2025" a3
      ]
      []
  in
  let has2 f a = List.mem f (Option.get (find s2 a)).s_flags in
  expect
    "tie: overlapping original and amendment flagged"
    (has2 Availability_tie a1 && has2 Availability_tie a2);
  expect "tie: another filer's overlapping proxy is not" (not (has2 Availability_tie a3));
  expect "simultaneous: proxies never compared" (not (has2 Simultaneous_filing a3));
  expect
    "order: compare"
    (let av a = (Option.get (find s a)).availability in
     compare_availability (av a1) (av a2) = Tie
     && compare_availability (av a1) (av a3) = Before
     && compare_availability (av a3) (av a1) = After);
  (* --- Amendment identity, known-at only. --------------------------------------------------------------- *)
  let early = sub ~recv:"2025-02-10T15:00:00Z" a1 in
  let late_original = sub ~fd:"20-FEB-2025" ~recv:"2025-02-20T15:00:00Z" a2 in
  let s, _, _, _ = run [ early ] [] in
  let s', _, _, _ = run [ early; late_original ] [] in
  let fl s a = (Option.get (find s a)).s_flags in
  expect
    "originals: a later second original does not change the earlier one"
    (fl s a1 = fl s' a1);
  expect "originals: the later one is flagged" (List.mem Multiple_originals (fl s' a2));
  let s, _, _, _ =
    run
      [ sub
          ~ty:"13F-HR/A"
          ~isa:"Y"
          ~ano:"1"
          ~aty:"NEW HOLDINGS"
          ~recv:"2025-02-09T15:00:00Z"
          a1
      ; sub ~fd:"20-FEB-2025" ~recv:"2025-02-20T15:00:00Z" a2
      ; sub
          ~ty:"13F-HR"
          ~isa:"Y"
          ~ano:"2"
          ~aty:"RESTATEMENT"
          ~fd:"21-FEB-2025"
          ~recv:"2025-02-21T15:00:00Z"
          a3
      ]
      []
  in
  expect
    "amendment before any original flagged"
    (List.mem Amendment_without_prior_original (fl s a1));
  expect "amendment marker vs form type disagree" (List.mem Amendment_ambiguous (fl s a3));
  let s, _, _, _ =
    run
      [ sub ~recv:"2025-02-10T15:00:00Z" a1
      ; sub
          ~ty:"13F-HR/A"
          ~isa:"Y"
          ~ano:"1"
          ~aty:""
          ~fd:"20-FEB-2025"
          ~recv:"2025-02-20T15:00:00Z"
          a2
      ]
      []
  in
  expect "amendment with blank type is ambiguous" (List.mem Amendment_ambiguous (fl s a2));
  expect
    "amendment after original is not orphaned"
    (not (List.mem Amendment_without_prior_original (fl s a2)));
  (* --- Submission rows. --------------------------------------------------------------------------------- *)
  let row1 = sub ~recv:"2025-02-10T15:00:00Z" a1 in
  let s, rows, xs, _ =
    run
      [ row1
      ; row1
      ; sub ~recv:"2025-02-10T15:00:00Z" a2
      ; sub ~cik:"1000009" ~recv:"2025-02-10T15:00:00Z" a2
      ]
      [ hold a1; hold a2 ]
  in
  expect
    "submission: verbatim repeat kept once, flagged"
    (List.mem Duplicate_submission_row (fl s a1) && List.length rows = 1);
  expect "submission: conflicting rows exclude the accession" (find s a2 = None);
  expect
    "submission: conflicting rows and their holdings excluded"
    (reasons xs
     = [ "conflicting_submission_rows"
       ; "conflicting_submission_rows"
       ; "submission_excluded"
       ]);
  let _, rows, xs, _ =
    run [ sub ~ty:"13F-NT" ~rt:"13F NOTICE" ~recv:"2025-02-10T15:00:00Z" a1 ] [ hold a1 ]
  in
  expect
    "notice with holdings excluded"
    (rows = [] && reasons xs = [ "holdings_on_notice" ]);
  let s, _, xs, _ =
    run
      [ sub ~ty:"13F-HR" ~rt:"13F NOTICE" ~recv:"2025-02-10T15:00:00Z" a1
      ; sub ~per:"30-NOV-2024" ~recv:"2025-02-10T15:00:00Z" a2
      ; sub ~fd:"30-DEC-2024" a3
      ]
      []
  in
  expect "report type mismatch flagged" (List.mem Report_type_mismatch (fl s a1));
  expect "period not at quarter end flagged" (List.mem Period_not_quarter_end (fl s a2));
  expect "filed before period end excluded" (reasons xs = [ "filed_before_period_end" ]);
  let _, _, xs, _ = run [ sub ~cik:"12x" a1; sub ~fd:"2025-14-01" a2; "too\tfew" ] [] in
  expect
    "submission: bad CIK, bad date, malformed row"
    (reasons xs = [ "bad_cik"; "bad_date"; "malformed_row" ]);
  (* --- Splits. ------------------------------------------------------------------------------------------ *)
  let splits =
    load_splits
      (source_of_string
         "CUSIP\tEX_DATE\tRATIO_NUM\tRATIO_DEN\n\
          AAAAAAAA8\t2025-01-15\t2\t1\n\
          BBBBBBBB6\t2024-12-01\t3\t1\n\
          CCCCCCCC4\t2025-02-20\t2\t1\n\
          CCCCCCCC4\tbad\t2\t1\n")
      ~on_exclusion:(fun x ->
        expect "split: malformed row excluded" (x.reason = Split_malformed))
  in
  let _, rows, _, _ =
    run
      ~splits
      [ sub ~recv:"2025-02-10T15:00:00Z" a1 ]
      [ hold a1; hold ~cusip:"BBBBBBBB6" a1; hold ~cusip:"CCCCCCCC4" a1 ]
  in
  expect
    "split: ex-date between period end and receipt"
    (has Split_uncertain (List.nth rows 0));
  expect "split: ex-date before period end" (not (has Split_uncertain (List.nth rows 1)));
  expect "split: ex-date after receipt" (not (has Split_uncertain (List.nth rows 2)));
  expect
    "split: calendar given, nothing unchecked"
    (not (List.exists (has Split_unchecked) rows));
  let _, rows, _, _ = run [ sub ~recv:"2025-02-10T15:00:00Z" a1 ] [ hold a1 ] in
  expect
    "split: no calendar flags every row unchecked"
    (List.for_all (has Split_unchecked) rows);
  (* --- view_at edges. ----------------------------------------------------------------------------------- *)
  let filing ?(holds = []) s_row =
    let s, rows, _, _ = run [ s_row ] (List.map (fun f -> f ()) holds) in
    let x = List.hd (submission_list s) in
    x, List.filter (fun (h : holding) -> h.sub.accession = x.accession) rows
  in
  let o =
    filing ~holds:[ (fun () -> hold ~sh:"100" a1) ] (sub ~recv:"2025-02-10T15:00:00Z" a1)
  in
  let nh =
    filing
      ~holds:[ (fun () -> hold ~cusip:"BBBBBBBB6" ~sh:"5" a2) ]
      (sub
         ~ty:"13F-HR/A"
         ~isa:"Y"
         ~ano:"1"
         ~aty:"NEW HOLDINGS"
         ~fd:"20-FEB-2025"
         ~recv:"2025-02-20T15:00:00Z"
         a2)
  in
  expect
    "view: new holdings append"
    (match view_at (utc "2025-03-01T00:00:00Z") [ o; nh ] with
     | Known { rows; used; _ } -> List.length rows = 2 && used = [ a1; a2 ]
     | _ -> false);
  let proxy_amend =
    filing (sub ~ty:"13F-HR/A" ~isa:"Y" ~ano:"1" ~aty:"RESTATEMENT" ~fd:"20-FEB-2025" a2)
  in
  expect
    "view: a filing possibly known at t is not applied"
    (match view_at (utc "2025-02-19T12:00:00Z") [ o; proxy_amend ] with
     | Known { used; possibly_known; _ } -> used = [ a1 ] && possibly_known = [ a2 ]
     | _ -> false);
  let proxy_orig = filing (sub ~fd:"14-FEB-2025" a1) in
  let proxy_amend2 =
    filing (sub ~ty:"13F-HR/A" ~isa:"Y" ~ano:"1" ~aty:"RESTATEMENT" ~fd:"15-FEB-2025" a2)
  in
  expect
    "view: overlapping availability cannot be ordered"
    (match view_at (utc "2025-03-01T00:00:00Z") [ proxy_orig; proxy_amend2 ] with
     | Ambiguous _ -> true
     | _ -> false);
  let unspecified =
    filing
      (sub
         ~ty:"13F-HR/A"
         ~isa:"Y"
         ~ano:"1"
         ~aty:""
         ~fd:"20-FEB-2025"
         ~recv:"2025-02-20T15:00:00Z"
         a2)
  in
  expect
    "view: unknown amendment kind is ambiguous"
    (match view_at (utc "2025-03-01T00:00:00Z") [ o; unspecified ] with
     | Ambiguous _ -> true
     | _ -> false);
  let am2 =
    filing
      (sub
         ~ty:"13F-HR/A"
         ~isa:"Y"
         ~ano:"2"
         ~aty:"RESTATEMENT"
         ~fd:"20-FEB-2025"
         ~recv:"2025-02-20T15:00:00Z"
         a2)
  in
  let am1 =
    filing
      (sub
         ~ty:"13F-HR/A"
         ~isa:"Y"
         ~ano:"1"
         ~aty:"RESTATEMENT"
         ~fd:"25-FEB-2025"
         ~recv:"2025-02-25T15:00:00Z"
         a3)
  in
  expect
    "view: amendment numbers going backwards are ambiguous"
    (match view_at (utc "2025-03-01T00:00:00Z") [ o; am2; am1 ] with
     | Ambiguous _ -> true
     | _ -> false);
  let only_amend =
    filing
      (sub
         ~ty:"13F-HR/A"
         ~isa:"Y"
         ~ano:"1"
         ~aty:"RESTATEMENT"
         ~recv:"2025-02-09T15:00:00Z"
         a2)
  in
  expect
    "view: amendment before the original is ambiguous"
    (match view_at (utc "2025-03-01T00:00:00Z") [ only_amend; o ] with
     | Ambiguous _ -> true
     | _ -> false);
  let other_cik = filing (sub ~cik:"1000002" ~recv:"2025-02-10T15:00:00Z" a3) in
  raises "view: mixed CIKs refused" (fun () ->
    view_at (utc "2025-03-01T00:00:00Z") [ o; other_cik ]);
  (* --- Output. ------------------------------------------------------------------------------------------ *)
  let _, rows, _, _ =
    run [ sub ~recv:"2025-02-10T15:00:00Z" a1 ] [ hold ~name:"EXAMPLE, INC." a1 ]
  in
  let cols s = List.length (String.split_on_char '\t' s) in
  expect
    "tsv: row width matches header"
    (cols (holding_to_tsv (List.hd rows)) = cols holding_header);
  expect
    "tsv: no market value column"
    (not
       (List.mem
          "value"
          (String.split_on_char '\t' (String.lowercase_ascii holding_header))));
  (* --- Regression (numerics review D10): an amendment number too long for an int is a typed exclusion, not a
     crash. A zero-padded small number still reads. --------------------------------------------------------- *)
  let amend ano a =
    sub ~ty:"13F-HR/A" ~isa:"Y" ~ano ~aty:"RESTATEMENT" ~fd:"18-FEB-2025" a
  in
  let s, _, xs, _ =
    run
      [ sub a1
      ; amend "99999999999999999999" a2
      ; amend "0000000000000000000002" a3
      ; amend "1000000000" "0009999999-25-000004"
      ]
      []
  in
  expect
    "amendment number: oversized values excluded with a typed reason"
    (reasons xs = [ "amendment_number_out_of_range"; "amendment_number_out_of_range" ]
     && find s a2 = None
     && find s "0009999999-25-000004" = None);
  expect
    "amendment number: zero padding is not size"
    (match (Option.get (find s a3)).amendment with
     | Amendment { number = Some 2; _ } -> true
     | _ -> false);
  (* --- Regression: a realistic batch of filing-date-only filings must not all be tied. The desktop run of the
     first head flagged every row of a real data set; this batch reproduced that on 89f9103. -------------------- *)
  let n = 1200 in
  let accn i = Printf.sprintf "0009999999-25-%06d" (100000 + i) in
  let batch extra =
    List.init n (fun i ->
      sub
        ~cik:(string_of_int (2000000 + i))
        ~fd:(Printf.sprintf "%02d-FEB-2025" (1 + (i mod 14)))
        (accn i))
    @ extra
  in
  let _, rows, xs, summary = run (batch []) (List.init n (fun i -> hold (accn i))) in
  let j = summary_to_json summary in
  let ov k = Yojson.Safe.Util.(member k (member "availability_overlap" j)) in
  expect "batch: every row accepted" (List.length rows = n && xs = []);
  expect
    "batch: distinct managers' proxy filings are not availability_tie"
    (not (List.exists (has Availability_tie) rows));
  expect
    "batch: nor simultaneous_filing"
    (not (List.exists (has Simultaneous_filing) rows));
  expect
    "batch: global overlap is counted in the summary instead"
    (ov "filings_overlapping_another_filing" = `Int n
     && ov "filings_unordered_within_cik_period" = `Int 0
     && ov "filings_sharing_a_point_second" = `Int 0);
  expect
    "batch: no availability_tie count"
    (Yojson.Safe.Util.(member "availability_tie" (member "flags" j)) = `Null);
  (* One manager's original and restatement inside the same batch: only those two are tied. *)
  let a_rest = "0009999999-25-200000" in
  let s, _, _, summary =
    run
      (batch
         [ sub
             ~cik:"2000000"
             ~ty:"13F-HR/A"
             ~isa:"Y"
             ~ano:"1"
             ~aty:"RESTATEMENT"
             ~fd:"05-FEB-2025"
             a_rest
         ])
      []
  in
  let tied =
    List.filter
      (fun i -> List.mem Availability_tie (Option.get (find s (accn i))).s_flags)
      (List.init n Fun.id)
  in
  expect
    "batch: only the one manager's original and amendment are tied"
    (tied = [ 0 ] && List.mem Availability_tie (Option.get (find s a_rest)).s_flags);
  expect
    "batch: summary counts the two"
    (Yojson.Safe.Util.(
       member
         "filings_unordered_within_cik_period"
         (member "availability_overlap" (summary_to_json summary)))
     = `Int 2);
  (* Point filings far apart overlap nothing. *)
  let _, _, _, summary =
    run
      [ sub ~recv:"2025-02-10T15:00:00Z" a1
      ; sub ~cik:"1000002" ~recv:"2025-02-11T15:00:00Z" a2
      ]
      []
  in
  expect
    "overlap: separate points are not counted"
    (Yojson.Safe.Util.(
       member
         "filings_overlapping_another_filing"
         (member "availability_overlap" (summary_to_json summary)))
     = `Int 0);
  (* --- Acceptance, receipt and dissemination are separate. ------------------------------------------------ *)
  let s, rows, _, summary =
    run
      [ sub ~acc_dt:"20250214163000" ~recv:"2025-02-14T21:31:05Z" a1
      ; sub ~cik:"1000002" ~acc_dt:"20250214163000" a2
      ]
      [ hold a1; hold a2 ]
  in
  let f1 = Option.get (find s a1) in
  expect
    "instants: both kept when receipt supplies known_at"
    (f1.availability.basis = Local_receipt
     && f1.edgar_accepted = Some (utc "2025-02-14T21:30:00Z")
     && f1.local_received = Some (utc "2025-02-14T21:31:05Z"));
  let col name row =
    let hs = String.split_on_char '\t' holding_header in
    let vs = String.split_on_char '\t' row in
    List.assoc name (List.combine hs vs)
  in
  let r1 = holding_to_tsv (List.nth rows 0) in
  let r2 = holding_to_tsv (List.nth rows 1) in
  expect
    "instants: TSV keeps acceptance and receipt apart"
    (col "availability_basis" r1 = "local_receipt"
     && col "edgar_accepted_at" r1 = "2025-02-14T21:30:00Z"
     && col "local_received_at" r1 = "2025-02-14T21:31:05Z"
     && col "known_at" r1 = "2025-02-14T21:31:05Z");
  expect
    "instants: acceptance-only row has no receipt"
    (col "availability_basis" r2 = "edgar_acceptance"
     && col "local_received_at" r2 = ""
     && col "known_at" r2 = "2025-02-14T21:30:00Z");
  expect
    "instants: dissemination is reported as not observed"
    (Yojson.Safe.Util.member "public_dissemination" (summary_to_json summary)
     = `String "not_observed");
  (* --- The command: outputs appear only on success. ------------------------------------------------------ *)
  let dir = tmp_dir () in
  let path n = Filename.concat dir n in
  write_file (path "s.tsv") (tsv sub_header [ sub ~recv:"2025-02-10T15:00:00Z" a1 ]);
  write_file (path "h.tsv") (tsv hold_header [ hold a1; hold ~cusip:"AAAA" a1 ]);
  write_file (path "hv.tsv") (tsv (hold_header ^ "\tVALUE") [ hold a1 ^ "\t1" ]);
  let cmd h tag =
    Sys.command
      (Filename.quote_command
         "./mm13f.exe"
         ~stderr:(path "err")
         [ "--submissions"
         ; path "s.tsv"
         ; "--holdings"
         ; path h
         ; "--out-holdings"
         ; path (tag ^ ".tsv")
         ; "--out-exclusions"
         ; path (tag ^ ".jsonl")
         ; "--out-summary"
         ; path (tag ^ ".json")
         ])
  in
  let lines p = List.length (In_channel.with_open_text p In_channel.input_lines) in
  expect "cli: ingests" (cmd "h.tsv" "ok" = 0);
  expect "cli: header and one row" (lines (path "ok.tsv") = 2);
  expect "cli: one exclusion line" (lines (path "ok.jsonl") = 1);
  expect "cli: summary written" (Sys.file_exists (path "ok.json"));
  expect "cli: VALUE refused with exit 2" (cmd "hv.tsv" "bad" = 2);
  expect
    "cli: nothing left behind on refusal"
    (List.for_all
       (fun n -> not (Sys.file_exists (path n)))
       [ "bad.tsv"; "bad.jsonl"; "bad.json"; "bad.tsv.partial"; "bad.jsonl.partial" ]);
  finish ()
;;

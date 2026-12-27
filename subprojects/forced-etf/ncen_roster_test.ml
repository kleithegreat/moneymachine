(* Synthetic tests for Ncen_roster: allowlist canary, protected dates, point-in-time vs lag,
   and survivor-free exit/continuation tracking. *)

let check cond msg = if not cond then failwith ("ncen_roster_test: " ^ msg)

let contains haystack needle =
  let n = String.length haystack
  and m = String.length needle in
  let rec go i =
    if i + m > n
    then false
    else if String.sub haystack i m = needle
    then true
    else go (i + 1)
  in
  go 0
;;

let write_zip path entries =
  let z = Zip.open_out path in
  Fun.protect
    ~finally:(fun () -> Zip.close_out z)
    (fun () -> List.iter (fun (name, body) -> Zip.add_entry body z name) entries)
;;

let tsv rows = String.concat "\n" (List.map (String.concat "\t") rows) ^ "\n"
let canary = "FORBIDDEN_PRICE_CANARY_987654"

let make_archive path ~subs ~regs ~funds ~terms ~classes ~exchanges ~etf_extra =
  let entries =
    [ ( "SUBMISSION.tsv"
      , tsv
          ([ [ "ACCESSION_NUMBER"
             ; "SUBMISSION_TYPE"
             ; "CIK"
             ; "FILING_DATE"
             ; "REPORT_ENDING_PERIOD"
             ; "IS_REPORT_PERIOD_LT_12MONTH"
             ]
           ]
           @ subs) )
    ; ( "REGISTRANT.tsv"
      , tsv
          ([ [ "ACCESSION_NUMBER"
             ; "REGISTRANT_NAME"
             ; "CIK"
             ; "IS_FIRST_FILING"
             ; "IS_LAST_FILING"
             ; "COUNTRY"
             ; "INVESTMENT_COMPANY_TYPE"
             ; "FIDELITY_BOND_CLAIMED_AMOUNT"
             ]
           ]
           @ regs) )
    ; ( "FUND_REPORTED_INFO.tsv"
      , tsv
          ([ [ "FUND_ID"
             ; "ACCESSION_NUMBER"
             ; "FUND_NAME"
             ; "SERIES_ID"
             ; "IS_FIRST_FILING"
             ; "IS_ETF"
             ; "IS_ETMF"
             ; "IS_INDEX"
             ; "IS_MULTI_INVERSE_INDEX"
             ; "RETURN_B4_FEES_AND_EXPENSES"
             ; "MARKET_PRICE_PER_SHARE"
             ; "NAV_PER_SHARE"
             ; "MONTHLY_AVG_NET_ASSETS"
             ]
           ]
           @ funds) )
    ; ( "TERMINATED_ORGANIZATION.tsv"
      , tsv
          ([ [ "ACCESSION_NUMBER"; "SERIES_NAME"; "SERIES_ID"; "TERMINATION_DATE" ] ]
           @ terms) )
    ; ( "SHARES_OUTSTANDING.tsv"
      , tsv ([ [ "FUND_ID"; "CLASS_NAME"; "CLASS_ID"; "TICKER" ] ] @ classes) )
    ; ( "SECURITY_EXCHANGE.tsv"
      , tsv ([ [ "FUND_ID"; "FUND_EXCHANGE"; "FUND_TICKER_SYMBOL" ] ] @ exchanges) )
    ]
    @ etf_extra
  in
  write_zip path entries
;;

let with_temp_dir f =
  let d = Filename.temp_file "ncen_test" "" in
  Sys.remove d;
  Sys.mkdir d 0o755;
  let rec rm p =
    if Sys.is_directory p
    then (
      Array.iter (fun x -> rm (Filename.concat p x)) (Sys.readdir p);
      Sys.rmdir p)
    else Sys.remove p
  in
  Fun.protect ~finally:(fun () -> if Sys.file_exists d then rm d) (fun () -> f d)
;;

let test_main_and_canary () =
  with_temp_dir (fun d ->
    let z23 = Filename.concat d "2023q4_ncen.zip" in
    let z24 = Filename.concat d "2024q1_ncen.zip" in
    let z25 = Filename.concat d "2025q1_ncen.zip" in
    make_archive
      z23
      ~subs:[ [ "0001-23-000001"; "N-CEN"; "100001"; "15-DEC-2023"; "31-OCT-2023"; "N" ] ]
      ~regs:
        [ [ "0001-23-000001"
          ; "Alpha ETF Trust"
          ; "100001"
          ; "N"
          ; "N"
          ; "US"
          ; "N-1A"
          ; canary
          ]
        ]
      ~funds:
        [ [ "F1"
          ; "0001-23-000001"
          ; "Alpha Continuing ETF"
          ; "S000000001"
          ; "N"
          ; "Y"
          ; "N"
          ; "Y"
          ; "N"
          ; canary
          ; canary
          ; canary
          ; canary
          ]
        ]
      ~terms:[]
      ~classes:[ [ "F1"; "ETF Shares"; "C000000001"; "ALPH" ] ]
      ~exchanges:[ [ "F1"; "NYSE Arca"; "ALPH" ] ]
      ~etf_extra:
        [ "ETF.tsv", "FUND_ID\tANNUAL_DIFF_B4_FEE_EXPENSE\nF1\t" ^ canary ^ "\n" ];
    make_archive
      z24
      ~subs:[ [ "0002-24-000001"; "N-CEN"; "100002"; "14-MAR-2024"; "31-DEC-2023"; "N" ] ]
      ~regs:
        [ [ "0002-24-000001"; "Beta ETF Trust"; "100002"; "N"; "N"; "US"; "N-1A"; canary ]
        ]
      ~funds:
        [ [ "F2"
          ; "0002-24-000001"
          ; "Beta Exiting ETF"
          ; "S000000002"
          ; "N"
          ; "Y"
          ; "N"
          ; "Y"
          ; "N"
          ; canary
          ; canary
          ; canary
          ; canary
          ]
        ]
      ~terms:[]
      ~classes:[ [ "F2"; "ETF Shares"; "C000000002"; "BETA" ] ]
      ~exchanges:[ [ "F2"; "NASDAQ"; "BETA" ] ]
      ~etf_extra:[];
    make_archive
      z25
      ~subs:
        [ [ "0001-25-000001"; "N-CEN"; "100001"; "15-JAN-2025"; "31-OCT-2025"; "N" ]
        ; [ "0002-25-000001"; "N-CEN"; "100002"; "10-MAR-2025"; "31-DEC-2024"; "N" ]
        ]
      ~regs:
        [ [ "0001-25-000001"
          ; "Alpha ETF Trust"
          ; "100001"
          ; "N"
          ; "N"
          ; "US"
          ; "N-1A"
          ; canary
          ]
        ; [ "0002-25-000001"; "Beta ETF Trust"; "100002"; "N"; "Y"; "US"; "N-1A"; canary ]
        ]
      ~funds:
        [ [ "F3"
          ; "0001-25-000001"
          ; "Alpha Continuing ETF"
          ; "S000000001"
          ; "N"
          ; "Y"
          ; "N"
          ; "Y"
          ; "N"
          ; canary
          ; canary
          ; canary
          ; canary
          ]
        ; [ "F4"
          ; "0002-25-000001"
          ; "Beta Exiting ETF"
          ; "S000000002"
          ; "N"
          ; "Y"
          ; "N"
          ; "Y"
          ; "N"
          ; canary
          ; canary
          ; canary
          ; canary
          ]
        ]
      ~terms:[ [ "0002-25-000001"; "Beta Exiting ETF"; "S000000002"; "10/2024" ] ]
      ~classes:
        [ [ "F3"; "ETF Shares"; "C000000001"; "ALPH" ]
        ; [ "F4"; "ETF Shares"; "C000000002"; "BETA" ]
        ]
      ~exchanges:[ [ "F3"; "NYSE Arca"; "ALPH" ]; [ "F4"; "NASDAQ"; "BETA" ] ]
      ~etf_extra:[];
    let r =
      Ncen_roster.run
        { as_of = "2023-12-31"
        ; track_from = "2024-01-01"
        ; track_until = "2025-12-31"
        ; check_series = [ "S000000001"; "S000000002"; "S999999999" ]
        ; synthetic = true
        }
        [ z23; z24; z25 ]
    in
    let open Yojson.Safe.Util in
    let j = r.summary in
    let all_text =
      Yojson.Safe.to_string j
      ^ String.concat "\n" r.roster_tsv
      ^ String.concat "\n" r.crosscheck_tsv
    in
    check (not (contains all_text canary)) "forbidden canary leaked into output";
    check (to_int (member "etf_tsv_present_and_skipped" j) = 1) "ETF.tsv skip count";
    let ra = member "roster_as_of" j in
    check (to_int (member "known_by_as_of" ra) = 1) "known_by_as_of should be 1";
    check
      (to_int (member "period_2023_filed_after_as_of" ra) = 1)
      "period_2023_filed_after_as_of should be 1";
    let tr = member "tracking_2024_2025" j in
    check (to_int (member "continuing_through_2025" tr) = 1) "continuing should be 1";
    check (to_int (member "terminated_in_2024_2025" tr) = 1) "terminated should be 1";
    let cc = to_list (member "crosscheck" j) in
    check
      (List.length cc = 3)
      "crosscheck must preserve missing series without replacement";
    check
      (to_bool (member "present_in_any_archive" (List.nth cc 2)) = false)
      "missing series flag";
    check
      (List.map to_string (to_list (member "terminated_months" (List.nth cc 1)))
       = [ "2024-10" ])
      "termination month parsed";
    match r.roster_tsv with
    | header :: rows ->
      let cols = String.split_on_char '\t' header in
      let n = List.length cols in
      check (List.nth cols (n - 2) = "is_index") "roster header is_index";
      check (List.nth cols (n - 1) = "is_multi_inverse") "roster header is_multi_inverse";
      let alpha =
        List.find (fun line -> String.starts_with ~prefix:"S000000001\t" line) rows
        |> String.split_on_char '\t'
      in
      check (List.length alpha = n) "roster row width matches header";
      check (List.nth alpha (n - 2) = "Y") "alpha is_index";
      check (List.nth alpha (n - 1) = "N") "alpha is_multi_inverse"
    | [] -> check false "roster_tsv must have a header")
;;

let test_protected_date_refused () =
  with_temp_dir (fun d ->
    let zp = Filename.concat d "bad.zip" in
    make_archive
      zp
      ~subs:[ [ "0009-26-000001"; "N-CEN"; "100009"; "2026-11-01"; "2026-09-30"; "N" ] ]
      ~regs:[]
      ~funds:[]
      ~terms:[]
      ~classes:[]
      ~exchanges:[]
      ~etf_extra:[];
    let refused =
      try
        ignore
          (Ncen_roster.run
             { as_of = "2023-12-31"
             ; track_from = "2024-01-01"
             ; track_until = "2025-12-31"
             ; check_series = []
             ; synthetic = true
             }
             [ zp ]);
        false
      with
      | Nport_io.Refused _ -> true
    in
    check refused "filing_date >= 2026-11-01 must be refused";
    let zt = Filename.concat d "bad_term.zip" in
    make_archive
      zt
      ~subs:[ [ "0009-26-000002"; "N-CEN"; "100009"; "2026-10-15"; "2026-09-30"; "N" ] ]
      ~regs:[]
      ~funds:[]
      ~terms:[ [ "0009-26-000002"; "Bad"; "S000000099"; "11/2026" ] ]
      ~classes:[]
      ~exchanges:[]
      ~etf_extra:[];
    let refused_t =
      try
        ignore
          (Ncen_roster.run
             { as_of = "2023-12-31"
             ; track_from = "2024-01-01"
             ; track_until = "2025-12-31"
             ; check_series = []
             ; synthetic = true
             }
             [ zt ]);
        false
      with
      | Nport_io.Refused _ -> true
    in
    check refused_t "termination_date >= 2026-11 must be refused")
;;

let test_active_after_termination_conflict () =
  with_temp_dir (fun d ->
    let z1 = Filename.concat d "2024q1_ncen.zip" in
    let z2 = Filename.concat d "2025q1_ncen.zip" in
    let z3 = Filename.concat d "2026q1_ncen.zip" in
    make_archive
      z1
      ~subs:[ [ "0003-24-000001"; "N-CEN"; "100003"; "14-MAR-2024"; "31-DEC-2023"; "N" ] ]
      ~regs:
        [ [ "0003-24-000001"; "Gamma Trust"; "100003"; "N"; "N"; "US"; "N-1A"; canary ] ]
      ~funds:
        [ [ "G1"
          ; "0003-24-000001"
          ; "Gamma ETF"
          ; "S000000003"
          ; "N"
          ; "Y"
          ; "N"
          ; "N"
          ; "Y"
          ; canary
          ; canary
          ; canary
          ; canary
          ]
        ]
      ~terms:[]
      ~classes:[ [ "G1"; "ETF Shares"; "C000000003"; "GAMM" ] ]
      ~exchanges:[ [ "G1"; "NYSE Arca"; "GAMM" ] ]
      ~etf_extra:[];
    make_archive
      z2
      ~subs:[ [ "0003-25-000001"; "N-CEN"; "100003"; "14-MAR-2025"; "31-DEC-2024"; "N" ] ]
      ~regs:
        [ [ "0003-25-000001"; "Gamma Trust"; "100003"; "N"; "N"; "US"; "N-1A"; canary ] ]
      ~funds:
        [ [ "G2"
          ; "0003-25-000001"
          ; "Gamma ETF"
          ; "S000000003"
          ; "N"
          ; "Y"
          ; "N"
          ; "N"
          ; "Y"
          ; canary
          ; canary
          ; canary
          ; canary
          ]
        ]
      ~terms:[ [ "0003-25-000001"; "Gamma ETF"; "S000000003"; "06/2024" ] ]
      ~classes:[]
      ~exchanges:[]
      ~etf_extra:[];
    make_archive
      z3
      ~subs:[ [ "0003-26-000001"; "N-CEN"; "100003"; "14-MAR-2026"; "31-DEC-2025"; "N" ] ]
      ~regs:
        [ [ "0003-26-000001"; "Gamma Trust"; "100003"; "N"; "N"; "US"; "N-1A"; canary ] ]
      ~funds:
        [ [ "G3"
          ; "0003-26-000001"
          ; "Gamma ETF"
          ; "S000000003"
          ; "N"
          ; "Y"
          ; "N"
          ; "N"
          ; "Y"
          ; canary
          ; canary
          ; canary
          ; canary
          ]
        ]
      ~terms:[]
      ~classes:[]
      ~exchanges:[]
      ~etf_extra:[];
    let r =
      Ncen_roster.run
        { as_of = "2023-12-31"
        ; track_from = "2024-01-01"
        ; track_until = "2025-12-31"
        ; check_series = [ "S000000003" ]
        ; synthetic = true
        }
        [ z1; z2; z3 ]
    in
    let tr = Yojson.Safe.Util.member "tracking_2024_2025" r.summary in
    check
      (Yojson.Safe.Util.to_int
         (Yojson.Safe.Util.member "conflicting_active_after_termination" tr)
       = 1)
      "subsequent fiscal year report after termination must conflict";
    match r.roster_tsv with
    | header :: rows ->
      let n = List.length (String.split_on_char '\t' header) in
      let gamma =
        List.find (fun line -> String.starts_with ~prefix:"S000000003\t" line) rows
        |> String.split_on_char '\t'
      in
      check (List.nth gamma (n - 2) = "N") "gamma is_index";
      check (List.nth gamma (n - 1) = "Y") "gamma is_multi_inverse"
    | [] -> check false "roster_tsv must have a header")
;;

let () =
  test_main_and_canary ();
  test_protected_date_refused ();
  test_active_after_termination_conflict ();
  print_endline "ncen_roster_test: ok"
;;

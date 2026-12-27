(* Synthetic checks for Cash_conv (run with --test or no arguments) and the audit
   driver over locally fetched EDGAR files (frame, plan, audit, lines, facts). The
   driver never fetches: downloads stay in the caller's scratch directory. *)

open Cash_conv

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let filler =
  String.concat
    " "
    (List.init 40 (fun _ -> "The company continued to execute on its strategic plan."))
;;

let sgml ~accept ~form docs =
  let doc (ty, fname, body) =
    Printf.sprintf
      "<DOCUMENT>\n\
       <TYPE>%s\n\
       <SEQUENCE>1\n\
       <FILENAME>%s\n\
       <TEXT>\n\
       %s\n\
       </TEXT>\n\
       </DOCUMENT>\n"
      ty
      fname
      body
  in
  Printf.sprintf
    "<SEC-DOCUMENT>0000000001-26-000001.txt : 20260804\n\
     <SEC-HEADER>0000000001-26-000001.hdr.sgml : 20260804\n\
     <ACCEPTANCE-DATETIME>%s\n\
     ACCESSION NUMBER:\t\t0000000001-26-000001\n\
     CONFORMED SUBMISSION TYPE:\t%s\n\
     ITEM INFORMATION:\t\tResults of Operations and Financial Condition\n\
     ITEM INFORMATION:\t\tFinancial Statements and Exhibits\n\
     FILED AS OF DATE:\t\t20260804\n\
     </SEC-HEADER>\n\
     %s</SEC-DOCUMENT>\n"
    accept
    form
    (String.concat "" (List.map doc docs))
;;

let row cells =
  "<tr>" ^ String.concat "" (List.map (Printf.sprintf "<td>%s</td>") cells) ^ "</tr>"
;;

let release_html rows =
  Printf.sprintf
    "<html><body><p>Acme Widgets Reports Second Quarter 2026 Results</p>\n\
     <p>Net income was $5.0 million, or $0.50 per diluted share. Adjusted EBITDA was \
     $9.0 million.</p>\n\
     <table>%s</table><p>%s</p></body></html>"
    (String.concat "\n" (List.map row rows))
    filler
;;

let base_rows =
  [ [ "(in thousands)"; "Six months 2026"; "2025" ]
  ; [ "Revenue"; "$"; "50,000"; "$"; "45,000" ]
  ; [ "Net income"; "$"; "10,000"; "$"; "4,000" ]
  ; [ "Net income per diluted share"; "$"; "0.50"; "$"; "0.40" ]
  ; [ "Accounts receivable, net"; "20,000"; "15,000" ]
  ; [ "Total assets"; "200,000"; "190,000" ]
  ]
;;

let eightk ?(accept = "20260804161500") rows =
  sgml
    ~accept
    ~form:"8-K"
    [ "8-K", "form8k.htm", "<html><body><p>Item 2.02 Results</p></body></html>"
    ; "EX-99.1", "ex991.htm", release_html rows
    ]
;;

let ctx id period =
  Printf.sprintf
    "<xbrli:context id=\"%s\"><xbrli:entity><xbrli:identifier \
     scheme=\"http://www.sec.gov/CIK\">0000000001</xbrli:identifier>%s</xbrli:entity><xbrli:period>%s</xbrli:period></xbrli:context>"
    id
    (if id = "seg"
     then
       "<xbrli:segment><xbrldi:explicitMember \
        dimension=\"us-gaap:StatementBusinessSegmentsAxis\">a:X</xbrldi:explicitMember></xbrli:segment>"
     else "")
    period
;;

let dur a b =
  Printf.sprintf
    "<xbrli:startDate>%s</xbrli:startDate><xbrli:endDate>%s</xbrli:endDate>"
    a
    b
;;

let inst d = Printf.sprintf "<xbrli:instant>%s</xbrli:instant>" d

let nf ?(sign = false) ?(scale = 3) name c text =
  Printf.sprintf
    "<ix:nonFraction name=\"us-gaap:%s\" contextRef=\"%s\" unitRef=\"usd\" \
     decimals=\"-3\" scale=\"%d\"%s format=\"ixt:num-dot-decimal\">%s</ix:nonFraction>"
    name
    c
    scale
    (if sign then " sign=\"-\"" else "")
    text
;;

let tenq
      ?(shell = "ixt:booleanfalse")
      ?(exchange = "The Nasdaq Stock Market LLC")
      ?(text = "")
      facts
  =
  Printf.sprintf
    "<html><body><div style=\"display:none\"><ix:header><ix:hidden>\n\
     <ix:nonNumeric name=\"dei:DocumentPeriodEndDate\" contextRef=\"ytd\" \
     format=\"ixt:date-monthname-day-year-en\">June 30, 2026</ix:nonNumeric>\n\
     <ix:nonNumeric name=\"dei:EntityShellCompany\" contextRef=\"ytd\" \
     format=\"%s\">x</ix:nonNumeric>\n\
     <ix:nonNumeric name=\"dei:EntityFilerCategory\" contextRef=\"ytd\">Accelerated \
     Filer</ix:nonNumeric>\n\
     <ix:nonNumeric name=\"dei:SecurityExchangeName\" contextRef=\"seg\" \
     format=\"ixt-sec:exchnameen\">%s</ix:nonNumeric>\n\
     </ix:hidden><ix:resources>%s</ix:resources></ix:header></div>\n\
     <table>%s</table><p>%s</p></body></html>"
    shell
    exchange
    (String.concat
       "\n"
       [ ctx "ytd" (dur "2026-01-01" "2026-06-30")
       ; ctx "ytdp" (dur "2025-01-01" "2025-06-30")
       ; ctx "q" (dur "2026-04-01" "2026-06-30")
       ; ctx "qp" (dur "2025-04-01" "2025-06-30")
       ; ctx "i" (inst "2026-06-30")
       ; ctx "io" (inst "2025-12-31")
       ; ctx "seg" (dur "2026-01-01" "2026-06-30")
       ])
    (String.concat "\n" (List.map (fun f -> row [ "x"; f ]) facts))
    text
;;

let base_facts =
  [ nf "NetCashProvidedByUsedInOperatingActivities" "ytd" "1,000"
  ; nf "NetCashProvidedByUsedInOperatingActivities" "ytdp" "8,000"
  ; nf "NetCashProvidedByUsedInOperatingActivities" "seg" "99,999"
  ; nf "NetIncomeLoss" "ytd" "10,000"
  ; nf "NetIncomeLoss" "ytdp" "4,000"
  ; nf "NetIncomeLoss" "q" "6,000"
  ; nf "NetIncomeLoss" "qp" "2,500"
  ; nf "Assets" "i" "200,000"
  ; nf "Assets" "io" "190,000"
  ; nf "AccountsReceivableNetCurrent" "i" "20,000"
  ; nf "AccountsReceivableNetCurrent" "io" "15,000"
  ; nf "InventoryNet" "i" "40,000"
  ; nf "InventoryNet" "io" "20,000"
  ; nf "IncreaseDecreaseInAccountsReceivable" "ytd" "5,000"
  ; nf "IncreaseDecreaseInInventories" "ytd" "20,000"
  ; nf "IncreaseDecreaseInAccountsPayable" "ytd" "2,000"
  ; nf "Revenues" "ytd" "100,000"
  ; nf "Revenues" "ytdp" "95,000"
  ]
;;

let ok = Ok ()

let flags_of ?(pit = ok) k q =
  let v = judge ~pit (extract_release (parse_submission k)) (extract_filing q) in
  v.usable, List.map flag_name v.flags
;;

let index_fixture =
  {|<html><head><title>EDGAR Filing Documents for 0000000001-26-000009</title></head><body>
<div id="PageTitle">Filing Detail</div>
<div id="formDiv"><div id="formHeader"><div id="formName"><strong>Form 10-Q</strong> - Quarterly report [Sections 13 or 15(d)]:</div>
<div id="secNum"><strong><acronym title="Securities and Exchange Commission">SEC</acronym> Accession <acronym title="Number">No.</acronym></strong> 0000000001-26-000009</div></div>
<div class="formContent"><div class="formGrouping"><div class="infoHead">Filing Date</div><div class="info">2026-08-07</div>
<div class="infoHead">Accepted</div><div class="info">2026-08-07 16:30:05</div>
<div class="infoHead">Documents</div><div class="info">60</div></div>
<div class="formGrouping"><div class="infoHead">Period of Report</div><div class="info">2026-06-30</div></div></div></div>
<table class="tableFile" summary="Document Format Files">
<tr><th scope="col">Seq</th><th scope="col">Description</th><th scope="col">Document</th><th scope="col">Type</th><th scope="col">Size</th></tr>
<tr><td scope="row">1</td><td scope="row">10-Q</td><td scope="row"><a href="/ix?doc=/Archives/edgar/data/1/000000000126000009/acme-20260630.htm">acme-20260630.htm</a> &nbsp;&nbsp;<span style="color: green">iXBRL</span></td><td scope="row">10-Q</td><td scope="row">1234567</td></tr>
<tr><td scope="row">2</td><td scope="row">EX-31.1</td><td scope="row"><a href="/Archives/edgar/data/1/000000000126000009/ex311.htm">ex311.htm</a></td><td scope="row">EX-31.1</td><td scope="row">12345</td></tr>
</table>
<div class="companyInfo"><span class="companyName">ACME WIDGETS INC (Filer) <acronym title="Central Index Key">CIK</acronym>: <a href="/cgi-bin/browse-edgar?action=getcompany&amp;CIK=0000000001">0000000001 (see all company filings)</a></span>
<p class="identInfo"><acronym title="Internal Revenue Service Number">IRS No.</acronym>: <strong>000000000</strong> | State of Incorp.: <strong>DE</strong> | Fiscal Year End: <strong>1231</strong><br />Type: <strong>10-Q</strong> | Act: <strong>34</strong> | File No.: <a href="#"><strong>001-00001</strong></a><br /><acronym title="Standard Industrial Code">SIC</acronym>: <b><a href="#">3714</a></b> Motor Vehicle Parts &amp; Accessories<br />Office of Manufacturing</p></div>
</body></html>|}
;;

let tests () =
  (* Calendar and PIT *)
  check
    "iso and month-name dates agree"
    (days_of_any_date "June 30, 2026" = days_of_date "2026-06-30");
  check "abbreviated month" (days_of_any_date "Jun. 30, 2026" = days_of_date "20260630");
  check "epoch" (days_of_date "1970-01-01" = Some 0);
  check "bad date" (days_of_date "2026-13-01" = None);
  check
    "timestamp forms normalise alike"
    (norm_timestamp "20260804161500" = norm_timestamp "2026-08-04T16:15:00.000Z"
     && norm_timestamp "20260804161500" = Some "2026-08-04T16:15:00");
  check
    "pit ok"
    (pit_check ~release:"20260804161500" ~filing:"2026-08-07T16:30:00.000Z" = ok);
  check
    "pit: release after filing fails"
    (Result.is_error (pit_check ~release:"20260808000000" ~filing:"20260807163000"));
  check
    "pit: same second fails"
    (Result.is_error (pit_check ~release:"20260807163000" ~filing:"20260807163000"));
  check
    "pit: filing in embargo fails closed"
    (Result.is_error (pit_check ~release:"20261030120000" ~filing:"20261101000000"));
  check
    "pit: release in embargo fails closed"
    (Result.is_error (pit_check ~release:"20261101000001" ~filing:"20261102000000"));
  check
    "pit: exactly 21 days ok"
    (pit_check ~release:"20260717163000" ~filing:"20260807163000" = ok);
  check
    "pit: 21 days + 1 s fails"
    (Result.is_error (pit_check ~release:"20260717162959" ~filing:"20260807163000"));
  check
    "pit: garbage fails"
    (Result.is_error (pit_check ~release:"soon" ~filing:"20260807163000"));
  (* Numbers and HTML *)
  check "paren negative" (cell_numbers "(1,234" = [ -1234. ]);
  check "dash cell is zero" (cell_numbers "$ -" = [ 0. ]);
  check "empty cell" (cell_numbers ")" = []);
  check "million scaling" (prose_numbers "was $5.2 million, up" = [ 5.2e6 ]);
  check
    "years, percents and footnotes skipped"
    (prose_numbers "in 2026 rose 12.5% (1) to 7" = [ 7. ]);
  check "glued tokens skipped" (prose_numbers "Form 10-Q and Q2 results" = []);
  check
    "table row lines"
    (html_lines "<table><tr><td>Net income</td><td>$</td><td>5,000</td></tr></table>"
     = [ "Net income | $ | 5,000" ]);
  check
    "block tags inside cells keep the row"
    (html_lines
       "<table><tr><td><p>Deferred \
        revenue</p></td><td><p>3,872</p></td></tr><tr><td><div>AR</div></td><td><div>1<br/>2</div></td></tr></table><p>after</p>"
     = [ "Deferred revenue | 3,872"; "AR | 1 2"; "after" ]);
  check
    "entities, utf-8 dash and hidden header"
    (html_lines
       "<div><ix:header>secret 2026-06-30</ix:header>Cash&nbsp;&#8212;\xe2\x80\x94 &amp; \
        co</div><script>x</script>"
     = [ "Cash -- & co" ]);
  check
    "plain text kept line by line"
    (html_lines "Net income 5\nTotal 6" = [ "Net income 5"; "Total 6" ]);
  (* SGML *)
  let sub = parse_submission (eightk base_rows) in
  check
    "sgml header"
    (sub.acceptance = Some "2026-08-04T16:15:00" && sub.form = Some "8-K");
  check
    "sgml documents"
    (List.map (fun d -> d.doc_type) sub.documents = [ "8-K"; "EX-99.1" ]
     && (List.nth sub.documents 1).filename = "ex991.htm");
  (* Release extraction and baseline *)
  let r = extract_release sub in
  check "release found" r.found;
  check "release lines" (r.has_ni && r.has_ar && r.has_balance_sheet && not r.has_cfo);
  check "release table NI first number" (r.ni_table && r.ni_nums = [ 10000.; 4000. ]);
  check "release no inventory/AP" ((not r.has_inv) && not r.has_ap);
  check "release non-GAAP" r.non_gaap;
  let b = baseline r in
  check
    "baseline without CFO"
    (b.b_cfo = None && b.b_ratio = None && b.b_wc_lines = 1 && not b.b_flag);
  let cfo_rows =
    base_rows @ [ [ "Net cash provided by operating activities"; "1,000"; "8,000" ] ]
  in
  let b2 = baseline (extract_release (parse_submission (eightk cfo_rows))) in
  check "baseline ratio and flag" (b2.b_ratio = Some 0.1 && b2.b_flag);
  let prose_cfo =
    extract_release
      (parse_submission
         (sgml
            ~accept:"20260804161500"
            ~form:"8-K"
            [ ( "EX-99.1"
              , "a.htm"
              , "<html><p>Net loss was $2.0 million. Cash used in operations was $3.1 \
                 million for the quarter.</p><p>"
                ^ filler
                ^ "</p></html>" )
            ]))
  in
  check
    "prose CFO"
    (prose_cfo.has_cfo && prose_cfo.cfo_nums = [ 3.1e6 ] && not prose_cfo.cfo_table);
  check "prose NI" (List.hd prose_cfo.ni_nums = 2.0e6);
  let fcf_only =
    extract_release
      (parse_submission
         (sgml
            ~accept:"20260804161500"
            ~form:"8-K"
            [ ( "EX-99.1"
              , "a.htm"
              , "<html><p>Net income was $2.0 million. Free cash flow, defined as net \
                 cash provided by operating activities less capex, was $1.0 \
                 million.</p><p>"
                ^ filler
                ^ "</p></html>" )
            ]))
  in
  check
    "free cash flow is not CFO but counts as cash"
    (fcf_only.has_fcf && not fcf_only.has_cfo);
  let missing =
    extract_release (parse_submission (sgml ~accept:"20260804161500" ~form:"8-K" []))
  in
  check "no release" (not missing.found);
  (* Inline XBRL *)
  let q = tenq base_facts in
  let ix = parse_ixbrl q in
  check "period end from dei" (ix.period_end = days_of_date "2026-06-30");
  check
    "dimensional context dropped"
    (List.for_all (fun f -> f.value <> 99_999_000.) ix.facts);
  check "dei boolean format" (List.assoc_opt "EntityShellCompany" ix.dei = Some "false");
  let f = extract_filing q in
  check "ytd CFO and prior" (f.cfo = Some 1e6 && f.cfo_prior = Some 8e6);
  check
    "ytd and quarter NI"
    (f.ni = Some 1e7 && f.ni_q = Some 6e6 && f.ni_q_prior = Some 2.5e6);
  check "instants" (f.assets = Some 2e8 && f.ar_open = Some 1.5e7 && f.inv = Some 4e7);
  check "ytd length" (f.ytd_days = Some 180);
  check
    "shell false, category"
    (f.shell = Some false && f.filer_category = Some "Accelerated Filer");
  let neg =
    extract_filing
      (tenq
         [ nf ~sign:true "NetCashProvidedByUsedInOperatingActivities" "ytd" "2,500"
         ; nf ~scale:6 "NetIncomeLoss" "ytd" "1.5"
         ])
  in
  check "sign and scale" (neg.cfo = Some (-2.5e6) && neg.ni = Some 1.5e6);
  let shell = extract_filing (tenq ~shell:"ixt:booleantrue" base_facts) in
  check "shell true" (shell.shell = Some true);
  (* Mentions *)
  let active =
    "During the period the Company sold receivables of $5.0 million under its \
     receivables purchase agreement."
  in
  check "active factoring" (active_mention active [ "receivables purchase agreement" ]);
  check
    "ASU boilerplate is not activity"
    (not
       (active_mention
          "In September 2022, the FASB issued ASU 2022-04 on supplier finance programs. \
           Other text."
          [ "supplier finance program" ]));
  check
    "negated program is not activity"
    (not
       (active_mention
          "The Company does not have any supplier finance programs."
          [ "supplier finance program" ]));
  check
    "one active sentence suffices"
    (active_mention
       "We do not use supplier finance programs. We entered a supplier finance program \
        with a bank in May 2026."
       [ "supplier finance program" ]);
  (* Judge *)
  check
    "cash-flow reveal: release lacks CFO, filing gap"
    (flags_of (eightk base_rows) q = (true, [ "cash_flow_reveal"; "balance_sheet_reveal" ])
    );
  check
    "release CFO present: no cash-flow reveal"
    (flags_of (eightk (cfo_rows @ [ [ "Inventories"; "40,000"; "20,000" ] ])) q
     = (true, []));
  check
    "revision: aligned prior, changed current"
    (flags_of
       (eightk
          (base_rows
           @ [ [ "Net cash provided by operating activities"; "1,500"; "8,000" ]
             ; [ "Inventories"; "40,000" ]
             ]))
       q
     = (true, [ "revision" ]));
  check
    "no revision when release period unaligned"
    (flags_of
       (eightk
          (base_rows
           @ [ [ "Net cash provided by operating activities"; "700"; "3,000" ]
             ; [ "Inventories"; "40,000" ]
             ]))
       q
     = (true, []));
  check
    "NI revision"
    (flags_of
       (eightk
          ([ [ "Net income"; "$"; "6,500"; "$"; "2,500" ]; [ "Total assets"; "200,000" ] ]
           @ [ [ "Net cash provided by operating activities"; "1,000"; "8,000" ]
             ; [ "Accounts receivable"; "1" ]
             ; [ "Inventories"; "1" ]
             ]))
       q
     = (true, [ "revision" ]));
  let program =
    tenq
      ~text:
        "Under the Company's receivables purchase agreement, receivables of $9.0 million \
         were sold in the period."
      base_facts
  in
  check
    "financing program unmentioned in release"
    (List.mem "financing_program" (snd (flags_of (eightk cfo_rows) program)));
  let restr = tenq (nf "PaymentsForRestructuring" "ytd" "1,500" :: base_facts) in
  check
    "restructuring cash behind non-GAAP"
    (List.mem "restructuring_cash" (snd (flags_of (eightk cfo_rows) restr)));
  let acq =
    tenq (nf "PaymentsToAcquireBusinessesNetOfCashAcquired" "ytd" "30,000" :: base_facts)
  in
  check
    "acquisition suppresses bloat"
    (not (List.mem "balance_sheet_reveal" (snd (flags_of (eightk base_rows) acq))));
  check
    "PIT failure makes the pair unusable"
    (flags_of ~pit:(Error "late") (eightk base_rows) q = (false, []));
  check
    "missing filing CFO is unusable"
    (flags_of (eightk base_rows) (tenq [ nf "NetIncomeLoss" "ytd" "1" ]) = (false, []));
  let healthy =
    tenq
      [ nf "NetCashProvidedByUsedInOperatingActivities" "ytd" "12,000"
      ; nf "NetIncomeLoss" "ytd" "10,000"
      ; nf "Assets" "i" "200,000"
      ; nf "IncreaseDecreaseInAccountsReceivable" "ytd" "1,000"
      ]
  in
  check
    "healthy conversion: usable, not incremental"
    (flags_of (eightk base_rows) healthy = (true, []));
  check
    "viability floor"
    (viable ~incremental:27 ~total:100 && not (viable ~incremental:26 ~total:100));
  check "viability empty" (not (viable ~incremental:0 ~total:0));
  check
    "call: PASS needs counts and hand precision"
    (call ~structural:30 ~total:100 ~confirmed:9 ~inspected:10 = "PASS"
     && call ~structural:30 ~total:100 ~confirmed:8 ~inspected:10 = "KILL"
     && call ~structural:30 ~total:100 ~confirmed:5 ~inspected:5 = "KILL"
     && call ~structural:26 ~total:100 ~confirmed:10 ~inspected:10 = "KILL");
  (* Screen and structural flags *)
  let s = screen (extract_filing q) in
  check
    "screen ratios"
    (s.s_conv = Some 0.1
     && s.s_accruals = Some 0.045
     && s.s_weak
     && s.s_bloat
     && s.s_ni_growth = Some 1.5);
  let hs = screen (extract_filing healthy) in
  check "screen healthy" ((not hs.s_weak) && not hs.s_bloat);
  check
    "release-only flags are not structural"
    ((not (structural Cash_flow_reveal))
     && (not (structural Balance_sheet_reveal))
     && structural Financing_program
     && structural Revision);
  let v =
    judge
      ~pit:ok
      (extract_release (parse_submission (eightk base_rows)))
      (extract_filing q)
  in
  check
    "cash-flow reveal is not structural"
    (v.incremental && not v.structural_incremental);
  check
    "acquisition distortion under screen bloat"
    (List.mem "acquisition_distortion" (snd (flags_of (eightk base_rows) acq)));
  let dr =
    tenq (nf "IncreaseDecreaseInContractWithCustomerLiability" "ytd" "5,000" :: base_facts)
  in
  check
    "deferred revenue swing absent from release"
    (List.mem "deferred_revenue" (snd (flags_of (eightk cfo_rows) dr)));
  check
    "deferred revenue in release: no flag"
    (not
       (List.mem
          "deferred_revenue"
          (snd (flags_of (eightk (cfo_rows @ [ [ "Deferred revenue"; "9,000" ] ])) dr))));
  let small_sf =
    tenq
      ~text:"We have a supplier finance program with a bank; invoices are confirmed."
      (nf "SupplierFinanceProgramObligation" "i" "100" :: base_facts)
  in
  check
    "immaterial tagged supplier finance"
    (not (List.mem "financing_program" (snd (flags_of (eightk cfo_rows) small_sf))));
  let big_sf =
    tenq
      ~text:"We have a supplier finance program with a bank; invoices are confirmed."
      (nf "SupplierFinanceProgramObligation" "i" "5,000" :: base_facts)
  in
  check
    "material tagged supplier finance"
    (List.mem "financing_program" (snd (flags_of (eightk cfo_rows) big_sf)));
  (* Sampling *)
  let idx =
    "Form Type   Company Name   CIK   Date Filed  File Name\n\
     ----------------------------------------------\n\
     10-Q        ACME WIDGETS INC      1     20260807    \
     edgar/data/1/0000000001-26-000009.txt\n\
     10-Q        ACME WIDGETS INC      1     20260807    \
     edgar/data/1/0000000001-26-000009.txt\n\
     10-K/A      OTHER CO              2     20260807    \
     edgar/data/2/0000000002-26-000001.txt\n\
     SC 13G      HOLDER LP             3     20260807    \
     edgar/data/3/0000000003-26-000001.txt\n\
     8-K         ACME WIDGETS INC      1     20260804    \
     edgar/data/1/0000000001-26-000007.txt\n\
     8-K/A       ACME WIDGETS INC      1     20260805    \
     edgar/data/1/0000000001-26-000008.txt\n\
     10-K        THIRD CO INC          4     20260807    \
     edgar/data/4/0000000004-26-000002.txt\n"
  in
  let rows = parse_form_index idx in
  check
    "form index"
    (rows
     = [ "10-Q", 1, "2026-08-07", "0000000001-26-000009"
       ; "8-K", 1, "2026-08-04", "0000000001-26-000007"
       ; "10-K", 4, "2026-08-07", "0000000004-26-000002"
       ]);
  check
    "order key is SHA-256"
    (order_key "abc" = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
  let more =
    rows
    @ [ "8-K", 1, "2026-07-10", "0000000001-26-000005"
      ; "8-K", 1, "2026-07-20", "0000000001-26-000006"
      ; "8-K", 1, "2026-08-10", "0000000001-26-000010"
      ; "8-K", 9, "2026-08-05", "0000000009-26-000001"
      ]
  in
  check
    "release candidates: same CIK, 22 days back, latest first"
    (release_candidates more ~cik:1 ~date:"2026-08-07"
     = [ "0000000001-26-000007"; "0000000001-26-000006" ]);
  check
    "space timestamp"
    (norm_timestamp "2026-08-05 16:05:12" = Some "2026-08-05T16:05:12");
  check "8-K items from titles" (sub.items = [ "2.02"; "9.01" ]);
  check
    "8-K items from tagged header"
    ((parse_submission "<SEC-HEADER>\n<ITEMS>2.02\n<ITEMS>9.01\n</SEC-HEADER>\n").items
     = [ "2.02"; "9.01" ]);
  check "release ok" (release_ok ~filing_accept:"2026-08-07T16:30:00" sub = ok);
  check
    "release without 2.02"
    (Result.is_error
       (release_ok ~filing_accept:"2026-08-07T16:30:00" { sub with items = [ "8.01" ] }));
  check
    "release after filing"
    (Result.is_error (release_ok ~filing_accept:"2026-08-04T09:00:00" sub));
  check
    "8-K/A is not a release"
    (Result.is_error
       (release_ok ~filing_accept:"2026-08-07T16:30:00" { sub with form = Some "8-K/A" }));
  let page = parse_index_page index_fixture in
  check
    "index page fields"
    (page.ip_accept = Some "2026-08-07T16:30:05"
     && page.ip_form = Some "10-Q"
     && page.ip_period = Some "2026-06-30"
     && page.ip_sic = Some 3714);
  check
    "index page primary document"
    (page.ip_primary = Some "/Archives/edgar/data/1/000000000126000009/acme-20260630.htm");
  check "SIC eligible" (sic_eligible (Some 3714) = ok);
  check "REIT excluded" (Result.is_error (sic_eligible (Some 6798)));
  check "SPAC excluded" (Result.is_error (sic_eligible (Some 6770)));
  check "bank excluded" (Result.is_error (sic_eligible (Some 6022)));
  check "no SIC excluded" (Result.is_error (sic_eligible None));
  let fd = extract_filing q in
  check
    "cover exchange"
    (fd.exchanges = [ "The Nasdaq Stock Market LLC" ] && listed fd = ok);
  check
    "NYSE American listed"
    (listed { fd with exchanges = [ "NYSE American LLC" ] } = ok);
  check "no exchange is unlisted" (Result.is_error (listed { fd with exchanges = [] }));
  check "doc eligible" (doc_eligible fd = ok);
  check "shell excluded" (Result.is_error (doc_eligible { fd with shell = Some true }));
  check
    "mega large accelerated excluded"
    (Result.is_error
       (doc_eligible
          { fd with filer_category = Some "Large Accelerated Filer"; assets = Some 2e10 }));
  check
    "tiny non-accelerated excluded"
    (Result.is_error
       (doc_eligible
          { fd with filer_category = Some "Non-accelerated Filer"; assets = Some 1e7 }));
  check
    "unknown assets kept"
    (doc_eligible { fd with filer_category = Some "Non-accelerated Filer"; assets = None }
     = ok);
  if !failures > 0
  then (
    Printf.printf "%d failures\n" !failures;
    exit 1)
;;

(* Audit driver. [run] fetches through curl with the caller's config file (which holds
   the User-Agent; this program never reads it), only from www.sec.gov, at most one
   request per 0.3 s, caching every payload under the caller's scratch directory and
   appending URL, UTC and EST stamps, HTTP code, bytes and SHA-256 to fetch.tsv there. *)

let read path = In_channel.with_open_bin path In_channel.input_all

let num = function
  | Some v -> Printf.sprintf "%.0f" v
  | None -> "NA"
;;

let civil_of_days z =
  let z = z + 719468 in
  let era = (if z >= 0 then z else z - 146096) / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let d = doy - (((153 * mp) + 2) / 5) + 1 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  let y = yoe + (era * 400) in
  (if m <= 2 then y + 1 else y), m, d
;;

let stamp t =
  let tm = Unix.gmtime t in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d"
    (tm.tm_year + 1900)
    (tm.tm_mon + 1)
    tm.tm_mday
    tm.tm_hour
    tm.tm_min
    tm.tm_sec
;;

type fetcher =
  { cache : string
  ; curlrc : string
  ; log : out_channel
  ; mutable last : float
  ; mutable failures : int
  }

let host = "https://www.sec.gov/"

let fetch fx url =
  if not (String.starts_with ~prefix:host url)
  then failwith ("refusing non-SEC URL " ^ url);
  let rel =
    String.sub url (String.length host) (String.length url - String.length host)
  in
  let name = String.map (fun c -> if c = '/' || c = '?' || c = '=' then '_' else c) rel in
  let path = Filename.concat fx.cache name in
  let miss = path ^ ".miss" in
  if Sys.file_exists path
  then Some (read path)
  else if Sys.file_exists miss
  then None
  else (
    let rec attempt k =
      let wait = fx.last +. 0.3 -. Unix.gettimeofday () in
      if wait > 0. then Unix.sleepf wait;
      let t0 = Unix.gettimeofday () in
      fx.last <- t0;
      let part = path ^ ".part"
      and code_file = path ^ ".code" in
      let cmd =
        Printf.sprintf
          "curl -sS --compressed --max-time 180 -K %s -o %s -w '%%{http_code}' %s > %s \
           2>/dev/null"
          (Filename.quote fx.curlrc)
          (Filename.quote part)
          (Filename.quote url)
          (Filename.quote code_file)
      in
      ignore (Sys.command cmd);
      let code =
        try String.trim (read code_file) with
        | _ -> "000"
      in
      (try Sys.remove code_file with
       | _ -> ());
      let body = if Sys.file_exists part then read part else "" in
      Printf.fprintf
        fx.log
        "%sZ\t%s-05:00\t%s\t%d\t%s\t%s\n%!"
        (stamp t0)
        (stamp (t0 -. 18000.))
        code
        (String.length body)
        Digestif.SHA256.(to_hex (digest_string body))
        url;
      if code = "200"
      then (
        Sys.rename part path;
        fx.failures <- 0;
        Some body)
      else (
        (try Sys.remove part with
         | _ -> ());
        if (code = "429" || code = "000" || code.[0] = '5') && k < 3
        then (
          Unix.sleepf (5. *. float_of_int (k + 1));
          attempt (k + 1))
        else (
          if code = "404"
          then Out_channel.with_open_bin miss (fun oc -> output_string oc code);
          fx.failures <- fx.failures + 1;
          if fx.failures >= 20
          then (
            prerr_endline "20 consecutive failed fetches; stopping";
            exit 3);
          None))
    in
    attempt 0)
;;

let embargo_day = Option.get (days_of_date "2026-11-01")

let run cache curlrc from_ to_ want =
  let d0 = Option.get (days_of_date from_)
  and d1 = Option.get (days_of_date to_) in
  if d1 >= embargo_day
  then (
    prerr_endline "fail closed: window reaches 2026-11-01";
    exit 2);
  let fx =
    { cache
    ; curlrc
    ; log =
        open_out_gen [ Open_append; Open_creat ] 0o644 (Filename.concat cache "fetch.tsv")
    ; last = 0.
    ; failures = 0
    }
  in
  let days = List.init (d1 - (d0 - 31) + 1) (fun i -> d0 - 31 + i) in
  let business =
    List.filter
      (fun z ->
         let w = (z + 4) mod 7 in
         w >= 1 && w <= 5)
      days
  in
  let rows =
    List.concat_map
      (fun z ->
         let y, m, d = civil_of_days z in
         let url =
           Printf.sprintf
             "%sArchives/edgar/daily-index/%04d/QTR%d/form.%04d%02d%02d.idx"
             host
             y
             (((m - 1) / 3) + 1)
             y
             m
             d
         in
         match fetch fx url with
         | Some s -> parse_form_index s
         | None -> [])
      business
  in
  if List.exists (fun (_, _, dt, _) -> Option.get (days_of_date dt) >= embargo_day) rows
  then (
    prerr_endline "fail closed: index row dated 2026-11-01 or later";
    exit 2);
  Printf.printf
    "SUM\tindex_days\t%d\nSUM\tindex_rows\t%d\n"
    (List.length business)
    (List.length rows);
  let frame =
    List.filter_map
      (fun (form, cik, dt, acc) ->
         match days_of_date dt with
         | Some x when (form = "10-Q" || form = "10-K") && x >= d0 && x <= d1 ->
           Some (order_key acc, cik, form, dt, acc)
         | _ -> None)
      rows
    |> List.sort compare
  in
  Printf.printf "SUM\tframe\t%d\n%!" (List.length frame);
  let seen = Hashtbl.create 256 in
  let excl_n = Hashtbl.create 16 in
  let per = Hashtbl.create 8 in
  let bump h k =
    Hashtbl.replace h k (1 + Option.value (Hashtbl.find_opt h k) ~default:0)
  in
  let judged = ref 0
  and usable = ref 0
  and any = ref 0
  and structural_n = ref 0
  and weak = ref 0
  and bloat = ref 0
  and no_cash = ref 0 in
  let excl acc key why =
    bump excl_n key;
    Printf.printf "EXCL\t%s\t%s\t%s\n%!" acc key why
  in
  let consider cik form dt acc =
    let ( let* ) r k =
      match r with
      | Ok x -> k x
      | Error (key, why) -> excl acc key why
    in
    let tag key = Result.map_error (fun e -> key, e) in
    let* () =
      if Hashtbl.mem seen cik
      then Error ("repeat_issuer", "issuer already in frame")
      else Ok (Hashtbl.add seen cik ())
    in
    let* cands =
      match release_candidates rows ~cik ~date:dt with
      | [] -> Error ("no_8k", "no 8-K in the index window")
      | l -> Ok l
    in
    let folder = String.concat "" (String.split_on_char '-' acc) in
    let iurl =
      Printf.sprintf "%sArchives/edgar/data/%d/%s/%s-index.htm" host cik folder acc
    in
    let* ip =
      Option.to_result
        ~none:("fetch", "index page not fetched")
        (Option.map parse_index_page (fetch fx iurl))
    in
    let* fa, primary =
      match ip.ip_accept, ip.ip_primary with
      | Some a, Some p -> Ok (a, p)
      | _ -> Error ("index_unparsed", "index page lacks acceptance or primary document")
    in
    if String.compare fa embargo_start >= 0
    then (
      Printf.eprintf "fail closed: %s accepted %s\n" acc fa;
      exit 2);
    let* () = tag "sic" (sic_eligible ip.ip_sic) in
    let oks =
      List.filter_map
        (fun racc ->
           let url = Printf.sprintf "%sArchives/edgar/data/%d/%s.txt" host cik racc in
           match Option.map parse_submission (fetch fx url) with
           | Some sub when release_ok ~filing_accept:fa sub = Ok () ->
             Some (Option.get sub.acceptance, racc, sub)
           | _ -> None)
        cands
      |> List.sort (fun (a, _, _) (b, _, _) -> compare b a)
    in
    let* raccept, racc, sub =
      match oks with
      | [] -> Error ("no_202", "no Item 2.02 8-K accepted in the 21 days before")
      | x :: _ -> Ok x
    in
    let purl = host ^ String.sub primary 1 (String.length primary - 1) in
    let* html =
      Option.to_result ~none:("fetch", "primary document not fetched") (fetch fx purl)
    in
    let f = extract_filing html in
    let* () = tag "unlisted" (listed f) in
    let* () = tag "size_or_shell" (doc_eligible f) in
    incr judged;
    let pit = pit_check ~release:raccept ~filing:fa in
    let r = extract_release sub in
    let s = screen f in
    let v = judge ~pit r f in
    let lag =
      match seconds_of_timestamp raccept, seconds_of_timestamp fa with
      | Some a, Some c -> float_of_int (c - a) /. 86400.
      | _ -> nan
    in
    if v.usable then incr usable;
    if v.incremental then incr any;
    if v.structural_incremental then incr structural_n;
    if v.usable && s.s_weak then incr weak;
    if v.usable && s.s_bloat then incr bloat;
    if r.found && not (r.has_cfo || r.has_fcf) then incr no_cash;
    List.iter (fun fl -> bump per (flag_name fl)) v.flags;
    let f3 = function
      | Some x -> Printf.sprintf "%.3f" x
      | None -> "NA"
    in
    print_endline
      (String.concat
         "\t"
         [ "ROW"
         ; string_of_int !judged
         ; string_of_int cik
         ; form
         ; acc
         ; racc
         ; Option.value ip.ip_period ~default:"NA"
         ; Printf.sprintf "%.1f" lag
         ; Option.fold ~none:"NA" ~some:string_of_int ip.ip_sic
         ; Option.value f.filer_category ~default:"NA"
         ; string_of_bool v.usable
         ; string_of_bool v.incremental
         ; string_of_bool v.structural_incremental
         ; String.concat "+" (List.map flag_name v.flags)
         ; f3 s.s_conv
         ; f3 s.s_accruals
         ; string_of_bool s.s_weak
         ; string_of_bool s.s_bloat
         ; string_of_bool r.has_cfo
         ; string_of_bool r.has_fcf
         ; num f.cfo
         ; num f.ni
         ; num f.assets
         ; String.concat "; " v.reasons
         ])
  in
  let rec go = function
    | [] -> ()
    | _ when !judged >= want -> ()
    | (_, cik, form, dt, acc) :: rest ->
      consider cik form dt acc;
      go rest
  in
  go frame;
  let pct n =
    if !judged = 0 then 0. else 100. *. float_of_int n /. float_of_int !judged
  in
  Printf.printf "SUM\tjudged\t%d\n" !judged;
  Printf.printf "SUM\tusable\t%d\t%.1f%%\n" !usable (pct !usable);
  Printf.printf "SUM\tstructural\t%d\t%.1f%%\n" !structural_n (pct !structural_n);
  Printf.printf "SUM\tany_flag\t%d\t%.1f%%\n" !any (pct !any);
  Printf.printf "SUM\tscreen_weak\t%d\nSUM\tscreen_bloat\t%d\n" !weak !bloat;
  Printf.printf "SUM\trelease_without_cfo_or_fcf\t%d\n" !no_cash;
  List.iter
    (fun (k, n) -> Printf.printf "SUM\tflag\t%s\t%d\n" k n)
    (List.sort compare (List.of_seq (Hashtbl.to_seq per)));
  List.iter
    (fun (k, n) -> Printf.printf "SUM\texcl\t%s\t%d\n" k n)
    (List.sort compare (List.of_seq (Hashtbl.to_seq excl_n)));
  Printf.printf
    "SUM\tstructural_floor\t%s\nSUM\tany_flag_floor\t%s\n"
    (if viable ~incremental:!structural_n ~total:!judged then "met" else "not met")
    (if viable ~incremental:!any ~total:!judged then "met" else "not met");
  close_out fx.log
;;

let lines path =
  let s = read path in
  let ls =
    if String.starts_with ~prefix:"<SEC-DOCUMENT>" s
    then (
      let sub = parse_submission s in
      let ex =
        List.filter
          (fun d ->
             String.starts_with ~prefix:"EX-99" (String.uppercase_ascii d.doc_type))
          sub.documents
      in
      List.concat_map (fun d -> html_lines d.body) ex)
    else html_lines s
  in
  List.iter print_endline ls
;;

let facts path =
  let f = extract_filing (read path) in
  List.iter
    (fun (k, v) -> Printf.printf "%s\t%s\n" k v)
    [ "cfo", num f.cfo
    ; "cfo_prior", num f.cfo_prior
    ; "ni", num f.ni
    ; "ni_prior", num f.ni_prior
    ; "ni_q", num f.ni_q
    ; "ni_q_prior", num f.ni_q_prior
    ; "ytd_days", Option.fold ~none:"NA" ~some:string_of_int f.ytd_days
    ; "capex", num f.capex
    ; "revenue", num f.revenue
    ; "revenue_prior", num f.revenue_prior
    ; "assets", num f.assets
    ; "ar", num f.ar
    ; "ar_open", num f.ar_open
    ; "inv", num f.inv
    ; "inv_open", num f.inv_open
    ; "ap", num f.ap
    ; "defrev", num f.defrev
    ; "d_ar", num f.d_ar
    ; "d_inv", num f.d_inv
    ; "d_ap", num f.d_ap
    ; "d_defrev", num f.d_defrev
    ; "acquisitions", num f.acquisitions
    ; "restructuring_paid", num f.restructuring_paid
    ; "supplier_finance_xbrl", num f.supplier_finance_xbrl
    ; "factoring_active", string_of_bool f.factoring_active
    ; "supplier_finance_active", string_of_bool f.supplier_finance_active
    ; "shell", Option.fold ~none:"NA" ~some:string_of_bool f.shell
    ; "filer_category", Option.value ~default:"NA" f.filer_category
    ]
;;

let () =
  match Array.to_list Sys.argv with
  | [ _ ] | [ _; "--test" ] -> tests ()
  | [ _; "run"; cache; curlrc; from_; to_; want ] ->
    run cache curlrc from_ to_ (int_of_string want)
  | [ _; "lines"; path ] -> lines path
  | [ _; "facts"; path ] -> facts path
  | _ ->
    prerr_endline
      "usage: cash-conv [--test] | run CACHE CURLRC FROM TO N | lines FILE | facts FILE";
    exit 2
;;

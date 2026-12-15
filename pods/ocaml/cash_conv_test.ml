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

let tenq ?(shell = "ixt:booleanfalse") ?(text = "") facts =
  Printf.sprintf
    "<html><body><div style=\"display:none\"><ix:header><ix:hidden>\n\
     <ix:nonNumeric name=\"dei:DocumentPeriodEndDate\" contextRef=\"ytd\" \
     format=\"ixt:date-monthname-day-year-en\">June 30, 2026</ix:nonNumeric>\n\
     <ix:nonNumeric name=\"dei:EntityShellCompany\" contextRef=\"ytd\" \
     format=\"%s\">x</ix:nonNumeric>\n\
     <ix:nonNumeric name=\"dei:EntityFilerCategory\" contextRef=\"ytd\">Accelerated \
     Filer</ix:nonNumeric>\n\
     </ix:hidden><ix:resources>%s</ix:resources></ix:header></div>\n\
     <table>%s</table><p>%s</p></body></html>"
    shell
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

let json_fixture =
  {|{"cik":"1","entityType":"operating","sic":"3714","name":"Acme Widgets",
     "exchanges":["Nasdaq",null],"category":"Accelerated filer<br>Smaller reporting company",
     "filings":{"recent":{
       "accessionNumber":["0000000001-26-000010","0000000001-26-000009","0000000001-26-000008","0000000001-26-000007","0000000001-26-000006"],
       "form":["8-K","10-Q","8-K","8-K","8-K"],
       "filingDate":["2026-08-12","2026-08-07","2026-08-06","2026-08-04","2026-07-10"],
       "acceptanceDateTime":["2026-08-12T09:00:00.000Z","2026-08-07T16:30:00.000Z","2026-08-06T08:00:00.000Z","2026-08-04T16:15:00.000Z","2026-07-10T16:00:00.000Z"],
       "items":["2.02,9.01","","5.02","2.02,9.01","2.02"],
       "primaryDocument":["a.htm","acme-20260630.htm","b.htm","c.htm","d.htm"]}}}|}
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
     10-K        THIRD CO INC          4     20260807    \
     edgar/data/4/0000000004-26-000002.txt\n"
  in
  check
    "form index"
    (parse_form_index idx
     = [ "10-Q", 1, "2026-08-07", "0000000001-26-000009"
       ; "10-K", 4, "2026-08-07", "0000000004-26-000002"
       ]);
  check
    "order key is SHA-256"
    (order_key "abc" = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
  (match parse_submissions_json json_fixture with
   | Error e -> check ("submissions parse: " ^ e) false
   | Ok i ->
     check
       "submissions fields"
       (i.cik = 1 && i.sic = Some 3714 && i.exchanges = [ "Nasdaq" ]);
     check "eligible" (meta_eligible i = ok);
     check "REIT excluded" (Result.is_error (meta_eligible { i with sic = Some 6798 }));
     check "SPAC excluded" (Result.is_error (meta_eligible { i with sic = Some 6770 }));
     check "bank excluded" (Result.is_error (meta_eligible { i with sic = Some 6022 }));
     check "no SIC excluded" (Result.is_error (meta_eligible { i with sic = None }));
     check
       "OTC excluded"
       (Result.is_error (meta_eligible { i with exchanges = [ "OTC" ] }));
     check
       "non-operating excluded"
       (Result.is_error (meta_eligible { i with entity_type = "other" }));
     let tenq_ref = List.find (fun r -> r.ref_form = "10-Q") i.filings in
     check
       "release match: latest 2.02 before filing within 21 days"
       (Option.map (fun r -> r.accession) (match_release i tenq_ref)
        = Some "0000000001-26-000007");
     check
       "no match beyond window"
       (match_release i { tenq_ref with ref_acceptance = "2026-09-30T16:30:00" } = None));
  check "corrupt JSON" (Result.is_error (parse_submissions_json "{"));
  let fd = extract_filing q in
  check "doc eligible" (doc_eligible ~category:"Accelerated filer" fd = ok);
  check
    "shell excluded"
    (Result.is_error (doc_eligible ~category:"" { fd with shell = Some true }));
  check
    "mega large accelerated excluded"
    (Result.is_error
       (doc_eligible ~category:"Large accelerated filer" { fd with assets = Some 2e10 }));
  check
    "tiny non-accelerated excluded"
    (Result.is_error
       (doc_eligible ~category:"Non-accelerated filer" { fd with assets = Some 1e7 }));
  check
    "unknown assets kept"
    (doc_eligible ~category:"Non-accelerated filer" { fd with assets = None } = ok);
  check
    "dei category fallback"
    (Result.is_error
       (doc_eligible
          ~category:""
          { fd with filer_category = Some "Large Accelerated Filer"; assets = Some 2e10 }));
  if !failures > 0
  then (
    Printf.printf "%d failures\n" !failures;
    exit 1)
;;

(* Audit driver *)

let read path = In_channel.with_open_bin path In_channel.input_all

let tsv path =
  String.split_on_char '\n' (read path)
  |> List.filter (( <> ) "")
  |> List.map (String.split_on_char '\t')
;;

let num = function
  | Some v -> Printf.sprintf "%.0f" v
  | None -> "NA"
;;

let frame idx_files =
  List.concat_map (fun p -> parse_form_index (read p)) idx_files
  |> List.sort_uniq (fun (_, _, _, a) (_, _, _, b) -> compare a b)
  |> List.map (fun (form, cik, date, acc) -> order_key acc, cik, form, date, acc)
  |> List.sort compare
  |> List.iter (fun (k, cik, form, date, acc) ->
    Printf.printf "%s\t%d\t%s\t%s\t%s\n" k cik form date acc)
;;

let plan frame_file subs want =
  let seen = Hashtbl.create 256 in
  let matched = ref 0 in
  let excl acc why = Printf.printf "EXCL\t%s\t%s\n" acc why in
  let rec go = function
    | [] -> Printf.printf "END\t%d\n" !matched
    | _ when !matched >= want -> Printf.printf "DONE\t%d\n" !matched
    | [ _; cik; form; _; acc ] :: rest ->
      let cik = int_of_string cik in
      if Hashtbl.mem seen cik
      then (
        excl acc "issuer already in frame";
        go rest)
      else (
        let path = Filename.concat subs (Printf.sprintf "CIK%010d.json" cik) in
        if not (Sys.file_exists path)
        then Printf.printf "STOP\t%d\t%d\n" cik !matched
        else (
          Hashtbl.add seen cik ();
          (match parse_submissions_json (read path) with
           | Error e -> excl acc e
           | Ok i ->
             (match List.find_opt (fun r -> r.accession = acc) i.filings with
              | None -> excl acc "accession not in submissions"
              | Some fr ->
                if
                  fr.ref_acceptance = ""
                  || String.compare fr.ref_acceptance embargo_start >= 0
                then (
                  Printf.eprintf "fail closed: %s accepted %S\n" acc fr.ref_acceptance;
                  exit 2);
                (match meta_eligible i with
                 | Error e -> excl acc e
                 | Ok () ->
                   (match match_release i fr with
                    | None -> excl acc "no Item 2.02 8-K in the 21 days before"
                    | Some r ->
                      incr matched;
                      Printf.printf
                        "PAIR\t%s\t%d\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n"
                        acc
                        cik
                        form
                        fr.ref_acceptance
                        fr.primary_doc
                        r.accession
                        r.ref_acceptance
                        i.category
                        (match i.sic with
                         | Some s -> string_of_int s
                         | None -> "")
                        i.name))));
          go rest))
    | _ :: rest -> go rest
  in
  go (tsv frame_file)
;;

let audit plan_file docs want =
  let judged = ref 0
  and usable = ref 0
  and incr_n = ref 0
  and bflag = ref 0
  and no_cash = ref 0
  and no_bs = ref 0
  and lag1h = ref 0 in
  let per = Hashtbl.create 8
  and only = Hashtbl.create 8 in
  let bump h k =
    Hashtbl.replace h k (1 + Option.value (Hashtbl.find_opt h k) ~default:0)
  in
  let rec go = function
    | _ when !judged >= want -> ()
    | ("PAIR"
      :: acc
      :: cik
      :: form
      :: facc
      :: _doc
      :: racc
      :: raccept
      :: cat
      :: sic
      :: name
      :: _)
      :: rest ->
      let q = Filename.concat docs (acc ^ ".q.htm")
      and k = Filename.concat docs (racc ^ ".k.txt") in
      if not (Sys.file_exists q && Sys.file_exists k)
      then Printf.printf "STOP\t%s\n" acc
      else (
        let f = extract_filing (read q) in
        (match doc_eligible ~category:cat f with
         | Error e -> Printf.printf "EXCL\t%s\t%s\n" acc e
         | Ok () ->
           incr judged;
           let sub = parse_submission (read k) in
           let release_accept = Option.value sub.acceptance ~default:raccept in
           if sub.acceptance <> None && sub.acceptance <> Some raccept
           then
             Printf.printf "NOTE\t%s\theader %s vs json %s\n" racc release_accept raccept;
           let pit =
             if sub.form <> Some "8-K"
             then Error "release is not an 8-K"
             else pit_check ~release:release_accept ~filing:facc
           in
           let r = extract_release sub in
           let b = baseline r in
           let v = judge ~pit r f in
           let lag =
             match seconds_of_timestamp release_accept, seconds_of_timestamp facc with
             | Some a, Some c -> float_of_int (c - a) /. 3600.
             | _ -> nan
           in
           if v.usable then incr usable;
           if v.incremental then incr incr_n;
           if b.b_flag then incr bflag;
           if r.found && not (r.has_cfo || r.has_fcf) then incr no_cash;
           if r.found && not r.has_balance_sheet then incr no_bs;
           if lag < 1. then incr lag1h;
           List.iter (fun fl -> bump per (flag_name fl)) v.flags;
           (match v.flags with
            | [ fl ] -> bump only (flag_name fl)
            | _ -> ());
           Printf.printf
             "ROW\t%d\t%s\t%s\t%s\t%s\t%s\t%s\t%.1f\t%b\t%b\t%s\t%s\t%s\t%s\t%d\t%b\t%s\t%s\t%s\t%s\t%s\t%s\n"
             !judged
             cik
             name
             sic
             form
             acc
             racc
             lag
             v.usable
             v.incremental
             (String.concat "+" (List.map flag_name v.flags))
             (num b.b_ni)
             (num b.b_cfo)
             (match b.b_ratio with
              | Some x -> Printf.sprintf "%.2f" x
              | None -> "NA")
             b.b_wc_lines
             b.b_flag
             (num f.cfo)
             (num f.ni)
             (num f.assets)
             (match f.d_ar, f.d_inv, f.d_ap, f.d_defrev with
              | None, None, None, None -> "NA"
              | a, i, p, d ->
                let z = Option.value ~default:0. in
                Printf.sprintf "%.0f" (z a +. z i -. z p -. z d))
             cat
             (String.concat "; " v.reasons));
        go rest)
    | _ :: rest -> go rest
    | [] -> ()
  in
  go (tsv plan_file);
  let pct n =
    if !judged = 0 then 0. else 100. *. float_of_int n /. float_of_int !judged
  in
  Printf.printf "SUM\tjudged\t%d\n" !judged;
  Printf.printf "SUM\tusable\t%d\t%.1f%%\n" !usable (pct !usable);
  Printf.printf "SUM\tincremental\t%d\t%.1f%%\n" !incr_n (pct !incr_n);
  Printf.printf "SUM\tbaseline_flag\t%d\n" !bflag;
  Printf.printf "SUM\trelease_without_cfo_or_fcf\t%d\n" !no_cash;
  Printf.printf "SUM\trelease_without_balance_sheet\t%d\n" !no_bs;
  Printf.printf "SUM\tlag_under_1h\t%d\n" !lag1h;
  Hashtbl.iter (fun k n -> Printf.printf "SUM\tflag\t%s\t%d\n" k n) per;
  Hashtbl.iter (fun k n -> Printf.printf "SUM\tonly\t%s\t%d\n" k n) only;
  Printf.printf
    "SUM\tverdict\t%s\n"
    (if viable ~incremental:!incr_n ~total:!judged then "PASS" else "KILL")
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
  | _ :: "frame" :: idx -> frame idx
  | [ _; "plan"; frame_file; subs; want ] -> plan frame_file subs (int_of_string want)
  | [ _; "audit"; plan_file; docs; want ] -> audit plan_file docs (int_of_string want)
  | [ _; "lines"; path ] -> lines path
  | [ _; "facts"; path ] -> facts path
  | _ ->
    prerr_endline
      "usage: cash-conv [--test] | frame IDX... | plan FRAME SUBS N | audit PLAN DOCS N \
       | lines FILE | facts FILE";
    exit 2
;;

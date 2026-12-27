(* Synthetic-only tests for Blind_review and mmtender blind-pack / blind-score. *)

module B = Blind_review
module W = Tender_world

let ( / ) = Filename.concat
let failures = ref 0

let check label cond =
  if not cond
  then (
    incr failures;
    Printf.printf "  FAIL %s\n" label)
;;

let equal label want got =
  if want <> got
  then (
    incr failures;
    Printf.printf "  FAIL %s: wanted %S, got %S\n" label want got)
;;

let contains haystack needle =
  let n = String.length haystack
  and m = String.length needle in
  let rec same i k = k = m || (haystack.[i + k] = needle.[k] && same i (k + 1)) in
  let rec go i =
    if i + m > n
    then false
    else (
      match String.index_from_opt haystack i needle.[0] with
      | Some j when j + m <= n -> same j 1 || go (j + 1)
      | _ -> false)
  in
  m = 0 || go 0
;;

let program =
  Option.value
    ~default:(Filename.concat (Filename.dirname Sys.executable_name) "mmtender.exe")
    (Sys.getenv_opt "TENDER_PROGRAM")
;;

let temp = Filename.temp_dir "blind_review_test" ""

let rec remove path =
  if Sys.file_exists path
  then
    if Sys.is_directory path
    then (
      Array.iter (fun f -> remove (path / f)) (Sys.readdir path);
      Sys.rmdir path)
    else Sys.remove path
;;

let () = at_exit (fun () -> remove temp)
let serial = ref 0

let fresh () =
  incr serial;
  temp / string_of_int !serial
;;

let read_file path = In_channel.with_open_bin path In_channel.input_all
let save_file path s = Out_channel.with_open_bin path (fun oc -> output_string oc s)

let run_cmd args =
  let out_f = fresh ()
  and err_f = fresh () in
  let code =
    Sys.command (Filename.quote_command program ~stdout:out_f ~stderr:err_f args)
  in
  code, read_file out_f, read_file err_f
;;

let parse_tsv path =
  let lines =
    String.split_on_char '\n' (read_file path)
    |> List.filter (fun l ->
      let t = String.trim l in
      t <> "" && t.[0] <> '#')
  in
  match lines with
  | [] -> []
  | header :: rows ->
    let cols = String.split_on_char '\t' header in
    List.map (fun r -> List.combine cols (String.split_on_char '\t' r)) rows
;;

let render_submission
      ~accession
      ~filed
      ?(accepted = None)
      ~cik
      ~name
      ?(filer_name = name)
      ?(filer_cik = cik)
      ~exhibits
      ()
  =
  let b = Buffer.create 4096 in
  let line fmt = Printf.ksprintf (fun s -> Buffer.add_string b (s ^ "\n")) fmt in
  let compact = W.compact filed in
  line "<SEC-DOCUMENT>%s.txt : %s" accession compact;
  line "<SEC-HEADER>%s.hdr.sgml : %s" accession compact;
  Option.iter (line "<ACCEPTANCE-DATETIME>%s") accepted;
  line "ACCESSION NUMBER:\t\t%s" accession;
  line "CONFORMED SUBMISSION TYPE:\tSC TO-I";
  line "PUBLIC DOCUMENT COUNT:\t\t%d" (List.length exhibits);
  line "FILED AS OF DATE:\t\t%s" compact;
  line "\nSUBJECT COMPANY:\t\n\n\tCOMPANY DATA:\t";
  line "\t\tCOMPANY CONFORMED NAME:\t\t\t%s" name;
  line "\t\tCENTRAL INDEX KEY:\t\t\t%s" cik;
  line "\tFILING VALUES:\n\t\tFORM TYPE:\t\tSC TO-I\n\t\tSEC FILE NUMBER:\t005-88123";
  line "\nFILED BY:\t\n\n\tCOMPANY DATA:\t";
  line "\t\tCOMPANY CONFORMED NAME:\t\t\t%s" filer_name;
  line "\t\tCENTRAL INDEX KEY:\t\t\t%s" filer_cik;
  line "</SEC-HEADER>";
  List.iteri
    (fun i (doc_type, filename, body) ->
       line
         "<DOCUMENT>\n<TYPE>%s\n<SEQUENCE>%d\n<FILENAME>%s\n<TEXT>"
         doc_type
         (i + 1)
         filename;
       line "%s" body;
       line "</TEXT>\n</DOCUMENT>")
    exhibits;
  line "</SEC-DOCUMENT>";
  Buffer.contents b
;;

type case_spec =
  { accession : string
  ; filed : string
  ; cik : string
  ; name : string
  ; exhibits : (string * string * string) list
  ; truth : B.labels
  }

let mk_labels security listing price priority : B.labels =
  { security; listing; price; priority }
;;

let synthetic_cases () : case_spec list =
  [ (* 1. Odd-lot priority ONLY in EX-99.1 (outside Submission.wanted). *)
    { accession = "0000880001-24-000001"
    ; filed = "2024-03-18"
    ; cik = "0007100001"
    ; name = "QUARTZBRIDGE CAPITAL CORP."
    ; exhibits =
        [ ( "SC TO-I"
          , "sctoi.htm"
          , "<P>Quartzbridge Capital Corp. (CUSIP 74799X102, SEC File No. 005-88123) \
             offers to purchase up to 1,000,000 shares of common stock at a price of \
             $14.25 per share pursuant to Rule 13e-4 and Section 13(e)(1). The common \
             shares are listed on the New York Stock Exchange (NYSE: QBCC).</P>" )
        ; ( "EX-99.1"
          , "quartzbridge_20240318_ex991.htm"
          , "<P>Priority of Purchase: Holders of fewer than 100 shares who tender all of \
             their shares will be accepted before proration. Odd lots will receive \
             priority.</P>" )
        ]
    ; truth = mk_labels Sec_common List_listed Price_fixed_usd Prio_odd_lots_yes
    }
  ; (* 2. Denial in main SC TO-I + carve-out in EX-99.(A)(1)(A) -> conflict/yes test. *)
    { accession = "0000880002-24-000002"
    ; filed = "2024-04-02"
    ; cik = "0007100002"
    ; name = "BRAMBLEWOOD SYSTEMS INC."
    ; exhibits =
        [ ( "SC TO-I"
          , "main.htm"
          , "<P>Bramblewood Systems Inc. offers to purchase up to 2,000,000 shares of \
             common stock at $22.00 per share. The shares are listed on Nasdaq. There is \
             no odd lot priority in this offer.</P>" )
        ; ( "EX-99.(A)(1)(A)"
          , "offer_to_purchase.htm"
          , "<P>Notwithstanding the summary, odd lots from holders of fewer than 100 \
             shares who tender all their shares will be exempt from proration.</P>" )
        ]
    ; truth = mk_labels Sec_common List_listed Price_fixed_usd Prio_odd_lots_yes
    }
  ; (* 3. Dutch auction redacting to "between [USD] and [USD]". *)
    { accession = "0000880003-24-000003"
    ; filed = "2024-05-10"
    ; cik = "0007100003"
    ; name = "IRONLEAF HOLDINGS LLC"
    ; exhibits =
        [ ( "SC TO-I"
          , "dutch.htm"
          , "<P>Ironleaf Holdings LLC conducts a modified Dutch auction to purchase up \
             to 500,000 shares of common stock at a price between $18.00 and $21.50 per \
             share, not greater than $21.50 nor less than $18.00 per share. The common \
             shares are listed on Nasdaq under the ticker IRNL. Odd lots of fewer than \
             100 shares will receive priority.</P>" )
        ]
    ; truth = mk_labels Sec_common List_listed Price_dutch Prio_odd_lots_yes
    }
  ; (* 4. Fixed USD with adjacent closing-price / NAV / discount / date canary. *)
    { accession = "0000880004-24-000004"
    ; filed = "2024-03-20"
    ; cik = "0007100004"
    ; name = "KELPSTONE INCOME FUND INC."
    ; exhibits =
        [ ( "SC TO-I"
          , "kelp.htm"
          , "<P>Kelpstone Income Fund Inc. offers to purchase up to 500,000 common \
             shares at $10.00 per share. The common shares are listed on the New York \
             Stock Exchange under the symbol &#8220;KLPX&#8221;. On March 15, 2024, the \
             closing price was $9.86 per share, a discount of 8.0% to the net asset \
             value of $10.72 per share. The offer expires October 15, 2024 (10/15/2024, \
             2024-10-15, 20241015). Odd lots will not receive priority.</P>" )
        ]
    ; truth = mk_labels Sec_common List_listed Price_fixed_usd Prio_odd_lots_no
    }
  ; (* 5. Cumulative preferred stock (non-common). *)
    { accession = "0000880005-24-000005"
    ; filed = "2024-06-03"
    ; cik = "0007100005"
    ; name = "MOSSVALE UTILITIES CORP."
    ; exhibits =
        [ ( "SC TO-I"
          , "pref.htm"
          , "<P>Mossvale Utilities Corp. offers to purchase up to 100% of its \
             outstanding Series A cumulative preferred shares at a price of $25.00 per \
             share. The Fund's common shares are listed on the NYSE. Odd lots will not \
             receive priority.</P>" )
        ]
    ; truth = mk_labels Sec_non_common List_unknown Price_fixed_usd Prio_odd_lots_no
    }
  ; (* 6. Debt / notes tender (non-common). *)
    { accession = "0000880006-24-000006"
    ; filed = "2024-06-14"
    ; cik = "0007100006"
    ; name = "THISTLEFORGE INDUSTRIES LTD."
    ; exhibits =
        [ ( "SC TO-I"
          , "notes.htm"
          , "<P>Thistleforge Industries Ltd. offers to purchase for cash all of its \
             outstanding senior convertible notes due 2029 at USD 985 per note. There is \
             no established public trading market for the notes. No odd lot priority \
             will be provided.</P>" )
        ]
    ; truth = mk_labels Sec_non_common List_not_listed Price_unknown Prio_odd_lots_no
    }
  ; (* 7. Unlisted issuer. *)
    { accession = "0000880007-24-000007"
    ; filed = "2024-07-08"
    ; cik = "0007100007"
    ; name = "FENWICK PRIVATE TRUST"
    ; exhibits =
        [ ( "SC TO-I"
          , "unlisted.htm"
          , "<P>Fenwick Private Trust offers to purchase up to 10% of its outstanding \
             common shares at 98.0% of net asset value per share. The shares are not \
             listed on any securities exchange and there is no established public \
             trading market. Odd lots will not receive priority.</P>" )
        ]
    ; truth = mk_labels Sec_common List_not_listed Price_nav_formula Prio_odd_lots_no
    }
  ; (* 8. Automatic negative where Clauses.read returns Absent on key fields. *)
    { accession = "0000880008-24-000008"
    ; filed = "2024-07-22"
    ; cik = "0007100008"
    ; name = "COBBLEROCK VENTURES INC."
    ; exhibits =
        [ ( "SC TO-I"
          , "sparse.htm"
          , "<P>Cobblerock Ventures Inc. hereby transmits this informational schedule \
             pursuant to Section 14(d)(1). Full economic narrative appears in the \
             attached letter discussing liquidity options for longtime holders without \
             stating price or exchange terms.</P>" )
        ]
    ; truth = mk_labels Sec_unknown List_unknown Price_unknown Prio_unknown
    }
  ; (* 9. Option-exchange offer in EX-99.2. *)
    { accession = "0000880009-24-000009"
    ; filed = "2024-08-05"
    ; cik = "0007100009"
    ; name = "DRIFTWOOD BIOTECH INC."
    ; exhibits =
        [ ( "SC TO-I"
          , "opts_main.htm"
          , "<P>Driftwood Biotech Inc. offers to exchange eligible stock options held by \
             employees. Common stock is traded on Nasdaq.</P>" )
        ; ( "EX-99.2"
          , "option_faq.htm"
          , "<P>Employees may exchange out-of-the-money options exercisable at $12.00 to \
             $18.00 per option. No cash payment is offered and no odd lot priority \
             applies.</P>" )
        ]
    ; truth = mk_labels Sec_non_common List_listed Price_other Prio_odd_lots_no
    }
  ; (* 10. Multi-exhibit with skipped binary .pdf and .jpg plus an empty exhibit. *)
    { accession = "0000880010-24-000010"
    ; filed = "2024-08-19"
    ; cik = "0007100010"
    ; name = "ALDERCREST TECHNOLOGIES CORP."
    ; exhibits =
        [ ( "SC TO-I"
          , "alder_main.htm"
          , "<P>Aldercrest Technologies Corp. offers to purchase up to 750,000 shares of \
             common stock at a fixed price of $15.50 per share. The common shares are \
             listed on the Cboe exchange (CBOE: ACTC). Holders of fewer than 100 shares \
             will receive odd lot priority.</P>" )
        ; "EX-99.PDF", "brochure.pdf", "%PDF-1.4 fake binary bytes $99.99"
        ; "GRAPHIC", "logo.jpg", "JFIF fake image bytes"
        ; "EX-99.EMPTY", "empty.htm", "   \n  "
        ]
    ; truth = mk_labels Sec_common List_listed Price_fixed_usd Prio_odd_lots_yes
    }
  ; (* 11. Warrants/units tender with EX-10.1 credit agreement exhibit. *)
    { accession = "0000880011-24-000011"
    ; filed = "2024-09-09"
    ; cik = "0007100011"
    ; name = "SANDPIPER ENERGY CORP."
    ; exhibits =
        [ ( "SC TO-I"
          , "warrants.htm"
          , "<P>Sandpiper Energy Corp. offers to purchase all outstanding warrants at \
             $1.75 per warrant. The warrants are listed on NYSE American. Odd lots will \
             not be given priority.</P>" )
        ; ( "EX-10.1"
          , "credit_agreement.htm"
          , "<P>Revolving Credit Facility of up to $5 million maturing on Dec. 31, 2027 \
             with interest at 8% per annum.</P>" )
        ]
    ; truth = mk_labels Sec_non_common List_unknown Price_unknown Prio_odd_lots_no
    }
  ; (* 12. Ordinary odd-lot no priority offer with NYSE ticker canary (NYSE: ZYXQ). *)
    { accession = "0000880012-24-000012"
    ; filed = "2024-10-01"
    ; cik = "0007100012"
    ; name = "VELDHORN MANUFACTURING INC."
    ; exhibits =
        [ ( "SC TO-I"
          , "veldhorn.htm"
          , "<P>Veldhorn Manufacturing Inc. offers to purchase up to 400,000 shares of \
             common stock at a fixed cash price of $31.20 per share. The shares are \
             listed on the New York Stock Exchange (NYSE: ZYXQ). Odd lots will not \
             receive priority.</P>" )
        ; ( "EX-99.(A)(1)(I)"
          , "otp.htm"
          , "<P>This Offer to Purchase is made under Rule 13e-4. The Offer will not give \
             priority to odd lots. See EX-99.(A)(1)(I) for details.</P>" )
        ]
    ; truth = mk_labels Sec_common List_listed Price_fixed_usd Prio_odd_lots_no
    }
  ]
;;

let write_cases cases dir =
  if not (Sys.file_exists dir) then Sys.mkdir dir 0o755;
  List.iter
    (fun (c : case_spec) ->
       let body =
         render_submission
           ~accession:c.accession
           ~filed:c.filed
           ~cik:c.cik
           ~name:c.name
           ~exhibits:c.exhibits
           ()
       in
       save_file (dir / (c.accession ^ ".txt")) body)
    cases
;;

let write_adjudication key_path cases out_path =
  let by_acc = List.map (fun (c : case_spec) -> c.accession, c.truth) cases in
  let rows = parse_tsv key_path in
  let b = Buffer.create 1024 in
  Buffer.add_string
    b
    "# test adjudication\n\
     case_id\tsecurity\tlisting\tprice\tpriority\texhibit_cited\tnotes\n";
  List.iter
    (fun r ->
       let cid = List.assoc "case_id" r
       and acc = List.assoc "accession" r in
       let t = List.assoc acc by_acc in
       Buffer.add_string
         b
         (Printf.sprintf
            "%s\t%s\t%s\t%s\t%s\tEX-99\tsynthetic\n"
            cid
            (B.security_to_string t.security)
            (B.listing_to_string t.listing)
            (B.price_to_string t.price)
            (B.priority_to_string t.priority)))
    rows;
  save_file out_path (Buffer.contents b)
;;

let test_pack_and_redaction () =
  let cases = synthetic_cases () in
  let docs = fresh ()
  and out1 = fresh ()
  and out2 = fresh ()
  and out3 = fresh () in
  write_cases cases docs;
  let pack_ok seed out =
    match B.pack_dir ~seed ~docs_dir:docs ~out () with
    | Ok s -> s
    | Error rs -> failwith ("unexpected leak_check error: " ^ String.concat "; " rs)
  in
  let s1 = pack_ok "seed-alpha" out1 in
  ignore (pack_ok "seed-alpha" out2 : B.pack_summary);
  ignore (pack_ok "seed-beta" out3 : B.pack_summary);
  equal "12 cases packed" "12" (string_of_int s1.cases);
  check "skipped binary counted (>=2)" (s1.exhibits_skipped_binary >= 2);
  check "empty exhibit counted (>=1)" (s1.exhibits_empty >= 1);
  (* Deterministic hash permutation with same seed; differs with different seed. *)
  equal
    "same seed identical blind_key"
    (read_file (out1 / "blind_key.tsv"))
    (read_file (out2 / "blind_key.tsv"));
  check
    "different seed permutes order"
    (read_file (out1 / "blind_key.tsv") <> read_file (out3 / "blind_key.tsv"));
  (* Manifest records EX-99.1, EX-99.2, EX-10.1, skipped binaries, and empty exhibit. *)
  let ex_rows = parse_tsv (out1 / "exhibits.tsv") in
  let has_ex doc_type status =
    List.exists
      (fun r -> List.assoc "doc_type" r = doc_type && List.assoc "status" r = status)
      ex_rows
  in
  check "EX-99.1 included" (has_ex "EX-99.1" "included");
  check "EX-99.2 included" (has_ex "EX-99.2" "included");
  check "EX-10.1 included" (has_ex "EX-10.1" "included");
  check "EX-99.PDF skipped_binary" (has_ex "EX-99.PDF" "skipped_binary");
  check "GRAPHIC skipped_binary" (has_ex "GRAPHIC" "skipped_binary");
  check "EX-99.EMPTY empty" (has_ex "EX-99.EMPTY" "empty");
  (* Adjudication template covers every submission including automatic negatives. *)
  let adj_rows = parse_tsv (out1 / "adjudication_template.tsv") in
  equal "template has 12 rows" "12" (string_of_int (List.length adj_rows));
  let tpl_raw = read_file (out1 / "adjudication_template.tsv") in
  check "template documents odd_lots_yes" (contains tpl_raw "odd_lots_yes");
  check "template documents nav_formula" (contains tpl_raw "nav_formula");
  (* Key separation and redaction checks per case. *)
  let key_rows = parse_tsv (out1 / "blind_key.tsv") in
  let by_acc = List.map (fun (c : case_spec) -> c.accession, c) cases in
  List.iter
    (fun r ->
       let cid = List.assoc "case_id" r
       and acc = List.assoc "accession" r in
       let c = List.assoc acc by_acc in
       let pkt = read_file (out1 / "packets" / (cid ^ ".txt")) in
       check (cid ^ " hides accession") (not (contains pkt c.accession));
       check (cid ^ " hides CIK") (not (contains pkt c.cik));
       check
         (cid ^ " hides company name")
         (not (contains (String.lowercase_ascii pkt) (String.lowercase_ascii c.name)));
       check (cid ^ " hides filing date") (not (contains pkt c.filed));
       check (cid ^ " hides literal $") (not (contains pkt "$"));
       match c.accession with
       | "0000880001-24-000001" ->
         check
           (cid ^ " keeps EX-99.1 odd-lot clause")
           (contains pkt "fewer than [ODD_LOT_CAP] shares");
         check (cid ^ " keeps Rule 13e-4") (contains pkt "Rule 13e-4");
         check (cid ^ " keeps Section 13(e)(1)") (contains pkt "Section 13(e)(1)");
         check (cid ^ " hides ticker QBCC") (not (contains pkt "QBCC"));
         check (cid ^ " hides CUSIP") (not (contains pkt "74799X102"));
         check (cid ^ " hides SEC file number") (not (contains pkt "005-88123"));
         check (cid ^ " hides filename date") (not (contains pkt "20240318"))
       | "0000880003-24-000003" ->
         check (cid ^ " Dutch redaction") (contains pkt "between [USD] and [USD]");
         check (cid ^ " hides IRNL") (not (contains pkt "IRNL"))
       | "0000880004-24-000004" ->
         check (cid ^ " hides $9.86") (not (contains pkt "9.86"));
         check (cid ^ " hides 8.0%") (not (contains pkt "8.0%"));
         check (cid ^ " hides $10.72") (not (contains pkt "10.72"));
         check (cid ^ " hides March 15, 2024") (not (contains pkt "March 15"));
         check (cid ^ " hides KLPX") (not (contains pkt "KLPX"));
         check
           (cid ^ " keeps [PCT] of net asset value-like phrase")
           (contains pkt "[PCT]")
       | "0000880008-24-000008" ->
         check
           (cid ^ " automatic negative keeps full text")
           (contains pkt "informational schedule");
         check (cid ^ " keeps Section 14(d)(1)") (contains pkt "Section 14(d)(1)")
       | "0000880012-24-000012" ->
         check (cid ^ " hides ZYXQ") (not (contains pkt "ZYXQ"));
         check (cid ^ " keeps NYSE") (contains pkt "NYSE");
         check (cid ^ " keeps EX-99.(A)(1)(I)") (contains pkt "EX-99.(A)(1)(I)")
       | _ -> ())
    key_rows;
  (* Check automated Clauses.read returns Absent on key fields for case 8. *)
  let case8 = List.nth cases 7 in
  let auto8 =
    B.auto_labels (List.map (fun (t, _, b) -> t, Submission.plain_text b) case8.exhibits)
  in
  equal "case8 security unknown" "unknown" (B.security_to_string auto8.security);
  equal "case8 listing unknown" "unknown" (B.listing_to_string auto8.listing);
  equal "case8 price unknown" "unknown" (B.price_to_string auto8.price);
  equal "case8 priority unknown" "unknown" (B.priority_to_string auto8.priority);
  (* End-to-end CLI blind-pack and blind-score test. *)
  let cli_out = fresh ()
  and adj_path = fresh ()
  and score_path = fresh () in
  let code, _, err =
    run_cmd [ "blind-pack"; "--docs"; docs; "--out"; cli_out; "--seed"; "cli-seed" ]
  in
  equal "CLI blind-pack exit 0" "0" (string_of_int code);
  equal "CLI blind-pack stderr empty" "" err;
  write_adjudication (cli_out / "blind_key.tsv") cases adj_path;
  let scode, stdout, serr =
    run_cmd
      [ "blind-score"
      ; "--key"
      ; cli_out / "blind_key.tsv"
      ; "--docs"
      ; docs
      ; "--adjudication"
      ; adj_path
      ; "--out"
      ; score_path
      ]
  in
  equal "CLI blind-score exit 0" "0" (string_of_int scode);
  equal "CLI blind-score stderr empty" "" serr;
  let open Yojson.Safe.Util in
  let j = Yojson.Safe.from_file score_path in
  equal "score json matches stdout" (Yojson.Safe.pretty_to_string j) (String.trim stdout);
  equal "score cases = 12" "12" (string_of_int (to_int (member "cases" j)));
  (* Case 1 has odd_lots_yes ONLY in EX-99.1 (outside Submission.wanted), so automated
     misses it (candidate_hits < candidate_positives) and lists a disagreement. *)
  let hits = to_int (member "candidate_hits" j)
  and pos = to_int (member "candidate_positives" j)
  and fps = to_int (member "false_positives" j) in
  check "at least 2 positive candidates" (pos >= 2);
  check "automated misses EX-99.1 candidate (recall gap)" (hits < pos);
  equal "zero false positives" "0" (string_of_int fps);
  let disagreements = to_list (member "disagreements" j) in
  check "EX-99.1 disagreement reported" (disagreements <> []);
  (* Ensure no raw text or accession leaked into score JSON. *)
  let score_text = read_file score_path in
  check "score JSON has no accession" (not (contains score_text "0000880001-24-000001"));
  check
    "score JSON has no issuer name"
    (not (contains (String.lowercase_ascii score_text) "quartzbridge"))
;;

let test_refusals_and_leak_check () =
  (* Protected date 2026-11-01 refused by API and CLI. *)
  let prot_dir = fresh ()
  and prot_out = fresh () in
  Sys.mkdir prot_dir 0o755;
  let prot_body =
    render_submission
      ~accession:"0000999999-26-000001"
      ~filed:"2026-11-01"
      ~cik:"0007999999"
      ~name:"PROTECTED TEST FUND INC."
      ~exhibits:[ "SC TO-I", "p.htm", "<P>Protected test filing.</P>" ]
      ()
  in
  save_file (prot_dir / "0000999999-26-000001.txt") prot_body;
  let refused_api =
    try
      ignore (B.pack_dir ~docs_dir:prot_dir ~out:prot_out ());
      false
    with
    | B.Refused _ | Submission.Refused _ -> true
  in
  check "API refuses 2026-11-01" refused_api;
  let code, _, _ = run_cmd [ "blind-pack"; "--docs"; prot_dir; "--out"; prot_out ] in
  equal "CLI refuses 2026-11-01 with exit 2" "2" (string_of_int code);
  (* Non-empty --out refused by API and CLI. *)
  let non_empty = fresh ()
  and ok_dir = fresh () in
  Sys.mkdir non_empty 0o755;
  save_file (non_empty / "existing.txt") "keep me";
  write_cases [ List.hd (synthetic_cases ()) ] ok_dir;
  let refused_nonempty =
    try
      ignore (B.pack_dir ~docs_dir:ok_dir ~out:non_empty ());
      false
    with
    | B.Refused _ -> true
  in
  check "API refuses non-empty --out" refused_nonempty;
  let code2, _, _ = run_cmd [ "blind-pack"; "--docs"; ok_dir; "--out"; non_empty ] in
  equal "CLI refuses non-empty --out with exit 2" "2" (string_of_int code2);
  (* leak_check catches every leak category. *)
  let header : Submission.header =
    { accession = "0000880001-24-000001"
    ; form = "SC TO-I"
    ; filed = "2024-03-18"
    ; accepted = Some "2024-03-18T10:00:00"
    ; subjects =
        [ { cik = "0007100001"; name = "Quartzbridge Capital Corp."; sic = None } ]
    ; filers = []
    }
  in
  let expect_leak label text =
    match B.leak_check ~header ~extra_canaries:[ "SECRET_CANARY" ] text with
    | Ok () ->
      incr failures;
      Printf.printf "  FAIL leak_check missed %s\n" label
    | Error rs -> check (label ^ " returns non-empty reasons") (rs <> [])
  in
  expect_leak "company name" "Offer by quartzbridge capital corp. for shares";
  expect_leak "padded CIK" "Filing entity 0007100001 submitted";
  expect_leak "unpadded CIK" "Filing entity 7100001 submitted";
  expect_leak "accession" "Ref 0000880001-24-000001";
  expect_leak "literal dollar" "Price is $12.50";
  expect_leak "digit percent" "Rate is 98%";
  expect_leak "slash date" "On 03/18/2024";
  expect_leak "iso date" "On 2024-03-18";
  expect_leak "month-day date" "On October 15";
  expect_leak "extra canary" "Contains secret_canary token";
  match
    B.leak_check ~header "Clean [ISSUER] offers [USD] at [PCT] on [DATE] via [ID]."
  with
  | Ok () -> ()
  | Error rs ->
    incr failures;
    Printf.printf "  FAIL leak_check false positive: %s\n" (String.concat "; " rs)
;;

let test_gzip_submission () =
  let c = List.hd (synthetic_cases ()) in
  let body =
    render_submission
      ~accession:c.accession
      ~filed:c.filed
      ~cik:c.cik
      ~name:c.name
      ~exhibits:c.exhibits
      ()
  in
  let docs = fresh ()
  and out = fresh () in
  Sys.mkdir docs 0o755;
  let oc = Gzip.open_out (docs / (c.accession ^ ".txt.gz")) in
  Gzip.output_substring oc body 0 (String.length body);
  Gzip.close_out oc;
  match B.pack_dir ~docs_dir:docs ~out () with
  | Ok s -> equal "gzip submission packed" "1" (string_of_int s.cases)
  | Error rs ->
    incr failures;
    Printf.printf "  FAIL gzip pack: %s\n" (String.concat "; " rs)
;;

let () =
  test_pack_and_redaction ();
  test_refusals_and_leak_check ();
  test_gzip_submission ();
  if !failures <> 0
  then (
    Printf.printf "%d failure(s)\n" !failures;
    exit 1)
  else print_endline "blind_review_test: ok"
;;

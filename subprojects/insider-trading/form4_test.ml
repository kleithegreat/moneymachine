(* Form4 on synthetic fixtures only: invented CIKs, names and amounts, no real filings. *)

open Support
open Insider_trading.Form4

type row =
  { rd : bool (* derivative *)
  ; rcode : string
  ; rdate : string
  ; rshares : string
  ; rprice : string
  ; rad : string
  ; rind : string option (* natureOfOwnership when indirect *)
  ; rnotes : string list (* footnote ids *)
  ; rsec : string
  ; rswap : bool
  }

let buy ?(date = "2026-08-14") ?ind ?(notes = []) shares price =
  { rd = false
  ; rcode = "P"
  ; rdate = date
  ; rshares = shares
  ; rprice = price
  ; rad = "A"
  ; rind = ind
  ; rnotes = notes
  ; rsec = "Common Stock"
  ; rswap = false
  }
;;

let sell ?(date = "2026-08-14") shares price =
  { (buy ~date shares price) with rcode = "S"; rad = "D" }
;;

let row_xml r =
  let fn =
    String.concat "" (List.map (Printf.sprintf "<footnoteId id=\"%s\"/>") r.rnotes)
  in
  let tag = if r.rd then "derivativeTransaction" else "nonDerivativeTransaction" in
  Printf.sprintf
    {|<%s><securityTitle><value>%s</value></securityTitle><transactionDate><value>%s</value></transactionDate>
<transactionCoding><transactionFormType>4</transactionFormType><transactionCode>%s</transactionCode><equitySwapInvolved>%d</equitySwapInvolved>%s</transactionCoding>
<transactionAmounts><transactionShares><value>%s</value></transactionShares><transactionPricePerShare><value>%s</value></transactionPricePerShare>
<transactionAcquiredDisposedCode><value>%s</value></transactionAcquiredDisposedCode></transactionAmounts>
%s<postTransactionAmounts><sharesOwnedFollowingTransaction><value>10000</value></sharesOwnedFollowingTransaction></postTransactionAmounts>
<ownershipNature><directOrIndirectOwnership><value>%s</value></directOrIndirectOwnership>%s</ownershipNature></%s>|}
    tag
    r.rsec
    r.rdate
    r.rcode
    (if r.rswap then 1 else 0)
    fn
    r.rshares
    r.rprice
    r.rad
    (if r.rd
     then
       "<underlyingSecurity><underlyingSecurityTitle>Common \
        Stock</underlyingSecurityTitle><underlyingSecurityShares><value>500</value></underlyingSecurityShares></underlyingSecurity>"
     else "")
    (if r.rind = None then "D" else "I")
    (match r.rind with
     | Some n ->
       Printf.sprintf "<natureOfOwnership><value>%s</value></natureOfOwnership>" n
     | None -> "")
    tag
;;

let doc ?(issuer = "0000900001") ?(checkbox = false) ?(notes = []) ~owners rows =
  let owner (cik, name) =
    Printf.sprintf
      {|<reportingOwner><reportingOwnerId><rptOwnerCik>%s</rptOwnerCik><rptOwnerName>%s</rptOwnerName></reportingOwnerId>
<reportingOwnerRelationship><isDirector>1</isDirector><isOfficer>0</isOfficer><isTenPercentOwner>false</isTenPercentOwner><isOther>0</isOther></reportingOwnerRelationship></reportingOwner>|}
      cik
      name
  in
  let nd = List.filter (fun r -> not r.rd) rows
  and d = List.filter (fun r -> r.rd) rows in
  Printf.sprintf
    {|<?xml version="1.0"?>
<ownershipDocument><schemaVersion>X0508</schemaVersion><documentType>4</documentType><periodOfReport>2026-08-14</periodOfReport>
<aff10b5One>%d</aff10b5One>
<issuer><issuerCik>%s</issuerCik><issuerName>Example Widgets &amp; Co</issuerName><issuerTradingSymbol>EXW</issuerTradingSymbol></issuer>
%s<nonDerivativeTable>%s</nonDerivativeTable><derivativeTable>%s</derivativeTable>
<footnotes>%s</footnotes><remarks>Synthetic.</remarks></ownershipDocument>|}
    (if checkbox then 1 else 0)
    issuer
    (String.concat "" (List.map owner owners))
    (String.concat "" (List.map row_xml nd))
    (String.concat "" (List.map row_xml d))
    (String.concat
       ""
       (List.map
          (fun (id, t) -> Printf.sprintf "<footnote id=\"%s\">%s</footnote>" id t)
          notes))
;;

let submission
      ?(acc = "0009999999-26-000001")
      ?(filed = "20260817")
      ?(accepted = "20260817163000")
      xml
  =
  Printf.sprintf
    "<SEC-DOCUMENT>%s.txt : %s\n\
     <SEC-HEADER>%s.hdr.sgml : %s\n\
     <ACCEPTANCE-DATETIME>%s\n\
     ACCESSION NUMBER:\t\t%s\n\
     CONFORMED SUBMISSION TYPE:\t4\n\
     PUBLIC DOCUMENT COUNT:\t\t1\n\
     FILED AS OF DATE:\t\t%s\n\
     </SEC-HEADER>\n\
     <DOCUMENT>\n\
     <TYPE>4\n\
     <SEQUENCE>1\n\
     <FILENAME>wk-form4.xml\n\
     <TEXT>\n\
     <XML>\n\
     %s\n\
     </XML>\n\
     </TEXT>\n\
     </DOCUMENT>\n\
     </SEC-DOCUMENT>\n"
    acc
    filed
    acc
    filed
    accepted
    acc
    filed
    xml
;;

let filing ?acc ?filed ?accepted ?issuer ?checkbox ?notes ~owners rows =
  parse_submission
    (submission ?acc ?filed ?accepted (doc ?issuer ?checkbox ?notes ~owners rows))
;;

let packet fs =
  { p_issuer = "900001"; p_name = "Example"; p_ticker = "EXW"; filings = fs }
;;

let alice = "0001000001", "DOE ALICE B"
let bob = "0001000002", "ROE ROBERT"
let carol = "0001000003", "POE CAROL"
let fund = "0001000010", "Zephyrine Opportunity Fund LP"
let gp = "0001000011", "Zephyrine GP LLC"
let mgr = "0001000012", "Zephyrine Advisers LLC"

let () =
  (* Parsing. *)
  let f =
    filing
      ~acc:"0009999999-26-000123"
      ~notes:
        [ "F1", "Weighted average price; range $9.90 to $10.10."
        ; "F2", "Held by the Doe Family Trust, of which the reporting person is trustee."
        ]
      ~owners:[ alice ]
      [ buy ~notes:[ "F1" ] "1,000" "10.00"
      ; buy ~ind:"By Trust" ~notes:[ "F2"; "F1" ] "500" "10.00"
      ; { (buy "200" "0") with
          rd = true
        ; rcode = "M"
        ; rsec = "Stock Option (right to buy)"
        }
      ]
  in
  expect "header: accession" (f.accession = "0009999999-26-000123");
  expect
    "header: form, filed, accepted"
    (f.form_type = "4" && f.filed = "20260817" && f.accepted = "20260817163000");
  expect
    "issuer: cik stripped, entity decoded"
    (f.issuer_cik = "900001" && f.issuer_name = "Example Widgets & Co");
  expect
    "owner: cik, name, flags"
    (match f.owners with
     | [ o ] -> o.cik = "1000001" && o.name = "DOE ALICE B" && o.director && not o.ten_pct
     | _ -> false);
  expect
    "txns: two non-derivative, one derivative"
    (List.length f.txns = 3
     && List.length (List.filter (fun t -> t.derivative) f.txns) = 1);
  let t1 = List.nth f.txns 0
  and t2 = List.nth f.txns 1
  and t3 = List.nth f.txns 2 in
  expect
    "txn: commas in shares, price"
    (t1.shares = Some 1000. && t1.price = Some 10. && gross t1 = 10_000.);
  expect
    "txn: code, date, A/D, owned after"
    (t1.code = "P"
     && t1.date = "2026-08-14"
     && t1.acq_disp = "A"
     && t1.owned_after = Some 10000.);
  expect
    "txn: indirect nature"
    (t2.ownership = Indirect "By Trust" && t1.ownership = Direct);
  expect
    "txn: footnotes resolved in id order"
    (List.length t2.footnotes = 2
     && String.length (List.hd t2.footnotes) > 0
     && List.nth t2.footnotes 1 <> List.hd t2.footnotes);
  expect
    "derivative: underlying shares"
    (t3.derivative && t3.underlying_shares = Some 500. && t3.code = "M");
  expect "all footnotes kept" (List.length f.all_footnotes = 2);
  raises "parse_xml rejects non-Form-4 XML" (fun () ->
    parse_xml "<?xml version=\"1.0\"?><feed/>");
  raises "parse_submission needs an XML document" (fun () ->
    parse_submission "<SEC-HEADER>no xml</SEC-HEADER>");
  let latin =
    "<?xml version=\"1.0\" encoding=\"windows-1252\"?>"
    ^ String.sub
        (doc ~owners:[ alice ] [])
        21
        (String.length (doc ~owners:[ alice ] []) - 21)
  in
  expect
    "unknown declared encoding falls back to Latin-1"
    ((parse_xml latin).issuer_cik = "900001");
  (* Index. *)
  let idx =
    "Description:           Daily Index of EDGAR Dissemination Feed by Form Type\n\n\
     Form Type   Company Name                                                  \
     CIK         Date Filed  File Name\n\
     ---------------------------------------------------------------------------------------------------------------------------------------------\n\
     4           Example Widgets & Co                                          \
     900001      20260817    edgar/data/900001/0009999999-26-000001.txt\n\
     4/A         DOE ALICE B                                                   \
     1000001     20260817    edgar/data/900001/0009999999-26-000002.txt\n\
     SC 13D      Some  Holder                                                  \
     1000002     20260817    edgar/data/1000002/0009999999-26-000003.txt\n"
  in
  let rows = parse_form_idx idx in
  expect "idx: three rows, header skipped" (List.length rows = 3);
  expect
    "idx: fields"
    (match rows with
     | r :: _ ->
       r.form = "4"
       && r.company = "Example Widgets & Co"
       && r.row_cik = "900001"
       && r.date_filed = "20260817"
     | [] -> false);
  expect "idx: form with a space" (List.exists (fun r -> r.form = "SC 13D") rows);
  expect
    "idx: amendment form"
    (List.exists (fun r -> r.form = "4/A" && r.company = "DOE ALICE B") rows);
  expect
    "accession_of_file"
    (accession_of_file "edgar/data/900001/0009999999-26-000002.txt"
     = "0009999999-26-000002");
  (* Classification. *)
  let one notes =
    List.hd
      (filing ~notes ~owners:[ alice ] [ buy ~notes:(List.map fst notes) "1" "1" ]).txns
  in
  let plain = filing ~owners:[ alice ] [ buy "1" "1" ] in
  expect
    "plan: checkbox"
    (let f = filing ~checkbox:true ~owners:[ alice ] [ buy "1" "1" ] in
     is_plan f (List.hd f.txns));
  expect
    "plan: footnote 10b5-1"
    (is_plan plain (one [ "F1", "Effected pursuant to a Rule 10b5-1 trading plan." ]));
  expect
    "plan: en dash"
    (is_plan plain (one [ "F1", "Rule 10b5\xe2\x80\x931 plan adopted May 1." ]));
  expect
    "plan: DRIP"
    (is_plan plain (one [ "F1", "Acquired under the dividend reinvestment plan." ]));
  expect
    "plan: plain footnote is not"
    (not (is_plan plain (one [ "F1", "Weighted average price." ])));
  expect
    "offering: registered direct"
    (is_offering (one [ "F1", "Purchased in the Issuer's registered direct offering." ]));
  expect
    "offering: private placement"
    (is_offering (one [ "F1", "Acquired in a private placement at $5.00 per share." ]));
  expect
    "offering: weighted average is not"
    (not (is_offering (one [ "F1", "Weighted average price." ])));
  expect
    "financed: margin loan"
    (is_financed (one [ "F1", "Purchased with proceeds of a margin loan." ]));
  expect
    "financed: plain is not"
    (not (is_financed (one [ "F1", "Weighted average price." ])));
  let deriv sec ad code =
    { (buy "1" "1") with rd = true; rsec = sec; rad = ad; rcode = code }
  in
  let hedge r =
    is_hedge (List.find (fun t -> t.derivative) (filing ~owners:[ alice ] [ r ]).txns)
  in
  expect "hedge: put bought" (hedge (deriv "Put Option (obligation to buy)" "A" "P"));
  expect "hedge: call written" (hedge (deriv "Call Options" "D" "S"));
  expect
    "hedge: option grant is not"
    (not (hedge (deriv "Stock Option (right to buy)" "A" "A")));
  expect
    "hedge: equity swap"
    (is_hedge
       (List.hd (filing ~owners:[ alice ] [ { (buy "1" "1") with rswap = true } ]).txns));
  (* Rules. *)
  let v fs = judge (packet fs) in
  let agree = v [ filing ~owners:[ alice ] [ buy "20000" "10" ] ] in
  expect
    "agree: one direct $200k purchase enters both"
    (agree.b_enter && agree.s_enter && (not (switch agree)) && reasons agree = []);
  expect
    "agree: dollars equal"
    (agree.b_dollars = 200_000. && agree.s_dollars = 200_000. && agree.s_groups = 1);
  (* Fund, GP and manager each file the same $40k purchase: baseline sees $120k and three persons. *)
  let chain =
    v
      [ filing ~acc:"a1" ~owners:[ fund ] [ buy "4000" "10" ]
      ; filing
          ~acc:"a2"
          ~owners:[ gp ]
          [ buy ~ind:"By Zephyrine Opportunity Fund LP" "4000" "10" ]
      ; filing ~acc:"a3" ~owners:[ mgr ] [ buy ~ind:"See footnote" "4000" "10" ]
      ]
  in
  expect
    "chain: baseline counts three reports"
    (chain.b_dollars = 120_000. && chain.b_owners = 3 && chain.b_enter);
  expect
    "chain: structural collapses to one $40k purchase"
    (chain.s_dollars = 40_000. && chain.s_groups = 1 && not chain.s_enter);
  expect
    "chain: switch with duplicate reason"
    (switch chain && chain.dup_dollars = 80_000. && List.length (reasons chain) = 2);
  (* A joint filing lists the purchase once: no double count, one group. *)
  let joint = v [ filing ~owners:[ fund; gp; mgr ] [ buy "4000" "10" ] ] in
  expect
    "joint: baseline owners 3 (enters), structural one group"
    (joint.b_owners = 3 && joint.b_enter && joint.s_groups = 1 && switch joint);
  (* Three unrelated directors buying in the open market at different prices: both rules enter. *)
  let cluster3 =
    v
      [ filing ~acc:"c1" ~owners:[ alice ] [ buy "1000" "10.01" ]
      ; filing ~acc:"c2" ~owners:[ bob ] [ buy "1000" "10.05" ]
      ; filing ~acc:"c3" ~owners:[ carol ] [ buy "1000" "9.97" ]
      ]
  in
  expect
    "independent trio: both enter on owner count"
    (cluster3.b_enter && cluster3.s_enter && cluster3.s_groups = 3);
  (* The same trio at one exact price is a bundled sale. *)
  let bundled =
    v
      [ filing ~acc:"d1" ~owners:[ alice ] [ buy "1000" "10" ]
      ; filing ~acc:"d2" ~owners:[ bob ] [ buy "2000" "10" ]
      ; filing ~acc:"d3" ~owners:[ carol ] [ buy "3000" "10" ]
      ]
  in
  expect
    "same-price trio: structural vetoes"
    (bundled.b_enter && (not bundled.s_enter) && bundled.cluster_dollars = 60_000.);
  let offered =
    v
      [ filing
          ~notes:[ "F1", "Purchased in the Issuer's underwritten public offering." ]
          ~owners:[ alice ]
          [ buy ~notes:[ "F1" ] "50000" "4" ]
      ]
  in
  expect
    "offering: vetoed"
    (offered.b_enter
     && (not offered.s_enter)
     && offered.offering_dollars = 200_000.
     && switch offered);
  let financed =
    v
      [ filing
          ~notes:[ "F1", "Funded with a loan from the Issuer." ]
          ~owners:[ alice ]
          [ buy ~notes:[ "F1" ] "50000" "4" ]
      ]
  in
  expect
    "financed: vetoed"
    ((not financed.s_enter) && financed.financing_dollars = 200_000.);
  let netted =
    v
      [ filing
          ~owners:[ alice ]
          [ buy "20000" "10"; sell ~date:"2026-08-13" "15000" "10.2" ]
      ]
  in
  expect
    "linked sale: netted below threshold"
    (netted.b_enter
     && (not netted.s_enter)
     && netted.s_dollars = 47_000.
     && netted.sale_offset_dollars = 153_000.);
  let other_seller =
    v
      [ filing ~acc:"e1" ~owners:[ alice ] [ buy "20000" "10" ]
      ; filing ~acc:"e2" ~owners:[ bob ] [ sell "15000" "10.2" ]
      ]
  in
  expect
    "unrelated seller is not netted"
    (other_seller.s_enter
     && other_seller.s_dollars = 200_000.
     && other_seller.sale_offset_dollars = 0.);
  let hedged =
    v [ filing ~owners:[ alice ] [ buy "20000" "10"; deriv "Put Option" "A" "P" ] ]
  in
  expect
    "derivative offset: vetoed"
    ((not hedged.s_enter) && hedged.hedge_dollars = 200_000.);
  let planned = v [ filing ~checkbox:true ~owners:[ alice ] [ buy "20000" "10" ] ] in
  expect
    "plan: neither rule enters, no switch"
    ((not planned.b_enter) && (not planned.s_enter) && planned.b_dollars = 0.);
  (* Name linking: a trust that files separately and is named in the director's footnote is one group. *)
  let trust = "0001000020", "Doe Family Trust" in
  let linked =
    v
      [ filing
          ~acc:"g1"
          ~notes:[ "F1", "Shares held by the Doe Family Trust; Alice Doe is trustee." ]
          ~owners:[ alice ]
          [ buy ~ind:"By Trust" ~notes:[ "F1" ] "1000" "10" ]
      ; filing ~acc:"g2" ~owners:[ trust ] [ buy "1500" "10.5" ]
      ; filing ~acc:"g3" ~owners:[ bob ] [ buy "100" "10.2" ]
      ]
  in
  expect
    "name link: alice + trust one group (two groups total)"
    (linked.b_owners = 3 && linked.b_enter && linked.s_groups = 2 && not linked.s_enter);
  expect
    "names_in needs every distinctive word"
    ((v
        [ filing
            ~acc:"h1"
            ~notes:[ "F1", "By Alice Trust" ]
            ~owners:[ alice ]
            [ buy ~notes:[ "F1" ] "1" "1" ]
        ; filing ~acc:"h2" ~owners:[ bob ] [ buy "2" "1" ]
        ])
       .s_groups
     = 2);
  (* Sampling. *)
  let fs =
    [ filing
        ~acc:"s3"
        ~accepted:"20260817170000"
        ~issuer:"0000900003"
        ~owners:[ bob ]
        [ buy "1" "1" ]
    ; filing
        ~acc:"s1"
        ~accepted:"20260817090000"
        ~issuer:"0000900001"
        ~owners:[ alice ]
        [ buy "1" "1" ]
    ; filing
        ~acc:"s2"
        ~accepted:"20260817100000"
        ~issuer:"0000900002"
        ~owners:[ alice ]
        [ sell "1" "1" ]
    ; filing
        ~acc:"s4"
        ~filed:"20260814"
        ~accepted:"20260814100000"
        ~issuer:"0000900001"
        ~owners:[ carol ]
        [ sell "1" "1" ]
    ; filing
        ~acc:"s5"
        ~filed:"20260814"
        ~accepted:"20260814110000"
        ~issuer:"0000900004"
        ~owners:[ carol ]
        [ buy "1" "1" ]
    ; filing
        ~acc:"s1"
        ~accepted:"20260817090000"
        ~issuer:"0000900001"
        ~owners:[ alice ]
        [ buy "1" "1" ]
    ]
  in
  let ps = sample ~n:5 ~frame_date:"20260817" fs in
  expect
    "sample: frame = issuers with a P filed that day, acceptance order"
    (List.map (fun p -> p.p_issuer) ps = [ "900001"; "900003" ]);
  expect
    "sample: packet holds the window's filings, deduped, in order"
    (List.map (fun f -> f.accession) (List.hd ps).filings = [ "s4"; "s1" ]);
  expect "sample: n caps" (List.length (sample ~n:1 ~frame_date:"20260817" fs) = 1);
  (* Rank view and table. *)
  let vs =
    [ { chain with v_issuer = "1" }
    ; { agree with v_issuer = "2" }
    ; { offered with v_issuer = "3" }
    ]
  in
  expect "rank_switches: offering drops out of the top 2" (rank_switches 2 vs = 1);
  let tsv = render_tsv vs in
  expect
    "render_tsv: header + 3 rows"
    (List.length (String.split_on_char '\n' (String.trim tsv)) = 4);
  expect
    "render_tsv: marks switches"
    (List.length (Re.all (Re.compile (Re.str "SWITCH")) tsv) = 2);
  finish ()
;;

(* Form4_sell on synthetic fixtures only: invented CIKs, names, dates and amounts, no real filings. *)

open Support
open Ingest.Form4
open Ingest.Form4_sell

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
  ; rund : string
  ; rafter : string
  }

let row
      ?(d = false)
      ?(date = "2026-09-14")
      ?ind
      ?(notes = [])
      ?sec
      ?(und = "")
      ?(after = "10000")
      ?ad
      code
      sh
      px
  =
  { rd = d
  ; rcode = code
  ; rdate = date
  ; rshares = sh
  ; rprice = px
  ; rad =
      (match ad with
       | Some a -> a
       | None -> if code = "S" || code = "F" || code = "G" || d then "D" else "A")
  ; rind = ind
  ; rnotes = notes
  ; rsec =
      (match sec with
       | Some s -> s
       | None -> if d then "Stock Option (right to buy)" else "Common Stock")
  ; rund = und
  ; rafter = after
  }
;;

let sale ?date ?ind ?notes ?after sh px = row ?date ?ind ?notes ?after "S" sh px

let own = function
  | None -> "<directOrIndirectOwnership><value>D</value></directOrIndirectOwnership>"
  | Some n ->
    Printf.sprintf
      "<directOrIndirectOwnership><value>I</value></directOrIndirectOwnership><natureOfOwnership><value>%s</value></natureOfOwnership>"
      n
;;

let row_xml r =
  let fn =
    String.concat "" (List.map (Printf.sprintf "<footnoteId id=\"%s\"/>") r.rnotes)
  in
  let tag = if r.rd then "derivativeTransaction" else "nonDerivativeTransaction" in
  Printf.sprintf
    {|<%s>
  <securityTitle><value>%s</value></securityTitle><transactionDate><value>%s</value></transactionDate>
  <transactionCoding><transactionFormType>4</transactionFormType><transactionCode>%s</transactionCode><equitySwapInvolved>0</equitySwapInvolved>%s</transactionCoding>
  <transactionAmounts><transactionShares><value>%s</value></transactionShares><transactionPricePerShare><value>%s</value></transactionPricePerShare>
  <transactionAcquiredDisposedCode><value>%s</value></transactionAcquiredDisposedCode></transactionAmounts>
  %s<postTransactionAmounts><sharesOwnedFollowingTransaction><value>%s</value></sharesOwnedFollowingTransaction></postTransactionAmounts>
  <ownershipNature>%s</ownershipNature></%s>|}
    tag
    r.rsec
    r.rdate
    r.rcode
    fn
    r.rshares
    r.rprice
    r.rad
    (if r.rd
     then
       Printf.sprintf
         "<underlyingSecurity><underlyingSecurityTitle>Common \
          Stock</underlyingSecurityTitle><underlyingSecurityShares><value>%s</value></underlyingSecurityShares></underlyingSecurity>"
         r.rund
     else "")
    r.rafter
    (own r.rind)
    tag
;;

(* (derivative, security, shares, nature when indirect, underlying shares) *)
let holding_xml (d, sec, sh, ind, und) =
  if d
  then
    Printf.sprintf
      {|<derivativeHolding><securityTitle><value>%s</value></securityTitle>
<underlyingSecurity><underlyingSecurityTitle>Common Stock</underlyingSecurityTitle><underlyingSecurityShares><value>%s</value></underlyingSecurityShares></underlyingSecurity>
<postTransactionAmounts><sharesOwnedFollowingTransaction><value>%s</value></sharesOwnedFollowingTransaction></postTransactionAmounts>
<ownershipNature>%s</ownershipNature></derivativeHolding>|}
      sec
      und
      sh
      (own ind)
  else
    Printf.sprintf
      {|<nonDerivativeHolding><securityTitle><value>%s</value></securityTitle>
<postTransactionAmounts><sharesOwnedFollowingTransaction>
  <value>%s</value>
</sharesOwnedFollowingTransaction></postTransactionAmounts>
<ownershipNature>%s</ownershipNature></nonDerivativeHolding>|}
      sec
      sh
      (own ind)
;;

let doc
      ?(issuer = "0000900001")
      ?(checkbox = false)
      ?(notes = [])
      ?(holdings = [])
      ~owners
      rows
  =
  let owner (cik, name) =
    Printf.sprintf
      {|<reportingOwner><reportingOwnerId><rptOwnerCik>%s</rptOwnerCik><rptOwnerName>%s</rptOwnerName></reportingOwnerId>
<reportingOwnerRelationship><isDirector>0</isDirector><isOfficer>1</isOfficer><officerTitle>Chief Widget Officer</officerTitle></reportingOwnerRelationship></reportingOwner>|}
      cik
      name
  in
  let nd = List.filter (fun r -> not r.rd) rows
  and d = List.filter (fun r -> r.rd) rows in
  let hn = List.filter (fun (dd, _, _, _, _) -> not dd) holdings
  and hd = List.filter (fun (dd, _, _, _, _) -> dd) holdings in
  Printf.sprintf
    {|<?xml version="1.0"?>
<ownershipDocument><schemaVersion>X0508</schemaVersion><documentType>4</documentType><periodOfReport>2026-09-14</periodOfReport>
<aff10b5One>%d</aff10b5One>
<issuer><issuerCik>%s</issuerCik><issuerName>Example Gadgets &amp; Co</issuerName><issuerTradingSymbol>EXG</issuerTradingSymbol></issuer>
%s<nonDerivativeTable>%s%s</nonDerivativeTable><derivativeTable>%s%s</derivativeTable>
<footnotes>%s</footnotes><remarks>Synthetic.</remarks></ownershipDocument>|}
    (if checkbox then 1 else 0)
    issuer
    (String.concat "" (List.map owner owners))
    (String.concat "" (List.map row_xml nd))
    (String.concat "" (List.map holding_xml hn))
    (String.concat "" (List.map row_xml d))
    (String.concat "" (List.map holding_xml hd))
    (String.concat
       ""
       (List.map
          (fun (id, t) -> Printf.sprintf "<footnote id=\"%s\">%s</footnote>" id t)
          notes))
;;

let submission ~acc ~filed ~accepted ~form xml =
  Printf.sprintf
    "<SEC-DOCUMENT>%s.txt : %s\n\
     <SEC-HEADER>%s.hdr.sgml : %s\n\
     <ACCEPTANCE-DATETIME>%s\n\
     ACCESSION NUMBER:\t\t%s\n\
     CONFORMED SUBMISSION TYPE:\t%s\n\
     PUBLIC DOCUMENT COUNT:\t\t1\n\
     FILED AS OF DATE:\t\t%s\n\
     </SEC-HEADER>\n\
     <DOCUMENT>\n\
     <TYPE>%s\n\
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
    form
    filed
    form
    xml
;;

let counter = ref 0

let sf
      ?acc
      ?(filed = "20260914")
      ?(accepted = "20260914163000")
      ?(form = "4")
      ?issuer
      ?checkbox
      ?notes
      ?holdings
      ~owners
      rows
  =
  incr counter;
  let acc =
    match acc with
    | Some a -> a
    | None -> Printf.sprintf "0009999999-26-%06d" !counter
  in
  load
    (submission
       ~acc
       ~filed
       ~accepted
       ~form
       (doc ?issuer ?checkbox ?notes ?holdings ~owners rows))
;;

let bundle fs =
  { b_issuer = "900001"; b_name = "Example"; b_ticker = "EXG"; b_filings = fs }
;;

let alice = "0001000001", "DOE ALICE B"
let bob = "0001000002", "ROE ROBERT"
let fund = "0001000010", "Quillfeather Opportunity Fund LP"
let gp = "0001000011", "Quillfeather GP LLC"
let first = "20260914"
let last = "20260918"
let near a b = Float.abs (a -. b) < 0.5

let () =
  (* Holdings. *)
  let h =
    sf
      ~owners:[ alice ]
      ~holdings:
        [ false, "Common Stock", "1,000,000", None, ""
        ; false, "Common Stock", "250", Some "By Spouse &amp; Trust", ""
        ; true, "Restricted Stock Units", "40", None, "4000"
        ]
      [ sale "100" "10" ]
  in
  expect "holdings: three rows" (List.length h.holdings = 3);
  expect
    "holdings: direct, whitespace around the value"
    (match h.holdings with
     | { h_derivative = false; h_shares = Some 1_000_000.; h_ownership = Direct; _ } :: _
       -> true
     | _ -> false);
  expect
    "holdings: indirect nature decoded"
    (match List.nth h.holdings 1 with
     | { h_ownership = Indirect "By Spouse & Trust"; h_shares = Some 250.; _ } -> true
     | _ -> false);
  expect
    "holdings: derivative uses underlying shares"
    (match List.nth h.holdings 2 with
     | { h_derivative = true
       ; h_shares = Some 4000.
       ; h_security = "Restricted Stock Units"
       ; _
       } -> true
     | _ -> false);
  expect "holdings: parse leaves Form4 txns intact" (List.length h.f.txns = 1);
  (* Guard. *)
  let ok = sf ~owners:[ alice ] [ sale "1" "1" ] in
  expect
    "guard: in-window filing passes"
    (match guard ~first ~last ok with
     | () -> true
     | exception _ -> false);
  raises "guard: filed after window" (fun () ->
    guard ~first ~last (sf ~filed:"20260921" ~owners:[ alice ] [ sale "1" "1" ]));
  raises "guard: filed before window" (fun () ->
    guard ~first ~last (sf ~filed:"20260911" ~owners:[ alice ] [ sale "1" "1" ]));
  raises "guard: accepted in the forward window" (fun () ->
    guard
      ~first
      ~last:"20261231"
      (sf ~filed:"20261102" ~accepted:"20261102093000" ~owners:[ alice ] [ sale "1" "1" ]));
  raises "guard: embargo starts at midnight 2026-11-01" (fun () ->
    guard
      ~first
      ~last:"20261231"
      (sf ~filed:"20261030" ~accepted:"20261101000000" ~owners:[ alice ] [ sale "1" "1" ]));
  raises "guard: missing acceptance" (fun () ->
    guard ~first ~last (sf ~accepted:"" ~owners:[ alice ] [ sale "1" "1" ]));
  raises "guard: not a Form 4" (fun () ->
    guard ~first ~last (sf ~form:"5" ~owners:[ alice ] [ sale "1" "1" ]));
  expect "embargo_start" (embargo_start = "20261101000000");
  (* Frame and sample. *)
  let s1 =
    sf
      ~acc:"s1"
      ~issuer:"0000900001"
      ~accepted:"20260914170000"
      ~owners:[ alice ]
      [ sale "1" "1" ]
  in
  let s2 =
    sf
      ~acc:"s2"
      ~issuer:"0000900002"
      ~accepted:"20260914080000"
      ~owners:[ bob ]
      [ row "P" "1" "1" ]
  in
  let s3 =
    sf
      ~acc:"s3"
      ~issuer:"0000900003"
      ~accepted:"20260914090000"
      ~owners:[ bob ]
      [ sale "1" "1" ]
  in
  let s4 =
    sf
      ~acc:"s4"
      ~issuer:"0000900001"
      ~filed:"20260916"
      ~accepted:"20260916090000"
      ~owners:[ bob ]
      [ row "M" "1" "0" ]
  in
  let s5 =
    sf
      ~acc:"s5"
      ~issuer:"0000900003"
      ~filed:"20260915"
      ~accepted:"20260915090000"
      ~owners:[ alice ]
      [ sale "2" "1" ]
  in
  let pool = [ s1; s2; s3; s4; s5; s1 ] in
  expect
    "frame: sellers only, earliest sale acceptance first"
    (frame ~first ~last pool = [ "900003", "20260914090000"; "900001", "20260914170000" ]);
  let ps = sample ~n:5 ~first ~last pool in
  expect "sample: two bundles" (List.map (fun b -> b.b_issuer) ps = [ "900003"; "900001" ]);
  expect
    "sample: bundle = every filing of the issuer in the window, deduped, in order"
    (List.map (fun b -> List.map (fun x -> x.f.accession) b.b_filings) ps
     = [ [ "s3"; "s5" ]; [ "s1"; "s4" ] ]);
  expect "sample: n caps" (List.length (sample ~n:1 ~first ~last pool) = 1);
  raises "sample: fails closed on one embargoed filing" (fun () ->
    sample
      ~n:5
      ~first
      ~last:"20261231"
      (sf ~filed:"20261105" ~accepted:"20261105100000" ~owners:[ alice ] [ sale "1" "1" ]
       :: pool));
  (* Plan screens. *)
  let plan_note =
    ( "F1"
    , "Sold pursuant to a Rule 10b5-1 trading plan adopted by the reporting person on \
       March 3, 2026." )
  and neg_note = "F2", "These sales were not made pursuant to a Rule 10b5-1 trading plan."
  and wap = "F3", "Weighted average price; range $9.50 to $10.50." in
  let pf =
    sf
      ~notes:[ plan_note; neg_note; wap ]
      ~owners:[ alice ]
      [ sale ~notes:[ "F1" ] "1" "1"
      ; sale ~notes:[ "F2" ] "1" "1"
      ; sale ~notes:[ "F3" ] "1" "1"
      ]
  in
  let t i = List.nth pf.f.txns i in
  expect "plan_flagged: footnote" (plan_flagged pf.f (t 0));
  expect
    "plan_flagged: a negated footnote still trips the baseline regex"
    (plan_flagged pf.f (t 1));
  expect "plan_flagged: plain row" (not (plan_flagged pf.f (t 2)));
  expect "plan_row: positive footnote" (plan_row pf.f (t 0));
  expect "plan_row: negated footnote" (not (plan_row pf.f (t 1)));
  expect "plan_row: no checkbox, no footnote" (not (plan_row pf.f (t 2)));
  let cb =
    sf ~checkbox:true ~notes:[ wap ] ~owners:[ alice ] [ sale ~notes:[ "F3" ] "1" "1" ]
  in
  expect
    "plan_row: checkbox alone covers unfootnoted sales"
    (plan_row cb.f (List.hd cb.f.txns));
  expect "plan_flagged: checkbox" (plan_flagged cb.f (List.hd cb.f.txns));
  let partial =
    sf
      ~checkbox:true
      ~notes:[ plan_note; wap ]
      ~owners:[ alice ]
      [ sale ~notes:[ "F1" ] "1" "1"; sale ~notes:[ "F3" ] "1" "1" ]
  in
  expect
    "plan_row: checkbox defers to footnotes that pick the plan rows"
    (plan_row partial.f (List.nth partial.f.txns 0)
     && not (plan_row partial.f (List.nth partial.f.txns 1)));
  expect
    "plan_flagged: the baseline sees the checkbox on every row"
    (plan_flagged partial.f (List.nth partial.f.txns 1));
  (* Plan dates. *)
  expect "plan_dates: month name" (plan_dates pf.f (t 0) = [ "2026-03-03" ]);
  let dated =
    sf
      ~notes:
        [ ( "F1"
          , "Effected under a Rule 10b5-1 plan entered into on 11/26/2025 and modified \
             on 2026-05-01. A further plan adopted on Dec. 1, 2026 is not yet effective."
          )
        ; "F2", "Held by the Doe Trust dated June 1, 2026."
        ]
      ~owners:[ alice ]
      [ sale ~notes:[ "F1"; "F2" ] "1" "1" ]
  in
  expect
    "plan_dates: numeric and ISO kept; after the sale dropped; other footnotes ignored"
    (plan_dates dated.f (List.hd dated.f.txns) = [ "2025-11-26"; "2026-05-01" ]);
  let unref =
    sf
      ~checkbox:true
      ~notes:
        [ ( "F9"
          , "The reporting person adopted a Rule 10b5-1 trading plan on August 4th, 2026."
          )
        ]
      ~owners:[ alice ]
      [ sale "1" "1" ]
  in
  expect
    "plan_dates: an unreferenced plan footnote of the filing"
    (plan_dates unref.f (List.hd unref.f.txns) = [ "2026-08-04" ]);
  expect "days_between" (days_between "2026-03-03" "2026-09-14" = Some 195);
  expect "days_between: leap day" (days_between "2028-02-28" "2028-03-01" = Some 2);
  expect "days_between: unparsable" (days_between "soon" "2026-09-14" = None);
  expect "fresh_plan_days" (fresh_plan_days = 180);
  (* Text flags. *)
  let flagged note =
    sf ~notes:[ "F1", note ] ~owners:[ alice ] [ sale ~notes:[ "F1" ] "1" "1" ]
  in
  let txn0 x = List.hd x.f.txns in
  expect
    "sell-to-cover"
    (List.for_all
       (fun n -> is_sell_to_cover (txn0 (flagged n)))
       [ "Shares sold to cover tax withholding obligations upon vesting of RSUs."
       ; "Represents a sell-to-cover transaction."
       ; "Sold to satisfy the reporting person's withholding obligation on settlement."
       ; "A non-discretionary sale required by the Issuer's equity plan."
       ]);
  expect "sell-to-cover: plain sale" (not (is_sell_to_cover (txn0 (flagged (snd wap)))));
  expect
    "forced"
    (List.for_all
       (fun n -> is_forced (txn0 (flagged n)))
       [ "Shares sold by the broker to satisfy a margin call."
       ; "Sold by the Estate of John Doe."
       ; "Transfer pursuant to a domestic relations order."
       ; "Shares received as a gift and sold by the donee."
       ]);
  expect
    "forced: a pledge disclosure alone is not a forced sale"
    (not
       (is_forced (txn0 (flagged "Certain shares are pledged as collateral for a loan."))));
  expect
    "forced: executor"
    (is_forced (txn0 (flagged "Sold by the executor of the reporting person.")));
  (* Alert. *)
  expect "alert: dollars" (alert 500_000. []);
  expect "alert: below" (not (alert 499_999. [ 499_999., 0.19 ]));
  expect "alert: unit fraction" (alert 100_000. [ 100_000., 0.2 ]);
  expect
    "alert: fraction needs unit dollars"
    (not (alert 300_000. [ 99_999., 0.9; 200_001., 0.1 ]));
  (* Naive and strong baselines. *)
  let mixed =
    bundle
      [ sf
          ~notes:[ plan_note ]
          ~owners:[ alice ]
          [ sale ~notes:[ "F1" ] ~after:"90000" "10000" "50" (* $500k, plan *)
          ; row "M" "4000" "0" ~after:"94000"
          ; sale ~after:"80000" "6000" "50" (* $300k, 4,000 of it exercise-and-sell *)
          ]
      ; sf
          ~accepted:"20260915090000"
          ~filed:"20260915"
          ~checkbox:true
          ~owners:[ bob ]
          [ sale ~after:"100" "2000" "50" ]
      ]
  in
  let nd, nfr, na = naive mixed in
  expect "naive: every S row" (near nd 900_000.);
  expect "naive: alerts" na;
  expect "naive: largest per-person fraction" (Float.abs (nfr -. (2000. /. 2100.)) < 1e-9);
  let kd, kfr, ka = strong mixed in
  expect "strong: drops plan rows and same-day M+S" (near kd 100_000.);
  expect
    "strong: alice's 2,000 kept shares vs her 80,000"
    (Float.abs (kfr -. (2000. /. 82000.)) < 1e-9);
  expect "strong: below threshold" (not ka);
  (* Structural: seasoned plan. *)
  let seasoned =
    judge
      (bundle
         [ sf
             ~notes:[ plan_note ]
             ~owners:[ alice ]
             [ sale ~notes:[ "F1" ] ~after:"100000" "20000" "40" ]
         ])
  in
  expect "seasoned plan: naive alerts" seasoned.n_alert;
  expect
    "seasoned plan: strong and structural do not"
    ((not seasoned.k_alert) && not seasoned.s_alert);
  expect "seasoned plan: MECHANICAL" (seasoned.label = Mechanical);
  expect
    "seasoned plan: leg age 195 days"
    (List.map (fun l -> l.l_kind) seasoned.legs = [ Mech_plan (Some 195) ]);
  expect
    "seasoned plan: veto vs naive only"
    (veto_naive seasoned && not (veto_strong seasoned));
  (* Structural: fresh plan. *)
  let fresh_note =
    "F1", "Pursuant to a Rule 10b5-1 trading plan adopted on July 16, 2026."
  in
  let fresh =
    judge
      (bundle
         [ sf
             ~checkbox:true
             ~notes:[ fresh_note ]
             ~owners:[ alice ]
             [ sale ~notes:[ "F1" ] ~after:"100000" "20000" "40" ]
         ])
  in
  expect "fresh plan: strong drops it" (not fresh.k_alert);
  expect
    "fresh plan: structural keeps it as a signal"
    (fresh.s_alert && fresh.label = Signal);
  expect
    "fresh plan: age 60 days"
    (List.map (fun l -> l.l_kind) fresh.legs = [ Disc_fresh_plan 60 ]);
  expect
    "fresh plan: switches vs strong, not naive"
    (switch_strong fresh && not (switch_naive fresh));
  expect
    "fresh plan: kind_dollars"
    (near (kind_dollars fresh (Disc_fresh_plan 0)) 800_000.);
  (* Structural: exercise in one filing, sale in another. *)
  let cross =
    judge
      (bundle
         [ sf
             ~owners:[ alice ]
             [ row "M" "15000" "0" ~after:"15000"
             ; row ~d:true "M" "15000" "0" ~und:"15000" ~after:"0"
             ]
         ; sf
             ~filed:"20260915"
             ~accepted:"20260915170000"
             ~owners:[ alice ]
             [ sale ~date:"2026-09-15" ~after:"0" "15000" "40" ]
         ])
  in
  expect "cross-filing exercise: strong alerts" cross.k_alert;
  expect
    "cross-filing exercise: structural vetoes"
    ((not cross.s_alert) && veto_strong cross);
  expect "cross-filing exercise: MECHANICAL" (cross.label = Mechanical);
  expect
    "cross-filing exercise: one exercise leg"
    (List.map (fun l -> l.l_kind) cross.legs = [ Mech_exercise ]);
  let partial_ex =
    judge
      (bundle
         [ sf
             ~owners:[ alice ]
             [ row ~d:true "M" "5000" "0" ~und:"5000" ~after:"0"
             ; sale ~after:"500000" "20000" "40"
             ]
         ])
  in
  expect
    "partial exercise: split into exercise and discretionary legs"
    (List.map (fun l -> l.l_kind, l.l_shares) partial_ex.legs
     = [ Mech_exercise, 5000.; Disc_open, 15000. ]);
  expect "partial exercise: dollars prorated" (near partial_ex.s_dollars 600_000.);
  let far =
    judge
      (bundle
         [ sf ~owners:[ alice ] [ row ~date:"2026-09-01" "M" "15000" "0" ]
         ; sf ~owners:[ alice ] [ sale ~date:"2026-09-14" ~after:"0" "15000" "40" ]
         ])
  in
  expect "exercise more than five days away: no link" far.s_alert;
  let other =
    judge
      (bundle
         [ sf ~owners:[ bob ] [ row "M" "15000" "0" ]
         ; sf ~owners:[ alice ] [ sale ~after:"0" "15000" "40" ]
         ])
  in
  expect "another person's exercise: no link" other.s_alert;
  let vest =
    judge
      (bundle
         [ sf
             ~notes:[ "F1", "Shares issued upon vesting of performance stock units." ]
             ~owners:[ alice ]
             [ row ~notes:[ "F1" ] "A" "15000" "0"; sale ~after:"0" "15000" "40" ]
         ])
  in
  expect "vesting settlement (code A) links" (not vest.s_alert);
  let grant =
    judge
      (bundle
         [ sf
             ~notes:
               [ "F1", "Restricted stock that will vest in four annual installments." ]
             ~owners:[ alice ]
             [ row ~notes:[ "F1" ] "A" "15000" "0"; sale ~after:"0" "15000" "40" ]
         ])
  in
  expect "a grant of unvested stock does not link" grant.s_alert;
  (* Structural: text flags. *)
  let cover =
    judge
      (bundle
         [ sf
             ~notes:
               [ ( "F1"
                 , "Shares sold to cover tax withholding obligations upon vesting of \
                    RSUs." )
               ]
             ~owners:[ alice ]
             [ sale ~notes:[ "F1" ] ~after:"50000" "15000" "40" ]
         ])
  in
  expect
    "sell-to-cover: naive and strong alert, structural vetoes"
    (cover.n_alert && cover.k_alert && not cover.s_alert);
  expect "sell-to-cover: MECHANICAL" (cover.label = Mechanical);
  let forced =
    judge
      (bundle
         [ sf
             ~notes:[ "F1", "Shares sold by the broker to satisfy a margin call." ]
             ~owners:[ alice ]
             [ sale ~notes:[ "F1" ] ~after:"50000" "15000" "40" ]
         ])
  in
  expect "forced: vetoed" (veto_strong forced && kind_dollars forced Mech_forced > 0.);
  let negated =
    judge
      (bundle
         [ sf
             ~notes:[ neg_note ]
             ~owners:[ alice ]
             [ sale ~notes:[ "F2" ] ~after:"50000" "15000" "40" ]
         ])
  in
  expect
    "negated plan footnote: an addition vs strong"
    (negated.s_alert && not negated.k_alert);
  (* Structural: duplicates across a linked group. *)
  let fund_note =
    ( "F1"
    , "Held directly by Quillfeather Opportunity Fund LP; the GP may be deemed to share \
       beneficial ownership." )
  in
  let dup =
    judge
      (bundle
         [ sf ~owners:[ fund ] [ sale ~ind:"See footnote" ~after:"900000" "7500" "40" ]
         ; sf
             ~accepted:"20260914170000"
             ~notes:[ fund_note ]
             ~owners:[ gp ]
             [ sale ~notes:[ "F1" ] ~ind:"See footnote" ~after:"900000" "7500" "40" ]
         ])
  in
  expect
    "duplicate: naive and strong double count"
    (near dup.n_dollars 600_000. && dup.k_alert);
  expect
    "duplicate: structural counts one sale"
    (near dup.s_dollars 300_000. && not dup.s_alert);
  expect "duplicate: one group" (dup.groups = 1 && dup.persons = 2);
  expect "duplicate: not MECHANICAL" (dup.label = Below_threshold);
  let twins =
    judge
      (bundle
         [ sf ~owners:[ alice ] [ sale ~after:"0" "7500" "40" ]
         ; sf ~owners:[ bob ] [ sale ~after:"0" "7500" "40" ]
         ])
  in
  expect
    "identical lots of unrelated people are not duplicates"
    (near twins.s_dollars 600_000. && twins.s_alert);
  let one_filing =
    judge
      (bundle
         [ sf
             ~owners:[ alice ]
             [ sale ~after:"5" "7500" "40"; sale ~after:"0" "7500" "40" ]
         ])
  in
  expect
    "identical rows within one filing stay distinct"
    (near one_filing.s_dollars 600_000.);
  (* Structural: % of total group exposure. *)
  let exp =
    judge
      (bundle
         [ sf
             ~owners:[ alice ]
             ~holdings:[ false, "Common Stock", "1000000", None, "" ]
             [ sale ~ind:"By Trust" ~after:"0" "4000" "40" ]
         ])
  in
  expect "exposure: headline sold 100% of the trust line" (exp.n_alert && exp.n_frac = 1.);
  expect
    "exposure: structural sees 4,000 of 1,004,000"
    (Float.abs (exp.s_frac -. (4000. /. 1004000.)) < 1e-9);
  expect
    "exposure: veto"
    (veto_naive exp && veto_strong exp && exp.label = Below_threshold);
  let deriv =
    judge
      (bundle
         [ sf
             ~owners:[ alice ]
             ~holdings:[ true, "Stock Option (right to buy)", "10", None, "96000" ]
             [ sale ~after:"0" "4000" "40" ]
         ])
  in
  expect
    "exposure: derivative holdings in underlying shares"
    (Float.abs (deriv.s_frac -. 0.04) < 1e-9);
  (* A plain discretionary dump. *)
  let dump =
    judge
      (bundle
         [ sf ~owners:[ alice ] [ sale ~after:"10000" "50000" "40"; row "F" "100" "40" ] ])
  in
  expect
    "dump: all three alert, SIGNAL, no switch"
    (dump.n_alert
     && dump.k_alert
     && dump.s_alert
     && dump.label = Signal
     && not (switch_naive dump || switch_strong dump));
  expect "dump: tax withholding (F) is never a sale" (near dump.n_dollars 2_000_000.);
  (* Tables. *)
  let vs =
    [ { seasoned with v_issuer = "1" }
    ; { fresh with v_issuer = "2" }
    ; { dump with v_issuer = "3" }
    ]
  in
  let tsv = render_tsv vs in
  expect
    "render_tsv: header + 3 rows"
    (List.length (String.split_on_char '\n' (String.trim tsv)) = 4);
  expect
    "render_tsv: marks switches"
    (List.length (Re.all (Re.compile (Re.str "\tSW\t")) tsv) = 2);
  expect "reasons: plan kinds" (reasons seasoned = [ "seasoned/undated plan $800000" ]);
  let det = render_detail (bundle [ pf ]) (judge (bundle [ pf ])) in
  expect
    "render_detail: footnotes and legs"
    (contains det "range $9.50" && contains det "LEG ");
  finish ()
;;

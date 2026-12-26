(* Invented filings only: no SEC file, no real identifier, nothing dated in the protected window but one backfill
   time, which is allowed there. *)

open Support
module T = Thirteenf
module C = Thirteenf_clock
module S = Thirteenf_clock_sources
module R = Thirteenf_clock_run
module D = C.Dissemination
module X = Thirteenf_extract

let get = function
  | Ok v -> v
  | Error e -> failwith e
;;

let refused r = Result.is_error r
let utc s = C.Acceptance.utc (get (C.Acceptance.of_utc s))
let eastern s = get (C.Acceptance.of_eastern s)
let acc n = Printf.sprintf "0009999999-25-%06d" n

let filing
      ?(cik = "0000001001")
      ?(form = "13F-HR")
      ?(period = "2025-06-30")
      ?(number = "")
      ?(filed = "2025-08-14")
      n
  =
  { C.f_accession = acc n
  ; f_cik = cik
  ; f_form = form
  ; f_period = period
  ; f_filing_date = filed
  ; f_amendment_no = number
  ; f_amendment_type = (if number = "" then "" else "NEW HOLDINGS")
  }
;;

let evidence ?(source = C.Sgml_header) ?(ciks = []) ?form ?filing_date ?claim n =
  { C.accession = acc n
  ; source
  ; origin = "test"
  ; ciks
  ; form
  ; period = None
  ; filing_date
  ; claim
  }
;;

let accepted ?source n s = evidence ?source ~claim:(C.Accepted (eastern s)) n

let received ?(kind = C.Receipt.Live) ?(sha = "") n s =
  evidence
    ~source:C.Own_receipt
    ~claim:(C.Received (get (C.Receipt.of_utc kind s), sha))
    n
;;

let present n s = evidence ~source:C.Listing_poll ~claim:(C.Listed_present (utc s)) n
let absent n s = evidence ~source:C.Listing_poll ~claim:(C.Listed_absent (utc s)) n

let one ?policy f e =
  match (C.join ?policy [ f ] e).clocks with
  | [ c ] -> c
  | _ -> assert false
;;

let has p (c : C.clocks) = List.mem p c.problems
let evening = { C.Convert.name = "evening"; cutoff = 63000; release = 21600; delay = 600 }

let times () =
  expect
    "winter and summer Eastern times convert with their own offset"
    (C.Acceptance.utc (eastern "20250214160512") = utc "2025-02-14T21:05:12Z"
     && C.Acceptance.utc (eastern "2025-08-14 16:05:12") = utc "2025-08-14T20:05:12.000Z"
    );
  expect
    "the skipped and the repeated hour are refused"
    (refused (C.Acceptance.of_eastern "20250309023000")
     && refused (C.Acceptance.of_eastern "20251102013000"));
  expect
    "a UTC time in the repeated hour still has an Eastern date"
    (C.Acceptance.to_eastern (get (C.Acceptance.of_utc "2025-11-02T05:30:00Z"))
     = "2025-11-02 01:30:00"
     && C.Acceptance.to_eastern (get (C.Acceptance.of_utc "2025-11-02T06:30:00Z"))
        = "2025-11-02 01:30:00");
  expect
    "Eastern text round-trips across a year"
    (List.for_all
       (fun k ->
          let t = utc "2025-01-01T00:07:09Z" + (k * 7 * 3600) in
          let a = get (C.Acceptance.of_utc (T.iso_of_utc t)) in
          let s = C.Acceptance.to_eastern a in
          match C.Acceptance.of_eastern s with
          | Ok b -> C.Acceptance.equal a b
          | Error _ -> String.sub s 0 13 = "2025-11-02 01")
       (List.init 1250 Fun.id));
  List.iter
    (fun s -> expect ("not a time: " ^ s) (refused (C.Acceptance.of_utc s)))
    [ "2025-08-14T16:05:12"
    ; "2025-08-14 16:05:12Z"
    ; "2025-08-14T25:05:12Z"
    ; "2025-02-30T16:05:12Z"
    ; "2025-08-14T16:05:12.Z"
    ; "2025-08-14T16:05:12+00:00Z"
    ; ""
    ];
  expect
    "accessions join with and without dashes, never by prefix"
    (C.normal_accession "000999999925000007" = Some (acc 7)
     && C.normal_accession (acc 7) = Some (acc 7)
     && C.normal_accession "0009999999-25-00007" = None
     && C.normal_accession "00099999992500000x" = None)
;;

(* --- One clock never stands in for another -------------------------------------------------------------- *)

let separation () =
  let c = one (filing 1) [ accepted 1 "2025-08-14 16:05:12" ] in
  let noon = utc "2026-01-01T12:00:00Z" in
  expect
    "acceptance alone is no receipt and no upper bound on release"
    (C.known_at C.On_live_receipt noon c = C.No_evidence
     && C.known_at C.On_observed_dissemination noon c = C.Maybe_by
     && C.known_at C.On_assumed_dissemination noon c = C.No_evidence
     && C.known_at C.On_acceptance_as_if_public noon c = C.Known_by
     && D.not_after c.dissemination = None);
  expect
    "acceptance does bound release from below"
    (C.known_at C.On_observed_dissemination (utc "2025-08-14T20:05:11Z") c = C.Not_by);
  let c =
    one
      (filing 1)
      [ accepted 1 "2025-08-14 16:05:12"
      ; received ~kind:C.Receipt.Backfill 1 "2026-12-20T00:00:00Z"
      ]
  in
  expect
    "a backfill is never a live receipt, and bounds release only at the download"
    (c.live_receipt = None
     && C.known_at C.On_live_receipt noon c = C.No_evidence
     && C.known_at C.On_observed_dissemination noon c = C.Maybe_by
     && C.known_at C.On_observed_dissemination (utc "2026-12-20T00:00:00Z") c = C.Known_by
    );
  let c =
    one
      (filing 1)
      [ accepted 1 "2025-08-14 16:05:12"
      ; absent 1 "2025-08-14T20:06:00Z"
      ; absent 1 "2025-08-14T20:04:00Z"
      ; present 1 "2025-08-14T20:07:00Z"
      ; present 1 "2025-08-14T20:09:00Z"
      ; absent 1 "2025-08-15T20:09:00Z"
      ; received 1 "2025-08-14T20:08:00Z"
      ]
  in
  expect
    "polls bracket release; a filing that rolled off the list later changes nothing"
    (D.not_before c.dissemination = Some (utc "2025-08-14T20:06:00Z", D.Seen_in_listing)
     && D.not_after c.dissemination = Some (utc "2025-08-14T20:07:00Z", D.Seen_in_listing)
     && D.observed_only c.dissemination
     && c.problems = []);
  let c =
    one
      (filing 1)
      [ accepted 1 "2025-08-14 16:05:12"
      ; received 1 "2025-08-14T20:05:30Z"
      ; absent 1 "2025-08-14T20:06:00Z"
      ; present 1 "2025-08-14T20:07:00Z"
      ]
  in
  expect
    "bytes in hand beat a listing that lagged"
    (has C.Listing_behind_receipt c
     && D.not_after c.dissemination
        = Some (utc "2025-08-14T20:05:30Z", D.Not_after_receipt)
     && C.known_at C.On_live_receipt (utc "2025-08-14T20:05:30Z") c = C.Known_by)
;;

let policies () =
  let on ?(filed = "2025-08-14") s =
    let c = one ~policy:evening (filing ~filed 1) [ accepted 1 s ] in
    Option.map
      (fun d -> Option.map fst (D.not_before d), Option.map fst (D.not_after d))
      c.assumed
  in
  let is lo hi = Some (Some (utc lo), Some (utc hi)) in
  expect
    "a daytime filing is assumed public within the delay"
    (on "2025-08-14 16:05:12" = is "2025-08-14T20:05:12Z" "2025-08-14T20:15:12Z");
  expect
    "a Friday evening filing dated Monday waits for Monday's release"
    (on ~filed:"2025-08-18" "2025-08-15 18:01:00"
     = is "2025-08-18T10:00:00Z" "2025-08-18T10:10:00Z");
  expect
    "the cutoff second itself is in time"
    (on "2025-08-14 17:30:00" = is "2025-08-14T21:30:00Z" "2025-08-14T21:40:00Z");
  expect
    "an evening filing with that day's date breaks the rule, so nothing is assumed"
    (on "2025-08-14 17:30:01" = None
     && has
          C.Assumption_contradicted
          (one ~policy:evening (filing 1) [ accepted 1 "2025-08-14 17:30:01" ]));
  let c =
    one
      ~policy:evening
      (filing ~filed:"2025-08-15" 1)
      [ accepted 1 "2025-08-14 18:00:00"; received 1 "2025-08-14T22:30:00Z" ]
  in
  expect
    "a receipt the night before contradicts the rule and removes only the assumption"
    (has C.Assumption_contradicted c
     && c.assumed = None
     && C.known_at C.On_assumed_dissemination (utc "2025-08-16T00:00:00Z") c
        = C.No_evidence
     && C.known_at C.On_live_receipt (utc "2025-08-16T00:00:00Z") c = C.Known_by);
  let c = one ~policy:evening (filing 1) [ accepted 1 "2025-08-14 16:05:12" ] in
  expect
    "an assumed bound says so and never enters the observed one"
    (D.observed_only c.dissemination && not (D.observed_only (Option.get c.assumed)));
  expect
    "policies are read whole or refused"
    (R.policy_of_string "name=evening,cutoff=17:30,release=06:00,delay=600" = Ok evening
     && List.for_all
          (fun s -> refused (R.policy_of_string s))
          [ ""
          ; "name=x"
          ; "name=x,cutoff=17:30,release=06:00"
          ; "name=x,cutoff=24:00,release=06:00,delay=1"
          ; "name=x,cutoff=1730,release=06:00,delay=1"
          ; "name=x,cutoff=17:30,release=06:00,delay=-1"
          ; "name=,cutoff=17:30,release=06:00,delay=1"
          ; "name=x,cutoff=17:30,release=06:00,delay=1,delay=2"
          ])
;;

(* --- Disagreement and doubt ----------------------------------------------------------------------------- *)

let conflicts () =
  let c =
    one
      (filing 1)
      [ accepted 1 "2025-08-14 16:05:12"
      ; accepted ~source:C.Submissions_api 1 "2025-08-14 12:05:12"
      ]
  in
  expect
    "two acceptance times are a conflict, and no clock answers"
    ((match c.acceptance with
      | C.Conflicting [ _; _ ] -> true
      | _ -> false)
     && List.for_all
          (fun b -> C.known_at b max_int c = C.No_evidence)
          [ C.On_live_receipt
          ; C.On_observed_dissemination
          ; C.On_assumed_dissemination
          ; C.On_acceptance_as_if_public
          ]);
  let flagged p e = has p (one (filing 1) e) in
  let good = accepted 1 "2025-08-14 16:05:12" in
  expect
    "acceptance after the filing date"
    (flagged C.Acceptance_after_filing_date [ accepted 1 "2025-08-15 00:00:01" ]);
  expect
    "acceptance over a week before the filing date"
    (flagged C.Acceptance_long_before_filing_date [ accepted 1 "2025-08-06 23:59:59" ]
     && not
          (flagged
             C.Acceptance_long_before_filing_date
             [ accepted 1 "2025-08-07 00:00:00" ]));
  expect
    "another filer, form or date under the same accession"
    (flagged C.Cik_mismatch [ good; evidence ~ciks:[ "0000001002" ] 1 ]
     && (not
           (flagged
              C.Cik_mismatch
              [ good; evidence ~ciks:[ "0000001002"; "0000001001" ] 1 ]))
     && flagged C.Form_mismatch [ good; evidence ~form:"13F-HR/A" 1 ]
     && flagged C.Filing_date_mismatch [ good; evidence ~filing_date:"2025-08-13" 1 ]);
  expect
    "a receipt or a listing before acceptance"
    (flagged C.Received_before_acceptance [ good; received 1 "2025-08-14T20:05:11Z" ]
     && flagged C.Listed_before_acceptance [ good; present 1 "2025-08-14T20:05:11Z" ]);
  expect
    "two receipts of different bytes"
    (flagged
       C.Bytes_differ
       [ good
       ; received ~sha:"a" 1 "2025-08-14T21:00:00Z"
       ; received ~sha:"b" 1 "2025-08-14T22:00:00Z"
       ]);
  let j = C.join [ filing 1 ] [ accepted 2 "2025-08-14 16:05:12" ] in
  expect
    "evidence for another accession is counted, not joined"
    (j.orphans = 1 && has C.Acceptance_missing (List.hd j.clocks));
  raises "a repeated accession" (fun () -> C.join [ filing 1; filing 1 ] [])
;;

let histories () =
  let h ?policy filings evidence =
    match C.histories (C.join ?policy filings evidence) with
    | [ h ] -> h
    | _ -> assert false
  in
  let accept = C.On_acceptance_as_if_public in
  let a1 = accepted 1 "2025-08-14 10:00:00"
  and a2 = accepted 2 "2025-08-13 10:00:00" in
  let filings = [ filing 1; filing ~filed:"2025-08-13" 2 ] in
  expect
    "the first original follows the clock, not the accession number"
    (C.first_original accept (h filings [ a1; a2 ]) = C.Original (acc 2));
  expect
    "originals of the same second, or one with no time, stay unordered"
    (C.first_original
       accept
       (h [ filing 1; filing 2 ] [ a1; accepted 2 "2025-08-14 10:00:00" ])
     = C.Unordered_originals [ acc 1; acc 2 ]
     && C.first_original accept (h filings [ a1 ])
        = C.Unordered_originals [ acc 1; acc 2 ]);
  (* Accepted ten minutes apart on a Friday evening, both released on Monday: order is lost on release. *)
  let w = h filings [ a2; received ~kind:C.Receipt.Backfill 1 "2025-10-01T00:00:00Z" ] in
  let released = received ~kind:C.Receipt.Backfill 2 "2025-09-01T00:00:00Z" in
  let w' = h filings [ a2; a1; released ] in
  let at = utc "2025-09-02T00:00:00Z" in
  expect
    "an original that may have come first keeps the known one from being called first"
    ((C.as_of accept at w).original = C.Unordered_originals [ acc 2; acc 1 ]
     && (C.as_of C.On_observed_dissemination at w').original
        = C.Unordered_originals [ acc 2; acc 1 ]
     && (C.as_of C.On_observed_dissemination at w').maybe = [ acc 1 ]);
  let friday n s = filing ~filed:"2025-08-18" n, accepted n s in
  let f1, e1 = friday 1 "2025-08-15 18:00:00"
  and f2, e2 = friday 2 "2025-08-15 18:10:00" in
  let w = h ~policy:evening [ f1; f2 ] [ e1; e2 ] in
  expect
    "acceptance orders two evening filings that their release does not"
    (C.first_original accept w = C.Original (acc 1)
     && C.first_original C.On_assumed_dissemination w
        = C.Unordered_originals [ acc 1; acc 2 ]);
  let amend = filing ~form:"13F-HR/A" ~number:"1" ~filed:"2025-08-20" 3
  and a3 = accepted 3 "2025-08-20 09:00:00" in
  let w = h (amend :: filings) [ a1; a2; a3 ] in
  let at s = C.as_of accept (utc s) w in
  expect
    "an amendment is unknown until its own time"
    (at "2025-08-20T12:59:59Z"
     = { C.original = C.Original (acc 2)
       ; amendments = []
       ; maybe = []
       ; order_uncertain = false
       }
     && at "2025-08-20T13:00:00Z"
        = { C.original = C.Original (acc 2)
          ; amendments = [ acc 3 ]
          ; maybe = []
          ; order_uncertain = false
          });
  let w = h (amend :: filings) [ a1; a2 ] in
  expect
    "an amendment without a time never borrows the original's"
    ((C.as_of accept (utc "2025-10-01T00:00:00Z") w).amendments = []
     && (C.as_of accept (utc "2025-10-01T00:00:00Z") w).maybe = [ acc 3 ]);
  let early = accepted 3 "2025-08-13 09:00:00" in
  let amend_early = { amend with C.f_filing_date = "2025-08-13" } in
  expect
    "an amendment ahead of every original is marked"
    (C.as_of
       accept
       (utc "2025-10-01T00:00:00Z")
       (h (amend_early :: filings) [ a1; a2; early ]))
      .order_uncertain;
  let second = filing ~form:"13F-HR/A" ~number:"1" ~filed:"2025-08-21" 4 in
  expect
    "a repeated amendment number is marked"
    (C.as_of
       accept
       (utc "2025-10-01T00:00:00Z")
       (h (second :: amend :: filings) [ a1; a2; a3; accepted 4 "2025-08-21 09:00:00" ]))
      .order_uncertain;
  let notice = filing ~form:"13F-NT" ~filed:"2025-08-01" 5 in
  expect
    "a notice is never the original"
    (C.first_original
       accept
       (h (notice :: filings) [ a1; a2; accepted 5 "2025-08-01 09:00:00" ])
     = C.Original (acc 2))
;;

(* Whatever is known on one clock is known on every looser one, and nothing becomes unknown with time. *)
let ordering () =
  let rng = Random.State.make [| 26 |] in
  let pick n = Random.State.int rng n in
  let base = utc "2025-08-10T00:00:00Z" in
  let ok = ref true
  and seen = ref 0 in
  for _ = 1 to 3000 do
    let at = base + pick 600000 in
    let a = get (C.Acceptance.of_utc (T.iso_of_utc at)) in
    let day, _ = C.Acceptance.eastern a in
    let filed = if pick 3 = 0 then "2025-08-18" else day in
    let filed = Stdlib.max filed day in
    let e = [ evidence ~claim:(C.Accepted a) 1 ] in
    let receipt = at + pick 200000 in
    let e = if pick 2 = 0 then received 1 (T.iso_of_utc receipt) :: e else e in
    let e = if pick 2 = 0 then present 1 (T.iso_of_utc (at + pick 200000)) :: e else e in
    let c = one ~policy:evening (filing ~filed 1) e in
    let t = base + pick 900000 in
    let known b t = C.known_at b t c = C.Known_by in
    let implies a b = (not a) || b in
    incr seen;
    if
      not
        (implies (known C.On_live_receipt t) (known C.On_observed_dissemination t)
         && implies
              (known C.On_observed_dissemination t)
              (known C.On_acceptance_as_if_public t)
         && implies
              (known C.On_assumed_dissemination t)
              (known C.On_acceptance_as_if_public t)
         && List.for_all
              (fun b -> implies (known b t) (known b (t + pick 100000)))
              [ C.On_live_receipt
              ; C.On_observed_dissemination
              ; C.On_assumed_dissemination
              ])
    then ok := false
  done;
  expect
    "receipt implies release implies acceptance, in 3,000 worlds"
    (!ok && !seen = 3000)
;;

(* --- Files ---------------------------------------------------------------------------------------------- *)

let sgml
      ?(form = "13F-HR")
      ?(cik = "0000001001")
      ?(filed = "20250814")
      ?(at = "20250814160512")
      ?(tail = "")
      n
  =
  Printf.sprintf
    "<SEC-DOCUMENT>%s.txt : %s\r\n\
     <SEC-HEADER>%s.hdr.sgml : %s\r\n\
     <ACCEPTANCE-DATETIME>%s\r\n\
     ACCESSION NUMBER:\t\t%s\r\n\
     CONFORMED SUBMISSION TYPE:\t%s\r\n\
     CONFORMED PERIOD OF REPORT:\t20250630\r\n\
     FILED AS OF DATE:\t\t%s\r\n\
     \r\n\
     FILER:\r\n\
     \r\n\
     \tCOMPANY DATA:\t\r\n\
     \t\tCENTRAL INDEX KEY:\t\t\t%s\r\n\
     </SEC-HEADER>\r\n\
     %s"
    (acc n)
    filed
    (acc n)
    filed
    at
    (acc n)
    form
    filed
    cik
    tail
;;

let api ?(cik = {|"1001"|}) ?(wrap = true) rows =
  let column f = String.concat "," (List.map (fun r -> "\"" ^ f r ^ "\"") rows) in
  let t =
    Printf.sprintf
      {|{"accessionNumber":[%s],"filingDate":[%s],"reportDate":[%s],"acceptanceDateTime":[%s],"form":[%s],"size":[%s]}|}
      (column (fun (n, _, _, _) -> acc n))
      (column (fun (_, d, _, _) -> d))
      (column (fun _ -> "2025-06-30"))
      (column (fun (_, _, t, _) -> t))
      (column (fun (_, _, _, f) -> f))
      (String.concat "," (List.map (fun _ -> "1") rows))
  in
  if wrap
  then Printf.sprintf {|{"cik":%s,"filings":{"recent":%s,"files":[]}}|} cik t
  else t
;;

let sources () =
  let h = get (S.header ~name:"h" (sgml 1)) in
  expect
    "a labelled header"
    (h.accession = acc 1
     && h.ciks = [ "0000001001" ]
     && h.form = Some "13F-HR"
     && h.period = Some "2025-06-30"
     && h.filing_date = Some "2025-08-14"
     && h.claim = Some (C.Accepted (eastern "2025-08-14 16:05:12")));
  let tagged =
    "<SUBMISSION>\n\
     <ACCESSION-NUMBER>0009999999-25-000001\n\
     <TYPE>13F-HR\n\
     <PERIOD>20250630\n\
     <FILING-DATE>20250814\n\
     <ACCEPTANCE-DATETIME>20250814160512\n\
     <FILER>\n\
     <CIK>0000001001\n\
     <DOCUMENT>\n\
     <TYPE>INFORMATION TABLE\n"
  in
  expect "a tagged header reads the same" (S.header ~name:"h" tagged = Ok h);
  expect
    "a header quoted inside a document adds nothing"
    (S.header ~name:"h" (sgml ~tail:(sgml ~at:"20250101000000" 2) 1) = Ok h);
  expect
    "no end of header, two accessions, a bad time or a protected date"
    (List.for_all
       (fun t -> refused (S.header ~name:"h" t))
       [ "<SEC-HEADER>\nACCESSION NUMBER: 0009999999-25-000001\n"
       ; "ACCESSION NUMBER: 0009999999-25-000001\n\
          ACCESSION NUMBER: 0009999999-25-000002\n\
          </SEC-HEADER>"
       ; sgml ~at:"20250309023000" 1
       ; sgml ~filed:"20261101" 1
       ; sgml ~at:"20261101000000" 1
       ]);
  let rows =
    [ 1, "2025-08-14", "2025-08-14T16:05:12.000Z", "13F-HR"
    ; 2, "2025-08-14", "2025-08-14T16:05:12.000Z", "8-K"
    ]
  in
  let read ?cik ?wrap ?(rows = rows) zone =
    S.submissions_api ~zone ?cik ~name:"a" (api ?wrap rows)
  in
  let claim zone =
    match read zone with
    | Ok [ e ] -> e.claim
    | _ -> None
  in
  expect
    "the API's Z is read as told, and as neither until told"
    (claim S.Utc = Some (C.Accepted (eastern "2025-08-14 12:05:12"))
     && claim S.Eastern_marked_z = Some (C.Accepted (eastern "2025-08-14 16:05:12"))
     && claim S.Undecided
        = Some
            (C.Accepted_undecided
               { as_utc = Some (eastern "2025-08-14 12:05:12")
               ; as_eastern = Some (eastern "2025-08-14 16:05:12")
               }));
  let j = C.join [ filing 1 ] (get (read S.Undecided)) in
  expect
    "an undecided time supports no acceptance"
    (has C.Acceptance_zone_undecided (List.hd j.clocks)
     && (List.hd j.clocks).acceptance = C.Missing);
  let j = C.join [ filing 1 ] (h :: get (read S.Undecided)) in
  expect
    "headers show which reading of Z is right"
    (j.zone = { C.compared = 1; utc_matches = 0; eastern_matches = 1; neither = 0 });
  let j = C.join [ filing 1 ] (h :: get (read S.Utc)) in
  expect "the wrong reading is a conflict" (has C.Acceptance_conflict (List.hd j.clocks));
  expect
    "an older page needs its CIK, and a given one must agree"
    (refused (read ~wrap:false S.Utc)
     && Result.is_ok (read ~wrap:false ~cik:"1001" S.Utc)
     && refused (read ~cik:"1002" S.Utc));
  expect
    "unequal columns, a protected row, and text that is not JSON"
    (refused
       (S.submissions_api
          ~zone:S.Utc
          ~name:"a"
          {|{"cik":"1","filings":{"recent":{"accessionNumber":["0009999999-25-000001"],"filingDate":[],"reportDate":[],"acceptanceDateTime":[],"form":[]}}}|})
     && refused
          (read ~rows:[ 1, "2026-11-16", "2026-11-16T16:05:12.000Z", "13F-HR" ] S.Utc)
     && refused (S.submissions_api ~zone:S.Utc ~name:"a" "<html>"));
  let index rows =
    "Description: Master Index\n\n\
     CIK|Company Name|Form Type|Date Filed|Filename\n\
     --------\n"
    ^ String.concat "\n" rows
    ^ "\n"
  in
  let row =
    "1001|INVENTED A/B CO|13F-HR|2025-08-14|edgar/data/1001/0009999999-25-000001.txt"
  in
  (match
     S.master_index ~name:"i" (index [ row; "7|X|10-K|2025-08-14|edgar/data/7/x.txt" ])
   with
   | Ok [ e ] ->
     expect
       "an index row gives a date and a filer, no time"
       (e.accession = acc 1
        && e.ciks = [ "0000001001" ]
        && e.filing_date = Some "2025-08-14"
        && e.claim = None)
   | _ -> expect "an index row gives a date and a filer, no time" false);
  expect
    "an index without its header line, a broken row, a protected date"
    (refused (S.master_index ~name:"i" (row ^ "\n"))
     && refused (S.master_index ~name:"i" (index [ row ^ "|more" ]))
     && refused
          (S.master_index
             ~name:"i"
             (index [ "1001|X|13F-HR|20261116|edgar/data/1001/0009999999-26-000001.txt" ]))
    );
  let log rows =
    S.own_log
      ~name:"l"
      (String.concat "\n" ("ACCESSION_NUMBER\tEVENT\tAT_UTC\tCHANNEL\tSHA256" :: rows))
  in
  let sha = String.make 64 'a' in
  let line ?(sha = sha) event at = String.concat "\t" [ acc 1; event; at; "atom"; sha ] in
  expect
    "a backfill may be dated in the protected window; nothing live may"
    (Result.is_ok (log [ line "backfilled" "2026-12-20T00:00:00Z" ])
     && refused (log [ line "received" "2026-12-20T00:00:00Z" ])
     && refused (log [ line ~sha:"" "listed_present" "2026-11-01T04:00:00Z" ])
     && Result.is_ok (log [ line ~sha:"" "listed_present" "2026-11-01T03:59:59Z" ]));
  expect
    "a receipt needs its hash, a listing has none, events are named"
    (refused (log [ line ~sha:"" "received" "2025-08-14T21:00:00Z" ])
     && refused (log [ line "listed_absent" "2025-08-14T21:00:00Z" ])
     && refused (log [ line "seen" "2025-08-14T21:00:00Z" ])
     && refused (log [ line "received" "2025-08-14T21:00:00Z" ^ "\textra" ]));
  expect
    "each assumption has a question and a consequence"
    (List.for_all
       (fun (a : S.assumption) -> a.question <> "" && a.if_wrong <> "" && a.assumed <> "")
       S.assumptions
     && List.length
          (List.sort_uniq
             compare
             (List.map (fun (a : S.assumption) -> a.id) S.assumptions))
        = List.length S.assumptions)
;;

(* --- The command, and what the existing reader makes of its export --------------------------------------- *)

let member k = Yojson.Safe.Util.member k

let whole_path () =
  let d = tmp_dir () in
  let p = Filename.concat d in
  let sets = p "set" in
  Unix.mkdir sets 0o755;
  let tsv name rows =
    write_file (Filename.concat sets name) (String.concat "\n" rows ^ "\n")
  in
  let filed =
    [ 1, "14-AUG-2025"; 2, "15-AUG-2025"; 3, "14-AUG-2025"; 4, "14-AUG-2025" ]
  in
  tsv
    "SUBMISSION.tsv"
    ("ACCESSION_NUMBER\tFILING_DATE\tSUBMISSIONTYPE\tCIK\tPERIODOFREPORT"
     :: List.map
          (fun (n, f) ->
             Printf.sprintf "%s\t%s\t13F-HR\t%d\t30-JUN-2025" (acc n) f (1000 + n))
          filed);
  tsv
    "COVERPAGE.tsv"
    ("ACCESSION_NUMBER\tREPORTCALENDARORQUARTER\tISAMENDMENT\tAMENDMENTNO\tAMENDMENTTYPE\tFILINGMANAGER_NAME\tREPORTTYPE\tFORM13FFILENUMBER\tCRDNUMBER\tADDITIONALINFORMATION"
     :: List.map
          (fun (n, _) ->
             Printf.sprintf
               "%s\t30-JUN-2025\tN\t\t\tINVENTED\t13F HOLDINGS REPORT\t028-%05d\t%d\t"
               (acc n)
               n
               n)
          filed);
  tsv
    "INFOTABLE.tsv"
    ("ACCESSION_NUMBER\tINFOTABLE_SK\tNAMEOFISSUER\tTITLEOFCLASS\tCUSIP\tFIGI\tVALUE\tSSHPRNAMT\tSSHPRNAMTTYPE\tPUTCALL\tINVESTMENTDISCRETION\tOTHERMANAGER\tVOTING_AUTH_SOLE\tVOTING_AUTH_SHARED\tVOTING_AUTH_NONE"
     :: List.map
          (fun (n, _) ->
             Printf.sprintf
               "%s\t%d\tINVENTED CO\tCOM\t%08dX\t\t1\t100\tSH\t\tSOLE\t\t100\t0\t0"
               (acc n)
               n
               n)
          filed);
  let extract ?receipts name =
    Unix.mkdir (p name) 0o755;
    ignore (X.run ?receipts ~out:(p name) [ sets ]);
    let ic = open_in_bin (Filename.concat (p name) "submissions.tsv") in
    let s =
      T.load_submissions (T.source_of_channel ic) ~on_exclusion:(fun _ -> assert false)
    in
    close_in ic;
    List.map (fun (s : T.submission) -> s.accession, s.availability) (T.submission_list s)
  in
  let plain = extract "x0" in
  let headers = p "headers" in
  Unix.mkdir headers 0o755;
  let head ?at ?filed n =
    write_file
      (Filename.concat headers (acc n ^ ".txt"))
      (sgml ?at ?filed ~cik:(Printf.sprintf "%010d" (1000 + n)) n)
  in
  head 1;
  head ~at:"20250814183000" ~filed:"20250815" 2;
  head 3;
  write_file
    (p "log.tsv")
    (String.concat
       "\n"
       [ "ACCESSION_NUMBER\tEVENT\tAT_UTC\tCHANNEL\tSHA256"
       ; String.concat
           "\t"
           [ acc 1; "received"; "2025-08-14T20:30:00Z"; "atom"; String.make 64 'a' ]
       ; String.concat
           "\t"
           [ acc 3; "backfilled"; "2026-12-20T00:00:00Z"; "archive"; String.make 64 'b' ]
       ]);
  let run ?export name =
    Unix.mkdir (p name) 0o755;
    let r =
      R.run
        { R.submissions = Filename.concat (p "x0") "submissions.tsv"
        ; headers = [ headers ]
        ; api = []
        ; index = []
        ; log = Some (p "log.tsv")
        ; zone = S.Undecided
        ; policy = Some evening
        ; export
        }
        ~out:(p name)
    in
    r, Filename.concat (p name) "receipts.tsv"
  in
  let basis l n = (List.assoc (acc n) l : T.availability).basis in
  expect
    "without times every filing rests on its date"
    (List.for_all (fun n -> basis plain n = T.Filing_date_proxy) [ 1; 2; 3; 4 ]);
  let r, receipts = run ~export:R.Live_receipts "c1" in
  let live = extract ~receipts "x1" in
  expect
    "exported receipts: only the live one is a point, and no acceptance or backfill \
     takes its place"
    (basis live 1 = T.Local_receipt
     && List.for_all (fun n -> basis live n = T.Filing_date_proxy) [ 2; 3; 4 ]
     && member "left_out" (member "export" r) = `Int 3);
  let r, receipts = run ~export:R.Acceptance_as_if_public "c2" in
  let optimistic = extract ~receipts "x2" in
  expect
    "exported acceptance carries no receipt, and a filing without one keeps its date"
    (List.for_all (fun n -> basis optimistic n = T.Edgar_acceptance) [ 1; 2; 3 ]
     && basis optimistic 4 = T.Filing_date_proxy
     && (List.assoc (acc 2) optimistic).hi = utc "2025-08-14T22:30:00Z");
  let early = member "acceptance_read_as_release" r in
  expect
    "the report says how early acceptance would be"
    (member "filings" early = `Int 3
     && member "assumed_public_on_a_later_eastern_day" early = `Int 1
     && member "seconds_longest" early = `Int 42000);
  let r, receipts = run "c3" in
  expect
    "nothing is exported unless asked"
    ((not (Sys.file_exists receipts)) && member "export" r = `Null);
  let again, _ = run "c4" in
  expect "the same inputs give the same report" (r = again);
  raises "an output is never replaced" (fun () ->
    R.run
      { R.submissions = Filename.concat (p "x0") "submissions.tsv"
      ; headers = []
      ; api = []
      ; index = []
      ; log = None
      ; zone = S.Undecided
      ; policy = None
      ; export = None
      }
      ~out:(p "c4"));
  let command args =
    Sys.command
      (Filename.quote_command "./mm13fclock.exe" args ~stdout:(p "o") ~stderr:(p "e"))
  in
  Unix.mkdir (p "c5") 0o755;
  let sub = Filename.concat (p "x0") "submissions.tsv" in
  expect
    "the command writes, and refuses a time zone it was not given"
    (command [ "build"; "--submissions"; sub; "--headers"; headers; "--out"; p "c5" ] = 0
     && command [ "build"; "--submissions"; sub; "--headers"; headers; "--out"; p "c5" ]
        = 2
     && command [ "build"; "--api-zone"; "est" ] = 2
     && command [ "questions" ] = 0
     && contains (read_file (p "o")) "api_zone"
     && command [] = 2)
;;

let () =
  times ();
  separation ();
  policies ();
  conflicts ();
  histories ();
  ordering ();
  sources ();
  whole_path ();
  finish ()
;;

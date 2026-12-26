(* Cover pages: titles, vanished series, late filings and refusals. Every filer,
   title and symbol is invented. *)

open Pref_ledger
open Pref_screen
module C = Pref_cover

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  print_endline ("  ok " ^ name)
;;

let () =
  let is title kind converts =
    expect
      title
      (match C.classify title with
       | Some c -> c.kind = kind && c.converts = converts
       | None -> false)
  in
  let unrelated title = expect title (C.classify title = None) in
  let p = Some Preferred in
  is "6.20% Series A Cumulative Redeemable Preferred Stock, $0.01 par value" p None;
  is
    "Depositary Shares, each representing 1/1,000th of a share of 5% Preferred Stock"
    p
    None;
  is "Depositary Shares, each representing a 1/1,000th interest in Series K" None None;
  is "7.00% Mandatory Convertible Preferred Stock, Series B" p (Some true);
  is "Non-Convertible Preference Shares" p (Some false);
  is
    "Series A Junior Participating Preferred Stock Purchase Rights"
    (Some Other_security)
    None;
  is "Guarantee of 6% Preferred Stock of Acme Capital" (Some Other_security) None;
  is "7.5% Trust Preferred Securities" (Some Trust_preferred) None;
  is "6.25% Junior Subordinated Notes due 2060" (Some Exchange_traded_debt) None;
  is "8% Series A Preferred Units" None None;
  unrelated "Common Stock, $0.01 par value";
  unrelated "Common Shares of Beneficial Interest, Series A";
  unrelated "American Depositary Shares, each representing one ordinary share";
  expect
    "non-cumulative isn't read as cumulative"
    (Option.map
       (fun c -> c.C.cumulative)
       (C.classify "5% Non-Cumulative Perpetual Preferred Stock")
     = Some (Some false))
;;

let sub_header = "adsh\tcik\tname\tsic\tform\taccepted"
let txt_header = "adsh\ttag\tversion\tddate\tdimh\tcoreg\tvalue"

let sub adsh cik ?(form = "10-Q") at =
  String.concat "\t" [ adsh; cik; "FILER " ^ cik; "6798"; form; at ]
;;

let security adsh ?(dim = "0x1") ?(coreg = "") ?symbol title =
  let row tag value =
    String.concat "\t" [ adsh; tag; "dei/2025"; "20260630"; dim; coreg; value ]
  in
  [ row "Security12bTitle" title; row "SecurityExchangeName" "NYSE" ]
  @
  match symbol with
  | None -> []
  | Some s -> [ row "TradingSymbol" s ]
;;

let file name rows =
  let rest = ref rows in
  { C.name
  ; sha256 = String.make 64 'b'
  ; next =
      (fun () ->
        match !rest with
        | [] -> None
        | x :: xs ->
          rest := xs;
          Some x)
  }
;;

let read subs txts =
  C.read
    [ file "sub.tsv" (sub_header :: subs), file "txt.tsv" (txt_header :: List.concat txts)
    ]
;;

let ok = function
  | Ok x -> x
  | Error e -> failwith ("FAIL " ^ e)
;;

let count_on facts d = count (of_facts facts) provisional Any_par ~on:(day d)

let () =
  let pref = "6% Series A Preferred Stock" in
  let subs =
    [ sub "a-1" "1" "2026-02-10 16:10:00.0"
    ; sub "a-2" "1" "2026-05-08 16:10:00.0"
    ; sub "b-1" "2" "2026-05-08 17:45:00.0" (* a Friday evening *)
    ; sub "c-1" "3" ~form:"10-Q/A" "2026-05-08 12:00:00.0"
    ; sub "d-1" "4" "2026-10-30 18:00:00.0"
    ; sub "e-1" "5" "2026-05-08 12:00:00.0"
    ; sub "f-1" "6" ~form:"8-K" "2026-05-08 12:00:00.0"
    ]
  in
  let txts =
    [ security "a-1" ~dim:"0x1" ~symbol:"ACM PRA" pref
    ; security "a-1" ~dim:"0x2" ~symbol:"ACM PRB" "7% Series B Preferred Stock"
    ; security "a-1" ~dim:"0x3" ~symbol:"ACM" "Common Stock"
    ; security "a-2" ~dim:"0x9" ~symbol:"ACM PRA" pref
    ; security "b-1" ~symbol:"BLT-PA" pref
    ; security "c-1" ~symbol:"CCC-PA" pref
    ; security "d-1" ~symbol:"DDD-PA" pref
    ; security "e-1" ~dim:"0x1" ~coreg:"SubCo" ~symbol:"EEE-PA" pref
    ; security "e-1" ~dim:"0x2" ~symbol:"EEE-PB" pref
    ; security "f-1" ~symbol:"FFF-PA" pref
    ]
  in
  let facts, s = ok (read subs txts) in
  expect
    "counts of what was read and left out"
    (s
     = { C.reports = 4
       ; reports_with_titles = 4
       ; amendments = 1
       ; after_cutoff = 1
       ; preferred = 6
       ; unclear = 0
       });
  expect
    "facts pass the ledger's own reader"
    (List.for_all (fun f -> parse (print f) = Ok f) facts);
  let status_of d k = status (of_facts facts) provisional Any_par ~on:(day d) k in
  let gone = function
    | Excluded Not_listed -> true
    | _ -> false
  in
  expect
    "a series named in February and dropped in May was there in March"
    (match status_of "2026-03-02" "1/ACMPRB" with
     | Undecided gaps -> not (List.mem_assoc "listing" gaps)
     | _ -> false);
  expect "and is gone after the May report" (gone (status_of "2026-05-11" "1/ACMPRB"));
  expect
    "its sibling stays"
    (match status_of "2026-05-11" "1/ACMPRA" with
     | Undecided _ -> true
     | _ -> false);
  let known k =
    List.fold_left
      (fun acc (f : fact) -> if f.entity = Series k then min acc f.known else acc)
      max_int
      facts
  in
  let at s =
    match Hl_flow_shock.ms_of_iso s with
    | Some x -> x
    | None -> failwith s
  in
  expect
    "a February acceptance is read in winter time"
    (known "1/ACMPRA" = at "2026-02-10T21:10:00Z");
  expect
    "a Friday 17:45 report is public on Monday at 06:00"
    (known "2/BLTPA" = at "2026-05-11T10:00:00Z");
  let c = count_on facts "2026-05-11" in
  expect
    "a co-registrant isn't an independent issuer"
    (c.filers.high = 4 && c.families.high = 3);
  expect
    "covers alone never prove a series eligible"
    (c.series.low = 0 && c.families.low = 0);
  expect
    "so they can fail the screen and can't pass it"
    (screen ~threshold:105 c.families = Below
     && screen ~threshold:3 c.families = Unresolved);
  (* The same reports in another order. *)
  let again, _ = ok (read (List.rev subs) (List.rev txts)) in
  expect "input order doesn't matter" (count_on again "2026-05-11" = c)
;;

let () =
  let pref = "6% Series A Preferred Stock" in
  let facts, s =
    ok
      (read
         [ sub "a-1" "1" "2026-02-10 16:10:00"; sub "a-2" "1" "2026-05-08 16:10:00" ]
         [ security "a-1" pref ])
  in
  expect
    "a report without tagged titles removes nothing"
    (s.reports_with_titles = 1
     && not (List.exists (fun f -> f.value = Listing Absent) facts));
  let refused name subs txts =
    expect ("refused: " ^ name) (Result.is_error (read subs txts))
  in
  refused "a row with a shifted column" [ sub "a" "1" "2026-02-10 16:10:00" ^ "\tx" ] [];
  refused "a time that doesn't parse" [ sub "a" "1" "02/10/2026" ] [];
  refused
    "one report listed twice"
    [ sub "a" "1" "2026-02-10 16:10:00"; sub "a" "1" "2026-02-10 16:10:00" ]
    [];
  expect
    "refused: a missing column, by name"
    (C.read [ file "sub.tsv" [ "adsh\tcik" ], file "txt.tsv" [ txt_header ] ]
     = Error "sub.tsv: no column name")
;;

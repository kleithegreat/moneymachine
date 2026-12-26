(* The N-PORT ledger on synthetic archives: nport_ingest.mli, nport_ledger.mli, nport_refs.mli. *)

open Support
module W = Nport_world
module I = Nport_ingest
module L = Nport_ledger
module R = Nport_refs
open Nport_io

let ( // ) = Filename.concat

let refuses name f =
  expect
    name
    (match f () with
     | _ -> false
     | exception Refused _ -> true)
;;

let clock s = known_at ~name:"test" ~line:0 s
let acc n = Printf.sprintf "0000000001-24-%06d" n

let report
      ?(form = "NPORT-P")
      ?(final = false)
      ?(cik = "77")
      n
      series
      report_date
      filed
      holdings
  =
  { W.accession = acc n; form; filed; report_date; series; cik; final; holdings }
;;

let archive root name ?first_id reports =
  let dir = root // name in
  W.write ?first_id ~dir (List.to_seq reports);
  dir
;;

let view ledger at =
  let out = ref [] in
  let cov =
    L.iter_as_of (L.open_dir ledger) ~at (fun s ->
      out
      := ( s.filing.series
         , s.filing.report_date
         , s.filing.accession
         , s.conflict
         , Array.to_list
             (Array.map (fun (h : L.holding) -> h.security, h.shares, h.lots) s.holdings)
         , s.filing.known_at )
         :: !out)
  in
  List.rev !out, cov
;;

let count manifest group reason =
  Yojson.Safe.Util.(manifest |> member group |> member reason |> to_int_option)
  |> Option.value ~default:0
;;

let () =
  (* Decimals *)
  let m = 1_000_000 in
  List.iter
    (fun (s, want) -> expect ("micro " ^ s) (micro s = want))
    [ "12", Some (12 * m, false)
    ; "12.5", Some (12_500_000, false)
    ; "12.50000000000000", Some (12_500_000, false)
    ; "0.0000019", Some (1, true)
    ; "1.0E7", Some (10_000_000 * m, false)
    ; "1.5e-1", Some (150_000, false)
    ; ".5", Some (500_000, false)
    ; "-3", Some (-3 * m, false)
    ; "0", Some (0, false)
    ; "000123", Some (123 * m, false)
    ; "", None
    ; "1,000", None
    ; "NaN", None
    ; "1e", None
    ; "99999999999999999999", None
    ];
  (* Clocks *)
  expect
    "a date is usable from the next Eastern midnight"
    (Thirteenf.iso_of_utc (clock "2024-05-30") = "2024-05-31T04:00:00Z");
  expect
    "winter offset"
    (Thirteenf.iso_of_utc (clock "2024-01-30") = "2024-01-31T05:00:00Z");
  expect
    "eastern date before midnight"
    (eastern_date (clock "2024-05-31T03:59:59Z") = "2024-05-30");
  expect
    "eastern date at midnight"
    (eastern_date (clock "2024-01-31T05:00:00Z") = "2024-01-31");
  expect
    "eastern date, winter"
    (eastern_date (clock "2024-01-31T04:59:59Z") = "2024-01-30");
  expect "days" (days_between "2024-02-28" "2024-03-01" = 2);
  refuses "protected date" (fun () -> clock "2026-11-01");
  refuses "protected second" (fun () -> clock "2026-11-01T04:00:00Z");
  refuses "junk time" (fun () -> clock "2024-05-31T3:00:00Z ")
;;

let () =
  (* The disk sort gives the same lines at any budget, with more runs than one merge takes. *)
  let dir = tmp_dir () in
  let lines = List.init 5000 (fun i -> string_of_int (i * 7919 mod 4001)) in
  let run budget =
    let s = Sort.create ~dir ~budget in
    List.iter (Sort.add s) lines;
    let out = ref [] in
    Sort.drain s (fun l -> out := l :: !out);
    List.rev !out
  in
  let want = List.sort compare lines in
  expect "sort in memory" (run 100_000_000 = want);
  expect "sort with 60 runs" (run 5_000 = want);
  expect "sort with 1,000 runs" (run 300 = want);
  expect "sort leaves no file" (Sys.readdir dir = [||])
;;

(* The first fixture. Fund 1: an amended quarter. Fund 2: closes. Fund 3: a quarter is missing. A fund without a
   series. Rows of every kind that is left out. *)
let a = "00000AAA1"
let b = "00000BBB2"
let c = "00000CCC3"
let s1 = "S000000001"
let s2 = "S000000002"
let s3 = "S000000003"

let q1 =
  [ report
      1
      s1
      "2024-03-31"
      "2024-05-29"
      W.[ stock a "1000"; stock b "2000"; stock a "5" ]
  ; report 2 s2 "2024-03-31" "2024-05-30" W.[ stock a "300" ]
  ; report 3 s3 "2024-03-31" "2024-05-30" W.[ stock c "10" ]
  ; report 4 "" "2024-03-31" "2024-05-30" W.[ stock c "7.25" ] ~cik:"4242"
  ]
;;

let q2 =
  [ report 11 s1 "2024-06-30" "2024-08-29" W.[ stock a "1100"; stock b "2100" ]
  ; report
      12
      s1
      "2024-06-30"
      "2024-10-07"
      W.[ stock a "1200"; stock b "2100" ]
      ~form:"NPORT-P/A"
  ; report 13 s2 "2024-06-30" "2024-08-29" W.[ stock a "150" ] ~final:true
  ; report 14 "S000000009" "2024-06-30" "2024-08-29" [] ~form:"NPORT-EX"
  ]
;;

let q3 =
  [ report 21 s1 "2024-09-30" "2024-11-29" W.[ stock a "1300" ]
  ; report 22 s3 "2024-09-30" "2024-11-29" W.[ stock c "20" ]
  ]
;;

let () =
  let root = tmp_dir () in
  let a1 = archive root "q1" q1
  and a2 = archive root "q2" q2
  and a3 = archive root "q3" q3 in
  let ledger = root // "ledger" in
  let m1 = I.run ~ledger a1 in
  let m2 = I.run ~ledger a2 in
  ignore (I.run ~ledger a3);
  expect "counts" Yojson.Safe.Util.(m1 |> member "holdings" |> to_int = 5);
  expect
    "exhibit-only form is left out by reason"
    (count m2 "filings_left_out" "form_not_public_nport" = 1);
  L.verify (L.open_dir ledger);
  (* What was public when *)
  let at0 = clock "2024-05-29" in
  expect "nothing before the sixtieth day" (view ledger at0 |> fst = []);
  let v, _ = view ledger (clock "2024-05-30") in
  expect "first quarter, four funds" (List.length v = 4);
  expect
    "lots of one security are added"
    (List.exists
       (fun (s, d, _, _, h, _) ->
          s = s1 && d = "2024-03-31" && h = [ a, 1005_000_000, 2; b, 2000_000_000, 1 ])
       v);
  expect
    "a fund without a series keeps its registrant's name and a fractional balance"
    (List.exists (fun (s, _, _, _, h, _) -> s = "CIK:4242" && h = [ c, 7_250_000, 1 ]) v);
  let balance at =
    List.find_map
      (fun (s, d, _, _, h, _) ->
         if s = s1 && d = "2024-06-30" then Some (List.hd h) else None)
      (fst (view ledger (clock at)))
  in
  expect "second quarter unseen the day before" (balance "2024-08-28" = None);
  expect "original in force" (balance "2024-08-29" = Some (a, 1100 * 1_000_000, 1));
  expect
    "original until the amendment's own day"
    (balance "2024-10-06" = Some (a, 1100 * 1_000_000, 1));
  expect "amendment afterwards" (balance "2024-10-07" = Some (a, 1200 * 1_000_000, 1));
  let _, cov = view ledger (clock "2024-10-01") in
  expect
    "coverage in October"
    (cov.series = 4
     && cov.closed = 1
     && cov.hidden = 3
     && cov.superseded = 0
     && cov.vanished = 0);
  let _, cov = view ledger (clock "2025-01-15") in
  expect
    "coverage in January: one missing quarter, two stale funds"
    (cov.missing_quarters = 1 && cov.vanished = 1 && cov.superseded = 1 && cov.hidden = 0);
  let latest = ref [] in
  ignore
    (L.iter_latest (L.open_dir ledger) ~at:(clock "2024-10-01") (fun s ~age_days ->
       latest := (s.filing.series, s.filing.report_date, age_days) :: !latest));
  expect
    "latest report of each fund, the closed one included, with its age"
    (List.rev !latest
     = [ "CIK:4242", "2024-03-31", 185
       ; s1, "2024-06-30", 94
       ; s2, "2024-06-30", 94
       ; s3, "2024-03-31", 185
       ]);
  refuses "protected clock" (fun () ->
    L.iter_as_of (L.open_dir ledger) ~at:(clock "2026-10-31" + 3600) ignore);
  (* Cutting the future changes nothing: a ledger that never received later filings answers the same. *)
  let all = q1 @ q2 @ q3 in
  List.iteri
    (fun i day ->
       let at = clock day in
       let public (r : W.report) =
         end_of_day (max r.filed (add_days r.report_date 60)) <= at
       in
       let l = root // Printf.sprintf "cut%d" i in
       ignore
         (I.run
            ~ledger:l
            (archive root (Printf.sprintf "cutq%d" i) (List.filter public all)));
       expect ("cut at " ^ day) (fst (view l at) = fst (view ledger at)))
    [ "2024-05-29"; "2024-05-30"; "2024-08-29"; "2024-10-06"; "2024-10-07"; "2025-03-01" ];
  (* Order of ingest, and a budget that spills after every few rows *)
  let l2 = root // "reversed" in
  List.iter (fun x -> ignore (I.run ~budget:600 ~ledger:l2 x)) [ a3; a2; a1 ];
  expect
    "ingest order and sort budget change no byte"
    (List.for_all
       (fun d ->
          List.for_all
            (fun f ->
               sha256_file (ledger // "segments" // d // f)
               = sha256_file (l2 // "segments" // d // f))
            [ "holdings.tsv"; "filings.tsv" ])
       (Array.to_list (Sys.readdir (ledger // "segments"))));
  (* No value column was copied anywhere *)
  let contains s sub =
    let n = String.length sub in
    let rec go i = i + n <= String.length s && (String.sub s i n = sub || go (i + 1)) in
    go 0
  in
  expect
    "no value, flow or return is in the ledger"
    (Array.for_all
       (fun d ->
          Array.for_all
            (fun f ->
               not
                 (contains
                    (In_channel.with_open_bin
                       (ledger // "segments" // d // f)
                       In_channel.input_all)
                    W.poison))
            (Sys.readdir (ledger // "segments" // d)))
       (Sys.readdir (ledger // "segments")));
  expect
    "the returns table is never opened"
    Yojson.Safe.Util.(
      m1
      |> member "members_never_opened"
      |> to_list
      = [ `String "MONTHLY_TOTAL_RETURN.TSV" ]);
  (* Refusals *)
  refuses "the same archive twice" (fun () -> I.run ~ledger a1);
  refuses "one accession in two archives" (fun () ->
    I.run ~ledger (archive root "overlap" [ List.hd q1; List.nth q3 1 ]));
  let before = Sys.readdir (ledger // "segments") in
  refuses "a filing date in the protected window" (fun () ->
    I.run ~ledger (archive root "late" [ report 90 s1 "2026-08-31" "2026-11-02" [] ]));
  refuses "a report date in the protected window" (fun () ->
    I.run ~ledger (archive root "late2" [ report 91 s1 "2026-12-31" "2026-10-02" [] ]));
  let early = root // "september_ledger" in
  let m =
    I.run
      ~ledger:early
      (archive
         root
         "september"
         [ report 92 s1 "2026-08-31" "2026-09-29" W.[ stock a "1" ]
         ; report 93 s2 "2026-09-15" "2026-09-29" W.[ stock a "1" ]
         ])
  in
  expect
    "a filing that becomes public inside the protected window is left out, not fatal"
    (count m "filings_left_out" "public_only_in_protected_window" = 1
     && List.length (fst (view early (clock "2026-10-30"))) = 1);
  expect
    "a refused archive leaves nothing behind"
    (Sys.readdir (ledger // "segments") = before);
  let seg = ledger // "segments" // (Sys.readdir (ledger // "segments")).(0) in
  let h = In_channel.with_open_bin (seg // "holdings.tsv") In_channel.input_all in
  let put s =
    Out_channel.with_open_bin (seg // "holdings.tsv") (fun oc -> output_string oc s)
  in
  put (String.sub h 0 (String.length h - 4));
  refuses "a short file" (fun () -> L.open_dir ledger);
  put (String.map (fun ch -> if ch = '0' then '1' else ch) h);
  refuses "an edited file of the same size" (fun () -> L.verify (L.open_dir ledger));
  put h;
  L.verify (L.open_dir ledger);
  Sys.mkdir (ledger // "segments" // ".partial-x-1") 0o755;
  expect "an interrupted ingest is ignored" (L.segments (L.open_dir ledger) = 3);
  (* A ZIP gives the same holdings as its folder *)
  W.pack ~dir:a1 ~zip:(root // "q1.zip");
  let lz = root // "zipped" in
  ignore (I.run ~ledger:lz (root // "q1.zip"));
  let lf = root // "folder" in
  ignore (I.run ~ledger:lf a1);
  let at = clock "2024-12-31" in
  expect "ZIP and folder agree" (fst (view lz at) = fst (view lf at));
  (* A list of series keeps closed funds that are on it *)
  Out_channel.with_open_bin (root // "series.tsv") (fun oc ->
    output_string oc ("SERIES\n" ^ s2 ^ "\n"));
  let ls = root // "listed" in
  let m = I.run ~series:(root // "series.tsv") ~ledger:ls a1 in
  expect
    "a series list limits the ledger and is counted"
    (count m "filings_left_out" "series_not_listed" = 3
     && count m "holdings_left_out" "filing_left_out" = 5
     && List.length (fst (view ls at)) = 1)
;;

let () =
  (* Rows that are left out, by reason, and identifiers *)
  let root = tmp_dir () in
  let row = W.stock a "10" in
  let isin cusip isin balance = { (W.stock cusip balance) with isin } in
  let rows =
    [ row
    ; { row with category = "DBT" }
    ; { row with unit_ = "PA" }
    ; { row with payoff = "Short" }
    ; { row with balance = "0" }
    ; isin "N/A" "US00000BBB20" "20" (* carries CUSIP b *)
    ; isin "000000000" "JP0000000009" "30"
    ]
  in
  let bad =
    [ { row with balance = "ten" }; { row with balance = "-4" }; W.stock "N/A" "40" ]
  in
  let l = root // "l" in
  let m =
    I.run
      ~ledger:l
      (archive
         root
         "x"
         [ report 1 s1 "2024-03-31" "2024-05-30" rows
         ; report 2 s2 "2024-03-31" "2024-05-30" (row :: bad)
         ])
  in
  let n = count m "holdings_left_out" in
  expect
    "left out by reason"
    (n "not_equity" = 1
     && n "not_in_shares" = 1
     && n "not_long" = 1
     && n "zero_balance" = 1
     && n "unreadable_balance" = 1
     && n "negative_long_balance" = 1
     && n "no_identifier" = 1);
  let v, _ = view l (clock "2024-06-30") in
  expect
    "a US ISIN becomes its CUSIP and a foreign one is kept"
    (match v with
     | (_, _, _, _, h, _) :: _ ->
       List.map (fun (s, n, _) -> s, n / 1_000_000) h
       = [ a, 10; b, 20; "JP0000000009", 30 ]
     | [] -> false);
  let unread = ref [] in
  ignore
    (L.iter_as_of (L.open_dir l) ~at:(clock "2024-06-30") (fun s ->
       unread := s.filing.unreadable_rows :: !unread));
  expect "unread rows stay on the filing" (List.rev !unread = [ 0; 3 ]);
  (* Conflicts. Two unlike originals: the first is kept and marked. Two amendments of one day: marked. *)
  let l = root // "conflict" in
  let r n filed ?form shares =
    report n s1 "2024-03-31" filed ?form [ W.stock a shares ]
  in
  ignore
    (I.run ~ledger:l (archive root "c" [ r 1 "2024-06-10" "1"; r 2 "2024-06-12" "2" ]));
  let get day =
    match fst (view l (clock day)) with
    | [ (_, _, acc, conflict, _, _) ] -> acc, conflict
    | _ -> "", false
  in
  expect "one original" (get "2024-06-10" = (acc 1, false));
  expect "a later unlike original does not replace it" (get "2024-06-12" = (acc 1, true));
  let l = root // "conflict2" in
  let form = "NPORT-P/A" in
  ignore
    (I.run
       ~ledger:l
       (archive
          root
          "c2"
          [ r 1 "2024-06-10" "1"
          ; r 2 "2024-06-12" ~form "2"
          ; r 3 "2024-06-12" ~form "3"
          ; r 4 "2024-06-14" ~form "4"
          ]));
  let get day =
    match fst (view l (clock day)) with
    | [ (_, _, acc, conflict, _, _) ] -> acc, conflict
    | _ -> "", false
  in
  expect "two amendments of one day are in doubt" (get "2024-06-12" = (acc 3, true));
  let readings = ref [] in
  ignore
    (L.iter_as_of (L.open_dir l) ~at:(clock "2024-06-12") (fun s ->
       readings
       := s.holdings.(0).shares
          :: List.map (fun (v : L.version) -> v.v_holdings.(0).shares) s.alternatives));
  expect "and both readings are given" (!readings = [ 3_000_000; 2_000_000 ]);
  expect "a later amendment settles it" (get "2024-06-14" = (acc 4, false));
  (* An amendment filed before the sixtieth day becomes public with its original and wins without doubt. *)
  let l = root // "early" in
  ignore
    (I.run
       ~ledger:l
       (archive root "c3" [ r 1 "2024-05-10" "1"; r 2 "2024-05-12" ~form "2" ]));
  expect
    "amendment and original on one public day"
    (match fst (view l (clock "2024-05-30")) with
     | [ (_, _, acc', false, _, _) ] -> acc' = acc 2
     | _ -> false);
  (* Receipts: acceptance never makes a filing public, a public receipt does *)
  let rc = root // "receipts.tsv" in
  Out_channel.with_open_bin rc (fun oc ->
    output_string
      oc
      (Printf.sprintf
         "ACCESSION_NUMBER\tACCEPTED_AT\tPUBLIC_AT\n\
          %s\t2024-05-10T12:00:00Z\t\n\
          %s\t2024-05-12T12:00:00Z\t2024-05-20T15:00:00Z\n"
         (acc 1)
         (acc 2)));
  let l = root // "receipt" in
  ignore
    (I.run
       ~receipts:rc
       ~ledger:l
       (archive
          root
          "c4"
          [ report 1 s1 "2024-03-31" "2024-05-10" [ row ]
          ; report 2 s2 "2024-03-31" "2024-05-12" [ row ]
          ]));
  let names day = List.map (fun (s, _, _, _, _, _) -> s) (fst (view l (clock day))) in
  expect "accepted is not public" (names "2024-05-20T14:59:59Z" = []);
  expect "public from its receipt" (names "2024-05-20T15:00:00Z" = [ s2 ]);
  expect "the other waits for the sixtieth day" (names "2024-05-30" = [ s1; s2 ]);
  Out_channel.with_open_bin rc (fun oc ->
    output_string
      oc
      (Printf.sprintf
         "ACCESSION_NUMBER\tACCEPTED_AT\tPUBLIC_AT\n\
          %s\t2024-05-10T12:00:00Z\t2024-05-09T12:00:00Z\n"
         (acc 1)));
  let l = root // "r2" in
  let m = I.run ~receipts:rc ~ledger:l (root // "c4") in
  expect
    "clocks that contradict each other are counted"
    (count m "notes" "clock_public_before_acceptance" = 1);
  let clocks = ref [] in
  let cov =
    L.iter_as_of (L.open_dir l) ~at:(clock "2024-05-30") (fun s ->
      clocks := s.filing.clock_conflict :: !clocks)
  in
  expect
    "kept on the filing, which waits for the sixtieth day"
    (List.rev !clocks = [ "public_before_acceptance"; "" ]
     && cov.clock_conflicts = 1
     && fst (view l (clock "2024-05-29")) = []);
  (* A header that is not the assumed one *)
  let d = archive root "schema" [ report 1 s1 "2024-03-31" "2024-05-30" [ row ] ] in
  expect "the assumed layout matches itself" (fst (I.schema d));
  let p = d // "FUND_REPORTED_HOLDING.tsv" in
  let body = In_channel.with_open_bin p In_channel.input_all in
  let i = String.index body '\n' in
  let header =
    String.concat
      "\t"
      (List.map
         (fun c -> if c = "BALANCE" then "SHARE_BALANCE" else c)
         (String.split_on_char '\t' (String.sub body 0 i)))
  in
  Out_channel.with_open_bin p (fun oc ->
    output_string oc (header ^ String.sub body i (String.length body - i)));
  expect "a renamed column is reported" (not (fst (I.schema d)));
  refuses "and refused by ingest" (fun () -> I.run ~ledger:(root // "sl") d)
;;

let () =
  (* Dated side files *)
  let root = tmp_dir () in
  let file name lines =
    let p = root // name in
    Out_channel.with_open_bin p (fun oc ->
      output_string oc (String.concat "\n" lines ^ "\n"));
    p
  in
  let funds =
    R.load_funds
      (file
         "funds.tsv"
         [ "series\tfamily\tkind\tknown_at\tsource"
         ; s1 ^ "\tOld Sponsor\tthematic\t2020-01-01\tx"
         ; s1 ^ "\tNew Sponsor\tthematic\t2024-02-01\tx"
         ; s2 ^ "\tP\tbroad\t2020-01-01\tx"
         ; s2 ^ "\tQ\tbroad\t2020-01-01\tx"
         ])
  in
  let family at s =
    Option.map (fun (f : R.fund) -> f.family) (R.fund funds ~at:(clock at) s)
  in
  expect "sponsor before the change" (family "2024-01-31" s1 = Some "Old Sponsor");
  expect "sponsor after it" (family "2024-02-01" s1 = Some "New Sponsor");
  expect "two sponsors at once are unknown" (family "2024-02-01" s2 = None);
  expect "a fund not listed is unknown" (family "2024-02-01" s3 = None);
  let actions =
    R.load_actions
      (file
         "actions.tsv"
         [ "security\tkind\tnew_security\tratio\teffective\tknown_at\tsource"
         ; a ^ "\tsplit\t\t3:1\t2024-04-10\t2024-03-20\tx"
         ; a ^ "\tidentifier_change\t" ^ b ^ "\t\t2024-05-10\t2024-05-01\tx"
         ; b ^ "\tsplit\t\t1:2\t2024-06-10\t2024-06-01\tx"
         ; c ^ "\tdelisting\t\t\t2024-05-01\t2024-05-01\tx"
         ])
  in
  let carry at from until s = R.carry actions ~at:(clock at) ~from ~until s 100_000_000 in
  let shares = function
    | R.Carried { security; shares; _ } -> security, shares / 1_000_000
    | Gone -> "gone", 0
    | Unclear _ -> "unclear", 0
  in
  expect
    "split, new identifier, reverse split"
    (shares (carry "2024-07-01" "2024-03-31" "2024-06-30" a) = (b, 150));
  expect
    "only what was public"
    (shares (carry "2024-04-30" "2024-03-31" "2024-06-30" a) = (a, 300));
  expect
    "only what fell in the interval"
    (shares (carry "2024-07-01" "2024-04-10" "2024-05-31" a) = (b, 100));
  expect "delisted" (shares (carry "2024-07-01" "2024-03-31" "2024-06-30" c) = ("gone", 0));
  let events =
    R.load_fund_events
      (file
         "fund_events.tsv"
         [ "series\tkind\tsuccessor\teffective\tknown_at\tsource"
         ; s2 ^ "\tmerger\t" ^ s1 ^ "\t2024-05-15\t2024-04-01\tx"
         ; s3 ^ "\tsuccessor\tS000000033\t2024-05-15\t2024-04-01\tx"
         ])
  in
  let at = clock "2024-07-01" in
  expect
    "a fund that absorbed another"
    (R.absorbed_another events ~at ~from:"2024-03-31" ~until:"2024-06-30" s1
     && not (R.absorbed_another events ~at ~from:"2024-05-15" ~until:"2024-06-30" s1));
  expect "renames" (R.renames events ~at = [ s3, "S000000033" ]);
  let out =
    R.load_shares_out
      (file
         "shares_out.tsv"
         [ "security\tas_of\tshares\tknown_at\tsource"
         ; a ^ "\t2024-04-20\t1000\t2024-05-05\tx"
         ; a ^ "\t2024-07-20\t2000\t2024-08-05\tx"
         ])
  in
  let shares at on = Option.map snd (R.shares_out out ~at:(clock at) ~on a) in
  expect "count not public yet" (shares "2024-05-04" "2024-06-30" = None);
  expect "newest dated on or before" (shares "2024-12-01" "2024-06-30" = Some "2024-04-20");
  refuses "a row with no source" (fun () ->
    R.load_funds
      (file
         "bad.tsv"
         [ "series\tfamily\tkind\tknown_at\tsource"; s1 ^ "\tF\tbroad\t2020-01-01\t" ]))
;;

let () =
  (* A random market: cutting the future, order and budget, over nine quarters; and the command line *)
  let root = tmp_dir () in
  let quarters = List.init 9 (fun n -> n + 10) in
  let made =
    List.map (fun n -> List.of_seq (W.random_quarter ~n ~funds:60 ~holdings:12)) quarters
  in
  let whole = root // "whole" in
  List.iteri
    (fun i r ->
       ignore
         (I.run ~budget:4_000 ~ledger:whole (archive root (Printf.sprintf "w%d" i) r)))
    made;
  List.iter
    (fun day ->
       let at = clock day in
       let l = root // ("cut" ^ day) in
       let kept =
         List.concat_map
           (List.filter (fun (r : W.report) ->
              end_of_day (max r.filed (add_days r.report_date 60)) <= at))
           made
       in
       ignore (I.run ~ledger:l (archive root ("one" ^ day) kept));
       let v, _ = view whole at in
       expect
         ("random market, only what was public on " ^ day)
         (v <> [] && List.for_all (fun (_, _, _, _, _, k) -> k <= at) v);
       expect ("random market, cut on " ^ day) (v = fst (view l at)))
    [ "2022-09-01"; "2023-03-05"; "2023-09-08"; "2024-06-30" ];
  let sh fmt =
    Printf.ksprintf (fun c -> Sys.command (c ^ " > " ^ (root // "out") ^ " 2>&1")) fmt
  in
  let exe = "./mmnport.exe" in
  expect "schema exits 0" (sh "%s schema %s" exe (root // "w0") = 0);
  expect "verify exits 0" (sh "%s verify --ledger %s" exe whole = 0);
  expect "asof exits 0" (sh "%s asof --ledger %s --at 2023-03-05 --latest" exe whole = 0);
  expect
    "a protected clock exits 2"
    (sh "%s asof --ledger %s --at 2026-11-05" exe whole = 2);
  expect "bad arguments exit 2" (sh "%s asof" exe = 2);
  expect
    "generator refuses the protected window"
    (sh "./gennport.exe %s --quarters 28" (root // "g") = 2);
  Support.finish ()
;;

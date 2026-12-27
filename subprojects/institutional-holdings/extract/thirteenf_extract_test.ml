(* Thirteenf_extract on invented archives only: no SEC data, no real identifier, nothing in the protected window. *)

open Support
module T = Thirteenf
module X = Thirteenf_extract

let sub_header = "ACCESSION_NUMBER\tFILING_DATE\tSUBMISSIONTYPE\tCIK\tPERIODOFREPORT"

let cover_header =
  "ACCESSION_NUMBER\tREPORTCALENDARORQUARTER\tISAMENDMENT\tAMENDMENTNO\tAMENDMENTTYPE\tFILINGMANAGER_NAME\tREPORTTYPE\tFORM13FFILENUMBER\tCRDNUMBER\tADDITIONALINFORMATION"
;;

let info_header =
  "ACCESSION_NUMBER\tINFOTABLE_SK\tNAMEOFISSUER\tTITLEOFCLASS\tCUSIP\tFIGI\tVALUE\tSSHPRNAMT\tSSHPRNAMTTYPE\tPUTCALL\tINVESTMENTDISCRETION\tOTHERMANAGER\tVOTING_AUTH_SOLE\tVOTING_AUTH_SHARED\tVOTING_AUTH_NONE"
;;

let acc n = Printf.sprintf "0009999999-25-%06d" n

let sub ?(filed = "15-MAY-2025") ?(period = "31-MAR-2025") n =
  Printf.sprintf "%s\t%s\t13F-HR\t%d\t%s" (acc n) filed (1000 + n) period
;;

let cover ?(info = "") n =
  Printf.sprintf
    "%s\t31-MAR-2025\tN\t\t\tINVENTED\t13F HOLDINGS REPORT\t028-%05d\t%d\t%s"
    (acc n)
    n
    n
    info
;;

(* VALUE is a number no output may contain. *)
let secret = "987654321"

let info ?(shares = 100) n k =
  Printf.sprintf
    "%s\t%d\tINVENTED CO\tCOM\t%08dX\t\t%s\t%d\tSH\t\tSOLE\t\t%d\t0\t0"
    (acc n)
    k
    k
    secret
    shares
    shares
;;

let lines l = String.concat "\n" l ^ "\n"

let folder
      ?(subs = [ sub 1; sub 2 ])
      ?(covers = [ cover 1; cover 2 ])
      ?(header = info_header)
      ?(infos = [ info 2 1; info 1 1; info 2 2 ])
      ?(more = [])
      ()
  =
  let d = tmp_dir () in
  List.iter
    (fun (f, l) -> write_file (Filename.concat d f) (lines l))
    ([ "SUBMISSION.tsv", sub_header :: subs
     ; "COVERPAGE.tsv", cover_header :: covers
     ; "INFOTABLE.tsv", header :: infos
     ]
     @ more);
  d
;;

let zip_of dir =
  let p = Filename.concat (tmp_dir ()) "set.zip" in
  let z = Zip.open_out p in
  Array.iter
    (fun f ->
       Zip.add_entry ~mtime:0. (read_file (Filename.concat dir f)) z ("inner/" ^ f))
    (Sys.readdir dir);
  Zip.close_out z;
  p
;;

let run ?receipts archives =
  let out = tmp_dir () in
  out, X.run ?receipts ~out archives
;;

let read out f = read_file (Filename.concat out f)

let refused ?receipts archives =
  let out = tmp_dir () in
  match X.run ?receipts ~out archives with
  | _ -> false
  | exception X.Refused _ -> Sys.readdir out = [||]
;;

let test_shape () =
  let d = folder () in
  let out, r = run [ d ] in
  expect
    "extract: counts"
    (r.submissions = 2
     && r.holdings = 3
     && r.other_managers = 0
     && r.malformed_holding_rows = 0
     && r.submissions_without_cover = 0);
  expect
    "extract: rows grouped by accession, in file order within one"
    (List.filter_map
       (fun l ->
          match String.split_on_char '\t' l with
          | a :: sk :: _ when a <> "ACCESSION_NUMBER" -> Some (a, sk)
          | _ -> None)
       (String.split_on_char '\n' (read out "holdings.tsv"))
     = [ acc 1, "1"; acc 2, "1"; acc 2, "2" ]);
  expect
    "extract: no value reaches any output"
    (Array.for_all
       (fun f -> not (contains (read out f) secret || contains (read out f) "VALUE"))
       (Sys.readdir out));
  let subs =
    T.load_submissions
      (T.source_of_string (read out "submissions.tsv"))
      ~on_exclusion:(fun _ -> expect "extract: no submission excluded" false)
  in
  let n = ref 0 in
  ignore
    (T.stream_holdings
       subs
       (T.source_of_string (read out "holdings.tsv"))
       ~on_exclusion:(fun _ -> expect "extract: no holding excluded" false)
       ~on_holding:(fun _ -> incr n));
  expect "extract: mm13f's reader accepts every row" (!n = 3);
  let out', _ = run [ zip_of d ] in
  expect
    "extract: a ZIP and its folder give the same bytes"
    (List.for_all
       (fun f -> read out f = read out' f)
       [ "submissions.tsv"; "holdings.tsv"; "other_managers.tsv" ]);
  expect
    "extract: nothing is replaced"
    (match X.run ~out [ d ] with
     | _ -> false
     | exception X.Refused _ -> true)
;;

let test_two_archives () =
  let a = folder ~subs:[ sub 1 ] ~covers:[ cover 1 ] ~infos:[ info 1 1 ] ()
  and b = folder ~subs:[ sub 2 ] ~covers:[ cover 2 ] ~infos:[ info 2 1; info 2 2 ] () in
  let ab, _ = run [ a; b ]
  and ba, _ = run [ b; a ] in
  expect
    "archives: their order does not change the outputs"
    (List.for_all
       (fun f -> read ab f = read ba f)
       [ "submissions.tsv"; "holdings.tsv"; "other_managers.tsv" ]);
  expect "archives: one given twice is refused" (refused [ a; a ]);
  let c = folder ~subs:[ sub 3 ] ~covers:[ cover 3 ] ~infos:[ info 1 9 ] () in
  expect "archives: holdings of one accession in two sets are refused" (refused [ a; c ])
;;

let test_refusals () =
  let extra = info_header ^ "\tPRICE" in
  expect
    "refuse: an unknown holding column"
    (refused [ folder ~header:extra ~infos:[ info 1 1 ^ "\t3" ] () ]);
  expect
    "refuse: a filing date in the protected window, leaving nothing behind"
    (refused [ folder ~subs:[ sub 1; sub ~filed:"02-NOV-2026" 2 ] () ]);
  let d = folder () in
  Sys.remove (Filename.concat d "COVERPAGE.tsv");
  expect "refuse: a missing member" (refused [ d ]);
  let z = zip_of (folder ~infos:(List.init 5000 (fun i -> info 1 i)) ()) in
  let whole = read_file z in
  let cut = Filename.concat (tmp_dir ()) "cut.zip" in
  write_file cut (String.sub whole 0 (String.length whole / 2));
  expect "refuse: a truncated ZIP" (refused [ cut ]);
  let flipped = Bytes.of_string whole in
  let mid = String.length whole / 2 in
  Bytes.set flipped mid (Char.chr (Char.code (Bytes.get flipped mid) lxor 0x55));
  let bad = Filename.concat (tmp_dir ()) "bad.zip" in
  write_file bad (Bytes.to_string flipped);
  expect "refuse: a corrupt member" (refused [ bad ])
;;

let test_nothing_dropped () =
  (* a line break inside a cover page's free text, a short holding row and a submission with no cover page *)
  let d =
    folder
      ~subs:[ sub 1; sub 2; sub 3 ]
      ~covers:[ cover ~info:"first line" 1; "second line of the same text"; cover 2 ]
      ~infos:[ info 1 1; acc 1 ^ "\t2\tBROKEN"; info 3 1 ]
      ()
  in
  let out, r = run [ d ] in
  expect
    "kept: each oddity is counted"
    (r.malformed_cover_rows = 1
     && r.malformed_holding_rows = 1
     && r.submissions_without_cover = 1);
  let reasons = ref [] in
  let on_exclusion (x : T.exclusion) = reasons := T.reason_code x.reason :: !reasons in
  let subs =
    T.load_submissions (T.source_of_string (read out "submissions.tsv")) ~on_exclusion
  in
  ignore
    (T.stream_holdings
       subs
       (T.source_of_string (read out "holdings.tsv"))
       ~on_exclusion
       ~on_holding:ignore);
  expect
    "kept: and reaches Thirteenf as an exclusion with a reason"
    (List.sort compare !reasons
     = [ "malformed_row"; "report_type_unsupported"; "submission_excluded" ])
;;

let test_receipts_and_others () =
  let r = Filename.concat (tmp_dir ()) "receipts.tsv" in
  write_file
    r
    (lines
       [ "ACCESSION_NUMBER\tACCEPTANCE_DATETIME\tRECEIVED_AT"
       ; acc 1 ^ "\t2025-05-15 12:00:00\t"
       ]);
  let more =
    [ ( "OTHERMANAGER2.tsv"
      , [ "ACCESSION_NUMBER\tSEQUENCENUMBER\tCIK\tFORM13FFILENUMBER\tCRDNUMBER\tSECFILENUMBER\tNAME"
        ; acc 1 ^ "\t1\t1002\t028-00002\t\t\tOTHER"
        ] )
    ]
  in
  let out, rep = run ~receipts:r [ folder ~more () ] in
  let subs =
    T.load_submissions
      (T.source_of_string (read out "submissions.tsv"))
      ~on_exclusion:ignore
  in
  let basis n =
    Option.map (fun (s : T.submission) -> s.availability.basis) (T.find subs (acc n))
  in
  expect
    "receipts: joined by accession, the rest stay filing-date proxies"
    (rep.receipts_applied = 1
     && basis 1 = Some T.Edgar_acceptance
     && basis 2 = Some T.Filing_date_proxy);
  expect
    "others: carried with their table and number"
    (contains (read out "other_managers.tsv") ("OTHERMANAGER2\t" ^ acc 1 ^ "\t1\t1002\t"));
  write_file r (lines [ "ACCESSION_NUMBER\tACCEPTANCE_DATETIME\tRECEIVED_AT\tPRICE" ]);
  expect "receipts: an unknown column is refused" (refused ~receipts:r [ folder () ])
;;

let test_cli () =
  let exe args =
    Sys.command
      (Filename.quote_command
         ~stdout:"/dev/null"
         ~stderr:"/dev/null"
         "./mm13fextract.exe"
         args)
  in
  let out = tmp_dir () in
  expect
    "cli: writes"
    (exe [ "--out"; out; folder () ] = 0 && Array.length (Sys.readdir out) = 4);
  expect "cli: a refusal exits 2" (exe [ "--out"; out; folder () ] = 2 && exe [] = 2)
;;

let () =
  test_shape ();
  test_two_archives ();
  test_refusals ();
  test_nothing_dropped ();
  test_receipts_and_others ();
  test_cli ();
  finish ()
;;

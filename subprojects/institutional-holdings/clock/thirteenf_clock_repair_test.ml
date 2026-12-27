(* The desktop's counterexamples of 2026-12-26 and others of the same kind, on invented filings
   (audit/context/2026-12-26-wave26-desktop.md). Problems are named by code, so this file also builds against the
   version it was written to fail. Every export is read back through Thirteenf, which has its own window. *)

open Support
module T = Thirteenf
module R = Thirteenf_clock_run
module S = Thirteenf_clock_sources

let acc = "0009999999-25-000001"
let sha = String.make 64 'a'

let submissions ?(received = "") ?(accepted = "") filed =
  "ACCESSION_NUMBER\tFILING_DATE\tSUBMISSIONTYPE\tCIK\tPERIODOFREPORT\tREPORTCALENDARORQUARTER\tISAMENDMENT\tAMENDMENTNO\tAMENDMENTTYPE\tREPORTTYPE\tFORM13FFILENUMBER\tCRDNUMBER\tACCEPTANCE_DATETIME\tRECEIVED_AT\n"
  ^ String.concat
      "\t"
      [ acc
      ; filed
      ; "13F-HR"
      ; "0000001001"
      ; "2024-12-31"
      ; "2024-12-31"
      ; "N"
      ; ""
      ; ""
      ; "13F HOLDINGS REPORT"
      ; "028-00001"
      ; "1"
      ; accepted
      ; received
      ]
  ^ "\n"
;;

let api at filed =
  Printf.sprintf
    {|{"cik":"1001","filings":{"recent":{"accessionNumber":["%s"],"filingDate":["%s"],"reportDate":["2024-12-31"],"acceptanceDateTime":["%s"],"form":["13F-HR"]}}}|}
    acc
    filed
    at
;;

let header at filed =
  let digits = String.concat "" (String.split_on_char '-' filed) in
  Printf.sprintf
    "<SEC-HEADER>\n\
     <ACCEPTANCE-DATETIME>%s\n\
     ACCESSION NUMBER: %s\n\
     CONFORMED SUBMISSION TYPE: 13F-HR\n\
     CONFORMED PERIOD OF REPORT: 20241231\n\
     FILED AS OF DATE: %s\n\
     CENTRAL INDEX KEY: 1001\n\
     </SEC-HEADER>\n"
    at
    acc
    digits
;;

let log rows =
  String.concat
    "\n"
    ("ACCESSION_NUMBER\tEVENT\tAT_UTC\tCHANNEL\tSHA256"
     :: List.map
          (fun (event, at) ->
             let sha = if String.starts_with ~prefix:"listed" event then "" else sha in
             String.concat "\t" [ acc; event; at; "atom"; sha ])
          rows)
  ^ "\n"
;;

type outcome =
  { problems : string list
  ; exported : (string * string) option (** acceptance and receipt of the row, if any *)
  ; basis : T.basis option
    (** what Thirteenf makes of it; [None] when it excludes the filing *)
  }

(* One filing through the command's own path and then through the reader of its export. *)
let through ?(zone = S.Undecided) ?api_at ?header_at ~export ~filed events =
  let d = tmp_dir () in
  let p = Filename.concat d in
  write_file (p "s.tsv") (submissions filed);
  write_file (p "log.tsv") (log events);
  Option.iter (fun at -> write_file (p "api.json") (api at filed)) api_at;
  Option.iter (fun at -> write_file (p "h.txt") (header at filed)) header_at;
  let given v path = if v = None then [] else [ p path ] in
  Unix.mkdir (p "out") 0o755;
  ignore
    (R.run
       { R.submissions = p "s.tsv"
       ; headers = given header_at "h.txt"
       ; api = given api_at "api.json"
       ; index = []
       ; log = Some (p "log.tsv")
       ; zone
       ; policy = None
       ; export = Some export
       }
       ~out:(p "out"));
  let rows name =
    match String.split_on_char '\n' (read_file (Filename.concat (p "out") name)) with
    | _ :: rows -> List.map (String.split_on_char '\t') (List.filter (( <> ) "") rows)
    | [] -> []
  in
  let problems =
    match rows "clocks.tsv" with
    | [ r ] ->
      List.filter (( <> ) "") (String.split_on_char ',' (List.nth r (List.length r - 1)))
    | _ -> failwith "clocks"
  in
  let exported =
    match rows "receipts.tsv" with
    | [] -> None
    | [ [ _; a; r ] ] -> Some (a, r)
    | _ -> failwith "receipts"
  in
  let accepted, received = Option.value exported ~default:("", "") in
  let excluded = ref false in
  let s =
    T.load_submissions
      (T.source_of_string (submissions ~accepted ~received filed))
      ~on_exclusion:(fun _ -> excluded := true)
  in
  let basis =
    match T.submission_list s with
    | [ s ] when not !excluded -> Some s.availability.basis
    | _ -> None
  in
  { problems; exported; basis }
;;

let live = through ~export:R.Live_receipts
let public = through ~export:R.Acceptance_as_if_public
let left_out o = o.exported = None && o.basis = Some T.Filing_date_proxy
let flagged code o = List.mem code o.problems

let receipts () =
  let o = live ~filed:"2025-02-14" [ "received", "2025-01-02T15:00:00Z" ] in
  expect
    "a January 2 receipt of a February 14 filing is a contradiction, not an export"
    (left_out o && flagged "received_before_filing_window" o);
  (* Eastern midnight on February 7 is 05:00 UTC. *)
  let edge at = live ~filed:"2025-02-14" [ "received", at ] in
  expect
    "the window opens where the reader's does"
    (left_out (edge "2025-02-07T04:59:59Z")
     && (edge "2025-02-07T05:00:00Z").basis = Some T.Local_receipt);
  (* Daylight time starts on March 9, so the window of March 14 opens at 05:00 UTC and not at 04:00. *)
  let edge at = live ~filed:"2025-03-14" [ "received", at ] in
  expect
    "and across the change to daylight time"
    (left_out (edge "2025-03-07T04:30:00Z")
     && (edge "2025-03-07T05:00:00Z").basis = Some T.Local_receipt);
  let o =
    public
      ~filed:"2025-03-14"
      ~header_at:"20250306233000"
      [ "backfilled", "2025-06-01T00:00:00Z" ]
  in
  expect
    "an acceptance eight dates early is outside it too"
    (left_out o && flagged "acceptance_long_before_filing_date" o);
  let o = live ~filed:"2025-02-14" [ "backfilled", "2025-01-02T15:00:00Z" ] in
  expect "so is a backfill" (flagged "received_before_filing_window" o);
  let o =
    live
      ~filed:"2025-02-14"
      [ "listed_present", "2025-01-02T15:00:00Z"; "received", "2025-02-14T22:00:00Z" ]
  in
  expect
    "and a listing, which spoils the receipt beside it"
    (left_out o && flagged "listed_before_filing_window" o)
;;

let readings () =
  let api_at = "2025-02-14T21:30:00.000Z" in
  let at t = live ~api_at ~filed:"2025-02-14" [ "received", t ] in
  let o = at "2025-02-14T20:00:00Z" in
  expect
    "a 20:00 UTC receipt precedes both readings of a 21:30 API time"
    (left_out o && flagged "received_before_acceptance" o);
  (* 21:30 as Eastern is 02:30 UTC the next day. *)
  let o = at "2025-02-14T21:30:00Z" in
  expect
    "one that a single reading allows stays, and still settles no acceptance"
    (o.exported = Some ("", "2025-02-14T21:30:00Z")
     && o.problems = [ "acceptance_zone_undecided" ]
     && o.basis = Some T.Local_receipt);
  let o =
    live
      ~header_at:"20250214163000"
      ~filed:"2025-02-14"
      [ "received", "2025-02-14T20:00:00Z" ]
  in
  expect
    "a settled 16:30 Eastern header blocks the same receipt, as before"
    (left_out o && flagged "received_before_acceptance" o);
  let o =
    live
      ~api_at
      ~filed:"2025-02-14"
      [ "listed_present", "2025-02-14T20:00:00Z"; "received", "2025-02-15T20:00:00Z" ]
  in
  expect
    "a listing before both readings"
    (left_out o && flagged "listed_before_acceptance" o);
  let o =
    live
      ~api_at:"2025-02-16T21:30:00.000Z"
      ~filed:"2025-02-14"
      [ "received", "2025-02-17T20:00:00Z" ]
  in
  expect
    "an API time after the filing date in both readings"
    (left_out o && flagged "acceptance_after_filing_date" o);
  let o =
    live
      ~api_at:"2025-02-15T02:30:00.000Z"
      ~filed:"2025-02-14"
      [ "received", "2025-02-17T20:00:00Z" ]
  in
  expect
    "one that fits the filing date as UTC only is no contradiction"
    (o.basis = Some T.Local_receipt && o.problems = [ "acceptance_zone_undecided" ]);
  let o =
    public
      ~api_at
      ~header_at:"20250214120000"
      ~filed:"2025-02-14"
      [ "backfilled", "2025-06-01T00:00:00Z" ]
  in
  expect
    "a header that neither reading of the API time matches"
    (left_out o && flagged "api_time_disagrees" o);
  let o =
    public
      ~api_at
      ~header_at:"20250214163000"
      ~filed:"2025-02-14"
      [ "backfilled", "2025-06-01T00:00:00Z" ]
  in
  expect "a header that one reading matches" (o.basis = Some T.Edgar_acceptance);
  (* 01:30 Eastern happens twice on November 2, and the reader refuses to choose. *)
  let twice export received =
    through
      ~export
      ~zone:S.Utc
      ~api_at:"2025-11-02T05:30:00.000Z"
      ~filed:"2025-11-03"
      received
  in
  let o = twice R.Acceptance_as_if_public [ "backfilled", "2025-12-01T00:00:00Z" ] in
  let o' = twice R.Live_receipts [ "received", "2025-11-03T15:00:00Z" ] in
  expect
    "an acceptance that Eastern text can't carry is left out, and its receipt kept"
    (left_out o
     && o'.exported = Some ("", "2025-11-03T15:00:00Z")
     && o'.basis = Some T.Local_receipt)
;;

(* Whatever the evidence, an exported row is one the reader takes, on the clock it was exported for. *)
let agreement () =
  let rng = Random.State.make [| 54 |] in
  let pick n = Random.State.int rng n in
  let rows = ref 0
  and wrong = ref 0 in
  for _ = 1 to 400 do
    let filed = List.nth [ "2025-02-14"; "2025-03-14"; "2025-11-04" ] (pick 3) in
    let near () =
      let noon =
        match T.utc_of_eastern filed 12 0 0 with
        | Ok t -> t
        | Error e -> failwith e
      in
      T.iso_of_utc (noon + ((pick 300 - 230) * 3600) + pick 3600)
    in
    let maybe f = if pick 2 = 0 then None else Some (f ()) in
    let api_at = maybe near in
    let export = if pick 2 = 0 then R.Live_receipts else R.Acceptance_as_if_public in
    let zone = List.nth [ S.Utc; S.Eastern_marked_z; S.Undecided ] (pick 3) in
    let event = List.nth [ "received"; "backfilled"; "listed_present" ] (pick 3) in
    match
      through ~zone ?api_at ~export ~filed [ event, near (); "received", near () ]
    with
    | { exported = Some _; basis; _ } ->
      incr rows;
      let expected =
        match export with
        | R.Live_receipts -> T.Local_receipt
        | R.Acceptance_as_if_public -> T.Edgar_acceptance
      in
      if basis <> Some expected then incr wrong
    | _ -> ()
    | exception R.Refused _ -> () (* a time in the hour that daylight time repeats *)
  done;
  expect
    (Printf.sprintf "the reader took every one of %d exported rows as exported" !rows)
    (!rows > 60 && !wrong = 0)
;;

(* --- Files that are not ours ---------------------------------------------------------------------------- *)

let names = [ "clocks.tsv"; "histories.tsv"; "receipts.tsv"; "report.json" ]

let files () =
  let attempt ?(submissions_at = fun d -> Filename.concat d "s.tsv") prepare =
    let d = tmp_dir () in
    let out = Filename.concat d "out" in
    Unix.mkdir out 0o755;
    write_file (Filename.concat d "s.tsv") (submissions "2025-02-14");
    prepare d out;
    let listing () =
      List.sort compare (Array.to_list (Sys.readdir out))
      |> List.map (fun n ->
        let p = Filename.concat out n in
        match Unix.lstat p with
        | { Unix.st_kind = Unix.S_LNK; _ } -> n, "link to " ^ Unix.readlink p
        | { Unix.st_kind = Unix.S_REG; _ } -> n, read_file p
        | _ -> n, "")
    in
    let before = listing () in
    let refused =
      match
        R.run
          { R.submissions = submissions_at d
          ; headers = []
          ; api = []
          ; index = []
          ; log = None
          ; zone = S.Undecided
          ; policy = None
          ; export = Some R.Live_receipts
          }
          ~out
      with
      | _ -> false
      | exception R.Refused _ -> true
    in
    refused, before = listing (), d, listing ()
  in
  let refused_whole prepare =
    let refused, same, _, _ = attempt prepare in
    refused && same
  in
  let put name _ out = write_file (Filename.concat out name) "mine" in
  expect
    "a partial file that was there is refused, and nothing changes"
    (List.for_all (fun n -> refused_whole (put (n ^ ".partial"))) names);
  expect "so is a finished one" (List.for_all (fun n -> refused_whole (put n)) names);
  let link name d out =
    Unix.symlink (Filename.concat d "elsewhere") (Filename.concat out name)
  in
  expect
    "a link that points nowhere counts as a file, and nothing is written through it"
    (List.for_all
       (fun n ->
          let refused, same, d, _ = attempt (link n) in
          refused && same && not (Sys.file_exists (Filename.concat d "elsewhere")))
       (names @ List.map (fun n -> n ^ ".partial") names));
  expect
    "an input that sits under a partial name survives"
    (let refused, same, _, _ =
       attempt
         ~submissions_at:(fun d ->
           Filename.concat (Filename.concat d "out") "report.json.partial")
         (fun _ out ->
            write_file
              (Filename.concat out "report.json.partial")
              (submissions "2025-02-14"))
     in
     refused && same);
  expect
    "a clean directory ends with the four outputs and no partial"
    (let refused, _, _, after = attempt (fun _ _ -> ()) in
     (not refused) && List.map fst after = names);
  expect
    "other files in the directory are left alone"
    (let refused, _, _, after = attempt (put "notes.partial") in
     (not refused) && List.assoc "notes.partial" after = "mine")
;;

(* A file that appears after the first look: the last step meets it with no check before. *)
let races () =
  let attempt blocker =
    let d = tmp_dir () in
    write_file (Filename.concat d blocker) "mine";
    let refused =
      match R.publish ~out:d [ "a", "1"; "b", "2"; "c", "3" ] with
      | () -> false
      | exception R.Refused _ -> true
    in
    refused
    && Sys.readdir d = [| blocker |]
    && read_file (Filename.concat d blocker) = "mine"
  in
  expect
    "a file that appears while running is kept, and ours are withdrawn"
    (List.for_all attempt [ "a"; "b"; "c"; "a.partial"; "b.partial"; "c.partial" ])
;;

let () =
  races ();
  receipts ();
  readings ();
  agreement ();
  files ();
  finish ()
;;

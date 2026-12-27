module T = Thirteenf
module C = Thirteenf_clock

type api_zone =
  | Utc
  | Eastern_marked_z
  | Undecided

exception Bad of string

let bad fmt = Printf.ksprintf (fun m -> raise (Bad m)) fmt

let guard name f =
  match f () with
  | v -> Ok v
  | exception Bad m -> Error (name ^ ": " ^ m)
;;

let ok what = function
  | Ok v -> v
  | Error e -> bad "%s: %s" what e
;;

let embargo_utc =
  match T.utc_of_eastern T.embargo_start 0 0 0 with
  | Ok t -> t
  | Error e -> invalid_arg e
;;

let open_date what d =
  if d >= T.embargo_start then bad "%s is in the protected window" what;
  d
;;

let open_time what t =
  if t >= embargo_utc then bad "%s is in the protected window" what;
  t
;;

let accepted what a =
  ignore (open_time what (C.Acceptance.utc a));
  a
;;

(* YYYYMMDD or YYYY-MM-DD *)
let date what s =
  let s =
    if String.length s = 8
    then String.concat "-" [ String.sub s 0 4; String.sub s 4 2; String.sub s 6 2 ]
    else s
  in
  match T.parse_date s with
  | Some d -> open_date what d
  | None -> bad "%s is not a date" what
;;

let cik what s =
  let n = String.length s in
  if n = 0 || n > 10 || not (String.for_all (fun c -> c >= '0' && c <= '9') s)
  then bad "%s is not a CIK" what
  else String.make (10 - n) '0' ^ s
;;

let accession what s =
  match C.normal_accession s with
  | Some a -> a
  | None -> bad "%s is not an accession number" what
;;

let lines text =
  String.split_on_char '\n' text
  |> List.map (fun l ->
    let n = String.length l in
    if n > 0 && l.[n - 1] = '\r' then String.sub l 0 (n - 1) else l)
;;

(* --- EDGAR headers ------------------------------------------------------------------------------------- *)

let after prefix s =
  let n = String.length prefix in
  if String.starts_with ~prefix s
  then Some (String.trim (String.sub s n (String.length s - n)))
  else None
;;

let header ~name text =
  guard name (fun () ->
    (* The header ends at its closing tag or at the first document, whichever comes first. *)
    let rec take acc = function
      | [] -> bad "no end of header"
      | l :: rest ->
        (match String.trim l with
         | "</SEC-HEADER>" | "</IMS-HEADER>" | "<DOCUMENT>" -> List.rev acc
         | l -> take (l :: acc) rest)
    in
    let h = take [] (lines text) in
    let all keys =
      List.concat_map (fun l -> List.filter_map (fun k -> after k l) keys) h
      |> List.filter (( <> ) "")
    in
    let one what keys =
      match List.sort_uniq compare (all keys) with
      | [ v ] -> v
      | [] -> bad "no %s" what
      | _ -> bad "more than one %s" what
    in
    let optional what keys =
      match all keys with
      | [] -> None
      | _ -> Some (one what keys)
    in
    let stamp = "acceptance time" in
    { C.accession =
        accession
          "accession"
          (one "accession" [ "ACCESSION NUMBER:"; "<ACCESSION-NUMBER>" ])
    ; source = C.Sgml_header
    ; origin = name
    ; ciks =
        List.sort_uniq
          compare
          (List.map (cik "filer") (all [ "CENTRAL INDEX KEY:"; "<CIK>" ]))
    ; form = optional "form" [ "CONFORMED SUBMISSION TYPE:"; "<TYPE>" ]
    ; period =
        Option.map
          (date "period")
          (optional "period" [ "CONFORMED PERIOD OF REPORT:"; "<PERIOD>" ])
    ; filing_date =
        Option.map
          (date "filing date")
          (optional "filing date" [ "FILED AS OF DATE:"; "<FILING-DATE>" ])
    ; claim =
        Option.map
          (fun s -> C.Accepted (accepted stamp (ok stamp (C.Acceptance.of_eastern s))))
          (optional stamp [ "<ACCEPTANCE-DATETIME>" ])
    })
;;

(* --- Submissions API ----------------------------------------------------------------------------------- *)

let submissions_api ~zone ?cik:given ~name text =
  guard name (fun () ->
    let json =
      match Yojson.Safe.from_string text with
      | j -> j
      | exception Yojson.Json_error _ -> bad "not JSON"
    in
    let field k = function
      | `Assoc l ->
        (match List.filter (fun (k', _) -> k = k') l with
         | [] -> None
         | [ (_, v) ] -> Some v
         | _ -> bad "repeated field %s" k)
      | _ -> bad "expected an object"
    in
    let table =
      match field "filings" json with
      | None -> json
      | Some f ->
        (match field "recent" f with
         | Some r -> r
         | None -> bad "no filings.recent")
    in
    let filer =
      let own =
        match field "cik" json with
        | None -> None
        | Some (`String s) -> Some (cik "cik" s)
        | Some (`Int n) -> Some (cik "cik" (string_of_int n))
        | Some _ -> bad "cik is neither text nor a number"
      in
      match own, Option.map (cik "given cik") given with
      | Some a, Some b when a <> b -> bad "the file's cik is not the one given"
      | Some a, _ | None, Some a -> a
      | None, None -> bad "no cik in the file and none given"
    in
    let column k =
      match field k table with
      | Some (`List l) ->
        Array.of_list
          (List.map
             (function
               | `String s -> s
               | `Null -> ""
               | _ -> bad "column %s holds something other than text" k)
             l)
      | _ -> bad "no column %s" k
    in
    let acc = column "accessionNumber"
    and filed = column "filingDate"
    and period = column "reportDate"
    and at = column "acceptanceDateTime"
    and form = column "form" in
    List.iter
      (fun c ->
         if Array.length c <> Array.length acc then bad "columns of unequal length")
      [ filed; period; at; form ];
    let row i =
      if not (String.starts_with ~prefix:"13F" form.(i))
      then None
      else (
        let what f = Printf.sprintf "row %d %s" i f in
        let s = at.(i) in
        let as_utc = C.Acceptance.of_utc s in
        let as_eastern =
          (* The same digits, taken as Eastern wall-clock time. *)
          if String.length s >= 20 && Result.is_ok as_utc
          then C.Acceptance.of_eastern (String.sub s 0 10 ^ " " ^ String.sub s 11 8)
          else Error "malformed"
        in
        let check r = accepted (what "acceptance") r in
        let claim =
          if s = ""
          then None
          else (
            match zone with
            | Utc -> Some (C.Accepted (check (ok (what "acceptance") as_utc)))
            | Eastern_marked_z ->
              Some (C.Accepted (check (ok (what "acceptance") as_eastern)))
            | Undecided ->
              if Result.is_error as_utc then bad "%s malformed" (what "acceptance");
              Some
                (C.Accepted_undecided
                   { as_utc = Option.map check (Result.to_option as_utc)
                   ; as_eastern = Option.map check (Result.to_option as_eastern)
                   }))
        in
        Some
          { C.accession = accession (what "accession") acc.(i)
          ; source = C.Submissions_api
          ; origin = Printf.sprintf "%s row %d" name i
          ; ciks = [ filer ]
          ; form = Some form.(i)
          ; period =
              (if period.(i) = "" then None else Some (date (what "period") period.(i)))
          ; filing_date = Some (date (what "filing date") filed.(i))
          ; claim
          })
    in
    List.filter_map row (List.init (Array.length acc) Fun.id))
;;

(* --- Form index ---------------------------------------------------------------------------------------- *)

let index_header = "CIK|Company Name|Form Type|Date Filed|Filename"

let master_index ~name text =
  guard name (fun () ->
    let rec skip n = function
      | [] -> bad "no header line"
      | l :: rest ->
        if String.lowercase_ascii (String.trim l) = String.lowercase_ascii index_header
        then n + 1, rest
        else skip (n + 1) rest
    in
    let n, rows = skip 1 (lines text) in
    List.mapi (fun i l -> n + i, l) rows
    |> List.filter_map (fun (n, l) ->
      let rule = l <> "" && String.for_all (( = ) '-') l in
      if String.trim l = "" || rule
      then None
      else (
        let what f = Printf.sprintf "line %d %s" n f in
        match String.split_on_char '|' l with
        | [ c; _; form; filed; path ] ->
          if not (String.starts_with ~prefix:"13F" form)
          then None
          else (
            let base = Filename.basename (String.trim path) in
            Some
              { C.accession =
                  accession (what "file name") (Filename.remove_extension base)
              ; source = C.Form_index
              ; origin = Printf.sprintf "%s line %d" name n
              ; ciks = [ cik (what "cik") c ]
              ; form = Some form
              ; period = None
              ; filing_date = Some (date (what "date") filed)
              ; claim = None
              })
        | _ -> bad "line %d: not five fields" n)))
;;

(* --- TSVs of our own ----------------------------------------------------------------------------------- *)

let table ~required text =
  match lines text with
  | [] | [ "" ] -> bad "empty"
  | head :: rows ->
    let cols = String.split_on_char '\t' head in
    let width = List.length cols in
    if List.length (List.sort_uniq compare cols) <> width then bad "repeated column";
    let at =
      List.map
        (fun c ->
           match List.find_index (( = ) c) cols with
           | Some i -> i
           | None -> bad "no column %s" c)
        required
    in
    List.mapi (fun i l -> i + 2, l) rows
    |> List.filter (fun (_, l) -> l <> "")
    |> List.map (fun (n, l) ->
      let v = Array.of_list (String.split_on_char '\t' l) in
      if Array.length v <> width then bad "line %d: wrong number of columns" n;
      n, List.map (fun i -> v.(i)) at)
;;

let is_sha s =
  String.length s = 64
  && String.for_all (fun c -> (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) s
;;

let own_log ~name text =
  guard name (fun () ->
    let columns = [ "ACCESSION_NUMBER"; "EVENT"; "AT_UTC"; "CHANNEL"; "SHA256" ] in
    table ~required:columns text
    |> List.map (fun (n, row) ->
      let what f = Printf.sprintf "line %d %s" n f in
      match row with
      | [ acc; event; at; channel; sha ] ->
        let receipt kind = ok (what "time") (C.Receipt.of_utc kind at) in
        let live () = open_time (what "time") (C.Receipt.utc (receipt C.Receipt.Live)) in
        if channel = "" then bad "%s missing" (what "channel");
        let source, claim =
          match event with
          | "listed_absent" -> C.Listing_poll, C.Listed_absent (live ())
          | "listed_present" -> C.Listing_poll, C.Listed_present (live ())
          | "received" ->
            ignore (live ());
            C.Own_receipt, C.Received (receipt C.Receipt.Live, sha)
          | "backfilled" -> C.Own_receipt, C.Received (receipt C.Receipt.Backfill, sha)
          | _ -> bad "%s unknown" (what "event")
        in
        (match claim with
         | C.Received _ when not (is_sha sha) -> bad "%s malformed" (what "sha256")
         | (C.Listed_absent _ | C.Listed_present _) when sha <> "" ->
           bad "%s given for a listing" (what "sha256")
         | _ -> ());
        { C.accession = accession (what "accession") acc
        ; source
        ; origin = Printf.sprintf "%s line %d (%s)" name n channel
        ; ciks = []
        ; form = None
        ; period = None
        ; filing_date = None
        ; claim = Some claim
        }
      | _ -> assert false))
;;

let filings ~name text =
  guard name (fun () ->
    table
      ~required:
        [ "ACCESSION_NUMBER"
        ; "CIK"
        ; "SUBMISSIONTYPE"
        ; "PERIODOFREPORT"
        ; "FILING_DATE"
        ; "AMENDMENTNO"
        ; "AMENDMENTTYPE"
        ]
      text
    |> List.map (fun (n, row) ->
      let what f = Printf.sprintf "line %d %s" n f in
      match row with
      | [ acc; c; form; period; filed; number; kind ] ->
        { C.f_accession = accession (what "accession") acc
        ; f_cik = cik (what "cik") c
        ; f_form = form
        ; f_period = date (what "period") period
        ; f_filing_date = date (what "filing date") filed
        ; f_amendment_no = number
        ; f_amendment_type = kind
        }
      | _ -> assert false))
;;

(* --- What is assumed ----------------------------------------------------------------------------------- *)

type assumption =
  { id : string
  ; assumed : string
  ; question : string
  ; if_wrong : string
  }

let assumptions =
  let a id assumed question if_wrong = { id; assumed; question; if_wrong } in
  [ a
      "header_time"
      "A full-submission .txt or .hdr.sgml carries <ACCEPTANCE-DATETIME> as 14 digits in \
       US Eastern time."
      "Which SEC document defines ACCEPTANCE-DATETIME, its time zone and its daylight \
       rule? Show the header of one 13F-HR filed in winter and one filed in summer."
      "Every acceptance is wrong by four or five hours."
  ; a
      "header_fields"
      "Labels are ACCESSION NUMBER, CONFORMED SUBMISSION TYPE, CONFORMED PERIOD OF \
       REPORT, FILED AS OF DATE and CENTRAL INDEX KEY, or the tags ACCESSION-NUMBER, \
       TYPE, PERIOD, FILING-DATE and CIK. The header ends at </SEC-HEADER> or the first \
       <DOCUMENT>."
      "What are the exact field names in the .txt header and in .hdr.sgml? Can a 13F \
       header name a CIK other than the filer's, such as an agent's?"
      "Files are refused, or a header lists a CIK that is not the filer's and its \
       mismatch goes unseen."
  ; a
      "api_columns"
      "Submissions JSON has parallel text arrays accessionNumber, filingDate, \
       reportDate, acceptanceDateTime and form, under filings.recent or at the top level \
       of an older page."
      "What are the names, types and paging rule of the submissions JSON, and are \
       removed filings dropped from it?"
      "Files are refused, or history has gaps."
  ; a
      "api_zone"
      "Nothing. acceptanceDateTime ends in Z, and it is not known whether that is UTC or \
       Eastern time marked Z, or whether the SEC changed it at some date."
      "For five accessions from 2024 to 2026, what are acceptanceDateTime in the JSON \
       and ACCEPTANCE-DATETIME in the header? Is there an SEC notice on the zone, and \
       was old data rewritten?"
      "The tool compares both readings with headers and reports the counts. Without \
       headers no API time is used."
  ; a
      "index_layout"
      "master.idx has the fields CIK, Company Name, Form Type, Date Filed and Filename, \
       separated by bars."
      "Is a daily index ever rebuilt, and does the quarterly one drop filings that were \
       later removed?"
      "Files are refused, or the coverage check misses removed filings."
  ; a
      "evening_rule"
      "Nothing is applied unless a policy is given. A filing accepted after the evening \
       cutoff is thought to be dated and released on the next business day."
      "For 13F-HR: the cutoff for same-day filing dates, the time a late filing becomes \
       public, and whether any 13F is released the same evening. Give the rule's text \
       and effective dates from December 2024 on."
      "A filing may be treated as public up to a night or a weekend early."
  ; a
      "daytime_lag"
      "Nothing. Release after a daytime acceptance takes an unknown time."
      "Does the SEC publish or bound the delay from acceptance to public access? Does it \
       differ between the website, feeds and the paid dissemination service, and does it \
       grow near the 45-day deadline?"
      "Decisions near an acceptance are made before the filing could be read."
  ; a
      "corrections"
      "The acceptance time of an accession never changes, and a correction gets a new \
       accession."
      "Can the SEC change a header, a filing date or an acceptance time after \
       acceptance, and how would an outside reader learn of it?"
      "Two sources disagree. The tool reports a conflict and exports neither."
  ; a
      "dataset_population"
      "Every 13F accession in the quarterly data set is on EDGAR under the same number."
      "Does the 13F data set leave out late, removed or confidential filings, and when \
       was each archive published or revised?"
      "Filings appear without clocks, or later-disclosed holdings look timely."
  ; a
      "bulk_route"
      "None. No bulk file of 13F acceptance times is known here."
      "What is the smallest permitted bulk route to acceptance times for all 13F-HR and \
       13F-HR/A filings from December 2024 to August 2025? State size, request limits \
       and terms."
      "The history needs about one small request per filing."
  ]
;;

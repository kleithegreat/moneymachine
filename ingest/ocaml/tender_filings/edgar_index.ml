type row =
  { cik : string
  ; company : string
  ; form : string
  ; filed : string
  ; accession : string
  }

type kind =
  | Tender_original
  | Tender_amendment
  | Pre_commencement
  | Interval_notice
  | Fund_report
  | Operating_report
  | Bdc_election
  | Bdc_withdrawal
  | Exchange_registration
  | Exchange_removal
  | Deregistration

let kind form =
  let base =
    match String.index_opt form '/' with
    | Some i -> String.sub form 0 i
    | None -> form
  in
  match form, base with
  | "SC TO-I", _ -> Some Tender_original
  | _, "SC TO-I" -> Some Tender_amendment
  | _, "SC TO-C" -> Some Pre_commencement
  | _, ("N-23C3A" | "N-23C3B" | "N-23C3C") -> Some Interval_notice
  | ( _
    , ( "N-CSR"
      | "N-CSRS"
      | "NSAR-A"
      | "NSAR-B"
      | "N-CEN"
      | "NPORT-P"
      | "NPORT-EX"
      | "N-Q"
      | "N-2" ) ) -> Some Fund_report
  | _, ("10-K" | "10-Q" | "10-KT" | "10-QT") -> Some Operating_report
  | _, "N-54A" -> Some Bdc_election
  | _, "N-54C" -> Some Bdc_withdrawal
  | _, "8-A12B" -> Some Exchange_registration
  | _, ("25" | "25-NSE") -> Some Exchange_removal
  | _, ("N-8F" | "N-8F ORDR" | "N-8F NTC" | "40-8F-L" | "40-8F-M" | "40-8F-A" | "40-8F-B")
    -> Some Deregistration
  | _ -> None
;;

exception Refused of string

type stats =
  { rows : int
  ; malformed : int
  ; malformed_tender : string option list
  }

let all_digits s =
  s <> ""
  && String.for_all
       (function
         | '0' .. '9' -> true
         | _ -> false)
       s
;;

let canonical_form f =
  let f = String.uppercase_ascii (String.trim f) in
  let long = "SCHEDULE TO-" in
  if String.starts_with ~prefix:long f
  then "SC TO-" ^ String.sub f (String.length long) (String.length f - String.length long)
  else f
;;

(* A company name may itself hold '|': the fixed fields are the first and the last three. *)
let parse_row line =
  match String.split_on_char '|' line with
  | cik :: rest when List.length rest >= 4 ->
    (match List.rev rest with
     | path :: filed :: form :: name ->
       let cik = String.trim cik
       and path = String.trim path in
       let file = Filename.basename path in
       (match Clock.parse_date (String.trim filed) with
        | Some filed
          when all_digits cik
               && String.length cik <= 10
               && String.trim form <> ""
               && String.starts_with ~prefix:"edgar/data/" path
               && Filename.check_suffix file ".txt"
               && String.length file = 24 ->
          Some
            { cik = String.make (10 - String.length cik) '0' ^ cik
            ; company = String.trim (String.concat "|" (List.rev name))
            ; form = canonical_form form
            ; filed
            ; accession = Filename.chop_suffix file ".txt"
            }
        | _ -> None)
     | _ -> None)
  | _ -> None
;;

let mentions_tender line =
  let n = String.length line in
  let rec go i =
    i + 4 <= n
    &&
    match String.sub line i 4 with
    | "TO-I" | "TO-C" -> true
    | _ -> go (i + 1)
  in
  go 0
;;

(* A line source over a plain or gzipped file. *)
let with_lines path f =
  if Filename.check_suffix path ".gz"
  then (
    let ic = Gzip.open_in path in
    let chunk = Bytes.create 65536
    and have = ref 0
    and at = ref 0
    and line = Buffer.create 256 in
    let rec next () =
      if !at >= !have
      then (
        have := Gzip.input ic chunk 0 (Bytes.length chunk);
        at := 0);
      if !have = 0
      then
        if Buffer.length line = 0
        then None
        else (
          let s = Buffer.contents line in
          Buffer.clear line;
          Some s)
      else (
        match Bytes.index_from_opt chunk !at '\n' with
        | Some i when i < !have ->
          Buffer.add_subbytes line chunk !at (i - !at);
          at := i + 1;
          let s = Buffer.contents line in
          Buffer.clear line;
          Some s
        | _ ->
          Buffer.add_subbytes line chunk !at (!have - !at);
          at := !have;
          next ())
    in
    Fun.protect ~finally:(fun () -> Gzip.close_in ic) (fun () -> f next))
  else (
    let ic = open_in_bin path in
    Fun.protect
      ~finally:(fun () -> close_in ic)
      (fun () -> f (fun () -> In_channel.input_line ic)))
;;

let scan path f =
  let name = Filename.basename path in
  let refuse m = raise (Refused (name ^ ": " ^ m)) in
  let is_header l =
    String.lowercase_ascii (String.trim l)
    |> fun l ->
    l = "cik|company name|form type|date filed|file name"
    || l = "cik|company name|form type|date filed|filename"
  in
  with_lines path (fun next ->
    let rec header () =
      match next () with
      | None -> refuse "no master index header"
      | Some l -> if is_header l then () else header ()
    in
    header ();
    let rec go line_no st =
      match next () with
      | None -> st
      | Some l ->
        let l = String.trim l in
        if l = "" || String.for_all (Char.equal '-') l
        then go (line_no + 1) st
        else (
          match parse_row l with
          | Some r ->
            if r.filed >= Clock.protected_from
            then
              refuse
                (Printf.sprintf
                   "row %d is dated %s or later. Use daily indexes that stop before it."
                   line_no
                   Clock.protected_from);
            f r;
            go (line_no + 1) { st with rows = st.rows + 1 }
          | None ->
            go
              (line_no + 1)
              { st with
                malformed = st.malformed + 1
              ; malformed_tender =
                  (if mentions_tender (String.uppercase_ascii l)
                   then
                     List.find_map
                       (fun f -> Clock.parse_date (String.trim f))
                       (String.split_on_char '|' l)
                     :: st.malformed_tender
                   else st.malformed_tender)
              })
    in
    go 1 { rows = 0; malformed = 0; malformed_tender = [] })
;;

module Coverage = struct
  type t = (string, unit) Hashtbl.t

  let create () = Hashtbl.create 4096
  let add t d = if not (Hashtbl.mem t d) then Hashtbl.add t d ()

  let gaps t ~from ~until =
    let rec go d run acc =
      let close acc =
        match run with
        | [] | [ _ ] | [ _; _ ] -> acc
        | last :: _ -> (List.nth run (List.length run - 1), last) :: acc
      in
      if d > until
      then List.rev (close acc)
      else (
        let next = Clock.add_days d 1 in
        if not (Clock.is_weekday d)
        then go next run acc
        else if Hashtbl.mem t d
        then go next [] (close acc)
        else go next (d :: run) acc)
    in
    go from [] []
  ;;
end

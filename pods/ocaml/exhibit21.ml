(* Study C: offline SEC 10-K Exhibit 21 parser and blind-audit gate.

   Implements the Wave 11 field schema (audit/context/2026-12-14-wave11-sources.md
   section 4) for the Panama route-link audit (wiki/research/panama-canal/feasibility.md).
   Synthetic fixtures only: no EDGAR access, no equity returns.

   Invariants:
   - A filing enters a week's consignee roster only if its acceptance
     timestamp is strictly before that Tuesday 16:30:00 America/New_York and
     our client receipt is strictly after acceptance and strictly before the
     same cutoff. The date-only filing date never gates.
   - Interim 8-K / 10-Q ownership events apply only if accepted after the
     base filing and accepted and received before the cutoff; later events
     are not yet known.
   - Every instant is checked against the protected forward window
     [2026-11-01, 2027-01-31) by both its UTC and its New York date.
   - A cohort audit refuses to run if any record says equity returns were
     accessed, and its report is frozen by a SHA-256 digest before any
     unblinding. *)

(* ---- Calendar and America/New_York time ---- *)

let days_from_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let mp = (m + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

let civil_from_days z =
  let z = z + 719468 in
  let era = (if z >= 0 then z else z - 146096) / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let d = doy - (((153 * mp) + 2) / 5) + 1 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  let y = yoe + (era * 400) + if m <= 2 then 1 else 0 in
  y, m, d
;;

(* 0 = Sunday. 1970-01-01 was a Thursday. *)
let weekday days = ((days mod 7) + 7 + 4) mod 7

let days_in_month y m =
  match m with
  | 2 -> if (y mod 4 = 0 && y mod 100 <> 0) || y mod 400 = 0 then 29 else 28
  | 4 | 6 | 9 | 11 -> 30
  | _ -> 31
;;

let valid_date y m d = m >= 1 && m <= 12 && d >= 1 && d <= days_in_month y m

(* n-th Sunday (1-based) of a month, as days since the epoch. *)
let nth_sunday y m n =
  let first = days_from_civil y m 1 in
  first + ((7 - weekday first) mod 7) + (7 * (n - 1))
;;

let floor_div a b = if a >= 0 then a / b else ((a + 1) / b) - 1

(* US rules since 2007: EDT from the second Sunday of March 02:00 EST (07:00
   UTC) to the first Sunday of November 02:00 EDT (06:00 UTC). *)
let ny_offset_hours utc =
  let y, _, _ = civil_from_days (floor_div utc 86400) in
  if y < 2007 then invalid_arg "New York offsets are implemented for 2007 onward";
  let start = (nth_sunday y 3 2 * 86400) + (7 * 3600) in
  let stop = (nth_sunday y 11 1 * 86400) + (6 * 3600) in
  if utc >= start && utc < stop then -4 else -5
;;

(* A New York wall-clock time to UTC; refuses times skipped or repeated by a
   DST transition. *)
let ny_local_to_utc y mo d h mi s =
  if (not (valid_date y mo d)) || h < 0 || h > 23 || mi < 0 || mi > 59 || s < 0 || s > 59
  then Error "invalid date or time"
  else if y < 2007
  then Error "New York offsets are implemented for 2007 onward"
  else (
    let local = (days_from_civil y mo d * 86400) + (h * 3600) + (mi * 60) + s in
    match
      List.filter (fun off -> ny_offset_hours (local - (off * 3600)) = off) [ -5; -4 ]
    with
    | [ off ] -> Ok (local - (off * 3600))
    | [] -> Error "local time skipped by the DST change"
    | _ -> Error "local time repeated by the DST change")
;;

let render_utc t =
  let y, m, d = civil_from_days (floor_div t 86400) in
  let r = t - (floor_div t 86400 * 86400) in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02dZ"
    y
    m
    d
    (r / 3600)
    (r / 60 mod 60)
    (r mod 60)
;;

let render_ny t =
  let off = ny_offset_hours t in
  let l = t + (off * 3600) in
  let y, m, d = civil_from_days (floor_div l 86400) in
  let r = l - (floor_div l 86400 * 86400) in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d-%02d:00"
    y
    m
    d
    (r / 3600)
    (r / 60 mod 60)
    (r mod 60)
    (-off)
;;

let digits s = String.length s > 0 && String.for_all (fun c -> c >= '0' && c <= '9') s

let int_sub s pos len =
  let x = String.sub s pos len in
  if digits x then Some (int_of_string x) else None
;;

(* "YYYYMMDDHHMMSS" (EDGAR ACCEPTANCE-DATETIME, New York wall clock) or
   ISO-8601 "YYYY-MM-DDTHH:MM:SS" with "Z" or a +-HH:MM offset. *)
let parse_instant s =
  let s = String.trim s in
  let n = String.length s in
  let field pos len = int_sub s pos len in
  if n = 14 && digits s
  then (
    match field 0 4, field 4 2, field 6 2, field 8 2, field 10 2, field 12 2 with
    | Some y, Some mo, Some d, Some h, Some mi, Some se -> ny_local_to_utc y mo d h mi se
    | _ -> Error ("bad timestamp " ^ s))
  else if
    n >= 20 && s.[4] = '-' && s.[7] = '-' && s.[10] = 'T' && s.[13] = ':' && s.[16] = ':'
  then (
    match field 0 4, field 5 2, field 8 2, field 11 2, field 14 2, field 17 2 with
    | Some y, Some mo, Some d, Some h, Some mi, Some se
      when valid_date y mo d && h < 24 && mi < 60 && se < 60 ->
      let local = (days_from_civil y mo d * 86400) + (h * 3600) + (mi * 60) + se in
      let tz = String.sub s 19 (n - 19) in
      if tz = "Z"
      then Ok local
      else if String.length tz = 6 && (tz.[0] = '+' || tz.[0] = '-') && tz.[3] = ':'
      then (
        match int_sub tz 1 2, int_sub tz 4 2 with
        | Some oh, Some om when oh <= 14 && om < 60 ->
          let off = ((oh * 3600) + (om * 60)) * if tz.[0] = '-' then -1 else 1 in
          Ok (local - off)
        | _ -> Error ("bad offset in " ^ s))
      else Error ("bad offset in " ^ s)
    | _ -> Error ("bad timestamp " ^ s))
  else Error ("bad timestamp " ^ s)
;;

let parse_date s =
  let s = String.trim s in
  let ok y m d =
    if valid_date y m d
    then Ok (Printf.sprintf "%04d-%02d-%02d" y m d)
    else Error ("bad date " ^ s)
  in
  if String.length s = 8 && digits s
  then
    ok
      (int_of_string (String.sub s 0 4))
      (int_of_string (String.sub s 4 2))
      (int_of_string (String.sub s 6 2))
  else if String.length s = 10 && s.[4] = '-' && s.[7] = '-'
  then (
    match int_sub s 0 4, int_sub s 5 2, int_sub s 8 2 with
    | Some y, Some m, Some d -> ok y m d
    | _ -> Error ("bad date " ^ s))
  else Error ("bad date " ^ s)
;;

(* ---- Forward-window guard ---- *)

let window_start = days_from_civil 2026 11 1
let window_end = days_from_civil 2027 1 31

let in_forward_window t =
  let utc_day = floor_div t 86400 in
  let ny_day = floor_div (t + (ny_offset_hours t * 3600)) 86400 in
  List.exists (fun d -> d >= window_start && d < window_end) [ utc_day; ny_day ]
;;

let guard_instant what t =
  if in_forward_window t
  then Error (what ^ " falls in the protected forward window [2026-11-01, 2027-01-31)")
  else Ok t
;;

(* ---- Roster week ---- *)

(* The cutoff of the roster week named by its Tuesday: 16:30:00 New York. *)
let tuesday_cutoff date =
  match parse_date date with
  | Error e -> Error e
  | Ok iso ->
    let y = int_of_string (String.sub iso 0 4)
    and m = int_of_string (String.sub iso 5 2)
    and d = int_of_string (String.sub iso 8 2) in
    if weekday (days_from_civil y m d) <> 2
    then Error (iso ^ " is not a Tuesday")
    else Result.bind (ny_local_to_utc y m d 16 30 0) (guard_instant "roster cutoff")
;;

(* ---- Record types (Wave 11 schema) ---- *)

type form_type =
  | Form_10k
  | Form_10k_a
  | Form_20f

let form_name = function
  | Form_10k -> "10-K"
  | Form_10k_a -> "10-K/A"
  | Form_20f -> "20-F"
;;

type omission =
  | Full_list
  | Incorp_by_ref of string (* accession of the referenced earlier filing *)
  | Omitted_insignificant (* S-X 1-02(w): the list is partial *)

type subsidiary =
  { legal_name : string
  ; jurisdiction : string
  ; parent_ownership_notes : string (* verbatim notes, % if < 100, tier *)
  ; tier : int (* 0 = direct; indentation depth otherwise *)
  }

type delta_kind =
  | Acquired of subsidiary
  | Divested of string

type ownership_event =
  { ev_accession : string
  ; ev_form : string (* 8-K or 10-Q *)
  ; ev_item : string (* e.g. 2.01 *)
  ; ev_accepted : int (* UTC seconds *)
  ; ev_receipt : int (* UTC seconds; our receipt *)
  ; ev_kind : delta_kind
  }

type interim_delta =
  { checked : bool
  ; events : ownership_event list
  }

type filing =
  { cik : string (* 10 digits *)
  ; company_name : string
  ; accession_number : string
  ; form_type : form_type
  ; exhibit_doc_type : string
  ; filename : string
  ; exhibit_bytes : int
  ; exhibit_sha256 : string
  ; filing_date : string (* YYYY-MM-DD; never used for gating *)
  ; acceptance_dissemination_ts : int (* UTC seconds *)
  ; client_receipt_utc : int option
  ; subsidiaries : subsidiary list
  ; omission_or_ref_flag : omission
  ; interim_ownership_delta : interim_delta
  ; blind_audit_guard : bool (* equity_returns_accessed; must be false *)
  }

(* ---- Text helpers ---- *)

let lower = String.lowercase_ascii

let find_from s sub from =
  let n = String.length s
  and k = String.length sub in
  let rec go i =
    if i + k > n then None else if String.sub s i k = sub then Some i else go (i + 1)
  in
  if from < 0 then None else go from
;;

let contains s sub = find_from s sub 0 <> None

let split_on_string sep s =
  let k = String.length sep in
  let rec go from acc =
    match find_from s sep from with
    | Some i -> go (i + k) (String.sub s from (i - from) :: acc)
    | None -> List.rev (String.sub s from (String.length s - from) :: acc)
  in
  go 0 []
;;

let collapse_spaces s =
  let b = Buffer.create (String.length s) in
  let prev_space = ref true in
  String.iter
    (fun c ->
       let c = if c = '\t' || c = '\n' || c = '\r' then ' ' else c in
       if c = ' '
       then (
         if not !prev_space then Buffer.add_char b ' ';
         prev_space := true)
       else (
         Buffer.add_char b c;
         prev_space := false))
    s;
  String.trim (Buffer.contents b)
;;

let strip_tags s =
  let b = Buffer.create (String.length s) in
  let depth = ref 0 in
  String.iter
    (fun c ->
       if c = '<'
       then incr depth
       else if c = '>' && !depth > 0
       then decr depth
       else if !depth = 0
       then Buffer.add_char b c)
    s;
  Buffer.contents b
;;

(* Named and numeric entities seen in EDGAR exhibits; NBSP becomes a space so
   that indentation can be measured. *)
let decode_entities s =
  let b = Buffer.create (String.length s) in
  let n = String.length s in
  let rec go i =
    if i >= n
    then ()
    else if s.[i] = '&'
    then (
      match String.index_from_opt s i ';' with
      | Some j when j - i <= 8 ->
        let name = String.sub s (i + 1) (j - i - 1) in
        let rep =
          match lower name with
          | "amp" -> Some "&"
          | "nbsp" | "#160" | "#xa0" -> Some " "
          | "lt" -> Some "<"
          | "gt" -> Some ">"
          | "quot" -> Some "\""
          | "apos" | "#39" | "#8217" | "#x2019" -> Some "'"
          | "#8211" | "#8212" | "#x2013" | "#x2014" -> Some "-"
          | _ ->
            if
              String.length name > 1
              && name.[0] = '#'
              && digits (String.sub name 1 (String.length name - 1))
            then (
              let code = int_of_string (String.sub name 1 (String.length name - 1)) in
              if code >= 32 && code < 127
              then Some (String.make 1 (Char.chr code))
              else None)
            else None
        in
        (match rep with
         | Some r ->
           Buffer.add_string b r;
           go (j + 1)
         | None ->
           Buffer.add_char b '&';
           go (i + 1))
      | _ ->
        Buffer.add_char b '&';
        go (i + 1))
    else (
      Buffer.add_char b s.[i];
      go (i + 1))
  in
  go 0;
  Buffer.contents b
;;

let leading_spaces s =
  let rec go i = if i < String.length s && s.[i] = ' ' then go (i + 1) else i in
  go 0
;;

(* ---- Exhibit body parsing ---- *)

(* Raw rows as (indent, cells). *)
let html_rows body =
  let lb = lower body in
  let positions tag seg_lower from until =
    let rec go i acc =
      match find_from seg_lower tag i with
      | Some j when j < until -> go (j + 1) (j :: acc)
      | _ -> List.rev acc
    in
    go from []
  in
  let rows = positions "<tr" lb 0 (String.length lb) in
  let row_end start =
    let ends =
      List.filter_map (fun t -> find_from lb t (start + 3)) [ "<tr"; "</table" ]
    in
    List.fold_left min (String.length lb) ends
  in
  List.map
    (fun start ->
       let stop = row_end start in
       let cells =
         List.sort compare (positions "<td" lb start stop @ positions "<th" lb start stop)
       in
       let rec cut = function
         | [] -> []
         | c :: rest ->
           let open_end =
             match String.index_from_opt lb c '>' with
             | Some k when k < stop -> k + 1
             | _ -> stop
           in
           let next =
             match rest with
             | n :: _ -> n
             | [] ->
               (match find_from lb "</tr" open_end with
                | Some k when k < stop -> k
                | _ -> stop)
           in
           let raw =
             decode_entities
               (strip_tags (String.sub body open_end (max 0 (next - open_end))))
           in
           let raw =
             String.map (fun c -> if c = '\n' || c = '\r' || c = '\t' then ' ' else c) raw
           in
           (leading_spaces raw, collapse_spaces raw) :: cut rest
       in
       let cells = cut cells in
       let indent =
         match List.find_opt (fun (_, t) -> t <> "") cells with
         | Some (i, _) -> i
         | None -> 0
       in
       indent, List.map snd cells)
    rows
;;

let text_rows body =
  List.map
    (fun line ->
       let line =
         decode_entities (String.map (fun c -> if c = '\r' then ' ' else c) line)
       in
       let expanded = String.concat "    " (String.split_on_char '\t' line) in
       let indent = leading_spaces expanded in
       let cells =
         if String.contains line '\t'
         then String.split_on_char '\t' line
         else if String.contains line '|'
         then String.split_on_char '|' line
         else split_on_string "  " line
       in
       indent, List.filter (fun c -> c <> "") (List.map collapse_spaces cells))
    (String.split_on_char '\n' body)
;;

let is_header cells =
  match cells with
  | first :: _ ->
    let first = lower first in
    contains first "name"
    && List.exists
         (fun c ->
            let c = lower c in
            List.exists
              (contains c)
              [ "jurisdiction"; "state"; "incorporat"; "organiz"; "country" ])
         cells
  | [] -> false
;;

(* "Name (51%)" keeps the name and moves the parenthetical to the notes. *)
let split_percentage name =
  match String.rindex_opt name '(' with
  | Some i when String.length name > 0 && name.[String.length name - 1] = ')' ->
    let inner = String.sub name (i + 1) (String.length name - i - 2) in
    if String.contains inner '%'
    then String.trim (String.sub name 0 i), Some inner
    else name, None
  | _ -> name, None
;;

let subsidiary_of_row (indent, cells) =
  let cells = List.filter (fun c -> c <> "") cells in
  let too_long = List.exists (fun c -> String.length c > 160) cells in
  match cells with
  | name :: jurisdiction :: rest
    when (not (is_header cells))
         && (not too_long)
         && List.length (String.split_on_char ' ' jurisdiction) <= 6 ->
    let name, pct = split_percentage name in
    let tier = (indent + 1) / 2 in
    let notes =
      (match pct with
       | Some p -> [ p ]
       | None -> [])
      @ rest
      @ if tier > 0 then [ Printf.sprintf "tier %d" tier ] else []
    in
    Some
      { legal_name = name
      ; jurisdiction
      ; parent_ownership_notes = String.concat "; " notes
      ; tier
      }
  | _ -> None
;;

let find_accession s =
  let n = String.length s in
  let ok i =
    i + 20 <= n
    && digits (String.sub s i 10)
    && s.[i + 10] = '-'
    && digits (String.sub s (i + 11) 2)
    && s.[i + 13] = '-'
    && digits (String.sub s (i + 14) 6)
    && (i + 20 = n || not (s.[i + 20] >= '0' && s.[i + 20] <= '9'))
    && (i = 0 || not (s.[i - 1] >= '0' && s.[i - 1] <= '9'))
  in
  let rec go i =
    if i + 20 > n then None else if ok i then Some (String.sub s i 20) else go (i + 1)
  in
  go 0
;;

let valid_accession a = String.length a = 20 && find_accession a = Some a

let parse_exhibit_body body =
  let is_html = contains (lower body) "<tr" in
  let rows = if is_html then html_rows body else text_rows body in
  let subs = List.filter_map subsidiary_of_row rows in
  let plain = lower (collapse_spaces (decode_entities (strip_tags body))) in
  let by_ref =
    contains plain "incorporated by reference"
    || contains plain "incorporated herein by reference"
  in
  let omitted =
    contains plain "1-02(w)"
    || (contains plain "omitted" && contains plain "significant subsidiar")
  in
  match subs, by_ref, omitted with
  | [], true, _ ->
    (match find_accession plain with
     | Some acc -> Ok ([], Incorp_by_ref acc)
     | None -> Error "incorporated by reference without a target accession number")
  | [], false, _ -> Error "empty Exhibit 21: no subsidiary rows"
  | subs, _, true -> Ok (subs, Omitted_insignificant)
  | subs, _, false -> Ok (subs, Full_list)
;;

(* ---- Submission parsing ---- *)

(* Header values in "KEY: value" or "<KEY>value" form; first occurrence wins. *)
let header_value header key =
  let lines = String.split_on_char '\n' header in
  List.find_map
    (fun line ->
       let t = String.trim line in
       let tag = "<" ^ key ^ ">" in
       if String.length t > String.length tag && String.sub t 0 (String.length tag) = tag
       then
         Some
           (String.trim
              (String.sub t (String.length tag) (String.length t - String.length tag)))
       else (
         match String.index_opt t ':' with
         | Some i when String.trim (String.sub t 0 i) = key ->
           Some (String.trim (String.sub t (i + 1) (String.length t - i - 1)))
         | _ -> None))
    lines
;;

let block_between s ~start ~stop from =
  match find_from s start from with
  | None -> None
  | Some i ->
    let body_start = i + String.length start in
    (match find_from s stop body_start with
     | Some j -> Some (String.sub s body_start (j - body_start), j + String.length stop)
     | None ->
       Some (String.sub s body_start (String.length s - body_start), String.length s))
;;

let documents s =
  let rec go from acc =
    match block_between s ~start:"<DOCUMENT>" ~stop:"</DOCUMENT>" from with
    | None -> List.rev acc
    | Some (doc, next) ->
      let ty = Option.value ~default:"" (header_value doc "TYPE") in
      let fname = Option.value ~default:"" (header_value doc "FILENAME") in
      let text =
        match block_between doc ~start:"<TEXT>" ~stop:"</TEXT>" 0 with
        | Some (t, _) -> t
        | None -> ""
      in
      go next ((ty, fname, text) :: acc)
  in
  go 0 []
;;

let normalize_cik s =
  let s = String.trim s in
  if digits s && String.length s <= 10
  then Ok (String.make (10 - String.length s) '0' ^ s)
  else Error ("bad CIK " ^ s)
;;

let ( let* ) = Result.bind

let require what = function
  | Some x -> Ok x
  | None -> Error ("missing " ^ what)
;;

(* Event line: accession|form|item|accepted|receipt|DIVESTED|name or
   accession|form|item|accepted|receipt|ACQUIRED|name|jurisdiction[|notes]. *)
let parse_event line =
  match List.map String.trim (String.split_on_char '|' line) with
  | acc :: form :: item :: accepted :: receipt :: kind :: rest ->
    let* () =
      if valid_accession acc then Ok () else Error ("bad event accession " ^ acc)
    in
    let* () =
      if form = "8-K" || form = "10-Q"
      then Ok ()
      else Error ("event form must be 8-K or 10-Q: " ^ form)
    in
    let* ev_accepted =
      Result.bind (parse_instant accepted) (guard_instant "event acceptance")
    in
    let* ev_receipt =
      Result.bind (parse_instant receipt) (guard_instant "event receipt")
    in
    let* () =
      if ev_receipt > ev_accepted
      then Ok ()
      else Error ("event receipt not after acceptance: " ^ acc)
    in
    let* ev_kind =
      match kind, rest with
      | "DIVESTED", [ name ] -> Ok (Divested name)
      | "ACQUIRED", name :: jurisdiction :: notes ->
        Ok
          (Acquired
             { legal_name = name
             ; jurisdiction
             ; parent_ownership_notes = String.concat "; " notes
             ; tier = 0
             })
      | _ -> Error ("bad event kind in " ^ line)
    in
    Ok
      { ev_accession = acc
      ; ev_form = form
      ; ev_item = item
      ; ev_accepted
      ; ev_receipt
      ; ev_kind
      }
  | _ -> Error ("bad event line " ^ line)
;;

let rec all_ok = function
  | [] -> Ok []
  | Ok x :: rest -> Result.map (fun r -> x :: r) (all_ok rest)
  | Error e :: _ -> Error e
;;

(* A full-text submission plus our <AUDIT> sidecar (receipt log, interim
   ownership checks and the blind-audit guard; not an EDGAR construct). *)
let parse_submission s =
  let header =
    match find_from s "<DOCUMENT>" 0 with
    | Some i -> String.sub s 0 i
    | None -> s
  in
  let hv = header_value header in
  let* cik =
    Result.bind (require "CENTRAL INDEX KEY" (hv "CENTRAL INDEX KEY")) normalize_cik
  in
  let company_name = Option.value ~default:"" (hv "COMPANY CONFORMED NAME") in
  let* accession_number = require "ACCESSION NUMBER" (hv "ACCESSION NUMBER") in
  let* () =
    if valid_accession accession_number
    then Ok ()
    else Error ("bad accession " ^ accession_number)
  in
  let* form_type =
    match hv "CONFORMED SUBMISSION TYPE" with
    | Some "10-K" -> Ok Form_10k
    | Some "10-K/A" -> Ok Form_10k_a
    | Some "20-F" -> Ok Form_20f
    | Some f -> Error ("unsupported form " ^ f)
    | None -> Error "missing CONFORMED SUBMISSION TYPE"
  in
  let* filing_date =
    Result.bind (require "FILED AS OF DATE" (hv "FILED AS OF DATE")) parse_date
  in
  let* acceptance =
    match hv "ACCEPTANCE-DATETIME" with
    | None -> Error "missing ACCEPTANCE-DATETIME: the date-only filing date cannot gate"
    | Some v -> Result.bind (parse_instant v) (guard_instant "acceptance")
  in
  let exhibit_prefix =
    match form_type with
    | Form_20f -> "EX-8"
    | Form_10k | Form_10k_a -> "EX-21"
  in
  let matches_prefix ty =
    ty = exhibit_prefix
    || (String.length ty > String.length exhibit_prefix
        && String.sub ty 0 (String.length exhibit_prefix + 1) = exhibit_prefix ^ ".")
  in
  let* ty, filename, text =
    match List.filter (fun (ty, _, _) -> matches_prefix ty) (documents s) with
    | [ d ] -> Ok d
    | [] -> Error ("no " ^ exhibit_prefix ^ " document")
    | _ -> Error ("several " ^ exhibit_prefix ^ " documents")
  in
  let* subsidiaries, omission = parse_exhibit_body text in
  let audit =
    match block_between s ~start:"<AUDIT>" ~stop:"</AUDIT>" 0 with
    | Some (a, _) -> a
    | None -> ""
  in
  let lines = String.split_on_char '\n' audit in
  let values key =
    List.filter_map
      (fun l ->
         let l = String.trim l in
         match String.index_opt l ':' with
         | Some i when String.trim (String.sub l 0 i) = key ->
           Some (String.trim (String.sub l (i + 1) (String.length l - i - 1)))
         | _ -> None)
      lines
  in
  let one key =
    match values key with
    | [ v ] -> Ok (Some v)
    | [] -> Ok None
    | _ -> Error ("repeated " ^ key)
  in
  let* receipt = one "CLIENT-RECEIPT-UTC" in
  let* client_receipt_utc =
    match receipt with
    | None -> Ok None
    | Some v ->
      let* t = Result.bind (parse_instant v) (guard_instant "client receipt") in
      if t > acceptance then Ok (Some t) else Error "client receipt not after acceptance"
  in
  let* checked = one "INTERIM-CHECKED" in
  let* checked =
    match checked with
    | Some "true" -> Ok true
    | Some "false" | None -> Ok false
    | Some v -> Error ("INTERIM-CHECKED must be true or false: " ^ v)
  in
  let* events = all_ok (List.map parse_event (values "EVENT")) in
  let* guard = one "EQUITY-RETURNS-ACCESSED" in
  let* blind_audit_guard =
    match guard with
    | Some "false" -> Ok false
    | Some "true" -> Ok true
    | Some v -> Error ("EQUITY-RETURNS-ACCESSED must be true or false: " ^ v)
    | None -> Error "missing EQUITY-RETURNS-ACCESSED (blind-audit guard)"
  in
  Ok
    { cik
    ; company_name
    ; accession_number
    ; form_type
    ; exhibit_doc_type = ty
    ; filename
    ; exhibit_bytes = String.length text
    ; exhibit_sha256 = Digestif.SHA256.(to_hex (digest_string text))
    ; filing_date
    ; acceptance_dissemination_ts = acceptance
    ; client_receipt_utc
    ; subsidiaries
    ; omission_or_ref_flag = omission
    ; interim_ownership_delta = { checked; events }
    ; blind_audit_guard
    }
;;

(* ---- Consignee names ---- *)

let corporate_suffixes =
  [ "INC"
  ; "INCORPORATED"
  ; "CORP"
  ; "CORPORATION"
  ; "CO"
  ; "COMPANY"
  ; "LLC"
  ; "LTD"
  ; "LIMITED"
  ; "LP"
  ; "LLP"
  ; "PLC"
  ; "SA"
  ; "SAS"
  ; "GMBH"
  ; "BV"
  ; "NV"
  ; "AG"
  ; "SRL"
  ; "PTE"
  ; "PTY"
  ; "SPA"
  ]
;;

(* Uppercase, punctuation to spaces (dots dropped so L.L.C. = LLC), trailing
   corporate suffixes and a leading THE removed. Exact match after this. *)
let normalize_name s =
  let s = String.uppercase_ascii s in
  let s = String.concat "" (String.split_on_char '.' s) in
  let s =
    String.map
      (fun c -> if (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') then c else ' ')
      s
  in
  let words = List.filter (fun w -> w <> "") (String.split_on_char ' ' s) in
  let words =
    match words with
    | "THE" :: (_ :: _ as rest) -> rest
    | w -> w
  in
  let rec drop_suffixes ws =
    match List.rev ws with
    | last :: (_ :: _ as rest_rev) when List.mem last corporate_suffixes ->
      drop_suffixes (List.rev rest_rev)
    | _ -> ws
  in
  String.concat " " (drop_suffixes words)
;;

(* ---- Weekly roster ---- *)

type entry_status =
  | Ready
  | Interim_unchecked
  | Unresolved_reference of string

type roster_entry =
  { r_cik : string
  ; r_company : string
  ; base_accession : string
  ; base_accepted : int
  ; omission : omission
  ; members : subsidiary list
  ; partial : bool (* omitted insignificant subsidiaries somewhere in the chain *)
  ; applied_events : string list
  ; pending_events : string list (* accepted or received at/after the cutoff *)
  ; warnings : string list
  ; status : entry_status
  }

let known_before cutoff f =
  f.acceptance_dissemination_ts < cutoff
  &&
  match f.client_receipt_utc with
  | Some r -> r > f.acceptance_dissemination_ts && r < cutoff
  | None -> false
;;

let roster_entry ~cutoff filings base =
  let same_cik =
    List.filter (fun f -> f.cik = base.cik && known_before cutoff f) filings
  in
  (* Follow incorporation by reference to earlier known filings. *)
  let rec resolve f seen =
    match f.omission_or_ref_flag with
    | Full_list -> Ok (f.subsidiaries, false)
    | Omitted_insignificant -> Ok (f.subsidiaries, true)
    | Incorp_by_ref acc ->
      if List.mem acc seen
      then Error ("reference cycle at " ^ acc)
      else (
        match
          List.find_opt
            (fun g ->
               g.accession_number = acc
               && g.acceptance_dissemination_ts < f.acceptance_dissemination_ts)
            same_cik
        with
        | Some g -> resolve g (acc :: seen)
        | None -> Error acc)
  in
  let entry members partial applied pending warnings status =
    { r_cik = base.cik
    ; r_company = base.company_name
    ; base_accession = base.accession_number
    ; base_accepted = base.acceptance_dissemination_ts
    ; omission = base.omission_or_ref_flag
    ; members
    ; partial
    ; applied_events = applied
    ; pending_events = pending
    ; warnings
    ; status
    }
  in
  match resolve base [ base.accession_number ] with
  | Error acc -> entry [] false [] [] [] (Unresolved_reference acc)
  | Ok (subs, partial) ->
    if not base.interim_ownership_delta.checked
    then entry subs partial [] [] [] Interim_unchecked
    else (
      let events =
        List.stable_sort
          (fun a b -> compare a.ev_accepted b.ev_accepted)
          base.interim_ownership_delta.events
      in
      let members, applied, pending, warnings =
        List.fold_left
          (fun (members, applied, pending, warnings) ev ->
             if ev.ev_accepted >= cutoff || ev.ev_receipt >= cutoff
             then members, applied, ev.ev_accession :: pending, warnings
             else if ev.ev_accepted <= base.acceptance_dissemination_ts
             then
               ( members
               , applied
               , pending
               , ("event " ^ ev.ev_accession ^ " predates the base filing; review by hand")
                 :: warnings )
             else (
               match ev.ev_kind with
               | Divested name ->
                 let key = normalize_name name in
                 let kept =
                   List.filter (fun s -> normalize_name s.legal_name <> key) members
                 in
                 let warnings =
                   if List.length kept = List.length members
                   then ("divested " ^ name ^ " is not on the roster") :: warnings
                   else warnings
                 in
                 kept, ev.ev_accession :: applied, pending, warnings
               | Acquired s ->
                 members @ [ s ], ev.ev_accession :: applied, pending, warnings))
          (subs, [], [], [])
          events
      in
      entry
        members
        partial
        (List.rev applied)
        (List.rev pending)
        (List.rev warnings)
        Ready)
;;

(* The latest Exhibit 21 per CIK known before the cutoff. *)
let build_roster ~cutoff filings =
  let ciks = List.sort_uniq compare (List.map (fun f -> f.cik) filings) in
  List.filter_map
    (fun cik ->
       let known = List.filter (fun f -> f.cik = cik && known_before cutoff f) filings in
       match
         List.sort
           (fun a b ->
              compare b.acceptance_dissemination_ts a.acceptance_dissemination_ts)
           known
       with
       | latest :: _ -> Some (roster_entry ~cutoff filings latest)
       | [] -> None)
    ciks
;;

type consignee_match =
  | Registrant of string (* CIK *)
  | Subsidiary of string * subsidiary
  | Ambiguous of string list
  | Unmatched
  | Unmatched_partial of string list (* partial rosters could still hide it *)

let match_consignee roster name =
  let key = normalize_name name in
  let ready = List.filter (fun e -> e.status = Ready) roster in
  let hits =
    List.concat_map
      (fun e ->
         (if normalize_name e.r_company = key then [ e.r_cik, None ] else [])
         @ List.filter_map
             (fun s ->
                if normalize_name s.legal_name = key then Some (e.r_cik, Some s) else None)
             e.members)
      ready
  in
  match List.sort_uniq compare (List.map fst hits) with
  | [] ->
    (match List.filter (fun e -> e.partial) ready with
     | [] -> Unmatched
     | ps -> Unmatched_partial (List.map (fun e -> e.r_cik) ps))
  | [ cik ] ->
    (match List.find_map (fun (_, s) -> s) hits with
     | Some s when not (List.mem (cik, None) hits) -> Subsidiary (cik, s)
     | _ -> Registrant cik)
  | ciks -> Ambiguous ciks
;;

let cleanly_matched = function
  | Registrant _ | Subsidiary _ -> true
  | Ambiguous _ | Unmatched | Unmatched_partial _ -> false
;;

(* ---- Cohort audit and blind-audit gate ---- *)

type cohort_audit =
  { week : string
  ; cutoff : int
  ; expected : int
  ; entries : roster_entry list
  ; missing_ciks : string list (* expected registrants with nothing known yet *)
  ; ready : int
  ; partial_rosters : int
  ; interim_checks_ok : bool
  ; references_ok : bool
  }

let omission_name = function
  | Full_list -> "FULL_LIST"
  | Incorp_by_ref _ -> "INCORP_BY_REF"
  | Omitted_insignificant -> "OMITTED_INSIGNIFICANT"
;;

let subsidiary_json s =
  `Assoc
    [ "subsidiary_legal_name", `String s.legal_name
    ; "jurisdiction", `String s.jurisdiction
    ; "parent_ownership_notes", `String s.parent_ownership_notes
    ]
;;

let entry_json e =
  `Assoc
    [ "cik", `String e.r_cik
    ; "base_accession", `String e.base_accession
    ; "base_acceptance", `String (render_ny e.base_accepted)
    ; "omission_or_ref_flag", `String (omission_name e.omission)
    ; "partial", `Bool e.partial
    ; "members", `List (List.map subsidiary_json e.members)
    ; "applied_events", `List (List.map (fun a -> `String a) e.applied_events)
    ; "pending_events", `List (List.map (fun a -> `String a) e.pending_events)
    ; "warnings", `List (List.map (fun a -> `String a) e.warnings)
    ; ( "status"
      , `String
          (match e.status with
           | Ready -> "ready"
           | Interim_unchecked -> "interim_unchecked"
           | Unresolved_reference a -> "unresolved_reference:" ^ a) )
    ]
;;

let filing_json f =
  let event_json ev =
    `Assoc
      ([ "accession_number", `String ev.ev_accession
       ; "form_type", `String ev.ev_form
       ; "item", `String ev.ev_item
       ; "acceptance_dissemination_ts", `String (render_ny ev.ev_accepted)
       ; "client_receipt_utc", `String (render_utc ev.ev_receipt)
       ]
       @
       match ev.ev_kind with
       | Divested n -> [ "divested", `String n ]
       | Acquired s -> [ "acquired", subsidiary_json s ])
  in
  `Assoc
    [ "cik", `String f.cik
    ; "accession_number", `String f.accession_number
    ; "form_type", `String (form_name f.form_type)
    ; "exhibit_doc_type", `String f.exhibit_doc_type
    ; "filename", `String f.filename
    ; "exhibit_bytes", `Int f.exhibit_bytes
    ; "exhibit_sha256", `String f.exhibit_sha256
    ; "filing_date", `String f.filing_date
    ; "acceptance_dissemination_ts", `String (render_ny f.acceptance_dissemination_ts)
    ; ( "client_receipt_utc"
      , match f.client_receipt_utc with
        | Some t -> `String (render_utc t)
        | None -> `Null )
    ; "subsidiaries", `List (List.map subsidiary_json f.subsidiaries)
    ; "omission_or_ref_flag", `String (omission_name f.omission_or_ref_flag)
    ; ( "incorporated_by_reference_to"
      , match f.omission_or_ref_flag with
        | Incorp_by_ref a -> `String a
        | _ -> `Null )
    ; ( "interim_ownership_delta"
      , `Assoc
          [ "checked", `Bool f.interim_ownership_delta.checked
          ; "events", `List (List.map event_json f.interim_ownership_delta.events)
          ] )
    ; "blind_audit_guard", `Assoc [ "equity_returns_accessed", `Bool f.blind_audit_guard ]
    ]
;;

let audit_json a =
  `Assoc
    [ "week", `String a.week
    ; "cutoff", `String (render_ny a.cutoff)
    ; "expected", `Int a.expected
    ; "ready", `Int a.ready
    ; "partial_rosters", `Int a.partial_rosters
    ; "interim_checks_ok", `Bool a.interim_checks_ok
    ; "references_ok", `Bool a.references_ok
    ; "missing_ciks", `List (List.map (fun c -> `String c) a.missing_ciks)
    ; "entries", `List (List.map entry_json a.entries)
    ]
;;

(* Refuses (not just flags) any record touched by equity returns. *)
let audit_cohort ~week ~expected_ciks filings =
  match List.filter (fun f -> f.blind_audit_guard) filings with
  | f :: _ ->
    Error
      ("blind-audit guard: equity returns were accessed for "
       ^ f.accession_number
       ^ "; the linkage audit is void")
  | [] ->
    let* cutoff = tuesday_cutoff week in
    let entries = build_roster ~cutoff filings in
    let have = List.map (fun e -> e.r_cik) entries in
    let missing_ciks = List.filter (fun c -> not (List.mem c have)) expected_ciks in
    Ok
      { week
      ; cutoff
      ; expected = List.length expected_ciks
      ; entries
      ; missing_ciks
      ; ready = List.length (List.filter (fun e -> e.status = Ready) entries)
      ; partial_rosters = List.length (List.filter (fun e -> e.partial) entries)
      ; interim_checks_ok =
          entries <> [] && List.for_all (fun e -> e.status <> Interim_unchecked) entries
      ; references_ok =
          List.for_all
            (fun e ->
               match e.status with
               | Unresolved_reference _ -> false
               | Ready | Interim_unchecked -> true)
            entries
      }
;;

(* Freezing records the audit digest before any equity data is opened;
   unblinding later must present the same digest. *)
type frozen =
  { audit : cohort_audit
  ; digest : string
  }

let freeze audit =
  { audit
  ; digest =
      Digestif.SHA256.(to_hex (digest_string (Yojson.Safe.to_string (audit_json audit))))
  }
;;

let unblind frozen ~digest =
  let recomputed = (freeze frozen.audit).digest in
  if digest = frozen.digest && digest = recomputed
  then Ok frozen.audit
  else Error "digest mismatch: the audit changed after freezing"
;;

(* ---- Synthetic fixtures and tests ---- *)

let submission
      ?(form = "10-K")
      ?(doc_type = "EX-21.1")
      ?(filename = "ex21-1.htm")
      ?acceptance
      ?receipt
      ?(interim = "true")
      ?(events = [])
      ?(equity = "false")
      ~cik
      ~name
      ~accession
      ~filed
      body
  =
  String.concat
    "\n"
    ([ "<SEC-HEADER>"
     ; "ACCESSION NUMBER:\t\t" ^ accession
     ; "CONFORMED SUBMISSION TYPE:\t" ^ form
     ; "FILED AS OF DATE:\t\t" ^ filed
     ]
     @ (match acceptance with
        | Some a -> [ "<ACCEPTANCE-DATETIME>" ^ a ]
        | None -> [])
     @ [ "FILER:"
       ; "\tCOMPANY DATA:"
       ; "\t\tCOMPANY CONFORMED NAME:\t\t\t" ^ name
       ; "\t\tCENTRAL INDEX KEY:\t\t\t" ^ cik
       ; "</SEC-HEADER>"
       ; "<DOCUMENT>"
       ; "<TYPE>" ^ form
       ; "<FILENAME>main.htm"
       ; "<TEXT>annual report</TEXT>"
       ; "</DOCUMENT>"
       ; "<DOCUMENT>"
       ; "<TYPE>" ^ doc_type
       ; "<FILENAME>" ^ filename
       ; "<TEXT>" ^ body ^ "</TEXT>"
       ; "</DOCUMENT>"
       ; "<AUDIT>"
       ]
     @ (match receipt with
        | Some r -> [ "CLIENT-RECEIPT-UTC: " ^ r ]
        | None -> [])
     @ [ "INTERIM-CHECKED: " ^ interim ]
     @ List.map (fun e -> "EVENT: " ^ e) events
     @ [ "EQUITY-RETURNS-ACCESSED: " ^ equity; "</AUDIT>" ])
;;

let importer_x_body =
  {|<html><body><p>Exhibit 21.1</p><p>SUBSIDIARIES OF THE REGISTRANT</p>
<table>
<tr><th>Name of Subsidiary</th><th>Jurisdiction of Incorporation or Organization</th></tr>
<tr><td>Pacific Rim Sourcing LLC</td><td>Delaware</td></tr>
<tr><td>&nbsp;&nbsp;Pacific Rim Sourcing (Shenzhen) Co., Ltd.</td><td>People&#8217;s Republic of China</td></tr>
<tr><td>Gulf Coast Distribution, Inc.</td><td>Texas</td></tr>
<tr><td>Harbor Freight Partners LP (51%)</td><td>Delaware</td><td>joint venture</td></tr>
<tr><td>Eastern Seaboard Imports Corp.</td><td>New Jersey</td></tr>
</table></body></html>|}
;;

let cik_x = "0999900001"

let importer_x_filing_text =
  submission
    ~cik:cik_x
    ~name:"Synthetic Importer X Holdings Inc"
    ~accession:"0999900001-26-000010"
    ~filed:"20260226"
    ~acceptance:"20260226163105"
    ~receipt:"2026-02-26T21:45:00Z"
    ~events:
      [ "0999900001-26-000031|8-K|2.01|2026-06-15T08:05:00-04:00|2026-06-15T12:10:00Z|DIVESTED|Eastern \
         Seaboard Imports Corporation"
      ; "0999900001-26-000040|10-Q|Note \
         3|2026-08-04T16:05:00-04:00|2026-08-04T20:30:00Z|ACQUIRED|Bayou Cold Chain \
         LLC|Louisiana"
      ; "0999900001-26-000035|8-K|2.01|2026-06-16T16:30:00-04:00|2026-06-16T20:31:00Z|ACQUIRED|Late \
         Harbor LLC|Georgia"
      ]
    importer_x_body
;;

let check name cond = if not cond then failwith ("exhibit21 check failed: " ^ name)

let ok_or_fail = function
  | Ok x -> x
  | Error e -> failwith ("exhibit21: unexpected error " ^ e)
;;

let is_error_with sub = function
  | Error e -> contains e sub
  | Ok _ -> false
;;

let at y m d h mi s = ok_or_fail (ny_local_to_utc y m d h mi s)

let run_tests () =
  print_endline "  exhibit21: calendar, parser, roster and blind-audit gate";
  (* Calendar and New York time. *)
  check "epoch weekday" (weekday 0 = 4);
  check "2026-03-08 is DST start" (nth_sunday 2026 3 2 = days_from_civil 2026 3 8);
  check "2026-11-01 is DST end" (nth_sunday 2026 11 1 = days_from_civil 2026 11 1);
  for z = -800 to 30000 do
    let y, m, d = civil_from_days z in
    if days_from_civil y m d <> z then failwith "civil round trip"
  done;
  check
    "EST cutoff"
    (ok_or_fail (tuesday_cutoff "2026-03-03")
     = ok_or_fail (parse_instant "2026-03-03T21:30:00Z"));
  check
    "EDT cutoff"
    (ok_or_fail (tuesday_cutoff "2026-03-10")
     = ok_or_fail (parse_instant "2026-03-10T20:30:00Z"));
  check "not a Tuesday" (is_error_with "not a Tuesday" (tuesday_cutoff "2026-03-04"));
  check
    "window cutoff refused"
    (is_error_with "forward window" (tuesday_cutoff "2026-11-03"));
  check "gap time refused" (is_error_with "skipped" (parse_instant "20260308023000"));
  check
    "repeated time refused"
    (is_error_with "repeated" (parse_instant "20251102013000"));
  check
    "EDGAR wall clock = ISO offset"
    (parse_instant "20260615080500" = parse_instant "2026-06-15T08:05:00-04:00");
  check "render NY" (render_ny (at 2026 2 26 16 31 5) = "2026-02-26T16:31:05-05:00");
  check "render NY summer" (render_ny (at 2026 6 15 8 5 0) = "2026-06-15T08:05:00-04:00");
  (* The window is checked by UTC and by New York date. *)
  check "window by NY date" (in_forward_window (at 2026 11 1 0 30 0));
  check
    "window by UTC date"
    (in_forward_window (ok_or_fail (parse_instant "2026-11-01T02:00:00Z")));
  check
    "before window"
    (not (in_forward_window (ok_or_fail (parse_instant "2026-10-31T03:59:59Z"))));
  check
    "after window"
    (not (in_forward_window (ok_or_fail (parse_instant "2027-01-31T05:00:00Z"))));
  (* Parsing the Importer X fixture. *)
  let fx = ok_or_fail (parse_submission importer_x_filing_text) in
  check "cik" (fx.cik = cik_x);
  check "form" (fx.form_type = Form_10k && fx.exhibit_doc_type = "EX-21.1");
  check "filing date" (fx.filing_date = "2026-02-26");
  check
    "acceptance"
    (render_ny fx.acceptance_dissemination_ts = "2026-02-26T16:31:05-05:00");
  check "full list" (fx.omission_or_ref_flag = Full_list);
  check "five subsidiaries" (List.length fx.subsidiaries = 5);
  let sz = List.nth fx.subsidiaries 1 in
  check "entity decoded" (sz.jurisdiction = "People's Republic of China");
  check "indent tier" (sz.tier = 1 && sz.parent_ownership_notes = "tier 1");
  let jv = List.nth fx.subsidiaries 3 in
  check
    "ownership percentage"
    (jv.legal_name = "Harbor Freight Partners LP"
     && jv.parent_ownership_notes = "51%; joint venture");
  check "events parsed" (List.length fx.interim_ownership_delta.events = 3);
  check
    "exhibit hash"
    (fx.exhibit_sha256 = Digestif.SHA256.(to_hex (digest_string importer_x_body)));
  (* Text exhibit, incorporation by reference and an S-X 1-02(w) omission. *)
  let cik_y = "999900002" in
  let y25 =
    submission
      ~cik:cik_y
      ~name:"Synthetic Importer Y Corp"
      ~accession:"0999900002-25-000007"
      ~filed:"20250303"
      ~acceptance:"20250303170210"
      ~receipt:"2025-03-03T22:30:00Z"
      ~doc_type:"EX-21"
      ~filename:"ex21.txt"
      "SUBSIDIARIES\n\
       Name\tState of Incorporation\n\
       Y Ocean Freight L.L.C.\tDelaware\n\
      \  Y Ocean Freight (Vietnam) Ltd.\tVietnam\n"
  in
  let y26 =
    submission
      ~cik:cik_y
      ~name:"Synthetic Importer Y Corp"
      ~accession:"0999900002-26-000009"
      ~filed:"20260302"
      ~acceptance:"20260302161500"
      ~receipt:"2026-03-02T21:20:00Z"
      ~filename:"ex21.htm"
      "<p>The information required by this exhibit is incorporated by reference to \
       Exhibit 21 of the Registrant's Annual Report on Form 10-K (accession no. \
       0999900002-25-000007).</p>"
  in
  let cik_z = "0999900003" in
  let z26 =
    submission
      ~cik:cik_z
      ~name:"Synthetic Importer Z Ltd"
      ~accession:"0999900003-26-000004"
      ~filed:"20260227"
      ~acceptance:"20260227091500"
      ~receipt:"2026-02-27T14:20:00Z"
      ~interim:"false"
      "Z Trading LLC | Delaware\n\
       Z Home Goods Inc. | Ohio\n\n\
       Pursuant to Item 601(b)(21)(ii) of Regulation S-K, the names of certain \
       subsidiaries have been omitted because, considered in the aggregate, they would \
       not constitute a significant subsidiary as defined in Rule 1-02(w) of Regulation \
       S-X."
  in
  let fy25 = ok_or_fail (parse_submission y25) in
  let fy26 = ok_or_fail (parse_submission y26) in
  let fz = ok_or_fail (parse_submission z26) in
  check "cik padded" (fy25.cik = "0999900002");
  check
    "text rows"
    (List.map (fun s -> s.legal_name) fy25.subsidiaries
     = [ "Y Ocean Freight L.L.C."; "Y Ocean Freight (Vietnam) Ltd." ]);
  check "text tier" ((List.nth fy25.subsidiaries 1).tier = 1);
  check "by reference" (fy26.omission_or_ref_flag = Incorp_by_ref "0999900002-25-000007");
  check
    "omitted"
    (fz.omission_or_ref_flag = Omitted_insignificant && List.length fz.subsidiaries = 2);
  (* Refusals. *)
  let refuse sub text =
    check ("refuse: " ^ sub) (is_error_with sub (parse_submission text))
  in
  let base
        ?acceptance
        ?receipt
        ?form
        ?doc_type
        ?equity
        ?(cik = cik_x)
        ?(accession = "0999900001-26-000011")
        body
    =
    submission
      ?acceptance
      ?receipt
      ?form
      ?doc_type
      ?equity
      ~cik
      ~name:"N"
      ~accession
      ~filed:"20260226"
      body
  in
  refuse "date-only filing date cannot gate" (base importer_x_body);
  refuse "bad CIK" (base ~acceptance:"20260226120000" ~cik:"12AB" importer_x_body);
  refuse
    "bad accession"
    (base ~acceptance:"20260226120000" ~accession:"999-26-1" importer_x_body);
  refuse
    "no EX-21 document"
    (base ~acceptance:"20260226120000" ~doc_type:"EX-99.1" importer_x_body);
  refuse
    "no EX-8 document"
    (base ~acceptance:"20260226120000" ~form:"20-F" importer_x_body);
  refuse
    "unsupported form"
    (base ~acceptance:"20260226120000" ~form:"8-K" importer_x_body);
  refuse "forward window" (base ~acceptance:"20261103100000" importer_x_body);
  refuse "skipped" (base ~acceptance:"20260308023000" importer_x_body);
  refuse
    "empty Exhibit 21"
    (base ~acceptance:"20260226120000" "<p>Subsidiaries: none.</p>");
  refuse
    "without a target accession"
    (base
       ~acceptance:"20260226120000"
       "<p>Incorporated by reference to the prior annual report.</p>");
  refuse
    "receipt not after acceptance"
    (base ~acceptance:"20260226120000" ~receipt:"2026-02-26T17:00:00Z" importer_x_body);
  refuse
    "EQUITY-RETURNS-ACCESSED must be"
    (base ~acceptance:"20260226120000" ~equity:"maybe" importer_x_body);
  let fpi =
    submission
      ~form:"20-F"
      ~doc_type:"EX-8.1"
      ~cik:"999900004"
      ~name:"Synthetic FPI plc"
      ~accession:"0999900004-26-000002"
      ~filed:"20260410"
      ~acceptance:"20260410060101"
      ~receipt:"2026-04-10T10:30:00Z"
      importer_x_body
  in
  check "20-F exhibit 8" ((ok_or_fail (parse_submission fpi)).form_type = Form_20f);
  (* Names. *)
  check
    "normalize"
    (normalize_name "Eastern Seaboard Imports Corporation"
     = normalize_name "EASTERN SEABOARD IMPORTS CORP.");
  check
    "normalize LLC"
    (normalize_name "Y Ocean Freight L.L.C." = normalize_name "Y Ocean Freight LLC");
  check "normalize keeps core" (normalize_name "The Co" = "CO");
  (* Rosters: the strict 16:30 boundary and receipt timing. *)
  let at_cutoff ?(receipt = "2026-03-03T21:40:00Z") acceptance =
    ok_or_fail
      (parse_submission
         (submission
            ~cik:"0999900005"
            ~name:"Boundary Co"
            ~accession:"0999900005-26-000001"
            ~filed:"20260303"
            ~acceptance
            ~receipt
            importer_x_body))
  in
  let cut = ok_or_fail (tuesday_cutoff "2026-03-03") in
  check "16:30:00 excluded" (not (known_before cut (at_cutoff "20260303163000")));
  check
    "accepted in time, received after the cutoff"
    (not (known_before cut (at_cutoff "20260303162958")));
  check
    "accepted 16:29:58, received 16:29:59"
    (known_before cut (at_cutoff ~receipt:"2026-03-03T21:29:59Z" "20260303162958"));
  check
    "no receipt, no entry"
    (not
       (known_before cut { (at_cutoff "20260303100000") with client_receipt_utc = None }));
  let filings = [ fx; fy25; fy26; fz ] in
  let roster week = build_roster ~cutoff:(ok_or_fail (tuesday_cutoff week)) filings in
  let entry week cik = List.find (fun e -> e.r_cik = cik) (roster week) in
  (* Week of 2026-02-24: X and Z not yet filed; Y uses its 2025 list. *)
  check "early week" (List.map (fun e -> e.r_cik) (roster "2026-02-24") = [ "0999900002" ]);
  check
    "2025 list"
    ((entry "2026-02-24" "0999900002").base_accession = "0999900002-25-000007");
  (* Week of 2026-03-03: Y's reference resolves; Z is partial and unchecked. *)
  let ey = entry "2026-03-03" "0999900002" in
  check
    "reference resolved"
    (ey.base_accession = "0999900002-26-000009"
     && List.length ey.members = 2
     && ey.status = Ready);
  let ez = entry "2026-03-03" cik_z in
  check "partial roster" (ez.partial && ez.status = Interim_unchecked);
  (* Divestiture: on the roster through 2026-06-09, dropped from 2026-06-16;
     the 8-K at exactly 16:30 on 06-16 waits a week; the 10-Q acquisition
     enters in August. *)
  let names week = List.map (fun s -> s.legal_name) (entry week cik_x).members in
  check
    "before divestiture"
    (List.mem "Eastern Seaboard Imports Corp." (names "2026-06-09"));
  let e16 = entry "2026-06-16" cik_x in
  check
    "divested dropped"
    (not (List.mem "Eastern Seaboard Imports Corp." (names "2026-06-16")));
  check
    "boundary event pending"
    (e16.pending_events = [ "0999900001-26-000035"; "0999900001-26-000040" ]);
  check "boundary event next week" (List.mem "Late Harbor LLC" (names "2026-06-23"));
  check
    "acquisition later"
    (List.mem "Bayou Cold Chain LLC" (names "2026-08-11")
     && not (List.mem "Bayou Cold Chain LLC" (names "2026-08-04")));
  (* Unresolved reference: the referenced filing is unknown. *)
  let lone = build_roster ~cutoff:(ok_or_fail (tuesday_cutoff "2026-03-03")) [ fy26 ] in
  check
    "unresolved reference"
    ((List.hd lone).status = Unresolved_reference "0999900002-25-000007");
  (* Consignee matching. *)
  let r = roster "2026-06-16" in
  check
    "subsidiary match"
    (match match_consignee r "PACIFIC RIM SOURCING, L.L.C." with
     | Subsidiary (c, _) -> c = cik_x
     | _ -> false);
  check
    "registrant match"
    (match_consignee r "Synthetic Importer Y Corporation" = Registrant "0999900002");
  check
    "divested unmatched"
    (match_consignee
       (List.filter (fun e -> e.status = Ready) r)
       "Eastern Seaboard Imports"
     = Unmatched);
  let r_static = roster "2026-06-09" in
  check
    "static roster would match"
    (cleanly_matched (match_consignee r_static "Eastern Seaboard Imports"));
  let rz =
    List.map (fun e -> if e.r_cik = cik_z then { e with status = Ready } else e) r
  in
  check
    "partial roster cannot rule out"
    (match_consignee rz "Unknown Trading" = Unmatched_partial [ cik_z ]);
  (* A 60-importer cohort through the parser, and the blind-audit gate. *)
  (* Even importers are accepted Tuesday 2026-03-03 at 16:29:SS (SS = i <= 58)
     and received 16:29:59; odd ones at 16:30:SS, received 16:45. *)
  let cohort_text i ~equity =
    let cik = Printf.sprintf "09999%05d" (100 + i) in
    let acceptance, receipt =
      if i mod 2 = 0
      then Printf.sprintf "202603031629%02d" i, "2026-03-03T21:29:59Z"
      else Printf.sprintf "202603031630%02d" i, "2026-03-03T21:45:00Z"
    in
    submission
      ~cik
      ~name:(Printf.sprintf "Cohort Importer %02d Inc" i)
      ~accession:(Printf.sprintf "%s-26-%06d" cik i)
      ~filed:"20260303"
      ~acceptance
      ~receipt
      ~equity
      (Printf.sprintf
         "<table><tr><td>Cohort Sub %02d LLC</td><td>Delaware</td></tr></table>"
         i)
  in
  let cohort ~tainted =
    List.init 60 (fun i ->
      ok_or_fail
        (parse_submission
           (cohort_text i ~equity:(if tainted = Some i then "true" else "false"))))
  in
  let ciks = List.init 60 (fun i -> Printf.sprintf "09999%05d" (100 + i)) in
  let clean = cohort ~tainted:None in
  let a = ok_or_fail (audit_cohort ~week:"2026-03-03" ~expected_ciks:ciks clean) in
  check "cohort ready" (a.ready = 30 && List.length a.missing_ciks = 30);
  check "cohort interim ok" (a.interim_checks_ok && a.references_ok);
  let a_next = ok_or_fail (audit_cohort ~week:"2026-03-10" ~expected_ciks:ciks clean) in
  check "next week complete" (a_next.ready = 60 && a_next.missing_ciks = []);
  check
    "guard refuses"
    (is_error_with
       "blind-audit guard"
       (audit_cohort ~week:"2026-03-03" ~expected_ciks:ciks (cohort ~tainted:(Some 17))));
  check
    "guard refuses window"
    (is_error_with
       "forward window"
       (audit_cohort ~week:"2026-11-03" ~expected_ciks:ciks clean));
  let fr = freeze a in
  check "unblind with digest" (Result.is_ok (unblind fr ~digest:fr.digest));
  check
    "unblind refuses edits"
    (Result.is_error
       (unblind { fr with audit = { a with ready = 31 } } ~digest:fr.digest));
  check "freeze deterministic" ((freeze a).digest = fr.digest);
  print_endline "  exhibit21: ok"
;;

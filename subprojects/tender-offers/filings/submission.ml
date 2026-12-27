type party =
  { cik : string
  ; name : string
  ; sic : string option
  }

type header =
  { accession : string
  ; form : string
  ; filed : string
  ; accepted : string option
  ; subjects : party list
  ; filers : party list
  }

type document =
  { doc_type : string
  ; text : string
  }

type t =
  { header : header
  ; sha256 : string
  ; documents : document list
  }

type clock =
  | Accepted
  | Next_morning
  | Filing_day

exception Refused of string

let clock h =
  match h.accepted with
  | None -> Filing_day
  | Some a -> if h.filed > Clock.date_of a then Next_morning else Accepted
;;

let usable h =
  match clock h, h.accepted with
  | Accepted, Some a -> a
  | Next_morning, _ -> h.filed ^ "T06:00:00"
  | _ -> Clock.add_days h.filed 1 ^ "T00:00:00"
;;

let find_from s sub from =
  let n = String.length s
  and m = String.length sub in
  let rec go i =
    if i + m > n
    then None
    else (
      match String.index_from_opt s i sub.[0] with
      | Some i when i + m <= n -> if String.sub s i m = sub then Some i else go (i + 1)
      | _ -> None)
  in
  if from > n then None else go from
;;

let with_file path f =
  if Filename.check_suffix path ".gz"
  then (
    let ic = Gzip.open_in path in
    Fun.protect ~finally:(fun () -> Gzip.close_in ic) (fun () -> f (Gzip.input ic)))
  else (
    let ic = open_in_bin path in
    Fun.protect ~finally:(fun () -> close_in ic) (fun () -> f (input ic)))
;;

let read_at_most path limit =
  with_file path (fun input ->
    let b = Buffer.create 65536
    and chunk = Bytes.create 65536 in
    let rec go () =
      if Buffer.length b <= limit
      then (
        match input chunk 0 (min (Bytes.length chunk) (limit + 1 - Buffer.length b)) with
        | 0 -> ()
        | n ->
          Buffer.add_subbytes b chunk 0 n;
          go ())
    in
    go ();
    Buffer.contents b)
;;

let after line label =
  if String.starts_with ~prefix:label line
  then
    Some
      (String.trim
         (String.sub
            line
            (String.length label)
            (String.length line - String.length label)))
  else None
;;

let pad cik =
  if String.length cik < 10 then String.make (10 - String.length cik) '0' ^ cik else cik
;;

let bracketed s =
  match String.rindex_opt s '[', String.rindex_opt s ']' with
  | Some a, Some b when a < b -> Some (String.sub s (a + 1) (b - a - 1))
  | _ -> None
;;

let header_of name text =
  let refuse m = raise (Refused (name ^ ": " ^ m)) in
  let stop =
    match find_from text "</SEC-HEADER>" 0 with
    | Some i -> i
    | None ->
      (match find_from text "<DOCUMENT>" 0 with
       | Some i -> i
       | None -> refuse "no EDGAR header")
  in
  let accession = ref ""
  and form = ref ""
  and filed = ref None
  and accepted = ref None
  and subjects = ref []
  and filers = ref []
  and role = ref `None
  and part = ref None in
  let flush () =
    (match !part, !role with
     | Some p, `Subject when p.cik <> "" -> subjects := p :: !subjects
     | Some p, `Filer when p.cik <> "" -> filers := p :: !filers
     | _ -> ());
    part := None
  in
  let begin_role r =
    flush ();
    role := r;
    part := Some { cik = ""; name = ""; sic = None }
  in
  let edit f = part := Option.map f !part in
  String.sub text 0 stop
  |> String.split_on_char '\n'
  |> List.iter (fun raw ->
    let l = String.trim raw in
    let on label f = Option.iter f (after l label) in
    on "<ACCEPTANCE-DATETIME>" (fun v -> accepted := Clock.parse_stamp v);
    on "ACCESSION NUMBER:" (fun v -> accession := v);
    on "CONFORMED SUBMISSION TYPE:" (fun v -> form := Edgar_index.canonical_form v);
    on "FILED AS OF DATE:" (fun v -> filed := Clock.parse_date v);
    if l = "SUBJECT COMPANY:" then begin_role `Subject;
    if l = "FILED BY:" || l = "FILER:" then begin_role `Filer;
    on "COMPANY CONFORMED NAME:" (fun name -> edit (fun p -> { p with name }));
    on "CENTRAL INDEX KEY:" (fun c -> edit (fun p -> { p with cik = pad c }));
    on "STANDARD INDUSTRIAL CLASSIFICATION:" (fun v ->
      edit (fun p -> { p with sic = bracketed v })));
  flush ();
  match !filed with
  | None -> refuse "no filing date in the header"
  | Some filed ->
    let h =
      { accession = !accession
      ; form = !form
      ; filed
      ; accepted = !accepted
      ; subjects = List.rev !subjects
      ; filers = List.rev !filers
      }
    in
    let late d = d >= Clock.protected_from in
    if late filed || Option.fold ~none:false ~some:late h.accepted
    then refuse ("dated " ^ Clock.protected_from ^ " or later");
    h
;;

let read_header path = header_of (Filename.basename path) (read_at_most path (256 * 1024))

let entity name =
  match name with
  | "nbsp" | "#160" | "#xa0" | "ensp" | "emsp" | "thinsp" -> Some " "
  | "amp" | "#38" -> Some "&"
  | "lt" -> Some "<"
  | "gt" -> Some ">"
  | "quot" | "ldquo" | "rdquo" | "#8220" | "#8221" | "#147" | "#148" | "#34" -> Some "\""
  | "rsquo" | "lsquo" | "apos" | "#8217" | "#8216" | "#146" | "#145" | "#39" -> Some "'"
  | "mdash" | "ndash" | "#8212" | "#8211" | "#151" | "#150" -> Some "-"
  | "#37" -> Some "%"
  | "#36" -> Some "$"
  | _ -> None
;;

(* UTF-8 and Windows-1252 punctuation that appears raw in filings. *)
let raw_punctuation s i =
  let n = String.length s in
  let c k = if i + k < n then Char.code s.[i + k] else 0 in
  match c 0, c 1, c 2 with
  | 0xE2, 0x80, (0x9C | 0x9D) -> Some ("\"", 3)
  | 0xE2, 0x80, (0x98 | 0x99) -> Some ("'", 3)
  | 0xE2, 0x80, (0x90 | 0x91 | 0x92 | 0x93 | 0x94) -> Some ("-", 3)
  | 0xE2, 0x80, _ -> Some (" ", 3)
  | 0xC2, 0xA0, _ -> Some (" ", 2)
  | (0x93 | 0x94), _, _ -> Some ("\"", 1)
  | (0x91 | 0x92), _, _ -> Some ("'", 1)
  | (0x96 | 0x97), _, _ -> Some ("-", 1)
  | b, _, _ when b >= 0x80 -> Some ("?", 1)
  | _ -> None
;;

let plain_text s =
  let n = String.length s in
  let b = Buffer.create (n / 2) in
  let space () =
    let k = Buffer.length b in
    if k > 0 && Buffer.nth b (k - 1) <> ' ' then Buffer.add_char b ' '
  in
  let lower_at i word =
    i + String.length word <= n
    && String.lowercase_ascii (String.sub s i (String.length word)) = word
  in
  let skip_to i word =
    let rec go i =
      if i >= n
      then n
      else (
        match String.index_from_opt s i '<' with
        | None -> n
        | Some j -> if lower_at j word then j else go (j + 1))
    in
    go i
  in
  let rec go i =
    if i < n
    then (
      match s.[i] with
      | '<' when lower_at i "<!--" ->
        go (Option.fold ~none:n ~some:(fun j -> j + 3) (find_from s "-->" (i + 4)))
      | '<' when lower_at i "<script" -> go (tag_end (skip_to (i + 1) "</script"))
      | '<' when lower_at i "<style" -> go (tag_end (skip_to (i + 1) "</style"))
      | '<'
        when i + 1 < n
             &&
             match s.[i + 1] with
             | 'a' .. 'z' | 'A' .. 'Z' | '/' | '!' | '?' -> true
             | _ -> false ->
        (* Inline tags do not separate words: "9<b>8</b>%" is "98%". *)
        if
          not
            (List.exists
               (lower_at i)
               [ "<b>"
               ; "</b>"
               ; "<i>"
               ; "</i>"
               ; "<u>"
               ; "</u>"
               ; "<font"
               ; "</font"
               ; "<span"
               ; "</span"
               ; "<sup"
               ; "</sup"
               ; "<strong"
               ; "</strong"
               ; "<em"
               ; "</em"
               ; "<a "
               ; "</a>"
               ])
        then space ();
        go (tag_end i)
      | '&' ->
        (match String.index_from_opt s i ';' with
         | Some j when j - i <= 8 ->
           (match entity (String.lowercase_ascii (String.sub s (i + 1) (j - i - 1))) with
            | Some " " | None -> space ()
            | Some t -> Buffer.add_string b t);
           go (j + 1)
         | _ ->
           Buffer.add_char b '&';
           go (i + 1))
      | ' ' | '\n' | '\r' | '\t' | '\012' ->
        space ();
        go (i + 1)
      | c ->
        (match raw_punctuation s i with
         | Some (" ", k) ->
           space ();
           go (i + k)
         | Some (t, k) ->
           Buffer.add_string b t;
           go (i + k)
         | None ->
           Buffer.add_char b c;
           go (i + 1)))
  and tag_end i =
    if i >= n
    then n
    else (
      match String.index_from_opt s i '>' with
      | Some j -> j + 1
      | None -> n)
  in
  go 0;
  String.trim (Buffer.contents b)
;;

(* Only the statement itself and its offer documents: pictures, fee tables, contracts and
   transmittal letters repeat terms out of context or hold none. *)
let wanted doc_type =
  let t = String.uppercase_ascii doc_type in
  let has p = String.starts_with ~prefix:p t in
  has "SC TO" || has "SCHEDULE TO" || has "EX-99.(A" || has "EX-99.A" || t = "EX-99"
;;

let documents text =
  let rec go i acc =
    match find_from text "<DOCUMENT>" i with
    | None -> List.rev acc
    | Some a ->
      let stop =
        Option.value ~default:(String.length text) (find_from text "</DOCUMENT>" a)
      in
      let field label =
        match find_from text label a with
        | Some k when k < stop ->
          let k = k + String.length label in
          let e = Option.value ~default:stop (String.index_from_opt text k '\n') in
          String.trim (String.sub text k (max 0 (min e stop - k)))
        | _ -> ""
      in
      let doc_type = field "<TYPE>"
      and file = String.lowercase_ascii (field "<FILENAME>") in
      let readable =
        not (List.exists (Filename.check_suffix file) [ ".pdf"; ".jpg"; ".gif"; ".zip" ])
      in
      let acc =
        match find_from text "<TEXT>" a with
        | Some t when t < stop && wanted doc_type && readable ->
          let t = t + 6 in
          { doc_type; text = plain_text (String.sub text t (stop - t)) } :: acc
        | _ -> acc
      in
      go (max (a + 1) stop) acc
  in
  go 0 []
;;

let read ?(max_bytes = 64 * 1024 * 1024) path =
  let name = Filename.basename path in
  ignore (read_header path : header);
  let text = read_at_most path max_bytes in
  if String.length text > max_bytes
  then raise (Refused (Printf.sprintf "%s: over %d bytes" name max_bytes));
  { header = header_of name text
  ; sha256 = Digestif.SHA256.(to_hex (digest_string text))
  ; documents = documents text
  }
;;

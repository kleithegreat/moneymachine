exception Refused of string

type exhibit_status =
  | Included
  | Skipped_binary
  | Empty

type exhibit =
  { seq : int
  ; doc_type : string
  ; filename : string
  ; status : exhibit_status
  ; text : string
  ; char_count : int
  }

type raw_submission =
  { header : Submission.header
  ; sha256 : string
  ; exhibits : exhibit list
  }

type security_label =
  | Sec_common
  | Sec_non_common
  | Sec_unknown
  | Sec_conflict

type listing_label =
  | List_listed
  | List_not_listed
  | List_unknown
  | List_conflict

type price_label =
  | Price_fixed_usd
  | Price_dutch
  | Price_nav_formula
  | Price_other
  | Price_unknown
  | Price_conflict

type priority_label =
  | Prio_odd_lots_yes
  | Prio_odd_lots_no
  | Prio_unknown
  | Prio_conflict

type labels =
  { security : security_label
  ; listing : listing_label
  ; price : price_label
  ; priority : priority_label
  }

type pack_summary =
  { cases : int
  ; exhibits_total : int
  ; exhibits_included : int
  ; exhibits_skipped_binary : int
  ; exhibits_empty : int
  ; seed : string
  ; out_dir : string
  }

type field_counts =
  { exact : int
  ; unresolved : int
  ; wrong : int
  }

type disagreement =
  { case_id : string
  ; field : string
  ; adjudication : string
  ; automated : string
  }

type score_report =
  { cases : int
  ; security : field_counts
  ; listing : field_counts
  ; price : field_counts
  ; priority : field_counts
  ; candidate_hits : int
  ; candidate_positives : int
  ; false_positives : int
  ; disagreements : disagreement list
  }

let status_to_string = function
  | Included -> "included"
  | Skipped_binary -> "skipped_binary"
  | Empty -> "empty"
;;

let security_to_string = function
  | Sec_common -> "common"
  | Sec_non_common -> "non_common"
  | Sec_unknown -> "unknown"
  | Sec_conflict -> "conflict"
;;

let listing_to_string = function
  | List_listed -> "listed"
  | List_not_listed -> "not_listed"
  | List_unknown -> "unknown"
  | List_conflict -> "conflict"
;;

let price_to_string = function
  | Price_fixed_usd -> "fixed_usd"
  | Price_dutch -> "dutch"
  | Price_nav_formula -> "nav_formula"
  | Price_other -> "other"
  | Price_unknown -> "unknown"
  | Price_conflict -> "conflict"
;;

let priority_to_string = function
  | Prio_odd_lots_yes -> "odd_lots_yes"
  | Prio_odd_lots_no -> "odd_lots_no"
  | Prio_unknown -> "unknown"
  | Prio_conflict -> "conflict"
;;

let parse_security = function
  | "common" -> Some Sec_common
  | "non_common" -> Some Sec_non_common
  | "unknown" -> Some Sec_unknown
  | "conflict" -> Some Sec_conflict
  | _ -> None
;;

let parse_listing = function
  | "listed" -> Some List_listed
  | "not_listed" -> Some List_not_listed
  | "unknown" -> Some List_unknown
  | "conflict" -> Some List_conflict
  | _ -> None
;;

let parse_price = function
  | "fixed_usd" -> Some Price_fixed_usd
  | "dutch" -> Some Price_dutch
  | "nav_formula" -> Some Price_nav_formula
  | "other" -> Some Price_other
  | "unknown" -> Some Price_unknown
  | "conflict" -> Some Price_conflict
  | _ -> None
;;

let parse_priority = function
  | "odd_lots_yes" -> Some Prio_odd_lots_yes
  | "odd_lots_no" -> Some Prio_odd_lots_no
  | "unknown" -> Some Prio_unknown
  | "conflict" -> Some Prio_conflict
  | _ -> None
;;

let is_candidate (l : labels) =
  l.security = Sec_common
  && l.listing = List_listed
  && l.price = Price_fixed_usd
  && l.priority = Prio_odd_lots_yes
;;

let labels_of_readings readings =
  let find f = List.assoc_opt f readings |> Option.value ~default:Clauses.Absent in
  let security =
    match find Clauses.Security with
    | Clauses.Found ("common", _) -> Sec_common
    | Clauses.Found (_, _) -> Sec_non_common
    | Clauses.Absent -> Sec_unknown
    | Clauses.Conflict _ -> Sec_conflict
  in
  let listing =
    match find Clauses.Listing with
    | Clauses.Found (s, _) when String.starts_with ~prefix:"listed:" s -> List_listed
    | Clauses.Found ("not_listed", _) -> List_not_listed
    | Clauses.Found (_, _) | Clauses.Absent -> List_unknown
    | Clauses.Conflict _ -> List_conflict
  in
  let price =
    match find Clauses.Price with
    | Clauses.Found (s, _) when String.starts_with ~prefix:"usd:" s -> Price_fixed_usd
    | Clauses.Found ("dutch", _) -> Price_dutch
    | Clauses.Found (s, _) when String.starts_with ~prefix:"nav:" s || s = "nav_less_fee"
      -> Price_nav_formula
    | Clauses.Found (_, _) -> Price_other
    | Clauses.Absent -> Price_unknown
    | Clauses.Conflict _ -> Price_conflict
  in
  let priority =
    match find Clauses.Odd_lots with
    | Clauses.Found ("yes", _) -> Prio_odd_lots_yes
    | Clauses.Found ("no", _) -> Prio_odd_lots_no
    | Clauses.Found (_, _) | Clauses.Absent -> Prio_unknown
    | Clauses.Conflict _ -> Prio_conflict
  in
  { security; listing; price; priority }
;;

let auto_labels docs = labels_of_readings (Clauses.read Clauses.Original docs)

(* {2 Multi-exhibit ingestion} *)

let binary_extensions =
  [ ".pdf"; ".jpg"; ".jpeg"; ".gif"; ".png"; ".zip"; ".xls"; ".xlsx" ]
;;

let is_binary filename =
  let low = String.lowercase_ascii (String.trim filename) in
  List.exists (Filename.check_suffix low) binary_extensions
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

let read_at_most path limit =
  let with_file f =
    if Filename.check_suffix path ".gz"
    then (
      let ic = Gzip.open_in path in
      Fun.protect ~finally:(fun () -> Gzip.close_in ic) (fun () -> f (Gzip.input ic)))
    else (
      let ic = open_in_bin path in
      Fun.protect ~finally:(fun () -> close_in ic) (fun () -> f (input ic)))
  in
  with_file (fun input ->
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

let parse_exhibits text =
  let n = String.length text in
  let rec go i seq acc =
    match find_from text "<DOCUMENT>" i with
    | None -> List.rev acc
    | Some a ->
      let stop = Option.value ~default:n (find_from text "</DOCUMENT>" a) in
      let field label =
        match find_from text label a with
        | Some k when k < stop ->
          let k = k + String.length label in
          let e = Option.value ~default:stop (String.index_from_opt text k '\n') in
          String.trim (String.sub text k (max 0 (min e stop - k)))
        | _ -> ""
      in
      let doc_type = field "<TYPE>"
      and filename = field "<FILENAME>" in
      let ex =
        if is_binary filename
        then
          { seq; doc_type; filename; status = Skipped_binary; text = ""; char_count = 0 }
        else (
          match find_from text "<TEXT>" a with
          | Some t when t < stop ->
            let body_start = t + 6 in
            let body_end =
              match find_from text "</TEXT>" body_start with
              | Some e when e < stop -> e
              | _ -> stop
            in
            let plain =
              Submission.plain_text (String.sub text body_start (body_end - body_start))
            in
            if plain = ""
            then { seq; doc_type; filename; status = Empty; text = ""; char_count = 0 }
            else
              { seq
              ; doc_type
              ; filename
              ; status = Included
              ; text = plain
              ; char_count = String.length plain
              }
          | _ -> { seq; doc_type; filename; status = Empty; text = ""; char_count = 0 })
      in
      go (max (a + 1) stop) (seq + 1) (ex :: acc)
  in
  go 0 1 []
;;

let check_header_not_protected name (h : Submission.header) =
  let late d = d >= Clock.protected_from in
  if late h.filed || Option.fold ~none:false ~some:late h.accepted
  then raise (Refused (name ^ ": dated " ^ Clock.protected_from ^ " or later"));
  if h.accession = "" then raise (Refused (name ^ ": missing accession number"))
;;

let read_submission ?(max_bytes = 64 * 1024 * 1024) path =
  let name = Filename.basename path in
  let header = Submission.read_header path in
  check_header_not_protected name header;
  let text = read_at_most path max_bytes in
  if String.length text > max_bytes
  then raise (Refused (Printf.sprintf "%s: over %d bytes" name max_bytes));
  { header
  ; sha256 = Digestif.SHA256.(to_hex (digest_string text))
  ; exhibits = parse_exhibits text
  }
;;

let list_submissions dir =
  if not (Sys.file_exists dir && Sys.is_directory dir)
  then raise (Refused ("docs directory does not exist: " ^ dir));
  Sys.readdir dir
  |> Array.to_list
  |> List.filter (fun f ->
    Filename.check_suffix f ".txt" || Filename.check_suffix f ".txt.gz")
  |> List.sort String.compare
  |> List.map (Filename.concat dir)
;;

(* {2 Redaction} *)

let re_ci s = Re.compile (Re.Perl.re ~opts:[ `Caseless ] s)
let re_cs s = Re.compile (Re.Perl.re s)

let has_substring s sub =
  let n = String.length s
  and m = String.length sub in
  if m = 0
  then true
  else (
    let rec same i k = k = m || (s.[i + k] = sub.[k] && same i (k + 1)) in
    let rec go i =
      if i + m > n
      then false
      else (
        match String.index_from_opt s i sub.[0] with
        | Some j when j + m <= n -> same j 1 || go (j + 1)
        | _ -> false)
    in
    go 0)
;;

let strip_leading_zeros s =
  let n = String.length s in
  let i = ref 0 in
  while !i < n - 1 && s.[!i] = '0' do
    incr i
  done;
  String.sub s !i (n - !i)
;;

let is_word_char = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> true
  | _ -> false
;;

let split_words s =
  let n = String.length s in
  let rec go i start acc =
    if i >= n
    then List.rev (if i > start then String.sub s start (i - start) :: acc else acc)
    else if is_word_char s.[i]
    then go (i + 1) start acc
    else (
      let acc = if i > start then String.sub s start (i - start) :: acc else acc in
      go (i + 1) (i + 1) acc)
  in
  go 0 0 []
;;

let corporate_suffixes =
  [ "incorporated"
  ; "inc"
  ; "corporation"
  ; "corp"
  ; "company"
  ; "co"
  ; "limited"
  ; "ltd"
  ; "llc"
  ; "lp"
  ; "llp"
  ; "plc"
  ; "na"
  ]
;;

let generic_tokens =
  [ "the"
  ; "and"
  ; "for"
  ; "from"
  ; "with"
  ; "that"
  ; "this"
  ; "will"
  ; "fund"
  ; "funds"
  ; "trust"
  ; "income"
  ; "capital"
  ; "asset"
  ; "assets"
  ; "value"
  ; "global"
  ; "equity"
  ; "equities"
  ; "share"
  ; "shares"
  ; "common"
  ; "stock"
  ; "preferred"
  ; "credit"
  ; "bond"
  ; "bonds"
  ; "note"
  ; "notes"
  ; "debt"
  ; "security"
  ; "securities"
  ; "management"
  ; "adviser"
  ; "advisers"
  ; "advisor"
  ; "advisors"
  ; "investment"
  ; "investments"
  ; "investor"
  ; "investors"
  ; "national"
  ; "american"
  ; "first"
  ; "united"
  ; "states"
  ; "new"
  ; "york"
  ; "north"
  ; "south"
  ; "east"
  ; "west"
  ; "select"
  ; "opportunities"
  ; "opportunity"
  ; "strategic"
  ; "high"
  ; "yield"
  ; "growth"
  ; "municipal"
  ; "exempt"
  ; "floating"
  ; "rate"
  ; "total"
  ; "return"
  ; "enhanced"
  ; "senior"
  ; "multi"
  ; "market"
  ; "markets"
  ; "dynamic"
  ; "core"
  ; "focus"
  ; "diversified"
  ; "closed"
  ; "open"
  ; "series"
  ; "index"
  ; "real"
  ; "estate"
  ; "energy"
  ; "health"
  ; "healthcare"
  ; "tech"
  ; "technology"
  ; "bank"
  ; "banking"
  ; "financial"
  ; "services"
  ; "group"
  ; "holdings"
  ; "holding"
  ; "partners"
  ; "partnership"
  ; "international"
  ; "industries"
  ; "industry"
  ; "enterprises"
  ; "enterprise"
  ; "systems"
  ; "solutions"
  ; "resources"
  ; "properties"
  ; "company"
  ; "corp"
  ; "corporation"
  ; "inc"
  ; "incorporated"
  ; "ltd"
  ; "limited"
  ; "llc"
  ; "llp"
  ; "plc"
  ; "nyse"
  ; "nasdaq"
  ; "cboe"
  ; "arca"
  ; "dutch"
  ; "offer"
  ; "tender"
  ; "auction"
  ; "proration"
  ; "option"
  ; "options"
  ; "warrant"
  ; "warrants"
  ; "unit"
  ; "units"
  ; "interest"
  ; "interests"
  ; "listed"
  ; "traded"
  ; "exchange"
  ; "cumulative"
  ; "redeemable"
  ; "convertible"
  ; "perpetual"
  ; "debentures"
  ; "subordinated"
  ; "beneficial"
  ; "odd"
  ; "lot"
  ; "lots"
  ; "priority"
  ; "issuer"
  ]
;;

let strip_suffixes words =
  let rec go = function
    | [] -> []
    | ws ->
      let last = List.hd (List.rev ws) in
      if List.mem (String.lowercase_ascii last) corporate_suffixes
      then go (List.rev (List.tl (List.rev ws)))
      else ws
  in
  go words
;;

let escape_re s =
  let b = Buffer.create (String.length s * 2) in
  String.iter
    (fun c ->
       match c with
       | '.'
       | '+'
       | '*'
       | '?'
       | '^'
       | '$'
       | '('
       | ')'
       | '['
       | ']'
       | '{'
       | '}'
       | '|'
       | '\\' ->
         Buffer.add_char b '\\';
         Buffer.add_char b c
       | _ -> Buffer.add_char b c)
    s;
  Buffer.contents b
;;

(* Build flexible patterns matching punctuation/whitespace variants of party names. *)
let name_patterns (header : Submission.header) =
  let parties = header.subjects @ header.filers in
  let raw = ref [] in
  let add s =
    let t = String.trim s in
    if String.length t >= 3 then raw := t :: !raw
  in
  List.iter
    (fun (p : Submission.party) ->
       let full = String.trim p.name in
       if full <> ""
       then (
         add full;
         let words = split_words full in
         let stripped = strip_suffixes words in
         if List.length stripped >= 2 then add (String.concat " " stripped);
         let non_suffix =
           List.filter
             (fun w -> not (List.mem (String.lowercase_ascii w) generic_tokens))
             stripped
         in
         if List.length non_suffix >= 2 then add (String.concat " " non_suffix);
         List.iter
           (fun w ->
              let low = String.lowercase_ascii w in
              if String.length low >= 4 && not (List.mem low generic_tokens) then add w)
           stripped))
    parties;
  let unique =
    List.sort_uniq
      (fun a b ->
         match compare (String.length b) (String.length a) with
         | 0 -> compare a b
         | c -> c)
      !raw
  in
  List.map
    (fun s ->
       let ws = split_words s in
       if ws = []
       then re_ci ("\\b" ^ escape_re s ^ "\\b")
       else (
         let flex = String.concat "[\\s,./&-]+" (List.map escape_re ws) in
         re_ci ("\\b" ^ flex ^ "\\.?\\b")))
    unique
;;

let accession_re = re_cs "\\b[0-9]{10}-[0-9]{2}-[0-9]{6}\\b"

let sec_file_re =
  re_cs "\\b(?:001|002|005|028|033|333|811|814)-[0-9]{2,8}(?:-[0-9]{1,4})?\\b"
;;

let cik_label_re = re_ci "\\bCIK[:\\s#]*[0-9]{4,10}\\b"
let cusip_label_re = re_ci "\\bCUSIP(?:\\s+(?:No\\.?|Number|#))?[:\\s]*[0-9A-Z]{6,9}\\b"

let cusip_bare_re =
  re_cs "\\b(?:[0-9]{6}[0-9A-Z]{2}[0-9]|[0-9]{5}[A-Z][0-9A-Z]{2}[0-9])\\b"
;;

let exch_paren_re =
  re_ci
    "(\\(\\s*(?:NYSE(?:\\s+American|\\s+Arca|\\s+MKT)?|NASDAQ(?:\\s+(?:Global|Capital|Select|Market))?|CBOE)\\s*:\\s*)([A-Z]{1,5}(?:[.-][A-Z]{1,2})?)(\\s*\\))"
;;

let exch_colon_re =
  re_cs "\\b((?:NYSE|NASDAQ|CBOE)\\s*:\\s*)([A-Z]{1,5}(?:[.-][A-Z]{1,2})?)\\b"
;;

let ticker_words_re =
  re_ci
    "(\\b(?:(?:trades?|trading|traded)\\s+under(?:\\s+the)?(?:\\s+(?:ticker|symbol))?|ticker\\s+symbol|trading\\s+symbol|symbol|ticker)\\s+)(?:([\"'])([A-Za-z]{1,5}(?:[.-][A-Za-z]{1,2})?)([\"'])|([A-Za-z]{1,5}(?:[.-][A-Za-z]{1,2})?)\\b)"
;;

let ticker_stopwords =
  [ "THE"
  ; "AND"
  ; "FOR"
  ; "OUR"
  ; "ITS"
  ; "NEW"
  ; "ALL"
  ; "NOT"
  ; "ANY"
  ; "MAY"
  ; "OFFER"
  ; "SHARES"
  ; "STOCK"
  ; "NYSE"
  ; "NASDAQ"
  ; "CBOE"
  ; "ARCA"
  ; "USD"
  ; "NAV"
  ; "SEC"
  ; "INC"
  ; "CORP"
  ; "LLC"
  ; "LTD"
  ; "OF"
  ; "ON"
  ; "IN"
  ; "TO"
  ; "AT"
  ; "BY"
  ; "IS"
  ; "OR"
  ; "AS"
  ; "NO"
  ; "IF"
  ]
;;

let is_all_upper_ticker s =
  s <> ""
  && String.for_all
       (function
         | 'A' .. 'Z' | '.' | '-' -> true
         | _ -> false)
       s
  && not (List.mem s ticker_stopwords)
;;

let odd_lot_cap_shares_re =
  re_ci
    "\\b(fewer|less)\\s+than\\s+(?:100|99|one\\s+hundred)(\\s+(?:common\\s+)?shares|\\s+stock)?\\b"
;;

let odd_lot_cap_or_fewer_re = re_ci "\\b(?:99|ninety-nine)\\s+or\\s+fewer\\b"

let usd_prefix_re =
  re_ci
    "\\b(?:US\\s*\\$|USD\\s*)\\s*[0-9]+(?:,[0-9]{3})*(?:\\.[0-9]+)?(?:\\s+(?:thousand|million|billion|trillion))?\\b"
;;

let dollar_re =
  re_ci
    "\\$\\s*[0-9]+(?:,[0-9]{3})*(?:\\.[0-9]+)?(?:\\s+(?:thousand|million|billion|trillion))?\\b"
;;

let pct_sign_re = re_cs "[0-9]+(?:,[0-9]{3})*(?:\\.[0-9]+)?\\s*%"
let pct_word_re = re_ci "[0-9]+(?:,[0-9]{3})*(?:\\.[0-9]+)?\\s+percent\\b"

let months_pat =
  "(?:january|february|march|april|may|june|july|august|september|october|november|december|jan\\.?|feb\\.?|mar\\.?|apr\\.?|jun\\.?|jul\\.?|aug\\.?|sept\\.?|sep\\.?|oct\\.?|nov\\.?|dec\\.?)"
;;

let date_mdy_words_re =
  re_ci ("\\b" ^ months_pat ^ "\\s+[0-9]{1,2}(?:st|nd|rd|th)?,?\\s+[0-9]{4}\\b")
;;

let date_md_words_re = re_ci ("\\b" ^ months_pat ^ "\\s+[0-9]{1,2}(?:st|nd|rd|th)?\\b")

let date_dmy_words_re =
  re_ci ("\\b[0-9]{1,2}(?:st|nd|rd|th)?\\s+" ^ months_pat ^ "\\s+[0-9]{4}\\b")
;;

let date_iso_re = re_cs "\\b[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}\\b"
let date_slash_re = re_cs "\\b[0-9]{1,2}/[0-9]{1,2}/[0-9]{2,4}\\b"

let date_compact_re =
  re_cs "\\b(?:19|20)[0-9]{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12][0-9]|3[01])\\b"
;;

let legal_ref_re =
  re_ci
    "\\b(?:Rule\\s+(?:13e-[0-9]+|14[de]-[0-9]+|23c-[0-9]+|10b-[0-9]+)(?:\\([a-z0-9]+\\))*|Section\\s+(?:13|14)\\([a-z]\\)(?:\\([0-9]+\\))*|EX-[0-9]{1,2}(?:\\.[a-z0-9()]+)*)"
;;

let bare_num_re = re_cs "[0-9]+(?:,[0-9]{3})*(?:\\.[0-9]+)?"

let mask_token idx =
  let b = Buffer.create 12 in
  Buffer.add_string b "\x01LREF";
  let rec go k =
    Buffer.add_char b (Char.chr (Char.code 'A' + (k mod 16)));
    if k >= 16 then go (k / 16)
  in
  go idx;
  Buffer.add_char b '\x01';
  Buffer.contents b
;;

let mask_legal_refs s =
  let saved = ref [] in
  let idx = ref 0 in
  let masked =
    Re.replace legal_ref_re s ~f:(fun g ->
      let tok = mask_token !idx in
      incr idx;
      saved := (tok, Re.Group.get g 0) :: !saved;
      tok)
  in
  masked, !saved
;;

let unmask_legal_refs saved s =
  List.fold_left
    (fun acc (tok, orig) -> Re.replace_string (Re.compile (Re.str tok)) ~by:orig acc)
    s
    saved
;;

let party_ciks (header : Submission.header) =
  let seen = ref [] in
  List.iter
    (fun (p : Submission.party) ->
       let c = String.trim p.cik in
       if String.length c >= 4
       then (
         seen := c :: !seen;
         let u = strip_leading_zeros c in
         if String.length u >= 4 then seen := u :: !seen))
    (header.subjects @ header.filers);
  List.sort_uniq
    (fun a b ->
       match compare (String.length b) (String.length a) with
       | 0 -> compare a b
       | c -> c)
    !seen
;;

let redact_text ~(header : Submission.header) text =
  let s = ref text in
  (* 1. Party names first so full names fold into a single [ISSUER]. *)
  List.iter (fun re -> s := Re.replace_string re ~by:"[ISSUER]" !s) (name_patterns header);
  (* 2. Identifiers (accessions, CIKs, SEC file numbers, CUSIPs). *)
  s := Re.replace_string accession_re ~by:"[ID]" !s;
  if header.accession <> ""
  then (
    let compact_acc = String.concat "" (String.split_on_char '-' header.accession) in
    s := Re.replace_string (Re.compile (Re.str header.accession)) ~by:"[ID]" !s;
    if String.length compact_acc >= 8
    then s := Re.replace_string (Re.compile (Re.str compact_acc)) ~by:"[ID]" !s);
  List.iter
    (fun cik ->
       s := Re.replace_string (re_cs ("\\b" ^ escape_re cik ^ "\\b")) ~by:"[ID]" !s)
    (party_ciks header);
  s := Re.replace_string sec_file_re ~by:"[ID]" !s;
  s := Re.replace_string cik_label_re ~by:"CIK [ID]" !s;
  s := Re.replace_string cusip_label_re ~by:"CUSIP [ID]" !s;
  s := Re.replace_string cusip_bare_re ~by:"[ID]" !s;
  (* 3. Tickers while preserving exchange names. *)
  s
  := Re.replace exch_paren_re !s ~f:(fun g ->
       Re.Group.get g 1 ^ "[TICKER]" ^ Re.Group.get g 3);
  s := Re.replace exch_colon_re !s ~f:(fun g -> Re.Group.get g 1 ^ "[TICKER]");
  s
  := Re.replace ticker_words_re !s ~f:(fun g ->
       let prefix = Re.Group.get g 1 in
       match Re.Group.get_opt g 3 with
       | Some _ -> prefix ^ Re.Group.get g 2 ^ "[TICKER]" ^ Re.Group.get g 4
       | None ->
         let tok = Re.Group.get g 5 in
         if is_all_upper_ticker tok then prefix ^ "[TICKER]" else Re.Group.get g 0);
  (* 4. Preserve odd-lot threshold semantics without leaving bare numbers. *)
  s
  := Re.replace odd_lot_cap_shares_re !s ~f:(fun g ->
       let tail = Option.value ~default:"" (Re.Group.get_opt g 2) in
       Re.Group.get g 1 ^ " than [ODD_LOT_CAP]" ^ tail);
  s := Re.replace_string odd_lot_cap_or_fewer_re ~by:"[ODD_LOT_CAP] or fewer" !s;
  (* 5. Dollar amounts, percentages, and dates. *)
  s := Re.replace_string usd_prefix_re ~by:"[USD]" !s;
  s := Re.replace_string dollar_re ~by:"[USD]" !s;
  s := Re.replace_string (Re.compile (Re.str "$")) ~by:"[USD]" !s;
  s := Re.replace_string pct_sign_re ~by:"[PCT]" !s;
  s := Re.replace_string pct_word_re ~by:"[PCT]" !s;
  s := Re.replace_string date_mdy_words_re ~by:"[DATE]" !s;
  s := Re.replace_string date_dmy_words_re ~by:"[DATE]" !s;
  s := Re.replace_string date_md_words_re ~by:"[DATE]" !s;
  s := Re.replace_string date_iso_re ~by:"[DATE]" !s;
  s := Re.replace_string date_slash_re ~by:"[DATE]" !s;
  s := Re.replace_string date_compact_re ~by:"[DATE]" !s;
  (* 6. Keep statutory/rule/exhibit references while redacting remaining bare numbers. *)
  let masked, saved = mask_legal_refs !s in
  let num_redacted = Re.replace_string bare_num_re ~by:"[NUM]" masked in
  unmask_legal_refs saved num_redacted
;;

let redact_submission (sub : raw_submission) =
  let b = Buffer.create 4096 in
  List.iter
    (fun ex ->
       if ex.status = Included
       then (
         let label = if ex.doc_type = "" then "UNKNOWN" else ex.doc_type in
         Buffer.add_string b (Printf.sprintf "=== EXHIBIT | TYPE: %s ===\n" label);
         Buffer.add_string b (redact_text ~header:sub.header ex.text);
         Buffer.add_string b "\n\n"))
    sub.exhibits;
  String.trim (Buffer.contents b)
;;

(* {2 Leak verification} *)

let leak_pct_re = re_cs "[0-9]\\s*%"
let leak_iso_re = re_cs "\\b[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}\\b"
let leak_slash_re = re_cs "\\b[0-9]{1,2}/[0-9]{1,2}/[0-9]{2,4}\\b"

let leak_compact_date_re =
  re_cs "\\b(?:19|20)[0-9]{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12][0-9]|3[01])\\b"
;;

let leak_month_day_re =
  re_ci
    "\\b(?:january|february|march|april|may|june|july|august|september|october|november|december)\\s+[0-9]{1,2}\\b"
;;

let leak_check ~(header : Submission.header) ?(extra_canaries = []) text =
  let low = String.lowercase_ascii text in
  let reasons = ref [] in
  let add r = if not (List.mem r !reasons) then reasons := r :: !reasons in
  List.iter
    (fun (p : Submission.party) ->
       let name = String.lowercase_ascii (String.trim p.name) in
       if String.length name >= 3 && has_substring low name
       then add "subject/filer name leak")
    (header.subjects @ header.filers);
  List.iter (fun cik -> if has_substring text cik then add "CIK leak") (party_ciks header);
  if header.accession <> ""
  then (
    if has_substring text header.accession then add "accession number leak";
    let compact_acc = String.concat "" (String.split_on_char '-' header.accession) in
    if String.length compact_acc >= 8 && has_substring text compact_acc
    then add "compact accession number leak");
  if String.contains text '$' then add "literal '$' leak";
  if Re.execp leak_pct_re text then add "digit-percent leak";
  if
    Re.execp leak_iso_re text
    || Re.execp leak_slash_re text
    || Re.execp leak_compact_date_re text
  then add "numeric date leak";
  if Re.execp leak_month_day_re text then add "month-day date leak";
  List.iter
    (fun c ->
       let lc = String.lowercase_ascii (String.trim c) in
       if lc <> "" && has_substring low lc then add "canary leak")
    extra_canaries;
  match !reasons with
  | [] -> Ok ()
  | rs -> Error (List.rev rs)
;;

(* {2 Blinded packet generation} *)

let sanitize_tsv s =
  String.map
    (function
      | '\t' | '\n' | '\r' -> ' '
      | c -> c)
    s
;;

let ensure_empty_dir dir =
  if Sys.file_exists dir
  then (
    if not (Sys.is_directory dir)
    then raise (Refused ("output path is not a directory: " ^ dir));
    if Array.length (Sys.readdir dir) <> 0
    then raise (Refused ("output directory is not empty: " ^ dir)))
;;

let rec mkdir_p dir =
  if dir <> "" && dir <> "/" && dir <> "." && not (Sys.file_exists dir)
  then (
    mkdir_p (Filename.dirname dir);
    Sys.mkdir dir 0o755)
;;

let write_file path s = Out_channel.with_open_bin path (fun oc -> output_string oc s)

let permute_key seed accession =
  Digestif.SHA256.(to_hex (digest_string (seed ^ ":" ^ accession)))
;;

let vocab_header =
  "# Closed vocabularies for blinded adjudication:\n\
   # security: common | non_common | unknown | conflict\n\
   # listing: listed | not_listed | unknown | conflict\n\
   # price: fixed_usd | dutch | nav_formula | other | unknown | conflict\n\
   # priority: odd_lots_yes | odd_lots_no | unknown | conflict\n"
;;

let readme_text =
  "Blinded Multi-Exhibit Review Packet\n\
   ===================================\n\n\
   Review each file under packets/CASE-*.txt and fill adjudication_template.tsv.\n\
   Do not open blind_key.tsv until adjudication is frozen.\n\n\
   Closed vocabularies:\n\
   - security: common | non_common | unknown | conflict\n\
   - listing: listed | not_listed | unknown | conflict\n\
   - price: fixed_usd | dutch | nav_formula | other | unknown | conflict\n\
   - priority: odd_lots_yes | odd_lots_no | unknown | conflict\n"
;;

let pack ?(seed = "blind-review-v1") ~paths ~out () =
  ensure_empty_dir out;
  if paths = [] then raise (Refused "no submission paths provided");
  let subs = List.map read_submission paths in
  let ordered =
    List.sort
      (fun a b ->
         match
           String.compare
             (permute_key seed a.header.accession)
             (permute_key seed b.header.accession)
         with
         | 0 -> String.compare a.header.accession b.header.accession
         | c -> c)
      subs
  in
  let width = max 3 (String.length (string_of_int (List.length ordered))) in
  let prepared =
    List.mapi
      (fun i sub ->
         let case_id = Printf.sprintf "CASE-%0*d" width (i + 1) in
         let body = redact_submission sub in
         let packet = case_id ^ "\n\n" ^ body ^ "\n" in
         case_id, sub, packet)
      ordered
  in
  (* Fail closed: verify every packet before creating any output files. *)
  let leaks =
    List.concat_map
      (fun (case_id, sub, packet) ->
         match leak_check ~header:sub.header packet with
         | Ok () -> []
         | Error rs -> List.map (fun r -> case_id ^ ": " ^ r) rs)
      prepared
  in
  if leaks <> []
  then Error leaks
  else (
    mkdir_p out;
    let packets_dir = Filename.concat out "packets" in
    mkdir_p packets_dir;
    let key_buf = Buffer.create 1024
    and ex_buf = Buffer.create 2048
    and adj_buf = Buffer.create 1024 in
    Buffer.add_string
      key_buf
      "case_id\taccession\tfiled\tsha256\texhibit_count\tskipped_binary_count\n";
    Buffer.add_string ex_buf "case_id\tseq\tdoc_type\tfilename\tstatus\tchar_count\n";
    Buffer.add_string adj_buf vocab_header;
    Buffer.add_string
      adj_buf
      "case_id\tsecurity\tlisting\tprice\tpriority\texhibit_cited\tnotes\n";
    let ex_total = ref 0
    and ex_inc = ref 0
    and ex_skip = ref 0
    and ex_empty = ref 0 in
    List.iter
      (fun (case_id, sub, packet) ->
         write_file (Filename.concat packets_dir (case_id ^ ".txt")) packet;
         let skipped =
           List.length (List.filter (fun e -> e.status = Skipped_binary) sub.exhibits)
         in
         Buffer.add_string
           key_buf
           (Printf.sprintf
              "%s\t%s\t%s\t%s\t%d\t%d\n"
              case_id
              (sanitize_tsv sub.header.accession)
              (sanitize_tsv sub.header.filed)
              sub.sha256
              (List.length sub.exhibits)
              skipped);
         List.iter
           (fun e ->
              incr ex_total;
              (match e.status with
               | Included -> incr ex_inc
               | Skipped_binary -> incr ex_skip
               | Empty -> incr ex_empty);
              Buffer.add_string
                ex_buf
                (Printf.sprintf
                   "%s\t%d\t%s\t%s\t%s\t%d\n"
                   case_id
                   e.seq
                   (sanitize_tsv e.doc_type)
                   (sanitize_tsv e.filename)
                   (status_to_string e.status)
                   e.char_count))
           sub.exhibits;
         Buffer.add_string adj_buf (case_id ^ "\t\t\t\t\t\t\n"))
      prepared;
    write_file (Filename.concat out "blind_key.tsv") (Buffer.contents key_buf);
    write_file (Filename.concat out "exhibits.tsv") (Buffer.contents ex_buf);
    write_file (Filename.concat out "adjudication_template.tsv") (Buffer.contents adj_buf);
    write_file (Filename.concat out "README.txt") readme_text;
    Ok
      { cases = List.length prepared
      ; exhibits_total = !ex_total
      ; exhibits_included = !ex_inc
      ; exhibits_skipped_binary = !ex_skip
      ; exhibits_empty = !ex_empty
      ; seed
      ; out_dir = out
      })
;;

let pack_dir ?(seed = "blind-review-v1") ~docs_dir ~out () =
  let paths = list_submissions docs_dir in
  pack ~seed ~paths ~out ()
;;

let pack_summary_to_yojson (s : pack_summary) =
  `Assoc
    [ "cases", `Int s.cases
    ; "exhibits_total", `Int s.exhibits_total
    ; "exhibits_included", `Int s.exhibits_included
    ; "exhibits_skipped_binary", `Int s.exhibits_skipped_binary
    ; "exhibits_empty", `Int s.exhibits_empty
    ; "seed", `String s.seed
    ; "out_dir", `String s.out_dir
    ]
;;

(* {2 Adjudication scoring} *)

let read_tsv_rows path ~expected_header =
  if not (Sys.file_exists path) then raise (Refused ("file not found: " ^ path));
  let lines =
    In_channel.with_open_text path In_channel.input_lines
    |> List.filter (fun l ->
      let t = String.trim l in
      t <> "" && t.[0] <> '#')
  in
  match lines with
  | [] -> raise (Refused ("empty TSV: " ^ path))
  | header :: rows ->
    if String.split_on_char '\t' header <> expected_header
    then raise (Refused ("unexpected TSV header in " ^ path));
    List.map (String.split_on_char '\t') rows
;;

let find_doc_path docs_dir accession =
  let plain = Filename.concat docs_dir (accession ^ ".txt") in
  let gz = plain ^ ".gz" in
  if Sys.file_exists plain
  then plain
  else if Sys.file_exists gz
  then gz
  else raise (Refused ("missing submission file for accession: " ^ accession))
;;

let score_field_update counts ~case_id ~field ~want ~got disagreements =
  if got = want
  then { counts with exact = counts.exact + 1 }
  else (
    disagreements
    := { case_id; field; adjudication = want; automated = got } :: !disagreements;
    if got = "unknown" || got = "conflict"
    then { counts with unresolved = counts.unresolved + 1 }
    else { counts with wrong = counts.wrong + 1 })
;;

let field_counts_to_yojson c =
  `Assoc [ "exact", `Int c.exact; "unresolved", `Int c.unresolved; "wrong", `Int c.wrong ]
;;

let disagreement_to_yojson d =
  `Assoc
    [ "case_id", `String d.case_id
    ; "field", `String d.field
    ; "adjudication", `String d.adjudication
    ; "automated", `String d.automated
    ]
;;

let score_report_to_yojson (r : score_report) =
  `Assoc
    [ "cases", `Int r.cases
    ; "security", field_counts_to_yojson r.security
    ; "listing", field_counts_to_yojson r.listing
    ; "price", field_counts_to_yojson r.price
    ; "priority", field_counts_to_yojson r.priority
    ; "candidate_hits", `Int r.candidate_hits
    ; "candidate_positives", `Int r.candidate_positives
    ; "false_positives", `Int r.false_positives
    ; "disagreements", `List (List.map disagreement_to_yojson r.disagreements)
    ]
;;

let score_adjudication ~key_path ~docs_dir ~adjudication_path ~out_path =
  let key_rows =
    read_tsv_rows
      key_path
      ~expected_header:
        [ "case_id"
        ; "accession"
        ; "filed"
        ; "sha256"
        ; "exhibit_count"
        ; "skipped_binary_count"
        ]
  in
  let key_map = Hashtbl.create 64 in
  List.iter
    (function
      | [ case_id; accession; filed; _sha; _ec; _sc ] ->
        if case_id = "" || accession = "" then raise (Refused "invalid empty key row");
        if Hashtbl.mem key_map case_id
        then raise (Refused ("duplicate case_id in key: " ^ case_id));
        if filed >= Clock.protected_from
        then raise (Refused (case_id ^ ": dated " ^ Clock.protected_from ^ " or later"));
        Hashtbl.add key_map case_id accession
      | _ -> raise (Refused ("malformed row in " ^ key_path)))
    key_rows;
  let adj_rows =
    read_tsv_rows
      adjudication_path
      ~expected_header:
        [ "case_id"
        ; "security"
        ; "listing"
        ; "price"
        ; "priority"
        ; "exhibit_cited"
        ; "notes"
        ]
  in
  let adj_map = Hashtbl.create 64 in
  let parse_or_refuse case_id field parse v =
    match parse (String.trim v) with
    | Some x -> x
    | None -> raise (Refused (Printf.sprintf "%s: invalid %s label" case_id field))
  in
  List.iter
    (function
      | [ case_id; sec; lst; prc; pri; _cite; _notes ] ->
        if not (Hashtbl.mem key_map case_id)
        then raise (Refused ("unknown case_id in adjudication: " ^ case_id));
        if Hashtbl.mem adj_map case_id
        then raise (Refused ("duplicate case_id in adjudication: " ^ case_id));
        let labels =
          { security = parse_or_refuse case_id "security" parse_security sec
          ; listing = parse_or_refuse case_id "listing" parse_listing lst
          ; price = parse_or_refuse case_id "price" parse_price prc
          ; priority = parse_or_refuse case_id "priority" parse_priority pri
          }
        in
        Hashtbl.add adj_map case_id labels
      | _ -> raise (Refused ("malformed row in " ^ adjudication_path)))
    adj_rows;
  let case_ids = Hashtbl.to_seq_keys key_map |> List.of_seq |> List.sort String.compare in
  if case_ids = [] then raise (Refused "blind key has no cases");
  List.iter
    (fun cid ->
       if not (Hashtbl.mem adj_map cid)
       then raise (Refused ("missing adjudication row for " ^ cid)))
    case_ids;
  let zero = { exact = 0; unresolved = 0; wrong = 0 } in
  let sec_c = ref zero
  and lst_c = ref zero
  and prc_c = ref zero
  and pri_c = ref zero
  and hits = ref 0
  and positives = ref 0
  and fps = ref 0
  and disagreements = ref [] in
  List.iter
    (fun case_id ->
       let accession = Hashtbl.find key_map case_id in
       let (adj : labels) = Hashtbl.find adj_map case_id in
       let path = find_doc_path docs_dir accession in
       (* Score against the actual automated pipeline (Submission.read -> Clauses.read). *)
       let sub = Submission.read path in
       let docs =
         List.map (fun (d : Submission.document) -> d.doc_type, d.text) sub.documents
       in
       let (auto : labels) = auto_labels docs in
       sec_c
       := score_field_update
            !sec_c
            ~case_id
            ~field:"security"
            ~want:(security_to_string adj.security)
            ~got:(security_to_string auto.security)
            disagreements;
       lst_c
       := score_field_update
            !lst_c
            ~case_id
            ~field:"listing"
            ~want:(listing_to_string adj.listing)
            ~got:(listing_to_string auto.listing)
            disagreements;
       prc_c
       := score_field_update
            !prc_c
            ~case_id
            ~field:"price"
            ~want:(price_to_string adj.price)
            ~got:(price_to_string auto.price)
            disagreements;
       pri_c
       := score_field_update
            !pri_c
            ~case_id
            ~field:"priority"
            ~want:(priority_to_string adj.priority)
            ~got:(priority_to_string auto.priority)
            disagreements;
       let adj_cand = is_candidate adj
       and auto_cand = is_candidate auto in
       if adj_cand
       then (
         incr positives;
         if auto_cand then incr hits)
       else if auto_cand
       then incr fps)
    case_ids;
  let report =
    { cases = List.length case_ids
    ; security = !sec_c
    ; listing = !lst_c
    ; price = !prc_c
    ; priority = !pri_c
    ; candidate_hits = !hits
    ; candidate_positives = !positives
    ; false_positives = !fps
    ; disagreements = List.rev !disagreements
    }
  in
  let out_dir = Filename.dirname out_path in
  mkdir_p out_dir;
  write_file out_path (Yojson.Safe.pretty_to_string (score_report_to_yojson report) ^ "\n");
  report
;;

(* Frozen rules for the Rank 2 cash-conversion kill test. Thresholds are fixed here
   before any EDGAR request; see cash_conv.mli and the audit file for the design. *)

let lower = String.lowercase_ascii
let is_digit c = c >= '0' && c <= '9'
let is_letter c = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
let is_space c = c = ' ' || c = '\t' || c = '\n' || c = '\r' || c = '\012'

let at s i sub =
  let n = String.length sub in
  i >= 0 && i + n <= String.length s && String.sub s i n = sub
;;

let find_from s i sub =
  let n = String.length s
  and m = String.length sub in
  let rec go i =
    if i + m > n
    then None
    else if String.unsafe_get s i = String.unsafe_get sub 0 && at s i sub
    then Some i
    else go (i + 1)
  in
  if m = 0 then Some i else go (max i 0)
;;

let contains s sub = find_from s 0 sub <> None
let contains_any s subs = List.exists (contains s) subs

let starts_any s prefixes =
  List.exists (fun prefix -> String.starts_with ~prefix s) prefixes
;;

(* Calendar *)

let days_from_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let mp = (m + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

let digits s = s <> "" && String.for_all is_digit s

let ymd y m d =
  if digits y && digits m && digits d
  then (
    let y = int_of_string y
    and m = int_of_string m
    and d = int_of_string d in
    if m >= 1 && m <= 12 && d >= 1 && d <= 31 then Some (days_from_civil y m d) else None)
  else None
;;

let days_of_date s =
  let s = String.trim s in
  let n = String.length s in
  if n >= 10 && s.[4] = '-' && s.[7] = '-'
  then ymd (String.sub s 0 4) (String.sub s 5 2) (String.sub s 8 2)
  else if n = 8 && digits s
  then ymd (String.sub s 0 4) (String.sub s 4 2) (String.sub s 6 2)
  else None
;;

let months =
  [ "jan"; "feb"; "mar"; "apr"; "may"; "jun"; "jul"; "aug"; "sep"; "oct"; "nov"; "dec" ]
;;

let days_of_any_date s =
  match days_of_date s with
  | Some d -> Some d
  | None ->
    let words =
      String.map (fun c -> if c = ',' || c = '.' then ' ' else c) (lower s)
      |> String.split_on_char ' '
      |> List.filter (( <> ) "")
    in
    (match words with
     | [ mon; d; y ] when String.length mon >= 3 && digits d && digits y ->
       let rec index i = function
         | [] -> None
         | m :: rest -> if String.sub mon 0 3 = m then Some i else index (i + 1) rest
       in
       (match index 1 months with
        | Some m -> ymd y (string_of_int m) d
        | None -> None)
     | _ -> None)
;;

let norm_timestamp s =
  let s = String.trim s in
  let n = String.length s in
  let ok parts = List.for_all digits parts in
  if
    n >= 19
    && s.[4] = '-'
    && s.[7] = '-'
    && (s.[10] = 'T' || s.[10] = ' ')
    && s.[13] = ':'
    && s.[16] = ':'
  then (
    let t = String.sub s 0 10 ^ "T" ^ String.sub s 11 8 in
    if
      ok
        [ String.sub t 0 4
        ; String.sub t 5 2
        ; String.sub t 8 2
        ; String.sub t 11 2
        ; String.sub t 14 2
        ; String.sub t 17 2
        ]
    then Some t
    else None)
  else if n >= 14 && digits (String.sub s 0 14)
  then (
    let p i l = String.sub s i l in
    Some
      (Printf.sprintf
         "%s-%s-%sT%s:%s:%s"
         (p 0 4)
         (p 4 2)
         (p 6 2)
         (p 8 2)
         (p 10 2)
         (p 12 2)))
  else None
;;

let seconds_of_timestamp s =
  match norm_timestamp s with
  | None -> None
  | Some t ->
    (match days_of_date (String.sub t 0 10) with
     | None -> None
     | Some d ->
       let f i = int_of_string (String.sub t i 2) in
       Some ((d * 86400) + (f 11 * 3600) + (f 14 * 60) + f 17))
;;

let embargo_start = "2026-11-01T00:00:00"
let window_seconds = 21 * 86400

let pit_check ~release ~filing =
  match norm_timestamp release, norm_timestamp filing with
  | Some r, Some f ->
    if String.compare f embargo_start >= 0 || String.compare r embargo_start >= 0
    then Error "acceptance at or after 2026-11-01"
    else if String.compare r f >= 0
    then Error "release not accepted before filing"
    else (
      match seconds_of_timestamp r, seconds_of_timestamp f with
      | Some a, Some b when b - a <= window_seconds -> Ok ()
      | Some _, Some _ -> Error "release more than 21 days before filing"
      | _ -> Error "unparsable acceptance")
  | _ -> Error "unparsable acceptance"
;;

(* Full-submission SGML *)

type document =
  { doc_type : string
  ; filename : string
  ; body : string
  }

type submission =
  { acceptance : string option
  ; filed : string option
  ; form : string option
  ; items : string list
  ; documents : document list
  }

let line_after s i =
  let e =
    match String.index_from_opt s i '\n' with
    | Some e -> e
    | None -> String.length s
  in
  String.trim (String.sub s i (e - i))
;;

let field s key =
  match find_from s 0 key with
  | Some i -> Some (line_after s (i + String.length key))
  | None -> None
;;

let all_fields s key =
  let rec go i acc =
    match find_from s i key with
    | Some j ->
      let k = j + String.length key in
      go k (line_after s k :: acc)
    | None -> List.rev acc
  in
  go 0 []
;;

(* Full-submission headers name 8-K items by title; .hdr.sgml headers by number. *)
let item_titles =
  [ "results of operations and financial condition", "2.02"
  ; "regulation fd disclosure", "7.01"
  ; "other events", "8.01"
  ; "financial statements and exhibits", "9.01"
  ]
;;

let header_items header =
  let titled =
    List.map
      (fun t -> Option.value (List.assoc_opt (lower t) item_titles) ~default:(lower t))
      (all_fields header "ITEM INFORMATION:")
  in
  titled @ List.map String.trim (all_fields header "<ITEMS>")
;;

let parse_submission s =
  let header =
    match find_from s 0 "<DOCUMENT>" with
    | Some i -> String.sub s 0 i
    | None -> s
  in
  let rec docs i acc =
    match find_from s i "<DOCUMENT>" with
    | None -> List.rev acc
    | Some a ->
      let e =
        match find_from s a "</DOCUMENT>" with
        | Some e -> e
        | None -> String.length s
      in
      let chunk = String.sub s a (e - a) in
      let get key = Option.value (field chunk key) ~default:"" in
      let body =
        match find_from chunk 0 "<TEXT>" with
        | None -> ""
        | Some t ->
          let t = t + 6 in
          let te =
            match find_from chunk t "</TEXT>" with
            | Some te -> te
            | None -> String.length chunk
          in
          String.sub chunk t (te - t)
      in
      docs e ({ doc_type = get "<TYPE>"; filename = get "<FILENAME>"; body } :: acc)
  in
  { acceptance = Option.bind (field header "<ACCEPTANCE-DATETIME>") norm_timestamp
  ; filed = field header "FILED AS OF DATE:"
  ; form = field header "CONFORMED SUBMISSION TYPE:"
  ; items = header_items header
  ; documents = docs 0 []
  }
;;

(* HTML tokens *)

type tag =
  { name : string
  ; attrs : (string * string) list
  ; closing : bool
  ; self_closing : bool
  }

type token =
  | Tag of tag
  | Text of string

let parse_tag s j =
  let n = String.length s in
  let closing = j < n && s.[j] = '/' in
  let j = if closing then j + 1 else j in
  let rec word i stop = if i < n && not (stop s.[i]) then word (i + 1) stop else i in
  let ne = word j (fun c -> is_space c || c = '>' || c = '/') in
  let name = lower (String.sub s j (ne - j)) in
  let rec attrs i acc =
    let i = word i (fun c -> not (is_space c)) in
    if i >= n
    then i, List.rev acc, false
    else if s.[i] = '>'
    then i + 1, List.rev acc, false
    else if s.[i] = '/'
    then
      if i + 1 < n && s.[i + 1] = '>'
      then i + 2, List.rev acc, true
      else attrs (i + 1) acc
    else (
      let ae = word i (fun c -> is_space c || c = '=' || c = '>' || c = '/') in
      let key = lower (String.sub s i (ae - i)) in
      let k = word ae (fun c -> not (is_space c)) in
      if k < n && s.[k] = '='
      then (
        let v = word (k + 1) (fun c -> not (is_space c)) in
        if v < n && (s.[v] = '"' || s.[v] = '\'')
        then (
          let q = s.[v] in
          let ve =
            match String.index_from_opt s (v + 1) q with
            | Some e -> e
            | None -> n
          in
          attrs (min n (ve + 1)) ((key, String.sub s (v + 1) (ve - v - 1)) :: acc))
        else (
          let ve = word v (fun c -> is_space c || c = '>') in
          attrs ve ((key, String.sub s v (ve - v)) :: acc)))
      else attrs (max k (ae + if ae = i then 1 else 0)) ((key, "") :: acc))
  in
  let e, attrs, self_closing = attrs ne [] in
  { name; attrs; closing; self_closing }, e
;;

let tokenize s =
  let n = String.length s in
  let out = ref [] in
  let start = ref 0 in
  let flush i =
    if i > !start then out := Text (String.sub s !start (i - !start)) :: !out
  in
  let skip i sub =
    match find_from s i sub with
    | Some j -> j + String.length sub
    | None -> n
  in
  let i = ref 0 in
  while !i < n do
    if s.[!i] = '<' && !i + 1 < n
    then (
      let c = s.[!i + 1] in
      if c = '!' || c = '?'
      then (
        flush !i;
        let j = if at s !i "<!--" then skip (!i + 4) "-->" else skip !i ">" in
        i := j;
        start := j)
      else if c = '/' || is_letter c
      then (
        flush !i;
        let t, j = parse_tag s (!i + 1) in
        out := Tag t :: !out;
        i := j;
        start := j)
      else incr i)
    else incr i
  done;
  flush n;
  List.rev !out
;;

let local name =
  match String.rindex_opt name ':' with
  | Some i -> String.sub name (i + 1) (String.length name - i - 1)
  | None -> name
;;

let entity e =
  let code c =
    if c = 160 || c = 8201 || c = 8239
    then " "
    else if (c >= 8208 && c <= 8213) || c = 8722
    then "-"
    else if c = 8216 || c = 8217
    then "'"
    else if c = 8220 || c = 8221
    then "\""
    else if c = 9744
    then "[ ]"
    else if c = 9745 || c = 9746
    then "[x]"
    else if c > 0 && c < 128
    then String.make 1 (Char.chr c)
    else " "
  in
  match lower e with
  | "amp" -> Some "&"
  | "lt" -> Some "<"
  | "gt" -> Some ">"
  | "quot" -> Some "\""
  | "apos" -> Some "'"
  | "nbsp" | "ensp" | "emsp" | "thinsp" -> Some " "
  | "mdash" | "ndash" | "minus" | "hyphen" -> Some "-"
  | "rsquo" | "lsquo" -> Some "'"
  | "ldquo" | "rdquo" -> Some "\""
  | le when String.length le > 2 && le.[0] = '#' && le.[1] = 'x' ->
    Option.map code (int_of_string_opt ("0x" ^ String.sub le 2 (String.length le - 2)))
  | le
    when String.length le > 1
         && le.[0] = '#'
         && digits (String.sub le 1 (String.length le - 1)) ->
    Option.map code (int_of_string_opt (String.sub le 1 (String.length le - 1)))
  | _ -> None
;;

let decode s =
  let n = String.length s in
  let b = Buffer.create n in
  let rec go i =
    if i < n
    then (
      match s.[i] with
      | '&' ->
        (match String.index_from_opt s i ';' with
         | Some j when j - i <= 10 ->
           (match entity (String.sub s (i + 1) (j - i - 1)) with
            | Some t ->
              Buffer.add_string b t;
              go (j + 1)
            | None ->
              Buffer.add_char b '&';
              go (i + 1))
         | _ ->
           Buffer.add_char b '&';
           go (i + 1))
      | '\xe2' when i + 2 < n ->
        let c1 = s.[i + 1]
        and c2 = s.[i + 2] in
        Buffer.add_string
          b
          (match c1, c2 with
           | '\x80', '\x90' .. '\x95' -> "-"
           | '\x88', '\x92' -> "-"
           | '\x80', ('\x98' | '\x99') -> "'"
           | '\x80', ('\x9c' | '\x9d') -> "\""
           | '\x98', '\x90' -> "[ ]"
           | '\x98', ('\x91' | '\x92') -> "[x]"
           | _ -> " ");
        go (i + 3)
      | '\xc2' when i + 1 < n && s.[i + 1] = '\xa0' ->
        Buffer.add_char b ' ';
        go (i + 2)
      | '\t' | '\n' | '\r' | '\012' ->
        Buffer.add_char b ' ';
        go (i + 1)
      | c ->
        Buffer.add_char b c;
        go (i + 1))
  in
  go 0;
  Buffer.contents b
;;

let collapse s =
  let b = Buffer.create (String.length s) in
  let prev = ref true in
  String.iter
    (fun c ->
       if c = ' '
       then (
         if not !prev then Buffer.add_char b ' ';
         prev := true)
       else (
         Buffer.add_char b c;
         prev := false))
    s;
  String.trim (Buffer.contents b)
;;

let rec trim_bars s =
  let s = String.trim s in
  let n = String.length s in
  if n > 0 && s.[0] = '|'
  then trim_bars (String.sub s 1 (n - 1))
  else if n > 0 && s.[n - 1] = '|'
  then trim_bars (String.sub s 0 (n - 1))
  else s
;;

let block_tags =
  [ "p"
  ; "div"
  ; "br"
  ; "tr"
  ; "li"
  ; "h1"
  ; "h2"
  ; "h3"
  ; "h4"
  ; "h5"
  ; "h6"
  ; "table"
  ; "title"
  ; "hr"
  ; "ul"
  ; "ol"
  ; "body"
  ; "center"
  ; "pre"
  ]
;;

let hidden_tags = [ "script"; "style"; "ix:header" ]

let looks_html s =
  let head = lower (String.sub s 0 (min (String.length s) 4096)) in
  contains_any head [ "<html"; "<table"; "<div"; "<p"; "<body"; "<font"; "<br" ]
;;

let html_lines s =
  if not (looks_html s)
  then
    String.split_on_char '\n' s
    |> List.map (fun l -> collapse (decode l))
    |> List.filter (( <> ) "")
  else (
    let lines = ref [] in
    let cur = Buffer.create 256 in
    let hidden = ref 0 in
    (* Inside a table row, block tags wrapping cell text must not split the row. *)
    let in_row = ref false in
    let flush () =
      let l = trim_bars (collapse (Buffer.contents cur)) in
      Buffer.clear cur;
      if l <> "" then lines := l :: !lines
    in
    List.iter
      (function
        | Tag t when List.mem t.name hidden_tags ->
          if t.closing
          then hidden := max 0 (!hidden - 1)
          else if not t.self_closing
          then incr hidden
        | Tag t when t.name = "tr" || t.name = "table" ->
          flush ();
          in_row := t.name = "tr" && not t.closing
        | Tag t when List.mem t.name block_tags ->
          if !in_row then Buffer.add_char cur ' ' else flush ()
        | Tag t when (t.name = "td" || t.name = "th") && t.closing ->
          Buffer.add_string cur " | "
        | Tag _ -> ()
        | Text x -> if !hidden = 0 then Buffer.add_string cur (decode x))
      (tokenize s);
    flush ();
    List.rev !lines)
;;

(* Numbers *)

let scan_numbers s =
  let s = lower s in
  let n = String.length s in
  let out = ref [] in
  let i = ref 0 in
  while !i < n do
    let c = s.[!i] in
    if is_digit c || (c = '.' && !i + 1 < n && is_digit s.[!i + 1])
    then (
      let st = !i in
      let j = ref !i in
      let dot = ref false
      and comma = ref false in
      let continue = ref true in
      while !continue && !j < n do
        let d = s.[!j] in
        if is_digit d
        then incr j
        else if d = ',' && !j + 1 < n && is_digit s.[!j + 1] && not !dot
        then (
          comma := true;
          incr j)
        else if d = '.' && (not !dot) && !j + 1 < n && is_digit s.[!j + 1]
        then (
          dot := true;
          incr j)
        else continue := false
      done;
      let e = !j in
      i := e;
      let tok = String.concat "" (String.split_on_char ',' (String.sub s st (e - st))) in
      let before = if st > 0 then s.[st - 1] else ' ' in
      let after = if e < n then s.[e] else ' ' in
      let rec back k =
        if k >= 0 && (s.[k] = ' ' || s.[k] = '$') then back (k - 1) else k
      in
      let k = back (st - 1) in
      let paren = k >= 0 && s.[k] = '(' in
      let minus =
        before = '-' && (st < 2 || not (is_digit s.[st - 2] || is_letter s.[st - 2]))
      in
      let rec skip k = if k < n && s.[k] = ' ' then skip (k + 1) else k in
      let a = skip e in
      let word w = at s a w in
      let v = float_of_string_opt tok in
      let year =
        (not !dot)
        && (not !comma)
        && String.length tok = 4
        && tok >= "1990"
        && tok <= "2040"
      in
      let footnote =
        paren && (not !dot) && (not !comma) && String.length tok = 1 && after = ')'
      in
      let glued = is_letter before || (after = '-' && e + 1 < n && is_letter s.[e + 1]) in
      match v with
      | Some v when not (year || footnote || glued || word "%" || is_letter after) ->
        let v =
          if word "billion"
          then v *. 1e9
          else if word "million"
          then v *. 1e6
          else if word "thousand"
          then v *. 1e3
          else v
        in
        out := (if paren || minus then -.v else v) :: !out
      | _ -> ())
    else incr i
  done;
  List.rev !out
;;

let prose_numbers = scan_numbers

let cell_numbers s =
  match String.trim (String.concat "" (String.split_on_char '$' s)) with
  | ("-" | "--" | "") when String.contains s '-' -> [ 0. ]
  | _ -> scan_numbers s
;;

(* Inline XBRL *)

type period =
  | Instant of int
  | Duration of int * int

type fact =
  { prefix : string
  ; concept : string
  ; period : period
  ; value : float
  }

type ixbrl =
  { facts : fact list
  ; dei : (string * string) list
  ; period_end : int option
  }

type frame =
  { numeric : bool
  ; fname : string
  ; ctx : string
  ; scale : int
  ; sign : bool
  ; format : string
  ; buf : Buffer.t option
  }

let attr t k = Option.value (List.assoc_opt k t.attrs) ~default:""

let numeric_value fr =
  let txt = collapse (decode (Buffer.contents (Option.get fr.buf))) in
  let fmt = lower fr.format in
  let european = contains fmt "comma-decimal" || contains fmt "numcommadecimal" in
  let kept =
    String.to_seq txt
    |> Seq.filter (fun c -> is_digit c || c = '.' || c = ',')
    |> String.of_seq
  in
  let kept =
    if european
    then
      String.map
        (fun c -> if c = ',' then '.' else c)
        (String.concat "" (String.split_on_char '.' kept))
    else String.concat "" (String.split_on_char ',' kept)
  in
  let v =
    if String.exists is_digit kept
    then float_of_string_opt kept
    else if
      contains fmt "zero"
      || contains fmt "fixed-zero"
      || String.contains txt '-'
      || contains (lower txt) "none"
      || lower txt = "no"
    then Some 0.
    else None
  in
  Option.map
    (fun v ->
       let v = v *. (10. ** float_of_int fr.scale) in
       if fr.sign then -.v else v)
    v
;;

let text_value fr =
  let txt = collapse (decode (Buffer.contents (Option.get fr.buf))) in
  let fmt = lower fr.format in
  if contains fmt "booleanfalse"
  then "false"
  else if contains fmt "booleantrue"
  then "true"
  else if contains txt "[x]"
  then "true"
  else if contains txt "[ ]"
  then "false"
  else (
    match lower txt with
    | "yes" | "true" -> "true"
    | "no" | "false" -> "false"
    | _ -> txt)
;;

type ctx =
  { id : string
  ; dim : bool
  ; start : int option
  ; stop : int option
  ; instant : int option
  }

let parse_ixbrl s =
  let ctxs = Hashtbl.create 64 in
  let raw = ref [] in
  let dei = ref [] in
  let stack = ref [] in
  let cur_ctx = ref None in
  let capture = ref None in
  let pop numeric =
    let rec go acc = function
      | [] -> None, List.rev acc
      | f :: rest when f.numeric = numeric -> Some f, List.rev_append acc rest
      | f :: rest -> go (f :: acc) rest
    in
    let f, rest = go [] !stack in
    stack := rest;
    f
  in
  List.iter
    (function
      | Tag t ->
        let l = local t.name in
        (match l, t.closing with
         | "context", false ->
           cur_ctx
           := Some
                { id = attr t "id"
                ; dim = false
                ; start = None
                ; stop = None
                ; instant = None
                }
         | "context", true ->
           Option.iter (fun c -> Hashtbl.replace ctxs c.id c) !cur_ctx;
           cur_ctx := None
         | ("segment" | "scenario"), false ->
           cur_ctx := Option.map (fun c -> { c with dim = true }) !cur_ctx
         | ("startdate" | "enddate" | "instant"), false when !cur_ctx <> None ->
           capture := Some (l, Buffer.create 16)
         | ("startdate" | "enddate" | "instant"), true ->
           (match !capture, !cur_ctx with
            | Some (k, b), Some c ->
              let d = days_of_date (Buffer.contents b) in
              cur_ctx
              := Some
                   (match k with
                    | "startdate" -> { c with start = d }
                    | "enddate" -> { c with stop = d }
                    | _ -> { c with instant = d })
            | _ -> ());
           capture := None
         | ("nonfraction" | "nonnumeric"), false when not t.self_closing ->
           let numeric = l = "nonfraction" in
           let fname = attr t "name" in
           let keep = numeric || String.starts_with ~prefix:"dei:" fname in
           stack
           := { numeric
              ; fname
              ; ctx = attr t "contextref"
              ; scale = Option.value (int_of_string_opt (attr t "scale")) ~default:0
              ; sign = attr t "sign" = "-"
              ; format = attr t "format"
              ; buf = (if keep then Some (Buffer.create 32) else None)
              }
              :: !stack
         | ("nonfraction" | "nonnumeric"), true ->
           (match pop (l = "nonfraction") with
            | Some ({ buf = Some _; _ } as fr) ->
              if fr.numeric
              then
                Option.iter
                  (fun v -> raw := (fr.fname, fr.ctx, v) :: !raw)
                  (numeric_value fr)
              else dei := (local fr.fname, text_value fr) :: !dei
            | _ -> ())
         | _ -> ())
      | Text x ->
        (match !capture with
         | Some (_, b) -> Buffer.add_string b x
         | None -> ());
        List.iter
          (fun fr ->
             match fr.buf with
             | Some b -> Buffer.add_string b x
             | None -> ())
          !stack)
    (tokenize s);
  let facts =
    List.rev !raw
    |> List.filter_map (fun (name, ctx, value) ->
      match Hashtbl.find_opt ctxs ctx with
      | Some { dim = false; instant = Some d; _ } -> Some (name, Instant d, value)
      | Some { dim = false; start = Some a; stop = Some b; _ } ->
        Some (name, Duration (a, b), value)
      | _ -> None)
    |> List.map (fun (name, period, value) ->
      let prefix =
        match String.index_opt name ':' with
        | Some i -> String.sub name 0 i
        | None -> ""
      in
      { prefix; concept = local name; period; value })
  in
  let dei = List.rev !dei in
  let cfo_end =
    List.fold_left
      (fun acc f ->
         match f.concept, f.period with
         | "NetCashProvidedByUsedInOperatingActivities", Duration (_, b) ->
           Some (max b (Option.value acc ~default:b))
         | _ -> acc)
      None
      facts
  in
  let period_end =
    match Option.bind (List.assoc_opt "DocumentPeriodEndDate" dei) days_of_any_date with
    | Some d -> Some d
    | None -> cfo_end
  in
  { facts; dei; period_end }
;;

(* Extraction *)

type release =
  { found : bool
  ; text_chars : int
  ; has_cfo : bool
  ; has_fcf : bool
  ; has_ni : bool
  ; has_ar : bool
  ; has_inv : bool
  ; has_ap : bool
  ; has_defrev : bool
  ; has_balance_sheet : bool
  ; cfo_nums : float list
  ; cfo_table : bool
  ; ni_nums : float list
  ; ni_table : bool
  ; non_gaap : bool
  ; mentions_program : bool
  }

let factoring_keys =
  [ "factoring arrangement"
  ; "factoring agreement"
  ; "factoring program"
  ; "factoring facility"
  ; "factoring of receivables"
  ; "factoring of accounts receivable"
  ; "receivables factoring"
  ; "receivable factoring"
  ; "factored receivables"
  ; "receivables factored"
  ; "receivables were factored"
  ; "factored without recourse"
  ; "sold without recourse"
  ; "sale of receivables"
  ; "sales of receivables"
  ; "sale of accounts receivable"
  ; "sales of accounts receivable"
  ; "sale of trade receivables"
  ; "sales of trade receivables"
  ; "receivables purchase agreement"
  ; "receivable purchase agreement"
  ; "receivables sale agreement"
  ; "receivables securitization"
  ; "accounts receivable securitization"
  ; "trade receivables securitization"
  ; "securitization facility"
  ; "securitization program"
  ; "receivables facility"
  ; "accounts receivable purchase"
  ]
;;

let supplier_keys =
  [ "supplier finance program"
  ; "supplier financing program"
  ; "supplier finance arrangement"
  ; "supplier finance facilit"
  ; "supply chain finance"
  ; "supply chain financing"
  ; "reverse factoring"
  ; "structured payables"
  ; "payables finance"
  ; "confirmed obligations"
  ]
;;

let negations =
  [ " not "
  ; "n't"
  ; " no "
  ; "none"
  ; " nor "
  ; "neither"
  ; "immaterial"
  ; "fasb issued"
  ; "issued asu"
  ; "issued accounting standards update"
  ; "issued an accounting standards update"
  ; "effective for"
  ; "will be effective"
  ; "early adoption"
  ; "not yet adopted"
  ; "evaluating"
  ; "adopted asu"
  ; "adoption of asu"
  ; "recently issued"
  ; "recently adopted"
  ; "asu 2022-04"
  ; "asu no. 2022-04"
  ; " may be"
  ; " may not"
  ; "we may"
  ; " could "
  ; " if "
  ; " would "
  ]
;;

let sentence text pos =
  let n = String.length text in
  let rec back i k =
    if i <= 0 || k = 0
    then max i 0
    else if text.[i] = '\n' || (text.[i] = '.' && i + 1 < n && text.[i + 1] = ' ')
    then i + 1
    else back (i - 1) (k - 1)
  in
  let rec fwd i k =
    if i >= n || k = 0
    then min i n
    else if text.[i] = '\n' || (text.[i] = '.' && (i + 1 >= n || text.[i + 1] = ' '))
    then i
    else fwd (i + 1) (k - 1)
  in
  let a = back (pos - 1) 400 in
  let b = fwd pos 400 in
  " " ^ String.sub text a (b - a) ^ " "
;;

let active_mention text keys =
  let text = lower text in
  List.exists
    (fun key ->
       let rec go i =
         match find_from text i key with
         | None -> false
         | Some p -> (not (contains_any (sentence text p) negations)) || go (p + 1)
       in
       go 0)
    keys
;;

let cells line =
  String.split_on_char '|' line |> List.map String.trim |> List.filter (( <> ) "")
;;

let ni_prefixes =
  [ "net income"
  ; "net loss"
  ; "net (loss)"
  ; "net (income)"
  ; "net earnings"
  ; "net (earnings)"
  ]
;;

let ni_excl =
  [ "per share"
  ; "per diluted"
  ; "per basic"
  ; "per common"
  ; "per unit"
  ; "margin"
  ; "adjusted"
  ; "non-gaap"
  ; "noncontrolling"
  ; "non-controlling"
  ; "%"
  ; "excluding"
  ; "to net"
  ; "before"
  ; "discontinued"
  ; "reconcil"
  ]
;;

let ni_label l = starts_any l ni_prefixes && not (contains_any l ni_excl)

let cfo_label l =
  let ops =
    contains l "operating activities"
    && (contains l "net cash"
        || starts_any
             l
             [ "cash provided"
             ; "cash used"
             ; "cash (used"
             ; "cash flows provided"
             ; "cash flow provided"
             ; "cash generated"
             ; "total cash"
             ; "cash flows from operating"
             ; "cash flow from operating"
             ])
  in
  let short =
    starts_any
      l
      [ "cash flow from operations"
      ; "cash flows from operations"
      ; "cash from operations"
      ; "operating cash flow"
      ; "cash provided by operations"
      ; "cash used in operations"
      ; "net cash from operations"
      ; "cash generated from operations"
      ; "net cash provided by operations"
      ; "net cash used in operations"
      ]
  in
  (ops || short)
  && not
       (contains_any
          l
          [ "discontinued"
          ; "investing"
          ; "financing"
          ; "free cash"
          ; "per share"
          ; "margin"
          ; "%"
          ])
;;

let cfo_phrases =
  [ "cash provided by operating activities"
  ; "cash used in operating activities"
  ; "cash provided by (used in) operating"
  ; "cash (used in) provided by operating"
  ; "cash generated by operating activities"
  ; "cash generated from operating activities"
  ; "cash flow from operating activities"
  ; "cash flows from operating activities"
  ; "cash flow from operations"
  ; "cash flows from operations"
  ; "operating cash flow"
  ; "cash from operations"
  ; "cash provided by operations"
  ; "cash used in operations"
  ; "cash generated from operations"
  ]
;;

let ar_label l =
  starts_any
    l
    [ "accounts receivable"
    ; "trade receivables"
    ; "trade accounts receivable"
    ; "receivables"
    ; "accounts and notes receivable"
    ; "trade and other receivables"
    ; "accounts receivables"
    ; "customer receivables"
    ; "billed receivables"
    ]
;;

let inv_label l = starts_any l [ "inventor"; "merchandise inventor"; "finished goods" ]

let ap_label l =
  starts_any
    l
    [ "accounts payable"
    ; "trade payables"
    ; "trade accounts payable"
    ; "accounts payables"
    ]
;;

let defrev_label l =
  starts_any
    l
    [ "deferred revenue"
    ; "contract liabilit"
    ; "unearned revenue"
    ; "customer deposits"
    ; "customer advances"
    ; "deferred income"
    ; "advance billings"
    ; "billings in excess"
    ]
;;

(* Numbers within [len] chars after each occurrence of a phrase, skipping occurrences
   that [reject] (looking at the text before and after). *)
let after_phrase ?(len = 120) ?(head_len = 12) ?(reject = fun _ _ -> false) line phrases =
  let l = lower line in
  List.find_map
    (fun ph ->
       let rec go i =
         match find_from l i ph with
         | None -> None
         | Some p ->
           let e = p + String.length ph in
           let tail = String.sub l e (min len (String.length l - e)) in
           let h = max 0 (p - head_len) in
           let head = String.sub l h (p - h) in
           (match prose_numbers tail with
            | _ :: _ as nums when not (reject head tail) -> Some nums
            | _ -> go (p + 1))
       in
       go 0)
    phrases
;;

let extract_release sub =
  let upper = String.uppercase_ascii in
  let ex =
    List.filter
      (fun d -> String.starts_with ~prefix:"EX-99" (upper (String.trim d.doc_type)))
      sub.documents
  in
  let docs =
    if ex <> []
    then ex
    else (
      match sub.documents with
      | d :: _ -> [ d ]
      | [] -> [])
  in
  let lines = List.concat_map (fun d -> html_lines d.body) docs in
  let text = lower (String.concat "\n" lines) in
  let rows =
    List.filter_map
      (fun line ->
         match cells line with
         | label :: (_ :: _ as rest) when String.contains line '|' ->
           Some (lower label, List.concat_map cell_numbers rest)
         | _ -> None)
      lines
  in
  let first_row p =
    List.find_map (fun (l, nums) -> if p l && nums <> [] then Some nums else None) rows
  in
  let has p = first_row p <> None in
  let prose = List.filter (fun l -> not (String.contains l '|')) lines in
  let first_prose ?head_len ?reject phrases =
    List.find_map (fun l -> after_phrase ?head_len ?reject l phrases) prose
  in
  let cfo_nums, cfo_table =
    match first_row cfo_label with
    | Some n -> n, true
    | None ->
      ( Option.value
          ~default:[]
          (first_prose ~head_len:40 ~reject:(fun h _ -> contains h "free") cfo_phrases)
      , false )
  in
  let ni_reject head tail =
    contains head "adjusted"
    || contains head "non-gaap"
    || contains (String.sub tail 0 (min 20 (String.length tail))) "per "
  in
  let ni_nums, ni_table =
    match first_row ni_label with
    | Some n -> n, true
    | None ->
      ( Option.value
          ~default:[]
          (first_prose ~reject:ni_reject [ "net income"; "net loss"; "net earnings" ])
      , false )
  in
  let fcf =
    has (fun l -> contains l "free cash flow") || first_prose [ "free cash flow" ] <> None
  in
  let text_chars = String.length text in
  { found =
      text_chars >= 1500 && contains_any text [ "net income"; "net loss"; "net earnings" ]
  ; text_chars
  ; has_cfo = cfo_nums <> []
  ; has_fcf = fcf
  ; has_ni = ni_nums <> []
  ; has_ar = has ar_label
  ; has_inv = has inv_label
  ; has_ap = has ap_label
  ; has_defrev = has defrev_label
  ; has_balance_sheet = has (fun l -> String.starts_with ~prefix:"total assets" l)
  ; cfo_nums
  ; cfo_table
  ; ni_nums
  ; ni_table
  ; non_gaap =
      contains_any
        text
        [ "non-gaap"
        ; "adjusted ebitda"
        ; "adjusted net income"
        ; "adjusted eps"
        ; "adjusted earnings"
        ; "adjusted diluted"
        ]
  ; mentions_program =
      contains_any
        text
        (factoring_keys
         @ supplier_keys
         @ [ "factoring"; "securitization"; "securitisation"; "supplier finance" ])
  }
;;

type filing =
  { period_end : int option
  ; ytd_days : int option
  ; cfo : float option
  ; cfo_prior : float option
  ; ni : float option
  ; ni_prior : float option
  ; ni_q : float option
  ; ni_q_prior : float option
  ; capex : float option
  ; revenue : float option
  ; revenue_prior : float option
  ; assets : float option
  ; ar : float option
  ; ar_open : float option
  ; inv : float option
  ; inv_open : float option
  ; ap : float option
  ; defrev : float option
  ; d_ar : float option
  ; d_inv : float option
  ; d_ap : float option
  ; d_defrev : float option
  ; acquisitions : float option
  ; restructuring_paid : float option
  ; supplier_finance_xbrl : float option
  ; factoring_active : bool
  ; supplier_finance_active : bool
  ; shell : bool option
  ; filer_category : string option
  ; exchanges : string list
  }

let c_cfo =
  [ "NetCashProvidedByUsedInOperatingActivities"
  ; "NetCashProvidedByUsedInOperatingActivitiesContinuingOperations"
  ]
;;

let c_ni =
  [ "NetIncomeLoss"; "ProfitLoss"; "NetIncomeLossAvailableToCommonStockholdersBasic" ]
;;

let c_capex =
  [ "PaymentsToAcquirePropertyPlantAndEquipment"
  ; "PaymentsToAcquireProductiveAssets"
  ; "PaymentsForCapitalImprovements"
  ]
;;

let c_rev =
  [ "Revenues"
  ; "RevenueFromContractWithCustomerExcludingAssessedTax"
  ; "RevenueFromContractWithCustomerIncludingAssessedTax"
  ; "SalesRevenueNet"
  ]
;;

let c_ar =
  [ "AccountsReceivableNetCurrent"
  ; "ReceivablesNetCurrent"
  ; "AccountsNotesAndLoansReceivableNetCurrent"
  ; "AccountsReceivableNet"
  ]
;;

let c_inv = [ "InventoryNet"; "InventoryGross"; "RetailRelatedInventoryMerchandise" ]

let c_ap =
  [ "AccountsPayableCurrent"
  ; "AccountsPayableTradeCurrent"
  ; "AccountsPayableAndAccruedLiabilitiesCurrent"
  ]
;;

let c_defrev =
  [ "ContractWithCustomerLiabilityCurrent"
  ; "DeferredRevenueCurrent"
  ; "ContractWithCustomerLiability"
  ; "DeferredRevenue"
  ]
;;

let c_dar =
  [ "IncreaseDecreaseInAccountsReceivable"
  ; "IncreaseDecreaseInReceivables"
  ; "IncreaseDecreaseInAccountsAndOtherReceivables"
  ]
;;

let c_dinv = [ "IncreaseDecreaseInInventories" ]

let c_dap =
  [ "IncreaseDecreaseInAccountsPayable"
  ; "IncreaseDecreaseInAccountsPayableTrade"
  ; "IncreaseDecreaseInAccountsPayableAndAccruedLiabilities"
  ]
;;

let c_ddefrev =
  [ "IncreaseDecreaseInContractWithCustomerLiability"
  ; "IncreaseDecreaseInDeferredRevenue"
  ]
;;

let c_acq =
  [ "PaymentsToAcquireBusinessesNetOfCashAcquired"
  ; "PaymentsToAcquireBusinessesGross"
  ; "PaymentsToAcquireBusinessesAndInterestInAffiliates"
  ]
;;

let near a b tol = abs (a - b) <= tol
let first_concept names (pick : string -> 'a option) = List.find_map pick names

let gaap ix name =
  List.filter (fun f -> f.prefix = "us-gaap" && f.concept = name) ix.facts
;;

let dur_value ix names ~ends ~len =
  first_concept names (fun name ->
    List.find_map
      (fun f ->
         match f.period with
         | Duration (a, b) when ends b && near (b - a) len 10 -> Some f.value
         | _ -> None)
      (gaap ix name))
;;

let extract_filing html =
  let ix = parse_ixbrl html in
  let text = String.concat "\n" (html_lines html) in
  let e = ix.period_end in
  let ytd_days =
    match e with
    | None -> None
    | Some e ->
      let longest names =
        List.fold_left
          (fun acc name ->
             List.fold_left
               (fun acc f ->
                  match f.period with
                  | Duration (a, b) when near b e 3 && b - a >= 80 && b - a <= 380 ->
                    Some (max (b - a) (Option.value acc ~default:0))
                  | _ -> acc)
               acc
               (gaap ix name))
          None
          names
      in
      (match longest c_cfo with
       | Some l -> Some l
       | None -> longest c_ni)
  in
  let cur names =
    match e, ytd_days with
    | Some e, Some len -> dur_value ix names ~ends:(fun b -> near b e 3) ~len
    | _ -> None
  in
  let prior names =
    match e, ytd_days with
    | Some e, Some len ->
      dur_value ix names ~ends:(fun b -> b >= e - 375 && b <= e - 355) ~len
    | _ -> None
  in
  let quarter ends =
    match e with
    | Some e -> dur_value ix c_ni ~ends:(ends e) ~len:91
    | None -> None
  in
  let inst_pair names =
    match e with
    | None -> None, None
    | Some e ->
      (match
         first_concept names (fun name ->
           let fs = gaap ix name in
           List.find_map
             (fun f ->
                match f.period with
                | Instant d when near d e 3 -> Some (name, f.value)
                | _ -> None)
             fs)
       with
       | None -> None, None
       | Some (name, v) ->
         let opening =
           List.fold_left
             (fun acc f ->
                match f.period, acc with
                | Instant d, Some (d', _) when d <= e - 28 && d > d' -> Some (d, f.value)
                | Instant d, None when d <= e - 28 -> Some (d, f.value)
                | _ -> acc)
             None
             (gaap ix name)
         in
         Some v, Option.map snd opening)
  in
  let ar, ar_open = inst_pair c_ar in
  let inv, inv_open = inst_pair c_inv in
  let ap, _ = inst_pair c_ap in
  let defrev, _ = inst_pair c_defrev in
  let assets, _ = inst_pair [ "Assets" ] in
  let sf =
    match e with
    | None -> None
    | Some e ->
      List.find_map
        (fun f ->
           match f.period with
           | Instant d
             when near d e 3 && contains f.concept "SupplierFinanceProgramObligation" ->
             Some f.value
           | _ -> None)
        ix.facts
  in
  let dei k = List.assoc_opt k ix.dei in
  { period_end = e
  ; ytd_days
  ; cfo = cur c_cfo
  ; cfo_prior = prior c_cfo
  ; ni = cur c_ni
  ; ni_prior = prior c_ni
  ; ni_q = quarter (fun e b -> near b e 3)
  ; ni_q_prior = quarter (fun e b -> b >= e - 375 && b <= e - 355)
  ; capex = cur c_capex
  ; revenue = cur c_rev
  ; revenue_prior = prior c_rev
  ; assets
  ; ar
  ; ar_open
  ; inv
  ; inv_open
  ; ap
  ; defrev
  ; d_ar = cur c_dar
  ; d_inv = cur c_dinv
  ; d_ap = cur c_dap
  ; d_defrev = cur c_ddefrev
  ; acquisitions = cur c_acq
  ; restructuring_paid = cur [ "PaymentsForRestructuring" ]
  ; supplier_finance_xbrl = sf
  ; factoring_active = active_mention text factoring_keys
  ; supplier_finance_active = active_mention text supplier_keys
  ; shell = Option.map (fun v -> v = "true") (dei "EntityShellCompany")
  ; filer_category = dei "EntityFilerCategory"
  ; exchanges =
      List.filter_map
        (fun (k, v) -> if k = "SecurityExchangeName" then Some v else None)
        ix.dei
  }
;;

(* Rules *)

type baseline =
  { b_ni : float option
  ; b_cfo : float option
  ; b_ratio : float option
  ; b_wc_lines : int
  ; b_flag : bool
  }

let baseline r =
  let first = function
    | x :: _ -> Some x
    | [] -> None
  in
  let b_ni = first r.ni_nums
  and b_cfo = first r.cfo_nums in
  let same_units = r.cfo_table = r.ni_table in
  let b_ratio =
    match b_cfo, b_ni with
    | Some c, Some n when same_units && n <> 0. -> Some (c /. n)
    | _ -> None
  in
  let b_wc_lines =
    List.length (List.filter Fun.id [ r.has_ar; r.has_inv; r.has_ap; r.has_defrev ])
  in
  let b_flag =
    match b_cfo, b_ni with
    | Some c, Some n when same_units -> n > 0. && c < 0.5 *. n
    | _ -> false
  in
  { b_ni; b_cfo; b_ratio; b_wc_lines; b_flag }
;;

type screen =
  { s_conv : float option
  ; s_accruals : float option
  ; s_ni_growth : float option
  ; s_rev_growth : float option
  ; s_ar_growth : float option
  ; s_inv_growth : float option
  ; s_weak : bool
  ; s_bloat : bool
  }

let ratio x y =
  match x, y with
  | Some x, Some y when y > 0. -> Some ((x /. y) -. 1.)
  | _ -> None
;;

(* The 20-line baseline: tagged statement values only, no footnotes or release text. *)
let screen f =
  let a = Option.value f.assets ~default:0. in
  let s_conv =
    match f.cfo, f.ni with
    | Some c, Some n when n > 0. -> Some (c /. n)
    | _ -> None
  in
  let s_accruals =
    match f.cfo, f.ni with
    | Some c, Some n when a > 0. -> Some ((n -. c) /. a)
    | _ -> None
  in
  let s_rev_growth = ratio f.revenue f.revenue_prior in
  let g = Float.max 0. (Option.value s_rev_growth ~default:0.) in
  let grew c o =
    match c, o with
    | Some c, Some o when o > 0. -> c -. o >= 0.01 *. a && (c /. o) -. 1. >= 0.20 +. g
    | _ -> false
  in
  { s_conv
  ; s_accruals
  ; s_ni_growth = ratio f.ni f.ni_prior
  ; s_rev_growth
  ; s_ar_growth = ratio f.ar f.ar_open
  ; s_inv_growth = ratio f.inv f.inv_open
  ; s_weak =
      Option.fold ~none:false ~some:(fun x -> x < 0.5) s_conv
      || Option.fold ~none:false ~some:(fun x -> x >= 0.05) s_accruals
  ; s_bloat = grew f.ar f.ar_open || grew f.inv f.inv_open
  }
;;

type flag =
  | Cash_flow_reveal
  | Balance_sheet_reveal
  | Financing_program
  | Acquisition_distortion
  | Deferred_revenue
  | Restructuring_cash
  | Revision

let flag_name = function
  | Cash_flow_reveal -> "cash_flow_reveal"
  | Balance_sheet_reveal -> "balance_sheet_reveal"
  | Financing_program -> "financing_program"
  | Acquisition_distortion -> "acquisition_distortion"
  | Deferred_revenue -> "deferred_revenue"
  | Restructuring_cash -> "restructuring_cash"
  | Revision -> "revision"
;;

let structural = function
  | Cash_flow_reveal | Balance_sheet_reveal -> false
  | Financing_program
  | Acquisition_distortion
  | Deferred_revenue
  | Restructuring_cash
  | Revision -> true
;;

type verdict =
  { usable : bool
  ; incremental : bool
  ; structural_incremental : bool
  ; flags : flag list
  ; reasons : string list
  }

let z = Option.value ~default:0.
let scales = [ 1.; 1e3; 1e6 ]
let close ~tol s x y = y <> 0. && Float.abs ((x *. s) -. y) <= tol *. Float.abs y

(* Period-aligned revision: a release number equals a prior-year filing value at scale
   [s], yet none is within 1 % of any current value at that scale. *)
let revised ~assets nums ~cur ~prior =
  let cur = List.filter (( <> ) 0.) cur
  and prior = List.filter (( <> ) 0.) prior in
  cur <> []
  && List.exists
       (fun s ->
          List.exists (fun p -> List.exists (fun x -> close ~tol:0.005 s x p) nums) prior
          && (not
                (List.exists
                   (fun c -> List.exists (fun x -> close ~tol:0.01 s x c) nums)
                   cur))
          && List.for_all
               (fun c ->
                  List.for_all
                    (fun x -> Float.abs ((x *. s) -. c) >= 0.001 *. assets)
                    nums)
               cur)
       scales
;;

let pct x a = 100. *. x /. a

let judge ~pit r f =
  let reasons = ref [] in
  let add fmt = Printf.ksprintf (fun s -> reasons := s :: !reasons) fmt in
  (match pit with
   | Error e -> add "pit: %s" e
   | Ok () -> ());
  if not r.found then add "release not found";
  if f.cfo = None then add "filing CFO not extracted";
  if f.ni = None then add "filing net income not extracted";
  if f.assets = None then add "filing assets not extracted";
  match pit, r.found, f.cfo, f.ni, f.assets with
  | Ok (), true, Some cfo, Some ni, Some a when a > 0. ->
    let opt l = List.filter_map Fun.id l in
    let s = screen f in
    add
      "release: cfo=%b fcf=%b bs=%b ar=%b inv=%b ap=%b defrev=%b nongaap=%b; screen: \
       weak=%b bloat=%b"
      r.has_cfo
      r.has_fcf
      r.has_balance_sheet
      r.has_ar
      r.has_inv
      r.has_ap
      r.has_defrev
      r.non_gaap
      s.s_weak
      s.s_bloat;
    let conv_gap =
      (ni > 0. && cfo < 0.5 *. ni) || (ni <= 0. && cfo < ni -. (0.02 *. a))
    in
    let drag =
      match f.d_ar, f.d_inv, f.d_ap, f.d_defrev with
      | None, None, None, None -> None
      | _ -> Some (z f.d_ar +. z f.d_inv -. z f.d_ap -. z f.d_defrev)
    in
    let wc_material =
      match drag with
      | Some d -> Float.abs d >= 0.02 *. a && Float.abs d >= 0.5 *. Float.abs ni
      | None -> false
    in
    let growth = Float.max 0. (Option.value s.s_rev_growth ~default:0.) in
    let acq = z f.acquisitions >= 0.01 *. a in
    let bloat c o =
      match c, o with
      | Some c, Some o when o > 0. ->
        c -. o >= 0.01 *. a && (c /. o) -. 1. >= 0.20 +. growth && not acq
      | _ -> false
    in
    let ar_bloat = bloat f.ar f.ar_open
    and inv_bloat = bloat f.inv f.inv_open in
    let flags = ref [] in
    let flag fl = flags := fl :: !flags in
    (* Release-incremental only: the screen reads these straight from tagged values. *)
    if (not (r.has_cfo || r.has_fcf)) && (conv_gap || wc_material)
    then (
      flag Cash_flow_reveal;
      add
        "release has no CFO/FCF; filing CFO %.0f vs NI %.0f (%s), WC drag %s"
        cfo
        ni
        (if conv_gap then "conversion gap" else "no gap")
        (match drag with
         | Some d -> Printf.sprintf "%.0f = %.1f%% of assets" d (pct d a)
         | None -> "n/a"));
    if (ar_bloat && not r.has_ar) || (inv_bloat && not r.has_inv)
    then (
      flag Balance_sheet_reveal;
      add
        "release lacks %s; filing shows bloat beyond revenue growth %.1f%%"
        (String.concat
           "/"
           (opt
              [ (if ar_bloat && not r.has_ar then Some "AR" else None)
              ; (if inv_bloat && not r.has_inv then Some "inventory" else None)
              ]))
        (100. *. growth));
    (* Structural: beyond both the release and the screen. *)
    let supplier =
      match f.supplier_finance_xbrl with
      | Some v -> v >= 0.005 *. a
      | None -> f.supplier_finance_active
    in
    if (f.factoring_active || supplier) && not r.mentions_program
    then (
      flag Financing_program;
      add
        "filing discloses active %s; release silent"
        (String.concat
           "+"
           (opt
              [ (if f.factoring_active then Some "factoring/securitization" else None)
              ; (if supplier then Some "supplier finance" else None)
              ])));
    if s.s_bloat && acq
    then (
      flag Acquisition_distortion;
      add
        "screen reads AR/inventory bloat; acquisitions paid %.0f = %.1f%% of assets"
        (z f.acquisitions)
        (pct (z f.acquisitions) a));
    (match f.d_defrev with
     | Some d
       when (not r.has_defrev)
            && Float.abs d >= Float.max (0.25 *. Float.abs cfo) (0.01 *. a) ->
       flag Deferred_revenue;
       add
         "release lacks deferred revenue; its change %.0f = %.0f%% of |CFO|"
         d
         (pct d (Float.abs cfo))
     | _ -> ());
    (match f.restructuring_paid with
     | Some p
       when r.non_gaap && Float.abs p >= Float.max (0.1 *. Float.abs cfo) (0.005 *. a) ->
       flag Restructuring_cash;
       add
         "non-GAAP release; restructuring cash paid %.0f = %.0f%% of |CFO|"
         p
         (pct p (Float.abs cfo))
     | _ -> ());
    let cfo_rev =
      r.has_cfo
      && revised ~assets:a r.cfo_nums ~cur:(opt [ f.cfo ]) ~prior:(opt [ f.cfo_prior ])
    in
    let ni_rev =
      r.has_ni
      && revised
           ~assets:a
           r.ni_nums
           ~cur:(opt [ f.ni; f.ni_q ])
           ~prior:(opt [ f.ni_prior; f.ni_q_prior ])
    in
    if cfo_rev || ni_rev
    then (
      flag Revision;
      add
        "period-aligned %s changed between release and filing"
        (String.concat
           "+"
           (opt
              [ (if cfo_rev then Some "CFO" else None)
              ; (if ni_rev then Some "net income" else None)
              ])));
    let flags = List.rev !flags in
    { usable = true
    ; incremental = flags <> []
    ; structural_incremental = List.exists structural flags
    ; flags
    ; reasons = List.rev !reasons
    }
  | _ ->
    { usable = false
    ; incremental = false
    ; structural_incremental = false
    ; flags = []
    ; reasons = List.rev !reasons
    }
;;

let viable ~incremental ~total = total > 0 && 100 * incremental >= 27 * total

let call ~structural ~total ~confirmed ~inspected =
  let adjusted =
    if inspected = 0 then structural else structural * confirmed / inspected
  in
  if
    inspected >= 10
    && viable ~incremental:structural ~total
    && viable ~incremental:adjusted ~total
  then "PASS"
  else "KILL"
;;

(* Sampling *)

let parse_form_index s =
  let seen = Hashtbl.create 1024 in
  String.split_on_char '\n' s
  |> List.filter_map (fun line ->
    let toks = String.split_on_char ' ' (String.trim line) |> List.filter (( <> ) "") in
    let k = List.length toks in
    if k < 5
    then None
    else (
      let form = List.hd toks
      and file = List.nth toks (k - 1)
      and date = List.nth toks (k - 2)
      and cik = int_of_string_opt (List.nth toks (k - 3)) in
      let date =
        if String.length date = 8 && digits date
        then
          Printf.sprintf
            "%s-%s-%s"
            (String.sub date 0 4)
            (String.sub date 4 2)
            (String.sub date 6 2)
        else date
      in
      match cik with
      | Some cik
        when (form = "10-Q" || form = "10-K" || form = "8-K")
             && String.ends_with ~suffix:".txt" file
             && days_of_date date <> None ->
        let base = Filename.basename file in
        let acc = String.sub base 0 (String.length base - 4) in
        if Hashtbl.mem seen acc
        then None
        else (
          Hashtbl.add seen acc ();
          Some (form, cik, date, acc))
      | _ -> None))
;;

let order_key acc = Digestif.SHA256.(to_hex (digest_string acc))

type index_page =
  { ip_accept : string option
  ; ip_form : string option
  ; ip_period : string option
  ; ip_sic : int option
  ; ip_primary : string option
  }

let parse_index_page s =
  let lines = html_lines s in
  let rec after label = function
    | l :: v :: _ when l = label -> Some v
    | _ :: rest -> after label rest
    | [] -> None
  in
  let word_after prefix l =
    let n = String.length prefix in
    if String.starts_with ~prefix l
    then (
      match
        String.split_on_char ' ' (String.sub l n (String.length l - n))
        |> List.filter (( <> ) "")
      with
      | w :: _ -> Some w
      | [] -> None)
    else None
  in
  let sic =
    List.find_map
      (fun l ->
         match find_from l 0 "SIC: " with
         | Some i -> word_after "SIC: " (String.sub l i (String.length l - i))
         | None -> None)
      lines
  in
  let form = List.find_map (word_after "Form ") lines in
  (* Document table: the first row whose Type cell is the form, with its link. *)
  let rows = ref []
  and cells = ref []
  and href = ref None
  and cell = Buffer.create 64
  and in_cell = ref false in
  List.iter
    (function
      | Tag { name = "tr"; closing = false; _ } ->
        cells := [];
        href := None
      | Tag { name = "tr"; closing = true; _ } ->
        rows := (List.rev !cells, !href) :: !rows
      | Tag { name = "td" | "th"; closing = false; _ } ->
        Buffer.clear cell;
        in_cell := true
      | Tag { name = "td" | "th"; closing = true; _ } ->
        cells := collapse (decode (Buffer.contents cell)) :: !cells;
        in_cell := false
      | Tag ({ name = "a"; closing = false; _ } as t) ->
        if !href = None && attr t "href" <> "" then href := Some (attr t "href")
      | Tag _ -> ()
      | Text x -> if !in_cell then Buffer.add_string cell x)
    (tokenize s);
  let primary =
    match form with
    | None -> None
    | Some form ->
      List.find_map
        (fun (cs, h) ->
           match cs, h with
           | _ :: _ :: _ :: ty :: _, Some h when ty = form ->
             let h =
               if String.starts_with ~prefix:"/ix?doc=" h
               then String.sub h 8 (String.length h - 8)
               else h
             in
             if
               String.starts_with ~prefix:"/Archives/edgar/data/" h
               && (String.ends_with ~suffix:".htm" (lower h)
                   || String.ends_with ~suffix:".html" (lower h))
             then Some h
             else None
           | _ -> None)
        (List.rev !rows)
  in
  { ip_accept = Option.bind (after "Accepted" lines) norm_timestamp
  ; ip_form = form
  ; ip_period = after "Period of Report" lines
  ; ip_sic = Option.bind sic int_of_string_opt
  ; ip_primary = primary
  }
;;

let sic_eligible = function
  | None -> Error "no SIC code"
  | Some s when s >= 6000 && s <= 6799 ->
    Error (Printf.sprintf "SIC %d (finance, insurance, real estate, SPAC or fund)" s)
  | Some 9995 -> Error "SIC 9995 (non-operating)"
  | Some _ -> Ok ()
;;

let listed (f : filing) =
  if
    List.exists
      (fun x -> contains_any (lower x) [ "nasdaq"; "nyse"; "new york stock exchange" ])
      f.exchanges
  then Ok ()
  else Error "cover lists no Nasdaq/NYSE class"
;;

let doc_eligible (f : filing) =
  let cat = lower (Option.value f.filer_category ~default:"") in
  if f.shell = Some true
  then Error "shell company"
  else if contains cat "large accelerated"
  then (
    match f.assets with
    | Some a when a > 10e9 -> Error "large accelerated filer with assets above $10bn"
    | _ -> Ok ())
  else if contains cat "non-accelerated"
  then (
    match f.assets with
    | Some a when a < 50e6 -> Error "non-accelerated filer with assets below $50m"
    | _ -> Ok ())
  else Ok ()
;;

let release_candidates rows ~cik ~date =
  match days_of_date date with
  | None -> []
  | Some d ->
    List.filter_map
      (fun (form, c, dt, acc) ->
         match days_of_date dt with
         | Some x when form = "8-K" && c = cik && x <= d && d - x <= 22 -> Some (dt, acc)
         | _ -> None)
      rows
    |> List.sort (fun a b -> compare b a)
    |> List.map snd
;;

let release_ok ~filing_accept (sub : submission) =
  match sub.form, sub.acceptance with
  | Some "8-K", Some release ->
    if List.mem "2.02" sub.items
    then pit_check ~release ~filing:filing_accept
    else Error "8-K without Item 2.02"
  | Some "8-K", None -> Error "8-K without acceptance stamp"
  | _ -> Error "not an 8-K"
;;

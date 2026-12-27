(* See prospectus_blind.mli. *)

open Nport_io
module T = Thirteenf

type paragraph =
  { doc_type : string
  ; index : int
  ; target_match : bool
  ; text : string
  }

type isolated =
  { file : string
  ; filed : string
  ; accepted : string
  ; form : string
  ; kept_paragraphs : int
  ; rejected_perf_paragraphs : int
  ; other_paragraphs : int
  ; paragraphs : paragraph list
  ; rendered : string
  ; sha256_raw : string
  }

let keep_cues =
  [ "rebalanc"
  ; "reconstitut"
  ; "index"
  ; "weight"
  ; "cap "
  ; "capped"
  ; "buffer"
  ; "constituent"
  ; "component"
  ; "effective date"
  ; "reference date"
  ; "closing auction"
  ; "market close"
  ; "schedule"
  ; "quarterly"
  ; "semi-annual"
  ; "semiannual"
  ; "annual"
  ; "monthly"
  ; "methodology"
  ; "rule"
  ; "index provider"
  ; "liquidat"
  ; "closure"
  ; "terminat"
  ; "merger"
  ; "reorganiz"
  ; "name change"
  ; "supplement"
  ; "ticker"
  ]
;;

let reject_cues =
  [ "average annual"
  ; "total return"
  ; "after-tax"
  ; "after tax"
  ; "before taxes"
  ; "financial highlights"
  ; "best quarter"
  ; "worst quarter"
  ; "highest quarterly"
  ; "lowest quarterly"
  ; "highest return"
  ; "lowest return"
  ; "best return"
  ; "worst return"
  ; "net asset value"
  ; "nav "
  ; "nav."
  ; "market price"
  ; "closing price"
  ; "distribution"
  ; "yield"
  ; "expense ratio"
  ; "management fee"
  ; "acquired fund"
  ; "annual fund operating"
  ; "portfolio turnover"
  ; "turnover rate"
  ; "bar chart"
  ; "calendar year"
  ; "1 year"
  ; "5 year"
  ; "10 year"
  ; "since inception"
  ; "hypothetical"
  ; "cumulative return"
  ; "past performance"
  ; "does not guarantee"
  ; "investment results"
  ; "10,000"
  ; "$"
  ]
;;

let leak_terms =
  [ "$"
  ; "average annual"
  ; "total return"
  ; "after-tax"
  ; "before taxes"
  ; "financial highlights"
  ; "best quarter"
  ; "worst quarter"
  ; "highest quarterly"
  ; "lowest quarterly"
  ; "highest return"
  ; "lowest return"
  ; "best return"
  ; "worst return"
  ; "net asset value"
  ; "market price"
  ; "closing price"
  ; "expense ratio"
  ; "portfolio turnover"
  ; "bar chart"
  ; "past performance"
  ]
;;

let binary_exts = [ ".pdf"; ".jpg"; ".jpeg"; ".gif"; ".png"; ".zip"; ".xls"; ".xlsx" ]
let binary_types = [ "GRAPHIC"; "ZIP"; "EXCEL"; "PDF"; "BINARY" ]

let find_sub ?(from = 0) hay needle =
  let hn = String.length hay
  and nn = String.length needle in
  if nn = 0
  then Some from
  else (
    let limit = hn - nn in
    let rec go i =
      if i > limit
      then None
      else if String.sub hay i nn = needle
      then Some i
      else go (i + 1)
    in
    if from < 0 || from > limit then None else go from)
;;

let contains hay needle = Option.is_some (find_sub hay needle)

let is_word_char c =
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
;;

let has_word lower word =
  let hn = String.length lower
  and wn = String.length word in
  let rec go from =
    match find_sub ~from lower word with
    | None -> false
    | Some i ->
      let left_ok = i = 0 || not (is_word_char lower.[i - 1]) in
      let right_idx = i + wn in
      let right_ok = right_idx = hn || not (is_word_char lower.[right_idx]) in
      if left_ok && right_ok then true else go (i + 1)
  in
  go 0
;;

let leak_check text =
  let lower = String.lowercase_ascii text in
  let hits = List.filter (fun term -> contains lower term) leak_terms in
  if hits = [] then Ok () else Error hits
;;

let is_digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s

let parse_sgml_date raw =
  let s = String.trim raw in
  if String.length s >= 8 && is_digits (String.sub s 0 8)
  then (
    let y = String.sub s 0 4
    and m = String.sub s 4 2
    and d = String.sub s 6 2 in
    let iso = Printf.sprintf "%s-%s-%s" y m d in
    T.parse_date iso)
  else if String.length s >= 10
  then T.parse_date (String.sub s 0 10)
  else T.parse_date s
;;

let normalize_accepted raw =
  let s = String.trim raw in
  if String.length s = 14 && is_digits s
  then (
    let d =
      Printf.sprintf "%s-%s-%s" (String.sub s 0 4) (String.sub s 4 2) (String.sub s 6 2)
    in
    match T.parse_date d with
    | Some iso ->
      Some
        ( iso
        , Printf.sprintf
            "%sT%s:%s:%s"
            iso
            (String.sub s 8 2)
            (String.sub s 10 2)
            (String.sub s 12 2) )
    | None -> None)
  else (
    match parse_sgml_date s with
    | Some iso -> Some (iso, iso)
    | None -> None)
;;

let extract_header_value lines prefixes =
  let rec go = function
    | [] -> ""
    | line :: rest ->
      let trimmed = String.trim line in
      let upper = String.uppercase_ascii trimmed in
      let matched =
        List.find_map
          (fun p ->
             if String.starts_with ~prefix:p upper
             then (
               let v =
                 String.trim
                   (String.sub
                      trimmed
                      (String.length p)
                      (String.length trimmed - String.length p))
               in
               Some v)
             else None)
          prefixes
      in
      (match matched with
       | Some v -> v
       | None -> go rest)
  in
  go lines
;;

let parse_header ~file raw =
  let upper = String.uppercase_ascii raw in
  let head_end =
    match find_sub upper "<DOCUMENT>" with
    | Some i -> i
    | None -> min (String.length raw) 16384
  in
  let head = String.sub raw 0 head_end in
  let lines = String.split_on_char '\n' head in
  let filed_raw = extract_header_value lines [ "FILED AS OF DATE:" ] in
  let accepted_raw = extract_header_value lines [ "<ACCEPTANCE-DATETIME>" ] in
  let form_raw = extract_header_value lines [ "CONFORMED SUBMISSION TYPE:" ] in
  let filed =
    if filed_raw = ""
    then ""
    else (
      match parse_sgml_date filed_raw with
      | Some d ->
        if d >= T.embargo_start
        then
          refuse
            "%s: FILED AS OF DATE %s is in the protected forward window (on or after %s)"
            (Filename.basename file)
            d
            T.embargo_start;
        d
      | None -> "")
  in
  let accepted =
    if accepted_raw = ""
    then ""
    else (
      match normalize_accepted accepted_raw with
      | Some (d, full) ->
        if d >= T.embargo_start
        then
          refuse
            "%s: ACCEPTANCE-DATETIME %s is in the protected forward window (on or after \
             %s)"
            (Filename.basename file)
            d
            T.embargo_start;
        full
      | None -> "")
  in
  filed, accepted, form_raw
;;

type raw_doc =
  { d_type : string
  ; d_filename : string
  ; d_body : string
  }

let extract_tag_line upper body tag =
  match find_sub upper tag with
  | None -> ""
  | Some i ->
    let start = i + String.length tag in
    let stop =
      match String.index_from_opt body start '\n' with
      | Some j -> j
      | None -> String.length body
    in
    String.trim (String.sub body start (stop - start))
;;

let parse_documents ~default_form raw =
  let upper = String.uppercase_ascii raw in
  let len = String.length raw in
  let open_tag = "<DOCUMENT>"
  and close_tag = "</DOCUMENT>" in
  let rec collect acc pos =
    match find_sub ~from:pos upper open_tag with
    | None -> List.rev acc
    | Some i ->
      let start = i + String.length open_tag in
      let stop, next_pos =
        match find_sub ~from:start upper close_tag with
        | Some j -> j, j + String.length close_tag
        | None -> len, len
      in
      let chunk = String.sub raw start (stop - start) in
      let chunk_u = String.uppercase_ascii chunk in
      let d_type = extract_tag_line chunk_u chunk "<TYPE>" in
      let d_filename = extract_tag_line chunk_u chunk "<FILENAME>" in
      let d_body =
        match find_sub chunk_u "<TEXT>" with
        | None -> chunk
        | Some ti ->
          let ts = ti + String.length "<TEXT>" in
          let te =
            match find_sub ~from:ts chunk_u "</TEXT>" with
            | Some tj -> tj
            | None -> String.length chunk
          in
          String.sub chunk ts (te - ts)
      in
      collect ({ d_type; d_filename; d_body } :: acc) next_pos
  in
  let docs = collect [] 0 in
  if docs = []
  then (
    let body =
      match find_sub upper "<TEXT>" with
      | None -> raw
      | Some ti ->
        let ts = ti + String.length "<TEXT>" in
        let te =
          match find_sub ~from:ts upper "</TEXT>" with
          | Some tj -> tj
          | None -> len
        in
        String.sub raw ts (te - ts)
    in
    [ { d_type = (if default_form = "" then "TEXT" else default_form)
      ; d_filename = ""
      ; d_body = body
      }
    ])
  else docs
;;

let is_binary_doc (d : raw_doc) =
  let fn = String.lowercase_ascii (String.trim d.d_filename) in
  let ty = String.uppercase_ascii (String.trim d.d_type) in
  List.exists (fun ext -> String.ends_with ~suffix:ext fn) binary_exts
  || List.mem ty binary_types
  || String.starts_with ~prefix:"begin " (String.trim d.d_body)
;;

let strip_paired_tag raw tag =
  let open_s = "<" ^ tag
  and close_s = "</" ^ tag ^ ">" in
  let upper = String.uppercase_ascii raw in
  let len = String.length raw in
  let buf = Buffer.create len in
  let rec go pos =
    match find_sub ~from:pos upper open_s with
    | None -> Buffer.add_substring buf raw pos (len - pos)
    | Some i ->
      let after = i + String.length open_s in
      let is_tag =
        after < len
        &&
        match raw.[after] with
        | '>' | ' ' | '\t' | '\n' | '\r' | '/' -> true
        | _ -> false
      in
      if not is_tag
      then (
        Buffer.add_substring buf raw pos (after - pos);
        go after)
      else (
        Buffer.add_substring buf raw pos (i - pos);
        match find_sub ~from:after upper close_s with
        | None -> ()
        | Some j -> go (j + String.length close_s))
  in
  go 0;
  Buffer.contents buf
;;

let strip_comments raw =
  let len = String.length raw in
  let buf = Buffer.create len in
  let rec go pos =
    match find_sub ~from:pos raw "<!--" with
    | None -> Buffer.add_substring buf raw pos (len - pos)
    | Some i ->
      Buffer.add_substring buf raw pos (i - pos);
      (match find_sub ~from:(i + 4) raw "-->" with
       | None -> ()
       | Some j -> go (j + 3))
  in
  go 0;
  Buffer.contents buf
;;

let block_tags =
  [ "p"
  ; "br"
  ; "div"
  ; "tr"
  ; "li"
  ; "h1"
  ; "h2"
  ; "h3"
  ; "h4"
  ; "h5"
  ; "h6"
  ; "table"
  ; "thead"
  ; "tbody"
  ; "tfoot"
  ; "blockquote"
  ; "hr"
  ; "dt"
  ; "dd"
  ; "section"
  ; "article"
  ]
;;

let cell_tags = [ "td"; "th" ]

let tag_name raw start stop =
  let rec skip_ws i =
    if i < stop && (raw.[i] = ' ' || raw.[i] = '\t' || raw.[i] = '\n' || raw.[i] = '\r')
    then skip_ws (i + 1)
    else i
  in
  let i = skip_ws start in
  let i = if i < stop && raw.[i] = '/' then skip_ws (i + 1) else i in
  let rec take j = if j < stop && is_word_char raw.[j] then take (j + 1) else j in
  let j = take i in
  String.lowercase_ascii (String.sub raw i (j - i))
;;

let strip_tags raw =
  let len = String.length raw in
  let buf = Buffer.create len in
  let rec go pos =
    if pos >= len
    then ()
    else (
      match String.index_from_opt raw pos '<' with
      | None -> Buffer.add_substring buf raw pos (len - pos)
      | Some i ->
        Buffer.add_substring buf raw pos (i - pos);
        (match String.index_from_opt raw (i + 1) '>' with
         | None -> Buffer.add_substring buf raw i (len - i)
         | Some j ->
           let name = tag_name raw (i + 1) j in
           if List.mem name block_tags
           then Buffer.add_char buf '\n'
           else if List.mem name cell_tags
           then Buffer.add_char buf ' ';
           go (j + 1)))
  in
  go 0;
  Buffer.contents buf
;;

let decode_numeric_entity ent =
  let n_opt =
    if String.starts_with ~prefix:"#x" ent || String.starts_with ~prefix:"#X" ent
    then int_of_string_opt ("0x" ^ String.sub ent 2 (String.length ent - 2))
    else if String.starts_with ~prefix:"#" ent
    then int_of_string_opt (String.sub ent 1 (String.length ent - 1))
    else None
  in
  match n_opt with
  | None -> None
  | Some code when code >= 32 && code <= 126 -> Some (String.make 1 (Char.chr code))
  | Some 160 -> Some " "
  | Some (8211 | 8212) -> Some "-"
  | Some (8216 | 8217) -> Some "'"
  | Some (8220 | 8221) -> Some "\""
  | Some 8226 -> Some "*"
  | Some 8203 -> Some ""
  | Some (9 | 10 | 13) -> Some " "
  | Some _ -> Some " "
;;

let decode_entities raw =
  let len = String.length raw in
  let buf = Buffer.create len in
  let rec go pos =
    if pos >= len
    then ()
    else (
      match String.index_from_opt raw pos '&' with
      | None -> Buffer.add_substring buf raw pos (len - pos)
      | Some i ->
        Buffer.add_substring buf raw pos (i - pos);
        let max_semi = min len (i + 12) in
        let semi =
          let rec find k =
            if k >= max_semi
            then None
            else if raw.[k] = ';'
            then Some k
            else if raw.[k] = '&' || raw.[k] = ' ' || raw.[k] = '\n'
            then None
            else find (k + 1)
          in
          find (i + 1)
        in
        (match semi with
         | None ->
           Buffer.add_char buf '&';
           go (i + 1)
         | Some j ->
           let ent = String.sub raw (i + 1) (j - i - 1) in
           let low = String.lowercase_ascii ent in
           let decoded =
             match low with
             | "nbsp" -> Some " "
             | "amp" -> Some "&"
             | "lt" -> Some "<"
             | "gt" -> Some ">"
             | "quot" -> Some "\""
             | "apos" -> Some "'"
             | "ndash" | "mdash" -> Some "-"
             | "lsquo" | "rsquo" -> Some "'"
             | "ldquo" | "rdquo" -> Some "\""
             | _ -> decode_numeric_entity ent
           in
           (match decoded with
            | Some s ->
              Buffer.add_string buf s;
              go (j + 1)
            | None ->
              Buffer.add_substring buf raw i (j - i + 1);
              go (j + 1))))
  in
  go 0;
  Buffer.contents buf
;;

let normalize_space s =
  let len = String.length s in
  let buf = Buffer.create len in
  let in_ws = ref true in
  let i = ref 0 in
  while !i < len do
    let c = s.[!i] in
    let is_nbsp = c = '\xC2' && !i + 1 < len && s.[!i + 1] = '\xA0' in
    if is_nbsp
    then (
      if not !in_ws
      then (
        Buffer.add_char buf ' ';
        in_ws := true);
      i := !i + 2)
    else if c = ' ' || c = '\t' || c = '\r' || c = '\n'
    then (
      if not !in_ws
      then (
        Buffer.add_char buf ' ';
        in_ws := true);
      incr i)
    else (
      Buffer.add_char buf c;
      in_ws := false;
      incr i)
  done;
  let out = Buffer.contents buf in
  let olen = String.length out in
  if olen > 0 && out.[olen - 1] = ' ' then String.sub out 0 (olen - 1) else out
;;

let html_to_paragraphs raw =
  let cleaned =
    raw
    |> (fun s -> strip_paired_tag s "SCRIPT")
    |> (fun s -> strip_paired_tag s "STYLE")
    |> strip_comments
    |> strip_tags
    |> decode_entities
  in
  String.split_on_char '\n' cleaned
  |> List.filter_map (fun line ->
    let s = normalize_space line in
    if s = "" then None else Some s)
;;

let has_reject_cue lower =
  List.exists (fun cue -> contains lower cue) reject_cues || has_word lower "nav"
;;

let has_keep_cue lower = List.exists (fun cue -> contains lower cue) keep_cues

let render ~file ~filed ~accepted ~form ~kept ~rejected ~other ~match_target paragraphs =
  let buf = Buffer.create 4096 in
  let add fmt = Printf.kbprintf (fun _ -> ()) buf fmt in
  add "# isolated_file=%s\n" (Filename.basename file);
  add "# filed=%s\n" filed;
  add "# accepted=%s\n" accepted;
  add "# form=%s\n" form;
  add "# kept_paragraphs=%d\n" kept;
  add "# rejected_perf_paragraphs=%d\n" rejected;
  add "# other_paragraphs=%d\n" other;
  add "# leak_check=pass\n";
  List.iter
    (fun (p : paragraph) ->
       Buffer.add_char buf '\n';
       (match match_target with
        | Some _ ->
          add
            "[%s | %d | TARGET=%s]\n"
            p.doc_type
            p.index
            (if p.target_match then "yes" else "no")
        | None -> add "[%s | %d]\n" p.doc_type p.index);
       Buffer.add_string buf p.text;
       Buffer.add_char buf '\n')
    paragraphs;
  Buffer.contents buf
;;

let sanitize_tsv s =
  String.map (fun c -> if c = '\t' || c = '\n' || c = '\r' then ' ' else c) s
;;

let isolate_string ~file ~sha256_raw ?match_target raw =
  let filed, accepted, form = parse_header ~file raw in
  let docs = parse_documents ~default_form:form raw in
  let match_lower =
    match match_target with
    | Some s ->
      let t = String.lowercase_ascii (String.trim s) in
      if t = "" then None else Some t
    | None -> None
  in
  let kept = ref 0
  and rejected = ref 0
  and other = ref 0
  and kept_rev = ref [] in
  List.iter
    (fun (d : raw_doc) ->
       if not (is_binary_doc d)
       then (
         let doc_type =
           let t = String.trim d.d_type in
           if t <> "" then t else if form <> "" then form else "TEXT"
         in
         let paras = html_to_paragraphs d.d_body in
         List.iter
           (fun text ->
              let lower = String.lowercase_ascii text in
              if has_reject_cue lower
              then incr rejected
              else if has_keep_cue lower
              then (
                incr kept;
                let target_match =
                  match match_lower with
                  | Some q -> contains lower q
                  | None -> false
                in
                kept_rev
                := { doc_type = sanitize_tsv doc_type; index = !kept; target_match; text }
                   :: !kept_rev)
              else incr other)
           paras))
    docs;
  let paragraphs = List.rev !kept_rev in
  let rendered =
    render
      ~file
      ~filed
      ~accepted
      ~form
      ~kept:!kept
      ~rejected:!rejected
      ~other:!other
      ~match_target:match_lower
      paragraphs
  in
  (match leak_check rendered with
   | Ok () -> ()
   | Error reasons ->
     refuse
       "%s: leak_check failed (%s)"
       (Filename.basename file)
       (String.concat ", " reasons));
  { file = Filename.basename file
  ; filed
  ; accepted
  ; form = (if form <> "" then form else "UNKNOWN")
  ; kept_paragraphs = !kept
  ; rejected_perf_paragraphs = !rejected
  ; other_paragraphs = !other
  ; paragraphs
  ; rendered
  ; sha256_raw
  }
;;

let read_all_bytes path =
  let is_gz = String.ends_with ~suffix:".gz" (String.lowercase_ascii path) in
  let buf = Buffer.create 65536 in
  let chunk = Bytes.create 65536 in
  if is_gz
  then (
    let ic = Gzip.open_in path in
    Fun.protect
      ~finally:(fun () -> Gzip.close_in ic)
      (fun () ->
         let rec go () =
           match Gzip.input ic chunk 0 65536 with
           | 0 -> ()
           | n ->
             Buffer.add_subbytes buf chunk 0 n;
             go ()
         in
         go ()))
  else
    In_channel.with_open_bin path (fun ic ->
      let rec go () =
        match In_channel.input ic chunk 0 65536 with
        | 0 -> ()
        | n ->
          Buffer.add_subbytes buf chunk 0 n;
          go ()
      in
      go ());
  Buffer.contents buf
;;

let isolate_file ?match_target path =
  if not (Sys.file_exists path) then refuse "%s does not exist" (Filename.basename path);
  let sha256_raw = sha256_file path in
  let raw = read_all_bytes path in
  isolate_string ~file:path ~sha256_raw ?match_target raw
;;

let ensure_empty_out out =
  if Sys.file_exists out
  then (
    if not (Sys.is_directory out)
    then refuse "%s already exists and is not a directory" out;
    if Array.length (Sys.readdir out) > 0
    then refuse "%s already exists and is not empty" out)
  else Sys.mkdir out 0o755
;;

let manifest_header =
  "file\tfiled\taccepted\tform\tkept_paragraphs\trejected_perf_paragraphs\tother_paragraphs\tleak_check\tsha256_raw\tsha256_isolated"
;;

let run_files ~out ?match_target ~synthetic paths =
  if paths = [] then refuse "no prospectus files supplied";
  let results = List.map (isolate_file ?match_target) paths in
  let seen = Hashtbl.create 16 in
  List.iter
    (fun (r : isolated) ->
       if Hashtbl.mem seen r.file then refuse "duplicate input basename %s" r.file;
       Hashtbl.replace seen r.file ())
    results;
  ensure_empty_out out;
  let manifest_rows =
    List.map
      (fun (r : isolated) ->
         (match leak_check r.rendered with
          | Ok () -> ()
          | Error reasons ->
            refuse "%s: leak_check failed (%s)" r.file (String.concat ", " reasons));
         let iso_path = Filename.concat out (r.file ^ ".isolated.txt") in
         let w = create iso_path in
         let lines = String.split_on_char '\n' r.rendered in
         let lines =
           match List.rev lines with
           | "" :: rest -> List.rev rest
           | _ -> lines
         in
         List.iter (write_line w) lines;
         let sha256_isolated, _ = finish w in
         String.concat
           "\t"
           [ sanitize_tsv r.file
           ; sanitize_tsv r.filed
           ; sanitize_tsv r.accepted
           ; sanitize_tsv r.form
           ; string_of_int r.kept_paragraphs
           ; string_of_int r.rejected_perf_paragraphs
           ; string_of_int r.other_paragraphs
           ; "pass"
           ; r.sha256_raw
           ; sha256_isolated
           ])
      results
  in
  let mw = create (Filename.concat out "manifest.tsv") in
  write_line mw manifest_header;
  List.iter (write_line mw) manifest_rows;
  ignore (finish mw);
  `Assoc
    [ "schema", `String "prospectus-blind-v1"
    ; "synthetic", `Bool synthetic
    ; "files_processed", `Int (List.length results)
    ; ( "kept_paragraphs"
      , `Int (List.fold_left (fun s (r : isolated) -> s + r.kept_paragraphs) 0 results) )
    ; ( "rejected_perf_paragraphs"
      , `Int
          (List.fold_left
             (fun s (r : isolated) -> s + r.rejected_perf_paragraphs)
             0
             results) )
    ; ( "other_paragraphs"
      , `Int (List.fold_left (fun s (r : isolated) -> s + r.other_paragraphs) 0 results) )
    ; "leak_check", `String "pass"
    ]
;;

exception Refused of string

type span =
  { start : int
  ; stop : int
  }

type sentence =
  { at : span
  ; para : int
  ; heading : bool
  }

type t =
  { raw : string
  ; html : bool
  ; text : string
  ; low : string
  ; from_ : int array
  ; upto : int array
  ; sentences : sentence array
  }

let max_bytes = 64 * 1024 * 1024

(* One folded character with the raw bytes behind it. [Break] ends a paragraph, [Line] is a wrap. *)
type piece =
  | Text of string
  | Space
  | Line
  | Break

let entity = function
  | "nbsp" | "ensp" | "emsp" | "thinsp" -> Space
  | "amp" -> Text "&"
  | "lt" -> Text "<"
  | "gt" -> Text ">"
  | "quot" | "ldquo" | "rdquo" -> Text "\""
  | "apos" | "lsquo" | "rsquo" -> Text "'"
  | "ndash" | "mdash" | "minus" -> Text "-"
  | "sect" -> Text "S"
  | "bull" | "middot" -> Text "*"
  | "hellip" -> Text "..."
  | _ -> Text "?"
;;

let code_point = function
  | 9 | 32 | 0xa0 | 0x2002 | 0x2003 | 0x2009 | 0x200a | 0x202f | 0x3000 -> Space
  | 10 | 13 -> Line
  | 0x200b | 0xfeff | 0xad | 0x2060 -> Text ""
  | 0x2018 | 0x2019 | 0x91 | 0x92 | 0x2032 -> Text "'"
  | 0x201c | 0x201d | 0x93 | 0x94 | 0x2033 -> Text "\""
  | 0x2010 | 0x2011 | 0x2012 | 0x2013 | 0x2014 | 0x2212 | 0x96 | 0x97 -> Text "-"
  | 0x2022 | 0xb7 | 0x95 -> Text "*"
  | 0x2026 | 0x85 -> Text "..."
  | c when c >= 0x20 && c < 0x7f -> Text (String.make 1 (Char.chr c))
  | _ -> Text "?"
;;

let lower = String.lowercase_ascii

let is_html raw =
  let head = lower (String.sub raw 0 (min (String.length raw) 65536)) in
  let has s =
    let n = String.length s in
    let rec go i =
      i + n <= String.length head && (String.equal (String.sub head i n) s || go (i + 1))
    in
    go 0
  in
  List.exists has [ "<html"; "<p>"; "<p "; "<div"; "</"; "<br" ]
;;

let block =
  [ "p"
  ; "div"
  ; "br"
  ; "tr"
  ; "td"
  ; "th"
  ; "li"
  ; "ul"
  ; "ol"
  ; "table"
  ; "h1"
  ; "h2"
  ; "h3"
  ; "h4"
  ; "h5"
  ; "h6"
  ; "hr"
  ; "title"
  ; "body"
  ; "page"
  ; "section"
  ; "article"
  ; "blockquote"
  ]
;;

(* The first [sub] at or after [i], or the end of the string. *)
let find_from s sub i =
  let n = String.length s
  and m = String.length sub in
  let rec go i =
    if i + m > n
    then n
    else if s.[i] = sub.[0] && String.sub s i m = sub
    then i
    else go (i + 1)
  in
  go i
;;

let pieces ~html raw emit =
  let n = String.length raw in
  let low = if html then lower raw else raw in
  let hidden = ref None in
  let put kind i j =
    match !hidden, kind with
    | Some _, _ -> ()
    | None, _ -> emit kind i j
  in
  let tag i =
    (* [i] is at '<'. Returns the byte after the tag. *)
    if i + 3 < n && String.sub raw i 4 = "<!--"
    then min n (find_from raw "-->" (i + 4) + 3)
    else (
      let j = min n (find_from raw ">" i + 1) in
      let closing = i + 1 < n && raw.[i + 1] = '/' in
      let a = if closing then i + 2 else i + 1 in
      let b = ref a in
      while
        !b < j
        &&
        match low.[!b] with
        | 'a' .. 'z' | '0' .. '9' | ':' -> true
        | _ -> false
      do
        incr b
      done;
      let name = String.sub low a (!b - a) in
      let body = String.sub low i (j - i) in
      let compact = String.concat "" (String.split_on_char ' ' body) in
      let holds s = find_from compact s 0 < String.length compact in
      let self_closing = j >= 2 && raw.[j - 2] = '/' in
      if (not closing) && (name = "script" || name = "style")
      then min n (find_from low ("</" ^ name) j)
      else (
        (match !hidden with
         | Some (h, d) when h = name && not self_closing ->
           let d = if closing then d - 1 else d + 1 in
           hidden := if d = 0 then None else Some (h, d)
         | Some _ -> ()
         | None ->
           if
             (not closing)
             && (not self_closing)
             && name <> "br"
             && (holds "display:none" || name = "ix:hidden")
           then hidden := Some (name, 1)
           else if List.mem name block
           then put Break i j);
        j))
  in
  let rec go i =
    if i < n
    then (
      let c = raw.[i] in
      if
        html
        && c = '<'
        && i + 1 < n
        &&
        match raw.[i + 1] with
        | 'a' .. 'z' | 'A' .. 'Z' | '/' | '!' | '?' -> true
        | _ -> false
      then go (tag i)
      else if html && c = '&'
      then (
        let j = find_from raw ";" i in
        if j < n && j - i <= 9 && j > i + 1
        then (
          let name = String.sub raw (i + 1) (j - i - 1) in
          let kind =
            if name.[0] = '#'
            then (
              let digits = String.sub name 1 (String.length name - 1) in
              let digits =
                if digits <> "" && (digits.[0] = 'x' || digits.[0] = 'X')
                then "0" ^ digits
                else digits
              in
              match int_of_string_opt digits with
              | Some c -> code_point c
              | None -> Text "?")
            else entity name
          in
          put (if kind = Line then Space else kind) i (j + 1);
          go (j + 1))
        else (
          put (Text "&") i (i + 1);
          go (i + 1)))
      else if Char.code c < 0x80
      then (
        let kind = code_point (Char.code c) in
        put (if html && kind = Line then Space else kind) i (i + 1);
        go (i + 1))
      else (
        let d = String.get_utf_8_uchar raw i in
        if Uchar.utf_decode_is_valid d
        then (
          let len = Uchar.utf_decode_length d in
          put (code_point (Uchar.to_int (Uchar.utf_decode_uchar d))) i (i + len);
          go (i + len))
        else (
          (* Not UTF-8: read the byte as Windows-1252. *)
          put (code_point (Char.code c)) i (i + 1);
          go (i + 1))))
  in
  go 0
;;

(* A word broken at a line end keeps its hyphen only after a prefix that is written with one. *)
let keeps_hyphen =
  [ "open"; "newly"; "ex"; "non"; "opt"; "co"; "closed"; "book"; "pre"; "self"; "then" ]
;;

let paragraphs ~html raw =
  let b = Buffer.create (String.length raw) in
  let from_ = ref []
  and upto = ref [] in
  let add s i j =
    String.iter
      (fun c ->
         Buffer.add_char b c;
         from_ := i :: !from_;
         upto := j :: !upto)
      s
  in
  let last () =
    if Buffer.length b = 0 then '\n' else Buffer.nth b (Buffer.length b - 1)
  in
  let drop () =
    Buffer.truncate b (Buffer.length b - 1);
    from_ := List.tl !from_;
    upto := List.tl !upto
  in
  let last_word () =
    let k = ref (Buffer.length b - 2) in
    while !k >= 0 && Buffer.nth b !k <> ' ' && Buffer.nth b !k <> '\n' do
      decr k
    done;
    lower (Buffer.sub b (!k + 1) (Buffer.length b - !k - 2))
  in
  let lines = ref 0 in
  let break i j =
    while last () = ' ' do
      drop ()
    done;
    if last () <> '\n' then add "\n" i j
  in
  pieces ~html raw (fun kind i j ->
    match kind with
    | Text "" -> ()
    | Text s ->
      if !lines = 1 && last () = ' ' && Buffer.length b >= 3
      then (
        let k = Buffer.length b in
        if
          Buffer.nth b (k - 2) = '-'
          && (match s.[0] with
              | 'a' .. 'z' -> true
              | _ -> false)
          &&
          match Buffer.nth b (k - 3) with
          | 'a' .. 'z' | 'A' .. 'Z' -> true
          | _ -> false
        then (
          drop ();
          if not (List.mem (last_word ()) keeps_hyphen) then drop ()));
      lines := 0;
      add s i j
    | Space -> if last () <> ' ' && last () <> '\n' then add " " i j
    | Line ->
      incr lines;
      if !lines >= 2
      then break i j
      else if last () <> ' ' && last () <> '\n'
      then add " " i j
    | Break ->
      lines := 0;
      break i j);
  let arr l =
    let a = Array.of_list l in
    let n = Array.length a in
    Array.init n (fun i -> a.(n - 1 - i))
  in
  Buffer.contents b, arr !from_, arr !upto
;;

(* A page number or running head between two halves of a sentence. *)
let furniture s =
  let s = lower (String.trim s) in
  s = ""
  || s = "table of contents"
  || (String.length s <= 12
      && String.for_all
           (function
             | '0' .. '9' | '-' | ' ' | 'p' | 'a' | 'g' | 'e' -> true
             | _ -> false)
           s)
;;

let abbreviations =
  [ "u.s"
  ; "inc"
  ; "corp"
  ; "co"
  ; "ltd"
  ; "no"
  ; "mr"
  ; "ms"
  ; "mrs"
  ; "dr"
  ; "e.g"
  ; "i.e"
  ; "a.m"
  ; "p.m"
  ; "st"
  ; "jan"
  ; "feb"
  ; "mar"
  ; "apr"
  ; "jun"
  ; "jul"
  ; "aug"
  ; "sep"
  ; "sept"
  ; "oct"
  ; "nov"
  ; "dec"
  ; "vs"
  ; "approx"
  ; "sec"
  ; "n.a"
  ; "l.p"
  ; "s.a"
  ; "p.o"
  ]
;;

let split_sentences text =
  let n = String.length text in
  let out = ref [] in
  let para = ref 0 in
  let emit a b heading =
    let a = ref a
    and b = ref b in
    while !a < !b && (text.[!a] = ' ' || text.[!a] = '\n') do
      incr a
    done;
    while !b > !a && (text.[!b - 1] = ' ' || text.[!b - 1] = '\n') do
      decr b
    done;
    if !b > !a
    then out := { at = { start = !a; stop = !b }; para = !para; heading } :: !out
  in
  let words a b =
    let k = ref 1 in
    for i = a to b - 1 do
      if text.[i] = ' ' then incr k
    done;
    !k
  in
  let paragraph a b =
    let rec go start i =
      if i >= b
      then (
        let whole = start = a in
        let ends = b > a && String.contains ".?!;:" text.[b - 1] in
        emit start b (whole && (not ends) && words a b <= 14))
      else (
        match text.[i] with
        | '.' | '?' | '!' ->
          let j = ref (i + 1) in
          while !j < b && String.contains "\"')" text.[!j] do
            incr j
          done;
          let next_ok =
            !j + 1 < b
            && text.[!j] = ' '
            &&
            match text.[!j + 1] with
            | 'A' .. 'Z' | '0' .. '9' | '"' | '(' | '*' | '\'' -> true
            | _ -> false
          in
          let abbreviated =
            text.[i] = '.'
            &&
            let k = ref (i - 1) in
            while !k >= a && text.[!k] <> ' ' && text.[!k] <> '(' && text.[!k] <> '"' do
              decr k
            done;
            let w = lower (String.sub text (!k + 1) (i - !k - 1)) in
            List.mem w abbreviations
            || (String.length w = 1
                &&
                match w.[0] with
                | 'a' .. 'z' -> true
                | _ -> false)
          in
          if next_ok && not abbreviated
          then (
            emit start !j false;
            go !j !j)
          else go start (i + 1)
        | _ -> go start (i + 1))
    in
    go a a
  in
  let rec paras a =
    if a < n
    then (
      let b =
        match String.index_from_opt text a '\n' with
        | Some b -> b
        | None -> n
      in
      paragraph a b;
      incr para;
      paras (b + 1))
  in
  paras 0;
  Array.of_list (List.rev !out)
;;

(* Joins a paragraph to the next when only page furniture separates them mid-sentence. The furniture
   is blanked and the break becomes a space, so offsets keep pointing at the raw file. *)
let join_pages text =
  let b = Bytes.of_string text in
  let n = String.length text in
  let line a =
    match String.index_from_opt text a '\n' with
    | Some e -> e
    | None -> n
  in
  (* A short line without a full stop that comes back is a running head. *)
  let seen = Hashtbl.create 64 in
  let head s = String.length s <= 80 && not (String.contains s '.') in
  List.iter
    (fun l ->
       let l = lower (String.trim l) in
       if head l
       then Hashtbl.replace seen l (1 + Option.value (Hashtbl.find_opt seen l) ~default:0))
    (String.split_on_char '\n' text);
  let furniture s =
    furniture s
    ||
    let l = lower (String.trim s) in
    head l && Option.value (Hashtbl.find_opt seen l) ~default:0 >= 2
  in
  let rec go a =
    if a < n
    then (
      let e = line a in
      if e > a && e < n && not (String.contains ".?!;:" text.[e - 1])
      then (
        let rec skip s seen =
          if s >= n
          then None
          else (
            let e' = line s in
            if furniture (String.sub text s (e' - s))
            then skip (e' + 1) true
            else if seen && Char.lowercase_ascii text.[s] = text.[s] && text.[s] <> '*'
            then Some s
            else None)
        in
        match skip (e + 1) false with
        | Some s ->
          Bytes.fill b e (s - e) ' ';
          go s
        | None -> go (e + 1))
      else go (e + 1))
  in
  go 0;
  Bytes.to_string b
;;

(* Keeps one blank of each run, so a phrase reads the same across a page break. *)
let without_runs text from_ upto =
  let keep =
    List.filter
      (fun i -> not (text.[i] = ' ' && i > 0 && text.[i - 1] = ' '))
      (List.init (String.length text) Fun.id)
    |> Array.of_list
  in
  ( String.init (Array.length keep) (fun i -> text.[keep.(i)])
  , Array.map (fun i -> from_.(i)) keep
  , Array.map (fun i -> upto.(i)) keep )
;;

let of_string raw =
  if String.length raw > max_bytes
  then raise (Refused (Printf.sprintf "document over %d bytes" max_bytes));
  let html = is_html raw in
  let text, from_, upto = paragraphs ~html raw in
  let text, from_, upto = without_runs (join_pages text) from_ upto in
  { raw; html; text; low = lower text; from_; upto; sentences = split_sentences text }
;;

let sub t { start; stop } = String.sub t.text start (stop - start)

let raw_span t { start; stop } =
  if stop <= start then invalid_arg "Plan_text.raw_span: empty span";
  { start = t.from_.(start); stop = t.upto.(stop - 1) }
;;

(* Runs of blanks left by blanked furniture and by tags are not text. *)
let squeeze s =
  String.concat
    " "
    (List.filter
       (fun w -> w <> "")
       (String.split_on_char ' ' (String.map (fun c -> if c = '\n' then ' ' else c) s)))
;;

let text_at t { start; stop } =
  let b = Buffer.create (stop - start) in
  (* Raw offsets never decrease along the text, so the first match can be found by halving. *)
  let rec first lo hi =
    if lo >= hi
    then lo
    else (
      let m = (lo + hi) / 2 in
      if t.from_.(m) < start then first (m + 1) hi else first lo m)
  in
  let i = ref (first 0 (String.length t.text)) in
  while !i < String.length t.text && t.upto.(!i) <= stop do
    Buffer.add_char b t.text.[!i];
    incr i
  done;
  squeeze (Buffer.contents b)
;;

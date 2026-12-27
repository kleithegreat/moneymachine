open Core

let add_html_escaped buf s =
  String.iter s ~f:(function
    | '&' -> Buffer.add_string buf "&amp;"
    | '<' -> Buffer.add_string buf "&lt;"
    | '>' -> Buffer.add_string buf "&gt;"
    | '"' -> Buffer.add_string buf "&quot;"
    | '\'' -> Buffer.add_string buf "&#39;"
    | c -> Buffer.add_char buf c)
;;

let add_html_escaped_sub buf s ~pos ~len =
  for i = pos to pos + len - 1 do
    match s.[i] with
    | '&' -> Buffer.add_string buf "&amp;"
    | '<' -> Buffer.add_string buf "&lt;"
    | '>' -> Buffer.add_string buf "&gt;"
    | '"' -> Buffer.add_string buf "&quot;"
    | '\'' -> Buffer.add_string buf "&#39;"
    | c -> Buffer.add_char buf c
  done
;;

let emit_span buf cls s ~pos ~len =
  if len > 0
  then (
    Buffer.add_string buf {|<span class="|};
    Buffer.add_string buf cls;
    Buffer.add_string buf {|">|};
    add_html_escaped_sub buf s ~pos ~len;
    Buffer.add_string buf "</span>")
;;

let normalize_lang raw =
  match String.lowercase (String.strip raw) with
  | "ml" | "mli" | "ocaml" -> Some "ocaml"
  | "lean" | "lean4" -> Some "lean"
  | "nix" -> Some "nix"
  | "py" | "python" | "python3" -> Some "python"
  | "sh" | "bash" | "shell" | "zsh" | "console" -> Some "bash"
  | "json" | "jsonl" | "jsonc" -> Some "json"
  | "yaml" | "yml" -> Some "yaml"
  | "toml" -> Some "toml"
  | "tex" -> Some "tex"
  | "rs" | "rust" -> Some "rust"
  | "sql" | "sqlite" | "duckdb" -> Some "sql"
  | "dune" | "sexp" | "lisp" | "scheme" -> Some "sexp"
  | "diff" | "patch" -> Some "diff"
  | "html" | "xml" | "svg" | "mathml" -> Some "html"
  | "css" -> Some "css"
  | "md" | "markdown" -> Some "markdown"
  | "c" | "h" | "cpp" | "c++" | "cc" | "js" | "javascript" | "ts" | "typescript" ->
    Some "c"
  | _ -> None
;;

let language_of_path path =
  let base = Filename.basename path |> String.lowercase in
  if String.equal base "dune" || String.equal base "dune-project"
  then Some "sexp"
  else (
    match String.rsplit2 base ~on:'.' with
    | Some (_, ext) -> normalize_lang ext
    | None -> None)
;;

let is_alpha = function
  | 'a' .. 'z' | 'A' .. 'Z' -> true
  | _ -> false
;;

let is_upper = function
  | 'A' .. 'Z' -> true
  | _ -> false
;;

let is_digit = function
  | '0' .. '9' -> true
  | _ -> false
;;

let is_hex = function
  | '0' .. '9' | 'a' .. 'f' | 'A' .. 'F' -> true
  | _ -> false
;;

let is_ident_start = function
  | 'a' .. 'z' | 'A' .. 'Z' | '_' -> true
  | _ -> false
;;

let is_ident_cont = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '\'' -> true
  | _ -> false
;;

let is_simple_ident_cont = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> true
  | _ -> false
;;

let is_ws = function
  | ' ' | '\t' -> true
  | _ -> false
;;

let scan_line_comment s ~pos ~len =
  let i = ref pos in
  while !i < len && not (Char.equal s.[!i] '\n') do
    incr i
  done;
  !i
;;

let scan_c_block_comment ~nested s ~pos ~len =
  let i = ref (pos + 2) in
  let depth = ref 1 in
  while !i < len && !depth > 0 do
    if nested && !i + 1 < len && Char.equal s.[!i] '/' && Char.equal s.[!i + 1] '*'
    then (
      incr depth;
      i := !i + 2)
    else if !i + 1 < len && Char.equal s.[!i] '*' && Char.equal s.[!i + 1] '/'
    then (
      decr depth;
      i := !i + 2)
    else incr i
  done;
  !i
;;

let scan_quoted ~quote ~allow_escape ~multiline s ~pos ~len =
  let i = ref (pos + 1) in
  let done_ = ref false in
  while !i < len && not !done_ do
    let c = s.[!i] in
    if allow_escape && Char.equal c '\\'
    then i := Int.min len (!i + 2)
    else if Char.equal c quote
    then (
      incr i;
      done_ := true)
    else if (not multiline) && Char.equal c '\n'
    then done_ := true
    else incr i
  done;
  !i
;;

let scan_number s ~pos ~len =
  let i = ref pos in
  if
    !i + 1 < len
    && Char.equal s.[!i] '0'
    &&
    match s.[!i + 1] with
    | 'x' | 'X' | 'b' | 'B' | 'o' | 'O' -> true
    | _ -> false
  then (
    i := !i + 2;
    while !i < len && (is_hex s.[!i] || Char.equal s.[!i] '_') do
      incr i
    done)
  else (
    while !i < len && (is_digit s.[!i] || Char.equal s.[!i] '_') do
      incr i
    done;
    if !i + 1 < len && Char.equal s.[!i] '.' && is_digit s.[!i + 1]
    then (
      incr i;
      while !i < len && (is_digit s.[!i] || Char.equal s.[!i] '_') do
        incr i
      done);
    if !i < len && (Char.equal s.[!i] 'e' || Char.equal s.[!i] 'E')
    then (
      let exp_start = !i in
      incr i;
      if !i < len && (Char.equal s.[!i] '+' || Char.equal s.[!i] '-') then incr i;
      if !i < len && is_digit s.[!i]
      then
        while !i < len && (is_digit s.[!i] || Char.equal s.[!i] '_') do
          incr i
        done
      else i := exp_start));
  !i
;;

let make_kw_set list = String.Hash_set.of_list list

let ocaml_kws =
  make_kw_set
    [ "and"
    ; "as"
    ; "assert"
    ; "begin"
    ; "class"
    ; "constraint"
    ; "do"
    ; "done"
    ; "downto"
    ; "else"
    ; "end"
    ; "exception"
    ; "external"
    ; "for"
    ; "fun"
    ; "function"
    ; "functor"
    ; "if"
    ; "in"
    ; "include"
    ; "inherit"
    ; "initializer"
    ; "lazy"
    ; "let"
    ; "match"
    ; "method"
    ; "module"
    ; "mutable"
    ; "new"
    ; "nonrec"
    ; "object"
    ; "of"
    ; "open"
    ; "or"
    ; "private"
    ; "rec"
    ; "sig"
    ; "struct"
    ; "then"
    ; "to"
    ; "try"
    ; "type"
    ; "val"
    ; "virtual"
    ; "when"
    ; "while"
    ; "with"
    ]
;;

let ocaml_bools = make_kw_set [ "true"; "false" ]

let highlight_ocaml buf s =
  let len = String.length s in
  let i = ref 0 in
  while !i < len do
    let c = s.[!i] in
    if !i + 1 < len && Char.equal c '(' && Char.equal s.[!i + 1] '*'
    then (
      let start = !i in
      i := !i + 2;
      let depth = ref 1 in
      while !i < len && !depth > 0 do
        if !i + 1 < len && Char.equal s.[!i] '(' && Char.equal s.[!i + 1] '*'
        then (
          incr depth;
          i := !i + 2)
        else if !i + 1 < len && Char.equal s.[!i] '*' && Char.equal s.[!i + 1] ')'
        then (
          decr depth;
          i := !i + 2)
        else incr i
      done;
      emit_span buf "hl-com" s ~pos:start ~len:(!i - start))
    else if Char.equal c '"'
    then (
      let start = !i in
      let stop =
        scan_quoted ~quote:'"' ~allow_escape:true ~multiline:true s ~pos:start ~len
      in
      emit_span buf "hl-str" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '\''
    then (
      let start = !i in
      if !i + 2 < len && Char.equal s.[!i + 1] '\\'
      then (
        let j = ref (!i + 2) in
        while !j < len && !j < start + 6 && not (Char.equal s.[!j] '\'') do
          incr j
        done;
        if !j < len && Char.equal s.[!j] '\''
        then (
          i := !j + 1;
          emit_span buf "hl-str" s ~pos:start ~len:(!i - start))
        else (
          Buffer.add_string buf "&#39;";
          incr i))
      else if
        !i + 2 < len && Char.equal s.[!i + 2] '\'' && not (Char.equal s.[!i + 1] '\n')
      then (
        i := !i + 3;
        emit_span buf "hl-str" s ~pos:start ~len:3)
      else if !i + 1 < len && is_alpha s.[!i + 1]
      then (
        let j = ref (!i + 1) in
        while !j < len && is_simple_ident_cont s.[!j] do
          incr j
        done;
        emit_span buf "hl-ty" s ~pos:start ~len:(!j - start);
        i := !j)
      else (
        Buffer.add_string buf "&#39;";
        incr i))
    else if Char.equal c '[' && !i + 1 < len && Char.equal s.[!i + 1] '@'
    then (
      let start = !i in
      let j = ref (!i + 2) in
      let depth = ref 1 in
      while !j < len && !depth > 0 do
        if Char.equal s.[!j] '['
        then incr depth
        else if Char.equal s.[!j] ']'
        then decr depth;
        incr j
      done;
      emit_span buf "hl-attr" s ~pos:start ~len:(!j - start);
      i := !j)
    else if Char.equal c '`' && !i + 1 < len && is_alpha s.[!i + 1]
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && is_simple_ident_cont s.[!j] do
        incr j
      done;
      emit_span buf "hl-ty" s ~pos:start ~len:(!j - start);
      i := !j)
    else if is_digit c
    then (
      let start = !i in
      let stop = scan_number s ~pos:start ~len in
      emit_span buf "hl-num" s ~pos:start ~len:(stop - start);
      i := stop)
    else if is_ident_start c
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && is_ident_cont s.[!j] do
        incr j
      done;
      let tok = String.sub s ~pos:start ~len:(!j - start) in
      if Hash_set.mem ocaml_kws tok
      then emit_span buf "hl-kw" s ~pos:start ~len:(!j - start)
      else if Hash_set.mem ocaml_bools tok
      then emit_span buf "hl-num" s ~pos:start ~len:(!j - start)
      else if is_upper tok.[0]
      then emit_span buf "hl-ty" s ~pos:start ~len:(!j - start)
      else add_html_escaped_sub buf s ~pos:start ~len:(!j - start);
      i := !j)
    else (
      add_html_escaped_sub buf s ~pos:!i ~len:1;
      incr i)
  done
;;

let lean_kws =
  make_kw_set
    [ "theorem"
    ; "lemma"
    ; "def"
    ; "abbrev"
    ; "structure"
    ; "inductive"
    ; "class"
    ; "instance"
    ; "where"
    ; "match"
    ; "with"
    ; "by"
    ; "have"
    ; "let"
    ; "in"
    ; "fun"
    ; "if"
    ; "then"
    ; "else"
    ; "do"
    ; "return"
    ; "for"
    ; "namespace"
    ; "end"
    ; "section"
    ; "open"
    ; "import"
    ; "variable"
    ; "universe"
    ; "axiom"
    ; "opaque"
    ; "private"
    ; "protected"
    ; "noncomputable"
    ; "partial"
    ; "deriving"
    ; "example"
    ; "forall"
    ; "exists"
    ; "simp"
    ; "rw"
    ; "exact"
    ; "omega"
    ; "intro"
    ; "intros"
    ; "apply"
    ; "cases"
    ; "rcases"
    ; "induction"
    ; "constructor"
    ; "refine"
    ; "calc"
    ; "rfl"
    ; "decide"
    ; "linarith"
    ; "ring"
    ; "aesop"
    ; "try"
    ; "repeat"
    ; "all_goals"
    ; "mutual"
    ; "extends"
    ; "attribute"
    ; "macro"
    ; "syntax"
    ; "elab"
    ; "sorry"
    ; "admit"
    ]
;;

let lean_tys =
  make_kw_set
    [ "Prop"
    ; "Type"
    ; "Sort"
    ; "Nat"
    ; "Int"
    ; "Bool"
    ; "String"
    ; "List"
    ; "Option"
    ; "Array"
    ; "Float"
    ; "UInt8"
    ; "UInt16"
    ; "UInt32"
    ; "UInt64"
    ; "USize"
    ; "Unit"
    ; "IO"
    ; "Except"
    ; "Sum"
    ; "Prod"
    ; "Fin"
    ]
;;

let lean_bools = make_kw_set [ "true"; "false" ]

let highlight_lean buf s =
  let len = String.length s in
  let i = ref 0 in
  while !i < len do
    let c = s.[!i] in
    if !i + 1 < len && Char.equal c '-' && Char.equal s.[!i + 1] '-'
    then (
      let start = !i in
      let stop = scan_line_comment s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if !i + 1 < len && Char.equal c '/' && Char.equal s.[!i + 1] '-'
    then (
      let start = !i in
      i := !i + 2;
      let depth = ref 1 in
      while !i < len && !depth > 0 do
        if !i + 1 < len && Char.equal s.[!i] '/' && Char.equal s.[!i + 1] '-'
        then (
          incr depth;
          i := !i + 2)
        else if !i + 1 < len && Char.equal s.[!i] '-' && Char.equal s.[!i + 1] '/'
        then (
          decr depth;
          i := !i + 2)
        else incr i
      done;
      emit_span buf "hl-com" s ~pos:start ~len:(!i - start))
    else if Char.equal c '"'
    then (
      let start = !i in
      let stop =
        scan_quoted ~quote:'"' ~allow_escape:true ~multiline:true s ~pos:start ~len
      in
      emit_span buf "hl-str" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '@' && !i + 1 < len && Char.equal s.[!i + 1] '['
    then (
      let start = !i in
      let j = ref (!i + 2) in
      let depth = ref 1 in
      while !j < len && !depth > 0 do
        if Char.equal s.[!j] '['
        then incr depth
        else if Char.equal s.[!j] ']'
        then decr depth;
        incr j
      done;
      emit_span buf "hl-attr" s ~pos:start ~len:(!j - start);
      i := !j)
    else if is_digit c
    then (
      let start = !i in
      let stop = scan_number s ~pos:start ~len in
      emit_span buf "hl-num" s ~pos:start ~len:(stop - start);
      i := stop)
    else if is_ident_start c
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && is_ident_cont s.[!j] do
        incr j
      done;
      let tok = String.sub s ~pos:start ~len:(!j - start) in
      if Hash_set.mem lean_kws tok
      then emit_span buf "hl-kw" s ~pos:start ~len:(!j - start)
      else if Hash_set.mem lean_bools tok
      then emit_span buf "hl-num" s ~pos:start ~len:(!j - start)
      else if Hash_set.mem lean_tys tok
      then emit_span buf "hl-ty" s ~pos:start ~len:(!j - start)
      else add_html_escaped_sub buf s ~pos:start ~len:(!j - start);
      i := !j)
    else (
      add_html_escaped_sub buf s ~pos:!i ~len:1;
      incr i)
  done
;;

let nix_kws =
  make_kw_set
    [ "let"
    ; "in"
    ; "with"
    ; "rec"
    ; "inherit"
    ; "if"
    ; "then"
    ; "else"
    ; "assert"
    ; "or"
    ; "import"
    ; "builtins"
    ]
;;

let nix_lits = make_kw_set [ "true"; "false"; "null" ]

let is_nix_path_char = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '.' | '_' | '-' | '+' | '/' -> true
  | _ -> false
;;

let highlight_nix_quoted buf s ~start ~len ~multiline =
  let i = ref (start + if multiline then 2 else 1) in
  let seg_start = ref start in
  let flush_str stop =
    emit_span buf "hl-str" s ~pos:!seg_start ~len:(stop - !seg_start)
  in
  let done_ = ref false in
  while !i < len && not !done_ do
    if multiline
    then
      if
        !i + 2 < len
        && Char.equal s.[!i] '\''
        && Char.equal s.[!i + 1] '\''
        && (Char.equal s.[!i + 2] '\'' || Char.equal s.[!i + 2] '$')
      then i := !i + 3
      else if !i + 1 < len && Char.equal s.[!i] '\'' && Char.equal s.[!i + 1] '\''
      then (
        i := !i + 2;
        flush_str !i;
        done_ := true)
      else if !i + 1 < len && Char.equal s.[!i] '$' && Char.equal s.[!i + 1] '{'
      then (
        flush_str !i;
        emit_span buf "hl-attr" s ~pos:!i ~len:2;
        i := !i + 2;
        seg_start := !i)
      else incr i
    else (
      let c = s.[!i] in
      if Char.equal c '\\'
      then i := Int.min len (!i + 2)
      else if Char.equal c '"'
      then (
        incr i;
        flush_str !i;
        done_ := true)
      else if Char.equal c '\n'
      then (
        flush_str !i;
        done_ := true)
      else if !i + 1 < len && Char.equal c '$' && Char.equal s.[!i + 1] '{'
      then (
        flush_str !i;
        emit_span buf "hl-attr" s ~pos:!i ~len:2;
        i := !i + 2;
        seg_start := !i)
      else incr i)
  done;
  if not !done_ then flush_str !i;
  !i
;;

let highlight_nix buf s =
  let len = String.length s in
  let i = ref 0 in
  while !i < len do
    let c = s.[!i] in
    if Char.equal c '#'
    then (
      let start = !i in
      let stop = scan_line_comment s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if !i + 1 < len && Char.equal c '/' && Char.equal s.[!i + 1] '*'
    then (
      let start = !i in
      let stop = scan_c_block_comment ~nested:false s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if !i + 1 < len && Char.equal c '\'' && Char.equal s.[!i + 1] '\''
    then i := highlight_nix_quoted buf s ~start:!i ~len ~multiline:true
    else if Char.equal c '"'
    then i := highlight_nix_quoted buf s ~start:!i ~len ~multiline:false
    else if
      (Char.equal c '.'
       && ((!i + 1 < len && Char.equal s.[!i + 1] '/')
           || (!i + 2 < len && Char.equal s.[!i + 1] '.' && Char.equal s.[!i + 2] '/')))
      || (Char.equal c '/'
          && !i + 1 < len
          && is_nix_path_char s.[!i + 1]
          && !i > 0
          && (is_ws s.[!i - 1]
              || Char.equal s.[!i - 1] '\n'
              || Char.equal s.[!i - 1] '('
              || Char.equal s.[!i - 1] '['
              || Char.equal s.[!i - 1] '='))
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && is_nix_path_char s.[!j] do
        incr j
      done;
      emit_span buf "hl-str" s ~pos:start ~len:(!j - start);
      i := !j)
    else if is_digit c
    then (
      let start = !i in
      let stop = scan_number s ~pos:start ~len in
      emit_span buf "hl-num" s ~pos:start ~len:(stop - start);
      i := stop)
    else if is_ident_start c
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && (is_ident_cont s.[!j] || Char.equal s.[!j] '-') do
        incr j
      done;
      let tok = String.sub s ~pos:start ~len:(!j - start) in
      if Hash_set.mem nix_kws tok
      then emit_span buf "hl-kw" s ~pos:start ~len:(!j - start)
      else if Hash_set.mem nix_lits tok
      then emit_span buf "hl-num" s ~pos:start ~len:(!j - start)
      else add_html_escaped_sub buf s ~pos:start ~len:(!j - start);
      i := !j)
    else (
      add_html_escaped_sub buf s ~pos:!i ~len:1;
      incr i)
  done
;;

let python_kws =
  make_kw_set
    [ "and"
    ; "as"
    ; "assert"
    ; "async"
    ; "await"
    ; "break"
    ; "case"
    ; "class"
    ; "continue"
    ; "def"
    ; "del"
    ; "elif"
    ; "else"
    ; "except"
    ; "finally"
    ; "for"
    ; "from"
    ; "global"
    ; "if"
    ; "import"
    ; "in"
    ; "is"
    ; "lambda"
    ; "match"
    ; "nonlocal"
    ; "not"
    ; "or"
    ; "pass"
    ; "raise"
    ; "return"
    ; "try"
    ; "while"
    ; "with"
    ; "yield"
    ]
;;

let python_lits = make_kw_set [ "True"; "False"; "None" ]

let python_tys =
  make_kw_set
    [ "int"
    ; "float"
    ; "str"
    ; "bool"
    ; "list"
    ; "dict"
    ; "set"
    ; "tuple"
    ; "bytes"
    ; "object"
    ; "Exception"
    ; "ValueError"
    ; "TypeError"
    ; "RuntimeError"
    ; "Path"
    ; "Optional"
    ; "Any"
    ; "Sequence"
    ; "Mapping"
    ; "Self"
    ]
;;

let is_py_str_prefix = function
  | 'r' | 'R' | 'f' | 'F' | 'b' | 'B' | 'u' | 'U' -> true
  | _ -> false
;;

let scan_py_string s ~start ~quote_pos ~len =
  let q = s.[quote_pos] in
  if
    quote_pos + 2 < len
    && Char.equal s.[quote_pos + 1] q
    && Char.equal s.[quote_pos + 2] q
  then (
    let i = ref (quote_pos + 3) in
    let done_ = ref false in
    while !i < len && not !done_ do
      if Char.equal s.[!i] '\\'
      then i := Int.min len (!i + 2)
      else if
        !i + 2 < len
        && Char.equal s.[!i] q
        && Char.equal s.[!i + 1] q
        && Char.equal s.[!i + 2] q
      then (
        i := !i + 3;
        done_ := true)
      else incr i
    done;
    !i)
  else (
    let stop =
      scan_quoted ~quote:q ~allow_escape:true ~multiline:false s ~pos:quote_pos ~len
    in
    ignore (start : int);
    stop)
;;

let highlight_python buf s =
  let len = String.length s in
  let i = ref 0 in
  while !i < len do
    let c = s.[!i] in
    if Char.equal c '#'
    then (
      let start = !i in
      let stop = scan_line_comment s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if
      is_py_str_prefix c
      && !i + 1 < len
      && (Char.equal s.[!i + 1] '"' || Char.equal s.[!i + 1] '\'')
    then (
      let start = !i in
      let stop = scan_py_string s ~start ~quote_pos:(!i + 1) ~len in
      emit_span buf "hl-str" s ~pos:start ~len:(stop - start);
      i := stop)
    else if
      is_py_str_prefix c
      && !i + 2 < len
      && is_py_str_prefix s.[!i + 1]
      && (Char.equal s.[!i + 2] '"' || Char.equal s.[!i + 2] '\'')
    then (
      let start = !i in
      let stop = scan_py_string s ~start ~quote_pos:(!i + 2) ~len in
      emit_span buf "hl-str" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '"' || Char.equal c '\''
    then (
      let start = !i in
      let stop = scan_py_string s ~start ~quote_pos:start ~len in
      emit_span buf "hl-str" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '@'
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && (is_simple_ident_cont s.[!j] || Char.equal s.[!j] '.') do
        incr j
      done;
      emit_span buf "hl-attr" s ~pos:start ~len:(!j - start);
      i := !j)
    else if is_digit c
    then (
      let start = !i in
      let stop = scan_number s ~pos:start ~len in
      emit_span buf "hl-num" s ~pos:start ~len:(stop - start);
      i := stop)
    else if is_ident_start c
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && is_simple_ident_cont s.[!j] do
        incr j
      done;
      let tok = String.sub s ~pos:start ~len:(!j - start) in
      if Hash_set.mem python_kws tok
      then emit_span buf "hl-kw" s ~pos:start ~len:(!j - start)
      else if Hash_set.mem python_lits tok
      then emit_span buf "hl-num" s ~pos:start ~len:(!j - start)
      else if Hash_set.mem python_tys tok
      then emit_span buf "hl-ty" s ~pos:start ~len:(!j - start)
      else add_html_escaped_sub buf s ~pos:start ~len:(!j - start);
      i := !j)
    else (
      add_html_escaped_sub buf s ~pos:!i ~len:1;
      incr i)
  done
;;

let bash_kws =
  make_kw_set
    [ "if"
    ; "then"
    ; "else"
    ; "elif"
    ; "fi"
    ; "for"
    ; "do"
    ; "done"
    ; "while"
    ; "until"
    ; "case"
    ; "esac"
    ; "in"
    ; "function"
    ; "export"
    ; "local"
    ; "readonly"
    ; "exec"
    ; "eval"
    ; "return"
    ; "exit"
    ; "shift"
    ; "set"
    ; "unset"
    ; "true"
    ; "false"
    ]
;;

let scan_bash_var s ~pos ~len =
  if pos + 1 >= len
  then pos + 1
  else if Char.equal s.[pos + 1] '{'
  then (
    let j = ref (pos + 2) in
    let depth = ref 1 in
    while !j < len && !depth > 0 && not (Char.equal s.[!j] '\n') do
      if Char.equal s.[!j] '{'
      then incr depth
      else if Char.equal s.[!j] '}'
      then decr depth;
      incr j
    done;
    !j)
  else if Char.equal s.[pos + 1] '('
  then (
    let j = ref (pos + 2) in
    let depth = ref 1 in
    while !j < len && !depth > 0 && not (Char.equal s.[!j] '\n') do
      if Char.equal s.[!j] '('
      then incr depth
      else if Char.equal s.[!j] ')'
      then decr depth;
      incr j
    done;
    !j)
  else if is_simple_ident_cont s.[pos + 1]
  then (
    let j = ref (pos + 2) in
    while !j < len && is_simple_ident_cont s.[!j] do
      incr j
    done;
    !j)
  else if
    match s.[pos + 1] with
    | '@' | '*' | '?' | '#' | '$' | '!' | '-' -> true
    | _ -> false
  then pos + 2
  else pos + 1
;;

let highlight_bash_dquote buf s ~start ~len =
  let i = ref (start + 1) in
  let seg_start = ref start in
  let flush stop = emit_span buf "hl-str" s ~pos:!seg_start ~len:(stop - !seg_start) in
  let done_ = ref false in
  while !i < len && not !done_ do
    let c = s.[!i] in
    if Char.equal c '\\'
    then i := Int.min len (!i + 2)
    else if Char.equal c '"'
    then (
      incr i;
      flush !i;
      done_ := true)
    else if
      Char.equal c '$'
      && !i + 1 < len
      && (Char.equal s.[!i + 1] '{'
          || is_simple_ident_cont s.[!i + 1]
          || Char.equal s.[!i + 1] '@'
          || Char.equal s.[!i + 1] '*'
          || Char.equal s.[!i + 1] '?'
          || Char.equal s.[!i + 1] '#')
    then (
      flush !i;
      let stop = scan_bash_var s ~pos:!i ~len in
      emit_span buf "hl-attr" s ~pos:!i ~len:(stop - !i);
      i := stop;
      seg_start := !i)
    else incr i
  done;
  if not !done_ then flush !i;
  !i
;;

let highlight_bash buf s =
  let len = String.length s in
  let i = ref 0 in
  while !i < len do
    let c = s.[!i] in
    if
      Char.equal c '#'
      && (!i = 0
          || is_ws s.[!i - 1]
          || Char.equal s.[!i - 1] '\n'
          || Char.equal s.[!i - 1] ';')
    then (
      let start = !i in
      let stop = scan_line_comment s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '\''
    then (
      let start = !i in
      let stop =
        scan_quoted ~quote:'\'' ~allow_escape:false ~multiline:true s ~pos:start ~len
      in
      emit_span buf "hl-str" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '"'
    then i := highlight_bash_dquote buf s ~start:!i ~len
    else if Char.equal c '$'
    then (
      let start = !i in
      let stop = scan_bash_var s ~pos:start ~len in
      if stop > start + 1
      then emit_span buf "hl-attr" s ~pos:start ~len:(stop - start)
      else Buffer.add_char buf '$';
      i := stop)
    else if
      Char.equal c '-'
      && !i + 1 < len
      && (is_alpha s.[!i + 1] || Char.equal s.[!i + 1] '-')
      && (!i = 0 || is_ws s.[!i - 1])
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && (is_simple_ident_cont s.[!j] || Char.equal s.[!j] '-') do
        incr j
      done;
      emit_span buf "hl-fn" s ~pos:start ~len:(!j - start);
      i := !j)
    else if is_digit c && (!i = 0 || not (is_simple_ident_cont s.[!i - 1]))
    then (
      let start = !i in
      let stop = scan_number s ~pos:start ~len in
      emit_span buf "hl-num" s ~pos:start ~len:(stop - start);
      i := stop)
    else if is_ident_start c
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && is_simple_ident_cont s.[!j] do
        incr j
      done;
      let tok = String.sub s ~pos:start ~len:(!j - start) in
      let preceded_by_boundary =
        start = 0
        || is_ws s.[start - 1]
        || Char.equal s.[start - 1] '\n'
        || Char.equal s.[start - 1] ';'
        || Char.equal s.[start - 1] '('
      in
      let followed_by_boundary =
        !j >= len
        || is_ws s.[!j]
        || Char.equal s.[!j] '\n'
        || Char.equal s.[!j] ';'
        || Char.equal s.[!j] ')'
      in
      if preceded_by_boundary && followed_by_boundary && Hash_set.mem bash_kws tok
      then emit_span buf "hl-kw" s ~pos:start ~len:(!j - start)
      else add_html_escaped_sub buf s ~pos:start ~len:(!j - start);
      i := !j)
    else (
      add_html_escaped_sub buf s ~pos:!i ~len:1;
      incr i)
  done
;;

let highlight_json buf s =
  let len = String.length s in
  let i = ref 0 in
  while !i < len do
    let c = s.[!i] in
    if !i + 1 < len && Char.equal c '/' && Char.equal s.[!i + 1] '/'
    then (
      let start = !i in
      let stop = scan_line_comment s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if !i + 1 < len && Char.equal c '/' && Char.equal s.[!i + 1] '*'
    then (
      let start = !i in
      let stop = scan_c_block_comment ~nested:false s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '"'
    then (
      let start = !i in
      let stop =
        scan_quoted ~quote:'"' ~allow_escape:true ~multiline:false s ~pos:start ~len
      in
      let j = ref stop in
      while
        !j < len && (is_ws s.[!j] || Char.equal s.[!j] '\n' || Char.equal s.[!j] '\r')
      do
        incr j
      done;
      let cls = if !j < len && Char.equal s.[!j] ':' then "hl-fn" else "hl-str" in
      emit_span buf cls s ~pos:start ~len:(stop - start);
      i := stop)
    else if (Char.equal c '-' && !i + 1 < len && is_digit s.[!i + 1]) || is_digit c
    then (
      let start = !i in
      let num_start = if Char.equal c '-' then !i + 1 else !i in
      let stop = scan_number s ~pos:num_start ~len in
      emit_span buf "hl-num" s ~pos:start ~len:(stop - start);
      i := stop)
    else if is_alpha c
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && is_alpha s.[!j] do
        incr j
      done;
      let tok = String.sub s ~pos:start ~len:(!j - start) in
      if String.equal tok "true" || String.equal tok "false" || String.equal tok "null"
      then emit_span buf "hl-num" s ~pos:start ~len:(!j - start)
      else add_html_escaped_sub buf s ~pos:start ~len:(!j - start);
      i := !j)
    else (
      add_html_escaped_sub buf s ~pos:!i ~len:1;
      incr i)
  done
;;

let yaml_lits = make_kw_set [ "true"; "false"; "null"; "True"; "False"; "None"; "~" ]

let is_yaml_num s =
  let len = String.length s in
  if len = 0
  then false
  else (
    let i = ref (if Char.equal s.[0] '-' || Char.equal s.[0] '+' then 1 else 0) in
    if !i >= len || not (is_digit s.[!i])
    then false
    else (
      while
        !i < len && (is_digit s.[!i] || Char.equal s.[!i] '_' || Char.equal s.[!i] '.')
      do
        incr i
      done;
      !i = len))
;;

let highlight_yaml_value buf line ~pos ~len =
  let i = ref pos in
  while !i < len do
    let c = line.[!i] in
    if Char.equal c '#' && (!i = pos || is_ws line.[!i - 1])
    then (
      emit_span buf "hl-com" line ~pos:!i ~len:(len - !i);
      i := len)
    else if Char.equal c '"' || Char.equal c '\''
    then (
      let start = !i in
      let stop =
        scan_quoted
          ~quote:c
          ~allow_escape:(Char.equal c '"')
          ~multiline:false
          line
          ~pos:start
          ~len
      in
      emit_span buf "hl-str" line ~pos:start ~len:(stop - start);
      i := stop)
    else if
      (Char.equal c '&' || Char.equal c '*')
      && !i + 1 < len
      && is_simple_ident_cont line.[!i + 1]
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && (is_simple_ident_cont line.[!j] || Char.equal line.[!j] '-') do
        incr j
      done;
      emit_span buf "hl-attr" line ~pos:start ~len:(!j - start);
      i := !j)
    else if
      (not (is_ws c))
      && not
           (Char.equal c '['
            || Char.equal c ']'
            || Char.equal c '{'
            || Char.equal c '}'
            || Char.equal c ',')
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while
        !j < len
        && (not (is_ws line.[!j]))
        && (not (Char.equal line.[!j] ','))
        && (not (Char.equal line.[!j] ']'))
        && (not (Char.equal line.[!j] '}'))
        && not (Char.equal line.[!j] '#')
      do
        incr j
      done;
      let tok = String.sub line ~pos:start ~len:(!j - start) in
      if Hash_set.mem yaml_lits tok || is_yaml_num tok
      then emit_span buf "hl-num" line ~pos:start ~len:(!j - start)
      else add_html_escaped_sub buf line ~pos:start ~len:(!j - start);
      i := !j)
    else (
      add_html_escaped_sub buf line ~pos:!i ~len:1;
      incr i)
  done
;;

let find_yaml_colon line ~from ~len =
  let i = ref from in
  let in_sq = ref false in
  let in_dq = ref false in
  let found = ref None in
  while !i < len && Option.is_none !found do
    let c = line.[!i] in
    if Char.equal c '\\' && !in_dq
    then i := Int.min len (!i + 2)
    else if Char.equal c '\'' && not !in_dq
    then (
      in_sq := not !in_sq;
      incr i)
    else if Char.equal c '"' && not !in_sq
    then (
      in_dq := not !in_dq;
      incr i)
    else if
      (not !in_sq)
      && (not !in_dq)
      && Char.equal c '#'
      && (!i = from || is_ws line.[!i - 1])
    then i := len
    else if
      (not !in_sq)
      && (not !in_dq)
      && Char.equal c ':'
      && (!i + 1 = len || is_ws line.[!i + 1])
    then found := Some !i
    else incr i
  done;
  !found
;;

let highlight_yaml buf s =
  let lines = String.split s ~on:'\n' in
  let last = List.length lines - 1 in
  List.iteri lines ~f:(fun idx line ->
    let len = String.length line in
    let trimmed = String.strip line in
    if String.equal trimmed "---" || String.equal trimmed "..."
    then emit_span buf "hl-hdr" line ~pos:0 ~len
    else (
      let indent = ref 0 in
      while !indent < len && is_ws line.[!indent] do
        incr indent
      done;
      if !indent < len && Char.equal line.[!indent] '#'
      then (
        add_html_escaped_sub buf line ~pos:0 ~len:!indent;
        emit_span buf "hl-com" line ~pos:!indent ~len:(len - !indent))
      else (
        let key_start =
          if
            !indent + 1 < len && Char.equal line.[!indent] '-' && is_ws line.[!indent + 1]
          then (
            let p = ref (!indent + 2) in
            while !p < len && is_ws line.[!p] do
              incr p
            done;
            !p)
          else !indent
        in
        add_html_escaped_sub buf line ~pos:0 ~len:key_start;
        match find_yaml_colon line ~from:key_start ~len with
        | Some colon_pos when colon_pos > key_start ->
          emit_span buf "hl-fn" line ~pos:key_start ~len:(colon_pos - key_start);
          Buffer.add_char buf ':';
          highlight_yaml_value buf line ~pos:(colon_pos + 1) ~len
        | _ -> highlight_yaml_value buf line ~pos:key_start ~len));
    if idx < last then Buffer.add_char buf '\n')
;;

let highlight_toml buf s =
  let len = String.length s in
  let i = ref 0 in
  let at_line_start = ref true in
  while !i < len do
    let c = s.[!i] in
    if Char.equal c '\n'
    then (
      Buffer.add_char buf '\n';
      at_line_start := true;
      incr i)
    else if is_ws c
    then (
      Buffer.add_char buf c;
      incr i)
    else if Char.equal c '#'
    then (
      let start = !i in
      let stop = scan_line_comment s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if !at_line_start && Char.equal c '['
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && (not (Char.equal s.[!j] '\n')) && not (Char.equal s.[!j] '#') do
        incr j
      done;
      let stop = ref !j in
      while !stop > start && is_ws s.[!stop - 1] do
        decr stop
      done;
      emit_span buf "hl-attr" s ~pos:start ~len:(!stop - start);
      i := !stop;
      at_line_start := false)
    else if
      !i + 2 < len
      && (Char.equal c '"' || Char.equal c '\'')
      && Char.equal s.[!i + 1] c
      && Char.equal s.[!i + 2] c
    then (
      at_line_start := false;
      let start = !i in
      let stop = scan_py_string s ~start ~quote_pos:start ~len in
      emit_span buf "hl-str" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '"' || Char.equal c '\''
    then (
      at_line_start := false;
      let start = !i in
      let stop =
        scan_quoted
          ~quote:c
          ~allow_escape:(Char.equal c '"')
          ~multiline:false
          s
          ~pos:start
          ~len
      in
      let j = ref stop in
      while !j < len && is_ws s.[!j] do
        incr j
      done;
      let cls = if !j < len && Char.equal s.[!j] '=' then "hl-fn" else "hl-str" in
      emit_span buf cls s ~pos:start ~len:(stop - start);
      i := stop)
    else if !at_line_start && (is_ident_start c || Char.equal c '-')
    then (
      at_line_start := false;
      let start = !i in
      let j = ref (!i + 1) in
      while
        !j < len
        && (is_simple_ident_cont s.[!j] || Char.equal s.[!j] '-' || Char.equal s.[!j] '.')
      do
        incr j
      done;
      let k = ref !j in
      while !k < len && is_ws s.[!k] do
        incr k
      done;
      if !k < len && Char.equal s.[!k] '='
      then emit_span buf "hl-fn" s ~pos:start ~len:(!j - start)
      else add_html_escaped_sub buf s ~pos:start ~len:(!j - start);
      i := !j)
    else if is_digit c || (Char.equal c '-' && !i + 1 < len && is_digit s.[!i + 1])
    then (
      at_line_start := false;
      let start = !i in
      let j = ref (!i + 1) in
      while
        !j < len
        && (is_digit s.[!j]
            || Char.equal s.[!j] '.'
            || Char.equal s.[!j] '_'
            || Char.equal s.[!j] '-'
            || Char.equal s.[!j] ':'
            || Char.equal s.[!j] 'T'
            || Char.equal s.[!j] 'Z'
            || Char.equal s.[!j] 'e'
            || Char.equal s.[!j] 'E'
            || Char.equal s.[!j] '+')
      do
        incr j
      done;
      emit_span buf "hl-num" s ~pos:start ~len:(!j - start);
      i := !j)
    else if is_alpha c
    then (
      at_line_start := false;
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && is_alpha s.[!j] do
        incr j
      done;
      let tok = String.sub s ~pos:start ~len:(!j - start) in
      if String.equal tok "true" || String.equal tok "false"
      then emit_span buf "hl-num" s ~pos:start ~len:(!j - start)
      else add_html_escaped_sub buf s ~pos:start ~len:(!j - start);
      i := !j)
    else (
      at_line_start := false;
      add_html_escaped_sub buf s ~pos:!i ~len:1;
      incr i)
  done
;;

let tex_struct_kws =
  make_kw_set
    [ "\\begin"
    ; "\\end"
    ; "\\documentclass"
    ; "\\usepackage"
    ; "\\section"
    ; "\\subsection"
    ; "\\subsubsection"
    ; "\\paragraph"
    ; "\\title"
    ; "\\author"
    ; "\\date"
    ; "\\maketitle"
    ; "\\newcommand"
    ; "\\renewcommand"
    ; "\\newtheorem"
    ; "\\label"
    ; "\\ref"
    ; "\\eqref"
    ; "\\cite"
    ; "\\input"
    ; "\\include"
    ; "\\item"
    ; "\\caption"
    ]
;;

let highlight_tex buf s =
  let len = String.length s in
  let i = ref 0 in
  while !i < len do
    let c = s.[!i] in
    if Char.equal c '%'
    then (
      let start = !i in
      let stop = scan_line_comment s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '\\'
    then (
      let start = !i in
      if !i + 1 < len && is_alpha s.[!i + 1]
      then (
        let j = ref (!i + 1) in
        while !j < len && (is_alpha s.[!j] || Char.equal s.[!j] '*') do
          incr j
        done;
        let cmd = String.sub s ~pos:start ~len:(!j - start) in
        let cls = if Hash_set.mem tex_struct_kws cmd then "hl-kw" else "hl-fn" in
        emit_span buf cls s ~pos:start ~len:(!j - start);
        i := !j)
      else if !i + 1 < len
      then (
        emit_span buf "hl-fn" s ~pos:start ~len:2;
        i := !i + 2)
      else (
        Buffer.add_char buf '\\';
        incr i))
    else if Char.equal c '$'
    then (
      let start = !i in
      let stop = if !i + 1 < len && Char.equal s.[!i + 1] '$' then !i + 2 else !i + 1 in
      emit_span buf "hl-attr" s ~pos:start ~len:(stop - start);
      i := stop)
    else (
      add_html_escaped_sub buf s ~pos:!i ~len:1;
      incr i)
  done
;;

let rust_kws =
  make_kw_set
    [ "as"
    ; "async"
    ; "await"
    ; "break"
    ; "const"
    ; "continue"
    ; "crate"
    ; "dyn"
    ; "else"
    ; "enum"
    ; "extern"
    ; "fn"
    ; "for"
    ; "if"
    ; "impl"
    ; "in"
    ; "let"
    ; "loop"
    ; "match"
    ; "mod"
    ; "move"
    ; "mut"
    ; "pub"
    ; "ref"
    ; "return"
    ; "self"
    ; "Self"
    ; "static"
    ; "struct"
    ; "super"
    ; "trait"
    ; "type"
    ; "unsafe"
    ; "use"
    ; "where"
    ; "while"
    ]
;;

let rust_lits = make_kw_set [ "true"; "false" ]

let rust_tys =
  make_kw_set
    [ "u8"
    ; "u16"
    ; "u32"
    ; "u64"
    ; "u128"
    ; "usize"
    ; "i8"
    ; "i16"
    ; "i32"
    ; "i64"
    ; "i128"
    ; "isize"
    ; "f32"
    ; "f64"
    ; "bool"
    ; "char"
    ; "str"
    ; "Option"
    ; "Result"
    ; "Vec"
    ; "String"
    ; "Box"
    ]
;;

let highlight_rust buf s =
  let len = String.length s in
  let i = ref 0 in
  while !i < len do
    let c = s.[!i] in
    if !i + 1 < len && Char.equal c '/' && Char.equal s.[!i + 1] '/'
    then (
      let start = !i in
      let stop = scan_line_comment s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if !i + 1 < len && Char.equal c '/' && Char.equal s.[!i + 1] '*'
    then (
      let start = !i in
      let stop = scan_c_block_comment ~nested:true s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '"'
    then (
      let start = !i in
      let stop =
        scan_quoted ~quote:'"' ~allow_escape:true ~multiline:true s ~pos:start ~len
      in
      emit_span buf "hl-str" s ~pos:start ~len:(stop - start);
      i := stop)
    else if
      Char.equal c '#'
      && ((!i + 1 < len && Char.equal s.[!i + 1] '[')
          || (!i + 2 < len && Char.equal s.[!i + 1] '!' && Char.equal s.[!i + 2] '['))
    then (
      let start = !i in
      let j = ref (if Char.equal s.[!i + 1] '!' then !i + 3 else !i + 2) in
      let depth = ref 1 in
      while !j < len && !depth > 0 do
        if Char.equal s.[!j] '['
        then incr depth
        else if Char.equal s.[!j] ']'
        then decr depth;
        incr j
      done;
      emit_span buf "hl-attr" s ~pos:start ~len:(!j - start);
      i := !j)
    else if Char.equal c '\''
    then (
      let start = !i in
      if !i + 2 < len && Char.equal s.[!i + 1] '\\'
      then (
        let j = ref (!i + 2) in
        while !j < len && !j < start + 6 && not (Char.equal s.[!j] '\'') do
          incr j
        done;
        if !j < len && Char.equal s.[!j] '\''
        then (
          i := !j + 1;
          emit_span buf "hl-str" s ~pos:start ~len:(!i - start))
        else (
          Buffer.add_string buf "&#39;";
          incr i))
      else if
        !i + 2 < len && Char.equal s.[!i + 2] '\'' && not (Char.equal s.[!i + 1] '\n')
      then (
        i := !i + 3;
        emit_span buf "hl-str" s ~pos:start ~len:3)
      else if !i + 1 < len && is_ident_start s.[!i + 1]
      then (
        let j = ref (!i + 1) in
        while !j < len && is_simple_ident_cont s.[!j] do
          incr j
        done;
        emit_span buf "hl-attr" s ~pos:start ~len:(!j - start);
        i := !j)
      else (
        Buffer.add_string buf "&#39;";
        incr i))
    else if is_digit c
    then (
      let start = !i in
      let stop = scan_number s ~pos:start ~len in
      emit_span buf "hl-num" s ~pos:start ~len:(stop - start);
      i := stop)
    else if is_ident_start c
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && is_simple_ident_cont s.[!j] do
        incr j
      done;
      let tok = String.sub s ~pos:start ~len:(!j - start) in
      if !j < len && Char.equal s.[!j] '!'
      then (
        emit_span buf "hl-fn" s ~pos:start ~len:(!j + 1 - start);
        i := !j + 1)
      else (
        if Hash_set.mem rust_kws tok
        then emit_span buf "hl-kw" s ~pos:start ~len:(!j - start)
        else if Hash_set.mem rust_lits tok
        then emit_span buf "hl-num" s ~pos:start ~len:(!j - start)
        else if Hash_set.mem rust_tys tok || is_upper tok.[0]
        then emit_span buf "hl-ty" s ~pos:start ~len:(!j - start)
        else add_html_escaped_sub buf s ~pos:start ~len:(!j - start);
        i := !j))
    else (
      add_html_escaped_sub buf s ~pos:!i ~len:1;
      incr i)
  done
;;

let sql_kws =
  make_kw_set
    [ "SELECT"
    ; "FROM"
    ; "WHERE"
    ; "JOIN"
    ; "LEFT"
    ; "RIGHT"
    ; "INNER"
    ; "OUTER"
    ; "ASOF"
    ; "ON"
    ; "AS"
    ; "GROUP"
    ; "BY"
    ; "ORDER"
    ; "HAVING"
    ; "LIMIT"
    ; "OFFSET"
    ; "INSERT"
    ; "INTO"
    ; "VALUES"
    ; "UPDATE"
    ; "SET"
    ; "DELETE"
    ; "CREATE"
    ; "TABLE"
    ; "VIEW"
    ; "INDEX"
    ; "TRIGGER"
    ; "DROP"
    ; "ALTER"
    ; "PRIMARY"
    ; "KEY"
    ; "FOREIGN"
    ; "REFERENCES"
    ; "NOT"
    ; "NULL"
    ; "AND"
    ; "OR"
    ; "IN"
    ; "IS"
    ; "EXISTS"
    ; "CASE"
    ; "WHEN"
    ; "THEN"
    ; "ELSE"
    ; "END"
    ; "WITH"
    ; "UNION"
    ; "ALL"
    ; "DISTINCT"
    ; "ASC"
    ; "DESC"
    ; "BEGIN"
    ; "COMMIT"
    ; "ROLLBACK"
    ; "PRAGMA"
    ; "CHECK"
    ; "DEFAULT"
    ; "UNIQUE"
    ; "BEFORE"
    ; "AFTER"
    ; "FOR"
    ; "EACH"
    ; "ROW"
    ; "RAISE"
    ; "ABORT"
    ; "REPLACE"
    ; "OVER"
    ; "PARTITION"
    ; "WINDOW"
    ; "COALESCE"
    ; "CAST"
    ]
;;

let highlight_sql buf s =
  let len = String.length s in
  let i = ref 0 in
  while !i < len do
    let c = s.[!i] in
    if !i + 1 < len && Char.equal c '-' && Char.equal s.[!i + 1] '-'
    then (
      let start = !i in
      let stop = scan_line_comment s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if !i + 1 < len && Char.equal c '/' && Char.equal s.[!i + 1] '*'
    then (
      let start = !i in
      let stop = scan_c_block_comment ~nested:false s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '\''
    then (
      let start = !i in
      let j = ref (!i + 1) in
      let done_ = ref false in
      while !j < len && not !done_ do
        if Char.equal s.[!j] '\''
        then
          if !j + 1 < len && Char.equal s.[!j + 1] '\''
          then j := !j + 2
          else (
            incr j;
            done_ := true)
        else incr j
      done;
      emit_span buf "hl-str" s ~pos:start ~len:(!j - start);
      i := !j)
    else if Char.equal c '"'
    then (
      let start = !i in
      let stop =
        scan_quoted ~quote:'"' ~allow_escape:true ~multiline:false s ~pos:start ~len
      in
      emit_span buf "hl-str" s ~pos:start ~len:(stop - start);
      i := stop)
    else if is_digit c
    then (
      let start = !i in
      let stop = scan_number s ~pos:start ~len in
      emit_span buf "hl-num" s ~pos:start ~len:(stop - start);
      i := stop)
    else if is_ident_start c
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && is_simple_ident_cont s.[!j] do
        incr j
      done;
      let tok = String.sub s ~pos:start ~len:(!j - start) |> String.uppercase in
      if Hash_set.mem sql_kws tok
      then emit_span buf "hl-kw" s ~pos:start ~len:(!j - start)
      else add_html_escaped_sub buf s ~pos:start ~len:(!j - start);
      i := !j)
    else (
      add_html_escaped_sub buf s ~pos:!i ~len:1;
      incr i)
  done
;;

let is_sexp_atom_char = function
  | ' ' | '\t' | '\n' | '\r' | '(' | ')' | ';' | '"' -> false
  | _ -> true
;;

let highlight_sexp buf s =
  let len = String.length s in
  let i = ref 0 in
  let after_lparen = ref false in
  while !i < len do
    let c = s.[!i] in
    if Char.equal c ';'
    then (
      let start = !i in
      let stop = scan_line_comment s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '"'
    then (
      after_lparen := false;
      let start = !i in
      let stop =
        scan_quoted ~quote:'"' ~allow_escape:true ~multiline:true s ~pos:start ~len
      in
      emit_span buf "hl-str" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '('
    then (
      Buffer.add_char buf '(';
      after_lparen := true;
      incr i)
    else if Char.equal c ')'
    then (
      Buffer.add_char buf ')';
      after_lparen := false;
      incr i)
    else if is_ws c || Char.equal c '\n' || Char.equal c '\r'
    then (
      Buffer.add_char buf c;
      incr i)
    else (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && is_sexp_atom_char s.[!j] do
        incr j
      done;
      let tok = String.sub s ~pos:start ~len:(!j - start) in
      if !after_lparen
      then emit_span buf "hl-kw" s ~pos:start ~len:(!j - start)
      else if Char.equal tok.[0] ':'
      then emit_span buf "hl-attr" s ~pos:start ~len:(!j - start)
      else if is_digit tok.[0] && is_yaml_num tok
      then emit_span buf "hl-num" s ~pos:start ~len:(!j - start)
      else add_html_escaped_sub buf s ~pos:start ~len:(!j - start);
      after_lparen := false;
      i := !j)
  done
;;

let highlight_diff buf s =
  let lines = String.split s ~on:'\n' in
  let last = List.length lines - 1 in
  List.iteri lines ~f:(fun idx line ->
    let len = String.length line in
    if
      String.is_prefix line ~prefix:"+++"
      || String.is_prefix line ~prefix:"---"
      || String.is_prefix line ~prefix:"@@"
      || String.is_prefix line ~prefix:"diff --git"
      || String.is_prefix line ~prefix:"index "
    then emit_span buf "hl-hdr" line ~pos:0 ~len
    else if String.is_prefix line ~prefix:"+"
    then emit_span buf "hl-add" line ~pos:0 ~len
    else if String.is_prefix line ~prefix:"-"
    then emit_span buf "hl-del" line ~pos:0 ~len
    else add_html_escaped buf line;
    if idx < last then Buffer.add_char buf '\n')
;;

let highlight_html buf s =
  let len = String.length s in
  let i = ref 0 in
  while !i < len do
    if String.is_substring_at s ~pos:!i ~substring:"<!--"
    then (
      let start = !i in
      let j = ref (!i + 4) in
      let done_ = ref false in
      while !j < len && not !done_ do
        if String.is_substring_at s ~pos:!j ~substring:"-->"
        then (
          j := !j + 3;
          done_ := true)
        else incr j
      done;
      emit_span buf "hl-com" s ~pos:start ~len:(!j - start);
      i := !j)
    else if Char.equal s.[!i] '<'
    then (
      let start = !i in
      let j = ref (!i + 1) in
      if !j < len && Char.equal s.[!j] '/' then incr j;
      let name_start = !j in
      while
        !j < len
        && (is_simple_ident_cont s.[!j] || Char.equal s.[!j] '-' || Char.equal s.[!j] ':')
      do
        incr j
      done;
      if !j > name_start
      then (
        emit_span buf "hl-kw" s ~pos:start ~len:(!j - start);
        while !j < len && not (Char.equal s.[!j] '>') do
          if Char.equal s.[!j] '"' || Char.equal s.[!j] '\''
          then (
            let str_start = !j in
            let str_stop =
              scan_quoted
                ~quote:s.[!j]
                ~allow_escape:false
                ~multiline:true
                s
                ~pos:str_start
                ~len
            in
            emit_span buf "hl-str" s ~pos:str_start ~len:(str_stop - str_start);
            j := str_stop)
          else if is_ident_start s.[!j]
          then (
            let attr_start = !j in
            while
              !j < len
              && (is_simple_ident_cont s.[!j]
                  || Char.equal s.[!j] '-'
                  || Char.equal s.[!j] ':')
            do
              incr j
            done;
            emit_span buf "hl-attr" s ~pos:attr_start ~len:(!j - attr_start))
          else (
            add_html_escaped_sub buf s ~pos:!j ~len:1;
            incr j)
        done;
        if !j < len && Char.equal s.[!j] '>'
        then (
          emit_span buf "hl-kw" s ~pos:!j ~len:1;
          incr j);
        i := !j)
      else (
        add_html_escaped_sub buf s ~pos:!i ~len:1;
        incr i))
    else (
      add_html_escaped_sub buf s ~pos:!i ~len:1;
      incr i)
  done
;;

let highlight_css buf s =
  let len = String.length s in
  let i = ref 0 in
  while !i < len do
    let c = s.[!i] in
    if !i + 1 < len && Char.equal c '/' && Char.equal s.[!i + 1] '*'
    then (
      let start = !i in
      let stop = scan_c_block_comment ~nested:false s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '"' || Char.equal c '\''
    then (
      let start = !i in
      let stop =
        scan_quoted ~quote:c ~allow_escape:true ~multiline:false s ~pos:start ~len
      in
      emit_span buf "hl-str" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '@' && !i + 1 < len && is_alpha s.[!i + 1]
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && (is_simple_ident_cont s.[!j] || Char.equal s.[!j] '-') do
        incr j
      done;
      emit_span buf "hl-kw" s ~pos:start ~len:(!j - start);
      i := !j)
    else if Char.equal c '-' && !i + 1 < len && Char.equal s.[!i + 1] '-'
    then (
      let start = !i in
      let j = ref (!i + 2) in
      while !j < len && (is_simple_ident_cont s.[!j] || Char.equal s.[!j] '-') do
        incr j
      done;
      emit_span buf "hl-attr" s ~pos:start ~len:(!j - start);
      i := !j)
    else if Char.equal c '#' && !i + 1 < len && is_hex s.[!i + 1]
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && is_hex s.[!j] do
        incr j
      done;
      emit_span buf "hl-num" s ~pos:start ~len:(!j - start);
      i := !j)
    else if is_digit c
    then (
      let start = !i in
      let j = ref (scan_number s ~pos:start ~len) in
      while !j < len && (is_alpha s.[!j] || Char.equal s.[!j] '%') do
        incr j
      done;
      emit_span buf "hl-num" s ~pos:start ~len:(!j - start);
      i := !j)
    else (
      add_html_escaped_sub buf s ~pos:!i ~len:1;
      incr i)
  done
;;

let highlight_markdown buf s =
  let lines = String.split s ~on:'\n' in
  let last = List.length lines - 1 in
  let in_fence = ref false in
  List.iteri lines ~f:(fun idx line ->
    let len = String.length line in
    let trimmed = String.lstrip line in
    if String.is_prefix trimmed ~prefix:"```"
    then (
      in_fence := not !in_fence;
      emit_span buf "hl-com" line ~pos:0 ~len)
    else if !in_fence
    then emit_span buf "hl-com" line ~pos:0 ~len
    else if String.is_prefix trimmed ~prefix:"#"
    then emit_span buf "hl-hdr" line ~pos:0 ~len
    else (
      let i = ref 0 in
      while !i < len do
        if Char.equal line.[!i] '`'
        then (
          let start = !i in
          let j = ref (!i + 1) in
          while !j < len && not (Char.equal line.[!j] '`') do
            incr j
          done;
          if !j < len
          then (
            incr j;
            emit_span buf "hl-str" line ~pos:start ~len:(!j - start);
            i := !j)
          else (
            Buffer.add_char buf '`';
            incr i))
        else (
          add_html_escaped_sub buf line ~pos:!i ~len:1;
          incr i)
      done);
    if idx < last then Buffer.add_char buf '\n')
;;

let c_kws =
  make_kw_set
    [ "async"
    ; "await"
    ; "break"
    ; "case"
    ; "catch"
    ; "class"
    ; "const"
    ; "continue"
    ; "default"
    ; "delete"
    ; "do"
    ; "else"
    ; "enum"
    ; "export"
    ; "extends"
    ; "finally"
    ; "for"
    ; "function"
    ; "goto"
    ; "if"
    ; "implements"
    ; "import"
    ; "in"
    ; "inline"
    ; "interface"
    ; "let"
    ; "namespace"
    ; "new"
    ; "of"
    ; "private"
    ; "protected"
    ; "public"
    ; "return"
    ; "sizeof"
    ; "static"
    ; "struct"
    ; "switch"
    ; "template"
    ; "this"
    ; "throw"
    ; "try"
    ; "type"
    ; "typedef"
    ; "typeof"
    ; "union"
    ; "using"
    ; "var"
    ; "virtual"
    ; "void"
    ; "volatile"
    ; "while"
    ; "yield"
    ]
;;

let c_lits = make_kw_set [ "true"; "false"; "null"; "NULL"; "nullptr"; "undefined" ]

let highlight_c buf s =
  let len = String.length s in
  let i = ref 0 in
  while !i < len do
    let c = s.[!i] in
    if !i + 1 < len && Char.equal c '/' && Char.equal s.[!i + 1] '/'
    then (
      let start = !i in
      let stop = scan_line_comment s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if !i + 1 < len && Char.equal c '/' && Char.equal s.[!i + 1] '*'
    then (
      let start = !i in
      let stop = scan_c_block_comment ~nested:false s ~pos:start ~len in
      emit_span buf "hl-com" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '#' && (!i = 0 || Char.equal s.[!i - 1] '\n' || is_ws s.[!i - 1])
    then (
      let start = !i in
      let stop = scan_line_comment s ~pos:start ~len in
      emit_span buf "hl-attr" s ~pos:start ~len:(stop - start);
      i := stop)
    else if Char.equal c '"' || Char.equal c '\''
    then (
      let start = !i in
      let stop =
        scan_quoted ~quote:c ~allow_escape:true ~multiline:false s ~pos:start ~len
      in
      emit_span buf "hl-str" s ~pos:start ~len:(stop - start);
      i := stop)
    else if is_digit c
    then (
      let start = !i in
      let stop = scan_number s ~pos:start ~len in
      emit_span buf "hl-num" s ~pos:start ~len:(stop - start);
      i := stop)
    else if is_ident_start c
    then (
      let start = !i in
      let j = ref (!i + 1) in
      while !j < len && is_simple_ident_cont s.[!j] do
        incr j
      done;
      let tok = String.sub s ~pos:start ~len:(!j - start) in
      if Hash_set.mem c_kws tok
      then emit_span buf "hl-kw" s ~pos:start ~len:(!j - start)
      else if Hash_set.mem c_lits tok
      then emit_span buf "hl-num" s ~pos:start ~len:(!j - start)
      else add_html_escaped_sub buf s ~pos:start ~len:(!j - start);
      i := !j)
    else (
      add_html_escaped_sub buf s ~pos:!i ~len:1;
      incr i)
  done
;;

let highlight ~lang code =
  match Option.bind lang ~f:normalize_lang with
  | None ->
    let buf = Buffer.create (String.length code) in
    add_html_escaped buf code;
    Buffer.contents buf
  | Some canonical ->
    let buf = Buffer.create (Int.max 64 (String.length code * 2)) in
    (match canonical with
     | "ocaml" -> highlight_ocaml buf code
     | "lean" -> highlight_lean buf code
     | "nix" -> highlight_nix buf code
     | "python" -> highlight_python buf code
     | "bash" -> highlight_bash buf code
     | "json" -> highlight_json buf code
     | "yaml" -> highlight_yaml buf code
     | "toml" -> highlight_toml buf code
     | "tex" -> highlight_tex buf code
     | "rust" -> highlight_rust buf code
     | "sql" -> highlight_sql buf code
     | "sexp" -> highlight_sexp buf code
     | "diff" -> highlight_diff buf code
     | "html" -> highlight_html buf code
     | "css" -> highlight_css buf code
     | "markdown" -> highlight_markdown buf code
     | "c" -> highlight_c buf code
     | _ -> add_html_escaped buf code);
    Buffer.contents buf
;;

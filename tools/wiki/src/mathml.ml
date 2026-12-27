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

let utf8_of_codepoint cp = Uchar.Utf8.to_string (Uchar.of_scalar_exn cp)

let blackboard_char = function
  | 'C' -> Some (utf8_of_codepoint 0x2102)
  | 'H' -> Some (utf8_of_codepoint 0x210D)
  | 'N' -> Some (utf8_of_codepoint 0x2115)
  | 'P' -> Some (utf8_of_codepoint 0x2119)
  | 'Q' -> Some (utf8_of_codepoint 0x211A)
  | 'R' -> Some (utf8_of_codepoint 0x211D)
  | 'Z' -> Some (utf8_of_codepoint 0x2124)
  | 'A' .. 'Z' as c ->
    Some (utf8_of_codepoint (0x1D538 + Char.to_int c - Char.to_int 'A'))
  | '0' .. '9' as c ->
    Some (utf8_of_codepoint (0x1D7D8 + Char.to_int c - Char.to_int '0'))
  | _ -> None
;;

let calligraphic_char = function
  | 'B' -> Some (utf8_of_codepoint 0x212C)
  | 'E' -> Some (utf8_of_codepoint 0x2130)
  | 'F' -> Some (utf8_of_codepoint 0x2131)
  | 'H' -> Some (utf8_of_codepoint 0x210B)
  | 'I' -> Some (utf8_of_codepoint 0x2110)
  | 'L' -> Some (utf8_of_codepoint 0x2112)
  | 'M' -> Some (utf8_of_codepoint 0x2133)
  | 'R' -> Some (utf8_of_codepoint 0x211B)
  | 'A' .. 'Z' as c ->
    Some (utf8_of_codepoint (0x1D49C + Char.to_int c - Char.to_int 'A'))
  | _ -> None
;;

let bold_char = function
  | 'A' .. 'Z' as c ->
    Some (utf8_of_codepoint (0x1D400 + Char.to_int c - Char.to_int 'A'))
  | 'a' .. 'z' as c ->
    Some (utf8_of_codepoint (0x1D41A + Char.to_int c - Char.to_int 'a'))
  | '0' .. '9' as c ->
    Some (utf8_of_codepoint (0x1D7CE + Char.to_int c - Char.to_int '0'))
  | _ -> None
;;

let map_style_string ~f s =
  let buf = Buffer.create (String.length s * 2) in
  String.iter s ~f:(fun c ->
    match f c with
    | Some mapped -> Buffer.add_string buf mapped
    | None -> Buffer.add_char buf c);
  Buffer.contents buf
;;

type node =
  | Mi of
      { text : string
      ; upright : bool
      }
  | Mn of string
  | Mo of
      { text : string
      ; stretchy : bool
      ; movable_limits : bool
      }
  | Mtext of string
  | Mspace of string
  | Mrow of node list
  | Mfrac of
      { num : node
      ; den : node
      ; line_thickness : string option
      }
  | Msqrt of node list
  | Mroot of
      { base : node
      ; index : node
      }
  | Msub of node * node
  | Msup of node * node
  | Msubsup of node * node * node
  | Munder of
      { base : node
      ; under : node
      ; accent_under : bool
      }
  | Mover of
      { base : node
      ; over : node
      ; accent : bool
      }
  | Munderover of node * node * node
  | Mtable of node list list

let mo ?(stretchy = false) ?(movable_limits = false) text =
  Mo { text; stretchy; movable_limits }
;;

let stretchy_mo text = mo ~stretchy:true text
let mi ?(upright = false) text = Mi { text; upright }

let is_limit_op = function
  | Mo { movable_limits = true; _ } -> true
  | _ -> false
;;

let of_nodes = function
  | [ single ] -> single
  | nodes -> Mrow nodes
;;

let greek_symbol = function
  | "alpha" -> Some (mi "α")
  | "beta" -> Some (mi "β")
  | "gamma" -> Some (mi "γ")
  | "delta" -> Some (mi "δ")
  | "epsilon" -> Some (mi "ϵ")
  | "varepsilon" -> Some (mi "ε")
  | "zeta" -> Some (mi "ζ")
  | "eta" -> Some (mi "η")
  | "theta" -> Some (mi "θ")
  | "vartheta" -> Some (mi "ϑ")
  | "iota" -> Some (mi "ι")
  | "kappa" -> Some (mi "κ")
  | "lambda" -> Some (mi "λ")
  | "mu" -> Some (mi "μ")
  | "nu" -> Some (mi "ν")
  | "xi" -> Some (mi "ξ")
  | "pi" -> Some (mi "π")
  | "varpi" -> Some (mi "ϖ")
  | "rho" -> Some (mi "ρ")
  | "varrho" -> Some (mi "ϱ")
  | "sigma" -> Some (mi "σ")
  | "varsigma" -> Some (mi "ς")
  | "tau" -> Some (mi "τ")
  | "upsilon" -> Some (mi "υ")
  | "phi" -> Some (mi "ϕ")
  | "varphi" -> Some (mi "φ")
  | "chi" -> Some (mi "χ")
  | "psi" -> Some (mi "ψ")
  | "omega" -> Some (mi "ω")
  | "Gamma" -> Some (mi ~upright:true "Γ")
  | "Delta" -> Some (mi ~upright:true "Δ")
  | "Theta" -> Some (mi ~upright:true "Θ")
  | "Lambda" -> Some (mi ~upright:true "Λ")
  | "Xi" -> Some (mi ~upright:true "Ξ")
  | "Pi" -> Some (mi ~upright:true "Π")
  | "Sigma" -> Some (mi ~upright:true "Σ")
  | "Upsilon" -> Some (mi ~upright:true "Υ")
  | "Phi" -> Some (mi ~upright:true "Φ")
  | "Psi" -> Some (mi ~upright:true "Ψ")
  | "Omega" -> Some (mi ~upright:true "Ω")
  | _ -> None
;;

let symbol_macro = function
  | "le" | "leq" -> Some (mo "≤")
  | "ge" | "geq" -> Some (mo "≥")
  | "neq" | "ne" -> Some (mo "≠")
  | "approx" -> Some (mo "≈")
  | "sim" -> Some (mo "∼")
  | "simeq" -> Some (mo "≃")
  | "equiv" -> Some (mo "≡")
  | "propto" -> Some (mo "∝")
  | "pm" -> Some (mo "±")
  | "mp" -> Some (mo "∓")
  | "times" -> Some (mo "×")
  | "div" -> Some (mo "÷")
  | "cdot" -> Some (mo "⋅")
  | "circ" -> Some (mo "∘")
  | "star" -> Some (mo "⋆")
  | "ast" -> Some (mo "∗")
  | "oplus" -> Some (mo "⊕")
  | "otimes" -> Some (mo "⊗")
  | "bowtie" -> Some (mo "⋈")
  | "to" | "rightarrow" -> Some (mo "→")
  | "leftarrow" | "gets" -> Some (mo "←")
  | "leftrightarrow" -> Some (mo "↔")
  | "mapsto" -> Some (mo "↦")
  | "implies" | "Rightarrow" -> Some (mo "⇒")
  | "Leftarrow" -> Some (mo "⇐")
  | "iff" | "Leftrightarrow" -> Some (mo "⇔")
  | "in" -> Some (mo "∈")
  | "notin" -> Some (mo "∉")
  | "ni" -> Some (mo "∋")
  | "subset" -> Some (mo "⊂")
  | "subseteq" -> Some (mo "⊆")
  | "supset" -> Some (mo "⊃")
  | "supseteq" -> Some (mo "⊇")
  | "cup" -> Some (mo "∪")
  | "cap" -> Some (mo "∩")
  | "setminus" -> Some (mo "∖")
  | "emptyset" | "varnothing" -> Some (mi "∅")
  | "mid" -> Some (mo "∣")
  | "parallel" -> Some (mo "∥")
  | "perp" -> Some (mo "⊥")
  | "angle" -> Some (mo "∠")
  | "infty" -> Some (mi "∞")
  | "ell" -> Some (mi "ℓ")
  | "hbar" -> Some (mi "ℏ")
  | "sum" -> Some (mo ~movable_limits:true "∑")
  | "prod" -> Some (mo ~movable_limits:true "∏")
  | "coprod" -> Some (mo ~movable_limits:true "∐")
  | "bigcup" -> Some (mo ~movable_limits:true "⋃")
  | "bigcap" -> Some (mo ~movable_limits:true "⋂")
  | "int" -> Some (mo "∫")
  | "sup" -> Some (mo ~movable_limits:true "sup")
  | "inf" -> Some (mo ~movable_limits:true "inf")
  | "max" -> Some (mo ~movable_limits:true "max")
  | "min" -> Some (mo ~movable_limits:true "min")
  | "lim" -> Some (mo ~movable_limits:true "lim")
  | "limsup" -> Some (mo ~movable_limits:true "lim sup")
  | "liminf" -> Some (mo ~movable_limits:true "lim inf")
  | "argmax" -> Some (mo ~movable_limits:true "arg max")
  | "argmin" -> Some (mo ~movable_limits:true "arg min")
  | "log" -> Some (mi "log")
  | "ln" -> Some (mi "ln")
  | "exp" -> Some (mi "exp")
  | "Pr" -> Some (mi "Pr")
  | "arg" -> Some (mi "arg")
  | "sin" -> Some (mi "sin")
  | "cos" -> Some (mi "cos")
  | "tan" -> Some (mi "tan")
  | "tanh" -> Some (mi "tanh")
  | "sinh" -> Some (mi "sinh")
  | "cosh" -> Some (mi "cosh")
  | "arcsin" -> Some (mi "arcsin")
  | "arccos" -> Some (mi "arccos")
  | "arctan" -> Some (mi "arctan")
  | "sec" -> Some (mi "sec")
  | "csc" -> Some (mi "csc")
  | "cot" -> Some (mi "cot")
  | "gcd" -> Some (mi "gcd")
  | "deg" -> Some (mi "deg")
  | "hom" -> Some (mi "hom")
  | "det" -> Some (mi "det")
  | "dim" -> Some (mi "dim")
  | "ker" -> Some (mi "ker")
  | "bmod" -> Some (mo "mod")
  | "triangleq" -> Some (mo "≜")
  | "coloneqq" | "coloneq" -> Some (mo "≔")
  | "eqqcolon" -> Some (mo "≕")
  | "nleq" -> Some (mo "≰")
  | "ngeq" -> Some (mo "≱")
  | "longmapsto" -> Some (mo "⟼")
  | "longrightarrow" -> Some (mo "⟶")
  | "longleftrightarrow" -> Some (mo "⟷")
  | "uparrow" -> Some (mo "↑")
  | "downarrow" -> Some (mo "↓")
  | "Updownarrow" -> Some (mo "⇕")
  | "bullet" -> Some (mo "•")
  | "dagger" -> Some (mo "†")
  | "ddagger" -> Some (mo "‡")
  | "partial" -> Some (mo "∂")
  | "nabla" -> Some (mo "∇")
  | "forall" -> Some (mo "∀")
  | "exists" -> Some (mo "∃")
  | "land" | "wedge" -> Some (mo "∧")
  | "lor" | "vee" -> Some (mo "∨")
  | "neg" | "lnot" -> Some (mo "¬")
  | "dots" | "ldots" -> Some (mo "…")
  | "cdots" -> Some (mo "⋯")
  | "vdots" -> Some (mo "⋮")
  | "ddots" -> Some (mo "⋱")
  | "langle" -> Some (mo "⟨")
  | "rangle" -> Some (mo "⟩")
  | "lfloor" -> Some (mo "⌊")
  | "rfloor" -> Some (mo "⌋")
  | "lceil" -> Some (mo "⌈")
  | "rceil" -> Some (mo "⌉")
  | "lvert" | "rvert" -> Some (mo "|")
  | "lVert" | "rVert" -> Some (mo "‖")
  | "ll" -> Some (mo "≪")
  | "gg" -> Some (mo "≫")
  | "prime" -> Some (mo "′")
  | "quad" -> Some (Mspace "1em")
  | "qquad" -> Some (Mspace "2em")
  | "enskip" -> Some (Mspace "0.5em")
  | _ -> None
;;

type parser =
  { src : string
  ; len : int
  ; mutable pos : int
  }

let make_parser src = { src; len = String.length src; pos = 0 }
let at_end p = p.pos >= p.len
let peek p = if p.pos < p.len then Some p.src.[p.pos] else None

let peek_at p offset =
  let i = p.pos + offset in
  if i >= 0 && i < p.len then Some p.src.[i] else None
;;

let advance p = p.pos <- p.pos + 1

let skip_ws p =
  while
    (not (at_end p))
    &&
    match p.src.[p.pos] with
    | ' ' | '\t' | '\n' | '\r' -> true
    | _ -> false
  do
    advance p
  done
;;

let is_ascii_alpha = function
  | 'a' .. 'z' | 'A' .. 'Z' -> true
  | _ -> false
;;

let is_ascii_digit = function
  | '0' .. '9' -> true
  | _ -> false
;;

(* Read the name following a backslash (already consumed). *)
let read_macro_name p =
  if at_end p
  then ""
  else if is_ascii_alpha p.src.[p.pos]
  then (
    let start = p.pos in
    while (not (at_end p)) && is_ascii_alpha p.src.[p.pos] do
      advance p
    done;
    String.sub p.src ~pos:start ~len:(p.pos - start))
  else (
    let c = p.src.[p.pos] in
    advance p;
    String.of_char c)
;;

let nbsp = "\xc2\xa0"

(* Preserve leading/trailing spaces inside \text{...} because MathML Core trims
   ASCII whitespace at the edges of token elements. *)
let preserve_edge_spaces s =
  let len = String.length s in
  if len = 0
  then s
  else (
    let leading = Char.equal s.[0] ' ' in
    let trailing = len > 1 && Char.equal s.[len - 1] ' ' in
    if (not leading) && not trailing
    then s
    else (
      let buf = Buffer.create (len + 4) in
      let start =
        if leading
        then (
          Buffer.add_string buf nbsp;
          1)
        else 0
      in
      let stop = if trailing then len - 1 else len in
      if stop > start then Buffer.add_substring buf s ~pos:start ~len:(stop - start);
      if trailing then Buffer.add_string buf nbsp;
      Buffer.contents buf))
;;

(* Read a raw text argument (for \text, \mathrm, \mathbf, \mathbb, \mathcal). *)
let read_raw_arg p =
  skip_ws p;
  if at_end p
  then ""
  else if Char.equal p.src.[p.pos] '{'
  then (
    advance p;
    let buf = Buffer.create 16 in
    let depth = ref 1 in
    while (not (at_end p)) && !depth > 0 do
      match p.src.[p.pos] with
      | '{' ->
        incr depth;
        advance p;
        Buffer.add_char buf '{'
      | '}' ->
        decr depth;
        advance p;
        if !depth > 0 then Buffer.add_char buf '}'
      | '\\' ->
        advance p;
        if not (at_end p)
        then (
          match p.src.[p.pos] with
          | ('_' | '%' | '{' | '}' | '&' | '$' | '#' | '\\') as c ->
            advance p;
            Buffer.add_char buf c
          | ' ' ->
            advance p;
            Buffer.add_string buf nbsp
          | _ -> Buffer.add_char buf '\\')
      | c ->
        advance p;
        Buffer.add_char buf c
    done;
    Buffer.contents buf)
  else (
    let c = p.src.[p.pos] in
    advance p;
    String.of_char c)
;;

let read_utf8_char p =
  let start = p.pos in
  let b0 = Char.to_int p.src.[start] in
  let width =
    if b0 < 0x80
    then 1
    else if b0 land 0xE0 = 0xC0
    then 2
    else if b0 land 0xF0 = 0xE0
    then 3
    else if b0 land 0xF8 = 0xF0
    then 4
    else 1
  in
  let actual = Int.min width (p.len - start) in
  p.pos <- start + actual;
  String.sub p.src ~pos:start ~len:actual
;;

let read_delimiter p =
  skip_ws p;
  match peek p with
  | None -> None
  | Some '.' ->
    advance p;
    None
  | Some ('(' | ')' | '[' | ']' | '|' | '/') as c ->
    advance p;
    Option.map c ~f:String.of_char
  | Some '\\' ->
    advance p;
    (match read_macro_name p with
     | "{" -> Some "{"
     | "}" -> Some "}"
     | "|" | "lVert" | "rVert" -> Some "‖"
     | "lvert" | "rvert" -> Some "|"
     | "langle" -> Some "⟨"
     | "rangle" -> Some "⟩"
     | "lfloor" -> Some "⌊"
     | "rfloor" -> Some "⌋"
     | "lceil" -> Some "⌈"
     | "rceil" -> Some "⌉"
     | "backslash" -> Some "\\"
     | "." | "" -> None
     | other -> Some other)
  | Some _ -> Some (read_utf8_char p)
;;

let has_command_at p prefix =
  String.is_substring_at p.src ~pos:p.pos ~substring:prefix
  &&
  let after = p.pos + String.length prefix in
  after >= p.len || not (is_ascii_alpha p.src.[after])
;;

let read_optional_bracket_arg p ~parse_seq =
  skip_ws p;
  match peek p with
  | Some '[' ->
    advance p;
    let nodes =
      parse_seq p ~stop_at_rbrace:false ~stop_at_rbracket:true ~stop_at_right:false
    in
    (match peek p with
     | Some ']' -> advance p
     | _ -> ());
    Some (of_nodes nodes)
  | _ -> None
;;

let is_sizing_macro = function
  | "big"
  | "Big"
  | "bigg"
  | "Bigg"
  | "bigl"
  | "bigr"
  | "Bigl"
  | "Bigr"
  | "biggl"
  | "biggr"
  | "Biggl"
  | "Biggr" -> true
  | _ -> false
;;

let is_style_hint = function
  | "displaystyle" | "textstyle" | "scriptstyle" | "scriptscriptstyle" -> true
  | _ -> false
;;

let rec parse_seq p ~stop_at_rbrace ~stop_at_rbracket ~stop_at_right =
  let rec loop acc =
    skip_ws p;
    match peek p with
    | None -> List.rev acc
    | Some '}' when stop_at_rbrace -> List.rev acc
    | Some ']' when stop_at_rbracket -> List.rev acc
    | Some '\\' when stop_at_right && has_command_at p "\\right" -> List.rev acc
    | Some _ ->
      (match parse_item p ~stop_at_rbrace with
       | Some item -> loop (item :: acc)
       | None -> loop acc)
  in
  loop []

and parse_item p ~stop_at_rbrace =
  skip_ws p;
  match peek p with
  | None -> None
  | Some '}' when stop_at_rbrace -> None
  | Some ('_' | '^') ->
    let node = parse_scripts p (Mrow []) in
    Some node
  | Some _ ->
    (match parse_atom p ~single_char_arg:false ~stop_at_rbrace with
     | None -> None
     | Some atom -> Some (parse_scripts p atom))

and parse_scripts p base =
  let rec attach node limit_override =
    skip_ws p;
    if has_command_at p "\\limits"
    then (
      p.pos <- p.pos + 7;
      attach node (Some true))
    else if has_command_at p "\\nolimits"
    then (
      p.pos <- p.pos + 9;
      attach node (Some false))
    else (
      let use_limits = Option.value limit_override ~default:(is_limit_op node) in
      match peek p with
      | Some '_' ->
        advance p;
        let sub = parse_arg p in
        skip_ws p;
        let next =
          match peek p with
          | Some '^' ->
            advance p;
            let sup = parse_arg p in
            if use_limits then Munderover (node, sub, sup) else Msubsup (node, sub, sup)
          | _ ->
            if use_limits
            then Munder { base = node; under = sub; accent_under = false }
            else Msub (node, sub)
        in
        attach next None
      | Some '^' ->
        advance p;
        let sup = parse_arg p in
        skip_ws p;
        let next =
          match peek p with
          | Some '_' ->
            advance p;
            let sub = parse_arg p in
            if use_limits then Munderover (node, sub, sup) else Msubsup (node, sub, sup)
          | _ ->
            if use_limits
            then Mover { base = node; over = sup; accent = false }
            else Msup (node, sup)
        in
        attach next None
      | _ -> node)
  in
  attach base None

and parse_arg p =
  skip_ws p;
  match peek p with
  | None -> Mrow []
  | Some '{' ->
    advance p;
    let items =
      parse_seq p ~stop_at_rbrace:true ~stop_at_rbracket:false ~stop_at_right:false
    in
    (match peek p with
     | Some '}' -> advance p
     | _ -> ());
    of_nodes items
  | Some _ ->
    Option.value
      (parse_atom p ~single_char_arg:true ~stop_at_rbrace:true)
      ~default:(Mrow [])

and parse_atom p ~single_char_arg ~stop_at_rbrace =
  skip_ws p;
  match peek p with
  | None -> None
  | Some '}' when stop_at_rbrace -> None
  | Some '}' ->
    advance p;
    Some (mo "}")
  | Some '{' ->
    advance p;
    let items =
      parse_seq p ~stop_at_rbrace:true ~stop_at_rbracket:false ~stop_at_right:false
    in
    (match peek p with
     | Some '}' -> advance p
     | _ -> ());
    Some (of_nodes items)
  | Some '\\' ->
    advance p;
    parse_macro p
  | Some c when is_ascii_digit c ->
    if single_char_arg
    then (
      advance p;
      Some (Mn (String.of_char c)))
    else (
      let start = p.pos in
      while (not (at_end p)) && is_ascii_digit p.src.[p.pos] do
        advance p
      done;
      (match peek p, peek_at p 1 with
       | Some '.', Some d when is_ascii_digit d ->
         advance p;
         while (not (at_end p)) && is_ascii_digit p.src.[p.pos] do
           advance p
         done
       | _ -> ());
      Some (Mn (String.sub p.src ~pos:start ~len:(p.pos - start))))
  | Some '.' when (not single_char_arg) && Option.exists (peek_at p 1) ~f:is_ascii_digit
    ->
    let start = p.pos in
    advance p;
    while (not (at_end p)) && is_ascii_digit p.src.[p.pos] do
      advance p
    done;
    Some (Mn (String.sub p.src ~pos:start ~len:(p.pos - start)))
  | Some c when is_ascii_alpha c ->
    advance p;
    Some (mi (String.of_char c))
  | Some '-' ->
    advance p;
    Some (mo "−")
  | Some '\'' ->
    advance p;
    Some (mo "′")
  | Some '~' ->
    advance p;
    Some (Mspace "0.25em")
  | Some
      (( '+'
       | '='
       | '*'
       | '/'
       | '<'
       | '>'
       | '!'
       | ','
       | ';'
       | ':'
       | '.'
       | '('
       | ')'
       | '['
       | ']'
       | '|' ) as c) ->
    advance p;
    Some (mo (String.of_char c))
  | Some _ -> Some (mi (read_utf8_char p))

and parse_table_rows ~delimiter_pair p ~stop_at_end_env =
  let stop_at_rbrace = not stop_at_end_env in
  let parse_cell () =
    let rec loop acc =
      skip_ws p;
      match peek p with
      | None | Some '&' -> List.rev acc
      | Some '}' when stop_at_rbrace -> List.rev acc
      | Some '\\' when String.is_substring_at p.src ~pos:p.pos ~substring:"\\\\" ->
        List.rev acc
      | Some '\\' when stop_at_end_env && has_command_at p "\\end" -> List.rev acc
      | Some _ ->
        (match parse_item p ~stop_at_rbrace with
         | Some item -> loop (item :: acc)
         | None -> loop acc)
    in
    of_nodes (loop [])
  in
  let rec parse_row cells =
    let cell = parse_cell () in
    let cells = cell :: cells in
    skip_ws p;
    match peek p with
    | Some '&' ->
      advance p;
      parse_row cells
    | _ -> List.rev cells
  in
  let rec parse_rows rows =
    skip_ws p;
    let at_stop =
      match peek p with
      | None -> true
      | Some '}' when stop_at_rbrace -> true
      | Some '\\' when stop_at_end_env && has_command_at p "\\end" -> true
      | _ -> false
    in
    if at_stop
    then List.rev rows
    else (
      let row = parse_row [] in
      let rows = row :: rows in
      skip_ws p;
      if String.is_substring_at p.src ~pos:p.pos ~substring:"\\\\"
      then (
        p.pos <- p.pos + 2;
        parse_rows rows)
      else List.rev rows)
  in
  let table = Mtable (parse_rows []) in
  match delimiter_pair with
  | None -> table
  | Some (l, r) ->
    let parts =
      List.filter_opt
        [ Option.map l ~f:stretchy_mo; Some table; Option.map r ~f:stretchy_mo ]
    in
    Mrow parts

and parse_macro p =
  let name = read_macro_name p in
  match name with
  | "" -> None
  | "," -> Some (Mspace "0.167em")
  | ":" | ">" -> Some (Mspace "0.222em")
  | ";" -> Some (Mspace "0.278em")
  | "!" -> Some (Mspace "-0.167em")
  | " " -> Some (Mspace "0.25em")
  | "%" -> Some (mo "%")
  | "_" -> Some (mo "_")
  | "{" -> Some (mo "{")
  | "}" -> Some (mo "}")
  | "|" -> Some (mo "‖")
  | "$" -> Some (mo "$")
  | "&" -> Some (mo "&")
  | "#" -> Some (mo "#")
  | "\\" -> Some (Mspace "0.5em")
  | "text" | "textrm" | "textit" | "texttt" | "mathsf" ->
    let s = read_raw_arg p |> preserve_edge_spaces in
    Some (Mtext s)
  | "mathrm" | "operatorname" ->
    let s = read_raw_arg p in
    if String.contains s ' '
    then Some (Mtext (preserve_edge_spaces s))
    else Some (mi ~upright:true s)
  | "mathit" ->
    let s = read_raw_arg p in
    Some (mi s)
  | "mathrel" | "mathbin" | "mathord" | "mathpunct" | "mathopen" | "mathclose" ->
    Some (parse_arg p)
  | "mathbf" | "textbf" | "boldsymbol" | "bm" ->
    let s = read_raw_arg p in
    let bolded = map_style_string ~f:bold_char s in
    if String.contains s ' '
    then Some (Mtext (preserve_edge_spaces bolded))
    else Some (mi ~upright:true bolded)
  | "mathbb" ->
    let s = read_raw_arg p in
    Some (mi ~upright:true (map_style_string ~f:blackboard_char s))
  | "mathcal" | "mathscr" ->
    let s = read_raw_arg p in
    Some (mi ~upright:true (map_style_string ~f:calligraphic_char s))
  | "frac" | "dfrac" | "tfrac" ->
    let num = parse_arg p in
    let den = parse_arg p in
    Some (Mfrac { num; den; line_thickness = None })
  | "binom" | "dbinom" | "tbinom" ->
    let num = parse_arg p in
    let den = parse_arg p in
    Some
      (Mrow
         [ mo ~stretchy:true "("
         ; Mfrac { num; den; line_thickness = Some "0" }
         ; mo ~stretchy:true ")"
         ])
  | "sqrt" ->
    let index = read_optional_bracket_arg p ~parse_seq in
    let arg = parse_arg p in
    (match index with
     | None ->
       let children =
         match arg with
         | Mrow xs -> xs
         | x -> [ x ]
       in
       Some (Msqrt children)
     | Some idx -> Some (Mroot { base = arg; index = idx }))
  | "hat" ->
    let base = parse_arg p in
    Some (Mover { base; over = mo "^"; accent = true })
  | "widehat" ->
    let base = parse_arg p in
    Some (Mover { base; over = mo ~stretchy:true "^"; accent = true })
  | "bar" | "overline" ->
    let base = parse_arg p in
    Some (Mover { base; over = mo ~stretchy:true "¯"; accent = true })
  | "underline" ->
    let base = parse_arg p in
    Some (Munder { base; under = mo ~stretchy:true "_"; accent_under = true })
  | "tilde" ->
    let base = parse_arg p in
    Some (Mover { base; over = mo "~"; accent = true })
  | "widetilde" ->
    let base = parse_arg p in
    Some (Mover { base; over = mo ~stretchy:true "~"; accent = true })
  | "vec" ->
    let base = parse_arg p in
    Some (Mover { base; over = mo "→"; accent = true })
  | "dot" ->
    let base = parse_arg p in
    Some (Mover { base; over = mo "˙"; accent = true })
  | "ddot" ->
    let base = parse_arg p in
    Some (Mover { base; over = mo "¨"; accent = true })
  | "left" ->
    let ldelim = read_delimiter p in
    let inner =
      parse_seq p ~stop_at_rbrace:true ~stop_at_rbracket:false ~stop_at_right:true
    in
    let rdelim =
      if has_command_at p "\\right"
      then (
        p.pos <- p.pos + 6;
        read_delimiter p)
      else None
    in
    let parts =
      Option.to_list (Option.map ldelim ~f:stretchy_mo)
      @ inner
      @ Option.to_list (Option.map rdelim ~f:stretchy_mo)
    in
    Some (Mrow parts)
  | "right" ->
    (match read_delimiter p with
     | None -> None
     | Some d -> Some (mo ~stretchy:true d))
  | "substack" ->
    skip_ws p;
    (match peek p with
     | Some '{' ->
       advance p;
       let tbl = parse_table_rows ~delimiter_pair:None p ~stop_at_end_env:false in
       (match peek p with
        | Some '}' -> advance p
        | _ -> ());
       Some tbl
     | _ -> Some (parse_arg p))
  | "begin" ->
    let env = read_raw_arg p in
    if String.equal env "array" then ignore (read_raw_arg p : string);
    let delimiter_pair =
      match env with
      | "cases" -> Some (Some "{", None)
      | "pmatrix" -> Some (Some "(", Some ")")
      | "bmatrix" -> Some (Some "[", Some "]")
      | "Bmatrix" -> Some (Some "{", Some "}")
      | "vmatrix" -> Some (Some "|", Some "|")
      | "Vmatrix" -> Some (Some "‖", Some "‖")
      | _ -> None
    in
    let tbl = parse_table_rows ~delimiter_pair p ~stop_at_end_env:true in
    if has_command_at p "\\end"
    then (
      p.pos <- p.pos + 4;
      ignore (read_raw_arg p : string));
    Some tbl
  | "end" ->
    ignore (read_raw_arg p : string);
    None
  | s when is_sizing_macro s ->
    (match read_delimiter p with
     | None -> None
     | Some d -> Some (mo ~stretchy:true d))
  | s when is_style_hint s -> None
  | other ->
    (match greek_symbol other with
     | Some sym -> Some sym
     | None ->
       (match symbol_macro other with
        | Some sym -> Some sym
        | None ->
          if String.length other = 1 && not (is_ascii_alpha other.[0])
          then Some (mo other)
          else Some (mi other)))
;;

let rec emit_node buf = function
  | Mi { text; upright } ->
    if upright && String.length text = 1 && is_ascii_alpha text.[0]
    then Buffer.add_string buf {|<mi mathvariant="normal">|}
    else Buffer.add_string buf "<mi>";
    add_html_escaped buf text;
    Buffer.add_string buf "</mi>"
  | Mn text ->
    Buffer.add_string buf "<mn>";
    add_html_escaped buf text;
    Buffer.add_string buf "</mn>"
  | Mo { text; stretchy; movable_limits } ->
    Buffer.add_string buf "<mo";
    if stretchy then Buffer.add_string buf {| stretchy="true"|};
    if movable_limits then Buffer.add_string buf {| movablelimits="true"|};
    Buffer.add_char buf '>';
    add_html_escaped buf text;
    Buffer.add_string buf "</mo>"
  | Mtext text ->
    Buffer.add_string buf "<mtext>";
    add_html_escaped buf text;
    Buffer.add_string buf "</mtext>"
  | Mspace width ->
    Buffer.add_string buf {|<mspace width="|};
    add_html_escaped buf width;
    Buffer.add_string buf {|"></mspace>|}
  | Mrow nodes ->
    Buffer.add_string buf "<mrow>";
    List.iter nodes ~f:(emit_node buf);
    Buffer.add_string buf "</mrow>"
  | Mfrac { num; den; line_thickness } ->
    (match line_thickness with
     | None -> Buffer.add_string buf "<mfrac>"
     | Some t ->
       Buffer.add_string buf {|<mfrac linethickness="|};
       add_html_escaped buf t;
       Buffer.add_string buf {|">|});
    emit_node buf num;
    emit_node buf den;
    Buffer.add_string buf "</mfrac>"
  | Msqrt nodes ->
    Buffer.add_string buf "<msqrt>";
    List.iter nodes ~f:(emit_node buf);
    Buffer.add_string buf "</msqrt>"
  | Mroot { base; index } ->
    Buffer.add_string buf "<mroot>";
    emit_node buf base;
    emit_node buf index;
    Buffer.add_string buf "</mroot>"
  | Msub (base, sub) ->
    Buffer.add_string buf "<msub>";
    emit_node buf base;
    emit_node buf sub;
    Buffer.add_string buf "</msub>"
  | Msup (base, sup) ->
    Buffer.add_string buf "<msup>";
    emit_node buf base;
    emit_node buf sup;
    Buffer.add_string buf "</msup>"
  | Msubsup (base, sub, sup) ->
    Buffer.add_string buf "<msubsup>";
    emit_node buf base;
    emit_node buf sub;
    emit_node buf sup;
    Buffer.add_string buf "</msubsup>"
  | Munder { base; under; accent_under } ->
    if accent_under
    then Buffer.add_string buf {|<munder accentunder="true">|}
    else Buffer.add_string buf "<munder>";
    emit_node buf base;
    emit_node buf under;
    Buffer.add_string buf "</munder>"
  | Mover { base; over; accent } ->
    if accent
    then Buffer.add_string buf {|<mover accent="true">|}
    else Buffer.add_string buf "<mover>";
    emit_node buf base;
    emit_node buf over;
    Buffer.add_string buf "</mover>"
  | Munderover (base, under, over) ->
    Buffer.add_string buf "<munderover>";
    emit_node buf base;
    emit_node buf under;
    emit_node buf over;
    Buffer.add_string buf "</munderover>"
  | Mtable rows ->
    Buffer.add_string buf "<mtable>";
    List.iter rows ~f:(fun cells ->
      Buffer.add_string buf "<mtr>";
      List.iter cells ~f:(fun cell ->
        Buffer.add_string buf "<mtd>";
        emit_node buf cell;
        Buffer.add_string buf "</mtd>");
      Buffer.add_string buf "</mtr>");
    Buffer.add_string buf "</mtable>"
;;

let to_mathml ~display tex =
  let p = make_parser (String.strip tex) in
  let nodes =
    parse_seq p ~stop_at_rbrace:false ~stop_at_rbracket:false ~stop_at_right:false
  in
  let buf = Buffer.create (Int.max 64 (String.length tex * 3)) in
  if display
  then Buffer.add_string buf {|<math display="block">|}
  else Buffer.add_string buf "<math>";
  List.iter nodes ~f:(emit_node buf);
  Buffer.add_string buf "</math>";
  Buffer.contents buf
;;

open! Core

type field =
  | Title
  | Body
[@@deriving sexp_of, compare, equal]

type occur =
  | Must
  | Should
  | Must_not
[@@deriving sexp_of, compare, equal]

type t =
  | Term of
      { field : field
      ; term : string
      }
  | Phrase of
      { field : field
      ; terms : (int * string) list
      }
  | Boolean of
      { clauses : (occur * t) list
      ; minimum_should_match : int
      }
  | Empty
[@@deriving sexp_of]

(* The user-level AST of [tantivy_query_grammar], restricted to what we parse.
   Equality matters: [rewrite_ast] drops duplicate clauses. *)
type literal =
  { phrase : string
  ; quoted : char option
  }
[@@deriving equal]

type user_ast =
  | U_leaf of literal
  | U_clause of (occur option * user_ast) list
[@@deriving equal]

exception Unsupported of string
exception Syntax_error

let is_multispace cp = cp = 0x20 || cp = 0x09 || cp = 0x0A || cp = 0x0D

(* [ESCAPE_IN_WORD] of the grammar: characters that end a bare word. *)
let ends_word cp = cp < 0x80 && String.mem "^`:{}\"'[]()\\" (Char.of_int_exn cp)

let parse_user_ast s =
  let n = String.length s in
  let cp_at i = fst (Search_text.decode s i) in
  let next i = i + snd (Search_text.decode s i) in
  let rec skip_multispace i =
    if i < n && is_multispace (cp_at i) then skip_multispace (next i) else i
  in
  let quoted_phrase delim i =
    (* [i] is just after the opening delimiter. *)
    let rec close j =
      if j >= n
      then raise Syntax_error
      else if Char.equal s.[j] delim
      then j
      else if Char.equal s.[j] '\\'
      then raise (Unsupported "backslash escape")
      else close (next j)
    in
    let j = close i in
    let after = j + 1 in
    if after < n
    then (
      match s.[after] with
      | '~' -> raise (Unsupported "phrase slop")
      | '*' -> raise (Unsupported "phrase prefix")
      | '^' -> raise (Unsupported "boost")
      | _ -> ());
    { phrase = String.sub s ~pos:i ~len:(j - i); quoted = Some delim }, after
  in
  let word i =
    let rec stop j =
      if j >= n
      then j
      else (
        let cp = cp_at j in
        if Search_text.is_rust_whitespace cp || ends_word cp then j else stop (next j))
    in
    let j = stop i in
    let text = String.sub s ~pos:i ~len:(j - i) in
    if String.mem text '*' then raise (Unsupported "wildcard");
    if String.mem text '~' then raise (Unsupported "fuzzy or slop operator");
    if List.mem [ "AND"; "OR"; "NOT"; "IN" ] text ~equal:String.equal
    then raise (Unsupported "boolean operator");
    if j < n
    then (
      let cp = cp_at j in
      if
        not
          (Search_text.is_rust_whitespace cp
           || cp = Char.to_int '"'
           || cp = Char.to_int '\'')
      then raise (Unsupported (sprintf "character %C" s.[j])));
    { phrase = text; quoted = None }, j
  in
  let leaf i =
    if i >= n then raise Syntax_error;
    let cp = cp_at i in
    if Search_text.is_rust_whitespace cp then raise Syntax_error;
    match s.[i] with
    | ('"' | '\'') as delim -> quoted_phrase delim (i + 1)
    | '(' | ')' -> raise (Unsupported "grouping")
    | '[' | ']' | '{' | '}' | '<' | '>' -> raise (Unsupported "range or set")
    | '*' -> raise (Unsupported "wildcard")
    | '/' -> raise (Unsupported "regex")
    | '+' | '-' -> raise (Unsupported "repeated occur prefix")
    | '^' | '`' | ':' | '\\' -> raise (Unsupported (sprintf "character %C" s.[i]))
    | _ -> word i
  in
  let occur_leaf i =
    let occur, i =
      if i < n
      then (
        match s.[i] with
        | '-' -> Some Must_not, i + 1
        | '+' -> Some Must, i + 1
        | _ -> None, i)
      else None, i
    in
    let lit, j = leaf i in
    (occur, U_leaf lit), j
  in
  (* [ast]: either one leaf, or a leaf, at least one multispace, then leaves
     each followed by optional multispace, up to the end of the input. *)
  let first, j = occur_leaf (skip_multispace 0) in
  let k = skip_multispace j in
  if k >= n
  then (
    match first with
    | Some Must_not, ast -> U_clause [ Some Must_not, ast ]
    | (None | Some (Must | Should)), ast -> ast)
  else if k = j
  then raise Syntax_error
  else (
    let rec more k acc =
      if k >= n
      then List.rev acc
      else (
        let leaf, j = occur_leaf k in
        more (skip_multispace j) (leaf :: acc))
    in
    U_clause (more k [ first ]))
;;

(* [rewrite_ast]: drop duplicate clauses, then unwrap single-child clauses
   that carry no occur. *)
let rec rewrite = function
  | U_leaf _ as leaf -> leaf
  | U_clause children ->
    let deduped =
      List.fold children ~init:[] ~f:(fun acc (occur, ast) ->
        let ast = rewrite ast in
        if List.mem acc (occur, ast) ~equal:[%equal: occur option * user_ast]
        then acc
        else (occur, ast) :: acc)
      |> List.rev
    in
    U_clause
      (List.map deduped ~f:(function
         | None, U_clause [ child ] -> child
         | clause -> clause))
;;

type logical =
  | L_clause of (occur * logical) list
  | L_term of field * string
  | L_phrase of field * (int * string) list

let literal_asts lit =
  List.filter_map [ Title; Body ] ~f:(fun field ->
    match Search_text.tokenize lit.phrase with
    | [||] -> None
    | [| tok |] -> Some (L_term (field, tok.text))
    | toks ->
      Some
        (L_phrase
           ( field
           , Array.to_list toks
             |> List.map ~f:(fun (tok : Search_text.token) -> tok.position, tok.text) )))
;;

let rec to_logical = function
  | U_leaf lit ->
    (match literal_asts lit with
     | [ single ] -> single
     | asts -> L_clause (List.map asts ~f:(fun ast -> Should, ast)))
  | U_clause children ->
    L_clause
      (List.map children ~f:(fun (occur, ast) ->
         Option.value occur ~default:Should, to_logical ast))
;;

let rec all_negative = function
  | L_term _ | L_phrase _ -> false
  | L_clause children ->
    List.for_all children ~f:(fun (occur, child) ->
      equal_occur occur Must_not || all_negative child)
;;

let rec simplify = function
  | (L_term _ | L_phrase _) as leaf -> leaf
  | L_clause clauses ->
    L_clause
      (List.concat_map clauses ~f:(fun (occur, sub) ->
         match simplify sub with
         | L_clause sub_clauses
           when (equal_occur occur Should || equal_occur occur Must)
                && List.for_all sub_clauses ~f:(fun (o, _) -> equal_occur o occur) ->
           sub_clauses
         | simplified -> [ occur, simplified ]))
;;

(* [trim_ast] followed by [convert_to_query]. *)
let rec convert = function
  | L_term (field, term) -> Some (Term { field; term })
  | L_phrase (field, terms) -> Some (Phrase { field; terms })
  | L_clause children ->
    (match
       List.filter_map children ~f:(fun (occur, child) ->
         Option.map (convert child) ~f:(fun q -> occur, q))
     with
     | [] -> None
     | clauses ->
       (* [BooleanQuery::new]: 1 if there is a should clause and no other kind. *)
       let minimum_should_match =
         match
           List.find clauses ~f:(fun (occur, _) -> not (equal_occur occur Should))
         with
         | Some _ -> 0
         | None -> 1
       in
       Some (Boolean { clauses; minimum_should_match }))
;;

let parse s =
  match parse_user_ast s with
  | exception Syntax_error -> Error (sprintf "Syntax Error: %s" s)
  | exception Unsupported what -> Error (sprintf "unsupported query syntax: %s" what)
  | user_ast ->
    let logical = to_logical (rewrite user_ast) in
    let empty =
      match logical with
      | L_clause [] -> true
      | L_clause _ | L_term _ | L_phrase _ -> false
    in
    if (not empty) && all_negative logical
    then Error "Invalid query: Only excluding terms given"
    else Ok (Option.value (convert (simplify logical)) ~default:Empty)
;;

let rec terms_on q field =
  match q with
  | Term { field = f; term } -> if equal_field f field then [ term ] else []
  | Phrase { field = f; terms } ->
    if equal_field f field then List.map terms ~f:snd else []
  | Boolean { clauses; _ } -> List.concat_map clauses ~f:(fun (_, q) -> terms_on q field)
  | Empty -> []
;;

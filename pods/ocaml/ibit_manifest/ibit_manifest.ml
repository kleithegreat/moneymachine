type code =
  { rev : string
  ; target : string
  ; dirty : bool
  }

type input =
  { path : string
  ; sha256 : string
  ; bytes : int
  ; license : string
  ; first_ms : int
  ; last_ms : int
  }

type kind =
  | Code
  | Inputs
  | Config
  | Calendar
  | Events
  | Policies
  | Matches
  | Exclusions
  | Design

let kinds =
  [ Code; Inputs; Config; Calendar; Events; Policies; Matches; Exclusions; Design ]
;;

let kind_name = function
  | Code -> "code"
  | Inputs -> "inputs"
  | Config -> "config"
  | Calendar -> "calendar"
  | Events -> "events"
  | Policies -> "policies"
  | Matches -> "matches"
  | Exclusions -> "exclusions"
  | Design -> "design"
;;

let kind_of_name n = List.find_opt (fun k -> kind_name k = n) kinds

type row = string list

let int_cell = string_of_int
let float_cell x = if Float.is_finite x then Some (Printf.sprintf "%h" x) else None

type t =
  { code : code
  ; inputs : input list
  ; sections : (kind * row list) list (* every kind, in [kinds] order *)
  }

type error =
  | Bad_rev of string
  | Bad_target of string
  | Dirty_tree
  | Bad_sha256 of string
  | Missing_license of string
  | Bad_bytes of string
  | Bad_span of string
  | Protected_input of string
  | Duplicate_input of string
  | Missing_section of kind
  | Repeated_section of kind
  | Reserved_section of kind

let error_name = function
  | Bad_rev r -> Printf.sprintf "bad_rev %S" r
  | Bad_target t -> Printf.sprintf "bad_target %S" t
  | Dirty_tree -> "dirty_tree"
  | Bad_sha256 p -> Printf.sprintf "bad_sha256 %s" p
  | Missing_license p -> Printf.sprintf "missing_license %s" p
  | Bad_bytes p -> Printf.sprintf "bad_bytes %s" p
  | Bad_span p -> Printf.sprintf "bad_span %s" p
  | Protected_input p -> Printf.sprintf "protected_input %s" p
  | Duplicate_input p -> Printf.sprintf "duplicate_input %s" p
  | Missing_section k -> "missing_section " ^ kind_name k
  | Repeated_section k -> "repeated_section " ^ kind_name k
  | Reserved_section k -> "reserved_section " ^ kind_name k
;;

let is_lower_hex n s =
  String.length s = n
  && String.for_all (fun c -> (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) s
;;

(* A Git-filtered flake reference: ".#attr" with no path component, in visible ASCII with
   no backslash, so the rendered row needs no escape and cannot hide a line break. *)
let good_target t =
  String.length t > 2
  && String.sub t 0 2 = ".#"
  && String.for_all (fun c -> c > ' ' && c <= '~' && c <> '/' && c <> ':' && c <> '\\') t
;;

let code_errors c =
  List.concat
    [ (if is_lower_hex 40 c.rev then [] else [ Bad_rev c.rev ])
    ; (if good_target c.target then [] else [ Bad_target c.target ])
    ; (if c.dirty then [ Dirty_tree ] else [])
    ]
;;

let input_errors i =
  List.concat
    [ (if is_lower_hex 64 i.sha256 then [] else [ Bad_sha256 i.path ])
    ; (if String.trim i.license = "" then [ Missing_license i.path ] else [])
    ; (if i.bytes < 0 then [ Bad_bytes i.path ] else [])
    ; (if i.first_ms < 0 || i.first_ms > i.last_ms then [ Bad_span i.path ] else [])
    ; (if i.last_ms >= Hl_flow_shock.embargo_ms then [ Protected_input i.path ] else [])
    ]
;;

let code_rows c = [ [ c.rev; c.target ] ]

let input_rows is =
  List.map
    (fun i ->
       [ i.path
       ; i.sha256
       ; int_cell i.bytes
       ; i.license
       ; int_cell i.first_ms
       ; int_cell i.last_ms
       ])
    is
;;

let make code inputs given =
  let inputs = List.sort (fun a b -> compare a.path b.path) inputs in
  let rec dups = function
    | a :: (b :: _ as tl) ->
      if a.path = b.path then Duplicate_input a.path :: dups tl else dups tl
    | _ -> []
  in
  let count k = List.length (List.filter (fun (k', _) -> k' = k) given) in
  let section_errors =
    List.concat_map
      (fun k ->
         match k, count k with
         | (Code | Inputs), 0 -> []
         | (Code | Inputs), _ -> [ Reserved_section k ]
         | _, 0 -> [ Missing_section k ]
         | _, 1 -> []
         | _, _ -> [ Repeated_section k ])
      kinds
  in
  let errors =
    code_errors code @ List.concat_map input_errors inputs @ dups inputs @ section_errors
  in
  if errors <> []
  then Error errors
  else (
    let sections =
      List.map
        (fun k ->
           match k with
           | Code -> k, code_rows code
           | Inputs -> k, input_rows inputs
           | _ -> k, List.assoc k given)
        kinds
    in
    Ok { code; inputs; sections })
;;

let code t = t.code
let inputs t = t.inputs
let rows t k = List.assoc k t.sections
let format_line = "mm-ibit-manifest/1"

let escape s =
  let b = Buffer.create (String.length s) in
  String.iter
    (function
      | '%' -> Buffer.add_string b "%25"
      | '\t' -> Buffer.add_string b "%09"
      | '\r' -> Buffer.add_string b "%0D"
      | '\n' -> Buffer.add_string b "%0A"
      | c -> Buffer.add_char b c)
    s;
  Buffer.contents b
;;

(* ">" alone is the empty row; "> " then tab-separated cells otherwise, so [[]] and
   [[""]] render differently. *)
let render_row = function
  | [] -> ">\n"
  | cells -> "> " ^ String.concat "\t" (List.map escape cells) ^ "\n"
;;

let render_section (k, rs) =
  Printf.sprintf "section %s %d\n" (kind_name k) (List.length rs)
  ^ String.concat "" (List.map render_row rs)
;;

let sha s = Digestif.SHA256.(to_hex (digest_string s))

let section_digests t =
  List.map (fun (k, rs) -> k, sha (render_section (k, rs))) t.sections
;;

let digest_of_sections ds =
  sha
    (format_line
     ^ "\n"
     ^ String.concat "" (List.map (fun (k, d) -> kind_name k ^ " " ^ d ^ "\n") ds))
;;

let digest t = digest_of_sections (section_digests t)
let render t = format_line ^ "\n" ^ String.concat "" (List.map render_section t.sections)

type frozen =
  { whole : string
  ; parts : (kind * string) list
  }

let freeze t =
  let parts = section_digests t in
  { whole = digest_of_sections parts; parts }
;;

let frozen_digest f = f.whole

let verify f t =
  let now = section_digests t in
  match List.filter (fun (k, d) -> List.assoc k f.parts <> d) now with
  | [] -> Ok ()
  | changed -> Error (List.map fst changed)
;;

(* ---- parsing ---- *)

let unescape s =
  let n = String.length s in
  let b = Buffer.create n in
  let rec go i =
    if i >= n
    then Ok (Buffer.contents b)
    else if s.[i] <> '%'
    then (
      Buffer.add_char b s.[i];
      go (i + 1))
    else if i + 2 >= n
    then Error "truncated escape"
    else (
      match String.sub s i 3 with
      | "%25" ->
        Buffer.add_char b '%';
        go (i + 3)
      | "%09" ->
        Buffer.add_char b '\t';
        go (i + 3)
      | "%0D" ->
        Buffer.add_char b '\r';
        go (i + 3)
      | "%0A" ->
        Buffer.add_char b '\n';
        go (i + 3)
      | e -> Error ("unknown escape " ^ e))
  in
  go 0
;;

let ( let* ) = Result.bind

let parse_row line =
  if line = ">"
  then Ok []
  else if String.length line >= 2 && String.sub line 0 2 = "> "
  then (
    let cells = String.split_on_char '\t' (String.sub line 2 (String.length line - 2)) in
    List.fold_right
      (fun c acc ->
         let* acc = acc in
         let* c = unescape c in
         Ok (c :: acc))
      cells
      (Ok []))
  else Error ("not a row: " ^ line)
;;

(* Canonical decimal only: the spelling {!int_cell} renders, so no two texts parse to the
   same manifest. Rejects [0x1], [+1], [01], [-0] and [1_0]. *)
let int_of s =
  match int_of_string_opt s with
  | Some v when int_cell v = s -> Ok v
  | _ -> Error ("not a canonical decimal integer: " ^ s)
;;

let parse text =
  match String.split_on_char '\n' text with
  | first :: lines when first = format_line ->
    let rec take n lines acc =
      if n = 0
      then Ok (List.rev acc, lines)
      else (
        match lines with
        | l :: tl ->
          let* r = parse_row l in
          take (n - 1) tl (r :: acc)
        | [] -> Error "truncated section")
    in
    let rec sections expected lines acc =
      match expected, lines with
      | [], [ "" ] -> Ok (List.rev acc)
      | [], _ -> Error "trailing text"
      | k :: ks, l :: tl ->
        (match String.split_on_char ' ' l with
         | [ "section"; name; n ] when kind_of_name name = Some k ->
           let* n = int_of n in
           if n < 0
           then Error "negative row count"
           else
             let* rs, rest = take n tl [] in
             sections ks rest ((k, rs) :: acc)
         | _ -> Error ("expected section " ^ kind_name k))
      | _ :: _, [] -> Error "missing section"
    in
    let* secs = sections kinds lines [] in
    let* code =
      match List.assoc Code secs with
      | [ [ rev; target ] ] -> Ok { rev; target; dirty = false }
      | _ -> Error "malformed code section"
    in
    let* inputs =
      List.fold_right
        (fun r acc ->
           let* acc = acc in
           match r with
           | [ path; sha256; bytes; license; first_ms; last_ms ] ->
             let* bytes = int_of bytes in
             let* first_ms = int_of first_ms in
             let* last_ms = int_of last_ms in
             Ok ({ path; sha256; bytes; license; first_ms; last_ms } :: acc)
           | _ -> Error "malformed input row")
        (List.assoc Inputs secs)
        (Ok [])
    in
    let given = List.filter (fun (k, _) -> k <> Code && k <> Inputs) secs in
    (match make code inputs given with
     | Error es -> Error (String.concat "; " (List.map error_name es))
     | Ok t ->
       (* Inputs must already be in canonical (sorted) order: anything else is not a
          rendering of a manifest. *)
       if input_rows t.inputs = List.assoc Inputs secs
       then Ok t
       else Error "inputs not in canonical order")
  | _ -> Error "not an IBIT manifest"
;;

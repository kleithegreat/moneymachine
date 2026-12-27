(* JSON text as Python's [json.dumps(v, separators=(",", ":"))] writes it, with [ensure_ascii]: the
   day-file rows stay byte-compatible with the rows ingest/live.py wrote. *)

let escape_char buf c =
  match c with
  | '"' -> Buffer.add_string buf "\\\""
  | '\\' -> Buffer.add_string buf "\\\\"
  | '\n' -> Buffer.add_string buf "\\n"
  | '\r' -> Buffer.add_string buf "\\r"
  | '\t' -> Buffer.add_string buf "\\t"
  | '\b' -> Buffer.add_string buf "\\b"
  | '\012' -> Buffer.add_string buf "\\f"
  | c -> Printf.bprintf buf "\\u%04x" (Char.code c)
;;

let add_utf16 buf u =
  if u < 0x10000
  then Printf.bprintf buf "\\u%04x" u
  else (
    let v = u - 0x10000 in
    Printf.bprintf buf "\\u%04x\\u%04x" (0xD800 lor (v lsr 10)) (0xDC00 lor (v land 0x3FF)))
;;

(* Python strings are Unicode; a byte sequence that is not UTF-8 is written as U+FFFD, as Python's
   [errors="replace"] decoding would have made it. *)
let add_string buf s =
  Buffer.add_char buf '"';
  let n = String.length s in
  let rec go i =
    if i < n
    then (
      let c = s.[i] in
      if c >= ' ' && c <= '~' && c <> '"' && c <> '\\'
      then (
        Buffer.add_char buf c;
        go (i + 1))
      else if Char.code c < 0x80
      then (
        escape_char buf c;
        go (i + 1))
      else (
        let d = String.get_utf_8_uchar s i in
        let len = Uchar.utf_decode_length d in
        add_utf16 buf (Uchar.to_int (Uchar.utf_decode_uchar d));
        go (i + len)))
  in
  go 0;
  Buffer.add_char buf '"'
;;

let rec add buf (v : Yojson.Safe.t) =
  match v with
  | `Null -> Buffer.add_string buf "null"
  | `Bool b -> Buffer.add_string buf (if b then "true" else "false")
  | `Int i -> Buffer.add_string buf (string_of_int i)
  | `Intlit s -> Buffer.add_string buf s
  | `String s -> add_string buf s
  | `Float _ -> invalid_arg "Pyjson: floats are not written by the recorders"
  | `List l ->
    Buffer.add_char buf '[';
    List.iteri
      (fun i x ->
         if i > 0 then Buffer.add_char buf ',';
         add buf x)
      l;
    Buffer.add_char buf ']'
  | `Assoc kv ->
    Buffer.add_char buf '{';
    List.iteri
      (fun i (k, x) ->
         if i > 0 then Buffer.add_char buf ',';
         add_string buf k;
         Buffer.add_char buf ':';
         add buf x)
      kv;
    Buffer.add_char buf '}'
;;

let to_string v =
  let buf = Buffer.create 256 in
  add buf v;
  Buffer.contents buf
;;

(* Python's [repr] of a list of strings, as [print] shows it. *)
let repr_string s =
  let q = if String.contains s '\'' && not (String.contains s '"') then '"' else '\'' in
  let buf = Buffer.create (String.length s + 2) in
  Buffer.add_char buf q;
  String.iter
    (fun c ->
       match c with
       | '\\' -> Buffer.add_string buf "\\\\"
       | '\n' -> Buffer.add_string buf "\\n"
       | '\r' -> Buffer.add_string buf "\\r"
       | '\t' -> Buffer.add_string buf "\\t"
       | c when c = q -> Printf.bprintf buf "\\%c" c
       | c when Char.code c < 0x20 || c = '\127' ->
         Printf.bprintf buf "\\x%02x" (Char.code c)
       | c -> Buffer.add_char buf c)
    s;
  Buffer.add_char buf q;
  Buffer.contents buf
;;

let repr_list l = "[" ^ String.concat ", " (List.map repr_string l) ^ "]"

(* Python's [repr] of a float: the shortest of 15, 16 or 17 digits that reads back the same. *)
let repr_float f =
  if Float.is_nan f
  then "nan"
  else if Float.is_integer f && Float.abs f < 1e16
  then Printf.sprintf "%.1f" f
  else if f = Float.infinity
  then "inf"
  else if f = Float.neg_infinity
  then "-inf"
  else (
    let s =
      List.find
        (fun s -> float_of_string s = f)
        [ Printf.sprintf "%.15g" f; Printf.sprintf "%.16g" f; Printf.sprintf "%.17g" f ]
    in
    if String.contains s '.' || String.contains s 'e' then s else s ^ ".0")
;;

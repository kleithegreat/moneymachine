open Core

let decode_utf8 s =
  let n = String.length s in
  let byte i = Char.to_int s.[i] in
  let cont i = i < n && byte i land 0xC0 = 0x80 in
  let bad () = invalid_arg "invalid UTF-8 in a string bound for JSON" in
  let rec go i acc =
    if i >= n
    then List.rev acc
    else (
      let c = byte i in
      if c < 0x80
      then go (i + 1) (c :: acc)
      else if c land 0xE0 = 0xC0 && cont (i + 1)
      then (
        let cp = ((c land 0x1F) lsl 6) lor (byte (i + 1) land 0x3F) in
        if cp < 0x80 then bad ();
        go (i + 2) (cp :: acc))
      else if c land 0xF0 = 0xE0 && cont (i + 1) && cont (i + 2)
      then (
        let cp =
          ((c land 0x0F) lsl 12)
          lor ((byte (i + 1) land 0x3F) lsl 6)
          lor (byte (i + 2) land 0x3F)
        in
        if cp < 0x800 || (cp >= 0xD800 && cp <= 0xDFFF) then bad ();
        go (i + 3) (cp :: acc))
      else if c land 0xF8 = 0xF0 && cont (i + 1) && cont (i + 2) && cont (i + 3)
      then (
        let cp =
          ((c land 0x07) lsl 18)
          lor ((byte (i + 1) land 0x3F) lsl 12)
          lor ((byte (i + 2) land 0x3F) lsl 6)
          lor (byte (i + 3) land 0x3F)
        in
        if cp < 0x10000 || cp > 0x10FFFF then bad ();
        go (i + 4) (cp :: acc))
      else bad ())
  in
  go 0 []
;;

let json_string s =
  let buf = Buffer.create (String.length s + 2) in
  Buffer.add_char buf '"';
  List.iter (decode_utf8 s) ~f:(fun cp ->
    match cp with
    | 0x22 -> Buffer.add_string buf "\\\""
    | 0x5C -> Buffer.add_string buf "\\\\"
    | 0x0A -> Buffer.add_string buf "\\n"
    | 0x0D -> Buffer.add_string buf "\\r"
    | 0x09 -> Buffer.add_string buf "\\t"
    | 0x08 -> Buffer.add_string buf "\\b"
    | 0x0C -> Buffer.add_string buf "\\f"
    | cp when cp >= 0x20 && cp <= 0x7E -> Buffer.add_char buf (Char.of_int_exn cp)
    | cp when cp < 0x10000 -> Buffer.add_string buf (sprintf "\\u%04x" cp)
    | cp ->
      let v = cp - 0x10000 in
      Buffer.add_string
        buf
        (sprintf "\\u%04x\\u%04x" (0xD800 lor (v lsr 10)) (0xDC00 lor (v land 0x3FF))));
  Buffer.add_char buf '"';
  Buffer.contents buf
;;

let json_string_list l = "[" ^ String.concat ~sep:", " (List.map l ~f:json_string) ^ "]"

let json_string_dict ?(sort_keys = false) pairs =
  let pairs =
    if sort_keys
    then List.stable_sort pairs ~compare:(fun (a, _) (b, _) -> String.compare a b)
    else pairs
  in
  "{"
  ^ String.concat
      ~sep:", "
      (List.map pairs ~f:(fun (k, v) -> json_string k ^ ": " ^ json_string v))
  ^ "}"
;;

let float_repr f =
  if Float.is_nan f
  then "nan"
  else if Float.is_inf f
  then if Float.( > ) f 0.0 then "inf" else "-inf"
  else (
    (* Shortest %e form that round-trips, then CPython's repr layout. *)
    let e =
      List.find_map_exn (List.range 0 17 ~stop:`inclusive) ~f:(fun p ->
        let s = sprintf "%.*e" p f in
        if Float.equal (Float.of_string s) f then Some s else None)
    in
    let neg = String.is_prefix e ~prefix:"-" in
    let e = if neg then String.drop_prefix e 1 else e in
    let mantissa, exp =
      match String.lsplit2 e ~on:'e' with
      | Some (m, x) -> m, Int.of_string x
      | None -> e, 0
    in
    let digits = String.filter mantissa ~f:Char.is_digit in
    let digits =
      let d = String.rstrip digits ~drop:(Char.equal '0') in
      if String.is_empty d then "0" else d
    in
    let decpt = exp + 1 in
    let nd = String.length digits in
    let body =
      if Float.equal f 0.0
      then "0.0"
      else if decpt > -4 && decpt <= 16
      then
        if decpt <= 0
        then "0." ^ String.make (-decpt) '0' ^ digits
        else if decpt >= nd
        then digits ^ String.make (decpt - nd) '0' ^ ".0"
        else String.prefix digits decpt ^ "." ^ String.drop_prefix digits decpt
      else (
        let m =
          if nd = 1
          then digits
          else String.prefix digits 1 ^ "." ^ String.drop_prefix digits 1
        in
        let x = decpt - 1 in
        sprintf "%se%s%02d" m (if x < 0 then "-" else "+") (Int.abs x))
    in
    if neg then "-" ^ body else body)
;;

let str_repr s =
  let quote = if String.mem s '\'' && not (String.mem s '"') then '"' else '\'' in
  let buf = Buffer.create (String.length s + 2) in
  Buffer.add_char buf quote;
  String.iter s ~f:(fun c ->
    match c with
    | '\\' -> Buffer.add_string buf "\\\\"
    | '\n' -> Buffer.add_string buf "\\n"
    | '\r' -> Buffer.add_string buf "\\r"
    | '\t' -> Buffer.add_string buf "\\t"
    | c when Char.equal c quote ->
      Buffer.add_char buf '\\';
      Buffer.add_char buf c
    | c when Char.to_int c < 0x20 || Char.to_int c = 0x7F ->
      Buffer.add_string buf (sprintf "\\x%02x" (Char.to_int c))
    | c -> Buffer.add_char buf c);
  Buffer.add_char buf quote;
  Buffer.contents buf
;;

let dict_of_pairs pairs =
  List.fold pairs ~init:[] ~f:(fun acc (k, v) ->
    if List.Assoc.mem acc k ~equal:String.equal
    then List.map acc ~f:(fun (k', v') -> if String.equal k k' then k', v else k', v')
    else acc @ [ k, v ])
;;

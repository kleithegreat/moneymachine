(* The request target httpx 0.28 sends for [httpx.URL(url).copy_merge_params(params)], which
   ingest/datalayer.py asks for on every poll: the query is parsed as [urllib.parse.parse_qsl] parses it
   (keeping blank values) and written again as [urlencode] writes it, with the new parameters merged in.
   Five declared feeds' targets differ from their declared bytes because of it (CFTC's three, openFDA,
   EIA's storage series); the port sends what the Python sends. *)

let hex c = "0123456789ABCDEF".[c]

let unhex = function
  | '0' .. '9' as c -> Some (Char.code c - 48)
  | 'a' .. 'f' as c -> Some (Char.code c - 87)
  | 'A' .. 'F' as c -> Some (Char.code c - 55)
  | _ -> None
;;

(* [urllib.parse.unquote_plus]: '+' is a space, a valid %XX a byte, and the bytes are read as UTF-8 with
   each invalid sequence replaced by U+FFFD. *)
let unquote_plus s =
  let b = Buffer.create (String.length s) in
  let n = String.length s in
  let rec go i =
    if i < n
    then (
      match s.[i] with
      | '+' ->
        Buffer.add_char b ' ';
        go (i + 1)
      | '%' when i + 2 < n ->
        (match unhex s.[i + 1], unhex s.[i + 2] with
         | Some h, Some l ->
           Buffer.add_char b (Char.chr ((h * 16) + l));
           go (i + 3)
         | _ ->
           Buffer.add_char b '%';
           go (i + 1))
      | c ->
        Buffer.add_char b c;
        go (i + 1))
  in
  go 0;
  let raw = Buffer.contents b in
  let out = Buffer.create (String.length raw) in
  let rec fix i =
    if i < String.length raw
    then (
      let d = String.get_utf_8_uchar raw i in
      Buffer.add_utf_8_uchar out (Uchar.utf_decode_uchar d);
      fix (i + Uchar.utf_decode_length d))
  in
  fix 0;
  Buffer.contents out
;;

(* [urllib.parse.quote_plus] with its default safe set: letters, digits and "_.-~" stay, a space is '+'. *)
let quote_plus s =
  let b = Buffer.create (String.length s * 3) in
  String.iter
    (fun c ->
       match c with
       | 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '.' | '-' | '~' ->
         Buffer.add_char b c
       | ' ' -> Buffer.add_char b '+'
       | c ->
         Buffer.add_char b '%';
         Buffer.add_char b (hex (Char.code c lsr 4));
         Buffer.add_char b (hex (Char.code c land 15)))
    s;
  Buffer.contents b
;;

(* [parse_qsl(query, keep_blank_values=True)]. *)
let parse_qsl query =
  String.split_on_char '&' query
  |> List.filter_map (fun pair ->
    if pair = ""
    then None
    else (
      match String.index_opt pair '=' with
      | Some i ->
        Some
          ( unquote_plus (String.sub pair 0 i)
          , unquote_plus (String.sub pair (i + 1) (String.length pair - i - 1)) )
      | None -> Some (unquote_plus pair, "")))
;;

let urlencode pairs =
  String.concat "&" (List.map (fun (k, v) -> quote_plus k ^ "=" ^ quote_plus v) pairs)
;;

(* httpx keeps a query as an ordered map from each name to all its values, so repeated names are written
   together, at their first place; a merged parameter replaces every value of its name. *)
let group pairs =
  List.fold_left
    (fun acc (k, v) ->
       if List.mem_assoc k acc
       then List.map (fun (k', vs) -> if k' = k then k', vs @ [ v ] else k', vs) acc
       else acc @ [ k, [ v ] ])
    []
    pairs
;;

(* [url] with [params] merged into its query. A URL with no query and no parameters is unchanged. *)
let merge_params url params =
  let base, frag =
    match String.index_opt url '#' with
    | Some i -> String.sub url 0 i, String.sub url i (String.length url - i)
    | None -> url, ""
  in
  let path, query =
    match String.index_opt base '?' with
    | Some i ->
      String.sub base 0 i, Some (String.sub base (i + 1) (String.length base - i - 1))
    | None -> base, None
  in
  let merged =
    List.fold_left
      (fun acc (k, v) ->
         if List.mem_assoc k acc
         then List.map (fun (k', vs) -> if k' = k then k', [ v ] else k', vs) acc
         else acc @ [ k, [ v ] ])
      (group (Option.fold ~none:[] ~some:parse_qsl query))
      params
    |> List.concat_map (fun (k, vs) -> List.map (fun v -> k, v) vs)
  in
  match query, merged with
  | None, [] -> url
  | _, [] -> path ^ frag
  | _ -> path ^ "?" ^ urlencode merged ^ frag
;;

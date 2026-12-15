open Core

let json_loads s =
  match Yojson.Safe.from_string s with
  | v -> Some v
  | exception (Yojson.Json_error _ | End_of_file) -> None
;;

(* Expected continuation range after each lead byte (Unicode Table 3-7). *)
let utf8_tail ~surrogates c =
  if c >= 0xC2 && c <= 0xDF
  then Some [ 0x80, 0xBF ]
  else if c = 0xE0
  then Some [ 0xA0, 0xBF; 0x80, 0xBF ]
  else if c = 0xED
  then Some [ (0x80, if surrogates then 0xBF else 0x9F); 0x80, 0xBF ]
  else if c >= 0xE1 && c <= 0xEF
  then Some [ 0x80, 0xBF; 0x80, 0xBF ]
  else if c = 0xF0
  then Some [ 0x90, 0xBF; 0x80, 0xBF; 0x80, 0xBF ]
  else if c >= 0xF1 && c <= 0xF3
  then Some [ 0x80, 0xBF; 0x80, 0xBF; 0x80, 0xBF ]
  else if c = 0xF4
  then Some [ 0x80, 0x8F; 0x80, 0xBF; 0x80, 0xBF ]
  else None
;;

(* Scan [s], calling [ok pos len] for each well-formed character and
   [bad pos len] for each maximal ill-formed subsequence. *)
let scan_utf8 ~surrogates s ~ok ~bad =
  let n = String.length s in
  let byte i = Char.to_int s.[i] in
  let rec go i =
    if i < n
    then (
      let c = byte i in
      if c < 0x80
      then (
        ok i 1;
        go (i + 1))
      else (
        match utf8_tail ~surrogates c with
        | None ->
          bad i 1;
          go (i + 1)
        | Some ranges ->
          let rec take j = function
            | [] -> `Complete j
            | (lo, hi) :: rest ->
              if j < n && byte j >= lo && byte j <= hi then take (j + 1) rest else `Cut j
          in
          (match take (i + 1) ranges with
           | `Complete j ->
             ok i (j - i);
             go j
           | `Cut j ->
             bad i (j - i);
             go j)))
  in
  go 0
;;

let valid_utf8 ~surrogates s =
  let fine = ref true in
  scan_utf8 ~surrogates s ~ok:(fun _ _ -> ()) ~bad:(fun _ _ -> fine := false);
  !fine
;;

let decode_replace s =
  let buf = Buffer.create (String.length s) in
  scan_utf8
    ~surrogates:false
    s
    ~ok:(fun pos len -> Buffer.add_substring buf s ~pos ~len)
    ~bad:(fun _ _ -> Buffer.add_string buf "\xEF\xBF\xBD");
  Buffer.contents buf
;;

let take_codepoints n s =
  let count = ref 0 in
  let stop = ref (String.length s) in
  String.iteri s ~f:(fun i c ->
    if Char.to_int c land 0xC0 <> 0x80
    then (
      if !count = n && i < !stop then stop := i;
      incr count));
  if !count <= n then s else String.prefix s !stop
;;

let json_loads_bytes s =
  let s = Option.value (String.chop_prefix s ~prefix:"\xEF\xBB\xBF") ~default:s in
  if valid_utf8 ~surrogates:true s then json_loads s else None
;;

let get key = function
  | `Assoc kvs ->
    List.fold kvs ~init:None ~f:(fun acc (k, v) ->
      if String.equal k key then Some v else acc)
  | _ -> None
;;

let mem key = function
  | `Assoc kvs -> List.exists kvs ~f:(fun (k, _) -> String.equal k key)
  | _ -> false
;;

let is_dict = function
  | `Assoc _ -> true
  | _ -> false
;;

let truthy = function
  | `Null | `Bool false | `Int 0 | `String "" | `List [] | `Assoc [] -> false
  | `Float f -> not Float.(f = 0.)
  | _ -> true
;;

let rec repr : Yojson.Safe.t -> string = function
  | `Null -> "None"
  | `Bool true -> "True"
  | `Bool false -> "False"
  | `Int n -> Int.to_string n
  | `Intlit s -> s
  | `Float f -> Pyfmt.float_repr f
  | `String s -> Pyfmt.str_repr s
  | `List l -> "[" ^ String.concat ~sep:", " (List.map l ~f:repr) ^ "]"
  | `Assoc kvs ->
    "{"
    ^ String.concat
        ~sep:", "
        (List.map (Pyfmt.dict_of_pairs kvs) ~f:(fun (k, v) ->
           Pyfmt.str_repr k ^ ": " ^ repr v))
    ^ "}"
;;

let str = function
  | `String s -> s
  | v -> repr v
;;

let equals_int v n =
  match v with
  | `Int m -> m = n
  | `Float f -> Float.(f = of_int n)
  | `Bool b -> Bool.to_int b = n
  | _ -> false
;;

(* ASCII characters that [str.isspace] accepts. *)
let is_space c =
  match c with
  | ' ' | '\t' | '\n' | '\011' | '\012' | '\r' | '\028' .. '\031' -> true
  | _ -> false
;;

(* [float(str)]: the decimal grammar with PEP 515 underscores between digits,
   or a signed inf/infinity/nan. *)
let float_of_string raw =
  let s = String.strip ~drop:is_space raw in
  let n = String.length s in
  let buf = Buffer.create n in
  let digits i =
    (* digit (["_"] digit)*, returning the index after it. *)
    let rec more i =
      if i < n && Char.is_digit s.[i]
      then (
        Buffer.add_char buf s.[i];
        more (i + 1))
      else if i + 1 < n && Char.equal s.[i] '_' && Char.is_digit s.[i + 1]
      then more (i + 1)
      else i
    in
    if i < n && Char.is_digit s.[i] then Some (more i) else None
  in
  let sign, i =
    if n > 0 && (Char.equal s.[0] '+' || Char.equal s.[0] '-')
    then (
      Buffer.add_char buf s.[0];
      String.of_char s.[0], 1)
    else "", 0
  in
  let rest = String.lowercase (String.drop_prefix s i) in
  if List.mem [ "inf"; "infinity" ] rest ~equal:String.equal
  then Some (if String.equal sign "-" then Float.neg_infinity else Float.infinity)
  else if String.equal rest "nan"
  then Some Float.nan
  else (
    let mantissa =
      match digits i with
      | Some j when j < n && Char.equal s.[j] '.' ->
        Buffer.add_char buf '.';
        Some (Option.value (digits (j + 1)) ~default:(j + 1))
      | Some j -> Some j
      | None when i < n && Char.equal s.[i] '.' ->
        Buffer.add_string buf "0.";
        digits (i + 1)
      | None -> None
    in
    let finish =
      match mantissa with
      | Some j when j < n && (Char.equal s.[j] 'e' || Char.equal s.[j] 'E') ->
        Buffer.add_char buf 'e';
        let j =
          if j + 1 < n && (Char.equal s.[j + 1] '+' || Char.equal s.[j + 1] '-')
          then (
            Buffer.add_char buf s.[j + 1];
            j + 2)
          else j + 1
        in
        digits j
      | other -> other
    in
    match finish with
    | Some j when j = n -> Some (Float.of_string (Buffer.contents buf))
    | _ -> None)
;;

let float_of_value : Yojson.Safe.t -> float option = function
  | `Int n -> Some (Float.of_int n)
  | `Intlit s -> Some (Float.of_string s)
  | `Float f -> Some f
  | `Bool b -> Some (if b then 1. else 0.)
  | `String s -> float_of_string s
  | `Null | `List _ | `Assoc _ -> None
;;

let min_datetime =
  Ts.of_civil ~year:1 ~month:1 ~day:1 ~hour:0 ~minute:0 ~second:0 ~micro:0
;;

let max_datetime =
  Ts.of_civil ~year:9999 ~month:12 ~day:31 ~hour:23 ~minute:59 ~second:59 ~micro:999_999
;;

let in_datetime_range t = t >= min_datetime && t <= max_datetime

(* CPython's _PyTime_Round with _PyTime_ROUND_HALF_EVEN. *)
let round_half_even x =
  let r = Float.round x in
  if Float.(abs (x - r) = 0.5) then 2. *. Float.round (x /. 2.) else r
;;

(* CPython's _PyTime_DoubleToDenominator, then the gmtime year check. *)
let fromtimestamp d =
  if Float.is_nan d
  then None
  else (
    let frac, whole = Stdlib.modf d in
    let us = round_half_even (frac *. 1e6) in
    let us, whole =
      if Float.(us >= 1e6)
      then us -. 1e6, whole +. 1.
      else if Float.(us < 0.)
      then us +. 1e6, whole -. 1.
      else us, whole
    in
    if Float.(abs whole > 1e12)
    then None
    else (
      let t = (Float.to_int whole * 1_000_000) + Float.to_int us in
      Option.some_if (in_datetime_range t) t))
;;

let datetime_str t = String.tr ~target:'T' ~replacement:' ' (Ts.to_iso t)

let path_str p =
  let absolute = String.is_prefix p ~prefix:"/" in
  let parts =
    String.split p ~on:'/'
    |> List.filter ~f:(fun s -> not (String.is_empty s || String.equal s "."))
  in
  match absolute, parts with
  | true, _ -> "/" ^ String.concat ~sep:"/" parts
  | false, [] -> "."
  | false, _ -> String.concat ~sep:"/" parts
;;

let path_absolute p =
  if String.is_prefix p ~prefix:"/"
  then path_str p
  else (
    match path_str p with
    | "." -> path_str (Stdlib.Sys.getcwd ())
    | rel -> path_str (Stdlib.Sys.getcwd () ^ "/" ^ rel))
;;

let parent_name p =
  match List.rev (String.split (path_str p) ~on:'/') with
  | _ :: parent :: _ -> parent
  | _ -> ""
;;

let suffix p =
  let name = List.last_exn (String.split (path_str p) ~on:'/') in
  match String.rindex name '.' with
  | Some i when i > 0 && i < String.length name - 1 -> String.drop_prefix name i
  | _ -> ""
;;

let dumps_indent2 v =
  let buf = Buffer.create 256 in
  let rec emit indent : Yojson.Safe.t -> unit = function
    | `Null -> Buffer.add_string buf "null"
    | `Bool b -> Buffer.add_string buf (if b then "true" else "false")
    | `Int n -> Buffer.add_string buf (Int.to_string n)
    | `Intlit s -> Buffer.add_string buf s
    | `Float f -> Buffer.add_string buf (Pyfmt.float_repr f)
    | `String s -> Buffer.add_string buf (Pyfmt.json_string s)
    | `List [] -> Buffer.add_string buf "[]"
    | `Assoc [] -> Buffer.add_string buf "{}"
    | `List items -> block indent '[' ']' items ~f:(emit (indent + 2))
    | `Assoc kvs ->
      block indent '{' '}' kvs ~f:(fun (k, v) ->
        Buffer.add_string buf (Pyfmt.json_string k);
        Buffer.add_string buf ": ";
        emit (indent + 2) v)
  and block : 'a. int -> char -> char -> 'a list -> f:('a -> unit) -> unit =
    fun indent l r items ~f ->
    let pad = String.make (indent + 2) ' ' in
    Buffer.add_char buf l;
    List.iteri items ~f:(fun i item ->
      Buffer.add_string buf (if i = 0 then "\n" else ",\n");
      Buffer.add_string buf pad;
      f item);
    Buffer.add_char buf '\n';
    Buffer.add_string buf (String.make indent ' ');
    Buffer.add_char buf r
  in
  emit 0 v;
  Buffer.contents buf
;;

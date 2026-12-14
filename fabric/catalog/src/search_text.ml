open! Core

let decode s i =
  let n = String.length s in
  let byte k = Char.to_int s.[k] in
  let cont k = k < n && byte k land 0xC0 = 0x80 in
  let c = byte i in
  if c < 0x80
  then c, 1
  else if c >= 0xC2 && c < 0xE0 && cont (i + 1)
  then ((c land 0x1F) lsl 6) lor (byte (i + 1) land 0x3F), 2
  else if c >= 0xE0 && c < 0xF0 && cont (i + 1) && cont (i + 2)
  then (
    let cp =
      ((c land 0x0F) lsl 12)
      lor ((byte (i + 1) land 0x3F) lsl 6)
      lor (byte (i + 2) land 0x3F)
    in
    if cp < 0x800 || (cp >= 0xD800 && cp <= 0xDFFF) then -1, 1 else cp, 3)
  else if c >= 0xF0 && c < 0xF5 && cont (i + 1) && cont (i + 2) && cont (i + 3)
  then (
    let cp =
      ((c land 0x07) lsl 18)
      lor ((byte (i + 1) land 0x3F) lsl 12)
      lor ((byte (i + 2) land 0x3F) lsl 6)
      lor (byte (i + 3) land 0x3F)
    in
    if cp < 0x10000 || cp > 0x10FFFF then -1, 1 else cp, 4)
  else -1, 1
;;

let is_alphanumeric cp =
  if cp < 0x80
  then
    (cp >= Char.to_int 'a' && cp <= Char.to_int 'z')
    || (cp >= Char.to_int 'A' && cp <= Char.to_int 'Z')
    || (cp >= Char.to_int '0' && cp <= Char.to_int '9')
  else (
    let ranges = Search_unicode_tables.alnum_ranges in
    (* Binary search over the [lo; hi] pairs. *)
    let rec go lo hi =
      if lo > hi
      then false
      else (
        let mid = (lo + hi) / 2 in
        if cp < ranges.(2 * mid)
        then go lo (mid - 1)
        else if cp > ranges.((2 * mid) + 1)
        then go (mid + 1) hi
        else true)
    in
    go 0 ((Array.length ranges / 2) - 1))
;;

let is_rust_whitespace cp =
  (cp >= 0x09 && cp <= 0x0D)
  || cp = 0x20
  || cp = 0x85
  || cp = 0xA0
  || cp = 0x1680
  || (cp >= 0x2000 && cp <= 0x200A)
  || cp = 0x2028
  || cp = 0x2029
  || cp = 0x202F
  || cp = 0x205F
  || cp = 0x3000
;;

let is_python_space cp = is_rust_whitespace cp || (cp >= 0x1C && cp <= 0x1F)

let add_lowercase buf cp =
  match List.Assoc.find Search_unicode_tables.lower_multi ~equal:Int.equal cp with
  | Some cps ->
    List.iter cps ~f:(fun c -> Stdlib.Buffer.add_utf_8_uchar buf (Uchar.of_scalar_exn c))
  | None ->
    let runs = Search_unicode_tables.lower_runs in
    let rec find k =
      if k >= Array.length runs
      then cp
      else (
        let lo = runs.(k)
        and hi = runs.(k + 1)
        and step = runs.(k + 2)
        and delta = runs.(k + 3) in
        if cp >= lo && cp <= hi && (cp - lo) mod step = 0 then cp + delta else find (k + 4))
    in
    Stdlib.Buffer.add_utf_8_uchar buf (Uchar.of_scalar_exn (find 0))
;;

let lowercase s =
  if String.for_all s ~f:(fun c -> Char.to_int c < 0x80)
  then String.lowercase s
  else (
    let buf = Buffer.create (String.length s + 8) in
    let rec go i =
      if i < String.length s
      then (
        let cp, len = decode s i in
        (* Tokens only contain alphanumeric, hence valid, code points. *)
        add_lowercase buf cp;
        go (i + len))
    in
    go 0;
    Buffer.contents buf)
;;

type token =
  { text : string
  ; offset_from : int
  ; offset_to : int
  ; position : int
  }

let remove_long_limit = 40

let tokenize s =
  let n = String.length s in
  let tokens = Queue.create () in
  let rec skip i position =
    if i < n
    then (
      let cp, len = decode s i in
      if is_alphanumeric cp then scan i (i + len) position else skip (i + len) position)
  and scan start i position =
    let stop =
      if i >= n
      then true
      else (
        let cp, _ = decode s i in
        not (is_alphanumeric cp))
    in
    if stop
    then (
      if i - start < remove_long_limit
      then
        Queue.enqueue
          tokens
          { text = lowercase (String.sub s ~pos:start ~len:(i - start))
          ; offset_from = start
          ; offset_to = i
          ; position
          };
      skip i (position + 1))
    else (
      let _, len = decode s i in
      scan start (i + len) position)
  in
  skip 0 0;
  Queue.to_array tokens
;;

let strip_by s ~is_space =
  let n = String.length s in
  (* Find the first and last code points that are not spaces. *)
  let rec first i =
    if i >= n
    then n
    else (
      let cp, len = decode s i in
      if is_space cp then first (i + len) else i)
  in
  let start = first 0 in
  let rec last i stop =
    if i >= n
    then stop
    else (
      let cp, len = decode s i in
      last (i + len) (if is_space cp then stop else i + len))
  in
  let stop = last start start in
  String.sub s ~pos:start ~len:(stop - start)
;;

let python_strip s = strip_by s ~is_space:is_python_space

let python_prefix s count =
  let n = String.length s in
  let rec go i k =
    if i >= n || k >= count then i else go (i + snd (decode s i)) (k + 1)
  in
  String.sub s ~pos:0 ~len:(go 0 0)
;;

open Core

let ns_per_s = 1_000_000_000

(* ---- RFC-3339 ---- *)

(* Proleptic Gregorian day number relative to 1970-01-01 (Hinnant's algorithm). *)
let days_from_civil ~y ~m ~d =
  let y = if m <= 2 then y - 1 else y in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let mp = (m + 9) % 12 in
  let doy = (((153 * mp) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

let civil_from_days z =
  let z = z + 719468 in
  let era = (if z >= 0 then z else z - 146096) / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let y = yoe + (era * 400) in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let d = doy - (((153 * mp) + 2) / 5) + 1 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  (if m <= 2 then y + 1 else y), m, d
;;

let is_leap y = (y % 4 = 0 && y % 100 <> 0) || y % 400 = 0

let days_in_month ~y ~m =
  match m with
  | 2 -> if is_leap y then 29 else 28
  | 4 | 6 | 9 | 11 -> 30
  | _ -> 31
;;

let parse_rfc3339 s =
  let len = String.length s in
  let err why = Error (sprintf "bad RFC-3339 timestamp %S: %s" s why) in
  let digits pos n =
    if pos + n > len
    then None
    else (
      let rec go i acc =
        if i = n
        then Some acc
        else (
          match s.[pos + i] with
          | '0' .. '9' as c -> go (i + 1) ((acc * 10) + Char.to_int c - Char.to_int '0')
          | _ -> None)
      in
      go 0 0)
  in
  let at pos c = pos < len && Char.equal s.[pos] c in
  match digits 0 4, digits 5 2, digits 8 2, digits 11 2, digits 14 2, digits 17 2 with
  | Some y, Some mo, Some d, Some h, Some mi, Some sec
    when at 4 '-' && at 7 '-' && (at 10 'T' || at 10 't') && at 13 ':' && at 16 ':' ->
    if mo < 1 || mo > 12
    then err "month"
    else if d < 1 || d > days_in_month ~y ~m:mo
    then err "day"
    else if h > 23 || mi > 59 || sec > 59
    then err "time of day"
    else (
      let pos, frac =
        if at 19 '.'
        then (
          let rec scan i = if i < len && Char.is_digit s.[i] then scan (i + 1) else i in
          let stop = scan 20 in
          let n = stop - 20 in
          if n = 0 || n > 9
          then stop, None
          else (
            match digits 20 n with
            | Some v -> stop, Some (v * Int.pow 10 (9 - n))
            | None -> stop, None))
        else 19, Some 0
      in
      match frac with
      | None -> err "fraction must have 1 to 9 digits"
      | Some frac ->
        let offset =
          if pos = len - 1 && (at pos 'Z' || at pos 'z')
          then Some 0
          else if pos + 6 = len && (at pos '+' || at pos '-') && at (pos + 3) ':'
          then (
            match digits (pos + 1) 2, digits (pos + 4) 2 with
            | Some oh, Some om when oh <= 23 && om <= 59 ->
              let o = ((oh * 60) + om) * 60 in
              Some (if at pos '-' then -o else o)
            | _ -> None)
          else None
        in
        (match offset with
         | None -> err "zone"
         | Some off ->
           let days = days_from_civil ~y ~m:mo ~d in
           let secs = (days * 86400) + (h * 3600) + (mi * 60) + sec - off in
           Ok ((secs * ns_per_s) + frac)))
  | _ -> err "layout"
;;

let format_rfc3339 ns =
  let secs = Int.( /% ) ns ns_per_s in
  let frac = ns % ns_per_s in
  let days = Int.( /% ) secs 86400 in
  let rem = secs % 86400 in
  let y, m, d = civil_from_days days in
  sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d.%09dZ"
    y
    m
    d
    (rem / 3600)
    (rem % 3600 / 60)
    (rem % 60)
    frac
;;

(* ---- MsgPack ---- *)

module Msgpack = struct
  type t =
    | Nil
    | Bool of bool
    | Int of int
    | Float of float
    | Str of string
    | Bin of string
    | Array of t list
    | Map of (t * t) list
    | Ext of int * string
  [@@deriving sexp_of, equal]

  exception Bad of string

  let max_depth = 64

  let decode buf =
    let len = String.length buf in
    let pos = ref 0 in
    let need n =
      if n < 0 || !pos + n > len
      then raise (Bad (sprintf "truncated at byte %d (need %d)" !pos n))
    in
    let u8 () =
      need 1;
      let v = Stdlib.String.get_uint8 buf !pos in
      incr pos;
      v
    in
    let i8 () =
      need 1;
      let v = Stdlib.String.get_int8 buf !pos in
      incr pos;
      v
    in
    let u16 () =
      need 2;
      let v = Stdlib.String.get_uint16_be buf !pos in
      pos := !pos + 2;
      v
    in
    let i16 () =
      need 2;
      let v = Stdlib.String.get_int16_be buf !pos in
      pos := !pos + 2;
      v
    in
    let i32 () =
      need 4;
      let v = Stdlib.Int32.to_int (Stdlib.String.get_int32_be buf !pos) in
      pos := !pos + 4;
      v
    in
    let u32 () = i32 () land 0xFFFF_FFFF in
    let i64 () =
      need 8;
      let v = Stdlib.String.get_int64_be buf !pos in
      pos := !pos + 8;
      v
    in
    let int_of_i64 ~unsigned v =
      let fits =
        if unsigned
        then Int64.(v >= 0L && v <= of_int Int.max_value)
        else Int64.(v >= of_int Int.min_value && v <= of_int Int.max_value)
      in
      if fits
      then Int64.to_int_exn v
      else raise (Bad (sprintf "64-bit integer out of OCaml int range at byte %d" !pos))
    in
    let bytes n =
      need n;
      let v = String.sub buf ~pos:!pos ~len:n in
      pos := !pos + n;
      v
    in
    (* [List.init] runs [f] from the last index down, so read in an explicit loop. *)
    let read_n n f =
      let acc = ref [] in
      for _ = 1 to n do
        acc := f () :: !acc
      done;
      List.rev !acc
    in
    let rec value depth =
      if depth > max_depth then raise (Bad "nesting deeper than 64");
      let b = u8 () in
      if b <= 0x7f
      then Int b
      else if b <= 0x8f
      then map depth (b land 0x0f)
      else if b <= 0x9f
      then array depth (b land 0x0f)
      else if b <= 0xbf
      then Str (bytes (b land 0x1f))
      else if b >= 0xe0
      then Int (b - 0x100)
      else (
        match b with
        | 0xc0 -> Nil
        | 0xc2 -> Bool false
        | 0xc3 -> Bool true
        | 0xc4 ->
          let n = u8 () in
          Bin (bytes n)
        | 0xc5 ->
          let n = u16 () in
          Bin (bytes n)
        | 0xc6 ->
          let n = u32 () in
          Bin (bytes n)
        | 0xc7 ->
          let n = u8 () in
          ext n
        | 0xc8 ->
          let n = u16 () in
          ext n
        | 0xc9 ->
          let n = u32 () in
          ext n
        | 0xca ->
          need 4;
          let bits = Stdlib.String.get_int32_be buf !pos in
          pos := !pos + 4;
          Float (Stdlib.Int32.float_of_bits bits)
        | 0xcb -> Float (Stdlib.Int64.float_of_bits (i64 ()))
        | 0xcc -> Int (u8 ())
        | 0xcd -> Int (u16 ())
        | 0xce -> Int (u32 ())
        | 0xcf -> Int (int_of_i64 ~unsigned:true (i64 ()))
        | 0xd0 -> Int (i8 ())
        | 0xd1 -> Int (i16 ())
        | 0xd2 -> Int (i32 ())
        | 0xd3 -> Int (int_of_i64 ~unsigned:false (i64 ()))
        | 0xd4 -> ext 1
        | 0xd5 -> ext 2
        | 0xd6 -> ext 4
        | 0xd7 -> ext 8
        | 0xd8 -> ext 16
        | 0xd9 ->
          let n = u8 () in
          Str (bytes n)
        | 0xda ->
          let n = u16 () in
          Str (bytes n)
        | 0xdb ->
          let n = u32 () in
          Str (bytes n)
        | 0xdc ->
          let n = u16 () in
          array depth n
        | 0xdd ->
          let n = u32 () in
          array depth n
        | 0xde ->
          let n = u16 () in
          map depth n
        | 0xdf ->
          let n = u32 () in
          map depth n
        | b -> raise (Bad (sprintf "reserved byte 0x%02x at %d" b (!pos - 1))))
    and ext n =
      let ty = i8 () in
      Ext (ty, bytes n)
    and array depth n =
      (* Each element takes at least one byte, so [n] cannot outrun the buffer. *)
      need n;
      Array (read_n n (fun () -> value (depth + 1)))
    and map depth n =
      need (2 * n);
      Map
        (read_n n (fun () ->
           let k = value (depth + 1) in
           let v = value (depth + 1) in
           k, v))
    in
    match value 0 with
    | v when !pos = len -> Ok v
    | _ -> Error (sprintf "%d trailing bytes" (len - !pos))
    | exception Bad why -> Error why
  ;;

  let encode v =
    let b = Stdlib.Buffer.create 64 in
    let u8 x = Stdlib.Buffer.add_uint8 b x in
    let u16 x = Stdlib.Buffer.add_uint16_be b x in
    let u32 x = Stdlib.Buffer.add_int32_be b (Stdlib.Int32.of_int x) in
    let i64 x = Stdlib.Buffer.add_int64_be b (Stdlib.Int64.of_int x) in
    let sized ~small ~small_max ~c8 ~c16 ~c32 n =
      if n <= small_max && small >= 0
      then u8 (small lor n)
      else if n <= 0xff && c8 >= 0
      then (
        u8 c8;
        u8 n)
      else if n <= 0xffff
      then (
        u8 c16;
        u16 n)
      else (
        u8 c32;
        u32 n)
    in
    let rec go = function
      | Nil -> u8 0xc0
      | Bool false -> u8 0xc2
      | Bool true -> u8 0xc3
      | Int n when n >= 0 && n <= 0x7f -> u8 n
      | Int n when n >= -32 && n < 0 -> u8 (n + 0x100)
      | Int n when n > 0 ->
        if n <= 0xff
        then (
          u8 0xcc;
          u8 n)
        else if n <= 0xffff
        then (
          u8 0xcd;
          u16 n)
        else if n <= 0xffff_ffff
        then (
          u8 0xce;
          u32 n)
        else (
          u8 0xcf;
          i64 n)
      | Int n ->
        if n >= -128
        then (
          u8 0xd0;
          Stdlib.Buffer.add_int8 b n)
        else if n >= -32768
        then (
          u8 0xd1;
          Stdlib.Buffer.add_int16_be b n)
        else if n >= -0x8000_0000
        then (
          u8 0xd2;
          u32 n)
        else (
          u8 0xd3;
          i64 n)
      | Float f ->
        u8 0xcb;
        Stdlib.Buffer.add_int64_be b (Stdlib.Int64.bits_of_float f)
      | Str s ->
        sized ~small:0xa0 ~small_max:31 ~c8:0xd9 ~c16:0xda ~c32:0xdb (String.length s);
        Stdlib.Buffer.add_string b s
      | Bin s ->
        sized ~small:(-1) ~small_max:(-1) ~c8:0xc4 ~c16:0xc5 ~c32:0xc6 (String.length s);
        Stdlib.Buffer.add_string b s
      | Array xs ->
        sized ~small:0x90 ~small_max:15 ~c8:(-1) ~c16:0xdc ~c32:0xdd (List.length xs);
        List.iter xs ~f:go
      | Map kvs ->
        sized ~small:0x80 ~small_max:15 ~c8:(-1) ~c16:0xde ~c32:0xdf (List.length kvs);
        List.iter kvs ~f:(fun (k, v) ->
          go k;
          go v)
      | Ext (ty, data) ->
        (match String.length data with
         | 1 -> u8 0xd4
         | 2 -> u8 0xd5
         | 4 -> u8 0xd6
         | 8 -> u8 0xd7
         | 16 -> u8 0xd8
         | n -> sized ~small:(-1) ~small_max:(-1) ~c8:0xc7 ~c16:0xc8 ~c32:0xc9 n);
        Stdlib.Buffer.add_int8 b ty;
        Stdlib.Buffer.add_string b data
    in
    go v;
    Stdlib.Buffer.contents b
  ;;

  let timestamp_ns = function
    | Ext (-1, data) ->
      let get32 pos = Stdlib.Int32.to_int (Stdlib.String.get_int32_be data pos) in
      (match String.length data with
       | 4 -> Ok (get32 0 land 0xFFFF_FFFF * ns_per_s)
       | 8 ->
         let w = Stdlib.String.get_int64_be data 0 in
         let nsec = Int64.to_int_exn (Int64.shift_right_logical w 34) in
         let sec = Int64.to_int_exn (Int64.( land ) w 0x3_FFFF_FFFFL) in
         if nsec >= ns_per_s
         then Error "timestamp64 nanoseconds out of range"
         else Ok ((sec * ns_per_s) + nsec)
       | 12 ->
         let nsec = get32 0 land 0xFFFF_FFFF in
         let sec = Stdlib.String.get_int64_be data 4 in
         if nsec >= ns_per_s
         then Error "timestamp96 nanoseconds out of range"
         else (
           match Int64.to_int sec with
           | Some sec when Int.abs sec < (Int.max_value / ns_per_s) - 1 ->
             Ok ((sec * ns_per_s) + nsec)
           | _ -> Error "timestamp96 seconds out of range")
       | n -> Error (sprintf "timestamp extension of %d bytes" n))
    | v -> Error (sprintf "not a timestamp extension: %s" (Sexp.to_string (sexp_of_t v)))
  ;;

  let timestamp_ext ns =
    let sec = Int.( /% ) ns ns_per_s in
    let nsec = ns % ns_per_s in
    let b = Stdlib.Bytes.create 12 in
    Stdlib.Bytes.set_int32_be b 0 (Stdlib.Int32.of_int nsec);
    Stdlib.Bytes.set_int64_be b 4 (Stdlib.Int64.of_int sec);
    Ext (-1, Stdlib.Bytes.to_string b)
  ;;
end

(* ---- Strict field access shared by both decoders ---- *)

open Result.Let_syntax

let unique_keys keys =
  match List.find_a_dup keys ~compare:String.compare with
  | Some k -> Error (sprintf "duplicate key %S" k)
  | None -> Ok ()
;;

(* ---- Equities SIP (JSON) ---- *)

module Sip = struct
  type trade =
    { symbol : string
    ; id : int
    ; exchange : string
    ; price : float
    ; size : int
    ; conditions : string list
    ; t_ns : int
    ; tape : string
    }
  [@@deriving sexp_of, equal]

  type quote =
    { symbol : string
    ; ask_exchange : string
    ; ask_price : float
    ; ask_size : int
    ; bid_exchange : string
    ; bid_price : float
    ; bid_size : int
    ; conditions : string list
    ; t_ns : int
    ; tape : string
    }
  [@@deriving sexp_of, equal]

  type correction =
    { symbol : string
    ; exchange : string
    ; orig_id : int
    ; orig_price : float
    ; orig_size : int
    ; orig_conditions : string list
    ; corr_id : int
    ; corr_price : float
    ; corr_size : int
    ; corr_conditions : string list
    ; t_ns : int
    ; tape : string
    }
  [@@deriving sexp_of, equal]

  type cancel_action =
    | Cancel
    | Error_
  [@@deriving sexp_of, equal]

  type cancel =
    { symbol : string
    ; id : int
    ; exchange : string
    ; price : float
    ; size : int
    ; action : cancel_action
    ; t_ns : int
    ; tape : string
    }
  [@@deriving sexp_of, equal]

  type msg =
    | Trade of trade
    | Quote of quote
    | Correction of correction
    | Cancel_error of cancel
    | Success of string
    | Subscription of string
    | Error of
        { code : int
        ; msg : string
        }
  [@@deriving sexp_of]

  let field fields k =
    match List.Assoc.find fields ~equal:String.equal k with
    | Some v -> Ok v
    | None -> Error (sprintf "missing field %S" k)
  ;;

  let str fields k =
    let%bind v = field fields k in
    match v with
    | `String s -> Ok s
    | _ -> Error (sprintf "field %S: want string" k)
  ;;

  let int fields k =
    let%bind v = field fields k in
    match v with
    | `Int n -> Ok n
    | _ -> Error (sprintf "field %S: want integer" k)
  ;;

  let num fields k =
    let%bind v = field fields k in
    match v with
    | `Float f when Float.is_finite f -> Ok f
    | `Int n -> Ok (Float.of_int n)
    | _ -> Error (sprintf "field %S: want finite number" k)
  ;;

  let strs fields k =
    let%bind v = field fields k in
    match v with
    | `List xs ->
      List.map xs ~f:(function
        | `String s -> Ok s
        | _ -> Error (sprintf "field %S: want string array" k))
      |> Result.all
    | _ -> Error (sprintf "field %S: want string array" k)
  ;;

  let ts fields k =
    let%bind s = str fields k in
    parse_rfc3339 s
  ;;

  let msg_of_json (j : Yojson.Safe.t) =
    match j with
    | `Assoc f ->
      let%bind () = unique_keys (List.map f ~f:fst) in
      let%bind ty = str f "T" in
      (match ty with
       | "t" ->
         let%bind symbol = str f "S" in
         let%bind id = int f "i" in
         let%bind exchange = str f "x" in
         let%bind price = num f "p" in
         let%bind size = int f "s" in
         let%bind conditions = strs f "c" in
         let%bind t_ns = ts f "t" in
         let%bind tape = str f "z" in
         Ok (Trade { symbol; id; exchange; price; size; conditions; t_ns; tape })
       | "q" ->
         let%bind symbol = str f "S" in
         let%bind ask_exchange = str f "ax" in
         let%bind ask_price = num f "ap" in
         let%bind ask_size = int f "as" in
         let%bind bid_exchange = str f "bx" in
         let%bind bid_price = num f "bp" in
         let%bind bid_size = int f "bs" in
         let%bind conditions = strs f "c" in
         let%bind t_ns = ts f "t" in
         let%bind tape = str f "z" in
         Ok
           (Quote
              { symbol
              ; ask_exchange
              ; ask_price
              ; ask_size
              ; bid_exchange
              ; bid_price
              ; bid_size
              ; conditions
              ; t_ns
              ; tape
              })
       | "c" ->
         let%bind symbol = str f "S" in
         let%bind exchange = str f "x" in
         let%bind orig_id = int f "oi" in
         let%bind orig_price = num f "op" in
         let%bind orig_size = int f "os" in
         let%bind orig_conditions = strs f "oc" in
         let%bind corr_id = int f "ci" in
         let%bind corr_price = num f "cp" in
         let%bind corr_size = int f "cs" in
         let%bind corr_conditions = strs f "cc" in
         let%bind t_ns = ts f "t" in
         let%bind tape = str f "z" in
         Ok
           (Correction
              { symbol
              ; exchange
              ; orig_id
              ; orig_price
              ; orig_size
              ; orig_conditions
              ; corr_id
              ; corr_price
              ; corr_size
              ; corr_conditions
              ; t_ns
              ; tape
              })
       | "x" ->
         let%bind symbol = str f "S" in
         let%bind id = int f "i" in
         let%bind exchange = str f "x" in
         let%bind price = num f "p" in
         let%bind size = int f "s" in
         let%bind a = str f "a" in
         let%bind action =
           match a with
           | "C" -> Ok Cancel
           | "E" -> Ok Error_
           | a -> Error (sprintf "cancel action %S" a)
         in
         let%bind t_ns = ts f "t" in
         let%bind tape = str f "z" in
         Ok (Cancel_error { symbol; id; exchange; price; size; action; t_ns; tape })
       | "success" ->
         let%bind m = str f "msg" in
         Ok (Success m)
       | "subscription" -> Ok (Subscription (Yojson.Safe.to_string j))
       | "error" ->
         let%bind code = int f "code" in
         let%bind msg = str f "msg" in
         Ok (Error { code; msg })
       | other -> Error (sprintf "unknown SIP message type %S" other))
    | _ -> Error "SIP message is not an object"
  ;;

  let parse_frame raw =
    match Yojson.Safe.from_string raw with
    | `List xs -> List.map xs ~f:msg_of_json |> Result.all
    | _ -> Error "SIP frame is not a JSON array"
    | exception Yojson.Json_error e -> Error (sprintf "SIP frame JSON: %s" e)
  ;;
end

(* ---- Options OPRA (MsgPack) ---- *)

module Opra = struct
  type trade =
    { symbol : string
    ; t_ns : int
    ; price : float
    ; size : int
    ; exchange : string
    ; condition : string
    }
  [@@deriving sexp_of, equal]

  type quote =
    { symbol : string
    ; t_ns : int
    ; bid_exchange : string
    ; bid_price : float
    ; bid_size : int
    ; ask_exchange : string
    ; ask_price : float
    ; ask_size : int
    ; condition : string
    }
  [@@deriving sexp_of, equal]

  type error_code =
    | Symbol_limit_exceeded
    | Slow_client
    | Wildcard_not_allowed
    | Other_error of int
  [@@deriving sexp_of, equal]

  let error_code_of_int = function
    | 405 -> Symbol_limit_exceeded
    | 407 -> Slow_client
    | 413 -> Wildcard_not_allowed
    | n -> Other_error n
  ;;

  type msg =
    | Trade of trade
    | Quote of quote
    | Error of
        { code : error_code
        ; msg : string
        }
    | Success of string
    | Subscription of Msgpack.t
  [@@deriving sexp_of, equal]

  let field fields k =
    match List.Assoc.find fields ~equal:String.equal k with
    | Some v -> Ok v
    | None -> Error (sprintf "missing field %S" k)
  ;;

  let str fields k =
    let%bind v = field fields k in
    match (v : Msgpack.t) with
    | Str s -> Ok s
    | _ -> Error (sprintf "field %S: want string" k)
  ;;

  let int fields k =
    let%bind v = field fields k in
    match (v : Msgpack.t) with
    | Int n -> Ok n
    | _ -> Error (sprintf "field %S: want integer" k)
  ;;

  let num fields k =
    let%bind v = field fields k in
    match (v : Msgpack.t) with
    | Float f when Float.is_finite f -> Ok f
    | Int n -> Ok (Float.of_int n)
    | _ -> Error (sprintf "field %S: want finite number" k)
  ;;

  let ts fields k =
    let%bind v = field fields k in
    match (v : Msgpack.t) with
    | Str s -> parse_rfc3339 s
    | Ext (-1, _) -> Msgpack.timestamp_ns v
    | _ -> Error (sprintf "field %S: want RFC-3339 string or timestamp" k)
  ;;

  let msg_of_msgpack (v : Msgpack.t) =
    match v with
    | Map kvs ->
      let%bind f =
        List.map kvs ~f:(fun (k, v) ->
          match (k : Msgpack.t) with
          | Str k -> Ok (k, v)
          | _ -> Error "OPRA message key is not a string")
        |> Result.all
      in
      let%bind () = unique_keys (List.map f ~f:fst) in
      let%bind ty = str f "T" in
      (match ty with
       | "t" ->
         let%bind symbol = str f "S" in
         let%bind t_ns = ts f "t" in
         let%bind price = num f "p" in
         let%bind size = int f "s" in
         let%bind exchange = str f "x" in
         let%bind condition = str f "c" in
         Ok (Trade { symbol; t_ns; price; size; exchange; condition })
       | "q" ->
         let%bind symbol = str f "S" in
         let%bind t_ns = ts f "t" in
         let%bind bid_exchange = str f "bx" in
         let%bind bid_price = num f "bp" in
         let%bind bid_size = int f "bs" in
         let%bind ask_exchange = str f "ax" in
         let%bind ask_price = num f "ap" in
         let%bind ask_size = int f "as" in
         let%bind condition = str f "c" in
         Ok
           (Quote
              { symbol
              ; t_ns
              ; bid_exchange
              ; bid_price
              ; bid_size
              ; ask_exchange
              ; ask_price
              ; ask_size
              ; condition
              })
       | "error" ->
         let%bind code = int f "code" in
         let%bind msg = str f "msg" in
         Ok (Error { code = error_code_of_int code; msg })
       | "success" ->
         let%bind m = str f "msg" in
         Ok (Success m)
       | "subscription" -> Ok (Subscription v)
       | other -> Error (sprintf "unknown OPRA message type %S" other))
    | _ -> Error "OPRA message is not a map"
  ;;

  let parse_frame raw =
    let%bind v = Msgpack.decode raw in
    match v with
    | Array xs -> List.map xs ~f:msg_of_msgpack |> Result.all
    | _ -> Error "OPRA frame is not a MsgPack array"
  ;;
end

(* ---- Normalized observations ---- *)

type quote_obs =
  { symbol : string
  ; exchange_ns : int
  ; receipt_ns : int
  ; bid : float
  ; bid_size : int
  ; ask : float
  ; ask_size : int
  }
[@@deriving sexp_of, equal]

type trade_obs =
  { symbol : string
  ; exchange_ns : int
  ; receipt_ns : int
  ; price : float
  ; size : int
  ; conditions : string list
  ; venue : string
  }
[@@deriving sexp_of, equal]

let quote_obs_of_sip (q : Sip.quote) ~receipt_ns =
  { symbol = q.symbol
  ; exchange_ns = q.t_ns
  ; receipt_ns
  ; bid = q.bid_price
  ; bid_size = q.bid_size
  ; ask = q.ask_price
  ; ask_size = q.ask_size
  }
;;

let trade_obs_of_sip (t : Sip.trade) ~receipt_ns =
  { symbol = t.symbol
  ; exchange_ns = t.t_ns
  ; receipt_ns
  ; price = t.price
  ; size = t.size
  ; conditions = t.conditions
  ; venue = t.exchange
  }
;;

let quote_obs_of_opra (q : Opra.quote) ~receipt_ns =
  { symbol = q.symbol
  ; exchange_ns = q.t_ns
  ; receipt_ns
  ; bid = q.bid_price
  ; bid_size = q.bid_size
  ; ask = q.ask_price
  ; ask_size = q.ask_size
  }
;;

let trade_obs_of_opra (t : Opra.trade) ~receipt_ns =
  { symbol = t.symbol
  ; exchange_ns = t.t_ns
  ; receipt_ns
  ; price = t.price
  ; size = t.size
  ; conditions = [ t.condition ]
  ; venue = t.exchange
  }
;;

let valid_quote (q : quote_obs) =
  Float.(q.bid > 0. && q.bid < q.ask) && q.bid_size > 0 && q.ask_size > 0
;;

let mid (q : quote_obs) = (q.bid +. q.ask) /. 2.

(* Latest quote before [at] that was received by [decision_ns], ignoring age. *)
let latest_before quotes ~at ~decision_ns =
  List.fold quotes ~init:None ~f:(fun best (q : quote_obs) ->
    if q.receipt_ns > decision_ns || q.exchange_ns >= at
    then best
    else (
      match best with
      | Some (b : quote_obs)
        when b.exchange_ns > q.exchange_ns
             || (b.exchange_ns = q.exchange_ns && b.receipt_ns >= q.receipt_ns) -> best
      | _ -> Some q))
;;

let prevailing quotes ~at ~decision_ns ~max_age_ns =
  match latest_before quotes ~at ~decision_ns with
  | Some q when valid_quote q && at - q.exchange_ns <= max_age_ns -> Some q
  | _ -> None
;;

(* ---- Receipt gate ---- *)

module Receipt_gate = struct
  type event =
    | Quote of quote_obs
    | Trade of trade_obs
    | Error of int
    | Disconnect
    | Control

  type stats =
    { messages : int
    ; quotes : int
    ; trades : int
    ; aligned_trades : int
    ; aligned_volume : int
    ; trade_volume : int
    ; quote_age_violations : int
    ; missing_quote : int
    ; slow_client_407 : int
    ; subscription_errors : int
    ; other_errors : int
    ; disconnects : int
    ; gaps : int
    ; max_gap_ns : int
    ; max_backlog_ns : int
    ; backlog_violations : int
    ; receipt_regressions : int
    }
  [@@deriving sexp_of, equal]

  type t =
    { max_quote_age_ns : int
    ; gap_ns : int
    ; retain_ns : int
    ; books : (string, quote_obs list) Hashtbl.t
    ; mutable last_receipt : int option
    ; mutable s : stats
    }

  let zero =
    { messages = 0
    ; quotes = 0
    ; trades = 0
    ; aligned_trades = 0
    ; aligned_volume = 0
    ; trade_volume = 0
    ; quote_age_violations = 0
    ; missing_quote = 0
    ; slow_client_407 = 0
    ; subscription_errors = 0
    ; other_errors = 0
    ; disconnects = 0
    ; gaps = 0
    ; max_gap_ns = 0
    ; max_backlog_ns = Int.min_value
    ; backlog_violations = 0
    ; receipt_regressions = 0
    }
  ;;

  let create
        ?(max_quote_age_ns = ns_per_s)
        ?(gap_ns = 5 * ns_per_s)
        ?(retain_ns = 2 * ns_per_s)
        ()
    =
    { max_quote_age_ns
    ; gap_ns
    ; retain_ns
    ; books = Hashtbl.create (module String)
    ; last_receipt = None
    ; s = zero
    }
  ;;

  let backlog t ~receipt_ns ~exchange_ns =
    let b = receipt_ns - exchange_ns in
    t.s
    <- { t.s with
         max_backlog_ns = Int.max t.s.max_backlog_ns b
       ; backlog_violations =
           (t.s.backlog_violations + if b > t.max_quote_age_ns then 1 else 0)
       }
  ;;

  let quote_at t ~symbol ~at ~decision_ns =
    let quotes = Hashtbl.find t.books symbol |> Option.value ~default:[] in
    prevailing quotes ~at ~decision_ns ~max_age_ns:t.max_quote_age_ns
  ;;

  let observe t ~receipt_ns ev =
    let s = t.s in
    let s = { s with messages = s.messages + 1 } in
    let s =
      match t.last_receipt with
      | Some last when receipt_ns < last ->
        { s with receipt_regressions = s.receipt_regressions + 1 }
      | Some last when receipt_ns - last > t.gap_ns ->
        { s with
          gaps = s.gaps + 1
        ; max_gap_ns = Int.max s.max_gap_ns (receipt_ns - last)
        }
      | _ -> s
    in
    t.last_receipt
    <- Some (Option.value_map t.last_receipt ~default:receipt_ns ~f:(Int.max receipt_ns));
    t.s <- s;
    match ev with
    | Quote q ->
      t.s <- { t.s with quotes = t.s.quotes + 1 };
      backlog t ~receipt_ns ~exchange_ns:q.exchange_ns;
      let q = { q with receipt_ns } in
      let old = Hashtbl.find t.books q.symbol |> Option.value ~default:[] in
      let newest =
        List.fold old ~init:q.exchange_ns ~f:(fun m (o : quote_obs) ->
          Int.max m o.exchange_ns)
      in
      let horizon = newest - t.max_quote_age_ns - t.retain_ns in
      Hashtbl.set
        t.books
        ~key:q.symbol
        ~data:(q :: List.filter old ~f:(fun (o : quote_obs) -> o.exchange_ns >= horizon))
    | Trade tr ->
      backlog t ~receipt_ns ~exchange_ns:tr.exchange_ns;
      let quotes = Hashtbl.find t.books tr.symbol |> Option.value ~default:[] in
      let s = t.s in
      let s = { s with trades = s.trades + 1; trade_volume = s.trade_volume + tr.size } in
      t.s
      <- (match latest_before quotes ~at:tr.exchange_ns ~decision_ns:receipt_ns with
          | Some q
            when valid_quote q && tr.exchange_ns - q.exchange_ns <= t.max_quote_age_ns ->
            { s with
              aligned_trades = s.aligned_trades + 1
            ; aligned_volume = s.aligned_volume + tr.size
            }
          | Some q when valid_quote q ->
            { s with quote_age_violations = s.quote_age_violations + 1 }
          | Some _ | None -> { s with missing_quote = s.missing_quote + 1 })
    | Error 407 -> t.s <- { t.s with slow_client_407 = t.s.slow_client_407 + 1 }
    | Error (405 | 413) ->
      t.s <- { t.s with subscription_errors = t.s.subscription_errors + 1 }
    | Error _ -> t.s <- { t.s with other_errors = t.s.other_errors + 1 }
    | Disconnect -> t.s <- { t.s with disconnects = t.s.disconnects + 1 }
    | Control -> ()
  ;;

  let stats t = t.s

  let alignment_fraction t =
    if t.s.trade_volume = 0
    then None
    else Some (Float.of_int t.s.aligned_volume /. Float.of_int t.s.trade_volume)
  ;;

  let healthy (s : stats) =
    s.slow_client_407 = 0
    && s.subscription_errors = 0
    && s.disconnects = 0
    && s.gaps = 0
    && s.backlog_violations = 0
    && s.receipt_regressions = 0
  ;;
end

(* ---- Indexed tapes ---- *)

module Tape = struct
  type quotes = quote_obs array
  type trades = trade_obs array

  let of_quotes qs =
    let a = Array.of_list qs in
    Array.stable_sort a ~compare:(fun (x : quote_obs) (y : quote_obs) ->
      [%compare: int * int] (x.exchange_ns, x.receipt_ns) (y.exchange_ns, y.receipt_ns));
    a
  ;;

  let of_trades ts =
    let a = Array.of_list ts in
    Array.stable_sort a ~compare:(fun (x : trade_obs) (y : trade_obs) ->
      [%compare: int * int] (x.exchange_ns, x.receipt_ns) (y.exchange_ns, y.receipt_ns));
    a
  ;;

  let empty_quotes = [||]
  let empty_trades = [||]

  (* First index whose time is >= [t] (or > [t] when [strict]). *)
  let lower_bound n ~time ~strict t =
    let lo = ref 0
    and hi = ref n in
    while !lo < !hi do
      let m = (!lo + !hi) / 2 in
      let x = time m in
      if x < t || (strict && x = t) then lo := m + 1 else hi := m
    done;
    !lo
  ;;

  let prevailing (a : quotes) ~at ~decision_ns ~max_age_ns =
    let time i = a.(i).exchange_ns in
    let rec back i =
      if i < 0
      then None
      else (
        let q = a.(i) in
        if at - q.exchange_ns > max_age_ns
        then None
        else if q.receipt_ns <= decision_ns
        then if valid_quote q then Some q else None
        else back (i - 1))
    in
    back (lower_bound (Array.length a) ~time ~strict:false at - 1)
  ;;

  let quotes_between (a : quotes) ~lo ~hi ~decision_ns =
    let time i = a.(i).exchange_ns in
    let start = lower_bound (Array.length a) ~time ~strict:true lo in
    let rec go i acc =
      if i >= Array.length a || a.(i).exchange_ns > hi
      then List.rev acc
      else go (i + 1) (if a.(i).receipt_ns <= decision_ns then a.(i) :: acc else acc)
    in
    go start []
  ;;

  let trades_between (a : trades) ~lo ~hi ~decision_ns =
    let time i = a.(i).exchange_ns in
    let start = lower_bound (Array.length a) ~time ~strict:false lo in
    let rec go i acc =
      if i >= Array.length a || a.(i).exchange_ns >= hi
      then List.rev acc
      else go (i + 1) (if a.(i).receipt_ns <= decision_ns then a.(i) :: acc else acc)
    in
    go start []
  ;;
end

open Core
module File_writer = Writer
open Async

type feed =
  | Sip
  | Test
  | Opra
[@@deriving sexp_of, compare, equal]

let feed_to_string = function
  | Sip -> "sip"
  | Test -> "test"
  | Opra -> "opra"
;;

let feed_of_string = function
  | "sip" -> Some Sip
  | "test" -> Some Test
  | "opra" -> Some Opra
  | _ -> None
;;

let default_url = function
  | Sip -> "wss://stream.data.alpaca.markets/v2/sip"
  | Test -> "wss://stream.data.alpaca.markets/v2/test"
  | Opra -> "wss://stream.data.alpaca.markets/v1beta1/opra"
;;

type encoding =
  | Json
  | Msgpack
[@@deriving sexp_of, equal]

let encoding = function
  | Sip | Test -> Json
  | Opra -> Msgpack
;;

let dir feed = "alpaca-" ^ feed_to_string feed

let upgrade_headers feed =
  match encoding feed with
  | Json -> []
  | Msgpack -> [ "Content-Type", "application/msgpack" ]
;;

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

  let byte buf n = Buffer.add_char buf (Char.of_int_exn (n land 0xff))

  (* Big-endian; [asr] sign-extends, so a negative int gives its 64-bit two's complement bytes. *)
  let big_endian buf ~bytes n =
    for i = bytes - 1 downto 0 do
      byte buf (n asr (8 * i))
    done
  ;;

  let header buf len ~fix ~b8 ~b16 ~b32 =
    if len > 0xffff_ffff then failwith "msgpack: longer than 2^32 - 1";
    match fix, b8 with
    | Some (base, most), _ when len <= most -> byte buf (base lor len)
    | _, Some code when len <= 0xff ->
      byte buf code;
      byte buf len
    | _ ->
      if len <= 0xffff
      then (
        byte buf b16;
        big_endian buf ~bytes:2 len)
      else (
        byte buf b32;
        big_endian buf ~bytes:4 len)
  ;;

  let add_int buf n =
    let tagged code bytes =
      byte buf code;
      big_endian buf ~bytes n
    in
    if n >= 0
    then
      if n <= 0x7f
      then byte buf n
      else if n <= 0xff
      then tagged 0xcc 1
      else if n <= 0xffff
      then tagged 0xcd 2
      else if n <= 0xffff_ffff
      then tagged 0xce 4
      else tagged 0xcf 8
    else if n >= -32
    then byte buf n
    else if n >= -0x80
    then tagged 0xd0 1
    else if n >= -0x8000
    then tagged 0xd1 2
    else if n >= -0x8000_0000
    then tagged 0xd2 4
    else tagged 0xd3 8
  ;;

  let rec add buf = function
    | Nil -> byte buf 0xc0
    | Bool false -> byte buf 0xc2
    | Bool true -> byte buf 0xc3
    | Int n -> add_int buf n
    | Float f ->
      let bits = Int64.bits_of_float f in
      byte buf 0xcb;
      for i = 7 downto 0 do
        byte buf (Int64.to_int_trunc (Int64.shift_right_logical bits (8 * i)))
      done
    | Str s ->
      header
        buf
        (String.length s)
        ~fix:(Some (0xa0, 31))
        ~b8:(Some 0xd9)
        ~b16:0xda
        ~b32:0xdb;
      Buffer.add_string buf s
    | Bin s ->
      header buf (String.length s) ~fix:None ~b8:(Some 0xc4) ~b16:0xc5 ~b32:0xc6;
      Buffer.add_string buf s
    | Array items ->
      header buf (List.length items) ~fix:(Some (0x90, 15)) ~b8:None ~b16:0xdc ~b32:0xdd;
      List.iter items ~f:(add buf)
    | Map pairs ->
      header buf (List.length pairs) ~fix:(Some (0x80, 15)) ~b8:None ~b16:0xde ~b32:0xdf;
      List.iter pairs ~f:(fun (k, v) ->
        add buf k;
        add buf v)
    | Ext (typ, data) ->
      (match String.length data with
       | 1 -> byte buf 0xd4
       | 2 -> byte buf 0xd5
       | 4 -> byte buf 0xd6
       | 8 -> byte buf 0xd7
       | 16 -> byte buf 0xd8
       | len -> header buf len ~fix:None ~b8:(Some 0xc7) ~b16:0xc8 ~b32:0xc9);
      byte buf typ;
      Buffer.add_string buf data
  ;;

  let encode t =
    let buf = Buffer.create 64 in
    add buf t;
    Buffer.contents buf
  ;;

  let max_depth = 64

  let decode s =
    let pos = ref 0 in
    let length = String.length s in
    let need k = if k < 0 || !pos + k > length then failwith "msgpack: truncated" in
    let take k =
      need k;
      let taken = String.sub s ~pos:!pos ~len:k in
      pos := !pos + k;
      taken
    in
    let unsigned k =
      need k;
      let v = ref 0 in
      for _ = 1 to k do
        v := (!v lsl 8) lor Char.to_int s.[!pos];
        incr pos
      done;
      !v
    in
    let signed k =
      let v = unsigned k in
      if v >= 1 lsl ((8 * k) - 1) then v - (1 lsl (8 * k)) else v
    in
    let int64 () =
      need 8;
      let v = ref 0L in
      for _ = 1 to 8 do
        v := Int64.bit_or (Int64.shift_left !v 8) (Int64.of_int (Char.to_int s.[!pos]));
        incr pos
      done;
      !v
    in
    let to_int v =
      match Int64.to_int v with
      | Some n -> n
      | None -> failwith "msgpack: integer beyond the int range"
    in
    let ext len =
      let typ = signed 1 in
      let data = take len in
      Ext (typ, data)
    in
    let rec value depth =
      if depth > max_depth then failwith "msgpack: nested too deep";
      let c = unsigned 1 in
      if c <= 0x7f
      then Int c
      else if c <= 0x8f
      then map depth (c land 0x0f)
      else if c <= 0x9f
      then array depth (c land 0x0f)
      else if c <= 0xbf
      then Str (take (c land 0x1f))
      else if c >= 0xe0
      then Int (c - 0x100)
      else (
        match c with
        | 0xc0 -> Nil
        | 0xc2 -> Bool false
        | 0xc3 -> Bool true
        | 0xc4 -> Bin (take (unsigned 1))
        | 0xc5 -> Bin (take (unsigned 2))
        | 0xc6 -> Bin (take (unsigned 4))
        | 0xc7 -> ext (unsigned 1)
        | 0xc8 -> ext (unsigned 2)
        | 0xc9 -> ext (unsigned 4)
        | 0xca -> Float (Int32.float_of_bits (Int32.of_int_trunc (unsigned 4)))
        | 0xcb -> Float (Int64.float_of_bits (int64 ()))
        | 0xcc -> Int (unsigned 1)
        | 0xcd -> Int (unsigned 2)
        | 0xce -> Int (unsigned 4)
        | 0xcf ->
          let v = int64 () in
          if Int64.(v < 0L) then failwith "msgpack: integer beyond the int range";
          Int (to_int v)
        | 0xd0 -> Int (signed 1)
        | 0xd1 -> Int (signed 2)
        | 0xd2 -> Int (signed 4)
        | 0xd3 -> Int (to_int (int64 ()))
        | 0xd4 -> ext 1
        | 0xd5 -> ext 2
        | 0xd6 -> ext 4
        | 0xd7 -> ext 8
        | 0xd8 -> ext 16
        | 0xd9 -> Str (take (unsigned 1))
        | 0xda -> Str (take (unsigned 2))
        | 0xdb -> Str (take (unsigned 4))
        | 0xdc -> array depth (unsigned 2)
        | 0xdd -> array depth (unsigned 4)
        | 0xde -> map depth (unsigned 2)
        | 0xdf -> map depth (unsigned 4)
        | _ -> failwith "msgpack: reserved byte 0xc1")
    (* Every element takes at least one byte: a count beyond what is left is cut, and is refused before looping. *)
    and array depth count =
      need count;
      let items = ref [] in
      for _ = 1 to count do
        items := value (depth + 1) :: !items
      done;
      Array (List.rev !items)
    and map depth count =
      need (2 * count);
      let pairs = ref [] in
      for _ = 1 to count do
        let k = value (depth + 1) in
        let v = value (depth + 1) in
        pairs := (k, v) :: !pairs
      done;
      Map (List.rev !pairs)
    in
    let v = value 0 in
    if !pos <> length then failwith "msgpack: trailing bytes";
    v
  ;;
end

type subscription =
  { trades : string list
  ; quotes : string list
  ; bars : string list
  }
[@@deriving sexp_of, equal]

let max_opra_quotes = 1000

let distinct symbols =
  let seen = Hash_set.create (module String) in
  List.filter symbols ~f:(fun symbol ->
    match Hash_set.strict_add seen symbol with
    | Ok () -> true
    | Error _ -> false)
;;

let check_subscription feed { trades; quotes; bars } =
  let quotes = distinct quotes in
  if List.is_empty trades && List.is_empty quotes && List.is_empty bars
  then Error "nothing to subscribe to"
  else if List.exists (trades @ quotes @ bars) ~f:String.is_empty
  then Error "an empty symbol"
  else (
    match feed with
    | Sip | Test -> Ok ()
    | Opra ->
      if List.exists quotes ~f:(fun symbol -> String.mem symbol '*')
      then Error "refused: a * wildcard among the OPRA quote symbols"
      else if List.length quotes > max_opra_quotes
      then
        Error
          (sprintf
             "refused: %d OPRA quote symbols, more than %d"
             (List.length quotes)
             max_opra_quotes)
      else if not (List.is_empty bars)
      then Error "refused: OPRA has no bars"
      else Ok ())
;;

let render feed fields =
  match encoding feed with
  | Json ->
    Yojson.Safe.to_string
      (`Assoc
          (List.map fields ~f:(fun (name, value) ->
             ( name
             , match value with
               | `One s -> `String s
               | `Many symbols -> `List (List.map symbols ~f:(fun s -> `String s)) ))))
  | Msgpack ->
    Msgpack.encode
      (Msgpack.Map
         (List.map fields ~f:(fun (name, value) ->
            ( Msgpack.Str name
            , match value with
              | `One s -> Msgpack.Str s
              | `Many symbols ->
                Msgpack.Array (List.map symbols ~f:(fun s -> Msgpack.Str s)) ))))
;;

let auth_message feed ~key ~secret =
  render feed [ "action", `One "auth"; "key", `One key; "secret", `One secret ]
;;

let subscribe_message feed { trades; quotes; bars } =
  let channels =
    List.filter_map
      [ "trades", trades; "quotes", quotes; "bars", bars ]
      ~f:(fun (name, symbols) ->
        match distinct symbols with
        | [] -> None
        | symbols -> Some (name, `Many symbols))
  in
  render feed (("action", `One "subscribe") :: channels)
;;

type control =
  | Connected
  | Authenticated
  | Subscription of
      { trades : int
      ; quotes : int
      ; bars : int
      }
  | Server_error of
      { code : int
      ; msg : string
      }
[@@deriving sexp_of, equal]

(* The shape both encodings are read into, for control messages only. *)
type view =
  | V_str of string
  | V_int of int
  | V_list of view list
  | V_obj of (string * view) list
  | V_other

let rec view_of_json : Yojson.Safe.t -> view = function
  | `String s -> V_str s
  | `Int n -> V_int n
  | `List items -> V_list (List.map items ~f:view_of_json)
  | `Assoc fields -> V_obj (List.map fields ~f:(fun (k, v) -> k, view_of_json v))
  | _ -> V_other
;;

let rec view_of_msgpack : Msgpack.t -> view = function
  | Str s -> V_str s
  | Int n -> V_int n
  | Array items -> V_list (List.map items ~f:view_of_msgpack)
  | Map pairs ->
    V_obj
      (List.filter_map pairs ~f:(fun (k, v) ->
         match k with
         | Str k -> Some (k, view_of_msgpack v)
         | _ -> None))
  | _ -> V_other
;;

let control_of_fields fields =
  let find key = List.Assoc.find fields ~equal:String.equal key in
  let count key =
    match find key with
    | Some (V_list symbols) -> List.length symbols
    | _ -> 0
  in
  match find "T" with
  | Some (V_str "success") ->
    (match find "msg" with
     | Some (V_str "connected") -> Some Connected
     | Some (V_str "authenticated") -> Some Authenticated
     | _ -> None)
  | Some (V_str "error") ->
    let code =
      match find "code" with
      | Some (V_int code) -> code
      | _ -> 0
    in
    let msg =
      match find "msg" with
      | Some (V_str msg) -> msg
      | _ -> ""
    in
    Some (Server_error { code; msg })
  | Some (V_str "subscription") ->
    Some
      (Subscription
         { trades = count "trades"; quotes = count "quotes"; bars = count "bars" })
  | _ -> None
;;

(* Data frames are the bulk: parse only frames that name a control message type. *)
let control_words = [ "success"; "error"; "subscription" ]

let controls feed frame =
  if
    not
      (List.exists control_words ~f:(fun word ->
         String.is_substring frame ~substring:word))
  then []
  else (
    let parse () =
      match encoding feed with
      | Json -> view_of_json (Yojson.Safe.from_string frame)
      | Msgpack -> view_of_msgpack (Msgpack.decode frame)
    in
    match parse () with
    | exception (Yojson.Json_error _ | Failure _) -> []
    | V_list items ->
      List.filter_map items ~f:(function
        | V_obj fields -> control_of_fields fields
        | _ -> None)
    | V_obj fields -> Option.to_list (control_of_fields fields)
    | V_str _ | V_int _ | V_other -> [])
;;

type severity =
  | Fatal
  | Continue
[@@deriving sexp_of, equal]

let classify = function
  | 400 | 401 | 402 | 405 | 409 | 410 | 412 | 413 -> Fatal
  | _ -> Continue
;;

module Error_counts = struct
  type t = (int, int) Hashtbl.t

  let create () = Hashtbl.create (module Int)
  let get t code = Option.value (Hashtbl.find t code) ~default:0

  let bump t code =
    let n = get t code + 1 in
    Hashtbl.set t ~key:code ~data:n;
    n
  ;;

  let always = [ 405; 406; 407; 413 ]

  let to_json t =
    let codes = List.dedup_and_sort (always @ Hashtbl.keys t) ~compare:Int.compare in
    `Assoc (List.map codes ~f:(fun code -> Int.to_string code, `Int (get t code)))
  ;;
end

module Session = struct
  type phase =
    | Welcome
    | Authenticating
    | Subscribing
    | Live

  type t =
    { feed : feed
    ; key : string
    ; secret : string
    ; subscription : subscription
    ; mutable phase : phase
    }

  type action =
    | Send of string
    | Subscribed of
        { trades : int
        ; quotes : int
        ; bars : int
        }
    | Alpaca_error of
        { code : int
        ; msg : string
        ; severity : severity
        }
    | Refused of string
  [@@deriving sexp_of, equal]

  let create feed ~key ~secret subscription =
    { feed; key; secret; subscription; phase = Welcome }
  ;;

  let step t control =
    match control, t.phase with
    | Connected, Welcome ->
      t.phase <- Authenticating;
      [ Send (auth_message t.feed ~key:t.key ~secret:t.secret) ]
    | Authenticated, Authenticating ->
      (match check_subscription t.feed t.subscription with
       | Error reason -> [ Refused reason ]
       | Ok () ->
         t.phase <- Subscribing;
         [ Send (subscribe_message t.feed t.subscription) ])
    | Subscription { trades; quotes; bars }, (Subscribing | Live) ->
      t.phase <- Live;
      [ Subscribed { trades; quotes; bars } ]
    | Server_error { code; msg }, _ ->
      [ Alpaca_error { code; msg; severity = classify code } ]
    | (Connected | Authenticated | Subscription _), _ -> []
  ;;

  let on_frame t frame = List.concat_map (controls t.feed frame) ~f:(step t)
end

type stamp =
  { utc_ns : int
  ; mono_ns : int
  }
[@@deriving sexp_of, equal]

let monotonic = lazy (Or_error.ok_exn Core_unix.Clock.gettime)

let now () =
  let gettime = Lazy.force monotonic in
  { utc_ns = Time_ns.to_int_ns_since_epoch (Time_ns.now ())
  ; mono_ns = Int63.to_int_exn (gettime Core_unix.Clock.Monotonic)
  }
;;

let now_ms () = Time_ns.to_int_ns_since_epoch (Time_ns.now ()) / 1_000_000

module Envelope = struct
  type t =
    { recv_ms : int
    ; conn : int
    ; stamp : stamp
    ; payload : string
    }
  [@@deriving sexp_of, equal]

  let base64 s = Cryptokit.transform_string (Cryptokit.Base64.encode_compact_pad ()) s
  let unbase64 s = Cryptokit.transform_string (Cryptokit.Base64.decode ()) s

  (* Spliced frames are stored unchanged: a frame with CR or LF goes to [bin] rather than be sanitized. *)
  let spliceable feed frame =
    equal_encoding (encoding feed) Json
    && (not
          (String.exists frame ~f:(function
             | '\r' | '\n' -> true
             | _ -> false)))
    && Result.is_ok (Strict_json.check frame)
  ;;

  let msg_key = {|,"msg":|}

  let line feed ~conn stamp frame =
    let head =
      sprintf
        {|{"recv":%d,"conn":%d,"recv_ns":%d,"mono_ns":%d|}
        (stamp.utc_ns / 1_000_000)
        conn
        stamp.utc_ns
        stamp.mono_ns
    in
    if spliceable feed frame
    then String.concat [ head; msg_key; frame; "}\n" ]
    else
      String.concat
        [ head
        ; sprintf {|,"len":%d,"bin":"%s"}|} (String.length frame) (base64 frame)
        ; "\n"
        ]
  ;;

  let read line =
    let line = String.chop_suffix_if_exists line ~suffix:"\n" in
    match Yojson.Safe.from_string line with
    | exception Yojson.Json_error _ -> None
    | `Assoc fields ->
      let find key = List.Assoc.find fields ~equal:String.equal key in
      (match find "recv", find "conn", find "recv_ns", find "mono_ns" with
       | Some (`Int recv_ms), Some (`Int conn), Some (`Int utc_ns), Some (`Int mono_ns) ->
         let stamp = { utc_ns; mono_ns } in
         let payload =
           match find "bin", find "len" with
           | Some (`String encoded), Some (`Int len) ->
             (match unbase64 encoded with
              | exception Cryptokit.Error _ -> None
              | payload -> Option.some_if (String.length payload = len) payload)
           | _ ->
             (* The head holds only numbers, so the first [,"msg":] is the splice's. *)
             Option.map (String.substr_index line ~pattern:msg_key) ~f:(fun at ->
               let from = at + String.length msg_key in
               String.sub line ~pos:from ~len:(String.length line - from - 1))
         in
         Option.map payload ~f:(fun payload -> { recv_ms; conn; stamp; payload })
       | _ -> None)
    | _ -> None
  ;;
end

module Gaps = struct
  type t = { mutable down : stamp option }

  let create () = { down = None }
  let disconnected t stamp = if Option.is_none t.down then t.down <- Some stamp

  let reconnected t stamp =
    Option.map t.down ~f:(fun down ->
      t.down <- None;
      (stamp.mono_ns - down.mono_ns) / 1_000_000, down.utc_ns / 1_000_000)
  ;;
end

(* A websocket client with extra upgrade headers and binary frames, which [Net.websocket] does not offer: OPRA
   answers only a [Content-Type: application/msgpack] upgrade. TLS verification follows [Net]: the CA file, the
   peer chain and the hostname. *)
module Transport = struct
  type url =
    { tls : bool
    ; host : string
    ; port : int
    ; path : string
    }

  let parse_url s =
    match String.lsplit2 s ~on:':' with
    | None -> failwithf "bad websocket URL: %s" s ()
    | Some (scheme, rest) ->
      let tls =
        match scheme with
        | "wss" -> true
        | "ws" -> false
        | _ -> failwithf "bad websocket URL scheme: %s" scheme ()
      in
      let rest =
        match String.chop_prefix rest ~prefix:"//" with
        | Some rest -> rest
        | None -> failwithf "bad websocket URL: %s" s ()
      in
      let authority, path =
        match String.lsplit2 rest ~on:'/' with
        | Some (authority, path) -> authority, "/" ^ path
        | None -> rest, "/"
      in
      let host, port =
        match String.lsplit2 authority ~on:':' with
        | Some (host, port) -> host, Int.of_string port
        | None -> authority, if tls then 443 else 80
      in
      { tls; host; port; path }
  ;;

  let ca_file () =
    Option.value
      (Sys.getenv "SSL_CERT_FILE")
      ~default:"/etc/ssl/certs/ca-certificates.crt"
  ;;

  let close_tcp reader writer () =
    let%bind () =
      Writer.close writer ~force_close:(Clock_ns.after (Time_ns.Span.of_sec 2.))
    in
    Reader.close reader
  ;;

  let connect_tls ~host reader writer =
    let fail error =
      let%bind () = close_tcp reader writer () in
      Error.raise error
    in
    let ca = ca_file () in
    match Core_unix.access ca [ `Read ] with
    | Error exn ->
      fail (Error.createf "TLS CA file %s unreadable: %s" ca (Exn.to_string exn))
    | Ok () ->
      let net_to_ssl = Reader.pipe reader in
      let ssl_to_net_r, ssl_to_net = Pipe.create () in
      let app_to_ssl_r, app_to_ssl_w = Pipe.create () in
      let ssl_to_app_r, ssl_to_app_w = Pipe.create () in
      don't_wait_for (Writer.transfer writer ssl_to_net_r (Writer.write writer));
      (match%bind
         Async_ssl.Ssl.client
           ~hostname:host
           ~ca_file:ca
           ~app_to_ssl:app_to_ssl_r
           ~ssl_to_app:ssl_to_app_w
           ~net_to_ssl
           ~ssl_to_net
           ()
       with
       | Error error -> fail error
       | Ok session ->
         (match Async_ssl.Ssl.Connection.check_peer_certificate_host session host with
          | Error error ->
            Async_ssl.Ssl.Connection.close session;
            fail error
          | Ok () ->
            let%bind app_reader = Reader.of_pipe (Info.of_string "tls") ssl_to_app_r in
            let%map app_writer, `Closed_and_flushed_downstream _ =
              Writer.of_pipe (Info.of_string "tls") app_to_ssl_w
            in
            let close () =
              Async_ssl.Ssl.Connection.close session;
              let%bind () =
                Writer.close
                  app_writer
                  ~force_close:(Clock_ns.after (Time_ns.Span.of_sec 2.))
              in
              let%bind () = Reader.close app_reader in
              close_tcp reader writer ()
            in
            { Net.reader = app_reader; writer = app_writer; close }))
  ;;

  let connect ~connected url =
    let where =
      Tcp.Where_to_connect.of_host_and_port { host = url.host; port = url.port }
    in
    let%bind _socket, reader, writer = Tcp.connect where in
    let tcp = { Net.reader; writer; close = close_tcp reader writer } in
    connected tcp;
    if not url.tls
    then return tcp
    else (
      let%map net = connect_tls ~host:url.host reader writer in
      connected net;
      net)
  ;;

  let rec read_headers reader acc =
    match%bind Reader.read_line reader with
    | `Eof -> return None
    | `Ok "" -> return (Some (List.rev acc))
    | `Ok line -> read_headers reader (line :: acc)
  ;;

  let handshake_failure what = failwithf "websocket handshake: %s" what ()

  let status_code line =
    match String.split line ~on:' ' with
    | _ :: code :: _ ->
      (match Int.of_string_opt code with
       | Some n -> n
       | None -> handshake_failure line)
    | _ -> handshake_failure line
  ;;

  let verify_accept ~key headers =
    let accepts =
      List.filter_map headers ~f:(fun line ->
        match String.lsplit2 line ~on:':' with
        | Some (name, value)
          when String.Caseless.equal (String.strip name) "sec-websocket-accept" ->
          Some (String.strip value)
        | _ -> None)
    in
    match accepts with
    | [ got ]
      when String.equal
             got
             (Websocket.sec_websocket_accept_header_value ~sec_websocket_key:key) -> ()
    | [] -> handshake_failure "missing Sec-WebSocket-Accept"
    | _ -> handshake_failure "invalid Sec-WebSocket-Accept"
  ;;

  let upgrade url ~headers ~opcode (net : Net.t) =
    let key =
      Cryptokit.transform_string
        (Cryptokit.Base64.encode_compact_pad ())
        (String.init 16 ~f:(fun _ -> Char.of_int_exn (Random.int 256)))
    in
    let default_port = if url.tls then 443 else 80 in
    let host =
      if url.port = default_port then url.host else sprintf "%s:%d" url.host url.port
    in
    let extra =
      List.map headers ~f:(fun (name, value) -> sprintf "%s: %s\r\n" name value)
    in
    Writer.write
      net.writer
      (String.concat
         ([ sprintf "GET %s HTTP/1.1\r\n" url.path
          ; sprintf "Host: %s\r\n" host
          ; "Upgrade: websocket\r\n"
          ; "Connection: Upgrade\r\n"
          ; sprintf "Sec-WebSocket-Key: %s\r\n" key
          ; "Sec-WebSocket-Version: 13\r\n"
          ]
          @ extra
          @ [ "\r\n" ]));
    match%bind Reader.read_line net.reader with
    | `Eof -> handshake_failure "eof"
    | `Ok status ->
      if status_code status <> 101 then handshake_failure status;
      (match%map read_headers net.reader [] with
       | None -> handshake_failure "eof"
       | Some lines ->
         verify_accept ~key lines;
         Websocket.create ~opcode ~role:Client net.reader net.writer)
  ;;

  let websocket url ~headers ~opcode ~connected =
    let url = parse_url url in
    let establish () =
      let%bind net = connect ~connected url in
      upgrade url ~headers ~opcode net
    in
    match%bind Clock_ns.with_timeout (Time_ns.Span.of_sec 30.) (establish ()) with
    | `Result ws -> return ws
    | `Timeout -> handshake_failure "timed out"
  ;;
end

type config =
  { root : string
  ; feed : feed
  ; url : string
  ; key : string
  ; secret : string
  ; subscription : subscription
  }

let lock_path ~root = Filename.concat root ".writer.lock"
let health_path ~root = Filename.concat root "alpaca-health.jsonl"

(* One connection per run: Alpaca allows one stream connection per feed and account. *)
let conn = 0

type t =
  { config : config
  ; writer : File_writer.t
  ; health_fd : Core_unix.File_descr.t
  ; counts : Error_counts.t
  ; gaps : Gaps.t
  ; stop : unit Ivar.t
  ; mutable fatal : string option
  }

let write_all fd data =
  let rec write pos =
    if pos < String.length data
    then (
      let n =
        Core_unix.single_write_substring fd ~buf:data ~pos ~len:(String.length data - pos)
      in
      write (pos + n))
  in
  write 0
;;

let health t kind fields =
  let stamp = now () in
  write_all
    t.health_fd
    (Yojson.Safe.to_string
       (`Assoc
           ([ "utc_ms", `Int (stamp.utc_ns / 1_000_000)
            ; "mono_ns", `Int stamp.mono_ns
            ; "feed", `String (feed_to_string t.config.feed)
            ; "kind", `String kind
            ]
            @ fields
            @ [ "counts", Error_counts.to_json t.counts ]))
     ^ "\n")
;;

let record t ?conn event =
  let recv_ms = now_ms () in
  File_writer.add t.writer Route.Events ~recv_ms (Event.to_line ~recv_ms ~conn event)
;;

let wait_ms t ms =
  Deferred.any
    [ Clock_ns.after (Time_ns.Span.of_int_ms (Int.max 0 ms)); Ivar.read t.stop ]
;;

let end_run t reason =
  if Option.is_none t.fatal then t.fatal <- Some reason;
  Ivar.fill_if_empty t.stop ()
;;

let close_outcome ws =
  let describe code reason =
    sprintf
      "%s: %s"
      (Sexp.to_string (Websocket.Connection_close_reason.sexp_of_t code))
      reason
  in
  match%map
    Clock_ns.with_timeout (Time_ns.Span.of_sec 5.) (Websocket.close_finished ws)
  with
  | `Result
      ( ((Websocket.Connection_close_reason.Normal_closure | Endpoint_going_away) as code)
      , reason
      , _ ) -> Ok (describe code reason)
  | `Result (code, reason, _) -> Error (describe code reason)
  | `Timeout -> Error "connection lost: no close"
;;

let serve t ws ~ended =
  let reader, writer = Websocket.pipes ws in
  let finish reason = Ivar.fill_if_empty ended reason in
  let { feed; key; secret; subscription; _ } = t.config in
  let session = Session.create feed ~key ~secret subscription in
  let liveness = Conn_health.create ~now_ms:(now_ms ()) in
  (* Pongs and other control frames count as signs of life too. *)
  Bus.iter_exn (Websocket.frame_received ws) [%here] ~f:(fun (_ : Websocket.Opcode.t) ->
    Conn_health.received liveness ~now_ms:(now_ms ()));
  let act = function
    | Session.Send request -> Pipe.write_without_pushback_if_open writer request
    | Subscribed { trades; quotes; bars } ->
      record
        t
        ~conn
        (Event.make
           "subscribed"
           [ "trades", `Int trades; "quotes", `Int quotes; "bars", `Int bars ])
    | Alpaca_error { code; msg; severity } ->
      let count = Error_counts.bump t.counts code in
      let fields = [ "code", `Int code; "msg", `String msg; "count", `Int count ] in
      record t ~conn (Event.make "alpaca-error" fields);
      health t (if code = 407 then "slow_client" else "server_error") fields;
      (match severity with
       | Continue -> ()
       | Fatal ->
         let reason = sprintf "Alpaca error %d: %s" code msg in
         finish (Error reason);
         end_run t reason)
    | Refused reason ->
      record t (Event.make "refused" [ "reason", `String reason ]);
      health t "refused" [ "reason", `String reason ];
      finish (Error reason);
      end_run t reason
  in
  let on_frame frame =
    let stamp = now () in
    let recv_ms = stamp.utc_ns / 1_000_000 in
    Conn_health.received liveness ~now_ms:recv_ms;
    File_writer.add
      t.writer
      (Route.Dir (dir feed))
      ~recv_ms
      (Envelope.line feed ~conn stamp frame);
    List.iter (Session.on_frame session frame) ~f:act
  in
  upon
    (let%bind () = Pipe.iter_without_pushback reader ~f:on_frame in
     close_outcome ws)
    finish;
  upon (Ivar.read t.stop) (fun () -> finish (Ok "stopping"));
  Clock_ns.every
    ~stop:(Deferred.ignore_m (Ivar.read ended))
    (Time_ns.Span.of_int_ms 1000)
    (fun () ->
       List.iter
         (Conn_health.poll liveness ~now_ms:(now_ms ()))
         ~f:(function
           | Conn_health.Send_ping -> Websocket.send_ping ws ""
           | Conn_health.Reopen -> finish (Ok "nothing received for 45 s")));
  let%map reason = Ivar.read ended in
  Pipe.close writer;
  reason
;;

let open_websocket t ~connected =
  match encoding t.config.feed with
  | Json -> Net.websocket t.config.url ~connected
  | Msgpack ->
    Transport.websocket
      t.config.url
      ~headers:(upgrade_headers t.config.feed)
      ~opcode:`Binary
      ~connected
;;

let attempt t backoff =
  let ended = Ivar.create () in
  let transport = ref None in
  let over = ref false in
  let opened = ref false in
  let connected net =
    if !over then don't_wait_for (net.Net.close ()) else transport := Some net
  in
  let life () =
    let%bind ws = open_websocket t ~connected in
    let stamp = now () in
    Backoff.opened backoff ~now:(Float.of_int stamp.utc_ns /. 1e9);
    record t ~conn (Event.make "open" []);
    (match Gaps.reconnected t.gaps stamp with
     | Some (gap_ms, down_ms) ->
       health t "reconnect" [ "gap_ms", `Int gap_ms; "down_utc_ms", `Int down_ms ]
     | None -> health t "open" []);
    opened := true;
    serve t ws ~ended
  in
  let fail exn = Ivar.fill_if_empty ended (Error (Exn.to_string exn)) in
  let%bind outcome = try_with ~rest:(`Call fail) life in
  over := true;
  let event, reason =
    match outcome with
    | Ok (Ok reason) -> "close", reason
    | Ok (Error reason) -> "error", reason
    | Error exn ->
      fail exn;
      ( "error"
      , if !opened then "connection lost: " ^ Exn.to_string exn else Exn.to_string exn )
  in
  record t ~conn (Event.make event [ "reason", `String reason ]);
  if !opened
  then (
    Gaps.disconnected t.gaps (now ());
    health t "disconnect" [ "event", `String event; "reason", `String reason ])
  else health t "connect_failed" [ "reason", `String reason ];
  match !transport with
  | None -> return ()
  | Some net ->
    Clock_ns.with_timeout (Time_ns.Span.of_sec 5.) (net.close ()) |> Deferred.ignore_m
;;

let rec keep_connected t backoff =
  if Ivar.is_full t.stop
  then return ()
  else (
    let%bind () = attempt t backoff in
    if Ivar.is_full t.stop
    then return ()
    else (
      let delay = Backoff.failed backoff ~now:(Float.of_int (now_ms ()) /. 1000.) in
      let%bind () = wait_ms t (Float.to_int (delay *. 1000.)) in
      keep_connected t backoff))
;;

let take_lock ~root =
  Core_unix.mkdir_p root;
  let fd =
    Core_unix.openfile
      (lock_path ~root)
      ~mode:[ O_WRONLY; O_CREAT; O_CLOEXEC ]
      ~perm:0o644
  in
  if Core_unix.flock fd Core_unix.Flock_command.lock_exclusive
  then Ok fd
  else (
    Core_unix.close fd;
    Error (sprintf "%s has a running writer" root))
;;

let symbols list = `List (List.map list ~f:(fun s -> `String s))

let run ?stop config =
  match check_subscription config.feed config.subscription with
  | Error reason -> return (Error reason)
  | Ok () ->
    (match take_lock ~root:config.root with
     | Error reason -> return (Error reason)
     | Ok lock ->
       Random.self_init ();
       let writer = File_writer.create ~root:config.root ~now_ms in
       let health_fd =
         Core_unix.openfile
           (health_path ~root:config.root)
           ~mode:[ O_WRONLY; O_CREAT; O_APPEND; O_CLOEXEC ]
           ~perm:0o644
       in
       let t =
         { config
         ; writer
         ; health_fd
         ; counts = Error_counts.create ()
         ; gaps = Gaps.create ()
         ; stop = Ivar.create ()
         ; fatal = None
         }
       in
       (match stop with
        | Some stop -> upon stop (fun () -> Ivar.fill_if_empty t.stop ())
        | None ->
          Signal.handle [ Signal.term; Signal.int ] ~f:(fun (_ : Signal.t) ->
            Ivar.fill_if_empty t.stop ()));
       let ticking = Ivar.create () in
       Clock_ns.every ~stop:(Ivar.read ticking) (Time_ns.Span.of_int_ms 100) (fun () ->
         File_writer.tick writer);
       let { trades; quotes; bars } = config.subscription in
       record
         t
         (Event.make
            "start"
            [ "feed", `String (feed_to_string config.feed)
            ; "url", `String config.url
            ; "trades", symbols trades
            ; "quotes", symbols quotes
            ; "bars", symbols bars
            ]);
       health
         t
         "start"
         [ "url", `String config.url
         ; "trades", `Int (List.length trades)
         ; "quotes", `Int (List.length (distinct quotes))
         ; "bars", `Int (List.length bars)
         ];
       let connection =
         keep_connected t (Backoff.create ~random:(fun () -> Random.float 1.))
       in
       let%bind () = Ivar.read t.stop in
       let%map () =
         Clock_ns.with_timeout (Time_ns.Span.of_sec 8.) connection |> Deferred.ignore_m
       in
       record t (Event.make "stop" []);
       health
         t
         "stop"
         (Option.value_map t.fatal ~default:[] ~f:(fun reason ->
            [ "fatal", `String reason ]));
       Ivar.fill_exn ticking ();
       File_writer.close writer;
       Core_unix.close health_fd;
       (* Closing the descriptor releases the [flock]. *)
       Core_unix.close lock;
       (match t.fatal with
        | None -> Ok ()
        | Some reason -> Error reason))
;;

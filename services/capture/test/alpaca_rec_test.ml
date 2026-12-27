(* mmalpaca, offline and synthetic: auth framing, the subscription guards, MsgPack, the zstd receipt envelope,
   reconnect gaps (in process against a local fake), and SIGTERM and the writer lock (the built binary). Every frame
   here is made up; the fake server reads requests on its own, and its MsgPack frames are written out by hand so
   that the encoder is checked against bytes it did not make. *)

open Core
open Async
module A = Mmrec.Alpaca_rec
module H = Rec_support.Harness

let check = H.check
let key = "PKTEST"
let secret = "sekrit"
let hex s = String.concat_map s ~f:(fun c -> sprintf "%02x" (Char.to_int c))

let check_bytes ~what ~expected got =
  check
    (String.equal expected got)
    (sprintf "%s: expected %s, got %s" what (hex expected) (hex got))
;;

(* MsgPack, by hand: [{"T":"success","msg":"connected"}] and so on. *)
let welcome_mp = "\x91\x82\xa1T\xa7success\xa3msg\xa9connected"
let authenticated_mp = "\x91\x82\xa1T\xa7success\xa3msg\xadauthenticated"
let ack_mp = "\x91\x83\xa1T\xacsubscription\xa6trades\x90\xa6quotes\x91\xa4TEST"
let error407_mp = "\x91\x83\xa1T\xa5error\xa4code\xcd\x01\x97\xa3msg\xabslow client"

(* A quote whose float bytes hold LF, CR, NUL and 0xff, which a lossy store would mangle. *)
let data_mp i =
  "\x91\x83\xa1T\xa1q\xa1S\xa4TEST\xa2bp\xcb\x0a\x0d\x00\xff\x0a\x0d\x00"
  ^ String.of_char (Char.of_int_exn i)
;;

let auth_mp = "\x83\xa6action\xa4auth\xa3key\xa6PKTEST\xa6secret\xa6sekrit"
let subscribe_mp = "\x82\xa6action\xa9subscribe\xa6quotes\x91\xa4TEST"
let welcome_json = {|[{"T":"success","msg":"connected"}]|}
let authenticated_json = {|[{"T":"success","msg":"authenticated"}]|}

let ack_json =
  {|[{"T":"subscription","trades":["FAKEPACA"],"quotes":["FAKEPACA"],"bars":[]}]|}
;;

let json_data =
  [ {|[{"T":"t","S":"FAKEPACA","i":1,"x":"V","p":100.5,"s":10,"t":"2024-01-02T15:04:05.123456789Z","c":["@"],"z":"C"}]|}
  ; {|[{"T":"q","S":"FAKEPACA"}]|} ^ "\n"
  ; "not json"
  ]
;;

let auth_json = {|{"action":"auth","key":"PKTEST","secret":"sekrit"}|}

let subscribe_json =
  {|{"action":"subscribe","trades":["FAKEPACA"],"quotes":["FAKEPACA"]}|}
;;

let opra_sub = { A.trades = []; quotes = [ "TEST" ]; bars = [] }
let test_sub = { A.trades = [ "FAKEPACA" ]; quotes = [ "FAKEPACA" ]; bars = [] }

let header_value lines name =
  List.find_map lines ~f:(fun line ->
    match String.lsplit2 line ~on:':' with
    | Some (k, v) when String.Caseless.equal (String.strip k) name ->
      Some (String.strip v)
    | _ -> None)
;;

(* A local fake of the Alpaca stream: welcome, then [authenticated] on auth, then the ack and the data on
   subscribe; [then_] may answer a connection's subscribe with an error frame and a hang-up. *)
module Fake = struct
  type script =
    { opcode : [ `Text | `Binary ]
    ; welcome : string
    ; authenticated : string
    ; ack : string
    ; data : string list
    ; then_ : conn:int -> string option
    }

  type t =
    { mutable accepts : int
    ; requests : (int * string list) Queue.t
    ; received : (int * string) Queue.t
    ; subscribed : int Queue.t
    ; stopping : unit Ivar.t
    ; mutable server : (Socket.Address.Inet.t, int) Tcp.Server.t option
    }

  let rec read_request reader acc =
    match%bind Reader.read_line reader with
    | `Eof | `Ok "" -> return (List.rev acc)
    | `Ok line -> read_request reader (line :: acc)
  ;;

  let handle t script reader writer =
    t.accepts <- t.accepts + 1;
    let conn = t.accepts in
    let%bind request = read_request reader [] in
    Queue.enqueue t.requests (conn, request);
    let key = Option.value_exn (header_value request "sec-websocket-key") in
    Writer.write
      writer
      (sprintf
         "HTTP/1.1 101 Switching Protocols\r\n\
          Upgrade: websocket\r\n\
          Connection: Upgrade\r\n\
          Sec-WebSocket-Accept: %s\r\n\
          \r\n"
         (Websocket.sec_websocket_accept_header_value ~sec_websocket_key:key));
    let ws = Websocket.create ~opcode:script.opcode ~role:Server reader writer in
    let from_client, to_client = Websocket.pipes ws in
    let send = Pipe.write_without_pushback_if_open to_client in
    let hang_up = Ivar.create () in
    send script.welcome;
    don't_wait_for
      (Pipe.iter_without_pushback from_client ~f:(fun message ->
         Queue.enqueue t.received (conn, message);
         if String.is_substring message ~substring:"subscribe"
         then (
           send script.ack;
           List.iter script.data ~f:send;
           Queue.enqueue t.subscribed conn;
           Option.iter (script.then_ ~conn) ~f:(fun error ->
             send error;
             Pipe.close to_client;
             upon
               (Clock_ns.after (Time_ns.Span.of_int_ms 200))
               (Ivar.fill_if_empty hang_up)))
         else if String.is_substring message ~substring:"auth"
         then send script.authenticated));
    Deferred.any_unit
      [ Deferred.ignore_m (Websocket.close_finished ws)
      ; Ivar.read t.stopping
      ; Ivar.read hang_up
      ]
  ;;

  let start script =
    let t =
      { accepts = 0
      ; requests = Queue.create ()
      ; received = Queue.create ()
      ; subscribed = Queue.create ()
      ; stopping = Ivar.create ()
      ; server = None
      }
    in
    let%map server =
      Tcp.Server.create
        ~on_handler_error:`Ignore
        (Tcp.Where_to_listen.bind_to Localhost On_port_chosen_by_os)
        (fun _ reader writer -> handle t script reader writer)
    in
    t.server <- Some server;
    t
  ;;

  let url t path =
    sprintf
      "ws://127.0.0.1:%d%s"
      (Tcp.Server.listening_on (Option.value_exn t.server))
      path
  ;;

  let stop t =
    Ivar.fill_if_empty t.stopping ();
    Tcp.Server.close (Option.value_exn t.server)
  ;;
end

let opra_script ~then_ =
  { Fake.opcode = `Binary
  ; welcome = welcome_mp
  ; authenticated = authenticated_mp
  ; ack = ack_mp
  ; data = [ data_mp 1; data_mp 2; data_mp 3 ]
  ; then_
  }
;;

let actions_equal = [%equal: A.Session.action list]

let auth_framing () =
  check_bytes ~what:"MsgPack auth" ~expected:auth_mp (A.auth_message Opra ~key ~secret);
  check_bytes ~what:"JSON auth" ~expected:auth_json (A.auth_message Test ~key ~secret);
  check_bytes
    ~what:"MsgPack subscribe, deduplicated"
    ~expected:subscribe_mp
    (A.subscribe_message Opra { opra_sub with quotes = [ "TEST"; "TEST" ] });
  check_bytes
    ~what:"JSON subscribe"
    ~expected:subscribe_json
    (A.subscribe_message Test test_sub);
  check
    (A.Msgpack.equal
       (A.Msgpack.decode (A.auth_message Opra ~key ~secret))
       (Map [ Str "action", Str "auth"; Str "key", Str key; Str "secret", Str secret ]))
    "MsgPack auth decodes to its map";
  let s = A.Session.create Opra ~key ~secret opra_sub in
  check
    (List.is_empty (A.Session.step s Authenticated))
    "authenticated before connected sends nothing";
  check
    (actions_equal (A.Session.on_frame s welcome_mp) [ Send auth_mp ])
    "connected: auth";
  check (List.is_empty (A.Session.on_frame s welcome_mp)) "a second connected: nothing";
  check
    (actions_equal (A.Session.on_frame s authenticated_mp) [ Send subscribe_mp ])
    "authenticated: subscribe";
  check
    (actions_equal
       (A.Session.on_frame s ack_mp)
       [ Subscribed { trades = 0; quotes = 1; bars = 0 } ])
    "subscription ack";
  check
    (actions_equal
       (A.Session.on_frame s error407_mp)
       [ Alpaca_error { code = 407; msg = "slow client"; severity = Continue } ])
    "407 slow client";
  check (List.is_empty (A.Session.on_frame s (data_mp 1))) "data: nothing";
  let j = A.Session.create Test ~key ~secret test_sub in
  check
    (actions_equal (A.Session.on_frame j welcome_json) [ Send auth_json ])
    "JSON connected: auth";
  check
    (actions_equal (A.Session.on_frame j authenticated_json) [ Send subscribe_json ])
    "JSON authenticated: subscribe";
  check
    ([%equal: A.control list]
       (A.controls
          Test
          {|[{"T":"success","msg":"connected"},{"T":"error","code":413,"msg":"star subscription is not allowed for option quotes"}]|})
       [ Connected
       ; Server_error
           { code = 413; msg = "star subscription is not allowed for option quotes" }
       ])
    "two control messages in one frame";
  check (List.is_empty (A.controls Test "error: not json")) "unparseable: no control";
  return ()
;;

let symbols n = List.init n ~f:(sprintf "SYM%04d")

let cap () =
  let opra quotes = A.check_subscription Opra { opra_sub with quotes } in
  check (Result.is_ok (opra (symbols 1000))) "1000 OPRA quotes accepted";
  check (Result.is_error (opra (symbols 1001))) "1001 OPRA quotes refused";
  check
    (Result.is_ok (opra (symbols 1000 @ symbols 500)))
    "repeated symbols are counted once";
  check (Result.is_error (opra [ "*" ])) "OPRA quote wildcard refused";
  check (Result.is_error (opra [ "SPY241220C00500000"; "SPY*" ])) "OPRA quote * refused";
  check
    (Result.is_ok
       (A.check_subscription Opra { opra_sub with trades = [ "*" ]; quotes = [] }))
    "OPRA trade wildcard allowed";
  check
    (Result.is_error (A.check_subscription Opra { opra_sub with bars = [ "X" ] }))
    "OPRA bars refused";
  check
    (Result.is_ok
       (A.check_subscription
          Sip
          { A.trades = []; quotes = "*" :: symbols 5000; bars = [] }))
    "SIP quotes are not capped";
  check
    (Result.is_error
       (A.check_subscription Test { A.trades = []; quotes = []; bars = [] }))
    "an empty subscription refused";
  let s = A.Session.create Opra ~key ~secret { opra_sub with quotes = symbols 1001 } in
  check (actions_equal (A.Session.on_frame s welcome_mp) [ Send auth_mp ]) "auth is sent";
  (match A.Session.on_frame s authenticated_mp with
   | [ Refused _ ] -> ()
   | actions ->
     failwithf
       "the session sent an oversized subscription: %s"
       (Sexp.to_string [%sexp (List.length actions : int)])
       ());
  let%bind fake = Fake.start (opra_script ~then_:(fun ~conn:_ -> None)) in
  let refuse quotes =
    let root = H.tmp_dir () in
    let%map result =
      A.run
        ~stop:(Deferred.never ())
        { root
        ; feed = Opra
        ; url = Fake.url fake "/v1beta1/opra"
        ; key
        ; secret
        ; subscription = { opra_sub with quotes }
        }
    in
    check (Result.is_error result) "run refuses";
    check
      (not (Sys_unix.file_exists_exn (A.lock_path ~root)))
      "a refused run takes no lock"
  in
  let%bind () = refuse (symbols 1001) in
  let%bind () = refuse [ "*" ] in
  check (fake.accepts = 0) "a refused run never connects";
  Fake.stop fake
;;

let msgpack_round_trip () =
  let module M = A.Msgpack in
  let bytes n = String.init n ~f:(fun i -> Char.of_int_exn (i % 256)) in
  let ints =
    [ 0
    ; 1
    ; 127
    ; 128
    ; 255
    ; 256
    ; 65535
    ; 65536
    ; 0xffff_ffff
    ; 0x1_0000_0000
    ; Int.max_value
    ; -1
    ; -32
    ; -33
    ; -128
    ; -129
    ; -32768
    ; -32769
    ; -0x8000_0000
    ; -0x8000_0001
    ; Int.min_value
    ]
  in
  let values =
    List.map ints ~f:(fun n -> M.Int n)
    @ [ M.Nil; Bool true; Bool false; Float 0.; Float 1.5e300; Float (-2.25) ]
    @ List.map [ 0; 31; 32; 255; 256; 65535; 65536 ] ~f:(fun n -> M.Str (bytes n))
    @ List.map [ 0; 1; 255; 256; 70_000 ] ~f:(fun n -> M.Bin (bytes n))
    @ List.map [ 1; 2; 3; 4; 8; 16; 17; 300; 70_000 ] ~f:(fun n -> M.Ext (-1, bytes n))
    @ List.map [ 15; 16; 70_000 ] ~f:(fun n ->
      M.Array (List.init n ~f:(fun i -> M.Int i)))
    @ List.map [ 15; 16; 70_000 ] ~f:(fun n ->
      M.Map (List.init n ~f:(fun i -> M.Str (Int.to_string i), M.Int i)))
    @ [ M.Array [ Map [ Str "T", Str "q"; Str "x", Array [ Nil; Float 1. ] ] ] ]
  in
  List.iter values ~f:(fun v ->
    if not (M.equal v (M.decode (M.encode v)))
    then
      failwithf
        "MsgPack round trip failed for an encoding of %d bytes"
        (String.length (M.encode v))
        ());
  check_bytes ~what:"407" ~expected:"\xcd\x01\x97" (M.encode (Int 407));
  check_bytes ~what:"-1" ~expected:"\xff" (M.encode (Int (-1)));
  check_bytes ~what:"auth" ~expected:"\xa4auth" (M.encode (Str "auth"));
  check_bytes
    ~what:"1.0"
    ~expected:"\xcb\x3f\xf0\x00\x00\x00\x00\x00\x00"
    (M.encode (Float 1.));
  check_bytes
    ~what:"timestamp 32"
    ~expected:"\xd6\xff\x00\x00\x00\x01"
    (M.encode (Ext (-1, "\x00\x00\x00\x01")));
  check (M.equal (M.decode "\xca\x3f\xc0\x00\x00") (Float 1.5)) "float 32";
  let fails s =
    match M.decode s with
    | exception Failure _ -> true
    | _ -> false
  in
  List.iter
    [ ""
    ; "\xc1"
    ; "\xa5abc"
    ; "\x01\x02"
    ; "\xcf\xff\xff\xff\xff\xff\xff\xff\xff"
    ; "\xdd\xff\xff\xff\xff"
    ; String.make 100 '\x91' ^ "\xc0"
    ]
    ~f:(fun s -> check (fails s) (sprintf "decoding %s should fail" (hex s)));
  return ()
;;

let envelope_round_trip () =
  let root = H.tmp_dir () in
  let base_ms = 1_704_207_845_000 in
  let writer = Mmrec.Writer.create ~root ~now_ms:(fun () -> base_ms) in
  let all_bytes = String.init 256 ~f:Char.of_int_exn in
  let frames =
    [ A.Opra, all_bytes
    ; A.Opra, data_mp 7
    ; A.Opra, ""
    ; A.Sip, List.hd_exn json_data
    ; A.Sip, List.nth_exn json_data 1
    ; A.Sip, "not json"
    ; A.Test, {|{"a" : [1, 2.5e3, "é"]}|}
    ]
  in
  let expected =
    List.mapi frames ~f:(fun i (feed, frame) ->
      let stamp = { A.utc_ns = ((base_ms + i) * 1_000_000) + 123; mono_ns = 5_000 + i } in
      let line = A.Envelope.line feed ~conn:3 stamp frame in
      Mmrec.Writer.add writer (Mmrec.Route.Dir (A.dir feed)) ~recv_ms:(base_ms + i) line;
      feed, { A.Envelope.recv_ms = base_ms + i; conn = 3; stamp; payload = frame })
  in
  Mmrec.Writer.close writer;
  List.iter [ A.Opra; A.Sip; A.Test ] ~f:(fun feed ->
    let files = H.recordings (Filename.concat root (A.dir feed)) in
    check (List.length files = 1) "one file per feed";
    let file = List.hd_exn files in
    let lines, state =
      Mmrec.Recording.fold_lines file ~init:[] ~f:(fun acc line -> line :: acc)
    in
    let lines = List.rev lines in
    check
      (Mmrec.Recording.equal_state state Complete)
      (sprintf "%s: stream %s" file (Mmrec.Recording.state_to_string state));
    check
      (String.equal
         (H.zstd_binary_decode file)
         (String.concat (List.map lines ~f:(fun l -> l ^ "\n"))))
      "the zstd binary reads the same lines";
    let want =
      List.filter_map expected ~f:(fun (f, envelope) ->
        Option.some_if (A.equal_feed f feed) envelope)
    in
    check (List.length lines = List.length want) "every line read back";
    List.iter2_exn lines want ~f:(fun line want ->
      (match Yojson.Safe.from_string line with
       | (_ : Yojson.Safe.t) -> ()
       | exception Yojson.Json_error e -> failwithf "line is not JSON: %s" e ());
      check
        ([%equal: (int * int option) option]
           (Mmrec.Line.envelope line)
           (Some (want.recv_ms, Some 3)))
        "mmrec reads recv and conn";
      match A.Envelope.read line with
      | None -> failwith "unreadable envelope"
      | Some got ->
        check
          (A.Envelope.equal got want)
          (sprintf "payload %s came back as %s" (hex want.payload) (hex got.payload))));
  let sip_lines =
    H.raw_channel_data ~root ~channel:(A.dir Sip) |> String.split ~on:'\n'
  in
  check
    (String.is_substring
       (List.hd_exn sip_lines)
       ~substring:({|,"msg":|} ^ List.hd_exn json_data ^ "}"))
    "strict JSON is spliced byte for byte";
  check
    (List.for_all
       (List.tl_exn sip_lines |> List.filter ~f:(Fn.non String.is_empty))
       ~f:(String.is_substring ~substring:{|"bin":|}))
    "a frame with LF, and one that is not JSON, are stored as bytes";
  return ()
;;

let gaps_and_counts () =
  let g = A.Gaps.create () in
  check
    (Option.is_none (A.Gaps.reconnected g { utc_ns = 0; mono_ns = 0 }))
    "no gap before a disconnect";
  A.Gaps.disconnected g { utc_ns = 1_000_000_000; mono_ns = 10_000_000 };
  A.Gaps.disconnected g { utc_ns = 2_000_000_000; mono_ns = 20_000_000 };
  check
    ([%equal: (int * int) option]
       (A.Gaps.reconnected g { utc_ns = 500_000_000; mono_ns = 1_510_000_000 })
       (Some (1500, 1000)))
    "the gap runs from the first disconnect, on the monotonic clock";
  check
    (Option.is_none (A.Gaps.reconnected g { utc_ns = 0; mono_ns = 2_000_000_000 }))
    "one gap per disconnect";
  let counts = A.Error_counts.create () in
  let show () = Yojson.Safe.to_string (A.Error_counts.to_json counts) in
  check
    (String.equal (show ()) {|{"405":0,"406":0,"407":0,"413":0}|})
    "the four counters start at 0";
  check (A.Error_counts.bump counts 407 = 1) "first 407";
  check (A.Error_counts.bump counts 407 = 2) "second 407";
  check (A.Error_counts.bump counts 500 = 1) "first 500";
  check
    (String.equal (show ()) {|{"405":0,"406":0,"407":2,"413":0,"500":1}|})
    (sprintf "counts: %s" (show ()));
  List.iter [ 402; 405; 413 ] ~f:(fun code ->
    check (A.equal_severity (A.classify code) Fatal) (sprintf "%d is fatal" code));
  List.iter [ 404; 406; 407; 500 ] ~f:(fun code ->
    check (A.equal_severity (A.classify code) Continue) (sprintf "%d continues" code));
  return ()
;;

let read_health root =
  In_channel.read_lines (A.health_path ~root)
  |> List.map ~f:(fun line -> Yojson.Safe.from_string line)
;;

let kind json = Yojson.Safe.Util.(member "kind" json |> to_string)
let count json code = Yojson.Safe.Util.(member "counts" json |> member code |> to_int)

let no_secret root =
  let rec files dir =
    List.concat_map (Sys_unix.ls_dir dir) ~f:(fun name ->
      let path = Filename.concat dir name in
      if Sys_unix.is_directory_exn path then files path else [ path ])
  in
  List.iter (files root) ~f:(fun path ->
    let text =
      if String.is_suffix path ~suffix:".zst"
      then H.zstd_binary_decode path
      else In_channel.read_all path
    in
    check
      (not (String.is_substring text ~substring:secret))
      (sprintf "%s holds the secret" path))
;;

let opra_reconnect () =
  let%bind fake =
    Fake.start (opra_script ~then_:(fun ~conn -> Option.some_if (conn = 1) error407_mp))
  in
  let root = H.tmp_dir () in
  let stop = Ivar.create () in
  let started_ms = H.now_ms () in
  let running =
    A.run
      ~stop:(Ivar.read stop)
      { root
      ; feed = Opra
      ; url = Fake.url fake "/v1beta1/opra"
      ; key
      ; secret
      ; subscription = opra_sub
      }
  in
  let%bind () =
    H.wait_until ~timeout_s:30. ~what:"a second subscribed connection" (fun () ->
      Queue.length fake.subscribed >= 2)
  in
  let%bind () = Clock_ns.after (Time_ns.Span.of_int_ms 500) in
  Ivar.fill_exn stop ();
  let%bind result = running in
  check
    (Result.is_ok result)
    (sprintf "run: %s" (Result.error result |> Option.value ~default:""));
  let%bind () = Fake.stop fake in
  check (Queue.length fake.requests = 2) "two upgrades";
  Queue.iter fake.requests ~f:(fun (conn, lines) ->
    check
      ([%equal: string option]
         (header_value lines "content-type")
         (Some "application/msgpack"))
      (sprintf "upgrade %d asked for MsgPack" conn));
  check
    ([%equal: (int * string) list]
       (Queue.to_list fake.received)
       [ 1, auth_mp; 1, subscribe_mp; 2, auth_mp; 2, subscribe_mp ])
    "each connection authenticated, then subscribed once";
  let envelopes =
    H.raw_channel_data ~root ~channel:(A.dir Opra)
    |> String.split ~on:'\n'
    |> List.filter ~f:(Fn.non String.is_empty)
    |> List.map ~f:(fun line ->
      Option.value_exn ~message:"unreadable envelope" (A.Envelope.read line))
  in
  let session =
    [ welcome_mp; authenticated_mp; ack_mp; data_mp 1; data_mp 2; data_mp 3 ]
  in
  check
    ([%equal: string list]
       (List.map envelopes ~f:(fun e -> e.payload))
       (session @ [ error407_mp ] @ session))
    "every frame stored exactly, in order";
  check
    (List.is_sorted envelopes ~compare:(fun a b ->
       Int.compare a.stamp.mono_ns b.stamp.mono_ns))
    "monotonic receipt times do not go back";
  check
    (List.for_all envelopes ~f:(fun e -> e.recv_ms = e.stamp.utc_ns / 1_000_000))
    "recv is the UTC receipt time in ms";
  List.iter
    (H.recordings (Filename.concat root (A.dir Opra)))
    ~f:(fun file -> ignore (H.zstd_binary_decode file : string));
  let names = List.map (H.events ~root) ~f:(fun (_, _, name, _) -> name) in
  let lifecycle =
    List.filter
      names
      ~f:(List.mem [ "start"; "open"; "close"; "error"; "stop" ] ~equal:String.equal)
    |> List.map ~f:(function
      | "error" -> "close"
      | name -> name)
  in
  check
    ([%equal: string list]
       lifecycle
       [ "start"; "open"; "close"; "open"; "close"; "stop" ])
    (sprintf "events: %s" (String.concat ~sep:" " names));
  check (List.count names ~f:(String.equal "subscribed") = 2) "two subscribed events";
  check (List.mem names "alpaca-error" ~equal:String.equal) "the 407 is an event";
  let health = read_health root in
  let kinds = List.map health ~f:kind in
  check
    ([%equal: string list]
       kinds
       [ "start"; "open"; "slow_client"; "disconnect"; "reconnect"; "disconnect"; "stop" ])
    (sprintf "health: %s" (String.concat ~sep:" " kinds));
  let find k = List.find_exn health ~f:(fun j -> String.equal (kind j) k) in
  check (count (find "slow_client") "407" = 1) "the slow client is counted";
  check (count (find "stop") "407" = 1) "the stop line keeps the count";
  let gap_ms = Yojson.Safe.Util.(member "gap_ms" (find "reconnect") |> to_int) in
  check
    (gap_ms >= 700 && gap_ms <= 5000)
    (sprintf "reconnected after %d ms, expected about the 1 s backoff" gap_ms);
  let report =
    Mmrec.Integrity.check
      ~root
      ~from_:(H.hour_of_ms started_ms)
      ~to_:(H.hour_of_ms (H.now_ms ()))
  in
  check
    (List.exists report.gaps ~f:(fun g -> g.conn = 0 && Option.is_some g.reopened_ms))
    "mmrec check reads the reconnect gap";
  check
    (List.for_all report.entries ~f:(fun e ->
       Mmrec.Recording.equal_state e.state Complete))
    "mmrec check finds every stream complete";
  no_secret root;
  return ()
;;

let mmalpaca_exe = "../bin/mmalpaca.exe"

let process_sigterm_and_lock () =
  let%bind fake =
    Fake.start
      { Fake.opcode = `Text
      ; welcome = welcome_json
      ; authenticated = authenticated_json
      ; ack = ack_json
      ; data = json_data
      ; then_ = (fun ~conn:_ -> None)
      }
  in
  let root = H.tmp_dir () in
  let env = `Extend [ "APCA_API_KEY_ID", key; "APCA_API_SECRET_KEY", secret ] in
  let args =
    [ "run"
    ; root
    ; "--feed"
    ; "test"
    ; "--url"
    ; Fake.url fake "/v2/test"
    ; "--trades"
    ; "FAKEPACA"
    ; "--quotes"
    ; "FAKEPACA"
    ]
  in
  let%bind first = Process.create_exn ~env ~prog:mmalpaca_exe ~args () in
  don't_wait_for (Reader.drain (Process.stdout first));
  don't_wait_for (Reader.drain (Process.stderr first));
  let%bind () =
    H.wait_until ~timeout_s:30. ~what:"the subscription" (fun () ->
      Queue.length fake.subscribed >= 1)
  in
  let exits_with ~env args =
    let%map output =
      Process.create_exn ~env ~prog:mmalpaca_exe ~args ()
      >>= Process.collect_output_and_wait
    in
    ( (match output.exit_status with
       | Ok () -> 0
       | Error (`Exit_non_zero n) -> n
       | Error (`Signal _) -> -1)
    , output.stderr )
  in
  let%bind code, stderr = exits_with ~env args in
  check (code = 1) (sprintf "a second writer on the root exits %d" code);
  check (String.is_substring stderr ~substring:"running writer") stderr;
  let%bind code, _ =
    exits_with
      ~env
      [ "run"
      ; H.tmp_dir ()
      ; "--feed"
      ; "opra"
      ; "--url"
      ; Fake.url fake "/"
      ; "--quotes"
      ; "*"
      ]
  in
  check (code = 2) (sprintf "an OPRA quote wildcard exits %d" code);
  let%bind code, _ =
    exits_with
      ~env:(`Replace [])
      [ "run"
      ; H.tmp_dir ()
      ; "--feed"
      ; "test"
      ; "--url"
      ; Fake.url fake "/"
      ; "--trades"
      ; "X"
      ]
  in
  check (code = 2) (sprintf "missing credentials exit %d" code);
  check (fake.accepts = 1) "only the first ever connected";
  let%bind () = Clock_ns.after (Time_ns.Span.of_int_ms 300) in
  let%bind status, seconds = H.sigterm_and_wait first in
  check (Result.is_ok status) "SIGTERM exits 0";
  check (Float.( < ) seconds 10.) (sprintf "SIGTERM took %.1f s" seconds);
  let%bind () = Fake.stop fake in
  check
    ([%equal: (int * string) list]
       (Queue.to_list fake.received)
       [ 1, auth_json; 1, subscribe_json ])
    "JSON auth, then subscribe";
  check
    (Queue.for_all fake.requests ~f:(fun (_, lines) ->
       Option.is_none (header_value lines "content-type")))
    "a JSON feed sends no Content-Type";
  let payloads =
    H.raw_channel_data ~root ~channel:(A.dir Test)
    |> String.split ~on:'\n'
    |> List.filter ~f:(Fn.non String.is_empty)
    |> List.map ~f:(fun line ->
      (Option.value_exn ~message:"unreadable envelope" (A.Envelope.read line)).payload)
  in
  check
    ([%equal: string list]
       payloads
       ([ welcome_json; authenticated_json; ack_json ] @ json_data))
    "every JSON frame stored exactly";
  let names = List.map (H.events ~root) ~f:(fun (_, _, name, _) -> name) in
  check
    ([%equal: string list] names [ "start"; "open"; "subscribed"; "close"; "stop" ])
    (sprintf "events: %s" (String.concat ~sep:" " names));
  let kinds = List.map (read_health root) ~f:kind in
  check
    ([%equal: string list] kinds [ "start"; "open"; "disconnect"; "stop" ])
    (sprintf "health: %s" (String.concat ~sep:" " kinds));
  no_secret root;
  return ()
;;

(* Pinned byte for byte in services/storage/test/replay_test.ml too, whose replay reader must take these lines. *)
let golden_envelopes () =
  let stamp = { A.utc_ns = 1_717_423_200_123_456_789; mono_ns = 42 } in
  let head =
    {|{"recv":1717423200123,"conn":0,"recv_ns":1717423200123456789,"mono_ns":42|}
  in
  check_bytes
    ~what:"golden OPRA envelope"
    ~expected:(head ^ {|,"len":26,"bin":"kYKhVKdzdWNjZXNzo21zZ6ljb25uZWN0ZWQ="}|} ^ "\n")
    (A.Envelope.line Opra ~conn:0 stamp welcome_mp);
  check_bytes
    ~what:"golden SIP envelope"
    ~expected:(head ^ {|,"msg":[{"T":"success","msg":"connected"}]}|} ^ "\n")
    (A.Envelope.line Sip ~conn:0 stamp welcome_json);
  check_bytes
    ~what:"golden SIP envelope with a newline"
    ~expected:
      (head
       ^ {|,"len":36,"bin":"W3siVCI6InN1Y2Nlc3MiLAoibXNnIjoiY29ubmVjdGVkIn1d"}|}
       ^ "\n")
    (A.Envelope.line Sip ~conn:0 stamp "[{\"T\":\"success\",\n\"msg\":\"connected\"}]");
  return ()
;;

(* [Net.websocket] against a bare server that answers the upgrade, then reports the request lines and the first
   byte of the client's first frame (FIN plus opcode: 0x81 text, 0x82 binary). *)
let upgrade_probe
      ?headers
      ?opcode
      ?(url = fun port -> sprintf "ws://127.0.0.1:%d/v1beta1/opra" port)
      ()
  =
  let got = Ivar.create () in
  let accepts = ref 0 in
  let%bind server =
    Tcp.Server.create
      ~on_handler_error:`Ignore
      (Tcp.Where_to_listen.bind_to Localhost On_port_chosen_by_os)
      (fun _ reader writer ->
         incr accepts;
         let%bind request = Fake.read_request reader [] in
         let key = Option.value_exn (header_value request "sec-websocket-key") in
         Writer.write
           writer
           (sprintf
              "HTTP/1.1 101 Switching Protocols\r\n\
               Upgrade: websocket\r\n\
               Connection: Upgrade\r\n\
               Sec-WebSocket-Accept: %s\r\n\
               \r\n"
              (Websocket.sec_websocket_accept_header_value ~sec_websocket_key:key));
         let buf = Bytes.create 1 in
         match%map Reader.really_read reader buf with
         | `Ok -> Ivar.fill_if_empty got (request, Some (Bytes.get buf 0))
         | `Eof _ -> Ivar.fill_if_empty got (request, None))
  in
  let port = Tcp.Server.listening_on server in
  let%bind outcome =
    try_with (fun () ->
      let%bind ws = Mmrec.Net.websocket ?headers ?opcode (url port) ~connected:ignore in
      let _, to_server = Websocket.pipes ws in
      let%bind () = Pipe.write to_server "x" in
      let%map seen = Clock_ns.with_timeout (Time_ns.Span.of_sec 5.) (Ivar.read got) in
      Pipe.close to_server;
      match seen with
      | `Result seen -> seen
      | `Timeout -> failwith "no frame reached the server")
  in
  let%map () = Tcp.Server.close server in
  port, outcome, !accepts
;;

let net_headers_and_frames () =
  let%bind port, outcome, _ = upgrade_probe () in
  (match outcome with
   | Error exn -> check false (sprintf "default upgrade failed: %s" (Exn.to_string exn))
   | Ok (request, first) ->
     check
       ([%equal: char option] first (Some '\x81'))
       "the default client frame is a final text frame";
     check
       ([%equal: string option]
          (header_value request "host")
          (Some (sprintf "127.0.0.1:%d" port)))
       "Host carries the non-default port";
     check
       (Option.is_none (header_value request "content-type"))
       "no extra header by default");
  let%bind _, outcome, _ =
    upgrade_probe
      ~headers:[ "Content-Type", "application/msgpack"; "X-Probe", "1" ]
      ~opcode:`Binary
      ()
  in
  (match outcome with
   | Error exn -> check false (sprintf "MsgPack upgrade failed: %s" (Exn.to_string exn))
   | Ok (request, first) ->
     check
       ([%equal: char option] first (Some '\x82'))
       "a binary opcode sends final binary frames";
     let index name =
       List.findi request ~f:(fun _ line ->
         String.Caseless.is_prefix line ~prefix:(name ^ ":"))
       |> Option.map ~f:fst
     in
     check
       ([%equal: string option]
          (header_value request "content-type")
          (Some "application/msgpack"))
       "the extra header is sent";
     check
       (match index "Sec-WebSocket-Version", index "Content-Type", index "X-Probe" with
        | Some v, Some c, Some x -> v < c && c < x
        | _ -> false)
       "extra headers follow the upgrade headers, in order");
  let refused =
    [ [ "Bad Name", "v" ]
    ; [ "", "v" ]
    ; [ "X-Smuggle", "v\r\nInjected: 1" ]
    ; [ "X-Nul", "a\000b" ]
    ; [ "Host", "elsewhere" ]
    ; [ "sec-websocket-key", "chosen" ]
    ]
  in
  let%bind () =
    Deferred.List.iter ~how:`Sequential refused ~f:(fun headers ->
      let%map _, outcome, accepts = upgrade_probe ~headers () in
      check
        (match outcome with
         | Error exn ->
           String.is_substring (Exn.to_string exn) ~substring:"websocket handshake"
         | Ok _ -> false)
        (sprintf "header %S refused" (fst (List.hd_exn headers)));
      check (accepts = 0) "a refused header never connects")
  in
  let%map _, outcome, accepts =
    upgrade_probe ~url:(fun port -> sprintf "http://127.0.0.1:%d/x" port) ()
  in
  check
    (match outcome with
     | Error exn -> String.is_substring (Exn.to_string exn) ~substring:"scheme"
     | Ok _ -> false)
    "a non-websocket URL scheme is refused";
  check (accepts = 0) "a refused URL never connects"
;;

let () =
  H.main "mmalpaca: offline synthetic tests" (fun () ->
    H.run_all
      [ "auth framing", auth_framing
      ; "subscription cap", cap
      ; "MsgPack round trip", msgpack_round_trip
      ; "zstd receipt envelope round trip", envelope_round_trip
      ; "golden envelopes shared with the fabric replay", golden_envelopes
      ; "Net.websocket extra headers and binary frames", net_headers_and_frames
      ; "gaps and error counts", gaps_and_counts
      ; "OPRA reconnect gap logging", opra_reconnect
      ; "SIGTERM and the writer lock", process_sigterm_and_lock
      ])
;;

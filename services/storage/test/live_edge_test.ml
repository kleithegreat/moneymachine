(* Synthetic, offline fixtures for the Astra F1/F2 48-hour kill-test core. Dates are
   arbitrary 2024 sessions; nothing here reads data or the network. *)

open Core
module W = Mmfabric.Alpaca_wire
module M = W.Msgpack
module G = W.Receipt_gate
module F1 = Mmfabric.F1_exhaustion
module F2 = Mmfabric.F2_options

let s = W.ns_per_s
let ms = 1_000_000
let ts str = W.parse_rfc3339 str |> Result.ok_or_failwith

let hex h =
  String.filter h ~f:(fun c -> not (Char.is_whitespace c))
  |> String.to_list
  |> List.chunks_of ~length:2
  |> List.map ~f:(fun cs ->
    Char.of_int_exn (Int.of_string ("0x" ^ String.of_char_list cs)))
  |> String.of_char_list
;;

let print_result sexp_of = function
  | Ok v -> print_s (sexp_of v)
  | Error e -> printf "Error: %s\n" e
;;

(* ---- Timestamps ---- *)

let%expect_test "RFC-3339 nanosecond timestamps" =
  List.iter
    [ "2024-06-03T13:30:00Z"
    ; "2024-06-03T13:30:00.123456789Z"
    ; "2024-06-03T09:30:00.5-04:00"
    ; "2024-02-29T23:59:59.000000001+00:00"
    ; "1969-12-31T23:59:59.999999999Z"
    ; "2024-06-03T13:30:00.1234567891Z"
    ; "2024-06-03T13:30:00"
    ; "2023-02-29T00:00:00Z"
    ; "2024-06-03 13:30:00Z"
    ]
    ~f:(fun str ->
      match W.parse_rfc3339 str with
      | Ok ns -> printf "%s -> %d -> %s\n" str ns (W.format_rfc3339 ns)
      | Error e -> printf "%s\n" e);
  [%expect
    {|
    2024-06-03T13:30:00Z -> 1717421400000000000 -> 2024-06-03T13:30:00.000000000Z
    2024-06-03T13:30:00.123456789Z -> 1717421400123456789 -> 2024-06-03T13:30:00.123456789Z
    2024-06-03T09:30:00.5-04:00 -> 1717421400500000000 -> 2024-06-03T13:30:00.500000000Z
    2024-02-29T23:59:59.000000001+00:00 -> 1709251199000000001 -> 2024-02-29T23:59:59.000000001Z
    1969-12-31T23:59:59.999999999Z -> -1 -> 1969-12-31T23:59:59.999999999Z
    bad RFC-3339 timestamp "2024-06-03T13:30:00.1234567891Z": fraction must have 1 to 9 digits
    bad RFC-3339 timestamp "2024-06-03T13:30:00": zone
    bad RFC-3339 timestamp "2023-02-29T00:00:00Z": day
    bad RFC-3339 timestamp "2024-06-03 13:30:00Z": layout
    |}]
;;

(* ---- SIP JSON ---- *)

let%expect_test "SIP trades, quotes, corrections, cancels and control messages" =
  let frame =
    {|[{"T":"success","msg":"authenticated"},
       {"T":"t","S":"CAT","i":52983525029461,"x":"V","p":350.12,"s":100,"c":["@","I"],"t":"2024-06-03T14:00:00.000000123Z","z":"A"},
       {"T":"q","S":"CAT","ax":"N","ap":350.13,"as":3,"bx":"Q","bp":350,"bs":5,"c":["R"],"t":"2024-06-03T14:00:00.5Z","z":"A"},
       {"T":"c","S":"CAT","x":"V","oi":52983525029461,"op":350.12,"os":100,"oc":["@","I"],"ci":52983525029462,"cp":350.11,"cs":100,"cc":["@"],"t":"2024-06-03T14:00:01Z","z":"A"},
       {"T":"x","S":"CAT","i":52983525029462,"x":"V","p":350.11,"s":100,"a":"C","t":"2024-06-03T14:00:02Z","z":"A"},
       {"T":"error","code":406,"msg":"connection limit exceeded"}]|}
  in
  (match W.Sip.parse_frame frame with
   | Ok msgs -> List.iter msgs ~f:(fun m -> print_s (W.Sip.sexp_of_msg m))
   | Error e -> print_endline e);
  [%expect
    {|
    (Success authenticated)
    (Trade
     ((symbol CAT) (id 52983525029461) (exchange V) (price 350.12) (size 100)
      (conditions (@ I)) (t_ns 1717423200000000123) (tape A)))
    (Quote
     ((symbol CAT) (ask_exchange N) (ask_price 350.13) (ask_size 3)
      (bid_exchange Q) (bid_price 350) (bid_size 5) (conditions (R))
      (t_ns 1717423200500000000) (tape A)))
    (Correction
     ((symbol CAT) (exchange V) (orig_id 52983525029461) (orig_price 350.12)
      (orig_size 100) (orig_conditions (@ I)) (corr_id 52983525029462)
      (corr_price 350.11) (corr_size 100) (corr_conditions (@))
      (t_ns 1717423201000000000) (tape A)))
    (Cancel_error
     ((symbol CAT) (id 52983525029462) (exchange V) (price 350.11) (size 100)
      (action Cancel) (t_ns 1717423202000000000) (tape A)))
    (Error (code 406) (msg "connection limit exceeded"))
    |}];
  let bad =
    [ {|[{"T":"t","S":"CAT","i":1,"x":"V","p":1,"s":1,"c":[],"t":"2024-06-03T14:00:00Z"}]|}
    ; {|[{"T":"t","S":"CAT","i":1,"x":"V","p":1,"s":1.5,"c":[],"t":"2024-06-03T14:00:00Z","z":"A"}]|}
    ; {|[{"T":"t","S":"CAT","S":"JPM","i":1,"x":"V","p":1,"s":1,"c":[],"t":"2024-06-03T14:00:00Z","z":"A"}]|}
    ; {|[{"T":"x","S":"CAT","i":1,"x":"V","p":1,"s":1,"a":"Z","t":"2024-06-03T14:00:00Z","z":"A"}]|}
    ; {|[{"T":"b","S":"CAT"}]|}
    ; {|{"T":"t"}|}
    ; {|[{"T":"q","S":"CAT","ax":"N","ap":1,"as":1,"bx":"Q","bp":1,"bs":1,"c":[],"t":"2024-06-03T14:00:00","z":"A"}]|}
    ]
  in
  List.iter bad ~f:(fun f ->
    match W.Sip.parse_frame f with
    | Ok _ -> print_endline "accepted"
    | Error e -> print_endline e);
  [%expect
    {|
    missing field "z"
    field "s": want integer
    duplicate key "S"
    cancel action "Z"
    unknown SIP message type "b"
    SIP frame is not a JSON array
    bad RFC-3339 timestamp "2024-06-03T14:00:00": zone
    |}]
;;

(* ---- MsgPack ---- *)

let%expect_test "MsgPack decoder against hand-assembled bytes" =
  List.iter
    [ "93 01 cc ff d0 80"
    ; "ca 3f c0 00 00"
    ; "cb 3f f8 00 00 00 00 00 00"
    ; "d9 03 61 62 63"
    ; "de 00 01 a1 6b c0"
    ; "c4 02 00 ff"
    ; "d3 ff ff ff ff ff ff ff ff"
    ; "cf 3f ff ff ff ff ff ff ff"
    ; "cf 7f ff ff ff ff ff ff ff"
    ; "92 01"
    ; "01 02"
    ; "c1"
    ; "dd ff ff ff ff"
    ]
    ~f:(fun h ->
      printf "%-28s " h;
      print_result M.sexp_of_t (M.decode (hex h)));
  [%expect
    {|
    93 01 cc ff d0 80            (Array ((Int 1) (Int 255) (Int -128)))
    ca 3f c0 00 00               (Float 1.5)
    cb 3f f8 00 00 00 00 00 00   (Float 1.5)
    d9 03 61 62 63               (Str abc)
    de 00 01 a1 6b c0            (Map (((Str k) Nil)))
    c4 02 00 ff                  (Bin "\000\255")
    d3 ff ff ff ff ff ff ff ff   (Int -1)
    cf 3f ff ff ff ff ff ff ff   (Int 4611686018427387903)
    cf 7f ff ff ff ff ff ff ff   Error: 64-bit integer out of OCaml int range at byte 9
    92 01                        Error: truncated at byte 1 (need 2)
    01 02                        Error: 1 trailing bytes
    c1                           Error: reserved byte 0xc1 at 0
    dd ff ff ff ff               Error: truncated at byte 5 (need 4294967295)
    |}]
;;

let%expect_test "MsgPack timestamps: 32-, 64- and 96-bit extensions" =
  let t = ts "2024-06-03T14:00:00.123456789Z" in
  let ts64 =
    let sec = t / s
    and nsec = t % s in
    let w = Int64.(shift_left (of_int nsec) 34 lor of_int sec) in
    let b = Stdlib.Bytes.create 8 in
    Stdlib.Bytes.set_int64_be b 0 w;
    M.Ext (-1, Stdlib.Bytes.to_string b)
  in
  List.iter
    [ M.decode (hex "d6 ff 00 00 00 01") |> Result.ok_or_failwith
    ; ts64
    ; M.timestamp_ext t
    ; M.timestamp_ext (-1)
    ; M.Ext (1, "abcd")
    ]
    ~f:(fun v ->
      match M.timestamp_ns v with
      | Ok ns -> print_endline (W.format_rfc3339 ns)
      | Error e -> print_endline e);
  [%expect
    {|
    1970-01-01T00:00:01.000000000Z
    2024-06-03T14:00:00.123456789Z
    2024-06-03T14:00:00.123456789Z
    1969-12-31T23:59:59.999999999Z
    not a timestamp extension: (Ext 1 abcd)
    |}]
;;

let%test_unit "MsgPack encode/decode round-trips at every width boundary" =
  let ints =
    [ 0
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
  let str n = String.make n 'x' in
  let values =
    List.map ints ~f:(fun i -> M.Int i)
    @ List.map [ 0; 31; 32; 255; 256; 65535; 65536 ] ~f:(fun n -> M.Str (str n))
    @ List.map [ 0; 255; 256; 65536 ] ~f:(fun n -> M.Bin (str n))
    @ List.map [ 1; 2; 3; 4; 8; 16; 17; 256; 65536 ] ~f:(fun n -> M.Ext (5, str n))
    @ [ M.Nil
      ; M.Bool true
      ; M.Bool false
      ; M.Float 0.1
      ; M.Float (-1e300)
      ; M.Float Float.infinity
      ; M.Array (List.init 15 ~f:(fun i -> M.Int i))
      ; M.Array (List.init 16 ~f:(fun i -> M.Int i))
      ; M.Array (List.init 65536 ~f:(fun _ -> M.Nil))
      ; M.Map (List.init 15 ~f:(fun i -> M.Int i, M.Str "v"))
      ; M.Map (List.init 16 ~f:(fun i -> M.Int i, M.Array [ M.Nil ]))
      ; M.Map (List.init 65536 ~f:(fun i -> M.Int i, M.Nil))
      ]
  in
  List.iter values ~f:(fun v ->
    match M.decode (M.encode v) with
    | Ok v' when M.equal v v' -> ()
    | r -> raise_s [%message "round trip" (v : M.t) (r : (M.t, string) Result.t)])
;;

let opra_trade
      ?(c = M.Str "I")
      ?(t = M.Str "2024-06-03T14:00:00.000000001Z")
      sym
      price
      size
  =
  M.Map
    [ M.Str "T", M.Str "t"
    ; M.Str "S", M.Str sym
    ; M.Str "t", t
    ; M.Str "p", M.Float price
    ; M.Str "s", M.Int size
    ; M.Str "x", M.Str "C"
    ; M.Str "c", c
    ]
;;

let opra_quote ~t sym bid ask =
  M.Map
    [ M.Str "T", M.Str "q"
    ; M.Str "S", M.Str sym
    ; M.Str "t", M.timestamp_ext t
    ; M.Str "bx", M.Str "W"
    ; M.Str "bp", M.Float bid
    ; M.Str "bs", M.Int 12
    ; M.Str "ax", M.Str "C"
    ; M.Str "ap", M.Float ask
    ; M.Str "as", M.Int 7
    ; M.Str "c", M.Str "A"
    ]
;;

let opra_error code msg =
  M.Map [ M.Str "T", M.Str "error"; M.Str "code", M.Int code; M.Str "msg", M.Str msg ]
;;

let%expect_test "OPRA MsgPack frames: trades, quotes and 405/407/413 errors" =
  let t = ts "2024-06-03T14:00:00.25Z" in
  let frame =
    M.encode
      (M.Array
         [ opra_trade "AAPL240703C00200000" 7.95 10
         ; opra_quote ~t "AAPL240703C00200000" 7.85 7.95
         ; opra_error 405 "symbol limit exceeded"
         ; opra_error 407 "slow client"
         ; opra_error 413 "star subscription is not allowed"
         ; M.Map [ M.Str "T", M.Str "success"; M.Str "msg", M.Str "connected" ]
         ])
  in
  (match W.Opra.parse_frame frame with
   | Ok msgs -> List.iter msgs ~f:(fun m -> print_s (W.Opra.sexp_of_msg m))
   | Error e -> print_endline e);
  [%expect
    {|
    (Trade
     ((symbol AAPL240703C00200000) (t_ns 1717423200000000001) (price 7.95)
      (size 10) (exchange C) (condition I)))
    (Quote
     ((symbol AAPL240703C00200000) (t_ns 1717423200250000000) (bid_exchange W)
      (bid_price 7.85) (bid_size 12) (ask_exchange C) (ask_price 7.95)
      (ask_size 7) (condition A)))
    (Error (code Symbol_limit_exceeded) (msg "symbol limit exceeded"))
    (Error (code Slow_client) (msg "slow client"))
    (Error (code Wildcard_not_allowed) (msg "star subscription is not allowed"))
    (Success connected)
    |}];
  List.iter
    [ M.encode (M.Array [ opra_trade ~c:(M.Int 73) "X" 1. 1 ])
    ; M.encode (M.Array [ opra_trade ~t:(M.Int 0) "X" 1. 1 ])
    ; M.encode (M.Array [ M.Map [ M.Str "T", M.Str "t" ] ])
    ; M.encode (M.Array [ M.Map [ M.Int 1, M.Str "t" ] ])
    ; M.encode (opra_trade "X" 1. 1)
    ; String.drop_suffix (M.encode (M.Array [ opra_trade "X" 1. 1 ])) 1
    ]
    ~f:(fun f ->
      match W.Opra.parse_frame f with
      | Ok _ -> print_endline "accepted"
      | Error e -> print_endline e);
  [%expect
    {|
    field "c": want string
    field "t": want RFC-3339 string or timestamp
    missing field "S"
    OPRA message key is not a string
    OPRA frame is not a MsgPack array
    truncated at byte 64 (need 1)
    |}]
;;

(* ---- Receipt gate ---- *)

let quote ?(bid_size = 10) ?(ask_size = 10) ?(latency = 5 * ms) sym ~t ~mid ~half =
  { W.symbol = sym
  ; exchange_ns = t
  ; receipt_ns = t + latency
  ; bid = mid -. half
  ; bid_size
  ; ask = mid +. half
  ; ask_size
  }
;;

let trade ?(latency = 5 * ms) ?(cond = "@") ?(venue = "V") sym ~t ~price ~size
  : W.trade_obs
  =
  { symbol = sym
  ; exchange_ns = t
  ; receipt_ns = t + latency
  ; price
  ; size
  ; conditions = [ cond ]
  ; venue
  }
;;

let%expect_test "receipt gate: quote age, late receipt, 407, gaps and disconnects" =
  let g = G.create () in
  let t0 = ts "2024-06-03T14:00:00Z" in
  let obs ev ~at = G.observe g ~receipt_ns:at ev in
  let q = quote "CAT" ~t:t0 ~mid:350. ~half:0.01 in
  obs (G.Quote q) ~at:q.receipt_ns;
  (* Aligned: the quote is 0.5 s old. *)
  let tr = trade "CAT" ~t:(t0 + (s / 2)) ~price:349.99 ~size:100 in
  obs (G.Trade tr) ~at:tr.receipt_ns;
  (* A fresh quote exists in exchange time but arrives after this trade is decided. *)
  let late = quote ~latency:(400 * ms) "CAT" ~t:(t0 + (1500 * ms)) ~mid:350. ~half:0.01 in
  let tr2 = trade "CAT" ~t:(t0 + (1600 * ms)) ~price:350.01 ~size:200 in
  obs (G.Trade tr2) ~at:tr2.receipt_ns;
  obs (G.Quote late) ~at:late.receipt_ns;
  let tr3 = trade "CAT" ~t:(t0 + (2 * s)) ~price:350.01 ~size:300 in
  obs (G.Trade tr3) ~at:tr3.receipt_ns;
  let tr4 = trade "JPM" ~t:(t0 + (2 * s)) ~price:200. ~size:50 in
  obs (G.Trade tr4) ~at:tr4.receipt_ns;
  printf
    "quote known at tr2: %b; at tr3: %b\n"
    (Option.is_some
       (G.quote_at g ~symbol:"CAT" ~at:tr2.exchange_ns ~decision_ns:tr2.receipt_ns))
    (Option.is_some
       (G.quote_at g ~symbol:"CAT" ~at:tr3.exchange_ns ~decision_ns:tr3.receipt_ns));
  obs (G.Error 407) ~at:(t0 + (3 * s));
  obs G.Disconnect ~at:(t0 + (10 * s));
  obs G.Control ~at:(t0 + (9 * s));
  print_s (G.sexp_of_stats (G.stats g));
  printf
    "alignment %s healthy %b\n"
    (Option.value_map (G.alignment_fraction g) ~default:"-" ~f:(sprintf "%.3f"))
    (G.healthy (G.stats g));
  [%expect
    {|
    quote known at tr2: false; at tr3: true
    ((messages 9) (quotes 2) (trades 4) (aligned_trades 2) (aligned_volume 400)
     (trade_volume 650) (quote_age_violations 1) (missing_quote 1)
     (slow_client_407 1) (subscription_errors 0) (other_errors 0) (disconnects 1)
     (gaps 1) (max_gap_ns 7000000000) (max_backlog_ns 400000000)
     (backlog_violations 0) (receipt_regressions 1))
    alignment 0.615 healthy false
    |}]
;;

let%test_unit "Tape.prevailing agrees with the list scan" =
  let st = Random.State.make [| 42 |] in
  let base = ts "2024-06-03T14:00:00Z" in
  let quotes =
    List.init 400 ~f:(fun i ->
      let t = base + Random.State.int st (60 * s) in
      let crossed = Random.State.int st 10 = 0 in
      { W.symbol = "X"
      ; exchange_ns = (if i % 7 = 0 then base + (i / 7 * s) else t)
      ; receipt_ns = t + Random.State.int st (3 * s)
      ; bid = (if crossed then 101. else 99.)
      ; bid_size = 1
      ; ask = 100.
      ; ask_size = 1
      })
  in
  let tape = W.Tape.of_quotes quotes in
  for _ = 1 to 2000 do
    let at = base + Random.State.int st (65 * s) in
    let decision_ns = at + Random.State.int st (3 * s) - s in
    let max_age_ns = Random.State.int st (2 * s) in
    let got = W.Tape.prevailing tape ~at ~decision_ns ~max_age_ns in
    let want = W.prevailing quotes ~at ~decision_ns ~max_age_ns in
    if not ([%equal: W.quote_obs option] got want)
    then
      raise_s [%message "mismatch" (got : W.quote_obs option) (want : W.quote_obs option)]
  done
;;

(* ---- F1 fixtures ---- *)

let params : F1.params =
  { half_life_s = 60.
  ; kappa = 0.5
  ; kappa_f = 6.
  ; lambda_a = 2.
  ; lambda_e = 0.5
  ; sigma_a = 1.
  ; sigma_e = 1.
  ; sigma_f = 1.
  ; theta_a = 3.
  ; theta_e = 0.5
  ; theta_f = 1.
  ; r_a = 0.2
  ; r_e = 0.8
  ; r_f = 0.5
  }
;;

type scenario =
  | Exhaustion (** Temporary sell program that stops 30 s after [t0]. *)
  | Permanent (** Fundamental repricing: low flow, no decay. *)
  | Ongoing (** Program pauses its size, keeps its cadence, then resumes. *)
  | Runaway (** Selling never stops: stabilization fails. *)
[@@deriving sexp_of]

let vbar = 3000.
let half = 0.005
let n_plan = 206

(* Regime, net sell flow [q] in units of [vbar], sell prints and replenishment
   for 1-based bin [j]. *)
let plan scen j : F1.regime * float * int * bool =
  let a_r = j % 5 = 0 in
  match scen with
  | Exhaustion ->
    if j <= 48
    then Active, 0.2, 3, a_r
    else if j <= 66
    then Active, 1.5, 3, a_r
    else if j % 2 = 1
    then Exhausted, 0.1, 1, j % 5 <> 0
    else Exhausted, 0., 0, false
  | Permanent ->
    let q = if j >= 37 && j <= 60 then 0.3 else 0. in
    Fundamental, q, 1, j % 2 = 1
  | Ongoing ->
    let q = if (j >= 49 && j <= 60) || (j >= 85 && j <= 114) then 1.5 else 0.2 in
    Active, q, 3, a_r
  | Runaway -> Active, (if j <= 48 then 0.2 else 1.5), 3, a_r
;;

(* Displacement path D_1..D_n from the structural recursion with zero noise. *)
let d_path scen =
  let rho = F1.rho params in
  let p = ref 0.
  and i = ref 0. in
  Array.init n_plan ~f:(fun j0 ->
    let z, q, _, _ = plan scen (j0 + 1) in
    let kappa, lambda =
      match z with
      | Active -> params.kappa, params.lambda_a
      | Exhausted -> params.kappa, params.lambda_e
      | Fundamental -> params.kappa_f, 0.
    in
    p := !p +. (kappa *. q);
    i := (rho *. !i) +. (lambda *. q);
    !p +. !i)
;;

let cfg = F1.default_config

let episode_obs scen (pair : F1.pair) ~t0 ~stock_px ~hedge_px =
  let a = t0 - cfg.lookback_ns in
  let n_s = Float.iround_down_exn (cfg.notional /. stock_px) in
  let to_mid d = stock_px -. (d *. cfg.notional /. (10_000. *. Float.of_int n_s)) in
  let path = d_path scen in
  let tick = s / 2 in
  let pre = List.init 140 ~f:(fun k -> a - (70 * s) + (k * tick)) in
  let quotes_s =
    List.map pre ~f:(fun t -> quote pair.stock ~t ~mid:stock_px ~half)
    @ List.concat
        (List.init n_plan ~f:(fun j0 ->
           let _, _, _, r = plan scen (j0 + 1) in
           let lo = a + (j0 * cfg.bin_ns) in
           List.init 10 ~f:(fun k ->
             let bid_size = if r && k >= 3 then 15 else 10 in
             quote ~bid_size pair.stock ~t:(lo + (k * tick)) ~mid:(to_mid path.(j0)) ~half)))
  in
  let quotes_h =
    List.init
      (140 + (n_plan * 10))
      ~f:(fun k -> quote pair.hedge ~t:(a - (70 * s) + (k * tick)) ~mid:hedge_px ~half)
  in
  let trades =
    List.concat
      (List.init n_plan ~f:(fun j0 ->
         let _, q, n, _ = plan scen (j0 + 1) in
         let lo = a + (j0 * cfg.bin_ns) in
         let m = to_mid path.(j0) in
         let sell_vol = Float.iround_nearest_exn (q *. vbar) in
         if n = 0
         then []
         else if sell_vol = 0
         then
           [ trade pair.stock ~t:(lo + s) ~price:(m -. half) ~size:100
           ; trade pair.stock ~t:(lo + (1500 * ms)) ~price:(m +. half) ~size:100
           ]
         else
           List.init n ~f:(fun k ->
             trade
               pair.stock
               ~t:(lo + s + (k * 100 * ms))
               ~price:(m -. half)
               ~size:(sell_vol / n))))
  in
  quotes_s @ quotes_h, trades
;;

let px (pair : F1.pair) = if String.equal pair.stock "CAT" then 350., 130. else 200., 45.
let open1 = ts "2024-06-03T13:30:00Z"
let open2 = ts "2024-06-04T13:30:00Z"
let minute open_ m = open_ + (m * 60 * s)

let plant episodes =
  let parts =
    List.map episodes ~f:(fun (scen, pair, t0) ->
      let stock_px, hedge_px = px pair in
      episode_obs scen pair ~t0 ~stock_px ~hedge_px)
  in
  F1.feed_of_obs (List.concat_map parts ~f:fst) (List.concat_map parts ~f:snd)
;;

let two_sessions =
  [ Exhaustion, F1.cat_xli, minute open1 60
  ; Permanent, F1.jpm_xlf, minute open1 120
  ; Ongoing, F1.cat_xli, minute open1 210
  ; Exhaustion, F1.jpm_xlf, minute open1 300
  ; Exhaustion, F1.jpm_xlf, minute open2 60
  ; Permanent, F1.cat_xli, minute open2 150
  ; Ongoing, F1.jpm_xlf, minute open2 240
  ]
;;

let minutes = F1.schedule ~session_open_ns:open1 @ F1.schedule ~session_open_ns:open2
let feed = lazy (plant two_sessions)

let label (ep : F1.episode) =
  let open_ = if ep.t0 < open2 then open1 else open2 in
  sprintf
    "%s/%s day%d +%dmin"
    ep.pair.stock
    ep.pair.hedge
    (if ep.t0 < open2 then 1 else 2)
    ((ep.t0 - open_) / (60 * s))
;;

let opt = Option.value_map ~default:"-" ~f:(sprintf "%.3f")

let%expect_test "F1 schedule covers 10:00-15:45 ET" =
  let m = F1.schedule ~session_open_ns:open1 in
  printf
    "%d minutes, %s .. %s\n"
    (List.length m)
    (W.format_rfc3339 (List.hd_exn m))
    (W.format_rfc3339 (List.last_exn m));
  [%expect
    {| 346 minutes, 2024-06-03T14:00:00.000000000Z .. 2024-06-03T19:45:00.000000000Z |}]
;;

let%expect_test "F1 planted exhaustion vs permanent repricing vs ongoing program" =
  let feed = force feed in
  let gs, verdict =
    F1.run_gate
      cfg
      ~params
      feed
      ~minutes
      ~vbar:(fun _ -> vbar)
      ~risk_scale:(fun _ -> 1.)
      ~borrow:(fun _ -> F1.Verified)
      ~execution_capacity:F1.Verified
  in
  List.iter gs ~f:(fun g ->
    let ep = g.episode in
    printf
      "%s %s D(t0)=%.2f D(d)=%s\n"
      (label ep)
      (Sexp.to_string (F1.sexp_of_outcome ep.outcome))
      ep.d_t0
      (opt ep.d_d);
    Option.iter g.diagnostics ~f:(fun (d : F1.diagnostics) ->
      printf
        "  p_E=%.4f C_slow=%s dR=%s C_impact=%s I_E(d)=%.2f G_E=%.2f selected=%b\n"
        d.p_exhausted
        (opt d.c_slow)
        (opt d.delta_r)
        (opt d.c_impact)
        d.i_e_d
        d.g_e
        (F1.challenger_selects d));
    Option.iter g.execution ~f:(fun (e : F1.execution) ->
      printf
        "  D*=%.2f gross=%.2f spread=%.3f fixed=%.3f Y=%.2f\n"
        e.d_u
        e.gross
        e.spread_cost
        e.fixed_commission
        e.optimistic_net));
  List.iter verdict.tests ~f:(fun t ->
    printf "%-22s %s  %s\n" t.name (if t.passed then "pass" else "KILL") t.detail);
  printf "killed=%b\n" verdict.killed;
  [%expect
    {|
    CAT/XLI day1 +60min Entered D(t0)=43.87 D(d)=32.081
      p_E=1.0000 C_slow=0.167 dR=0.583 C_impact=0.402 I_E(d)=13.34 G_E=13.32 selected=true
      D*=31.43 gross=9.16 spread=1.047 fixed=2.667 Y=5.45
    JPM/XLF day1 +120min Entered D(t0)=43.20 D(d)=43.200
      p_E=0.0000 C_slow=1.000 dR=0.000 C_impact=- I_E(d)=2.00 G_E=0.00 selected=false
      D*=43.20 gross=0.00 spread=2.720 fixed=3.553 Y=-6.27
    CAT/XLI day1 +210min Entered D(t0)=43.87 D(d)=29.062
      p_E=0.0000 C_slow=1.000 dR=-0.083 C_impact=1.000 I_E(d)=11.29 G_E=0.00 selected=false
      D*=32.09 gross=-23.04 spread=1.047 fixed=2.667 Y=-26.75
    JPM/XLF day1 +300min Entered D(t0)=43.87 D(d)=32.081
      p_E=1.0000 C_slow=0.167 dR=0.583 C_impact=0.402 I_E(d)=13.34 G_E=13.32 selected=true
      D*=31.43 gross=9.16 spread=2.720 fixed=3.553 Y=2.89
    JPM/XLF day2 +60min Entered D(t0)=43.87 D(d)=32.081
      p_E=1.0000 C_slow=0.167 dR=0.583 C_impact=0.402 I_E(d)=13.34 G_E=13.32 selected=true
      D*=31.43 gross=9.16 spread=2.720 fixed=3.553 Y=2.89
    CAT/XLI day2 +150min Entered D(t0)=43.20 D(d)=43.200
      p_E=0.0000 C_slow=1.000 dR=0.000 C_impact=- I_E(d)=2.00 G_E=0.00 selected=false
      D*=43.20 gross=0.00 spread=1.047 fixed=2.667 Y=-3.71
    JPM/XLF day2 +240min Entered D(t0)=43.87 D(d)=29.062
      p_E=0.0000 C_slow=1.000 dR=-0.083 C_impact=1.000 I_E(d)=11.29 G_E=0.00 selected=false
      D*=32.09 gross=-23.04 spread=2.720 fixed=3.553 Y=-29.31
    incidence              pass  distinct baseline=7 challenger=3 rejected=4
    identifiability        pass  constraints hold
    measurement            pass  7/7 complete
    physical_ceiling       pass  mean 26.0131 over 3
    nominal_economics      pass  mean 3.7429 over 3
    incremental_economics  pass  mu_delta 11.5753 (k=0.4286, n_c=3)
    borrow_feasibility     pass  7/7 eligible with verified hedge borrow
    execution_feasibility  pass  Verified
    killed=false
    |}]
;;

let%expect_test "F1 kill gate: missing borrow/capacity evidence and thin incidence" =
  let feed = force feed in
  let run ~borrow ~execution_capacity ~minutes =
    snd
      (F1.run_gate
         cfg
         ~params
         feed
         ~minutes
         ~vbar:(fun _ -> vbar)
         ~risk_scale:(fun _ -> 1.)
         ~borrow:(fun _ -> borrow)
         ~execution_capacity)
  in
  let show (v : F1.verdict) =
    List.iter v.tests ~f:(fun t ->
      if not t.passed then printf "  KILL %s: %s\n" t.name t.detail);
    printf "  killed=%b\n" v.killed
  in
  print_endline "unverified evidence:";
  show (run ~borrow:Unverified ~execution_capacity:Unverified ~minutes);
  print_endline "day 2 only:";
  show
    (run
       ~borrow:Verified
       ~execution_capacity:Verified
       ~minutes:(F1.schedule ~session_open_ns:open2));
  print_endline "unidentifiable parameters:";
  let bad = { params with lambda_e = 3.; theta_e = 4. } in
  show
    (snd
       (F1.run_gate
          cfg
          ~params:bad
          feed
          ~minutes
          ~vbar:(fun _ -> vbar)
          ~risk_scale:(fun _ -> 1.)
          ~borrow:(fun _ -> Verified)
          ~execution_capacity:Verified));
  [%expect
    {|
    unverified evidence:
      KILL borrow_feasibility: 0/7 eligible with verified hedge borrow
      KILL execution_feasibility: Unverified
      killed=true
    day 2 only:
      KILL incidence: distinct baseline=3 challenger=1 rejected=2
      killed=true
    unidentifiable parameters:
      KILL incidence: distinct baseline=7 challenger=0 rejected=7
      KILL identifiability: lambda_A > lambda_E; theta_E < theta_A
      KILL physical_ceiling: no selected episodes
      KILL nominal_economics: no selected episodes
      KILL incremental_economics: undefined
      killed=true
    |}]
;;

let%expect_test "F1 baseline line 16 locks the pair even when stabilization fails" =
  let t0 = minute open1 60 in
  let feed = plant [ Runaway, F1.cat_xli, t0 ] in
  F1.baseline_scan cfg feed F1.universe ~minutes
  |> List.iter ~f:(fun (ep : F1.episode) ->
    printf
      "%s %s D(t0)=%.2f D(d)=%s\n"
      (label ep)
      (Sexp.to_string (F1.sexp_of_outcome ep.outcome))
      ep.d_t0
      (opt ep.d_d));
  (* Without the lock the next minute's 5-minute return would trigger again. *)
  let mid t = Option.value_exn (F1.mid_at cfg feed "CAT" t) in
  let next = t0 + (60 * s) in
  printf
    "next-minute return %.1f bp\n"
    (10_000. *. ((mid next /. mid (next - cfg.lookback_ns)) -. 1.));
  [%expect
    {|
    CAT/XLI day1 +60min Unstable D(t0)=43.87 D(d)=79.405
    next-minute return -61.0 bp
    |}]
;;

let%expect_test "F1 half-life selection recovers the planted 60 s" =
  let feed = force feed in
  let events =
    F1.baseline_scan cfg feed F1.universe ~minutes
    |> List.filter_map ~f:(fun ep ->
      Option.map (F1.features cfg feed ep ~vbar) ~f:(fun (f : F1.features) -> f.bins))
  in
  printf
    "%d events, selected h=%.0f s\n"
    (List.length events)
    (F1.select_half_life { params with half_life_s = 300. } events);
  [%expect {| 7 events, selected h=60 s |}]
;;

let%expect_test "F1 ceilings reproduce the section 2 tables" =
  List.iter F1.half_life_grid ~f:(fun h ->
    printf
      "h=%3.0f s recovered in 10 min %.6f\n"
      h
      (F1.recovery_fraction ~half_life_s:h ~horizon_s:600.));
  printf
    "pi_max(D=10, C=6, f=0.75) = %.3f\n"
    (F1.pi_max ~cost:6. ~adverse:0. ~f:0.75 ~d_star:10.);
  List.iter [ 5.; 10.; 15.; 20.; 30.; 40. ] ~f:(fun d ->
    printf "D*=%2.0f:" d;
    List.iter [ 4.; 6.; 10.; 15. ] ~f:(fun c ->
      let p = F1.pi_max ~cost:c ~adverse:0. ~f:1. ~d_star:d in
      if Float.(p <= 0.) then printf "  impossible" else printf "  %5.1f%%" (100. *. p));
    print_endline "");
  List.iter [ 20.; 30.; 45.; 90.; 180.; 360.; 720. ] ~f:(fun n ->
    printf "N=%3.0f MDE %.3f SD\n" n (F1.mde ~sigma:1. ~n_eff:n));
  printf
    "N_required: mu=4 -> %s, mu=2 -> %s, mu=0 -> %s\n"
    (Option.value_map (F1.n_required ~sigma:20. ~mu:4.) ~default:"-" ~f:Int.to_string)
    (Option.value_map (F1.n_required ~sigma:20. ~mu:2.) ~default:"-" ~f:Int.to_string)
    (Option.value_map (F1.n_required ~sigma:20. ~mu:0.) ~default:"-" ~f:Int.to_string);
  List.iter [ 0.25; 0.5; 1.; 2.; 4. ] ~f:(fun r ->
    printf
      "r_eff=%.2f max permanent share (180 d) %.1f%%\n"
      r
      (100.
       *. F1.pi_max_confirm
            ~cost:6.
            ~adverse:0.
            ~f:1.
            ~d_star:20.
            ~sigma:20.
            ~days:180.
            ~r_eff:r));
  printf
    "data cost %.2f bp; four $1 minimums on $15k %.2f bp\n"
    (F1.data_cost_bp ~notional:15_000. ~months:1. ~trades:100)
    (F1.fixed_commission ~notional:15_000. [ 42, 350.; 115, 130.; 42, 350.; 115, 130. ]);
  [%expect
    {|
    h= 30 s recovered in 10 min 0.999999
    h= 60 s recovered in 10 min 0.999023
    h=120 s recovered in 10 min 0.968750
    h=300 s recovered in 10 min 0.750000
    h=600 s recovered in 10 min 0.500000
    pi_max(D=10, C=6, f=0.75) = 0.200
    D*= 5:   20.0%  impossible  impossible  impossible
    D*=10:   60.0%   40.0%  impossible  impossible
    D*=15:   73.3%   60.0%   33.3%  impossible
    D*=20:   80.0%   70.0%   50.0%   25.0%
    D*=30:   86.7%   80.0%   66.7%   50.0%
    D*=40:   90.0%   85.0%   75.0%   62.5%
    N= 20 MDE 0.762 SD
    N= 30 MDE 0.623 SD
    N= 45 MDE 0.508 SD
    N= 90 MDE 0.359 SD
    N=180 MDE 0.254 SD
    N=360 MDE 0.180 SD
    N=720 MDE 0.127 SD
    N_required: mu=4 -> 291, mu=2 -> 1163, mu=0 -> -
    r_eff=0.25 max permanent share (180 d) 19.2%
    r_eff=0.50 max permanent share (180 d) 34.1%
    r_eff=1.00 max permanent share (180 d) 44.6%
    r_eff=2.00 max permanent share (180 d) 52.0%
    r_eff=4.00 max permanent share (180 d) 57.3%
    data cost 0.66 bp; four $1 minimums on $15k 2.67 bp
    |}]
;;

let%expect_test "F1 risk matching and distinct episodes" =
  let rm =
    F1.risk_match
      [ { y = 9.; risk_scale = 1.; selected = true }
      ; { y = -3.; risk_scale = 1.; selected = false }
      ; { y = -40.; risk_scale = 2.; selected = false }
      ; { y = 6.; risk_scale = 1.; selected = true }
      ]
  in
  print_s (F1.sexp_of_risk_match rm);
  printf
    "clusters %d %d\n"
    (F1.distinct_clusters [ 0, 10; 5, 20; 21, 30; 30, 31 ])
    (F1.distinct_clusters []);
  [%expect
    {|
    ((n_c 2) (k 0.4) (mu_plus (7.5)) (mu_delta (13.100000000000001)))
    clusters 2 0
    |}]
;;

(* ---- F2 fixtures ---- *)

let%expect_test "F2 OPRA condition buckets" =
  let codes = [ "I"; "S"; "a"; "e"; "f"; "j"; "k"; "s"; "A"; "G"; "H"; "t"; ""; "IS" ] in
  List.iter codes ~f:(fun c ->
    printf "%-3S %s\n" c (Sexp.to_string (F2.sexp_of_bucket (F2.bucket_of_condition c))));
  [%expect
    {|
    "I" Single_auto
    "S" Single_iso
    "a" Single_other
    "e" Single_other
    "f" Complex_f_j
    "j" Complex_f_j
    "k" Complex_k_s
    "s" Complex_k_s
    "A" Canceled
    "G" Canceled
    "H" Other
    "t" Other
    ""  Other
    "IS" Other
    |}]
;;

let%expect_test "F2 Black-Scholes IV and delta are self-consistent" =
  let spot = 200.
  and tau = 30. /. 365. in
  List.iter
    [ F2.Call, 200., 0.3; Call, 210., 0.3; Put, 190., 0.45; Put, 200., 0.05 ]
    ~f:(fun (right, strike, sigma) ->
      let price = F2.bs_price right ~spot ~strike ~tau ~sigma in
      let iv = F2.implied_vol right ~spot ~strike ~tau ~price in
      printf
        "%s K=%.0f price=%.4f iv=%s delta=%.4f\n"
        (Sexp.to_string (F2.sexp_of_right right))
        strike
        price
        (opt iv)
        (F2.bs_delta right ~spot ~strike ~tau ~sigma));
  let c = F2.bs_price Call ~spot ~strike:205. ~tau ~sigma:0.3 in
  let p = F2.bs_price Put ~spot ~strike:205. ~tau ~sigma:0.3 in
  printf "parity residual %.2e\n" (c -. p -. (spot -. 205.));
  printf
    "below intrinsic %s, above spot %s, expired %s\n"
    (opt (F2.implied_vol Call ~spot ~strike:190. ~tau ~price:9.))
    (opt (F2.implied_vol Call ~spot ~strike:190. ~tau ~price:201.))
    (opt (F2.implied_vol Call ~spot ~strike:190. ~tau:0. ~price:11.));
  printf
    "touch signs: ask %d bid %d inside %d crossed %d\n"
    (F2.touch_sign ~bid:7.85 ~ask:7.95 ~price:7.95)
    (F2.touch_sign ~bid:7.85 ~ask:7.95 ~price:7.85)
    (F2.touch_sign ~bid:7.85 ~ask:7.95 ~price:7.9)
    (F2.touch_sign ~bid:7.95 ~ask:7.85 ~price:7.95);
  [%expect
    {|
    Call K=200 price=6.8603 iv=0.300 delta=0.5172
    Call K=210 price=3.1329 iv=0.300 delta=0.3000
    Put K=190 price=5.8104 iv=0.450 delta=-0.3220
    Put K=200 price=1.1437 iv=0.050 delta=-0.4971
    parity residual 1.42e-14
    below intrinsic -, above spot -, expired -
    touch signs: ask 1 bid -1 inside 0 crossed 0
    |}]
;;

let f2cfg = F2.default_config
let sigma = 0.3
let spot0 = 200.
let etf_px = 220.
let day1 = ts "2024-06-03T13:30:00Z"
let day2 = ts "2024-06-04T13:30:00Z"
let expiry = ts "2024-07-03T20:00:00Z"
let tau_ref = F2.year_fraction ~from_ns:day1 ~to_ns:expiry

let contract symbol right strike : F2.contract =
  { symbol; underlying = "AAPL"; strike; expiry_ns = expiry; right; multiplier = 100. }
;;

let c200 = contract "AAPL240703C00200000" Call 200.
let c210 = contract "AAPL240703C00210000" Call 210.
let p190 = contract "AAPL240703P00190000" Put 190.
let contracts = [ c200; c210; p190 ]

type demand =
  | Directional (** Persistent call buying; dealers hedge after entry. *)
  | Disguised (** Vertical spreads: explicit f/k legs plus I-tagged package legs. *)
  | Fast_hedge (** Same call buying, but the underlying reprices before entry. *)

(* Underlying jumps 50 bp at these times and stays there. *)
let jump_time kind (w : F2.window) =
  match kind with
  | Directional -> Some (w.entry + (60 * s))
  | Fast_hedge -> Some (w.t0 + (201 * s) + (s / 2))
  | Disguised -> None
;;

let f2_obs plan =
  let windows =
    List.map plan ~f:(fun (kind, t0) ->
      kind, F2.make_window f2cfg ~t0 ~underlying:"AAPL" ~etf:"XLK")
  in
  let jumps = List.filter_map windows ~f:(fun (k, w) -> jump_time k w) in
  let spot t = spot0 *. Float.int_pow 1.005 (List.count jumps ~f:(fun j -> j <= t)) in
  (* Option prices are rounded to cents and use a fixed tenor, so they move only
     with the underlying. *)
  let opt_mid (c : F2.contract) t =
    Float.round_decimal
      (F2.bs_price c.right ~spot:(spot t) ~strike:c.strike ~tau:tau_ref ~sigma)
      ~decimal_digits:2
  in
  let tick = s / 2 in
  let quotes =
    List.concat_map windows ~f:(fun (_, w) ->
      List.init
        (((w.exit_ - w.t0) / tick) + 20)
        ~f:(fun k ->
          let t = w.t0 - (5 * s) + (k * tick) in
          [ quote "AAPL" ~t ~mid:(spot t) ~half:0.005
          ; quote "XLK" ~t ~mid:etf_px ~half:0.005
          ]
          @ List.map contracts ~f:(fun c ->
            quote c.symbol ~t ~mid:(opt_mid c t) ~half:0.05))
      |> List.concat)
  in
  let opt_trade ?(cond = "I") ?(venue = "C") (c : F2.contract) t ~side =
    let m = opt_mid c t in
    let price =
      match side with
      | `Buy -> m +. 0.05
      | `Sell -> m -. 0.05
      | `Mid -> m
    in
    trade ~cond ~venue c.symbol ~t ~price ~size:10
  in
  let trades =
    List.concat_map windows ~f:(fun (kind, w) ->
      let at k = w.t0 + (10 * s) + (k * 7 * s) in
      match kind with
      | Directional | Fast_hedge ->
        List.init 40 ~f:(fun k ->
          opt_trade ~cond:(if k % 8 = 0 then "S" else "I") c200 (at k) ~side:`Buy)
      | Disguised ->
        List.concat
          (List.init 20 ~f:(fun k ->
             [ opt_trade c200 (at k) ~side:`Buy
             ; opt_trade ~venue:"X" c210 (at k + (10 * ms)) ~side:`Sell
             ; opt_trade ~cond:"f" c200 (at k + (3 * s)) ~side:`Buy
             ; opt_trade ~cond:"k" ~venue:"X" p190 (at k + (3 * s)) ~side:`Sell
             ]))
        @ [ opt_trade ~cond:"A" c200 (at 30) ~side:`Buy
          ; opt_trade ~cond:"a" c200 (at 31) ~side:`Buy
          ; opt_trade c200 (at 32) ~side:`Mid
          ])
  in
  F2.feed_of_obs quotes trades, windows
;;

let observe_all plan =
  let feed, windows = f2_obs plan in
  List.map windows ~f:(fun (_, w) ->
    Option.value_exn (F2.observe f2cfg feed ~contracts ~notional:10_000. w))
;;

let window_at day k = day + (((15 * 4) + (k * 15)) * 60 * s)

let%expect_test "F2 planted directional demand vs disguised spreads vs fast hedging" =
  let obs =
    observe_all
      [ Directional, window_at day2 0
      ; Disguised, window_at day2 1
      ; Fast_hedge, window_at day2 2
      ]
  in
  List.iter2_exn obs [ "directional"; "disguised"; "fast hedge" ] ~f:(fun o name ->
    printf "%s:\n" name;
    List.iter o.by_shift ~f:(fun m ->
      printf
        "  shift %+d s: D=%.0f G=%.0f A=%.0f D_base=%.0f D_robust(0.5)=%.0f rho_kill=%s \
         aligned=%d/%d\n"
        (m.shift_ns / s)
        m.d
        m.g
        m.a
        m.d_base
        (F2.d_robust ~rho:0.5 m)
        (opt (F2.rho_kill m))
        m.aligned_volume
        m.eligible_volume);
    Option.iter o.responses ~f:(fun r ->
      printf
        "  R_obs=%.2f R_wait=%.2f R_post=%.2f R_pre(+1)=%.2f\n"
        r.r_obs
        r.r_wait
        r.r_post
        (F2.r_pre ~direction:1 r));
    printf "  cost entry=%s observed=%s\n" (opt o.cost_entry) (opt o.cost_observed));
  let gate_b, dist = F2.gate_b f2cfg obs in
  print_s (F2.sexp_of_gate gate_b);
  List.iter dist.overall ~f:(fun (b, r) ->
    printf
      "  %-12s count=%3d volume=%4d |dollar delta|=%.0f bound=%.0f\n"
      (Sexp.to_string (F2.sexp_of_bucket b))
      r.count
      r.volume
      r.abs_dollar_delta
      r.bound_exposure);
  printf
    "venues: %s\n"
    (String.concat
       ~sep:" "
       (List.map dist.by_venue ~f:(fun ((v, b), r) ->
          sprintf "%s/%s:%d" v (Sexp.to_string (F2.sexp_of_bucket b)) r.count)));
  [%expect
    {|
    directional:
      shift -1 s: D=4137794 G=4137794 A=0 D_base=4137800 D_robust(0.5)=2068897 rho_kill=1.000 aligned=400/400
      shift +0 s: D=4137794 G=4137794 A=0 D_base=4137800 D_robust(0.5)=2068897 rho_kill=1.000 aligned=400/400
      shift +1 s: D=4137794 G=4137794 A=0 D_base=4137800 D_robust(0.5)=2068897 rho_kill=1.000 aligned=400/400
      R_obs=0.00 R_wait=0.00 R_post=50.00 R_pre(+1)=0.00
      cost entry=4.955 observed=4.953
    disguised:
      shift -1 s: D=879761 G=3463416 A=108579 D_base=879715 D_robust(0.5)=0 rho_kill=0.223 aligned=410/410
      shift +0 s: D=879761 G=3463416 A=108579 D_base=879715 D_robust(0.5)=0 rho_kill=0.223 aligned=410/410
      shift +1 s: D=879761 G=3463416 A=108579 D_base=879715 D_robust(0.5)=0 rho_kill=0.223 aligned=410/410
      R_obs=0.00 R_wait=0.00 R_post=0.00 R_pre(+1)=0.00
      cost entry=4.952 observed=4.952
    fast hedge:
      shift -1 s: D=4549448 G=4549448 A=0 D_base=4405084 D_robust(0.5)=2274724 rho_kill=1.000 aligned=400/400
      shift +0 s: D=4549448 G=4549448 A=0 D_base=4405084 D_robust(0.5)=2274724 rho_kill=1.000 aligned=400/400
      shift +1 s: D=4549448 G=4549448 A=0 D_base=4405084 D_robust(0.5)=2274724 rho_kill=1.000 aligned=400/400
      R_obs=49.75 R_wait=0.00 R_post=0.00 R_pre(+1)=49.75
      cost entry=4.950 observed=4.950
    ((name B_condition_integrity) (passed true) (reasons ()))
      Single_auto  count=111 volume=1110 |dollar delta|=11173334 bound=0
      Single_iso   count= 10 volume= 100 |dollar delta|=1085903 bound=0
      Single_other count=  1 volume=  10 |dollar delta|=108579 bound=0
      Complex_f_j  count= 20 volume= 200 |dollar delta|=2171588 bound=0
      Complex_k_s  count= 20 volume= 200 |dollar delta|=980013 bound=0
      Canceled     count=  1 volume=  10 |dollar delta|=108579 bound=0
      Other        count=  0 volume=   0 |dollar delta|=0 bound=0
    venues: C/Single_auto:91 C/Single_iso:10 C/Single_other:1 C/Complex_f_j:20 C/Canceled:1 X/Single_auto:20 X/Complex_k_s:20
    |}];
  let only_disguised = observe_all [ Disguised, window_at day2 1 ] in
  print_s (F2.sexp_of_gate (fst (F2.gate_b f2cfg only_disguised)));
  [%expect
    {|
    ((name B_condition_integrity) (passed false)
     (reasons ("no window keeps |D| > A + 0.5G under every timing alignment")))
    |}]
;;

let%expect_test "F2 Gate C: calibrate on session 1, trade session 2 out of sample" =
  let session1 =
    observe_all [ Directional, window_at day1 0; Directional, window_at day1 2 ]
  in
  let session2 =
    observe_all
      [ Directional, window_at day2 0
      ; Disguised, window_at day2 1
      ; Fast_hedge, window_at day2 2
      ]
  in
  let show (gate, cal, decisions) =
    print_s (F2.sexp_of_calibration cal);
    List.iter decisions ~f:(fun (d : F2.decision) ->
      printf
        "  dir=%+d J=%.2f base=%+d net=%.2f base_net=%.2f\n"
        d.direction
        d.j_hat
        d.base_direction
        d.structural_net
        d.baseline_net);
    print_s (F2.sexp_of_gate gate)
  in
  print_endline "mixed session 2:";
  show (F2.gate_c f2cfg ~session1 ~session2);
  [%expect
    {|
    mixed session 2:
    ((lambda_total 1.1784193389149515E-05) (lambda_post 1.1784193389149515E-05))
      dir=+1 J=24.38 base=+1 net=32.50 base_net=32.50
      dir=+0 J=0.00 base=+1 net=0.00 base_net=-17.50
      dir=+0 J=0.00 base=+1 net=0.00 base_net=-17.50
    ((name C_remaining_impact) (passed true) (reasons ()))
    |}];
  print_endline "session 2 without directional demand:";
  show (F2.gate_c f2cfg ~session1 ~session2:(List.tl_exn session2));
  [%expect
    {|
    session 2 without directional demand:
    ((lambda_total 1.1784193389149515E-05) (lambda_post 1.1784193389149515E-05))
      dir=+0 J=0.00 base=+1 net=0.00 base_net=-17.50
      dir=+0 J=0.00 base=+1 net=0.00 base_net=-17.50
    ((name C_remaining_impact) (passed false)
     (reasons
      ("no qualifying structural opportunity" "post-delay gross 0.00 bp <= 0"
       "pessimistic net 0.00 bp <= 0")))
    |}];
  print_endline "calibrated on fast hedging:";
  let fast1 =
    observe_all [ Fast_hedge, window_at day1 0; Fast_hedge, window_at day1 2 ]
  in
  show (F2.gate_c f2cfg ~session1:fast1 ~session2);
  [%expect
    {|
    calibrated on fast hedging:
    ((lambda_total 1.1183304804743446E-05) (lambda_post 0))
      dir=+0 J=0.00 base=+1 net=0.00 base_net=32.50
      dir=+0 J=0.00 base=+1 net=0.00 base_net=-17.50
      dir=+0 J=0.00 base=+1 net=0.00 base_net=-17.50
    ((name C_remaining_impact) (passed false)
     (reasons
      ("no qualifying structural opportunity" "post-delay gross 0.00 bp <= 0"
       "pessimistic net 0.00 bp <= 0")))
    |}]
;;

let%expect_test "F2 Gate A: feed health, alignment and timing reversal" =
  let _, windows = f2_obs [ Directional, window_at day2 0 ] in
  let obs = observe_all [ Directional, window_at day2 0 ] in
  (* Replay the same synthetic stream through receipt gates in receipt order. *)
  let opra = G.create ()
  and sip = G.create () in
  let w = snd (List.hd_exn windows) in
  let tick = s / 2 in
  List.init (((w.exit_ - w.t0) / tick) + 20) ~f:(fun k -> w.t0 - (5 * s) + (k * tick))
  |> List.iter ~f:(fun t ->
    G.observe
      sip
      ~receipt_ns:(t + (5 * ms))
      (G.Quote (quote "AAPL" ~t ~mid:spot0 ~half:0.005));
    G.observe
      opra
      ~receipt_ns:(t + (5 * ms))
      (G.Quote (quote c200.symbol ~t ~mid:7. ~half:0.05)));
  let show g = print_s (F2.sexp_of_gate g) in
  show (F2.gate_a f2cfg ~opra:(G.stats opra) ~sip:(G.stats sip) ~subscribed:960 obs);
  (* The replay's last quote is received at exit + 4.505 s. *)
  G.observe opra ~receipt_ns:(w.exit_ + (5 * s)) (G.Error 407);
  G.observe opra ~receipt_ns:(w.exit_ + (6 * s)) (G.Error 413);
  show (F2.gate_a f2cfg ~opra:(G.stats opra) ~sip:(G.stats sip) ~subscribed:959 obs);
  let clean = G.stats (G.create ()) in
  let flipped =
    List.map obs ~f:(fun o ->
      { o with
        by_shift =
          List.map o.by_shift ~f:(fun m ->
            if m.shift_ns > 0 then { m with d = -.m.d; aligned_volume = 0 } else m)
      })
  in
  show (F2.gate_a f2cfg ~opra:clean ~sip:clean ~subscribed:960 flipped);
  let misaligned =
    List.map obs ~f:(fun o ->
      { o with
        by_shift =
          List.map o.by_shift ~f:(fun m ->
            { m with aligned_volume = m.eligible_volume * 98 / 100 })
      })
  in
  show (F2.gate_a f2cfg ~opra:clean ~sip:clean ~subscribed:960 misaligned);
  [%expect
    {|
    ((name A_feed_integrity) (passed true) (reasons ()))
    ((name A_feed_integrity) (passed false)
     (reasons
      ("407 slow client: 1" "405/413 subscription errors: 1"
       "subscribed 959/960")))
    ((name A_feed_integrity) (passed false)
     (reasons ("direction reversed under timing stress: 1")))
    ((name A_feed_integrity) (passed false)
     (reasons ("aligned volume 392/400 below 0.99")))
    |}]
;;

let%expect_test "F2 classification uses only quotes received by the decision clock" =
  let t0 = window_at day2 0 in
  let late =
    { (quote c200.symbol ~t:(t0 - (200 * ms)) ~mid:7. ~half:0.05) with
      receipt_ns = t0 + (2 * s)
    }
  in
  let uq = quote "AAPL" ~t:(t0 - (200 * ms)) ~mid:spot0 ~half:0.005 in
  let feed = F2.feed_of_obs [ late; uq ] [] in
  let classify ?(cond = "I") ?(shift_ns = 0) ~price decision_ns =
    let tr = trade ~cond c200.symbol ~t:t0 ~price ~size:10 in
    print_s
      (F2.sexp_of_classified (F2.classify f2cfg feed c200 tr ~shift_ns ~decision_ns))
  in
  classify ~price:7.05 (t0 + s);
  classify ~price:7.05 (t0 + (3 * s));
  classify ~price:6.95 (t0 + (3 * s));
  classify ~price:7. (t0 + (3 * s));
  classify ~shift_ns:(-s) ~price:7.05 (t0 + (3 * s));
  classify ~cond:"g" ~price:7.05 (t0 + (3 * s));
  [%expect
    {|
    (Ambiguous (size 10) (iv ()) (reason "stale or missing option quote"))
    (Trusted (size 10) (sign 1) (iv 0.3101241204278552)
     (delta 0.51750000000001151) (dollar_delta 103500.0000000023))
    (Trusted (size 10) (sign -1) (iv 0.3101241204278552)
     (delta 0.51750000000001151) (dollar_delta -103500.0000000023))
    (Ambiguous (size 10) (iv (0.3101241204278552)) (reason "not at the touch"))
    (Ambiguous (size 10) (iv ()) (reason "stale or missing option quote"))
    (Excluded Complex_f_j)
    |}]
;;

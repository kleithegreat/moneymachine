(* Synthetic, offline replays of mmalpaca envelopes through the F1/F2 gates. Every
   frame is generated here or written out by hand; dates are arbitrary 2024 sessions
   and nothing reads data or the network. The golden envelope lines are pinned
   byte for byte in services/capture/test/alpaca_rec_test.ml too, so the recorder's writer
   and this reader cannot drift apart. *)

open Core
module W = Mmfabric.Alpaca_wire
module M = W.Msgpack
module G = W.Receipt_gate
module F1 = Mmfabric.F1_exhaustion
module F2 = Mmfabric.F2_options
module R = Mmfabric.F1_f2_replay

external zstd_compress : string -> int -> string = "mmfabric_zstd_compress"

let s = W.ns_per_s
let ms = 1_000_000
let ts str = W.parse_rfc3339 str |> Result.ok_or_failwith
let member = Yojson.Safe.Util.member

(* ---- Base64 ---- *)

let%expect_test "base64: RFC 4648 vectors, round trips and strict rejection" =
  List.iter [ ""; "f"; "fo"; "foo"; "foob"; "fooba"; "foobar" ] ~f:(fun v ->
    let e = R.Base64.encode v in
    printf
      "%S -> %S -> %s\n"
      v
      e
      ([%sexp_of: (string, string) Result.t] (R.Base64.decode e) |> Sexp.to_string));
  let st = Random.State.make [| 7 |] in
  for n = 0 to 64 do
    let raw = String.init n ~f:(fun _ -> Char.of_int_exn (Random.State.int st 256)) in
    match R.Base64.decode (R.Base64.encode raw) with
    | Ok back when String.equal back raw -> ()
    | _ -> failwithf "round trip failed at %d" n ()
  done;
  List.iter
    [ "Zg="; "Zg=a"; "Zh=="; "Z==="; "Zm9v!A=="; "=Zg="; "Zg==Zg==" ]
    ~f:(fun bad ->
      printf
        "%S %s\n"
        bad
        (match R.Base64.decode bad with
         | Ok _ -> "accepted"
         | Error e -> e));
  [%expect
    {|
    "" -> "" -> (Ok"")
    "f" -> "Zg==" -> (Ok f)
    "fo" -> "Zm8=" -> (Ok fo)
    "foo" -> "Zm9v" -> (Ok foo)
    "foob" -> "Zm9vYg==" -> (Ok foob)
    "fooba" -> "Zm9vYmE=" -> (Ok fooba)
    "foobar" -> "Zm9vYmFy" -> (Ok foobar)
    "Zg=" base64: length is not a multiple of 4
    "Zg=a" base64: bad character or padding
    "Zh==" base64: nonzero trailing bits
    "Z===" base64: bad character or padding
    "Zm9v!A==" base64: bad character or padding
    "=Zg=" base64: bad character or padding
    "Zg==Zg==" base64: bad character or padding
    |}]
;;

(* ---- Envelopes ---- *)

(* What [Alpaca_rec.Envelope.line] writes for these frames at this stamp. *)
let golden_opra =
  {|{"recv":1717423200123,"conn":0,"recv_ns":1717423200123456789,"mono_ns":42,"len":26,"bin":"kYKhVKdzdWNjZXNzo21zZ6ljb25uZWN0ZWQ="}|}
;;

let golden_sip =
  {|{"recv":1717423200123,"conn":0,"recv_ns":1717423200123456789,"mono_ns":42,"msg":[{"T":"success","msg":"connected"}]}|}
;;

let golden_sip_newline =
  {|{"recv":1717423200123,"conn":0,"recv_ns":1717423200123456789,"mono_ns":42,"len":36,"bin":"W3siVCI6InN1Y2Nlc3MiLAoibXNnIjoiY29ubmVjdGVkIn1d"}|}
;;

let%expect_test "envelopes: golden recorder lines round-trip byte for byte" =
  let welcome_mp = "\x91\x82\xa1T\xa7success\xa3msg\xa9connected" in
  let check storage line payload =
    match R.Envelope.read line with
    | Error e -> printf "Error: %s\n" e
    | Ok env ->
      printf
        "recv=%d conn=%d recv_ns=%d mono=%d payload_ok=%b same_line=%b\n"
        env.recv_ms
        env.conn
        env.recv_ns
        env.mono_ns
        (String.equal env.payload payload)
        (String.equal (R.Envelope.line storage env) (line ^ "\n"))
  in
  check Bin golden_opra welcome_mp;
  check Msg golden_sip {|[{"T":"success","msg":"connected"}]|};
  check Bin golden_sip_newline "[{\"T\":\"success\",\n\"msg\":\"connected\"}]";
  (match R.Envelope.read golden_opra with
   | Ok env ->
     print_s
       ([%sexp_of: W.Opra.msg list Or_error.t]
          (W.Opra.parse_frame env.payload |> Result.map_error ~f:Error.of_string))
   | Error e -> print_endline e);
  List.iter
    [ {|{"recv":1717423200124,"conn":0,"recv_ns":1717423200123456789,"mono_ns":42,"msg":[]}|}
    ; {|{"recv":1717423200123,"conn":0,"recv_ns":1717423200123456789,"mono_ns":42,"len":25,"bin":"kYKhVKdzdWNjZXNzo21zZ6ljb25uZWN0ZWQ="}|}
    ; {|{"recv":1717423200123,"conn":0,"recv_ns":1717423200123456789,"mono_ns":42,"len":3,"bin":"Zm9v","msg":[]}|}
    ; {|{"recv":1717423200123,"conn":0,"recv_ns":1717423200123456789,"len":3,"bin":"Zm9v"}|}
    ; {|{"recv":1717423200123,"conn":0,"recv_ns":1717423200123456789,"mono_ns":42,"len":3,"bin":"Zm9v!"}|}
    ; {|{"recv":1717423200123,"conn":0,"recv_ns":1717423200123456789,"mono_ns":42,"msg":[],"x":1}|}
    ; {|{"recv":1717423200123,"conn":0,"recv_ns":1717423200123456789,"mono_ns":42,"msg":[]}  |}
    ; {|[1,2]|}
    ; {|{"recv":|}
    ]
    ~f:(fun line ->
      match R.Envelope.read line with
      | Ok _ -> print_endline "accepted"
      | Error e -> print_endline e);
  [%expect
    {|
    recv=1717423200123 conn=0 recv_ns=1717423200123456789 mono=42 payload_ok=true same_line=true
    recv=1717423200123 conn=0 recv_ns=1717423200123456789 mono=42 payload_ok=true same_line=true
    recv=1717423200123 conn=0 recv_ns=1717423200123456789 mono=42 payload_ok=true same_line=true
    (Ok ((Success connected)))
    recv disagrees with recv_ns
    len disagrees with bin
    want exactly one of msg or len+bin
    missing integer recv, conn, recv_ns or mono_ns
    base64: length is not a multiple of 4
    msg must be the last field
    msg line does not end in }
    not a JSON object
    not JSON: Line 1, bytes 7-8:
    Unexpected end of input
    |}]
;;

(* ---- Frame builders ---- *)

let base_mono = 1_000_000_000

let env ?(mono_back = false) ~recv_ns payload : R.Envelope.t =
  { recv_ms = recv_ns / 1_000_000
  ; conn = 0
  ; recv_ns
  ; mono_ns = (if mono_back then 0 else base_mono + (recv_ns mod (1_000_000 * s)))
  ; payload
  }
;;

let fnum f = sprintf "%.17g" f

let sip_quote_json (q : W.quote_obs) =
  sprintf
    {|{"T":"q","S":"%s","ax":"N","ap":%s,"as":%d,"bx":"Q","bp":%s,"bs":%d,"c":["R"],"t":"%s","z":"A"}|}
    q.symbol
    (fnum q.ask)
    q.ask_size
    (fnum q.bid)
    q.bid_size
    (W.format_rfc3339 q.exchange_ns)
;;

let sip_trade_json (t : W.trade_obs) =
  sprintf
    {|{"T":"t","S":"%s","i":%d,"x":"%s","p":%s,"s":%d,"c":[%s],"t":"%s","z":"A"}|}
    t.symbol
    (t.exchange_ns mod 1_000_000_007)
    t.venue
    (fnum t.price)
    t.size
    (String.concat ~sep:"," (List.map t.conditions ~f:(sprintf "%S")))
    (W.format_rfc3339 t.exchange_ns)
;;

(* Alternate the two OPRA timestamp encodings Alpaca may use. *)
let opra_time ns : M.t =
  if ns / (s / 2) % 2 = 0 then M.timestamp_ext ns else Str (W.format_rfc3339 ns)
;;

let opra_quote (q : W.quote_obs) : M.t =
  Map
    [ Str "T", Str "q"
    ; Str "S", Str q.symbol
    ; Str "t", opra_time q.exchange_ns
    ; Str "bx", Str "C"
    ; Str "bp", Float q.bid
    ; Str "bs", Int q.bid_size
    ; Str "ax", Str "C"
    ; Str "ap", Float q.ask
    ; Str "as", Int q.ask_size
    ; Str "c", Str " "
    ]
;;

let opra_trade (t : W.trade_obs) : M.t =
  Map
    [ Str "T", Str "t"
    ; Str "S", Str t.symbol
    ; Str "t", opra_time t.exchange_ns
    ; Str "p", Float t.price
    ; Str "s", Int t.size
    ; Str "x", Str t.venue
    ; Str "c", Str (List.hd_exn t.conditions)
    ]
;;

let by_receipt_q l =
  List.stable_sort l ~compare:(fun (a : W.quote_obs) b ->
    Int.compare a.receipt_ns b.receipt_ns)
;;

let by_receipt_t l =
  List.stable_sort l ~compare:(fun (a : W.trade_obs) b ->
    Int.compare a.receipt_ns b.receipt_ns)
;;

(* One frame per receipt time, quotes before trades, both in receipt order. *)
let frames quotes trades =
  let items =
    List.map (by_receipt_q quotes) ~f:(fun q -> q.receipt_ns, `Q q)
    @ List.map (by_receipt_t trades) ~f:(fun t -> t.receipt_ns, `T t)
    |> List.stable_sort ~compare:(fun (a, _) (b, _) -> Int.compare a b)
  in
  List.group items ~break:(fun (a, _) (b, _) -> a <> b)
  |> List.map ~f:(fun g -> fst (List.hd_exn g), List.map g ~f:snd)
;;

let sip_lines ?(prefix = []) quotes trades =
  prefix
  @ List.map (frames quotes trades) ~f:(fun (recv_ns, items) ->
    let msgs =
      List.map items ~f:(function
        | `Q q -> sip_quote_json q
        | `T t -> sip_trade_json t)
    in
    R.Envelope.line Msg (env ~recv_ns ("[" ^ String.concat ~sep:"," msgs ^ "]")))
;;

let opra_lines ?(prefix = []) quotes trades =
  prefix
  @ List.map (frames quotes trades) ~f:(fun (recv_ns, items) ->
    let msgs =
      List.map items ~f:(function
        | `Q q -> opra_quote q
        | `T t -> opra_trade t)
    in
    R.Envelope.line Bin (env ~recv_ns (M.encode (Array msgs))))
;;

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

(* ---- Replay bookkeeping ---- *)

let%expect_test "replay: tally, health merging, session edges and problems" =
  let t0 = ts "2024-06-03T14:00:00Z" in
  let session = { R.open_ns = t0; close_ns = t0 + (60 * s) } in
  let line ?mono_back ?(storage = R.Envelope.Msg) at frame =
    R.Envelope.line storage (env ?mono_back ~recv_ns:(t0 + at) frame)
  in
  let q at = sip_quote_json (quote "CAT" ~t:(t0 + at - (5 * ms)) ~mid:350. ~half:0.01) in
  let lines =
    [ line
        (-s)
        {|[{"T":"success","msg":"authenticated"},{"T":"subscription","trades":["CAT"],"quotes":["CAT","XLI","CAT"],"bars":[]}]|}
    ; line (100 * ms) ("[" ^ q (100 * ms) ^ "]")
    ; line
        (500 * ms)
        (sprintf
           "[%s]"
           (sip_trade_json (trade "CAT" ~t:(t0 + (495 * ms)) ~price:349.99 ~size:100)))
    ; line
        s
        {|[{"T":"c","S":"CAT","x":"V","oi":1,"op":350.12,"os":100,"oc":["@"],"ci":2,"cp":350.11,"cs":100,"cc":["@"],"t":"2024-06-03T14:00:00.9Z","z":"A"},{"T":"x","S":"CAT","i":2,"x":"V","p":350.11,"s":100,"a":"C","t":"2024-06-03T14:00:00.9Z","z":"A"}]|}
    ; line ~storage:Bin (2 * s) "[{\"T\":\"success\",\n\"msg\":\"still here\"}]"
    ; line (3 * s) {|[{"T":"zz"}]|}
    ; {|{"recv":1}|}
    ; line (4 * s) {|[{"T":"error","code":407,"msg":"slow client"}]|}
    ; line (10 * s) ("[" ^ q (10 * s) ^ "]")
    ; line ~mono_back:true (11 * s) ("[" ^ q (11 * s) ^ "]")
    ; line (50 * s) ("[" ^ q (50 * s) ^ "]")
    ]
  in
  let health =
    List.map
      [ {|{"utc_ms":0,"mono_ns":1,"feed":"sip","kind":"start","counts":{}}|}
      ; sprintf
          {|{"utc_ms":%d,"mono_ns":1,"feed":"sip","kind":"disconnect"}|}
          ((t0 + (20 * s)) / ms)
      ; sprintf
          {|{"utc_ms":%d,"mono_ns":1,"feed":"opra","kind":"disconnect"}|}
          ((t0 + (20 * s)) / ms)
      ]
      ~f:(fun l -> R.Health.read l |> Result.ok_or_failwith)
  in
  let st = R.replay Sip ~sessions:[ session ] ~health lines in
  print_s (R.sexp_of_tally st.tally);
  print_s (G.sexp_of_stats st.health);
  printf "ok=%b healthy=%b\n" (R.replay_ok st) (G.healthy st.health);
  List.iter st.problems ~f:print_endline;
  [%expect
    {|
    ((lines 11) (envelopes 10) (malformed_envelopes 1) (undecodable_frames 1)
     (quotes 4) (trades 1) (corrections 1) (cancels 1) (controls 3)
     (server_errors ((407 1))) (disconnects 1) (outside_sessions 2)
     (mono_regressions 1) (subscribed_quotes (2)))
    ((messages 10) (quotes 4) (trades 1) (aligned_trades 1) (aligned_volume 100)
     (trade_volume 100) (quote_age_violations 0) (missing_quote 0)
     (slow_client_407 1) (subscription_errors 0) (other_errors 0) (disconnects 1)
     (gaps 4) (max_gap_ns 30000000000) (max_backlog_ns 5000000)
     (backlog_violations 0) (receipt_regressions 0))
    ok=false healthy=false
    line 6: undecodable sip frame: unknown SIP message type "zz"
    line 7: bad envelope: missing integer recv, conn, recv_ns or mono_ns
    |}]
;;

(* ---- F1 end to end ---- *)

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
  | Exhaustion
  | Permanent
  | Ongoing

let vbar = 3000.
let half = 0.005
let n_plan = 206
let cfg = F1.default_config

(* The planted regimes of live_edge_test.ml, condensed. *)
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
;;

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

let px (pair : F1.pair) = if String.equal pair.stock "CAT" then 350., 130. else 200., 45.

let episode_obs scen (pair : F1.pair) ~t0 =
  let stock_px, hedge_px = px pair in
  let a = t0 - cfg.lookback_ns in
  let n_s = Float.iround_down_exn (cfg.notional /. stock_px) in
  let to_mid d = stock_px -. (d *. cfg.notional /. (10_000. *. Float.of_int n_s)) in
  let path = d_path scen in
  let tick = s / 2 in
  let quotes_s =
    List.init 140 ~f:(fun k ->
      quote pair.stock ~t:(a - (70 * s) + (k * tick)) ~mid:stock_px ~half)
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
  (a - (70 * s), a + (n_plan * cfg.bin_ns)), quotes_s @ quotes_h, trades
;;

let open1 = ts "2024-06-03T13:30:00Z"
let open2 = ts "2024-06-04T13:30:00Z"
let minute open_ m = open_ + (m * 60 * s)

let episodes =
  [ Exhaustion, F1.cat_xli, minute open1 60
  ; Permanent, F1.jpm_xlf, minute open1 120
  ; Ongoing, F1.cat_xli, minute open1 210
  ; Exhaustion, F1.jpm_xlf, minute open1 300
  ; Exhaustion, F1.jpm_xlf, minute open2 60
  ; Permanent, F1.cat_xli, minute open2 150
  ; Ongoing, F1.jpm_xlf, minute open2 240
  ]
;;

(* A live SIP feed never goes quiet in a liquid name: flat filler quotes every 4 s
   outside each planted episode keep the receipt gates gap-free without moving any
   five-minute return. *)
let f1_obs =
  lazy
    (let parts =
       List.map episodes ~f:(fun (scen, pair, t0) -> episode_obs scen pair ~t0)
     in
     let busy = List.map parts ~f:(fun (span, _, _) -> span) in
     let free t = not (List.exists busy ~f:(fun (lo, hi) -> t >= lo && t <= hi)) in
     let filler =
       List.concat_map [ open1; open2 ] ~f:(fun o ->
         List.init ((390 * 60 / 4) + 1) ~f:(fun k -> o + (k * 4 * s))
         |> List.filter ~f:free
         |> List.concat_map ~f:(fun t ->
           List.concat_map F1.universe ~f:(fun pair ->
             let stock_px, hedge_px = px pair in
             [ quote pair.stock ~t ~mid:stock_px ~half
             ; quote pair.hedge ~t ~mid:hedge_px ~half
             ])))
     in
     ( by_receipt_q (filler @ List.concat_map parts ~f:(fun (_, q, _) -> q))
     , by_receipt_t (List.concat_map parts ~f:(fun (_, _, t) -> t)) ))
;;

let f1_plan_json =
  {|{"sessions":[{"open":"2024-06-03T09:30:00-04:00"},{"open":"2024-06-04T13:30:00Z","close":"2024-06-04T20:00:00Z"}],
     "params":{"half_life_s":60,"kappa":0.5,"kappa_f":6,"lambda_a":2,"lambda_e":0.5,"sigma_a":1,"sigma_e":1,"sigma_f":1,
               "theta_a":3,"theta_e":0.5,"theta_f":1,"r_a":0.2,"r_e":0.8,"r_f":0.5},
     "vbar":{"CAT":3000,"JPM":3000},"risk_scale":{"CAT":1,"JPM":1},
     "borrow":{"XLI":"verified","XLF":"verified"},"execution_capacity":"verified"}|}
;;

let show_tests (tests : F1.test list) =
  List.iter tests ~f:(fun t ->
    printf "%-22s %s  %s\n" t.name (if t.passed then "pass" else "KILL") t.detail)
;;

let%expect_test "F1: SIP envelopes replay to the same verdict as the direct engine" =
  let quotes, trades = force f1_obs in
  let plan =
    R.f1_plan_of_json (Yojson.Safe.from_string f1_plan_json) |> Result.ok_or_failwith
  in
  let control =
    R.Envelope.line
      Msg
      (env
         ~recv_ns:(open1 - (60 * s))
         {|[{"T":"success","msg":"connected"},{"T":"success","msg":"authenticated"},{"T":"subscription","trades":["CAT","JPM"],"quotes":["CAT","XLI","JPM","XLF"],"bars":[]}]|})
  in
  let lines = sip_lines ~prefix:[ control ] quotes trades in
  let sip = R.replay Sip ~sessions:plan.sessions ~health:[] lines in
  printf
    "quotes identical=%b trades identical=%b frames=%d\n"
    ([%equal: W.quote_obs list] sip.quotes quotes)
    ([%equal: W.trade_obs list] sip.trades trades)
    (List.length lines);
  let report = R.f1_gate plan ~sip in
  let _, direct =
    F1.run_gate
      cfg
      ~params
      (F1.feed_of_obs quotes trades)
      ~minutes:(F1.schedule ~session_open_ns:open1 @ F1.schedule ~session_open_ns:open2)
      ~vbar:(fun _ -> vbar)
      ~risk_scale:(fun _ -> 1.)
      ~borrow:(fun _ -> F1.Verified)
      ~execution_capacity:F1.Verified
  in
  printf
    "same verdict as direct=%b outcome=%s healthy=%b gaps=%d max_gap_ns=%d outside=%d\n"
    (Sexp.equal (F1.sexp_of_verdict report.verdict) (F1.sexp_of_verdict direct))
    (R.outcome_to_string report.outcome)
    (G.healthy sip.health)
    sip.health.gaps
    sip.health.max_gap_ns
    sip.tally.outside_sessions;
  show_tests report.verdict.tests;
  let le = member "live_eval" report.json in
  let sample = member "sample" le in
  let obs = Yojson.Safe.Util.to_list (member "obs" sample) in
  let count key = List.count obs ~f:(fun o -> Yojson.Safe.Util.to_bool (member key o)) in
  printf
    "live_eval: %s obs=%d baseline_active=%d challenger_active=%d differ=%d complete=%d \
     clusters=%d sessions=%s days=%s\n"
    (Yojson.Safe.to_string (member "config" le))
    (List.length obs)
    (count "baseline_active")
    (count "challenger_active")
    (count "positions_differ")
    (count "complete")
    (List.map obs ~f:(fun o -> Yojson.Safe.Util.to_int (member "cluster" o))
     |> List.dedup_and_sort ~compare:Int.compare
     |> List.length)
    (Yojson.Safe.to_string (member "sessions" sample))
    (Yojson.Safe.to_string (member "elapsed_days" sample));
  print_endline (Yojson.Safe.to_string (member "attestations" sample));
  print_endline (Yojson.Safe.to_string (List.hd_exn obs));
  [%expect
    {|
    quotes identical=true trades identical=true frames=26398
    same verdict as direct=true outcome=pass healthy=true gaps=0 max_gap_ns=0 outside=11
    incidence              pass  distinct baseline=7 challenger=3 rejected=4
    identifiability        pass  constraints hold
    measurement            pass  7/7 complete
    physical_ceiling       pass  mean 26.0131 over 3
    nominal_economics      pass  mean 3.7429 over 3
    incremental_economics  pass  mu_delta 11.5753 (k=0.4286, n_c=3)
    borrow_feasibility     pass  7/7 eligible with verified hedge borrow
    execution_feasibility  pass  Verified
    live_eval: {"normalization":"per_challenger_trade","matching":"risk_matched"} obs=7 baseline_active=7 challenger_active=3 differ=4 complete=7 clusters=7 sessions=[0,2] days=2.0
    [{"name":"borrow","value":true},{"name":"execution_capacity","value":true},{"name":"identifiability","value":true},{"name":"feed_health","value":true},{"name":"replay_integrity","value":true}]
    {"session":0,"cluster":0,"challenger":5.449581588696523,"baseline":5.449581588696523,"challenger_risk":1.0,"baseline_risk":1.0,"challenger_active":true,"baseline_active":true,"positions_differ":false,"complete":true}
    |}]
;;

let%expect_test "F1: a disconnect and a 407 make the replay machinery fail, not kill" =
  let quotes, trades = force f1_obs in
  let plan =
    R.f1_plan_of_json (Yojson.Safe.from_string f1_plan_json) |> Result.ok_or_failwith
  in
  let slow =
    R.Envelope.line
      Msg
      (env ~recv_ns:(open1 + ms) {|[{"T":"error","code":407,"msg":"slow client"}]|})
  in
  let health =
    [ { R.Health.utc_ns = open2 + (3600 * s); feed = "sip"; kind = "disconnect" } ]
  in
  let lines = sip_lines quotes trades in
  let sip = R.replay Sip ~sessions:plan.sessions ~health (slow :: lines) in
  let report = R.f1_gate plan ~sip in
  printf
    "outcome=%s killed=%b ok=%b healthy=%b 407=%d disconnects=%d regressions=%d\n"
    (R.outcome_to_string report.outcome)
    report.verdict.killed
    (R.replay_ok sip)
    (G.healthy sip.health)
    sip.health.slow_client_407
    sip.health.disconnects
    sip.health.receipt_regressions;
  [%expect
    {| outcome=machinery_failed killed=false ok=true healthy=false 407=1 disconnects=1 regressions=0 |}]
;;

(* ---- F2 end to end ---- *)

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
  | Directional
  | Disguised
  | Fast_hedge

let window_at day k =
  F2.make_window
    f2cfg
    ~t0:(day + ((60 + (k * 15)) * 60 * s))
    ~underlying:"AAPL"
    ~etf:"XLK"
;;

let f2_plan =
  [ Directional, window_at day1 0
  ; Directional, window_at day1 2
  ; Directional, window_at day2 0
  ; Disguised, window_at day2 1
  ; Fast_hedge, window_at day2 2
  ]
;;

(* Each test session spans its planted windows, with quotes every 0.5 s throughout. *)
let f2_sessions =
  List.map [ day1; day2 ] ~f:(fun day ->
    let ws =
      List.filter_map f2_plan ~f:(fun (_, w) ->
        Option.some_if (w.t0 >= day && w.t0 < day + (86_400 * s)) w)
    in
    { R.open_ns = (List.hd_exn ws).t0 - (10 * s)
    ; close_ns = (List.last_exn ws).exit_ + (10 * s)
    })
;;

let jump_time kind (w : F2.window) =
  match kind with
  | Directional -> Some (w.entry + (60 * s))
  | Fast_hedge -> Some (w.t0 + (201 * s) + (s / 2))
  | Disguised -> None
;;

let f2_obs =
  lazy
    (let jumps = List.filter_map f2_plan ~f:(fun (k, w) -> jump_time k w) in
     let spot t = spot0 *. Float.int_pow 1.005 (List.count jumps ~f:(fun j -> j <= t)) in
     let opt_mid (c : F2.contract) t =
       Float.round_decimal
         (F2.bs_price c.right ~spot:(spot t) ~strike:c.strike ~tau:tau_ref ~sigma)
         ~decimal_digits:2
     in
     let tick = s / 2 in
     let ticks =
       List.concat_map f2_sessions ~f:(fun ses ->
         List.init
           ((ses.close_ns - ses.open_ns) / tick)
           ~f:(fun k -> ses.open_ns + (k * tick)))
     in
     let sip_q =
       List.concat_map ticks ~f:(fun t ->
         [ quote "AAPL" ~t ~mid:(spot t) ~half:0.005
         ; quote "XLK" ~t ~mid:etf_px ~half:0.005
         ])
     in
     let opra_q =
       List.concat_map ticks ~f:(fun t ->
         List.map contracts ~f:(fun c -> quote c.symbol ~t ~mid:(opt_mid c t) ~half:0.05))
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
     let opra_t =
       List.concat_map f2_plan ~f:(fun (kind, w) ->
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
     by_receipt_q sip_q, by_receipt_q opra_q, by_receipt_t opra_t)
;;

let roster =
  List.map contracts ~f:(fun c -> c.symbol) @ List.init 957 ~f:(sprintf "ROSTER%03d")
;;

let opra_control ~recv_ns ~quotes =
  R.Envelope.line
    Bin
    (env
       ~recv_ns
       (M.encode
          (Array
             [ Map [ Str "T", Str "success"; Str "msg", Str "authenticated" ]
             ; Map
                 [ Str "T", Str "subscription"
                 ; Str "trades", Array []
                 ; Str "quotes", Array (List.map quotes ~f:(fun q -> M.Str q))
                 ]
             ])))
;;

let%expect_test "F2: SIP JSON and OPRA MsgPack envelopes replay through Gates A-C" =
  let sip_q, opra_q, opra_t = force f2_obs in
  let plan : R.f2_plan =
    { sessions = f2_sessions; pairs = [ "AAPL", "XLK" ]; contracts; notional = 10_000. }
  in
  let before = (List.hd_exn f2_sessions).open_ns - (30 * s) in
  let sip = R.replay Sip ~sessions:plan.sessions ~health:[] (sip_lines sip_q []) in
  let opra =
    R.replay
      Opra
      ~sessions:plan.sessions
      ~health:[]
      (opra_lines ~prefix:[ opra_control ~recv_ns:before ~quotes:roster ] opra_q opra_t)
  in
  printf
    "sip identical=%b opra quotes identical=%b opra trades identical=%b subscribed=%s\n"
    ([%equal: W.quote_obs list] sip.quotes sip_q)
    ([%equal: W.quote_obs list] opra.quotes opra_q)
    ([%equal: W.trade_obs list] opra.trades opra_t)
    ([%sexp_of: int option] opra.tally.subscribed_quotes |> Sexp.to_string);
  let windows day =
    List.filter_map f2_plan ~f:(fun (_, w) ->
      Option.some_if (w.t0 >= day && w.t0 < day + (86_400 * s)) w)
  in
  let report =
    R.f2_gate_windows plan ~session1:(windows day1) ~session2:(windows day2) ~sip ~opra
  in
  (* The same engine on the generated observations, without any envelope. *)
  let feed = F2.feed_of_obs (sip_q @ opra_q) opra_t in
  let observe ws =
    List.filter_map ws ~f:(F2.observe f2cfg feed ~contracts ~notional:10_000.)
  in
  let s1 = observe (windows day1)
  and s2 = observe (windows day2) in
  let direct_b, _ = F2.gate_b f2cfg (s1 @ s2) in
  let direct_c, _, _ = F2.gate_c f2cfg ~session1:s1 ~session2:s2 in
  printf
    "same B and C as direct=%b outcome=%s\n"
    (Sexp.equal
       ([%sexp_of: F2.gate list] [ direct_b; direct_c ])
       ([%sexp_of: F2.gate list] (List.tl_exn report.gates)))
    (R.outcome_to_string report.outcome);
  List.iter report.gates ~f:(fun g -> print_s (F2.sexp_of_gate g));
  let sample = member "sample" (member "live_eval" report.json) in
  List.iter
    (Yojson.Safe.Util.to_list (member "obs" sample))
    ~f:(fun o -> print_endline (Yojson.Safe.to_string o));
  print_endline (Yojson.Safe.to_string (member "attestations" sample));
  (* A short roster and a 405 at the OPRA edge fail Gate A on the evidence. *)
  let short =
    R.replay
      Opra
      ~sessions:plan.sessions
      ~health:[]
      (opra_lines
         ~prefix:
           [ opra_control ~recv_ns:before ~quotes:(List.take roster 959)
           ; R.Envelope.line
               Bin
               (env
                  ~recv_ns:(before + s)
                  (M.encode
                     (Array
                        [ Map
                            [ Str "T", Str "error"
                            ; Str "code", Int 405
                            ; Str "msg", Str "symbol limit exceeded"
                            ]
                        ])))
           ]
         opra_q
         opra_t)
  in
  let report =
    R.f2_gate_windows
      plan
      ~session1:(windows day1)
      ~session2:(windows day2)
      ~sip
      ~opra:short
  in
  printf "short roster outcome=%s\n" (R.outcome_to_string report.outcome);
  print_s (F2.sexp_of_gate (List.hd_exn report.gates));
  [%expect
    {|
    sip identical=true opra quotes identical=true opra trades identical=true subscribed=(960)
    same B and C as direct=true outcome=pass
    ((name A_feed_integrity) (passed true) (reasons ()))
    ((name B_condition_integrity) (passed true) (reasons ()))
    ((name C_remaining_impact) (passed true) (reasons ()))
    {"session":1,"cluster":0,"challenger":32.499999999999254,"baseline":32.499999999999254,"challenger_risk":1.0,"baseline_risk":1.0,"challenger_active":true,"baseline_active":true,"positions_differ":false,"complete":true}
    {"session":1,"cluster":1,"challenger":0.0,"baseline":-17.5,"challenger_risk":0.0,"baseline_risk":1.0,"challenger_active":false,"baseline_active":true,"positions_differ":true,"complete":true}
    {"session":1,"cluster":2,"challenger":0.0,"baseline":-17.5,"challenger_risk":0.0,"baseline_risk":1.0,"challenger_active":false,"baseline_active":true,"positions_differ":true,"complete":true}
    [{"name":"feed_health","value":true},{"name":"subscribed_all","value":true},{"name":"replay_integrity","value":true}]
    short roster outcome=kill
    ((name A_feed_integrity) (passed false)
     (reasons ("405/413 subscription errors: 1" "subscribed 959/960")))
    |}]
;;

(* ---- Plans and the CLI ---- *)

let%expect_test "plans: strict parsing and fail-closed evidence" =
  let f1 j =
    match R.f1_plan_of_json (Yojson.Safe.from_string j) with
    | Ok p ->
      printf
        "ok sessions=%d borrow=%d capacity=%s\n"
        (List.length p.sessions)
        (List.length p.evidence.borrow)
        (Sexp.to_string (F1.sexp_of_evidence p.evidence.execution_capacity))
    | Error e -> printf "Error: %s\n" e
  in
  let params =
    {|"params":{"half_life_s":60,"kappa":0.5,"kappa_f":6,"lambda_a":2,"lambda_e":0.5,"sigma_a":1,"sigma_e":1,"sigma_f":1,"theta_a":3,"theta_e":0.5,"theta_f":1,"r_a":0.2,"r_e":0.8,"r_f":0.5}|}
  in
  let base = {|"vbar":{"CAT":1,"JPM":1},"risk_scale":{"CAT":1,"JPM":1}|} in
  f1 (sprintf {|{"sessions":[{"open":"2024-06-03T13:30:00Z"}],%s,%s}|} params base);
  f1 (sprintf {|{"sessions":[],%s,%s}|} params base);
  f1
    (sprintf
       {|{"sessions":[{"open":"2024-06-03T13:30:00Z"},{"open":"2024-06-03T15:30:00Z"}],%s,%s}|}
       params
       base);
  f1 (sprintf {|{"sessions":[{"open":"2024-06-03T13:30:00"}],%s,%s}|} params base);
  f1
    (sprintf
       {|{"sessions":[{"open":"2024-06-03T13:30:00Z"}],%s,"vbar":{"CAT":1},"risk_scale":{"CAT":1,"JPM":1}}|}
       params);
  f1
    (sprintf
       {|{"sessions":[{"open":"2024-06-03T13:30:00Z"}],%s,%s,"execution_capacity":"probably"}|}
       params
       base);
  f1 {|{"sessions":[{"open":"2024-06-03T13:30:00Z"}],"params":{"kappa":1}}|};
  let f2 j =
    match R.f2_plan_of_json (Yojson.Safe.from_string j) with
    | Ok p ->
      printf
        "ok windows/session=%d contracts=%d notional=%.0f\n"
        (List.length (R.f2_windows f2cfg p (List.hd_exn p.sessions)))
        (List.length p.contracts)
        p.notional
    | Error e -> printf "Error: %s\n" e
  in
  let c =
    {|{"symbol":"AAPL240703C00200000","underlying":"AAPL","strike":200,"expiry":"2024-07-03T20:00:00Z","right":"call","multiplier":100}|}
  in
  let two =
    {|"sessions":[{"open":"2024-06-03T13:30:00Z"},{"open":"2024-06-04T13:30:00Z"}]|}
  in
  f2 (sprintf {|{%s,"pairs":[{"underlying":"AAPL","etf":"XLK"}],"contracts":[%s]}|} two c);
  f2
    (sprintf
       {|{"sessions":[{"open":"2024-06-03T13:30:00Z"}],"pairs":[{"underlying":"AAPL","etf":"XLK"}],"contracts":[%s]}|}
       c);
  f2
    (sprintf
       {|{%s,"pairs":[{"underlying":"AAPL","etf":"XLK"}],"contracts":[%s]}|}
       two
       (String.substr_replace_all c ~pattern:"call" ~with_:"straddle"));
  f2
    (sprintf
       {|{"sessions":[{"open":"2024-06-03T13:30:00Z","close":"2024-06-03T17:00:00Z"},{"open":"2024-06-04T13:30:00Z"}],"pairs":[{"underlying":"AAPL","etf":"XLK"}],"contracts":[%s],"notional":5000}|}
       c);
  [%expect
    {|
    ok sessions=1 borrow=0 capacity=Unverified
    Error: no sessions
    Error: sessions overlap
    Error: "open": bad RFC-3339 timestamp "2024-06-03T13:30:00": zone
    Error: "vbar": missing JPM
    Error: "execution_capacity": want "verified" or "unverified"
    Error: missing "half_life_s"
    ok windows/session=26 contracts=1 notional=10000
    Error: F2 needs exactly two sessions
    Error: "right": want "call" or "put"
    ok windows/session=14 contracts=1 notional=5000
    |}]
;;

let with_temp_dir f =
  let dir =
    Core_unix.mkdtemp (Filename.concat Filename.temp_dir_name "mmfabric-replay")
  in
  Exn.protect
    ~f:(fun () -> f dir)
    ~finally:(fun () ->
      ignore
        (Core_unix.system (sprintf "rm -rf %s" (Filename.quote dir))
         : Core_unix.Exit_or_signal.t))
;;

let%expect_test "CLI: f1-gate and f2-gate read .jsonl.zst recordings and exit by outcome" =
  with_temp_dir (fun dir ->
    let cli = "../bin/mmfabric.exe" in
    let write name data =
      let path = Filename.concat dir name in
      Out_channel.write_all path ~data;
      path
    in
    let run args =
      let ic =
        Core_unix.open_process_in
          (String.concat ~sep:" " (cli :: List.map args ~f:Filename.quote) ^ " 2>&1")
      in
      let out = In_channel.input_all ic in
      let code =
        match Core_unix.close_process_in ic with
        | Ok () -> 0
        | Error (`Exit_non_zero n) -> n
        | Error (`Signal _) -> -1
      in
      code, out
    in
    let summary (code, out) =
      match Yojson.Safe.from_string out with
      | json ->
        printf
          "exit %d outcome=%s finalist=%s\n"
          code
          (Yojson.Safe.Util.to_string (member "outcome" json))
          (Yojson.Safe.Util.to_string (member "finalist" json))
      | exception Yojson.Json_error _ ->
        printf
          "exit %d %s"
          code
          (String.substr_replace_all out ~pattern:dir ~with_:"$DIR")
    in
    let quotes, trades = force f1_obs in
    let plan = write "f1.json" f1_plan_json in
    let text = String.concat (sip_lines quotes trades) in
    let half = String.length text / 2 in
    let cut = String.index_from_exn text half '\n' + 1 in
    (* Two compressed hour files, as the recorder rotates them. *)
    let h1 = write "13.jsonl.zst" (zstd_compress (String.prefix text cut) 3) in
    let h2 = write "14.jsonl.zst" (zstd_compress (String.drop_prefix text cut) 3) in
    let health =
      write
        "alpaca-health.jsonl"
        {|{"utc_ms":1,"mono_ns":2,"feed":"sip","kind":"start","counts":{}}|}
    in
    summary
      (run [ "f1-gate"; "--plan"; plan; "--sip"; h1; "--sip"; h2; "--health"; health ]);
    (* Out of order: the second hour first is a receipt regression. *)
    summary (run [ "f1-gate"; "--plan"; plan; "--sip"; h2; "--sip"; h1 ]);
    let torn = write "torn.jsonl.zst" (String.drop_suffix (zstd_compress text 3) 7) in
    summary (run [ "f1-gate"; "--plan"; plan; "--sip"; torn ]);
    summary (run [ "f1-gate"; "--plan"; write "bad.json" "{}"; "--sip"; h1 ]);
    summary (run [ "f2-gate"; "--plan"; plan; "--sip"; h1; "--opra"; h1 ]));
  [%expect
    {|
    exit 0 outcome=pass finalist=F1
    exit 3 outcome=machinery_failed finalist=F1
    exit 2 error: $DIR/torn.jsonl.zst: ("Mmfabric.Cas.Zstd_error(\"zstd: truncated frame\")")
    exit 2 error: $DIR/bad.json: missing "sessions"
    exit 2 error: $DIR/f1.json: missing "pairs"
    |}]
;;

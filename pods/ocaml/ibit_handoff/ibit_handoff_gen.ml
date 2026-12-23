(* Synthetic hour files; contract in ibit_handoff_gen.mli. *)

module R = Ibit_replay
module H = Hl_flow_shock

type t =
  { seed : int
  ; btc_trades : int
  ; quiet_trades : int
  ; other_trades : int
  ; per_block : int
  ; book_ms : int
  ; episodes : int
  }

let small =
  { seed = 1
  ; btc_trades = 1_600
  ; quiet_trades = 20
  ; other_trades = 20
  ; per_block = 2
  ; book_ms = 5_000
  ; episodes = 5
  }
;;

let average =
  { seed = 1
  ; btc_trades = 78_036_923 / 5_088
  ; quiet_trades = 78_036_923 / 5_088
  ; other_trades = 175_378_214 / 5_088
  ; per_block = 6
  ; book_ms = 5_400
  ; episodes = 5
  }
;;

let hour_ms = 3_600_000
let day_ms = 24 * hour_ms

let iso ?(ns = 0) t =
  let y, m, d = H.civil_of_days (t / day_ms) in
  let r = t mod day_ms in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d.%03d%06d"
    y
    m
    d
    (r / hour_ms)
    (r / 60_000 mod 60)
    (r / 1000 mod 60)
    (r mod 1000)
    ns
;;

(* A smooth price path: slow swings of a few basis points a minute. *)
let price seed t =
  let x = float_of_int (t / 1000) in
  100_000.
  +. (180. *. sin ((x /. 97.) +. float_of_int seed))
  +. (90. *. sin (x /. 41.))
  +. (300. *. sin (x /. 5_003.))
;;

let burst_at c (h : R.file) =
  let k = h.hour - 14 in
  if k >= 0 && k < c.episodes
  then Some ((h.date * day_ms) + (h.hour * hour_ms) + 900_000)
  else None
;;

(* The k-th burst of a day refills in one case of three. *)
let refills c (h : R.file) = (h.date + h.hour + c.seed) mod 3 = 0
let hex st n = String.init n (fun _ -> "0123456789abcdef".[Random.State.int st 16])

let fill b st ~coin ~px ~sz ~side ~time ~dir ~hash ~oid ~crossed ~tid =
  Printf.bprintf
    b
    {|["0x%s",{"coin":"%s","px":"%s","sz":"%s","side":"%s","time":%d,"startPosition":"%d.%05d","dir":"%s","closedPnl":"0.0","hash":"0x%s","oid":%d,"crossed":%b,"fee":"0.%06d","tid":%d,"cloid":"0x%s","feeToken":"USDC","twapId":null}]|}
    (hex st 40)
    coin
    px
    sz
    side
    time
    (Random.State.int st 100)
    (Random.State.int st 100_000)
    dir
    hash
    oid
    crossed
    (Random.State.int st 1_000_000)
    tid
    (hex st 32)
;;

let trade b st ~coin ~px ~sz ~buy ~time ~id =
  let hash = hex st 64 in
  let tside, tdir, mside, mdir =
    if buy
    then "B", "Open Long", "A", "Close Long"
    else "A", "Open Short", "B", "Close Short"
  in
  let leg = fill b st ~coin ~px ~sz ~time ~hash in
  leg ~side:tside ~dir:tdir ~oid:(2 * id) ~crossed:true ~tid:(id + 100_000_000_000_000);
  Buffer.add_char b ',';
  leg
    ~side:mside
    ~dir:mdir
    ~oid:((2 * id) + 1)
    ~crossed:false
    ~tid:(id + 100_000_000_000_000)
;;

let coins = [| "ETH"; "SOL"; "HYPE"; "XRP"; "DOGE"; "SUI" |]

let fills c st (h : R.file) =
  let start = (h.date * day_ms) + (h.hour * hour_ms) in
  let b = Buffer.create 65_536 in
  let next = ref (((h.date * 24) + h.hour) * 1_000_000) in
  let btc = if h.hour >= 13 && h.hour < 21 then c.btc_trades else c.quiet_trades in
  let total = btc + c.other_trades in
  let step = float_of_int hour_ms /. float_of_int (max 1 total) in
  let burst = burst_at c h in
  let block time receipt body =
    Printf.bprintf
      b
      {|{"local_time":"%s","block_time":"%s","block_number":%d,"events":[|}
      (iso ~ns:(Random.State.int st 1_000_000) receipt)
      (iso time)
      (1_000_000_000 + (time / 70));
    body ();
    Buffer.add_string b "]}\n"
  in
  let id () =
    incr next;
    !next
  in
  let fired = ref false in
  let fire upto =
    match burst with
    | Some u when (not !fired) && u <= upto ->
      fired := true;
      block (u - 30) u (fun () ->
        let time = u - 30 in
        trade
          b
          st
          ~coin:"BTC"
          ~px:(Printf.sprintf "%.1f" (price c.seed time))
          ~sz:"32.0"
          ~buy:true
          ~time
          ~id:(id ()))
    | _ -> ()
  in
  let i = ref 0 in
  while !i < total do
    (* Known at [receipt], inside the hour. *)
    let receipt = start + int_of_float (float_of_int !i *. step) + 1 in
    fire receipt;
    let time = max start (receipt - 200) in
    let n = min (total - !i) (1 + Random.State.int st c.per_block) in
    block time receipt (fun () ->
      for k = 0 to n - 1 do
        if k > 0 then Buffer.add_char b ',';
        let buy = Random.State.bool st in
        if Random.State.int st total < btc
        then
          trade
            b
            st
            ~coin:"BTC"
            ~px:(Printf.sprintf "%.1f" (price c.seed time))
            ~sz:(Printf.sprintf "0.%05d" (1 + Random.State.int st 2_000))
            ~buy
            ~time
            ~id:(id ())
        else
          trade
            b
            st
            ~coin:coins.(Random.State.int st (Array.length coins))
            ~px:
              (Printf.sprintf
                 "%d.%02d"
                 (Random.State.int st 4000)
                 (1 + Random.State.int st 99))
            ~sz:(Printf.sprintf "%d.0" (1 + Random.State.int st 50))
            ~buy
            ~time
            ~id:(id ())
      done);
    i := !i + n
  done;
  fire max_int;
  Buffer.contents b
;;

let books c st (h : R.file) =
  let start = (h.date * day_ms) + (h.hour * hour_ms) in
  let b = Buffer.create 65_536 in
  let burst = burst_at c h in
  let level px sz =
    Printf.bprintf b {|{"px":"%.1f","sz":"%.5f","n":%d}|} px sz (1 + Random.State.int st 9)
  in
  let side px step sz =
    Buffer.add_char b '[';
    for i = 0 to 19 do
      if i > 0 then Buffer.add_char b ',';
      level (px +. (float_of_int i *. step)) sz
    done;
    Buffer.add_char b ']'
  in
  for i = 0 to (hour_ms / c.book_ms) - 1 do
    let time = start + (i * c.book_ms) in
    let receipt = time + 60 in
    let ask =
      match burst with
      | Some u when receipt >= u - 180_000 && receipt < u + 5_000 -> 0.3
      | Some u when receipt >= u + 5_000 && receipt < u + 60_000 ->
        if refills c h then 0.5 else 0.1
      | _ -> 1.
    in
    let px = Float.round (price c.seed time) in
    Printf.bprintf
      b
      {|{"time":"%s","ver_num":1,"raw":{"channel":"l2Book","data":{"coin":"BTC","time":%d,"levels":[|}
      (iso ~ns:(Random.State.int st 1_000_000) receipt)
      time;
    side (px -. 1.) (-1.) 1.;
    Buffer.add_char b ',';
    side (px +. 1.) 1. ask;
    Buffer.add_string b "]}}}\n"
  done;
  Buffer.contents b
;;

let text c (h : R.file) =
  let kind =
    match h.kind with
    | R.Fills -> 0
    | R.Books -> 1
  in
  let st = Random.State.make [| 23; c.seed; h.date; h.hour; kind |] in
  match h.kind with
  | R.Fills -> fills c st h
  | R.Books -> books c st h
;;

let hours ~first ~days =
  List.concat
    (List.init days (fun d ->
       List.concat
         (List.init 24 (fun hour ->
            [ { R.kind = R.Fills; date = first + d; hour }
            ; { R.kind = R.Books; date = first + d; hour }
            ]))))
;;

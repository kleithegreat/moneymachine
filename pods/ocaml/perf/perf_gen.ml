(* Deterministic synthetic workloads for the 21E scale audit. Every value is generated here
   from a fixed seed; nothing is read from disk or the network, and nothing here resembles
   archive or target data beyond its schema. *)

module H = Hl_flow_shock

let day_ms = 86_400_000

(* 2026-06-10 UTC: inside the archival interval, before the embargo. *)
let day0 = H.days_of_civil 2026 6 10
let t0 = day0 * day_ms

(* A busy-day stream: one fills group per [block_ms] carrying 0..2*[per_block] taker
   trades (mean [per_block]), and a five-level book every 500 ms. Prices random-walk
   around 100,000; trade notionals are exponential with mean $20k; known = event + 40 ms
   for fills, + 60 ms for books. Records come out in known order. *)
type busy =
  { hours : float
  ; block_ms : int
  ; per_block : int
  ; seed : int
  }

let five ~px0 ~step ~usd =
  Array.init 5 (fun i ->
    let lpx = px0 +. (float_of_int i *. step) in
    { H.lpx; lsz = usd /. 5. /. lpx })
;;

type item =
  | Fills of H.trade list (** one fills block: same event and known time *)
  | Bk of H.book

let busy_items b =
  let st = Random.State.make [| b.seed; 21_005 |] in
  let span = int_of_float (b.hours *. 3_600_000.) in
  let px = ref 100_000. in
  let tid = ref 0 in
  let out = ref [] in
  let next_book = ref 0 in
  let t = ref 0 in
  while !t < span do
    while !next_book <= !t do
      let e = t0 + !next_book in
      let depth () = 1e6 +. Random.State.float st 3e6 in
      out
      := Bk
           { bcoin = "BTC"
           ; bevent_ms = e
           ; breceipt_ms = Some (e + 60)
           ; bids = five ~px0:(!px -. 1.) ~step:(-1.) ~usd:(depth ())
           ; asks = five ~px0:(!px +. 1.) ~step:1. ~usd:(depth ())
           ; bsource = H.Archive_book
           }
         :: !out;
      next_book := !next_book + 500
    done;
    let e = t0 + !t in
    let n = Random.State.int st ((2 * b.per_block) + 1) in
    let grp = ref [] in
    for _ = 1 to n do
      incr tid;
      px := !px *. (1. +. (Random.State.float st 2e-5 -. 1e-5));
      let usd = -20_000. *. Float.log (1. -. Random.State.float st 0.999_999) in
      grp
      := { H.coin = "BTC"
         ; px = !px
         ; sz = usd /. !px
         ; aggressor = (if Random.State.bool st then H.Buy else H.Sell)
         ; event_ms = e
         ; receipt_ms = Some (e + 40)
         ; tid = !tid
         ; tsource = H.Archive_fills
         }
         :: !grp
    done;
    if !grp <> [] then out := Fills (List.rev !grp) :: !out;
    t := !t + b.block_ms
  done;
  List.rev !out
;;

let busy_records b =
  busy_items b
  |> List.concat_map (function
    | Fills ts -> List.map (fun t -> H.Trade t) ts
    | Bk bk -> [ H.Book bk ])
  |> H.order_by_known ~lag_ms:0
;;

(* ---- Archive lines for Ibit_replay, in the schema its tests use ---- *)

let iso t =
  let z = t / day_ms in
  let y, m, d = H.civil_of_days z in
  let r = t - (z * day_ms) in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ"
    y
    m
    d
    (r / 3_600_000)
    (r / 60_000 mod 60)
    (r / 1000 mod 60)
    (r mod 1000)
;;

let file_of kind e =
  { Ibit_replay.kind; date = e / day_ms; hour = e mod day_ms / 3_600_000 }
;;

let levels l =
  String.concat
    ","
    (List.map
       (fun (lv : H.level) ->
          Printf.sprintf {|{"px":"%.4f","sz":"%.6f","n":1}|} lv.lpx lv.lsz)
       (Array.to_list l))
;;

let fill_ev ~side ~crossed ~t ~tid ~px ~sz =
  Printf.sprintf
    {|["0xuser",{"coin":"BTC","px":"%.4f","sz":"%.6f","side":"%s","time":%d,"startPosition":"0.0","dir":"Open Long","closedPnl":"0.0","hash":"0x1","oid":1,"crossed":%b,"fee":"0.01","tid":%d,"feeToken":"USDC","twapId":null}]|}
    px
    sz
    side
    t
    crossed
    tid
;;

(* The busy stream as (file, line) pairs in event order: each fills group becomes one
   fills-by-block line (taker and resting legs), each book one l2Book line. *)
let busy_lines b =
  List.map
    (function
      | Bk bk ->
        ( file_of Ibit_replay.Books bk.bevent_ms
        , Printf.sprintf
            {|{"time":"%s","ver_num":1,"raw":{"channel":"l2Book","data":{"coin":"BTC","time":%d,"levels":[[%s],[%s]]}}}|}
            (iso (Option.get bk.breceipt_ms))
            bk.bevent_ms
            (levels bk.bids)
            (levels bk.asks) )
      | Fills ts ->
        let tr = List.hd ts in
        let e = tr.event_ms in
        let evs =
          List.concat_map
            (fun (x : H.trade) ->
               let side, other =
                 match x.aggressor with
                 | H.Buy -> "B", "A"
                 | H.Sell -> "A", "B"
               in
               [ fill_ev ~side ~crossed:true ~t:e ~tid:x.tid ~px:x.px ~sz:x.sz
               ; fill_ev ~side:other ~crossed:false ~t:e ~tid:x.tid ~px:x.px ~sz:x.sz
               ])
            ts
        in
        ( file_of Ibit_replay.Fills e
        , Printf.sprintf
            {|{"local_time":"%s","block_time":"%s","block_number":1,"events":[%s]}|}
            (iso (Option.get tr.receipt_ms))
            (iso e)
            (String.concat "," evs) ))
    (busy_items b)
;;

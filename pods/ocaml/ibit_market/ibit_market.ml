(* Synthetic BTC archive and IBIT quote worlds. See ibit_market.mli. *)

module H = Hl_flow_shock
module R = Ibit_replay
module Hd = Ibit_handoff
module Q = Ibit_quotes

let day_ms = 86_400_000
let hour_ms = 3_600_000

(* ---- Random streams ---- *)

(* splitmix64, its state kept unboxed in a byte buffer. *)
module Rng = struct
  let mix z =
    let open Int64 in
    let z = mul (logxor z (shift_right_logical z 30)) 0xBF58476D1CE4E5B9L in
    let z = mul (logxor z (shift_right_logical z 27)) 0x94D049BB133111EBL in
    logxor z (shift_right_logical z 31)
  ;;

  let make keys =
    let b = Bytes.create 8 in
    let s =
      List.fold_left
        (fun s k -> mix (Int64.add (Int64.logxor s (Int64.of_int k)) 0x9E3779B97F4A7C15L))
        0x243F6A8885A308D3L
        keys
    in
    Bytes.set_int64_ne b 0 s;
    b
  ;;

  let bits62 b =
    let s = Int64.add (Bytes.get_int64_ne b 0) 0x9E3779B97F4A7C15L in
    Bytes.set_int64_ne b 0 s;
    Int64.to_int (Int64.shift_right_logical (mix s) 2)
  ;;

  (* Strictly inside (0, 1). *)
  let u b = (float_of_int (bits62 b lsr 10) +. 0.5) *. 0x1p-52
  let int b n = bits62 b mod n
  let between b (lo, hi) = lo +. ((hi -. lo) *. u b)
  let exp b mean = -.mean *. log (u b)
  let normal b = sqrt (-2. *. log (u b)) *. cos (2. *. Float.pi *. u b)
end

(* ---- Parameters ---- *)

type params =
  { seed : int
  ; vol_bp : float
  ; vol_day_sd : float
  ; tick_gap_s : float * float
  ; bursts_per_session : float
  ; buy_share : float
  ; toxic_share : float
  ; burst_usd : float * float
  ; burst_s : float * float
  ; impact_bp : float
  ; depth_usd : float
  ; depth_ou_sd : float
  ; depth_snap_sd : float
  ; thin : float * float
  ; refilled : float * float
  ; support : float * float
  ; book_gap_fast_s : float
  ; book_gap_slow_s : float
  }

let default =
  { seed = 20261223
  ; vol_bp = 5.
  ; vol_day_sd = 0.08
  ; tick_gap_s = 2., 6.2
  ; bursts_per_session = 20.
  ; buy_share = 0.65
  ; toxic_share = 0.27
  ; burst_usd = 3.2e6, 7e6
  ; burst_s = 5., 25.
  ; impact_bp = 4.
  ; depth_usd = 150_000.
  ; depth_ou_sd = 0.1
  ; depth_snap_sd = 0.05
  ; thin = 0.2, 0.65
  ; refilled = 0.95, 1.3
  ; support = 1.8, 2.8
  ; book_gap_fast_s = 0.56
  ; book_gap_slow_s = 5.4
  }
;;

let sparse = { default with bursts_per_session = 3. }

(* ---- Calendar ---- *)

let first_day = H.days_of_civil 2026 4 3
let slow_day = H.days_of_civil 2026 6 16
let embargo_day = H.embargo_ms / day_ms

let candidates =
  List.init (embargo_day - first_day) (fun i -> first_day + i)
  |> List.filter (fun d ->
    let w = H.weekday d in
    w <> 0 && w <> 6 && not (List.mem d H.nyse_2026_closed))
;;

let is_session =
  let t = Hashtbl.create 200 in
  List.iter (fun d -> Hashtbl.replace t d ()) candidates;
  Hashtbl.mem t
;;

(* Book hours absent from the desktop inventory: whole days, and partial days. *)
let book_missing d hour =
  match H.civil_of_days d with
  | _, 7, (8 | 12 | 13 | 14 | 15 | 16 | 17) -> true
  | _, 7, 11 -> hour >= 13
  | _, 8, 24 | _, 9, (4 | 13 | 17) -> hour = 23
  | _ -> false
;;

let files =
  List.concat
    (List.init (embargo_day - first_day) (fun i ->
       let date = first_day + i in
       List.concat
         (List.init 24 (fun hour ->
            { R.kind = R.Fills; date; hour }
            ::
            (if book_missing date hour then [] else [ { R.kind = R.Books; date; hour } ])))))
;;

(* The whole interval is on daylight time, so ET is UTC - 4 h. *)
let et d h m = (d * day_ms) + ((h + 4) * hour_ms) + (m * 60_000)
let dense_from d = et d 9 10
let dense_to d = et d 16 0

(* ---- Latent state of one day ---- *)

type metaorder =
  { start_ms : int
  ; end_ms : int
  ; buy : bool
  ; stays_thin : bool
  ; usd : float
  }

type burst =
  { m : metaorder
  ; consumed : float (* depth multiplier of the side it takes from *)
  ; other : float
  ; hold_until : int
  }

type state =
  { day : int
  ; path : float array (* BTC price at each second of the UTC day *)
  ; bursts : burst array
  }

let ms s = int_of_float (s *. 1000.)

let draw_bursts p day =
  if not (is_session day)
  then [||]
  else (
    let r = Rng.make [ p.seed; day; 1 ] in
    let lo = et day 9 20
    and hi = et day 15 50 in
    let min_gap = 120. in
    let mean =
      Float.max 1. ((float_of_int (hi - lo) /. 1000. /. p.bursts_per_session) -. min_gap)
    in
    let rec go t acc =
      if t >= hi
      then List.rev acc
      else (
        let start_ms = t in
        let end_ms = t + ms (Rng.between r p.burst_s) in
        let buy = Rng.u r < p.buy_share in
        let stays_thin = Rng.u r < p.toxic_share in
        let usd = Rng.between r p.burst_usd in
        let b =
          { m = { start_ms; end_ms; buy; stays_thin; usd }
          ; consumed = Rng.between r (if stays_thin then p.thin else p.refilled)
          ; other = Rng.between r p.support
          ; hold_until = end_ms + ms (Rng.between r (40., 180.))
          }
        in
        go (t + ms (min_gap +. Rng.exp r mean)) (b :: acc))
    in
    Array.of_list (go (lo + ms (Rng.exp r mean)) []))
;;

(* The day opens at its own level of a daily random walk (1% a day): the path jumps at
   midnight, in sparse hours. *)
let open_level p day =
  let r = Rng.make [ p.seed; 2 ] in
  let x = ref 0. in
  for _ = first_day to day do
    x := !x +. (0.01 *. Rng.normal r)
  done;
  100_000. *. exp !x
;;

let make_state p day =
  let bursts = draw_bursts p day in
  let r = Rng.make [ p.seed; day; 3 ] in
  let n = 86_402 in
  let sd = p.vol_bp /. 1e4 /. sqrt 60. *. exp (p.vol_day_sd *. Rng.normal r) in
  let step = Array.init n (fun _ -> sd *. Rng.normal r) in
  Array.iter
    (fun b ->
       (* Permanent impact, spread over the metaorder's seconds. *)
       let total =
         p.impact_bp /. 1e4 *. Rng.between r (0., 2.) *. if b.m.buy then 1. else -1.
       in
       let s0 = (b.m.start_ms - (day * day_ms)) / 1000
       and s1 = (b.m.end_ms - (day * day_ms)) / 1000 in
       let k = float_of_int (s1 - s0 + 1) in
       for s = s0 to s1 do
         step.(s) <- step.(s) +. (total /. k)
       done)
    bursts;
  let x = ref (log (open_level p day)) in
  let path =
    Array.map
      (fun d ->
         x := !x +. d;
         exp !x)
      step
  in
  { day; path; bursts }
;;

let price st t =
  let t = t - (st.day * day_ms) in
  let s = max 0 (min (t / 1000) (Array.length st.path - 2)) in
  let w = float_of_int (t - (s * 1000)) /. 1000. in
  st.path.(s) +. (w *. (st.path.(s + 1) -. st.path.(s)))
;;

(* ---- Text ---- *)

let digit b n = Buffer.add_char b (Char.unsafe_chr (48 + n))

let rec digits b width n =
  if width > 0
  then (
    digits b (width - 1) (n / 10);
    digit b (n mod 10))
;;

let rec add_int b n =
  if n >= 10 then add_int b (n / 10);
  digit b (n mod 10)
;;

(* ISO UTC with nanosecond digits, as the node writes them; [ns] < 1,000,000 sits below
   the millisecond, so readers must round up. *)
let add_iso b t ns =
  let d = t / day_ms in
  let y, m, dd = H.civil_of_days d in
  let r = t - (d * day_ms) in
  digits b 4 y;
  Buffer.add_char b '-';
  digits b 2 m;
  Buffer.add_char b '-';
  digits b 2 dd;
  Buffer.add_char b 'T';
  digits b 2 (r / hour_ms);
  Buffer.add_char b ':';
  digits b 2 (r / 60_000 mod 60);
  Buffer.add_char b ':';
  digits b 2 (r / 1000 mod 60);
  Buffer.add_char b '.';
  digits b 3 (r mod 1000);
  digits b 6 ns
;;

(* A size in units of 1e-5 coin. *)
let add_size b e5 =
  add_int b (e5 / 100_000);
  Buffer.add_char b '.';
  digits b 5 (e5 mod 100_000)
;;

let size_e5 usd px = max 1 (int_of_float (usd /. px *. 1e5))
let str = Buffer.add_string

type fill =
  { coin : string
  ; px : int
  ; e5 : int
  ; buy : bool
  ; dir_pick : int (* which of the taker's and maker's possible actions *)
  ; tid : int
  ; taker_oid : int
  ; maker_oid : int
  }

let add_leg b f ~time ~taker =
  let buys = f.buy = taker in
  let dir =
    let open_ = (f.dir_pick land if taker then 1 else 2) <> 0 in
    if taker && f.dir_pick >= 1_000
    then if buys then "Short > Long" else "Long > Short"
    else (
      match buys, open_ with
      | true, true -> "Open Long"
      | true, false -> "Close Short"
      | false, true -> "Open Short"
      | false, false -> "Close Long")
  in
  let oid = if taker then f.taker_oid else f.maker_oid in
  str b "[\"0xsynth";
  add_int b (oid mod 9_973);
  str b "\",{\"coin\":\"";
  str b f.coin;
  str b "\",\"px\":\"";
  add_int b f.px;
  str b ".0\",\"sz\":\"";
  add_size b f.e5;
  str b "\",\"side\":\"";
  Buffer.add_char b (if buys then 'B' else 'A');
  str b "\",\"time\":";
  add_int b time;
  str b ",\"dir\":\"";
  str b dir;
  str b "\",\"hash\":\"0x";
  add_int b f.tid;
  str b "\",\"oid\":";
  add_int b oid;
  str b ",\"crossed\":";
  str b (if taker then "true" else "false");
  str b ",\"tid\":";
  add_int b f.tid;
  str b ",\"feeToken\":\"USDC\"}]"
;;

let add_block b ~receipt ~receipt_ns ~block_ms ~block ~time fills =
  str b "{\"local_time\":\"";
  add_iso b receipt receipt_ns;
  str b "\",\"block_time\":\"";
  add_iso b block_ms 0;
  str b "\",\"block_number\":";
  add_int b block;
  str b ",\"events\":[";
  List.iteri
    (fun i f ->
       if i > 0 then Buffer.add_char b ',';
       add_leg b f ~time ~taker:true;
       Buffer.add_char b ',';
       add_leg b f ~time ~taker:false)
    fills;
  str b "]}\n"
;;

let receipt_delay r =
  if Rng.int r 100 = 0 then 1_000 + Rng.int r 2_000 else 40 + Rng.int r 260
;;

(* A bijection of the trade counter, so a trade id says nothing about order. *)
let scramble n = n * 0x9E3779B97F4B land ((1 lsl 50) - 1)

(* No event so late that its receipt could reach the protected window. *)
let last_event = H.embargo_ms - 10_000

(* ---- One day's fills ---- *)

let fill_hours p st =
  let day = st.day in
  let r = Rng.make [ p.seed; day; 4 ] in
  let events = ref [] in
  let add t buy usd taker = events := (t, buy, usd, taker) :: !events in
  let day_end = min ((day + 1) * day_ms) last_event in
  let rec background t =
    if t < day_end
    then (
      add t (Rng.u r < 0.5) (Rng.between r (2_000., 25_000.)) (-1);
      let gap =
        if is_session day && t >= dense_from day && t < dense_to day
        then Rng.between r p.tick_gap_s
        else (
          let g = 30. +. Rng.exp r 90. in
          (* The first dense tick comes on time after a sparse gap. *)
          if is_session day && t < dense_from day
          then Float.min g (float_of_int (dense_from day - t + 1) /. 1000.)
          else g)
      in
      background (t + max 1 (ms gap)))
  in
  background ((day * day_ms) + Rng.int r 60_000);
  Array.iteri
    (fun i b ->
       let n = 10 + Rng.int r 21 in
       let w = Array.init n (fun _ -> Rng.between r (0.5, 1.5)) in
       let total = Array.fold_left ( +. ) 0. w in
       Array.iter
         (fun w ->
            let t = b.m.start_ms + Rng.int r (b.m.end_ms - b.m.start_ms) in
            add t b.m.buy (b.m.usd *. w /. total) i)
         w)
    st.bursts;
  let events =
    List.stable_sort (fun (a, _, _, _) (b, _, _, _) -> compare a b) (List.rev !events)
  in
  let out = Array.init 24 (fun _ -> Buffer.create 65_536) in
  let seq = ref 0 in
  let next () =
    incr seq;
    ((day - first_day) * 1_000_000) + !seq
  in
  let burst_oid = Array.map (fun _ -> 0) st.bursts in
  let block = ref 0 in
  List.iter
    (fun (t, buy, usd, taker) ->
       let mid = int_of_float (price st t) in
       let px = if buy then mid + 1 else mid in
       let fresh_oid () = 300_000_000_000 + next () in
       let taker_oid =
         if taker < 0
         then fresh_oid ()
         else (
           if burst_oid.(taker) = 0 then burst_oid.(taker) <- fresh_oid ();
           burst_oid.(taker))
       in
       let fill coin px e5 taker_oid =
         { coin
         ; px
         ; e5
         ; buy
         ; dir_pick = (Rng.int r 4 + if Rng.int r 100 = 0 then 1_000 else 0)
         ; tid = scramble (next ())
         ; taker_oid
         ; maker_oid = fresh_oid ()
         }
       in
       let btc = fill "BTC" px (size_e5 usd (float_of_int px)) taker_oid in
       let fills =
         if Rng.int r 40 = 0
         then [ fill "ETH" 3_500 (Rng.int r 200_000 + 1) (fresh_oid ()); btc ]
         else [ btc ]
       in
       block := max (!block + 1) (900_000_000 + ((t - (first_day * day_ms)) / 70));
       add_block
         out.(t mod day_ms / hour_ms)
         ~receipt:(t + receipt_delay r)
         ~receipt_ns:(Rng.int r 1_000_000)
         ~block_ms:t
         ~block:!block
         ~time:t
         fills)
    events;
  Array.map Buffer.contents out
;;

(* ---- One day's books ---- *)

let multiplier b t level =
  let excess = level -. 1. in
  if t < b.m.start_ms + 3_000
  then 1. +. (excess *. float_of_int (t - b.m.start_ms) /. 3_000.)
  else if t < b.hold_until
  then level
  else 1. +. (excess *. exp (-.float_of_int (t - b.hold_until) /. 60_000.))
;;

let book_hours p st =
  let day = st.day in
  let r = Rng.make [ p.seed; day; 5 ] in
  let out = Array.init 24 (fun _ -> Buffer.create 65_536) in
  let day_end = min ((day + 1) * day_ms) last_event in
  let gap, jit =
    if day < slow_day then p.book_gap_fast_s, 0.4 else p.book_gap_slow_s, 0.5
  in
  let ou = [| Rng.normal r; Rng.normal r |] in
  let i = ref (-1) in
  let level b px usd =
    str b "{\"px\":\"";
    add_int b px;
    str b ".0\",\"sz\":\"";
    add_size b (size_e5 usd (float_of_int px));
    str b "\",\"n\":";
    add_int b (1 + Rng.int r 9);
    Buffer.add_char b '}'
  in
  let rec go t last =
    if t < day_end
    then (
      while !i + 1 < Array.length st.bursts && st.bursts.(!i + 1).m.start_ms <= t do
        incr i
      done;
      let keep = exp (-.float_of_int (t - last) /. 600_000.) in
      let depth ask =
        let k = if ask then 1 else 0 in
        ou.(k) <- (keep *. ou.(k)) +. (sqrt (1. -. (keep *. keep)) *. Rng.normal r);
        let m =
          if !i < 0
          then 1.
          else (
            let b = st.bursts.(!i) in
            multiplier b t (if b.m.buy = ask then b.consumed else b.other))
        in
        p.depth_usd
        *. m
        *. exp ((p.depth_ou_sd *. ou.(k)) +. (p.depth_snap_sd *. Rng.normal r))
      in
      let bid_usd = depth false in
      let ask_usd = depth true in
      let mid = int_of_float (price st t) in
      let b = out.(t mod day_ms / hour_ms) in
      str b "{\"time\":\"";
      add_iso b (t + receipt_delay r) (Rng.int r 1_000_000);
      str
        b
        "\",\"ver_num\":1,\"raw\":{\"channel\":\"l2Book\",\"data\":{\"coin\":\"BTC\",\"time\":";
      add_int b t;
      str b ",\"levels\":[[";
      for k = 0 to 4 do
        if k > 0 then Buffer.add_char b ',';
        level b (mid - k) (bid_usd /. 5. *. Rng.between r (0.7, 1.3))
      done;
      str b "],[";
      for k = 0 to 4 do
        if k > 0 then Buffer.add_char b ',';
        level b (mid + 1 + k) (ask_usd /. 5. *. Rng.between r (0.7, 1.3))
      done;
      str b "]]}}}\n";
      let g =
        if is_session day && t >= dense_from day && t < dense_to day
        then gap *. Rng.between r (1. -. jit, 1. +. jit)
        else if is_session day && t < dense_from day
        then Float.min 300. (float_of_int (dense_from day - t + 1) /. 1000.)
        else 300.
      in
      go (t + max 1 (ms g)) t)
  in
  go ((day * day_ms) + Rng.int r 60_000) (day * day_ms);
  Array.map Buffer.contents out
;;

(* ---- Source ---- *)

let archive p =
  (* One day, each kind generated when first read. *)
  let fills = ref (-1, [||])
  and books = ref (-1, [||]) in
  let get cell gen (f : R.file) =
    if fst !cell <> f.date
    then (
      cell := -1, [||];
      cell := f.date, gen p (make_state p f.date));
    (snd !cell).(f.hour)
  in
  let read (f : R.file) =
    match f.kind with
    | R.Fills -> get fills fill_hours f
    | R.Books -> get books book_hours f
  in
  { Hd.files; read }
;;

let between first last (src : Hd.source) =
  { src with
    files = List.filter (fun (f : R.file) -> f.date >= first && f.date <= last) src.files
  }
;;

(* ---- Faults ---- *)

type fault =
  | Missing_file of R.file
  | Swapped_sides of int
  | Protected_fill of R.file
  | Conflicting_copy of R.file
  | Truncated_line of R.file

let swap_sides s =
  let b = Bytes.of_string s in
  let key = "\"side\":\"" in
  let k = String.length key in
  for i = 0 to Bytes.length b - k - 1 do
    if Bytes.unsafe_get b i = '"' && Bytes.sub_string b i k = key
    then Bytes.set b (i + k) (if Bytes.get b (i + k) = 'B' then 'A' else 'B')
  done;
  Bytes.unsafe_to_string b
;;

let protected_line (f : R.file) =
  let b = Buffer.create 1024 in
  let t = (f.date * day_ms) + (f.hour * hour_ms) + 1_000 in
  add_block
    b
    ~receipt:(t + 100)
    ~receipt_ns:0
    ~block_ms:t
    ~block:1
    ~time:H.embargo_ms
    [ { coin = "BTC"
      ; px = 100_000
      ; e5 = 1_000
      ; buy = true
      ; dir_pick = 0
      ; tid = 1
      ; taker_oid = 1
      ; maker_oid = 2
      }
    ];
  Buffer.contents b
;;

let conflicting_line s =
  let open Yojson.Safe in
  let first = List.hd (String.split_on_char '\n' s) in
  let rec edit = function
    | `Assoc l ->
      `Assoc
        (List.map
           (fun (k, v) ->
              match k with
              | "sz" -> k, `String "9.99999"
              | "block_number" -> k, `Int (1 + Util.to_int v)
              | _ -> k, edit v)
           l)
    | `List l -> `List (List.map edit l)
    | j -> j
  in
  to_string (edit (from_string first)) ^ "\n"
;;

let with_fault fault (src : Hd.source) =
  let on f edit =
    { src with
      read =
        (fun g ->
          let s = src.read g in
          if g = f then edit s else s)
    }
  in
  match fault with
  | Missing_file f -> { src with files = List.filter (( <> ) f) src.files }
  | Swapped_sides d ->
    { src with
      read =
        (fun f ->
          let s = src.read f in
          if f.kind = R.Fills && f.date = d then swap_sides s else s)
    }
  | Protected_fill f -> on f (fun s -> s ^ protected_line f)
  | Conflicting_copy f -> on f (fun s -> s ^ conflicting_line s)
  | Truncated_line f ->
    on f (fun s ->
      let n = String.length s - 1 in
      let start =
        match String.rindex_from_opt s (n - 1) '\n' with
        | Some i -> i + 1
        | None -> 0
      in
      String.sub s 0 (start + ((n - start) / 2)))
;;

(* ---- Target worlds ---- *)

type world =
  { name : string
  ; about : string
  ; thin_buy_bp : float
  ; thin_sell_bp : float
  ; refilled_buy_bp : float
  ; refilled_sell_bp : float
  ; own_vol_bp : float
  ; avail_delay_ms : int
  ; outages_per_session : float
  ; outage_s : float
  ; halts_per_session : float
  ; corrections_per_1000 : float
  ; small_per_1000 : float
  ; locked_per_1000 : float
  }

let positive =
  { name = "positive"
  ; about =
      "IBIT drifts +45 bp after buying that leaves the ask thin, +8 bp after buying that \
       does not"
  ; thin_buy_bp = 45.
  ; thin_sell_bp = -45.
  ; refilled_buy_bp = 8.
  ; refilled_sell_bp = -8.
  ; own_vol_bp = 3.
  ; avail_delay_ms = 0
  ; outages_per_session = 0.
  ; outage_s = 0.
  ; halts_per_session = 0.
  ; corrections_per_1000 = 1.
  ; small_per_1000 = 0.
  ; locked_per_1000 = 0.
  }
;;

let worlds =
  [ positive
  ; { positive with
      name = "null"
    ; about = "metaorders say nothing about later IBIT prices"
    ; thin_buy_bp = 0.
    ; thin_sell_bp = 0.
    ; refilled_buy_bp = 0.
    ; refilled_sell_bp = 0.
    }
  ; { positive with
      name = "weak"
    ; about =
        "+16 bp after buying that leaves the ask thin, +8 bp otherwise: near the costs"
    ; thin_buy_bp = 16.
    ; thin_sell_bp = -16.
    }
  ; { positive with
      name = "generic"
    ; about = "every buying metaorder is followed by +45 bp, thin book or not"
    ; refilled_buy_bp = 45.
    ; refilled_sell_bp = -45.
    }
  ; { positive with
      name = "wrong_sign"
    ; about = "selling that leaves the bid thin lifts IBIT +65 bp, more than buying does"
    ; thin_sell_bp = 65.
    }
  ; { positive with
      name = "delayed"
    ; about = "positive, but each quote becomes available 3 s after its event"
    ; avail_delay_ms = 3_000
    }
  ; { positive with
      name = "outages"
    ; about = "positive, with about six 5-minute quote outages a session"
    ; outages_per_session = 6.
    ; outage_s = 300.
    }
  ; { positive with
      name = "halts"
    ; about = "positive, with about two 5-minute trading halts a session"
    ; halts_per_session = 2.
    }
  ; { positive with
      name = "locked"
    ; about =
        "positive, with 5 in 1,000 quotes locked (bid equal to ask) and 1 in 1,000 under \
         100 shares"
    ; small_per_1000 = 1.
    ; locked_per_1000 = 5.
    }
  ]
;;

let cents =
  let t = Hashtbl.create 4_096 in
  fun c ->
    match Hashtbl.find_opt t c with
    | Some p -> p
    | None ->
      let p =
        match
          Ibit_cost.price_of_string (Printf.sprintf "%d.%02d" (c / 100) (c mod 100))
        with
        | Ok p -> p
        | Error e -> invalid_arg (Ibit_cost.price_error_name e)
      in
      Hashtbl.replace t c p;
      p
;;

let quotes p w ~day =
  if not (is_session day)
  then []
  else (
    let st = make_state p day in
    let lo = et day 9 30
    and hi = et day 16 0 in
    let r = Rng.make [ p.seed; day; 6 ] in
    (* Interruptions come from their own stream, so worlds share quote times and noise. *)
    let gaps_r = Rng.make [ p.seed; day; 7 ] in
    let intervals per_session len =
      if per_session <= 0.
      then []
      else (
        let mean = float_of_int (hi - lo) /. 1000. /. per_session in
        let rec go t acc =
          let t = t + ms (Rng.exp gaps_r mean) in
          if t >= hi then List.rev acc else go (t + ms len) ((t, t + ms len) :: acc)
        in
        go lo [])
    in
    let outages = intervals w.outages_per_session w.outage_s in
    let halts = intervals w.halts_per_session 300. in
    let inside l t = List.exists (fun (a, b) -> t >= a && t < b) l in
    let drift b =
      let m = b.m in
      match m.buy, m.stays_thin with
      | true, true -> w.thin_buy_bp
      | true, false -> w.refilled_buy_bp
      | false, true -> w.thin_sell_bp
      | false, false -> w.refilled_sell_bp
    in
    let premium t =
      Array.fold_left
        (fun acc b ->
           let s = t - b.m.end_ms - 10_000 in
           if s <= 0
           then acc
           else acc +. (drift b /. 1e4 *. Float.min 1. (float_of_int s /. 720_000.)))
        0.
        st.bursts
    in
    let seq = ref 0 in
    let out = ref [] in
    let emit event_ms delay kind =
      incr seq;
      out := { Q.seq = !seq; event_ms; avail_ms = Some (event_ms + delay); kind } :: !out;
      !seq
    in
    let marks =
      ref
        (List.concat_map (fun (a, b) -> [ a, Q.Halt; b, Q.Resume ]) halts
         |> List.sort (fun (a, _) (b, _) -> compare a b))
    in
    let corrections = Queue.create () in
    let rec due t =
      let next_mark =
        match !marks with
        | (a, k) :: rest when a <= t -> Some (a, k, rest)
        | _ -> None
      and next_corr =
        match Queue.peek_opt corrections with
        | Some (a, _) when a <= t -> Some a
        | _ -> None
      in
      match next_mark, next_corr with
      | None, None -> ()
      | Some (a, k, rest), c when c = None || a <= Option.get c ->
        marks := rest;
        ignore (emit a 5 k);
        due t
      | _ ->
        let a, (target, q) = Queue.take corrections in
        ignore
          (emit a (5 + w.avail_delay_ms) (Q.Correction { target; replacement = Some q }));
        due t
    in
    let own = ref 0. in
    let rec go t =
      if t < hi
      then (
        due t;
        let dt = 500 + Rng.int r 1_001 in
        let mid = price st (t - 1_000) /. 1e5 *. 45. *. exp (!own +. premium t) in
        let bid = int_of_float (mid *. 100.) in
        let spread =
          let wide = Rng.int r 10 = 0 in
          if Rng.u r *. 1000. < w.locked_per_1000 then 0 else if wide then 2 else 1
        in
        let size () =
          let lots = 1 + Rng.int r 20 in
          if Rng.u r *. 1000. < w.small_per_1000
          then Some ((5 * lots) - 1)
          else Some (100 * lots)
        in
        let bid_size = size () in
        let ask_size = size () in
        let delay = 1 + Rng.int r 20 + w.avail_delay_ms in
        let fix = Rng.u r *. 1000. < w.corrections_per_1000 in
        let q ask =
          { Q.bid = cents bid; ask = cents ask; bid_size; ask_size; executable = true }
        in
        if not (inside outages t || inside halts t)
        then (
          let s = emit t delay (Q.Quote (q (bid + spread))) in
          if fix then Queue.add (t + 1_000, (s, q (bid + spread + 1))) corrections);
        own
        := !own
           +. (w.own_vol_bp /. 1e4 *. sqrt (float_of_int dt /. 60_000.) *. Rng.normal r);
        go (t + dt))
    in
    go (lo + Rng.int r 500);
    List.rev !out)
;;

let metaorders p ~day = draw_bursts p day |> Array.to_list |> List.map (fun b -> b.m)

(* Synthetic Hyperliquid worlds shared by the detector and replay fixtures; see adv_detector_test.ml. *)

open Adv
module H = Hl_flow_shock

let day = 86_400_000
let utc y m d hh mm = (H.days_of_civil y m d * day) + (((hh * 60) + mm) * 60_000)
let cfg = Ibit_replay.h1_config

let five px0 step usd =
  Array.init 5 (fun i ->
    let lpx = px0 +. (float_of_int i *. step) in
    { H.lpx; lsz = usd /. 5. /. lpx })
;;

let book ev rcv ~bid ~ask =
  H.Book
    { bcoin = "BTC"
    ; bevent_ms = ev
    ; breceipt_ms = rcv
    ; bids = five 99. (-1.) bid
    ; asks = five 101. 1. ask
    ; bsource = H.Archive_book
    }
;;

let trade ev rcv tid side usd =
  H.Trade
    { coin = "BTC"
    ; px = 100.
    ; sz = usd /. 100.
    ; aggressor = side
    ; event_ms = ev
    ; receipt_ms = rcv
    ; tid
    ; tsource = H.Archive_fills
    }
;;

(* One random world of [span] ms from [start]. Books: distinct event times 300-900 ms
   apart, receipt delays mostly small, some past the 6 s staleness bound, a few never
   known. Depth regimes switch every few seconds between deep, thin and one-sided, so the
   ratio, depletion and imbalance gates all bind sometimes. Fills: blocks of 1-4 prints
   sharing the node receipt, bursts of $0.3-1.5M per print in one direction. *)
let world st ~start ~span =
  let rs = ref [] in
  let regime = ref (1e6, 1e6) in
  let ev = ref start in
  while !ev < start + span do
    (if Random.State.int st 12 = 0
     then
       regime
       := match Random.State.int st 5 with
          | 0 -> 1e6, 1e6
          | 1 -> 1.5e5, 1.5e5
          | 2 -> 1e6, 1.2e5
          | 3 -> 1.2e5, 1e6
          | _ -> 4e5 +. Random.State.float st 6e5, 4e4 +. Random.State.float st 1.2e5);
    let bid, ask = !regime in
    let delay =
      match Random.State.int st 20 with
      | 0 -> None
      | 1 | 2 -> Some (6_000 + Random.State.int st 3_000)
      | _ -> Some (Random.State.int st 2_500)
    in
    rs := book !ev (Option.map (( + ) !ev) delay) ~bid ~ask :: !rs;
    ev := !ev + 300 + Random.State.int st 600
  done;
  let tid = ref 0 in
  let te = ref (start + 1_000) in
  while !te < start + span do
    if Random.State.int st 3 = 0
    then (
      let side = if Random.State.bool st then H.Buy else H.Sell in
      let rcv =
        if Random.State.int st 25 = 0 then None else Some (!te + Random.State.int st 600)
      in
      for _ = 1 to 1 + Random.State.int st 4 do
        incr tid;
        let usd = 3e5 +. Random.State.float st 1.2e6 in
        rs := trade !te rcv !tid side usd :: !rs
      done);
    te := !te + 200 + Random.State.int st 1_500
  done;
  List.rev !rs
;;

let detect rs =
  let shocks, t, traces = H.detect_traced cfg rs in
  shocks, traces, t
;;

let result rs =
  let s, tr, _ = detect rs in
  s, tr
;;

let shift_shock k (s : H.shock) =
  { s with decision_ms = s.decision_ms + k; trigger_ms = s.trigger_ms + k }
;;

let shift_trace k (t : H.trace) =
  { t with
    trigger_ms = t.trigger_ms + k
  ; prior_known_ms = t.prior_known_ms + k
  ; prior_event_ms = t.prior_event_ms + k
  ; check_known_ms = Option.map (( + ) k) t.check_known_ms
  ; check_event_ms = Option.map (( + ) k) t.check_event_ms
  }
;;

let shift_record k = function
  | H.Trade t ->
    H.Trade
      { t with event_ms = t.event_ms + k; receipt_ms = Option.map (( + ) k) t.receipt_ms }
  | H.Book b ->
    H.Book
      { b with
        bevent_ms = b.bevent_ms + k
      ; breceipt_ms = Option.map (( + ) k) b.breceipt_ms
      }
;;

let trades rs =
  List.filter
    (function
      | H.Trade _ -> true
      | H.Book _ -> false)
    rs
;;

(* Stream in known order, flushing at random group boundaries, finishing at the end. *)
let chunked st rs =
  let d = H.detector cfg in
  let sorted = H.order_by_known ~lag_ms:cfg.lag_ms rs in
  let rec go acc prev = function
    | [] -> List.rev_append acc (Option.to_list (H.finish d))
    | r :: rest ->
      let k = H.known_ms ~lag_ms:cfg.lag_ms r in
      let acc =
        match prev, k with
        | Some p, Some k when k > p && Random.State.int st 4 = 0 ->
          (match H.flush d with
           | Some s -> s :: acc
           | None -> acc)
        | _ -> acc
      in
      let acc =
        match H.step d r with
        | Some s -> s :: acc
        | None -> acc
      in
      go acc (if Option.is_some k then k else prev) rest
  in
  let shocks = go [] None sorted in
  shocks, H.traces d
;;

let n_worlds = 60

let worlds =
  let st = rng "detector-worlds" in
  List.init n_worlds (fun i ->
    (* Mondays to Fridays across both eras, at varied times of day. *)
    let start = utc 2026 4 6 0 0 + (i * 2 * day) + (Random.State.int st 20 * 3_600_000) in
    world st ~start ~span:(20 * 60_000))
;;

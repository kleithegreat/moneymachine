(* Differential checks: the production H-1 modules against the independent oracles in
   oracle.ml, on deterministic generated synthetic cases. Every mismatch is shrunk to a
   minimal case and printed. Usage: oracle_diff [--cases N] [--seed S] [--only NAME]
   [--heavy], NAME one of detector, replay, admit, support, session, quotes. The default run is
   small enough for the pod build; --heavy multiplies the case counts and adds
   full-session grid comparisons. *)

module O = Oracle
module H = Hl_flow_shock
module A = Ibit_admit
module S = Ibit_support
module M = Ibit_match

let cases = ref 1
let seed = ref 1
let only = ref ""
let heavy = ref false
let self_test = ref false
let mismatches = ref []

(* Coverage counters, printed at the end so a vacuous generator is visible. *)
let tally : (string, int) Hashtbl.t = Hashtbl.create 32

let bump ?(by = 1) k =
  Hashtbl.replace tally k (by + Option.value ~default:0 (Hashtbl.find_opt tally k))
;;

exception Found

let quiet = ref false

let report name case_seed lines =
  if !quiet then raise Found;
  mismatches := name :: !mismatches;
  Printf.printf "MISMATCH %s (seed %d)\n" name case_seed;
  List.iter (Printf.printf "  %s\n") lines
;;

(* Greedy delta debugging: drop chunks, then single elements, while [bad] still holds. *)
let shrink bad l =
  if !quiet
  then l
  else (
    let rec pass chunk l =
      if chunk = 0
      then l
      else (
        let n = List.length l in
        let rec try_at i l =
          if i >= List.length l
          then l
          else (
            let cand = List.filteri (fun j _ -> j < i || j >= i + chunk) l in
            if cand <> [] && bad cand then try_at i cand else try_at (i + chunk) l)
        in
        let l' = try_at 0 l in
        if List.length l' < n then pass chunk l' else pass (chunk / 2) l')
    in
    pass (max 1 (List.length l / 2)) l)
;;

let pick st a = a.(Random.State.int st (Array.length a))
let chance st p = Random.State.float st 1. < p
let range st lo hi = lo + Random.State.int st (hi - lo + 1)

(* {1 Detector} *)

let primary : H.config =
  { window_ms = 60_000
  ; ratio_min = 16.
  ; min_usd = 3_000_000.
  ; imbalance_min = 0.20
  ; refill_ms = 10_000
  ; refill_frac = 0.80
  ; stale_ms = 6_000
  ; cooldown_ms = 900_000
  ; lag_ms = 0
  }
;;

let to_module = function
  | O.Trade t ->
    H.Trade
      { coin = "BTC"
      ; px = t.px
      ; sz = t.sz
      ; aggressor = (if t.buy then H.Buy else H.Sell)
      ; event_ms = t.t_event
      ; receipt_ms = t.t_receipt
      ; tid = t.tid
      ; tsource = H.Archive_fills
      }
  | O.Book b ->
    let lv a = Array.map (fun (p, s) -> { H.lpx = p; lsz = s }) a in
    H.Book
      { bcoin = "BTC"
      ; bevent_ms = b.b_event
      ; breceipt_ms = b.b_receipt
      ; bids = lv b.bids
      ; asks = lv b.asks
      ; bsource = H.Archive_book
      }
;;

(* A short tape on one UTC day: books at a fast- or slow-era cadence, background fills,
   and one-minute aggressive sweeps against thin opposing depth. Values are dyadic, so
   every depth and flow sum is exact in floating point. *)
let gen_tape st =
  let day = O.days_of_civil 2026 (range st 4 10) (range st 1 28) in
  (* A quarter of the tapes start a few minutes before UTC midnight and run past it. *)
  let t0 =
    if chance st 0.25
    then ((day + 1) * O.day_ms) - (range st 3 15 * O.minute_ms)
    else (day * O.day_ms) + (range st 13 20 * O.hour_ms)
  in
  (* A quarter of the tapes have sizes in thousandths, which binary floats cannot hold:
     depths and the 4/5 boundary are then exact only on the decimals. *)
  let thousandths = chance st 0.25 in
  let span = range st 18 45 * O.minute_ms in
  let slow = chance st 0.5 in
  let conflicts = chance st 0.1 in
  let mid = ref 65_000. in
  let recs = ref [] in
  let add r = recs := r :: !recs in
  let delay () =
    if chance st 0.03
    then None
    else if chance st 0.06
    then Some (range st 4_000 9_000)
    else Some (range st 0 2_500)
  in
  (* Sizes in units of 1/32 BTC (or 1/1000 BTC); multiples of 5 units let a later book
     carry exactly 4/5 of them. *)
  let level_sizes scale =
    Array.init 5 (fun _ ->
      5 * range st 1 (if thousandths then 120 * scale else 4 * scale))
  in
  let size u =
    if thousandths
    then float_of_string (Printf.sprintf "%d.%03d" (u / 1000) (u mod 1000))
    else float u /. 32.
  in
  let prev_asks = ref None
  and prev_bids = ref None in
  let tb = ref (t0 - (3 * O.minute_ms)) in
  while !tb < t0 + span + O.minute_ms do
    tb := !tb + if slow then range st 1_500 8_500 else range st 300 1_500;
    mid := !mid +. float (range st (-3) 3);
    let ask_sz, bid_sz =
      match !prev_asks, !prev_bids with
      | Some a, Some b
        when chance st 0.15
             && Array.for_all (fun u -> u mod 5 = 0) a
             && Array.for_all (fun u -> u mod 5 = 0) b ->
        (* Exact replenishment boundary: one side at 4/5 of the previous book. *)
        if chance st 0.5
        then Array.map (fun u -> u * 4 / 5) a, b
        else a, Array.map (fun u -> u * 4 / 5) b
      | _ -> level_sizes (range st 1 6), level_sizes (range st 1 6)
    in
    prev_asks := Some ask_sz;
    prev_bids := Some bid_sz;
    let asks = Array.init 5 (fun k -> !mid +. 0.5 +. float k, size ask_sz.(k)) in
    let bids = Array.init 5 (fun k -> !mid -. 0.5 -. float k, size bid_sz.(k)) in
    let bids, asks =
      if chance st 0.04
      then (
        match range st 0 4 with
        | 0 -> Array.sub bids 0 4, asks
        | 1 -> bids, Array.map (fun (p, s) -> p -. 3., s) asks (* crossed *)
        | 2 ->
          let a = Array.copy asks in
          a.(2) <- fst a.(2), 0.;
          bids, a
        | 3 ->
          let b = Array.copy bids in
          b.(3) <- Float.nan, snd b.(3);
          b, asks
        | _ ->
          let b = Array.copy bids in
          let x = b.(1) in
          b.(1) <- b.(2);
          b.(2) <- x;
          b, asks)
      else bids, asks
    in
    let e = !tb - range st 0 400 in
    add
      (O.Book
         { b_event = e; b_receipt = Option.map (fun d -> e + d) (delay ()); bids; asks })
  done;
  let tid = ref 1000 in
  let fills = ref [] in
  let tf = ref t0 in
  let sweep_until = ref 0
  and sweep_buy = ref true in
  while !tf < t0 + span do
    if !tf >= !sweep_until && chance st 0.08
    then (
      sweep_until := !tf + range st 40_000 90_000;
      sweep_buy := chance st 0.6);
    let sweeping = !tf < !sweep_until in
    tf := !tf + if sweeping then range st 500 3_000 else range st 1_500 9_000;
    let e = !tf in
    let rc = Option.map (fun d -> e + min d 1_500) (delay ()) in
    for _ = 1 to range st 1 5 do
      incr tid;
      let buy = if sweeping then chance st 0.92 = !sweep_buy else chance st 0.5 in
      let sz = float (range st 1 (if sweeping then 32 else 6)) /. 8. in
      let f =
        { O.t_event = e
        ; t_receipt = rc
        ; px = !mid +. float (range st (-20) 20)
        ; sz
        ; buy
        ; tid = !tid
        }
      in
      fills := f :: !fills;
      add (O.Trade f)
    done;
    (* Exact repeat known later, or a conflicting copy. *)
    if chance st 0.03 && !fills <> []
    then (
      let f = List.nth !fills (Random.State.int st (min 10 (List.length !fills))) in
      let later = Option.map (fun r -> r + range st 1 3_000) f.t_receipt in
      if (not conflicts) || chance st 0.85
      then add (O.Trade { f with t_receipt = later })
      else add (O.Trade { f with t_receipt = later; sz = f.sz +. 0.125 }))
  done;
  (* Source order: by event time, as files are read. *)
  List.stable_sort
    (fun a b ->
       let ev = function
         | O.Trade t -> t.t_event
         | O.Book b -> b.b_event
       in
       compare (ev a) (ev b))
    (List.rev !recs)
;;

let fmt_o (s : O.shock) =
  Printf.sprintf
    "d=%d u=%d %s F=%.4f opp0=%.5f opp1=%.5f"
    s.decision
    s.trigger
    (if s.up then "+" else "-")
    (Q.to_float s.flow)
    (Q.to_float s.opp0)
    (Q.to_float s.opp1)
;;

let fmt_m (s : H.shock) =
  Printf.sprintf
    "d=%d u=%d %s F=%.4f opp0=%.5f opp1=%.5f"
    s.decision_ms
    s.trigger_ms
    (if s.sign > 0 then "+" else "-")
    s.signed_usd
    s.opp_prior_usd
    s.opp_now_usd
;;

let detector_diff records =
  let oshocks, oc = O.detect records in
  let mshocks, mt = H.detect primary (List.map to_module records) in
  let diffs = ref [] in
  let note fmt = Printf.ksprintf (fun s -> diffs := s :: !diffs) fmt in
  if oc.conflict
  then (if mt.conflicts = [] then note "oracle sees a tid conflict; module reports none")
  else (
    if mt.conflicts <> []
    then note "module reports %d conflicts; oracle none" (List.length mt.conflicts);
    let os = List.map fmt_o oshocks
    and ms = List.map fmt_m mshocks in
    if os <> ms
    then (
      note "shocks differ";
      List.iter (note "  oracle %s") os;
      List.iter (note "  module %s") ms);
    let pairs =
      [ "candidates", oc.candidates, mt.candidates
      ; "stale_prior", oc.stale_prior, mt.stale_prior
      ; "refilled", oc.refilled, mt.refilled
      ; "not_aligned", oc.not_aligned, mt.not_aligned
      ; "expired", oc.expired, mt.no_check_book + mt.pending_at_end
      ; "cross_day_prior", oc.cross_day_prior, mt.cross_day_prior
      ; "cross_day_check", oc.cross_day_check, mt.cross_day_check
      ; "shocks", oc.shocks, mt.shocks
      ]
    in
    List.iter
      (fun (n, a, b) -> if a <> b then note "%s: oracle %d, module %d" n a b)
      pairs);
  List.rev !diffs
;;

let show_record t0 = function
  | O.Trade t ->
    Printf.sprintf
      "fill tid=%d ev=+%d rc=%s %s px=%.2f sz=%g"
      t.tid
      (t.t_event - t0)
      (match t.t_receipt with
       | None -> "none"
       | Some r -> Printf.sprintf "+%d" (r - t0))
      (if t.buy then "B" else "S")
      t.px
      t.sz
  | O.Book b ->
    let side a =
      String.concat
        " "
        (Array.to_list (Array.map (fun (p, s) -> Printf.sprintf "%g@%g" s p) a))
    in
    Printf.sprintf
      "book ev=+%d rc=%s bids[%s] asks[%s]"
      (b.b_event - t0)
      (match b.b_receipt with
       | None -> "none"
       | Some r -> Printf.sprintf "+%d" (r - t0))
      (side b.bids)
      (side b.asks)
;;

(* Random tapes almost never put a record on an exact boundary, so half the tapes are
   sharpened: one confirmation book is placed exactly at, or 1 ms either side of, the
   refill wait, the 16 s deadline and the 6 s check age, with opposing depth at exactly
   4/5 of the prior book's; or a second sweep lands exactly one cooldown after a shock;
   or a sweep lands exactly at the end of the 60 s warm-up. *)
let sharpen st recs =
  let shocks, c = O.detect recs in
  let known_of = function
    | O.Trade t -> O.known t.t_event t.t_receipt
    | O.Book b -> O.known b.b_event b.b_receipt
  in
  let ordered = O.canonical recs in
  let prior u =
    List.rev ordered
    |> List.find_map (function
      | k, O.Book b when k <= u - 60_000 && O.valid_book b -> Some b
      | _ -> None)
  in
  let first_known =
    match ordered with
    | (k, _) :: _ -> k
    | [] -> 0
  in
  let midnight =
    List.find_map
      (fun (k, _) ->
         if k mod O.day_ms < 600_000 then Some (k - (k mod O.day_ms)) else None)
      ordered
  in
  (* One uniform draw picks the edge, so each kept a share large enough for the
     self-test's boundary mutants. *)
  let x = range st 0 99 in
  match c.trigger_list, shocks with
  | _ when x < 12 && midnight <> None ->
    (* UTC-midnight edge: a thin-ask book dated up to 5 s before midnight and known just
       after it, then a large buy 60 s after its known time (1 ms either side). *)
    let m = Option.get midnight in
    let e = m - range st 1 5_000 in
    let r = m + range st 0 3_000 in
    let t = r + 60_000 + pick st [| -1; 0; 0; 1 |] in
    let thin = Array.init 5 (fun k -> 70_000. +. float k, 1. /. 32.) in
    let deep = Array.init 5 (fun k -> 69_999. -. float k, 8.) in
    List.filter
      (function
        | O.Book _ as x ->
          (match known_of x with
           | Some kx -> not (kx >= r && kx <= t)
           | None -> true)
        | _ -> true)
      recs
    @ [ O.Book { b_event = e; b_receipt = Some r; bids = deep; asks = thin }
      ; O.Trade
          { t_event = t
          ; t_receipt = Some t
          ; px = 65_000.
          ; sz = 64.
          ; buy = true
          ; tid = 9_999_997
          }
      ]
  | _ when x < 24 && (snd (O.detect ~policy:O.Shadow recs)).labelled_at <> [] ->
    (* Shadow cooldown edge: a sweep exactly 60 s after a shadow label's check, or 1 ms
       either side. *)
    let ds = (snd (O.detect ~policy:O.Shadow recs)).labelled_at in
    let d = List.nth ds (Random.State.int st (List.length ds)) in
    let t = d + 60_000 + pick st [| -1; 0; 0; 1 |] in
    let thin = Array.init 5 (fun k -> 70_000. +. float k, 1. /. 32.) in
    let deep = Array.init 5 (fun k -> 69_999. -. float k, 8.) in
    let r = t - 60_000 in
    recs
    @ [ O.Book { b_event = r; b_receipt = Some r; bids = deep; asks = thin }
      ; O.Trade
          { t_event = t
          ; t_receipt = Some t
          ; px = 65_000.
          ; sz = 64.
          ; buy = true
          ; tid = 9_999_995
          }
      ]
  | _ when x < 32 ->
    (* Prior-age edge: a thin-ask book whose age at the flow reference is exactly the
       6 s limit, or 1 ms either side. *)
    let e = first_known + range st 120_000 600_000 in
    let r = e + pick st [| 0; 1_000 |] in
    let t = e + 66_000 + pick st [| -1; 0; 0; 1 |] in
    let thin = Array.init 5 (fun k -> 70_000. +. float k, 1. /. 32.) in
    let deep = Array.init 5 (fun k -> 69_999. -. float k, 8.) in
    List.filter
      (function
        | O.Book _ as x ->
          (match known_of x with
           | Some kx -> not (kx >= r && kx <= t)
           | None -> true)
        | _ -> true)
      recs
    @ [ O.Book { b_event = e; b_receipt = Some r; bids = deep; asks = thin }
      ; O.Trade
          { t_event = t
          ; t_receipt = Some t
          ; px = 65_000.
          ; sz = 64.
          ; buy = true
          ; tid = 9_999_996
          }
      ]
  | _ when x < 44 ->
    (* Warm-up edge: a new first record (a thin-ask book) and a large buy exactly
       60 s later, or 1 ms either side. *)
    let a = first_known - range st 1 5_000 in
    let t = a + 60_000 + pick st [| -1; 0; 0; 1 |] in
    let thin = Array.init 5 (fun k -> 70_000. +. float k, 1. /. 32.) in
    let deep = Array.init 5 (fun k -> 69_999. -. float k, 8.) in
    O.Book { b_event = a; b_receipt = Some a; bids = deep; asks = thin }
    :: O.Trade
         { t_event = t
         ; t_receipt = Some t
         ; px = 65_000.
         ; sz = 64.
         ; buy = true
         ; tid = 9_999_998
         }
    :: recs
  | (_ :: _ as trig), _ when x < 90 ->
    let u, up = List.nth trig (Random.State.int st (List.length trig)) in
    (match prior u with
     | None -> recs
     | Some b0 ->
       let k = u + pick st [| 9_999; 10_000; 10_001; 15_999; 16_000; 16_001 |] in
       let age = pick st [| 0; 5_999; 6_000; 6_001 |] in
       (* Scaled sizes as their exact decimal, so 0.8 is exactly 4/5 on the decimals. *)
       let scale f =
         Array.map (fun (p, s) -> p, float_of_string (Printf.sprintf "%.6f" (s *. f)))
       in
       let f = pick st [| 0.8; 0.5; 1.0 |] in
       let bids, asks =
         if up
         then scale 2. b0.bids, scale f b0.asks
         else scale f b0.bids, scale 2. b0.asks
       in
       let window x =
         match known_of x with
         | Some kx -> kx >= u + 10_000 && kx <= u + 16_001
         | None -> false
       in
       List.filter
         (function
           | O.Book _ as x -> not (window x)
           | _ -> true)
         recs
       @ [ O.Book { b_event = k - age; b_receipt = Some k; bids; asks } ])
  | _, (s0 : O.shock) :: _ ->
    let t = s0.decision + 900_000 + pick st [| -1; 0; 0; 1 |] in
    let thin = Array.init 5 (fun k -> 70_000. +. float k, 1. /. 32.) in
    let deep = Array.init 5 (fun k -> 69_999. -. float k, 8.) in
    let r = t - 60_000 in
    recs
    @ [ O.Book { b_event = r; b_receipt = Some r; bids = deep; asks = thin }
      ; O.Trade
          { t_event = t
          ; t_receipt = Some t
          ; px = 65_000.
          ; sz = 64.
          ; buy = true
          ; tid = 9_999_999
          }
      ]
  | _ -> recs
;;

let run_detector n =
  let tot = Array.make 7 0 in
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0xde7; s |] in
    let recs = gen_tape st in
    let recs = if i mod 2 = 1 then sharpen st recs else recs in
    let _, c = O.detect recs in
    for _ = 1 to c.cross_day_prior do
      bump "detector cross-day prior"
    done;
    for _ = 1 to c.cross_day_check do
      bump "detector cross-day check"
    done;
    let days =
      List.sort_uniq
        compare
        (List.filter_map
           (fun r ->
              Option.map
                (fun k -> k / O.day_ms)
                (match r with
                 | O.Trade t -> O.known t.t_event t.t_receipt
                 | O.Book b -> O.known b.b_event b.b_receipt))
           recs)
    in
    if List.length days > 1 then bump "detector tape known on two UTC days";
    List.iteri
      (fun j v -> tot.(j) <- tot.(j) + v)
      [ c.candidates
      ; c.stale_prior
      ; c.refilled
      ; c.not_aligned
      ; c.expired
      ; c.shocks
      ; Bool.to_int c.conflict
      ];
    match detector_diff recs with
    | [] -> ()
    | d ->
      let small = shrink (fun r -> detector_diff r <> []) recs in
      let t0 =
        List.fold_left
          (fun a r ->
             min
               a
               (match r with
                | O.Trade t -> t.t_event
                | O.Book b -> b.b_event))
          max_int
          small
      in
      report
        "detector"
        s
        ((Printf.sprintf
            "%d records -> %d; times relative to %d"
            (List.length recs)
            (List.length small)
            t0
          :: List.map (show_record t0) small)
         @ detector_diff small
         @ ("(full case:)" :: d))
  done;
  Printf.printf
    "detector: %d tapes; oracle totals: %d candidates, %d stale priors, %d refilled, %d \
     not aligned, %d expired, %d shocks, %d tapes with tid conflicts\n"
    n
    tot.(0)
    tot.(1)
    tot.(2)
    tot.(3)
    tot.(4)
    tot.(5)
    tot.(6)
;;

(* {1 Hourly archive replay (PR 34)} *)

(* The same tapes rendered as archive hour files ([l2Book] book lines and
   [node_fills_by_block] lines, one line per block) and replayed by [Ibit_replay.batch].
   Its registered signals and per-trigger outcomes are compared with [O.detect], and its
   shadow trace with [O.detect ~policy:Shadow]. Records the archive cannot carry (no
   receipt, a non-finite level) are left out of both sides. *)

module RP = Ibit_replay

let iso t =
  let z = t / O.day_ms in
  let y, m, d = O.civil_of_days z in
  let r = t - (z * O.day_ms) in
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

let file_of kind e = { RP.kind; date = e / O.day_ms; hour = e mod O.day_ms / O.hour_ms }

let render_levels a =
  String.concat
    ","
    (Array.to_list
       (Array.map
          (fun (p, s) -> Printf.sprintf {|{"px":"%.4f","sz":"%.6f","n":1}|} p s)
          a))
;;

let fill_json ~side ~crossed ~t ~tid ~px ~sz =
  Printf.sprintf
    {|["0xuser",{"coin":"BTC","px":"%.4f","sz":"%.6f","side":"%s","time":%d,"startPosition":"0.0","dir":"Open Long","closedPnl":"0.0","hash":"0x1","oid":1,"crossed":%b,"fee":"0.01","tid":%d,"feeToken":"USDC","twapId":null}]|}
    px
    sz
    side
    t
    crossed
    tid
;;

(* Archive-representable records, in source order. *)
let archivable recs =
  List.filter
    (function
      | O.Trade t -> t.t_receipt <> None
      | O.Book b ->
        let fin a =
          Array.for_all (fun (p, s) -> Float.is_finite p && Float.is_finite s) a
        in
        b.b_receipt <> None && fin b.bids && fin b.asks)
    recs
;;

(* One line per book; one fills line per (event, receipt) block, taker leg first. *)
let render recs =
  let lines = ref [] in
  let add f l = lines := (f, l) :: !lines in
  let rec go = function
    | [] -> ()
    | O.Book b :: rest ->
      let k = Option.get b.b_receipt in
      add
        (file_of RP.Books b.b_event)
        (Printf.sprintf
           {|{"time":"%s","ver_num":1,"raw":{"channel":"l2Book","data":{"coin":"BTC","time":%d,"levels":[[%s],[%s]]}}}|}
           (iso k)
           b.b_event
           (render_levels b.bids)
           (render_levels b.asks));
      go rest
    | O.Trade t :: _ as l ->
      let same = function
        | O.Trade u -> u.t_event = t.t_event && u.t_receipt = t.t_receipt
        | O.Book _ -> false
      in
      let rec split acc = function
        | x :: r when same x -> split (x :: acc) r
        | r -> List.rev acc, r
      in
      let block, rest = split [] l in
      let evs =
        List.concat_map
          (function
            | O.Trade u ->
              let side, other = if u.buy then "B", "A" else "A", "B" in
              [ fill_json ~side ~crossed:true ~t:u.t_event ~tid:u.tid ~px:u.px ~sz:u.sz
              ; fill_json
                  ~side:other
                  ~crossed:false
                  ~t:u.t_event
                  ~tid:u.tid
                  ~px:u.px
                  ~sz:u.sz
              ]
            | O.Book _ -> [])
          block
      in
      add
        (file_of RP.Fills t.t_event)
        (Printf.sprintf
           {|{"local_time":"%s","block_time":"%s","block_number":1,"events":[%s]}|}
           (iso (Option.get t.t_receipt))
           (iso t.t_event)
           (String.concat "," evs));
      go rest
  in
  go recs;
  let files = Hashtbl.create 8 in
  List.iter
    (fun (f, l) ->
       Hashtbl.replace files f (l :: Option.value ~default:[] (Hashtbl.find_opt files f)))
    !lines;
  Hashtbl.fold (fun f ls acc -> (f, ls) :: acc) files [] |> List.sort compare
;;

let outcome_name = function
  | RP.Event RP.S -> "S"
  | RP.Event RP.R -> "R"
  | RP.Refilled -> "refilled"
  | RP.Misaligned -> "misaligned"
  | RP.Stale_check -> "stale"
  | RP.Expired | RP.Day_reset _ -> "expired"
  | RP.Cross_day_check -> "cross_day"
  | RP.Conflict_dropped -> "conflict"
;;

let show_outcome (u, up, how) =
  Printf.sprintf "u=%d %s %s" u (if up then "+" else "-") how
;;

let replay_diff recs =
  let diffs = ref [] in
  let note fmt = Printf.ksprintf (fun s -> diffs := s :: !diffs) fmt in
  let oshocks, oc = O.detect recs in
  let _, osh = O.detect ~policy:O.Shadow recs in
  (match RP.batch ~config:primary (render recs) with
   | Error e -> note "replay refused the input: %s" (RP.error_name e)
   | Ok r ->
     (match r.validity, oc.conflict with
      | Ok (), true -> note "oracle sees a tid conflict; replay is valid"
      | Error issues, false ->
        note "replay invalid: %s" (String.concat ", " (List.map RP.issue_name issues))
      | _ -> ());
     if not oc.conflict
     then (
       let os = List.map fmt_o oshocks
       and ms = List.map (fun (s : RP.signal) -> fmt_m s.shock) r.signals in
       if os <> ms
       then (
         note "signals differ";
         List.iter (note "  oracle %s") os;
         List.iter (note "  replay %s") ms);
       let outcomes pick =
         List.concat_map
           (fun (d : RP.day) ->
              List.map
                (fun (t : RP.trigger) -> t.u, t.sign > 0, outcome_name t.outcome)
                (pick d))
           r.days
       in
       let cmp name o m =
         if o <> m
         then (
           note "%s triggers differ" name;
           List.iter (fun x -> note "  oracle %s" (show_outcome x)) o;
           List.iter (fun x -> note "  replay %s" (show_outcome x)) m)
       in
       cmp "registered" oc.outcomes (outcomes (fun d -> d.registered));
       cmp "shadow" osh.outcomes (outcomes (fun d -> d.shadow))));
  List.rev !diffs
;;

let run_replay n =
  let tapes = ref 0 in
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0xde7; s |] in
    let recs = gen_tape st in
    let recs = if i mod 2 = 1 then sharpen st recs else recs in
    let recs = archivable recs in
    let day =
      match recs with
      | (O.Trade { t_event = e; _ } | O.Book { b_event = e; _ }) :: _ -> e / O.day_ms
      | [] -> 0
    in
    (* The archive interval of the registration: 2026-04-03 to 2026-10-31. *)
    if day >= O.days_of_civil 2026 4 3 && day <= O.days_of_civil 2026 10 31
    then (
      incr tapes;
      let _, osh = O.detect ~policy:O.Shadow recs in
      List.iter (fun (_, _, how) -> bump ("replay shadow " ^ how)) osh.outcomes;
      match replay_diff recs with
      | [] -> ()
      | d ->
        let small = shrink (fun r -> replay_diff r <> []) recs in
        let t0 =
          List.fold_left
            (fun a r ->
               min
                 a
                 (match r with
                  | O.Trade t -> t.t_event
                  | O.Book b -> b.b_event))
            max_int
            small
        in
        report
          "replay"
          s
          ((Printf.sprintf
              "%d records -> %d; times relative to %d"
              (List.length recs)
              (List.length small)
              t0
            :: List.map (show_record t0) small)
           @ replay_diff small
           @ ("(full case:)" :: d)))
  done;
  Printf.printf "replay: %d tapes through Ibit_replay.batch\n" !tapes
;;

(* {1 Admissions, universe and inventory} *)

let archival_weekdays =
  List.init (O.archive_hi - O.fast_lo) (fun i -> O.fast_lo + i)
  |> List.filter (fun d ->
    O.weekday d <> 0 && O.weekday d <> 6 && not (List.mem d O.closed_2026))
;;

let gen_confs st universe =
  let days = Array.of_list (universe @ [ O.fast_lo + 1; O.days_of_civil 2026 3 2 ]) in
  let edges =
    [| 0
     ; ((9 * 60) + 35) * 60_000
     ; ((12 * 60) + 40) * 60_000
     ; ((15 * 60) + 45) * 60_000
    |]
  in
  let n = range st 1 40 in
  let confs =
    List.init n (fun i ->
      let day = pick st days in
      let ms =
        if chance st 0.3
        then max 0 (pick st edges + range st (-2) 1)
        else range st (9 * 60 * 60_000) (((16 * 60) + 30) * 60_000)
      in
      { O.cid = i; dec = O.utc_of_et day ms; buy_conf = chance st 0.7 })
  in
  let confs = List.stable_sort (fun (a : O.conf) b -> compare a.dec b.dec) confs in
  if chance st 0.03
  then (
    match confs with
    | a :: b :: rest -> b :: a :: rest
    | l -> l)
  else confs
;;

let admit_diff universe confs =
  let mconfs =
    List.map
      (fun (c : O.conf) ->
         { A.cid = c.cid
         ; decision_ms = c.dec
         ; sign = (if c.buy_conf then A.Up else A.Down)
         })
      confs
  in
  let diffs = ref [] in
  let note fmt = Printf.ksprintf (fun s -> diffs := s :: !diffs) fmt in
  (match A.universe universe with
   | Error _ -> note "module rejects a valid universe"
   | Ok u ->
     (match A.admit u mconfs, O.admit universe confs with
      | Error e, Error oe ->
        let same =
          match e, oe with
          | A.Unsorted a, O.A_unsorted b | A.Embargoed_decision a, O.A_embargoed b ->
            a = b
          | _ -> false
        in
        if not same then note "different input errors"
      | Error _, Ok _ -> note "module errors, oracle admits"
      | Ok _, Error _ -> note "oracle errors, module admits"
      | Ok r, Ok fates ->
        let blk = function
          | A.Am -> O.Am
          | A.Pm -> O.Pm
        in
        let ref_ = function
          | A.Not_buy -> O.Not_buy
          | A.Outside_universe -> O.Outside_universe
          | A.Outside_blocks -> O.Outside_blocks
          | A.Crosses_close -> O.Crosses_close
          | A.Block_filled -> O.Block_filled
        in
        let mfate cid =
          match List.find_opt (fun (a : A.admission) -> a.conf.cid = cid) r.admitted with
          | Some a -> Ok (a.session, blk a.block)
          | None ->
            (match
               List.find_opt (fun ((c : A.confirmation), _) -> c.cid = cid) r.refused
             with
             | Some (_, x) -> Error (ref_ x)
             | None -> Error O.Crosses_close (* placeholder: reported as missing below *))
        in
        List.iter
          (fun ((c : O.conf), f) ->
             let present =
               List.exists (fun (a : A.admission) -> a.conf.cid = c.cid) r.admitted
               || List.exists (fun ((x : A.confirmation), _) -> x.cid = c.cid) r.refused
             in
             if not present
             then note "cid %d missing from module report" c.cid
             else if mfate c.cid <> f
             then
               note
                 "cid %d (dec %d, ET day %d, ET ms %d, %s): fates differ"
                 c.cid
                 c.dec
                 (O.et_day c.dec)
                 (O.et_ms_of_day c.dec)
                 (if c.buy_conf then "buy" else "sell"))
          fates;
        let oadm = List.filter (fun (_, f) -> Result.is_ok f) fates in
        bump ~by:(List.length oadm) "admit admitted";
        let ocap =
          List.length (List.filter (fun (_, f) -> f = Error O.Block_filled) fates)
        in
        let in_mask =
          List.length
            (List.filter
               (fun ((c : O.conf), _) ->
                  c.buy_conf
                  && List.mem (O.et_day c.dec) universe
                  && O.block_of c.dec <> None)
               fates)
        in
        let zero =
          List.length
            (List.filter
               (fun d ->
                  not
                    (List.exists
                       (fun (_, f) ->
                          match f with
                          | Ok (d', _) -> d' = d
                          | _ -> false)
                       oadm))
               universe)
        in
        if r.confirmations <> List.length confs then note "confirmations count";
        if r.removed_by_cap <> ocap
        then note "removed_by_cap: oracle %d module %d" ocap r.removed_by_cap;
        if r.buys_in_mask <> in_mask
        then note "buys_in_mask: oracle %d module %d" in_mask r.buys_in_mask;
        if r.zero_event_sessions <> zero
        then note "zero_event_sessions: oracle %d module %d" zero r.zero_event_sessions;
        if List.length r.admitted > 2 * List.length universe
        then note "more than two admissions per session"));
  List.rev !diffs
;;

let run_admit n =
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0xad; s |] in
    let pool =
      Array.of_list
        (archival_weekdays @ [ O.days_of_civil 2026 3 6; O.days_of_civil 2026 3 9 ])
    in
    let universe = O.dedup_ints (List.init (range st 1 12) (fun _ -> pick st pool)) in
    let confs = gen_confs st universe in
    match admit_diff universe confs with
    | [] -> ()
    | d ->
      let small = shrink (fun c -> admit_diff universe c <> []) confs in
      report
        "admit"
        s
        ((Printf.sprintf
            "universe %s"
            (String.concat "," (List.map string_of_int universe))
          :: List.map
               (fun (c : O.conf) ->
                  Printf.sprintf
                    "cid=%d dec=%d (ET day %d, %d ms) %s"
                    c.cid
                    c.dec
                    (O.et_day c.dec)
                    (O.et_ms_of_day c.dec)
                    (if c.buy_conf then "buy" else "sell"))
               small)
         @ admit_diff universe small
         @ ("(full case:)" :: d))
  done;
  (* Universe validation on arbitrary day lists. *)
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0xa0; s |] in
    let days =
      List.init (range st 1 8) (fun _ ->
        O.days_of_civil 2026 (range st 3 11) (range st 1 28))
    in
    let days = if chance st 0.2 then days @ [ List.hd days ] else days in
    let tag = function
      | A.Duplicate_session d -> Some ("dup", d)
      | A.Not_weekday d -> Some ("weekend", d)
      | A.Exchange_closed d -> Some ("closed", d)
      | A.Embargoed_session d -> Some ("embargo", d)
      | A.Wrong_session_count _ -> None
    in
    let otag = function
      | O.U_duplicate d -> "dup", d
      | O.U_weekend d -> "weekend", d
      | O.U_closed d -> "closed", d
      | O.U_embargoed d -> "embargo", d
    in
    let m =
      match A.universe days with
      | Ok _ -> []
      | Error es -> List.sort_uniq compare (List.filter_map tag es)
    in
    let o = List.sort_uniq compare (List.map otag (O.universe_errors days)) in
    if m <> o
    then
      report
        "universe"
        s
        [ Printf.sprintf "days %s" (String.concat "," (List.map string_of_int days))
        ; "oracle "
          ^ String.concat " " (List.map (fun (k, d) -> Printf.sprintf "%s:%d" k d) o)
        ; "module "
          ^ String.concat " " (List.map (fun (k, d) -> Printf.sprintf "%s:%d" k d) m)
        ]
  done;
  (* Inventory intersection. *)
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0x1e; s |] in
    let lo = O.days_of_civil 2026 3 20
    and hi = O.days_of_civil 2026 11 12 in
    let sub p =
      List.filter (fun _ -> chance st p) (List.init (hi - lo) (fun k -> lo + k))
    in
    let fill_days = sub 0.9
    and book_days = sub 0.85 in
    let candidates =
      List.filter (fun d -> O.weekday d <> 0 && O.weekday d <> 6) (sub 0.8)
    in
    let o = O.intersect ~fill_days ~book_days ~candidates in
    let m = A.intersect ~fill_days ~book_days ~candidates in
    let same_weeks =
      List.for_all
        (fun a ->
           List.for_all
             (fun b ->
                A.week_of_date a = A.week_of_date b = (O.week_of_date a = O.week_of_date b))
             m.dates)
        m.dates
    in
    if
      m.dates <> o.dates
      || m.fast <> o.fast
      || m.slow <> o.slow
      || m.weeks <> o.weeks
      || not same_weeks
    then
      report
        "inventory"
        s
        [ Printf.sprintf
            "oracle %d dates %d/%d %d weeks"
            (List.length o.dates)
            o.fast
            o.slow
            o.weeks
        ; Printf.sprintf
            "module %d dates %d/%d %d weeks"
            (List.length m.dates)
            m.fast
            m.slow
            m.weeks
        ]
  done
;;

(* {1 Support gates} *)

let tag_of_hold = function
  | S.Invalid_event _ -> O.H_invalid_event
  | S.Invalid_measurement -> O.H_invalid_measurement
  | S.Few_admissions _ -> O.H_few_admissions
  | S.Few_admission_dates _ -> O.H_few_admission_dates
  | S.Baseline_share _ -> O.H_baseline_share
  | S.Replenished_share _ -> O.H_replenished_share
  | S.Few_pairs _ -> O.H_few_pairs
  | S.Few_pair_dates _ -> O.H_few_pair_dates
  | S.Few_slow_pair_dates _ -> O.H_few_slow_pair_dates
  | S.Few_endpoint_dates (e, _) ->
    O.H_endpoint_dates
      (match e with
       | S.Net_s -> O.E_net
       | S.Baselines -> O.E_baselines
       | S.Replenished -> O.E_replenished)
  | S.Few_endpoint_weeks (e, _) ->
    O.H_endpoint_weeks
      (match e with
       | S.Net_s -> O.E_net
       | S.Baselines -> O.E_baselines
       | S.Replenished -> O.E_replenished)
  | S.Empty_slow_triggers -> O.H_empty_slow_triggers
  | S.Slow_timely_share _ -> O.H_slow_timely
  | S.Empty_slow_admissions -> O.H_empty_slow_admissions
  | S.Slow_j_share _ -> O.H_slow_j
;;

let support_diff (m : O.measurement) (es : O.sevent list) =
  let mm =
    { S.accepted_triggers = m.triggers
    ; timely_fresh = m.timely
    ; admitted = m.s_admitted
    ; admitted_j = m.s_j
    }
  in
  let me =
    List.map
      (fun (e : O.sevent) ->
         { S.eid = e.eid; date = e.date; b0 = e.m_b0; b1 = e.m_b1; r = e.m_r })
      es
  in
  let o = List.sort_uniq compare (O.support m es) in
  bump (if o = [] then "support adequate" else "support hold");
  let r = S.assess mm me in
  let mh =
    match r.verdict with
    | S.Support_adequate -> []
    | S.Hold hs -> List.sort_uniq compare (List.map tag_of_hold hs)
  in
  (* With an invalid event, only require that both hold on it. *)
  if List.mem O.H_invalid_event o || List.mem O.H_invalid_event mh
  then List.mem O.H_invalid_event o = List.mem O.H_invalid_event mh
  else o = mh
;;

let gen_support st =
  let n = range st 80 170 in
  let ndates = range st 40 130 in
  let pool = Array.of_list archival_weekdays in
  let dates = Array.init ndates (fun _ -> pick st pool) in
  let pb = Random.State.float st 1.
  and pr = Random.State.float st 1. in
  let es =
    List.init n (fun i ->
      let both = chance st (0.62 +. (0.25 *. pb)) in
      { O.eid = (if chance st 0.005 then 0 else i)
      ; date =
          (if chance st 0.003 then O.days_of_civil 2026 11 2 else dates.(i mod ndates))
      ; m_b0 = both || chance st 0.5
      ; m_b1 = both
      ; m_r = chance st (0.45 +. (0.3 *. pr))
      })
  in
  let tr = range st 0 40
  and adm = range st 0 40 in
  let m =
    { O.triggers = tr
    ; timely = (if tr = 0 then 0 else min tr (max 0 ((tr / 2) + range st (-2) (tr / 2))))
    ; s_admitted = adm
    ; s_j = (if adm = 0 then 0 else min adm (max 0 ((adm / 4) + range st (-2) adm)))
    }
  in
  m, es
;;

(* Counts placed on or 1 off each registered threshold: 70% both baselines, 50% R, 70
   admission dates, 50 pair dates, 50% timely slow checks and 25% J. *)
let gen_support_exact st =
  let n = pick st [| 100; 110; 120; 99 |] in
  let pool = Array.of_list archival_weekdays in
  let nd = pick st [| 69; 70; 71 |] in
  let step = Array.length pool / nd in
  let dates = Array.init nd (fun k -> pool.(k * step)) in
  let nboth = (7 * n / 10) + pick st [| -1; 0; 0; 1 |] in
  let nr = (n / 2) + pick st [| -1; 0; 0; 1 |] in
  let pd = pick st [| 49; 50; 51 |] in
  let es =
    List.init n (fun i ->
      let r = i < nr in
      { O.eid = i
      ; date = (if r then dates.(nd - 1 - (i mod pd)) else dates.(i mod nd))
      ; m_b0 = i < nboth || chance st 0.5
      ; m_b1 = i < nboth
      ; m_r = r
      })
  in
  let tr = pick st [| 10; 20; 40 |]
  and adm = pick st [| 8; 20; 40 |] in
  let m =
    { O.triggers = tr
    ; timely = (tr / 2) + pick st [| -1; 0; 0 |]
    ; s_admitted = adm
    ; s_j = (adm / 4) + pick st [| -1; 0; 0 |]
    }
  in
  m, es
;;

let run_support n =
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0x55; s |] in
    let m, es = if i mod 2 = 1 then gen_support_exact st else gen_support st in
    if not (support_diff m es)
    then (
      let small = shrink (fun es -> not (support_diff m es)) es in
      report
        "support"
        s
        [ Printf.sprintf
            "%d events -> %d still disagree"
            (List.length es)
            (List.length small)
        ])
  done;
  (* The registered counterexample: 76 of 108 admissions matched to R on only 38 dates. *)
  let pool = Array.of_list archival_weekdays in
  let es =
    List.init 108 (fun i ->
      { O.eid = i
      ; date = (if i < 76 then pool.(i mod 38 * 3) else pool.(120 + (i mod 20)))
      ; m_b0 = true
      ; m_b1 = true
      ; m_r = i < 76
      })
  in
  let m = { O.triggers = 10; timely = 10; s_admitted = 10; s_j = 10 } in
  if not (support_diff m es)
  then report "support-76/108" 0 [ "oracle and module disagree" ];
  if O.support m es = []
  then report "support-76/108" 0 [ "oracle passes the registered counterexample" ];
  (* J indicator. *)
  for i = 0 to n - 1 do
    let st = Random.State.make [| 0x7; !seed + i |] in
    let u = 1_000_000 in
    let d = u + range st 9_000 17_000 in
    let e_b1 =
      if chance st 0.5
      then u + pick st [| 9_999; 10_000; 10_001 |]
      else d - range st 0 7_000
    in
    let e_b0 =
      e_b1
      -
      if chance st 0.5
      then pick st [| 69_999; 70_000; 70_001 |]
      else range st 60_000 80_000
    in
    let inter =
      List.init (range st 0 3) (fun _ ->
        if chance st 0.4
        then pick st [| u; d; u + 1; d - 1 |]
        else u + range st (-2_000) 18_000)
    in
    let o = O.strict_j ~u ~d ~e_b0 ~e_b1 ~intermediate_known:inter in
    let m = S.strict_j { S.u; d; e_b0; e_b1; intermediate_known = inter } in
    if o <> m
    then
      report
        "strict_j"
        (!seed + i)
        [ Printf.sprintf "u=%d d=%d e_b0=%d e_b1=%d" u d e_b0 e_b1 ]
  done
;;

(* {1 Features, grids, policies, shadow and matching} *)

let get_ok = function
  | Ok x -> x
  | Error _ -> failwith "unexpected Error"
;;

let gen_ticks st ~lo ~hi =
  let px = ref 65_000. in
  let t = ref lo in
  let out = ref [] in
  while !t <= hi do
    px := !px *. exp (Random.State.float st 6e-4 -. 3e-4);
    out
    := { O.tk = !t
       ; tpx = !px
       ; usd = float (range st 1 400_000)
       ; aggr = (if chance st 0.5 then 1 else -1)
       }
       :: !out;
    t
    := !t
       +
       if chance st 0.0005
       then range st 7_000 40_000
       else if chance st 0.1
       then 0
       else range st 200 2_500
  done;
  List.rev !out
;;

let module_tape lo hi ticks =
  get_ok
    (M.tape
       ~lo
       ~hi
       (List.map
          (fun (x : O.tick) -> { M.tk = x.tk; px = x.tpx; usd = x.usd; aggr = x.aggr })
          ticks))
;;

let close a b = Float.abs (a -. b) <= 1e-9 *. (1. +. Float.abs a)

let feature_diff s otape mtape lo hi =
  let st = Random.State.make [| 0xfe; s |] in
  for _ = 1 to 200 do
    (* Features are only read from [lo + lookback_ms]; nearer the span start the module
       declines a price whose 6 s freshness window starts before [lo]. *)
    let t = range st (lo + M.lookback_ms) (hi + 5_000) in
    let opt_eq a b =
      match a, b with
      | None, None -> true
      | Some a, Some b -> close a b
      | _ -> false
    in
    let checks =
      [ "price", opt_eq (O.price otape t) (M.price mtape t)
      ; "m60", opt_eq (O.m60 otape t) (M.m60 mtape t)
      ; "f60", close (O.f60 otape t) (M.f60 mtape t)
      ; "vol", opt_eq (O.vol otape t) (M.vol mtape t)
      ]
    in
    let shw = function
      | None -> "none"
      | Some x -> Printf.sprintf "%.17g" x
    in
    List.iter
      (fun (n, ok) ->
         if not ok
         then
           report
             ("feature-" ^ n)
             s
             [ Printf.sprintf "t=lo+%d (hi=lo+%d)" (t - lo) (hi - lo)
             ; Printf.sprintf
                 "oracle price %s m60 %s vol %s"
                 (shw (O.price otape t))
                 (shw (O.m60 otape t))
                 (shw (O.vol otape t))
             ; Printf.sprintf
                 "module price %s m60 %s vol %s"
                 (shw (M.price mtape t))
                 (shw (M.m60 mtape t))
                 (shw (M.vol mtape t))
             ; Printf.sprintf
                 "price at t-960 s: oracle %s module %s; first tick at lo+%d"
                 (shw (O.price otape (t - 960_000)))
                 (shw (M.price mtape (t - 960_000)))
                 (otape.ticks.(0).tk - lo)
             ])
      checks
  done
;;

let show_points ps =
  String.concat
    " "
    (List.map
       (fun (p : O.point) -> Printf.sprintf "%d%s" p.t (if p.p_up then "+" else "-"))
       ps)
;;

let grid_diff s day otape mtape =
  List.iter
    (fun (cmp, og) ->
       match M.grid cmp mtape ~day with
       | Error _ -> report "grid" s [ "module: tape short" ]
       | Ok (mg, _) ->
         let mq =
           List.map
             (fun (p : M.point) -> { O.t = p.t; p_up = p.sign = A.Up; bin = p.bin })
             mg
         in
         if mq <> og
         then (
           let only_o = List.filter (fun p -> not (List.mem p mq)) og in
           let only_m = List.filter (fun p -> not (List.mem p og)) mq in
           report
             ("grid-" ^ M.comparator_name cmp)
             s
             [ Printf.sprintf
                 "oracle-only %d: %s"
                 (List.length only_o)
                 (show_points (List.filteri (fun i _ -> i < 8) only_o))
             ; Printf.sprintf
                 "module-only %d: %s"
                 (List.length only_m)
                 (show_points (List.filteri (fun i _ -> i < 8) only_m))
             ]))
    [ M.B0, O.grid_b0 otape day; M.B1, O.grid_b1 otape day ]
;;

let gen_points st day =
  let secs = Array.of_list (O.block_seconds day) in
  let n = range st 5 120 in
  let base = List.init n (fun _ -> pick st secs) in
  (* Pairs exactly one cooldown apart, and 1 s either side. *)
  let gaps =
    List.concat_map
      (fun t ->
         if chance st 0.3 then [ t + pick st [| 899_000; 900_000; 901_000 |] ] else [])
      base
  in
  base @ gaps
  |> List.filter (fun t -> O.block_of t <> None)
  |> O.dedup_ints
  |> List.map (fun t ->
    { O.t
    ; p_up = chance st 0.6
    ; bin = (if chance st 0.1 then None else Some (range st 2 4))
    })
;;

let policy_diff s day points =
  let u = get_ok (A.universe [ day ]) in
  let mpoints =
    List.map
      (fun (p : O.point) ->
         { M.t = p.t; sign = (if p.p_up then A.Up else A.Down); bin = p.bin })
      points
  in
  List.iter
    (fun (pc, all_sign) ->
       let o = O.policy ~all_sign [ day ] points in
       bump ~by:(List.length o) "policy admissions";
       match M.policy pc u mpoints with
       | Error _ -> report "policy" s [ "module input error" ]
       | Ok r ->
         let m = List.map (fun (a : A.admission) -> a.conf.decision_ms) r.admitted in
         if m <> o
         then (
           let bad ps =
             let mp =
               List.map
                 (fun (p : O.point) ->
                    { M.t = p.t; sign = (if p.p_up then A.Up else A.Down); bin = p.bin })
                 ps
             in
             match M.policy pc u mp with
             | Ok r ->
               List.map (fun (a : A.admission) -> a.conf.decision_ms) r.admitted
               <> O.policy ~all_sign [ day ] ps
             | Error _ -> true
           in
           let small = shrink bad points in
           let b0 = A.block_start_ms day A.Am in
           report
             ("policy-" ^ if all_sign then "all_sign" else "buy_only")
             s
             [ Printf.sprintf
                 "points (s after 09:35 ET): %s"
                 (String.concat
                    " "
                    (List.map
                       (fun (p : O.point) ->
                          Printf.sprintf
                            "%d%s"
                            ((p.t - b0) / 1000)
                            (if p.p_up then "+" else "-"))
                       small))
             ; Printf.sprintf
                 "oracle admits %s"
                 (String.concat
                    " "
                    (List.map
                       (fun t -> string_of_int ((t - b0) / 1000))
                       (O.policy ~all_sign [ day ] small)))
             ; Printf.sprintf
                 "module admits %s"
                 (match
                    M.policy
                      pc
                      u
                      (List.map
                         (fun (p : O.point) ->
                            { M.t = p.t
                            ; sign = (if p.p_up then A.Up else A.Down)
                            ; bin = p.bin
                            })
                         small)
                  with
                  | Ok r ->
                    String.concat
                      " "
                      (List.map
                         (fun (a : A.admission) ->
                            string_of_int ((a.conf.decision_ms - b0) / 1000))
                         r.admitted)
                  | Error _ -> "error")
             ]))
    [ M.All_sign, true; M.Buy_only, false ]
;;

let to_mstruct (x : O.structural) =
  { M.sid = x.sid
  ; u = x.su
  ; d = x.sd
  ; ssign = (if x.s_up then A.Up else A.Down)
  ; flow_usd = x.sflow
  ; ratio = x.sratio
  ; opp_prior = Array.map (fun (lpx, lsz) -> { M.lpx; lsz }) x.opp_prior
  ; opp_now = Array.map (fun (lpx, lsz) -> { M.lpx; lsz }) x.opp_now
  ; fresh = x.fresh
  ; aligned = x.aligned
  }
;;

(* Opposing levels with prices in cents and sizes in units of 1e-5, so that neither is
   exact in binary. [depleted]: Some true, strictly below 4/5 of the prior depth; Some
   false, at or above it; None, either. A tenth of the time the current side is exactly
   4/5 of the prior, or one size unit either side of it. *)
let gen_structural st ~sid ~d ~up ~depleted =
  let dec5 u = float_of_string (Printf.sprintf "%d.%05d" (u / 100_000) (u mod 100_000)) in
  let px0 = 6_500_000 + range st (-300_000) 300_000 in
  let pxs = Array.init 5 (fun k -> px0 + (k * range st 1 90)) in
  let lv cents units =
    Array.init 5 (fun k ->
      ( float_of_string (Printf.sprintf "%d.%02d" (cents.(k) / 100) (cents.(k) mod 100))
      , dec5 units.(k) ))
  in
  let u0 = Array.init 5 (fun _ -> 5 * range st 1 200_000) in
  let depth_of us =
    Q.(Array.fold_left add zero (Array.mapi (fun k u -> of_int pxs.(k) * of_int u) us))
  in
  let edge = chance st 0.1 in
  let rec pick_now tries =
    let us =
      if edge
      then (
        let base = Array.map (fun u -> u * 4 / 5) u0 in
        let j = range st 0 4 in
        let base = Array.copy base in
        base.(j)
        <- (base.(j)
            +
            match depleted with
            | Some true -> -1
            | Some false -> pick st [| 0; 1 |]
            | None -> pick st [| -1; 0; 1 |]);
        base)
      else Array.map (fun u -> max 1 (u * range st 30 140 / 100)) u0
    in
    let below =
      Q.lt (Q.mul (Q.of_int 5) (depth_of us)) (Q.mul (Q.of_int 4) (depth_of u0))
    in
    match depleted with
    | Some want when want <> below && tries < 50 -> pick_now (tries + 1)
    | _ -> us
  in
  let prior = lv pxs u0 in
  let now = lv pxs (pick_now 0) in
  { O.sid
  ; su = d - range st 10_000 16_000
  ; sd = d
  ; s_up = up
  ; sflow =
      (if chance st 0.05
       then 3e6
       else if chance st 0.03
       then Float.pred 3e6
       else 3e6 *. (1. +. Random.State.float st 3.))
  ; sratio =
      (if chance st 0.05
       then 16.
       else if chance st 0.03
       then Float.pred 16.
       else 16. *. (1. +. Random.State.float st 3.))
  ; opp_prior = prior
  ; opp_now = now
  ; fresh = true
  ; aligned = true
  }
;;

let show_levels a =
  String.concat
    " "
    (Array.to_list (Array.map (fun (p, z) -> Printf.sprintf "%.17g@%.17g" z p) a))
;;

let shadow_diff s structs =
  List.iter
    (fun (anchor, anchor_check) ->
       let o = O.shadow ~anchor_check structs in
       List.iter
         (fun (_, f) ->
            bump
              (match f with
               | O.Retained true -> "shadow retained R"
               | O.Retained false -> "shadow retained S-like"
               | O.Dropped_below -> "shadow below trigger"
               | O.Dropped_suppressed -> "shadow suppressed"
               | O.Dropped_stale -> "shadow not fresh"
               | O.Dropped_misaligned -> "shadow not aligned"))
         o;
       match M.shadow anchor (List.map to_mstruct structs) with
       | Error _ -> report "shadow" s [ "module input error" ]
       | Ok (kept, dropped) ->
         let fate (x : O.structural) =
           match List.find_opt (fun ((k : M.structural), _) -> k.sid = x.sid) kept with
           | Some (_, M.Replenished) -> Some (O.Retained true)
           | Some (_, M.Depleted) -> Some (O.Retained false)
           | None ->
             (match
                List.find_opt (fun ((k : M.structural), _) -> k.sid = x.sid) dropped
              with
              | Some (_, M.Below_trigger) -> Some O.Dropped_below
              | Some (_, M.Suppressed) -> Some O.Dropped_suppressed
              | Some (_, M.Not_fresh) -> Some O.Dropped_stale
              | Some (_, M.Not_aligned) -> Some O.Dropped_misaligned
              | None -> None)
         in
         let diffs = List.filter (fun (x, f) -> fate x <> Some f) o in
         if diffs <> []
         then
           report
             "shadow"
             s
             (List.map
                (fun ((x : O.structural), _) ->
                   Printf.sprintf
                     "sid=%d u=%d d=%d flow=%.17g ratio=%.17g prior=%s now=%s fresh=%b \
                      aligned=%b (%s)"
                     x.sid
                     x.su
                     x.sd
                     x.sflow
                     x.sratio
                     (show_levels x.opp_prior)
                     (show_levels x.opp_now)
                     x.fresh
                     x.aligned
                     (if anchor_check then "check anchor" else "trigger anchor"))
                diffs))
    [ M.Anchor_check, true; M.Anchor_trigger, false ]
;;

let match_diff ~all_s otape mtape day ~ss ~b0 ~b1 ~rs =
  let cfg =
    { M.registered with s_overlap = (if all_s then M.All_s_holdings else M.Own_holding) }
  in
  let mp =
    List.map (fun (p : O.point) ->
      { M.t = p.t; sign = (if p.p_up then A.Up else A.Down); bin = p.bin })
  in
  match
    M.match_session
      cfg
      mtape
      ~day
      ~s:(List.map to_mstruct ss)
      ~b0:(mp b0)
      ~b1:(mp b1)
      ~r:(List.map to_mstruct rs)
  with
  | Error e -> [ "module error: " ^ M.match_error_name e ]
  | Ok rep ->
    let o = O.match_session ~all_s otape ~s:ss ~b0 ~b1 ~r:rs in
    List.iter
      (fun (_, a, b, c) ->
         List.iter2
           (fun n p ->
              bump
                (n
                 ^
                 match p with
                 | O.Pair _ -> " matched"
                 | O.No_bin -> " S unbinned"
                 | O.No_features -> " S features missing"
                 | O.Emptied -> " no candidate"))
           [ "match B0"; "match B1"; "match R" ]
           [ a; b; c ])
      o;
    let conv (c : M.comparison) =
      match c.pairing with
      | M.Matched m -> O.Pair (m.cid, m.dist)
      | M.Unmatched M.S_unbinned -> O.No_bin
      | M.Unmatched M.S_features_missing -> O.No_features
      | M.Unmatched (M.Emptied_at _) -> O.Emptied
    in
    let same a b =
      match a, b with
      | O.Pair (x, dx), O.Pair (y, dy) ->
        x = y || close dx dy (* exact ties at FP resolution *)
      | a, b -> a = b
    in
    let show = function
      | O.Pair (x, d) -> Printf.sprintf "%d (%.6g)" x d
      | O.No_bin -> "unbinned"
      | O.No_features -> "features missing"
      | O.Emptied -> "no candidate"
    in
    List.concat
      (List.map2
         (fun ((ev : O.structural), ob0, ob1, orr) (res : M.s_result) ->
            List.filter_map
              (fun (name, o, m) ->
                 if same o m
                 then None
                 else
                   Some
                     (Printf.sprintf
                        "S sid=%d d=%d %s: oracle %s, module %s"
                        ev.sid
                        ev.sd
                        name
                        (show o)
                        (show m)))
              [ "B0", ob0, conv res.b0; "B1", ob1, conv res.b1; "R", orr, conv res.r ])
         o
         rep.results)
;;

let run_session n =
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0x3a; s |] in
    let pool = Array.of_list archival_weekdays in
    let day = pick st pool in
    let lo, hi = M.required_span day in
    let ticks = gen_ticks st ~lo ~hi in
    let otape = { O.lo; hi; ticks = Array.of_list ticks } in
    let mtape = module_tape lo hi ticks in
    feature_diff s otape mtape lo hi;
    if !heavy || i = 0 then grid_diff s day otape mtape;
    policy_diff s day (gen_points st day);
    (* Shadow: triggers sorted by u, with ties and exact boundaries. *)
    let secs = Array.of_list (O.block_seconds day) in
    let structs =
      List.init (range st 5 40) (fun k ->
        let d = pick st secs + range st 0 999 in
        let x = gen_structural st ~sid:k ~d ~up:(chance st 0.7) ~depleted:None in
        { x with fresh = chance st 0.85; aligned = chance st 0.85 })
      |> List.stable_sort (fun (a : O.structural) b -> compare a.su b.su)
    in
    let structs =
      (* A trigger exactly one cooldown after a retained check's known time. *)
      match structs with
      | a :: b :: rest when chance st 0.5 ->
        a :: { b with su = a.sd + 60_000; sd = a.sd + 72_000 } :: rest
      | l -> l
    in
    let structs =
      List.stable_sort (fun (a : O.structural) b -> compare a.su b.su) structs
    in
    shadow_diff s structs;
    (* Matching: S events 15+ minutes apart; bins drawn from the S events' own bins. *)
    let nsev = range st 1 8 in
    let ds = O.dedup_ints (List.init nsev (fun _ -> pick st secs)) in
    let rec spaced last = function
      | [] -> []
      | d :: rest ->
        (match last with
         | Some l when d - l < 900_000 -> spaced last rest
         | _ -> d :: spaced (Some d) rest)
    in
    let ds = spaced None ds in
    let ss =
      List.mapi
        (fun k d -> gen_structural st ~sid:(1000 + k) ~d ~up:true ~depleted:(Some true))
        ds
    in
    let bins =
      Array.of_list
        (2
         :: List.filter_map
              (fun (x : O.structural) -> Option.map O.vol_bin (O.vol otape x.sd))
              ss)
    in
    let point () =
      let t = pick st secs in
      { O.t
      ; p_up = chance st 0.8
      ; bin = (if chance st 0.05 then None else Some (pick st bins))
      }
    in
    let near () =
      (* Controls clustered around S events so overlap and nearest-time rules bind. *)
      match ss with
      | [] -> point ()
      | _ ->
        let x = List.nth ss (Random.State.int st (List.length ss)) in
        let t = x.sd + (1000 * range st (-1500) 1500) in
        let t = if O.block_of t = None || O.et_day t <> day then x.sd + 1000 else t in
        { O.t; p_up = chance st 0.85; bin = Some (pick st bins) }
    in
    let edge () =
      (* Exactly one holding interval from an S event, 1 s beyond, or a clock-time tie. *)
      match ss with
      | [] -> point ()
      | _ ->
        let x = List.nth ss (Random.State.int st (List.length ss)) in
        let off = pick st [| 725_000; 726_000; 1_000 * range st 1 3_000 |] in
        let t = if chance st 0.5 then x.sd + off else x.sd - off in
        let t = if O.block_of t = None || O.et_day t <> day then x.sd + 1000 else t in
        { O.t; p_up = true; bin = Some (pick st bins) }
    in
    let pts k =
      List.init k (fun _ ->
        if chance st 0.3 then edge () else if chance st 0.6 then near () else point ())
      |> fun l ->
      (* Mirror some points about an S event so equal clock distances occur. *)
      l
      @ List.filter_map
          (fun (p : O.point) ->
             match ss with
             | x :: _ when chance st 0.3 ->
               let t = (2 * x.sd) - p.t in
               if O.block_of t <> None && O.et_day t = day
               then Some { p with t }
               else None
             | _ -> None)
          l
      @ List.concat_map
          (fun (x : O.structural) ->
             match O.vol otape x.sd with
             | Some v when chance st 0.5 ->
               let o = 1_000 * range st 726 800 in
               List.filter_map
                 (fun t ->
                    if O.block_of t <> None && O.et_day t = day
                    then Some { O.t; p_up = true; bin = Some (O.vol_bin v) }
                    else None)
                 [ x.sd - o; x.sd + o ]
             | _ -> [])
          ss
      |> List.sort_uniq (fun (a : O.point) b -> compare a.t b.t)
    in
    let b0 = pts (range st 0 60)
    and b1 = pts (range st 0 60) in
    let rs =
      List.init (range st 0 50) (fun k ->
        let base =
          match ss with
          | [] -> pick st secs
          | _ -> (List.nth ss (Random.State.int st (List.length ss))).sd
        in
        let d =
          if chance st 0.7
          then base + (1000 * range st (-2000) 2000) + range st 0 999
          else pick st secs
        in
        let d = if O.block_of d = None || O.et_day d <> day then pick st secs else d in
        gen_structural st ~sid:k ~d ~up:(chance st 0.85) ~depleted:(Some false))
      |> List.filter (fun (x : O.structural) -> O.replenished x)
    in
    List.iter
      (fun all_s ->
         match match_diff ~all_s otape mtape day ~ss ~b0 ~b1 ~rs with
         | [] -> ()
         | d ->
           let bad_b0 l = match_diff ~all_s otape mtape day ~ss ~b0:l ~b1 ~rs <> [] in
           let b0' = shrink bad_b0 b0 in
           let bad_b1 l = match_diff ~all_s otape mtape day ~ss ~b0:b0' ~b1:l ~rs <> [] in
           let b1' = shrink bad_b1 b1 in
           let bad_r l =
             match_diff ~all_s otape mtape day ~ss ~b0:b0' ~b1:b1' ~rs:l <> []
           in
           let rs' = shrink bad_r rs in
           report
             ("match-" ^ if all_s then "all_s" else "own")
             s
             ((Printf.sprintf
                 "day %d; S d=%s; |b0|=%d->%d |b1|=%d->%d |r|=%d->%d"
                 day
                 (String.concat
                    ","
                    (List.map (fun (x : O.structural) -> string_of_int x.sd) ss))
                 (List.length b0)
                 (List.length b0')
                 (List.length b1)
                 (List.length b1')
                 (List.length rs)
                 (List.length rs')
               :: match_diff ~all_s otape mtape day ~ss ~b0:b0' ~b1:b1' ~rs:rs')
              @ ("(full case:)" :: d)))
      [ true; false ]
  done
;;

(* {1 Quote labels (PR 29)} *)

module QT = Ibit_quotes
module C = Ibit_cost

let price m =
  match
    C.price_of_string (Printf.sprintf "%d.%06d" (m / 1_000_000) (m mod 1_000_000))
  with
  | Ok p -> p
  | Error _ -> invalid_arg "price"
;;

let to_mquote (q : O.qquote) : QT.quote =
  { bid = price q.bid
  ; ask = price q.ask
  ; bid_size = q.bid_size
  ; ask_size = q.ask_size
  ; executable = q.firm
  }
;;

let of_mquote (q : QT.quote) : O.qquote =
  { bid = C.micros q.bid
  ; ask = C.micros q.ask
  ; bid_size = q.bid_size
  ; ask_size = q.ask_size
  ; firm = q.executable
  }
;;

let to_mevent (e : O.qevent) : QT.event =
  { seq = e.seq
  ; event_ms = e.ev
  ; avail_ms = e.av
  ; kind =
      (match e.qk with
       | O.Q_quote q -> QT.Quote (to_mquote q)
       | O.Q_withdrawal -> QT.Withdrawal
       | O.Q_halt -> QT.Halt
       | O.Q_resume -> QT.Resume
       | O.Q_correction (target, r) ->
         QT.Correction { target; replacement = Option.map to_mquote r })
  }
;;

let to_mclock = function
  | O.Receipt -> QT.Receipt_causal
  | O.Proxy -> QT.Exchange_time_proxy
;;

let of_refusal : QT.refusal -> O.qrefusal = function
  | QT.No_quote_known -> O.R_none_known
  | QT.Availability_unknown s -> O.R_availability s
  | QT.Withdrawn -> O.R_withdrawn
  | QT.Halted -> O.R_halted
  | QT.Awaiting_quote -> O.R_awaiting
  | QT.Invalidated s -> O.R_invalidated s
  | QT.Stale a -> O.R_stale a
  | QT.Not_two_sided -> O.R_crossed
  | QT.Not_executable -> O.R_not_firm
  | QT.Size_unknown s -> O.R_size_unknown (s = QT.Ask)
  | QT.Insufficient_size { side; shown } -> O.R_short (side = QT.Ask, shown)
;;

let show_refusal = function
  | O.R_none_known -> "no quote known"
  | O.R_availability s -> Printf.sprintf "availability unknown (seq %d)" s
  | O.R_withdrawn -> "withdrawn"
  | O.R_halted -> "halted"
  | O.R_awaiting -> "awaiting quote"
  | O.R_invalidated s -> Printf.sprintf "invalidated by %d" s
  | O.R_stale a -> Printf.sprintf "stale %d ms" a
  | O.R_crossed -> "not two-sided"
  | O.R_not_firm -> "not executable"
  | O.R_size_unknown a -> Printf.sprintf "%s size unknown" (if a then "ask" else "bid")
  | O.R_short (a, n) -> Printf.sprintf "%s size %d" (if a then "ask" else "bid") n
;;

let show_mark (m : O.qmark) =
  Printf.sprintf
    "quote seq %d (%d/%d) corrected %s known %d age %d"
    m.m_seq
    m.m_quote.bid
    m.m_quote.ask
    (match m.m_corrected with
     | Some c -> string_of_int c
     | None -> "-")
    m.m_known
    m.m_age
;;

let of_mmark clock x (m : QT.mark) =
  if m.clock <> to_mclock clock || m.at_ms <> x
  then Error "mark carries the wrong clock or instant"
  else
    Ok
      { O.m_quote = of_mquote m.quote
      ; m_seq = m.quote_seq
      ; m_corrected = m.corrected_by
      ; m_known = m.known_ms
      ; m_known_alt = m.known_ms
      ; m_age = m.age_ms
      }
;;

(* [known_ms] is either convention: when both the quote and its correction were known, or
   the correction's own known time (the module's documented choice). *)
let same_mark (o : O.qmark) (m : O.qmark) =
  { o with m_known = m.m_known; m_known_alt = m.m_known } = m
  && (m.m_known = o.m_known || m.m_known = o.m_known_alt)
;;

(* One known divergence, tallied rather than failed (see the PR 29 comment): a refusal
   named [Availability_unknown s] for an unavailable event [s] dated by the mark, where the
   oracle refuses for another rule, so only the reason differs. Since PR 29 at 2a50e2c an
   over-refusal (the module refuses where the oracle accepts) is a hard mismatch. *)
let unavailable events x s =
  List.exists (fun (e : O.qevent) -> e.seq = s && e.av = None && e.ev <= x) events
;;

let tolerated events x (r : QT.refusal) =
  match r with
  | QT.Availability_unknown s when unavailable events x s ->
    bump "quotes known reason (availability named)";
    true
  | _ -> false
;;

(* Agreement of one mark: the same quote state when the oracle accepts, and otherwise a
   refusal that names one of the rules the oracle found failing. *)
let mark_agree events clock x oracle (got : (QT.mark, QT.refusal) result) =
  match oracle, got with
  | Ok om, Ok mm ->
    (match of_mmark clock x mm with
     | Error e -> Some e
     | Ok mm when same_mark om mm -> None
     | Ok mm -> Some (Printf.sprintf "oracle %s, module %s" (show_mark om) (show_mark mm)))
  | Ok om, Error r ->
    Some
      (Printf.sprintf
         "oracle accepts %s, module refuses: %s"
         (show_mark om)
         (show_refusal (of_refusal r)))
  | Error rs, Ok mm ->
    Some
      (Printf.sprintf
         "oracle refuses (%s), module accepts %s"
         (String.concat "; " (List.map show_refusal rs))
         (match of_mmark clock x mm with
          | Ok m -> show_mark m
          | Error e -> e))
  | Error rs, Error r ->
    if List.mem (of_refusal r) rs || tolerated events x r
    then None
    else
      Some
        (Printf.sprintf
           "oracle refuses (%s), module refuses with %s"
           (String.concat "; " (List.map show_refusal rs))
           (show_refusal (of_refusal r)))
;;

let show_qevent t0 (e : O.qevent) =
  let av =
    match e.av with
    | Some a -> Printf.sprintf "%+d" (a - t0)
    | None -> "none"
  in
  let q (q : O.qquote) =
    let sz = function
      | Some n -> string_of_int n
      | None -> "?"
    in
    Printf.sprintf
      "%d x %s / %d x %s%s"
      q.bid
      (sz q.bid_size)
      q.ask
      (sz q.ask_size)
      (if q.firm then "" else " not firm")
  in
  Printf.sprintf
    "seq %d event %+d avail %s: %s"
    e.seq
    (e.ev - t0)
    av
    (match e.qk with
     | O.Q_quote x -> "quote " ^ q x
     | O.Q_withdrawal -> "withdrawal"
     | O.Q_halt -> "halt"
     | O.Q_resume -> "resume"
     | O.Q_correction (t, None) -> Printf.sprintf "cancel %d" t
     | O.Q_correction (t, Some x) -> Printf.sprintf "correct %d to %s" t (q x))
;;

let gen_qquote st : O.qquote =
  let bid =
    40_000_000 + (range st (-300) 300 * 10_000) + if chance st 0.05 then 5_000 else 0
  in
  let spread = pick st [| 1; 1; 1; 1; 2; 3; 0; -1 |] * 10_000 in
  let size () =
    pick st [| Some 100; Some 100; Some 300; Some 1_000; Some 99; Some 0; None |]
  in
  { bid
  ; ask = bid + spread
  ; bid_size = size ()
  ; ask_size = size ()
  ; firm = chance st 0.92
  }
;;

(* A valid feed: strictly increasing [seq], times near [t0], corrections of earlier quotes. *)
let gen_qfeed st ~seq0 t0 =
  let n = range st 1 22 in
  let rec go i seq t acc =
    if i = n
    then List.rev acc
    else (
      let step =
        pick st [| 0; 0; 1; 300; 999; 1_000; 1_001; 1_999; 2_000; 2_001; 2_500; 4_000 |]
      in
      let t = if chance st 0.1 then max 0 (t - range st 0 1_500) else t + step in
      let av =
        if chance st 0.12
        then None
        else if chance st 0.08
        then Some (t - range st 0 1_000)
        else Some (t + pick st [| 0; 0; 1; 50; 500; 1_999; 2_000; 2_001; 3_000 |])
      in
      let quotes =
        List.filter_map
          (fun (e : O.qevent) ->
             match e.qk with
             | O.Q_quote _ -> Some e.seq
             | _ -> None)
          acc
      in
      let r = Random.State.float st 1. in
      let qk =
        if r < 0.55 || quotes = []
        then O.Q_quote (gen_qquote st)
        else if r < 0.63
        then O.Q_withdrawal
        else if r < 0.7
        then O.Q_halt
        else if r < 0.77
        then O.Q_resume
        else
          O.Q_correction
            ( pick st (Array.of_list quotes)
            , if chance st 0.3 then None else Some (gen_qquote st) )
      in
      go (i + 1) (seq + range st 1 3) t ({ O.seq; ev = t; av; qk } :: acc))
  in
  go 0 seq0 t0 []
;;

(* Marks that sit on the rules' edges: known times, the staleness edge, and either side. *)
let gen_marks st (events : O.qevent list) =
  let arr = Array.of_list events in
  List.init 12 (fun _ ->
    if Array.length arr = 0 || chance st 0.15
    then (if Array.length arr = 0 then 0 else arr.(0).ev) + range st (-100) 6_000
    else (
      let e = pick st arr in
      let d = range st (-1) 1 in
      match Random.State.int st 3 with
      | 0 ->
        (match e.av with
         | Some a -> max e.ev a
         | None -> e.ev)
        + d
      | 1 -> e.ev + O.q_stale_ms + d
      | _ -> e.ev + range st 0 3_000))
;;

let quote_day st =
  let d0 = O.days_of_civil 2026 4 3
  and d1 = O.days_of_civil 2026 10 28 in
  (range st d0 d1 * O.day_ms) + range st (13 * O.hour_ms) (20 * O.hour_ms)
;;

let marks_diff events marks =
  match QT.feed (List.map to_mevent events) with
  | Error es ->
    [ Printf.sprintf
        "valid feed refused: %s"
        (String.concat "; " (List.map QT.feed_error_name es))
    ]
  | Ok feed ->
    List.concat_map
      (fun (clock, ask, x) ->
         match
           mark_agree
             events
             clock
             x
             (O.q_mark clock events ~ask x)
             (QT.mark_at (to_mclock clock) feed ~side:(if ask then QT.Ask else QT.Bid) x)
         with
         | None -> []
         | Some m ->
           [ Printf.sprintf
               "%s %s mark at %d: %s"
               (if clock = O.Receipt then "receipt" else "proxy")
               (if ask then "ask" else "bid")
               x
               m
           ])
      marks
;;

let cost_agree (o : O.qcost) (m : C.breakdown) =
  Q.equal o.gross m.gross_mid
  && Q.equal o.touch m.touch
  && Q.equal o.spread m.spread
  && Q.equal o.slip m.slippage
  && Q.equal o.reg m.regulatory
  && Q.equal o.extra m.additional
  && Q.equal o.net m.net
;;

let show_label = function
  | O.L_bad_schedule -> "bad schedule"
  | O.L_embargoed t -> Printf.sprintf "embargoed mark %d" t
  | O.L_negative_addition -> "negative addition"
  | O.L_no_fill rs -> "no fill: " ^ String.concat "; " (List.map show_refusal rs)
  | O.L_unresolved (m, rs) ->
    Printf.sprintf
      "unresolved exit after %s: %s"
      (show_mark m)
      (String.concat "; " (List.map show_refusal rs))
  | O.L_complete (e, x, c, _) ->
    Printf.sprintf
      "complete %s -> %s net %s"
      (show_mark e)
      (show_mark x)
      (C.to_decimal ~digits:4 c.net)
;;

let label_agree events clock ~d ~l ~h oracle got =
  let entry = d + l
  and exit = d + l + h in
  let mark x om mm =
    match of_mmark clock x mm with
    | Ok m -> same_mark om m
    | Error _ -> false
  in
  let refused rs x r = List.mem (of_refusal r) rs || tolerated events x r in
  let ok =
    match oracle, (got : (QT.label, QT.label_error) result) with
    | O.L_bad_schedule, Error QT.Bad_schedule -> true
    | O.L_embargoed t, Error (QT.Embargoed_mark t') -> t = t'
    | O.L_negative_addition, Error (QT.Cost (C.Negative_addition _)) -> true
    | O.L_no_fill rs, Ok (QT.No_fill r) -> refused rs entry r
    | O.L_unresolved (om, rs), Ok (QT.Unresolved_exit { entry = mm; refusal }) ->
      mark entry om mm && refused rs exit refusal
    | ( O.L_complete (oe, ox, op, ot)
      , Ok (QT.Complete { entry = me; exit = mx; primary; touch_only }) ) ->
      mark entry oe me
      && mark exit ox mx
      && cost_agree op primary
      && cost_agree ot touch_only
    | _ -> false
  in
  let opp =
    match O.q_opportunity oracle, got with
    | Some o, Ok lab -> o = QT.opportunity_bp lab
    | None, Error _ -> true
    | _ -> false
  in
  if ok && opp
  then None
  else
    Some
      (Printf.sprintf
         "label d=%d l=%d h=%d: oracle %s; module %s"
         d
         l
         h
         (show_label oracle)
         (match got with
          | Error e -> QT.label_error_name e
          | Ok (QT.No_fill r) -> "no fill: " ^ show_refusal (of_refusal r)
          | Ok (QT.Unresolved_exit { refusal; _ }) ->
            "unresolved exit: " ^ show_refusal (of_refusal refusal)
          | Ok (QT.Complete { primary; _ }) ->
            "complete net " ^ C.to_decimal ~digits:4 primary.net))
;;

let to_additions = List.mapi (fun i bp -> { C.label = Printf.sprintf "a%d" i; bp })

let labels_diff clock events ~additions schedules ~ladder_at =
  match QT.feed (List.map to_mevent events) with
  | Error _ -> [ "valid feed refused" ]
  | Ok feed ->
    let madd = to_additions additions in
    let one (d, l, h) =
      label_agree
        events
        clock
        ~d
        ~l
        ~h
        (O.q_label clock events ~additions ~d ~l ~h)
        (QT.label
           (to_mclock clock)
           feed
           ~additions:madd
           { QT.decision_ms = d; latency_ms = l; horizon_ms = h })
    in
    let ladder =
      match ladder_at with
      | None -> []
      | Some d ->
        let got = QT.ladder (to_mclock clock) feed ~additions:madd ~decision_ms:d in
        let keys = List.sort compare (List.map fst got) in
        let want =
          List.sort
            compare
            (List.concat_map (fun l -> List.map (fun h -> l, h) O.horizons) O.latencies)
        in
        if keys <> want
        then [ "ladder pairs differ from the latency x horizon ladders" ]
        else
          List.filter_map
            (fun ((l, h), r) ->
               label_agree
                 events
                 clock
                 ~d
                 ~l
                 ~h
                 (O.q_label clock events ~additions ~d ~l ~h)
                 r)
            got
    in
    List.filter_map one schedules @ ladder
;;

(* Single injected feed faults, each with the one error it must produce. *)
let gen_fault st (events : O.qevent list) =
  let last = List.nth events (List.length events - 1) in
  let next = last.seq + 1 in
  let base = List.filteri (fun i _ -> i < List.length events - 1) events in
  match Random.State.int st 7 with
  | 0 when base <> [] ->
    let prev = List.nth base (List.length base - 1) in
    let targeted =
      List.exists
        (fun (e : O.qevent) ->
           match e.qk with
           | O.Q_correction (t, _) -> t = last.seq
           | _ -> false)
        events
    in
    if targeted
    then None
    else
      Some (base @ [ { last with seq = prev.seq } ], Printf.sprintf "unsorted %d" prev.seq)
  | 1 ->
    Some
      ( events @ [ { last with seq = next; ev = -1; av = None } ]
      , Printf.sprintf "negative %d" next )
  | 2 ->
    Some
      ( events @ [ { last with seq = next; av = Some (-1) } ]
      , Printf.sprintf "negative %d" next )
  | 3 ->
    Some
      ( events @ [ { last with seq = next; ev = O.embargo_ms; av = None } ]
      , Printf.sprintf "embargoed %d" next )
  | 4 ->
    Some
      ( events @ [ { last with seq = next; av = Some O.embargo_ms } ]
      , Printf.sprintf "embargoed %d" next )
  | 5 ->
    let non_quotes =
      List.filter_map
        (fun (e : O.qevent) ->
           match e.qk with
           | O.Q_quote _ -> None
           | _ -> Some e.seq)
        events
    in
    let target =
      if non_quotes <> [] && chance st 0.5
      then pick st (Array.of_list non_quotes)
      else next + 5
    in
    Some
      ( events @ [ { last with seq = next; qk = O.Q_correction (target, None) } ]
      , Printf.sprintf "target %d->%d" next target )
  | _ ->
    let q = gen_qquote st in
    Some
      ( events
        @ [ { last with seq = next; qk = O.Q_quote { q with ask_size = Some (-1) } } ]
      , Printf.sprintf "size %d" next )
;;

let name_feed_error = function
  | QT.Unsorted_seq s -> Printf.sprintf "unsorted %d" s
  | QT.Negative_time s -> Printf.sprintf "negative %d" s
  | QT.Embargoed_event s -> Printf.sprintf "embargoed %d" s
  | QT.Unknown_target { seq; target } -> Printf.sprintf "target %d->%d" seq target
  | QT.Negative_size s -> Printf.sprintf "size %d" s
;;

let run_quotes n =
  let feeds = ref 0 in
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0x9407e; s |] in
    let t0 = quote_day st in
    let events = gen_qfeed st ~seq0:(range st 0 5) t0 in
    incr feeds;
    (* Marks on either clock and side. *)
    let marks =
      List.map
        (fun x -> pick st [| O.Receipt; O.Receipt; O.Proxy |], chance st 0.5, x)
        (gen_marks st events)
    in
    List.iter
      (fun (clock, ask, x) ->
         match O.q_mark clock events ~ask x with
         | Ok _ -> bump "quotes mark accepted"
         | Error rs ->
           List.iter
             (fun r ->
                bump
                  ("quotes refused "
                   ^
                   match r with
                   | O.R_availability _ -> "availability"
                   | O.R_invalidated _ -> "invalidated"
                   | O.R_stale _ -> "stale"
                   | O.R_short _ -> "short"
                   | r -> show_refusal r))
             rs)
      marks;
    (match marks_diff events marks with
     | [] -> ()
     | d ->
       let small =
         shrink (fun e -> O.q_feed_errors e = [] && marks_diff e marks <> []) events
       in
       report
         "quotes"
         s
         (List.map (show_qevent t0) small
          @ List.map (Printf.sprintf "(t0 %d) %s" t0) (marks_diff small marks)
          @ ("(full case:)" :: d)));
    (* Labels: a second cluster near the exit, decisions placed so the entry sits on an
       edge, and occasional schedule and embargo edges. *)
    let l = pick st (Array.of_list O.latencies)
    and h = pick st (Array.of_list O.horizons) in
    let last_seq = List.fold_left (fun a (e : O.qevent) -> max a e.seq) 0 events in
    let events2 = events @ gen_qfeed st ~seq0:(last_seq + 1) (t0 + l + h - 2_500) in
    let entry_x = List.hd (gen_marks st events) in
    let d = entry_x - l in
    (* A third of the cases replace the clusters with one clean quote at each leg, so that
       complete round trips (and the cost key) are exercised. *)
    let events2, d =
      if chance st 0.35
      then (
        let r = range st 0 2_100 in
        let clean () =
          let q = gen_qquote st in
          let q = if q.ask <= q.bid then { q with ask = q.bid + 10_000 } else q in
          O.Q_quote
            { q with
              firm = true
            ; bid_size = Some 100
            ; ask_size = Some (range st 100 400)
            }
        in
        let leg seq ev = { O.seq; ev; av = Some (ev + range st 0 50); qk = clean () } in
        let a = t0 + r - range st 0 2_100
        and b = t0 + r + h - range st 0 2_100 in
        [ leg 1 (min a (t0 + r)); leg 2 (min b (t0 + r + h)) ], t0 + r - l)
      else events2, d
    in
    let schedules =
      [ d, l, h; d + range st (-3) 3, l, h ]
      @ (if chance st 0.1
         then [ pick st [| -1; d |], pick st [| -1; l; O.embargo_ms + 1 |], h ]
         else [])
      @
      if chance st 0.1
      then [ O.embargo_ms - l - h - range st 0 1, l, h; O.embargo_ms, l, h ]
      else []
    in
    let additions =
      if chance st 0.3
      then [ Q.of_ints (range st 0 100) 100 ]
      else if chance st 0.03
      then [ Q.of_ints (-1) 100 ]
      else []
    in
    let clock = if chance st 0.8 then O.Receipt else O.Proxy in
    List.iter
      (fun (d, l, h) ->
         bump
           ("quotes label "
            ^
            match O.q_label clock events2 ~additions ~d ~l ~h with
            | O.L_complete _ -> "complete"
            | O.L_no_fill _ -> "no fill"
            | O.L_unresolved _ -> "unresolved"
            | O.L_embargoed _ -> "embargoed"
            | O.L_bad_schedule -> "bad schedule"
            | O.L_negative_addition -> "negative addition"))
      schedules;
    let ladder_at = if chance st 0.2 then Some d else None in
    (match labels_diff clock events2 ~additions schedules ~ladder_at with
     | [] -> ()
     | dd ->
       let small =
         shrink
           (fun e ->
              O.q_feed_errors e = []
              && labels_diff clock e ~additions schedules ~ladder_at <> [])
           events2
       in
       report
         "quote labels"
         s
         (List.map (show_qevent t0) small
          @ List.map
              (Printf.sprintf "(t0 %d) %s" t0)
              (labels_diff clock small ~additions schedules ~ladder_at)
          @ ("(full case:)" :: dd)));
    (* Feed validation: one injected fault, one expected error. *)
    match gen_fault st events with
    | None -> ()
    | Some (bad, want) ->
      bump "quotes feed fault";
      (match QT.feed (List.map to_mevent bad) with
       | Error [ e ] when name_feed_error e = want && O.q_feed_errors bad = [ want ] -> ()
       | got ->
         report
           "quote feed"
           s
           (List.map (show_qevent t0) bad
            @ [ Printf.sprintf
                  "want [%s], module %s"
                  want
                  (match got with
                   | Ok _ -> "accepts"
                   | Error es ->
                     "[" ^ String.concat "; " (List.map name_feed_error es) ^ "]")
              ]))
  done;
  (* The H-1 worked example, computed by the oracle alone: 10 bp touch, 5.76 bp net. *)
  let q b a : O.qquote =
    { bid = b; ask = a; bid_size = Some 100; ask_size = Some 100; firm = true }
  in
  let c =
    O.q_cost
      ~primary:true
      ~additions:[]
      (q 99_990_000 100_010_000)
      (q 100_110_000 100_130_000)
  in
  if not (Q.equal c.touch (Q.of_int 10) && Q.equal c.net (Q.of_ints 576 100))
  then report "quote cost example" 0 [ "oracle cost key misses the H-1 worked example" ];
  Printf.printf "quotes: %d feeds through Ibit_quotes\n" !feeds
;;

(* {1 F3 stress certificate (PR 22)} *)

module FS = F3_stress
module FR = F3_reset

(* A decimal string for n / 10^k, exact. *)
let dec n k =
  let neg = n < 0 in
  let a = abs n in
  let p = int_of_float (10. ** float_of_int k) in
  if k = 0
  then string_of_int n
  else Printf.sprintf "%s%d.%0*d" (if neg then "-" else "") (a / p) k (a mod p)
;;

(* An exact decimal rendering of [q] when its denominator has only factors 2 and 5. *)
let q_dec q =
  let rec go k =
    if k > 40
    then None
    else (
      let scaled = Q.mul q (Q.of_bigint (Z.pow (Z.of_int 10) k)) in
      if Z.equal (Q.den scaled) Z.one
      then (
        let z = Q.num scaled in
        let neg = Z.sign z < 0 in
        let digits = Z.to_string (Z.abs z) in
        let digits =
          if String.length digits <= k
          then String.make (k - String.length digits + 1) '0' ^ digits
          else digits
        in
        let n = String.length digits in
        Some
          ((if neg then "-" else "")
           ^
           if k = 0
           then digits
           else String.sub digits 0 (n - k) ^ "." ^ String.sub digits (n - k) k))
      else go (k + 1))
  in
  go 0
;;

(* A leg as decimal strings, so that oracle and module read the same inputs. *)
type sleg =
  { s_name : string
  ; s_adv : string
  ; s_ra : string
  ; s_rlate : string
  ; s_funds : (string * string * string * string * (string * string * string) option) list
    (** ticker, leverage, net assets, starting exposure ratio, innovation *)
  }

let to_oleg l : O.f3leg =
  let q = Q.of_string in
  { g_name = l.s_name
  ; g_adv = q l.s_adv
  ; g_ra = q l.s_ra
  ; g_rlate = q l.s_rlate
  ; g_funds =
      List.map
        (fun (t, lev, a0, b, inn) ->
           let dm, df, dk = Option.value inn ~default:("0", "0", "0") in
           { O.f_ticker = t
           ; f_lev = q lev
           ; f_a0 = q a0
           ; f_beta = q b
           ; f_dm = q dm
           ; f_df = q df
           ; f_dk = q dk
           })
        l.s_funds
  }
;;

let to_mleg l =
  let f = float_of_string in
  let funds =
    List.map
      (fun (t, lev, a0, b, _) -> { FR.ticker = t; lev = f lev; a0 = f a0; beta0 = f b })
      l.s_funds
  in
  let innov =
    List.filter_map
      (fun (t, _, _, _, inn) ->
         Option.map (fun (dm, df, dk) -> t, { FR.dm = f dm; df = f df; dk = f dk }) inn)
      l.s_funds
  in
  FS.synthetic
    ~underlying:l.s_name
    ~adv:(f l.s_adv)
    ~r_a:(f l.s_ra)
    ~r_late:(f l.s_rlate)
    ~innov
    funds
;;

let gen_sleg st name =
  let n = if chance st 0.03 then 0 else range st 1 3 in
  let funds =
    List.init n (fun i ->
      let lev = pick st [| 2; -1; -2 |] in
      let t =
        if chance st 0.03 && i > 0 then name ^ "0" else Printf.sprintf "%s%d" name i
      in
      ( t
      , string_of_int lev
      , (if chance st 0.02
         then "0"
         else dec ((range st 1 900 * 1_000_000) + range st 0 99) 2)
      , dec ((lev * 100) + range st (-12) 12) 2
      , if chance st 0.4
        then
          Some
            ( dec (range st (-2_000_000) 2_000_000) 0
            , dec (range st (-3_000_000) 3_000_000) 0
            , dec (range st (-2_000_000) 2_000_000) 0 )
        else None ))
  in
  { s_name = name
  ; s_adv = (if chance st 0.02 then "0" else dec (range st 1 999 * 1_000_000) 0)
  ; s_ra = dec (range st (-800) 800) 4
  ; s_rlate =
      dec
        (range st (-150) 150 * if chance st 0.3 then 1 else 7)
        (if chance st 0.3 then 4 else 5)
  ; s_funds = funds
  }
;;

(* Replace leg [a] with one whose worst-case gap over [b] is exactly zero (or nudged by
   [eps] in r_late), when the exact solution is a finite decimal. *)
let tie_leg st (a : sleg) (b : sleg) =
  let ob = to_oleg b in
  if O.f3_leg_invalid ob
  then None
  else (
    let ds_b, _, j_b = O.f3_scores ob in
    let lev = pick st [| 2; -1 |] in
    let a0 = Q.of_int 100_000_000
    and adv = Q.of_int 1_000_000_000 in
    let j_a = Q.div (Q.mul (Q.of_ints 1 100) (Q.mul (Q.of_int (abs lev)) a0)) adv in
    let target = Q.add ds_b (Q.add j_a j_b) in
    let r = Q.div (Q.mul target adv) (Q.mul a0 (Q.of_int (lev * (lev - 1)))) in
    let r =
      Q.add
        r
        (pick
           st
           [| Q.zero
            ; Q.zero
            ; Q.of_ints 1 1_000_000_000_000_000
            ; Q.of_ints (-1) 1_000_000_000_000
           |])
    in
    match q_dec r with
    | None -> None
    | Some rl ->
      Some
        { a with
          s_adv = "1000000000"
        ; s_ra = "0"
        ; s_rlate = rl
        ; s_funds =
            [ a.s_name ^ "T", string_of_int lev, "100000000", string_of_int lev, None ]
        })
;;

let f3_show_issue = function
  | O.I_duplicate_leg u -> "duplicate leg " ^ u
  | O.I_unknown_leg u -> "unknown leg " ^ u
  | O.I_self u -> "self comparison " ^ u
  | O.I_duplicate_comparison (a, b) -> Printf.sprintf "duplicate %s>%s" a b
  | O.I_contradictory (a, b) -> Printf.sprintf "contradictory %s>%s" a b
  | O.I_blank_selector -> "blank selector"
  | O.I_duplicate_position u -> "duplicate position " ^ u
;;

let of_fs_issue : FS.issue -> O.f3issue = function
  | FS.Duplicate_leg u -> O.I_duplicate_leg u
  | FS.Unknown_leg u -> O.I_unknown_leg u
  | FS.Self_comparison u -> O.I_self u
  | FS.Duplicate_comparison c -> O.I_duplicate_comparison (c.above, c.below)
  | FS.Contradictory_comparison c -> O.I_contradictory (c.above, c.below)
  | FS.Blank_selector -> O.I_blank_selector
  | FS.Duplicate_position u -> O.I_duplicate_position u
;;

type f3case =
  { legs : sleg list
  ; selection :
      (string
      * bool
      * (string * string) list
      * ((string * int) list * (string * int) list) option)
        option
  }

let qf x = Q.of_float x

(* Exact checks of one outcome: the float gap is within its guard of the exact gap, the
   verdict never contradicts the exact sign, a tie is within twice the guard, and the naive
   rank change agrees with the exact naive order. *)
let outcome_diff scores (o : FS.outcome) =
  let a = o.comparison.above
  and b = o.comparison.below in
  match List.assoc_opt a scores, List.assoc_opt b scores with
  | None, _ | _, None -> [ "outcome for a pair without legs" ]
  | Some (dsa, na, ja), Some (dsb, nb, jb) ->
    let sep = Q.sub dsa dsb
    and rad = Q.add ja jb in
    let gap = Q.sub sep rad in
    let guard = qf o.guard in
    let err = Q.abs (Q.sub (qf o.worst_gap) gap) in
    let near x y =
      Q.leq
        (Q.abs (Q.sub (qf x) y))
        (Q.mul (Q.of_ints 1 1_000_000_000) (Q.add Q.one (Q.abs y)))
    in
    let ngap = Q.sub na nb in
    let nscale = Q.add (Q.abs na) (Q.abs nb) in
    let bad = ref [] in
    let say fmt = Printf.ksprintf (fun m -> bad := m :: !bad) fmt in
    if Q.gt err guard
    then
      say
        "%s>%s: float gap %.17g is %.3g from the exact gap, beyond its guard %.3g"
        a
        b
        o.worst_gap
        (Q.to_float err)
        o.guard;
    (match o.verdict with
     | FS.Survives when Q.leq gap Q.zero ->
       say "%s>%s survives with exact gap %s" a b (Q.to_string gap)
     | FS.Fails when Q.geq gap Q.zero ->
       say "%s>%s fails with exact gap %s" a b (Q.to_string gap)
     | FS.Within_guard when Q.gt (Q.abs gap) (Q.mul (Q.of_int 2) guard) ->
       say "%s>%s within guard %.3g but exact gap %s" a b o.guard (Q.to_string gap)
     | _ -> ());
    (match o.rank_change with
     | FS.Rank_change when Q.geq ngap Q.zero ->
       say "%s>%s: rank change with exact naive gap %s" a b (Q.to_string ngap)
     | FS.No_rank_change when Q.leq ngap Q.zero ->
       say "%s>%s: no rank change with exact naive gap %s" a b (Q.to_string ngap)
     | FS.Naive_tie when Q.gt (Q.abs ngap) (Q.mul (Q.of_ints 1 1_000_000_000) nscale) ->
       say "%s>%s: naive tie with exact naive gap %s" a b (Q.to_string ngap)
     | _ -> ());
    if o.rank_disagreement <> (o.verdict = FS.Survives && o.rank_change = FS.Rank_change)
    then say "%s>%s: rank disagreement flag inconsistent" a b;
    if not (near o.separation sep && near o.radius rad)
    then say "%s>%s: separation or radius off" a b;
    if Q.equal gap Q.zero then bump "f3 exact tie";
    if Q.lt (Q.abs gap) (Q.of_ints 1 1_000_000_000) then bump "f3 near tie (|gap| < 1e-9)";
    bump
      ("f3 verdict "
       ^
       match o.verdict with
       | FS.Survives -> "survives"
       | FS.Fails -> "fails"
       | FS.Within_guard -> "within guard");
    if o.rank_disagreement then bump "f3 rank disagreement";
    List.rev !bad
;;

let f3_diff (c : f3case) =
  let olegs = List.map to_oleg c.legs in
  (* Leg construction: the module must refuse exactly the invalid legs. *)
  let built =
    List.map2
      (fun l o ->
         let m =
           try Ok (to_mleg l) with
           | Invalid_argument e -> Error e
         in
         l.s_name, O.f3_leg_invalid o, m)
      c.legs
      olegs
  in
  let construction =
    List.filter_map
      (fun (n, inv, m) ->
         match inv, m with
         | true, Ok _ -> Some ("invalid leg accepted: " ^ n)
         | false, Error e -> Some (Printf.sprintf "valid leg %s refused: %s" n e)
         | _ -> None)
      built
  in
  let valid = List.filter (fun o -> not (O.f3_leg_invalid o)) olegs in
  let scored = List.filter_map (fun (_, _, m) -> Result.to_option m) built in
  let scores = List.map (fun o -> o.O.g_name, O.f3_scores o) valid in
  let selection =
    Option.map
      (fun (selector, frozen, cs, pos) ->
         { FS.selector
         ; frozen
         ; comparisons = List.map (fun (above, below) -> { FS.above; below }) cs
         ; positions =
             Option.map
               (fun (n, s) -> { FS.naive_positions = n; structural_positions = s })
               pos
         })
      c.selection
  in
  let cert = FS.certify selection scored in
  let status, evaluated =
    match c.selection, cert.status with
    | None, FS.Unresolved FS.Missing_selector -> [], None
    | None, _ -> [ "no selector, but not Unresolved Missing_selector" ], None
    | Some (selector, _, cs, pos), st ->
      let issues = O.f3_issues ~selector ~comparisons:cs ~positions:pos valid in
      (match st with
       | FS.Invalid is ->
         let got = List.map of_fs_issue is in
         (* The interface promises a sorted list independent of input order; which
            order is the module's own, so check invariance under reversal. *)
         let reversed =
           FS.certify
             (Option.map
                (fun (sl : FS.selection) ->
                   { sl with
                     comparisons = List.rev sl.comparisons
                   ; positions =
                       Option.map
                         (fun (p : FS.position_pair) ->
                            { FS.naive_positions = List.rev p.naive_positions
                            ; structural_positions = List.rev p.structural_positions
                            })
                         sl.positions
                   })
                selection)
             (List.rev scored)
         in
         if reversed.status <> FS.Invalid is
         then [ "issue list depends on input order" ], None
         else if List.sort_uniq compare got = issues
         then (
           bump "f3 status invalid";
           List.iter
             (fun i ->
                bump
                  ("f3 issue "
                   ^
                   match i with
                   | O.I_duplicate_leg _ -> "duplicate leg"
                   | O.I_unknown_leg _ -> "unknown leg"
                   | O.I_self _ -> "self comparison"
                   | O.I_duplicate_comparison _ -> "duplicate comparison"
                   | O.I_contradictory _ -> "contradictory"
                   | O.I_blank_selector -> "blank selector"
                   | O.I_duplicate_position _ -> "duplicate position"))
             issues;
           [], None)
         else
           ( [ Printf.sprintf
                 "issues: oracle [%s], module [%s]"
                 (String.concat "; " (List.map f3_show_issue issues))
                 (String.concat "; " (List.map f3_show_issue got))
             ]
           , None )
       | FS.Unresolved (FS.Empty_selection s) when cs = [] && s = selector ->
         bump "f3 status empty selection";
         [], None
       | FS.Evaluated os when issues = [] && cs <> [] ->
         let pairs =
           List.map (fun (o : FS.outcome) -> o.comparison.above, o.comparison.below) os
         in
         if pairs <> cs
         then [ "outcomes not in contract order" ], None
         else (
           bump "f3 status evaluated";
           List.concat_map (outcome_diff scores) os, Some os)
       | _ ->
         ( [ Printf.sprintf
               "status disagrees: oracle %s"
               (if issues <> []
                then "invalid: " ^ String.concat "; " (List.map f3_show_issue issues)
                else if cs = []
                then "empty selection"
                else "evaluated")
           ]
         , None ))
  in
  let execution =
    let module E = struct
      type t =
        | U of FS.execution_reason list
        | N of FS.execution_reason list
        | X
    end
    in
    let want =
      match c.selection with
      | None -> E.U [ FS.No_selector ]
      | Some (_, frozen, _, pos) ->
        let unresolved =
          (if frozen then [] else [ FS.Selector_not_frozen ])
          @ (if pos = None then [ FS.No_positions ] else [])
          @ if evaluated = None then [ FS.Comparisons_unevaluated ] else []
        in
        if unresolved <> []
        then E.U unresolved
        else (
          let decided =
            (match pos with
             | Some (n, s) when O.f3_same_positions n s -> [ FS.Identical_positions ]
             | _ -> [])
            @ List.filter_map
                (fun (o : FS.outcome) ->
                   if o.verdict = FS.Survives
                   then None
                   else Some (FS.Comparison_not_surviving o.comparison))
                (Option.value evaluated ~default:[])
          in
          if decided = [] then E.X else E.N decided)
    in
    let got =
      match cert.execution with
      | FS.Executable -> E.X
      | FS.Not_executable r -> E.N r
      | FS.Execution_unresolved r -> E.U r
    in
    let norm = function
      | E.U r -> E.U (List.sort_uniq compare r)
      | E.N r -> E.N (List.sort_uniq compare r)
      | E.X -> E.X
    in
    let show = function
      | E.X -> "executable"
      | (E.N r | E.U r) as e ->
        (match e with
         | E.N _ -> "not executable: "
         | _ -> "unresolved: ")
        ^ String.concat ", " (List.map FS.execution_reason_to_tsv r)
    in
    bump
      ("f3 execution "
       ^
       match want with
       | E.X -> "executable"
       | E.N _ -> "not executable"
       | E.U _ -> "unresolved");
    if norm want = norm got
    then []
    else [ Printf.sprintf "execution: oracle %s, module %s" (show want) (show got) ]
  in
  let summary =
    let all =
      match evaluated with
      | Some os -> List.for_all (fun (o : FS.outcome) -> o.verdict = FS.Survives) os
      | None -> false
    in
    let rd =
      match evaluated with
      | Some os ->
        List.length (List.filter (fun (o : FS.outcome) -> o.rank_disagreement) os)
      | None -> 0
    in
    (if FS.all_survive cert <> all then [ "all_survive disagrees" ] else [])
    @ (if FS.rank_disagreements cert <> rd then [ "rank_disagreements disagrees" ] else [])
    @
    if cert.provenance <> FS.Synthetic
    then [ "synthetic legs not labelled synthetic" ]
    else []
  in
  construction @ status @ execution @ summary
;;

let gen_f3 st =
  let names =
    List.init
      (if chance st 0.1 then 1 else range st 2 6)
      (fun i -> String.make 1 (Char.chr (65 + i)))
  in
  let names = if chance st 0.05 then names @ [ List.hd names ] else names in
  let legs = List.map (gen_sleg st) names in
  let pool = Array.of_list (List.sort_uniq compare names) in
  let cs =
    List.init (range st 0 4) (fun _ ->
      let a = pick st pool in
      let others = List.filter (( <> ) a) (Array.to_list pool) in
      if others = [] || chance st 0.04 then a, a else a, pick st (Array.of_list others))
  in
  (* Mostly a clean contract; the injections below add each issue kind. *)
  let cs =
    if chance st 0.8
    then
      List.fold_left
        (fun acc (a, b) ->
           if a = b || List.mem (a, b) acc || List.mem (b, a) acc
           then acc
           else acc @ [ a, b ])
        []
        cs
    else cs
  in
  let cs = if chance st 0.03 then cs @ [ "Z", "A" ] else cs in
  let cs = if cs <> [] && chance st 0.04 then cs @ [ List.hd cs ] else cs in
  let cs =
    if cs <> [] && chance st 0.04
    then (
      let a, b = List.hd cs in
      cs @ [ b, a ])
    else cs
  in
  (* Ties on the first comparison. *)
  let legs =
    match cs with
    | (a, b) :: _ when a <> b && chance st 0.3 ->
      (match List.find_opt (fun l -> l.s_name = b) legs with
       | Some lb ->
         (* Leg [b] keeps an ADV that makes the solved r_late a finite decimal. *)
         let lb =
           { lb with s_adv = pick st [| "1000000000"; "2000000000"; "500000000" |] }
         in
         List.map
           (fun l ->
              if l.s_name = a
              then Option.value (tie_leg st l lb) ~default:l
              else if l.s_name = b
              then lb
              else l)
           legs
       | None -> legs)
    | _ -> legs
  in
  (* Leg b's ADV must be the one tie_leg solved against. *)
  let positions () =
    let side () =
      List.filter_map
        (fun n ->
           if chance st 0.6 then Some (n, pick st [| 0; 1; -1; 100; -100 |]) else None)
        (Array.to_list pool)
    in
    let n = side () in
    let s =
      if chance st 0.4
      then if chance st 0.5 then List.rev n else n @ [ "Q", 0 ]
      else side ()
    in
    let s = if s <> [] && chance st 0.05 then s @ [ List.hd s ] else s in
    n, s
  in
  { legs
  ; selection =
      (if chance st 0.08
       then None
       else
         Some
           ( (if chance st 0.06 then pick st [| ""; " " |] else "sel")
           , chance st 0.8
           , cs
           , if chance st 0.85 then Some (positions ()) else None ))
  }
;;

let show_sleg l =
  Printf.sprintf
    "leg %s adv %s r_a %s r_late %s: %s"
    l.s_name
    l.s_adv
    l.s_ra
    l.s_rlate
    (String.concat
       "; "
       (List.map
          (fun (t, lev, a0, b, inn) ->
             Printf.sprintf
               "%s L=%s A=%s b=%s%s"
               t
               lev
               a0
               b
               (match inn with
                | Some (m, f, k) -> Printf.sprintf " dM=%s dF=%s dK=%s" m f k
                | None -> ""))
          l.s_funds))
;;

let run_f3 n =
  for i = 0 to n - 1 do
    let s = !seed + i in
    let st = Random.State.make [| 0xf3; s |] in
    let c = gen_f3 st in
    match f3_diff c with
    | [] -> ()
    | d ->
      let small =
        { c with legs = shrink (fun legs -> f3_diff { c with legs } <> []) c.legs }
      in
      report
        "f3"
        s
        (List.map show_sleg small.legs
         @ (match small.selection with
            | None -> [ "no selection" ]
            | Some (sel, frozen, cs, _) ->
              [ Printf.sprintf
                  "selector %S frozen %b comparisons %s"
                  sel
                  frozen
                  (String.concat ", " (List.map (fun (a, b) -> a ^ ">" ^ b) cs))
              ])
         @ f3_diff small
         @ ("(full case:)" :: d))
  done;
  Printf.printf "f3: %d certificates through F3_stress\n" n
;;

let () =
  Arg.parse
    [ "--cases", Arg.Set_int cases, "N  case multiplier (default 1)"
    ; "--seed", Arg.Set_int seed, "S  first seed (default 1)"
    ; ( "--only"
      , Arg.Set_string only
      , "NAME  detector|replay|admit|support|session|quotes|f3" )
    ; "--heavy", Arg.Set heavy, " larger counts and full-session grids every case"
    ; "--self-test", Arg.Set self_test, " check each oracle boundary mutant is caught"
    ]
    (fun _ -> ())
    "oracle_diff";
  let k = !cases * if !heavy then 20 else 1 in
  if !self_test
  then (
    quiet := true;
    let survived =
      List.filter
        (fun (mutant, f, n) ->
           Oracle.mutant := mutant;
           let killed =
             try
               f (n * k);
               false
             with
             | Found -> true
           in
           Printf.printf
             "mutant %-10s %s\n"
             mutant
             (if killed then "caught" else "SURVIVED");
           not killed)
        [ "deadline", run_detector, 300
        ; "check_age", run_detector, 300
        ; "refill", run_detector, 300
        ; "cooldown", run_detector, 300
        ; "prior_age", run_detector, 300
        ; "warm", run_detector, 300
        ; "reset", run_detector, 300
        ; "binary_depth", run_detector, 600
        ; "shadow_label", run_replay, 120
        ; "shadow_cd", run_replay, 120
        ; "block", run_admit, 300
        ; "share", run_support, 300
        ; "j", run_support, 300
        ; "overlap", run_session, 5
        ; "tie", run_session, 5
        ; "shadow", run_session, 5
        ; "policy", run_session, 5
        ; "q_stale", run_quotes, 300
        ; "q_settle", run_quotes, 300
        ; "q_halt", run_quotes, 300
        ; "q_resume", run_quotes, 300
        ; "q_corr_time", run_quotes, 300
        ; "q_hidden", run_quotes, 300
        ; "q_size", run_quotes, 300
        ; "q_cross", run_quotes, 300
        ; "q_cost", run_quotes, 300
        ; "q_embargo", run_quotes, 300
        ; "f3_radius", run_f3, 1_000
        ; "f3_ra", run_f3, 1_000
        ; "f3_contra", run_f3, 1_000
        ; "f3_positions", run_f3, 1_000
        ]
    in
    Oracle.mutant := "";
    exit (if survived = [] then 0 else 1));
  let run name f n = if !only = "" || !only = name then f n in
  run "detector" run_detector (150 * k);
  run "replay" run_replay (40 * k);
  run "admit" run_admit (300 * k);
  run "support" run_support (300 * k);
  run "session" run_session (3 * k);
  run "quotes" run_quotes (300 * k);
  run "f3" run_f3 (1_000 * k);
  Hashtbl.fold (fun k v acc -> (k, v) :: acc) tally []
  |> List.sort compare
  |> List.iter (fun (k, v) -> Printf.printf "coverage %-28s %d\n" k v);
  let names = List.sort_uniq compare !mismatches in
  Printf.printf
    "oracle_diff: %d mismatch(es)%s\n"
    (List.length !mismatches)
    (if names = [] then "" else " in " ^ String.concat ", " names);
  exit (if !mismatches = [] then 0 else 1)
;;

(* Synthetic checks for Ibit_replay: H-1 detector controls through the archive parsers,
   first-check finality, UTC reset and flush, the shadow replenishment label, streaming
   against batch, chunk and file-order invariance, causal prefix invariance and a seeded
   differential of the trace against Hl_flow_shock. Every line and value is invented. *)

open Ibit_replay
module H = Hl_flow_shock

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let day_ms = 86_400_000
let date y m d = H.days_of_civil y m d
let at dt h m s = (dt * day_ms) + (((((h * 60) + m) * 60) + s) * 1000)
let fast_day = date 2026 6 10
let fast_next = date 2026 6 11
let slow_day = date 2026 7 15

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

let file_of kind e = { kind; date = e / day_ms; hour = e mod day_ms / 3_600_000 }

(* ---- Lines ---- *)

let levels l =
  String.concat
    ","
    (List.map
       (fun (px, sz) -> Printf.sprintf {|{"px":"%.4f","sz":"%.6f","n":1}|} px sz)
       l)
;;

let book_line ~e ~k bids asks =
  ( file_of Books e
  , Printf.sprintf
      {|{"time":"%s","ver_num":1,"raw":{"channel":"l2Book","data":{"coin":"BTC","time":%d,"levels":[[%s],[%s]]}}}|}
      (iso k)
      e
      (levels bids)
      (levels asks) )
;;

let ladder ?(n = 5) px0 step sz =
  List.init n (fun i -> px0 +. (float_of_int i *. step), sz)
;;

(* Bids below 100,000, asks above, each level at the given size. *)
let book ?(n = 5) ~e ~k ~bid ~ask () =
  book_line ~e ~k (ladder ~n 99_999. (-1.) bid) (ladder ~n 100_001. 1. ask)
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

(* One fills-by-block line: each taker fill with its resting leg. *)
let fills ~k ~e fs =
  let evs =
    List.concat_map
      (fun (side, sz, tid, px) ->
         let other = if side = "B" then "A" else "B" in
         [ fill_ev ~side ~crossed:true ~t:e ~tid ~px ~sz
         ; fill_ev ~side:other ~crossed:false ~t:e ~tid ~px ~sz
         ])
      fs
  in
  ( file_of Fills e
  , Printf.sprintf
      {|{"local_time":"%s","block_time":"%s","block_number":1,"events":[%s]}|}
      (iso k)
      (iso e)
      (String.concat "," evs) )
;;

let tid_counter = ref 1_000

let next_tid () =
  incr tid_counter;
  !tid_counter
;;

(* $3.2M of aggressive flow in one block known at [u]. *)
let burst ?(side = "B") ?(sz = 32.) u =
  fills ~k:u ~e:(u - 30) [ side, sz, next_tid (), 100_000. ]
;;

type check_kind =
  | Depleted
  | Refill
  | Misalign
  | Stale

(* A buy (or sell) episode triggered at [u]: a warm-up book, a fresh prior known at u-61 s
   (aged 5 s at u-60 s) with thin opposing depth, the burst, a valid book at u+5 s and a
   check known at u+11 s whose exchange time is u+10.5 s. *)
let episode
      ?(sign = 1)
      ?(chk = Depleted)
      ?(chk_e = 10_500)
      ?(chk_k = 11_000)
      ?(stale_age = 7_000)
      ?(prior_e = -65_000)
      u
  =
  let side = if sign > 0 then "B" else "A" in
  let opp_thin, same = 0.3, 1. in
  let mk ~e ~k ~opp ~same =
    if sign > 0
    then book ~e ~k ~bid:same ~ask:opp ()
    else book ~e ~k ~bid:opp ~ask:same ()
  in
  let check =
    match chk with
    | Depleted -> mk ~e:(u + chk_e) ~k:(u + chk_k) ~opp:0.1 ~same:1.
    | Refill -> mk ~e:(u + chk_e) ~k:(u + chk_k) ~opp:0.3 ~same:1.
    | Misalign -> mk ~e:(u + chk_e) ~k:(u + chk_k) ~opp:0.1 ~same:0.12
    | Stale -> mk ~e:(u + chk_k - stale_age) ~k:(u + chk_k) ~opp:0.1 ~same:1.
  in
  [ mk ~e:(u - 120_000) ~k:(u - 119_950) ~opp:1. ~same
  ; mk ~e:(u + prior_e) ~k:(u - 61_000) ~opp:opp_thin ~same
  ; burst ~side u
  ; mk ~e:(u + 4_900) ~k:(u + 5_000) ~opp:0.2 ~same
  ; check
  ]
;;

(* Lines grouped by file, files in first-seen order, lines in list order. *)
let by_file items =
  let order = ref [] in
  let tbl = Hashtbl.create 8 in
  List.iter
    (fun (f, l) ->
       match Hashtbl.find_opt tbl f with
       | Some r -> r := l :: !r
       | None ->
         order := f :: !order;
         Hashtbl.replace tbl f (ref [ l ]))
    items;
  List.rev_map (fun f -> f, List.rev !(Hashtbl.find tbl f)) !order
;;

let get = function
  | Ok x -> x
  | Error e -> failwith (error_name e)
;;

let run_batch ?reuse ?config items = get (batch ?reuse ?config (by_file items))

(* Streaming: hours ascending; within an hour, files in [order] and lines either file by
   file or interleaved one line at a time. *)
let run_stream ?(order = Fun.id) ?(interleave = false) ?reuse ?config items =
  let t = create ?reuse ?config () in
  let files = by_file items in
  let hours =
    List.sort_uniq compare (List.map (fun ((f : file), _) -> f.date, f.hour) files)
  in
  List.iter
    (fun h ->
       let these =
         order (List.filter (fun ((f : file), _) -> (f.date, f.hour) = h) files)
       in
       let pushes =
         if not interleave
         then List.concat_map (fun (f, ls) -> List.map (fun l -> f, l) ls) these
         else (
           let rec weave acc = function
             | [] -> List.rev acc
             | qs ->
               let heads =
                 List.filter_map
                   (fun (f, ls) ->
                      match ls with
                      | [] -> None
                      | l :: _ -> Some (f, l))
                   qs
               in
               let rests =
                 List.filter_map
                   (fun (f, ls) ->
                      match ls with
                      | [] | [ _ ] -> None
                      | _ :: tl -> Some (f, tl))
                   qs
               in
               weave (List.rev_append heads acc) rests
           in
           weave [] these)
       in
       List.iter (fun (f, l) -> ignore (get (push t f l))) pushes)
    hours;
  get (finish t)
;;

let triggers r = List.concat_map (fun (d : day) -> d.registered) r.days
let shadow r = List.concat_map (fun (d : day) -> d.shadow) r.days
let outcomes ts = List.map (fun t -> t.outcome) ts
let valid r = r.validity = Ok ()
let n_signals r = List.length r.signals

(* ---- Positive, reversal and equal-time cancellation controls ---- *)

let u_slow = at slow_day 14 30 0 (* 10:30 ET *)

let () =
  let r = run_batch (episode u_slow) in
  check "positive: replay valid, trace agrees with the detector" (valid r);
  check "positive: one S signal" (n_signals r = 1);
  let s = List.hd r.signals in
  check
    "positive: decision is the check's known time, trigger the burst's"
    (s.shock.decision_ms = u_slow + 11_000
     && s.shock.trigger_ms = u_slow
     && s.shock.sign = 1);
  check
    "positive: one Up confirmation"
    (confirmations r
     = [ { Ibit_admit.cid = 0; decision_ms = u_slow + 11_000; sign = Up } ]);
  let ct = check_times s in
  check
    "positive: check times carry both books' exchange times and the u+5 s book"
    (ct.u = u_slow
     && ct.d = u_slow + 11_000
     && ct.e_b0 = u_slow - 65_000
     && ct.e_b1 = u_slow + 10_500
     && ct.intermediate_known = [ u_slow + 5_000 ]);
  check "positive: J holds" (Ibit_support.strict_j ct);
  let uni = Result.get_ok (Ibit_admit.universe [ slow_day ]) in
  let adm = Result.get_ok (Ibit_admit.admit uni (confirmations r)) in
  check "positive: admitted in the AM block" (List.length adm.admitted = 1);
  let m = slow_measurement r adm in
  check
    "positive: slow measurement 1 trigger, 1 timely, 1 admitted, 1 J"
    (m = { accepted_triggers = 1; timely_fresh = 1; admitted = 1; admitted_j = 1 })
;;

let () =
  let r = run_batch (episode ~sign:(-1) u_slow) in
  check
    "reversal: inverted aggressors and depth give a sell shock"
    (n_signals r = 1 && (List.hd r.signals).shock.sign = -1);
  let uni = Result.get_ok (Ibit_admit.universe [ slow_day ]) in
  let adm = Result.get_ok (Ibit_admit.admit uni (confirmations r)) in
  check
    "reversal: never admitted (IBIT long/flat)"
    (adm.admitted = [] && List.map snd adm.refused = [ Ibit_admit.Not_buy ])
;;

let cancel_items u =
  List.filteri (fun i _ -> i <> 2) (episode u)
  @ [ fills ~k:u ~e:(u - 30) [ "B", 32., next_tid (), 100_000. ]
    ; fills ~k:u ~e:(u - 25) [ "A", 32., next_tid (), 100_000. ]
    ]
;;

let () =
  let r = run_batch (cancel_items u_slow) in
  check
    "equal-time cancellation: no trigger"
    (valid r && triggers r = [] && n_signals r = 0);
  let swapped =
    match List.rev (cancel_items u_slow) with
    | a :: b :: rest -> List.rev (b :: a :: rest)
    | l -> l
  in
  check
    "equal-time cancellation: line order irrelevant"
    (triggers (run_batch swapped) = [])
;;

(* ---- One flow evaluation per trade-bearing known-time group ---- *)

let () =
  let u = u_slow in
  let base = List.filteri (fun i _ -> i <> 2) (episode u) in
  let halves =
    base
    @ [ fills ~k:u ~e:(u - 40) [ "B", 16., next_tid (), 100_000. ]
      ; fills ~k:u ~e:(u - 30) [ "B", 16., next_tid (), 100_000. ]
      ]
  in
  let r = run_batch halves in
  check
    "one evaluation: two $1.6M blocks known together trigger once"
    (List.length (triggers r) = 1
     && n_signals r = 1
     && (List.hd r.days).dtally.candidates = 1);
  let net_below =
    base
    @ [ fills ~k:u ~e:(u - 40) [ "B", 32., next_tid (), 100_000. ]
      ; fills ~k:u ~e:(u - 30) [ "A", 5., next_tid (), 100_000. ]
      ]
  in
  check
    "one evaluation: $3.2M buy netted with $0.5M sell in its group does not trigger"
    (triggers (run_batch net_below) = [])
;;

(* ---- One pending trigger; the first valid check is final ---- *)

let () =
  let u = u_slow in
  let r = run_batch (episode u @ [ burst (u + 3_000); burst (u + 6_000) ]) in
  check
    "one pending: further bursts while pending raise no candidate"
    (List.length (triggers r) = 1 && (List.hd r.days).dtally.candidates = 1)
;;

let late_depleted u = book ~e:(u + 12_500) ~k:(u + 13_000) ~bid:1. ~ask:0.1 ()

let first_check_case name chk expect =
  let r = run_batch (episode ~chk u_slow @ [ late_depleted u_slow ]) in
  check
    (Printf.sprintf "first check final: %s check then a depleted book, no shock" name)
    (valid r && n_signals r = 0 && outcomes (triggers r) = [ expect ])
;;

let () =
  first_check_case "stale" Stale Stale_check;
  first_check_case "refilled" Refill Refilled;
  first_check_case "misaligned" Misalign Misaligned;
  (* A book with four levels is not a check: the next valid book is. *)
  let u = u_slow in
  let items =
    List.filteri (fun i _ -> i <> 4) (episode u)
    @ [ book ~n:4 ~e:(u + 10_500) ~k:(u + 11_000) ~bid:1. ~ask:0.1 (); late_depleted u ]
  in
  let r = run_batch items in
  check
    "first check final: a four-level book is skipped, the next valid book confirms"
    (n_signals r = 1 && (List.hd r.signals).shock.decision_ms = u + 13_000)
;;

let () =
  let u = u_slow in
  let window chk_k =
    run_batch
      (episode ~chk_e:(chk_k - 500) ~chk_k u
       @ [ book ~e:(u + 30_000) ~k:(u + 30_100) ~bid:1. ~ask:1. () ])
  in
  check "window: check known at u+10 s confirms" (n_signals (window 10_000) = 1);
  check "window: check known at u+16 s confirms" (n_signals (window 16_000) = 1);
  check
    "window: check known at u+16.001 s expires the trigger"
    (let r = window 16_001 in
     n_signals r = 0 && outcomes (triggers r) = [ Expired ]);
  check
    "window: check known at u+9.999 s is not a check"
    (let r = window 9_999 in
     n_signals r = 0)
;;

(* Book age limits are inclusive: aged exactly 6 s is fresh, 6.001 s is stale. *)
let () =
  let u = u_slow in
  let tail = [ book ~e:(u + 30_000) ~k:(u + 30_100) ~bid:1. ~ask:1. () ] in
  let prior e = run_batch (episode ~prior_e:e u @ tail) in
  check "age: prior aged exactly 6 s at u-60 s is fresh" (n_signals (prior (-66_000)) = 1);
  check
    "age: prior aged 6.001 s at u-60 s is stale"
    (let r = prior (-66_001) in
     n_signals r = 0 && triggers r = []);
  let chk a = run_batch (episode ~chk:Stale ~stale_age:a u @ tail) in
  check
    "age: check aged exactly 6 s is fresh"
    (let r = chk 6_000 in
     n_signals r = 1 && outcomes (triggers r) = [ Event S ]);
  check
    "age: check aged 6.001 s is stale"
    (let r = chk 6_001 in
     n_signals r = 0 && outcomes (triggers r) = [ Stale_check ])
;;

(* PR 19's cross-day guard: a prior or check book whose event time is before midnight
   never confirms a trigger after it, even when the book is known after midnight. *)
let () =
  let m = at (fast_day + 1) 0 0 0 in
  let u = m + 61_500 in
  let tail = [ book ~e:(u + 30_000) ~k:(u + 30_100) ~bid:1. ~ask:1. () ] in
  let run ?chk ?stale_age prior_e =
    run_batch (episode ?chk ?stale_age ~prior_e u @ tail)
  in
  let next r = List.find (fun (d : day) -> d.date = fast_day + 1) r.days in
  let same = run (-61_400) in
  check
    "cross day: same-day prior and check confirm just after midnight"
    (valid same && n_signals same = 1);
  let p = run (-62_500) in
  check
    "cross day: prior from before midnight, known after, gives no trigger"
    (valid p
     && n_signals p = 0
     && triggers p = []
     && (next p).dtally.cross_day_prior = 1
     && (next p).registered_tally.cross_day_prior = 1);
  let c = run ~chk:Stale ~stale_age:73_000 (-61_400) in
  check
    "cross day: check book from before midnight ends the trigger, not as stale"
    (valid c
     && n_signals c = 0
     && outcomes (triggers c) = [ Cross_day_check ]
     && (next c).dtally.cross_day_check = 1
     && (expiries Registered c).cross_day_check = 1)
;;

(* PR 43: a fills block filed just before midnight and retransmitted in the next date's
   hour-0 file (same event time and tids) is one trade, not two. *)
let () =
  let m = at (fast_day + 1) 0 0 0 in
  let tid = next_tid () in
  let first = fills ~k:(m - 300) ~e:(m - 900) [ "B", 1., tid, 100_000. ] in
  let retx =
    ( { kind = Fills; date = fast_day + 1; hour = 0 }
    , snd (fills ~k:(m + 400) ~e:(m - 900) [ "B", 1., tid, 100_000. ]) )
  in
  let warm = book ~e:(m - 5_000) ~k:(m - 4_000) ~bid:1. ~ask:1. () in
  let trades r = List.fold_left (fun a (d : day) -> a + d.dtally.trades) 0 r.days in
  let one = run_batch [ warm; first ] in
  let both = run_batch [ warm; first; retx ] in
  check
    "midnight retransmission: counted once, as with the first copy alone"
    (valid both && trades both = trades one && trades one = 1 && both.tally.dup_tid = 1);
  check
    "midnight retransmission: streaming equals batch"
    (run_stream [ warm; first; retx ] = both)
;;

(* PR 19's print rules: the window flow is an exact sum, so offsetting $1e22 prints in the
   burst's own block cancel and leave exactly $3.2M; a print whose value overflows is
   refused (zero or negative prices are already rejected by the parser as malformed). *)
let () =
  let u = u_slow in
  let huge =
    fills
      ~k:u
      ~e:(u - 30)
      [ "B", 1e17, next_tid (), 100_000.
      ; "B", 32., next_tid (), 100_000.
      ; "A", 1e17, next_tid (), 100_000.
      ]
  in
  let items = List.mapi (fun i x -> if i = 2 then huge else x) (episode u) in
  let r = run_batch items in
  check
    "exact flow: offsetting $1e22 prints cancel, the shock's flow is exactly $3.2M"
    (valid r
     && n_signals r = 1
     && Float.equal (List.hd r.signals).shock.H.signed_usd 3_200_000.);
  let bad = fills ~k:(u + 20_000) ~e:(u + 19_970) [ "B", 1e200, next_tid (), 1e200 ] in
  let r = run_batch (episode u @ [ bad ]) in
  let bt = List.fold_left (fun a (d : day) -> a + d.dtally.bad_trade) 0 r.days in
  let tt =
    List.fold_left (fun a (d : day) -> a + d.registered_tally.bad_trade) 0 r.days
  in
  check
    "bad print: an overflowing fill is refused by the detector and the trace alike"
    (valid r && n_signals r = 1 && bt = 1 && tt = 1)
;;

(* ---- UTC midnight reset and final flush ---- *)

let () =
  let u = at fast_day 23 59 50 in
  let items =
    List.filteri (fun i _ -> i <> 4) (episode u)
    @ [ (* first records of the next day: not warm 35 s later *)
        book ~e:(at fast_next 0 0 5) ~k:(at fast_next 0 0 5 + 50) ~bid:1. ~ask:0.3 ()
      ; burst (at fast_next 0 0 40)
      ]
  in
  let r = run_batch items in
  check
    "reset: a trigger pending at midnight ends as a day reset, deadline not passed"
    (outcomes (triggers r) = [ Day_reset { deadline_passed = false } ]);
  check
    "reset: two UTC days"
    (List.map (fun (d : day) -> d.date) r.days = [ fast_day; fast_next ]);
  check
    "reset: no warm-up 35 s after the day's first record"
    ((List.nth r.days 1).dtally.candidates = 0);
  check
    "reset: counted in expiries"
    (let e = expiries Registered r in
     e.day_reset_open = 1 && e.day_reset_closed = 0 && e.expired = 0)
;;

let () =
  let u = at fast_day 23 0 0 in
  let r = run_batch (List.filteri (fun i _ -> i <> 4) (episode u)) in
  check
    "reset: pending with nothing after its deadline ends at the reset, deadline passed"
    (outcomes (triggers r) = [ Day_reset { deadline_passed = true } ]
     && (List.hd r.days).dtally.no_check_book = 0)
;;

let () =
  (* The check is the last record of the input: only the final flush evaluates it. *)
  let r = run_stream (episode u_slow) in
  check "flush: a check in the final group confirms" (n_signals r = 1)
;;

let () =
  (* A book filed under 23:00 but received after midnight belongs to the next day. *)
  let e = at fast_day 23 59 59 + 500 in
  let r = run_batch [ book ~e ~k:(e + 900) ~bid:1. ~ask:1. () ] in
  check
    "cross-midnight: known on the next UTC date, replayed there"
    (r.cross_midnight = 1 && List.map (fun (d : day) -> d.date) r.days = [ fast_next ])
;;

(* ---- Shadow replenishment detector ---- *)

(* Exact depths: asks 99,998..100,002 at size 1 are $500,000; at 79,998..80,002 they are
   $400,000, exactly 0.80 of it in floating point; 79,997..80,001 is $399,995. *)
let shadow_episode ?(sz = 1.) ?(btc = 85.) u ask0 =
  let prior =
    book_line
      ~e:(u - 65_000)
      ~k:(u - 61_000)
      (ladder 99_997. (-1.) 10.)
      (ladder 99_998. 1. sz)
  in
  let chk =
    book_line
      ~e:(u + 10_500)
      ~k:(u + 11_000)
      (ladder (ask0 -. 1.) (-1.) 10.)
      (ladder ask0 1. sz)
  in
  [ book ~e:(u - 120_000) ~k:(u - 119_950) ~bid:1. ~ask:1. ()
  ; prior
  ; fills ~k:u ~e:(u - 30) [ "B", btc, next_tid (), 100_000. ]
  ; chk
  ]
;;

let () =
  check
    "exactness: 0.80 x 500,000 is 400,000 in floating point"
    (0.80 *. 500_000. = 400_000.);
  let u = at slow_day 18 0 0 in
  let r = run_batch (shadow_episode u 79_998.) in
  check
    "shadow: ratio exactly 0.80 is R; registered calls it refilled"
    (valid r
     && outcomes (shadow r) = [ Event R ]
     && outcomes (triggers r) = [ Refilled ]
     && n_signals r = 0);
  check
    "shadow: R is dated at its own check, not the trigger"
    (match shadow_events r with
     | [ (_, R, t) ] -> (Option.get t.check).d = u + 11_000 && t.u = u
     | _ -> false);
  let r = run_batch (shadow_episode u 79_997.) in
  check
    "shadow: just below 0.80 is S in both"
    (outcomes (shadow r) = [ Event S ] && n_signals r = 1)
;;

(* Decimal 0.80 that float sums put a hair below the bound: at size 2.3 the prior's asks
   are $1,150,000 and the check's $920,000 in decimals, but the check sums to
   919,999.99999999988 < 0.80 x 1,150,000. PR 19 decides on the decimals (exactly 4/5),
   so both traces call it refilled, and R in the shadow. One price tick lower ($0.0001 on
   every level, $919,999.99885) is strictly below 4/5: depleted, S. *)
let () =
  let fold a =
    List.fold_left (fun acc (px, sz) -> acc +. (px *. sz)) 0. (ladder a 1. 2.3)
  in
  check
    "exactness: at size 2.3 the decimal 0.80 check sums below 0.80 x prior"
    (fold 79_998. < 0.80 *. fold 99_998.);
  let u = at slow_day 18 0 0 in
  let r = run_batch (shadow_episode ~sz:2.3 ~btc:200. u 79_998.) in
  check
    "shadow: decimal exactly 0.80 is refilled and R, detector agrees"
    (valid r
     && outcomes (triggers r) = [ Refilled ]
     && outcomes (shadow r) = [ Event R ]
     && n_signals r = 0);
  let r = run_batch (shadow_episode ~sz:2.3 ~btc:200. u 79_997.9999) in
  check
    "shadow: one tick below decimal 0.80 is depleted, S in both, detector agrees"
    (valid r
     && outcomes (triggers r) = [ Event S ]
     && outcomes (shadow r) = [ Event S ]
     && n_signals r = 1)
;;

let () =
  let u = at slow_day 18 0 0 in
  let second gap =
    let u2 = u + 11_000 + gap in
    List.filteri (fun i _ -> i <> 0) (shadow_episode u2 79_997.)
  in
  let r = run_batch (shadow_episode u 79_997. @ second 90_000) in
  check
    "shadow: a second episode 90 s after the check fires in the shadow, not past the 15 \
     min cooldown"
    (List.length (shadow_events r) = 2 && n_signals r = 1);
  let r = run_batch (shadow_episode u 79_997. @ second 30_000) in
  check
    "shadow: within its 60 s cooldown the shadow stays quiet"
    (List.length (shadow_events r) = 1)
;;

(* ---- Measurement: a check fresh at u+10 s but aged 6 s fails J ---- *)

let () =
  let r = run_batch (episode ~chk_e:4_000 ~chk_k:10_000 u_slow) in
  let s = List.hd r.signals in
  let ct = check_times s in
  check
    "J: check known at u+10 s aged 6 s is fresh"
    (timely_fresh h1_config s.trace && s.trace.check <> None);
  check "J: it fails J" (not (Ibit_support.strict_j ct));
  let uni = Result.get_ok (Ibit_admit.universe [ slow_day ]) in
  let adm = Result.get_ok (Ibit_admit.admit uni (confirmations r)) in
  check
    "J: slow measurement counts it admitted, not J"
    ((slow_measurement r adm).admitted_j = 0)
;;

(* ---- Validity issues and input errors ---- *)

let () =
  let u = u_slow in
  let tid = next_tid () in
  let base = List.filteri (fun i _ -> i <> 2) (episode u) in
  let r =
    run_batch
      (base
       @ [ fills ~k:u ~e:(u - 30) [ "B", 32., tid, 100_000. ]
         ; fills ~k:(u + 1) ~e:(u - 30) [ "B", 32., tid, 100_001. ]
         ])
  in
  check
    "conflict: same identity, different price: replay invalid and no shock"
    (n_signals r = 0
     &&
     match r.validity with
     | Error [ Conflicts (_ :: _) ] -> true
     | _ -> false)
;;

let () =
  let r = run_batch ((file_of Books u_slow, "{not json") :: episode u_slow) in
  check
    "malformed: counted, replay invalid, detector still runs"
    (r.validity = Error [ Malformed_lines 1 ] && n_signals r = 1)
;;

let () =
  let f = file_of Books u_slow in
  let early = book ~e:(u_slow - 3_600_000) ~k:(u_slow - 3_600_000) ~bid:1. ~ask:1. () in
  check
    "boundary: a record known before its file's hour is an error"
    (match batch [ f, [ snd early ] ] with
     | Error (Boundary { file; line = 0; _ }) -> file = f
     | _ -> false);
  let t = create () in
  let later = { f with hour = f.hour + 1 } in
  ignore
    (push
       t
       later
       (snd (book ~e:(u_slow + 3_600_000) ~k:(u_slow + 3_600_000) ~bid:1. ~ask:1. ())));
  ignore (push t f "x");
  check
    "streaming: returning to a closed hour is an error, and it sticks"
    (push t f "x" = Error (Hour_regressed f) && Result.is_error (finish t));
  check
    "files: the protected window and dates before the archive are refused"
    (Result.is_error (batch [ { kind = Fills; date = date 2026 11 1; hour = 0 }, [] ])
     && Result.is_error (batch [ { kind = Fills; date = date 2026 4 2; hour = 0 }, [] ])
     && Result.is_error (batch [ { kind = Fills; date = slow_day; hour = 24 }, [] ]));
  check
    "files: a duplicate file is refused in batch"
    (batch [ f, []; f, [] ] = Error (Duplicate_file f));
  let t = create () in
  ignore (finish t);
  check "streaming: input after finish is an error" (push t f "x" = Error Finished)
;;

(* ---- Streaming against batch, chunks, file order, causal prefixes ---- *)

let fixture =
  episode (at fast_day 14 30 0)
  @ episode ~chk:Refill (at fast_day 16 0 0)
  @ episode ~chk:Stale (at fast_day 17 0 0)
  @ episode ~sign:(-1) (at fast_day 19 0 0)
  @ List.filteri (fun i _ -> i <> 4) (episode (at fast_day 23 59 50))
  @ [ book
        ~e:(at fast_day 23 59 59 + 500)
        ~k:(at fast_next 0 0 0 + 400)
        ~bid:1.
        ~ask:1.
        ()
    ]
  @ episode (at fast_next 15 0 0)
  @ episode u_slow
  @ shadow_episode (at slow_day 18 0 0) 79_998.
;;

(* PR 19's detector resets itself at the first group known on a new UTC day. One such
   detector over every record, across days, gives what the replay's fresh detector per
   UTC day gives: the same shocks, triggers and expiries, with one reset per new day. The
   replay's ingest dedup and the detector's own (current and previous UTC date) both
   count a retransmission filed across midnight once. *)
let () =
  let records items =
    List.concat_map
      (fun (_, line) ->
         match H.parse_line ~coin:"BTC" line with
         | Ok rs -> rs
         | Error _ -> [])
      items
  in
  let one_detector items =
    let d = H.detector h1_config in
    List.iter (fun r -> ignore (H.step d r)) (H.order_by_known ~lag_ms:0 (records items));
    let last = H.finish d in
    d, last
  in
  let same_as_replay name items =
    let r = run_batch items in
    let shocks, t = H.detect h1_config (records items) in
    let per_day = List.concat_map (fun (d : day) -> d.shocks) r.days in
    let sum f = List.fold_left (fun a (d : day) -> a + f d.dtally) 0 r.days in
    let d, _ = one_detector items in
    check
      (name ^ ": one self-resetting detector equals the replay's fresh detector per day")
      (valid r
       && shocks = per_day
       && List.length (H.traces d) = List.length (triggers r)
       && t.day_resets = List.length r.days - 1
       && sum (fun t -> t.day_resets) = 0
       && t.candidates = sum (fun t -> t.candidates)
       && t.refilled = sum (fun t -> t.refilled)
       && t.not_aligned = sum (fun t -> t.not_aligned)
       && t.no_check_book = sum (fun t -> t.no_check_book)
       && t.pending_at_end = sum (fun t -> t.pending_at_end)
       && t.cross_day_prior = sum (fun t -> t.cross_day_prior)
       && t.cross_day_check = sum (fun t -> t.cross_day_check)
       && t.shocks = sum (fun t -> t.shocks))
  in
  same_as_replay "self reset, fixture" fixture;
  let u = at fast_day 23 59 50 in
  same_as_replay
    "self reset, pending at midnight"
    (List.filteri (fun i _ -> i <> 4) (episode u)
     @ [ book ~e:(at fast_next 0 0 5) ~k:(at fast_next 0 0 5 + 50) ~bid:1. ~ask:0.3 ()
       ; burst (at fast_next 0 0 40)
       ]);
  let m = at (fast_day + 1) 0 0 0 in
  let tid = next_tid () in
  let retx =
    [ book ~e:(m - 5_000) ~k:(m - 4_000) ~bid:1. ~ask:1. ()
    ; fills ~k:(m - 300) ~e:(m - 900) [ "B", 1., tid, 100_000. ]
    ; ( { kind = Fills; date = fast_day + 1; hour = 0 }
      , snd (fills ~k:(m + 400) ~e:(m - 900) [ "B", 1., tid, 100_000. ]) )
    ]
  in
  let r = run_batch retx in
  let d, _ = one_detector retx in
  check
    "self reset: a retransmission across midnight is one trade in both"
    (r.tally.dup_tid = 1 && (H.dtally d).dup_tid = 1 && (H.dtally d).day_resets = 1)
;;

(* Everything but the buffer high-water mark, which is the point of streaming. *)
let same a b = { a with max_buffered = 0 } = { b with max_buffered = 0 }

let () =
  let b = run_batch fixture in
  check
    "fixture: valid, several days, signals and resets"
    (valid b && List.length b.days = 3 && n_signals b = 4);
  let s = run_stream fixture in
  check "streaming equals batch" (same s b);
  check "streaming holds fewer records than batch" (s.max_buffered < b.max_buffered);
  check
    "chunking: interleaved line-by-line pushes equal batch"
    (same (run_stream ~interleave:true fixture) b);
  check
    "file order: reversed within each hour equals batch"
    (same (run_stream ~order:List.rev ~interleave:true fixture) b);
  check
    "file order: batch input reversed equals batch"
    (same (run_batch (List.rev fixture)) b);
  let rev_files = List.rev (by_file fixture) in
  check "file order: batch file list reversed" (same (get (batch rev_files)) b)
;;

(* Mutating records known strictly after [cut] cannot change any signal decided, or any
   trigger resolved, at or before [cut]. *)
let () =
  let b = run_batch fixture in
  let cut = (List.nth b.signals 1).shock.decision_ms in
  let known_after (_, line) =
    (* every fixture line names its receipt first: recover it through the parser *)
    match H.parse_line ~coin:"BTC" line with
    | Ok (r :: _) -> Option.get (H.known_ms ~lag_ms:0 r) > cut
    | _ -> false
  in
  let mutated =
    List.filter (fun x -> not (known_after x)) fixture
    @ [ burst ~side:"A" (cut + 1); book ~e:(cut + 2) ~k:(cut + 2) ~bid:0.01 ~ask:9. () ]
    @ episode (cut + 600_000)
  in
  let m = run_batch mutated in
  let early r = List.filter (fun s -> s.shock.decision_ms <= cut) r.signals in
  let resolved r =
    List.filter
      (fun t ->
         match t.check with
         | Some c -> c.d <= cut
         | None -> false)
      (triggers r)
  in
  check
    "future mutation: earlier signals unchanged"
    (early m = early b && List.length (early b) = 2);
  check "future mutation: earlier resolved triggers unchanged" (resolved m = resolved b);
  let conf r =
    List.filter
      (fun (c : Ibit_admit.confirmation) -> c.decision_ms <= cut)
      (confirmations r)
  in
  check "future mutation: earlier confirmations unchanged" (conf m = conf b)
;;

(* ---- Seeded differential: the registered trace against Hl_flow_shock ----

   Random books (thin and deep, some invalid, some received late) and bursts of random
   sign over six hours; every day the trace must reproduce the detector exactly, or the
   report carries Detector_mismatch. *)

let random_day seed dt =
  let st = Random.State.make [| seed |] in
  let items = ref [] in
  let add x = items := x :: !items in
  let t = ref (at dt 0 0 1) in
  let stop = at dt 6 0 0 in
  while !t < stop do
    let e = !t in
    let delay =
      if Random.State.int st 10 = 0
      then 6_000 + Random.State.int st 3_000
      else Random.State.int st 1_500
    in
    (match Random.State.int st 12 with
     | 0 ->
       let n = if Random.State.bool st then 4 else 5 in
       add (book ~n ~e ~k:(e + delay) ~bid:1. ~ask:1. ())
     | 1 | 2 | 3 ->
       let thin = 0.05 +. Random.State.float st 0.4 in
       let thick = 0.1 +. Random.State.float st 2. in
       let bid, ask = if Random.State.bool st then thick, thin else thin, thick in
       add (book ~e ~k:(e + delay) ~bid ~ask ())
     | 4 | 5 ->
       let n = 1 + Random.State.int st 4 in
       let side = if Random.State.int st 3 = 0 then "A" else "B" in
       let fs =
         List.init n (fun _ ->
           let s =
             if Random.State.int st 5 = 0 then if side = "A" then "B" else "A" else side
           in
           s, 2. +. Random.State.float st 20., next_tid (), 100_000.)
       in
       add (fills ~k:(e + Random.State.int st 800) ~e fs)
     | _ ->
       add
         (book
            ~e
            ~k:(e + delay)
            ~bid:(0.1 +. Random.State.float st 1.5)
            ~ask:(0.1 +. Random.State.float st 1.5)
            ()));
    t := !t + 500 + Random.State.int st 4_000
  done;
  List.rev !items
;;

let () =
  let all = ref [] in
  List.iter
    (fun seed ->
       let items = random_day seed (if seed mod 2 = 0 then fast_day else slow_day) in
       let r = run_stream items in
       check
         (Printf.sprintf "differential seed %d: trace agrees with the detector" seed)
         (valid r);
       check
         (Printf.sprintf "differential seed %d: streaming equals batch" seed)
         (same r (run_batch items));
       all := triggers r @ shadow r @ !all)
    [ 1; 2; 3; 4 ];
  let has p = List.exists (fun t -> p t.outcome) !all in
  check
    "differential: every check outcome is exercised"
    (has (( = ) (Event S))
     && has (( = ) (Event R))
     && has (( = ) Refilled)
     && has (( = ) Misaligned)
     && has (( = ) Stale_check)
     && has (( = ) Expired));
  Printf.printf "differential triggers: %d\n" (List.length !all)
;;

let () =
  if !failures > 0
  then (
    Printf.printf "%d FAILED\n" !failures;
    exit 1)
  else print_endline "all ibit_replay checks passed"
;;

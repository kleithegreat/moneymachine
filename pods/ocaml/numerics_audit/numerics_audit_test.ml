(* Wave 21D numerical edge cases, synthetic only. Each case states the
   behaviour the specification asks for. A case listed in [known_defects]
   currently fails and is expected to: the run fails if it starts passing, so
   whoever fixes the defect removes its id here and the case becomes an
   ordinary regression test. Any other failing case fails the run. *)

type outcome =
  | Pass
  | Fail of string

let holds cond msg = if cond then Pass else Fail msg

(* ---- Hyperliquid detector (PR 19, hl_flow_shock) -------------------------- *)

module H = Hl_flow_shock

(* Registered H-1 detector values. *)
let h1 =
  { H.window_ms = 60_000
  ; ratio_min = 16.
  ; min_usd = 3e6
  ; imbalance_min = 0.2
  ; refill_ms = 10_000
  ; refill_frac = 0.8
  ; stale_ms = 6_000
  ; cooldown_ms = 900_000
  ; lag_ms = 0
  }
;;

let lv lpx lsz = { H.lpx; lsz }

let book t bids asks =
  H.Book
    { bcoin = "BTC"
    ; bevent_ms = t
    ; breceipt_ms = Some t
    ; bids
    ; asks
    ; bsource = Archive_book
    }
;;

let buy t tid px sz =
  H.Trade
    { coin = "BTC"
    ; px
    ; sz
    ; aggressor = Buy
    ; event_ms = t
    ; receipt_ms = Some t
    ; tid
    ; tsource = Archive_fills
    }
;;

let deep_bids = Array.init 5 (fun i -> lv (999. -. float i) 100.)

(* Ask depth before and after; every size after is exactly 4/5 of the size
   before (9.720 -> 7.776 ...), so in decimal the replenishment ratio is
   exactly 0.80, which the directive assigns to R ("refilled"). *)
let asks_prior =
  [| lv 1018.53 9.720
   ; lv 1026.15 8.740
   ; lv 1041.45 6.365
   ; lv 1079.74 6.250
   ; lv 1091.42 0.110
  |]
;;

let asks_check =
  [| lv 1018.53 7.776
   ; lv 1026.15 6.992
   ; lv 1041.45 5.092
   ; lv 1079.74 5.000
   ; lv 1091.42 0.088
  |]
;;

let refill_exactly_080 () =
  (* $3,000,000 buy flow at 60 s against ~$34.9k prior ask depth (ratio ~86),
     confirmation book 10 s later with deep bids (imbalance ~0.89). *)
  let _, t =
    H.detect
      h1
      [ book 0 deep_bids asks_prior
      ; buy 60_000 1 100000. 30.
      ; book 70_000 deep_bids asks_check
      ]
  in
  holds
    (t.candidates = 1 && t.refilled = 1 && t.shocks = 0)
    (Printf.sprintf
       "exact 0.80 replenishment: candidates %d refilled %d shocks %d (want 1 1 0)"
       t.candidates
       t.refilled
       t.shocks)
;;

(* Flow gate passes are counted in [stale_prior] here: stale_ms = 0 makes the
   prior book stale, so the counter rises exactly when |flow| >= min_usd. *)
let gate_passes records =
  let _, t = H.detect { h1 with stale_ms = 0 } records in
  t.stale_prior
;;

let cents t tid c = buy t tid (float c /. 100.) 1.

let evicted_trade_changes_window () =
  (* The trailing window at 60.5 s holds $2,983,140.32 + $16,859.68 =
     $3,000,000.00 in both streams. Stream A also had $1,305,771.38 at t = 0,
     evicted before the evaluation; it must not affect the gate. *)
  let window = [ cents 30_000 2 298_314_032; cents 60_500 3 1_685_968 ] in
  let a = gate_passes (book 0 deep_bids deep_bids :: cents 0 1 130_577_138 :: window) in
  let b = gate_passes (book 0 deep_bids deep_bids :: window) in
  holds
    (a = b)
    (Printf.sprintf "same window, different gate: with evicted trade %d, without %d" a b)
;;

(* Binary-exact depth: p is dyadic and o = fl(0.8 p), so on these floats
   5o < 4p. The rule reads the exchange's decimals (each price and size as its
   shortest round-trip decimal), and on those the depth ratio is exactly 0.80,
   which is replenished (R): PR 19 4321aca and PR 33 2472f89 both read R. Each
   book is one large level at 1024 plus four exact levels worth 2053 in all, so
   the five-level fold reproduces p and o exactly. *)
let book_worth total =
  let small = [| lv 1025. 0.5; lv 1026. 0.5; lv 1027. 0.5; lv 1028. 0.5 |] in
  Array.append [| lv 1024. ((total -. 2053.) /. 1024.) |] small
;;

let decimal_080_is_r () =
  let p = 375313.9052734375 in
  let o = 0.8 *. p in
  let usd a = Array.fold_left (fun s l -> s +. (l.H.lpx *. l.H.lsz)) 0. a in
  let bids = Array.init 5 (fun i -> lv (999. -. float i) 1000.) in
  let _, t =
    H.detect
      h1
      [ book 0 bids (book_worth p)
      ; buy 60_000 1 100000. 80.
      ; book 70_000 bids (book_worth o)
      ]
  in
  let shadow =
    Ibit_match.label
      { sid = 1
      ; u = 60_000
      ; d = 70_000
      ; ssign = Up
      ; flow_usd = 8e6
      ; ratio = 8e6 /. p
      ; opp_prior =
          Array.map
            (fun (l : H.level) -> { Ibit_match.lpx = l.lpx; lsz = l.lsz })
            (book_worth p)
      ; opp_now =
          Array.map
            (fun (l : H.level) -> { Ibit_match.lpx = l.lpx; lsz = l.lsz })
            (book_worth o)
      ; fresh = true
      ; aligned = true
      }
  in
  if usd (book_worth p) <> p || usd (book_worth o) <> o || Float.fma 5. o (-4. *. p) >= 0.
  then Fail "fixture is not exact"
  else
    holds
      (t.shocks = 0 && t.refilled = 1 && shadow = Ibit_match.Replenished)
      (Printf.sprintf
         "depth ratio exactly 0.80 on decimals: detector shocks %d refilled %d, shadow \
          label %s"
         t.shocks
         t.refilled
         (if shadow = Ibit_match.Depleted then "depleted" else "replenished"))
;;

let ratio_exactly_16_float_inputs () =
  (* Prior ask depth $187,500 = 5 levels of $37,500, flow exactly 16x. All values
     are binary-exact, so the ratio is exactly 16 and must pass ">= 16". *)
  let asks = [| lv 1250. 30.; lv 1500. 25.; lv 1875. 20.; lv 2500. 15.; lv 3750. 10. |] in
  let _, t = H.detect h1 [ book 0 deep_bids asks; buy 60_000 1 100000. 30. ] in
  holds
    (t.candidates = 1)
    (Printf.sprintf "ratio exactly 16: candidates %d (want 1)" t.candidates)
;;

(* ---- F3 checked input (PRs 18, 22, 27; f3_input + f3_guard) ---------------- *)

open F3_input

let session = { year = 2025; month = 7; day = 23 }
let prior_close = { year = 2025; month = 7; day = 22 }
let at = 1753298700 (* 2025-07-23 15:25 EDT *)
let decision = { session; prior_close; at }

let row (e : roster_entry) =
  let field =
    match e.issuer with
    | Graniteshares -> Gs_daily_market_notional
    | Direxion -> Nport_notional_amt
  in
  { f_ticker = e.ticker
  ; f_issuer = e.issuer
  ; f_underlying = e.underlying
  ; f_lev = e.lev
  ; net_assets = 1.
  ; direct_equity = 0.
  ; swaps = [ { field; amount = e.lev } ]
  ; dating = Dated { as_of = prior_close; effective = session }
  ; received = Some (at - 3600)
  }
;;

let rows = List.map row frozen_roster

let advs ?(nvda = 1.) () =
  List.map
    (fun u ->
       { adv_underlying = u
       ; adv = (if u = "NVDA" then nvda else 1.)
       ; adv_window_end = prior_close
       ; adv_received = Some (at - 3600)
       })
    roster_underlyings
;;

(* After [check] accepts an input, the guarded scores either produce a value or
   fail closed; they must not raise on accepted data. *)
let accepted_then_guarded name result =
  match result with
  | Error _ -> Pass (* rejected up front: also acceptable *)
  | Ok c ->
    (match stress_radius_guarded c "NVDA" with
     | _ -> Pass
     | exception Invalid_argument m -> Fail (name ^ ": check accepted it, then " ^ m))
;;

let adv_error_equal_to_adv_after_rounding () =
  (* adv_errors < adv holds (1 - 2^-53 < 1), but conversion bound + error
     rounds to exactly 1.0, so the divisor is not bounded away from zero. *)
  accepted_then_guarded
    "ADV error bound"
    (check ~adv_errors:[ "NVDA", Float.pred 1. ] decision rows (advs ()))
;;

let subnormal_adv () =
  accepted_then_guarded
    "subnormal ADV"
    (check decision rows (advs ~nvda:(Float.succ 0.) ()))
;;

let swap_order_independent () =
  (* NVDL with A = 1e9 and swaps [1e16; 1; -1e16] versus [1e16; -1e16; 1]:
     the exposure is 1e9 + 1 either way, so beta0 must not depend on order. *)
  let nvdl swaps =
    List.map
      (fun r ->
         if r.f_ticker = "NVDL"
         then
           { r with
             net_assets = 1e9
           ; direct_equity = 1e9
           ; swaps =
               List.map (fun amount -> { field = Gs_daily_market_notional; amount }) swaps
           }
         else r)
      rows
  in
  match
    ( check decision (nvdl [ 1e16; 1.; -1e16 ]) (advs ())
    , check decision (nvdl [ 1e16; -1e16; 1. ]) (advs ()) )
  with
  | Ok a, Ok b ->
    let ba = beta0 a "NVDL"
    and bb = beta0 b "NVDL" in
    holds (Float.equal ba bb) (Printf.sprintf "beta0 %.17g vs %.17g by swap order" ba bb)
  | _ -> Fail "fixture rejected"
;;

let guard_exact_tie () =
  (* 0.1 + 0.2 vs 0.3 in decimal: an exact tie must never certify a sign. *)
  let x = F3_guard.(sub (add (input 0.1) (input 0.2)) (input 0.3)) in
  holds (F3_guard.sign x = Within_guard) "0.1 + 0.2 - 0.3 certified a sign"
;;

let guard_nonfinite () =
  let open F3_guard in
  let big = input 1e308 in
  holds
    (sign (add big big) = Within_guard
     && sign (input Float.nan) = Within_guard
     && sign (mul big big) = Within_guard)
    "overflow or NaN certified a sign"
;;

(* ---- IBIT cost key (PR 25, ibit_cost) -------------------------------------- *)

let price s =
  match Ibit_cost.price_of_string s with
  | Ok p -> p
  | Error e -> failwith (Ibit_cost.price_error_name e)
;;

let cost_5_76 () =
  match
    Ibit_cost.round_trip
      ~entry:{ bid = price "99.99"; ask = price "100.01" }
      ~exit:{ bid = price "100.11"; ask = price "100.13" }
      ~additions:[]
  with
  | Ok b ->
    holds
      (Q.equal b.touch (Q.of_int 10) && Q.equal b.net (Q.of_ints 576 100))
      (Printf.sprintf "touch %s net %s" (Q.to_string b.touch) (Q.to_string b.net))
  | Error _ -> Fail "rejected"
;;

let cost_large_price_no_overflow () =
  (* PR 25 bf6ca69 caps prices at $10,000 (max_micros). Check the cap holds at the
     boundary and that the extreme accepted books give the exact Q answer, so
     nothing accepted can wrap 20_000 * (exit bid - entry ask) in native ints. *)
  let refused s =
    match Ibit_cost.price_of_string s with
    | Error (Ibit_cost.Too_large _) -> true
    | _ -> false
  in
  let exact ~eb ~ea ~xb ~xa =
    let z = Z.of_int in
    let den = Z.add (z eb) (z ea) in
    ( Q.make (Z.mul (z 20_000) (Z.sub (z xb) (z ea))) den
    , Q.make (Z.mul (z 10_000) (Z.sub (Z.add (z xb) (z xa)) den)) den )
  in
  let book ~eb ~ea ~xb ~xa =
    match
      Ibit_cost.round_trip
        ~entry:{ bid = price eb; ask = price ea }
        ~exit:{ bid = price xb; ask = price xa }
        ~additions:[]
    with
    | Error e -> Error (Ibit_cost.cost_error_name e)
    | Ok b -> Ok b
  in
  let check_book (eb, ea, xb, xa) =
    let m s = Ibit_cost.micros (price s) in
    let touch, gross = exact ~eb:(m eb) ~ea:(m ea) ~xb:(m xb) ~xa:(m xa) in
    match book ~eb ~ea ~xb ~xa with
    | Error e -> Some ("rejected " ^ e)
    | Ok b when Q.equal b.touch touch && Q.equal b.gross_mid gross -> None
    | Ok b ->
      Some
        (Printf.sprintf
           "touch %s bp, want %s"
           (Ibit_cost.to_decimal ~digits:2 b.touch)
           (Ibit_cost.to_decimal ~digits:2 touch))
  in
  let bad_refusals =
    List.filter
      (fun s -> not (refused s))
      [ "500000000"; "500000001"; "10000.000001"; "999999999.999999" ]
  in
  let bad_accepts =
    List.filter
      (fun s -> Result.is_error (Ibit_cost.price_of_string s))
      [ "10000"; "0.000001" ]
  in
  let books =
    [ "0.000001", "0.000002", "9999.999999", "10000"
    ; "9999.999999", "10000", "0.000001", "0.000002"
    ; "0.000001", "10000", "9999.999999", "10000"
    ]
  in
  match bad_refusals, bad_accepts, List.filter_map check_book books with
  | [], [], [] -> Pass
  | r, a, b ->
    Fail
      (String.concat
         "; "
         (List.map (fun s -> "accepted " ^ s) r @ List.map (fun s -> "refused " ^ s) a @ b))
;;

(* ---- IBIT inference (PR 31, ibit_infer) ------------------------------------- *)

module I = Ibit_infer

let p_boundary () =
  (* 249 of 9,999 draws at or above: p = 250 / 10,000 = 0.025 exactly passes. *)
  let draws = Array.init I.replications (fun i -> if i < 249 then 1. else -1.) in
  let p = I.plus_one_p ~actual:1. draws in
  holds
    (p = 0.025
     && I.clock_gate ~p ~draws:I.replications ~tested:100 ~pool_unavailable:0 = Met)
    (Printf.sprintf "p %.17g at the boundary" p)
;;

let p_just_above () =
  let draws = Array.init I.replications (fun i -> if i < 250 then 1. else -1.) in
  let p = I.plus_one_p ~actual:1. draws in
  holds
    (match I.clock_gate ~p ~draws:I.replications ~tested:100 ~pool_unavailable:0 with
     | Not_met _ -> true
     | _ -> false)
    (Printf.sprintf "p %.17g passed" p)
;;

(* Pinned SHA-256 sign draws: platform independent, so any change means the
   frozen draw sequence changed. Bits of reps 1..16, cluster 0. *)
let sign_draws_pinned () =
  let bits =
    String.init 16 (fun r ->
      if I.sign ~placebo:"structural-week-sign-flip" ~rep:(r + 1) 0 > 0. then '+' else '-')
  in
  holds (bits = "++-++------+-+++") ("sign draws changed: " ^ bits)
;;

let degenerate_se_not_rounding_residue () =
  (* Every day and week holds {0.1, 0.3}: each cluster's deviations sum to 0
     exactly in real arithmetic, so the clustered SE is 0 (Degenerate_se).
     The rounded mean leaves a residue of ~6e-17 that reads as a positive SE. *)
  let obs =
    List.concat_map
      (fun w ->
         let monday = 20003 + (7 * w) in
         List.concat_map
           (fun dd ->
              let day = monday + dd in
              let era = if w mod 2 = 0 then I.Fast else Slow in
              [ { I.z = 0.1; day; week = I.week_of_day day; era }
              ; { I.z = 0.3; day; week = I.week_of_day day; era }
              ])
           [ 0; 1 ])
      (List.init 30 Fun.id)
  in
  match I.mean_inference obs with
  | Error (Degenerate_se _) -> Pass
  | Error f -> Fail (I.failure_to_string f)
  | Ok m ->
    Fail
      (Printf.sprintf "accepted: se %g, lcb95 %.17g, N_eff %g" m.se_star m.lcb95 m.n_eff)
;;

(* ---- Runner ----------------------------------------------------------------- *)

let cases =
  [ "D1", "PR19", "refill ratio exactly 0.80 is R", refill_exactly_080
  ; ( "D2"
    , "PR19"
    , "evicted trade cannot change the flow gate"
    , evicted_trade_changes_window )
  ; ( "D12"
    , "PR19"
    , "depth exactly 0.80 on the exchange's decimals is replenished"
    , decimal_080_is_r )
  ; "S1", "PR19", "binary-exact ratio 16 passes >= 16", ratio_exactly_16_float_inputs
  ; ( "D3"
    , "PR18"
    , "accepted ADV error bound never makes guarded scores raise"
    , adv_error_equal_to_adv_after_rounding )
  ; "D4", "PR18", "accepted subnormal ADV never makes guarded scores raise", subnormal_adv
  ; "D5", "PR18", "exposure does not depend on swap order", swap_order_independent
  ; "S2", "PR18", "guard: exact decimal tie is within guard", guard_exact_tie
  ; "S3", "PR18", "guard: overflow and NaN never certify", guard_nonfinite
  ; "S4", "PR25", "cost key 5.76 bp exactly", cost_5_76
  ; ( "D6"
    , "PR25"
    , "price cap refuses overflow and extreme accepted books are exact"
    , cost_large_price_no_overflow )
  ; "S5", "PR31", "p = 0.025 exactly passes", p_boundary
  ; "S6", "PR31", "p = 251/10000 fails", p_just_above
  ; "S7", "PR31", "sign draws pinned", sign_draws_pinned
  ; ( "D7"
    , "PR31"
    , "zero clustered SE is not hidden by rounding"
    , degenerate_se_not_rounding_residue )
  ]
;;

(* D12 left: its fixture is exactly 0.80 on the exchange's decimals, which is
   replenished under the registered rule; PR 19 4321aca and PR 33 2472f89 agree. *)
let known_defects = []

let () =
  let bad = ref [] in
  List.iter
    (fun (id, owner, name, f) ->
       let o =
         try f () with
         | e -> Fail ("raised " ^ Printexc.to_string e)
       in
       let known = List.mem id known_defects in
       match o, known with
       | Pass, false -> Printf.printf "  ok %s %s %s\n" id owner name
       | Fail m, true -> Printf.printf "  known defect %s %s %s: %s\n" id owner name m
       | Pass, true -> bad := (id ^ " passes now: remove it from known_defects") :: !bad
       | Fail m, false -> bad := Printf.sprintf "%s %s %s: %s" id owner name m :: !bad)
    cases;
  if !bad <> []
  then (
    List.iter (Printf.printf "FAIL %s\n") (List.rev !bad);
    exit 1)
;;

(* Synthetic checks for Ibit_quotes: the registered 5.76 bp label, no fallback past a
   withdrawal, halt, cancellation or stale quote, corrections counted from their own
   availability, future-mutation invariance, and a linear-scan reference on generated
   feeds. Every quote here is constructed. *)

open Ibit_quotes

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let p s =
  match Ibit_cost.price_of_string s with
  | Ok x -> x
  | Error e -> failwith (Ibit_cost.price_error_name e)
;;

let pm micros = p (Printf.sprintf "%d.%06d" (micros / 1_000_000) (micros mod 1_000_000))

let q ?(bs = Some 300) ?(as_ = Some 300) ?(ex = true) b a =
  { bid = p b; ask = p a; bid_size = bs; ask_size = as_; executable = ex }
;;

(* 2026-06-01T14:00:00Z: a synthetic mid-session instant, well before the embargo. *)
let t0 = 1_780_322_400_000

let ev ?(avail = Some 0) seq at kind =
  { seq; event_ms = t0 + at; avail_ms = Option.map (fun d -> t0 + at + d) avail; kind }
;;

let mk events =
  match feed events with
  | Ok f -> f
  | Error es -> failwith (String.concat "," (List.map feed_error_name es))
;;

let rc = Receipt_causal
let at x = t0 + x
let mark_seq r = Result.map (fun m -> m.quote_seq) r
let is_err r e = r = Error e

let test_registered_label () =
  let f =
    mk
      [ ev 1 0 (Quote (q "99.99" "100.01"))
      ; ev 2 (2_000 + 720_000) (Quote (q "100.11" "100.13"))
      ]
  in
  let s = { decision_ms = at 0; latency_ms = 2_000; horizon_ms = 720_000 } in
  match label rc f ~additions:[] s with
  | Ok (Complete { primary; touch_only; entry; exit }) ->
    check
      "registered example nets exactly 5.76 bp"
      (Q.equal primary.net (Q.of_ints 576 100));
    check "touch is exactly 10 bp" (Q.equal primary.touch (Q.of_int 10));
    check "touch-only nets 9.76 bp" (Q.equal touch_only.net (Q.of_ints 976 100));
    check "entry is at decision + 2 s" (entry.at_ms = at 2_000 && entry.age_ms = 2_000);
    check "exit is at decision + 2 s + 12 min" (exit.at_ms = at 722_000 && exit.age_ms = 0);
    check
      "opportunity return is the net"
      (opportunity_bp (Complete { primary; touch_only; entry; exit }) = Some primary.net)
  | _ -> check "registered example labels" false
;;

let test_exit_offset () =
  (* Exit = d + L + H, not d + H: a quote valid at d + 12 min alone is stale at the mark. *)
  let f =
    mk [ ev 1 0 (Quote (q "99.99" "100.01")); ev 2 720_000 (Quote (q "100.11" "100.13")) ]
  in
  let s = { decision_ms = at 0; latency_ms = 2_000; horizon_ms = 720_000 } in
  check "exit mark is d+L+H" (exit_ms s = at 722_000);
  check
    "a quote dated d+H is 2,000 ms old at the exit mark: accepted at the limit"
    (match label rc f ~additions:[] s with
     | Ok (Complete { exit; _ }) -> exit.age_ms = 2_000
     | _ -> false);
  let s1 = { s with horizon_ms = 720_001 } in
  check
    "one more ms of horizon makes that exit stale, never filled from the future"
    (match label rc f ~additions:[] s1 with
     | Ok (Unresolved_exit { refusal = Stale 2_001; _ }) -> true
     | _ -> false)
;;

let test_staleness_and_grace () =
  let f = mk [ ev 1 0 (Quote (q "99.99" "100.01")) ] in
  check "age 2000 ms accepted" (mark_seq (mark_at rc f ~side:Ask (at 2_000)) = Ok 1);
  check "age 2001 ms stale" (is_err (mark_at rc f ~side:Ask (at 2_001)) (Stale 2_001));
  check
    "before any quote: none known"
    (is_err (mark_at rc f ~side:Ask (at (-1))) No_quote_known);
  (* Known 1 ms after the mark: zero settlement grace. *)
  let g =
    mk
      [ ev 1 0 (Quote (q "99.99" "100.01"))
      ; ev ~avail:(Some 501) 2 1_500 (Quote (q "99.98" "100.00"))
      ]
  in
  check
    "quote known exactly at the mark is used"
    (mark_seq (mark_at rc g ~side:Ask (at 2_001)) = Ok 2);
  check
    "quote known 1 ms after the mark is not"
    (mark_seq (mark_at rc g ~side:Ask (at 2_000)) = Ok 1);
  (* A fresher event time does not help before the quote is known. *)
  let h =
    mk
      [ ev 1 0 (Quote (q "99.99" "100.01"))
      ; ev ~avail:(Some 1_500) 2 1_500 (Quote (q "99.98" "100.00"))
      ]
  in
  check
    "late-arriving quote never refreshes a stale state"
    (is_err (mark_at rc h ~side:Ask (at 2_500)) (Stale 2_500));
  check "once known it is the state" (mark_seq (mark_at rc h ~side:Ask (at 3_000)) = Ok 2)
;;

let test_withdrawal_halt () =
  let f =
    mk
      [ ev 1 0 (Quote (q "99.99" "100.01"))
      ; ev 2 500 Withdrawal
      ; ev 3 1_000 (Quote (q "99.98" "100.00"))
      ; ev 4 1_200 Halt
      ; ev 5 5_000 Resume
      ; ev 6 6_000 (Quote (q "100.05" "100.07"))
      ]
  in
  check
    "withdrawal refuses, no fallback to the fresh earlier quote"
    (is_err (mark_at rc f ~side:Ask (at 600)) Withdrawn);
  check
    "new quote after withdrawal is used"
    (mark_seq (mark_at rc f ~side:Ask (at 1_100)) = Ok 3);
  check "halt refuses" (is_err (mark_at rc f ~side:Ask (at 1_300)) Halted);
  check
    "resume without a new quote refuses"
    (is_err (mark_at rc f ~side:Ask (at 5_500)) Awaiting_quote);
  check
    "pre-halt quote never reused after resume"
    (is_err (mark_at rc f ~side:Bid (at 5_999)) Awaiting_quote);
  check "post-resume quote used" (mark_seq (mark_at rc f ~side:Bid (at 6_000)) = Ok 6);
  (* Review counterexample: a firm quote after a halt with no resume was used. *)
  let halted =
    mk
      [ ev 1 0 (Quote (q "99.99" "100.01"))
      ; ev 2 500 Halt
      ; ev 3 1_000 (Quote (q "99.98" "100.00"))
      ]
  in
  check
    "quote, halt, quote: refused as halted until a resume"
    (is_err (mark_at rc halted ~side:Ask (at 1_100)) Halted);
  let resumed =
    mk
      [ ev 1 0 (Quote (q "99.99" "100.01"))
      ; ev 2 500 Halt
      ; ev 3 800 Resume
      ; ev 4 1_000 (Quote (q "99.98" "100.00"))
      ]
  in
  check
    "quote, halt, resume, quote: the post-resume quote marks"
    (mark_seq (mark_at rc resumed ~side:Ask (at 1_100)) = Ok 4);
  let late_resume =
    mk
      [ ev 1 0 (Quote (q "99.99" "100.01"))
      ; ev 2 500 Halt
      ; ev ~avail:(Some 400) 3 800 Resume
      ; ev 4 1_000 (Quote (q "99.98" "100.00"))
      ]
  in
  check
    "a resume counts only once known"
    (is_err (mark_at rc late_resume ~side:Ask (at 1_100)) Halted
     && mark_seq (mark_at rc late_resume ~side:Ask (at 1_200)) = Ok 4);
  let undated_resume =
    mk
      [ ev 1 0 (Quote (q "99.99" "100.01"))
      ; ev 2 500 Halt
      ; ev ~avail:None 3 800 Resume
      ; ev 4 1_000 (Quote (q "99.98" "100.00"))
      ]
  in
  (* 21A oracle case (PR 44): an undated resume with no halt in force cannot matter. *)
  let stray_resume =
    mk
      [ ev ~avail:None 6 302 Resume
      ; ev ~avail:(Some 500) 9 602 (Quote (q ~bs:(Some 100) "37.97" "37.98"))
      ]
  in
  check
    "an undated resume with no halt in force does not refuse a later quote"
    (match mark_at rc stray_resume ~side:Bid (at 1_102) with
     | Ok m -> m.quote_seq = 9 && m.age_ms = 500
     | Error _ -> false);
  let undated_halt =
    mk [ ev ~avail:None 2 300 Halt; ev 3 600 (Quote (q "99.98" "100.00")) ]
  in
  check
    "an undated earlier halt with no resume still refuses"
    (is_err (mark_at rc undated_halt ~side:Ask (at 700)) (Availability_unknown 2));
  check
    "an undated resume after a known halt refuses, never imputed"
    (is_err (mark_at rc undated_resume ~side:Ask (at 1_100)) (Availability_unknown 3))
;;

let test_corrections () =
  let base =
    [ ev 1 0 (Quote (q "99.99" "100.01")); ev 2 1_000 (Quote (q "99.50" "99.52")) ]
  in
  (* Correction of seq 2 published at +1,800 ms, available at +1,900. *)
  let fix =
    ev
      ~avail:(Some 100)
      3
      1_800
      (Correction { target = 2; replacement = Some (q "99.97" "99.99") })
  in
  let f = mk (base @ [ fix ]) in
  let m x = mark_at rc f ~side:Ask (at x) in
  check
    "before the correction is available the original stands"
    (Result.map (fun m -> Ibit_cost.micros m.quote.ask) (m 1_899) = Ok 99_520_000);
  check
    "from availability the corrected content applies, age from the original"
    (match m 1_900 with
     | Ok mk ->
       Ibit_cost.micros mk.quote.ask = 99_990_000
       && mk.corrected_by = Some 3
       && mk.age_ms = 900
       && mk.known_ms = at 1_900
     | Error _ -> false);
  let cancel =
    ev ~avail:(Some 100) 3 1_800 (Correction { target = 2; replacement = None })
  in
  let g = mk (base @ [ cancel ]) in
  check
    "cancellation invalidates; seq 1 is fresh but never a fallback"
    (is_err (mark_at rc g ~side:Ask (at 1_950)) (Invalidated 3));
  check
    "cancellation known after the mark does not reach back"
    (mark_seq (mark_at rc g ~side:Ask (at 1_899)) = Ok 2);
  let bad =
    ev 3 1_100 (Correction { target = 2; replacement = Some (q "100.00" "100.00") })
  in
  check
    "correction to a locked quote refuses, no fallback"
    (is_err (mark_at rc (mk (base @ [ bad ])) ~side:Ask (at 1_200)) Not_two_sided);
  (* Two corrections: the later in feed order wins once known, whatever arrives first. *)
  let c3 =
    ev
      ~avail:(Some 400)
      3
      1_100
      (Correction { target = 2; replacement = Some (q "99.60" "99.62") })
  in
  let c4 =
    ev
      ~avail:(Some 0)
      4
      1_200
      (Correction { target = 2; replacement = Some (q "99.70" "99.72") })
  in
  let h = mk (base @ [ c3; c4 ]) in
  let ask x =
    Result.map (fun m -> Ibit_cost.micros m.quote.ask) (mark_at rc h ~side:Ask (at x))
  in
  check "later correction known first applies" (ask 1_300 = Ok 99_720_000);
  check
    "earlier correction arriving later does not override it"
    (ask 1_600 = Ok 99_720_000);
  (* A correction of a superseded quote changes nothing. *)
  let old = ev 3 1_100 (Correction { target = 1; replacement = None }) in
  check
    "correcting a superseded quote does not touch the state"
    (mark_seq (mark_at rc (mk (base @ [ old ])) ~side:Ask (at 1_200)) = Ok 2)
;;

let test_validity_and_size () =
  let one quote = mk [ ev 1 0 (Quote quote) ] in
  let m quote side = mark_at rc (one quote) ~side (at 10) in
  check "locked quote refused" (is_err (m (q "100.00" "100.00") Ask) Not_two_sided);
  check "crossed quote refused" (is_err (m (q "100.02" "100.00") Ask) Not_two_sided);
  check
    "non-executable condition refused"
    (is_err (m (q ~ex:false "99.99" "100.01") Ask) Not_executable);
  check
    "entry needs 100 shares at the ask"
    (is_err
       (m (q ~as_:(Some 99) "99.99" "100.01") Ask)
       (Insufficient_size { side = Ask; shown = 99 }));
  check "entry ignores bid size" (Result.is_ok (m (q ~bs:(Some 1) "99.99" "100.01") Ask));
  check
    "exit needs 100 shares at the bid"
    (is_err
       (m (q ~bs:(Some 99) "99.99" "100.01") Bid)
       (Insufficient_size { side = Bid; shown = 99 }));
  check
    "exactly 100 shares suffices"
    (Result.is_ok (m (q ~bs:(Some 100) "99.99" "100.01") Bid));
  check
    "missing size refused, never assumed"
    (is_err (m (q ~as_:None "99.99" "100.01") Ask) (Size_unknown Ask))
;;

let test_missing_legs () =
  let s = { decision_ms = at 0; latency_ms = 2_000; horizon_ms = 720_000 } in
  let f =
    mk
      [ ev 1 0 (Quote (q ~as_:(Some 50) "99.99" "100.01"))
      ; ev 2 722_000 (Quote (q "100.11" "100.13"))
      ]
  in
  (match label rc f ~additions:[] s with
   | Ok (No_fill (Insufficient_size _) as l) ->
     check
       "missing entry is no fill with zero opportunity return"
       (opportunity_bp l = Some Q.zero)
   | _ -> check "missing entry is no fill" false);
  let g =
    mk [ ev 1 0 (Quote (q "99.99" "100.01")); ev 2 700_000 (Quote (q "100.11" "100.13")) ]
  in
  match label rc g ~additions:[] s with
  | Ok (Unresolved_exit { refusal = Stale _; _ } as l) ->
    check "missing exit after a fill is unresolved, not imputed" (opportunity_bp l = None)
  | _ -> check "missing exit is unresolved" false
;;

let test_availability () =
  let f =
    mk
      [ ev 1 0 (Quote (q "99.99" "100.01"))
      ; ev ~avail:None 2 1_000 (Quote (q "99.98" "100.00"))
      ]
  in
  check
    "undated later event refuses under receipt clock"
    (is_err (mark_at rc f ~side:Ask (at 1_500)) (Availability_unknown 2));
  check
    "before its event time it cannot matter"
    (mark_seq (mark_at rc f ~side:Ask (at 999)) = Ok 1);
  check
    "exchange-time proxy uses it and stays labelled"
    (match mark_at Exchange_time_proxy f ~side:Ask (at 1_500) with
     | Ok m -> m.quote_seq = 2 && m.clock = Exchange_time_proxy
     | Error _ -> false);
  let g =
    mk
      [ ev ~avail:None 1 0 (Quote (q "99.99" "100.01"))
      ; ev 2 1_000 (Quote (q "99.98" "100.00"))
      ]
  in
  check
    "undated earlier event superseded by a known later one is harmless"
    (mark_seq (mark_at rc g ~side:Ask (at 1_500)) = Ok 2);
  let undated_fix =
    ev ~avail:None 3 1_200 (Correction { target = 2; replacement = None })
  in
  check
    "undated correction of the state refuses"
    (is_err
       (mark_at
          rc
          (mk [ ev 2 1_000 (Quote (q "99.98" "100.00")); undated_fix ])
          ~side:Ask
          (at 1_500))
       (Availability_unknown 3));
  (* Proxy marks never pretend to be receipt-causal. *)
  check
    "receipt marks are labelled receipt-causal"
    (match mark_at rc g ~side:Ask (at 1_500) with
     | Ok m -> m.clock = Receipt_causal
     | Error _ -> false)
;;

let test_feed_validation () =
  let errs evs =
    match feed evs with
    | Ok _ -> []
    | Error es -> es
  in
  let qq = Quote (q "99.99" "100.01") in
  check "unsorted seq rejected" (errs [ ev 2 0 qq; ev 2 1 qq ] = [ Unsorted_seq 2 ]);
  check
    "correction of unknown seq rejected"
    (errs [ ev 1 0 qq; ev 2 1 (Correction { target = 9; replacement = None }) ]
     = [ Unknown_target { seq = 2; target = 9 } ]);
  check
    "correction of a non-quote rejected"
    (errs [ ev 1 0 Halt; ev 2 1 (Correction { target = 1; replacement = None }) ]
     = [ Unknown_target { seq = 2; target = 1 } ]);
  check
    "correction of a later quote rejected"
    (errs [ ev 1 0 (Correction { target = 2; replacement = None }); ev 2 1 qq ]
     = [ Unknown_target { seq = 1; target = 2 } ]);
  check
    "negative size rejected"
    (errs [ ev 1 0 (Quote (q ~bs:(Some (-1)) "99.99" "100.01")) ] = [ Negative_size 1 ]);
  let late = Hl_flow_shock.embargo_ms - t0 in
  check "event in the embargo rejected" (errs [ ev 1 late qq ] = [ Embargoed_event 1 ]);
  check
    "availability in the embargo rejected"
    (errs [ ev ~avail:(Some 1) 1 (late - 1) qq ] = [ Embargoed_event 1 ]);
  let f = mk [ ev 1 0 qq ] in
  check
    "exit mark in the embargo rejected"
    (label
       rc
       f
       ~additions:[]
       { decision_ms = Hl_flow_shock.embargo_ms - 722_000
       ; latency_ms = 2_000
       ; horizon_ms = 720_000
       }
     = Error (Embargoed_mark Hl_flow_shock.embargo_ms));
  (* Adversarial fixture (PR 43): decision + 2 s + 12 min wrapped negative and slipped
     past the embargo test. *)
  let primary d = { decision_ms = d; latency_ms = 2_000; horizon_ms = 720_000 } in
  check
    "decision near max_int is refused, not wrapped"
    (label rc f ~additions:[] (primary (max_int - 1_000))
     = Error (Embargoed_mark (max_int - 1_000)));
  check
    "horizon near max_int is refused before the sum"
    (label rc f ~additions:[] { (primary (at 0)) with horizon_ms = max_int }
     = Error Bad_schedule);
  check
    "latency near max_int is refused before the sum"
    (label rc f ~additions:[] { (primary (at 0)) with latency_ms = max_int - 5 }
     = Error Bad_schedule);
  check
    "negative decision refused"
    (label rc f ~additions:[] (primary min_int) = Error Bad_schedule);
  check
    "negative latency rejected"
    (label rc f ~additions:[] { decision_ms = at 0; latency_ms = -1; horizon_ms = 0 }
     = Error Bad_schedule)
;;

let test_ladder () =
  let f = mk [ ev 1 0 (Quote (q "99.99" "100.01")) ] in
  let l = ladder rc f ~additions:[] ~decision_ms:(at 0) in
  check "ladder covers 3 latencies x 3 horizons" (List.length l = 9);
  check
    "ladder includes the primary pair"
    (List.mem_assoc (primary_latency_ms, primary_horizon_ms) l);
  check
    "a 5 s latency entry is stale where 2 s is not"
    (List.assoc (5_000, 720_000) l = Ok (No_fill (Stale 5_000)))
;;

(* --- Generated feeds: linear-scan reference and future-mutation invariance. --- *)

let state = ref 12345

let rand n =
  state := ((!state * 1103515245) + 12345) land 0x3fffffff;
  !state mod n
;;

let gen_quote () =
  let bid = 99_900_000 + (rand 200 * 1_000) in
  let ask = bid + ((rand 4 - 1) * 1_000) in
  { bid = pm bid
  ; ask = pm (max 1 ask)
  ; bid_size = (if rand 10 = 0 then None else Some (rand 4 * 50))
  ; ask_size = (if rand 10 = 0 then None else Some (rand 4 * 50))
  ; executable = rand 12 <> 0
  }
;;

let gen_avail () =
  if rand 8 = 0 then None else Some (if rand 3 = 0 then rand 3_000 else 0)
;;

let gen_feed n =
  let quotes = ref [] in
  let t = ref 0 in
  List.init n (fun i ->
    let seq = (i * 2) + 1 in
    t := !t + rand 1_500;
    let kind =
      match rand 20 with
      | 0 -> Withdrawal
      | 1 -> Halt
      | 2 -> Resume
      | (3 | 4 | 5) when !quotes <> [] ->
        let target = List.nth !quotes (rand (List.length !quotes)) in
        Correction
          { target; replacement = (if rand 3 = 0 then None else Some (gen_quote ())) }
      | _ ->
        quotes := seq :: !quotes;
        Quote (gen_quote ())
    in
    { seq
    ; event_ms = t0 + !t
    ; avail_ms = Option.map (fun d -> t0 + !t + d) (gen_avail ())
    ; kind
    })
;;

(* Reference: scan every event; no index, no sorting. *)
let reference clock evs ~side x =
  let k e =
    match clock with
    | Exchange_time_proxy -> Some e.event_ms
    | Receipt_causal -> Option.map (max e.event_ms) e.avail_ms
  in
  let known e =
    match k e with
    | Some t -> t <= x
    | None -> false
  in
  let undated e = clock = Receipt_causal && e.avail_ms = None && e.event_ms <= x in
  let is_state e =
    match e.kind with
    | Correction _ -> false
    | _ -> true
  in
  let last pred = List.fold_left (fun acc e -> if pred e then Some e else acc) None evs in
  let sel = last (fun e -> is_state e && known e) in
  let und = last (fun e -> is_state e && undated e) in
  let seq_of = Option.map (fun e -> e.seq) in
  let is_status e =
    match e.kind with
    | Halt | Resume -> true
    | _ -> false
  in
  let status = last (fun e -> is_status e && known e) in
  let halted =
    match status with
    | Some { kind = Halt; _ } -> true
    | _ -> false
  in
  let flip_kind e = if halted then e.kind = Resume else e.kind = Halt in
  let und_flip = last (fun e -> is_status e && flip_kind e && undated e) in
  match und, sel with
  | Some u, _ when seq_of (Some u) > seq_of sel -> Error (Availability_unknown u.seq)
  | _ when und_flip <> None && seq_of und_flip > seq_of status ->
    Error (Availability_unknown (Option.get und_flip).seq)
  | _, None -> Error No_quote_known
  | _
    when match status with
         | Some { kind = Halt; _ } -> true
         | _ -> false -> Error Halted
  | _, Some e ->
    (match e.kind with
     | Withdrawal -> Error Withdrawn
     | Halt -> Error Halted
     | Resume -> Error Awaiting_quote
     | Correction _ -> assert false
     | Quote orig ->
       let fixes e' =
         match e'.kind with
         | Correction { target; _ } -> target = e.seq
         | _ -> false
       in
       let c = last (fun e' -> fixes e' && known e') in
       let cu = last (fun e' -> fixes e' && undated e') in
       if cu <> None && seq_of cu > seq_of c
       then Error (Availability_unknown (Option.get cu).seq)
       else (
         let content =
           match c with
           | None -> Ok (orig, None, Option.get (k e))
           | Some ({ kind = Correction { replacement = None; _ }; _ } as c) ->
             Error (Invalidated c.seq)
           | Some ({ kind = Correction { replacement = Some r; _ }; _ } as c) ->
             Ok (r, Some c.seq, Option.get (k c))
           | Some _ -> assert false
         in
         match content with
         | Error r -> Error r
         | Ok (quote, corrected_by, known_ms) ->
           let age = x - e.event_ms in
           let size = if side = Ask then quote.ask_size else quote.bid_size in
           if age > 2_000
           then Error (Stale age)
           else if Ibit_cost.micros quote.ask <= Ibit_cost.micros quote.bid
           then Error Not_two_sided
           else if not quote.executable
           then Error Not_executable
           else (
             match size with
             | None -> Error (Size_unknown side)
             | Some s when s < 100 -> Error (Insufficient_size { side; shown = s })
             | Some _ ->
               Ok
                 { clock
                 ; at_ms = x
                 ; quote
                 ; quote_seq = e.seq
                 ; corrected_by
                 ; known_ms
                 ; age_ms = age
                 })))
;;

(* Rewrite every event not known by [x] (and append more), keeping the feed valid. *)
let mutate_future clock evs x =
  let unknown_by_x e =
    match clock with
    | Exchange_time_proxy -> e.event_ms > x
    | Receipt_causal ->
      (match e.avail_ms with
       | Some a -> max e.event_ms a > x
       | None -> e.event_ms > x)
  in
  let targets =
    List.filter_map
      (fun e ->
         match e.kind with
         | Correction { target; _ } -> Some target
         | _ -> None)
      evs
  in
  let rewritten =
    List.map
      (fun e ->
         if not (unknown_by_x e)
         then e
         else (
           match e.kind with
           | Quote _ -> { e with kind = Quote (gen_quote ()) }
           | Correction c ->
             { e with
               kind =
                 Correction
                   { c with
                     replacement = (if rand 2 = 0 then None else Some (gen_quote ()))
                   }
             }
           | _ when not (List.mem e.seq targets) ->
             { e with
               kind =
                 (match rand 4 with
                  | 0 -> Withdrawal
                  | 1 -> Halt
                  | 2 -> Resume
                  | _ -> Quote (gen_quote ()))
             }
           | k -> { e with kind = k }))
      evs
  in
  let last_seq = List.fold_left (fun a e -> max a e.seq) 0 evs in
  rewritten
  @ List.init 5 (fun i ->
    { seq = last_seq + i + 1
    ; event_ms = x + 1 + rand 100
    ; avail_ms = Some (x + 1 + rand 100)
    ; kind = Quote (gen_quote ())
    })
;;

let test_generated () =
  let mismatches = ref 0
  and variant = ref 0
  and marks = ref 0
  and probes = ref 0 in
  let refusal_kinds = Hashtbl.create 16 in
  for _ = 1 to 300 do
    let evs = gen_feed (5 + rand 60) in
    let f = mk evs in
    let span = List.fold_left (fun a e -> max a (e.event_ms - t0)) 0 evs in
    for _ = 1 to 12 do
      let x = t0 + rand (span + 4_000) - 500 in
      List.iter
        (fun clock ->
           List.iter
             (fun side ->
                incr probes;
                let got = mark_at clock f ~side x in
                if got <> reference clock evs ~side x then incr mismatches;
                (match got with
                 | Ok _ -> incr marks
                 | Error r ->
                   let name = List.hd (String.split_on_char ' ' (refusal_name r)) in
                   Hashtbl.replace refusal_kinds name ());
                let f' = mk (mutate_future clock evs x) in
                if mark_at clock f' ~side x <> got then incr variant)
             [ Ask; Bid ])
        [ Receipt_causal; Exchange_time_proxy ]
    done
  done;
  Printf.printf
    "     generated: %d probes, %d marks, %d refusal kinds\n"
    !probes
    !marks
    (Hashtbl.length refusal_kinds);
  check "indexed engine agrees with the linear-scan reference" (!mismatches = 0);
  check "rewriting events not known by the mark never changes it" (!variant = 0);
  check
    "generated probes exercise marks and every refusal kind"
    (!marks > 100 && Hashtbl.length refusal_kinds = 11)
;;

let () =
  test_registered_label ();
  test_exit_offset ();
  test_staleness_and_grace ();
  test_withdrawal_halt ();
  test_corrections ();
  test_validity_and_size ();
  test_missing_legs ();
  test_availability ();
  test_feed_validation ();
  test_ladder ();
  test_generated ();
  if !failures > 0
  then (
    Printf.printf "%d FAILED\n" !failures;
    exit 1)
  else print_endline "all ibit_quotes checks passed"
;;

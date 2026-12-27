(* Wave 21C point-in-time leakage audit (independent review, synthetic fixtures only).

   Each section attacks one timestamp boundary of a module owned by another worker: it
   mutates or adds records known strictly after a decision, places records one tick either
   side of a cutoff, and crosses DST and UTC-day boundaries. Two kinds of result:

   - [check]: an invariant the module claims; a failure fails the suite.
   - [gap]: a reproduced point-in-time gap, reported on the owning PR. It prints [GAP]
     while the gap reproduces and [fixed] once it does not, and never fails the suite, so
     an owner's fix does not break integration. [judgment] marks a spec question rather
     than a defect.

   Findings and PR links: wiki/research/leakage-audit-21c.md. *)

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let gap name reproduced =
  Printf.printf "%s %s\n" (if reproduced then "GAP  " else "fixed") name
;;

let judgment name reproduced =
  Printf.printf "%s %s\n" (if reproduced then "JUDGE" else "fixed") name
;;

(* Deterministic generator: no Random state, so every run sees the same cases. *)
let rng seed =
  let s = ref seed in
  fun bound ->
    s := ((!s * 1103515245) + 12345) land 0x3fffffff;
    (!s lsr 7) mod bound
;;

(* ---------------------------------------------------------------------------------
   1. Hl_flow_shock detector (PR 19): decisions are functions of records known by them.
   --------------------------------------------------------------------------------- *)

module H = Hl_flow_shock

let day_ms = 86_400_000

(* 2026-06-01T14:00:00Z, a Monday, 10:00 ET. *)
let t0 = 1_780_322_400_000

(* The H-1 registered detector. *)
let h1 : H.config =
  { window_ms = 60_000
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

let levels ~best ~step ~usd =
  Array.init 5 (fun i ->
    let p = best +. (step *. float_of_int i) in
    { H.lpx = p; lsz = usd /. 5. /. p })
;;

let book ?(nlev = 5) ~ev ~kn ~bid ~ask () =
  let cut a = Array.sub a 0 nlev in
  H.Book
    { bcoin = "BTC"
    ; bevent_ms = ev
    ; breceipt_ms = kn
    ; bids = cut (levels ~best:99_999. ~step:(-1.) ~usd:bid)
    ; asks = cut (levels ~best:100_001. ~step:1. ~usd:ask)
    ; bsource = H.Archive_book
    }
;;

let trade ~ev ~kn ~tid ~side ~usd =
  H.Trade
    { coin = "BTC"
    ; px = 100_000.
    ; sz = usd /. 100_000.
    ; aggressor = side
    ; event_ms = ev
    ; receipt_ms = kn
    ; tid
    ; tsource = H.Archive_fills
    }
;;

(* Books every second from [t]; $3.2M of buying at [t + 70 s] against $150k of prior
   asks; asks thin to $90k from [t + 75 s]. One shock, decided at [t + 80 s]. *)
let planted t =
  let books =
    List.init 101 (fun i ->
      let at = t + (i * 1_000) in
      let ask = if i >= 75 then 90_000. else 150_000. in
      book ~ev:at ~kn:(Some at) ~bid:150_000. ~ask ())
  in
  books @ [ trade ~ev:(t + 70_000) ~kn:(Some (t + 70_000)) ~tid:7 ~side:H.Buy ~usd:3.2e6 ]
;;

let shocks_to cut shocks = List.filter (fun (s : H.shock) -> s.decision_ms <= cut) shocks

(* Records known strictly after [cut] (from [cut + 1]), of every kind: trades that reuse
   earlier tids under other event times (conflicts), exact repeats, books with fewer than
   five levels, event times long before [cut], and some never known. *)
let later_records r ~cut n =
  List.init n (fun i ->
    let kn = if i < 3 then cut + 1 else cut + 1 + r 200_000 in
    let ev = kn - r 40_000 in
    match r 6 with
    | 0 | 1 ->
      trade
        ~ev
        ~kn:(Some kn)
        ~tid:(1 + r 12)
        ~side:(if r 2 = 0 then H.Buy else H.Sell)
        ~usd:(float_of_int (1 + r 5_000_000))
    | 2 ->
      (* an exact copy of the planted trade, received late *)
      trade ~ev:(t0 + 70_000) ~kn:(Some kn) ~tid:7 ~side:H.Buy ~usd:3.2e6
    | 3 ->
      book
        ~ev
        ~kn:(Some kn)
        ~bid:(float_of_int (1 + r 400_000))
        ~ask:(float_of_int (1 + r 400_000))
        ()
    | 4 -> book ~nlev:4 ~ev ~kn:(Some kn) ~bid:150_000. ~ask:10_000. ()
    | _ -> trade ~ev ~kn:None ~tid:(1 + r 12) ~side:H.Sell ~usd:9e6)
;;

let () =
  let base = planted t0 in
  let shocks, dt = H.detect h1 base in
  check
    "hl: planted fixture gives one shock at t+80s"
    (match shocks with
     | [ s ] -> s.decision_ms = t0 + 80_000 && s.trigger_ms = t0 + 70_000
     | _ -> false);
  check "hl: planted fixture replays cleanly" (H.replay_check (H.new_tally ()) dt = Ok ());
  (* Cuts at the decision, one tick before it, at the trigger and mid-wait. *)
  let cuts = [ t0 + 80_000; t0 + 79_999; t0 + 70_000; t0 + 75_000; t0 + 100_000 ] in
  let r = rng 21 in
  let ok = ref true in
  for trial = 1 to 200 do
    let cut = List.nth cuts (trial mod List.length cuts) in
    let prefix =
      List.filter
        (fun rc ->
           match H.known_ms ~lag_ms:0 rc with
           | Some k -> k <= cut
           | None -> false)
        base
    in
    let expect = shocks_to cut (fst (H.detect h1 base)) in
    let with_later = prefix @ later_records r ~cut (1 + r 30) in
    let got = shocks_to cut (fst (H.detect h1 with_later)) in
    let got_shuffled = shocks_to cut (fst (H.detect h1 (List.rev with_later))) in
    if got <> expect || got_shuffled <> expect then ok := false
  done;
  check
    "hl: 200 random futures (from cut+1, any kind, any order) leave earlier shocks"
    !ok;
  (* A conflicting copy of the planted trade known after the decision cannot recall the
     shock; it invalidates the replay instead (machinery validity, not selection). *)
  let late_conflict =
    trade ~ev:(t0 + 70_001) ~kn:(Some (t0 + 90_000)) ~tid:7 ~side:H.Buy ~usd:3.2e6
  in
  let s2, dt2 = H.detect h1 (base @ [ late_conflict ]) in
  check
    "hl: late tid conflict keeps the earlier shock"
    (shocks_to (t0 + 80_000) s2 = shocks);
  check
    "hl: late tid conflict invalidates the replay"
    (Result.is_error (H.replay_check (H.new_tally ()) dt2));
  (* One tick: the same conflict known at the decision instant does drop the trigger. *)
  let at_decision =
    trade ~ev:(t0 + 70_001) ~kn:(Some (t0 + 79_999)) ~tid:7 ~side:H.Buy ~usd:3.2e6
  in
  check
    "hl: conflict known before the decision drops the pending trigger"
    (fst (H.detect h1 (base @ [ at_decision ])) = [])
;;

(* UTC-midnight reset (H-1 "Reset detector state at UTC midnight"). The same fixture
   straddling 2026-06-02T00:00Z: trigger at 23:59:55, confirmation at 00:00:05. *)
let () =
  let midnight = H.days_of_civil 2026 6 2 * day_ms in
  let t = midnight - 75_000 in
  let shocks, _ = H.detect h1 (planted t) in
  check
    "hl: no shock confirmed after UTC midnight from a trigger raised before it"
    (not
       (List.exists
          (fun (s : H.shock) -> s.trigger_ms < midnight && s.decision_ms >= midnight)
          shocks));
  gap
    "hl/19B: one detector over two UTC days confirms a trigger raised before midnight \
     with a prior book from the previous day (no reset)"
    (List.exists
       (fun (s : H.shock) -> s.trigger_ms < midnight && s.decision_ms >= midnight)
       shocks)
;;

(* ---------------------------------------------------------------------------------
   2. Ibit_admit (PR 24): each confirmation's fate depends only on earlier ones.
   --------------------------------------------------------------------------------- *)

module A = Ibit_admit

let universe days =
  match A.universe days with
  | Ok u -> u
  | Error es -> failwith (String.concat "," (List.map A.universe_error_name es))
;;

let fate rep cid =
  match List.find_opt (fun (a : A.admission) -> a.conf.cid = cid) rep.A.admitted with
  | Some a -> `Admitted (a.session, a.block)
  | None ->
    (match List.find_opt (fun ((c : A.confirmation), _) -> c.cid = cid) rep.A.refused with
     | Some (_, why) -> `Refused why
     | None -> `Missing)
;;

let () =
  let days = List.map (fun d -> H.days_of_civil 2026 6 d) [ 1; 2; 3 ] in
  let u = universe days in
  let r = rng 24 in
  let ok = ref true in
  for _ = 1 to 100 do
    let n = 1 + r 25 in
    let times =
      List.init n (fun _ ->
        let d = List.nth days (r 3) in
        let o = A.session_open_ms d in
        o - 600_000 + r (A.session_close_ms d - o + 1_200_000))
      |> List.sort compare
    in
    let confs =
      List.mapi
        (fun i t ->
           { A.cid = i; decision_ms = t; sign = (if r 3 = 0 then A.Down else A.Up) })
        times
    in
    match A.admit u confs with
    | Error _ -> ok := false
    | Ok full ->
      for m = 0 to n do
        let prefix = List.filteri (fun i _ -> i < m) confs in
        match A.admit u prefix with
        | Error _ -> ok := false
        | Ok part ->
          for cid = 0 to m - 1 do
            if fate part cid <> fate full cid then ok := false
          done
      done
  done;
  check "admit: 100 random streams, every prefix gives the same fates" !ok;
  let d = List.hd days in
  let am = A.block_start_ms d A.Am in
  let c cid off sign = { A.cid; decision_ms = am + off; sign } in
  (match A.admit u [ c 0 1_000 A.Down; c 1 2_000 A.Up; c 2 3_000 A.Up ] with
   | Ok rep ->
     check
       "admit: a Down confirmation does not fill the block"
       (fate rep 1 = `Admitted (d, A.Am) && fate rep 2 = `Refused A.Block_filled)
   | Error _ -> check "admit: Down then Up" false);
  (* Two Up confirmations at one decision instant: the input order picks the admission.
     The detector emits at most one shock per known-time group, so this is not reachable
     from one detector; recorded so a multi-source caller does not rely on it. *)
  let same = [ c 0 5_000 A.Up; c 1 5_000 A.Up ] in
  match A.admit u same, A.admit u (List.rev same) with
  | Ok a, Ok b ->
    judgment
      "admit: equal decision_ms ties are broken by caller input order"
      (fate a 0 <> fate b 0)
  | _ -> check "admit: tie input" false
;;

(* ---------------------------------------------------------------------------------
   3. Ibit_quotes (PR 29): a mark is a function of events known by it.
   --------------------------------------------------------------------------------- *)

module Qe = Ibit_quotes

let price s =
  match Ibit_cost.price_of_string s with
  | Ok p -> p
  | Error e -> failwith (Ibit_cost.price_error_name e)
;;

let quote ?(size = Some 300) b a =
  { Qe.bid = price b; ask = price a; bid_size = size; ask_size = size; executable = true }
;;

let ev ?avail seq at kind = { Qe.seq; event_ms = t0 + at; avail_ms = avail; kind }
let known_now seq at kind = ev ~avail:(t0 + at) seq at kind

let feed evs =
  match Qe.feed evs with
  | Ok f -> f
  | Error es -> failwith (String.concat "," (List.map Qe.feed_error_name es))
;;

let mark evs x = Qe.mark_at Qe.Receipt_causal (feed evs) ~side:Qe.Ask (t0 + x)
let seq_of = Result.map (fun (m : Qe.mark) -> m.quote_seq)

let () =
  let q1 = known_now 1 0 (Qe.Quote (quote "99.99" "100.01")) in
  (* A correction cancelling the quote, dated before the mark, known 1 ms after it. *)
  let corr =
    ev ~avail:(t0 + 1_001) 2 500 (Qe.Correction { target = 1; replacement = None })
  in
  check
    "quotes: correction known 1 ms after the mark is not backdated"
    (seq_of (mark [ q1; corr ] 1_000) = Ok 1
     && mark [ q1; corr ] 1_001 = Error (Qe.Invalidated 2));
  let wd = ev ~avail:(t0 + 1_001) 2 900 Qe.Withdrawal in
  check
    "quotes: withdrawal known 1 ms after the mark is not backdated"
    (seq_of (mark [ q1; wd ] 1_000) = Ok 1 && mark [ q1; wd ] 1_001 = Error Qe.Withdrawn);
  (* An event dated after the mark with no availability cannot refuse the mark. *)
  let undated_future = ev 2 1_001 (Qe.Quote (quote "1.00" "200.00")) in
  check
    "quotes: unknown-availability event dated after the mark is ignored"
    (seq_of (mark [ q1; undated_future ] 1_000) = Ok 1);
  (* Availability earlier than the event time: known at the event time, not before. *)
  let early_avail = ev ~avail:(t0 + 100) 2 800 (Qe.Quote (quote "99.98" "100.02")) in
  check
    "quotes: K = max(event, availability)"
    (seq_of (mark [ q1; early_avail ] 799) = Ok 1
     && seq_of (mark [ q1; early_avail ] 800) = Ok 2);
  check
    "quotes: 2,000 ms age inclusive, 2,001 stale"
    (seq_of (mark [ q1 ] 2_000) = Ok 1 && mark [ q1 ] 2_001 = Error (Qe.Stale 2_001));
  (* The judgment PR 29 flags: a halt dated before the mark, documented as disseminated
     after it, is ignored at the mark, so a fill is labelled while the market was halted
     by event time. The same halt with no availability refuses the mark. Not a leak (using
     it would be), but an executable-fill assumption H-1 forbids ("no assumed fills"). *)
  let halt_late = ev ~avail:(t0 + 1_500) 2 500 Qe.Halt in
  let halt_unknown = ev 2 500 Qe.Halt in
  let late = mark [ q1; halt_late ] 1_000 in
  let unknown = mark [ q1; halt_unknown ] 1_000 in
  check
    "quotes: halt with unknown availability dated before the mark refuses"
    (unknown = Error (Qe.Availability_unknown 2));
  judgment
    "quotes/PR29: halt dated before the entry mark, disseminated after it, still yields \
     a fill at that mark (stricter treatment than for an undocumented halt is inverted)"
    (Result.is_ok late);
  (* Future mutation: rewrite every event known after the mark, and append events dated
     before the mark but known after it. Marks at or before it must not move. *)
  let r = rng 29 in
  let ok = ref true in
  for _ = 1 to 200 do
    let n = 2 + r 20 in
    let evs =
      List.init n (fun i ->
        let seq = i + 1 in
        let at = r 6_000 in
        let avail = if r 8 = 0 then None else Some (t0 + at + r 3_000) in
        let kind =
          match r 7 with
          | 0 -> Qe.Withdrawal
          | 1 -> Qe.Halt
          | 2 -> Qe.Resume
          | _ ->
            let b = 9_990 + r 10 in
            Qe.Quote
              (quote
                 (Printf.sprintf "%d.%02d" (b / 100) (b mod 100))
                 (Printf.sprintf "%d.%02d" ((b + 2) / 100) ((b + 2) mod 100)))
        in
        { Qe.seq; event_ms = t0 + at; avail_ms = avail; kind })
    in
    (* Corrections of earlier quotes, appended in feed order. *)
    let quotes =
      List.filter
        (fun e ->
           match e.Qe.kind with
           | Qe.Quote _ -> true
           | _ -> false)
        evs
    in
    let corrs =
      List.mapi
        (fun i (target : Qe.event) ->
           let at = r 6_000 in
           { Qe.seq = n + 1 + i
           ; event_ms = t0 + at
           ; avail_ms = (if r 8 = 0 then None else Some (t0 + at + r 3_000))
           ; kind =
               Qe.Correction
                 { target = target.seq
                 ; replacement = (if r 2 = 0 then None else Some (quote "99.00" "101.00"))
                 }
           })
        (List.filteri (fun i _ -> i mod 2 = 0) quotes)
    in
    let evs = evs @ corrs in
    let x = t0 + r 7_000 in
    let known_after (e : Qe.event) =
      match e.avail_ms with
      | Some a -> max e.event_ms a > x
      | None -> e.event_ms > x
    in
    let mutate (e : Qe.event) =
      if not (known_after e)
      then e
      else (
        match e.kind with
        | Qe.Quote _ -> { e with kind = Qe.Quote (quote "50.00" "50.01") }
        | Qe.Halt -> { e with kind = Qe.Withdrawal }
        | Qe.Withdrawal -> { e with kind = Qe.Resume }
        | Qe.Resume -> { e with kind = Qe.Halt }
        | Qe.Correction { target; replacement } ->
          { e with
            kind =
              Qe.Correction
                { target
                ; replacement =
                    (match replacement with
                     | None -> Some (quote "1.00" "2.00")
                     | Some _ -> None)
                }
          })
    in
    let last = List.length evs in
    let extra =
      List.init (r 4) (fun i ->
        { Qe.seq = last + 1 + i
        ; event_ms = x - r 3_000
        ; avail_ms = Some (x + 1 + r 2_000)
        ; kind = (if r 2 = 0 then Qe.Halt else Qe.Quote (quote "10.00" "90.00"))
        })
    in
    let f0 = Qe.feed evs
    and f1 = Qe.feed (List.map mutate evs @ extra) in
    match f0, f1 with
    | Ok f0, Ok f1 ->
      List.iter
        (fun y ->
           List.iter
             (fun side ->
                if
                  Qe.mark_at Qe.Receipt_causal f0 ~side y
                  <> Qe.mark_at Qe.Receipt_causal f1 ~side y
                then ok := false)
             [ Qe.Ask; Qe.Bid ])
        [ x; x - 1; x - 2_000 ]
    | _ -> ok := false
  done;
  check
    "quotes: 200 random feeds, rewriting everything known after the mark moves nothing"
    !ok
;;

(* ---------------------------------------------------------------------------------
   4. Ibit_support (PR 26): strict J boundaries.
   --------------------------------------------------------------------------------- *)

let () =
  let u = t0 in
  let j ?(e_b1 = u + 10_000) ?(gap_ms = 70_000) inter =
    Ibit_support.strict_j
      { u; d = u + 12_000; e_b0 = e_b1 - gap_ms; e_b1; intermediate_known = inter }
  in
  check
    "support: J holds with an intermediate known strictly inside (u, d)"
    (j [ u + 1 ] && j [ u + 11_999 ]);
  check
    "support: an intermediate known at u or at d is not inside (u, d)"
    ((not (j [ u ])) && not (j [ u + 12_000 ]));
  check
    "support: confirmation event at u+10s-1ms, or a 69,999 ms gap, fails J"
    ((not (j ~e_b1:(u + 9_999) [ u + 1 ])) && not (j ~gap_ms:69_999 [ u + 1 ]))
;;

(* ---------------------------------------------------------------------------------
   5. F3 decision boundary (PRs 18, 27).
   --------------------------------------------------------------------------------- *)

let date year month day = { F3_input.year; month; day }

let decision session prior =
  match F3_pit.decision_at_1525_et ~session ~prior_close:prior with
  | Ok d -> d
  | Error e -> failwith e
;;

let utc_s (d : F3_input.date) hh mm =
  (H.days_of_civil d.year d.month d.day * 86_400) + (hh * 3600) + (mm * 60)
;;

let () =
  let cases =
    [ date 2026 3 6, date 2026 3 5, 20 (* EST, Friday before the switch *)
    ; date 2026 3 9, date 2026 3 6, 19 (* EDT, first session after 2026-03-08 *)
    ; date 2026 10 30, date 2026 10 29, 19
    ; ( date 2024 11 4
      , date 2024 11 1
      , 20 (* EST after 2024-11-03; 2026-11-02 is protected *) )
    ; date 2024 11 1, date 2024 10 31, 19 (* EDT, Friday before the switch *)
    ; date 2025 10 31, date 2025 10 30, 19
    ; date 2025 11 3, date 2025 10 31, 20
    ]
  in
  check
    "f3: 15:25 ET decision instant across DST changes"
    (List.for_all (fun (s, p, h) -> (decision s p).at = utc_s s h 25) cases)
;;

let entry = List.hd F3_input.frozen_roster
let session = date 2026 6 2
let prior = date 2026 6 1
let good = decision session prior

(* The same session and prior close, but an instant one day later: nothing ties [at] to
   [session], so rows received after the real 15:25 decision are accepted. *)
let shifted = { good with F3_input.at = good.at + 86_400 }

let fund_row received =
  { F3_input.f_ticker = entry.ticker
  ; f_issuer = entry.issuer
  ; f_underlying = entry.underlying
  ; f_lev = entry.lev
  ; net_assets = 1e8
  ; direct_equity = 1e8 *. entry.lev
  ; swaps = []
  ; dating = F3_input.Dated { as_of = prior; effective = session }
  ; received = Some received
  }
;;

let late_issue = function
  | F3_input.Received_after_decision _ | F3_input.Invalid_decision _ -> true
  | _ -> false
;;

let issues d rows =
  match F3_input.check d rows [] with
  | Ok _ -> []
  | Error is -> is
;;

let () =
  let row = fund_row (good.at + 3_600) in
  check
    "f3_input: a row received at 16:25 ET fails the real decision"
    (List.exists late_issue (issues good [ row ]));
  gap
    "f3_input/PR18: decision.at is not checked against decision.session, so a decision \
     instant on the next day admits rows received after the 15:25 ET decision"
    (not (List.exists late_issue (issues shifted [ row ])));
  check
    "f3_input: a decision instant a day after its session is refused"
    (List.exists late_issue (issues shifted []))
;;

let rec_ ?(dating = F3_pit.As_of prior) id known body =
  { F3_pit.id; subject = entry.ticker; dating; known; body }
;;

let holdings ?(direct = 1e8 *. entry.lev) () =
  { F3_pit.issuer = entry.issuer
  ; underlying = entry.underlying
  ; lev = entry.lev
  ; direct_equity = direct
  ; swaps = []
  ; effective = session
  }
;;

let volume id known v =
  { F3_pit.id
  ; subject = entry.underlying
  ; dating = F3_pit.As_of prior
  ; known
  ; body = F3_pit.Value v
  }
;;

let select d ~h ~a ~v = F3_pit.select d ~adv_window:[ prior ] ~holdings:h ~aum:a ~volume:v

let selected_fund (s : F3_pit.selection) =
  List.exists (fun (f : F3_input.fund_input) -> f.f_ticker = entry.ticker) s.funds
;;

let () =
  let early = Some (good.at - 7_200)
  and late = Some (good.at + 3_600) in
  let h = [ rec_ "h1" late (F3_pit.Value (holdings ())) ] in
  let a = [ rec_ "a1" late (F3_pit.Value 1e8) ] in
  gap
    "f3_pit/PR27: select takes the caller's decision.at unchecked, so the same shifted \
     decision selects holdings and AUM received after 15:25 ET"
    ((not (selected_fund (select good ~h ~a ~v:[])))
     && selected_fund (select shifted ~h ~a ~v:[]));
  check
    "f3_pit: a decision instant a day after its session selects nothing"
    (not (selected_fund (select shifted ~h ~a ~v:[])));
  (* Future mutation at the real decision: revisions, retractions, conflicting versions
     and unverified-dated records known from [at + 1] change nothing. *)
  let h0 = [ rec_ "h1" early (F3_pit.Value (holdings ())) ] in
  let a0 = [ rec_ "a1" early (F3_pit.Value 1e8) ] in
  let v0 = [ volume "v1" early 5e9 ] in
  let base = select good ~h:h0 ~a:a0 ~v:v0 in
  let tick = Some (good.at + 1) in
  let futures =
    [ ( "holdings revision"
      , [ rec_ "h2" tick (F3_pit.Value (holdings ~direct:1. ())) ]
      , []
      , [] )
    ; "holdings retraction", [ rec_ "h3" tick F3_pit.Retraction ], [], []
    ; ( "conflicting holdings versions"
      , [ rec_ "h4" tick (F3_pit.Value (holdings ~direct:2. ()))
        ; rec_ "h5" tick (F3_pit.Value (holdings ~direct:3. ()))
        ]
      , []
      , [] )
    ; ( "unverified-dated holdings"
      , [ rec_
            ~dating:(F3_pit.Unverified { claimed = prior; note = "TradeDate D or D+1" })
            "h6"
            tick
            (F3_pit.Value (holdings ()))
        ]
      , []
      , [] )
    ; "AUM retraction", [], [ rec_ "a2" tick F3_pit.Retraction ], []
    ; "volume revision", [], [], [ volume "v2" tick 1. ]
    ; ( "record dated after the prior close"
      , [ rec_ ~dating:(F3_pit.As_of session) "h7" tick (F3_pit.Value (holdings ())) ]
      , []
      , [] )
    ]
  in
  List.iter
    (fun (name, h, a, v) ->
       check
         ("f3_pit: " ^ name ^ " known at decision+1s changes nothing")
         (select good ~h:(h0 @ h) ~a:(a0 @ a) ~v:(v0 @ v) = base))
    futures;
  (* The F3 path had no embargo refusal, unlike Hl_flow_shock, Ibit_admit, Ibit_quotes and
     Thirteenf: a decision inside [2026-11-01, 2027-01-31) was built. *)
  check
    "f3: a decision whose span meets the protected window is refused"
    (Result.is_error
       (F3_pit.decision_at_1525_et
          ~session:(date 2026 11 2)
          ~prior_close:(date 2026 10 30)));
  gap
    "f3_pit/PR18/PR27: a 15:25 ET decision inside the protected window is built and \
     checked without any embargo refusal"
    (Result.is_ok
       (F3_pit.decision_at_1525_et
          ~session:(date 2026 11 16)
          ~prior_close:(date 2026 11 13)))
;;

let () =
  if !failures > 0
  then (
    Printf.printf "%d leakage-audit check(s) failed\n" !failures;
    exit 1)
;;

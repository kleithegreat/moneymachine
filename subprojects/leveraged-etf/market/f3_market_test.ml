(* Tests of the synthetic market and of the one-session decision path over it.
   No value is market data. *)

module M = F3_market
module O = F3_observe
module S = F3_select

let checks = ref 0

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  incr checks
;;

let ok = function
  | Ok x -> x
  | Error _ -> failwith "FAIL unexpected Error"
;;

let adv_sessions = 10

let contract ?(rule = S.Opposing_signs) ?(infeasible = S.Substitute) () =
  ok
    (S.contract
       ~name:"synthetic"
       ~rule
       ~pairs:2
       ~infeasible
       ~abstention:Always_trade
       ~leg_usd:20_000.
       ~max_participation:None
       ~frozen:true)
;;

let config ?(flow = O.Turnover_proxy) ?(contract = contract ()) truth =
  { O.conventions = M.matching_conventions truth
  ; flow
  ; adv_sessions
  ; quote_max_age = 60
  ; execution_max_age = 120
  ; contract
  }
;;

let base = { M.concentrated with sessions = 40 }

let observe ?(cfg = config base.truth) w session =
  ok (O.observe cfg M.calendar ~session (M.archive_for w ~session ~adv_sessions))
;;

let all ?cfg w = List.map (observe ?cfg w) (M.scheduled w ~adv_sessions)
let count p xs = List.length (List.filter p xs)

let decided (t : O.t) =
  match t.stage with
  | Decided d -> Some d
  | _ -> None
;;

let test_deterministic () =
  let a = M.build base
  and b = M.build base
  and longer = M.build { base with sessions = 60 } in
  let last = (M.sessions a).(39) in
  let from = (M.sessions a).(0) in
  let ar w = M.archive w ~from ~upto:last in
  expect "same parameters, same records" (ar a = ar b);
  expect "a longer world keeps every earlier record" (ar a = ar longer);
  expect "another seed differs" (ar a <> ar (M.build { base with seed = 2 }));
  expect
    "no session in the protected window"
    (Array.for_all
       (fun d -> not (F3_input.in_protected_window d))
       (M.sessions (M.build { base with sessions = M.max_sessions })));
  expect "2025 has 250 sessions" (M.max_sessions = 250)
;;

(* With the right assumptions, the published files give back the true books. *)
let test_round_trip () =
  List.iter
    (fun (market_value_is_notional, trade_date_is_close) ->
       let truth = { M.market_value_is_notional; trade_date_is_close } in
       let w = M.build { base with truth; sessions = 16 } in
       let ts = all ~cfg:(config truth) w in
       expect "every session decided" (List.for_all (fun t -> decided t <> None) ts);
       List.iter
         (fun (t : O.t) ->
            let s = Option.get t.scored in
            let close = M.calendar.previous_session t.session in
            List.iter
              (fun (e : F3_input.roster_entry) ->
                 let b = M.book w ~close e.ticker in
                 let a = b.shares_outstanding *. b.nav in
                 let x =
                   List.fold_left
                     (fun acc (k : F3_issuer.swap) ->
                        acc +. k.inception_notional +. k.unrealized)
                     b.direct
                     b.swaps
                 in
                 expect "net assets" (F3_input.net_assets s.checked e.ticker = a);
                 expect
                   "exposure ratio"
                   (Float.abs (F3_input.beta0 s.checked e.ticker -. (x /. a)) < 1e-9);
                 expect "near target" (Float.abs ((x /. a /. e.lev) -. 1.) < 0.01))
              F3_input.frozen_roster)
         ts)
    [ true, true; true, false; false, true; false, false ]
;;

(* Open conventions refuse every session, and stay in the scheduled count. *)
let test_unresolved_conventions () =
  let w = M.build base in
  let cfg = { (config base.truth) with conventions = F3_issuer.unresolved } in
  let ts = all ~cfg w in
  expect "nothing is checked" (List.for_all (fun (t : O.t) -> t.inputs = None) ts);
  let sum =
    F3_feasibility.summarize Screening (List.map (O.to_feasibility Screening) ts)
  in
  expect
    "scheduled and checked stay apart"
    (sum.scheduled = List.length ts && sum.scheduled = 30 && sum.checked_inputs = 0);
  expect "reason" (List.mem_assoc "unverified_dating" sum.reason_counts)
;;

(* A wrong date assumption refuses. A wrong exposure assumption can pass:
   fair value has the right sign often enough, and nothing else checks it. *)
let test_wrong_assumptions () =
  let refused cfg truth =
    let ts = all ~cfg (M.build { base with truth }) in
    count (fun (t : O.t) -> t.inputs = None) ts, List.length ts
  in
  let t = base.truth in
  let next = { t with trade_date_is_close = false } in
  let all_refused (a, b) = a = b in
  expect "date assumed next, truly close" (all_refused (refused (config next) t));
  expect "date assumed close, truly next" (all_refused (refused (config t) next));
  let fair = { t with market_value_is_notional = false } in
  let w = M.build { base with truth = fair } in
  let session = List.nth (M.scheduled w ~adv_sessions) 3 in
  let files = (M.archive_for w ~session ~adv_sessions).files in
  let evidence =
    List.filter_map
      (fun (v : F3_issuer.version) ->
         match v.content with
         | Published (Dx f) -> Some (ok (F3_issuer.dx_evidence f))
         | _ -> None)
      files
  in
  expect
    "shares times price recovers the target in every file"
    (List.for_all
       (fun (e : F3_issuer.dx_evidence) ->
          Float.abs ((e.from_shares_times_price /. e.target) -. 1.) < 0.01)
       evidence);
  expect
    "fair value does not"
    (List.exists
       (fun (e : F3_issuer.dx_evidence) ->
          Float.abs ((e.from_market_value /. e.target) -. 1.) > 0.5)
       evidence);
  (* The roster check looks at the sign only, so one bull fund read at fair
     value plus its stock would pass on its own. *)
  let sign_ok =
    count
      (fun (e : F3_issuer.dx_evidence) -> e.from_market_value *. e.target > 0.)
      evidence
  in
  expect
    "the sign check alone passes most wrong readings"
    (2 * sign_ok > List.length evidence)
;;

let shift (x : 'a O.stamped) by = { x with O.received = Option.map (( + ) by) x.received }

(* Rewrite everything received after its cutoff: change it, drop it, add more. *)
let rewrite_future (d : F3_input.decision) (a : O.archive) : O.archive =
  let b = F3_input.second_mark d in
  let keep cutoff received =
    match received with
    | Some r -> r <= cutoff
    | None -> true
  in
  let split cutoff change xs =
    List.concat_map
      (fun (x : _ O.stamped) -> if keep cutoff x.received then [ x ] else change x)
      xs
  in
  let late_copy cutoff change xs =
    (* a changed copy of every visible record, received one second too late *)
    xs
    @ List.map
        (fun (x : _ O.stamped) -> { (change x) with O.received = Some (cutoff + 1) })
        xs
  in
  let bar (x : O.bar O.stamped) =
    { x with value = { x.value with close = x.value.close *. 3.; dollar_volume = 1. } }
  and quote (x : O.quote O.stamped) =
    { x with value = { x.value with q_price = x.value.q_price *. 0.5 } }
  and trade (x : O.trade O.stamped) =
    { x with value = { x.value with t_shares = x.value.t_shares *. 1e6 } }
  and execution (x : O.execution O.stamped) =
    { x with value = { x.value with halted = true } }
  and actions (x : O.actions O.stamped) =
    { x with
      value =
        { x.value with
          items =
            [ Underlying_split { underlying = "NVDA"; new_shares = 10; old_shares = 1 } ]
        }
    }
  in
  let broken (v : F3_issuer.version) =
    match v.content with
    | Published (Gs f) ->
      { v with content = Published (Gs { f with gs_rows = []; gs_nav = 1. }) }
    | Published (Dx f) ->
      { v with
        content =
          Published
            (Dx
               { f with
                 dx_rows =
                   [ { stock_ticker = "???"
                     ; description = "UNREADABLE"
                     ; shares = nan
                     ; row_price = 0.
                     ; market_value = 0.
                     }
                   ]
               })
      }
    | Withdrawn _ -> v
  in
  { files =
      List.filter (fun (v : F3_issuer.version) -> keep d.at v.received) a.files
      @ List.map
          (fun (v : F3_issuer.version) -> { (broken v) with received = Some (d.at + 1) })
          a.files
  ; bars = late_copy d.at bar (split d.at (fun x -> [ bar x ]) a.bars)
  ; actions = late_copy d.at actions (split d.at (fun _ -> []) a.actions)
  ; quotes = late_copy b quote (split b (fun x -> [ quote x; shift x 5 ]) a.quotes)
  ; trades = late_copy b trade (split b (fun _ -> []) a.trades)
  ; execution = late_copy b execution a.execution
  }
;;

let busy =
  { M.late = 0.003
  ; missing = 0.003
  ; restated = 0.02
  ; restated_late = 0.02
  ; withdrawn = 0.003
  ; quote_gap = 0.03
  ; no_borrow = 0.1
  ; halted = 0.02
  ; late_trade = 0.05
  }
;;

let test_future_invariance () =
  let p =
    { base with
      hazards = busy
    ; seed = 5
    ; creation_fidelity = 0.5
    ; impact = 1.
    ; actions =
        [ 20, Underlying_split { underlying = "NVDA"; new_shares = 4; old_shares = 1 }
        ; 25, Fund_split { ticker = "TSLL"; new_shares = 1; old_shares = 5 }
        ; 30, Cash_dividend { underlying = "AAPL"; usd = 0.25 }
        ]
    }
  in
  let w = M.build p in
  let ds = M.sessions w in
  let full = M.archive w ~from:ds.(0) ~upto:ds.(39) in
  let cfg = config p.truth in
  let stages = Hashtbl.create 4 in
  List.iter
    (fun session ->
       let small = observe ~cfg w session in
       let run a = O.to_tsv (ok (O.observe cfg M.calendar ~session a)) in
       let d =
         ok
           (F3_input.decision_at_1525_et
              ~session
              ~prior_close:(M.calendar.previous_session session))
       in
       let want = O.to_tsv small in
       Hashtbl.replace stages (O.stage_code small.stage) ();
       expect "the full archive changes nothing" (run full = want);
       expect
         "rewriting later records changes nothing"
         (run (rewrite_future d full) = want);
       expect
         "record order changes nothing"
         (run
            { files = List.rev full.files
            ; bars = List.rev full.bars
            ; actions = List.rev full.actions
            ; quotes = List.rev full.quotes
            ; trades = List.rev full.trades
            ; execution = List.rev full.execution
            }
          = want))
    (M.scheduled w ~adv_sessions);
  expect
    "decided, refused and held sessions were all exercised"
    (List.for_all (Hashtbl.mem stages) [ "decided"; "refused"; "held" ]);
  (* Not vacuous: the same edits on visible records do change the result. *)
  let session = List.hd (M.scheduled (M.build base) ~adv_sessions) in
  let w = M.build base in
  let a = M.archive_for w ~session ~adv_sessions in
  let run a = O.to_tsv (ok (O.observe cfg M.calendar ~session a)) in
  let bump (x : O.quote O.stamped) =
    if x.value.q_underlying = "TSLA"
    then { x with value = { x.value with q_price = x.value.q_price *. 1.01 } }
    else x
  in
  expect
    "a visible price matters"
    (run { a with quotes = List.map bump a.quotes } <> run a)
;;

let only hazard = hazard M.no_hazards

let test_hazards () =
  let run h = all (M.build { base with hazards = only h }) in
  let codes (t : O.t) =
    match t.stage with
    | Refused f ->
      List.map (fun g -> List.hd (String.split_on_char '\t' (F3_pit.gap_to_tsv g))) f.gaps
    | Held hs -> List.map O.hold_code hs
    | Decided _ | Unreadable _ -> []
  in
  let seen h code = List.exists (fun t -> List.mem code (codes t)) (run h) in
  expect "late file refuses" (seen (fun h -> { h with late = 0.05 }) "stale_only");
  expect "missing file refuses" (seen (fun h -> { h with missing = 0.05 }) "stale_only");
  expect
    "withdrawn file refuses"
    (seen (fun h -> { h with withdrawn = 0.05 }) "retracted");
  expect
    "missing 15:45 quote holds"
    (seen (fun h -> { h with quote_gap = 0.05 }) "stale_quote");
  expect
    "missing action snapshot holds"
    (seen (fun h -> { h with missing = 0.05 }) "no_action_snapshot");
  let clean = all (M.build base) in
  let same a b = List.map O.to_tsv a = List.map O.to_tsv b in
  expect
    "a correction received in time is used"
    (same clean (run (fun h -> { h with restated = 1. })));
  let wrong = run (fun h -> { h with restated_late = 1. }) in
  expect
    "a correction received late is not"
    (List.for_all (fun t -> decided t <> None) wrong && not (same clean wrong));
  let no_short = run (fun h -> { h with no_borrow = 1. }) in
  expect
    "no borrow anywhere: both books flat, no disagreement"
    (List.for_all
       (fun t ->
          match decided t with
          | Some d -> d.naive = Flat No_opposing_signs && d.disagreement = Same_positions
          | None -> false)
       no_short);
  let w = M.build base in
  let session = List.hd (M.scheduled w ~adv_sessions) in
  let a = M.archive_for w ~session ~adv_sessions in
  let early =
    { a with
      execution =
        List.map
          (fun (x : O.execution O.stamped) -> { (shift x (-3600)) with at = x.at - 3600 })
          a.execution
    }
  in
  expect
    "a borrow answer from 14:44 holds"
    (List.mem
       "stale_execution"
       (codes (ok (O.observe (config base.truth) M.calendar ~session early))));
  let halted = run (fun h -> { h with halted = 1. }) in
  expect
    "halted everywhere: no positions"
    (List.for_all
       (fun t ->
          match decided t with
          | Some d -> d.positions.naive_positions = []
          | None -> false)
       halted)
;;

(* An unadjusted split changes only the structural score. *)
let test_corporate_actions () =
  let day = 20 in
  let split =
    O.Underlying_split { underlying = "NVDA"; new_shares = 4; old_shares = 1 }
  in
  let w = M.build { base with actions = [ day, split ] } in
  let session = (M.sessions w).(day) in
  let a = M.archive_for w ~session ~adv_sessions in
  let run a = ok (O.observe (config base.truth) M.calendar ~session a) in
  let r_a t =
    (List.find
       (fun (l : F3_input.leg) -> l.leg_underlying = "NVDA")
       (Option.get t.O.scored).returns)
      .r_a
  in
  let naive t =
    List.map
      (fun l -> F3_stress.underlying l, F3_stress.naive l)
      (Option.get t.O.scored).legs
  in
  let good = run a in
  expect "adjusted return is ordinary" (Float.abs (r_a good) < 0.2);
  let silent =
    run
      { a with
        actions =
          List.map
            (fun (x : O.actions O.stamped) ->
               { x with value = { x.value with items = [] } })
            a.actions
      }
  in
  expect "a snapshot that omits the split moves R_a to about -75%" (r_a silent < -0.6);
  expect "and leaves the naive scores alone" (naive good = naive silent);
  (match (run { a with actions = [] }).stage with
   | Held [ No_action_snapshot ] -> expect "no snapshot holds" true
   | _ -> expect "no snapshot holds" false);
  let twice =
    List.map
      (fun (x : O.actions O.stamped) ->
         { x with
           value =
             { x.value with
               items = split :: [ Cash_dividend { underlying = "NVDA"; usd = 1. } ]
             }
         })
      a.actions
  in
  (match (run { a with actions = twice }).stage with
   | Held [ Ambiguous_action "NVDA" ] -> expect "two actions on one name hold" true
   | _ -> expect "two actions on one name hold" false);
  (* A fund split must not change the dollar flow proxy. *)
  let flow p =
    let w = M.build p in
    let t = observe w (M.sessions w).(day) in
    (List.assoc "TSLL" (Option.get t.scored).innovations).df
  in
  let plain = flow base
  and after =
    flow
      { base with
        actions = [ day, Fund_split { ticker = "TSLL"; new_shares = 1; old_shares = 5 } ]
      }
  in
  expect "fund split leaves the flow proxy" (Float.abs ((after /. plain) -. 1.) < 0.01)
;;

(* Repeated, corrected and cancelled trades must not add flow silently. *)
let test_trade_reports () =
  let w = M.build base in
  let sessions = M.scheduled w ~adv_sessions in
  let session = List.nth sessions 3 in
  let a = M.archive_for w ~session ~adv_sessions in
  let d =
    ok
      (F3_input.decision_at_1525_et
         ~session
         ~prior_close:(M.calendar.previous_session session))
  in
  let b = F3_input.second_mark d in
  let run ?(cfg = config base.truth) trades =
    ok (O.observe cfg M.calendar ~session { a with trades })
  in
  let want = O.to_tsv (run a.trades) in
  let same name ts = expect name (O.to_tsv (run ts) = want) in
  let holds name problem ticker ts =
    match (run ts).stage with
    | Held [ Unsupported_trade x ] ->
      expect name (x.problem = problem && x.ticker = ticker)
    | _ -> expect name false
  in
  let find ~before ticker =
    List.find
      (fun (x : O.trade O.stamped) -> x.value.t_ticker = ticker && x.at < before)
      (List.rev a.trades)
  in
  let late_trade = find ~before:b "TSLL" in
  let early_trade = find ~before:d.at "TSLL" in
  expect "one trade on each side of 15:25" (late_trade.at > d.at && early_trade.at < d.at);
  let again ?(by = 5) (x : O.trade O.stamped) = shift x by in
  let revise ?at ?(received = Some (b - 1)) t_report (x : O.trade O.stamped) =
    { O.at = Option.value at ~default:(b - 2)
    ; received
    ; value = { x.value with t_id = x.value.t_id ^ ":report"; t_report }
    }
  in
  let edit f (x : O.trade O.stamped) = { (again x) with O.value = f x.value } in
  (* Exact repeats *)
  same "one late trade repeated" (again late_trade :: a.trades);
  expect
    "the early repeat arrives between the two marks"
    (let r = Option.get (again ~by:600 early_trade).received in
     r > d.at && r < b);
  same "one early trade repeated after 15:25" (again ~by:600 early_trade :: a.trades);
  same "every trade repeated" (a.trades @ List.map again a.trades);
  same "every trade repeated, repeats first" (List.map again a.trades @ a.trades);
  same "a repeat with no receipt time" ({ late_trade with received = None } :: a.trades);
  (* Corrections and cancellations *)
  List.iter
    (fun (x : O.trade O.stamped) ->
       let id = x.value.t_id in
       holds
         "a correction holds"
         "correction"
         "TSLL"
         (revise (Correction_of id) (edit (fun v -> { v with t_shares = 1. }) x)
          :: a.trades);
       holds
         "a cancellation holds"
         "cancellation"
         "TSLL"
         (revise (Cancellation_of id) x :: a.trades);
       holds
         "a cancellation with no receipt time holds"
         "cancellation"
         "TSLL"
         (revise ~received:None (Cancellation_of id) x :: a.trades);
       holds
         "a cancellation filed under another ticker holds"
         "cancellation"
         "OTHER"
         (revise
            (Cancellation_of id)
            { x with value = { x.value with t_ticker = "OTHER" } }
          :: a.trades);
       same
         "a cancellation received after 15:45 changes nothing"
         (revise ~received:(Some (b + 1)) (Cancellation_of id) x :: a.trades);
       same
         "a correction received after 15:45 changes nothing"
         (revise ~received:(Some (b + 1)) (Correction_of id) x :: a.trades))
    [ early_trade; late_trade ];
  holds
    "a cancellation of a trade never seen holds"
    "cancellation"
    "TSLL"
    (revise (Cancellation_of "unknown") late_trade :: a.trades);
  (* A second report of one identity that differs, with no correction flag *)
  let changed =
    [ "size", edit (fun v -> { v with t_shares = v.t_shares +. 100. }) late_trade
    ; "price", edit (fun v -> { v with t_price = v.t_price *. 0.9 }) late_trade
    ; "time", { (again late_trade) with at = late_trade.at + 1 }
    ; "time before the open", { (again late_trade) with at = late_trade.at - (7 * 3600) }
    ]
  in
  List.iter
    (fun (what, x) ->
       holds ("a re-report with another " ^ what) "reused_identity" "TSLL" (x :: a.trades);
       holds
         ("a re-report with another " ^ what ^ ", listed last")
         "reused_identity"
         "TSLL"
         (a.trades @ [ x ]);
       same
         ("a late re-report with another " ^ what)
         ({ x with received = Some (b + 1) } :: a.trades))
    changed;
  holds
    "a re-report with no receipt time"
    "reused_identity"
    "TSLL"
    ({ (List.assoc "size" changed) with received = None } :: a.trades);
  let elsewhere = edit (fun v -> { v with t_ticker = "NVDL" }) late_trade in
  let both_named ts =
    (run ts).stage
    = Held
        (List.map
           (fun ticker -> O.Unsupported_trade { ticker; problem = "reused_identity" })
           [ "NVDL"; "TSLL" ])
  in
  expect
    "one identity on two funds names both, in any order"
    (both_named (elsewhere :: a.trades)
     && both_named (a.trades @ [ elsewhere ])
     && both_named (shift elsewhere (-5) :: a.trades));
  (* Malformed prints *)
  let odd name problem f = holds name problem "TSLL" (edit f late_trade :: a.trades) in
  odd "no identity" "no_identity" (fun v -> { v with t_id = " " });
  odd "a negative size" "price_or_size" (fun v ->
    { v with t_id = "x"; t_shares = -.v.t_shares });
  odd "a size of zero" "price_or_size" (fun v -> { v with t_id = "x"; t_shares = 0. });
  odd "a price that is not a number" "price_or_size" (fun v ->
    { v with t_id = "x"; t_price = nan });
  (* What must not hold *)
  same
    "a cancellation in a fund outside the roster"
    (revise
       (Cancellation_of "elsewhere")
       { late_trade with value = { late_trade.value with t_ticker = "OTHER" } }
     :: a.trades);
  same
    "an identity used again the day before"
    ({ O.at = late_trade.at - 86400
     ; received = Some (late_trade.at - 86400)
     ; value = { late_trade.value with t_shares = 7. }
     }
     :: a.trades);
  same
    "a cancellation the day before"
    (revise
       ~at:(b - 86400)
       ~received:(Some (b - 86400))
       (Cancellation_of late_trade.value.t_id)
       late_trade
     :: a.trades);
  let zero ts = run ~cfg:(config ~flow:O.Zero_flow base.truth) ts in
  expect
    "without the proxy no trade report matters"
    (O.to_tsv (zero a.trades)
     = O.to_tsv
         (zero (revise (Cancellation_of late_trade.value.t_id) late_trade :: a.trades)));
  (* The limit: two identities are two trades. *)
  let flow t = (List.assoc "TSLL" (Option.get t.O.scored).innovations).df in
  let renamed =
    List.map
      (fun (x : O.trade O.stamped) ->
         { x with value = { x.value with t_id = x.value.t_id ^ "'" } })
      a.trades
  in
  expect
    "the same tape under new identities doubles the flow"
    (Float.abs ((flow (run (a.trades @ renamed)) /. flow (run a.trades)) -. 2.) < 1e-9)
;;

(* The diagnostics layer counts the same disagreements. *)
let test_feasibility_agrees () =
  let actionable = ref 0 in
  List.iter
    (fun (seed, rule) ->
       let w = M.build { base with seed; hazards = busy } in
       let ts = all ~cfg:(config ~contract:(contract ~rule ()) base.truth) w in
       let sum =
         F3_feasibility.summarize Screening (List.map (O.to_feasibility Screening) ts)
       in
       let ds = List.filter_map decided ts in
       (* The same books on returns with no receipt time: nothing counts. *)
       List.iter
         (fun (t : O.t) ->
            match t.scored with
            | None -> ()
            | Some s ->
              let untimed =
                List.map
                  (fun (l : F3_input.leg) ->
                     F3_stress.of_checked
                       s.checked
                       ~innov:
                         (List.filter
                            (fun (k, _) ->
                               (F3_input.fund s.checked k).cf_underlying
                               = l.leg_underlying)
                            s.innovations)
                       l)
                  s.returns
              in
              (match S.decide t.config.contract s.markets untimed with
               | Error _ -> ()
               | Ok d ->
                 expect
                   "untimed returns give no executable disagreement"
                   (not (S.executable_disagreement d || S.robust_disagreement d))))
         ts;
       actionable := !actionable + sum.actionable;
       expect "scheduled" (sum.scheduled = List.length ts);
       expect "checked" (sum.checked_inputs = count (fun (t : O.t) -> t.inputs <> None) ts);
       expect "actionable" (sum.actionable = count S.executable_disagreement ds);
       expect "robust" (sum.shock_robust = count S.robust_disagreement ds);
       expect
         "never synthetic provenance"
         (sum.synthetic_certificates = sum.scheduled - sum.resolved))
    [ 3, S.Opposing_signs; 4, Rank_extremes ];
  expect "disagreements were exercised" (!actionable > 5)
;;

let () =
  test_deterministic ();
  test_round_trip ();
  test_unresolved_conventions ();
  test_wrong_assumptions ();
  test_future_invariance ();
  test_hazards ();
  test_corporate_actions ();
  test_trade_reports ();
  test_feasibility_agrees ();
  Printf.printf "f3_market: %d checks passed\n" !checks
;;

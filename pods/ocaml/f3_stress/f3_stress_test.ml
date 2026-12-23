(* Synthetic tests for the F3 stress certificate. Dates are 2025 placeholders,
   outside the protected forward window; no fixture is real data. *)

open F3_stress

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  Printf.printf "  ok %s\n" name
;;

let expect_eq name show got want =
  if got <> want
  then failwith (Printf.sprintf "FAIL %s: got %s want %s" name (show got) (show want));
  Printf.printf "  ok %s\n" name
;;

let close a b = Float.abs (a -. b) <= 1e-15
let bp = 1e-4
let fund t lev a0 = { F3_reset.ticker = t; lev; a0; beta0 = lev }

(* The brief's synthetic pair: one +2 fund per underlying, $100M AUM, $1B ADV,
   beta0 = L, R_a = 0; X late -10 bp with +flow, Y late +10 bp with -flow. *)
let pair ?(rx = -10. *. bp) ?(ry = 10. *. bp) flow =
  let leg u t r f =
    synthetic
      ~underlying:u
      ~adv:1e9
      ~r_a:0.
      ~r_late:r
      ~innov:[ t, { F3_reset.dm = 0.; df = f; dk = 0. } ]
      [ fund t 2. 1e8 ]
  in
  leg "X" "XU" rx flow, leg "Y" "YU" ry (-.flow)
;;

let x_over_y =
  { frozen = false
  ; positions = None
  ; selector = "fixture"
  ; comparisons = [ { above = "X"; below = "Y" } ]
  }
;;

let only_outcome c =
  match c.status with
  | Evaluated [ o ] -> o
  | _ -> failwith "expected exactly one evaluated comparison"
;;

(* All 2^n corners of the independent +/-1% AUM box, applied fund by fund. *)
let corner_minimum ~adv ~ds_hat_x ~funds_x ~ds_hat_y ~funds_y =
  let corners funds =
    List.fold_left
      (fun acc (f : F3_reset.fund) ->
         List.concat_map (fun e -> [ e @ [ 0.01 *. f.a0 ]; e @ [ -0.01 *. f.a0 ] ]) acc)
      [ [] ]
      funds
  in
  List.fold_left
    (fun acc ex ->
       List.fold_left
         (fun acc ey ->
            Float.min
              acc
              (F3_reset.stressed ~adv ~ds_hat:ds_hat_x funds_x ex
               -. F3_reset.stressed ~adv ~ds_hat:ds_hat_y funds_y ey))
         acc
         (corners funds_y))
    infinity
    (corners funds_x)
;;

(* Counterexamples reproduced on the raw arithmetic before the certificate. *)
let test_raw_hazards () =
  (* 1. Rank change is not a rank disagreement: at +/-$1.1M the naive and
     structural orders differ, so q_rank counts full disagreement, but the
     worst-case gap is exactly zero. *)
  let x, y = pair 1.1e6 in
  expect "raw: naive ranks Y above X" (naive y > naive x);
  expect "raw: structural ranks X above Y" (delta_s x > delta_s y);
  expect
    "raw: q_rank counts the pair as full disagreement"
    (F3_reset.q_rank [ naive x; naive y ] [ delta_s x; delta_s y ] = 1.);
  expect
    "raw: worst-case gap at +/-$1.1M is exactly zero"
    (delta_s x -. delta_s y -. (stress_radius x +. stress_radius y) = 0.);
  (* 2. A raw float [>] certifies an exact tie. Same shape at $3B ADV: late
     -1 bp / +2 bp, flows +/-$1.015M. In exact arithmetic dS_X - dS_Y =
     4e6/3e9 = J_X + J_Y; in floats the residue is about +2e-19. *)
  let leg3 u t r f =
    synthetic
      ~underlying:u
      ~adv:3e9
      ~r_a:0.
      ~r_late:r
      ~innov:[ t, { F3_reset.dm = 0.; df = f; dk = 0. } ]
      [ fund t 2. 1e8 ]
  in
  let x = leg3 "X" "XU" (-1. *. bp) 1.015e6
  and y = leg3 "Y" "YU" (2. *. bp) (-1.015e6) in
  let residue = delta_s x -. delta_s y -. (stress_radius x +. stress_radius y) in
  expect
    "raw: exact tie leaves a positive rounding residue"
    (residue > 0. && residue < 1e-18);
  expect
    "raw: F3_reset.rank_survives certifies the exact tie (hazard reproduced)"
    (F3_reset.rank_survives
       ~ds_x:(delta_s x)
       ~j_x:(stress_radius x)
       ~ds_y:(delta_s y)
       ~j_y:(stress_radius y));
  let o = only_outcome (certify (Some x_over_y) [ x; y ]) in
  expect_eq "certificate: exact tie is within guard" verdict_code o.verdict Within_guard;
  expect "certificate: guard covers the residue" (Float.abs o.worst_gap <= o.guard)
;;

let test_brief_pair () =
  let x, y = pair 1.5e6 in
  expect "1.5M: dS_X = +28 bp ADV" (close (delta_s x) (28. *. bp));
  expect "1.5M: dS_Y = -28 bp ADV" (close (delta_s y) (-28. *. bp));
  expect "1.5M: J = 20 bp ADV per leg" (close (stress_radius x) (20. *. bp));
  expect
    "1.5M: naive X = -2 bp, Y = +2 bp"
    (close (naive x) (-2. *. bp) && close (naive y) (2. *. bp));
  let c = certify (Some x_over_y) [ x; y ] in
  let o = only_outcome c in
  expect "1.5M: worst-case gap = 16 bp ADV" (close o.worst_gap (16. *. bp));
  (* The closed form equals brute force over every independent corner. *)
  let brute =
    corner_minimum
      ~adv:1e9
      ~ds_hat_x:(delta_s x)
      ~funds_x:[ fund "XU" 2. 1e8 ]
      ~ds_hat_y:(delta_s y)
      ~funds_y:[ fund "YU" 2. 1e8 ]
  in
  expect "1.5M: closed form matches corner enumeration" (close brute o.worst_gap);
  expect_eq "1.5M: survives" verdict_code o.verdict Survives;
  expect_eq "1.5M: naive disagrees" rank_change_code o.rank_change Rank_change;
  expect "1.5M: rank disagreement" o.rank_disagreement;
  expect "1.5M: count = 1" (rank_disagreements c = 1);
  expect
    "1.5M: unfrozen selector without positions is not executable"
    (c.execution = Execution_unresolved [ Selector_not_frozen; No_positions ]);
  expect "1.5M: all selected comparisons survive" (all_survive c);
  expect "1.5M: guard is negligible against the gap" (o.guard < 1e-12 *. o.worst_gap);
  expect "1.5M: certificate is labelled synthetic" (c.provenance = Synthetic);
  expect
    "1.5M: synthetic note is carried"
    (List.mem "synthetic legs: not evidence of a real pass" c.notes);
  (* At +/-$1.1M the rank change persists but the worst-case gap is zero. *)
  let x, y = pair 1.1e6 in
  let c = certify (Some x_over_y) [ x; y ] in
  let o = only_outcome c in
  expect "1.1M: worst-case gap is zero" (o.worst_gap = 0.);
  expect_eq
    "1.1M: equality is within guard, not a pass"
    verdict_code
    o.verdict
    Within_guard;
  expect_eq "1.1M: rank change still present" rank_change_code o.rank_change Rank_change;
  expect "1.1M: rank change alone is not a rank disagreement" (not o.rank_disagreement);
  expect "1.1M: no rank disagreement" (rank_disagreements c = 0);
  expect "1.1M: certificate does not pass" (not (all_survive c));
  (* Selecting the naive direction instead fails outright. *)
  let x, y = pair 1.5e6 in
  let o =
    only_outcome
      (certify
         (Some
            { frozen = false
            ; positions = None
            ; selector = "fixture"
            ; comparisons = [ { above = "Y"; below = "X" } ]
            })
         [ x; y ])
  in
  expect_eq "1.5M: naive direction Y over X fails" verdict_code o.verdict Fails;
  expect_eq
    "1.5M: naive direction agrees with naive"
    rank_change_code
    o.rank_change
    No_rank_change;
  expect "1.5M: Y over X worst gap = -96 bp" (close o.worst_gap (-96. *. bp))
;;

(* Flow sweep around the boundary: monotone and strict at the tie. *)
let test_flow_sweep () =
  let verdict f =
    (only_outcome
       (certify
          (Some x_over_y)
          (let x, y = pair f in
           [ x; y ])))
      .verdict
  in
  expect_eq "1.0M fails" verdict_code (verdict 1.0e6) Fails;
  expect_eq "1.1M within guard" verdict_code (verdict 1.1e6) Within_guard;
  expect_eq "1.2M survives" verdict_code (verdict 1.2e6) Survives;
  (* A one-dollar margin is far outside the guard. *)
  expect_eq "1.1M + $1 survives" verdict_code (verdict (1.1e6 +. 1.)) Survives;
  expect_eq "1.1M - $1 fails" verdict_code (verdict (1.1e6 -. 1.)) Fails
;;

let test_selector () =
  let x, y = pair 1.5e6 in
  let c = certify None [ x; y ] in
  expect "no selector is unresolved" (c.status = Unresolved Missing_selector);
  expect "no selector never passes" (not (all_survive c));
  expect "no selector has no rank disagreement" (rank_disagreements c = 0);
  expect
    "no selector leaves execution unresolved"
    (c.execution = Execution_unresolved [ No_selector ]);
  expect_eq
    "missing selector renders"
    Fun.id
    (match c.status with
     | Unresolved u -> unresolved_to_tsv u
     | _ -> "")
    "missing_selector";
  let c =
    certify
      (Some { frozen = false; positions = None; selector = "s1"; comparisons = [] })
      [ x; y ]
  in
  expect "empty selection is unresolved" (c.status = Unresolved (Empty_selection "s1"));
  expect "empty selection never passes" (not (all_survive c));
  (* Only the contract's comparisons are evaluated, in contract order. *)
  let z =
    synthetic ~underlying:"Z" ~adv:1e9 ~r_a:0. ~r_late:(50. *. bp) [ fund "ZU" 2. 1e8 ]
  in
  let sel =
    { frozen = false
    ; positions = None
    ; selector = "s2"
    ; comparisons = [ { above = "Z"; below = "Y" }; { above = "X"; below = "Y" } ]
    }
  in
  (match (certify (Some sel) [ z; y; x ]).status with
   | Evaluated [ a; b ] ->
     expect "contract order kept" (a.comparison.above = "Z" && b.comparison.above = "X");
     expect_eq "Z over Y fails" verdict_code a.verdict Fails
   | _ -> failwith "FAIL expected two outcomes");
  expect
    "one failing comparison fails the selection"
    (not (all_survive (certify (Some sel) [ x; y; z ])));
  let issues sel legs =
    match (certify (Some sel) legs).status with
    | Invalid is -> List.map issue_to_tsv is
    | _ -> []
  in
  expect_eq
    "unknown leg"
    (String.concat "; ")
    (issues
       { frozen = false
       ; positions = None
       ; selector = "s"
       ; comparisons = [ { above = "X"; below = "Q" } ]
       }
       [ x; y ])
    [ "unknown_leg\tQ" ];
  expect_eq
    "self comparison"
    (String.concat "; ")
    (issues
       { frozen = false
       ; positions = None
       ; selector = "s"
       ; comparisons = [ { above = "X"; below = "X" } ]
       }
       [ x; y ])
    [ "self_comparison\tX" ];
  expect_eq
    "duplicate comparison"
    (String.concat "; ")
    (issues
       { frozen = false
       ; positions = None
       ; selector = "s"
       ; comparisons = [ { above = "X"; below = "Y" }; { above = "X"; below = "Y" } ]
       }
       [ x; y ])
    [ "duplicate_comparison\tX\tY" ];
  expect_eq
    "contradictory comparison"
    (String.concat "; ")
    (issues
       { frozen = false
       ; positions = None
       ; selector = "s"
       ; comparisons = [ { above = "X"; below = "Y" }; { above = "Y"; below = "X" } ]
       }
       [ x; y ])
    [ "contradictory_comparison\tX\tY" ];
  (* The report does not depend on comparison order; the refusal is the same. *)
  let contra cs =
    let sel = { frozen = false; positions = None; selector = "s"; comparisons = cs } in
    issues sel [ x; y ], (certify (Some sel) [ x; y ]).status
  in
  let xy = { above = "X"; below = "Y" }
  and yx = { above = "Y"; below = "X" } in
  expect "contradictory pair is order-independent" (contra [ yx; xy ] = contra [ xy; yx ]);
  let dup = contra [ xy; xy; yx ] in
  expect
    "contradictory pair with a duplicate is order-independent"
    (List.for_all (fun cs -> contra cs = dup) [ [ xy; yx; xy ]; [ yx; xy; xy ] ]);
  expect
    "contradictory pair is still refused"
    (match snd (contra [ yx; xy ]) with
     | Invalid _ -> true
     | _ -> false);
  expect_eq
    "duplicate leg and blank selector, sorted"
    (String.concat "; ")
    (issues
       { frozen = false
       ; positions = None
       ; selector = " "
       ; comparisons = [ { above = "X"; below = "Y" } ]
       }
       [ x; y; x ])
    [ "blank_selector"; "duplicate_leg\tX" ];
  (* Issue order does not depend on leg or comparison order. *)
  let bad =
    { frozen = false
    ; positions = None
    ; selector = "s"
    ; comparisons = [ { above = "Q"; below = "X" }; { above = "Y"; below = "R" } ]
    }
  in
  expect "issues independent of leg order" (issues bad [ x; y ] = issues bad [ y; x ]);
  expect
    "issues independent of comparison order"
    (issues bad [ x; y ]
     = issues { bad with comparisons = List.rev bad.comparisons } [ x; y ])
;;

let test_synthetic_validation () =
  let rejects name f =
    expect
      name
      (match f () with
       | _ -> false
       | exception Invalid_argument _ -> true)
  in
  let mk ?(adv = 1e9) ?(r_late = bp) ?(innov = []) funds () =
    synthetic ~underlying:"X" ~adv ~r_a:0. ~r_late ~innov funds
  in
  rejects "empty fund list" (mk []);
  rejects "zero ADV" (mk ~adv:0. [ fund "A" 2. 1e8 ]);
  rejects "NaN ADV" (mk ~adv:Float.nan [ fund "A" 2. 1e8 ]);
  rejects "non-finite return" (mk ~r_late:Float.infinity [ fund "A" 2. 1e8 ]);
  rejects "non-positive AUM" (mk [ fund "A" 2. 0. ]);
  rejects "duplicate ticker" (mk [ fund "A" 2. 1e8; fund "A" (-1.) 1e8 ]);
  rejects
    "innovation for unknown ticker"
    (mk ~innov:[ "B", F3_reset.no_innovation ] [ fund "A" 2. 1e8 ]);
  rejects
    "duplicate innovation"
    (mk
       ~innov:[ "A", F3_reset.no_innovation; "A", F3_reset.no_innovation ]
       [ fund "A" 2. 1e8 ]);
  rejects
    "non-finite innovation"
    (mk ~innov:[ "A", { F3_reset.dm = Float.nan; df = 0.; dk = 0. } ] [ fund "A" 2. 1e8 ])
;;

(* Multi-fund legs: independence means every fund takes its own adverse sign. *)
let test_independent_funds () =
  let fx = [ fund "XU" 2. 1e8; fund "XD" (-1.) 6e7 ]
  and fy = [ fund "YU" 2. 4e7; fund "YD" (-1.) 2e7; fund "YZ" (-2.) 1e7 ] in
  let innov =
    [ "XU", { F3_reset.dm = 0.; df = 9e5; dk = 0. }
    ; "YD", { F3_reset.dm = 1e4; df = -3e5; dk = 2e4 }
    ]
  in
  let x =
    synthetic
      ~underlying:"X"
      ~adv:2e9
      ~r_a:(-0.003)
      ~r_late:(-7. *. bp)
      ~innov:(List.filter (fun (t, _) -> t.[0] = 'X') innov)
      fx
  and y =
    synthetic
      ~underlying:"Y"
      ~adv:2e9
      ~r_a:0.004
      ~r_late:(13. *. bp)
      ~innov:(List.filter (fun (t, _) -> t.[0] = 'Y') innov)
      fy
  in
  let o = only_outcome (certify (Some x_over_y) [ x; y ]) in
  let brute =
    corner_minimum
      ~adv:2e9
      ~ds_hat_x:(delta_s x)
      ~funds_x:fx
      ~ds_hat_y:(delta_s y)
      ~funds_y:fy
  in
  expect "multi-fund: closed form matches all 32 corners" (close brute o.worst_gap);
  expect
    "multi-fund: J sums |L| A0 per fund"
    (close (stress_radius y) (0.01 *. (8e7 +. 2e7 +. 2e7) /. 2e9))
;;

(* Checked path: PR 18's boundary feeds the certificate. *)
let session = { F3_input.year = 2025; month = 7; day = 23 }
let prior_close = { F3_input.year = 2025; month = 7; day = 22 }
let at = 1753298700 (* 2025-07-23 15:25 EDT *)
let known = { first = at; late = at + 1200 }

let check_input ?(decision = { F3_input.session; prior_close; at }) ~a0 ~adv () =
  let open F3_input in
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
    ; net_assets = a0
    ; direct_equity = 0.
    ; swaps = [ { field; amount = e.lev *. a0 } ]
    ; dating = Dated { as_of = prior_close; effective = session }
    ; received = Some (at - 3600)
    }
  in
  let advs =
    List.map
      (fun u ->
         { adv_underlying = u
         ; adv
         ; adv_window_end = prior_close
         ; adv_received = Some (at - 3600)
         })
      roster_underlyings
  in
  check decision (List.map row frozen_roster) advs
;;

let checked ~a0 ~adv =
  match check_input ~a0 ~adv () with
  | Ok c -> c
  | Error _ -> failwith "FAIL fixture should check"
;;

(* PR 18's check refuses a decision not at 15:25 ET on its session date and
   one touching the protected window. Those are refusals carried in the
   certificate, not exceptions. The window dates below are synthetic labels
   on the fixture; no data from the window is read. *)
let test_returns_known () =
  let c = checked ~a0:1. ~adv:1. in
  let run ?known ?(x = 0.09) () =
    let up, down = if x > 0. then "TSLA", "COIN" else "COIN", "TSLA" in
    let leg u r =
      of_checked ?known c { F3_input.leg_underlying = u; r_a = 0.; r_late = r }
    in
    certify
      (Some
         { selector = "picked after the fact"
         ; frozen = true
         ; comparisons = [ { above = up; below = down } ]
         ; positions =
             Some { naive_positions = [ down, 1 ]; structural_positions = [ up, 1 ] }
         })
      [ leg "TSLA" x; leg "COIN" (-.x) ]
  in
  let unresolved why r = r.execution = Execution_unresolved [ why "COIN"; why "TSLA" ]
  and untimed u = Returns_untimed u
  and late u = Returns_late u in
  (* Red team 23N: either order certified as executable [checked]. *)
  expect
    "hindsight returns without a receipt never certify an execution"
    (List.for_all (fun x -> unresolved untimed (run ~x ())) [ 0.09; -0.09 ]);
  expect "returns known in time certify" ((run ~known ()).execution = Executable);
  expect
    "a 15:25 return received one second late is refused"
    (unresolved late (run ~known:{ known with first = at + 1 } ()));
  expect
    "a 15:45 return received one second late is refused"
    (unresolved late (run ~known:{ known with late = at + 1201 } ()));
  expect "comparisons are still reported" (all_survive (run ()))
;;

let test_input_refusals () =
  let leg u r = { F3_input.leg_underlying = u; r_a = 0.; r_late = r *. bp } in
  let builders =
    [ (fun c -> of_checked ~known c (leg "AAPL" 10.))
    ; (fun c -> of_checked ~known c (leg "COIN" (-10.)))
    ]
  in
  let sel =
    { frozen = true
    ; positions = None
    ; selector = "fixture"
    ; comparisons = [ { above = "AAPL"; below = "COIN" } ]
    }
  in
  expect
    "fixture decision is the one F3_input builds"
    (F3_input.decision_at_1525_et ~session ~prior_close
     = Ok { F3_input.session; prior_close; at });
  let ok = certify_check (Some sel) (check_input ~a0:1e8 ~adv:1e9 ()) builders in
  expect
    "valid decision evaluates"
    (match ok.status with
     | Evaluated _ -> true
     | _ -> false);
  expect_eq "valid decision is checked" provenance_code ok.provenance Checked;
  let refused name decision =
    let input = check_input ~decision ~a0:1e8 ~adv:1e9 () in
    expect (name ^ ": check refuses") (Result.is_error input);
    let run sel =
      match certify_check sel input builders with
      | c -> Some c
      | exception _ -> None
    in
    (match run (Some sel) with
     | None -> expect (name ^ ": refusal does not raise") false
     | Some c ->
       expect
         (name ^ ": refusal is unresolved and names invalid_decision")
         (match c.status with
          | Unresolved (Input_refused (_ :: _ as is)) ->
            List.exists (fun i -> String.starts_with ~prefix:"invalid_decision" i) is
          | _ -> false);
       expect
         (name ^ ": refusal is never executable")
         (c.execution = Execution_unresolved [ No_positions; Comparisons_unevaluated ]);
       expect (name ^ ": refusal is not checked") (c.provenance = Synthetic);
       expect
         (name ^ ": refusal renders")
         (String.starts_with
            ~prefix:"execution_unresolved [synthetic]"
            (certificate_execution_to_tsv c)));
    match run None with
    | Some { status = Unresolved (Input_refused _); _ } ->
      expect (name ^ ": refusal outranks a missing selector") true
    | _ -> expect (name ^ ": refusal outranks a missing selector") false
  in
  refused "15:26 ET" { F3_input.session; prior_close; at = at + 60 };
  refused
    "15:25 ET on the wrong session"
    { F3_input.session; prior_close; at = at + 86400 };
  let w_session = { F3_input.year = 2026; month = 11; day = 2 }
  and w_prior = { F3_input.year = 2026; month = 10; day = 30 } in
  expect "window session is protected" (F3_input.in_protected_window w_session);
  refused
    "decision in the protected window"
    { F3_input.session = w_session
    ; prior_close = w_prior
    ; at = 1793651100 (* 2026-11-02 15:25 EST *)
    }
;;

let test_checked_path () =
  let c = checked ~a0:1e8 ~adv:1e9 in
  (* AAPL (+2 and -1 fund) late +40 bp versus COIN (+2) late -170 bp: in exact
     arithmetic 16 bp + 34 bp = 30 bp + 20 bp, a tie. *)
  let aapl = { F3_input.leg_underlying = "AAPL"; r_a = 0.; r_late = 40. *. bp }
  and coin = { F3_input.leg_underlying = "COIN"; r_a = 0.; r_late = -170. *. bp } in
  let raw l = F3_input.delta_s c l.F3_input.leg_underlying ~r_a:l.r_a ~r_late:l.r_late in
  expect
    "checked: raw float comparison certifies the exact tie (hazard reproduced)"
    (F3_reset.rank_survives
       ~ds_x:(raw aapl)
       ~j_x:(F3_input.stress_radius c "AAPL")
       ~ds_y:(raw coin)
       ~j_y:(F3_input.stress_radius c "COIN"));
  expect
    "checked: PR 18's guarded rank_survives rejects it"
    (not (F3_input.rank_survives c ~x:aapl ~y:coin));
  let legs = [ of_checked ~known c aapl; of_checked ~known c coin ] in
  let sel =
    { frozen = false
    ; positions = None
    ; selector = "fixture"
    ; comparisons = [ { above = "AAPL"; below = "COIN" } ]
    }
  in
  let cert = certify (Some sel) legs in
  let o = only_outcome cert in
  expect_eq "checked: tie is within guard" verdict_code o.verdict Within_guard;
  expect "checked: tie does not pass" (not (all_survive cert));
  expect
    "checked: guard equals F3_input.rank_gap's bound"
    (o.guard = (F3_input.rank_gap c ~x:aapl ~y:coin).err
     && o.worst_gap = (F3_input.rank_gap c ~x:aapl ~y:coin).value);
  expect "checked: provenance is checked" (cert.provenance = Checked);
  expect
    "checked: legs without innovations are noted"
    (List.mem "checked legs scored without any non-zero AP-flow innovation" cert.notes);
  expect
    "checked: missing selector unresolved"
    ((certify None legs).status = Unresolved Missing_selector);
  (* A clear margin survives; naive agrees, so it is no rank disagreement. *)
  let coin' = { coin with r_late = -190. *. bp } in
  let o =
    only_outcome
      (certify (Some sel) [ of_checked ~known c aapl; of_checked ~known c coin' ])
  in
  expect_eq "checked: 4 bp margin survives" verdict_code o.verdict Survives;
  expect_eq "checked: naive agrees" rank_change_code o.rank_change No_rank_change;
  expect "checked: agreement is not a rank disagreement" (not o.rank_disagreement);
  (* Mixed legs fall back to synthetic provenance. *)
  let z = synthetic ~underlying:"Z" ~adv:1e9 ~r_a:0. ~r_late:bp [ fund "ZU" 2. 1e8 ] in
  expect
    "mixed legs are synthetic"
    ((certify (Some sel) [ of_checked ~known c aapl; of_checked ~known c coin; z ])
       .provenance
     = Synthetic);
  expect "empty legs are synthetic" ((certify None []).provenance = Synthetic);
  expect
    "checked: unknown underlying rejected"
    (match of_checked ~known c { aapl with leg_underlying = "SPY" } with
     | _ -> false
     | exception Invalid_argument _ -> true)
;;

(* Checked AUM/ADV give naive scores and validated innovations. *)
let test_checked_innovations () =
  let c = checked ~a0:1e8 ~adv:1e9 in
  let flow f = { F3_reset.dm = 0.; df = f; dk = 0. } in
  (* Cross-check against the synthetic path on the same funds. *)
  let innov =
    [ "AAPU", flow 1.5e6; "AAPD", { F3_reset.dm = 2e4; df = -5e5; dk = 3e4 } ]
  in
  let leg = { F3_input.leg_underlying = "AAPL"; r_a = -0.002; r_late = 7. *. bp } in
  let k = of_checked ~known c ~innov leg in
  let s =
    synthetic
      ~underlying:"AAPL"
      ~adv:1e9
      ~r_a:leg.r_a
      ~r_late:leg.r_late
      ~innov
      [ fund "AAPU" 2. 1e8; fund "AAPD" (-1.) 1e8 ]
  in
  expect "checked innovations: dS matches synthetic" (close (delta_s k) (delta_s s));
  expect
    "checked innovations: J matches synthetic"
    (close (stress_radius k) (stress_radius s));
  expect "checked innovations: naive matches synthetic" (close (naive k) (naive s));
  expect
    "checked innovations: naive is F3_input.naive"
    (naive k = F3_input.naive c "AAPL" ~r_late:leg.r_late);
  expect
    "checked innovations: no innovation reproduces F3_input.delta_s"
    (delta_s (of_checked ~known c leg)
     = F3_input.delta_s c "AAPL" ~r_a:leg.r_a ~r_late:leg.r_late);
  (* The brief's mechanism on the checked roster: COIN late -10 bp with a
     +$3M CONL flow against AAPL late +10 bp. dS: 58 bp vs 4 bp; J: 20 + 30
     bp; worst gap 4 bp; naive -2 bp vs +4 bp, so a rank disagreement. *)
  let coin = { F3_input.leg_underlying = "COIN"; r_a = 0.; r_late = -10. *. bp }
  and aapl = { F3_input.leg_underlying = "AAPL"; r_a = 0.; r_late = 10. *. bp } in
  let sel =
    { frozen = false
    ; positions = None
    ; selector = "fixture"
    ; comparisons = [ { above = "COIN"; below = "AAPL" } ]
    }
  in
  let run f =
    let cert =
      certify
        (Some sel)
        [ of_checked ~known c ~innov:[ "CONL", flow f ] coin; of_checked ~known c aapl ]
    in
    cert, only_outcome cert
  in
  let cert, o = run 3e6 in
  expect "checked $3M: worst gap = 4 bp ADV" (close o.worst_gap (4. *. bp));
  expect_eq "checked $3M: survives" verdict_code o.verdict Survives;
  expect_eq "checked $3M: naive disagrees" rank_change_code o.rank_change Rank_change;
  expect "checked $3M: rank disagreement" (rank_disagreements cert = 1);
  expect_eq
    "checked $3M: rendering carries checked provenance"
    Fun.id
    (certificate_execution_to_tsv cert)
    "execution_unresolved [checked]\tselector_not_frozen\tno_positions";
  expect
    "checked $3M: still not executable without a frozen selector"
    (cert.execution = Execution_unresolved [ Selector_not_frozen; No_positions ]);
  let _, o = run 2.8e6 in
  expect_eq "checked $2.8M: exact tie within guard" verdict_code o.verdict Within_guard;
  expect "checked $2.8M: tie is no rank disagreement" (not o.rank_disagreement);
  (* Innovations are validated against the checked funds of the leg. *)
  let rejects name innov =
    expect
      name
      (match of_checked ~known c ~innov coin with
       | _ -> false
       | exception Invalid_argument _ -> true)
  in
  rejects "checked innovation for another underlying's fund" [ "AAPU", flow 1. ];
  rejects "checked innovation for unknown ticker" [ "SPYU", flow 1. ];
  rejects "checked duplicate innovation" [ "CONL", flow 1.; "CONL", flow 2. ];
  rejects "checked non-finite innovation" [ "CONL", flow Float.nan ]
;;

(* Every exact tie on a decimal grid lands within the guard: none survives
   (equality fails) and none is pushed to a fail by rounding. *)
let test_tie_grid () =
  let survives = ref 0
  and fails = ref 0
  and total = ref 0 in
  List.iter
    (fun lev ->
       List.iter
         (fun (a0, adv) ->
            for i = 1 to 30 do
              for k = 1 to 30 do
                let rx = -.float_of_int i *. bp
                and ry = float_of_int k *. bp in
                (* lev (fx - fy) = 0.02 |lev| a0 - a0 lev (lev - 1) (rx - ry), fy = -fx *)
                let exact =
                  ((0.02 *. Float.abs lev) -. (lev *. (lev -. 1.) *. (rx -. ry)))
                  *. a0
                  /. (2. *. lev)
                in
                let fx = Float.round (exact *. 100.) /. 100. in
                if Float.abs (fx -. exact) < 1e-6
                then (
                  incr total;
                  let leg u t r f =
                    synthetic
                      ~underlying:u
                      ~adv
                      ~r_a:0.
                      ~r_late:r
                      ~innov:[ t, { F3_reset.dm = 0.; df = f; dk = 0. } ]
                      [ fund t lev a0 ]
                  in
                  let o =
                    only_outcome
                      (certify
                         (Some x_over_y)
                         [ leg "X" "XU" rx fx; leg "Y" "YU" ry (-.fx) ])
                  in
                  match o.verdict with
                  | Survives -> incr survives
                  | Fails -> incr fails
                  | Within_guard -> ())
              done
            done)
         [ 1e8, 1e9; 1e8, 3e9; 3e8, 1e9; 5.5e7, 7e8 ])
    [ 2.; -1.; -2. ];
  expect (Printf.sprintf "tie grid: %d synthetic ties tested" !total) (!total > 1000);
  expect "tie grid: no tie survives" (!survives = 0);
  expect "tie grid: no tie fails by rounding" (!fails = 0);
  (* Same on the checked path: AAPL late r versus COIN late 2r - 250 bp. *)
  let survives = ref 0
  and fails = ref 0
  and raw_passes = ref 0
  and guarded_passes = ref 0 in
  List.iter
    (fun (a0, adv) ->
       let c = checked ~a0 ~adv in
       for i = 1 to 200 do
         let ra = float_of_int i *. bp in
         let rc = float_of_string (Printf.sprintf "%.6f" ((2. *. ra) -. 0.025)) in
         let x = { F3_input.leg_underlying = "AAPL"; r_a = 0.; r_late = ra }
         and y = { F3_input.leg_underlying = "COIN"; r_a = 0.; r_late = rc } in
         let raw l =
           F3_input.delta_s c l.F3_input.leg_underlying ~r_a:l.r_a ~r_late:l.r_late
         in
         if
           F3_reset.rank_survives
             ~ds_x:(raw x)
             ~j_x:(F3_input.stress_radius c "AAPL")
             ~ds_y:(raw y)
             ~j_y:(F3_input.stress_radius c "COIN")
         then incr raw_passes;
         if F3_input.rank_survives c ~x ~y then incr guarded_passes;
         let sel =
           { frozen = false
           ; positions = None
           ; selector = "grid"
           ; comparisons = [ { above = "AAPL"; below = "COIN" } ]
           }
         in
         match
           (only_outcome
              (certify (Some sel) [ of_checked ~known c x; of_checked ~known c y ]))
             .verdict
         with
         | Survives -> incr survives
         | Fails -> incr fails
         | Within_guard -> ()
       done)
    [ 1e8, 1e9; 1e8, 3e9; 3e8, 1e9 ];
  expect
    (Printf.sprintf "checked tie grid: raw comparison passes %d of 600 ties" !raw_passes)
    (!raw_passes > 0);
  expect "checked tie grid: no tie survives" (!survives = 0);
  expect "checked tie grid: F3_input.rank_survives agrees" (!guarded_passes = 0);
  expect "checked tie grid: no tie fails by rounding" (!fails = 0)
;;

(* Execution needs a frozen selector, differing feasible positions and every
   required comparison surviving; a surviving reversal alone is not enough. *)
let test_execution () =
  let x, y = pair 1.5e6 in
  let differ =
    { naive_positions = [ "Y", 1 ]; structural_positions = [ "X", 1; "Y", -1 ] }
  in
  let frozen = { x_over_y with frozen = true; positions = Some differ } in
  let c = certify (Some frozen) [ x; y ] in
  expect "frozen, differing, surviving: executable" (c.execution = Executable);
  expect_eq
    "executable synthetic certificate renders its provenance"
    Fun.id
    (certificate_execution_to_tsv c)
    "executable [synthetic]";
  expect_eq
    "executable checked rendering names checked"
    Fun.id
    (execution_to_tsv Checked c.execution)
    "executable [checked]";
  (* No rendering prints a bare "executable" field. *)
  List.iter
    (fun p ->
       let fields = String.split_on_char '\t' (execution_to_tsv p c.execution) in
       expect
         ("no bare executable field (" ^ provenance_code p ^ ")")
         (not (List.mem "executable" fields)))
    [ Checked; Synthetic ];
  let c = certify (Some { frozen with frozen = false }) [ x; y ] in
  expect
    "unfrozen selector is unresolved"
    (c.execution = Execution_unresolved [ Selector_not_frozen ]);
  let c = certify (Some { frozen with positions = None }) [ x; y ] in
  expect
    "missing positions are unresolved"
    (c.execution = Execution_unresolved [ No_positions ]);
  (* Explicit zeros and order do not make positions differ. *)
  let same =
    { naive_positions = [ "Y", -1; "X", 1; "Z", 0 ]
    ; structural_positions = [ "X", 1; "Y", -1 ]
    }
  in
  let c = certify (Some { frozen with positions = Some same }) [ x; y ] in
  expect
    "identical positions: rank disagreement but not executable"
    (rank_disagreements c = 1 && c.execution = Not_executable [ Identical_positions ]);
  (* At +/-$1.1M the comparison is within guard, so nothing executes. *)
  let x', y' = pair 1.1e6 in
  let c = certify (Some frozen) [ x'; y' ] in
  expect
    "tie blocks execution"
    (c.execution
     = Not_executable [ Comparison_not_surviving { above = "X"; below = "Y" } ]);
  expect_eq
    "not executable renders"
    Fun.id
    (certificate_execution_to_tsv c)
    "not_executable [synthetic]\tcomparison_not_surviving:X>Y";
  (* Every required comparison must pass, not just one. *)
  let z =
    synthetic ~underlying:"Z" ~adv:1e9 ~r_a:0. ~r_late:(50. *. bp) [ fund "ZU" 2. 1e8 ]
  in
  let two =
    { frozen with
      comparisons = [ { above = "X"; below = "Y" }; { above = "Z"; below = "Y" } ]
    }
  in
  expect
    "one failing required comparison blocks execution"
    ((certify (Some two) [ x; y; z ]).execution
     = Not_executable [ Comparison_not_surviving { above = "Z"; below = "Y" } ]);
  (* Invalid or empty contracts never execute. *)
  expect
    "empty frozen selection is unresolved"
    ((certify (Some { frozen with comparisons = [] }) [ x; y ]).execution
     = Execution_unresolved [ Comparisons_unevaluated ]);
  let dup = { differ with naive_positions = [ "Y", 1; "Y", 2 ] } in
  let c = certify (Some { frozen with positions = Some dup }) [ x; y ] in
  expect
    "duplicate position is invalid"
    (c.status = Invalid [ Duplicate_position "Y" ]
     && c.execution = Execution_unresolved [ Comparisons_unevaluated ])
;;

let test_render () =
  let x, y = pair 1.5e6 in
  let o = only_outcome (certify (Some x_over_y) [ x; y ]) in
  let fields = String.split_on_char '\t' (outcome_to_tsv Synthetic o) in
  expect_eq
    "outcome tsv prefix carries provenance in the verdict"
    (String.concat "|")
    (List.filteri (fun i _ -> i < 5) fields)
    [ "X"; "Y"; "survives [synthetic]"; "rank_change"; "true" ];
  expect "outcome tsv has no bare verdict" (not (List.mem "survives" fields));
  expect "outcome tsv has 7 fields" (List.length fields = 7);
  expect
    "tsv strips tabs from names"
    (issue_to_tsv (Unknown_leg "A\tB") = "unknown_leg\tA B")
;;

let () =
  test_raw_hazards ();
  test_brief_pair ();
  test_flow_sweep ();
  test_selector ();
  test_synthetic_validation ();
  test_independent_funds ();
  test_checked_path ();
  test_checked_innovations ();
  test_returns_known ();
  test_input_refusals ();
  test_tie_grid ();
  test_execution ();
  test_render ();
  print_endline "f3_stress tests passed"
;;

(* Synthetic tests for the F3 feasibility diagnostics. Dates are 2025
   placeholders, outside the protected forward window; no fixture is real
   data. *)

open F3_feasibility

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  Printf.printf "  ok %s\n" name
;;

let expect_eq name show got want =
  if got <> want
  then failwith (Printf.sprintf "FAIL %s: got %s want %s" name (show got) (show want));
  Printf.printf "  ok %s\n" name
;;

let codes = String.concat " "
let reason_codes d = List.map reason_code d.blocking
let bp = 1e-4
let fund t lev a0 = { F3_reset.ticker = t; lev; a0; beta0 = lev }
let session = { F3_input.year = 2025; month = 7; day = 23 }
let prior_close = { F3_input.year = 2025; month = 7; day = 22 }
let at = 1753298700 (* 2025-07-23 15:25 EDT *)
let decision = { F3_input.session; prior_close; at }
let known = { F3_stress.first = at; late = at + 1200 }

(* {2 Fixtures} *)

(* Two synthetic legs, one +2 fund each, $100M AUM, $1B ADV, R_a = 0; X late
   -10 bp with +flow, Y late +10 bp with -flow (PR 22's fixture). At $1.5M
   the structural order X > Y survives the 1% box while the naive order is
   Y > X; at $1.1M the worst-case gap is exactly zero. *)
let pair flow =
  let leg u t r f =
    F3_stress.synthetic
      ~underlying:u
      ~adv:1e9
      ~r_a:0.
      ~r_late:r
      ~innov:[ t, { F3_reset.dm = 0.; df = f; dk = 0. } ]
      [ fund t 2. 1e8 ]
  in
  [ leg "X" "XU" (-10. *. bp) flow; leg "Y" "YU" (10. *. bp) (-.flow) ]
;;

let differ =
  Some
    { F3_stress.naive_positions = [ "Y", 1; "X", -1 ]
    ; structural_positions = [ "X", 1; "Y", -1 ]
    }
;;

(* Borrow unavailable on both sides: each strategy stays flat. *)
let both_flat = Some { F3_stress.naive_positions = []; structural_positions = [] }

let sel ?(frozen = true) ?(positions = differ) ?(comparisons = [ "X", "Y" ]) () =
  Some
    { F3_stress.selector = "fixture"
    ; frozen
    ; positions
    ; comparisons =
        List.map (fun (above, below) -> { F3_stress.above; below }) comparisons
    }
;;

let obs
      ?(label = "o")
      ?(phase = Screening)
      ?(session = session)
      ?(inputs = Synthetic_only)
      selection
      legs
  =
  { label; phase; session; inputs; selection; legs }
;;

(* A full 15-fund roster that passes [F3_input.check] (PR 22's fixture). *)
let rows ?(a0 = 1e8) () =
  let open F3_input in
  List.map
    (fun (e : roster_entry) ->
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
       })
    frozen_roster
;;

let advs ?(adv = 1e9) () =
  List.map
    (fun u ->
       { F3_input.adv_underlying = u
       ; adv
       ; adv_window_end = prior_close
       ; adv_received = Some (at - 3600)
       })
    F3_input.roster_underlyings
;;

let checked_or_fail r =
  match r with
  | Ok c -> c
  | Error _ -> failwith "FAIL fixture should check"
;;

let roster () = checked_or_fail (F3_input.check decision (rows ()) (advs ()))

let with_row ticker f =
  List.map
    (fun (r : F3_input.fund_input) -> if r.f_ticker = ticker then f r else r)
    (rows ())
;;

let direct rows = Direct (F3_input.check decision rows (advs ()))

(* {2 Input reasons} *)

let test_input_reasons () =
  let only_input inputs =
    List.filter
      (fun r ->
         match r with
         | Input _ -> true
         | Gate _ -> false)
      (diagnose (obs ~inputs None [])).blocking
  in
  let kinds inputs = List.sort_uniq compare (List.map reason_code (only_input inputs)) in
  expect_eq
    "missing fund"
    codes
    (kinds
       (direct
          (List.filter (fun (r : F3_input.fund_input) -> r.f_ticker <> "AAPU") (rows ()))))
    [ "missing_input" ];
  expect_eq
    "unknown receipt"
    codes
    (kinds (direct (with_row "AAPU" (fun r -> { r with received = None }))))
    [ "unknown_receipt" ];
  expect_eq
    "late receipt"
    codes
    (kinds (direct (with_row "AAPU" (fun r -> { r with received = Some (at + 1) }))))
    [ "late_receipt" ];
  expect_eq
    "unverified Direxion dating"
    codes
    (kinds
       (direct
          (with_row "AAPD" (fun r ->
             { r with dating = Unverified_dating "TradeDate may be D or D+1" }))))
    [ "unverified_dating" ];
  expect_eq
    "Direxion daily MarketValue is blocked, not a generic rejection"
    codes
    (kinds
       (direct
          (with_row "AAPD" (fun r ->
             { r with swaps = [ { field = Dx_daily_market_value; amount = -1e8 } ] }))))
    [ "direxion_field_blocked" ];
  expect_eq
    "GraniteShares inception notional is a rejected field"
    codes
    (kinds
       (direct
          (with_row "NVDL" (fun r ->
             { r with swaps = [ { field = Nport_notional_amt; amount = 2e8 } ] }))))
    [ "rejected_field" ];
  expect_eq
    "holdings for another close are misdated"
    codes
    (kinds
       (direct
          (with_row "AAPU" (fun r ->
             { r with
               dating =
                 Dated { as_of = { prior_close with day = 21 }; effective = session }
             }))))
    [ "misdated_input" ];
  (* A real F3_pit run over empty archives: everything is missing. *)
  let empty =
    Pit
      (F3_pit.check decision ~adv_window:[ prior_close ] ~holdings:[] ~aum:[] ~volume:[])
  in
  expect_eq
    "empty archives are missing inputs only"
    codes
    (kinds empty)
    [ "missing_input" ];
  expect
    "empty archives keep the upstream lines as detail"
    (List.exists
       (function
         | Input { detail; _ } -> detail = "pit_gap\tmissing\tholdings:AAPU\t"
         | Gate _ -> false)
       (only_input empty));
  (* Each F3_pit gap kind, built directly. *)
  let h = F3_pit.Holdings "AAPD" in
  let pit_failure =
    Pit
      (Error
         { F3_pit.gaps =
             [ Stale_only { subject = h; latest_as_of = { prior_close with day = 21 } }
             ; Untimed { subject = F3_pit.Aum "AAPU"; ids = [ "a1" ] }
             ; Unverified_dating { subject = h; ids = [ "d1" ]; notes = [ "D or D+1" ] }
             ; Retracted { subject = F3_pit.Aum "TSLL"; known = at - 10 }
             ; Conflicting_versions
                 { subject = F3_pit.Aum "NVDL"; known = at - 5; ids = [ "x"; "y" ] }
             ]
         ; issues = [ Invalid_window "window must end at the prior close" ]
         ; check_issues = []
         })
  in
  expect_eq
    "each pit gap maps to its kind, in kind order"
    codes
    (List.map reason_code (only_input pit_failure))
    [ "stale_input"
    ; "unknown_receipt"
    ; "unverified_dating"
    ; "retracted_or_conflicting"
    ; "retracted_or_conflicting"
    ; "invalid_input"
    ]
;;

(* {2 Gates} *)

let test_gates () =
  let x15 = pair 1.5e6
  and x11 = pair 1.1e6 in
  let g selection legs = reason_codes (diagnose (obs selection legs)) in
  expect_eq "no selector" codes (g None x15) [ "no_selector"; "synthetic_provenance" ];
  expect_eq
    "empty selection, unfrozen, no positions"
    codes
    (g (sel ~frozen:false ~positions:None ~comparisons:[] ()) x15)
    [ "empty_selection"; "selector_not_frozen"; "no_positions"; "synthetic_provenance" ];
  expect_eq
    "invalid contract"
    codes
    (g (sel ~comparisons:[ "X", "X" ] ()) x15)
    [ "invalid_contract"; "synthetic_provenance" ];
  let tie = diagnose (obs (sel ()) x11) in
  expect_eq "exact tie" codes (reason_codes tie) [ "tie"; "synthetic_provenance" ];
  (match tie.blocking with
   | Gate (Tie { margin; _ }) :: _ ->
     expect
       "tie margin is zero within its guard"
       (margin.worst_gap = 0. && margin.guard > 0.)
   | _ -> failwith "FAIL expected a tie first");
  expect_eq
    "tie with differing positions is actionable but not robust"
    disagreement_code
    tie.disagreement
    Actionable_not_robust;
  expect_eq "tie: differing underlyings" codes tie.differing_underlyings [ "X"; "Y" ];
  let fail = diagnose (obs (sel ~comparisons:[ "Y", "X" ] ()) x15) in
  expect_eq
    "naive direction fails"
    codes
    (reason_codes fail)
    [ "not_surviving"; "synthetic_provenance" ];
  (match fail.margins with
   | [ m ] ->
     expect
       "failure margin is -96 bp ADV"
       (Float.abs (m.margin.worst_gap +. (96. *. bp)) < 1e-15)
   | _ -> failwith "FAIL expected one margin");
  let robust = diagnose (obs (sel ()) x15) in
  expect_eq
    "synthetic robust pass is still blocked by provenance"
    codes
    (reason_codes robust)
    [ "synthetic_provenance" ];
  expect_eq "robust disagreement" disagreement_code robust.disagreement Shock_robust;
  (* Counterexample: a surviving rank disagreement with identical positions. *)
  let flat = diagnose (obs (sel ~positions:both_flat ()) x15) in
  expect
    "flat: certificate counts one rank disagreement"
    (F3_stress.rank_disagreements flat.certificate = 1);
  expect_eq
    "flat: rank disagreement is not a position disagreement"
    disagreement_code
    flat.disagreement
    No_position_disagreement;
  expect_eq
    "flat: blocked by identical positions"
    codes
    (reason_codes flat)
    [ "identical_positions"; "synthetic_provenance" ];
  expect "flat: no differing underlying" (flat.differing_underlyings = []);
  (* Counterexample: positions differ in an underlying the reversal does not
     touch, while X/Y keep their positions. Actionable, not from ranks. *)
  let elsewhere =
    Some
      { F3_stress.naive_positions = [ "X", 1; "Y", -1 ]
      ; structural_positions = [ "X", 1; "Y", -1; "Z", 1 ]
      }
  in
  let z =
    F3_stress.synthetic ~underlying:"Z" ~adv:1e9 ~r_a:0. ~r_late:bp [ fund "ZU" 2. 1e8 ]
  in
  let e = diagnose (obs (sel ~positions:elsewhere ()) (z :: x15)) in
  expect_eq "elsewhere: only Z differs" codes e.differing_underlyings [ "Z" ];
  (* A zero entry and an absent one are the same position. *)
  let zero = Some { F3_stress.naive_positions = [ "X", 0 ]; structural_positions = [] } in
  expect_eq
    "explicit zero equals absent"
    disagreement_code
    (diagnose (obs (sel ~positions:zero ()) x15)).disagreement
    No_position_disagreement
;;

(* {2 Checked inputs} *)

(* Point-in-time archives that select exactly [rows ()] and [advs ()]. *)
let pit_ok ?(decision = decision) () =
  let known = Some (at - 3600) in
  let rec_ id subject body =
    { F3_pit.id; subject; dating = As_of prior_close; known; body = Value body }
  in
  let holdings =
    List.map
      (fun (r : F3_input.fund_input) ->
         rec_
           ("h-" ^ r.f_ticker)
           r.f_ticker
           { F3_pit.issuer = r.f_issuer
           ; underlying = r.f_underlying
           ; lev = r.f_lev
           ; direct_equity = r.direct_equity
           ; swaps = r.swaps
           ; effective = session
           })
      (rows ())
  in
  let aum =
    List.map
      (fun (r : F3_input.fund_input) -> rec_ ("a-" ^ r.f_ticker) r.f_ticker r.net_assets)
      (rows ())
  in
  let volume = List.map (fun u -> rec_ ("v-" ^ u) u 1e9) F3_input.roster_underlyings in
  F3_pit.check decision ~adv_window:[ prior_close ] ~holdings ~aum ~volume
;;

let aapl = { F3_input.leg_underlying = "AAPL"; r_a = 0.; r_late = 40. *. bp }
let coin r = { F3_input.leg_underlying = "COIN"; r_a = 0.; r_late = r *. bp }

let checked_obs
      ?(label = "c")
      ?(phase = Screening)
      ?(session = session)
      inputs
      c
      r
      positions
  =
  obs
    ~label
    ~phase
    ~session
    ~inputs
    (Some
       { F3_stress.selector = "fixture"
       ; frozen = true
       ; positions
       ; comparisons = [ { above = "AAPL"; below = "COIN" } ]
       })
    [ F3_stress.of_checked ~known c aapl; F3_stress.of_checked ~known c (coin r) ]
;;

let checked_differ =
  Some
    { F3_stress.naive_positions = [ "COIN", 1; "AAPL", -1 ]
    ; structural_positions = [ "AAPL", 1; "COIN", -1 ]
    }
;;

(* Checked legs whose returns carry no receipt, or a late one, resolve nothing. *)
let test_returns_known () =
  let c = roster () in
  let run ?known () =
    let o = checked_obs (Direct (Ok c)) c (-190.) checked_differ in
    diagnose
      { o with
        legs =
          [ F3_stress.of_checked ?known c aapl
          ; F3_stress.of_checked ?known c (coin (-190.))
          ]
      }
  in
  let gate name d want =
    expect_eq name codes (reason_codes d) [ want ];
    expect_eq (name ^ ": unresolved") disagreement_code d.disagreement Unresolved
  in
  gate "untimed returns" (run ()) "untimed_returns";
  gate "late returns" (run ~known:{ known with late = at + 1201 } ()) "late_returns"
;;

let test_checked () =
  let c = roster () in
  let d = diagnose (checked_obs (Direct (Ok c)) c (-190.) checked_differ) in
  expect "checked: inputs checked" d.inputs_checked;
  expect_eq "checked: nothing blocks" codes (reason_codes d) [];
  expect_eq "checked: shock-robust" disagreement_code d.disagreement Shock_robust;
  expect
    "checked: ADV window carried as open"
    (List.mem Adv_window_unresolved d.conventions);
  expect
    "checked: six-versus-seven carried as open"
    (List.mem (Header_underlying_count { header = 6; rows = 7 }) d.conventions);
  expect
    "checked: missing innovations carried as open"
    (List.mem
       (Certificate_note "checked legs scored without any non-zero AP-flow innovation")
       d.conventions);
  (* PR 18's exact tie (AAPL +40 bp vs COIN -170 bp) stays a tie. *)
  let t = diagnose (checked_obs (Direct (Ok c)) c (-170.) checked_differ) in
  expect_eq "checked tie" codes (reason_codes t) [ "tie" ];
  (match t.margins with
   | [ m ] ->
     expect
       "checked tie: |worst_gap| within guard"
       (Float.abs m.margin.worst_gap <= m.margin.guard);
     expect
       "checked tie: margin is F3_input.rank_gap"
       (let g = F3_input.rank_gap c ~x:aapl ~y:(coin (-170.)) in
        m.margin.worst_gap = g.value && m.margin.guard = g.err)
   | _ -> failwith "FAIL expected one margin");
  (* The point-in-time path gives the same diagnosis. *)
  match pit_ok () with
  | Error f ->
    failwith
      ("FAIL pit fixture: "
       ^ String.concat
           "; "
           (List.map F3_pit.gap_to_tsv f.gaps
            @ List.map F3_input.issue_to_tsv f.check_issues))
  | Ok (pc, _) as r ->
    let p = diagnose (checked_obs (Pit r) pc (-190.) checked_differ) in
    expect "pit: inputs checked" p.inputs_checked;
    expect_eq "pit: nothing blocks" codes (reason_codes p) [];
    expect_eq "pit: shock-robust" disagreement_code p.disagreement Shock_robust;
    (* PR 27 passes each ADV mean's rounding bound on, so the point-in-time
       guard is wider than the direct one on the same values. *)
    (match p.margins, d.margins with
     | [ mp ], [ md ] ->
       expect
         "pit: same gap, wider guard from the ADV mean bound"
         (mp.margin.worst_gap = md.margin.worst_gap && mp.margin.guard > md.margin.guard)
     | _ -> failwith "FAIL expected one margin each")
;;

(* {2 Combined reasons and invariance} *)

let combined_issues () =
  let bad =
    with_row "AAPD" (fun r ->
      { r with
        received = Some (at + 60)
      ; swaps = [ { field = Dx_daily_market_value; amount = -1e8 } ]
      })
    |> List.filter (fun (r : F3_input.fund_input) -> r.f_ticker <> "TSLL")
    |> List.map (fun (r : F3_input.fund_input) ->
      if r.f_ticker = "NVDL" then { r with received = None } else r)
  in
  match F3_input.check decision bad (advs ()) with
  | Error is -> is
  | Ok _ -> failwith "FAIL combined fixture should not check"
;;

let test_combined () =
  let is = combined_issues () in
  let d issues =
    diagnose (obs ~inputs:(Direct (Error issues)) (sel ~frozen:false ()) (pair 1.1e6))
  in
  let want =
    [ "missing_input"
    ; "unknown_receipt"
    ; "late_receipt"
    ; "direxion_field_blocked"
    ; "selector_not_frozen"
    ; "synthetic_provenance"
    ]
  in
  expect_eq "combined: deterministic order" codes (reason_codes (d is)) want;
  expect_eq
    "combined: issue order does not matter"
    codes
    (reason_codes (d (List.rev is)))
    want;
  expect "combined: identical diagnostic for reversed issues" (d is = d (List.rev is));
  expect_eq
    "combined: inputs failed but legs were synthetic, so execution stays unresolved"
    disagreement_code
    (d is).disagreement
    Unresolved;
  (* Input reasons come before every gate. *)
  let rec inputs_first seen_gate = function
    | [] -> true
    | Input _ :: _ when seen_gate -> false
    | Input _ :: rest -> inputs_first false rest
    | Gate _ :: rest -> inputs_first true rest
  in
  expect "combined: inputs before gates" (inputs_first false (d is).blocking)
;;

(* {2 Refused decisions (PR 18, PR 22, PR 27)} *)

(* A decision off 15:25 ET, or one whose span meets the protected window, is
   refused upstream as [invalid_decision]; it must reach the diagnostic as an
   input reason, never as an exception or a gate. *)
let test_refusals () =
  let late = { decision with at = at + 60 } in
  (* Synthetic dates only: no observation from the window is read. *)
  let window =
    { F3_input.session = { year = 2026; month = 11; day = 2 }
    ; prior_close = { year = 2026; month = 10; day = 30 }
    ; at = 1794083100
    }
  in
  let is_invalid_decision source = function
    | Input { kind = Invalid_input; detail } ->
      String.starts_with ~prefix:(source ^ "\tinvalid_decision") detail
    | Input _ | Gate _ -> false
  in
  let gates d =
    List.filter_map
      (function
        | Gate g -> Some g
        | Input _ -> None)
      d.blocking
  in
  List.iter
    (fun (name, dec) ->
       let r = F3_input.check dec (rows ()) (advs ()) in
       let d = diagnose (obs ~inputs:(Direct r) (sel ()) (pair 1.5e6)) in
       expect
         (name ^ ": direct refusal is an invalid_input reason")
         (List.exists (is_invalid_decision "check") d.blocking);
       expect (name ^ ": inputs not checked") (not d.inputs_checked);
       expect
         (name ^ ": certificate carries the refusal")
         (match d.certificate.status with
          | Unresolved (Input_refused (_ :: _ as l)) ->
            List.exists (String.starts_with ~prefix:"invalid_decision") l
          | _ -> false);
       expect (name ^ ": no leg scored") (d.margins = []);
       expect_eq
         (name ^ ": execution unresolved")
         disagreement_code
         d.disagreement
         Unresolved;
       expect
         (name ^ ": refusal adds no gate of its own")
         (List.for_all
            (function
              | Synthetic_provenance -> true
              | _ -> false)
            (gates d));
       let p =
         diagnose (obs ~inputs:(Pit (pit_ok ~decision:dec ())) (sel ()) (pair 1.5e6))
       in
       expect
         (name ^ ": point-in-time refusal is an invalid_input reason")
         (List.exists (is_invalid_decision "pit_issue") p.blocking);
       expect (name ^ ": point-in-time inputs not checked") (not p.inputs_checked))
    [ "off 15:25", late; "protected window", window ]
;;

(* Failed point-in-time checks: a real run over empty archives (missing), and
   a stale-only failure built directly. Neither carries any check issue. *)
let missing_pit () =
  Pit (F3_pit.check decision ~adv_window:[ prior_close ] ~holdings:[] ~aum:[] ~volume:[])
;;

let stale_pit () =
  Pit
    (Error
       { F3_pit.gaps =
           [ Stale_only
               { subject = F3_pit.Holdings "AAPU"
               ; latest_as_of = { prior_close with day = 21 }
               }
           ]
       ; issues = []
       ; check_issues = []
       })
;;

(* Regression: checked legs that would be shock-robust under checked inputs
   must not count as actionable or robust when the check failed (point in
   time) or never ran ([Synthetic_only]). *)
let test_failed_checks_never_count () =
  let c = roster () in
  let robust inputs = checked_obs inputs c (-190.) checked_differ in
  expect_eq
    "control: same legs with checked inputs are shock-robust"
    disagreement_code
    (diagnose (robust (Direct (Ok c)))).disagreement
    Shock_robust;
  List.iter
    (fun (name, inputs) ->
       let d = diagnose (robust inputs) in
       expect_eq (name ^ ": unresolved") disagreement_code d.disagreement Unresolved;
       expect (name ^ ": inputs not checked") (not d.inputs_checked);
       expect (name ^ ": no leg scored") (d.margins = []);
       expect (name ^ ": no differing underlying") (d.differing_underlyings = []);
       expect
         (name ^ ": never Checked provenance")
         (d.certificate.provenance = F3_stress.Synthetic);
       expect (name ^ ": blocked") (d.blocking <> []))
    [ "pit missing", missing_pit ()
    ; "pit stale", stale_pit ()
    ; "synthetic_only with checked legs", Synthetic_only
    ];
  List.iter
    (fun (name, inputs) ->
       expect
         (name ^ ": certificate is a refusal")
         (match (diagnose (robust inputs)).certificate.status with
          | Unresolved (Input_refused _) -> true
          | _ -> false))
    [ "pit missing", missing_pit (); "pit stale", stale_pit () ];
  expect_eq
    "pit stale: input reason, refusal adds no gate"
    codes
    (reason_codes (diagnose (robust (stale_pit ()))))
    [ "stale_input"; "synthetic_provenance" ];
  let s = diagnose (robust Synthetic_only) in
  expect_eq
    "synthetic_only: checked legs reported, dropped, then unknown to the contract"
    codes
    (reason_codes s)
    [ "unchecked_legs"; "invalid_contract"; "synthetic_provenance" ];
  expect
    "synthetic_only: unchecked legs named"
    (List.mem (Gate (Unchecked_legs [ "AAPL"; "COIN" ])) s.blocking);
  (* Intended synthetic diagnostics survive a stray checked leg, which is
     reported but never scored. *)
  let mixed =
    diagnose (obs (sel ()) (F3_stress.of_checked ~known c aapl :: pair 1.5e6))
  in
  expect_eq
    "mixed: synthetic pass still diagnosed"
    disagreement_code
    mixed.disagreement
    Shock_robust;
  expect_eq
    "mixed: unchecked leg and synthetic provenance block"
    codes
    (reason_codes mixed)
    [ "unchecked_legs"; "synthetic_provenance" ];
  let sum =
    summarize
      Screening
      [ robust (missing_pit ()); robust (stale_pit ()); robust Synthetic_only ]
  in
  expect
    "summary: failed or missing checks count as neither actionable nor robust"
    (sum.actionable = 0
     && sum.shock_robust = 0
     && sum.resolved = 0
     && sum.checked_inputs = 0
     && sum.q_robust_scheduled = { num = 0; den = 3 })
;;

let all_fixtures () =
  let c = roster () in
  let x15 = pair 1.5e6
  and x11 = pair 1.1e6 in
  [ obs None x15
  ; obs (sel ~frozen:false ~positions:None ~comparisons:[] ()) x15
  ; obs (sel ~comparisons:[ "X", "X" ] ()) x15
  ; obs (sel ()) x11
  ; obs (sel ~comparisons:[ "Y", "X" ] ()) x15
  ; obs (sel ()) x15
  ; obs (sel ~positions:both_flat ()) x15
  ; obs ~inputs:(Direct (Error (combined_issues ()))) (sel ()) x15
  ; obs ~inputs:(Direct (Error (combined_issues ()))) None []
  ; checked_obs (Direct (Ok c)) c (-190.) checked_differ
  ; checked_obs (Direct (Ok c)) c (-170.) checked_differ
  ; checked_obs (Direct (Ok c)) c (-190.) None
  ; checked_obs
      (Direct (Ok c))
      c
      (-190.)
      (Some { naive_positions = [ "AAPL", 1 ]; structural_positions = [ "AAPL", 1 ] })
    (* checked legs but failed inputs: the diagnostic still reports the inputs *)
  ; checked_obs (Direct (Error (combined_issues ()))) c (-190.) checked_differ
  ; checked_obs (missing_pit ()) c (-190.) checked_differ
  ; checked_obs (stale_pit ()) c (-190.) checked_differ
  ; checked_obs Synthetic_only c (-190.) checked_differ
  ]
;;

let test_never_changes_verdict () =
  List.iteri
    (fun k (o : observation) ->
       let d = diagnose o in
       let refused is =
         let by_tsv a b = compare (F3_input.issue_to_tsv a) (F3_input.issue_to_tsv b) in
         F3_stress.certify_check o.selection (Error (List.sort by_tsv is)) []
       in
       let cert =
         match o.inputs with
         | Direct (Error is) -> refused is
         | Pit (Error (f : F3_pit.failure)) -> refused f.check_issues
         | Synthetic_only ->
           F3_stress.certify
             o.selection
             (List.filter (fun s -> F3_stress.provenance s = F3_stress.Synthetic) o.legs)
         | Pit (Ok _) | Direct (Ok _) -> F3_stress.certify o.selection o.legs
       in
       let name s = Printf.sprintf "fixture %d: %s" k s in
       expect (name "certificate is F3_stress's, unchanged") (d.certificate = cert);
       expect (name "diagnose is deterministic") (diagnose o = d);
       expect
         (name "nothing blocks iff checked inputs, Executable and Checked")
         (d.blocking
          = []
          = (d.inputs_checked
             && cert.execution = F3_stress.Executable
             && cert.provenance = F3_stress.Checked));
       expect
         (name "shock-robust iff Executable")
         (d.disagreement = Shock_robust = (cert.execution = F3_stress.Executable));
       expect
         (name "unresolved iff Execution_unresolved")
         (d.disagreement
          = Unresolved
          =
          match cert.execution with
          | Execution_unresolved _ -> true
          | _ -> false);
       expect
         (name "margins mirror the outcomes")
         (match cert.status with
          | Evaluated os ->
            List.map (fun (x : F3_stress.outcome) -> x.verdict, x.worst_gap, x.guard) os
            = List.map (fun m -> m.verdict, m.margin.worst_gap, m.margin.guard) d.margins
          | _ -> d.margins = []))
    (all_fixtures ());
  (* Fixture 13: checked legs with refused inputs are never scored
     (F3_stress.certify_check), and the inputs are still reported. *)
  let d = diagnose (List.nth (all_fixtures ()) 13) in
  expect
    "checked legs do not hide refused inputs"
    ((match d.certificate.status with
      | Unresolved (Input_refused _) -> true
      | _ -> false)
     && d.certificate.execution <> Executable
     && List.exists
          (function
            | Input _ -> true
            | Gate _ -> false)
          d.blocking)
;;

(* {2 Summary and ceiling} *)

let d1 = session
let d2 = { session with day = 24 }

let summary_fixtures () =
  let x15 = pair 1.5e6
  and x11 = pair 1.1e6 in
  [ obs ~label:"robust" ~session:d1 (sel ()) x15
  ; obs ~label:"tie" ~session:d2 (sel ()) x11
  ; obs ~label:"flat" ~session:d1 (sel ~positions:both_flat ()) x15
  ; obs ~label:"noselector" ~session:d2 None x15
  ; obs ~label:"inputs" ~inputs:(Direct (Error (combined_issues ()))) None []
  ; obs ~label:"later" ~phase:Confirmation (sel ()) x15
  ]
;;

let test_summary () =
  let s = summarize Screening (summary_fixtures ()) in
  expect_eq "scheduled" string_of_int s.scheduled 5;
  expect_eq "confirmation excluded, not pooled" string_of_int s.other_phase 1;
  expect_eq "resolved" string_of_int s.resolved 3;
  expect_eq "actionable" string_of_int s.actionable 2;
  expect_eq "shock-robust" string_of_int s.shock_robust 1;
  expect "q_trade over scheduled is 2/5" (s.q_trade_scheduled = { num = 2; den = 5 });
  expect "q_trade over resolved is 2/3" (s.q_trade_resolved = { num = 2; den = 3 });
  expect "q_robust over scheduled is 1/5" (s.q_robust_scheduled = { num = 1; den = 5 });
  expect_eq
    "one surviving rank disagreement with identical positions"
    string_of_int
    s.rank_disagreement_without_position_change
    1;
  expect
    "selected rank changes: all three evaluated comparisons reverse naive"
    (s.rank_change_selected = { num = 3; den = 3 });
  expect "verdict counts" (s.survives = 2 && s.within_guard = 1 && s.fails = 0);
  expect
    "smallest surviving margin is 16 bp ADV"
    (match s.smallest_surviving with
     | Some (l, m) -> l = "flat" && Float.abs (m.margin.worst_gap -. (16. *. bp)) < 1e-15
     | None -> false);
  expect
    "largest shortfall is the tie"
    (match s.largest_shortfall with
     | Some (l, _) -> l = "tie"
     | None -> false);
  expect "concentration by underlying" (s.by_underlying = [ "X", 2; "Y", 2 ]);
  expect "concentration by session" (s.by_session = [ d1, 1; d2, 1 ]);
  expect
    "reason counts per observation"
    (List.assoc "synthetic_provenance" s.reason_counts = 5
     && List.assoc "missing_input" s.reason_counts = 1);
  expect "order independent" (summarize Screening (List.rev (summary_fixtures ())) = s);
  let c = summarize Confirmation (summary_fixtures ()) in
  expect "confirmation summary sees only its own" (c.scheduled = 1 && c.other_phase = 5);
  expect
    "summary TSV labels the phase on every line"
    (List.for_all
       (fun l -> String.starts_with ~prefix:"screening\t" l)
       (summary_to_tsv s))
;;

let pct = function
  | Ok c -> Float.round (c.q_min.F3_guard.value *. 10000.) /. 100.
  | Error e -> failwith e
;;

let test_ceiling () =
  let s = summarize Screening (summary_fixtures ()) in
  (* Spec section 2.4 table. *)
  List.iter
    (fun (n, want) ->
       expect_eq
         (Printf.sprintf "q_min at N_eff %g" n)
         string_of_float
         (pct (ceiling s (Projected n)))
         want)
    [ 35., 24.94; 69., 14.42; 70., 14.25; 138., 7.77 ];
  expect
    "screening refuses a measured N_eff"
    (Result.is_error (ceiling s (Measured 138.)));
  let cs = summarize Confirmation (summary_fixtures ()) in
  expect
    "confirmation refuses a projected N_eff"
    (Result.is_error (ceiling cs (Projected 138.)));
  expect "confirmation takes a measured N_eff" (Result.is_ok (ceiling cs (Measured 70.)));
  expect "N_eff must be positive" (Result.is_error (ceiling s (Projected 0.)));
  expect "N_eff must be finite" (Result.is_error (ceiling s (Projected Float.nan)));
  (* At N_eff = z^2 the ceiling is exactly 1/2: a tie is within the guard. *)
  let z2 = confirmation_wall_z *. confirmation_wall_z in
  let at_q num den =
    let s' = { s with q_trade_scheduled = { num; den } } in
    match ceiling s' (Projected z2) with
    | Ok c -> List.hd c.lines
    | Error e -> failwith e
  in
  let sign l = Option.map F3_guard.sign_code l.distance in
  expect_eq
    "1/2 on the ceiling is a tie"
    (Option.value ~default:"none")
    (sign (at_q 1 2))
    (Some "within_guard");
  expect_eq
    "1/3 is below"
    (Option.value ~default:"none")
    (sign (at_q 1 3))
    (Some "negative");
  expect_eq
    "2/3 is above"
    (Option.value ~default:"none")
    (sign (at_q 2 3))
    (Some "positive");
  expect "no denominator has no distance" ((at_q 0 0).distance = None);
  expect "zero disagreement has no finite N_eff" ((at_q 0 5).n_eff_needed = None);
  expect
    "1/2 needs N_eff = z^2"
    (match (at_q 1 2).n_eff_needed with
     | Some x -> Float.abs (x.value -. z2) <= x.err
     | None -> false);
  (* The fixture's 2/5 against the spec's projected 138. *)
  match ceiling s (Projected 138.) with
  | Error e -> failwith e
  | Ok c ->
    expect
      "2/5 is above 7.77% (a synthetic count, not evidence)"
      ((List.hd c.lines).distance = Some F3_guard.Positive);
    expect
      "ceiling TSV names the projected basis"
      (List.for_all
         (fun l -> String.starts_with ~prefix:"screening\tprojected_n_eff=138" l)
         (ceiling_to_tsv c))
;;

let test_tsv () =
  let d =
    diagnose
      (obs
         ~inputs:(Direct (Error (combined_issues ())))
         (sel ~frozen:false ())
         (pair 1.1e6))
  in
  let lines = diagnostic_to_tsv d in
  expect
    "every line carries label, phase, session and provenance"
    (List.for_all
       (fun l -> String.starts_with ~prefix:"o\tscreening\t2025-07-23\tsynthetic\t" l)
       lines);
  expect
    "execution renders with provenance"
    (List.exists
       (fun l ->
          String.starts_with
            ~prefix:
              "o\tscreening\t2025-07-23\tsynthetic\tdisagreement\tunresolved\texecution_unresolved \
               [synthetic]"
            l)
       lines);
  expect
    "refused input renders as input lines"
    (List.exists
       (fun l ->
          String.starts_with
            ~prefix:
              "o\tscreening\t2025-07-23\tsynthetic\tblocking\tmissing_input\tcheck\t"
            l)
       lines);
  (* A refused input scores no leg, so the tie line needs synthetic inputs. *)
  let lines = diagnostic_to_tsv (diagnose (obs (sel ~frozen:false ()) (pair 1.1e6))) in
  expect
    "tie line carries its guarded margin"
    (List.exists
       (fun l ->
          String.starts_with
            ~prefix:
              "o\tscreening\t2025-07-23\tsynthetic\tblocking\ttie\tX\tY\tworst_gap=0\tguard="
            l)
       lines)
;;

let () =
  print_endline "f3_feasibility tests";
  test_input_reasons ();
  test_gates ();
  test_returns_known ();
  test_checked ();
  test_combined ();
  test_refusals ();
  test_failed_checks_never_count ();
  test_never_changes_verdict ();
  test_summary ();
  test_ceiling ();
  test_tsv ();
  print_endline "all passed"
;;

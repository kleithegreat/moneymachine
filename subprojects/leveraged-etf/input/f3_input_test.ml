(* Synthetic tests for the checked F3 boundary. Dates are 2025 placeholders,
   outside the protected forward window; no fixture is real data. *)

open F3_input

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  Printf.printf "  ok %s\n" name
;;

let session = { year = 2025; month = 7; day = 23 }
let prior_close = { year = 2025; month = 7; day = 22 }

(* 2025-07-23 19:25 UTC = 15:25 EDT. *)
let at = 1753298700
let decision = { session; prior_close; at }

(* AUM = 1, beta0 = L, exposure in the field each issuer reports as exposure. *)
let row ?(a0 = 1.) (e : roster_entry) =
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
;;

let full_rows = List.map (fun e -> row e) frozen_roster

(* ADV = 1 for every underlying. *)
let full_advs =
  List.map
    (fun u ->
       { adv_underlying = u
       ; adv = 1.
       ; adv_window_end = prior_close
       ; adv_received = Some (at - 3600)
       })
    roster_underlyings
;;

let replace t f rows = List.map (fun r -> if r.f_ticker = t then f r else r) rows
let without t rows = List.filter (fun r -> r.f_ticker <> t) rows
let codes = List.map issue_code

let errors ?(advs = full_advs) rows =
  match check decision rows advs with
  | Ok _ -> []
  | Error is -> is
;;

let ok_checked ?(advs = full_advs) rows =
  match check decision rows advs with
  | Ok c -> c
  | Error is ->
    failwith ("unexpected issues:\n" ^ String.concat "\n" (List.map issue_to_tsv is))
;;

let only name expected rows =
  let got = List.map issue_to_tsv (errors rows) in
  if got <> expected
  then
    failwith
      (Printf.sprintf
         "FAIL %s:\n got [%s]\n want [%s]"
         name
         (String.concat "; " got)
         (String.concat "; " expected));
  Printf.printf "  ok %s\n" name
;;

let aapl = { leg_underlying = "AAPL"; r_a = 0.; r_late = 0.004 }
let coin = { leg_underlying = "COIN"; r_a = 0.; r_late = -0.0165 }

let test_roster () =
  expect "roster has 15 funds" (List.length frozen_roster = 15);
  expect
    "roster tickers are unique"
    (List.length (List.sort_uniq compare (List.map (fun e -> e.ticker) frozen_roster))
     = 15);
  expect
    "roster leverages are +2 x9 and -1 x6"
    (List.length (List.filter (fun e -> e.lev = 2.) frozen_roster) = 9
     && List.length (List.filter (fun e -> e.lev = -1.) frozen_roster) = 6);
  expect "rows list seven underlyings" (List.length roster_underlyings = 7);
  expect "header says six underlyings" (header_underlying_count = 6);
  let c = ok_checked full_rows in
  expect
    "header/rows underlying discrepancy is surfaced, not dropped"
    (List.map note_to_tsv (unresolved c)
     = [ "header_underlying_count_mismatch\troster\theader=6 rows=7 \
          underlyings=NVDA,TSLA,COIN,AAPL,MSFT,AMZN,GOOGL"
       ; "adv_window_length_unspecified\tadv\tonly the window end is checked"
       ]);
  expect "COIN stays in the checked roster" (beta0 c "CONL" = 2.)
;;

(* Regression from the coordinator brief: AUM = ADV = 1, beta0 = L, R_a = 0,
   no innovations; AAPL late +0.004 versus COIN late -0.0165. *)
let test_aapd_regression () =
  let f t l = { F3_reset.ticker = t; lev = l; a0 = 1.; beta0 = l } in
  let raw aapl_funds =
    let conl = [ f "CONL" 2. ] in
    let ds_x = F3_reset.delta_s ~adv:1. ~r_a:0. ~r_late:0.004 aapl_funds
    and ds_y = F3_reset.delta_s ~adv:1. ~r_a:0. ~r_late:(-0.0165) conl
    and j_x = F3_reset.stress_radius ~adv:1. aapl_funds
    and j_y = F3_reset.stress_radius ~adv:1. conl in
    ds_x -. ds_y, j_x +. j_y, F3_reset.rank_survives ~ds_x ~j_x ~ds_y ~j_y
  in
  let close a b = Float.abs (a -. b) < 1e-12 in
  let gap, radius, survives = raw [ f "AAPU" 2.; f "AAPD" (-1.) ] in
  expect "raw full AAPL gap = .049" (close gap 0.049);
  expect "raw full radius = .050" (close radius 0.050);
  expect "raw full comparison fails" (not survives);
  let gap, radius, survives = raw [ f "AAPU" 2. ] in
  expect "raw missing-AAPD gap = .041" (close gap 0.041);
  expect "raw missing-AAPD radius = .040" (close radius 0.040);
  expect "raw missing-AAPD spuriously passes (hazard reproduced)" survives;
  (* Checked path: the complete roster gives the raw full answer... *)
  let c = ok_checked full_rows in
  expect "checked AAPL dS = .016" (close (delta_s c "AAPL" ~r_a:0. ~r_late:0.004) 0.016);
  expect "checked AAPL J = .030" (close (stress_radius c "AAPL") 0.030);
  expect "checked COIN J = .020" (close (stress_radius c "COIN") 0.020);
  expect "checked full comparison fails" (not (rank_survives c ~x:aapl ~y:coin));
  (* ...and the incomplete roster never reaches ranking. *)
  only
    "missing AAPD is blocked before ranking"
    [ "missing_fund\tAAPD\t" ]
    (without "AAPD" full_rows)
;;

(* Exact tie from the PR 22 review: AUM = $100M per fund, ADV = $1B,
   beta0 = L, R_a = 0, AAPL late +40 bp, COIN late -170 bp. In exact
   arithmetic dS_AAPL - dS_COIN = .005 = J_AAPL + J_COIN, so the strict
   comparison must fail; in floats a positive residue of about 2e-19 is left. *)
let test_exact_tie () =
  let rows = List.map (fun e -> row ~a0:1e8 e) frozen_roster in
  let advs = List.map (fun a -> { a with adv = 1e9 }) full_advs in
  let c = ok_checked ~advs rows in
  let x = { leg_underlying = "AAPL"; r_a = 0.; r_late = 0.004 }
  and y = { leg_underlying = "COIN"; r_a = 0.; r_late = -0.017 } in
  let ds l = delta_s c l.leg_underlying ~r_a:l.r_a ~r_late:l.r_late in
  let residue = ds x -. ds y -. (stress_radius c "AAPL" +. stress_radius c "COIN") in
  expect
    "raw: exact tie leaves a positive rounding residue"
    (residue > 0. && residue < 1e-18);
  expect
    "raw: F3_reset.rank_survives certifies the exact tie (hazard reproduced)"
    (F3_reset.rank_survives
       ~ds_x:(ds x)
       ~j_x:(stress_radius c "AAPL")
       ~ds_y:(ds y)
       ~j_y:(stress_radius c "COIN"));
  expect "checked: exact tie does not survive" (not (rank_survives c ~x ~y));
  let gap = rank_gap c ~x ~y in
  expect "checked: exact tie is within the guard" (F3_guard.sign gap = Within_guard);
  expect "checked: guard covers the residue" (Float.abs gap.value <= gap.err);
  expect "checked: guard is far below one bp of ADV" (gap.err < 1e-12);
  (* One tenth of a bp either side of the tie is decided. *)
  let y' r = { y with r_late = r } in
  expect "checked: COIN -170.1 bp survives" (rank_survives c ~x ~y:(y' (-0.01701)));
  expect
    "checked: COIN -169.9 bp fails"
    (F3_guard.sign (rank_gap c ~x ~y:(y' (-0.01699))) = Negative);
  (* The same tie at every AUM / ADV scale stays a tie. *)
  List.iter
    (fun (a0, a) ->
       let rows = List.map (fun e -> row ~a0 e) frozen_roster in
       let advs = List.map (fun r -> { r with adv = a }) full_advs in
       let c = ok_checked ~advs rows in
       expect
         (Printf.sprintf "checked: tie fails at AUM %g / ADV %g" a0 a)
         (not (rank_survives c ~x ~y)))
    [ 1., 10.; 3.7e6, 3.7e7; 1e8, 1e9; 2.5e10, 2.5e11 ]
;;

(* Guarded scores repeat F3_reset's operations, so their values are the same
   floats, and the read-only accessors return what was checked. *)
let test_guarded_and_access () =
  let rows =
    full_rows
    |> replace "NVDU" (fun r ->
      { r with
        net_assets = 3.1e8
      ; direct_equity = 4.1e7
      ; swaps =
          [ { field = Nport_notional_amt; amount = 3.3e8 }
          ; { field = Nport_notional_amt; amount = 2.5e8 }
          ]
      ; received = Some (at - 7)
      })
  in
  let advs =
    List.map
      (fun r -> if r.adv_underlying = "NVDA" then { r with adv = 2.9e10 } else r)
      full_advs
  in
  let c = ok_checked ~advs rows in
  List.iter
    (fun u ->
       List.iter
         (fun (r_a, r_late) ->
            expect
              (Printf.sprintf "guarded dS value equals dS for %s (%g, %g)" u r_a r_late)
              (Float.equal
                 (delta_s_guarded c u ~r_a ~r_late).value
                 (delta_s c u ~r_a ~r_late));
            expect
              (Printf.sprintf "guarded naive value equals naive for %s (%g)" u r_late)
              (Float.equal (naive_guarded c u ~r_late).value (naive c u ~r_late)))
         [ 0., 0.004; -0.013, 0.0021; 0.031, -0.0165 ];
       expect
         ("guarded J value equals J for " ^ u)
         (Float.equal (stress_radius_guarded c u).value (stress_radius c u)))
    roster_underlyings;
  expect "net_assets reads checked AUM" (Float.equal (net_assets c "NVDU") 3.1e8);
  expect "dollar_adv reads checked ADV" (Float.equal (dollar_adv c "NVDA") 2.9e10);
  let f = fund c "NVDU" in
  expect
    "checked fund keeps identity"
    (f.cf_ticker = "NVDU"
     && f.cf_issuer = Direxion
     && f.cf_underlying = "NVDA"
     && f.cf_lev = 2.);
  expect
    "checked fund keeps exposure and its single field"
    (Float.equal f.cf_exposure.value (4.1e7 +. (0. +. 3.3e8 +. 2.5e8))
     && f.cf_exposure_field = Some Nport_notional_amt);
  expect
    "checked fund keeps dating and receipt"
    (f.cf_as_of = prior_close && f.cf_effective = session && f.cf_received = at - 7);
  let a = adv_of c "NVDA" in
  expect
    "checked ADV keeps window end and receipt"
    (a.ca_window_end = prior_close && a.ca_received = at - 3600);
  expect
    "funds_of lists the underlying's funds in roster order"
    (List.map (fun f -> f.cf_ticker) (funds_of c "NVDA") = [ "NVDL"; "NVDU"; "NVDD" ]);
  expect
    "naive on the regression roster: AAPL +40 bp gives .016"
    (Float.abs (naive (ok_checked full_rows) "AAPL" ~r_late:0.004 -. 0.016) < 1e-12);
  let raises f =
    match f () with
    | _ -> false
    | exception Invalid_argument _ -> true
  in
  expect "fund outside the roster raises" (raises (fun () -> fund c "SOXL"));
  expect "ADV outside the roster raises" (raises (fun () -> adv_of c "SPY"));
  expect "funds_of outside the roster raises" (raises (fun () -> funds_of c "SPY"));
  expect
    "guarded dS rejects a non-finite return"
    (raises (fun () -> delta_s_guarded c "AAPL" ~r_a:nan ~r_late:0.))
;;

(* Daily dollar volumes, each a multiple of 2^-20 (exact in binary), whose
   exact mean is $1B. Each one is picked so that adding it to the running float
   sum rounds down by almost half an ulp, so the float mean lands well below
   $1B while the true mean is exactly $1B. Synthetic and adversarial. *)
let adversarial_volumes n =
  let q = ldexp 1. (-20) in
  let base = 1_000_000_000 lsl 20 in
  let to_float k = ldexp (float_of_int k) (-20) in
  let s = ref 0.
  and exact = ref 0
  and acc = ref [] in
  for _ = 1 to n - 1 do
    let s_q = int_of_float (!s /. q) in
    let ulp = int_of_float ((Float.succ (!s +. 1e9) -. (!s +. 1e9)) /. q) in
    (* Land the exact sum one unit below the midpoint: round-to-nearest drops
       ulp/2 - 1 units. *)
    let d =
      if ulp >= 4 then ((ulp / 2) - 1 - ((s_q + base) mod ulp) + ulp) mod ulp else 0
    in
    let v = base + d in
    acc := to_float v :: !acc;
    exact := !exact + v;
    s := !s +. to_float v
  done;
  List.rev (to_float ((n * base) - !exact) :: !acc)
;;

(* PR 27 follow-up: an ADV that is a mean of daily volumes carries more error
   than one decimal conversion. COIN's ADV is the float mean of 1,000 such days
   (true mean exactly $1B); every other ADV is $1B. With AUM $100M, AAPL +40 bp
   and COIN -170 bp the exact gap is zero, a tie. *)
let test_adv_mean_near_tie () =
  let n = 1000 in
  let vols = adversarial_volumes n in
  let plain = List.fold_left ( +. ) 0. vols /. float_of_int n in
  let m = F3_guard.mean (List.map F3_guard.exact vols) in
  expect "the float mean is below the exact $1B mean" (plain < 1e9);
  expect "F3_guard.mean gives the same float" (Float.equal m.value plain);
  expect "the mean's bound covers its true error" (1e9 -. m.value <= m.err);
  let rows = List.map (fun e -> row ~a0:1e8 e) frozen_roster in
  let advs =
    List.map
      (fun a ->
         if a.adv_underlying = "COIN"
         then { a with adv = m.value }
         else { a with adv = 1e9 })
      full_advs
  in
  let x = { leg_underlying = "AAPL"; r_a = 0.; r_late = 0.004 }
  and y = { leg_underlying = "COIN"; r_a = 0.; r_late = -0.017 } in
  let plain_checked = ok_checked ~advs rows in
  expect
    "plain ADV entry: the near-tie reads as a strict pass (hazard reproduced)"
    (rank_survives plain_checked ~x ~y);
  let bounded =
    match check ~adv_errors:[ "COIN", m.err ] decision rows advs with
    | Ok c -> c
    | Error is -> failwith (String.concat "\n" (List.map issue_to_tsv is))
  in
  let gap = rank_gap bounded ~x ~y in
  expect
    "bounded ADV entry: the near-tie is within the guard"
    (F3_guard.sign gap = Within_guard);
  expect
    "bounded ADV entry: the near-tie does not survive"
    (not (rank_survives bounded ~x ~y));
  expect
    "bounded ADV keeps the same float"
    (Float.equal (dollar_adv bounded "COIN") (dollar_adv plain_checked "COIN"));
  expect
    "bounded ADV error is the conversion bound plus the supplied bound"
    ((adv_of bounded "COIN").ca_dollar_adv.err
     = (adv_of plain_checked "COIN").ca_dollar_adv.err +. m.err);
  (* A clear separation still survives with the bounded entry. *)
  expect
    "bounded ADV entry: COIN -171 bp still survives"
    (rank_survives bounded ~x ~y:{ y with r_late = -0.0171 });
  let errs adv_errors =
    match check ~adv_errors decision full_rows full_advs with
    | Ok _ -> []
    | Error is -> List.map issue_to_tsv is
  in
  expect "ADV error bound of zero is accepted" (errs [ "AAPL", 0. ] = []);
  expect
    "negative ADV error bound is rejected"
    (errs [ "AAPL", -1e-9 ] = [ "invalid_adv_error\tAAPL\terr=-1.0000000000000001e-09" ]);
  expect
    "non-finite ADV error bound is rejected"
    (errs [ "AAPL", nan ] = [ "invalid_adv_error\tAAPL\terr=nan" ]);
  expect
    "ADV error bound reaching the ADV is rejected"
    (errs [ "AAPL", 1. ] = [ "invalid_adv_error\tAAPL\terr=1" ]);
  expect
    "ADV error bound for an underlying without an ADV row is rejected"
    (errs [ "SPY", 0.1 ] = [ "unknown_adv_error\tSPY\t" ]);
  expect
    "duplicate ADV error bound is rejected"
    (errs [ "AAPL", 0.1; "AAPL", 0.2 ] = [ "duplicate_adv_error\tAAPL\t" ]);
  (* Integration review edge: a bound below the ADV but within one rounding
     step of it leaves the ADV not bounded away from zero, so the guarded
     division would refuse it. It must come back as a typed issue from
     [check], never as an exception at scoring time. *)
  let near = Float.pred 1. in
  expect "near bound is below the ADV" (near < 1.);
  expect
    "ADV error bound within one rounding step of the ADV is rejected"
    (List.map (fun t -> List.hd (String.split_on_char '\t' t)) (errs [ "AAPL", near ])
     = [ "invalid_adv_error" ]);
  (* Every accepted bound can be scored without raising. *)
  let c =
    match check ~adv_errors:[ "AAPL", 0.999 ] decision full_rows full_advs with
    | Ok c -> c
    | Error is -> failwith (String.concat "\n" (List.map issue_to_tsv is))
  in
  expect
    "a large accepted ADV bound still scores without raising"
    (F3_guard.sign (delta_s_guarded c "AAPL" ~r_a:0. ~r_late:0.004) <> Negative
     && (stress_radius_guarded c "AAPL").err > 0.
     && not (rank_survives c ~x:aapl ~y:coin));
  (* The same edge on a plain entry: a subnormal ADV or AUM is positive and
     finite but not bounded away from zero by its own conversion bound. *)
  let tiny = Float.succ 0. in
  expect
    "subnormal ADV is rejected"
    (codes
       (errors
          ~advs:
            (List.map
               (fun a -> if a.adv_underlying = "AAPL" then { a with adv = tiny } else a)
               full_advs)
          full_rows)
     = [ "invalid_adv" ]);
  expect
    "subnormal net assets are rejected"
    (codes (errors (replace "AAPU" (fun r -> { r with net_assets = tiny }) full_rows))
     = [ "invalid_net_assets" ])
;;

let test_consistency () =
  let c = ok_checked full_rows in
  List.iter
    (fun u ->
       let funds =
         List.filter_map
           (fun (e : roster_entry) ->
              if e.underlying = u
              then
                Some { F3_reset.ticker = e.ticker; lev = e.lev; a0 = 1.; beta0 = e.lev }
              else None)
           frozen_roster
       in
       expect
         ("checked dS equals F3_reset.delta_s for " ^ u)
         (Float.equal
            (delta_s c u ~r_a:(-0.013) ~r_late:0.0021)
            (F3_reset.delta_s ~adv:1. ~r_a:(-0.013) ~r_late:0.0021 funds)))
    roster_underlyings;
  (* GraniteShares N-PORT valUSD and a Direxion bull's direct equity plus
     signed notional both count as exposure. *)
  let rows =
    full_rows
    |> replace "NVDL" (fun r ->
      { r with swaps = [ { field = Nport_val_usd; amount = 2.003 } ] })
    |> replace "NVDU" (fun r ->
      { r with
        direct_equity = 0.129
      ; swaps = [ { field = Nport_notional_amt; amount = 1.871 } ]
      })
  in
  let c = ok_checked rows in
  expect "GS valUSD gives beta0 2.003" (Float.equal (beta0 c "NVDL") 2.003);
  expect
    "Dx direct equity + notional gives beta0 2"
    (Float.abs (beta0 c "NVDU" -. 2.) < 1e-12)
;;

let test_permutation () =
  let shuffled = List.rev full_rows in
  let rotated =
    match full_rows with
    | h :: t -> t @ [ h ]
    | [] -> []
  in
  let c0 = ok_checked full_rows
  and c1 = ok_checked shuffled
  and c2 = ok_checked ~advs:(List.rev full_advs) rotated in
  List.iter
    (fun u ->
       let v c = delta_s c u ~r_a:0.017 ~r_late:(-0.0031) in
       expect
         ("dS for " ^ u ^ " is bit-identical under input permutation")
         (Int64.equal (Int64.bits_of_float (v c0)) (Int64.bits_of_float (v c1))
          && Int64.equal (Int64.bits_of_float (v c0)) (Int64.bits_of_float (v c2))))
    roster_underlyings;
  let bad =
    without "AAPD" full_rows |> replace "CONL" (fun r -> { r with received = None })
  in
  expect
    "issue list is identical under input permutation"
    (List.map issue_to_tsv (errors bad) = List.map issue_to_tsv (errors (List.rev bad)))
;;

let test_identity () =
  only
    "duplicate ticker"
    [ "duplicate_ticker\tAAPU\t" ]
    (full_rows @ [ row (List.nth frozen_roster 7) ]);
  only
    "unknown ticker"
    [ "unknown_ticker\tAAPX\t" ]
    (full_rows @ [ { (row (List.nth frozen_roster 7)) with f_ticker = "AAPX" } ]);
  only
    "wrong underlying"
    [ "wrong_underlying\tAAPD\texpected=AAPL got=MSFT" ]
    (replace "AAPD" (fun r -> { r with f_underlying = "MSFT" }) full_rows);
  only
    "wrong issuer"
    [ "wrong_issuer\tCONL\texpected=graniteshares got=direxion" ]
    (replace "CONL" (fun r -> { r with f_issuer = Direxion }) full_rows);
  only
    "wrong leverage"
    [ "wrong_leverage\tTSLS\texpected=-1 got=-2" ]
    (replace "TSLS" (fun r -> { r with f_lev = -2. }) full_rows);
  expect
    "empty input lists every fund and ADV as missing"
    (List.length (errors ~advs:[] []) = 15 + 7)
;;

let test_exposure () =
  only
    "signed exposure must match leverage sign"
    [ "exposure_sign_mismatch\tAAPD\tlev=-1 exposure=1" ]
    (replace
       "AAPD"
       (fun r -> { r with swaps = [ { field = Nport_notional_amt; amount = 1. } ] })
       full_rows);
  only
    "zero exposure is rejected"
    [ "exposure_sign_mismatch\tMSFU\tlev=2 exposure=0" ]
    (replace "MSFU" (fun r -> { r with swaps = [] }) full_rows);
  (* -0.3 + (0.1 + 0.2) is +5.55e-17 in floats, so a raw sign test passes it,
     but its sign is within rounding of zero: ambiguous, rejected. *)
  let rows =
    replace
      "NVDL"
      (fun r ->
         { r with
           direct_equity = -0.3
         ; swaps =
             [ { field = Gs_daily_market_notional; amount = 0.1 }
             ; { field = Gs_daily_market_notional; amount = 0.2 }
             ]
         })
      full_rows
  in
  expect "raw float exposure is positive" (-0.3 +. (0. +. 0.1 +. 0.2) > 0.);
  expect
    "exposure within rounding of zero is rejected"
    (codes (errors rows) = [ "exposure_sign_mismatch" ]);
  let swap t field =
    replace t (fun r -> { r with swaps = [ { field; amount = 2. } ] }) full_rows
  in
  only
    "Direxion N-PORT valUSD is fair value, never exposure"
    [ "rejected_exposure_field\tAAPU\tfield=nport_val_usd problem=fair_value" ]
    (swap "AAPU" Nport_val_usd);
  only
    "Direxion daily MarketValue has unresolved semantics"
    [ "rejected_exposure_field\tAAPU\tfield=dx_daily_market_value \
       problem=unresolved_semantics"
    ]
    (swap "AAPU" Dx_daily_market_value);
  only
    "GraniteShares N-PORT notionalAmt is inception notional"
    [ "rejected_exposure_field\tNVDL\tfield=nport_notional_amt problem=inception_notional"
    ]
    (swap "NVDL" Nport_notional_amt);
  only
    "a GraniteShares daily field on a Direxion fund is rejected"
    [ "rejected_exposure_field\tAAPU\tfield=gs_daily_market_notional \
       problem=other_issuer_field"
    ]
    (swap "AAPU" Gs_daily_market_notional);
  only
    "a mislabelled issuer does not unlock the other issuer's field"
    [ "rejected_exposure_field\tAAPU\tfield=gs_daily_market_notional \
       problem=other_issuer_field"
    ; "wrong_issuer\tAAPU\texpected=direxion got=graniteshares"
    ]
    (replace
       "AAPU"
       (fun r ->
          { r with
            f_issuer = Graniteshares
          ; swaps = [ { field = Gs_daily_market_notional; amount = 2. } ]
          })
       full_rows);
  only
    "one ambiguous line poisons the fund, no partial sum"
    [ "mixed_exposure_fields\tAAPU\tfields=nport_val_usd,nport_notional_amt"
    ; "rejected_exposure_field\tAAPU\tfield=nport_val_usd problem=fair_value"
    ]
    (replace
       "AAPU"
       (fun r ->
          { r with
            swaps =
              [ { field = Nport_notional_amt; amount = 2. }
              ; { field = Nport_val_usd; amount = 0.05 }
              ]
          })
       full_rows);
  (* Review of PR #18: the same GraniteShares swap book reported as N-PORT
     valUSD and as the daily Market/Notional Value used to be summed into
     beta0 = 4 and pass the sign check. *)
  only
    "two descriptions of one swap book are never summed"
    [ "mixed_exposure_fields\tNVDL\tfields=nport_val_usd,gs_daily_market_notional" ]
    (replace
       "NVDL"
       (fun r ->
          { r with
            swaps =
              [ { field = Gs_daily_market_notional; amount = 2. }
              ; { field = Nport_val_usd; amount = 2. }
              ]
          })
       full_rows);
  let c =
    ok_checked
      (replace
         "NVDL"
         (fun r ->
            { r with
              swaps =
                [ { field = Gs_daily_market_notional; amount = 1.25 }
                ; { field = Gs_daily_market_notional; amount = 0.75 }
                ]
            })
         full_rows)
  in
  expect "several counterparty lines of one field are summed" (beta0 c "NVDL" = 2.);
  only
    "non-finite amount"
    [ "invalid_amount\tGGLL\tvalue=nan" ]
    (replace "GGLL" (fun r -> { r with direct_equity = Float.nan }) full_rows);
  List.iter
    (fun (label, a0, shown) ->
       only
         ("invalid net assets " ^ label)
         [ "invalid_net_assets\tAMZD\tvalue=" ^ shown ]
         (replace
            "AMZD"
            (fun r ->
               { r with
                 net_assets = a0
               ; swaps = [ { field = Nport_notional_amt; amount = -1. } ]
               })
            full_rows))
    [ "zero", 0., "0"; "negative", -5., "-5"; "infinite", Float.infinity, "inf" ]
;;

let test_dates () =
  let dated t as_of effective =
    replace t (fun r -> { r with dating = Dated { as_of; effective } }) full_rows
  in
  let day d = { year = 2025; month = 7; day = d } in
  only
    "stale as-of"
    [ "as_of_mismatch\tTSLL\tas_of=2025-07-21 expected=2025-07-22" ]
    (dated "TSLL" (day 21) session);
  only
    "as-of on the decision session is future information"
    [ "as_of_mismatch\tTSLL\tas_of=2025-07-23 expected=2025-07-22" ]
    (dated "TSLL" session session);
  only
    "effective date must be the decision session"
    [ "effective_mismatch\tTSLL\teffective=2025-07-22 expected=2025-07-23" ]
    (dated "TSLL" prior_close prior_close);
  only
    "stale N-PORT period is rejected"
    [ "as_of_mismatch\tNVDU\tas_of=2025-05-31 expected=2025-07-22"
    ; "effective_mismatch\tNVDU\teffective=2025-06-02 expected=2025-07-23"
    ]
    (dated
       "NVDU"
       { year = 2025; month = 5; day = 31 }
       { year = 2025; month = 6; day = 2 });
  only
    "invalid calendar date"
    [ "invalid_date\tTSLL\tdate=2025-2-30" ]
    (dated "TSLL" { year = 2025; month = 2; day = 30 } session);
  only
    "unverified date semantics are rejected, not guessed"
    [ "unverified_dates\tAAPD\tTradeDate D or D+1 unverified" ]
    (replace
       "AAPD"
       (fun r -> { r with dating = Unverified_dating "TradeDate D or D+1 unverified" })
       full_rows);
  let bad_decision d =
    match check d full_rows full_advs with
    | Ok _ -> []
    | Error is -> List.map issue_to_tsv is
  in
  expect
    "decision prior close must precede session"
    (List.mem
       "invalid_decision\tdecision\tprior_close is not before session"
       (bad_decision { decision with prior_close = session }));
  expect
    "decision session must be a calendar date"
    (List.mem
       "invalid_decision\tdecision\tsession is not a calendar date"
       (bad_decision { decision with session = { year = 2025; month = 13; day = 1 } }))
;;

(* Leakage audit (PR 36): [at] must be 15:25 ET on [session], and no decision may
   reach into the protected window. Window dates below are synthetic calendar
   placeholders used only to test the refusal; no data is read. *)
let test_decision_instant () =
  let d y m dd = { year = y; month = m; day = dd } in
  (* Independent civil-day count (Hinnant), so the expected instants do not
     reuse the code under test. *)
  let utc (s : date) hh mm =
    let y = if s.month <= 2 then s.year - 1 else s.year in
    let era = (if y >= 0 then y else y - 399) / 400 in
    let yoe = y - (era * 400) in
    let mp = (s.month + 9) mod 12 in
    let doy = (((153 * mp) + 2) / 5) + s.day - 1 in
    let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
    (((era * 146_097) + doe - 719_468) * 86_400) + (hh * 3600) + (mm * 60)
  in
  let built s p =
    match decision_at_1525_et ~session:s ~prior_close:p with
    | Ok x -> Some x.at
    | Error _ -> None
  in
  expect
    "decision_at_1525_et gives the fixture decision"
    (decision_at_1525_et ~session ~prior_close = Ok decision);
  expect
    "15:25 ET across 2025 and 2026 DST changes (EDT 19:25Z, EST 20:25Z)"
    (List.for_all
       (fun (s, p, h) -> built s p = Some (utc s h 25))
       [ d 2026 3 6, d 2026 3 5, 20
       ; d 2026 3 9, d 2026 3 6, 19
       ; d 2026 10 30, d 2026 10 29, 19
       ; d 2025 10 31, d 2025 10 30, 19
       ; d 2025 11 3, d 2025 10 31, 20
       ; d 2025 3 7, d 2025 3 6, 20
       ; d 2025 3 10, d 2025 3 7, 19
       ]);
  let decision_issues dec =
    match check dec full_rows full_advs with
    | Ok _ -> []
    | Error is -> List.filter (fun i -> issue_code i = "invalid_decision") is
  in
  let late_by k = { decision with at = at + k } in
  expect "decision at 15:25 ET is accepted" (decision_issues decision = []);
  expect
    "decision instant one day after its session is refused"
    (List.map issue_to_tsv (decision_issues (late_by 86_400))
     = [ Printf.sprintf
           "invalid_decision\tdecision\tat=%d is not 15:25 ET on session (expected %d)"
           (at + 86_400)
           at
       ]);
  expect
    "decision instant one second off is refused"
    (decision_issues (late_by 1) <> [] && decision_issues (late_by (-1)) <> []);
  (* The audit's case: a row received at 16:25 ET on the session day. *)
  let late_row =
    replace "MSFD" (fun r -> { r with received = Some (at + 3600) }) full_rows
  in
  expect
    "a mis-dated decision cannot admit a row received after the real 15:25 ET"
    (match check (late_by 86_400) late_row full_advs with
     | Ok _ -> false
     | Error is -> List.exists (fun i -> issue_code i = "invalid_decision") is);
  expect
    "sessions before 2007 are refused (DST rule not implemented)"
    (built (d 2006 7 5) (d 2006 7 3) = None
     && decision_issues { session = d 2006 7 5; prior_close = d 2006 7 3; at = 0 } <> []);
  let refused s p = built s p = None in
  let window_msg =
    "invalid_decision\tdecision\tsession or prior close is in the protected window \
     [2026-11-01, 2027-01-31)"
  in
  expect
    "protected window: decisions touching [2026-11-01, 2027-01-31) are refused"
    (refused (d 2026 11 16) (d 2026 11 13)
     && refused (d 2026 11 2) (d 2026 10 30)
     && refused (d 2027 2 1) (d 2027 1 29)
     && refused (d 2027 2 1) (d 2026 10 30));
  expect
    "protected window: decisions just outside it are built"
    (built (d 2026 10 30) (d 2026 10 29) <> None
     && built (d 2027 2 1) (d 2027 1 31) <> None
     && in_protected_window (d 2026 11 1)
     && in_protected_window (d 2027 1 30)
     && (not (in_protected_window (d 2026 10 31)))
     && not (in_protected_window (d 2027 1 31)));
  let inside =
    { session = d 2026 11 16; prior_close = d 2026 11 13; at = utc (d 2026 11 16) 20 25 }
  in
  expect
    "check refuses a decision in the protected window with a typed issue"
    (List.mem window_msg (List.map issue_to_tsv (decision_issues inside)))
;;

(* Numerics audit (PR 39, D5): swap row order must not change the exposure.
   NVDL with A = 1e9, direct equity 1e9 and swaps that cancel to 1. *)
let test_swap_order () =
  let nvdl swaps =
    replace
      "NVDL"
      (fun r ->
         { r with
           net_assets = 1e9
         ; direct_equity = 1e9
         ; swaps =
             List.map (fun amount -> { field = Gs_daily_market_notional; amount }) swaps
         })
      full_rows
  in
  let rec perms = function
    | [] -> [ [] ]
    | xs ->
      List.concat_map
        (fun x -> List.map (fun p -> x :: p) (perms (List.filter (( <> ) x) xs)))
        xs
  in
  let results =
    List.map
      (fun l ->
         let c = ok_checked (nvdl l) in
         let e = (fund c "NVDL").cf_exposure in
         Int64.bits_of_float e.value, Int64.bits_of_float e.err, beta0 c "NVDL")
      (perms [ 1e16; 1.; -1e16; 2.5e7 ])
  in
  let first = List.hd results in
  expect
    "every swap row order (24) gives identical exposure, bound and beta0"
    (List.length results = 24 && List.for_all (( = ) first) results);
  let _, _, b = first in
  expect
    "the exposure is the exact 1e9 + 1 + 2.5e7"
    (Float.equal b ((1e9 +. 1. +. 2.5e7) /. 1e9))
;;

let test_receipts () =
  only
    "receipt exactly at the decision is allowed"
    []
    (replace "MSFD" (fun r -> { r with received = Some at }) full_rows);
  only
    "receipt after the decision is rejected"
    [ Printf.sprintf "received_after_decision\tMSFD\treceived=%d decision=%d" (at + 1) at
    ]
    (replace "MSFD" (fun r -> { r with received = Some (at + 1) }) full_rows);
  only
    "unknown receipt is rejected"
    [ "unknown_receipt\tMSFD\t" ]
    (replace "MSFD" (fun r -> { r with received = None }) full_rows)
;;

let test_adv () =
  let advs_with f = List.map (fun a -> if a.adv_underlying = "COIN" then f a else a) in
  let adv_issues advs = List.map issue_to_tsv (errors ~advs full_rows) in
  expect
    "missing ADV"
    (adv_issues (List.filter (fun a -> a.adv_underlying <> "COIN") full_advs)
     = [ "missing_adv\tCOIN\t" ]);
  expect
    "duplicate ADV"
    (adv_issues (full_advs @ [ List.hd full_advs ]) = [ "duplicate_adv\tNVDA\t" ]);
  expect
    "unknown ADV underlying"
    (adv_issues (full_advs @ [ { (List.hd full_advs) with adv_underlying = "META" } ])
     = [ "unknown_adv_underlying\tMETA\t" ]);
  expect
    "non-positive ADV"
    (adv_issues (advs_with (fun a -> { a with adv = 0. }) full_advs)
     = [ "invalid_adv\tCOIN\tvalue=0" ]);
  expect
    "late ADV receipt"
    (adv_issues (advs_with (fun a -> { a with adv_received = Some (at + 60) }) full_advs)
     = [ Printf.sprintf
           "received_after_decision\tADV COIN\treceived=%d decision=%d"
           (at + 60)
           at
       ]);
  let day d = { year = 2025; month = 7; day = d } in
  expect
    "stale ADV window is rejected"
    (adv_issues (advs_with (fun a -> { a with adv_window_end = day 18 }) full_advs)
     = [ "adv_window_mismatch\tCOIN\twindow_end=2025-07-18 expected=2025-07-22" ]);
  expect
    "ADV window ending on the decision session is future information"
    (adv_issues (advs_with (fun a -> { a with adv_window_end = session }) full_advs)
     = [ "adv_window_mismatch\tCOIN\twindow_end=2025-07-23 expected=2025-07-22" ]);
  expect
    "invalid ADV window date"
    (adv_issues
       (advs_with
          (fun a -> { a with adv_window_end = { year = 2025; month = 4; day = 31 } })
          full_advs)
     = [ "invalid_date\tADV COIN\tdate=2025-4-31" ]);
  expect
    "unknown ADV receipt"
    (adv_issues (advs_with (fun a -> { a with adv_received = None }) full_advs)
     = [ "unknown_receipt\tADV COIN\t" ])
;;

let test_codes () =
  let all =
    errors
      ~advs:[]
      [ { (row (List.hd frozen_roster)) with f_ticker = "X\tY"; received = None } ]
  in
  expect
    "issue codes are stable snake_case"
    (List.for_all
       (fun c -> String.for_all (fun ch -> ch = '_' || (ch >= 'a' && ch <= 'z')) c)
       (codes all));
  expect
    "TSV rows have exactly three fields"
    (List.for_all
       (fun i -> List.length (String.split_on_char '\t' (issue_to_tsv i)) = 3)
       all);
  expect
    "issues are sorted"
    (let s = List.map issue_to_tsv all in
     s = List.sort compare s);
  expect
    "ranking rejects an underlying outside the roster"
    (match delta_s (ok_checked full_rows) "META" ~r_a:0. ~r_late:0. with
     | _ -> false
     | exception Invalid_argument _ -> true);
  expect
    "ranking rejects a non-finite return"
    (match delta_s (ok_checked full_rows) "AAPL" ~r_a:Float.nan ~r_late:0. with
     | _ -> false
     | exception Invalid_argument _ -> true)
;;

let () =
  print_endline "f3_input: checked F3 decision boundary (synthetic)";
  test_roster ();
  test_aapd_regression ();
  test_exact_tie ();
  test_guarded_and_access ();
  test_adv_mean_near_tie ();
  test_consistency ();
  test_permutation ();
  test_identity ();
  test_exposure ();
  test_swap_order ();
  test_dates ();
  test_decision_instant ();
  test_receipts ();
  test_adv ();
  test_codes ();
  print_endline "f3_input tests passed"
;;

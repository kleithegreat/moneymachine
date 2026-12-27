(* Small runs of the synthetic lab: determinism, separation of populations and
   the properties the tables are read for. *)

module L = F3_lab
module D = F3_diagnostics
module M = F3_market
module O = F3_observe
module S = F3_select

let checks = ref 0

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  incr checks
;;

let size = { L.seeds = 1; sessions = 80 }

let run ?(size = size) ?(market = M.concentrated) ?(config = L.base_config) label =
  (L.run size { L.label; market; config }).summary
;;

let test_deterministic () =
  let cells = List.concat_map (fun (t : L.table) -> t.cells) L.tables in
  let labels = List.map (fun (c : L.cell) -> c.label) cells in
  expect "tables have rows" (List.length labels > 30);
  let few = List.filteri (fun i _ -> i mod 9 = 0) cells in
  let small = { L.seeds = 1; sessions = 40 } in
  let json rs = List.map (fun r -> Yojson.Safe.to_string (L.result_to_json r)) rs in
  expect
    "the number of domains does not matter"
    (json (L.run_all ~jobs:1 small few) = json (L.run_all ~jobs:3 small few))
;;

let zero_flow = { L.base_config with flow = O.Zero_flow }

let test_no_flow () =
  let s = run ~config:zero_flow "no flow" in
  expect "no sign flips without flows" (s.q_sign.num = 0 && s.q_sign.den > 300);
  expect "books almost never differ" (s.executable * 20 < s.decided);
  expect "and never robustly" (s.robust = 0 && s.reach_above_shock = 0);
  let turnover t = (run ~market:(M.with_turnover t M.concentrated) "t").executable in
  let a = turnover 0.02
  and b = turnover 0.4 in
  expect
    "disagreement grows with ETF turnover, though no creation is real"
    (a < b && 2 * b > s.decided)
;;

(* Abstention alone makes positions differ, with no information in the score. *)
let test_abstention () =
  let contract =
    match
      S.contract
        ~name:"flat"
        ~rule:Opposing_signs
        ~pairs:2
        ~infeasible:Substitute
        ~abstention:Flat_unless_robust
        ~leg_usd:20_000.
        ~max_participation:None
        ~frozen:true
    with
    | Ok c -> c
    | Error m -> failwith m
  in
  let s = run ~config:{ zero_flow with contract } "abstain" in
  expect "most sessions differ" (2 * s.executable > s.decided);
  expect
    "all of them flat against a naive book"
    (List.map fst s.kinds = [ "structural_flat" ]);
  expect "all counted as abstaining" (s.abstained = s.executable);
  expect "none robust" (s.robust = 0)
;;

(* The box is not vacuous: large one-way trading does produce books and
   disagreements that survive it. *)
let test_box () =
  let market =
    M.with_turnover 2. { M.concentrated with imbalance = 1.; premium_persistence = 1. }
  in
  let contract =
    match
      S.contract
        ~name:"one"
        ~rule:Opposing_signs
        ~pairs:1
        ~infeasible:Substitute
        ~abstention:Always_trade
        ~leg_usd:20_000.
        ~max_participation:None
        ~frozen:true
    with
    | Ok c -> c
    | Error m -> failwith m
  in
  let s = run ~market ~config:{ L.base_config with contract } "box" in
  expect "robust disagreements exist" (s.robust > 0);
  expect "books that survive exist" (s.robust_books > 0 && s.robust <= s.executable);
  let with_error = List.map snd s.robust_with_exposure in
  expect
    "an exposure error only removes them"
    (List.for_all (fun n -> n <= s.robust) with_error)
;;

let test_populations () =
  let market =
    { M.concentrated with
      hazards = { M.no_hazards with missing = 0.01; quote_gap = 0.02 }
    }
  in
  let s = run ~market "gaps" in
  expect
    "scheduled > checked > decided"
    (s.scheduled = 60 && s.checked < s.scheduled && s.decided < s.checked);
  expect
    "each loss is named"
    (List.mem_assoc "stale_only" s.stopped && List.mem_assoc "stale_quote" s.stopped);
  let empty = D.summarize ~exposure_errors:[] [] in
  expect
    "no observation, no rate"
    (empty.scheduled = 0 && Float.is_nan (D.quantile empty.flow_over_assets 0.5))
;;

let test_pnl () =
  let m u price =
    { S.m_underlying = u; price; dollar_adv = 1e9; buy = Allowed; sell_short = Allowed }
  in
  let v =
    D.pnl_bp
      ~cost_bp:12.
      L.base_contract
      [ m "A" 100.; m "B" 50. ]
      ~returns:[ "A", 0.01; "B", -0.005 ]
      [ "A", 200; "B", -400 ]
  in
  expect "150 bp gross less 12" (Float.abs (v -. 138.) < 1e-9);
  expect
    "a flat book costs nothing"
    (D.pnl_bp ~cost_bp:12. L.base_contract [] ~returns:[] [] = 0.)
;;

let () =
  test_deterministic ();
  test_no_flow ();
  test_abstention ();
  test_box ();
  test_populations ();
  test_pnl ();
  (match L.session_report ~seed:1 ~index:0 with
   | Ok (head :: _ :: _) ->
     expect "session report is labelled" (String.starts_with ~prefix:"synthetic\t" head)
   | _ -> expect "session report" false);
  expect "power report" (List.length (L.power_report ()) > 20);
  Printf.printf "f3_lab: %d checks passed\n" !checks
;;

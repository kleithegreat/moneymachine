open Calibration

let failures = ref 0

let check label ok =
  if not ok
  then (
    incr failures;
    Printf.eprintf "FAIL %s\n%!" label)
;;

let close tol a b = Float.abs (a -. b) <= tol

let index_of family =
  let rec go i = if families.(i) = family then i else go (i + 1) in
  go 0
;;

(* Abstention: zero-score option, first label on ties, penalty can abstain. *)
let () =
  check "negative best abstains" (select [| -0.1; -0.2; -0.3; -0.01 |] = abstain);
  check "zero best abstains" (select [| 0.; -0.2; -0.3; -0.01 |] = abstain);
  check "first label breaks ties" (select [| -0.1; 0.2; 0.3; 0.3 |] = 2);
  let scores = [| 0.05; -0.1; 0.02; 0.08 |] in
  let adjusted = Array.map (fun s -> s -. sqrt (1. /. 96.)) scores in
  check "leader picks positive" (select scores = 3);
  check "penalty forces abstain" (select adjusted = abstain);
  check "abstain realizes zero" (realized [| 1.; 1.; 1.; 1. |] abstain = 0.);
  check "pick realizes its mean" (realized [| 0.; 0.; 0.5; 0. |] 2 = 0.5)
;;

(* Training reads only 96 phase-0 rows and never calls scoring. *)
let () =
  let ws = make_workspace () in
  let seen = ref [] in
  let spy family seed phase n sums =
    seen := (phase, n) :: !seen;
    draw_rounds family seed phase n sums
  in
  for index = 0 to 2 do
    for market = 0 to 49 do
      train ~draw:spy ws families.(index) (seed ~index market)
    done
  done;
  check
    "training does not populate scoring arrays"
    (ws.fresh = Array.make 4 0. && ws.twin = Array.make 4 0.);
  check "training draws one block per market" (List.length !seen = 150);
  check
    "training draws only phase-0 training rows"
    (List.for_all (fun x -> x = (training_phase, training_rounds)) !seen);
  (* Scoring between two trainings cannot change the decision. *)
  let family = families.(0) in
  train ws family 7;
  let l = ws.leader
  and p = ws.penalized in
  score ws family 7;
  train ws family 7;
  check "decision independent of scoring" (ws.leader = l && ws.penalized = p)
;;

(* Null family: returns and paired twins are identical. *)
let () =
  let index = index_of Null in
  let ws = make_workspace () in
  for market = 0 to 199 do
    score ws Null (seed ~index market);
    check (Printf.sprintf "null twin identity market %d" market) (ws.fresh = ws.twin)
  done;
  let s = summarize ~markets:200 index in
  check "null leader fresh = twin" (s.leader_fresh = s.leader_twin);
  check "null penalized fresh = twin" (s.penalized_fresh = s.penalized_twin);
  check "null diff mean = twin" (s.diff_mean = s.twin_diff_mean);
  check "null diff sd = twin" (s.diff_sd = s.twin_diff_sd)
;;

(* Candidate means against theory: driver 0.29, correlated counterpart 0.14,
   unrelated -0.01; every twin -0.01. 819,200 rounds: SE ~ 0.0011. *)
let () =
  let expected = function
    | Majority -> [| 0.14; 0.14; 0.14; 0.29 |]
    | Single -> [| 0.29; -0.01; -0.01; 0.14 |]
    | Null -> [| -0.01; -0.01; -0.01; -0.01 |]
  in
  Array.iteri
    (fun index family ->
       let fresh, twin = candidate_means ~markets:200 index in
       Array.iteri
         (fun id e ->
            check
              (Printf.sprintf
                 "%s %s fresh mean %.5f"
                 (name family)
                 candidates.(id)
                 fresh.(id))
              (close 0.01 fresh.(id) e);
            check
              (Printf.sprintf
                 "%s %s twin mean %.5f"
                 (name family)
                 candidates.(id)
                 twin.(id))
              (close 0.01 twin.(id) (-0.01)))
         (expected family))
    families
;;

(* Summary aggregation matches an independent two-pass recomputation. *)
let () =
  let markets = 300 in
  Array.iteri
    (fun index family ->
       let ws = make_workspace () in
       let l = Array.make markets 0.
       and p = Array.make markets 0.
       and l' = Array.make markets 0.
       and p' = Array.make markets 0. in
       let lc = ref 0
       and pc = ref 0
       and dis = ref 0 in
       for market = 0 to markets - 1 do
         let seed = seed ~index market in
         train ws family seed;
         score ws family seed;
         if ws.leader <> abstain then incr lc;
         if ws.penalized <> abstain then incr pc;
         if ws.leader <> ws.penalized then incr dis;
         l.(market) <- realized ws.fresh ws.leader;
         p.(market) <- realized ws.fresh ws.penalized;
         l'.(market) <- realized ws.twin ws.leader;
         p'.(market) <- realized ws.twin ws.penalized
       done;
       let m = Float.of_int markets in
       let mean a = Array.fold_left ( +. ) 0. a /. m in
       let sd a =
         let mu = mean a in
         sqrt (Array.fold_left (fun acc x -> acc +. ((x -. mu) ** 2.)) 0. a /. (m -. 1.))
       in
       let d = Array.map2 ( -. ) p l
       and d' = Array.map2 ( -. ) p' l' in
       let s = summarize ~markets index in
       let ok label a b =
         check (Printf.sprintf "%s %s %g vs %g" (name family) label a b) (close 1e-12 a b)
       in
       ok "leader coverage" s.leader_coverage (Float.of_int !lc /. m);
       ok "penalized coverage" s.penalized_coverage (Float.of_int !pc /. m);
       ok "disagreement" s.disagreement (Float.of_int !dis /. m);
       ok "leader fresh" s.leader_fresh (mean l);
       ok "penalized fresh" s.penalized_fresh (mean p);
       ok "leader twin" s.leader_twin (mean l');
       ok "penalized twin" s.penalized_twin (mean p');
       ok "diff mean" s.diff_mean (mean d);
       ok "diff sd" s.diff_sd (sd d);
       ok "twin diff mean" s.twin_diff_mean (mean d');
       ok "twin diff sd" s.twin_diff_sd (sd d');
       check
         (name family ^ " markets needed")
         (s.markets_needed = Calibration.markets_needed s.diff_sd))
    families
;;

(* Interleaved seeds never collide across families. *)
let () =
  let seen = Hashtbl.create (3 * markets_per_family) in
  for index = 0 to 2 do
    for market = 0 to markets_per_family - 1 do
      Hashtbl.replace seen (seed ~index market) ()
    done
  done;
  check "seeds distinct" (Hashtbl.length seen = 3 * markets_per_family);
  check "markets needed for sd 0.1" (markets_needed 0.1 = Some 785);
  check "markets needed undefined for sd 0" (markets_needed 0. = None)
;;

let () =
  if !failures > 0
  then (
    Printf.eprintf "calibrate_test: %d failure(s)\n" !failures;
    exit 1)
  else print_endline "calibrate_test: ok"
;;

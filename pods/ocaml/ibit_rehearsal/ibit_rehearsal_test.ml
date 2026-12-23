module R = Ibit_rehearsal
module V = Ibit_verdict

let check name ok = if not ok then failwith ("FAILED: " ^ name)

(* ---- Verdict precedence on hand-built evidence ---------------------------- *)

let all_pass tier =
  List.map (fun name -> { V.tier; name; outcome = V.Pass; detail = "" }) (V.required tier)
;;

let with_outcome tier name outcome =
  List.map
    (fun (f : V.finding) -> if f.name = name then { f with outcome } else f)
    (all_pass tier)
;;

let boom tier = lazy (failwith ("tier forced: " ^ V.tier_name tier))

let ev
      ?(m = lazy (all_pass V.Machinery))
      ?(s = lazy (all_pass V.Support))
      ?(e = lazy (all_pass V.Economics))
      ?(f = lazy (all_pass V.Falsifier))
      ?(i = lazy (all_pass V.Inference))
      ()
  =
  { V.machinery = m; support = s; economics = e; falsifiers = f; inference = i }
;;

let is_hold = function
  | V.Hold _ -> true
  | _ -> false
;;

let is_kill = function
  | V.Archive_kill _ -> true
  | _ -> false
;;

let is_inc = function
  | V.Inconclusive_hold _ -> true
  | _ -> false
;;

let test_precedence () =
  check "all pass" ((V.decide (ev ())).verdict = V.Archive_pass);
  (* A machinery failure is a HOLD and never forces the later tiers. *)
  let d =
    V.decide
      (ev
         ~m:(lazy (with_outcome V.Machinery "coverage" V.Fail))
         ~s:(boom V.Support)
         ~e:(boom V.Economics)
         ~f:(boom V.Falsifier)
         ~i:(boom V.Inference)
         ())
  in
  check "machinery fail holds" (is_hold d.verdict);
  check
    "later tiers not judged"
    (d.not_judged = [ V.Support; V.Economics; V.Falsifier; V.Inference ]);
  (* Support failure holds even when economics would kill. *)
  let d =
    V.decide
      (ev
         ~s:(lazy (with_outcome V.Support "support_net_s" V.Fail))
         ~e:(boom V.Economics)
         ~f:(boom V.Falsifier)
         ~i:(boom V.Inference)
         ())
  in
  check "support fail holds" (is_hold d.verdict);
  (* Nonpositive economics kill, without computing inference. *)
  let d =
    V.decide
      (ev ~e:(lazy (with_outcome V.Economics "net_s" V.Fail)) ~i:(boom V.Inference) ())
  in
  check "economics fail kills" (is_kill d.verdict);
  let d =
    V.decide
      (ev
         ~f:(lazy (with_outcome V.Falsifier "wrong_sign_point" V.Fail))
         ~i:(boom V.Inference)
         ())
  in
  check "falsifier fail kills" (is_kill d.verdict);
  (* An unmeasurable economic quantity is machinery: HOLD, not KILL. *)
  let d =
    V.decide
      (ev
         ~e:(lazy (with_outcome V.Economics "beta" V.Unmeasurable))
         ~i:(boom V.Inference)
         ())
  in
  check "unmeasurable economics holds" (is_hold d.verdict);
  let d = V.decide (ev ~i:(lazy (with_outcome V.Inference "p_clock" V.Fail)) ()) in
  check "inference fail inconclusive" (is_inc d.verdict);
  let d =
    V.decide (ev ~i:(lazy (with_outcome V.Inference "p_clock" V.Unmeasurable)) ())
  in
  check "unmeasurable inference holds" (is_hold d.verdict);
  (* Shape defects: a missing, repeated, misfiled or unknown required finding is a HOLD. *)
  let d = V.decide (ev ~e:(lazy (List.tl (all_pass V.Economics))) ()) in
  check "missing finding holds" (is_hold d.verdict);
  let d =
    V.decide (ev ~e:(lazy (all_pass V.Economics @ [ List.hd (all_pass V.Economics) ])) ())
  in
  check "repeated finding holds" (is_hold d.verdict);
  let d =
    V.decide
      (ev
         ~e:
           (lazy
             (List.map
                (fun (f : V.finding) -> { f with tier = V.Inference })
                (all_pass V.Economics)))
         ())
  in
  check "misfiled finding holds" (is_hold d.verdict);
  let d =
    V.decide
      (ev
         ~f:
           (lazy
             ({ V.tier = V.Falsifier; name = "invented"; outcome = V.Pass; detail = "" }
              :: all_pass V.Falsifier))
         ())
  in
  check "unknown finding holds" (is_hold d.verdict)
;;

(* ---- Planted scenarios ------------------------------------------------------ *)

let find results name = List.find (fun (r : R.result) -> r.scenario.name = name) results

let diag (r : R.result) name =
  List.find_opt (fun (f : V.finding) -> f.name = name) r.economics_diagnostic
;;

let test_scenarios () =
  let results = List.map (fun sc -> R.run sc) R.scenarios in
  List.iter
    (fun (r : R.result) ->
       Printf.printf "%-22s %s\n%!" r.scenario.name (V.verdict_name r.decision.verdict);
       if not r.matches
       then (
         match r.decision.verdict with
         | V.Hold fs | V.Archive_kill fs | V.Inconclusive_hold fs ->
           List.iter
             (fun (f : V.finding) ->
                Printf.printf "    %s %s: %s\n" (V.outcome_name f.outcome) f.name f.detail)
             fs
         | V.Archive_pass -> ()))
    results;
  List.iter
    (fun (r : R.result) -> check ("scenario " ^ r.scenario.name) r.matches)
    results;
  (* Separation: a HOLD reports economics only as an unjudged diagnostic, whatever its sign. *)
  let held = [ "delayed"; "sparse"; "stale"; "source_hold"; "null_and_source_hold" ] in
  List.iter
    (fun n ->
       let r = find results n in
       check (n ^ " economics not judged") (List.mem V.Economics r.decision.not_judged);
       check
         (n ^ " no economic finding judged")
         (List.for_all (fun (f : V.finding) -> f.tier <> V.Economics) r.decision.judged))
    held;
  (match diag (find results "null_and_source_hold") "net_s" with
   | Some f -> check "masked null is nonpositive" (f.outcome = V.Fail)
   | None -> check "masked null diagnostic present" false);
  (match diag (find results "sparse") "net_s" with
   | Some f -> check "sparse diagnostic is positive" (f.outcome = V.Pass)
   | None -> check "sparse diagnostic present" false);
  (match (find results "delayed").proxy_net_s with
   | Some x -> check "delayed proxy positive" (x > 0.)
   | None -> check "delayed proxy present" false);
  (* A KILL never computes inference. *)
  List.iter
    (fun (r : R.result) ->
       match r.decision.verdict with
       | V.Archive_kill _ ->
         check
           (r.scenario.name ^ " kill skips inference")
           (List.mem V.Inference r.decision.not_judged)
       | _ -> ())
    results;
  let j = R.report results in
  check
    "report schema"
    (Yojson.Safe.Util.(member "schema" j |> to_string) = "mm-ibit-rehearsal/1")
;;

(* A day on which only the baseline traded, or only S, stays in the average. *)
let test_policy () =
  let e x = Some (Some x) in
  check "policy: both traded" (R.policy_difference [ e 10., e 4.; e 10., e 4. ] = Some 3.);
  check
    "policy: a baseline gain missed by S counts against S"
    (R.policy_difference [ e 10., e 4.; None, e 26. ] = Some (-5.));
  check
    "policy: a loss S stood aside from counts for S"
    (R.policy_difference [ e 10., e 4.; None, e (-2.) ] = Some 2.);
  check
    "policy: an unknown value is unknown"
    (R.policy_difference [ e 1., Some None ] = None);
  check "policy: no sessions" (R.policy_difference [] = None)
;;

let () =
  test_precedence ();
  test_policy ();
  test_scenarios ();
  print_endline "ibit_rehearsal: all tests passed"
;;

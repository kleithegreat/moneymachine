(* Synthetic checks for Ibit_support: per-endpoint date and week floors (the registered
   76/108 counterexample), identification shares, slow-era measurement gates, J and the
   calendar helpers. All events and dates are constructed here. *)

open Ibit_support
module H = Hl_flow_shock

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let day = H.days_of_civil

(* Weekday, non-closure dates in the archival interval, ascending. *)
let sessions =
  let rec go d acc =
    if d > day 2026 10 31
    then List.rev acc
    else (
      let wd = H.weekday d in
      if wd = 0 || wd = 6 || List.mem d H.nyse_2026_closed
      then go (d + 1) acc
      else go (d + 1) (d :: acc))
  in
  go (day 2026 4 3) []
;;

let every k xs = List.filteri (fun i _ -> i mod k = 0) xs
let take n xs = List.filteri (fun i _ -> i < n) xs

let good_m =
  { accepted_triggers = 100; timely_fresh = 50; admitted = 100; admitted_j = 25 }
;;

let holds r =
  match r.verdict with
  | Support_adequate -> []
  | Hold hs -> hs
;;

let ep r e = List.find (fun s -> s.endpoint = e) r.endpoints

let test_calendar () =
  check "2026-06-15 is fast" (era_of_date (day 2026 6 15) = Some Fast);
  check "2026-06-16 is slow" (era_of_date (day 2026 6 16) = Some Slow);
  check "2026-04-03 is fast" (era_of_date (day 2026 4 3) = Some Fast);
  check "2026-04-02 is outside" (era_of_date (day 2026 4 2) = None);
  check "2026-10-31 is slow" (era_of_date (day 2026 10 31) = Some Slow);
  check "2026-11-01 is outside" (era_of_date (day 2026 11 1) = None);
  let mon = day 2026 6 22 in
  check "Monday to Sunday share a week" (week_of_date mon = week_of_date (mon + 6));
  check "Sunday and next Monday differ" (week_of_date (mon + 6) <> week_of_date (mon + 7));
  check
    "Sunday before belongs to the prior week"
    (week_of_date (mon - 1) = week_of_date mon - 1)
;;

let test_j () =
  let u = 1_000_000 in
  let base =
    { u
    ; d = u + 12_000
    ; e_b0 = u - 70_000
    ; e_b1 = u + 10_000
    ; intermediate_known = [ u + 5_000 ]
    }
  in
  check "J holds on a strict check" (strict_j base);
  (* H-1 example: known at +10 s, aged 6 s: fresh for the detector, fails J. *)
  check
    "check known at +10 s aged 6 s fails J"
    (not (strict_j { base with d = u + 10_000; e_b1 = u + 4_000 }));
  check
    "e_b1 one ms short of u+10 s fails"
    (not (strict_j { base with e_b1 = u + 9_999 }));
  check
    "book gap one ms short of 70 s fails"
    (not (strict_j { base with e_b0 = base.e_b1 - 69_999 }));
  check
    "intermediate known exactly at u or d does not count"
    (not (strict_j { base with intermediate_known = [ u; u + 12_000 ] }));
  check
    "no intermediate book fails"
    (not (strict_j { base with intermediate_known = [] }))
;;

(* 108 admissions: 38 dates with two events matched to both baselines (76), and 32
   dates with one unmatched event. Replenished matches are generous, so only the
   per-endpoint floor on the baseline comparison can fail. *)
let fixture_76_108 () =
  let dates = take 70 (every 2 sessions) in
  let doubles = List.filteri (fun i _ -> i * 38 / 70 <> (i + 1) * 38 / 70) dates in
  let singles = List.filter (fun d -> not (List.mem d doubles)) dates in
  let id = ref 0 in
  let ev date both =
    incr id;
    { eid = !id; date; b0 = both; b1 = both; r = true }
  in
  List.concat_map (fun d -> [ ev d true; ev d true ]) doubles
  @ List.map (fun d -> ev d false) singles
;;

let test_counterexample () =
  let evs = fixture_76_108 () in
  let r = assess good_m evs in
  let base = ep r Baselines
  and net = ep r Net_s in
  check "fixture has 108 admissions" (net.n = 108);
  check "fixture has 70 admission dates" (net.dates = 70);
  check "76 matched to both baselines" (base.n = 76);
  check "baseline support spans 38 dates" (base.dates = 38);
  check "baseline support still spans 20+ weeks" (base.weeks >= 20);
  check "76/108 clears the 70% share" (10 * 76 >= 7 * 108);
  (* Counterexample: a pooled check over all admissions passes this fixture. *)
  let pooled_ok =
    net.n >= 100 && net.dates >= 70 && 10 * base.n >= 7 * net.n && net.dates >= 50
  in
  check "pooled date counting would pass 76/108" pooled_ok;
  check "76/108 on 38 dates fails the gate" (r.verdict <> Support_adequate);
  check
    "the failure is the baseline endpoint's 50-date floor"
    (holds r = [ Few_endpoint_dates (Baselines, 38) ])
;;

let adequate_events () =
  let dates = take 120 sessions in
  List.mapi
    (fun i d -> { eid = i; date = d; b0 = true; b1 = true; r = i mod 3 <> 0 })
    dates
;;

let test_positive_and_boundaries () =
  let evs = adequate_events () in
  let r = assess good_m evs in
  check "positive control is adequate" (r.verdict = Support_adequate);
  let repl = ep r Replenished in
  check "S/R pairs counted on their own dates" (repl.n = 80 && repl.dates = 80);
  check "slow S/R dates counted" (repl.slow_dates >= 25);
  check
    "timely share 49/100 holds"
    (holds (assess { good_m with timely_fresh = 49 } evs)
     = [ Slow_timely_share { timely = 49; triggers = 100 } ]);
  check
    "J share 24/100 holds"
    (holds (assess { good_m with admitted_j = 24 } evs)
     = [ Slow_j_share { j = 24; admitted = 100 } ]);
  check
    "empty slow triggers hold"
    (holds (assess { good_m with accepted_triggers = 0; timely_fresh = 0 } evs)
     = [ Empty_slow_triggers ]);
  check
    "empty slow admissions hold"
    (holds (assess { good_m with admitted = 0; admitted_j = 0 } evs)
     = [ Empty_slow_admissions ]);
  check
    "numerator above denominator is invalid"
    (holds (assess { good_m with timely_fresh = 101 } evs) = [ Invalid_measurement ]);
  (* Exactly 70% with both baselines passes; one fewer fails. *)
  let share k =
    (* keep [k] of 120 matched to both, spread evenly across the dates *)
    List.mapi
      (fun i e -> if i * k / 120 <> (i + 1) * k / 120 then e else { e with b0 = false })
      evs
  in
  check "84/120 baselines adequate" ((assess good_m (share 84)).verdict = Support_adequate);
  check
    "83/120 baselines holds"
    (List.mem
       (Baseline_share { both = 83; admitted = 120 })
       (holds (assess good_m (share 83))))
;;

let test_invalid () =
  let evs = adequate_events () in
  let dup = List.hd evs :: evs in
  check
    "duplicate event id holds"
    (List.mem (Invalid_event 0) (holds (assess good_m dup)));
  let outside = { eid = 999; date = day 2026 11 2; b0 = true; b1 = true; r = true } in
  check
    "event outside the archival interval holds"
    (List.mem (Invalid_event 999) (holds (assess good_m (evs @ [ outside ]))));
  check
    "no events: every identification floor holds"
    (List.mem (Few_admissions 0) (holds (assess good_m [])))
;;

let () =
  test_calendar ();
  test_j ();
  test_counterexample ();
  test_positive_and_boundaries ();
  test_invalid ();
  if !failures > 0
  then (
    Printf.printf "%d FAIL\n" !failures;
    exit 1)
  else print_endline "all ibit_support checks passed"
;;

(* Wave 23O calibration, the fast part: fixed seeds, no wild bootstrap. The full tables
   come from rt_null_main and rt_match_main. [gap] and [judgment] never fail the suite;
   see wiki/systems/red-team-w23.md. *)

open Rt_null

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

let sims = 1500

(* False positives of the frozen lower bound, percent; nominal 2.5. *)
let size ?missing w =
  let t = simulate ?missing ~seed:9 ~sims ~reps:0 w in
  let pct a b = 100. *. float_of_int a /. float_of_int (max 1 b) in
  Printf.printf
    "     %-32s bound > 0 %4.1f%%, support met %5.1f%%\n"
    (w.name ^ if missing = None then "" else ", worst 5% lost")
    (pct t.mean_lcb sims)
    (pct t.supported sims);
  pct t.mean_lcb sims, pct t.supported sims
;;

(* 1,500 runs at a true 2.5% stay under 4% but for one seed in ten thousand. *)
let calibrated name w = check (name ^ ": size at most nominal") (fst (size w) < 4.)

let () =
  calibrated "independent" plain;
  calibrated
    "session dependence"
    { plain with name = "session share 0.3"; day_share = 0.3 };
  calibrated "week dependence" { plain with name = "week share 0.3"; week_share = 0.3 };
  calibrated "heavy tails" { plain with name = "t3 tails"; tail = T3 };
  calibrated
    "eras of unequal variance"
    { plain with name = "slow era 2x SD"; slow_sd = 2. };
  judgment
    "IBIT: weeks that resemble the week before break the 2.5% level, support still met"
    (let up, sup =
       size
         { plain with name = "week share 0.3, AR 0.6"; week_share = 0.3; week_ar = 0.6 }
     in
     up > 6. && sup > 50.);
  judgment
    "IBIT: losing the worst 5% of outcomes passes the 95% coverage floor and the bound"
    (fst (size ~missing:0.05 plain) > 10.);
  judgment
    "IBIT: at the 75-pair floor, noise alone fails N_eff >= 50 for independent events"
    (snd (size { floor_ with name = "floor: independent normal" }) < 90.);
  gap
    "IBIT: plus_one_p counts NaN draws as beaten, giving the smallest p-value"
    (I.plus_one_p ~actual:0. (Array.make 9_999 Float.nan) <= 1e-4);
  if !failures > 0 then exit 1
;;

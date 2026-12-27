(* Wave 23N and 23O attacks on the 13F screen. Synthetic worlds only, none with anything
   to find.

   [check] fails the suite; [gap] prints [GAP] while a defect reproduces and [fixed] once
   it does not; [judgment] marks a convention question for Kevin. Findings and owners:
   wiki/systems/red-team-w23.md. *)

open Rt_13f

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

(* ---- 1. The CUSIP to issuer mapping has no time ---- *)

let up c = c, 100, 200

(* Two filers, two CUSIPs. Only a mapping that says both CUSIPs are one issuer gives a
   crossing, and nothing in the input can say when that became known. *)
let two =
  [ mgr ~cik:1 ~day:3 (up "XXXXXXXX" :: filler 1)
  ; mgr ~cik:2 ~day:4 (up "YYYYYYYY" :: filler 2)
  ]
;;

let events issuers = List.length (R.run (input ~issuers two) base).R.events

let test_mapping () =
  let apart = [ "XXXXXXXX", "OLD-X"; "YYYYYYYY", "OLD-Y" ]
  and merged = [ "XXXXXXXX", "NEW"; "YYYYYYYY", "NEW" ] in
  gap
    "13F: a merger mapping learned later creates an earlier decision, unmarked"
    (events apart = 0
     && events merged = 1
     && (R.run (input ~issuers:merged two) base).issuer_mapping <> R.Undated_issuers);
  let dated known =
    let d at (d_cusip, d_issuer) = { R.d_cusip; d_issuer; d_known_at = at } in
    let s =
      R.run
        ~dated_issuers:(List.map (d 0) apart @ List.map (d known) merged)
        (input ~issuers:[] two)
        base
    in
    List.length s.R.events
  in
  check
    "13F: a dated merger moves only filings after it"
    (dated (et "2025-04-04" 10 0 1) = 0
     && dated (et "2025-04-04" 9 0 0) = 0
     && dated (et "2025-04-01" 9 0 0) = 1);
  let run l =
    match events l with
    | n -> Some n
    | exception Invalid_argument _ -> None
  in
  gap
    "13F: a CUSIP mapped to two issuers is resolved by list order"
    (let l = apart @ merged in
     run l <> run (List.rev l))
;;

(* ---- 2. Affiliates not yet known to be affiliates confirm each other ---- *)

let null = { standard with filers = 600; universe = 900; held = 60 }

let test_affiliates () =
  let w = { null with group = 3; copy = 0.9 } in
  let accuracy links =
    let s = sum (List.map (fun seed -> run ~links { w with seed }) [ 1; 2 ]) in
    acc ~credit:0. s s.a
  in
  let known = accuracy At_start
  and late = accuracy At_own_filing in
  Printf.printf
    "     null accuracy: links known %.1f%%, disclosed late %.1f%%\n"
    known
    late;
  check "with every link known, null accuracy is near 50%" (Float.abs (known -. 50.) < 5.);
  judgment
    "13F: outcome families are read as known at the decision, so a late-disclosed \
     affiliate counts as independent confirmation"
    (late > known +. 8.)
;;

(* ---- 3. Raw breadth pays for ties that the decision rule never gives the other arm ---- *)

let test_tie_credit () =
  let s = sum (List.map (fun seed -> run { null with flow = 0.2; seed }) [ 1; 2; 3 ]) in
  let gain credit = acc ~credit s s.a -. acc ~credit s s.b in
  Printf.printf
    "     null improvement on %d decisions: ties wrong %+.1f points, half credit %+.1f\n"
    s.decided
    (gain 0.)
    (gain 0.5);
  check "the adjusted arm never abstains on its own decisions" (s.a.abstain = 0);
  judgment
    "13F: with ties scored wrong, a world with nothing to find clears the 3-point gate"
    (gain 0. >= 3. && Float.abs (gain 0.5) < 2.)
;;

let () =
  test_mapping ();
  test_affiliates ();
  test_tie_credit ();
  if !failures > 0 then exit 1
;;

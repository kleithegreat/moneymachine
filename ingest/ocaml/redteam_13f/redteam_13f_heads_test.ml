(* Attacks on the 13F screen's Wave 23 conventions; conventions as in redteam_13f_test. *)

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

let up c = c, 100, 200

(* The prior report is filed first but received in May, after the current one was. *)
let late_prior (m : R.manager) =
  let at = et "2025-05-20" 10 0 0 in
  { m with
    prior =
      List.map
        (fun ((s : T.submission), rows) ->
           ( { s with
               availability = { s.availability with lo = at; hi = at }
             ; local_received = Some at
             }
           , rows ))
        m.prior
  }
;;

let () =
  let ms =
    List.map
      late_prior
      [ mgr ~cik:1 ~day:3 (up "XXXXXXXX" :: filler 1)
      ; mgr ~cik:2 ~day:4 (up "XXXXXXXX" :: filler 2)
      ]
  in
  let run original_choice =
    let s = R.run (input ~issuers:[ "XXXXXXXX", "X" ] ms) { base with original_choice } in
    List.length s.R.events
  in
  check "certain_order refuses a prior report received later" (run R.Certain_order = 0);
  gap
    "13F: filing_date_then_accession on the known-at clock uses a prior report not yet \
     received at the decision"
    (run R.Filing_date_then_accession > 0);
  if !failures > 0 then exit 1
;;

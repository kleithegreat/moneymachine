(* Wave 21D edge cases for the 13F modules, synthetic only: invented
   accessions, CIKs and CUSIPs, 2025 dates outside the protected window except
   where a case checks that the protected window is refused. Same convention
   as pods/ocaml/numerics_audit: ids in [known_defects] fail today and the run
   fails once one passes, so the fixer removes it here. *)

type outcome =
  | Pass
  | Fail of string

let holds cond msg = if cond then Pass else Fail msg

module T = Thirteenf
module P = Thirteenf_pairs

let submission ~filing_date =
  { T.accession = "0000000001-25-000001"
  ; cik = "0000000001"
  ; submission_type = "13F-HR"
  ; period = "2025-09-30"
  ; filing_date
  ; report_type = Holdings_report
  ; amendment = Original
  ; file_number = ""
  ; crd = ""
  ; availability = { basis = Filing_date_proxy; lo = 1759276800; hi = 1759276800 }
  ; edgar_accepted = None
  ; local_received = None
  ; s_flags = []
  }
;;

(* Filing_day decisions from 2025-10-01 (day 20362) for 30 days. *)
let filing_day_build filing_date =
  P.build
    { clock = Filing_day
    ; threshold = 1
    ; decide_from = 20362 * 86400
    ; decide_until = 20392 * 86400
    ; outcome_span = 86400
    }
    ~families:(P.families_known_since ~known_at:0 [ "0000000001", "F" ])
    [ { sub = submission ~filing_date
      ; cusip = "AAAAAAAA8"
      ; issuer = Some "X"
      ; direction = Increase
      }
    ]
;;

let excluded_unconvertible (b : P.built) =
  List.exists (fun (x : P.exclusion) -> x.reason = Filing_day_unconvertible) b.exclusions
;;

let impossible_date_excluded () =
  (* 2025-09-31 does not exist; it must not become a 2025-10-01 decision. *)
  match filing_day_build "2025-09-31" with
  | b ->
    holds
      (excluded_unconvertible b && b.events = [])
      (Printf.sprintf
         "2025-09-31 accepted: %d events, %d exclusions"
         (List.length b.events)
         (List.length b.exclusions))
  | exception T.Fatal _ -> Pass
;;

let protected_window_by_day_not_string () =
  (* 2026-10-32 rolls to day 20758 = 2026-11-01, inside the protected window,
     but sorts below "2026-11-01" as a string. *)
  match filing_day_build "2026-10-32" with
  | b ->
    holds
      (excluded_unconvertible b)
      (Printf.sprintf
         "2026-10-32 read without refusal or exclusion (%d exclusions)"
         (List.length b.exclusions))
  | exception T.Fatal _ -> Pass
;;

let sub_header =
  "ACCESSION_NUMBER\tFILING_DATE\tSUBMISSIONTYPE\tCIK\tPERIODOFREPORT\tISAMENDMENT\tAMENDMENTNO\tAMENDMENTTYPE\tREPORTTYPE\tACCEPTANCE_DATETIME\tRECEIVED_AT"
;;

let huge_amendment_number () =
  (* Twenty digits pass the all-digits test but not int_of_string. *)
  let line =
    String.concat
      "\t"
      [ "0000000001-25-000002"
      ; "18-FEB-2025"
      ; "13F-HR/A"
      ; "1000001"
      ; "31-DEC-2024"
      ; "Y"
      ; "99999999999999999999"
      ; "RESTATEMENT"
      ; "13F HOLDINGS REPORT"
      ; ""
      ; ""
      ]
  in
  match
    T.load_submissions
      (T.source_of_string (sub_header ^ "\n" ^ line ^ "\n"))
      ~on_exclusion:ignore
  with
  | _ -> Pass
  | exception T.Fatal _ -> Pass
  | exception e -> Fail ("raised " ^ Printexc.to_string e)
;;

let percent_half_up () =
  (* Tie_half: 608.5 of 1111 is 1217/2222 = 54.7704...% *)
  holds (P.percent 1217 2222 = "54.77") ("percent 1217/2222 = " ^ P.percent 1217 2222)
;;

let percent_over_100_rejected () =
  (* 922337.203685478% of 5000 is not a valid share of anything: no numerator. *)
  let ns = P.consistent_numerators ~percent:"922337.203685478" ~denominator:5000 in
  holds
    (ns = [])
    (Printf.sprintf "numerators [%s]" (String.concat "; " (List.map string_of_int ns)))
;;

let cases =
  [ ( "D8"
    , "PR23"
    , "impossible filing date is excluded, not moved"
    , impossible_date_excluded )
  ; ( "D9"
    , "PR23"
    , "protected window checked on the day, not the string"
    , protected_window_by_day_not_string )
  ; "D10", "PR20", "oversized AMENDMENTNO does not crash loading", huge_amendment_number
  ; "S8", "PR23", "percent rounds half up exactly", percent_half_up
  ; ( "D11"
    , "PR23"
    , "percent above 100 has no consistent numerator"
    , percent_over_100_rejected )
  ]
;;

let known_defects = [ "D8"; "D9"; "D10"; "D11" ]

let () =
  let bad = ref [] in
  List.iter
    (fun (id, owner, name, f) ->
       let o =
         try f () with
         | e -> Fail ("raised " ^ Printexc.to_string e)
       in
       let known = List.mem id known_defects in
       match o, known with
       | Pass, false -> Printf.printf "  ok %s %s %s\n" id owner name
       | Fail m, true -> Printf.printf "  known defect %s %s %s: %s\n" id owner name m
       | Pass, true -> bad := (id ^ " passes now: remove it from known_defects") :: !bad
       | Fail m, false -> bad := Printf.sprintf "%s %s %s: %s" id owner name m :: !bad)
    cases;
  if !bad <> []
  then (
    List.iter (Printf.printf "FAIL %s\n") (List.rev !bad);
    exit 1)
;;

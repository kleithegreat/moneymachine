(* Study C: Panama Canal Congestion & U.S. Importer Route-Link Audit Probe.
   Offline synthetic audit & Go/Defer gate evaluator per:
   wiki/research/panama-canal/feasibility.md
   Fully synthetic; no real manifest, EDGAR, or market data. *)

type importer_input =
  { imp_id : string
  ; naive_ea_to_eg_tons : int
  ; naive_ea_to_wc_tons : int
  ; divested_eg_tons : int
  ; suez_eg_tons : int
  ; intermediary_eg_tons : int
  ; redacted_missing_tons : int
  ; exhibit21_matched : bool
  ; dc_corroborated : bool
  ; blinded_eg_pairs : int
  ; blinded_eg_panama : int
  ; wc_audited_tons : int
  ; wc_diverted_tons : int
  }

type importer_audit =
  { imp_id : string
  ; naive_eg_tons : int
  ; naive_wc_tons : int
  ; naive_total_tons : int
  ; naive_eg_share : float
  ; confirmed_panama_tons : int
  ; confirmed_suez_tons : int
  ; confirmed_wc_tons : int
  ; confirmed_total_tons : int
  ; unresolved_intermediary_tons : int
  ; unresolved_redacted_tons : int
  ; unresolved_total_tons : int
  ; audited_total_tons : int
  ; resolved_panama_share : float
  ; resolved_wc_share : float
  ; panama_low : float
  ; panama_high : float
  ; eg_proxy_low : float
  ; eg_proxy_high : float
  ; wc_low : float
  ; wc_high : float
  ; panama_crosses_50 : bool
  ; eg_proxy_crosses_50 : bool
  ; wc_crosses_80 : bool
  ; bounded_classification_ok : bool
  ; cleanly_matched : bool
  }

type provenance =
  { unrevised_dated_snapshots : bool
  ; acquisition_rights : bool
  ; interim_ownership_checks : bool
  ; twelve_month_stability_plan : bool
  }

type cohort_spec =
  { cohort_name : string
  ; importers : importer_input list
  ; provenance : provenance
  }

type decision =
  | Go
  | Defer of string list

type gate_report =
  { cohort_name : string
  ; total_firms : int
  ; matched_firms : int
  ; resolved_exposed_firms : int
  ; resolved_wc_firms : int
  ; gate1_linkage_ok : bool
  ; bounded_firms : int
  ; bounded_exposed_firms : int
  ; bounded_wc_firms : int
  ; gate2_bounded_ok : bool
  ; blinded_eg_pairs_total : int
  ; blinded_eg_panama_total : int
  ; route_precision : float
  ; wc_diversion_bound : float
  ; gate3_route_precision_ok : bool
  ; gate4_provenance_ok : bool
  ; decision : decision
  }

let pct_str num denom =
  if denom <= 0 then "n/a" else Printf.sprintf "%.1f%%" (100.0 *. float num /. float denom)
;;

let pct_float x = Printf.sprintf "%.1f%%" (100.0 *. x)

let audit_importer imp =
  if
    imp.naive_ea_to_eg_tons < 0
    || imp.naive_ea_to_wc_tons < 0
    || imp.divested_eg_tons < 0
    || imp.suez_eg_tons < 0
    || imp.intermediary_eg_tons < 0
    || imp.redacted_missing_tons < 0
    || imp.blinded_eg_pairs < 0
    || imp.blinded_eg_panama < 0
    || imp.blinded_eg_panama > imp.blinded_eg_pairs
    || imp.wc_audited_tons < 0
    || imp.wc_diverted_tons < 0
    || imp.wc_diverted_tons > imp.wc_audited_tons
  then Error ("negative or inconsistent counts for " ^ imp.imp_id)
  else (
    let remaining_eg =
      imp.naive_ea_to_eg_tons - imp.divested_eg_tons - imp.intermediary_eg_tons
    in
    let confirmed_panama = remaining_eg - imp.suez_eg_tons in
    if remaining_eg < 0 || confirmed_panama < 0
    then
      Error
        ("audited East/Gulf deductions exceed naive East/Gulf tonnage for " ^ imp.imp_id)
    else (
      let naive_total = imp.naive_ea_to_eg_tons + imp.naive_ea_to_wc_tons in
      let confirmed_total =
        confirmed_panama + imp.suez_eg_tons + imp.naive_ea_to_wc_tons
      in
      let unresolved_total = imp.intermediary_eg_tons + imp.redacted_missing_tons in
      let audited_total = confirmed_total + unresolved_total in
      if naive_total <= 0 || confirmed_total <= 0 || audited_total <= 0
      then Error ("zero tonnage denominator for " ^ imp.imp_id)
      else (
        let f_ct = float confirmed_total in
        let f_at = float audited_total in
        let panama_low = float confirmed_panama /. f_at in
        let panama_high = float (confirmed_panama + unresolved_total) /. f_at in
        let confirmed_eg = confirmed_panama + imp.suez_eg_tons in
        let eg_proxy_low = float confirmed_eg /. f_at in
        let eg_proxy_high = float (confirmed_eg + unresolved_total) /. f_at in
        let wc_low = float imp.naive_ea_to_wc_tons /. f_at in
        let wc_high = float (imp.naive_ea_to_wc_tons + unresolved_total) /. f_at in
        let panama_crosses_50 = panama_low <= 0.50 && panama_high >= 0.50 in
        let eg_proxy_crosses_50 = eg_proxy_low <= 0.50 && eg_proxy_high >= 0.50 in
        let wc_crosses_80 = wc_low <= 0.80 && wc_high >= 0.80 in
        Ok
          { imp_id = imp.imp_id
          ; naive_eg_tons = imp.naive_ea_to_eg_tons
          ; naive_wc_tons = imp.naive_ea_to_wc_tons
          ; naive_total_tons = naive_total
          ; naive_eg_share = float imp.naive_ea_to_eg_tons /. float naive_total
          ; confirmed_panama_tons = confirmed_panama
          ; confirmed_suez_tons = imp.suez_eg_tons
          ; confirmed_wc_tons = imp.naive_ea_to_wc_tons
          ; confirmed_total_tons = confirmed_total
          ; unresolved_intermediary_tons = imp.intermediary_eg_tons
          ; unresolved_redacted_tons = imp.redacted_missing_tons
          ; unresolved_total_tons = unresolved_total
          ; audited_total_tons = audited_total
          ; resolved_panama_share = float confirmed_panama /. f_ct
          ; resolved_wc_share = float imp.naive_ea_to_wc_tons /. f_ct
          ; panama_low
          ; panama_high
          ; eg_proxy_low
          ; eg_proxy_high
          ; wc_low
          ; wc_high
          ; panama_crosses_50
          ; eg_proxy_crosses_50
          ; wc_crosses_80
          ; bounded_classification_ok = (not panama_crosses_50) && not wc_crosses_80
          ; cleanly_matched = imp.exhibit21_matched && imp.dc_corroborated
          })))
;;

(* Exact worked counterexample from wiki/research/panama-canal/feasibility.md (lines 12-19). *)
let synthetic_importer_x =
  { imp_id = "Synthetic Importer X"
  ; naive_ea_to_eg_tons = 600
  ; naive_ea_to_wc_tons = 400
  ; divested_eg_tons = 100
  ; suez_eg_tons = 150
  ; intermediary_eg_tons = 150
  ; redacted_missing_tons = 400
  ; exhibit21_matched = true
  ; dc_corroborated = false
  ; blinded_eg_pairs = 20
  ; blinded_eg_panama = 11
  ; wc_audited_tons = 400
  ; wc_diverted_tons = 20
  }
;;

let provenance_verified p =
  p.unrevised_dated_snapshots
  && p.acquisition_rights
  && p.interim_ownership_checks
  && p.twelve_month_stability_plan
;;

let full_provenance =
  { unrevised_dated_snapshots = true
  ; acquisition_rights = true
  ; interim_ownership_checks = true
  ; twelve_month_stability_plan = true
  }
;;

let evaluate_cohort spec =
  let total_firms = List.length spec.importers in
  if total_firms <> 60
  then Error (Printf.sprintf "expected 60-importer cohort, got %d" total_firms)
  else (
    let rec audit_all acc = function
      | [] -> Ok (List.rev acc)
      | x :: xs ->
        (match audit_importer x with
         | Ok a -> audit_all (a :: acc) xs
         | Error e -> Error e)
    in
    match audit_all [] spec.importers with
    | Error e -> Error e
    | Ok audits ->
      let matched = List.filter (fun a -> a.cleanly_matched) audits in
      let matched_firms = List.length matched in
      let resolved_exposed_firms =
        List.length (List.filter (fun a -> a.resolved_panama_share > 0.50) matched)
      in
      let resolved_wc_firms =
        List.length (List.filter (fun a -> a.resolved_wc_share > 0.80) matched)
      in
      let gate1_linkage_ok =
        matched_firms >= 24 && resolved_exposed_firms > 0 && resolved_wc_firms > 0
      in
      let bounded = List.filter (fun a -> a.bounded_classification_ok) matched in
      let bounded_firms = List.length bounded in
      let bounded_exposed_firms =
        List.length (List.filter (fun a -> a.panama_low > 0.50) bounded)
      in
      let bounded_wc_firms =
        List.length (List.filter (fun a -> a.wc_low > 0.80) bounded)
      in
      let gate2_bounded_ok =
        bounded_firms >= 24 && bounded_exposed_firms > 0 && bounded_wc_firms > 0
      in
      let blinded_eg_pairs_total =
        List.fold_left (fun s imp -> s + imp.blinded_eg_pairs) 0 spec.importers
      in
      let blinded_eg_panama_total =
        List.fold_left (fun s imp -> s + imp.blinded_eg_panama) 0 spec.importers
      in
      let route_precision =
        if blinded_eg_pairs_total = 0
        then 0.0
        else float blinded_eg_panama_total /. float blinded_eg_pairs_total
      in
      let wc_audited_total =
        List.fold_left (fun s imp -> s + imp.wc_audited_tons) 0 spec.importers
      in
      let wc_diverted_total =
        List.fold_left (fun s imp -> s + imp.wc_diverted_tons) 0 spec.importers
      in
      let wc_diversion_bound =
        if wc_audited_total = 0
        then 0.0
        else float wc_diverted_total /. float wc_audited_total
      in
      let gate3_route_precision_ok =
        blinded_eg_pairs_total > 0 && route_precision >= 0.80
      in
      let gate4_provenance_ok = provenance_verified spec.provenance in
      let failures =
        []
        |> (fun fs ->
        if gate1_linkage_ok
        then fs
        else
          Printf.sprintf
            "Gate1(linkage=%d/60 <24 or empty cohort exp=%d wc=%d)"
            matched_firms
            resolved_exposed_firms
            resolved_wc_firms
          :: fs)
        |> (fun fs ->
        if gate2_bounded_ok
        then fs
        else
          Printf.sprintf
            "Gate2(bounded=%d <24 or empty bounded cohort exp=%d wc=%d)"
            bounded_firms
            bounded_exposed_firms
            bounded_wc_firms
          :: fs)
        |> (fun fs ->
        if gate3_route_precision_ok
        then fs
        else
          Printf.sprintf "Gate3(route_precision=%s <80.0%%)" (pct_float route_precision)
          :: fs)
        |> fun fs ->
        if gate4_provenance_ok then fs else "Gate4(provenance_unverified)" :: fs
      in
      let decision =
        match List.rev failures with
        | [] -> Go
        | reasons -> Defer reasons
      in
      Ok
        { cohort_name = spec.cohort_name
        ; total_firms
        ; matched_firms
        ; resolved_exposed_firms
        ; resolved_wc_firms
        ; gate1_linkage_ok
        ; bounded_firms
        ; bounded_exposed_firms
        ; bounded_wc_firms
        ; gate2_bounded_ok
        ; blinded_eg_pairs_total
        ; blinded_eg_panama_total
        ; route_precision
        ; wc_diversion_bound
        ; gate3_route_precision_ok
        ; gate4_provenance_ok
        ; decision
        })
;;

(* Synthetic 60-importer cohort constructors (passing baseline + 4 specific refusal cases). *)
let mk_exposed_firm i ~matched ~high_unresolved ~eg_pairs ~eg_panama =
  let redacted = if high_unresolved then 450 else 50 in
  let intermed = if high_unresolved then 180 else 30 in
  let panama = if high_unresolved then 400 else 650 in
  { imp_id = Printf.sprintf "SYN-IMP-%02d" (i + 1)
  ; naive_ea_to_eg_tons = panama + intermed + 70
  ; naive_ea_to_wc_tons = 220
  ; divested_eg_tons = 30
  ; suez_eg_tons = 40
  ; intermediary_eg_tons = intermed
  ; redacted_missing_tons = redacted
  ; exhibit21_matched = matched
  ; dc_corroborated = matched
  ; blinded_eg_pairs = eg_pairs
  ; blinded_eg_panama = eg_panama
  ; wc_audited_tons = 220
  ; wc_diverted_tons = 12
  }
;;

let mk_wc_firm i ~matched ~high_unresolved =
  let redacted = if high_unresolved then 260 else 40 in
  let intermed = if high_unresolved then 40 else 10 in
  { imp_id = Printf.sprintf "SYN-IMP-%02d" (i + 1)
  ; naive_ea_to_eg_tons = 60 + intermed
  ; naive_ea_to_wc_tons = 880
  ; divested_eg_tons = 10
  ; suez_eg_tons = 10
  ; intermediary_eg_tons = intermed
  ; redacted_missing_tons = redacted
  ; exhibit21_matched = matched
  ; dc_corroborated = matched
  ; blinded_eg_pairs = 5
  ; blinded_eg_panama = 4
  ; wc_audited_tons = 880
  ; wc_diverted_tons = 25
  }
;;

let mk_balanced_firm i ~matched =
  { imp_id = Printf.sprintf "SYN-IMP-%02d" (i + 1)
  ; naive_ea_to_eg_tons = 330
  ; naive_ea_to_wc_tons = 620
  ; divested_eg_tons = 20
  ; suez_eg_tons = 60
  ; intermediary_eg_tons = 30
  ; redacted_missing_tons = 40
  ; exhibit21_matched = matched
  ; dc_corroborated = matched
  ; blinded_eg_pairs = 5
  ; blinded_eg_panama = 4
  ; wc_audited_tons = 620
  ; wc_diverted_tons = 20
  }
;;

let passing_cohort =
  let importers =
    List.init 60 (fun i ->
      if i < 16
      then
        mk_exposed_firm i ~matched:true ~high_unresolved:false ~eg_pairs:10 ~eg_panama:9
      else if i < 32
      then mk_wc_firm i ~matched:true ~high_unresolved:false
      else if i < 36
      then mk_balanced_firm i ~matched:true
      else mk_balanced_firm i ~matched:false)
  in
  { cohort_name = "SYN-PASS-60"; importers; provenance = full_provenance }
;;

let fail_linkage_cohort =
  let importers =
    List.init 60 (fun i ->
      if i < 10
      then
        mk_exposed_firm i ~matched:true ~high_unresolved:false ~eg_pairs:10 ~eg_panama:9
      else if i < 20
      then mk_wc_firm i ~matched:true ~high_unresolved:false
      else mk_balanced_firm i ~matched:false)
  in
  { cohort_name = "SYN-FAIL-LINKAGE-20/60"; importers; provenance = full_provenance }
;;

let fail_single_cohort_linkage =
  let importers =
    List.init 60 (fun i ->
      if i < 30
      then mk_wc_firm i ~matched:true ~high_unresolved:false
      else
        mk_exposed_firm i ~matched:false ~high_unresolved:false ~eg_pairs:10 ~eg_panama:9)
  in
  { cohort_name = "SYN-FAIL-NO-EXPOSED-COHORT"; importers; provenance = full_provenance }
;;

let fail_bounded_cohort =
  let importers =
    List.init 60 (fun i ->
      if i < 6
      then
        mk_exposed_firm i ~matched:true ~high_unresolved:false ~eg_pairs:10 ~eg_panama:9
      else if i < 18
      then mk_exposed_firm i ~matched:true ~high_unresolved:true ~eg_pairs:10 ~eg_panama:9
      else if i < 24
      then mk_wc_firm i ~matched:true ~high_unresolved:false
      else if i < 36
      then mk_wc_firm i ~matched:true ~high_unresolved:true
      else mk_balanced_firm i ~matched:false)
  in
  { cohort_name = "SYN-FAIL-BOUNDED-12/36"; importers; provenance = full_provenance }
;;

let fail_route_precision_cohort =
  let importers =
    List.init 60 (fun i ->
      if i < 16
      then
        mk_exposed_firm i ~matched:true ~high_unresolved:false ~eg_pairs:10 ~eg_panama:6
      else if i < 32
      then mk_wc_firm i ~matched:true ~high_unresolved:false
      else if i < 36
      then mk_balanced_firm i ~matched:true
      else mk_balanced_firm i ~matched:false)
  in
  { cohort_name = "SYN-FAIL-ROUTE-PRECISION"; importers; provenance = full_provenance }
;;

let fail_provenance_cohort =
  { passing_cohort with
    cohort_name = "SYN-FAIL-PROVENANCE"
  ; provenance = { full_provenance with unrevised_dated_snapshots = false }
  }
;;

let print_importer_x_report () =
  let x = Result.get_ok (audit_importer synthetic_importer_x) in
  print_endline
    "Study C (Panama Canal Route-Link Validation) Synthetic Audit Probe [offline \
     synthetic]";
  print_endline "Synthetic Importer X (4-Mechanism Audit):";
  Printf.printf
    "  Naive static Exhibit 21: %d East/Gulf + %d West Coast = %d tons -> %s (>50%% \
     Exposed)\n"
    x.naive_eg_tons
    x.naive_wc_tons
    x.naive_total_tons
    (pct_str x.naive_eg_tons x.naive_total_tons);
  Printf.printf
    "  Audited deductions: -%d divested subsidiary, %d Suez (non-Panama), %d ambiguous \
     intermediary, %d redacted missing\n"
    synthetic_importer_x.divested_eg_tons
    synthetic_importer_x.suez_eg_tons
    synthetic_importer_x.intermediary_eg_tons
    synthetic_importer_x.redacted_missing_tons;
  Printf.printf
    "  Confirmed: %d tons (%d Panama, %d Suez, %d West Coast) + %d unresolved = %d total\n"
    x.confirmed_total_tons
    x.confirmed_panama_tons
    x.confirmed_suez_tons
    x.confirmed_wc_tons
    x.unresolved_total_tons
    x.audited_total_tons;
  Printf.printf
    "  Resolved Panama share: %s (%d/%d)\n"
    (pct_str x.confirmed_panama_tons x.confirmed_total_tons)
    x.confirmed_panama_tons
    x.confirmed_total_tons;
  Printf.printf
    "  Worst-case Panama bounds: [%s, %s] (%d/%d to %d/%d) crosses_50=%b\n"
    (pct_float x.panama_low)
    (pct_float x.panama_high)
    x.confirmed_panama_tons
    x.audited_total_tons
    (x.confirmed_panama_tons + x.unresolved_total_tons)
    x.audited_total_tons
    x.panama_crosses_50;
  Printf.printf
    "  East/Gulf proxy bounds: [%s, %s] (%d/%d to %d/%d) crosses_50=%b\n"
    (pct_float x.eg_proxy_low)
    (pct_float x.eg_proxy_high)
    (x.confirmed_panama_tons + x.confirmed_suez_tons)
    x.audited_total_tons
    (x.confirmed_panama_tons + x.confirmed_suez_tons + x.unresolved_total_tons)
    x.audited_total_tons
    x.eg_proxy_crosses_50;
  Printf.printf
    "  Bounded classification: %s (classification crosses 50%% threshold)\n"
    (if x.bounded_classification_ok then "PASS" else "FAIL")
;;

let print_gate_report r =
  let status b = if b then "PASS" else "FAIL" in
  let dec_str =
    match r.decision with
    | Go -> "GO (six-week pilot eligible)"
    | Defer reasons -> "DEFER (" ^ String.concat "; " reasons ^ ")"
  in
  Printf.printf
    "  %-25s -> %s\n\
    \    G1(linkage)=%s [%d/%d matched, exp=%d, wc=%d] | G2(bounded)=%s [%d bounded, \
     exp=%d, wc=%d]\n\
    \    G3(route_prec)=%s [%d/%d=%s, wc_diversion=%s] | G4(provenance)=%s\n"
    r.cohort_name
    dec_str
    (status r.gate1_linkage_ok)
    r.matched_firms
    r.total_firms
    r.resolved_exposed_firms
    r.resolved_wc_firms
    (status r.gate2_bounded_ok)
    r.bounded_firms
    r.bounded_exposed_firms
    r.bounded_wc_firms
    (status r.gate3_route_precision_ok)
    r.blinded_eg_panama_total
    r.blinded_eg_pairs_total
    (pct_float r.route_precision)
    (pct_float r.wc_diversion_bound)
    (status r.gate4_provenance_ok)
;;

let print_report () =
  print_importer_x_report ();
  print_endline "60-Importer Synthetic Cohort Go/Defer Gates:";
  List.iter
    (fun spec ->
       let r = Result.get_ok (evaluate_cohort spec) in
       print_gate_report r)
    [ passing_cohort
    ; fail_linkage_cohort
    ; fail_bounded_cohort
    ; fail_route_precision_cohort
    ; fail_provenance_cohort
    ]
;;

(* ---- Exhibit 21 linkage (subprojects/panama-canal/exhibit21.ml) ----
   Mechanism 4 (changing ownership): consignees match the dated roster known
   before the Tuesday 16:30 New York cutoff, after interim 8-K / 10-Q events. *)

let exhibit21_matched roster consignee =
  Exhibit21.cleanly_matched (Exhibit21.match_consignee roster consignee)
;;

(* Gate 4's interim-ownership item comes from the frozen roster audit. *)
let provenance_with_roster p (audit : Exhibit21.cohort_audit) =
  { p with interim_ownership_checks = audit.interim_checks_ok && audit.references_ok }
;;

(* Synthetic Importer X's 100 divested East/Gulf tons were consigned to
   Eastern Seaboard Imports, divested by an 8-K before the roster week. A
   static 10-K roster still links them; the dated roster does not. *)
let check_importer_x_roster () =
  let open Exhibit21 in
  let fx =
    match parse_submission importer_x_filing_text with
    | Ok f -> f
    | Error e -> failwith e
  in
  let audit week =
    match audit_cohort ~week ~expected_ciks:[ cik_x ] [ fx ] with
    | Ok a -> a
    | Error e -> failwith e
  in
  let before = audit "2026-06-09"
  and after = audit "2026-06-16" in
  let consignee = "EASTERN SEABOARD IMPORTS CORP" in
  assert (exhibit21_matched before.entries consignee);
  assert (not (exhibit21_matched after.entries consignee));
  assert (exhibit21_matched after.entries "Gulf Coast Distribution Inc");
  (* Removing the divested tons from the naive count reproduces the worked
     example's ownership correction. *)
  let x = Result.get_ok (audit_importer synthetic_importer_x) in
  assert (x.naive_eg_tons - synthetic_importer_x.divested_eg_tons = 500);
  let frozen = freeze after in
  let p =
    provenance_with_roster { full_provenance with interim_ownership_checks = false } after
  in
  assert p.interim_ownership_checks;
  assert (Result.is_ok (unblind frozen ~digest:frozen.digest));
  let unchecked =
    { fx with
      interim_ownership_delta = { fx.interim_ownership_delta with checked = false }
    }
  in
  (match audit_cohort ~week:"2026-06-16" ~expected_ciks:[ cik_x ] [ unchecked ] with
   | Ok a ->
     assert (not (provenance_with_roster full_provenance a).interim_ownership_checks)
   | Error e -> failwith e);
  print_endline
    "  ok Exhibit 21 roster drops the divested consignee from 2026-06-16; gate 4 reads \
     the frozen audit"
;;

(* panama-probe --exhibit21 FILE [--week YYYY-MM-DD]: one synthetic
   submission (with its <AUDIT> sidecar) as JSON, and its roster entry. *)
let print_exhibit21 file week =
  let text = In_channel.with_open_bin file In_channel.input_all in
  match Exhibit21.parse_submission text with
  | Error e ->
    prerr_endline ("panama-probe: " ^ e);
    exit 1
  | Ok f ->
    let roster =
      match week with
      | None -> []
      | Some w ->
        (match Exhibit21.audit_cohort ~week:w ~expected_ciks:[ f.cik ] [ f ] with
         | Ok a -> [ "roster", Exhibit21.audit_json a ]
         | Error e ->
           prerr_endline ("panama-probe: " ^ e);
           exit 1)
    in
    print_endline
      (Yojson.Safe.to_string (`Assoc ([ "filing", Exhibit21.filing_json f ] @ roster)))
;;

let assert_close ~eps a b = assert (Float.abs (a -. b) < eps)

let run_tests () =
  print_endline "Running panama_probe unit tests and Go/Defer gate refusal checks...";
  (* 1. Verify Synthetic Importer X exact figures. *)
  let x = Result.get_ok (audit_importer synthetic_importer_x) in
  assert (x.naive_eg_tons = 600);
  assert (x.naive_wc_tons = 400);
  assert (x.naive_total_tons = 1000);
  assert (pct_str x.naive_eg_tons x.naive_total_tons = "60.0%");
  assert (x.confirmed_panama_tons = 200);
  assert (x.confirmed_suez_tons = 150);
  assert (x.confirmed_wc_tons = 400);
  assert (x.confirmed_total_tons = 750);
  assert (x.unresolved_intermediary_tons = 150);
  assert (x.unresolved_redacted_tons = 400);
  assert (x.unresolved_total_tons = 550);
  assert (x.audited_total_tons = 1300);
  let eps = 1e-12 in
  assert_close ~eps x.resolved_panama_share (200.0 /. 750.0);
  assert_close ~eps x.panama_low (200.0 /. 1300.0);
  assert_close ~eps x.panama_high (750.0 /. 1300.0);
  assert_close ~eps x.eg_proxy_low (350.0 /. 1300.0);
  assert_close ~eps x.eg_proxy_high (900.0 /. 1300.0);
  assert (pct_str x.confirmed_panama_tons x.confirmed_total_tons = "26.7%");
  assert (pct_float x.panama_low = "15.4%");
  assert (pct_float x.panama_high = "57.7%");
  assert (pct_float x.eg_proxy_low = "26.9%");
  assert (pct_float x.eg_proxy_high = "69.2%");
  assert x.panama_crosses_50;
  assert x.eg_proxy_crosses_50;
  assert (not x.bounded_classification_ok);
  print_endline
    "  ok Synthetic Importer X exact numbers verified (60.0%, 26.7%, [15.4%, 57.7%], \
     [26.9%, 69.2%])";
  (* 2. Verify passing 60-importer cohort returns Go. *)
  let pass_r = Result.get_ok (evaluate_cohort passing_cohort) in
  assert (pass_r.total_firms = 60);
  assert (pass_r.matched_firms = 36);
  assert (pass_r.bounded_firms = 36);
  assert (pass_r.bounded_exposed_firms = 16);
  assert (pass_r.bounded_wc_firms = 16);
  assert pass_r.gate1_linkage_ok;
  assert pass_r.gate2_bounded_ok;
  assert pass_r.gate3_route_precision_ok;
  assert pass_r.gate4_provenance_ok;
  assert (pass_r.decision = Go);
  print_endline "  ok Passing 60-importer cohort -> GO";
  (* 3. Verify all 4 Go/Defer refusal cases independently trigger Defer. *)
  let r1a = Result.get_ok (evaluate_cohort fail_linkage_cohort) in
  assert (not r1a.gate1_linkage_ok);
  assert (r1a.gate3_route_precision_ok && r1a.gate4_provenance_ok);
  (match r1a.decision with
   | Defer _ -> print_endline "  ok Refusal 1a (<24/60 linkage) -> DEFER"
   | Go -> failwith "expected Defer for <24/60 linkage");
  let r1b = Result.get_ok (evaluate_cohort fail_single_cohort_linkage) in
  assert (
    (not r1b.gate1_linkage_ok) && r1b.matched_firms = 30 && r1b.resolved_exposed_firms = 0);
  (match r1b.decision with
   | Defer _ -> print_endline "  ok Refusal 1b (empty >50% exposed cohort) -> DEFER"
   | Go -> failwith "expected Defer for empty exposed cohort");
  let r2 = Result.get_ok (evaluate_cohort fail_bounded_cohort) in
  assert (
    r2.gate1_linkage_ok
    && (not r2.gate2_bounded_ok)
    && r2.gate3_route_precision_ok
    && r2.gate4_provenance_ok);
  assert (r2.matched_firms = 36 && r2.bounded_firms = 12);
  (match r2.decision with
   | Defer _ ->
     print_endline
       "  ok Refusal 2 (threshold-crossing bounds: 12/36 < 24 bounded) -> DEFER"
   | Go -> failwith "expected Defer for threshold-crossing bounds");
  let r3 = Result.get_ok (evaluate_cohort fail_route_precision_cohort) in
  assert (
    r3.gate1_linkage_ok
    && r3.gate2_bounded_ok
    && (not r3.gate3_route_precision_ok)
    && r3.gate4_provenance_ok);
  assert (r3.route_precision < 0.80);
  (match r3.decision with
   | Defer _ -> print_endline "  ok Refusal 3 (<80% blinded route precision) -> DEFER"
   | Go -> failwith "expected Defer for <80% route precision");
  let r4 = Result.get_ok (evaluate_cohort fail_provenance_cohort) in
  assert (
    r4.gate1_linkage_ok
    && r4.gate2_bounded_ok
    && r4.gate3_route_precision_ok
    && not r4.gate4_provenance_ok);
  (match r4.decision with
   | Defer _ -> print_endline "  ok Refusal 4 (unverified provenance) -> DEFER"
   | Go -> failwith "expected Defer for unverified provenance");
  (* 4. Validate rejection of inconsistent importer inputs or non-60 cohorts. *)
  assert (Result.is_error (evaluate_cohort { passing_cohort with importers = [] }));
  assert (
    Result.is_error (audit_importer { synthetic_importer_x with divested_eg_tons = 700 }));
  (* 5. Exhibit 21 parser, dated roster and blind-audit gate. *)
  Exhibit21.run_tests ();
  check_importer_x_roster ();
  print_endline
    "panama_probe tests passed (Synthetic Importer X, 4 Go/Defer gates & Exhibit 21 ok)"
;;

let () =
  match Sys.argv with
  | [| _ |] -> print_report ()
  | [| _; "--test" |] -> run_tests ()
  | [| _; "--exhibit21"; file |] -> print_exhibit21 file None
  | [| _; "--exhibit21"; file; "--week"; week |] -> print_exhibit21 file (Some week)
  | _ ->
    prerr_endline "usage: panama-probe [--test | --exhibit21 FILE [--week YYYY-MM-DD]]";
    exit 2
;;

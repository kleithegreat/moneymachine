(* Wave 21C point-in-time leakage audit of the 13F chain (PRs 20, 23, 30, 32): independent review on synthetic
   fixtures only (invented accessions, CIKs, CUSIPs, issuers and links; no SEC data, nothing in the protected window).

   [check] is an invariant the modules claim and fails the suite. [gap] is a reproduced point-in-time gap reported on
   the owning PR: it prints GAP while it reproduces and "fixed" afterwards, and never fails the suite. Findings:
   wiki/research/leakage-audit-21c.md. *)

module T = Thirteenf
module P = Thirteenf_pairs
module F = Thirteenf_family

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let judgment name reproduced =
  Printf.printf "%s %s\n" (if reproduced then "JUDGE" else "fixed") name
;;

let gap name reproduced =
  Printf.printf "%s %s\n" (if reproduced then "GAP  " else "fixed") name
;;

let et date h = Result.get_ok (T.utc_of_eastern date h 0 0)
let day = 86400
let cik n = Printf.sprintf "%010d" n
let acc_n = ref 0
let point t = { T.basis = T.Local_receipt; lo = t; hi = t }

let sub ?(amend = false) ~manager at =
  incr acc_n;
  { T.accession = Printf.sprintf "0008888888-25-%06d" !acc_n
  ; cik = cik manager
  ; submission_type = (if amend then "13F-HR/A" else "13F-HR")
  ; period = "2024-12-31"
  ; filing_date = "2025-02-14"
  ; report_type = T.Holdings_report
  ; amendment =
      (if amend then T.Amendment { number = Some 1; kind = T.Restatement } else T.Original)
  ; file_number = ""
  ; crd = ""
  ; availability = point at
  ; edgar_accepted = None
  ; local_received = Some at
  ; s_flags = []
  }
;;

let dis s direction =
  { P.sub = s; cusip = "AAAAAAAA8"; issuer = Some "ISSUER-A"; direction }
;;

(* Three managers buy one issuer on 2025-02-10, 11 and 12 at 10:00 ET. *)
let t1 = et "2025-02-10" 10
let t2 = et "2025-02-11" 10
let t3 = et "2025-02-12" 10

(* A shared-discretion link between managers 1 and 2, valid all along but first known on 2025-02-13: after the
   2025-02-11 crossing it would have merged. *)
let t_link = et "2025-02-13" 10

let fact ?(valid_from = et "2024-01-02" 10) ?valid_until id relation known =
  { F.id; relation; valid_from; valid_until; known = point known; source = "synthetic" }
;;

let config =
  { P.clock = P.Known_at
  ; threshold = 2
  ; decide_from = et "2025-02-03" 0
  ; decide_until = et "2025-02-28" 0
  ; outcome_span = 7 * day
  }
;;

let decided_at families disclosures =
  match (P.build config ~families disclosures).events with
  | [ e ] -> Some e.decided_at
  | _ -> None
;;

(* --- Families reach Thirteenf_pairs as one time-free map ----------------------------------------------------- *)

let () =
  let disclosures =
    [ dis (sub ~manager:1 t1) P.Increase
    ; dis (sub ~manager:2 t2) P.Increase
    ; dis (sub ~manager:3 t3) P.Increase
    ]
  in
  let g =
    F.build [ fact "link-12" (F.Shared_discretion { a = cik 1; b = cik 2 }) t_link ]
  in
  let universe = [ cik 1; cik 2; cik 3 ] in
  let labels known_at = fst (F.labels_at g ~known_at universe) in
  (* The lookup PR 23 now asks for: the family graph read at each instant [build] asks about. *)
  let as_known ~known_at c =
    match List.assoc_opt c (labels known_at) with
    | Some l -> P.Family l
    | None -> P.Unlabeled
  in
  let at_decision = decided_at as_known disclosures in
  let snapshot_at = et "2025-02-28" 0 in
  let late_snapshot =
    match
      decided_at
        (P.families_known_since ~known_at:snapshot_at (labels snapshot_at))
        disclosures
    with
    | exception Invalid_argument _ -> `Refused
    | d -> `Decided d
  in
  check
    "families: the link is not applied before it is known"
    (List.assoc (cik 1) (labels t2) <> List.assoc (cik 2) (labels t2));
  check
    "pairs: with families as known at each instant, the decision is 2025-02-11"
    (at_decision = Some t2);
  check
    "pairs: a static map snapshotted after the link was disclosed is refused for the \
     earlier decision"
    (late_snapshot = `Refused);
  gap
    "pairs/PR23+family/PR30: a family snapshot taken after a link was disclosed moves \
     the 2025-02-11 decision to 2025-02-12 (breadth counted with a relationship nobody \
     knew at the decision)"
    (match late_snapshot with
     | `Decided d -> d <> at_decision
     | `Refused -> false)
;;

(* PR 30's adapter from the family graph to that lookup: links documented strictly after the 2025-02-11
   crossing (merging 1 and 2, or 2 and 3, first known one second later or at t_link) leave the decision, its
   breadth and its families exactly as in the graph without them. *)
let () =
  let disclosures =
    [ dis (sub ~manager:1 t1) P.Increase
    ; dis (sub ~manager:2 t2) P.Increase
    ; dis (sub ~manager:3 t3) P.Increase
    ]
  in
  let decisions facts =
    List.map
      (fun (e : P.event) -> e.decided_at, e.side, e.breadth, e.families)
      (P.build
         config
         ~families:(Thirteenf_family_pairs.families (F.build facts))
         disclosures)
        .events
  in
  let earlier =
    List.filter
      (fun (d, _, _, _) -> d <= t2)
      (decisions [ fact "link-12" (F.Shared_discretion { a = cik 1; b = cik 2 }) t_link ])
  in
  let late_links =
    [ fact "link-12" (F.Shared_discretion { a = cik 1; b = cik 2 }) t_link
    ; fact "late-12" (F.Shared_discretion { a = cik 1; b = cik 2 }) (t2 + 1)
    ; fact "late-23" (F.Shared_discretion { a = cik 2; b = cik 3 }) (t2 + 1)
    ]
  in
  check
    "family_pairs/PR30: through the adapter the decision is 2025-02-11"
    (List.map (fun (d, _, _, _) -> d) earlier = [ t2 ]);
  check
    "family_pairs/PR30: links documented after 2025-02-11 leave every decision up to it \
     unchanged"
    (List.filter (fun (d, _, _, _) -> d <= t2) (decisions late_links) = earlier)
;;

(* --- Filing-date handling after PR 23 5d9dd98 / PR 32 1deca6e ------------------------------------------------ *)

(* A filing whose date reaches the protected window is refused whatever its spelling or its availability, and an
   impossible date is never rolled into a day it doesn't name. A date-shaped impossible day that a rolling reader
   would put in the window ("2026-10-32") is refused by Thirteenf_reconcile; Thirteenf_pairs only excludes it. *)
let () =
  let base = [ dis (sub ~manager:1 t1) P.Increase; dis (sub ~manager:2 t2) P.Increase ] in
  let families =
    P.families_known_since ~known_at:0 [ cik 1, "F1"; cik 2, "F2"; cik 3, "F3" ]
  in
  let with_date date = dis { (sub ~manager:3 t1) with T.filing_date = date } P.Increase in
  let outcome date =
    match P.build config ~families (base @ [ with_date date ]) with
    | exception T.Fatal _ -> `Refused
    | b -> `Built (List.map (fun (e : P.event) -> e.decided_at) b.events)
  in
  let without =
    List.map (fun (e : P.event) -> e.decided_at) (P.build config ~families base).events
  in
  check "pairs: a 2026-11-16 filing date is refused" (outcome "2026-11-16" = `Refused);
  check "pairs: a 16-NOV-2026 filing date is refused" (outcome "16-NOV-2026" = `Refused);
  check
    "pairs: an impossible 2025-02-30 filing date is not placed (no roll to 2025-03-02)"
    (outcome "2025-02-30" = `Built without);
  judgment
    "pairs/PR23: a 2026-10-32 filing date (rolled, inside the window) is excluded, not \
     refused as Thirteenf_reconcile refuses it"
    (outcome "2026-10-32" <> `Refused)
;;

(* --- Later filings and Thirteenf_pairs' own invariance -------------------------------------------------------- *)

let () =
  let families =
    P.families_known_since
      ~known_at:0
      [ cik 1, "F1"; cik 2, "F2"; cik 3, "F3"; cik 4, "F4" ]
  in
  let base = [ dis (sub ~manager:1 t1) P.Increase; dis (sub ~manager:2 t2) P.Increase ] in
  let decision_fields disclosures =
    List.map
      (fun (e : P.event) ->
         e.decided_at, e.side, e.timing, e.breadth, e.rows, e.cusips, e.managers)
      (P.build config ~families disclosures).events
  in
  let outcome disclosures =
    List.map
      (fun (e : P.event) -> e.outcome, e.outcome_votes)
      (P.build config ~families disclosures).events
  in
  let before = decision_fields base in
  let late = t2 + 1 in
  let futures =
    [ ( "a second original of a voting manager, opposite direction"
      , [ dis (sub ~manager:1 late) P.Decrease ] )
    ; ( "a restatement of a voting manager"
      , [ dis (sub ~amend:true ~manager:2 late) P.Decrease ] )
    ; "a new family selling", [ dis (sub ~manager:3 late) P.Decrease ]
    ]
  in
  List.iter
    (fun (name, extra) ->
       check
         ("pairs: "
          ^ name
          ^ ", filed one second after the decision, changes no decision field")
         (decision_fields (base @ extra) = before))
    futures;
  (* Outcome window (t, t + 7 days]: a filing certainly after it is never read. *)
  let after_window = t2 + (7 * day) + 1 in
  check
    "pairs: a filing one second after the outcome window leaves the outcome"
    (outcome (base @ [ dis (sub ~manager:4 after_window) P.Decrease ]) = outcome base);
  check
    "pairs: a filing at the window's last second is an outcome vote"
    (outcome (base @ [ dis (sub ~manager:4 (t2 + (7 * day))) P.Decrease ]) <> outcome base)
;;

(* --- Thirteenf_family: facts known after t are never read ----------------------------------------------------- *)

let () =
  let t = et "2025-03-03" 10 in
  let early = et "2025-01-06" 10 in
  let late = t + 1 in
  let base =
    [ fact
        "id-1"
        (F.Identifier { cik = cik 1; scheme = F.File_number; value = "028-00001" })
        early
    ; fact "link-12" (F.Shared_discretion { a = cik 1; b = cik 2 }) early
    ; fact
        "om-31"
        (F.Other_manager { filer = cik 3; other = F.Ref_id (F.File_number, "028-00001") })
        early
    ]
  in
  let query facts =
    let g = F.build facts in
    List.map
      (fun c -> F.family_at g ~known_at:t c, F.name_at g ~known_at:t c)
      [ cik 1; cik 2; cik 3; cik 4 ]
  in
  let before = query base in
  check
    "family: base joins 1, 2 and 3"
    (match F.family_at (F.build base) ~known_at:t (cik 3) with
     | F.Assigned a -> a.members = [ cik 1; cik 2; cik 3 ]
     | _ -> false);
  let futures =
    [ ( "a file-number collision"
      , [ fact
            "id-4"
            (F.Identifier { cik = cik 4; scheme = F.File_number; value = "028-00001" })
            late
        ] )
    ; ( "a merger cycle"
      , [ fact "m-12" (F.Merger { absorbed = cik 1; successor = cik 2 }) late
        ; fact "m-21" (F.Merger { absorbed = cik 2; successor = cik 1 }) late
        ] )
    ; ( "a contradicting separation"
      , [ fact "sep-12" (F.Separate { a = cik 1; b = cik 2 }) late ] )
    ; "a retraction of the link", [ fact "r-12" (F.Retract { target = "link-12" }) late ]
    ; ( "an end of the link dated before t"
      , [ fact "e-12" (F.End { target = "link-12"; at = t - day }) late ] )
    ; "a name", [ fact "n-1" (F.Name { cik = cik 1; name = "LATER NAME" }) late ]
    ; ( "a link to a new filer"
      , [ fact "link-14" (F.Shared_discretion { a = cik 1; b = cik 4 }) late ] )
    ]
  in
  List.iter
    (fun (name, extra) ->
       check
         ("family: " ^ name ^ " known at t+1s changes no query at t")
         (query (base @ extra) = before))
    futures;
  (* Relationship validity versus knowledge: a link valid only from after t, but known before t, is not applied at
     valid instant t. *)
  let future_valid =
    fact
      ~valid_from:(t + day)
      "link-14v"
      (F.Shared_discretion { a = cik 1; b = cik 4 })
      early
  in
  check
    "family: a link known early but valid only after t does not hold at t"
    (query (base @ [ future_valid ]) = before)
;;

(* --- Thirteenf.view_at: a restatement filed later is not applied ---------------------------------------------- *)

let holding s ~line shares =
  { T.sub = s
  ; line
  ; row_sk = string_of_int line
  ; issuer = "ISSUER A"
  ; class_title = "COM"
  ; cusip = "AAAAAAAA8"
  ; figi = ""
  ; shares
  ; principal = false
  ; put_call = T.No_option
  ; discretion = T.Sole
  ; other_managers_raw = ""
  ; other_managers = Some []
  ; flags = []
  }
;;

let () =
  let o = sub ~manager:9 t1 in
  let a = sub ~amend:true ~manager:9 (t2 + 1) in
  let filings = [ o, [ holding o ~line:1 "100" ]; a, [ holding a ~line:2 "999" ] ] in
  let view t fs =
    match T.view_at t fs with
    | T.Known { rows; used; _ } ->
      Some (List.map (fun (h : T.holding) -> h.shares) rows, used)
    | _ -> None
  in
  check
    "view_at: a restatement filed one second after t is not applied at t"
    (view t2 filings = view t2 [ List.hd filings ]);
  check
    "view_at: the restatement replaces the holdings once known"
    (match view (t2 + 1) filings with
     | Some ([ "999" ], _) -> true
     | _ -> false)
;;

let () =
  if !failures > 0
  then (
    Printf.printf "%d 13F leakage-audit check(s) failed\n" !failures;
    exit 1)
;;

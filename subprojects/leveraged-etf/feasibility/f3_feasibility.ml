(* F3 feasibility diagnostics; see f3_feasibility.mli. The invariant this file
   keeps: every verdict, execution and provenance is read from
   [F3_stress.certify] unchanged, and every input reason from an upstream gap
   or issue. Nothing here compares a score with a threshold. *)

type phase =
  | Screening
  | Confirmation

type inputs =
  | Pit of (F3_input.checked * F3_pit.selection, F3_pit.failure) result
  | Direct of (F3_input.checked, F3_input.issue list) result
  | Synthetic_only

type observation =
  { label : string
  ; phase : phase
  ; session : F3_input.date
  ; inputs : inputs
  ; selection : F3_stress.selection option
  ; legs : F3_stress.scored list
  }

type input_kind =
  | Missing_input
  | Stale_input
  | Misdated_input
  | Unknown_receipt
  | Late_receipt
  | Unverified_dating
  | Direxion_field_blocked
  | Rejected_field
  | Retracted_or_conflicting
  | Invalid_input

type convention =
  | Adv_window_unresolved
  | Header_underlying_count of
      { header : int
      ; rows : int
      }
  | Certificate_note of string

type margin =
  { worst_gap : float
  ; guard : float
  }

type gate =
  | Unchecked_legs of string list
  | No_selector
  | Empty_selection of string
  | Invalid_contract of string list
  | Selector_not_frozen
  | No_positions
  | Untimed_returns of string list
  | Late_returns of string list
  | Tie of
      { comparison : F3_stress.comparison
      ; margin : margin
      }
  | Not_surviving of
      { comparison : F3_stress.comparison
      ; margin : margin
      }
  | Identical_positions of { rank_disagreements : int }
  | Synthetic_provenance

type reason =
  | Input of
      { kind : input_kind
      ; detail : string
      }
  | Gate of gate

type disagreement =
  | Shock_robust
  | Actionable_not_robust
  | No_position_disagreement
  | Unresolved

type comparison_margin =
  { comparison : F3_stress.comparison
  ; verdict : F3_stress.verdict
  ; rank_change : F3_stress.rank_change
  ; margin : margin
  }

type diagnostic =
  { label : string
  ; phase : phase
  ; session : F3_input.date
  ; inputs_checked : bool
  ; blocking : reason list
  ; conventions : convention list
  ; margins : comparison_margin list
  ; disagreement : disagreement
  ; differing_underlyings : string list
  ; certificate : F3_stress.certificate
  }

let phase_code = function
  | Screening -> "screening"
  | Confirmation -> "confirmation"
;;

(* Declaration order is the reporting order. *)
let input_kind_rank = function
  | Missing_input -> 0
  | Stale_input -> 1
  | Misdated_input -> 2
  | Unknown_receipt -> 3
  | Late_receipt -> 4
  | Unverified_dating -> 5
  | Direxion_field_blocked -> 6
  | Rejected_field -> 7
  | Retracted_or_conflicting -> 8
  | Invalid_input -> 9
;;

let input_kind_code = function
  | Missing_input -> "missing_input"
  | Stale_input -> "stale_input"
  | Misdated_input -> "misdated_input"
  | Unknown_receipt -> "unknown_receipt"
  | Late_receipt -> "late_receipt"
  | Unverified_dating -> "unverified_dating"
  | Direxion_field_blocked -> "direxion_field_blocked"
  | Rejected_field -> "rejected_field"
  | Retracted_or_conflicting -> "retracted_or_conflicting"
  | Invalid_input -> "invalid_input"
;;

let gate_code = function
  | Unchecked_legs _ -> "unchecked_legs"
  | No_selector -> "no_selector"
  | Empty_selection _ -> "empty_selection"
  | Invalid_contract _ -> "invalid_contract"
  | Selector_not_frozen -> "selector_not_frozen"
  | No_positions -> "no_positions"
  | Untimed_returns _ -> "untimed_returns"
  | Late_returns _ -> "late_returns"
  | Tie _ -> "tie"
  | Not_surviving _ -> "not_surviving"
  | Identical_positions _ -> "identical_positions"
  | Synthetic_provenance -> "synthetic_provenance"
;;

let reason_code = function
  | Input { kind; _ } -> input_kind_code kind
  | Gate g -> gate_code g
;;

let disagreement_code = function
  | Shock_robust -> "shock_robust"
  | Actionable_not_robust -> "actionable_not_robust"
  | No_position_disagreement -> "no_position_disagreement"
  | Unresolved -> "unresolved"
;;

(* {2 Input reasons} *)

let pit_gap_kind : F3_pit.gap -> input_kind = function
  | Missing _ -> Missing_input
  | Stale_only _ -> Stale_input
  | Retracted _ | Conflicting_versions _ -> Retracted_or_conflicting
  | Untimed _ -> Unknown_receipt
  | Unverified_dating _ -> Unverified_dating
;;

(* Every [F3_pit.issue] is malformed input or a malformed request. *)
let pit_issue_kind (_ : F3_pit.issue) = Invalid_input

let check_issue_kind : F3_input.issue -> input_kind = function
  | Missing_fund _ | Missing_adv _ -> Missing_input
  | As_of_mismatch _ | Effective_mismatch _ | Adv_window_mismatch _ -> Misdated_input
  | Unknown_receipt _ -> Unknown_receipt
  | Received_after_decision _ -> Late_receipt
  | Unverified_dates _ -> Unverified_dating
  | Rejected_exposure_field { problem = Unresolved_semantics; _ } ->
    Direxion_field_blocked
  | Rejected_exposure_field _ | Mixed_exposure_fields _ | Exposure_sign_mismatch _ ->
    Rejected_field
  | Invalid_decision _
  | Unknown_ticker _
  | Duplicate_ticker _
  | Wrong_issuer _
  | Wrong_underlying _
  | Wrong_leverage _
  | Invalid_net_assets _
  | Invalid_amount _
  | Invalid_date _
  | Unknown_adv_underlying _
  | Duplicate_adv _
  | Invalid_adv _
  | Invalid_adv_error _
  | Unknown_adv_error _
  | Duplicate_adv_error _ -> Invalid_input
;;

let input_reason kind source line = Input { kind; detail = source ^ "\t" ^ line }

let check_reasons issues =
  List.map
    (fun i -> input_reason (check_issue_kind i) "check" (F3_input.issue_to_tsv i))
    issues
;;

let input_reasons = function
  | Pit (Ok _) | Direct (Ok _) | Synthetic_only -> []
  | Direct (Error issues) -> check_reasons issues
  | Pit (Error (f : F3_pit.failure)) ->
    List.concat
      [ List.map
          (fun g -> input_reason (pit_gap_kind g) "pit_gap" (F3_pit.gap_to_tsv g))
          f.gaps
      ; List.map
          (fun i -> input_reason (pit_issue_kind i) "pit_issue" (F3_pit.issue_to_tsv i))
          f.issues
      ; check_reasons f.check_issues
      ]
;;

let sort_inputs rs =
  let key = function
    | Input { kind; detail } -> input_kind_rank kind, detail
    | Gate _ -> max_int, ""
  in
  List.sort_uniq (fun a b -> compare (key a) (key b)) rs
;;

let checked_roster = function
  | Pit (Ok (c, _)) | Direct (Ok c) -> Some c
  | Pit (Error _) | Direct (Error _) | Synthetic_only -> None
;;

let roster_conventions c =
  List.map
    (function
      | F3_input.Adv_window_length_unspecified -> Adv_window_unresolved
      | F3_input.Header_underlying_count_mismatch { header; rows; _ } ->
        Header_underlying_count { header; rows })
    (F3_input.unresolved c)
;;

(* {2 Gates, read from the certificate} *)

let margin_of (o : F3_stress.outcome) = { worst_gap = o.worst_gap; guard = o.guard }

let gates (cert : F3_stress.certificate) =
  let status =
    match cert.status with
    | Unresolved Missing_selector -> [ No_selector ]
    | Unresolved (Empty_selection s) -> [ Empty_selection s ]
    (* Built only for [Direct (Error _)] and [Pit (Error _)], whose issues and
       gaps are already the observation's input reasons; a gate here would
       count them twice. *)
    | Unresolved (Input_refused _) -> []
    | Invalid is -> [ Invalid_contract (List.map F3_stress.issue_to_tsv is) ]
    | Evaluated _ -> []
  in
  let reasons =
    match cert.execution with
    | Executable -> []
    | Not_executable rs | Execution_unresolved rs -> rs
  in
  let has r = List.mem r reasons in
  let named f gate =
    match List.filter_map f reasons with
    | [] -> []
    | us -> [ gate us ]
  in
  let outcomes =
    match cert.status with
    | Evaluated os ->
      List.filter_map
        (fun (o : F3_stress.outcome) ->
           match o.verdict with
           | Survives -> None
           | Within_guard ->
             Some (Tie { comparison = o.comparison; margin = margin_of o })
           | Fails ->
             Some (Not_surviving { comparison = o.comparison; margin = margin_of o }))
        os
    | Unresolved _ | Invalid _ -> []
  in
  List.concat
    [ status
    ; (if has Selector_not_frozen then [ Selector_not_frozen ] else [])
    ; (if has No_positions then [ No_positions ] else [])
    ; named
        (function
          | F3_stress.Returns_untimed u -> Some u
          | _ -> None)
        (fun us -> Untimed_returns us)
    ; named
        (function
          | F3_stress.Returns_late u -> Some u
          | _ -> None)
        (fun us -> Late_returns us)
    ; List.filter
        (function
          | Tie _ -> true
          | _ -> false)
        outcomes
    ; List.filter
        (function
          | Not_surviving _ -> true
          | _ -> false)
        outcomes
    ; (if has Identical_positions
       then
         [ Identical_positions { rank_disagreements = F3_stress.rank_disagreements cert }
         ]
       else [])
    ; (if cert.provenance = Synthetic then [ Synthetic_provenance ] else [])
    ]
;;

let disagreement_of (cert : F3_stress.certificate) =
  match cert.execution with
  | Executable -> Shock_robust
  | Not_executable rs when List.mem F3_stress.Identical_positions rs ->
    No_position_disagreement
  | Not_executable _ -> Actionable_not_robust
  | Execution_unresolved _ -> Unresolved
;;

(* Positions as maps, the convention of [F3_stress]: absent means zero. *)
let differing (p : F3_stress.position_pair) =
  let get side u =
    List.fold_left (fun acc (u', q) -> if u' = u then acc + q else acc) 0 side
  in
  let us =
    List.sort_uniq compare (List.map fst (p.naive_positions @ p.structural_positions))
  in
  List.filter (fun u -> get p.naive_positions u <> get p.structural_positions u) us
;;

let is_synthetic s = F3_stress.provenance s = F3_stress.Synthetic

(* Checked legs under [Synthetic_only] passed no input stage here; they are
   reported and never scored. *)
let unchecked_legs (o : observation) =
  match o.inputs with
  | Synthetic_only ->
    List.sort_uniq
      compare
      (List.filter_map
         (fun s -> if is_synthetic s then None else Some (F3_stress.underlying s))
         o.legs)
  | Pit _ | Direct _ -> []
;;

(* The certificate [diagnose] reports. A failed check, direct or
   point-in-time, scores no leg: whatever legs the caller supplied, a refused
   input can never be [Executable]. *)
let certificate_of (o : observation) =
  let refused issues =
    (* F3_input.check sorts its issues this way; sorting again keeps the
       certificate independent of the order a caller supplies. *)
    let by_tsv a b = compare (F3_input.issue_to_tsv a) (F3_input.issue_to_tsv b) in
    F3_stress.certify_check o.selection (Error (List.sort by_tsv issues)) []
  in
  match o.inputs with
  | Direct (Error issues) -> refused issues
  | Pit (Error (f : F3_pit.failure)) -> refused f.check_issues
  | Pit (Ok _) | Direct (Ok _) -> F3_stress.certify o.selection o.legs
  | Synthetic_only -> F3_stress.certify o.selection (List.filter is_synthetic o.legs)
;;

let diagnose (o : observation) =
  let certificate = certificate_of o in
  let disagreement = disagreement_of certificate in
  let margins =
    match certificate.status with
    | Evaluated os ->
      List.map
        (fun (x : F3_stress.outcome) ->
           { comparison = x.comparison
           ; verdict = x.verdict
           ; rank_change = x.rank_change
           ; margin = margin_of x
           })
        os
    | Unresolved _ | Invalid _ -> []
  in
  let differing_underlyings =
    match disagreement, o.selection with
    | (Shock_robust | Actionable_not_robust), Some { positions = Some p; _ } ->
      differing p
    | _ -> []
  in
  let roster = checked_roster o.inputs in
  { label = o.label
  ; phase = o.phase
  ; session = o.session
  ; inputs_checked = Option.is_some roster
  ; blocking =
      sort_inputs (input_reasons o.inputs)
      @ List.map
          (fun g -> Gate g)
          ((match unchecked_legs o with
            | [] -> []
            | us -> [ Unchecked_legs us ])
           @ gates certificate)
  ; conventions =
      Option.fold ~none:[] ~some:roster_conventions roster
      @ List.map (fun n -> Certificate_note n) certificate.notes
  ; margins
  ; disagreement
  ; differing_underlyings
  ; certificate
  }
;;

(* {2 Rendering} *)

let g17 = Printf.sprintf "%.17g"
let date_s (d : F3_input.date) = Printf.sprintf "%04d-%02d-%02d" d.year d.month d.day
let comparison_s (c : F3_stress.comparison) = c.above ^ "\t" ^ c.below
let margin_s m = Printf.sprintf "worst_gap=%s\tguard=%s" (g17 m.worst_gap) (g17 m.guard)

let reason_detail = function
  | Input { detail; _ } -> detail
  | Gate (Empty_selection s) -> s
  | Gate (Invalid_contract ls) -> String.concat "; " ls
  | Gate (Unchecked_legs us | Untimed_returns us | Late_returns us) ->
    String.concat " " us
  | Gate (Tie { comparison; margin }) | Gate (Not_surviving { comparison; margin }) ->
    comparison_s comparison ^ "\t" ^ margin_s margin
  | Gate (Identical_positions { rank_disagreements }) ->
    Printf.sprintf "rank_disagreements=%d" rank_disagreements
  | Gate (No_selector | Selector_not_frozen | No_positions | Synthetic_provenance) -> ""
;;

let convention_s = function
  | Adv_window_unresolved -> "adv_window_unresolved"
  | Header_underlying_count { header; rows } ->
    Printf.sprintf "header_underlying_count\theader=%d rows=%d" header rows
  | Certificate_note n -> "certificate_note\t" ^ n
;;

let diagnostic_to_tsv d =
  let head =
    String.concat
      "\t"
      [ d.label
      ; phase_code d.phase
      ; date_s d.session
      ; F3_stress.provenance_code d.certificate.provenance
      ]
  in
  let line kind rest = head ^ "\t" ^ kind ^ "\t" ^ rest in
  List.concat
    [ [ line
          "disagreement"
          (disagreement_code d.disagreement
           ^ "\t"
           ^ F3_stress.certificate_execution_to_tsv d.certificate)
      ]
    ; List.map
        (fun r -> line "blocking" (reason_code r ^ "\t" ^ reason_detail r))
        d.blocking
    ; List.map (fun c -> line "convention" (convention_s c)) d.conventions
    ; List.map
        (fun (m : comparison_margin) ->
           line
             "margin"
             (String.concat
                "\t"
                [ comparison_s m.comparison
                ; F3_stress.verdict_code m.verdict
                ; F3_stress.rank_change_code m.rank_change
                ; margin_s m.margin
                ]))
        d.margins
    ; List.map (fun u -> line "differing_underlying" u) d.differing_underlyings
    ]
;;

(* {2 Summary} *)

type count =
  { num : int
  ; den : int
  }

type summary =
  { s_phase : phase
  ; scheduled : int
  ; other_phase : int
  ; checked_inputs : int
  ; synthetic_certificates : int
  ; resolved : int
  ; actionable : int
  ; shock_robust : int
  ; q_trade_scheduled : count
  ; q_trade_resolved : count
  ; q_robust_scheduled : count
  ; q_robust_resolved : count
  ; rank_change_selected : count
  ; rank_disagreement_without_position_change : int
  ; survives : int
  ; within_guard : int
  ; fails : int
  ; smallest_surviving : (string * comparison_margin) option
  ; largest_shortfall : (string * comparison_margin) option
  ; by_underlying : (string * int) list
  ; by_session : (F3_input.date * int) list
  ; reason_counts : (string * int) list
  }

let count_by key xs =
  let keys = List.sort_uniq compare (List.map key xs) in
  let tally =
    List.map (fun k -> k, List.length (List.filter (fun x -> key x = k) xs)) keys
  in
  List.stable_sort (fun (_, a) (_, b) -> compare b a) tally
;;

let summarize phase observations =
  let all = List.map diagnose observations in
  (* Order independence: every list below is built from [ds] sorted by
     label, then by the full diagnostic line set for equal labels. *)
  let ds =
    List.filter (fun (d : diagnostic) -> d.phase = phase) all
    |> List.map (fun d -> (d.label, diagnostic_to_tsv d), d)
    |> List.sort (fun (a, _) (b, _) -> compare a b)
    |> List.map snd
  in
  let n p = List.length (List.filter p ds) in
  let scheduled = List.length ds in
  let resolved = n (fun d -> d.disagreement <> Unresolved) in
  let shock_robust = n (fun d -> d.disagreement = Shock_robust) in
  let actionable =
    n (fun d -> d.disagreement = Shock_robust || d.disagreement = Actionable_not_robust)
  in
  let margins = List.concat_map (fun d -> List.map (fun m -> d.label, m) d.margins) ds in
  let nv v = List.length (List.filter (fun (_, m) -> m.verdict = v) margins) in
  let strict_naive =
    List.filter (fun (_, m) -> m.rank_change <> F3_stress.Naive_tie) margins
  in
  let pick better xs =
    List.fold_left
      (fun acc x ->
         match acc with
         | None -> Some x
         | Some a -> if better x a then Some x else acc)
      None
      xs
  in
  let gap (_, m) = m.margin.worst_gap in
  let actionable_ds = List.filter (fun d -> d.differing_underlyings <> []) ds in
  { s_phase = phase
  ; scheduled
  ; other_phase = List.length all - scheduled
  ; checked_inputs = n (fun d -> d.inputs_checked)
  ; synthetic_certificates = n (fun d -> d.certificate.provenance = Synthetic)
  ; resolved
  ; actionable
  ; shock_robust
  ; q_trade_scheduled = { num = actionable; den = scheduled }
  ; q_trade_resolved = { num = actionable; den = resolved }
  ; q_robust_scheduled = { num = shock_robust; den = scheduled }
  ; q_robust_resolved = { num = shock_robust; den = resolved }
  ; rank_change_selected =
      { num =
          List.length
            (List.filter
               (fun (_, m) -> m.rank_change = F3_stress.Rank_change)
               strict_naive)
      ; den = List.length strict_naive
      }
  ; rank_disagreement_without_position_change =
      n (fun d ->
        d.disagreement = No_position_disagreement
        && F3_stress.rank_disagreements d.certificate > 0)
  ; survives = nv Survives
  ; within_guard = nv Within_guard
  ; fails = nv Fails
  ; smallest_surviving =
      pick
        (fun x a -> gap x < gap a)
        (List.filter (fun (_, m) -> m.verdict = F3_stress.Survives) margins)
  ; largest_shortfall =
      pick
        (fun x a -> gap x < gap a)
        (List.filter (fun (_, m) -> m.verdict <> F3_stress.Survives) margins)
  ; by_underlying =
      count_by Fun.id (List.concat_map (fun d -> d.differing_underlyings) actionable_ds)
  ; by_session = count_by (fun d -> d.session) actionable_ds
  ; reason_counts =
      List.sort
        compare
        (count_by
           Fun.id
           (List.concat_map
              (fun d -> List.sort_uniq compare (List.map reason_code d.blocking))
              ds))
  }
;;

let count_s c = Printf.sprintf "%d/%d" c.num c.den

let summary_to_tsv s =
  let p = phase_code s.s_phase in
  let line k v = String.concat "\t" [ p; k; v ] in
  let cm label (m : comparison_margin) =
    String.concat
      "\t"
      [ label
      ; comparison_s m.comparison
      ; F3_stress.verdict_code m.verdict
      ; margin_s m.margin
      ]
  in
  List.concat
    [ [ line "scheduled" (string_of_int s.scheduled)
      ; line "other_phase_excluded" (string_of_int s.other_phase)
      ; line "checked_inputs" (string_of_int s.checked_inputs)
      ; line "synthetic_certificates" (string_of_int s.synthetic_certificates)
      ; line "resolved" (string_of_int s.resolved)
      ; line "q_trade_scheduled" (count_s s.q_trade_scheduled)
      ; line "q_trade_resolved" (count_s s.q_trade_resolved)
      ; line "q_robust_scheduled" (count_s s.q_robust_scheduled)
      ; line "q_robust_resolved" (count_s s.q_robust_resolved)
      ; line "rank_change_selected" (count_s s.rank_change_selected)
      ; line
          "rank_disagreement_without_position_change"
          (string_of_int s.rank_disagreement_without_position_change)
      ; line
          "verdicts"
          (Printf.sprintf
             "survives=%d within_guard=%d fails=%d"
             s.survives
             s.within_guard
             s.fails)
      ]
    ; Option.to_list
        (Option.map
           (fun (l, m) -> line "smallest_surviving" (cm l m))
           s.smallest_surviving)
    ; Option.to_list
        (Option.map (fun (l, m) -> line "largest_shortfall" (cm l m)) s.largest_shortfall)
    ; List.map
        (fun (u, k) -> line "by_underlying" (Printf.sprintf "%s\t%d/%d" u k s.actionable))
        s.by_underlying
    ; List.map
        (fun (d, k) ->
           line "by_session" (Printf.sprintf "%s\t%d/%d" (date_s d) k s.actionable))
        s.by_session
    ; List.map
        (fun (r, k) -> line "reason" (Printf.sprintf "%s\t%d/%d" r k s.scheduled))
        s.reason_counts
    ]
;;

(* {2 Ceiling} *)

let confirmation_wall_z = 3.41

type n_eff =
  | Projected of float
  | Measured of float

type ceiling_line =
  { name : string
  ; observed : count
  ; distance : F3_guard.sign option
  ; n_eff_needed : F3_guard.t option
  }

type ceiling =
  { c_phase : phase
  ; basis : n_eff
  ; q_min : F3_guard.t
  ; lines : ceiling_line list
  }

let ceiling s basis =
  let open F3_guard in
  match s.s_phase, basis with
  | Screening, Measured _ -> Error "screening takes a projected N_eff"
  | Confirmation, Projected _ -> Error "confirmation takes a measured N_eff"
  | _, (Projected v | Measured v) when not (Float.is_finite v && v > 0.) ->
    Error "N_eff must be finite and positive"
  | _, (Projected v | Measured v) ->
    let z = input confirmation_wall_z in
    let z2 = mul z z in
    let n_eff = input v in
    let line name (c : count) =
      { name
      ; observed = c
      ; (* q - q_min = (num (N + z^2) - z^2 den) / (den (N + z^2)); the
           denominator is positive, so the numerator carries the sign. *)
        distance =
          (if c.den = 0
           then None
           else
             Some
               (sign
                  (sub
                     (mul (exact (float_of_int c.num)) (add n_eff z2))
                     (mul z2 (exact (float_of_int c.den))))))
      ; n_eff_needed =
          (if c.num = 0 || c.den = 0
           then None
           else
             Some
               (div
                  (mul z2 (exact (float_of_int (c.den - c.num))))
                  (exact (float_of_int c.num))))
      }
    in
    Ok
      { c_phase = s.s_phase
      ; basis
      ; q_min = div z2 (add n_eff z2)
      ; lines =
          [ line "q_trade_scheduled" s.q_trade_scheduled
          ; line "q_trade_resolved" s.q_trade_resolved
          ; line "q_robust_scheduled" s.q_robust_scheduled
          ; line "q_robust_resolved" s.q_robust_resolved
          ]
      }
;;

let ceiling_to_tsv c =
  let basis, v =
    match c.basis with
    | Projected v -> "projected", v
    | Measured v -> "measured", v
  in
  let head = String.concat "\t" [ phase_code c.c_phase; basis ^ "_n_eff=" ^ g17 v ] in
  let guarded (x : F3_guard.t) = g17 x.value ^ "\terr=" ^ g17 x.err in
  (head ^ "\tq_min\t" ^ guarded c.q_min)
  :: List.map
       (fun l ->
          String.concat
            "\t"
            [ head
            ; l.name
            ; count_s l.observed
            ; Option.fold ~none:"no_denominator" ~some:F3_guard.sign_code l.distance
            ; Option.fold
                ~none:"n_eff_needed=none"
                ~some:(fun x -> "n_eff_needed=" ^ guarded x)
                l.n_eff_needed
            ])
       c.lines
;;

(** Feasibility diagnostics for F3 observations: why a decision is or is not
    an executable, shock-robust structural-versus-naive disagreement, and how
    far a set of observations is from the disagreement-frequency ceiling.

    Sources: audit/context/2026-12-15-astra-run1-phase2-f3.md sections 2.4
    (disagreement ceiling), 3.1 (q_rank, q_trade, 48-hour screen) and 3.2
    (six-week screen, "report actionable disagreement and shock-robust
    disagreement separately").

    This module reports; it never decides. It chooses no threshold, adds no
    gate and makes no economic claim:
    - The certificate is [F3_stress.certify] on the observation's own selection
      and legs, or, for a failed check ([Direct (Error _)] or [Pit (Error _)]),
      [F3_stress.certify_check] on that refusal (no leg scored), returned
      unchanged ({!diagnostic.certificate}). Failed checks never count as
      actionable or shock-robust. [Synthetic_only] scores only synthetic
      legs; its diagnostics are not evidence of a real pass.
    - Input reasons are [F3_pit] gaps and issues and [F3_input] issues,
      grouped by kind; the upstream line is kept verbatim as the detail.
    - Margins are [F3_stress]'s worst-case gap and its [F3_guard] bound.
    - The ceiling q >= z^2 / (N_eff + z^2) with z = 3.41 is the spec's frozen
      Confirmation Wall formula (section 2.4). {!ceiling} reports the sign of
      the distance to it under [F3_guard], for an N_eff the caller supplies;
      it applies no rule.

    Screening and confirmation are never pooled. A {!summary} covers one
    {!phase}; a screening ceiling takes a projected N_eff and a confirmation
    ceiling a measured one, and the other pairings are refused. Screening
    counts are prospective screening inputs, not population estimates (spec
    section 3.1: two sessions cannot establish a rate).

    A pairwise rank disagreement is never counted as a position disagreement:
    q_trade counts only observations whose naive and structural positions
    differ under a frozen selector (spec section 2.4, "pairwise ranking
    changes that leave the selected trades unchanged do not count").

    Synthetic fixtures only; this module reads no files and no market data. *)

type phase =
  | Screening (** the 48-hour and six-week prospective screens *)
  | Confirmation (** the frozen 90-180-day confirmation run *)

(** How the observation's inputs were obtained. *)
type inputs =
  | Pit of (F3_input.checked * F3_pit.selection, F3_pit.failure) result
  (** [F3_pit.check] on point-in-time archives *)
  | Direct of (F3_input.checked, F3_input.issue list) result
  (** [F3_input.check] on rows built elsewhere *)
  | Synthetic_only
  (** legs built with [F3_stress.synthetic]; no input stage. Checked legs
      supplied here are not scored and raise [Unchecked_legs]. *)

(** One scheduled observation (one decision). [legs] are the scored legs the
    selector saw. They are scored only when [inputs] checked, or, under
    [Synthetic_only], when they are synthetic; legs supplied with failed
    inputs are ignored. Nothing links a checked leg to this observation's
    roster beyond [F3_stress]'s provenance, so the caller must build [legs]
    from the roster in [inputs]. *)
type observation =
  { label : string
  ; phase : phase
  ; session : F3_input.date
  ; inputs : inputs
  ; selection : F3_stress.selection option
  ; legs : F3_stress.scored list
  }

(** Why an input was not usable. Each upstream gap or issue maps to one kind. *)
type input_kind =
  | Missing_input (** [Missing], [Missing_fund], [Missing_adv] *)
  | Stale_input (** only earlier closes visible ([Stale_only]) *)
  | Misdated_input
  (** a row reflecting a close or session other than the decision's
      ([As_of_mismatch], [Effective_mismatch], [Adv_window_mismatch]) *)
  | Unknown_receipt (** receipt time unknown ([Untimed], [Unknown_receipt]) *)
  | Late_receipt (** received after the decision *)
  | Unverified_dating (** date convention unknown, e.g. Direxion TradeDate *)
  | Direxion_field_blocked (** Direxion daily MarketValue, semantics unresolved *)
  | Rejected_field (** another rejected or mixed exposure field, or a sign mismatch *)
  | Retracted_or_conflicting (** withdrawn value or conflicting versions *)
  | Invalid_input (** identity, amount, date or contract errors *)

(** Open conventions carried by a checked roster or a certificate. They do
    not block a certificate, and none is resolved here. *)
type convention =
  | Adv_window_unresolved (** ADV window length is not yet defined *)
  | Header_underlying_count of
      { header : int
      ; rows : int
      } (** "15 funds, 6 underlyings" against seven listed *)
  | Certificate_note of string (** an [F3_stress] note, verbatim *)

(** A worst-case structural gap and its rounding bound, in units of
    underlying dollar ADV, as [F3_stress] computed them. The exact gap lies
    within [worst_gap +/- guard]; the gate passes only when that whole
    interval is above zero. *)
type margin =
  { worst_gap : float
  ; guard : float
  }

(** Why the certificate is not an executable, shock-robust disagreement. *)
type gate =
  | Unchecked_legs of string list
  (** sorted underlyings of checked legs supplied under [Synthetic_only]:
      dropped before certifying, so a comparison naming one is an
      [Invalid_contract] *)
  | No_selector
  | Empty_selection of string
  | Invalid_contract of string list (** [F3_stress.issue_to_tsv] lines *)
  | Selector_not_frozen
  | No_positions
  | Untimed_returns of string list
  (** sorted underlyings whose returns carry no receipt time *)
  | Late_returns of string list
  (** sorted underlyings with a return known after its observation *)
  | Tie of
      { comparison : F3_stress.comparison
      ; margin : margin
      } (** worst-case gap within the guard *)
  | Not_surviving of
      { comparison : F3_stress.comparison
      ; margin : margin
      } (** worst-case gap below minus the guard *)
  | Identical_positions of { rank_disagreements : int }
  (** naive and structural positions are the same, whatever the ranks *)
  | Synthetic_provenance (** a synthetic certificate is never a real pass *)

type reason =
  | Input of
      { kind : input_kind
      ; detail : string (** upstream line, prefixed by its source *)
      }
  | Gate of gate

(** How the certificate's execution resolves, read from it unchanged. *)
type disagreement =
  | Shock_robust (** [Executable]: positions differ, every comparison survives *)
  | Actionable_not_robust
  (** [Not_executable] without [Identical_positions]: positions differ, some
      selected comparison does not survive *)
  | No_position_disagreement (** [Not_executable] with [Identical_positions] *)
  | Unresolved (** [Execution_unresolved] *)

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
  ; inputs_checked : bool (** [inputs] is [Pit (Ok _)] or [Direct (Ok _)] *)
  ; blocking : reason list
    (** every input reason, sorted by kind then detail, then every gate in
        this order: [Unchecked_legs], selector and contract gates,
        [Selector_not_frozen],
        [No_positions], [Untimed_returns], [Late_returns], ties and failures in contract order,
        [Identical_positions], [Synthetic_provenance]. Empty exactly when the
        inputs checked and the certificate is [Executable] with [Checked]
        provenance. *)
  ; conventions : convention list
  ; margins : comparison_margin list (** contract order *)
  ; disagreement : disagreement
  ; differing_underlyings : string list
    (** sorted; underlyings whose naive and structural positions differ.
        Empty unless the disagreement is [Shock_robust] or
        [Actionable_not_robust]. *)
  ; certificate : F3_stress.certificate
    (** Unchanged from [F3_stress]: [certify selection legs] for checked
        inputs; [certify selection synthetic_legs] for [Synthetic_only] (so
        its provenance is never [Checked]); and
        [certify_check selection (Error issues) []] for [Direct (Error issues)]
        or, with [issues] the failure's [check_issues] (possibly none),
        [Pit (Error _)]. An [Input_refused] status adds no gate: its issues
        and gaps are already the input reasons. *)
  }

val diagnose : observation -> diagnostic

(** One observation's reasons as tab-separated lines, each starting with the
    label, phase and certificate provenance. *)
val diagnostic_to_tsv : diagnostic -> string list

type count =
  { num : int
  ; den : int
  }

type summary =
  { s_phase : phase
  ; scheduled : int (** observations of this phase *)
  ; other_phase : int (** observations of the other phase, excluded *)
  ; checked_inputs : int
  ; synthetic_certificates : int
  ; resolved : int (** execution decided: Executable or Not_executable *)
  ; actionable : int (** Shock_robust + Actionable_not_robust *)
  ; shock_robust : int
  ; q_trade_scheduled : count (** actionable / scheduled *)
  ; q_trade_resolved : count (** actionable / resolved *)
  ; q_robust_scheduled : count (** shock_robust / scheduled *)
  ; q_robust_resolved : count (** shock_robust / resolved *)
  ; rank_change_selected : count
    (** selected comparisons whose naive order strictly reverses / selected
        comparisons with a strict naive order. Selected comparisons only: not
        the spec's q_rank over every comparable pair. *)
  ; rank_disagreement_without_position_change : int
    (** observations with a surviving rank disagreement whose positions are
        identical: the counterexample to reading q_rank as q_trade *)
  ; survives : int
  ; within_guard : int
  ; fails : int (** selected comparisons by verdict *)
  ; smallest_surviving : (string * comparison_margin) option
    (** label and comparison with the smallest worst-case gap among those
        that survive; ties broken by label then contract order *)
  ; largest_shortfall : (string * comparison_margin) option
    (** label and comparison with the most negative worst-case gap among
        those within the guard or failing *)
  ; by_underlying : (string * int) list
    (** actionable observations per differing underlying, by count
        descending then name *)
  ; by_session : (F3_input.date * int) list
    (** actionable observations per session, by count descending then date *)
  ; reason_counts : (string * int) list
    (** observations carrying each blocking reason code, by code *)
  }

(** Diagnose every observation and summarize those of [phase]. The result
    does not depend on observation order. *)
val summarize : phase -> observation list -> summary

val summary_to_tsv : summary -> string list

(** The spec's z = 3.41 (Confirmation Wall Standard, section 2.3). *)
val confirmation_wall_z : float

type n_eff =
  | Projected of float (** a projection, e.g. the spec's 180-day 138 *)
  | Measured of float (** measured in the confirmation run *)

type ceiling_line =
  { name : string (** "q_trade_scheduled", ... *)
  ; observed : count
  ; distance : F3_guard.sign option
    (** sign of observed - q_min, exact under [F3_guard]; [None] when the
        denominator is zero *)
  ; n_eff_needed : F3_guard.t option
    (** z^2 (den - num) / num: the N_eff at which [observed] would sit on the
        ceiling; [None] when [num] is zero or [den] is zero *)
  }

type ceiling =
  { c_phase : phase
  ; basis : n_eff
  ; q_min : F3_guard.t (** z^2 / (N_eff + z^2) *)
  ; lines : ceiling_line list (** q_trade and q_robust over scheduled and over resolved *)
  }

(** [Error] when a screening summary is given a measured N_eff, a
    confirmation summary a projected one, or N_eff is not finite and
    positive. *)
val ceiling : summary -> n_eff -> (ceiling, string) result

val ceiling_to_tsv : ceiling -> string list

(** Stable codes, e.g. ["missing_input"], ["tie"], ["synthetic_provenance"]. *)
val input_kind_code : input_kind -> string

val reason_code : reason -> string
val disagreement_code : disagreement -> string
val phase_code : phase -> string

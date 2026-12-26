(** Independent AP-flow stress certificate for selected F3 comparisons.

    Astra Run 1 Phase 2, section 2.1 (audit/context/2026-12-15-astra-run1-phase2-f3.md):
    a structural ordering of X above Y survives every independent adverse
    +/-1%-of-AUM creation/redemption shock only if
    dS_X - dS_Y > J_X + J_Y, and section 3.1 asks that, for selected trades,
    every comparison necessary to preserve their selection be checked.

    This module evaluates exactly the comparisons an explicit {!selection}
    contract supplies. It never invents comparisons: with no selector the
    certificate is {!Unresolved}, not a pass and not a fail. Three points the
    raw arithmetic in [F3_reset] does not enforce:

    - Equality fails, and so does any worst-case gap within the numerical
      guard of zero. A raw float [>] can certify an exact tie (a rounding
      residue of about 2e-19 passes; see f3_stress_test.ml).
        - A rank change between the naive and structural scores is not by itself
      a rank disagreement: one counts only when the structural ordering also
      survives the stress. A rank disagreement is still not execution.
      {!execution} is [Executable] only for a frozen selector whose feasible
      naive and structural positions differ and whose every required
      comparison survives; without a selector it stays unresolved.
    - Synthetic legs are labelled synthetic, so a synthetic certificate can
      never be read as a real pass.

    No thresholds are chosen here: every comparison uses the shared
    scale-aware rounding bound of [F3_guard] (PR 18), the same one
    [F3_input.rank_survives] uses ({!outcome.guard}). Synthetic
    fixtures only; this module reads no files and no market data. *)

(** Where a scored leg came from. *)
type provenance =
  | Checked (** built through [F3_input.check] *)
  | Synthetic (** built from raw synthetic funds; never a real pass *)

(** One underlying's structural score, stress radius and naive score, each
    carrying its [F3_guard] rounding bound. Abstract: build it with {!of_checked} or
    {!synthetic}. *)
type scored

val underlying : scored -> string
val provenance : scored -> provenance

(** dS_hat for the leg, in units of underlying dollar ADV. *)
val delta_s : scored -> float

(** J for the leg, in units of underlying dollar ADV. *)
val stress_radius : scored -> float

(** Naive L(L-1) score, the unchanged baseline. *)
val naive : scored -> float

(** The same three scores with their rounding bounds, for a selector that must
    not order two legs on a rounding residue. *)
val delta_s_guarded : scored -> F3_guard.t

val stress_radius_guarded : scored -> F3_guard.t

(** The dollar ADV the leg was scored with; 0 for {!zero}. *)
val dollar_adv : scored -> float

val naive_guarded : scored -> F3_guard.t

(** The zero score as a leg named {!zero_name}: every score and the radius are
    exactly 0. A comparison against it states a sign, e.g. [above = X],
    [below = zero_name] survives iff dS_X > J_X, which a rule that buys only
    positive scores needs. It carries no input, so it never makes a
    certificate [Checked]: that still needs at least one other leg, all
    checked. *)
val zero : provenance -> scored

val zero_name : string

(** When a leg's inputs became known: [first] is the latest receipt behind [r_a],
    [late] the latest behind [r_late] and the innovations. *)
type known =
  { first : F3_input.instant
  ; late : F3_input.instant
  }

(** A leg from a checked roster. The reset part, J and the naive score come
    from [F3_input.delta_s_guarded], [stress_radius_guarded] and
    [naive_guarded] over the checked AUM and ADV. [innov] adds each fund's
    AP-flow innovations, sum (L (dM + dF) - dK) / checked ADV, looked up by
    ticker; every ticker must be a checked fund of this underlying and appear
    once, with finite amounts. Missing tickers get none. Raises
    [Invalid_argument] for an underlying outside the roster, a non-finite
    return or an invalid innovation.

    Without [known], or with [first] after the decision (15:25) or [late] after
    [F3_input.second_mark] (15:45), comparisons are still evaluated but the
    execution stays unresolved ({!execution_reason.Returns_untimed},
    {!execution_reason.Returns_late}): a return chosen in hindsight must not
    read as an executable position (red team 23N). *)
val of_checked
  :  ?known:known
  -> F3_input.checked
  -> ?innov:(string * F3_reset.innovation) list
  -> F3_input.leg
  -> scored

(** A synthetic leg: the funds of one underlying, its dollar ADV, the 15:25
    return [r_a], the late return [r_late] and each fund's innovations
    (looked up by ticker; missing tickers get none). Raises
    [Invalid_argument] on the name {!zero_name}, an empty fund list, duplicate
    tickers, a
    non-positive or non-finite ADV or net assets, or any non-finite input. *)
val synthetic
  :  underlying:string
  -> adv:float
  -> r_a:float
  -> r_late:float
  -> ?innov:(string * F3_reset.innovation) list
  -> F3_reset.fund list
  -> scored

(** One selected ordering: the selector claims [above] ranks above [below]
    structurally and trades on that claim. *)
type comparison =
  { above : string
  ; below : string
  }

(** Signed position units per underlying, as the selector sized them. An
    underlying left out holds zero. Feasibility (limits, borrow, lot sizes)
    is the selector's claim and is not checked here. *)
type positions = (string * int) list

(** The feasible positions the naive baseline and the structural model would
    each take at this decision. *)
type position_pair =
  { naive_positions : positions
  ; structural_positions : positions
  }

(** The explicit selection contract: who selected, whether the selector was
    frozen before evaluation data, every comparison needed to preserve the
    selection, and the positions it produced. *)
type selection =
  { selector : string
  ; frozen : bool
  ; comparisons : comparison list
  ; positions : position_pair option
  }

(** Why no verdict can be given yet. *)
type unresolved =
  | Missing_selector (** no selection contract was supplied *)
  | Empty_selection of string (** the named selector supplied no comparison *)
  | Input_refused of string list
  (** [F3_input.check] refused the checked input; its issues, as
      [F3_input.issue_to_tsv], e.g. a decision not at 15:25 ET or one that
      touches the protected window *)

(** Malformed contract or legs. *)
type issue =
  | Duplicate_leg of string
  | Unknown_leg of string (** a comparison names an underlying with no leg *)
  | Self_comparison of string
  | Duplicate_comparison of comparison
  | Contradictory_comparison of comparison
  (** both [a above b] and [b above a] were selected; carries the pair in
      canonical order, the smaller [(above, below)], whatever the contract
      order *)
  | Blank_selector
  | Duplicate_position of string (** one underlying listed twice in a side *)

type verdict =
  | Survives (** worst-case gap > guard *)
  | Within_guard (** |worst-case gap| <= guard: a tie, which fails *)
  | Fails (** worst-case gap < -guard *)

(** Naive versus structural order, for the selected direction. *)
type rank_change =
  | Rank_change (** naive strictly ranks [below] above [above] *)
  | No_rank_change (** naive strictly agrees with the selection *)
  | Naive_tie (** naive gap within its numerical guard *)

type outcome =
  { comparison : comparison
  ; separation : float (** dS_above - dS_below *)
  ; radius : float (** J_above + J_below *)
  ; worst_gap : float
    (** separation - radius: the minimum structural gap over every
      independent adverse +/-1% AUM flow, attained at a corner of the box *)
  ; guard : float (** [F3_guard] error bound on [worst_gap] *)
  ; verdict : verdict
  ; rank_change : rank_change
  ; rank_disagreement : bool
    (** [verdict = Survives] and [rank_change = Rank_change]: a surviving
      pairwise reversal, not an execution *)
  }

type status =
  | Unresolved of unresolved
  | Invalid of issue list (** sorted, so independent of input order *)
  | Evaluated of outcome list (** in contract order *)

(** Why the selection is not executable, or why that cannot be decided. *)
type execution_reason =
  | No_selector
  | Selector_not_frozen
  | No_positions
  | Identical_positions (** naive and structural positions are the same *)
  | Comparisons_unevaluated (** contract invalid or without comparisons *)
  | Comparison_not_surviving of comparison
  | Returns_untimed of string (** checked leg whose returns carry no receipt *)
  | Returns_late of string (** checked leg with a return known too late *)

type execution =
  | Executable
  (** frozen selector, differing feasible positions, every comparison
      survives *)
  | Not_executable of execution_reason list
  (** decided: identical positions or a comparison that does not survive *)
  | Execution_unresolved of execution_reason list
  (** no selector, not frozen, no positions, nothing evaluated, or a checked
      leg whose returns are untimed or late *)

type certificate =
  { status : status
  ; execution : execution
  ; provenance : provenance
    (** [Checked] only when a leg other than {!zero} was supplied and every
      leg is checked *)
  ; notes : string list
    (** known gaps carried for review, e.g. no innovations on checked legs *)
  }

(** Evaluate every comparison the contract supplies, against these legs. A
    missing contract is [Unresolved Missing_selector] even when legs are
    supplied. *)
val certify : selection option -> scored list -> certificate

(** [certify] over the result of [F3_input.check]. On [Ok c] each builder is
    applied to [c] (typically [fun c -> of_checked c leg]). On [Error issues]
    no leg is scored and the certificate is [Unresolved (Input_refused _)],
    with execution unresolved: a refusal is reported, never raised, and takes
    precedence over a missing selector. *)
val certify_check
  :  selection option
  -> (F3_input.checked, F3_input.issue list) result
  -> (F3_input.checked -> scored) list
  -> certificate

(** True only for [Evaluated] with every comparison [Survives]. Read
    [provenance] before treating it as more than a synthetic exercise. *)
val all_survive : certificate -> bool

(** Number of selected comparisons that are rank disagreements. *)
val rank_disagreements : certificate -> int

val execution_reason_to_tsv : execution_reason -> string

(** ["checked"] or ["synthetic"]. *)
val provenance_code : provenance -> string

(** ["executable [p]"], ["not_executable [p]"] or ["execution_unresolved [p]"],
    with [p] the provenance code, then the reasons, tab-separated. The
    provenance is a required argument: there is no rendering of an execution
    without it, so a synthetic certificate always reads
    ["executable [synthetic]"]. *)
val execution_to_tsv : provenance -> execution -> string

(** [execution_to_tsv c.provenance c.execution]. *)
val certificate_execution_to_tsv : certificate -> string

(** Bare codes for programmatic matching only; reports render verdicts with
    [outcome_to_tsv], which always carries provenance. *)
val verdict_code : verdict -> string

val rank_change_code : rank_change -> string
val issue_to_tsv : issue -> string
val unresolved_to_tsv : unresolved -> string

(** [above \t below \t verdict \t rank_change \t rank_disagreement \t worst_gap \t
    guard], floats with %.17g. *)
val outcome_to_tsv : provenance -> outcome -> string

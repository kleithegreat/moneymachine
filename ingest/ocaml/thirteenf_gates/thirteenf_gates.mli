(** Registered kill gates for the Rank 3 13F incremental-value test (Wave 20F), evaluated on decisions that
    {!Thirteenf_pairs} built and scored.

    The registration (audit/context/2026-12-15-astra-run3-nonkalshi.md, section "3. Institutional disclosure
    cascades", "Hours 36-48 - kill unless all pass", lines 182-185) fixes four floors, copied below as constants
    and never parameters:

    - line 182: at least 1,150 uniquely mapped, eligible issuer decisions per window;
    - line 183: at least 3 percentage points of directional accuracy improvement over the baseline in each window;
    - line 184: the improvement survives removing the five largest manager families and the busiest filing day;
    - line 185: planning [N_eff] at least 450 after residual manager-family and date clustering.

    The overnight directive (Wave 20F) restates the same floors. Where the registration leaves a definition open,
    this module does not pick one: each open definition is a {!conventions} field, and a gate that needs a field
    left [None] reports [Hold] naming it. Every candidate value is still computed and reported as a diagnostic,
    so the caller sees how much a convention matters without the code choosing it.

    Gates are machinery, not results: on synthetic inputs they say nothing about the hypothesis, and on real
    inputs a [Fail] is a gate outcome, not an economic verdict. Mapping gate outcomes to a research verdict is
    the caller's.

    {b Exact arithmetic.} Accuracy differences are exact rationals over the shared denominator of
    {!Thirteenf_pairs.stratum} ([positive + negative]); the 3-point floor is compared without rounding, so a
    difference of exactly 3.00 points passes and one a single decision short fails. *)

(** {1 Registered floors} *)

(** the file the floors are copied from *)
val registration : string

(** 1,150 (line 182) *)
val floor_decisions : int

(** 3 percentage points (line 183) *)
val floor_improvement_pp : int

(** five largest manager families (line 184) *)
val removed_families : int

(** 450 (line 185) *)
val floor_planning_n_eff : int

(** {1 Open definitions} *)

(** What line 182 counts as a decision, within the one scored stratum. *)
type decision_count =
  | Count_events
  (** every first-crossing event, including [Zero] and [Uncertain] outcomes *)
  | Count_scored (** [Positive], [Negative] and [Zero] outcomes; [Uncertain] excluded *)
  | Count_decided (** [Positive] and [Negative] outcomes only: the accuracy denominator *)

(** What an abstention on a decided outcome earns in accuracy. {!Thirteenf_pairs} counts it against the
    denominator and never credits it; fractional credit is a possible reading of the original screen. *)
type tie_credit =
  | No_credit
  | Half_credit

(** What "the five largest manager families" means (line 184). *)
type family_rank =
  | By_attributed_decisions
  (** most events in the scored stratum attributed to the family (any outcome, [Zero] and [Uncertain]
      included); a tie between the fifth and sixth holds the gate ({!Tie}) *)
  | Ranked of string list
  (** the caller's order (for example by member count from [Thirteenf_family]); the first five are removed.
      Each of them must have an event in the scored stratum, and the list must name five unless the stratum has
      fewer families; otherwise the gate is [Invalid] *)

(** What "the busiest filing day" means (line 184). *)
type busiest_day =
  | By_decision_count
  (** the day label with most events in the scored stratum; a tie for the most holds the gate ({!Tie}) *)
  | Named_day of string
  (** the caller's day label (for example the day with most filings); it must label an event of the scored
      stratum, otherwise the gate is [Invalid] *)

(** Whether the two removals are tested separately, together or both. A removal drops every scored-stratum
    event attributed to any removed family (or labelled with the busiest day) and rescores what is left through
    {!Thirteenf_pairs.pair}; it does not rebuild events without those families' disclosures, which could move
    crossings and outcomes. Both removal sets are ranked once, on the whole stratum, before anything is
    dropped. Those two readings are this module's, and are listed as open in its PR. *)
type removal =
  | Each_separately
  | Jointly
  | Each_and_jointly

(** What "survives" means after a removal. *)
type survival =
  | At_registered_margin (** the improvement is still at least 3 points *)
  | Positive_improvement (** the improvement is still above zero *)

type conventions =
  { decision_count : decision_count option
  ; tie_credit : tie_credit option
  ; family_rank : family_rank option
  ; busiest_day : busiest_day option
  ; removal : removal option
  ; survival : survival option
  }

(** Every field [None]: every gate that needs a convention holds. *)
val unresolved : conventions

(** {1 Inputs} *)

(** Labels that do not name one family across the given decisions. {!Thirteenf_pairs} promises a label only within
    one event, so counting by label across events is safe only when both lists are empty. *)
type label_instability =
  { split_labels : (string * string list list) list
    (** a label whose voting members are disjoint sets at different decisions, so nothing shown says it is one
        family: the label and the sets *)
  ; moved_ciks : (string * string list) list
    (** a CIK counted under more than one label, and the labels *)
  }

val label_instability : Thirteenf_pairs.event list -> label_instability

(** The families and day label attributed to one decision, for the concentration gate. By default ([attribution =
    None]) they come from the event itself: the labels of {!Thirteenf_pairs.event.families} (the families behind
    breadth, as known at the decision) and its [filing_day] (the crossing filing's EDGAR date). Those labels are
    compared across events here, although {!Thirteenf_pairs} promises a label only within one event (it is the
    lookup's label at that instant). So when {!label_instability} finds any label or filer that moved, the
    concentration gate holds on [Unresolved "family_identity"]; [Thirteenf_identity] gives stable identities to
    pass here instead, as does a caller who reads "families" more widely (for example including outcome-window
    voters). *)
type attribution =
  { a_issuer : string
  ; families : string list (** non-empty, distinct labels *)
  ; day : string (** non-empty label, compared as a string *)
  }

(** One registered window. [events] and both arms are exactly what {!Thirteenf_pairs.pair} takes; [timing] names
    the one stratum the gates score, since {!Thirteenf_pairs} never totals across timings. A given
    [attribution] must cover every event of that stratum and name no issuer outside [events]; only the
    concentration gate reads it. *)
type window =
  { label : string
  ; timing : Thirteenf_pairs.timing
  ; events : Thirteenf_pairs.event list
  ; baseline : string * (string * Thirteenf_pairs.prediction) list
  ; structural : string * (string * Thirteenf_pairs.prediction) list
  ; attribution : attribution list option
    (** [None]: from each event's families and filing day *)
  }

(** A measured planning [N_eff], computed by the caller. The registration names no formula and no scope, so
    [formula] is required provenance text (never interpreted) and the scope is the caller's choice. A value
    above the number of events it could be computed from (the window's events, or all windows' for [Pooled]) is
    [Invalid], as is a NaN, an infinity or a negative value (including [-0.]). *)
type n_eff_value =
  | Per_window of (string * float) list (** one value per window label *)
  | Pooled of float

type n_eff =
  { formula : string
  ; value : n_eff_value
  }

(** {1 Results} *)

type gate_id =
  | Decisions
  | Improvement
  | Concentration
  | Planning_n_eff

(** Precedence, strongest first: [Invalid] (inputs the machinery cannot score), [Hold] (an open convention, a
    missing measurement or an empty denominator), [Fail], [Pass]. *)
type status =
  | Pass
  | Fail
  | Hold
  | Invalid

type reason =
  | Unresolved of string (** a {!conventions} field, or ["planning N_eff"] *)
  | Empty_denominator of string (** what had no decided outcome *)
  | Input of string (** a problem with the caller's inputs *)
  | Tie of string
  (** a removal set decided only by label order (a tie at the fifth family or for the busiest day): the
      registration cannot say which to remove, so the gate holds; a [Ranked] list or [Named_day] resolves it *)

type gate =
  { gate : gate_id
  ; window : string option (** [None] for a pooled or whole-input gate *)
  ; status : status
  ; value : string option
    (** an integer, a two-decimal rounding (half away from zero) of an exact rational, or a float *)
  ; floor : string
  ; margin : string option
    (** the exact [value - floor], formatted the same way; its sign is the exact sign, so a value a hair below the
      floor reads ["3.00"] with margin ["-0.00"]. Status comes from the exact comparison, never the strings. *)
  ; reasons : reason list
  }

(** One removal tested by the concentration gate. *)
type removal_result =
  { removed : string (** ["families"], ["day"] or ["families+day"] *)
  ; dropped_events : int (** events of the scored stratum dropped *)
  ; remaining_decided : int
  ; improvement : string option
    (** under the chosen tie credit; [None] when nothing decided remains *)
  }

(** Everything computed for one window, under every convention, whether or not it was chosen. *)
type diagnostics =
  { d_window : string
  ; events : int
  ; scored : int
  ; decided : int
  ; improvement_no_credit : string option
  ; improvement_half_credit : string option
  ; top_families : string list
    (** under the chosen [family_rank], or [By_attributed_decisions] if unset *)
  ; families_tied_at_cutoff : bool
  ; busiest : string option
    (** under the chosen [busiest_day], or [By_decision_count] if unset *)
  ; busiest_tied : bool
  ; distinct_days : int
  ; max_events_one_day : int
  ; distinct_families : int
  ; max_events_one_family : int
  ; removals : removal_result list
    (** those the chosen [removal] requires; empty when it is unset *)
  }

type report =
  { gates : gate list
    (** windows in input order; per window: decisions, improvement, concentration; then N_eff *)
  ; summary : status (** the strongest status among [gates] *)
  ; unresolved_conventions : string list (** sorted, distinct *)
  ; diagnostics : diagnostics list
    (** windows whose inputs paired; the others are [Invalid] *)
  }

(** [evaluate conventions ~n_eff windows]. Raises [Invalid_argument] for no windows, an empty window label or two
    windows with one label. Every other input problem is a gate reason, so one bad window never hides another's
    results. Input order within a window does not change the report. *)
val evaluate : conventions -> n_eff:n_eff option -> window list -> report

val status_code : status -> string
val gate_code : gate_id -> string
val report_to_json : report -> Yojson.Safe.t

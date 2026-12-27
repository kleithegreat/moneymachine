(** The Rank 3 test from extracts to gates, price-blind (audit/context/2026-12-15-astra-run3-nonkalshi.md, lines
    167-185): decisions, naive controls, the graph predictor and its ablations on identical decisions, scores,
    concentration, sensitivity to the open definitions, and the four registered gates.

    {b Two stages.} {!freeze} writes every decision and every arm's prediction with the settings, the input digests
    and the digest of each frozen graph, and no outcome. {!score} rebuilds the decisions, refuses if anything
    frozen differs, and only then reads outcomes. A prediction cannot be revised after its outcome was seen
    without the frozen file's digest changing.

    {b Nothing here decides a research question.} Settings have no defaults: a missing one is an error. The gate
    conventions of {!Thirteenf_gates} may be left open, and then the gates hold; {!score} reports what each
    choice would give, for every combination, so the size of each open question is visible before it is answered.
    A gate outcome on synthetic or 2025 development input says nothing about the hypothesis. *)

(** {1 Settings} *)

(** A filer whose family the graph calls ambiguous (a reference to a manager nobody is known to be). *)
type ambiguous =
  | Set_aside (** no family, so no vote: every such filer leaves the screen *)
  | Use_partial (** the family its resolved links give, possibly too small *)

type when_silent =
  | Abstain
  | Follow_raw
  (** the structural arm repeats raw breadth where the graph has nothing to say, so the two arms differ only
        where it speaks *)

type identity =
  | Labels
  | At_window_start
  | At_window_end
  | Lineage

type window =
  { label : string
  ; period : string
  }

type settings =
  { windows : window list
  ; history_quarters : int
    (** past quarters whose changes the graph learns from; each needs the quarter before it too *)
  ; convention : Thirteenf_reconcile.convention
  ; issuers : Thirteenf_develop.issuers
  ; family_policy : Thirteenf_relations.policy
  ; near_identical : Thirteenf_relations.near_identical option
    (** applied to the last reports certainly known before each window (registration step 3) *)
  ; ambiguous_families : ambiguous
  ; graph : Thirteenf_predict.params
  ; votes : [ `Adjusted | `Raw ]
    (** which direction a disclosure votes with, in the past and at a decision *)
  ; when_silent : when_silent
  ; identity : identity (** of families across decisions, for concentration *)
  ; timing : Thirteenf_pairs.timing
    (** the one stratum the gates score; [Filing_day_only] exactly when [convention.clock] is [Filing_day] *)
  ; gates : Thirteenf_gates.conventions
  ; n_eff : string option
    (** a candidate's name from {!n_eff_candidates}; [None] holds the gate *)
  }

(** Reads a settings object, refusing an unknown, missing or repeated field and naming it. A dated issuer file is
    named in [issuers] as [{"dated": FILE}], relative to [dir]. *)
val settings_of_json : dir:string -> Yojson.Safe.t -> (settings, string) result

val settings_to_json : settings -> Yojson.Safe.t

(** Every report period the settings need loaded: each window's, its prior, and the history's. *)
val periods : settings -> string list

(** {1 Stage one} *)

(** The baseline first, then the controls, then the structural arm and its ablations. *)
val arms : string list

(** ["raw_breadth"], the registered baseline *)
val baseline_arm : string

(** ["graph"] *)
val structural_arm : string

type decision =
  { d_issuer : string
  ; d_at : int
  ; d_side : Thirteenf_pairs.side
  ; d_filing_day : string
  ; d_timing : Thirteenf_pairs.timing
  ; d_families : string list
  ; d_predictions : (string * Thirteenf_pairs.prediction) list
    (** one per arm, in {!arms} order *)
  ; d_score : int (** the structural arm's signed sum *)
  ; d_candidates : int
  ; d_informed : int
  }

type frozen_window =
  { f_label : string
  ; f_period : string
  ; f_freeze_at : int
    (** the start of the decision window: nothing later was learned from *)
  ; f_graphs : (string * string) list (** graph name and digest *)
  ; f_graph_size : Thirteenf_predict.size
  ; f_quarters_learned : (string * int) list
    (** past period and the reports learned from it *)
  ; f_past_reports_late : int
    (** past reports skipped because they were not certainly known by the freeze *)
  ; f_ambiguous_filers : int
    (** filers of the window whose family was ambiguous at the freeze *)
  ; f_decisions : decision list
  }

type frozen =
  { f_settings : settings
  ; f_inputs : (string * string) list
  ; f_windows : frozen_window list
  }

val freeze : Thirteenf_data.t -> settings -> frozen
val frozen_to_json : frozen -> Yojson.Safe.t

(** sha256 of {!frozen_to_json}'s compact text. *)
val frozen_digest : frozen -> string

(** {1 Stage two} *)

exception Frozen_differs of string

type arm_score =
  { arm : string
  ; correct : int
  ; wrong : int
  ; abstain : int
  ; only_arm : int (** decided outcomes this arm got right and the baseline did not *)
  ; only_baseline : int
  ; gain_no_credit : string option (** percentage points over the baseline *)
  ; gain_half_credit : string option
  ; gain_both_answer : string option
    (** over decided outcomes on which neither abstained: the part of a gain that is not the baseline's ties *)
  }

(** One way to turn paired results into an effective sample. Each uses [d], this arm's correctness less the
    baseline's, over decided outcomes, and never exceeds their number. *)
type n_eff_candidate =
  { n_name : string
  ; n_formula : string
  ; n_value : float option (** [None] when it cannot be computed *)
  }

(** The registration asks for a planning N_eff "after residual manager-family and date clustering" and gives no
    formula. These are the candidates computed. *)
val n_eff_candidates : string list

(** [effective_sample ~clusters d]: [N / max(1, sum over pairs in one cluster of e_i e_j / sum of e_i^2)] with [e]
    the demeaned [d] and a pair in one cluster when [clusters] gives them any key in common (each with itself
    included). At most [N]; [None] when [d] is empty or constant. *)
val effective_sample : clusters:string list array -> float array -> float option

(** What one open definition does to one gate: over all settings of the others, how often changing it changes the
    status. *)
type leverage =
  { l_gate : Thirteenf_gates.gate_id
  ; l_field : string
  ; l_changes : int
  ; l_of : int (** comparisons made *)
  }

type grid =
  { g_statuses : (Thirteenf_gates.gate_id * (Thirteenf_gates.status * int) list) list
    (** over every combination of the open definitions *)
  ; g_leverage : leverage list
  }

type scored_window =
  { s_label : string
  ; s_events : int
  ; s_decided : int
  ; s_zero : int
  ; s_uncertain : int
  ; s_other_strata : int (** decisions in strata the gates do not read *)
  ; s_arms : arm_score list
  ; s_best_control : string option
    (** the naive arm with most correct, the baseline included; a graph that does not beat it has shown nothing *)
  ; s_n_eff : n_eff_candidate list
  ; s_identity : (Thirteenf_identity.attributed, Thirteenf_identity.problem) result
  ; s_rankings : Thirteenf_identity.ranking list
  ; s_instability : Thirteenf_identity.instability
  ; s_filings_day : string option
    (** the date with most first originals of the period, another reading of "the busiest filing day" *)
  ; s_grid : grid
  }

type report =
  { r_frozen_digest : string
  ; r_windows : scored_window list
  ; r_gates : Thirteenf_gates.report
    (** the structural arm under the settings' conventions *)
  }

(** Raises {!Frozen_differs} when the data, the settings or any recomputed decision or prediction is not what was
    frozen. *)
val score : Thirteenf_data.t -> settings -> frozen_text:string -> report

val report_to_json : report -> Yojson.Safe.t
val report_to_markdown : report -> string

(** Live-edge Confirmation Wall and prospective kill-test evaluator.

    One evaluator for the three Astra Run 1 Phase 2 finalists
    (audit/context/2026-12-15-astra-run1-phase2-f{1,2,3}.md). It scores two endpoints
    jointly over the same matched observations:

    - standalone: challenger net P&L, which must be positive;
    - incremental: challenger net P&L minus the risk-matched 20-line baseline, which
      must also be positive.

    Each endpoint gets two dependence-adjusted effective sample sizes: the daily-
    clustered five-lag Bartlett [N_eff] (F1 section 3.3C) and the non-overlapping
    five-session weekly-block [N_eff] (F2 section 3.3). Confirmation needs
    [mean > wall_z * sigma / sqrt N_eff]; the projected days to reach that, the larger of
    the two estimators', must not exceed the horizon. The incremental endpoint is also
    checked against the Cauchy-Schwarz floor on actionable disagreement (F3 section 2.4).

    Anti-selection, as in [Paired_brier]: every scheduled observation is scored. There is
    no filter argument; incomplete observations count toward the completeness clause and
    keep their recorded P&L. Missing evidence (an attestation of [None]) fails its clause
    rather than passing it. *)

(** The Confirmation Wall Standard multiplier. Frozen; deliberately not configurable. *)
val wall_z : float

(** How endpoint means are normalized. *)
type normalization =
  | Per_challenger_trade
  (** F1: divide by the number of challenger-active observations [n_C] *)
  | Per_observation
  (** F2/F3: divide by every scheduled observation, flat ones included *)

(** How the baseline is scaled in the incremental endpoint. *)
type matching =
  | Risk_matched
  (** F1: [k = sum challenger_risk / sum baseline_risk]; the incremental endpoint is
      [(sum challenger - k * sum baseline) / n] *)
  | Unit (** F2/F3: [k = 1], a plain paired difference *)

(** One scheduled, matched opportunity. Invariants checked by [evaluate]:
    - a flat side ([*_active = false]) has zero P&L and zero risk;
    - [positions_differ = false] implies identical activity, P&L and risk on both sides
      (the premise of the disagreement bound). *)
type obs =
  { session : int (** trading-session index; consecutive sessions differ by 1 *)
  ; cluster : int
    (** distinct-episode id: overlapping episodes across instruments share one (F1 3.2) *)
  ; challenger : float (** challenger net P&L, bp *)
  ; baseline : float (** baseline net P&L, bp, same cost methodology *)
  ; challenger_risk : float (** ex-ante risk the challenger deploys, >= 0 *)
  ; baseline_risk : float (** ex-ante risk the baseline deploys, >= 0 *)
  ; challenger_active : bool
  ; baseline_active : bool
  ; positions_differ : bool (** executable positions differ (F3 [q_trade]) *)
  ; complete : bool (** every required decision and execution observation recorded *)
  }

type stage =
  | Gate_48h
  | Week2_checkpoint
  | Week6_decision

type verdict =
  | Kill
  | Continue
  | Promote

(** Thresholds. Echoed into the JSON so a verdict records what it was judged against. *)
type config =
  { normalization : normalization
  ; matching : matching
  ; bartlett_lags : int (** 5 *)
  ; block_sessions : int (** 5 *)
  ; block_calendar_days : float (** 7: one complete block is one calendar week *)
  ; horizon_days : float (** 180: maximum projected confirmation length *)
  ; min_confirm_days : float (** 90: floor on the chosen confirmation length *)
  ; shadow_days : float (** 42: calendar length of the six-week shadow run *)
  ; min_n_eff : float (** 30: Bartlett floor per endpoint at week 6 *)
  ; min_blocks : int (** 2: weekly blocks needed for a dispersion estimate *)
  ; completeness_floor : float (** 0.95 *)
  ; gate_min_baseline_clusters : int (** 6 *)
  ; gate_min_selected_clusters : int (** 3 *)
  ; gate_min_disagreement_clusters : int (** 2 *)
  ; week2_min_selected_clusters : int (** 10 *)
  ; standalone_overhead_bp : float
    (** fixed expense per standalone unit (e.g. the data subscription), charged to the
      standalone mean only, never to the incremental one (F1 2.7) *)
  }

(** F1's pre-registered values with [Per_challenger_trade] and [Risk_matched]. *)
val default_config : config

(** One stage's sample. [sessions = (start, stop)] is the half-open session range the
    stage covers; weekly blocks are aligned to [start], and every [obs.session] must lie
    inside. [elapsed_days] is calendar days, used for [r_eff = N_eff / elapsed_days]. *)
type sample =
  { obs : obs list
  ; sessions : int * int
  ; elapsed_days : float
  ; attestations : (string * bool option) list
    (** externally verified facts (borrow, execution, identifiability, feed health ...);
      each becomes a clause [attest:<name>] that passes only on [Some true] *)
  }

type error =
  | Empty_sample
  | Bad_sessions of int * int
  | Session_out_of_range of int
  | Non_finite of string
  | Negative_risk of int (** index in [obs] *)
  | Flat_with_exposure of int
  | Identical_positions_differ of int
  | Bad_elapsed_days of float
  | Duplicate_attestation of string
  | Bad_config of string
  | Missing_prior_stage of stage (** a later stage was supplied without this one *)
  | Invalid_json of string

val error_to_string : error -> string
val stage_to_string : stage -> string
val stage_of_string : string -> (stage, error) Stdlib.result
val verdict_to_string : verdict -> string

(** [wall_z * sigma / sqrt n_eff]; [None] unless [sigma >= 0] and [n_eff > 0]. *)
val mde : sigma:float -> n_eff:float -> float option

(** [ceil ((wall_z * sigma / mean) ^ 2)]; [None] unless [mean > 0] and [sigma > 0]. *)
val n_required : sigma:float -> mean:float -> int option

(** [wall_z^2 / (n_eff + wall_z^2)]: the least fraction of observations on which the
    positions must differ for the incremental endpoint to be confirmable at [n_eff]. *)
val q_min : n_eff:float -> float

(** Daily-clustered Bartlett estimator over endpoint contributions [(session, x)]:
    [V = sum_d U_d^2 + 2 sum_{l=1}^{lags} (1 - l/(lags+1)) sum_d U_d U_{d-l}] with
    [U_d] the session sums, and [N_eff = n * min 1 (sum x^2 / V)]. [None] when
    [sum x^2 = 0] or [V <= 0]. *)
val bartlett_n_eff : lags:int -> n:int -> (int * float) list -> float option

type bartlett =
  { sigma : float option (** sqrt (sum x^2 / n) *)
  ; n_eff : float option
  ; mde : float option
  ; r_eff : float option (** effective observations per calendar day *)
  ; n_required : int option
  ; t_required_days : float option (** n_required / r_eff *)
  }

type weekly =
  { blocks : int (** complete non-overlapping blocks *)
  ; block_mean : float option (** mean block-summed P&L *)
  ; block_sd : float option (** sample SD (n - 1) of block sums *)
  ; block_mde : float option
  ; block_n_required : int option
  ; block_t_required_days : float option (** block_n_required * block_calendar_days *)
  }

type endpoint =
  { mean : float option (** bp per normalization unit; [None] when [n = 0] *)
  ; bartlett : bartlett
  ; weekly : weekly
  ; t_required_days : float option
    (** the larger of both estimators' projections; [None] if either is undefined *)
  }

type stats =
  { n_obs : int
  ; n_challenger : int
  ; n_units : int (** the normalization denominator *)
  ; completeness : float
  ; k : float option (** [None] under [Risk_matched] with zero total baseline risk *)
  ; baseline_clusters : int
  ; selected_clusters : int
  ; disagreement_clusters : int
  ; q_obs : float (** fraction of observations with differing positions *)
  ; q_n_eff_horizon : float option
    (** incremental Bartlett N_eff rescaled to all observations, projected to the horizon *)
  ; q_min : float option
  ; standalone : endpoint
  ; incremental : endpoint
  }

type clause =
  { name : string
  ; pass : bool
  }

type result =
  { stage : stage
  ; verdict : verdict
  ; clauses : clause list (** fixed order per stage *)
  ; failed : string list (** names of failing clauses, in clause order *)
  ; stats : stats
  ; t_confirm_days : int option
    (** on [Promote]: [max min_confirm_days (ceil max_j t_required_j)] *)
  }

val compute_stats : config -> sample -> (stats, error) Stdlib.result

(** Gate and week-2 pass to [Continue]; week 6 passes to [Promote]. Any failed clause
    is [Kill]. *)
val evaluate : config -> stage -> sample -> (result, error) Stdlib.result

type outcome =
  | Evaluated of result
  | Skipped_after of stage
  (** not evaluated because this earlier stage killed: reported as [Kill] with the
      single failed clause [prior_stage:<name>] *)

(** Sequential run. A stage whose sample is absent is [null] (not reached); supplying a
    stage without every earlier one is [Missing_prior_stage]. *)
type run =
  { gate : outcome option
  ; week2 : outcome option
  ; week6 : outcome option
  ; final : verdict option (** the first [Kill], else the last reached verdict *)
  }

val run
  :  config
  -> ?gate:sample
  -> ?week2:sample
  -> ?week6:sample
  -> unit
  -> (run, error) Stdlib.result

(** Single-stage input bundle, mirroring the [live_eval] object emitted by
    [Mmfabric.F1_f2_replay]. *)
type input =
  { stage : stage
  ; config : config
  ; sample : sample
  }

val config_to_json : config -> Yojson.Safe.t
val sample_to_json : sample -> Yojson.Safe.t
val input_to_json : input -> Yojson.Safe.t
val result_to_json : result -> Yojson.Safe.t

(** [{"schema":"live_eval/1","config":...,"48h_gate":...,"week2_checkpoint":...,
    "week6_decision":...,"final":...}]. Deterministic: fixed key order, no wall-clock
    or environment input, [null] for undefined statistics. *)
val run_to_json : config -> run -> Yojson.Safe.t

val run_to_string : config -> run -> string

(** Deserialize either a standalone [live_eval] input JSON object
    ([{"stage":...,"config":...?,"sample":...}]) or a full [f1_f2_replay/1] report
    wrapper ([{"schema":"f1_f2_replay/1",...,"live_eval":{...}}]).

    Validates duplicate and unknown object keys, finite numeric fields (rejecting
    non-finite values and [null], the emitters' encoding of them, with [Non_finite]),
    and frozen [wall_z] (rejecting any value other than [3.41] with [Bad_config]). A
    wrapper must name its [finalist] ([F1] or [F2]), which fixes the allowed report keys
    and the [live_eval] normalization and matching ([Bad_config] on a mismatch), and an
    [outcome] of [pass], [kill] or [machinery_failed]. The wrapper's [outcome] is
    validated but not carried: a [machinery_failed] report still scores, and its failed
    [attest:*] clauses make the verdict [Kill], so read the outcome beside the verdict.
    Omitted [config] fields inherit [default_config]; omitted [attestations] defaults
    to [[]]. *)
val input_of_json : Yojson.Safe.t -> (input, error) Stdlib.result

(** Deserialize with {!input_of_json} and evaluate the stage with {!evaluate}. *)
val evaluate_json : Yojson.Safe.t -> (result, error) Stdlib.result

(** Deserialize with {!input_of_json}, evaluate with {!evaluate}, and render the
    deterministic [live_eval/1] JSON report ({!run_to_json} for the evaluated stage). *)
val score_json : Yojson.Safe.t -> (Yojson.Safe.t, error) Stdlib.result

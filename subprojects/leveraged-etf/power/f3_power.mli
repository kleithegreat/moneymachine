(** What F3's confirmation wall requires once positions agree on most
    observations.

    Phase 2 section 2.4 bounds the standardized mean of the paired difference
    [D = P&L_structural - P&L_naive] by [sqrt (q / (1 - q))], where [q] is the
    fraction of scheduled observations with different positions. That is the
    best case, with no variance among the differing observations. These
    functions add that variance: with [D = 0] on the rest and mean [mu],
    standard deviation [sigma] on the differing ones,

    [E D = q mu], [Var D = q sigma^2 + q (1 - q) mu^2],

    and the wall [E D / sd D >= z / sqrt N_eff], [z = 3.41].

    [N_eff] is always supplied by the caller. No formula for it is registered
    and none is chosen here. Nothing here is evidence: every input is a
    planning scenario or a count the caller measured.

    Functions raise [Invalid_argument] on inputs outside their stated range. *)

(** Smallest [mu], in the units of [sigma], that clears the wall; [None] when no
    [mu] does, which is exactly [q <= F3_reset.q_min n_eff]. [n_eff > 0],
    [0 <= q <= 1], [sigma > 0]. *)
val conditional_mde : n_eff:float -> q:float -> sigma:float -> float option

(** [N_eff] at which a true [mu] just clears the wall:
    [z^2 (sigma^2 / mu^2 + 1 - q) / q]. [0 < q <= 1], [mu > 0]. *)
val n_eff_needed : q:float -> mean:float -> sigma:float -> float

(** How a scheduled session whose inputs were refused enters the endpoint. The
    registration keeps scheduled zero-difference observations and forbids
    replacing failed ones; it does not say which of these a refused session
    is. *)
type unchecked =
  | Excluded (** left out of the mean and of [N] *)
  | Zero_difference (** both strategies flat, kept in both *)

type collection =
  { checked_share : float (** checked sessions / scheduled sessions *)
  ; units_per_session : float
    (** observations per session: 1 for a session unit, the pair count for a
        pair unit *)
  ; design_effect : float
    (** observations per effective observation; 1 only if independent *)
  ; unchecked : unchecked
  }

(** Scheduled sessions needed for [mu] to clear the wall, when a checked
    observation differs with probability [q]. *)
val sessions_needed : collection -> q:float -> mean:float -> sigma:float -> float

(** Smallest [q] among checked observations that passes section 2.4's best-case
    ceiling after this many scheduled sessions, above 1 when none does. *)
val q_min_after : collection -> sessions:float -> float

(** Trading sessions in a span of calendar days, at 252 per 365.25. *)
val sessions_in_days : float -> float

(** {2 Screens on a count of disagreements} *)

(** [P (K >= k)] for [K] binomial [(n, q)]. *)
val binomial_tail : n:int -> k:int -> q:float -> float

(** Smallest count that reaches the frequency threshold over [n]. *)
val count_reaching : n:int -> threshold:float -> int

(** Chance that a screen of [n] independent observations reaches [threshold]
    when the true frequency is [q]. *)
val pass_probability : n:int -> threshold:float -> q:float -> float

(** Exact one-sided bounds on the frequency given [k] of [n] (Clopper-Pearson):
    the largest and smallest [q] not rejected at [level]. *)
val upper_bound : n:int -> k:int -> level:float -> float

val lower_bound : n:int -> k:int -> level:float -> float

(** Fewest observations, all agreeing, that reject a true frequency of
    [threshold] at [level]. *)
val agreeing_run_to_reject : threshold:float -> level:float -> int

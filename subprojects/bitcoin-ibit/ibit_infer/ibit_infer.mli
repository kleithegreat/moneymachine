(** Historical IBIT association experiment (H-1): the frozen inference procedure and the
    structural design-matrix diagnostics, run only on synthetic fixtures.

    Inherits Phase 2 §7.4 and §9–§12 (audit/context/2026-12-15-astra-p2-hl-ibit-bip.md)
    with H-1's overrides from the overnight directive: day- and week-clustered lower bounds
    taking the less favorable; measured [N_eff >= 50] per primary mean; the parent seed and
    9,999 replications; [p_clock <= 0.025]; both structural p-values (week sign flips and
    the restricted-null wild bootstrap) [<= 0.025]; Holm for promoted secondaries; and
    coverage [>= 95%] separately by arm, comparison, latency and era.

    Nothing here produces a verdict. Each gate reports [Met], [Not_met] or [Unmeasurable];
    mapping those to HOLD, KILL, INCONCLUSIVE HOLD or ARCHIVE PASS under the directive's
    precedence is the end-to-end rehearsal's job. Matching, admissions, quote labels,
    placebo pools and source support (PR 26's [Ibit_support]) live upstream; this module
    takes their outputs as plain numbers keyed by session date and Monday-start week.

    Where the specification leaves a convention open, this module computes every candidate
    it can and gates on the less favorable one, never the more favorable. Each such choice
    is listed in {!unresolved}. *)

(** {1 Frozen constants} *)

(** [moneymachine|85c5ab32|astra-p2-hl-ibit-bip|v1] (§11.1). *)
val parent_seed : string

(** 9,999 (§11.1). *)
val replications : int

(** 0.025 for [p_clock] and both structural p-values (§11.2, §11.4). *)
val placebo_alpha : float

(** 50 represented dates, 20 weeks, 25 slow-era dates for the structural contrast, and
    measured [N_eff >= 50] (§10.4). *)
val min_dates : int

val min_weeks : int
val min_slow_dates : int
val min_n_eff : float

(** 0.95, per cell (§5.8). *)
val min_coverage : float

(** A clock placebo whose matched pool is missing for more than 5% of tested events lacks
    support (§11.2). *)
val max_pool_unavailable : float

(** Open conventions, each as [(name, what this module does)]. *)
val unresolved : (string * string) list

(** {1 Calendar keys} *)

(** Monday-start week of a day (days since 1970-01-01, a Thursday). Week 0 starts Monday
    1970-01-05, so the id equals [Ibit_admit.week_of_date]; consecutive integers for
    consecutive weeks. Day and week ids are also the keys of the sign-flip draws. *)
val week_of_day : int -> int

(** {1 Student t} *)

(** CDF of Student's t with [df >= 1] degrees of freedom. *)
val t_cdf : df:int -> float -> float

(** Inverse of {!t_cdf} for [p] strictly inside (0, 1). *)
val t_quantile : df:int -> float -> float

(** {1 Gates} *)

type status =
  | Met
  | Not_met of string list
  | Unmeasurable of string list
  (** invalid input, empty denominators or missing support: machinery, not evidence *)

(** [Met] only if every status is [Met]; otherwise [Unmeasurable] if any is, else
    [Not_met], with every reason kept. *)
val all : status list -> status

val status_to_string : status -> string

(** {1 Clustered paired means (§10.2–§10.4)} *)

type era =
  | Fast
  | Slow

(** One complete paired observation in bp. [day] is the ET session date (days since
    1970-01-01). *)
type obs =
  { z : float
  ; day : int
  ; week : int
  ; era : era
  }

(** Why an inference could not be computed. *)
type failure =
  | Invalid_input of string (** empty, non-finite or inconsistent input *)
  | Too_few_clusters of string * int (** level and represented count, fewer than 2 *)
  | Degenerate_se of string (** zero or non-finite standard error: investigate *)
  | Rank_deficient of design (** structural contrast unidentified: HOLD *)

and design =
  { rows : int
  ; cols : int (** including the intercept *)
  ; rank : int
  ; scales : float array
    (** divisor of each column: 1 for the intercept, the sample standard deviation of the
        raw paired difference otherwise (1 if that is 0). Scaling never centers, so the
        intercept keeps its zero-difference meaning. *)
  ; singular_values : float array (** of the scaled design, descending *)
  ; condition : float (** largest over smallest singular value; [infinity] if singular *)
  ; rank_tol : float
  ; leverage : float array (** hat-matrix diagonal; sums to [rank] *)
  ; max_leverage : float
  ; intercept_weights : float array
    (** [a] with [beta_hat = a . D]: each pair's weight in the intercept. Sums to 1. *)
  ; max_abs_weight : float
  ; negative_weight_sum : float
    (** sum of the negative intercept weights (0 for a plain mean): extrapolation *)
  }

val failure_to_string : failure -> string

type cluster =
  { g : int (** represented clusters *)
  ; se : float
  ; lcb : float (** estimate minus [t_{0.975, g-1}] times [se] *)
  }

type mean_inference =
  { n : int
  ; mean : float
  ; sd : float (** divisor [n - 1] *)
  ; sd_pop : float (** divisor [n] *)
  ; by_day : cluster
  ; by_week : cluster
  ; se_star : float (** larger of the two standard errors *)
  ; lcb95 : float (** smaller of the two lower bounds *)
  ; n_eff : float (** [min n (sd_pop^2 / se_star^2)]: the less favorable divisor *)
  ; n_eff_sample_sd : float (** the same with [sd] *)
  ; mde_bps : float
    (** [2.80 sd / sqrt n_eff_sample_sd], i.e. [2.80 max(se_star, sd/sqrt n)] *)
  ; dates : int
  ; weeks : int
  ; slow_dates : int
  }

(** Frozen §10.2 estimator: [SE^2 = G/(G-1) sum_g U_g^2 / N^2] at day and week level. *)
val mean_inference : obs list -> (mean_inference, failure) result

(** Difference of two independent samples' means on the day clusters both represent (the
    wrong-sign buy-minus-sell contrast, §11.3). Observations on days only one side has are
    dropped and counted. Cluster contribution
    [U_g = sum_{a in g} (z - mean_a) / n_a - sum_{b in g} (z - mean_b) / n_b]. *)
type difference =
  { theta : float
  ; n_a : int
  ; n_b : int
  ; dropped_a : int
  ; dropped_b : int
  ; diff_day : cluster
  ; diff_week : cluster
  }

val difference_inference : a:obs list -> b:obs list -> (difference, failure) result

(** {1 Structural regression (§7.4)} *)

(** One S/R matched pair: [d = Y_S - Y_R] and the raw control differences [X_S - X_R]
    (any fixed length, possibly zero). *)
type pair =
  { d : float
  ; dx : float array
  ; pday : int
  ; pweek : int
  ; pera : era
  }

type regression =
  { beta : float
  ; gamma : float array (** in the raw units of [dx] *)
  ; design : design
  ; resid_sd : float (** divisor [rows - cols] *)
  ; reg_day : cluster
  ; reg_week : cluster (** CR1 sandwich: [G/(G-1) (N-1)/(N-K)] *)
  ; reg_lcb95 : float (** smaller of the two lower bounds *)
  }

(** Diagnostics of the structural design (intercept first) from the raw control differences
    alone, in pair order: the same factorization {!structural_regression} uses, with no
    outcome in its input, so it can be computed and frozen before any target join. A
    rank-deficient design is returned, not refused: {!design_gate} judges it. *)
val design_of : float array list -> (design, failure) result

(** OLS of [d] on an intercept and [dx] by Jacobi SVD of the column-scaled design. A design
    of numerical rank below its column count is [Rank_deficient]. *)
val structural_regression : pair list -> (regression, failure) result

(** {1 Deterministic draws (§11.1)} *)

(** Raw SHA-256 of [seed|placebo|replication|session|timestamp_ms]; sorting candidates by
    this key gives the frozen pseudo-random ranking for the clock placebo. *)
val rank_key : ?seed:string -> placebo:string -> rep:int -> session:int -> int -> string

(** Rademacher weight for one cluster in one replication: the low bit of the first byte of
    SHA-256 of [seed|placebo|replication|cluster], mapped to [+1] or [-1]. *)
val sign : ?seed:string -> placebo:string -> rep:int -> int -> float

(** [(1 + #{b : draw_b >= actual - tol}) / (B + 1)]; [tol] defaults to 0. A NaN draw counts
    as at least as extreme, and a NaN [actual] gives 1. *)
val plus_one_p : ?tol:float -> actual:float -> float array -> float

(** {1 Structural placebos (§11.4)} *)

type placebo =
  { stat : float (** observed statistic, computed in the same summation order as draws *)
  ; draws : float array
  ; p : float
  }

(** Calendar-week block sign flips of pair differences; statistic the pair mean. *)
val week_sign_flip : ?seed:string -> ?reps:int -> pair list -> (placebo, failure) result

(** Same statistic over all [2^G] week sign vectors: [#{w : T_w >= T} / 2^G], with the
    same rounding tie tolerance (see {!unresolved}). A cross-check for at most 20 weeks,
    not the frozen test. *)
val week_sign_flip_exact : pair list -> (float, failure) result

type wild =
  { week_coef : placebo (** clusters are weeks; statistic [beta_hat] *)
  ; day_coef : placebo (** clusters are days *)
  ; week_t : placebo (** studentized by the CR1 week standard error; diagnostic only *)
  ; p_wild : float (** larger of [week_coef.p] and [day_coef.p] *)
  }

(** Restricted-null ([beta = 0]) cluster wild sign bootstrap: fit [d] on the controls alone,
    then [d* = fitted_r + w_g * resid_r] and refit with the intercept. *)
val wild_bootstrap : ?seed:string -> ?reps:int -> pair list -> (wild, failure) result

(** The coefficient statistic over all [2^G] sign vectors at week or day level. *)
val wild_exact : level:[ `Week | `Day ] -> pair list -> (float, failure) result

(** {1 Gates} *)

(** [lcb95 > 0]. *)
val lcb_gate : string -> float -> status

(** Per primary endpoint: dates, weeks and measured [N_eff] floors, plus the slow-date
    floor when [structural]. A fixture of 76 events on 38 dates is [Unmeasurable]. *)
val support_gate : structural:bool -> string -> mean_inference -> status

(** Full rank, finite condition number. *)
val design_gate : design -> status

(** [p_clock <= 0.025] with exactly {!replications} draws and at most 5% of tested events
    lacking a matched pool. *)
val clock_gate : p:float -> draws:int -> tested:int -> pool_unavailable:int -> status

(** Both structural p-values at most 0.025, each from {!replications} draws. *)
val structural_gate : sign_flip:placebo -> wild:wild -> status

type coverage_cell =
  { arm : string
  ; comparison : string
  ; latency_ms : int
  ; cell_era : era
  ; eligible : int (** predeclared eligible pairs *)
  ; complete : int (** complete paired executions *)
  }

(** [complete / eligible >= 0.95] in every full cell and in every marginal over each of the
    four keys. An empty denominator is [Unmeasurable]. *)
val coverage_gate : coverage_cell list -> status

(** Mean after removing each calendar week in turn; the smallest, with its week. [None] with
    fewer than two weeks. *)
val best_week_removed : obs list -> (int * float) option

(** Slow-era mean positive and the mean positive after removing its best week (§11.5). *)
val concentration_gate : string -> obs list -> status

(** Holm step-down adjusted p-values, in input order: [(name, p, adjusted)]. The family
    level is the caller's; the specification does not fix it. A p-value that is NaN,
    infinite or outside [[0, 1]] is machinery failure: its adjusted value is [None]
    (unmeasurable). It still counts in the family size and ranks after every valid
    p-value, so valid hypotheses are adjusted as if it were 1, never more leniently. *)
val holm_checked : (string * float) list -> (string * float * float option) list

(** Names whose p-value [holm_checked] refuses, in input order. *)
val holm_invalid : (string * float) list -> string list

(** [holm_checked] with each refused p-value's adjusted value set to 1, so it is never
    rejected; use [holm_checked] or [holm_invalid] to see which were refused. *)
val holm : (string * float) list -> (string * float * float) list

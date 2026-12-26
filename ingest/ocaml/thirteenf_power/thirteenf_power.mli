(** How many independent observations a 13F window is worth, under competing definitions
    (wiki/research/thirteenf-effective-sample.md). Nothing here chooses one, and nothing reads a price.

    {b Setting.} [N] events have outcomes [x] with variance [s²] and correlation matrix [R]. The mean of [x] has
    variance [s² 1'R1 / N²], so the effective sample is [N² / 1'R1]. With shared shocks,
    [R = (1 - sum rho_g) I + sum rho_g K_g] for sources of dependence [g], and
    [N_eff = N / (1 + sum rho_g k_g)] with [k_g] the average number of other events an event shares [g] with. Run 3's
    planning formula is this with assumed [rho]. *)

(** {1 Sources of dependence} *)

(** One source: each event's exposure to its keys, squared exposures summing to one. The kernel [K_g] is the inner
    product of two events' exposures. *)
type source =
  { name : string
  ; rows : (int * float) array array (** per event: key, exposure *)
  ; keys : int
  }

(** One key per event: a day, a sector, a week. *)
val partition : string -> string array -> source

(** Several keys per event, equally exposed: voting families, common holders, neighbours in a graph of issuers. An
    event without keys shares nothing. Raises [Invalid_argument] on a repeated key within an event. *)
val membership : string -> string list array -> source

(** Exposures times each event's side, [1.] or [-1.]. A shock that lifts all prices helps a buy and hurts a sale, so
    for returns of two-sided trades this is the kernel that counts. *)
val signed : source -> float array -> source

(** [k_g]: [1'K_g1 / N - 1]. Negative when sides cancel. *)
val mean_others : source -> float

type concentration =
  { clusters : int
  ; largest_share : float
  ; effective_clusters : float
    (** [1 / sum p²] for cluster shares [p]: how many equal clusters would bunch as much *)
  }

(** For a {!partition}; other sources raise [Invalid_argument]. *)
val concentration : source -> concentration

(** {1 Planning: assumed correlations} *)

(** [N / (1 + sum rho k)], at most [N]. *)
val planned : (float * source) list -> int -> float

(** The limit of {!planned} as events are added in the same proportions: [1 / sum rho (k + 1) / N]. [infinity] when
    every weight is zero. *)
val ceiling : (float * source) list -> int -> float

(** Run 3's weights by source name: [issuer] 0.18, [day] 0.01, [sector_day] 0.04, [week] 0.003, [batch] 0.05. *)
val run3_weights : (string * float) list

(** {1 Measured: from the outcomes themselves} *)

(** Raw variance inflation from sums over clusters of demeaned outcomes. {!Thirteenf_harness.effective_sample} is
    [N] over this, capped at [N]. [None] for constant outcomes. *)
val inflation : source -> float array -> float option

(** Leave one cluster out: the variance of the mean from the [G] means without each cluster, over [s²/N]. Holds up
    better than {!inflation} when one cluster is large. [None] for a constant or a single cluster. *)
val jackknife_inflation : source -> float array -> float option

(** Correlations by least squares of [e_i e_j / s²] over all pairs on the kernels and a constant. The constant takes
    what every pair shares, which no window can show. *)
type fit

(** Work shared by every outcome vector on one layout; quadratic in the events. *)
val prepare : source list -> fit

(** One per source, [None] when a kernel is a combination of others or never shared. *)
val fitted_correlations : fit -> float array -> float option list

(** {!planned} with the fitted correlations. Negative ones count as they are: setting each to zero would find
    dependence in independent events. *)
val fitted : fit -> float array -> float option

(** The same with each correlation at least its assumed weight, or zero for a source without one. Measurement can
    only lower the count. *)
val fitted_or_planned : (float * source) list -> fit -> float array -> float option

(** {1 Tests of a zero mean, one-sided} *)

(** [mean √N_eff / s]. *)
val z : n_eff:float -> float array -> float

(** The jackknife t over one source of clusters, with one less than {!concentration.effective_clusters} degrees of
    freedom. The result is the one-sided p-value. *)
val jackknife_p : source -> float array -> float option

(** Flips the sign of whole clusters' sums. Exact when clusters are independent and symmetric about zero. [flips]
    draws, the observed one included. *)
val sign_flip_p : Random.State.t -> flips:int -> source -> float array -> float

(** {1 Distributions} *)

val normal_quantile : float -> float

(** [P(T <= t)] with [df > 0], not necessarily whole. *)
val student_cdf : df:float -> float -> float

(** [P(X <= x)] for chi-squared. *)
val chi2_cdf : df:float -> float -> float

val chi2_quantile : df:float -> float -> float

(** The effective sample that a measured inflation still allows with 95% confidence, if the clusters are
    independent and their sums normal: the inflation is multiplied by [df / chi2_0.05]. *)
val lower_bound : df:float -> n:int -> inflation:float -> float

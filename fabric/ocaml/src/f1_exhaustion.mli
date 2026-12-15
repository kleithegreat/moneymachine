(** Astra Run 1 Phase 2 F1 (sell-program exhaustion): offline 48-hour kill-test core.

    Implements the frozen specification in
    [audit/context/2026-12-15-astra-run1-phase2-f1.md]: the 20-line sector-residual
    baseline (section 1.6), the signed-flow, cadence and replenishment features
    (1.3), the three-regime impact-decay model and exhaustion score [p_hat_E]
    (1.4-1.5), the permanent-impact and confirmation ceilings (2.1-2.6), risk
    matching (3.3 B) and the eight 48-hour kill thresholds (3.2).

    Units: displacement [D] and every cost or P&L are basis points of one-leg
    capital [L]. Times are nanoseconds. Every price lookup goes through
    {!Alpaca_wire.Tape.prevailing} with the decision clock equal to the time being
    observed, so a quote received late never improves an earlier decision. *)

type pair =
  { stock : string
  ; hedge : string
  }
[@@deriving sexp_of, equal]

val cat_xli : pair
val jpm_xlf : pair

(** The frozen universe [[CAT/XLI; JPM/XLF]] (baseline line 01). *)
val universe : pair list

type config =
  { notional : float (** [L], USD per leg; 15,000 primary. *)
  ; hold_ns : int (** 600 s. *)
  ; delay_ns : int (** 1 s from decision to scheduled entry. *)
  ; lookback_ns : int (** 300 s, so [a = t0 - 300 s]. *)
  ; stabilize_ns : int (** 120 s, so [d = t0 + 120 s]. *)
  ; trigger_bp : float (** -40: trigger when the stock return is at most this. *)
  ; max_quote_age_ns : int (** 1 s. *)
  ; bin_ns : int (** 5 s. *)
  ; replenish_ns : int (** 1 s replenishment look-ahead. *)
  }
[@@deriving sexp_of]

val default_config : config

(** Whole minutes from 10:00 through 15:45 ET, given the 09:30 ET open. *)
val schedule : session_open_ns:int -> int list

(** {1 Point-in-time feed} *)

type feed

val feed_of_obs : Alpaca_wire.quote_obs list -> Alpaca_wire.trade_obs list -> feed

(** Prevailing quote of [symbol] at [at], as known at [at]. *)
val quote_at : config -> feed -> string -> int -> Alpaca_wire.quote_obs option

val mid_at : config -> feed -> string -> int -> float option

(** {1 Baseline (section 1.6)} *)

type outcome =
  | Entered
  | Unstable (** Line 18: [not (0 < D(d) <= D(t0))]. *)
  | Invalid_at_d (** Line 17: quotes invalid at [d]. *)
[@@deriving sexp_of, equal]

type episode =
  { pair : pair
  ; t0 : int
  ; a : int
  ; d : int
  ; entry_ns : int (** [u = d + delay]. *)
  ; exit_ns : int (** [v = u + hold]. *)
  ; n_s : int
  ; n_h : int
  ; mid_s_a : float
  ; mid_h_a : float
  ; d_t0 : float
  ; d_d : float option
  ; outcome : outcome
  }
[@@deriving sexp_of]

(** [displacement ep feed cfg t] is [D(t)], or [None] without valid quotes at [t]. *)
val displacement : config -> feed -> episode -> int -> float option

(** Lines 05-20, with a per-pair lock. Every triggered minute (line 10 passes)
    yields an episode; the pair is locked through [d + delay + hold] (line 16)
    whether or not it is then entered. *)
val baseline_scan : config -> feed -> pair list -> minutes:int list -> episode list

(** {1 Execution clock} *)

type execution =
  { d_u : float (** [D_* = D(u)]. *)
  ; d_v : float
  ; gross : float (** [G(u, v) = D(u) - D(v)]. *)
  ; spread_cost : float (** Exact quoted-touch [C_spread]. *)
  ; fixed_commission : float (** IBKR Pro Fixed, four executions. *)
  ; optimistic_net : float (** [Y = G - C_spread - C_fixed]. *)
  }
[@@deriving sexp_of]

(** IBKR Pro Fixed in bp of [notional]: the sum over executions of
    [min (0.005 V, max (1, 0.005 n))]. *)
val fixed_commission : notional:float -> (int * float) list -> float

(** [None] unless the touch is valid for both legs at [u] and [v]. *)
val execute : config -> feed -> episode -> execution option

(** {1 Features (section 1.3)} *)

type bin =
  { q : float (** Net signed sell volume over [vbar]. *)
  ; n_sells : int
  ; d_end : float (** [D] at the bin's end. *)
  ; delta_d : float
  ; replenish : bool option (** [R_j]; [None] when ineligible. *)
  }
[@@deriving sexp_of]

type features =
  { bins : bin array (** 84 bins over [[a, d)]. *)
  ; c_slow : float option
  ; delta_r : float option
  }
[@@deriving sexp_of]

(** Trades are signed by the midpoint rule against the quote known at their
    receipt; only trades received by [d] count. [vbar] is the stock's mean
    five-second classified volume over the preceding 20 sessions. [None] when [D]
    is unavailable at any bin end or [vbar <= 0]. *)
val features : config -> feed -> episode -> vbar:float -> features option

(** {1 Impact-decay model and exhaustion score (sections 1.4-1.5)} *)

type regime =
  | Active
  | Exhausted
  | Fundamental
[@@deriving sexp_of, equal]

type params =
  { half_life_s : float
  ; kappa : float (** Shared by [A] and [E]. *)
  ; kappa_f : float
  ; lambda_a : float
  ; lambda_e : float (** [lambda_F = 0]. *)
  ; sigma_a : float
  ; sigma_e : float
  ; sigma_f : float
  ; theta_a : float
  ; theta_e : float
  ; theta_f : float
  ; r_a : float
  ; r_e : float
  ; r_f : float
  }
[@@deriving sexp_of]

(** The structural restrictions: [lambda_A > lambda_E >= 0], [kappa, kappa_F >= 0],
    [theta_E < theta_A], [r_E > r_A], positive [sigma] and [theta], [r] in
    [(0, 1)], positive half-life. A violation means the frozen constrained model
    cannot produce distinct regime estimates. *)
val validate : params -> (unit, string list) result

(** [2 ** (-5 / h)]. *)
val rho : params -> float

(** [log_likelihood p bins regimes] is [l(H)] and the temporary-impact path
    [I_0 .. I_n] for one regime path. *)
val log_likelihood : params -> bin array -> regime array -> float * float array

(** Change points [tau] in [60 .. 78]. *)
val change_points : int list

type estimate =
  { log_lik_active : float
  ; log_lik_fundamental : float
  ; log_lik_exhausted : (int * float) list (** Per [tau]. *)
  ; p_exhausted : float (** [p_hat_E]. *)
  ; i_e_d : float (** [I_hat_E(d)]. *)
  ; g_e : float (** [G_hat_E = p_hat_E * I_hat_E(d) * (1 - rho ** 120)]. *)
  ; m_active_window : float option (** [M_hat(W_A)]. *)
  ; m_end_window : float option (** [M_hat(W_E)]. *)
  ; c_impact : float option
  }
[@@deriving sexp_of]

(** [M_hat] uses the posterior-weighted temporary path over all hypotheses
    (equal class priors, uniform [tau]); the spec leaves [I_hat] unspecified. *)
val estimate : params -> bin array -> estimate

(** [log ((L_A + L_F + L_E) / 3)], with [L_E] averaged over [tau]. *)
val mixture_log_likelihood : params -> bin array -> float

val half_life_grid : float list

(** The grid half-life maximizing the summed mixture likelihood over training
    events, other parameters held at their frozen values. Fitting the remaining
    parameters is out of scope here. *)
val select_half_life : params -> bin array list -> float

(** {1 Challenger (section 1.6)} *)

type diagnostics =
  { c_slow : float option
  ; delta_r : float option
  ; c_impact : float option
  ; p_exhausted : float
  ; i_e_d : float
  ; g_e : float
  }
[@@deriving sexp_of]

val diagnostics : features -> estimate -> diagnostics

(** [p_hat_E >= 0.80], [0 <= C_impact < 1], [C_slow < 1], [Delta R > 0],
    [I_hat_E(d) > 0], all defined. *)
val challenger_selects : diagnostics -> bool

(** {1 Ceilings (section 2)} *)

(** [f = 1 - 2 ** (-horizon / h)]. *)
val recovery_fraction : half_life_s:float -> horizon_s:float -> float

(** [pi_max = 1 - (C + A) / (f D_star)]. *)
val pi_max : cost:float -> adverse:float -> f:float -> d_star:float -> float

(** [3.41 sigma / sqrt n_eff]. *)
val mde : sigma:float -> n_eff:float -> float

(** [ceil ((3.41 sigma / mu) ** 2)]; [None] unless [mu > 0]. *)
val n_required : sigma:float -> mu:float -> int option

val pi_max_confirm
  :  cost:float
  -> adverse:float
  -> f:float
  -> d_star:float
  -> sigma:float
  -> days:float
  -> r_eff:float
  -> float

(** [1e4 * 99 * months / (L * trades)]. *)
val data_cost_bp : notional:float -> months:float -> trades:int -> float

(** {1 Risk matching (section 3.3 B)} *)

type scored =
  { y : float
  ; risk_scale : float (** [v_e]. *)
  ; selected : bool (** [J_e]. *)
  }

type risk_match =
  { n_c : int
  ; k : float
  ; mu_plus : float option
  ; mu_delta : float option
  }
[@@deriving sexp_of]

val risk_match : scored list -> risk_match

(** Number of clusters after merging overlapping closed intervals. *)
val distinct_clusters : (int * int) list -> int

(** {1 48-hour kill gate (section 3.2)} *)

type evidence =
  | Verified
  | Unverified
[@@deriving sexp_of, equal]

type gate_episode =
  { episode : episode
  ; execution : execution option
  ; diagnostics : diagnostics option
  ; risk_scale : float
  ; borrow : evidence (** Verified short availability of the hedge. *)
  }

type thresholds =
  { min_baseline : int (** 6 *)
  ; min_challenger : int (** 3 *)
  ; min_rejected : int (** 2 *)
  ; min_complete : float (** 0.95 *)
  }

val default_thresholds : thresholds

type test =
  { name : string
  ; passed : bool
  ; detail : string
  }
[@@deriving sexp_of]

type verdict =
  { tests : test list (** The eight thresholds, in spec order. *)
  ; killed : bool
  }
[@@deriving sexp_of]

(** Missing evidence never counts as verification: [execution_capacity] and every
    [borrow] default to failing unless [Verified]. *)
val kill_gate
  :  ?thresholds:thresholds
  -> params:params
  -> execution_capacity:evidence
  -> gate_episode list
  -> verdict

(** Scan, execute, extract features and score in one pass. [vbar] and
    [risk_scale] are per-pair inputs computed from prior sessions. *)
val run_gate
  :  ?thresholds:thresholds
  -> config
  -> params:params
  -> feed
  -> minutes:int list
  -> vbar:(pair -> float)
  -> risk_scale:(episode -> float)
  -> borrow:(episode -> evidence)
  -> execution_capacity:evidence
  -> gate_episode list * verdict

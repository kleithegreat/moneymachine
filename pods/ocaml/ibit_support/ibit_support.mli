(** Historical IBIT association experiment (H-1, desktop registration 2026-12-16): the
    source-only support and slow-era measurement gates, applied before any target join.

    Inherits Phase 2 §3.3, §7.5 and §10.4 (audit/context/2026-12-15-astra-p2-hl-ibit-bip.md)
    with H-1's overrides: at least 100 S admissions on 70 dates; 70% with both baselines;
    50% with R; 75 S/R pairs on 50 dates including 25 slow dates; and at least 50 dates
    and 20 Monday-start weeks for each primary endpoint, counted on that endpoint's own
    events. Slow era: at least 50% of accepted triggers get a timely fresh check and at
    least 25% of admitted events satisfy J; an empty denominator is a HOLD.

    Every comparison is exact integer arithmetic. Matching itself, coverage exclusions and
    design-matrix diagnostics happen upstream; this module counts what it is given.
    Synthetic-only: a [Support_adequate] here is not evidence of any edge. *)

(** {1 Calendar} *)

type era =
  | Fast (** UTC dates 2026-04-03 to 2026-06-15 *)
  | Slow (** UTC dates 2026-06-16 to 2026-10-31 *)

(** Era of a UTC date (days since epoch), [None] outside the archival interval. *)
val era_of_date : int -> era option

(** Monday-start week index of a date: equal for dates in the same Monday-Sunday week. *)
val week_of_date : int -> int

(** {1 Strict source-quality indicator J} *)

(** Times in UTC ms for one admitted event: [u] trigger known time, [d] confirmation known
    time, [e_b0] and [e_b1] exchange times of the prior and confirming books, and the known
    times of distinct valid books other than [b0] and [b1]. *)
type check_times =
  { u : int
  ; d : int
  ; e_b0 : int
  ; e_b1 : int
  ; intermediate_known : int list
  }

(** [e_b1 >= u + 10 s], [e_b1 - e_b0 >= 70 s], and some intermediate known strictly inside
    [(u, d)]. A check known at [u + 10 s] aged 6 s is fresh but fails J. *)
val strict_j : check_times -> bool

(** {1 Gates} *)

(** One admitted S event after coverage exclusions. [date] is its session's UTC date. *)
type event =
  { eid : int
  ; date : int
  ; b0 : bool (** matched to a B0 control *)
  ; b1 : bool (** matched to a B1 control *)
  ; r : bool (** matched to a replenished control *)
  }

type endpoint =
  | Net_s (** net S return: every admitted event *)
  | Baselines (** S-B0 and S-B1: events matched to both (common support) *)
  | Replenished (** S-R mean and adjusted regression: events matched to R *)

val endpoint_name : endpoint -> string

type endpoint_support =
  { endpoint : endpoint
  ; n : int
  ; dates : int
  ; weeks : int
  ; slow_dates : int
  }

(** Slow-era counts. [accepted_triggers] are slow-era triggers passing flow and ratio;
    [timely_fresh] of them got a confirmation check within the window and age limit,
    whatever its depletion or alignment. *)
type measurement =
  { accepted_triggers : int
  ; timely_fresh : int
  ; admitted : int
  ; admitted_j : int
  }

type hold =
  | Invalid_event of int (** duplicate [eid], or a date outside both eras *)
  | Invalid_measurement (** negative counts or numerator above denominator *)
  | Few_admissions of int
  | Few_admission_dates of int
  | Baseline_share of
      { both : int
      ; admitted : int
      }
  | Replenished_share of
      { matched : int
      ; admitted : int
      }
  | Few_pairs of int
  | Few_pair_dates of int
  | Few_slow_pair_dates of int
  | Few_endpoint_dates of endpoint * int
  | Few_endpoint_weeks of endpoint * int
  | Empty_slow_triggers
  | Slow_timely_share of
      { timely : int
      ; triggers : int
      }
  | Empty_slow_admissions
  | Slow_j_share of
      { j : int
      ; admitted : int
      }

val hold_name : hold -> string

type verdict =
  | Support_adequate (** every gate met; says nothing about returns *)
  | Hold of hold list (** HOLD: insufficient identification or measurement *)

type report =
  { endpoints : endpoint_support list
  ; verdict : verdict
  }

val assess : measurement -> event list -> report

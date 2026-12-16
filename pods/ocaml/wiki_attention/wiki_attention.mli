(** Density falsifier for the Wikimedia retail-attention reserve (Astra Run 3, rank 6;
    overnight directive 22E).

    Run 3 kills the candidate if a replay of July–September 2025 hourly pageview files,
    with ownership mappings frozen at June 2025, yields fewer than 2,100 independent
    episodes; the common protocol also needs a planning N_eff of at least 450 after
    measured clustering (audit/context/2026-12-15-astra-run3-nonkalshi.md). This module
    answers only that density question. It does not measure the second gate (a 10%
    relative improvement in predicting parent-page anomalies), so its best outcome is
    {!Density_pass}, never a pass of the candidate.

    An episode is a product-page spike that, using only what was knowable at its decision:
    - maps through a frozen, dated product-to-parent link (and frozen redirects) to exactly
      one parent issuer;
    - is decided at the hour file's receipt time, inside a regular-session entry window;
    - is not preceded by a parent-page spike already visible at that decision;
    - is the first such decision for its parent in that session.

    Missing files are never filled. An evaluation that a missing file makes undecidable is
    counted as unevaluable and widens an explicit upper bound instead. Synthetic-only: no
    result here is evidence about Wikimedia data or any market. *)

(** {1 Calendar} *)

(** Days since 1970-01-01 of a proleptic Gregorian date. *)
val day_of_ymd : int -> int -> int -> int

(** [(year, month, day)] of a day number. *)
val ymd_of_day : int -> int * int * int

(** UTC offset of America/New_York at a UTC instant, in ms (−4 h or −5 h), by the US rules
    in force since 2007. Earlier years are out of scope. *)
val et_offset_ms : int -> int

(** [(et_day, et_minute_of_day)] of a UTC instant. *)
val et_of_utc : int -> int * int

(** Monday-start week index of a day number. *)
val week_of_day : int -> int

(** {1 Inputs} All instants are UTC ms. *)

type page =
  { project : string (** dump domain code, e.g. ["en"] or ["de.m"] *)
  ; title : string
  }

(** One dated version of a product-page-to-parent link. For each [(page, parent)] the
    latest version known at the freeze applies; a later version that ends the link
    supersedes it only from its own [known_ms]. *)
type link =
  { page : page
  ; parent : string
  ; valid_from_ms : int
  ; valid_to_ms : int option (** exclusive *)
  ; known_ms : int
  }

(** One dated version of a redirect: [target = None] removes it. Latest known at the freeze
    applies. *)
type redirect =
  { source : page
  ; target : page option
  ; redirect_known_ms : int
  }

type parent =
  { issuer : string
  ; parent_page : page
  ; sector : string
  }

(** One hourly file: its hour start and when it was received. *)
type file =
  { hour_ms : int
  ; available_ms : int
  }

(** One pageview row. A page absent from a received file had zero views that hour. *)
type row =
  { row_hour_ms : int
  ; row_page : page
  ; views : int
  }

(** Spike rule, applied identically to product and parent pages: hour [h] spikes when
    [views h >= min_views] and
    [views h * ratio_den * baseline_weeks >= ratio_num * (sum of views at h - 168 k, k = 1..baseline_weeks)].
    Every baseline file must have been received; otherwise the hour is unevaluable. The
    caller supplies every value: this module selects no threshold. *)
type rule =
  { min_views : int
  ; ratio_num : int
  ; ratio_den : int
  ; baseline_weeks : int
  }

(** Coefficients of Run 3's planning formula
    [N_eff = N / (1 + w_i k_i + w_d k_d + w_s k_s + w_f k_f + w_b k_b)], where each [k] is
    the mean number of other episodes sharing issuer, session day, sector-day, Monday-start
    week and source file. *)
type weights =
  { w_issuer : float
  ; w_day : float
  ; w_sector_day : float
  ; w_week : float
  ; w_batch : float
  }

type config =
  { freeze_ms : int (** mapping knowledge cut; must not follow [window_start_ms] *)
  ; window_start_ms : int (** spike hours in [[window_start_ms, window_end_ms)] *)
  ; window_end_ms : int
  ; sessions : int list (** ET day numbers that are regular trading sessions *)
  ; entry_open_min : int (** ET minute of day; entries in [[open, last)] *)
  ; entry_last_min : int
  ; defer : bool
    (** [false]: a decision received outside the entry window is dropped. [true]: it
        moves to the next entry open, and parent files received by then count as visible.
        Run 3 does not say which; the caller must choose and report it. *)
  ; rule : rule
  ; parent_lookback_hours : int
    (** parent hours from [h - lookback + 1] up to the decision are checked *)
  ; weights : weights
  ; min_episodes : int
  ; min_neff : float
  }

(** Run 3's planning weights, quoted: 0.18, 0.01, 0.04, 0.003, 0.05. [UNVERIFIED] there. *)
val run3_weights : weights

(** Run 3's density kill floor for this candidate: 2,100 episodes per window. *)
val run3_min_episodes : int

(** The common-protocol planning floor: N_eff of 450. *)
val run3_min_neff : float

(** Run 3's entry window, 10:00 to 15:45 ET, in minutes. *)
val run3_entry : int * int

(** {1 Result} *)

type episode =
  { e_parent : string
  ; e_session : int
  ; e_spike_hour_ms : int
  ; e_decision_ms : int
  ; e_page : page
  ; e_sector : string
  }

type counts =
  { spikes : int (** evaluations that met [min_views] and the ratio rule *)
  ; outside_window : int
  ; no_session : int (** deferral found no later session before the protected window *)
  ; unmapped : int (** no frozen link valid at the decision *)
  ; ambiguous : int (** frozen links to two or more parents *)
  ; product_is_parent : int
  ; visible_parent : int
  ; unevaluable : int
  ; candidates : int (** passed every filter, before one-per-parent-session *)
  }

type verdict =
  | Refused of string list (** machinery HOLD: the inputs cannot be judged *)
  | Kill of string list (** the density gate fails even at the upper bound *)
  | Inconclusive of string list (** missing files could change the decision *)
  | Density_pass (** feasibility only; the prediction gate is not measured *)

type report =
  { counts : counts
  ; episodes : episode list (** certain episodes, by decision time *)
  ; upper_bound : int (** certain episodes plus at most one per undecidable evaluation *)
  ; k : float * float * float * float * float (** issuer, day, sector-day, week, batch *)
  ; neff : float (** on certain episodes *)
  ; stale_in_hindsight : int
    (** certain episodes whose link, by versions learned after the freeze, had already
        ended at the decision; a diagnostic for ownership precision that never changes
        the verdict *)
  ; verdict : verdict
  }

(** Planning N_eff of an episode list under the given weights. *)
val neff : weights -> episode list -> float * (float * float * float * float * float)

val run
  :  config
  -> parents:parent list
  -> links:link list
  -> redirects:redirect list
  -> files:file list
  -> rows:row list
  -> report

val verdict_to_string : verdict -> string

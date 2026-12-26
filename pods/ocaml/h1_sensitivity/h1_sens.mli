(** How far a frozen H-1 study's statistics rest on what its registered tests assume
    (Wave 26F). Every function reads outcomes already judged and returns numbers. None
    returns a verdict, and nothing here is read by {!Ibit_judge}.

    A {e tipping point} is the smallest departure from an assumption at which the registered
    lower bound (or the mean) reaches zero. Whether that departure is plausible is for a
    reader; no threshold is set here. *)

module I := Ibit_infer

(** One registered endpoint: its complete outcomes, and the session of every eligible pair
    whose outcome is missing. *)
type study =
  { obs : I.obs list
  ; missing : int list
  }

type registered =
  { n : int
  ; mean : float
  ; sd : float
  ; lcb : float
  ; ucb : float (** the mirror image of [lcb], for a result at or below zero *)
  ; n_eff : float
  ; weeks : int
  }

val registered : I.obs list -> (registered, string) result

(** What has to reach zero. *)
type target =
  | Mean
  | Bound

(** {1 Weeks that resemble the week before} *)

(** Variance of a sum of [weeks] equally variable week totals with correlation [rho^k]
    between weeks [k] apart, relative to independent weeks. *)
val inflation : weeks:int -> float -> float

type weeks =
  { lag1 : float (** correlation of adjacent calendar weeks' summed deviations *)
  ; lag1_se : float (** about [1/sqrt pairs]: how little this many weeks can show *)
  ; rho_tip : float option
    (** the week-to-week correlation of week totals that brings the bound to zero; [None]
        when it is not above zero to begin with, or survives 0.95 *)
  ; blocks : (int * float) list
    (** lower bound with [k] successive weeks as one cluster, for [k = 2, 4] *)
  ; grouped : float option
    (** lower bound from the means of seven successive stretches of weeks, [t] with six
        degrees of freedom: needs only the stretches to be nearly independent *)
  }

val weeks : I.obs list -> (weeks, string) result

(** {1 Outcomes that are missing, or were never seen} *)

(** [tip t obs days]: the common outcome, in bp, that one more event on each of [days]
    must have to bring the target to zero. For a mean or bound above zero it is the highest
    such outcome below the mean, and for a mean at or below zero ([Mean] only) the outcome
    that would lift it. [None] when [days] is empty or the bound is already at or below
    zero. *)
val tip : target -> I.obs list -> int list -> float option

(** Share of the outcomes at or below a value. *)
val rank : I.obs list -> float -> float

type missing =
  { m : int
  ; tip_mean : float option
  ; tip_bound : float option
  ; tip_bound_rank : float option
  ; if_least : float option
    (** bound with every missing outcome equal to the worst seen *)
  ; if_mirrored : float option
    (** bound with the missing outcomes set to the best [m] seen, reflected about the
        median: what a symmetric distribution would hold had its worst [m] been lost *)
  }

val missing : study -> missing

(** [if_least] or [if_mirrored] alone, without the search for a tipping point. *)
val imputed : [ `Worst_seen | `Mirrored ] -> study -> float option

(** {1 Tails} *)

type tails =
  { skew : float
  ; johnson_day : float (** Johnson's skew-adjusted [t] of session totals against zero *)
  ; johnson_week : float
  ; johnson_above : bool (** whether both exceed their 97.5% critical value *)
  ; drop_best : int option
    (** fewest best outcomes to remove for the bound to reach zero, at most a tenth *)
  ; one_more : float option (** {!tip} of the bound for one more event *)
  ; rare_loss : float option
    (** the loss that, striking 3 in [n] events and so unseen in one study in twenty, takes
        the true mean to zero *)
  }

(** [johnson_day], [johnson_week] and [johnson_above] alone. *)
val johnson : I.obs list -> float * float * bool

val tails : I.obs list -> (tails, string) result

(** {1 Pairs that carry the regression} *)

type leverage =
  { beta : float
  ; lcb : float (** registered *)
  ; jackknife : float option
    (** bound from refits without each week and each session, the lower; [None] if a refit
        fails *)
  ; week_range : (float * float) option
    (** smallest and largest [beta] without one week *)
  ; effective_weeks : float
    (** one over the summed squared week shares of the intercept's squared weights *)
  ; top_week : float (** the largest such share *)
  ; drop_pairs : int option
    (** fewest pairs, highest leverage first, to remove for the registered regression bound
        to reach zero, at most a tenth *)
  }

(** [days = false] refits without weeks only, for simulations. *)
val leverage : ?days:bool -> I.pair list -> (leverage, string) result

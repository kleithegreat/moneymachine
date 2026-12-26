(** Payoff against cost and against noise, for one hypothesis at a time.

    An event pays [fill x gross + (1 - fill) x returned - cost] bp, where [gross] is the event's own
    ceiling, or [capture x Y x s x sqrt (Q / V)] when it has none. The cost falls
    on the whole position: shares a tender returns were still bought and sold.
    Each event's noise is [s sqrt hold]. *)

type ending =
  | Good
  | Bad

type dependence =
  | Independent
  | Planning
  | Adverse
  | One_a_day

(** Which end of each range a case uses. Volatility is tried at both ends, since
    it raises a flow's payoff and everyone's noise: [Good] keeps the better
    answer and [Bad] the worse. *)
type case =
  { payoff : ending
  ; capture : ending (** capture and Y *)
  ; sigma : ending
  ; fill : ending
    (** the better or the worse end of the fill range, given what the unfilled part
        earns. A tender's acceptance and its later price are linked, and the event
        file does not carry the link, so only the ends are safe. *)
  ; returned : ending (** what the unfilled part earns *)
  ; cost : ending
  ; access : ending (** [Good] admits unknown executability and timing *)
  ; cut : ending
    (** [Good] keeps the most detectable set of best-paying events, a choice made
        with hindsight. [Bad] keeps every event. *)
  ; dependence : dependence
  }

(** everything favourable, events independent *)
val best : case

(** everything favourable, Run 3's dependence *)
val likely_best : case

(** Everything favourable, but each calendar day is one observation. This needs
    no weights. *)
val by_day : case

val worst : case

type outcome =
  { offered : int (** events with a usable date and route *)
  ; undated : int (** left out: no event date or no hold *)
  ; unbounded : int (** left out: nothing limits what they could pay *)
  ; used : int
  ; n_eff : float
  ; mean : float (** bp net of cost *)
  ; mde : float (** smallest net mean detectable with 90% power *)
  ; power : float
  ; sigma_used : float
  ; top : float (** best single event, bp net *)
  }

(** 3.41: 90% power, one-sided 5% across three candidates. *)
val multiplier : float

(** Net mean over the smallest detectable one: 1 is 90% power. Unlike power it
    never saturates, so it is what cases are compared by. Zero when no event
    is used, since trading nothing earns nothing. *)
val strength : outcome -> float

(** Events that were, or may have been, public before entry and tradable. *)
val usable : Fz_profile.t -> Fz_event.t list -> Fz_event.t list

val run : Fz_profile.t -> case -> Fz_event.t list -> outcome

(** Independent observations needed if every event paid like the best one.
    [None] when no dated event pays. *)
val least_needed : Fz_profile.t -> Fz_event.t list -> float option

(** Power as each assumption alone moves to its bad end, from [likely_best]. Fill and
    what the unfilled part earns also move together: one can hide the other. *)
val one_at_a_time : Fz_profile.t -> Fz_event.t list -> (string * outcome) list

val normal_cdf : float -> float

(** Studies drawn from {!H1_worlds} sessions: each estimator's mean, clustered lower bound,
    size and power (Wave 26E). The bound is {!Ibit_infer}'s registered form (the lower of
    the day- and week-clustered one, [t] with one degree fewer than clusters), in floats so
    that thousands of studies stay cheap; a test compares the two. *)

open H1_worlds

(** A session's contribution: its paired differences. *)
type paired = session -> float list

type estimator =
  | Paired of paired
  | Pooled of (session -> side)
  (** S's mean minus, stratum by stratum (block and volatility bin), the mean pay of every
      candidate, weighted by S's count. Each candidate counts once and nothing is chosen by
      closeness, so no candidate's weight depends on its own pay except through its
      stratum's total count *)

val diff : leg -> float

type bound =
  { n : int (** S events used *)
  ; mean : float
  ; lcb : float
  ; se : float (** the larger clustered standard error *)
  }

(** [bound e l] over [(day, session)]. [None] with fewer than two weeks or events. *)
val bound : ?edge:float -> estimator -> (int * session) list -> bound option

(** Mean and standard error over independent sessions, S-event weighted. *)
val overall : estimator -> session array -> bound option

type rate =
  { positive : float (** percent of studies whose bound clears zero *)
  ; events : float (** mean S events used per study *)
  }

(** [reps] studies of 75 sessions on alternate weekdays over 30 weeks, drawn with
    replacement; [edge] bp is added to every S. *)
val rate : ?edge:float -> reps:int -> estimator -> session array -> rate

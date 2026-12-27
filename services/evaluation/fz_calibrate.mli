(** Simulated outcomes on the key layout of a set of events, to see what a wrong
    belief about dependence does to a one-sided test. Outcomes are Gaussian with
    a known variance, so this checks the counting, not real return noise. *)

type cell =
  { truth : string
  ; belief : string
  ; false_positive : float (** share passing with no effect; 1.67% is intended *)
  ; power : float
    (** share passing when the true mean is the smallest effect the belief
        calls detectable; 90% is intended *)
  }

(** Sample variance of the simulated mean over the formula's variance. *)
val variance_ratio
  :  seed:int
  -> draws:int
  -> Fz_depend.weights
  -> Fz_event.t list
  -> float

val table : seed:int -> draws:int -> Fz_event.t list -> cell list
val render : cell list -> string

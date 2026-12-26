(** Comparisons of share ratios without rounding. *)

type ratio =
  { num : int (** nonnegative *)
  ; den : int (** positive *)
  }

val to_float : ratio -> float
val compare_ratio : ratio -> ratio -> int

(** [compare_scaled_mean r ~tenths (a, b)] orders [r] against [tenths/10] times the mean of [a] and [b]. *)
val compare_scaled_mean : ratio -> tenths:int -> ratio * ratio -> int

(** Scale-aware strict comparisons for F3 arithmetic.

    A raw float [>] can certify an exact tie: AAPL +40 bp against COIN -170 bp
    at $100M AUM and $1B ADV is a tie in exact arithmetic (gap = radius =
    .005), yet [F3_reset.rank_survives] returns true on a rounding residue of
    about 9e-19 (f3_input_test.ml, PR 22's f3_stress_test.ml).

    Each {!t} carries a float and an absolute bound on its distance from the
    exact real value of the same expression over the exact decimal inputs. The
    bound grows with the magnitude of every operand and result, so it is
    scale-aware: no fixed epsilon and no research threshold. A comparison
    passes only when the gap exceeds its own bound; a gap within the bound is a
    tie and fails.

    The bound is a running (a posteriori) error analysis under IEEE 754 double
    round-to-nearest: |fl(x op y) - (x op y)| <= u |fl(x op y)| + eta, with
    u = [epsilon_float] / 2 and eta the smallest subnormal (for underflow).
    Every bound computation is itself rounded, so each new bound is inflated by
    a factor 1 + 8 [epsilon_float]. A non-finite value or bound never compares
    as [Positive]. *)

type t = private
  { value : float
    (** the float result, bit-identical to plain float code
                    performing the same operations in the same order *)
  ; err : float (** absolute error bound, >= 0 *)
  }

(** A value that is exact in binary (for example a leverage of 2 or -1). *)
val exact : float -> t

(** A value converted from decimal (a return, an AUM, an ADV, a constant such
    as 0.01): err = u |x|. Use this unless the value is known to be exact. *)
val input : float -> t

(** A value with a bound computed elsewhere. Raises [Invalid_argument] for a
    negative or NaN [err]. *)
val with_error : value:float -> err:float -> t

val add : t -> t -> t
val sub : t -> t -> t
val mul : t -> t -> t

(** [|value| - err > 0]: the exact value cannot be zero. {!div} accepts a
    divisor exactly when this holds, so validating with it first means the
    division never raises. *)
val away_from_zero : t -> bool

(** Raises [Invalid_argument] unless [away_from_zero] holds for the divisor. *)
val div : t -> t -> t

val neg : t -> t

(** Left fold of {!add} from an exact 0., the order of
    [List.fold_left ( +. ) 0.]. *)
val sum : t list -> t

(** Sum whose result does not depend on the order of [xs]: the value is the
    exact sum of the values rounded once to nearest (Shewchuk's algorithm), and
    the bound is the correctly rounded sum of the bounds plus that one rounding,
    inflated like every other bound. Use it for rows whose order carries no
    meaning, such as a fund's swap amounts. On intermediate overflow the value
    is NaN and the bound infinite, so {!sign} gives [Within_guard]. *)
val sum_exact : t list -> t

(** Arithmetic mean: [div (sum xs) (exact n)], for example of daily dollar
    volumes read with {!input}. Raises [Invalid_argument] on an empty list. *)
val mean : t list -> t

type sign =
  | Positive (** value > err: the exact value is positive *)
  | Within_guard (** |value| <= err: zero cannot be excluded, a tie *)
  | Negative (** value < -err: the exact value is negative *)

val sign : t -> sign

(** [sign x = Positive]. *)
val strictly_positive : t -> bool

(** [greater a b] is [strictly_positive (sub a b)]: a > b holds for the exact
    values, not only for the floats. Ties and near-ties within the bound are
    false. *)
val greater : t -> t -> bool

val sign_code : sign -> string

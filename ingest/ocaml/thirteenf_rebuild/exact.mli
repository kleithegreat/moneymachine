(** Share counts of any size and precision, and comparisons of their ratios, without rounding. *)

(** A nonnegative decimal. *)
type quantity

val whole : int -> quantity

(** Digits, with an optional point and more digits, read whole: [12.34567] is 1234567/100000. [None] for anything
    else, a sign included. *)
val quantity_of_string : string -> quantity option

(** Without trailing zeros after the point. *)
val quantity_to_string : quantity -> string

val quantity_to_float : quantity -> float
val add_quantity : quantity -> quantity -> quantity
val is_zero : quantity -> bool

type ratio

(** Raises [Invalid_argument] when the second is zero. *)
val ratio : quantity -> quantity -> ratio

val to_float : ratio -> float
val mean : ratio -> ratio -> ratio
val compare_ratio : ratio -> ratio -> int

(** [n/d] in digits. *)
val ratio_to_string : ratio -> string

val ratio_of_string : string -> ratio option
val equal_ratio : ratio -> ratio -> bool

(** [compare_scaled r ~tenths m] orders [r] against [tenths/10] times [m]. *)
val compare_scaled : ratio -> tenths:int -> ratio -> int

(** Calendar dates as days since 1970-01-01. *)

type t = int

val of_ymd : int -> int -> int -> t

(** [YYYY-MM-DD]. *)
val to_string : t -> string

(** [YYYY-MM-DD], or [DD-MON-YYYY] as the SEC sets write it. *)
val of_string : string -> t option

(** [None] unless the date is a quarter end. *)
val previous_quarter_end : t -> t option

(** First and last filing date of the two archives a window reads: each set covers three filing months, starting
    with the last month of a quarter. *)
val archive_window : prior:t -> period:t -> t * t

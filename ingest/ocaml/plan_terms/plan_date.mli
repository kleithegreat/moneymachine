(** Civil dates as days since 1970-01-01, and the protected window. *)

type t = int

val make : int -> int -> int -> t option

(** [YYYY-MM-DD]. *)
val of_string : string -> t option

val to_string : t -> string
val add : t -> int -> t

(** 2026-11-01. No input may carry this date or a later one. *)
val protected_from : t

(** Seconds since 1970 of [YYYY-MM-DDTHH:MM:SSZ]. *)
val instant_of_string : string -> int option

val instant_to_string : int -> string
val day_of_instant : int -> t

(** 2026-11-01 begins first in UTC+14, so instants stop there. *)
val protected_instant : int

(** Whether the New York Stock Exchange opened, from its rules since 2016 and the two days of mourning
    (2018-12-05 and 2025-01-09). Early closes count as open. *)
val session : t -> bool

(** The first session on or after a date. *)
val session_from : t -> t

(** Weekdays that aren't holidays. Good Friday counts, since banks open. *)
val business : t -> bool

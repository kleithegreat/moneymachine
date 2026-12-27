(** Eastern-time clocks for EDGAR filings, as ISO strings so that they compare as text.

    An instant is "YYYY-MM-DDTHH:MM:SS" in New York time. A date is "YYYY-MM-DD". *)

(** First instant no part of this program may read: the start of the forward window. *)
val protected_from : string

(** Days since 1970-01-01, or [None] when the text is not a real calendar date. *)
val day : string -> int option

val of_day : int -> string
val is_weekday : string -> bool

(** [add_days d n]; [d] must be a real date. *)
val add_days : string -> int -> string

(** [days_between a b] is [b - a]; both must be real dates. *)
val days_between : string -> string -> int

(** Weekdays after [a] up to and including [b]. Exchange holidays are not removed. *)
val weekdays_between : string -> string -> int

(** First weekday after the date. *)
val next_weekday : string -> string

(** "YYYYMMDD" or "YYYY-MM-DD" to a date. *)
val parse_date : string -> string option

(** "YYYYMMDDHHMMSS", as EDGAR's acceptance stamp, to an instant. *)
val parse_stamp : string -> string option

(** The date part of an instant. *)
val date_of : string -> string

(** New York instant to "...Z", with the daylight-saving rule in force since 2007. *)
val to_utc : string -> string

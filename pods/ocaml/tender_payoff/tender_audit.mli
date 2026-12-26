(** Checks a table of tender events against what the contract makes possible.

    It reads the [events.tsv] that [mmtender count] writes, by column name, with a reader of its
    own. A row that fails was misread, or the filing is odd. Either way a person should look. *)

type event =
  { id : string
  ; group : string
  ; launched : string
  ; expiry : string option (** date *)
  ; price : float option (** share of NAV *)
  ; size : float option (** share of outstanding stock *)
  ; size_shares : float option
  ; tendered : float option
  ; accepted : float option
  ; rate : float option
  ; cancelled : bool
  }

exception Refused of string

val read : string -> event list

(** Days since January 1, 1970, a Thursday, of a real ISO date. *)
val serial : string -> int

(** Weekdays after the first date up to and including the second. Holidays are not removed. *)
val business_days : string -> string -> int

(** What is wrong with an event, in fixed words. Empty when nothing is. *)
val problems : event -> string list

(** Highest price over NAV at which the offer pays its costs, if everyone tenders and at the
    acceptance the fund reported. [None] when the terms are not known. Uses the assumptions of
    {!Payoff.scenarios}' base and no market data. *)
val entry_limits : event -> (float * float option) option

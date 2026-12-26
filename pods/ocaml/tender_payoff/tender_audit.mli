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

(** Twelve significant digits and never an exponent, so other programs can read it and a small value
    doesn't print as 0. *)
val decimal : float -> string

val read : string -> event list

(** Days since January 1, 1970, a Thursday, of a real ISO date. *)
val serial : string -> int

(** Weekdays after the first date up to and including the second. Holidays are not removed. *)
val business_days : string -> string -> int

(** What is wrong with an event, in fixed words. Empty when nothing is. *)
val problems : event -> string list

(** With hindsight: the highest price over NAV at which the offer would have paid its costs at the
    acceptance the fund reported. [None] when it was cancelled or a term is not known. Never an entry
    rule. Limits use the assumptions of {!Payoff.scenarios}' base and no market data. *)
val hindsight_limit : event -> float option

(** What stood when the design would have bought, from [mmtender]'s [entry.tsv]. *)
type entry =
  { event : string
  ; listed : bool
  ; date : string
  ; tender_price : float option
  ; sought : float option (** share of outstanding stock *)
  ; gone : bool (** already cancelled *)
  ; priority : string (** none, not_stated or odd_lots_first_quantity_unknown *)
  }

val read_entries : string -> entry list

(** Highest price over NAV that pays the costs if the offer is completed, everyone tenders and all
    holders are treated alike. [None] when it is already cancelled or a term is not known.
    [senior] is a share of the outstanding stock bought first. *)
val floor_limit : ?senior:float -> entry -> float option

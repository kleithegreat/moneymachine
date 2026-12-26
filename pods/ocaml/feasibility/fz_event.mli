(** One economic event per line, as every Wave 27 worker writes them. The format
    is documented in [wiki/systems/feasibility.md]. Prices, returns and measured
    volatility have no column. *)

(** A range. [None] is an unknown end, never zero. *)
type range =
  { low : float option
  ; high : float option
  }

type hypothesis =
  | H24B (** preferred siblings *)
  | H24C (** closed-end fund tenders *)
  | H24D (** dividend plans *)
  | H24F (** ETF creation pressure *)
  | H24H (** forced ETF rebalancing *)

type tri =
  | Yes
  | No
  | Unknown

(** Days count from 1970-01-01. A bare date is usable from the next day. *)
type known =
  | Date of int
  | Instant of int (** seconds from 1970-01-01T00:00:00Z *)
  | Unknown_time

type t =
  { id : string
  ; hypothesis : hypothesis
  ; issuer : string option
  ; family : string option
  ; sector : string option
  ; batch : string option
  ; known : known
  ; entry : int
  ; event : int
  ; hold : int
  ; size : range (** forced trade over one normal day's volume, a fraction *)
  ; ceiling : range (** bp, for payoffs that are not price impact *)
  ; fill : range
  ; cost : range (** bp, round trip, all legs *)
  ; executable : tri
  ; synthetic : bool
  }

exception Refused of string

val all : hypothesis list
val name : hypothesis -> string
val hypothesis_of_name : string -> hypothesis option
val header : string

(** Parses a whole file. Raises {!Refused} with the line number for anything the
    format does not allow, including a date in the protected window
    2026-11-01 to 2027-01-30. *)
val parse : file:string -> string -> t list

(** Joins several files. Raises {!Refused} on a repeated id, or when one
    hypothesis has both synthetic and real rows. *)
val combine : t list list -> t list

val to_line : t -> string
val day_of_string : string -> int option
val string_of_day : int -> string
val protected : int -> bool

(** Was it public before the entry session? A time must fall before 13:30 UTC on
    the entry date, the earlier of the two UTC openings of the US session. *)
val known_in_time : t -> tri

(** Is [event] on a weekday before [entry], or more weekdays after it than [hold]? Exchange
    holidays are not known here, so one inside a hold can raise a false flag. *)
val outside_hold : t -> bool

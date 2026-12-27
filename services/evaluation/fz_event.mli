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

(** Days count from 1970-01-01. *)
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
  ; event : int option (** [None] when the source does not say *)
  ; hold : int option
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

(** Events that the writer left out of its file, counted by reason. The file then
    covers less than it should. *)
type exclusion =
  { family : hypothesis
  ; reason : string (** lowercase letters and underscores *)
  ; count : int (** at least 1 *)
  }

type file =
  { events : t list
  ; excluded : exclusion list
  }

(** Reads a whole file. Raises {!Refused} with the line number for anything the
    format does not allow, including a date in the protected window
    2026-11-01 to 2027-01-30. *)
val read : file:string -> string -> file

(** Joins several files as {!combine} does, and adds up their exclusions. *)
val join : file list -> file

(** {!read} for a file with no exclusions. Refuses one that has any, so that they
    cannot be dropped unseen. *)
val parse : file:string -> string -> t list

(** Joins several files. Raises {!Refused} on a repeated id, or when one
    hypothesis has both synthetic and real rows. *)
val combine : t list list -> t list

val to_line : t -> string
val day_of_string : string -> int option
val string_of_day : int -> string
val protected : int -> bool

(** The shortest plain decimal that reads back as the same number. *)
val show_decimal : float -> string

(** When a design enters on its entry date, in minutes of New York time. The two
    differ when its memo sets no time. *)
type clock =
  { earliest : int
  ; latest : int
  }

(** Was it public before the entry? [Yes] and [No] only when they hold for every
    entry time the clock allows. A bare date equal to the entry date is
    [Unknown]: nobody knows at what hour. *)
val known_in_time : clock -> t -> tri

(** Both the event date and the hold are known. Without them a row has no day to
    share a shock with and no noise, so it is counted and never priced. *)
val dated : t -> bool

(** Is [event] on a weekday before [entry], or more weekdays after it than [hold]?
    False when either is unknown. Exchange holidays are not known here, so one
    inside a hold can raise a false flag. *)
val outside_hold : t -> bool

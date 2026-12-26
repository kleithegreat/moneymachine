(** Terms stated in a tender document, each with the clause it was read from.

    Values are canonical strings so that two statements can be compared. A field is [Conflict] when
    the documents state it two ways, and [Absent] when no known wording was found. Nothing is
    guessed. *)

type field =
  | Security (** common, preferred, debt, options, warrants, units *)
  | Listing (** listed:EXCHANGE or not_listed, for the common shares *)
  | Fund (** closed_end, bdc or interval *)
  | Expiry
  (** YYYY-MM-DD, with THH:MM when stated, New York time. From an amendment, only a stated
        extension. *)
  | Price (** nav:FRACTION, usd:AMOUNT, dutch or nav_less_fee *)
  | Nav_reference (** expiry_day, day_after_expiry or date:YYYY-MM-DD *)
  | Size_percent (** percent of outstanding shares sought *)
  | Size_shares
  | Size_usd
  | Minimum (** none, shares:N or percent:N *)
  | Conditions (** yes *)
  | Odd_lots (** yes or no *)
  | Proration_rule
  (** pro_rata or none: what an original says it will do if too many shares are tendered. Not the
        share finally taken, which is {!Accept_rate}. *)
  | Adviser
  | Tendered (** shares *)
  | Accepted (** shares *)
  | Accept_rate (** fraction of tendered shares taken *)
  | Result_stage (** preliminary or final *)
  | Cancelled (** yes *)
  | Expired (** yes: the document says that the offer has ended *)
  | Restated_expiry (** an expiration an amendment states without saying that it moved *)
  | Original_filed (** date the amended statement was first filed *)

val fields : field list
val name : field -> string

type cite =
  { doc_type : string
  ; offset : int (** in the normalized text *)
  ; clause : string (** at most 240 characters *)
  }

type reading =
  | Found of string * cite
  | Absent
  | Conflict of string list

(** How to read the document. Results, cancellations and extensions are read from amendments only:
    an original that mentions them describes an earlier offer or a reserved right. *)
type mode =
  | Original
  | Amendment

(** Twelve significant digits and never an exponent, so other programs can read it and a small
    value doesn't print as 0. *)
val decimal : float -> string

(** 98. is "0.98". *)
val fraction_of_percent : float -> string

(** [(doc_type, normalized text)] documents. *)
val read : mode -> (string * string) list -> (field * reading) list

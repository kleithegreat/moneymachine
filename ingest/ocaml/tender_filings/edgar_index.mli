(** Streaming reader for EDGAR master indexes: quarterly [master.idx] and daily
    [master.YYYYMMDD.idx], plain or gzipped. One line is in memory at a time.

    The index names every filing by date and form, whether or not the filer still exists, so
    dissolved and delisted funds stay in it. *)

type row =
  { cik : string (** ten digits *)
  ; company : string
  ; form : string (** upper case, "SCHEDULE TO-I" folded to "SC TO-I" *)
  ; filed : string
  ; accession : string
  }

(** What a form says about its filer, for forms the program uses. *)
type kind =
  | Tender_original (** SC TO-I *)
  | Tender_amendment (** SC TO-I/A *)
  | Pre_commencement (** SC TO-C *)
  | Interval_notice (** N-23C3A, B or C *)
  | Fund_report (** N-CSR, N-CSRS, N-SAR, N-CEN, N-PORT, N-Q, N-2 *)
  | Operating_report (** 10-K or 10-Q; business development companies file these too *)
  | Bdc_election (** N-54A *)
  | Bdc_withdrawal (** N-54C *)
  | Exchange_registration (** 8-A12B, for any class of security *)
  | Exchange_removal (** 25 or 25-NSE, for any class of security *)
  | Deregistration (** N-8F and the orders that follow it *)

val kind : string -> kind option

(** Upper case, with the newer "SCHEDULE TO-" spelling folded to "SC TO-". *)
val canonical_form : string -> string

exception Refused of string

type stats =
  { rows : int
  ; malformed : int
  ; malformed_tender : string option list
    (** one for each malformed line that mentions an issuer tender form: the date on it, if
            any field holds one *)
  }

(** Calls the function on every well-formed row.
    @raise Refused when the header is missing or any row is dated in the protected window. The
    message never repeats the row. *)
val scan : string -> (row -> unit) -> stats

(** Dates that carry rows, for the coverage check. *)
module Coverage : sig
  type t

  val create : unit -> t
  val add : t -> string -> unit

  (** Runs of three or more weekdays in the interval with no row at all, as (first, last). An
      exchange holiday next to a weekend is shorter than that. *)
  val gaps : t -> from:string -> until:string -> (string * string) list
end

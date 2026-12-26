(** Reads [submissions.tsv] and [holdings.tsv] as [mm13fextract] writes them, for one quarter and the one before.
    Shares no code with the other 13F programs. *)

exception Refused of string

type filing =
  { accession : string
  ; cik : string (** zero-padded to ten digits *)
  ; filed : Day.t
  ; period : Day.t
  ; form : string (** [13F-HR] or [13F-HR/A]; nothing else is kept *)
  ; cover_amendment : string (** ISAMENDMENT as written *)
  ; cover_report : string (** REPORTTYPE as written *)
  }

(** What a holdings row satisfies, one bit each, so that every textual option is decided from one read. *)
module Flag : sig
  (** the row has every column and a whole or decimal number of shares *)
  val readable : int

  val positive : int
  val sh : int
  val sh_fold : int
  val no_option : int
  val sole : int
  val sole_fold : int
  val no_other : int
  val zero_other : int
  val cusip : int
  val com : int
  val com_fold : int
  val well_formed : int
end

val contains : sub:string -> string -> bool

type names

val intern : names -> string -> int
val name : names -> int -> string

type 'k column = (int, 'k, Bigarray.c_layout) Bigarray.Array1.t

type rows =
  { mutable shares : Bigarray.int_elt column (** in units of 1/[scale] share *)
  ; mutable cusips : Bigarray.int_elt column (** as written, interned in [cusip_names] *)
  ; mutable titles : Bigarray.int_elt column
  ; mutable flags : Bigarray.int16_unsigned_elt column
  ; mutable used : int
  }

type t =
  { period : Day.t
  ; prior : Day.t
  ; filings : filing list
  ; rows : rows
  ; scale : int
    (** the least power of ten that makes every share count whole: 1 unless one has decimals *)
  ; spans : (string, int * int) Hashtbl.t
    (** accession to its first row and the row after its last *)
  ; cusip_names : names
  ; submissions_read : int
  ; submissions_unreadable : int (** skipped: a missing column or date *)
  ; submissions_conflicting : int
    (** a second, different line of an accession; the first is used *)
  ; holdings_read : int
  }

(** Raises {!Refused} for a period from 2025-12-31 on (reserved for the 2026 validation), any date from 2026-11-01
    on, a [VALUE] column, unsorted holdings, a quarter with no report, or a share count that has too many digits to be
    held exactly beside the others. *)
val load : data:string -> period:Day.t -> t

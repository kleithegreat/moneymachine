(** Synthetic archives in the assumed layout. Every value-bearing column holds {!poison}, so a test can prove none is
    copied. Nothing here resembles a real fund or security. *)

val poison : string

type report =
  { accession : string
  ; form : string (** [NPORT-P] or [NPORT-P/A] *)
  ; filed : string
  ; report_date : string
  ; series : string (** may be [""] *)
  ; cik : string
  ; final : bool
  ; holdings : row list
  }

and row =
  { cusip : string
  ; isin : string (** [""]: no IDENTIFIERS row *)
  ; balance : string
  ; unit_ : string
  ; category : string
  ; payoff : string
  }

(** A long common-stock position. *)
val stock : string -> string -> row

(** Writes the members of one archive into a new directory. [HOLDING_ID] counts from [first_id] (1 when absent). *)
val write : ?first_id:int -> dir:string -> report Seq.t -> unit

(** Packs a directory of members as a ZIP. *)
val pack : dir:string -> zip:string -> unit

(** The [n]-th calendar quarter end from 2019-12-31 ([n] = 0). *)
val quarter_end : int -> string

(** Every fund reports [holdings] positions for quarter [n]. One in 50 funds also amends, and one in 200 closes each
    quarter. *)
val random_quarter : n:int -> funds:int -> holdings:int -> report Seq.t

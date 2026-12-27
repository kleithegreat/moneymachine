(** One small invented market per option value, in the extract's format, whose counts are worked out by hand.
    Three managers trade one security, X; the option decides whether the first of them votes. *)

type row =
  { title : string
  ; cusip : string
  ; shares : string
  ; share_type : string
  ; option : string
  ; discretion : string
  ; other : string
  }

type report =
  { cik : string
  ; accession : string
  ; filed : string
  ; period : string
  ; form : string
  ; cover : string
  ; cover_report : string
  ; rows : row list
  }

(** Events, decided, adjusted correct, raw correct, raw ties. *)
type counts = int * int * int * int * int

type example =
  { change : (string * string) option (** [None] for the base market *)
  ; convention : string
  ; story : string
  ; world : report list
  ; reference : counts
  ; changed : counts
  ; stage : string (** the first stage the change shows in *)
  }

val period : string
val all : example list
val name : example -> string

(** Writes [submissions.tsv] and [holdings.tsv] in [dir]. *)
val write : string -> report list -> unit

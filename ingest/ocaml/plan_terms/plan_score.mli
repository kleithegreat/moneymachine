(** Extractor against labels, with wrong answers and abstentions kept apart. *)

type tally =
  { right : int
  ; wrong : int (** both answer, and differently *)
  ; invented : int (** an answer where the reader found none *)
  ; missed : int (** no answer where the reader found one *)
  ; quiet : int (** neither answers *)
  }

type miss =
  { doc_id : string
  ; field : string
  ; kind : string
  ; label : string
  ; got : string
  }

val zero : tally

(** Whether a value answers the question, rather than abstaining or taking a default. *)
val answers : string -> string -> bool

val add : tally -> field:string -> label:string -> got:string -> tally * string

(** Rows are [(doc_id, field) -> value]. Missing rows take the guide's defaults. *)
val run
  :  docs:string list
  -> labels:(string * string, string) Hashtbl.t
  -> got:(string * string, string) Hashtbl.t
  -> (string * tally) list * miss list

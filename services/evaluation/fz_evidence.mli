(** A measurement made outside this program, offered as grounds for rejecting a
    hypothesis. *)

type kind =
  | Count (** a price-blind count set against a minimum *)
  | Mean (** a net mean in bp set against the smallest effect worth having *)

type t =
  { hypothesis : Fz_event.hypothesis
  ; claim : string
  ; kind : kind
  ; registration : string (** what froze the gate: a commit or a file's SHA-256 *)
  ; registered : int option
  ; measured : int option
  ; data_through : int option (** last date of any observation used *)
  ; source_sha256 : string option
  ; value : float
  ; error : float (** standard error; 0 for a count *)
  ; unresolved : float (** units that could not be classified, for a count *)
  ; gate : float
  ; synthetic : bool
  }

val header : string

(** Raises {!Fz_event.Refused} for a malformed row, or one that used data from
    the protected window. *)
val parse : file:string -> string -> t list

(** Evidence that can reject. The only way to make one is {!admit}. *)
type rejection = private t

(** [Ok] only when the row is marked real, its gate was frozen on an earlier date
    than the measurement, its source is hashed, and the measurement excludes the
    gate even with every unresolved unit counted in the hypothesis's favour, or
    with 2.13 standard errors added to the mean. [events] are the rows this
    program was given for the hypothesis: one synthetic row is enough to refuse.
    The program cannot check who wrote a row or whether its label is honest. *)
val admit : events:Fz_event.t list -> t -> (rejection, string) result

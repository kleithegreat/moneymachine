(** Terms of a dividend reinvestment plan, each tied to the clause that states it.

    Rules, not a model: a sentence either matches a named pattern or it doesn't. A sentence that names
    a share source without matching one is kept as unread, and an unread sentence that disagrees with
    the answer turns the answer into an abstention. Field names and values are those of the reading
    guide in wiki/research/dividend-plan-audit.md. *)

type field =
  { name : string
  ; value : string
  ; why : string (** the rule that fired, or the reason for abstaining *)
  ; evidence : Plan_text.span list (** in [Plan_text.text]; empty only for a default *)
  }

(** Raised by one with every change to what the reader answers. A score belongs to one version. *)
val version : int

(** Every field of the guide in its order. Defaults are included, except the three sides when there
    is no switching rule. *)
val run : Plan_text.t -> field list

val names : string list

(** The guide's default for a field, if it has one. *)
val default : string -> string option

val is_abstention : string -> bool

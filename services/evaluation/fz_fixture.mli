(** Invented event files. Every key, date and number is made up; dates fall in
    2019 to 2025. Deterministic. *)

(** [(name, events)]: one file per hypothesis, each built to show one trap. *)
val all : (string * Fz_event.t list) list

(** A range with no known end. *)
val unknown : Fz_event.range

val get : string -> Fz_event.t list

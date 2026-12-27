(** Writes a program's output files together, and never over a file that is already there. *)

(** Names the path in the way. Nothing of the caller's was touched. *)
exception Refused of string

(** [check paths], before any work: raises {!Refused} when an output or its [.partial] exists in any form (a dangling
    link included), when a directory is missing, or when two outputs, or an output and another's [.partial], are one
    file. Paths are compared after resolving their directories. *)
val check : string list -> unit

(** [publish files]: {!check}s again, writes each text to [<path>.partial], which it creates itself, and then links
    each into place, which fails if the name was taken meanwhile. On any failure it removes only files it created and
    raises {!Refused}. A run killed part-way can leave a [.partial], which the next run refuses to touch. *)
val publish : (string * string) list -> unit

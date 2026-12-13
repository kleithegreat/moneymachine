(** Pure-OCaml LaTeX math to MathML Core converter for offline rendering. *)

(** [to_mathml ~display tex] converts a LaTeX math expression [tex] into a
    self-contained [<math>...</math>] (or [<math display="block">...</math>])
    MathML Core fragment. All emitted text, identifiers, and operators are
    HTML-escaped so arbitrary input cannot inject markup. *)
val to_mathml : display:bool -> string -> string

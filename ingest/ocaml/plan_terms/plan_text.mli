(** Plain sentences of a filing, each one traceable to the bytes it came from.

    HTML tags, entities, line wraps and typographic punctuation are folded away. Every byte of the
    folded text keeps the range of raw bytes behind it, so a quoted clause can be found again in the
    original file. See wiki/systems/dividend-plans.md. *)

exception Refused of string

type span =
  { start : int
  ; stop : int (** exclusive *)
  }

type sentence =
  { at : span (** in [text] *)
  ; para : int
  ; heading : bool (** a short paragraph with no sentence ending *)
  }

type t =
  { raw : string
  ; html : bool
  ; text : string (** folded, original case *)
  ; low : string (** [text] in lower case, same length *)
  ; from_ : int array (** first raw byte behind each byte of [text] *)
  ; upto : int array (** raw byte after the last one behind it *)
  ; sentences : sentence array
  }

(** Files over this size are refused unread. *)
val max_bytes : int

val of_string : string -> t
val sub : t -> span -> string

(** The raw byte range behind a span of [text]. *)
val raw_span : t -> span -> span

(** The folded text behind a range of raw bytes, for comparing a stored quote with the file. *)
val text_at : t -> span -> string

(** Drops line breaks and runs of blanks. *)
val squeeze : string -> string

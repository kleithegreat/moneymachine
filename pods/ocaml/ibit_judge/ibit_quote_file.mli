(** One session's quote events on disk: [DIR/YYYY-MM-DD.jsonl], one {!Ibit_quotes.event}
    per line in feed order.

    {v
{"seq":1,"event_ms":1780000000000,"avail_ms":null,"kind":"quote","bid":"43.12","ask":"43.13","bid_size":500,"ask_size":null,"executable":true}
{"seq":2,"event_ms":...,"avail_ms":...,"kind":"withdrawal"}      (also "halt", "resume")
{"seq":3,"event_ms":...,"avail_ms":...,"kind":"correction","target":1,"replacement":null}
    v}

    Prices are decimal strings, never JSON numbers. A correction's [replacement] is [null]
    (cancelled) or an object with the five quote fields. Every field is required, and
    [null] says the provider gave none: nothing is defaulted. Unknown or repeated fields
    are refused. *)

val file_name : int -> string

(** Canonical line, without its newline. *)
val to_line : Ibit_quotes.event -> string

val of_line : string -> (Ibit_quotes.event, string) result

type day =
  { events : Ibit_quotes.event list
  ; sha256 : string (** of the exact bytes *)
  }

(** Every line of one file's bytes; the first bad line is the error. *)
val of_bytes : string -> (day, string) result

(** The same day built in memory: [sha256] is that of its canonical file. *)
val of_events : Ibit_quotes.event list -> day

(** One session's quote events on disk: [DIR/YYYY-MM-DD.jsonl], one {!Ibit_quotes.event}
    per line in feed order.

    {v
{"seq":1,"event_ms":1780000000001,"event_ns":1780000000000000500,"avail_ms":null,"kind":"quote","bid":"43.12","ask":"43.13","bid_size":500,"ask_size":null,"executable":true}
{"seq":2,"event_ms":...,"event_ns":...,"avail_ms":...,"kind":"withdrawal"}      (also "halt", "resume")
{"seq":3,"event_ms":...,"event_ns":...,"avail_ms":...,"kind":"correction","target":1,"replacement":null}
    v}

    [event_ns] is the exact time and [event_ms] the same rounded up, which every line must
    satisfy: the 2 s age limit is applied to the exact one.

    Prices are decimal strings, never JSON numbers. A correction's [replacement] is [null]
    (cancelled) or an object with the five quote fields. Every field is required, and
    [null] says the provider gave none: nothing is defaulted. Unknown or repeated fields
    are refused. *)

val file_name : int -> string

(** Canonical line, without its newline. *)
val to_line : event_ns:int -> Ibit_quotes.event -> string

(** The event and its exact time. *)
val of_line : string -> (Ibit_quotes.event * int, string) result

type day =
  { events : Ibit_quotes.event list
  ; event_ns : int list (** exact times, one per event *)
  ; sha256 : string (** of the exact bytes *)
  }

(** Exact time by [seq], for {!Ibit_quotes.exact_age}. *)
val time_ns : day -> int -> int

(** Every line of one file's bytes; the first bad line is the error. *)
val of_bytes : string -> (day, string) result

(** Synthetic events on whole milliseconds. [sha256] defaults to that of their canonical
    file. *)
val of_events : ?sha256:string -> Ibit_quotes.event list -> day

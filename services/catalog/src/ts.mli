(** UTC instants as integer microseconds since the Unix epoch.

    This mirrors [fabric.catalog.ensure_utc] and [datetime.isoformat] for the
    subset of ISO-8601 that the Python catalog accepts in practice. Naive
    timestamps are read as UTC, as in Python. Anything outside the subset is
    rejected rather than guessed. *)

type t = int [@@deriving sexp, compare, equal]

(** Accepts [YYYY-MM-DD], optionally followed by [T] or a space and
    [HH[:MM[:SS[.f+]]]], optionally followed by [Z] or a [+HH[:MM]] /
    [-HH[:MM]] / [+HHMM] offset. Fractions beyond six digits are truncated,
    as [datetime.fromisoformat] does. *)
val of_iso : string -> (t, string) result

val of_iso_exn : string -> t

(** [datetime.isoformat()] of the aware UTC datetime: [2026-01-05T13:30:00+00:00],
    with [.ffffff] only when the microsecond is nonzero. *)
val to_iso : t -> string

val of_civil
  :  year:int
  -> month:int
  -> day:int
  -> hour:int
  -> minute:int
  -> second:int
  -> micro:int
  -> t

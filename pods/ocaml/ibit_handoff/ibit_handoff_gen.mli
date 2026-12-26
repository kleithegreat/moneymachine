(** Synthetic hour files for the handoff's restart, equality and scale checks. Every value
    is invented; the line shapes and field widths follow the documented formats. Each hour
    is a function of its date, hour and the seed, so an archive of any length can be made
    one hour at a time. *)

type t =
  { seed : int
  ; btc_trades : int (** per hour from 13:00 to 21:00 UTC, each with both legs *)
  ; quiet_trades : int (** the same for the other hours *)
  ; other_trades : int (** per hour, spread over other coins *)
  ; per_block : int (** most trades in one block *)
  ; book_ms : int (** book spacing *)
  ; episodes : int
    (** planted bursts per day in the US session, one an hour from 14:00 UTC, thin asks
        before them and depleted or refilled asks after *)
  }

(** Dense enough that every second of a session has a fresh price, so that grids and
    matching have work to do, and nearly empty outside it. *)
val small : t

(** The archive's average hour: 78,036,923 BTC and 175,378,214 other trades over 5,088
    hours, and the slow era's book spacing of 5.4 seconds. *)
val average : t

val text : t -> Ibit_source.hour -> string

(** Every hour of [days] UTC dates from [first]. *)
val hours : first:int -> days:int -> Ibit_source.hour list

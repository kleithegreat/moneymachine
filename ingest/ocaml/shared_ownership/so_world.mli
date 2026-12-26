(** An invented ETF market in the N-PORT layout, with its true ownership known.
    Synthetic only. *)

type spec =
  { families : int
  ; funds_per_family : int (** narrow ones *)
  ; stocks : int
  ; concentrated : int
    (** stocks of which one family's narrow funds hold [stake] together *)
  ; stake : float
  ; seed : int
  }

val small : spec

(** 1,000 narrow and 100 broad funds over 4,000 stocks, for measurements. *)
val large : spec

(** Writes [ledger/] and [refs/] under a new directory, from three quarterly
    archives. Report dates run from 2023-12-31 to 2024-06-30. *)
val write : dir:string -> spec -> unit

(** Issuers with at least this share of their stock in one family's narrow funds,
    straight from the plan. *)
val truth : spec -> float -> int

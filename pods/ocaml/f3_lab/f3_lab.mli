(** Runs of the F3 selectors over {!F3_market} worlds and the tables made from
    them. Everything is synthetic: a table says what the registered rules do
    under a stated process, never what the market does. *)

(** One cell: a world family, a decision configuration and how many worlds. *)
type cell =
  { label : string
  ; market : F3_market.params (** [seed] is replaced by 1 .. [seeds] *)
  ; config : F3_observe.config
  }

type size =
  { seeds : int
  ; sessions : int (** per world, including the ADV warm-up *)
  }

(** Paired synthetic P&L of a cell, in basis points of one leg. *)
type economics =
  { mean_structural : float
  ; mean_difference : float (** over every decided session *)
  ; sd_when_different : float
  ; z_difference : float (** mean / (sd / sqrt sessions), sessions independent *)
  }

type result =
  { cell : cell
  ; summary : F3_diagnostics.summary
  ; economics : economics
  }

(** Contract used unless a table varies it: opposing signs, two pairs,
    substitute, always trade, $20,000 a leg, no participation limit. *)
val base_contract : F3_select.contract

val base_config : F3_observe.config

(** Exposure errors every summary reports. *)
val exposure_errors : float list

(** Cost per pair used for {!economics}: the registration's 12 bp scenario. *)
val cost_bp : float

(** Run one cell; the same cell and size always give the same result. *)
val run : size -> cell -> result

(** Run cells on up to [jobs] domains, results in the order given. *)
val run_all : jobs:int -> size -> cell list -> result list

type table =
  { title : string
  ; note : string
  ; cells : cell list
  }

(** The market tables: flow source and size, contract conventions, share of the
    proxy that is real, input failures, planted price impact, and what it
    takes for a book to survive the 1% box. *)
val tables : table list

(** Closed-form tables from {!F3_power}; no simulation. *)
val power_report : unit -> string list

val render : table -> result list -> string list
val result_to_json : result -> Yojson.Safe.t

(** Full text of one session of one world, for reading a decision by hand. *)
val session_report : seed:int -> index:int -> (string list, string) Stdlib.result

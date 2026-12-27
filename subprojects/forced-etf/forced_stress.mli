(** Known synthetic trades through the whole path: archives, ledger, measurement, count. *)

type loaded =
  { ledger : Nport_ledger.t
  ; rules : Forced_rules.t
  ; funds : Nport_refs.funds
  ; securities : Nport_refs.securities
  ; shares_out : Nport_refs.shares_out
  ; flows : Forced_measure.flows
  }

(** Writes a market under [dir] and ingests it. *)
val build : dir:string -> Forced_sim.spec -> loaded * Forced_sim.truth list

(** The clock used for synthetic runs: the end of 2026-06-30. *)
val clock : int

val measure : loaded -> Forced_measure.report

(** One side of the true trades, purchases or sales, of at least 2% of a position. *)
type side =
  { true_trades : int
  ; found : int (** measured with the right sign *)
  ; size_ratio : float (** median of measured over true size, among those found *)
  }

type accuracy =
  { sales : side
  ; purchases : side
  ; spurious : int
    (** measured trades with no true trade of at least 1% in that direction *)
  }

val accuracy : Forced_sim.truth list -> Forced_measure.report -> accuracy

(** Named scenarios, each one change from {!Forced_sim.base}, with what it shows. *)
val scenarios : (string * string * Forced_sim.spec) list

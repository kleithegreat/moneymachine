(** Events in the format of the shared power diagnostic (27H, version 1): one economic event a line, [?] for unknown.

    Two files that must not be mixed. {!prospects} holds what a decision could have known. {!measured} holds what was
    read afterwards: its [known_at] is the publication of the later report, so it is after [entry_date], and any reader
    that checks clocks will find none of it usable. *)

val header : string

type context =
  { funds : Nport_refs.funds
  ; securities : Nport_refs.securities
  ; shares_out : Nport_refs.shares_out
  ; actions : Nport_refs.actions
  ; synthetic : bool
  ; lead : int
  }

(** Run 3's unverified range for event liquidity, 19 to 35 bp. *)
val cost_bp : float * float

(** One line per issuer and trade date, funds added. The size range covers the assumed or past share of the position
    and the whole turnover range. The direction is not known. *)
val prospects
  :  context
  -> Forced_power.assumptions
  -> Forced_decision.candidate list
  -> string list

val measured
  :  context
  -> Forced_power.assumptions
  -> at:int
  -> Forced_measure.report
  -> string list

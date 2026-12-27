(** What could be known before a scheduled trade.

    Everything here is computed at a decision clock, from announcements and reports public by then. It never takes a
    {!Forced_measure.difference}: only {!evidence}, which {!admit} makes and refuses when the measurement's clock is
    later than the decision. *)

type lookahead =
  { decided_at : int
  ; known_from : int
  }

(** A past measurement that was public in time. *)
type evidence

val admit : at:int -> Forced_measure.difference -> (evidence, lookahead) result

(** The difference inside, for reporting. *)
val seen : evidence -> Forced_measure.difference

(** Shares of a position assumed to trade when a fund has no admitted history: 0 to 20%. 20% is the Wave 24 memo's
    assumption. Direction is not known without weights, which need prices. *)
val assumed_share : float * float

type candidate = private
  { event : string
  ; series : string
  ; security : string
  ; decided_at : int
  ; trade_date : string
  ; sessions : int
  ; held : int (** millionths of a share in the newest public report *)
  ; report_date : string
  ; age_days : int (** of that report at the decision *)
  ; share_low : float (** share of the position that may trade, at least and at most *)
  ; share_high : float
  ; from_history : bool
  ; known_at : int
    (** when the notice and the report were both public; never after [decided_at] *)
  }

type skipped =
  { event : string
  ; series : string
  ; why : string
  }

(** The day itself, or the Friday before. No holiday calendar: a date that falls on a market holiday is wrong. *)
val weekday : string -> string

(** The weekday [lead] weekdays before a trade date, [lead >= 1]: the first session the design would hold. *)
val entry_date : lead:int -> string -> string

(** Eastern midnight at the start of the entry date. *)
val decision_clock : lead:int -> string -> int

(** Dates, decision clocks and then-current notices. A later cancellation cannot erase a decision. *)
val schedule
  :  Forced_rules.t
  -> lead:int
  -> from:string
  -> until:string
  -> (string * int * Forced_rules.notice list) list

(** One candidate per holding for every rebalance in force at its own decision clock, with trade dates in
    [[from, until]]. The share range is the 10th to 90th percentile of the fund's admitted past changes when it has at
    least 20, otherwise {!assumed_share}.

    Notices announced later, reports published later and later amendments cannot appear: each clock makes its own
    pass over the ledger. *)
val candidates
  :  ?history:evidence list
  -> Nport_ledger.t
  -> rules:Forced_rules.t
  -> actions:Nport_refs.actions
  -> fund_events:Nport_refs.fund_events
  -> lead:int
  -> from:string
  -> until:string
  -> candidate list * skipped list

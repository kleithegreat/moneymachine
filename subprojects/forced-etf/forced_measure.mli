(** What funds did, read afterwards from pairs of holdings reports.

    For two consecutive reports of one fund around one announced rebalance, each holding's share ratio is divided by
    the fund's median ratio. The median stands for money coming in or out; what remains is counted as the rebalance.

    {b These are never signals.} The result is known only from [as_of], the clock of the whole measurement, because
    split detection reads other funds' later reports. {!Forced_decision.admit} is the one way into a decision. *)

type move =
  | Changed
  | Entered
  | Left

(** Where the ratio taken as money coming in or out was found.

    A cap rule spreads what it cuts over every other holding, so all of those grow by one factor and the median takes
    that factor for new money: purchases disappear and sales look too large. When the rule states its cap [c], the
    factor is [1 + c * sum (1/r - 1)] over the cut names, [r] being their ratios to the median. That needs no price. It
    assumes cut names ended at the cap and the rest were bought pro rata. *)
type flow_source =
  | Share_count (** a dated ratio from {!load_flows} *)
  | Cap_identity
  | Median

type difference = private
  { event : string
  ; series : string
  ; trade_date : string
  ; sessions : int
  ; security : string
  ; move : move
  ; traded : int (** millionths of a share, bought positive, sold negative *)
  ; share_of_position : float
    (** of the flow-adjusted earlier position; 1 for an entry, -1 for an exit *)
  ; flow : float (** the ratio taken as money coming in or out *)
  ; flow_from : flow_source
  ; both_public : int (** the first second at which both reports were public *)
  ; units_on : string
    (** the later report's date: shares are counted in that day's units *)
  ; as_of : int
  }

type settings =
  { min_names : int (** continuing holdings a median needs *)
  ; noise : float (** a smaller change of a position is not a trade *)
  ; split_tolerance : float
    (** relative distance from a simple ratio that suggests an unlisted split *)
  }

(** 10 names, 2%, 1%. Provisional: chosen for the synthetic fixtures. *)
val default : settings

(** Fund-level flow ratios from daily share counts: [series, from, until, ratio, known_at, source]. *)
type flows

val load_flows : string -> flows
val no_flows : flows

type report =
  { differences : difference list (** by trade date, series, security *)
  ; pairs : int (** consecutive reports of one fund *)
  ; measured : int (** scheduled fund-events measured *)
  ; scheduled : int (** fund-events in force whose trade date had passed at the clock *)
  ; out : (string * int) list (** why a pair, a fund-event or a holding was left out *)
  ; unmeasured : (string * string * string) list (** series, event, reason *)
  ; spread_hidden : (string * string) list
    (** series and event measured against the median although the rule may spread a trade over every holding: any method but equal weights, where the spread trades are not equal and stay visible *)
  }

(** Uses only what was public at [at]. *)
val measure
  :  ?settings:settings
  -> ?flows:flows
  -> Nport_ledger.t
  -> rules:Forced_rules.t
  -> actions:Nport_refs.actions
  -> fund_events:Nport_refs.fund_events
  -> at:int
  -> report

val median : float array -> float

(** The factor above, from the cap and the cut names' ratios to the median. [None] when the cut names could not all sit
    at the cap or the factor passes 2. *)
val cap_factor : cap:float -> float list -> float option

val flow_code : flow_source -> string

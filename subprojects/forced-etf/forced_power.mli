(** Counting independent forced trades against the Wave 24 arithmetic (wiki/research/wave24/index.md).

    Every number in {!wave24} is a provisional planning assumption copied from that page. Nothing here registers or
    changes one. *)

type assumptions =
  { turnover_low : float (** daily volume over shares outstanding *)
  ; turnover_high : float
  ; sigma_bp : float
  ; hold_days : float
  ; cost_bp : float
  ; z : float (** MDE = z sigma / sqrt N_eff *)
  ; impact : float (** Y in I = Y s sqrt(Q/V) *)
  ; capture_all : float
  ; capture_half : float
  ; w_issuer : float (** Run 3's clustering weights *)
  ; w_day : float
  ; w_sector_day : float
  ; w_week : float
  ; w_batch : float
  ; max_unmeasured : float
    (** maximum missing share in each coverage check before either verdict is withheld *)
  }

val wave24 : assumptions

(** The smallest Q/V whose captured impact covers cost and the smallest confirmable mean. *)
val required : assumptions -> capture:float -> n_eff:float -> float

(** {1 Events} *)

(** 400: an older share count is unknown. A reporting choice shared with [ownership_view]. *)
val count_max_age_days : int

(** Shares outstanding of a security in the units of [units_on], from the newest count dated by [on] and public at
    [at]. *)
val outstanding
  :  Nport_refs.shares_out
  -> actions:Nport_refs.actions
  -> at:int
  -> on:string
  -> units_on:string
  -> string
  -> int option

(** One issuer on one trade date, with every fund's trade added. *)
type event =
  { trade_date : string
  ; issuer : string
  ; security : string
    (** the class with the largest trade against its shares outstanding *)
  ; sector : string option
  ; funds : string list
  ; lead_fund : string
  ; net : float (** share of the issuer's class traded, purchases less sales, absolute *)
  ; gross : float
  ; sessions : int
  ; size_low : float (** Q/V: [net] over high turnover and over the stated sessions *)
  ; size_high : float (** [net] over low turnover in one session: the favourable end *)
  }

type tally =
  { events : event list
  ; unknown_size : int (** issuer-dates with no public share count *)
  ; unknown_issuer : int
    (** traded securities with no dated issuer; each counted under its own name *)
  }

(** Adds differences by security and date, so opposite trades of two funds cancel in [net]. Each share count is carried
    through splits to the units of the trade it divides; if it cannot be, the size is unknown. *)
val events
  :  assumptions
  -> securities:Nport_refs.securities
  -> shares_out:Nport_refs.shares_out
  -> actions:Nport_refs.actions
  -> at:int
  -> Forced_measure.difference list
  -> tally

(** Events that share a fund, directly or through other funds, on one date: one shock at worst. *)
val shocks : event list -> (event * int) list

type clusters =
  | Lead_fund (** batch is the fund that trades most: the favourable count *)
  | Connected (** batch is the whole connected set, and unknown sectors are one sector *)

(** Run 3's planning formula. 0 for no events. *)
val n_eff : assumptions -> clusters -> event list -> float

(** {1 The gate} *)

type cut =
  { floor : float (** events with [size_high] at or above this *)
  ; count : int
  ; issuers : int
  ; dates : int
  ; eff_favourable : float
  ; eff_connected : float
  ; required_all : float (** at [eff_favourable] *)
  ; required_half : float
  ; memo_all : bool (** the memo's rule: [floor >= required_all] *)
  ; memo_half : bool
  ; mean_all : bool (** the kinder rule: mean impact above the floor covers the hurdle *)
  }

(** A dozen fixed floors, for printing only. {!judge} does not use them. *)
val cuts : assumptions -> event list -> cut list

(** Every distinct event size tried as the floor, by the favourable count. Floors between two sizes keep the same events
    at a lower minimum, so none of them can pass where the larger size fails. *)
type scan =
  { sizes : int (** distinct sizes tried *)
  ; memo_at : (float * float) option
    (** the floor that passes the memo's rule with the most effective observations, and that number *)
  ; mean_at : (float * float) option (** the same for mean impact *)
  }

val scan : assumptions -> event list -> scan

type outcome =
  | Impossible_under_favourable_assumptions
  (** no observed size passes as the floor, on the memo's rule or on mean impact, in both of the last two complete
        years. It speaks of size cut-offs only: other ways to choose events were not tried *)
  | Insufficient_evidence of string list
  | Passes_this_gate of string list
  (** only earns the next gate; the strings say what this pass does not show *)

type year =
  { year : string
  ; complete : bool (** every quarter of it had time to become public by the clock *)
  ; tally : tally
  ; cuts : cut list
  ; scheduled : int
  ; unmeasured : int
  ; hidden : int
    (** measured fund-events where the median may hide trades spread over the fund *)
  }

(** Includes both latest complete calendar years at [at], even when no notice survives. *)
val by_year
  :  assumptions
  -> securities:Nport_refs.securities
  -> shares_out:Nport_refs.shares_out
  -> actions:Nport_refs.actions
  -> rules:Forced_rules.t
  -> at:int
  -> Forced_measure.report
  -> year list

val judge : assumptions -> year list -> outcome

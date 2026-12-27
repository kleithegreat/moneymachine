(** Which simple rule already uses what a holder knows about proration, and how much is left for a
    better forecast. Every offer here is invented. The sizes are assumptions, not estimates. *)

type offer =
  { fund : int
  ; round : int
  ; terms : Payoff.terms
  ; entry : float
  ; residual : float
  ; link : float
    (** how much further the discount opens for each unit of log odds in participation. Rules
            know it, so a forecast of participation is also one of the discount. *)
  ; participation : float
    (** share of the stock tendered. Known only after the expiration. *)
  }

type world =
  | Steady (** a fund's holders behave alike each time, and offers have one size *)
  | Sizes_vary (** the same holders, but each offer seeks a different share *)
  | Crowded (** the wider the gap between price and tender price, the more is tendered *)
  | Linked
  (** the more is tendered, the wider the discount afterwards, by 2 points for each unit of log
          odds *)
  | Priced
  (** buyers know participation as well as anyone, and entry leaves only the cost *)

val worlds : (string * world) list

(** [noise] is how much one fund's participation moves between offers, in log odds, 0.4 by default.
    [entry] is the average entry price over NAV, 0.92 by default. *)
val simulate
  :  ?noise:float
  -> ?entry:float
  -> world
  -> seed:int
  -> funds:int
  -> rounds:int
  -> offer list

type rule =
  | Always
  | Floor (** assume that everyone tenders *)
  | Last_rate (** the same fund's last acceptance rate, as the memo proposes *)
  | Last_participation
  (** the same fund's last participation applied to this offer's size, or the median of all
          funds' past offers when the fund has none. The strongest simple baseline. *)
  | Partial of float
  (** removes this share of the baseline's error in log odds. What a forecast must do. *)
  | Perfect
  | Knows_residual
  (** the baseline's participation, and the price at which returned shares will sell *)

val rule_name : rule -> string

type score =
  { rule : rule
  ; entered : float (** share of offers *)
  ; per_offer : float (** net bp, an offer not entered counts zero *)
  ; per_entry : float
  ; gain : float (** net bp per offer over the baseline *)
  ; gain_sd : float (** of that difference between offers *)
  }

(** Rules decide with earlier rounds only. Costs are {!Payoff.memo_costs} with the selling half
    charged on returned shares. *)
val compare_rules : offer list -> rule list -> score list

(** Independent offers needed to confirm the gain under Wave 24's 3.41 standard errors, or [None]
    when the gain is under 0.05 bp. *)
val offers_needed : score -> float option

(** Fund rules on synthetic weights. Weights need values, which the real harness never has, so this code serves the
    stress tests and the synthetic market only. *)

(** Cuts weights above [cap] and spreads the excess pro rata over the rest until none is above. Refuses a cap that
    cannot hold the whole fund. *)
val cap_weights : cap:float -> float array -> float array

(** Members after a review. [size] is larger for a larger name. Names ranked at or above [enter] join, members ranked
    at or above [keep] stay. *)
val members : enter:int -> keep:int -> size:float array -> bool array -> bool array

(** {1 A synthetic market} *)

type spec =
  { seed : int
  ; funds : int
  ; names : int (** per fund *)
  ; universe : int
  ; first : int (** quarter numbers of {!Nport_world.quarter_end} *)
  ; last : int
  ; method_ : Forced_rules.method_
  ; stated : bool (** the notice names the method *)
  ; ownership : float (** typical share of an issuer that one fund's position is *)
  ; drift : float (** log standard deviation of a name's value over a quarter *)
  ; reference_drift : float (** the same between the reference date and the trade *)
  ; flow : float (** log standard deviation of money in or out over a quarter *)
  ; date_groups : int (** distinct trade dates a quarter *)
  ; sessions : int
  ; round_trip : bool (** the fund undoes the trade before its report *)
  ; share_counts : bool (** write a file of flow ratios *)
  ; seldom : float (** share of fund-quarters with no rebalance and no notice *)
  }

val base : spec

type truth =
  { t_series : string
  ; t_event : string
  ; t_security : string
  ; t_traded : float (** shares, bought positive *)
  ; t_share : float (** of the position just before *)
  }

type files =
  { archives : string list
  ; rules : string
  ; funds_file : string
  ; securities : string
  ; shares_out : string
  ; flows : string option
  }

(** Writes archives and side files into the new directory [dir]. *)
val write : dir:string -> spec -> files * truth list

(** How far rules applied to the newest public report foresee the trades, with values known on the decision date and
    with the report's own values: (names foreseen, foreseen in the right direction, true trades above 2%). *)
type foresight =
  { fresh : int * int * int
  ; stale : int * int * int
  }

val foresight : spec -> foresight

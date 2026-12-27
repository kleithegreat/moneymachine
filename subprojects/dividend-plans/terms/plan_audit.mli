(** Sampling, reader agreement and provisional decision rules of the 100-document audit
    (wiki/research/dividend-plan-audit.md). *)

type candidate =
  { issuer : string
  ; stratum : string
  ; doc_id : string
  }

type pick =
  { doc : candidate
  ; rank : int (** 1 is first in its stratum *)
  ; reserve : bool
  }

(** One document per issuer, both chosen by hash order from the seed, so a rerun or a second person
    draws the same list. Each stratum also gets as many reserves as its quota. *)
val sample : seed:string -> quota:(string * int) list -> candidate list -> pick list

(** Observed agreement and Cohen's kappa over paired values. Kappa is [None] when both readers used
    one value throughout. *)
val agreement : (string * string) list -> float * float option

(** Exact two-sided interval for a proportion at the given total error. *)
val interval : k:int -> n:int -> alpha:float -> float * float

type call =
  | Kill
  | Pass
  | Unsettled

(** [Kill] when even the favourable count is under [cut], [Pass] when the unfavourable one reaches
    it. *)
val call : favourable:int -> unfavourable:int -> n:int -> cut:float -> call

(** What a fund or BDC disclosed about shares bought for its plan in one period. *)
type disclosure =
  { shares : float (** 0 is a disclosure too *)
  ; dividends : int (** payments in the period *)
  ; buy_side : int option (** how many of them fell on the side that buys, if known *)
  ; outstanding : float
  }

type size =
  | Large (** at least [cut] of a day's volume a payment, even at the highest turnover *)
  | Small
  (** under it even at the lowest turnover, with everything bought for one payment *)
  | Unknown_size

(** No disclosure and a zero are both [Unknown_size], unless payments are known to have fallen on the
    buying side: a fund that traded above NAV all period buys nothing and could still buy a lot
    below it. *)
val size : cut:float -> turnover:float * float -> disclosure option -> size

type contrast =
  | Switches (** one side buys in the market and the other issues *)
  | May_switch (** the reading leaves a side or the source open *)
  | Doesn't_switch

(** From the labels of [source], [below_nav] and [above_nav]. *)
val contrast : source:string -> below:string -> above:string -> contrast

(** The switching version needs funds that switch and buy a lot. Fewest and most that could. *)
val switching : (contrast * size) list -> int * int

(** Payoff of buying a listed closed-end fund and tendering it at a stated share of net asset value.

    Written from the contract, not from the filing reader in [ingest/ocaml/tender_filings]: the two
    share no code, so each can catch the other's mistakes.

    All ratios are to net asset value per share at entry. Money is per dollar of shares bought. *)

type terms =
  { price : float (** tender price as a share of NAV, 0.98 *)
  ; size : float (** share of outstanding stock sought, 0.25 *)
  }

type path =
  { entry : float (** market price over NAV when bought *)
  ; residual : float (** market price over NAV when the returned shares are sold *)
  ; acceptance : float (** share of the tendered stock that is bought. 0 when cancelled *)
  ; nav_to_pricing : float
    (** NAV return the hedge does not cover, entry to the pricing NAV *)
  ; nav_to_exit : float (** the same, entry to the sale of returned shares *)
  ; accretion : bool (** pass on the NAV gain of buying stock below NAV *)
  ; days : float (** calendar days the money is tied up *)
  }

(** Assumptions, all in basis points of the money invested unless said otherwise. *)
type costs =
  { spread : float (** round trip in the fund's shares *)
  ; sold_only : bool
    (** charge the selling half only on returned shares. The memo charges it on all. *)
  ; carry : float (** hedge and financing for each calendar day *)
  ; ticket : float (** dollars the broker charges to tender, whatever the size *)
  ; position : float (** dollars invested *)
  }

(** The lowest acceptance an offer can have: everyone tenders. *)
val floor_acceptance : terms -> float

(** [acceptance terms ~participation] is the share bought when that share of the stock is tendered. *)
val acceptance : terms -> participation:float -> float

(** NAV gain per remaining share when [taken] of the stock is bought at [price] of NAV. *)
val accretion : price:float -> taken:float -> float

val gross : terms -> path -> float
val cost : path -> costs -> float
val net : terms -> path -> costs -> float

(** Acceptance at which {!net} is [target], or [None] when no acceptance from 0 to 1 reaches it. *)
val acceptance_for : terms -> path -> costs -> target:float -> float option

(** Highest entry ratio at which {!net} is not negative. *)
val entry_limit : terms -> path -> costs -> float

val bp : float -> float

(** Smallest net mean, in the units of [sigma], that Wave 24's standard confirms: 3.41 standard
    errors. *)
val detectable : sigma:float -> n_eff:float -> float

(** {1 The worked example in wiki/research/wave24/24c-cef-shadow-nav.md} *)

val memo_terms : terms
val memo_path : path
val memo_costs : costs

type claim =
  { what : string
  ; memo : float
  ; here : float
  ; agrees : bool
  }

val memo_claims : unit -> claim list

(** {1 Adverse scenarios} *)

type scenario =
  { name : string
  ; why : string
  ; terms : terms
  ; path : path
  ; costs : costs
  }

(** The first is the base: the memo's example with the corrections this model makes. Every other
    changes what its description says and nothing else, except the last, which combines several. *)
val scenarios : scenario list

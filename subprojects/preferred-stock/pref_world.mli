(** Invented universes that all pass the issuer screen with the same count. Only
    one of them, a control, offers anything a small account could trade.

    The ledger side uses the real counter. Gaps, costs and volumes are planted
    numbers and describe no market. *)

open Pref_ledger

type universe =
  | One_series (** no issuer has a sibling to compare *)
  | Ex_dates (** siblings go ex 15 days apart and nothing is mispriced *)
  | Permanent (** one sibling always trades cheaper *)
  | Small_gaps (** real gaps that close, but smaller than their cost *)
  | Illiquid (** wide gaps that close, in about $20,000 of daily volume *)
  | Tradable (** wide gaps that close, in liquid shares: the control *)

val all : universe list
val name : universe -> string
val of_name : string -> universe option

(** 120 issuers with an eligible series, and 40 whose only series fails one
    gate. *)
val ledger : universe -> fact list

(** Provisional: a $5,000 leg (the Wave 24 planning size) up to 5% of a day's
    dollar volume, 40 to 85 bp round trip, three sessions. *)

type study =
  { universe : universe
  ; blocks : int
  ; count : Pref_screen.count (** on the first block *)
  ; with_pair : int (** issuers with an equal-rank pair on the first block *)
  ; slots : int (** issuer-blocks with a proven quiet pair *)
  ; quoted : int
    (** fresh quoted gaps of at least the lowest cost, over every equal-rank
        pair. A gap that stays open counts once. *)
  ; screened : int (** the same after removing accrual, over quiet pairs only *)
  ; closing : int (** of these, gaps that close at all *)
  ; paying : int
    (** of these, closing by more than the lowest cost in one hold, crediting the
        cheap leg with the whole move *)
  ; tradable : int (** of these, small enough against volume *)
  ; n_eff : float option (** of [tradable], Run 3's formula *)
  ; n_eff_shared : float option (** with each block as one shared shock *)
  }

val study : universe -> study

(** Every quoted event in 27H's format v1, header first. *)
val events : universe -> string list

val events_header : string

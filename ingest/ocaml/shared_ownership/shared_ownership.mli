(** How much of a stock one ETF family's narrow funds hold, and what money moving
    through them could do to it. Share balances only: no price, value or return.

    One cross-section at a time, built from what was public at one moment. A
    fund is {i narrow} when it is a thematic or sector fund. Broad funds are left
    out, because they own a lot of many companies but do not take in two percent
    of assets in a day. *)

type kind =
  | Narrow
  | Wide (** broad or other *)
  | Unclassified

type fund =
  { series : string
  ; family : string option
  ; kind : kind
  }

(** What is known about a security at the same moment. *)
type security =
  { issuer : string option
  ; sector : string option
  ; outstanding : float option (** shares, on the same split basis as holdings *)
  }

type t

val create : unit -> t

(** Adds one fund's holding. A wide fund's is only counted. Raises
    [Invalid_argument] unless [shares] is finite and positive, or if the same
    fund is added to a security twice. *)
val add : t -> fund -> security:string -> shares:float -> unit

(** Largest share of one security of the issuer held by a single family's narrow
    funds. [least] uses only known families. [most] also gives that family every
    share held by narrow funds of unknown family and by unclassified funds. *)
type owned =
  { issuer : string
  ; sector : string option
  ; family : string option (** the family behind [least] *)
  ; least : float
  ; most : float
  }

type cross_section =
  { owned : owned array (** by issuer *)
  ; unresolved : int
    (** securities held by a narrow or unclassified fund with no known issuer or
        share count, or with more shares held than outstanding *)
  ; narrow_funds : int
  ; wide_funds : int
  ; unclassified_funds : int
  ; unknown_family : int (** narrow funds of unknown family *)
  }

val cross_section : t -> lookup:(string -> security) -> cross_section

type count =
  { least : int
  ; most : int (** counts every unresolved security as one more issuer *)
  }

val issuers_above : cross_section -> float -> count

(** 24F's provisional gate: 100 issuers with 8% held by one family. *)
type gate =
  | Clears
  | Fails (** fails even with every unknown resolved in its favour *)
  | Open

val gate : cross_section -> gate

(** {2 Dependence} *)

type overlap =
  { baskets : int (** narrow funds with a priced-free ownership vector *)
  ; independent : float
    (** [n^2 / sum cos^2] over all pairs, self included: [n] if no two funds
        share a stock, 1 if all hold the same mix *)
  ; same_family : float (** mean cosine inside one known family, 0 if no pair *)
  ; across : float (** mean cosine between known, different families *)
  }

(** Compares funds by the fraction of each security they hold, which is what a
    flow of the same relative size does to each stock's shares. *)
val overlap : t -> lookup:(string -> security) -> overlap

(** Inverse Herfindahl count of the families behind the issuers above a level. *)
val independent_families : cross_section -> float -> float

(** {2 Pressure} *)

type assumption =
  { flow : float (** share of the family's fund assets moving in one day *)
  ; turnover : float (** share of outstanding stock traded in a normal day *)
  ; sigma : float (** bp a day *)
  ; capture : float
  ; cost : float (** bp *)
  ; hold : int
  ; n_eff : float
  }

(** Wave 24F's own: 2% flow, 0.8% turnover, 200 bp, 30 bp, three days. *)
val wave24 : capture:float -> n_eff:float -> assumption

(** Smallest ownership at which the captured impact pays the cost. *)
val to_pay : assumption -> float

(** Smallest ownership at which it also clears the 3.41 standard error wall. *)
val to_confirm : assumption -> float

(** {2 What is left after 24H} *)

(** The share of a position a scheduled 24H trade must move for a stock owned at
    this level to reach 22% of a normal day's volume. *)
val matching_trade : turnover:float -> level:float -> float

(** Issuers in [mine] above a level, split by membership in [theirs]. *)
type beyond =
  { shared : int
  ; only_here : int
  }

val beyond : cross_section -> level:float -> theirs:(string -> bool) -> beyond

(** One line per issuer and assumed flow day, in 27H's event format. The flow
    days are a schedule somebody assumed, so every row says [synthetic = yes]
    even on real holdings. The stock is entered the day after its flow. *)
val event_rows
  :  cross_section
  -> label:string
  -> flow_days:string list (** ISO dates paired with the next session *)
  -> next_session:(string -> string)
  -> flow:float * float
  -> turnover:float * float
  -> cost:float * float
  -> level:float
  -> string list

val event_header : string

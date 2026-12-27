(** Dated facts the filings do not carry, supplied as TSV files. Every row says when it was public ([known_at]), and
    every lookup takes the time of asking. A fact missing from a file is unknown, never a default. *)

(** {1 Funds: [series, family, kind, known_at, source]} *)

type kind =
  | Thematic
  | Sector
  | Broad
  | Other

type fund =
  { family : string
  ; kind : kind
  }

type funds

val load_funds : string -> funds
val fund : funds -> at:int -> string -> fund option

(** Series with at least one row public by [at], including ambiguous classifications. *)
val fund_series : funds -> at:int -> string list

(** {1 Securities: [security, issuer, sector, known_at, source]} *)

type security =
  { issuer : string
  ; sector : string (** ["?"] when blank in the file *)
  }

type securities

val load_securities : string -> securities
val security : securities -> at:int -> string -> security option

(** {1 Corporate actions: [security, kind, new_security, ratio, effective, known_at, source]}

    [ratio] is new shares per old share, ["3:1"] for a three-for-one split. *)

type action_kind =
  | Split
  | Identifier_change
  | Merger
  | Delisting

type actions

val load_actions : string -> actions
val no_actions : actions

type carried =
  | Carried of
      { security : string
      ; shares : int
      ; applied : action_kind list
      }
  | Gone (** delisted with no successor *)
  | Unclear of string (** two rows disagree, or the chain does not end *)

(** What a balance held on [from] is on [until], using actions effective in [(from, until]] and public at [at]. *)
val carry : actions -> at:int -> from:string -> until:string -> string -> int -> carried

(** {1 Fund events: [series, kind, successor, effective, known_at, source]} *)

type fund_event =
  | Closure
  | Absorbed of string (** merged into another series *)
  | Renamed of string (** the same fund under a new series *)

type fund_events

val load_fund_events : string -> fund_events
val no_fund_events : fund_events

(** Events of a series effective in [(from, until]] and public at [at]. *)
val events
  :  fund_events
  -> at:int
  -> from:string
  -> until:string
  -> string
  -> fund_event list

(** [true] when another series merged into this one in the interval: its balances jump without a trade. *)
val absorbed_another
  :  fund_events
  -> at:int
  -> from:string
  -> until:string
  -> string
  -> bool

(** Old series, new series: every rename public at [at]. *)
val renames : fund_events -> at:int -> (string * string) list

(** {1 Shares outstanding: [security, as_of, shares, known_at, source]} *)

type shares_out

val load_shares_out : string -> shares_out

(** Millionths of a share from the newest count dated on or before [on] and public at [at], with its date. *)
val shares_out : shares_out -> at:int -> on:string -> string -> (int * string) option

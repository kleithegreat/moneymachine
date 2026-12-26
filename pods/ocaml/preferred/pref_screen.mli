(** Counting issuers and sibling pairs from a dated ledger.

    Each count is a range. [low] counts what the ledger proves, [high] adds
    everything it doesn't rule out. A field that is missing, stale or
    contradicted widens the range and never moves an item to one side.

    No threshold here is registered. All are provisional and appear in the
    output. *)

open Pref_ledger

type config =
  { listing_age : int
    (** days a listing stays proven; periodic reports name listed securities *)
  ; status_age : int (** the same for dividend status and bankruptcy *)
  ; notice_age : int
    (** days a search for redemption notices stays good. Notices commonly give
        30 to 60 days, so an older search can miss a live one. *)
  ; hold : int (** calendar days from entry to exit *)
  }

val provisional : config

type convention =
  | Any_par (** the memo's falsifier *)
  | Par_25 (** the memo's instrument: $25 liquidation preference per listed share *)

type reason =
  | Replaced
  | Redeemed
  | Not_listed
  | Not_preferred
  | Converts
  | Bankrupt
  | Suspended
  | Called (** a full redemption is announced and still to come *)
  | Other_par

val reason_name : reason -> string

type status =
  | Eligible
  | Undecided of (string * gap) list
  | Excluded of reason

(** All questions about day [on] are asked at {!Pref_ledger.decision} [on]. *)
val status : t -> config -> convention -> on:day -> string -> status

val status_name : status -> string

(** The independent family behind an issuer: parents followed as known that day,
    and whether the chain ends at an issuer documented as independent. *)
val family : t -> on:day -> string -> string * bool

(** Accrued dividend in bp of liquidation preference, for a fixed coupon whose
    last ex-date is at most 100 days back. Actual days over 365: the real day
    count and ex-date convention await outside verification. *)
val accrued_bp : t -> on:day -> string -> float option

type range =
  { low : int
  ; high : int
  }

(** Nested. Only the first is the memo's definition. *)
type tier =
  | Equal_rank
  | Comparable
  (** also the same coupon regime, cumulative status, liquidation preference and
        callability today *)
  | Quiet
  (** also no ex-date that hits one leg alone during the hold. An ex-date whose
        amount is unread still counts, so a prospectus schedule is enough. *)

type siblings =
  { issuers : range (** with at least one pair *)
  ; pairs : range (** every pair, which overlap *)
  ; disjoint : range (** pairs that share no series *)
  }

type count =
  { on : day
  ; convention : convention
  ; series : range
  ; families : range (** the independent issuers *)
  ; filers : range (** issuer keys before parents are followed *)
  ; siblings : (tier * siblings) list
  ; excluded : (reason * int) list
  ; undecided : ((string * gap) * int) list (** a series can appear more than once *)
  ; unlinked : int
    (** possible series with no settled issuer. Each may be a new family or
        complete a pair, so [high] counts it as both. [pairs] and [disjoint]
        leave it out. *)
  }

val count : t -> config -> convention -> on:day -> count

(** Every series the ledger leaves undecided, with its settled issuer: what
    a person still has to read. *)
val worklist
  :  t
  -> config
  -> convention
  -> on:day
  -> (string * string option * (string * gap) list) list

(** The proven pairs, for tests and the synthetic study. *)
val pairs : t -> config -> convention -> on:day -> tier -> (string * string) list

type verdict =
  | Below (** even [high] is below the threshold *)
  | Unresolved
  | At_or_above

(** [threshold] is 105 in the memo. *)
val screen : threshold:int -> range -> verdict

val verdict_name : verdict -> string
val to_text : threshold:int -> source_complete:bool -> count -> string
val to_json : threshold:int -> source_complete:bool -> count -> Yojson.Safe.t

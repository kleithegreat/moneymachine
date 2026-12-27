(** Offline decoders for the Alpaca Equities SIP (JSON) and Options OPRA (MsgPack)
    WebSocket streams, plus a point-in-time receipt gate.

    Field names follow the Gate 1 verification record
    ([audit/context/2026-12-15-astra-run1-gate1-verification.md]). Parsers are
    strict: a missing field, a wrong type, a duplicate key or an unknown [T] is an
    [Error], never a default. Extra keys are tolerated so that a vendor adding a
    field does not fail the whole stream. Times are integer nanoseconds since the
    Unix epoch, which an OCaml [int] holds until 2262. *)

(** {1 Timestamps} *)

(** [parse_rfc3339 s] reads [YYYY-MM-DDTHH:MM:SS[.f{1,9}](Z|+HH:MM|-HH:MM)]. More
    than nine fractional digits, a missing zone or an invalid calendar field is an
    error. *)
val parse_rfc3339 : string -> (int, string) result

(** Inverse of [parse_rfc3339], in UTC with nine fractional digits. *)
val format_rfc3339 : int -> string

val ns_per_s : int

(** {1 MsgPack} *)

module Msgpack : sig
  type t =
    | Nil
    | Bool of bool
    | Int of int
    | Float of float
    | Str of string
    | Bin of string
    | Array of t list
    | Map of (t * t) list
    | Ext of int * string
  [@@deriving sexp_of, equal]

  (** Decodes exactly one value occupying the whole buffer. Truncation, trailing
      bytes, the reserved byte [0xc1], an unsigned 64-bit value above [max_int]
      and nesting deeper than 64 are errors. *)
  val decode : string -> (t, string) result

  (** Smallest-width encoding, except that floats are always float64. Used to
      build synthetic fixtures; [decode (encode v)] is [Ok v] for every [v] without
      NaN. *)
  val encode : t -> string

  (** A MsgPack timestamp extension (type [-1]) to nanoseconds since epoch. *)
  val timestamp_ns : t -> (int, string) result

  (** The 12-byte timestamp extension for [ns]. *)
  val timestamp_ext : int -> t
end

(** {1 Equities SIP (JSON)} *)

module Sip : sig
  type trade =
    { symbol : string
    ; id : int
    ; exchange : string
    ; price : float
    ; size : int
    ; conditions : string list
    ; t_ns : int
    ; tape : string
    }
  [@@deriving sexp_of, equal]

  type quote =
    { symbol : string
    ; ask_exchange : string
    ; ask_price : float
    ; ask_size : int
    ; bid_exchange : string
    ; bid_price : float
    ; bid_size : int
    ; conditions : string list
    ; t_ns : int
    ; tape : string
    }
  [@@deriving sexp_of, equal]

  (** [T="c"]: the trade [orig_id] is replaced by [corr_id]. *)
  type correction =
    { symbol : string
    ; exchange : string
    ; orig_id : int
    ; orig_price : float
    ; orig_size : int
    ; orig_conditions : string list
    ; corr_id : int
    ; corr_price : float
    ; corr_size : int
    ; corr_conditions : string list
    ; t_ns : int
    ; tape : string
    }
  [@@deriving sexp_of, equal]

  type cancel_action =
    | Cancel
    | Error_
  [@@deriving sexp_of, equal]

  (** [T="x"]: action ["C"] (cancel) or ["E"] (error). *)
  type cancel =
    { symbol : string
    ; id : int
    ; exchange : string
    ; price : float
    ; size : int
    ; action : cancel_action
    ; t_ns : int
    ; tape : string
    }
  [@@deriving sexp_of, equal]

  type msg =
    | Trade of trade
    | Quote of quote
    | Correction of correction
    | Cancel_error of cancel
    | Success of string
    | Subscription of string (** The raw JSON object. *)
    | Error of
        { code : int
        ; msg : string
        }
  [@@deriving sexp_of]

  val msg_of_json : Yojson.Safe.t -> (msg, string) result

  (** A frame is a JSON array of messages; any bad element rejects the frame. *)
  val parse_frame : string -> (msg list, string) result
end

(** {1 Options OPRA (MsgPack)} *)

module Opra : sig
  type trade =
    { symbol : string
    ; t_ns : int
    ; price : float
    ; size : int
    ; exchange : string
    ; condition : string
    }
  [@@deriving sexp_of, equal]

  type quote =
    { symbol : string
    ; t_ns : int
    ; bid_exchange : string
    ; bid_price : float
    ; bid_size : int
    ; ask_exchange : string
    ; ask_price : float
    ; ask_size : int
    ; condition : string
    }
  [@@deriving sexp_of, equal]

  type error_code =
    | Symbol_limit_exceeded (** 405: more than the 1,000-quote subscription cap. *)
    | Slow_client (** 407 *)
    | Wildcard_not_allowed (** 413: [*] subscription. *)
    | Other_error of int
  [@@deriving sexp_of, equal]

  val error_code_of_int : int -> error_code

  type msg =
    | Trade of trade
    | Quote of quote
    | Error of
        { code : error_code
        ; msg : string
        }
    | Success of string
    | Subscription of Msgpack.t
  [@@deriving sexp_of, equal]

  (** Timestamps may be an RFC-3339 string or a MsgPack timestamp extension. *)
  val msg_of_msgpack : Msgpack.t -> (msg, string) result

  (** A binary frame is a MsgPack array of message maps. *)
  val parse_frame : string -> (msg list, string) result
end

(** {1 Normalized observations} *)

(** A top-of-book quote with its exchange timestamp and the client receipt time. *)
type quote_obs =
  { symbol : string
  ; exchange_ns : int
  ; receipt_ns : int
  ; bid : float
  ; bid_size : int
  ; ask : float
  ; ask_size : int
  }
[@@deriving sexp_of, equal]

type trade_obs =
  { symbol : string
  ; exchange_ns : int
  ; receipt_ns : int
  ; price : float
  ; size : int
  ; conditions : string list
  ; venue : string
  }
[@@deriving sexp_of, equal]

val quote_obs_of_sip : Sip.quote -> receipt_ns:int -> quote_obs
val trade_obs_of_sip : Sip.trade -> receipt_ns:int -> trade_obs
val quote_obs_of_opra : Opra.quote -> receipt_ns:int -> quote_obs
val trade_obs_of_opra : Opra.trade -> receipt_ns:int -> trade_obs

(** [0 < bid < ask] and both displayed sizes are positive. *)
val valid_quote : quote_obs -> bool

val mid : quote_obs -> float

(** [prevailing quotes ~at ~decision_ns ~max_age_ns] takes, among quotes received
    by [decision_ns], the one with the latest [exchange_ns] strictly before [at]
    (ties go to the later receipt). It is [None] when there is none, when that
    quote is not [valid_quote], or when [at - exchange_ns > max_age_ns]: an older
    valid quote never stands in for a newer invalid one. [quotes] may be in any
    order. *)
val prevailing
  :  quote_obs list
  -> at:int
  -> decision_ns:int
  -> max_age_ns:int
  -> quote_obs option

(** {1 Receipt gate}

    Records every message's client receipt time beside its exchange time and
    keeps the health counters the F1 and F2 kill tests require. Quote lookups only
    see quotes received by the caller's decision clock, so a late-arriving quote
    can never improve an earlier decision. *)
module Receipt_gate : sig
  type event =
    | Quote of quote_obs
    | Trade of trade_obs
    | Error of int (** Server error code, e.g. 405, 407, 413. *)
    | Disconnect
    | Control

  type stats =
    { messages : int
    ; quotes : int
    ; trades : int
    ; aligned_trades : int (** A same-symbol quote at most [max_quote_age_ns] old. *)
    ; aligned_volume : int
    ; trade_volume : int
    ; quote_age_violations : int (** Preceding quote older than the limit. *)
    ; missing_quote : int
      (** The latest preceding quote received is absent or invalid (crossed, locked
        or zero size). *)
    ; slow_client_407 : int
    ; subscription_errors : int (** 405 and 413. *)
    ; other_errors : int
    ; disconnects : int
    ; gaps : int (** Receipt-clock silences longer than [gap_ns]. *)
    ; max_gap_ns : int
    ; max_backlog_ns : int (** Largest [receipt_ns - exchange_ns]. *)
    ; backlog_violations : int (** Messages whose backlog exceeds [max_quote_age_ns]. *)
    ; receipt_regressions : int (** Receipt clock moved backwards. *)
    }
  [@@deriving sexp_of, equal]

  type t

  (** Defaults: 1 s quote age, 5 s gap, 2 s of retained quote history beyond the age
      limit (enough for a +/-1 s timing stress). *)
  val create : ?max_quote_age_ns:int -> ?gap_ns:int -> ?retain_ns:int -> unit -> t

  val observe : t -> receipt_ns:int -> event -> unit
  val stats : t -> stats

  (** Aligned trade volume over total trade volume; [None] before any trade. *)
  val alignment_fraction : t -> float option

  (** [prevailing] over the retained history of [symbol]. *)
  val quote_at : t -> symbol:string -> at:int -> decision_ns:int -> quote_obs option

  (** Zero 407, zero 405/413, zero disconnects, zero gaps, zero backlog
      violations, zero receipt regressions. *)
  val healthy : stats -> bool
end

(** {1 Indexed tapes}

    Per-symbol observations sorted by [(exchange_ns, receipt_ns)] for logarithmic
    lookups over a whole session. Every query takes a [decision_ns] and ignores
    observations received after it. *)
module Tape : sig
  type quotes
  type trades

  val of_quotes : quote_obs list -> quotes
  val of_trades : trade_obs list -> trades
  val empty_quotes : quotes
  val empty_trades : trades

  (** Same answer as the list [prevailing]. *)
  val prevailing
    :  quotes
    -> at:int
    -> decision_ns:int
    -> max_age_ns:int
    -> quote_obs option

  (** Quotes with [lo < exchange_ns <= hi], received by [decision_ns], ascending. *)
  val quotes_between : quotes -> lo:int -> hi:int -> decision_ns:int -> quote_obs list

  (** Trades with [lo <= exchange_ns < hi], received by [decision_ns], ascending. *)
  val trades_between : trades -> lo:int -> hi:int -> decision_ns:int -> trade_obs list
end

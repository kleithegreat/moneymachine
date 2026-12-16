(** Historical IBIT association experiment: the frozen retail execution key over quote
    marks (Phase 2 spec §5.4-§5.5, with the H-1 overrides, audit/context/2026-12-15-astra-p2-hl-ibit-bip.md),
    long/flat only:

    [net bp = 10000 (exit bid - entry ask) / entry midpoint - 4.00 - 0.24 - additions]

    Arithmetic is exact (rationals over integer micro-dollars), so a reported 5.76 bp is
    5.76 and a sign is never decided by rounding. Synthetic quote marks only: nothing here
    has seen target data. *)

(** {1 Prices} *)

(** A positive price in integer micro-dollars, at most {!max_micros}. *)
type price

(** [10_000_000_000], i.e. $10,000. The cost key multiplies price differences by 20,000
    in native ints; with every price at most this, no product can overflow
    ([no_overflow_below_ten_thousand_dollars] in fabric/lean/Fabric/Pods/IbitCost.lean).
    A machinery bound, not a research threshold. *)
val max_micros : int

type price_error =
  | Not_decimal of string
  | Too_precise of string (** more than six decimals: never rounded *)
  | Not_positive of string
  | Too_large of string (** above {!max_micros}: refused, never clamped *)

val price_error_name : price_error -> string

(** Plain decimal, e.g. ["100.01"]; at most six fractional digits, positive, and at most
    {!max_micros}. *)
val price_of_string : string -> (price, price_error) result

val micros : price -> int

(** {1 Marks} *)

(** A two-sided quote state already selected at a fixed mark. Selecting it (event order,
    corrections, withdrawals, halts, staleness, displayed size) is the quote-label engine's
    job, not this module's. *)
type mark =
  { bid : price
  ; ask : price
  }

(** {1 Cost key} *)

(** A verified extra cost in bp of entry midpoint, non-negative. The caller passes the
    list explicitly: [\[\]] asserts none applies, it is not a default. *)
type addition =
  { label : string
  ; bp : Q.t
  }

(** Frozen: 2 bp adverse slippage per leg = 4.00 bp round trip. *)
val slippage_bp : Q.t

(** Frozen: regulatory cost on the sale, 0.24 bp. *)
val regulatory_bp : Q.t

(** Every term in bp of entry midpoint. [gross_mid - spread = touch] and
    [touch - slippage - regulatory - additional = net] hold exactly. *)
type breakdown =
  { gross_mid : Q.t (** [10000 (exit mid - entry mid) / entry mid] *)
  ; touch : Q.t (** [10000 (exit bid - entry ask) / entry mid] *)
  ; spread : Q.t (** half-spread at entry plus half-spread at exit, as crossed *)
  ; slippage : Q.t
  ; regulatory : Q.t
  ; additional : Q.t
  ; net : Q.t
  }

type cost_error =
  | Bad_entry_quote
  | Bad_exit_quote
  | Negative_addition of string

val cost_error_name : cost_error -> string

(** Long round trip: buy the entry ask, sell the exit bid. *)
val round_trip
  :  entry:mark
  -> exit:mark
  -> additions:addition list
  -> (breakdown, cost_error) result

(** As above but every frictional term except the regulatory sale cost and additions
    removed: the optimistic touch-only sensitivity, which can never qualify a primary PASS. *)
val touch_only
  :  entry:mark
  -> exit:mark
  -> additions:addition list
  -> (breakdown, cost_error) result

(** Decimal rendering with [digits] fractional digits, rounded half away from zero. For
    display only; compare with [Q] values. *)
val to_decimal : digits:int -> Q.t -> string

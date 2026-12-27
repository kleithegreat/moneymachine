(** Historical IBIT association experiment: the quote-label engine. It selects the IBIT
    quote state at a fixed mark from synthetic SIP quote events and feeds the frozen cost
    key ({!Ibit_cost}). Phase 2 spec §4.3-§4.5, §5.1-§5.3 and §5.8
    (audit/context/2026-12-15-astra-p2-hl-ibit-bip.md) with the H-1 overrides.

    The rule: a mark at instant [x] is a pure function of the events known by [x]. An event
    is known at [K = max(event_ms, avail_ms)] ({!Receipt_causal}); a correction counts from
    its own known time and is never backdated. Of the known state events, the latest in
    documented order ([seq]) is the state. While the latest known [Halt]/[Resume] is a
    [Halt], every mark is refused. If the state is a withdrawal, a halt, a quote
    cancelled by a known correction, an invalid or under-sized quote, or a quote older than
    2 s, the mark is refused: the engine never falls back to an earlier quote. Quotes are
    labels, never signal inputs. Synthetic quote events only: nothing here has seen target
    data. *)

(** {1 Frozen constants} *)

(** Maximum quote age at a mark, inclusive: 2,000 ms ([x - event_ms <= 2000]). *)
val quote_stale_ms : int

(** Settlement grace: 0 ms. A quote known 1 ms after the mark is not used. *)
val settle_ms : int

(** Frozen position: 100 shares, long/flat. *)
val order_shares : int

(** Primary latency 2,000 ms and horizon 720,000 ms. *)
val primary_latency_ms : int

val primary_horizon_ms : int

(** Diagnostic ladders, primary included: latencies 500, 2,000, 5,000 ms; horizons 300,000,
    720,000, 1,800,000 ms. *)
val latency_ladder_ms : int list

val horizons_ms : int list

(** {1 Events} *)

(** One displayed NBBO. Sizes are displayed shares; [None] means the source gave none,
    which refuses the leg that needs it (H-1: size is required, never assumed). *)
type quote =
  { bid : Ibit_cost.price
  ; ask : Ibit_cost.price
  ; bid_size : int option
  ; ask_size : int option
  ; executable : bool (** false for an indicative or otherwise non-firm condition *)
  }

type kind =
  | Quote of quote
  | Withdrawal (** both sides withdrawn: no quote until the next [Quote] *)
  | Halt (** refuses every mark until a [Resume] is known, whatever quotes follow it *)
  | Resume (** ends a halt; a quote from before the halt is never used again *)
  | Correction of
      { target : int (** [seq] of an earlier [Quote] event *)
      ; replacement : quote option (** [None] cancels the target *)
      }

type event =
  { seq : int (** documented event order: strictly increasing in the feed *)
  ; event_ms : int (** SIP or exchange timestamp *)
  ; avail_ms : int option
    (** documented historical availability; a retrieval time is not one. [None] is never
        imputed. Sub-millisecond times are rounded up by the adapter. *)
  ; kind : kind
  }

(** {1 Feeds} *)

(** Validated, indexed events for one instrument: IBIT. Memory is linear in the events;
    each mark is a logarithmic lookup. *)
type feed

type feed_error =
  | Unsorted_seq of int (** first [seq] not greater than its predecessor's *)
  | Negative_time of int (** [seq] *)
  | Embargoed_event of int
  (** [seq] of an event time or availability at or after the embargo *)
  | Unknown_target of
      { seq : int
      ; target : int
      } (** correction of a [seq] that is not an earlier [Quote] event *)
  | Negative_size of int (** [seq] *)

val feed_error_name : feed_error -> string

(** Every error found, in feed order. *)
val feed : event list -> (feed, feed_error list) result

(** {1 Clocks} *)

type clock =
  | Receipt_causal (** [K = max(event_ms, avail_ms)]; a missing availability can refuse *)
  | Exchange_time_proxy
  (** [K = event_ms]. An exploratory diagnostic only: the spec records
      "HOLD - target availability timestamps unverified" and it can never support PASS. *)

val clock_name : clock -> string

(** {1 Marks} *)

type side =
  | Bid (** a sale: the exit leg *)
  | Ask (** a purchase: the entry leg *)

type refusal =
  | No_quote_known (** no state event known by the mark *)
  | Availability_unknown of int
  (** [seq] of an event dated at or before the mark, without availability, that would
      supersede the selected state (or correct it) if it was known *)
  | Withdrawn
  | Halted
  | Awaiting_quote (** resumed after a halt, no new quote yet *)
  | Invalidated of int (** [seq] of the correction that cancelled the latest quote *)
  | Stale of int (** age in ms, above {!quote_stale_ms} *)
  | Not_two_sided (** ask not strictly above bid: locked or crossed *)
  | Not_executable
  | Size_unknown of side
  | Insufficient_size of
      { side : side
      ; shown : int
      }

val refusal_name : refusal -> string

type mark =
  { clock : clock (** a proxy mark stays labelled as one *)
  ; at_ms : int (** the fixed mark instant *)
  ; quote : quote (** as corrected by every correction known by [at_ms] *)
  ; quote_seq : int
  ; corrected_by : int option (** [seq] of the applied correction, if any *)
  ; known_ms : int (** when this content became known: the quote's, or the correction's *)
  ; age_ms : int (** [at_ms - event_ms] of the quote, in [\[0, quote_stale_ms\]] *)
  }

(** The quote state at [at_ms] for a leg that trades against [side], or why there is none.
    Events known after [at_ms] cannot change the result. *)
val mark_at : clock -> feed -> side:side -> int -> (mark, refusal) result

val cost_mark : mark -> Ibit_cost.mark

(** {1 Labels} *)

type schedule =
  { decision_ms : int (** the signal time [t_S]: the known time of the confirming book *)
  ; latency_ms : int
  ; horizon_ms : int
  }

(** [decision + latency] and [decision + latency + horizon], unchecked sums; {!label}
    range-checks the schedule first. *)
val entry_ms : schedule -> int

val exit_ms : schedule -> int

type label =
  | Complete of
      { entry : mark
      ; exit : mark
      ; primary : Ibit_cost.breakdown
      ; touch_only : Ibit_cost.breakdown (** optimistic sensitivity, never a primary *)
      }
  | No_fill of refusal (** missing entry: no position, zero opportunity return *)
  | Unresolved_exit of
      { entry : mark
      ; refusal : refusal
      } (** missing exit after a fill: unresolved risk, never imputed, blocks PASS *)

type label_error =
  | Bad_schedule
  (** negative decision, latency or horizon, or a latency or horizon above the embargo
      instant: refused before any sum can overflow *)
  | Embargoed_mark of int (** the decision, else the exit mark, at or after the embargo *)
  | Cost of Ibit_cost.cost_error (** unreachable for marks this engine accepts *)

val label_error_name : label_error -> string

(** Long round trip at the schedule's fixed marks. [additions] goes to
    {!Ibit_cost.round_trip} unchanged: [\[\]] asserts none applies. The exit is consulted
    only after an entry. *)
val label
  :  clock
  -> feed
  -> additions:Ibit_cost.addition list
  -> schedule
  -> (label, label_error) result

(** The same label with the 2 s age limit applied to exact times. [time_ns seq] is the
    exact time of quote [seq], whose [event_ms] is that time rounded {e up} to a
    millisecond: rounding makes a quote look up to 1 ms younger, so one 2 s and 1 ns old
    passes {!label} and is [Stale 2001] here. *)
val exact_age : time_ns:(int -> int) -> label -> label

(** Net return in bp of entry midpoint for the opportunity-level portfolio: the primary net
    for [Complete], zero for [No_fill], [None] for [Unresolved_exit]. *)
val opportunity_bp : label -> Q.t option

(** Every (latency, horizon) pair on the ladders, primary included, for one decision. The
    primary is the pair ({!primary_latency_ms}, {!primary_horizon_ms}); the rest are
    diagnostics reported beside it, never substituted for it. *)
val ladder
  :  clock
  -> feed
  -> additions:Ibit_cost.addition list
  -> decision_ms:int
  -> ((int * int) * (label, label_error) result) list

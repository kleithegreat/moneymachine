(** Astra Run 4 lead #1: Hyperliquid BTC order-flow toxicity (aggressive sweep against
    thin opposing depth that fails to refill) as a lead for US-executable [IBIT] (RTH) and
    Coinbase Derivatives [BIP].

    Pure library: no file, network or clock access. Parsers read one JSONL line at a time
    from either the recorder's [mmrec] channels or the pre-window Hyperliquid archive
    ([raw/<day>/<hour>/BTC.lz4] books and [fills_by_block/<day>/<hour>.jsonl.zst]). Every
    record, in every schema, passes the embargo guard first. Nothing here is judged: the
    evaluator is machinery for a frozen Phase 2 spec, exercised only on synthetic targets.
    Feasibility audit: audit/context/2026-12-15-hl-ibit-bip-feasibility.md. *)

(** {1 Embargo} *)

(** [2026-11-01T00:00:00Z] in ms since the epoch. *)
val embargo_ms : int

(** [Error] for any timestamp (ms) at or after {!embargo_ms}. *)
val embargo_check : int -> (unit, string) result

(** Whether a ["YYYYMMDD"] or ["YYYY-MM-DD"] day lies wholly before the embargo. False for
    anything unparsable, so callers can filter paths before opening a file. *)
val date_allowed : string -> bool

(** {1 Calendar} *)

(** Days since 1970-01-01 of a proleptic Gregorian date. *)
val days_of_civil : int -> int -> int -> int

val civil_of_days : int -> int * int * int

(** 0 = Sunday. *)
val weekday : int -> int

(** ["YYYYMMDD"] or ["YYYY-MM-DD"] to days. *)
val days_of_date : string -> int option

(** ["YYYY-MM-DDTHH:MM:SS[.fraction][Z]"], read as UTC. Sub-millisecond fractions round
    up, so a receipt is never moved earlier. *)
val ms_of_iso : string -> int option

(** UTC offset of US Eastern time at a UTC instant (US rules since 2007): [-4h] from the
    second Sunday of March 07:00 UTC to the first Sunday of November 06:00 UTC, else
    [-5h]. *)
val et_offset_ms : int -> int

(** ET calendar day (days since epoch) of a UTC instant. *)
val et_day : int -> int

(** ET minutes after local midnight. *)
val et_minute : int -> int

(** NYSE full closes dated before the embargo in 2026 (Good Friday, Memorial Day,
    Juneteenth, Independence Day observed, Labor Day), as ET days. Taken from the
    exchange's published calendar; re-verify before any judged use. *)
val nyse_2026_closed : int list

(** {1 Records} *)

type side =
  | Buy
  | Sell

type source =
  | Mmrec (** recorder line [{"recv","conn","msg"}]; receipt = our [recv] *)
  | Archive_book (** archive book line; receipt = the archiver's local [time] *)
  | Archive_fills (** [node_fills_by_block] line; receipt = the node's [local_time] *)

type trade =
  { coin : string
  ; px : float
  ; sz : float
  ; aggressor : side
  ; event_ms : int (** exchange time *)
  ; receipt_ms : int option (** [None] = never known *)
  ; tid : int
  ; tsource : source
  }

type level =
  { lpx : float
  ; lsz : float
  }

type book =
  { bcoin : string
  ; bevent_ms : int
  ; breceipt_ms : int option
  ; bids : level array (** best first, at most {!keep_levels} *)
  ; asks : level array
  ; bsource : source
  }

type record =
  | Trade of trade
  | Book of book

(** Levels kept per side: 5, the fast channel's depth and the feature's depth. *)
val keep_levels : int

type reject =
  | Embargoed of int (** the first offending timestamp; the whole line is dropped *)
  | Malformed of string
  | Ignored of string (** a valid line of no interest: other channel, event, ack *)

(** Recorder line. [trades] frames: [side] is read as the aggressor ([B] = buyer lifted
    the ask), which the audit cross-checks against the archive's [crossed] flag. Lines
    with only other coins give [Ok []]. *)
val parse_mmrec : coin:string -> string -> (record list, reject) result

(** Archive book line [{"time","ver_num","raw":{"channel":"l2Book","data":...}}]. *)
val parse_archive_book : coin:string -> string -> (record list, reject) result

(** Fills-by-block line. Only the taker fill ([crossed = true]) of each match is kept, so
    its [side] is the aggressor and each [tid] appears once per line. Every fill's time,
    of any coin, is embargo-checked. *)
val parse_fills_block : coin:string -> string -> (record list, reject) result

(** Dispatch on the line's top-level keys to one of the three parsers. *)
val parse_line : coin:string -> string -> (record list, reject) result

(** A fills line's [block_number] and [block_time], text as recorded; [None] on any other
    line. *)
val block_identity : string -> (string * string) option

(** [max(event, receipt) + lag]; [None] when the receipt is missing. *)
val known_ms : lag_ms:int -> record -> int option

(** Stable sort by known time, then event time; records never known are dropped. *)
val order_by_known : lag_ms:int -> record list -> record list

(** {1 Trade identity}

    One fill is identified by [(coin, event time, tid)], never by [tid] alone; its content
    is price, size and aggressor. Receipt time and source are neither: the same fill may
    reach us from two feeds. Copies are also indexed by [(coin, tid)], so one [tid] under
    two event times is a conflict, not two fills. Parsers keep every copy; {!ingest} and
    the detector share {!admit_trades}, so both deduplicate and report conflicts the same
    way. *)

type trade_key =
  { kcoin : string
  ; kevent_ms : int
  ; ktid : int
  }

type conflict_kind =
  | Content (** same identity, different price, size or aggressor *)
  | Event_time (** same coin and [tid] under two or more event times *)

(** Copies of one coin and [tid] that disagree: one copy of each distinct (event time,
    content), in the order first seen. [key] is the first copy's identity. *)
type conflict =
  { key : trade_key
  ; kind : conflict_kind
  ; copies : trade list
  }

val trade_key : trade -> trade_key

(** Coins and [tid]s seen so far, with each distinct (event time, content) passed for
    them: the earliest known copy of each. *)
type dedup

(** [reuse] lists composite identities documented as distinct fills sharing a [tid].
    Two copies of one coin and [tid] under different event times are both admitted only
    when both identities are listed; any other second event time is an [Event_time]
    conflict, and differing content at one identity is always a [Content] conflict.
    Documentation is applied before admission, so it never waives a conflict. *)
val new_dedup : ?reuse:trade_key list -> unit -> dedup

(** Number of (coin, tid) entries held. A table from {!new_dedup} is never evicted by
    time. The detector's own table keeps every identity whose event time is on the
    current or the previous UTC date and drops older ones at its UTC-midnight reset (see
    {!detector}); no shorter horizon is used, since a copy dropped too early could be
    readmitted and counted twice. *)
val dedup_size : dedup -> int

(** Whether a copy of this trade's identity (coin, event time, [tid]) is held. *)
val dedup_has : dedup -> trade -> bool

type admitted =
  { fresh : trade list (** first copy of a new identity whose copies all agree *)
  ; conflicted : trade list
    (** first copy of each content new to an identity that now has two or more contents
        (whether its earlier copies came in this batch or before) *)
  ; earlier : trade list
    (** exact repeats known earlier (max of event and receipt) than the copy kept from an
        earlier batch; they replace it as the kept copy *)
  ; repeats : int (** other copies matching an identity and content already seen *)
  ; conflicts : conflict list (** one per identity that gained a content in conflict *)
  }

(** Admit one batch (a line, or a known-time group). [fresh] and [conflicted] keep batch
    order; conflicts are recorded in [dedup] before any copy is dropped by a caller. *)
val admit_trades : dedup -> trade list -> admitted

(** {1 Ingest tally} *)

type tally =
  { mutable lines : int
  ; mutable records : int
  ; mutable embargoed : int
  ; mutable malformed : int
  ; mutable ignored : int
  ; mutable dup_tid : int (** copies matching a fill already passed on, dropped *)
  ; mutable conflicts : conflict list
    (** newest first, recorded before passing on: any entry invalidates the replay ({!replay_check}) *)
  }

val new_tally : unit -> tally

(** Parse one line of any schema and count it. Trades go through {!admit_trades}: exact
    repeats are dropped unless known earlier than the copy already passed (then passed on
    too, so the detector, which sees known order, keeps the earliest whatever order the
    sources are read in), and conflicting copies are recorded in the tally and then passed
    on, so the detector sees the conflict and blocks on it. *)
val ingest : coin:string -> tally -> dedup:dedup -> string -> record list

(** {!ingest} of an already parsed line. *)
val ingest_parsed : tally -> dedup:dedup -> (record list, reject) result -> record list

(** {1 Shock detector} *)

type config =
  { window_ms : int (** aggressive-flow window *)
  ; ratio_min : float (** |signed USD| / prior opposing top-5 USD depth *)
  ; min_usd : float (** minimum |signed aggressive USD| in the window *)
  ; imbalance_min : float
    (** aligned imbalance: (same - opposing)/(same + opposing) top-5 USD at the check *)
  ; refill_ms : int (** replenishment wait after the trigger *)
  ; refill_frac : float (** failed refill: opposing depth < frac x prior opposing depth *)
  ; stale_ms : int (** max age (known - event) of any book used *)
  ; cooldown_ms : int (** min spacing between emitted shocks *)
  ; lag_ms : int (** injected receipt lag *)
  }

(** 60 s window, ratio >= 1, >= $250k, imbalance >= 0.2, 5 s refill wait, refill < 0.8,
    stale 2 s, 15 min cooldown, no lag. Planning values, not calibrated on outcomes. *)
val default_config : config

val validate : config -> (unit, string) result

type shock =
  { decision_ms : int (** known time of the book that confirmed failed refill *)
  ; trigger_ms : int (** known time of the trade that crossed the thresholds *)
  ; sign : int (** +1 aggressive buying, -1 selling *)
  ; signed_usd : float
  ; ratio : float
  ; opp_prior_usd : float
  ; opp_now_usd : float
  ; imbalance_now : float
  ; mid : float (** source mid at the decision *)
  ; spread_bps : float
  }

type dtally =
  { mutable trades : int
  ; mutable books : int
  ; mutable never_known : int
  ; mutable out_of_order : int (** known earlier than an already-fed record: dropped *)
  ; mutable bad_book : int
    (** fewer than five levels on a side, crossed, or one of the best five levels not
        finite and positive or out of price order: dropped, so never a prior or a
        confirmation *)
  ; mutable bad_trade : int
    (** price or size not finite and positive, or [px * sz] overflows: dropped before
        deduplication, so never flow *)
  ; mutable stale_prior : int (** flow passed [min_usd] but no fresh prior book *)
  ; mutable candidates : int
  ; mutable refilled : int
    (** check depth not strictly below [refill_frac] of the prior, decided exactly on
        the decimal depths ({!depleted}): exactly 0.80 is refilled *)
  ; mutable not_aligned : int
  ; mutable no_check_book : int
    (** a pending check expired: its first confirmation book was stale, or none was
        known by [trigger + refill_ms + stale_ms] *)
  ; mutable pending_at_end : int
    (** a check still pending at {!finish} or at the UTC-midnight reset: dropped, apart
        from [no_check_book], since no check book could arrive in its day *)
  ; mutable cross_day_prior : int
    (** flow passed [min_usd] but the prior book's event or known time is on another UTC
        day than the trigger: no candidate *)
  ; mutable cross_day_check : int
    (** the first check book's event or known time is on another UTC day than the
        trigger: the check ends without a shock *)
  ; mutable day_resets : int (** UTC-midnight resets (groups known on a later UTC day) *)
  ; mutable shocks : int
  ; mutable groups : int (** complete known-time groups evaluated *)
  ; mutable dup_tid : int (** copies matching an identity's known content, dropped *)
  ; mutable dup_conflict : int
    (** copies that put an identity in conflict (new content for a known identity, or
        disagreeing copies of a new one): dropped. A copy admitted in an earlier group
        stays. *)
  ; mutable ambiguous : int
    (** flow passed [min_usd] while a conflicting duplicate was inside the window, or a
        conflict dropped a pending trigger *)
  ; mutable conflicts : conflict list
    (** newest first, recorded before dropping: any entry invalidates the replay ({!replay_check}) *)
  }

(** A streaming detector. Records are evaluated per {e known-time group}: all records with
    the same known time [k] (typically one fills block, whose fills share the node's
    receipt) form one observation. Within a group, books are applied first (a confirmation
    answers a trigger raised at least [refill_ms] earlier), then the group's trades enter
    the flow window together and the trigger is evaluated once, on the net flow of every
    trade known by [k]. Books with the same event time keep their source (arrival) order,
    never an order by content: the first eligible confirmation is the one received first.
    Trades inside a group are put in a canonical order (identity, then content), so their
    input order cannot change any result, and a group is evaluated only once it is
    complete. Counters cover completed groups only. Trades are deduplicated by identity
    (coin, event time, tid; spec §2.1) through {!admit_trades}, also when fed without
    {!ingest}; an identity whose copies disagree, or a [tid] seen under a second event
    time, is recorded in [conflicts], blocks
    triggers for one [window_ms] and drops a pending trigger, since the flow it contributes
    is unknown. A conflict that arrives after a confirmation cannot recall the shock: the
    replay is then invalid through {!replay_check}. The identity table lives as long as
    the detector, less identities older than the previous UTC date (see below).

    Within one known-time group, books are ordered as spec §2.1 orders records: event time,
    then source order. The first valid book known at or after [trigger + refill_ms] is the
    check, and its freshness is a requirement on that check, not a condition for being the
    check (§2.3: "first eligible check is definitive"; validity is what makes a book
    eligible). So a stale book ends the pending check even when a fresher valid book shares
    its known time, because the stale one has the earlier event time. Settled on the
    conservative side: a later book is never searched for a confirmation the first check
    did not give.

    UTC days: the detector resets itself at UTC midnight (§3.1), on known time. When a
    group is known on a later UTC day than the previous one, a pending check is dropped
    ([pending_at_end], [Open_at_end]) and the flow window, book history, warm-up,
    cooldown and conflict block start over, as with a fresh detector per UTC day of known
    time. Only deduplication carries over: identities with an event time on the previous
    UTC date or later are kept, older ones are dropped. As a narrowing guard, a prior or
    check book whose event or known time is on another UTC day than the trigger never
    confirms ([cross_day_prior], [cross_day_check]).
    Phase 2 spec §2.1-2.3. *)
type detector

(** How a check raised by a trigger ended. Each maps to one counter: [Confirmed] to
    [shocks], [Refilled] to [refilled], [Not_aligned] to [not_aligned], [Cross_day_check] to
    [cross_day_check], [Stale_check] (the first check book was stale) and
    [No_book_by_deadline] (no valid book known by
    [trigger + refill_ms + stale_ms]) to [no_check_book], [Cancelled_by_conflict] to the
    pending-trigger part of [ambiguous], and [Open_at_end] to [pending_at_end]. *)
type check_result =
  | Confirmed
  | Refilled
  | Not_aligned
  | Stale_check
  | Cross_day_check
  | No_book_by_deadline
  | Cancelled_by_conflict
  | Open_at_end

(** One trigger (a [candidates] increment) and its first check, for replay audits. Times
    are known ([_known_ms]) and exchange event ([_event_ms]) milliseconds. The prior is the
    book [b_0] the trigger's ratio used; the check is the first valid book known at or after
    [trigger_ms + refill_ms], absent when none was ([No_book_by_deadline],
    [Cancelled_by_conflict], [Open_at_end]). Observation only: recording it changes no
    shock or counter. *)
type trace =
  { trigger_ms : int (** the trigger group's known time [u] *)
  ; trigger_sign : int
  ; prior_known_ms : int
  ; prior_event_ms : int
  ; check_known_ms : int option
  ; check_event_ms : int option
  ; result : check_result
  }

(** [reuse] as in {!new_dedup}. *)
val detector : ?reuse:trade_key list -> config -> detector

(** Feed one record, in nondecreasing known order. A record known later than the open group
    completes it; the result is the shock that group confirmed, if any (its [decision_ms]
    is the group's known time, not the new record's). A record known before the open
    group, or at or before an already completed group, is counted [out_of_order] and
    dropped. *)
val step : detector -> record -> shock option

(** End of a chunk: evaluate the open group, if any, and return its shock. A pending
    check is kept. Afterwards records known at or before that group's time are
    [out_of_order]; later ones continue normally. *)
val flush : detector -> shock option

(** End of replay (end of stream or the spec's daily reset): {!flush}, then drop a check
    still pending and count it in [pending_at_end]. Records fed afterwards continue as after
    {!flush}, with no pending check. *)
val finish : detector -> shock option

(** Number of (coin, tid) entries the detector's identity table holds ({!dedup_size}). *)
val identities : detector -> int

val dtally : detector -> dtally

(** Every trigger whose check has ended so far, oldest first. A check still pending is not
    listed until it ends ({!finish} ends it as [Open_at_end]). *)
val traces : detector -> trace list

(** [order_by_known], [step] over all records, then {!finish}. *)
val detect : ?reuse:trade_key list -> config -> record list -> shock list * dtally

(** Exact sum of floats, rounded once and correctly at the end (Shewchuk's partials,
    with math.fsum's half-way correction): offsetting values cancel exactly in any order. The window flow is this sum of the trades still in
    the window. *)
val fsum : float list -> float

(** Exact sliding-window sum: add a value on push and its negation on eviction, each in
    O(partials). [total] is the correctly rounded exact sum of the values still added, so
    it depends only on the window's contents. If [finite] is false (an intermediate sum
    overflowed near [max_float]), rebuild with [of_list] from the window's values. *)
module Exact_sum : sig
  type t

  val empty : t
  val add : t -> float -> t
  val of_list : float list -> t
  val finite : t -> bool
  val total : t -> float
end

(** The detector's own eligibility rules, exported so that a replay can apply them
    without copying them. Using them changes nothing in the detector. *)

(** A trade enters the flow only if its price and size are finite and positive and their
    product is finite; others are counted in [bad_trade]. *)
val trade_ok : trade -> bool

(** Book eligibility apart from freshness: five valid levels per side, ordered toward
    the touch, uncrossed, with finite positive depth. *)
val book_valid : book -> bool

(** [(bid_usd, ask_usd)] over the best five levels of an eligible book, summed in the
    detector's order; [None] if not {!book_valid}. *)
val book_depth : book -> (float * float) option

(** [depleted cfg ~opp ~prior]: the check's opposite side [opp] confirms against the
    prior book's opposite side [prior] only if its depth is strictly below
    [cfg.refill_frac] of the prior depth; exactly the boundary is replenished. Depth is
    the best five levels' sum of price times size, decided exactly on decimals: each
    price, size and [refill_frac] is read as the shortest decimal that parses to the same
    float (the exchange's own string when it has at most 15 significant digits), then
    multiplied, summed and compared as exact rationals. No tolerance. *)
val depleted : config -> opp:level array -> prior:level array -> bool

(** {!detect} plus {!traces}: the same shocks and counters. *)
val detect_traced
  :  ?reuse:trade_key list
  -> config
  -> record list
  -> shock list * dtally * trace list

(** Phase 2 spec §3.4 (Gate 1A): a replay is valid only with no conflicting duplicate in
    either the ingest tally or the detector tally. [Error] lists them all, ingest first.
    Documented reuse is resolved before admission ({!new_dedup}), never here. *)
val replay_check : tally -> dtally -> (unit, conflict list) result

(** {1 Sessions and cadence} *)

type session =
  | Rth_equity of int list
  (** 09:30-16:00 ET on weekdays not in the given closed ET days; id = ET day *)
  | Weekly_24_5
  (** Sunday 18:00 ET to Friday 17:00 ET, daily break 17:00-18:00 ET; id = ET trade date
      (rolls at 18:00 ET) *)
  | Always (** 24x7; id = UTC day *)

(** The session containing an instant, as its id. *)
val session_id : session -> int -> int option

type cadence =
  { sessions_observed : int (** observed ids that are trading sessions *)
  ; n_shocks : int (** shocks inside an observed session *)
  ; outside : int (** shocks outside any observed session *)
  ; per_session : (int * int) list (** every observed session, zero counts included *)
  ; mean : float
  ; variance : float
  ; max : int
  ; sessions_with_shock : int
  ; n_eff_independent : float (** = n_shocks: upper bound *)
  ; n_eff_astra : float (** n_shocks / 1.5, Astra Run 4's inflation *)
  ; n_eff_session : float (** = sessions_with_shock: one draw per session *)
  }

(** [observed] are candidate ids (e.g. days with complete source coverage); ids that are not
    sessions (weekends, closures) are dropped. *)
val cadence : session -> observed:int list -> shock list -> cadence

(** {1 Paired point-in-time evaluator} *)

type quote =
  { q_event_ms : int
  ; q_receipt_ms : int option
  ; bid : float
  ; ask : float
  }

(** A public bar as a quote: known at [close_ms + delay_ms], at [close] widened by
    [half_spread_bps] each side, since bars carry no spread. *)
val quote_of_bar
  :  close_ms:int
  -> delay_ms:int
  -> half_spread_bps:float
  -> close:float
  -> quote

type direction =
  | Long_only (** IBIT long/flat *)
  | Long_short (** BIP both signs *)

type costs =
  { fee_bps_per_side : float
  ; fixed_usd_per_side : float
  ; notional_usd : float
  ; slippage_bps_per_side : float
  }

type eval_config =
  { session : session
  ; direction : direction
  ; latency_ms : int (** decision to order *)
  ; horizon_ms : int
  ; quote_stale_ms : int
  ; settle_ms : int (** exit quote must be known by exit + settle *)
  ; costs : costs
  ; min_coverage : float (** traded / in scope *)
  ; min_n_eff : float
  ; z_survive : float
  }

(** RTH, long-only, 0.5 s latency, 12 min horizon, 2 s stale, 1 s settle, 95% coverage,
    N_eff >= 50, z = 1.645, and E-key costs (2 bp slippage, $5,000 notional, no fee). *)
val ibit_eval_config : eval_config

type exclusion =
  | Out_of_session
  | Exit_outside_session
  | Short_not_allowed
  | Overlap
  | Missing_entry_quote
  | Stale_entry_quote
  | Missing_exit_quote
  | Stale_exit_quote
  | Bad_quote

(** Whether an exclusion counts against paired coverage (a data failure) rather than
    being out of scope by design. *)
val counts_against_coverage : exclusion -> bool

val exclusion_name : exclusion -> string

type result =
  { shock : shock
  ; day : int (** session id: the clustering block *)
  ; side_sign : int
  ; entry_ms : int
  ; exit_ms : int
  ; gross_mid_bps : float (** signed mid-to-mid *)
  ; cost_bps : float (** spread crossed + fees + slippage + fixed *)
  ; net_bps : float
  ; baseline_net_bps : float (** own-momentum baseline on the same opportunity *)
  ; paired_bps : float (** net - baseline *)
  }

type verdict =
  | Machinery_failure of string (** cannot test: coverage or data *)
  | Inconclusive_insufficient_n
  | Kill_no_signal (** mean gross <= 0: evidence against *)
  | Kill_cost_floor (** gross > 0 but net <= 0 *)
  | Kill_baseline (** net > 0 but no better than the baseline *)
  | Inconclusive_underpowered (** all positive, paired t < z *)
  | Survives_to_review

val verdict_name : verdict -> string

type evaluation =
  { n_shocks : int
  ; excluded : (exclusion * int) list
  ; n_in_scope : int
  ; n_traded : int
  ; coverage : float
  ; n_days : int
  ; mean_gross_bps : float
  ; mean_cost_bps : float
  ; mean_net_bps : float
  ; mean_paired_bps : float
  ; sd_paired_bps : float
  ; se_paired_bps : float option (** day-cluster robust *)
  ; n_eff : float (** n x iid variance / cluster variance, at most n *)
  ; mde_bps : float (** 2.80 x sd / sqrt n_eff *)
  ; verdict : verdict
  ; results : result list
  }

(** Strict receipt-time causality: a target quote is usable at [t] only if its event is
    [<= t] and it is known ([max(event, receipt)]) by [t] ([t + settle] for the exit). Entry
    at [decision + latency], buying the ask (selling the bid when short); exit
    [horizon] later at the opposite side. Both inside one session. *)
val evaluate : eval_config -> target:quote list -> shock list -> evaluation

(** Round-trip cost floor in bp for a given quoted spread (bp of mid) and cost model. *)
val cost_floor_bps : costs -> spread_bps:float -> float

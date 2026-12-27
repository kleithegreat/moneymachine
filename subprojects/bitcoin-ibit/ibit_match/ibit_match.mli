(** Historical IBIT association experiment (H-1, desktop registration 2026-12-16): the
    frozen B0 and B1 baselines (19D) and the replenishment-control matching (19E).

    Governing text: Phase 2 §6 and §7 (audit/context/2026-12-15-astra-p2-hl-ibit-bip.md)
    with H-1's overrides. Baselines are built on a one-second known-time grid from the
    BTC taker tape alone: B0 from [M60] and the trailing volatility [v], B1 from signed
    flow [F60]. Their candidate type carries no book, depth, ratio or depletion field, so
    no structural information can reach baseline selection. Replenished controls R come
    from a shadow selection over the registered detector's checked triggers, before any
    admission cap: first valid aligned check, 60-second cooldown, depletion ratio exactly
    0.80 labelled R.

    Matching (§6.6B, §7.3): admitted S events in decision order; candidates in the same
    ET session, block, direction and decision-time volatility bin; no reuse and no
    overlapping holding interval within a comparator; B0 and B1 take the nearest clock
    time, R takes the smallest H-1 distance among candidates inside the §7.3 calipers;
    the earlier control wins every tie. Nothing here takes an outcome, a quote or a
    return: matched lists cannot depend on targets. Pure, synthetic-only machinery.

    {2 Unresolved conventions}

    The registered text leaves these open. Each is a named choice here, never a silent
    one; the defaults are marked in {!registered}.
    - [s_overlap]: H-1 says "no overlap with S holdings". Default: every admitted S
      holding interval in the session ({!All_s_holdings}); §6.6B alone would only exclude
      the S event being matched ({!Own_holding}).
    - [shadow_anchor]: the 60-second shadow cooldown runs from the retained check's known
      time (default, as {!Hl_flow_shock}'s cooldown runs from emission) or from its trigger.
    - [policy_cooldown]: whether a qualifying sell-direction grid point consumes the
      15-minute policy cooldown (default all-sign, mirroring S, whose detector cooldown is
      all-sign before IBIT admission drops sells) or only buys do.
    - Candidate lists: every qualifying grid second is a candidate ("including
      non-admitted eligible candidates"); no episode thinning. Non-overlap and no reuse
      still separate matched controls by more than a holding interval.
    - Grid domain: only seconds inside a session's two admission blocks are evaluated.
    - Price freshness: a trade "in the preceding six seconds" is read as age
      [t - K <= 6 s], inclusive, the same convention as book age.
    - B1 validity: B1 needs only [F60]; a qualifying B1 second without a volatility bin is
      policy-eligible but unmatchable. Whether "common validity" also requires a valid
      price is open.
    - A shadow trigger whose definitive check is stale or misaligned does not start the
      cooldown ("retaining its first valid check"). *)

(** {1 BTC taker tape} *)

(** One taker trade at its known time: [usd = px * sz], [aggr] +1 for an aggressive buy,
    -1 for a sell. *)
type tick =
  { tk : int
  ; px : float
  ; usd : float
  ; aggr : int
  }

(** [None] when the trade is never known (missing receipt); receipts are never imputed. *)
val tick_of_trade : lag_ms:int -> Hl_flow_shock.trade -> tick option

(** Ticks known inside a declared span [\[lo, hi\]], sorted by known time (ties keep the
    canonical input order). The caller asserts the span is complete. *)
type tape

type tape_error =
  | Unsorted_tick of int (** index of the first tick known before its predecessor *)
  | Bad_tick of int (** nonfinite or nonpositive price or notional, or [aggr] not ±1 *)
  | Outside_span of int (** index of a tick known outside [\[lo, hi\]] *)
  | Bad_span (** [lo > hi], or [hi] at or after the embargo *)

val tape_error_name : tape_error -> string
val tape : lo:int -> hi:int -> tick list -> (tape, tape_error) result

(** {1 Point-in-time features} *)

(** Price freshness: 6,000 ms. *)
val price_max_age_ms : int

(** Signal window: 60,000 ms. *)
val window_ms : int

(** History a feature at [t] reads: [16 * 60 s + 6 s]. *)
val lookback_ms : int

(** Latest taker price known by [t] (the last of equal known times), if aged at most
    {!price_max_age_ms}. [None] also when [t] is not covered by the tape's span. *)
val price : tape -> int -> float option

(** [10^4 log(P(t)/P(t - 60 s))] in bp. *)
val m60 : tape -> int -> float option

(** Signed taker dollar flow over [(t - 60 s, t\]], summed exactly and rounded once
    ({!Hl_flow_shock.Exact_sum}): the detector's flow at [t] on the same trades, whatever
    the order of equal known times. *)
val f60 : tape -> int -> float

(** [F60 / A60]; [None] when no notional traded in the window. *)
val v60 : tape -> int -> float option

(** [sqrt (1/15 sum_{k=1..15} M60(t - 60k s)^2)] in bp, all 15 required. *)
val vol : tape -> int -> float option

(** [max v 1 bp]. *)
val vol_floor : float -> float

(** [floor (log2 (max v 1))], computed exactly from the binary exponent. *)
val vol_bin : float -> int

(** {1 Baseline grids (19D)} *)

type comparator =
  | B0
  | B1

val comparator_name : comparator -> string

(** B0: [|M60(t)| >= max(v(t), 1 bp)], sign of [M60]. B1: [|F60(t)| >= $3M], sign of
    [F60]. [bin] is the volatility bin at [t] (always present for B0). *)
type point =
  { t : int
  ; sign : Ibit_admit.sign
  ; bin : int option
  }

type grid_tally =
  { evaluated : int (** block seconds evaluated *)
  ; no_momentum : int (** B0: [M60(t)] unavailable *)
  ; no_vol : int (** B0: [v(t)] unavailable (warm-up or gaps) *)
  ; below_rule : int
  ; qualifying_up : int
  ; qualifying_down : int
  ; unbinned : int (** B1: qualifying without a volatility bin *)
  }

(** First and last instant the grid for an ET session needs from the tape: from
    [09:35 ET - 16 s - lookback_ms] (S and R triggers precede their decision by at most
    16 s) to the end of the PM block. *)
val required_span : int -> int * int

type grid_error = Tape_short of { day : int }

(** Every block second of one ET session, ascending. Only the tape is read. *)
val grid : comparator -> tape -> day:int -> (point list * grid_tally, grid_error) result

(** Frozen policy (§6.3, §6.6A): 15-minute cooldown over the grid points, then the same
    causal first-buy-per-block admission as S ({!Ibit_admit.admit}, cid = [t]). *)
type policy_cooldown =
  | All_sign
  | Buy_only

val policy_cooldown_ms : int

val policy
  :  policy_cooldown
  -> Ibit_admit.universe
  -> point list
  -> (Ibit_admit.report, Ibit_admit.input_error) result

(** {1 Structural checks and the shadow cohort (19E)} *)

(** One price level of a book side, as the exchange reports it (PR 19's
    [Hl_flow_shock.level]). *)
type level =
  { lpx : float
  ; lsz : float
  }

(** One detector trigger and its definitive first check, from the registered detector's
    check stage. [flow_usd] is [|F(u)|], [ratio] is [Q(u)], [opp_prior] and [opp_now] are the opposing
    side's levels, best first, at [b_0] and [b_1]; depth is the best five levels' USD. [fresh]: a structurally valid check known in [\[u+10 s, u+16 s\]]
    aged at most 6 s; [aligned]: its aligned imbalance is at least 0.20. *)
type structural =
  { sid : int
  ; u : int
  ; d : int
  ; ssign : Ibit_admit.sign
  ; flow_usd : float
  ; ratio : float
  ; opp_prior : level array
  ; opp_now : level array
  ; fresh : bool
  ; aligned : bool
  }

type label =
  | Depleted (** depth of [opp_now] < 0.80 depth of [opp_prior]: S-like *)
  | Replenished (** depth of [opp_now] >= 0.80 depth of [opp_prior], equality: R *)

(** Exact on the exchange's decimals, the same rule as PR 19's [Hl_flow_shock.depleted]:
    each price and size is read as the shortest decimal that parses to the same float,
    and the best-five depths and the 4/5 comparison are exact rationals, with no
    tolerance. Strictly below 0.80 is [Depleted]; exactly 0.80 is [Replenished], even
    where the float sums of an exactly-4/5 book land just below. *)
val label : structural -> label

val shadow_cooldown_ms : int

type anchor =
  | Anchor_check
  | Anchor_trigger

type shadow_drop =
  | Below_trigger (** [flow_usd < $3M] or [ratio < 16] *)
  | Suppressed (** inside the cooldown of a retained check *)
  | Not_fresh
  | Not_aligned

val shadow_drop_name : shadow_drop -> string

type shadow_error =
  | Shadow_unsorted of int (** [sid] of the first trigger known before its predecessor *)
  | Bad_structural of int (** nonfinite or nonpositive quantities, or [d <= u] *)

val shadow_error_name : shadow_error -> string

(** Retained checks of both signs and labels, and dropped triggers with their reason, both
    in trigger order. Input sorted by [u]. *)
val shadow
  :  anchor
  -> structural list
  -> ((structural * label) list * (structural * shadow_drop) list, shadow_error) result

(** {1 Matching} *)

type s_overlap =
  | All_s_holdings
  | Own_holding

type config =
  { s_overlap : s_overlap
  ; shadow_anchor : anchor
  ; policy_cooldown : policy_cooldown
  }

(** [All_s_holdings], [Anchor_check], [All_sign]. *)
val registered : config

(** Holding interval [\[t, t + 5 s + 12 min\]], closed: {!Ibit_admit}'s latest exit. *)
val holding_ms : int

(** Admission block length: 11,100,000 ms (185 minutes). *)
val block_ms : int

(** Source-only matching quantities of a structural event, normalized by
    [max(v(u), 1 bp)]: [lf = log |F(u)|], [lq = log Q(u)], [mom = s M60(u) / max(v(u),1)],
    [ret = 10^4 s log(P(d)/P(u)) / max(v(u),1)], and the volatility bin at [d]. *)
type sfeat =
  { flow : float (** [|F(u)|], kept raw for the exact factor-2 caliper *)
  ; q : float (** [Q(u)] *)
  ; lf : float
  ; lq : float
  ; mom : float
  ; ret : float
  ; dbin : int
  }

val structural_features : tape -> structural -> sfeat option

(** H-1 distance: sum of squared differences of [lf], [lq], [mom], [ret] and the clock
    difference over {!block_ms}. *)
val distance : sfeat -> int -> sfeat -> int -> float

(** §7.3 calipers: flow and ratio within a factor of 2 (compared exactly), momentum within
    1. *)
val within_calipers : sfeat -> sfeat -> bool

type side =
  | Earlier (** control decided before the S event *)
  | Later

type matched =
  { cid : int (** grid [t] for B0/B1, [sid] for R *)
  ; ctime : int
  ; side : side
  ; dist : float (** clock ms for B0/B1, H-1 distance for R *)
  }

(** Candidates surviving each successive filter. [within_calipers] equals
    [non_overlapping] for B0 and B1. *)
type funnel =
  { in_cell : int (** same ET session, block and direction *)
  ; in_bin : int (** same decision-time volatility bin *)
  ; unused : int
  ; non_overlapping : int
  ; within_calipers : int
  }

type stage =
  | Cell
  | Bin
  | Reuse
  | Overlap
  | Caliper

val stage_name : stage -> string

type unmatched =
  | S_unbinned (** the S event's own decision-time bin is unavailable *)
  | S_features_missing (** R only: other S matching quantities unavailable *)
  | Emptied_at of stage

val unmatched_name : unmatched -> string

type pairing =
  | Matched of matched
  | Unmatched of unmatched

type comparison =
  { pairing : pairing
  ; funnel : funnel
  }

type s_result =
  { s : structural
  ; date : int (** UTC date of the decision *)
  ; block : Ibit_admit.block
  ; b0 : comparison
  ; b1 : comparison
  ; r : comparison
  }

type counts =
  { matched : int
  ; earlier : int
  ; later : int
  ; unmatched : (unmatched * int) list (** every reason, zeros included *)
  }

type report =
  { results : s_result list (** in S decision order *)
  ; b0_counts : counts
  ; b1_counts : counts
  ; r_counts : counts
  ; support : Ibit_support.event list (** for {!Ibit_support.assess} *)
  }

type match_error =
  | Tape_short_for of int (** ET day *)
  | S_unsorted of int (** [sid] decided before its predecessor *)
  | Duplicate_sid of int
  | S_not_buy of int
  | S_not_depleted of int
  | S_outside_session of int (** decision not in a block of the given ET day *)
  | R_not_replenished of int
  | Point_outside_session of int (** grid point [t] not in a block of the given ET day *)

val match_error_name : match_error -> string

(** Match one ET session. [s]: its admitted S events, sorted by decision; [b0], [b1]: the
    comparators' grid points; [r]: the shadow's replenished checks (any order). *)
val match_session
  :  config
  -> tape
  -> day:int
  -> s:structural list
  -> b0:point list
  -> b1:point list
  -> r:structural list
  -> (report, match_error) result

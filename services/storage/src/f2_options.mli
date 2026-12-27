(** Astra Run 1 Phase 2 F2 (persistent options demand -> underlying): offline
    48-hour kill-test core.

    Implements the frozen specification in
    [audit/context/2026-12-15-astra-run1-phase2-f2.md]: OPRA condition-code buckets
    (section 1.1, Gate B), exact-touch signing (1.1), self-computed zero-rate
    Black-Scholes IV and delta (1.2), entry re-marking and the adversarial bounds
    [D_robust = max 0 (|D| - A - rho G)] (1.4), the realized pre-entry response
    [R_pre] (1.5), and Gates A, B and C (3.2).

    Units: [D], [G] and [A] are dollars of underlying delta; responses, costs and
    P&L are basis points of one-leg notional; [lambda] is bp per dollar. Times are
    nanoseconds. All quote lookups go through {!Alpaca_wire.Tape.prevailing}. *)

(** {1 Condition codes} *)

type bucket =
  | Single_auto (** [I]: candidate directional flow. *)
  | Single_iso (** [S]: candidate directional flow. *)
  | Single_other (** [a]-[e]: excluded from the signal, counted. *)
  | Complex_f_j (** [f]-[j]: rejected. *)
  | Complex_k_s (** [k]-[s]: rejected. *)
  | Canceled (** [A]-[G]: rejected. *)
  | Other (** Anything else, including empty or multi-character codes. *)
[@@deriving sexp_of, equal, compare]

val bucket_of_condition : string -> bucket
val all_buckets : bucket list

(** [Single_auto] and [Single_iso]. *)
val is_candidate : bucket -> bool

(** {1 Black-Scholes (zero rate, zero dividend)} *)

type right =
  | Call
  | Put
[@@deriving sexp_of, equal]

val norm_cdf : float -> float
val bs_price : right -> spot:float -> strike:float -> tau:float -> sigma:float -> float
val bs_delta : right -> spot:float -> strike:float -> tau:float -> sigma:float -> float

(** Bisection on [[1e-4, 5]]. [None] for nonpositive inputs or a price outside the
    no-arbitrage band [(intrinsic, upper bound)]. *)
val implied_vol
  :  right
  -> spot:float
  -> strike:float
  -> tau:float
  -> price:float
  -> float option

(** ACT/365 years. *)
val year_fraction : from_ns:int -> to_ns:int -> float

(** {1 Signing} *)

(** [+1] at the ask, [-1] at the bid, [0] otherwise or unless [0 < bid < ask]. *)
val touch_sign : bid:float -> ask:float -> price:float -> int

(** Frozen contract definition; the multiplier is an input, never inferred. *)
type contract =
  { symbol : string
  ; underlying : string
  ; strike : float
  ; expiry_ns : int
  ; right : right
  ; multiplier : float
  }
[@@deriving sexp_of]

type config =
  { max_quote_age_ns : int (** 1 s. *)
  ; shifts_ns : int list (** Timing stresses: [[-1 s; 0; +1 s]]. *)
  ; observe_ns : int (** 5 min. *)
  ; wait_ns : int (** 60 s from observation end to entry. *)
  ; hold_ns : int (** 5 min. *)
  ; cost_floor_bp : float (** 17.5: pessimistic round-trip cost. *)
  ; rho_primary : float (** 0.5: primary package-removal stress. *)
  ; min_alignment : float (** 0.99 *)
  ; intended_contracts : int (** 960 *)
  }
[@@deriving sexp_of]

val default_config : config

type feed

val feed_of_obs : Alpaca_wire.quote_obs list -> Alpaca_wire.trade_obs list -> feed

(** One OPRA trade after bucketing, signing and delta. *)
type classified =
  | Excluded of bucket
  | Trusted of
      { size : int
      ; sign : int
      ; iv : float
      ; delta : float (** At the trade. *)
      ; dollar_delta : float (** [D_i = q s m S Delta] at the trade. *)
      }
  | Ambiguous of
      { size : int
      ; iv : float option (** Kept for re-marking when solvable. *)
      ; reason : string
      }
[@@deriving sexp_of]

(** [classify cfg feed c t ~shift_ns ~decision_ns] matches [t] against the option
    quote and the underlying SIP quote prevailing at [t.exchange_ns + shift_ns],
    received by [decision_ns]. A candidate trade with a stale or missing quote, an
    off-touch price or an unsolvable IV is [Ambiguous]. *)
val classify
  :  config
  -> feed
  -> contract
  -> Alpaca_wire.trade_obs
  -> shift_ns:int
  -> decision_ns:int
  -> classified

(** {1 Windows} *)

type window =
  { t0 : int
  ; t1 : int (** Observation end. *)
  ; entry : int (** [E = t1 + wait]. *)
  ; exit_ : int (** [T = E + hold]. *)
  ; underlying : string
  ; etf : string
  }
[@@deriving sexp_of]

val make_window : config -> t0:int -> underlying:string -> etf:string -> window

type bucket_row =
  { count : int
  ; volume : int
  ; abs_dollar_delta : float
  ; bound_exposure : float (** [s m S |1|] where delta could not be computed. *)
  }
[@@deriving sexp_of]

(** Entry-marked demand under one timing alignment. *)
type marked =
  { shift_ns : int
  ; d : float (** Trusted [sum D_i(E)]. *)
  ; g : float (** Trusted [sum |D_i(E)|]. *)
  ; a : float (** Ambiguous [sum s m S_E |Delta_i(E)|], [1] for unknown deltas. *)
  ; d_base : float (** Baseline [sum q s m S_i Delta_i] at trade time. *)
  ; eligible_volume : int (** Candidate ([I]/[S]) contracts. *)
  ; aligned_volume : int (** Candidates with both quotes within the age limit. *)
  ; by_venue : ((string * bucket) * bucket_row) list
    (** Gate B rows keyed by option exchange [x]; deltas re-marked at [E]. *)
  }
[@@deriving sexp_of]

(** [None] without a valid underlying quote at [E]. Trades are those of the
    window's contracts with [t0 <= exchange_ns < t1], received by [E]. *)
val mark
  :  config
  -> feed
  -> contracts:contract list
  -> window
  -> shift_ns:int
  -> marked option

(** [max 0 (|D| - A - k rho G)] with [k = 2] when [reversal]. *)
val d_robust : ?reversal:bool -> rho:float -> marked -> float

(** [(|D| - A)+ / G]; [None] when [G = 0]. *)
val rho_kill : marked -> float option

(** {1 Responses (section 1.5)} *)

(** [R(x, y) = 1e4 ((S_y - S_x) / S_E - (B_y - B_x) / B_E)]. *)
val pair_response : config -> feed -> window -> int -> int -> float option

type responses =
  { r_obs : float (** [R(t0, t1)], unsigned. *)
  ; r_wait : float (** [R(t1, E)]. *)
  ; r_post : float (** [R(E, T)]. *)
  }
[@@deriving sexp_of]

val responses : config -> feed -> window -> responses option

(** [d (R(t0, t1) + R(t1, E))] with [d = sign D]. *)
val r_pre : direction:int -> responses -> float

(** [(lambda D_robust - max 0 R_pre)+]. *)
val r_remaining : lambda:float -> d_robust:float -> r_pre:float -> float

(** Round-trip crossed-touch cost of both equity legs, [10_000 * sum (half-spread /
    mid)] at [E] and [T], plus IBKR Pro Fixed on whole-share legs of [notional]. *)
val crossed_cost
  :  config
  -> feed
  -> window
  -> notional:float
  -> at_exit:int
  -> float option

(** {1 Gates} *)

type gate =
  { name : string
  ; passed : bool
  ; reasons : string list (** Failures; empty when passed. *)
  }
[@@deriving sexp_of]

(** One scheduled window under every timing alignment plus its responses. *)
type observed =
  { window : window
  ; by_shift : marked list (** One per [cfg.shifts_ns], nominal included. *)
  ; responses : responses option
  ; cost_entry : float option (** Entry-time estimate of the round trip. *)
  ; cost_observed : float option (** Entry and exit crossed touches. *)
  }

val observe
  :  config
  -> feed
  -> contracts:contract list
  -> notional:float
  -> window
  -> observed option

(** Gate A: zero 407, zero 405/413, zero disconnects or gaps, no backlog over the
    age limit, all [intended_contracts] subscribed, [>= 99%] candidate volume
    aligned, and no reversal under timing stress among windows with a primary
    directional view ([|D| > A + rho G] at nominal alignment). *)
val gate_a
  :  config
  -> opra:Alpaca_wire.Receipt_gate.stats
  -> sip:Alpaca_wire.Receipt_gate.stats
  -> subscribed:int
  -> observed list
  -> gate

type distribution =
  { overall : (bucket * bucket_row) list
  ; by_venue : ((string * bucket) * bucket_row) list
  ; by_underlying : ((string * bucket) * bucket_row) list
  }
[@@deriving sexp_of]

(** Gate B: the bucket distribution at nominal alignment (overall, by option
    exchange and by underlying), and the requirement that some window keep
    [|D| > A + 0.5 G] under every alignment. *)
val gate_b : config -> observed list -> gate * distribution

type calibration =
  { lambda_total : float
  ; lambda_post : float
  }
[@@deriving sexp_of]

(** Session-one zero-intercept coefficients, floored at zero. *)
val calibrate : config -> observed list -> calibration

type decision =
  { window : window
  ; direction : int (** Structural position; [0] when flat. *)
  ; j_hat : float
  ; base_direction : int
  ; structural_net : float
  ; baseline_net : float
  ; post_gross : float (** [direction * R(E, T)]. *)
  }
[@@deriving sexp_of]

(** Session-two decision for one window under frozen coefficients. *)
val decide : config -> calibration -> observed -> decision option

(** Gate C on session two: at least one qualifying opportunity, positive post-delay
    gross response, positive pessimistic net and positive incremental net versus
    the matched baseline. *)
val gate_c
  :  config
  -> session1:observed list
  -> session2:observed list
  -> gate * calibration * decision list

(** Checked decision boundary for the F3 reset ranking.

    [F3_reset] (subprojects/leveraged-etf/f3_reset.ml) is pure arithmetic: it ranks whatever
    fund list it is given. A roster missing one fund changes both the score and
    the stress radius, and can turn a failing comparison into a passing one
    (see the AAPD regression in f3_input_test.ml). This module is the only way
    to build a {!checked} roster, and the ranking entry points here accept
    nothing else, so incomplete, stale or ambiguous inputs are rejected before
    any score is computed.

    Sources: audit/context/2026-12-15-astra-run1-phase2-f3.md (sections 1-2)
    and audit/context/2026-12-15-f3-hours0-6-reconciliation.md (rows 1-7).
    Synthetic fixtures only; this module reads no files and no market data. *)

type issuer = F3_reset.issuer =
  | Graniteshares
  | Direxion

(** One fund of the frozen universe. *)
type roster_entry =
  { ticker : string
  ; issuer : issuer
  ; underlying : string
  ; lev : float (** signed target leverage *)
  }

(** The frozen 15-fund universe from the Hours 0-6 reconciliation, in its
    listed order. *)
val frozen_roster : roster_entry list

(** Underlyings derived from {!frozen_roster}, in first-appearance order. *)
val roster_underlyings : string list

(** The underlying count written in the reconciliation header ("15 funds, 6
    underlyings"). The rows list seven ({!roster_underlyings}). The
    discrepancy is reported by {!unresolved}, never resolved by dropping an
    underlying. *)
val header_underlying_count : int

type date =
  { year : int
  ; month : int
  ; day : int
  }

(** Seconds since the Unix epoch, UTC. *)
type instant = int

(** Where a swap amount came from. The same field means different things by
    issuer (reconciliation section 3), so only these pairs count as signed
    exposure:
    - GraniteShares: [Nport_val_usd] (notional + unrealized) and
      [Gs_daily_market_notional] (daily file "Market/Notional Value").
    - Direxion: [Nport_notional_amt] (signed current notional).

    Everything else is rejected: Direxion [Nport_val_usd] is fair value,
    GraniteShares [Nport_notional_amt] is inception notional, and Direxion's
    daily CSV [MarketValue] may be notional or fair value (unresolved
    first-capture check). Exposure is never inferred from fair value.

    Every swap amount of one fund must come from a single field, so two
    descriptions of the same swap book (for example GraniteShares N-PORT
    valUSD and the daily Market/Notional Value) are never added together.
    Several lines of one field (one per counterparty) are summed. *)
type swap_field =
  | Nport_val_usd
  | Nport_notional_amt
  | Gs_daily_market_notional
  | Dx_daily_market_value

type swap_amount =
  { field : swap_field
  ; amount : float (** USD, signed as the source reports it *)
  }

(** [as_of] is the close the holdings and net assets reflect; [effective] is
    the session they apply to (GraniteShares "Position Date"). A source whose
    date semantics are not verified (for example Direxion [TradeDate], D or
    D+1) must be passed as [Unverified_dating] rather than guessed. *)
type dating =
  | Dated of
      { as_of : date
      ; effective : date
      }
  | Unverified_dating of string

(** One fund row as received. Net assets and exposure share one [dating] and
    one [received] instant; a row combining sources with different dates must
    not be built. *)
type fund_input =
  { f_ticker : string
  ; f_issuer : issuer
  ; f_underlying : string
  ; f_lev : float
  ; net_assets : float (** prior-close net assets A_i0, USD *)
  ; direct_equity : float (** USD exposure held directly in the stock *)
  ; swaps : swap_amount list
  ; dating : dating
  ; received : instant option (** [None]: receipt time unknown *)
  }

(** Dollar ADV of one underlying. [adv_window_end] is the last session in
    its averaging window and must equal the decision's prior close. The
    window length is not fixed here; see {!note}. *)
type adv_input =
  { adv_underlying : string
  ; adv : float
  ; adv_window_end : date
  ; adv_received : instant option
  }

(** The 15:25 ET decision: its session, the prior close every row must
    reflect, and the decision instant every receipt must precede or equal. *)
type decision =
  { session : date
  ; prior_close : date
  ; at : instant
  }

(** Whether a date lies in the protected forward window [2026-11-01, 2027-01-31). *)
val in_protected_window : date -> bool

(** The decision at 15:25 America/New_York on [session] (US DST rule since 2007),
    as [at] seconds since the Unix epoch. [Error] with the reason {!check} would give
    as [invalid_decision]: an invalid or misordered date, a session before 2007, or a
    [prior_close, session] span that meets the protected window. *)
val decision_at_1525_et : session:date -> prior_close:date -> (decision, string) result

type field_problem =
  | Fair_value (** Direxion N-PORT valUSD *)
  | Inception_notional (** GraniteShares N-PORT notionalAmt *)
  | Unresolved_semantics (** Direxion daily MarketValue *)
  | Other_issuer_field (** a daily-file field of the other issuer *)

type issue =
  | Invalid_decision of string
  | Unknown_ticker of string
  | Duplicate_ticker of string
  | Missing_fund of string
  | Wrong_issuer of
      { ticker : string
      ; expected : issuer
      ; got : issuer
      }
  | Wrong_underlying of
      { ticker : string
      ; expected : string
      ; got : string
      }
  | Wrong_leverage of
      { ticker : string
      ; expected : float
      ; got : float
      }
  | Invalid_net_assets of
      { ticker : string
      ; value : float
      }
  | Invalid_amount of
      { ticker : string
      ; value : float
      }
  | Rejected_exposure_field of
      { ticker : string
      ; field : swap_field
      ; problem : field_problem
      }
  | Mixed_exposure_fields of
      { ticker : string
      ; fields : swap_field list
      }
  | Exposure_sign_mismatch of
      { ticker : string
      ; lev : float
      ; exposure : float
      }
  | Unverified_dates of
      { ticker : string
      ; note : string
      }
  | Invalid_date of
      { ticker : string
      ; date : date
      }
  | As_of_mismatch of
      { ticker : string
      ; as_of : date
      ; expected : date
      }
  | Effective_mismatch of
      { ticker : string
      ; effective : date
      ; expected : date
      }
  | Unknown_receipt of string
  | Received_after_decision of
      { subject : string
      ; received : instant
      ; decision : instant
      }
  | Unknown_adv_underlying of string
  | Duplicate_adv of string
  | Missing_adv of string
  | Invalid_adv of
      { underlying : string
      ; value : float
      }
  | Adv_window_mismatch of
      { underlying : string
      ; window_end : date
      ; expected : date
      }
  | Invalid_adv_error of
      { underlying : string
      ; value : float
      }
  | Unknown_adv_error of string
  | Duplicate_adv_error of string

(** Known gaps carried with a checked roster for human review. *)
type note =
  | Header_underlying_count_mismatch of
      { header : int
      ; rows : int
      ; underlyings : string list
      }
  | Adv_window_length_unspecified
  (** Only the ADV window's end is checked; its length is not yet defined. *)

(** Read-only record of one fund in a checked roster. It exists only after
    every identity, exposure-field, dating and receipt check has passed, so
    [cf_as_of] is the decision's prior close, [cf_effective] its session and
    [cf_received] at or before the decision. Amounts carry their rounding bound
    ({!F3_guard.t}); [.value] is the float. *)
type checked_fund = private
  { cf_ticker : string
  ; cf_issuer : issuer
  ; cf_underlying : string
  ; cf_lev : float (** signed target leverage, from the frozen roster *)
  ; cf_net_assets : F3_guard.t (** prior-close net assets A_i0, USD *)
  ; cf_exposure : F3_guard.t
    (** E_i0 = direct equity + swap amounts of the one accepted field *)
  ; cf_exposure_field : swap_field option (** [None]: direct equity only *)
  ; cf_as_of : date
  ; cf_effective : date
  ; cf_received : instant
  }

(** Read-only record of one underlying's dollar ADV in a checked roster. Its
    window ends at the decision's prior close; the window length is still
    unresolved ({!Adv_window_length_unspecified}). *)
type checked_adv = private
  { ca_underlying : string
  ; ca_dollar_adv : F3_guard.t
  ; ca_window_end : date
  ; ca_received : instant
  }

type checked

(** Every issue is reported, sorted by {!issue_to_tsv}, so the result does not
    depend on input order. [Ok] only when there are none.

    The decision itself must be the one {!decision_at_1525_et} builds: [at]
    exactly 15:25 ET on [session], and its [prior_close, session] span clear of the protected
    window. Otherwise each problem is an [invalid_decision] issue, so a decision
    dated a day late cannot admit rows received after the real 15:25 ET.

    [adv_errors] gives, per underlying, an absolute bound on the distance
    between the ADV float and the exact ADV it stands for, for example the
    rounding bound of a mean of daily dollar volumes ({!F3_guard.mean}). It is
    added to the conversion bound of the float itself. Without an entry an ADV
    carries only that conversion bound, which understates the error of a
    computed mean and can let a near-tie read as strict. Each bound must be
    finite and nonnegative, and leave the ADV bounded away from zero once
    added ({!F3_guard.away_from_zero}; [invalid_adv_error]), so scoring never
    raises. It must also name an underlying with an ADV row
    ([unknown_adv_error]) and appear once ([duplicate_adv_error]). A positive
    ADV or net assets too small to be bounded away from zero (a subnormal) is
    [invalid_adv] or [invalid_net_assets]. *)
val check
  :  ?adv_errors:(string * float) list
  -> decision
  -> fund_input list
  -> adv_input list
  -> (checked, issue list) result

val unresolved : checked -> note list

(** The decision the roster was checked against. *)
val decision_of : checked -> decision

(** 15:45 ET, the second observation (Phase 2 section 1.2): the last instant at
    which the late return and any flow innovation may have become known. The
    roster itself must be known by [decision.at], 15:25. *)
val second_mark : decision -> instant

(** Stable machine-readable code, e.g. ["missing_fund"]. *)
val issue_code : issue -> string

(** [code \t subject \t detail], one line, floats printed with %.17g. *)
val issue_to_tsv : issue -> string

val note_to_tsv : note -> string

(** {2 Read-only access}

    Every accessor below takes a {!checked} roster, so nothing reaches the
    stress path without passing {!check}. Each raises [Invalid_argument] for a
    ticker or underlying outside the roster. *)

val fund : checked -> string -> checked_fund
val adv_of : checked -> string -> checked_adv

(** The funds of one underlying, in roster order. *)
val funds_of : checked -> string -> checked_fund list

(** [(fund c ticker).cf_net_assets.value]: checked AUM A_i0 in USD. *)
val net_assets : checked -> string -> float

(** [(adv_of c underlying).ca_dollar_adv.value]: checked dollar ADV. *)
val dollar_adv : checked -> string -> float

(** Actual starting exposure ratio E_i0 / A_i0 of a checked fund. *)
val beta0 : checked -> string -> float

(** {2 Scores}

    The float versions call [F3_reset] unchanged. The [_guarded] versions
    perform the same operations in the same order, so their [.value] equals the
    float version bit for bit, and add a rigorous rounding bound that treats
    every amount, return and the 1% shock fraction as converted from decimal.
    None of them adds AP-flow innovations (dM = dF = dK = 0). *)

(** [F3_reset.delta_s] over every roster fund of [underlying], summed in roster
    order, with no innovations. Raises [Invalid_argument] for an underlying
    outside the roster or a non-finite return. *)
val delta_s : checked -> string -> r_a:float -> r_late:float -> float

(** [F3_reset.stress_radius] over every roster fund of [underlying]. *)
val stress_radius : checked -> string -> float

(** [F3_reset.naive], the unchanged L(L-1) baseline, over every roster fund of
    [underlying]. *)
val naive : checked -> string -> r_late:float -> float

val delta_s_guarded : checked -> string -> r_a:float -> r_late:float -> F3_guard.t
val stress_radius_guarded : checked -> string -> F3_guard.t
val naive_guarded : checked -> string -> r_late:float -> F3_guard.t

(** [r_a]: prior close to 15:25. [r_late]: 15:25 to 15:45. A leg does not say
    when its returns were known; [F3_stress.of_checked] takes that separately and
    resolves no execution without it. *)
type leg =
  { leg_underlying : string
  ; r_a : float
  ; r_late : float
  }

(** Worst-case structural gap (dS_X - dS_Y) - (J_X + J_Y) over every
    independent +/-1% AUM adverse flow, with its rounding bound. Raises
    [Invalid_argument] when both legs name one underlying. *)
val rank_gap : checked -> x:leg -> y:leg -> F3_guard.t

(** X above Y survives iff {!rank_gap} is {!F3_guard.Positive}: the exact gap
    is positive. An exact tie, which a raw float [>] can pass on a rounding
    residue, fails. *)
val rank_survives : checked -> x:leg -> y:leg -> bool

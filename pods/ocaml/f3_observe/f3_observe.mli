(** One scheduled F3 observation from versioned records to positions.

    The order is fixed: issuer files and daily bars through {!F3_pit.check} at
    15:25 ET, then corporate actions, quotes, ETF trades and execution answers,
    then {!F3_select.decide}. A record received after its cutoff never affects
    the result (tested by rewriting every such record). Cutoffs:

    - holdings, AUM, volume, closes and corporate actions: 15:25 ET;
    - prices, ETF trades and execution answers: the observation that uses them,
      15:25 for the first and 15:45 for the second.

    This module has no field for a price after 15:45 and computes no return, so
    it cannot read an outcome.

    Nothing is imputed. A missing input refuses or holds the session, which
    stays in the count of scheduled observations and out of the count of
    checked ones. Synthetic fixtures only; no file or network access. *)

type date = F3_input.date
type instant = F3_input.instant

(** [at]: event time. [received]: when we had it, [None] if unknown (then it
    is never used). *)
type 'a stamped =
  { at : instant
  ; received : instant option
  ; value : 'a
  }

type bar =
  { b_underlying : string
  ; b_session : date
  ; close : float
  ; dollar_volume : float
  }

type quote =
  { q_underlying : string
  ; q_price : float
  }

(** What one record of the trade feed says. *)
type report =
  | New
  | Correction_of of string (** replaces the trade with this identity *)
  | Cancellation_of of string

(** [t_id] is a normalized trade identity: the caller builds it so that no two
    different trades of one session share it (venue and ticker included where
    the feed numbers trades per venue or per ticker), and so that every report
    of one trade carries the same one. For a correction or cancellation [at] is
    the time of that report. *)
type trade =
  { t_id : string
  ; t_report : report
  ; t_ticker : string
  ; t_price : float
  ; t_shares : float
  }

(** Effective before the open of the session. Splits are [new_shares] for
    [old_shares]. *)
type action =
  | Underlying_split of
      { underlying : string
      ; new_shares : int
      ; old_shares : int
      }
  | Cash_dividend of
      { underlying : string
      ; usd : float
      }
  | Fund_split of
      { ticker : string
      ; new_shares : int
      ; old_shares : int
      }

(** The complete list of actions effective on one session. An empty list is a
    statement that there are none; a missing snapshot holds the session,
    because an unadjusted split enters only the structural score, through
    [1 + R_a], and would look like a disagreement. *)
type actions =
  { a_session : date
  ; items : action list
  }

type execution =
  { e_underlying : string
  ; halted : bool
  ; shortable : bool
  }

(** Trades are counted once per identity. An exact repeat (same time, ticker,
    price and size) is one trade, known from its first receipt. Everything else
    that revises a trade holds the session: a correction, a cancellation, or a
    second report of an identity with other content. Applying a revision would
    need an unregistered choice, because the registered late flow is
    [F_hat(15:45) - F_hat(15:25)] and a revision received between the two marks
    is not a flow of that interval. A report received after 15:45 changes
    nothing. A revision with no receipt time holds if it is dated by 15:45. *)
type archive =
  { files : F3_issuer.version list
  ; bars : bar stamped list
  ; actions : actions stamped list
  ; quotes : quote stamped list
  ; trades : trade stamped list
  ; execution : execution stamped list
  }

(** Flow innovation used by the structural score (section 1.3). The proxy is
    premium-signed ETF turnover, not creations. *)
type flow =
  | Zero_flow
  | Turnover_proxy (** F_hat(15:45) - F_hat(15:25), as registered *)
  | Scaled_proxy of float
  (** that times a fraction: what remains if only this much of the proxy is
      real creation or redemption *)

type config =
  { conventions : F3_issuer.conventions
  ; flow : flow
  ; adv_sessions : int (** ADV window length; unregistered, no default *)
  ; quote_max_age : int (** seconds; unregistered, no default *)
  ; execution_max_age : int
    (** seconds before 15:45 a borrow or halt answer still counts;
        unregistered, no default *)
  ; contract : F3_select.contract
  }

type hold =
  | No_action_snapshot
  | Conflicting of string (** two different values with the latest receipt *)
  | Ambiguous_action of string
  (** a split and a dividend, or two splits, on one name in one session *)
  | Missing_close of string
  | Missing_quote of
      { underlying : string
      ; mark : string (** ["15:25"] or ["15:45"] *)
      }
  | Stale_quote of
      { underlying : string
      ; mark : string
      ; age : int
      }
  | No_trade_feed (** no ETF trade at all, while the proxy is in use *)
  | Unpriced_trade of string (** a trade before the first underlying quote *)
  | Unsupported_trade of
      { ticker : string
      ; problem : string
        (** ["no_identity"], ["price_or_size"], ["reused_identity"],
            ["correction"] or ["cancellation"] *)
      }
  (** while the proxy is in use: a report that could change the flow in a way
      this module does not resolve; see {!archive} *)
  | No_execution_answer of string
  | Stale_execution of
      { underlying : string
      ; age : int
      }
  | Selection of F3_select.hold

type stage =
  | Unreadable of string list
  (** {!F3_issuer.records} errors in a version received by 15:25 (or untimed)
      that could describe the prior close; an unreadable older or later
      version changes nothing *)
  | Refused of F3_pit.failure
  | Held of hold list
  | Decided of F3_select.decision

type scored =
  { checked : F3_input.checked
  ; pit : F3_pit.selection
  ; returns : F3_input.leg list
  ; innovations : (string * F3_reset.innovation) list (** every fund *)
  ; legs : F3_stress.scored list
  ; markets : F3_select.market list
  }

type t =
  { session : date
  ; config : config
  ; stage : stage
  ; inputs : (F3_input.checked * F3_pit.selection) option
    (** present once the 15:25 inputs checked, also for a held session *)
  ; scored : scored option (** present for [Decided] and for a [Selection] hold *)
  }

(** [Error] for a session or window {!F3_input.decision_at_1525_et} refuses
    (which includes the protected window), or a non-positive window, age or
    scale. *)
val observe
  :  config
  -> F3_issuer.calendar
  -> session:date
  -> archive
  -> (t, string) result

(** The same session as a {!F3_feasibility} observation, so its reasons and
    denominators apply unchanged. *)
val to_feasibility : F3_feasibility.phase -> t -> F3_feasibility.observation

(** Radius of a stock's structural score when each fund's exposure ratio may be
    off by [error] (in units of net assets), independently:
    [sum A |L - 1| |1 + R_a| |r_late| error / ADV]. *)
val exposure_radius : scored -> error:float -> string -> F3_guard.t

(** 15:45 ET on a decision's session. *)
val second_mark : F3_input.decision -> instant

val hold_code : hold -> string
val hold_to_tsv : hold -> string
val flow_code : flow -> string

(** ["unreadable"], ["refused"], ["held"], ["decided"]. *)
val stage_code : stage -> string

(** Stable full text of an observation's inputs, scores and positions, for
    comparing two runs. *)
val to_tsv : t -> string list

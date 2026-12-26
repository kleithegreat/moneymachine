(** Counts over a set of scheduled F3 observations. No threshold is applied and
    no verdict is given; {!F3_power} holds the arithmetic on these counts.

    Four populations stay apart: every {e scheduled} session, those whose 15:25
    inputs {e checked}, those {e decided} (prices, actions, trades and execution
    answers also present, no tie), and among the decided those that differ. *)

type count = F3_select.count =
  { num : int
  ; den : int
  }

type summary =
  { scheduled : int
  ; checked : int
  ; decided : int
  ; stopped : (string * int) list
    (** sessions per reason among those not decided; a session can carry
        several, so these do not add up to [scheduled - decided] *)
  ; executable : int (** decided sessions with different positions *)
  ; abstained : int
    (** of [executable], those created only by {!F3_select.Flat_unless_robust} *)
  ; robust : int (** those whose selection also survives the 1% box *)
  ; robust_books : int
    (** decided sessions with a structural book that trades and survives the
        1% box, whether or not the naive book differs *)
  ; kinds : (string * int) list (** executable, by {!F3_select.kind} *)
  ; pairs_scheduled : int (** scheduled sessions times the contract's pairs *)
  ; pairs_differing : int (** {!F3_select.disagreement} [differing_pairs] *)
  ; q_rank : count (** over all pairs of stocks in decided sessions *)
  ; q_sign : count (** over all stocks in decided sessions *)
  ; reversed_same_positions : int
    (** decided sessions with a rank reversal and identical positions *)
  ; fixed_by_exposure : (float * int) list
    (** per exposure error (units of net assets): decided sessions whose
        structural book no such error changes, whatever its direction *)
  ; robust_with_exposure : (float * int) list
    (** and executable sessions that survive the 1% flow box and that error
        together *)
  ; reach_above_shock : int
    (** decided sessions where some stock's {!F3_select.zero_flow_reach}
        exceeds 1%: without flows no other session can be robust *)
  ; flow_over_assets : float list
    (** sorted; |flow innovation| / net assets for every fund and decided
        session, from which quantiles are read *)
  }

(** All observations must share one contract; raises [Invalid_argument]
    otherwise. The result does not depend on their order. *)
val summarize : exposure_errors:float list -> F3_observe.t list -> summary

(** Nearest-rank quantile of a sorted list; [nan] when empty. *)
val quantile : float list -> float -> float

(** Net P&L of one book in basis points of one leg's notional:
    [sum shares * price * return / leg_usd] less [cost_bp] per pair, the
    registration's round-trip convention (both legs charged on one leg's
    notional). [returns] must name every held stock. Synthetic worlds only
    supply [returns]; no real return is read anywhere in this repository. *)
val pnl_bp
  :  cost_bp:float
  -> F3_select.contract
  -> F3_select.market list
  -> returns:(string * float) list
  -> F3_stress.positions
  -> float

val to_json : summary -> Yojson.Safe.t

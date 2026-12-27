(** Offline comparison of the F3 flow proxy with daily share counts.

    Phase 2 section 1.3 counts premium-signed ETF turnover as creations. The
    only public record of real creations is the daily change in shares
    outstanding, published after the close. This module compares the two, one
    row per fund and session, and never assumes that turnover is flow.

    Conventions:
    - Everything is a fraction of the shares outstanding before the session,
      after any split. [c]: change in shares. [x]: the proxy's signed shares.
    - Sessions are cut in half by date. The date lag, the scale of the proxy and
      both regressions are fitted on the first half and judged on the second.
    - Bounds are one-sided 95%, clustered by calendar week, because funds share
      days and flows persist.
    - A count published for session [t] may hold orders of [t] or of [t - 1].
      The first half picks lag 0 or 1. Later creations are reported but cannot
      help F3, whose reset uses the flow of the same day.
    - A fault in the file holds the comparison. Dropping only the faulty rows
      would select against splits and busy days.

    The verdict is about daily totals. F3 uses the flow from 15:25 to 15:45,
    whose true value no daily count shows. Errors in the rest of the day can
    hide an accurate late proxy or cancel its errors, so neither a rejection nor
    a survival carries over to F3 without a further assumption: that, relative
    to the true flow, the proxy's squared error in the late window is at least
    (for a rejection) or at most (for a survival) that of the whole day. Nothing
    here tests it. {!F3_flow_sim.split_day} plants the counterexamples.

    The thresholds in {!provisional} are proposals, not registered rules. *)

(** Days since 1970-01-01. *)
type day = int

val day_of_string : string -> (day, string) result
val string_of_day : day -> string

type row =
  { date : day
  ; ticker : string
  ; lev : float
  ; shares : float option (** outstanding after the session, as published; [None]: gap *)
  ; known : day (** date the count was published *)
  ; split : float (** new shares per old, effective before the open; 1 if none *)
  ; distribution : float (** USD per share, ex-date on this session *)
  ; nav : float (** at this session's close *)
  ; nav_base : float (** the per-share NAV the proxy was measured from *)
  ; under_return : float (** the stock's return over the session *)
  ; volume : float (** ETF shares traded *)
  ; signed : float (** the registered [q_hat] over the whole session, in shares *)
  }

(** First line of {!read}'s format, tab separated. *)
val header : string

(** Strict. Refuses the whole text for a malformed field, a date or publication
    date inside [2026-11-01, 2027-01-31), a count published before its session,
    or [signed] above [volume]. An empty [shares] is a gap. *)
val read : string -> (row list, string) result

val to_text : row list -> string

type fault =
  | Split_mismatch of string (** NAV moved as if by a split the row does not declare *)
  | Base_mismatch of string (** the proxy was not measured from the prior close's NAV *)
  | Repeated_nav of string (** NAV unchanged although the stock moved over 0.5% *)
  | Changed_leverage of string

val fault_name : fault -> string

type bound =
  { estimate : float
  ; lower : float
  ; upper : float
  }

type limits =
  { min_weeks : int (** judged weeks *)
  ; min_each : int (** judged creation days, and redemption days *)
  ; min_gain : float
    (** least share of the baseline's squared error a scaled proxy must remove *)
  }

(** 10 weeks, 20 days each, 10%. *)
val provisional : limits

type measures =
  { rows : int (** judged fund-days *)
  ; weeks : int
  ; lag : int
  ; creations : int
  ; redemptions : int
  ; unchanged : int
  ; sign : bound option
    (** balanced sign accuracy: the mean of the accuracy on creation days and on
        redemption days, so always answering "creation" scores one half *)
  ; size_ratio : float (** median [|x|] over median nonzero [|c|] *)
  ; scale : float (** shares created per signed share, first half *)
  ; skill : bound
    (** share of [sum c^2] removed by taking the proxy at face value. Negative:
        assuming no flow at all is better. *)
  ; gain : bound
    (** share of the baseline's squared error removed by adding the scaled proxy.
        Baseline: constant, [L (L - 1) r], [L r] and the previous change. *)
  ; within_none : float (** fund-days with [|c| <= 1%], as if no flow *)
  ; within_proxy : float (** fund-days with [|c - x| <= 1%] *)
  ; later : float list (** correlation of [x] with [c] 0 to 5 sessions later, all rows *)
  }

type registered =
  | Worse_than_no_flow (** upper bound of [skill] below 0 *)
  | Better_than_no_flow (** lower bound of [skill] above 0 and of [sign] above 1/2 *)
  | Size_not_shown

type information =
  | None_worth_using (** upper bound of [gain] below [min_gain] *)
  | Some_information (** lower bound of [gain] above 0 *)
  | Information_not_shown

type outcome =
  | Held of fault list
  | Too_little of measures
  | Judged of measures * registered * information

type report =
  { funds : int
  ; sessions : int
  ; gaps : int (** fund-days without two consecutive counts *)
  ; revisions : int (** earlier versions of a count, replaced by the last *)
  ; median_delay : int (** days from session to publication *)
  ; outcome : outcome
  }

(** 95% quantile of Student's t, within 0.2% from 4 degrees of freedom. *)
val t95 : int -> float

(** [checks:false] skips the fault checks, to measure what a fault does. *)
val compare_rows : ?checks:bool -> limits -> row list -> (report, string) result

val outcome_name : outcome -> string

(** What a verdict does not say. Printed with every one. *)
val scope : string

val to_json : limits -> report -> Yojson.Safe.t
val render : limits -> report -> string list

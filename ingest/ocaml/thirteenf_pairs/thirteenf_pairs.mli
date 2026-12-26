(** Paired-denominator diagnostics for the Rank 3 13F disclosure cascade
    (audit/context/2026-12-15-astra-run3-nonkalshi.md, Rank 3 and its conditional selection).

    The preliminary screen there reports summer 2025 adjusted breadth at 54.46% and raw breadth at 54.77% "of"
    1,111 decisions. No integer count out of 1,111 rounds to 54.77% ({!consistent_numerators}), so the two arms
    cannot have shared that denominator. This module makes that mistake unrepresentable: it builds one set of
    issuer decisions from disclosures, once, before any arm is consulted, and scores two arms only when each
    gives exactly one prediction for every decision ({!pair}).

    It decides no research question. The caller supplies the manager families as known at each instant
    ({!families}), the CUSIP to issuer mapping,
    each disclosure's direction, the breadth threshold and the windows; nothing here is tuned or defaulted.

    {b Votes.} Breadth counts independent families, never rows or CUSIPs: a manager's rows for one issuer make one
    manager vote, and a family's managers make one family vote. A vote is up, down or zero when every row (or
    manager) agrees, and split otherwise; zero and split votes are counted, never dropped, and add nothing to the
    net. Amendments never vote: they are reported ({!event_flag}) and never backdated.

    {b Clocks.} [Known_at] orders disclosures by {!Thirteenf.availability}; [Filing_day] by EDGAR filing date
    alone. Each decision carries a {!timing}, and {!pair} reports one stratum per timing with no total across
    them, so a filing-day or interval-dated count never joins the count of decisions known at their time. *)

type direction =
  | Increase
  | Decrease
  | Unchanged

(** One manager's change in one CUSIP, attributed to the filing that disclosed it. The caller computes
    [direction] against the manager's prior holdings (a position closed to zero is a [Decrease] attributed to the
    filing that omits it) and maps [cusip] to [issuer] as that mapping was known; [None] is unmapped. *)
type disclosure =
  { sub : Thirteenf.submission
  ; cusip : string
  ; issuer : string option
  ; direction : direction
  }

type clock =
  | Known_at (** each filing's availability interval, as {!Thirteenf} derived it *)
  | Filing_day
  (** the EDGAR filing date alone, as its day number times 86,400 (UTC midnight of that date, a date label and
        not an instant): a separate stratum, never known-at *)

(** Times are UTC seconds on [Known_at], so a span is elapsed time; on [Filing_day] they are date labels, so
    [n * 86400] is exactly [n] calendar days across daylight-saving changes. A decision is the first time the net
    family breadth reaches [threshold] in absolute value; it counts only if that time lies in
    [[decide_from, decide_until]]. Its outcome is the net vote of the families with nothing of the issuer
    (original or amendment) possibly known at the decision, each voting from its original disclosures in
    [(t, t + outcome_span]]. A disclosure certainly after the window ([lo > t + outcome_span]) is never read, so
    it cannot erase an in-window vote; one whose interval straddles the window's end makes the outcome
    [Uncertain].

    {b Invariance.} Adding filings that cannot have been known by [t] (their [lo > t]) changes no decision field
    ([decided_at], [side], [timing], [breadth], [rows], [cusips], [managers]); adding filings certainly after the
    window also leaves [outcome] and [outcome_votes] unchanged. Family knowledge enters only through the
    {!families} lookup at the decision instant, so a link, split or label first known after [t] changes no
    decision or outcome field either. Only [Late_amendment] and [Later_crossing_suppressed], which describe later
    filings by definition, may change. *)
type config =
  { clock : clock
  ; threshold : int
  ; decide_from : int
  ; decide_until : int
  ; outcome_span : int
  }

type side =
  | Up
  | Down

(** How the decision time is known, from every disclosure of the issuer that may have been known at it. *)
type timing =
  | Received_known_at (** every such disclosure was received locally at a known second *)
  | Acceptance_time
  (** all known to the second, some only by EDGAR acceptance, which is neither public dissemination nor local
        receipt *)
  | Interval_unresolved
  (** some such disclosure is known only within an interval (the filing-date proxy) *)
  | Filing_day_only (** the [Filing_day] clock *)

type outcome =
  | Positive
  | Negative
  | Zero (** undisclosed families net to zero, or none disclosed: scored, never dropped *)
  | Uncertain
  (** a family's disclosure may fall on either side of the decision or of the window's end *)

(** Stable codes ({!event_flag_code}). *)
type event_flag =
  | Same_instant_group
  (** more than one filing became known at the decision instant; all were applied *)
  | Family_split (** some family's votes disagreed at the decision *)
  | Possibly_disclosed_at_decision
  (** a disclosure's interval contains the decision time: neither counted nor treated as undisclosed *)
  | Outcome_boundary_uncertain
  (** a disclosure's interval straddles the outcome window's end *)
  | Amendment_before_decision
  (** an amendment of this issuer may have been known by the decision; the vote uses the originals only, and its
        family is no longer undisclosed *)
  | Late_amendment
  (** a manager that voted at the decision filed an amendment later; the decision is not revised *)
  | Amendment_in_outcome
  (** an amendment fell in the outcome window; it is not an outcome vote *)
  | Later_crossing_suppressed
  (** breadth later re-reached the threshold after leaving it, or flipped side at one instant; only the first
        crossing counts *)

val event_flag_code : event_flag -> string

type votes =
  { up : int
  ; down : int
  ; zero : int
  ; split : int
  }

(** {1 Families as known at each instant} *)

type family_label =
  | Family of string
  | Unlabeled
  (** no family known for the CIK at that instant (or an ambiguous or invalid one) *)
  | Conflicting (** more than one label known for the CIK at that instant *)

(** [families ~known_at cik]: the filer's family from what was known by [known_at], a time on the configured clock
    (UTC seconds on [Known_at]; on [Filing_day] the date label, UTC midnight of the filing date, so only facts
    known before that date began in UTC apply). {!build} asks it at every instant it uses a family, and compares
    labels only within one instant, so a label need not identify a family across times. It must return only what
    was known by [known_at]: a lookup that answers from a later snapshot reintroduces the leak this type exists to
    prevent. Breadth is evaluated at the instants filings become certainly known, so a family change between
    two filings takes effect at the next one. *)
type families = known_at:int -> string -> family_label

(** A time-free label map as a lookup, for callers whose labels were all known by [known_at] (for example a
    synthetic fixture, or a snapshot of a family graph taken at [known_at]). Asked about any instant before
    [known_at] it raises [Invalid_argument], since the map may hold links nobody knew then; after [known_at] it
    returns the same labels, so a link learned later is missed (a conservative omission, never a leak). A CIK listed
    twice with one label is one entry; with two labels it is {!Conflicting}. *)
val families_known_since : known_at:int -> (string * string) list -> families

type vote_kind =
  | Vote_up
  | Vote_down
  | Vote_zero
  | Vote_split

(** One family behind a decision, as {!families} gave it at [decided_at]. *)
type family_vote =
  { f_label : string (** compare only within one event *)
  ; f_ciks : string list (** the family's managers counted at the decision, sorted *)
  ; f_rows : int (** their rows counted at the decision *)
  ; f_vote : vote_kind
  }

type event =
  { issuer : string
  ; decided_at : int
  ; side : side (** the sign of the net breadth at the decision *)
  ; timing : timing
  ; breadth : votes (** families known at the decision *)
  ; rows : int (** disclosure rows behind [breadth]; never votes *)
  ; cusips : int
  ; managers : int
  ; outcome : outcome
  ; outcome_votes : votes
  ; e_flags : event_flag list
  ; families : family_vote list
    (** the families behind [breadth], as known at [decided_at], sorted by label; one entry per family counted *)
  ; filing_day : string
    (** the latest EDGAR filing date ([YYYY-MM-DD], as filed) among the originals that became certainly known at
      [decided_at]: the crossing filing's date. On [Filing_day] it is the decision's own date *)
  }

(** Why a disclosure was set aside. Stable codes ({!reason_code}). *)
type reason =
  | Unlabeled_manager
  (** the filer's CIK had no family at an instant it was needed ([x_at]) *)
  | Conflicting_family_label
  (** the filer's CIK had more than one label at that instant *)
  | Unmapped_cusip
  | Filing_day_unconvertible
  (** the filing date is not a real calendar date written as [YYYY-MM-DD] (for example ["2025-09-31"]), on either
      clock, since both the [Filing_day] clock and [filing_day] read it; it is never rolled to a later day *)

val reason_code : reason -> string

type exclusion =
  { x_accession : string
  ; x_cik : string
  ; x_cusip : string
  ; reason : reason
  ; x_at : int option
    (** [None] for a mapping or date exclusion, which holds at every instant. For a family exclusion, the first
      instant at which {!build} needed the filer's family and the lookup gave none; a filing whose family was
      never needed is not listed, and one excluded at that instant may still count at another *)
  }

type built =
  { events : event list (** sorted by decision time, then issuer *)
  ; before_window : string list
    (** issuers whose first crossing preceded [decide_from]: no decision *)
  ; no_crossing : string list
    (** issuers that never reached the threshold by [decide_until] *)
  ; exclusions : exclusion list (** sorted, so independent of input order *)
  }

(** [eastern_days_after n t]: the last second of the [n]th US Eastern calendar date after [t]'s own Eastern date, in
    UTC seconds. For [~outcome_end]: [(t, eastern_days_after 7 t]] holds the rest of [t]'s date and the seven
    calendar dates after it, so it is up to a day longer than seven elapsed days. Raises [Invalid_argument] for a
    negative [n] or a date before 2007. *)
val eastern_days_after : int -> int -> int

(** [build ?family_changes ?outcome_end config ~families disclosures].

    [outcome_end t] is the inclusive end of the outcome window of a decision at [t], in place of
    [t + config.outcome_span]; it must be nondecreasing. [Known_at] only ([Invalid_argument] on [Filing_day], whose
    labels already count whole calendar dates).

    [family_changes] lists the instants (on the configured clock) at which the lookup's answers may change. With
    it, {!build} asks each filer's family once per stretch between listed instants and keeps a running breadth,
    starting it again at each listed instant, so one issuer costs O(n log n) in its filings plus O(n) per change
    instant crossed. Without it, every instant is its own stretch: correct for any lookup, but quadratic in the
    filings of one issuer. A lookup from {!families_known_since} never changes after its snapshot, so [[]] is
    right for it; a family graph would list the instants its facts become known. An instant missing from the list
    leaves an earlier answer in use until the next listed instant (a stale answer, never a later one): answers are
    reused only at instants no earlier than the one they were asked at.

    [families] gives each filer CIK's (ten digits) family as known at an
    instant ({!families}); a filer without a family at an instant does not vote at it. Raises what the lookup
    raises, [Invalid_argument] for a threshold below one, an empty or inverted window, a negative span or disclosures from more than one report period, and {!Thirteenf.Fatal} for
    any filing, availability or window reaching the protected forward window (from the earliest instant of
    {!Thirteenf.embargo_start} in any time zone). *)
val build
  :  ?family_changes:int list
  -> ?outcome_end:(int -> int)
  -> config
  -> families:families
  -> disclosure list
  -> built

val event_to_json : event -> Yojson.Safe.t
val exclusion_to_json : exclusion -> Yojson.Safe.t

(** {1 Pairing two arms} *)

type prediction =
  | Predict_up
  | Predict_down
  | Abstain

type problem =
  | Missing of
      { arm : string
      ; issuer : string
      }
  | Unknown_event of
      { arm : string
      ; issuer : string
      }
  | Duplicate of
      { arm : string
      ; issuer : string
      }

val problem_to_string : problem -> string

(** Predictions on decisions with a [Positive] or [Negative] outcome. *)
type tally =
  { correct : int
  ; wrong : int
  ; abstain : int
  }

(** Predictions on decisions with a [Zero] outcome, which are neither right nor wrong. *)
type on_zero =
  { z_up : int
  ; z_down : int
  ; z_abstain : int
  }

(** One timing. [decided = positive + negative] is the one denominator of both arms' accuracy; an abstention on a
    decided outcome counts against it. *)
type stratum =
  { s_timing : timing
  ; events : int
  ; positive : int
  ; negative : int
  ; zero : int
  ; uncertain : int (** not scored *)
  ; a : tally
  ; b : tally
  ; a_zero : on_zero
  ; b_zero : on_zero
  ; both_correct : int
  ; a_only : int
  ; b_only : int
  ; neither : int
  }

type report =
  { arm_a : string
  ; arm_b : string
  ; strata : stratum list
    (** only timings with events, in {!timing} order; no total across them *)
  }

(** [pair events ~a:(name, predictions) ~b:(name, predictions)] keys predictions by issuer. [Error] lists every
    missing, unknown and repeated prediction of either arm, and no partial score is computed. Raises
    [Invalid_argument] when the arm names are equal or [events] repeats an issuer. *)
val pair
  :  event list
  -> a:string * (string * prediction) list
  -> b:string * (string * prediction) list
  -> (report, problem list) result

val report_to_json : report -> Yojson.Safe.t

(** {1 Reported percentages} *)

(** [percent num den]: [100 * num / den] to two decimals, rounded half up, from integers only. Raises
    [Invalid_argument] unless [0 <= num <= den] and [den > 0]. *)
val percent : int -> int -> string

(** [consistent_numerators ~percent ~denominator]: every integer [m] in [[0, denominator]] whose exact percentage
    rounds to the decimal string [percent] under any rounding of its last digit (within half a unit, both ends
    included). Empty means no count out of [denominator] can be reported as [percent]; a percent above 100 has
    none. Raises [Invalid_argument] for a malformed [percent] (more than six whole or nine decimal digits) or a
    [denominator] outside [[1, 10_000_000]], so the integer check cannot overflow. *)
val consistent_numerators : percent:string -> denominator:int -> int list

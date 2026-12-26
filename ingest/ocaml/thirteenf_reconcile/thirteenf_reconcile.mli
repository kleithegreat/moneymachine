(** Denominator waterfall for the Rank 3 13F disclosure-cascade screen (wave 20D;
    audit/context/2026-12-15-astra-run3-nonkalshi.md, Rank 3 and its conditional selection).

    The 2025 preliminary counts there (for summer 2025, 1,781 signals, 1,111 with nonzero subsequent imbalance,
    54.46% and 54.77%) did not reproduce on the desktop under four plausible conventions. This module makes the
    difference between conventions inspectable instead of guessing one. For synthetic or locally authorized
    holdings it runs the screen under an explicit {!convention}, and {!waterfall} moves from one convention to
    another one dimension at a time, recording how every count and denominator moves at each step.

    {b It never chooses a convention.} Nothing here takes a target figure, ranks conventions by any result or
    returns a best one. {!dimensions} states which conventions the governing text fixes and which it leaves open;
    {!departures} names the fixed ones a convention breaks. {!reproduces} compares a step with a published figure
    by exact equality only, and its answer is no evidence that the convention is the right one: a convention that
    breaks a fixed rule can match a published figure while every admissible one misses it.

    {b Price-blind.} It reads share counts, never a value or a price ({!Thirteenf} refuses [VALUE] on input).

    {b Screen.} For each manager: its one original current-period holdings report, a prior-period baseline, rows
    kept by the share-class and row filters, shares summed by CUSIP (as filed, exact decimals), eligibility by row
    count and continuing positions, and a direction for each position. Continuing positions compare the
    current/prior share ratio [rho] with the manager's median ratio [m] over its continuing positions (adjusted
    breadth) or with [1] (raw breadth); the magnitude is 10%. All arithmetic is exact. The adjusted directions
    define the decisions ({!Thirteenf_pairs.build}); raw breadth is scored as the second arm on exactly those
    decisions ({!Thirteenf_pairs.pair}), from raw-direction disclosures certainly known at each decision time,
    counted by families as {!Thirteenf_pairs} counts them. A raw net of zero is a tie (an abstention).

    {b Timing strata.} Scores stay per {!Thirteenf_pairs.timing}, with no total across strata, as
    {!Thirteenf_pairs.pair} reports them. *)

(** {1 Conventions} *)

type share_class =
  | Sh_no_option (** [SH] rows with no put or call, whatever the class title *)
  | Sh_no_option_titles of string list
  (** and a class title, trimmed and upper-cased, equal to one in the list *)
  | Sh_no_option_title_contains of string list
  (** and a class title containing one of the list, compared the same way: a substring, not a verified class *)

type row_filter =
  | Sole_blank_other (** sole investment discretion and a blank other-manager field *)
  | Sole_any_other (** sole discretion, any other-manager field *)
  | Any_discretion

type row_count_basis =
  | Qualifying_cusips
  (** distinct CUSIPs with positive shares after the share-class and row filters *)
  | Qualifying_rows
  (** rows kept by the share-class and row filters, before summing by CUSIP: a row of zero shares counts *)
  | Qualifying_positive_rows (** the same, without the rows of zero shares *)
  | All_filed_rows (** every holding row of the current original, unfiltered *)

type prior_baseline =
  | Prior_original
  (** the one original prior-period report, which must be certainly known before the current original *)
  | Prior_as_known
  (** the prior period as known at the earliest instant the current original may have been known
        ({!Thirteenf.view_at}): amendments certainly known by then are applied, later ones never *)

(** Rows of one filing equal in every reported field but the row number. *)
type duplicate_rows =
  | Sum_as_filed (** separate lots: their shares add *)
  | Count_once (** one lot reported twice *)

(** Which original is screened when a filer has several for one period. *)
type original_choice =
  | Certain_order
  (** the first, which must be certainly known before the others; the filer is excluded otherwise. The prior
        original must be certainly known before the current one *)
  | Filing_date_then_accession
  (** the least (filing date, accession), and the same rule for the prior report among those filed on an earlier
        date than the current one: the 2025 desktop runs' ordering. On the [Known_at] clock it orders
        only what is in hand: the current original is among those certainly known first, the prior one among those
        certainly known by then, and one received later neither replaces a report nor removes its filer.
        [Filing_day] trusts the dates *)

type prior_rows =
  | Any_prior_rows
  | Prior_rows_at_most of int
  (** at least one and at most this many prior rows, counted on the {!row_count_basis} *)

type entries_exits =
  | Continuing_only (** new and closed positions are not disclosures *)
  | Entries_only (** a new position is an increase; closed ones are not disclosures *)
  | Exits_only (** a closed position is a decrease; new ones are not disclosures *)
  | Entries_exits
  (** a new position is an increase and a closed one a decrease, both attributed to the current original *)

type even_median =
  | Mean_of_middle
  | Lower_middle
  | Upper_middle

type change_rule =
  | Excess_over_median (** up when [rho - m] exceeds 1/10, down when it is below -1/10 *)
  | Ratio_to_median (** up when [rho / m] exceeds 11/10, down when it is below 9/10 *)

type boundary =
  | Strict (** exactly 10% is not a change *)
  | Inclusive (** exactly 10% is a change *)

type below_threshold =
  | Zero_vote
  (** a position below the threshold is an [Unchanged] disclosure: its family has disclosed and votes zero *)
  | Omitted (** it is no disclosure, so its family stays undisclosed *)

type families =
  | Cik_is_family (** every filer is its own family *)
  | Supplied_families
  (** the input's {!input.family_at}, asked at each decision instant; a filer without a family there does
      not vote at it *)

(** Where the seven-day outcome window ends. On [Filing_day] both are the same: the seven Eastern filing dates after
    the decision's date, whatever the daylight-saving changes between. *)
type outcome_window =
  | Elapsed_seconds (** 7 x 86,400 seconds after the decision *)
  | Eastern_days
  (** the last second of the seventh Eastern calendar date after the decision's ({!Thirteenf_pairs.eastern_days_after}) *)

type tie_credit =
  | Tie_wrong (** an abstention on a decided outcome counts as wrong *)
  | Tie_half (** half credit *)
  | Tie_dropped (** abstentions leave the denominator *)

type convention =
  { share_class : share_class
  ; row_filter : row_filter
  ; row_count_basis : row_count_basis
  ; duplicate_rows : duplicate_rows
  ; original_choice : original_choice
  ; prior_baseline : prior_baseline
  ; prior_rows : prior_rows
  ; entries_exits : entries_exits
  ; even_median : even_median
  ; change_rule : change_rule
  ; boundary : boundary
  ; below_threshold : below_threshold
  ; clock : Thirteenf_pairs.clock
  ; outcome_window : outcome_window
  ; families : families
  ; tie_credit : tie_credit
  }

(** {1 What the governing text fixes} *)

type status =
  | Fixed of string (** the text fixes this variant (its code) *)
  | Rules_out of string list
  (** the text rules out these variants (codes) and leaves the choice among the rest open *)
  | Step_required (** the text requires the step but not how to do it *)
  | Open (** the text says nothing that decides it *)

type dimension =
  { key : string
  ; variants : string list (** variant codes *)
  ; status : status
  ; governs : string (** what the governing text says, quoted, or that it is silent *)
  ; source : string (** document and line *)
  ; note : string
  }

(** One entry per field of {!convention}, in the order {!path} changes them. *)
val dimensions : dimension list

(** Settings the text fixes and this module holds constant: name, value, source. Never configurable. *)
val fixed_settings : (string * string * string) list

(** Open conventions this module holds at one setting rather than parameterizing: name, the setting used. *)
val held_open : (string * string) list

(** [(key, variant code)] for each dimension, in {!dimensions} order. *)
val codes : convention -> (string * string) list

(** The inverse of {!codes}: every dimension exactly once, in any order, with a known variant code. *)
val convention_of_codes : (string * string) list -> (convention, string) result

(** Keys of {!dimensions} where [c] uses a variant other than a [Fixed] one, or one that [Rules_out] names. *)
val departures : convention -> string list

(** {1 Input} *)

type filing = Thirteenf.submission * Thirteenf.holding list

(** One filer. [current] and [prior] hold every filing (originals and amendments) of the current and prior
    report periods; each filing carries its own rows. *)
type manager =
  { cik : string (** ten digits *)
  ; current : filing list
  ; prior : filing list
  }

type input =
  { period_end : string (** the current report period, [YYYY-MM-DD] *)
  ; managers : manager list
  ; issuers : (string * string) list
    (** CUSIP to issuer with no known time; an unmapped CUSIP is excluded by {!Thirteenf_pairs}. A CUSIP given two
        issuers is refused. For a mapping that changed (a merger), leave this empty and pass [?dated_issuers] *)
  ; family_at : Thirteenf_pairs.families option
    (** filer families as known at each instant, for [Supplied_families] (required there, ignored otherwise).
        Both arms ask it at the decision instant, so a link first known later moves nothing. A time-free list
        goes through {!Thirteenf_pairs.families_known_since}. *)
  ; family_changes : int list option
    (** the instants at which [family_at]'s answers may change, passed to {!Thirteenf_pairs.build} as
        [?family_changes] for speed ([Some []] for a {!Thirteenf_pairs.families_known_since} snapshot); [None] is
        correct for any lookup, only slower. The results are the same either way when the list is complete; an
        instant left out keeps an earlier answer in use, never a later one. *)
  }

(** One entry of a dated mapping: from [d_known_at] (UTC seconds) the CUSIP was known to be [d_issuer]'s. A filing
    is mapped by the latest entry certainly known by its own availability ([lo]), so an entry learned later moves
    no earlier filing's vote, and no decision made before it. *)
type dated_issuer =
  { d_cusip : string
  ; d_issuer : string
  ; d_known_at : int
  }

(** {1 Running one convention} *)

(** Why a manager left the screen. Stable codes ({!manager_reason_code}). *)
type manager_reason =
  | No_current_original
  | Multiple_current_originals
  | No_prior
  | Prior_not_yet_known
  (** a prior report exists but was not certainly known before the current original may have been *)
  | Prior_ambiguous
  (** several prior originals, or {!Thirteenf.view_at} found them ambiguous *)
  | Prior_rows_out_of_bounds (** {!prior_rows} *)
  | Too_few_rows
  | Too_many_rows
  | Too_few_continuing

val manager_reason_code : manager_reason -> string

(** One position of a screened report and its two directions. *)
type position_change =
  { p_cusip : string
  ; p_adjusted : Thirteenf_pairs.direction
  ; p_raw : Thirteenf_pairs.direction
  }

type screened_manager =
  { s_cik : string
  ; result : (Thirteenf.submission * position_change list, manager_reason) result
    (** the screened original and its positions sorted by CUSIP (every direction, [Unchanged] included whatever
      {!below_threshold} says), or why the manager left the screen *)
  }

(** The screen alone, one entry per manager in input order: what {!run} feeds to {!Thirteenf_pairs}. No check of
    the input is made here; {!run} makes them. *)
val screen_managers : convention -> manager list -> screened_manager list

type screen =
  { managers : int
  ; excluded : (manager_reason * int) list
    (** every reason in declaration order, zeros included *)
  ; eligible : int
  ; continuing : int (** positions, over eligible managers *)
  ; entries : int
    (** counted whatever {!entries_exits} says; used only under [Entries_exits] *)
  ; exits : int
  ; later_originals : int
    (** current-period originals certainly after the screened one, over eligible managers: not screened *)
  ; adjusted : int * int * int
    (** increase, decrease, unchanged over the positions used *)
  ; raw : int * int * int
  ; disclosures : int
    (** adjusted-direction disclosures passed to {!Thirteenf_pairs.build} *)
  }

(** An arm's accuracy under the step's tie credit, kept in half units so half credit stays an integer. *)
type score =
  { num2 : int
  ; den2 : int (** zero when nothing is decided *)
  ; percent : string option
    (** {!Thirteenf_pairs.percent} of [num2 / den2]; [None] when [den2 = 0] *)
  }

type stratum_score =
  { timing : Thirteenf_pairs.timing
  ; adjusted : score
  ; raw : score
  }

(** Whether the CUSIP to issuer mapping said when each entry was known ({!dated_issuer}). *)
type issuer_mapping =
  | Undated_issuers
  (** {!input.issuers}: a merger entered there applies to every filing, those before it was known included. Safe
        only for a mapping that is a function of the CUSIP itself *)
  | Dated_issuers

type step =
  { convention : convention
  ; screened : string list (** CIKs of the eligible managers, in input order *)
  ; issuer_mapping : issuer_mapping
  ; changed : (string * string * string) option
    (** [(key, from, to)] relative to the previous step; [None] for the first *)
  ; departs : string list (** {!departures} of [convention] *)
  ; screen : screen
  ; pairs_exclusions : int (** disclosures {!Thirteenf_pairs.build} set aside *)
  ; before_window : int
  ; no_crossing : int
  ; raw_unreadable_dates : int
    (** raw-arm disclosures of mapped CUSIPs set aside because their filing date names no real day (an unmapped
        CUSIP is set aside first, as {!Thirteenf_pairs} does); the adjusted arm's show in
        [pairs_exclusions] *)
  ; report : Thirteenf_pairs.report (** arms ["adjusted_breadth"] and ["raw_breadth"] *)
  ; events : Thirteenf_pairs.event list
    (** the decisions behind [report], each with its families as known at the decision and its filing day *)
  ; arms : (string * (string * Thirteenf_pairs.prediction) list) list
    (** the two arms' predictions behind [report], keyed by issuer: ["adjusted_breadth"] and ["raw_breadth"] *)
  ; scores : stratum_score list (** one per stratum of [report] *)
  }

(** The mapping {!run} applies: a CUSIP's issuer as known at a filing. Raises as {!run} does for a mapping it
    refuses. *)
val issuer_of
  :  ?dated_issuers:dated_issuer list
  -> input
  -> string
  -> Thirteenf.submission
  -> string option

(** CUSIPs with positive shares in one filing's rows after the convention's share-class, row and duplicate rules:
    the positions the screen sees, sorted. *)
val held_cusips : convention -> Thirteenf.holding list -> string list

(** [run ?dated_issuers input c]. Raises [Invalid_argument] for a malformed period end, a repeated CIK, a CUSIP
    mapped to two issuers (at one time, for [dated_issuers]), both kinds of mapping at once, a filing of another CIK,
    a current filing of another period, or prior filings of more than one period or not before the current one;
    {!Thirteenf.Fatal} for anything reaching the protected window: any filing (used or not) whose availability or
    filing date reaches it, days compared as numbers. A filing date that names no real day (such as 2026-10-32)
    raises nothing: that filing's disclosures are set aside on both arms, as {!Thirteenf_pairs} excludes them. *)
val run : ?dated_issuers:dated_issuer list -> input -> convention -> step

(** {1 Waterfall} *)

(** [path base target]: [base], then one convention per differing dimension, changed in {!dimensions} order and
    nothing else, ending at [target]. The order depends on the dimensions only, never on any result. *)
val path : convention -> convention -> convention list

(** [waterfall input cs] runs each convention in turn, each step's [changed] naming the one dimension it moved.
    Raises [Invalid_argument] for an empty list or two consecutive conventions that do not differ in exactly one
    dimension. *)
val waterfall : ?dated_issuers:dated_issuer list -> input -> convention list -> step list

(** {1 Published figures} *)

type published =
  { label : string
  ; events : int option
  ; decided : int option (** decisions with a nonzero outcome, the accuracy denominator *)
  ; percents : (string * string) list
    (** arm name to a reported percent, e.g. ["54.77"] *)
  }

(** Exact equality only. [None] when the step has more than one timing stratum (its counts cannot be compared
    with one total) or the published figure gives nothing to compare; an arm's percent is compared with its
    {!score}. *)
type reproduction =
  { r_events : bool option
  ; r_decided : bool option
  ; r_percents : (string * bool option) list
  }

val reproduces : published -> step -> reproduction

(** {1 JSON} *)

val step_to_json : ?published:published -> step -> Yojson.Safe.t

(** The waterfall with {!dimensions}, {!fixed_settings} and {!held_open}; [published], when given, adds a
    {!reproduction} per step and the statement that a match is no evidence of the convention. *)
val waterfall_to_json : ?published:published -> step list -> Yojson.Safe.t

(** The accuracy {!score} of a tally under a tie credit (what each step uses). *)
val score_of_tally : tie_credit -> Thirteenf_pairs.tally -> score

(** Form 4 insider-selling rules for the GPT-6.3 Astra Run 2 Rank 3 kill test ("economic-intent reconstruction:
    mechanical versus discretionary insider selling";
    audit/context/2026-12-15-form4-selling-blind-audit.md).

    Pure, like {!Form4}, which parses the filings: this module reads EDGAR full-submission text a caller fetched
    and never touches prices, returns or volumes. Three rules judge one issuer-week bundle and share one alert
    function ({!alert}), so a disagreement comes from which sales they count and how they size them, never from
    different cutoffs:

    - {!naive}: every open-market sale, gross dollars and % of post-transaction shares.
    - {!strong}: the strong 20-line baseline (V1): no Rule 10b5-1 rows (checkbox or footnote), and same-filing,
      same-day option exercise-and-sell shares removed.
    - {!v2}: V1 minus rows whose own footnotes say sell-to-cover or automatic tax sale (Astra Run 2 Phase 2,
      audit/context/2026-12-15-astra-p2-form4-selling.md).
    - {!judge}: the structural rule: economic groups, plan adoption dates, cross-filing exercise links, sell-to-cover
      and forced-sale text, duplicate reports, and % of total group exposure (direct, indirect and derivative). *)

(** {1 Filings with holdings} *)

(** A [nonDerivativeHolding] or [derivativeHolding] row, which {!Form4.parse_xml} does not keep. *)
type holding =
  { h_derivative : bool
  ; h_security : string
  ; h_shares : float option
    (** underlying shares for a derivative holding when given, else securities owned *)
  ; h_ownership : Form4.ownership
  }

type sfiling =
  { f : Form4.filing
  ; holdings : holding list
  }

(** Holding rows of an EDGAR full-submission [.txt] (or a bare [ownershipDocument]). *)
val holdings_of_submission : string -> holding list

(** {!Form4.parse_submission} plus {!holdings_of_submission}. *)
val load : string -> sfiling

(** {1 Issuer-week bundles} *)

type bundle =
  { b_issuer : string
  ; b_name : string
  ; b_ticker : string
  ; b_filings : sfiling list (** acceptance order, one per accession *)
  }

(** Every filing of the forward window and later is out of bounds: acceptance [>= 20261101000000]. *)
val embargo_start : string

(** Fail closed: raises [Failure] unless the filing is a Form 4 or 4/A, its [FILED AS OF DATE] lies in
    [[first, last]] ([YYYYMMDD]), and its acceptance time is present and before {!embargo_start}. *)
val guard : first:string -> last:string -> sfiling -> unit

(** The sample frame: issuers with a non-derivative [S] row, each with its earliest acceptance time of such a
    filing, in that order (ties by accession). Applies {!guard} to every filing first. *)
val frame : first:string -> last:string -> sfiling list -> (string * string) list

(** The first [n] frame issuers, each with all its filings in the list (the issuer-week episode). *)
val sample : n:int -> first:string -> last:string -> sfiling list -> bundle list

(** {1 Row classification} *)

(** A non-derivative open-market sale ([S]). *)
val is_sale : Form4.txn -> bool

(** The baselines' plan screen: the filing's 10b5-1 checkbox, or any footnote on the row naming Rule 10b5-1. *)
val plan_flagged : Form4.filing -> Form4.txn -> bool

(** The structural plan screen: a row footnote names Rule 10b5-1 without negating it; or the checkbox is set (or
    the remarks name Rule 10b5-1 without negating it), no sale in the filing carries such a footnote, and the row's
    footnotes do not negate it. *)
val plan_row : Form4.filing -> Form4.txn -> bool

(** Plan dates ([YYYY-MM-DD]): for each "adopt", "entered into", "establish", "modif", "amend" or "dated" in each
    footnote of the row that names Rule 10b5-1 positively (else in such footnotes of the filing), the first date
    within 100 characters after it; failing that, the last date within 100 characters before it in the same
    sentence with no sale word around it ("On June 10, 2026, Mr. Doe adopted ..."). Dates are month-name,
    [M/D/Y], ISO or [MM-DD-YYYY]. When no footnote yields a date, remarks that name Rule 10b5-1 positively are
    read the same way. Only dates on or before the transaction date are kept. *)
val plan_dates : Form4.filing -> Form4.txn -> string list

(** Days from the first [YYYY-MM-DD] date to the second; [None] when either does not parse. *)
val days_between : string -> string -> int option

(** A plan adopted or modified fewer than this many days before the sale is a fresh decision. *)
val fresh_plan_days : int

(** Footnote text says the sale covers taxes on vesting or exercise, or is otherwise non-discretionary. *)
val is_sell_to_cover : Form4.txn -> bool

(** Footnote text ties the sale to a gift received ("as a gift", "donee"; a bare "gift" such as a trust's name
    does not count), estate, divorce, margin call, lender or court order. *)
val is_forced : Form4.txn -> bool

(** {1 Decisions} *)

(** All three rules alert when a bundle's counted dollars reach {!alert_dollars}, or when one unit (a reporting
    person for the baselines, an economic group for the structural rule) sells at least {!alert_frac} of its
    position with at least {!alert_unit_dollars} of its own. *)
val alert_dollars : float

val alert_frac : float
val alert_unit_dollars : float

(** [alert total units] with [units] = (dollars, fraction sold) per unit. *)
val alert : float -> (float * float) list -> bool

type leg_kind =
  | Disc_open (** discretionary open-market sale *)
  | Disc_fresh_plan of int (** 10b5-1 plan adopted or modified this many days before *)
  | Mech_plan of int option
  (** seasoned 10b5-1 plan (age in days), or no adoption date given *)
  | Mech_cover (** sell-to-cover or other non-discretionary text *)
  | Mech_forced (** gift, estate, divorce, margin call, lender, court *)
  | Mech_exercise
  (** matched to a same-group exercise, conversion or vesting acquisition *)
  | Duplicate (** the same sale already reported by a linked filer *)

type leg =
  { l_accession : string
  ; l_group : string
  ; l_owner : string
  ; l_date : string
  ; l_shares : float
  ; l_dollars : float
  ; l_kind : leg_kind
  }

type label =
  | Signal (** structural alert: discretionary bearish selling *)
  | Mechanical
  (** no alert, and mechanical legs are at least half the gross sale dollars *)
  | Below_threshold

type verdict =
  { v_issuer : string
  ; v_name : string
  ; v_ticker : string
  ; v_accessions : string list
  ; n_dollars : float (** naive: gross [S] dollars, duplicates included *)
  ; n_frac : float (** naive: largest per-person % of post-transaction shares sold *)
  ; n_alert : bool
  ; k_dollars : float (** strong baseline dollars *)
  ; k_frac : float
  ; k_alert : bool
  ; v2_dollars : float (** V2 baseline dollars *)
  ; v2_frac : float
  ; v2_alert : bool
  ; s_dollars : float (** structural: discretionary dollars *)
  ; s_frac : float (** structural: largest per-group % of total group exposure sold *)
  ; s_alert : bool
  ; label : label
  ; persons : int (** reporting persons on filings with sales *)
  ; groups : int (** economic groups with discretionary sales *)
  ; legs : leg list
  }

(** The naive baseline: (dollars, largest per-person fraction, alert). *)
val naive : bundle -> float * float * bool

(** The strong 20-line baseline: (dollars, largest per-person fraction, alert). *)
val strong : bundle -> float * float * bool

(** The V2 baseline: {!strong} minus [S] rows for which {!is_sell_to_cover} holds (row footnotes only). *)
val v2 : bundle -> float * float * bool

(** All rules on one bundle. In the structural rule an exercise or conversion row whose footnote states a net
    exercise and the shares actually issued funds at most those shares. *)
val judge : bundle -> verdict

(** Dollars of the legs of one kind ([Disc_fresh_plan] and [Mech_plan] match whatever their payload). *)
val kind_dollars : verdict -> leg_kind -> float

(** Actionable disagreement with each baseline. *)
val switch_naive : verdict -> bool

val switch_strong : verdict -> bool
val switch_v2 : verdict -> bool

(** A baseline's bearish alert that the structural rule drops (a false-alert veto). *)
val veto_naive : verdict -> bool

val veto_strong : verdict -> bool
val veto_v2 : verdict -> bool

(** [(91, 96)]: a fresh-plan sale this many days after adoption is a first trade after the 90-day cooling-off. *)
val first_trade_days : int * int

(** Some leg is a fresh-plan sale whose age lies in {!first_trade_days}. *)
val first_trade_fresh : verdict -> bool

val string_of_label : label -> string
val string_of_kind : leg_kind -> string

(** Human-readable structural deltas, empty when nothing was set aside. *)
val reasons : verdict -> string list

(** Tab-separated table, one row per verdict, with a header. *)
val render_tsv : verdict list -> string

(** Every filing, owner, row, footnote and leg of a bundle, for manual review. *)
val render_detail : bundle -> verdict -> string

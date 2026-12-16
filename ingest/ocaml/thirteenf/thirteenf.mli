(** Price-blind 13F holdings ingestion for the Astra Run 3 Rank 3 reserve ("institutional disclosure cascade";
    audit/context/2026-12-15-astra-run3-nonkalshi.md, Rank 3 and its conditional selection).

    Reads two already price-stripped TSV extracts of the SEC Form 13F data sets, streams them, and never sees a
    market value, a price, a ticker or a network. It decides nothing about research: it keeps what was filed,
    says when it became known, excludes only rows that cannot be read as filed, and flags the rest.

    - Submissions: one row per accession, the SUBMISSION and COVERPAGE fields joined by the caller. Loaded whole
      (one row per filing, small).
    - Holdings: INFOTABLE rows grouped by accession (sorted by [ACCESSION_NUMBER]), streamed one accession at a time.
    - Splits (optional): a price-free calendar of share splits by CUSIP, used only to flag share-basis doubt.

    Headers are allowlisted: a column outside {!submission_columns}, {!holding_columns} or {!split_columns},
    [VALUE] above all, refuses the whole input ({!Fatal}). So does any date on or after {!embargo_start}.

    {b Known-at rule.} Every row carries its own filing's availability. A correction (13F-HR/A) is known only from
    the amendment's own availability, never from the original's ({!view_at}). Flags that look at other filings use
    only filings that are not certainly later than the flagged one. *)

(** Inputs dated on or after this ([YYYY-MM-DD]) are the protected forward window: refused, never read. *)
val embargo_start : string

(** Raised for an input that must not be ingested at all: a forbidden or unknown column, a missing required column,
    a protected-window date, holdings not grouped by accession. The message names a line and a reason, never the
    content of an embargoed row. *)
exception Fatal of string

(** {1 Time} *)

(** Which time a filing's [known_at] comes from. Three different instants are kept apart:

    - [Local_receipt]: when this system itself received the filing ([RECEIVED_AT], UTC). The only basis that says
      the filing was in hand; preferred whenever present.
    - [Edgar_acceptance]: EDGAR's acceptance second ([ACCEPTANCE_DATETIME], Eastern converted to UTC). This is when
      the SEC accepted the filing, not when it was publicly disseminated: dissemination can come later and no input
      field records it ([public_dissemination] is ["not_observed"] in the summary). A decision that needs public
      availability should use [Local_receipt] or add its own delay.
    - [Filing_date_proxy]: only the EDGAR filing date is known.

    Both observed instants stay on the submission ({!submission.edgar_accepted}, {!submission.local_received}) and in
    the output, whichever one supplies [known_at]. *)
type basis =
  | Local_receipt
  | Edgar_acceptance
  | Filing_date_proxy

(** Availability as an inclusive interval of UTC seconds since 1970. A receipt or an acceptance is a point. A
    filing-date proxy runs from 00:00 ET seven days before the filing date (filings accepted after 17:30 ET take a
    later business day's date) to 23:59:59 ET on the filing date, so its [hi] is a safe [known_at]. *)
type availability =
  { basis : basis
  ; lo : int
  ; hi : int
  }

type order =
  | Before
  | After
  | Tie (** the same instant *)
  | Unordered (** overlapping intervals *)

val compare_availability : availability -> availability -> order

(** UTC seconds of a US Eastern wall-clock time ([YYYY-MM-DD], hour, minute, second). [Error] before 2007 (other DST
    rules), in the skipped spring hour, or in the repeated autumn hour. *)
val utc_of_eastern : string -> int -> int -> int -> (int, string) result

(** [YYYY-MM-DDTHH:MM:SSZ]. *)
val iso_of_utc : int -> string

(** [YYYY-MM-DD] from [YYYY-MM-DD] or the data sets' [DD-MON-YYYY]; [None] for anything else or an invalid day. *)
val parse_date : string -> string option

(** {1 Inputs} *)

(** Allowed submission columns, required then optional. Optional: [REPORTCALENDARORQUARTER], [FORM13FFILENUMBER],
    [CRDNUMBER], [ACCEPTANCE_DATETIME] (EDGAR, Eastern: [YYYYMMDDHHMMSS] or [YYYY-MM-DD HH:MM:SS]) and [RECEIVED_AT]
    (local receipt, UTC: [YYYY-MM-DDTHH:MM:SSZ]). *)
val submission_columns : string list * string list

(** Allowed holding columns, required then optional ([FIGI]). No [VALUE], no voting columns. *)
val holding_columns : string list * string list

(** Split calendar columns: [CUSIP], [EX_DATE], [RATIO_NUM], [RATIO_DEN]. *)
val split_columns : string list * string list

type amendment_kind =
  | Restatement
  | New_holdings
  | Unspecified of string (** blank or unknown [AMENDMENTTYPE] *)

type amendment =
  | Original
  | Amendment of
      { number : int option
      ; kind : amendment_kind
      }

type report_type =
  | Holdings_report
  | Notice
  | Combination_report

(** Machine-readable flags. Codes are stable ({!flag_code}). *)
type flag =
  | Unknown_receipt (** availability is the filing-date proxy *)
  | Availability_tie
  (** another filing for the same CIK and period has the same instant or an overlapping interval, so their order
        (an original against its amendments) cannot be told *)
  | Simultaneous_filing
  (** another filing anywhere in the input has the same point availability (the same second); proxy-dated
        filings are not compared, since [Unknown_receipt] already marks their order as uncertain *)
  | Is_amendment
  | Amendment_ambiguous
  (** amendment marker and form type disagree, an original carries an amendment type, an amendment's type is
        blank or unknown, or an amendment number repeats one not certainly later *)
  | Amendment_without_prior_original
  (** no original for this CIK and period is certainly earlier *)
  | Multiple_originals
  (** another original for this CIK and period is not certainly later *)
  | Report_type_mismatch (** form type and cover page report type disagree *)
  | Period_mismatch (** [REPORTCALENDARORQUARTER] differs from [PERIODOFREPORT] *)
  | Period_not_quarter_end
  | Duplicate_submission_row (** the same submission row repeated verbatim *)
  | Cusip_check_digit
  | Cusip_placeholder (** all zeros *)
  | Duplicate_row
  (** another row of the filing is identical in every field but [INFOTABLE_SK] *)
  | Duplicate_key
  (** another row of the filing has the same CUSIP, option, discretion, other managers and share type but other
        fields differ *)
  | Duplicate_row_id (** [INFOTABLE_SK] repeats within the filing *)
  | Identity_conflict
  (** the same CUSIP carries different issuer names or class titles within the filing *)
  | Other_manager_unparsed
  | Split_uncertain
  (** a split of this CUSIP went ex after the period end and no later than availability *)
  | Split_unchecked (** no split calendar was supplied *)

val flag_code : flag -> string

type submission =
  { accession : string
  ; cik : string (** ten digits *)
  ; submission_type : string
  ; period : string (** [YYYY-MM-DD] *)
  ; filing_date : string (** [YYYY-MM-DD] *)
  ; report_type : report_type
  ; amendment : amendment
  ; file_number : string
  ; crd : string
  ; availability : availability
  ; edgar_accepted : int option
    (** EDGAR acceptance, UTC seconds, when the input had it *)
  ; local_received : int option (** local receipt, UTC seconds, when the input had it *)
  ; s_flags : flag list
  }

type put_call =
  | No_option
  | Put
  | Call

type discretion =
  | Sole
  | Defined
  | Other

type holding =
  { sub : submission
  ; line : int (** 1-based line of the holdings input *)
  ; row_sk : string
  ; issuer : string
  ; class_title : string
  ; cusip : string
  ; figi : string
  ; shares : string
    (** as filed: digits with an optional fraction, never converted to a float *)
  ; principal : bool (** [SSHPRNAMTTYPE] is [PRN] rather than [SH] *)
  ; put_call : put_call
  ; discretion : discretion
  ; other_managers_raw : string
  ; other_managers : int list option (** sequence numbers, sorted; [None] when unparsed *)
  ; flags : flag list (** the submission's flags, then the row's *)
  }

(** Why a row was not ingested. Codes are stable ({!reason_code}). *)
type reason =
  | Malformed_row (** wrong number of columns *)
  | Bad_accession
  | Bad_cik
  | Bad_date
  | Submission_type_unsupported
  | Report_type_unsupported
  | Filed_before_period_end
  | Acceptance_inconsistent
  (** acceptance after the filing date, more than seven days before it, or unconvertible *)
  | Receipt_inconsistent
  (** receipt before acceptance or before the proxy window, or malformed *)
  | Conflicting_submission_rows
  (** one accession, different rows: every row of it is excluded *)
  | Unknown_accession (** holding without a submission row; no other field is read *)
  | Submission_excluded
  | Holdings_on_notice
  | Cusip_malformed
  | Shares_malformed
  | Share_type_malformed
  | Put_call_malformed
  | Discretion_malformed
  | Split_malformed
  | Amendment_number_out_of_range
  (** [AMENDMENTNO] is all digits but has more than nine significant digits (leading zeros aside), too many to
      read as an amendment number *)

val reason_code : reason -> string

type exclusion =
  { stage : string (** ["submission"], ["holding"] or ["split"] *)
  ; x_line : int
  ; x_accession : string (** empty when unreadable *)
  ; reason : reason
  ; detail : string
  }

val exclusion_to_json : exclusion -> Yojson.Safe.t

(** {1 Streaming} *)

(** A line source: [None] at end of input. CR before LF and a UTF-8 byte-order mark on the header are dropped. *)
type source = unit -> string option

val source_of_channel : in_channel -> source
val source_of_string : string -> source

type submissions

val load_submissions : source -> on_exclusion:(exclusion -> unit) -> submissions
val find : submissions -> string -> submission option
val submission_list : submissions -> submission list

type split =
  { s_cusip : string
  ; ex_date : string
  ; ratio_num : int
  ; ratio_den : int
  }

val load_splits : source -> on_exclusion:(exclusion -> unit) -> split list

type summary

(** Streams holdings one accession at a time. Rows of an accession must be contiguous ({!Fatal} otherwise). *)
val stream_holdings
  :  submissions
  -> ?splits:split list
  -> source
  -> on_holding:(holding -> unit)
  -> on_exclusion:(exclusion -> unit)
  -> summary

(** Counts by availability basis, exclusion reason and flag, accepted rows, holdings reports with no rows, and CUSIPs
    filed under more than one class title across the input. [availability_overlap] reports input-wide overlap as
    counts only: filings whose availability interval meets any other filing's, filings sharing a point second
    ({!Simultaneous_filing}), and filings unordered within their CIK and period ({!Availability_tie}). Overlap with
    other managers is never a row flag, since with filing-date proxies nearly every filing has some. *)
val summary_to_json : summary -> Yojson.Safe.t

(** {1 Output} *)

val holding_header : string
val holding_to_tsv : holding -> string

(** {1 What was known} *)

type view =
  | Nothing_known of { possibly_known : string list }
  | Known of
      { rows : holding list
      ; used : string list (** accessions applied, in availability order *)
      ; possibly_known : string list
        (** accessions whose availability interval contains [t]: not applied, since they may not have been known *)
      }
  | Ambiguous of string

(** [view_at t filings]: the holdings of one CIK and period as known at [t] (UTC seconds). Applies only filings
    whose [availability.hi <= t], in availability order: the original, then each 13F-HR/A (a restatement replaces
    the holdings, new holdings append). Ambiguous when the applied filings cannot be ordered, when an amendment
    precedes every original or its kind is unknown, when two originals apply, or when amendment numbers go
    backwards. Raises [Invalid_argument] when the filings mix CIKs or periods. *)
val view_at : int -> (submission * holding list) list -> view

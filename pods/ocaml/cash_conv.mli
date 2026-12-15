(** Astra Run 2 Rank 2: does the 10-Q/10-K reveal cash-conversion or working-capital
    information that the preceding 8-K Item 2.02 earnings release did not?

    Frozen before any EDGAR request. Inputs are SEC documents only (daily form indexes,
    company submissions JSON, full-submission SGML, HTML and inline XBRL); no prices.
    Method and results: audit/context/2026-12-15-cash-conversion-blind-audit.md. *)

(** {1 Calendar and point-in-time order} *)

(** Days since 1970-01-01 of ["YYYY-MM-DD"] (or ["YYYYMMDD"]). *)
val days_of_date : string -> int option

(** ["June 30, 2026"], ["2026-06-30"] or ["20260630"] to days. *)
val days_of_any_date : string -> int option

(** Normalise ["20260805160512"] or ["2026-08-05T16:05:12.000Z"] to ["2026-08-05T16:05:12"].
    EDGAR stamps both forms with the same Eastern clock digits, so they compare directly. *)
val norm_timestamp : string -> string option

val seconds_of_timestamp : string -> int option

(** ["2026-11-01T00:00:00"]: nothing at or after this instant may be used. *)
val embargo_start : string

(** Release window in seconds: 21 days. *)
val window_seconds : int

(** [pit_check ~release ~filing] holds iff [release < filing < embargo_start] and
    [filing - release <= window_seconds]. Fails closed on unparsable stamps. *)
val pit_check : release:string -> filing:string -> (unit, string) result

(** {1 Documents} *)

type document =
  { doc_type : string
  ; filename : string
  ; body : string
  }

type submission =
  { acceptance : string option (** normalised *)
  ; filed : string option (** [FILED AS OF DATE], YYYYMMDD *)
  ; form : string option
  ; documents : document list
  }

(** Split a full-submission [.txt] into its header fields and documents. *)
val parse_submission : string -> submission

(** Visible text of an HTML document, one line per block or table row. Table cells are
    joined with [" | "]. Script, style and [ix:header] content is dropped; entities and
    common UTF-8 punctuation are mapped to ASCII. *)
val html_lines : string -> string list

(** Numbers in a table cell or prose fragment: [(1,234)] is negative, a lone dash cell is
    zero, ["$1.2 million"] is scaled. In prose mode years 1990-2040 and percentages are
    skipped, as are footnote markers [(1)]..[(9)]. *)
val cell_numbers : string -> float list

val prose_numbers : string -> float list

(** {1 Inline XBRL} *)

type period =
  | Instant of int
  | Duration of int * int (** start, end in days *)

type fact =
  { prefix : string
  ; concept : string (** local name *)
  ; period : period
  ; value : float
  }

type ixbrl =
  { facts : fact list (** non-dimensional contexts only, document order *)
  ; dei : (string * string) list (** local name, value; booleans as "true"/"false" *)
  ; period_end : int option
  }

val parse_ixbrl : string -> ixbrl

(** {1 Extraction} *)

type release =
  { found : bool (** an earnings release with net income text was located *)
  ; text_chars : int
  ; has_cfo : bool
  ; has_fcf : bool
  ; has_ni : bool
  ; has_ar : bool
  ; has_inv : bool
  ; has_ap : bool
  ; has_defrev : bool
  ; has_balance_sheet : bool
  ; cfo_nums : float list (** numbers on the first CFO line *)
  ; cfo_table : bool
  ; ni_nums : float list
  ; ni_table : bool
  ; non_gaap : bool
  ; mentions_program : bool (** factoring, securitisation or supplier finance *)
  }

(** Release text = every [EX-99*] document, else the 8-K body. *)
val extract_release : submission -> release

type filing =
  { period_end : int option
  ; ytd_days : int option
  ; cfo : float option
  ; cfo_prior : float option
  ; ni : float option (** year to date *)
  ; ni_prior : float option
  ; ni_q : float option
  ; ni_q_prior : float option
  ; capex : float option
  ; revenue : float option
  ; revenue_prior : float option
  ; assets : float option
  ; ar : float option
  ; ar_open : float option (** comparative balance sheet date *)
  ; inv : float option
  ; inv_open : float option
  ; ap : float option
  ; defrev : float option
  ; d_ar : float option (** cash-flow statement changes, XBRL sign *)
  ; d_inv : float option
  ; d_ap : float option
  ; d_defrev : float option
  ; acquisitions : float option
  ; restructuring_paid : float option
  ; supplier_finance_xbrl : float option
  ; factoring_active : bool
  ; supplier_finance_active : bool
  ; shell : bool option
  ; filer_category : string option
  }

(** From a 10-Q/10-K primary document (inline XBRL HTML). *)
val extract_filing : string -> filing

(** A keyword mention counts only if its sentence carries no negation or
    standard-adoption boilerplate. *)
val active_mention : string -> string list -> bool

(** {1 Rules} *)

type baseline =
  { b_ni : float option
  ; b_cfo : float option
  ; b_ratio : float option
  ; b_wc_lines : int
  ; b_flag : bool (** release itself shows weak conversion *)
  }

(** The strong 20-line baseline: what the release alone says. *)
val baseline : release -> baseline

type flag =
  | Cash_flow_reveal
  (** release had no CFO/FCF; filing shows a conversion gap or WC swing *)
  | Balance_sheet_reveal (** release lacked AR/inventory; filing shows bloat *)
  | Financing_program (** active factoring/securitisation/supplier finance, unmentioned *)
  | Restructuring_cash (** non-GAAP release; material restructuring cash in filing *)
  | Revision (** period-aligned CFO or net income changed after the release *)

val flag_name : flag -> string

type verdict =
  { usable : bool
  ; incremental : bool (** usable and at least one flag *)
  ; flags : flag list
  ; reasons : string list
  }

val judge : pit:(unit, string) result -> release -> filing -> verdict

(** Astra's floor: at least 27 % of pairs incremental. *)
val viable : incremental:int -> total:int -> bool

(** {1 Sampling} *)

type filing_ref =
  { accession : string
  ; ref_form : string
  ; filing_date : string
  ; ref_acceptance : string (** normalised *)
  ; items : string list
  ; primary_doc : string
  }

type issuer =
  { cik : int
  ; name : string
  ; sic : int option
  ; entity_type : string
  ; exchanges : string list
  ; category : string
  ; filings : filing_ref list
  }

val parse_submissions_json : string -> (issuer, string) result

(** Daily [form.YYYYMMDD.idx] rows for 10-Q and 10-K: form, CIK, date, accession. *)
val parse_form_index : string -> (string * int * string * string) list

(** SHA-256 hex of the accession: the frame order. *)
val order_key : string -> string

(** Metadata exclusions: non-operating entities, SIC 6000-6799 (finance, insurance,
    real estate, SPACs, REITs, funds), SIC 9995 and missing SIC, and issuers not listed
    on Nasdaq, NYSE or NYSE American. *)
val meta_eligible : issuer -> (unit, string) result

(** Document exclusions: shell companies; large accelerated filers with assets above
    $10bn; non-accelerated filers with assets below $50m. Unknown values keep the pair. *)
val doc_eligible : category:string -> filing -> (unit, string) result

(** Latest 8-K with Item 2.02 accepted in [[t - 21d, t)] of the filing. *)
val match_release : issuer -> filing_ref -> filing_ref option

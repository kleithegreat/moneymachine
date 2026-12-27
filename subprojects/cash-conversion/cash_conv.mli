(** Astra Run 2 Rank 2: does the 10-Q/10-K reveal cash-conversion or working-capital
    information that the preceding 8-K Item 2.02 earnings release did not?

    Frozen before any EDGAR request. Inputs are point-in-time SEC documents only: daily
    form indexes dated before 2026-11-01, filing index pages, full-submission SGML and the
    10-Q/10-K inline XBRL. No prices, returns or volumes; no live submissions JSON (it
    lists post-embargo filings and carries current, not as-of, metadata).
    Method and results: audit/context/2026-12-15-cash-conversion-blind-audit.md. *)

(** {1 Calendar and point-in-time order} *)

(** Days since 1970-01-01 of ["YYYY-MM-DD"] (or ["YYYYMMDD"]). *)
val days_of_date : string -> int option

(** ["June 30, 2026"], ["2026-06-30"] or ["20260630"] to days. *)
val days_of_any_date : string -> int option

(** Normalise ["20260805160512"], ["2026-08-05 16:05:12"] or ["2026-08-05T16:05:12.000Z"] to ["2026-08-05T16:05:12"].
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
  ; items : string list
    (** 8-K item numbers, from [ITEM INFORMATION:] titles or [<ITEMS>] lines *)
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
  ; exchanges : string list (** dei:SecurityExchangeName as displayed on the cover *)
  }

(** From a 10-Q/10-K primary document (inline XBRL HTML). *)
val extract_filing : string -> filing

(** A keyword mention counts only if its sentence carries no negation or
    standard-adoption boilerplate. *)
val active_mention : string -> string list -> bool

(** {1 Rules}

    Primary count: pairs whose 10-Q/10-K carries material cash-conversion information
    that is in neither the release nor the 20-line {!screen} (a [structural] flag).
    Secondary count: any flag, including information that is new only relative to the
    release. Unusable pairs count in the denominator. *)

(** What the release alone says. *)
type baseline =
  { b_ni : float option
  ; b_cfo : float option
  ; b_ratio : float option
  ; b_wc_lines : int
  ; b_flag : bool (** release itself shows weak conversion *)
  }

val baseline : release -> baseline

(** The strong 20-line baseline: a ratio screen over tagged statement values at filing
    receipt (CFO/NI, accruals, earnings and revenue growth, AR and inventory growth). The
    announcement return is left out: this audit reads no market data. *)
type screen =
  { s_conv : float option (** CFO / NI when NI > 0 *)
  ; s_accruals : float option (** (NI - CFO) / assets *)
  ; s_ni_growth : float option
  ; s_rev_growth : float option
  ; s_ar_growth : float option (** vs the comparative balance sheet *)
  ; s_inv_growth : float option
  ; s_weak : bool (** CFO/NI < 0.5 or accruals >= 5 % of assets *)
  ; s_bloat : bool
    (** AR or inventory up >= 1 % of assets and >= 20 pp beyond revenue growth *)
  }

val screen : filing -> screen

type flag =
  | Cash_flow_reveal
  (** release had no CFO/FCF; filing shows a conversion gap or WC swing *)
  | Balance_sheet_reveal (** release lacked AR/inventory; filing shows bloat *)
  | Financing_program
  (** active factoring/securitisation/supplier finance, unmentioned in the release;
      a tagged supplier-finance obligation must be >= 0.5 % of assets *)
  | Acquisition_distortion
  (** the screen reads bloat while acquisitions paid >= 1 % of assets *)
  | Deferred_revenue
  (** release lacks deferred revenue; its change >= max(25 % |CFO|, 1 % assets) *)
  | Restructuring_cash
  (** non-GAAP release; restructuring cash >= max(10 % |CFO|, 0.5 % assets) *)
  | Revision (** period-aligned CFO or net income changed after the release *)

val flag_name : flag -> string

(** Beyond both the release and the screen. [Cash_flow_reveal] and
    [Balance_sheet_reveal] are not: the screen reads them from tagged values. *)
val structural : flag -> bool

type verdict =
  { usable : bool
  ; incremental : bool (** usable and at least one flag *)
  ; structural_incremental : bool (** usable and at least one structural flag *)
  ; flags : flag list
  ; reasons : string list
  }

val judge : pit:(unit, string) result -> release -> filing -> verdict

(** Astra's floor: at least 27 % of pairs. *)
val viable : incremental:int -> total:int -> bool

(** The frozen call. PASS iff at least 10 structurally flagged pairs were inspected by
    hand and both the automated structural count and that count scaled by the hand-
    confirmed precision ([structural * confirmed / inspected], rounded down) clear
    {!viable}; otherwise KILL. *)
val call : structural:int -> total:int -> confirmed:int -> inspected:int -> string

(** {1 Sampling}

    Frame: 10-Q and 10-K rows of the daily form indexes in the audit window, in SHA-256
    order of accession; the first row per issuer only. A row is a pair when its index page
    passes {!sic_eligible}, an 8-K from the 21 days before passes {!release_ok}, and its
    primary document passes {!listed} and {!doc_eligible}. *)

(** Daily [form.YYYYMMDD.idx] rows for 10-Q, 10-K and 8-K: form, CIK, date, accession. *)
val parse_form_index : string -> (string * int * string * string) list

(** SHA-256 hex of the accession: the frame order. *)
val order_key : string -> string

(** A filing's [-index.htm] page. *)
type index_page =
  { ip_accept : string option (** normalised [Accepted] stamp *)
  ; ip_form : string option
  ; ip_period : string option
  ; ip_sic : int option
  ; ip_primary : string option (** [/Archives/edgar/data/...htm] of the form's row *)
  }

val parse_index_page : string -> index_page

(** SIC 6000-6799 (finance, insurance, real estate, SPACs, REITs, funds), 9995 and
    missing SIC are excluded. *)
val sic_eligible : int option -> (unit, string) result

(** The cover lists a class on Nasdaq or NYSE (including NYSE American). *)
val listed : filing -> (unit, string) result

(** Shell companies; large accelerated filers with assets above $10bn; non-accelerated
    filers with assets below $50m. Unknown values keep the pair. *)
val doc_eligible : filing -> (unit, string) result

(** 8-K accessions of the CIK in the index rows dated within 22 days before [date]
    (inclusive), latest first. *)
val release_candidates
  :  (string * int * string * string) list
  -> cik:int
  -> date:string
  -> string list

(** An 8-K with Item 2.02 that passes {!pit_check} against the filing's acceptance. *)
val release_ok : filing_accept:string -> submission -> (unit, string) result

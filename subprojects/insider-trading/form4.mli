(** Offline SEC Form 4 parser and the Astra Run 1 Rank 5 kill-test rules ("independent insider cash
    commitments"; audit/context/2026-12-15-rank5-form4-blind-audit.md).

    Everything here is pure: it reads EDGAR full-submission text and daily [form.*.idx] bodies that a caller
    fetched, and never touches prices or returns. The two decision rules ({!baseline} and {!structural}) share
    one entry threshold, so any disagreement comes from collapsing and reconciling, not from different cutoffs. *)

(** {1 Parsed filings} *)

type owner =
  { cik : string
  ; name : string
  ; director : bool
  ; officer : bool
  ; ten_pct : bool
  ; other : bool
  ; title : string (** [officerTitle] or [otherText] *)
  }

type ownership =
  | Direct
  | Indirect of string (** [natureOfOwnership], e.g. "By Trust" *)

type txn =
  { derivative : bool
  ; security : string
  ; date : string (** [YYYY-MM-DD] as filed *)
  ; code : string (** [transactionCode]: P, S, A, M, ... *)
  ; equity_swap : bool
  ; shares : float option
  ; price : float option
  ; acq_disp : string (** "A", "D" or "" *)
  ; owned_after : float option
  ; ownership : ownership
  ; underlying_shares : float option (** derivative rows only *)
  ; footnotes : string list (** texts of the footnotes this row references, in id order *)
  }

type filing =
  { accession : string
  ; form_type : string (** "4" or "4/A" *)
  ; filed : string (** [FILED AS OF DATE], [YYYYMMDD] *)
  ; accepted : string (** [ACCEPTANCE-DATETIME], [YYYYMMDDHHMMSS], US Eastern *)
  ; period : string
  ; issuer_cik : string (** leading zeros stripped *)
  ; issuer_name : string
  ; ticker : string
  ; aff10b5one : bool (** the 2023 Rule 10b5-1 checkbox *)
  ; owners : owner list
  ; txns : txn list
  ; all_footnotes : string list
  ; remarks : string
  }

(** Parse one [ownershipDocument]. Header fields default to [""]; raises [Failure] on input that is not a Form
    3/4/5 document. *)
val parse_xml
  :  ?accession:string
  -> ?form_type:string
  -> ?filed:string
  -> ?accepted:string
  -> string
  -> filing

(** Parse an EDGAR full-submission [.txt]: SEC header plus the embedded [<XML>] document. *)
val parse_submission : string -> filing

(** {1 Daily index} *)

type idx_row =
  { form : string
  ; company : string
  ; row_cik : string
  ; date_filed : string (** [YYYYMMDD] *)
  ; file : string (** e.g. [edgar/data/320193/0000320193-26-000001.txt] *)
  }

(** Rows of an EDGAR [form.YYYYMMDD.idx] body; header lines are skipped. *)
val parse_form_idx : string -> idx_row list

(** [0000320193-26-000001] from [edgar/data/320193/0000320193-26-000001.txt]. *)
val accession_of_file : string -> string

(** {1 Row classification (structural rule inputs)} *)

(** Rule 10b5-1 plans (checkbox or footnote) and other non-discretionary purchase plans (DRIP, ESPP, 401(k)).
    Both rules exclude these. *)
val is_plan : filing -> txn -> bool

(** A footnote ties the purchase to an issuer offering, private placement or purchase agreement. *)
val is_offering : txn -> bool

(** A footnote says the purchase was financed (loan, margin, borrowing, promissory note, financing). *)
val is_financed : txn -> bool

(** A derivative row that offsets long exposure: puts acquired, calls disposed of, or an equity swap. *)
val is_hedge : txn -> bool

(** [shares * price], 0 when either is missing. *)
val gross : txn -> float

(** {1 Packets and decisions} *)

type packet =
  { p_issuer : string
  ; p_name : string
  ; p_ticker : string
  ; filings : filing list (** acceptance order, one per accession *)
  }

(** The sample frame: issuers with at least one non-derivative [P] row in a filing with [filed = frame_date],
    ordered by their earliest such acceptance (ties by accession). The first [n] become packets holding every
    filing of that issuer in [filings] (the caller's window). *)
val sample : n:int -> frame_date:string -> filing list -> packet list

(** Both rules enter when dollars reach this or counted owners reach {!entry_owners}. *)
val entry_dollars : float

val entry_owners : int

type verdict =
  { v_issuer : string
  ; v_name : string
  ; v_ticker : string
  ; v_accessions : string list
  ; b_dollars : float (** baseline: gross non-plan P dollars, duplicates included *)
  ; b_owners : int (** baseline: distinct reporting persons with such rows *)
  ; b_enter : bool
  ; s_dollars : float (** structural: independent cash commitment *)
  ; s_groups : int (** structural: economic groups with positive independent cash *)
  ; s_enter : bool
  ; dup_dollars : float (** duplicate reports of one purchase, collapsed *)
  ; offering_dollars : float
  ; financing_dollars : float
  ; cluster_dollars : float
    (** >= 3 unrelated groups at one date and exact price: a bundled sale *)
  ; sale_offset_dollars : float
    (** same-group open-market sales netted against purchases *)
  ; hedge_dollars : float (** purchases of groups with a derivative offset *)
  }

(** The dumb baseline: raw non-plan open-market purchases, gross dollars and reporting-person count. *)
val baseline : packet -> float * int * bool

(** Baseline and the collapsed independent-cash-commitment rule on one packet. *)
val judge : packet -> verdict

(** The rules disagree on entry. *)
val switch : verdict -> bool

(** Human-readable deltas behind a verdict, empty when the rules saw the same purchases. *)
val reasons : verdict -> string list

(** Packets that change membership between the top [k] by baseline dollars and by structural dollars (half the
    symmetric difference). A secondary, rank-based view. *)
val rank_switches : int -> verdict list -> int

(** Tab-separated table, one row per verdict, with a header. *)
val render_tsv : verdict list -> string

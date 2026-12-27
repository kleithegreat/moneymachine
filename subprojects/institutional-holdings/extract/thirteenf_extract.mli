(** The SEC Form 13F data sets, as downloaded, to the price-stripped extracts {!Thirteenf} and [mm13f] read.

    The desktop's 2025 development runs did this projection by hand (audit/context/2026-12-15-wave18-local.md,
    PR 20 notes): SUBMISSION joined to COVERPAGE on accession, INFOTABLE without [VALUE] sorted by accession. This
    does the same from the archives themselves, records what was read and written, and never writes a value.

    {b Price-blind.} Every INFOTABLE column is either kept ({!Thirteenf.holding_columns}) or on the short list that
    is dropped unread ({!dropped_holding_columns}); any other column refuses the archive, so a new column cannot
    slip through. {b Nothing is dropped silently.} A holding row whose column count differs from its header is
    written as its first field alone, which {!Thirteenf} excludes as [malformed_row]; a submission without a cover
    page keeps blank cover fields, which {!Thirteenf} excludes as [report_type_unsupported]. Both are counted.

    A filing date, a period or a receipt on or after {!Thirteenf.embargo_start} refuses the whole run before any
    output is renamed into place. No network. *)

(** Raised for an archive that must not be extracted. The message names the member, a line and a reason. *)
exception Refused of string

(** INFOTABLE columns read past and never written: [VALUE] and the three voting-authority columns. *)
val dropped_holding_columns : string list

(** Columns of the other-manager output: [SOURCE_TABLE] ([OTHERMANAGER], the managers reporting for this filer on
    its cover page, or [OTHERMANAGER2], the managers included in its report), [ACCESSION_NUMBER],
    [SEQUENCENUMBER] (blank for [OTHERMANAGER]), [CIK], [FORM13FFILENUMBER], [CRDNUMBER], [NAME]. *)
val other_manager_columns : string list

type archive_report =
  { path : string (** the base name only *)
  ; sha256 : string option (** of the ZIP; [None] for a directory of members *)
  ; members : (string * string * int) list (** member, sha256 of its bytes, data rows *)
  ; first_filed : string
    (** earliest and latest FILING_DATE, [YYYY-MM-DD]; empty with no rows *)
  ; last_filed : string
  }

type report =
  { archives : archive_report list
  ; submissions : int
  ; holdings : int
  ; other_managers : int
  ; submissions_without_cover : int
  ; covers_without_submission : int
  ; malformed_cover_rows : int
    (** too few columns to read, or no accession in the first (a line break inside free text) *)
  ; malformed_other_manager_rows : int
  ; malformed_holding_rows : int
  ; holdings_without_submission : int
  ; receipts_applied : int
  ; outputs : (string * string) list (** file name, sha256 *)
  }

(** [run ?receipts ~out archives] writes [submissions.tsv], [holdings.tsv], [other_managers.tsv] and [extract.json]
    in the existing directory [out], refusing to replace any of them. Each archive is a ZIP or a directory holding
    [SUBMISSION.tsv], [COVERPAGE.tsv] and [INFOTABLE.tsv], and [OTHERMANAGER.tsv] and [OTHERMANAGER2.tsv] when the
    set has them. Members are matched by base name, whatever folder they sit in.

    Rows come out sorted by accession (stable within one), so the outputs do not depend on the order of
    [archives]. An accession in two archives is refused: the sets are published as disjoint, so a repeat means an
    archive was given twice.

    [receipts] is an optional TSV of [ACCESSION_NUMBER], [ACCEPTANCE_DATETIME] and [RECEIVED_AT] (either may be
    blank) joined to the submissions. The data sets carry only filing dates, so without it every filing is known
    only within {!Thirteenf.Filing_date_proxy}'s interval.

    Memory grows with submissions and with contiguous accession runs of INFOTABLE, not with its rows. *)
val run : ?receipts:string -> out:string -> string list -> report

val report_to_json : report -> Yojson.Safe.t

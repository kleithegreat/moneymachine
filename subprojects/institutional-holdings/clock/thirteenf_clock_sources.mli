(** Readers for offline SEC files, to {!Thirteenf_clock.evidence}. No network.

    {b The SEC layouts here come from general knowledge and were not checked against a real file.} Each one is an
    entry of {!assumptions} with the question that would settle it. A file that departs from its layout is refused
    ([Error]) and never half read. Messages name a file and a place, never the text of a filing.

    A filing date, report period, acceptance, listing time or live receipt on or after
    {!Thirteenf.embargo_start} is refused. A backfill time may fall there, since it dates our own download of an
    older filing. *)

(** How to read the [Z] on an API acceptance time. [Undecided] keeps both readings and supports no acceptance. *)
type api_zone =
  | Utc
  | Eastern_marked_z
  | Undecided

(** One EDGAR header: a full-submission [.txt], or a [.hdr.sgml]. Reads only up to the end of the header, so a
    document that quotes another filing's header adds nothing. Two layouts: labelled lines
    ([ACCESSION NUMBER:]) or tags ([<ACCESSION-NUMBER>]), with [<ACCEPTANCE-DATETIME>] in either. *)
val header : name:string -> string -> (Thirteenf_clock.evidence, string) result

(** One company's submissions JSON: parallel arrays under [filings.recent], or at the top level in an older page.
    [cik] is needed for an older page, which does not carry it. Only rows whose form starts with [13F] are kept. *)
val submissions_api
  :  zone:api_zone
  -> ?cik:string
  -> name:string
  -> string
  -> (Thirteenf_clock.evidence list, string) result

(** [master.idx], daily or quarterly: [CIK|Company Name|Form Type|Date Filed|Filename]. Gives a filing date and a
    filer, never a time. Only 13F forms are kept. *)
val master_index : name:string -> string -> (Thirteenf_clock.evidence list, string) result

(** Our own log, tab-separated with a header line: [ACCESSION_NUMBER], [EVENT] ([listed_absent],
    [listed_present], [received], [backfilled]), [AT_UTC], [CHANNEL], [SHA256] (blank for a listing). An absence
    may be logged only for a listing that would have shown the filing. *)
val own_log : name:string -> string -> (Thirteenf_clock.evidence list, string) result

(** The [submissions.tsv] that [mm13fextract] writes: the filings to be joined. A row with a malformed accession,
    CIK or date is refused. *)
val filings : name:string -> string -> (Thirteenf_clock.filing list, string) result

type assumption =
  { id : string
  ; assumed : string
  ; question : string (** for the external research team *)
  ; if_wrong : string
  }

(** Everything believed about SEC files and release times. All await verification. *)
val assumptions : assumption list

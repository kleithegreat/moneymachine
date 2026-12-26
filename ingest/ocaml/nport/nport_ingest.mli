(** One SEC N-PORT archive to one immutable ledger segment.

    {b Availability.} A filing is usable from its public receipt when one is supplied. Otherwise it is usable from the
    Eastern midnight after the later of its filing date and {!public_delay_days} days past its report date, because
    these reports are submitted before they are published. The SEC's acceptance time is stored and never used as a public time.

    {b Clocks that contradict each other} are counted and kept on the filing ([clock_conflict]): accepted after the
    filing date or more than seven days before it, or public before its acceptance or its filing date. Such a filing
    waits for the latest of every stated clock and the rule above, and readers treat it as in doubt.

    {b Memory.} One archive's filings are held in memory. Holdings go through a disk sort with a fixed budget, so
    memory does not depend on holdings per archive or on archives already in the ledger.

    {b Nothing is dropped silently.} Every row left out is counted by reason. A filing with a row that could not be
    read keeps [unreadable_rows > 0], so a missing holding is not mistaken for a sale. *)

(** 60: awaiting outside verification (wiki/systems/nport-ledger.md, question 2). *)
val public_delay_days : int

val filing_columns : string list

(** [run ~ledger archive] adds [ledger/segments/<id>] and returns its manifest. The segment appears whole or not at
    all. A filing whose first usable second falls in the protected window is left out and counted. Refuses an archive already present, an accession already in another segment, and any filing, report,
    acceptance or public date in the protected window.

    [series] limits holdings to the listed series; its hash goes in the manifest. The list must include closed funds.
    [receipts] is a TSV of [ACCESSION_NUMBER], [ACCEPTED_AT], [PUBLIC_AT] (UTC seconds or blank).
    [budget] is the sort budget in bytes, 48 MiB when absent. *)
val run
  :  ?series:string
  -> ?receipts:string
  -> ?budget:int
  -> ledger:string
  -> string
  -> Yojson.Safe.t

(** Header lines only: what each assumed member lacks and what it has that is never read. [true] when every needed
    column is there. *)
val schema : string -> bool * Yojson.Safe.t

(** A synthetic multi-quarter 13F market, written in the raw shape of the SEC data sets
    ([SUBMISSION], [COVERPAGE], [INFOTABLE], [OTHERMANAGER], [OTHERMANAGER2], one set per three filing months), so
    the whole path from archive to scored prediction can be rehearsed without a real filing.

    {b It plants a market, never a result.} The generator fixes how families trade and when they file. It does not
    see breadth, decisions, predictions or gates, and it writes no label file: whatever the pipeline finds, it has
    to find from the filings.

    {b The planted process.} Families belong to herds. Each quarter each herd draws a direction (up, down or
    flat) for each security, and each family follows its herd's direction for a held security with probability
    [follow_pct], drawing its own otherwise. Families file at a persistent lag after the quarter end, so early
    filers of a herd say something about its late filers and nothing about other herds'. Raw breadth mixes the
    herds. With [follow_pct = 0] directions are independent across families: nothing can predict them, whatever
    the reporting order. A family's quarterly flow scales all its positions, which is what adjusted breadth
    removes and raw breadth does not.

    {b Filing structure.} Families have one to three filers, joined on paper by a shared CRD, by an included
    other manager (reported from both sides) or by a notice naming the manager that reports for it, or joined by
    nothing but the same portfolio. Unaffiliated managers list a common subadviser with defined discretion. One
    family in twenty acquires another halfway, and says so only in later filings. A few filers amend (restate or
    add holdings), some long after the window; a few file twice for one period or late for the prior one. Some
    issuers have two share classes, and rows include notes, options and preferred shares.

    Everything is invented, [VALUE] is a meaningless constant, and every date is before
    {!Thirteenf.embargo_start}. The same [config] always gives the same bytes. *)

type config =
  { seed : int
  ; families : int
  ; herds : int
  ; securities : int
  ; positions : int (** mean positions per family, at least 30 *)
  ; follow_pct : int (** 0 to 100 *)
  ; lag_jitter : int (** days a family's lag moves between quarters, at most *)
  ; quarters : int (** 3 to 6 report periods, the last ending 2025-06-30 *)
  ; irregular : bool
    (** plant amendments, second originals, late priors, subadvisers, acquisitions and mixed row types; off
        leaves family links and herding only *)
  }

val default : config

(** One data set: its name (such as [01mar2025-31may2025_form13f]) and members, each a file name and its
    contents. *)
type set =
  { name : string
  ; members : (string * string) list
  }

type t =
  { sets : set list (** in filing order *)
  ; receipts : string
    (** acceptance times for every accession, as [mm13fextract --receipts] reads them *)
  ; planted_families : (string * string) list
    (** CIK to the planted family, for tests of family reconstruction only: never an input to the pipeline *)
  }

val generate : config -> t

(** Writes each set under [dir] as a ZIP, or as a folder of members with [~zip:false], and [receipts.tsv]. Refuses
    to replace anything. Returns the archive paths in filing order. *)
val write : ?zip:bool -> t -> string -> string list

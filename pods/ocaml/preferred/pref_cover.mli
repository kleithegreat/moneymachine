(** Ledger facts from the cover pages of periodic reports.

    A 10-K or 10-Q names each security registered on an exchange with its title,
    symbol and exchange. Old covers still name series that were called later, so
    they keep what today's symbol lists have lost.

    Assumed, from memory, and awaiting outside verification: the SEC publishes
    the tagged text of these reports as tab-separated [sub.tsv] and [txt.tsv]
    with the columns named in {!read}, one [dimh] value ties a security's title,
    symbol and exchange together, and [accepted] is New York time.

    A cover never proves a series eligible. It says nothing about calls or
    dividend status, and a title that doesn't say "convertible" settles nothing.
    Cover facts alone give a generous upper count, which can fail the screen and
    can't pass it. *)

type stats =
  { reports : int (** 10-K, 10-Q, 20-F and 40-F, without amendments *)
  ; reports_with_titles : int
  ; amendments : int (** ignored *)
  ; after_cutoff : int (** public from November 1, 2026: not read *)
  ; preferred : int (** cover entries read as preferred stock *)
  ; unclear : int (** titles that might be preferred stock, kept as unsettled *)
  }

type file =
  { name : string
  ; sha256 : string (** recorded on each fact read from it *)
  ; next : unit -> string option (** the next line *)
  }

(** Over any number of [(sub, txt)] pairs.
    [sub] needs [adsh cik name sic form accepted], [txt] needs
    [adsh tag ddate dimh coreg value]. Memory grows with reports and cover
    entries, not with the size of [txt].

    A series missing from its registrant's next tagged cover becomes [absent]
    that day. A report accepted after 17:30 or on a weekend counts as public at
    06:00 on the next weekday, an estimate that ignores holidays. *)
val read : (file * file) list -> (Pref_ledger.fact list * stats, string) result

type title =
  { kind : Pref_ledger.kind option (** [None]: can't tell *)
  ; converts : bool option
  ; cumulative : bool option
  }

(** [None] when the title is plainly something else, such as common stock. *)
val classify : string -> title option

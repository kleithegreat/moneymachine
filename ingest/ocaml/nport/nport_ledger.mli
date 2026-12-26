(** Holdings as they were public at a stated time.

    A {!snapshot} can only come from {!iter_as_of} or {!iter_latest}, and every one satisfies
    [filing.known_at <= at]. The types are private, so a caller cannot build one or move its date.

    Segments are merged while reading. One report's competing versions and one buffer pair per segment are in memory.

    {b Revisions.} An amendment is a complete form, so the version in force replaces the whole report. Publication
    decides what is visible. It does not decide which visible version prevails: see {!iter_as_of}. *)

type t

(** Opens every segment and checks each file's size against its manifest. *)
val open_dir : string -> t

val segments : t -> int

(** Public N-PORT filings that ingest could not place under a series and date (conflicting, unreadable or missing
    fields), so that no question about a date can see them. Above 0, "no fund holds more" cannot be concluded. *)
val unplaced : t -> int

(** Recomputes the hash of every file. Refuses the first that differs. *)
val verify : t -> unit

type basis =
  | Public_receipt
  | Filing_day_floor

type filing = private
  { accession : string
  ; cik : string
  ; registrant : string
  ; series : string (** [CIK:...] when the filing names no series *)
  ; series_name : string
  ; amendment : bool
  ; report_date : string
  ; filed : string
  ; accepted_at : int option (** never a public time *)
  ; known_at : int
  ; basis : basis
  ; clock_conflict : string
    (** [""], or how the stated filing, acceptance and public times contradict each other. [known_at] is then only the
        latest of them, not a time anyone can vouch for *)
  ; final_filing : bool
  ; unreadable_rows : int (** above 0, a missing holding may only be unread *)
  ; content : string (** digest of the holdings *)
  ; source_sha256 : string
  }

type holding =
  { security : string
  ; shares : int (** millionths of a share *)
  ; lots : int
  }

type version = private
  { v_filing : filing
  ; v_holdings : holding array
  }

type snapshot = private
  { filing : filing
  ; holdings : holding array (** by security *)
  ; alternatives : version list
    (** other visible readings of the same report that differ from this one and that nothing puts before or after it.
        Any of them may be the right one *)
  ; conflict : bool (** [alternatives] is not empty *)
  }

(** What the pass saw. [series] had at least one visible report. *)
type coverage =
  { series : int
  ; snapshots : int
  ; hidden : int (** filings not yet public at [at] *)
  ; superseded : int
  ; conflicts : int
  ; clock_conflicts : int (** visible filings whose stated times contradict each other *)
  ; missing_quarters : int
    (** consecutive reports of one series more than 100 days apart *)
  ; under_a_quarter : int
    (** consecutive reports less than 80 days apart. Historical public coverage is quarterly, so these mean a changed
        fiscal year or that the input is not what it is taken for *)
  ; closed : int (** the newest visible report says it is the last *)
  ; vanished : int (** no final report, and nothing newer than {!stale_after_days} days *)
  }

(** 190: a quarter, the 60-day delay and a month. A reporting choice, not a registered threshold. *)
val stale_after_days : int

(** For every series and report date in order, the version in force at [at] among those public by then.

    An amendment replaces an original filed no later. It replaces an earlier amendment only when both orders agree:
    filed later (by date, or by acceptance time on one date) and not public earlier. Whether filing or release decides
    between amendments released out of order is not known, so both are then kept: the later filed one as the snapshot,
    the other in [alternatives]. The same holds for two originals, where the first is the snapshot, and for any filing
    with a [clock_conflict]. Versions that say the same are one. *)
val iter_as_of : t -> at:int -> (snapshot -> unit) -> coverage

(** Only the newest visible report of each series, with its age in days at [at]. *)
val iter_latest : t -> at:int -> (snapshot -> age_days:int -> unit) -> coverage

val basis_code : basis -> string

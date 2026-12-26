(** Holdings as they were public at a stated time.

    A {!snapshot} can only come from {!iter_as_of} or {!iter_latest}, and every one satisfies
    [filing.known_at <= at]. The types are private, so a caller cannot build one or move its date.

    Segments are merged while reading. At most two snapshots and one buffer pair per segment are in memory. *)

type t

(** Opens every segment and checks each file's size against its manifest. *)
val open_dir : string -> t

val segments : t -> int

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

type snapshot = private
  { filing : filing
  ; holdings : holding array (** by security *)
  ; conflict : bool
    (** another visible version differs and no rule orders the two: a second original, or two amendments of one day *)
  }

(** What the pass saw. [series] had at least one visible report. *)
type coverage =
  { series : int
  ; snapshots : int
  ; hidden : int (** filings not yet public at [at] *)
  ; superseded : int
  ; conflicts : int
  ; missing_quarters : int
    (** consecutive reports of one series more than 100 days apart *)
  ; closed : int (** the newest visible report says it is the last *)
  ; vanished : int (** no final report, and nothing newer than {!stale_after_days} days *)
  }

(** 190: a quarter, the 60-day delay and a month. A reporting choice, not a registered threshold. *)
val stale_after_days : int

(** For every series and report date in order, the version in force at [at]: the last amendment public by then,
    otherwise the first original. A later original never replaces the first. *)
val iter_as_of : t -> at:int -> (snapshot -> unit) -> coverage

(** Only the newest visible report of each series, with its age in days at [at]. *)
val iter_latest : t -> at:int -> (snapshot -> age_days:int -> unit) -> coverage

val basis_code : basis -> string

(** Scheduling and receipt logging for the Study B prospective capture
    ([wiki/research/milestone-delays/index.md]).

    A poll fetches one target, timing the request on the lab clock, hands the
    bytes to {!Capture_b} for CAS storage and ledger rows, and then appends one
    receipt per HTTP request to an append-only JSONL log, whatever the outcome.
    Receipts are the record of monitoring: a failed, refused or skipped fetch is
    a receipt too, so a gap in coverage shows up as a gap between successful
    receipts ({!gaps}), never as silence. The fetcher is a parameter, so
    everything here runs offline in tests. *)

open! Core

type kind =
  | Ctgov_version
  | Ctgov_page
  | Edgar_getcurrent
[@@deriving sexp_of, equal, compare]

val kind_to_string : kind -> string
val kind_of_string : string -> (kind, string) Result.t

(** Active time of day in America/New_York, minutes after midnight:
    [start_min] inclusive, [end_min] exclusive. *)
type window =
  { start_min : int
  ; end_min : int
  }
[@@deriving sexp_of, equal, compare]

type target =
  { name : string
  ; kind : kind
  ; every_s : int (** minimum seconds between two fetch starts *)
  ; window : window option (** None: all day *)
  ; days : Day_of_week.t list (** ET weekdays; empty: every day *)
  ; lookback_days : int (** [{since}] in [url] is the ET date this many days back *)
  ; url : string
  }
[@@deriving sexp_of, equal, compare]

(** Parses [name=N,kind=K,every=S\[,window=HH:MM-HH:MM\]\[,days=mon+fri\]\[,lookback=D\],url=U].
    [url] comes last and takes the rest of the string, commas included. *)
val target_of_spec : string -> (target, string) Result.t

val target_to_spec : target -> string

(** Whether [target] is inside its ET window and weekdays at [utc_ns]. *)
val active : target -> utc_ns:int64 -> bool

(** Whether a fetch of [target] should start at [now_utc_ns], given the start of
    the previous attempt. After a failed attempt ([last_failed]) the wait is
    [min every_s retry_s], so a daily sweep retries within its window. *)
val due
  :  ?last_failed:bool
  -> target
  -> now_utc_ns:int64
  -> last_start_utc_ns:int64 option
  -> bool

val retry_s : int

(** [url] with [{since}] replaced by the ET date [lookback_days] before
    [fetch_start_utc_ns], and with [pageToken] appended when given. *)
val request_url : target -> fetch_start_utc_ns:int64 -> page_token:string option -> string

type response =
  { status : int
  ; body : string
  ; date : string option (** the HTTP Date header, verbatim *)
  }

type failure =
  { stage : string (** connect, tls, head, body, timeout, config *)
  ; reason : string
  }

type fetch = url:string -> (response, failure) Result.t

type outcome =
  | Ingested of
      { rows : int
      ; next_page_token : string option
      ; possible_overflow : bool
        (** every entry of a full EDGAR feed is new since the previous poll: some
          filings may have scrolled past unseen *)
      }
  | Identical
  (** a version or feed body byte-equal to the target's previous ingested one:
      the ledger is untouched and this receipt alone records the observation *)
  | Http_error of int
  | Transport of failure
  | Rejected of string (** the body would not parse or could not be stored *)
[@@deriving sexp_of]

type receipt =
  { target : string
  ; kind : kind
  ; url : string
  ; page : int (** 0 for the first request of a poll *)
  ; lab_fetch_start_utc_ns : int64
  ; lab_receipt_complete_utc_ns : int64
  ; http_status : int option
  ; bytes : int
  ; body_sha256 : string option
  ; http_date : string option
  ; outcome : outcome
  }
[@@deriving sexp_of]

val is_success : receipt -> bool
val receipt_to_yojson : receipt -> Yojson.Safe.t
val receipt_of_yojson : Yojson.Safe.t -> (receipt, string) Result.t
val append_receipt : path:string -> receipt -> (unit, string) Result.t
val read_receipts : path:string -> (receipt list, string) Result.t

(** Per-target memory between polls of one process. *)
type memory

val fresh_memory : unit -> memory

(** Seeds each target's last attempt from an existing receipt log, so that a
    restart does not refetch early. *)
val memory_of_receipts : receipt list -> memory

val last_start : memory -> target:string -> int64 option

(** Whether the target's most recent poll failed (see {!sweeps}). *)
val last_failed : memory -> target:string -> bool

(** Each poll of [target] in [receipts] (log order) as its page-0 fetch start and
    whether it succeeded: its last page succeeded and left no [nextPageToken]
    unfetched. *)
val sweeps : receipt list -> target:string -> (int64 * bool) list

(** Runs one poll of [target]: one request, or for [Ctgov_page] one request per
    page until no [nextPageToken] or [max_pages]. Appends each receipt as it is
    made and returns them in order. [between_pages] runs before each further
    page (the CLI sleeps there), and [should_stop] is checked around it, so a
    stop request ends a sweep early, as a failed sweep. Every page asks for
    the [{since}] date of the sweep's first request. An [Error] means a receipt
    could not be written; the poller must stop rather than capture unrecorded. *)
val poll
  :  ?max_pages:int
  -> ?between_pages:(unit -> unit)
  -> ?should_stop:(unit -> bool)
  -> ?level:int
  -> clock:(unit -> int64)
  -> fetch:fetch
  -> root:string
  -> ledger_path:string
  -> receipts_path:string
  -> memory:memory
  -> target
  -> (receipt list, string) Result.t

type gap =
  { gap_target : string
  ; from_utc_ns : int64
  ; to_utc_ns : int64
  ; active_s : int (** seconds of active window inside the gap *)
  }
[@@deriving sexp_of, equal]

(** Stretches of [\[from_utc_ns, to_utc_ns)] in which [target] was active for
    more than [tolerance] (default 2) times its cadence, [min every_s] and one
    day's window, with no successful poll ({!sweeps}) starting. Active time is
    counted by whole UTC minutes strictly inside the stretch. *)
val gaps
  :  ?tolerance:int
  -> target
  -> receipts:receipt list
  -> from_utc_ns:int64
  -> to_utc_ns:int64
  -> gap list

val gap_to_yojson : gap -> Yojson.Safe.t

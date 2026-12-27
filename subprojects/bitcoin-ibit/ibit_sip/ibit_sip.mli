(** Historical IBIT association experiment (H-1, W23 23F): the offline adapter from saved
    responses of the provider's historical SIP quote endpoint to {!Ibit_quotes} events.

    It plans requests, checks the pagination, retry and rate-limit record of a fetch that
    something else performed, and normalizes the saved pages one session at a time. It has
    no network, clock, file or credential access: every time and every byte is an argument.
    Synthetic responses only: nothing here has seen target data.

    What the provider is known to send comes from three repository records and nothing
    else: audit/context/2026-12-15-wave17-preflight.md (Broker documentation),
    audit/context/2026-12-16-duet-closeout.md (Alpaca) and
    audit/context/2026-12-15-astra-run1-gate1-verification.md (§B, streaming schema). What
    they do not settle is either explicit configuration ({!wire}, {!policy}), a documented
    {!supplement}, or a HOLD. {!unresolved} lists all of it. *)

(** {1 Time} *)

(** [YYYY-MM-DDTHH:MM:SS[.f{1,9}](Z|+HH:MM|-HH:MM)] to nanoseconds since the epoch,
    exactly. [None] for anything else, more than nine digits, a leap second, or a year
    outside [1970, 2261]. *)
val ns_of_rfc3339 : string -> int option

(** UTC with nine fractional digits. *)
val rfc3339_of_ns : int -> string

(** Nanoseconds to {!Ibit_quotes} milliseconds, rounded {b up}: a quote is never moved
    earlier. For a mark at a whole millisecond [x], [ceil_ms t <= x] exactly when
    [t <= x], so rounding never changes which quote is the last at or before a mark, and
    quotes that share a rounded millisecond keep their order through [seq]. It does
    understate a quote's age by under 1 ms, which {!label} corrects. *)
val ceil_ms : int -> int

(** 2026-04-03T00:00:00Z, inclusive, and 2026-11-01T00:00:00Z, exclusive. *)
val archive_start_ns : int

val cutoff_ns : int

(** 2025-11-03T00:00:00Z: documented sizes are shares from this date and round lots
    before it. *)
val shares_since_ns : int

(** {1 Sessions} *)

(** One session's request window, both ends inclusive at the provider. *)
type window =
  { date : int (** ET day, days since 1970-01-01 *)
  ; start_ns : int
  ; end_ns : int
  }

type window_fault =
  | Reversed
  | Before_archive
  | Reaches_cutoff (** the inclusive end is at or after the cutoff *)
  | Round_lot_era (** before {!shares_since_ns}: sizes would not be shares *)
  | Not_that_day (** an end falls on another ET day than [date] *)
  | Not_a_session (** weekend or {!Hl_flow_shock.nyse_2026_closed} *)
  | Not_after_previous (** unsorted, repeated or overlapping *)

val window_fault_name : window_fault -> string

(** The full regular session, [09:30:00 ET, 16:00:00 ET - 1 ns] (parent §4.1). It does not
    know shortened days: leave them out of the session list, as H-1 does. *)
val regular_session : int -> window

(** Every fault of one window on its own. *)
val window_faults : window -> window_fault list

(** One session a line: [YYYY-MM-DD] for {!regular_session}, or
    [YYYY-MM-DD<TAB>start<TAB>end] in RFC-3339. Blank lines and [#] comments are skipped.
    A list of plain dates is the desktop handoff's own [--sessions] format. *)
val parse_sessions : string -> (window list, string) result

(** [YYYY-MM-DD]. *)
val date_name : int -> string

(** {1 Requests} *)

(** Request and response names the repository does not evidence. Nothing has a default.
    [feed], [start] and [end] are evidenced and fixed. *)
type wire =
  { doc_sha256 : string (** the schema document these names were read from *)
  ; endpoint : string (** [https://...] with no query, fragment or user part *)
  ; symbol_param : string option
    (** [None]: the symbol is a path segment of [endpoint], which must then hold [IBIT] *)
  ; sort_param : string
  ; sort_ascending : string (** the value that asks for ascending time *)
  ; limit_param : string
  ; page_limit : int
  ; token_param : string
  ; quotes_key : string (** response: the array of quotes *)
  ; symbol_key : string
  ; next_token_key : string (** response: string, or [null] on the last page *)
  }

type policy =
  { calls_per_minute : int
    (** at most {!documented_calls_per_minute}; every attempt counts *)
  ; backoff_ms : int list (** wait before each retry; its length is the retry count *)
  ; max_pages : int (** per request; a chain longer than this fails *)
  }

(** 200: the free Basic plan's historical calls per minute. *)
val documented_calls_per_minute : int

type config =
  { wire : wire
  ; policy : policy
  }

val config_faults : config -> string list

(** Strict JSON object with exactly the fields of {!wire} and {!policy}
    ([symbol_param] may be [null]). *)
val parse_config : string -> (config, string) result

type request =
  { index : int
  ; window : window
  ; query : string (** canonical: sorted parameters, percent-encoded, [feed=sip] *)
  ; id : string (** SHA-256 of [query] *)
  }

type plan

(** One request per window, in order, or every fault with the window's position. The query
    has no price adjustment, currency or credential parameter. *)
val plan : config -> window list -> (plan, string list) result

val requests : plan -> request list

(** {1 Pages} *)

type side_price =
  | Zero
  | Price of Ibit_cost.price

(** One quote, exact: prices from the JSON literals, never through a float. *)
type row =
  { raw_time : string (** as received *)
  ; time_ns : int
  ; bid : side_price
  ; ask : side_price
  ; bid_size : int
  ; ask_size : int
  ; bid_exchange : string
  ; ask_exchange : string
  ; conditions : string list
  ; tape : string
  }

type row_fault =
  | Not_an_object
  | Duplicate_key of string
  | Missing_field of string
  | Bad_field of string (** wrong type, or a value outside its domain *)
  | Unknown_field of string
  (** a field outside the evidenced schema could be the sequence, receipt or
        cancellation this adapter says is absent, so it is never skipped *)
  | Wrong_symbol
  | Unknown_tape
  | Protected_time (** at or after the cutoff; checked before any other fault *)

val row_fault_name : row_fault -> string

type page =
  { rows : (row, row_fault) result array
  ; next_token : string option
  }

type page_fault =
  | Not_json
  | Envelope of row_fault (** the response object itself *)

(** Fields [t ax ap as bx bp bs c z] are required; [S] ([IBIT]) and [T] ([q]) are
    allowed. *)
val parse_page : wire -> string -> (page, page_fault) result

(** {1 Fetch record}

    A pure state machine over caller-supplied times (UTC ms). It says what may be sent and
    when, and checks what was. Requests run in plan order, one call at a time. *)
module Fetch : sig
  type t

  type call =
    { request : request
    ; page : int (** from 0 *)
    ; attempt : int (** from 1 *)
    ; token : string option
    ; query : string (** the request's query, plus the page token *)
    }

  type failure =
    | Retries_exhausted
    | Client_error of int (** a 4xx other than 429: stops the whole plan *)
    | Unexpected_status of int
    | Invalid_page of page_fault
    | Token_loop
    | Empty_page_with_token
    | Duplicate_page (** a body already received for this request *)
    | Page_regression (** starts before the previous page ended *)
    | Page_overlap (** repeats a quote of the previous page's last instant *)
    | Over_page_limit
    | Too_many_pages
    | Outside_window
    | Protected_quote (** dated at or after the cutoff: stops the whole plan *)

  val failure_name : failure -> string

  type action =
    | Send of call
    | Wait_until of int (** backoff, rate limit, or the 15-minute age of the window *)
    | Finished
    | Stopped of failure

  val start : plan -> t
  val next : t -> now_ms:int -> action

  type outcome =
    | Response of
        { status : int
        ; body : string
        }
    | Timeout

  type progress =
    | Page of
        { call : call
        ; page : page
        ; last : bool
        }
    | Retry (** 429, 5xx, a timeout, or a 200 whose body is not JSON (a cut transfer) *)
    | Failed of failure

  type misuse =
    | Clock_regression
    | Sent_too_early of int (** not allowed before this time *)
    | Not_the_due_call
    | Nothing_due

  val misuse_name : misuse -> string

  (** The call must be the one {!next} gives at [sent_ms]. *)
  val record
    :  t
    -> call
    -> sent_ms:int
    -> done_ms:int
    -> outcome
    -> (t * progress, misuse) result

  type status =
    | Not_attempted
    | Truncated of int (** pages received; the last named a further page or failed *)
    | Complete of int
    | Failed_request of failure

  val status : t -> request -> status

  (** One row per attempt, failed ones included. *)
  type entry =
    { request_id : string
    ; page : int
    ; attempt : int
    ; token_sha256 : string option
    ; result : string (** HTTP status, or [timeout] *)
    ; sent_ms : int
    ; done_ms : int (** retrieval time: never a receipt or availability time *)
    ; bytes : int
    ; body_sha256 : string option
    ; disposition : string
    }

  (** In call order. *)
  val ledger : t -> entry list
end

(** {1 Documented supplements}

    What the quote schema does not say. Each needs the document it came from; the adapter
    records the claim and cannot verify it. [None] is a HOLD, never a default. *)

type evidence =
  { doc : string
  ; sha256 : string
  }

type 'a documented =
  { evidence : evidence
  ; value : 'a
  }

type meaning =
  | Firm
  | Non_firm
  | Withdraws
  | Halts (** lasts until a documented {!Resumed} *)

type status =
  | Halted
  | Resumed

type status_event =
  { at_ns : int
  ; avail_ns : int option
  ; status : status
  }

type correction =
  { target_ns : int (** the corrected quote's exact time; must name one quote *)
  ; at_ns : int
  ; avail_ns : int option
  ; replacement : Ibit_quotes.quote option (** [None] cancels *)
  }

(** A complete list for [\[from_ns, to_ns\]]. An empty list is a documented absence. *)
type 'a covering =
  { from_ns : int
  ; to_ns : int
  ; list : 'a list (** ascending [at_ns] *)
  }

type supplement =
  { nbbo : evidence option (** each row is the consolidated best bid and offer *)
  ; time_semantics : evidence option (** what [t] marks *)
  ; tie_order : evidence option
    (** rows with one timestamp are listed in dissemination order *)
  ; absent_side : evidence option (** a zero price or size means no quote on that side *)
  ; conditions : ((string * string) * meaning) list documented option
    (** by (tape, code); code [""] stands for an empty list *)
  ; availability : (int -> int option) documented option
    (** event ns to documented historical availability ns, never a retrieval time *)
  ; halts : status_event covering documented option
  ; corrections : correction covering documented option
  }

val nothing_documented : supplement

(** Strict JSON; see wiki/systems/ibit-sip.md for the layout. *)
val parse_supplement : string -> (supplement, string) result

(** {1 Open questions} *)

type capability =
  | Label_clock
  | Availability
  | Nbbo
  | Time_semantics
  | Tie_order
  | Corrections
  | Halt_status
  | Condition_codes
  | Absent_side
  | Response_schema
  | Request_parameters
  | History
  | Rate_limit
  | Rounded_age
  | Size_unit
  | Rights

type enforcement =
  | Held (** a session is held until the supplement documents it *)
  | Configured (** the operator must state it in {!config}, naming the document *)
  | Reported (** for a human; this adapter cannot see it *)

type item =
  { capability : capability
  ; name : string
  ; evidence : string (** what the repository records say *)
  ; resolution : string (** the decision or document that settles it *)
  ; enforcement : enforcement
  }

(** Most consequential first. *)
val unresolved : item list

val capability_name : capability -> string

(** {1 Normalized sessions} *)

type hold_kind =
  | Undocumented of capability
  | Condition of
      { tape : string
      ; code : string
      }
  | Row of row_fault
  | Order_regression (** a quote earlier than the one before it *)
  | Mixed_tape
  | Empty_session
  (** a complete response with no quotes: a quiet market and missing history look the
        same *)
  | Fetch of Fetch.status (** truncated, failed or never attempted: not "no quotes" *)
  | Supplement of string

val hold_name : hold_kind -> string

(** [first] places the first case by page and row. It never holds a price or size. *)
type hold =
  { kind : hold_kind
  ; count : int
  ; first : string
  }

(** Counts and times only: no price or size, so a schema and coverage audit stays blind. *)
type coverage =
  { pages : int
  ; rows : int
  ; quotes : int (** rows that parsed *)
  ; locked_or_crossed : int
  ; absent_sides : int (** rows with a zero price or size *)
  ; identical_ties : int (** rows repeating the content of one at the same instant *)
  ; ambiguous_groups : int (** instants with differing quotes and no documented order *)
  ; ambiguous_quotes : int
  ; ambiguous_ms : int
    (** whole-millisecond marks in the window whose state would be such an instant *)
  ; undated : int (** events without documented availability *)
  ; first_ns : int option
  ; last_ns : int option
  ; gaps : int (** intervals between quotes longer than the 2 s age limit *)
  ; longest_gap_ns : int
  ; uncovered_ns : int (** window time with no quote at most 2 s old, edges included *)
  }

(** Where an event came from. Supplement events have [page = -1]. *)
type origin =
  { page : int
  ; row : int
  ; raw_time : string
  ; time_ns : int
  }

type session =
  { request : request
  ; holds : hold list
  ; coverage : coverage
  ; events : Ibit_quotes.event list
    (** in [seq] order from 1. [seq] is this adapter's: file order, given only when times
        strictly increase, equal-time rows are identical, or [tie_order] is documented.
        It is not a provider sequence number. Empty when any hold other than
        [Undocumented Availability] exists. *)
  ; origins : origin array (** by [seq - 1] *)
  ; events_sha256 : string option (** of the canonical event rows, when there are any *)
  ; file_sha256 : string option (** of {!export}'s bytes, for a session without a hold *)
  }

(** The session's {!Ibit_quote_file} bytes: [None] with any hold, or without events. *)
val export : session -> string option

(** [Ok] only when [holds] is empty. *)
type joined

val join : session -> (joined, string list) result

type label_error =
  | Mark_outside_window of int
  | Quotes of Ibit_quotes.label_error

(** {!Ibit_quotes.label} on the {!Ibit_quotes.Receipt_causal} clock, with the registered
    2 s age limit applied to exact nanoseconds: a quote 2 s and 1 ns old is [Stale 2001].
    A mark outside the requested window is an error, since later quotes were never asked
    for. *)
val label
  :  joined
  -> additions:Ibit_cost.addition list
  -> Ibit_quotes.schedule
  -> (Ibit_quotes.label, label_error) result

(** {1 Replay of a saved fetch} *)

type attempt =
  { request_id : string
  ; page : int
  ; attempt : int
  ; sent_ms : int
  ; done_ms : int
  ; outcome : unit -> Fetch.outcome (** read when reached, dropped after *)
  }

type summary =
  { request : request
  ; holds : hold list
  ; coverage : coverage
  ; events : int
  ; events_sha256 : string option
  ; file_sha256 : string option
  }

type run =
  { fetch : Fetch.t
  ; sessions : summary list (** plan order, every request *)
  }

(** Replays the attempts through {!Fetch} and hands each session over as its request ends;
    requests left over at the end are handed over as holds. Only one session's quotes are
    held at a time, unless [on_session] keeps them. [Error] when the record contradicts
    the state machine. *)
val replay
  :  plan
  -> supplement
  -> attempt Seq.t
  -> on_session:(session -> unit)
  -> (run, string) result

val ready : run -> bool

(** {1 Target provenance}

    {!Ibit_manifest} freezes the source side and has no place for quotes; it is unchanged.
    This is a separate record, made after it, that names its digest. *)

type provenance =
  { code : Ibit_manifest.code
  ; license : string
  ; source_manifest : string (** digest of the frozen {!Ibit_manifest} *)
  ; pretarget_sha256 : string (** {!Ibit_pretarget.identity} *)
  ; approval_sha256 : string (** of the approval file *)
  ; supplement_sha256 : string option (** of the supplement file's bytes *)
  }

(** [mm-ibit-sip-target/3]. *)
val normalizer_version : string

(** Canonical text: configuration, documents, requests, every attempt with its raw body
    hash and retrieval time, and every session's holds, coverage and event digest. Cells
    are tab-separated and escaped as in {!Ibit_manifest.render}. The last section is the
    SHA-256 of everything before it. *)
val render_provenance
  :  provenance
  -> plan
  -> supplement
  -> run
  -> (string, string list) result

type recorded =
  { r_manifest : string
  ; r_pretarget : string
  ; r_approval : string
  ; r_sessions : (string * recorded_session) list (** by [YYYY-MM-DD], plan order *)
  }

and recorded_session =
  | Ready of string (** [file_sha256] *)
  | On_hold

(** Whether a file is {!render_provenance}'s output, whole and unedited. *)
val own_provenance : string -> bool

(** What a later step needs from {!render_provenance}'s text. It checks shape only:
    {!Ibit_blind_audit} first checks that a signature covers these exact bytes. *)
val read_provenance : string -> (recorded, string) result

(** Lowercase hex SHA-256. *)
val sha256 : string -> string

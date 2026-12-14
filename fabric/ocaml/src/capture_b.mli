(** Offline prospective capture core for Study B (ClinicalTrials.gov v2 and
    SEC EDGAR [getcurrent] Atom), append-only CAS/JSONL ledger, and
    point-in-time / Reg S-T Rule 13 cutoff eligibility. *)

open! Core

type ctgov_version =
  { api_version : string
  ; data_timestamp : string
  }
[@@deriving sexp_of, equal, compare]

type ctgov_study =
  { nct_id : string
  ; last_update_post_date : string
  ; primary_completion_date : string option
  ; primary_completion_date_type : string option
  ; overall_status : string
  ; brief_title : string
  }
[@@deriving sexp_of, equal, compare]

type ctgov_studies_page =
  { studies : ctgov_study list
  ; next_page_token : string option
  }
[@@deriving sexp_of, equal, compare]

type edgar_entry =
  { accession : string
  ; cik : string
  ; form : string
  ; updated : string
  ; acceptance_datetime : string option
  }
[@@deriving sexp_of, equal, compare]

type edgar_feed =
  { feed_updated : string option
  ; entries : edgar_entry list
  }
[@@deriving sexp_of, equal, compare]

val parse_ctgov_version : string -> (ctgov_version, string) Result.t
val parse_ctgov_study : string -> (ctgov_study, string) Result.t
val parse_ctgov_studies_page : string -> (ctgov_studies_page, string) Result.t
val parse_edgar_atom : string -> (edgar_feed, string) Result.t
val parse_timestamp_utc_ns : string -> (int64, string) Result.t

(** Parses an ISO-8601 timestamp (with offset or [Z]) or a 14-digit SEC EDGAR
    [YYYYMMDDHHMMSS] Eastern Time timestamp into UTC nanoseconds. *)
val parse_acceptance_datetime_utc_ns : string -> (int64, string) Result.t

(** Converts an America/New_York wall-clock date and time (handling EST [-05:00]
    and EDT [-04:00]) into UTC nanoseconds. Rejects ambiguous fall-back hour or
    non-existent spring-forward gap unless disambiguated by an ISO offset. *)
val et_to_utc_ns
  :  date:Date.t
  -> hour:int
  -> minute:int
  -> ?second:int
  -> ?nanosecond:int
  -> unit
  -> (int64, string) Result.t

(** Converts UTC nanoseconds into
    [(date, hour, minute, second, nanosecond, utc_offset_seconds)] in
    America/New_York time (EST [-18000] or EDT [-14400]). *)
val utc_ns_to_et : int64 -> Date.t * int * int * int * int * int

val format_utc_ns_iso : int64 -> string
val format_et_iso : int64 -> string

(** Monday 10:00:00 ET cutoff in UTC nanoseconds; errors if [date] is not Monday. *)
val monday_cutoff_utc_ns : Date.t -> (int64, string) Result.t

val is_us_federal_holiday : Date.t -> bool
val is_sec_business_day : Date.t -> bool
val next_business_day : ?is_business_day:(Date.t -> bool) -> Date.t -> Date.t

(** SEC Reg S-T Rule 13 earliest public dissemination timestamp in UTC
    nanoseconds for a filing accepted at [acceptance_utc_ns]. Filings accepted
    strictly after 17:30:00 ET (or on a non-business day) cannot be treated as
    publicly disseminated before 06:00:00 ET on the next business day; weekday
    pre-06:00 ET acceptances wait until 06:00:00 ET the same business day. *)
val reg_st_earliest_dissemination_utc_ns
  :  ?is_business_day:(Date.t -> bool)
  -> int64
  -> (int64, string) Result.t

type eligibility =
  | Eligible of { effective_public_utc_ns : int64 }
  | Ineligible of
      { reason : string
      ; effective_public_utc_ns : int64 option
      }
[@@deriving sexp_of, equal, compare]

val is_eligible : eligibility -> bool
val eligibility_to_yojson : eligibility -> Yojson.Safe.t

val check_edgar_eligibility
  :  ?is_business_day:(Date.t -> bool)
  -> cutoff_utc_ns:int64
  -> lab_fetch_start_utc_ns:int64
  -> lab_receipt_complete_utc_ns:int64
  -> updated_utc_ns:int64
  -> acceptance_datetime_utc_ns:int64 option
  -> unit
  -> eligibility

type source =
  | Ctgov_version
  | Ctgov_study
  | Edgar_getcurrent
[@@deriving sexp_of, equal, compare]

val source_to_string : source -> string
val source_of_string : string -> (source, string) Result.t

type state =
  | Unchanged
  | Modified
  | Missing_or_withdrawn
[@@deriving sexp_of, equal, compare]

val state_to_string : state -> string
val state_of_string : string -> (state, string) Result.t

type summary =
  | Summary_ctgov_version of ctgov_version
  | Summary_ctgov_study of ctgov_study
  | Summary_edgar_entry of edgar_entry
  | Summary_absent of
      { reason : string
      ; http_status : int option
      }
[@@deriving sexp_of, equal, compare]

type ledger_row =
  { lab_fetch_start_utc_ns : int64
  ; lab_receipt_complete_utc_ns : int64
  ; source : source
  ; entity_key : string
  ; sha256_raw : string option
  ; state : state
  ; summary : summary
  }
[@@deriving sexp_of, equal, compare]

type observation =
  | Present of { sha256_raw : string }
  | Absent_or_404
[@@deriving sexp_of, equal]

val next_state : prev:ledger_row option -> observation -> state
val ledger_row_to_yojson : ledger_row -> Yojson.Safe.t
val ledger_row_of_yojson : Yojson.Safe.t -> (ledger_row, string) Result.t
val read_ledger : path:string -> (ledger_row list, string) Result.t
val append_ledger_row : path:string -> ledger_row -> (unit, string) Result.t
val append_ledger_rows : path:string -> ledger_row list -> (unit, string) Result.t

val latest_for_entity
  :  ledger_row list
  -> source:source
  -> entity_key:string
  -> ledger_row option

val active_entities : ledger_row list -> source:source -> string list

(** Incremental view of one ledger file: the latest row per source and entity,
    as [latest_for_entity] would compute it from [read_ledger]. A refresh reads
    only the bytes appended since the last one, so the per-capture cost is
    bounded by the new rows, not by the ledger's length.

    The capture functions below keep one shared index per ledger path for the
    life of the process. Each capture refreshes, decides states and appends
    while holding the ledger's exclusive lock.

    A refresh fails closed, and leaves the index unchanged, if the file was
    replaced (inode changed), shrank, no longer ends with the row last indexed,
    ends with an incomplete row, or holds a malformed row. It does not reread
    earlier bytes: [read_ledger] remains the full validation. *)
module Ledger_index : sig
  type t

  val create : path:string -> t

  (** The index used by the capture functions for [path] in this process. *)
  val shared : path:string -> t

  val path : t -> string
  val refresh : t -> (unit, string) Result.t
  val latest : t -> source:source -> entity_key:string -> ledger_row option
  val active_entities : t -> source:source -> string list

  (** Bytes of the ledger file indexed so far. *)
  val offset : t -> int

  (** Rows indexed so far. *)
  val rows : t -> int

  (** Bytes this index has read from disk, cumulative. A cost counter for tests. *)
  val bytes_read : t -> int
end

val check_row_eligibility
  :  ?is_business_day:(Date.t -> bool)
  -> cutoff_utc_ns:int64
  -> ledger_row
  -> eligibility

val capture_ctgov_version
  :  ?uri_prefix:string
  -> ?level:int
  -> root:string
  -> ledger_path:string
  -> lab_fetch_start_utc_ns:int64
  -> lab_receipt_complete_utc_ns:int64
  -> string
  -> (ledger_row * Cas.record, string) Result.t

val capture_ctgov_study
  :  ?uri_prefix:string
  -> ?level:int
  -> root:string
  -> ledger_path:string
  -> lab_fetch_start_utc_ns:int64
  -> lab_receipt_complete_utc_ns:int64
  -> string
  -> (ledger_row * Cas.record, string) Result.t

val capture_ctgov_studies_page
  :  ?uri_prefix:string
  -> ?level:int
  -> root:string
  -> ledger_path:string
  -> lab_fetch_start_utc_ns:int64
  -> lab_receipt_complete_utc_ns:int64
  -> string
  -> (ledger_row list * Cas.record, string) Result.t

val capture_edgar_feed
  :  ?uri_prefix:string
  -> ?level:int
  -> root:string
  -> ledger_path:string
  -> lab_fetch_start_utc_ns:int64
  -> lab_receipt_complete_utc_ns:int64
  -> string
  -> (ledger_row list * Cas.record, string) Result.t

val capture_http_404
  :  ?uri_prefix:string
  -> ?level:int
  -> ?raw_body:string
  -> root:string
  -> ledger_path:string
  -> source:source
  -> entity_key:string
  -> lab_fetch_start_utc_ns:int64
  -> lab_receipt_complete_utc_ns:int64
  -> unit
  -> (ledger_row * Cas.record option, string) Result.t

val capture_sweep_missing
  :  ledger_path:string
  -> source:source
  -> observed_entity_keys:string list
  -> lab_fetch_start_utc_ns:int64
  -> lab_receipt_complete_utc_ns:int64
  -> (ledger_row list, string) Result.t

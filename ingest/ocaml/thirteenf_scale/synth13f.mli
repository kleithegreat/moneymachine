(** Deterministic synthetic Form 13F extracts at full-history scale, for the {!Thirteenf} ingest (20G).

    Everything is invented: accessions, CIKs, CUSIPs, issuer names and share counts. No SEC data is read and no
    value, price or ticker is produced. The output has the shape of the price-stripped TSVs that [mm13f] reads
    ({!Thirteenf.submission_columns}, {!Thirteenf.holding_columns}, {!Thirteenf.split_columns}), with heavy-tailed
    filing sizes, amendments, notices, ties, proxy-dated filings, duplicates and malformed rows planted at small
    rates, so every flag and most exclusion reasons occur.

    Generation is one filing group (a manager's quarter: the original, its amendments, or a notice) at a time, so
    memory is bounded by the largest group whatever the total size. The same [config] always yields the same bytes:
    the generator has its own SplitMix64 stream and never uses [Random]. Every date is before
    {!Thirteenf.embargo_start}. *)

type config =
  { seed : int
  ; managers : int (** distinct filers *)
  ; quarters : int (** report periods, the latest ending 2026-06-30 *)
  ; mean_rows : int (** mean holdings rows per holdings report *)
  ; max_rows : int (** cap on rows in one filing *)
  ; cusips : int (** size of the CUSIP universe *)
  ; anomalies : bool (** plant malformed and conflicting rows; off gives a clean input *)
  ; amendment_overflow : bool
    (** some amendment numbers too long for an int (excluded as [amendment_number_out_of_range]) or zero-padded.
        Drawn from a stream of their own, so turning this on changes nothing else. Off in {!default}. *)
  }

val default : config

type t

val create : config -> t

(** The next filing group as (submission lines, holding lines), without line terminators; [None] when done.
    A group's holding lines are contiguous and appear in no other group. *)
val next_group : t -> (string list * string list) option

val submission_header : string
val holding_header : string
val split_header : string

(** The split calendar for [config] (small: about one CUSIP in 200), without the header. *)
val split_lines : config -> string list

(** Pull sources over a fresh generator, with the header first, for {!Thirteenf.load_submissions} and
    {!Thirteenf.stream_holdings}: one yields only submission lines, the other only holding lines. *)
val submission_source : config -> unit -> string option

val holding_source : config -> unit -> string option

(** Writes [submissions.tsv], [holdings.tsv] and [splits.tsv] under [dir], one line at a time. [crlf] ends lines
    with CR LF and [bom] puts a UTF-8 byte-order mark before each header. Returns (submission lines, holding
    lines), headers excluded. The files are created exclusively: if any of the three exists, raises [Sys_error]
    before writing anything. *)
val write_files : ?crlf:bool -> ?bom:bool -> config -> string -> int * int

(** Writes one manager's [n] filings for one report period, one holdings row each, and an empty split file: an
    original every 400 filings, the rest restatements numbered 1 to 997 and repeating, 25 filings a day, a fifth
    at the same 16:00:00, one in 1,000 dated by filing date only and the rest at distinct seconds. It
    exercises the checks that compare a manager's filings for one period with each other. [n] is at most about
    53,000 so that every date stays before the protected window. Creates the files exclusively, as
    {!write_files} does. *)
val write_amendment_chain : int -> string -> unit

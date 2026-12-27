(** Metadata-only SEC Form N-CEN quarterly archive roster builder for 28C.

    Reads only allowlisted identity, filing/report date, ETF flag, class/exchange, and termination columns via
    {!Nport_io.table}. Unapproved tables (such as [ETF.TSV]) are never opened, and unapproved columns (returns,
    tracking error, AUM, NAV, market prices, fees, commissions) are never read or emitted. Dates on or after
    {!Thirteenf.embargo_start} refuse the input. *)

type config =
  { as_of : string (** [YYYY-MM-DD], e.g. ["2023-12-31"] *)
  ; track_from : string
    (** start of exit/continuation tracking window, e.g. ["2024-01-01"] *)
  ; track_until : string
    (** end of exit/continuation tracking window, e.g. ["2025-12-31"] *)
  ; check_series : string list
    (** uppercase [SERIES_ID] values to cross-check without replacement *)
  ; synthetic : bool
  }

type report =
  { summary : Yojson.Safe.t
  ; roster_tsv : string list (** header + rows for the year-end/as-of ETF roster *)
  ; crosscheck_tsv : string list (** header + metadata timeline rows for [check_series] *)
  }

(** Parses [YYYY-MM-DD], [DD-MON-YYYY], [MM/YYYY], [YYYY-MM], or [MON-YYYY] to normalized [(YYYY-MM, full_date option)].
    Refuses any date or month on or after {!Thirteenf.embargo_start}. *)
val parse_termination_month : name:string -> line:int -> string -> (string, unit) result

(** Run offline over a list of N-CEN ZIP archives or folders. Raises {!Nport_io.Refused} on layout/date violations. *)
val run : config -> string list -> report

(** Write [roster.json], [roster.tsv], and [crosscheck.tsv] into a new directory [out]. *)
val write_report : out:string -> report -> Yojson.Safe.t

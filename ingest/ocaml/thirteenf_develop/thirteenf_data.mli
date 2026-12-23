(** [mm13fextract]'s output directory, loaded once for the 13F development programs.

    Every row still passes {!Thirteenf}: refused columns, protected dates and malformed rows are handled there. Of
    the accepted holdings, only those of the requested report periods are kept, with repeated strings shared and
    what no convention reads dropped (row flags and row numbers). *)

(** Report periods from this one on belong to the registration's 2026 validation windows (its December 2025 to
    February 2026 archive reports 2025-12-31). {!load} refuses them. Opening them is a decision that comes after
    the conventions are frozen, so this is a constant and not an option. *)
val reserved_from : string

exception Refused of string

(** The quarter end just before one, both [YYYY-MM-DD]. Raises {!Refused} for a date that ends no quarter. *)
val previous_quarter : string -> string

(** Raises {!Refused} unless [prior] is the quarter just before [period]: a change measured across a skipped quarter
    is not the registered one. *)
val require_adjacent : period:string -> prior:string -> unit

type filing = Thirteenf.submission * Thirteenf.holding list

type t =
  { submissions : Thirteenf.submission list
    (** every accepted submission, whatever its period, in file order *)
  ; other_managers : Thirteenf_relations.row list
  ; shared : string -> int list
    (** the other-manager numbers a filing's holdings cite with [DFND] or [OTR] discretion, sorted *)
  ; digests : (string * string) list (** each input file's name and sha256 *)
  ; excluded : (string * int) list
    (** {!Thirteenf} exclusions by stage and reason, sorted *)
  ; kept_rows : int
  ; by_period : (string, (string, filing list) Hashtbl.t) Hashtbl.t
  }

(** [load dir ~periods] keeps the holdings of [periods]. Raises {!Refused} for a period on or after
    {!reserved_from}, a period with no original holdings report, a missing file or an unreadable other-manager row, and {!Thirteenf.Fatal} as {!Thirteenf}
    does. *)
val load : string -> periods:string list -> t

(** Every filing of one kept period by filer, sorted by CIK; a filer's filings are sorted by availability. *)
val filings : t -> string -> (string * filing list) list

(** Only the filings certainly known by an instant (UTC seconds), with their rows and other managers: what the
    whole directory would have looked like then. The digests stay those of the files. *)
val known_by : t -> int -> t

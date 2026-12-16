(** Historical IBIT association experiment (H-1, W19 19I): the deterministic source-only
    manifest that freezes a run before any target join.

    A manifest binds, in one digest, the code identity, every raw input file (by the SHA-256
    of its bytes and its license tag) and the source-side results of the run: configuration,
    calendar, detector events, baseline policies, matches, exclusions and design matrices.
    It has no place for quotes, returns or other target data, so freezing it before the
    target join and checking it after proves the join changed nothing upstream: any changed
    section is named.

    Encoding: one canonical text rendering (see {!render}), percent-escaped so it is
    injective. Each section's digest is the SHA-256 of its rendering; the manifest digest
    is the SHA-256 of the format tag and the section digests in fixed order. Rows keep the
    caller's order, which is part of what is frozen (events and matches are ordered
    outputs); inputs are sorted by path, since a file list has no order of its own.

    Hashing reuses the repository's convention ([Digestif.SHA256], lowercase hex, as in
    the fabric CAS and [Proposal_lock]); the fabric library itself is not a dependency of
    the pods package. Synthetic fixtures only: nothing here reads a file. *)

(** {1 Identity} *)

(** The code that produced the run. [rev] is a 40-hex Git commit; [target] the
    Git-filtered flake target it was built from, for example [".#mmpods"]. A dirty
    working tree cannot be frozen: its code is not identified by [rev]. *)
type code =
  { rev : string
  ; target : string
  ; dirty : bool
  }

(** One raw source file. [sha256] is the 64-hex digest of its exact bytes, as stored;
    [license] its license tag; [[first_ms, last_ms]] the known-time span it covers (UTC
    ms). Nothing at or after the protected window's start
    ({!Hl_flow_shock.embargo_ms}, 2026-11-01) may be an input. *)
type input =
  { path : string
  ; sha256 : string
  ; bytes : int
  ; license : string
  ; first_ms : int
  ; last_ms : int
  }

(** {1 Sections} *)

type kind =
  | Code
  | Inputs
  | Config (** frozen parameters, as name/value rows *)
  | Calendar (** registered sessions, eras, weeks *)
  | Events (** detector signals and traces, in decision order *)
  | Policies (** B0/B1 grid tallies and admissions *)
  | Matches (** S/B0/B1/R pairings and funnels, in S decision order *)
  | Exclusions (** every dropped or refused item with its reason *)
  | Design (** design matrices and their diagnostics *)

(** Fixed order: the order of the declaration above. *)
val kinds : kind list

val kind_name : kind -> string

(** A row is a list of cells: arbitrary strings. *)
type row = string list

(** Exact cell renderings, so equal values always render equally. *)
val int_cell : int -> string

(** Hexadecimal ([%h]): exact and platform-independent. Refuses nonfinite values. *)
val float_cell : float -> string option

(** {1 Manifests} *)

type t

type error =
  | Bad_rev of string
  | Bad_target of string
  (** not a Git-filtered [".#..."] reference, or not visible ASCII without [/], [:] or a
      backslash *)
  | Dirty_tree
  | Bad_sha256 of string (** path of the input *)
  | Missing_license of string
  | Bad_bytes of string
  | Bad_span of string (** [first_ms > last_ms] or negative *)
  | Protected_input of string (** [last_ms] at or after the protected window *)
  | Duplicate_input of string
  | Missing_section of kind (** each of the seven caller sections must be given once *)
  | Repeated_section of kind
  | Reserved_section of kind (** [Code] and [Inputs] are built from typed values *)

val error_name : error -> string

(** Validates and assembles. Every error is reported, not just the first. *)
val make : code -> input list -> (kind * row list) list -> (t, error list) result

val code : t -> code

(** Sorted by path. *)
val inputs : t -> input list

val rows : t -> kind -> row list

(** Lowercase hex SHA-256 of the whole manifest. *)
val digest : t -> string

(** Each section's digest, in {!kinds} order. *)
val section_digests : t -> (kind * string) list

(** {1 Freezing} *)

(** What is kept before the target join: the digests alone. *)
type frozen

val freeze : t -> frozen
val frozen_digest : frozen -> string

(** [Ok ()] when [t] has exactly the frozen content, else every section that differs. Call
    it after the target join on a manifest rebuilt from the same source run. *)
val verify : frozen -> t -> (unit, kind list) result

(** {1 Text} *)

(** Canonical text: a format line, then for each section in {!kinds} order a line
    [section NAME NROWS] followed by its rows, cells separated by tabs. In a cell, ['%'],
    tab, CR and LF are written [%25], [%09], [%0D], [%0A]; nothing else is escaped. *)
val render : t -> string

(** Inverse of {!render}. A parsed manifest is revalidated, so [parse (render m)] has the
    digest of [m] and an edited text cannot carry an invalid input or a dirty tree. *)
val parse : string -> (t, string) result

(** The price-blind reconciliation of the 2025 development discrepancies, end to end on extracts.

    Two sets of 2025 counts exist and neither explains the other: Run 3's
    (audit/context/2026-12-15-astra-run3-nonkalshi.md, lines 158-165) and the desktop's four conventions
    (audit/context/2026-12-15-wave18-local.md, "13F preliminary reproduction"). This module writes the desktop's
    conventions down as {!profiles}, runs any walk between conventions one dimension at a time
    ({!Thirteenf_reconcile.waterfall}), and accounts for every decision gained or lost at each step, by name.

    {b It never ranks, selects or recommends a convention.} Comparison with a recorded figure is exact equality.
    Matching the desktop's own figures under the desktop's own conventions checks this program; matching Run 3's
    under some convention is no evidence that Run 3 used it. *)

(** {1 Recorded figures} *)

type window =
  | Spring_2025 (** reports for 2025-03-31 against 2024-12-31 *)
  | Summer_2025 (** reports for 2025-06-30 against 2025-03-31 *)

type recorded =
  { r_label : string
  ; r_window : window
  ; r_events : int
  ; r_decided : int
  ; r_adjusted_correct : int option
  ; r_raw_correct : int option
  ; r_raw_ties : int option
  ; r_percents : (string * string) list (** arm and reported percent *)
  ; r_source : string
  }

(** Run 3's two windows and the desktop's four conventions in both. *)
val recorded : recorded list

(** {1 Conventions by name} *)

(** The desktop's four conventions, as its record describes them, and [point_in_time], a strict reading that uses
    only certain knowledge. The record does not say how the desktop took the median of an even number of
    positions, so each desktop profile uses the mean of the middle two and says so in its note.

    [desktop_all], [desktop_com], [desktop_continuing] and [desktop_both] count a row of zero shares toward the row
    limits, which the record does not: it asks for positive shares of a qualifying row. Each has a twin named with
    [_positive_rows] that reads the record so and differs in nothing else
    (wiki/systems/thirteenf-summer-gap.md). *)
val profiles : (string * string * Thirteenf_reconcile.convention) list

val profile : string -> Thirteenf_reconcile.convention option

(** {1 Inputs} *)

(** How a CUSIP becomes an issuer. The first two are functions of the CUSIP itself, so they are known whenever it
    is; a file must say when each entry was known. *)
type issuers =
  | Security
  (** each CUSIP is its own security, as Run 3's "first crossing per security" *)
  | Cusip6 (** the first six characters: one issuer base, joining share classes *)
  | Dated of Thirteenf_reconcile.dated_issuer list

val issuers_code : issuers -> string

(** Reads [CUSIP], [ISSUER], [KNOWN_AT] ([YYYY-MM-DDTHH:MM:SSZ]), refusing any unreadable row. *)
val load_dated : Thirteenf.source -> Thirteenf_reconcile.dated_issuer list

type prepared =
  { period : string
  ; prior : string
  ; input : Thirteenf_reconcile.input
  ; dated : Thirteenf_reconcile.dated_issuer list option
  ; mapping : issuers
  ; current_filings : (string * Thirteenf_data.filing list) list
  ; prior_filings : (string * Thirteenf_data.filing list) list
  }

(** [prepare data ~period ~prior ~issuers ~families]: one window. Raises {!Thirteenf_data.Refused} unless [prior] is
    the quarter just before [period]. [families] is a graph for conventions with
    [Supplied_families]. *)
val prepare
  :  Thirteenf_data.t
  -> period:string
  -> prior:string
  -> issuers:issuers
  -> families:Thirteenf_family.t option
  -> prepared

(** {1 Accounting} *)

(** Filings of one period, each accepted accession in exactly one class. *)
type accessions =
  { a_period : string
  ; filed : int
    (** all accepted submissions of the period: the sum of the classes below *)
  ; first_originals : int
    (** a filer's first holdings or combination report, by filing date then accession *)
  ; further_originals : int
  ; notices : int
  ; restatements : int
  ; new_holdings : int
  ; other_amendments : int (** an amendment with no usable type, or a notice's *)
  ; filers : int
  ; empty_originals : int
    (** first originals with no accepted holding row: counted within [first_originals] *)
  }

(** Rows of the screened period's first originals, each in the first class that removes it. *)
type rows =
  { r_rows : int (** the sum of the classes below *)
  ; r_principal : int (** [PRN] *)
  ; r_option : int (** a put or a call *)
  ; r_not_sole : int
  ; r_other_manager : int (** sole, but naming another manager *)
  ; r_zero : int
  ; r_kept : int
  ; r_titles : (string * int * int) list
    (** among kept rows, the most used class titles with their rows and distinct CUSIPs, at most forty *)
  }

type change =
  { gained : string list (** decisions only the later step has *)
  ; lost : string list
  ; moved : string list (** in both, at another time *)
  ; flipped : string list (** in both, on the other side *)
  ; relabelled : string list (** in both, same time and side, another outcome *)
  ; same : int
  }

(** Manager-level counterpart: filers that enter or leave the screen. *)
type step =
  { result : Thirteenf_reconcile.step
  ; names : string list
    (** the walk's conventions that this step completes, in walk order. Empty for a step on the way to one, which
        is no named convention even when its choices equal some profile's *)
  ; change : change option (** against the previous step; [None] for the first *)
  ; managers_in : int
  ; managers_out : int
  ; ties : int (** decisions with a nonzero outcome on which raw breadth abstains *)
  }

(** A dimension on which the two ends of the walk differ, moved alone at each end. When the two disagree the
    dimension interacts with the others, and its size in the waterfall depends on the order of the walk. *)
type isolated =
  { dimension : string
  ; from_ : string
  ; to_ : string
  ; at_start : int * int
    (** events and decided outcomes with only this one changed at the start *)
  ; at_end : int * int (** and with only this one put back at the end *)
  }

(** CUSIPs whose continuing holders mostly moved by one round split ratio. Such a jump reads as unanimous buying (or
    selling) under every convention here, since no split calendar is applied. Found from the whole quarter's
    filings, so it is a check on the data and never an input to a decision. *)
type split_suspect =
  { x_cusip : string
  ; x_ratio : string (** such as ["2/1"] *)
  ; x_holders : int (** continuing holders at that ratio *)
  ; x_of : int (** continuing holders *)
  ; x_decided : bool (** the last step makes a decision on its issuer *)
  }

type comparison =
  { at_step : int (** from zero *)
  ; figure : recorded
  ; counts : (string * string * string) list
    (** name, recorded, found; empty found when the step has more than one timing stratum, whose counts are never
        added *)
  }

(** Every recorded count equals the found one, as text. *)
val equal : comparison -> bool

type t =
  { window : string * string (** period and prior *)
  ; mapping : string
  ; accessions : accessions * accessions (** current, prior *)
  ; rows : rows
  ; steps : step list
  ; isolated : isolated list
  ; suspects : split_suspect list
  ; comparisons : comparison list
    (** the desktop's figures against the steps named for its own profile or its twin, and Run 3's against every step *)
  }

(** [reconcile prepared walk]: [walk] names conventions in order; the path between consecutive ones changes one
    dimension at a time. Raises [Invalid_argument] for an empty walk. With [~isolate:false] the interaction check is skipped (it costs two runs per
    dimension). [progress] is told after each run. *)
val reconcile
  :  ?isolate:bool
  -> ?progress:(string -> unit)
  -> prepared
  -> (string * Thirteenf_reconcile.convention) list
  -> t

val to_json : t -> Yojson.Safe.t

(** A short table of the walk, for reading. *)
val to_markdown : t -> string

(** Where the merged 13F program parts from the desktop's recorded recipe, on extracts, price-blind.

    The program behind the desktop's December 15 counts is lost (audit/context/2026-12-15-wave18-local.md, "13F
    preliminary reproduction"). The merged program gives all twenty of its spring counts and ten of twenty in summer. The
    independent rebuild (thirteenf_rebuild) was reported on 2026-12-26 to give all forty with four of its options set to
    what the merged program also does. The two still differ in four other ways, {!departures}.

    {!report} removes those departures in every combination, to show which of them the gap needs, and then changes every
    other choice of the rebuild's reading in turn, to show what else gives the same counts.

    {b It adopts nothing.} Equal counts can show what a lost program did. They are no reason to prefer that reading,
    and no default anywhere reads this module. Wiki: wiki/systems/thirteenf-summer-gap.md. *)

(** Days since 1970-01-01 of a [YYYY-MM-DD] date. *)
val day_of_iso : string -> int

(** {1 Input} *)

(** Rows of one filing in filed order, column by column. Identifiers are numbered by {!t.names}. *)
type rows =
  { cusip : int array (** the text as filed *)
  ; shares : int array (** scaled by {!t.scale} *)
  ; bits : int array (** see the [bit_] values *)
  }

(** SH, no put or call, sole discretion, blank other-manager field, readable: whatever its share count. *)
val bit_qualifies : int

(** The class title contains COM in any case. *)
val bit_com : int

(** Would qualify, but the other-manager field says 0, NONE, NA or N/A. *)
val bit_no_other : int

type filing =
  { accession : string
  ; cik : string
  ; day : int (** filing date, as days since 1970-01-01 *)
  ; period : int (** report period, likewise *)
  ; form_original : bool (** the form type is 13F-HR, not 13F-HR/A or a notice's *)
  ; cover_original : bool
    (** what the merged program accepts as an original: form type, amendment marker and report type together *)
  ; marker_original : bool
    (** 13F-HR and not marked as an amendment, whatever report type the cover gives *)
  ; rows : rows
  }

type t =
  { filings : filing list
  ; names : string array (** identifier number to its text as filed *)
  ; scale : int
    (** a power of ten that makes every share count whole: 1 unless one has decimals. A count that would not fit
        beside it is {!Refused}, never dropped *)
  ; census : (string * int) list (** rows and filings of each kind, by name *)
  }

exception Refused of string

(** [load dir] reads [submissions.tsv] and [holdings.tsv] as [mm13fextract] wrote them. Reports for periods after
    2025-06-30 are skipped, and a date in the protected window is {!Refused}. *)
val load : string -> t

(** {1 Readings} *)

type options

(** The merged program's choices. *)
val merged : options

type reading =
  { key : string
  ; subject : string (** the candidate it belongs to *)
  ; record : string (** what the recorded paragraph says, or that it is silent *)
  ; options : options (** this change alone on {!merged} *)
  ; on_rebuilt : options (** and on {!rebuilt} *)
  }

(** The keys on which the merged program and the rebuild part. *)
val departures : string list

(** {!merged} with all of {!departures}. *)
val rebuilt : options

(** Fixed before this module ran on real filings. Every one is reported, whatever it gives. *)
val readings : reading list

(** The options of several readings at once, each applied to {!merged}. [Error] names an unknown key. *)
val combined : string list -> (options, string) result

(** {1 Counts} *)

type window =
  | Spring
  | Summer

type counts =
  { events : int
  ; decided : int
  ; adjusted : int
  ; raw : int
  ; ties : int
  }

(** In the order all, COM, continuing, both. *)
type figures = counts array

val conventions : string array
val recorded : window -> figures

(** The merged program's own counts, as the desktop reported them on 2026-12-26. *)
val reported : window -> figures

val sub : figures -> figures -> figures

(** Equal figures out of twenty. *)
val agree : figures -> figures -> int

type run =
  { figures : figures
  ; screened : (string, int * int) Hashtbl.t array
    (** for all shares and for COM: each filer that passed, with its filing day and a hash of its votes *)
  }

val run : t -> window -> options -> run

type tested =
  { keys : string list (** the readings applied together *)
  ; spring : figures
  ; summer : figures
  ; touched : int * int
    (** spring and summer: filers let in, dropped or given other votes, once for all shares and once for COM. With none
        touched, a reading cannot matter on these filings, whatever it is combined with *)
  }

type report =
  { subsets : tested list
    (** {!merged} with each of the sixteen sets of {!departures}, smallest first: the first is the merged program and
        the last the rebuild *)
  ; changes : tested list (** {!rebuilt} with each other reading *)
  }

val report : ?progress:(string -> unit) -> t -> report

(** Counts only: no filer, accession or security is named. *)
val to_json : t -> report -> Yojson.Safe.t

val to_markdown : t -> report -> string

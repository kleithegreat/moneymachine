(** Files to clocks: reads the inputs, joins them and writes the tables (wiki/systems/thirteenf-clocks.md). *)

(** An input that must not be used, or an output that exists. *)
exception Refused of string

(** Which clock a [receipts.tsv] for [mm13fextract --receipts] stands for. That reader falls back from a receipt to
    an acceptance on its own, so each choice leaves out every filing it cannot serve. An assumed release time has no
    column there and cannot be exported. Every exported row lies in that reader's window of eight dates. *)
type export =
  | Live_receipts (** only filings with a live receipt *)
  | Acceptance_as_if_public
  (** every settled acceptance; early by however long release took *)

type inputs =
  { submissions : string (** [submissions.tsv] of [mm13fextract] *)
  ; headers : string list (** files, or directories of them *)
  ; api : string list (** [FILE], or [CIK=FILE] for an older page *)
  ; index : string list
  ; log : string option
  ; zone : Thirteenf_clock_sources.api_zone
  ; policy : Thirteenf_clock.Convert.policy option
  ; export : export option
  }

(** [name=NAME,cutoff=HH:MM,release=HH:MM,delay=SECONDS], each once. *)
val policy_of_string : string -> (Thirteenf_clock.Convert.policy, string) result

(** Writes [clocks.tsv], [histories.tsv], [report.json] and, with [export], [receipts.tsv] in the existing
    directory [out]. Refuses, before reading anything, when one of those four names or its [.partial] is taken there,
    a dangling link included. Each file is then created new and published by a hard link, [report.json] last, so one
    that appears meanwhile is refused and never replaced or written through. [out] needs a file system with hard
    links. A refusal leaves no output behind. *)
val run : inputs -> out:string -> Yojson.Safe.t

(** The last step of {!run}: writes each (name, text) as [name.partial], made new, then links all of them to their
    names. Raises {!Refused}, with only its own files removed, when anything is in the way. *)
val publish : out:string -> (string * string) list -> unit

(** The assumptions and their questions, in Markdown. *)
val questions : unit -> string

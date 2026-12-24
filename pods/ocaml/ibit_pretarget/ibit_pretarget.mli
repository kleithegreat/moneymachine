(** Historical IBIT association experiment (H-1): the one pre-target identity.

    Everything decided before a quote is requested goes into one record: the source run
    (manifest, handoff report, archive identities), what its witness and replay found, the
    request configuration and session list, and the cost choices. The SHA-256 of the
    record's bytes is the {e identity}. A person approves that identity in a separate file.

    Every later step ({!Ibit_sip_cli}'s plan, normalize and export, and {!Ibit_judge_cli})
    starts with {!clear}, which rebuilds the record from the files as they stand now. A
    changed report, manifest, archive list, configuration or cost choice gives other bytes,
    so nothing is planned and no saved page or quote file is opened.

    Nothing here writes an approval or assumes one. The tools check that a person's record
    is present, complete and names this identity; they cannot check who wrote it. *)

(** {1 The record} *)

(** The bytes of the four files a freeze directory keeps beside the record. *)
type files =
  { manifest : string (** [manifest.txt] of {!Ibit_handoff} *)
  ; report : string (** its [report.json] *)
  ; source : string (** its [source.json]: logical and compressed hashes of every hour *)
  ; config : string (** the quote request configuration ({!Ibit_sip.parse_config}) *)
  }

(** One reason for each of [report.json] and [source.json] that does not end with the
    SHA-256 of its whole text, as {!Ibit_handoff} writes it. It finds accidents and edits;
    anyone can compute the hash. *)
val edited : files -> string list

type t

(** [Error] if a file is {!edited}, before anything in it is used. [Error] too unless the
    source side is ready: every blocking gate of {!Ibit_freeze_report.make}, a report or
    archive list that is not the manifest's own, a configuration that plans no valid
    request, or bad cost choices. [additions = \[\]] asserts that no extra cost applies. *)
val make : files -> additions:Ibit_cost.addition list -> (t, string list) result

(** Canonical JSON, schema [mm-ibit-pretarget/1], the bytes of [pretarget.json]. *)
val render : t -> string

(** SHA-256 of {!render}, as [sha256sum pretarget.json] prints it. *)
val identity : t -> string

(** {1 Approval}

    [approval.json], written by a person after the review that H-1 requires:

    {v
{"schema":"mm-ibit-approval/1","pretarget_sha256":"<identity>","decision":"approved",
 "rights_resolved":true,"rights_reference":"<record of the data rights>",
 "approved_by":"<name>","approved_at":"2026-01-02T03:04:05Z"}
    v}

    Every field is required, and no other is allowed. *)

type approval =
  { approved_by : string
  ; approved_at_ns : int
  ; rights_reference : string
  ; sha256 : string (** of the file *)
  }

(** The approval, when it is complete and names [identity]. *)
val parse_approval : identity:string -> string -> (approval, string list) result

(** {1 Clearance} *)

(** Leave to plan, read or judge quotes. Only {!clear} makes one. *)
type cleared

(** [record] and [approval] are the files' bytes. [Error] lists every reason. No quote,
    page or log is read. *)
val clear : files -> record:string -> approval:string -> (cleared, string list) result

val identity_of : cleared -> string
val approval : cleared -> approval
val manifest : cleared -> Ibit_manifest.t

(** Digest of {!manifest}. *)
val manifest_digest : cleared -> string

(** Every registered session, whether or not it has an event, so a request does not reveal
    the event list. *)
val sessions : cleared -> int list

(** One request a session, under the frozen configuration. *)
val plan : cleared -> Ibit_sip.plan

val additions : cleared -> Ibit_cost.addition list

(** {1 Files} *)

(** Names inside a freeze directory: [manifest.txt], [report.json], [source.json],
    [config.json] and [pretarget.json]. *)
val file_names : string list

val record_name : string

(** [load ~read ~dir ~approval] reads the freeze directory and the approval file through
    [read] and {!clear}s them. A file that cannot be read ([Sys_error]) is a reason, not an
    exception. *)
val load
  :  read:(string -> string)
  -> dir:string
  -> approval:string
  -> (cleared, string list) result

(** Historical IBIT association experiment (H-1, W23 23G): the source-only feasibility and
    freeze report, and the gate in front of target acquisition.

    Reads what {!Ibit_handoff} froze, its manifest and its report, and explains it: every
    source gate with its measured value and margin, the event funnel with each rejection,
    matching support, overlap with the competing policies, date and week independence, and
    the structural design's rank and leverage. No quote, return or other target is read or
    asked for, and nothing here says whether the hypothesis is likely to be true.

    Every number is recounted from the manifest's rows through {!Ibit_design.of_manifest},
    which re-derives admissions, support and rank and refuses a manifest that contradicts
    itself. The handoff report adds only what the manifest does not carry (witness and
    replay counts), and must name the same manifest digest.

    Planning quantities (effective N and detectable effect under parent §9.1-9.2) assume
    the parent's unverified 40 bp paired standard deviation. They are arithmetic on event
    counts, not measurements. *)

(** One gate: [required] states the registered rule, [margin] the distance to it in the
    gate's own unit, negative when it fails. *)
type gate =
  { name : string
  ; measured : string
  ; required : string
  ; margin : float option (** [None] for yes/no gates *)
  ; pass : bool
  }

type t =
  { digest : string (** of the manifest *)
  ; frozen : Ibit_design.frozen
  ; gates : gate list
  ; blocking : string list (** empty when the source side is ready *)
  ; json : Yojson.Safe.t (** schema [mm-ibit-freeze/1] *)
  ; summary : string (** Markdown, about a page *)
  }

(** [report] is the handoff's [mm-ibit-handoff/1] JSON. [Error] when the manifest is
    inconsistent, the report is not its companion, or the gate table disagrees with
    {!Ibit_support}'s own verdict. *)
val make : Ibit_manifest.t -> report:Yojson.Safe.t -> (t, string list) result

(** {1 Before acquisition} *)

(** Leave to request targets for these sessions. Only {!clear} makes one. *)
type clearance

(** Every registered session, whether or not it has an event, so the request does not
    reveal the event list. Ascending ET days. *)
val sessions : clearance -> int list

val cleared_digest : clearance -> string

(** Everything {!Ibit_judge.pre_target} checks: a ready source stage, the registered
    sessions, source support, design rank, the digest recorded at the freeze and a human's
    rights attestation. [Error] lists each blocking finding. *)
val clear
  :  rights_resolved:bool
  -> frozen_digest:string
  -> Ibit_manifest.t
  -> (clearance, string list) result

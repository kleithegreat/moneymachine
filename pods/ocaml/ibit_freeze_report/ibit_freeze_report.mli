(** Historical IBIT association experiment (H-1, W23 23G): the source-only feasibility and
    freeze report. {!Ibit_pretarget} seals a ready one; nothing here clears a request.

    Reads what {!Ibit_handoff} froze, its manifest and its report, and explains it: every
    source gate with its measured value and margin, the event funnel with each rejection,
    matching support, overlap with the competing policies, date and week independence, and
    the structural design's rank and leverage. No quote, return or other target is read or
    asked for, and nothing here says whether the hypothesis is likely to be true.

    Every number is recounted from the manifest's rows through {!Ibit_design.of_manifest},
    which re-derives admissions, support and rank and refuses a manifest that contradicts
    itself. The handoff report must name the same manifest digest, and what it says of the
    witness, the replay and the stage must be what the manifest froze: a difference is a
    blocking gate.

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

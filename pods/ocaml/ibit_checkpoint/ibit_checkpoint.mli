(** One durable checkpoint in a private work directory, bound to the run that made it.

    A checkpoint holds an opaque payload and a {!binding}: named values that identify the
    inputs, code and configuration. It can only be reopened under an equal binding, so
    two runs can never be mixed. Saving replaces the checkpoint atomically: after a crash
    at any instant the directory holds either the old one or the new one, whole.

    The directory is locked while open. Procedure: wiki/systems/ibit-handoff.md. *)

(** Name and value, in a fixed order. Names are unique. *)
type binding = (string * string) list

type refusal =
  | Occupied of string
  (** a new run was asked for, but the directory holds a checkpoint or foreign files *)
  | Missing (** nothing to resume *)
  | Locked (** another process has the directory open *)
  | Mixed of (string * string * string) list
  (** the checkpoint belongs to another run: name, saved value, present value *)
  | Damaged of string (** the file is cut short, altered or of another schema *)
  | Failed of string (** operating-system error *)

val refusal_name : refusal -> string

type t

(** Start in an existing, empty directory and save an empty payload, so that even a run
    stopped before its first save can be resumed. [on_event] is called with a short label
    before each file-system step; tests raise or kill the process there. *)
val start : ?on_event:(string -> unit) -> dir:string -> binding -> (t, refusal) result

(** Reopen after an interruption: the payload last saved. *)
val resume
  :  ?on_event:(string -> unit)
  -> dir:string
  -> binding
  -> (t * string, refusal) result

(** Delete the checkpoint and run files of an earlier run, and nothing else. Refused while
    another process holds the directory. *)
val clear : dir:string -> (unit, refusal) result

(** Private subdirectory for the run's own files, such as {!Ibit_spill} runs. *)
val spool : t -> string

(** Replace the payload. On return it is on stable storage. *)
val save : t -> string -> unit

(** Unlock, keeping the checkpoint. *)
val close : t -> unit

(** The run finished: delete the checkpoint and the spool's files, then unlock. *)
val finish : t -> unit

(** Hash of the running executable, for the binding: a payload written by one build must
    not be read by another. *)
val executable_sha256 : unit -> string

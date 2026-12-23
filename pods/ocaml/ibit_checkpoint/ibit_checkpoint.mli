(** One durable checkpoint in a private work directory, bound to the run that made it.

    A checkpoint holds an opaque payload and a {!binding}: named values that identify the
    inputs, code and configuration. It can only be reopened under an equal binding, so
    two runs can never be mixed. Saving replaces the checkpoint atomically: after a crash
    at any instant the directory holds either the old one or the new one, whole.

    The directory is locked while open. Its lock file carries an ownership line with a
    random token, written before anything else, and the run's own files carry that token in
    their names. Anything else in the directory is not ours: every function then refuses
    with {!Foreign} and has changed nothing. Procedure: wiki/systems/ibit-handoff.md. *)

(** Name and value, in a fixed order. Names are unique. *)
type binding = (string * string) list

type refusal =
  | Occupied of string
  (** a new run was asked for, but the directory holds a checkpoint *)
  | Foreign of string
  (** the directory is not ours, or holds something that is not; nothing was changed *)
  | Missing (** nothing to resume *)
  | Locked (** another process has the directory open *)
  | Mixed of (string * string * string) list
  (** the checkpoint belongs to another run: name, saved value, present value *)
  | Damaged of string (** the file is cut short, altered or of another schema *)
  | Failed of string (** operating-system error *)

val refusal_name : refusal -> string

type t

(** Start in an existing directory that is empty or was ours, and save an empty payload, so
    that even a run stopped before its first save can be resumed. A checkpoint there is
    refused, or with [replace] discarded with its run files, under one lock and after every
    check. [on_event] is called with a short label before each file-system step; tests raise
    or kill the process there. *)
val start
  :  ?on_event:(string -> unit)
  -> ?replace:bool
  -> dir:string
  -> binding
  -> (t, refusal) result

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

(** What the name of every file in {!spool} must start with; they must end in [.run]. *)
val file_prefix : t -> string

(** Path for a temporary file of the run beside the checkpoint. *)
val temporary : t -> string -> string

(** Replace the payload. On return it is on stable storage. *)
val save : t -> string -> unit

(** Unlock, keeping the checkpoint. *)
val close : t -> unit

(** The run finished: delete the checkpoint and the spool's files, then unlock. *)
val finish : t -> unit

(** {1 A private directory inside a shared one} *)

(** Make a new directory of ours in [parent], locked, with a {!spool} and no checkpoint.
    [Locked] when another live run has one there, so that two runs never share an output
    directory. *)
val reserve : ?on_event:(string -> unit) -> string -> (t, refusal) result

(** Remove the private directories that killed runs left beside this one. One that holds
    anything else is left as it is. *)
val remove_leftovers : t -> unit

(** Remove the run's own files and the directory, unless something else has appeared in it. *)
val release : t -> unit

(** Hash of the running executable, for the binding: a payload written by one build must
    not be read by another. *)
val executable_sha256 : unit -> string

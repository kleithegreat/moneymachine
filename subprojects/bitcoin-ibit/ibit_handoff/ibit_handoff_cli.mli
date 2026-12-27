(** The [ibit_handoff] command. Usage, outputs and the recovery procedure:
    wiki/systems/ibit-handoff.md. *)

(** [run argv] runs the command and returns its exit code: 0 ready for target join, 3 HOLD
    (report written), 2 bad arguments, options, input layout or work directory, 1 the run
    could not finish (no report). [on_event] is called with a short label before each
    checkpoint and spill step and before the outputs are written; tests kill the process
    there. *)
val run : ?on_event:(string -> unit) -> string array -> int

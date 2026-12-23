(** The [ibit_judge] command: join exported quotes to the frozen H-1 source run and print
    the verdict. Usage is in wiki/systems/ibit-target-join.md.

    It opens no quote file unless the freeze directory and its approval stand
    ({!Ibit_pretarget.load}) and a person's signature covers [normalize]'s two files
    ({!Ibit_blind_audit.verify}). Each quote file must then have the hash that the signed
    provenance records. Costs come from the frozen record; there is no option for them.

    Exit codes: 0 ARCHIVE PASS (independent review only), 3 HOLD, 4 ARCHIVE KILL,
    5 INCONCLUSIVE HOLD, 2 bad arguments, 1 the run could not finish. *)

(** [read] replaces every file read, so that a test can count them; it must raise
    [Sys_error] for a file it cannot give. Returns the exit code. *)
val run : ?read:(string -> string) -> string array -> int

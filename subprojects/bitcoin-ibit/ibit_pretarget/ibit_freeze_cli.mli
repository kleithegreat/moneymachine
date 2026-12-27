(** The [ibit_freeze_report] command. It explains a finished {!Ibit_handoff} run in
    [freeze.json] and [freeze.md]. Given also [source.json], the quote request
    configuration and an explicit choice of extra costs, it seals a ready run: it copies the
    four files into the directory and writes [pretarget.json] ({!Ibit_pretarget}). It
    never replaces a sealed file and never writes an approval.

    Exit codes: 0 the source side is ready (and sealed, when asked); 3 HOLD, or not
    sealable; 2 bad arguments or files; 1 the manifest or report contradicts itself. *)

val run : string array -> int

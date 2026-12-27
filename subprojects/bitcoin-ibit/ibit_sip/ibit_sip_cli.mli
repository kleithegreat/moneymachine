(** The [ibit_sip] command: plan historical SIP quote requests, normalize saved responses,
    and export audited quotes. Local files only; it opens no connection and prints no
    price. Usage and layouts are in wiki/systems/ibit-sip.md.

    Every command but [questions] first loads the freeze directory and a person's approval
    ({!Ibit_pretarget.load}). Unless both still stand it reads no log, supplement or page.
    [export] also needs a person's signature on [normalize]'s two files
    ({!Ibit_blind_audit}) before it reads a page, and writes a session's quotes only if the
    pages reproduce the signed provenance byte for byte.

    Exit codes: 0 plan written, every session ready, or quotes exported; 3 HOLD, with a
    [hold] line per reason; 2 bad arguments or operator files; 1 the fetch record is
    unreadable or contradicts itself. *)

(** [read] replaces every file read, so that a test can count them; it must raise
    [Sys_error] for a file it cannot give. Returns the exit code. *)
val run : ?read:(string -> string) -> string array -> int

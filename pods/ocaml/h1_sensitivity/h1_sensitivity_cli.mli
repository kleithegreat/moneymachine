(** [h1_sensitivity]: the report of {!H1_report} for a study that [ibit_judge] has already
    judged. It takes the judge's own arguments and its report, checks the same identity,
    approval and audit, and refuses to read a quote unless that report reached the
    economics. It writes [sensitivity.json] and [sensitivity.md] into a directory of its
    own and never touches the judge's.

    Exit 0: reported. 3: refused or withheld; the reasons are in the report when there is
    one. 2: bad arguments or a directory that is not its own. 1: could not finish. *)
val run : ?read:(string -> string) -> string array -> int

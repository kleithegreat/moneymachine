(** What [mm13freconcile] computes for the four desktop conventions, written as {!Thirteenf_rebuild.Stages} files.

    Only its public interface is read. It exposes no row counts, share sums, medians or cumulative breadth, and no
    accession of an excluded manager: those stages are missing or [-]. The kind of each vote and the position
    counts come from running its screen with entries, exits and continuing positions alone. *)

type loaded

val load : data:string -> period:string -> loaded

(** Rows its reader set aside, by stage and reason. *)
val set_aside : loaded -> (string * int) list

(** [write loaded ~convention ~inputs ~dir] writes one of [all], [com], [continuing] or [both] in the new directory
    [dir] and returns its five counts in the record's order. *)
val write
  :  loaded
  -> convention:string
  -> inputs:string
  -> dir:string
  -> int * int * int * int * int

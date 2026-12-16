(** The [mm13f] pipeline over line sources, with each output stream handed to a sink instead of a file, so a run
    can be digested, compared or discarded without disk. The bytes given to the sinks are exactly what [mm13f]
    writes to [--out-holdings], [--out-exclusions] and [--out-summary] for the same inputs (checked against the
    executable in [scale_test.ml]). Raises {!Thirteenf.Fatal} where [mm13f] refuses. *)

type sinks =
  { holdings : string -> unit
  ; exclusions : string -> unit
  ; summary : string -> unit
  }

type phase =
  | Submissions_loaded
  | Splits_loaded

(** [after] is called once each phase completes (for timing and heap measurement). *)
val run
  :  ?after:(phase -> unit)
  -> ?splits:Thirteenf.source
  -> submissions:Thirteenf.source
  -> holdings:Thirteenf.source
  -> sinks
  -> unit

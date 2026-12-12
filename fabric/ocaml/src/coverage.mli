(** Offline mmrec l2Book inventory. Supply a single released coin stream.
    Invalid envelopes, mixed streams and non-historical dates are errors.
    Aggregate diagnostics only; never use the full-window conflict filter
    to create decision features. *)
val report
  :  coin:string
  -> start_ms:int
  -> stop_ms:int
  -> gap_ms:int
  -> string Seq.t
  -> Yojson.Safe.t

(** Offline mmrec l2Book inventory. Supply a single released coin stream.
    Invalid envelopes and non-historical dates are errors. With [multiplexed],
    count other coins in one channel separately; otherwise reject them.
    Aggregate diagnostics only; never use the full-window conflict filter
    to create decision features. *)
val report
  :  ?multiplexed:bool
  -> coin:string
  -> start_ms:int
  -> stop_ms:int
  -> gap_ms:int
  -> string Seq.t
  -> Yojson.Safe.t

(** Decode one complete recent-window response. Dates are observation labels,
    not publication times. Reject ambiguous or partial snapshots as a unit. *)
val decode
  :  feed:string
  -> received_date:string
  -> string
  -> (Yojson.Safe.t, string) result

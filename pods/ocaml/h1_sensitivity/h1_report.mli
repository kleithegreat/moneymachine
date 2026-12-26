(** The sensitivity report of a frozen H-1 study (Wave 26F). It repeats the registered
    verdict word for word and adds numbers beside it. It has no verdict, gate or threshold
    of its own, and no other tool reads it. *)

(** [judge] is the parsed [judge.json]. *)
val fields
  :  judge:Yojson.Safe.t
  -> judge_sha256:string
  -> (H1_frozen.study, string list) result
  -> (string * Yojson.Safe.t) list

(** The same as text for a reader. *)
val markdown : (string * Yojson.Safe.t) list -> string

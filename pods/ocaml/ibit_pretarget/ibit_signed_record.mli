(** The two records a person writes: {!Ibit_pretarget}'s approval and {!Ibit_blind_audit}'s
    signature. A JSON object with exactly the named fields, each once; nothing is defaulted
    and nothing is ever written. *)

type t =
  { by : string
  ; at_ns : int
  ; texts : (string * string) list
  }

(** [hashes] are fields and the value each must have; [by] and [texts] must not be blank;
    [at] is an RFC-3339 time; each of [flags] must be [true]. [Error] lists every fault. *)
val parse
  :  what:string
  -> schema:string
  -> hashes:(string * string) list
  -> decision:string
  -> by:string
  -> at:string
  -> texts:string list
  -> flags:string list
  -> string
  -> (t, string list) result

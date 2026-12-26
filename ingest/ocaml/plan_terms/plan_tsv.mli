(** Tab-separated tables with an exact header. A bad header, a blank field, a control character or a
    repeated key refuses the whole file; messages name the line, never its content. *)

exception Refused of string

(** Rows as arrays, in file order. [key] columns must be unique together. *)
val parse
  :  what:string
  -> header:string list
  -> key:int list
  -> string
  -> string array list

(** Parses a date or UTC instant and refuses the protected window. *)
val date : what:string -> string -> Plan_date.t

val instant : what:string -> string -> int
val refuse : ('a, unit, string, 'b) format4 -> 'a
val row : string list -> string

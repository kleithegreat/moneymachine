(** Files the H-1 commands after the handoff may write. Several of them share names with
    files of other steps ([report.json] is the handoff's, the sealed freeze's and
    [ibit_sip normalize]'s), so a wrong directory must never cost a file: a command checks
    every name first, and changes nothing if one is taken. *)

(** Whether an existing file, given its bytes, is this command's own earlier output. *)
type owned = string -> bool

(** The file is a JSON object whose [schema] is this. *)
val schema : string -> owned

(** Every reason not to write these names in [dir]: [dir] is the freeze directory, by
    whatever path or link; or a name is taken by a link, by anything but a regular file, or
    by a file that is not [owned]. *)
val refusals : freeze:string option -> dir:string -> (string * owned) list -> string list

(** Replaces the file whole, through a temporary name that no other file has. *)
val write : string -> string -> unit

(** A new file, never an existing one or one behind a link. All three raise [Sys_error]. *)
val create : string -> string -> unit

(** Whether anything has this name, a dangling link included. *)
val taken : string -> bool

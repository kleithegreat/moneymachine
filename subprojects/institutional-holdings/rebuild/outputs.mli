(** Output paths that never touch a file already there. *)

exception Refused of string

(** [check ~inputs outputs] refuses, before any work, an output (flag, path) that exists in any form, that names the
    same file as another, or that lies in an input folder. *)
val check : ?inputs:string list -> (string * string) list -> unit

(** Creates the file, failing if it appeared meanwhile. *)
val create : string -> (Out_channel.t -> 'a) -> 'a

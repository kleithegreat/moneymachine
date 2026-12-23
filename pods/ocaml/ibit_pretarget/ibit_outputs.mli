(** Files the H-1 commands after the handoff may write. Several of them share names with
    files of other steps ([report.json] is the handoff's, the sealed freeze's and
    [ibit_sip normalize]'s), so a wrong directory must never cost a file: a command checks
    every name first, and changes nothing if one is taken.

    An output ends with the SHA-256 of everything before it. A file is this tool's own only
    if that still holds, so an edited, cut, joined or merely similar file never is. The
    hash finds accidents; anyone can compute it. *)

(** Whether an existing file, given its bytes, is this command's own earlier output. *)
type owned = string -> bool

(** An output as JSON text, with a last field [output_sha256]. *)
val json : (string * Yojson.Safe.t) list -> string

(** The bytes of {!json} for fields whose [schema] is this, unchanged. *)
val own_json : string -> owned

(** Markdown, with the hash in a last comment line. *)
val markdown : string -> string

val own_markdown : owned

(** [pretarget.json], which the freeze step writes last. *)
val seal : string

(** {!seal}, [freeze.json] and [freeze.md]: a directory with anything by one of these names
    is a freeze, even a damaged one, and only the freeze step writes there. The handoff
    keeps the same list. *)
val markers : string list

(** Every reason not to write these names in [dir]: [dir] holds one of [markers] (default
    {!markers}) or is [freeze], by whatever path or link; or a name is taken by a link, by anything but a regular file,
    or by a file that is not [owned]. *)
val refusals
  :  ?markers:string list
  -> freeze:string option
  -> dir:string
  -> (string * owned) list
  -> string list

(** Writes every file whole, through a temporary name that no other file has, after asking
    {!refusals} again: a run may take long, and a file that arrived meanwhile stays.
    [Error] wrote nothing. *)
val publish
  :  ?markers:string list
  -> freeze:string option
  -> dir:string
  -> (string * owned * string) list
  -> (unit, string list) result

(** Replaces one file whole. *)
val write : string -> string -> unit

(** A new file, never an existing one or one behind a link. These raise [Sys_error]. *)
val create : string -> string -> unit

(** Whether anything has this name, a dangling link included. *)
val taken : string -> bool

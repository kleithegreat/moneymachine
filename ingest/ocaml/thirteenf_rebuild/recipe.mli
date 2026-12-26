(** The Wave 18 driver's recipe as its record states it (audit/context/2026-12-15-wave18-local.md, "13F preliminary
    reproduction"), with every point the record leaves open as a named option. wiki/systems/thirteenf-rebuild.md. *)

type standing =
  | Open (** the record does not settle it *)
  | Departure (** the record says otherwise; kept as a probe only *)

type choice =
  { key : string
  ; reference : string (** the plain reading of the words, not chosen by its counts *)
  ; others : (string * standing * string) list
  ; record : string (** what the record says *)
  }

val choices : choice list

type t

val reference : t

(** Raises [Invalid_argument] for an unknown key or value, and so does {!is}. *)
val set : string -> string -> t -> t

val is : string -> string -> t -> bool
val to_string : t -> string

(** Every way to change one option of a base: key, value, standing ([None] for the reference value), options. *)
val changes_from : t -> (string * string * standing option * t) list

(** The four rows of the record's table. *)
type convention =
  { name : string
  ; com_only : bool
  ; continuing_only : bool
  }

val conventions : convention list

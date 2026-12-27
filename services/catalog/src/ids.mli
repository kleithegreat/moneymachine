(** Deterministic identifiers, mirroring [fabric.catalog.canonical_uuid]. *)

(** UUIDv5 in the URL namespace of the parts joined by ["::"]. Raises on an
    empty list, as Python does. *)
val canonical_uuid : string list -> string

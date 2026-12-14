(** Scientific vs. operational identity split for reading-ablation studies
    (wiki/research/agenda.md, eventual backlog 1).

    The scientific manifest hashes only the experimental definition
    ([model], [briefs], [tool_surface], [scoring], [allowlist]) via
    [Ledger.Impl.canonical_json] and SHA-256. Operational metadata ([commit],
    [image]) is validated and serialized separately and never enters
    [scientific_digest], so operational patches do not reset a live window. *)

type scientific =
  { model : string
  ; briefs : (string * string) list
  ; tool_surface : string list
  ; scoring : string
  ; allowlist : string list
  }

type operational =
  { commit : string
  ; image : string
  }

type t =
  { scientific : scientific
  ; operational : operational
  }

type error =
  | Empty_field of string
  | Empty_briefs
  | Duplicate_entry of string * string
  | Canonical_error of Ledger.error
  | Invalid_manifest of string

val error_to_string : error -> string

(** Validate the scientific fields and return their JSON object representation.
    [tool_surface] and [allowlist] are sorted canonically; duplicate entries or
    blank strings are rejected. *)
val scientific_to_json : scientific -> (Yojson.Safe.t, error) result

(** Canonical JSON encoding of [scientific] via [Ledger.Impl.canonical_json]. *)
val scientific_json : scientific -> (string, error) result

(** Lowercase SHA-256 hex digest of [scientific_json]. Depends solely on
    [scientific] and is completely blind to [operational]. *)
val scientific_digest : scientific -> (string, error) result

(** Validate [operational] ([commit] and [image] must be non-empty) and return
    its JSON object representation. *)
val operational_to_json : operational -> (Yojson.Safe.t, error) result

(** Canonical JSON encoding of [operational] via [Ledger.Impl.canonical_json]. *)
val operational_json : operational -> (string, error) result

(** Validate both halves of [t] and return the [scientific_digest]. Changing
    [operational] never changes the returned digest. *)
val digest : t -> (string, error) result

(** Full run manifest JSON containing [schema], [scientific],
    [scientific_digest], and [operational]. *)
val to_json : t -> (Yojson.Safe.t, error) result

(** Canonical JSON encoding of [to_json]. *)
val canonical_json : t -> (string, error) result

(** Parse a full run manifest JSON and verify its embedded [scientific_digest]
    matches the recomputed digest of [scientific]. *)
val of_json : Yojson.Safe.t -> (t, error) result

(** [true] iff both manifests are valid and share the same [scientific_digest]. *)
val same_scientific_identity : t -> t -> (bool, error) result

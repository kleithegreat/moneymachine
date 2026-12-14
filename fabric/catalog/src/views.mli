(** Pod views and salted entity blinding, mirroring [fabric/views.py]. *)

type blinding_mode =
  | None_
  | Blinded_entities
  | Prospective_only
[@@deriving sexp, compare, equal]

val blinding_mode_of_string : string -> (blinding_mode, string) result
val blinding_mode_to_string : blinding_mode -> string

(** Read-only visibility bound to one experiment pod. [None] for a list means
    no restriction; an empty list admits nothing. Build with [create], which
    applies the Python model's validation. *)
type pod_view = private
  { pod_id : string
  ; allowed_sources : string list option
  ; allowed_licenses : string list option
  ; min_confidence : float
  ; min_quality : float
  ; blinding_mode : blinding_mode
  ; blind_salt : string
  }
[@@deriving sexp_of, equal]

val create
  :  ?allowed_sources:string list
  -> ?allowed_licenses:string list
  -> ?min_confidence:float
  -> ?min_quality:float
  -> ?blinding_mode:blinding_mode
  -> ?blind_salt:string
  -> string
  -> (pod_view, string) result

val create_exn
  :  ?allowed_sources:string list
  -> ?allowed_licenses:string list
  -> ?min_confidence:float
  -> ?min_quality:float
  -> ?blinding_mode:blinding_mode
  -> ?blind_salt:string
  -> string
  -> pod_view

(** The Python JSON shape: [{"pod_id": ..., "allowed_sources": [...] | null, ...}].
    Unknown keys are rejected, as [extra="forbid"] does. *)
val pod_view_of_json : Yojson.Safe.t -> (pod_view, string) result

val pod_view_to_json : pod_view -> Yojson.Safe.t

module Blinder : sig
  type t

  val create : salt:string -> t

  (** [prefix ^ "_" ^] the first 12 hex digits of HMAC-SHA256(salt, prefix:real_id). *)
  val pseudonym : t -> prefix:string -> string -> string

  val entity_alias : t -> string -> string
  val doc_alias : t -> string -> string

  (** Replace each term (case-insensitively, longest first) with its alias, and
      historical calendar dates with [[DATE]].

      Matches Python's [re] on ASCII text. On other text it never redacts less:
      non-ASCII characters count as word boundaries, and letters in Latin-1,
      Latin Extended-A, Greek and Cyrillic fold case. Aliases are inserted
      literally (Python would expand backslash escapes in them). *)
  val redact_text
    :  ?mask_dates:bool
    -> ?extra_terms:string list
    -> t
    -> entity_aliases:(string * string) list
    -> string
    -> string
end

(** Execution engine for {!Search}: an in-memory model of a tantivy 0.26 index
    with the [fabric/search.py] schema, and ports of the tantivy scorers whose
    floating-point behavior shows in results (f32 BM25, the summation order of
    [BufferedUnionScorer], [Intersection] cost ordering, and the constant 1.0
    that non-trivial filter clauses add).

    An index is a list of segments, in creation order. Each segment keeps its
    deleted documents, which still count in BM25 statistics, as in tantivy
    until a merge. *)

type doc =
  { doc_id : string
  ; entity_id : string option
  ; source_id : string
  ; doc_type : string
  ; title : string
  ; body : string
  ; known_at : Ts.t
  ; raw_hash : string
  ; license_class : string
  }
[@@deriving sexp_of, equal]

type segment

(** A new segment holding [docs] in order, all alive. *)
val segment_of_docs : doc array -> segment

val docs : segment -> doc array

(** Liveness flags, parallel to [docs]. Mutable: deletes clear them. *)
val alive : segment -> bool array

type filter =
  | Source_ids of string list
  | License_classes of string list
  | Doc_types of string list
  | Entity_ids of string list (** [None] entities match ["__NONE__"] *)

(** Ranked live hits [(segment index, doc index, score)] for
    [Must text; Must (known_at <= as_of); Must filter...], ordered by score
    descending, then segment index and doc index ascending. *)
val search
  :  segment list
  -> Search_query.t
  -> as_of:Ts.t
  -> filters:filter list
  -> top_k:int
  -> (int * int * float) list

(** The fragment of tantivy-py's [SnippetGenerator.snippet_from_doc] for the
    [body] field, before [fabric/search.py] strips it; [""] when no query term
    occurs. *)
val snippet : segment list -> Search_query.t -> string -> string

(** Sentinel stored for a missing entity id. *)
val none_entity : string

(** Exposed for testing. *)
module Private : sig
  (** glibc 2.42 [logf] (FMA variant) on an f32 value. *)
  val ln : float -> float
end

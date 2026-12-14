(** Point-in-time BM25 document search, a pure-OCaml port of
    [fabric/search.py] ([PitSearchIndex], backed there by tantivy-py 0.26.0).

    Results reproduce tantivy's: the same hits in the same order, the same f32
    scores and the same snippets. This rests on modelling tantivy's index
    layout: [replace_all] builds one segment ([index_from_catalog]);
    [index_document] deletes earlier documents with the same [doc_id] and
    appends a one-document segment ([delete_documents] + [add_document] +
    [commit]). Deleted documents keep counting in BM25 statistics until their
    segment has no live document left, as in tantivy.

    Known divergences from tantivy-py:
    - tantivy merges segments in the background once 8 or more exist; the
      outcome is racy, so after that many [index_document] calls the Python
      scores can differ from these (by the range clause's +1.0 or f32 rounding),
      as can tie order. No merges are modelled.
    - Ties between documents in different segments are broken by segment
      creation order here; tantivy orders segments by random id.
    - IDF uses a port of glibc 2.42's [logf] as selected on x86-64 CPUs with
      FMA, which Rust's [f32::ln] calls. tantivy-py on another libm or CPU can
      differ in the last bit of some scores.
    - Only a subset of the query language is accepted; see {!Search_query}.
    - The on-disk format is this module's own, not a tantivy directory. *)

type doc = Search_exec.doc =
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

type hit =
  { doc_id : string
  ; entity_id : string option
  ; source_id : string
  ; doc_type : string
  ; title : string
  ; known_at : string (** [Ts.to_iso] of the document's [known_at] *)
  ; known_at_us : Ts.t
  ; score : float (** an f32 value, as tantivy returns *)
  ; snippet : string
  ; raw_hash : string
  ; license_class : string
  }
[@@deriving sexp_of, equal]

(** Fields in Python [SearchHit] order; [entity_id] is [null] when absent. *)
val hit_to_json : hit -> Yojson.Safe.t

type t

val create : unit -> t

(** Live documents, in segment then insertion order. *)
val documents : t -> doc list

(** Replace any document with the same [doc_id], then add [doc]. *)
val index_document : t -> doc -> unit

(** Drop everything and index [docs] in the given order (duplicate ids are
    kept, as [index_from_catalog] does). Returns [List.length docs]. *)
val replace_all : t -> doc list -> int

(** [PitSearchIndex.search] without [catalog]: hits with
    [known_at <= as_of], restricted by the pod view's source and license
    lists and by [doc_types] / [entity_ids] when given ([Some []] admits
    nothing; entity [None] is matched by ["__NONE__"]). An empty or
    whitespace query is an error; [top_k <= 0] gives no hits. *)
val search
  :  ?top_k:int
  -> ?pod_view:Views.pod_view
  -> ?doc_types:string list
  -> ?entity_ids:string list
  -> t
  -> as_of:Ts.t
  -> string
  -> (hit list, string) result

(** Write the index (segments, deletions and documents) as JSON lines. *)
val save : t -> string -> unit

(** Read a file written by [save]. Tantivy index directories are not readable. *)
val load : string -> (t, string) result

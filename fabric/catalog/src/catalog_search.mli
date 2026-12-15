(** Causal search over a catalog: [PitSearchIndex.index_from_catalog] and
    [PitSearchIndex.search(..., catalog=...)]. *)

(** Replace the index with the documents visible through
    [core.pit_documents] at [as_of] (every known time when absent) and
    [pod_view], in [known_at, doc_id] order. Returns the count. *)
val index_from_catalog
  :  ?as_of:Ts.t
  -> ?pod_view:Views.pod_view
  -> Search.t
  -> Catalog.t
  -> int

(** BM25 over a fresh snapshot of exactly the documents this pod could see at
    [as_of], so later or out-of-scope documents never set corpus statistics. *)
val search
  :  ?top_k:int
  -> ?pod_view:Views.pod_view
  -> ?doc_types:string list
  -> ?entity_ids:string list
  -> Catalog.t
  -> as_of:Ts.t
  -> string
  -> (Search.hit list, string) result

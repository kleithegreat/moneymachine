open Core

let to_doc (d : Catalog.document) : Search.doc =
  { doc_id = d.doc_id
  ; entity_id = d.entity_id
  ; source_id = d.source_id
  ; doc_type = d.doc_type
  ; title = d.title
  ; body = d.body_text
  ; known_at = d.known_at
  ; raw_hash = d.raw_hash
  ; license_class = d.license_class
  }
;;

let index_from_catalog ?as_of ?pod_view index catalog =
  Search.replace_all
    index
    (List.map (Catalog.pit_documents ?as_of ?pod_view catalog) ~f:to_doc)
;;

let search ?top_k ?pod_view ?doc_types ?entity_ids catalog ~as_of query =
  let snapshot = Search.create () in
  ignore (index_from_catalog ~as_of ?pod_view snapshot catalog : int);
  Search.search ?top_k ?pod_view ?doc_types ?entity_ids snapshot ~as_of query
;;

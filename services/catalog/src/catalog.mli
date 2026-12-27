(** Planes 1-3 bitemporal catalog over DuckDB: an OCaml port of
    [fabric/catalog.py] ([FabricCatalog]).

    It runs the same schema, table macros and queries as the Python module, so
    a database written by either one reads the same in the other, and derived
    identifiers ([canonical_uuid] inputs, stored JSON text) are byte-identical.
    Times are {!Ts.t} values; parse strings at the edge with {!Ts.of_iso}.

    Errors that Python raises as [ValueError] raise [Rejected]; its [KeyError]s
    raise [Not_visible]. DuckDB failures raise {!Duckdb.Error}. *)

exception Rejected of string
exception Not_visible of string

type revision_state =
  | Original
  | Restated
  | Retracted
[@@deriving sexp, compare, equal]

type polarity =
  | Obs
  | Fcst
  | Sched
[@@deriving sexp, compare, equal]

val revision_state_of_string : string -> revision_state
val revision_state_to_string : revision_state -> string
val polarity_of_string : string -> polarity
val polarity_to_string : polarity -> string

(** What [fabric.cas.CASRecord] contributes to [record_artifact]. *)
type artifact =
  { sha256 : string
  ; uri : string
  ; byte_size : int
  ; compressed_size : int
  }

type observation =
  { obs_id : string
  ; entity_id : string
  ; source_id : string
  ; metric : string
  ; value_num : float option
  ; value_text : string option
  ; unit_ : string option
  ; event_time : Ts.t
  ; known_at : Ts.t
  ; revision_id : int
  ; revision_state : revision_state
  ; polarity : polarity
  ; quality_score : float
  ; license_class : string
  ; raw_hash : string
  }
[@@deriving sexp_of, equal]

type document =
  { doc_id : string
  ; entity_id : string option
  ; source_id : string
  ; doc_type : string
  ; title : string
  ; body_text : string
  ; sections_json : string
  ; event_time : Ts.t
  ; known_at : Ts.t
  ; revision_id : int
  ; revision_state : revision_state
  ; polarity : polarity
  ; quality_score : float
  ; license_class : string
  ; raw_hash : string
  }
[@@deriving sexp_of, equal]

type edge =
  { edge_id : string
  ; src_entity_id : string
  ; dst_entity_id : string
  ; rel_type : string
  ; valid_from : Ts.t
  ; valid_to : Ts.t option
  ; known_at : Ts.t
  ; confidence : float
  ; source_id : string
  ; license_class : string
  ; revision_id : int
  ; revision_state : revision_state
  ; raw_hash : string
  }
[@@deriving sexp_of, equal]

type expectation =
  { expectation_id : string
  ; entity_id : string
  ; source_id : string
  ; target_event : string
  ; horizon_end : Ts.t
  ; prob_or_value : float
  ; unit_ : string
  ; polarity : polarity
  ; known_at : Ts.t
  ; revision_id : int
  ; revision_state : revision_state
  ; quality_score : float
  ; license_class : string
  ; raw_hash : string
  }
[@@deriving sexp_of, equal]

type entity_info =
  { entity_type : string
  ; canonical_name : string
  ; aliases : string list
  ; external_ids : (string * string) list
  }
[@@deriving sexp_of, equal]

type asof_row =
  { left_event_time : Ts.t
  ; left_known_at : Ts.t
  ; left_value_num : float option
  ; left_value_text : string option
  ; right_event_time : Ts.t option
  ; right_known_at : Ts.t option
  ; right_value_num : float option
  ; right_value_text : string option
  }
[@@deriving sexp_of, equal]

type document_diff =
  { from_doc_id : string
  ; to_doc_id : string
  ; entity_id : string option
  ; source_id : string
  ; doc_type : string
  ; unified_diff : string
  ; added_lines : string list
  ; removed_lines : string list
  ; section_diffs : (string * (Yojson.Safe.t * Yojson.Safe.t)) list
    (** key, (old, new); a missing section is [`Null], as [dict.get] gives [None] *)
  }

type audit =
  { passed : bool
  ; checked_at : Ts.t
  ; future_known_at_violations : int
  ; lookahead_obs_violations : int
  ; orphan_raw_hash_violations : int
  ; unverified_provenance : int
  ; resurrected_retractions : int
  ; out_of_bounds_scores : int
  ; counts : (string * int) list
  }
[@@deriving sexp_of, equal]

type t

(** [":memory:"] by default. A writable file catalog creates its parent
    directory and (re)applies the schema and macros. With
    [ducklake_data_path] the tables live in a DuckLake attached there (needs
    the [ducklake] extension, which the Nix build does not ship). *)
val open_ : ?ducklake_data_path:string -> ?read_only:bool -> ?path:string -> unit -> t

val close : t -> unit

val with_catalog
  :  ?ducklake_data_path:string
  -> ?read_only:bool
  -> ?path:string
  -> (t -> 'a)
  -> 'a

(** The underlying connection, for adapters that run their own SQL. *)
val db : t -> Duckdb.t

(** Wall-clock now, used where Python defaults to [datetime.now(UTC)]. *)
val now : unit -> Ts.t

val record_artifact
  :  t
  -> ?license_class:string
  -> ?ingested_at:Ts.t
  -> source_id:string
  -> artifact
  -> unit

val upsert_entity
  :  t
  -> ?entity_id:string
  -> ?aliases:string list
  -> ?external_ids:(string * string) list
  -> ?updated_at:Ts.t
  -> ?source_id:string
  -> ?license_class:string
  -> entity_type:string
  -> canonical_name:string
  -> unit
  -> string

(** Replays [core.entity_updates] visible to the pod at [as_of], in order of
    first appearance. *)
val pit_entities : t -> as_of:Ts.t -> Views.pod_view -> (string * entity_info) list

(** All names per entity in [core.dim_entity]; [Some []] gives []. *)
val resolve_entity_aliases : ?entity_ids:string list -> t -> (string * string list) list

val add_edge
  :  t
  -> ?valid_to:Ts.t
  -> ?confidence:float
  -> ?license_class:string
  -> ?revision_id:int
  -> ?revision_state:revision_state
  -> ?edge_id:string
  -> ?max_known_at:Ts.t
  -> src_entity_id:string
  -> dst_entity_id:string
  -> rel_type:string
  -> valid_from:Ts.t
  -> known_at:Ts.t
  -> raw_hash:string
  -> source_id:string
  -> unit
  -> string

val add_observation
  :  t
  -> ?value_num:float
  -> ?value_text:string
  -> ?unit_:string
  -> ?revision_id:int
  -> ?revision_state:revision_state
  -> ?polarity:polarity
  -> ?quality_score:float
  -> ?license_class:string
  -> ?obs_id:string
  -> ?max_known_at:Ts.t
  -> entity_id:string
  -> source_id:string
  -> metric:string
  -> event_time:Ts.t
  -> known_at:Ts.t
  -> raw_hash:string
  -> unit
  -> string

val add_document
  :  t
  -> ?entity_id:string
  -> ?sections:(string * string) list
  -> ?revision_id:int
  -> ?revision_state:revision_state
  -> ?polarity:polarity
  -> ?quality_score:float
  -> ?license_class:string
  -> ?doc_id:string
  -> ?max_known_at:Ts.t
  -> source_id:string
  -> doc_type:string
  -> title:string
  -> body_text:string
  -> event_time:Ts.t
  -> known_at:Ts.t
  -> raw_hash:string
  -> unit
  -> string

val add_expectation
  :  t
  -> ?unit_:string
  -> ?polarity:polarity
  -> ?revision_id:int
  -> ?revision_state:revision_state
  -> ?quality_score:float
  -> ?license_class:string
  -> ?expectation_id:string
  -> ?max_known_at:Ts.t
  -> entity_id:string
  -> source_id:string
  -> target_event:string
  -> horizon_end:Ts.t
  -> prob_or_value:float
  -> known_at:Ts.t
  -> raw_hash:string
  -> unit
  -> string

(** [polarity] defaults to [Some Obs]; [None] or [include_fcst] admits all.
    [bar_span_ms] or [max_lag_ms] bound each event's availability inside the
    macro, before ranking. *)
val pit_latest
  :  ?pod_view:Views.pod_view
  -> ?entity_id:string
  -> ?metric:string
  -> ?polarity:polarity option
  -> ?include_fcst:bool
  -> ?bar_span_ms:int
  -> ?max_lag_ms:int
  -> t
  -> as_of:Ts.t
  -> observation list

val pit_edges
  :  ?valid_at:Ts.t
  -> ?pod_view:Views.pod_view
  -> ?src_entity_id:string
  -> ?dst_entity_id:string
  -> ?rel_type:string
  -> t
  -> as_of:Ts.t
  -> edge list

val pit_expectations
  :  ?pod_view:Views.pod_view
  -> ?entity_id:string
  -> ?target_event:string
  -> t
  -> as_of:Ts.t
  -> expectation list

(** Chronological revisions with [delta_from_prev] ([Delta_t^rev]). *)
val revision_diff_observations
  :  ?source_id:string
  -> ?event_time:Ts.t
  -> ?as_of:Ts.t
  -> ?pod_view:Views.pod_view
  -> t
  -> entity_id:string
  -> metric:string
  -> (observation * float option) list

(** Documents visible through [core.pit_documents]; [as_of = None] admits every
    known time. Ordered by [known_at], then [doc_id], as the search index
    rebuild reads them. *)
val pit_documents : ?as_of:Ts.t -> ?pod_view:Views.pod_view -> t -> document list

val diff_document_versions
  :  ?doc_ids:string list
  -> ?source_id:string
  -> ?entity_id:string
  -> ?doc_type:string
  -> ?t_prev:Ts.t
  -> ?t_curr:Ts.t
  -> ?as_of:Ts.t
  -> ?pod_view:Views.pod_view
  -> t
  -> document_diff

val bitemporal_asof_join
  :  ?tolerance_seconds:float
  -> ?start_time:Ts.t
  -> ?end_time:Ts.t
  -> ?pod_view:Views.pod_view
  -> t
  -> left_entity_id:string
  -> left_source_id:string
  -> left_metric:string
  -> right_entity_id:string
  -> right_source_id:string
  -> right_metric:string
  -> as_of:Ts.t
  -> asof_row list

val audit_invariants : ?now:Ts.t -> t -> audit

(** JSON in the shape the Python methods return (times as [isoformat()]). *)
module Json : sig
  val observation : ?delta_from_prev:float option -> observation -> Yojson.Safe.t
  val document : document -> Yojson.Safe.t
  val edge : edge -> Yojson.Safe.t
  val expectation : expectation -> Yojson.Safe.t
  val entities : (string * entity_info) list -> Yojson.Safe.t
  val aliases : (string * string list) list -> Yojson.Safe.t
  val asof_row : asof_row -> Yojson.Safe.t
  val document_diff : document_diff -> Yojson.Safe.t
  val audit : audit -> Yojson.Safe.t
end

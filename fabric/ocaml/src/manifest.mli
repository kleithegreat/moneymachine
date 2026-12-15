(** Declarative YAML source manifests for the data fabric.

    Mirrors the Pydantic contract in [fabric/manifest.py]. Every manifest this
    module accepts is also accepted by the Python loader, with the same values.
    It is stricter where Python is permissive: see [wiki/systems/manifests.md]. *)

open! Core

type modality =
  | Tabular
  | Event_log
  | Document
  | Document_and_structured_diff
  | Spatial_stream
  | Tensor_virtual
  | L3_book
[@@deriving sexp_of, equal, enumerate]

type storage_tier =
  | Local_hot_ducklake
  | Local_cold_parquet
  | Remote_virtual_icechunk
  | On_demand_ephemeral
[@@deriving sexp_of, equal, enumerate]

type temporal_semantics =
  | Append_only
  | Restatable_vintage
  | Prospective_forecast
  | Snapshot_diff
[@@deriving sexp_of, equal, enumerate]

type temporal_polarity =
  | Obs
  | Fcst
  | Sched
[@@deriving sexp_of, equal, enumerate]

type license_class =
  | Public_domain
  | Cc_by
  | Personal_research
  | Non_commercial
  | Commercial_api
  | Restricted_internal
[@@deriving sexp_of, equal, enumerate]

(** Wire names, as written in YAML and in the Python [Literal]s. *)

val modality_to_string : modality -> string
val storage_tier_to_string : storage_tier -> string
val temporal_semantics_to_string : temporal_semantics -> string
val temporal_polarity_to_string : temporal_polarity -> string
val license_class_to_string : license_class -> string

type entity_resolver =
  { local_key : string
  ; target_node_type : string
  ; resolver_pipeline : string
  }
[@@deriving sexp_of, equal]

type quality_sla =
  { max_freshness_lag_hours : float option (** finite and [> 0] when present *)
  ; require_raw_cas_hash : bool
  ; reject_future_known_at : bool
  }
[@@deriving sexp_of, equal]

type t =
  { source_id : string
  ; domain : string
  ; modality : modality
  ; storage_tier : storage_tier
  ; temporal_semantics : temporal_semantics
  ; temporal_polarity : temporal_polarity (** default [Obs] *)
  ; license_class : license_class (** default [Personal_research] *)
  ; retroactive_history_start : Time_ns.t option
  ; live_collection_start : Time_ns.t option
  ; cadence : string
  ; entity_resolvers : entity_resolver list
  ; quality_sla : quality_sla
  }
[@@deriving equal]

(** Every field, with times as RFC 3339 UTC strings. *)
val to_yojson : t -> Yojson.Safe.t

(** Validate one YAML document. Errors are complete, one line each, and name
    the field path and source line. *)
val of_yaml_string : string -> (t, string list) Result.t

(** [load path] reads and validates one manifest file; errors are prefixed
    with [path]. *)
val load : string -> (t, string list) Result.t

(** [load_all dir] validates every [*.yaml] and [*.yml] file in [dir], in byte
    order of file name, and returns them keyed by [source_id] in that order.
    Fails on a missing directory, on any invalid file and on a repeated
    [source_id]; all failures are reported, not only the first. An existing
    empty directory yields [Ok []]. *)
val load_all : string -> ((string * t) list, string list) Result.t

(** The [validate-manifests] report, field for field as the retired
    [python -m fabric validate-manifests] printed it. *)
val summary : (string * t) list -> Yojson.Safe.t

module For_testing : sig
  (** Whether PyYAML's [SafeLoader] could resolve this plain (unquoted)
      scalar to something other than [str]. Errs toward [true]. *)
  val plain_may_be_non_string : string -> bool

  (** Strict RFC 3339 with seconds and an explicit offset, within the range
      [Time_ns.t] holds (about 1823-11-12 to 2116-02-20). *)
  val parse_timestamp : string -> Time_ns.t option
end

(** Port of [fabric/adapters/datalayer_bridge.py]: bridge the data layer
    recorder's poll logs ([<live_dir>/<prefix>-*.jsonl]) and gzipped bodies
    ([<live_dir>/raw/<sha256>.gz]) into CAS and the catalog.

    Only successful polls whose body hashes to the logged digest are used;
    everything is known at the poll's receipt ([recv]), never before its
    [sent] time. [boc-fx] and [bcb-selic] snapshots are decoded by
    [mmfabric daily]; other bodies contribute their first 32 finite numeric
    leaves. Re-runs add nothing; a different body for an existing observation
    raises [Catalog.Rejected]. See wiki/architecture.md. *)

type stats =
  { records : int
  ; skipped : int
  ; observations : int
  ; documents : int
  }
[@@deriving sexp_of, equal]

val stats_to_json : stats -> Yojson.Safe.t

(** [_extract_numeric_metrics]: dotted / indexed paths of the finite numeric
    leaves in key order, lists of at most 8 items, 32 at most. Raises
    [Catalog.Rejected] for an integer too large for a double. *)
val numeric_metrics : Yojson.Safe.t -> (string * float) list

(** [_parse_timestamp]: epoch seconds, or milliseconds past 1e11, or ISO-8601. *)
val parse_timestamp : Yojson.Safe.t -> Ts.t option

(** [license_class] maps a source name to its license class (Python's
    [ingest.terms.license_class]). [feeds_path] is the recorder's
    [venue/sources/datalayer.json]. *)
val ingest
  :  ?prefix:string
  -> ?feeds:string list
  -> ?limit:int
  -> ?search_index:Search.t
  -> feeds_path:string
  -> license_class:(string -> string)
  -> cas:Cas_client.t
  -> Catalog.t
  -> string
  -> stats

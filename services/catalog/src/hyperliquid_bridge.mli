(** Port of [fabric/adapters/hyperliquid_bridge.py]: Hyperliquid L2 archive
    Parquet snapshots and WebSocket JSONL recordings ([.jsonl] or
    [.jsonl.zst], mmrec frames or bare books) into CAS and the catalog.

    Each book is known at [max(recv, time) + known_lag_ms]: never before its
    exchange time, and only archive rows without [recv] fall back to it. Every
    sampled record's own bytes (a JSONL line, or for Parquet a canonical JSON
    projection of the typed fields used) are stored in CAS and cited by its
    observations, with [core.book_lineage] tying them to the file and payload
    hashes. Re-runs add nothing; different evidence for an existing
    observation raises [Catalog.Rejected]. See wiki/architecture.md. *)

type book =
  { symbol : string
  ; event : Ts.t
  ; known : Ts.t
  ; mid : float
  ; bid_px : float option
  ; bid_sz : float option
  ; ask_px : float option
  ; ask_sz : float option
  }
[@@deriving sexp_of, equal]

type record =
  | Line of string (** one JSONL line, with its newline *)
  | Row of Yojson.Safe.t (** one Parquet row as a JSON object *)

(** [_parse_book]: [None] for a record Python skips. Raises
    [Catalog.Rejected] for a valid book whose symbol is not ASCII, which
    [str.upper] would treat differently. *)
val parse_book : record -> default_coin:string -> known_lag_ms:int -> book option

(** The CAS evidence for a sampled record: a line's own bytes, or for a row
    [json.dumps({"book": ..., "recv": ..., "lag_ms": ...}, sort_keys=True)]. *)
val evidence : record -> book -> known_lag_ms:int -> string

type result =
  { rows : int
  ; observations : int
  ; skipped : int
  }
[@@deriving sexp_of, equal]

type totals =
  { files : int
  ; rows : int
  ; observations : int
  ; skipped : int
  }
[@@deriving sexp_of, equal]

val result_to_json : result -> Yojson.Safe.t
val totals_to_json : totals -> Yojson.Safe.t

(** [snapshots/<COIN>/<YYYYMMDD>.parquet]; [coin] defaults to the parent
    directory's name. *)
val ingest_archive_parquet
  :  ?coin:string
  -> ?known_lag_ms:int
  -> ?stride:int
  -> ?source_id:string
  -> ?license_class:string
  -> cas:Cas_client.t
  -> Catalog.t
  -> string
  -> result

val ingest_ws_jsonl
  :  ?default_coin:string
  -> ?known_lag_ms:int
  -> ?stride:int
  -> ?source_id:string
  -> ?license_class:string
  -> cas:Cas_client.t
  -> Catalog.t
  -> string
  -> result

(** One file, or every [.parquet], [.jsonl] and [.jsonl.zst] file under a
    directory in path order, skipping non-book mmrec channels. *)
val ingest_path
  :  ?coin:string
  -> ?known_lag_ms:int
  -> ?stride:int
  -> cas:Cas_client.t
  -> Catalog.t
  -> string
  -> totals

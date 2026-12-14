(** Read-only paired-arm linkage over [Ledger] SQLite databases
    (wiki/research/agenda.md, eventual backlog 1).

    Links reading and conditional-ablation forecasts via structured objects in
    [rationale_citations] without changing the [Ledger] SQLite schema, keeping
    the schema of the retired Python writer. All database access opens the file
    [READONLY] with [PRAGMA query_only = ON]. *)

type arm_record =
  { seq : int
  ; forecast_id : string
  ; pod_id : string
  ; submitted_at : Ledger.Time.t
  ; entity_id : string
  ; target_event : string
  ; horizon_end : Ledger.Time.t
  ; prob_estimate : float
  ; audit_status : Paired_brier.audit_status
  ; scientific_digest : string option
  ; operational : Manifest.operational option
  ; outcome : int option
  ; resolved_at : Ledger.Time.t option
  ; evidence_hash : string option
  }

type matched_pair =
  { pair_id : string
  ; reading : arm_record option
  ; ablation : arm_record option
  }

type error =
  | Ledger_error of Ledger.error
  | Tampered_ledger of string
  | Legacy_pair_row of string
  | Malformed_citation of string * string
  | Duplicate_arm of string * Paired_brier.arm
  | Invalid_resolution of string
  | Mismatched_pair_target of string
  | Conflicting_outcomes of string
  | Mismatched_scientific_digest of string
  | Scoring_error of Paired_brier.error

val error_to_string : error -> string

(** Build a structured [rationale_citations] entry tagging a forecast with its
    [pair_id], [arm], and optional [audit_status], [scientific_digest], and
    [operational] identity metadata. *)
val linkage_citation
  :  ?audit_status:Paired_brier.audit_status
  -> ?scientific_digest:string
  -> ?operational:Manifest.operational
  -> pair_id:string
  -> arm:Paired_brier.arm
  -> unit
  -> Yojson.Safe.t

(** Open [path] read-only ([READONLY] + [PRAGMA query_only = ON]) and extract
    all paired-arm forecasts and their resolutions in first-seen sequence order.
    Forecasts without a paired-arm citation are ignored. Fails closed on
    corrupt linkage metadata, duplicate [(pair_id, arm)] entries, legacy paired
    rows, or invalid resolutions. *)
val read_pairs : string -> (matched_pair list, error) result

(** Convert a [matched_pair] into a [Paired_brier.pair], verifying that both
    arms (when present) match on [entity_id], [target_event], [horizon_end],
    [scientific_digest] (when tagged), and resolved [outcome]. If
    [?expected_scientific_digest] is given, every present arm must carry that
    exact digest. *)
val to_brier_pair
  :  ?expected_scientific_digest:string
  -> matched_pair
  -> (Paired_brier.pair, error) result

(** End-to-end read-only verification, pair extraction, and weekly-clustered
    paired Brier scoring on a SQLite ledger file. Verifies schema and hash-chain
    integrity via [Ledger.audit_db] before scoring. When [?registered] is
    omitted, all extracted pair IDs form the registered cohort (still rejecting
    any missing arm or unresolved pair). *)
val score_db
  :  ?looks:int
  -> ?alpha:float
  -> ?scientific_digest:string
  -> ?registered:string list
  -> string
  -> (Paired_brier.report, error) result

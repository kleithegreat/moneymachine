(** Bitemporal PIT and ASOF causal core mirroring [services/proofs/Fabric/Causal.lean]. *)

type polarity =
  | Obs
  | Fcst
  | Sched
[@@deriving sexp_of, equal, compare, quickcheck]

type revision_state =
  | Original
  | Restated
  | Retracted
[@@deriving sexp_of, equal, quickcheck]

type obs_key =
  { entity : string
  ; source : string
  ; metric : string
  ; event_time : int
  ; polarity : polarity
  }
[@@deriving sexp_of, equal, compare, quickcheck]

type obs =
  { key : obs_key
  ; known_at : int
  ; revision_id : int
  ; obs_id : int
  ; state : revision_state
  ; quality : int
  ; license : string
  }
[@@deriving sexp_of, equal, quickcheck]

type pod_view =
  { allowed_sources : string list option
  ; allowed_licenses : string list option
  ; min_quality : int
  ; polarity_filter : polarity option
  }
[@@deriving sexp_of, equal, quickcheck]

val admits : pod_view -> obs -> bool

(* Reference scans. Each call reads every row; [Index] gives the same answers. *)
val latest_revision : obs list -> pod_view -> as_of:int -> obs_key -> obs option
val pit_latest : obs list -> pod_view -> as_of:int -> obs_key -> obs option
val asof_match : obs list -> pod_view -> as_of:int -> left_event_time:int -> obs option

(** Immutable in-memory snapshot of [rows] for one [pod_view] and [as_of].

    [build] reads the rows once, in O(n log n). Rows received after [as_of] or
    outside the view are dropped, so queries cannot see them. Each lookup then
    returns the same answer as the scan of the same name on the same rows, with
    the same [view] and [as_of]: the rightmost row wins rank ties and exact
    duplicates. Quality and retraction are checked only after the revision is
    chosen. [asof_match] takes O(log k) for k keys, and key lookups O(log k)
    comparisons. *)
module Index : sig
  type t

  val build : obs list -> pod_view -> as_of:int -> t
  val view : t -> pod_view
  val as_of : t -> int
  val latest_revision : t -> obs_key -> obs option
  val pit_latest : t -> obs_key -> obs option
  val asof_match : t -> left_event_time:int -> obs option
end

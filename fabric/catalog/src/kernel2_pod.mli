(** Port of [fabric/adapters/kernel2_pod.py]: price-only A18 staging tables
    for kernel2 ([<COIN>.parquet] bars, optional [obs_<metric>.parquet]
    observation series and [header.json]).

    Bars are complete [open, close) buckets frozen at their close: each event
    counts only with the revision known by its bar's close ([bar_span_ms]
    inside the PIT macro), the export window must end no later than
    [as_of_utc], and no traded volume is inferred. *)

type coin_spec =
  { name : string
  ; entity_id : string
  ; sz_decimals : int
  ; figures : int
  ; decimals : int
  ; max_leverage : int
  ; metric : string
  }

type request =
  { coins : coin_spec list
  ; start_utc : Ts.t
  ; end_utc : Ts.t
  ; as_of_utc : Ts.t
  ; pod_view : Views.pod_view option
  ; bar_span_ms : int
  ; stale_ms : int option
  ; cash : string
  ; half_spread : string
  ; depth : string
  ; maker_fee : string
  ; taker_fee : string
  ; fill_mode : string
  ; extra_observation_metrics : (string * string * string * int) list
    (** entity_id, metric, unit, lag_ms *)
  }

(** The keyword arguments of [export_kernel2_bar_market] as a JSON object,
    with Python's defaults; coins as [Kernel2CoinSpec] field objects and
    [extra_observation_metrics] as 4-element arrays. Raises
    [Catalog.Rejected] on a malformed request. *)
val request_of_json : Yojson.Safe.t -> request

type bar =
  { time : int (** close, epoch ms *)
  ; open_ : float
  ; high : float
  ; low : float
  ; close : float
  }
[@@deriving sexp_of, equal]

(** [_bucket_bars] over PIT rows in their given order. *)
val bucket_bars
  :  Catalog.observation list
  -> start_ms:int
  -> end_ms:int
  -> bar_span_ms:int
  -> bar list

type export =
  { output_dir : string
  ; header_path : string
  ; parquet_paths : (string * string) list
  ; coin_bar_counts : (string * int) list
  ; as_of_utc : string
  ; pod_id : string
  ; observation_sources : string list
  }

val export_to_json : export -> Yojson.Safe.t

(** Raises [Catalog.Rejected] with Python's messages when the window leaks
    past [as_of_utc], is empty or off the bar grid, the stale bound breaks
    A18, a coin's precision is invalid, or a coin's window mixes sources. *)
val export : Catalog.t -> output_dir:string -> request -> export

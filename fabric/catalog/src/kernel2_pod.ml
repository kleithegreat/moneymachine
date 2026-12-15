open Core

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
  }

let request_of_json json =
  let open Yojson.Safe.Util in
  let opt key ~default f =
    match member key json with
    | `Null -> default
    | v -> f v
  in
  let time key =
    match Ts.of_iso (to_string (member key json)) with
    | Ok t -> t
    | Error msg -> raise (Catalog.Rejected msg)
  in
  let coin c =
    let int key ~default =
      match member key c with
      | `Null -> default
      | v -> to_int v
    in
    { name = to_string (member "name" c)
    ; entity_id = to_string (member "entity_id" c)
    ; sz_decimals = int "sz_decimals" ~default:4
    ; figures = int "figures" ~default:5
    ; decimals = int "decimals" ~default:2
    ; max_leverage = int "max_leverage" ~default:20
    ; metric =
        (match member "metric" c with
         | `Null -> "mid_px"
         | v -> to_string v)
    }
  in
  try
    { coins = List.map (to_list (member "coins" json)) ~f:coin
    ; start_utc = time "start_utc"
    ; end_utc = time "end_utc"
    ; as_of_utc = time "as_of_utc"
    ; pod_view =
        opt "pod_view" ~default:None (fun v ->
          match Views.pod_view_of_json v with
          | Ok p -> Some p
          | Error msg -> raise (Catalog.Rejected msg))
    ; bar_span_ms = opt "bar_span_ms" ~default:60_000 to_int
    ; stale_ms = opt "stale_ms" ~default:None (fun v -> Some (to_int v))
    ; cash = opt "cash" ~default:"100000" to_string
    ; half_spread = opt "half_spread" ~default:"0.0005" to_string
    ; depth = opt "depth" ~default:"100000" to_string
    ; maker_fee = opt "maker_fee" ~default:"0.00015" to_string
    ; taker_fee = opt "taker_fee" ~default:"0.00045" to_string
    ; fill_mode = opt "fill_mode" ~default:"pessimistic" to_string
    ; extra_observation_metrics =
        opt "extra_observation_metrics" ~default:[] (fun v ->
          List.map (to_list v) ~f:(fun t ->
            match to_list t with
            | [ e; m; u; l ] -> to_string e, to_string m, to_string u, to_int l
            | _ -> raise (Catalog.Rejected "extra_observation_metrics takes 4-tuples")))
    }
  with
  | Type_error (msg, _) -> raise (Catalog.Rejected ("malformed request: " ^ msg))
;;

type bar =
  { time : int
  ; open_ : float
  ; high : float
  ; low : float
  ; close : float
  }
[@@deriving sexp_of, equal]

(* [(ts - epoch) // timedelta(milliseconds=1)]: floor division. *)
let to_ms (t : Ts.t) = t /% 1000

(* Python's [max] / [min]: the first extreme value wins ties. *)
let extreme vals ~better =
  List.fold (List.tl_exn vals) ~init:(List.hd_exn vals) ~f:(fun acc v ->
    if better v acc then v else acc)
;;

let bucket_bars (rows : Catalog.observation list) ~start_ms ~end_ms ~bar_span_ms =
  let buckets =
    List.fold rows ~init:Int.Map.empty ~f:(fun acc row ->
      match row.value_num with
      | None -> acc
      | Some v ->
        let et_ms = to_ms row.event_time in
        if start_ms <= et_ms && et_ms < end_ms
        then (
          let close = ((et_ms /% bar_span_ms) + 1) * bar_span_ms in
          Map.add_multi acc ~key:close ~data:v)
        else acc)
  in
  Map.to_alist buckets
  |> List.map ~f:(fun (time, rev_vals) ->
    let vals = List.rev rev_vals in
    { time
    ; open_ = List.hd_exn vals
    ; high = extreme vals ~better:Float.( > )
    ; low = extreme vals ~better:Float.( < )
    ; close = List.last_exn vals
    })
;;

type export =
  { output_dir : string
  ; header_path : string
  ; parquet_paths : (string * string) list
  ; coin_bar_counts : (string * int) list
  ; as_of_utc : string
  ; pod_id : string
  ; observation_sources : string list
  }

let export_to_json e =
  let strings l = `Assoc (List.map l ~f:(fun (k, v) -> k, `String v)) in
  `Assoc
    [ "output_dir", `String e.output_dir
    ; "header_path", `String e.header_path
    ; "parquet_paths", strings e.parquet_paths
    ; "coin_bar_counts", `Assoc (List.map e.coin_bar_counts ~f:(fun (k, v) -> k, `Int v))
    ; "as_of_utc", `String e.as_of_utc
    ; "pod_id", `String e.pod_id
    ; ( "observation_sources"
      , `List (List.map e.observation_sources ~f:(fun s -> `String s)) )
    ]
;;

(* Columns as given, rows as [Duckdb.value] lists; written by a private
   in-memory DuckDB so the catalog connection is never touched. *)
let write_parquet path ~columns rows =
  let db = Duckdb.open_ ":memory:" in
  Exn.protect
    ~finally:(fun () -> Duckdb.close db)
    ~f:(fun () ->
      let cols =
        String.concat ~sep:", " (List.map columns ~f:(fun (n, ty) -> n ^ " " ^ ty))
      in
      Duckdb.exec db (sprintf "CREATE TABLE staged (%s)" cols);
      let marks = String.concat ~sep:", " (List.map columns ~f:(fun _ -> "?")) in
      List.iter rows ~f:(fun row ->
        ignore
          (Duckdb.query db (sprintf "INSERT INTO staged VALUES (%s)" marks) row
           : string array * Duckdb.value array list));
      let quoted = String.substr_replace_all path ~pattern:"'" ~with_:"''" in
      Duckdb.exec db (sprintf "COPY staged TO '%s' (FORMAT parquet)" quoted))
;;

let bar_columns =
  [ "time", "BIGINT"
  ; "open", "DOUBLE"
  ; "high", "DOUBLE"
  ; "low", "DOUBLE"
  ; "close", "DOUBLE"
  ; "volume", "DOUBLE"
  ]
;;

let reject fmt = ksprintf (fun msg -> raise (Catalog.Rejected msg)) fmt

let export cat ~output_dir (r : request) =
  if r.end_utc > r.as_of_utc
  then
    reject "end_utc %s exceeds as_of_utc %s" (Ts.to_iso r.end_utc) (Ts.to_iso r.as_of_utc);
  if r.start_utc >= r.end_utc
  then
    reject
      "start_utc %s must precede end_utc %s"
      (Ts.to_iso r.start_utc)
      (Ts.to_iso r.end_utc);
  if r.bar_span_ms <= 0 then reject "bar_span_ms must be > 0, got %d" r.bar_span_ms;
  if
    List.exists [ r.start_utc; r.end_utc ] ~f:(fun t ->
      t % 1000 <> 0 || to_ms t % r.bar_span_ms <> 0)
  then reject "start and end must align to the UTC bar grid";
  let stale = Option.value r.stale_ms ~default:(2 * r.bar_span_ms) in
  if not (r.bar_span_ms < stale && stale <= 2 * r.bar_span_ms)
  then reject "A18 requires bar_span_ms < stale_ms <= 2 * bar_span_ms, got %d" stale;
  let out_root = Pyval.path_str output_dir in
  Core_unix.mkdir_p out_root;
  let start_ms = to_ms r.start_utc
  and end_ms = to_ms r.end_utc in
  let in_window t = r.start_utc <= t && t < r.end_utc in
  let coin_results =
    List.map r.coins ~f:(fun spec ->
      if spec.sz_decimals > 6 || spec.figures < 1 || spec.decimals > 8
      then reject "invalid A18 coin precision constraints on %s" spec.name;
      let pit_rows =
        Catalog.pit_latest
          ?pod_view:r.pod_view
          ~entity_id:spec.entity_id
          ~metric:spec.metric
          ~bar_span_ms:r.bar_span_ms
          cat
          ~as_of:r.as_of_utc
      in
      let sources =
        List.filter_map pit_rows ~f:(fun row ->
          Option.some_if (in_window row.event_time) row.source_id)
        |> List.dedup_and_sort ~compare:String.compare
      in
      if List.length sources > 1
      then reject "select one price source per coin with PodView";
      let bars = bucket_bars pit_rows ~start_ms ~end_ms ~bar_span_ms:r.bar_span_ms in
      let path = sprintf "%s/%s.parquet" out_root spec.name in
      write_parquet
        path
        ~columns:bar_columns
        (List.map bars ~f:(fun b ->
           Duckdb.
             [ Int b.time
             ; Float b.open_
             ; Float b.high
             ; Float b.low
             ; Float b.close
             ; Float 0.
             ]));
      let entry =
        `Assoc
          [ "name", `String spec.name
          ; "sz_decimals", `Int spec.sz_decimals
          ; "figures", `Int spec.figures
          ; "decimals", `Int spec.decimals
          ; ( "tiers"
            , `List
                [ `Assoc [ "from", `String "0"; "max_leverage", `Int spec.max_leverage ] ]
            )
          ]
      in
      (spec.name, path), (spec.name, List.length bars), entry)
  in
  let obs_results =
    List.map r.extra_observation_metrics ~f:(fun (entity_id, metric, unit_, lag_ms) ->
      let rows =
        Catalog.pit_latest
          ?pod_view:r.pod_view
          ~entity_id
          ~metric
          ~max_lag_ms:lag_ms
          cat
          ~as_of:r.as_of_utc
      in
      let path = sprintf "%s/obs_%s.parquet" out_root metric in
      let records =
        List.filter_map rows ~f:(fun row ->
          match row.value_num with
          | Some v when in_window row.event_time ->
            let bump = if row.event_time % 1000 <> 0 then 1 else 0 in
            Some Duckdb.[ Int (to_ms row.event_time + bump); Float v ]
          | _ -> None)
      in
      write_parquet path ~columns:[ "time", "BIGINT"; "value", "DOUBLE" ] records;
      let spec =
        `Assoc
          [ "name", `String metric
          ; "unit", `String unit_
          ; "kind", `String "state"
          ; "lag", `Int lag_ms
          ]
      in
      ("obs:" ^ metric, path), spec, metric)
  in
  let header =
    `Assoc
      [ "horizon", `Assoc [ "start", `Int start_ms; "end", `Int end_ms ]
      ; ( "venue"
        , `Assoc
            [ "fill", `String r.fill_mode
            ; "lambda", `Int 0
            ; "delta", `Int r.bar_span_ms
            ; "stale", `Int stale
            ; "cap", `String "1000000"
            ; "minimum", `String "10"
            ] )
      ; "cash", `String r.cash
      ; "coins", `List (List.map coin_results ~f:(fun (_, _, e) -> e))
      ; ( "fees"
        , `List
            [ `Assoc
                [ "from", `Int start_ms
                ; "tier", `String "base"
                ; "maker", `String r.maker_fee
                ; "taker", `String r.taker_fee
                ]
            ] )
      ; ( "sources"
        , `Assoc
            [ "listings", `Assoc [ "lag", `Int 0 ]
            ; ( "funding"
              , `Assoc
                  [ "encoding", `String "string"
                  ; "lag", `Int r.bar_span_ms
                  ; "late", `Int (2 * r.bar_span_ms)
                  ] )
            ; ( "bars"
              , `Assoc
                  [ "span", `Int r.bar_span_ms
                  ; "half_spread", `String r.half_spread
                  ; "depth", `String r.depth
                  ] )
            ; "observations", `List (List.map obs_results ~f:(fun (_, s, _) -> s))
            ] )
      ; ( "aliases"
        , `Assoc
            [ ( "coins"
              , `Assoc
                  (Pyfmt.dict_of_pairs
                     (List.map r.coins ~f:(fun c -> c.name, `String c.entity_id))) )
            ; "sources", `Assoc []
            ] )
      ]
  in
  let header_path = out_root ^ "/header.json" in
  Out_channel.write_all header_path ~data:(Pyval.dumps_indent2 header ^ "\n");
  { output_dir = out_root
  ; header_path
  ; parquet_paths =
      Pyfmt.dict_of_pairs
        (List.map coin_results ~f:(fun (p, _, _) -> p)
         @ List.map obs_results ~f:(fun (p, _, _) -> p))
  ; coin_bar_counts = Pyfmt.dict_of_pairs (List.map coin_results ~f:(fun (_, c, _) -> c))
  ; as_of_utc = Ts.to_iso r.as_of_utc
  ; pod_id = Option.value_map r.pod_view ~default:"default" ~f:(fun p -> p.pod_id)
  ; observation_sources = List.map obs_results ~f:(fun (_, _, m) -> m)
  }
;;

open Core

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
  | Line of string
  | Row of Yojson.Safe.t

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

let result_to_json (r : result) =
  `Assoc
    [ "rows", `Int r.rows
    ; "observations", `Int r.observations
    ; "skipped", `Int r.skipped
    ]
;;

let totals_to_json (t : totals) =
  `Assoc
    [ "files", `Int t.files
    ; "rows", `Int t.rows
    ; "observations", `Int t.observations
    ; "skipped", `Int t.skipped
    ]
;;

(* Any exception Python's loop catches (KeyError, IndexError, TypeError,
   ValueError, OverflowError, OSError) for a record. *)
exception Bad

let need = function
  | Some x -> x
  | None -> raise Bad
;;

(* [d[key]]: a dict lookup that fails on anything but a dict. *)
let field key v = if Pyval.is_dict v then need (Pyval.get key v) else raise Bad

(* [_number]. *)
let number : Yojson.Safe.t -> float = function
  | `Bool _ -> raise Bad
  | v ->
    let n = need (Pyval.float_of_value v) in
    if Float.is_finite n then n else raise Bad
;;

(* [_timestamp]: epoch milliseconds as a Python int. *)
let timestamp : Yojson.Safe.t -> Ts.t = function
  | `Int n -> need (Pyval.fromtimestamp (Float.of_int n /. 1000.))
  | `Intlit s -> need (Pyval.fromtimestamp (Float.of_string s /. 1000.))
  | _ -> raise Bad
;;

(* [_top]. *)
let top row k =
  match Pyval.get k row with
  | None | Some `Null -> None
  | Some (`List (x :: _)) -> Some (number x)
  | Some _ -> raise Bad
;;

let level = function
  | `List (entry :: _) -> number (field "px" entry), number (field "sz" entry)
  | _ -> raise Bad
;;

let parse obj ~line ~default_coin ~lag_us =
  if not (Pyval.is_dict obj) then raise Bad;
  let msg = Pyval.mem "msg" obj in
  let row, symbol, received =
    if msg
    then (
      (* Both mmrec l2Book and l2Book-fast files contain l2Book frames. *)
      let frame = field "msg" obj in
      (match field "channel" frame with
       | `String "l2Book" -> ()
       | _ -> raise Bad);
      let row = field "data" frame in
      let symbol = field "coin" row in
      row, symbol, timestamp (field "recv" obj))
    else (
      let symbol =
        match Pyval.get "coin" obj with
        | Some c when Pyval.truthy c -> c
        | _ -> `String default_coin
      in
      (* Only archive snapshots may use modeled arrival at exchange time. *)
      let recv =
        if line
        then field "recv" obj
        else (
          let time = field "time" obj in
          Option.value (Pyval.get "recv" obj) ~default:time)
      in
      obj, symbol, timestamp recv)
  in
  let symbol =
    match symbol with
    | `String s when not (String.is_empty (String.strip ~drop:Pyval.is_space s)) -> s
    | _ -> raise Bad
  in
  let event = timestamp (field "time" row) in
  let known = Int.max received event + lag_us in
  if not (Pyval.in_datetime_range known) then raise Bad;
  let bid_px, bid_sz, ask_px, ask_sz =
    if (not (Pyval.mem "levels" row)) && not msg
    then top row "bid_px", top row "bid_sz", top row "ask_px", top row "ask_sz"
    else (
      match field "levels" row with
      | `List [ bids; asks ] ->
        let bp, bs = level bids in
        let ap, az = level asks in
        Some bp, Some bs, Some ap, Some az
      | _ -> raise Bad)
  in
  let mid =
    match Pyval.get "mid" row with
    | Some m when not (Yojson.Safe.equal m `Null) -> number m
    | _ ->
      (match bid_px, ask_px with
       | Some b, Some a -> number (`Float (0.5 *. (b +. a)))
       | _ -> raise Bad)
  in
  { symbol; event; known; mid; bid_px; bid_sz; ask_px; ask_sz }
;;

let parse_book record ~default_coin ~known_lag_ms =
  let lag_us = known_lag_ms * 1000 in
  let book =
    try
      match record with
      | Line bytes ->
        Some
          (parse (need (Pyval.json_loads_bytes bytes)) ~line:true ~default_coin ~lag_us)
      | Row obj -> Some (parse obj ~line:false ~default_coin ~lag_us)
    with
    | Bad -> None
  in
  Option.map book ~f:(fun b ->
    if not (String.for_all b.symbol ~f:(fun c -> Char.to_int c < 0x80))
    then
      raise
        (Catalog.Rejected
           (sprintf "non-ASCII book symbol %s is not supported" (Pyfmt.str_repr b.symbol)));
    { b with symbol = String.uppercase b.symbol })
;;

let evidence record book ~known_lag_ms =
  match record with
  | Line bytes -> bytes
  | Row obj ->
    (* JSONL retains exact record bytes. Parquet has no standalone row bytes:
       project only the typed fields used here, never file or batch metadata. *)
    let num = function
      | None -> "null"
      | Some f -> Pyfmt.float_repr f
    in
    let recv =
      match Pyval.get "recv" obj with
      | None | Some `Null -> "null"
      | Some (`Int n) -> Int.to_string n
      | Some v -> failwith ("unexpected recv in a valid book: " ^ Pyval.repr v)
    in
    sprintf
      {|{"book": {"ask_px": %s, "ask_sz": %s, "bid_px": %s, "bid_sz": %s, "event": %s, "known": %s, "mid": %s, "symbol": %s}, "lag_ms": %d, "recv": %s}|}
      (num book.ask_px)
      (num book.ask_sz)
      (num book.bid_px)
      (num book.bid_sz)
      (Pyfmt.json_string (Ts.to_iso book.event))
      (Pyfmt.json_string (Ts.to_iso book.known))
      (Pyfmt.float_repr book.mid)
      (Pyfmt.json_string book.symbol)
      known_lag_ms
      recv
;;

let emit_tick_metrics cat ~entity_id ~source_id ~license_class ~raw_hash book =
  let metrics =
    [ "mid_px", Some book.mid, "USD"
    ; "best_bid_px", book.bid_px, "USD"
    ; "best_ask_px", book.ask_px, "USD"
    ; "top_bid_sz", book.bid_sz, "BASE"
    ; "top_ask_sz", book.ask_sz, "BASE"
    ]
  in
  let spread =
    match book.bid_px, book.ask_px with
    | Some b, Some a when Float.(book.mid > 0.) ->
      let bps = (a -. b) /. book.mid *. 10_000. in
      if Float.is_finite bps then [ "spread_bps", Some bps, "BPS" ] else []
    | _ -> []
  in
  List.count (metrics @ spread) ~f:(fun (metric, value, unit_) ->
    match value with
    | None -> false
    | Some value_num ->
      let oid =
        Ids.canonical_uuid
          [ "obs"
          ; entity_id
          ; source_id
          ; metric
          ; Ts.to_iso book.event
          ; Ts.to_iso book.known
          ; "1"
          ]
      in
      let _, prior =
        Duckdb.query
          (Catalog.db cat)
          "SELECT raw_hash, license_class FROM core.fact_observations WHERE obs_id = \
           CAST(? AS UUID)"
          [ Text oid ]
      in
      (match prior with
       | [| h; l |] :: _ ->
         if
           not
             (Duckdb.equal_value h (Text raw_hash)
              && Duckdb.equal_value l (Text license_class))
         then
           raise
             (Catalog.Rejected
                "Conflicting book evidence or legacy container citation; rebuild in a \
                 fresh catalog");
         false
       | _ ->
         ignore
           (Catalog.add_observation
              cat
              ~obs_id:oid
              ~entity_id
              ~source_id
              ~metric
              ~value_num
              ~unit_
              ~event_time:book.event
              ~known_at:book.known
              ~license_class
              ~raw_hash
              ()
            : string);
         true))
;;

let datetime_min =
  Ts.of_civil ~year:1 ~month:1 ~day:1 ~hour:0 ~minute:0 ~second:0 ~micro:0
;;

let ingest_books
      ~path
      ~payload
      ~records
      ?original
      ~cas
      cat
      ~default_coin
      ~known_lag_ms
      ~stride
      ~source_id
      ~license_class
      ()
  =
  if stride < 1 || known_lag_ms < 0
  then raise (Catalog.Rejected "Expected stride >= 1 and known_lag_ms >= 0");
  let valid = ref 0
  and skipped = ref 0
  and latest = ref datetime_min
  and sampled = Queue.create () in
  List.iteri records ~f:(fun i record ->
    match parse_book record ~default_coin ~known_lag_ms with
    | None -> incr skipped
    | Some book ->
      latest := Int.max !latest book.known;
      if !valid % stride = 0
      then Queue.enqueue sampled (i + 1, book, evidence record book ~known_lag_ms);
      incr valid);
  let sampled = Queue.to_list sampled in
  if List.is_empty sampled
  then
    raise
      (Catalog.Rejected
         (sprintf "No usable L2 books in %s (skipped=%d)" (Pyval.path_str path) !skipped));
  let record_artifact ~at r =
    Catalog.record_artifact cat ~source_id ~license_class ~ingested_at:at r
  in
  let cas_rec = Cas_client.put cas payload in
  record_artifact ~at:!latest cas_rec;
  let file_rec =
    match original with
    | None -> cas_rec
    | Some raw ->
      let r = Cas_client.put cas raw in
      record_artifact ~at:!latest r;
      r
  in
  let earliest =
    List.fold sampled ~init:String.Map.empty ~f:(fun acc (_, book, _) ->
      Map.update acc book.symbol ~f:(function
        | None -> book.known
        | Some t -> Int.min t book.known))
  in
  let receipts = Cas_client.put_many cas (List.map sampled ~f:(fun (_, _, e) -> e)) in
  let entities = String.Table.create () in
  let observations =
    List.zip_exn sampled receipts
    |> List.sum
         (module Int)
         ~f:(fun ((number, book, _), (r : Catalog.artifact)) ->
           record_artifact ~at:book.known r;
           ignore
             (Duckdb.query
                (Catalog.db cat)
                "INSERT OR IGNORE INTO core.book_lineage VALUES (?, ?, ?, ?, ?, ?)"
                [ Text source_id
                ; Text license_class
                ; Text file_rec.sha256
                ; Text cas_rec.sha256
                ; Int number
                ; Text r.sha256
                ]
              : string array * Duckdb.value array list);
           let entity_id =
             Hashtbl.find_or_add entities book.symbol ~default:(fun () ->
               Catalog.upsert_entity
                 cat
                 ~entity_type:"CRYPTO_ASSET"
                 ~canonical_name:book.symbol
                 ~external_ids:[ "symbol", book.symbol; "venue", "hyperliquid" ]
                 ~updated_at:(Map.find_exn earliest book.symbol)
                 ~source_id
                 ~license_class
                 ())
           in
           emit_tick_metrics
             cat
             ~entity_id
             ~source_id
             ~license_class
             ~raw_hash:r.sha256
             book)
  in
  ({ rows = List.length sampled; observations; skipped = !skipped } : result)
;;

let parquet_rows raw =
  let tmp = Stdlib.Filename.temp_file "mmcatalog" ".parquet" in
  Exn.protect
    ~finally:(fun () ->
      try Stdlib.Sys.remove tmp with
      | Sys_error _ -> ())
    ~f:(fun () ->
      Out_channel.write_all tmp ~data:raw;
      let db = Duckdb.open_ ":memory:" in
      Exn.protect
        ~finally:(fun () -> Duckdb.close db)
        ~f:(fun () ->
          let quoted = String.substr_replace_all tmp ~pattern:"'" ~with_:"''" in
          (* Rows in file order: DuckDB preserves insertion order by default. *)
          let _, rows =
            Duckdb.query
              db
              (sprintf "SELECT to_json(t)::VARCHAR FROM read_parquet('%s') AS t" quoted)
              []
          in
          List.map rows ~f:(function
            | [| Text json |] -> Yojson.Safe.from_string json
            | _ -> failwith "unexpected Parquet row")))
;;

let default_to fallback = function
  | Some c when not (String.is_empty c) -> c
  | _ -> fallback
;;

let ingest_archive_parquet
      ?coin
      ?(known_lag_ms = 0)
      ?(stride = 1)
      ?(source_id = "hyperliquid_l2_archive")
      ?(license_class = "PERSONAL_RESEARCH")
      ~cas
      cat
      path
  =
  let raw = In_channel.read_all path in
  let records = List.map (parquet_rows raw) ~f:(fun r -> Row r) in
  ingest_books
    ~path
    ~payload:raw
    ~records
    ~cas
    cat
    ~default_coin:(default_to (Pyval.parent_name path) coin)
    ~known_lag_ms
    ~stride
    ~source_id
    ~license_class
    ()
;;

(* [io.BytesIO(payload)] iteration: lines split after each newline, kept. *)
let lines_with_newlines s =
  let n = String.length s in
  let rec go start acc =
    if start >= n
    then List.rev acc
    else (
      match String.index_from s start '\n' with
      | Some i -> go (i + 1) (String.sub s ~pos:start ~len:(i - start + 1) :: acc)
      | None -> List.rev (String.drop_prefix s start :: acc))
  in
  go 0 []
;;

let ingest_ws_jsonl
      ?default_coin
      ?(known_lag_ms = 0)
      ?(stride = 1)
      ?(source_id = "hyperliquid_ws_l2")
      ?(license_class = "PERSONAL_RESEARCH")
      ~cas
      cat
      path
  =
  let raw = In_channel.read_all path in
  let zst = String.equal (Pyval.suffix path) ".zst" in
  let payload = if zst then Proc.unzstd raw else raw in
  ingest_books
    ~path
    ~payload
    ~records:(List.map (lines_with_newlines payload) ~f:(fun l -> Line l))
    ?original:(Option.some_if zst raw)
    ~cas
    cat
    ~default_coin:(default_to (Pyval.parent_name path) default_coin)
    ~known_lag_ms
    ~stride
    ~source_id
    ~license_class
    ()
;;

let is_file path =
  match Core_unix.stat path with
  | { st_kind = S_REG; _ } -> true
  | _ | (exception Core_unix.Unix_error _) -> false
;;

(* [sorted(p for p in root.rglob("*") if p.is_file())]: directory symlinks
   are not followed; paths sort by their parts. *)
let files_under root =
  let rec walk dir rel acc =
    let names =
      try Stdlib.Sys.readdir dir with
      | Sys_error _ -> [||]
    in
    Array.fold names ~init:acc ~f:(fun acc name ->
      let path = dir ^ "/" ^ name in
      let rel = rel @ [ name ] in
      let acc = if is_file path then (rel, path) :: acc else acc in
      match Core_unix.lstat path with
      | { st_kind = S_DIR; _ } -> walk path rel acc
      | _ | (exception Core_unix.Unix_error _) -> acc)
  in
  walk root [] []
  |> List.sort ~compare:(fun (a, _) (b, _) -> List.compare String.compare a b)
  |> List.map ~f:snd
;;

let grandparent_name path =
  match List.rev (String.split (Pyval.path_str path) ~on:'/') with
  | _ :: _ :: gp :: _ -> gp
  | _ -> ""
;;

let non_book_channels = [ "trades"; "events"; "allDexsAssetCtxs"; "listings" ]

let ingest_path ?coin ?(known_lag_ms = 0) ?(stride = 1) ~cas cat input =
  let root = Pyval.path_str input in
  let files = if is_file root then [ root ] else files_under root in
  let total =
    List.fold
      files
      ~init:{ files = 0; rows = 0; observations = 0; skipped = 0 }
      ~f:(fun acc file ->
        let name = List.last_exn (String.split file ~on:'/') in
        let res =
          if String.equal (Pyval.suffix file) ".parquet"
          then Some (ingest_archive_parquet ?coin ~known_lag_ms ~stride ~cas cat file)
          else if
            String.equal (Pyval.suffix file) ".jsonl"
            || String.is_suffix name ~suffix:".jsonl.zst"
          then
            if List.mem non_book_channels (grandparent_name file) ~equal:String.equal
            then None
            else
              Some
                (ingest_ws_jsonl ?default_coin:coin ~known_lag_ms ~stride ~cas cat file)
          else None
        in
        match res with
        | None -> acc
        | Some (r : result) ->
          { files = acc.files + 1
          ; rows = acc.rows + r.rows
          ; observations = acc.observations + r.observations
          ; skipped = acc.skipped + r.skipped
          })
  in
  if total.files = 0
  then raise (Catalog.Rejected (sprintf "No L2 input files in %s" root));
  total
;;

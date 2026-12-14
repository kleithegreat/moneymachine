(* Hyperliquid's requester-pays book archive: raw files and snapshots (ingest/archive.py,
   wiki/systems/archive.md). Snapshot tables are written and their metadata read through the DuckDB CLI. *)

let bucket = "hyperliquid-archive"
let dollars_per_gb = 0.09
let dollars_per_get = 0.0004 /. 1000.
let dollars_per_list = 0.005 /. 1000.
let download_workers = 16
let snapshot_bytes = 1_250_000_000
let hours_key = "source_hours"

(* The DuckDB executable: $MM_DUCKDB, else [duckdb] on PATH (the flake's app puts it there), so that the
   binary carries no DuckDB closure into an image that only records. *)
let duckdb () = Option.value (Sys.getenv_opt "MM_DUCKDB") ~default:"duckdb"

exception Refused of string

(* A day as (year, month, day); days are counted from 1970-01-01. *)
type date = int

let days_from_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let doy = (((153 * if m > 2 then m - 3 else m + 9) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

let civil_from_days z =
  let z = z + 719468 in
  let era = (if z >= 0 then z else z - 146096) / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let y = yoe + (era * 400) in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let d = doy - (((153 * mp) + 2) / 5) + 1 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  (if m <= 2 then y + 1 else y), m, d
;;

(* [YYYY-MM-DD], as [date.fromisoformat] reads it. *)
let date_of_iso s =
  match Scanf.sscanf s "%4d-%2d-%2d%!" (fun y m d -> y, m, d) with
  | y, m, d
    when m >= 1
         && m <= 12
         && d >= 1
         && d <= 31
         && civil_from_days (days_from_civil y m d) = (y, m, d) -> days_from_civil y m d
  | _ | (exception (Scanf.Scan_failure _ | End_of_file | Failure _)) ->
    invalid_arg ("not a date: " ^ s)
;;

let iso d =
  let y, m, d = civil_from_days d in
  Printf.sprintf "%04d-%02d-%02d" y m d
;;

let compact d =
  let y, m, d = civil_from_days d in
  Printf.sprintf "%04d%02d%02d" y m d
;;

let forward_window = days_from_civil 2026 11 1, days_from_civil 2027 1 31

(* Refuse a range of days [first, last) that touches the forward window (AGENTS.md). *)
let refuse_window first last =
  let start, stop = forward_window in
  if first < stop && last > start
  then
    raise
      (Refused
         (Printf.sprintf
            "range %s..%s touches the forward window [%s, %s)"
            (iso first)
            (iso last)
            (iso start)
            (iso stop)))
;;

let key day hour coin =
  Printf.sprintf "market_data/%s/%d/l2Book/%s.lz4" (compact day) hour coin
;;

let archive_dir root = Filename.concat root "hl-archive"

let raw_path root day hour coin =
  List.fold_left
    Filename.concat
    (archive_dir root)
    [ "raw"; compact day; string_of_int hour; coin ^ ".lz4" ]
;;

let snapshot_path root coin day =
  List.fold_left
    Filename.concat
    (archive_dir root)
    [ "snapshots"; coin; compact day ^ ".parquet" ]
;;

let mkdir_p = Datalayer.mkdir_p

let append path fields =
  mkdir_p (Filename.dirname path);
  Out_channel.with_open_gen
    [ Open_wronly; Open_append; Open_creat; Open_binary ]
    0o644
    path
    (fun oc -> output_string oc (String.concat "\t" fields ^ "\n"))
;;

type snapshot =
  { time : int
  ; mid : float
  ; bid_px : float array
  ; bid_sz : float array
  ; ask_px : float array
  ; ask_sz : float array
  }

(* Python's [float()] of a price or size: a number, or a decimal string. *)
let to_float = function
  | `Float f -> f
  | `Int i -> float_of_int i
  | `Intlit s -> float_of_string s
  | `String s -> float_of_string (String.trim s)
  | _ -> failwith "archive: a level's px or sz is not a number"
;;

let field k = function
  | `Assoc kv ->
    (match List.assoc_opt k kv with
     | Some v -> v
     | None -> failwith ("archive: no field " ^ k))
  | _ -> failwith ("archive: no object holding " ^ k)
;;

(* Sorted by time, stably, keeping the first of equal times. *)
let sort_unique snapshots =
  List.stable_sort (fun a b -> compare a.time b.time) snapshots
  |> List.fold_left
       (fun acc s ->
          match acc with
          | prev :: _ when prev.time = s.time -> acc
          | _ -> s :: acc)
       []
  |> List.rev
;;

(* Snapshots of one raw coin-hour file, sorted and deduplicated by time; a pure function of the bytes. *)
let parse path =
  let text = Lz4.decompress (In_channel.with_open_bin path In_channel.input_all) in
  String.split_on_char '\n' text
  |> List.filter_map (fun line ->
    let line =
      if String.ends_with ~suffix:"\r" line
      then String.sub line 0 (String.length line - 1)
      else line
    in
    if line = ""
    then None
    else (
      let book = Yojson.Safe.from_string line |> field "raw" |> field "data" in
      match field "levels" book with
      | `List [ `List []; _ ] | `List [ _; `List [] ] -> None
      | `List [ `List bids; `List asks ] ->
        let col k l = Array.of_list (List.map (fun x -> to_float (field k x)) l) in
        let bid_px = col "px" bids
        and ask_px = col "px" asks in
        let time =
          match field "time" book with
          | `Int t -> t
          | _ -> failwith "archive: a book time is not an integer"
        in
        Some
          { time
          ; mid = (bid_px.(0) +. ask_px.(0)) /. 2.
          ; bid_px
          ; bid_sz = col "sz" bids
          ; ask_px
          ; ask_sz = col "sz" asks
          }
      | _ -> failwith "archive: levels is not two lists"))
  |> sort_unique
;;

let rec waitpid_retrying pid =
  match Unix.waitpid [] pid with
  | _, status -> status
  | exception Unix.Unix_error (Unix.EINTR, _, _) -> waitpid_retrying pid
;;

(* DuckDB's stdout for [sql]; [Failure] if it exits otherwise than 0. Its output file is removed whatever
   happens. *)
let run_duckdb sql =
  let out = Filename.temp_file "duckdb" ".out" in
  Fun.protect
    ~finally:(fun () ->
      try Sys.remove out with
      | Sys_error _ -> ())
    (fun () ->
       let fd = Unix.openfile out [ Unix.O_WRONLY; Unix.O_TRUNC; Unix.O_CLOEXEC ] 0o600 in
       let code =
         Fun.protect
           ~finally:(fun () -> Unix.close fd)
           (fun () ->
              let exe = duckdb () in
              let pid =
                Unix.create_process
                  exe
                  [| exe; "-batch"; "-noheader"; "-list"; "-c"; sql |]
                  Unix.stdin
                  fd
                  Unix.stderr
              in
              match waitpid_retrying pid with
              | Unix.WEXITED c -> c
              | Unix.WSIGNALED _ | Unix.WSTOPPED _ -> -1)
       in
       if code <> 0 then failwith (Printf.sprintf "duckdb exited %d on: %s" code sql);
       In_channel.with_open_bin out In_channel.input_all)
;;

let sql_string s = "'" ^ String.concat "''" (String.split_on_char '\'' s) ^ "'"

let raw_hours root coin day =
  List.filter (fun h -> Sys.file_exists (raw_path root day h coin)) (List.init 24 Fun.id)
;;

(* The source hours recorded in a snapshot table, or None if the table does not exist. *)
let built_hours path =
  if not (Sys.file_exists path)
  then None
  else (
    let text =
      run_duckdb
        (Printf.sprintf
           "SELECT decode(value) FROM parquet_kv_metadata(%s) WHERE decode(key) = %s"
           (sql_string path)
           (sql_string hours_key))
    in
    let recorded =
      match String.trim text with
      | "" -> "[]"
      | s -> s
    in
    match Yojson.Safe.from_string recorded with
    | `List l ->
      Some
        (List.map
           (function
             | `Int h -> h
             | _ -> failwith "source_hours: not an integer")
           l)
    | _ -> failwith "source_hours: not a list")
;;

(* Doubles written with 17 significant digits read back to the same bits. *)
let json_float f =
  if Float.is_finite f
  then Printf.sprintf "%.17g" f
  else Printf.sprintf "\"%s\"" (Float.to_string f)
;;

let json_floats a = "[" ^ String.concat "," (Array.to_list (Array.map json_float a)) ^ "]"

(* Python's [json.dumps] of the hours: "[0, 1]". *)
let hours_json hours = "[" ^ String.concat ", " (List.map string_of_int hours) ^ "]"

let write_table path snapshots hours =
  mkdir_p (Filename.dirname path);
  let rows = Filename.temp_file "snapshots" ".ndjson" in
  Fun.protect
    ~finally:(fun () -> Sys.remove rows)
    (fun () ->
       Out_channel.with_open_bin rows (fun oc ->
         List.iter
           (fun s ->
              Printf.fprintf
                oc
                "{\"time\":%d,\"bid_px\":%s,\"bid_sz\":%s,\"ask_px\":%s,\"ask_sz\":%s,\"mid\":%s}\n"
                s.time
                (json_floats s.bid_px)
                (json_floats s.bid_sz)
                (json_floats s.ask_px)
                (json_floats s.ask_sz)
                (json_float s.mid))
           snapshots);
       let partial = Filename.remove_extension path ^ ".part" in
       let columns =
         "{time: 'BIGINT', bid_px: 'DOUBLE[]', bid_sz: 'DOUBLE[]', ask_px: 'DOUBLE[]', \
          ask_sz: 'DOUBLE[]', mid: 'DOUBLE'}"
       in
       ignore
         (run_duckdb
            (Printf.sprintf
               "COPY (SELECT time, bid_px, bid_sz, ask_px, ask_sz, mid FROM \
                read_json(%s, format = 'newline_delimited', columns = %s) ORDER BY time) \
                TO %s (FORMAT parquet, COMPRESSION zstd, KV_METADATA {%s: %s})"
               (sql_string rows)
               columns
               (sql_string partial)
               hours_key
               (sql_string (hours_json hours)))
          : string);
       Unix.rename partial path)
;;

let write_snapshot (root, coin, day, hours) =
  let snapshots =
    List.concat_map (fun h -> parse (raw_path root day h coin)) hours |> sort_unique
  in
  write_table (snapshot_path root coin day) snapshots hours
;;

let record_missing path key code =
  let known =
    if Sys.file_exists path
    then
      In_channel.with_open_bin path In_channel.input_all
      |> String.split_on_char '\n'
      |> List.filter (( <> ) "")
      |> List.map (fun l -> List.hd (String.split_on_char '\t' l))
    else []
  in
  if not (List.mem key known) then append path [ key; code ]
;;

let utc_stamp () =
  let t = Unix.gmtime (Unix.time ()) in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d+00:00"
    (t.tm_year + 1900)
    (t.tm_mon + 1)
    t.tm_mday
    t.tm_hour
    t.tm_min
    t.tm_sec
;;

(* Fetch one key into [path] atomically; the S3 error code on failure. *)
let download (client : S3.client) key path =
  match client.get_object ~key with
  | Error code -> Some code
  | Ok body ->
    mkdir_p (Filename.dirname path);
    let partial = Filename.remove_extension path ^ ".part" in
    Out_channel.with_open_bin partial (fun oc -> output_string oc body);
    Unix.rename partial path;
    None
;;

(* [f] over [items] on [n] threads (the downloads wait on the network), results in input order. *)
let map_threads n f items =
  let items = Array.of_list items in
  let results = Array.make (Array.length items) None in
  let next = Atomic.make 0 in
  let rec work () =
    let i = Atomic.fetch_and_add next 1 in
    if i < Array.length items
    then (
      results.(i)
      <- Some
           (try Ok (f items.(i)) with
            | e -> Error e);
      work ())
  in
  List.init (min n (Array.length items)) (fun _ -> Thread.create work ())
  |> List.iter Thread.join;
  Array.to_list results
  |> List.map (function
    | Some (Ok v) -> v
    | Some (Error e) -> raise e
    | None -> assert false)
;;

(* Fetch the raw coin-hours of days [start, stop) not yet on disk, then rebuild every snapshot whose source
   hours differ from the raw hours on disk. *)
let fetch
      ?(hours = List.init 24 Fun.id)
      ?(max_dollars = 1.0)
      ~start
      ~stop
      ~coins
      ~root
      (client : S3.client)
  =
  refuse_window start stop;
  (* A coin named twice would have two domains writing one table's .part file. *)
  let coins =
    List.fold_left (fun acc c -> if List.mem c acc then acc else acc @ [ c ]) [] coins
  in
  let days = List.init (max 0 (stop - start)) (fun i -> start + i) in
  let wanted =
    List.concat_map
      (fun d ->
         List.concat_map
           (fun h ->
              List.filter_map
                (fun c ->
                   if Sys.file_exists (raw_path root d h c) then None else Some (d, h, c))
                coins)
           hours)
      days
  in
  let wanted_keys = Hashtbl.create 64 in
  List.iter (fun (d, h, c) -> Hashtbl.replace wanted_keys (key d h c) ()) wanted;
  let listed = Hashtbl.create 64 in
  let list_calls = ref 0 in
  List.sort_uniq compare (List.map (fun (d, _, _) -> d) wanted)
  |> List.iter (fun day ->
    let rec pages token =
      let page =
        client.list_objects
          ~prefix:(Printf.sprintf "market_data/%s/" (compact day))
          ~token
      in
      incr list_calls;
      List.iter
        (fun (o : S3.obj) ->
           if Hashtbl.mem wanted_keys o.key then Hashtbl.replace listed o.key o.size)
        page.contents;
      if page.truncated
      then (
        match page.next_token with
        | Some t -> pages (Some t)
        | None -> failwith "S3 listing: truncated without a continuation token")
    in
    pages None);
  let missing_path = Filename.concat (archive_dir root) "missing.tsv" in
  Hashtbl.to_seq_keys wanted_keys
  |> List.of_seq
  |> List.filter (fun k -> not (Hashtbl.mem listed k))
  |> List.sort String.compare
  |> List.iter (fun k -> record_missing missing_path k "NotListed");
  let n_listed = Hashtbl.length listed in
  let size = Hashtbl.fold (fun _ s acc -> acc + s) listed 0 in
  let estimate =
    (float_of_int size /. 1e9 *. dollars_per_gb)
    +. (float_of_int n_listed *. dollars_per_get)
    +. (float_of_int !list_calls *. dollars_per_list)
  in
  Printf.printf
    "%d files, %d bytes, %d lists, estimated $%.4f (limit $%s)\n%!"
    n_listed
    size
    !list_calls
    estimate
    (Pyjson.repr_float max_dollars);
  let refused = estimate > max_dollars in
  append
    (Filename.concat (archive_dir root) "spend.tsv")
    ([ utc_stamp ()
     ; string_of_int n_listed
     ; string_of_int size
     ; Printf.sprintf "%.4f" estimate
     ]
     @ if refused then [ "refused" ] else []);
  if not refused
  then (
    let found = List.filter (fun (d, h, c) -> Hashtbl.mem listed (key d h c)) wanted in
    let codes =
      map_threads
        download_workers
        (fun (d, h, c) -> download client (key d h c) (raw_path root d h c))
        found
    in
    List.iter2
      (fun (d, h, c) code -> Option.iter (record_missing missing_path (key d h c)) code)
      found
      codes);
  let stale =
    List.concat_map
      (fun day ->
         List.filter_map
           (fun coin ->
              match raw_hours root coin day with
              | [] -> None
              | raw ->
                if built_hours (snapshot_path root coin day) <> Some raw
                then Some (root, coin, day, raw)
                else None)
           coins)
      days
  in
  if stale <> []
  then
    ignore
      (Compute.map_parallel (Compute.workers snapshot_bytes) write_snapshot stale
       : unit list)
;;

(* The archive-fetch command: requester-pays S3 with the AWS credentials of the environment or profile. *)
let main ?hours ?max_dollars ?(root = "data") start stop coins =
  let client = S3.client ~bucket (Sigv4.credentials_from_env ()) in
  fetch
    ?hours
    ?max_dollars
    ~start:(date_of_iso start)
    ~stop:(date_of_iso stop)
    ~coins
    ~root
    client
;;

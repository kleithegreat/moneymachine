(* ingest/tests/test_archive.py, against the OCaml Archive with a fake S3 client and synthetic .lz4 files;
   snapshot tables are read back through DuckDB. *)

open Support
module A = Ingest.Archive

let day = A.days_from_civil 2026 10 1
let base = day * 86_400_000
let hour_ms = 3_600_000
let py = Ingest.Pyjson.repr_float

let levels best step size =
  `List
    (List.init 20 (fun i ->
       `Assoc
         [ "px", `String (py (best +. (float_of_int i *. step)))
         ; "sz", `String (py (size +. float_of_int i))
         ; "n", `Int 1
         ]))
;;

let line coin ms bid ask : Yojson.Safe.t =
  `Assoc
    [ "time", `String "2026-10-01T00:00:00.000"
    ; "ver_num", `Int 1
    ; ( "raw"
      , `Assoc
          [ "channel", `String "l2Book"
          ; ( "data"
            , `Assoc
                [ "coin", `String coin
                ; "time", `Int ms
                ; "levels", `List [ levels bid (-0.5) 1.0; levels ask 0.5 2.0 ]
                ] )
          ] )
    ]
;;

let compress lines =
  Ingest.Lz4.compress (String.concat "\n" (List.map Yojson.Safe.to_string lines) ^ "\n")
;;

let book_file coin times = compress (List.map (fun t -> line coin t 100.0 101.0) times)

type fake =
  { client : Ingest.S3.client
  ; lists : string list ref
  ; gets : string list ref
  }

let fake ?(sizes = []) ?(failing = []) objects =
  let lists = ref []
  and gets = ref [] in
  let keys = List.sort_uniq compare (List.map fst objects @ List.map fst failing) in
  let client =
    { Ingest.S3.list_objects =
        (fun ~prefix ~token:_ ->
          lists := prefix :: !lists;
          { contents =
              List.filter_map
                (fun k ->
                   if String.starts_with ~prefix k
                   then (
                     let size =
                       match List.assoc_opt k sizes, List.assoc_opt k objects with
                       | Some s, _ -> s
                       | None, Some o -> String.length o
                       | None, None -> 1
                     in
                     Some { Ingest.S3.key = k; size })
                   else None)
                keys
          ; truncated = false
          ; next_token = None
          })
    ; get_object =
        (fun ~key ->
          gets := key :: !gets;
          match List.assoc_opt key failing, List.assoc_opt key objects with
          | Some code, _ -> Error code
          | None, Some o -> Ok o
          | None, None -> Error "NoSuchKey")
    }
  in
  { client; lists; gets }
;;

let calls f = List.length !(f.lists) + List.length !(f.gets)
let adir root = Filename.concat root "hl-archive"

let rows path =
  if Sys.file_exists path
  then
    read_file path
    |> String.split_on_char '\n'
    |> List.filter (( <> ) "")
    |> List.map (String.split_on_char '\t')
  else []
;;

let raw root h coin = A.raw_path root day h coin

let fetch ?hours ?max_dollars ?(days = 1) root f =
  A.fetch
    ?hours
    ?max_dollars
    ~start:day
    ~stop:(day + days)
    ~coins:[ "BTC" ]
    ~root
    f.client
;;

let quiet f =
  let saved = Unix.dup Unix.stdout in
  let path = Filename.temp_file "stdout" "" in
  let fd = Unix.openfile path [ Unix.O_WRONLY; Unix.O_TRUNC ] 0o600 in
  flush stdout;
  Unix.dup2 fd Unix.stdout;
  Unix.close fd;
  let r =
    Fun.protect
      ~finally:(fun () ->
        flush stdout;
        Unix.dup2 saved Unix.stdout;
        Unix.close saved)
      f
  in
  let out = read_file path in
  Sys.remove path;
  r, out
;;

let table_times path =
  let text =
    A.run_duckdb
      (Printf.sprintf
         "SELECT time FROM read_parquet(%s, file_row_number = true) ORDER BY \
          file_row_number"
         (A.sql_string path))
  in
  String.split_on_char '\n' text |> List.filter (( <> ) "") |> List.map int_of_string
;;

let date y m d = A.days_from_civil y m d

let () =
  List.iter
    (fun (start, stop) ->
       let root = tmp_dir () in
       let f = fake [] in
       let msg =
         match A.fetch ~start ~stop ~coins:[ "BTC" ] ~root f.client with
         | () -> ""
         | exception A.Refused m -> m
       in
       expect
         (Printf.sprintf "refused %s..%s, naming the window" (A.iso start) (A.iso stop))
         (contains msg "2026-11-01" && contains msg "2027-01-31");
       expect "before any call" (calls f = 0))
    [ date 2026 10 31, date 2026 11 2
    ; date 2026 12 15, date 2026 12 16
    ; date 2027 1 30, date 2027 2 5
    ; date 2026 10 1, date 2027 3 1
    ]
;;

let () =
  List.iter
    (fun (start, stop) ->
       let root = tmp_dir () in
       let f = fake [] in
       ignore
         (quiet (fun () ->
            A.fetch ~hours:[ 0 ] ~start ~stop ~coins:[ "BTC" ] ~root f.client)
          : unit * string);
       expect
         (Printf.sprintf "allowed %s..%s" (A.iso start) (A.iso stop))
         (!(f.lists) <> []))
    [ date 2026 10 30, date 2026 11 1; date 2027 1 31, date 2027 2 1 ]
;;

let () =
  let root = tmp_dir () in
  let keys =
    List.concat_map (fun h -> List.map (fun c -> A.key day h c) [ "BTC"; "ETH" ]) [ 0; 1 ]
  in
  let f =
    fake
      ~sizes:(List.map (fun k -> k, 1_000_000_000) keys)
      (List.map (fun k -> k, book_file "BTC" [ base ]) keys)
  in
  let (), out =
    quiet (fun () ->
      A.fetch
        ~hours:[ 0; 1 ]
        ~max_dollars:0.1
        ~start:day
        ~stop:(day + 1)
        ~coins:[ "BTC"; "ETH" ]
        ~root
        f.client)
  in
  expect "over the limit: no GET" (!(f.gets) = []);
  expect
    "over the limit: no raw file"
    (not (Sys.file_exists (Filename.concat (adir root) "raw")));
  (match rows (Filename.concat (adir root) "spend.tsv") with
   | [ r ] ->
     expect "over the limit: logged refused" (List.mem "refused" r);
     expect "over the limit: the bytes" (List.mem "4000000000" r)
   | _ -> expect "over the limit: one spend line" false);
  expect "over the limit: printed" (contains out "4000000000");
  expect
    "the printed line"
    (contains out "4 files, 4000000000 bytes, 1 lists, estimated $0.3600 (limit $0.1)")
;;

let () =
  let root = tmp_dir () in
  let keys = List.map (fun h -> A.key day h "BTC") [ 0; 1 ] in
  let objects = List.map (fun k -> k, book_file "BTC" [ base + 5 ]) keys in
  let f = fake objects in
  ignore (quiet (fun () -> fetch ~hours:[ 0; 1 ] root f) : unit * string);
  expect "within the limit: every GET" (List.sort compare !(f.gets) = keys);
  List.iter
    (fun h ->
       expect
         (Printf.sprintf "hour %d kept verbatim" h)
         (read_file (raw root h "BTC") = List.assoc (A.key day h "BTC") objects))
    [ 0; 1 ];
  (match rows (Filename.concat (adir root) "spend.tsv") with
   | [ r ] ->
     expect "within the limit: not refused" (not (List.mem "refused" r));
     expect "two files" (List.nth r 1 = "2");
     expect
       "their bytes"
       (List.nth r 2
        = string_of_int (List.fold_left (fun a (_, o) -> a + String.length o) 0 objects))
   | _ -> expect "within the limit: one spend line" false);
  let before = List.map (fun h -> read_file (raw root h "BTC")) [ 0; 1 ] in
  let second = fake (List.map (fun k -> k, book_file "BTC" [ base + 99 ]) keys) in
  ignore (quiet (fun () -> fetch ~hours:[ 0; 1 ] root second) : unit * string);
  expect "a second fetch makes no GET" (!(second.gets) = []);
  expect
    "raw files unchanged"
    (List.map (fun h -> read_file (raw root h "BTC")) [ 0; 1 ] = before);
  expect
    "two spend lines"
    (List.length (rows (Filename.concat (adir root) "spend.tsv")) = 2)
;;

let () =
  let dir = tmp_dir () in
  let path = Filename.concat dir "BTC.lz4" in
  write_file
    path
    (compress
       (List.map
          (fun t ->
             line
               "BTC"
               t
               (100.0 +. (float_of_int t /. 1000.))
               (101.0 +. (float_of_int t /. 1000.)))
          [ 3000; 1000; 2000; 2000 ]));
  let snaps = A.parse path in
  let first = List.hd snaps in
  let take n a = Array.to_list (Array.sub a 0 n) in
  expect
    "parse: sorted and deduplicated"
    (List.map (fun s -> s.A.time) snaps = [ 1000; 2000; 3000 ]);
  expect "parse: bids best first" (take 3 first.bid_px = [ 101.0; 100.5; 100.0 ]);
  expect "parse: asks best first" (take 3 first.ask_px = [ 102.0; 102.5; 103.0 ]);
  expect
    "parse: sizes"
    (take 2 first.bid_sz = [ 1.0; 2.0 ] && take 2 first.ask_sz = [ 2.0; 3.0 ]);
  expect
    "parse: 20 levels"
    (List.for_all
       (fun s -> Array.length s.A.bid_px = 20 && Array.length s.A.ask_px = 20)
       snaps);
  expect "parse: mid" (List.map (fun s -> s.A.mid) snaps = [ 101.5; 102.5; 103.5 ]);
  write_file path (Ingest.Lz4.compress "\n");
  expect "parse: an empty file" (A.parse path = []);
  let frame = book_file "BTC" [ 1; 2; 3 ] in
  let size = String.length (Ingest.Lz4.decompress frame) in
  expect
    "lz4: a frame at the size limit decodes"
    (String.length (Ingest.Lz4.decompress ~max:size frame) = size);
  raises "lz4: a frame past the size limit is refused" (fun () ->
    Ingest.Lz4.decompress ~max:(size - 1) frame);
  raises "lz4: empty input is a truncated frame" (fun () -> Ingest.Lz4.decompress "");
  write_file path (book_file "BTC" [ 7 ] ^ book_file "BTC" [ 8 ]);
  expect
    "parse: bytes after the first frame are ignored, as lz4.frame.decompress ignores them"
    (List.map (fun s -> s.A.time) (A.parse path) = [ 7 ]);
  write_file path (String.sub (book_file "BTC" [ 1 ]) 0 20);
  raises "parse: a truncated frame" (fun () -> A.parse path)
;;

let () =
  let root = tmp_dir () in
  let times =
    [ 0, [ base + 2000; base + 1000 ]; 1, [ base + hour_ms + 500; base + 1000 ] ]
  in
  let f = fake (List.map (fun (h, ts) -> A.key day h "BTC", book_file "BTC" ts) times) in
  ignore (quiet (fun () -> fetch ~hours:[ 0; 1 ] root f) : unit * string);
  let path = A.snapshot_path root "BTC" day in
  expect
    "a snapshot table, sorted and deduplicated"
    (table_times path = [ base + 1000; base + 2000; base + hour_ms + 500 ]);
  expect "its source hours" (A.built_hours path = Some [ 0; 1 ]);
  let schema =
    A.run_duckdb
      (Printf.sprintf
         "SELECT string_agg(column_name || ' ' || column_type, ', ') FROM (DESCRIBE \
          SELECT * FROM read_parquet(%s))"
         (A.sql_string path))
  in
  expect
    "the columns polars wrote"
    (String.trim schema
     = "time BIGINT, bid_px DOUBLE[], bid_sz DOUBLE[], ask_px DOUBLE[], ask_sz DOUBLE[], \
        mid DOUBLE");
  let meta =
    A.run_duckdb
      (Printf.sprintf
         "SELECT decode(value) FROM parquet_kv_metadata(%s) WHERE decode(key) = \
          'source_hours'"
         (A.sql_string path))
  in
  expect "the metadata as json.dumps writes it" (String.trim meta = "[0, 1]")
;;

let () =
  let root = tmp_dir () in
  let good = A.key day 1 "BTC"
  and gone = A.key day 0 "BTC" in
  let f =
    fake ~failing:[ gone, "NoSuchKey" ] [ good, book_file "BTC" [ base + hour_ms ] ]
  in
  ignore (quiet (fun () -> fetch ~hours:[ 0; 1 ] root f) : unit * string);
  expect "the present hour is kept" (Sys.file_exists (raw root 1 "BTC"));
  expect "the missing hour is not" (not (Sys.file_exists (raw root 0 "BTC")));
  expect
    "the missing key is recorded with its code"
    (rows (Filename.concat (adir root) "missing.tsv") = [ [ gone; "NoSuchKey" ] ]);
  expect "it was asked once" (List.length (List.filter (( = ) gone) !(f.gets)) = 1)
;;

let () =
  let root = tmp_dir () in
  let f = fake [ A.key day 1 "BTC", book_file "BTC" [ base + hour_ms ] ] in
  ignore (quiet (fun () -> fetch ~hours:[ 0; 1 ] root f) : unit * string);
  expect
    "a key absent from the listing is missing"
    (List.map List.hd (rows (Filename.concat (adir root) "missing.tsv"))
     = [ A.key day 0 "BTC" ]);
  expect "and the listed one is fetched" (Sys.file_exists (raw root 1 "BTC"))
;;

let () =
  let root = tmp_dir () in
  let files =
    [ A.key day 0 "BTC", book_file "BTC" [ base + 5 ]
    ; A.key day 1 "BTC", book_file "BTC" [ base + 3_600_005 ]
    ]
  in
  ignore (quiet (fun () -> fetch ~hours:[ 0; 1 ] root (fake files)) : unit * string);
  let path = A.snapshot_path root "BTC" day in
  let other = path ^ ".head" in
  ignore
    (A.run_duckdb
       (Printf.sprintf
          "COPY (SELECT * FROM read_parquet(%s) LIMIT 1) TO %s (FORMAT parquet)"
          (A.sql_string path)
          (A.sql_string other))
     : string);
  Unix.rename other path;
  expect "a table without its hours" (A.built_hours path = Some []);
  ignore (quiet (fun () -> fetch ~hours:[ 0; 1 ] root (fake files)) : unit * string);
  expect
    "is rebuilt from every raw hour on disk"
    (table_times path = [ base + 5; base + 3_600_005 ])
;;

let () =
  let root = tmp_dir () in
  for _ = 1 to 3 do
    ignore
      (quiet (fun () ->
         fetch ~hours:[ 0; 1 ] root (fake [ A.key day 0 "BTC", book_file "BTC" [ base ] ]))
       : unit * string)
  done;
  expect
    "a missing key is recorded once across runs"
    (List.map List.hd (rows (Filename.concat (adir root) "missing.tsv"))
     = [ A.key day 1 "BTC" ])
;;

let () =
  expect
    "dates"
    (A.iso (A.date_of_iso "2026-10-01") = "2026-10-01" && A.compact day = "20261001");
  raises "not a date" (fun () -> A.date_of_iso "2026-02-30");
  expect "an hour unpadded" (A.key day 7 "BTC" = "market_data/20261001/7/l2Book/BTC.lz4")
;;

(* Several coins and days in one run, a coin named twice: each table is written once, by the pool. *)
let () =
  let root = tmp_dir () in
  let coins = [ "BTC"; "ETH"; "BTC"; "@107" ] in
  let objects =
    List.concat_map
      (fun d ->
         List.concat_map
           (fun h ->
              List.map
                (fun c ->
                   ( A.key (day + d) h c
                   , book_file c [ base + (d * 86_400_000) + (h * hour_ms) + 7 ] ))
                [ "BTC"; "ETH"; "@107" ])
           [ 0; 5 ])
      [ 0; 1; 2 ]
  in
  let f = fake objects in
  ignore
    (quiet (fun () ->
       A.fetch ~hours:[ 0; 5 ] ~start:day ~stop:(day + 3) ~coins ~root f.client)
     : unit * string);
  expect "a coin named twice is fetched once" (List.length !(f.gets) = List.length objects);
  List.iter
    (fun d ->
       List.iter
         (fun c ->
            let path = A.snapshot_path root c (day + d) in
            let t0 = base + (d * 86_400_000) + 7 in
            expect
              (Printf.sprintf "table %s day %d" c d)
              (table_times path = [ t0; t0 + (5 * hour_ms) ]
               && A.built_hours path = Some [ 0; 5 ]))
         [ "BTC"; "ETH"; "@107" ])
    [ 0; 1; 2 ];
  expect
    "no .part file is left"
    (not
       (Array.exists
          (fun c ->
             Array.exists
               (fun f -> Filename.check_suffix f ".part")
               (Sys.readdir (Filename.concat (Filename.concat (adir root) "snapshots") c)))
          (Sys.readdir (Filename.concat (adir root) "snapshots"))))
;;

let () =
  expect
    "map_parallel on four domains keeps input order"
    (Ingest.Compute.map_parallel 4 (fun x -> x * x) (List.init 100 Fun.id)
     = List.init 100 (fun x -> x * x));
  raises "map_parallel re-raises a task's exception" (fun () ->
    Ingest.Compute.map_parallel
      4
      (fun x -> if x = 37 then failwith "x" else x)
      (List.init 100 Fun.id))
;;

let () = finish ()

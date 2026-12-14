(* Brief 3, Step 5a test 7: one-core wall time and peak RSS on synthetic
   markets. Not part of @runtest. The same source is linked against the engine
   before and after Step 5a (MM2_ENGINE_LIB) to measure both; the streaming
   scenario instead runs two given mm2 executables on one state file. Every
   input is synthetic; nothing reads the archive or a protected date.
   Results print as one JSON line per run; the report is in audit/context. *)
open Events_support
module S = Scale_support

external wait_rss : int -> int * int = "mm2_bench_wait_rss"

let names count =
  List.init count (fun i -> if i < List.length S.coins then List.nth S.coins i else "ZEC")
;;

let market ?(delta = 0) ~coins ~seconds ~stale () =
  let rules = List.map (fun name -> name, 2, 5, 4) (names coins) in
  S.market ~last:(at (seconds * 1000)) rules
  |> Str.replace_first
       (Str.regexp_string {|"stale":60000|})
       (Printf.sprintf {|"stale":%d|} stale)
  |> Str.replace_first
       (Str.regexp_string {|"delta":0|})
       (Printf.sprintf {|"delta":%d|} delta)
;;

let program ~tick probes =
  Printf.sprintf
    {|{"version":2,"tick":%d,"decide_every":1,"leverage":1,"sources":[{"name":"vol","unit":"1"}],"params":[],"let":[],"slots":[],"probes":[%s]}|}
    tick
    (String.concat
       ","
       (List.mapi (fun i e -> Printf.sprintf {|{"name":"p%d","is":%s}|} i e) probes))
;;

let window op ticks =
  Printf.sprintf {|{"op":"%s","ticks":%d,"args":[{"input":"vol"}]}|} op ticks
;;

let input name = Printf.sprintf {|{"input":"%s"}|} name

(* Events are written straight into A18's flat arrays: lists of records
   would cost more than the engine at these sizes. *)
type batch =
  { records : Buffer.t
  ; doubles : float Dynarray.t
  }

let fresh () = { records = Buffer.create (1 lsl 20); doubles = Dynarray.create () }

let event b ~kind ~coin ~source ~time ~known values =
  let r = Bytes.make 24 '\000' in
  Bytes.set_uint8 r 0 kind;
  if kind = 3
  then (
    Bytes.set_uint8 r 1 1;
    Bytes.set_uint8 r 2 1);
  Bytes.set_uint16_le r 4 coin;
  Bytes.set_uint16_le r 6 source;
  Bytes.set_int64_le r 8 (at time);
  Bytes.set_int64_le r 16 (at known);
  Buffer.add_bytes b.records r;
  List.iter (Dynarray.add_last b.doubles) values
;;

(* One level a side, on the coins' grid: one rounding from whole cents, so
   each price reads back as the decimal it names. *)
let quote b ~coin ~time ~known step =
  let cents = 10_000 + (((step * 7) + (coin * 13)) mod 50) in
  let price c = float_of_int c /. 100. in
  event b ~kind:3 ~coin ~source:0 ~time ~known [ price cents; 2.; price (cents + 1); 3. ]
;;

let observation b ~coin ~time value =
  event b ~kind:4 ~coin ~source:0 ~time ~known:time [ value ]
;;

let chunk b : M.chunk =
  { records = Buffer.to_bytes b.records
  ; integers = [||]
  ; doubles = Dynarray.to_array b.doubles
  }
;;

type totals =
  { mutable engine : float
  ; mutable report : Digestif.SHA256.ctx
  ; mutable trace : Digestif.SHA256.ctx
  ; mutable report_bytes : int
  ; mutable trace_bytes : int
  }

let timed totals f =
  let started = Unix.gettimeofday () in
  let value = f () in
  totals.engine <- totals.engine +. (Unix.gettimeofday () -. started);
  value
;;

let consume totals (rows : M.rows) =
  totals.report <- Digestif.SHA256.feed_string totals.report rows.report;
  totals.trace <- Digestif.SHA256.feed_string totals.trace rows.trace;
  totals.report_bytes <- totals.report_bytes + String.length rows.report;
  totals.trace_bytes <- totals.trace_bytes + String.length rows.trace
;;

let print_result fields =
  print_endline (Yojson.Basic.to_string (`Assoc fields));
  flush stdout
;;

(* [fill i b] writes batch [i]'s events; batches run in time order. *)
let run ~name ~program ~market ~batches ~fill extra =
  S.check_one_core ();
  let started = Unix.gettimeofday () in
  let totals =
    { engine = 0.
    ; report = Digestif.SHA256.empty
    ; trace = Digestif.SHA256.empty
    ; report_bytes = 0
    ; trace_bytes = 0
    }
  in
  let state = ref (timed totals (fun () -> get (M.start program market))) in
  for i = 0 to batches - 1 do
    let b = fresh () in
    fill i b;
    let next, rows = timed totals (fun () -> M.feed !state (chunk b)) in
    state := next;
    consume totals rows
  done;
  let rows, summary = timed totals (fun () -> M.finish !state) in
  consume totals rows;
  let ok = field "ok" (json summary) = `Bool true in
  let peak = S.peak_rss () in
  print_result
    ([ "scenario", `String name
     ; "ok", `Bool ok
     ; "engine_seconds", `Float totals.engine
     ; "total_seconds", `Float (Unix.gettimeofday () -. started)
     ; "peak_rss_bytes", `Int (Int64.to_int peak)
     ; "report_bytes", `Int totals.report_bytes
     ; "trace_bytes", `Int totals.trace_bytes
     ; "report_sha256", `String Digestif.SHA256.(to_hex (get totals.report))
     ; "trace_sha256", `String Digestif.SHA256.(to_hex (get totals.trace))
     ]
     @ extra);
  if not ok then failwith summary;
  peak
;;

(* 16 coins, one tick a second, a vol reading per coin per second, quotes
   every 30 s; mean/std/min_over/lag over [width] ticks. *)
let windows ticks width =
  let coins = 16
  and per = 1000 in
  ignore
    (run
       ~name:"windows"
       ~program:
         (program
            ~tick:1
            [ window "mean" width
            ; window "std" width
            ; window "min_over" width
            ; window "lag" width
            ])
       ~market:(market ~coins ~seconds:ticks ~stale:60_000 ())
       ~batches:((ticks + per - 1) / per)
       ~fill:(fun i b ->
         for t = i * per to min ticks ((i + 1) * per) - 1 do
           for coin = 0 to coins - 1 do
             if t mod 30 = 0 then quote b ~coin ~time:(t * 1000) ~known:(t * 1000) t;
             observation
               b
               ~coin
               ~time:(t * 1000)
               (float_of_int (((t * 7919) + (coin * 104729)) mod 1000) /. 7.)
           done
         done)
       [ "coins", `Int coins; "ticks", `Int ticks; "window", `Int width ]
     : int64)
;;

(* One window of maxWindowTicks over 17 coins, filled and then held for
   [extra] ticks: vol is a state source, so one reading per coin defines it. *)
let max_window extra =
  let coins = 17
  and width = 1_048_576
  and per = 3600 in
  let ticks = width + extra in
  let peak =
    run
      ~name:"max_window"
      ~program:(program ~tick:1 [ window "std" width ])
      ~market:(market ~coins ~seconds:ticks ~stale:60_000 ())
      ~batches:((ticks + per - 1) / per)
      ~fill:(fun i b ->
        for t = i * per to min ticks ((i + 1) * per) - 1 do
          for coin = 0 to coins - 1 do
            if t mod 30 = 0 then quote b ~coin ~time:(t * 1000) ~known:(t * 1000) t;
            if t mod 60 = 0
            then observation b ~coin ~time:(t * 1000) (float_of_int ((t / 60) + coin))
          done
        done)
      [ "coins", `Int coins; "ticks", `Int ticks; "window", `Int width ]
  in
  check "max window peak RSS under 600 MB" (peak < 600_000_000L)
;;

(* 16 coins, 50 quotes a coin a tick, ten probes reading exact inputs. *)
let marks ticks =
  let coins = 16
  and per = 100 in
  run
    ~name:"marks"
    ~program:
      (program
         ~tick:1
         (List.map
            input
            [ "bid"
            ; "ask"
            ; "mid"
            ; "high"
            ; "low"
            ; "bid_size"
            ; "ask_size"
            ; "traded"
            ; "pos"
            ]
          @ [ {|{"op":"sub","args":[{"input":"ask"},{"input":"bid"}]}|} ]))
    ~market:(market ~coins ~seconds:ticks ~stale:60_000 ())
    ~batches:((ticks + per - 1) / per)
    ~fill:(fun i b ->
      for t = i * per to min ticks ((i + 1) * per) - 1 do
        for j = 0 to 49 do
          let time = (t * 1000) + (j * 20) in
          for coin = 0 to coins - 1 do
            quote b ~coin ~time ~known:time ((t * 50) + j)
          done
        done
      done)
    [ "coins", `Int coins; "ticks", `Int ticks; "quotes_per_coin_tick", `Int 50 ]
  |> ignore
;;

(* 16 coins, a quote every 40 ms round-robin, each known 120 s after its
   time, ticks of 60 s: about 3,000 events wait in the view's queue. *)
let pending quotes =
  let coins = 16
  and per = 10_000
  and delay = 120_000 in
  let seconds = (quotes * 40 / 1000) + 240 in
  run
    ~name:"pending"
    ~program:(program ~tick:60 [ input "bid" ])
    ~market:(market ~delta:delay ~coins ~seconds ~stale:60_000 ())
    ~batches:((quotes + per - 1) / per)
    ~fill:(fun i b ->
      for q = i * per to min quotes ((i + 1) * per) - 1 do
        let time = q * 40 in
        quote b ~coin:(q mod coins) ~time ~known:(time + delay) q
      done)
    [ "coins", `Int coins; "quotes", `Int quotes; "tick_seconds", `Int 60 ]
  |> ignore
;;

(* A state file of [chunks] chunks of 120 s each (16 coins quoting every
   second, one probe), written in mm2's own section format. *)
let write_state path chunks =
  let coins = 16
  and per = 120 in
  let text = program ~tick:1 [ input "bid" ]
  and header = market ~coins ~seconds:(chunks * per) ~stale:60_000 () in
  let out = S.exclusive_output path in
  Fun.protect
    ~finally:(fun () -> close_out out)
    (fun () ->
       List.iter
         (fun s -> Printf.fprintf out "%d\n%s\n" (String.length s) s)
         [ text; header ];
       for i = 0 to chunks - 1 do
         let b = fresh () in
         for t = i * per to ((i + 1) * per) - 1 do
           for coin = 0 to coins - 1 do
             quote b ~coin ~time:(t * 1000) ~known:(t * 1000) t
           done
         done;
         let s = chunk_json (chunk b) in
         Printf.fprintf out "%d\n%s\n" (String.length s) s
       done)
;;

let sha256_file path =
  In_channel.with_open_bin path (fun input ->
    let rec loop ctx =
      match In_channel.input_line input with
      | None -> ctx
      | Some line -> loop (Digestif.SHA256.feed_string ctx (line ^ "\n"))
    in
    Digestif.SHA256.(to_hex (get (loop empty))))
;;

(* Each executable runs [mm2 finish] on the same state in its own directory;
   the outputs must agree byte for byte. *)
let finish directory chunks executables =
  S.check_one_core ();
  let state = Filename.concat directory "state" in
  write_state state chunks;
  let state_bytes = (Unix.stat state).st_size in
  let digests =
    List.mapi
      (fun i executable ->
         let out = Filename.concat directory (Printf.sprintf "out%d" i) in
         Unix.mkdir out 0o700;
         let summary = Filename.concat out "summary.json" in
         let stdout = Unix.openfile summary [ O_WRONLY; O_CREAT; O_EXCL ] 0o600 in
         let started = Unix.gettimeofday () in
         let pid =
           Unix.create_process
             executable
             [| executable; "finish"; state; out |]
             Unix.stdin
             stdout
             Unix.stderr
         in
         let code, rss_kib = wait_rss pid in
         let seconds = Unix.gettimeofday () -. started in
         Unix.close stdout;
         let report = Filename.concat out "report.tsv"
         and trace = Filename.concat out "trace.tsv" in
         let digest = sha256_file report, sha256_file trace in
         print_result
           [ "scenario", `String "finish"
           ; "executable", `String executable
           ; "exit", `Int code
           ; "seconds", `Float seconds
           ; "peak_rss_bytes", `Int (rss_kib * 1024)
           ; "chunks", `Int chunks
           ; "state_bytes", `Int state_bytes
           ; "report_bytes", `Int (Unix.stat report).st_size
           ; "trace_bytes", `Int (Unix.stat trace).st_size
           ; "report_sha256", `String (fst digest)
           ; "trace_sha256", `String (snd digest)
           ];
         check "mm2 finish completed" (code = 0);
         digest)
      executables
  in
  check
    "every mm2 finish wrote the same report and trace"
    (List.for_all (( = ) (List.hd digests)) digests)
;;

let () =
  let usage () =
    prerr_endline
      "usage: step5a_bench windows [TICKS [WIDTH]] | max-window [EXTRA] | marks [TICKS] \
       | pending [QUOTES] | finish DIR CHUNKS MM2..."
  in
  let number text = int_of_string text in
  S.pin_one_core ();
  match List.tl (Array.to_list Sys.argv) with
  | [ "windows" ] -> windows 100_000 10_080
  | [ "windows"; t ] -> windows (number t) 10_080
  | [ "windows"; t; w ] -> windows (number t) (number w)
  | [ "max-window" ] -> max_window 1000
  | [ "max-window"; e ] -> max_window (number e)
  | [ "marks" ] -> marks 50_000
  | [ "marks"; t ] -> marks (number t)
  | [ "pending" ] -> pending 500_000
  | [ "pending"; q ] -> pending (number q)
  | "finish" :: directory :: chunks :: (_ :: _ as executables) ->
    finish directory (number chunks) executables
  | _ ->
    usage ();
    exit 2
;;

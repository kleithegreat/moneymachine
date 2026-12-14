(* feed-health: offline poll-quality report over datalayer poll logs. ingest/datalayer.py appends
   {"feed","url","sent","recv","status","sha256","bytes"} per GET, with status null on a transport
   failure (timeouts included) and "<feed>/index" rows for feeds that declare discover. Only feed,
   sent, recv, status and bytes are read from each stdin row: never url, sha256, bodies, stored
   files or .keys.env. Only feed names from the expected configuration are printed.
     feed-health --config venue/sources/datalayer.json --from MS --to MS < polls.jsonl
     feed-health --test *)

let cutoff =
  1_793_491_200_000 (* 2026-11-01T00:00:00Z: the protected forward window starts here *)
;;

let max_line = 65_536
let max_rows = 1_000_000
let max_config = 1_048_576

exception Usage of string

let fail fmt = Printf.ksprintf (fun s -> raise (Usage s)) fmt

let check_range from to_ =
  if from < 0 || to_ <= from || to_ > cutoff
  then
    fail "range [%d, %d) must satisfy 0 <= from < to <= %d (2026-11-01Z)" from to_ cutoff
;;

let safe_name ~slash s =
  let ok = function
    | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '.' | '_' | '-' -> true
    | '/' -> slash
    | _ -> false
  in
  String.length s > 0 && String.length s <= 64 && String.for_all ok s
;;

type feed =
  { name : string
  ; period : int
  ; discover : bool
  }

let feed_of_json j =
  let field k =
    match j with
    | `Assoc kv -> List.assoc_opt k kv
    | _ -> fail "config feed is not an object"
  in
  let name =
    match field "name" with
    | Some (`String s) when safe_name ~slash:false s -> s
    | _ -> fail "config feed name missing or not [A-Za-z0-9._-]{1,64}"
  in
  let hours =
    match field "every_h" with
    | Some (`Int i) -> float_of_int i
    | Some (`Float x) -> x
    | _ -> fail "%s: every_h missing or not a number" name
  in
  if not (hours >= 1. /. 60. && hours <= 8760.)
  then fail "%s: every_h outside [1/60, 8760]" name;
  let period = Float.to_int (Float.round (hours *. 3_600_000.)) in
  { name; period; discover = Option.is_some (field "discover") }
;;

(* Reads only each feed's name, every_h and whether it declares discover; urls and auth are ignored. *)
let feeds_of_text text =
  let feeds =
    match Yojson.Safe.from_string text with
    | `Assoc kv ->
      (match List.assoc_opt "feeds" kv with
       | Some (`List fs) -> List.map feed_of_json fs
       | _ -> fail "config has no feeds list")
    | _ -> fail "config is not an object"
    | exception Yojson.Json_error _ -> fail "config is not valid JSON"
  in
  let feeds = List.sort (fun a b -> String.compare a.name b.name) feeds in
  let rec dup = function
    | a :: (b :: _ as r) -> a.name = b.name || dup r
    | _ -> false
  in
  if feeds = [] || dup feeds then fail "config feeds empty or names duplicated";
  feeds
;;

let load_config path =
  In_channel.with_open_bin path (fun ic ->
    if In_channel.length ic > Int64.of_int max_config
    then fail "config exceeds %d bytes" max_config;
    feeds_of_text (In_channel.input_all ic))
;;

type stats =
  { mutable rows : int
  ; mutable http_errors : int
  ; mutable transport : int
  ; mutable bad_clock : int
  ; mutable dups : int
  ; mutable index_rows : int
  ; mutable empty_200 : int
  ; mutable sched :
      int list (* sent of schedule rows: index rows for discover feeds, as last_polls *)
  ; mutable received :
      int list (* non-index non-empty 200s, not proof of schema validity *)
  ; mutable lat : int list
  ; seen : (bool * int * int * int option * int option, unit) Hashtbl.t
  }

type totals =
  { mutable lines : int
  ; mutable malformed : int
  ; mutable oversized : int
  ; mutable clock : int
  ; mutable out_of_range : int
  ; mutable unknown : int
  }

let add_row tbl from to_ t f code bytes sent recv =
  let base, index =
    if String.ends_with ~suffix:"/index" f
    then String.sub f 0 (String.length f - 6), true
    else f, false
  in
  let known =
    match Hashtbl.find_opt tbl base with
    | Some (fd, _) as k when fd.discover || not index -> k
    | _ -> None
  in
  match sent, recv with
  | Some (`Int s), Some (`Int r) when 0 <= s && s <= r ->
    if s < from || r >= to_
    then t.out_of_range <- t.out_of_range + 1
    else (
      match known with
      | None -> t.unknown <- t.unknown + 1
      | Some (fd, st) ->
        let key = index, s, r, code, bytes in
        if Hashtbl.mem st.seen key
        then st.dups <- st.dups + 1
        else (
          Hashtbl.add st.seen key ();
          st.rows <- st.rows + 1;
          if index then st.index_rows <- st.index_rows + 1;
          if index = fd.discover then st.sched <- s :: st.sched;
          if (not index) && code = Some 200
          then
            if bytes = Some 0
            then st.empty_200 <- st.empty_200 + 1
            else st.received <- r :: st.received;
          st.lat <- (r - s) :: st.lat;
          match code with
          | None -> st.transport <- st.transport + 1
          | Some c -> if c < 200 || c > 299 then st.http_errors <- st.http_errors + 1))
  | _ ->
    t.clock <- t.clock + 1;
    Option.iter (fun (_, st) -> st.bad_clock <- st.bad_clock + 1) known
;;

let ingest tbl from to_ t line =
  t.lines <- t.lines + 1;
  if t.lines > max_rows then fail "input exceeds %d lines" max_rows;
  match line with
  | `Over -> t.oversized <- t.oversized + 1
  | `Line s when String.trim s = "" -> ()
  | `Line s ->
    (match Yojson.Safe.from_string s with
     | `Assoc kv ->
       let get k = List.assoc_opt k kv in
       let code =
         match get "status" with
         | Some `Null -> Some None
         | Some (`Int c) -> Some (Some c)
         | _ -> None
       in
       let bytes =
         match get "bytes" with
         | None -> Some None
         | Some (`Int b) when b >= 0 -> Some (Some b)
         | _ -> None
       in
       (match get "feed", code, bytes with
        | Some (`String f), Some code, Some bytes ->
          add_row tbl from to_ t f code bytes (get "sent") (get "recv")
        | _ -> t.malformed <- t.malformed + 1)
     | _ -> t.malformed <- t.malformed + 1
     | exception Yojson.Json_error _ -> t.malformed <- t.malformed + 1)
;;

let feed_json from to_ fd st =
  let int x = `Int x in
  let times = List.sort_uniq compare st.sched in
  let slots = (to_ - from + fd.period - 1) / fd.period in
  let coverage dates =
    let covered =
      List.length
        (List.sort_uniq compare (List.map (fun x -> (x - from) / fd.period) dates))
    in
    `Assoc
      [ "covered_slots", int covered
      ; "slots", int slots
      ; "bp", int (covered * 10_000 / slots)
      ]
  in
  let rec steps acc = function
    | a :: (b :: _ as r) -> steps ((b - a) :: acc) r
    | _ -> acc
  in
  let gaps =
    steps [] ((from :: times) @ [ to_ ])
    (* reversed: head is to_ - last poll *)
  in
  let lat = Array.of_list st.lat in
  Array.sort compare lat;
  let n = Array.length lat in
  let rank p = if n = 0 then `Null else int lat.(max 0 ((((p * n) + 99) / 100) - 1)) in
  ( fd.name
  , `Assoc
      [ "period_ms", int fd.period
      ; "missing", `Bool (st.rows = 0)
      ; "rows", int st.rows
      ; "index_rows", int st.index_rows
      ; "empty_200_rows", int st.empty_200
      ; "http_errors", int st.http_errors
      ; "transport_failures", int st.transport
      ; "malformed_clock", int st.bad_clock
      ; "duplicates", int st.dups
      ; "attempt_coverage", coverage times
      ; "payload_200_coverage", coverage st.received
      ; ( "last_payload_200_ms"
        , match st.received with
          | [] -> `Null
          | t :: ts -> int (List.fold_left max t ts) )
      ; ( "last_poll_ms"
        , match List.rev times with
          | x :: _ -> int x
          | [] -> `Null )
      ; "staleness_at_end_ms", int (List.hd gaps)
      ; "leading_gap_ms", int (List.hd (List.rev gaps))
      ; "max_gap_ms", int (List.fold_left max 0 gaps)
      ; "gaps", int (List.length (List.filter (fun g -> g > fd.period * 3 / 2) gaps))
      ; ( "latency_ms"
        , `Assoc
            [ "n", int n; "min", rank 0; "p50", rank 50; "p95", rank 95; "max", rank 100 ]
        )
      ] )
;;

(* The range is checked before [next] is first called. *)
let report feeds from to_ next =
  check_range from to_;
  let tbl = Hashtbl.create 32 in
  let fresh () =
    { rows = 0
    ; http_errors = 0
    ; transport = 0
    ; bad_clock = 0
    ; dups = 0
    ; index_rows = 0
    ; empty_200 = 0
    ; sched = []
    ; received = []
    ; lat = []
    ; seen = Hashtbl.create 64
    }
  in
  List.iter (fun fd -> Hashtbl.replace tbl fd.name (fd, fresh ())) feeds;
  let t =
    { lines = 0; malformed = 0; oversized = 0; clock = 0; out_of_range = 0; unknown = 0 }
  in
  let rec loop () =
    match next () with
    | `Eof -> ()
    | (`Over | `Line _) as l ->
      ingest tbl from to_ t l;
      loop ()
  in
  loop ();
  `Assoc
    [ "schema", `String "feed-health/1"
    ; "range", `Assoc [ "from_ms", `Int from; "to_ms", `Int to_ ]
    ; ( "input"
      , `Assoc
          [ "lines", `Int t.lines
          ; "malformed", `Int t.malformed
          ; "oversized", `Int t.oversized
          ; "malformed_clock", `Int t.clock
          ; "out_of_range", `Int t.out_of_range
          ] )
    ; ( "feeds"
      , `Assoc
          (List.map
             (fun fd -> feed_json from to_ fd (snd (Hashtbl.find tbl fd.name)))
             feeds) )
    ; "unknown_feed_rows", `Int t.unknown
    ]
;;

(* Lines of at most [max_line] bytes; a longer line is consumed and reported as [`Over]. *)
let reader next_char =
  let b = Buffer.create 256 in
  fun () ->
    Buffer.clear b;
    let rec go over =
      match next_char () with
      | None when Buffer.length b = 0 && not over -> `Eof
      | None | Some '\n' -> if over then `Over else `Line (Buffer.contents b)
      | Some c ->
        if Buffer.length b >= max_line
        then go true
        else (
          Buffer.add_char b c;
          go over)
    in
    go false
;;

let tests () =
  let fails = ref 0 in
  let check what ok =
    if not ok
    then (
      incr fails;
      prerr_endline ("FAIL " ^ what))
  in
  let raises f =
    match f () with
    | _ -> false
    | exception Usage _ -> true
  in
  let contains s sub =
    let n = String.length sub in
    let rec go i = i + n <= String.length s && (String.sub s i n = sub || go (i + 1)) in
    go 0
  in
  let h = 3_600_000
  and from = 36_000_000_000 in
  let to_ = from + (10 * h) in
  check "range at cutoff" (not (raises (fun () -> check_range 0 cutoff)));
  check "range past cutoff" (raises (fun () -> check_range 0 (cutoff + 1)));
  check "range empty" (raises (fun () -> check_range from from));
  check "range negative" (raises (fun () -> check_range (-1) 5));
  check
    "range before input"
    (raises (fun () -> report [] (cutoff - 1) (cutoff + 1) (fun () -> failwith "read")));
  check
    "config period"
    (raises (fun () -> feeds_of_text {|{"feeds":[{"name":"a","every_h":0}]}|}));
  check
    "config nan"
    (raises (fun () -> feeds_of_text {|{"feeds":[{"name":"a","every_h":NaN}]}|}));
  check
    "config dup"
    (raises (fun () ->
       feeds_of_text {|{"feeds":[{"name":"a","every_h":1},{"name":"a","every_h":2}]}|}));
  check
    "config name"
    (raises (fun () -> feeds_of_text {|{"feeds":[{"name":"a b","every_h":1}]}|}));
  check "config json" (raises (fun () -> feeds_of_text "{"));
  let feeds =
    feeds_of_text
      {|{"feeds":[{"name":"m","every_h":6,"url":"https://x.example/m"},
        {"name":"a","every_h":1,"url":"https://x.example/a","auth":{"param":"key","env":"SECRET_ENV"}},
        {"name":"g","every_h":0.25,"discover":{"url":"https://x.example/i","pattern":"(x)","template":"{}"}}]}|}
  in
  let row ?(status = "200") ?(extra = "") f s r =
    Printf.sprintf
      {|{"feed":%S,"url":"https://x.example/q?key=SECRET1","sent":%d,"recv":%d,"status":%s,"sha256":"SECRETHASH","bytes":3%s}|}
      f
      s
      r
      status
      extra
  in
  let at k = from + (k * h) + 5_000 in
  let lines =
    List.concat
      [ List.map (fun k -> row "a" (at k) (at k + 250)) [ 0; 1; 2; 3; 6; 7; 8; 9 ]
      ; [ row "a" (at 0) (at 0 + 250)
        ; row ~status:"503" "a" (at 1 + 60_000) (at 1 + 61_000)
        ; row ~status:"null" "a" (at 2 + 60_000) (at 2 + 180_000)
        ; row "a" (at 3 + 9) (at 3)
        ; {|{"feed":"a","sent":1.5,"recv":2,"status":200}|}
        ; row "a" (to_ - 10) (to_ + 5)
        ; row "a" (from - 1) (from + 1)
        ; row ~extra:{|,"body":"SECRETBODY"|} "zz" (at 1) (at 1)
        ; row "zz" (at 2) (at 2)
        ; row "evil token=SECRET2" (at 1) (at 1)
        ; row "a/index" (at 1) (at 1)
        ; row "g" (at 0 + 1000) (at 0 + 2000)
        ; "not json SECRET3"
        ; "[1]"
        ; {|{"feed":1}|}
        ; row ~status:{|"200"|} "a" (at 4) (at 4)
        ; String.make (max_line + 10) 'S'
        ; ""
        ]
      ; List.map
          (fun k -> row "g/index" (from + (k * h / 4)) (from + (k * h / 4) + 100))
          [ 0; 1; 2; 3 ]
      ]
  in
  let chars s =
    let i = ref 0 in
    fun () ->
      if !i >= String.length s
      then None
      else (
        incr i;
        Some s.[!i - 1])
  in
  let run ls =
    Yojson.Safe.to_string (report feeds from to_ (reader (chars (String.concat "\n" ls))))
  in
  let out = run lines in
  let j = Yojson.Safe.from_string out in
  let rec get j = function
    | [] -> j
    | k :: ks -> get (Yojson.Safe.Util.member k j) ks
  in
  let is path v = check (String.concat "." path) (get j path = v) in
  check "deterministic" (run (List.rev lines) = out);
  List.iter
    (fun s -> check ("leak " ^ s) (not (contains out s)))
    [ "SECRET"; "https"; "token"; "example"; "SSS" ];
  List.iter
    (fun (k, v) -> is [ "input"; k ] (`Int v))
    [ "malformed", 4; "oversized", 1; "malformed_clock", 2; "out_of_range", 2 ];
  List.iter
    (fun (k, v) -> is [ "feeds"; "a"; k ] (`Int v))
    [ "rows", 10
    ; "duplicates", 1
    ; "http_errors", 1
    ; "transport_failures", 1
    ; "malformed_clock", 2
    ; "gaps", 1
    ; "max_gap_ms", 3 * h
    ; "leading_gap_ms", 5_000
    ; "staleness_at_end_ms", h - 5_000
    ; "last_poll_ms", at 9
    ];
  is [ "feeds"; "a"; "attempt_coverage"; "bp" ] (`Int 8_000);
  List.iter
    (fun (k, v) -> is [ "feeds"; "a"; "latency_ms"; k ] (`Int v))
    [ "n", 10; "min", 250; "p50", 250; "p95", 120_000; "max", 120_000 ];
  is [ "feeds"; "g"; "rows" ] (`Int 5);
  is [ "feeds"; "g"; "index_rows" ] (`Int 4);
  is [ "feeds"; "g"; "attempt_coverage"; "covered_slots" ] (`Int 4);
  is [ "feeds"; "g"; "attempt_coverage"; "slots" ] (`Int 40);
  is [ "feeds"; "g"; "payload_200_coverage"; "covered_slots" ] (`Int 1);
  is [ "feeds"; "g"; "last_payload_200_ms" ] (`Int (at 0 + 2000));
  is [ "feeds"; "g"; "staleness_at_end_ms" ] (`Int (to_ - from - (3 * h / 4)));
  is [ "feeds"; "m"; "missing" ] (`Bool true);
  is [ "feeds"; "m"; "attempt_coverage"; "slots" ] (`Int 2);
  is [ "feeds"; "m"; "last_payload_200_ms" ] `Null;
  is [ "feeds"; "m"; "leading_gap_ms" ] (`Int (10 * h));
  is [ "feeds"; "m"; "gaps" ] (`Int 1);
  is [ "feeds"; "m"; "last_poll_ms" ] `Null;
  is [ "feeds"; "m"; "latency_ms"; "p50" ] `Null;
  is [ "unknown_feed_rows" ] (`Int 4);
  if !fails > 0
  then (
    Printf.eprintf "feed-health: %d check(s) failed\n" !fails;
    exit 1);
  print_endline "feed-health: tests passed"
;;

let main () =
  let config = ref ""
  and from = ref ""
  and to_ = ref ""
  and test = ref false in
  Arg.parse
    [ ( "--config"
      , Arg.Set_string config
      , "PATH feeds JSON (venue/sources/datalayer.json shape)" )
    ; "--from", Arg.Set_string from, "MS inclusive UTC epoch millis"
    ; ( "--to"
      , Arg.Set_string to_
      , "MS exclusive UTC epoch millis, at most 2026-11-01T00:00Z" )
    ; "--test", Arg.Set test, " run the synthetic adversarial tests"
    ]
    (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
    "feed-health --config PATH --from MS --to MS < polls.jsonl";
  let digits s =
    s <> "" && String.length s <= 16 && String.for_all (fun c -> c >= '0' && c <= '9') s
  in
  if !test
  then tests ()
  else (
    try
      if !config = "" || not (digits !from && digits !to_)
      then fail "need --config PATH --from MS --to MS (decimal millis)";
      let from = int_of_string !from
      and to_ = int_of_string !to_ in
      check_range from to_;
      let feeds = load_config !config in
      print_endline
        (Yojson.Safe.pretty_to_string
           (report feeds from to_ (reader (fun () -> In_channel.input_char stdin))))
    with
    | Usage m | Sys_error m ->
      prerr_endline ("feed-health: " ^ m);
      exit 2)
;;

let () = main ()

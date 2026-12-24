(* Synthetic checks for the desktop source-only run: layout names, exact fill legs,
   option files, a three-session fixture through every stage, verdict reasons,
   determinism, input changes between reads, and the file-system layer. Every line and
   value is invented; no archive or target data is read. *)

module Hd = Ibit_handoff
module Fs = Ibit_handoff_fs
module H = Hl_flow_shock
module R = Ibit_replay
module W = Ibit_witness
module Mf = Ibit_manifest

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let day_ms = 86_400_000
let date y m d = H.days_of_civil y m d

let iso t =
  let z = t / day_ms in
  let y, m, d = H.civil_of_days z in
  let r = t - (z * day_ms) in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ"
    y
    m
    d
    (r / 3_600_000)
    (r / 60_000 mod 60)
    (r / 1000 mod 60)
    (r mod 1000)
;;

let file_of kind e = { R.kind; date = e / day_ms; hour = e mod day_ms / 3_600_000 }

(* ---- Fixture lines ---- *)

let levels l =
  String.concat
    ","
    (List.map
       (fun (px, sz) -> Printf.sprintf {|{"px":"%.4f","sz":"%.6f","n":1}|} px sz)
       l)
;;

let book ~e ~k ~bid ~ask =
  let ladder px0 step sz = List.init 5 (fun i -> px0 +. (float_of_int i *. step), sz) in
  ( file_of R.Books e
  , Printf.sprintf
      {|{"time":"%s","ver_num":1,"raw":{"channel":"l2Book","data":{"coin":"BTC","time":%d,"levels":[[%s],[%s]]}}}|}
      (iso k)
      e
      (levels (ladder 99_999. (-1.) bid))
      (levels (ladder 100_001. 1. ask)) )
;;

let oid = ref 500

let leg ?(coin = "BTC") ~side ~dir ~crossed ~t ~tid ?(hash = true) () =
  incr oid;
  Printf.sprintf
    {|["0xu%d",{"coin":"%s","px":"100000.0","sz":"32.0","side":"%s","time":%d,"dir":"%s",%s"oid":%d,"crossed":%b,"tid":%d}]|}
    !oid
    coin
    side
    t
    dir
    (if hash then {|"hash":"0xh",|} else "")
    !oid
    crossed
    tid
;;

(* One block with a buy taker and its resting seller ($3.2M), known at [k]. *)
let fills ?(invert = false) ?(hash = true) ~k ~e tid =
  let b, a = if invert then "A", "B" else "B", "A" in
  ( file_of R.Fills e
  , Printf.sprintf
      {|{"local_time":"%s","block_time":"%s","block_number":7,"events":[%s,%s]}|}
      (iso k)
      (iso e)
      (leg ~side:b ~dir:"Open Long" ~crossed:true ~t:e ~tid ())
      (leg ~side:a ~dir:"Close Long" ~crossed:false ~t:e ~tid ~hash ()) )
;;

(* A buy episode triggered at [u] (as in the replay's synthetic controls): warm-up book,
   a fresh thin prior known at u-61 s, the burst, a book at u+5 s and a depleted check
   known at u+11 s. *)
let episode ?invert ?hash u =
  [ book ~e:(u - 120_000) ~k:(u - 119_950) ~bid:1. ~ask:1.
  ; book ~e:(u - 65_000) ~k:(u - 61_000) ~bid:1. ~ask:0.3
  ; fills ?invert ?hash ~k:u ~e:(u - 30) 9001
  ; book ~e:(u + 4_900) ~k:(u + 5_000) ~bid:1. ~ask:0.2
  ; book ~e:(u + 10_500) ~k:(u + 11_000) ~bid:1. ~ask:0.1
  ]
;;

(* June 9-11 2026, Tuesday to Thursday, fast era, EDT. *)
let days = [ date 2026 6 9; date 2026 6 10; date 2026 6 11 ]
let et_10am d = (d * day_ms) + (14 * 3_600_000)

(* Every hour file of the three days, empty unless a line lands in it. *)
let fixture items =
  let tbl = Hashtbl.create 256 in
  List.iter
    (fun d ->
       for hour = 0 to 23 do
         List.iter
           (fun kind -> Hashtbl.replace tbl { R.kind; date = d; hour } [])
           [ R.Fills; R.Books ]
       done)
    days;
  List.iter (fun (f, l) -> Hashtbl.replace tbl f (Hashtbl.find tbl f @ [ l ])) items;
  Hashtbl.fold
    (fun f ls acc -> (f, String.concat "\n" ls ^ if ls = [] then "" else "\n") :: acc)
    tbl
    []
  |> List.sort compare
;;

let source_of ?(files = Fun.id) contents =
  { Hd.files = files (List.map fst contents); read = (fun f -> List.assoc f contents) }
;;

let code =
  { Mf.rev = "0123456789abcdef0123456789abcdef01234567"
  ; target = ".#mmpods"
  ; dirty = false
  }
;;

let options =
  { Hd.coin = "BTC"
  ; lag_ms = 0
  ; documented = []
  ; reuse = []
  ; candidates = days
  ; code
  ; license = "synthetic-test"
  }
;;

let get = function
  | Ok x -> x
  | Error e -> failwith (Hd.error_name e)
;;

let holds (o : Hd.outcome) =
  match o.stage with
  | Hd.Ready_for_target_join -> []
  | Hd.Hold l -> l
;;

let has name o = List.exists (fun h -> Hd.hold_name h = name) (holds o)
let path j keys = List.fold_left (fun j k -> Yojson.Safe.Util.member k j) j keys
let int_at o keys = Yojson.Safe.Util.to_int (path o.Hd.report keys)

(* ---- Layout ---- *)

let test_layout () =
  check "day_of_dir compact" (Hd.day_of_dir "20260610" = Some (date 2026 6 10));
  check "day_of_dir dashed" (Hd.day_of_dir "2026-06-10" = Some (date 2026 6 10));
  check "day_of_dir rejects Feb 30" (Hd.day_of_dir "20260230" = None);
  check "day_of_dir rejects junk" (Hd.day_of_dir "2026061" = None);
  check "hour_of_name 7" (Hd.hour_of_name "7.jsonl" = Some 7);
  check "hour_of_name 07" (Hd.hour_of_name "07.jsonl" = Some 7);
  check "hour_of_name 24 refused" (Hd.hour_of_name "24.jsonl" = None);
  check "hour_of_name compressed refused" (Hd.hour_of_name "07.jsonl.zst" = None);
  check "first archival day admissible" (Hd.admissible_day (date 2026 4 3));
  check "day before refused" (not (Hd.admissible_day (date 2026 4 2)));
  check "protected day refused" (not (Hd.admissible_day (date 2026 11 1)));
  check "last day admissible" (Hd.admissible_day (date 2026 10 31));
  check
    "canonical path"
    (Hd.canonical_path { R.kind = R.Books; date = date 2026 6 10; hour = 7 }
     = "books/20260610/07.jsonl")
;;

(* ---- Fill legs ---- *)

let legs ?(coin = "BTC") s =
  Hd.legs_of_fill_line ~coin ~date:"20260610" ~hour:14 ~line:3 s
;;

let t0 = et_10am (date 2026 6 10)

let test_legs () =
  let line =
    Printf.sprintf
      {|{"local_time":"%s","block_time":"%s","block_number":7,"events":[["0xa",{"coin":"BTC","px":"100.0","sz":0.50,"side":"B","time":%d,"dir":"Open Long","hash":"0x1","oid":11,"crossed":true,"tid":5}],["0xb",{"coin":"ETH","px":"1","sz":"1","side":"A","time":%d,"dir":"x","hash":"0x2","oid":12,"crossed":false,"tid":6}],["0xc",{"coin":"BTC","px":"100.0","sz":0.50,"side":"A","time":%d,"dir":"Close Long","hash":"0x1","oid":13,"crossed":false,"tid":5}]]}|}
      "2026-06-10T14:00:00.000000001Z"
      (iso t0)
      t0
      t0
      t0
  in
  (match legs line with
   | Ok [ a; b ] ->
     check "string price kept exactly" (a.W.px = "100.0");
     check "numeric size kept as its literal" (a.W.sz = "0.50");
     check "time kept as text" (a.W.time = string_of_int t0);
     check "receipt rounds sub-ms up" (a.W.receipt_ms = Some (t0 + 1));
     check "block identity copied" (a.W.block_number = "7" && b.W.block_time = iso t0);
     check "position counts other coins" (a.W.source.pos = 0 && b.W.source.pos = 2);
     check "source line and date" (a.W.source.line = 3 && a.W.source.date = "20260610");
     check "user and oid as text" (a.W.user = "0xa" && b.W.oid = "13");
     check "crossed flags" (a.W.crossed && not b.W.crossed)
   | Ok l -> check (Printf.sprintf "two BTC legs (got %d)" (List.length l)) false
   | Error e -> check ("legs parse: " ^ Hd.leg_reject_name e) false);
  let no_receipt =
    Printf.sprintf
      {|{"block_time":"%s","block_number":7,"events":[["0xa",{"coin":"BTC","px":"1","sz":"1","side":"B","time":%d,"dir":"Open Long","hash":"h","oid":1,"crossed":true,"tid":5}]]}|}
      (iso t0)
      t0
  in
  check
    "missing local_time is never known"
    (match legs no_receipt with
     | Ok [ l ] -> l.W.receipt_ms = None
     | _ -> false);
  let late = H.embargo_ms in
  let embargoed_other_coin =
    Printf.sprintf
      {|{"local_time":"%s","block_time":"%s","block_number":7,"events":[["0xa",{"coin":"ETH","px":"1","sz":"1","side":"B","time":%d,"dir":"Open Long","hash":"h","oid":1,"crossed":true,"tid":5}]]}|}
      (iso t0)
      (iso t0)
      late
  in
  check
    "protected time of another coin drops the line"
    (legs embargoed_other_coin = Error Hd.Leg_embargoed);
  let late_receipt =
    Printf.sprintf
      {|{"local_time":"%s","block_time":"%s","block_number":7,"events":[]}|}
      (iso late)
      (iso t0)
  in
  check "protected receipt drops the line" (legs late_receipt = Error Hd.Leg_embargoed);
  check "not json" (legs "{" = Error Hd.Not_json);
  let _, missing_hash = fills ~hash:false ~k:t0 ~e:t0 1 in
  check "missing field refused" (legs missing_hash = Error (Hd.Bad_shape "hash"));
  let float_time =
    Printf.sprintf
      {|{"local_time":"%s","block_time":"%s","block_number":7,"events":[["0xa",{"coin":"BTC","time":1.5}]]}|}
      (iso t0)
      (iso t0)
  in
  check "non-integer time refused" (legs float_time = Error (Hd.Bad_shape "time"))
;;

(* Two blocks received in the same millisecond, filed newest first. *)
let test_tape_order () =
  let line ~e ~k px tid =
    Printf.sprintf
      {|{"local_time":"%s","block_time":"%s","block_number":7,"events":[["0xa",{"coin":"BTC","px":"%s","sz":"1.0","side":"B","time":%d,"dir":"Open Long","hash":"0x1","oid":%d,"crossed":true,"tid":%d}]]}|}
      (iso k)
      (iso e)
      px
      e
      tid
      tid
  in
  let tape lines =
    let file = file_of R.Fills t0 in
    match R.session_trades ~date:file.date [ file, lines ] with
    | Error e -> failwith (R.error_name e)
    | Ok (trades, _) -> List.map (fun (k, (t : H.trade)) -> k - t0, t.px) trades
  in
  let older = line ~e:(t0 - 20) ~k:t0 "100.0" 1 in
  let newer = line ~e:(t0 - 10) ~k:t0 "101.0" 2 in
  check
    "fills known together are in event order, whatever the file order"
    (tape [ newer; older ] = [ 0, 100.; 0, 101. ]
     && tape [ older; newer ] = [ 0, 100.; 0, 101. ]);
  let same = line ~e:(t0 - 10) ~k:t0 "102.0" 3 in
  check
    "with one event time, in file order"
    (tape [ newer; same ] = [ 0, 101.; 0, 102. ]
     && tape [ same; newer ] = [ 0, 102.; 0, 101. ]);
  let late = line ~e:(t0 - 20) ~k:(t0 + 5) "100.0" 1 in
  check
    "a retransmitted fill keeps its earliest known time"
    (tape [ late; newer; older ] = [ 0, 100.; 0, 101. ])
;;

(* ---- Tape across the previous file date ---- *)

(* June 10's session trades nothing of its own at 10:00 ET. A June 9 fill received then is
   flow; a June 10 repeat of a fill already received on June 9 is not. *)
let test_tape_dates () =
  let d = date 2026 6 10 in
  let e = (d * day_ms) - 3_600_000 in
  let june9 = { R.kind = R.Fills; date = d - 1; hour = 23 } in
  let line k = snd (fills ~k ~e 9001) in
  let b1_points extra =
    let o =
      get
        (Hd.run
           { options with candidates = [ d ]; documented = [ "7", iso e ] }
           (source_of (fixture extra)))
    in
    check "tape agrees with the replay" (not (has "session_error" o));
    int_at o [ "policies"; "b1"; "points" ]
  in
  check
    "tape: a fill filed on June 9 and received in June 10's session is a B1 flow"
    (b1_points [ june9, line (et_10am d) ] = 1);
  check
    "tape: a June 10 repeat of a June 9 fill is not"
    (b1_points [ june9, line (e + 100); file_of R.Fills (et_10am d), line (et_10am d) ]
     = 0)
;;

(* ---- Option files ---- *)

let test_option_files () =
  check
    "sessions with comments"
    (Hd.parse_sessions "# full sessions\n2026-06-09\n\n20260610\n"
     = Ok [ date 2026 6 9; date 2026 6 10 ]);
  check "sessions bad line" (Result.is_error (Hd.parse_sessions "2026-06-31\n"));
  check
    "documented"
    (Hd.parse_documented "7\t2026-06-10T14:00:00.000Z\n"
     = Ok [ "7", "2026-06-10T14:00:00.000Z" ]);
  check "documented bad" (Result.is_error (Hd.parse_documented "7\n"));
  check
    "reuse"
    (Hd.parse_reuse "BTC\t1781100000000\t42\n"
     = Ok [ { H.kcoin = "BTC"; kevent_ms = 1781100000000; ktid = 42 } ]);
  check "reuse bad" (Result.is_error (Hd.parse_reuse "BTC\tx\t42\n"))
;;

(* ---- The run ---- *)

let base = fixture (episode t0)

let test_run () =
  let o = get (Hd.run options (source_of base)) in
  check "one signal" (int_at o [ "replay"; "signals" ] = 1);
  check "replay valid" (path o.report [ "replay"; "validity" ] = `List []);
  check "one admission" (int_at o [ "admissions"; "admitted" ] = 1);
  check "three complete fill days" (int_at o [ "inventory"; "fill_days" ] = 3);
  check "three sessions" (int_at o [ "inventory"; "sessions" ] = 3);
  check "matched one S event" (int_at o [ "matching"; "s_events" ] = 1);
  check "shadow cohorts agree" (int_at o [ "shadow"; "disagreement" ] = 0);
  check "shadow retained the S check" (int_at o [ "shadow"; "retained_s" ] = 1);
  check "witness matched the burst" (int_at o [ "witness"; "matches" ] = 1);
  check "no line rejected" (path o.report [ "witness_rejected_lines" ] = `Assoc []);
  check "HOLD: not the registered inventory" (has "inventory_mismatch" o);
  check "HOLD: witness short of its criteria" (has "witness_hold" o);
  check "HOLD: support inadequate" (has "support_hold" o);
  check "no machinery hold" (not (has "replay_invalid" o || has "session_error" o));
  check "stage reported as hold" (path o.report [ "stage" ] = `String "hold");
  check "manifest present" (Option.is_some o.manifest);
  (match o.manifest with
   | Some m ->
     check "manifest inputs: 144 hour files" (List.length (Mf.inputs m) = 144);
     check
       "manifest records the admission"
       (List.exists
          (function
            | "admitted" :: _ -> true
            | _ -> false)
          (Mf.rows m Mf.Events));
     check
       "report carries the manifest digest"
       (path o.report [ "manifest"; "digest" ] = `String (Mf.digest m));
     check "manifest parses back" (Result.is_ok (Mf.parse (Mf.render m)));
     (* The frozen design reads back from the manifest alone, HOLD reasons included. *)
     (match Ibit_design.of_manifest m with
      | Error l -> check ("design reads back: " ^ String.concat "; " l) false
      | Ok f ->
        check "design has the admission" (List.length f.s = 1 && f.sells = []);
        check
          "design carries the HOLD reasons"
          (List.map fst f.holds = List.map Hd.hold_name (holds o));
        check "design is not the registered inventory" (Result.is_error f.inventory);
        check "default pool step recorded" (f.pool_options = Ibit_design.default_pool))
   | None -> ());
  (* Determinism: twice, and with the files listed in another order. *)
  let again = get (Hd.run options (source_of ~files:List.rev base)) in
  check
    "byte-identical report in any file order"
    (Yojson.Safe.to_string o.report = Yojson.Safe.to_string again.report);
  (match o.manifest, again.manifest with
   | Some a, Some b ->
     check "frozen manifest verifies on rerun" (Mf.verify (Mf.freeze a) b = Ok ())
   | _ -> check "manifests present" false);
  (* A changed option changes the frozen configuration. *)
  let lagged = get (Hd.run { options with lag_ms = 1 } (source_of base)) in
  match o.manifest, lagged.manifest with
  | Some a, Some b ->
    check
      "source lag change names the config section"
      (match Mf.verify (Mf.freeze a) b with
       | Error ks -> List.mem Mf.Config ks
       | Ok () -> false)
  | _ -> check "manifests present" false
;;

let test_pool_option () =
  let step n = { Ibit_design.default_pool with step_ms = n } in
  (match (get (Hd.run ~pool:(step 5_000) options (source_of base))).manifest with
   | Some m ->
     check
       "pool step recorded"
       (match Ibit_design.of_manifest m with
        | Ok f -> f.pool_options = step 5_000
        | Error _ -> false)
   | None -> check "manifest present" false);
  match Hd.run ~pool:(step 1_500) options (source_of base) with
  | Error (Hd.Bad_options _) -> check "fractional pool step refused" true
  | _ -> check "fractional pool step refused" false
;;

let test_witness_holds () =
  let inverted = fixture (episode ~invert:true t0) in
  let o = get (Hd.run options (source_of inverted)) in
  check "inverted sides: witness hold" (has "witness_hold" o);
  check
    "inverted sides: unexplained disagreement"
    (List.exists
       (function
         | Hd.Witness_hold { unexplained; _ } -> unexplained > 0
         | _ -> false)
       (holds o));
  let no_hash = fixture (episode ~hash:false t0) in
  let o = get (Hd.run options (source_of no_hash)) in
  check "unreadable leg: rejected-lines hold" (has "witness_rejected_lines" o);
  check
    "the replay itself still accepts the line"
    (path o.report [ "replay"; "validity" ] = `List [])
;;

let test_errors () =
  (match Hd.run { options with code = { code with dirty = true } } (source_of base) with
   | Error (Hd.Bad_options _) -> check "dirty tree refused before reading" true
   | _ -> check "dirty tree refused before reading" false);
  (match
     Hd.run { options with code = { code with target = "path:." } } (source_of base)
   with
   | Error (Hd.Bad_options _) -> check "raw path target refused" true
   | _ -> check "raw path target refused" false);
  let protected_file = { R.kind = R.Fills; date = date 2026 11 1; hour = 0 } in
  let src =
    { Hd.files = protected_file :: List.map fst base
    ; read =
        (fun f -> if f = protected_file then failwith "opened" else List.assoc f base)
    }
  in
  (match Hd.run options src with
   | Error (Hd.Bad_options _) -> check "protected file refused unopened" true
   | _ -> check "protected file refused unopened" false);
  (* The second read of a session's fill file differs from the first. *)
  let reads = Hashtbl.create 16 in
  let src =
    { Hd.files = List.map fst base
    ; read =
        (fun f ->
          let n = Option.value ~default:0 (Hashtbl.find_opt reads f) in
          Hashtbl.replace reads f (n + 1);
          let s = List.assoc f base in
          if n > 0 && f.R.kind = R.Fills then s ^ "\n" else s)
    }
  in
  (match Hd.run options src with
   | Error (Hd.Input_changed _) -> check "input changed between reads" true
   | _ -> check "input changed between reads" false);
  (* A record known before its file's hour stops the replay: no report. *)
  let early = { R.kind = R.Books; date = date 2026 6 10; hour = 23 } in
  let bad =
    List.map
      (fun (f, s) ->
         if f = early then f, snd (book ~e:t0 ~k:t0 ~bid:1. ~ask:1.) else f, s)
      base
  in
  match Hd.run options (source_of bad) with
  | Error (Hd.Replay_error _) -> check "boundary violation is an error, not a report" true
  | _ -> check "boundary violation is an error, not a report" false
;;

(* ---- File system ---- *)

let test_fs () =
  let root = Filename.temp_dir "ibit_handoff" "" in
  let mk p = if not (Sys.file_exists p) then Sys.mkdir p 0o755 in
  mk (Filename.concat root "fills");
  mk (Filename.concat root "books");
  List.iter
    (fun ((f : R.file), s) ->
       let dir = Filename.concat root (Filename.dirname (Hd.canonical_path f)) in
       mk dir;
       Out_channel.with_open_bin
         (Filename.concat root (Hd.canonical_path f))
         (fun oc -> Out_channel.output_string oc s))
    base;
  (* A protected day directory that cannot even be listed: the scan must not try. *)
  let protected_dir = Filename.concat root "books/20261101" in
  mk protected_dir;
  Unix.chmod protected_dir 0o000;
  mk (Filename.concat root "fills/notes");
  (match Fs.scan ~root with
   | Error l -> check ("scan: " ^ String.concat "; " l) false
   | Ok s ->
     check "scan found 144 hour files" (List.length s.found = 144);
     check
       "protected directory skipped by name"
       (List.mem ("books/20261101", "outside the archival interval") s.skipped);
     check
       "non-day directory skipped"
       (List.mem ("fills/notes", "not a day directory") s.skipped);
     let o = get (Hd.run options (Fs.source s)) in
     let mem = get (Hd.run options (source_of base)) in
     check
       "files on disk give the in-memory report"
       (Yojson.Safe.to_string o.report = Yojson.Safe.to_string mem.report);
     let out = Filename.temp_dir "ibit_handoff_out" "" in
     let report = Filename.concat out "report.json" in
     Out_channel.with_open_bin report (fun oc -> Out_channel.output_string oc "stale");
     check
       "clear keeps a file that is not a report"
       (match Fs.clear ~dir:out () with
        | () -> false
        | exception Sys_error _ -> Fs.read_file report = "stale");
     Sys.remove report;
     Fs.write ~dir:out o ~skipped:s.skipped;
     check "a run's own outputs may be replaced" (Fs.refusals ~dir:out = []);
     Fs.clear ~dir:out ();
     check "clear removes an earlier run's outputs" (Sys.readdir out = [||]);
     (* A run whose manifest could not be made writes none, and its files say so. *)
     let without = function
       | `Assoc l ->
         `Assoc
           (List.map
              (function
                | "manifest", _ -> "manifest", `Null
                | "stage", _ -> "stage", `String "hold"
                | f -> f)
              l)
       | j -> j
     in
     Fs.write
       ~dir:out
       { o with
         manifest = None
       ; report = without o.report
       ; provenance = without o.provenance
       }
       ~skipped:s.skipped;
     check
       "so may those of a run without a manifest"
       (Array.length (Sys.readdir out) = 2 && Fs.refusals ~dir:out = []);
     Fs.clear ~dir:out ();
     Fs.write ~dir:out o ~skipped:s.skipped;
     (* Any one letter or digit changed makes a JSON output someone else's. *)
     List.iter
       (fun name ->
          let p = Filename.concat out name in
          let whole = Fs.read_file p in
          let put s = Out_channel.with_open_bin p (fun oc -> output_string oc s) in
          let edited i = function
            | '0' .. '8' as c -> Some (Char.chr (Char.code c + 1))
            | '9' -> Some '1'
            | 'a' .. 'z' as c -> Some (if i mod 2 = 0 && c <> 'z' then 'z' else 'q')
            | _ -> None
          in
          let step = max 1 (String.length whole / 1_500) in
          let tried = ref 0
          and accepted = ref 0 in
          String.iteri
            (fun i c ->
               match if i mod step = 0 then edited i c else None with
               | Some c' when c' <> c ->
                 put (String.mapi (fun j c -> if j = i then c' else c) whole);
                 incr tried;
                 if Fs.refusals ~dir:out = [] then incr accepted
               | _ -> ())
            whole;
          put whole;
          check
            (Printf.sprintf
               "%s: one character changed is refused, %d of %d accepted"
               name
               !accepted
               !tried)
            (!tried > 500 && !accepted = 0 && Fs.refusals ~dir:out = []))
       [ "report.json"; "source.json" ];
     check "report written" (Sys.file_exists (Filename.concat out "report.json"));
     check "manifest written" (Sys.file_exists (Filename.concat out "manifest.txt"));
     check
       "no temporary file left"
       (Array.for_all (fun n -> not (Filename.check_suffix n ".tmp")) (Sys.readdir out));
     let j = Yojson.Safe.from_file (Filename.concat out "report.json") in
     check "written report is complete" (path j [ "complete" ] = `Bool true);
     check "written report lists skips" (path j [ "skipped" ] <> `Null);
     (match o.manifest with
      | Some m ->
        check
          "written manifest is the rendering"
          (Fs.read_file (Filename.concat out "manifest.txt") = Mf.render m)
      | None -> check "manifest present" false));
  let alias = Filename.concat root "books/20260701" in
  Unix.symlink protected_dir alias;
  check "day symlink refused without listing it" (Result.is_error (Fs.scan ~root));
  Unix.unlink alias;
  let scan = Result.get_ok (Fs.scan ~root) in
  let f, hour = List.hd scan.found in
  let saved = hour ^ ".saved" in
  Sys.rename hour saved;
  Unix.symlink saved hour;
  check "hour symlink refused during scan" (Result.is_error (Fs.scan ~root));
  check
    "hour symlink refused after scan"
    (match (Fs.source scan).read f with
     | exception Sys_error _ -> true
     | _ -> false);
  Unix.unlink hour;
  Sys.rename saved hour;
  (* Two names for one hour are refused. *)
  mk (Filename.concat root "fills/2026-06-10");
  Out_channel.with_open_bin (Filename.concat root "fills/2026-06-10/14.jsonl") (fun oc ->
    Out_channel.output_string oc "");
  check "two names for one hour refused" (Result.is_error (Fs.scan ~root));
  Unix.chmod protected_dir 0o755
;;

(* ---- Storage forms, witnesses and the leading blocks ---- *)

let rendered (o : Hd.outcome) =
  Yojson.Safe.to_string o.report, Option.map Mf.render o.manifest
;;

let bounded ?(spill = 3) f =
  let dir = Filename.temp_dir "ibit_handoff_spool" "" in
  let store = Ibit_spill.Store.create dir in
  f { Hd.plain with witness_mode = Hd.Bounded { store; spill; fan_in = 2 } }
;;

let test_forms () =
  let reference = rendered (get (Hd.run options (source_of base))) in
  let src = Result.get_ok (Ibit_source.of_strings base) in
  check
    "the bounded witness gives the same report and manifest"
    (List.for_all
       (fun spill ->
          bounded ~spill (fun plan ->
            rendered (get (Hd.run_source ~plan options src)) = reference))
       [ 1; 2; 7 ]);
  let dir = Filename.temp_dir "ibit_handoff_tar" "" in
  let tars =
    Ibit_archive_synth.write
      ~part_bytes:5_000
      ~dir
      ~coin:"BTC"
      ~hours:(List.map fst base)
      (fun h -> List.assoc h base)
  in
  let archive = Result.get_ok (Ibit_archive.open_tars ~coin:"BTC" tars) in
  let o =
    bounded (fun plan -> get (Hd.run_source ~plan options (Ibit_archive.source archive)))
  in
  check
    "the compressed archive gives the same report and manifest"
    (rendered o = reference);
  check
    "and its provenance names every member and compressed hash"
    (match path o.provenance [ "hours" ] with
     | `List l ->
       List.length l = 144
       && List.for_all
            (fun h ->
               path h [ "member" ] <> `Null && path h [ "compressed"; "sha256" ] <> `Null)
            l
     | _ -> false);
  (* One damaged object: an error, never a report on the hours before it. *)
  let part = List.nth (List.hd tars) 1 in
  let s = Fs.read_file part in
  let flip =
    String.mapi (fun i c -> if i mod 97 = 13 then Char.chr (Char.code c lxor 4) else c) s
  in
  Out_channel.with_open_bin part (fun oc -> output_string oc flip);
  check
    "a damaged object stops the run"
    (match
       Result.bind
         (Result.map_error ignore (Ibit_archive.open_tars ~coin:"BTC" tars))
         (fun a ->
            Result.map_error ignore (Hd.run_source options (Ibit_archive.source a)))
     with
     | Error () -> true
     | Ok _ -> false)
;;

(* The archive's first file, 2026-04-03 hour 0, opening with a block stamped the day
   before. *)
let test_leading () =
  let first = date 2026 4 3 in
  let midnight = first * day_ms in
  let hour h = { R.kind = R.Fills; date = first; hour = h } in
  let _, block = fills ~k:(midnight + 40) ~e:(midnight - 300) 77 in
  let _, inside = fills ~k:(midnight + 900) ~e:(midnight + 700) 78 in
  let src l = Result.get_ok (Ibit_source.of_strings l) in
  let go leading l =
    get (Hd.run_source ~plan:{ Hd.plain with leading } options (src l))
  in
  let first_file = [ hour 0, block ^ "\n" ^ inside ^ "\n" ] in
  check
    "by default a leading block refuses the witness"
    (has "witness_outside_archive" (go Hd.Refuse_leading first_file));
  let o = go Hd.Exclude_leading first_file in
  check
    "the alternative leaves out exactly its legs and counts them"
    ((not (has "witness_outside_archive" o))
     && int_at o [ "witness"; "legs" ] = 2
     && int_at o [ "witness"; "leading_legs_excluded" ] = 2);
  check
    "and records the choice in the manifest"
    (match o.manifest with
     | Some m ->
       let text = Mf.render m in
       List.for_all
         (fun row -> List.mem row (String.split_on_char '\n' text))
         [ "> leading_legs\texclude"; "> leading_legs\t2" ]
     | None -> false);
  (* The same block anywhere else is still refused. *)
  let elsewhere = [ hour 0, inside ^ "\n"; hour 1, "" ] in
  let old_leg = { (hour 1) with hour = 1 } in
  let _, old = fills ~k:(midnight + 3_600_040) ~e:(midnight - 300) 79 in
  check
    "a block from the day before in any later file still refuses"
    (has
       "witness_outside_archive"
       (go
          Hd.Exclude_leading
          (List.map (fun (h, s) -> if h = old_leg then h, old ^ "\n" else h, s) elsewhere)));
  check
    "with no leading block the alternative changes no count"
    (int_at (go Hd.Exclude_leading elsewhere) [ "witness"; "legs" ]
     = int_at (go Hd.Refuse_leading elsewhere) [ "witness"; "legs" ])
;;

(* ---- Fills dated before the archive ---- *)

let first_day = date 2026 4 3
let april hour = { R.kind = R.Fills; date = first_day; hour }

(* A line with its receipt moved to [k]. *)
let received k line =
  let key = {|{"local_time":"|} in
  let n = String.length key in
  let len = String.length (iso 0) in
  String.sub line 0 n ^ iso k ^ String.sub line (n + len) (String.length line - n - len)
;;

let events line =
  let key = {|"events":[|} in
  let rec at i = if String.sub line i (String.length key) = key then i else at (i + 1) in
  let i = at 0 + String.length key in
  String.sub line 0 i, String.sub line i (String.length line - i - 2)
;;

(* Whole first day, so that it can be a session. *)
let april_files items =
  let at h = List.filter_map (fun (f, l) -> if f = h then Some l else None) items in
  List.concat_map
    (fun hour ->
       List.map
         (fun kind ->
            let f = { (april hour) with kind } in
            f, String.concat "" (List.map (fun l -> l ^ "\n") (at f)))
         [ R.Fills; R.Books ])
    (List.init 24 Fun.id)
;;

let in_forms name ok files plan opts =
  let run src = get (Hd.run_source ~plan opts src) in
  let plain = run (Result.get_ok (Ibit_source.of_strings files)) in
  let dir = Filename.temp_dir "ibit_handoff_leading" "" in
  let tars =
    Ibit_archive_synth.write ~dir ~coin:"BTC" ~hours:(List.map fst files) (fun h ->
      List.assoc h files)
  in
  let a = Result.get_ok (Ibit_archive.open_tars ~coin:"BTC" tars) in
  let packed = run (Ibit_archive.source a) in
  Ibit_archive.close a;
  check name (ok plain);
  check (name ^ " (compressed: same bytes)") (rendered packed = rendered plain);
  plain
;;

let replay_part (o : Hd.outcome) =
  List.map
    (fun k -> Yojson.Safe.to_string (path o.report k))
    [ [ "replay"; "signals" ]
    ; [ "replay"; "validity" ]
    ; [ "replay"; "cross_midnight" ]
    ; [ "admissions" ]
    ; [ "shadow" ]
    ; [ "matching" ]
    ; [ "policies" ]
    ]
;;

let test_leading_replay () =
  let midnight = first_day * day_ms in
  let opts = { options with candidates = [ first_day ] } in
  let plan leading = { Hd.plain with leading } in
  let excluded o = int_at o [ "witness"; "leading_legs_excluded" ] in
  (* A tid used on April 2 and again, by another trade, 700 ms into April 3. *)
  let old = snd (fills ~k:(midnight + 40) ~e:(midnight - 300) 77) in
  let next = snd (fills ~k:(midnight + 900) ~e:(midnight + 700) 77) in
  let files = april_files [ april 0, old; april 0, next ] in
  let none = april_files [ april 0, next ] in
  let _ =
    in_forms
      "leading, default: the witness refuses the run"
      (has "witness_outside_archive")
      files
      (plan Hd.Refuse_leading)
      opts
  in
  let o =
    in_forms
      "leading, excluded: no conflict with a later fill of the same tid"
      (fun o ->
         (not (has "replay_invalid" o))
         && (not (has "witness_outside_archive" o))
         && excluded o = 2
         && int_at o [ "witness"; "legs" ] = 2)
      files
      (plan Hd.Exclude_leading)
      opts
  in
  let run ?(leading = Hd.Exclude_leading) files =
    get
      (Hd.run_source
         ~plan:(plan leading)
         opts
         (Result.get_ok (Ibit_source.of_strings files)))
  in
  check
    "leading, excluded: the replay is the one without the block"
    (replay_part o = replay_part (run none));
  check
    "leading: both modes hash the same whole file"
    (path o.provenance [ "hours" ]
     = path (run ~leading:Hd.Refuse_leading files).provenance [ "hours" ]);
  (* One block holding fills of both dates. *)
  let mixed =
    let head, a = events old in
    let _, b = events next in
    head ^ a ^ "," ^ b ^ "]}"
  in
  let mixed_k = received (midnight + 900) mixed in
  let o =
    in_forms
      "leading, mixed block: only its April 2 legs are left out"
      (fun o ->
         (not (has "replay_invalid" o))
         && excluded o = 2
         && int_at o [ "witness"; "legs" ] = 2)
      (april_files [ april 0, mixed_k ])
      (plan Hd.Exclude_leading)
      opts
  in
  check
    "leading, mixed block: the replay is that of the April 3 fills"
    (replay_part o = replay_part (run none));
  (* A discrepancy in a kept leg names its recorded position: third and fourth here. *)
  let clash = april_files [ april 0, mixed_k; april 0, next ] in
  check
    "leading, mixed block: kept legs keep their recorded positions"
    (bounded (fun plan ->
       let o =
         get
           (Hd.run_source
              ~plan:{ plan with leading = Hd.Exclude_leading }
              opts
              (Result.get_ok (Ibit_source.of_strings clash)))
       in
       match path o.provenance [ "witness"; "examples"; "content_conflict" ] with
       | `List l ->
         let ends suffix = function
           | `String s -> String.ends_with ~suffix s
           | _ -> false
         in
         List.length l = 2
         && List.exists (ends "20260403/00 line 0 pos 2") l
         && List.exists (ends "20260403/00 line 0 pos 3") l
       | _ -> false));
  (* Signals: $3.2M stamped April 2 and received 130 s into April 3. *)
  let u = midnight + 130_000 in
  let books = List.filter (fun ((f : R.file), _) -> f.kind = R.Books) (episode u) in
  let burst = received u old in
  let signals o = int_at o [ "replay"; "signals" ] in
  let o = run (april_files ((april 0, burst) :: books)) in
  check
    "leading, excluded: an April 2 burst triggers no signal"
    (signals (run ~leading:Hd.Refuse_leading (april_files ((april 0, burst) :: books)))
     = 1
     && signals o = 0
     && replay_part o = replay_part (run (april_files books)));
  (* April 3 was a market holiday, so no session reads its files; the tape reader itself
     must still leave the block out. *)
  let tape leading lines =
    match R.session_trades ~leading ~date:first_day [ april 0, lines ] with
    | Ok (trades, flow) ->
      ( List.map (fun (k, (t : H.trade)) -> k - midnight, t.event_ms - midnight) trades
      , flow )
    | Error e -> failwith (R.error_name e)
  in
  check
    "leading, excluded: an April 2 fill never enters a session tape"
    (fst (tape false [ old ]) = [ 40, -300 ]
     && fst (tape true [ mixed_k ]) = [ 900, 700 ]
     && tape true [ old; next ] = tape true [ next ]);
  (* What may not be left out quietly. *)
  let sub a b s =
    let n = String.length a in
    let rec at i = if String.sub s i n = a then i else at (i + 1) in
    let i = at 0 in
    String.sub s 0 i ^ b ^ String.sub s (i + n) (String.length s - i - n)
  in
  let bad_leg = sub {|"dir":"Close Long"|} {|"dir":""|} old in
  check
    "leading: a malformed April 2 leg still refuses the witness"
    (has
       "witness_outside_archive"
       (run (april_files [ april 0, bad_leg; april 0, next ])));
  check
    "leading: a fill received before the file's own hour still stops the run"
    (match
       Hd.run_source
         ~plan:(plan Hd.Exclude_leading)
         opts
         (Result.get_ok
            (Ibit_source.of_strings
               (april_files [ april 0, received (midnight - 100) old; april 0, next ])))
     with
     | Error (Hd.Replay_error e) -> String.starts_with ~prefix:"boundary" e
     | _ -> false);
  let head, evs = events old in
  let foreign =
    head
    ^ evs
    ^ ","
    ^ leg ~coin:"ETH" ~side:"B" ~dir:"Open Long" ~crossed:true ~t:H.embargo_ms ~tid:5 ()
    ^ "]}"
  in
  let o = run (april_files [ april 0, foreign; april 0, next ]) in
  check
    "leading: a protected fill in the block still fails"
    (has "witness_rejected_lines" o && has "replay_invalid" o && excluded o = 0)
;;

(* ---- Retransmissions filed days later ---- *)

let test_late_retransmissions () =
  let d9, d10, d11 = date 2026 6 9, date 2026 6 10, date 2026 6 11 in
  let e = et_10am d9 in
  let block = snd (fills ~k:(e + 100) ~e 9100) in
  let copy d = file_of R.Fills (et_10am d), received (et_10am d) block in
  let first = file_of R.Fills e, block in
  let run ?(documented = [ "7", iso e ]) items =
    let opts = { options with candidates = [ d11 ]; documented } in
    let files = fixture items in
    let o = get (Hd.run opts (source_of files)) in
    check
      "late copies: the bounded witness gives the same report"
      (bounded ~spill:2 (fun plan ->
         rendered
           (get (Hd.run_source ~plan opts (Result.get_ok (Ibit_source.of_strings files))))
         = rendered o));
    o
  in
  let b1 o = int_at o [ "policies"; "b1"; "points" ] in
  let clean o = (not (has "replay_invalid" o)) && not (has "session_error" o) in
  let o = run [ first; copy d11 ] in
  check
    "documented copy two file dates later: counted once, at its earliest known time"
    (clean o && b1 o = 0 && int_at o [ "witness"; "explained_retransmissions" ] = 2);
  let o = run [ first; copy d10; copy d11 ] in
  check "a chain of documented copies counts once" (clean o && b1 o = 0);
  let o = run ~documented:[] [ first; copy d11 ] in
  check
    "undocumented copy two file dates later: a HOLD in the witness and the replay"
    (has "witness_hold" o && has "replay_invalid" o);
  (* The same two orders matched again, in a documented block with its own tid. *)
  let sub a b s =
    let n = String.length a in
    let buf = Buffer.create (String.length s) in
    let rec go i =
      if i >= String.length s
      then Buffer.contents buf
      else if i + n <= String.length s && String.sub s i n = a
      then (
        Buffer.add_string buf b;
        go (i + n))
      else (
        Buffer.add_char buf s.[i];
        go (i + 1))
    in
    go 0
  in
  let again =
    sub
      {|"tid":9100|}
      {|"tid":9101|}
      (sub {|"block_number":7|} {|"block_number":8|} block)
  in
  let o =
    run
      ~documented:[ "8", iso e ]
      [ first; file_of R.Fills (et_10am d11), received (et_10am d11) again ]
  in
  check
    "a documented repeat under another identity, which the replay cannot match: HOLD"
    (int_at o [ "witness"; "explained_retransmissions" ] = 1 && has "replay_invalid" o);
  (* The frozen run must say so itself: the report lists no replay issue here. *)
  let replay (o : Hd.outcome) =
    List.filter
      (fun r -> List.hd r = "replay")
      (Ibit_manifest.rows (Option.get o.manifest) Ibit_manifest.Exclusions)
  in
  check
    "which the manifest records as an invalid replay"
    (replay o = [ [ "replay"; "invalid" ] ]);
  check
    "and a clean one as valid"
    (replay (run [ first; copy d11 ]) = [ [ "replay"; "valid" ] ])
;;

let () =
  test_layout ();
  test_legs ();
  test_tape_order ();
  test_tape_dates ();
  test_option_files ();
  test_run ();
  test_pool_option ();
  test_witness_holds ();
  test_errors ();
  test_forms ();
  test_leading ();
  test_leading_replay ();
  test_late_retransmissions ();
  test_fs ();
  if !failures > 0
  then (
    Printf.printf "%d ibit_handoff checks FAILED\n" !failures;
    exit 1)
  else print_endline "all ibit_handoff checks passed"
;;

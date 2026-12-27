(* Generated adversarial fixtures for the desktop source-only run Ibit_handoff (PR 42):
   directory and file names against a calendar oracle, every prefix and byte edit of a
   fill line, protected times in any leg or clock (including a receipt that rounds up onto
   the window start), option files with noise, and whole runs with shuffled file lists,
   files that must never be opened and bytes that change between reads. The fixture
   episode follows the owner's synthetic control; every value is invented. *)

open Adv
module Hd = Ibit_handoff
module H = Hl_flow_shock
module R = Ibit_replay
module W = Ibit_witness
module Mf = Ibit_manifest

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

(* ---- Calendar oracle ---- *)

let leap y = (y mod 4 = 0 && y mod 100 <> 0) || y mod 400 = 0

let valid y m d =
  m >= 1
  && m <= 12
  && d >= 1
  && d
     <= [| 31; (if leap y then 29 else 28); 31; 30; 31; 30; 31; 31; 30; 31; 30; 31 |].(m
                                                                                       - 1)
;;

let test_names () =
  let st = rng "handoff-names" in
  let agree = ref true in
  for _ = 1 to 4000 do
    let y = 1901 + Random.State.int st 199
    and m = Random.State.int st 14
    and d = Random.State.int st 33 in
    let y =
      if Random.State.int st 10 = 0 then pick st [ 1904; 2000; 2096; 2024 ] else y
    in
    let expected = if valid y m d then Some (date y m d) else None in
    let a = Hd.day_of_dir (Printf.sprintf "%04d%02d%02d" y m d)
    and b = Hd.day_of_dir (Printf.sprintf "%04d-%02d-%02d" y m d) in
    if a <> expected || b <> expected then agree := false
  done;
  check "day directories agree with a Gregorian oracle in both spellings" !agree;
  let hostile_dirs =
    [ ""
    ; "2026061"
    ; "202606100"
    ; "2026-0610"
    ; "202606-10"
    ; "2026/06/10"
    ; "2026_06_10"
    ; " 20260610"
    ; "20260610 "
    ; "20260610\n"
    ; "+0260610"
    ; "-0260610"
    ; "2026-06-1O"
    ; "2026-6-10x"
    ; "0x260610"
    ; "2026\22806\22810"
    ; "２０２６０６１０"
    ; "20261310"
    ; "20260631"
    ; "20250229"
    ; "21000229"
    ]
  in
  check
    "malformed or impossible day directories have no date"
    (List.for_all (fun s -> Hd.day_of_dir s = None) hostile_dirs);
  let hours_ok =
    List.for_all
      (fun n ->
         let one = Hd.hour_of_name (Printf.sprintf "%d.jsonl" n)
         and two = Hd.hour_of_name (Printf.sprintf "%02d.jsonl" n)
         and three = Hd.hour_of_name (Printf.sprintf "%03d.jsonl" n) in
         let want = if n <= 23 then Some n else None in
         one = want && two = want && three = None)
      (List.init 100 Fun.id)
  in
  check "hour names: H or HH from 0 to 23 only, never three digits" hours_ok;
  check
    "malformed hour names have no hour"
    (List.for_all
       (fun s -> Hd.hour_of_name s = None)
       [ ""
       ; ".jsonl"
       ; "-1.jsonl"
       ; "+1.jsonl"
       ; " 1.jsonl"
       ; "1 .jsonl"
       ; "1.JSONL"
       ; "1.jsonl "
       ; "1.json"
       ; "1.jsonl.gz"
       ; "0x1.jsonl"
       ; "a.jsonl"
       ; "1a.jsonl"
       ; "１.jsonl"
       ]);
  let first = date 2026 1 1 in
  check
    "admissible days are exactly 2026-04-03 to 2026-10-31"
    (List.for_all
       (fun i ->
          let d = first + i in
          Hd.admissible_day d = (d >= date 2026 4 3 && d < date 2026 11 1))
       (List.init 400 Fun.id))
;;

(* ---- Fill lines ---- *)

let t0 = (date 2026 6 10 * day_ms) + (14 * 3_600_000)

let leg_json ~coin ~time ~oid =
  Printf.sprintf
    {|["0xu%d",{"coin":"%s","px":"100000.0","sz":"32.0","side":"B","time":%s,"dir":"Open Long","hash":"0xh","oid":%d,"crossed":true,"tid":%d}]|}
    oid
    coin
    time
    oid
    oid
;;

let line ?(local = iso t0) ?(block = iso t0) legs =
  Printf.sprintf
    {|{"local_time":"%s","block_time":"%s","block_number":7,"events":[%s]}|}
    local
    block
    (String.concat "," legs)
;;

let legs_of ?(coin = "BTC") s =
  Hd.legs_of_fill_line ~coin ~date:"20260610" ~hour:14 ~line:0 s
;;

let mixed =
  [ leg_json ~coin:"BTC" ~time:(string_of_int t0) ~oid:1
  ; leg_json ~coin:"ETH" ~time:(string_of_int t0) ~oid:2
  ; leg_json ~coin:"BTC" ~time:(string_of_int t0) ~oid:3
  ; leg_json ~coin:"SOL" ~time:(string_of_int t0) ~oid:4
  ]
;;

let test_fill_lines () =
  let st = rng "handoff-fill-lines" in
  let full = line mixed in
  check
    "the base line reads two BTC legs"
    (match legs_of full with
     | Ok l -> List.length l = 2
     | Error _ -> false);
  check
    "every proper prefix of a fill line is refused, never raised"
    (List.for_all
       (fun p ->
          match legs_of p with
          | Error _ -> true
          | Ok _ -> false
          | exception _ -> false)
       (prefixes full));
  let raised = ref 0 in
  for _ = 1 to 3000 do
    let b = Bytes.of_string full in
    for _ = 1 to 1 + Random.State.int st 3 do
      Bytes.set
        b
        (Random.State.int st (Bytes.length b))
        (Char.chr (Random.State.int st 256))
    done;
    if not (no_raise (fun () -> legs_of (Bytes.to_string b))) then incr raised
  done;
  check "3,000 byte-damaged fill lines never raise" (!raised = 0);
  let e = H.embargo_ms in
  let embargoed i time =
    let ls =
      List.mapi
        (fun j l ->
           if j = i
           then
             leg_json
               ~coin:(pick st [ "BTC"; "ETH"; "SOL" ])
               ~time:(string_of_int time)
               ~oid:(10 + j)
           else l)
        mixed
    in
    legs_of (line ls)
  in
  check
    "a fill time at the window start in any leg, of any coin, drops the line"
    (List.for_all (fun i -> embargoed i e = Error Hd.Leg_embargoed) [ 0; 1; 2; 3 ]);
  check
    "a fill time 1 ms before the window start is kept"
    (List.for_all (fun i -> Result.is_ok (embargoed i (e - 1))) [ 0; 1; 2; 3 ]);
  check
    "a fill time far inside the window drops the line"
    (List.for_all
       (fun i -> embargoed i (e + (30 * day_ms)) = Error Hd.Leg_embargoed)
       [ 0; 1; 2; 3 ]);
  check
    "a receipt or block time at the window start drops the line"
    (legs_of (line ~local:(iso e) mixed) = Error Hd.Leg_embargoed
     && legs_of (line ~block:(iso e) mixed) = Error Hd.Leg_embargoed);
  check
    "receipt and block times 1 ms before the window start are kept"
    (Result.is_ok (legs_of (line ~local:(iso (e - 1)) ~block:(iso (e - 1)) mixed)));
  check
    "a receipt that rounds up onto the window start drops the line"
    (legs_of (line ~local:"2026-10-31T23:59:59.999000001Z" mixed) = Error Hd.Leg_embargoed);
  check
    "a protected leg drops the line even with no leg of the coin"
    (legs_of
       (line
          [ leg_json ~coin:"ETH" ~time:(string_of_int t0) ~oid:1
          ; leg_json ~coin:"ETH" ~time:(string_of_int e) ~oid:2
          ])
     = Error Hd.Leg_embargoed);
  let hostile_times =
    hostile_ints
    @ [ string_of_int max_int; string_of_int min_int; "-1"; "0"; "1.0"; "1E3"; {|"x"|} ]
  in
  check
    "hostile fill times never raise and never yield a protected leg"
    (List.for_all
       (fun t ->
          let s = line [ leg_json ~coin:"BTC" ~time:t ~oid:1 ] in
          match legs_of s with
          | exception _ -> false
          | Error _ -> true
          | Ok ls ->
            List.for_all
              (fun (l : W.leg) ->
                 match int_of_string_opt l.W.time with
                 | Some n -> n < e
                 | None -> false)
              ls)
       hostile_times);
  check
    "integer times past the native range are refused, not wrapped"
    (List.for_all
       (fun t -> Result.is_error (legs_of (line [ leg_json ~coin:"BTC" ~time:t ~oid:1 ])))
       [ "99999999999999999999"; "4611686018427387904"; "9223372036854775807" ]);
  let reference =
    match legs_of full with
    | Ok l -> List.map (fun (l : W.leg) -> l.W.oid, l.W.px, l.W.sz, l.W.time) l
    | Error _ -> []
  in
  let stable = ref true in
  for _ = 1 to 50 do
    let btc = [ List.nth mixed 0; List.nth mixed 2 ]
    and other = shuffle st [ List.nth mixed 1; List.nth mixed 3 ] in
    let slots = shuffle st [ true; true; false; false ] in
    let ls, _, _ =
      List.fold_left
        (fun (acc, bs, os) is_btc ->
           match is_btc, bs, os with
           | true, b :: bt, _ -> b :: acc, bt, os
           | false, _, o :: ot -> o :: acc, bs, ot
           | _ -> acc, bs, os)
        ([], btc, other)
        slots
    in
    let ls = List.rev ls in
    match legs_of (line ls) with
    | Ok l ->
      if List.map (fun (l : W.leg) -> l.W.oid, l.W.px, l.W.sz, l.W.time) l <> reference
      then stable := false
    | Error _ -> stable := false
  done;
  check "moving other coins' legs never changes the coin's legs" !stable;
  check
    "an empty or odd coin name never raises"
    (List.for_all
       (fun coin -> no_raise (fun () -> legs_of ~coin full))
       [ ""; " "; "\""; "BTC\000"; "btc"; String.make 10_000 'B' ])
;;

(* ---- Option files ---- *)

let iso_date d =
  let y, m, dd = H.civil_of_days d in
  Printf.sprintf "%04d-%02d-%02d" y m dd
;;

let test_option_files () =
  let st = rng "handoff-options" in
  let round = ref true in
  for _ = 1 to 300 do
    let ds =
      List.init (Random.State.int st 8) (fun _ -> date 2026 4 3 + Random.State.int st 200)
    in
    let text =
      String.concat
        ""
        (List.concat_map
           (fun d ->
              (if Random.State.int st 3 = 0
               then [ pick st [ "\n"; "# note\n"; "#\n" ] ]
               else [])
              @ [ (if Random.State.bool st
                   then iso_date d
                   else String.concat "" (String.split_on_char '-' (iso_date d)))
                  ^ "\n"
                ])
           ds)
    in
    match Hd.parse_sessions text with
    | Ok got -> if List.sort compare got <> List.sort compare ds then round := false
    | Error _ -> round := false
  done;
  check "session files with comments and blank lines read back their dates" !round;
  check
    "impossible session dates are refused"
    (List.for_all
       (fun s -> Result.is_error (Hd.parse_sessions (s ^ "\n")))
       [ "2027-02-29"; "2026-13-01"; "2026-00-10"; "2026-6-10"; "2026-06-10x"; "x" ]);
  check
    "a CRLF session line is read as its date or refused, never as another date"
    (match Hd.parse_sessions "2026-06-10\r\n" with
     | Ok [ d ] -> d = date 2026 6 10
     | Ok _ -> false
     | Error _ -> true);
  let docs =
    List.init 50 (fun i ->
      Printf.sprintf "%d" (Random.State.int st 1_000_000_000 + i), iso (t0 + i))
  in
  check
    "documented retransmissions read back as recorded text"
    (Hd.parse_documented
       (String.concat "" (List.map (fun (b, t) -> b ^ "\t" ^ t ^ "\n") docs))
     = Ok docs);
  check
    "documented lines with the wrong field count are refused"
    (List.for_all
       (fun s -> Result.is_error (Hd.parse_documented s))
       [ "7\n"; "7\tA\tB\n"; "\t2026\n"; "7\t\t\n" ]);
  check
    "reuse lines with out-of-range numbers are refused"
    (List.for_all
       (fun s -> Result.is_error (Hd.parse_reuse s))
       [ "BTC\t99999999999999999999\t1\n"
       ; "BTC\t1\t99999999999999999999\n"
       ; "BTC\t1.5\t1\n"
       ; "BTC\t\t1\n"
       ; "BTC\t1\n"
       ]);
  let raised = ref 0 in
  let alphabet = "0123456789-#\t\n\r BTCx:.Z%" in
  for _ = 1 to 3000 do
    let s =
      String.init (Random.State.int st 40) (fun _ ->
        alphabet.[Random.State.int st (String.length alphabet)])
    in
    if
      not
        (no_raise (fun () -> Hd.parse_sessions s, Hd.parse_documented s, Hd.parse_reuse s))
    then incr raised
  done;
  check "3,000 noisy option files never raise" (!raised = 0)
;;

(* ---- Whole runs ---- *)

let file_of kind e = { R.kind; date = e / day_ms; hour = e mod day_ms / 3_600_000 }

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

let fill_leg ~side ~dir ~crossed ~t ~tid ~oid =
  Printf.sprintf
    {|["0xu%d",{"coin":"BTC","px":"100000.0","sz":"32.0","side":"%s","time":%d,"dir":"%s","hash":"0xh","oid":%d,"crossed":%b,"tid":%d}]|}
    oid
    side
    t
    dir
    oid
    crossed
    tid
;;

let fills ~k ~e tid =
  ( file_of R.Fills e
  , Printf.sprintf
      {|{"local_time":"%s","block_time":"%s","block_number":7,"events":[%s,%s]}|}
      (iso k)
      (iso e)
      (fill_leg ~side:"B" ~dir:"Open Long" ~crossed:true ~t:e ~tid ~oid:501)
      (fill_leg ~side:"A" ~dir:"Close Long" ~crossed:false ~t:e ~tid ~oid:502) )
;;

let episode u =
  [ book ~e:(u - 120_000) ~k:(u - 119_950) ~bid:1. ~ask:1.
  ; book ~e:(u - 65_000) ~k:(u - 61_000) ~bid:1. ~ask:0.3
  ; fills ~k:u ~e:(u - 30) 9001
  ; book ~e:(u + 4_900) ~k:(u + 5_000) ~bid:1. ~ask:0.2
  ; book ~e:(u + 10_500) ~k:(u + 11_000) ~bid:1. ~ask:0.1
  ]
;;

let days = [ date 2026 6 9; date 2026 6 10; date 2026 6 11 ]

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

let base = fixture (episode t0)

let options =
  { Hd.coin = "BTC"
  ; lag_ms = 0
  ; documented = []
  ; reuse = []
  ; candidates = days
  ; code =
      { Mf.rev = "0123456789abcdef0123456789abcdef01234567"
      ; target = ".#mmpods"
      ; dirty = false
      }
  ; license = "synthetic-adversarial"
  }
;;

(* A source whose reader counts opens and refuses any file not in [contents]. *)
let counted ?(files = Fun.id) contents =
  let opened = ref 0 in
  ( { Hd.files = files (List.map fst contents)
    ; read =
        (fun f ->
          incr opened;
          match List.assoc_opt f contents with
          | Some s -> s
          | None -> failwith "read of a file that should never be opened")
    }
  , opened )
;;

let fingerprint = function
  | Ok (o : Hd.outcome) ->
    Some
      ( Yojson.Safe.to_string o.report
      , Option.map Mf.digest o.manifest
      , Option.map Mf.render o.manifest )
  | Error _ -> None
;;

let not_ready = function
  | Ok (o : Hd.outcome) -> o.stage <> Hd.Ready_for_target_join
  | Error _ -> true
;;

let test_runs () =
  let st = rng "handoff-runs" in
  let reference = fingerprint (Hd.run options (fst (counted base))) in
  check "the base fixture produces a report" (Option.is_some reference);
  let same = ref true in
  for _ = 1 to 4 do
    let src, _ = counted ~files:(shuffle st) base in
    let o = { options with Hd.candidates = shuffle st days } in
    if fingerprint (Hd.run o src) <> reference then same := false
  done;
  check "shuffled file lists and session lists give byte-identical output" !same;
  let refused_unopened label extra =
    let src, opened = counted ~files:(fun fs -> shuffle st (extra @ fs)) base in
    check
      label
      (match Hd.run options src with
       | Error (Hd.Bad_options _) -> !opened = 0
       | _ -> false)
  in
  let hours = List.init 3 (fun _ -> Random.State.int st 24) in
  List.iter
    (fun (label, d) ->
       refused_unopened
         (label ^ " is refused before any file is read")
         (List.concat_map
            (fun hour -> [ { R.kind = pick st [ R.Fills; R.Books ]; date = d; hour } ])
            hours))
    [ "a fill or book file on the first protected day", date 2026 11 1
    ; "a file deep inside the protected window", date 2027 1 15
    ; "a file the day before the archive", date 2026 4 2
    ; "a file from 1970", 0
    ];
  refused_unopened
    "an hour of 24 is refused before any file is read"
    [ { R.kind = R.Fills; date = date 2026 6 10; hour = 24 } ];
  refused_unopened
    "a negative hour is refused before any file is read"
    [ { R.kind = R.Books; date = date 2026 6 10; hour = -1 } ];
  refused_unopened
    "a listed file named twice is refused before any file is read"
    [ fst (List.hd base) ];
  let bad_opts =
    [ { options with Hd.coin = "" }
    ; { options with Hd.lag_ms = -1 }
    ; { options with Hd.lag_ms = min_int }
    ; { options with Hd.license = " \t" }
    ; { options with Hd.code = { options.code with Mf.dirty = true } }
    ; { options with Hd.code = { options.code with Mf.target = "path:." } }
    ; { options with Hd.code = { options.code with Mf.rev = "HEAD" } }
    ]
  in
  check
    "hostile options are refused before any file is read"
    (List.for_all
       (fun o ->
          let src, opened = counted base in
          match Hd.run o src with
          | Error (Hd.Bad_options _) -> !opened = 0
          | _ -> false)
       bad_opts);
  (* Change one byte of one registered-session fill file between its two reads. *)
  let fill_files = List.filter (fun ((f : R.file), _) -> f.kind = R.Fills) base in
  let changed = ref true in
  for _ = 1 to 6 do
    let target, contents = pick st fill_files in
    let reads = ref 0 in
    let src =
      { Hd.files = List.map fst base
      ; read =
          (fun f ->
            let s = List.assoc f base in
            if f = target
            then (
              incr reads;
              if !reads < 2
              then s
              else if s = ""
              then "\n"
              else (
                let b = Bytes.of_string s in
                let i = Random.State.int st (Bytes.length b) in
                Bytes.set b i (if Bytes.get b i = 'x' then 'y' else 'x');
                Bytes.to_string b))
            else s)
      }
    in
    ignore contents;
    match Hd.run options src with
    | Error (Hd.Input_changed _) -> ()
    | _ -> changed := false
  done;
  check "a byte changed between the two reads of any fill file is caught" !changed;
  (* A protected or damaged record inside an admissible file never reaches a verdict of
     readiness, and never raises. *)
  let inject (f, l) =
    List.map (fun (f', s) -> if f' = f then f', s ^ l ^ "\n" else f', s) base
  in
  let e = H.embargo_ms in
  let protected_fill =
    ( { R.kind = R.Fills; date = date 2026 6 10; hour = 15 }
    , Printf.sprintf
        {|{"local_time":"%s","block_time":"%s","block_number":8,"events":[%s]}|}
        (iso (t0 + 3_600_000))
        (iso (t0 + 3_600_000))
        (fill_leg ~side:"B" ~dir:"Open Long" ~crossed:true ~t:e ~tid:77 ~oid:900) )
  in
  check
    "a fill timed in the protected window inside a June file is held or refused"
    (match Hd.run options (fst (counted (inject protected_fill))) with
     | exception _ -> false
     | Error _ -> true
     | Ok o ->
       o.stage <> Hd.Ready_for_target_join
       && Yojson.Safe.Util.member "witness_rejected_lines" o.report <> `Assoc []);
  let garbage = [ "{"; "\000\001"; "null"; "[]"; {|{"local_time":1}|}; "é" ] in
  check
    "damaged records in any hour file never raise and never read as ready"
    (List.for_all
       (fun g ->
          let f, _ = pick st base in
          match Hd.run options (fst (counted (inject (f, g)))) with
          | exception _ -> false
          | r -> not_ready r)
       garbage);
  check
    "a lag at max_int never raises and never reads as ready"
    (match Hd.run { options with Hd.lag_ms = max_int } (fst (counted base)) with
     | exception _ -> false
     | r -> not_ready r)
;;

let () =
  test_names ();
  test_fill_lines ();
  test_option_files ();
  test_runs ();
  finish "adv_handoff"
;;

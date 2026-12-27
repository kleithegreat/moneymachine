(* Generated hostile input for the Hyperliquid line parsers, the ISO clock and the embargo
   guard (Hl_flow_shock): truncation, byte damage, nonfinite and overflowing numbers and
   clock boundaries. Synthetic lines only. *)

open Adv
module H = Hl_flow_shock

let day = 86_400_000
let utc y m d hh mm = (H.days_of_civil y m d * day) + (((hh * 60) + mm) * 60_000)
let t0 = utc 2026 6 1 14 0

let iso t =
  let z = t / day in
  let y, m, d = H.civil_of_days z in
  let r = t - (z * day) in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d.%03d"
    y
    m
    d
    (r / 3_600_000)
    (r / 60_000 mod 60)
    (r / 1000 mod 60)
    (r mod 1000)
;;

(* Templates with one hole each, so a field can be replaced by a hostile value. *)
let mmrec
      ?(recv = string_of_int (t0 + 120))
      ?(px = {|"100.5"|})
      ?(sz = {|"2.0"|})
      ?(time = string_of_int t0)
      ?(tid = "901")
      ()
  =
  Printf.sprintf
    {|{"recv":%s,"conn":3,"msg":{"channel":"trades","data":[{"coin":"BTC","side":"B","px":%s,"sz":%s,"time":%s,"hash":"0x00","tid":%s,"users":["0xa","0xb"]}]}}|}
    recv
    px
    sz
    time
    tid
;;

let level px sz = Printf.sprintf {|{"px":%s,"sz":%s,"n":2}|} px sz

let book
      ?(local = iso (t0 + 50))
      ?(time = string_of_int t0)
      ?(bid0 = {|"100.0"|}, {|"1.5"|})
      ()
  =
  let bids =
    level (fst bid0) (snd bid0)
    :: List.init 6 (fun i -> level (Printf.sprintf {|"%d.0"|} (99 - i)) {|"1.5"|})
  in
  let asks =
    List.init 7 (fun i -> level (Printf.sprintf {|"%d.0"|} (101 + i)) {|"1.5"|})
  in
  Printf.sprintf
    {|{"time":"%s","ver_num":1,"raw":{"channel":"l2Book","data":{"coin":"BTC","time":%s,"levels":[[%s],[%s]]}}}|}
    local
    time
    (String.concat "," bids)
    (String.concat "," asks)
;;

let fill
      ?(px = {|"100.0"|})
      ?(sz = {|"0.5"|})
      ?(time = string_of_int t0)
      ?(tid = "7")
      ~side
      ~crossed
      ()
  =
  Printf.sprintf
    {|["0xuser",{"coin":"BTC","px":%s,"sz":%s,"side":"%s","time":%s,"startPosition":"0.0","dir":"Open Long","closedPnl":"0.0","hash":"0x1","oid":1,"crossed":%b,"fee":"0.01","tid":%s,"feeToken":"USDC","twapId":null}]|}
    px
    sz
    side
    time
    crossed
    tid
;;

let fills ?(local = iso (t0 + 80)) evs =
  Printf.sprintf
    {|{"local_time":"%s","block_time":"%s","block_number":1,"events":[%s]}|}
    local
    (iso (t0 + 10))
    (String.concat "," evs)
;;

let fills1 ?px ?sz ?time ?tid ?local () =
  fills
    ?local
    [ fill ?px ?sz ?time ?tid ~side:"B" ~crossed:true ()
    ; fill ?px ?sz ?time ?tid ~side:"A" ~crossed:false ()
    ]
;;

let parse = H.parse_line ~coin:"BTC"

let records_sane = function
  | Error _ -> true
  | Ok rs ->
    List.for_all
      (function
        | H.Trade t ->
          Float.is_finite t.px
          && t.px > 0.
          && Float.is_finite t.sz
          && t.sz > 0.
          && t.event_ms >= 0
        | H.Book b ->
          (* A zero-size level parses; the detector refuses such a book (bad_book). *)
          let ok (l : H.level) = Float.is_finite l.lpx && Float.is_finite l.lsz in
          Array.for_all ok b.bids && Array.for_all ok b.asks && b.bevent_ms >= 0)
      rs
;;

let nonempty = function
  | Ok (_ :: _) -> true
  | _ -> false
;;

let is_error = function
  | Error _ -> true
  | Ok _ -> false
;;

let embargoed = function
  | Error (H.Embargoed _) -> true
  | _ -> false
;;

let bases = [ "mmrec", mmrec (); "archive book", book (); "fills block", fills1 () ]

let test_baselines () =
  List.iter
    (fun (n, l) -> check (n ^ ": template parses to records") (nonempty (parse l)))
    bases
;;

(* A proper prefix of a JSON object is never a complete line: it must be refused without an
   exception, through both the parser and ingest's tally. *)
let test_truncation () =
  List.iter
    (fun (n, l) ->
       let ps = prefixes l in
       check
         (Printf.sprintf
            "%s: all %d truncations refused without raising"
            n
            (List.length ps))
         (List.for_all (fun p -> no_raise (fun () -> parse p) && is_error (parse p)) ps);
       let tally = H.new_tally () in
       let dedup = H.new_dedup () in
       check
         (n ^ ": ingest counts every truncation malformed, passes nothing")
         (List.for_all (fun p -> H.ingest ~coin:"BTC" tally ~dedup p = []) ps
          && tally.malformed + tally.ignored = List.length ps))
    bases
;;

(* Random single-byte damage: never an exception, never an insane record. *)
let test_byte_damage () =
  let st = rng "hl-parse-bytes" in
  let alphabet = {|{}[]":,0123456789.-eE+ aZn|} in
  List.iter
    (fun (n, l) ->
       let cases =
         List.init 2_000 (fun _ ->
           let b = Bytes.of_string l in
           let i = Random.State.int st (Bytes.length b) in
           match Random.State.int st 3 with
           | 0 ->
             Bytes.set b i alphabet.[Random.State.int st (String.length alphabet)];
             Bytes.to_string b
           | 1 ->
             Bytes.sub_string b 0 i ^ Bytes.sub_string b (i + 1) (Bytes.length b - i - 1)
           | _ ->
             Bytes.sub_string b 0 i ^ "\x00" ^ Bytes.sub_string b i (Bytes.length b - i))
       in
       check
         (n ^ ": 2000 random byte edits never raise or yield nonfinite/nonpositive values")
         (List.for_all
            (fun c -> no_raise (fun () -> parse c) && records_sane (parse c))
            cases))
    bases
;;

let test_hostile_numbers () =
  List.iter
    (fun v ->
       let cases =
         [ "mmrec px", mmrec ~px:v ()
         ; "mmrec sz", mmrec ~sz:v ()
         ; "book best bid px", book ~bid0:(v, {|"1.5"|}) ()
         ; "book best bid sz", book ~bid0:({|"100.0"|}, v) ()
         ; "fills px", fills1 ~px:v ()
         ; "fills sz", fills1 ~sz:v ()
         ]
       in
       List.iter
         (fun (n, l) ->
            let r = parse l in
            check
              (Printf.sprintf "%s = %s: no nonfinite/nonpositive record" n v)
              (no_raise (fun () -> parse l) && records_sane r))
         cases)
    hostile_numbers
;;

let test_hostile_ints () =
  List.iter
    (fun v ->
       let cases =
         [ "mmrec time", mmrec ~time:v ()
         ; "mmrec tid", mmrec ~tid:v ()
         ; "mmrec recv", mmrec ~recv:v ()
         ; "book time", book ~time:v ()
         ; "fills time", fills1 ~time:v ()
         ; "fills tid", fills1 ~tid:v ()
         ]
       in
       List.iter
         (fun (n, l) ->
            check
              (Printf.sprintf "%s = %s: refused" n v)
              (no_raise (fun () -> parse l) && is_error (parse l)))
         cases)
    hostile_ints
;;

let e = H.embargo_ms

let test_embargo_boundary () =
  check
    "mmrec event 1 ms before embargo with receipt before: accepted"
    (nonempty
       (parse (mmrec ~time:(string_of_int (e - 2)) ~recv:(string_of_int (e - 1)) ())));
  check
    "mmrec event at embargo: embargoed"
    (embargoed (parse (mmrec ~time:(string_of_int e) ~recv:(string_of_int (e - 1)) ())));
  check
    "mmrec receipt at embargo, event before: embargoed"
    (embargoed (parse (mmrec ~time:(string_of_int (e - 5)) ~recv:(string_of_int e) ())));
  check
    "book event at embargo: embargoed"
    (embargoed (parse (book ~local:(iso (e - 1)) ~time:(string_of_int e) ())));
  check
    "book local time at embargo, event before: embargoed"
    (embargoed (parse (book ~local:(iso e) ~time:(string_of_int (e - 5)) ())));
  check
    "book local time rounds up onto the embargo: embargoed"
    (embargoed
       (parse (book ~local:"2026-10-31T23:59:59.9991" ~time:(string_of_int (e - 5)) ())));
  check
    "fills local time rounds up onto the embargo: embargoed"
    (embargoed
       (parse
          (fills1 ~local:"2026-10-31T23:59:59.999000001" ~time:(string_of_int (e - 5)) ())));
  check
    "fills event at embargo - 1, local just before: accepted"
    (nonempty
       (parse (fills1 ~local:"2026-10-31T23:59:59.999" ~time:(string_of_int (e - 1)) ())))
;;

(* ms_of_iso: rounding up carries across seconds, days and months; invalid civil fields and
   trailing junk are refused. *)
let test_iso () =
  let eq s v = H.ms_of_iso s = v in
  let ms y m d hh mi ss f = Some (utc y m d hh mi + (ss * 1000) + f) in
  check
    "fraction rounding carries into the next day"
    (eq "2026-06-30T23:59:59.9990001Z" (ms 2026 7 1 0 0 0 0));
  check
    "fraction rounding carries into the embargo"
    (eq "2026-10-31T23:59:59.9995Z" (Some e));
  check
    "exact milliseconds do not round"
    (eq "2026-06-01T14:00:00.123000000Z" (ms 2026 6 1 14 0 0 123));
  check
    "one digit fraction is tenths"
    (eq "2026-06-01T14:00:00.5" (ms 2026 6 1 14 0 0 500));
  List.iter
    (fun s -> check (Printf.sprintf "%S refused" s) (H.ms_of_iso s = None))
    [ "2026-02-29T00:00:00Z"
    ; "2026-13-01T00:00:00Z"
    ; "2026-04-31T00:00:00Z"
    ; "2026-06-01T24:00:00Z"
    ; "2026-06-01T23:60:00Z"
    ; "2026-06-01T14:00:00.Z"
    ; "2026-06-01T14:00:00.12x"
    ; "2026-06-01T14:00:00+00:00"
    ; "2026-06-01T14:00:00ZZ"
    ; "2026-06-01T14:00"
    ; "+026-06-01T14:00:00Z"
    ; "2026-06-01T-1:00:00Z"
    ; ""
    ];
  (* Random valid instants survive the printer and parser exactly. *)
  let st = rng "hl-iso-roundtrip" in
  let lo = utc 2024 1 1 0 0
  and hi = e in
  check
    "2000 random instants round-trip through ISO text"
    (List.for_all
       (fun _ ->
          let t = lo + Random.State.full_int st (hi - lo) in
          H.ms_of_iso (iso t) = Some t && H.ms_of_iso (iso t ^ "Z") = Some t)
       (List.init 2_000 Fun.id))
;;

(* US DST edges in 2026: 2026-03-08 07:00Z and 2026-11-01 06:00Z. *)
let test_dst () =
  let spring = utc 2026 3 8 7 0
  and fall = utc 2026 11 1 6 0
  and h = 3_600_000 in
  check "1 ms before spring forward is EST" (H.et_offset_ms (spring - 1) = -5 * h);
  check "spring forward instant is EDT" (H.et_offset_ms spring = -4 * h);
  check "1 ms before fall back is EDT" (H.et_offset_ms (fall - 1) = -4 * h);
  check "fall back instant is EST" (H.et_offset_ms fall = -5 * h);
  check
    "ET day changes exactly at ET midnight across the spring edge"
    (H.et_day (utc 2026 3 9 4 0 - 1) = H.days_of_civil 2026 3 8
     && H.et_day (utc 2026 3 9 4 0) = H.days_of_civil 2026 3 9);
  check
    "ET minute of 09:30 EDT and EST"
    (H.et_minute (utc 2026 6 1 13 30) = 570 && H.et_minute (utc 2026 1 5 14 30) = 570)
;;

let () =
  test_baselines ();
  test_truncation ();
  test_byte_damage ();
  test_hostile_numbers ();
  test_hostile_ints ();
  test_embargo_boundary ();
  test_iso ();
  test_dst ();
  finish "adv_hl_parse"
;;

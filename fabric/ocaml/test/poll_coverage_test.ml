open Core

let hour_ms = 3_600_000
let base_ms = 1_700_000_000_000
let cutoff_ms = 1_793_491_200_000

(* Synthetic feed definitions matching venue/sources/datalayer.json schema,
   including Bank of Canada, Brazil central bank, and discover-style feeds. *)
let synthetic_config =
  {|{
  "user_agent": "moneymachine-synthetic-test",
  "feeds": [
    {
      "name": "boc-fx",
      "source": "boc",
      "every_h": 12,
      "url": "https://www.bankofcanada.ca/valet/observations/FXUSDCAD,FXEURCAD/json?recent=5"
    },
    {
      "name": "bcb-selic",
      "source": "bcb",
      "every_h": 12,
      "url": "https://api.bcb.gov.br/dados/serie/bcdata.sgs.11/dados/ultimos/5?formato=json"
    },
    {
      "name": "gdelt-events",
      "source": "gdelt",
      "every_h": 0.25,
      "discover": {
        "url": "https://data.gdeltproject.org/gdeltv2/lastupdate.txt",
        "pattern": "data\\.gdeltproject\\.org(/gdeltv2/\\d{14}\\.export\\.CSV\\.zip)",
        "template": "https://data.gdeltproject.org{}"
      }
    },
    {
      "name": "bls-cpi-u",
      "source": "bls",
      "every_h": 6,
      "url": "https://api.bls.gov/publicAPI/v2/timeseries/data/CUUR0000SA0",
      "auth": {
        "param": "registrationkey",
        "env": "BLS_API_KEY"
      }
    },
    {
      "name": "bis-cbpol",
      "source": "bis",
      "every_h": 24,
      "url": "https://stats.bis.org/api/v1/data/WS_CBPOL/D..?lastNObservations=5"
    }
  ]
}|}
;;

let with_temp_dir f =
  let dir =
    Filename.concat
      Filename.temp_dir_name
      (sprintf
         "mmfabric-poll-cov-%d-%f"
         (Core_unix.getpid () |> Pid.to_int)
         (Core_unix.gettimeofday ()))
  in
  Core_unix.mkdir_p dir;
  Exn.protect
    ~f:(fun () -> f dir)
    ~finally:(fun () ->
      ignore
        (Core_unix.system (sprintf "rm -rf %s" (Filename.quote dir))
         : Core_unix.Exit_or_signal.t))
;;

let run_feed_health ~config ~from_ms ~to_ms lines =
  with_temp_dir (fun dir ->
    let cfg = Filename.concat dir "feeds.json" in
    let inp = Filename.concat dir "polls.jsonl" in
    let out = Filename.concat dir "out.json" in
    Out_channel.write_all cfg ~data:config;
    Out_channel.write_all inp ~data:(String.concat ~sep:"\n" lines ^ "\n");
    let cmd =
      sprintf
        "../health/feed_health.exe --config %s --from %d --to %d < %s > %s 2>/dev/null"
        (Filename.quote cfg)
        from_ms
        to_ms
        (Filename.quote inp)
        (Filename.quote out)
    in
    let status = Core_unix.system cmd in
    let stdout = In_channel.read_all out in
    status, stdout)
;;

let poll_row
      ?(status = "200")
      ?(bytes = 128)
      ?(url = "https://example.invalid/feed")
      feed
      sent
      recv
  =
  sprintf
    {|{"feed":%S,"url":%S,"sent":%d,"recv":%d,"status":%s,"sha256":"%s","bytes":%d}|}
    feed
    url
    sent
    recv
    status
    (String.make 64 'a')
    bytes
;;

let rec member_path j = function
  | [] -> j
  | k :: ks -> member_path (Yojson.Safe.Util.member k j) ks
;;

let expect_ok ~from_ms ~to_ms lines =
  let status, stdout = run_feed_health ~config:synthetic_config ~from_ms ~to_ms lines in
  assert (Result.is_ok status);
  stdout, Yojson.Safe.from_string stdout
;;

let%test_unit "empty 200 and index-only responses are distinguished from usable payloads" =
  let from_ms = base_ms in
  let to_ms = base_ms + (24 * hour_ms) in
  let lines =
    [ (* Bank of Canada: slot 0 returns HTTP 200 with 0 bytes (empty), slot 1 returns 512 bytes. *)
      poll_row ~status:"200" ~bytes:0 "boc-fx" (from_ms + 1_000) (from_ms + 1_250)
    ; poll_row
        ~status:"200"
        ~bytes:512
        "boc-fx"
        (from_ms + (12 * hour_ms) + 1_000)
        (from_ms + (12 * hour_ms) + 1_500)
      (* Index path for a non-discover feed must be rejected as unknown. *)
    ; poll_row ~status:"200" ~bytes:64 "boc-fx/index" (from_ms + 2_000) (from_ms + 2_100)
      (* GDELT discover feed: index 200s + payload 404 + payload empty 200 + one real payload 200. *)
    ; poll_row ~status:"200" ~bytes:96 "gdelt-events/index" (from_ms + 100) (from_ms + 200)
    ; poll_row ~status:"404" ~bytes:12 "gdelt-events" (from_ms + 300) (from_ms + 400)
    ; poll_row
        ~status:"200"
        ~bytes:96
        "gdelt-events/index"
        (from_ms + (hour_ms / 4) + 100)
        (from_ms + (hour_ms / 4) + 200)
    ; poll_row
        ~status:"200"
        ~bytes:0
        "gdelt-events"
        (from_ms + (hour_ms / 4) + 300)
        (from_ms + (hour_ms / 4) + 450)
    ; poll_row
        ~status:"200"
        ~bytes:96
        "gdelt-events/index"
        (from_ms + (hour_ms / 2) + 100)
        (from_ms + (hour_ms / 2) + 200)
    ; poll_row
        ~status:"200"
        ~bytes:4096
        "gdelt-events"
        (from_ms + (hour_ms / 2) + 300)
        (from_ms + (hour_ms / 2) + 900)
      (* Negative bytes field must be counted as malformed, not a valid receipt. *)
    ; poll_row ~status:"200" ~bytes:(-1) "bcb-selic" (from_ms + 500) (from_ms + 600)
    ]
  in
  let _, j = expect_ok ~from_ms ~to_ms lines in
  let is path expected = assert (Poly.equal (member_path j path) expected) in
  is [ "unknown_feed_rows" ] (`Int 1);
  is [ "input"; "malformed" ] (`Int 1);
  is [ "feeds"; "boc-fx"; "rows" ] (`Int 2);
  is [ "feeds"; "boc-fx"; "empty_200_rows" ] (`Int 1);
  is [ "feeds"; "boc-fx"; "attempt_coverage"; "covered_slots" ] (`Int 2);
  is [ "feeds"; "boc-fx"; "attempt_coverage"; "bp" ] (`Int 10_000);
  is [ "feeds"; "boc-fx"; "payload_200_coverage"; "covered_slots" ] (`Int 1);
  is [ "feeds"; "boc-fx"; "payload_200_coverage"; "bp" ] (`Int 5_000);
  is
    [ "feeds"; "boc-fx"; "last_payload_200_ms" ]
    (`Int (from_ms + (12 * hour_ms) + 1_500));
  is [ "feeds"; "gdelt-events"; "rows" ] (`Int 6);
  is [ "feeds"; "gdelt-events"; "index_rows" ] (`Int 3);
  is [ "feeds"; "gdelt-events"; "empty_200_rows" ] (`Int 1);
  is [ "feeds"; "gdelt-events"; "http_errors" ] (`Int 1);
  is [ "feeds"; "gdelt-events"; "attempt_coverage"; "covered_slots" ] (`Int 3);
  is [ "feeds"; "gdelt-events"; "payload_200_coverage"; "covered_slots" ] (`Int 1);
  is
    [ "feeds"; "gdelt-events"; "last_payload_200_ms" ]
    (`Int (from_ms + (hour_ms / 2) + 900));
  is [ "feeds"; "bis-cbpol"; "missing" ] (`Bool true);
  is [ "feeds"; "bis-cbpol"; "last_payload_200_ms" ] `Null
;;

let%test_unit "duplicates, non-200 errors, transport errors, and out-of-order streams" =
  let from_ms = base_ms in
  let to_ms = base_ms + (24 * hour_ms) in
  let t_slot0 = from_ms + 5_000 in
  let t_slot1 = from_ms + (12 * hour_ms) + 5_000 in
  let lines =
    [ (* Out-of-order chronological arrival: slot 1 before slot 0. *)
      poll_row ~status:"503" ~bytes:32 "bcb-selic" t_slot1 (t_slot1 + 1_000)
    ; poll_row ~status:"null" ~bytes:40 "bcb-selic" (t_slot1 + 60_000) (t_slot1 + 120_000)
    ; poll_row ~status:"204" ~bytes:0 "bcb-selic" (t_slot1 + 180_000) (t_slot1 + 180_200)
    ; poll_row ~status:"200" ~bytes:200 "bcb-selic" t_slot0 (t_slot0 + 300)
      (* Exact duplicate of slot 0 receipt must not inflate rows or latency samples. *)
    ; poll_row ~status:"200" ~bytes:200 "bcb-selic" t_slot0 (t_slot0 + 300)
      (* Second distinct 200 in slot 0 adds a row but still covers only slot 0. *)
    ; poll_row ~status:"200" ~bytes:204 "bcb-selic" (t_slot0 + 60_000) (t_slot0 + 60_500)
      (* Inverted per-row clock (recv < sent) is rejected into malformed_clock. *)
    ; poll_row ~status:"200" ~bytes:100 "bcb-selic" (t_slot0 + 10_000) (t_slot0 + 9_000)
      (* Out-of-window rows (before from_ms and recv >= to_ms) are ignored. *)
    ; poll_row ~status:"200" ~bytes:100 "bcb-selic" (from_ms - 1) (from_ms + 10)
    ; poll_row ~status:"200" ~bytes:100 "bcb-selic" (to_ms - 10) to_ms
      (* Auth query parameter in URL must never leak into output. *)
    ; poll_row
        ~url:"https://api.bls.gov/publicAPI/v2/data?registrationkey=TOPSECRETKEY"
        ~status:"429"
        ~bytes:15
        "bls-cpi-u"
        (from_ms + 1_000)
        (from_ms + 1_400)
    ]
  in
  let out_fwd, j = expect_ok ~from_ms ~to_ms lines in
  let out_rev, _ = expect_ok ~from_ms ~to_ms (List.rev lines) in
  assert (String.equal out_fwd out_rev);
  assert (not (String.is_substring out_fwd ~substring:"TOPSECRETKEY"));
  let is path expected = assert (Poly.equal (member_path j path) expected) in
  is [ "input"; "malformed_clock" ] (`Int 1);
  is [ "input"; "out_of_range" ] (`Int 2);
  is [ "feeds"; "bcb-selic"; "rows" ] (`Int 5);
  is [ "feeds"; "bcb-selic"; "duplicates" ] (`Int 1);
  is [ "feeds"; "bcb-selic"; "http_errors" ] (`Int 1);
  is [ "feeds"; "bcb-selic"; "transport_failures" ] (`Int 1);
  is [ "feeds"; "bcb-selic"; "malformed_clock" ] (`Int 1);
  is [ "feeds"; "bcb-selic"; "attempt_coverage"; "covered_slots" ] (`Int 2);
  is [ "feeds"; "bcb-selic"; "payload_200_coverage"; "covered_slots" ] (`Int 1);
  is [ "feeds"; "bcb-selic"; "last_poll_ms" ] (`Int (t_slot1 + 180_000));
  is [ "feeds"; "bcb-selic"; "last_payload_200_ms" ] (`Int (t_slot0 + 60_500));
  is [ "feeds"; "bcb-selic"; "latency_ms"; "n" ] (`Int 5);
  is [ "feeds"; "bcb-selic"; "latency_ms"; "min" ] (`Int 200);
  is [ "feeds"; "bcb-selic"; "latency_ms"; "max" ] (`Int 60_000);
  is [ "feeds"; "bls-cpi-u"; "http_errors" ] (`Int 1);
  is [ "feeds"; "bls-cpi-u"; "payload_200_coverage"; "covered_slots" ] (`Int 0)
;;

let%test_unit "gap window boundaries and protected forward cutoff" =
  (* 48h window over 12h period (boc-fx & bcb-selic): gap threshold is strictly > 18h. *)
  let from_ms = base_ms in
  let to_ms = base_ms + (48 * hour_ms) in
  let lines =
    [ (* boc-fx: leading gap 10h, interior gap exactly 18h (= 1.5 * 12h -> NOT a gap),
         trailing staleness 20h (> 18h -> 1 gap). *)
      poll_row "boc-fx" (from_ms + (10 * hour_ms)) (from_ms + (10 * hour_ms) + 100)
    ; poll_row "boc-fx" (from_ms + (28 * hour_ms)) (from_ms + (28 * hour_ms) + 100)
      (* bcb-selic: leading gap 10h, interior gap 18h + 1ms (> 18h -> gap!),
         second poll at 40h (12h - 1ms gap), trailing staleness 8h -> exactly 1 gap. *)
    ; poll_row "bcb-selic" (from_ms + (10 * hour_ms)) (from_ms + (10 * hour_ms) + 100)
    ; poll_row "bcb-selic" (from_ms + (28 * hour_ms) + 1) (from_ms + (28 * hour_ms) + 101)
    ; poll_row "bcb-selic" (from_ms + (40 * hour_ms)) (from_ms + (40 * hour_ms) + 100)
    ]
  in
  let _, j = expect_ok ~from_ms ~to_ms lines in
  let is path expected = assert (Poly.equal (member_path j path) expected) in
  is [ "feeds"; "boc-fx"; "leading_gap_ms" ] (`Int (10 * hour_ms));
  is [ "feeds"; "boc-fx"; "staleness_at_end_ms" ] (`Int (20 * hour_ms));
  is [ "feeds"; "boc-fx"; "max_gap_ms" ] (`Int (20 * hour_ms));
  is [ "feeds"; "boc-fx"; "gaps" ] (`Int 1);
  is [ "feeds"; "bcb-selic"; "leading_gap_ms" ] (`Int (10 * hour_ms));
  is [ "feeds"; "bcb-selic"; "staleness_at_end_ms" ] (`Int (8 * hour_ms));
  is [ "feeds"; "bcb-selic"; "max_gap_ms" ] (`Int ((18 * hour_ms) + 1));
  is [ "feeds"; "bcb-selic"; "gaps" ] (`Int 1);
  (* Missing 24h feed has full 48h gap. *)
  is [ "feeds"; "bis-cbpol"; "leading_gap_ms" ] (`Int (48 * hour_ms));
  is [ "feeds"; "bis-cbpol"; "staleness_at_end_ms" ] (`Int (48 * hour_ms));
  is [ "feeds"; "bis-cbpol"; "max_gap_ms" ] (`Int (48 * hour_ms));
  is [ "feeds"; "bis-cbpol"; "gaps" ] (`Int 1);
  (* Protected forward window cutoff must reject --to > 2026-11-01T00:00:00Z. *)
  let bad_status, _ =
    run_feed_health
      ~config:synthetic_config
      ~from_ms:(cutoff_ms - 10)
      ~to_ms:(cutoff_ms + 1)
      []
  in
  assert (Result.is_error bad_status)
;;

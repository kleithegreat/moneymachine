(* Synthetic Pod E plumbing check, not a trading result. Real Mmfabric CAS
   and PIT, and the OCaml ledger. *)
module Cas = Mmfabric.Cas
open Ledger
open Mmfabric.Pit

let get = function
  | Ok x -> x
  | Error e -> failwith (error_to_string e)
;;

let ok = function
  | Ok x -> x
  | Error m -> failwith m
;;

let check label cond = if not cond then failwith ("fabric-smoke: " ^ label)
let time_of_ms ms = ok (Time.of_unix_us (ms * 1000))
let decision = Time.to_unix_us (ok (Time.of_iso "2026-01-01T12:00:00Z")) / 1000
let horizon = decision + 60_000
let pod_id = "imbalance-smoke"

(* One invented mmrec l2Book envelope. *)
let frame ~event ~recv ~mid ~bid ~ask =
  Printf.sprintf
    {|{"recv":%d,"conn":0,"msg":{"channel":"l2Book","data":{"coin":"SYN","time":%d,"levels":[[{"px":"%d","sz":"%d"}],[{"px":"%d","sz":"%d"}]]}}}
|}
    recv
    event
    (mid - 1)
    bid
    (mid + 1)
    ask
;;

type row =
  { obs : obs
  ; value : float
  ; raw_hash : string
  }

(* Store the raw frame first, then decode rows citing its digest. Receipt time
   (recv) is the knowledge time; the exchange timestamp is the event time. *)
let ingest ~root ~next ~source raw =
  let record = ok (Cas.put ~root raw) in
  let open Yojson.Safe.Util in
  let env = Yojson.Safe.from_string raw in
  let data = env |> member "msg" |> member "data" in
  let top side = List.nth (data |> member "levels" |> to_list) side |> index 0 in
  let num side field = float_of_string (top side |> member field |> to_string) in
  let event_time = data |> member "time" |> to_int in
  let known_at = env |> member "recv" |> to_int in
  let row (metric, value) =
    incr next;
    let key = { entity = "SYN"; source; metric; event_time; polarity = Obs } in
    let state, quality, license = Original, 100, "synthetic" in
    let obs =
      { key; known_at; revision_id = 0; obs_id = !next; state; quality; license }
    in
    { obs; value; raw_hash = record.Cas.sha256 }
  in
  let mid = (num 0 "px" +. num 1 "px") /. 2.0 in
  ( List.map row [ "mid_px", mid; "top_bid_sz", num 0 "sz"; "top_ask_sz", num 1 "sz" ]
  , record.Cas.sha256 )
;;

let view =
  { allowed_sources = Some [ "synthetic" ]
  ; allowed_licenses = Some [ "synthetic" ]
  ; min_quality = 0
  ; polarity_filter = Some Obs
  }
;;

let row_of rows (o : obs) = List.find (fun r -> r.obs.obs_id = o.obs_id) rows

(* Newest admitted row with event_time <= as_of, received by as_of. *)
let latest ?(view = view) rows ~as_of metric =
  let pick r = if r.obs.key.metric = metric then Some r.obs else None in
  let found = asof_match (List.filter_map pick rows) view ~as_of ~left_event_time:as_of in
  let r = row_of rows (Option.get found) in
  r.value, r.raw_hash
;;

let run root =
  let next = ref 0 in
  let put source ~event ~recv ~mid ~bid ~ask =
    let raw = frame ~event ~recv ~mid ~bid ~ask in
    let rows, digest = ingest ~root ~next ~source raw in
    rows, digest, raw
  in
  let sample, sample_hash, sample_raw =
    put "synthetic" ~event:(decision - 1000) ~recv:(decision - 900) ~mid:100 ~bid:3 ~ask:1
  in
  let late, _, _ =
    put "synthetic" ~event:(decision - 500) ~recv:(decision + 400) ~mid:90 ~bid:1 ~ask:9
  in
  let foreign, foreign_hash, _ =
    put "foreign" ~event:(decision - 200) ~recv:(decision - 100) ~mid:200 ~bid:9 ~ask:1
  in
  let rows = sample @ late @ foreign in
  let at ?view metric as_of = fst (latest ?view rows ~as_of metric) in
  (* Receipt isolation: neither the late receipt nor the foreign source is visible. *)
  let mid0, cited = latest rows ~as_of:decision "mid_px" in
  check "decision sees the received frame" (cited = sample_hash && mid0 = 100.0);
  check "negative late control" (at "mid_px" (decision + 399) = 100.0);
  check "positive late control" (at "mid_px" (decision + 400) = 90.0);
  let open_view = { view with allowed_sources = None } in
  check "view excludes the foreign source" (at ~view:open_view "mid_px" decision = 200.0);
  let bid = at "top_bid_sz" decision
  and ask = at "top_ask_sz" decision in
  let p_up = bid /. (bid +. ask) in
  (* Register the typed forecast before any settlement frame exists. *)
  let now = ref (time_of_ms decision) in
  let path = Filename.concat root "simulation.sqlite" in
  let ledger = get (open_ledger (Simulation (fun () -> !now)) path) in
  let citation = `Assoc [ "raw_hash", `String cited; "license", `String "synthetic" ] in
  let entry =
    forecast
      ~pod_id
      ~entity_id:"SYN"
      ~target_event:"mid higher in 60s"
      ~horizon_end:(time_of_ms horizon)
      ~prob_estimate:p_up
      ~rationale_citations:[ citation ]
      ()
    |> submit_forecast ledger
    |> get
  in
  let forecast_id = entry.forecast_id in
  check "stored entry hash" (entry.prev_hash = genesis_hash && get (verify_chain ledger));
  check "open before resolution" ((get (score_summary ledger)).resolved_count = 0);
  now := time_of_ms (decision + 30_000);
  (match resolve_forecast ledger ~forecast_id ~outcome:1 ~evidence_hash:cited with
   | Error Resolution_window -> ()
   | _ -> failwith "fabric-smoke: resolution before horizon accepted");
  let settle, settle_hash, settle_raw =
    put "synthetic" ~event:horizon ~recv:(horizon + 100) ~mid:102 ~bid:1 ~ask:3
  in
  let obs_rows = List.map (fun r -> r.obs) (rows @ settle) in
  let source, metric, polarity = "synthetic", "mid_px", Obs in
  let key = { entity = "SYN"; source; metric; event_time = horizon; polarity } in
  check
    "settlement unseen early"
    (pit_latest obs_rows view ~as_of:(horizon + 99) key = None);
  now := time_of_ms (horizon + 100);
  let s =
    row_of settle (Option.get (pit_latest obs_rows view ~as_of:(horizon + 100) key))
  in
  check
    "settlement evidence"
    (s.raw_hash = settle_hash
     && Cas.sha256_hex settle_raw = sha256_hex settle_raw
     && ok (Cas.get ~root s.raw_hash) = settle_raw
     && Cas.verify ~root s.raw_hash);
  let outcome = Bool.to_int (s.value > mid0) in
  get (resolve_forecast ledger ~forecast_id ~outcome ~evidence_hash:s.raw_hash);
  let again = resolve_forecast ledger ~forecast_id ~outcome:0 ~evidence_hash:s.raw_hash in
  check "single resolution" (Result.is_error again);
  let stored = ref [] in
  let db = Sqlite3.db_open ~mode:`READONLY path in
  let cb r = stored := r.(0) :: !stored in
  Fun.protect
    ~finally:(fun () -> ignore (Sqlite3.db_close db))
    (fun () ->
       Sqlite3.Rc.check
         (Sqlite3.exec_no_headers db ~cb "SELECT evidence_hash FROM resolutions"));
  check "stored evidence hash" (!stored = [ Some s.raw_hash ]);
  (* Hash controls: a swapped blob is rejected, an identical put deduplicates. *)
  let blob digest = ok (Cas.path_for ~root ~digest) in
  let bytes = In_channel.with_open_bin (blob sample_hash) In_channel.input_all in
  Out_channel.with_open_bin (blob foreign_hash) (fun oc -> output_string oc bytes);
  check "tampered blob rejected" (not (Cas.verify ~root foreign_hash));
  check "deduplicated put" (ok (Cas.put ~root sample_raw)).Cas.existed;
  check "chain verifies" (get (verify_chain ledger));
  let sum = get (score_summary ~pod_id ledger) in
  let brier = (p_up -. float_of_int outcome) ** 2.0 in
  check "positive outcome" (outcome = 1 && brier = 0.0625 && sum.simulation);
  check "scores" (sum.resolved_count = 1 && sum.mean_brier = Some brier);
  let opt = Option.fold ~none:`Null ~some:(fun f -> `Float f) in
  [ "fixture", `String "synthetic"
  ; "simulation", `Bool sum.simulation
  ; "excluded_count", `Int sum.excluded_count
  ; "p_up", `Float p_up
  ; "outcome", `Int outcome
  ; "constant_half_brier", `Float ((0.5 -. float_of_int outcome) ** 2.0)
  ; "total_forecasts", `Int sum.total_forecasts
  ; "resolved_count", `Int sum.resolved_count
  ; "mean_brier", opt sum.mean_brier
  ; "mean_log_loss", opt sum.mean_log_loss
  ]
  |> fun fields -> print_endline (Yojson.Safe.pretty_to_string (`Assoc fields))
;;

let rec remove path =
  if Sys.is_directory path
  then (
    Array.iter (fun f -> remove (Filename.concat path f)) (Sys.readdir path);
    Sys.rmdir path)
  else Sys.remove path
;;

let () =
  let dir = Filename.temp_dir "fabric-smoke" "" in
  Fun.protect ~finally:(fun () -> remove dir) (fun () -> run dir)
;;

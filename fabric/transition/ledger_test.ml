(* Synthetic-only checks for fabric/transition/ledger.ml.

   Usage: ledger_test.exe [OUTPUT_DB]

   OUTPUT_DB must not exist yet. It receives the frozen fixture database (one forecast
   and one resolution, plus failed transitions that must leave no trace) so it can be
   compared externally with fabric/ledger.py run on the same inputs:
     ForecastLedger(path, clock=fixed) with clock 2020-01-01T00:00:00Z
     submit_forecast(forecast_id="fixture-0001", pod_id="pod_fixture",
       entity_id="ent_fixture", target_event="EVENT_FIXTURE",
       horizon_end="2020-06-30T00:00:00Z", prob_estimate=0.75, crowd_baseline=0.5,
       rationale_citations=[])
     clock 2020-07-01T00:00:00Z; resolve_forecast("fixture-0001", 1, "AB" * 32)
   All other databases are created in a private temp directory and removed afterwards. *)

open Ledger

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let get what = function
  | Ok v -> v
  | Error e -> failwith (what ^ ": " ^ error_to_string e)
;;

let time s =
  match Time.of_iso s with
  | Ok t -> t
  | Error m -> failwith m
;;

let shift t us =
  match Time.add_us t us with
  | Ok t -> t
  | Error m -> failwith m
;;

let day_us = 86_400_000_000

let expect name pred = function
  | Ok _ -> check (name ^ " (unexpectedly succeeded)") false
  | Error e ->
    check (if pred e then name else name ^ " (got: " ^ error_to_string e ^ ")") (pred e)
;;

let contains s sub =
  let n = String.length s
  and m = String.length sub in
  let rec go i = i + m <= n && (String.sub s i m = sub || go (i + 1)) in
  go 0
;;

let with_raw path f =
  let db = Sqlite3.db_open path in
  Fun.protect ~finally:(fun () -> ignore (Sqlite3.db_close db)) (fun () -> f db)
;;

let raw_exec path sql =
  with_raw path (fun db ->
    match Sqlite3.exec db sql with
    | Sqlite3.Rc.OK -> Ok ()
    | _ -> Error (Sqlite3.errmsg db))
;;

let dump path table =
  with_raw path (fun db ->
    let rows = ref [] in
    let rc =
      Sqlite3.exec_no_headers
        db
        ~cb:(fun row -> rows := Array.to_list row :: !rows)
        ("SELECT * FROM " ^ table ^ " ORDER BY rowid")
    in
    if rc <> Sqlite3.Rc.OK then failwith (Sqlite3.errmsg db);
    List.rev !rows)
;;

let sim now = Simulation (fun () -> !now)

let simple
      ?forecast_id
      ?crowd_baseline
      ?(pod_id = "pod")
      ?(prob = 0.5)
      ?(citations = [])
      horizon_end
  =
  forecast
    ?forecast_id
    ?crowd_baseline
    ~pod_id
    ~entity_id:"e"
    ~target_event:"event"
    ~horizon_end
    ~prob_estimate:prob
    ~rationale_citations:citations
    ()
;;

let hex64 pair = String.concat "" (List.init 32 (fun _ -> pair))

(* The exact Python json.dumps(sort_keys=True, separators=(",", ":")) payload. *)
let fixture_payload =
  {|{"crowd_baseline":0.5,"entity_id":"ent_fixture","forecast_id":"fixture-0001","horizon_end":"2020-06-30T00:00:00+00:00","pod_id":"pod_fixture","prev_hash":"|}
  ^ genesis_hash
  ^ {|","prob_estimate":0.75,"rationale_citations":[],"submitted_at":"2020-01-01T00:00:00+00:00","target_event":"EVENT_FIXTURE"}|}
;;

let fixture_test path =
  let now = ref (time "2020-01-01T00:00:00Z") in
  let ledger = get "open fixture" (open_ledger (sim now) path) in
  let e =
    get
      "submit fixture"
      (submit_forecast
         ledger
         (forecast
            ~crowd_baseline:0.5
            ~forecast_id:"fixture-0001"
            ~pod_id:"pod_fixture"
            ~entity_id:"ent_fixture"
            ~target_event:"EVENT_FIXTURE"
            ~horizon_end:(time "2020-06-30T00:00:00Z")
            ~prob_estimate:0.75
            ~rationale_citations:[]
            ()))
  in
  let payload =
    get
      "fixture payload"
      (hash_payload
         ~forecast_id:e.forecast_id
         ~pod_id:e.pod_id
         ~submitted_at:e.submitted_at
         ~entity_id:e.entity_id
         ~target_event:e.target_event
         ~horizon_end:e.horizon_end
         ~prob_estimate:e.prob_estimate
         ~crowd_baseline:e.crowd_baseline
         ~rationale_json:"[]"
         ~prev_hash:e.prev_hash)
  in
  check "fixture payload equals the Python canonical JSON" (payload = fixture_payload);
  check "fixture entry_hash = sha256(payload)" (e.entry_hash = sha256_hex fixture_payload);
  check
    "entry hash from fabric.ledger.ForecastLedger"
    (e.entry_hash = "b45f07f8bc61073111a3748ebcbec826d4b83894493d0846427d8287bac954d0");
  check "fixture chained from genesis" (e.seq = 1 && e.prev_hash = genesis_hash);
  now := time "2020-07-01T00:00:00Z";
  get
    "resolve fixture"
    (resolve_forecast
       ledger
       ~forecast_id:"fixture-0001"
       ~outcome:1
       ~evidence_hash:(hex64 "AB"));
  Printf.printf "fixture db=%s entry_hash=%s\n%!" path e.entry_hash;
  let s x = Some x in
  check
    "fixture forecast row"
    (dump path "forecasts"
     = [ [ s "1"
         ; s "fixture-0001"
         ; s "pod_fixture"
         ; s "2020-01-01T00:00:00+00:00"
         ; s "ent_fixture"
         ; s "EVENT_FIXTURE"
         ; s "2020-06-30T00:00:00+00:00"
         ; s "0.75"
         ; s "0.5"
         ; s "[]"
         ; s genesis_hash
         ; s e.entry_hash
         ]
       ]);
  check
    "fixture resolution row (evidence lowercased)"
    (dump path "resolutions"
     = [ [ s "1"; s "fixture-0001"; s "2020-07-01T00:00:00+00:00"; s "1"; s (hex64 "ab") ]
       ]);
  check
    "fixture origin is simulation without legacy rows"
    (dump path "ledger_origin" = [ [ s "1"; s "1"; s "0" ] ]);
  let snapshot () =
    List.map
      (dump path)
      [ "forecasts"; "resolutions"; "ledger_origin"; "sqlite_sequence" ]
  in
  let before = snapshot () in
  let later = time "2021-01-01T00:00:00Z" in
  let is_constraint = function
    | Constraint _ -> true
    | _ -> false
  in
  let is_unsupported = function
    | Unsupported _ -> true
    | _ -> false
  in
  let is_bad_prob = function
    | Bad_probability _ -> true
    | _ -> false
  in
  (* Failed transitions: each must roll back and leave the fixture rows untouched. *)
  expect
    "duplicate forecast_id rejected"
    is_constraint
    (submit_forecast ledger (simple ~forecast_id:"fixture-0001" later));
  now := time "2020-06-01T00:00:00Z";
  expect
    "backdated simulation clock rejected"
    (( = ) Clock_backwards)
    (submit_forecast ledger (simple later));
  expect
    "backdated resolution clock rejected"
    (( = ) Clock_backwards)
    (resolve_forecast
       ledger
       ~forecast_id:"fixture-0001"
       ~outcome:0
       ~evidence_hash:(hex64 "cd"));
  now := time "2020-07-01T00:00:00Z";
  expect
    "horizon equal to submission rejected"
    (( = ) Horizon_not_after_submission)
    (submit_forecast ledger (simple !now));
  expect
    "past horizon rejected"
    (( = ) Horizon_not_after_submission)
    (submit_forecast ledger (simple (time "2020-01-02T00:00:00Z")));
  expect
    "duplicate resolution rejected"
    is_constraint
    (resolve_forecast
       ledger
       ~forecast_id:"fixture-0001"
       ~outcome:0
       ~evidence_hash:(hex64 "cd"));
  expect
    "unknown forecast rejected"
    (( = ) Unknown_forecast)
    (resolve_forecast
       ledger
       ~forecast_id:"missing"
       ~outcome:1
       ~evidence_hash:(hex64 "cd"));
  expect
    "malformed evidence rejected"
    (( = ) Bad_evidence_hash)
    (resolve_forecast ledger ~forecast_id:"fixture-0001" ~outcome:1 ~evidence_hash:"xyz");
  expect
    "non-binary outcome rejected"
    (function
      | Bad_outcome 2 -> true
      | _ -> false)
    (resolve_forecast
       ledger
       ~forecast_id:"fixture-0001"
       ~outcome:2
       ~evidence_hash:(hex64 "cd"));
  List.iter
    (fun p ->
       expect
         (Printf.sprintf "prob %g rejected" p)
         is_bad_prob
         (submit_forecast ledger (simple ~prob:p later)))
    [ -0.1; 1.5; Float.nan ];
  expect
    "crowd_baseline out of range rejected"
    is_bad_prob
    (submit_forecast ledger (simple ~crowd_baseline:2.0 later));
  expect
    "exponent-notation float unsupported"
    is_unsupported
    (submit_forecast ledger (simple ~prob:1e-5 later));
  expect
    "negative zero unsupported"
    is_unsupported
    (submit_forecast ledger (simple ~prob:(-0.0) later));
  expect
    "non-ASCII text unsupported"
    is_unsupported
    (submit_forecast ledger (simple ~pod_id:"p\xc3\xa9" later));
  expect
    "non-object citation unsupported"
    is_unsupported
    (submit_forecast ledger (simple ~citations:[ `String "d1" ] later));
  expect
    "duplicate citation key unsupported"
    is_unsupported
    (submit_forecast
       ledger
       (simple ~citations:[ `Assoc [ "k", `Int 1; "k", `Int 2 ] ] later));
  expect
    "out-of-range int literal unsupported"
    is_unsupported
    (submit_forecast
       ledger
       (simple
          ~citations:[ `Assoc [ "n", `Intlit "123456789012345678901234567890" ] ]
          later));
  expect
    "live mode refused on simulation db"
    (( = ) Separate_databases)
    (open_ledger Live path);
  List.iter
    (fun (sql, needle) ->
       check
         ("raw write blocked: " ^ needle)
         (match raw_exec path sql with
          | Error m -> contains m needle
          | Ok () -> false))
    [ "UPDATE forecasts SET prob_estimate = 0.9", "UPDATE on forecasts forbidden"
    ; "DELETE FROM forecasts", "DELETE on forecasts forbidden"
    ; "UPDATE resolutions SET outcome = 0", "UPDATE on resolutions forbidden"
    ; "DELETE FROM resolutions", "DELETE on resolutions forbidden"
    ];
  check "failed transitions left fixture rows intact" (snapshot () = before);
  check "fixture chain verifies" (verify_chain ledger = Ok true);
  check "fixture count unchanged" (count_forecasts ledger = Ok 1)
;;

let scoring_test path =
  let now = ref (time "2025-01-10T00:00:00Z") in
  let ledger = get "open scoring" (open_ledger (sim now) path) in
  let f1 =
    get
      "submit f1"
      (submit_forecast
         ledger
         (forecast
            ~crowd_baseline:0.5
            ~pod_id:"pod_a"
            ~entity_id:"ent_1"
            ~target_event:"APPROVED_2025"
            ~horizon_end:(time "2025-12-31T00:00:00Z")
            ~prob_estimate:0.8
            ~rationale_citations:
              [ `Assoc [ "raw_hash", `String "abc"; "doc_id", `String "d1" ] ]
            ()))
  in
  now := shift !now day_us;
  let f2 =
    get
      "submit f2"
      (submit_forecast
         ledger
         (forecast
            ~crowd_baseline:0.4
            ~pod_id:"pod_a"
            ~entity_id:"ent_2"
            ~target_event:"HIKE_Q2"
            ~horizon_end:(time "2025-06-30T00:00:00Z")
            ~prob_estimate:0.2
            ~rationale_citations:[ `Assoc [ "doc_id", `String "d2" ] ]
            ()))
  in
  check "first entry links to genesis" (f1.prev_hash = genesis_hash);
  check "second entry links to first" (f2.prev_hash = f1.entry_hash);
  check "two-entry chain verifies" (verify_chain ledger = Ok true);
  check
    "citations stored as canonical JSON"
    (List.map (fun r -> List.nth r 9) (dump path "forecasts")
     = [ Some {|[{"doc_id":"d1","raw_hash":"abc"}]|}; Some {|[{"doc_id":"d2"}]|} ]);
  now := time "2025-06-30T00:00:00Z";
  get
    "resolve f2"
    (resolve_forecast
       ledger
       ~forecast_id:f2.forecast_id
       ~outcome:0
       ~evidence_hash:(sha256_hex "second"));
  now := time "2025-12-31T01:00:00Z";
  get
    "resolve f1"
    (resolve_forecast
       ledger
       ~forecast_id:f1.forecast_id
       ~outcome:1
       ~evidence_hash:(sha256_hex "first"));
  let s = get "score summary" (score_summary ~pod_id:"pod_a" ledger) in
  let approx v x =
    match v with
    | Some y -> Float.abs (y -. x) < 1e-12
    | None -> false
  in
  check
    "score summary matches the Python test"
    (s.simulation
     && s.resolved_count = 2
     && approx s.mean_brier 0.04
     && approx s.crowd_mean_brier 0.205
     && approx s.brier_skill_vs_crowd (1.0 -. (0.04 /. 0.205)));
  check
    "tamper setup"
    (raw_exec path "DROP TRIGGER forecasts_no_update" = Ok ()
     && raw_exec path "UPDATE forecasts SET prob_estimate = 0.55 WHERE seq = 1" = Ok ());
  check "tampering detected by verify_chain" (verify_chain ledger = Ok false)
;;

let boundary_test path =
  let now = ref (time "2025-01-01T00:00:00Z") in
  let ledger = get "open boundaries" (open_ledger (sim now) path) in
  let submit h = submit_forecast ledger (simple h) in
  List.iter
    (fun h ->
       expect
         "horizon must be strictly after submission"
         (( = ) Horizon_not_after_submission)
         (submit h))
    [ shift !now (-1); !now ];
  let fid = (get "boundary submit" (submit (shift !now 1))).forecast_id in
  let evidence = sha256_hex "settlement" in
  let resolve ?(outcome = 1) ev =
    resolve_forecast ledger ~forecast_id:fid ~outcome ~evidence_hash:ev
  in
  expect "resolution before horizon rejected" (( = ) Resolution_window) (resolve evidence);
  now := shift !now 1;
  List.iter
    (fun bad ->
       expect "malformed SHA-256 rejected" (( = ) Bad_evidence_hash) (resolve bad))
    [ ""; String.make 63 'a'; String.make 64 'z'; evidence ^ "\n" ];
  get "boundary resolve" (resolve evidence);
  expect
    "second resolution is an integrity error"
    (function
      | Constraint _ -> true
      | _ -> false)
    (resolve ~outcome:0 evidence);
  check
    "one trusted settlement"
    (Result.map (fun s -> s.resolved_count) (score_summary ledger) = Ok 1);
  now := shift !now (-1);
  expect "clock rollback rejected" (( = ) Clock_backwards) (submit (shift !now 1));
  check "rollback left one forecast" (count_forecasts ledger = Ok 1);
  expect
    "live mode refused on simulation db"
    (( = ) Separate_databases)
    (open_ledger Live path);
  Unix.rename path (path ^ ".sim");
  let live = get "different database at same path" (open_ledger Live path) in
  expect
    "stale simulation handle cannot write to live db"
    (( = ) Separate_databases)
    (submit (shift !now 1));
  check "live db still empty" (count_forecasts live = Ok 0)
;;

let live_in_days d =
  match Time.of_unix_us (Float.to_int (Unix.gettimeofday () *. 1e6)) with
  | Ok t -> shift t (d * day_us)
  | Error m -> failwith m
;;

let legacy_test path =
  let old_clock = Simulation (fun () -> time "2000-01-01T00:00:00Z") in
  let ledger = get "open live" (open_ledger Live path) in
  check "live ledger is not simulation" (not (is_simulation ledger));
  expect
    "simulation clock refused on live db"
    (( = ) Separate_databases)
    (open_ledger old_clock path);
  expect
    "live horizon in the past rejected"
    (( = ) Horizon_not_after_submission)
    (submit_forecast ledger (simple (time "2000-01-01T00:00:00Z")));
  let fid =
    (get "live submit" (submit_forecast ledger (simple (live_in_days 1)))).forecast_id
  in
  (* Emulate an old database: no origin row, and an invalid settlement. *)
  check
    "legacy emulation setup"
    (raw_exec path "DROP TABLE ledger_origin" = Ok ()
     && raw_exec
          path
          (Printf.sprintf
             "INSERT INTO resolutions (forecast_id, resolved_at, outcome, evidence_hash) \
              VALUES ('%s', '2000-01-01T00:00:00Z', 1, 'bogus')"
             fid)
        = Ok ());
  let upgraded = get "upgrade open" (open_ledger Live path) in
  check "existing rows marked legacy" (legacy_seq upgraded = 1);
  ignore (get "submit after upgrade" (submit_forecast upgraded (simple (live_in_days 2))));
  expect
    "legacy forecast cannot be resolved"
    (( = ) Legacy_forecast)
    (resolve_forecast
       upgraded
       ~forecast_id:fid
       ~outcome:1
       ~evidence_hash:(sha256_hex "x"));
  expect
    "simulation refused on upgraded legacy db"
    (( = ) Separate_databases)
    (open_ledger old_clock path);
  let reopened = get "reopen live" (open_ledger Live path) in
  check "legacy chain still verifies" (verify_chain reopened = Ok true);
  let s = get "legacy summary" (score_summary reopened) in
  check
    "legacy forecast excluded from scoring"
    (s.total_forecasts = 2
     && s.excluded_count = 1
     && s.resolved_count = 0
     && s.mean_brier = None);
  check
    "legacy settlement row preserved verbatim"
    (List.map (fun r -> List.nth r 4) (dump path "resolutions") = [ Some "bogus" ])
;;

let guard name f =
  try f () with
  | e -> check (name ^ " raised " ^ Printexc.to_string e) false
;;

let () =
  let output = if Array.length Sys.argv > 1 then Some Sys.argv.(1) else None in
  (match output with
   | Some p when Sys.file_exists p ->
     prerr_endline ("refusing to overwrite existing " ^ p);
     exit 2
   | _ -> ());
  let dir = Filename.temp_dir "ledger_transition_test" "" in
  let in_dir name = Filename.concat dir name in
  Fun.protect
    ~finally:(fun () ->
      Array.iter (fun f -> Sys.remove (in_dir f)) (Sys.readdir dir);
      Unix.rmdir dir)
    (fun () ->
       guard "fixture" (fun () ->
         fixture_test (Option.value output ~default:(in_dir "fixture.sqlite")));
       guard "scoring" (fun () -> scoring_test (in_dir "scoring.sqlite"));
       guard "boundaries" (fun () -> boundary_test (in_dir "boundaries.sqlite"));
       guard "legacy" (fun () -> legacy_test (in_dir "legacy.sqlite")));
  if !failures > 0
  then (
    Printf.printf "%d check(s) failed\n" !failures;
    exit 1)
  else print_endline "all ledger transition checks passed"
;;

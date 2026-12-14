(* Synthetic-only checks for fabric/transition/ledger.ml.

   Usage: ledger_test.exe [OUTPUT_DB]

   OUTPUT_DB must not exist yet. It receives the frozen fixture database (one forecast
   and one resolution, plus failed transitions that must leave no trace) so it can be
   compared externally with the retired Python writer (5256d1b:fabric/ledger.py):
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
  (* Exponent floats, powers of two, big ints and valid non-ASCII are now
     supported (see canonical_test, numeric_test); these still fail closed. *)
  expect
    "negative zero unsupported"
    is_unsupported
    (submit_forecast ledger (simple ~prob:(-0.0) later));
  expect
    "negative zero crowd_baseline unsupported (REAL drops the sign)"
    is_unsupported
    (submit_forecast ledger (simple ~crowd_baseline:(-0.0) later));
  List.iter
    (fun (name, f) -> expect name is_bad_prob (submit_forecast ledger f))
    [ "prob -5e-324 rejected", simple ~prob:(-5e-324) later
    ; "prob 1 + 1 ulp rejected", simple ~prob:(Float.succ 1.0) later
    ; "crowd_baseline -5e-324 rejected", simple ~crowd_baseline:(-5e-324) later
    ; "crowd_baseline 1 + 1 ulp rejected", simple ~crowd_baseline:(Float.succ 1.0) later
    ];
  List.iter
    (fun (name, f) -> expect name is_unsupported (submit_forecast ledger f))
    [ "invalid UTF-8 text unsupported", simple ~pod_id:"p\xe9" later
    ; "UTF-8 encoded surrogate unsupported", simple ~pod_id:"p\xed\xa0\x80" later
    ; "NUL in a text column unsupported", simple ~pod_id:"p\x00" later
    ; "NUL in forecast_id unsupported", simple ~forecast_id:"f\x00" later
    ; ( "invalid UTF-8 in a nested citation unsupported"
      , simple
          ~citations:[ `Assoc [ "m", `List [ `Assoc [ "q", `String "\xc0\xaf" ] ] ] ]
          later )
    ; ( "nested NaN citation unsupported"
      , simple ~citations:[ `Assoc [ "m", `Assoc [ "x", `Float Float.nan ] ] ] later )
    ; ( "nested duplicate key unsupported"
      , simple ~citations:[ `Assoc [ "m", `Assoc [ "k", `Int 1; "k", `Int 2 ] ] ] later )
    ];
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
    "int literal beyond Python's 4300 digits unsupported"
    is_unsupported
    (submit_forecast
       ledger
       (simple ~citations:[ `Assoc [ "n", `Intlit (String.make 4301 '9') ] ] later));
  expect
    "non-canonical int literal unsupported"
    is_unsupported
    (submit_forecast ledger (simple ~citations:[ `Assoc [ "n", `Intlit "0123" ] ] later));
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

let is_unsupported_result = function
  | Error (Unsupported _) -> true
  | _ -> false
;;

(* Expected strings are Python json.dumps(x, sort_keys=True, separators=(",", ":"))
   and repr(float), written out by hand. *)
let canonical_test () =
  let encodes name j expected =
    check (name ^ " -> " ^ expected) (canonical_json j = Ok expected)
  in
  List.iter
    (fun (s, expected) -> encodes ("string " ^ String.escaped s) (`String s) expected)
    [ "caf\u{e9}", {|"caf\u00e9"|}
    ; "\u{80}\u{7ff}\u{800}", {|"\u0080\u07ff\u0800"|}
    ; "\u{65e5}\u{672c}", {|"\u65e5\u672c"|}
    ; "\u{2028}", {|"\u2028"|}
    ; "\u{ffff}", {|"\uffff"|}
    ; "\u{1F600}", {|"\ud83d\ude00"|}
    ; "\u{1F4C8}", {|"\ud83d\udcc8"|}
    ; "\u{10000}", {|"\ud800\udc00"|}
    ; "\u{10FFFF}", {|"\udbff\udfff"|}
    ; "\x00\x01\x1f\x7f", {|"\u0000\u0001\u001f\u007f"|}
    ; "\"\\/\b\012\n\r\t", {|"\"\\/\b\f\n\r\t"|}
    ];
  List.iter
    (fun s ->
       let name = String.escaped s in
       check
         ("invalid UTF-8 rejected: " ^ name)
         (is_unsupported_result (canonical_json (`String s)));
       check
         ("invalid UTF-8 key rejected: " ^ name)
         (is_unsupported_result (canonical_json (`Assoc [ s, `Null ]))))
    [ "\xe9"
    ; "\x80"
    ; "\xff"
    ; "\xc0\xaf"
    ; "\xc1\xbf"
    ; "\xc3\x28"
    ; "a\xc3"
    ; "\xe2\x82"
    ; "\xe0\x80\xaf"
    ; "\xed\xa0\x80"
    ; "\xed\xbf\xbf"
    ; "\xf0\x80\x80\xaf"
    ; "\xf0\x9f\x98"
    ; "\xf4\x90\x80\x80"
    ; "\xf5\x80\x80\x80"
    ; "\xf8\x88\x80\x80\x80"
    ];
  List.iter
    (fun (f, expected) ->
       encodes (Printf.sprintf "float %h" f) (`Float f) expected;
       check ("repr round-trips: " ^ expected) (float_of_string expected = f))
    [ 0.5, "0.5"
    ; 0.1, "0.1"
    ; 1.0, "1.0"
    ; 100.0, "100.0"
    ; -1.5, "-1.5"
    ; 0.30000000000000004, "0.30000000000000004"
    ; 0.0001, "0.0001"
    ; 0.00012345, "0.00012345"
    ; 1e-05, "1e-05"
    ; 1.5e-07, "1.5e-07"
    ; 2.5e-16, "2.5e-16"
    ; -2.5e-300, "-2.5e-300"
    ; 5e-324, "5e-324"
    ; 9.5367431640625e-07, "9.5367431640625e-07"
    ; 123456789012345.6, "123456789012345.6"
    ; 1e15, "1000000000000000.0"
    ; 9999999999999998.0, "9999999999999998.0"
    ; 1e16, "1e+16"
    ; 1.5e16, "1.5e+16"
    ; 1e22, "1e+22"
    ; 1e100, "1e+100"
    ; 1.7976931348623157e308, "1.7976931348623157e+308"
      (* Powers of two (asymmetric rounding interval), formerly rejected. *)
    ; Float.ldexp 1.0 (-30), "9.313225746154785e-10"
    ; Float.ldexp 1.0 60, "1.152921504606847e+18"
    ; Float.ldexp 1.0 (-1022), "2.2250738585072014e-308"
    ; Float.ldexp 1.0 53, "9007199254740992.0"
    ; Float.ldexp 1.0 (-1074), "5e-324"
      (* 2^-44 = 5.684341886080801486968994140625e-14. The nearest 16-digit
         decimal ...801e-14 lies outside the narrow lower half-gap; the upward
         neighbour ...802e-14 is inside the wider upper one, so Python prints 16
         digits where a nearest-only search would print 17 (...8015e-14). *)
    ; Float.ldexp 1.0 (-44), "5.684341886080802e-14"
    ; -.Float.ldexp 1.0 (-44), "-5.684341886080802e-14"
      (* Signed zero and near-zero / near-one (repr(-0.0) == "-0.0"). *)
    ; -0.0, "-0.0"
    ; 0.0, "0.0"
    ; -5e-324, "-5e-324"
    ; -.Float.ldexp 1.0 (-1022), "-2.2250738585072014e-308"
    ; Float.pred 1.0, "0.9999999999999999"
    ; Float.succ 1.0, "1.0000000000000002"
    ];
  check
    "-0.0 keeps its sign through the repr string"
    (Float.sign_bit (float_of_string "-0.0")
     && not (Float.sign_bit (float_of_string "0.0")));
  check
    "2^-44 nearest 16-digit decimal does not round-trip (probe is live)"
    (float_of_string "5.684341886080801e-14" <> Float.ldexp 1.0 (-44));
  (* CPython 3.13.15: SHA-256 of repr(2.**i) plus LF, i=-1074..1023. *)
  let powers =
    List.init 2098 (fun n ->
      get "power" (canonical_json (`Float (Float.ldexp 1. (n - 1074)))) ^ "\n")
  in
  check
    "canonical Python spelling across all binary64 powers of two"
    (sha256_hex (String.concat "" powers)
     = "8aba9d55b380187da683ba0518d653e2e387aac2acf8b9f563a8e2d01a9ccecd");
  List.iter
    (fun f ->
       check
         (Printf.sprintf "float %h rejected" f)
         (is_unsupported_result (canonical_json (`Float f))))
    [ Float.nan; Float.infinity; Float.neg_infinity ];
  encodes
    "nested signed zeros keep their signs"
    (`List [ `Assoc [ "k", `List [ `Float (-0.0); `Float 0.0; `Int 0 ] ] ])
    {|[{"k":[-0.0,0.0,0]}]|};
  (* Code-point order, not UTF-16 order: U+FFFF sorts before U+1F600. *)
  encodes
    "nested objects sort keys by code point"
    (`Assoc
        [ "\u{e9}", `Int 1
        ; "\u{1F600}", `Int 2
        ; "\u{ffff}", `Int 3
        ; "Z", `List [ `Assoc [ "y", `Null; "x", `Bool true ]; `List []; `Assoc [] ]
        ; "a", `Assoc [ "n", `Int (-42); "f", `Float 1e-05; "s", `String "\t" ]
        ])
    {|{"Z":[{"x":true,"y":null},[],{}],"a":{"f":1e-05,"n":-42,"s":"\t"},"\u00e9":1,"\uffff":3,"\ud83d\ude00":2}|};
  List.iter
    (fun (name, j) ->
       check (name ^ " rejected") (is_unsupported_result (canonical_json j)))
    [ ( "nested invalid UTF-8"
      , `List [ `Assoc [ "k", `List [ `String "ok"; `String "\xe9" ] ] ] )
    ; "nested infinity", `Assoc [ "k", `Assoc [ "x", `Float Float.infinity ] ]
    ; "nested duplicate key", `Assoc [ "o", `Assoc [ "k", `Int 1; "k", `Int 2 ] ]
    ; "nested 4301-digit int", `Assoc [ "o", `List [ `Intlit (String.make 4301 '7') ] ]
    ];
  (* Big ints: json.dumps prints int repr; literals are passed through only when
     already in that spelling. *)
  let big4300 = "1" ^ String.make 4299 '0' in
  List.iter
    (fun s ->
       check
         (Printf.sprintf
            "int literal %s (%d chars) printed verbatim"
            (String.sub s 0 (min 24 (String.length s)))
            (String.length s))
         (canonical_json (`Intlit s) = Ok s))
    [ "123456789012345678901234567890"
    ; "-123456789012345678901234567890"
    ; "4611686018427387904"
    ; "-4611686018427387905"
    ; "9223372036854775808"
    ; "0"
    ; "7"
    ; big4300
    ; "-" ^ big4300
    ];
  encodes
    "big int nested in sorted object"
    (`Assoc
        [ "z", `Intlit "-99999999999999999999"
        ; "a", `List [ `Intlit "18446744073709551616" ]
        ])
    {|{"a":[18446744073709551616],"z":-99999999999999999999}|};
  List.iter
    (fun s ->
       check
         ("int literal rejected: "
          ^ String.escaped (String.sub s 0 (min 24 (String.length s))))
         (is_unsupported_result (canonical_json (`Intlit s))))
    [ ""
    ; "-"
    ; "-0"
    ; "00"
    ; "0123"
    ; "-0123"
    ; "+5"
    ; " 5"
    ; "5 "
    ; "1e5"
    ; "12.0"
    ; "0x10"
    ; "1_000"
    ; "\xd9\xa3"
    ; String.make 4301 '9'
    ; "-" ^ String.make 4301 '9'
    ];
  (* verify_chain re-reads stored rationale JSON with Yojson and re-encodes it. *)
  let reencode raw =
    hash_payload
      ~forecast_id:"f"
      ~pod_id:"p"
      ~submitted_at:"s"
      ~entity_id:"e"
      ~target_event:"t"
      ~horizon_end:"h"
      ~prob_estimate:0.5
      ~crowd_baseline:None
      ~rationale_json:raw
      ~prev_hash:genesis_hash
  in
  let stored = {|[{"e":"\ud83d\ude00","k":"caf\u00e9","n":[1e-05,1e+16,-42,0.0001]}]|} in
  check
    "stored escaped JSON re-encodes byte for byte"
    (match reencode stored with
     | Ok p -> contains p ({|"rationale_citations":|} ^ stored ^ ",")
     | Error _ -> false);
  let stored_num =
    {|[{"b":123456789012345678901234567890,"m":-9223372036854775809,"p":[5.684341886080802e-14,1.152921504606847e+18,2.2250738585072014e-308]}]|}
  in
  check
    "stored big ints and powers of two re-encode byte for byte"
    (match reencode stored_num with
     | Ok p -> contains p ({|"rationale_citations":|} ^ stored_num ^ ",")
     | Error _ -> false);
  (* Python json.dumps(json.loads(raw), ...) for each raw stored text. *)
  List.iter
    (fun (raw, expected) ->
       check
         ("stored signed zero " ^ raw ^ " re-encodes as " ^ expected)
         (match reencode raw with
          | Ok p -> contains p ({|"rationale_citations":|} ^ expected ^ ",")
          | Error _ -> false))
    [ {|[{"k":-0.0,"n":[0.0,-5e-324,5e-324]}]|}, {|[{"k":-0.0,"n":[0.0,-5e-324,5e-324]}]|}
    ; {|[{"k":-0}]|}, {|[{"k":0}]|}
    ; {|[{"k":-0e0}]|}, {|[{"k":-0.0}]|}
    ];
  List.iter
    (fun raw ->
       check
         ("stored JSON rejected: " ^ String.sub raw 0 (min 40 (String.length raw)))
         (is_unsupported_result (reencode raw)))
    [ {|[{"k":"\ud800"}]|}
    ; {|[{"k":"\udc00"}]|}
    ; {|[{"k":NaN}]|}
    ; {|[{"k":1e400}]|}
    ; {|[{"k":|} ^ String.make 4301 '9' ^ "}]"
    ; {|[{"k":1}|}
    ]
;;

(* Expected values are Python datetime.fromisoformat(s).astimezone(UTC).isoformat().
   Rejections include forms Python accepts (+05, +0530, space separator, 7 fraction
   digits): the port fails closed on those. *)
let time_test () =
  List.iter
    (fun (input, expected) ->
       check
         ("timestamp " ^ input ^ " -> " ^ expected)
         (Result.map Time.to_iso (Time.of_iso input) = Ok expected))
    [ "2024-02-28T23:59:59.5-01:00", "2024-02-29T00:59:59.500000+00:00"
    ; "2024-12-31T23:30:00.123-05:45", "2025-01-01T05:15:00.123000+00:00"
    ; "2025-06-30T12:00:00.000001+14:00", "2025-06-29T22:00:00.000001+00:00"
    ; "2024-03-01T05:30:00+05:30", "2024-03-01T00:00:00+00:00"
    ; "2020-01-01T00:00:00", "2020-01-01T00:00:00+00:00"
    ; "2020-01-01T00:00:00.000000Z", "2020-01-01T00:00:00+00:00"
    ; "2020-01-01T00:00:00.1+00:00", "2020-01-01T00:00:00.100000+00:00"
    ; "2000-03-01T00:00:00+23:59", "2000-02-29T00:01:00+00:00"
    ; "1900-03-01T00:00:00+00:01", "1900-02-28T23:59:00+00:00"
    ; "2019-12-31T23:59:59.999999-00:00", "2019-12-31T23:59:59.999999+00:00"
    ; "0001-01-01T00:00:00-00:01", "0001-01-01T00:01:00+00:00"
    ; "9999-12-31T23:59:59.999999Z", "9999-12-31T23:59:59.999999+00:00"
    ];
  List.iter
    (fun input ->
       check ("timestamp rejected: " ^ input) (Result.is_error (Time.of_iso input)))
    [ ""
    ; "2020-1-01T00:00:00Z"
    ; "2021-02-29T00:00:00Z"
    ; "1900-02-29T00:00:00Z"
    ; "2020-01-01T24:00:00Z"
    ; "2020-01-01T00:60:00Z"
    ; "2020-01-01T00:00:60Z"
    ; "2020-01-01T00:00Z"
    ; "2020-01-01T00:00:00.Z"
    ; "2020-01-01T00:00:00.1234567Z"
    ; "2020-01-01T00:00:00z"
    ; "2020-01-01T00:00:00+24:00"
    ; "2020-01-01T00:00:00+05"
    ; "2020-01-01T00:00:00+0530"
    ; "2020-01-01 00:00:00"
    ; "0000-12-31T00:00:00Z"
    ; "0001-01-01T00:00:00+00:01"
    ; "9999-12-31T23:59:59-00:01"
    ]
;;

let unicode_test path =
  let now = ref (time "2024-02-28T23:59:59.5-01:00") in
  let ledger = get "open unicode" (open_ledger (sim now) path) in
  let citations =
    [ `Assoc
        [ "quote", `String "na\u{ef}ve \"q\"\t\\"
        ; ( "meta"
          , `Assoc
              [ "tags", `List [ `String "\u{3b1}"; `String "\u{1F600}" ]
              ; "score", `Float 1.5e-07
              ] )
        ]
    ]
  in
  let rationale =
    {|[{"meta":{"score":1.5e-07,"tags":["\u03b1","\ud83d\ude00"]},"quote":"na\u00efve \"q\"\t\\"}]|}
  in
  let payload =
    {|{"crowd_baseline":0.5,"entity_id":"ent_\u65e5\u672c","forecast_id":"uni-0001","horizon_end":"2025-01-01T05:15:00.123000+00:00","pod_id":"pod_caf\u00e9","prev_hash":"|}
    ^ genesis_hash
    ^ {|","prob_estimate":1e-05,"rationale_citations":|}
    ^ rationale
    ^ {|,"submitted_at":"2024-02-29T00:59:59.500000+00:00","target_event":"EVENT_\ud83d\udcc8"}|}
  in
  let e =
    get
      "submit unicode"
      (submit_forecast
         ledger
         (forecast
            ~crowd_baseline:0.5
            ~forecast_id:"uni-0001"
            ~pod_id:"pod_caf\u{e9}"
            ~entity_id:"ent_\u{65e5}\u{672c}"
            ~target_event:"EVENT_\u{1F4C8}"
            ~horizon_end:(time "2024-12-31T23:30:00.123-05:45")
            ~prob_estimate:1e-05
            ~rationale_citations:citations
            ()))
  in
  check
    "offset clock normalized to UTC submitted_at"
    (e.submitted_at = "2024-02-29T00:59:59.500000+00:00");
  check
    "offset horizon normalized to UTC"
    (e.horizon_end = "2025-01-01T05:15:00.123000+00:00");
  check "unicode entry_hash = sha256(Python payload)" (e.entry_hash = sha256_hex payload);
  check
    "text columns keep raw UTF-8, rationale is ASCII-escaped"
    (List.filteri (fun i _ -> List.mem i [ 2; 4; 5; 9 ]) (List.hd (dump path "forecasts"))
     = [ Some "pod_caf\u{e9}"
       ; Some "ent_\u{65e5}\u{672c}"
       ; Some "EVENT_\u{1F4C8}"
       ; Some rationale
       ]);
  check
    "stored unicode rationale re-encodes to the same payload"
    (hash_payload
       ~forecast_id:e.forecast_id
       ~pod_id:e.pod_id
       ~submitted_at:e.submitted_at
       ~entity_id:e.entity_id
       ~target_event:e.target_event
       ~horizon_end:e.horizon_end
       ~prob_estimate:e.prob_estimate
       ~crowd_baseline:e.crowd_baseline
       ~rationale_json:rationale
       ~prev_hash:e.prev_hash
     = Ok payload);
  let f2 =
    get
      "submit escaped"
      (submit_forecast
         ledger
         (forecast
            ~crowd_baseline:2.5e-16
            ~forecast_id:"uni-0002"
            ~pod_id:"pod"
            ~entity_id:"ent\x01\x7f"
            ~target_event:"tab\t\"q\" \\ /\b\012\r\n"
            ~horizon_end:(time "2025-06-30T12:00:00.000001+14:00")
            ~prob_estimate:0.30000000000000004
            ~rationale_citations:
              [ `Assoc [ "v", `List [ `Float 1e16; `Float 5e-324; `Int max_int ] ] ]
            ()))
  in
  check "escaped entry chains onto the unicode entry" (f2.prev_hash = e.entry_hash);
  check
    "exponent floats stored in canonical rationale"
    (List.nth (List.nth (dump path "forecasts") 1) 9
     = Some {|[{"v":[1e+16,5e-324,4611686018427387903]}]|});
  now := time "2025-01-01T05:15:00.123+00:00";
  get
    "resolve unicode"
    (resolve_forecast
       ledger
       ~forecast_id:"uni-0001"
       ~outcome:0
       ~evidence_hash:(String.uppercase_ascii (sha256_hex "alpha")));
  now := time "2025-06-29T22:00:00.000001Z";
  get
    "resolve escaped"
    (resolve_forecast
       ledger
       ~forecast_id:"uni-0002"
       ~outcome:1
       ~evidence_hash:(sha256_hex "beta"));
  check
    "resolution rows at horizon with distinct lowercased evidence"
    (List.map
       (fun r -> List.nth r 1, List.nth r 2, List.nth r 4)
       (dump path "resolutions")
     = [ ( Some "uni-0001"
         , Some "2025-01-01T05:15:00.123000+00:00"
         , Some (sha256_hex "alpha") )
       ; ( Some "uni-0002"
         , Some "2025-06-29T22:00:00.000001+00:00"
         , Some (sha256_hex "beta") )
       ]);
  check "unicode chain verifies" (verify_chain ledger = Ok true);
  check "unicode pod count" (count_forecasts ~pod_id:"pod_caf\u{e9}" ledger = Ok 1);
  check
    "lone-surrogate tamper setup"
    (raw_exec path "DROP TRIGGER forecasts_no_update" = Ok ()
     && raw_exec
          path
          {|UPDATE forecasts SET rationale_citations = '[{"k":"\ud800"}]' WHERE seq = 1|}
        = Ok ());
  check "stored lone surrogate fails closed" (is_unsupported_result (verify_chain ledger))
;;

(* Formerly unsupported numerics through a full submit / verify cycle. The payload
   is the hand-written Python json.dumps(sort_keys=True, separators=(",", ":")). *)
let numeric_test path =
  let now = ref (time "2025-01-01T00:00:00Z") in
  let ledger = get "open numeric" (open_ledger (sim now) path) in
  let rationale =
    {|[{"big":-123456789012345678901234567890,"p60":1.152921504606847e+18,"tiny":2.2250738585072014e-308}]|}
  in
  let payload =
    {|{"crowd_baseline":9.313225746154785e-10,"entity_id":"e","forecast_id":"num-0001","horizon_end":"2025-01-02T00:00:00+00:00","pod_id":"pod","prev_hash":"|}
    ^ genesis_hash
    ^ {|","prob_estimate":5.684341886080802e-14,"rationale_citations":|}
    ^ rationale
    ^ {|,"submitted_at":"2025-01-01T00:00:00+00:00","target_event":"event"}|}
  in
  let e =
    get
      "submit numeric"
      (submit_forecast
         ledger
         (simple
            ~forecast_id:"num-0001"
            ~prob:(Float.ldexp 1.0 (-44))
            ~crowd_baseline:(Float.ldexp 1.0 (-30))
            ~citations:
              [ `Assoc
                  [ "tiny", `Float (Float.ldexp 1.0 (-1022))
                  ; "big", `Intlit "-123456789012345678901234567890"
                  ; "p60", `Float (Float.ldexp 1.0 60)
                  ]
              ]
            (time "2025-01-02T00:00:00Z")))
  in
  check "numeric entry_hash = sha256(Python payload)" (e.entry_hash = sha256_hex payload);
  check
    "numeric rationale stored with exact spellings"
    (List.nth (List.hd (dump path "forecasts")) 9 = Some rationale);
  check
    "numeric chain verifies after re-reading REAL columns"
    (verify_chain ledger = Ok true);
  expect
    "malformed int literal still rejected without a write"
    (function
      | Unsupported _ -> true
      | _ -> false)
    (submit_forecast
       ledger
       (simple ~citations:[ `Assoc [ "n", `Intlit "-0" ] ] (time "2025-01-03T00:00:00Z")));
  check "numeric count unchanged by rejection" (count_forecasts ledger = Ok 1)
;;

let raw_insert_forecast path params =
  with_raw path (fun db ->
    let stmt =
      Sqlite3.prepare
        db
        "INSERT INTO forecasts (forecast_id, pod_id, submitted_at, entity_id, \
         target_event, horizon_end, prob_estimate, crowd_baseline, rationale_citations, \
         prev_hash, entry_hash) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
    in
    Fun.protect
      ~finally:(fun () -> ignore (Sqlite3.finalize stmt))
      (fun () ->
         List.for_all
           Fun.id
           (List.mapi (fun i d -> Sqlite3.bind stmt (i + 1) d = Sqlite3.Rc.OK) params)
         && Sqlite3.step stmt = Sqlite3.Rc.DONE))
;;

let raw_scalar path sql =
  with_raw path (fun db ->
    let stmt = Sqlite3.prepare db sql in
    Fun.protect
      ~finally:(fun () -> ignore (Sqlite3.finalize stmt))
      (fun () ->
         match Sqlite3.step stmt with
         | Sqlite3.Rc.ROW -> Some (Sqlite3.column stmt 0)
         | _ -> None))
;;

(* Signed zero across the two storage paths. Payloads are hand-written Python
   json.dumps(sort_keys=True, separators=(",", ":")). *)
let signed_zero_test path =
  let now = ref (time "2025-01-01T00:00:00Z") in
  let ledger = get "open signed zero" (open_ledger (sim now) path) in
  let rationale =
    {|[{"neg":[-0.0,-5e-324,-2.2250738585072014e-308],"pos":[0.0,5e-324],"z":0}]|}
  in
  let payload =
    {|{"crowd_baseline":0.9999999999999999,"entity_id":"e","forecast_id":"nz-0001","horizon_end":"2025-01-02T00:00:00+00:00","pod_id":"pod","prev_hash":"|}
    ^ genesis_hash
    ^ {|","prob_estimate":5e-324,"rationale_citations":|}
    ^ rationale
    ^ {|,"submitted_at":"2025-01-01T00:00:00+00:00","target_event":"event"}|}
  in
  let e =
    get
      "submit signed zero"
      (submit_forecast
         ledger
         (simple
            ~forecast_id:"nz-0001"
            ~prob:5e-324
            ~crowd_baseline:(Float.pred 1.0)
            ~citations:
              [ `Assoc
                  [ "z", `Int 0
                  ; "pos", `List [ `Float 0.0; `Float 5e-324 ]
                  ; ( "neg"
                    , `List
                        [ `Float (-0.0)
                        ; `Float (-5e-324)
                        ; `Float (-.Float.ldexp 1.0 (-1022))
                        ] )
                  ]
              ]
            (time "2025-01-02T00:00:00Z")))
  in
  check
    "signed-zero entry_hash = sha256(Python payload)"
    (e.entry_hash = sha256_hex payload);
  check
    "rationale TEXT stores -0.0 spelled out"
    (List.nth (List.hd (dump path "forecasts")) 9 = Some rationale);
  check
    "stored -0.0 rationale re-hashes to the same payload"
    (hash_payload
       ~forecast_id:e.forecast_id
       ~pod_id:e.pod_id
       ~submitted_at:e.submitted_at
       ~entity_id:e.entity_id
       ~target_event:e.target_event
       ~horizon_end:e.horizon_end
       ~prob_estimate:e.prob_estimate
       ~crowd_baseline:e.crowd_baseline
       ~rationale_json:rationale
       ~prev_hash:e.prev_hash
     = Ok payload);
  check
    "subnormal prob and 1-ulp-below-one crowd survive REAL storage (chain verifies)"
    (verify_chain ledger = Ok true);
  let later = time "2025-01-03T00:00:00Z" in
  expect
    "REAL -0.0 prob still rejected after JSON support"
    (function
      | Unsupported _ -> true
      | _ -> false)
    (submit_forecast ledger (simple ~prob:(-0.0) later));
  expect
    "REAL -0.0 crowd_baseline still rejected after JSON support"
    (function
      | Unsupported _ -> true
      | _ -> false)
    (submit_forecast ledger (simple ~prob:0.5 ~crowd_baseline:(-0.0) later));
  check "rejections left one forecast" (count_forecasts ledger = Ok 1);
  (* Migration edge: a row as the legacy Python writer stored it for prob_estimate=-0.0.
     Python hashes "-0.0", SQLite stores the REAL as integer 0, and Python's own
     verify_chain then re-hashes "0.0" and returns False. *)
  let py_payload =
    {|{"crowd_baseline":null,"entity_id":"e","forecast_id":"nz-py","horizon_end":"2025-01-03T00:00:00+00:00","pod_id":"pod","prev_hash":"|}
    ^ e.entry_hash
    ^ {|","prob_estimate":-0.0,"rationale_citations":[],"submitted_at":"2025-01-01T00:00:01+00:00","target_event":"event"}|}
  in
  check
    "hash_payload spells a -0.0 probability as Python's _compute_entry_hash"
    (hash_payload
       ~forecast_id:"nz-py"
       ~pod_id:"pod"
       ~submitted_at:"2025-01-01T00:00:01+00:00"
       ~entity_id:"e"
       ~target_event:"event"
       ~horizon_end:"2025-01-03T00:00:00+00:00"
       ~prob_estimate:(-0.0)
       ~crowd_baseline:None
       ~rationale_json:"[]"
       ~prev_hash:e.entry_hash
     = Ok py_payload);
  let text s = Sqlite3.Data.TEXT s in
  check
    "Python-style -0.0 row setup"
    (raw_insert_forecast
       path
       [ text "nz-py"
       ; text "pod"
       ; text "2025-01-01T00:00:01+00:00"
       ; text "e"
       ; text "event"
       ; text "2025-01-03T00:00:00+00:00"
       ; Sqlite3.Data.FLOAT (-0.0)
       ; Sqlite3.Data.NULL
       ; text "[]"
       ; text e.entry_hash
       ; text (sha256_hex py_payload)
       ]);
  check
    "SQLite REAL drops the sign of -0.0 (cutover blocker is live)"
    (match
       raw_scalar path "SELECT prob_estimate FROM forecasts WHERE forecast_id = 'nz-py'"
     with
     | Some (Sqlite3.Data.FLOAT f) -> f = 0.0 && not (Float.sign_bit f)
     | Some (Sqlite3.Data.INT 0L) -> true
     | _ -> false);
  check
    "Python-written -0.0 row fails verify_chain, matching Python's verdict"
    (verify_chain ledger = Ok false)
;;

let read_bytes path = In_channel.with_open_bin path In_channel.input_all

let raw_insert_resolution path params =
  with_raw path (fun db ->
    let stmt =
      Sqlite3.prepare
        db
        "INSERT INTO resolutions (forecast_id, resolved_at, outcome, evidence_hash) \
         VALUES (?, ?, ?, ?)"
    in
    Fun.protect
      ~finally:(fun () -> ignore (Sqlite3.finalize stmt))
      (fun () ->
         List.for_all
           Fun.id
           (List.mapi (fun i d -> Sqlite3.bind stmt (i + 1) d = Sqlite3.Rc.OK) params)
         && Sqlite3.step stmt = Sqlite3.Rc.DONE))
;;

let audit_test in_dir =
  let text s = Sqlite3.Data.TEXT s in
  (* 1. Clean valid chain + strict read-only non-mutation check. *)
  let clean_dir = in_dir "audit_ro_dir" in
  Unix.mkdir clean_dir 0o755;
  let clean_path = Filename.concat clean_dir "clean.sqlite" in
  Fun.protect
    ~finally:(fun () ->
      (try Unix.chmod clean_dir 0o755 with
       | _ -> ());
      (try Unix.chmod clean_path 0o644 with
       | _ -> ());
      (try Sys.remove clean_path with
       | _ -> ());
      try Unix.rmdir clean_dir with
      | _ -> ())
    (fun () ->
       let now = ref (time "2025-02-01T00:00:00Z") in
       let ledger = get "open clean audit" (open_ledger (sim now) clean_path) in
       let f1 =
         get
           "clean submit 1"
           (submit_forecast
              ledger
              (simple
                 ~forecast_id:"clean-1"
                 ~prob:0.7
                 ~crowd_baseline:0.5
                 ~citations:[ `Assoc [ "doc", `String "caf\u{e9}" ] ]
                 (time "2025-03-01T00:00:00Z")))
       in
       now := shift !now day_us;
       let f2 =
         get
           "clean submit 2"
           (submit_forecast
              ledger
              (simple ~forecast_id:"clean-2" ~prob:0.25 (time "2025-04-01T00:00:00Z")))
       in
       now := time "2025-03-01T00:00:00Z";
       get
         "clean resolve 1"
         (resolve_forecast
            ledger
            ~forecast_id:f1.forecast_id
            ~outcome:1
            ~evidence_hash:(sha256_hex "e1"));
       now := time "2025-04-01T00:00:00Z";
       get
         "clean resolve 2"
         (resolve_forecast
            ledger
            ~forecast_id:f2.forecast_id
            ~outcome:0
            ~evidence_hash:(sha256_hex "e2"));
       let bytes_before = read_bytes clean_path in
       let mtime_before = (Unix.stat clean_path).st_mtime in
       Unix.chmod clean_path 0o444;
       Unix.chmod clean_dir 0o555;
       let a = get "audit clean" (audit_db clean_path) in
       let bytes_after = read_bytes clean_path in
       let mtime_after = (Unix.stat clean_path).st_mtime in
       let entries = Array.to_list (Sys.readdir clean_dir) in
       check
         "audit clean chain is cutover_safe"
         (a.schema_valid
          && a.schema_errors = []
          && a.simulation_origin = Some true
          && a.legacy_cutoff = 0
          && (not a.legacy_cutoff_implied)
          && a.total_rows = 2
          && a.legacy_rows = 0
          && a.chained_rows = 2
          && a.resolution_rows = 2
          && a.unsupported_timestamps.count = 0
          && a.negative_zero_probs.count = 0
          && a.lone_surrogates.count = 0
          && a.ordering_violations.count = 0
          && a.hash_mismatches.count = 0
          && a.unsupported_payloads.count = 0
          && a.chain_verdict = Some true
          && a.cutover_safe);
       check
         "audit read-only leaves bytes, mtime and directory intact"
         (bytes_before = bytes_after
          && mtime_before = mtime_after
          && entries = [ "clean.sqlite" ]);
       let j = audit_to_json a in
       check
         "audit_to_json schema and flags"
         (Yojson.Safe.Util.member "schema" j = `String "ledger-audit/1"
          && Yojson.Safe.Util.member "cutover_safe" j = `Bool true
          && Yojson.Safe.Util.member "verify_chain" j = `Bool true));
  (* 2. Preserved legacy rows up to legacy_seq + valid chained rows after. *)
  let leg_path = in_dir "audit_legacy.sqlite" in
  let live = get "open live audit" (open_ledger Live leg_path) in
  let leg_fid =
    (get "live legacy row" (submit_forecast live (simple (live_in_days 1)))).forecast_id
  in
  check
    "legacy audit setup"
    (raw_exec leg_path "DROP TABLE ledger_origin" = Ok ()
     && raw_insert_resolution
          leg_path
          [ text leg_fid; text "2000-01-01T00:00:00Z"; Sqlite3.Data.INT 1L; text "bogus" ]
    );
  let leg_bytes_before = read_bytes leg_path in
  let a_implied = get "audit pre-upgrade legacy" (audit_db leg_path) in
  check
    "audit pre-upgrade implies legacy_seq without mutating DB"
    (a_implied.schema_valid
     && a_implied.simulation_origin = None
     && a_implied.legacy_cutoff = 1
     && a_implied.legacy_cutoff_implied
     && a_implied.legacy_rows = 1
     && a_implied.chained_rows = 0
     && a_implied.legacy_ordering_anomalies.count = 1
     && a_implied.ordering_violations.count = 0
     && a_implied.cutover_safe
     && read_bytes leg_path = leg_bytes_before);
  let upgraded = get "upgrade live audit" (open_ledger Live leg_path) in
  ignore (get "post-legacy submit" (submit_forecast upgraded (simple (live_in_days 2))));
  let a_upgraded = get "audit upgraded legacy" (audit_db leg_path) in
  check
    "audit legacy + valid chained rows is cutover_safe"
    (a_upgraded.schema_valid
     && a_upgraded.simulation_origin = Some false
     && a_upgraded.legacy_cutoff = 1
     && (not a_upgraded.legacy_cutoff_implied)
     && a_upgraded.total_rows = 2
     && a_upgraded.legacy_rows = 1
     && a_upgraded.chained_rows = 1
     && a_upgraded.resolution_rows = 1
     && a_upgraded.legacy_ordering_anomalies.count = 1
     && a_upgraded.ordering_violations.count = 0
     && a_upgraded.hash_mismatches.count = 0
     && a_upgraded.chain_verdict = Some true
     && a_upgraded.cutover_safe);
  (* 3. Unsupported timestamps: year 0000, 7 fractional digits, space separator. *)
  let ts_path = in_dir "audit_ts.sqlite" in
  let now_ts = ref (time "2025-01-01T00:00:00Z") in
  let _ = get "open ts audit" (open_ledger (sim now_ts) ts_path) in
  let mk_row fid sub hor prev =
    let payload =
      get
        ("ts payload " ^ fid)
        (hash_payload
           ~forecast_id:fid
           ~pod_id:"pod"
           ~submitted_at:sub
           ~entity_id:"e"
           ~target_event:"ev"
           ~horizon_end:hor
           ~prob_estimate:0.5
           ~crowd_baseline:None
           ~rationale_json:"[]"
           ~prev_hash:prev)
    in
    let h = sha256_hex payload in
    check
      ("insert " ^ fid)
      (raw_insert_forecast
         ts_path
         [ text fid
         ; text "pod"
         ; text sub
         ; text "e"
         ; text "ev"
         ; text hor
         ; Sqlite3.Data.FLOAT 0.5
         ; Sqlite3.Data.NULL
         ; text "[]"
         ; text prev
         ; text h
         ]);
    h
  in
  let h1 =
    mk_row "ts-y0" "0000-12-31T00:00:00Z" "2025-01-02T00:00:00+00:00" genesis_hash
  in
  let h2 =
    mk_row "ts-frac7" "2025-01-01T00:00:00+00:00" "2025-01-02T00:00:00.1234567Z" h1
  in
  ignore
    (mk_row "ts-res-space" "2025-01-01T00:00:00+00:00" "2025-01-02T00:00:00+00:00" h2);
  check
    "insert space-separated resolution"
    (raw_insert_resolution
       ts_path
       [ text "ts-res-space"
       ; text "2025-01-02 00:00:00+00:00"
       ; Sqlite3.Data.INT 1L
       ; text (sha256_hex "ev")
       ]);
  let a_ts = get "audit bad timestamps" (audit_db ts_path) in
  check
    "audit flags year 0000, 7-digit fraction, and space separator"
    ((not a_ts.cutover_safe)
     && a_ts.unsupported_timestamps.count = 3
     && a_ts.unsupported_timestamps.sample_ids = [ "ts-y0"; "ts-frac7"; "ts-res-space" ]);
  (* 4. -0.0 probability in legacy and chained hashed entries. *)
  let nz_path = in_dir "audit_negzero.sqlite" in
  let _ = get "open nz audit" (open_ledger Live nz_path) in
  let nz_legacy_payload =
    get
      "nz legacy payload"
      (hash_payload
         ~forecast_id:"nz-leg"
         ~pod_id:"pod"
         ~submitted_at:"2025-01-01T00:00:00+00:00"
         ~entity_id:"e"
         ~target_event:"ev"
         ~horizon_end:"2025-01-02T00:00:00+00:00"
         ~prob_estimate:0.5
         ~crowd_baseline:(Some (-0.0))
         ~rationale_json:"[]"
         ~prev_hash:genesis_hash)
  in
  let nz_h1 = sha256_hex nz_legacy_payload in
  check
    "insert legacy -0.0 crowd_baseline"
    (raw_insert_forecast
       nz_path
       [ text "nz-leg"
       ; text "pod"
       ; text "2025-01-01T00:00:00+00:00"
       ; text "e"
       ; text "ev"
       ; text "2025-01-02T00:00:00+00:00"
       ; Sqlite3.Data.FLOAT 0.5
       ; Sqlite3.Data.FLOAT (-0.0)
       ; text "[]"
       ; text genesis_hash
       ; text nz_h1
       ]
     && raw_exec nz_path "UPDATE ledger_origin SET legacy_seq = 1" = Ok ());
  let a_nz_leg = get "audit legacy -0.0" (audit_db nz_path) in
  check
    "audit flags -0.0 in legacy entry as cutover_safe=false"
    ((not a_nz_leg.cutover_safe)
     && a_nz_leg.negative_zero_probs.count = 1
     && a_nz_leg.negative_zero_probs.sample_ids = [ "nz-leg" ]
     && a_nz_leg.legacy_hash_mismatches.count = 1
     && a_nz_leg.chain_verdict = Some false);
  let nz_chained_payload =
    get
      "nz chained payload"
      (hash_payload
         ~forecast_id:"nz-chain"
         ~pod_id:"pod"
         ~submitted_at:"2025-01-01T00:00:01+00:00"
         ~entity_id:"e"
         ~target_event:"ev"
         ~horizon_end:"2025-01-02T00:00:00+00:00"
         ~prob_estimate:(-0.0)
         ~crowd_baseline:None
         ~rationale_json:"[]"
         ~prev_hash:nz_h1)
  in
  check
    "insert chained -0.0 prob_estimate"
    (raw_insert_forecast
       nz_path
       [ text "nz-chain"
       ; text "pod"
       ; text "2025-01-01T00:00:01+00:00"
       ; text "e"
       ; text "ev"
       ; text "2025-01-02T00:00:00+00:00"
       ; Sqlite3.Data.FLOAT (-0.0)
       ; Sqlite3.Data.NULL
       ; text "[]"
       ; text nz_h1
       ; text (sha256_hex nz_chained_payload)
       ]);
  let a_nz_both = get "audit both -0.0" (audit_db nz_path) in
  check
    "audit flags both legacy and chained -0.0 entries"
    ((not a_nz_both.cutover_safe)
     && a_nz_both.negative_zero_probs.count = 2
     && a_nz_both.negative_zero_probs.sample_ids = [ "nz-leg"; "nz-chain" ]
     && a_nz_both.hash_mismatches.count = 1);
  (* 5. Lone surrogate in legacy rationale + CESU-8 surrogate in text column. *)
  let sur_path = in_dir "audit_surrogate.sqlite" in
  let _ = get "open surrogate audit" (open_ledger Live sur_path) in
  check
    "insert legacy lone surrogate rows"
    (raw_insert_forecast
       sur_path
       [ text "sur-json"
       ; text "pod"
       ; text "2025-01-01T00:00:00+00:00"
       ; text "e"
       ; text "ev"
       ; text "2025-01-02T00:00:00+00:00"
       ; Sqlite3.Data.FLOAT 0.5
       ; Sqlite3.Data.NULL
       ; text {|[{"k":"\ud800"}]|}
       ; text genesis_hash
       ; text (sha256_hex "py-surrogate-1")
       ]
     && raw_insert_forecast
          sur_path
          [ text "sur-utf8"
          ; text "pod_\xed\xa0\x80"
          ; text "2025-01-01T00:00:01+00:00"
          ; text "e"
          ; text "ev"
          ; text "2025-01-02T00:00:00+00:00"
          ; Sqlite3.Data.FLOAT 0.5
          ; Sqlite3.Data.NULL
          ; text "[]"
          ; text (sha256_hex "py-surrogate-1")
          ; text (sha256_hex "py-surrogate-2")
          ]
     && raw_exec sur_path "UPDATE ledger_origin SET legacy_seq = 2" = Ok ());
  let a_sur = get "audit lone surrogate" (audit_db sur_path) in
  check
    "audit flags lone surrogate in legacy rationale and text"
    ((not a_sur.cutover_safe)
     && a_sur.lone_surrogates.count = 2
     && a_sur.lone_surrogates.sample_ids = [ "sur-json"; "sur-utf8" ]
     && a_sur.unsupported_payloads.count = 2
     && a_sur.chain_verdict = None);
  (* 6. Ordering / horizon violation and tampered hash on chained rows. *)
  let ord_path = in_dir "audit_ordering.sqlite" in
  let now_ord = ref (time "2025-01-10T00:00:00Z") in
  let ord_ledger = get "open ordering audit" (open_ledger (sim now_ord) ord_path) in
  let of1 =
    get
      "ord submit 1"
      (submit_forecast
         ord_ledger
         (simple ~forecast_id:"ord-1" ~prob:0.6 (time "2025-02-01T00:00:00Z")))
  in
  let bad_h_payload =
    get
      "bad horizon payload"
      (hash_payload
         ~forecast_id:"ord-bad-horizon"
         ~pod_id:"pod"
         ~submitted_at:"2025-01-11T00:00:00+00:00"
         ~entity_id:"e"
         ~target_event:"ev"
         ~horizon_end:"2025-01-11T00:00:00+00:00"
         ~prob_estimate:0.5
         ~crowd_baseline:None
         ~rationale_json:"[]"
         ~prev_hash:of1.entry_hash)
  in
  let bad_h_hash = sha256_hex bad_h_payload in
  check
    "insert ordering violation rows"
    (raw_insert_forecast
       ord_path
       [ text "ord-bad-horizon"
       ; text "pod"
       ; text "2025-01-11T00:00:00+00:00"
       ; text "e"
       ; text "ev"
       ; text "2025-01-11T00:00:00+00:00"
       ; Sqlite3.Data.FLOAT 0.5
       ; Sqlite3.Data.NULL
       ; text "[]"
       ; text of1.entry_hash
       ; text bad_h_hash
       ]
     && raw_insert_resolution
          ord_path
          [ text "ord-1"
          ; text "2025-01-15T00:00:00+00:00"
          ; Sqlite3.Data.INT 1L
          ; text (sha256_hex "early")
          ]);
  let a_ord = get "audit ordering" (audit_db ord_path) in
  check
    "audit flags horizon and early resolution violations"
    ((not a_ord.cutover_safe)
     && a_ord.schema_valid
     && a_ord.ordering_violations.count = 2
     && a_ord.ordering_violations.sample_ids = [ "ord-bad-horizon"; "ord-1" ]
     && a_ord.hash_mismatches.count = 0
     && a_ord.chain_verdict = Some true);
  (* Tamper prob_estimate and restore trigger to isolate hash_mismatches. *)
  check
    "tamper with trigger restored"
    (raw_exec ord_path "DROP TRIGGER forecasts_no_update" = Ok ()
     && raw_exec ord_path "UPDATE forecasts SET prob_estimate = 0.99 WHERE seq = 1"
        = Ok ()
     && raw_exec
          ord_path
          "CREATE TRIGGER forecasts_no_update BEFORE UPDATE ON forecasts BEGIN SELECT \
           RAISE(ABORT, 'append-only ledger: UPDATE on forecasts forbidden'); END;"
        = Ok ());
  let a_tamper = get "audit tampered hash" (audit_db ord_path) in
  check
    "audit flags tampered hash with intact schema"
    ((not a_tamper.cutover_safe)
     && a_tamper.schema_valid
     && a_tamper.hash_mismatches.count = 1
     && a_tamper.hash_mismatches.sample_ids = [ "ord-1" ]
     && a_tamper.chain_verdict = Some false);
  (* 7. Missing file, directory, and missing trigger. *)
  expect
    "audit nonexistent file returns Io"
    (function
      | Io _ -> true
      | _ -> false)
    (audit_db (in_dir "does_not_exist.sqlite"));
  expect
    "audit directory returns Io"
    (function
      | Io _ -> true
      | _ -> false)
    (audit_db (Filename.dirname ord_path));
  check
    "drop trigger for schema check"
    (raw_exec ord_path "DROP TRIGGER forecasts_no_delete" = Ok ());
  let a_schema = get "audit missing trigger" (audit_db ord_path) in
  check
    "audit flags missing trigger as schema_valid=false"
    ((not a_schema.schema_valid)
     && (not a_schema.cutover_safe)
     && List.exists (fun s -> contains s "forecasts_no_delete") a_schema.schema_errors)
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
       guard "legacy" (fun () -> legacy_test (in_dir "legacy.sqlite"));
       guard "canonical" canonical_test;
       guard "timestamps" time_test;
       guard "unicode" (fun () -> unicode_test (in_dir "unicode.sqlite"));
       guard "numeric" (fun () -> numeric_test (in_dir "numeric.sqlite"));
       guard "signed zero" (fun () -> signed_zero_test (in_dir "signed_zero.sqlite"));
       guard "audit" (fun () -> audit_test in_dir));
  if !failures > 0
  then (
    Printf.printf "%d check(s) failed\n" !failures;
    exit 1)
  else print_endline "all ledger transition checks passed"
;;

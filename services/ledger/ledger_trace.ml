(* Random synthetic scripts against the forecast ledger writer, printed for the Lean
   model to replay (services/proofs/Fabric/LedgerReplay.lean, wiki/systems/ledger.md).

   Usage: ledger-trace [--seed N] [--scripts K] > TRACE; ledger-spec TRACE

   One tab-separated record per line; times are microseconds since the Unix epoch and
   "content" joins every other hashed column, so equal content means equal payload:
     begin NAME
     legacy-forecast ID SUBMITTED HORIZON CONTENT PREV ENTRY   rows present before open
     legacy-resolution ID RESOLVED OUTCOME
     open LEGACY_SEQ
     submit NOW ID HORIZON CONTENT (ok PREV ENTRY | err KIND)
     resolve NOW ID OUTCOME (ok | err KIND)
     verify BOOL                                verify_chain on the ledger
     mutate WHAT rejected|committed             raw UPDATE/DELETE on a non-empty table
     tamper INDEX FIELD VALUE verify BOOL       verify_chain on an edited copy
     forecast-row ... / resolution-row ...      final contents, in seq order
     end
   NOW is the clock reading the writer used. Simulation scripts control it exactly. Live
   scripts (legacy rows, system clock) report the stored time for commits and a reading
   taken after the call for rejections; their inputs sit a day away from any boundary.
   The scripts never write timestamp spellings other than the writer's own, which the
   model (instants, not text) does not distinguish. *)

open Ledger

let die m =
  prerr_endline ("ledger-trace: " ^ m);
  exit 1
;;

let get what = function
  | Ok v -> v
  | Error e -> die (what ^ ": " ^ error_to_string e)
;;

let emit fields = print_endline (String.concat "\t" fields)
let us t = string_of_int (Time.to_unix_us t)

let time_of_us n =
  match Time.of_unix_us n with
  | Ok t -> t
  | Error m -> die m
;;

let iso_us s =
  match Time.of_iso s with
  | Ok t -> us t
  | Error m -> die m
;;

let day = 86_400_000_000

let err_kind = function
  | Clock_backwards -> "clock-backwards"
  | Horizon_not_after_submission -> "horizon-not-after-submission"
  | Resolution_window -> "resolution-window"
  | Unknown_forecast -> "unknown-forecast"
  | Legacy_forecast -> "legacy-forecast"
  | Constraint _ -> "duplicate"
  | Bad_outcome _ -> "bad-outcome"
  | e -> die ("unexpected rejection: " ^ error_to_string e)
;;

let content ~pod ~entity ~target ~prob ~crowd ~rationale =
  String.concat
    "|"
    [ pod
    ; entity
    ; target
    ; Printf.sprintf "%h" prob
    ; (match crowd with
       | None -> "none"
       | Some c -> Printf.sprintf "%h" c)
    ; rationale
    ]
;;

(* Raw SQLite access, outside the writer. *)
let with_raw path f =
  let db = Sqlite3.db_open path in
  Fun.protect ~finally:(fun () -> ignore (Sqlite3.db_close db)) (fun () -> f db)
;;

let raw_exec path sql = with_raw path (fun db -> Sqlite3.exec db sql = Sqlite3.Rc.OK)

let raw_rows path sql =
  with_raw path (fun db ->
    let rows = ref [] in
    let rc =
      Sqlite3.exec_no_headers db ~cb:(fun row -> rows := Array.to_list row :: !rows) sql
    in
    if rc <> Sqlite3.Rc.OK then die (sql ^ ": " ^ Sqlite3.errmsg db);
    List.rev !rows)
;;

let cell = function
  | Some s -> s
  | None -> "none"
;;

let forecast_rows path =
  List.map
    (function
      | [ id; sub; hor; pod; entity; target; prob; crowd; rationale; prev; entry ] ->
        let prob = float_of_string (cell prob) in
        let crowd = Option.map float_of_string crowd in
        [ cell id
        ; iso_us (cell sub)
        ; iso_us (cell hor)
        ; content
            ~pod:(cell pod)
            ~entity:(cell entity)
            ~target:(cell target)
            ~prob
            ~crowd
            ~rationale:(cell rationale)
        ; cell prev
        ; cell entry
        ]
      | _ -> die "unexpected forecasts row")
    (raw_rows
       path
       "SELECT forecast_id, submitted_at, horizon_end, pod_id, entity_id, target_event, \
        printf('%!.17g', prob_estimate), CASE WHEN crowd_baseline IS NULL THEN NULL ELSE \
        printf('%!.17g', crowd_baseline) END, rationale_citations, prev_hash, entry_hash \
        FROM forecasts ORDER BY seq")
;;

let resolution_rows path =
  List.map
    (function
      | [ id; at; outcome ] -> [ cell id; iso_us (cell at); cell outcome ]
      | _ -> die "unexpected resolutions row")
    (raw_rows
       path
       "SELECT forecast_id, resolved_at, outcome FROM resolutions ORDER BY seq")
;;

let copy_file src dst =
  let ic = open_in_bin src in
  let s = really_input_string ic (in_channel_length ic) in
  close_in ic;
  let oc = open_out_bin dst in
  output_string oc s;
  close_out oc
;;

type script =
  { st : Random.State.t
  ; path : string
  ; mutable ledger : t
  ; mutable ids : string list (* every forecast id written, any order *)
  ; mutable next_id : int
  }

let pick st xs = List.nth xs (Random.State.int st (List.length xs))
let chance st p = Random.State.float st 1.0 < p

let random_forecast s ~horizon =
  let st = s.st in
  let id =
    if s.ids <> [] && chance st 0.08
    then pick st s.ids
    else (
      s.next_id <- s.next_id + 1;
      Printf.sprintf "f%03d" s.next_id)
  in
  let crowd = if chance st 0.5 then Some (Random.State.float st 1.0) else None in
  let citations =
    if chance st 0.5
    then []
    else [ `Assoc [ "src", `String (pick st [ "a"; "b\u{e9}" ]) ] ]
  in
  ( id
  , forecast
      ?crowd_baseline:crowd
      ~forecast_id:id
      ~pod_id:(pick st [ "pod_a"; "pod_b" ])
      ~entity_id:(pick st [ "ent_1"; "ent_2" ])
      ~target_event:(pick st [ "UP"; "DOWN" ])
      ~horizon_end:horizon
      ~prob_estimate:(Random.State.float st 1.0)
      ~rationale_citations:citations
      () )
;;

let forecast_content (f : forecast) =
  content
    ~pod:f.pod_id
    ~entity:f.entity_id
    ~target:f.target_event
    ~prob:f.prob_estimate
    ~crowd:f.crowd_baseline
    ~rationale:(get "citations" (canonical_json (`List f.rationale_citations)))
;;

(* [now] gives the clock reading to report: exact for simulation, a later reading for a
   live rejection. *)
let submit s ~now ~horizon =
  let id, f = random_forecast s ~horizon in
  let fields = [ "submit"; ""; id; us horizon; forecast_content f ] in
  match submit_forecast s.ledger f with
  | Ok e ->
    s.ids <- id :: s.ids;
    emit
      (List.mapi (fun i x -> if i = 1 then iso_us e.submitted_at else x) fields
       @ [ "ok"; e.prev_hash; e.entry_hash ])
  | Error err ->
    emit
      (List.mapi (fun i x -> if i = 1 then now () else x) fields @ [ "err"; err_kind err ])
;;

let resolve s ~now ~id =
  let st = s.st in
  let outcome = if chance st 0.05 then pick st [ -1; 2 ] else Random.State.int st 2 in
  let evidence = sha256_hex id in
  let r = resolve_forecast s.ledger ~forecast_id:id ~outcome ~evidence_hash:evidence in
  let at = now () in
  match r with
  | Ok () ->
    let stored =
      match
        raw_rows
          s.path
          (Printf.sprintf
             "SELECT resolved_at FROM resolutions WHERE forecast_id = '%s'"
             id)
      with
      | [ [ Some t ] ] -> iso_us t
      | _ -> die "resolution not stored"
    in
    emit [ "resolve"; stored; id; string_of_int outcome; "ok" ]
  | Error err -> emit [ "resolve"; at; id; string_of_int outcome; "err"; err_kind err ]
;;

let resolve_target s =
  if s.ids = [] || chance s.st 0.05 then "missing" else pick s.st s.ids
;;

let finish s ~mode ~tmp =
  emit [ "verify"; string_of_bool (get "verify" (verify_chain s.ledger)) ];
  let forecasts = forecast_rows s.path in
  let n = List.length forecasts in
  if n > 0
  then (
    let attempt what sql =
      emit [ "mutate"; what; (if raw_exec s.path sql then "committed" else "rejected") ]
    in
    attempt "update-forecast" "UPDATE forecasts SET pod_id = pod_id || 'x' WHERE seq = 1";
    attempt "delete-forecasts" "DELETE FROM forecasts";
    if resolution_rows s.path <> []
    then (
      attempt "update-resolution" "UPDATE resolutions SET outcome = 1 - outcome";
      attempt "delete-resolutions" "DELETE FROM resolutions"));
  let hashes = List.map (fun r -> List.nth r 5) forecasts in
  for k = 1 to if n = 0 then 0 else 3 do
    let i = Random.State.int s.st n in
    let copy = Filename.concat tmp (Printf.sprintf "tamper%d.sqlite" k) in
    copy_file s.path copy;
    let seq = i + 1 in
    let row = List.nth forecasts i in
    let field, value, sql =
      match Random.State.int s.st 7 with
      | 0 ->
        let v = List.nth row 0 ^ "x" in
        ( "id"
        , v
        , Printf.sprintf "UPDATE forecasts SET forecast_id = '%s' WHERE seq = %d" v seq )
      | 1 ->
        let t = int_of_string (List.nth row 1) + 1 in
        ( "submitted"
        , string_of_int t
        , Printf.sprintf
            "UPDATE forecasts SET submitted_at = '%s' WHERE seq = %d"
            (Time.to_iso (time_of_us t))
            seq )
      | 2 ->
        let t = int_of_string (List.nth row 2) + 1 in
        ( "horizon"
        , string_of_int t
        , Printf.sprintf
            "UPDATE forecasts SET horizon_end = '%s' WHERE seq = %d"
            (Time.to_iso (time_of_us t))
            seq )
      | 3 ->
        ( "content"
        , ""
        , Printf.sprintf "UPDATE forecasts SET pod_id = 'pod_z' WHERE seq = %d" seq )
      | 4 ->
        let v = pick s.st (String.make 64 'f' :: genesis_hash :: hashes) in
        ( "prev"
        , v
        , Printf.sprintf "UPDATE forecasts SET prev_hash = '%s' WHERE seq = %d" v seq )
      | 5 ->
        (* entry_hash is UNIQUE: only values no other row holds *)
        let v = pick s.st [ String.make 64 'f'; genesis_hash; List.nth row 5 ] in
        ( "entry"
        , v
        , Printf.sprintf "UPDATE forecasts SET entry_hash = '%s' WHERE seq = %d" v seq )
      | _ -> "delete", "-", Printf.sprintf "DELETE FROM forecasts WHERE seq = %d" seq
    in
    (* The writer's own triggers would refuse the edit, as checked above. *)
    if
      not
        (raw_exec
           copy
           ("DROP TRIGGER forecasts_no_update; DROP TRIGGER forecasts_no_delete; " ^ sql))
    then die ("tamper failed: " ^ sql);
    let value =
      if field = "content" then List.nth (List.nth (forecast_rows copy) i) 3 else value
    in
    let verdict =
      match verify_chain (attach mode copy ~legacy_seq:(legacy_seq s.ledger)) with
      | Ok b -> string_of_bool b
      | Error e -> die ("verify on tampered copy: " ^ error_to_string e)
    in
    emit [ "tamper"; string_of_int i; field; value; "verify"; verdict ];
    Sys.remove copy
  done;
  List.iter (fun r -> emit ("forecast-row" :: r)) (forecast_rows s.path);
  List.iter (fun r -> emit ("resolution-row" :: r)) (resolution_rows s.path);
  emit [ "end" ]
;;

let base = 1_735_689_600_000_000 (* 2025-01-01T00:00:00Z *)

(* Simulated clock: ties, small and large steps, and occasional rollback. *)
let simulation_script st ~tmp ~name =
  let path = Filename.concat tmp "sim.sqlite" in
  let clock = ref (base + Random.State.full_int st day) in
  let mode = Simulation (fun () -> time_of_us !clock) in
  let ledger = get "open simulation" (open_ledger mode path) in
  let s = { st; path; ledger; ids = []; next_id = 0 } in
  emit [ "begin"; name ];
  emit [ "open"; string_of_int (legacy_seq ledger) ];
  let now () = string_of_int !clock in
  for _ = 1 to 5 + Random.State.int st 30 do
    (clock
     := match Random.State.int st 10 with
        | 0 -> !clock
        | 1 -> !clock - Random.State.full_int st day - 1
        | 2 -> !clock + Random.State.int st 1000
        | _ -> !clock + Random.State.full_int st (3 * day));
    if chance st 0.55
    then (
      let horizon = !clock + Random.State.full_int st (6 * day) - day in
      submit s ~now ~horizon:(time_of_us horizon))
    else resolve s ~now ~id:(resolve_target s);
    if chance st 0.1
    then emit [ "verify"; string_of_bool (get "verify" (verify_chain ledger)) ]
  done;
  finish s ~mode ~tmp;
  Sys.remove path
;;

(* Legacy rows written under a simulated clock far from today, then the origin row
   dropped so the next live open marks them untrusted. *)
let live_script st ~tmp ~name =
  let path = Filename.concat tmp "live.sqlite" in
  let start =
    if chance st 0.5
    then 4_102_444_800_000_000 (* 2100-01-01: legacy rows dated after any live write *)
    else 946_684_800_000_000 (* 2000-01-01 *)
  in
  let clock = ref start in
  let sim =
    get "open legacy" (open_ledger (Simulation (fun () -> time_of_us !clock)) path)
  in
  let s = { st; path; ledger = sim; ids = []; next_id = 0 } in
  for _ = 1 to Random.State.int st 4 do
    clock := !clock + Random.State.full_int st day;
    let id, f = random_forecast s ~horizon:(time_of_us (!clock + day)) in
    (match submit_forecast sim f with
     | Ok _ -> s.ids <- id :: s.ids
     | Error _ -> ());
    if chance st 0.5
    then (
      clock := !clock + (2 * day);
      ignore
        (resolve_forecast sim ~forecast_id:id ~outcome:1 ~evidence_hash:(sha256_hex id)))
  done;
  if not (raw_exec path "DROP TABLE ledger_origin") then die "drop ledger_origin";
  emit [ "begin"; name ];
  List.iter (fun r -> emit ("legacy-forecast" :: r)) (forecast_rows path);
  List.iter (fun r -> emit ("legacy-resolution" :: r)) (resolution_rows path);
  let ledger = get "open live" (open_ledger Live path) in
  s.ledger <- ledger;
  emit [ "open"; string_of_int (legacy_seq ledger) ];
  let wall () = Float.to_int (Unix.gettimeofday () *. 1e6) in
  let now () = string_of_int (wall ()) in
  for _ = 1 to 3 + Random.State.int st 8 do
    if chance st 0.5
    then (
      let horizon = wall () + if chance st 0.8 then day else -day in
      submit s ~now ~horizon:(time_of_us horizon))
    else resolve s ~now ~id:(resolve_target s)
  done;
  finish s ~mode:Live ~tmp;
  Sys.remove path
;;

let () =
  let seed = ref 1
  and scripts = ref 200 in
  Arg.parse
    [ "--seed", Arg.Set_int seed, "N random seed (default 1)"
    ; "--scripts", Arg.Set_int scripts, "K number of scripts (default 200)"
    ]
    (fun a -> die ("unexpected argument " ^ a))
    "ledger-trace [--seed N] [--scripts K]";
  let st = Random.State.make [| !seed |] in
  let tmp = Filename.temp_dir "ledger_trace" "" in
  for i = 1 to !scripts do
    let name = Printf.sprintf "%d/%d" !seed i in
    if i mod 10 = 0
    then live_script st ~tmp ~name:(name ^ "-live")
    else simulation_script st ~tmp ~name:(name ^ "-" ^ "sim")
  done;
  Unix.rmdir tmp
;;

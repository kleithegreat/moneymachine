(* One JSON request on stdin, one JSON reply on stdout: the writer behind
   fabric/ledger.py (wiki/systems/ledger.md). Exit 0 with {"ok": _}, 2 with
   {"error": {"kind", "message"}}, 1 when stdin is not one JSON value. *)

open Ledger

exception Bad_request of string

(* A read in a simulation never consults the clock; a write without one is refused
   before the ledger runs. *)
exception No_clock

let bad fmt = Printf.ksprintf (fun m -> raise (Bad_request m)) fmt

let reply ~code json =
  print_endline (Yojson.Safe.to_string json);
  exit code
;;

let fail_with kind message =
  reply
    ~code:2
    (`Assoc [ "error", `Assoc [ "kind", `String kind; "message", `String message ] ])
;;

(* Python callers raise ValueError, IntegrityError, DatabaseError or OSError. *)
let kind = function
  | Constraint _ -> "integrity"
  | Sqlite _ -> "sqlite"
  | Io _ -> "io"
  | _ -> "value"
;;

let get = function
  | Ok v -> v
  | Error e -> fail_with (kind e) (error_to_string e)
;;

let field req name =
  match req with
  | `Assoc kv -> Option.value (List.assoc_opt name kv) ~default:`Null
  | _ -> bad "request must be a JSON object"
;;

let string_field req name =
  match field req name with
  | `String s -> s
  | _ -> bad "%s must be a string" name
;;

let string_opt req name =
  match field req name with
  | `Null -> None
  | `String s -> Some s
  | _ -> bad "%s must be a string or null" name
;;

let int_field req name =
  match field req name with
  | `Int n -> n
  | _ -> bad "%s must be an integer" name
;;

let float_of name = function
  | `Float f -> f
  | `Int n -> Float.of_int n
  | _ -> bad "%s must be a number" name
;;

let time name s =
  match Time.of_iso s with
  | Ok t -> t
  | Error m -> bad "%s: %s" name m
;;

let mode req =
  match field req "simulation", string_opt req "clock" with
  | `Bool true, Some c ->
    let now = time "clock" c in
    Simulation (fun () -> now)
  | `Bool true, None -> Simulation (fun () -> raise No_clock)
  | `Bool false, None -> Live
  | `Bool false, Some _ -> bad "a live ledger reads the system clock"
  | _ -> bad "simulation must be a boolean"
;;

let float_opt_json = function
  | None -> `Null
  | Some f -> `Float f
;;

let entry_json (e : entry) =
  `Assoc
    [ "seq", `Int e.seq
    ; "forecast_id", `String e.forecast_id
    ; "pod_id", `String e.pod_id
    ; "submitted_at", `String e.submitted_at
    ; "entity_id", `String e.entity_id
    ; "target_event", `String e.target_event
    ; "horizon_end", `String e.horizon_end
    ; "prob_estimate", `Float e.prob_estimate
    ; "crowd_baseline", float_opt_json e.crowd_baseline
    ; "rationale_citations", `List e.rationale_citations
    ; "prev_hash", `String e.prev_hash
    ; "entry_hash", `String e.entry_hash
    ]
;;

(* Python's score_summary omits a score that has no data. *)
let summary_json (s : summary) =
  let present = List.filter_map (fun (k, v) -> Option.map (fun f -> k, `Float f) v) in
  `Assoc
    ([ "total_forecasts", `Int s.total_forecasts
     ; "resolved_count", `Int s.resolved_count
     ; "excluded_count", `Int s.excluded_count
     ; "simulation", `Bool s.simulation
     ]
     @ present
         [ "mean_brier", s.mean_brier
         ; "mean_log_loss", s.mean_log_loss
         ; "crowd_mean_brier", s.crowd_mean_brier
         ; "brier_skill_vs_crowd", s.brier_skill_vs_crowd
         ])
;;

let submit ledger req =
  let citations =
    match field req "rationale_citations" with
    | `List l -> l
    | _ -> bad "rationale_citations must be a list"
  in
  let f =
    forecast
      ?crowd_baseline:
        (match field req "crowd_baseline" with
         | `Null -> None
         | v -> Some (float_of "crowd_baseline" v))
      ?forecast_id:(string_opt req "forecast_id")
      ~pod_id:(string_field req "pod_id")
      ~entity_id:(string_field req "entity_id")
      ~target_event:(string_field req "target_event")
      ~horizon_end:(time "horizon_end" (string_field req "horizon_end"))
      ~prob_estimate:(float_of "prob_estimate" (field req "prob_estimate"))
      ~rationale_citations:citations
      ()
  in
  entry_json (get (submit_forecast ledger f))
;;

let handle req =
  let path = string_field req "path" in
  let mode = mode req in
  let op = string_field req "op" in
  if op = "open"
  then (
    let ledger = get (open_ledger mode path) in
    `Assoc
      [ "legacy_seq", `Int (legacy_seq ledger)
      ; "simulation", `Bool (is_simulation ledger)
      ])
  else (
    let ledger = attach mode path ~legacy_seq:(int_field req "legacy_seq") in
    let pod_id = string_opt req "pod_id" in
    let needs_clock () =
      match mode with
      | Simulation _ when field req "clock" = `Null -> raise No_clock
      | _ -> ()
    in
    match op with
    | "submit" ->
      needs_clock ();
      submit ledger req
    | "resolve" ->
      needs_clock ();
      get
        (resolve_forecast
           ledger
           ~forecast_id:(string_field req "forecast_id")
           ~outcome:(int_field req "outcome")
           ~evidence_hash:(string_field req "evidence_hash"));
      `Null
    | "verify" -> `Bool (get (verify_chain ledger))
    | "count" -> `Int (get (count_forecasts ?pod_id ledger))
    | "score" -> summary_json (get (score_summary ?pod_id ledger))
    | _ -> bad "unknown op %S" op)
;;

let () =
  let req =
    match Yojson.Safe.from_channel stdin with
    | j -> j
    | exception Yojson.Json_error m ->
      prerr_endline ("forecast-ledger: request is not JSON: " ^ m);
      exit 1
  in
  match handle req with
  | result -> reply ~code:0 (`Assoc [ "ok", result ])
  | exception Bad_request m -> fail_with "value" m
  | exception No_clock -> fail_with "value" "a simulation write needs a clock reading"
;;

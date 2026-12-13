(* Deterministic cross-runtime parity fixture for fabric/transition/ledger.ml.

   Usage: parity.exe NEW_DB_PATH

   Writes a simulation ledger to NEW_DB_PATH, which must not exist yet. Prints one
   JSON object per line on stdout for each successful transition, in order. Exits
   non-zero on any failure; a partial database may then remain. Synthetic data only.

   Replay into fabric/ledger.py on a fresh path:
     open     ForecastLedger(path, clock=lambda: current)  (simulation)
     submit   current = datetime.fromisoformat(clock)
              submit_forecast(forecast_id, pod_id, entity_id, target_event,
                horizon_end=horizon_end_input, prob_estimate, crowd_baseline,
                rationale_citations)
     resolve  current = datetime.fromisoformat(clock)
              resolve_forecast(forecast_id, outcome, evidence_hash_input)
     summary  verify_chain(), count_forecasts(), count_forecasts(pod) for each key
              of count_forecasts_by_pod, score_summary()
   Then compare the SQLite rows. Expected stored values: clock_utc (= submitted_at
   or resolved_at), horizon_end, rationale_json, prev_hash, entry_hash,
   evidence_hash. The *_repr fields are Python repr() of the float fields.
   Citations include -0.0 (TEXT keeps "-0.0"); prob_estimate and crowd_baseline
   never do, since SQLite REAL storage drops the sign (see ledger.ml). *)

open Ledger

let die m =
  prerr_endline ("parity: " ^ m);
  exit 1
;;

let get what = function
  | Ok v -> v
  | Error e -> die (what ^ ": " ^ error_to_string e)
;;

let time s =
  match Time.of_iso s with
  | Ok t -> t
  | Error m -> die m
;;

let float_field name = function
  | None -> [ name, `Null; name ^ "_repr", `Null ]
  | Some f ->
    [ name, `Float f; name ^ "_repr", `String (get name (canonical_json (`Float f))) ]
;;

let emit fields = print_endline (Yojson.Safe.to_string (`Assoc fields))

type step =
  | Submit of
      { clock : string
      ; id : string
      ; pod : string
      ; entity : string
      ; event : string
      ; horizon : string
      ; prob : float
      ; crowd : float option
      ; citations : Yojson.Safe.t list
      }
  | Resolve of
      { clock : string
      ; id : string
      ; outcome : int
      ; evidence : string
      }

let pod_unicode = "pod_caf\u{e9}"
let pod_ascii = "pod_ascii"

(* UTC clocks never decrease; equal instants written with different offsets. *)
let steps =
  [ Submit
      { clock = "2024-02-28T23:59:59.5-01:00"
      ; id = "parity-0001"
      ; pod = pod_unicode
      ; entity = "ent_\u{65e5}\u{672c}"
      ; event = "EVENT_\u{1F4C8}_UP"
      ; horizon = "2024-12-31T23:30:00.123-05:45"
      ; prob = 1e-05
      ; crowd = Some 0.5
      ; citations =
          [ `Assoc
              [ "doc_id", `String "d1"
              ; "quote", `String "na\u{ef}ve \"quoted\" \\ back\tslash\n/"
              ; ( "meta"
                , `Assoc
                    [ ( "tags"
                      , `List
                          [ `String "\u{3b1}"; `String "\u{1F600}"; `String "\u{10FFFF}" ]
                      )
                    ; "score", `Float 1.5e-07
                    ; "big", `Float 1e16
                    ; "n", `Int 3
                    ; "ok", `Bool true
                    ; "none", `Null
                    ] )
              ]
          ; `Assoc
              [ "doc_id", `String "d2"
              ; "Z", `String "upper"
              ; "\u{e9}", `String "latin key"
              ; "\u{ffff}", `String "bmp max key"
              ; "\u{1F600}", `String "astral key"
              ; "\u{2028}", `String "line separator key"
              ]
          ]
      }
  ; Submit
      { clock = "2024-03-01T00:00:00Z"
      ; id = "parity-0002"
      ; pod = pod_ascii
      ; entity = "ent\x01\x7f"
      ; event = "tab\there \"q\" back\\slash /slash \b\012\r\n"
      ; horizon = "2025-06-30T12:00:00.000001+14:00"
      ; prob = 0.30000000000000004
      ; crowd = Some 2.5e-16
      ; citations =
          [ `Assoc
              [ ( "values"
                , `List
                    [ `Float 1e15
                    ; `Float 9999999999999998.0
                    ; `Float 123456789012345.6
                    ; `Float 0.0001
                    ; `Float 1e-05
                    ; `Float 1e22
                    ; `Float (-2.5e-300)
                    ; `Float 5e-324
                    ; `Float 1.7976931348623157e308
                    ; `Float 9.5367431640625e-07
                    ; `Float (-1.0)
                    ; `Float 0.0
                    ; `Float (-0.0)
                    ; `Float (-5e-324)
                    ; `Int 0
                    ; `Int (-42)
                    ; `Int max_int
                    ] )
              ]
          ]
      }
  ; Submit
      { clock = "2024-03-01T05:30:00+05:30"
      ; id = "parity-0003"
      ; pod = pod_unicode
      ; entity = "ent_\u{1F9EA}"
      ; event = "EVENT_\u{1F52C}"
      ; horizon = "2024-03-01T00:00:00.000001Z"
      ; prob = 0.75
      ; crowd = None
      ; citations =
          [ `Assoc
              [ "doc_id", `String "d3"
              ; ( "nested"
                , `List
                    [ `List
                        [ `Assoc [ "deep", `List [ `String "\u{80}\u{7ff}\u{800}" ] ] ]
                    ; `List []
                    ; `Assoc []
                    ] )
              ]
          ]
      }
  ; Resolve
      { clock = "2024-02-29T19:00:00.000001-05:00"
      ; id = "parity-0003"
      ; outcome = 1
      ; evidence = String.uppercase_ascii (sha256_hex "synthetic evidence alpha")
      }
  ; Resolve
      { clock = "2025-01-01T05:15:00.123+00:00"
      ; id = "parity-0001"
      ; outcome = 0
      ; evidence = sha256_hex "synthetic evidence beta"
      }
  ; Submit
      { clock = "2025-01-01T05:15:00.123456Z"
      ; id = "parity-0004"
      ; pod = pod_ascii
      ; entity = "ent_4"
      ; event = "EVENT_MAX_HORIZON"
      ; horizon = "9999-12-31T23:59:59.999999+00:00"
      ; prob = 1.0
      ; crowd = Some 0.0
      ; citations = []
      }
  ; Resolve
      { clock = "2025-06-29T22:00:00.000001+00:00"
      ; id = "parity-0002"
      ; outcome = 1
      ; evidence = sha256_hex "synthetic evidence gamma"
      }
  ]
;;

let run path =
  let now = ref (time "2024-02-28T23:59:59.5-01:00") in
  let ledger = get "open" (open_ledger (Simulation (fun () -> !now)) path) in
  emit [ "op", `String "open"; "simulation", `Bool (is_simulation ledger) ];
  List.iter
    (function
      | Submit s ->
        now := time s.clock;
        let e =
          get
            ("submit " ^ s.id)
            (submit_forecast
               ledger
               (forecast
                  ?crowd_baseline:s.crowd
                  ~forecast_id:s.id
                  ~pod_id:s.pod
                  ~entity_id:s.entity
                  ~target_event:s.event
                  ~horizon_end:(time s.horizon)
                  ~prob_estimate:s.prob
                  ~rationale_citations:s.citations
                  ()))
        in
        emit
          ([ "op", `String "submit"
           ; "seq", `Int e.seq
           ; "clock", `String s.clock
           ; "clock_utc", `String (Time.to_iso !now)
           ; "forecast_id", `String e.forecast_id
           ; "pod_id", `String e.pod_id
           ; "entity_id", `String e.entity_id
           ; "target_event", `String e.target_event
           ; "horizon_end_input", `String s.horizon
           ; "horizon_end", `String e.horizon_end
           ]
           @ float_field "prob_estimate" (Some e.prob_estimate)
           @ float_field "crowd_baseline" e.crowd_baseline
           @ [ "rationale_citations", `List e.rationale_citations
             ; ( "rationale_json"
               , `String (get "rationale" (canonical_json (`List e.rationale_citations)))
               )
             ; "submitted_at", `String e.submitted_at
             ; "prev_hash", `String e.prev_hash
             ; "entry_hash", `String e.entry_hash
             ])
      | Resolve r ->
        now := time r.clock;
        get
          ("resolve " ^ r.id)
          (resolve_forecast
             ledger
             ~forecast_id:r.id
             ~outcome:r.outcome
             ~evidence_hash:r.evidence);
        emit
          [ "op", `String "resolve"
          ; "clock", `String r.clock
          ; "clock_utc", `String (Time.to_iso !now)
          ; "forecast_id", `String r.id
          ; "outcome", `Int r.outcome
          ; "evidence_hash_input", `String r.evidence
          ; "evidence_hash", `String (String.lowercase_ascii r.evidence)
          ; "resolved_at", `String (Time.to_iso !now)
          ])
    steps;
  let verified = get "verify_chain" (verify_chain ledger) in
  if not verified then die "chain does not verify";
  let s = get "score_summary" (score_summary ledger) in
  let opt name = function
    | None -> []
    | Some v -> [ name, `Float v ]
  in
  emit
    [ "op", `String "summary"
    ; "verify_chain", `Bool verified
    ; "count_forecasts", `Int (get "count" (count_forecasts ledger))
    ; ( "count_forecasts_by_pod"
      , `Assoc
          (List.map
             (fun pod_id -> pod_id, `Int (get "count" (count_forecasts ~pod_id ledger)))
             [ pod_unicode; pod_ascii ]) )
    ; ( "score_summary"
      , `Assoc
          ([ "total_forecasts", `Int s.total_forecasts
           ; "resolved_count", `Int s.resolved_count
           ; "excluded_count", `Int s.excluded_count
           ; "simulation", `Bool s.simulation
           ]
           @ opt "mean_brier" s.mean_brier
           @ opt "mean_log_loss" s.mean_log_loss
           @ opt "crowd_mean_brier" s.crowd_mean_brier
           @ opt "brier_skill_vs_crowd" s.brier_skill_vs_crowd) )
    ]
;;

let () =
  match Sys.argv with
  | [| _; path |] ->
    if Sys.file_exists path
    then (
      prerr_endline ("parity: refusing to overwrite existing " ^ path);
      exit 2);
    run path
  | _ ->
    prerr_endline "usage: parity.exe NEW_DB_PATH";
    exit 2
;;

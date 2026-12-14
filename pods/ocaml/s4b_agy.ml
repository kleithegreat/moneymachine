(* Strict parser/adapter converting an `agy --output-format json` envelope
   (and optional companion `transcript.jsonl`) into one Proposal_lock.attempt
   JSONL line compatible with `s4b_cli.ml`'s `attempt_of_json`.

   Observed `agy 1.5.21` stdout JSON omits served model and USD cost (see
   `audit/context/2026-12-14-agy-attestation.md`). This adapter fails closed
   when served model or cost is missing unless corroborated by a verified
   companion transcript / explicit `--cost-micros`, and records every source
   in the canonicalized `attestation` JSON object. *)

let fail fmt = Printf.ksprintf failwith fmt
let read_file path = In_channel.with_open_bin path In_channel.input_all
let sha256 s = Digestif.SHA256.(to_hex (digest_string s))

let unique what keys =
  if List.length (List.sort_uniq String.compare keys) <> List.length keys
  then fail "s4b_agy: %s: repeated key" what
;;

let as_object what : Yojson.Safe.t -> (string * Yojson.Safe.t) list = function
  | `Assoc kv ->
    unique what (List.map fst kv);
    kv
  | _ -> fail "s4b_agy: %s: expected a JSON object" what
;;

let rec canonical : Yojson.Safe.t -> Yojson.Safe.t = function
  | `Assoc kv ->
    unique "json" (List.map fst kv);
    `Assoc
      (List.map (fun (k, v) -> k, canonical v) kv
       |> List.sort (fun (a, _) (b, _) -> String.compare a b))
  | `List xs -> `List (List.map canonical xs)
  | json -> json
;;

let non_blank what = function
  | `String s when String.trim s <> "" -> s
  | _ -> fail "s4b_agy: %s: expected a non-empty string" what
;;

let nonneg_int what = function
  | `Int i when i >= 0 -> i
  | _ -> fail "s4b_agy: %s: expected a nonnegative integer" what
;;

let nonneg_float what = function
  | `Float x when Float.is_finite x && x >= 0. -> x
  | `Int i when i >= 0 -> float i
  | _ -> fail "s4b_agy: %s: expected a finite nonnegative number" what
;;

let usd_to_micros what json =
  let x = nonneg_float what json in
  if x > 1e9 then fail "s4b_agy: %s: value out of range" what;
  int_of_float (Float.round (x *. 1_000_000.))
;;

let bool_field what = function
  | `Bool b -> b
  | _ -> fail "s4b_agy: %s: expected a boolean" what
;;

type error_mode =
  | Reject
  | Map_outcome

type outcome =
  | Reply of string
  | Timeout
  | Failed

type transcript_info =
  { served : string
  ; input_tokens : int
  ; output_tokens : int
  ; sha256 : string
  }

(* Companion `agy 1.5.21` transcript.jsonl validation:
   - At least one MODEL PLANNER_RESPONSE record
   - Every PLANNER_RESPONSE carries the same non-empty `model`
   - Any `tool_calls` entry must be `"finish"` (no external tool/evaluator calls)
   - Sums `input_tokens` and `output_tokens` across PLANNER_RESPONSE steps *)
let parse_transcript_text text =
  let lines =
    String.split_on_char '\n' text
    |> List.mapi (fun i line -> i + 1, line)
    |> List.filter (fun (_, line) -> String.trim line <> "")
  in
  if lines = [] then failwith "s4b_agy: transcript is empty";
  let step (models, in_tok, out_tok, count) (lineno, line) =
    let json =
      try Yojson.Safe.from_string line with
      | Yojson.Json_error m -> fail "s4b_agy: transcript line %d: %s" lineno m
    in
    let kv = as_object (Printf.sprintf "transcript line %d" lineno) json in
    let source = List.assoc_opt "source" kv in
    let typ = List.assoc_opt "type" kv in
    match source, typ with
    | Some (`String "MODEL"), Some (`String "PLANNER_RESPONSE") ->
      let model =
        match List.assoc_opt "model" kv with
        | Some v -> non_blank "transcript model" v
        | None -> fail "s4b_agy: transcript line %d: missing model" lineno
      in
      let i_tok =
        match List.assoc_opt "input_tokens" kv with
        | Some v -> nonneg_int "transcript input_tokens" v
        | None -> fail "s4b_agy: transcript line %d: missing input_tokens" lineno
      in
      let o_tok =
        match List.assoc_opt "output_tokens" kv with
        | Some v -> nonneg_int "transcript output_tokens" v
        | None -> fail "s4b_agy: transcript line %d: missing output_tokens" lineno
      in
      (match List.assoc_opt "tool_calls" kv with
       | None | Some `Null -> ()
       | Some (`List calls) ->
         List.iter
           (fun call ->
              let ckv = as_object "transcript tool_call" call in
              match List.assoc_opt "name" ckv with
              | Some (`String "finish") -> ()
              | Some (`String other) ->
                fail "s4b_agy: transcript line %d: disallowed tool call %s" lineno other
              | _ -> fail "s4b_agy: transcript line %d: malformed tool_call" lineno)
           calls
       | Some _ -> fail "s4b_agy: transcript line %d: tool_calls must be a list" lineno);
      model :: models, in_tok + i_tok, out_tok + o_tok, count + 1
    | _ -> models, in_tok, out_tok, count
  in
  let models, input_tokens, output_tokens, count =
    List.fold_left step ([], 0, 0, 0) lines
  in
  if count = 0 then failwith "s4b_agy: transcript contains no PLANNER_RESPONSE";
  match List.sort_uniq String.compare models with
  | [ served ] -> { served; input_tokens; output_tokens; sha256 = sha256 text }
  | _ -> failwith "s4b_agy: transcript contains multiple served models"
;;

let extract_request_id kv =
  let conv =
    Option.map (non_blank "conversation_id") (List.assoc_opt "conversation_id" kv)
  and sess = Option.map (non_blank "session_id") (List.assoc_opt "session_id" kv) in
  match conv, sess with
  | Some a, Some b when a = b -> a
  | Some _, Some _ -> failwith "s4b_agy: conversation_id and session_id disagree"
  | Some a, None | None, Some a -> a
  | None, None -> failwith "s4b_agy: missing conversation_id / session_id"
;;

let is_timeout_label s =
  let u = String.uppercase_ascii (String.trim s) in
  u = "TIMEOUT" || u = "TIMED_OUT" || u = "ERROR_TIMEOUT"
;;

(* Returns (`Ok label | `Timeout label | `Failed label) *)
let extract_status kv =
  let status_opt = Option.map (non_blank "status") (List.assoc_opt "status" kv)
  and subtype_opt = Option.map (non_blank "subtype") (List.assoc_opt "subtype" kv)
  and is_err_opt = Option.map (bool_field "is_error") (List.assoc_opt "is_error" kv) in
  match status_opt, is_err_opt with
  | Some "SUCCESS", Some true ->
    failwith "s4b_agy: contradictory status=SUCCESS and is_error=true"
  | Some "SUCCESS", (None | Some false) ->
    (match subtype_opt with
     | Some sub when is_timeout_label sub ->
       failwith "s4b_agy: contradictory status=SUCCESS and timeout subtype"
     | _ -> `Ok "SUCCESS")
  | Some st, _ ->
    if is_timeout_label st || Option.fold ~none:false ~some:is_timeout_label subtype_opt
    then `Timeout st
    else `Failed st
  | None, Some false ->
    (match subtype_opt with
     | Some sub when is_timeout_label sub -> `Timeout sub
     | Some sub -> `Ok sub
     | None -> `Ok "is_error=false")
  | None, Some true ->
    (match subtype_opt with
     | Some sub when is_timeout_label sub -> `Timeout sub
     | Some sub -> `Failed sub
     | None -> `Failed "is_error=true")
  | None, None -> failwith "s4b_agy: missing status / is_error field"
;;

(* Strict 4-slot extraction matching Slots.clean / Slots.parse *)
let clean_slot_string s =
  let ok = ref true in
  String.iter (fun c -> if c < ' ' || c > '~' || c = '"' || c = '\\' then ok := false) s;
  !ok
;;

let serialize_slots xs =
  if List.length xs <> 4 then fail "s4b_agy: expected 4 slots, got %d" (List.length xs);
  let strs =
    List.map
      (function
        | `String s when clean_slot_string s -> s
        | `String _ ->
          failwith "s4b_agy: slot contains non-ASCII, quote, backslash or control byte"
        | _ -> failwith "s4b_agy: slot must be a string")
      xs
  in
  let text = Yojson.Safe.to_string (`List (List.map (fun s -> `String s) strs)) in
  if String.length text > 1024
  then fail "s4b_agy: serialized slots exceed 1024 bytes (%d)" (String.length text);
  text
;;

let slots_of_json ~allow_bare_list what json =
  match json with
  | `Assoc kv ->
    unique what (List.map fst kv);
    (match kv with
     | [ ("slots", `List xs) ] -> serialize_slots xs
     | _ -> fail "s4b_agy: %s: expected object with single key \"slots\" list" what)
  | `List xs when allow_bare_list -> serialize_slots xs
  | _ -> fail "s4b_agy: %s: expected slots JSON" what
;;

let parse_json_string what s =
  let trimmed = String.trim s in
  if trimmed = "" then fail "s4b_agy: %s: empty string" what;
  try Yojson.Safe.from_string trimmed with
  | Yojson.Json_error m -> fail "s4b_agy: %s: malformed JSON: %s" what m
;;

let extract_reply_text kv =
  let structured =
    match List.assoc_opt "structured_output" kv with
    | None | Some `Null -> None
    | Some j -> Some (slots_of_json ~allow_bare_list:false "structured_output" j)
  in
  let raw_text_opt =
    match List.assoc_opt "response" kv, List.assoc_opt "result" kv with
    | Some (`String a), Some (`String b) ->
      if String.trim a <> String.trim b
      then failwith "s4b_agy: response and result disagree";
      Some ("response", a)
    | Some (`String a), (None | Some `Null) -> Some ("response", a)
    | (None | Some `Null), Some (`String b) -> Some ("result", b)
    | None, None | Some `Null, None | None, Some `Null | Some `Null, Some `Null -> None
    | _ -> failwith "s4b_agy: response / result must be a string"
  in
  match structured, raw_text_opt with
  | Some s, None -> s
  | Some s, Some (label, raw) ->
    let parsed = parse_json_string label raw in
    let from_raw = slots_of_json ~allow_bare_list:true label parsed in
    if from_raw <> s then fail "s4b_agy: structured_output disagrees with %s" label;
    s
  | None, Some (label, raw) ->
    let parsed = parse_json_string label raw in
    slots_of_json ~allow_bare_list:true label parsed
  | None, None -> failwith "s4b_agy: missing structured_output and response / result"
;;

let extract_usage kv =
  let usage_json =
    match List.assoc_opt "usage" kv with
    | Some j -> j
    | None -> failwith "s4b_agy: missing usage object"
  in
  let ukv = as_object "usage" usage_json in
  let req k =
    match List.assoc_opt k ukv with
    | Some v -> nonneg_int ("usage." ^ k) v
    | None -> fail "s4b_agy: missing usage.%s" k
  in
  let check_opt k =
    match List.assoc_opt k ukv with
    | None | Some `Null -> None
    | Some v -> Some (nonneg_int ("usage." ^ k) v)
  in
  let input_tokens = req "input_tokens" in
  let output_tokens = req "output_tokens" in
  ignore (check_opt "thinking_tokens");
  ignore (check_opt "cache_read_tokens");
  ignore (check_opt "cache_creation_input_tokens");
  (match check_opt "total_tokens" with
   | Some total when total < input_tokens + output_tokens ->
     fail
       "s4b_agy: usage.total_tokens (%d) < input_tokens + output_tokens (%d)"
       total
       (input_tokens + output_tokens)
   | _ -> ());
  input_tokens, output_tokens, canonical usage_json
;;

(* Extract served model and optional per-model cost from envelope + optional transcript.
   Fails closed when no served model is attested or any source disagrees with expected_model. *)
let extract_served_model ~expected_model ~transcript kv =
  let model_usage_opt =
    match List.assoc_opt "modelUsage" kv with
    | None | Some `Null -> None
    | Some j ->
      let mkv = as_object "modelUsage" j in
      (match mkv with
       | [ (name, entry) ] ->
         if String.trim name = "" then failwith "s4b_agy: empty modelUsage key";
         let ekv = as_object "modelUsage entry" entry in
         let nested_cost =
           match List.assoc_opt "costUSD" ekv with
           | None | Some `Null -> None
           | Some v -> Some (usd_to_micros "modelUsage.costUSD" v)
         in
         (match List.assoc_opt "canonicalModel" ekv with
          | None | Some `Null -> ()
          | Some v ->
            let canon = non_blank "modelUsage.canonicalModel" v in
            if canon <> name
            then
              fail
                "s4b_agy: modelUsage key %s disagrees with canonicalModel %s"
                name
                canon);
         Some (name, canonical j, nested_cost)
       | [] -> failwith "s4b_agy: empty modelUsage object"
       | _ -> failwith "s4b_agy: modelUsage must contain exactly one served model")
  in
  let opt_non_null key =
    match List.assoc_opt key kv with
    | None | Some `Null -> None
    | Some v -> Some (non_blank key v)
  in
  let direct_model =
    match opt_non_null "model", opt_non_null "served_model" with
    | Some ma, Some mb ->
      if ma <> mb then failwith "s4b_agy: model and served_model disagree";
      Some ma
    | Some ma, None -> Some ma
    | None, Some mb -> Some mb
    | None, None -> None
  in
  let env_model =
    match model_usage_opt, direct_model with
    | Some (mu, _, _), Some dm when mu <> dm ->
      fail "s4b_agy: modelUsage (%s) disagrees with model (%s)" mu dm
    | Some (mu, _, _), _ -> Some (mu, "envelope_model_usage")
    | None, Some dm -> Some (dm, "envelope_model")
    | None, None -> None
  in
  let served, model_source =
    match env_model, transcript with
    | Some (m, _), Some t ->
      if m <> t.served
      then fail "s4b_agy: envelope model (%s) disagrees with transcript (%s)" m t.served;
      m, "envelope_and_transcript"
    | Some (m, src), None -> m, src
    | None, Some t -> t.served, "transcript_planner_response"
    | None, None ->
      failwith
        "s4b_agy: missing served model attestation (no modelUsage/model and no \
         transcript)"
  in
  if served <> expected_model
  then fail "s4b_agy: served model %s does not match expected %s" served expected_model;
  let model_usage_json = Option.map (fun (_, j, _) -> j) model_usage_opt in
  let model_usage_cost = Option.bind model_usage_opt (fun (_, _, c) -> c) in
  served, model_source, model_usage_json, model_usage_cost
;;

let extract_cost ~fallback_cost_micros ~model_usage_cost kv =
  let check_same label a b =
    if abs (a - b) > 1
    then fail "s4b_agy: conflicting cost values (%s: %d vs %d micros)" label a b
  in
  let c_micros =
    match List.assoc_opt "cost_micros" kv with
    | None | Some `Null -> None
    | Some v -> Some (nonneg_int "cost_micros" v)
  in
  let c_total_usd =
    match List.assoc_opt "total_cost_usd" kv with
    | None | Some `Null -> None
    | Some v -> Some (usd_to_micros "total_cost_usd" v)
  in
  let c_usd =
    match List.assoc_opt "cost_usd" kv with
    | None | Some `Null -> None
    | Some v -> Some (usd_to_micros "cost_usd" v)
  in
  let present =
    List.filter_map
      (fun (lbl, opt) -> Option.map (fun v -> lbl, v) opt)
      [ "cost_micros", c_micros
      ; "total_cost_usd", c_total_usd
      ; "cost_usd", c_usd
      ; "modelUsage.costUSD", model_usage_cost
      ]
  in
  match present with
  | (lbl0, v0) :: rest ->
    List.iter (fun (lbl, v) -> check_same (lbl0 ^ "/" ^ lbl) v0 v) rest;
    (match fallback_cost_micros with
     | Some f when f < 0 -> failwith "s4b_agy: negative fallback cost_micros"
     | Some f -> check_same "envelope/cli" v0 f
     | None -> ());
    v0, "envelope"
  | [] ->
    (match fallback_cost_micros with
     | Some f when f >= 0 -> f, "cli_override_unreported_by_agy"
     | Some _ -> failwith "s4b_agy: negative cost_micros"
     | None ->
       failwith
         "s4b_agy: missing cost in envelope (pass explicit --cost-micros when unreported)")
;;

let outcome_to_json = function
  | Reply text -> `Assoc [ "kind", `String "reply"; "text", `String text ]
  | Timeout -> `Assoc [ "kind", `String "timeout" ]
  | Failed -> `Assoc [ "kind", `String "failed" ]
;;

let parse_envelope
      ?(error_mode = Reject)
      ?(evaluator_calls = 0)
      ?transcript_text
      ?fallback_cost_micros
      ~packet
      ~expected_model
      ~prompt_hash
      envelope_json
  : Yojson.Safe.t
  =
  if packet < 0 then fail "s4b_agy: negative packet %d" packet;
  if String.trim expected_model = "" then failwith "s4b_agy: empty expected_model";
  if String.trim prompt_hash = "" then failwith "s4b_agy: empty prompt_hash";
  if evaluator_calls <> 0
  then fail "s4b_agy: evaluator_calls must be 0, got %d" evaluator_calls;
  let kv = as_object "envelope" envelope_json in
  let request_id = extract_request_id kv in
  let status = extract_status kv in
  let transcript = Option.map parse_transcript_text transcript_text in
  let input_tokens, output_tokens, usage_json = extract_usage kv in
  (match transcript with
   | Some t ->
     if t.input_tokens <> input_tokens || t.output_tokens <> output_tokens
     then
       fail
         "s4b_agy: transcript tokens (%d/%d) disagree with envelope usage (%d/%d)"
         t.input_tokens
         t.output_tokens
         input_tokens
         output_tokens
   | None -> ());
  let num_turns =
    match List.assoc_opt "num_turns" kv with
    | None | Some `Null -> None
    | Some v -> Some (nonneg_int "num_turns" v)
  in
  let duration_seconds =
    match List.assoc_opt "duration_seconds" kv with
    | None | Some `Null -> None
    | Some v -> Some (nonneg_float "duration_seconds" v)
  in
  let served, model_source, model_usage_json, model_usage_cost =
    extract_served_model ~expected_model ~transcript kv
  in
  let cost_micros, cost_source =
    extract_cost ~fallback_cost_micros ~model_usage_cost kv
  in
  let envelope_status, outcome =
    match status, error_mode with
    | `Ok label, _ ->
      (match num_turns with
       | Some n when n <> 1 -> fail "s4b_agy: expected num_turns=1 on SUCCESS, got %d" n
       | _ -> ());
      label, Reply (extract_reply_text kv)
    | `Timeout label, Map_outcome -> label, Timeout
    | `Failed label, Map_outcome -> label, Failed
    | (`Timeout label | `Failed label), Reject ->
      fail "s4b_agy: envelope reported error status (%s)" label
  in
  let attestation_fields =
    [ "adapter", `String "s4b_agy/1"
    ; "cost_source", `String cost_source
    ; "envelope_status", `String envelope_status
    ; "model_source", `String model_source
    ; "served_model", `String served
    ; "session_id", `String request_id
    ; "usage", usage_json
    ]
    @ Option.fold ~none:[] ~some:(fun j -> [ "modelUsage", j ]) model_usage_json
    @ Option.fold ~none:[] ~some:(fun n -> [ "num_turns", `Int n ]) num_turns
    @ Option.fold
        ~none:[]
        ~some:(fun d -> [ "duration_seconds", `Float d ])
        duration_seconds
    @ Option.fold
        ~none:[]
        ~some:(fun (t : transcript_info) -> [ "transcript_sha256", `String t.sha256 ])
        transcript
  in
  let attestation = canonical (`Assoc attestation_fields) in
  `Assoc
    [ "packet", `Int packet
    ; "prompt_hash", `String prompt_hash
    ; "served", `String served
    ; "request_id", `String request_id
    ; "input_tokens", `Int input_tokens
    ; "output_tokens", `Int output_tokens
    ; "cost_micros", `Int cost_micros
    ; "evaluator_calls", `Int evaluator_calls
    ; "outcome", outcome_to_json outcome
    ; "attestation", attestation
    ]
;;

(* CLI *)

let usage =
  String.concat
    "\n"
    [ "usage:"
    ; "  s4b-agy --test"
    ; "  s4b-agy --parse --envelope FILE --packet N --expected-model MODEL --prompt-hash \
       HEX [--evaluator-calls 0] [--transcript FILE] [--cost-micros N] [--map-errors]"
    ]
;;

let parse_int_arg flag s =
  match int_of_string_opt s with
  | Some i -> i
  | None -> fail "s4b_agy: %s expects an integer, got %s" flag s
;;

let run_parse args =
  let allowed =
    [ "--envelope"
    ; "--packet"
    ; "--expected-model"
    ; "--prompt-hash"
    ; "--evaluator-calls"
    ; "--transcript"
    ; "--cost-micros"
    ]
  in
  let rec go kv map_errors = function
    | [] -> kv, map_errors
    | "--map-errors" :: rest when not map_errors -> go kv true rest
    | key :: value :: rest when List.mem key allowed && not (List.mem_assoc key kv) ->
      go ((key, value) :: kv) map_errors rest
    | key :: _ ->
      fail "s4b_agy: unexpected, repeated or valueless argument %s\n%s" key usage
  in
  let kv, map_errors = go [] false args in
  let req key =
    match List.assoc_opt key kv with
    | Some v -> v
    | None -> fail "s4b_agy: missing %s\n%s" key usage
  in
  let env_path = req "--envelope" in
  let raw = if env_path = "-" then In_channel.input_all stdin else read_file env_path in
  let envelope_json =
    try Yojson.Safe.from_string raw with
    | Yojson.Json_error m -> fail "s4b_agy: invalid envelope JSON: %s" m
  in
  let packet = parse_int_arg "--packet" (req "--packet") in
  let expected_model = req "--expected-model" in
  let prompt_hash = req "--prompt-hash" in
  let evaluator_calls =
    Option.fold
      ~none:0
      ~some:(parse_int_arg "--evaluator-calls")
      (List.assoc_opt "--evaluator-calls" kv)
  in
  let fallback_cost_micros =
    Option.map (parse_int_arg "--cost-micros") (List.assoc_opt "--cost-micros" kv)
  in
  let transcript_text = Option.map read_file (List.assoc_opt "--transcript" kv) in
  let error_mode = if map_errors then Map_outcome else Reject in
  let attempt =
    parse_envelope
      ~error_mode
      ~evaluator_calls
      ?transcript_text
      ?fallback_cost_micros
      ~packet
      ~expected_model
      ~prompt_hash
      envelope_json
  in
  print_endline (Yojson.Safe.to_string attempt)
;;

(* Synthetic self-tests matching real observed `agy 1.5.21` output and negative controls *)

let test () =
  let module U = Yojson.Safe.Util in
  let prompt_hash = String.make 64 'a' in
  (* Fixture 1: real observed agy 1.5.21 stdout JSON structure (gemini-4-neon-medium) *)
  let agy_gemini_env =
    Yojson.Safe.from_string
      {|{
        "conversation_id":"4c36439b-2f80-4a8c-99c0-f5155cfb0fc5",
        "status":"SUCCESS",
        "response":"{\"slots\":[\"AB\",\"-M(ABC)\",\"GH\",\"PASS\"]}\n",
        "duration_seconds":4.856217387,
        "num_turns":1,
        "structured_output":{"slots":["AB","-M(ABC)","GH","PASS"]},
        "json_schema":{"type":"object","properties":{"slots":{"type":"array","items":{"type":"string"},"minItems":4,"maxItems":4}},"required":["slots"],"additionalProperties":false},
        "usage":{"input_tokens":10609,"output_tokens":407,"thinking_tokens":378,"cache_read_tokens":0,"total_tokens":11016}
      }|}
  in
  let agy_gemini_transcript =
    String.concat
      "\n"
      [ {|{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE"}|}
      ; {|{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","model":"gemini-4-neon-medium","input_tokens":10609,"cache_read_tokens":0,"output_tokens":407,"tool_calls":[{"name":"finish","args":{"slots":["AB","-M(ABC)","GH","PASS"]}}]}|}
      ; {|{"step_index":2,"source":"MODEL","type":"GENERIC","status":"DONE"}|}
      ]
  in
  (* Fixture 2: real observed agy 1.5.21 stdout JSON structure (claude-opus-5-5-high) *)
  let agy_opus_env =
    Yojson.Safe.from_string
      {|{
        "conversation_id":"d1908664-25c5-4fca-96e2-4f7189d29e1a",
        "status":"SUCCESS",
        "response":"{\"slots\":[\"PASS\",\"PASS\",\"PASS\",\"PASS\"]}\n",
        "duration_seconds":2.208890537,
        "num_turns":1,
        "structured_output":{"slots":["PASS","PASS","PASS","PASS"]},
        "json_schema":{"type":"object","properties":{"slots":{"type":"array","items":{"type":"string"},"minItems":4,"maxItems":4}},"required":["slots"],"additionalProperties":false},
        "usage":{"input_tokens":16327,"output_tokens":118,"thinking_tokens":0,"cache_read_tokens":0,"total_tokens":16445}
      }|}
  in
  let agy_opus_transcript =
    {|{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","model":"claude-opus-5-5-high","input_tokens":16327,"cache_read_tokens":0,"output_tokens":118,"tool_calls":[{"name":"finish","args":{"slots":["PASS","PASS","PASS","PASS"]}}]}|}
  in
  let a1 =
    parse_envelope
      ~transcript_text:agy_gemini_transcript
      ~fallback_cost_micros:0
      ~packet:0
      ~expected_model:"gemini-4-neon-medium"
      ~prompt_hash
      agy_gemini_env
  in
  assert (U.to_int (U.member "packet" a1) = 0);
  assert (U.to_string (U.member "prompt_hash" a1) = prompt_hash);
  assert (U.to_string (U.member "served" a1) = "gemini-4-neon-medium");
  assert (U.to_string (U.member "request_id" a1) = "4c36439b-2f80-4a8c-99c0-f5155cfb0fc5");
  assert (U.to_int (U.member "input_tokens" a1) = 10609);
  assert (U.to_int (U.member "output_tokens" a1) = 407);
  assert (U.to_int (U.member "cost_micros" a1) = 0);
  assert (U.to_int (U.member "evaluator_calls" a1) = 0);
  assert (U.to_string (U.member "kind" (U.member "outcome" a1)) = "reply");
  assert (
    U.to_string (U.member "text" (U.member "outcome" a1))
    = {|["AB","-M(ABC)","GH","PASS"]|});
  let att1 = U.member "attestation" a1 in
  assert (U.to_string (U.member "model_source" att1) = "transcript_planner_response");
  assert (U.to_string (U.member "cost_source" att1) = "cli_override_unreported_by_agy");
  assert (U.to_string (U.member "transcript_sha256" att1) = sha256 agy_gemini_transcript);
  (* Exact s4b_cli attempt key set *)
  let expected_keys =
    List.sort
      String.compare
      [ "packet"
      ; "prompt_hash"
      ; "served"
      ; "request_id"
      ; "input_tokens"
      ; "output_tokens"
      ; "cost_micros"
      ; "evaluator_calls"
      ; "outcome"
      ; "attestation"
      ]
  in
  let actual_keys =
    match a1 with
    | `Assoc kv -> List.sort String.compare (List.map fst kv)
    | _ -> assert false
  in
  assert (actual_keys = expected_keys);
  let a2 =
    parse_envelope
      ~transcript_text:agy_opus_transcript
      ~fallback_cost_micros:0
      ~packet:39
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      agy_opus_env
  in
  assert (U.to_string (U.member "served" a2) = "claude-opus-5-5-high");
  assert (U.to_int (U.member "input_tokens" a2) = 16327);
  assert (U.to_int (U.member "output_tokens" a2) = 118);
  assert (
    U.to_string (U.member "text" (U.member "outcome" a2))
    = {|["PASS","PASS","PASS","PASS"]|});
  (* Fixture 3: schema-enriched envelope with session_id, is_error, modelUsage, total_cost_usd, result *)
  let enriched_env =
    Yojson.Safe.from_string
      {|{
        "type":"result",
        "subtype":"success",
        "is_error":false,
        "session_id":"sess-001",
        "result":"[\"AB\",\"AC\",\"AD\",\"AE\"]",
        "total_cost_usd":0.012345,
        "usage":{"output_tokens":50,"input_tokens":1200},
        "modelUsage":{"claude-opus-5-5-high":{"costUSD":0.012345,"inputTokens":1200,"outputTokens":50}}
      }|}
  in
  let enriched_reordered =
    Yojson.Safe.from_string
      {|{
        "modelUsage":{"claude-opus-5-5-high":{"outputTokens":50,"inputTokens":1200,"costUSD":0.012345}},
        "usage":{"input_tokens":1200,"output_tokens":50},
        "total_cost_usd":0.012345,
        "result":"[\"AB\",\"AC\",\"AD\",\"AE\"]",
        "session_id":"sess-001",
        "is_error":false,
        "subtype":"success",
        "type":"result"
      }|}
  in
  let a3 =
    parse_envelope
      ~packet:7
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      enriched_env
  in
  let a3_reordered =
    parse_envelope
      ~packet:7
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      enriched_reordered
  in
  assert (a3 = a3_reordered);
  assert (U.to_string (U.member "request_id" a3) = "sess-001");
  assert (U.to_int (U.member "cost_micros" a3) = 12345);
  assert (
    U.to_string (U.member "text" (U.member "outcome" a3)) = {|["AB","AC","AD","AE"]|});
  assert (
    U.to_string (U.member "model_source" (U.member "attestation" a3))
    = "envelope_model_usage");
  assert (U.to_string (U.member "cost_source" (U.member "attestation" a3)) = "envelope");
  (* Map_outcome mode for timeout and error *)
  let timeout_env =
    Yojson.Safe.from_string
      {|{
        "conversation_id":"conv-timeout-1",
        "status":"TIMEOUT",
        "model":"gemini-4-neon-medium",
        "cost_micros":0,
        "usage":{"input_tokens":100,"output_tokens":0}
      }|}
  in
  let a_timeout =
    parse_envelope
      ~error_mode:Map_outcome
      ~packet:1
      ~expected_model:"gemini-4-neon-medium"
      ~prompt_hash
      timeout_env
  in
  assert (U.member "outcome" a_timeout = `Assoc [ "kind", `String "timeout" ]);
  let err_env =
    Yojson.Safe.from_string
      {|{
        "session_id":"sess-err-1",
        "is_error":true,
        "subtype":"error_api",
        "modelUsage":{"gemini-4-neon-medium":{"costUSD":0.0}},
        "total_cost_usd":0.0,
        "usage":{"input_tokens":100,"output_tokens":0}
      }|}
  in
  let a_err =
    parse_envelope
      ~error_mode:Map_outcome
      ~packet:2
      ~expected_model:"gemini-4-neon-medium"
      ~prompt_hash
      err_env
  in
  assert (U.member "outcome" a_err = `Assoc [ "kind", `String "failed" ]);
  (* Negative controls *)
  let reject label f =
    match f () with
    | _ -> fail "s4b_agy test: expected rejection for %s" label
    | exception Failure _ -> ()
  in
  (* 1. Missing served model (bare agy 1.5.21 envelope without transcript) *)
  reject "missing served model" (fun () ->
    parse_envelope
      ~fallback_cost_micros:0
      ~packet:0
      ~expected_model:"gemini-4-neon-medium"
      ~prompt_hash
      agy_gemini_env);
  (* 2. Mismatched served model (transcript and modelUsage) *)
  reject "mismatched transcript model" (fun () ->
    parse_envelope
      ~transcript_text:agy_gemini_transcript
      ~fallback_cost_micros:0
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      agy_gemini_env);
  reject "mismatched modelUsage" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"gemini-4-neon-medium"
      ~prompt_hash
      enriched_env);
  reject "multi-entry modelUsage" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      (Yojson.Safe.from_string
         {|{"session_id":"s1","is_error":false,"result":"[\"A\",\"B\",\"C\",\"D\"]","total_cost_usd":0.01,"usage":{"input_tokens":10,"output_tokens":5},"modelUsage":{"claude-opus-5-5-high":{},"gemini-4-neon-medium":{}}}|}));
  (* 3. Missing cost without explicit fallback, and negative cost *)
  reject "missing cost" (fun () ->
    parse_envelope
      ~transcript_text:agy_gemini_transcript
      ~packet:0
      ~expected_model:"gemini-4-neon-medium"
      ~prompt_hash
      agy_gemini_env);
  reject "negative fallback cost" (fun () ->
    parse_envelope
      ~transcript_text:agy_gemini_transcript
      ~fallback_cost_micros:(-1)
      ~packet:0
      ~expected_model:"gemini-4-neon-medium"
      ~prompt_hash
      agy_gemini_env);
  reject "negative total_cost_usd" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      (Yojson.Safe.from_string
         {|{"session_id":"s1","is_error":false,"result":"[\"A\",\"B\",\"C\",\"D\"]","total_cost_usd":-0.01,"usage":{"input_tokens":10,"output_tokens":5},"modelUsage":{"claude-opus-5-5-high":{}}}|}));
  (* 4. Negative tokens and corrupt total_tokens *)
  reject "negative input_tokens" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      (Yojson.Safe.from_string
         {|{"session_id":"s1","is_error":false,"result":"[\"A\",\"B\",\"C\",\"D\"]","total_cost_usd":0.0,"usage":{"input_tokens":-1,"output_tokens":5},"modelUsage":{"claude-opus-5-5-high":{}}}|}));
  reject "negative output_tokens" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      (Yojson.Safe.from_string
         {|{"session_id":"s1","is_error":false,"result":"[\"A\",\"B\",\"C\",\"D\"]","total_cost_usd":0.0,"usage":{"input_tokens":10,"output_tokens":-5},"modelUsage":{"claude-opus-5-5-high":{}}}|}));
  reject "total_tokens smaller than sum" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      (Yojson.Safe.from_string
         {|{"session_id":"s1","is_error":false,"result":"[\"A\",\"B\",\"C\",\"D\"]","total_cost_usd":0.0,"usage":{"input_tokens":10,"output_tokens":5,"total_tokens":14},"modelUsage":{"claude-opus-5-5-high":{}}}|}));
  (* 5. Missing / blank session_id *)
  reject "missing session_id" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      (Yojson.Safe.from_string
         {|{"is_error":false,"result":"[\"A\",\"B\",\"C\",\"D\"]","total_cost_usd":0.0,"usage":{"input_tokens":10,"output_tokens":5},"modelUsage":{"claude-opus-5-5-high":{}}}|}));
  reject "blank conversation_id" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      (Yojson.Safe.from_string
         {|{"conversation_id":"  ","status":"SUCCESS","result":"[\"A\",\"B\",\"C\",\"D\"]","total_cost_usd":0.0,"usage":{"input_tokens":10,"output_tokens":5},"modelUsage":{"claude-opus-5-5-high":{}}}|}));
  (* 6. Wrong slot count, malformed JSON, extra key, mismatch, non-ASCII *)
  reject "wrong slot count (3)" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      (Yojson.Safe.from_string
         {|{"session_id":"s1","is_error":false,"structured_output":{"slots":["A","B","C"]},"total_cost_usd":0.0,"usage":{"input_tokens":10,"output_tokens":5},"modelUsage":{"claude-opus-5-5-high":{}}}|}));
  reject "malformed result JSON" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      (Yojson.Safe.from_string
         {|{"session_id":"s1","is_error":false,"result":"not json","total_cost_usd":0.0,"usage":{"input_tokens":10,"output_tokens":5},"modelUsage":{"claude-opus-5-5-high":{}}}|}));
  reject "structured_output disagrees with response" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      (Yojson.Safe.from_string
         {|{"conversation_id":"c1","status":"SUCCESS","structured_output":{"slots":["A","B","C","D"]},"response":"{\"slots\":[\"PASS\",\"PASS\",\"PASS\",\"PASS\"]}","cost_micros":0,"usage":{"input_tokens":10,"output_tokens":5},"model":"claude-opus-5-5-high"}|}));
  reject "non-ASCII slot" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      (`Assoc
          [ "session_id", `String "s1"
          ; "is_error", `Bool false
          ; ( "structured_output"
            , `Assoc
                [ ( "slots"
                  , `List [ `String "A"; `String "B"; `String "C"; `String "\xc3\x84" ] )
                ] )
          ; "total_cost_usd", `Float 0.
          ; "usage", `Assoc [ "input_tokens", `Int 10; "output_tokens", `Int 5 ]
          ; "modelUsage", `Assoc [ "claude-opus-5-5-high", `Assoc [] ]
          ]));
  (* 7. is_error = true / TIMEOUT rejected in default Reject mode *)
  reject "is_error=true in Reject mode" (fun () ->
    parse_envelope ~packet:0 ~expected_model:"gemini-4-neon-medium" ~prompt_hash err_env);
  reject "TIMEOUT in Reject mode" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"gemini-4-neon-medium"
      ~prompt_hash
      timeout_env);
  (* 8. Nonzero evaluator_calls *)
  reject "nonzero evaluator_calls" (fun () ->
    parse_envelope
      ~evaluator_calls:1
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      enriched_env);
  (* 9. Disallowed tool call in transcript & num_turns > 1 *)
  let bad_tool_transcript =
    {|{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","model":"gemini-4-neon-medium","input_tokens":10609,"output_tokens":407,"tool_calls":[{"name":"run_command","args":{}}]}|}
  in
  reject "disallowed tool call in transcript" (fun () ->
    parse_envelope
      ~transcript_text:bad_tool_transcript
      ~fallback_cost_micros:0
      ~packet:0
      ~expected_model:"gemini-4-neon-medium"
      ~prompt_hash
      agy_gemini_env);
  reject "num_turns=2 on SUCCESS" (fun () ->
    parse_envelope
      ~packet:0
      ~expected_model:"claude-opus-5-5-high"
      ~prompt_hash
      (Yojson.Safe.from_string
         {|{"conversation_id":"c1","status":"SUCCESS","num_turns":2,"structured_output":{"slots":["A","B","C","D"]},"cost_micros":0,"usage":{"input_tokens":10,"output_tokens":5},"model":"claude-opus-5-5-high"}|}));
  (* 10. Transcript token mismatch *)
  let wrong_tok_transcript =
    {|{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","model":"gemini-4-neon-medium","input_tokens":999,"output_tokens":407}|}
  in
  reject "transcript token mismatch" (fun () ->
    parse_envelope
      ~transcript_text:wrong_tok_transcript
      ~fallback_cost_micros:0
      ~packet:0
      ~expected_model:"gemini-4-neon-medium"
      ~prompt_hash
      agy_gemini_env);
  Printf.printf "s4b_agy: all positive and negative checks passed\n"
;;

let () =
  match List.tl (Array.to_list Sys.argv) with
  | [ "--test" ] -> test ()
  | "--parse" :: args ->
    (try run_parse args with
     | Failure m | Sys_error m ->
       prerr_endline m;
       exit 1)
  | _ ->
    prerr_endline usage;
    exit 1
;;

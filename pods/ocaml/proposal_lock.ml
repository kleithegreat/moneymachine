(* Development-only S4b handoff. The registrar never takes a seed. The
   evaluator needs two independently retained digests. Custody and provider
   attestation are external; see wiki/research/agent-selection/index.md. *)
type outcome =
  | Reply of string
  | Timeout
  | Failed

type attempt =
  { packet : int
  ; prompt_hash : string
  ; served : string
  ; request_id : string
  ; input_tokens : int
  ; output_tokens : int
  ; cost_micros : int
  ; evaluator_calls : int
  ; outcome : outcome
  }

let hash s = Digestif.SHA256.(to_hex (digest_string s))
let digest fields = hash (Yojson.Safe.to_string (`List fields))
let require label ok = if not ok then invalid_arg ("proposal lock: " ^ label)

let receipt attempt =
  let kind, bytes, slots =
    match attempt.outcome with
    | Reply s -> "reply", hash s, Slots.parse s
    | Timeout -> "timeout", "", List.init 4 (fun _ -> Slots.Timeout)
    | Failed -> "failed", "", List.init 4 (fun _ -> Slots.Failure)
  in
  let slot = function
    | Slots.Add i -> `Int i
    | Base -> `String "base"
    | Duplicate -> `String "duplicate"
    | Invalid -> `String "invalid"
    | Pass -> `String "pass"
    | Timeout -> `String "timeout"
    | Failure -> `String "failure"
  in
  let fingerprint =
    digest
      [ `String "s4b/attempt/1"
      ; `Int attempt.packet
      ; `String attempt.prompt_hash
      ; `String attempt.served
      ; `String attempt.request_id
      ; `Int attempt.input_tokens
      ; `Int attempt.output_tokens
      ; `Int attempt.cost_micros
      ; `Int attempt.evaluator_calls
      ; `String kind
      ; `String bytes
      ; `List (List.map slot slots)
      ]
  in
  fingerprint, slots
;;

type plan =
  { protocol : string
  ; models : string list
  ; seed_commitment : string
  ; prompts : string list
  }

let prepare ~protocol ~models ~seed =
  require "protocol" (String.trim protocol <> "");
  require
    "two distinct served models"
    (List.length models = 2
     && List.length (List.sort_uniq String.compare models) = 2
     && List.for_all (fun m -> String.trim m <> "") models);
  let prompts =
    Blind.roster ~seed
    |> Array.mapi (fun i stratum -> Blind.prompt (Blind.discovery ~seed i stratum))
    |> Array.to_list
  in
  ( { protocol
    ; models
    ; seed_commitment = hash ("s4b/seed/1\000" ^ seed)
    ; prompts = List.map hash prompts
    }
  , prompts )
;;

let commitment plan =
  let strings xs = `List (List.map (fun s -> `String s) xs) in
  digest
    [ `String "s4b/plan/1"
    ; `String plan.protocol
    ; strings plan.models
    ; `String plan.seed_commitment
    ; strings plan.prompts
    ]
;;

let freeze ~expected_plan plan attempts =
  require "plan changed" (commitment plan = expected_plan);
  let ids = Hashtbl.create 80
  and records = Hashtbl.create 80 in
  List.iter
    (fun a ->
       require "unregistered model" (List.mem a.served plan.models);
       require
         "wrong packet"
         (a.packet >= 0
          && a.packet < Blind.packets
          && a.prompt_hash = List.nth plan.prompts a.packet);
       require
         "unaccounted attempt"
         (String.trim a.request_id <> ""
          && a.input_tokens >= 0
          && a.output_tokens >= 0
          && a.cost_micros >= 0
          && a.evaluator_calls = 0);
       require "reused request" (not (Hashtbl.mem ids a.request_id));
       Hashtbl.add ids a.request_id ();
       let key = a.served, a.packet in
       require "retry" (not (Hashtbl.mem records key));
       Hashtbl.add records key (receipt a))
    attempts;
  let ordered =
    List.init Blind.packets (fun i ->
      List.map
        (fun model ->
           match Hashtbl.find_opt records (model, i) with
           | None -> invalid_arg "proposal lock: missing attempt"
           | Some record -> record)
        plan.models)
  in
  let fingerprints = List.concat ordered |> List.map (fun (h, _) -> `String h) in
  ( digest (`String "s4b/lock/1" :: `String expected_plan :: fingerprints)
  , List.map (List.map snd) ordered )
;;

let evaluate ~expected_plan ~expected_lock ~seed plan attempts =
  let actual, packets = freeze ~expected_plan plan attempts in
  require "proposals changed" (actual = expected_lock);
  let replay, _ = prepare ~protocol:plan.protocol ~models:plan.models ~seed in
  require "seed or prompts changed" (commitment replay = expected_plan);
  let roster = Blind.roster ~seed in
  List.mapi
    (fun i replies ->
       let stratum = roster.(i) in
       let discovery = Blind.discovery ~seed i stratum in
       let controls =
         [ []
         ; Readiness.fixed
         ; Blind.random ~seed i
         ; Readiness.screen discovery
         ; Readiness.diverse discovery
         ]
       in
       let scores = Blind.selection ~seed i stratum
       and driver = Blind.driver ~seed i stratum in
       let grade additions = Readiness.grade driver (Readiness.select scores additions) in
       ( List.map grade controls
       , List.map (fun slots -> grade (Slots.additions slots)) replies ))
    packets
;;

let test () =
  let seed = String.make 64 '0' in
  let plan, prompts = prepare ~protocol:"dummy-v1" ~models:[ "mock-a"; "mock-b" ] ~seed in
  let expected_plan = commitment plan in
  let attempts =
    List.concat_map
      (fun served ->
         List.mapi
           (fun packet prompt ->
              let outcome =
                match served, packet with
                | "mock-a", 0 -> Timeout
                | "mock-a", 1 -> Failed
                | "mock-a", 2 -> Reply "malformed"
                | "mock-a", _ -> Reply {|["AB","AB","A","PASS"]|}
                | _ -> Reply {|["AB","AC","AD","AE"]|}
              in
              { packet
              ; prompt_hash = hash prompt
              ; served
              ; request_id = served ^ string_of_int packet
              ; input_tokens = 100
              ; output_tokens = 7
              ; cost_micros = 5
              ; evaluator_calls = 0
              ; outcome
              })
           prompts)
      plan.models
  in
  let expected_lock, slots = freeze ~expected_plan plan attempts in
  assert (
    expected_lock = "d1b1bda467c560202f94531dc1a98a2ceb4f2ee1d4a1e8f230a96ccd5266c64c");
  let grade seed plan records =
    evaluate ~expected_plan ~expected_lock ~seed plan records
  in
  let results = grade seed plan (List.rev attempts) in
  assert (List.length results = 40 && List.length (List.concat (List.concat slots)) = 320);
  List.iteri
    (fun i -> function
       | [ base; fixed; _; _; _ ], [ a; b ] ->
         assert (b = fixed);
         if i < 3 then assert (a = base)
       | _ -> assert false)
    results;
  assert (List.hd (List.nth slots 3) = [ Slots.Add 8; Duplicate; Base; Pass ]);
  let a = List.hd attempts
  and rest = List.tl attempts in
  let reject f =
    match f () with
    | _ -> failwith "invalid proposal handoff accepted"
    | exception Invalid_argument _ -> ()
  in
  let cannot_lock records = reject (fun () -> freeze ~expected_plan plan records) in
  cannot_lock rest;
  cannot_lock ({ a with request_id = "retry" } :: attempts);
  reject (fun () -> freeze ~expected_plan { plan with protocol = "changed" } attempts);
  List.iter
    (fun first -> cannot_lock (first :: rest))
    [ { a with prompt_hash = hash (List.nth prompts 1) }
    ; { a with served = "other" }
    ; { a with request_id = (List.hd rest).request_id }
    ; { a with evaluator_calls = 1 }
    ; { a with cost_micros = -1 }
    ];
  reject (fun () -> grade (String.make 64 'f') plan attempts);
  List.iter
    (fun first -> reject (fun () -> grade seed plan (first :: rest)))
    [ { a with outcome = Failed }
    ; { a with cost_micros = 6 }
    ; { a with output_tokens = 8 }
    ];
  Printf.printf "dummy lock: 40 packets, 80 attempts, 320 slots; %s\n" expected_lock
;;

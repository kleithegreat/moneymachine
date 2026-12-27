(* S4b custody-separated CLI over Proposal_lock. --prepare reads the seed and
   publishes only its commitment, the plan digest and the 40 prompts; it never
   writes the seed. --lock takes no seed and binds all 80 attempts. --grade
   checks both digests and the seed commitment before any selection row is
   drawn. --power reports minimum detectable effects from the public
   development calibration. Custody of the seed and digests, and provider
   evidence for served models and charges, remain external. *)

let fail fmt = Printf.ksprintf failwith fmt
let read path = In_channel.with_open_bin path In_channel.input_all

let write path contents =
  if Sys.file_exists path then fail "s4b: refusing to overwrite %s" path;
  Out_channel.with_open_gen
    [ Open_wronly; Open_creat; Open_excl; Open_binary ]
    0o644
    path
    (fun oc -> Out_channel.output_string oc contents)
;;

let rec remove path =
  if Sys.is_directory path
  then (
    Array.iter (fun name -> remove (Filename.concat path name)) (Sys.readdir path);
    Sys.rmdir path)
  else Sys.remove path
;;

let read_seed path = String.trim (read path)

let json_of_file path =
  try Yojson.Safe.from_string ~fname:path (read path) with
  | Yojson.Json_error m -> fail "s4b: %s" m
;;

let to_file path json = write path (Yojson.Safe.pretty_to_string json ^ "\n")
let string_list xs = `List (List.map (fun s -> `String s) xs)

let unique what keys =
  if List.length (List.sort_uniq String.compare keys) <> List.length keys
  then fail "s4b: %s: repeated key" what
;;

(* Strict objects: no repeated, unknown or missing keys *)
let fields what ~required ?(optional = []) (json : Yojson.Safe.t) =
  match json with
  | `Assoc kv ->
    let keys = List.map fst kv in
    unique what keys;
    List.iter
      (fun k ->
         if not (List.mem k required || List.mem k optional)
         then fail "s4b: %s: unknown key %s" what k)
      keys;
    List.iter
      (fun k -> if not (List.mem k keys) then fail "s4b: %s: missing %s" what k)
      required;
    kv
  | _ -> fail "s4b: %s: expected an object" what
;;

let str what = function
  | `String s -> s
  | _ -> fail "s4b: %s: expected a string" what
;;

let integer what = function
  | `Int i -> i
  | _ -> fail "s4b: %s: expected an integer" what
;;

let strings what = function
  | `List xs -> List.map (str what) xs
  | _ -> fail "s4b: %s: expected a list" what
;;

(* Objects with keys sorted at every depth *)
let rec canonical : Yojson.Safe.t -> Yojson.Safe.t = function
  | `Assoc kv ->
    unique "json" (List.map fst kv);
    `Assoc
      (List.map (fun (k, v) -> k, canonical v) kv
       |> List.sort (fun (a, _) (b, _) -> String.compare a b))
  | `List xs -> `List (List.map canonical xs)
  | json -> json
;;

(* Attempts *)

let outcome_kind : Proposal_lock.outcome -> string = function
  | Reply _ -> "reply"
  | Timeout -> "timeout"
  | Failed -> "failed"
;;

let outcome_to_json : Proposal_lock.outcome -> Yojson.Safe.t = function
  | Reply text -> `Assoc [ "kind", `String "reply"; "text", `String text ]
  | Timeout -> `Assoc [ "kind", `String "timeout" ]
  | Failed -> `Assoc [ "kind", `String "failed" ]
;;

let outcome_of_json : Yojson.Safe.t -> Proposal_lock.outcome = function
  | `String "timeout" -> Timeout
  | `String "failed" -> Failed
  | json ->
    let kv = fields "outcome" ~required:[ "kind" ] ~optional:[ "text" ] json in
    (match str "outcome kind" (List.assoc "kind" kv), List.assoc_opt "text" kv with
     | "reply", Some (`String text) -> Reply text
     | "timeout", None -> Timeout
     | "failed", None -> Failed
     | _ -> failwith "s4b: outcome must be a reply with text, a timeout or failed")
;;

(* A string is kept verbatim; any other JSON value is stored key-sorted *)
let attestation_of_json = function
  | None | Some `Null -> None
  | Some (`String s) -> Some s
  | Some json -> Some (Yojson.Safe.to_string (canonical json))
;;

let attempt_keys =
  [ "packet"
  ; "prompt_hash"
  ; "served"
  ; "request_id"
  ; "input_tokens"
  ; "output_tokens"
  ; "cost_micros"
  ; "evaluator_calls"
  ; "outcome"
  ]
;;

let attempt_of_json json : Proposal_lock.attempt =
  let kv = fields "attempt" ~required:attempt_keys ~optional:[ "attestation" ] json in
  let get key = List.assoc key kv in
  { packet = integer "packet" (get "packet")
  ; prompt_hash = str "prompt_hash" (get "prompt_hash")
  ; served = str "served" (get "served")
  ; request_id = str "request_id" (get "request_id")
  ; input_tokens = integer "input_tokens" (get "input_tokens")
  ; output_tokens = integer "output_tokens" (get "output_tokens")
  ; cost_micros = integer "cost_micros" (get "cost_micros")
  ; evaluator_calls = integer "evaluator_calls" (get "evaluator_calls")
  ; outcome = outcome_of_json (get "outcome")
  ; attestation = attestation_of_json (List.assoc_opt "attestation" kv)
  }
;;

let attempt_to_json (a : Proposal_lock.attempt) : Yojson.Safe.t =
  let core =
    [ "packet", `Int a.packet
    ; "prompt_hash", `String a.prompt_hash
    ; "served", `String a.served
    ; "request_id", `String a.request_id
    ; "input_tokens", `Int a.input_tokens
    ; "output_tokens", `Int a.output_tokens
    ; "cost_micros", `Int a.cost_micros
    ; "evaluator_calls", `Int a.evaluator_calls
    ; "outcome", outcome_to_json a.outcome
    ]
  in
  let attestation =
    match a.attestation with
    | None -> []
    | Some s -> [ "attestation", `String s ]
  in
  `Assoc (core @ attestation)
;;

(* Blank lines are skipped; errors name the line *)
let read_attempts path =
  String.split_on_char '\n' (read path)
  |> List.mapi (fun i line -> i + 1, line)
  |> List.filter (fun (_, line) -> String.trim line <> "")
  |> List.map (fun (n, line) ->
    try attempt_of_json (Yojson.Safe.from_string line) with
    | Failure m | Yojson.Json_error m -> fail "s4b: %s line %d: %s" path n m)
;;

(* Packet order, then plan model order *)
let canonical_order (plan : Proposal_lock.plan) attempts =
  let rank (a : Proposal_lock.attempt) =
    let rec find i = function
      | [] -> i
      | m :: rest -> if m = a.served then i else find (i + 1) rest
    in
    a.packet, find 0 plan.models
  in
  List.stable_sort (fun a b -> compare (rank a) (rank b)) attempts
;;

(* Plan and lock files *)

let plan_keys =
  [ "schema"; "protocol"; "models"; "seed_commitment"; "prompts"; "plan_digest" ]
;;

let plan_to_json (plan : Proposal_lock.plan) : Yojson.Safe.t =
  `Assoc
    [ "schema", `String "s4b/plan-file/1"
    ; "protocol", `String plan.protocol
    ; "models", string_list plan.models
    ; "seed_commitment", `String plan.seed_commitment
    ; "prompts", string_list plan.prompts
    ; "plan_digest", `String (Proposal_lock.commitment plan)
    ]
;;

let read_plan ~expected path =
  let kv = fields "plan" ~required:plan_keys (json_of_file path) in
  let get key = List.assoc key kv in
  if str "schema" (get "schema") <> "s4b/plan-file/1"
  then failwith "s4b: plan: unknown schema";
  let plan : Proposal_lock.plan =
    { protocol = str "protocol" (get "protocol")
    ; models = strings "models" (get "models")
    ; seed_commitment = str "seed_commitment" (get "seed_commitment")
    ; prompts = strings "prompts" (get "prompts")
    }
  in
  let distinct = List.length (List.sort_uniq String.compare plan.models) = 2 in
  if not (distinct && List.length plan.prompts = Blind.packets)
  then failwith "s4b: plan: need two distinct models and 40 prompt hashes";
  let digest = Proposal_lock.commitment plan in
  if digest <> expected then failwith "s4b: plan digest is not the expected digest";
  if str "plan_digest" (get "plan_digest") <> digest
  then failwith "s4b: plan file digest field is wrong";
  plan
;;

let locked_keys =
  [ "schema"; "protocol"; "models"; "plan_digest"; "lock_digest"; "attempts"; "receipts" ]
;;

let locked_to_json (plan : Proposal_lock.plan) ~lock attempts : Yojson.Safe.t =
  let receipt (a : Proposal_lock.attempt) =
    let fingerprint, slots = Proposal_lock.receipt a in
    let attested =
      Option.fold
        ~none:`Null
        ~some:(fun s -> `String (Proposal_lock.hash s))
        a.attestation
    in
    `Assoc
      [ "packet", `Int a.packet
      ; "served", `String a.served
      ; "fingerprint", `String fingerprint
      ; "attestation_sha256", attested
      ; "slots", `List (List.map Proposal_lock.slot_json slots)
      ]
  in
  let attempts = canonical_order plan attempts in
  `Assoc
    [ "schema", `String "s4b/locked-file/1"
    ; "protocol", `String plan.protocol
    ; "models", string_list plan.models
    ; "plan_digest", `String (Proposal_lock.commitment plan)
    ; "lock_digest", `String lock
    ; "attempts", `List (List.map attempt_to_json attempts)
    ; "receipts", `List (List.map receipt attempts)
    ]
;;

(* Re-freezes the stored attempts; every other field must be what --lock
   would write for them, up to key order and whitespace. *)
let read_locked ~expected_plan ~expected_lock plan path =
  let json = json_of_file path in
  let kv = fields "locked" ~required:locked_keys json in
  let attempts =
    match List.assoc "attempts" kv with
    | `List xs -> List.map attempt_of_json xs
    | _ -> failwith "s4b: locked: attempts must be a list"
  in
  let lock, _ = Proposal_lock.freeze ~expected_plan plan attempts in
  if lock <> expected_lock then failwith "s4b: lock digest is not the expected digest";
  if canonical (locked_to_json plan ~lock attempts) <> canonical json
  then failwith "s4b: locked file does not match its attempts";
  attempts
;;

(* Report *)

let kinds = [ "add"; "base"; "duplicate"; "invalid"; "pass"; "timeout"; "failure" ]

let kind = function
  | Slots.Add _ -> "add"
  | Base -> "base"
  | Duplicate -> "duplicate"
  | Invalid -> "invalid"
  | Pass -> "pass"
  | Timeout -> "timeout"
  | Failure -> "failure"
;;

let mean xs = List.fold_left ( +. ) 0. xs /. float (List.length xs)

(* Paired packet differences: mean, SD with n - 1, SE *)
let paired xs =
  let n = List.length xs
  and m = mean xs in
  let ss = List.fold_left (fun s x -> s +. ((x -. m) ** 2.)) 0. xs in
  let sd = if n < 2 then Float.nan else sqrt (ss /. float (n - 1)) in
  m, sd, sd /. sqrt (float n)
;;

let number x = if Float.is_finite x then `Float x else `Null

let report (plan : Proposal_lock.plan) ~lock attempts packets : Yojson.Safe.t =
  let first = List.length Proposal_lock.controls in
  let arms = Proposal_lock.controls @ List.map (fun m -> "model:" ^ m) plan.models in
  (* each model against screen (3), base (0) and diverse (4); second - first *)
  let pairs =
    List.concat_map (fun k -> [ k, 3; k, 0; k, 4 ]) [ first; first + 1 ]
    @ [ first + 1, first ]
  in
  let rows =
    List.map
      (fun (g : Proposal_lock.graded) -> g.stratum, Array.of_list (g.nets @ g.replies))
      packets
  in
  let subset name keep =
    let rows = List.filter (fun (s, _) -> keep s) rows in
    let values f = List.map (fun (_, r) -> f r) rows in
    let net =
      List.mapi (fun a arm -> arm, number (mean (values (fun r -> r.(a))))) arms
    in
    let contrast (a, b) =
      let delta, sd, se = paired (values (fun r -> r.(a) -. r.(b))) in
      `Assoc
        [ "arm", `String (List.nth arms a)
        ; "versus", `String (List.nth arms b)
        ; "delta", number delta
        ; "sd", number sd
        ; "se", number se
        ]
    in
    `Assoc
      [ "subset", `String name
      ; "packets", `Int (List.length rows)
      ; "net", `Assoc net
      ; "paired", `List (List.map contrast pairs)
      ]
  in
  let strata =
    List.map
      (fun s -> subset Readiness.strata.(Blind.pool s) (fun t -> t = s))
      (Array.to_list Blind.all_strata)
  in
  let subsets =
    subset "all" (fun _ -> true)
    :: subset "missing-driver" (fun s -> Blind.pool s < 3)
    :: strata
  in
  let per_model f = `Assoc (List.mapi (fun m name -> name, f m name) plan.models) in
  let slot_counts m _ =
    let slots =
      List.concat_map (fun (g : Proposal_lock.graded) -> List.nth g.slots m) packets
    in
    let count k = `Int (List.length (List.filter (fun s -> kind s = k) slots)) in
    `Assoc (List.map (fun k -> k, count k) kinds)
  in
  let accounting _ name =
    let mine =
      List.filter (fun (a : Proposal_lock.attempt) -> a.served = name) attempts
    in
    let total f = List.fold_left (fun s a -> s + f a) 0 mine in
    let outcomes k = `Int (total (fun a -> Bool.to_int (outcome_kind a.outcome = k))) in
    let usable =
      total (fun a ->
        match a.outcome with
        | Proposal_lock.Reply text -> Bool.to_int (Slots.parse text <> Slots.invalid)
        | Timeout | Failed -> 0)
    in
    let cost = total (fun a -> a.cost_micros) in
    let per_usable = if usable = 0 then `Null else `Float (float cost /. float usable) in
    `Assoc
      [ "attempts", `Int (List.length mine)
      ; "replies", outcomes "reply"
      ; "timeouts", outcomes "timeout"
      ; "failed", outcomes "failed"
      ; "usable_replies", `Int usable
      ; "input_tokens", `Int (total (fun a -> a.input_tokens))
      ; "output_tokens", `Int (total (fun a -> a.output_tokens))
      ; "cost_micros", `Int cost
      ; "cost_micros_per_usable_reply", per_usable
      ; "attested_attempts", `Int (total (fun a -> Bool.to_int (a.attestation <> None)))
      ]
  in
  `Assoc
    [ "schema", `String "s4b/grade/1"
    ; "protocol", `String plan.protocol
    ; "models", string_list plan.models
    ; "plan_digest", `String (Proposal_lock.commitment plan)
    ; "lock_digest", `String lock
    ; "arms", string_list arms
    ; "subsets", `List subsets
    ; "slots", per_model slot_counts
    ; "accounting", per_model accounting
    ]
;;

(* Commands *)

let prepare ~protocol ~models ~seed_file ~out_dir =
  let seed = read_seed seed_file in
  let plan, prompts = Proposal_lock.prepare ~protocol ~models ~seed in
  let prompt_dir = Filename.concat out_dir "prompts"
  and plan_file = Filename.concat out_dir "plan.json" in
  if not (Sys.file_exists out_dir) then Sys.mkdir out_dir 0o755;
  if Sys.file_exists plan_file || Sys.file_exists prompt_dir
  then fail "s4b: %s already holds a plan" out_dir;
  Sys.mkdir prompt_dir 0o755;
  List.iteri
    (fun i prompt ->
       write (Filename.concat prompt_dir (Printf.sprintf "%02d.txt" i)) prompt)
    prompts;
  (* written last, so a complete plan.json implies all prompts were written *)
  to_file plan_file (plan_to_json plan);
  Proposal_lock.commitment plan
;;

let lock ~plan_file ~expected_plan ~attempts_file ~out =
  let plan = read_plan ~expected:expected_plan plan_file in
  let attempts = read_attempts attempts_file in
  let lock, _ = Proposal_lock.freeze ~expected_plan plan attempts in
  to_file out (locked_to_json plan ~lock attempts);
  lock
;;

let grade ~plan_file ~expected_plan ~locked_file ~expected_lock ~seed_file =
  let plan = read_plan ~expected:expected_plan plan_file in
  let attempts = read_locked ~expected_plan ~expected_lock plan locked_file in
  let seed = read_seed seed_file in
  if Proposal_lock.seed_commitment seed <> plan.seed_commitment
  then failwith "s4b: seed does not match the plan's seed commitment";
  Proposal_lock.grade_packets ~expected_plan ~expected_lock ~seed plan attempts
  |> report plan ~lock:expected_lock attempts
;;

(* Power: two-sided alpha .05, power .80 *)

let z = 1.959964 +. 0.841621
let se ~sd n = sd /. sqrt (float n)
let mde ~sd n = z *. se ~sd n
let sizes = [ 40; 80; 120; 200 ]

let power_contrasts =
  [| "screen-base"; "screen-fixed"; "oracle-screen"; "full-screen"; "diverse-screen" |]
;;

(* Balanced strata: the stratified SE of an equally weighted mean over k strata
   with N / 5 packets each equals sqrt (mean within-stratum variance / N). *)
let power () =
  let variance xs =
    let n = float (Array.length xs) in
    let m = Array.fold_left ( +. ) 0. xs /. n in
    Array.fold_left (fun s x -> s +. ((x -. m) ** 2.)) 0. xs /. (n -. 1.)
  in
  let variances =
    Array.init (Array.length Readiness.strata) (fun stratum ->
      let diffs =
        Array.init Readiness.n (fun index ->
          let driver, discovery, selection, _ = Readiness.development stratum index in
          let net additions =
            Readiness.grade driver (Readiness.select selection additions)
          in
          let screen = net (Readiness.screen discovery) in
          [| screen -. net []
           ; screen -. net Readiness.fixed
           ; net (Readiness.oracle driver) -. screen
           ; net Readiness.expansion -. screen
           ; net (Readiness.diverse discovery) -. screen
          |])
      in
      Array.mapi (fun c _ -> variance (Array.map (fun d -> d.(c)) diffs)) power_contrasts)
  in
  Printf.printf
    "s4b-power development seed=80401 packets=%d/stratum alpha=0.05 two-sided power=0.80 \
     z=%.6f\n"
    Readiness.n
    z;
  print_endline "sd = sqrt(mean within-stratum paired variance); N_missing = 0.6 N";
  Array.iteri
    (fun c name ->
       Array.iteri
         (fun s v ->
            Printf.printf "sd %s %s %.8f\n" name Readiness.strata.(s) (sqrt v.(c)))
         variances)
    power_contrasts;
  Printf.printf "%-15s %-15s %-10s %4s %-10s %s\n" "contrast" "subset" "sd" "N" "se" "mde";
  Array.iteri
    (fun c name ->
       List.iter
         (fun (subset, k) ->
            let pooled = ref 0. in
            for s = 0 to k - 1 do
              pooled := !pooled +. variances.(s).(c)
            done;
            let sd = sqrt (!pooled /. float k) in
            List.iter
              (fun total ->
                 let n = total * k / 5 in
                 Printf.printf
                   "%-15s %-15s %.8f %4d %.8f %.8f\n"
                   name
                   subset
                   sd
                   n
                   (se ~sd n)
                   (mde ~sd n))
              sizes)
         [ "all", 5; "missing-driver", 3 ])
    power_contrasts
;;

(* Main *)

let usage =
  String.concat
    "\n"
    [ "usage: readiness [--test|--diversity|--power]"
    ; "  readiness --prepare --protocol ID --models M1,M2 --seed-file PATH --out-dir DIR"
    ; "  readiness --lock --plan FILE --expected-plan-digest HEX --attempts FILE.jsonl \
       --out FILE"
    ; "  readiness --grade --plan FILE --expected-plan-digest HEX --locked FILE \
       --expected-lock-digest HEX --seed-file PATH"
    ]
;;

(* Every listed flag is required exactly once, each with a value *)
let options allowed args =
  let rec go acc = function
    | [] -> acc
    | key :: value :: rest when List.mem key allowed && not (List.mem_assoc key acc) ->
      go ((key, value) :: acc) rest
    | key :: _ -> fail "s4b: unexpected, repeated or valueless argument %s\n%s" key usage
  in
  let acc = go [] args in
  List.iter
    (fun key -> if not (List.mem_assoc key acc) then fail "s4b: missing %s\n%s" key usage)
    allowed;
  fun key -> List.assoc key acc
;;

let run = function
  | "--prepare" :: args ->
    let arg = options [ "--protocol"; "--models"; "--seed-file"; "--out-dir" ] args in
    print_endline
      (prepare
         ~protocol:(arg "--protocol")
         ~models:(List.map String.trim (String.split_on_char ',' (arg "--models")))
         ~seed_file:(arg "--seed-file")
         ~out_dir:(arg "--out-dir"))
  | "--lock" :: args ->
    let arg =
      options [ "--plan"; "--expected-plan-digest"; "--attempts"; "--out" ] args
    in
    print_endline
      (lock
         ~plan_file:(arg "--plan")
         ~expected_plan:(arg "--expected-plan-digest")
         ~attempts_file:(arg "--attempts")
         ~out:(arg "--out"))
  | "--grade" :: args ->
    let arg =
      options
        [ "--plan"
        ; "--expected-plan-digest"
        ; "--locked"
        ; "--expected-lock-digest"
        ; "--seed-file"
        ]
        args
    in
    grade
      ~plan_file:(arg "--plan")
      ~expected_plan:(arg "--expected-plan-digest")
      ~locked_file:(arg "--locked")
      ~expected_lock:(arg "--expected-lock-digest")
      ~seed_file:(arg "--seed-file")
    |> Yojson.Safe.pretty_to_string
    |> print_endline
  | _ -> failwith usage
;;

let main argv =
  match run (List.tl (Array.to_list argv)) with
  | () -> 0
  | exception (Invalid_argument m | Failure m | Sys_error m) ->
    prerr_endline m;
    1
;;

(* Round trip in a temporary directory with the all-zero dummy seed and the
   mock attempts of Proposal_lock.test, plus negative controls. *)

let find s sub =
  let n = String.length sub in
  let rec go i =
    if i + n > String.length s
    then None
    else if String.sub s i n = sub
    then Some i
    else go (i + 1)
  in
  go 0
;;

let replace_first s ~sub ~by =
  match find s sub with
  | None -> s
  | Some i ->
    let rest = i + String.length sub in
    String.sub s 0 i ^ by ^ String.sub s rest (String.length s - rest)
;;

let round_trip root =
  let module U = Yojson.Safe.Util in
  let path = Filename.concat root in
  let out = path "out" in
  let plan_file = Filename.concat out "plan.json" in
  let seed = String.make 64 '0' in
  let models = [ "mock-a"; "mock-b" ] in
  write (path "seed") (seed ^ "\n");
  write (path "wrong-seed") (String.make 64 'f');
  write (path "bad-seed") "not a seed";
  let plan_digest =
    prepare ~protocol:"dummy-v1" ~models ~seed_file:(path "seed") ~out_dir:out
  in
  let plan, prompts = Proposal_lock.prepare ~protocol:"dummy-v1" ~models ~seed in
  assert (plan_digest = Proposal_lock.commitment plan);
  assert (find (read plan_file) seed = None);
  assert (read_plan ~expected:plan_digest plan_file = plan);
  List.iteri
    (fun i prompt ->
       assert (read (Filename.concat out (Printf.sprintf "prompts/%02d.txt" i)) = prompt))
    prompts;
  let attempts =
    List.concat_map
      (fun served ->
         List.mapi
           (fun packet prompt ->
              let outcome : Proposal_lock.outcome =
                match served, packet with
                | "mock-a", 0 -> Timeout
                | "mock-a", 1 -> Failed
                | "mock-a", 2 -> Reply "malformed"
                | "mock-a", _ -> Reply {|["AB","AB","A","PASS"]|}
                | _ -> Reply {|["AB","AC","AD","AE"]|}
              in
              { Proposal_lock.packet
              ; prompt_hash = Proposal_lock.hash prompt
              ; served
              ; request_id = served ^ string_of_int packet
              ; input_tokens = 100
              ; output_tokens = 7
              ; cost_micros = 5
              ; evaluator_calls = 0
              ; outcome
              ; attestation = None
              })
           prompts)
      models
  in
  let lines = List.map attempt_to_json attempts in
  let jsonl name rows =
    let line json = Yojson.Safe.to_string json ^ "\n" in
    write (path name) (String.concat "" (List.map line rows));
    path name
  in
  let lock_with ?(plan = plan_file) ?(expected = plan_digest) name rows =
    lock
      ~plan_file:plan
      ~expected_plan:expected
      ~attempts_file:(jsonl name rows)
      ~out:(path (name ^ ".locked"))
  in
  (* the library's dummy lock digest, from files *)
  let expected_lock = lock_with "attempts" lines in
  assert (
    expected_lock = "d1b1bda467c560202f94531dc1a98a2ceb4f2ee1d4a1e8f230a96ccd5266c64c");
  (* permuted lines with reversed keys and blank lines lock identically *)
  let reversed = function
    | `Assoc kv -> `Assoc (List.rev kv)
    | json -> json
  in
  let shuffled = List.init 80 (fun i -> reversed (List.nth lines (i * 37 mod 80))) in
  assert (lock_with "shuffled" shuffled = expected_lock);
  assert (read (path "attempts.locked") = read (path "shuffled.locked"));
  write (path "blank") ("\n" ^ read (path "attempts") ^ "\n\n");
  let blank = path "blank" in
  assert (
    lock ~plan_file ~expected_plan:plan_digest ~attempts_file:blank ~out:(path "b")
    = expected_lock);
  let grade_with ?(locked = path "attempts.locked") ?(lock = expected_lock) seed_name =
    grade
      ~plan_file
      ~expected_plan:plan_digest
      ~locked_file:locked
      ~expected_lock:lock
      ~seed_file:(path seed_name)
  in
  let report = grade_with "seed" in
  let get keys = List.fold_left (fun j k -> U.member k j) report keys in
  let subsets = U.to_list (get [ "subsets" ]) in
  assert (List.length subsets = 7);
  List.iter
    (fun subset ->
       let net = U.member "net" subset in
       assert (U.member "model:mock-b" net = U.member "fixed" net);
       assert (List.length (U.to_list (U.member "paired" subset)) = 7))
    subsets;
  let sizes = List.map (fun s -> U.to_int (U.member "packets" s)) subsets in
  assert (sizes = [ 40; 24; 8; 8; 8; 8; 8 ]);
  let counts model = List.map (fun k -> U.to_int (get [ "slots"; model; k ])) kinds in
  assert (counts "mock-a" = [ 37; 37; 37; 4; 37; 4; 4 ]);
  assert (counts "mock-b" = [ 160; 0; 0; 0; 0; 0; 0 ]);
  let account model k = get [ "accounting"; model; k ] in
  assert (U.to_int (account "mock-a" "cost_micros") = 200);
  assert (U.to_int (account "mock-a" "usable_replies") = 37);
  assert (U.to_float (account "mock-b" "cost_micros_per_usable_reply") = 5.);
  let reject f =
    match f () with
    | _ -> failwith "s4b cli: invalid handoff accepted"
    | exception (Invalid_argument _ | Failure _ | Sys_error _) -> ()
  in
  (* registrar controls *)
  let first = List.hd attempts
  and second = List.nth attempts 1
  and rest = List.tl lines in
  let variant name a = lock_with name (attempt_to_json a :: rest) in
  let other_prompt = Proposal_lock.hash (List.nth prompts 1) in
  reject (fun () -> variant "prompt" { first with prompt_hash = other_prompt });
  reject (fun () -> variant "reused" { first with request_id = second.request_id });
  reject (fun () -> variant "served" { first with served = "other" });
  reject (fun () -> variant "evaluator" { first with evaluator_calls = 1 });
  reject (fun () -> variant "tokens" { first with input_tokens = -1 });
  let retry = attempt_to_json { first with request_id = "retry" } in
  reject (fun () -> lock_with "retry" (retry :: lines));
  reject (fun () -> lock_with "missing" rest);
  reject (fun () -> lock_with ~expected:(String.make 64 '0') "wrong-plan" lines);
  let tampered = { plan with prompts = other_prompt :: List.tl plan.prompts } in
  to_file (path "tampered-plan.json") (plan_to_json tampered);
  reject (fun () -> lock_with ~plan:(path "tampered-plan.json") "tampered" lines);
  let attempts_file = path "attempts" in
  reject (fun () ->
    lock ~plan_file ~expected_plan:plan_digest ~attempts_file ~out:(path "b"));
  let with_key key value = function
    | `Assoc kv -> `Assoc (kv @ [ key, value ])
    | json -> json
  in
  let attested name value =
    lock_with name (with_key "attestation" value (List.hd lines) :: rest)
  in
  let a1 = attested "attested-1" (`Assoc [ "b", `Int 1; "a", `String "x" ]) in
  assert (a1 = attested "attested-2" (`Assoc [ "a", `String "x"; "b", `Int 1 ]));
  assert (a1 <> expected_lock && attested "attested-null" `Null = expected_lock);
  reject (fun () -> attested "attested-empty" (`String ""));
  reject (fun () -> lock_with "extra" (with_key "note" `Null (List.hd lines) :: rest));
  let attested_report = grade_with ~locked:(path "attested-1.locked") ~lock:a1 "seed" in
  let attested_count = [ "accounting"; "mock-a"; "attested_attempts" ] in
  assert (
    U.to_int (List.fold_left (fun j k -> U.member k j) attested_report attested_count) = 1);
  (* evaluator controls *)
  reject (fun () -> grade_with "wrong-seed");
  reject (fun () -> grade_with "bad-seed");
  reject (fun () -> grade_with ~lock:(String.make 64 '0') "seed");
  reject (fun () -> grade_with ~locked:(path "attested-1.locked") "seed");
  let locked_text = read (path "attempts.locked") in
  let altered name ~sub ~by =
    let text = replace_first locked_text ~sub ~by in
    assert (text <> locked_text);
    write (path name) text;
    path name
  in
  let after_lock = altered "altered.locked" ~sub:{|\"PASS\"]|} ~by:{|\"AF\"]|} in
  reject (fun () -> grade_with ~locked:after_lock "seed");
  let zeros = String.make 64 '0' in
  let relabelled = altered "relabelled.locked" ~sub:expected_lock ~by:zeros in
  reject (fun () -> grade_with ~locked:relabelled "seed");
  let locked_json = json_of_file (path "attempts.locked") in
  let receipts = U.to_list (U.member "receipts" locked_json) in
  let fingerprint = U.to_string (U.member "fingerprint" (List.hd receipts)) in
  let receipt = altered "receipt.locked" ~sub:fingerprint ~by:zeros in
  reject (fun () -> grade_with ~locked:receipt "seed");
  Printf.printf "s4b cli round trip: prepare, lock, grade; %s\n" expected_lock
;;

let test () =
  assert (Float.abs (se ~sd:0.15 24 -. 0.0306186) < 1e-6);
  assert (Float.abs (mde ~sd:0.15 24 -. 0.0857807) < 1e-6);
  let root = Filename.temp_dir "s4b-cli" "" in
  Fun.protect ~finally:(fun () -> remove root) (fun () -> round_trip root)
;;

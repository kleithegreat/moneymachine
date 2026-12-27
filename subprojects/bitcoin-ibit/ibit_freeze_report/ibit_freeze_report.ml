module A = Ibit_admit
module D = Ibit_design
module I = Ibit_infer
module Mf = Ibit_manifest
module Sp = Ibit_support
module H = Hl_flow_shock

type gate =
  { name : string
  ; measured : string
  ; required : string
  ; margin : float option
  ; pass : bool
  }

type t =
  { digest : string
  ; frozen : D.frozen
  ; gates : gate list
  ; blocking : string list
  ; json : Yojson.Safe.t
  ; summary : string
  }

let iso d =
  let y, m, dd = H.civil_of_days d in
  Printf.sprintf "%04d-%02d-%02d" y m dd
;;

let sha256 s = Digestif.SHA256.(to_hex (digest_string s))
let distinct l = List.length (List.sort_uniq compare l)

let tally l =
  let t = Hashtbl.create 16 in
  List.iter
    (fun k -> Hashtbl.replace t k (1 + Option.value ~default:0 (Hashtbl.find_opt t k)))
    l;
  Hashtbl.fold (fun k n acc -> (k, n) :: acc) t [] |> List.sort compare
;;

let is_slow d = A.era_of_date d = Some A.Slow

let quantile q l =
  match List.sort compare l with
  | [] -> None
  | s ->
    let n = List.length s in
    Some (List.nth s (min (n - 1) (int_of_float (q *. float n))))
;;

(* ---- JSON ---- *)

let jint n = `Int n
let jstr s = `String s
let jf x = if Float.is_finite x then `Float x else `Null
let jopt f = Option.fold ~none:`Null ~some:f
let jcounts l = `Assoc (List.map (fun (k, n) -> k, jint n) l)

let rec path j = function
  | [] -> Some j
  | k :: tl ->
    (match j with
     | `Assoc l -> Option.bind (List.assoc_opt k l) (fun v -> path v tl)
     | _ -> None)
;;

let int_at j keys =
  match path j keys with
  | Some (`Int n) -> Some n
  | _ -> None
;;

let str_at j keys =
  match path j keys with
  | Some (`String s) -> Some s
  | _ -> None
;;

(* ---- Gates ---- *)

let at_least name n floor =
  { name
  ; measured = string_of_int n
  ; required = Printf.sprintf ">= %d" floor
  ; margin = Some (float (n - floor))
  ; pass = n >= floor
  }
;;

(* A share compared exactly: num / den >= pct / 100. An empty denominator fails. *)
let share name num den pct =
  { name
  ; measured =
      (if den = 0
       then "0/0"
       else Printf.sprintf "%d/%d = %.1f%%" num den (100. *. float num /. float den))
  ; required = Printf.sprintf ">= %d%%" pct
  ; margin =
      (if den = 0 then None else Some ((100. *. float num /. float den) -. float pct))
  ; pass = den > 0 && 100 * num >= pct * den
  }
;;

let yes name ok measured required = { name; measured; required; margin = None; pass = ok }

let support_gates (f : D.frozen) =
  let ep e =
    List.find (fun (x : Sp.endpoint_support) -> x.endpoint = e) f.support.endpoints
  in
  let net = ep Sp.Net_s
  and base = ep Sp.Baselines
  and repl = ep Sp.Replenished in
  let m = f.measurement in
  [ at_least "S admissions" net.n 100
  ; at_least "S admission dates" net.dates 70
  ; share "S with both baselines" base.n net.n 70
  ; share "S with a replenished control" repl.n net.n 50
  ; at_least "S/R pairs" repl.n 75
  ; at_least "S/R pair dates" repl.dates 50
  ; at_least "slow-era S/R pair dates" repl.slow_dates 25
  ]
  @ List.concat_map
      (fun (s : Sp.endpoint_support) ->
         let n = Sp.endpoint_name s.endpoint in
         [ at_least (n ^ " dates") s.dates I.min_dates
         ; at_least (n ^ " weeks") s.weeks I.min_weeks
         ])
      [ net; base; repl ]
  @ [ share
        "slow-era triggers with a timely fresh check"
        m.timely_fresh
        m.accepted_triggers
        50
    ; share "slow-era S meeting J" m.admitted_j m.admitted 25
    ]
;;

let design_gate (f : D.frozen) =
  match f.design with
  | Error e -> yes "structural design rank" false e "full rank"
  | Ok d ->
    let ok = I.design_gate d = I.Met in
    yes
      "structural design rank"
      ok
      (Printf.sprintf "%d of %d, condition %.3g" d.rank d.cols d.condition)
      "full rank, finite condition"
;;

(* The judge holds when more than 5% of S events lack a pool; quotes can only add to these. *)
let pool_gate (f : D.frozen) =
  let n = List.length f.s in
  let lacking = List.length (List.filter (fun (e : D.s_event) -> e.pool = []) f.s) in
  share "S with a clock-placebo pool" (n - lacking) n 95
;;

let session_gate (f : D.frozen) =
  match f.inventory with
  | Ok () -> yes "registered session identities" true "137 of 137 dates" "exact date list"
  | Error l ->
    yes "registered session identities" false (String.concat "; " l) "exact date list"
;;

(* ---- The manifest's rows ---- *)

let tagged m k tag =
  List.filter_map
    (function
      | t :: rest when t = tag -> Some rest
      | _ -> None)
    (Mf.rows m k)
;;

(* The report is not covered by the manifest's digest, so what it says of the witness, the
   replay and the stage must be what the manifest froze. *)
let agreement m (f : D.frozen) r =
  let frozen tag = tagged m Mf.Exclusions tag in
  let count k =
    match
      List.filter (fun row -> List.length row = 2 && List.hd row = k) (frozen "witness")
    with
    | [ [ _; n ] ] -> int_of_string_opt n
    | _ -> None
  in
  let one tag =
    match frozen tag with
    | [ [ v ] ] -> Some v
    | _ -> None
  in
  let same what ok = if ok then [] else [ what ] in
  let discrepancies =
    match path r [ "witness"; "discrepancies" ] with
    | Some (`Assoc l) ->
      List.map
        (function
          | k, `Int n -> [ k; string_of_int n ]
          | k, _ -> [ k; "?" ])
        l
    | _ -> [ [ "?" ] ]
  in
  let issues =
    match path r [ "replay"; "validity" ] with
    | Some (`List l) ->
      List.map
        (function
          | `String s -> [ s ]
          | _ -> [ "?" ])
        l
    | _ -> [ [ "?" ] ]
  in
  let bad =
    List.concat_map
      (fun k ->
         let n = count k in
         same ("witness " ^ k) (n <> None && int_at r [ "witness"; k ] = n))
      [ "matches"; "dates"; "buys"; "sells"; "fast"; "slow" ]
    @ same
        "witness verdict"
        (one "witness_verdict" <> None
         && str_at r [ "witness"; "verdict" ] = one "witness_verdict")
    @ same
        "witness disagreements"
        (List.sort compare discrepancies
         = List.sort compare (frozen "witness_discrepancy"))
    @ same
        "replay validity"
        (issues = frozen "replay_issue"
         && one "replay"
            = Some
                (if issues = [] && not (List.mem_assoc "replay_invalid" f.holds)
                 then "valid"
                 else "invalid"))
    @ same
        "stage"
        (str_at r [ "stage" ]
         = Some (if f.holds = [] then "ready_for_target_join" else "hold"))
  in
  yes
    "report agrees with the frozen run"
    (bad = [])
    (if bad = [] then "yes" else "differs: " ^ String.concat ", " bad)
    "yes"
;;

let witness_gates r =
  let n k = Option.value ~default:0 (int_at r [ "witness"; k ]) in
  let unexplained =
    match path r [ "witness"; "discrepancies" ] with
    | Some (`Assoc l) ->
      List.fold_left
        (fun s -> function
           | _, `Int n -> s + n
           | _ -> s)
        0
        l
    | _ -> -1
  in
  [ at_least "witness matches" (n "matches") 10_000
  ; at_least "witness dates" (n "dates") 3
  ; at_least "witness buys" (n "buys") 1_000
  ; at_least "witness sells" (n "sells") 1_000
  ; yes
      "witness covers both eras"
      (n "fast" > 0 && n "slow" > 0)
      (Printf.sprintf "%d fast, %d slow" (n "fast") (n "slow"))
      "both"
  ; yes
      "witness unexplained disagreements"
      (unexplained = 0 && str_at r [ "witness"; "verdict" ] = Some "pass")
      (if unexplained < 0 then "not run" else string_of_int unexplained)
      "0"
  ; yes
      "replay valid"
      (path r [ "replay"; "validity" ] = Some (`List []))
      (match path r [ "replay"; "validity" ] with
       | Some (`List []) -> "no issue"
       | Some j -> Yojson.Safe.to_string j
       | None -> "not run")
      "no conflict, protected or malformed line"
  ]
;;

let cell2 l i =
  try List.nth l i with
  | _ -> ""
;;

let signals_json m =
  let sig_ = tagged m Mf.Events "signal" in
  let up = List.length (List.filter (fun r -> cell2 r 4 = "1") sig_) in
  up, List.length sig_ - up
;;

let refusals m = tally (List.map (fun r -> cell2 r 1) (tagged m Mf.Exclusions "refused"))

let shadow_drops m =
  tally (List.map (fun r -> cell2 r 2) (tagged m Mf.Exclusions "shadow_dropped"))
;;

let unmatched m name =
  tagged m Mf.Matches "match"
  |> List.filter_map (fun r ->
    if cell2 r 1 = name && cell2 r 2 = "unmatched" then Some (cell2 r 3) else None)
  |> tally
;;

let grid m name =
  let rows = tagged m Mf.Policies (name ^ "_grid") in
  let sum i =
    List.fold_left
      (fun s r -> s + Option.value ~default:0 (int_of_string_opt (cell2 r i)))
      0
      rows
  in
  `Assoc
    [ "seconds", jint (sum 1)
    ; "no_momentum", jint (sum 2)
    ; "no_volatility", jint (sum 3)
    ; "below_rule", jint (sum 4)
    ; "qualifying_up", jint (sum 5)
    ; "qualifying_down", jint (sum 6)
    ; "without_volatility_bin", jint (sum 7)
    ]
;;

let holding_ms = A.horizon_latency_ms + A.horizon_ms

(* §9.2: DEFF = 1 + rho (sum m_d^2 / N - 1); MDE = 112 / sqrt N_eff at 40 bp. *)
let planning dates =
  let n = List.length dates in
  let sq = List.fold_left (fun s (_, m) -> s + (m * m)) 0 (tally dates) in
  `List
    (List.map
       (fun rho ->
          let deff = 1. +. (rho *. ((float sq /. float (max 1 n)) -. 1.)) in
          let neff = float n /. deff in
          `Assoc
            [ "within_session_rho", `Float rho
            ; "n_eff", jf neff
            ; "mde_bps_at_40bp_sd", jf (112. /. sqrt neff)
            ])
       [ 0.; 0.5; 1. ])
;;

let concentration dates =
  let n = List.length dates in
  let top l = List.fold_left (fun a (_, k) -> max a k) 0 l in
  `Assoc
    [ "events", jint n
    ; "dates", jint (distinct dates)
    ; "weeks", jint (distinct (List.map A.week_of_date dates))
    ; "fast_dates", jint (distinct (List.filter (fun d -> not (is_slow d)) dates))
    ; "slow_dates", jint (distinct (List.filter is_slow dates))
    ; "largest_date", jint (top (tally dates))
    ; "largest_week", jint (top (tally (List.map A.week_of_date dates)))
    ; "planning", planning dates
    ]
;;

let comparator_json m (f : D.frozen) name pick =
  let matched =
    List.filter_map (fun (e : D.s_event) -> Option.map (fun c -> e, c) (pick e)) f.s
  in
  let count p = List.length (List.filter p matched) in
  let gaps =
    List.map
      (fun ((e : D.s_event), (c : D.control)) -> abs (e.decision_ms - c.time) / 1000)
      matched
  in
  let lost p =
    List.length (List.filter (fun (e : D.s_event) -> pick e = None && p e) f.s)
  in
  `Assoc
    [ "matched", jint (List.length matched)
    ; "earlier", jint (count (fun (e, c) -> c.time < e.decision_ms))
    ; "later", jint (count (fun (e, c) -> c.time > e.decision_ms))
    ; "unmatched", jcounts (unmatched m name)
    ; ( "unmatched_by_era"
      , `Assoc
          [ "fast", jint (lost (fun e -> not (is_slow e.session)))
          ; "slow", jint (lost (fun e -> is_slow e.session))
          ] )
    ; "median_gap_s", jopt jint (quantile 0.5 gaps)
    ; "largest_gap_s", jopt jint (quantile 1. gaps)
    ; "support", concentration (List.map (fun ((e : D.s_event), _) -> e.session) matched)
    ]
;;

(* Session x block cells by which strategies act in them, and how often a baseline policy
   holds at the same time as S. *)
let policies_json m (f : D.frozen) =
  let has l d b =
    List.exists (fun (a : D.admission) -> a.a_session = d && a.a_block = b) l
  in
  let s_in d b =
    List.find_opt (fun (e : D.s_event) -> e.session = d && e.block = b) f.s
  in
  let cells = List.concat_map (fun d -> [ d, A.Am; d, A.Pm ]) f.sessions in
  let one name l =
    let kind (d, b) =
      match s_in d b <> None, has l d b with
      | true, true -> "both"
      | true, false -> "s_only"
      | false, true -> "baseline_only"
      | false, false -> "neither"
    in
    let counts = tally (List.map kind cells) in
    let overlapping =
      List.length
        (List.filter
           (fun (e : D.s_event) ->
              List.exists
                (fun (a : D.admission) -> abs (a.at_ms - e.decision_ms) <= holding_ms)
                l)
           f.s)
    in
    ( name
    , `Assoc
        [ "admitted", jint (List.length l)
        ; ( "cells"
          , jcounts
              (List.map
                 (fun k -> k, Option.value ~default:0 (List.assoc_opt k counts))
                 [ "both"; "s_only"; "baseline_only"; "neither" ]) )
        ; "s_events_held_at_the_same_time", jint overlapping
        ; "grid", grid m (String.lowercase_ascii name)
        ] )
  in
  `Assoc [ "cells", jint (List.length cells); one "B0" f.b0_policy; one "B1" f.b1_policy ]
;;

let design_json (f : D.frozen) =
  match f.design with
  | Error e -> `Assoc [ "error", jstr e ]
  | Ok d ->
    let paired = List.filter (fun (e : D.s_event) -> e.r <> None) f.s in
    let named = List.mapi (fun i (e : D.s_event) -> d.leverage.(i), e) paired in
    let top =
      List.sort (fun (a, _) (b, _) -> compare b a) named
      |> List.filteri (fun i _ -> i < 5)
    in
    let twice = 2. *. float d.cols /. float d.rows in
    `Assoc
      [ "rows", jint d.rows
      ; "columns", jint d.cols
      ; "rank", jint d.rank
      ; "condition", jf d.condition
      ; "column_names", `List (List.map jstr ("intercept" :: D.columns))
      ; "singular_values", `List (Array.to_list (Array.map jf d.singular_values))
      ; "max_leverage", jf d.max_leverage
      ; "mean_leverage", jf (float d.rank /. float d.rows)
      ; ( "pairs_above_twice_mean_leverage"
        , jint (List.length (List.filter (fun (l, _) -> l > twice) named)) )
      ; "max_abs_intercept_weight", jf d.max_abs_weight
      ; "equal_weight", jf (1. /. float d.rows)
      ; "negative_weight_sum", jf d.negative_weight_sum
      ; ( "highest_leverage"
        , `List
            (List.map
               (fun (l, (e : D.s_event)) ->
                  `Assoc
                    [ "sid", jint e.sid
                    ; "session", jstr (iso e.session)
                    ; "leverage", jf l
                    ])
               top) )
      ]
;;

let pools_json (f : D.frozen) =
  let sizes = List.map (fun (e : D.s_event) -> List.length e.pool) f.s in
  `Assoc
    [ "step_ms", jint f.pool_options.step_ms
    ; "events_without_a_pool", jint (List.length (List.filter (( = ) 0) sizes))
    ; "smallest", jopt jint (quantile 0. sizes)
    ; "median", jopt jint (quantile 0.5 sizes)
    ; "largest", jopt jint (quantile 1. sizes)
    ]
;;

(* The session list as frozen text: its digest pins identities, not a count. *)
let session_text days = String.concat "" (List.map (fun d -> iso d ^ "\n") days)

let sessions_json (f : D.frozen) =
  let on d = List.length (List.filter (fun (e : D.s_event) -> e.session = d) f.s) in
  `Assoc
    [ "count", jint (List.length f.sessions)
    ; "sha256", jstr (sha256 (session_text f.sessions))
    ; "registered_sha256", jstr (sha256 (session_text A.registered_dates))
    ; ( "list"
      , `List
          (List.map
             (fun d ->
                `Assoc
                  [ "date", jstr (iso d)
                  ; "era", jstr (if is_slow d then "slow" else "fast")
                  ; "week", jint (A.week_of_date d)
                  ; "s_events", jint (on d)
                  ])
             f.sessions) )
    ]
;;

(* The S/B0/B1/R identities the join will use, as one text whose digest can be quoted. *)
let match_text (f : D.frozen) =
  let c = function
    | None -> "-"
    | Some (c : D.control) -> Printf.sprintf "%d@%d" c.cid c.time
  in
  String.concat
    ""
    (List.map
       (fun (e : D.s_event) ->
          Printf.sprintf
            "%d@%d b0=%s b1=%s r=%s\n"
            e.sid
            e.decision_ms
            (c e.b0)
            (c e.b1)
            (c e.r))
       f.s)
;;

let gate_json g =
  `Assoc
    [ "name", jstr g.name
    ; "measured", jstr g.measured
    ; "required", jstr g.required
    ; "margin", jopt jf g.margin
    ; "pass", `Bool g.pass
    ]
;;

(* ---- Summary ---- *)

let summary ~digest ~blocking ~gates (f : D.frozen) m r =
  let b = Buffer.create 4096 in
  let p fmt = Printf.ksprintf (Buffer.add_string b) fmt in
  let n l = List.length l in
  p "# H-1 source freeze\n\n";
  (match blocking with
   | [] ->
     p
       "**Source side ready.** Targets may be requested once a person has attested the \
        rights and recorded the digest below. This says nothing about returns.\n\n"
   | l ->
     p "**HOLD: no target may be requested.** Blocking:\n\n";
     List.iter (fun x -> p "- %s\n" x) l;
     p "\n");
  p "- Manifest digest: `%s`\n" digest;
  p "- Code: `%s`\n" (Mf.code m).rev;
  p "- Input hour files: %d\n" (n (Mf.inputs m));
  p
    "- Sessions: %d (%d fast, %d slow)\n\n"
    (n f.sessions)
    (n (List.filter (fun d -> not (is_slow d)) f.sessions))
    (n (List.filter is_slow f.sessions));
  p "## Gates\n\n| Gate | Measured | Required | Result |\n|---|---|---|---|\n";
  List.iter
    (fun g ->
       p
         "| %s | %s | %s | %s |\n"
         g.name
         g.measured
         g.required
         (if g.pass then "pass" else "**fail**"))
    gates;
  let up, down = signals_json m in
  p "\n## Events\n\n| Step | Count |\n|---|---|\n";
  p "| Confirmed shocks, both signs | %d |\n" (up + down);
  p "| Buys | %d |\n" up;
  Option.iter
    (fun k -> p "| Buys inside a session's blocks | %d |\n" k)
    (int_at r [ "admissions"; "buys_in_mask" ]);
  p "| Admitted S, first per block | %d |\n" (n f.s);
  let have g = n (List.filter g f.s) in
  p "| with B0 | %d |\n" (have (fun e -> e.b0 <> None));
  p "| with B1 | %d |\n" (have (fun e -> e.b1 <> None));
  p "| with both baselines | %d |\n" (have (fun e -> e.b0 <> None && e.b1 <> None));
  p "| with a replenished control | %d |\n" (have (fun e -> e.r <> None));
  p "| Sell shocks for the wrong-sign test | %d |\n" (n f.sells);
  p "\nRefused confirmations:";
  (match refusals m with
   | [] -> p " none"
   | l -> List.iter (fun (k, c) -> p " %s %d;" k c) l);
  p "\n\n";
  (match f.design with
   | Error e -> p "Structural design: %s.\n" e
   | Ok d ->
     p
       "Structural design: %d pairs, %d columns, rank %d, condition %.3g. Largest \
        leverage %.3f against a mean of %.3f; negative intercept weights sum to %.3f.\n"
       d.rows
       d.cols
       d.rank
       d.condition
       d.max_leverage
       (float d.rank /. float d.rows)
       d.negative_weight_sum);
  Buffer.contents b
;;

(* ---- Assembly ---- *)

let make m ~report:r =
  let digest = Mf.digest m in
  match D.of_manifest m with
  | Error l -> Error l
  | Ok f ->
    let support = support_gates f in
    let gates =
      (session_gate f :: agreement m f r :: witness_gates r)
      @ support
      @ [ design_gate f; pool_gate f ]
    in
    let errors =
      (if str_at r [ "schema" ] = Some "mm-ibit-handoff/1"
       then []
       else [ "report is not mm-ibit-handoff/1" ])
      @ (if str_at r [ "manifest"; "digest" ] = Some digest
         then []
         else [ "report names another manifest" ])
      @
      let adequate = f.support.verdict = Sp.Support_adequate in
      if List.for_all (fun g -> g.pass) support = adequate
      then []
      else [ "gate table disagrees with Ibit_support" ]
    in
    if errors <> []
    then Error errors
    else (
      let blocking =
        List.map (fun (k, d) -> k ^ ": " ^ d) f.holds
        @ List.filter_map
            (fun g ->
               if g.pass
               then None
               else
                 Some (Printf.sprintf "%s: %s, required %s" g.name g.measured g.required))
            gates
      in
      let up, down = signals_json m in
      let b0_json = comparator_json m f "b0" (fun e -> e.b0) in
      let b1_json = comparator_json m f "b1" (fun e -> e.b1) in
      let r_json = comparator_json m f "r" (fun e -> e.r) in
      let common =
        List.filter (fun (e : D.s_event) -> e.b0 <> None && e.b1 <> None) f.s
      in
      let by p = List.length (List.filter p f.s) in
      let copy keys = Option.value ~default:`Null (path r keys) in
      let json =
        `Assoc
          [ "schema", jstr "mm-ibit-freeze/1"
          ; ( "scope"
            , jstr
                "source side only: no quote, return or other target was read; readiness \
                 is not evidence about returns" )
          ; "state", jstr (if blocking = [] then "ready" else "hold")
          ; "blocking", `List (List.map jstr blocking)
          ; "gates", `List (List.map gate_json gates)
          ; ( "identity"
            , `Assoc
                [ "manifest_digest", jstr digest
                ; ( "sections"
                  , `Assoc
                      (List.map
                         (fun (k, d) -> Mf.kind_name k, jstr d)
                         (Mf.section_digests m)) )
                ; "rev", jstr (Mf.code m).rev
                ; "target", jstr (Mf.code m).target
                ; "inputs", jint (List.length (Mf.inputs m))
                ; "matches_sha256", jstr (sha256 (match_text f))
                ] )
          ; "sessions", sessions_json f
          ; ( "funnel"
            , `Assoc
                [ "confirmed_buys", jint up
                ; "confirmed_sells", jint down
                ; "admissions", copy [ "admissions" ]
                ; "refused", jcounts (refusals m)
                ; "admitted", jint (List.length f.s)
                ; "admitted_am", jint (by (fun e -> e.block = A.Am))
                ; "admitted_pm", jint (by (fun e -> e.block = A.Pm))
                ; "admitted_fast", jint (by (fun e -> not (is_slow e.session)))
                ; "admitted_slow", jint (by (fun e -> is_slow e.session))
                ; "sell_admissions", jint (List.length f.sells)
                ; "shadow_dropped", jcounts (shadow_drops m)
                ; "replay", copy [ "replay" ]
                ; "slow_quality", copy [ "slow_quality" ]
                ] )
          ; ( "matching"
            , `Assoc
                [ "B0", b0_json
                ; "B1", b1_json
                ; "R", r_json
                ; ( "common_baselines"
                  , concentration (List.map (fun (e : D.s_event) -> e.session) common) )
                ; "net_s", concentration (List.map (fun (e : D.s_event) -> e.session) f.s)
                ] )
          ; "policies", policies_json m f
          ; "design", design_json f
          ; "clock_pools", pools_json f
          ; "witness", copy [ "witness" ]
          ]
      in
      Ok
        { digest
        ; frozen = f
        ; gates
        ; blocking
        ; json
        ; summary = summary ~digest ~blocking ~gates f m r
        })
;;

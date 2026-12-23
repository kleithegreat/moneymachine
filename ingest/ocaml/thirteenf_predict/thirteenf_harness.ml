(* See thirteenf_harness.mli. *)

module T = Thirteenf
module D = Thirteenf_data
module V = Thirteenf_develop
module F = Thirteenf_family
module G = Thirteenf_gates
module I = Thirteenf_identity
module P = Thirteenf_pairs
module R = Thirteenf_reconcile
module Rel = Thirteenf_relations
module X = Thirteenf_predict
module SM = Map.Make (String)
module SS = Set.Make (String)

type ambiguous =
  | Set_aside
  | Use_partial

type when_silent =
  | Abstain
  | Follow_raw

type identity =
  | Labels
  | At_window_start
  | At_window_end
  | Lineage

type window =
  { label : string
  ; period : string
  }

type settings =
  { windows : window list
  ; history_quarters : int
  ; convention : R.convention
  ; issuers : V.issuers
  ; family_policy : Rel.policy
  ; near_identical : Rel.near_identical option
  ; ambiguous_families : ambiguous
  ; graph : X.params
  ; votes : [ `Adjusted | `Raw ]
  ; when_silent : when_silent
  ; identity : identity
  ; timing : P.timing
  ; gates : G.conventions
  ; n_eff : string option
  }

let n_eff_candidates =
  [ "independent"
  ; "day_clusters"
  ; "family_clusters"
  ; "day_or_family_clusters"
  ; "run3_formula_partial"
  ]
;;

(* --- Settings ------------------------------------------------------------------------------------------ *)

let sha256 s = Digestif.SHA256.(to_hex (digest_string s))

exception Bad of string

let bad fmt = Printf.ksprintf (fun m -> raise (Bad m)) fmt

(* An object with exactly these fields, once each. *)
let fields what names = function
  | `Assoc l ->
    List.iter
      (fun (k, _) -> if not (List.mem k names) then bad "%s: unknown field %s" what k)
      l;
    fun k ->
      (match List.filter (fun (k', _) -> k' = k) l with
       | [ (_, v) ] -> v
       | [] -> bad "%s: no field %s" what k
       | _ -> bad "%s: %s is given twice" what k)
  | _ -> bad "%s: not an object" what
;;

let text what = function
  | `String s -> s
  | _ -> bad "%s: not a string" what
;;

let whole what = function
  | `Int n -> n
  | _ -> bad "%s: not a whole number" what
;;

let choice what table v =
  let s = text what v in
  match List.assoc_opt s table with
  | Some x -> x
  | None -> bad "%s: %S is not one of %s" what s (String.concat ", " (List.map fst table))
;;

let optional f = function
  | `Null -> None
  | v -> Some (f v)
;;

let code table v = fst (List.find (fun (_, x) -> x = v) table)
let ambiguous_table = [ "set_aside", Set_aside; "use_partial", Use_partial ]
let silent_table = [ "abstain", Abstain; "raw_breadth", Follow_raw ]
let votes_table = [ "adjusted", `Adjusted; "raw", `Raw ]

let identity_table =
  [ "labels", Labels
  ; "window_start", At_window_start
  ; "window_end", At_window_end
  ; "lineage", Lineage
  ]
;;

let timing_table =
  [ "received_known_at", P.Received_known_at
  ; "acceptance_time", P.Acceptance_time
  ; "interval_unresolved", P.Interval_unresolved
  ; "filing_day_only", P.Filing_day_only
  ]
;;

let count_table =
  [ "events", G.Count_events; "scored", G.Count_scored; "decided", G.Count_decided ]
;;

let tie_table = [ "no_credit", G.No_credit; "half_credit", G.Half_credit ]

let removal_table =
  [ "each_separately", G.Each_separately
  ; "jointly", G.Jointly
  ; "each_and_jointly", G.Each_and_jointly
  ]
;;

let survival_table =
  [ "at_registered_margin", G.At_registered_margin
  ; "positive_improvement", G.Positive_improvement
  ]
;;

let measure_table =
  [ "same_cusips", Rel.Same_cusips; "same_cusips_and_shares", Rel.Same_cusips_and_shares ]
;;

let setting_fields =
  [ "schema"
  ; "windows"
  ; "history_quarters"
  ; "convention"
  ; "issuers"
  ; "family_policy"
  ; "near_identical"
  ; "ambiguous_families"
  ; "graph"
  ; "votes"
  ; "when_silent"
  ; "identity"
  ; "timing"
  ; "gates"
  ; "n_eff"
  ]
;;

let schema = "thirteenf_harness/1"

let code_list what = function
  | `Assoc l -> List.map (fun (k, v) -> k, text (what ^ "." ^ k) v) l
  | _ -> bad "%s: not an object" what
;;

let settings_of_json ~dir j =
  let of_result what = function
    | Ok x -> x
    | Error m -> bad "%s: %s" what m
  in
  match
    let get = fields "settings" setting_fields j in
    if text "schema" (get "schema") <> schema then bad "schema: expected %s" schema;
    let windows =
      match get "windows" with
      | `List (_ :: _ as l) ->
        List.map
          (fun w ->
             let g = fields "window" [ "label"; "period" ] w in
             { label = text "window.label" (g "label")
             ; period = text "window.period" (g "period")
             })
          l
      | _ -> bad "windows: not a nonempty list"
    in
    if
      List.length (List.sort_uniq compare (List.map (fun w -> w.label) windows))
      <> List.length windows
    then bad "windows: a label is repeated";
    let history_quarters = whole "history_quarters" (get "history_quarters") in
    if history_quarters < 1 || history_quarters > 20
    then bad "history_quarters: outside 1 to 20";
    let gates =
      let g =
        fields
          "gates"
          [ "decision_count"
          ; "tie_credit"
          ; "family_rank"
          ; "busiest_day"
          ; "removal"
          ; "survival"
          ]
          (get "gates")
      in
      { G.decision_count =
          optional (choice "gates.decision_count" count_table) (g "decision_count")
      ; tie_credit = optional (choice "gates.tie_credit" tie_table) (g "tie_credit")
      ; family_rank =
          optional
            (choice "gates.family_rank" [ "decisions", G.By_attributed_decisions ])
            (g "family_rank")
      ; busiest_day =
          optional
            (choice "gates.busiest_day" [ "decisions", G.By_decision_count ])
            (g "busiest_day")
      ; removal = optional (choice "gates.removal" removal_table) (g "removal")
      ; survival = optional (choice "gates.survival" survival_table) (g "survival")
      }
    in
    let graph =
      let g = fields "graph" [ "min_shared"; "shrink"; "lag_slack" ] (get "graph") in
      { X.min_shared = whole "graph.min_shared" (g "min_shared")
      ; shrink = whole "graph.shrink" (g "shrink")
      ; lag_slack = whole "graph.lag_slack" (g "lag_slack")
      }
    in
    if graph.min_shared < 1 || graph.shrink < 0 || graph.lag_slack < 0
    then bad "graph: a parameter is out of range";
    let near_identical =
      optional
        (fun v ->
           let g =
             fields "near_identical" [ "measure"; "num"; "den"; "min_positions" ] v
           in
           { Rel.measure = choice "near_identical.measure" measure_table (g "measure")
           ; num = whole "near_identical.num" (g "num")
           ; den = whole "near_identical.den" (g "den")
           ; min_positions = whole "near_identical.min_positions" (g "min_positions")
           })
        (get "near_identical")
    in
    { windows
    ; history_quarters
    ; convention =
        of_result
          "convention"
          (R.convention_of_codes (code_list "convention" (get "convention")))
    ; issuers =
        (match get "issuers" with
         | `String "cusip" -> V.Security
         | `String "cusip6" -> V.Cusip6
         | `Assoc [ ("dated", `String f) ] ->
           let f = if Filename.is_relative f then Filename.concat dir f else f in
           V.Dated
             (In_channel.with_open_bin f (fun ic -> V.load_dated (T.source_of_channel ic)))
         | _ -> bad "issuers: cusip, cusip6 or {\"dated\": FILE}")
    ; family_policy =
        of_result
          "family_policy"
          (Rel.policy_of_codes (code_list "family_policy" (get "family_policy")))
    ; near_identical
    ; ambiguous_families =
        choice "ambiguous_families" ambiguous_table (get "ambiguous_families")
    ; graph
    ; votes = choice "votes" votes_table (get "votes")
    ; when_silent = choice "when_silent" silent_table (get "when_silent")
    ; identity = choice "identity" identity_table (get "identity")
    ; timing = choice "timing" timing_table (get "timing")
    ; gates
    ; n_eff =
        optional
          (choice "n_eff" (List.map (fun n -> n, n) n_eff_candidates))
          (get "n_eff")
    }
  with
  | s when s.convention.clock = P.Filing_day <> (s.timing = P.Filing_day_only) ->
    Error "timing filing_day_only goes with clock filing_day, and no other pair does"
  | s -> Ok s
  | exception (Bad m | D.Refused m | Sys_error m) -> Error m
;;

let codes_json l = `Assoc (List.map (fun (k, v) -> k, `String v) l)

let opt_code table = function
  | None -> `Null
  | Some v -> `String (code table v)
;;

let settings_to_json s =
  `Assoc
    [ "schema", `String schema
    ; ( "windows"
      , `List
          (List.map
             (fun w -> `Assoc [ "label", `String w.label; "period", `String w.period ])
             s.windows) )
    ; "history_quarters", `Int s.history_quarters
    ; "convention", codes_json (R.codes s.convention)
    ; ( "issuers"
      , match s.issuers with
        | V.Security -> `String "cusip"
        | V.Cusip6 -> `String "cusip6"
        | V.Dated l ->
          (* the entries themselves, so a changed file is a changed setting *)
          `Assoc
            [ ( "dated_sha256"
              , `String
                  (sha256
                     (String.concat
                        "\n"
                        (List.sort
                           compare
                           (List.map
                              (fun (d : R.dated_issuer) ->
                                 Printf.sprintf
                                   "%s\t%s\t%d"
                                   d.d_cusip
                                   d.d_issuer
                                   d.d_known_at)
                              l)))) )
            ] )
    ; "family_policy", codes_json (Rel.policy_codes s.family_policy)
    ; ( "near_identical"
      , match s.near_identical with
        | None -> `Null
        | Some n ->
          `Assoc
            [ "measure", `String (code measure_table n.measure)
            ; "num", `Int n.num
            ; "den", `Int n.den
            ; "min_positions", `Int n.min_positions
            ] )
    ; "ambiguous_families", `String (code ambiguous_table s.ambiguous_families)
    ; ( "graph"
      , `Assoc
          [ "min_shared", `Int s.graph.min_shared
          ; "shrink", `Int s.graph.shrink
          ; "lag_slack", `Int s.graph.lag_slack
          ] )
    ; "votes", `String (code votes_table s.votes)
    ; "when_silent", `String (code silent_table s.when_silent)
    ; "identity", `String (code identity_table s.identity)
    ; "timing", `String (code timing_table s.timing)
    ; ( "gates"
      , `Assoc
          [ "decision_count", opt_code count_table s.gates.decision_count
          ; "tie_credit", opt_code tie_table s.gates.tie_credit
          ; ( "family_rank"
            , match s.gates.family_rank with
              | None -> `Null
              | Some _ -> `String "decisions" )
          ; ( "busiest_day"
            , match s.gates.busiest_day with
              | None -> `Null
              | Some _ -> `String "decisions" )
          ; "removal", opt_code removal_table s.gates.removal
          ; "survival", opt_code survival_table s.gates.survival
          ] )
    ; ( "n_eff"
      , match s.n_eff with
        | None -> `Null
        | Some n -> `String n )
    ]
;;

(* --- Calendar ------------------------------------------------------------------------------------------ *)

let previous_quarter p =
  match Scanf.sscanf_opt p "%4d-%2d-%2d%!" (fun y m d -> y, m, d) with
  | Some (y, 3, 31) -> Printf.sprintf "%04d-12-31" (y - 1)
  | Some (y, 6, 30) -> Printf.sprintf "%04d-03-31" y
  | Some (y, 9, 30) -> Printf.sprintf "%04d-06-30" y
  | Some (y, 12, 31) -> Printf.sprintf "%04d-09-30" y
  | _ -> raise (D.Refused (p ^ " is not a quarter end"))
;;

let rec back p n = if n = 0 then p else back (previous_quarter p) (n - 1)

let periods s =
  List.concat_map
    (fun w -> List.init (s.history_quarters + 2) (fun k -> back w.period k))
    s.windows
  |> List.sort_uniq compare
;;

let label_time date =
  match F.parse_utc (date ^ "T00:00:00Z") with
  | Some t -> t
  | None -> invalid_arg ("Thirteenf_harness: date " ^ date)
;;

let day_number date = label_time date / 86400

(* Midnight Eastern of the day after a period end: the first instant of its decision window. *)
let window_start period =
  match T.utc_of_eastern period 0 0 0 with
  | Ok t -> P.eastern_days_after 0 t + 1
  | Error m -> invalid_arg ("Thirteenf_harness: " ^ m)
;;

(* --- Arms ---------------------------------------------------------------------------------------------- *)

let baseline_arm = "raw_breadth"
let structural_arm = "graph"

(* Graph arms: name, which frozen graph, which variant. *)
let graph_arms =
  [ structural_arm, `Families, X.full
  ; "graph_no_reporting_order", `Families, { X.full with reporting_order = false }
  ; "graph_uniform_weights", `Families, { X.full with weights = X.Uniform }
  ; "graph_permuted_weights", `Families, { X.full with weights = X.Permuted 1 }
  ; "graph_filers_not_families", `Filers, X.full
  ; "graph_without_copy_groups", `Without_copies, X.full
  ]
;;

let arms =
  (baseline_arm :: "adjusted_breadth" :: List.map fst X.controls)
  @ List.map (fun (n, _, _) -> n) graph_arms
;;

(* --- Stage one ----------------------------------------------------------------------------------------- *)

type decision =
  { d_issuer : string
  ; d_at : int
  ; d_side : P.side
  ; d_filing_day : string
  ; d_timing : P.timing
  ; d_families : string list
  ; d_predictions : (string * P.prediction) list
  ; d_score : int
  ; d_candidates : int
  ; d_informed : int
  }

type frozen_window =
  { f_label : string
  ; f_period : string
  ; f_freeze_at : int
  ; f_graphs : (string * string) list
  ; f_graph_size : X.size
  ; f_quarters_learned : (string * int) list
  ; f_past_reports_late : int
  ; f_ambiguous_filers : int
  ; f_decisions : decision list
  }

type frozen =
  { f_settings : settings
  ; f_inputs : (string * string) list
  ; f_windows : frozen_window list
  }

(* The family graph as a lookup. An ambiguous family has no label; its partial one is used only when asked. *)
let lookup s g : P.families =
  let f = F.label_lookup g in
  fun ~known_at cik ->
    match f ~known_at cik with
    | F.Label l -> P.Family l
    | F.Unlabeled (F.Ambiguous { partial; _ }) when s.ambiguous_families = Use_partial ->
      P.Family partial.label
    | F.Unlabeled _ -> P.Unlabeled
;;

(* One window's decisions with everything needed to predict or to score them. *)
type built =
  { step : R.step
  ; families : P.families
  ; prepared : V.prepared
  ; frozen : frozen_window
  }

let known_before at filings =
  List.filter_map
    (fun (cik, l) ->
       match List.filter (fun ((x : T.submission), _) -> x.availability.hi < at) l with
       | [] -> None
       | l -> Some (cik, l))
    filings
;;

let first_original (l : D.filing list) =
  List.filter
    (fun ((s : T.submission), _) -> s.amendment = T.Original && s.report_type <> T.Notice)
    l
  |> List.sort (fun ((a : T.submission), _) ((b : T.submission), _) ->
    compare (a.filing_date, a.accession) (b.filing_date, b.accession))
  |> function
  | [] -> None
  | x :: _ -> Some x
;;

let build_window (data : D.t) s facts (w : window) =
  let c = s.convention in
  let freeze_at = window_start w.period in
  let prior = previous_quarter w.period in
  let last_reports =
    List.filter_map
      (fun (cik, l) -> Option.map (fun r -> cik, r) (first_original l))
      (known_before freeze_at (D.filings data prior))
  in
  let copies =
    match s.near_identical with
    | None -> []
    | Some rule ->
      Rel.near_identical_facts
        rule
        (List.map
           (fun (_, (sub, rows)) ->
              { Rel.p_sub = sub
              ; holdings =
                  List.filter_map
                    (fun (h : T.holding) ->
                       if h.principal || h.put_call <> T.No_option
                       then None
                       else Some (h.cusip, h.shares))
                    rows
              })
           last_reports)
  in
  let g = F.build (facts @ copies) in
  let own : P.families = fun ~known_at:_ cik -> P.Family cik in
  let families, without_copies, changes =
    match c.families with
    | R.Cik_is_family -> own, own, []
    | R.Supplied_families ->
      ( lookup s g
      , (if copies = [] then lookup s g else lookup s (F.build facts))
      , F.label_change_instants g )
  in
  let prepare period =
    V.prepare
      data
      ~period
      ~prior:(previous_quarter period)
      ~issuers:s.issuers
      ~families:None
  in
  let prepared =
    let p = prepare w.period in
    { p with
      input = { p.input with family_at = Some families; family_changes = Some changes }
    }
  in
  let step = R.run ?dated_issuers:prepared.dated prepared.input c in
  let pick (x : R.position_change) =
    match s.votes with
    | `Adjusted -> x.p_adjusted
    | `Raw -> x.p_raw
  in
  (* Past quarters, from what was certainly known before the window. *)
  let late = ref 0 in
  let quarters =
    List.init s.history_quarters (fun k ->
      let period = back w.period (k + 1) in
      let p = prepare period in
      let issuer = R.issuer_of ?dated_issuers:p.dated p.input in
      let managers =
        List.filter_map
          (fun (m : R.manager) ->
             let known l =
               List.filter
                 (fun ((x : T.submission), _) -> x.availability.hi < freeze_at)
                 l
             in
             let current = known m.current in
             if first_original m.current <> None && first_original current = None
             then incr late;
             if current = [] then None else Some { m with current; prior = known m.prior })
          p.input.managers
      in
      { X.period
      ; reports =
          List.filter_map
            (fun (m : R.screened_manager) ->
               match m.result with
               | Error _ -> None
               | Ok (report, changes) ->
                 Some
                   { X.filer = m.s_cik
                   ; report
                   ; votes =
                       List.filter_map
                         (fun (x : R.position_change) ->
                            Option.map (fun i -> i, pick x) (issuer x.p_cusip report))
                         changes
                   })
            (R.screen_managers c managers)
      })
  in
  let prior_issuer =
    let p = prepare prior in
    R.issuer_of ?dated_issuers:p.dated p.input
  in
  let holdings =
    List.map
      (fun (cik, (sub, rows)) ->
         cik, List.filter_map (fun cusip -> prior_issuer cusip sub) (R.held_cusips c rows))
      last_reports
  in
  let node_by (f : P.families) cik =
    match f ~known_at:freeze_at cik with
    | P.Family l -> Some l
    | P.Unlabeled | P.Conflicting -> None
  in
  let learn node_of = X.learn s.graph ~freeze_at ~node_of ~quarters ~holdings in
  let main = learn (node_by families) in
  let graphs =
    [ `Families, "families", main
    ; `Filers, "filers", learn Option.some
    ; ( `Without_copies
      , "without_copies"
      , if copies = [] then main else learn (node_by without_copies) )
    ]
  in
  let graph k =
    let _, _, g = List.find (fun (k', _, _) -> k' = k) graphs in
    g
  in
  (* Current disclosures by issuer, and when each filer's report was first certainly known: one that only may have
     been filed by a decision is later knowledge there. *)
  let time (x : T.submission) =
    match c.clock with
    | P.Known_at -> x.availability.lo, x.availability.hi
    | P.Filing_day ->
      let t = label_time x.filing_date in
      t, t
  in
  let issuer = R.issuer_of ?dated_issuers:prepared.dated prepared.input in
  let by_issuer = Hashtbl.create 4096 in
  List.iter
    (fun (m : R.screened_manager) ->
       match m.result with
       | Error _ -> ()
       | Ok (sub, changes) ->
         List.iter
           (fun (x : R.position_change) ->
              let dir = pick x in
              if not (dir = P.Unchanged && c.below_threshold = R.Omitted)
              then (
                match issuer x.p_cusip sub with
                | None -> ()
                | Some i ->
                  Hashtbl.replace
                    by_issuer
                    i
                    ((m.s_cik, dir, snd (time sub))
                     :: Option.value (Hashtbl.find_opt by_issuer i) ~default:[])))
           changes)
    (R.screen_managers c prepared.input.managers);
  let first_report = Hashtbl.create 4096 in
  List.iter
    (fun (cik, l) ->
       List.iter
         (fun ((x : T.submission), _) ->
            if x.report_type <> T.Notice
            then (
              let hi = snd (time x) in
              match Hashtbl.find_opt first_report cik with
              | Some t when t <= hi -> ()
              | _ -> Hashtbl.replace first_report cik hi))
         l)
    prepared.current_filings;
  let arm name = List.assoc name step.arms in
  let index preds = List.fold_left (fun m (i, p) -> SM.add i p m) SM.empty preds in
  let raw = index (arm baseline_arm)
  and adjusted = index (arm "adjusted_breadth") in
  let pe = day_number w.period in
  let decide (e : P.event) =
    let view =
      { X.issuer = e.issuer
      ; lag_day = day_number e.filing_day - pe
      ; known =
          List.filter_map
            (fun (f, d, hi) -> if hi <= e.decided_at then Some (f, d) else None)
            (Option.value (Hashtbl.find_opt by_issuer e.issuer) ~default:[])
      ; reported =
          (fun f ->
            match Hashtbl.find_opt first_report f with
            | Some hi -> hi <= e.decided_at
            | None -> false)
      }
    in
    let base = SM.find e.issuer raw in
    let answers = List.map (fun (n, k, v) -> n, X.predict (graph k) v view) graph_arms in
    let voice (a : X.answer) =
      if a.prediction = P.Abstain && s.when_silent = Follow_raw
      then base
      else a.prediction
    in
    let main = List.assoc structural_arm answers in
    { d_issuer = e.issuer
    ; d_at = e.decided_at
    ; d_side = e.side
    ; d_filing_day = e.filing_day
    ; d_timing = e.timing
    ; d_families = List.map (fun (f : P.family_vote) -> f.f_label) e.families
    ; d_predictions =
        ((baseline_arm, base)
         :: ("adjusted_breadth", SM.find e.issuer adjusted)
         :: List.map (fun (n, k) -> n, X.control (graph `Families) k view) X.controls)
        @ List.map (fun (n, a) -> n, voice a) answers
    ; d_score = main.score
    ; d_candidates = main.candidates
    ; d_informed = main.informed
    }
  in
  let frozen =
    { f_label = w.label
    ; f_period = w.period
    ; f_freeze_at = freeze_at
    ; f_graphs = List.map (fun (_, n, g) -> n, X.digest g) graphs
    ; f_graph_size = X.size main
    ; f_quarters_learned =
        List.map (fun (q : X.quarter) -> q.period, List.length q.reports) quarters
    ; f_past_reports_late = !late
    ; f_ambiguous_filers =
        List.length
          (List.filter
             (fun (cik, _) -> node_by families cik = None)
             prepared.current_filings)
    ; f_decisions = List.map decide step.events
    }
  in
  { step; families; prepared; frozen }
;;

let build_all (data : D.t) s =
  if s.convention.families = R.Cik_is_family && s.near_identical <> None
  then
    raise
      (D.Refused
         "near_identical groups need families = supplied_families in the convention");
  let facts, _ =
    Rel.facts s.family_policy data.submissions data.other_managers ~shared:data.shared
  in
  List.map (build_window data s facts) s.windows
;;

let freeze data s =
  { f_settings = s
  ; f_inputs = data.D.digests
  ; f_windows = List.map (fun b -> b.frozen) (build_all data s)
  }
;;

let prediction_code = function
  | P.Predict_up -> "up"
  | P.Predict_down -> "down"
  | P.Abstain -> "abstain"
;;

let decision_json d =
  `Assoc
    [ "issuer", `String d.d_issuer
    ; "decided_at", `Int d.d_at
    ; "side", `String (if d.d_side = P.Up then "up" else "down")
    ; "filing_day", `String d.d_filing_day
    ; "timing", `String (code timing_table d.d_timing)
    ; "families", `List (List.map (fun f -> `String f) d.d_families)
    ; ( "predictions"
      , `Assoc (List.map (fun (a, p) -> a, `String (prediction_code p)) d.d_predictions) )
    ; "score", `Int d.d_score
    ; "candidates", `Int d.d_candidates
    ; "informed", `Int d.d_informed
    ]
;;

let frozen_to_json f =
  `Assoc
    [ "schema", `String "thirteenf_frozen/1"
    ; "settings", settings_to_json f.f_settings
    ; "inputs", codes_json f.f_inputs
    ; ( "windows"
      , `List
          (List.map
             (fun w ->
                `Assoc
                  [ "label", `String w.f_label
                  ; "period", `String w.f_period
                  ; "frozen_at", `String (T.iso_of_utc w.f_freeze_at)
                  ; "graphs", codes_json w.f_graphs
                  ; ( "graph_size"
                    , `Assoc
                        [ "nodes", `Int w.f_graph_size.nodes
                        ; "with_history", `Int w.f_graph_size.with_history
                        ; "past_votes", `Int w.f_graph_size.past_votes
                        ] )
                  ; ( "reports_learned"
                    , `Assoc (List.map (fun (p, n) -> p, `Int n) w.f_quarters_learned) )
                  ; "past_reports_late", `Int w.f_past_reports_late
                  ; "ambiguous_filers", `Int w.f_ambiguous_filers
                  ; "decisions", `List (List.map decision_json w.f_decisions)
                  ])
             f.f_windows) )
    ]
;;

let frozen_text f = Yojson.Safe.to_string (frozen_to_json f)
let frozen_digest f = sha256 (frozen_text f)

(* --- Stage two ----------------------------------------------------------------------------------------- *)

exception Frozen_differs of string

type arm_score =
  { arm : string
  ; correct : int
  ; wrong : int
  ; abstain : int
  ; only_arm : int
  ; only_baseline : int
  ; gain_no_credit : string option
  ; gain_half_credit : string option
  ; gain_both_answer : string option
  }

type n_eff_candidate =
  { n_name : string
  ; n_formula : string
  ; n_value : float option
  }

type leverage =
  { l_gate : G.gate_id
  ; l_field : string
  ; l_changes : int
  ; l_of : int
  }

type grid =
  { g_statuses : (G.gate_id * (G.status * int) list) list
  ; g_leverage : leverage list
  }

type scored_window =
  { s_label : string
  ; s_events : int
  ; s_decided : int
  ; s_zero : int
  ; s_uncertain : int
  ; s_other_strata : int
  ; s_arms : arm_score list
  ; s_best_control : string option
  ; s_n_eff : n_eff_candidate list
  ; s_identity : (I.attributed, I.problem) result
  ; s_rankings : I.ranking list
  ; s_instability : I.instability
  ; s_filings_day : string option
  ; s_grid : grid
  }

type report =
  { r_frozen_digest : string
  ; r_windows : scored_window list
  ; r_gates : G.report
  }

(* Hundredths of a point, half away from zero, from integers. *)
let points num den =
  if den = 0
  then None
  else (
    let a = abs num * 10000 in
    let r = (a / den) + if 2 * (a mod den) >= den then 1 else 0 in
    Some
      (Printf.sprintf
         "%s%d.%02d"
         (if num < 0 && r > 0 then "-" else "")
         (r / 100)
         (r mod 100)))
;;

let right outcome p =
  match outcome, p with
  | P.Positive, P.Predict_up | P.Negative, P.Predict_down -> true
  | _ -> false
;;

let decided (e : P.event) = e.outcome = P.Positive || e.outcome = P.Negative

let score_arm (events : P.event list) raw (name, preds) =
  let d = List.filter decided events in
  let n = List.length d in
  let count f = List.length (List.filter f d) in
  let ok preds (e : P.event) = right e.outcome (SM.find e.issuer preds) in
  let silent preds (e : P.event) = SM.find e.issuer preds = P.Abstain in
  let correct = count (ok preds)
  and abstain = count (silent preds) in
  let raw_correct = count (ok raw)
  and raw_abstain = count (silent raw) in
  let both = List.filter (fun e -> not (silent preds e || silent raw e)) d in
  let in_both p = List.length (List.filter (ok p) both) in
  { arm = name
  ; correct
  ; wrong = n - correct - abstain
  ; abstain
  ; only_arm = count (fun e -> ok preds e && not (ok raw e))
  ; only_baseline = count (fun e -> ok raw e && not (ok preds e))
  ; gain_no_credit = points (correct - raw_correct) n
  ; gain_half_credit =
      points ((2 * correct) + abstain - (2 * raw_correct) - raw_abstain) (2 * n)
  ; gain_both_answer = points (in_both preds - in_both raw) (List.length both)
  }
;;

(* --- Effective sample ---------------------------------------------------------------------------------- *)

(* [sharing keys]: for each event, the events (itself included) that share any of its keys. *)
let sharing keys =
  let n = Array.length keys in
  let index = Hashtbl.create 1024 in
  Array.iteri
    (fun i ks ->
       List.iter
         (fun k ->
            Hashtbl.replace
              index
              k
              (i :: Option.value (Hashtbl.find_opt index k) ~default:[]))
         ks)
    keys;
  let stamp = Array.make n (-1) in
  fun i f ->
    stamp.(i) <- i;
    f i;
    List.iter
      (fun k ->
         List.iter
           (fun j ->
              if stamp.(j) <> i
              then (
                stamp.(j) <- i;
                f j))
           (Hashtbl.find index k))
      keys.(i)
;;

let effective_sample ~clusters x =
  let n = Array.length x in
  if Array.length clusters <> n then invalid_arg "Thirteenf_harness.effective_sample";
  let nf = float_of_int n in
  let mean = if n = 0 then 0. else Array.fold_left ( +. ) 0. x /. nf in
  let r = Array.map (fun v -> v -. mean) x in
  let own = Array.fold_left (fun a v -> a +. (v *. v)) 0. r in
  if n = 0 || own = 0.
  then None
  else (
    let each = sharing clusters in
    let s = ref 0. in
    for i = 0 to n - 1 do
      let t = ref 0. in
      each i (fun j -> t := !t +. r.(j));
      s := !s +. (r.(i) *. !t)
    done;
    Some (if !s <= own then nf else nf *. own /. !s))
;;

let n_eff_of (events : P.event list) raw structural family_ids =
  let d = Array.of_list (List.filter decided events) in
  let n = Array.length d in
  let x =
    Array.map
      (fun (e : P.event) ->
         float_of_int
           (Bool.to_int (right e.outcome (SM.find e.issuer structural))
            - Bool.to_int (right e.outcome (SM.find e.issuer raw))))
      d
  in
  let nf = float_of_int n in
  let clustered clusters = effective_sample ~clusters x in
  let days = Array.map (fun (e : P.event) -> [ "d" ^ e.filing_day ]) d in
  let fams =
    Array.map
      (fun (e : P.event) ->
         List.map (( ^ ) "f") (Option.value (SM.find_opt e.issuer family_ids) ~default:[]))
      d
  in
  let mean_others key =
    let t = Hashtbl.create 64 in
    Array.iter
      (fun e ->
         let k = key e in
         Hashtbl.replace t k (1 + Option.value (Hashtbl.find_opt t k) ~default:0))
      d;
    let total = Hashtbl.fold (fun _ c a -> a + (c * (c - 1))) t 0 in
    float_of_int total /. nf
  in
  let made =
    "N / max(1, sum over pairs in one cluster of e_i e_j / sum of e_i^2), e the demeaned \
     paired difference; clusters: "
  in
  [ { n_name = "independent"
    ; n_formula = "N decided outcomes, no dependence"
    ; n_value = (if n = 0 then None else Some nf)
    }
  ; { n_name = "day_clusters"
    ; n_formula = made ^ "one filing day"
    ; n_value = clustered days
    }
  ; { n_name = "family_clusters"
    ; n_formula = made ^ "any voting family in common"
    ; n_value = clustered fams
    }
  ; { n_name = "day_or_family_clusters"
    ; n_formula = made ^ "one filing day or any voting family in common"
    ; n_value = clustered (Array.map2 ( @ ) days fams)
    }
  ; { n_name = "run3_formula_partial"
    ; n_formula =
        "N / (1 + 0.01 k_day + 0.003 k_week), Run 3's assumed correlations (line 57) \
         without its sector and source-batch terms, which need a sector map and a \
         definition: an upper bound"
    ; n_value =
        (if n = 0
         then None
         else (
           let kd = mean_others (fun (e : P.event) -> e.filing_day)
           and kw =
             (* 1970-01-05 was a Monday *)
             mean_others (fun (e : P.event) ->
               string_of_int ((day_number e.filing_day - 4) / 7))
           in
           Some (nf /. (1. +. (0.01 *. kd) +. (0.003 *. kw)))))
    }
  ]
;;

(* --- Sensitivity --------------------------------------------------------------------------------------- *)

let statuses = [ G.Pass; G.Fail; G.Hold; G.Invalid ]

let tally_statuses l =
  List.map (fun s -> s, List.length (List.filter (( = ) s) l)) statuses
;;

(* Every pair of settings that differ in one field only: how often the status differs. *)
let leverage gate fields cells =
  let table = Hashtbl.create 128 in
  List.iter (fun (k, s) -> Hashtbl.replace table k s) cells;
  List.mapi
    (fun i field ->
       let changes = ref 0
       and total = ref 0 in
       List.iter
         (fun (k, s) ->
            List.iter
              (fun (k', s') ->
                 if
                   List.nth k i < List.nth k' i
                   && List.for_all2
                        (fun j (a, b) -> j = i || a = b)
                        (List.init (List.length k) Fun.id)
                        (List.combine k k')
                 then (
                   incr total;
                   if s <> s' then incr changes))
              cells)
         cells;
       { l_gate = gate; l_field = field; l_changes = !changes; l_of = !total })
    fields
  |> List.filter (fun l -> l.l_of > 0)
;;

let sensitivity (w : G.window) rankings filings_day (n_eff : n_eff_candidate list) =
  let status gate conventions =
    let r = G.evaluate conventions ~n_eff:None [ w ] in
    (List.find (fun (g : G.gate) -> g.gate = gate) r.gates).status
  in
  let base = G.unresolved in
  let each table f = List.mapi (fun i (_, v) -> [ i ], f v) table in
  let decisions =
    each count_table (fun v -> status G.Decisions { base with decision_count = Some v })
  in
  let improvement =
    each tie_table (fun v -> status G.Improvement { base with tie_credit = Some v })
  in
  let ranks =
    G.By_attributed_decisions
    :: List.filter_map
         (fun (r : I.ranking) ->
            if r.measure = I.Decisions || r.tied_at_cutoff
            then None
            else Some (G.Ranked (List.map fst r.order)))
         rankings
  in
  let days =
    G.By_decision_count
    ::
    (match filings_day with
     | Some d
       when List.exists
              (fun (e : P.event) -> e.timing = w.timing && e.filing_day = d)
              w.events -> [ G.Named_day d ]
     | _ -> [])
  in
  let concentration =
    List.concat
      (List.mapi
         (fun i (_, tie) ->
            List.concat
              (List.mapi
                 (fun j rank ->
                    List.concat
                      (List.mapi
                         (fun k day ->
                            List.concat
                              (List.mapi
                                 (fun l (_, removal) ->
                                    List.mapi
                                      (fun m (_, survival) ->
                                         ( [ i; j; k; l; m ]
                                         , status
                                             G.Concentration
                                             { base with
                                               tie_credit = Some tie
                                             ; family_rank = Some rank
                                             ; busiest_day = Some day
                                             ; removal = Some removal
                                             ; survival = Some survival
                                             } ))
                                      survival_table)
                                 removal_table))
                         days))
                 ranks))
         tie_table)
  in
  let planning =
    List.mapi
      (fun i c ->
         ( [ i ]
         , match c.n_value with
           | None -> G.Hold
           | Some v -> if v >= float_of_int G.floor_planning_n_eff then G.Pass else G.Fail
         ))
      n_eff
  in
  let all =
    [ G.Decisions, [ "decision_count" ], decisions
    ; G.Improvement, [ "tie_credit" ], improvement
    ; ( G.Concentration
      , [ "tie_credit"; "family_rank"; "busiest_day"; "removal"; "survival" ]
      , concentration )
    ; G.Planning_n_eff, [ "n_eff" ], planning
    ]
  in
  { g_statuses =
      List.map (fun (g, _, cells) -> g, tally_statuses (List.map snd cells)) all
  ; g_leverage = List.concat_map (fun (g, f, cells) -> leverage g f cells) all
  }
;;

(* --- Score --------------------------------------------------------------------------------------------- *)

let busiest_filing_date (p : V.prepared) =
  let t = Hashtbl.create 64 in
  List.iter
    (fun (_, l) ->
       match first_original l with
       | None -> ()
       | Some ((s : T.submission), _) ->
         Hashtbl.replace
           t
           s.filing_date
           (1 + Option.value (Hashtbl.find_opt t s.filing_date) ~default:0))
    p.current_filings;
  match Hashtbl.fold (fun d n l -> (-n, d) :: l) t [] |> List.sort compare with
  | (a, _) :: (b, _) :: _ when a = b -> None
  | (_, d) :: _ -> Some d
  | [] -> None
;;

let threshold = 2

let score_window s (b : built) =
  let events = b.step.events in
  let stratum = List.filter (fun (e : P.event) -> e.timing = s.timing) events in
  let preds name =
    List.fold_left
      (fun m d -> SM.add d.d_issuer (List.assoc name d.d_predictions) m)
      SM.empty
      b.frozen.f_decisions
  in
  let raw = preds baseline_arm in
  let scores = List.map (fun a -> score_arm stratum raw (a, preds a)) arms in
  let basis =
    match s.identity with
    | Labels -> I.Label_at_decision
    | At_window_start -> I.Snapshot b.frozen.f_freeze_at
    | At_window_end -> I.Snapshot (P.eastern_days_after 42 (b.frozen.f_freeze_at - 1))
    | Lineage -> I.Lineage
  in
  let identity = I.attribute basis ~families:b.families stratum in
  let attribution =
    match identity with
    | Ok a -> Some a.attribution
    | Error (I.Unstable_labels _) -> None (* the gate holds on family_identity *)
    | Error (I.No_family_at_snapshot _) -> Some [] (* and here it is invalid, by name *)
  in
  let family_ids =
    match identity with
    | Ok a ->
      List.fold_left
        (fun m (x : G.attribution) -> SM.add x.a_issuer x.families m)
        SM.empty
        a.attribution
    | Error _ ->
      List.fold_left
        (fun m (e : P.event) ->
           SM.add e.issuer (List.map (fun (f : P.family_vote) -> f.f_label) e.families) m)
        SM.empty
        stratum
  in
  let rankings =
    match identity with
    | Ok a -> I.rankings ~threshold a stratum
    | Error _ -> []
  in
  let window =
    { G.label = b.frozen.f_label
    ; timing = s.timing
    ; events
    ; baseline = baseline_arm, SM.bindings raw
    ; structural = structural_arm, SM.bindings (preds structural_arm)
    ; attribution
    }
  in
  let n_eff = n_eff_of stratum raw (preds structural_arm) family_ids in
  let filings_day = busiest_filing_date b.prepared in
  let count o = List.length (List.filter (fun (e : P.event) -> e.outcome = o) stratum) in
  let naive = baseline_arm :: "adjusted_breadth" :: List.map fst X.controls in
  let scored =
    { s_label = b.frozen.f_label
    ; s_events = List.length stratum
    ; s_decided = List.length (List.filter decided stratum)
    ; s_zero = count P.Zero
    ; s_uncertain = count P.Uncertain
    ; s_other_strata = List.length events - List.length stratum
    ; s_arms = scores
    ; s_best_control =
        List.fold_left
          (fun best (a : arm_score) ->
             if not (List.mem a.arm naive)
             then best
             else (
               match best with
               | Some (b : arm_score) when b.correct >= a.correct -> best
               | _ -> Some a))
          None
          scores
        |> Option.map (fun (a : arm_score) -> a.arm)
    ; s_n_eff = n_eff
    ; s_identity = identity
    ; s_rankings = rankings
    ; s_instability = I.instability stratum
    ; s_filings_day = filings_day
    ; s_grid = sensitivity window rankings filings_day n_eff
    }
  in
  scored, window
;;

let first_difference frozen now =
  let open Yojson.Safe.Util in
  let differs k = member k frozen <> member k now in
  if differs "settings"
  then "the settings"
  else if differs "inputs"
  then "the input files"
  else (
    match
      List.find_opt
        (fun (a, b) -> a <> b)
        (List.combine
           (to_list (member "windows" frozen))
           (to_list (member "windows" now)))
    with
    | None -> "the file's form"
    | Some (a, b) ->
      let where = "window " ^ to_string (member "label" b) in
      if member "graphs" a <> member "graphs" b
      then where ^ ": a frozen graph"
      else where ^ ": its decisions or predictions")
;;

let score data s ~frozen_text:given =
  let given_json =
    try Yojson.Safe.from_string given with
    | Yojson.Json_error m -> raise (Frozen_differs ("the frozen file is not JSON: " ^ m))
  in
  let built = build_all data s in
  let now =
    { f_settings = s
    ; f_inputs = data.D.digests
    ; f_windows = List.map (fun b -> b.frozen) built
    }
  in
  if Yojson.Safe.to_string given_json <> frozen_text now
  then
    raise
      (Frozen_differs
         (match first_difference given_json (frozen_to_json now) with
          | m -> m ^ " no longer match what was frozen"
          | exception (Yojson.Safe.Util.Type_error _ | Invalid_argument _) ->
            "the frozen file has another shape"));
  let scored = List.map (score_window s) built in
  let n_eff =
    match s.n_eff with
    | None -> None
    | Some name ->
      let values =
        List.map
          (fun (w, _) ->
             let c = List.find (fun c -> c.n_name = name) w.s_n_eff in
             w.s_label, c)
          scored
      in
      if List.exists (fun (_, c) -> c.n_value = None) values
      then None
      else
        Some
          { G.formula = (snd (List.hd values)).n_formula
          ; value = G.Per_window (List.map (fun (l, c) -> l, Option.get c.n_value) values)
          }
  in
  { r_frozen_digest = frozen_digest now
  ; r_windows = List.map fst scored
  ; r_gates = G.evaluate s.gates ~n_eff (List.map snd scored)
  }
;;

(* --- Output -------------------------------------------------------------------------------------------- *)

let opt_string = function
  | None -> `Null
  | Some s -> `String s
;;

let report_to_json r =
  `Assoc
    [ "schema", `String "thirteenf_score/1"
    ; "frozen_sha256", `String r.r_frozen_digest
    ; ( "statement"
      , `String
          "Disclosure directions only. Gate outcomes on synthetic or 2025 development \
           input are machinery checks, not evidence about the hypothesis." )
    ; "gates", G.report_to_json r.r_gates
    ; ( "windows"
      , `List
          (List.map
             (fun w ->
                `Assoc
                  [ "label", `String w.s_label
                  ; "events", `Int w.s_events
                  ; "decided", `Int w.s_decided
                  ; "zero", `Int w.s_zero
                  ; "uncertain", `Int w.s_uncertain
                  ; "events_in_other_strata", `Int w.s_other_strata
                  ; "best_naive_arm", opt_string w.s_best_control
                  ; ( "arms"
                    , `List
                        (List.map
                           (fun a ->
                              `Assoc
                                [ "arm", `String a.arm
                                ; "correct", `Int a.correct
                                ; "wrong", `Int a.wrong
                                ; "abstain", `Int a.abstain
                                ; "only_this_arm_right", `Int a.only_arm
                                ; "only_baseline_right", `Int a.only_baseline
                                ; "gain_points_no_credit", opt_string a.gain_no_credit
                                ; "gain_points_half_credit", opt_string a.gain_half_credit
                                ; "gain_points_both_answer", opt_string a.gain_both_answer
                                ])
                           w.s_arms) )
                  ; ( "n_eff_candidates"
                    , `List
                        (List.map
                           (fun c ->
                              `Assoc
                                [ "name", `String c.n_name
                                ; "formula", `String c.n_formula
                                ; ( "value"
                                  , match c.n_value with
                                    | None -> `Null
                                    | Some v -> `String (Printf.sprintf "%.1f" v) )
                                ])
                           w.s_n_eff) )
                  ; ( "family_identity"
                    , match w.s_identity with
                      | Ok a -> I.attributed_to_json a
                      | Error p -> I.problem_to_json p )
                  ; "label_instability", I.instability_to_json w.s_instability
                  ; "largest_families", `List (List.map I.ranking_to_json w.s_rankings)
                  ; "busiest_date_by_filings", opt_string w.s_filings_day
                  ; ( "gates_over_all_open_choices"
                    , `Assoc
                        (List.map
                           (fun (g, l) ->
                              ( G.gate_code g
                              , `Assoc
                                  (List.map (fun (s, n) -> G.status_code s, `Int n) l) ))
                           w.s_grid.g_statuses) )
                  ; ( "status_changes_by_choice"
                    , `List
                        (List.map
                           (fun l ->
                              `Assoc
                                [ "gate", `String (G.gate_code l.l_gate)
                                ; "choice", `String l.l_field
                                ; "changes", `Int l.l_changes
                                ; "of", `Int l.l_of
                                ])
                           w.s_grid.g_leverage) )
                  ])
             r.r_windows) )
    ]
;;

let report_to_markdown r =
  let b = Buffer.create 4096 in
  let pr fmt = Printf.bprintf b fmt in
  let dash = Option.value ~default:"-" in
  pr
    "# 13F predictive harness\n\nFrozen file sha256 `%s`. Disclosure directions only.\n"
    r.r_frozen_digest;
  pr "\n| Gate | Window | Status | Value | Floor | Why |\n|---|---|---|---|---|---|\n";
  List.iter
    (fun (g : G.gate) ->
       pr
         "| %s | %s | %s | %s | %s | %s |\n"
         (G.gate_code g.gate)
         (Option.value g.window ~default:"all")
         (G.status_code g.status)
         (dash g.value)
         g.floor
         (String.concat
            "; "
            (List.map
               (function
                 | G.Unresolved u -> "open: " ^ u
                 | G.Empty_denominator d -> "nothing decided in " ^ d
                 | G.Input i -> i
                 | G.Tie t -> t)
               g.reasons)))
    r.r_gates.gates;
  List.iter
    (fun w ->
       pr
         "\n\
          ## %s\n\n\
          %d decisions: %d decided, %d zero, %d uncertain. Best naive arm: %s.%s\n\n"
         w.s_label
         w.s_events
         w.s_decided
         w.s_zero
         w.s_uncertain
         (dash w.s_best_control)
         (if w.s_other_strata = 0
          then ""
          else
            Printf.sprintf
              " %d further decisions have another timing and are not scored; without \
               receipts an acceptance time is unknown."
              w.s_other_strata);
       pr
         "| Arm | Right | Wrong | Abstain | Gain, ties wrong | Gain, half credit | Gain \
          where both answer |\n\
          |---|---:|---:|---:|---:|---:|---:|\n";
       List.iter
         (fun a ->
            pr
              "| %s | %d | %d | %d | %s | %s | %s |\n"
              a.arm
              a.correct
              a.wrong
              a.abstain
              (dash a.gain_no_credit)
              (dash a.gain_half_credit)
              (dash a.gain_both_answer))
         w.s_arms;
       pr "\n| Effective sample | Value |\n|---|---:|\n";
       List.iter
         (fun c ->
            pr
              "| %s | %s |\n"
              c.n_name
              (match c.n_value with
               | None -> "-"
               | Some v -> Printf.sprintf "%.1f" v))
         w.s_n_eff;
       pr "\n| Gate | Pass | Fail | Hold | Invalid |\n|---|---:|---:|---:|---:|\n";
       List.iter
         (fun (g, l) ->
            pr "| %s" (G.gate_code g);
            List.iter (fun (_, n) -> pr " | %d" n) l;
            pr " |\n")
         w.s_grid.g_statuses;
       pr "\nHow often each open choice changes a gate, all else equal:";
       List.iter
         (fun l ->
            if l.l_changes > 0
            then
              pr " %s on %s %d of %d;" l.l_field (G.gate_code l.l_gate) l.l_changes l.l_of)
         w.s_grid.g_leverage;
       pr "\n")
    r.r_windows;
  Buffer.contents b
;;

(* Registered 13F kill gates (thirteenf_gates.mli). Floors are copied, never tuned; every open definition is a
   caller convention, and a gate needing an unset one holds. *)

module P = Thirteenf_pairs
module SS = Set.Make (String)
module SM = Map.Make (String)

(* --- Registered floors --------------------------------------------------------------------------------- *)

let registration = "audit/context/2026-12-15-astra-run3-nonkalshi.md"

(* line 182: ">=1,150 uniquely mapped, eligible issuer decisions/window" *)
let floor_decisions = 1150

(* line 183: ">=3 percentage-point directional accuracy improvement over baseline in each window" *)
let floor_improvement_pp = 3

(* line 184: "Improvement survives removing the five largest manager families and the busiest filing day" *)
let removed_families = 5

(* line 185: "Planning N_eff >= 450 after residual manager-family and date clustering" *)
let floor_planning_n_eff = 450

(* --- Types --------------------------------------------------------------------------------------------- *)

type decision_count =
  | Count_events
  | Count_scored
  | Count_decided

type tie_credit =
  | No_credit
  | Half_credit

type family_rank =
  | By_attributed_decisions
  | Ranked of string list

type busiest_day =
  | By_decision_count
  | Named_day of string

type removal =
  | Each_separately
  | Jointly
  | Each_and_jointly

type survival =
  | At_registered_margin
  | Positive_improvement

type conventions =
  { decision_count : decision_count option
  ; tie_credit : tie_credit option
  ; family_rank : family_rank option
  ; busiest_day : busiest_day option
  ; removal : removal option
  ; survival : survival option
  }

let unresolved =
  { decision_count = None
  ; tie_credit = None
  ; family_rank = None
  ; busiest_day = None
  ; removal = None
  ; survival = None
  }
;;

type attribution =
  { a_issuer : string
  ; families : string list
  ; day : string
  }

type window =
  { label : string
  ; timing : P.timing
  ; events : P.event list
  ; baseline : string * (string * P.prediction) list
  ; structural : string * (string * P.prediction) list
  ; attribution : attribution list option
  }

type n_eff_value =
  | Per_window of (string * float) list
  | Pooled of float

type n_eff =
  { formula : string
  ; value : n_eff_value
  }

type gate_id =
  | Decisions
  | Improvement
  | Concentration
  | Planning_n_eff

type status =
  | Pass
  | Fail
  | Hold
  | Invalid

type reason =
  | Unresolved of string
  | Empty_denominator of string
  | Input of string
  | Tie of string

type gate =
  { gate : gate_id
  ; window : string option
  ; status : status
  ; value : string option
  ; floor : string
  ; margin : string option
  ; reasons : reason list
  }

type removal_result =
  { removed : string
  ; dropped_events : int
  ; remaining_decided : int
  ; improvement : string option
  }

type diagnostics =
  { d_window : string
  ; events : int
  ; scored : int
  ; decided : int
  ; improvement_no_credit : string option
  ; improvement_half_credit : string option
  ; top_families : string list
  ; families_tied_at_cutoff : bool
  ; busiest : string option
  ; busiest_tied : bool
  ; distinct_days : int
  ; max_events_one_day : int
  ; distinct_families : int
  ; max_events_one_family : int
  ; removals : removal_result list
  }

type report =
  { gates : gate list
  ; summary : status
  ; unresolved_conventions : string list
  ; diagnostics : diagnostics list
  }

let status_code = function
  | Pass -> "pass"
  | Fail -> "fail"
  | Hold -> "hold"
  | Invalid -> "invalid"
;;

let gate_code = function
  | Decisions -> "decisions"
  | Improvement -> "improvement"
  | Concentration -> "concentration"
  | Planning_n_eff -> "planning_n_eff"
;;

let rank = function
  | Pass -> 0
  | Fail -> 1
  | Hold -> 2
  | Invalid -> 3
;;

let strongest = List.fold_left (fun a s -> if rank s > rank a then s else a) Pass

(* --- Exact percentage points --------------------------------------------------------------------------- *)

(* [num / den] percentage points, [den > 0]. *)
type q =
  { num : int
  ; den : int
  }

(* Two decimals, half away from zero, from integers. The sign is the exact value's, so a margin a hair below
   the floor reads "-0.00", never "0.00". *)
let fmt_q { num; den } =
  let a = abs num * 100 in
  let r = (a / den) + if 2 * (a mod den) >= den then 1 else 0 in
  Printf.sprintf "%s%d.%02d" (if num < 0 then "-" else "") (r / 100) (r mod 100)
;;

let minus_floor { num; den } = { num = num - (floor_improvement_pp * den); den }
let at_least_floor { num; den } = num >= floor_improvement_pp * den

(* Structural minus baseline accuracy over the stratum's one denominator; [None] when nothing is decided. *)
let improvement tie (s : P.stratum) =
  let d = s.positive + s.negative in
  if d = 0
  then None
  else (
    let k, n =
      match tie with
      | No_credit -> 1, fun (t : P.tally) -> t.correct
      | Half_credit -> 2, fun (t : P.tally) -> (2 * t.correct) + t.abstain
    in
    Some { num = 100 * (n s.b - n s.a); den = k * d })
;;

let empty_stratum timing : P.stratum =
  let t = { P.correct = 0; wrong = 0; abstain = 0 } in
  let z = { P.z_up = 0; z_down = 0; z_abstain = 0 } in
  { s_timing = timing
  ; events = 0
  ; positive = 0
  ; negative = 0
  ; zero = 0
  ; uncertain = 0
  ; a = t
  ; b = t
  ; a_zero = z
  ; b_zero = z
  ; both_correct = 0
  ; a_only = 0
  ; b_only = 0
  ; neither = 0
  }
;;

let stratum_of (r : P.report) timing =
  match List.find_opt (fun (s : P.stratum) -> s.s_timing = timing) r.strata with
  | Some s -> s
  | None -> empty_stratum timing
;;

(* --- Pairing ------------------------------------------------------------------------------------------- *)

let pair_events events (w : window) =
  let keep = List.fold_left (fun s (e : P.event) -> SS.add e.issuer s) SS.empty events in
  let only (name, ps) = name, List.filter (fun (i, _) -> SS.mem i keep) ps in
  match P.pair events ~a:(only w.baseline) ~b:(only w.structural) with
  | Ok r -> Ok r
  | Error ps -> Error (List.sort_uniq compare (List.map P.problem_to_string ps))
  | exception Invalid_argument m -> Error [ m ]
;;

(* The full window must pair as given (no filtering): a prediction for an unknown issuer is a problem. *)
let pair_window (w : window) =
  match P.pair w.events ~a:w.baseline ~b:w.structural with
  | Ok r -> Ok r
  | Error ps -> Error (List.sort_uniq compare (List.map P.problem_to_string ps))
  | exception Invalid_argument m -> Error [ m ]
;;

(* --- Labels across decisions --------------------------------------------------------------------------- *)

type label_instability =
  { split_labels : (string * string list list) list
  ; moved_ciks : (string * string list) list
  }

let add_to k v m = SM.update k (fun l -> Some (v :: Option.value l ~default:[])) m
let uniq l = List.sort_uniq compare l

(* Groups of member sets that share a member, transitively. *)
let clusters sets =
  List.fold_left
    (fun groups s ->
       let touching, rest =
         List.partition (fun g -> not (SS.is_empty (SS.inter g s))) groups
       in
       List.fold_left SS.union s touching :: rest)
    []
    sets
;;

let label_instability (events : P.event list) =
  let by_label, by_cik =
    List.fold_left
      (fun acc (e : P.event) ->
         List.fold_left
           (fun (l, c) (f : P.family_vote) ->
              ( add_to f.f_label f.f_ciks l
              , List.fold_left (fun c cik -> add_to cik f.f_label c) c f.f_ciks ))
           acc
           e.families)
      (SM.empty, SM.empty)
      events
  in
  { split_labels =
      SM.bindings by_label
      |> List.filter_map (fun (label, sets) ->
        match clusters (List.map SS.of_list (uniq sets)) with
        | [] | [ _ ] -> None
        | gs -> Some (label, List.sort compare (List.map SS.elements gs)))
  ; moved_ciks =
      SM.bindings by_cik
      |> List.filter_map (fun (cik, labels) ->
        match uniq labels with
        | [] | [ _ ] -> None
        | ls -> Some (cik, ls))
  }
;;

(* --- Attribution and concentration --------------------------------------------------------------------- *)

let check_attribution (w : window) stratum_events =
  let issuers =
    List.fold_left (fun s (e : P.event) -> SS.add e.issuer s) SS.empty w.events
  in
  let problems = ref [] in
  let add p = problems := p :: !problems in
  let by_issuer =
    List.fold_left
      (fun m (a : attribution) ->
         if SM.mem a.a_issuer m then add ("attribution repeats issuer " ^ a.a_issuer);
         if not (SS.mem a.a_issuer issuers)
         then add ("attribution names unknown issuer " ^ a.a_issuer);
         if a.families = [] then add ("attribution has no family for " ^ a.a_issuer);
         if List.exists (( = ) "") a.families
         then add ("attribution has an empty family label for " ^ a.a_issuer);
         if List.length (List.sort_uniq compare a.families) <> List.length a.families
         then add ("attribution repeats a family for " ^ a.a_issuer);
         if a.day = "" then add ("attribution has an empty day for " ^ a.a_issuer);
         SM.add a.a_issuer a m)
      SM.empty
      (match w.attribution with
       | Some given -> given
       | None ->
         (* each decision's own families and crossing filing date, as Thirteenf_pairs recorded them *)
         List.map
           (fun (e : P.event) ->
              { a_issuer = e.issuer
              ; families = List.map (fun (f : P.family_vote) -> f.f_label) e.families
              ; day = e.filing_day
              })
           stratum_events)
  in
  List.iter
    (fun (e : P.event) ->
       if not (SM.mem e.issuer by_issuer) then add ("attribution missing for " ^ e.issuer))
    stratum_events;
  match List.sort_uniq compare !problems with
  | [] -> Ok by_issuer
  | ps -> Error ps
;;

(* Labels counted over the stratum's events, most first, ties by label. *)
let ranked_counts labels_of stratum_events =
  let counts =
    List.fold_left
      (fun m e ->
         List.fold_left
           (fun m l -> SM.update l (fun c -> Some (1 + Option.value c ~default:0)) m)
           m
           (labels_of e))
      SM.empty
      stratum_events
  in
  List.sort (fun (l1, c1) (l2, c2) -> compare (c2, l1) (c1, l2)) (SM.bindings counts)
;;

let rec take n = function
  | x :: xs when n > 0 -> x :: take (n - 1) xs
  | _ -> []
;;

let top_families rank fams_of stratum_events =
  let ranked = ranked_counts fams_of stratum_events in
  match rank with
  | By_attributed_decisions ->
    let top = take removed_families ranked in
    let tied =
      match
        List.nth_opt ranked (removed_families - 1), List.nth_opt ranked removed_families
      with
      | Some (_, c5), Some (_, c6) -> c5 = c6
      | _ -> false
    in
    Ok (List.map fst top, tied)
  | Ranked order ->
    if List.exists (( = ) "") order
    then Error [ "ranked families include an empty label" ]
    else if List.length (List.sort_uniq compare order) <> List.length order
    then Error [ "ranked families repeat a label" ]
    else (
      let used = take removed_families order in
      let present = List.map fst ranked in
      let absent = List.filter (fun f -> not (List.mem f present)) used in
      if absent <> []
      then
        Error
          (List.map
             (fun f -> "ranked family " ^ f ^ " has no event in the scored stratum")
             absent)
      else if List.length used < min removed_families (List.length present)
      then Error [ "ranked families name fewer than the five to remove" ]
      else Ok (used, false))
;;

let busiest_of choice day_of stratum_events =
  match choice with
  | Named_day "" -> Error [ "named busiest day is empty" ]
  | Named_day d ->
    if List.exists (fun e -> day_of e = d) stratum_events
    then Ok (Some d, false)
    else Error [ "named busiest day " ^ d ^ " has no event in the scored stratum" ]
  | By_decision_count ->
    (match ranked_counts (fun e -> [ day_of e ]) stratum_events with
     | [] -> Ok (None, false)
     | (d, c) :: rest -> Ok (Some d, List.exists (fun (_, c') -> c' = c) rest))
;;

(* --- Gates --------------------------------------------------------------------------------------------- *)

let gate ?window ?value ?margin ~floor g status reasons =
  { gate = g; window; status; value; floor; margin; reasons }
;;

let decisions_gate (c : conventions) label (s : P.stratum) =
  let floor = string_of_int floor_decisions in
  match c.decision_count with
  | None -> gate ~window:label ~floor Decisions Hold [ Unresolved "decision_count" ]
  | Some dc ->
    let n =
      match dc with
      | Count_events -> s.events
      | Count_scored -> s.positive + s.negative + s.zero
      | Count_decided -> s.positive + s.negative
    in
    gate
      ~window:label
      ~floor
      ~value:(string_of_int n)
      ~margin:(string_of_int (n - floor_decisions))
      Decisions
      (if n >= floor_decisions then Pass else Fail)
      []
;;

let improvement_floor = Printf.sprintf "%d.00" floor_improvement_pp

let improvement_gate (c : conventions) label (s : P.stratum) =
  let floor = improvement_floor in
  match c.tie_credit with
  | None -> gate ~window:label ~floor Improvement Hold [ Unresolved "tie_credit" ]
  | Some tie ->
    (match improvement tie s with
     | None ->
       gate ~window:label ~floor Improvement Hold [ Empty_denominator "scored stratum" ]
     | Some q ->
       gate
         ~window:label
         ~floor
         ~value:(fmt_q q)
         ~margin:(fmt_q (minus_floor q))
         Improvement
         (if at_least_floor q then Pass else Fail)
         [])
;;

type removed =
  | Families
  | Day
  | Both

let removed_name = function
  | Families -> "families"
  | Day -> "day"
  | Both -> "families+day"
;;

let removals_of = function
  | Each_separately -> [ Families; Day ]
  | Jointly -> [ Both ]
  | Each_and_jointly -> [ Families; Day; Both ]
;;

let survives survival q =
  match survival with
  | At_registered_margin -> at_least_floor q
  | Positive_improvement -> q.num > 0
;;

(* Drops stratum events touched by the removal, re-pairs what is left and rescores the stratum. *)
let removal_result (w : window) by_issuer stratum_events ~tie ~fams ~busiest kind =
  let touched (e : P.event) =
    let a = SM.find e.issuer by_issuer in
    let fam = List.exists (fun f -> SS.mem f fams) a.families in
    let day = busiest = Some a.day in
    match kind with
    | Families -> fam
    | Day -> day
    | Both -> fam || day
  in
  let dropped = List.filter touched stratum_events in
  let dropped_set =
    List.fold_left (fun s (e : P.event) -> SS.add e.issuer s) SS.empty dropped
  in
  let rest =
    List.filter (fun (e : P.event) -> not (SS.mem e.issuer dropped_set)) w.events
  in
  match pair_events rest w with
  | Error ps -> Error ps
  | Ok r ->
    let s = stratum_of r w.timing in
    let q = Option.bind tie (fun t -> improvement t s) in
    Ok
      ( { removed = removed_name kind
        ; dropped_events = List.length dropped
        ; remaining_decided = s.positive + s.negative
        ; improvement = Option.map fmt_q q
        }
      , q )
;;

(* --- Evaluation ---------------------------------------------------------------------------------------- *)

let invalid_window label problems =
  let floor_of = function
    | Decisions -> string_of_int floor_decisions
    | Improvement | Concentration -> improvement_floor
    | Planning_n_eff -> string_of_int floor_planning_n_eff
  in
  List.map
    (fun g ->
       gate
         ~window:label
         ~floor:(floor_of g)
         g
         Invalid
         (List.map (fun p -> Input p) problems))
    [ Decisions; Improvement; Concentration ]
;;

let evaluate_window (c : conventions) (w : window) =
  match pair_window w with
  | Error ps -> invalid_window w.label ps, None
  | Ok r ->
    let s = stratum_of r w.timing in
    let stratum_events =
      List.filter (fun (e : P.event) -> e.timing = w.timing) w.events
    in
    let d_gate = decisions_gate c w.label s in
    let i_gate = improvement_gate c w.label s in
    let base =
      { d_window = w.label
      ; events = s.events
      ; scored = s.positive + s.negative + s.zero
      ; decided = s.positive + s.negative
      ; improvement_no_credit = Option.map fmt_q (improvement No_credit s)
      ; improvement_half_credit = Option.map fmt_q (improvement Half_credit s)
      ; top_families = []
      ; families_tied_at_cutoff = false
      ; busiest = None
      ; busiest_tied = false
      ; distinct_days = 0
      ; max_events_one_day = 0
      ; distinct_families = 0
      ; max_events_one_family = 0
      ; removals = []
      }
    in
    let c_floor = improvement_floor in
    let c_gate, diag =
      match check_attribution w stratum_events with
      | Error ps ->
        ( gate
            ~window:w.label
            ~floor:c_floor
            Concentration
            Invalid
            (List.map (fun p -> Input p) ps)
        , base )
      | Ok by_issuer ->
        let fams_of (e : P.event) = (SM.find e.issuer by_issuer).families in
        let day_of (e : P.event) = (SM.find e.issuer by_issuer).day in
        let by_fam = ranked_counts fams_of stratum_events in
        let by_day = ranked_counts (fun e -> [ day_of e ]) stratum_events in
        let max_count = function
          | (_, c) :: _ -> c
          | [] -> 0
        in
        let fam_choice = Option.value c.family_rank ~default:By_attributed_decisions in
        let day_choice = Option.value c.busiest_day ~default:By_decision_count in
        (match
           ( top_families fam_choice fams_of stratum_events
           , busiest_of day_choice day_of stratum_events )
         with
         | Error p1, Error p2 ->
           ( gate
               ~window:w.label
               ~floor:c_floor
               Concentration
               Invalid
               (List.map (fun p -> Input p) (p1 @ p2))
           , base )
         | Error ps, Ok _ | Ok _, Error ps ->
           ( gate
               ~window:w.label
               ~floor:c_floor
               Concentration
               Invalid
               (List.map (fun p -> Input p) ps)
           , base )
         | Ok (top, tied), Ok (busiest, b_tied) ->
           let diag =
             { base with
               top_families = top
             ; families_tied_at_cutoff = tied
             ; busiest
             ; busiest_tied = b_tied
             ; distinct_days = List.length by_day
             ; max_events_one_day = max_count by_day
             ; distinct_families = List.length by_fam
             ; max_events_one_family = max_count by_fam
             }
           in
           let fams = SS.of_list top in
           let results =
             match c.removal with
             | None -> Ok []
             | Some rm ->
               List.fold_left
                 (fun acc kind ->
                    match acc with
                    | Error _ -> acc
                    | Ok xs ->
                      (match
                         removal_result
                           w
                           by_issuer
                           stratum_events
                           ~tie:c.tie_credit
                           ~fams
                           ~busiest
                           kind
                       with
                       | Ok x -> Ok (x :: xs)
                       | Error ps -> Error ps))
                 (Ok [])
                 (removals_of rm)
               |> Result.map List.rev
           in
           (match results with
            | Error ps ->
              ( gate
                  ~window:w.label
                  ~floor:c_floor
                  Concentration
                  Invalid
                  (List.map (fun p -> Input p) ps)
              , diag )
            | Ok results ->
              let diag = { diag with removals = List.map fst results } in
              let unstable =
                w.attribution = None
                &&
                let i = label_instability stratum_events in
                i.split_labels <> [] || i.moved_ciks <> []
              in
              let missing =
                List.filter_map
                  (fun (name, v) -> if v then Some (Unresolved name) else None)
                  [ "tie_credit", c.tie_credit = None
                  ; "family_rank", c.family_rank = None
                  ; "busiest_day", c.busiest_day = None
                  ; "removal", c.removal = None
                  ; "survival", c.survival = None
                  ; "family_identity", unstable
                  ]
              in
              if missing <> []
              then gate ~window:w.label ~floor:c_floor Concentration Hold missing, diag
              else (
                let survival = Option.get c.survival in
                let empties =
                  List.filter_map
                    (fun ((x : removal_result), q) ->
                       if q = None
                       then Some (Empty_denominator ("after removing " ^ x.removed))
                       else None)
                    results
                in
                (* the weakest removal is the gate's value: margins are against the 3-point floor *)
                let qs = List.filter_map snd results in
                let worst =
                  List.fold_left
                    (fun acc q ->
                       match acc with
                       | Some w when w.num * q.den <= q.num * w.den -> acc
                       | _ -> Some q)
                    None
                    qs
                in
                let uses kind = List.mem kind (removals_of (Option.get c.removal)) in
                let ties =
                  (if diag.families_tied_at_cutoff && (uses Families || uses Both)
                   then [ Tie "fifth and sixth families have equal counts" ]
                   else [])
                  @
                  if diag.busiest_tied && (uses Day || uses Both)
                  then [ Tie "two days have the most events" ]
                  else []
                in
                let empties = ties @ empties in
                let status =
                  if empties <> []
                  then Hold
                  else if List.for_all (survives survival) qs
                  then Pass
                  else Fail
                in
                ( gate
                    ~window:w.label
                    ~floor:
                      (match survival with
                       | At_registered_margin -> c_floor
                       | Positive_improvement -> "0.00 (exclusive)")
                    ?value:(Option.map fmt_q worst)
                    ?margin:
                      (Option.map
                         (fun q ->
                            match survival with
                            | At_registered_margin -> fmt_q (minus_floor q)
                            | Positive_improvement -> fmt_q q)
                         worst)
                    Concentration
                    status
                    empties
                , diag ))))
    in
    [ d_gate; i_gate; c_gate ], Some diag
;;

(* [counts] gives each window's event count: an effective sample larger than the decisions it was computed from
   cannot be right. *)
let n_eff_gates counts = function
  | None ->
    [ gate
        ~floor:(string_of_int floor_planning_n_eff)
        Planning_n_eff
        Hold
        [ Unresolved "planning N_eff" ]
    ]
  | Some n ->
    let floor = string_of_int floor_planning_n_eff in
    let one ?window ~events v =
      if not (Float.is_finite v)
      then gate ?window ~floor Planning_n_eff Invalid [ Input "N_eff is not finite" ]
      else if Float.sign_bit v
      then gate ?window ~floor Planning_n_eff Invalid [ Input "N_eff is negative" ]
      else if v > float_of_int events
      then
        gate
          ?window
          ~floor
          Planning_n_eff
          Invalid
          [ Input
              (Printf.sprintf
                 "N_eff exceeds the %d events it could be computed from"
                 events)
          ]
      else
        gate
          ?window
          ~floor
          ~value:(Printf.sprintf "%.17g" v)
          ~margin:(Printf.sprintf "%.17g" (v -. float_of_int floor_planning_n_eff))
          Planning_n_eff
          (if v >= float_of_int floor_planning_n_eff then Pass else Fail)
          []
    in
    if String.trim n.formula = ""
    then [ gate ~floor Planning_n_eff Invalid [ Input "N_eff formula is empty" ] ]
    else (
      match n.value with
      | Pooled v -> [ one ~events:(List.fold_left (fun a (_, n) -> a + n) 0 counts) v ]
      | Per_window vs ->
        let labels = List.map fst counts in
        let given = List.map fst vs in
        let problems =
          List.filter_map
            (fun l ->
               match List.length (List.filter (( = ) l) given) with
               | 1 -> None
               | 0 -> Some ("N_eff missing for window " ^ l)
               | _ -> Some ("N_eff repeats window " ^ l))
            labels
          @ List.filter_map
              (fun l ->
                 if List.mem l labels
                 then None
                 else Some ("N_eff names unknown window " ^ l))
              (List.sort_uniq compare given)
        in
        if problems <> []
        then [ gate ~floor Planning_n_eff Invalid (List.map (fun p -> Input p) problems) ]
        else List.map (fun (l, events) -> one ~window:l ~events (List.assoc l vs)) counts)
;;

let evaluate c ~n_eff windows =
  if windows = [] then invalid_arg "Thirteenf_gates.evaluate: no windows";
  let labels = List.map (fun (w : window) -> w.label) windows in
  if List.mem "" labels then invalid_arg "Thirteenf_gates.evaluate: empty window label";
  if List.length (List.sort_uniq compare labels) <> List.length labels
  then invalid_arg "Thirteenf_gates.evaluate: repeated window label";
  let per = List.map (evaluate_window c) windows in
  let counts = List.map (fun (w : window) -> w.label, List.length w.events) windows in
  let gates = List.concat_map fst per @ n_eff_gates counts n_eff in
  let unresolved_conventions =
    List.sort_uniq
      compare
      (List.concat_map
         (fun g ->
            List.filter_map
              (function
                | Unresolved u -> Some u
                | _ -> None)
              g.reasons)
         gates)
  in
  { gates
  ; summary = strongest (List.map (fun g -> g.status) gates)
  ; unresolved_conventions
  ; diagnostics = List.filter_map snd per
  }
;;

(* --- JSON ---------------------------------------------------------------------------------------------- *)

let opt_string = function
  | Some s -> `String s
  | None -> `Null
;;

let reason_to_json = function
  | Unresolved u -> `Assoc [ "unresolved", `String u ]
  | Empty_denominator d -> `Assoc [ "empty_denominator", `String d ]
  | Input p -> `Assoc [ "input", `String p ]
  | Tie t -> `Assoc [ "tie", `String t ]
;;

let gate_to_json g =
  `Assoc
    [ "gate", `String (gate_code g.gate)
    ; "window", opt_string g.window
    ; "status", `String (status_code g.status)
    ; "value", opt_string g.value
    ; "floor", `String g.floor
    ; "margin", opt_string g.margin
    ; "reasons", `List (List.map reason_to_json g.reasons)
    ]
;;

let removal_to_json (r : removal_result) =
  `Assoc
    [ "removed", `String r.removed
    ; "dropped_events", `Int r.dropped_events
    ; "remaining_decided", `Int r.remaining_decided
    ; "improvement", opt_string r.improvement
    ]
;;

let diagnostics_to_json d =
  `Assoc
    [ "window", `String d.d_window
    ; "events", `Int d.events
    ; "scored", `Int d.scored
    ; "decided", `Int d.decided
    ; "improvement_no_credit", opt_string d.improvement_no_credit
    ; "improvement_half_credit", opt_string d.improvement_half_credit
    ; "top_families", `List (List.map (fun f -> `String f) d.top_families)
    ; "families_tied_at_cutoff", `Bool d.families_tied_at_cutoff
    ; "busiest", opt_string d.busiest
    ; "busiest_tied", `Bool d.busiest_tied
    ; "distinct_days", `Int d.distinct_days
    ; "max_events_one_day", `Int d.max_events_one_day
    ; "distinct_families", `Int d.distinct_families
    ; "max_events_one_family", `Int d.max_events_one_family
    ; "removals", `List (List.map removal_to_json d.removals)
    ]
;;

let report_to_json r =
  `Assoc
    [ "registration", `String registration
    ; "summary", `String (status_code r.summary)
    ; ( "unresolved_conventions"
      , `List (List.map (fun u -> `String u) r.unresolved_conventions) )
    ; "gates", `List (List.map gate_to_json r.gates)
    ; "diagnostics", `List (List.map diagnostics_to_json r.diagnostics)
    ]
;;

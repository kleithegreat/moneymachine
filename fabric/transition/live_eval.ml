(* Live-edge Confirmation Wall evaluator. Interface, sources and anti-selection rule:
   live_eval.mli. *)

let wall_z = 3.41

type normalization =
  | Per_challenger_trade
  | Per_observation

type matching =
  | Risk_matched
  | Unit

type obs =
  { session : int
  ; cluster : int
  ; challenger : float
  ; baseline : float
  ; challenger_risk : float
  ; baseline_risk : float
  ; challenger_active : bool
  ; baseline_active : bool
  ; positions_differ : bool
  ; complete : bool
  }

type stage =
  | Gate_48h
  | Week2_checkpoint
  | Week6_decision

type verdict =
  | Kill
  | Continue
  | Promote

type config =
  { normalization : normalization
  ; matching : matching
  ; bartlett_lags : int
  ; block_sessions : int
  ; block_calendar_days : float
  ; horizon_days : float
  ; min_confirm_days : float
  ; shadow_days : float
  ; min_n_eff : float
  ; min_blocks : int
  ; completeness_floor : float
  ; gate_min_baseline_clusters : int
  ; gate_min_selected_clusters : int
  ; gate_min_disagreement_clusters : int
  ; week2_min_selected_clusters : int
  ; standalone_overhead_bp : float
  }

let default_config =
  { normalization = Per_challenger_trade
  ; matching = Risk_matched
  ; bartlett_lags = 5
  ; block_sessions = 5
  ; block_calendar_days = 7.0
  ; horizon_days = 180.0
  ; min_confirm_days = 90.0
  ; shadow_days = 42.0
  ; min_n_eff = 30.0
  ; min_blocks = 2
  ; completeness_floor = 0.95
  ; gate_min_baseline_clusters = 6
  ; gate_min_selected_clusters = 3
  ; gate_min_disagreement_clusters = 2
  ; week2_min_selected_clusters = 10
  ; standalone_overhead_bp = 0.0
  }
;;

type sample =
  { obs : obs list
  ; sessions : int * int
  ; elapsed_days : float
  ; attestations : (string * bool option) list
  }

type error =
  | Empty_sample
  | Bad_sessions of int * int
  | Session_out_of_range of int
  | Non_finite of string
  | Negative_risk of int
  | Flat_with_exposure of int
  | Identical_positions_differ of int
  | Bad_elapsed_days of float
  | Duplicate_attestation of string
  | Bad_config of string
  | Missing_prior_stage of stage

let stage_to_string = function
  | Gate_48h -> "48h_gate"
  | Week2_checkpoint -> "week2_checkpoint"
  | Week6_decision -> "week6_decision"
;;

let verdict_to_string = function
  | Kill -> "KILL"
  | Continue -> "CONTINUE"
  | Promote -> "PROMOTE"
;;

let error_to_string = function
  | Empty_sample -> "sample has no observations"
  | Bad_sessions (a, b) -> Printf.sprintf "session range [%d, %d) is empty" a b
  | Session_out_of_range s -> Printf.sprintf "observation session %d outside the range" s
  | Non_finite what -> "non-finite value: " ^ what
  | Negative_risk i -> Printf.sprintf "observation %d has negative risk" i
  | Flat_with_exposure i ->
    Printf.sprintf "observation %d: a flat side has nonzero P&L or risk" i
  | Identical_positions_differ i ->
    Printf.sprintf "observation %d: positions_differ is false but the two sides differ" i
  | Bad_elapsed_days d -> Printf.sprintf "elapsed_days must be positive, got %.17g" d
  | Duplicate_attestation n -> "attestation listed twice: " ^ n
  | Bad_config m -> "bad config: " ^ m
  | Missing_prior_stage s -> "stage supplied without its prior stage " ^ stage_to_string s
;;

exception Reject of error

let reject e = raise_notrace (Reject e)
let finite x = Float.is_finite x
let sum = List.fold_left ( +. ) 0.0
let sq x = x *. x

let mde ~sigma ~n_eff =
  if sigma >= 0.0 && n_eff > 0.0 && finite sigma && finite n_eff
  then Some (wall_z *. sigma /. Float.sqrt n_eff)
  else None
;;

let n_required ~sigma ~mean =
  if mean > 0.0 && sigma > 0.0 && finite sigma && finite mean
  then (
    let r = Float.ceil (sq (wall_z *. sigma /. mean)) in
    if r <= float_of_int max_int then Some (int_of_float r) else None)
  else None
;;

let q_min ~n_eff = sq wall_z /. (n_eff +. sq wall_z)

(* Session sums in first-seen order, so the float sums do not depend on hashing. *)
let session_sums xs =
  let tbl = Hashtbl.create 64
  and order = ref [] in
  List.iter
    (fun (d, x) ->
       match Hashtbl.find_opt tbl d with
       | Some s -> Hashtbl.replace tbl d (s +. x)
       | None ->
         order := d :: !order;
         Hashtbl.add tbl d x)
    xs;
  List.rev_map (fun d -> d, Hashtbl.find tbl d) !order, tbl
;;

let bartlett_n_eff ~lags ~n xs =
  let ss = sum (List.map (fun (_, x) -> sq x) xs) in
  let sums, tbl = session_sums xs in
  let v0 = sum (List.map (fun (_, u) -> sq u) sums) in
  let cross =
    List.init (max lags 0) (fun i ->
      let l = i + 1 in
      let w = 1.0 -. (float_of_int l /. float_of_int (lags + 1)) in
      let c =
        sum
          (List.map
             (fun (d, u) ->
                match Hashtbl.find_opt tbl (d - l) with
                | Some u' -> u *. u'
                | None -> 0.0)
             sums)
      in
      w *. c)
  in
  let v = v0 +. (2.0 *. sum cross) in
  if ss > 0.0 && v > 0.0 && finite v && n > 0
  then Some (float_of_int n *. Float.min 1.0 (ss /. v))
  else None
;;

type bartlett =
  { sigma : float option
  ; n_eff : float option
  ; mde : float option
  ; r_eff : float option
  ; n_required : int option
  ; t_required_days : float option
  }

type weekly =
  { blocks : int
  ; block_mean : float option
  ; block_sd : float option
  ; block_mde : float option
  ; block_n_required : int option
  ; block_t_required_days : float option
  }

type endpoint =
  { mean : float option
  ; bartlett : bartlett
  ; weekly : weekly
  ; t_required_days : float option
  }

type stats =
  { n_obs : int
  ; n_challenger : int
  ; n_units : int
  ; completeness : float
  ; k : float option
  ; baseline_clusters : int
  ; selected_clusters : int
  ; disagreement_clusters : int
  ; q_obs : float
  ; q_n_eff_horizon : float option
  ; q_min : float option
  ; standalone : endpoint
  ; incremental : endpoint
  }

type clause =
  { name : string
  ; pass : bool
  }

type result =
  { stage : stage
  ; verdict : verdict
  ; clauses : clause list
  ; failed : string list
  ; stats : stats
  ; t_confirm_days : int option
  }

type outcome =
  | Evaluated of result
  | Skipped_after of stage

type run =
  { gate : outcome option
  ; week2 : outcome option
  ; week6 : outcome option
  ; final : verdict option
  }

let check_config c =
  let bad m = reject (Bad_config m) in
  let pos_finite name x =
    if not (finite x && x > 0.0) then bad (name ^ " must be positive and finite")
  in
  if c.bartlett_lags < 0 then bad "bartlett_lags must be >= 0";
  if c.block_sessions < 1 then bad "block_sessions must be >= 1";
  if c.min_blocks < 2 then bad "min_blocks must be >= 2";
  pos_finite "block_calendar_days" c.block_calendar_days;
  pos_finite "horizon_days" c.horizon_days;
  pos_finite "shadow_days" c.shadow_days;
  if not (finite c.min_confirm_days && c.min_confirm_days >= 0.0)
  then bad "min_confirm_days must be >= 0";
  if not (finite c.min_n_eff && c.min_n_eff >= 0.0) then bad "min_n_eff must be >= 0";
  if not (c.completeness_floor >= 0.0 && c.completeness_floor <= 1.0)
  then bad "completeness_floor must lie in [0, 1]";
  if not (finite c.standalone_overhead_bp)
  then bad "standalone_overhead_bp must be finite"
;;

let check_obs (lo, hi) i o =
  let nf what x =
    if not (finite x) then reject (Non_finite (Printf.sprintf "observation %d %s" i what))
  in
  if o.session < lo || o.session >= hi then reject (Session_out_of_range o.session);
  nf "challenger" o.challenger;
  nf "baseline" o.baseline;
  nf "challenger_risk" o.challenger_risk;
  nf "baseline_risk" o.baseline_risk;
  if o.challenger_risk < 0.0 || o.baseline_risk < 0.0 then reject (Negative_risk i);
  let flat_ok active pnl risk = active || (pnl = 0.0 && risk = 0.0) in
  if
    not
      (flat_ok o.challenger_active o.challenger o.challenger_risk
       && flat_ok o.baseline_active o.baseline o.baseline_risk)
  then reject (Flat_with_exposure i);
  if
    (not o.positions_differ)
    && not
         (o.challenger_active = o.baseline_active
          && o.challenger = o.baseline
          && o.challenger_risk = o.baseline_risk)
  then reject (Identical_positions_differ i)
;;

let check_sample s =
  let lo, hi = s.sessions in
  if s.obs = [] then reject Empty_sample;
  if hi <= lo then reject (Bad_sessions (lo, hi));
  if not (finite s.elapsed_days && s.elapsed_days > 0.0)
  then reject (Bad_elapsed_days s.elapsed_days);
  List.iteri (check_obs s.sessions) s.obs;
  let seen = Hashtbl.create 8 in
  List.iter
    (fun (n, _) ->
       if Hashtbl.mem seen n then reject (Duplicate_attestation n);
       Hashtbl.add seen n ())
    s.attestations
;;

let count p l = List.length (List.filter p l)

let distinct_clusters p obs =
  List.sort_uniq
    compare
    (List.filter_map (fun o -> if p o then Some o.cluster else None) obs)
  |> List.length
;;

let opt_map2 f a b =
  match a, b with
  | Some a, Some b -> f a b
  | _ -> None
;;

(* [values] are per-observation endpoint values whose sum over a block is the block's
   endpoint P&L; [xs] are the endpoint's influence contributions (they sum to zero). *)
let endpoint_of cfg s ~n_units ~mean ~values ~xs =
  let bartlett =
    match mean, xs with
    | Some mean, Some xs ->
      let sigma =
        if n_units > 0
        then
          Some
            (Float.sqrt (sum (List.map (fun (_, x) -> sq x) xs) /. float_of_int n_units))
        else None
      in
      let n_eff = bartlett_n_eff ~lags:cfg.bartlett_lags ~n:n_units xs in
      let mde = opt_map2 (fun sigma n_eff -> mde ~sigma ~n_eff) sigma n_eff in
      let r_eff = Option.map (fun n -> n /. s.elapsed_days) n_eff in
      let n_required = Option.bind sigma (fun sigma -> n_required ~sigma ~mean) in
      let t_required_days =
        opt_map2
          (fun nr r -> if r > 0.0 then Some (float_of_int nr /. r) else None)
          n_required
          r_eff
      in
      { sigma; n_eff; mde; r_eff; n_required; t_required_days }
    | _ ->
      { sigma = None
      ; n_eff = None
      ; mde = None
      ; r_eff = None
      ; n_required = None
      ; t_required_days = None
      }
  in
  let lo, hi = s.sessions in
  let blocks = (hi - lo) / cfg.block_sessions in
  let weekly =
    match values with
    | Some values when blocks >= cfg.min_blocks ->
      let acc = Array.make blocks 0.0 in
      (* Sessions past the last complete block are outside every block. *)
      List.iter
        (fun (session, v) ->
           let b = (session - lo) / cfg.block_sessions in
           if b < blocks then acc.(b) <- acc.(b) +. v)
        values;
      let bf = float_of_int blocks in
      let bm = Array.fold_left ( +. ) 0.0 acc /. bf in
      let sd =
        Float.sqrt (Array.fold_left (fun a v -> a +. sq (v -. bm)) 0.0 acc /. (bf -. 1.0))
      in
      let block_sd = if sd > 0.0 then Some sd else None in
      let block_n_required =
        Option.bind block_sd (fun sigma -> n_required ~sigma ~mean:bm)
      in
      { blocks
      ; block_mean = Some bm
      ; block_sd
      ; block_mde = Option.bind block_sd (fun sigma -> mde ~sigma ~n_eff:bf)
      ; block_n_required
      ; block_t_required_days =
          Option.map (fun n -> float_of_int n *. cfg.block_calendar_days) block_n_required
      }
    | _ ->
      { blocks
      ; block_mean = None
      ; block_sd = None
      ; block_mde = None
      ; block_n_required = None
      ; block_t_required_days = None
      }
  in
  let t_required_days =
    opt_map2
      (fun a b -> Some (Float.max a b))
      bartlett.t_required_days
      weekly.block_t_required_days
  in
  { mean; bartlett; weekly; t_required_days }
;;

let compute_stats_exn cfg s =
  check_config cfg;
  check_sample s;
  let obs = s.obs in
  let n_obs = List.length obs in
  let n_challenger = count (fun o -> o.challenger_active) obs in
  let unit_weight o =
    match cfg.normalization with
    | Per_challenger_trade -> if o.challenger_active then 1.0 else 0.0
    | Per_observation -> 1.0
  in
  let n_units =
    match cfg.normalization with
    | Per_challenger_trade -> n_challenger
    | Per_observation -> n_obs
  in
  let nu = float_of_int n_units in
  let sum_over f = sum (List.map f obs) in
  (* Standalone: the fixed overhead is charged per normalization unit. *)
  let c' o = o.challenger -. (cfg.standalone_overhead_bp *. unit_weight o) in
  let mean_plus = if n_units > 0 then Some (sum_over c' /. nu) else None in
  let xs_plus =
    Option.map
      (fun m -> List.map (fun o -> o.session, c' o -. (unit_weight o *. m)) obs)
      mean_plus
  in
  let standalone =
    endpoint_of
      cfg
      s
      ~n_units
      ~mean:mean_plus
      ~values:(Some (List.map (fun o -> o.session, c' o) obs))
      ~xs:xs_plus
  in
  let sum_b = sum_over (fun o -> o.baseline) in
  let k, theta =
    match cfg.matching with
    | Unit -> Some 1.0, None
    | Risk_matched ->
      let sbr = sum_over (fun o -> o.baseline_risk) in
      if sbr > 0.0
      then Some (sum_over (fun o -> o.challenger_risk) /. sbr), Some (sum_b /. sbr)
      else None, None
  in
  let mean_delta =
    match k with
    | Some k when n_units > 0 ->
      Some ((sum_over (fun o -> o.challenger) -. (k *. sum_b)) /. nu)
    | _ -> None
  in
  (* Delta-method contributions; under [Risk_matched] the theta terms carry the
     estimation of k (F1 3.3C). *)
  let xs_delta =
    opt_map2
      (fun k m ->
         Some
           (List.map
              (fun o ->
                 let x =
                   match theta with
                   | Some th ->
                     o.challenger
                     -. (th *. o.challenger_risk)
                     -. (unit_weight o *. m)
                     -. (k *. (o.baseline -. (th *. o.baseline_risk)))
                   | None -> o.challenger -. o.baseline -. (unit_weight o *. m)
                 in
                 o.session, x)
              obs))
      k
      mean_delta
  in
  let incremental =
    endpoint_of
      cfg
      s
      ~n_units
      ~mean:mean_delta
      ~values:
        (Option.map
           (fun k -> List.map (fun o -> o.session, o.challenger -. (k *. o.baseline)) obs)
           k)
      ~xs:xs_delta
  in
  let q_n_eff_horizon =
    Option.map
      (fun n_eff ->
         n_eff /. nu *. float_of_int n_obs *. (cfg.horizon_days /. s.elapsed_days))
      incremental.bartlett.n_eff
  in
  { n_obs
  ; n_challenger
  ; n_units
  ; completeness = float_of_int (count (fun o -> o.complete) obs) /. float_of_int n_obs
  ; k
  ; baseline_clusters = distinct_clusters (fun o -> o.baseline_active) obs
  ; selected_clusters = distinct_clusters (fun o -> o.challenger_active) obs
  ; disagreement_clusters = distinct_clusters (fun o -> o.positions_differ) obs
  ; q_obs = float_of_int (count (fun o -> o.positions_differ) obs) /. float_of_int n_obs
  ; q_n_eff_horizon
  ; q_min = Option.map (fun n_eff -> q_min ~n_eff) q_n_eff_horizon
  ; standalone
  ; incremental
  }
;;

let compute_stats cfg s =
  match compute_stats_exn cfg s with
  | exception Reject e -> Error e
  | st -> Ok st
;;

let positive = function
  | Some m -> m > 0.0
  | None -> false
;;

let at_least floor = function
  | Some x -> x >= floor
  | None -> false
;;

let at_most ceiling = function
  | Some x -> x <= ceiling
  | None -> false
;;

let clauses cfg stage s st =
  let c name pass = { name; pass } in
  let attest =
    List.map (fun (n, v) -> c ("attest:" ^ n) (v = Some true)) s.attestations
  in
  let economics =
    [ c "nominal_economics" (positive st.standalone.mean)
    ; c "incremental_economics" (positive st.incremental.mean)
    ]
  in
  let completeness = c "completeness" (st.completeness >= cfg.completeness_floor) in
  let body =
    match stage with
    | Gate_48h ->
      [ c "incidence_baseline" (st.baseline_clusters >= cfg.gate_min_baseline_clusters)
      ; c "incidence_selected" (st.selected_clusters >= cfg.gate_min_selected_clusters)
      ; c
          "incidence_disagreement"
          (st.disagreement_clusters >= cfg.gate_min_disagreement_clusters)
      ; completeness
      ]
      @ economics
    | Week2_checkpoint ->
      let projected (e : endpoint) =
        Option.map (fun n -> n *. cfg.shadow_days /. s.elapsed_days) e.bartlett.n_eff
        |> at_least cfg.min_n_eff
      in
      (c "min_selected_episodes" (st.selected_clusters >= cfg.week2_min_selected_clusters)
       :: economics)
      @ [ c "projected_n_eff_standalone" (projected st.standalone)
        ; c "projected_n_eff_incremental" (projected st.incremental)
        ]
    | Week6_decision ->
      [ completeness
      ; c "n_eff_standalone" (at_least cfg.min_n_eff st.standalone.bartlett.n_eff)
      ; c "n_eff_incremental" (at_least cfg.min_n_eff st.incremental.bartlett.n_eff)
      ]
      @ economics
      @ [ c "confirm_standalone" (at_most cfg.horizon_days st.standalone.t_required_days)
        ; c
            "confirm_incremental"
            (at_most cfg.horizon_days st.incremental.t_required_days)
        ; c
            "disagreement_ceiling"
            (match st.q_min with
             | Some q -> st.q_obs >= q
             | None -> false)
        ]
  in
  body @ attest
;;

let evaluate cfg stage s =
  match compute_stats cfg s with
  | Error e -> Error e
  | Ok stats ->
    let clauses = clauses cfg stage s stats in
    let failed =
      List.filter_map (fun c -> if c.pass then None else Some c.name) clauses
    in
    let verdict =
      match failed, stage with
      | _ :: _, _ -> Kill
      | [], (Gate_48h | Week2_checkpoint) -> Continue
      | [], Week6_decision -> Promote
    in
    let t_confirm_days =
      match
        verdict, stats.standalone.t_required_days, stats.incremental.t_required_days
      with
      | Promote, Some a, Some b ->
        Some (int_of_float (Float.max cfg.min_confirm_days (Float.ceil (Float.max a b))))
      | _ -> None
    in
    Ok { stage; verdict; clauses; failed; stats; t_confirm_days }
;;

let outcome_verdict = function
  | Evaluated r -> r.verdict
  | Skipped_after _ -> Kill
;;

let run cfg ?gate ?week2 ?week6 () =
  let stages = [ Gate_48h, gate; Week2_checkpoint, week2; Week6_decision, week6 ] in
  (* Supplied stages must be a prefix of the sequence. *)
  let prefix =
    match gate, week2, week6 with
    | None, Some _, _ | None, None, Some _ -> Error (Missing_prior_stage Gate_48h)
    | Some _, None, Some _ -> Error (Missing_prior_stage Week2_checkpoint)
    | _ -> Ok ()
  in
  match prefix with
  | Error e -> Error e
  | Ok () ->
    let rec go killer acc = function
      | [] -> Ok (List.rev acc)
      | (_, None) :: rest -> go killer (None :: acc) rest
      | (stage, Some s) :: rest ->
        (match killer with
         | Some k -> go killer (Some (Skipped_after k) :: acc) rest
         | None ->
           (match evaluate cfg stage s with
            | Error e -> Error e
            | Ok r ->
              let killer = if r.verdict = Kill then Some stage else None in
              go killer (Some (Evaluated r) :: acc) rest))
    in
    (match go None [] stages with
     | Error e -> Error e
     | Ok outs ->
       let gate, week2, week6 =
         match outs with
         | [ a; b; c ] -> a, b, c
         | _ -> assert false
       in
       let reached = List.filter_map Fun.id outs |> List.map outcome_verdict in
       let final =
         match List.find_opt (fun v -> v = Kill) reached with
         | Some v -> Some v
         | None -> List.nth_opt (List.rev reached) 0
       in
       Ok { gate; week2; week6; final })
;;

(* JSON. Undefined and non-finite statistics serialize as null. *)

let jf x = if finite x then `Float x else `Null
let jfo = Option.fold ~none:`Null ~some:jf
let jio = Option.fold ~none:`Null ~some:(fun i -> `Int i)

let config_to_json c =
  `Assoc
    [ ( "normalization"
      , `String
          (match c.normalization with
           | Per_challenger_trade -> "per_challenger_trade"
           | Per_observation -> "per_observation") )
    ; ( "matching"
      , `String
          (match c.matching with
           | Risk_matched -> "risk_matched"
           | Unit -> "unit") )
    ; "wall_z", jf wall_z
    ; "bartlett_lags", `Int c.bartlett_lags
    ; "block_sessions", `Int c.block_sessions
    ; "block_calendar_days", jf c.block_calendar_days
    ; "horizon_days", jf c.horizon_days
    ; "min_confirm_days", jf c.min_confirm_days
    ; "shadow_days", jf c.shadow_days
    ; "min_n_eff", jf c.min_n_eff
    ; "min_blocks", `Int c.min_blocks
    ; "completeness_floor", jf c.completeness_floor
    ; "gate_min_baseline_clusters", `Int c.gate_min_baseline_clusters
    ; "gate_min_selected_clusters", `Int c.gate_min_selected_clusters
    ; "gate_min_disagreement_clusters", `Int c.gate_min_disagreement_clusters
    ; "week2_min_selected_clusters", `Int c.week2_min_selected_clusters
    ; "standalone_overhead_bp", jf c.standalone_overhead_bp
    ]
;;

let endpoint_to_json (e : endpoint) =
  let b = e.bartlett
  and w = e.weekly in
  `Assoc
    [ "mean", jfo e.mean
    ; ( "bartlett"
      , `Assoc
          [ "sigma", jfo b.sigma
          ; "n_eff", jfo b.n_eff
          ; "mde", jfo b.mde
          ; "r_eff", jfo b.r_eff
          ; "n_required", jio b.n_required
          ; "t_required_days", jfo b.t_required_days
          ] )
    ; ( "weekly_block"
      , `Assoc
          [ "n_eff", `Int w.blocks
          ; "mean", jfo w.block_mean
          ; "sd", jfo w.block_sd
          ; "mde", jfo w.block_mde
          ; "n_required", jio w.block_n_required
          ; "t_required_days", jfo w.block_t_required_days
          ] )
    ; "t_required_days", jfo e.t_required_days
    ]
;;

let stats_to_json st =
  `Assoc
    [ "n_obs", `Int st.n_obs
    ; "n_challenger", `Int st.n_challenger
    ; "n_units", `Int st.n_units
    ; "completeness", jf st.completeness
    ; "k", jfo st.k
    ; "baseline_clusters", `Int st.baseline_clusters
    ; "selected_clusters", `Int st.selected_clusters
    ; "disagreement_clusters", `Int st.disagreement_clusters
    ; "q_obs", jf st.q_obs
    ; "q_n_eff_horizon", jfo st.q_n_eff_horizon
    ; "q_min", jfo st.q_min
    ; "standalone", endpoint_to_json st.standalone
    ; "incremental", endpoint_to_json st.incremental
    ]
;;

let result_to_json r =
  `Assoc
    [ "stage", `String (stage_to_string r.stage)
    ; "verdict", `String (verdict_to_string r.verdict)
    ; "evaluated", `Bool true
    ; "failed", `List (List.map (fun n -> `String n) r.failed)
    ; ( "clauses"
      , `List
          (List.map
             (fun c -> `Assoc [ "name", `String c.name; "pass", `Bool c.pass ])
             r.clauses) )
    ; "t_confirm_days", jio r.t_confirm_days
    ; "stats", stats_to_json r.stats
    ]
;;

let outcome_to_json stage = function
  | None -> `Null
  | Some (Evaluated r) -> result_to_json r
  | Some (Skipped_after k) ->
    `Assoc
      [ "stage", `String (stage_to_string stage)
      ; "verdict", `String (verdict_to_string Kill)
      ; "evaluated", `Bool false
      ; "failed", `List [ `String ("prior_stage:" ^ stage_to_string k) ]
      ]
;;

let run_to_json cfg r =
  `Assoc
    [ "schema", `String "live_eval/1"
    ; "config", config_to_json cfg
    ; stage_to_string Gate_48h, outcome_to_json Gate_48h r.gate
    ; stage_to_string Week2_checkpoint, outcome_to_json Week2_checkpoint r.week2
    ; stage_to_string Week6_decision, outcome_to_json Week6_decision r.week6
    ; ( "final"
      , Option.fold ~none:`Null ~some:(fun v -> `String (verdict_to_string v)) r.final )
    ]
;;

let run_to_string cfg r = Yojson.Safe.to_string (run_to_json cfg r)

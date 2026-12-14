(* Paired Brier scorer. Interface and anti-selection rule: paired_brier.mli. *)

type arm =
  | Reading
  | Ablation

type audit_status =
  | Passed
  | Denied
  | Early_exit
  | Failed
  | Unknown

type pair =
  { pair_id : string
  ; registration_week : int
  ; p_reading : float option
  ; p_ablation : float option
  ; outcome : int option
  ; audit_status : audit_status
  ; resolved_at : string option
  }

type error =
  | Empty_cohort
  | Empty_pair_id
  | Duplicate_registration of string
  | Duplicate_pair of string
  | Unregistered_pair of string
  | Dropped_pair of string
  | Missing_arm of string * arm
  | Unresolved of string
  | Bad_probability of string * arm * float
  | Bad_outcome of string * int
  | Bad_looks of int
  | Bad_alpha of float

type inference =
  | Clustered
  | Single_cluster
  | Zero_variance

type report =
  { n_pairs : int
  ; n_clusters : int
  ; status_counts : (audit_status * int) list
  ; differences : (string * float) list
  ; mean_brier_reading : float
  ; mean_brier_ablation : float
  ; mean_d : float
  ; se : float option
  ; se_iid : float option
  ; z : float option
  ; p_two_sided : float option
  ; p_one_sided : float option
  ; looks : int
  ; alpha : float
  ; alpha_per_look : float
  ; p_adjusted : float option
  ; reject : bool
  ; inference : inference
  }

let arm_to_string = function
  | Reading -> "reading"
  | Ablation -> "ablation"
;;

let all_statuses = [ Passed; Denied; Early_exit; Failed; Unknown ]

let audit_status_to_string = function
  | Passed -> "passed"
  | Denied -> "denied"
  | Early_exit -> "early_exit"
  | Failed -> "failed"
  | Unknown -> "unknown"
;;

let audit_status_of_string s =
  List.find_opt (fun st -> audit_status_to_string st = s) all_statuses
;;

let error_to_string = function
  | Empty_cohort -> "no registered pairs"
  | Empty_pair_id -> "empty pair_id"
  | Duplicate_registration id -> "pair registered twice: " ^ id
  | Duplicate_pair id -> "pair listed twice: " ^ id
  | Unregistered_pair id -> "pair not in the registered cohort: " ^ id
  | Dropped_pair id -> "registered pair missing from the scored list: " ^ id
  | Missing_arm (id, arm) -> Printf.sprintf "pair %s has no %s arm" id (arm_to_string arm)
  | Unresolved id -> "pair is unresolved: " ^ id
  | Bad_probability (id, arm, p) ->
    Printf.sprintf
      "pair %s: %s probability must lie in [0, 1], got %.17g"
      id
      (arm_to_string arm)
      p
  | Bad_outcome (id, o) -> Printf.sprintf "pair %s: outcome must be 0 or 1, got %d" id o
  | Bad_looks k -> Printf.sprintf "looks must be 1 or 2, got %d" k
  | Bad_alpha a -> Printf.sprintf "alpha must lie in (0, 1), got %.17g" a
;;

let day_us = 86_400_000_000
let fdiv a b = if a >= 0 then a / b else -((-a + b - 1) / b)

(* Day 0 (1970-01-01) is a Thursday, so day + 3 counts from the preceding Monday. *)
let week_index t = fdiv (fdiv (Ledger.Time.to_unix_us t) day_us + 3) 7
let normal_cdf x = 0.5 *. Float.erfc (-.x /. Float.sqrt 2.0)

let bonferroni ~looks p =
  if looks <> 1 && looks <> 2
  then Error (Bad_looks looks)
  else Ok (Float.min 1.0 (float_of_int looks *. p))
;;

exception Reject of error

let reject e = raise_notrace (Reject e)

(* Every registered pair must appear exactly once; nothing else may appear. *)
let check_cohort ~registered pairs =
  if registered = [] then reject Empty_cohort;
  let reg = Hashtbl.create 64 in
  List.iter
    (fun id ->
       if id = "" then reject Empty_pair_id;
       if Hashtbl.mem reg id then reject (Duplicate_registration id);
       Hashtbl.add reg id ())
    registered;
  let seen = Hashtbl.create 64 in
  List.iter
    (fun p ->
       if p.pair_id = "" then reject Empty_pair_id;
       if Hashtbl.mem seen p.pair_id then reject (Duplicate_pair p.pair_id);
       if not (Hashtbl.mem reg p.pair_id) then reject (Unregistered_pair p.pair_id);
       Hashtbl.add seen p.pair_id ())
    pairs;
  List.iter
    (fun id -> if not (Hashtbl.mem seen id) then reject (Dropped_pair id))
    registered
;;

(* NaN fails both comparisons. *)
let check_prob id arm = function
  | None -> reject (Missing_arm (id, arm))
  | Some p ->
    if not (p >= 0.0 && p <= 1.0) then reject (Bad_probability (id, arm, p)) else p
;;

let scored_pair p =
  let pr = check_prob p.pair_id Reading p.p_reading in
  let pa = check_prob p.pair_id Ablation p.p_ablation in
  match p.outcome with
  | None -> reject (Unresolved p.pair_id)
  | Some o when o <> 0 && o <> 1 -> reject (Bad_outcome (p.pair_id, o))
  | Some o ->
    let y = float_of_int o in
    let br = (pr -. y) *. (pr -. y)
    and ba = (pa -. y) *. (pa -. y) in
    br, ba, br -. ba
;;

let sum = List.fold_left ( +. ) 0.0

let score ?(looks = 1) ?(alpha = 0.05) ~registered pairs =
  match
    if looks <> 1 && looks <> 2 then reject (Bad_looks looks);
    if not (alpha > 0.0 && alpha < 1.0) then reject (Bad_alpha alpha);
    check_cohort ~registered pairs;
    List.map scored_pair pairs
  with
  | exception Reject e -> Error e
  | scored ->
    let n = List.length scored in
    let nf = float_of_int n in
    let ds = List.map (fun (_, _, d) -> d) scored in
    let mean_d = sum ds /. nf in
    let all_equal =
      match ds with
      | [] -> true
      | d0 :: rest -> List.for_all (fun d -> d = d0) rest
    in
    (* Week sums of deviations, in first-seen week order for a stable float sum. *)
    let weeks = Hashtbl.create 16
    and order = ref [] in
    List.iter2
      (fun p d ->
         let w = p.registration_week in
         let dev = if all_equal then 0.0 else d -. mean_d in
         match Hashtbl.find_opt weeks w with
         | Some s -> Hashtbl.replace weeks w (s +. dev)
         | None ->
           order := w :: !order;
           Hashtbl.add weeks w dev)
      pairs
      ds;
    let week_sums = List.rev_map (Hashtbl.find weeks) !order in
    let n_clusters = List.length week_sums in
    let sq x = x *. x in
    let se_raw =
      if all_equal then 0.0 else Float.sqrt (sum (List.map sq week_sums)) /. nf
    in
    let se_iid =
      if n >= 2
      then
        Some
          (if all_equal
           then 0.0
           else Float.sqrt (sum (List.map (fun d -> sq (d -. mean_d)) ds)) /. nf)
      else None
    in
    let inference, se =
      if n_clusters < 2
      then Single_cluster, None
      else if se_raw > 0.0
      then Clustered, Some se_raw
      else Zero_variance, Some 0.0
    in
    let z = if inference = Clustered then Some (mean_d /. se_raw) else None in
    let p_two_sided =
      Option.map (fun z -> Float.erfc (Float.abs z /. Float.sqrt 2.0)) z
    in
    let p_adjusted =
      Option.map (fun p -> Float.min 1.0 (float_of_int looks *. p)) p_two_sided
    in
    { n_pairs = n
    ; n_clusters
    ; status_counts =
        List.map
          (fun st -> st, List.length (List.filter (fun p -> p.audit_status = st) pairs))
          all_statuses
    ; differences = List.map2 (fun p d -> p.pair_id, d) pairs ds
    ; mean_brier_reading = sum (List.map (fun (br, _, _) -> br) scored) /. nf
    ; mean_brier_ablation = sum (List.map (fun (_, ba, _) -> ba) scored) /. nf
    ; mean_d
    ; se
    ; se_iid
    ; z
    ; p_two_sided
    ; p_one_sided = Option.map normal_cdf z
    ; looks
    ; alpha
    ; alpha_per_look = alpha /. float_of_int looks
    ; p_adjusted
    ; reject = Option.fold ~none:false ~some:(fun p -> p <= alpha) p_adjusted
    ; inference
    }
    |> Result.ok
;;

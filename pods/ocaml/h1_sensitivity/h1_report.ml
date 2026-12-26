module S = H1_sens
module F = H1_frozen
module J = Yojson.Safe.Util

let jstr s = `String s
let jf x = if Float.is_finite x then `Float x else `Null
let opt = Option.fold ~none:`Null ~some:jf
let int_opt = Option.fold ~none:`Null ~some:(fun n -> `Int n)

let or_error f = function
  | Ok x -> f x
  | Error e -> `Assoc [ "error", jstr e ]
;;

let missing_json (m : S.missing) =
  `Assoc
    [ "missing_pairs", `Int m.m
    ; "mean_is_zero_if_they_average_bps", opt m.tip_mean
    ; "bound_is_zero_if_they_average_bps", opt m.tip_bound
    ; "share_of_seen_outcomes_at_or_below_that", opt m.tip_bound_rank
    ; "bound_if_each_equals_the_worst_seen_bps", opt m.if_least
    ; "bound_if_they_mirror_the_best_seen_bps", opt m.if_mirrored
    ]
;;

let weeks_json (w : S.weeks) =
  `Assoc
    [ "adjacent_week_correlation", jf w.lag1
    ; "its_standard_error", jf w.lag1_se
    ; "bound_is_zero_at_week_correlation", opt w.rho_tip
    ; ( "bound_by_block_of_weeks_bps"
      , `Assoc (List.map (fun (k, b) -> string_of_int k, jf b) w.blocks) )
    ; "bound_from_seven_stretches_bps", opt w.grouped
    ]
;;

let tails_json (t : S.tails) =
  `Assoc
    [ "skewness", jf t.skew
    ; "johnson_t_by_session", jf t.johnson_day
    ; "johnson_t_by_week", jf t.johnson_week
    ; "both_johnson_t_above_critical", `Bool t.johnson_above
    ; "best_outcomes_to_drop_for_zero_bound", int_opt t.drop_best
    ; "one_more_event_that_takes_the_bound_to_zero_bps", opt t.one_more
    ; "unseen_3_in_n_loss_that_takes_the_mean_to_zero_bps", opt t.rare_loss
    ]
;;

let endpoint (s : S.study) =
  or_error
    (fun (r : S.registered) ->
       `Assoc
         [ "n", `Int r.n
         ; "mean_bps", jf r.mean
         ; "lcb95_bps", jf r.lcb
         ; "ucb95_bps", jf r.ucb
         ; "n_eff", jf r.n_eff
         ; "weeks", or_error weeks_json (S.weeks s.obs)
         ; "missing", missing_json (S.missing s)
         ; "tails", or_error tails_json (S.tails s.obs)
         ])
    (S.registered s.obs)
;;

let leverage_json (l : S.leverage) =
  `Assoc
    [ "beta_bps", jf l.beta
    ; "lcb95_bps", jf l.lcb
    ; "jackknife_lcb95_bps", opt l.jackknife
    ; ( "beta_without_one_week_bps"
      , match l.week_range with
        | Some (a, b) -> `List [ jf a; jf b ]
        | None -> `Null )
    ; "effective_weeks", jf l.effective_weeks
    ; "largest_week_share", jf l.top_week
    ; "highest_leverage_pairs_to_drop_for_zero_bound", int_opt l.drop_pairs
    ]
;;

let minute = 60_000

(* The matching bias has a signature: an earlier control's own pay falls, and S's pay before
   a close later control rises. *)
let legs_json (l : F.leg list) =
  let mean = function
    | [] -> `Null
    | xs -> jf (List.fold_left ( +. ) 0. xs /. float (List.length xs))
  in
  `Assoc
    (List.map
       (fun (name, keep) ->
          let l = List.filter keep l in
          ( name
          , `Assoc
              [ "n", `Int (List.length l)
              ; "s_net_bps", mean (List.map (fun (x : F.leg) -> x.s) l)
              ; "control_net_bps", mean (List.map (fun (x : F.leg) -> x.c) l)
              ] ))
       [ ( "earlier_under_1_min_clear"
         , fun (x : F.leg) -> x.side = `Earlier && x.clear_ms < minute )
       ; ("earlier_over_1_min_clear", fun x -> x.side = `Earlier && x.clear_ms >= minute)
       ; ("later_under_1_min_clear", fun x -> x.side = `Later && x.clear_ms < minute)
       ; ("later_over_1_min_clear", fun x -> x.side = `Later && x.clear_ms >= minute)
       ])
;;

(* The judge's own per-block comparisons, which no later price can choose, beside the caution
   on the three matched means. *)
let matching_json judge =
  let policy name =
    let found =
      match J.member "judged" judge with
      | `List l -> List.find_opt (fun f -> J.member "name" f = `String name) l
      | _ -> None
    in
    name, Option.fold ~none:`Null ~some:(J.member "detail") found
  in
  `Assoc
    [ ( "caution"
      , jstr
          "delta_b0, delta_b1 and delta_refilled use the nearest control, which later \
           prices help choose. With invented prices that go nowhere they still favoured \
           S. The size on real data is unknown. A bound above zero there is weak \
           evidence without the per-block comparisons." )
    ; policy "policy_vs_b0"
    ; policy "policy_vs_b1"
    ]
;;

let fields ~judge ~judge_sha256 study =
  let copy k = k, J.member k judge in
  [ "schema", jstr "mm-h1-sensitivity/1"
  ; ( "note"
    , jstr
        "Diagnostics beside the registered verdict, which stands. No gate or threshold \
         is set here." )
  ; "judge_sha256", jstr judge_sha256
  ; copy "manifest"
  ; ( "registered"
    , `Assoc [ copy "verdict"; copy "decided_by"; copy "judged"; copy "not_judged" ] )
  ; copy "coverage"
  ; copy "refusals"
  ]
  @
  match study with
  | Error l -> [ "withheld", `List (List.map jstr l) ]
  | Ok (t : F.study) ->
    [ ( "endpoints"
      , `Assoc
          [ "net_s", endpoint t.net_s
          ; "delta_b0", endpoint t.s_b0
          ; "delta_b1", endpoint t.s_b1
          ; "delta_refilled", endpoint t.s_r
          ] )
    ; "matching", matching_json judge
    ; "structural_beta", or_error leverage_json (S.leverage t.r_pairs)
    ; ( "matched_legs"
      , `Assoc
          [ "B0", legs_json t.legs_b0
          ; "B1", legs_json t.legs_b1
          ; "R", legs_json t.legs_r
          ] )
    ]
;;

(* Nested objects as an indented list: every number under its own name. *)
let markdown l =
  let b = Buffer.create 4096 in
  let words s = String.map (fun c -> if c = '_' then ' ' else c) s in
  let atom = function
    | `Null -> "none"
    | `Float x -> Printf.sprintf "%.3f" x
    | `String s -> s
    | x -> Yojson.Safe.to_string x
  in
  let rec item depth (k, v) =
    let pad = String.make (2 * depth) ' ' in
    match v with
    | `Assoc l ->
      Printf.bprintf b "%s- %s:\n" pad (words k);
      List.iter (item (depth + 1)) l
    | v -> Printf.bprintf b "%s- %s: %s\n" pad (words k) (atom v)
  in
  let get k = Option.value ~default:`Null (List.assoc_opt k l) in
  Printf.bprintf b "# H-1 sensitivity\n\n%s\n\n" (atom (get "note"));
  Printf.bprintf
    b
    "**Registered verdict: %s**\n"
    (atom (J.member "verdict" (get "registered")));
  List.iter
    (fun (k, title) ->
       match get k with
       | `Assoc l ->
         Printf.bprintf b "\n## %s\n\n" title;
         List.iter (item 0) l
       | `List l when l <> [] ->
         Printf.bprintf b "\n## %s\n\n" title;
         List.iter (fun x -> Printf.bprintf b "- %s\n" (atom x)) l
       | _ -> ())
    [ "withheld", "Withheld"
    ; "endpoints", "Endpoints"
    ; "matching", "How the controls were chosen"
    ; "structural_beta", "Adjusted regression"
    ; "matched_legs", "Matched legs"
    ];
  Buffer.contents b
;;

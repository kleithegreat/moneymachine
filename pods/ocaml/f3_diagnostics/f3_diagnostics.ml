(* Counts over F3 observations; see f3_diagnostics.mli. *)

module O = F3_observe
module S = F3_select
module G = F3_guard

type count = F3_select.count =
  { num : int
  ; den : int
  }

type summary =
  { scheduled : int
  ; checked : int
  ; decided : int
  ; stopped : (string * int) list
  ; executable : int
  ; abstained : int
  ; robust : int
  ; robust_books : int
  ; kinds : (string * int) list
  ; pairs_scheduled : int
  ; pairs_differing : int
  ; q_rank : count
  ; q_sign : count
  ; reversed_same_positions : int
  ; fixed_by_exposure : (float * int) list
  ; robust_with_exposure : (float * int) list
  ; reach_above_shock : int
  ; flow_over_assets : float list
  }

let tally xs =
  List.map
    (fun k -> k, List.length (List.filter (( = ) k) xs))
    (List.sort_uniq compare xs)
;;

let code line = List.hd (String.split_on_char '\t' line)

let reasons (t : O.t) =
  List.sort_uniq
    compare
    (match t.stage with
     | Decided _ -> []
     | Unreadable _ -> [ "unreadable" ]
     | Held hs -> List.map O.hold_code hs
     | Refused f ->
       List.map (fun g -> code (F3_pit.gap_to_tsv g)) f.gaps
       @ List.map (fun i -> code (F3_pit.issue_to_tsv i)) f.issues
       @ List.map F3_input.issue_code f.check_issues)
;;

let sum f xs = List.fold_left (fun a x -> a + f x) 0 xs
let add a b = { num = a.num + b.num; den = a.den + b.den }

let reach (s : O.scored) =
  List.fold_left
    (fun acc (l : F3_input.leg) ->
       let funds =
         List.map
           (fun (f : F3_input.checked_fund) ->
              { F3_reset.ticker = f.cf_ticker
              ; lev = f.cf_lev
              ; a0 = f.cf_net_assets.value
              ; beta0 = F3_input.beta0 s.checked f.cf_ticker
              })
           (F3_input.funds_of s.checked l.leg_underlying)
       in
       Float.max acc (S.zero_flow_reach ~r_a:l.r_a ~r_late:l.r_late funds))
    0.
    s.returns
;;

let summarize ~exposure_errors ts =
  let contract =
    match List.sort_uniq compare (List.map (fun (t : O.t) -> t.config.contract) ts) with
    | [ c ] -> Some c
    | [] -> None
    | _ -> invalid_arg "F3_diagnostics.summarize: more than one contract"
  in
  let decided =
    List.filter_map
      (fun (t : O.t) ->
         match t.stage, t.scored with
         | Decided d, Some s -> Some (d, s)
         | _ -> None)
      ts
  in
  let n p = List.length (List.filter p decided) in
  let executable =
    List.filter (fun ((d : S.decision), _) -> S.executable_disagreement d) decided
  in
  let fixed error ~flow_box ((d : S.decision), (s : O.scored)) =
    S.invariant_within d.contract s.markets s.legs ~radius:(fun u ->
      let exposure = O.exposure_radius s ~error u in
      if flow_box
      then
        G.add
          exposure
          (F3_stress.stress_radius_guarded
             (List.find (fun l -> F3_stress.underlying l = u) s.legs))
      else exposure)
  in
  let per_error f = List.map (fun e -> e, f e) exposure_errors in
  let different f (d, _) =
    match (d : S.decision).disagreement with
    | Same_positions -> None
    | Different x -> Some (f x.kind x.differing_pairs)
  in
  { scheduled = List.length ts
  ; checked = List.length (List.filter (fun (t : O.t) -> t.inputs <> None) ts)
  ; decided = List.length decided
  ; stopped = tally (List.concat_map reasons ts)
  ; executable = List.length executable
  ; abstained = n (fun (d, _) -> S.abstention_disagreement d)
  ; robust = n (fun (d, _) -> S.robust_disagreement d)
  ; robust_books =
      n (fun (d, _) ->
        d.robust
        &&
        match d.structural_ranked with
        | Trade _ -> true
        | Flat _ -> false)
  ; kinds = tally (List.filter_map (different (fun k _ -> S.kind_code k)) executable)
  ; pairs_scheduled =
      List.length ts
      * Option.fold ~none:0 ~some:(fun (c : S.contract) -> c.pairs) contract
  ; pairs_differing =
      List.fold_left ( + ) 0 (List.filter_map (different (fun _ p -> p)) executable)
  ; q_rank =
      List.fold_left
        (fun a (_, (s : O.scored)) -> add a (S.rank_counts s.legs))
        { num = 0; den = 0 }
        decided
  ; q_sign =
      List.fold_left
        (fun a (_, (s : O.scored)) -> add a (S.sign_counts s.legs))
        { num = 0; den = 0 }
        decided
  ; reversed_same_positions =
      n (fun (d, s) -> d.disagreement = Same_positions && (S.rank_counts s.legs).num > 0)
  ; fixed_by_exposure =
      per_error (fun e -> sum Bool.to_int (List.map (fixed e ~flow_box:false) decided))
  ; robust_with_exposure =
      per_error (fun e -> sum Bool.to_int (List.map (fixed e ~flow_box:true) executable))
  ; reach_above_shock = n (fun (_, s) -> reach s > F3_reset.shock_fraction)
  ; flow_over_assets =
      List.sort
        Float.compare
        (List.concat_map
           (fun (_, (s : O.scored)) ->
              List.map
                (fun (t, (i : F3_reset.innovation)) ->
                   Float.abs i.df /. F3_input.net_assets s.checked t)
                s.innovations)
           decided)
  }
;;

let quantile xs q =
  match List.length xs with
  | 0 -> nan
  | n ->
    let k = int_of_float (Float.ceil (q *. float_of_int n)) in
    List.nth xs (max 0 (min (n - 1) (k - 1)))
;;

let pnl_bp ~cost_bp (c : S.contract) markets ~returns positions =
  let held = List.filter (fun (_, q) -> q <> 0) positions in
  let gross =
    List.fold_left
      (fun a (u, q) ->
         let m = List.find (fun (m : S.market) -> m.m_underlying = u) markets in
         a +. (float_of_int q *. m.price *. List.assoc u returns))
      0.
      held
  in
  (1e4 *. gross /. c.leg_usd) -. (cost_bp *. float_of_int (List.length held) /. 2.)
;;

let to_json s =
  let i n = `Int n in
  let count c = `Assoc [ "num", i c.num; "den", i c.den ] in
  let table xs = `Assoc (List.map (fun (k, n) -> k, i n) xs) in
  let by_error xs =
    `List (List.map (fun (e, n) -> `Assoc [ "error", `Float e; "sessions", i n ]) xs)
  in
  let q p =
    let v = quantile s.flow_over_assets p in
    if Float.is_nan v then `Null else `Float v
  in
  `Assoc
    [ "scheduled", i s.scheduled
    ; "checked", i s.checked
    ; "decided", i s.decided
    ; "stopped", table s.stopped
    ; "executable_disagreements", i s.executable
    ; "disagreements_from_abstaining", i s.abstained
    ; "robust_disagreements", i s.robust
    ; "robust_books", i s.robust_books
    ; "kinds", table s.kinds
    ; "pairs_scheduled", i s.pairs_scheduled
    ; "pairs_differing", i s.pairs_differing
    ; "q_rank", count s.q_rank
    ; "q_sign", count s.q_sign
    ; "rank_reversal_same_positions", i s.reversed_same_positions
    ; "book_fixed_under_exposure_error", by_error s.fixed_by_exposure
    ; "robust_with_exposure_error", by_error s.robust_with_exposure
    ; "zero_flow_reach_above_one_percent", i s.reach_above_shock
    ; "flow_over_assets_median", q 0.5
    ; "flow_over_assets_p90", q 0.9
    ]
;;

(* Independent AP-flow stress certificate; see f3_stress.mli for the contract.
   Invariants kept here: only comparisons named by a selection contract are
   evaluated; a worst-case gap counts as surviving only when it exceeds its own
      floating-point error bound; a rank disagreement needs both a strict naive
   rank change and a surviving structural gap; execution additionally needs a
   frozen selector with differing positions and every comparison surviving. *)

type provenance =
  | Checked
  | Synthetic

(* [scale] bounds the sum of absolute values of every summand behind
   [ds] and [j] (normalized by ADV); [terms] counts those summands. Both feed
   the error bound in [guard_of]. [naive_scale] does the same for [naive]. *)
type scored =
  { s_underlying : string
  ; s_provenance : provenance
  ; ds : float
  ; j : float
  ; naive : (float * float) option (* score, scale *)
  ; scale : float
  ; terms : int
  }

let underlying s = s.s_underlying
let provenance (s : scored) = s.s_provenance
let delta_s s = s.ds
let stress_radius s = s.j
let naive s = Option.map fst s.naive
let finite = Float.is_finite

(* Rounding bound for a sum of [n] products, each with at most 16 rounded
   multiplications, divisions or decimal-to-binary input conversions:
   |fl(x) - x| <= gamma_m * S with m = n + 16 and gamma_m = m u / (1 - m u)
   <= m * epsilon_float while m u <= 1/2 (u = epsilon_float / 2). The factor 2
   absorbs the rounding of [S] itself and of the final subtractions. This is a
   property of the arithmetic, not a research threshold. *)
let guard_of ~terms ~scale = 2. *. float_of_int (terms + 16) *. epsilon_float *. scale
let sum_by xs g = List.fold_left (fun acc x -> acc +. g x) 0. xs

let of_checked c (leg : F3_input.leg) =
  let u = leg.leg_underlying in
  let ds = F3_input.delta_s c u ~r_a:leg.r_a ~r_late:leg.r_late in
  let j = F3_input.stress_radius c u in
  let funds = List.filter (fun e -> e.F3_input.underlying = u) F3_input.frozen_roster in
  (* F3_input hides net assets, so bound sum A0 |beta0 (L - 1)| / ADV through
     J = 0.01 sum |L| A0 / ADV: each fund's |beta0 (L - 1)| <= rho |L| with rho
     the largest ratio over the underlying's funds. *)
  let rho =
    List.fold_left
      (fun acc (e : F3_input.roster_entry) ->
         let b = F3_input.beta0 c e.ticker in
         Float.max acc (Float.abs (b *. (e.lev -. 1.)) /. Float.abs e.lev))
      0.
      funds
  in
  let reset_scale =
    100. *. j *. rho *. Float.abs (1. +. leg.r_a) *. Float.abs leg.r_late
  in
  let n = List.length funds in
  { s_underlying = u
  ; s_provenance = Checked
  ; ds
  ; j
  ; naive = None
  ; scale = reset_scale +. j
  ; terms = 2 * n
  }
;;

let synthetic ~underlying ~adv ~r_a ~r_late ?(innov = []) (funds : F3_reset.fund list) =
  let bad msg = invalid_arg ("F3_stress.synthetic: " ^ msg) in
  if funds = [] then bad "no funds";
  if not (finite adv && adv > 0.) then bad "ADV must be positive and finite";
  if not (finite r_a && finite r_late) then bad "non-finite return";
  let tickers = List.map (fun (f : F3_reset.fund) -> f.ticker) funds in
  if List.length (List.sort_uniq compare tickers) <> List.length tickers
  then bad "duplicate ticker";
  List.iter
    (fun (f : F3_reset.fund) ->
       if not (finite f.a0 && f.a0 > 0.) then bad ("net assets of " ^ f.ticker);
       if not (finite f.lev && finite f.beta0) then bad ("leverage of " ^ f.ticker))
    funds;
  List.iter
    (fun (t, (i : F3_reset.innovation)) ->
       if not (List.mem t tickers) then bad ("innovation for unknown ticker " ^ t);
       if not (finite i.dm && finite i.df && finite i.dk)
       then bad ("non-finite innovation for " ^ t))
    innov;
  let innov_of (f : F3_reset.fund) =
    match List.filter (fun (t, _) -> t = f.ticker) innov with
    | [] -> F3_reset.no_innovation
    | [ (_, i) ] -> i
    | _ -> bad ("duplicate innovation for " ^ f.ticker)
  in
  let ds = F3_reset.delta_s ~adv ~r_a ~r_late ~innov:innov_of funds in
  let j = F3_reset.stress_radius ~adv funds in
  let naive = F3_reset.naive ~adv ~r_late funds in
  let reset_abs =
    sum_by funds (fun f ->
      let i = innov_of f in
      Float.abs (f.a0 *. f.beta0 *. (f.lev -. 1.) *. (1. +. r_a) *. r_late)
      +. Float.abs (f.lev *. i.dm)
      +. Float.abs (f.lev *. i.df)
      +. Float.abs i.dk)
    /. adv
  in
  let naive_scale =
    sum_by funds (fun f -> Float.abs (f.a0 *. f.lev *. (f.lev -. 1.) *. r_late)) /. adv
  in
  { s_underlying = underlying
  ; s_provenance = Synthetic
  ; ds
  ; j
  ; naive = Some (naive, naive_scale)
  ; scale = reset_abs +. j
  ; terms = 5 * List.length funds
  }
;;

type comparison =
  { above : string
  ; below : string
  }

type positions = (string * int) list

type position_pair =
  { naive_positions : positions
  ; structural_positions : positions
  }

type selection =
  { selector : string
  ; frozen : bool
  ; comparisons : comparison list
  ; positions : position_pair option
  }

type unresolved =
  | Missing_selector
  | Empty_selection of string

type issue =
  | Duplicate_leg of string
  | Unknown_leg of string
  | Self_comparison of string
  | Duplicate_comparison of comparison
  | Contradictory_comparison of comparison
  | Blank_selector
  | Duplicate_position of string

type verdict =
  | Survives
  | Within_guard
  | Fails

type rank_change =
  | Rank_change
  | No_rank_change
  | Naive_tie
  | Naive_unavailable

type outcome =
  { comparison : comparison
  ; separation : float
  ; radius : float
  ; worst_gap : float
  ; guard : float
  ; verdict : verdict
  ; rank_change : rank_change
  ; rank_disagreement : bool
  }

type status =
  | Unresolved of unresolved
  | Invalid of issue list
  | Evaluated of outcome list

type execution_reason =
  | No_selector
  | Selector_not_frozen
  | No_positions
  | Identical_positions
  | Comparisons_unevaluated
  | Comparison_not_surviving of comparison

type execution =
  | Executable
  | Not_executable of execution_reason list
  | Execution_unresolved of execution_reason list

type certificate =
  { status : status
  ; execution : execution
  ; provenance : provenance
  ; notes : string list
  }

(* ---- Rendering ---- *)

let verdict_code = function
  | Survives -> "survives"
  | Within_guard -> "within_guard"
  | Fails -> "fails"
;;

let rank_change_code = function
  | Rank_change -> "rank_change"
  | No_rank_change -> "no_rank_change"
  | Naive_tie -> "naive_tie"
  | Naive_unavailable -> "naive_unavailable"
;;

let clean s = String.map (fun c -> if c = '\t' || c = '\n' || c = '\r' then ' ' else c) s
let pair c = clean c.above ^ "\t" ^ clean c.below

let issue_to_tsv = function
  | Duplicate_leg u -> "duplicate_leg\t" ^ clean u
  | Unknown_leg u -> "unknown_leg\t" ^ clean u
  | Self_comparison u -> "self_comparison\t" ^ clean u
  | Duplicate_comparison c -> "duplicate_comparison\t" ^ pair c
  | Contradictory_comparison c -> "contradictory_comparison\t" ^ pair c
  | Blank_selector -> "blank_selector"
  | Duplicate_position u -> "duplicate_position\t" ^ clean u
;;

let unresolved_to_tsv = function
  | Missing_selector -> "missing_selector"
  | Empty_selection s -> "empty_selection\t" ^ clean s
;;

let g = Printf.sprintf "%.17g"

let outcome_to_tsv o =
  String.concat
    "\t"
    [ pair o.comparison
    ; verdict_code o.verdict
    ; rank_change_code o.rank_change
    ; string_of_bool o.rank_disagreement
    ; g o.worst_gap
    ; g o.guard
    ]
;;

(* ---- Certificate ---- *)

let classify ~gap ~guard =
  if not (finite gap && finite guard)
  then Within_guard (* fail closed; unreachable for validated legs *)
  else if gap > guard
  then Survives
  else if gap < -.guard
  then Fails
  else Within_guard
;;

let evaluate legs c =
  let leg u = List.find (fun s -> s.s_underlying = u) legs in
  let a = leg c.above
  and b = leg c.below in
  let separation = a.ds -. b.ds
  and radius = a.j +. b.j in
  let worst_gap = separation -. radius in
  let guard = guard_of ~terms:(a.terms + b.terms) ~scale:(a.scale +. b.scale) in
  let verdict = classify ~gap:worst_gap ~guard in
  let rank_change =
    match a.naive, b.naive with
    | Some (na, sa), Some (nb, sb) ->
      let ng = guard_of ~terms:(a.terms + b.terms) ~scale:(sa +. sb) in
      (match classify ~gap:(na -. nb) ~guard:ng with
       | Fails -> Rank_change
       | Survives -> No_rank_change
       | Within_guard -> Naive_tie)
    | _ -> Naive_unavailable
  in
  { comparison = c
  ; separation
  ; radius
  ; worst_gap
  ; guard
  ; verdict
  ; rank_change
  ; rank_disagreement = verdict = Survives && rank_change = Rank_change
  }
;;

let issues sel legs =
  let found = ref [] in
  let add i = found := i :: !found in
  if String.trim sel.selector = "" then add Blank_selector;
  let names = List.map underlying legs in
  List.iter
    (fun u -> if List.length (List.filter (( = ) u) names) > 1 then add (Duplicate_leg u))
    (List.sort_uniq compare names);
  List.iteri
    (fun k c ->
       if c.above = c.below then add (Self_comparison c.above);
       List.iter
         (fun u -> if not (List.mem u names) then add (Unknown_leg u))
         [ c.above; c.below ];
       List.iteri
         (fun k' c' ->
            if k' < k && c' = c then add (Duplicate_comparison c);
            if k' < k && c'.above = c.below && c'.below = c.above && c.above <> c.below
            then add (Contradictory_comparison c))
         sel.comparisons)
    sel.comparisons;
  Option.iter
    (fun p ->
       List.iter
         (fun side ->
            let us = List.map fst side in
            List.iter
              (fun u ->
                 if List.length (List.filter (( = ) u) us) > 1
                 then add (Duplicate_position u))
              (List.sort_uniq compare us))
         [ p.naive_positions; p.structural_positions ])
    sel.positions;
  List.sort_uniq (fun x y -> compare (issue_to_tsv x) (issue_to_tsv y)) !found
;;

let notes_for legs =
  let checked = List.exists (fun s -> s.s_provenance = Checked) legs in
  let synthetic = List.exists (fun s -> s.s_provenance = Synthetic) legs in
  List.concat
    [ (if synthetic then [ "synthetic legs: not evidence of a real pass" ] else [])
    ; (if checked
       then
         [ "checked legs carry no AP-flow innovations (F3_input.delta_s contract)"
         ; "checked legs have no naive score: rank change not assessed"
         ]
       else [])
    ]
;;

(* Positions as maps: an absent underlying and an explicit zero are the same. *)
let normalize side = List.sort compare (List.filter (fun (_, q) -> q <> 0) side)

(* Unresolved reasons dominate: a decided "not executable" needs a frozen
   selector with positions, so nothing is claimed about an unfrozen one. *)
let execution_of sel status =
  match sel with
  | None -> Execution_unresolved [ No_selector ]
  | Some sel ->
    let unresolved =
      List.concat
        [ (if sel.frozen then [] else [ Selector_not_frozen ])
        ; (if sel.positions = None then [ No_positions ] else [])
        ; (match status with
           | Evaluated _ -> []
           | Unresolved _ | Invalid _ -> [ Comparisons_unevaluated ])
        ]
    in
    if unresolved <> []
    then Execution_unresolved unresolved
    else (
      let identical =
        match sel.positions with
        | Some p -> normalize p.naive_positions = normalize p.structural_positions
        | None -> false
      in
      let failing =
        match status with
        | Evaluated os ->
          List.filter_map
            (fun o ->
               if o.verdict = Survives
               then None
               else Some (Comparison_not_surviving o.comparison))
            os
        | Unresolved _ | Invalid _ -> []
      in
      match (if identical then [ Identical_positions ] else []) @ failing with
      | [] -> Executable
      | rs -> Not_executable rs)
;;

let certify sel legs =
  (* Checked only when every leg is: an empty or mixed list never claims it. *)
  let provenance =
    if legs <> [] && List.for_all (fun s -> s.s_provenance = Checked) legs
    then Checked
    else Synthetic
  in
  let status =
    match sel with
    | None -> Unresolved Missing_selector
    | Some sel ->
      (match issues sel legs with
       | _ :: _ as is -> Invalid is
       | [] ->
         if sel.comparisons = []
         then Unresolved (Empty_selection sel.selector)
         else Evaluated (List.map (evaluate legs) sel.comparisons))
  in
  { status; execution = execution_of sel status; provenance; notes = notes_for legs }
;;

let all_survive c =
  match c.status with
  | Evaluated os -> List.for_all (fun o -> o.verdict = Survives) os
  | Unresolved _ | Invalid _ -> false
;;

let rank_disagreements c =
  match c.status with
  | Evaluated os -> List.length (List.filter (fun o -> o.rank_disagreement) os)
  | Unresolved _ | Invalid _ -> 0
;;

let execution_reason_to_tsv = function
  | No_selector -> "no_selector"
  | Selector_not_frozen -> "selector_not_frozen"
  | No_positions -> "no_positions"
  | Identical_positions -> "identical_positions"
  | Comparisons_unevaluated -> "comparisons_unevaluated"
  | Comparison_not_surviving c ->
    "comparison_not_surviving:" ^ clean c.above ^ ">" ^ clean c.below
;;

let execution_to_tsv e =
  let with_reasons head rs =
    String.concat "\t" (head :: List.map execution_reason_to_tsv rs)
  in
  match e with
  | Executable -> "executable"
  | Not_executable rs -> with_reasons "not_executable" rs
  | Execution_unresolved rs -> with_reasons "execution_unresolved" rs
;;

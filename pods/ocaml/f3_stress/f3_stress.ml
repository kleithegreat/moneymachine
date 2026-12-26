(* Independent AP-flow stress certificate; see f3_stress.mli for the contract.
   Invariants kept here: only comparisons named by a selection contract are
   evaluated; a worst-case gap counts as surviving only when the shared
   F3_guard bound excludes zero; a rank disagreement needs both a strict naive
   rank change and a surviving structural gap; execution additionally needs a
   frozen selector with differing positions and every comparison surviving. *)

module G = F3_guard

type provenance =
  | Checked
  | Synthetic

type known =
  { first : F3_input.instant
  ; late : F3_input.instant
  }

type timing =
  | In_time (* or synthetic, which has no clock *)
  | Untimed
  | Late

(* Scores carry their F3_guard rounding bound; comparisons use only those. *)
type scored =
  { s_underlying : string
  ; s_provenance : provenance
  ; ds : G.t
  ; j : G.t
  ; naive : G.t
  ; s_adv : float
  ; timing : timing
  ; innovations : bool (* any non-zero innovation was applied *)
  }

let underlying s = s.s_underlying
let provenance (s : scored) = s.s_provenance
let delta_s s = s.ds.value
let stress_radius s = s.j.value
let naive s = s.naive.value
let delta_s_guarded s = s.ds
let stress_radius_guarded s = s.j
let naive_guarded s = s.naive
let dollar_adv s = s.s_adv
let zero_name = "(zero)"

let zero p =
  let o = G.exact 0. in
  { s_underlying = zero_name
  ; s_provenance = p
  ; ds = o
  ; j = o
  ; naive = o
  ; s_adv = 0.
  ; timing = In_time
  ; innovations = false
  }
;;

let is_zero s = s.s_underlying = zero_name
let finite = Float.is_finite
let nonzero (i : F3_reset.innovation) = i.dm <> 0. || i.df <> 0. || i.dk <> 0.

(* Shared innovation checks: every ticker belongs to [tickers], appears once
   and carries finite amounts. Returns the per-ticker lookup. *)
let innovation_lookup ~who ~tickers innov =
  let bad msg = invalid_arg ("F3_stress." ^ who ^ ": " ^ msg) in
  List.iter
    (fun (t, (i : F3_reset.innovation)) ->
       if not (List.mem t tickers) then bad ("innovation for unknown ticker " ^ t);
       if not (finite i.dm && finite i.df && finite i.dk)
       then bad ("non-finite innovation for " ^ t))
    innov;
  fun t ->
    match List.filter (fun (t', _) -> t' = t) innov with
    | [] -> F3_reset.no_innovation
    | [ (_, i) ] -> i
    | _ -> bad ("duplicate innovation for " ^ t)
;;

(* L (dM + dF) - dK for one fund, inputs treated as decimal conversions. *)
let innovation_term ~lev (i : F3_reset.innovation) =
  G.sub (G.mul (G.exact lev) (G.add (G.input i.dm) (G.input i.df))) (G.input i.dk)
;;

let of_checked ?known c ?(innov = []) (leg : F3_input.leg) =
  let u = leg.leg_underlying in
  let funds = F3_input.funds_of c u in
  let tickers = List.map (fun (f : F3_input.checked_fund) -> f.cf_ticker) funds in
  let lookup = innovation_lookup ~who:"of_checked" ~tickers innov in
  List.iter (fun t -> ignore (lookup t)) tickers;
  let base = F3_input.delta_s_guarded c u ~r_a:leg.r_a ~r_late:leg.r_late in
  let adv = (F3_input.adv_of c u).ca_dollar_adv in
  let applied = List.exists (fun t -> nonzero (lookup t)) tickers in
  (* dS = reset part (F3_input, unchanged) + sum (L (dM + dF) - dK) / ADV. *)
  let ds =
    if applied
    then
      G.add
        base
        (G.div
           (G.sum
              (List.map
                 (fun (f : F3_input.checked_fund) ->
                    innovation_term ~lev:f.cf_lev (lookup f.cf_ticker))
                 funds))
           adv)
    else base
  in
  let d = F3_input.decision_of c in
  { s_underlying = u
  ; s_provenance = Checked
  ; timing =
      (match known with
       | None -> Untimed
       | Some k ->
         if k.first <= d.at && k.late <= F3_input.second_mark d then In_time else Late)
  ; ds
  ; j = F3_input.stress_radius_guarded c u
  ; naive = F3_input.naive_guarded c u ~r_late:leg.r_late
  ; s_adv = adv.value
  ; innovations = applied
  }
;;

let synthetic ~underlying ~adv ~r_a ~r_late ?(innov = []) (funds : F3_reset.fund list) =
  let bad msg = invalid_arg ("F3_stress.synthetic: " ^ msg) in
  if underlying = zero_name then bad "reserved name";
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
  let lookup = innovation_lookup ~who:"synthetic" ~tickers innov in
  List.iter (fun t -> ignore (lookup t)) tickers;
  let adv_g = G.input adv
  and one_plus_ra = G.add (G.exact 1.) (G.input r_a)
  and rl = G.input r_late in
  let lev1 (f : F3_reset.fund) = G.sub (G.exact f.lev) (G.exact 1.) in
  (* Same operations, in the same order, as F3_reset.delta_s / naive /
     stress_radius, so [.value] matches the float functions. *)
  let ds =
    G.div
      (G.sum
         (List.map
            (fun (f : F3_reset.fund) ->
               G.sub
                 (G.add
                    (G.mul
                       (G.mul
                          (G.mul (G.mul (G.input f.a0) (G.input f.beta0)) (lev1 f))
                          one_plus_ra)
                       rl)
                    (G.mul
                       (G.exact f.lev)
                       (G.add
                          (G.input (lookup f.ticker).dm)
                          (G.input (lookup f.ticker).df))))
                 (G.input (lookup f.ticker).dk))
            funds))
      adv_g
  in
  let naive =
    G.div
      (G.sum
         (List.map
            (fun (f : F3_reset.fund) ->
               G.mul (G.mul (G.mul (G.input f.a0) (G.exact f.lev)) (lev1 f)) rl)
            funds))
      adv_g
  in
  let j =
    G.div
      (G.mul
         (G.input F3_reset.shock_fraction)
         (G.sum
            (List.map
               (fun (f : F3_reset.fund) ->
                  G.mul (G.exact (Float.abs f.lev)) (G.input f.a0))
               funds)))
      adv_g
  in
  { s_underlying = underlying
  ; s_provenance = Synthetic
  ; ds
  ; j
  ; naive
  ; s_adv = adv
  ; timing = In_time
  ; innovations = List.exists (fun t -> nonzero (lookup t)) tickers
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
  | Input_refused of string list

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
  | Returns_untimed of string
  | Returns_late of string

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
  | Input_refused is -> String.concat "\t" ("input_refused" :: List.map clean is)
;;

let g = Printf.sprintf "%.17g"

let provenance_code = function
  | Checked -> "checked"
  | Synthetic -> "synthetic"
;;

(* Every report-level rendering of a verdict or an execution carries its
   provenance in the same field, so "executable" or "survives" can never be
   printed without "[synthetic]" or "[checked]" beside it. *)
let with_provenance p head = head ^ " [" ^ provenance_code p ^ "]"

let outcome_to_tsv p o =
  String.concat
    "\t"
    [ pair o.comparison
    ; with_provenance p (verdict_code o.verdict)
    ; rank_change_code o.rank_change
    ; string_of_bool o.rank_disagreement
    ; g o.worst_gap
    ; g o.guard
    ]
;;

(* ---- Certificate ---- *)

let verdict_of (x : G.t) =
  match G.sign x with
  | G.Positive -> Survives
  | G.Negative -> Fails
  | G.Within_guard -> Within_guard
;;

let evaluate legs c =
  let leg u = List.find (fun s -> s.s_underlying = u) legs in
  let a = leg c.above
  and b = leg c.below in
  let separation = G.sub a.ds b.ds
  and radius = G.add a.j b.j in
  let gap = G.sub separation radius in
  let verdict = verdict_of gap in
  let rank_change =
    match verdict_of (G.sub a.naive b.naive) with
    | Fails -> Rank_change
    | Survives -> No_rank_change
    | Within_guard -> Naive_tie
  in
  { comparison = c
  ; separation = separation.value
  ; radius = radius.value
  ; worst_gap = gap.value
  ; guard = gap.err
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
            then
              (* Name the pair canonically, so the report does not depend
                 on which of the two comes first in the contract. *)
              add
                (Contradictory_comparison
                   (min (c.above, c.below) (c'.above, c'.below)
                    |> fun (above, below) -> { above; below })))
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
  let synthetic = List.exists (fun s -> s.s_provenance = Synthetic) legs in
  let bare_checked =
    List.exists
      (fun s -> s.s_provenance = Checked && (not s.innovations) && not (is_zero s))
      legs
  in
  List.concat
    [ (if synthetic then [ "synthetic legs: not evidence of a real pass" ] else [])
    ; (if bare_checked
       then [ "checked legs scored without any non-zero AP-flow innovation" ]
       else [])
    ]
;;

(* Positions as maps: an absent underlying and an explicit zero are the same. *)
let normalize side = List.sort compare (List.filter (fun (_, q) -> q <> 0) side)

(* Unresolved reasons dominate: a decided "not executable" needs a frozen
   selector with positions, so nothing is claimed about an unfrozen one. *)
let execution_of sel legs status =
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
        ; List.sort
            compare
            (List.filter_map
               (fun s ->
                  match s.timing with
                  | In_time -> None
                  | Untimed -> Some (Returns_untimed s.s_underlying)
                  | Late -> Some (Returns_late s.s_underlying))
               legs)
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
  (* Checked only when every leg is: an empty or mixed list never claims it, nor
     does the zero reference alone, which carries no input. *)
  let provenance =
    if
      List.exists (fun s -> not (is_zero s)) legs
      && List.for_all (fun s -> s.s_provenance = Checked) legs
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
  { status; execution = execution_of sel legs status; provenance; notes = notes_for legs }
;;

let certify_check sel input builders =
  match input with
  | Ok c -> certify sel (List.map (fun build -> build c) builders)
  | Error issues ->
    let status = Unresolved (Input_refused (List.map F3_input.issue_to_tsv issues)) in
    { status
    ; execution = execution_of sel [] status
    ; provenance = Synthetic
    ; notes = [ "checked input refused: no leg scored" ]
    }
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
  | Returns_untimed u -> "returns_untimed:" ^ clean u
  | Returns_late u -> "returns_late:" ^ clean u
;;

let execution_to_tsv p e =
  let with_reasons head rs =
    String.concat "\t" (with_provenance p head :: List.map execution_reason_to_tsv rs)
  in
  match e with
  | Executable -> with_provenance p "executable"
  | Not_executable rs -> with_reasons "not_executable" rs
  | Execution_unresolved rs -> with_reasons "execution_unresolved" rs
;;

let certificate_execution_to_tsv c = execution_to_tsv c.provenance c.execution

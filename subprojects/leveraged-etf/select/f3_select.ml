(* F3 position selectors; see f3_select.mli. Invariants: one rule on two score
   sets; every ordering that fixes a book is strict under F3_guard; [required]
   is the set of structural comparisons whose survival fixes the book over the
   whole shock box. *)

module G = F3_guard

type rule =
  | Opposing_signs
  | Rank_extremes

type infeasible_leg =
  | Substitute
  | Stand_aside

type abstention =
  | Always_trade
  | Flat_unless_robust

type contract =
  { name : string
  ; rule : rule
  ; pairs : int
  ; infeasible : infeasible_leg
  ; abstention : abstention
  ; leg_usd : float
  ; max_participation : float option
  ; frozen : bool
  }

let positive v = Float.is_finite v && v > 0.

let contract
      ~name
      ~rule
      ~pairs
      ~infeasible
      ~abstention
      ~leg_usd
      ~max_participation
      ~frozen
  =
  if String.trim name = ""
  then Error "blank contract name"
  else if pairs < 1
  then Error "pairs must be at least 1"
  else if not (positive leg_usd)
  then Error "leg_usd must be finite and positive"
  else if not (Option.fold ~none:true ~some:positive max_participation)
  then Error "max_participation must be finite and positive"
  else
    Ok { name; rule; pairs; infeasible; abstention; leg_usd; max_participation; frozen }
;;

type permission =
  | Allowed
  | Refused of string
  | Unknown of string

type market =
  { m_underlying : string
  ; price : float
  ; dollar_adv : float
  ; buy : permission
  ; sell_short : permission
  }

type book =
  { longs : string list
  ; shorts : string list
  }

type flat_reason =
  | No_opposing_signs
  | Too_few_names
  | Overlapping_sides
  | Leg_not_executable of string list
  | Not_shock_robust

type choice =
  | Trade of book
  | Flat of flat_reason

type view =
  | Naive
  | Structural

type hold =
  | Unknown_permission of
      { underlying : string
      ; side : string
      ; detail : string
      }
  | Tied of
      { view : view
      ; chosen : string
      ; other : string
      }
  | Bad_market of string

type kind =
  | Opposite_side
  | Different_names
  | Structural_flat
  | Naive_flat

type disagreement =
  | Same_positions
  | Different of
      { kind : kind
      ; differing : string list
      ; differing_pairs : int
      }

type decision =
  { contract : contract
  ; naive : choice
  ; structural : choice
  ; structural_ranked : choice
  ; required : F3_stress.comparison list
  ; robust : bool
  ; positions : F3_stress.position_pair
  ; disagreement : disagreement
  ; selection : F3_stress.selection
  ; certificate : F3_stress.certificate
  }

(* {2 Rendering} *)

let rule_code = function
  | Opposing_signs -> "opposing_signs"
  | Rank_extremes -> "rank_extremes"
;;

let infeasible_code = function
  | Substitute -> "substitute"
  | Stand_aside -> "stand_aside"
;;

let abstention_code = function
  | Always_trade -> "always_trade"
  | Flat_unless_robust -> "flat_unless_robust"
;;

let view_code = function
  | Naive -> "naive"
  | Structural -> "structural"
;;

let kind_code = function
  | Opposite_side -> "opposite_side"
  | Different_names -> "different_names"
  | Structural_flat -> "structural_flat"
  | Naive_flat -> "naive_flat"
;;

let flat_code = function
  | No_opposing_signs -> "no_opposing_signs"
  | Too_few_names -> "too_few_names"
  | Overlapping_sides -> "overlapping_sides"
  | Leg_not_executable _ -> "leg_not_executable"
  | Not_shock_robust -> "not_shock_robust"
;;

let hold_code = function
  | Unknown_permission _ -> "unknown_permission"
  | Tied _ -> "tied"
  | Bad_market _ -> "bad_market"
;;

let clean s = String.map (fun c -> if c = '\t' || c = '\n' || c = '\r' then ' ' else c) s

let hold_to_tsv h =
  let subject, detail =
    match h with
    | Unknown_permission { underlying; side; detail } -> underlying, side ^ " " ^ detail
    | Tied { view; chosen; other } -> chosen, view_code view ^ " tie with " ^ other
    | Bad_market m -> "market", m
  in
  String.concat "\t" [ hold_code h; clean subject; clean detail ]
;;

let choice_to_string = function
  | Trade b ->
    Printf.sprintf
      "trade L=%s S=%s"
      (String.concat "," b.longs)
      (String.concat "," b.shorts)
  | Flat (Leg_not_executable us) -> "flat leg_not_executable " ^ String.concat "," us
  | Flat r -> "flat " ^ flat_code r
;;

(* {2 Candidates}

   [ranked_*] are the names each side ranks; under [Stand_aside] that is every
   name, and [barred_*] lists those the book may not hold. *)

type candidates =
  { ranked_long : string list
  ; ranked_short : string list
  ; barred_long : string list
  ; barred_short : string list
  }

let shares c m = int_of_float (Float.floor (c.leg_usd /. m.price))

let allowed c m = function
  | Unknown _ | Refused _ -> false
  | Allowed ->
    shares c m >= 1
    &&
      (match c.max_participation with
      | None -> true
      | Some limit -> c.leg_usd /. m.dollar_adv <= limit)
;;

let candidates c markets =
  let names = List.map (fun m -> m.m_underlying) markets in
  let pick side =
    List.filter_map
      (fun m -> if allowed c m (side m) then Some m.m_underlying else None)
      markets
  in
  let l = pick (fun m -> m.buy)
  and s = pick (fun m -> m.sell_short) in
  match c.infeasible with
  | Substitute ->
    { ranked_long = l; ranked_short = s; barred_long = []; barred_short = [] }
  | Stand_aside ->
    let minus xs = List.filter (fun u -> not (List.mem u xs)) names in
    { ranked_long = names
    ; ranked_short = names
    ; barred_long = minus l
    ; barred_short = minus s
    }
;;

(* {2 One rule on one score set} *)

let minus xs ys = List.filter (fun x -> not (List.mem x ys)) xs

(* The [n] best names by [before] (a strict guarded order), and every boundary
   pair the bound cannot separate. Sorting uses the float value with the name
   as a last key only to be deterministic: a boundary decided by that key is
   always reported as a tie. *)
let take view score before n names =
  let sorted =
    List.sort
      (fun a b ->
         let x = (score a : G.t)
         and y = score b in
         if before x y
         then -1
         else if before y x
         then 1
         else compare (x.value, a) (y.value, b))
      names
  in
  let rec split k acc = function
    | x :: tl when k > 0 -> split (k - 1) (x :: acc) tl
    | rest -> List.rev acc, rest
  in
  let chosen, rest = split n [] sorted in
  let ties =
    List.concat_map
      (fun c ->
         List.filter_map
           (fun o ->
              if before (score c) (score o)
              then None
              else Some (Tied { view; chosen = c; other = o }))
           rest)
      chosen
  in
  chosen, ties
;;

type raw =
  { chosen : book
  ; flat : flat_reason option
  }

let rank_rule c view score cand =
  let high a b = G.greater a b
  and low a b = G.greater b a in
  let sign u = G.sign (score u) in
  match c.rule with
  | Opposing_signs ->
    let p = List.filter (fun u -> sign u = G.Positive) cand.ranked_long
    and n = List.filter (fun u -> sign u = G.Negative) cand.ranked_short in
    let m = min c.pairs (min (List.length p) (List.length n)) in
    let longs, t1 = take view score high m p in
    let shorts, t2 = take view score low m n in
    ( { chosen = { longs; shorts }
      ; flat = (if m = 0 then Some No_opposing_signs else None)
      }
    , t1 @ t2 )
  | Rank_extremes ->
    let longs, t1 = take view score high c.pairs cand.ranked_long in
    let shorts, t2 = take view score low c.pairs cand.ranked_short in
    let flat =
      if List.length longs < c.pairs || List.length shorts < c.pairs
      then Some Too_few_names
      else if List.exists (fun u -> List.mem u shorts) longs
      then Some Overlapping_sides
      else None
    in
    { chosen = { longs; shorts }; flat }, t1 @ t2
;;

let choice_of cand raw =
  match raw.flat with
  | Some r -> Flat r
  | None ->
    let barred =
      List.filter (fun u -> List.mem u cand.barred_long) raw.chosen.longs
      @ List.filter (fun u -> List.mem u cand.barred_short) raw.chosen.shorts
    in
    if barred = []
    then Trade raw.chosen
    else Flat (Leg_not_executable (List.sort compare barred))
;;

(* {2 Comparisons that fix the structural book} *)

let zero = F3_stress.zero_name

(* [survives a b]: a stays above b for every shock in the box. The third block
   covers a rule with fewer pairs than asked: one more pair appears as soon as
   two different spare names can turn positive and negative, so either no spare
   buy may reach above zero, or no spare short below, or the only name that can
   do either is the same one. The block names whichever set survives. *)
let required c raw cand ~survives =
  let { longs; shorts } = raw.chosen in
  let pair above below = { F3_stress.above; below } in
  let cross ls rs = List.concat_map (fun a -> List.map (fun b -> pair a b) rs) ls in
  match c.rule with
  | Rank_extremes ->
    List.sort_uniq
      compare
      (cross longs (minus cand.ranked_long longs)
       @ cross (minus cand.ranked_short shorts) shorts)
  | Opposing_signs ->
    let spare_long = minus (minus cand.ranked_long longs) shorts
    and spare_short = minus (minus cand.ranked_short shorts) longs in
    let boundary =
      cross longs spare_long
      @ cross spare_short shorts
      @ List.map (fun l -> pair l zero) longs
      @ List.map (fun s -> pair zero s) shorts
    in
    let extra =
      if List.length longs >= c.pairs
      then []
      else (
        let below = List.map (fun u -> pair zero u)
        and above = List.map (fun u -> pair u zero) in
        let ok =
          List.for_all (fun (x : F3_stress.comparison) -> survives x.above x.below)
        in
        match spare_long, spare_short with
        | [], _ | _, [] -> []
        | [ a ], [ b ] when a = b -> []
        | _ ->
          let options =
            below spare_long
            :: above spare_short
            :: List.map
                 (fun u ->
                    below (minus spare_long [ u ]) @ above (minus spare_short [ u ]))
                 (List.filter (fun u -> List.mem u spare_short) spare_long)
          in
          (match List.find_opt ok options with
           | Some o -> o
           | None -> List.hd options))
    in
    boundary @ extra
;;

(* {2 Decision} *)

let same_name a b = String.equal a b

let market_holds markets legs =
  let names = List.map (fun m -> m.m_underlying) markets
  and scored = List.map F3_stress.underlying legs in
  let dup xs = List.length (List.sort_uniq compare xs) <> List.length xs in
  let bad = ref [] in
  let add m = bad := m :: !bad in
  if markets = [] then add (Bad_market "no underlying");
  if dup names then add (Bad_market "duplicate market underlying");
  if dup scored then add (Bad_market "duplicate scored underlying");
  if List.sort_uniq compare names <> List.sort_uniq compare scored
  then add (Bad_market "markets and scores name different underlyings");
  List.iter
    (fun m ->
       if not (positive m.price)
       then add (Bad_market (m.m_underlying ^ " price is not finite and positive"));
       if not (positive m.dollar_adv)
       then add (Bad_market (m.m_underlying ^ " ADV is not finite and positive"));
       (match List.find_opt (fun l -> F3_stress.underlying l = m.m_underlying) legs with
        | Some l when F3_stress.dollar_adv l <> m.dollar_adv ->
          add
            (Bad_market (m.m_underlying ^ " ADV is not the one the leg was scored with"))
        | Some _ | None -> ());
       let side name = function
         | Unknown detail ->
           add (Unknown_permission { underlying = m.m_underlying; side = name; detail })
         | Allowed | Refused _ -> ()
       in
       side "buy" m.buy;
       side "sell_short" m.sell_short)
    markets;
  !bad
;;

let sort_holds hs = List.sort_uniq (fun a b -> compare (hold_to_tsv a) (hold_to_tsv b)) hs
let leg_of legs u = List.find (fun l -> same_name (F3_stress.underlying l) u) legs

let box_survives legs radius a b =
  let score u =
    if same_name u zero then G.exact 0. else F3_stress.delta_s_guarded (leg_of legs u)
  and r u = if same_name u zero then G.exact 0. else radius u in
  G.strictly_positive (G.sub (G.sub (score a) (score b)) (G.add (r a) (r b)))
;;

let registered_radius legs u = F3_stress.stress_radius_guarded (leg_of legs u)

(* Whole shares of [leg_usd]; a flat book holds nothing. *)
let shares_of c markets = function
  | Flat _ -> []
  | Trade b ->
    let q u = shares c (List.find (fun m -> m.m_underlying = u) markets) in
    List.sort
      compare
      (List.map (fun u -> u, q u) b.longs @ List.map (fun u -> u, -q u) b.shorts)
;;

let disagreement_of naive structural n s =
  let at side u = Option.value (List.assoc_opt u side) ~default:0 in
  let differing =
    List.filter
      (fun u -> at n u <> at s u)
      (List.sort_uniq compare (List.map fst n @ List.map fst s))
  in
  if differing = []
  then Same_positions
  else (
    let common xs ys = List.length (List.filter (fun x -> List.mem x ys) xs) in
    let kind, differing_pairs =
      match naive, structural with
      | Trade a, Trade b ->
        let equal = min (common a.longs b.longs) (common a.shorts b.shorts) in
        ( (if common a.longs b.shorts + common a.shorts b.longs > 0
           then Opposite_side
           else Different_names)
        , max (List.length a.longs) (List.length b.longs) - equal )
      | Trade a, Flat _ -> Structural_flat, List.length a.longs
      | Flat _, Trade b -> Naive_flat, List.length b.longs
      | Flat _, Flat _ -> invalid_arg "F3_select: flat books cannot differ"
    in
    Different { kind; differing; differing_pairs })
;;

let ranked c markets legs view =
  let score u =
    let l = leg_of legs u in
    match view with
    | Naive -> F3_stress.naive_guarded l
    | Structural -> F3_stress.delta_s_guarded l
  in
  rank_rule c view score (candidates c markets)
;;

let decide c markets legs =
  let markets = List.sort (fun a b -> compare a.m_underlying b.m_underlying) markets
  and legs =
    List.sort (fun a b -> compare (F3_stress.underlying a) (F3_stress.underlying b)) legs
  in
  match market_holds markets legs with
  | _ :: _ as hs -> Error (sort_holds hs)
  | [] ->
    let cand = candidates c markets in
    let naive_raw, t1 = ranked c markets legs Naive in
    let structural_raw, t2 = ranked c markets legs Structural in
    (match t1 @ t2 with
     | _ :: _ as ties -> Error (sort_holds ties)
     | [] ->
       let survives = box_survives legs (registered_radius legs) in
       let required = required c structural_raw cand ~survives in
       let robust =
         List.for_all
           (fun (x : F3_stress.comparison) -> survives x.above x.below)
           required
       in
       let naive = choice_of cand naive_raw
       and structural_ranked = choice_of cand structural_raw in
       let structural =
         match structural_ranked, c.abstention with
         | Trade _, Flat_unless_robust when not robust -> Flat Not_shock_robust
         | s, _ -> s
       in
       let n = shares_of c markets naive
       and s = shares_of c markets structural in
       let positions = { F3_stress.naive_positions = n; structural_positions = s } in
       let selection =
         { F3_stress.selector = c.name
         ; frozen = c.frozen
         ; comparisons = required
         ; positions = Some positions
         }
       in
       let provenance =
         if List.for_all (fun l -> F3_stress.provenance l = Checked) legs
         then F3_stress.Checked
         else Synthetic
       in
       Ok
         { contract = c
         ; naive
         ; structural
         ; structural_ranked
         ; required
         ; robust
         ; positions
         ; disagreement = disagreement_of naive structural n s
         ; selection
         ; certificate =
             F3_stress.certify (Some selection) (F3_stress.zero provenance :: legs)
         })
;;

let executable_disagreement d =
  d.disagreement <> Same_positions
  &&
  match d.certificate.execution with
  | Executable | Not_executable _ -> true
  | Execution_unresolved _ -> false
;;

let robust_disagreement d = d.certificate.execution = Executable

let abstention_disagreement d =
  executable_disagreement d && d.structural = Flat Not_shock_robust
;;

let invariant_within c markets legs ~radius =
  let markets = List.sort (fun a b -> compare a.m_underlying b.m_underlying) markets in
  if market_holds markets legs <> []
  then false
  else (
    let raw, ties = ranked c markets legs Structural in
    let survives = box_survives legs radius in
    ties = []
    && List.for_all
         (fun (x : F3_stress.comparison) -> survives x.above x.below)
         (required c raw (candidates c markets) ~survives))
;;

(* {2 Rank and sign rates} *)

type count =
  { num : int
  ; den : int
  }

let rank_counts legs =
  let rec go num den = function
    | [] -> { num; den }
    | x :: tl ->
      let num, den =
        List.fold_left
          (fun (num, den) y ->
             let a =
               G.sign (G.sub (F3_stress.naive_guarded x) (F3_stress.naive_guarded y))
             and b =
               G.sign (G.sub (F3_stress.delta_s_guarded x) (F3_stress.delta_s_guarded y))
             in
             match a, b with
             | G.Within_guard, _ | _, G.Within_guard -> num, den
             | a, b -> (if a = b then num else num + 1), den + 1)
          (num, den)
          tl
      in
      go num den tl
  in
  go 0 0 legs
;;

let sign_counts legs =
  List.fold_left
    (fun c l ->
       match G.sign (F3_stress.naive_guarded l), G.sign (F3_stress.delta_s_guarded l) with
       | G.Within_guard, _ | _, G.Within_guard -> c
       | a, b -> { num = (if a = b then c.num else c.num + 1); den = c.den + 1 })
    { num = 0; den = 0 }
    legs
;;

let zero_flow_reach ~r_a ~r_late funds =
  List.fold_left
    (fun acc (f : F3_reset.fund) ->
       Float.max
         acc
         (Float.abs (f.lev -. 1.)
          *. Float.abs ((f.beta0 *. (1. +. r_a) /. f.lev) -. 1.)
          *. Float.abs r_late))
    0.
    funds
;;

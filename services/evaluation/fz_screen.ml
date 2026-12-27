type ending =
  | Good
  | Bad

type dependence =
  | Independent
  | Planning
  | Adverse
  | One_a_day

type case =
  { payoff : ending
  ; capture : ending
  ; sigma : ending
  ; fill : ending
  ; returned : ending
  ; cost : ending
  ; access : ending
  ; cut : ending
  ; dependence : dependence
  }

let best =
  { payoff = Good
  ; capture = Good
  ; sigma = Good
  ; fill = Good
  ; returned = Good
  ; cost = Good
  ; access = Good
  ; cut = Good
  ; dependence = Independent
  }
;;

let likely_best = { best with dependence = Planning }
let by_day = { best with dependence = One_a_day }

let worst =
  { payoff = Bad
  ; capture = Bad
  ; sigma = Bad
  ; fill = Bad
  ; returned = Bad
  ; cost = Bad
  ; access = Bad
  ; cut = Bad
  ; dependence = Adverse
  }
;;

type outcome =
  { offered : int
  ; undated : int
  ; unbounded : int
  ; used : int
  ; n_eff : float
  ; mean : float
  ; mde : float
  ; power : float
  ; sigma_used : float
  ; top : float
  }

(* z at 5%/3 one-sided, and at 90%. *)
let z_alpha = 2.1280452341849
let z_power = 1.2815515655446
let multiplier = z_alpha +. z_power
let normal_cdf z = 0.5 *. Float.erfc (-.z /. sqrt 2.)
let strength o = if o.used = 0 then 0. else o.mean /. o.mde

let offered (p : Fz_profile.t) case (events : Fz_event.t list) =
  let admits = function
    | Fz_event.Yes -> true
    | No -> false
    | Unknown -> case.access = Good
  in
  List.filter
    (fun (e : Fz_event.t) ->
       admits e.executable && admits (Fz_event.known_in_time p.clock e))
    events
;;

let usable p = offered p best

(* [None]: nothing in the file limits the payoff. An unknown end is read as the
   end of what is possible, not as the other end of its range. *)
let net (p : Fz_profile.t) case ~sigma (e : Fz_event.t) =
  let pick ending ~unknown_good ~unknown_bad (r : Fz_event.range) ~high_is_good =
    let v =
      match ending = Good, high_is_good with
      | true, true | false, false -> r.high
      | true, false | false, true -> r.low
    in
    Option.value v ~default:(if ending = Good then unknown_good else unknown_bad)
  in
  let up = Float.infinity in
  let gross =
    if e.ceiling.low <> None || e.ceiling.high <> None
    then pick case.payoff e.ceiling ~unknown_good:up ~unknown_bad:0. ~high_is_good:true
    else (
      let q =
        pick case.payoff e.size ~unknown_good:up ~unknown_bad:0. ~high_is_good:true
      in
      let end_of (s : Fz_profile.span) =
        if case.capture = Good then s.most else s.least
      in
      end_of p.capture *. end_of p.impact *. sigma *. sqrt q)
  in
  let cost = pick case.cost e.cost ~unknown_good:0. ~unknown_bad:up ~high_is_good:false in
  let back = if case.returned = Good then p.returned.most else p.returned.least in
  (* When shares sent back earn more than accepted ones, the best fill is the low
     end. Taking corners keeps every pairing of fill and later price inside. *)
  let at_fill f = (if f = 0. then 0. else f *. gross) +. ((1. -. f) *. back) in
  let low = at_fill (Option.value e.fill.low ~default:0.)
  and high = at_fill (Option.value e.fill.high ~default:1.) in
  let gross = if case.fill = Good then Float.max low high else Float.min low high in
  if gross = up then None else Some (gross -. cost)
;;

let weights = function
  | Independent -> Fz_depend.independent, Fz_depend.Apart
  | Planning -> Fz_depend.planning, Fz_depend.Together
  | Adverse -> Fz_depend.adverse, Fz_depend.Together
  | One_a_day -> Fz_depend.one_a_day, Fz_depend.Together
;;

(* Only dated events reach this. *)
let noise ~sigma (e : Fz_event.t) = sigma *. sqrt (float_of_int (Option.get e.hold))

let at_sigma p case events sigma =
  let offered = offered p case events in
  let dated = List.filter Fz_event.dated offered in
  let priced =
    List.filter_map (fun e -> Option.map (fun x -> x, e) (net p case ~sigma e)) dated
  in
  let priced = List.stable_sort (fun (a, _) (b, _) -> Float.compare b a) priced in
  let top =
    match priced with
    | [] -> Float.neg_infinity
    | (x, _) :: _ -> x
  in
  let count = List.length offered in
  let undated = count - List.length dated in
  let unbounded = List.length dated - List.length priced in
  let w, unknowns = weights case.dependence in
  let set = Fz_depend.create w unknowns in
  let outcome sum =
    let n = Fz_depend.count set in
    let sd = Fz_depend.sd_mean set in
    let mean = if n = 0 then 0. else sum /. float_of_int n in
    { offered = count
    ; undated
    ; unbounded
    ; used = n
    ; n_eff = Fz_depend.n_eff set
    ; mean
    ; mde = multiplier *. sd
    ; power = (if n = 0 || mean <= 0. then 0. else normal_cdf ((mean /. sd) -. z_alpha))
    ; sigma_used = sigma
    ; top
    }
  in
  let empty = outcome 0. in
  let _, kept =
    List.fold_left
      (fun (sum, kept) (x, e) ->
         if case.cut = Good && x <= 0.
         then sum, kept
         else (
           let sum = sum +. x in
           Fz_depend.add set e ~s:(noise ~sigma e);
           let now = outcome sum in
           ( sum
           , if case.cut = Bad || strength now > strength kept || kept.used = 0
             then now
             else kept )))
      (0., empty)
      priced
  in
  kept
;;

let run (p : Fz_profile.t) case events =
  let a = at_sigma p case events p.sigma.least
  and b = at_sigma p case events p.sigma.most in
  let first_better =
    match Float.compare (strength a) (strength b) with
    | 0 -> a.top >= b.top
    | c -> c > 0
  in
  if first_better = (case.sigma = Good) then a else b
;;

let least_needed (p : Fz_profile.t) events =
  let best_ratio sigma =
    List.fold_left
      (fun acc e ->
         match net p best ~sigma e with
         | None -> Float.infinity
         | Some x -> Float.max acc (x /. noise ~sigma e))
      0.
      (List.filter Fz_event.dated (offered p best events))
  in
  let r = Float.max (best_ratio p.sigma.least) (best_ratio p.sigma.most) in
  if r <= 0. then None else Some (Float.max 1. ((multiplier /. r) ** 2.))
;;

let one_at_a_time p events =
  List.map
    (fun (name, case) -> name, run p case events)
    [ "nothing (the favourable case)", likely_best
    ; "size of the trade or payoff", { likely_best with payoff = Bad }
    ; "share of the impact earned", { likely_best with capture = Bad }
    ; "volatility", { likely_best with sigma = Bad }
    ; "share of the position filled", { likely_best with fill = Bad }
    ; "what the unfilled part earns", { likely_best with returned = Bad }
    ; "the last two together", { likely_best with fill = Bad; returned = Bad }
    ; "cost", { likely_best with cost = Bad }
    ; "timing and tradability when unknown", { likely_best with access = Bad }
    ; "choosing events with hindsight", { likely_best with cut = Bad }
    ; "dependence between events", { likely_best with dependence = Adverse }
    ]
;;

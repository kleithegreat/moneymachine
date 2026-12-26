open Payoff

type offer =
  { fund : int
  ; round : int
  ; terms : terms
  ; entry : float
  ; residual : float
  ; link : float
  ; participation : float
  }

type world =
  | Steady
  | Sizes_vary
  | Crowded
  | Linked
  | Priced

let worlds =
  [ "steady", Steady
  ; "sizes_vary", Sizes_vary
  ; "crowded", Crowded
  ; "linked", Linked
  ; "priced", Priced
  ]
;;

let costs = { memo_costs with sold_only = true }
let days = 38.

let path ~entry ~residual ~acceptance =
  { entry
  ; residual
  ; acceptance
  ; nav_to_pricing = 0.
  ; nav_to_exit = 0.
  ; accretion = true
  ; days
  }
;;

let logit p = log (p /. (1. -. p))
let logistic x = 1. /. (1. +. exp (-.x))

let normal rng =
  let u = 1. -. Random.State.float rng 1. in
  sqrt (-2. *. log u) *. cos (2. *. Float.pi *. Random.State.float rng 1.)
;;

(* ASSUMPTIONS: about half the stock is tendered in a typical fund, funds differ by 0.7 in log odds,
   and one fund's offers differ by 0.4. *)
let simulate ?(noise = 0.4) ?(entry = 0.92) world ~seed ~funds ~rounds =
  let rng = Random.State.make [| seed |] in
  List.concat
    (List.init funds (fun fund ->
       let habit = 0.7 *. normal rng in
       List.init rounds (fun round ->
         let size =
           match world with
           | Steady | Crowded | Priced -> 0.2
           | Sizes_vary | Linked ->
             [| 0.05; 0.1; 0.2; 0.3; 0.4 |].(Random.State.int rng 5)
         in
         let terms = { price = 0.98; size } in
         let entry = entry +. (0.015 *. normal rng) in
         let gap = 0.98 -. entry in
         let pull = if world = Crowded then 25. *. (gap -. 0.06) else 0. in
         let participation = logistic (habit +. pull +. (noise *. normal rng)) in
         let entry = min entry 0.975 in
         let link = if world = Linked then 0.02 else 0. in
         let residual =
           min 1. (entry -. 0.015 -. (link *. logit participation) +. (0.01 *. normal rng))
         in
         let entry =
           if world = Priced
           then (
             let a = acceptance terms ~participation in
             (* The price at which this very offer pays its cost and nothing more. *)
             entry_limit terms (path ~entry ~residual ~acceptance:a) costs)
           else entry
         in
         { fund; round; terms; entry; residual; link; participation })))
;;

type rule =
  | Always
  | Floor
  | Last_rate
  | Last_participation
  | Partial of float
  | Perfect
  | Knows_residual

let rule_name = function
  | Always -> "enter every offer"
  | Floor -> "assume everyone tenders"
  | Last_rate -> "last acceptance rate"
  | Last_participation -> "last participation, this size (baseline)"
  | Partial f ->
    Printf.sprintf "forecast that removes %.0f%% of the baseline's error" (100. *. f)
  | Perfect -> "perfect forecast of participation"
  | Knows_residual -> "baseline, and the later discount known"
;;

type score =
  { rule : rule
  ; entered : float
  ; per_offer : float
  ; per_entry : float
  ; gain : float
  ; gain_sd : float
  }

(* What an offer's published acceptance says about participation. When everything was taken, all that
   is known is that no more than the size sought was tendered. *)
let shown_participation o =
  let a = acceptance o.terms ~participation:o.participation in
  if a >= 1. then o.terms.size else o.terms.size /. a
;;

let median l =
  match List.sort compare l with
  | [] -> 0.5
  | l -> List.nth l (List.length l / 2)
;;

(* The later price is not known at entry. Rules use the memo's 1.5 points, moved by the
   participation they forecast where the two are linked: the pair stays a pair. *)
let expected ?residual o ~acceptance ~participation =
  let residual =
    Option.value ~default:(o.entry -. 0.015 -. (o.link *. logit participation)) residual
  in
  net o.terms (path ~entry:o.entry ~residual ~acceptance) costs
;;

let realized o =
  let a = acceptance o.terms ~participation:o.participation in
  net o.terms (path ~entry:o.entry ~residual:o.residual ~acceptance:a) costs
;;

let compare_rules offers rules =
  let baseline_of =
    let by_round = Hashtbl.create 16 in
    fun o ->
      match
        List.filter (fun x -> x.fund = o.fund && x.round < o.round) offers
        |> List.sort (fun a b -> compare b.round a.round)
      with
      | last :: _ -> shown_participation last
      | [] ->
        (match Hashtbl.find_opt by_round o.round with
         | Some m -> m
         | None ->
           let m =
             median
               (List.filter_map
                  (fun x ->
                     if x.round < o.round then Some (shown_participation x) else None)
                  offers)
           in
           Hashtbl.add by_round o.round m;
           m)
  in
  let judged = List.filter (fun o -> o.round > 0) offers in
  let with_baseline = List.map (fun o -> o, baseline_of o) judged in
  let last_rate o =
    List.fold_left
      (fun best x ->
         if x.fund = o.fund && x.round < o.round
         then (
           match best with
           | Some b when b.round > x.round -> best
           | _ -> Some x)
         else best)
      None
      offers
  in
  let takes rule (o, base) =
    (* Log odds have no value at 1, so the discount stops opening at 98%. *)
    let forecast q =
      expected
        o
        ~acceptance:(acceptance o.terms ~participation:q)
        ~participation:(min q 0.98)
      >= 0.
    in
    match rule with
    | Always -> true
    | Floor -> forecast 1.
    | Last_rate ->
      (match last_rate o with
       | None -> forecast base
       | Some x ->
         expected
           o
           ~acceptance:(acceptance x.terms ~participation:x.participation)
           ~participation:base
         >= 0.)
    | Last_participation -> forecast base
    | Partial f ->
      forecast (logistic (logit base +. (f *. (logit o.participation -. logit base))))
    | Perfect -> forecast o.participation
    | Knows_residual ->
      expected
        ~residual:o.residual
        o
        ~acceptance:(acceptance o.terms ~participation:base)
        ~participation:base
      >= 0.
  in
  let n = float_of_int (List.length judged) in
  let results rule =
    List.map
      (fun ob -> if takes rule ob then Some (bp (realized (fst ob))) else None)
      with_baseline
  in
  let zero = Option.value ~default:0. in
  let base = List.map zero (results Last_participation) in
  List.map
    (fun rule ->
       let r = results rule in
       let entries = List.filter_map Fun.id r in
       let sum = List.fold_left ( +. ) 0. in
       let differences = List.map2 (fun a b -> zero a -. b) r base in
       let gain = sum differences /. n in
       { rule
       ; entered = float_of_int (List.length entries) /. n
       ; per_offer = sum entries /. n
       ; per_entry =
           (if entries = [] then 0. else sum entries /. float_of_int (List.length entries))
       ; gain
       ; gain_sd =
           sqrt (sum (List.map (fun d -> (d -. gain) ** 2.) differences) /. (n -. 1.))
       })
    rules
;;

let offers_needed s =
  if s.gain < 0.05 then None else Some ((3.41 *. s.gain_sd /. s.gain) ** 2.)
;;

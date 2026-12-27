type terms =
  { price : float
  ; size : float
  }

type path =
  { entry : float
  ; residual : float
  ; acceptance : float
  ; nav_to_pricing : float
  ; nav_to_exit : float
  ; accretion : bool
  ; days : float
  }

type costs =
  { spread : float
  ; sold_only : bool
  ; carry : float
  ; ticket : float
  ; position : float
  }

let bp x = x *. 1e4
let of_bp x = x /. 1e4
let floor_acceptance t = t.size

let acceptance t ~participation =
  if participation <= t.size then 1. else t.size /. participation
;;

let ordinary_acceptance t ~participation ~senior =
  if participation <= t.size
  then 1.
  else if senior >= t.size
  then 0.
  else (t.size -. senior) /. (participation -. senior)
;;

(* The fund pays [price] for stock worth 1, and the difference is shared by what is left. *)
let accretion ~price ~taken = taken *. (1. -. price) /. (1. -. taken)

let gross t p =
  let gain =
    if p.accretion && p.acceptance > 0. && t.size < 1.
    then accretion ~price:t.price ~taken:t.size
    else 0.
  in
  let bought = p.acceptance *. t.price *. (1. +. p.nav_to_pricing) in
  let returned =
    (1. -. p.acceptance) *. p.residual *. (1. +. p.nav_to_exit) *. (1. +. gain)
  in
  ((bought +. returned) /. p.entry) -. 1.
;;

let cost p c =
  let selling = if c.sold_only then 1. -. p.acceptance else 1. in
  of_bp ((c.spread /. 2. *. (1. +. selling)) +. (c.carry *. p.days))
  +. (c.ticket /. c.position)
;;

let net t p c = gross t p -. cost p c

type ending =
  { weight : float
  ; accepted : float
  ; later : float
  }

let average endings f =
  List.fold_left (fun s e -> s +. (e.weight *. f e)) 0. endings
  /. List.fold_left (fun s e -> s +. e.weight) 0. endings
;;

let mean_net t p c endings =
  average endings (fun e ->
    net t { p with acceptance = e.accepted; residual = e.later } c)
;;

let net_of_means t p c endings =
  net
    t
    { p with
      acceptance = average endings (fun e -> e.accepted)
    ; residual = average endings (fun e -> e.later)
    }
    c
;;

(* Net is linear in the acceptance, apart from the accretion a cancelled offer never pays. *)
let acceptance_for t p c ~target =
  let at a = net t { p with acceptance = a } c in
  let low = at 1e-9
  and high = at 1. in
  let a = (target -. low) /. (high -. low) in
  if high <> low && a >= 0. && a <= 1. then Some a else None
;;

let entry_limit t p c =
  (* net = value / entry - 1 - cost *)
  let value = (gross t p +. 1.) *. p.entry in
  value /. (1. +. cost p c)
;;

let detectable ~sigma ~n_eff = 3.41 *. sigma /. sqrt n_eff

(* {2 The memo} *)

let memo_terms = { price = 0.98; size = 0.25 }

let memo_path =
  { entry = 0.92
  ; residual = 0.905
  ; acceptance = 0.3
  ; nav_to_pricing = 0.
  ; nav_to_exit = 0.
  ; accretion = false
  ; days = 30.
  }
;;

let memo_costs =
  { spread = 56.; sold_only = false; carry = 2.; ticket = 0.; position = 5000. }
;;

type claim =
  { what : string
  ; memo : float
  ; here : float
  ; agrees : bool
  }

let memo_claims () =
  let t = memo_terms
  and p = memo_path
  and c = memo_costs in
  let threshold target =
    100. *. Option.get (acceptance_for t p c ~target:(of_bp target))
  in
  let screen = detectable ~sigma:300. ~n_eff:200. in
  let claim what memo here tolerance =
    { what; memo; here; agrees = abs_float (memo -. here) <= tolerance }
  in
  [ claim "gain on accepted shares, %" 6.5 (100. *. ((t.price /. p.entry) -. 1.)) 0.05
  ; claim "loss on returned shares, %" 1.6 (100. *. (1. -. (p.residual /. p.entry))) 0.05
  ; claim "before cost, bp" 82. (bp (gross t p)) 1.
  ; claim "cost, bp" 116. (bp (cost p c)) 0.5
  ; claim "break-even acceptance, %" 34. (threshold 0.) 0.5
  ; claim "detectable net mean, 200 offers, bp" 72. screen 0.5
  ; claim "acceptance that 200 offers can detect, %" 43. (threshold screen) 0.5
  ; claim "detectable net mean, 10 offers, bp" 323. (detectable ~sigma:300. ~n_eff:10.) 1.
  ]
;;

(* {2 Scenarios} *)

type scenario =
  { name : string
  ; why : string
  ; terms : terms
  ; path : path
  ; costs : costs
  }

(* An offer stays open at least 20 business days, about 28 calendar days, and shares or money come
   back some days later. Entry the day after the announcement, so about 38 days. ASSUMPTION. *)
let base =
  { name = "base"
  ; why =
      "The memo's example, selling cost charged only on returned shares, NAV accretion \
       counted, money tied up until shares and cash come back"
  ; terms = memo_terms
  ; path = { memo_path with accretion = true; days = 38. }
  ; costs = { memo_costs with sold_only = true }
  }
;;

let scenarios =
  let change name why f = { (f base) with name; why } in
  let path f s = { s with path = f s.path }
  and costs f s = { s with costs = f s.costs } in
  [ base
  ; change
      "everyone_tenders"
      "All holders tender, so 25% of each holding is bought: the contractual floor"
      (path (fun p -> { p with acceptance = floor_acceptance memo_terms }))
  ; change
      "small_offer"
      "The fund seeks 5% and a fifth of the stock is tendered"
      (fun s ->
         let terms = { s.terms with size = 0.05 } in
         { s with
           terms
         ; path = { s.path with acceptance = acceptance terms ~participation:0.2 }
         })
  ; change
      "discount_reopens"
      "Returned shares sell at 88% of NAV: buyers who came for the offer leave together"
      (path (fun p -> { p with residual = 0.88 }))
  ; change
      "price_has_moved"
      "Bought at 95% of NAV, after the announcement narrowed the discount, and it goes \
       back to 91%"
      (path (fun p -> { p with entry = 0.95; residual = 0.91 }))
  ; change
      "hedge_misses"
      "The fund's NAV does 2% worse than its hedge until pricing and 2.5% worse until \
       the returned shares are sold"
      (path (fun p -> { p with nav_to_pricing = -0.02; nav_to_exit = -0.025 }))
  ; change
      "cancelled"
      "A condition fails and the offer is withdrawn after three weeks. The discount \
       returns to 10%"
      (path (fun p -> { p with acceptance = 0.; residual = 0.90; days = 21. }))
  ; change
      "extended"
      "Extended by 30 days with the shares still locked, and more holders tender: 27% is \
       bought"
      (path (fun p -> { p with days = 68.; acceptance = 0.27 }))
  ; change
      "ticket_fee"
      "The broker charges $40 to tender a $5,000 position"
      (costs (fun c -> { c with ticket = 40. }))
  ; change
      "wide_market"
      "The fund trades at the wide end of Run 2's range and carry is 3 bp a day"
      (costs (fun c -> { c with spread = 76.; carry = 3. }))
  ; change
      "thin_premium"
      "Everything is accepted, but the stock already trades at 97.5% of NAV"
      (path (fun p -> { p with entry = 0.975; acceptance = 1. }))
  ; change
      "several_mild"
      "Bought at 93%, 27% accepted, returned shares sell at 90.5%, NAV trails its hedge \
       by 0.5%"
      (path (fun p ->
         { p with
           entry = 0.93
         ; acceptance = 0.27
         ; nav_to_pricing = -0.005
         ; nav_to_exit = -0.005
         }))
  ]
;;

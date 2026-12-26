(* See f3_flow_sim.mli. Invariant: the proxy sees only prints and quotes; the
   creations come from the participants' inventory and never read the proxy. *)

type world =
  { name : string
  ; note : string
  ; drift : float
  ; chasing : float
  ; common : float
  ; two_way : float
  ; pressure : float
  ; noise : float
  ; half_spread : float
  ; quote_delay : int
  ; passed_on : float
  ; speed : float
  ; unrelated : float
  ; memory : float
  ; dated_late : bool
  ; stale_base : bool
  ; split_every : int
  ; splits_declared : bool
  ; blind_late : bool
  }

let faithful =
  { name = "one-way"
  ; note = "all turnover is net buying, created the same day"
  ; drift = 0.02
  ; chasing = 0.
  ; common = 0.2
  ; two_way = 0.
  ; pressure = 10.
  ; noise = 0.
  ; half_spread = 1.
  ; quote_delay = 0
  ; passed_on = 1.
  ; speed = 1.
  ; unrelated = 0.
  ; memory = 0.
  ; dated_late = false
  ; stale_base = false
  ; split_every = 0
  ; splits_declared = true
  ; blind_late = false
  }
;;

let sized ~drift ~two_way w = { w with drift; two_way }

let traded =
  { faithful with
    name = "two-way"
  ; note = "15% two-way turnover, premium follows net buying"
  ; two_way = 0.15
  ; noise = 3.
  }
;;

let worlds =
  [ faithful
  ; { faithful with
      name = "blind late"
    ; note = "as one-way until 15:25, then two-way trading at a premium of pure noise"
    ; blind_late = true
    }
  ; traded
  ; { traded with
      name = "next-day date"
    ; note = "as two-way, counts dated a session later"
    ; dated_late = true
    }
  ; { traded with
      name = "slow creation"
    ; note = "as two-way, a fifth of the inventory created a day"
    ; speed = 0.2
    }
  ; { traded with
      name = "partly netted"
    ; note = "as two-way, a quarter of net buying is created"
    ; passed_on = 0.25
    ; unrelated = 0.01
    }
  ; { traded with
      name = "secondary only"
    ; note = "premium follows net buying, creations are unrelated"
    ; passed_on = 0.
    ; unrelated = 0.02
    }
  ; { traded with
      name = "market making"
    ; note = "no net buying, premium is noise, creations are unrelated"
    ; drift = 0.
    ; passed_on = 0.
    ; unrelated = 0.02
    }
  ; { traded with
      name = "slow moods"
    ; note = "as market making, premium and creations each persist from day to day"
    ; drift = 0.
    ; passed_on = 0.
    ; unrelated = 0.02
    ; memory = 0.8
    }
  ; { traded with
      name = "chasing"
    ; note = "premium is a five-minute-old quote, creations follow the day's return"
    ; drift = 0.005
    ; chasing = 0.5
    ; pressure = 0.
    ; quote_delay = 1
    }
  ; { traded with
      name = "old NAV"
    ; note = "as two-way, proxy measured from the NAV of two closes ago"
    ; stale_base = true
    }
  ; { traded with
      name = "hidden splits"
    ; note = "as two-way, a 1:2 split every 40 sessions left out of the file"
    ; split_every = 40
    ; splits_declared = false
    }
  ]
;;

type late =
  { l_ticker : string
  ; assets : float
  ; flow : float
  ; proxied : float
  }

type run =
  { rows : F3_flow.row list
  ; true_change : float array array
  ; late : late list array
  ; returns : (string * (float * float)) list array
  }

(* SplitMix64 seeded by the MD5 of the stream's name, as in F3_market. *)
let stream parts =
  let state = ref (String.get_int64_le (Digest.string (String.concat "/" parts)) 0) in
  fun () ->
    state := Int64.add !state 0x9E3779B97F4A7C15L;
    let mix z shift by =
      Int64.mul (Int64.logxor z (Int64.shift_right_logical z shift)) by
    in
    let z = mix !state 30 0xBF58476D1CE4E5B9L in
    let z = mix z 27 0x94D049BB133111EBL in
    let z = Int64.logxor z (Int64.shift_right_logical z 31) in
    Int64.to_float (Int64.shift_right_logical z 11) *. 0x1p-53
;;

(* Sum of twelve uniforms: no libm call, so runs are bit-identical. *)
let normal u =
  let s = ref (-6.) in
  for _ = 1 to 12 do
    s := !s +. u ()
  done;
  !s
;;

let bins = 78 (* five minutes each, 9:30 to 16:00 *)
let bin_a = 71 (* 15:25 *)
let bin_b = 75 (* 15:45 *)
let unit_shares = 25_000.

let weekdays =
  let from = Result.get_ok (F3_flow.day_of_string "2024-01-01") in
  Array.of_list
    (List.filter (fun d -> (d + 3) mod 7 < 5) (List.init 672 (fun i -> from + i)))
;;

type fund =
  { entry : F3_input.roster_entry
  ; mutable shares : float
  ; mutable nav : float
  ; mutable older : float (* NAV one close before [nav], in today's shares *)
  ; mutable inventory : float (* shares sold to investors and not yet created *)
  ; mutable level : float (* the premium's average today, standard normal *)
  ; mutable appetite : float (* other creations today, standard normal *)
  }

let run ?(funds = 15) ~seed ~sessions w =
  if sessions < 1 || sessions > 480 then invalid_arg "F3_flow_sim.run: sessions";
  let market = F3_market.concentrated in
  let book =
    Array.of_list
      (List.filteri (fun i _ -> i < funds) F3_input.frozen_roster
       |> List.map (fun (e : F3_input.roster_entry) ->
         let f =
           List.find (fun (f : F3_market.fund) -> f.ticker = e.ticker) market.funds
         in
         let units = Float.max 1. (Float.round (f.aum0 /. f.nav0 /. unit_shares)) in
         let shares = units *. unit_shares in
         { entry = e
         ; shares
         ; nav = f.nav0
         ; older = f.nav0
         ; inventory = 0.
         ; level = 0.
         ; appetite = 0.
         }))
  in
  let key = [ string_of_int seed; w.name ] in
  let rows = ref [] in
  let late = Array.make sessions []
  and returns = Array.make sessions []
  and true_change = Array.make_matrix sessions (Array.length book) 0. in
  let root = sqrt (float_of_int bins) in
  for s = 0 to sessions - 1 do
    let u = stream (key @ [ "day"; string_of_int s ]) in
    let shared = Array.init (bins + 1) (fun _ -> normal u) in
    let crowd = Array.init (bins + 1) (fun _ -> normal u) in
    let paths =
      List.map
        (fun (st : F3_market.stock) ->
           let u = stream (key @ [ "stock"; string_of_int s; st.underlying ]) in
           let path = Array.make (bins + 1) 1. in
           for k = 1 to bins do
             let z = (sqrt 0.35 *. shared.(k)) +. (sqrt 0.65 *. normal u) in
             path.(k) <- path.(k - 1) *. (1. +. (st.vol /. root *. z))
           done;
           st.underlying, path)
        market.stocks
    in
    returns.(s)
    <- List.map (fun (n, p) -> n, (p.(bin_a) -. 1., (p.(bin_b) /. p.(bin_a)) -. 1.)) paths;
    Array.iteri
      (fun i f ->
         let u = stream (key @ [ "fund"; string_of_int s; f.entry.ticker ]) in
         let path = List.assoc f.entry.underlying paths in
         let lev = f.entry.lev in
         let split = w.split_every > 0 && s > 0 && (s + (7 * i)) mod w.split_every = 0 in
         if split
         then (
           f.shares <- f.shares *. 2.;
           f.inventory <- f.inventory *. 2.;
           f.nav <- f.nav /. 2.;
           f.older <- f.older /. 2.);
         let declared = if split && w.splits_declared then 2. else 1. in
         let mood = stream (key @ [ "mood"; string_of_int s; f.entry.ticker ]) in
         let next old =
           let z = normal mood in
           if s = 0
           then z
           else (w.memory *. old) +. (sqrt (1. -. (w.memory *. w.memory)) *. z)
         in
         f.level <- next f.level;
         f.appetite <- next f.appetite;
         let level = if w.memory = 0. then 0. else w.noise *. f.level in
         let n0 = f.nav in
         let base = if w.stale_base then f.older else n0 in
         let before = f.shares in
         (* Net buying: independent bins, a drift that follows the return. *)
         let size = w.drift /. root in
         let typical =
           Float.max 1e-12 (sqrt ((size *. size) +. ((w.chasing *. 0.03 /. root) ** 2.)))
         in
         let net =
           Array.init (bins + 1) (fun k ->
             if k = 0
             then 0.
             else (
               let own =
                 (sqrt w.common *. crowd.(k)) +. (sqrt (1. -. w.common) *. normal u)
               in
               let move = (path.(k) /. path.(k - 1)) -. 1. in
               (size *. own) +. (w.chasing *. lev *. move /. 2.)))
         in
         let prints = Array.make (bins + 1) [] in
         let volume = ref 0. in
         let premium_noise = ref 0. in
         for k = 1 to bins do
           (* noise with a half-life of about two bins *)
           let blind = w.blind_late && k > bin_a in
           let noise = if blind then 5. else w.noise in
           premium_noise := (0.7 *. !premium_noise) +. (0.714 *. noise *. normal u);
           let premium =
             (if blind then 0. else w.pressure *. net.(k) /. typical)
             +. level
             +. !premium_noise
           in
           let mid = n0 *. (1. +. (lev *. (path.(k) -. 1.))) in
           let at bp = mid *. (1. +. (bp *. 1e-4)) in
           let sided =
             (if blind then 0.1 else w.two_way)
             /. float_of_int bins
             *. (0.5 +. u ())
             *. before
           in
           let buys = (sided /. 2.) +. (Float.max 0. net.(k) *. before)
           and sells = (sided /. 2.) +. (Float.max 0. (-.net.(k)) *. before) in
           volume := !volume +. buys +. sells;
           let r_under = path.(max 0 (k - w.quote_delay)) -. 1. in
           prints.(k)
           <- [ { F3_reset.price = at (premium +. w.half_spread); size = buys; r_under }
              ; { price = at (premium -. w.half_spread); size = sells; r_under }
              ]
         done;
         let proxy upto =
           F3_reset.ap_proxy
             ~n0:base
             ~beta0:lev
             ~r_now:(path.(upto) -. 1.)
             (List.concat (Array.to_list (Array.sub prints 1 upto)))
         in
         let q_hat, _, _ = proxy bins in
         let _, fa, _ = proxy bin_a
         and _, fb, _ = proxy bin_b in
         let kept = Array.fold_left ( +. ) 0. net *. w.passed_on *. before in
         f.inventory <- f.inventory +. kept;
         let whole x = Float.round (x /. unit_shares) *. unit_shares in
         let made = whole (w.speed *. f.inventory) in
         let other = whole (w.unrelated *. f.appetite *. before) in
         (* A fund never shrinks below one unit. *)
         let change = Float.max (made +. other) (unit_shares -. before) in
         f.inventory <- f.inventory -. made;
         f.shares <- before +. change;
         true_change.(s).(i) <- change /. before;
         let late_net =
           Array.fold_left ( +. ) 0. (Array.sub net (bin_a + 1) (bin_b - bin_a))
         in
         let late_other = other *. float_of_int (bin_b - bin_a) /. float_of_int bins in
         let nav_b = n0 *. (1. +. (lev *. (path.(bin_b) -. 1.))) in
         late.(s)
         <- { l_ticker = f.entry.ticker
            ; assets = before *. n0
            ; flow =
                nav_b *. ((late_net *. w.passed_on *. w.speed *. before) +. late_other)
            ; proxied = fb -. fa
            }
            :: late.(s);
         let nav = n0 *. (1. +. (lev *. (path.(bins) -. 1.))) in
         let count = if w.dated_late then before else f.shares in
         rows
         := { F3_flow.date = weekdays.(s)
            ; ticker = f.entry.ticker
            ; lev
            ; shares = Some count
            ; known = weekdays.(s) + 1
            ; split = declared
            ; distribution = 0.
            ; nav
            ; nav_base = base
            ; under_return = path.(bins) -. 1.
            ; volume = !volume
            ; signed = q_hat
            }
            :: !rows;
         f.older <- n0;
         f.nav <- nav)
      book;
    late.(s) <- List.rev late.(s)
  done;
  { rows = List.rev !rows; true_change; late; returns }
;;

(* {2 Books} *)

type books =
  { decided : int
  ; proxy_differs : int
  ; truth_differs : int
  ; proxy_right : int
  ; proxy_wrong : int
  ; robust : int
  ; robust_right : int
  ; robust_differs : int
  }

let contract =
  Result.get_ok
    (F3_select.contract
       ~name:"f3-flow opposing/2/substitute/always"
       ~rule:Opposing_signs
       ~pairs:2
       ~infeasible:Substitute
       ~abstention:Always_trade
       ~leg_usd:20_000.
       ~max_participation:None
       ~frozen:true)
;;

let books r =
  let stocks = F3_market.concentrated.stocks in
  let decide lates returns pick =
    let legs, markets =
      List.split
        (List.map
           (fun (s : F3_market.stock) ->
              let r_a, r_late = List.assoc s.underlying returns in
              let mine =
                List.filter_map
                  (fun (e : F3_input.roster_entry) ->
                     if e.underlying <> s.underlying
                     then None
                     else
                       Option.map
                         (fun l -> e, l)
                         (List.find_opt (fun l -> l.l_ticker = e.ticker) lates))
                  F3_input.frozen_roster
              in
              let funds =
                List.map
                  (fun ((e : F3_input.roster_entry), l) ->
                     { F3_reset.ticker = e.ticker
                     ; lev = e.lev
                     ; a0 = l.assets
                     ; beta0 = e.lev
                     })
                  mine
              and innov =
                List.map
                  (fun (_, l) -> l.l_ticker, { F3_reset.dm = 0.; df = pick l; dk = 0. })
                  mine
              in
              ( F3_stress.synthetic
                  ~underlying:s.underlying
                  ~adv:s.adv
                  ~r_a
                  ~r_late
                  ~innov
                  funds
              , { F3_select.m_underlying = s.underlying
                ; price = s.price0
                ; dollar_adv = s.adv
                ; buy = Allowed
                ; sell_short = Allowed
                } ))
           stocks)
    in
    F3_select.decide contract markets legs
  in
  let start =
    { decided = 0
    ; proxy_differs = 0
    ; truth_differs = 0
    ; proxy_right = 0
    ; proxy_wrong = 0
    ; robust = 0
    ; robust_right = 0
    ; robust_differs = 0
    }
  in
  let total = ref start in
  Array.iteri
    (fun i lates ->
       match
         ( decide lates r.returns.(i) (fun l -> l.proxied)
         , decide lates r.returns.(i) (fun l -> l.flow) )
       with
       | Ok p, Ok t ->
         let naive = p.positions.naive_positions
         and proxy = p.positions.structural_positions
         and truth = t.positions.structural_positions in
         let add b n = if b then n + 1 else n in
         let b = !total in
         let moved = proxy <> naive in
         total
         := { decided = b.decided + 1
            ; proxy_differs = add moved b.proxy_differs
            ; truth_differs = add (truth <> naive) b.truth_differs
            ; proxy_right = add (moved && proxy = truth) b.proxy_right
            ; proxy_wrong = add (moved && truth = naive) b.proxy_wrong
            ; robust = add p.robust b.robust
            ; robust_differs = add (p.robust && moved) b.robust_differs
            ; robust_right = add (p.robust && moved && proxy = truth) b.robust_right
            }
       | _ -> ())
    r.late;
  !total
;;

let late_skill r =
  let removed, total =
    Array.fold_left
      (List.fold_left (fun (a, b) l ->
         let f = l.flow /. l.assets
         and p = l.proxied /. l.assets in
         a +. ((f -. p) ** 2.), b +. (f *. f)))
      (0., 0.)
      r.late
  in
  if total = 0. then 0. else 1. -. (removed /. total)
;;

(* {2 A good late proxy inside a bad day} *)

type outside =
  | Silent
  | Noise of float
  | Opposing of float

type split_day =
  { day_rows : F3_flow.row list
  ; late_removed : float
  }

let split_day ?(funds = 5) ~seed ~sessions outside =
  if sessions < 4 || sessions > 480 then invalid_arg "F3_flow_sim.split_day: sessions";
  let error = ref 0.
  and size = ref 0.
  and rows = ref [] in
  List.iteri
    (fun i (e : F3_input.roster_entry) ->
       if i < funds
       then (
         let shares = ref 1e7
         and nav = ref 20. in
         for s = 0 to sessions - 1 do
           let draws purpose =
             stream [ "split"; string_of_int seed; purpose; e.ticker; string_of_int s ]
           in
           let u = draws "flows" in
           let late = 0.01 *. normal u in
           let proxy = late +. (0.002 *. normal u) in
           let rest = 0.01 *. normal u in
           let under_return = 0.03 *. normal u in
           (* Its own stream, so no other column can depend on [outside]. *)
           let z = normal (draws "outside") in
           let elsewhere =
             match outside with
             | Silent -> 0.
             | Noise sd -> sd *. z
             | Opposing sd -> (sd *. z) -. proxy
           in
           if s >= sessions / 2
           then (
             error := !error +. ((late -. proxy) ** 2.);
             size := !size +. (late *. late));
           let before = !shares in
           let base = !nav in
           nav := base *. (1. +. (e.lev *. under_return));
           shares := before *. (1. +. late +. rest);
           rows
           := { F3_flow.date = weekdays.(s)
              ; ticker = e.ticker
              ; lev = e.lev
              ; shares = Some !shares
              ; known = weekdays.(s) + 1
              ; split = 1.
              ; distribution = 0.
              ; nav = !nav
              ; nav_base = base
              ; under_return
              ; volume = 2. *. before
              ; signed = (proxy +. elsewhere) *. before
              }
              :: !rows
         done))
    F3_input.frozen_roster;
  { day_rows = List.rev !rows; late_removed = 1. -. (!error /. !size) }
;;

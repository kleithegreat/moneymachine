module A = Ibit_admit
module M = Ibit_match
module D = Ibit_design
module H = Hl_flow_shock

type path =
  { drift : float
  ; vol_sd : float
  }

let martingale = { drift = 0.; vol_sd = 0. }

type s_rule =
  | Random_time
  | First_rise of float
  | Coin_label

type world =
  { name : string
  ; path : path
  ; signal : path option
  ; s_rule : s_rule
  }

type point =
  { t : int
  ; bin : int
  ; am : bool
  ; pay : float
  }

type leg =
  { at : int
  ; s : float
  ; c : float
  ; gap_ms : int
  }

type side =
  { registered : leg list
  ; foreign_pay : leg list
  ; earlier : leg list
  ; later : leg list
  ; washed : leg list
  ; first_later : leg list
  ; no_bin : leg list
  ; recentred : leg list
  ; candidates : point list
  ; strata : (int * float * int) list
  }

type session =
  { events : point list
  ; cells : (float * float) * (float * float)
  ; b0 : side
  ; b1 : side
  ; r : side
  }

let stratum p = (2 * p.bin) + Bool.to_int p.am
let step_ms = 2_000

(* 40 bp over 12 minutes, the registration's planning SD, as in the Wave 23 red team. *)
let step_bp = 40. /. sqrt 360.
let day = H.days_of_civil 2026 6 10

let ok name = function
  | Ok x -> x
  | Error _ -> failwith name
;;

let gauss st =
  let u = 1. -. Random.State.float st 1. in
  sqrt (-2. *. log u) *. cos (2. *. Float.pi *. Random.State.float st 1.)
;;

type priced =
  { tape : M.tape
  ; lo : int
  ; ticks : M.tick array
  ; cum : float array (* log price in bp at each step *)
  }

(* [future = (t, seed)] redraws every step after [t] and leaves the rest of the session's
   random numbers as they were. *)
let priced ?future st p =
  let lo, hi = M.required_span day in
  let hi = hi + M.holding_ms + 60_000 in
  let n = ((hi - lo) / step_ms) + 1 in
  let half steps = exp (-.log 2. /. steps) in
  let fd = half 150.
  and fv = half 1800. in
  let other =
    Option.map (fun (t, seed) -> t, Random.State.make [| seed; 2631 |]) future
  in
  let gauss_at i =
    let z = gauss st in
    match other with
    | Some (t, st) when lo + (i * step_ms) > t -> gauss st
    | _ -> z
  in
  let next i f x = (f *. x) +. (sqrt (1. -. (f *. f)) *. gauss_at i) in
  let mu = ref (gauss st)
  and lv = ref (gauss st)
  and z = ref 0. in
  let cum = Array.make n 0. in
  let ticks =
    List.init n (fun i ->
      if p.drift > 0. then mu := next i fd !mu;
      if p.vol_sd > 0. then lv := next i fv !lv;
      let sigma = exp ((p.vol_sd *. !lv) -. (p.vol_sd *. p.vol_sd)) in
      let dz = sigma *. (gauss_at i +. (p.drift *. !mu)) in
      z := !z +. (dz *. step_bp);
      cum.(i) <- !z;
      { M.tk = lo + (i * step_ms)
      ; px = 100_000. *. exp (!z *. 1e-4)
      ; usd = 200_000. +. (120_000. *. Float.abs dz)
      ; aggr = (if dz >= 0. then 1 else -1)
      })
  in
  { tape = ok "tape" (M.tape ~lo ~hi ticks); lo; ticks = Array.of_list ticks; cum }
;;

(* {!Ibit_match.grid} for a tape with a tick every [step_ms], where each feature depends on
   the step alone. Twenty times faster, and a test holds it to the registered one. *)
let grid cmp p =
  let n = Array.length p.ticks in
  let w = M.window_ms / step_ms in
  let m60 =
    Array.init n (fun i ->
      if i < w then nan else 1e4 *. Float.log (p.ticks.(i).px /. p.ticks.(i - w).px))
  in
  let vol i =
    let a = ref 0. in
    for k = 1 to 15 do
      let m = m60.(i - (k * w)) in
      a := !a +. (m *. m)
    done;
    Float.sqrt (!a /. 15.)
  in
  let flow i =
    let a = ref 0. in
    for j = i - w + 1 to i do
      a := !a +. (float_of_int p.ticks.(j).aggr *. p.ticks.(j).usd)
    done;
    !a
  in
  let at t =
    let i = (t - p.lo) / step_ms in
    let x, floor =
      match cmp with
      | M.B0 -> m60.(i), fun () -> M.vol_floor (vol i)
      | M.B1 -> flow i, fun () -> 3_000_000.
    in
    if Float.abs x >= floor ()
    then
      Some
        { M.t; sign = (if x > 0. then A.Up else A.Down); bin = Some (M.vol_bin (vol i)) }
    else None
  in
  List.concat_map
    (fun b ->
       let s = A.block_start_ms day b in
       List.filter_map
         (fun i -> at (s + (1000 * i)))
         (List.init (M.block_ms / 1000) Fun.id))
    [ A.Am; A.Pm ]
;;

(* Enter 5 s after the decision, hold 12 minutes: the interval the matching reserves. *)
let pay p t =
  let at t = p.cum.((t - p.lo) / step_ms) in
  at (t + M.holding_ms) -. at (t + A.horizon_latency_ms)
;;

let five px0 usd =
  Array.init 5 (fun i ->
    let lpx = px0 +. float_of_int i in
    { M.lpx; lsz = usd /. 5. /. lpx })
;;

let structural ?(flow = 4e6) ?(ratio = 20.) ~depleted sid u =
  { M.sid
  ; u
  ; d = u + 11_000
  ; ssign = A.Up
  ; flow_usd = flow
  ; ratio
  ; opp_prior = five 100_001. 1e6
  ; opp_now = five 100_001. (if depleted then 5e5 else 1e6)
  ; fresh = true
  ; aligned = true
  }
;;

let vbin tape t = Option.map M.vol_bin (M.vol tape t)
let pm_start = A.block_start_ms day A.Pm
let is_am t = t < pm_start

(* The S events and the replenished checks. Rises are read off the paying price's own B0
   grid, whose rule (one trailing volatility) contains them. *)
let events st w own own_b0 =
  let rises b =
    let b0 = A.block_start_ms day b in
    let last = b0 + M.block_ms - 800_000 in
    List.filter_map
      (fun (p : M.point) ->
         if p.t < b0 || p.t > last || p.sign <> A.Up
         then None
         else (
           match M.m60 own.tape p.t, M.vol own.tape p.t with
           | Some m, Some v when m >= 1.5 *. M.vol_floor v -> Some p.t
           | _ -> None))
      own_b0
  in
  let start b spread =
    A.block_start_ms day b
    + (1000 * Random.State.int st (1 + int_of_float (spread *. 10_300.)))
  in
  let blocks = [ 0, A.Am; 1, A.Pm ] in
  match w.s_rule with
  | Random_time ->
    List.map (fun (i, b) -> structural ~depleted:true i (start b 1.)) blocks, []
  | First_rise spread ->
    ( List.filter_map
        (fun (i, b) ->
           let from = start b spread in
           List.find_opt (fun t -> t >= from) (rises b)
           |> Option.map (structural ~depleted:true i))
        blocks
    , [] )
  | Coin_label ->
    let shocks =
      List.concat_map
        (fun (i, b) ->
           let _, l =
             List.fold_left
               (fun (until, l) t -> if t >= until then t + 60_000, t :: l else until, l)
               (min_int, [])
               (rises b)
           in
           List.mapi
             (fun j u ->
                (* Sizes vary inside and outside the factor-2 calipers. *)
                let flow = 4e6 *. exp (0.4 *. gauss st)
                and ratio = 20. *. exp (0.2 *. Float.abs (gauss st)) in
                let depleted = Random.State.bool st in
                depleted, i, structural ~flow ~ratio ~depleted ((1000 * i) + j) u)
             (List.rev l))
        blocks
    in
    let first i =
      List.find_map (fun (d, b, x) -> if d && b = i then Some x else None) shocks
    in
    ( List.filter_map first [ 0; 1 ]
    , List.filter_map (fun (d, _, x) -> if d then None else Some x) shocks )
;;

let grids path ~seed =
  let p = priced (Random.State.make [| seed; 2629 |]) path in
  List.map (fun c -> grid c p, fst (ok "grid" (M.grid c p.tape ~day))) [ M.B0; M.B1 ]
;;

type offered =
  | Grid of M.comparator * M.point list
  | Checks of M.structural list

let session ?(full = true) ?future w ~seed i =
  let st = Random.State.make [| seed; i; 2626 |] in
  let own = priced ?future st w.path in
  (* An unrelated price: pays the placebo outcome, and signals when the world says so. *)
  let other = priced ?future st (Option.value ~default:martingale w.signal) in
  let own_b0 = grid M.B0 own in
  let read = if w.signal = None then own else other in
  let b0 = if w.signal = None then own_b0 else grid M.B0 other
  and b1 = grid M.B1 read in
  let s, r = events st w own own_b0 in
  let point (t, bin) = { t; bin; am = is_am t; pay = pay own t } in
  let events =
    List.map (fun (x : M.structural) -> point (x.d, Option.get (vbin own.tape x.d))) s
  in
  let s_in am = List.find_opt (fun (x : M.structural) -> is_am x.d = am) s in
  let matches s offered =
    let b0, b1, r =
      match offered with
      | Grid (M.B0, l) -> l, [], []
      | Grid (M.B1, l) -> [], l, []
      | Checks l -> [], [], l
    in
    (* Structural features and S's bin come from the paying price, as registered. *)
    let rep = ok "match" (M.match_session M.registered own.tape ~day ~s ~b0 ~b1 ~r) in
    List.filter_map
      (fun (x : M.s_result) ->
         let c =
           match offered with
           | Grid (M.B0, _) -> x.b0
           | Grid (M.B1, _) -> x.b1
           | Checks _ -> x.r
         in
         match c.pairing with
         | M.Matched m -> Some (x.s.d, m.ctime)
         | M.Unmatched _ -> None)
      rep.results
  in
  let legs path =
    List.map (fun (d, c) -> { at = d; s = pay path d; c = pay path c; gap_ms = c - d })
  in
  let keep f = function
    | Grid (k, l) -> Grid (k, List.filter (fun (p : M.point) -> f p.t) l)
    | Checks l -> Checks (List.filter (fun (x : M.structural) -> f x.d) l)
  in
  let against f t =
    match s_in (is_am t) with
    | Some x -> f (t - x.d)
    | None -> false
  in
  let side offered =
    let m = matches s offered in
    (* S's exit is [holding_ms] after its decision; a check's shock reads a minute that ends
       11 s before its decision. *)
    let lead =
      match offered with
      | Grid _ -> 0
      | Checks _ -> 11_000
    in
    let clear = M.holding_ms + M.window_ms + lead in
    let only f = if full then legs own (matches s (keep (against f) offered)) else [] in
    let first_later =
      let first time eligible candidates =
        H1_causal.first_after
          ~holding:M.holding_ms
          ~events:(List.map (fun (x : M.structural) -> x.d) s)
          ~candidates
          ~time
          ~eligible:(fun d c -> is_am d = is_am (time c) && eligible d c)
        |> List.map (fun (d, c) -> d, time c)
      in
      legs own
      @@
      match offered with
      | Grid (_, l) ->
        first
          (fun (p : M.point) -> p.t)
          (fun d p -> p.sign = A.Up && p.bin = vbin own.tape d)
          l
      | Checks l ->
        let feat = M.structural_features own.tape in
        first
          (fun (r : M.structural) -> r.d)
          (fun d r ->
             let x = List.find (fun (x : M.structural) -> x.d = d) s in
             match feat x, feat r with
             | Some a, Some b -> a.dbin = b.dbin && M.within_calipers a b
             | _ -> false)
          l
    in
    let no_bin =
      match offered with
      | _ when not full -> []
      | Checks _ -> []
      | Grid (k, l) ->
        let as_s (p : M.point) =
          Option.map
            (fun (x : M.structural) -> { p with bin = vbin own.tape x.d })
            (s_in (is_am p.t))
        in
        legs own (matches s (Grid (k, List.filter_map as_s l)))
    in
    let recentred =
      match offered with
      | _ when not full -> []
      | Checks _ -> []
      | Grid _ ->
        let holdings = List.map (fun (x : M.structural) -> x.d) s in
        List.filter_map
          (fun (d, c) ->
             let pool =
               Array.of_list
                 (D.pool D.default_pool own.tape ~s_holdings:holdings ~decision_ms:d)
             in
             if pool = [||]
             then None
             else (
               let one () =
                 let t = pool.(Random.State.int st (Array.length pool)) in
                 match matches [ structural ~depleted:true 0 (t - 11_000) ] offered with
                 | [ (d, c) ] -> Some (pay own d -. pay own c)
                 | _ -> None
               in
               match List.filter_map one [ (); () ] with
               | [] -> None
               | l ->
                 let c0 = List.fold_left ( +. ) 0. l /. float (List.length l) in
                 Some { at = d; s = pay own d -. pay own c; c = c0; gap_ms = c - d }))
          m
    in
    let candidates =
      List.map point
      @@
      match offered with
      | _ when not full -> []
      | Grid (_, l) ->
        List.filter_map
          (fun (p : M.point) ->
             if p.sign = A.Up then Option.map (fun b -> p.t, b) p.bin else None)
          l
      | Checks l ->
        List.filter_map
          (fun (x : M.structural) -> Option.map (fun b -> x.d, b) (vbin own.tape x.d))
          l
    in
    let strata = Hashtbl.create 8 in
    List.iter
      (fun p ->
         let k = stratum p in
         let y, n = Option.value ~default:(0., 0) (Hashtbl.find_opt strata k) in
         Hashtbl.replace strata k (y +. p.pay, n + 1))
      candidates;
    { registered = legs own m
    ; foreign_pay = legs other m
    ; earlier = only (fun g -> g < 0)
    ; later = only (fun g -> g > 0)
    ; washed = only (fun g -> g >= clear)
    ; first_later
    ; no_bin
    ; recentred
    ; candidates
    ; strata =
        Hashtbl.fold (fun k (y, n) l -> (k, y, n) :: l) strata [] |> List.sort compare
    }
  in
  let cells points =
    let u = ok "universe" (A.universe [ day ]) in
    let r = ok "policy" (M.policy M.registered.policy_cooldown u points) in
    let total f l = List.fold_left (fun a x -> a +. pay own (f x)) 0. l /. 2. in
    ( total (fun (x : M.structural) -> x.d) s
    , total (fun (a : A.admission) -> a.conf.decision_ms) r.admitted )
  in
  (* S is always a buy, so the matcher can only use rises: offering the rest changes
     nothing and costs most of the time. *)
  let ups = List.filter (fun (p : M.point) -> p.sign = A.Up) in
  { events
  ; cells = cells b0, cells b1
  ; b0 = side (Grid (M.B0, ups b0))
  ; b1 = side (Grid (M.B1, ups b1))
  ; r = side (Checks r)
  }
;;

let sessions ?domains ?full w ~seed ~n =
  let domains =
    match domains with
    | Some d -> max 1 d
    | None -> min 8 (Domain.recommended_domain_count ())
  in
  let light (s : side) = { s with candidates = [] } in
  let work k =
    Array.init
      ((n - k + domains - 1) / domains)
      (fun j ->
         let s = session ?full w ~seed ((j * domains) + k) in
         { s with b0 = light s.b0; b1 = light s.b1; r = light s.r })
  in
  let others = List.init (domains - 1) (fun k -> Domain.spawn (fun () -> work (k + 1))) in
  let first = work 0 in
  let parts = Array.of_list (first :: List.map Domain.join others) in
  Array.init n (fun i -> parts.(i mod domains).(i / domains))
;;

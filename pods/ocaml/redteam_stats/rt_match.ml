(* Matched-control bias under a martingale (Wave 23O). One synthetic taker tape per
   session: a print every 2 s, Gaussian log-price steps, no drift, so no strategy earns
   anything before costs. The outcome is the tape's own return over the holding interval,
   which stands in for IBIT with unit beta. Selection runs through the real
   [Ibit_match.grid] and [match_session]. *)

module A = Ibit_admit
module M = Ibit_match
module H = Hl_flow_shock

let step_ms = 2_000

(* 40 bp over 12 minutes, the registration's planning SD. *)
let step_bp = 40. /. sqrt 360.

let gauss st =
  let u = 1. -. Random.State.float st 1. in
  sqrt (-2. *. log u) *. cos (2. *. Float.pi *. Random.State.float st 1.)
;;

let ok name = function
  | Ok x -> x
  | Error _ -> failwith name
;;

let tape_of st day =
  let lo, hi = M.required_span day in
  let hi = hi + M.holding_ms + 60_000 in
  let px = ref 100_000. in
  let ticks =
    List.init
      (((hi - lo) / step_ms) + 1)
      (fun i ->
         let dz = gauss st in
         px := !px *. exp (dz *. step_bp *. 1e-4);
         (* Flow follows the price step, so F60 and M60 share their information. *)
         { M.tk = lo + (i * step_ms)
         ; px = !px
         ; usd = 200_000. +. (120_000. *. Float.abs dz)
         ; aggr = (if dz >= 0. then 1 else -1)
         })
  in
  ok "tape" (M.tape ~lo ~hi ticks)
;;

(* Gross holding return in bp: enter 5 s after the decision, hold 12 minutes. *)
let outcome tape t =
  match M.price tape (t + 5_000), M.price tape (t + M.holding_ms) with
  | Some a, Some b -> 1e4 *. log (b /. a)
  | _ -> failwith "price"
;;

type trigger =
  | Independent (** the S event ignores the price path *)
  | With_momentum
  (** the first second at or after a random start with [M60(u) >= 1.5 v(u)]: a buy shock that
      came with a price rise *)

let five px0 step usd =
  Array.init 5 (fun i ->
    let lpx = px0 +. (float_of_int i *. step) in
    { M.lpx; lsz = usd /. 5. /. lpx })
;;

let structural sid u =
  { M.sid
  ; u
  ; d = u + 11_000
  ; ssign = A.Up
  ; flow_usd = 4e6
  ; ratio = 20.
  ; opp_prior = five 100_001. 1. 1e6
  ; opp_now = five 100_001. 1. 5e5
  ; fresh = true
  ; aligned = true
  }
;;

(* One S per block at most, triggered from a start uniform in the block's first [spread]
   fraction. *)
let events st trig tape day ~spread =
  List.concat_map
    (fun (i, b) ->
       let b0 = A.block_start_ms day b in
       let start = b0 + (1000 * Random.State.int st (int_of_float (spread *. 10_300.))) in
       let last = b0 + M.block_ms - 800_000 in
       let rec find u =
         if u > last
         then None
         else (
           match M.m60 tape u, M.vol tape u with
           | Some m, Some v when m >= 1.5 *. M.vol_floor v -> Some u
           | _ -> find (u + 1000))
       in
       let u =
         match trig with
         | Independent -> Some start
         | With_momentum -> find start
       in
       Option.to_list (Option.map (structural i) u))
    [ 0, A.Am; 1, A.Pm ]
;;

type pair =
  { diff : float
  ; side : M.side
  ; gap_ms : int (** clear time between the two holding intervals *)
  ; day : int
  }

type row =
  { y_s : float
  ; vs_b0 : pair option
  ; vs_b1 : pair option
  }

(* Parent spec 6.6A: each policy trades on its own causal admissions, and a block where it
   stands aside earns zero. Mean over the session's two blocks of S minus the baseline. *)
let policy_gap day tape s points =
  let u = ok "universe" (A.universe [ day ]) in
  let r = ok "policy" (M.policy M.registered.policy_cooldown u points) in
  let total l = List.fold_left (fun a t -> a +. outcome tape t) 0. l in
  (total (List.map (fun (x : M.structural) -> x.d) s)
   -. total (List.map (fun (a : A.admission) -> a.conf.decision_ms) r.admitted))
  /. 2.
;;

let session cfg st trig ~spread day =
  let tape = tape_of st day in
  let s = events st trig tape day ~spread in
  let grid c = fst (ok "grid" (M.grid c tape ~day)) in
  let b0 = grid M.B0
  and b1 = grid M.B1 in
  let rep = ok "match" (M.match_session cfg tape ~day ~s ~b0 ~b1 ~r:[]) in
  let cells = policy_gap day tape s b0, policy_gap day tape s b1 in
  ( cells
  , List.map
      (fun (x : M.s_result) ->
         let y_s = outcome tape x.s.d in
         let pair (c : M.comparison) =
           match c.pairing with
           | M.Unmatched _ -> None
           | M.Matched m ->
             Some
               { diff = y_s -. outcome tape m.ctime
               ; side = m.side
               ; gap_ms = abs (m.ctime - x.s.d) - M.holding_ms
               ; day
               }
         in
         { y_s; vs_b0 = pair x.b0; vs_b1 = pair x.b1 })
      rep.results )
;;

(* Mean and standard error. *)
let mean_se l =
  let n = float_of_int (List.length l) in
  let m = List.fold_left ( +. ) 0. l /. n in
  let v = List.fold_left (fun a x -> a +. ((x -. m) ** 2.)) 0. l /. (n -. 1.) in
  m, sqrt (v /. n), int_of_float n
;;

let day0 = H.days_of_civil 2026 6 10

(* Independent sessions on one calendar date: only the tape differs. *)
let sessions ?(cfg = M.registered) ~seed ~n ~spread trig =
  List.init n (fun i ->
    session cfg (Random.State.make [| seed; i; 230 |]) trig ~spread day0)
;;

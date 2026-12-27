module H = Hl_flow_shock
module A = Ibit_admit

(* Tape *)

type tick =
  { tk : int
  ; px : float
  ; usd : float
  ; aggr : int
  }

let tick_of_trade ~lag_ms (t : H.trade) =
  match H.known_ms ~lag_ms (H.Trade t) with
  | None -> None
  | Some k ->
    Some
      { tk = k
      ; px = t.px
      ; usd = t.px *. t.sz
      ; aggr =
          (match t.aggressor with
           | H.Buy -> 1
           | H.Sell -> -1)
      }
;;

type tape =
  { lo : int
  ; hi : int
  ; ticks : tick array
  }

type tape_error =
  | Unsorted_tick of int
  | Bad_tick of int
  | Outside_span of int
  | Bad_span

let tape_error_name = function
  | Unsorted_tick i -> Printf.sprintf "unsorted_tick index=%d" i
  | Bad_tick i -> Printf.sprintf "bad_tick index=%d" i
  | Outside_span i -> Printf.sprintf "outside_span index=%d" i
  | Bad_span -> "bad_span"
;;

let positive x = Float.is_finite x && x > 0.

let tape ~lo ~hi ticks =
  if lo > hi || hi >= H.embargo_ms
  then Error Bad_span
  else (
    let a = Array.of_list ticks in
    let rec go i =
      if i = Array.length a
      then Ok { lo; hi; ticks = a }
      else (
        let x = a.(i) in
        if not (positive x.px && positive x.usd && (x.aggr = 1 || x.aggr = -1))
        then Error (Bad_tick i)
        else if x.tk < lo || x.tk > hi
        then Error (Outside_span i)
        else if i > 0 && x.tk < a.(i - 1).tk
        then Error (Unsorted_tick i)
        else go (i + 1))
    in
    go 0)
;;

(* Number of ticks known at or before [t]: the index just past the last one. *)
let count_known tp t =
  let a = tp.ticks in
  let rec go l h =
    if l >= h
    then l
    else (
      let m = (l + h) / 2 in
      if a.(m).tk <= t then go (m + 1) h else go l m)
  in
  go 0 (Array.length a)
;;

(* Features *)

let price_max_age_ms = 6_000
let window_ms = 60_000
let lookback_ms = (16 * window_ms) + price_max_age_ms
let covers tp ~from ~until = tp.lo <= from && until <= tp.hi

let price tp t =
  if not (covers tp ~from:(t - price_max_age_ms) ~until:t)
  then None
  else (
    let n = count_known tp t in
    if n = 0
    then None
    else (
      let x = tp.ticks.(n - 1) in
      if t - x.tk <= price_max_age_ms then Some x.px else None))
;;

let m60 tp t =
  match price tp t, price tp (t - window_ms) with
  | Some p, Some p0 -> Some (1e4 *. Float.log (p /. p0))
  | _ -> None
;;

(* Exact sums over (t - 60 s, t], as the detector's: independent of the order of tied
   ticks, and equal to its flow on the same trades. *)
let window_sum tp t value =
  let first = count_known tp (t - window_ms) in
  let last = count_known tp t in
  let ps = ref H.Exact_sum.empty in
  for i = first to last - 1 do
    ps := H.Exact_sum.add !ps (value tp.ticks.(i))
  done;
  H.Exact_sum.total !ps
;;

let f60 tp t = window_sum tp t (fun x -> float_of_int x.aggr *. x.usd)

let v60 tp t =
  let a = window_sum tp t (fun x -> x.usd) in
  if a > 0. then Some (f60 tp t /. a) else None
;;

let vol tp t =
  let rec go k acc =
    if k > 15
    then Some (Float.sqrt (acc /. 15.))
    else (
      match m60 tp (t - (window_ms * k)) with
      | None -> None
      | Some m -> go (k + 1) (acc +. (m *. m)))
  in
  go 1 0.
;;

let vol_floor v = Float.max v 1.

(* For x >= 1, x = m 2^e with m in [0.5, 1), so floor (log2 x) = e - 1 exactly. *)
let vol_bin v = snd (Float.frexp (vol_floor v)) - 1

(* Baseline grids *)

type comparator =
  | B0
  | B1

let comparator_name = function
  | B0 -> "B0"
  | B1 -> "B1"
;;

type point =
  { t : int
  ; sign : A.sign
  ; bin : int option
  }

type grid_tally =
  { evaluated : int
  ; no_momentum : int
  ; no_vol : int
  ; below_rule : int
  ; qualifying_up : int
  ; qualifying_down : int
  ; unbinned : int
  }

let block_ms = 185 * 60_000
let block_end d b = A.block_start_ms d b + block_ms
let trigger_slack_ms = 16_000

let required_span d =
  A.block_start_ms d A.Am - trigger_slack_ms - lookback_ms, block_end d A.Pm
;;

type grid_error = Tape_short of { day : int }

let sign_of x = if x > 0. then A.Up else A.Down
let b1_min_usd = 3_000_000.

let grid cmp tp ~day =
  let lo, hi = required_span day in
  if not (covers tp ~from:lo ~until:hi)
  then Error (Tape_short { day })
  else (
    let ev = ref 0
    and nm = ref 0
    and nv = ref 0
    and br = ref 0
    and up = ref 0
    and dn = ref 0
    and ub = ref 0 in
    let out = ref [] in
    let emit t s bin =
      (match s with
       | A.Up -> incr up
       | A.Down -> incr dn);
      out := { t; sign = s; bin } :: !out
    in
    let eval t =
      incr ev;
      match cmp with
      | B0 ->
        (match m60 tp t with
         | None -> incr nm
         | Some m ->
           (match vol tp t with
            | None -> incr nv
            | Some v ->
              if Float.abs m >= vol_floor v
              then emit t (sign_of m) (Some (vol_bin v))
              else incr br))
      | B1 ->
        let f = f60 tp t in
        if Float.abs f >= b1_min_usd
        then (
          let bin = Option.map vol_bin (vol tp t) in
          if Option.is_none bin then incr ub;
          emit t (sign_of f) bin)
        else incr br
    in
    List.iter
      (fun b ->
         let s = A.block_start_ms day b in
         let rec go t =
           if t < s + block_ms
           then (
             eval t;
             go (t + 1_000))
         in
         go s)
      [ A.Am; A.Pm ];
    Ok
      ( List.rev !out
      , { evaluated = !ev
        ; no_momentum = !nm
        ; no_vol = !nv
        ; below_rule = !br
        ; qualifying_up = !up
        ; qualifying_down = !dn
        ; unbinned = !ub
        } ))
;;

type policy_cooldown =
  | All_sign
  | Buy_only

let policy_cooldown_ms = 900_000

(* As Hl_flow_shock: a point is selected when its time reaches the cooldown end. *)
let policy pc u points =
  let until = ref min_int in
  let confs =
    List.filter_map
      (fun p ->
         let counts =
           match pc, p.sign with
           | All_sign, _ | Buy_only, A.Up -> true
           | Buy_only, A.Down -> false
         in
         if counts && p.t >= !until
         then (
           until := p.t + policy_cooldown_ms;
           Some { A.cid = p.t; decision_ms = p.t; sign = p.sign })
         else None)
      points
  in
  A.admit u confs
;;

(* Structural checks and the shadow *)

type level =
  { lpx : float
  ; lsz : float
  }

type structural =
  { sid : int
  ; u : int
  ; d : int
  ; ssign : A.sign
  ; flow_usd : float
  ; ratio : float
  ; opp_prior : level array
  ; opp_now : level array
  ; fresh : bool
  ; aligned : bool
  }

type label =
  | Depleted
  | Replenished

(* Matching copy of PR 19's [Hl_flow_shock.decimal]/[exact_depth]/[depleted] (4321aca),
   so this label and the registered detector decide the same books the same way. Each
   price and size is read back as the shortest decimal that parses to the same float (the
   exchange's own string when it has at most 15 significant digits); products, sums and
   the 4/5 comparison are exact rationals. No tolerance. *)
let decimal x =
  let rec go p =
    let s = Printf.sprintf "%.*e" (p - 1) x in
    if p >= 17 || Float.equal (float_of_string s) x then s else go (p + 1)
  in
  let s = go 1 in
  let i = String.index s 'e' in
  let mant = String.sub s 0 i in
  let ex = String.sub s (i + 1) (String.length s - i - 1) in
  let ex =
    int_of_string (if ex.[0] = '+' then String.sub ex 1 (String.length ex - 1) else ex)
  in
  let frac =
    match String.index_opt mant '.' with
    | Some j -> String.length mant - j - 1
    | None -> 0
  in
  let z = Z.of_string (String.concat "" (String.split_on_char '.' mant)) in
  let e = ex - frac in
  if e >= 0
  then Q.of_bigint (Z.mul z (Z.pow (Z.of_int 10) e))
  else Q.make z (Z.pow (Z.of_int 10) (-e))
;;

let depth_levels = 5

let exact_depth side =
  Array.fold_left
    (fun a l -> Q.add a (Q.mul (decimal l.lpx) (decimal l.lsz)))
    Q.zero
    (Array.sub side 0 (min depth_levels (Array.length side)))
;;

let refill_frac = Q.of_ints 4 5

let label s =
  if Q.lt (exact_depth s.opp_now) (Q.mul refill_frac (exact_depth s.opp_prior))
  then Depleted
  else Replenished
;;

let shadow_cooldown_ms = 60_000

type anchor =
  | Anchor_check
  | Anchor_trigger

type shadow_drop =
  | Below_trigger
  | Suppressed
  | Not_fresh
  | Not_aligned

let shadow_drop_name = function
  | Below_trigger -> "below_trigger"
  | Suppressed -> "suppressed"
  | Not_fresh -> "not_fresh"
  | Not_aligned -> "not_aligned"
;;

type shadow_error =
  | Shadow_unsorted of int
  | Bad_structural of int

let shadow_error_name = function
  | Shadow_unsorted i -> Printf.sprintf "shadow_unsorted sid=%d" i
  | Bad_structural i -> Printf.sprintf "bad_structural sid=%d" i
;;

let level_ok l = positive l.lpx && positive l.lsz

let valid_structural s =
  positive s.flow_usd
  && positive s.ratio
  && Array.length s.opp_prior > 0
  && Array.for_all level_ok s.opp_prior
  && Array.for_all level_ok s.opp_now
  && s.d > s.u
;;

let trigger_ratio_min = 16.

let shadow anchor xs =
  let rec go prev until kept dropped = function
    | [] -> Ok (List.rev kept, List.rev dropped)
    | s :: rest ->
      if not (valid_structural s)
      then Error (Bad_structural s.sid)
      else if s.u < prev
      then Error (Shadow_unsorted s.sid)
      else (
        let drop why = go s.u until kept ((s, why) :: dropped) rest in
        if s.flow_usd < b1_min_usd || s.ratio < trigger_ratio_min
        then drop Below_trigger
        else if s.u < until
        then drop Suppressed
        else if not s.fresh
        then drop Not_fresh
        else if not s.aligned
        then drop Not_aligned
        else (
          let a =
            match anchor with
            | Anchor_check -> s.d
            | Anchor_trigger -> s.u
          in
          go s.u (a + shadow_cooldown_ms) ((s, label s) :: kept) dropped rest))
  in
  go min_int min_int [] [] xs
;;

(* Matching *)

type s_overlap =
  | All_s_holdings
  | Own_holding

type config =
  { s_overlap : s_overlap
  ; shadow_anchor : anchor
  ; policy_cooldown : policy_cooldown
  }

let registered =
  { s_overlap = All_s_holdings; shadow_anchor = Anchor_check; policy_cooldown = All_sign }
;;

let holding_ms = A.horizon_latency_ms + A.horizon_ms

type sfeat =
  { flow : float
  ; q : float
  ; lf : float
  ; lq : float
  ; mom : float
  ; ret : float
  ; dbin : int
  }

let sgn = function
  | A.Up -> 1.
  | A.Down -> -1.
;;

let structural_features tp s =
  match m60 tp s.u, vol tp s.u, price tp s.u, price tp s.d, vol tp s.d with
  | Some m, Some vu, Some pu, Some pd, Some vd ->
    let fl = vol_floor vu in
    Some
      { flow = s.flow_usd
      ; q = s.ratio
      ; lf = Float.log s.flow_usd
      ; lq = Float.log s.ratio
      ; mom = sgn s.ssign *. m /. fl
      ; ret = 1e4 *. sgn s.ssign *. Float.log (pd /. pu) /. fl
      ; dbin = vol_bin vd
      }
  | _ -> None
;;

let sq x = x *. x

let distance a ta b tb =
  sq (a.lf -. b.lf)
  +. sq (a.lq -. b.lq)
  +. sq (a.mom -. b.mom)
  +. sq (a.ret -. b.ret)
  +. sq (float_of_int (ta - tb) /. float_of_int block_ms)
;;

(* |log(x/y)| <= log 2, i.e. max <= 2 min; doubling is exact. *)
let within_factor_2 x y = x <= 2. *. y && y <= 2. *. x

let within_calipers (a : sfeat) (b : sfeat) =
  within_factor_2 a.flow b.flow
  && within_factor_2 a.q b.q
  && Float.abs (a.mom -. b.mom) <= 1.
;;

type side =
  | Earlier
  | Later

type matched =
  { cid : int
  ; ctime : int
  ; side : side
  ; dist : float
  }

type funnel =
  { in_cell : int
  ; in_bin : int
  ; unused : int
  ; non_overlapping : int
  ; within_calipers : int
  }

type stage =
  | Cell
  | Bin
  | Reuse
  | Overlap
  | Caliper

let stage_name = function
  | Cell -> "cell"
  | Bin -> "bin"
  | Reuse -> "reuse"
  | Overlap -> "overlap"
  | Caliper -> "caliper"
;;

type unmatched =
  | S_unbinned
  | S_features_missing
  | Emptied_at of stage

let all_unmatched =
  [ S_unbinned
  ; S_features_missing
  ; Emptied_at Cell
  ; Emptied_at Bin
  ; Emptied_at Reuse
  ; Emptied_at Overlap
  ; Emptied_at Caliper
  ]
;;

let unmatched_name = function
  | S_unbinned -> "s_unbinned"
  | S_features_missing -> "s_features_missing"
  | Emptied_at st -> "emptied_at_" ^ stage_name st
;;

type pairing =
  | Matched of matched
  | Unmatched of unmatched

type comparison =
  { pairing : pairing
  ; funnel : funnel
  }

type s_result =
  { s : structural
  ; date : int
  ; block : A.block
  ; b0 : comparison
  ; b1 : comparison
  ; r : comparison
  }

type counts =
  { matched : int
  ; earlier : int
  ; later : int
  ; unmatched : (unmatched * int) list
  }

type report =
  { results : s_result list
  ; b0_counts : counts
  ; b1_counts : counts
  ; r_counts : counts
  ; support : Ibit_support.event list
  }

type match_error =
  | Tape_short_for of int
  | S_unsorted of int
  | Duplicate_sid of int
  | S_not_buy of int
  | S_not_depleted of int
  | S_outside_session of int
  | R_not_replenished of int
  | Point_outside_session of int

let match_error_name = function
  | Tape_short_for d -> Printf.sprintf "tape_short day=%d" d
  | S_unsorted i -> Printf.sprintf "s_unsorted sid=%d" i
  | Duplicate_sid i -> Printf.sprintf "duplicate_sid sid=%d" i
  | S_not_buy i -> Printf.sprintf "s_not_buy sid=%d" i
  | S_not_depleted i -> Printf.sprintf "s_not_depleted sid=%d" i
  | S_outside_session i -> Printf.sprintf "s_outside_session sid=%d" i
  | R_not_replenished i -> Printf.sprintf "r_not_replenished sid=%d" i
  | Point_outside_session t -> Printf.sprintf "point_outside_session t=%d" t
;;

(* A candidate as the matcher sees it: no outcome, quote or book field. *)
type cand =
  { cid : int
  ; ctime : int
  ; csign : A.sign
  ; cblock : A.block
  ; cbin : int option
  ; cfeat : sfeat option (* R only *)
  }

let in_session day t =
  match A.block_of t with
  | Some b when H.et_day t = day -> Some b
  | _ -> None
;;

let overlaps a b = a <= b + holding_ms && b <= a + holding_ms

let first_error checks =
  List.fold_left (fun acc c -> if Option.is_some acc then acc else c ()) None checks
;;

let duplicate xs =
  let seen = Hashtbl.create 16 in
  List.find_map
    (fun s ->
       if Hashtbl.mem seen s.sid
       then Some s.sid
       else (
         Hashtbl.add seen s.sid ();
         None))
    xs
;;

let empty_funnel =
  { in_cell = 0; in_bin = 0; unused = 0; non_overlapping = 0; within_calipers = 0 }
;;

(* One comparator's choice for one S event. [score] ranks survivors (smaller wins);
   remaining ties go to the earlier control, then the smaller id. *)
let choose ~used ~blocked ~calipers ~score ~sblock ~ssign ~sbin ~sd cands =
  let cell = List.filter (fun c -> c.cblock = sblock && c.csign = ssign) cands in
  let bin = List.filter (fun c -> c.cbin = Some sbin) cell in
  let unused = List.filter (fun c -> not (Hashtbl.mem used c.cid)) bin in
  let free = List.filter (fun c -> not (List.exists (overlaps c.ctime) blocked)) unused in
  let ok = List.filter calipers free in
  let funnel =
    { in_cell = List.length cell
    ; in_bin = List.length bin
    ; unused = List.length unused
    ; non_overlapping = List.length free
    ; within_calipers = List.length ok
    }
  in
  let better (sa, a) (sb, b) =
    if sa <> sb
    then sa < sb
    else if a.ctime <> b.ctime
    then a.ctime < b.ctime
    else a.cid < b.cid
  in
  let best =
    List.fold_left
      (fun acc c ->
         let x = score c, c in
         match acc with
         | Some y when not (better x y) -> acc
         | _ -> Some x)
      None
      ok
  in
  let pairing =
    match best with
    | Some (sc, c) ->
      Matched
        { cid = c.cid
        ; ctime = c.ctime
        ; side = (if c.ctime < sd then Earlier else Later)
        ; dist = sc
        }
    | None ->
      let stage =
        if funnel.in_cell = 0
        then Cell
        else if funnel.in_bin = 0
        then Bin
        else if funnel.unused = 0
        then Reuse
        else if funnel.non_overlapping = 0
        then Overlap
        else Caliper
      in
      Unmatched (Emptied_at stage)
  in
  { pairing; funnel }
;;

let tally comps =
  let matched = ref 0
  and earlier = ref 0
  and later = ref 0 in
  let reasons = List.map (fun r -> r, ref 0) all_unmatched in
  List.iter
    (fun c ->
       match c.pairing with
       | Matched m ->
         incr matched;
         (match m.side with
          | Earlier -> incr earlier
          | Later -> incr later)
       | Unmatched w -> incr (List.assoc w reasons))
    comps;
  { matched = !matched
  ; earlier = !earlier
  ; later = !later
  ; unmatched = List.map (fun (r, n) -> r, !n) reasons
  }
;;

let match_session cfg tp ~day ~s ~b0 ~b1 ~r =
  let lo, hi = required_span day in
  let points = b0 @ b1 in
  let err =
    first_error
      [ (fun () ->
          if covers tp ~from:lo ~until:hi then None else Some (Tape_short_for day))
      ; (fun () -> Option.map (fun i -> Duplicate_sid i) (duplicate s))
      ; (fun () -> Option.map (fun i -> Duplicate_sid i) (duplicate r))
      ; (fun () ->
          let rec go prev = function
            | [] -> None
            | x :: rest -> if x.d < prev then Some (S_unsorted x.sid) else go x.d rest
          in
          go min_int s)
      ; (fun () ->
          List.find_map
            (fun x ->
               if x.ssign <> A.Up
               then Some (S_not_buy x.sid)
               else if label x <> Depleted
               then Some (S_not_depleted x.sid)
               else if Option.is_none (in_session day x.d)
               then Some (S_outside_session x.sid)
               else None)
            s)
      ; (fun () ->
          List.find_map
            (fun x ->
               if label x <> Replenished then Some (R_not_replenished x.sid) else None)
            r)
      ; (fun () ->
          List.find_map
            (fun (p : point) ->
               if Option.is_none (in_session day p.t)
               then Some (Point_outside_session p.t)
               else None)
            points)
      ]
  in
  match err with
  | Some e -> Error e
  | None ->
    let of_points pts =
      List.map
        (fun (p : point) ->
           { cid = p.t
           ; ctime = p.t
           ; csign = p.sign
           ; cblock = Option.get (in_session day p.t)
           ; cbin = p.bin
           ; cfeat = None
           })
        pts
    in
    (* R candidates are the replenished checks decided in this session's blocks. *)
    let rc =
      List.filter_map
        (fun x ->
           match in_session day x.d with
           | None -> None
           | Some b ->
             let f = structural_features tp x in
             Some
               { cid = x.sid
               ; ctime = x.d
               ; csign = x.ssign
               ; cblock = b
               ; cbin = Option.map (fun f -> f.dbin) f
               ; cfeat = f
               })
        r
    in
    let cb0 = of_points b0
    and cb1 = of_points b1 in
    let used0 = Hashtbl.create 16
    and used1 = Hashtbl.create 16
    and usedr = Hashtbl.create 16 in
    let taken0 = ref []
    and takenr = ref []
    and taken1 = ref [] in
    let blocked taken x =
      match cfg.s_overlap with
      | All_s_holdings -> List.map (fun y -> y.d) s @ !taken
      | Own_holding -> x.d :: !taken
    in
    let record used taken = function
      | { pairing = Matched m; _ } ->
        Hashtbl.add used m.cid ();
        taken := m.ctime :: !taken
      | _ -> ()
    in
    let unmatched w = { pairing = Unmatched w; funnel = empty_funnel } in
    let results =
      List.map
        (fun x ->
           let sblock = Option.get (in_session day x.d) in
           let sv = vol tp x.d in
           let sf = structural_features tp x in
           let clock (c : cand) = float_of_int (abs (c.ctime - x.d)) in
           let pick used taken ~calipers ~score cands sbin =
             choose
               ~used
               ~blocked:(blocked taken x)
               ~calipers
               ~score
               ~sblock
               ~ssign:x.ssign
               ~sbin
               ~sd:x.d
               cands
           in
           let b0c, b1c =
             match sv with
             | None -> unmatched S_unbinned, unmatched S_unbinned
             | Some v ->
               let bin = vol_bin v in
               let all _ = true in
               ( pick used0 taken0 ~calipers:all ~score:clock cb0 bin
               , pick used1 taken1 ~calipers:all ~score:clock cb1 bin )
           in
           let rcmp =
             match sv, sf with
             | None, _ -> unmatched S_unbinned
             | Some _, None -> unmatched S_features_missing
             | Some _, Some f ->
               let feat (c : cand) = Option.get c.cfeat in
               pick
                 usedr
                 takenr
                 ~calipers:(fun c -> within_calipers f (feat c))
                 ~score:(fun c -> distance f x.d (feat c) c.ctime)
                 rc
                 f.dbin
           in
           record used0 taken0 b0c;
           record used1 taken1 b1c;
           record usedr takenr rcmp;
           { s = x
           ; date = x.d / 86_400_000
           ; block = sblock
           ; b0 = b0c
           ; b1 = b1c
           ; r = rcmp
           })
        s
    in
    let is_m c =
      match c.pairing with
      | Matched _ -> true
      | Unmatched _ -> false
    in
    Ok
      { results
      ; b0_counts = tally (List.map (fun x -> x.b0) results)
      ; b1_counts = tally (List.map (fun x -> x.b1) results)
      ; r_counts = tally (List.map (fun x -> x.r) results)
      ; support =
          List.map
            (fun x ->
               { Ibit_support.eid = x.s.sid
               ; date = x.date
               ; b0 = is_m x.b0
               ; b1 = is_m x.b1
               ; r = is_m x.r
               })
            results
      }
;;

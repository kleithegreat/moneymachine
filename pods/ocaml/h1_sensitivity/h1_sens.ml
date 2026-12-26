module I = Ibit_infer

type study =
  { obs : I.obs list
  ; missing : int list
  }

type registered =
  { n : int
  ; mean : float
  ; sd : float
  ; lcb : float
  ; ucb : float
  ; n_eff : float
  ; weeks : int
  }

type target =
  | Mean
  | Bound

let ( let* ) = Result.bind
let zs os = List.map (fun (o : I.obs) -> o.z) os
let sum = List.fold_left ( +. ) 0.
let avg l = sum l /. float (List.length l)
let infer os = Result.map_error I.failure_to_string (I.mean_inference os)

let registered os =
  let* m = infer os in
  Ok
    { n = m.n
    ; mean = m.mean
    ; sd = m.sd
    ; lcb = m.lcb95
    ; ucb = Float.max ((2. *. m.mean) -. m.by_day.lcb) ((2. *. m.mean) -. m.by_week.lcb)
    ; n_eff = m.n_eff
    ; weeks = m.weeks
    }
;;

let t975 df = I.t_quantile ~df 0.975

(* ---- Weeks ---- *)

let inflation ~weeks rho =
  let g = float weeks in
  let s = ref 0. in
  for k = 1 to weeks - 1 do
    s := !s +. ((1. -. (float k /. g)) *. (rho ** float k))
  done;
  1. +. (2. *. !s)
;;

type weeks =
  { lag1 : float
  ; lag1_se : float
  ; rho_tip : float option
  ; blocks : (int * float) list
  ; grouped : float option
  }

(* Largest [x] in [lo, hi] with [f x], given that [f] holds at [lo] and changes once. *)
let last_true f lo hi =
  let lo = ref lo
  and hi = ref hi in
  for _ = 1 to 45 do
    let m = 0.5 *. (!lo +. !hi) in
    if f m then lo := m else hi := m
  done;
  !lo
;;

(* Totals by key, ascending. *)
let totals key value os =
  let t = Hashtbl.create 64 in
  List.iter
    (fun o ->
       let k = key o in
       Hashtbl.replace t k (value o +. Option.value ~default:0. (Hashtbl.find_opt t k)))
    os;
  Hashtbl.fold (fun k v l -> (k, v) :: l) t [] |> List.sort compare
;;

let week (o : I.obs) = o.week

(* The registered clustered bound at any other clustering. *)
let clustered os key =
  let n = float (List.length os) in
  let mean = avg (zs os) in
  let u = List.map snd (totals key (fun (o : I.obs) -> o.z -. mean) os) in
  let g = List.length u in
  if g < 2
  then nan
  else (
    let ss = sum (List.map (fun x -> x *. x) u) in
    let se = sqrt (float g /. float (g - 1) *. ss) /. n in
    mean -. (t975 (g - 1) *. se))
;;

let groups_of_weeks = 7

let weeks os =
  let* m = infer os in
  let u = totals week (fun (o : I.obs) -> o.z -. m.mean) os in
  let ss = sum (List.map (fun (_, x) -> x *. x) u) in
  let near =
    List.filter_map
      (fun (w, x) -> Option.map (fun y -> x *. y) (List.assoc_opt (w + 1) u))
      u
  in
  let first = fst (List.hd u) in
  let weeks = List.length u in
  let bound rho =
    m.mean -. (t975 (weeks - 1) *. m.by_week.se *. sqrt (inflation ~weeks rho))
  in
  let rho_tip =
    if m.lcb95 <= 0. || bound 0.95 > 0.
    then None
    else Some (last_true (fun r -> bound r > 0.) 0. 0.95)
  in
  let grouped =
    let all = List.map fst u in
    let size = float weeks /. float groups_of_weeks in
    let index w =
      let rec go i = function
        | [] -> i
        | x :: r -> if x = w then i else go (i + 1) r
      in
      min (groups_of_weeks - 1) (int_of_float (float (go 0 all) /. size))
    in
    let place = List.map (fun w -> w, index w) all in
    let by o = List.assoc (week o) place in
    let s = totals by (fun (o : I.obs) -> o.z) os
    and c = totals by (fun _ -> 1.) os in
    if List.length s < groups_of_weeks
    then None
    else (
      let means = List.map2 (fun (_, a) (_, b) -> a /. b) s c in
      let q = float groups_of_weeks in
      let mu = avg means in
      let v = sum (List.map (fun x -> (x -. mu) ** 2.) means) /. (q -. 1.) in
      Some (mu -. (t975 (groups_of_weeks - 1) *. sqrt (v /. q))))
  in
  Ok
    { lag1 = (if ss > 0. then sum near /. ss else nan)
    ; lag1_se = 1. /. sqrt (float (max 1 (List.length near)))
    ; rho_tip
    ; blocks =
        List.map (fun k -> k, clustered os (fun o -> (week o - first) / k)) [ 2; 4 ]
    ; grouped
    }
;;

(* ---- Missing and unseen outcomes ---- *)

let median l =
  let a = Array.of_list l in
  Array.sort compare a;
  let n = Array.length a in
  if n mod 2 = 1 then a.(n / 2) else 0.5 *. (a.((n / 2) - 1) +. a.(n / 2))
;;

let rank os v =
  let l = zs os in
  float (List.length (List.filter (fun z -> z <= v) l)) /. float (List.length l)
;;

let era_on os day =
  match List.find_opt (fun (o : I.obs) -> o.day = day) os with
  | Some o -> o.era
  | None ->
    (match Ibit_admit.era_of_date day with
     | Some Ibit_admit.Fast -> I.Fast
     | _ -> I.Slow)
;;

let with_extra os extra =
  os
  @ List.map
      (fun (day, z) -> { I.z; day; week = I.week_of_day day; era = era_on os day })
      extra
;;

let bound_with os extra =
  match I.mean_inference (with_extra os extra) with
  | Ok m -> Some m.lcb95
  | Error _ -> None
;;

let tip target os days =
  let k = float (List.length days) in
  if days = []
  then None
  else (
    match target with
    | Mean -> Some (-.sum (zs os) /. k)
    | Bound ->
      let mean = avg (zs os) in
      let above v =
        match bound_with os (List.map (fun d -> d, v) days) with
        | Some l -> l > 0.
        | None -> false
      in
      if not (above mean)
      then None
      else (
        (* Far enough down the mean itself is below zero. *)
        let low = (-.sum (zs os) /. k) -. 1. in
        Some (-.last_true (fun x -> above (-.x)) (-.mean) (-.low))))
;;

type missing =
  { m : int
  ; tip_mean : float option
  ; tip_bound : float option
  ; tip_bound_rank : float option
  ; if_least : float option
  ; if_mirrored : float option
  }

let imputed how s =
  let m = List.length s.missing in
  match List.sort compare (zs s.obs) with
  | [] -> None
  | _ when m = 0 -> None
  | least :: _ as l ->
    (match how with
     | `Worst_seen -> bound_with s.obs (List.map (fun d -> d, least) s.missing)
     | `Mirrored when List.length l < m -> None
     | `Mirrored ->
       let med = median l in
       let best = List.filteri (fun i _ -> i < m) (List.rev l) in
       bound_with s.obs (List.map2 (fun d z -> d, (2. *. med) -. z) s.missing best))
;;

let missing s =
  let m = List.length s.missing in
  if m = 0 || s.obs = []
  then
    { m
    ; tip_mean = None
    ; tip_bound = None
    ; tip_bound_rank = None
    ; if_least = None
    ; if_mirrored = None
    }
  else (
    let tip_bound = tip Bound s.obs s.missing in
    { m
    ; tip_mean = tip Mean s.obs s.missing
    ; tip_bound
    ; tip_bound_rank = Option.map (rank s.obs) tip_bound
    ; if_least = imputed `Worst_seen s
    ; if_mirrored = imputed `Mirrored s
    })
;;

(* ---- Tails ---- *)

type tails =
  { skew : float
  ; johnson_day : float
  ; johnson_week : float
  ; johnson_above : bool
  ; drop_best : int option
  ; one_more : float option
  ; rare_loss : float option
  }

let moments l =
  let n = float (List.length l) in
  let m = avg l in
  let p k = sum (List.map (fun x -> (x -. m) ** k) l) in
  m, p 2. /. (n -. 1.), p 3. /. n, n
;;

(* Johnson (1978): the sample's own skewness moves the [t] of a mean against zero. *)
let johnson_t l =
  let m, v, m3, n = moments l in
  (m +. (m3 /. (6. *. v *. n)) +. (m3 *. m *. m /. (3. *. v *. v))) *. sqrt (n /. v)
;;

let johnson os =
  let by key =
    let l = List.map snd (totals key (fun (o : I.obs) -> o.z) os) in
    johnson_t l, t975 (List.length l - 1)
  in
  let jd, cd = by (fun (o : I.obs) -> o.day)
  and jw, cw = by week in
  jd, jw, jd > cd && jw > cw
;;

let without_best k os =
  List.stable_sort (fun (a : I.obs) b -> compare b.z a.z) os
  |> List.filteri (fun i _ -> i >= k)
;;

(* Fewest removals, up to a tenth, after which [bound] is at or below zero. *)
let fewest n bound =
  let rec go k =
    if k > n / 10
    then None
    else (
      match bound k with
      | Some l when l > 0. -> go (k + 1)
      | Some _ -> Some k
      | None -> None)
  in
  go 0
;;

let tails os =
  let* m = infer os in
  let _, v, m3, _ = moments (zs os) in
  let johnson_day, johnson_week, johnson_above = johnson os in
  let last = List.fold_left (fun a (o : I.obs) -> max a o.day) min_int os in
  Ok
    { skew = m3 /. (v ** 1.5)
    ; johnson_day
    ; johnson_week
    ; johnson_above
    ; drop_best =
        fewest m.n (fun k ->
          Result.to_option
            (Result.map
               (fun (m : I.mean_inference) -> m.lcb95)
               (I.mean_inference (without_best k os))))
    ; one_more = tip Bound os [ last ]
    ; rare_loss = (if m.mean > 0. then Some (-.m.mean *. float m.n /. 3.) else None)
    }
;;

(* ---- Leverage ---- *)

type leverage =
  { beta : float
  ; lcb : float
  ; jackknife : float option
  ; week_range : (float * float) option
  ; effective_weeks : float
  ; top_week : float
  ; drop_pairs : int option
  }

let leverage ?(days = true) (ps : I.pair list) =
  let fit ps = Result.map_error I.failure_to_string (I.structural_regression ps) in
  let* r = fit ps in
  let without key =
    let ids = List.sort_uniq compare (List.map key ps) in
    let refits =
      List.map
        (fun k ->
           Result.map
             (fun (x : I.regression) -> x.beta)
             (fit (List.filter (fun p -> key p <> k) ps)))
        ids
    in
    if List.for_all Result.is_ok refits
    then Some (List.map Result.get_ok refits)
    else None
  in
  let bound betas =
    let g = float (List.length betas) in
    let ss = sum (List.map (fun b -> (b -. r.beta) ** 2.) betas) in
    r.beta -. (t975 (List.length betas - 1) *. sqrt ((g -. 1.) /. g *. ss))
  in
  let by_week = without (fun (p : I.pair) -> p.pweek) in
  let by_day = if days then without (fun (p : I.pair) -> p.pday) else by_week in
  let w = r.design.intercept_weights in
  let shares =
    let t = Hashtbl.create 32 in
    List.iteri
      (fun i (p : I.pair) ->
         Hashtbl.replace
           t
           p.pweek
           ((w.(i) *. w.(i)) +. Option.value ~default:0. (Hashtbl.find_opt t p.pweek)))
      ps;
    let l = Hashtbl.fold (fun _ v l -> v :: l) t [] in
    let all = sum l in
    List.map (fun v -> v /. all) l
  in
  let ranked =
    List.mapi (fun i p -> r.design.leverage.(i), p) ps
    |> List.stable_sort (fun (a, _) (b, _) -> compare b a)
    |> List.map snd
  in
  Ok
    { beta = r.beta
    ; lcb = r.reg_lcb95
    ; jackknife =
        (match by_week, by_day with
         | Some a, Some b -> Some (Float.min (bound a) (bound b))
         | _ -> None)
    ; week_range =
        Option.map
          (fun l ->
             List.fold_left Float.min infinity l, List.fold_left Float.max neg_infinity l)
          by_week
    ; effective_weeks = 1. /. sum (List.map (fun s -> s *. s) shares)
    ; top_week = List.fold_left Float.max 0. shares
    ; drop_pairs =
        fewest (List.length ps) (fun k ->
          Result.to_option
            (Result.map
               (fun (x : I.regression) -> x.reg_lcb95)
               (fit (List.filteri (fun i _ -> i >= k) ranked))))
    }
;;

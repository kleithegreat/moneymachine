(* Reproducible null worlds for [Ibit_infer] (Wave 23O). The true effect is zero in every
   one, so a lower bound above zero or a small p-value is a false positive. *)

module I = Ibit_infer
module H = Hl_flow_shock

type tail =
  | Normal
  | T3 (** Student t with 3 degrees of freedom, scaled to unit variance *)
  | Skew (** centered exponential: rare large gains, frequent small losses *)
  | Loss_skew (** its negative *)

type world =
  { name : string
  ; n : int (** events *)
  ; weeks : int
  ; day_share : float (** variance shared by a session *)
  ; week_share : float (** variance shared by a calendar week *)
  ; week_ar : float (** correlation of successive weeks' shared part *)
  ; tail : tail
  ; slow_sd : float (** slow-era SD relative to the fast era *)
  ; k : int (** regression controls *)
  ; hot : bool (** heavy-tailed controls shared within a week: high leverage *)
  }

let sd_bp = 40.

let gauss st =
  let u = 1. -. Random.State.float st 1. in
  sqrt (-2. *. log u) *. cos (2. *. Float.pi *. Random.State.float st 1.)
;;

let draw st = function
  | Normal -> gauss st
  | T3 ->
    let c = List.fold_left (fun a _ -> a +. (gauss st ** 2.)) 0. [ 1; 2; 3 ] in
    gauss st /. sqrt (c /. 3.) /. sqrt 3.
  | Skew -> -.log (1. -. Random.State.float st 1.) -. 1.
  | Loss_skew -> 1. +. log (1. -. Random.State.float st 1.)
;;

(* Monday 2026-04-06. Slow era from 2026-06-16, as registered. *)
let monday = H.days_of_civil 2026 4 6
let slow = H.days_of_civil 2026 6 16

(* [n] events over [weeks] five-day weeks spread evenly over the 30-week window, one or
   two per session. *)
let pairs st w =
  let ar = ref (gauss st) in
  let week_part =
    Array.init w.weeks (fun _ ->
      ar := (w.week_ar *. !ar) +. (sqrt (1. -. (w.week_ar ** 2.)) *. gauss st);
      !ar)
  in
  let heavy = Array.init w.weeks (fun _ -> Array.init w.k (fun _ -> draw st T3)) in
  let slots = Array.init (w.weeks * 10) Fun.id in
  for i = 0 to w.n - 1 do
    let j = i + Random.State.int st (Array.length slots - i) in
    let t = slots.(i) in
    slots.(i) <- slots.(j);
    slots.(j) <- t
  done;
  let day_part = Hashtbl.create 64 in
  Array.sub slots 0 w.n
  |> Array.to_list
  |> List.sort compare
  |> List.map (fun s ->
    let wk = s / 10 in
    let day = monday + (7 * (wk * 30 / w.weeks)) + (s mod 10 / 2) in
    let dp =
      match Hashtbl.find_opt day_part day with
      | Some x -> x
      | None ->
        let x = gauss st in
        Hashtbl.replace day_part day x;
        x
    in
    let own = 1. -. w.day_share -. w.week_share in
    let e =
      (sqrt own *. draw st w.tail)
      +. (sqrt w.day_share *. dp)
      +. (sqrt w.week_share *. week_part.(wk))
    in
    let slow = day >= slow in
    { I.d = (sd_bp *. e *. if slow then w.slow_sd else 1.)
    ; dx =
        Array.init w.k (fun c ->
          if w.hot then heavy.(wk).(c) +. (0.3 *. draw st T3) else gauss st)
    ; pday = day
    ; pweek = I.week_of_day day
    ; pera = (if slow then I.Slow else I.Fast)
    })
;;

let obs ps =
  List.map
    (fun (p : I.pair) -> { I.z = p.d; day = p.pday; week = p.pweek; era = p.pera })
    ps
;;

(* Drop the worst [share] of outcomes, as failed quotes that coincide with losses would. *)
let drop_worst share ps =
  let l = List.sort (fun (a : I.pair) b -> compare a.d b.d) ps in
  let k = int_of_float (share *. float_of_int (List.length l)) in
  List.filteri (fun i _ -> i >= k) l
;;

type tally =
  { mutable sims : int
  ; mutable mean_lcb : int
  ; mutable supported : int (** measured N_eff and date/week floors met *)
  ; mutable mean_and_support : int
  ; mutable reg_lcb : int
  ; mutable flip : int
  ; mutable wild : int
  ; mutable structural : int (** regression bound and both p-values *)
  ; mutable failed : int
  ; mutable n_eff : float list
  }

let simulate ?(missing = 0.) ~seed ~sims ~reps w =
  let t =
    { sims
    ; mean_lcb = 0
    ; supported = 0
    ; mean_and_support = 0
    ; reg_lcb = 0
    ; flip = 0
    ; wild = 0
    ; structural = 0
    ; failed = 0
    ; n_eff = []
    }
  in
  for i = 1 to sims do
    let st = Random.State.make [| seed; i; 2315 |] in
    let ps = pairs st w in
    let ps = if missing > 0. then drop_worst missing ps else ps in
    (match I.mean_inference (obs ps) with
     | Error _ -> t.failed <- t.failed + 1
     | Ok m ->
       let up = m.lcb95 > 0. in
       let sup = I.support_gate ~structural:false "x" m = I.Met in
       if up then t.mean_lcb <- t.mean_lcb + 1;
       if sup then t.supported <- t.supported + 1;
       if up && sup then t.mean_and_support <- t.mean_and_support + 1;
       t.n_eff <- m.n_eff :: t.n_eff);
    if reps > 0
    then (
      match
        I.structural_regression ps, I.week_sign_flip ~reps ps, I.wild_bootstrap ~reps ps
      with
      | Ok r, Ok f, Ok b ->
        let l = r.reg_lcb95 > 0.
        and f = f.p <= I.placebo_alpha
        and b = b.p_wild <= I.placebo_alpha in
        if l then t.reg_lcb <- t.reg_lcb + 1;
        if f then t.flip <- t.flip + 1;
        if b then t.wild <- t.wild + 1;
        if l && f && b then t.structural <- t.structural + 1
      | _ -> t.failed <- t.failed + 1)
  done;
  t
;;

let plain =
  { name = "independent normal"
  ; n = 137
  ; weeks = 29
  ; day_share = 0.
  ; week_share = 0.
  ; week_ar = 0.
  ; tail = Normal
  ; slow_sd = 1.
  ; k = 10
  ; hot = false
  }
;;

let floor_ = { plain with n = 75; weeks = 20 }

(* The registered planning size (137) and the registered floor (75 pairs, 20 weeks). *)
let worlds =
  [ plain
  ; { plain with name = "session share 0.3"; day_share = 0.3 }
  ; { plain with name = "week share 0.1"; week_share = 0.1 }
  ; { plain with name = "week share 0.1, AR 0.6"; week_share = 0.1; week_ar = 0.6 }
  ; { plain with name = "week share 0.3"; week_share = 0.3 }
  ; { plain with name = "week share 0.3, AR 0.6"; week_share = 0.3; week_ar = 0.6 }
  ; { plain with name = "t3 tails"; tail = T3 }
  ; { plain with name = "gain skew"; tail = Skew }
  ; { plain with name = "loss skew"; tail = Loss_skew }
  ; { plain with name = "slow era 2x SD"; slow_sd = 2. }
  ; { plain with name = "high-leverage controls"; hot = true; week_share = 0.1 }
  ; { floor_ with name = "floor: independent normal" }
  ; { floor_ with name = "floor: week share 0.1"; week_share = 0.1 }
  ; { floor_ with name = "floor: week share 0.3"; week_share = 0.3 }
  ; { floor_ with name = "floor: loss skew"; tail = Loss_skew }
  ; { floor_ with name = "floor: high-leverage controls"; hot = true; week_share = 0.1 }
  ]
;;

let median l =
  let a = Array.of_list l in
  Array.sort compare a;
  if a = [||] then nan else a.(Array.length a / 2)
;;

module P = Thirteenf_power
module R = Random.State

type bunching =
  | Even
  | Synthetic_market
  | Deadline

let bunching_name = function
  | Even -> "even"
  | Synthetic_market -> "synthetic_market"
  | Deadline -> "deadline"
;;

type layout =
  { events : int
  ; sources : (string * P.source) list
  ; side : float array
  }

(* Weights by filing day. The synthetic market files at weekends too and starts on a Saturday; the other two have
   weeks of five days that start on a Monday. *)
let day_weights = function
  | Even -> Array.make 30 1.
  | Synthetic_market ->
    (* Eleven busy days, then a tail, after gen13fworld seeds 1 to 6. *)
    Array.append
      [| 60.; 200.; 260.; 210.; 197.; 165.; 185.; 101.; 116.; 72.; 66. |]
      (Array.init 28 (fun i -> 48. *. (0.93 ** float_of_int i)))
  | Deadline ->
    Array.init 30 (fun i ->
      if i = 27 then 40. else if i = 26 || i = 28 then 12.5 else 35. /. 27.)
;;

let week_of bunching day =
  match bunching with
  | Synthetic_market -> (day + 5) / 7
  | Even | Deadline -> day / 5
;;

let draw rng weights =
  let total = Array.fold_left ( +. ) 0. weights in
  let cumulative = Array.make (Array.length weights) 0. in
  ignore
    (Array.fold_left
       (fun (i, a) w ->
          cumulative.(i) <- a +. w;
          i + 1, a +. w)
       (0, 0.)
       weights);
  fun () ->
    let u = R.float rng total in
    let lo = ref 0
    and hi = ref (Array.length weights - 1) in
    while !lo < !hi do
      let m = (!lo + !hi) / 2 in
      if cumulative.(m) > u then hi := m else lo := m + 1
    done;
    !lo
;;

let layout rng bunching ~events:n ~buys =
  let day = Array.init n (fun _ -> 0) in
  let next_day = draw rng (day_weights bunching) in
  Array.iteri (fun i _ -> day.(i) <- next_day ()) day;
  let sector =
    let next = draw rng [| 20.; 15.; 13.; 12.; 10.; 8.; 7.; 5.; 4.; 3.; 3. |] in
    Array.init n (fun _ -> next ())
  in
  let next_family =
    draw rng (Array.init 1500 (fun i -> 1. /. sqrt (float_of_int (i + 1))))
  in
  let families =
    Array.init n (fun _ ->
      List.sort_uniq compare (List.init (2 + R.int rng 4) (fun _ -> next_family ())))
  in
  let s = string_of_int in
  let named name keys = name, P.partition name keys in
  let many name lists = name, P.membership name lists in
  (* Batches: consecutive decisions of one day, four at a time. *)
  let seen = Hashtbl.create 64 in
  let batch =
    Array.map
      (fun d ->
         let k = Option.value (Hashtbl.find_opt seen d) ~default:0 in
         Hashtbl.replace seen d (k + 1);
         s d ^ "/" ^ s (k / 4))
      day
  in
  { events = n
  ; sources =
      [ named "day" (Array.map s day)
      ; named "week" (Array.map (fun d -> s (week_of bunching d)) day)
      ; named "sector_day" (Array.map2 (fun d c -> s d ^ "/" ^ s c) day sector)
      ; named "batch" batch
      ; many "family" (Array.map (List.map s) families)
      ; many
          "portfolio"
          (Array.map
             (fun l -> List.sort_uniq compare (List.map (fun f -> s (f mod 15)) l))
             families)
      ; many
          "graph"
          (* Each issuer is exposed to its own node and four neighbours on either side of a ring. *)
          (Array.init n (fun i -> List.init 9 (fun k -> s ((i + k - 4 + n) mod n))))
      ; named "issuer" (Array.init n (fun i -> s (i mod ((n + 1) / 2))))
      ; named "window" (Array.make n "all")
      ]
  ; side = Array.init n (fun _ -> if R.float rng 1. < buys then 1. else -1.)
  }
;;

type shock =
  { source : string
  ; rho : float
  ; on_price : bool
  }

type scenario =
  { label : string
  ; shocks : shock list
  }

let scenarios =
  let on ?(on_price = false) source rho = { source; rho; on_price } in
  let run3 on_price =
    [ on ~on_price "day" 0.01
    ; on ~on_price "sector_day" 0.04
    ; on ~on_price "week" 0.003
    ; on ~on_price "batch" 0.05
    ]
  in
  [ { label = "independent"; shocks = [] }
  ; { label = "run3_weights"; shocks = run3 false }
  ; { label = "run3_weights_on_price"; shocks = run3 true }
  ; { label = "day_0.01"; shocks = [ on "day" 0.01 ] }
  ; { label = "day_0.05"; shocks = [ on "day" 0.05 ] }
  ; { label = "week_0.02"; shocks = [ on "week" 0.02 ] }
  ; { label = "sector_day_0.10"; shocks = [ on "sector_day" 0.1 ] }
  ; { label = "issuer_0.18"; shocks = [ on "issuer" 0.18 ] }
  ; { label = "family_0.10"; shocks = [ on "family" 0.1 ] }
  ; { label = "portfolio_0.05"; shocks = [ on "portfolio" 0.05 ] }
  ; { label = "graph_0.30"; shocks = [ on "graph" 0.3 ] }
  ; { label = "window_0.003"; shocks = [ on "window" 0.003 ] }
  ]
;;

let kernel l s =
  let k = List.assoc s.source l.sources in
  if s.on_price then P.signed k l.side else k
;;

let truth l sc =
  let extra =
    List.fold_left (fun a s -> a +. (s.rho *. P.mean_others (kernel l s))) 0. sc.shocks
  in
  float_of_int l.events /. (1. +. extra)
;;

let gauss rng =
  let u = 1. -. R.float rng 1. in
  sqrt (-2. *. log u) *. cos (2. *. Float.pi *. R.float rng 1.)
;;

(* Unit-variance outcomes with the scenario's correlations. *)
let outcomes rng l shocks =
  let own = sqrt (1. -. List.fold_left (fun a (r, _) -> a +. r) 0. shocks) in
  let x = Array.init l.events (fun _ -> own *. gauss rng) in
  List.iter
    (fun (rho, (k : P.source)) ->
       let h = Array.init k.keys (fun _ -> sqrt rho *. gauss rng) in
       Array.iteri
         (fun i r -> Array.iter (fun (g, w) -> x.(i) <- x.(i) +. (w *. h.(g))) r)
         k.rows)
    shocks;
  x
;;

type spread =
  { low : float
  ; middle : float
  ; high : float
  ; at_floor : float
  }

type row =
  { scenario : string
  ; true_n_eff : float
  ; counts : (string * spread) list
  ; false_positives : (string * float) list
  ; power : (string * float) list
  }

let floor_ = 450.

let run3 l names =
  List.map (fun n -> List.assoc n P.run3_weights, List.assoc n l.sources) names
;;

let run3_terms = [ "day"; "sector_day"; "week"; "batch" ]

let share f l =
  float_of_int (List.length (List.filter f l)) /. float_of_int (List.length l)
;;

let quantile q l =
  let a = Array.of_list l in
  Array.sort compare a;
  a.(min (Array.length a - 1) (int_of_float (q *. float_of_int (Array.length a))))
;;

let spread l =
  { low = quantile 0.1 l
  ; middle = quantile 0.5 l
  ; high = quantile 0.9 l
  ; at_floor = share (fun v -> v >= floor_) l
  }
;;

(* Every count takes the outcomes; the planning ones ignore them. *)
let counters l =
  let src n = List.assoc n l.sources in
  let n = float_of_int l.events in
  let fixed v _ = v in
  let full = run3 l run3_terms in
  let signed = List.map (fun (r, s) -> r, P.signed s l.side) full in
  let fit = P.prepare (List.map snd full @ [ src "family"; src "portfolio" ]) in
  let get = Option.value ~default:nan in
  let over d = n /. Float.max 1. d in
  let jack s x = get (P.jackknife_inflation (src s) x) in
  [ "independent", fixed n
  ; "run3_day_week", fixed (P.planned (run3 l [ "day"; "week" ]) l.events)
  ; "run3_all_terms", fixed (P.planned full l.events)
  ; "run3_signed", fixed (P.planned signed l.events)
  ; ("harness_day", fun x -> over (get (P.inflation (src "day") x)))
  ; ("fitted", fun x -> get (P.fitted fit x))
  ; ("fitted_or_planned", fun x -> get (P.fitted_or_planned full fit x))
  ; ("jackknife_day", fun x -> over (jack "day" x))
  ; ( "jackknife_worst"
    , fun x ->
        over (Float.max (jack "day" x) (Float.max (jack "week" x) (jack "sector_day" x)))
    )
  ; ( "jackknife_day_lower"
    , fun x ->
        let df = (P.concentration (src "day")).effective_clusters -. 1. in
        P.lower_bound ~df:(Float.max 1. df) ~n:l.events ~inflation:(jack "day" x) )
  ; "effective_days", fixed (P.concentration (src "day")).effective_clusters
  ]
;;

let count_names =
  [ "independent"
  ; "run3_day_week"
  ; "run3_all_terms"
  ; "run3_signed"
  ; "harness_day"
  ; "fitted"
  ; "fitted_or_planned"
  ; "jackknife_day"
  ; "jackknife_worst"
  ; "jackknife_day_lower"
  ; "effective_days"
  ]
;;

(* Counts whose z test is reported, then the tests that need no count. *)
let z_names =
  [ "independent"
  ; "run3_all_terms"
  ; "harness_day"
  ; "fitted"
  ; "fitted_or_planned"
  ; "jackknife_worst"
  ]
;;

let test_names =
  List.map (( ^ ) "z_") z_names @ [ "t_day"; "t_week"; "flip_day"; "flip_week" ]
;;

let run ~seed ~reps l sc =
  let rng = R.make [| seed; Hashtbl.hash sc.label |] in
  let shocks = List.map (fun s -> s.rho, kernel l s) sc.shocks in
  let counters = counters l in
  let src n = List.assoc n l.sources in
  let critical = P.normal_quantile 0.975 in
  let lift = 3.24 /. sqrt floor_ in
  let tests x counts =
    List.map (fun n -> "z_" ^ n, P.z ~n_eff:(List.assoc n counts) x > critical) z_names
    @ [ "t_day", Option.get (P.jackknife_p (src "day") x) < 0.025
      ; "t_week", Option.get (P.jackknife_p (src "week") x) < 0.025
      ; "flip_day", P.sign_flip_p rng ~flips:400 (src "day") x <= 0.025
      ; "flip_week", P.sign_flip_p rng ~flips:400 (src "week") x <= 0.025
      ]
  in
  let one () =
    let x = outcomes rng l shocks in
    (* No count changes when a constant is added, so one draw serves both. *)
    let counts = List.map (fun (n, f) -> n, f x) counters in
    counts, tests x counts, tests (Array.map (( +. ) lift) x) counts
  in
  let all = List.init reps (fun _ -> one ()) in
  let column f names =
    List.map (fun n -> n, List.map (fun r -> List.assoc n (f r)) all) names
  in
  let rate f = List.map (fun (n, l) -> n, share Fun.id l) (column f test_names) in
  { scenario = sc.label
  ; true_n_eff = truth l sc
  ; counts =
      List.map (fun (n, l) -> n, spread l) (column (fun (c, _, _) -> c) count_names)
  ; false_positives = rate (fun (_, t, _) -> t)
  ; power = rate (fun (_, _, t) -> t)
  }
;;

type paired =
  { buys : float
  ; day_rho : float
  ; disagree : float
  ; differences : float
  ; trades : float
  ; formula : float
  ; measured_low : float
  ; measured_high : float
  ; three_points_by_luck : float
  }

let paired ~seed ~reps bunching ~events ~buys ~day_rho ~disagree =
  let rng = R.make [| seed; 7 |] in
  let l = layout rng bunching ~events ~buys in
  let day = List.assoc "day" l.sources in
  let differs = Array.init events (fun _ -> R.float rng 1. < disagree) in
  (* The graph's side is [l.side]; breadth takes the other side where they differ. *)
  let one _ =
    let price = outcomes rng l [ day_rho, day ] in
    let d =
      Array.mapi
        (fun i p ->
           if not differs.(i) then 0. else if p *. l.side.(i) > 0. then 1. else -1.)
        price
    in
    let trade = Array.mapi (fun i p -> p *. l.side.(i)) price in
    let mean x = Array.fold_left ( +. ) 0. x /. float_of_int events in
    ( mean d
    , mean trade
    , float_of_int events /. Float.max 1. (Option.value (P.inflation day d) ~default:1.) )
  in
  let all = List.init reps one in
  (* The true mean is zero, so the mean square is the variance. *)
  let effective variance f =
    let ms = List.fold_left (fun a r -> a +. (f r ** 2.)) 0. all /. float_of_int reps in
    variance /. ms
  in
  let q =
    float_of_int (Array.fold_left (fun a b -> a + Bool.to_int b) 0 differs)
    /. float_of_int events
  in
  let measured = List.map (fun (_, _, m) -> m) all in
  { buys
  ; day_rho
  ; disagree
  ; differences = effective q (fun (d, _, _) -> d)
  ; trades = effective 1. (fun (_, t, _) -> t)
  ; formula = P.planned (run3 l [ "day"; "week" ]) events
  ; measured_low = quantile 0.1 measured
  ; measured_high = quantile 0.9 measured
  ; three_points_by_luck = share (fun (d, _, _) -> d >= 0.03) all
  }
;;

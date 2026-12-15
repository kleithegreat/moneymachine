open Core

type pair =
  { stock : string
  ; hedge : string
  }
[@@deriving sexp_of, equal]

let cat_xli = { stock = "CAT"; hedge = "XLI" }
let jpm_xlf = { stock = "JPM"; hedge = "XLF" }
let universe = [ cat_xli; jpm_xlf ]

type config =
  { notional : float
  ; hold_ns : int
  ; delay_ns : int
  ; lookback_ns : int
  ; stabilize_ns : int
  ; trigger_bp : float
  ; max_quote_age_ns : int
  ; bin_ns : int
  ; replenish_ns : int
  }
[@@deriving sexp_of]

let s = Alpaca_wire.ns_per_s

let default_config =
  { notional = 15_000.
  ; hold_ns = 600 * s
  ; delay_ns = s
  ; lookback_ns = 300 * s
  ; stabilize_ns = 120 * s
  ; trigger_bp = -40.
  ; max_quote_age_ns = s
  ; bin_ns = 5 * s
  ; replenish_ns = s
  }
;;

(* 10:00 ET is 30 minutes after the open and 15:45 ET is 375 minutes after it. *)
let schedule ~session_open_ns =
  List.range 30 375 ~stop:`inclusive
  |> List.map ~f:(fun m -> session_open_ns + (m * 60 * s))
;;

(* ---- Feed ---- *)

type feed =
  { quotes : (string, Alpaca_wire.Tape.quotes) Hashtbl.t
  ; trades : (string, Alpaca_wire.Tape.trades) Hashtbl.t
  }

let feed_of_obs (qs : Alpaca_wire.quote_obs list) (ts : Alpaca_wire.trade_obs list) =
  let group key xs =
    Hashtbl.of_alist_multi (module String) (List.map xs ~f:(fun x -> key x, x))
  in
  { quotes =
      Hashtbl.map
        (group (fun (q : Alpaca_wire.quote_obs) -> q.symbol) qs)
        ~f:Alpaca_wire.Tape.of_quotes
  ; trades =
      Hashtbl.map
        (group (fun (t : Alpaca_wire.trade_obs) -> t.symbol) ts)
        ~f:Alpaca_wire.Tape.of_trades
  }
;;

let quote_tape feed sym =
  Hashtbl.find feed.quotes sym |> Option.value ~default:Alpaca_wire.Tape.empty_quotes
;;

let trade_tape feed sym =
  Hashtbl.find feed.trades sym |> Option.value ~default:Alpaca_wire.Tape.empty_trades
;;

let quote_known cfg feed sym ~at ~decision_ns =
  Alpaca_wire.Tape.prevailing
    (quote_tape feed sym)
    ~at
    ~decision_ns
    ~max_age_ns:cfg.max_quote_age_ns
;;

let quote_at cfg feed sym t = quote_known cfg feed sym ~at:t ~decision_ns:t
let mid_at cfg feed sym t = Option.map (quote_at cfg feed sym t) ~f:Alpaca_wire.mid

(* ---- Baseline (section 1.6) ---- *)

type outcome =
  | Entered
  | Unstable
  | Invalid_at_d
[@@deriving sexp_of, equal]

type episode =
  { pair : pair
  ; t0 : int
  ; a : int
  ; d : int
  ; entry_ns : int
  ; exit_ns : int
  ; n_s : int
  ; n_h : int
  ; mid_s_a : float
  ; mid_h_a : float
  ; d_t0 : float
  ; d_d : float option
  ; outcome : outcome
  }
[@@deriving sexp_of]

(* Lines 13-14. *)
let d_of_mids cfg ~n_s ~n_h ~mid_s_a ~mid_h_a ~mid_s ~mid_h =
  10_000.
  /. cfg.notional
  *. ((Float.of_int n_s *. (mid_s_a -. mid_s)) -. (Float.of_int n_h *. (mid_h_a -. mid_h)))
;;

let displacement cfg feed ep t =
  match mid_at cfg feed ep.pair.stock t, mid_at cfg feed ep.pair.hedge t with
  | Some mid_s, Some mid_h ->
    Some
      (d_of_mids
         cfg
         ~n_s:ep.n_s
         ~n_h:ep.n_h
         ~mid_s_a:ep.mid_s_a
         ~mid_h_a:ep.mid_h_a
         ~mid_s
         ~mid_h)
  | _ -> None
;;

let baseline_scan cfg feed pairs ~minutes =
  let lock_end = Hashtbl.Poly.create () in
  let minutes = List.sort minutes ~compare:Int.compare in
  List.concat_map minutes ~f:(fun t0 ->
    List.filter_map pairs ~f:(fun pair ->
      let locked =
        match Hashtbl.find lock_end pair with
        | Some e -> t0 <= e
        | None -> false
      in
      (* Line 07. *)
      if locked
      then None
      else (
        let a = t0 - cfg.lookback_ns in
        let mid sym t = mid_at cfg feed sym t in
        (* Line 09. *)
        match
          mid pair.stock a, mid pair.hedge a, mid pair.stock t0, mid pair.hedge t0
        with
        | Some mid_s_a, Some mid_h_a, Some mid_s_t0, Some mid_h_t0 ->
          (* Line 10. *)
          if Float.(10_000. *. ((mid_s_t0 /. mid_s_a) -. 1.) > cfg.trigger_bp)
          then None
          else (
            (* Lines 11-12. *)
            let n_s = Float.iround_down_exn (cfg.notional /. mid_s_a) in
            let n_h = Float.iround_down_exn (cfg.notional /. mid_h_a) in
            let dd = d_of_mids cfg ~n_s ~n_h ~mid_s_a ~mid_h_a in
            let d_t0 = dd ~mid_s:mid_s_t0 ~mid_h:mid_h_t0 in
            (* Line 15. *)
            let d = t0 + cfg.stabilize_ns in
            let entry_ns = d + cfg.delay_ns in
            let exit_ns = entry_ns + cfg.hold_ns in
            (* Line 16: the lock holds even if lines 17-18 then skip. *)
            Hashtbl.set lock_end ~key:pair ~data:exit_ns;
            let d_d, outcome =
              match mid pair.stock d, mid pair.hedge d with
              | Some mid_s, Some mid_h ->
                let d_d = dd ~mid_s ~mid_h in
                (* Line 18. *)
                if Float.(d_d > 0. && d_d <= d_t0)
                then Some d_d, Entered
                else Some d_d, Unstable
              | _ -> None, Invalid_at_d
            in
            Some
              { pair
              ; t0
              ; a
              ; d
              ; entry_ns
              ; exit_ns
              ; n_s
              ; n_h
              ; mid_s_a
              ; mid_h_a
              ; d_t0
              ; d_d
              ; outcome
              })
        | _ -> None)))
;;

(* ---- Execution clock ---- *)

type execution =
  { d_u : float
  ; d_v : float
  ; gross : float
  ; spread_cost : float
  ; fixed_commission : float
  ; optimistic_net : float
  }
[@@deriving sexp_of]

let fixed_commission ~notional execs =
  10_000.
  /. notional
  *. List.sum
       (module Float)
       execs
       ~f:(fun (n, price) ->
         if n <= 0
         then 0.
         else (
           let n' = Float.of_int n in
           Float.min (0.005 *. n' *. price) (Float.max 1. (0.005 *. n'))))
;;

let execute cfg feed ep =
  let q sym t = quote_at cfg feed sym t in
  let u = ep.entry_ns
  and v = ep.exit_ns in
  match q ep.pair.stock u, q ep.pair.hedge u, q ep.pair.stock v, q ep.pair.hedge v with
  | Some su, Some hu, Some sv, Some hv ->
    let open Alpaca_wire in
    let dd (sq : quote_obs) (hq : quote_obs) =
      d_of_mids
        cfg
        ~n_s:ep.n_s
        ~n_h:ep.n_h
        ~mid_s_a:ep.mid_s_a
        ~mid_h_a:ep.mid_h_a
        ~mid_s:(mid sq)
        ~mid_h:(mid hq)
    in
    let d_u = dd su hu
    and d_v = dd sv hv in
    let ns = Float.of_int ep.n_s
    and nh = Float.of_int ep.n_h in
    let spread_cost =
      10_000.
      /. cfg.notional
      *. ((ns *. (su.ask -. mid su))
          +. (nh *. (mid hu -. hu.bid))
          +. (ns *. (mid sv -. sv.bid))
          +. (nh *. (hv.ask -. mid hv)))
    in
    let fixed_commission =
      fixed_commission
        ~notional:cfg.notional
        [ ep.n_s, su.ask; ep.n_h, hu.bid; ep.n_s, sv.bid; ep.n_h, hv.ask ]
    in
    let gross = d_u -. d_v in
    Some
      { d_u
      ; d_v
      ; gross
      ; spread_cost
      ; fixed_commission
      ; optimistic_net = gross -. spread_cost -. fixed_commission
      }
  | _ -> None
;;

(* ---- Features (section 1.3) ---- *)

type bin =
  { q : float
  ; n_sells : int
  ; d_end : float
  ; delta_d : float
  ; replenish : bool option
  }
[@@deriving sexp_of]

type features =
  { bins : bin array
  ; c_slow : float option
  ; delta_r : float option
  }
[@@deriving sexp_of]

let n_bins cfg = (cfg.lookback_ns + cfg.stabilize_ns) / cfg.bin_ns
let window_bins cfg = 60 * s / cfg.bin_ns

(* 1-based inclusive bin ranges of W_A = [t0 - 60 s, t0) and W_E = [d - 60 s, d). *)
let w_active cfg =
  let t0_bin = cfg.lookback_ns / cfg.bin_ns in
  t0_bin - window_bins cfg + 1, t0_bin
;;

let w_end cfg =
  let n = n_bins cfg in
  n - window_bins cfg + 1, n
;;

let in_window (lo, hi) j = j >= lo && j <= hi

(* R_j for the first classified sell at least [replenish_ns] before the bin ends. *)
let replenishment cfg feed ep ~hi sells =
  match
    List.find sells ~f:(fun ((t : Alpaca_wire.trade_obs), _) ->
      t.exchange_ns <= hi - cfg.replenish_ns)
  with
  | None -> None
  | Some ((t : Alpaca_wire.trade_obs), (q0 : Alpaca_wire.quote_obs)) ->
    let stop = t.exchange_ns + cfg.replenish_ns in
    let seq =
      Alpaca_wire.Tape.quotes_between
        (quote_tape feed ep.pair.stock)
        ~lo:t.exchange_ns
        ~hi:stop
        ~decision_ns:ep.d
    in
    let covered =
      List.for_all seq ~f:Alpaca_wire.valid_quote
      && Option.is_some
           (quote_known cfg feed ep.pair.stock ~at:(stop + 1) ~decision_ns:ep.d)
    in
    if not covered
    then None
    else (
      let path = q0 :: seq in
      let same_bid =
        List.for_all seq ~f:(fun (x : Alpaca_wire.quote_obs) -> Float.equal x.bid q0.bid)
      in
      let rec grows = function
        | (x : Alpaca_wire.quote_obs) :: (y :: _ as rest) ->
          y.bid_size > x.bid_size || grows rest
        | _ -> false
      in
      Some (same_bid && grows path))
;;

let features cfg feed ep ~vbar =
  if Float.(vbar <= 0.)
  then None
  else (
    let n = n_bins cfg in
    let d_ends =
      List.init (n + 1) ~f:(fun j -> displacement cfg feed ep (ep.a + (j * cfg.bin_ns)))
      |> Option.all
    in
    match d_ends with
    | None -> None
    | Some d_ends ->
      let d_ends = Array.of_list d_ends in
      let trades = trade_tape feed ep.pair.stock in
      let bins =
        Array.init n ~f:(fun i ->
          let lo = ep.a + (i * cfg.bin_ns) in
          let hi = lo + cfg.bin_ns in
          let classified =
            Alpaca_wire.Tape.trades_between trades ~lo ~hi ~decision_ns:ep.d
            |> List.filter_map ~f:(fun (t : Alpaca_wire.trade_obs) ->
              match
                quote_known
                  cfg
                  feed
                  ep.pair.stock
                  ~at:t.exchange_ns
                  ~decision_ns:t.receipt_ns
              with
              | None -> None
              | Some q ->
                let m = Alpaca_wire.mid q in
                let eps =
                  Float.(if t.price < m then -1 else if t.price > m then 1 else 0)
                in
                Some (t, q, eps))
          in
          let vol sign =
            List.sum
              (module Int)
              classified
              ~f:(fun (t, _, e) -> if e = sign then t.size else 0)
          in
          let sells =
            List.filter_map classified ~f:(fun (t, q, e) ->
              Option.some_if (e = -1) (t, q))
          in
          { q = Float.of_int (vol (-1) - vol 1) /. vbar
          ; n_sells = List.length sells
          ; d_end = d_ends.(i + 1)
          ; delta_d = d_ends.(i + 1) -. d_ends.(i)
          ; replenish = replenishment cfg feed ep ~hi sells
          })
      in
      let over w ~f = Array.filter_mapi bins ~f:(fun i b -> f (in_window w (i + 1)) b) in
      let nu w =
        let k = over w ~f:(fun inw b -> Option.some_if inw b.n_sells) in
        Float.of_int (Array.sum (module Int) k ~f:Fn.id)
        /. (Float.of_int cfg.bin_ns /. Float.of_int s *. Float.of_int (Array.length k))
      in
      let r w =
        let k = over w ~f:(fun inw b -> if inw then b.replenish else None) in
        if Array.is_empty k
        then None
        else Some (Float.of_int (Array.count k ~f:Fn.id) /. Float.of_int (Array.length k))
      in
      let wa = w_active cfg
      and we = w_end cfg in
      let c_slow =
        let na = nu wa in
        if Float.(na > 0.) then Some (nu we /. na) else None
      in
      let delta_r =
        match r we, r wa with
        | Some e, Some a -> Some (e -. a)
        | _ -> None
      in
      Some { bins; c_slow; delta_r })
;;

(* ---- Model (sections 1.4-1.5) ---- *)

type regime =
  | Active
  | Exhausted
  | Fundamental
[@@deriving sexp_of, equal]

type params =
  { half_life_s : float
  ; kappa : float
  ; kappa_f : float
  ; lambda_a : float
  ; lambda_e : float
  ; sigma_a : float
  ; sigma_e : float
  ; sigma_f : float
  ; theta_a : float
  ; theta_e : float
  ; theta_f : float
  ; r_a : float
  ; r_e : float
  ; r_f : float
  }
[@@deriving sexp_of]

let validate p =
  let open Float.O in
  let checks =
    [ p.half_life_s > 0., "half-life must be positive"
    ; p.lambda_a > p.lambda_e, "lambda_A > lambda_E"
    ; p.lambda_e >= 0., "lambda_E >= 0"
    ; p.kappa >= 0., "kappa >= 0"
    ; p.kappa_f >= 0., "kappa_F >= 0"
    ; p.theta_e < p.theta_a, "theta_E < theta_A"
    ; p.r_e > p.r_a, "r_E > r_A"
    ; p.sigma_a > 0. && p.sigma_e > 0. && p.sigma_f > 0., "sigma > 0"
    ; p.theta_a > 0. && p.theta_e > 0. && p.theta_f > 0., "theta > 0"
    ; List.for_all [ p.r_a; p.r_e; p.r_f ] ~f:(fun r -> r > 0. && r < 1.), "r in (0, 1)"
    ]
  in
  match List.filter_map checks ~f:(fun (ok, why) -> Option.some_if (not ok) why) with
  | [] -> Ok ()
  | errs -> Error errs
;;

let rho p = Float.(2. ** (-5. / p.half_life_s))

let regime_params p = function
  | Active -> p.kappa, p.lambda_a, p.sigma_a, p.theta_a, p.r_a
  | Exhausted -> p.kappa, p.lambda_e, p.sigma_e, p.theta_e, p.r_e
  | Fundamental -> p.kappa_f, 0., p.sigma_f, p.theta_f, p.r_f
;;

let log_normal x ~mu ~sigma =
  let z = (x -. mu) /. sigma in
  (-0.5 *. Float.log (2. *. Float.pi *. sigma *. sigma)) -. (0.5 *. z *. z)
;;

let log_poisson n ~theta =
  let log_fact = ref 0. in
  for i = 2 to n do
    log_fact := !log_fact +. Float.log (Float.of_int i)
  done;
  (Float.of_int n *. Float.log theta) -. theta -. !log_fact
;;

let log_likelihood p bins regimes =
  let n = Array.length bins in
  let rho = rho p in
  let path = Array.create ~len:(n + 1) 0. in
  let ll = ref 0. in
  for j = 1 to n do
    let b = bins.(j - 1) in
    let kappa, lambda, sigma, theta, r = regime_params p regimes.(j - 1) in
    let i_prev = path.(j - 1) in
    let mu = ((kappa +. lambda) *. b.q) -. ((1. -. rho) *. i_prev) in
    let bern =
      match b.replenish with
      | None -> 0.
      | Some true -> Float.log r
      | Some false -> Float.log (1. -. r)
    in
    ll := !ll +. log_normal b.delta_d ~mu ~sigma +. log_poisson b.n_sells ~theta +. bern;
    path.(j) <- (rho *. i_prev) +. (lambda *. b.q)
  done;
  !ll, path
;;

let change_points = List.range 60 78 ~stop:`inclusive

let hypotheses bins =
  let n = Array.length bins in
  let all r = Array.create ~len:n r in
  ( all Active
  , all Fundamental
  , List.map change_points ~f:(fun tau ->
      tau, Array.init n ~f:(fun i -> if i + 1 <= tau then Active else Exhausted)) )
;;

type estimate =
  { log_lik_active : float
  ; log_lik_fundamental : float
  ; log_lik_exhausted : (int * float) list
  ; p_exhausted : float
  ; i_e_d : float
  ; g_e : float
  ; m_active_window : float option
  ; m_end_window : float option
  ; c_impact : float option
  }
[@@deriving sexp_of]

(* Scored hypotheses: (log-likelihood, path) for A, F and each tau. *)
let score p bins =
  let ha, hf, hes = hypotheses bins in
  let la = log_likelihood p bins ha in
  let lf = log_likelihood p bins hf in
  let les = List.map hes ~f:(fun (tau, h) -> tau, log_likelihood p bins h) in
  la, lf, les
;;

let max_list = List.fold ~init:Float.neg_infinity ~f:Float.max

let mixture_log_likelihood p bins =
  let (la, _), (lf, _), les = score p bins in
  let lts = List.map les ~f:(fun (_, (l, _)) -> l) in
  let m = max_list (la :: lf :: lts) in
  let k = Float.of_int (List.length lts) in
  let le = List.sum (module Float) lts ~f:(fun l -> Float.exp (l -. m)) /. k in
  m +. Float.log ((Float.exp (la -. m) +. Float.exp (lf -. m) +. le) /. 3.)
;;

(* Spec bins are 5 s wide; W_A and W_E are bins 49-60 and 73-84. *)
let model_cfg = default_config

let estimate p bins =
  let n = Array.length bins in
  let rho = rho p in
  let (la, pa), (lf, pf), les = score p bins in
  let lts = List.map les ~f:(fun (_, (l, _)) -> l) in
  let k = Float.of_int (List.length lts) in
  let m = max_list (la :: lf :: lts) in
  let wa = Float.exp (la -. m)
  and wf = Float.exp (lf -. m) in
  let wts = List.map les ~f:(fun (_, (l, path)) -> Float.exp (l -. m) /. k, path) in
  let le = List.sum (module Float) wts ~f:fst in
  let z = wa +. wf +. le in
  let p_exhausted = le /. z in
  let i_e_d =
    let mt = max_list lts in
    let w = List.map les ~f:(fun (_, (l, path)) -> Float.exp (l -. mt), path.(n)) in
    let tot = List.sum (module Float) w ~f:fst in
    List.sum (module Float) w ~f:(fun (wi, i) -> wi *. i) /. tot
  in
  let mix =
    Array.init (n + 1) ~f:(fun j ->
      ((wa *. pa.(j))
       +. (wf *. pf.(j))
       +. List.sum (module Float) wts ~f:(fun (w, p) -> w *. p.(j)))
      /. z)
  in
  let m_hat w =
    let num = ref 0.
    and den = ref 0. in
    Array.iteri bins ~f:(fun i b ->
      let j = i + 1 in
      if in_window w j && Float.(b.q > 0.)
      then (
        num := !num +. (b.q *. (b.delta_d +. ((1. -. rho) *. mix.(j - 1))));
        den := !den +. (b.q *. b.q)));
    if Float.(!den > 0.) then Some (!num /. !den) else None
  in
  let m_active_window = m_hat (w_active model_cfg) in
  let m_end_window = m_hat (w_end model_cfg) in
  let c_impact =
    match m_end_window, m_active_window with
    | Some e, Some a when Float.(a > 0.) -> Some (e /. a)
    | _ -> None
  in
  { log_lik_active = la
  ; log_lik_fundamental = lf
  ; log_lik_exhausted = List.map les ~f:(fun (tau, (l, _)) -> tau, l)
  ; p_exhausted
  ; i_e_d
  ; g_e = p_exhausted *. i_e_d *. (1. -. Float.int_pow rho 120)
  ; m_active_window
  ; m_end_window
  ; c_impact
  }
;;

let half_life_grid = [ 30.; 60.; 120.; 300.; 600. ]

let select_half_life p events =
  let total h =
    let p = { p with half_life_s = h } in
    List.sum (module Float) events ~f:(mixture_log_likelihood p)
  in
  List.fold half_life_grid ~init:(None, Float.neg_infinity) ~f:(fun (best, bl) h ->
    let l = total h in
    if Float.(l > bl) then Some h, l else best, bl)
  |> fst
  |> Option.value ~default:p.half_life_s
;;

(* ---- Challenger ---- *)

type diagnostics =
  { c_slow : float option
  ; delta_r : float option
  ; c_impact : float option
  ; p_exhausted : float
  ; i_e_d : float
  ; g_e : float
  }
[@@deriving sexp_of]

let diagnostics (f : features) (e : estimate) =
  { c_slow = f.c_slow
  ; delta_r = f.delta_r
  ; c_impact = e.c_impact
  ; p_exhausted = e.p_exhausted
  ; i_e_d = e.i_e_d
  ; g_e = e.g_e
  }
;;

let challenger_selects (d : diagnostics) =
  match d.c_impact, d.c_slow, d.delta_r with
  | Some ci, Some cs, Some dr ->
    Float.(
      d.p_exhausted >= 0.80 && ci >= 0. && ci < 1. && cs < 1. && dr > 0. && d.i_e_d > 0.)
  | _ -> false
;;

(* ---- Ceilings ---- *)

let recovery_fraction ~half_life_s ~horizon_s =
  1. -. Float.(2. ** (-horizon_s / half_life_s))
;;

let pi_max ~cost ~adverse ~f ~d_star = 1. -. ((cost +. adverse) /. (f *. d_star))
let mde ~sigma ~n_eff = 3.41 *. sigma /. Float.sqrt n_eff

let n_required ~sigma ~mu =
  if Float.(mu > 0.)
  then Some (Float.iround_up_exn (Float.square (3.41 *. sigma /. mu)))
  else None
;;

let pi_max_confirm ~cost ~adverse ~f ~d_star ~sigma ~days ~r_eff =
  1. -. ((cost +. adverse +. mde ~sigma ~n_eff:(days *. r_eff)) /. (f *. d_star))
;;

let data_cost_bp ~notional ~months ~trades =
  10_000. *. 99. *. months /. (notional *. Float.of_int trades)
;;

(* ---- Risk matching ---- *)

type scored =
  { y : float
  ; risk_scale : float
  ; selected : bool
  }

type risk_match =
  { n_c : int
  ; k : float
  ; mu_plus : float option
  ; mu_delta : float option
  }
[@@deriving sexp_of]

let risk_match xs =
  let sel = List.filter xs ~f:(fun x -> x.selected) in
  let n_c = List.length sel in
  let sum l ~f = List.sum (module Float) l ~f in
  let v_all = sum xs ~f:(fun x -> x.risk_scale) in
  let k =
    if Float.(v_all > 0.) then sum sel ~f:(fun x -> x.risk_scale) /. v_all else Float.nan
  in
  let sy_sel = sum sel ~f:(fun x -> x.y) in
  let sy_all = sum xs ~f:(fun x -> x.y) in
  let nc = Float.of_int n_c in
  { n_c
  ; k
  ; mu_plus = Option.some_if (n_c > 0) (sy_sel /. nc)
  ; mu_delta =
      Option.some_if (n_c > 0 && Float.is_finite k) ((sy_sel -. (k *. sy_all)) /. nc)
  }
;;

let distinct_clusters intervals =
  List.sort intervals ~compare:[%compare: int * int]
  |> List.fold ~init:(0, None) ~f:(fun (n, cur) (lo, hi) ->
    match cur with
    | Some e when lo <= e -> n, Some (Int.max e hi)
    | _ -> n + 1, Some hi)
  |> fst
;;

(* ---- Kill gate ---- *)

type evidence =
  | Verified
  | Unverified
[@@deriving sexp_of, equal]

type gate_episode =
  { episode : episode
  ; execution : execution option
  ; diagnostics : diagnostics option
  ; risk_scale : float
  ; borrow : evidence
  }

type thresholds =
  { min_baseline : int
  ; min_challenger : int
  ; min_rejected : int
  ; min_complete : float
  }

let default_thresholds =
  { min_baseline = 6; min_challenger = 3; min_rejected = 2; min_complete = 0.95 }
;;

type test =
  { name : string
  ; passed : bool
  ; detail : string
  }
[@@deriving sexp_of]

type verdict =
  { tests : test list
  ; killed : bool
  }
[@@deriving sexp_of]

let selected g = Option.value_map g.diagnostics ~default:false ~f:challenger_selects

let mean = function
  | [] -> None
  | xs -> Some (List.sum (module Float) xs ~f:Fn.id /. Float.of_int (List.length xs))
;;

let positive_mean name xs =
  match mean xs with
  | Some m ->
    { name
    ; passed = Float.(m > 0.)
    ; detail = sprintf "mean %.4f over %d" m (List.length xs)
    }
  | None -> { name; passed = false; detail = "no selected episodes" }
;;

let kill_gate ?(thresholds = default_thresholds) ~params ~execution_capacity gs =
  let th = thresholds in
  let eligible = List.filter gs ~f:(fun g -> equal_outcome g.episode.outcome Entered) in
  let chosen = List.filter eligible ~f:selected in
  let rejected = List.filter eligible ~f:(fun g -> not (selected g)) in
  let clusters l =
    distinct_clusters (List.map l ~f:(fun g -> g.episode.a, g.episode.exit_ns))
  in
  let nb = clusters eligible
  and nc = clusters chosen
  and nr = clusters rejected in
  let incidence =
    { name = "incidence"
    ; passed = nb >= th.min_baseline && nc >= th.min_challenger && nr >= th.min_rejected
    ; detail = sprintf "distinct baseline=%d challenger=%d rejected=%d" nb nc nr
    }
  in
  let identifiability =
    match validate params with
    | Ok () -> { name = "identifiability"; passed = true; detail = "constraints hold" }
    | Error errs ->
      { name = "identifiability"; passed = false; detail = String.concat ~sep:"; " errs }
  in
  let complete g =
    match g.episode.outcome with
    | Entered -> Option.is_some g.execution && Option.is_some g.diagnostics
    | Unstable -> true
    | Invalid_at_d -> false
  in
  let measurement =
    let n = List.length gs in
    let c = List.count gs ~f:complete in
    if n = 0
    then { name = "measurement"; passed = false; detail = "no triggered events" }
    else (
      let frac = Float.of_int c /. Float.of_int n in
      { name = "measurement"
      ; passed = Float.(frac >= th.min_complete)
      ; detail = sprintf "%d/%d complete" c n
      })
  in
  let execs l = List.filter_map l ~f:(fun g -> g.execution) in
  let physical =
    positive_mean
      "physical_ceiling"
      (List.map (execs chosen) ~f:(fun e ->
         Float.max e.d_u 0. -. e.spread_cost -. e.fixed_commission))
  in
  let nominal =
    positive_mean
      "nominal_economics"
      (List.map (execs chosen) ~f:(fun e -> e.optimistic_net))
  in
  let incremental =
    let rm =
      List.filter_map eligible ~f:(fun g ->
        Option.map g.execution ~f:(fun e ->
          { y = e.optimistic_net; risk_scale = g.risk_scale; selected = selected g }))
      |> risk_match
    in
    match rm.mu_delta with
    | Some m ->
      { name = "incremental_economics"
      ; passed = Float.(m > 0.)
      ; detail = sprintf "mu_delta %.4f (k=%.4f, n_c=%d)" m rm.k rm.n_c
      }
    | None -> { name = "incremental_economics"; passed = false; detail = "undefined" }
  in
  let borrow =
    let v = List.count eligible ~f:(fun g -> equal_evidence g.borrow Verified) in
    { name = "borrow_feasibility"
    ; passed = v > 0
    ; detail =
        sprintf "%d/%d eligible with verified hedge borrow" v (List.length eligible)
    }
  in
  let execution =
    { name = "execution_feasibility"
    ; passed = equal_evidence execution_capacity Verified
    ; detail = Sexp.to_string (sexp_of_evidence execution_capacity)
    }
  in
  let tests =
    [ incidence
    ; identifiability
    ; measurement
    ; physical
    ; nominal
    ; incremental
    ; borrow
    ; execution
    ]
  in
  { tests; killed = List.exists tests ~f:(fun t -> not t.passed) }
;;

let run_gate
      ?thresholds
      cfg
      ~params
      feed
      ~minutes
      ~vbar
      ~risk_scale
      ~borrow
      ~execution_capacity
  =
  let gs =
    baseline_scan cfg feed universe ~minutes
    |> List.map ~f:(fun ep ->
      let entered = equal_outcome ep.outcome Entered in
      let execution = if entered then execute cfg feed ep else None in
      let diagnostics =
        if entered
        then
          Option.map
            (features cfg feed ep ~vbar:(vbar ep.pair))
            ~f:(fun f -> diagnostics f (estimate params f.bins))
        else None
      in
      { episode = ep
      ; execution
      ; diagnostics
      ; risk_scale = risk_scale ep
      ; borrow = borrow ep
      })
  in
  gs, kill_gate ?thresholds ~params ~execution_capacity gs
;;

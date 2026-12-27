open Core

(* ---- Condition codes ---- *)

type bucket =
  | Single_auto
  | Single_iso
  | Single_other
  | Complex_f_j
  | Complex_k_s
  | Canceled
  | Other
[@@deriving sexp_of, equal, compare]

let all_buckets =
  [ Single_auto; Single_iso; Single_other; Complex_f_j; Complex_k_s; Canceled; Other ]
;;

let bucket_of_condition c =
  if String.length c <> 1
  then Other
  else (
    match c.[0] with
    | 'I' -> Single_auto
    | 'S' -> Single_iso
    | 'a' .. 'e' -> Single_other
    | 'f' .. 'j' -> Complex_f_j
    | 'k' .. 's' -> Complex_k_s
    | 'A' .. 'G' -> Canceled
    | _ -> Other)
;;

let is_candidate = function
  | Single_auto | Single_iso -> true
  | Single_other | Complex_f_j | Complex_k_s | Canceled | Other -> false
;;

(* ---- Black-Scholes ---- *)

type right =
  | Call
  | Put
[@@deriving sexp_of, equal]

let norm_cdf x = 0.5 *. Stdlib.Float.erfc (-.x /. Float.sqrt 2.)

let d1 ~spot ~strike ~tau ~sigma =
  (Float.log (spot /. strike) +. (sigma *. sigma *. tau /. 2.))
  /. (sigma *. Float.sqrt tau)
;;

let bs_price right ~spot ~strike ~tau ~sigma =
  let d1 = d1 ~spot ~strike ~tau ~sigma in
  let d2 = d1 -. (sigma *. Float.sqrt tau) in
  match right with
  | Call -> (spot *. norm_cdf d1) -. (strike *. norm_cdf d2)
  | Put -> (strike *. norm_cdf (-.d2)) -. (spot *. norm_cdf (-.d1))
;;

let bs_delta right ~spot ~strike ~tau ~sigma =
  let n = norm_cdf (d1 ~spot ~strike ~tau ~sigma) in
  match right with
  | Call -> n
  | Put -> n -. 1.
;;

let implied_vol right ~spot ~strike ~tau ~price =
  let open Float.O in
  if spot <= 0. || strike <= 0. || tau <= 0. || not (Float.is_finite price)
  then None
  else (
    let intrinsic, upper =
      match right with
      | Call -> Float.max (spot - strike) 0., spot
      | Put -> Float.max (strike - spot) 0., strike
    in
    if price <= intrinsic || price >= upper
    then None
    else (
      let f s = bs_price right ~spot ~strike ~tau ~sigma:s - price in
      let lo = 1e-4
      and hi = 5. in
      if f lo > 0. || f hi < 0.
      then None
      else (
        let rec go lo hi n =
          let m = (lo + hi) / 2. in
          if Int.equal n 0 || hi - lo < 1e-12
          then m
          else if f m > 0.
          then go lo m (Int.pred n)
          else go m hi (Int.pred n)
        in
        Some (go lo hi 200))))
;;

let year_fraction ~from_ns ~to_ns =
  Float.of_int (to_ns - from_ns) /. (365. *. 86_400. *. Float.of_int Alpaca_wire.ns_per_s)
;;

(* ---- Signing ---- *)

let touch_sign ~bid ~ask ~price =
  let open Float.O in
  let at x = Float.abs (price - x) <= 1e-9 in
  if not (bid > 0. && bid < ask)
  then 0
  else if at ask
  then 1
  else if at bid
  then -1
  else 0
;;

type contract =
  { symbol : string
  ; underlying : string
  ; strike : float
  ; expiry_ns : int
  ; right : right
  ; multiplier : float
  }
[@@deriving sexp_of]

type config =
  { max_quote_age_ns : int
  ; shifts_ns : int list
  ; observe_ns : int
  ; wait_ns : int
  ; hold_ns : int
  ; cost_floor_bp : float
  ; rho_primary : float
  ; min_alignment : float
  ; intended_contracts : int
  }
[@@deriving sexp_of]

let s = Alpaca_wire.ns_per_s

let default_config =
  { max_quote_age_ns = s
  ; shifts_ns = [ -s; 0; s ]
  ; observe_ns = 300 * s
  ; wait_ns = 60 * s
  ; hold_ns = 300 * s
  ; cost_floor_bp = 17.5
  ; rho_primary = 0.5
  ; min_alignment = 0.99
  ; intended_contracts = 960
  }
;;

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

let quote cfg feed sym ~at ~decision_ns =
  match Hashtbl.find feed.quotes sym with
  | None -> None
  | Some tape ->
    Alpaca_wire.Tape.prevailing tape ~at ~decision_ns ~max_age_ns:cfg.max_quote_age_ns
;;

let mid_at cfg feed sym t =
  Option.map (quote cfg feed sym ~at:t ~decision_ns:t) ~f:Alpaca_wire.mid
;;

type classified =
  | Excluded of bucket
  | Trusted of
      { size : int
      ; sign : int
      ; iv : float
      ; delta : float
      ; dollar_delta : float
      }
  | Ambiguous of
      { size : int
      ; iv : float option
      ; reason : string
      }
[@@deriving sexp_of]

let trade_bucket (t : Alpaca_wire.trade_obs) =
  match t.conditions with
  | [ c ] -> bucket_of_condition c
  | _ -> Other
;;

(* Bucket, quote alignment and IV for one trade; [classified] for candidates. *)
type assessed =
  { bucket : bucket
  ; aligned : bool
  ; iv : float option
  ; classified : classified
  }

let assess cfg feed (c : contract) (t : Alpaca_wire.trade_obs) ~shift_ns ~decision_ns =
  let bucket = trade_bucket t in
  let at = t.exchange_ns + shift_ns in
  let oq = quote cfg feed c.symbol ~at ~decision_ns in
  let uq = quote cfg feed c.underlying ~at ~decision_ns in
  let iv =
    match oq, uq with
    | Some oq, Some uq ->
      implied_vol
        c.right
        ~spot:(Alpaca_wire.mid uq)
        ~strike:c.strike
        ~tau:(year_fraction ~from_ns:t.exchange_ns ~to_ns:c.expiry_ns)
        ~price:(Alpaca_wire.mid oq)
    | _ -> None
  in
  let ambiguous reason = Ambiguous { size = t.size; iv; reason } in
  let classified =
    if not (is_candidate bucket)
    then Excluded bucket
    else (
      match oq, uq with
      | None, _ -> ambiguous "stale or missing option quote"
      | _, None -> ambiguous "stale or missing underlying quote"
      | Some oq, Some uq ->
        let sign = touch_sign ~bid:oq.bid ~ask:oq.ask ~price:t.price in
        (match sign, iv with
         | 0, _ -> ambiguous "not at the touch"
         | _, None -> ambiguous "no implied volatility"
         | sign, Some iv ->
           let spot = Alpaca_wire.mid uq in
           let delta =
             bs_delta
               c.right
               ~spot
               ~strike:c.strike
               ~tau:(year_fraction ~from_ns:t.exchange_ns ~to_ns:c.expiry_ns)
               ~sigma:iv
           in
           Trusted
             { size = t.size
             ; sign
             ; iv
             ; delta
             ; dollar_delta =
                 Float.of_int (sign * t.size) *. c.multiplier *. spot *. delta
             }))
  in
  { bucket; aligned = Option.is_some oq && Option.is_some uq; iv; classified }
;;

let classify cfg feed c t ~shift_ns ~decision_ns =
  (assess cfg feed c t ~shift_ns ~decision_ns).classified
;;

(* ---- Windows ---- *)

type window =
  { t0 : int
  ; t1 : int
  ; entry : int
  ; exit_ : int
  ; underlying : string
  ; etf : string
  }
[@@deriving sexp_of]

let make_window cfg ~t0 ~underlying ~etf =
  let t1 = t0 + cfg.observe_ns in
  let entry = t1 + cfg.wait_ns in
  { t0; t1; entry; exit_ = entry + cfg.hold_ns; underlying; etf }
;;

type bucket_row =
  { count : int
  ; volume : int
  ; abs_dollar_delta : float
  ; bound_exposure : float
  }
[@@deriving sexp_of]

let empty_row = { count = 0; volume = 0; abs_dollar_delta = 0.; bound_exposure = 0. }

let add_row x y =
  { count = x.count + y.count
  ; volume = x.volume + y.volume
  ; abs_dollar_delta = x.abs_dollar_delta +. y.abs_dollar_delta
  ; bound_exposure = x.bound_exposure +. y.bound_exposure
  }
;;

type marked =
  { shift_ns : int
  ; d : float
  ; g : float
  ; a : float
  ; d_base : float
  ; eligible_volume : int
  ; aligned_volume : int
  ; by_venue : ((string * bucket) * bucket_row) list
  }
[@@deriving sexp_of]

let compare_key = [%compare: string * bucket]

let merge_rows rows =
  List.sort rows ~compare:(fun (k1, _) (k2, _) -> compare_key k1 k2)
  |> List.group ~break:(fun (k1, _) (k2, _) -> compare_key k1 k2 <> 0)
  |> List.map ~f:(fun group ->
    ( fst (List.hd_exn group)
    , List.fold group ~init:empty_row ~f:(fun acc (_, r) -> add_row acc r) ))
;;

let mark cfg feed ~contracts w ~shift_ns =
  match mid_at cfg feed w.underlying w.entry with
  | None -> None
  | Some spot_e ->
    let contracts =
      List.filter contracts ~f:(fun (c : contract) ->
        String.equal c.underlying w.underlying)
    in
    let rows =
      List.concat_map contracts ~f:(fun (c : contract) ->
        let tape =
          Hashtbl.find feed.trades c.symbol
          |> Option.value ~default:Alpaca_wire.Tape.empty_trades
        in
        let tau_e = year_fraction ~from_ns:w.entry ~to_ns:c.expiry_ns in
        let delta_e iv =
          if Float.(tau_e > 0.)
          then Some (bs_delta c.right ~spot:spot_e ~strike:c.strike ~tau:tau_e ~sigma:iv)
          else None
        in
        Alpaca_wire.Tape.trades_between tape ~lo:w.t0 ~hi:w.t1 ~decision_ns:w.entry
        |> List.map ~f:(fun (t : Alpaca_wire.trade_obs) ->
          let x = assess cfg feed c t ~shift_ns ~decision_ns:w.entry in
          let notional = Float.of_int t.size *. c.multiplier *. spot_e in
          let de = Option.bind x.iv ~f:delta_e in
          let row =
            { count = 1
            ; volume = t.size
            ; abs_dollar_delta =
                Option.value_map de ~default:0. ~f:(fun d -> notional *. Float.abs d)
            ; bound_exposure = (if Option.is_none de then notional else 0.)
            }
          in
          t, x, notional, de, row))
    in
    let d, g, a, d_base =
      List.fold
        rows
        ~init:(0., 0., 0., 0.)
        ~f:(fun (d, g, a, b) (_, x, notional, de, _) ->
          match x.classified with
          | Excluded _ -> d, g, a, b
          | Trusted tr ->
            (match de with
             | Some de ->
               let di = Float.of_int tr.sign *. notional *. de in
               d +. di, g +. Float.abs di, a, b +. tr.dollar_delta
             | None ->
               (* Expired before entry: the sign is known but the delta is not. *)
               d, g, a +. notional, b +. tr.dollar_delta)
          | Ambiguous _ ->
            d, g, a +. (notional *. Option.value_map de ~default:1. ~f:Float.abs), b)
    in
    let candidates = List.filter rows ~f:(fun (_, x, _, _, _) -> is_candidate x.bucket) in
    let vol l =
      List.sum (module Int) l ~f:(fun ((t : Alpaca_wire.trade_obs), _, _, _, _) -> t.size)
    in
    Some
      { shift_ns
      ; d
      ; g
      ; a
      ; d_base
      ; eligible_volume = vol candidates
      ; aligned_volume =
          vol (List.filter candidates ~f:(fun (_, x, _, _, _) -> x.aligned))
      ; by_venue =
          merge_rows
            (List.map rows ~f:(fun ((t : Alpaca_wire.trade_obs), x, _, _, row) ->
               (t.venue, x.bucket), row))
      }
;;

let d_robust ?(reversal = false) ~rho m =
  let k = if reversal then 2. else 1. in
  Float.max 0. (Float.abs m.d -. m.a -. (k *. rho *. m.g))
;;

let rho_kill m =
  if Float.(m.g > 0.) then Some (Float.max 0. (Float.abs m.d -. m.a) /. m.g) else None
;;

(* ---- Responses ---- *)

let pair_response cfg feed w x y =
  let m sym t = mid_at cfg feed sym t in
  match
    ( m w.underlying x
    , m w.underlying y
    , m w.underlying w.entry
    , m w.etf x
    , m w.etf y
    , m w.etf w.entry )
  with
  | Some sx, Some sy, Some se, Some bx, Some by, Some be ->
    Some (10_000. *. (((sy -. sx) /. se) -. ((by -. bx) /. be)))
  | _ -> None
;;

type responses =
  { r_obs : float
  ; r_wait : float
  ; r_post : float
  }
[@@deriving sexp_of]

let responses cfg feed w =
  let r = pair_response cfg feed w in
  match r w.t0 w.t1, r w.t1 w.entry, r w.entry w.exit_ with
  | Some r_obs, Some r_wait, Some r_post -> Some { r_obs; r_wait; r_post }
  | _ -> None
;;

let r_pre ~direction r = Float.of_int direction *. (r.r_obs +. r.r_wait)

let r_remaining ~lambda ~d_robust ~r_pre =
  Float.max 0. ((lambda *. d_robust) -. Float.max 0. r_pre)
;;

let crossed_cost cfg feed w ~notional ~at_exit =
  let q sym t = quote cfg feed sym ~at:t ~decision_ns:t in
  match
    q w.underlying w.entry, q w.etf w.entry, q w.underlying at_exit, q w.etf at_exit
  with
  | Some ue, Some be, Some ux, Some bx ->
    let half (x : Alpaca_wire.quote_obs) =
      (x.ask -. x.bid) /. (2. *. Alpaca_wire.mid x)
    in
    let spread = 10_000. *. (half ue +. half be +. half ux +. half bx) in
    let commission (x : Alpaca_wire.quote_obs) =
      let n = Float.round_down (notional /. Alpaca_wire.mid x) in
      2. *. Float.max 1. (0.005 *. n)
    in
    Some (spread +. (10_000. /. notional *. (commission ue +. commission be)))
  | _ -> None
;;

(* ---- Gates ---- *)

type gate =
  { name : string
  ; passed : bool
  ; reasons : string list
  }
[@@deriving sexp_of]

let gate name reasons = { name; passed = List.is_empty reasons; reasons }

type observed =
  { window : window
  ; by_shift : marked list
  ; responses : responses option
  ; cost_entry : float option
  ; cost_observed : float option
  }

let observe cfg feed ~contracts ~notional w =
  match
    List.map cfg.shifts_ns ~f:(fun shift_ns -> mark cfg feed ~contracts w ~shift_ns)
    |> Option.all
  with
  | None -> None
  | Some by_shift ->
    Some
      { window = w
      ; by_shift
      ; responses = responses cfg feed w
      ; cost_entry = crossed_cost cfg feed w ~notional ~at_exit:w.entry
      ; cost_observed = crossed_cost cfg feed w ~notional ~at_exit:w.exit_
      }
;;

let nominal o = List.find o.by_shift ~f:(fun m -> m.shift_ns = 0)
let sign x = Float.(if x > 0. then 1 else if x < 0. then -1 else 0)
let directional ~rho m = Float.(abs m.d > m.a + (rho * m.g))

let gate_a
      cfg
      ~(opra : Alpaca_wire.Receipt_gate.stats)
      ~(sip : Alpaca_wire.Receipt_gate.stats)
      ~subscribed
      obs
  =
  let both f = f opra + f sip in
  let count label n = Option.some_if (n > 0) (sprintf "%s: %d" label n) in
  let nominals = List.filter_map obs ~f:nominal in
  let elig = List.sum (module Int) nominals ~f:(fun m -> m.eligible_volume) in
  let aligned = List.sum (module Int) nominals ~f:(fun m -> m.aligned_volume) in
  let alignment =
    if elig = 0
    then Some "no eligible I/S volume"
    else (
      let frac = Float.of_int aligned /. Float.of_int elig in
      Option.some_if
        Float.(frac < cfg.min_alignment)
        (sprintf "aligned volume %d/%d below %.2f" aligned elig cfg.min_alignment))
  in
  let reversals =
    List.count obs ~f:(fun o ->
      match nominal o with
      | Some m when directional ~rho:cfg.rho_primary m ->
        let d0 = sign m.d in
        List.exists o.by_shift ~f:(fun m' -> sign m'.d = -d0)
      | _ -> false)
  in
  gate
    "A_feed_integrity"
    (List.filter_opt
       [ count "407 slow client" (both (fun x -> x.slow_client_407))
       ; count "405/413 subscription errors" (both (fun x -> x.subscription_errors))
       ; count "disconnects" (both (fun x -> x.disconnects))
       ; count "stream gaps" (both (fun x -> x.gaps))
       ; count "backlog over 1 s" (both (fun x -> x.backlog_violations))
       ; count "receipt clock regressions" (both (fun x -> x.receipt_regressions))
       ; Option.some_if
           (subscribed < cfg.intended_contracts)
           (sprintf "subscribed %d/%d" subscribed cfg.intended_contracts)
       ; alignment
       ; count "direction reversed under timing stress" reversals
       ])
;;

type distribution =
  { overall : (bucket * bucket_row) list
  ; by_venue : ((string * bucket) * bucket_row) list
  ; by_underlying : ((string * bucket) * bucket_row) list
  }
[@@deriving sexp_of]

let gate_b cfg obs =
  let with_nominal =
    List.filter_map obs ~f:(fun o -> Option.map (nominal o) ~f:(fun m -> o, m))
  in
  let by_venue =
    merge_rows (List.concat_map with_nominal ~f:(fun (_, m) -> m.by_venue))
  in
  let by_underlying =
    merge_rows
      (List.concat_map with_nominal ~f:(fun (o, m) ->
         List.map m.by_venue ~f:(fun ((_, b), r) -> (o.window.underlying, b), r)))
  in
  let overall =
    List.map all_buckets ~f:(fun b ->
      ( b
      , List.fold by_venue ~init:empty_row ~f:(fun acc ((_, b'), r) ->
          if equal_bucket b b' then add_row acc r else acc) ))
  in
  let survives o = List.for_all o.by_shift ~f:(directional ~rho:cfg.rho_primary) in
  ( gate
      "B_condition_integrity"
      (if List.exists obs ~f:survives
       then []
       else [ "no window keeps |D| > A + 0.5G under every timing alignment" ])
  , { overall; by_venue; by_underlying } )
;;

type calibration =
  { lambda_total : float
  ; lambda_post : float
  }
[@@deriving sexp_of]

let calibrate (_ : config) obs =
  let rows =
    List.filter_map obs ~f:(fun o ->
      match nominal o, o.responses with
      | Some m, Some r -> Some (m.d, r.r_obs +. r.r_wait +. r.r_post, r.r_post)
      | _ -> None)
  in
  let den = List.sum (module Float) rows ~f:(fun (d, _, _) -> d *. d) in
  let coef f =
    if Float.(den > 0.)
    then
      Float.max
        0.
        (List.sum (module Float) rows ~f:(fun (d, rt, rp) -> d *. f rt rp) /. den)
    else 0.
  in
  { lambda_total = coef (fun rt _ -> rt); lambda_post = coef (fun _ rp -> rp) }
;;

type decision =
  { window : window
  ; direction : int
  ; j_hat : float
  ; base_direction : int
  ; structural_net : float
  ; baseline_net : float
  ; post_gross : float
  }
[@@deriving sexp_of]

let decide cfg cal (o : observed) =
  match o.responses, o.cost_observed, nominal o with
  | Some r, Some cost_obs, Some m0 ->
    let per_shift =
      List.map o.by_shift ~f:(fun m ->
        let dir = sign m.d in
        let dr = d_robust ~rho:cfg.rho_primary m in
        let rp = r_pre ~direction:dir r in
        let j =
          Float.min
            (r_remaining ~lambda:cal.lambda_total ~d_robust:dr ~r_pre:rp)
            (cal.lambda_post *. dr)
        in
        dir, j)
    in
    let dirs = List.map per_shift ~f:fst |> List.dedup_and_sort ~compare:Int.compare in
    let j_hat =
      List.fold per_shift ~init:Float.infinity ~f:(fun acc (_, j) -> Float.min acc j)
    in
    let threshold =
      Option.value_map
        o.cost_entry
        ~default:Float.infinity
        ~f:(Float.max cfg.cost_floor_bp)
    in
    let direction =
      match dirs with
      | [ d ] when d <> 0 && Float.(j_hat > threshold) -> d
      | _ -> 0
    in
    let cost = Float.max cfg.cost_floor_bp cost_obs in
    let net dir = if dir = 0 then 0. else (Float.of_int dir *. r.r_post) -. cost in
    let base_direction = sign m0.d_base in
    Some
      { window = o.window
      ; direction
      ; j_hat
      ; base_direction
      ; structural_net = net direction
      ; baseline_net = net base_direction
      ; post_gross = Float.of_int direction *. r.r_post
      }
  | _ -> None
;;

let gate_c cfg ~session1 ~session2 =
  let cal = calibrate cfg session1 in
  let decided = List.map session2 ~f:(decide cfg cal) in
  let decisions = List.filter_opt decided in
  let incomplete = List.count decided ~f:Option.is_none in
  let qualifying = List.filter decisions ~f:(fun d -> d.direction <> 0) in
  let total f l = List.sum (module Float) l ~f in
  let post = total (fun d -> d.post_gross) qualifying in
  let net = total (fun d -> d.structural_net) decisions in
  let incr = total (fun d -> d.structural_net -. d.baseline_net) decisions in
  let reasons =
    List.filter_opt
      [ Option.some_if
          (incomplete > 0)
          (sprintf "%d session-2 windows incomplete" incomplete)
      ; Option.some_if (List.is_empty qualifying) "no qualifying structural opportunity"
      ; Option.some_if Float.(post <= 0.) (sprintf "post-delay gross %.2f bp <= 0" post)
      ; Option.some_if Float.(net <= 0.) (sprintf "pessimistic net %.2f bp <= 0" net)
      ; Option.some_if Float.(incr <= 0.) (sprintf "incremental net %.2f bp <= 0" incr)
      ]
  in
  gate "C_remaining_impact" reasons, cal, decisions
;;

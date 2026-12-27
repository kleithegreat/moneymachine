(* Synthetic F3 market; see f3_market.mli. Invariants: every draw comes from a
   stream keyed by (seed, purpose, session, name), so sessions are independent
   of one another's draws; only sums and products are used to make normal
   draws, so a run is bit-identical across machines. *)

type date = F3_input.date

type stock =
  { underlying : string
  ; price0 : float
  ; adv : float
  ; vol : float
  }

type fund =
  { ticker : string
  ; aum0 : float
  ; nav0 : float
  ; turnover : float
  }

type hazards =
  { late : float
  ; missing : float
  ; restated : float
  ; restated_late : float
  ; withdrawn : float
  ; quote_gap : float
  ; no_borrow : float
  ; halted : float
  ; late_trade : float
  }

let no_hazards =
  { late = 0.
  ; missing = 0.
  ; restated = 0.
  ; restated_late = 0.
  ; withdrawn = 0.
  ; quote_gap = 0.
  ; no_borrow = 0.
  ; halted = 0.
  ; late_trade = 0.
  }
;;

type direxion_truth =
  { market_value_is_notional : bool
  ; trade_date_is_close : bool
  }

let matching_conventions t =
  { F3_issuer.exposure =
      (if t.market_value_is_notional
       then Assume_market_value_is_notional
       else Assume_shares_times_price)
  ; dating =
      (if t.trade_date_is_close
       then Assume_trade_date_is_close
       else Assume_trade_date_is_next_session)
  }
;;

type params =
  { seed : int
  ; sessions : int
  ; stocks : stock list
  ; funds : fund list
  ; common : float
  ; premium_persistence : float
  ; imbalance : float
  ; creation_fidelity : float
  ; creation_noise : float
  ; exposure_error : float
  ; impact : float
  ; hazards : hazards
  ; actions : (int * F3_observe.action) list
  ; truth : direxion_truth
  }

(* {2 Planning sizes} *)

let concentrated =
  let stock underlying price0 adv vol = { underlying; price0; adv; vol }
  and fund ticker aum0 nav0 = { ticker; aum0; nav0; turnover = 0.15 } in
  { seed = 1
  ; sessions = 60
  ; stocks =
      [ stock "NVDA" 150. 30e9 0.03
      ; stock "TSLA" 300. 30e9 0.035
      ; stock "COIN" 250. 2.5e9 0.045
      ; stock "AAPL" 200. 10e9 0.016
      ; stock "MSFT" 400. 9e9 0.014
      ; stock "AMZN" 200. 9e9 0.019
      ; stock "GOOGL" 180. 7e9 0.018
      ]
  ; funds =
      [ fund "NVDL" 4e9 60.
      ; fund "TSLR" 3e8 25.
      ; fund "CONL" 8e8 30.
      ; fund "NVDU" 6e8 80.
      ; fund "NVDD" 4e7 20.
      ; fund "TSLL" 5e9 15.
      ; fund "TSLS" 1e8 20.
      ; fund "AAPU" 2e8 30.
      ; fund "AAPD" 3e7 18.
      ; fund "MSFU" 2e8 40.
      ; fund "MSFD" 2e7 15.
      ; fund "AMZU" 2e8 35.
      ; fund "AMZD" 2e7 14.
      ; fund "GGLL" 4e8 40.
      ; fund "GGLS" 2e7 13.
      ]
  ; common = 0.35
  ; premium_persistence = 0.7
  ; imbalance = 0.2
  ; creation_fidelity = 0.
  ; creation_noise = 0.
  ; exposure_error = 0.0015
  ; impact = 0.
  ; hazards = no_hazards
  ; actions = []
  ; truth = { market_value_is_notional = true; trade_date_is_close = true }
  }
;;

let equal_sizes =
  { concentrated with
    stocks =
      List.map
        (fun s -> { s with price0 = 200.; adv = 1e10; vol = 0.02 })
        concentrated.stocks
  ; funds = List.map (fun f -> { f with aum0 = 5e8; nav0 = 40. }) concentrated.funds
  }
;;

let with_turnover turnover p =
  { p with funds = List.map (fun f -> { f with turnover }) p.funds }
;;

(* {2 Calendar: 2025 sessions} *)

let d year month day : date = { year; month; day }

let holidays =
  [ 1, 1; 1, 9; 1, 20; 2, 17; 4, 18; 5, 26; 6, 19; 7, 4; 9, 1; 11, 27; 12, 25 ]
;;

let early_close (x : date) =
  x.year = 2025 && List.mem (x.month, x.day) [ 7, 3; 11, 28; 12, 24 ]
;;

let all_sessions =
  let month_days = [| 31; 28; 31; 30; 31; 30; 31; 31; 30; 31; 30; 31 |] in
  let days =
    List.concat (List.init 12 (fun m -> List.init month_days.(m) (fun k -> m + 1, k + 1)))
  in
  (* 2025-01-01 is a Wednesday: day index 0 has weekday 3 (Sunday = 0). *)
  List.filteri
    (fun i md ->
       let weekday = (i + 3) mod 7 in
       weekday <> 0 && weekday <> 6 && not (List.mem md holidays))
    days
  |> List.map (fun (m, k) -> d 2025 m k)
  |> Array.of_list
;;

let max_sessions = Array.length all_sessions

let compare_date (a : date) (b : date) =
  compare (a.year, a.month, a.day) (b.year, b.month, b.day)
;;

(* Outside 2025's list the neighbour is a placeholder that no fixture uses as
   a session, kept so the functions are total. *)
let calendar : F3_issuer.calendar =
  { next_session =
      (fun x ->
        match
          List.find_opt (fun y -> compare_date y x > 0) (Array.to_list all_sessions)
        with
        | Some y -> y
        | None -> d 2026 1 2)
  ; previous_session =
      (fun x ->
        match
          List.find_opt
            (fun y -> compare_date y x < 0)
            (List.rev (Array.to_list all_sessions))
        with
        | Some y -> y
        | None -> d 2024 12 31)
  }
;;

(* Seconds since the epoch for a New York wall time on [x]. *)
let clock x h m =
  match F3_input.decision_at_1525_et ~session:x ~prior_close:(d 2024 12 30) with
  | Ok (e : F3_input.decision) -> e.at + (((h - 15) * 3600) + ((m - 25) * 60))
  | Error m -> invalid_arg ("F3_market: " ^ m)
;;

(* {2 Draws} *)

(* SplitMix64 seeded by the MD5 of the stream's name. *)
let stream seed parts =
  let digest = Digest.string (String.concat "/" (string_of_int seed :: parts)) in
  let state = ref (String.get_int64_le digest 0) in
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

(* Sum of twelve uniforms: mean 0, variance 1, and no libm call. *)
let normal u =
  let s = ref (-6.) in
  for _ = 1 to 12 do
    s := !s +. u ()
  done;
  !s
;;

let cents x = Float.round (x *. 100.) /. 100.

(* {2 World} *)

let bins = 78 (* five minutes each, 9:30 to 16:00 *)
let bin_a = 71 (* 15:25 *)
let bin_b = 75 (* 15:45 *)
let unit_shares = 25_000. (* Direxion's creation unit; assumed for both issuers *)

type book =
  { shares_outstanding : float
  ; nav : float
  ; direct : float
  ; swaps : F3_issuer.swap list
  ; close : float
  }

type world =
  { p : params
  ; dates : date array
  ; paths : float array array array (* session, stock, bin 0..78 *)
  ; volume : float array array
  ; books : book array array (* session, fund (roster order), after the close *)
  ; first_books : book array (* before the first session *)
  }

let params w = w.p
let sessions w = w.dates
let roster = Array.of_list F3_input.frozen_roster
let underlyings = Array.of_list F3_input.roster_underlyings

let index_of xs x =
  let rec go i = if xs.(i) = x then i else go (i + 1) in
  go 0
;;

let stock_of =
  Array.map (fun (e : F3_input.roster_entry) -> index_of underlyings e.underlying) roster
;;

let exposure b =
  List.fold_left
    (fun a (s : F3_issuer.swap) -> a +. s.inception_notional +. s.unrealized)
    b.direct
    b.swaps
;;

let assets b = b.shares_outstanding *. b.nav

let action_on p i subject =
  List.find_map
    (fun (i', (a : F3_observe.action)) ->
       if i' <> i
       then None
       else (
         match a with
         | Underlying_split s when s.underlying = subject ->
           Some (float_of_int s.new_shares /. float_of_int s.old_shares, 0.)
         | Cash_dividend c when c.underlying = subject -> Some (1., c.usd)
         | Fund_split s when s.ticker = subject ->
           Some (float_of_int s.new_shares /. float_of_int s.old_shares, 0.)
         | Underlying_split _ | Cash_dividend _ | Fund_split _ -> None))
    p.actions
  |> Option.value ~default:(1., 0.)
;;

type flow =
  { sign : float array (* premium sign per bin, 1..78 *)
  ; dollars : float array
  ; premium : float array
  }

let flow_of p i f ~aum =
  let e = roster.(f) in
  let fund = List.find (fun (x : fund) -> x.ticker = e.ticker) p.funds in
  let u = stream p.seed [ "flow"; string_of_int i; e.ticker ] in
  let sign = Array.make (bins + 1) (if u () < 0.5 then 1. else -1.) in
  let dollars = Array.make (bins + 1) 0.
  and premium = Array.make (bins + 1) 0. in
  for k = 1 to bins do
    if k > 1
    then
      sign.(k) <- (if u () < p.premium_persistence then sign.(k - 1) else -.sign.(k - 1));
    dollars.(k) <- fund.turnover *. aum /. float_of_int bins *. (0.5 +. u ());
    premium.(k) <- 0.0010 +. (0.0010 *. u ())
  done;
  { sign; dollars; premium }
;;

(* The fund's indicative value per share at a bin: the last quote before it. *)
let indicative (b : book) ~split ~base price =
  let beta = exposure b /. assets b in
  b.nav /. split *. (1. +. (beta *. ((price /. base) -. 1.)))
;;

(* Net signed shares per bin. *)
let signed p fl nav k =
  let shares = fl.dollars.(k) /. nav in
  fl.sign.(k) *. p.imbalance *. shares
;;

let base_price p i j prev_close =
  let split, dividend = action_on p i underlyings.(j) in
  (prev_close -. dividend) /. split
;;

(* Flow proxy value of signed shares up to bin [k], as F_hat in section 1.3. *)
let f_hat p fl b ~split ~base (path : float array) k =
  let q = ref 0. in
  for m = 1 to k do
    q := !q +. signed p fl (indicative b ~split ~base path.(m - 1)) m
  done;
  !q, !q *. indicative b ~split ~base path.(k)
;;

let weights = [| 0.5; 0.3; 0.2 |]

(* Reset to target at the close, spread over three counterparties; every
   twentieth session the contracts roll, moving unrealized into notional. *)
let reset (e : F3_input.roster_entry) ~target ~direct ~roll swaps =
  let need = target -. direct in
  List.mapi
    (fun c (s : F3_issuer.swap) ->
       let unrealized = if roll then 0. else s.unrealized in
       ignore e;
       { F3_issuer.inception_notional = cents ((weights.(c) *. need) -. unrealized)
       ; unrealized = cents unrealized
       })
    swaps
;;

let direct_share (e : F3_input.roster_entry) =
  if e.issuer = Direxion && e.lev > 0. then 0.1 else 0.
;;

let first_book p f =
  let e = roster.(f) in
  let fund = List.find (fun (x : fund) -> x.ticker = e.ticker) p.funds in
  let units = Float.max 1. (Float.round (fund.aum0 /. fund.nav0 /. unit_shares)) in
  let shares_outstanding = units *. unit_shares in
  let a = shares_outstanding *. fund.nav0 in
  let direct = cents (direct_share e *. a) in
  let stock = List.find (fun s -> s.underlying = e.underlying) p.stocks in
  { shares_outstanding
  ; nav = fund.nav0
  ; direct
  ; swaps =
      reset
        e
        ~target:(e.lev *. a)
        ~direct
        ~roll:true
        (List.init 3 (fun _ -> { F3_issuer.inception_notional = 0.; unrealized = 0. }))
  ; close = stock.price0
  }
;;

let validate p =
  let bad m = invalid_arg ("F3_market.build: " ^ m) in
  let same a b = List.sort compare a = List.sort compare b in
  if not (same (List.map (fun s -> s.underlying) p.stocks) F3_input.roster_underlyings)
  then bad "stocks are not the seven roster underlyings";
  if
    not
      (same
         (List.map (fun (f : fund) -> f.ticker) p.funds)
         (List.map (fun (e : F3_input.roster_entry) -> e.ticker) F3_input.frozen_roster))
  then bad "funds are not the frozen roster";
  if p.sessions < 1 || p.sessions > max_sessions then bad "sessions";
  let pos v = Float.is_finite v && v > 0. in
  List.iter
    (fun s ->
       if not (pos s.price0 && pos s.adv && Float.is_finite s.vol && s.vol >= 0.)
       then bad s.underlying)
    p.stocks;
  List.iter
    (fun (f : fund) ->
       if not (pos f.aum0 && pos f.nav0 && Float.is_finite f.turnover && f.turnover >= 0.)
       then bad f.ticker)
    p.funds;
  let unit v = v >= 0. && v <= 1. in
  let h = p.hazards in
  if
    not
      (List.for_all
         unit
         [ p.common
         ; p.premium_persistence
         ; p.imbalance
         ; p.creation_fidelity
         ; h.late
         ; h.missing
         ; h.restated
         ; h.restated_late
         ; h.withdrawn
         ; h.quote_gap
         ; h.no_borrow
         ; h.halted
         ; h.late_trade
         ])
  then bad "a probability or share is outside [0, 1]";
  if not (h.late +. h.missing +. h.restated +. h.restated_late +. h.withdrawn <= 1.)
  then bad "file hazards sum above 1";
  if
    not
      (List.for_all
         (fun v -> Float.is_finite v && v >= 0. && v < 0.5)
         [ p.creation_noise; p.exposure_error ]
       && Float.is_finite p.impact)
  then bad "creation_noise, exposure_error or impact"
;;

let build p =
  validate p;
  let n = p.sessions in
  let dates = Array.sub all_sessions 0 n in
  let nj = Array.length underlyings
  and nf = Array.length roster in
  let stocks =
    Array.map (fun u -> List.find (fun s -> s.underlying = u) p.stocks) underlyings
  in
  let paths = Array.init n (fun _ -> Array.make_matrix nj (bins + 1) 0.) in
  let volume = Array.make_matrix n nj 0. in
  let first_books = Array.init nf (first_book p) in
  let books = Array.make n first_books in
  let close = Array.map (fun s -> s.price0) stocks in
  for i = 0 to n - 1 do
    let label = string_of_int i in
    let before = if i = 0 then first_books else books.(i - 1) in
    let base = Array.init nj (fun j -> base_price p i j close.(j)) in
    let market = stream p.seed [ "market"; label ] in
    let regime = if market () < 0.15 then 2. else 1. in
    (* A fifth of the variance arrives overnight, the rest evenly by bin. *)
    let sd k = if k = 0 then sqrt 0.2 else sqrt (0.8 /. float_of_int bins) in
    let shared = Array.init (bins + 1) (fun _ -> normal market) in
    let own =
      Array.init nj (fun j -> stream p.seed [ "stock"; label; underlyings.(j) ])
    in
    let level = Array.copy base in
    let step ?(drift = fun _ -> 0.) k =
      for j = 0 to nj - 1 do
        let z =
          (sqrt p.common *. shared.(k)) +. (sqrt (1. -. p.common) *. normal own.(j))
        in
        let r = Float.max (-0.4) (stocks.(j).vol *. regime *. sd k *. z) +. drift j in
        level.(j) <- level.(j) *. (1. +. r);
        paths.(i).(j).(k) <- Float.max 0.01 (cents level.(j))
      done
    in
    for k = 0 to bin_b do
      step k
    done;
    let flows = Array.init nf (fun f -> flow_of p i f ~aum:(assets before.(f))) in
    let split_of f = fst (action_on p i roster.(f).ticker) in
    let proxy f k =
      let j = stock_of.(f) in
      f_hat p flows.(f) before.(f) ~split:(split_of f) ~base:base.(j) paths.(i).(j) k
    in
    (* True remaining reset at 15:45 over ADV; only this moves prices after it. *)
    let pressure =
      Array.init nj (fun j ->
        let path = paths.(i).(j) in
        let r_a = (path.(bin_a) /. base.(j)) -. 1.
        and r_late = (path.(bin_b) /. path.(bin_a)) -. 1. in
        let total = ref 0. in
        for f = 0 to nf - 1 do
          if stock_of.(f) = j
          then (
            let lev = roster.(f).lev in
            let late = snd (proxy f bin_b) -. snd (proxy f bin_a) in
            total
            := !total
               +. (exposure before.(f) *. (lev -. 1.) *. (1. +. r_a) *. r_late)
               +. (lev *. p.creation_fidelity *. late))
        done;
        !total /. stocks.(j).adv)
    in
    for k = bin_b + 1 to bins do
      step ~drift:(fun j -> p.impact *. pressure.(j) /. 3.) k
    done;
    let day = stream p.seed [ "volume"; label ] in
    for j = 0 to nj - 1 do
      volume.(i).(j) <- Float.round (stocks.(j).adv *. (0.7 +. (0.6 *. day ())))
    done;
    books.(i)
    <- Array.init nf (fun f ->
         let e = roster.(f)
         and b = before.(f)
         and j = stock_of.(f) in
         let split = split_of f in
         let r = (paths.(i).(j).(bins) /. base.(j)) -. 1. in
         let u = stream p.seed [ "book"; label; e.ticker ] in
         let nav =
           Float.max
             0.01
             (cents (b.nav /. split *. (1. +. (exposure b /. assets b *. r))))
         in
         let old = b.shares_outstanding *. split in
         let wanted =
           (p.creation_fidelity *. fst (proxy f bins))
           +. (p.creation_noise *. normal u *. old)
         in
         let units =
           Float.max
             1.
             (Float.round (old /. unit_shares) +. Float.round (wanted /. unit_shares))
         in
         let shares_outstanding = units *. unit_shares in
         let a = shares_outstanding *. nav in
         let direct = cents (direct_share e *. a) in
         let target = e.lev *. a *. (1. +. (p.exposure_error *. normal u)) in
         let marked =
           List.map
             (fun (s : F3_issuer.swap) ->
                { s with
                  unrealized =
                    s.unrealized +. ((s.inception_notional +. s.unrealized) *. r)
                })
             b.swaps
         in
         { shares_outstanding
         ; nav
         ; direct
         ; swaps = reset e ~target ~direct ~roll:(i mod 20 = 0) marked
         ; close = paths.(i).(j).(bins)
         });
    Array.iteri (fun j path -> close.(j) <- path.(bins)) paths.(i)
  done;
  { p; dates; paths; volume; books; first_books }
;;

let index w x =
  match Array.find_index (fun y -> compare_date x y = 0) w.dates with
  | Some i -> i
  | None -> invalid_arg "F3_market: not a session of this world"
;;

let book w ~close ticker =
  w.books.(index w close).(index_of
                             (Array.map
                                (fun (e : F3_input.roster_entry) -> e.ticker)
                                roster)
                             ticker)
;;

let scheduled w ~adv_sessions =
  Array.to_list w.dates
  |> List.filteri (fun i x -> i >= adv_sessions && not (early_close x))
;;

let outcome w ~session =
  let i = index w session in
  Array.to_list
    (Array.mapi
       (fun j u -> u, (w.paths.(i).(j).(bins) /. w.paths.(i).(j).(bin_b)) -. 1.)
       underlyings)
;;

(* {2 Publication} *)

let file_of w i f (b : book) : F3_issuer.file =
  let e = roster.(f)
  and close = w.dates.(i) in
  let current (s : F3_issuer.swap) = s.inception_notional +. s.unrealized in
  match e.issuer with
  | Graniteshares ->
    Gs
      { gs_ticker = e.ticker
      ; position_date = calendar.next_session close
      ; file_date = close
      ; gs_shares_outstanding = b.shares_outstanding
      ; gs_nav = b.nav
      ; gs_rows =
          List.map
            (fun s ->
               { F3_issuer.asset_group = "SW"
               ; identifier = e.underlying
               ; shares_par = current s /. b.close
               ; market_notional = current s
               })
            b.swaps
          @ [ { F3_issuer.asset_group = "CU"
              ; identifier = "USD"
              ; shares_par = assets b
              ; market_notional = assets b
              }
            ]
      }
  | Direxion ->
    let swap c s =
      { F3_issuer.stock_ticker = (if c = 2 then "" else e.underlying)
      ; description = Printf.sprintf "%s SWAP COUNTERPARTY %d" e.underlying (c + 1)
      ; shares = current s /. b.close
      ; row_price = b.close
      ; market_value =
          (if w.p.truth.market_value_is_notional then current s else s.unrealized)
      }
    in
    let direct =
      if b.direct = 0.
      then []
      else
        [ { F3_issuer.stock_ticker = e.underlying
          ; description = e.underlying ^ " COMMON STOCK"
          ; shares = b.direct /. b.close
          ; row_price = b.close
          ; market_value = b.direct
          }
        ]
    in
    Dx
      { dx_ticker = e.ticker
      ; trade_date =
          (if w.p.truth.trade_date_is_close then close else calendar.next_session close)
      ; dx_shares_outstanding = b.shares_outstanding
      ; dx_nav = b.nav
      ; dx_rows =
          direct
          @ List.mapi swap b.swaps
          @ [ { F3_issuer.stock_ticker = ""
              ; description = "CASH"
              ; shares = assets b
              ; row_price = 1.
              ; market_value = assets b
              }
            ]
      }
;;

(* Direxion appears just after 17:05 on the trade date and GraniteShares
   between 06:41 and 13:30 the next session (reconciliation, row 5). *)
let versions w i : F3_issuer.version list =
  let h = w.p.hazards in
  let close = w.dates.(i) in
  let next = calendar.next_session close in
  List.concat
    (List.init (Array.length roster) (fun f ->
       let e = roster.(f)
       and b = w.books.(i).(f) in
       let u = stream w.p.seed [ "publish"; string_of_int i; e.ticker ] in
       let span lo hi = lo + int_of_float (u () *. float_of_int (hi - lo)) in
       let usual =
         match e.issuer with
         | Direxion -> span (clock close 17 5) (clock close 17 15)
         | Graniteshares -> span (clock next 6 41) (clock next 13 30)
       in
       let id = Printf.sprintf "%s-%02d%02d" e.ticker close.month close.day in
       let good received =
         { F3_issuer.id; received = Some received; content = Published (file_of w i f b) }
       in
       (* The wrong version misstates shares outstanding by one creation unit. *)
       let wrong =
         { (good usual) with
           content =
             Published
               (file_of
                  w
                  i
                  f
                  { b with shares_outstanding = b.shares_outstanding +. unit_shares })
         }
       in
       let x = u () in
       let c1 = h.late in
       let c2 = c1 +. h.missing in
       let c3 = c2 +. h.restated in
       let c4 = c3 +. h.restated_late in
       let c5 = c4 +. h.withdrawn in
       if x < c1
       then [ good (span (clock next 15 30) (clock next 18 0)) ]
       else if x < c2
       then []
       else if x < c3
       then [ wrong; good (span (clock next 13 31) (clock next 15 0)) ]
       else if x < c4
       then [ wrong; good (span (clock next 15 26) (clock next 18 0)) ]
       else if x < c5
       then
         [ good usual
         ; { F3_issuer.id
           ; received = Some (span (clock next 13 31) (clock next 15 0))
           ; content = Withdrawn { ticker = e.ticker; close }
           }
         ]
       else [ good usual ]))
;;

let bars_of w i : F3_observe.bar F3_observe.stamped list =
  let x = w.dates.(i) in
  Array.to_list
    (Array.mapi
       (fun j u ->
          { F3_observe.at = clock x 16 0
          ; received = Some (clock x 16 30)
          ; value =
              { F3_observe.b_underlying = u
              ; b_session = x
              ; close = w.paths.(i).(j).(bins)
              ; dollar_volume = w.volume.(i).(j)
              }
          })
       underlyings)
;;

let actions_of w i : F3_observe.actions F3_observe.stamped list =
  let x = w.dates.(i) in
  let u = stream w.p.seed [ "actions"; string_of_int i ] in
  if u () < w.p.hazards.missing
  then []
  else
    [ { at = clock x 8 0
      ; received = Some (clock x 8 0)
      ; value =
          { a_session = x
          ; items =
              List.filter_map (fun (i', a) -> if i' = i then Some a else None) w.p.actions
          }
      }
    ]
;;

let bin_time x k = clock x 9 30 + (300 * k)

let quotes_of w i : F3_observe.quote F3_observe.stamped list =
  let x = w.dates.(i) in
  List.concat
    (List.init (Array.length underlyings) (fun j ->
       let u = stream w.p.seed [ "quotes"; string_of_int i; underlyings.(j) ] in
       let gap = u () < w.p.hazards.quote_gap in
       List.init (bins + 1) (fun k ->
         let t = bin_time x k - 2 in
         let t = if k = 0 then t + 2 else t in
         { F3_observe.at = t
         ; received = Some (t + 1)
         ; value =
             { F3_observe.q_underlying = underlyings.(j); q_price = w.paths.(i).(j).(k) }
         })
       |> List.filteri (fun k _ -> not (gap && k = bin_b))))
;;

let trades_of w i : F3_observe.trade F3_observe.stamped list =
  let x = w.dates.(i) in
  let p = w.p in
  let before f = if i = 0 then w.first_books.(f) else w.books.(i - 1).(f) in
  List.concat
    (List.init (Array.length roster) (fun f ->
       let e = roster.(f)
       and j = stock_of.(f) in
       let b = before f in
       let split = fst (action_on p i e.ticker) in
       let base = base_price p i j b.close in
       let fl = flow_of p i f ~aum:(assets b) in
       let late = stream p.seed [ "reports"; string_of_int i; e.ticker ] in
       List.concat
         (List.init bins (fun m ->
            let k = m + 1 in
            let nav = indicative b ~split ~base w.paths.(i).(j).(k - 1) in
            let shares = fl.dollars.(k) /. nav in
            let at = bin_time x k - 150 in
            let received = if late () < p.hazards.late_trade then at + 3600 else at + 1 in
            let trade side s share =
              let t_shares = Float.round (share *. shares) in
              if t_shares <= 0. || nav <= 0.
              then []
              else
                [ { F3_observe.at
                  ; received = Some received
                  ; value =
                      { F3_observe.t_id = Printf.sprintf "%s:%d:%d:%s" e.ticker i k side
                      ; t_report = New
                      ; t_ticker = e.ticker
                      ; t_price = nav *. (1. +. (s *. fl.premium.(k)))
                      ; t_shares
                      }
                  }
                ]
            in
            trade "with" fl.sign.(k) ((1. +. p.imbalance) /. 2.)
            @ trade "against" (-.fl.sign.(k)) ((1. -. p.imbalance) /. 2.)))))
;;

let execution_of w i : F3_observe.execution F3_observe.stamped list =
  let x = w.dates.(i) in
  let u = stream w.p.seed [ "execution"; string_of_int i ] in
  Array.to_list
    (Array.map
       (fun name ->
          let shortable = u () >= w.p.hazards.no_borrow in
          let halted = u () < w.p.hazards.halted in
          { F3_observe.at = clock x 15 44
          ; received = Some (clock x 15 44)
          ; value = { F3_observe.e_underlying = name; halted; shortable }
          })
       underlyings)
;;

let gather w ~daily ~intraday : F3_observe.archive =
  let over is g = List.concat_map (g w) is in
  { files = over daily versions
  ; bars = over daily bars_of
  ; actions = over intraday actions_of
  ; quotes = over intraday quotes_of
  ; trades = over intraday trades_of
  ; execution = over intraday execution_of
  }
;;

let range a b = List.init (max 0 (b - a + 1)) (fun k -> a + k)

let archive w ~from ~upto =
  let is = range (index w from) (index w upto) in
  gather w ~daily:is ~intraday:is
;;

let archive_for w ~session ~adv_sessions =
  let i = index w session in
  gather w ~daily:(range (max 0 (i - adv_sessions)) (i - 1)) ~intraday:[ i ]
;;

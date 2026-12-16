(* Generated hostile cases for the H-1 baseline grids and matching inputs (Ibit_match):
   tape validation, sign symmetry of B0 and B1, translation by whole weeks, equal-time
   ticks, and the exact R/S boundary of the depletion label. Synthetic taker tapes only. *)

open Adv
module M = Ibit_match
module A = Ibit_admit

let day = 86_400_000
let mon = Hl_flow_shock.days_of_civil 2026 6 22

(* A tape over the session's required span: ticks 150-900 ms apart (some sharing a known
   time), a log random walk in price, flow bursts that sometimes clear $3M a minute. *)
let ticks st z =
  let lo, hi = M.required_span z in
  let out = ref [] in
  let t = ref lo in
  let lp = ref (Float.log 60_000.) in
  let burst = ref 0 in
  while !t <= hi do
    if !burst = 0 && Random.State.int st 400 = 0
    then burst := 60 + Random.State.int st 120;
    let aggr =
      if Random.State.int st 100 < if !burst > 0 then 85 else 50 then 1 else -1
    in
    let usd =
      if !burst > 0
      then 2e4 +. Random.State.float st 1.5e5
      else 500. +. Random.State.float st 2e4
    in
    lp := !lp +. (float_of_int aggr *. Random.State.float st 4e-5);
    out := { M.tk = !t; px = Float.exp !lp; usd; aggr } :: !out;
    if !burst > 0 then decr burst;
    if Random.State.int st 6 <> 0 then t := !t + 150 + Random.State.int st 750
  done;
  List.rev !out
;;

let tape z ts =
  let lo, hi = M.required_span z in
  match M.tape ~lo ~hi ts with
  | Ok tp -> tp
  | Error e -> failwith (M.tape_error_name e)
;;

let grid cmp z ts =
  match M.grid cmp (tape z ts) ~day:z with
  | Ok (ps, _) -> ps
  | Error _ -> failwith "grid"
;;

let flip = function
  | A.Up -> A.Down
  | A.Down -> A.Up
;;

let tapes =
  let st = rng "match-tapes" in
  List.init 6 (fun _ -> ticks st mon)
;;

let test_tape () =
  let ts = List.hd tapes in
  let lo, hi = M.required_span mon in
  let bad f =
    Result.is_error (M.tape ~lo ~hi (List.mapi (fun i x -> if i = 10 then f x else x) ts))
  in
  List.iter
    (fun (name, f) -> check ("tick with " ^ name ^ " refused") (bad f))
    [ ("NaN price", fun x -> { x with M.px = nan })
    ; ("infinite price", fun x -> { x with M.px = infinity })
    ; ("zero price", fun x -> { x with M.px = 0. })
    ; ("negative notional", fun x -> { x with M.usd = -1. })
    ; ("NaN notional", fun x -> { x with M.usd = nan })
    ; ("aggr 0", fun x -> { x with M.aggr = 0 })
    ; ("aggr 2", fun x -> { x with M.aggr = 2 })
    ; ("known before lo", fun x -> { x with M.tk = lo - 1 })
    ];
  check
    "a swapped adjacent pair with distinct times is refused"
    (let a = Array.of_list ts in
     let i = ref 0 in
     while a.(!i).M.tk = a.(!i + 1).M.tk do
       incr i
     done;
     let x = a.(!i) in
     a.(!i) <- a.(!i + 1);
     a.(!i + 1) <- x;
     Result.is_error (M.tape ~lo ~hi (Array.to_list a)));
  check
    "hi at the embargo is refused"
    (Result.is_error
       (M.tape ~lo:(Hl_flow_shock.embargo_ms - 10) ~hi:Hl_flow_shock.embargo_ms []));
  check
    "a tape ending 1 ms before the required span is Tape_short"
    (Result.is_error
       (M.grid
          M.B1
          (Result.get_ok
             (M.tape ~lo ~hi:(hi - 1) (List.filter (fun x -> x.M.tk < hi) ts)))
          ~day:mon))
;;

let test_grid_symmetry () =
  let st = rng "match-symmetry" in
  let qualifying =
    List.fold_left
      (fun n ts -> n + List.length (grid M.B0 mon ts) + List.length (grid M.B1 mon ts))
      0
      tapes
  in
  Printf.printf
    "info  %d qualifying grid points over %d tapes\n"
    qualifying
    (List.length tapes);
  check
    "generated tapes qualify some B0 and B1 seconds"
    (List.for_all (fun ts -> grid M.B1 mon ts <> []) tapes
     && List.exists (fun ts -> grid M.B0 mon ts <> []) tapes);
  check
    "negating every aggressor flips every B1 point's sign, same seconds"
    (List.for_all
       (fun ts ->
          let neg = List.map (fun x -> { x with M.aggr = -x.M.aggr }) ts in
          List.map (fun (p : M.point) -> { p with sign = flip p.sign }) (grid M.B1 mon ts)
          = grid M.B1 mon neg)
       tapes);
  (* p -> c/p negates every M60 exactly in real arithmetic; a log ratio may round
     differently in the last bit, so only points away from the threshold are compared. *)
  check
    "inverting prices flips every B0 point's sign, same seconds"
    (List.for_all
       (fun ts ->
          let inv = List.map (fun x -> { x with M.px = 3.6e9 /. x.M.px }) ts in
          let a = grid M.B0 mon ts
          and b = grid M.B0 mon inv in
          let ta = List.map (fun (p : M.point) -> p.t) a
          and tb = List.map (fun (p : M.point) -> p.t) b in
          let common = List.filter (fun t -> List.mem t tb) ta in
          List.length common * 100 >= 99 * max (List.length ta) (List.length tb)
          && List.for_all
               (fun t ->
                  let s x = (List.find (fun (p : M.point) -> p.t = t) x).M.sign in
                  s b = flip (s a))
               common)
       tapes);
  check
    "translating tape and session by one week translates both grids"
    (List.for_all
       (fun ts ->
          let w = 7 * day in
          let moved = List.map (fun x -> { x with M.tk = x.M.tk + w }) ts in
          List.for_all
            (fun cmp ->
               List.map (fun (p : M.point) -> { p with t = p.t + w }) (grid cmp mon ts)
               = grid cmp (mon + 7) moved)
            [ M.B0; M.B1 ])
       tapes);
  (* Price is the last tick of equal known times, so a bin may follow the caller's
     canonical order; which seconds qualify, and their signs, may not. *)
  let ts_sign ps = List.map (fun (p : M.point) -> p.t, p.sign) ps in
  check
    "permuting ticks that share a known time changes no B1 second or sign"
    (List.for_all
       (fun ts ->
          let groups =
            List.fold_left
              (fun acc x ->
                 match acc with
                 | (g :: _ as grp) :: rest when g.M.tk = x.M.tk -> (x :: grp) :: rest
                 | _ -> [ x ] :: acc)
              []
              ts
          in
          let perm = List.concat_map (fun g -> shuffle st g) (List.rev groups) in
          ts_sign (grid M.B1 mon perm) = ts_sign (grid M.B1 mon ts))
       tapes)
;;

(* Label: R exactly when 5 depth(opp_now) >= 4 depth(opp_prior) on the exchange's decimals
   (PR 33 2472f89, PR 19's rule). Books are drawn as cent prices and thousandth sizes, so
   each float reads back as its decimal and the oracle is integer arithmetic; the now
   side is the prior with every size times 4/5 (exactly 0.80), then one thousandth more
   or less on one level. Float sums of these decimals are not exact. *)
let test_label () =
  let st = rng "match-label" in
  let lv p s =
    { M.lpx = float_of_string (Printf.sprintf "%d.%02d" (p / 100) (p mod 100))
    ; lsz = float_of_string (Printf.sprintf "%d.%03d" (s / 1000) (s mod 1000))
    }
  in
  let s0 =
    { M.sid = 0
    ; u = 0
    ; d = 0
    ; ssign = A.Up
    ; flow_usd = 3e6
    ; ratio = 20.
    ; opp_prior = [| lv 100 1000 |]
    ; opp_now = [| lv 100 1000 |]
    ; fresh = true
    ; aligned = true
    }
  in
  let depth ls = List.fold_left (fun a (p, s) -> a + (p * s)) 0 ls in
  check
    "2000 decimal books at and one thousandth around 0.80 label as exact integers decide"
    (List.for_all
       (fun _ ->
          let n = 1 + Random.State.int st 5 in
          let prior =
            List.init n (fun _ ->
              1 + Random.State.int st 10_000_000, 5 * (1 + Random.State.int st 200_000))
          in
          let at = List.map (fun (p, s) -> p, s * 4 / 5) prior in
          let k = Random.State.int st n in
          let bump d = List.mapi (fun i (p, s) -> if i = k then p, s + d else p, s) at in
          List.for_all
            (fun now ->
               let arr l = Array.of_list (List.map (fun (p, s) -> lv p s) l) in
               let l = M.label { s0 with opp_prior = arr prior; opp_now = arr now } in
               l = M.Replenished = (5 * depth now >= 4 * depth prior))
            (List.filter (List.for_all (fun (_, s) -> s >= 0)) [ bump (-1); at; bump 1 ]))
       (List.init 2_000 Fun.id));
  check
    "prior 5, now 4: exactly 0.80 is Replenished"
    (M.label { s0 with opp_prior = [| lv 100 5000 |]; opp_now = [| lv 100 4000 |] }
     = M.Replenished)
;;

let () =
  test_tape ();
  test_grid_symmetry ();
  test_label ();
  finish "adv_match"
;;

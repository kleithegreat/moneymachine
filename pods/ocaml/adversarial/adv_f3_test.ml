(* Generated hostile rosters for the F3 decision boundary (F3_input): random valid inputs
   permuted and duplicated, single planted faults, nonfinite, subnormal and overflowing
   amounts, hostile returns and receipt clock edges. Every value is invented here. *)

open Adv
open F3_input

let fcheck = F3_input.check
let check = Adv.check
let session = { year = 2025; month = 7; day = 23 }
let prior_close = { year = 2025; month = 7; day = 22 }
let at = 1753298700 (* 2025-07-23 15:25 EDT *)
let decision = { session; prior_close; at }

let field (e : roster_entry) =
  match e.issuer with
  | Graniteshares -> Gs_daily_market_notional
  | Direxion -> Nport_notional_amt
;;

(* AUM spread over seven orders of magnitude, exposure within 5% of target leverage. *)
let roster st =
  let rows =
    List.map
      (fun (e : roster_entry) ->
         let a0 = 10. ** (3. +. Random.State.float st 7.) in
         let drift = 0.95 +. Random.State.float st 0.1 in
         { f_ticker = e.ticker
         ; f_issuer = e.issuer
         ; f_underlying = e.underlying
         ; f_lev = e.lev
         ; net_assets = a0
         ; direct_equity = 0.
         ; swaps = [ { field = field e; amount = e.lev *. a0 *. drift } ]
         ; dating = Dated { as_of = prior_close; effective = session }
         ; received = Some (at - Random.State.int st 86_400)
         })
      frozen_roster
  in
  let advs =
    List.map
      (fun u ->
         { adv_underlying = u
         ; adv = 10. ** (5. +. Random.State.float st 6.)
         ; adv_window_end = prior_close
         ; adv_received = Some (at - Random.State.int st 86_400)
         })
      roster_underlyings
  in
  rows, advs
;;

let issues rows advs =
  match fcheck decision rows advs with
  | Ok _ -> []
  | Error is -> List.map issue_to_tsv is
;;

let bits x = Int64.bits_of_float x

let rand_leg st u =
  { leg_underlying = u
  ; r_a = Random.State.float st 0.1 -. 0.05
  ; r_late = Random.State.float st 0.1 -. 0.05
  }
;;

let test_valid () =
  let st = rng "f3-valid" in
  let n_ok = ref 0 in
  check
    "300 generated rosters: check is invariant under row and ADV permutation, scores \
     bit-identical"
    (List.for_all
       (fun _ ->
          let rows, advs = roster st in
          match
            fcheck decision rows advs, fcheck decision (shuffle st rows) (shuffle st advs)
          with
          | Ok a, Ok b ->
            incr n_ok;
            List.for_all
              (fun u ->
                 let l = rand_leg st u in
                 bits (delta_s a u ~r_a:l.r_a ~r_late:l.r_late)
                 = bits (delta_s b u ~r_a:l.r_a ~r_late:l.r_late)
                 && bits (stress_radius a u) = bits (stress_radius b u))
              roster_underlyings
          | _ -> false)
       (List.init 300 Fun.id));
  Printf.printf "info %d generated rosters checked\n" !n_ok;
  check
    "300 rosters: guarded values equal the float scores bit for bit"
    (List.for_all
       (fun _ ->
          let rows, advs = roster st in
          match fcheck decision rows advs with
          | Error _ -> false
          | Ok c ->
            List.for_all
              (fun u ->
                 let l = rand_leg st u in
                 bits (delta_s_guarded c u ~r_a:l.r_a ~r_late:l.r_late).F3_guard.value
                 = bits (delta_s c u ~r_a:l.r_a ~r_late:l.r_late)
                 && bits (stress_radius_guarded c u).value = bits (stress_radius c u)
                 && bits (naive_guarded c u ~r_late:l.r_late).value
                    = bits (naive c u ~r_late:l.r_late))
              roster_underlyings)
       (List.init 300 Fun.id));
  check
    "rank_survives is antisymmetric: X over Y and Y over X never both survive"
    (List.for_all
       (fun _ ->
          let rows, advs = roster st in
          match fcheck decision rows advs with
          | Error _ -> false
          | Ok c ->
            let u = pick st roster_underlyings in
            let v = pick st (List.filter (( <> ) u) roster_underlyings) in
            let x = rand_leg st u
            and y = rand_leg st v in
            not (rank_survives c ~x ~y && rank_survives c ~x:y ~y:x))
       (List.init 500 Fun.id))
;;

(* Values a net assets or ADV field can never hold: nonfinite, zero, subnormal or negative. *)
let hostile_floats = [ nan; infinity; neg_infinity; 0.; -0.; 5e-324; -1. ]
let nonfinite = [ nan; infinity; neg_infinity ]

(* One planted fault per roster: refused, and the issue list does not depend on order. *)
let faults st (rows, advs) =
  let i = Random.State.int st (List.length rows) in
  let at_i f = List.mapi (fun j r -> if j = i then f r else r) rows in
  match Random.State.int st 9 with
  | 0 -> at_i (fun r -> { r with net_assets = pick st hostile_floats }), advs
  | 1 ->
    ( at_i (fun r ->
        { r with swaps = [ { (List.hd r.swaps) with amount = pick st nonfinite } ] })
    , advs )
  | 2 ->
    at_i (fun r -> { r with received = Some (at + 1 + Random.State.int st 1000) }), advs
  | 3 -> at_i (fun r -> { r with received = None }), advs
  | 4 -> List.nth rows i :: rows, advs
  | 5 -> List.filteri (fun j _ -> j <> i) rows, advs
  | 6 ->
    ( at_i (fun r -> { r with dating = Dated { as_of = session; effective = session } })
    , advs )
  | 7 ->
    ( rows
    , List.mapi
        (fun j a ->
           if j = i mod List.length advs
           then { a with adv = pick st hostile_floats }
           else a)
        advs )
  | _ -> rows, List.nth advs (i mod List.length advs) :: advs
;;

let test_faults () =
  let st = rng "f3-faults" in
  check
    "600 single-fault rosters: refused without raising, issues independent of order"
    (List.for_all
       (fun _ ->
          let rows, advs = faults st (roster st) in
          no_raise (fun () -> fcheck decision rows advs)
          && (match fcheck decision rows advs with
              | Error _ -> true
              | Ok _ -> false)
          && issues rows advs = issues (shuffle st rows) (shuffle st advs))
       (List.init 600 Fun.id))
;;

let test_extremes () =
  let st = rng "f3-extremes" in
  (* Finite but enormous books: every score either finite or refused; a nonfinite gap
     never survives. *)
  List.iter
    (fun a0 ->
       let rows, advs = roster st in
       let rows =
         List.map
           (fun r ->
              { r with
                net_assets = a0
              ; swaps = [ { (List.hd r.swaps) with amount = r.f_lev *. a0 } ]
              })
           rows
       in
       let ok =
         match fcheck decision rows advs with
         | Error _ -> true
         | Ok c ->
           List.for_all
             (fun u ->
                let v = pick st (List.filter (( <> ) u) roster_underlyings) in
                let x = rand_leg st u
                and y = rand_leg st v in
                match rank_gap c ~x ~y with
                | g -> Float.is_finite g.F3_guard.value || not (rank_survives c ~x ~y)
                | exception Invalid_argument _ -> true)
             roster_underlyings
       in
       check
         (Printf.sprintf
            "net assets %g: refused, or every gap finite or not surviving"
            a0)
         ok)
    [ 1e150; 1e300; max_float /. 4.; 1e-300 ];
  (* Hostile returns on a valid roster. *)
  let rows, advs = roster st in
  (match fcheck decision rows advs with
   | Error _ -> check "base roster for hostile returns is valid" false
   | Ok c ->
     List.iter
       (fun r ->
          let x = { leg_underlying = "NVDA"; r_a = 0.; r_late = r }
          and y = { leg_underlying = "AAPL"; r_a = 0.; r_late = 0. } in
          check
            (Printf.sprintf "late return %g never survives a rank comparison" r)
            (match rank_survives c ~x ~y, rank_survives c ~x:y ~y:x with
             | a, b -> (not a) && not b
             | exception Invalid_argument _ -> true))
       [ nan; infinity; neg_infinity; 1e308 ]);
  (* Receipt clock edges. *)
  let rows, advs = roster st in
  let set rc = List.map (fun r -> { r with received = rc }) rows in
  check
    "every receipt exactly at the decision is accepted"
    (issues (set (Some at)) advs = []);
  check
    "a receipt one second after the decision is refused"
    (issues (set (Some (at + 1))) advs <> []);
  List.iter
    (fun t ->
       check
         (Printf.sprintf "receipt %d: no exception" t)
         (no_raise (fun () -> fcheck decision (set (Some t)) advs));
       check
         (Printf.sprintf "decision instant %d: refused without raising" t)
         (no_raise (fun () -> fcheck { decision with at = t } rows advs)
          &&
          match fcheck { decision with at = t } rows advs with
          | Error _ -> true
          | Ok _ -> false))
    [ max_int; min_int; -1 ];
  List.iter
    (fun (y, m, d) ->
       let dt = { year = y; month = m; day = d } in
       check
         (Printf.sprintf
            "decision builder with session %04d-%02d-%02d: an error, never an exception"
            y
            m
            d)
         (match decision_at_1525_et ~session:dt ~prior_close:dt with
          | Error _ -> true
          | Ok _ -> false
          | exception _ -> false))
    [ max_int, 1, 1
    ; min_int, 1, 1
    ; 2025, 13, 1
    ; 2025, 2, 29
    ; 2024, 0, 10
    ; 2025, 7, 0
    ; 2025, 7, 32
    ];
  check
    "ADV error bounds that are nonfinite or negative are refused, never raise"
    (List.for_all
       (fun e ->
          no_raise (fun () -> fcheck ~adv_errors:[ "NVDA", e ] decision rows advs)
          &&
          match fcheck ~adv_errors:[ "NVDA", e ] decision rows advs with
          | Error _ -> true
          | Ok _ -> false)
       [ nan; infinity; -1.; -0.0000001; max_float ])
;;

let () =
  test_valid ();
  test_faults ();
  test_extremes ();
  finish "adv_f3"
;;

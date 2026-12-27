(* Wave 23N attacks on the F3 position selectors. Synthetic only; [gap] and [judgment]
   print a status and never fail the suite. Findings: wiki/systems/red-team-w23.md. *)

module F = F3_input
module S = F3_stress
module P = F3_select

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let gap name reproduced =
  Printf.printf "%s %s\n" (if reproduced then "GAP  " else "fixed") name
;;

let judgment name reproduced =
  Printf.printf "%s %s\n" (if reproduced then "JUDGE" else "fixed") name
;;

let session = { F.year = 2025; month = 7; day = 23 }
let prior_close = { F.year = 2025; month = 7; day = 22 }

let checked =
  let d = Result.get_ok (F.decision_at_1525_et ~session ~prior_close) in
  let received = Some (d.at - 3600) in
  let rows =
    List.map
      (fun (e : F.roster_entry) ->
         { F.f_ticker = e.ticker
         ; f_issuer = e.issuer
         ; f_underlying = e.underlying
         ; f_lev = e.lev
         ; net_assets = 1e9
         ; direct_equity = 0.
         ; swaps =
             [ { F.field =
                   (match e.issuer with
                    | Graniteshares -> Gs_daily_market_notional
                    | Direxion -> Nport_notional_amt)
               ; amount = e.lev *. 1e9
               }
             ]
         ; dating = F.Dated { as_of = prior_close; effective = session }
         ; received
         })
      F.frozen_roster
  and advs =
    List.map
      (fun u ->
         { F.adv_underlying = u
         ; adv = 1e10
         ; adv_window_end = prior_close
         ; adv_received = received
         })
      F.roster_underlyings
  in
  match F.check d rows advs with
  | Ok c -> c
  | Error _ -> failwith "fixture roster refused"
;;

let contract ?(rule = P.Opposing_signs) ?(abstention = P.Always_trade) ?limit () =
  Result.get_ok
    (P.contract
       ~name:"red team"
       ~rule
       ~pairs:2
       ~infeasible:P.Substitute
       ~abstention
       ~leg_usd:20_000.
       ~max_participation:limit
       ~frozen:true)
;;

let market ?(adv = 1e10) u =
  { P.m_underlying = u
  ; price = 100.
  ; dollar_adv = adv
  ; buy = P.Allowed
  ; sell_short = P.Allowed
  }
;;

(* The day's morning return and a late return, both in +-5%. *)
let returns seed =
  let st = Random.State.make [| seed; 23 |] in
  let r () = Random.State.float st 1. in
  List.map (fun u -> u, (0.1 *. r ()) -. 0.05, (0.1 *. r ()) -. 0.05) F.roster_underlyings
;;

let legs ?(timed = true) l =
  let d = F.decision_of checked in
  let known = if timed then Some { S.first = d.at; late = F.second_mark d } else None in
  List.map
    (fun (u, r_a, r_late) ->
       S.of_checked ?known checked { F.leg_underlying = u; r_a; r_late })
    l
;;

let decide ?(adv = 1e10) ?timed c l =
  P.decide c (List.map (fun (u, _, _) -> market ~adv u) l) (legs ?timed l)
;;

(* ---- 1. Nothing says where a late return ends ----

   Entry follows the 15:45 observation and exit is by 15:59. The two returns below are
   independent, so the 15:45 score says nothing about the holding period. Measuring the
   late return through 15:59 instead makes the same rule look right. *)

let test_full_session () =
  let c = contract () in
  let score through_exit =
    let right = ref 0
    and total = ref 0
    and marked = ref 0
    and checked = ref 0 in
    for seed = 1 to 400 do
      let l = returns seed in
      let hold = List.map (fun (u, _, late) -> u, late) (returns (10_000 + seed)) in
      let seen =
        List.map
          (fun (u, a, late) ->
             u, a, if through_exit then late +. List.assoc u hold else late)
          l
      in
      match decide ~timed:(not through_exit) c seen with
      | Error _ -> ()
      | Ok d ->
        if d.certificate.provenance = S.Checked then incr checked;
        if d.certificate.execution <> S.Executable then incr marked;
        List.iter
          (fun (u, q) ->
             incr total;
             if float_of_int q *. List.assoc u hold > 0. then incr right)
          d.positions.structural_positions
    done;
    100. *. float_of_int !right /. float_of_int (max 1 !total), !checked, !marked
  in
  let honest, _, _ = score false
  and leaked, checked, marked = score true in
  Printf.printf
    "     legs right over the holding period: %.0f%% with the 15:45 return, %.0f%% with \
     the return through exit\n"
    honest
    leaked;
  check "the honest score is near 50%" (Float.abs (honest -. 50.) < 5.);
  gap
    "F3 selector: a late return measured through the exit is certified [checked], not \
     held"
    (leaked > 65. && marked < checked);
  let c = contract () in
  gap
    "F3 selector: executable_disagreement stays true for untimed returns the certificate \
     leaves unresolved"
    (List.exists
       (fun seed ->
          match decide ~timed:false c (returns seed) with
          | Ok d ->
            P.executable_disagreement d
            &&
              (match d.certificate.execution with
              | S.Execution_unresolved _ -> true
              | _ -> false)
          | Error _ -> false)
       (List.init 400 Fun.id))
;;

(* ---- 2. The participation limit reads an ADV nobody checked ---- *)

let test_adv () =
  let c = contract ~limit:1e-5 () in
  let l = returns 3 in
  let decided adv = Result.is_ok (decide ~adv c l) in
  gap
    "F3 selector: the market's dollar ADV may contradict the checked roster's ADV"
    (decided 1e10 && decided 3e10)
;;

(* ---- 3. Abstaining creates the disagreement it is meant to screen ---- *)

let test_abstention () =
  let count abstention =
    let c = contract ~abstention () in
    let any = ref 0
    and robust = ref 0
    and n = ref 0 in
    for seed = 1 to 400 do
      match decide c (returns seed) with
      | Error _ -> ()
      | Ok d ->
        incr n;
        if P.executable_disagreement d && not (P.abstention_disagreement d) then incr any;
        if P.robust_disagreement d then incr robust
    done;
    !any, !robust, !n
  in
  let a, ar, n = count P.Always_trade
  and b, br, _ = count P.Flat_unless_robust in
  Printf.printf
    "     of %d sessions: disagreement %d always trading (%d robust), %d with abstention \
     (%d robust)\n"
    n
    a
    ar
    b
    br;
  judgment
    "F3 selector: flat_unless_robust raises executable disagreement without a single \
     robust one more"
    (b > a && br <= ar)
;;

let () =
  test_full_session ();
  test_adv ();
  test_abstention ();
  if !failures > 0 then exit 1
;;

(* The premium-signed turnover proxy must count one execution once: a repeated, corrected
   or cancelled print must not move the flow silently. Synthetic market only. *)

open Repair_kit
module M = F3_market
module O = F3_observe
module S = F3_select

let ok = Result.get_ok
let adv_sessions = 5
let params = { M.concentrated with sessions = 12 }
let w = M.build params

let contract =
  ok
    (S.contract
       ~name:"synthetic"
       ~rule:S.Opposing_signs
       ~pairs:2
       ~infeasible:S.Substitute
       ~abstention:S.Always_trade
       ~leg_usd:20_000.
       ~max_participation:None
       ~frozen:true)
;;

let config =
  { O.conventions = M.matching_conventions params.truth
  ; flow = O.Turnover_proxy
  ; adv_sessions
  ; quote_max_age = 60
  ; execution_max_age = 120
  ; contract
  }
;;

let session = List.hd (List.rev (M.scheduled w ~adv_sessions))
let archive = M.archive_for w ~session ~adv_sessions
let day = ok (F3_input.decision_at_1525_et ~session ~prior_close:M.(sessions w).(0))
let mark = O.second_mark day

type seen =
  | Scored of string list
  | Held of string
  | Other of string

let look trades =
  match O.observe config M.calendar ~session { archive with trades } with
  | Error e -> Other e
  | Ok ({ scored = Some _; _ } as t) -> Scored (O.to_tsv t)
  | Ok { stage = Held l; _ } -> Held (String.concat "," (List.map O.hold_code l))
  | Ok t -> Other (O.stage_code t.stage)
;;

let clean = look archive.trades

(* The largest print of the session that the proxy reads. *)
let big =
  archive.trades
  |> List.filter (fun (t : _ O.stamped) ->
    t.at > mark - 7_200 && Option.fold ~none:false ~some:(fun r -> r <= mark) t.received)
  |> List.sort (fun (a : _ O.stamped) (b : _ O.stamped) ->
    compare b.value.O.t_shares a.value.O.t_shares)
  |> List.hd
;;

let with_value (t : O.trade O.stamped) f = { t with O.value = f t.value }
let received (t : O.trade O.stamped) r = { t with O.received = r }
let adds name extra want = check name (want (look (archive.trades @ extra)))
let unchanged v = v = clean

let held = function
  | Held "unsupported_trade" -> true
  | v ->
    Printf.printf
      "     got %s\n"
      (match v with
       | Scored _ when v = clean -> "the clean result"
       | Scored _ -> "another flow, scored"
       | Held s -> "held " ^ s
       | Other s -> s);
    false
;;

let () =
  check
    "the clean session is scored"
    (match clean with
     | Scored _ -> true
     | _ -> false);
  let without = List.filter (fun t -> t != big) archive.trades in
  check "the chosen print matters" (not (unchanged (look without)));
  adds "every trade sent twice changes nothing" archive.trades unchanged;
  adds "nor does one print repeated fifty times" (List.init 50 (fun _ -> big)) unchanged;
  check "nor the order of the feed" (unchanged (look (List.rev archive.trades)));
  adds
    "a repeat received a minute later changes nothing"
    [ received big (Some (mark - 1)) ]
    unchanged;
  check
    "a repeat listed before its first report changes nothing"
    (unchanged (look (received big (Some (mark - 1)) :: archive.trades)));
  adds
    "the same identity with another size holds"
    [ with_value big (fun v -> { v with t_shares = v.t_shares +. 100. }) ]
    held;
  adds "the same identity at another second holds" [ { big with at = big.at + 1 } ] held;
  let revise report =
    with_value big (fun v -> { v with t_id = "revision"; t_report = report })
  in
  adds "a cancellation holds" [ revise (O.Cancellation_of big.value.t_id) ] held;
  adds "a correction holds" [ revise (O.Correction_of big.value.t_id) ] held;
  adds
    "a cancellation of a trade never seen holds"
    [ revise (O.Cancellation_of "unknown") ]
    held;
  adds
    "a cancellation with no receipt time holds"
    [ received (revise (O.Cancellation_of big.value.t_id)) None ]
    held;
  adds
    "a cancellation received after 15:45 changes nothing"
    [ received (revise (O.Cancellation_of big.value.t_id)) (Some (mark + 1)) ]
    unchanged;
  adds
    "one received exactly at 15:45 holds"
    [ received (revise (O.Cancellation_of big.value.t_id)) (Some mark) ]
    held;
  adds
    "a trade without an identity holds"
    [ with_value big (fun v -> { v with t_id = " " }) ]
    held;
  adds
    "a negative size, the other way to cancel, holds"
    [ with_value big (fun v -> { v with t_id = "neg"; t_shares = -.v.t_shares }) ]
    held;
  finish ()
;;

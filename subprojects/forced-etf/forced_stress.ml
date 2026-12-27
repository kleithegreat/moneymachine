(* See forced_stress.mli. *)

module M = Forced_measure
module R = Nport_refs
module S = Forced_sim

type loaded =
  { ledger : Nport_ledger.t
  ; rules : Forced_rules.t
  ; funds : R.funds
  ; securities : R.securities
  ; shares_out : R.shares_out
  ; flows : M.flows
  }

let build ~dir spec =
  let files, truth = S.write ~dir spec in
  let l = Filename.concat dir "ledger" in
  List.iter (fun a -> ignore (Nport_ingest.run ~ledger:l a)) files.archives;
  ( { ledger = Nport_ledger.open_dir l
    ; rules = Forced_rules.load files.rules
    ; funds = R.load_funds files.funds_file
    ; securities = R.load_securities files.securities
    ; shares_out = R.load_shares_out files.shares_out
    ; flows = Option.fold ~none:M.no_flows ~some:M.load_flows files.flows
    }
  , truth )
;;

let clock = Nport_io.end_of_day "2026-06-30"

let measure l =
  M.measure
    l.ledger
    ~flows:l.flows
    ~rules:l.rules
    ~actions:R.no_actions
    ~fund_events:R.no_fund_events
    ~at:clock
;;

type side =
  { true_trades : int
  ; found : int
  ; size_ratio : float
  }

type accuracy =
  { sales : side
  ; purchases : side
  ; spurious : int
  }

let accuracy truth (r : M.report) =
  let seen = Hashtbl.create 1024 in
  List.iter
    (fun (d : M.difference) ->
       Hashtbl.replace seen (d.event, d.security) (float d.traded /. 1e6))
    r.differences;
  let real = Hashtbl.create 1024 in
  let side want =
    let l =
      List.filter
        (fun (t : S.truth) -> want t.t_traded && Float.abs t.t_share >= 0.02)
        truth
    in
    let hit =
      List.filter_map
        (fun (t : S.truth) ->
           match Hashtbl.find_opt seen (t.t_event, t.t_security) with
           | Some x when x *. t.t_traded > 0. -> Some (x /. t.t_traded)
           | _ -> None)
        l
    in
    { true_trades = List.length l
    ; found = List.length hit
    ; size_ratio = M.median (Array.of_list hit)
    }
  in
  List.iter
    (fun (t : S.truth) ->
       if Float.abs t.t_share >= 0.01
       then Hashtbl.replace real (t.t_event, t.t_security) t.t_traded)
    truth;
  { sales = side (fun x -> x < 0.)
  ; purchases = side (fun x -> x > 0.)
  ; spurious =
      Hashtbl.fold
        (fun k x n ->
           match Hashtbl.find_opt real k with
           | Some t when t *. x > 0. -> n
           | _ -> n + 1)
        seen
        0
  }
;;

let scenarios =
  let b = S.base in
  [ "cap", "cap stated: the cap identity finds both sides", b
  ; ( "cap_unstated"
    , "same trades, no method in the notice: the median hides purchases"
    , { b with stated = false } )
  ; ( "cap_share_count"
    , "same trades with daily share counts"
    , { b with stated = false; share_counts = true } )
  ; ( "cap_reference_5"
    , "values move 5% between the reference date and the trade"
    , { b with reference_drift = 0.05 } )
  ; "cap_reference_15", "values move 15%", { b with reference_drift = 0.15 }
  ; "tight_cap", "a 3% cap, so many names sit at it", { b with method_ = Cap 0.03 }
  ; "equal", "equal weights: every name trades", { b with method_ = Equal }
  ; ( "buffer"
    , "top 40 with a buffer to 50, weighted by size"
    , { b with method_ = Reconstitution { enter = 40; keep = 50 } } )
  ; ( "no_buffer"
    , "top 40 with no buffer"
    , { b with method_ = Reconstitution { enter = 40; keep = 40 } } )
  ; ( "five_sessions"
    , "traded over five sessions: the reports are the same"
    , { b with sessions = 5 } )
  ; "round_trip", "undone before the report: nothing to see", { b with round_trip = true }
  ; "heavy_flow", "money in or out of 50% a quarter", { b with flow = 0.5 }
  ; ( "ten_names"
    , "funds of 12 names under a 15% cap"
    , { b with names = 12; method_ = Cap 0.15 } )
  ]
;;

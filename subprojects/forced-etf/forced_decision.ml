(* See forced_decision.mli. *)

open Nport_io
module L = Nport_ledger
module M = Forced_measure

type lookahead =
  { decided_at : int
  ; known_from : int
  }

type evidence = M.difference

let admit ~at (d : M.difference) =
  if d.as_of <= at then Ok d else Error { decided_at = at; known_from = d.as_of }
;;

let seen e = e
let assumed_share = 0., 0.20

type candidate =
  { event : string
  ; series : string
  ; security : string
  ; decided_at : int
  ; trade_date : string
  ; sessions : int
  ; held : int
  ; report_date : string
  ; age_days : int
  ; share_low : float
  ; share_high : float
  ; from_history : bool
  ; known_at : int
  }

type skipped =
  { event : string
  ; series : string
  ; why : string
  }

let rec weekday d =
  if (days_between "1970-01-05" d + 70_000) mod 7 >= 5
  then weekday (add_days d (-1))
  else d
;;

let entry_date ~lead trade_date =
  if lead < 1 then refuse "a decision must come before its trade";
  let rec back n d = if n = 0 then d else back (n - 1) (weekday (add_days d (-1))) in
  back lead trade_date
;;

let decision_clock ~lead trade_date =
  end_of_day (add_days (entry_date ~lead trade_date) (-1))
;;

let quantile sorted p =
  sorted.(min (Array.length sorted - 1) (int_of_float (p *. float (Array.length sorted))))
;;

let schedule rules ~lead ~from ~until =
  if lead < 1 then refuse "a decision must come before its trade";
  Forced_rules.versions rules
  |> List.map (fun (n : Forced_rules.notice) -> n.trade_date)
  |> List.filter (fun d -> d >= from && d <= until)
  |> List.sort_uniq compare
  |> List.filter_map (fun trade_date ->
    let at = decision_clock ~lead trade_date in
    check_clock at;
    let due =
      Forced_rules.in_force rules ~at
      |> List.filter (fun (n : Forced_rules.notice) -> n.trade_date = trade_date)
    in
    if due = [] then None else Some (trade_date, at, due))
;;

let candidates ?(history = []) ledger ~rules ~actions ~fund_events ~lead ~from ~until =
  let dates = schedule rules ~lead ~from ~until in
  let found = ref []
  and skipped = ref [] in
  List.iter
    (fun (trade_date, at, notices) ->
       let due = Hashtbl.create 16 in
       List.iter (fun (n : Forced_rules.notice) -> Hashtbl.add due n.series n) notices;
       let skip (n : Forced_rules.notice) why =
         skipped := { event = n.event; series = n.series; why } :: !skipped
       in
       let reached = Hashtbl.create 16 in
       if Hashtbl.length due > 0
       then
         ignore
           (L.iter_latest ledger ~at (fun s ~age_days ->
              let f = s.filing in
              List.iter
                (fun (n : Forced_rules.notice) ->
                   Hashtbl.replace reached (n.series, n.event) ();
                   let gone =
                     List.exists
                       (function
                         | Nport_refs.Closure | Absorbed _ -> true
                         | Renamed _ -> false)
                       (Nport_refs.events
                          fund_events
                          ~at
                          ~from:f.report_date
                          ~until:trade_date
                          f.series)
                   in
                   if f.final_filing || gone
                   then skip n "fund_closed"
                   else if s.conflict
                   then skip n "conflicting_versions"
                   else if f.clock_conflict <> ""
                   then skip n "contradictory_clock"
                   else (
                     let past =
                       List.filter_map
                         (fun e ->
                            let d : M.difference = seen e in
                            (* Checked again here: evidence admitted for a later clock is not evidence for this one. *)
                            if d.series = n.series && d.as_of <= at
                            then Some (Float.abs d.share_of_position)
                            else None)
                         history
                       |> Array.of_list
                     in
                     Array.sort compare past;
                     let from_history = Array.length past >= 20 in
                     let share_low, share_high =
                       if from_history
                       then quantile past 0.1, quantile past 0.9
                       else assumed_share
                     in
                     Array.iter
                       (fun (h : L.holding) ->
                          match
                            Nport_refs.carry
                              actions
                              ~at
                              ~from:f.report_date
                              ~until:trade_date
                              h.security
                              h.shares
                          with
                          | Carried { security; shares; _ } ->
                            found
                            := { event = n.event
                               ; series = n.series
                               ; security
                               ; decided_at = at
                               ; trade_date
                               ; sessions = n.sessions
                               ; held = shares
                               ; report_date = f.report_date
                               ; age_days
                               ; share_low
                               ; share_high
                               ; from_history
                               ; known_at = max f.known_at n.known_at
                               }
                               :: !found
                          | Gone | Unclear _ -> ())
                       s.holdings))
                (Hashtbl.find_all due f.series)));
       Hashtbl.iter
         (fun _ (n : Forced_rules.notice) ->
            if not (Hashtbl.mem reached (n.series, n.event))
            then skip n "no_public_report")
         due)
    dates;
  let key (c : candidate) = c.trade_date, c.series, c.security, c.event in
  List.sort (fun a b -> compare (key a) (key b)) !found, List.sort compare !skipped
;;

(* Compare the calendar observed after the period to decisions made on a fixed fund roster. *)
open Nport_io
module R = Nport_refs
module F = Forced_rules
module D = Forced_decision
module Names = Set.Make (String)
module Dates = Map.Make (String)

let report ~funds ~fund_events ~rules ~from ~until ~at ~lead =
  let date s =
    match guarded_date ~name:"calendar" ~line:0 s with
    | Ok d when d = s -> d
    | _ -> refuse "calendar: expected YYYY-MM-DD"
  in
  let from = date from
  and until = date until in
  check_clock at;
  if from > until || at < end_of_day until then refuse "calendar: incomplete period";
  let prior = add_days from (-1) in
  let start = end_of_day prior in
  let roster = Names.of_list (R.fund_series funds ~at:start) in
  if Names.is_empty roster then refuse "calendar: no funds at start";
  let closed ~at ~until series =
    R.events fund_events ~at ~from:prior ~until series
    |> List.exists (function
      | R.Closure | Absorbed _ -> true
      | Renamed _ -> false)
  in
  let inside (n : F.notice) = Names.mem n.series roster in
  let final =
    F.in_force rules ~at
    |> List.filter (fun (n : F.notice) ->
      inside n && n.trade_date >= from && n.trade_date <= until)
  in
  let advance =
    D.schedule rules ~lead ~from ~until
    |> List.filter (fun (_, at, _) -> at >= start)
    |> List.concat_map (fun (until, at, notices) ->
      List.filter
        (fun (n : F.notice) ->
           inside n
           && Option.is_some (R.fund funds ~at n.series)
           && not (closed ~at ~until n.series))
        notices)
  in
  let count ns =
    let series = Names.of_list (List.map (fun (n : F.notice) -> n.series) ns) in
    let dates =
      List.fold_left
        (fun m (n : F.notice) ->
           Dates.update n.trade_date (fun k -> Some (1 + Option.value ~default:0 k)) m)
        Dates.empty
        ns
    in
    `Assoc
      [ "funds", `Int (Names.cardinal series)
      ; "funds_not_represented", `Int (Names.cardinal (Names.diff roster series))
      ; "fund_events", `Int (List.length ns)
      ; "dates", `Int (Dates.cardinal dates)
      ; "max_events_on_one_date", `Int (Dates.fold (fun _ -> max) dates 0)
      ]
  in
  let key (n : F.notice) = n.series, n.event, n.trade_date in
  let index ns = List.to_seq ns |> Seq.map (fun n -> key n, n) |> Hashtbl.of_seq in
  let before = index advance
  and after = index final in
  let absent tbl n = not (Hashtbl.mem tbl (key n)) in
  let weighted (n : F.notice) = Option.is_some n.weights_source in
  let complete (n : F.notice) =
    weighted n
    && n.sessions_stated
    && n.sessions = 1
    && n.method_ <> F.Unstated
    &&
    match n.reference_date with
    | Some d -> end_of_day d <= D.decision_clock ~lead n.trade_date
    | None -> false
  in
  let year d = int_of_string (String.sub d 0 4) in
  let years =
    List.init
      (year until - year from + 1)
      (fun i ->
         let y = year from + i in
         let in_year = List.filter (fun (n : F.notice) -> year n.trade_date = y) in
         let due = in_year advance in
         `Assoc
           [ "year", `Int y
           ; "final_schedule", count (in_year final)
           ; "advance_schedule", count due
           ; "one_session_with_dated_weights", count (List.filter complete due)
           ])
  in
  `Assoc
    [ "from", `String from
    ; "until", `String until
    ; "at", `String (Thirteenf.iso_of_utc at)
    ; "lead_weekdays", `Int lead
    ; "roster", `Int (Names.cardinal roster)
    ; ( "closures_or_mergers"
      , `Int (Names.cardinal (Names.filter (closed ~at ~until) roster)) )
    ; "final_schedule", count final
    ; "advance_schedule", count advance
    ; "final_only", count (List.filter (absent before) final)
    ; "advance_only", count (List.filter (absent after) advance)
    ; ( "reissued_after_decision"
      , count
          (List.filter
             (fun n ->
                match Hashtbl.find_opt after (key n) with
                | Some v -> v.known_at > n.known_at
                | None -> false)
             advance) )
    ; "weights_at_entry", count (List.filter weighted advance)
    ; "weights_at_review", count (List.filter weighted final)
    ; "one_session_with_dated_weights", count (List.filter complete advance)
    ; "years", `List years
    ]
;;

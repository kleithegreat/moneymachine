(* mmforced: scheduled ETF trades from announced rules and the N-PORT ledger. Offline, price-free.
   wiki/research/forced-etf-feasibility.md *)

open Nport_io
module M = Forced_measure
module P = Forced_power
module R = Nport_refs

let usage =
  {|mmforced market DIR [--scenario NAME]      write a synthetic market: archives, side files and a ledger
mmforced stress [--only NAME]              known synthetic trades against what the reports show
mmforced calendar --funds F --rules F --from DATE --until DATE --at TIME
                  [--lead N] [--fund-events F] [--synthetic]
                                           compare advance notices to the final calendar for a fixed roster
mmforced gate --ledger DIR --rules F --securities F --shares-out F --funds F --at TIME --out DIR
              [--actions F] [--fund-events F] [--flows F] [--synthetic]
                                           measure past rebalances and count independent events
mmforced prospects --ledger DIR --rules F --securities F --shares-out F --funds F --out FILE
              --from DATE --until DATE [--lead N] [--actions F] [--fund-events F] [--synthetic]
                                           what each rebalance looked like on its own decision date
mmforced roster --as-of DATE --out DIR [--track-from DATE] [--track-until DATE]
                [--check SERIES1,SERIES2] [--synthetic] ARCHIVE...
                                           metadata-only SEC Form N-CEN ETF roster and exit check
mmforced blind-prospectus --out DIR [--match FUND_OR_TICKER] [--synthetic] FILE...
                                           isolate methodology/lifecycle text from SEC 485BPOS/497K/497 filings
Exit codes: 0 done, 2 refused or bad arguments.|}
;;

let args =
  [ "--scenario"
  ; "--only"
  ; "--ledger"
  ; "--rules"
  ; "--securities"
  ; "--shares-out"
  ; "--funds"
  ; "--at"
  ; "--out"
  ; "--actions"
  ; "--fund-events"
  ; "--flows"
  ; "--from"
  ; "--until"
  ; "--lead"
  ; "--as-of"
  ; "--track-from"
  ; "--track-until"
  ; "--check"
  ; "--match"
  ]
;;

let print j = print_endline (Yojson.Safe.pretty_to_string j)
let num x = if Float.is_finite x then `Float (Float.round (x *. 1e4) /. 1e4) else `Null
let counts l = `Assoc (List.map (fun (k, n) -> k, `Int n) l)

let write path lines =
  if Sys.file_exists path then refuse "%s already exists" path;
  let w = create path in
  List.iter (write_line w) lines;
  ignore (finish w)
;;

let share n = Printf.sprintf "%.6f" (float n /. 1e6)

let difference_line (d : M.difference) =
  String.concat
    "\t"
    [ d.trade_date
    ; d.series
    ; d.event
    ; d.security
    ; (match d.move with
       | Changed -> "changed"
       | Entered -> "entered"
       | Left -> "left")
    ; share d.traded
    ; Printf.sprintf "%.6f" d.share_of_position
    ; Printf.sprintf "%.6f" d.flow
    ; M.flow_code d.flow_from
    ; Thirteenf.iso_of_utc d.both_public
    ; Thirteenf.iso_of_utc d.as_of
    ]
;;

let year_json a (y : P.year) =
  let s = P.scan a y.tally.events in
  let at = function
    | None -> `Null
    | Some (size, eff) ->
      `Assoc [ "size_over_volume_at_least", num size; "n_eff_favourable", num eff ]
  in
  `Assoc
    [ "year", `String y.year
    ; "complete", `Bool y.complete
    ; "scheduled_fund_events", `Int y.scheduled
    ; "unmeasured", `Int y.unmeasured
    ; "spread_trades_hidden", `Int y.hidden
    ; "issuer_dates", `Int (List.length y.tally.events)
    ; "issuer_dates_without_share_count", `Int y.tally.unknown_size
    ; "securities_without_issuer", `Int y.tally.unknown_issuer
    ; "sizes_tried_as_cut_off", `Int s.sizes
    ; "passes_all_captured_at", at s.memo_at
    ; "passes_on_mean_impact_at", at s.mean_at
    ; ( "printed_floors"
      , `List
          (List.map
             (fun (c : P.cut) ->
                `Assoc
                  [ "size_over_volume_at_least", num c.floor
                  ; "events", `Int c.count
                  ; "issuers", `Int c.issuers
                  ; "dates", `Int c.dates
                  ; "n_eff_favourable", num c.eff_favourable
                  ; "n_eff_connected", num c.eff_connected
                  ; "required_all_captured", num c.required_all
                  ; "required_half_captured", num c.required_half
                  ; "passes_all_captured", `Bool c.memo_all
                  ; "passes_half_captured", `Bool c.memo_half
                  ; "passes_on_mean_impact", `Bool c.mean_all
                  ])
             y.cuts) )
    ]
;;

let outcome_json o =
  let of_ name why =
    `Assoc
      [ "outcome", `String name; "because", `List (List.map (fun s -> `String s) why) ]
  in
  match o with
  | P.Impossible_under_favourable_assumptions ->
    of_
      "impossible_under_favourable_assumptions"
      [ "every observed trade size was tried as the cut-off and none passed in both years"
      ; "other ways to choose events were not tried"
      ]
  | Insufficient_evidence l -> of_ "insufficient_evidence" l
  | Passes_this_gate l -> of_ "passes_this_gate_only" l
;;

let stress only =
  Printf.printf
    "%-16s %7s %7s %6s %7s %7s %6s %8s %7s %14s %14s\n"
    "scenario"
    "sales"
    "found"
    "size"
    "buys"
    "found"
    "size"
    "spurious"
    "hidden"
    "fresh values"
    "report values";
  List.iter
    (fun (name, _, spec) ->
       if only = "" || only = name
       then (
         let dir = Filename.temp_file "mmforced" "" in
         Sys.remove dir;
         let rec rm p =
           if Sys.is_directory p
           then (
             Array.iter (fun f -> rm (Filename.concat p f)) (Sys.readdir p);
             Sys.rmdir p)
           else Sys.remove p
         in
         Fun.protect ~finally:(fun () -> if Sys.file_exists dir then rm dir)
         @@ fun () ->
         let l, truth = Forced_stress.build ~dir spec in
         let r = Forced_stress.measure l in
         let a = Forced_stress.accuracy truth r in
         let f = Forced_sim.foresight spec in
         let size (s : Forced_stress.side) =
           if s.found = 0 then "-" else Printf.sprintf "%.2f" s.size_ratio
         in
         let seen (guessed, right, all) =
           if all = 0
           then "-"
           else
             Printf.sprintf
               "%.0f%% of %.0f%%"
               (100. *. float right /. float (max 1 guessed))
               (100. *. float right /. float all)
         in
         let weights =
           match spec.method_ with
           | Reconstitution _ -> false
           | _ -> true
         in
         Printf.printf
           "%-16s %7d %7d %6s %7d %7d %6s %8d %7d %14s %14s\n%!"
           name
           a.sales.true_trades
           a.sales.found
           (size a.sales)
           a.purchases.true_trades
           a.purchases.found
           (size a.purchases)
           a.spurious
           (List.length r.spread_hidden)
           (if weights then seen f.fresh else "n/a")
           (if weights then seen f.stale else "n/a")))
    Forced_stress.scenarios
;;

let run () =
  let tbl = Hashtbl.create 16 in
  let synthetic = ref false in
  let rec parse free = function
    | [] -> List.rev free
    | "--synthetic" :: rest ->
      synthetic := true;
      parse free rest
    | k :: v :: rest when List.mem k args ->
      if Hashtbl.mem tbl k then refuse "%s is given twice" k;
      Hashtbl.replace tbl k v;
      parse free rest
    | k :: _ when String.starts_with ~prefix:"--" k ->
      refuse "bad argument %s\n%s" k usage
    | a :: rest -> parse (a :: free) rest
  in
  let free = parse [] (List.tl (Array.to_list Sys.argv)) in
  let get k = Hashtbl.find_opt tbl k in
  let need k =
    match get k with
    | Some v -> v
    | None -> refuse "%s is needed\n%s" k usage
  in
  let lead () =
    match int_of_string_opt (Option.value ~default:"1" (get "--lead")) with
    | Some n when n >= 1 && n <= 60 -> n
    | _ -> refuse "--lead must be 1 to 60"
  in
  let actions () = Option.fold ~none:R.no_actions ~some:R.load_actions (get "--actions")
  and fund_events () =
    Option.fold ~none:R.no_fund_events ~some:R.load_fund_events (get "--fund-events")
  in
  let context () : Forced_export.context =
    { funds = R.load_funds (need "--funds")
    ; securities = R.load_securities (need "--securities")
    ; shares_out = R.load_shares_out (need "--shares-out")
    ; actions = actions ()
    ; synthetic = !synthetic
    ; lead = lead ()
    }
  in
  match free with
  | [ "calendar" ] ->
    let report =
      Forced_calendar.report
        ~funds:(R.load_funds (need "--funds"))
        ~fund_events:(fund_events ())
        ~rules:(Forced_rules.load (need "--rules"))
        ~from:(need "--from")
        ~until:(need "--until")
        ~at:(known_at ~name:"--at" ~line:0 (need "--at"))
        ~lead:(lead ())
    in
    print (`Assoc [ "synthetic", `Bool !synthetic; "calendar", report ])
  | [ "stress" ] ->
    let only = Option.value ~default:"" (get "--only") in
    if only <> "" && not (List.exists (fun (n, _, _) -> n = only) Forced_stress.scenarios)
    then refuse "no scenario %s" only;
    stress only
  | [ "market"; dir ] ->
    let name = Option.value ~default:"cap" (get "--scenario") in
    (match List.find_opt (fun (n, _, _) -> n = name) Forced_stress.scenarios with
     | None -> refuse "no scenario %s" name
     | Some (_, what, spec) ->
       if Sys.file_exists dir then refuse "%s already exists" dir;
       let _, truth = Forced_stress.build ~dir spec in
       print
         (`Assoc
             [ "scenario", `String name
             ; "shows", `String what
             ; "true_trades", `Int (List.length truth)
             ; "synthetic", `Bool true
             ]))
  | [ "gate" ] ->
    let out = need "--out" in
    if Sys.file_exists out then refuse "%s already exists" out;
    let c = context () in
    let at = known_at ~name:"--at" ~line:0 (need "--at") in
    let rules = Forced_rules.load (need "--rules") in
    let r =
      M.measure
        (Nport_ledger.open_dir (need "--ledger"))
        ~flows:(Option.fold ~none:M.no_flows ~some:M.load_flows (get "--flows"))
        ~rules
        ~actions:c.actions
        ~fund_events:(fund_events ())
        ~at
    in
    let a = P.wave24 in
    let years =
      P.by_year
        a
        ~securities:c.securities
        ~shares_out:c.shares_out
        ~actions:c.actions
        ~rules
        ~at
        r
    in
    Sys.mkdir out 0o755;
    let p = Filename.concat out in
    write
      (p "differences.tsv")
      ("trade_date\tseries\tevent\tsecurity\tmove\tshares_traded\tshare_of_position\tflow\tflow_from\tboth_public\tas_of"
       :: List.map difference_line r.differences);
    write
      (p "unmeasured.tsv")
      ("series\tevent\treason"
       :: List.map (fun (s, e, w) -> String.concat "\t" [ s; e; w ]) r.unmeasured);
    write
      (p "events-measured.tsv")
      (Forced_export.header :: Forced_export.measured c a ~at r);
    let j =
      `Assoc
        [ "at", `String (Thirteenf.iso_of_utc at)
        ; "synthetic", `Bool !synthetic
        ; ( "thresholds"
          , `String "provisional: Wave 24 planning assumptions, none registered" )
        ; "result", outcome_json (P.judge a years)
        ; "pairs_of_reports", `Int r.pairs
        ; "scheduled_fund_events", `Int r.scheduled
        ; "measured_fund_events", `Int r.measured
        ; "left_out", counts r.out
        ; "announced_changes", `Int (List.length (Forced_rules.changes rules ~at))
        ; "years", `List (List.map (year_json a) years)
        ]
    in
    write (p "gate.json") [ Yojson.Safe.pretty_to_string j ];
    print j
  | [ "prospects" ] ->
    let out = need "--out" in
    if Sys.file_exists out then refuse "%s already exists" out;
    let c = context () in
    let l, skipped =
      Forced_decision.candidates
        (Nport_ledger.open_dir (need "--ledger"))
        ~rules:(Forced_rules.load (need "--rules"))
        ~actions:c.actions
        ~fund_events:(fund_events ())
        ~lead:(lead ())
        ~from:(need "--from")
        ~until:(need "--until")
    in
    let lines = Forced_export.prospects c P.wave24 l in
    write out (Forced_export.header :: lines);
    let why = Hashtbl.create 8 in
    List.iter
      (fun (s : Forced_decision.skipped) ->
         Hashtbl.replace
           why
           s.why
           (1 + Option.value ~default:0 (Hashtbl.find_opt why s.why)))
      skipped;
    print
      (`Assoc
          [ "issuer_dates", `Int (List.length lines)
          ; "fund_positions", `Int (List.length l)
          ; ( "oldest_report_days"
            , `Int
                (List.fold_left
                   (fun m (x : Forced_decision.candidate) -> max m x.age_days)
                   0
                   l) )
          ; "skipped", counts (List.sort compare (List.of_seq (Hashtbl.to_seq why)))
          ])
  | "roster" :: archives ->
    let out = need "--out" in
    let check_series =
      match get "--check" with
      | None | Some "" -> []
      | Some s ->
        List.filter (fun x -> x <> "") (List.map String.trim (String.split_on_char ',' s))
    in
    let r =
      Ncen_roster.run
        { as_of = Option.value ~default:"2023-12-31" (get "--as-of")
        ; track_from = Option.value ~default:"2024-01-01" (get "--track-from")
        ; track_until = Option.value ~default:"2025-12-31" (get "--track-until")
        ; check_series
        ; synthetic = !synthetic
        }
        archives
    in
    print (Ncen_roster.write_report ~out r)
  | "blind-prospectus" :: files ->
    let out = need "--out" in
    print
      (Prospectus_blind.run_files
         ~out
         ?match_target:(get "--match")
         ~synthetic:!synthetic
         files)
  | _ -> refuse "%s" usage
;;

let () =
  match run () with
  | () -> ()
  | exception (Refused m | Sys_error m) ->
    prerr_endline ("refused: " ^ m);
    exit 2
;;

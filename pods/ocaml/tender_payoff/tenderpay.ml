(* tenderpay: the economics of NAV-linked tender offers, from assumptions alone. No network.

   tenderpay report                 memo check, adverse scenarios and simple rules
   tenderpay limits ENTRY.tsv       highest price each offer supports, on what stood at entry
   tenderpay check EVENTS.tsv       contradictions in mmtender's events, and limits in hindsight
   tenderpay events                 invented offers in the shared feasibility format

   Everything prints to standard output. Exit 1 when a check finds a contradiction, 2 on bad use. *)

open Payoff

let percent = function
  | Some a -> Printf.sprintf "%.0f%%" (100. *. a)
  | None -> "none"
;;

(* No minus sign on a zero. *)
let whole x = Printf.sprintf "%.0f" (if abs_float x < 0.5 then 0. else x)

let report () =
  Printf.printf
    "# Tender payoff\n\n\
     Every number follows from assumptions. None is an observation of a market.\n\n\
     ## The memo's example\n\n\
     | Quantity | Memo | Recomputed | Agrees |\n\
     |---|---:|---:|---|\n";
  List.iter
    (fun c ->
       Printf.printf
         "| %s | %s | %.1f | %s |\n"
         c.what
         (Tender_audit.decimal c.memo)
         c.here
         (if c.agrees then "yes" else "NO"))
    (memo_claims ());
  Printf.printf
    "\n\
     ## Scenarios\n\n\
     | Scenario | Premium shown | Accepted | Before cost | Cost | Net | Break-even \
     acceptance |\n\
     |---|---:|---:|---:|---:|---:|---:|\n";
  List.iter
    (fun s ->
       Printf.printf
         "| %s | %.0f | %.0f%% | %.0f | %.0f | %.0f | %s |\n"
         s.name
         (bp ((s.terms.price /. s.path.entry) -. 1.))
         (100. *. s.path.acceptance)
         (bp (gross s.terms s.path))
         (bp (cost s.path s.costs))
         (bp (net s.terms s.path s.costs))
         (if s.path.acceptance = 0.
          then "none"
          else percent (acceptance_for s.terms s.path s.costs ~target:0.)))
    scenarios;
  print_newline ();
  List.iter (fun s -> Printf.printf "- **%s:** %s.\n" s.name s.why) scenarios;
  let line name (a, b) (c, d) =
    let endings =
      [ { weight = 0.5; accepted = a; later = b }
      ; { weight = 0.5; accepted = c; later = d }
      ]
    in
    Printf.printf
      "| %s | %+.1f | %+.1f |\n"
      name
      (bp (mean_net memo_terms memo_path memo_costs endings))
      (bp (net_of_means memo_terms memo_path memo_costs endings))
  in
  Printf.printf
    "\n\
     ## Acceptance and the later discount stay paired\n\n\
     Bought at 92%% of NAV, tendered at 98%%, the memo's costs. Two endings, equally \
     likely. The average of whole endings is the answer.\n\n\
     | Endings | Average of endings, bp | From separate averages, bp |\n\
     |---|---:|---:|\n";
  line "25% taken with a 4% discount, or 75% with 16%" (0.25, 0.96) (0.75, 0.84);
  line "25% taken with a 16% discount, or 75% with 4%" (0.25, 0.84) (0.75, 0.96);
  Printf.printf
    "\n\
     ## Holders with priority\n\n\
     A 25%% offer that every holder tenders to.\n\n\
     | Bought first, share of all stock | Taken from an ordinary holder |\n\
     |---:|---:|\n";
  List.iter
    (fun senior ->
       Printf.printf
         "| %.0f%% | %.1f%% |\n"
         (100. *. senior)
         (100. *. ordinary_acceptance memo_terms ~participation:1. ~senior))
    [ 0.; 0.02; 0.05; 0.1 ];
  Printf.printf "\n## Rules\n";
  List.iter
    (fun (name, world) ->
       let offers = Tender_rules.simulate world ~seed:20261226 ~funds:400 ~rounds:6 in
       Printf.printf
         "\n\
          %s\n\n\
          | Rule | Entered | Net per entry | Net per offer | Over baseline | Offers to \
          confirm |\n\
          |---|---:|---:|---:|---:|---:|\n"
         name;
       List.iter
         (fun (s : Tender_rules.score) ->
            Printf.printf
              "| %s | %.0f%% | %s | %s | %s | %s |\n"
              (Tender_rules.rule_name s.rule)
              (100. *. s.entered)
              (whole s.per_entry)
              (whole s.per_offer)
              (whole s.gain)
              (match Tender_rules.offers_needed s with
               | Some n -> Printf.sprintf "%.0f" n
               | None -> "never"))
         (Tender_rules.compare_rules
            offers
            [ Always
            ; Floor
            ; Last_rate
            ; Last_participation
            ; Partial 0.25
            ; Partial 0.5
            ; Partial 0.75
            ; Perfect
            ; Knows_residual
            ]))
    Tender_rules.worlds;
  Printf.printf
    "\n\
     ## Most that a perfect forecast of participation adds to the baseline, bp per offer\n\n\
     Rows: how much a fund's participation moves between its offers. Columns: average \
     entry price over NAV. In brackets, the independent offers needed to confirm it.\n";
  let grid title world =
    Printf.printf
      "\n%s\n\n| Movement | 0.90 | 0.92 | 0.94 | 0.96 |\n|---|---:|---:|---:|---:|\n"
      title;
    List.iter
      (fun noise ->
         Printf.printf "| %.1f |" noise;
         List.iter
           (fun entry ->
              let offers =
                Tender_rules.simulate
                  ~noise
                  ~entry
                  world
                  ~seed:20261226
                  ~funds:400
                  ~rounds:6
              in
              match Tender_rules.compare_rules offers [ Perfect ] with
              | [ s ] ->
                Printf.printf
                  " %s (%s) |"
                  (whole s.gain)
                  (match Tender_rules.offers_needed s with
                   | Some n -> Printf.sprintf "%.0f" n
                   | None -> "never")
              | _ -> assert false)
           [ 0.90; 0.92; 0.94; 0.96 ];
         print_newline ())
      [ 0.4; 0.8; 1.2; 1.6 ]
  in
  grid "Later discount independent of participation" Sizes_vary;
  grid "Later discount wider when more is tendered" Linked
;;

let check path =
  let events = Tender_audit.read path in
  let bad = ref 0
  and totals = Hashtbl.create 8 in
  Printf.printf "event_id\tproblem\n";
  List.iter
    (fun (e : Tender_audit.event) ->
       match Tender_audit.problems e with
       | [] -> ()
       | l ->
         incr bad;
         List.iter
           (fun p ->
              Hashtbl.replace
                totals
                p
                (1 + Option.value ~default:0 (Hashtbl.find_opt totals p));
              Printf.printf "%s\t%s\n" e.id p)
           l)
    events;
  Printf.printf "\nevent_id\thindsight_limit_at_reported_rate\n";
  List.iter
    (fun (e : Tender_audit.event) ->
       match e.group, Tender_audit.hindsight_limit e with
       | "listed_closed_end_fund", Some l -> Printf.printf "%s\t%.4f\n" e.id l
       | _ -> ())
    events;
  Printf.eprintf "%d events, %d with a contradiction\n" (List.length events) !bad;
  Hashtbl.iter (fun p n -> Printf.eprintf "  %d %s\n" n p) totals;
  if !bad > 0 then exit 1
;;

let limits path =
  Printf.printf
    "event_id\tentry_date\thighest_entry_if_completed_and_equal_priority\tpriority\n";
  List.iter
    (fun (e : Tender_audit.entry) ->
       if e.listed
       then
         Printf.printf
           "%s\t%s\t%s\t%s\n"
           e.event
           e.date
           (match Tender_audit.floor_limit e with
            | Some l -> Printf.sprintf "%.4f" l
            | None -> if e.gone then "cancelled" else "?")
           e.priority)
    (Tender_audit.read_entries path)
;;

(* One invented offer a line. The ceiling is the contractual premium, tender price over entry, for
   entries between 91% and 95% of NAV. The fill runs from zero, since any offer can be cancelled, to
   a participation of 40%. *)
let events () =
  print_endline
    "event_id\thypothesis\tissuer_key\tfamily_key\tsector\tbatch_key\tknown_at\tentry_date\tevent_date\thold_sessions\tsize_over_volume_low\tsize_over_volume_high\tceiling_bp_low\tceiling_bp_high\tfill_low\tfill_high\tcost_bp_low\tcost_bp_high\texecutable\tsynthetic";
  let rng = Random.State.make [| 24 |] in
  let pick n = Random.State.int rng n in
  let sectors = [| "muni"; "credit"; "equity"; "emerging"; "loans" |] in
  for i = 1 to 240 do
    let fund = pick 90 in
    let family = fund mod 25 in
    let year = 2016 + pick 10
    and month = 1 + pick 10 in
    (* Launched on a month's first Monday after the close, bought the next day, and ended on the
       first Wednesday of the next month. *)
    let first year month weekday =
      let day d = Printf.sprintf "%d-%02d-%02d" year month d in
      let rec go d =
        if (Tender_audit.serial (day d) + 4) mod 7 = weekday then d else go (d + 1)
      in
      go 1, day
    in
    let monday, this_month = first year month 1 in
    let wednesday, next_month = first year (month + 1) 3 in
    let launched = this_month monday
    and entry = this_month (monday + 1)
    and expiry = next_month wednesday in
    let settled = 5 in
    let size = [| 0.05; 0.1; 0.2; 0.25; 0.3 |].(pick 5) in
    let price = [| 0.95; 0.98; 0.99 |].(pick 3) in
    let at entry = (price /. entry) -. 1. in
    let cost spread =
      bp (cost { memo_path with days = 38. } { memo_costs with spread })
    in
    Printf.printf
      "t%04d\t24C\tfund%02d\tsponsor%02d\t%s\tsponsor%02d-%s\t%sT21:35:00Z\t%s\t%s\t%d\t?\t?\t%.0f\t%.0f\t0\t%s\t%.0f\t%.0f\tyes\tyes\n"
      i
      fund
      family
      sectors.(family mod 5)
      family
      (String.sub launched 0 7)
      launched
      entry
      expiry
      (1 + Tender_audit.business_days entry expiry + settled)
      (max 0. (bp (at 0.95)))
      (bp (at 0.91))
      (Tender_audit.decimal (acceptance { price; size } ~participation:0.4))
      (cost 36.)
      (cost 76.)
  done
;;

let () =
  match Array.to_list Sys.argv with
  | [ _; "report" ] -> report ()
  | [ _; "check"; path ] ->
    (try check path with
     | Tender_audit.Refused m | Sys_error m ->
       prerr_endline ("tenderpay: " ^ m);
       exit 2)
  | [ _; "limits"; path ] ->
    (try limits path with
     | Tender_audit.Refused m | Sys_error m ->
       prerr_endline ("tenderpay: " ^ m);
       exit 2)
  | [ _; "events" ] -> events ()
  | _ ->
    prerr_endline "tenderpay report | limits ENTRY.tsv | check EVENTS.tsv | events";
    exit 2
;;

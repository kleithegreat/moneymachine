(* mm13fpower: what a 13F window's effective sample size depends on (wiki/research/thirteenf-effective-sample.md).
   Prints Markdown. No network, no price, no outcome of a real filing.

   mm13fpower layout --frozen F.json
     Bunching and planned counts of the decisions that mm13fharness froze. Reads days, sides and families only.
   mm13fpower simulate --bunching even|synthetic_market|deadline [--events N] [--reps N] [--seed N]
     Every count and test under planted dependence.
   mm13fpower paired [--events N] [--reps N] [--seed N]
     One market seen as accuracy differences and as trades.

   Exit 0 when printed, 2 when refused. *)

module P = Thirteenf_power
module W = Thirteenf_power_worlds

let usage =
  "mm13fpower layout --frozen F.json | simulate --bunching B | paired  [options]"
;;

let fail m =
  prerr_endline ("mm13fpower: " ^ m);
  exit 2
;;

let table header rows =
  let line cells = "| " ^ String.concat " | " cells ^ " |\n" in
  line header
  ^ "|---|"
  ^ String.concat "" (List.map (fun _ -> "---:|") (List.tl header))
  ^ "\n"
  ^ String.concat "" (List.map line rows)
  ^ "\n"
;;

let whole = Printf.sprintf "%.0f"
let percent v = Printf.sprintf "%.1f%%" (100. *. v)

(* --- A frozen file --------------------------------------------------------------------------------------- *)

let layout path =
  let module U = Yojson.Safe.Util in
  let j =
    try Yojson.Safe.from_file path with
    | Sys_error m | Yojson.Json_error m -> fail m
  in
  let window w =
    let decisions = Array.of_list (U.to_list (U.member "decisions" w)) in
    let n = Array.length decisions in
    let text k = Array.map (fun d -> U.to_string (U.member k d)) decisions in
    let label = U.to_string (U.member "label" w) in
    Printf.printf "## %s: %d decisions\n\n" label n;
    if n > 1
    then (
      let days = text "filing_day" in
      let monday d =
        match Thirteenf.utc_of_eastern d 12 0 0 with
        | Ok t -> string_of_int (((t / 86400) - 4) / 7)
        | Error m -> fail m
      in
      let side =
        Array.map
          (function
            | "up" -> 1.
            | "down" -> -1.
            | s -> fail ("unknown side " ^ s))
          (text "side")
      in
      let families =
        Array.map
          (fun d ->
             List.sort_uniq
               compare
               (List.map U.to_string (U.to_list (U.member "families" d))))
          decisions
      in
      let day = P.partition "day" days
      and week = P.partition "week" (Array.map monday days)
      and family = P.membership "family" families in
      (* On the known-at clock, decisions of one second come from one filing. By filing day they all share one. *)
      let one_filing =
        if Array.for_all (( = ) "acceptance_time") (text "timing")
        then
          Some
            (P.partition
               "batch"
               (Array.map
                  (fun d -> string_of_int (U.to_int (U.member "decided_at" d)))
                  decisions))
        else None
      in
      let bunch name s =
        let c = P.concentration s in
        [ name
        ; string_of_int c.clusters
        ; percent c.largest_share
        ; Printf.sprintf "%.1f" c.effective_clusters
        ; Printf.sprintf "%.1f" (P.mean_others s)
        ; Printf.sprintf "%.1f" (P.mean_others (P.signed s side))
        ]
      in
      print_string
        (table
           [ "Shared"
           ; "Groups"
           ; "Largest"
           ; "Equal groups"
           ; "Others, k"
           ; "k signed by side"
           ]
           ([ bunch "filing day" day; bunch "week" week ]
            @ Option.fold ~none:[] ~some:(fun b -> [ bunch "one filing" b ]) one_filing
            @ [ [ "voting family"
                ; string_of_int family.keys
                ; "-"
                ; "-"
                ; Printf.sprintf "%.1f" (P.mean_others family)
                ; Printf.sprintf "%.1f" (P.mean_others (P.signed family side))
                ]
              ]));
      let known = [ 0.01, day; 0.003, week ] in
      let batch = Option.fold ~none:[] ~some:(fun b -> [ 0.05, b ]) one_filing in
      let sector rho = [ rho, day ] in
      let row name w =
        [ name
        ; whole (P.planned w n)
        ; whole (P.ceiling w n)
        ; whole (P.planned (List.map (fun (r, s) -> r, P.signed s side) w) n)
        ]
      in
      print_string
        (table
           [ "Run 3's weights"; "Count"; "Limit as events grow"; "Count, k signed" ]
           ([ row "day and week" known ]
            @ (if batch = []
               then []
               else [ row "day, week and one filing" (known @ batch) ])
            @ [ row "and sectors, 11 equal ones" (known @ batch @ sector (0.04 /. 11.))
              ; row "and sectors, one a day" (known @ batch @ sector 0.04)
              ]));
      print_string
        (table
           [ "Day correlation"; "Count"; "Count, k signed" ]
           (List.map
              (fun rho ->
                 [ Printf.sprintf "%.3f" rho
                 ; whole (P.planned [ rho, day ] n)
                 ; whole (P.planned [ rho, P.signed day side ] n)
                 ])
              [ 0.; 0.002; 0.005; 0.01; 0.02; 0.05 ])))
  in
  print_string "# Dependence layout of frozen 13F decisions\n\n";
  print_string
    "Every decision is counted, decided or not. No outcome was read and no convention is \
     chosen.\n\n";
  match U.to_list (U.member "windows" j) with
  | l -> List.iter window l
  | exception U.Type_error (m, _) -> fail ("not a frozen file: " ^ m)
;;

(* --- Simulations ------------------------------------------------------------------------------------------ *)

(* Each job has its own generator, so the split over domains changes no number. *)
let parallel f jobs =
  let jobs = Array.of_list jobs in
  let out = Array.make (Array.length jobs) None in
  let next = Atomic.make 0 in
  let rec work () =
    let i = Atomic.fetch_and_add next 1 in
    if i < Array.length jobs
    then (
      out.(i) <- Some (f jobs.(i));
      work ())
  in
  let extra = min 3 (Domain.recommended_domain_count () - 1) in
  let others = List.init extra (fun _ -> Domain.spawn work) in
  work ();
  List.iter Domain.join others;
  Array.to_list (Array.map Option.get out)
;;

let simulate bunching ~events ~reps ~seed =
  let l = W.layout (Random.State.make [| seed |]) bunching ~events ~buys:0.5 in
  let rows = parallel (W.run ~seed ~reps l) W.scenarios in
  Printf.printf
    "# %s: %d events, %d windows per row, seed %d\n\n"
    (W.bunching_name bunching)
    events
    reps
    seed;
  let c = P.concentration (List.assoc "day" l.sources) in
  Printf.printf
    "Busiest day %s, %.1f equal days, %.1f equal weeks.\n\n"
    (percent c.largest_share)
    c.effective_clusters
    (P.concentration (List.assoc "week" l.sources)).effective_clusters;
  let head names = "Planted" :: "True" :: names in
  let each cell pick =
    List.map
      (fun (r : W.row) -> r.scenario :: whole r.true_n_eff :: List.map cell (pick r))
      rows
  in
  print_string "## Median count, 10th to 90th percentile\n\n";
  print_string
    (table
       (head W.count_names)
       (each
          (fun (_, (s : W.spread)) ->
             if s.low = s.high
             then whole s.middle
             else Printf.sprintf "%.0f (%.0f-%.0f)" s.middle s.low s.high)
          (fun r -> r.counts)));
  print_string "## Share of windows at or above 450\n\n";
  print_string
    (table
       (head W.count_names)
       (each (fun (_, (s : W.spread)) -> percent s.at_floor) (fun r -> r.counts)));
  print_string "## False positives at one-sided 2.5%\n\n";
  print_string
    (table
       (head W.test_names)
       (each (fun (_, v) -> percent v) (fun r -> r.false_positives)));
  print_string "## Power at 0.153 standard deviations\n\n";
  print_string
    (table (head W.test_names) (each (fun (_, v) -> percent v) (fun r -> r.power)))
;;

let paired ~events ~reps ~seed =
  let jobs =
    List.concat_map
      (fun day_rho -> List.map (fun buys -> day_rho, buys) [ 0.5; 0.75; 1. ])
      [ 0.01; 0.05 ]
  in
  let rows =
    parallel
      (fun (day_rho, buys) ->
         W.paired ~seed ~reps W.Synthetic_market ~events ~buys ~day_rho ~disagree:0.2)
      jobs
  in
  Printf.printf
    "# One market, two samples: %d events, %d windows per row, seed %d\n\n"
    events
    reps
    seed;
  print_string
    (table
       [ "Day correlation of prices"
       ; "Buys"
       ; "Trades, true"
       ; "Accuracy differences, true"
       ; "Measured on differences"
       ; "Run 3 day and week"
       ; "Three points by luck"
       ]
       (List.map
          (fun (p : W.paired) ->
             [ Printf.sprintf "%.2f" p.day_rho
             ; percent p.buys
             ; whole p.trades
             ; whole p.differences
             ; Printf.sprintf "%.0f-%.0f" p.measured_low p.measured_high
             ; whole p.formula
             ; percent p.three_points_by_luck
             ])
          rows))
;;

let () =
  let command = ref ""
  and frozen = ref ""
  and bunching = ref W.Synthetic_market
  and events = ref 1700
  and reps = ref 1000
  and seed = ref 26 in
  Arg.parse
    [ "--frozen", Arg.Set_string frozen, "written by mm13fharness freeze"
    ; ( "--bunching"
      , Arg.Symbol
          ( List.map W.bunching_name [ W.Even; W.Synthetic_market; W.Deadline ]
          , fun s ->
              bunching
              := List.find
                   (fun b -> W.bunching_name b = s)
                   [ W.Even; W.Synthetic_market; W.Deadline ] )
      , " how decisions bunch by day" )
    ; "--events", Arg.Set_int events, "events in a window (1700)"
    ; "--reps", Arg.Set_int reps, "windows per row (1000)"
    ; "--seed", Arg.Set_int seed, "seed (26)"
    ]
    (fun a -> if !command = "" then command := a else raise (Arg.Bad ("unexpected " ^ a)))
    usage;
  if !events < 100 || !reps < 10 then fail "at least 100 events and 10 windows";
  let events = !events
  and reps = !reps
  and seed = !seed in
  match !command with
  | "layout" -> if !frozen = "" then fail usage else layout !frozen
  | "simulate" -> simulate !bunching ~events ~reps ~seed
  | "paired" -> paired ~events ~reps ~seed
  | _ -> fail usage
;;

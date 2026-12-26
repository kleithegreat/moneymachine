(* Independent arithmetic, planted cases and refusals for 27H. *)

open Feasibility_check

let near ?(tol = 1e-9) a b = Float.abs (a -. b) <= tol *. Float.max 1. (Float.abs b)
let day s = Option.get (Fz_event.day_of_string s)
let point x : Fz_event.range = { low = Some x; high = Some x }

let refused f =
  match f () with
  | _ -> false
  | exception Fz_event.Refused _ -> true
;;

let file rows = String.concat "\n" (Fz_event.header :: rows) ^ "\n"
let parse rows = Fz_event.parse ~file:"t" (file rows)
let sample = List.hd (Fz_fixture.get "24H-ten-dates")

(* Replaces one named column of a written row. *)
let with_cell column value =
  let columns = String.split_on_char '\t' Fz_event.header in
  String.concat
    "\t"
    (List.map2
       (fun c v -> if String.equal c column then value else v)
       columns
       (String.split_on_char '\t' (Fz_event.to_line sample)))
;;

let format () =
  List.iter
    (fun (name, events) ->
       let lines = List.map Fz_event.to_line events in
       check
         (name ^ " survives a round trip")
         (List.map Fz_event.to_line (parse lines) = lines))
    Fz_fixture.all;
  check "a leap day is a date" (Fz_event.day_of_string "2024-02-29" <> None);
  check "February 30 is not" (Fz_event.day_of_string "2024-02-30" = None);
  check
    "dates invert over two centuries"
    (List.for_all
       (fun i -> Fz_event.day_of_string (Fz_event.string_of_day (i * 7)) = Some (i * 7))
       (List.init 10_000 Fun.id));
  List.iter
    (fun (column, value) ->
       check
         (Printf.sprintf "%s=%S is refused" column value)
         (refused (fun () -> parse [ with_cell column value ])))
    [ "event_id", "?"
    ; "event_id", ""
    ; "hypothesis", "24A"
    ; "issuer_key", " x"
    ; "sector", ""
    ; "known_at", "2023-03-03T21:05:00"
    ; "known_at", "2023-02-29"
    ; "known_at", "2026-11-01"
    ; "known_at", "2026-11-01T00:00:00Z"
    ; "known_at", "2027-01-30"
    ; "entry_date", "2026-12-26"
    ; "event_date", "2026-11-15"
    ; "event_date", ""
    ; "hold_sessions", "0"
    ; "hold_sessions", "1.5"
    ; "hold_sessions", "-1"
    ; "size_over_volume_low", "9"
    ; "size_over_volume_high", "-1"
    ; "size_over_volume_high", "nan"
    ; "size_over_volume_high", "0x1p3"
    ; "ceiling_bp_high", "1e"
    ; "ceiling_bp_high", "e3"
    ; "ceiling_bp_high", "1e+"
    ; "ceiling_bp_high", "1e3.0"
    ; "ceiling_bp_high", "1e3e3"
    ; "ceiling_bp_high", "-1e3"
    ; "ceiling_bp_high", "+1"
    ; "ceiling_bp_high", "1_000"
    ; "ceiling_bp_high", "inf"
    ; "ceiling_bp_high", "1e999"
    ; "size_over_volume_low", "1e-999"
    ; "size_over_volume_low", "."
    ; "size_over_volume_low", "1.2.3"
    ; "fill_high", "1.5"
    ; "cost_bp_low", "36"
    ; "executable", "maybe"
    ; "synthetic", "?"
    ];
  check
    "the day before the window is allowed"
    (parse [ with_cell "event_date" "2026-10-31" ] <> []);
  check
    "the day after the window is allowed"
    (parse [ with_cell "event_date" "2027-01-31" ] <> []);
  let row = Fz_event.to_line sample in
  check "a repeated id is refused" (refused (fun () -> parse [ row; row ]));
  check
    "a repeated id is refused across files"
    (refused (fun () -> Fz_event.combine [ [ sample ]; [ sample ] ]));
  check
    "real and synthetic rows do not mix"
    (refused (fun () ->
       Fz_event.combine [ [ sample ]; [ { sample with id = "x"; synthetic = false } ] ]));
  check "a blank line inside is refused" (refused (fun () -> parse [ row; ""; row ]));
  check "a short row is refused" (refused (fun () -> parse [ "a\tb" ]));
  check
    "another header is refused"
    (refused (fun () -> Fz_event.parse ~file:"t" ("event_id\n" ^ row)))
;;

(* What the writers print must come back as it was meant. *)
let numbers () =
  let low text =
    (* The upper end is unknown, so that any lower end is in order. *)
    let row = Fz_event.to_line { sample with size = { low = Some 0.5; high = None } } in
    let cells = String.split_on_char '\t' row in
    let row =
      String.concat "\t" (List.mapi (fun i c -> if i = 10 then text else c) cells)
    in
    match parse [ row ] with
    | [ e ] -> Option.get e.size.low
    | _ -> assert false
  in
  List.iter
    (fun (text, x) -> check (Printf.sprintf "%s is read" text) (Float.equal (low text) x))
    [ "3.07692e-06", 0.00000307692
    ; "1e-07", 0.0000001
    ; "4.1E-3" |> String.lowercase_ascii, 0.0041
    ; "0", 0.
    ; "0.000", 0.
    ; "0e-7", 0.
    ; "0.000288963", 0.000288963
    ];
  let sizes = [ 3.07692e-06; 1e-300; 5e-324; 0.1; 1. /. 3.; 0.000288963; 0.; 1. ] in
  List.iter
    (fun x ->
       let e = { sample with size = { low = Some x; high = Some 1. } } in
       let line = Fz_event.to_line e in
       check
         (Printf.sprintf "%g survives writing" x)
         (match parse [ line ] with
          | [ e' ] -> e' = e
          | _ -> false);
       check
         (Printf.sprintf "%g is written without an exponent" x)
         (String.for_all
            (fun c -> (c >= '0' && c <= '9') || c = '.')
            (Fz_event.show_decimal x)))
    sizes;
  (* [%.6g], as the 24H and the first 24D writer print. *)
  List.iter
    (fun x ->
       check (Printf.sprintf "%%.6g of %g is read" x) (low (Printf.sprintf "%.6g" x) > 0.))
    [ 3.07692e-06; 1e-5; 0.00012345678; 0.99 ];
  (* What mmplans wrote for invented payments with yields down to nearly nothing. *)
  let name = "mmplans_small_sizes.tsv" in
  let rows =
    Fz_event.parse ~file:name (In_channel.with_open_bin name In_channel.input_all)
  in
  check "every row of the small plan file is read" (List.length rows = 8);
  check
    "with its smallest size"
    (List.exists (fun (e : Fz_event.t) -> e.size.low = Some 0.0000000000307692) rows)
;;

let clock h m : Fz_event.clock = { earliest = (h * 60) + m; latest = (h * 60) + m }
let any_time = (Fz_profile.get H24C).clock

let timing () =
  let utc date h m = Fz_event.Instant ((day date * 86400) + (h * 3600) + (m * 60)) in
  let known ?(clock = any_time) entry k =
    Fz_event.known_in_time clock { sample with known = k; entry = day entry }
  in
  let june = "2024-06-03" in
  check "a bare date is usable the next day" (known june (Date (day "2024-06-02")) = Yes);
  check "nobody knows the hour of a bare date" (known june (Date (day june)) = Unknown);
  check "a later date is late" (known june (Date (day "2024-06-04")) = No);
  check "no time is unknown" (known june Unknown_time = Unknown);
  (* A session that opens at 13:30 UTC in summer and closes at 20:00. *)
  check "before the open is in time" (known june (utc june 13 29) = Yes);
  check "at the open it depends on the entry" (known june (utc june 13 30) = Unknown);
  check "just before the close too" (known june (utc june 19 59) = Unknown);
  check "at the close it is late" (known june (utc june 20 0) = No);
  let at_1540 = known ~clock:(clock 15 40) in
  List.iter
    (fun (date, hour, what) ->
       check (what ^ ": 15:39 is in time") (at_1540 date (utc date hour 39) = Yes);
       check (what ^ ": 15:40 is not") (at_1540 date (utc date hour 40) = No))
    [ "2025-07-29", 19, "summer"
    ; "2025-01-29", 20, "winter"
    ; "2025-03-07", 20, "Friday before daylight time"
    ; "2025-03-10", 19, "Monday after it starts"
    ; "2024-10-31", 19, "last Thursday of daylight time"
    ; "2024-11-04", 20, "Monday after it ends"
    ; "2020-03-09", 19, "the earliest start, March 8"
    ; "2021-03-12", 20, "the latest start, March 14"
    ; "2021-11-05", 19, "the latest end, November 7"
    ; "2020-11-02", 20, "the earliest end, November 1"
    ];
  let old = "2005-07-29" in
  check "before 2007 the offset is left open" (at_1540 old (utc old 19 45) = Unknown);
  check "but not beyond it" (at_1540 old (utc old 20 40) = No);
  check
    "24D enters at 15:40 New York, as its memo says"
    ((Fz_profile.get H24D).clock = clock 15 40)
;;

(* The same variance from the full correlation matrix, pair by pair. *)
let brute (w : Fz_depend.weights) unknowns (events : (Fz_event.t * float) list) =
  let same a b =
    match a, b with
    | Some a, Some b -> String.equal a b
    | None, None -> unknowns = Fz_depend.Together
    | _ -> false
  in
  let total =
    List.fold_left
      (fun acc ((a : Fz_event.t), sa) ->
         List.fold_left
           (fun acc ((b : Fz_event.t), sb) ->
              let rho =
                if a.id = b.id
                then 1.
                else (
                  let on w ok = if ok then w else 0. in
                  let monday d = Option.map (fun d -> (d + 3) / 7) d in
                  on w.issuer (same a.issuer b.issuer)
                  +. on w.batch (same a.batch b.batch)
                  +. on w.day (a.event = b.event)
                  +. on w.sector_day (a.event = b.event && same a.sector b.sector)
                  +. on w.week (monday a.event = monday b.event)
                  +. on w.family (same a.family b.family))
              in
              acc +. (rho *. sa *. sb))
           acc
           events)
      0.
      events
  in
  sqrt total /. float_of_int (List.length events)
;;

let dependence () =
  List.iter
    (fun (name, events) ->
       let events =
         List.filteri (fun i _ -> i < 150) events
         |> List.mapi (fun i (e : Fz_event.t) ->
           ( (if i mod 9 = 0 then { e with issuer = None; sector = None } else e)
           , 50. +. float_of_int (i mod 7) ))
       in
       List.iter
         (fun (label, w, u) ->
            let set = Fz_depend.create w u in
            List.iter (fun (e, s) -> Fz_depend.add set e ~s) events;
            check
              (Printf.sprintf "%s: %s matches the pairwise matrix" name label)
              (near (Fz_depend.sd_mean set) (brute w u events)))
         [ "independent", Fz_depend.independent, Fz_depend.Apart
         ; "planning", Fz_depend.planning, Together
         ; "planning, unknowns apart", Fz_depend.planning, Apart
         ; "adverse", Fz_depend.adverse, Together
         ])
    Fz_fixture.all;
  (* Run 3's own formula on a balanced layout: 5 issuers, 4 dates. *)
  let balanced =
    List.init 20 (fun i ->
      { sample with
        id = string_of_int i
      ; issuer = Some (string_of_int (i mod 5))
      ; batch = Some (string_of_int i)
      ; sector = Some (string_of_int i)
      ; event = Some (day "2024-01-01" + (70 * (i / 5)))
      })
  in
  let set = Fz_depend.create Fz_depend.planning Together in
  List.iter (fun e -> Fz_depend.add set e ~s:3.) balanced;
  check
    "Run 3's formula"
    (near
       (Fz_depend.n_eff set)
       (20. /. (1. +. (0.18 *. 3.) +. (0.01 *. 4.) +. (0.003 *. 4.))));
  let blank =
    List.map
      (fun (e : Fz_event.t) -> { e with sector = None; issuer = None; batch = None })
      balanced
  in
  let set = Fz_depend.create { Fz_depend.independent with sector_day = 0.04 } Together in
  List.iter (fun e -> Fz_depend.add set e ~s:3.) blank;
  check
    "unknown sectors only meet on the same day"
    (near (Fz_depend.n_eff set) (20. /. (1. +. (0.04 *. 4.))));
  let many =
    List.init 5000 (fun i ->
      { sample with
        issuer = Some (string_of_int (i mod 20))
      ; batch = Some (string_of_int i)
      ; event = Some (i * 7)
      ; sector = None
      })
  in
  let w = { Fz_depend.independent with issuer = 0.18 } in
  let set = Fz_depend.create w Together in
  List.iter (fun e -> Fz_depend.add set e ~s:1.) many;
  check "issuers cap the count at G / 0.18" (Fz_depend.n_eff set < 20. /. 0.18);
  check "and it gets close" (Fz_depend.n_eff set > 0.95 *. 20. /. 0.18);
  let c = Fz_depend.concentration Issuer many in
  check "equal groups count in full" (near c.effective 20.);
  check
    "a chain of shared keys is one piece"
    (Fz_depend.components (Fz_fixture.get "24F-flow-too-small") = (1, 1.));
  let ratio w =
    Fz_calibrate.variance_ratio ~seed:3 ~draws:20_000 w (Fz_fixture.get "24H-ten-dates")
  in
  (* The sampling error of a variance from 20,000 draws is 1%. *)
  check
    "simulated variance, planning weights"
    (Float.abs (ratio Fz_depend.planning -. 1.) < 0.04);
  check
    "simulated variance, adverse weights"
    (Float.abs (ratio Fz_depend.adverse -. 1.) < 0.04)
;;

let calibration () =
  let cells = Fz_calibrate.table ~seed:5 ~draws:20_000 (Fz_fixture.get "24H-ten-dates") in
  let cell truth belief =
    List.find (fun (c : Fz_calibrate.cell) -> c.truth = truth && c.belief = belief) cells
  in
  List.iter
    (fun w ->
       let c = cell w w in
       check
         (w ^ ": right belief keeps 1.67%")
         (Float.abs (c.false_positive -. 0.0167) < 0.004);
       check (w ^ ": right belief gives 90% power") (Float.abs (c.power -. 0.9) < 0.01))
    [ "independent"; "planning"; "adverse" ];
  (* A test that believes [b] when [t] is true passes with probability
     Phi (-2.128 sd_b / sd_t). *)
  let sd w =
    let set = Fz_depend.create w Together in
    List.iter (fun e -> Fz_depend.add set e ~s:1.) (Fz_fixture.get "24H-ten-dates");
    Fz_depend.sd_mean set
  in
  let expected =
    Fz_screen.normal_cdf
      (-2.1280452341849 *. sd Fz_depend.independent /. sd Fz_depend.planning)
  in
  let raw = (cell "planning" "independent").false_positive in
  check "raw counts raise false alarms as predicted" (Float.abs (raw -. expected) < 0.008);
  check "and that is over four times the intended rate" (raw > 4. *. 0.0167);
  check
    "even planning weights are not safe if dependence is worse"
    ((cell "adverse" "planning").false_positive > 0.03)
;;

(* Wave 24's own table: size needed at sigma 200, one day, cost 25, all captured. *)
let wave24 () =
  let profile size_only =
    { (Fz_profile.get H24H) with
      sigma = { least = 200.; most = 200.; why = "test" }
    ; capture = { least = size_only; most = size_only; why = "test" }
    }
  in
  let events n q hold cost =
    List.init n (fun i ->
      { sample with
        id = string_of_int i
      ; issuer = Some (string_of_int i)
      ; hold = Some hold
      ; size = point q
      ; cost = point cost
      })
  in
  let power capture n q hold cost =
    (Fz_screen.run
       (profile capture)
       { Fz_screen.best with cut = Bad }
       (events n q hold cost))
      .power
  in
  let needed capture n hold cost =
    ((cost +. (3.41 *. 200. *. sqrt (float_of_int hold) /. sqrt (float_of_int n)))
     /. (capture *. 200.))
    ** 2.
  in
  List.iter
    (fun (capture, n, hold, cost, table) ->
       let q = needed capture n hold cost in
       check
         (Printf.sprintf "Wave 24 size at %d observations" n)
         (Float.abs ((100. *. q) -. table) < 0.6);
       check "power there is 90%" (Float.abs (power capture n q hold cost -. 0.9) < 0.001);
       check "power is lower just below" (power capture n (0.8 *. q) hold cost < 0.9))
    [ 1., 50, 1, 25., 37.
    ; 1., 100, 1, 25., 22.
    ; 1., 400, 1, 25., 9.
    ; 0.5, 200, 1, 25., 54.
    ; 1., 100, 3, 30., 55.
    ; 0.5, 400, 3, 30., 79.
    ]
;;

let section name =
  let events = Fz_fixture.get name in
  match Fz_report.sections Fz_profile.get events [] with
  | [ s ] -> s
  | _ -> assert false
;;

let contains part text =
  let n = String.length part in
  let rec go i =
    i + n <= String.length text && (String.sub text i n = part || go (i + 1))
  in
  go 0
;;

let has_reason part (s : Fz_report.section) =
  match s.verdict with
  | Insufficient_evidence why -> List.exists (contains part) why
  | _ -> false
;;

let impossible (s : Fz_report.section) =
  match s.verdict with
  | Impossible_if_favorable _ -> true
  | _ -> false
;;

let verdicts () =
  check
    "24B: enough issuers, no payoff"
    (impossible (section "24B-count-passes-cost-fails"));
  check
    "24B: the issuer screen itself passes"
    ((Fz_profile.get H24B).gate_check (Fz_fixture.get "24B-count-passes-cost-fails")
     = "120 issuers, 120 with an executable row");
  check "24F: small flows cannot pay" (impossible (section "24F-flow-too-small"));
  check
    "24D: unknown sizes block an impossible verdict"
    (has_reason "40 events have no upper limit" (section "24D-unknown-share-source"));
  check
    "24H: rests on assumptions"
    (has_reason "the answer depends on the assumptions" (section "24H-ten-dates"));
  check
    "a design that looks fine is still insufficient evidence"
    (has_reason "no outcome has been measured" (section "24C-proration"));
  (* One event with no limit among many that cannot pay. *)
  let events = Fz_fixture.get "24F-flow-too-small" in
  let one_open =
    List.mapi
      (fun i (e : Fz_event.t) ->
         if i = 7 then { e with size = { e.size with high = None } } else e)
      events
  in
  let judge events = Fz_report.judge (Fz_profile.get H24F) events [] in
  check "one open-ended event is enough to block it" (not (impossible (judge one_open)));
  let untradable = List.map (fun (e : Fz_event.t) -> { e with executable = No }) events in
  check
    "nothing tradable is insufficient evidence, not impossibility"
    (has_reason "no event was both public in time and tradable" (judge untradable));
  let late =
    List.map (fun (e : Fz_event.t) -> { e with known = Date (e.entry + 1) }) events
  in
  check
    "nor is a file where everything was published late"
    (has_reason "no event was both public in time" (judge late));
  let capped =
    Fz_profile.override
      ~file:"t"
      (Fz_profile.header ^ "\n24H\tmax_events\t20\t20\ttest\n")
      Fz_profile.get
  in
  check
    "a stated cap on events can make confirmation impossible"
    (impossible (Fz_report.judge (capped H24H) (Fz_fixture.get "24H-ten-dates") []));
  check "the cap touches no other hypothesis" ((capped H24F).max_events = None);
  List.iter
    (fun row ->
       check
         ("assumption refused: " ^ row)
         (refused (fun () ->
            (Fz_profile.override
               ~file:"t"
               (Fz_profile.header ^ "\n" ^ row ^ "\n")
               Fz_profile.get)
              H24H)))
    [ "24H\tcapture\t0.5\t1.5\tx"
    ; "24H\tsigma_bp_day\t200\t100\tx"
    ; "24H\tsigma_bp_day\t100\t200\t "
    ; "24H\tgate\t1\t1\tx"
    ; "24H\tmax_events\t1\t2\tx"
    ; "24H\tcapture\t-0.5\t1\tx"
    ; "24C\treturned_bp\t-\t0\tx"
    ; "24C\treturned_bp\t--5\t0\tx"
    ; "24C\treturned_bp\t5\t-5\tx"
    ; "24Z\tcapture\t0.5\t1\tx"
    ]
;;

(* The good case must bound every other case, or "impossible" means nothing. *)
let ordering () =
  let all_ends =
    let e = Fz_screen.[ Good; Bad ] in
    List.concat_map
      (fun payoff ->
         List.concat_map
           (fun capture ->
              List.concat_map
                (fun sigma ->
                   List.concat_map
                     (fun fill ->
                        List.concat_map
                          (fun cost ->
                             List.concat_map
                               (fun returned ->
                                  List.map
                                    (fun cut ->
                                       { Fz_screen.best with
                                         payoff
                                       ; capture
                                       ; sigma
                                       ; fill
                                       ; returned
                                       ; cost
                                       ; cut
                                       })
                                    e)
                               e)
                          e)
                     e)
                e)
           e)
      e
  in
  List.iter
    (fun (name, events) ->
       let p = Fz_profile.get (List.hd events).Fz_event.hypothesis in
       let top = Fz_screen.(strength (run p best events)) in
       check
         (name ^ ": no combination beats the favourable case")
         (List.for_all
            (fun case ->
               List.for_all
                 (fun dependence ->
                    Fz_screen.(strength (run p { case with dependence } events))
                    <= top +. 1e-9)
                 Fz_screen.[ Independent; Planning; Adverse ])
            all_ends))
    Fz_fixture.all
;;

(* Single events small enough to work out by hand. *)
let by_hand () =
  let p =
    { (Fz_profile.get H24H) with
      sigma = { least = 100.; most = 200.; why = "test" }
    ; capture = { least = 0.5; most = 1.; why = "test" }
    }
  in
  let e =
    { sample with
      size = { low = Some 0.04; high = Some 0.09 }
    ; fill = { low = Some 0.5; high = Some 0.8 }
    ; cost = { low = Some 20.; high = Some 30. }
    ; hold = Some 4
    }
  in
  let run ?(events = [ e ]) case =
    Fz_screen.run p { case with Fz_screen.cut = Bad } events
  in
  let good = run Fz_screen.best in
  check "favourable: 0.8 x 200 x 0.3 - 20" (near good.mean 28.);
  check "favourable volatility is the high one here" (good.sigma_used = 200.);
  check "noise over four sessions" (near good.mde (Fz_screen.multiplier *. 400.));
  let bad = run Fz_screen.worst in
  check "adverse: 0.5 x 0.5 x 100 x 0.2 - 30" (near bad.mean (-25.));
  check "adverse volatility is the low one here" (bad.sigma_used = 100.);
  let fixed = { e with ceiling = { low = Some 50.; high = Some 100. }; hold = Some 1 } in
  let good = run ~events:[ fixed ] Fz_screen.best in
  check "a stated ceiling wins over size" (near good.mean 60.);
  check "a fixed payoff prefers low volatility" (good.sigma_used = 100.);
  let same_day = List.init 9 (fun i -> { e with id = string_of_int i }) in
  let daily = run ~events:same_day Fz_screen.by_day in
  check "nine events of one day are one observation" (near daily.n_eff 1.);
  let nine_days =
    List.mapi
      (fun i (e : Fz_event.t) -> { e with event = Option.map (( + ) i) e.event })
      same_day
  in
  check "nine days are nine" (near (run ~events:nine_days Fz_screen.by_day).n_eff 9.);
  let huge = { e with size = { low = Some 0.5; high = Some 1.5 } } in
  let judged e = Fz_report.judge p [ e ] [] in
  check
    "a trade above a day's volume is flagged"
    (has_reason "1 events could trade more" (judged huge));
  check "one below it is not" (not (has_reason "could trade more" (judged e)));
  check
    "nor is one with its own ceiling"
    (not (has_reason "could trade more" (judged { huge with ceiling = point 5. })));
  let late = { e with id = "late"; known = Date (e.entry + 1) } in
  let maybe = { e with id = "maybe"; executable = Unknown } in
  check
    "usable events leave out the late one and keep the unknown"
    (Fz_screen.usable p [ e; late; maybe ] = [ e; maybe ]);
  let hidden = { fixed with cost = { low = None; high = None } } in
  check
    "an unknown cost is free at best"
    (near (run ~events:[ hidden ] Fz_screen.best).mean 80.);
  check
    "and unbounded at worst"
    ((run ~events:[ hidden ] Fz_screen.worst).mean = Float.neg_infinity);
  List.iter
    (fun (name, events) ->
       let p = Fz_profile.get (List.hd events).Fz_event.hypothesis in
       match Fz_screen.one_at_a_time p events with
       | (_, base) :: rest ->
         check
           (name ^ ": a bad end never helps")
           (List.for_all
              (fun (_, (o : Fz_screen.outcome)) ->
                 Fz_screen.(strength o <= strength base +. 1e-9))
              rest)
       | [] -> assert false)
    Fz_fixture.all
;;

let assume rows =
  Fz_profile.override
    ~file:"t"
    (Fz_profile.header ^ "\n" ^ String.concat "\n" rows ^ "\n")
    Fz_profile.get
;;

(* The desktop review of December 26: buy at 92% of NAV, tender at 98%, 116 bp of
   cost, and two equally likely endings that tie acceptance to the later discount. *)
let paired_tender () =
  let bought = 0.92
  and cost = 116. in
  let earns price = 1e4 *. ((price /. bought) -. 1.) in
  let gross = earns 0.98 in
  let net accepted later =
    (accepted *. gross) +. ((1. -. accepted) *. earns later) -. cost
  in
  let mean a b = (a +. b) /. 2. in
  let one = mean (net 0.25 0.96) (net 0.75 0.84)
  and other = mean (net 0.25 0.84) (net 0.75 0.96) in
  check "the review's pairs: +264.4" (Float.abs (one -. 264.4) < 0.1);
  check "the review's pairs swapped: -61.7" (Float.abs (other +. 61.7) < 0.1);
  check
    "separate averages hide the difference: +101.4 for both"
    (Float.abs (net 0.5 0.9 -. 101.4) < 0.1);
  let offer = List.hd (Fz_fixture.get "24C-proration") in
  let offer =
    { offer with
      ceiling = point gross
    ; fill = { low = Some 0.25; high = Some 0.75 }
    ; cost = point cost
    }
  in
  let p = Fz_profile.get H24C in
  let run case = (Fz_screen.run p { case with Fz_screen.cut = Bad } [ offer ]).mean in
  let best = run Fz_screen.best
  and worst = run Fz_screen.worst in
  List.iter
    (fun (name, x) ->
       check
         (Printf.sprintf "the favourable and adverse cases enclose %s" name)
         (worst <= x +. 1. && x <= best +. 1.))
    [ "25% taken, 4% discount", net 0.25 0.96
    ; "75% taken, 16% discount", net 0.75 0.84
    ; "25% taken, 16% discount", net 0.25 0.84
    ; "75% taken, 4% discount", net 0.75 0.96
    ];
  (* A quarter accepted pays less than the cost, yet shares sent back at a narrower
     discount pay for the trade. *)
  let small =
    List.map
      (fun (e : Fz_event.t) ->
         { e with
           ceiling = { low = Some 200.; high = Some 400. }
         ; fill = { low = Some 0.; high = Some 0.25 }
         ; cost = { low = Some 112.; high = Some 152. }
         })
      (Fz_fixture.get "24C-proration")
  in
  let judge get = Fz_report.judge (get Fz_event.H24C) small [] in
  check
    "a small offer is not impossible while the discount may narrow"
    (not (impossible (judge Fz_profile.get)));
  check
    "it is once somebody assumes it cannot"
    (impossible (judge (assume [ "24C\treturned_bp\t-870\t0\ttest" ])));
  check
    "an accepted share that pays less than a returned one is no favour"
    (near
       (Fz_screen.run p { Fz_screen.best with cut = Bad } [ List.hd small ]).mean
       (435. -. 112.));
  check
    "nothing is sent back in the other families"
    (List.for_all
       (fun h ->
          let r = (Fz_profile.get h).returned in
          h = Fz_event.H24C || (r.least = 0. && r.most = 0.))
       Fz_event.all)
;;

(* The review's plan: paid on Monday 2025-07-14, buying from Wednesday, sold on
   Tuesday morning. *)
let trade_outside_hold () =
  let monday = day "2025-07-14" in
  let row (e : Fz_event.t) entry event hold =
    { e with entry; event = Some event; hold = Some hold; known = Date (entry - 3) }
  in
  let plan = List.nth (Fz_fixture.get "24D-unknown-share-source") 1 in
  let flagged h e =
    has_reason
      "date the forced trade outside the hold"
      (Fz_report.judge (Fz_profile.get h) [ e ] [])
  in
  check "buying after the exit is flagged" (flagged H24D (row plan monday (monday + 2) 1));
  check
    "buying on the payment date is not"
    (not (flagged H24D (row plan monday monday 1)));
  check "nor is the next session" (not (flagged H24D (row plan monday (monday + 1) 1)));
  check "a weekend does not count" (not (flagged H24D (row plan (monday - 3) monday 1)));
  check
    "a payment dated on Saturday trades on Monday"
    (not (flagged H24D (row plan monday (monday - 2) 1)));
  check "a trade before entry is flagged" (flagged H24D (row plan monday (monday - 3) 1));
  check
    "so is a rebalance after the exit"
    (flagged H24H (row sample monday (monday + 2) 1));
  let flow = List.hd (Fz_fixture.get "24F-flow-too-small") in
  let flow = { flow with size = { flow.size with high = Some 0.5 } } in
  check
    "a reversal is held after its flow by design"
    (not (flagged H24F (row flow monday (monday - 1) 3)))
;;

(* Two payments of one plan, from the desktop's second review of December 26. *)
let decision_clock () =
  let payment id date known size cost =
    String.concat
      "\t"
      ([ id; "24D"; "fund"; "sponsor"; "?"; id; known; date; date; "1" ]
       @ size
       @ [ "?"; "?"; "1"; "1" ]
       @ cost
       @ [ "yes"; "yes" ])
  in
  let june =
    payment
      "june"
      "2025-06-27"
      "2025-06-26T23:00:00Z"
      [ "0.000123077"; "0.16" ]
      [ "70"; "76" ]
  and july known =
    payment "july" "2025-07-29" known [ "0.000288963"; "0.528" ] [ "36"; "76" ]
  in
  let judged known =
    Fz_report.judge (Fz_profile.get H24D) (parse [ june; july known ]) []
  in
  let best known = (judged known).favourable.top in
  List.iter
    (fun known ->
       check ("not impossible when known at " ^ known) (not (impossible (judged known)));
       check
         ("the July payment still nets 73 bp: " ^ known)
         (Float.abs (best known -. 73.) < 0.1))
    [ "2025-07-28T23:00:00Z"
    ; "2025-07-29T15:00:00Z"
    ; "2025-07-29T19:39:59Z"
    ; "2025-07-29"
    ; "?"
    ];
  check
    "a bare date on the entry day is reported as unclear"
    (has_reason "may or may not be before the entry" (judged "2025-07-29"));
  let late = judged "2025-07-29T19:40:00Z" in
  check "known at 15:40 is too late, and only June is left" (impossible late);
  check "June nets -10 bp" (Float.abs (late.favourable.top +. 10.) < 0.1);
  check
    "and the verdict says what was left out"
    (match late.verdict with
     | Impossible_if_favorable why ->
       String.ends_with ~suffix:"with 1 left out as public too late or not tradable" why
     | _ -> false)
;;

(* [mmtender_no_expiry.tsv] is what mmtender wrote for an invented world of 12 issuers
   after the expiry sentence was cut from one of five listed offers. mmtender labels
   whatever it reads as real. *)
let missing_dates () =
  let text = In_channel.with_open_bin "mmtender_no_expiry.tsv" In_channel.input_all in
  let offers = Fz_event.parse ~file:"mmtender_no_expiry.tsv" text in
  let p = Fz_profile.get H24C in
  check "the whole file is read" (List.length offers = 5);
  check
    "one offer has neither date nor hold"
    (List.length (List.filter (fun e -> not (Fz_event.dated e)) offers) = 1);
  check "every offer stays in the count" (p.gate_check offers = "5 offers");
  check
    "the missing date is written back as unknown"
    (List.map Fz_event.to_line (parse (List.map Fz_event.to_line offers))
     = List.map Fz_event.to_line offers);
  let judge = Fz_report.judge p in
  let s = judge offers [] in
  check "missing dates are a reason" (has_reason "1 events have no event date or hold" s);
  check "all five are usable" (s.favourable.offered = 5 && s.favourable.undated = 1);
  let text = Fz_report.render [ s ] in
  check "the report renders" (String.length text > 1000);
  (* Rows that cannot pay, and one that could if its date were known. *)
  let poor =
    List.map
      (fun (e : Fz_event.t) ->
         { e with
           ceiling = point 100.
         ; cost = point 600.
         ; event = Some (e.entry + 28)
         ; hold = Some 20
         })
      offers
  in
  check "offers that cannot pay are impossible" (impossible (judge poor []));
  let strip change = List.mapi (fun i e -> if i = 0 then change e else e) poor in
  List.iter
    (fun (name, change) ->
       check
         (name ^ " unknown on one row blocks it")
         (not (impossible (judge (strip change) []))))
    [ ("event date", fun (e : Fz_event.t) -> { e with event = None })
    ; ("hold", fun e -> { e with hold = None })
    ];
  check
    "unless that row could not be traded at all"
    (impossible (judge (strip (fun e -> { e with event = None; executable = No })) []));
  let rich =
    List.map
      (fun (e : Fz_event.t) -> { e with ceiling = point 3000.; cost = point 50. })
      poor
  in
  let undated =
    List.map (fun (e : Fz_event.t) -> { e with id = e.id ^ "?"; event = None })
  in
  let powers (s : Fz_report.section) =
    List.map
      (fun (o : Fz_screen.outcome) -> o.used, o.power, o.mean, o.n_eff)
      [ s.favourable; s.planning; s.daily; s.adverse ]
  in
  check
    "rows without a date add no power, however good they look"
    (powers (judge (rich @ undated rich) []) = powers (judge rich []));
  check
    "and none by themselves"
    (List.for_all
       (fun (n, power, _, _) -> n = 0 && power = 0.)
       (powers (judge (undated rich) [])));
  let rebalances = Fz_fixture.get "24H-ten-dates" in
  let worth events =
    let text = (Fz_profile.get H24H).gate_check events in
    List.nth (String.split_on_char ' ' text) 7
  in
  check
    "nor effective observations to a gate"
    (worth (rebalances @ undated rebalances) = worth rebalances);
  check
    "the calibration accepts them"
    (Fz_calibrate.table ~seed:1 ~draws:50 (rich @ undated rich) <> [])
;;

(* Kevin's rule of December 26: an event whose holding period touches the protected window
   is left out by its writer, and the file says how many were. *)
let left_out () =
  let line cells = String.concat "\t" ("#excluded" :: cells) in
  let settled = line [ "24B"; "settlement_protected"; "3" ] in
  let name = "24B-count-passes-cost-fails" in
  let rows = List.map Fz_event.to_line (Fz_fixture.get name) in
  let read lines = Fz_event.read ~file:"t" (file lines) in
  let judged ?(rows = rows) lines =
    let f = Fz_event.join [ read (lines @ rows) ] in
    match Fz_report.sections ~excluded:f.excluded Fz_profile.get f.events [] with
    | [ s ] -> s
    | _ -> assert false
  in
  let plain = judged []
  and short = judged [ settled; line [ "24B"; "expiry_protected"; "2" ] ] in
  check "the file alone is impossible" (impossible plain);
  check "with events left out it is not" (not (impossible short));
  check "and the reason counts them" (has_reason "5 events were left out" short);
  check
    "the counts stay apart"
    (short.excluded = [ "expiry_protected", 2; "settlement_protected", 3 ]);
  check
    "they add no event and no power"
    (short.events = plain.events
     && short.favourable = plain.favourable
     && short.planning = plain.planning
     && short.daily = plain.daily
     && short.adverse = plain.adverse);
  let text = Fz_report.render [ short ] in
  check
    "the report shows each reason with its count"
    (contains "Left out of the file by its writer: 5 events" text
     && contains "expiry_protected             2" text
     && contains "settlement_protected         3" text);
  check
    "and says nothing of it otherwise"
    (not (contains "Left out" (Fz_report.render [ plain ])));
  check
    "the JSON has them"
    (contains
       "\"excluded\":{\"expiry_protected\":2,\"settlement_protected\":3}"
       (Yojson.Safe.to_string (Fz_report.to_json [ short ])));
  let capped =
    assume [ "24H\tmax_events\t20\t20\ttest" ] H24H, Fz_fixture.get "24H-ten-dates"
  in
  let gone : Fz_event.exclusion =
    { family = H24H; reason = "entry_protected"; count = 1 }
  in
  check
    "a cap on events proves nothing either"
    (impossible (Fz_report.judge (fst capped) (snd capped) [])
     && not (impossible (Fz_report.judge ~excluded:[ gone ] (fst capped) (snd capped) []))
    );
  check
    "another family's exclusions change nothing"
    (impossible
       (judged [ settled ]
        |> fun s -> Fz_report.judge ~excluded:[ gone ] s.profile s.events []));
  (* Several files. *)
  let row = List.hd rows in
  let joined =
    Fz_event.join
      [ read [ settled; row ]
      ; read [ settled; line [ "24B"; "entry_protected"; "1" ] ]
      ; read (List.tl rows)
      ]
  in
  check
    "joining files adds the counts up"
    (joined.excluded
     = [ { family = H24B; reason = "entry_protected"; count = 1 }
       ; { family = H24B; reason = "settlement_protected"; count = 6 }
       ]
     && List.length joined.events = List.length rows);
  let empty = judged ~rows:[] [ settled ] in
  check "a file with nothing but exclusions is read" (empty.events = []);
  check "it is not impossible" (has_reason "3 events were left out" empty);
  check
    "a reader that would drop them refuses"
    (refused (fun () -> parse [ settled; row ]));
  check "a file without them reads as before" ((read rows).excluded = []);
  List.iter
    (fun (why, lines) -> check ("refused: " ^ why) (refused (fun () -> read lines)))
    [ "an unknown family", [ line [ "24Z"; "expiry_protected"; "1" ] ]
    ; "no reason", [ line [ "24B"; ""; "1" ] ]
    ; "a date as a reason", [ line [ "24B"; "2026-11-05"; "1" ] ]
    ; "a capital", [ line [ "24B"; "Expiry"; "1" ] ]
    ; "a count of zero", [ line [ "24B"; "expiry_protected"; "0" ] ]
    ; "a padded count", [ line [ "24B"; "expiry_protected"; "01" ] ]
    ; "a negative count", [ line [ "24B"; "expiry_protected"; "-1" ] ]
    ; "a count that is no number", [ line [ "24B"; "expiry_protected"; "?" ] ]
    ; "a huge count", [ line [ "24B"; "expiry_protected"; "9999999999" ] ]
    ; "a missing column", [ line [ "24B"; "expiry_protected" ] ]
    ; "an extra column", [ line [ "24B"; "expiry_protected"; "1"; "x" ] ]
    ; "another directive", [ "#note\t24B\texpiry_protected\t1" ]
    ; "the same reason twice", [ settled; settled ]
    ; "a line after the first row", [ row; settled ]
    ; "a blank line before the rows", [ ""; row ]
    ];
  (* What mmtender wrote for ten invented offers, most of them of autumn 2026. *)
  let name = "mmtender_protected_window.tsv" in
  let f = Fz_event.read ~file:name (In_channel.with_open_bin name In_channel.input_all) in
  let s = Fz_report.judge ~excluded:f.excluded (Fz_profile.get H24C) f.events [] in
  check
    "mmtender's own exclusions are read"
    (List.length s.events = 4
     && s.excluded
        = [ "entry_protected", 1; "expiry_protected", 3; "settlement_protected", 2 ]
     && has_reason "6 events were left out" s);
  (* The guard itself. An exclusion line does not open it. *)
  let protected column =
    let columns = String.split_on_char '\t' Fz_event.header in
    String.concat
      "\t"
      (List.map2
         (fun c v -> if String.equal c column then "2026-11-05" else v)
         columns
         (String.split_on_char '\t' row))
  in
  List.iter
    (fun column ->
       check
         (column ^ " in the window is still refused beside an exclusion")
         (refused (fun () -> read [ settled; protected column ])))
    [ "known_at"; "entry_date"; "event_date" ]
;;

(* Whatever is replaced by an unknown, a file that was not impossible stays so. *)
let unknown_never_proves () =
  let blank : (string * (Fz_event.t -> Fz_event.t)) list =
    [ ("publication time", fun e -> { e with known = Unknown_time })
    ; ("hour", fun e -> { e with known = Date e.entry })
    ; ("event date", fun e -> { e with event = None })
    ; ("hold", fun e -> { e with hold = None })
    ; ("route", fun e -> { e with executable = Unknown })
    ; ("size", fun e -> { e with size = Fz_fixture.unknown })
    ; ("largest size", fun e -> { e with size = { e.size with high = None } })
    ; ("ceiling", fun e -> { e with ceiling = { e.ceiling with high = None } })
    ; ("fill", fun e -> { e with fill = Fz_fixture.unknown })
    ; ("cost", fun e -> { e with cost = Fz_fixture.unknown })
    ]
  in
  let files =
    ("two good rows", List.filteri (fun i _ -> i < 2) (Fz_fixture.get "24H-ten-dates"))
    :: Fz_fixture.all
  in
  List.iter
    (fun (name, events) ->
       let p = Fz_profile.get (List.hd events).Fz_event.hypothesis in
       let judge events = Fz_report.judge p events [] in
       if not (impossible (judge events))
       then
         List.iter
           (fun (what, change) ->
              check
                (Printf.sprintf "%s: an unknown %s proves nothing" name what)
                (List.for_all
                   (fun every ->
                      not
                        (impossible
                           (judge
                              (List.mapi
                                 (fun i e -> if i mod every = 0 then change e else e)
                                 events))))
                   [ 1; 2; 7 ]))
           blank)
    files
;;

let evidence () =
  let sha = String.make 64 'a' in
  let good : Fz_evidence.t =
    { hypothesis = H24F
    ; claim = "issuer count"
    ; kind = Count
    ; registration = "commit abc"
    ; registered = Some (day "2026-01-05")
    ; measured = Some (day "2026-02-05")
    ; data_through = Some (day "2025-12-31")
    ; source_sha256 = Some sha
    ; value = 40.
    ; error = 0.
    ; unresolved = 10.
    ; gate = 100.
    ; synthetic = false
    }
  in
  let real =
    List.map
      (fun (e : Fz_event.t) -> { e with synthetic = false })
      (Fz_fixture.get "24F-flow-too-small")
  in
  let made_up = Fz_fixture.get "24F-flow-too-small" in
  let rejects events e =
    match (Fz_report.judge (Fz_profile.get H24F) events [ e ]).verdict with
    | Empirically_rejected _ -> true
    | _ -> false
  in
  check "real, frozen, hashed evidence below its gate rejects" (rejects real good);
  check "it also rejects with no event file" (rejects [] good);
  check
    "a file with nothing but exclusions does not, since it hides whether it was invented"
    (match
       (Fz_report.judge
          ~excluded:[ { family = H24F; reason = "expiry_protected"; count = 1 } ]
          (Fz_profile.get H24F)
          []
          [ good ])
         .verdict
     with
     | Empirically_rejected _ -> false
     | _ -> true);
  check "synthetic events never allow it" (not (rejects made_up good));
  check
    "nor does one synthetic event among real ones"
    (not (rejects (List.hd made_up :: List.tl real) good));
  check "nor does synthetic evidence" (not (rejects real { good with synthetic = true }));
  check
    "no synthetic input of any shape ever rejects"
    (List.for_all
       (fun (name, events) ->
          let h = (List.hd events).Fz_event.hypothesis in
          ignore name;
          List.for_all
            (fun (kind, value, error, synthetic) ->
               match
                 (Fz_report.judge
                    (Fz_profile.get h)
                    events
                    [ { good with hypothesis = h; kind; value; error; synthetic } ])
                   .verdict
               with
               | Empirically_rejected _ -> false
               | _ -> true)
            Fz_evidence.
              [ Count, 0., 0., true
              ; Count, 0., 0., false
              ; Mean, -1e6, 1e-3, true
              ; Mean, -1e6, 1e-3, false
              ])
       Fz_fixture.all);
  List.iter
    (fun (why, e) -> check ("not admitted: " ^ why) (not (rejects real e)))
    [ "unresolved units could reach the gate", { good with unresolved = 60. }
    ; "no registration", { good with registration = "?" }
    ; "gate frozen the same day", { good with registered = good.measured }
    ; "gate frozen later", { good with registered = Some (day "2026-03-01") }
    ; "no source hash", { good with source_sha256 = None }
    ; "no data date", { good with data_through = None }
    ; "data after the measurement", { good with data_through = Some (day "2026-03-01") }
    ; "a mean with no error", { good with kind = Mean; value = -5.; gate = 10. }
    ; "a wide interval", { good with kind = Mean; value = -5.; error = 8.; gate = 10. }
    ];
  check
    "a tight mean below the worthwhile effect rejects"
    (rejects real { good with kind = Mean; value = -5.; error = 5.; gate = 10. });
  let row synthetic through =
    String.concat
      "\t"
      [ "24F"
      ; "c"
      ; "mean"
      ; "r"
      ; "2026-01-05"
      ; "2026-02-05"
      ; through
      ; sha
      ; "-5"
      ; "5"
      ; "0"
      ; "10"
      ; synthetic
      ]
  in
  let read r = Fz_evidence.parse ~file:"t" (Fz_evidence.header ^ "\n" ^ r ^ "\n") in
  check "an evidence row parses" (List.length (read (row "no" "2025-12-31")) = 1);
  check
    "evidence from the protected window is refused"
    (refused (fun () -> read (row "no" "2026-11-02")));
  check "an unlabeled row is refused" (refused (fun () -> read (row "?" "2025-12-31")))
;;

let report () =
  let events = List.concat_map snd Fz_fixture.all in
  let sections = Fz_report.sections Fz_profile.get events [] in
  let text = Fz_report.render sections in
  check "every hypothesis has its own section" (List.length sections = 5);
  check
    "the order of rows does not matter"
    (List.for_all2
       (fun (a : Fz_report.section) (b : Fz_report.section) ->
          Fz_report.verdict_name a.verdict = Fz_report.verdict_name b.verdict
          && near ~tol:1e-6 a.planning.power b.planning.power
          && near ~tol:1e-6 a.adverse.n_eff b.adverse.n_eff)
       sections
       (Fz_report.sections Fz_profile.get (List.rev events) []));
  check
    "the report prints no NaN"
    (not
       (List.exists
          (fun w -> w = "nan" || w = "nan%" || w = "-nan")
          (String.split_on_char
             ' '
             (String.map
                (function
                  | '\n' -> ' '
                  | c -> c)
                text))));
  check
    "an empty file says so"
    (Fz_report.sections Fz_profile.get (parse []) [] = []
     && String.length (Fz_report.render []) > 200);
  let json = Yojson.Safe.to_string (Fz_report.to_json sections) in
  check "the JSON reads back" (Yojson.Safe.from_string json = Yojson.Safe.from_string json)
;;

let () =
  format ();
  numbers ();
  timing ();
  dependence ();
  calibration ();
  wave24 ();
  verdicts ();
  ordering ();
  by_hand ();
  paired_tender ();
  trade_outside_hold ();
  decision_clock ();
  missing_dates ();
  left_out ();
  unknown_never_proves ();
  evidence ();
  report ();
  finish ()
;;

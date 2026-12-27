(* tender_payoff_test.exe [NAME...]: offline checks of the tender economics. *)

open Payoff

let failures = ref 0

let check label ok =
  if not ok
  then (
    incr failures;
    Printf.printf "  FAIL %s\n" label)
;;

let near ?(tolerance = 1e-9) label want got =
  if not (abs_float (want -. got) <= tolerance)
  then (
    incr failures;
    Printf.printf "  FAIL %s: wanted %.9f, got %.9f\n" label want got)
;;

let memo () = List.iter (fun c -> check c.what c.agrees) (memo_claims ())

(* The same trade as a cash book: a fund with real shares and assets, a holder who buys some of
   them, tenders, is prorated, and sells what comes back. No formula from [Payoff]. *)
let cash_book t p c ~participation =
  let stock = 10_000_000. in
  let nav = 10. in
  let held = c.position /. (p.entry *. nav) in
  let sought = t.size *. stock
  and tendered = participation *. stock in
  let share_taken = min 1. (sought /. tendered) in
  let bought_by_fund = min sought tendered in
  let assets = stock *. nav in
  let paid = bought_by_fund *. t.price *. nav in
  let nav_after = (assets -. paid) /. (stock -. bought_by_fund) in
  let taken = held *. share_taken in
  let cash = taken *. t.price *. nav in
  let returned = held -. taken in
  let sale = returned *. p.residual *. nav_after in
  let half = c.spread /. 2. /. 1e4 in
  let buying = half *. c.position
  and selling = half *. c.position *. (returned /. held) in
  let carry = c.carry /. 1e4 *. p.days *. c.position in
  (cash +. sale -. c.position -. buying -. selling -. carry -. c.ticket) /. c.position
;;

let ledger () =
  let rng = Random.State.make [| 5 |] in
  let between a b = a +. Random.State.float rng (b -. a) in
  for i = 1 to 500 do
    let t = { price = between 0.9 1.; size = between 0.05 0.4 } in
    (* At least the size sought is tendered, so the whole offer is filled. *)
    let participation = between t.size 1. in
    let p =
      { entry = between 0.85 1.
      ; residual = between 0.8 1.
      ; acceptance = acceptance t ~participation
      ; nav_to_pricing = 0.
      ; nav_to_exit = 0.
      ; accretion = true
      ; days = between 5. 90.
      }
    and c =
      { spread = between 10. 100.
      ; sold_only = true
      ; carry = between 0. 5.
      ; ticket = between 0. 50.
      ; position = between 1000. 20000.
      }
    in
    near (Printf.sprintf "cash book %d" i) (cash_book t p c ~participation) (net t p c)
  done
;;

let solving () =
  List.iter
    (fun s ->
       let at a = net s.terms { s.path with acceptance = a } s.costs in
       (match
          acceptance_for s.terms { s.path with acceptance = 0.5 } s.costs ~target:0.
        with
        | Some a -> near (s.name ^ " breaks even") 0. (at a) ~tolerance:1e-6
        | None -> check (s.name ^ " never breaks even") (at 1. < 0.));
       let limit = entry_limit s.terms s.path s.costs in
       near
         (s.name ^ " entry limit")
         0.
         (net s.terms { s.path with entry = limit } s.costs))
    scenarios;
  check "full acceptance" (acceptance { price = 1.; size = 0.2 } ~participation:0.2 = 1.);
  near "half" 0.5 (acceptance { price = 1.; size = 0.2 } ~participation:0.4);
  near "floor" 0.2 (acceptance { price = 1.; size = 0.2 } ~participation:1.)
;;

let adverse () =
  match scenarios with
  | [] -> check "scenarios" false
  | base :: rest ->
    let value s = net s.terms s.path s.costs in
    check "the base barely pays" (value base > 0. && value base < 0.001);
    List.iter
      (fun s ->
         check (s.name ^ " still shows a premium") (s.terms.price > s.path.entry);
         check (s.name ^ " loses") (value s < 0.))
      rest
;;

let score rule offers =
  match Tender_rules.compare_rules offers [ rule ] with
  | [ s ] -> s
  | _ -> assert false
;;

let rules () =
  let open Tender_rules in
  List.iter
    (fun (name, world) ->
       let offers = simulate world ~seed:3 ~funds:150 ~rounds:5 in
       let s rule = (score rule offers).per_offer in
       near
         (name ^ ": the baseline gains nothing on itself")
         0.
         (score Last_participation offers).gain;
       near
         (name ^ ": a forecast that removes nothing is the baseline")
         (s Last_participation)
         (s (Partial 0.));
       near
         (name ^ ": one that removes everything is perfect")
         (s Perfect)
         (s (Partial 1.))
         ~tolerance:1e-6)
    worlds;
  (* Offers of one size: the last rate and the last participation are one rule. *)
  let steady = simulate Steady ~seed:3 ~funds:150 ~rounds:5 in
  near
    "one size, one rule"
    (score Last_rate steady).per_offer
    (score Last_participation steady).per_offer;
  let vary = simulate Sizes_vary ~seed:3 ~funds:150 ~rounds:5 in
  check
    "sizes vary: scaling by size helps"
    ((score Last_participation vary).per_offer > (score Last_rate vary).per_offer);
  let priced = simulate Priced ~seed:3 ~funds:150 ~rounds:5 in
  check
    "fairly priced: nothing earns anything"
    (List.for_all
       (fun r -> abs_float (score r priced).per_offer < 0.01)
       [ Always; Last_participation; Perfect ])
;;

(* Rules may not see the offer they decide on. *)
let no_lookahead () =
  let open Tender_rules in
  let offers = simulate Sizes_vary ~seed:9 ~funds:80 ~rounds:4 in
  let last = 3 in
  let changed =
    List.map
      (fun o ->
         if o.round = last then { o with participation = 1. -. o.participation } else o)
      offers
  in
  List.iter
    (fun r -> near (rule_name r) (score r offers).entered (score r changed).entered)
    [ Always; Floor; Last_rate; Last_participation ];
  check
    "a perfect forecast does see it"
    ((score Perfect offers).entered <> (score Perfect changed).entered)
;;

let event : Tender_audit.event =
  { id = "x"
  ; group = "listed_closed_end_fund"
  ; launched = "2019-04-15"
  ; expiry = Some "2019-05-17"
  ; price = Some 0.98
  ; size = Some 0.25
  ; size_shares = Some 2_500_000.
  ; tendered = Some 5_000_000.
  ; accepted = Some 2_500_000.
  ; rate = Some 0.5
  ; cancelled = false
  }
;;

let audit () =
  let on label want e =
    let got = Tender_audit.problems e in
    check (label ^ ": " ^ String.concat "; " got) (got = want)
  in
  on "sound" [] event;
  on "printed to a percent" [] { event with accepted = Some 2_480_000. };
  on
    "rate"
    [ "rate differs from shares taken over tendered" ]
    { event with rate = Some 0.55 };
  on
    "impossible rate"
    [ "more tendered than the stock outstanding" ]
    { event with rate = Some 0.2; tendered = None; accepted = None };
  on
    "not oversubscribed"
    [ "prorated though not oversubscribed" ]
    { event with tendered = Some 2_000_000.; accepted = None };
  on "the 2% allowance" [] { event with accepted = Some 2_700_000.; rate = Some 0.54 };
  on
    "beyond it"
    [ "more taken than sought" ]
    { event with accepted = Some 2_750_000.; rate = Some 0.55 };
  on "cancelled" [ "cancelled, yet shares were taken" ] { event with cancelled = true };
  on "price" [ "price far from NAV" ] { event with price = Some 0.12 };
  on
    "short"
    [ "open for less than 20 business days" ]
    { event with expiry = Some "2019-05-03" };
  check "a hindsight limit" (Tender_audit.hindsight_limit event <> None);
  check
    "none for a cancelled offer"
    (Tender_audit.hindsight_limit { event with cancelled = true } = None)
;;

(* {2 The desktop review's cases (audit/context/2026-12-26-wave27-desktop.md)} *)

let paired () =
  let mean l = bp (mean_net memo_terms memo_path memo_costs l)
  and separate l = bp (net_of_means memo_terms memo_path memo_costs l) in
  let two (a, b) (c, d) =
    [ { weight = 0.5; accepted = a; later = 1. -. b }
    ; { weight = 0.5; accepted = c; later = 1. -. d }
    ]
  in
  let first = two (0.25, 0.04) (0.75, 0.16)
  and swapped = two (0.25, 0.16) (0.75, 0.04) in
  near "paired" 264.4 (mean first) ~tolerance:0.05;
  near "discounts swapped" (-61.7) (mean swapped) ~tolerance:0.05;
  near "separate averages" 101.4 (separate first) ~tolerance:0.05;
  near "blind to the pairing" (separate first) (separate swapped);
  (* Weights need not add to one, and a single ending is itself. *)
  near "weights" (mean first) (mean (List.map (fun e -> { e with weight = 3. }) first));
  near
    "one ending"
    (bp (net memo_terms { memo_path with acceptance = 0.25; residual = 0.96 } memo_costs))
    (mean [ List.hd first ])
;;

let priority () =
  let t = memo_terms in
  near
    "a senior 10%"
    (0.15 /. 0.90)
    (ordinary_acceptance t ~participation:1. ~senior:0.10);
  near
    "nobody senior"
    (acceptance t ~participation:0.6)
    (ordinary_acceptance t ~participation:0.6 ~senior:0.);
  near "seniors fill the offer" 0. (ordinary_acceptance t ~participation:1. ~senior:0.25);
  near "undersubscribed" 1. (ordinary_acceptance t ~participation:0.2 ~senior:0.1);
  let e : Tender_audit.entry =
    { event = "x"
    ; listed = true
    ; date = "2019-04-16"
    ; tender_price = Some 0.98
    ; sought = Some 0.25
    ; gone = false
    ; priority = "odd_lots_first_quantity_unknown"
    }
  in
  let limit ?senior e = Option.get (Tender_audit.floor_limit ?senior e) in
  near "the review's limit" 0.9075 (limit e) ~tolerance:0.00006;
  check "a senior share lowers it" (limit ~senior:0.1 e < limit e);
  check "none once cancelled" (Tender_audit.floor_limit { e with gone = true } = None)
;;

(* A small table written by [mmtender count --synthetic], kept to hold the two programs to one
   format. *)
let interface () =
  let events = Tender_audit.read "interface.tsv" in
  let entries = Tender_audit.read_entries "interface_entry.tsv" in
  check
    "both tables name the same offers"
    (List.map (fun (e : Tender_audit.event) -> e.id) events
     = List.map (fun (e : Tender_audit.entry) -> e.event) entries);
  check "rows" (List.length events = 27);
  check
    "listed offers have terms"
    (List.for_all
       (fun (e : Tender_audit.event) ->
          e.group <> "listed_closed_end_fund"
          || (e.price <> None && e.size <> None && e.expiry <> None))
       events);
  List.iter
    (fun (e : Tender_audit.event) ->
       match Tender_audit.problems e with
       | [] -> ()
       | l -> check (e.id ^ ": " ^ String.concat "; " l) false)
    events
;;

(* mmtender's own output for three offers. Two don't say when they end, and one of those is dated only
   after entry. *)
let missing_expiry () =
  let events = Tender_audit.read "../fixtures/missing_expiry/events.tsv"
  and entries = Tender_audit.read_entries "../fixtures/missing_expiry/entry.tsv" in
  check "no row is dropped" (List.length events = 3 && List.length entries = 3);
  check
    "an unknown end stays unknown"
    (List.map (fun (e : Tender_audit.event) -> e.expiry) events
     = [ Some "2016-02-19"; None; Some "2016-02-26" ]);
  check
    "and contradicts nothing"
    (List.for_all (fun e -> Tender_audit.problems e = []) events);
  (* The limit rests on price and size, so it doesn't need the end. *)
  match List.map (fun e -> Tender_audit.floor_limit e) entries with
  | [ Some a; Some b; Some c ] -> check "the same limit" (a = b && b = c)
  | _ -> check "every offer has a limit" false
;;

(* mmtender's own output for ten offers around the protected window. Six are left out of its power file,
   and none of them here. *)
let protected_window () =
  let entries = Tender_audit.read_entries "../fixtures/protected_window/entry.tsv" in
  check "no offer is dropped" (List.length entries = 10);
  check
    "every offer has a limit"
    (List.for_all (fun e -> Tender_audit.floor_limit e <> None) entries)
;;

let decimals () =
  List.iter
    (fun (f, s) ->
       check
         (s ^ " is printed in full")
         (Tender_audit.decimal f = s && float_of_string s = f))
    [ 0., "0"
    ; 0.625, "0.625"
    ; 3.07692e-06, "0.00000307692"
    ; 1e-12, "0.000000000001"
    ; 1234567.5, "1234567.5"
    ; 100., "100"
    ];
  check "rounding noise is dropped" (Tender_audit.decimal (0.3 /. 0.4) = "0.75")
;;

let cases =
  [ "memo", memo
  ; "ledger", ledger
  ; "solving", solving
  ; "adverse", adverse
  ; "rules", rules
  ; "no_lookahead", no_lookahead
  ; "audit", audit
  ; "paired", paired
  ; "priority", priority
  ; "interface", interface
  ; "missing_expiry", missing_expiry
  ; "protected_window", protected_window
  ; "decimals", decimals
  ]
;;

let () =
  let wanted = List.tl (Array.to_list Sys.argv) in
  if List.exists (fun n -> not (List.mem_assoc n cases)) wanted
  then (
    prerr_endline ("cases: " ^ String.concat " " (List.map fst cases));
    exit 2);
  List.iter
    (fun (name, f) ->
       if wanted = [] || List.mem name wanted
       then (
         print_endline name;
         f ()))
    cases;
  if !failures > 0 then exit 1
;;

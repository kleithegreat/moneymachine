(* mmsharedetf: shared ETF ownership from the N-PORT ledger. Offline and
   price-free. wiki/research/shared-ownership.md *)

module S = Shared_ownership
module V = Ownership_view

let refuse = Nport_io.refuse

let usage =
  {|mmsharedetf report --ledger DIR --refs DIR --at TIME [--at TIME ...] [--against EVENTS.tsv]
                     concentration, dependence and pressure on what was public at each TIME
mmsharedetf events --ledger DIR --refs DIR --at TIME --flow-days FILE --out FILE [--level SHARE]
                     27H rows for an ASSUMED flow schedule (FILE: flow_day, next_session)
mmsharedetf world [--large] DIR
                     an invented ledger and reference files
--count-age DAYS keeps share counts up to that old (400 when absent).
TIME is a date, usable the next day, or a UTC second. --against takes 24H events in 27H's format.
Exit codes: 0 done, 2 refused or bad arguments.|}
;;

type options =
  { ledger : string option
  ; refs : string option
  ; at : string list
  ; against : string option
  ; flow_days : string option
  ; out : string option
  ; level : float
  ; count_age : int
  }

let rec parse o = function
  | [] -> { o with at = List.rev o.at }
  | "--ledger" :: v :: tl when o.ledger = None -> parse { o with ledger = Some v } tl
  | "--refs" :: v :: tl when o.refs = None -> parse { o with refs = Some v } tl
  | "--at" :: v :: tl -> parse { o with at = v :: o.at } tl
  | "--against" :: v :: tl when o.against = None -> parse { o with against = Some v } tl
  | "--flow-days" :: v :: tl when o.flow_days = None ->
    parse { o with flow_days = Some v } tl
  | "--out" :: v :: tl when o.out = None -> parse { o with out = Some v } tl
  | "--level" :: v :: tl ->
    (match float_of_string_opt v with
     | Some x when x >= 0. && x <= 1. -> parse { o with level = x } tl
     | Some _ | None -> refuse "--level is a share from 0 to 1")
  | "--count-age" :: v :: tl ->
    (match int_of_string_opt v with
     | Some d when d >= 0 -> parse { o with count_age = d } tl
     | Some _ | None -> refuse "--count-age is a number of days")
  | _ -> refuse "bad arguments\n%s" usage
;;

let need name = function
  | Some v -> v
  | None -> refuse "%s is needed\n%s" name usage
;;

let views o =
  if o.at = [] then refuse "--at is needed\n%s" usage;
  let ledger = Nport_ledger.open_dir (need "--ledger" o.ledger)
  and refs = V.load_refs (need "--refs" o.refs) in
  List.map
    (fun at ->
       ( at
       , V.build
           ~count_age:o.count_age
           ledger
           refs
           ~at:(Nport_io.known_at ~name:"--at" ~line:0 at) ))
    o.at
;;

(* Issuers with a 24H trade that could reach 22% of a day's volume. *)
let forced_issuers file =
  let issuers = Hashtbl.create 256 in
  let (_ : int), (_ : string) =
    Nport_io.with_file file (fun next ->
      match next () with
      | Some h when String.equal h S.event_header ->
        let rec go line =
          match next () with
          | None -> line
          | Some "" -> refuse "%s line %d: blank line" file line
          | Some row ->
            (match String.split_on_char '\t' row with
             | _ :: "24H" :: issuer :: rest when List.length rest = 17 ->
               let high = List.nth rest 8 in
               let large =
                 match high, float_of_string_opt high with
                 | "?", _ -> true
                 | _, Some x -> x >= 0.22
                 | _, None -> refuse "%s line %d: size is not a number" file line
               in
               if issuer <> "?" && large then Hashtbl.replace issuers issuer ()
             | _ -> refuse "%s line %d: not a 24H event row" file line);
            go (line + 1)
        in
        go 2
      | _ -> refuse "%s: not a 27H event file" file)
  in
  issuers
;;

let levels = [ 0.01; 0.02; 0.04; 0.08; 0.129; 0.25 ]
let pct x = Printf.sprintf "%.1f%%" (100. *. x)

let show (c : S.count) =
  if c.least = c.most
  then string_of_int c.least
  else Printf.sprintf "%d to %d" c.least c.most
;;

let report o =
  let theirs = Option.map forced_issuers o.against in
  let p fmt = Printf.printf (fmt ^^ "\n") in
  List.iter
    (fun (at, (v : V.t)) ->
       let c = v.section
       and t = v.tally in
       p "== Public by %s, balances carried to %s" at v.on;
       p
         "Funds: %d narrow (%d of unknown family), %d broad or other, %d unclassified or \
          doubtful."
         c.narrow_funds
         c.unknown_family
         c.wide_funds
         c.unclassified_funds;
       p
         "Reports: %d read, %d not yet public, %d closed, %d replaced, %d doubtful, %d \
          with unreadable rows. %d filings the ledger could not place."
         t.reports
         t.not_public
         t.closed
         t.replaced
         t.doubtful
         t.incomplete
         t.unplaced;
       p
         "Holdings: %d delisted, %d with an identifier that can't be followed, %d \
          securities unresolved."
         t.gone
         t.unclear
         c.unresolved;
       p "";
       p "Issuers with at least this much in one family's narrow funds";
       List.iter (fun l -> p "  %6s  %s" (pct l) (show (S.issuers_above c l))) levels;
       p
         "24F's provisional gate, 100 issuers at 8%%: %s"
         (match V.gate v with
          | Clears -> "reached"
          | Fails -> "not reached, even with every unknown in its favour"
          | Open -> "open, it depends on the unknowns above");
       let o = S.overlap v.funds ~lookup:v.lookup in
       p "";
       p "Dependence";
       p "  %d narrow baskets are worth %.1f independent ones" o.baskets o.independent;
       p
         "  mean similarity %.2f inside a family, %.2f across families"
         o.same_family
         o.across;
       p
         "  issuers at 8%% come from %.1f independent families"
         (S.independent_families c 0.08);
       p "";
       p
         "Ownership needed at a 2%% daily flow, 0.8%% turnover, 200 bp a day, 30 bp \
          cost, three days";
       p
         "  impact earned  observations  to pay the cost  issuers  to be confirmed  \
          issuers";
       List.iter
         (fun (capture, n_eff) ->
            let a = S.wave24 ~capture ~n_eff in
            let cell x = if x > 1. then "impossible" else show (S.issuers_above c x) in
            p
              "  %-13s  %12.0f  %15s  %7s  %15s  %s"
              (if capture = 1. then "all" else "half")
              n_eff
              (pct (S.to_pay a))
              (cell (S.to_pay a))
              (pct (S.to_confirm a))
              (cell (S.to_confirm a)))
         [ 1., 400.; 1., 200.; 0.5, 400.; 0.5, 200. ];
       let level = S.to_confirm (S.wave24 ~capture:1. ~n_eff:400.) in
       p "";
       p
         "At %s ownership, a scheduled trade of %s of the position already gives 24H its \
          22%% of volume."
         (pct level)
         (pct (S.matching_trade ~turnover:0.008 ~level));
       (match theirs with
        | None -> ()
        | Some set ->
          p "";
          p "Beyond 24H: issuers here, and how many 24H already trades at 22%% of volume";
          List.iter
            (fun level ->
               let b = S.beyond c ~level ~theirs:(Hashtbl.mem set) in
               p "  at %6s  %d in both, %d only here" (pct level) b.shared b.only_here)
            [ level; S.to_confirm (S.wave24 ~capture:1. ~n_eff:200.) ]);
       p "")
    (views o)
;;

let events o =
  let out = need "--out" o.out in
  if Sys.file_exists out then refuse "%s already exists" out;
  let days, (_ : string) =
    Nport_io.with_file (need "--flow-days" o.flow_days) (fun next ->
      let rec go line acc =
        match next () with
        | None -> List.rev acc
        | Some "flow_day\tnext_session" when line = 1 -> go 2 acc
        | Some row ->
          (match String.split_on_char '\t' row with
           | [ day; session ] ->
             let date s =
               match Nport_io.guarded_date ~name:"flow day" ~line s with
               | Ok d -> d
               | Error () -> refuse "flow days line %d: not a date" line
             in
             let day = date day
             and session = date session in
             if session <= day then refuse "flow days line %d: session is not later" line;
             go (line + 1) ((day, session) :: acc)
           | _ -> refuse "flow days line %d: expected two dates" line)
      in
      go 1 [])
  in
  match views o with
  | [ (at, v) ] ->
    List.iter
      (fun (day, _) ->
         if day <= v.on
         then refuse "flow day %s is not after the ownership date %s" day v.on)
      days;
    let rows =
      S.event_rows
        v.section
        ~label:("flow-" ^ at)
        ~flow_days:(List.map fst days)
        ~next_session:(fun d -> List.assoc d days)
        ~flow:(0.005, 0.02)
        ~turnover:(0.003, 0.02)
        ~cost:(30., 45.)
        ~level:o.level
    in
    let w = Nport_io.create out in
    List.iter (Nport_io.write_line w) (S.event_header :: rows);
    ignore (Nport_io.finish w : string * int);
    Printf.printf
      "%d rows for %d assumed flow days. No flow was observed.\n"
      (List.length rows)
      (List.length days)
  | _ -> refuse "events takes one --at"
;;

let () =
  let none =
    { ledger = None
    ; refs = None
    ; at = []
    ; against = None
    ; flow_days = None
    ; out = None
    ; level = 0.
    ; count_age = V.count_age_limit
    }
  in
  try
    match List.tl (Array.to_list Sys.argv) with
    | "report" :: args when args <> [] -> report (parse none args)
    | "events" :: args when args <> [] -> events (parse none args)
    | [ "world"; dir ] -> So_world.write ~dir So_world.small
    | [ "world"; "--large"; dir ] -> So_world.write ~dir So_world.large
    | _ -> refuse "%s" usage
  with
  | Nport_io.Refused m | Sys_error m ->
    prerr_endline ("refused: " ^ m);
    exit 2
;;

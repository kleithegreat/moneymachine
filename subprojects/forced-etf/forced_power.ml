(* See forced_power.mli. *)

open Nport_io
module M = Forced_measure
module R = Nport_refs

type assumptions =
  { turnover_low : float
  ; turnover_high : float
  ; sigma_bp : float
  ; hold_days : float
  ; cost_bp : float
  ; z : float
  ; impact : float
  ; capture_all : float
  ; capture_half : float
  ; w_issuer : float
  ; w_day : float
  ; w_sector_day : float
  ; w_week : float
  ; w_batch : float
  ; max_unmeasured : float
  }

let wave24 =
  { turnover_low = 0.003
  ; turnover_high = 0.02
  ; sigma_bp = 200.
  ; hold_days = 1.
  ; cost_bp = 25.
  ; z = 3.41
  ; impact = 1.
  ; capture_all = 1.
  ; capture_half = 0.5
  ; w_issuer = 0.18
  ; w_day = 0.01
  ; w_sector_day = 0.04
  ; w_week = 0.003
  ; w_batch = 0.05
  ; max_unmeasured = 0.1
  }
;;

let hurdle a n_eff = a.cost_bp +. (a.z *. a.sigma_bp *. sqrt a.hold_days /. sqrt n_eff)

let required a ~capture ~n_eff =
  if n_eff <= 0.
  then infinity
  else (hurdle a n_eff /. (capture *. a.impact *. a.sigma_bp)) ** 2.
;;

type event =
  { trade_date : string
  ; issuer : string
  ; security : string
  ; sector : string option
  ; funds : string list
  ; lead_fund : string
  ; net : float
  ; gross : float
  ; sessions : int
  ; size_low : float
  ; size_high : float
  }

type tally =
  { events : event list
  ; unknown_size : int
  ; unknown_issuer : int
  }

let group key l =
  let tbl = Hashtbl.create 256 in
  List.iter
    (fun x ->
       let k = key x in
       Hashtbl.replace tbl k (x :: Option.value ~default:[] (Hashtbl.find_opt tbl k)))
    l;
  List.sort compare (Hashtbl.fold (fun k v acc -> (k, List.rev v) :: acc) tbl [])
;;

let count_max_age_days = 400

let outstanding shares_out ~actions ~at ~on ~units_on security =
  match R.shares_out shares_out ~at ~on security with
  | None -> None
  | Some (_, dated) when days_between dated on > count_max_age_days -> None
  | Some (n, dated) ->
    (match R.carry actions ~at ~from:dated ~until:units_on security n with
     | Carried { security = s; shares; _ } when s = security && shares > 0 -> Some shares
     | Carried _ | Gone | Unclear _ -> None)
;;

let events a ~securities ~shares_out ~actions ~at differences =
  let unknown_issuer = ref 0
  and unknown_size = Hashtbl.create 16 in
  let classes =
    List.filter_map
      (fun ((trade_date, security), l) ->
         let info = R.security securities ~at security in
         if info = None then incr unknown_issuer;
         let issuer =
           match info with
           | Some i -> i.issuer
           | None -> "security:" ^ security
         in
         let parts =
           List.map
             (fun (d : M.difference) ->
                Option.map
                  (fun n -> d, float d.traded /. float n)
                  (outstanding
                     shares_out
                     ~actions
                     ~at
                     ~on:trade_date
                     ~units_on:d.units_on
                     security))
             l
         in
         match parts with
         | _ when List.mem None parts ->
           Hashtbl.replace unknown_size (trade_date, issuer) ();
           None
         | _ ->
           let parts = List.filter_map Fun.id parts in
           let net = Float.abs (List.fold_left (fun s (_, x) -> s +. x) 0. parts)
           and gross = List.fold_left (fun s (_, x) -> s +. Float.abs x) 0. parts in
           let (lead : M.difference), _ =
             List.fold_left
               (fun m d -> if Float.abs (snd d) > Float.abs (snd m) then d else m)
               (List.hd parts)
               parts
           in
           let sessions =
             List.fold_left (fun m (d : M.difference) -> max m d.sessions) 1 l
           in
           Some
             { trade_date
             ; issuer
             ; security
             ; sector =
                 (match info with
                  | Some { sector = "?"; _ } | None -> None
                  | Some i -> Some i.sector)
             ; funds =
                 List.sort_uniq compare (List.map (fun (d : M.difference) -> d.series) l)
             ; lead_fund = lead.series
             ; net
             ; gross
             ; sessions
             ; size_low = net /. a.turnover_high /. float sessions
             ; size_high = net /. a.turnover_low
             })
      (group (fun (d : M.difference) -> d.trade_date, d.security) differences)
  in
  let events =
    List.map
      (fun (_, l) ->
         List.fold_left
           (fun m e ->
              if e.net > m.net
              then { e with funds = List.sort_uniq compare (m.funds @ e.funds) }
              else { m with funds = List.sort_uniq compare (m.funds @ e.funds) })
           (List.hd l)
           (List.tl l))
      (group (fun e -> e.trade_date, e.issuer) classes)
  in
  { events
  ; unknown_size =
      Hashtbl.length unknown_size
      - List.length
          (List.filter
             (fun e -> Hashtbl.mem unknown_size (e.trade_date, e.issuer))
             events)
  ; unknown_issuer = !unknown_issuer
  }
;;

let shocks events =
  let parent = Hashtbl.create 64 in
  let rec root x =
    match Hashtbl.find_opt parent x with
    | Some p when p <> x ->
      let r = root p in
      Hashtbl.replace parent x r;
      r
    | _ -> x
  in
  let join x y =
    let x = root x
    and y = root y in
    if x <> y then Hashtbl.replace parent (max x y) (min x y)
  in
  List.iter
    (fun e ->
       List.iter (fun f -> join (e.trade_date, List.hd e.funds) (e.trade_date, f)) e.funds)
    events;
  let ids = Hashtbl.create 16 in
  List.map
    (fun e ->
       let r = root (e.trade_date, List.hd e.funds) in
       let id =
         match Hashtbl.find_opt ids r with
         | Some i -> i
         | None ->
           let i = Hashtbl.length ids in
           Hashtbl.replace ids r i;
           i
       in
       e, id)
    events
;;

type clusters =
  | Lead_fund
  | Connected

let week d = (days_between "1970-01-05" d + 70_000) / 7

let n_eff a clusters events =
  let n = List.length events in
  if n = 0
  then 0.
  else (
    (* Mean number of other events with the same key; an event without a key has none. *)
    let others key =
      let l = List.filter_map key (shocks events) in
      List.fold_left
        (fun s (_, g) ->
           let c = List.length g in
           s +. float (c * (c - 1)))
        0.
        (group Fun.id l)
      /. float n
    in
    let divisor =
      1.
      +. (a.w_issuer *. others (fun (e, _) -> Some e.issuer))
      +. (a.w_day *. others (fun (e, _) -> Some e.trade_date))
      +. (a.w_sector_day
          *. others (fun (e, _) ->
            match e.sector, clusters with
            | Some s, _ -> Some (e.trade_date, s)
            | None, Connected -> Some (e.trade_date, "?")
            | None, Lead_fund -> None))
      +. (a.w_week *. others (fun (e, _) -> Some (week e.trade_date)))
      +. (a.w_batch
          *. others (fun (e, id) ->
            Some
              (match clusters with
               | Lead_fund -> e.trade_date ^ e.lead_fund
               | Connected -> string_of_int id)))
    in
    float n /. divisor)
;;

type cut =
  { floor : float
  ; count : int
  ; issuers : int
  ; dates : int
  ; eff_favourable : float
  ; eff_connected : float
  ; required_all : float
  ; required_half : float
  ; memo_all : bool
  ; memo_half : bool
  ; mean_all : bool
  }

let floors = [ 0.02; 0.05; 0.09; 0.13; 0.22; 0.37; 0.5; 0.75; 1.; 1.5; 2.; 4. ]

let cuts a events =
  List.map
    (fun floor ->
       let l = List.filter (fun e -> e.size_high >= floor) events in
       let count f = List.length (List.sort_uniq compare (List.map f l)) in
       let eff_favourable = n_eff a Lead_fund l in
       let required_all = required a ~capture:a.capture_all ~n_eff:eff_favourable
       and required_half = required a ~capture:a.capture_half ~n_eff:eff_favourable in
       let mean =
         List.fold_left (fun s e -> s +. sqrt e.size_high) 0. l
         /. float (max 1 (List.length l))
       in
       { floor
       ; count = List.length l
       ; issuers = count (fun e -> e.issuer)
       ; dates = count (fun e -> e.trade_date)
       ; eff_favourable
       ; eff_connected = n_eff a Connected l
       ; required_all
       ; required_half
       ; memo_all = floor >= required_all
       ; memo_half = floor >= required_half
       ; mean_all =
           l <> []
           && a.capture_all *. a.impact *. a.sigma_bp *. mean >= hurdle a eff_favourable
       })
    floors
;;

type scan =
  { sizes : int
  ; memo_at : (float * float) option
  ; mean_at : (float * float) option
  }

(* Adds events from the largest down and keeps, for each clustering key, the sum over groups of c (c - 1), so one pass
   gives {!n_eff} at every size. *)
let scan a events =
  let ordered = List.sort (fun x y -> compare y.size_high x.size_high) events in
  let key w name =
    let sizes = Hashtbl.create 256
    and pairs = ref 0 in
    ( (fun e ->
        Option.iter
          (fun k ->
             let c = Option.value ~default:0 (Hashtbl.find_opt sizes k) in
             Hashtbl.replace sizes k (c + 1);
             pairs := !pairs + (2 * c))
          (name e))
    , fun n -> w *. float !pairs /. float n )
  in
  let keys =
    [ key a.w_issuer (fun e -> Some e.issuer)
    ; key a.w_day (fun e -> Some e.trade_date)
    ; key a.w_sector_day (fun e -> Option.map (fun s -> e.trade_date ^ "\t" ^ s) e.sector)
    ; key a.w_week (fun e -> Some (string_of_int (week e.trade_date)))
    ; key a.w_batch (fun e -> Some (e.trade_date ^ e.lead_fund))
    ]
  in
  let better now eff = Option.fold ~none:true ~some:(fun (_, e) -> eff > e) now in
  let rec go r n roots = function
    | [] -> r
    | e :: rest ->
      List.iter (fun (add, _) -> add e) keys;
      let n = n + 1
      and roots = roots +. sqrt e.size_high in
      (match rest with
       | next :: _ when next.size_high = e.size_high -> go r n roots rest
       | _ ->
         let eff = float n /. List.fold_left (fun d (_, share) -> d +. share n) 1. keys in
         let memo = e.size_high >= required a ~capture:a.capture_all ~n_eff:eff
         and mean =
           a.capture_all *. a.impact *. a.sigma_bp *. (roots /. float n) >= hurdle a eff
         in
         go
           { sizes = r.sizes + 1
           ; memo_at =
               (if memo && better r.memo_at eff
                then Some (e.size_high, eff)
                else r.memo_at)
           ; mean_at =
               (if mean && better r.mean_at eff
                then Some (e.size_high, eff)
                else r.mean_at)
           }
           n
           roots
           rest)
  in
  go { sizes = 0; memo_at = None; mean_at = None } 0 0. ordered
;;

type outcome =
  | Impossible_under_favourable_assumptions
  | Insufficient_evidence of string list
  | Passes_this_gate of string list

type year =
  { year : string
  ; complete : bool
  ; tally : tally
  ; cuts : cut list
  ; scheduled : int
  ; unmeasured : int
  ; hidden : int
  }

(* The last reporting interval can end in February of the following year. *)
let complete ~at year =
  let feb = string_of_int (int_of_string year + 1) ^ "-02-28" in
  at >= end_of_day (add_days feb (Nport_ingest.public_delay_days + 1))
;;

let by_year a ~securities ~shares_out ~actions ~rules ~at (r : M.report) =
  let y d = String.sub d 0 4 in
  let notices =
    List.filter
      (fun (n : Forced_rules.notice) -> end_of_day n.trade_date <= at)
      (Forced_rules.in_force rules ~at)
  in
  (* Anchor to the observation clock even when an entire year's notices are missing. *)
  let previous = int_of_string (y (eastern_date at)) - 1 in
  let last = if complete ~at (string_of_int previous) then previous else previous - 1 in
  let years =
    List.sort_uniq
      compare
      (string_of_int last
       :: string_of_int (last - 1)
       :: List.map (fun (n : Forced_rules.notice) -> y n.trade_date) notices)
  in
  List.map
    (fun year ->
       let mine =
         List.filter (fun (d : M.difference) -> y d.trade_date = year) r.differences
       in
       let tally = events a ~securities ~shares_out ~actions ~at mine in
       let scheduled =
         List.filter (fun (n : Forced_rules.notice) -> y n.trade_date = year) notices
       in
       { year
       ; complete = complete ~at year
       ; tally
       ; cuts = cuts a tally.events
       ; scheduled = List.length scheduled
       ; unmeasured =
           List.length
             (List.filter
                (fun (n : Forced_rules.notice) ->
                   List.exists (fun (s, e, _) -> s = n.series && e = n.event) r.unmeasured)
                scheduled)
       ; hidden =
           List.length
             (List.filter
                (fun (n : Forced_rules.notice) ->
                   List.mem (n.series, n.event) r.spread_hidden)
                scheduled)
       })
    years
;;

let judge a years =
  let done_ = List.filter (fun y -> y.complete) years in
  match List.rev done_ with
  | last :: before :: _ when int_of_string last.year <> int_of_string before.year + 1 ->
    Insufficient_evidence [ "missing intervening year" ]
  | last :: before :: _ ->
    let of_last = scan a last.tally.events
    and of_before = scan a before.tally.events in
    let pass s = s.memo_at <> None in
    let kind s = pass s || s.mean_at <> None in
    let gaps y =
      let share n d = float n /. float (max 1 d) in
      let sized = List.length y.tally.events + y.tally.unknown_size in
      (if y.scheduled = 0
       then [ y.year ^ ": no scheduled events in supplied calendar" ]
       else if share y.unmeasured y.scheduled > a.max_unmeasured
       then
         [ Printf.sprintf
             "%s: %d of %d scheduled fund-events could not be measured"
             y.year
             y.unmeasured
             y.scheduled
         ]
       else [])
      @ (if share y.hidden y.scheduled > a.max_unmeasured
         then
           [ Printf.sprintf
               "%s: %d fund-events have no stated cap or share count, so purchases \
                spread over the fund are invisible"
               y.year
               y.hidden
           ]
         else [])
      @
      if share y.tally.unknown_size sized > a.max_unmeasured
      then
        [ Printf.sprintf
            "%s: %d of %d issuer-dates have no share count"
            y.year
            y.tally.unknown_size
            sized
        ]
      else []
    in
    let missing = gaps last @ gaps before in
    if missing <> []
    then Insufficient_evidence missing
    else if pass of_last && pass of_before
    then (
      let widest s = Option.fold ~none:0. ~some:snd s.memo_at in
      let few = Float.min (widest of_last) (widest of_before) in
      Passes_this_gate
        ((if few < 50.
          then
            [ Printf.sprintf
                "rests on %.0f effective observations: a few very large trades can pass \
                 this rule"
                few
            ]
          else [])
         @ [ "assumes every trade falls in one session at the lowest turnover"
           ; "says nothing about whether the rule predicts the trade beforehand"
           ; "no price, cost or fill was measured"
           ]))
    else if kind of_last && kind of_before
    then
      Insufficient_evidence
        [ "the memo's floor rule fails and the mean-impact reading of the same events \
           passes"
        ]
    else Impossible_under_favourable_assumptions
  | _ -> Insufficient_evidence [ "fewer than two complete years" ]
;;

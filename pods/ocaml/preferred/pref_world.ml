(* Planted universes over the real counter; see pref_world.mli. *)

open Pref_ledger
open Pref_screen
module E = Pref_economics

type universe =
  | One_series
  | Ex_dates
  | Permanent
  | Small_gaps
  | Illiquid
  | Tradable

let all = [ One_series; Ex_dates; Permanent; Small_gaps; Illiquid; Tradable ]

let name = function
  | One_series -> "one-series"
  | Ex_dates -> "ex-dates"
  | Permanent -> "permanent"
  | Small_gaps -> "small-gaps"
  | Illiquid -> "illiquid"
  | Tradable -> "tradable"
;;

let of_name s = List.find_opt (fun u -> name u = s) all
let issuers = 120
let hold = 3
let order = 5_000.
let participation = 0.05
let cost_low, cost_high = 40., 85.
let from = "2026-06-01"
let months = [ "2026-06-25"; "2026-07-20"; "2026-08-14"; "2026-09-08" ]
let sectors = [| "bank"; "insurer"; "reit"; "utility"; "energy"; "telecom" |]
let issuer i = Printf.sprintf "I%03d" i
let first i = issuer i ^ ".A"
let second i = issuer i ^ ".B"

(* Every third session of the third quarter: 20 entry dates. *)
let sessions =
  let closed = [ day "2026-07-03"; day "2026-09-07" ] in
  List.init 92 (fun k -> day "2026-07-01" + k)
  |> List.filter (fun d ->
    let w = Hl_flow_shock.weekday d in
    w <> 0 && w <> 6 && not (List.mem d closed))
;;

let blocks =
  List.filteri (fun k _ -> k mod hold = 0) sessions |> List.filteri (fun k _ -> k < 20)
;;

(* Ex-dates on a quarterly cycle, staggered by issuer. One precedes every block, so
   accrual is always known. *)
let ex_cycle offset =
  List.init 5 (fun k -> show_day (day "2026-03-03" + offset + (91 * k)))
;;

let failing i =
  let key = first i in
  let f = Pref_cases.fact from from ("series:" ^ key) in
  match i mod 5 with
  | 0 -> [ f "conversion" "convertible" ]
  | 1 -> [ f "dividends" "suspended" ]
  | 2 -> [ f "listing" "otc" ]
  | 3 -> [ Pref_cases.fact from "2026-06-20" ("series:" ^ key) "redemption" "full" ]
  | _ -> [ f "kind" "exchange_traded_debt" ]
;;

let ledger u =
  let series i key ex =
    Pref_cases.clean_series ~issuer:(issuer i) ~from ~ex key
    @ Pref_cases.refresh ~issuer:(issuer i) ~days:months key
  in
  let good i =
    let offset = i * 7 mod 76 in
    series i (first i) (ex_cycle offset)
    @
    match u with
    | One_series -> []
    | Ex_dates -> series i (second i) (ex_cycle (offset + 15))
    | Permanent | Small_gaps | Illiquid | Tradable ->
      series i (second i) (ex_cycle offset)
  in
  let bad i =
    let extra = failing i in
    let replaced f =
      List.exists (fun e -> e.entity = f.entity && e.field = f.field) extra
    in
    List.filter
      (fun f -> not (replaced f))
      (Pref_cases.clean_series ~issuer:(issuer i) ~from (first i))
    @ extra
  in
  List.concat
    (List.init (issuers + 40) (fun i ->
       Pref_cases.clean_issuer
         ~sector:sectors.(i mod Array.length sectors)
         ~from
         (issuer i)
       @ if i < issuers then good i else bad i))
;;

type market =
  { half_life : float
  ; dollars : float (** daily volume of the cheap leg *)
  ; gaps : float array (** by block, after accrual *)
  }

(* Deviations arrive in 26% of blocks, the memo's projected rate, and decay. *)
let market u i =
  let rng = Random.State.make [| 27; i |] in
  let between a b = a +. Random.State.float rng (b -. a) in
  let decaying half_life low high =
    let left = 1. -. E.recovered ~half_life ~hold:(float_of_int hold) in
    let g = ref 0. in
    Array.of_list
      (List.map
         (fun _ ->
            g := !g *. left;
            if Random.State.float rng 1. < 0.26 then g := Float.max !g (between low high);
            !g)
         blocks)
  in
  let liquid = 500_000. in
  match u with
  | One_series | Ex_dates ->
    { half_life = 5.; dollars = liquid; gaps = Array.make (List.length blocks) 0. }
  | Permanent ->
    { half_life = infinity
    ; dollars = liquid
    ; gaps = Array.make (List.length blocks) (between 150. 300.)
    }
  | Small_gaps -> { half_life = 5.; dollars = liquid; gaps = decaying 5. 50. 115. }
  | Illiquid -> { half_life = 3.; dollars = 20_000.; gaps = decaying 3. 250. 350. }
  | Tradable -> { half_life = 3.; dollars = liquid; gaps = decaying 3. 250. 350. }
;;

type event =
  { i : int
  ; block : int
  ; on : day
  ; gap : float (** after accrual *)
  ; quiet : bool
  }

(* Whether a series of gaps crosses the lowest cost at block [k]. *)
let fresh gaps k =
  let wide k = k >= 0 && Float.abs gaps.(k) >= cost_low in
  wide k && not (wide (k - 1))
;;

type run =
  { quoted_events : event list
  ; clean_events : event list
  ; run_slots : int
  ; first_count : Pref_screen.count
  }

let run u =
  let t = of_facts (ledger u) in
  let table = Array.init issuers (market u) in
  let dates = Array.of_list blocks in
  let has tier =
    Array.map
      (fun on ->
         let ps = pairs t provisional Any_par ~on tier in
         Array.init issuers (fun i -> List.mem (first i, second i) ps))
      dates
  in
  let ranked = has Equal_rank
  and quiet = has Quiet in
  let quoted_gaps i =
    Array.mapi
      (fun k on ->
         let accrued key = Option.value ~default:nan (accrued_bp t ~on key) in
         if ranked.(k).(i)
         then table.(i).gaps.(k) +. accrued (second i) -. accrued (first i)
         else 0.)
      dates
  in
  let collect gaps_of keep =
    List.concat
      (List.init issuers (fun i ->
         let gaps = gaps_of i in
         List.filter_map
           (fun k ->
              if fresh gaps k && keep k i
              then
                Some
                  { i
                  ; block = k
                  ; on = dates.(k)
                  ; gap = table.(i).gaps.(k)
                  ; quiet = quiet.(k).(i)
                  }
              else None)
           (List.init (Array.length dates) Fun.id)))
  in
  ( table
  , { quoted_events = collect quoted_gaps (fun k i -> ranked.(k).(i))
    ; clean_events = collect (fun i -> table.(i).gaps) (fun k i -> quiet.(k).(i))
    ; run_slots =
        Array.fold_left (Array.fold_left (fun n q -> if q then n + 1 else n)) 0 quiet
    ; first_count = count t provisional Any_par ~on:dates.(0)
    } )
;;

let recovery m e = e.gap *. E.recovered ~half_life:m.half_life ~hold:(float_of_int hold)

type study =
  { universe : universe
  ; blocks : int
  ; count : Pref_screen.count
  ; with_pair : int
  ; slots : int
  ; quoted : int
  ; screened : int
  ; closing : int
  ; paying : int
  ; tradable : int
  ; n_eff : float option
  ; n_eff_shared : float option
  }

let study u =
  let table, r = run u in
  let closing = List.filter (fun e -> recovery table.(e.i) e > 0.) r.clean_events in
  let paying = List.filter (fun e -> recovery table.(e.i) e > cost_low) closing in
  let tradable =
    List.filter (fun e -> order <= participation *. table.(e.i).dollars) paying
  in
  let n_eff shared_shock =
    match tradable with
    | [] -> None
    | _ ->
      let families =
        List.length (List.sort_uniq compare (List.map (fun e -> e.i) tradable))
      in
      let families = float_of_int families in
      Some
        (E.n_eff
           { (E.memo ~issuers:families) with
             per_issuer = float_of_int (List.length tradable) /. families
           ; sectors = float_of_int (Array.length sectors)
           ; shared_shock
           })
  in
  { universe = u
  ; blocks = List.length blocks
  ; count = r.first_count
  ; with_pair = (List.assoc Equal_rank r.first_count.siblings).issuers.low
  ; slots = r.run_slots
  ; quoted = List.length r.quoted_events
  ; screened = List.length r.clean_events
  ; closing = List.length closing
  ; paying = List.length paying
  ; tradable = List.length tradable
  ; n_eff = n_eff false
  ; n_eff_shared = n_eff true
  }
;;

let events_header =
  "event_id\thypothesis\tissuer_key\tfamily_key\tsector\tbatch_key\tknown_at\tentry_date\tevent_date\thold_sessions\tsize_over_volume_low\tsize_over_volume_high\tceiling_bp_low\tceiling_bp_high\tfill_low\tfill_high\tcost_bp_low\tcost_bp_high\texecutable\tsynthetic"
;;

let events u =
  let table, r = run u in
  let index = Array.of_list sessions in
  let row e =
    let m = table.(e.i) in
    let exit = index.((e.block * hold) + hold) in
    let best = recovery m e in
    let fill = Float.min 1. (participation *. m.dollars /. order) in
    let on = show_day e.on in
    String.concat
      "\t"
      [ Printf.sprintf "24B-%s-%s-%02d" (name u) (issuer e.i) e.block
      ; "24B"
      ; issuer e.i
      ; issuer e.i
      ; sectors.(e.i mod Array.length sectors)
      ; "block-" ^ on
      ; on ^ "T13:00:00Z"
      ; on
      ; show_day exit
      ; string_of_int hold
      ; "?"
      ; "?" (* The low end credits the cheap leg with half of the closing move. *)
      ; Printf.sprintf "%.1f" (best /. 2.)
      ; Printf.sprintf "%.1f" best
      ; Printf.sprintf "%.2f" fill
      ; Printf.sprintf "%.2f" fill
      ; Printf.sprintf "%.0f" cost_low
      ; Printf.sprintf "%.0f" cost_high
      ; "yes"
      ; "yes"
      ]
  in
  events_header :: List.map row r.quoted_events
;;

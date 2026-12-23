(* Wave 23N leakage attacks on the IBIT and F3 modules. Synthetic fixtures only.

   As in leakage_audit: [check] fails the suite; [gap] prints [GAP] while a defect
   reproduces and [fixed] once it does not. Only [check] affects the exit code, so an owner's fix never breaks
   integration. Findings and owners: wiki/systems/red-team-w23.md. *)

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let gap name reproduced =
  Printf.printf "%s %s\n" (if reproduced then "GAP  " else "fixed") name
;;

(* ---- 1. Receipt ties in the handoff's price tape (H-1 order: known, event, ...) ---- *)

module H = Hl_flow_shock
module Hd = Ibit_handoff
module R = Ibit_replay

let day_ms = 86_400_000

let days =
  [ H.days_of_civil 2026 6 9; H.days_of_civil 2026 6 10; H.days_of_civil 2026 6 11 ]
;;

(* 10:30 ET on the middle day: 16 minutes of history lie inside the session. *)
let t0 = (List.nth days 1 * day_ms) + (14 * 3_600_000) + 1_800_000

let iso t =
  let z = t / day_ms in
  let y, m, d = H.civil_of_days z in
  let r = t mod day_ms in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ"
    y
    m
    d
    (r / 3_600_000)
    (r / 60_000 mod 60)
    (r / 1000 mod 60)
    (r mod 1000)
;;

let file_of e = { R.kind = R.Fills; date = e / day_ms; hour = e mod day_ms / 3_600_000 }

let fill ~k ~e ~tid px =
  let leg side dir crossed =
    Printf.sprintf
      {|["0xu%d%b",{"coin":"BTC","px":"%.1f","sz":"0.1","side":"%s","time":%d,"dir":"%s","hash":"0xh","oid":%d,"crossed":%b,"tid":%d}]|}
      tid
      crossed
      px
      side
      e
      dir
      ((2 * tid) + if crossed then 1 else 0)
      crossed
      tid
  in
  ( file_of e
  , Printf.sprintf
      {|{"local_time":"%s","block_time":"%s","block_number":%d,"events":[%s,%s]}|}
      (iso k)
      (iso e)
      tid
      (leg "B" "Open Long" true)
      (leg "A" "Close Long" false) )
;;

let contents items =
  let tbl = Hashtbl.create 256 in
  List.iter
    (fun d ->
       for hour = 0 to 23 do
         List.iter
           (fun kind -> Hashtbl.replace tbl { R.kind; date = d; hour } [])
           [ R.Fills; R.Books ]
       done)
    days;
  List.iter (fun (f, l) -> Hashtbl.replace tbl f (l :: Hashtbl.find tbl f)) items;
  Hashtbl.fold
    (fun f ls acc -> (f, String.concat "" (List.rev_map (fun l -> l ^ "\n") ls)) :: acc)
    tbl
    []
;;

let run_handoff items =
  let c = contents items in
  let options =
    { Hd.coin = "BTC"
    ; lag_ms = 0
    ; documented = []
    ; reuse = []
    ; candidates = days
    ; code =
        { Ibit_manifest.rev = String.make 40 'a'; target = ".#mmpods"; dirty = false }
    ; license = "synthetic-test"
    }
  in
  match
    Hd.run options { Hd.files = List.map fst c; read = (fun f -> List.assoc f c) }
  with
  | Ok o -> o
  | Error e -> failwith (Hd.error_name e)
;;

(* Prints every 3 s at 100,000, then two blocks received in the same millisecond: event
   T-30 ms at 100,000 and event T-20 ms at 100,500. The later event is the price. *)
let test_receipt_ties () =
  let quiet =
    List.init 400 (fun i ->
      let e = t0 - 1_200_000 + (3_000 * i) in
      fill ~k:e ~e:(e - 40) ~tid:(1000 + i) (100_000. +. float_of_int (i mod 2)))
  in
  let first = fill ~k:t0 ~e:(t0 - 30) ~tid:1 100_000.
  and second = fill ~k:t0 ~e:(t0 - 20) ~tid:2 100_500. in
  let after = [ fill ~k:(t0 + 3_000) ~e:(t0 + 2_960) ~tid:3 100_000. ] in
  let grid o =
    match o.Hd.manifest with
    | Some m ->
      List.filter
        (fun row -> List.mem "b0_grid" row)
        (Ibit_manifest.rows m Ibit_manifest.Policies)
    | None -> failwith "no manifest"
  in
  let a = run_handoff (quiet @ [ first; second ] @ after)
  and b = run_handoff (quiet @ [ second; first ] @ after) in
  check "the fixture reaches the B0 grid" (grid a <> []);
  gap
    "handoff: line order, not event time, decides the price when receipts tie"
    (grid a <> grid b)
;;

(* ---- 2. F3: a certificate does not say when its returns end ---- *)

module F = F3_input
module S = F3_stress

let session = { F.year = 2025; month = 7; day = 23 }
let prior_close = { F.year = 2025; month = 7; day = 22 }

let checked =
  let d = Result.get_ok (F.decision_at_1525_et ~session ~prior_close) in
  let received = Some (d.at - 3600) in
  let rows =
    List.map
      (fun (e : F.roster_entry) ->
         { F.f_ticker = e.ticker
         ; f_issuer = e.issuer
         ; f_underlying = e.underlying
         ; f_lev = e.lev
         ; net_assets = 1.
         ; direct_equity = 0.
         ; swaps =
             [ { F.field =
                   (match e.issuer with
                    | Graniteshares -> Gs_daily_market_notional
                    | Direxion -> Nport_notional_amt)
               ; amount = e.lev
               }
             ]
         ; dating = F.Dated { as_of = prior_close; effective = session }
         ; received
         })
      F.frozen_roster
  and advs =
    List.map
      (fun u ->
         { F.adv_underlying = u
         ; adv = 1.
         ; adv_window_end = prior_close
         ; adv_received = received
         })
      F.roster_underlyings
  in
  match F.check d rows advs with
  | Ok c -> c
  | Error _ -> failwith "fixture roster refused"
;;

(* Entry is after the 15:45 observation, so [r_late] should end there. Nothing in the leg
   says where it ends: here it runs through 15:59, inside the holding period, and either
   winner can be certified by passing the outcome. *)
let test_f3_hindsight () =
  let certify r_x r_y =
    let up, down = if r_x > r_y then "TSLA", "COIN" else "COIN", "TSLA" in
    let leg u r = S.of_checked checked { F.leg_underlying = u; r_a = 0.; r_late = r } in
    S.certify
      (Some
         { S.selector = "picked after the fact"
         ; frozen = true
         ; comparisons = [ { S.above = up; below = down } ]
         ; positions =
             Some { S.naive_positions = [ down, 1 ]; structural_positions = [ up, 1 ] }
         })
      [ leg "TSLA" r_x; leg "COIN" r_y ]
  in
  let good c = c.S.execution = S.Executable && c.S.provenance = S.Checked in
  let a = certify 0.09 (-0.09)
  and b = certify (-0.09) 0.09 in
  let warned c =
    List.exists
      (fun n ->
         List.exists
           (fun w -> String.lowercase_ascii w = "late" || w = "return" || w = "returns")
           (String.split_on_char ' ' n))
      c.S.notes
  in
  gap
    "F3: a late return measured through the exit certifies either order as executable \
     [checked], unmarked"
    (good a && good b && not (warned a || warned b))
;;

let () =
  test_receipt_ties ();
  test_f3_hindsight ();
  if !failures > 0 then exit 1
;;

(* pods/ocaml/weather.ml - Wave 7 D: weather-only feasibility apparatus (synthetic).
   One synthetic station (KSYN), one observation day (D0), one horizon (same-day
   morning, window 05:00-11:00 LST, >=4h before an assumed 15:00 peak). Times are
   integer seconds after local-standard midnight of D0. No I/O except stdout.
   Assumptions and uncertainty, not verified against real feeds:
   - Revision order uses issuer sequence numbers within one station and target.
     Real AFD/NBM archives may need issue time plus correction tags instead.
   - Retracting a correction re-exposes the highest live earlier version. This is
     a policy choice.
   - A superseded revision that arrives late is logged as stale and never triggers
     a lock.
   - Bins, the 1e-3 floor, the 0.3 mechanical shift and the reader output are
     fixed synthetic constants. All gains below are constructed, not skill.
   - No market quote exists here. A deadline quote would be scored separately. *)

let deadline = 60
let floor_p = 1e-3
let nbins = 5
let bins = [| "<80"; "80-81"; "82-83"; "84-85"; ">=86" |]

let bin_of_temp t =
  if t < 80
  then 0
  else if t < 82
  then 1
  else if t < 84
  then 2
  else if t < 86
  then 3
  else 4
;;

let station = "KSYN"
and target = "D0"

let win_open = 18000
and win_close = 39600

type kind =
  | Original
  | Correction of string
  | Retraction of string

type packet =
  { pid : string
  ; station : string
  ; target : string
  ; seq : int
  ; kind : kind
  ; issue : int
  ; receipt : int
  ; clauses : string list
  }

type guidance =
  { gid : string
  ; cycle : int
  ; g_issue : int
  ; g_receipt : int
  ; probs : float array
  }

type call =
  { c_probs : float array
  ; cites : string list
  ; latency : int
  }

type resolution =
  { r_station : string
  ; r_target : string
  ; tmax : int
  ; state : string
  }

let pk pid station target seq kind issue receipt clauses =
  { pid; station; target; seq; kind; issue; receipt; clauses }
;;

let packets =
  [ pk
      "AFD-KSYN-D0-s1"
      station
      target
      1
      Original
      18900
      21600
      [ "Highs near guidance"; "Marine layer possible early" ]
  ; (* late original *)
    pk
      "AFD-KSYN-D0-s2"
      station
      target
      2
      (Correction "AFD-KSYN-D0-s1")
      19800
      19860
      [ "Marine layer slow to clear; highs 1-2F below guidance"
      ; "Breeze timing unchanged"
      ]
  ; pk "AFD-KOTH-D0-s1" "KOTH" target 1 Original 18500 18600 [ "Marine layer" ]
  ; (* wrong station *)
    pk "AFD-KSYN-D1-s1" station "D1" 1 Original 19000 19500 [ "Marine layer" ]
  ; (* wrong target *)
    pk "AFD-KSYN-D0-s3" station target 3 (Retraction "AFD-KSYN-D0-s2") 23400 23460 []
  ]
;;

let guid =
  [ { gid = "NBM-c00"
    ; cycle = 0
    ; g_issue = 3600
    ; g_receipt = 4000
    ; probs = [| 0.05; 0.15; 0.35; 0.30; 0.15 |]
    }
  ; { gid = "NBM-c04"
    ; cycle = 14400
    ; g_issue = 17000
    ; g_receipt = 19900
    ; (* delayed *)
      probs = [| 0.02; 0.08; 0.30; 0.40; 0.20 |]
    }
  ]
;;

let relevant p = p.station = station && p.target = target

let is_retraction p =
  match p.kind with
  | Retraction _ -> true
  | _ -> false
;;

let current ps t =
  let vs = List.filter (fun p -> relevant p && p.issue <= t && p.receipt <= t) ps in
  let dead =
    List.filter_map
      (fun p ->
         match p.kind with
         | Retraction id -> Some id
         | _ -> None)
      vs
  in
  let live =
    List.filter (fun p -> (not (is_retraction p)) && not (List.mem p.pid dead)) vs
  in
  List.fold_left
    (fun acc p ->
       match acc with
       | Some q when q.seq >= p.seq -> acc
       | _ -> Some p)
    None
    live
;;

let is_current ps p =
  match current ps p.receipt with
  | Some q -> q.pid = p.pid
  | None -> false
;;

let trigger ps =
  List.filter (fun p -> relevant p && p.receipt >= win_open && p.receipt <= win_close) ps
  |> List.sort (fun a b -> compare a.receipt b.receipt)
  |> List.find_opt (is_current ps)
;;

let stale ps =
  List.filter (fun p -> relevant p && (not (is_retraction p)) && not (is_current ps p)) ps
;;

let cites_of p = List.mapi (fun i _ -> p.pid ^ "#" ^ string_of_int i) p.clauses

let snapshot_guidance t gs =
  List.fold_left
    (fun acc g ->
       if g.g_receipt > t || g.cycle > g.g_issue || g.g_issue > g.g_receipt
       then acc
       else (
         match acc with
         | Some h when h.cycle >= g.cycle -> acc
         | _ -> Some g))
    None
    gs
;;

let contains s sub =
  let n = String.length s
  and m = String.length sub in
  let rec go i = i + m <= n && (String.sub s i m = sub || go (i + 1)) in
  go 0
;;

let has_flag cl =
  List.exists (fun c -> contains (String.lowercase_ascii c) "marine layer") cl
;;

let shift_down a f =
  let b = Array.copy a in
  for i = 1 to Array.length a - 1 do
    let m = f *. a.(i) in
    b.(i) <- b.(i) -. m;
    b.(i - 1) <- b.(i - 1) +. m
  done;
  b
;;

let valid v =
  Array.length v = nbins
  && Array.for_all (fun x -> Float.is_finite x && x >= 0.) v
  && Float.abs (Array.fold_left ( +. ) 0. v -. 1.) < 1e-6
;;

let floored v =
  let w = Array.map (fun x -> Float.max x floor_p) v in
  let s = Array.fold_left ( +. ) 0. w in
  Array.map (fun x -> x /. s) w
;;

let log_score v k = log v.(k)

let brier v k =
  let s = ref 0. in
  Array.iteri
    (fun i p ->
       let y = if i = k then 1. else 0. in
       s := !s +. ((p -. y) ** 2.))
    v;
  !s
;;

let accept snap_cites fallback c =
  if c.latency < 0
  then "invalid", fallback
  else if c.latency > deadline
  then "missed", fallback
  else if not (valid c.c_probs)
  then "invalid", fallback
  else if not (List.for_all (fun x -> List.mem x snap_cites) c.cites)
  then "bad-cite", fallback
  else "ok", floored c.c_probs
;;

let resolve_bin p r =
  if r.r_station = p.station && r.r_target = p.target && r.state = "final"
  then Some (bin_of_temp r.tmax)
  else None
;;

let () =
  let trig =
    match trigger packets with
    | Some p -> p
    | None -> failwith "no trigger"
  in
  assert (trig.pid = "AFD-KSYN-D0-s2");
  assert (trigger [ { trig with issue = trig.receipt + 1 } ] = None);
  let snap = trig.receipt
  and lock = trig.receipt + deadline in
  let late = List.find (fun p -> p.pid = "AFD-KSYN-D0-s1") packets in
  assert (late.receipt > snap && late.issue < trig.issue);
  assert (List.map (fun p -> p.pid) (stale packets) = [ "AFD-KSYN-D0-s1" ]);
  assert ((Option.get (current packets late.receipt)).pid = trig.pid);
  assert ((Option.get (current packets 30000)).pid = late.pid);
  (* after retraction *)
  let g = Option.get (snapshot_guidance snap guid) in
  assert (g.gid = "NBM-c00");
  (* delayed run excluded *)
  assert ((Option.get (snapshot_guidance lock guid)).gid = "NBM-c04");
  (* deadline would leak it *)
  let cites0 = cites_of trig in
  let log0 = trig.pid, snap, lock, g.gid, cites0 in
  let later =
    pk
      "AFD-KSYN-D0-s4"
      station
      target
      4
      (Correction "AFD-KSYN-D0-s1")
      26000
      26100
      [ "Clouds clear by noon" ]
  in
  let ps2 = later :: packets in
  let t2 = Option.get (trigger ps2) in
  let g2 = Option.get (snapshot_guidance t2.receipt guid) in
  assert ((t2.pid, t2.receipt, t2.receipt + deadline, g2.gid, cites_of t2) = log0);
  assert ((Option.get (current ps2 30000)).pid = later.pid);
  let prev =
    match current packets (snap - 1) with
    | Some p -> p.clauses
    | None -> []
  in
  let diff = List.filter (fun c -> not (List.mem c prev)) trig.clauses in
  assert (has_flag diff);
  assert (not (has_flag [ "Typical early-July pattern with seasonable highs" ]));
  (* placebo *)
  let nbm = floored g.probs in
  let mech = floored (if has_flag diff then shift_down g.probs 0.3 else g.probs) in
  let mk p c l = { c_probs = p; cites = c; latency = l } in
  let calls =
    [ "fixture", mk (shift_down mech 0.2) [ List.hd cites0 ] 42
    ; "early", mk g.probs [] (-1)
    ; "placebo", mk g.probs [] 30
    ; "missed", mk (shift_down mech 0.2) [ List.hd cites0 ] 75
    ; "neg-prob", mk [| 0.5; 0.6; 0.; 0.; -0.1 |] [] 10
    ; "short", mk [| 0.25; 0.25; 0.25; 0.25 |] [] 10
    ; "nan", mk [| nan; 0.25; 0.25; 0.25; 0.25 |] [] 10
    ; "sum.9", mk [| 0.1; 0.2; 0.3; 0.2; 0.1 |] [] 10
    ; "bad-cite", mk g.probs [ "AFD-KSYN-D0-s3#0" ] 10
    ; "echo", mk g.probs [] 5
    ]
  in
  let locked = List.map (fun (name, c) -> name, accept cites0 mech c) calls in
  let res = { r_station = station; r_target = target; tmax = 81; state = "final" } in
  let k = Option.get (resolve_bin trig res) in
  assert (resolve_bin trig { res with r_station = "KOTH" } = None);
  assert (resolve_bin trig { res with r_target = "D1" } = None);
  assert (resolve_bin trig { res with state = "disputed" } = None);
  (* Outcome-aware unit checks belong to the scorer only. *)
  let one i = Array.init nbins (fun j -> if j = i then 0.9 else 0.025) in
  assert (log_score (one k) k > log_score nbm k && brier (one k) k < brier nbm k);
  assert (log_score (one 4) k < log_score nbm k && brier (one 4) k > brier nbm k);
  Printf.printf
    "lock trig=%s snap=%d lock=%d guid=%s bin=%s stale=1 wrong-st/tg=2\n"
    trig.pid
    snap
    lock
    g.gid
    bins.(k);
  let fallbacks = ref 0 in
  let r =
    List.map
      (fun (name, (st, v)) ->
         if st <> "ok" then incr fallbacks;
         let dn = log_score v k -. log_score nbm k
         and dm = log_score v k -. log_score mech k in
         let bn = brier v k -. brier nbm k in
         Printf.printf
           "%-9s %-8s dlog_nbm=%+.4f dlog_mech=%+.4f dbrier_nbm=%+.4f\n"
           name
           st
           dn
           dm
           bn;
         name, (st, dn, dm, bn))
      locked
  in
  let get n = List.assoc n r
  and eps = 1e-12 in
  let st, dn, dm, bn = get "fixture" in
  assert (st = "ok" && dn > 0. && dm > 0. && bn < 0.);
  let st, dn, _, _ = get "placebo" in
  assert (st = "ok" && Float.abs dn < eps);
  let st, _, dm, _ = get "missed" in
  assert (st = "missed" && Float.abs dm < eps);
  List.iter
    (fun n ->
       let st, _, dm, _ = get n in
       assert (st = "invalid" && Float.abs dm < eps))
    [ "early"; "neg-prob"; "short"; "nan"; "sum.9" ];
  let st, _, _, _ = get "bad-cite" in
  assert (st = "bad-cite");
  let _, dn, _, _ = get "echo" in
  assert (Float.abs dn < eps);
  Printf.printf
    "fallbacks=%d/%d kept in summary; 1 synthetic station-day; diagnostic only, no skill \
     inference\n"
    !fallbacks
    (List.length calls)
;;

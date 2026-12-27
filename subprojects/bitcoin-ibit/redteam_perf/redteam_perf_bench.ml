(* Wave 23P scaling measurements, one workload and size per process:
   [redteam_perf_bench match|diff|conflicts|grid N]. Synthetic only; results in
   wiki/systems/red-team-w23.md. *)

module H = Hl_flow_shock
module M = Ibit_match
module A = Ibit_admit

let time f =
  let t = Unix.gettimeofday () in
  let r = f () in
  r, Unix.gettimeofday () -. t
;;

let day = H.days_of_civil 2026 6 10

let tape =
  let lo, hi = M.required_span day in
  let ticks =
    List.init
      ((hi - lo) / 500)
      (fun i ->
         { M.tk = lo + (500 * i)
         ; px = 100_000. +. float_of_int (i * 7919 mod 101)
         ; usd = 40_000.
         ; aggr = (if i * 31 mod 7 < 4 then 1 else -1)
         })
  in
  match M.tape ~lo ~hi ticks with
  | Ok t -> t
  | Error e -> failwith (M.tape_error_name e)
;;

let five px0 step usd =
  Array.init 5 (fun i ->
    let lpx = px0 +. (float_of_int i *. step) in
    { M.lpx; lsz = Float.round (usd /. 5. /. lpx *. 1e5) /. 1e5 })
;;

(* [n] replenished checks spread over 137 days around the session. *)
let replenished n =
  let span = 137 * 86_400_000 in
  let start = (day * 86_400_000) - (span / 2) in
  List.init n (fun i ->
    let u = start + (span / n * i) in
    { M.sid = i
    ; u
    ; d = u + 11_000
    ; ssign = A.Up
    ; flow_usd = 4e6
    ; ratio = 20.
    ; opp_prior = five 100_001. 1. 1e6
    ; opp_now = five 100_002. 1. 9e5
    ; fresh = true
    ; aligned = true
    })
;;

let () =
  let n = int_of_string Sys.argv.(2) in
  let out name s = Printf.printf "%-10s n=%7d %9.3f s\n" name n s in
  match Sys.argv.(1) with
  | "match" ->
    let r = replenished n in
    let own = List.filter (fun (x : M.structural) -> x.d / 86_400_000 = day) r in
    let run r () = M.match_session M.registered tape ~day ~s:[] ~b0:[] ~b1:[] ~r in
    let a, all = time (run r) in
    let b, one = time (run own) in
    out "all-days" all;
    out "own-day" one;
    if a <> b then failwith "filtering changed the match"
  | "diff" ->
    (* The handoff's shadow comparison, as written there. *)
    let l = List.init n (fun i -> i * 1000, i mod 3 = 0) in
    let missing a b = List.length (List.filter (fun x -> not (List.mem x b)) a) in
    let k = List.init n (fun i -> i * 1000, i mod 3 = 0) in
    let _, s = time (fun () -> missing l k + missing k l) in
    out "diff" s;
    let hashed a b =
      let known = Hashtbl.create 1024 in
      List.iter (fun x -> Hashtbl.replace known x ()) b;
      List.length (List.filter (fun x -> not (Hashtbl.mem known x)) a)
    in
    let _, s = time (fun () -> hashed l k + hashed k l) in
    out "diff hashed" s
  | "conflicts" ->
    (* A retransmitted trade whose price changed, once per second. *)
    let t0 = (day * 86_400_000) + 50_000_000 in
    let trade i px =
      H.Trade
        { coin = "BTC"
        ; px
        ; sz = 0.01
        ; aggressor = H.Buy
        ; event_ms = t0 + (i * 1000)
        ; receipt_ms = Some (t0 + (i * 1000) + 40)
        ; tid = i
        ; tsource = H.Archive_fills
        }
    in
    let rs =
      List.concat (List.init n (fun i -> [ trade i 100_000.; trade i 100_001. ]))
    in
    let d = H.detector Ibit_replay.h1_config in
    let _, s = time (fun () -> List.iter (fun r -> ignore (H.step d r)) rs) in
    out "conflicts" s
  | "grid" ->
    let _, s = time (fun () -> M.grid M.B0 tape ~day) in
    out "grid-b0" s;
    let _, s = time (fun () -> M.grid M.B1 tape ~day) in
    out "grid-b1" s
  | w -> failwith w
;;

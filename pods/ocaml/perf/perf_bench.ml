(* 21E scale bench: one measurement per process, so top_heap belongs to that size alone.

   perf_bench.exe WORKLOAD N

   prints: WORKLOAD N seconds top_heap_MB note digest. Synthetic inputs only (Perf_gen);
   the digest is of the workload's output, so repeated runs can be compared. Run a
   doubling series from a shell loop; nothing here asserts. *)

module H = Hl_flow_shock
module G = Perf_gen
module W = Exact_window

let digest s = String.sub (Digest.to_hex (Digest.string s)) 0 12

let busy ?(block_ms = 100) ?(per_block = 2) hours =
  { G.hours; block_ms; per_block; seed = 1 }
;;

(* Detector over a busy stream: per-record [step], then [finish]. *)
let detector ?(cfg = Ibit_replay.h1_config) recs =
  let d = H.detector cfg in
  let shocks = List.filter_map (H.step d) recs in
  let last = Option.to_list (H.finish d) in
  let t = H.dtally d in
  ( Printf.sprintf
      "groups=%d trades=%d ids=%d candidates=%d shocks=%d"
      t.groups
      t.trades
      (H.identities d)
      t.candidates
      (List.length (shocks @ last))
  , Printf.sprintf
      "%d %d %d %d %d"
      (List.length (shocks @ last))
      t.groups
      t.trades
      t.candidates
      (H.identities d) )
;;

(* The window-sum maintenance alone, on the detector's own entry schedule: one entry per
   trade at its group's known time, evicted at [k - 60 s], total read after each group. *)
let window_entries recs =
  let groups = Hashtbl.create 1024 in
  let order = ref [] in
  List.iter
    (function
      | H.Trade tr ->
        let k = Option.get tr.receipt_ms in
        let v = (if tr.aggressor = H.Buy then 1. else -1.) *. tr.px *. tr.sz in
        (match Hashtbl.find_opt groups k with
         | Some l -> Hashtbl.replace groups k (v :: l)
         | None ->
           order := k :: !order;
           Hashtbl.replace groups k [ v ])
      | H.Book _ -> ())
    recs;
  List.rev_map (fun k -> k, List.rev (Hashtbl.find groups k)) !order
;;

let window_refold groups =
  let q = Queue.create () in
  let acc = Buffer.create 1024 in
  List.iter
    (fun (k, vs) ->
       while (not (Queue.is_empty q)) && fst (Queue.peek q) <= k - 60_000 do
         ignore (Queue.take q)
       done;
       List.iter (fun v -> Queue.add (k, v) q) vs;
       let s = W.pr19_fsum (Queue.fold (fun l (_, v) -> v :: l) [] q |> List.rev) in
       Buffer.add_string acc (Printf.sprintf "%h;" s))
    groups;
  "", Buffer.contents acc
;;

let window_incremental groups =
  let q = Queue.create () in
  let w = W.create () in
  let acc = Buffer.create 1024 in
  let maxp = ref 0 in
  List.iter
    (fun (k, vs) ->
       while (not (Queue.is_empty q)) && fst (Queue.peek q) <= k - 60_000 do
         W.remove w (snd (Queue.take q))
       done;
       List.iter
         (fun v ->
            Queue.add (k, v) q;
            W.add w v)
         vs;
       maxp := max !maxp (W.partials w);
       Buffer.add_string acc (Printf.sprintf "%h;" (W.total w)))
    groups;
  Printf.sprintf "max_partials=%d" !maxp, Buffer.contents acc
;;

(* Both sums on the same states: groups whose totals differ bitwise, and whether any such
   pair straddles the $3M gate or zero. *)
let window_compare groups =
  let q = Queue.create () in
  let w = W.create () in
  let differ = ref 0
  and straddle = ref 0 in
  List.iter
    (fun (k, vs) ->
       while (not (Queue.is_empty q)) && fst (Queue.peek q) <= k - 60_000 do
         W.remove w (snd (Queue.take q))
       done;
       List.iter
         (fun v ->
            Queue.add (k, v) q;
            W.add w v)
         vs;
       let a = W.total w
       and b = W.pr19_fsum (Queue.fold (fun l (_, v) -> v :: l) [] q |> List.rev) in
       if Int64.bits_of_float a <> Int64.bits_of_float b
       then (
         incr differ;
         let side x = Float.abs x >= 3e6, x > 0., x = 0. in
         if side a <> side b then incr straddle))
    groups;
  ( Printf.sprintf "groups=%d differ=%d straddle=%d" (List.length groups) !differ !straddle
  , Printf.sprintf "%d %d" !differ !straddle )
;;

let replay_stream lines =
  let t = Ibit_replay.create () in
  List.iter
    (fun (f, l) ->
       match Ibit_replay.push t f l with
       | Ok () -> ()
       | Error e -> failwith (Ibit_replay.error_name e))
    lines;
  match Ibit_replay.finish t with
  | Error e -> failwith (Ibit_replay.error_name e)
  | Ok r ->
    let trig =
      List.fold_left
        (fun a (d : Ibit_replay.day) -> a + List.length d.registered)
        0
        r.days
    in
    ( Printf.sprintf
        "max_buffered=%d signals=%d triggers=%d valid=%b"
        r.max_buffered
        (List.length r.signals)
        trig
        (r.validity = Ok ())
    , Printf.sprintf "%d %d %d" r.max_buffered (List.length r.signals) trig )
;;

(* The busy stream never crosses the $3M flow gate, so it never reaches the book check.
   This variant adds a same-side burst (4 x $25M, alternating sides; the gate also needs flow at least 16 times the
   opposite depth) to the fills group
   every two minutes, so candidates and the depletion check run on the following books. *)
let shocky_records per_block =
  let extra = ref 0 in
  G.busy_items (busy ~per_block 1.)
  |> List.concat_map (function
    | G.Fills (t0 :: _ as ts) when (t0.H.event_ms - G.t0) mod 120_000 = 0 ->
      let k = (t0.event_ms - G.t0) / 120_000 in
      let burst =
        List.init 4 (fun _ ->
          incr extra;
          { t0 with
            H.tid = 100_000_000 + !extra
          ; sz = 2.5e7 /. t0.px
          ; aggressor = (if k mod 2 = 0 then H.Buy else H.Sell)
          })
      in
      List.map (fun t -> H.Trade t) (ts @ burst)
    | G.Fills ts -> List.map (fun t -> H.Trade t) ts
    | G.Bk bk -> [ H.Book bk ])
  |> H.order_by_known ~lag_ms:0
;;

(* Live heap of the replay state alone: compact every [every] lines and record live
   words. The input list is live throughout, so differences between samples are state. *)
let replay_live lines =
  let every = max 1 (List.length lines / 8) in
  let t = Ibit_replay.create () in
  let live () =
    Gc.compact ();
    float_of_int ((Gc.stat ()).live_words * (Sys.word_size / 8)) /. 1048576.
  in
  let base = live () in
  let samples = ref [] in
  List.iteri
    (fun i (f, l) ->
       (match Ibit_replay.push t f l with
        | Ok () -> ()
        | Error e -> failwith (Ibit_replay.error_name e));
       if (i + 1) mod every = 0 then samples := (live () -. base) :: !samples)
    lines;
  let s = List.rev_map (Printf.sprintf "%.0f") !samples |> String.concat "," in
  Printf.sprintf "input_live_MB=%.0f state_live_MB=%s" base s, s
;;

(* PR 22 F3 stress: n synthetic underlyings (one +2 fund each, $100M AUM, $1B ADV) and
   every ordered comparison i above j for i < j, so n(n-1)/2 comparisons, then certify. *)
let f3_legs n =
  let st = Random.State.make [| 21_005; 17 |] in
  List.init n (fun i ->
    let u = Printf.sprintf "U%04d" i in
    let t = u ^ "X" in
    F3_stress.synthetic
      ~underlying:u
      ~adv:1e9
      ~r_a:0.
      ~r_late:(Random.State.float st 2e-3 -. 1e-3)
      ~innov:[ t, { F3_reset.dm = 0.; df = Random.State.float st 2e6 -. 1e6; dk = 0. } ]
      [ { F3_reset.ticker = t; lev = 2.; a0 = 1e8; beta0 = 2. } ])
;;

let f3_selection n =
  { F3_stress.selector = "bench"
  ; frozen = true
  ; positions = None
  ; comparisons =
      List.concat
        (List.init n (fun i ->
           List.init
             (n - i - 1)
             (fun k ->
                { F3_stress.above = Printf.sprintf "U%04d" i
                ; below = Printf.sprintf "U%04d" (i + k + 1)
                })))
  }
;;

let f3 (sel, legs) =
  let c = F3_stress.certify (Some sel) legs in
  let ev =
    match c.status with
    | F3_stress.Evaluated os -> List.length os
    | _ -> -1
  in
  ( Printf.sprintf
      "comparisons=%d evaluated=%d disagreements=%d"
      (List.length sel.comparisons)
      ev
      (F3_stress.rank_disagreements c)
  , F3_stress.certificate_execution_to_tsv c ^ string_of_int ev )
;;

(* n reconciled trades (two legs each), one per 100 ms from day0, both signs. *)
let witness_legs n =
  let st = Random.State.make [| 21_005; 7 |] in
  List.concat
    (List.init n (fun i ->
       let ms = G.t0 + (i * 100) in
       let day = ms / G.day_ms in
       let buy = Random.State.bool st in
       let tside, tdir, mside, mdir =
         if buy
         then "B", "Open Long", "A", "Close Long"
         else "A", "Open Short", "B", "Close Short"
       in
       let base =
         { Ibit_witness.coin = "BTC"
         ; user = "0xtaker"
         ; oid = string_of_int ((2 * i) + 1)
         ; block_number = string_of_int (1000 + i)
         ; block_time = Printf.sprintf "bt%d" i
         ; side = tside
         ; dir = tdir
         ; crossed = true
         ; px = "100000.5"
         ; sz = "0.01"
         ; time = string_of_int ms
         ; tid = string_of_int (7000 + i)
         ; hash = Printf.sprintf "0xh%d" i
         ; receipt_ms = Some (ms + 40)
         ; source = { date = Printf.sprintf "%08d" day; hour = 0; line = i; pos = 0 }
         }
       in
       [ base
       ; { base with
           user = "0xmaker"
         ; oid = string_of_int ((2 * i) + 2)
         ; side = mside
         ; dir = mdir
         ; crossed = false
         ; source = { base.source with pos = 1 }
         }
       ]))
;;

let witness legs =
  match Ibit_witness.run Ibit_witness.h1_config legs with
  | Error e -> failwith (Ibit_witness.error_name e)
  | Ok r ->
    let s = Format.asprintf "%d" (List.length r.matches) in
    "matches=" ^ s, s
;;

(* n structural pairs over 137 session days (29 weeks), one control column. *)
let pairs n =
  let st = Random.State.make [| 21_005; 11 |] in
  let days = Array.init 137 (fun i -> G.day0 + (i * 7 / 5)) in
  List.init n (fun i ->
    let pday = days.(i mod 137) in
    { Ibit_infer.d = Random.State.float st 20. -. 8.
    ; dx = [| Random.State.float st 2. -. 1. |]
    ; pday
    ; pweek = Ibit_infer.week_of_day pday
    ; pera = (if pday < H.days_of_civil 2026 6 16 then Ibit_infer.Fast else Slow)
    })
;;

let infer ps =
  match Ibit_infer.week_sign_flip ps, Ibit_infer.wild_bootstrap ps with
  | Ok f, Ok w -> "", Printf.sprintf "%h %h %h" f.p w.p_wild w.week_t.p
  | Error e, _ | _, Error e -> failwith (Ibit_infer.failure_to_string e)
;;

(* One ET session's tape with [n] ticks per second, then both grids. *)
let match_tape n =
  let day = H.days_of_civil 2026 7 7 in
  let lo, hi = Ibit_match.required_span day in
  let st = Random.State.make [| 21_005; 13 |] in
  let px = ref 100_000. in
  let step = 1000 / n in
  let rec go t acc =
    if t > hi
    then List.rev acc
    else (
      px := !px *. (1. +. (Random.State.float st 2e-4 -. 1e-4));
      let tk =
        { Ibit_match.tk = t
        ; px = !px
        ; usd = 1. +. Random.State.float st 400_000.
        ; aggr = (if Random.State.bool st then 1 else -1)
        }
      in
      go (t + step) (tk :: acc))
  in
  match Ibit_match.tape ~lo ~hi (go lo []) with
  | Error e -> failwith (Ibit_match.tape_error_name e)
  | Ok tp -> day, tp
;;

let grids (day, tp) =
  let count c =
    match Ibit_match.grid c tp ~day with
    | Ok (pts, _) -> List.length pts
    | Error _ -> failwith "tape short"
  in
  let a = count Ibit_match.B0
  and b = count Ibit_match.B1 in
  Printf.sprintf "b0=%d b1=%d" a b, Printf.sprintf "%d %d" a b
;;

let run name n =
  match name with
  | "detector_hours" ->
    let recs = G.busy_records (busy (float_of_int n)) in
    fun () -> detector recs
  | "detector_shocky" ->
    let recs = shocky_records n in
    fun () -> detector recs
  | "detector_shocky_shadow" ->
    (* the shadow trace's 60 s cooldown: a candidate after nearly every burst *)
    let recs = shocky_records n in
    fun () -> detector ~cfg:Ibit_replay.shadow_config recs
  | "detector_density" ->
    let recs = G.busy_records (busy ~per_block:n 1.) in
    fun () -> detector recs
  | "window_refold" ->
    let g = window_entries (G.busy_records (busy ~per_block:n 1.)) in
    fun () -> window_refold g
  | "window_incremental" ->
    let g = window_entries (G.busy_records (busy ~per_block:n 1.)) in
    fun () -> window_incremental g
  | "window_compare" ->
    let g = window_entries (G.busy_records (busy ~per_block:n 1.)) in
    fun () -> window_compare g
  | "lines_only" ->
    (* baseline: input heap of replay_hours with no replay *)
    let lines = G.busy_lines (busy (float_of_int n)) in
    fun () ->
      let k = List.length lines in
      Printf.sprintf "lines=%d" k, string_of_int k
  | "records_only" ->
    (* baseline: input heap of detector_hours with no detector *)
    let recs = G.busy_records (busy (float_of_int n)) in
    fun () ->
      let k = List.length recs in
      Printf.sprintf "records=%d" k, string_of_int k
  | "f3_stress" ->
    let x = f3_selection n, f3_legs n in
    fun () -> f3 x
  | "replay_live" ->
    let lines = G.busy_lines (busy (float_of_int n)) in
    fun () -> replay_live lines
  | "replay_hours" ->
    let lines = G.busy_lines (busy (float_of_int n)) in
    fun () -> replay_stream lines
  | "witness" ->
    let legs = witness_legs n in
    fun () -> witness legs
  | "infer" ->
    let ps = pairs n in
    fun () -> infer ps
  | "match_grid" ->
    let tp = match_tape n in
    fun () -> grids tp
  | _ -> failwith ("unknown workload " ^ name)
;;

let () =
  match Sys.argv with
  | [| _; name; n |] ->
    let n = int_of_string n in
    let f = run name n in
    Gc.compact ();
    let t = Unix.gettimeofday () in
    let note, out = f () in
    let dt = Unix.gettimeofday () -. t in
    let top = (Gc.quick_stat ()).top_heap_words * (Sys.word_size / 8) in
    Printf.printf
      "%s %d %.3f %.0f %s %s\n%!"
      name
      n
      dt
      (float_of_int top /. 1048576.)
      note
      (digest out)
  | _ -> prerr_endline "usage: perf_bench.exe WORKLOAD N"
;;

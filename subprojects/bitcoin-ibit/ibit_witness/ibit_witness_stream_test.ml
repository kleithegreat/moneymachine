(* The bounded witness against its in-memory reference on generated leg streams: hostile
   mixtures with copies far from their originals, tiny spill sizes and fan-ins, shuffled
   input, refusals, skewed groups, restart, and planted cases that only global
   reconciliation can see. Every leg is synthetic. *)

module W = Ibit_witness
module S = Ibit_witness_stream
module G = Ibit_witness_gen
module Sp = Ibit_spill

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let day_ms = 86_400_000

let with_store ?durable f =
  let dir = Filename.temp_dir "ibit_witness" "" in
  let r = f (Sp.Store.create ?durable dir) in
  Array.iter (fun n -> Sys.remove (Filename.concat dir n)) (Sys.readdir dir);
  Sys.rmdir dir;
  r
;;

let stream ?(spill = 5) ?(fan_in = 2) config legs =
  with_store (fun store ->
    let w = S.create ~spill ~fan_in store config in
    List.iter (S.add w) legs;
    S.finish w)
;;

let reference config legs = Result.map S.summarize (W.run config legs)

let summary ?spill ?fan_in config legs =
  Result.map fst (stream ?spill ?fan_in config legs)
;;

let shuffle st l =
  List.map (fun x -> Random.State.bits st, x) l |> List.sort compare |> List.map snd
;;

let config_for trades = { W.h1_config with documented = G.documented ~trades }

let hostile seed trades =
  G.list ~far:(seed mod 2 = 0) ~days:(1 + (seed mod 9)) G.hostile ~seed ~trades
;;

(* Kinds that the hostile profile must have planted somewhere, or the comparison would
   prove little. *)
let expected_kinds =
  [ "content_conflict"
  ; "malformed"
  ; "missing_leg"
  ; "never_known"
  ; "pair_block"
  ; "pair_price"
  ; "pair_same_oid"
  ; "pair_same_side"
  ; "pair_size"
  ; "repeat_across_lines"
  ; "repeat_within_line"
  ; "repeated_order_pair"
  ; "side_disagreement"
  ]
;;

let test_hostile () =
  let seen = Hashtbl.create 16 in
  let explained = ref 0 in
  let reuse = ref 0 in
  let across = ref 0 in
  let bad = ref 0 in
  for seed = 1 to 50 do
    let trades = 30 + (seed * 3) in
    let legs = hostile seed trades in
    let config = config_for (2 * trades) in
    let want = reference config legs in
    (match want with
     | Ok s ->
       List.iter (fun (k, _) -> Hashtbl.replace seen k ()) s.discrepancies;
       explained := !explained + s.explained_retransmissions;
       reuse := !reuse + s.tid_reuse;
       across := !across + s.order_pairs_across_blocks
     | Error _ -> ());
    for spill = 1 to 7 do
      let fan_in = 2 + ((seed + spill) mod 4) in
      if summary ~spill ~fan_in config legs <> want then incr bad
    done;
    if summary ~spill:100_000 config legs <> want then incr bad
  done;
  check "50 hostile streams, spill sizes 1-7 and unspilled: summaries equal" (!bad = 0);
  let missing = List.filter (fun k -> not (Hashtbl.mem seen k)) expected_kinds in
  check
    ("the streams planted every discrepancy kind " ^ String.concat "," missing)
    (missing = []);
  check
    (Printf.sprintf
       "and %d explained retransmissions, %d reused tids, %d order pairs across blocks"
       !explained
       !reuse
       !across)
    (!explained >= 10 && !reuse >= 10 && !across >= 10)
;;

let test_order () =
  let st = Random.State.make [| 23; 5 |] in
  let ok = ref true in
  let examples = ref true in
  for seed = 200 to 215 do
    let legs = hostile seed 90 in
    let config = config_for 200 in
    let full spill legs = Result.get_ok (stream ~spill config legs) in
    let s1, e1 = full 3 legs in
    let s2, _ = full 6 (shuffle st legs) in
    let s3, e3 = full 50_000 legs in
    if s1 <> s2 || s1 <> s3 then ok := false;
    if e1 <> e3 then examples := false
  done;
  check "the order in which legs are added changes nothing" !ok;
  check "listed examples do not depend on the spill settings" !examples
;;

(* ---- Planted global cases ---- *)

let base = List.nth (G.list G.clean ~seed:3 ~trades:1)
let taker = base 0
let maker = base 1

let move ?tid ~day ~line ~shift (l : W.leg) =
  let y, m, d = Hl_flow_shock.civil_of_days day in
  { l with
    time = string_of_int ((day * day_ms) + shift)
  ; tid = Option.value ~default:l.tid tid
  ; receipt_ms = Some ((day * day_ms) + shift + 200)
  ; source = { l.source with date = Printf.sprintf "%04d%02d%02d" y m d; hour = 0; line }
  }
;;

let june = W.days_of_civil 2026 6 1
let loose = { W.min_matches = 1; min_dates = 1; min_per_sign = 0; both_eras = false }

let config =
  { W.h1_config with criteria = { loose with min_matches = 0; min_per_sign = 0 } }
;;

(* A clean filler trade per day, so that spill runs separate the planted legs. *)
let filler =
  List.concat
    (List.init 150 (fun i ->
       let f (l : W.leg) =
         { (move ~tid:(string_of_int (5_000 + i)) ~day:(june + i) ~line:0 ~shift:1000 l) with
           oid = string_of_int ((2 * i) + if l.crossed then 1 else 2)
         ; block_number = string_of_int (9_000 + i)
         }
       in
       [ f taker; f maker ]))
;;

let planted extra =
  let legs = filler @ extra in
  let want = reference config legs in
  let got = summary ~spill:4 ~fan_in:3 config legs in
  Result.get_ok got, got = want
;;

let count k (s : S.summary) = Option.value ~default:0 (List.assoc_opt k s.discrepancies)

let test_global () =
  let day = june + 5 in
  let at ?tid ~line ~shift l = move ?tid ~day ~line ~shift l in
  let clean = [ at ~line:7 ~shift:5000 taker; at ~line:7 ~shift:5000 maker ] in
  let s, same = planted clean in
  check "clean baseline passes and equals the reference" (same && s.verdict = W.Pass);
  (* The same trade filed again under a file date 100 days later. *)
  let late (l : W.leg) =
    { l with
      source = { l.source with date = "20260914"; line = 3 }
    ; receipt_ms = Some (((june + 105) * day_ms) + 1)
    }
  in
  let s, same = planted (clean @ List.map late clean) in
  check
    "a copy filed 100 days later is still a repeat"
    (same && count "repeat_across_lines" s = 2);
  (* Known at the same instant as the original: the first in source order is kept. *)
  let twin pos (l : W.leg) = { l with source = { l.source with line = 8; pos } } in
  let original = List.hd clean in
  let s, same = planted (clean @ [ twin 5 original; twin 6 original ]) in
  check
    "of copies known at one instant the first in source order is kept"
    (same && count "repeat_within_line" s = 2 && count "repeat_across_lines" s = 0);
  let split = [ List.hd clean; late (List.nth clean 1) ] in
  let s, same = planted split in
  check
    "a trade whose legs are filed 100 days apart is still paired"
    (same && s.discrepancies = [] && s.matches = 151);
  (* The same orders matched again in another block months later. *)
  let again =
    List.map
      (fun (l : W.leg) ->
         { (move ~tid:"77" ~day:(june + 110) ~line:9 ~shift:10 l) with
           block_number = "123456"
         })
      [ taker; maker ]
  in
  let s, same = planted (clean @ again) in
  check
    "an order pair repeated 105 days later is a repeat"
    (same && count "repeated_order_pair" s = 1 && s.order_pairs_across_blocks = 1);
  let bigger = List.map (fun (l : W.leg) -> { l with sz = "9.5" }) again in
  let s, same = planted (clean @ bigger) in
  check
    "with another size it is only reported"
    (same && s.discrepancies = [] && s.order_pairs_across_blocks = 1 && s.matches = 152);
  let reuse =
    List.mapi
      (fun i (l : W.leg) ->
         { (move ~tid:taker.tid ~day:(june + 120) ~line:2 ~shift:10 l) with
           oid = string_of_int (700_000 + i)
         })
      [ taker; maker ]
  in
  let s, same = planted (clean @ reuse) in
  check
    "a tid reused 115 days later is counted and not merged"
    (same && s.tid_reuse = 1 && s.matches = 152 && s.discrepancies = [])
;;

let test_refusals () =
  let bad_early =
    { taker with
      time = string_of_int ((W.first_day * day_ms) - 1)
    ; source = { taker.source with date = "20260403" }
    }
  in
  let bad_late =
    { taker with
      receipt_ms = Some (W.embargo_day * day_ms)
    ; source = { taker.source with date = "20261031" }
    }
  in
  let name legs = Result.map_error W.error_name (summary config legs) in
  let both l = name l = Result.map_error W.error_name (reference config l) in
  check
    "a leg before the archive refuses the run"
    (name (bad_early :: filler) = Error "before_archive");
  check
    "a receipt at the protected boundary refuses the run"
    (name (filler @ [ bad_late ]) = Error "embargoed_receipt");
  check
    "with both, either input order names the later leg in both paths"
    (both ((bad_early :: filler) @ [ bad_late ])
     && both ((bad_late :: filler) @ [ bad_early ])
     && name ((bad_late :: filler) @ [ bad_early ]) = Error "embargoed_receipt");
  let lag = { config with lag_ms = day_ms } in
  let last = move ~day:(W.embargo_day - 1) ~line:0 ~shift:5 taker in
  check
    "an injected lag that reaches the boundary refuses"
    (Result.is_error (summary lag [ last ])
     && Result.is_error (reference lag [ last ])
     && Result.is_ok (summary config [ last ]));
  check
    "no legs at all is a hold, not an error"
    (summary W.h1_config [] = reference W.h1_config [])
;;

let test_criteria () =
  let ok =
    List.for_all
      (fun (criteria : W.criteria) ->
         let c = { W.h1_config with criteria } in
         let legs = G.list G.clean ~seed:9 ~trades:40 in
         summary c legs = reference c legs)
      [ { min_matches = 40; min_dates = 6; min_per_sign = 1; both_eras = true }
      ; { min_matches = 41; min_dates = 6; min_per_sign = 1; both_eras = true }
      ; { min_matches = 40; min_dates = 7; min_per_sign = 1; both_eras = true }
      ; { min_matches = 40; min_dates = 1; min_per_sign = 39; both_eras = true }
      ; W.h1_criteria
      ]
  in
  check "criteria at and past each threshold give the reference's verdict" ok
;;

(* ---- Skew ---- *)

let copies n =
  List.concat
    (List.init n (fun i ->
       List.map
         (fun (l : W.leg) -> { l with source = { l.source with line = i } })
         [ taker; maker ]))
;;

let test_skew () =
  let documented = [ taker.block_number, taker.block_time ] in
  let doc = { config with documented } in
  check
    "600 copies of one trade: equal, explained or not"
    (summary ~spill:7 config (copies 600) = reference config (copies 600)
     && summary ~spill:7 doc (copies 600) = reference doc (copies 600));
  let n = 100_000 in
  let t = Unix.gettimeofday () in
  let s = Result.get_ok (summary ~spill:20_000 ~fan_in:4 config (copies n)) in
  check
    "100,000 copies of one trade are counted in one group"
    (count "repeat_across_lines" s = 2 * (n - 1) && s.matches = 1);
  (* The in-memory path compares every copy with every other: hours at this size. *)
  check "and without quadratic work" (Unix.gettimeofday () -. t < 60.);
  let same_orders k =
    List.concat
      (List.init k (fun i ->
         List.map
           (fun (l : W.leg) ->
              { (move ~tid:(string_of_int i) ~day:(june + (i mod 100)) ~line:i ~shift:i l) with
                block_number = string_of_int (i mod 3)
              ; sz = string_of_int (1 + (i mod 5))
              })
           [ taker; maker ]))
  in
  check
    "one order pair in 400 trades over 3 blocks and 5 sizes: equal"
    (summary ~spill:6 config (same_orders 400) = reference config (same_orders 400))
;;

(* ---- Restart ---- *)

let test_restart () =
  let ok = ref true in
  for seed = 300 to 310 do
    let legs = hostile seed 80 in
    let config = config_for 200 in
    let want = Result.get_ok (stream ~spill:5 config legs) in
    let cut = Random.State.int (Random.State.make [| seed |]) (List.length legs) in
    let got =
      with_store ~durable:true (fun store ->
        let w = S.create ~spill:5 ~fan_in:2 store config in
        List.iteri (fun i l -> if i < cut then S.add w l) legs;
        let state = Marshal.from_string (Marshal.to_string (S.save w) []) 0 in
        Sp.Store.commit store;
        (* Legs added after the save and then lost with the process. *)
        List.iteri (fun i l -> if i >= cut && i < cut + 40 then S.add w l) legs;
        let store = Sp.Store.create ~durable:true (Sp.Store.dir store) in
        Sp.Store.sweep store ~keep:(S.runs state);
        let w = S.restore ~spill:5 ~fan_in:2 store config state in
        List.iteri (fun i l -> if i >= cut then S.add w l) legs;
        Result.get_ok (S.finish w))
    in
    if got <> want then ok := false
  done;
  check "resuming from a saved state at any leg gives the same summary and examples" !ok
;;

let () =
  test_hostile ();
  test_order ();
  test_global ();
  test_refusals ();
  test_criteria ();
  test_skew ();
  test_restart ();
  if !failures > 0
  then (
    Printf.printf "%d ibit_witness_stream checks FAILED\n" !failures;
    exit 1)
  else print_endline "all ibit_witness_stream checks passed"
;;

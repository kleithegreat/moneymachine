(* Item 4: which S events the matched comparisons count. An event without one of its two
   baselines is in neither, not even as a pair that failed. *)

open Repair_kit
open Repair_path

let () =
  let alone = List.filteri (fun i _ -> i >= 20 && i < 30) Fx.sessions in
  let m = Fx.build { Fx.default with keep_b1 = (fun d -> not (List.mem d alone)) } in
  let unmatched =
    List.filter
      (fun (e : Ibit_design.s_event) -> Option.is_some e.b0 && Option.is_none e.b1)
      (frozen m).s
  in
  check "ten S events have B0 and no B1" (List.length unmatched = 10);
  let due strategy cells =
    List.fold_left
      (fun n ((s, _), (due, got)) ->
         if s = strategy && got <> due then failwith "a leg is missing";
         if s = strategy then n + due else n)
      0
      cells
  in
  let cells = coverage m ~age_ns:(fun _ _ -> 1_000_000) in
  let events = List.length Ibit_quotes.latency_ladder_ms * 274 in
  let less = List.length Ibit_quotes.latency_ladder_ms * 10 in
  check "S itself counts every event" (due "S" cells = events);
  check "S - B1 counts the matched ones" (due "B1" cells = events - less);
  check "and so does S - B0" (due "B0" cells = events - less);
  finish ()
;;

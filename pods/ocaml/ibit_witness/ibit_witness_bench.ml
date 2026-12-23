(* Memory and time of the archive witness on synthetic legs, one measurement per process.

   ibit_witness_bench memory TRADES
   ibit_witness_bench stream TRADES SPILL FAN_IN
   ibit_witness_bench skew TRADES SPILL FAN_IN

   prints one JSON line. [memory] keeps every generated leg in one list and runs
   Ibit_witness.run, as ibit_handoff did. [stream] passes the same legs to
   Ibit_witness_stream as they are generated. [skew] streams TRADES copies of one trade. *)

module W = Ibit_witness
module G = Ibit_witness_gen
module S = Ibit_witness_stream
module Sp = Ibit_spill

let stream name feed spill fan_in =
  let dir = Filename.temp_dir "ibit_witness_bench" "" in
  let store = Sp.Store.create dir in
  let t0 = Unix.gettimeofday () in
  let w = S.create ~spill ~fan_in store W.h1_config in
  feed (S.add w);
  let t1 = Unix.gettimeofday () in
  match S.finish w with
  | Error e -> failwith (W.error_name e)
  | Ok (s, _) ->
    Printf.printf
      "{\"mode\":\"%s\",\"legs\":%d,\"matches\":%d,\"spill\":%d,\"fan_in\":%d,\"peak_rss_mib\":%.0f,\"peak_disk_mib\":%.0f,\"written_mib\":%.0f,\"add_s\":%.1f,\"finish_s\":%.1f,\"digest\":\"%s\"}\n"
      name
      s.legs
      s.matches
      spill
      fan_in
      (G.peak_rss_mib ())
      (float_of_int (Sp.Store.peak store) /. 1048576.)
      (float_of_int (Sp.Store.written store) /. 1048576.)
      (t1 -. t0)
      (Unix.gettimeofday () -. t1)
      (String.sub s.match_digest 0 16);
    Sys.rmdir dir
;;

let () =
  match Sys.argv with
  | [| _; "memory"; n |] ->
    let trades = int_of_string n in
    let t0 = Unix.gettimeofday () in
    let legs = ref [] in
    G.iter G.clean ~seed:1 ~trades (fun l -> legs := l :: !legs);
    let gen_rss = G.peak_rss_mib () in
    let t1 = Unix.gettimeofday () in
    (match W.run W.h1_config !legs with
     | Error e -> failwith (W.error_name e)
     | Ok r ->
       Printf.printf
         "{\"mode\":\"memory\",\"digest\":\"%s\",\"legs\":%d,\"matches\":%d,\"list_rss_mib\":%.0f,\"peak_rss_mib\":%.0f,\"generate_s\":%.1f,\"run_s\":%.1f}\n"
         (String.sub (S.summarize r).match_digest 0 16)
         r.legs
         (List.length r.matches)
         gen_rss
         (G.peak_rss_mib ())
         (t1 -. t0)
         (Unix.gettimeofday () -. t1))
  | [| _; "stream"; n; spill; fan_in |] ->
    stream
      "stream"
      (G.iter G.clean ~seed:1 ~trades:(int_of_string n))
      (int_of_string spill)
      (int_of_string fan_in)
  | [| _; "skew"; n; spill; fan_in |] ->
    let two = G.list G.clean ~seed:1 ~trades:1 in
    let feed add =
      for i = 1 to int_of_string n do
        List.iter
          (fun (l : W.leg) -> add { l with source = { l.source with line = i } })
          two
      done
    in
    stream "skew" feed (int_of_string spill) (int_of_string fan_in)
  | _ ->
    prerr_endline
      "ibit_witness_bench memory N | stream N SPILL FAN_IN | skew N SPILL FAN_IN";
    exit 2
;;

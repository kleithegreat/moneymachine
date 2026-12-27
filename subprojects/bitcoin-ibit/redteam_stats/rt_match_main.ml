(* [rt_match_main independent|momentum SPREAD SESSIONS]: matched differences on a market
   with no drift, then how often the frozen lower bound clears zero in studies of 75
   sessions (about 137 events, the registered planning size) drawn from them. *)

open Rt_match
module I = Ibit_infer

let show name l =
  if List.length l > 2
  then (
    let m, se, n = mean_se l in
    Printf.printf "  %-26s n=%5d mean %+6.2f bp (se %.2f)\n%!" name n m se)
;;

(* 75 of the study's 150 weekdays from Monday 2026-04-06, one drawn session on each. *)
let pass_rate ~reps by_session =
  let st = Random.State.make [| 7; 2316 |] in
  let pool = Array.of_list by_session in
  let monday = H.days_of_civil 2026 4 6 in
  let hits = ref 0 in
  for _ = 1 to reps do
    let obs =
      List.concat
        (List.init 75 (fun i ->
           let k = 2 * i in
           let day = monday + (k / 5 * 7) + (k mod 5) in
           List.map
             (fun z ->
                { I.z
                ; day
                ; week = I.week_of_day day
                ; era = (if i < 25 then I.Fast else Slow)
                })
             pool.(Random.State.int st (Array.length pool))))
    in
    match I.mean_inference obs with
    | Ok m -> if m.lcb95 > 0. then incr hits
    | Error _ -> ()
  done;
  100. *. float_of_int !hits /. float_of_int reps
;;

let () =
  let trig =
    match Sys.argv.(1) with
    | "independent" -> Independent
    | "momentum" -> With_momentum
    | s -> failwith s
  in
  let spread = float_of_string Sys.argv.(2) in
  let n = int_of_string Sys.argv.(3) in
  Printf.printf
    "%s, start within first %.0f%% of the block\n"
    Sys.argv.(1)
    (100. *. spread);
  let drawn = sessions ~seed:1000 ~n ~spread trig in
  let by_session = List.map snd drawn in
  let rows = List.concat by_session in
  show "S alone" (List.map (fun r -> r.y_s) rows);
  Printf.printf
    "  %-26s %.1f%%\n%!"
    "S alone, bound > 0"
    (pass_rate ~reps:4000 (List.map (List.map (fun r -> r.y_s)) by_session));
  List.iter
    (fun (name, pick) ->
       let l = List.map (fun (c, _) -> [ pick c ]) drawn in
       show name (List.concat l);
       Printf.printf "  %-26s %.1f%%\n%!" (name ^ ", bound > 0") (pass_rate ~reps:4000 l))
    [ "policy S-B0 per block", fst; "policy S-B1 per block", snd ];
  List.iter
    (fun (name, get) ->
       let diffs keep l =
         List.filter_map
           (fun r -> Option.bind (get r) (fun p -> if keep p then Some p.diff else None))
           l
       in
       show name (diffs (fun _ -> true) rows);
       show (name ^ ", control earlier") (diffs (fun p -> p.side = M.Earlier) rows);
       show (name ^ ", control later") (diffs (fun p -> p.side = M.Later) rows);
       Printf.printf
         "  %-26s %.1f%%\n%!"
         (name ^ ", bound > 0")
         (pass_rate ~reps:4000 (List.map (diffs (fun _ -> true)) by_session)))
    [ ("S-B0", fun r -> r.vs_b0); ("S-B1", fun r -> r.vs_b1) ]
;;

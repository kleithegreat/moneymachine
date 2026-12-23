open Rt_match

let show name l =
  if List.length l > 2
  then (
    let m, se, n = mean_se l in
    Printf.printf "  %-34s n=%5d mean %+7.2f bp  se %.2f\n%!" name n m se)
;;

let () =
  let n = int_of_string Sys.argv.(1) in
  let seed = int_of_string Sys.argv.(2) in
  List.iter
    (fun (tn, trig) ->
       List.iter
         (fun spread ->
            Printf.printf "%s spread %.2f\n" tn spread;
            let rows = sessions ~seed ~n ~spread trig in
            show "Y_S" (List.map (fun r -> r.y_s) rows);
            List.iter
              (fun (cn, get) ->
                 let ps = List.filter_map get rows in
                 let d f =
                   List.filter_map (fun p -> if f p then Some p.diff else None) ps
                 in
                 show (cn ^ " all") (d (fun _ -> true));
                 show (cn ^ " earlier") (d (fun p -> p.side = M.Earlier));
                 show (cn ^ " later") (d (fun p -> p.side = M.Later));
                 show
                   (cn ^ " later, gap >= 60 s")
                   (d (fun p -> p.side = M.Later && p.gap_ms >= 60_000));
                 show (cn ^ " gap < 60 s") (d (fun p -> p.gap_ms < 60_000)))
              [ ("S-B0", fun r -> r.vs_b0); ("S-B1", fun r -> r.vs_b1) ])
         [ 0.3; 1.0 ])
    [ "independent", Independent; "with momentum", With_momentum ]
;;

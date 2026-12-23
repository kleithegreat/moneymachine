(* Measured sizes for wiki/systems/red-team-w23.md: null accuracy of the 13F screen.
   [rt_13f_bench REPS flow|links]. *)

open Rt_13f

let line name l =
  let s = sum l in
  Printf.printf
    "%-40s decided %6d adjusted %.2f%% raw %.2f%% raw abstains %.1f%% improvement: no \
     credit %+.2f, half credit %+.2f\n\
     %!"
    name
    s.decided
    (acc ~credit:0. s s.a)
    (acc ~credit:0. s s.b)
    (100. *. float_of_int s.b.abstain /. float_of_int s.decided)
    (acc ~credit:0. s s.a -. acc ~credit:0. s s.b)
    (acc ~credit:0.5 s s.a -. acc ~credit:0.5 s s.b)
;;

let () =
  let reps = int_of_string Sys.argv.(1) in
  let runs ?links w = List.init reps (fun seed -> run ?links { w with seed }) in
  match Sys.argv.(2) with
  | "flow" ->
    List.iter
      (fun flow ->
         line
           (Printf.sprintf "independent, filer flow +-%.0f%%" (100. *. flow))
           (runs { standard with flow }))
      [ 0.; 0.1; 0.15; 0.2; 0.3 ]
  | _ ->
    List.iter
      (fun (group, copy) ->
         let w = { standard with group; copy } in
         let name = Printf.sprintf "groups of %d copying %.1f, %s" group copy in
         line (name "every CIK a family") (runs w);
         line (name "links at own filing") (runs ~links:At_own_filing w);
         line (name "links at start") (runs ~links:At_start w))
      [ 2, 0.5; 3, 0.5; 3, 0.9 ]
;;

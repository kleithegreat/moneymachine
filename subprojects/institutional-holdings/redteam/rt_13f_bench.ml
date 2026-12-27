(* Measured sizes for wiki/systems/red-team-w23.md: null accuracy of the 13F screen.
   [rt_13f_bench REPS flow|links|gate]. *)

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
  | "gate" ->
    (* Two arms equally right: the chance of a 3-point gain from noise alone. [d] is the
       share of decided events on which exactly one arm is right. *)
    let st = Random.State.make [| 2317 |] in
    List.iter
      (fun (n, d) ->
         let draws = 20_000 in
         let hits = ref 0 in
         for _ = 1 to draws do
           let net = ref 0 in
           for _ = 1 to n do
             let u = Random.State.float st 1. in
             if u < d /. 2. then incr net else if u < d then decr net
           done;
           if 100 * !net >= 3 * n then incr hits
         done;
         let p = float_of_int !hits /. float_of_int draws in
         Printf.printf
           "independent decisions %5d, arms differ on %2.0f%%: one window %4.1f%%, both \
            %4.2f%%\n\
            %!"
           n
           (100. *. d)
           (100. *. p)
           (100. *. p *. p))
      [ 1150, 0.1; 1150, 0.3; 1150, 0.5; 450, 0.1; 450, 0.3; 450, 0.5 ]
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

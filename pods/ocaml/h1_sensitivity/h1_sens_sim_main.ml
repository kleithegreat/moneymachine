(* [h1_sens_sim SIMS [TABLE]]: where the registered bound stops being reliable, and what the
   diagnostics cost. Tables are in wiki/systems/h1-diagnostics.md. *)

module N = Rt_null
module Z = H1_sens_sim
module S = H1_sens
module I = Ibit_infer

let row ?(edge = 0.) ?(loss = Z.none) ~sims name w tests =
  let r = Z.rates ~seed:26 ~sims ~edge ~loss w tests in
  Printf.printf
    "%-44s %s\n%!"
    name
    (String.concat "  " (List.map (fun (n, x) -> Printf.sprintf "%s %5.1f" n x) r))
;;

let week_tests =
  [ "registered", Z.bound
  ; "2-week", Z.block 2
  ; "4-week", Z.block 4
  ; "7 groups", Z.grouped
  ; "rho .3", Z.survives 0.3
  ; "support", Z.supported
  ]
;;

let weeks ~sims =
  List.iter
    (fun share ->
       List.iter
         (fun ar ->
            row
              ~sims
              (Printf.sprintf "null, week share %.1f, correlation %.1f" share ar)
              { N.plain with week_share = share; week_ar = ar }
              week_tests)
         [ 0.; 0.3; 0.6; 0.9 ])
    [ 0.1; 0.2; 0.3 ];
  List.iter
    (fun edge ->
       row
         ~sims
         ~edge
         (Printf.sprintf "true effect %.0f bp, independent" edge)
         N.plain
         week_tests)
    [ 5.; 10.; 15. ]
;;

let missing ~sims =
  let tests =
    [ "registered", Z.bound
    ; "least", Z.least
    ; "mirrored", Z.mirrored
    ; "kill", Z.mean_below
    ]
  in
  List.iter
    (fun rate ->
       List.iter
         (fun aimed ->
            row
              ~sims
              ~loss:{ Z.rate; aimed }
              (Printf.sprintf
                 "null, %.1f%% lost, %.0f%% of them the worst"
                 (100. *. rate)
                 (100. *. aimed))
              N.plain
              tests)
         [ 0.; 0.25; 0.5; 1. ])
    [ 0.01; 0.025; 0.05 ];
  List.iter
    (fun (rate, aimed) ->
       List.iter
         (fun edge ->
            row
              ~sims
              ~edge
              ~loss:{ Z.rate; aimed }
              (Printf.sprintf
                 "true effect %.0f bp, %.1f%% lost, %.0f%% aimed"
                 edge
                 (100. *. rate)
                 (100. *. aimed))
              N.plain
              tests)
         [ 5.; 10.; 15. ])
    [ 0., 0.; 0.05, 0. ]
;;

let tails ~sims =
  let tests = [ "registered", Z.bound; "Johnson", Z.johnson; "kill", Z.mean_below ] in
  List.iter
    (fun (name, tail) -> row ~sims ("null, " ^ name) { N.plain with tail } tests)
    [ "normal", N.Normal; "t3", N.T3; "gain skew", N.Skew; "loss skew", N.Loss_skew ];
  row ~sims "null, loss skew, 75 pairs" { N.floor_ with tail = N.Loss_skew } tests;
  (* Rare losses the sample often misses. The mean is zero throughout. *)
  List.iter
    (fun (p, size) ->
       let shaken test ps _ =
         let st =
           Random.State.make [| Hashtbl.hash (List.map (fun (x : I.pair) -> x.d) ps) |]
         in
         let ps = Z.crash ~p ~size st ps in
         test ps { S.obs = N.obs ps; missing = [] }
       in
       row
         ~sims
         (Printf.sprintf "null, %.0f bp more lost once in %.0f" size (1. /. p))
         N.plain
         (List.map (fun (n, t) -> n, shaken t) tests))
    [ 0.02, 200.; 0.01, 400.; 0.005, 800.; 0.01, 1000. ];
  List.iter
    (fun edge ->
       row ~sims ~edge (Printf.sprintf "true effect %.0f bp, normal" edge) N.plain tests)
    [ 5.; 10.; 15. ]
;;

let leverage ~sims =
  let tests = [ "registered", Z.regression; "jackknife", Z.jackknife ] in
  row ~sims "null, normal controls" N.plain tests;
  List.iter
    (fun (name, w) -> row ~sims name w tests)
    [ "null, heavy controls shared by week", { N.plain with hot = true; week_share = 0.1 }
    ; "null, the same, week share 0.3", { N.plain with hot = true; week_share = 0.3 }
    ; ( "null, the same, 75 pairs over 20 weeks"
      , { N.floor_ with hot = true; week_share = 0.1 } )
    ];
  List.iter
    (fun edge ->
       row ~sims ~edge (Printf.sprintf "true effect %.0f bp, normal" edge) N.plain tests;
       row
         ~sims
         ~edge
         (Printf.sprintf "true effect %.0f bp, heavy controls" edge)
         { N.plain with hot = true; week_share = 0.1 }
         tests)
    [ 10.; 15. ]
;;

let () =
  let sims = int_of_string Sys.argv.(1) in
  let tables =
    [ "weeks", weeks; "missing", missing; "tails", tails; "leverage", leverage ]
  in
  let only = if Array.length Sys.argv > 2 then Some Sys.argv.(2) else None in
  List.iter
    (fun (name, f) ->
       if Option.fold ~none:true ~some:(( = ) name) only
       then (
         Printf.printf "== %s (percent of %d studies)\n%!" name sims;
         f ~sims))
    tables
;;

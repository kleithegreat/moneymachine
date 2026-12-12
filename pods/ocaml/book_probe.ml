(* Synthetic top-of-book imbalance probe (Pod E, E2). Prints JSON to stdout;
   reads no files. Receipt lag is simulated; no real-time or trading claim. *)

open Imbalance

let usage =
  "book_probe [--seed N] [--days N] [--control planted|noise] [--lag-ms N] [--stale-ms \
   N] [--step-ms N]"
;;

let fail msg =
  prerr_endline msg;
  prerr_endline usage;
  exit 2
;;

let int_arg name v =
  match int_of_string_opt v with
  | Some n -> n
  | None -> fail (name ^ ": expected integer")
;;

let () =
  let cfg = ref default_config
  and syn = ref default_synth in
  let rec parse = function
    | [] -> ()
    | "--seed" :: v :: r ->
      syn := { !syn with seed = int_arg "--seed" v };
      parse r
    | "--days" :: v :: r ->
      syn := { !syn with days = int_arg "--days" v };
      parse r
    | "--control" :: "planted" :: r ->
      syn := { !syn with control = Planted };
      parse r
    | "--control" :: "noise" :: r ->
      syn := { !syn with control = Noise };
      parse r
    | "--lag-ms" :: v :: r ->
      cfg := { !cfg with lag_ms = int_arg "--lag-ms" v };
      parse r
    | "--stale-ms" :: v :: r ->
      cfg := { !cfg with stale_ms = int_arg "--stale-ms" v };
      parse r
    | "--step-ms" :: v :: r ->
      cfg := { !cfg with step_ms = int_arg "--step-ms" v };
      parse r
    | a :: _ -> fail ("unknown or incomplete argument: " ^ a)
  in
  parse (List.tl (Array.to_list Sys.argv));
  let summary =
    match validate !cfg, validate_synth !cfg !syn with
    | Error e, _ | _, Error e -> fail e
    | Ok (), Ok () ->
      (match run !cfg (synthetic !cfg !syn) with
       | Ok s -> s
       | Error e -> fail e)
  in
  let out : Yojson.Safe.t =
    `Assoc
      [ "fixture", `String "synthetic"
      ; "receipt_lag", `String "simulated"
      ; "claim", `String "none: apparatus check, no real replay or trading"
      ; "synthetic", synth_json !syn
      ; "config", config_json !cfg
      ; "rules", `List (List.map (fun r -> `String r) rules)
      ; "result", summary_json summary
      ]
  in
  print_endline (Yojson.Safe.pretty_to_string out)
;;

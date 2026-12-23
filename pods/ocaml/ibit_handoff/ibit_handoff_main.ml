(* ibit_handoff: H-1 source-only run on the desktop. Usage and outputs are documented in
   wiki/systems/ibit-handoff.md. Exit codes: 0 ready for target join, 3 HOLD (report
   written), 2 bad arguments or options, 1 the run could not finish (no report). *)

let usage =
  "ibit_handoff --root DIR --sessions FILE --out DIR --rev SHA --target .#ATTR --license \
   TAG [--coin BTC] [--lag-ms 0] [--documented FILE] [--reuse FILE] [--pool-step-ms \
   60000] [--dirty]"
;;

let () =
  let root = ref "" in
  let sessions = ref "" in
  let out = ref "" in
  let rev = ref "" in
  let target = ref "" in
  let license = ref "" in
  let coin = ref "BTC" in
  let lag_ms = ref 0 in
  let documented = ref "" in
  let reuse = ref "" in
  let pool_step = ref Ibit_design.default_pool.step_ms in
  let dirty = ref false in
  let spec =
    [ "--root", Arg.Set_string root, "DIR with fills/ and books/ day directories"
    ; "--sessions", Arg.Set_string sessions, "FILE of full NYSE sessions, YYYY-MM-DD"
    ; "--out", Arg.Set_string out, "DIR for report.json and manifest.txt"
    ; "--rev", Arg.Set_string rev, "SHA 40-hex commit of the code"
    ; "--target", Arg.Set_string target, ".#ATTR Git-filtered flake target"
    ; "--license", Arg.Set_string license, "TAG license tag of the input files"
    ; "--coin", Arg.Set_string coin, "COIN (default BTC)"
    ; "--lag-ms", Arg.Set_int lag_ms, "MS injected source lag (default 0)"
    ; "--documented", Arg.Set_string documented, "FILE of retransmitted blocks"
    ; "--reuse", Arg.Set_string reuse, "FILE of documented tid reuse"
    ; ( "--pool-step-ms"
      , Arg.Set_int pool_step
      , "MS clock-placebo pool spacing (default 60000; open convention)" )
    ; "--dirty", Arg.Set dirty, " the working tree has uncommitted changes"
    ]
  in
  let fail code msg =
    prerr_endline ("ibit_handoff: " ^ msg);
    exit code
  in
  (try
     Arg.parse_argv Sys.argv spec (fun a -> fail 2 ("unexpected argument " ^ a)) usage
   with
   | Arg.Bad m -> fail 2 m
   | Arg.Help m ->
     print_string m;
     exit 0);
  List.iter
    (fun (name, v) -> if !v = "" then fail 2 ("missing " ^ name ^ "\n" ^ usage))
    [ "--root", root
    ; "--sessions", sessions
    ; "--out", out
    ; "--rev", rev
    ; "--target", target
    ; "--license", license
    ];
  let read_opt parse path =
    if path = ""
    then []
    else (
      match parse (Ibit_handoff_fs.read_file path) with
      | Ok v -> v
      | Error e -> fail 2 (path ^ ": " ^ e)
      | exception Sys_error e -> fail 2 e)
  in
  let candidates = read_opt Ibit_handoff.parse_sessions !sessions in
  let documented = read_opt Ibit_handoff.parse_documented !documented in
  let reuse = read_opt Ibit_handoff.parse_reuse !reuse in
  if not (Ibit_handoff_fs.is_dir !out) then fail 2 ("--out is not a directory: " ^ !out);
  Ibit_handoff_fs.clear ~dir:!out;
  let scan =
    match Ibit_handoff_fs.scan ~root:!root with
    | Ok s -> s
    | Error l -> fail 2 (String.concat "\n" l)
  in
  let options =
    { Ibit_handoff.coin = !coin
    ; lag_ms = !lag_ms
    ; documented
    ; reuse
    ; candidates
    ; code = { Ibit_manifest.rev = !rev; target = !target; dirty = !dirty }
    ; license = !license
    }
  in
  let pool = { Ibit_design.default_pool with step_ms = !pool_step } in
  match Ibit_handoff.run ~pool options (Ibit_handoff_fs.source scan) with
  | Error (Ibit_handoff.Bad_options _ as e) -> fail 2 (Ibit_handoff.error_name e)
  | Error e -> fail 1 (Ibit_handoff.error_name e)
  | exception Sys_error e -> fail 1 e
  | Ok o ->
    Ibit_handoff_fs.write ~dir:!out o ~skipped:scan.skipped;
    (match o.stage with
     | Ibit_handoff.Ready_for_target_join ->
       print_endline "ready_for_target_join";
       exit 0
     | Ibit_handoff.Hold hs ->
       List.iter
         (fun h ->
            Printf.printf
              "hold %s: %s\n"
              (Ibit_handoff.hold_name h)
              (Ibit_handoff.hold_detail h))
         hs;
       exit 3)
;;

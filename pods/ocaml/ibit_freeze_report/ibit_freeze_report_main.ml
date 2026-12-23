(* ibit_freeze_report: explain a finished ibit_handoff run. Writes freeze.json and
   freeze.md. Exit codes: 0 the source side is ready, 3 HOLD (both written), 2 bad
   arguments or files, 1 the manifest or report contradicts itself (nothing written). *)

module F = Ibit_freeze_report

let usage = "ibit_freeze_report --manifest FILE --report FILE --out DIR"

let fail code msg =
  prerr_endline ("ibit_freeze_report: " ^ msg);
  exit code
;;

let read p =
  match In_channel.with_open_bin p In_channel.input_all with
  | s -> s
  | exception Sys_error e -> fail 2 e
;;

let write p s =
  let tmp = p ^ ".tmp" in
  try
    Out_channel.with_open_bin tmp (fun o -> output_string o s);
    Sys.rename tmp p
  with
  | Sys_error e -> fail 1 e
;;

let () =
  let manifest = ref ""
  and report = ref ""
  and out = ref "" in
  (try
     Arg.parse_argv
       Sys.argv
       [ "--manifest", Arg.Set_string manifest, "FILE manifest.txt from ibit_handoff"
       ; "--report", Arg.Set_string report, "FILE report.json from the same run"
       ; "--out", Arg.Set_string out, "DIR for freeze.json and freeze.md"
       ]
       (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
       usage
   with
   | Arg.Bad m -> fail 2 m
   | Arg.Help m ->
     print_string m;
     exit 0);
  List.iter
    (fun (n, v) -> if !v = "" then fail 2 ("missing " ^ n ^ "\n" ^ usage))
    [ "--manifest", manifest; "--report", report; "--out", out ];
  if not (Sys.file_exists !out && Sys.is_directory !out)
  then fail 2 ("--out is not a directory: " ^ !out);
  let m =
    match Ibit_manifest.parse (read !manifest) with
    | Ok m -> m
    | Error e -> fail 2 (!manifest ^ ": " ^ e)
  in
  let r =
    match Yojson.Safe.from_string (read !report) with
    | j -> j
    | exception Yojson.Json_error e -> fail 2 (!report ^ ": " ^ e)
  in
  match F.make m ~report:r with
  | Error l -> fail 1 (String.concat "\n" l)
  | Ok t ->
    write (Filename.concat !out "freeze.json") (Yojson.Safe.pretty_to_string t.json ^ "\n");
    write (Filename.concat !out "freeze.md") t.summary;
    Printf.printf "%s %s\n" (if t.blocking = [] then "ready" else "hold") t.digest;
    List.iter (fun x -> print_endline ("  " ^ x)) t.blocking;
    exit (if t.blocking = [] then 0 else 3)
;;

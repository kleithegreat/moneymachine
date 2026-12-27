(* The ibit_freeze_report command; contract in ibit_freeze_cli.mli. *)

module F = Ibit_freeze_report
module P = Ibit_pretarget

let usage =
  "ibit_freeze_report --manifest FILE --report FILE --out DIR [--source FILE --config \
   FILE (--no-additions | --addition LABEL=BP ...)]"
;;

exception Stop of int

let fail code msg =
  prerr_endline ("ibit_freeze_report: " ^ msg);
  raise (Stop code)
;;

let own_json = Ibit_outputs.own_json "mm-ibit-freeze/1"

let create p s =
  try Ibit_outputs.create p s with
  | Sys_error e -> fail 1 e
;;

let command argv =
  let manifest = ref ""
  and report = ref ""
  and source = ref ""
  and config = ref ""
  and none = ref false
  and additions = ref []
  and out = ref "" in
  let addition s =
    match String.index_opt s '=' with
    | None -> raise (Arg.Bad "--addition wants LABEL=BP")
    | Some i ->
      let label = String.sub s 0 i
      and bp = String.sub s (i + 1) (String.length s - i - 1) in
      (match Q.of_string bp with
       | bp -> additions := { Ibit_cost.label; bp } :: !additions
       | exception _ -> raise (Arg.Bad ("bad addition " ^ s)))
  in
  (try
     Arg.parse_argv
       ~current:(ref 0)
       argv
       [ "--manifest", Arg.Set_string manifest, "FILE manifest.txt from ibit_handoff"
       ; "--report", Arg.Set_string report, "FILE report.json from the same run"
       ; ( "--out"
         , Arg.Set_string out
         , "DIR for freeze.json, freeze.md and the sealed files" )
       ; "--source", Arg.Set_string source, "FILE source.json from the same run"
       ; "--config", Arg.Set_string config, "FILE quote request names and limits"
       ; "--no-additions", Arg.Set none, " no verified extra cost applies"
       ; "--addition", Arg.String addition, "LABEL=BP verified extra cost (repeatable)"
       ]
       (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
       usage
   with
   | Arg.Bad m -> fail 2 m
   | Arg.Help m ->
     print_string m;
     raise (Stop 0));
  List.iter
    (fun (n, v) -> if !v = "" then fail 2 ("missing " ^ n ^ "\n" ^ usage))
    [ "--manifest", manifest; "--report", report; "--out", out ];
  if not (Sys.file_exists !out && Sys.is_directory !out)
  then fail 2 ("--out is not a directory: " ^ !out);
  let choice = !none || !additions <> [] in
  let seal =
    match !source <> "", !config <> "", choice with
    | false, false, false -> false
    | true, true, true -> true
    | _ -> fail 2 "sealing needs --source, --config and a choice of extra costs together"
  in
  if !none && !additions <> []
  then fail 2 "give only one of --no-additions and --addition";
  let read p =
    match In_channel.with_open_bin p In_channel.input_all with
    | s -> s
    | exception Sys_error e -> fail 2 e
  in
  let manifest_text = read !manifest
  and report_text = read !report in
  let m =
    match Ibit_manifest.parse manifest_text with
    | Ok m -> m
    | Error e -> fail 2 (!manifest ^ ": " ^ e)
  in
  let r =
    match Yojson.Safe.from_string report_text with
    | j -> j
    | exception Yojson.Json_error e -> fail 2 (!report ^ ": " ^ e)
  in
  let inside = Filename.concat !out in
  (* A sealed freeze is never replaced, not even its explanation, and neither is one that
     has lost its record: only sealing puts a configuration beside an explanation. *)
  List.iter
    (fun n -> if Ibit_outputs.taken (inside n) then fail 2 ("already there: " ^ inside n))
    (if seal
     then P.file_names
     else if Ibit_outputs.taken (inside "freeze.json")
     then [ P.record_name; "config.json" ]
     else [ P.record_name ]);
  let held =
    match
      Ibit_outputs.survey
        ~markers:[ P.record_name ]
        ~freeze:None
        ~dir:!out
        [ "freeze.json", own_json; "freeze.md", Ibit_outputs.own_markdown ]
    with
    | Ok held -> held
    | Error l -> fail 2 (String.concat "\n" l)
  in
  let refused l =
    List.iter (fun x -> print_endline ("  not sealed: " ^ x)) l;
    raise (Stop 3)
  in
  let sealing =
    if seal
    then
      Some
        { P.manifest = manifest_text
        ; report = report_text
        ; source = read !source
        ; config = read !config
        }
    else None
  in
  (* Before anything is written, the explanation included. *)
  (match Option.map P.edited sealing with
   | None | Some [] -> ()
   | Some l -> refused l);
  match F.make m ~report:r with
  | Error l -> fail 1 (String.concat "\n" l)
  | Ok t ->
    (match
       Ibit_outputs.publish
         ~markers:[ P.record_name ]
         ~freeze:None
         ~dir:!out
         held
         [ "freeze.json", Ibit_outputs.json (Yojson.Safe.Util.to_assoc t.json)
         ; "freeze.md", Ibit_outputs.markdown t.summary
         ]
     with
     | Ok () -> ()
     | Error l -> fail 1 (String.concat "\n" l)
     | exception Sys_error e -> fail 1 e);
    Printf.printf "%s %s\n" (if t.blocking = [] then "ready" else "hold") t.digest;
    List.iter (fun x -> print_endline ("  " ^ x)) t.blocking;
    if t.blocking <> [] then raise (Stop 3);
    Option.iter
      (fun (files : P.files) ->
         match P.make files ~additions:(List.rev !additions) with
         | Error l -> refused l
         | Ok p ->
           create (inside "manifest.txt") files.manifest;
           create (inside "report.json") files.report;
           create (inside "source.json") files.source;
           create (inside "config.json") files.config;
           (* Last: a record on disk has its files beside it. *)
           create (inside P.record_name) (P.render p);
           Printf.printf "sealed %s\n" (P.identity p))
      sealing
;;

let run argv =
  match command argv with
  | () -> 0
  | exception Stop code -> code
;;

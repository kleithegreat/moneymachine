(* mm13fharness: the 13F predictor from extracts to gates, in two stages (thirteenf_harness.mli). No network.

   mm13fharness freeze --data DIR --settings S.json --frozen F.json
   mm13fharness score  --data DIR --settings S.json --frozen F.json --out R.json --summary R.md

   [freeze] writes decisions and predictions, no outcome, and prints the file's sha256: record it before scoring.
   Exit 0 when written, 2 when refused, 3 when [score] finds that something frozen changed. *)

module D = Thirteenf_data
module H = Thirteenf_harness

let usage =
  "mm13fharness freeze|score --data DIR --settings S.json --frozen F.json [--out R.json \
   --summary R.md]"
;;

let fail ?(code = 2) m =
  prerr_endline ("mm13fharness: " ^ m);
  exit code
;;

let () =
  Gc.set { (Gc.get ()) with minor_heap_size = 4_194_304; space_overhead = 200 };
  let stage = ref ""
  and data = ref ""
  and settings = ref ""
  and frozen = ref ""
  and out = ref ""
  and summary = ref "" in
  Arg.parse
    [ "--data", Arg.Set_string data, "mm13fextract output directory"
    ; "--settings", Arg.Set_string settings, "settings JSON; every field is required"
    ; "--frozen", Arg.Set_string frozen, "written by freeze, read by score"
    ; "--out", Arg.Set_string out, "score: report JSON"
    ; "--summary", Arg.Set_string summary, "score: short tables, Markdown"
    ]
    (fun a -> if !stage = "" then stage := a else raise (Arg.Bad ("unexpected " ^ a)))
    usage;
  let scoring =
    match !stage with
    | "freeze" -> false
    | "score" -> true
    | _ -> fail usage
  in
  if
    List.mem "" [ !data; !settings; !frozen ]
    || (scoring && List.mem "" [ !out; !summary ])
  then fail usage;
  let write path text =
    let partial = path ^ ".partial" in
    Out_channel.with_open_bin partial (fun oc -> output_string oc text);
    Sys.rename partial path
  in
  try
    let s =
      match
        H.settings_of_json
          ~dir:(Filename.dirname !settings)
          (Yojson.Safe.from_file !settings)
      with
      | Ok s -> s
      | Error m -> fail ("settings: " ^ m)
    in
    if (not scoring) && Sys.file_exists !frozen
    then fail (!frozen ^ " already exists: a frozen file is never replaced");
    let d = D.load !data ~periods:(H.periods s) in
    if scoring
    then (
      let text = In_channel.with_open_bin !frozen In_channel.input_all in
      let r = H.score d s ~frozen_text:text in
      write !out (Yojson.Safe.pretty_to_string (H.report_to_json r) ^ "\n");
      write !summary (H.report_to_markdown r);
      print_string (H.report_to_markdown r))
    else (
      let f = H.freeze d s in
      write !frozen (Yojson.Safe.to_string (H.frozen_to_json f));
      List.iter
        (fun (w : H.frozen_window) ->
           Printf.printf
             "%s: %d decisions, %d nodes, %d past votes\n"
             w.f_label
             (List.length w.f_decisions)
             w.f_graph_size.nodes
             w.f_graph_size.past_votes)
        f.f_windows;
      print_endline ("sha256 " ^ H.frozen_digest f))
  with
  | H.Frozen_differs m -> fail ~code:3 m
  | D.Refused m | Invalid_argument m | Sys_error m | Yojson.Json_error m -> fail m
  | Thirteenf.Fatal m -> fail ("refused: " ^ m)
  | Thirteenf_family.Invalid_fact m -> fail ("family facts: " ^ m)
;;

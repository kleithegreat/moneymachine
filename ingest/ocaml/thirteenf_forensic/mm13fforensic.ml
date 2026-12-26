(* mm13fforensic: which departures from the desktop's recorded recipe the summer 2025 gap needs, and what else gives
   the same counts (thirteenf_forensic.mli). No network, no price, 2025 only.

   mm13fforensic --data DIR --out R.json --summary R.md
   mm13fforensic --list

   DIR is mm13fextract's output. Both reports hold counts only. Exit 0 when written, 2 when refused. *)

module F = Thirteenf_forensic

let () =
  let data = ref ""
  and out = ref ""
  and summary = ref ""
  and list = ref false in
  Arg.parse
    [ "--data", Arg.Set_string data, "mm13fextract output directory"
    ; "--out", Arg.Set_string out, "report JSON"
    ; "--summary", Arg.Set_string summary, "report, Markdown"
    ; "--list", Arg.Set list, "print the readings and stop"
    ]
    (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
    "mm13fforensic --data DIR --out R.json --summary R.md";
  let fail m =
    prerr_endline ("mm13fforensic: " ^ m);
    exit 2
  in
  if !list
  then
    List.iter
      (fun (r : F.reading) -> Printf.printf "%s\t%s\t%s\n" r.key r.subject r.record)
      F.readings
  else (
    if List.mem "" [ !data; !out; !summary ] then fail "--data, --out and --summary";
    Gc.set { (Gc.get ()) with minor_heap_size = 4_194_304; space_overhead = 200 };
    let started = Unix.gettimeofday () in
    let progress m =
      Printf.eprintf "%6.1f s  %s\n%!" (Unix.gettimeofday () -. started) m
    in
    let write path text =
      let partial = path ^ ".partial" in
      Out_channel.with_open_bin partial (fun oc -> output_string oc text);
      Sys.rename partial path
    in
    try
      let t = F.load !data in
      progress "loaded";
      let r = F.report ~progress t in
      write !out (Yojson.Safe.pretty_to_string (F.to_json t r) ^ "\n");
      let text = F.to_markdown t r in
      write !summary text;
      print_string text
    with
    | F.Refused m | Sys_error m -> fail m)
;;

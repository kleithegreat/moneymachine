(* mm13f: price-blind 13F ingestion of local, price-stripped TSV extracts (thirteenf.mli). No network.

   mm13f --submissions S.tsv --holdings H.tsv [--splits X.tsv]
         --out-holdings O.tsv --out-exclusions E.jsonl --out-summary SUMMARY.json

   Exit 0 when ingested, 2 when the input is refused (forbidden column, protected-window date, ungrouped holdings)
   or an argument is wrong. Outputs are written to [<path>.partial] and renamed only on success, so a refusal never
   leaves a partial output under the final name. *)

let usage =
  "mm13f --submissions S.tsv --holdings H.tsv [--splits X.tsv] --out-holdings O.tsv \
   --out-exclusions E.jsonl --out-summary SUMMARY.json"
;;

let () =
  let subs = ref ""
  and holds = ref ""
  and splits = ref ""
  and out_h = ref ""
  and out_x = ref ""
  and out_s = ref "" in
  Arg.parse
    [ "--submissions", Arg.Set_string subs, "submission TSV"
    ; "--holdings", Arg.Set_string holds, "holding TSV, grouped by accession"
    ; "--splits", Arg.Set_string splits, "optional split calendar TSV"
    ; "--out-holdings", Arg.Set_string out_h, "accepted holdings TSV"
    ; "--out-exclusions", Arg.Set_string out_x, "exclusions JSONL"
    ; "--out-summary", Arg.Set_string out_s, "summary JSON"
    ]
    (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
    usage;
  if List.exists (( = ) "") [ !subs; !holds; !out_h; !out_x; !out_s ]
  then (
    prerr_endline usage;
    exit 2);
  let partial p = p ^ ".partial" in
  let open_out p = Out_channel.open_text (partial p) in
  let oh = open_out !out_h
  and ox = open_out !out_x in
  let cleanup () =
    List.iter
      (fun p ->
         try Sys.remove (partial p) with
         | Sys_error _ -> ())
      [ !out_h; !out_x; !out_s ]
  in
  try
    let on_exclusion x =
      Out_channel.output_string ox (Yojson.Safe.to_string (Thirteenf.exclusion_to_json x));
      Out_channel.output_char ox '\n'
    in
    let with_source p f =
      In_channel.with_open_text p (fun ic -> f (Thirteenf.source_of_channel ic))
    in
    let submissions = with_source !subs (Thirteenf.load_submissions ~on_exclusion) in
    let splits =
      if !splits = ""
      then None
      else Some (with_source !splits (Thirteenf.load_splits ~on_exclusion))
    in
    Out_channel.output_string oh (Thirteenf.holding_header ^ "\n");
    let summary =
      with_source !holds (fun src ->
        Thirteenf.stream_holdings
          submissions
          ?splits
          src
          ~on_exclusion
          ~on_holding:(fun h ->
            Out_channel.output_string oh (Thirteenf.holding_to_tsv h);
            Out_channel.output_char oh '\n'))
    in
    Out_channel.close oh;
    Out_channel.close ox;
    Out_channel.with_open_text (partial !out_s) (fun oc ->
      Out_channel.output_string
        oc
        (Yojson.Safe.pretty_to_string (Thirteenf.summary_to_json summary));
      Out_channel.output_char oc '\n');
    List.iter (fun p -> Sys.rename (partial p) p) [ !out_h; !out_x; !out_s ]
  with
  | (Thirteenf.Fatal _ | Sys_error _) as e ->
    Out_channel.close_noerr oh;
    Out_channel.close_noerr ox;
    cleanup ();
    prerr_endline
      (match e with
       | Thirteenf.Fatal m -> "mm13f: refused: " ^ m
       | e -> "mm13f: " ^ Printexc.to_string e);
    exit 2
;;

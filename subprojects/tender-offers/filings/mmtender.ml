(* mmtender: offline count and pilot check of listed closed-end fund tender offers
   (tender_report.mli). No network.

   mmtender plan        --out DIR INDEX...
   mmtender count       --docs DIR --out DIR [--at INSTANT] [--cost LOW,HIGH] [--synthetic] INDEX...
   mmtender pilot       --docs DIR --out DIR [--synthetic] INDEX...
   mmtender blind-pack  --docs DIR --out DIR [--seed STR]
   mmtender blind-score --key FILE --docs DIR --adjudication FILE --out FILE

   INDEX is an EDGAR master index, plain or .gz, or a directory of them. Exit 0 when written, 2 when
   refused. *)

module R = Tender_report

let usage = "mmtender (plan | count | pilot | blind-pack | blind-score) --out PATH ..."
let blind_pack_usage = "mmtender blind-pack --docs DIR --out DIR [--seed STR]"

let blind_score_usage =
  "mmtender blind-score --key FILE --docs DIR --adjudication FILE --out FILE"
;;

let run_blind_pack argv =
  let fail m =
    prerr_endline ("mmtender blind-pack: " ^ m);
    exit 2
  in
  let docs = ref ""
  and out = ref ""
  and seed = ref "blind-review-v1"
  and extra = ref [] in
  let spec =
    [ "--docs", Arg.Set_string docs, "directory of ACCESSION.txt or .txt.gz"
    ; "--out", Arg.Set_string out, "new or empty output directory"
    ; "--seed", Arg.Set_string seed, "deterministic blinding permutation seed"
    ]
  in
  (try Arg.parse_argv argv spec (fun a -> extra := a :: !extra) blind_pack_usage with
   | Arg.Bad m -> fail (List.hd (String.split_on_char '\n' m))
   | Arg.Help m ->
     print_string m;
     exit 0
   | _ -> fail "invalid_arguments");
  if !docs = "" || !out = "" || !extra <> [] then fail blind_pack_usage;
  match Blind_review.pack_dir ~seed:!seed ~docs_dir:!docs ~out:!out () with
  | Ok summary ->
    print_endline
      (Yojson.Safe.pretty_to_string (Blind_review.pack_summary_to_yojson summary))
  | Error reasons -> fail ("leak_check failed: " ^ String.concat "; " reasons)
  | exception (Blind_review.Refused m | Submission.Refused m) -> fail ("refused: " ^ m)
  | exception Sys_error m -> fail m
;;

let run_blind_score argv =
  let fail m =
    prerr_endline ("mmtender blind-score: " ^ m);
    exit 2
  in
  let key = ref ""
  and docs = ref ""
  and adj = ref ""
  and out = ref ""
  and extra = ref [] in
  let spec =
    [ "--key", Arg.Set_string key, "blind_key.tsv path"
    ; "--docs", Arg.Set_string docs, "directory of ACCESSION.txt or .txt.gz"
    ; "--adjudication", Arg.Set_string adj, "completed adjudication TSV path"
    ; "--out", Arg.Set_string out, "output JSON report path"
    ]
  in
  (try Arg.parse_argv argv spec (fun a -> extra := a :: !extra) blind_score_usage with
   | Arg.Bad m -> fail (List.hd (String.split_on_char '\n' m))
   | Arg.Help m ->
     print_string m;
     exit 0
   | _ -> fail "invalid_arguments");
  if !key = "" || !docs = "" || !adj = "" || !out = "" || !extra <> []
  then fail blind_score_usage;
  match
    Blind_review.score_adjudication
      ~key_path:!key
      ~docs_dir:!docs
      ~adjudication_path:!adj
      ~out_path:!out
  with
  | report ->
    print_endline
      (Yojson.Safe.pretty_to_string (Blind_review.score_report_to_yojson report))
  | exception (Blind_review.Refused m | Submission.Refused m) -> fail ("refused: " ^ m)
  | exception Sys_error m -> fail m
;;

let pilot_usage = "mmtender pilot --docs DIR --out DIR [--synthetic] INDEX..."

let run_pilot argv =
  let fail code =
    prerr_endline ("mmtender pilot: " ^ code);
    exit 2
  in
  let out = ref ""
  and docs = ref ""
  and synthetic = ref false
  and indexes = ref [] in
  let spec =
    [ "--out", Arg.Set_string out, "new or empty output directory"
    ; "--docs", Arg.Set_string docs, "directory of selected ACCESSION.txt or .txt.gz"
    ; "--synthetic", Arg.Set synthetic, "label the pilot output as synthetic"
    ]
  in
  (try Arg.parse_argv argv spec (fun a -> indexes := a :: !indexes) pilot_usage with
   | Arg.Bad _ -> fail "invalid_arguments"
   | Arg.Help m ->
     print_string m;
     exit 0
   | _ -> fail "invalid_arguments");
  if !out = "" || !docs = "" || !indexes = [] then fail "invalid_arguments";
  match R.pilot ~synthetic:!synthetic ~docs:!docs ~out:!out (List.rev !indexes) with
  | json -> print_endline (Yojson.Safe.pretty_to_string json)
  | exception R.Pilot_refused code -> fail code
  | exception _ -> fail "refused_internal_error"
;;

let () =
  let fail m =
    prerr_endline ("mmtender: " ^ m);
    exit 2
  in
  let command, argv =
    match Array.to_list Sys.argv with
    | exe :: (("plan" | "count" | "pilot" | "blind-pack" | "blind-score") as c) :: rest ->
      c, Array.of_list (exe :: rest)
    | _ -> fail usage
  in
  if command = "pilot"
  then run_pilot argv
  else if command = "blind-pack"
  then run_blind_pack argv
  else if command = "blind-score"
  then run_blind_score argv
  else (
    let out = ref ""
    and docs = ref ""
    and at = ref None
    and cost = ref None
    and synthetic = ref false
    and indexes = ref [] in
    let range s =
      let number s =
        if String.for_all (fun c -> (c >= '0' && c <= '9') || c = '.') s
        then float_of_string_opt s
        else None
      in
      match List.map number (String.split_on_char ',' s) with
      | [ Some a; Some b ] when 0. <= a && a <= b -> cost := Some (a, b)
      | _ -> raise (Arg.Bad "--cost takes LOW,HIGH in basis points")
    in
    let instant s =
      if String.length s = 19 && s.[10] = 'T' && Clock.day (String.sub s 0 10) <> None
      then at := Some s
      else raise (Arg.Bad "--at takes YYYY-MM-DDTHH:MM:SS, New York time")
    in
    let spec =
      [ "--out", Arg.Set_string out, "new or empty output directory"
      ; "--docs", Arg.Set_string docs, "directory of ACCESSION.txt or ACCESSION.txt.gz"
      ; ( "--at"
        , Arg.String instant
        , "ignore what could not be used at this New York instant" )
      ; "--cost", Arg.String range, "assumed round-trip cost in bp for events-27h.tsv"
      ; "--synthetic", Arg.Set synthetic, "label the output as synthetic"
      ]
    in
    (try Arg.parse_argv argv spec (fun a -> indexes := a :: !indexes) usage with
     | Arg.Bad m -> fail (List.hd (String.split_on_char '\n' m))
     | Arg.Help m ->
       print_string m;
       exit 0);
    if !out = "" || !indexes = [] || (command = "count" && !docs = "") then fail usage;
    match
      let loaded = R.load R.counted (List.rev !indexes) in
      if command = "plan"
      then R.plan R.counted loaded ~out:!out
      else
        R.count
          R.counted
          { at = !at; synthetic = !synthetic; cost_bp = !cost }
          loaded
          ~docs:!docs
          ~out:!out
    with
    | json -> print_endline (Yojson.Safe.pretty_to_string json)
    | exception (R.Refused m | Edgar_index.Refused m | Submission.Refused m) ->
      fail ("refused: " ^ m)
    | exception Sys_error m -> fail m)
;;

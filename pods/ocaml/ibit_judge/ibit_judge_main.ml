(* ibit_judge: join authorized quote events to a frozen H-1 source manifest and print the
   verdict. Usage is in wiki/systems/ibit-rehearsal.md. Exit codes: 0 ARCHIVE PASS
   (independent review only), 3 HOLD, 4 ARCHIVE KILL, 5 INCONCLUSIVE HOLD, 2 bad
   arguments, 1 the run could not finish. No quote file is opened unless every source-side
   gate passes. *)

module J = Ibit_judge
module V = Ibit_verdict

let usage =
  "ibit_judge --manifest FILE --frozen-digest HEX --quotes DIR --out FILE \
   (--no-additions | --addition LABEL=BP ...) [--rights-resolved] [--clock \
   receipt|exchange-proxy] [--reps 9999] [--domains N]"
;;

let () =
  let manifest = ref "" in
  let digest = ref "" in
  let quotes = ref "" in
  let out = ref "" in
  let rights = ref false in
  let none = ref false in
  let additions = ref [] in
  let clock = ref Ibit_quotes.Receipt_causal in
  let reps = ref None in
  let domains = ref None in
  let fail code msg =
    prerr_endline ("ibit_judge: " ^ msg);
    exit code
  in
  let addition s =
    match String.index_opt s '=' with
    | None -> raise (Arg.Bad "--addition wants LABEL=BP")
    | Some i ->
      let label = String.sub s 0 i
      and bp = String.sub s (i + 1) (String.length s - i - 1) in
      (match Q.of_string bp with
       | bp when label <> "" && Q.sign bp >= 0 && Q.classify bp <> Q.UNDEF ->
         additions := { Ibit_cost.label; bp } :: !additions
       | _ | (exception _) -> raise (Arg.Bad ("bad addition " ^ s)))
  in
  let spec =
    [ "--manifest", Arg.Set_string manifest, "FILE manifest.txt from ibit_handoff"
    ; "--frozen-digest", Arg.Set_string digest, "HEX digest recorded at the freeze"
    ; "--quotes", Arg.Set_string quotes, "DIR of YYYY-MM-DD.jsonl quote events"
    ; "--out", Arg.Set_string out, "FILE for the mm-ibit-judge/1 report"
    ; ( "--rights-resolved"
      , Arg.Set rights
      , " a human has recorded that this target data may be used" )
    ; "--no-additions", Arg.Set none, " no verified extra cost applies"
    ; "--addition", Arg.String addition, "LABEL=BP verified extra cost (repeatable)"
    ; ( "--clock"
      , Arg.Symbol
          ( [ "receipt"; "exchange-proxy" ]
          , fun s -> if s <> "receipt" then clock := Ibit_quotes.Exchange_time_proxy )
      , " availability clock (default receipt; the proxy can only HOLD)" )
    ; "--reps", Arg.Int (fun n -> reps := Some n), "N replications (default 9999)"
    ; "--domains", Arg.Int (fun n -> domains := Some n), "N parallel domains"
    ]
  in
  (try
     Arg.parse_argv Sys.argv spec (fun a -> fail 2 ("unexpected argument " ^ a)) usage
   with
   | Arg.Bad m -> fail 2 m
   | Arg.Help m ->
     print_string m;
     exit 0);
  List.iter
    (fun (n, v) -> if !v = "" then fail 2 ("missing " ^ n ^ "\n" ^ usage))
    [ "--manifest", manifest
    ; "--frozen-digest", digest
    ; "--quotes", quotes
    ; "--out", out
    ];
  if !none = (!additions <> [])
  then fail 2 "give exactly one of --no-additions and --addition";
  if Option.fold ~none:false ~some:(fun n -> n < 1) !reps then fail 2 "--reps below 1";
  let read p = In_channel.with_open_bin p In_channel.input_all in
  let m =
    match Ibit_manifest.parse (read !manifest) with
    | Ok m -> m
    | Error e -> fail 2 (!manifest ^ ": " ^ e)
    | exception Sys_error e -> fail 2 e
  in
  let day d =
    let p = Filename.concat !quotes (Ibit_quote_file.file_name d) in
    match read p with
    | s -> Ibit_quote_file.of_bytes s
    | exception Sys_error _ -> Error "no quote file"
  in
  let r =
    J.run
      ?reps:!reps
      ?domains:!domains
      ~clock:!clock
      { J.rights_resolved = !rights; additions = List.rev !additions }
      ~frozen_digest:!digest
      m
      ~quotes:day
  in
  (try
     let tmp = !out ^ ".tmp" in
     Out_channel.with_open_bin tmp (fun oc ->
       Out_channel.output_string oc (Yojson.Safe.pretty_to_string r.report ^ "\n"));
     Sys.rename tmp !out
   with
   | Sys_error e -> fail 1 e);
  let show (l : V.finding list) =
    List.iter
      (fun (f : V.finding) ->
         Printf.printf "  %s %s: %s\n" (V.outcome_name f.outcome) f.name f.detail)
      l
  in
  print_endline (V.verdict_name r.decision.verdict);
  if not r.targets_requested then print_endline "  targets not requested";
  match r.decision.verdict with
  | V.Archive_pass -> exit 0
  | V.Hold l ->
    show l;
    exit 3
  | V.Archive_kill l ->
    show l;
    exit 4
  | V.Inconclusive_hold l ->
    show l;
    exit 5
;;

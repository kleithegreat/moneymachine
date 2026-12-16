(* gen13f: write a synthetic 13F extract (synth13f.mli) for mm13f or bench13f. Synthetic only; no network.

   gen13f --out DIR [--seed N] [--managers N] [--quarters N] [--mean-rows N] [--max-rows N] [--cusips N]
          [--clean] [--crlf] [--bom] [--amendment-overflow]
   gen13f --out DIR --amendment-chain N

   Writes DIR/submissions.tsv, DIR/holdings.tsv and DIR/splits.tsv and prints the line counts as JSON. Refuses,
   exiting 2 before writing anything, if any of them exists. *)

let () =
  let c = ref Synth13f.default
  and out = ref ""
  and crlf = ref false
  and bom = ref false
  and chain = ref 0 in
  let int f = Arg.Int (fun n -> c := f !c n) in
  Arg.parse
    [ "--out", Arg.Set_string out, "output directory (must exist)"
    ; "--seed", int (fun c n -> { c with seed = n }), "seed"
    ; "--managers", int (fun c n -> { c with managers = n }), "filers"
    ; "--quarters", int (fun c n -> { c with quarters = n }), "report periods (<= 70)"
    ; ( "--mean-rows"
      , int (fun c n -> { c with mean_rows = n })
      , "mean rows per holdings report" )
    ; "--max-rows", int (fun c n -> { c with max_rows = n }), "rows cap per filing"
    ; "--cusips", int (fun c n -> { c with cusips = n }), "CUSIP universe size"
    ; ( "--clean"
      , Arg.Unit (fun () -> c := { !c with anomalies = false })
      , "no planted anomalies" )
    ; "--crlf", Arg.Set crlf, "CR LF line ends"
    ; "--bom", Arg.Set bom, "UTF-8 byte-order mark before each header"
    ; ( "--amendment-overflow"
      , Arg.Unit (fun () -> c := { !c with amendment_overflow = true })
      , "some amendment numbers too long for an int, or zero-padded" )
    ; ( "--amendment-chain"
      , Arg.Set_int chain
      , "write one manager's N filings for one period instead (synth13f.mli)" )
    ]
    (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
    "gen13f --out DIR [options]";
  if !out = ""
  then (
    prerr_endline "gen13f: --out is required";
    exit 2);
  let ns, nh =
    try
      if !chain > 0
      then (
        Synth13f.write_amendment_chain !chain !out;
        !chain, !chain)
      else Synth13f.write_files ~crlf:!crlf ~bom:!bom !c !out
    with
    | Sys_error msg ->
      prerr_endline ("gen13f: " ^ msg);
      exit 2
  in
  Printf.printf "{\"submission_lines\": %d, \"holding_lines\": %d}\n" ns nh
;;

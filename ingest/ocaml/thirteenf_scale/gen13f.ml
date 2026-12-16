(* gen13f: write a synthetic 13F extract (synth13f.mli) for mm13f or bench13f. Synthetic only; no network.

   gen13f --out DIR [--seed N] [--managers N] [--quarters N] [--mean-rows N] [--max-rows N] [--cusips N]
          [--clean] [--crlf] [--bom]

   Writes DIR/submissions.tsv, DIR/holdings.tsv and DIR/splits.tsv and prints the line counts as JSON. *)

let () =
  let c = ref Synth13f.default
  and out = ref ""
  and crlf = ref false
  and bom = ref false in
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
    ]
    (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
    "gen13f --out DIR [options]";
  if !out = ""
  then (
    prerr_endline "gen13f: --out is required";
    exit 2);
  let ns, nh = Synth13f.write_files ~crlf:!crlf ~bom:!bom !c !out in
  Printf.printf "{\"submission_lines\": %d, \"holding_lines\": %d}\n" ns nh
;;

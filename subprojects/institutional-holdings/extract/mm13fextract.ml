(* mm13fextract: SEC 13F data-set archives to price-stripped extracts (thirteenf_extract.mli). No network.

   mm13fextract --out DIR [--receipts R.tsv] ARCHIVE...

   Exit 0 when written, 2 when refused. A refusal leaves no output. *)

module X = Thirteenf_extract

let usage = "mm13fextract --out DIR [--receipts R.tsv] ARCHIVE..."

let () =
  let out = ref ""
  and receipts = ref ""
  and archives = ref [] in
  Arg.parse
    [ "--out", Arg.Set_string out, "existing output directory"
    ; ( "--receipts"
      , Arg.Set_string receipts
      , "optional TSV: ACCESSION_NUMBER, ACCEPTANCE_DATETIME, RECEIVED_AT" )
    ]
    (fun a -> archives := a :: !archives)
    usage;
  let fail m =
    prerr_endline ("mm13fextract: " ^ m);
    exit 2
  in
  if !out = "" || !archives = [] then fail usage;
  match
    X.run
      ?receipts:(if !receipts = "" then None else Some !receipts)
      ~out:!out
      (List.rev !archives)
  with
  | r -> print_endline (Yojson.Safe.pretty_to_string (X.report_to_json r))
  | exception X.Refused m -> fail ("refused: " ^ m)
  | exception Sys_error m -> fail m
;;

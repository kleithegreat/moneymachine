(* gen13fworld: a synthetic multi-quarter 13F market in the SEC data sets' raw shape (thirteenf_world.mli).

   gen13fworld --out DIR [--seed N --families N --herds N --securities N --positions N --follow-pct N
                          --lag-jitter N --quarters N --regular --folders] *)

module W = Thirteenf_world

let () =
  let out = ref "" in
  let c = ref W.default in
  let folders = ref false in
  let int f = Arg.Int (fun n -> c := f !c n) in
  let usage = "gen13fworld --out DIR [options]" in
  Arg.parse
    [ "--out", Arg.Set_string out, "existing directory for the archives and receipts.tsv"
    ; "--seed", int (fun c seed -> { c with seed }), "seed"
    ; "--families", int (fun c families -> { c with families }), "manager families"
    ; "--herds", int (fun c herds -> { c with herds }), "herds"
    ; "--securities", int (fun c securities -> { c with securities }), "securities"
    ; "--positions", int (fun c positions -> { c with positions }), "mean positions"
    ; ( "--follow-pct"
      , int (fun c follow_pct -> { c with follow_pct })
      , "chance of following the herd; 0 is the null" )
    ; ( "--lag-jitter"
      , int (fun c lag_jitter -> { c with lag_jitter })
      , "lag jitter in days" )
    ; "--quarters", int (fun c quarters -> { c with quarters }), "report periods, 3 to 6"
    ; ( "--regular"
      , Arg.Unit (fun () -> c := { !c with irregular = false })
      , "no irregular filings" )
    ; "--folders", Arg.Set folders, "folders of TSVs instead of ZIPs"
    ]
    (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
    usage;
  if !out = ""
  then (
    prerr_endline usage;
    exit 2);
  match W.write ~zip:(not !folders) (W.generate !c) !out with
  | paths -> List.iter print_endline paths
  | exception (Invalid_argument m | Sys_error m) ->
    prerr_endline ("gen13fworld: " ^ m);
    exit 2
;;

(* mm13fstages: mm13freconcile's stages in mm13frebuild's format (reconcile_stages.mli). No network, no prices.

   mm13fstages --data DIR --period YYYY-MM-DD --out DIR

   Writes DIR/all, com, continuing and both, prints their counts and the rows its reader set aside, and exits 2
   when refused. The directories hold identifiers and stay local; what is printed does not. *)

open Thirteenf_rebuild

let fail m =
  prerr_endline ("mm13fstages: " ^ m);
  exit 2
;;

let () =
  let data = ref ""
  and period = ref ""
  and out = ref "" in
  let usage = "mm13fstages --data DIR --period YYYY-MM-DD --out DIR" in
  Arg.parse
    [ "--data", Arg.Set_string data, "mm13fextract's output directory"
    ; "--period", Arg.Set_string period, "quarter end"
    ; "--out", Arg.Set_string out, "new output directory"
    ]
    (fun a -> raise (Arg.Bad ("unexpected " ^ a)))
    usage;
  if !data = "" || !period = "" || !out = "" then fail usage;
  Gc.set { (Gc.get ()) with minor_heap_size = 4_194_304; space_overhead = 120 };
  try
    Outputs.check ~inputs:[ !data ] [ "--out", !out ];
    let loaded = Reconcile_stages.load ~data:!data ~period:!period in
    Sys.mkdir !out 0o755;
    let inputs = Stages.inputs_hash !data in
    let one (c : Recipe.convention) =
      let events, decided, adjusted, raw, ties =
        Reconcile_stages.write
          loaded
          ~convention:c.name
          ~inputs
          ~dir:(Filename.concat !out c.name)
      in
      ( c.name
      , `Assoc
          [ "events", `Int events
          ; "decided", `Int decided
          ; "adjusted_correct", `Int adjusted
          ; "raw_correct", `Int raw
          ; "raw_ties", `Int ties
          ] )
    in
    let conventions = List.map one Recipe.conventions in
    print_endline
      (Yojson.Safe.pretty_to_string
         (`Assoc
             [ "period", `String !period
             ; "inputs", `String inputs
             ; "conventions", `Assoc conventions
             ; ( "set_aside_by_reader"
               , `Assoc
                   (List.map
                      (fun (k, n) -> k, `Int n)
                      (Reconcile_stages.set_aside loaded)) )
             ]))
  with
  | Thirteenf_data.Refused m
  | Stages.Refused m
  | Outputs.Refused m
  | Invalid_argument m
  | Sys_error m -> fail m
  | Thirteenf.Fatal m -> fail ("refused: " ^ m)
;;

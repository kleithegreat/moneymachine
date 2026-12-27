(* Standalone synthetic calibration; see calibration.ml for the frozen design. *)
let () =
  match Sys.argv with
  | [| _ |] ->
    Yojson.Safe.pretty_to_channel stdout (Calibration.report ());
    print_newline ()
  | _ ->
    prerr_endline "usage: calibrate";
    exit 2
;;

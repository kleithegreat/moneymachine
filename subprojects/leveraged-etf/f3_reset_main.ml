(* CLI for the F3 reset equations; the arithmetic and its tests live in the
   [f3_reset] library so the checked input boundary (f3_input/) can reuse them. *)

let () =
  match Sys.argv with
  | [| _ |] -> F3_reset.print_report ()
  | [| _; "--test" |] -> F3_reset.run_tests ()
  | _ ->
    prerr_endline "usage: f3-reset [--test]";
    exit 2
;;

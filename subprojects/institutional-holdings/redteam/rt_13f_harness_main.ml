open Rt_13f_harness

let () =
  let seeds = List.init (int_of_string Sys.argv.(1)) succ in
  let get = run ~seeds ~families:(int_of_string Sys.argv.(2)) cases in
  List.iter
    (fun (case, _) ->
       let _, _, n = get case "graph" in
       Printf.printf "%-28s decided %5d" case n;
       List.iter
         (fun arm -> Printf.printf "  %s %.1f%%" arm (accuracy (get case arm)))
         arms_shown;
       print_newline ())
    cases
;;

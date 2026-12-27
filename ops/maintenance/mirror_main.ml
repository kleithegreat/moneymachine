(* The deployed `mirror` program (wiki/cluster.md §5); no fault hook is set. *)
let () = Mirror.main (List.tl (Array.to_list Sys.argv))

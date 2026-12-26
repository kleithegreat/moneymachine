(* Dense hours are parsed into many short-lived values; collecting sooner than the default
   (120) cuts peak memory by about two fifths for a tenth more time. *)
let () = Gc.set { (Gc.get ()) with space_overhead = 40 }
let () = exit (Ibit_handoff_cli.run Sys.argv)

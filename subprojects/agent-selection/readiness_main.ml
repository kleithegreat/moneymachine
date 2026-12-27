let () =
  match Sys.argv with
  | [| _; "--test" |] ->
    Readiness.test ();
    Blind.test ();
    Slots.test ();
    Array.iteri
      (fun i _ -> assert (Slots.index (Blind.name i) = Some i))
      Readiness.grammar;
    Proposal_lock.test ();
    S4b_cli.test ()
  | [| _; "--diversity" |] -> Readiness.diversity ()
  | [| _; "--power" |] -> S4b_cli.power ()
  | [| _ |] -> Readiness.run ()
  | argv -> exit (S4b_cli.main argv)
;;

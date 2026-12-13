let () =
  match Sys.argv with
  | [| _; "--test" |] ->
    Readiness.test ();
    Blind.test ();
    Slots.test ();
    Array.iteri
      (fun i _ -> assert (Slots.index (Blind.name i) = Some i))
      Readiness.grammar;
    Proposal_lock.test ()
  | [| _; "--diversity" |] -> Readiness.diversity ()
  | [| _ |] -> Readiness.run ()
  | _ -> failwith "usage: readiness [--test|--diversity]"
;;

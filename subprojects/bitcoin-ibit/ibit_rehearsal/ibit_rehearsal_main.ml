(* ibit_rehearsal [--only NAME] [--reps N] [--json PATH]: run the planted scenarios and
   print each verdict beside the expected one. Exit 0 only if every verdict matches. *)

module R = Ibit_rehearsal
module V = Ibit_verdict

let () =
  let only = ref []
  and json = ref None
  and reps = ref None in
  Arg.parse
    [ ( "--only"
      , Arg.String (fun s -> only := s :: !only)
      , "NAME run one scenario (repeatable)" )
    ; ( "--json"
      , Arg.String (fun s -> json := Some s)
      , "PATH write the mm-ibit-rehearsal/1 report" )
    ; "--reps", Arg.Int (fun n -> reps := Some n), "N placebo replications (default 9999)"
    ]
    (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
    "ibit_rehearsal [--only NAME] [--reps N] [--json PATH]";
  let chosen =
    match !only with
    | [] -> R.scenarios
    | names ->
      List.iter
        (fun n ->
           if not (List.exists (fun (s : R.scenario) -> s.name = n) R.scenarios)
           then (
             prerr_endline ("unknown scenario " ^ n);
             exit 2))
        names;
      List.filter (fun (s : R.scenario) -> List.mem s.name names) R.scenarios
  in
  print_endline "synthetic fixtures only: no verdict below is evidence about any market";
  let results =
    List.map
      (fun sc ->
         let r = R.run ?reps:!reps sc in
         let why =
           match r.decision.verdict with
           | V.Hold fs | V.Archive_kill fs | V.Inconclusive_hold fs ->
             String.concat
               "; "
               (List.map (fun (f : V.finding) -> f.name ^ ": " ^ f.detail) fs)
           | V.Archive_pass -> "every required finding passed"
         in
         Printf.printf
           "%-22s %-18s expected %-18s %s\n  %s\n%!"
           sc.name
           (V.verdict_name r.decision.verdict)
           (R.expected_name sc.expected)
           (if r.matches then "ok" else "MISMATCH")
           why;
         r)
      chosen
  in
  Option.iter (fun p -> Yojson.Safe.to_file p (R.report results)) !json;
  exit (if List.for_all (fun (r : R.result) -> r.matches) results then 0 else 1)
;;

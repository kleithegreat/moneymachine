(* ibit_archive_rehearsal: synthetic exchange archive to verdict through the production
   interfaces. Exit 0 only when every case run gives its expected verdict. Cases sharing an
   archive share one source run (about three minutes and 3.5 GB each); run several faulty
   archives as separate processes. Usage: wiki/systems/ibit-rehearsal.md. *)

module A = Ibit_archive_rehearsal

let usage =
  "ibit_archive_rehearsal [--only CASE ...] [--clean-only] [--tars DIR] [--out DIR] \
   [--fast-gap S] [--reps N] [--domains N]"
;;

let write dir name s =
  Out_channel.with_open_bin (Filename.concat dir name) (fun o -> output_string o s)
;;

let () =
  let only = ref []
  and clean = ref false
  and tars = ref ""
  and out = ref ""
  and gap = ref None
  and reps = ref None
  and domains = ref None in
  Arg.parse
    [ ( "--only"
      , Arg.String (fun s -> only := s :: !only)
      , "CASE run one case (repeatable; default all)" )
    ; "--clean-only", Arg.Set clean, " only the cases on the unaltered archive"
    ; ( "--tars"
      , Arg.Set_string tars
      , "DIR (existing, empty) to store the archive compressed and read it back" )
    ; "--out", Arg.Set_string out, "DIR for the frozen files and each case's report"
    ; ( "--fast-gap"
      , Arg.Float (fun g -> gap := Some g)
      , "S fast-era book spacing (default 0.56)" )
    ; "--reps", Arg.Int (fun n -> reps := Some n), "N placebo replications (default 9999)"
    ; "--domains", Arg.Int (fun n -> domains := Some n), "N parallel domains"
    ]
    (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
    usage;
  if !tars <> "" && not (Sys.is_directory !tars && Sys.readdir !tars = [||])
  then (
    prerr_endline "--tars must be an empty directory";
    exit 2);
  List.iter
    (fun n ->
       if not (List.exists (fun (c : A.case) -> c.name = n) A.cases)
       then (
         prerr_endline ("unknown case " ^ n);
         exit 2))
    !only;
  let chosen =
    List.filter
      (fun (c : A.case) ->
         (!only = [] || List.mem c.name !only) && ((not !clean) || c.archive = A.Clean))
      A.cases
  in
  print_endline "synthetic market only: no verdict below is evidence about any market";
  let save name j =
    if !out <> "" then write !out name (Yojson.Safe.pretty_to_string j ^ "\n")
  in
  let archives =
    List.fold_left
      (fun l (c : A.case) -> if List.mem c.archive l then l else l @ [ c.archive ])
      []
      chosen
  in
  let ok = ref true in
  List.iter
    (fun archive ->
       let mine = List.filter (fun (c : A.case) -> c.archive = archive) chosen in
       let label = if archive = A.Clean then "clean" else (List.hd mine).name in
       match
         A.source
           ?fast_gap_s:!gap
           ?tar_dir:(if !tars = "" then None else Some !tars)
           archive
       with
       | Error e ->
         ok := false;
         Printf.printf "%-22s source stage could not finish: %s\n%!" label e
       | Ok src ->
         Printf.printf
           "source %-15s %s, manifest %s, %.0f s\n%!"
           label
           (if src.ready then "ready_for_target_join" else "hold")
           src.digest
           src.seconds;
         if !out <> "" then write !out ("manifest-" ^ label ^ ".txt") src.manifest;
         save ("handoff-" ^ label ^ ".json") src.handoff;
         save ("source-" ^ label ^ ".json") src.provenance;
         List.iter
           (fun (c : A.case) ->
              let o = A.judge ?reps:!reps ?domains:!domains src c in
              if not o.matches then ok := false;
              Printf.printf
                "%-22s %-40s expected %-32s %s, %d sessions of quotes read, %.0f s\n%!"
                c.name
                o.verdict
                (A.expected_name c.expected)
                (if o.matches then "ok" else "MISMATCH")
                o.sessions_requested
                o.seconds;
              List.iter
                (fun (n, d) ->
                   Printf.printf
                     "    %s: %s\n"
                     n
                     (if String.length d > 220 then String.sub d 0 220 ^ "..." else d))
                o.decided_by;
              save ("case-" ^ c.name ^ ".json") (A.outcome_json o);
              Option.iter (save ("freeze-" ^ label ^ ".json")) o.freeze)
           mine)
    archives;
  exit (if !ok then 0 else 1)
;;

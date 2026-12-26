(* Writes a synthetic archive for scale runs of ibit_handoff.

   ibit_handoff_synth DIR FIRST DAYS small|average PART_BYTES|raw

   FIRST is YYYY-MM-DD. DIR must exist and be empty. With [raw], DIR gets fills/ and books/
   as --root expects; otherwise two tars cut into parts, for --tar. DIR/sessions.txt lists
   the weekdays, for --sessions. *)

module G = Ibit_handoff_gen
module S = Ibit_source

let () =
  match Sys.argv with
  | [| _; dir; first; days; size; form |] ->
    let first = Option.get (Hl_flow_shock.days_of_date first) in
    let days = int_of_string days in
    let c =
      match size with
      | "small" -> G.small
      | "average" -> G.average
      | _ -> failwith "size is small or average"
    in
    let hours = G.hours ~first ~days in
    if Sys.readdir dir <> [||] then failwith (dir ^ " is not empty");
    let put path s = Out_channel.with_open_bin path (fun oc -> output_string oc s) in
    (match form with
     | "raw" ->
       let mk p = if not (Sys.file_exists p) then Sys.mkdir p 0o755 in
       mk (Filename.concat dir "fills");
       mk (Filename.concat dir "books");
       List.iter
         (fun h ->
            let p = Filename.concat dir (S.canonical_path h) in
            mk (Filename.dirname p);
            put p (G.text c h))
         hours
     | bytes ->
       let part_bytes = int_of_string bytes in
       let tars =
         Ibit_archive_synth.write ~part_bytes ~dir ~coin:"BTC" ~hours (G.text c)
       in
       List.iter (fun parts -> print_endline ("--tar " ^ String.concat "," parts)) tars);
    put
      (Filename.concat dir "sessions.txt")
      (String.concat
         ""
         (List.init days (fun d ->
            let day = first + d in
            let y, m, dd = Hl_flow_shock.civil_of_days day in
            match Hl_flow_shock.weekday day with
            | 0 | 6 -> ""
            | _ -> Printf.sprintf "%04d-%02d-%02d\n" y m dd)))
  | _ ->
    prerr_endline "ibit_handoff_synth DIR FIRST DAYS small|average PART_BYTES|raw";
    exit 2
;;

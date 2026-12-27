(* CLI over F3_lab. Synthetic worlds only: it takes no input file. *)

let usage () =
  prerr_endline
    "usage: f3-lab report [--seeds N] [--sessions N] [--jobs N] [--json FILE] [--table \
     A..F]\n\
    \       f3-lab power\n\
    \       f3-lab session SEED INDEX";
  exit 2
;;

let positive s =
  match int_of_string_opt s with
  | Some n when n > 0 -> n
  | _ -> usage ()
;;

let report args =
  let rec parse (size : F3_lab.size) jobs json only = function
    | [] -> size, jobs, json, only
    | "--seeds" :: n :: tl -> parse { size with seeds = positive n } jobs json only tl
    | "--sessions" :: n :: tl ->
      parse { size with sessions = positive n } jobs json only tl
    | "--jobs" :: n :: tl -> parse size (positive n) json only tl
    | "--json" :: f :: tl -> parse size jobs (Some f) only tl
    | "--table" :: t :: tl when String.length t = 1 ->
      parse size jobs json (Some t.[0]) tl
    | _ -> usage ()
  in
  let size, jobs, json, only =
    parse
      { F3_lab.seeds = 4; sessions = 250 }
      (min 8 (Domain.recommended_domain_count ()))
      None
      None
      args
  in
  let tables =
    List.filter
      (fun (t : F3_lab.table) ->
         Option.fold ~none:true ~some:(Char.equal t.title.[0]) only)
      F3_lab.tables
  in
  if tables = [] then usage ();
  let cells = List.concat_map (fun (t : F3_lab.table) -> t.cells) tables in
  let results = ref (F3_lab.run_all ~jobs size cells) in
  Printf.printf
    "Synthetic worlds only: no table is evidence about any market.\n\
     %d worlds of %d sessions per row. q_trade, robust and pairs are shares of scheduled \
     sessions or pairs.\n\n"
    size.seeds
    size.sessions;
  let by_table =
    List.map
      (fun (t : F3_lab.table) ->
         let n = List.length t.cells in
         let mine = List.filteri (fun i _ -> i < n) !results in
         results := List.filteri (fun i _ -> i >= n) !results;
         List.iter print_endline (F3_lab.render t mine);
         t.title, mine)
      tables
  in
  Option.iter
    (fun file ->
       let doc =
         `Assoc
           [ "synthetic", `Bool true
           ; "seeds", `Int size.seeds
           ; "sessions_per_world", `Int size.sessions
           ; ( "tables"
             , `List
                 (List.map
                    (fun (title, rs) ->
                       `Assoc
                         [ "title", `String title
                         ; "rows", `List (List.map F3_lab.result_to_json rs)
                         ])
                    by_table) )
           ]
       in
       Out_channel.with_open_text file (fun oc ->
         Yojson.Safe.pretty_to_channel oc doc;
         output_char oc '\n'))
    json
;;

let () =
  match List.tl (Array.to_list Sys.argv) with
  | "report" :: args -> report args
  | [ "power" ] -> List.iter print_endline (F3_lab.power_report ())
  | [ "session"; seed; index ] ->
    (match int_of_string_opt index with
     | Some index when index >= 0 ->
       (match F3_lab.session_report ~seed:(positive seed) ~index with
        | Ok lines -> List.iter print_endline lines
        | Error m ->
          prerr_endline m;
          exit 1)
     | _ -> usage ())
  | _ -> usage ()
;;

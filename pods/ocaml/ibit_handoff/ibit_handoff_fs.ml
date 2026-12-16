(* File-system side of the desktop handoff: find hour files under a root, read them,
   write outputs atomically. Day directories outside the archival interval are skipped
   by name and never listed or opened. *)

module R = Ibit_replay

type scan =
  { found : (R.file * string) list (** file and its path on disk, canonical order *)
  ; skipped : (string * string) list (** path relative to the root, reason *)
  }

let has_kind kind p =
  match Unix.lstat p with
  | stat -> stat.st_kind = kind
  | exception Unix.Unix_error _ -> false
;;

let is_dir = has_kind Unix.S_DIR
let is_file = has_kind Unix.S_REG

let sorted_entries dir =
  let a = Sys.readdir dir in
  Array.sort compare a;
  Array.to_list a
;;

let scan ~root =
  let skipped = ref [] in
  let found = ref [] in
  let errors = ref [] in
  let skip p why = skipped := (p, why) :: !skipped in
  List.iter
    (fun (kind, sub) ->
       let base = Filename.concat root sub in
       if not (is_dir root && is_dir base)
       then errors := Printf.sprintf "missing directory %s" base :: !errors
       else
         List.iter
           (fun day_name ->
              let rel = sub ^ "/" ^ day_name in
              let dpath = Filename.concat base day_name in
              match Ibit_handoff.day_of_dir day_name with
              | None -> skip rel "not a day directory"
              | Some d when not (Ibit_handoff.admissible_day d) ->
                skip rel "outside the archival interval"
              | Some _ when not (is_dir dpath) ->
                errors := ("expected a day directory: " ^ rel) :: !errors
              | Some date ->
                List.iter
                  (fun name ->
                     let p = Filename.concat dpath name in
                     match Ibit_handoff.hour_of_name name with
                     | None -> skip (rel ^ "/" ^ name) "not an hour file"
                     | Some _ when not (is_file p) ->
                       errors := ("expected a regular hour file: " ^ p) :: !errors
                     | Some hour -> found := ({ R.kind; date; hour }, p) :: !found)
                  (sorted_entries dpath))
           (sorted_entries base))
    [ R.Fills, "fills"; R.Books, "books" ];
  (* Two names for one hour, such as 7.jsonl and 07.jsonl, or 20260610 and
     2026-06-10, are refused rather than read twice. *)
  let tbl = Hashtbl.create 1024 in
  List.iter
    (fun (f, p) ->
       match Hashtbl.find_opt tbl f with
       | Some q ->
         errors := Printf.sprintf "two files for one hour: %s and %s" q p :: !errors
       | None -> Hashtbl.replace tbl f p)
    !found;
  if !errors <> []
  then Error (List.sort compare !errors)
  else (
    let order ((a : R.file), _) ((b : R.file), _) =
      let rank = function
        | R.Fills -> 0
        | R.Books -> 1
      in
      compare (a.date, a.hour, rank a.kind) (b.date, b.hour, rank b.kind)
    in
    Ok { found = List.sort order !found; skipped = List.rev !skipped })
;;

let read_file p = In_channel.with_open_bin p In_channel.input_all

let source scan =
  let paths = Hashtbl.create 1024 in
  List.iter (fun (f, p) -> Hashtbl.replace paths f p) scan.found;
  (* A staged tree may have been replaced between passes. *)
  let read f =
    let p = Hashtbl.find paths f in
    let day = Filename.dirname p in
    let base = Filename.dirname day in
    if not (is_dir (Filename.dirname base) && is_dir base && is_dir day && is_file p)
    then raise (Sys_error ("invalid archive path: " ^ p));
    read_file p
  in
  { Ibit_handoff.files = List.map fst scan.found; read }
;;

(* Write [name] under [dir] by renaming a completed temporary file, so an interrupted
   run never leaves a partial output under the final name. *)
let write_atomic ~dir name contents =
  let final = Filename.concat dir name in
  let tmp = final ^ ".tmp" in
  Out_channel.with_open_bin tmp (fun oc -> Out_channel.output_string oc contents);
  Sys.rename tmp final
;;

let outputs = [ "report.json"; "manifest.txt" ]

(* Remove earlier outputs first: a run that then stops leaves no report that could be
   mistaken for its own. *)
let clear ~dir =
  List.iter
    (fun n ->
       List.iter
         (fun p -> if Sys.file_exists p then Sys.remove p)
         [ Filename.concat dir n; Filename.concat dir n ^ ".tmp" ])
    outputs
;;

let write ~dir (o : Ibit_handoff.outcome) ~skipped =
  let report =
    match o.report with
    | `Assoc l ->
      `Assoc
        (l
         @ [ ( "skipped"
             , `List
                 (List.map
                    (fun (p, why) -> `Assoc [ "path", `String p; "reason", `String why ])
                    skipped) )
           ])
    | j -> j
  in
  (* The manifest first: a report on disk always has its manifest beside it. *)
  (match o.manifest with
   | Some m -> write_atomic ~dir "manifest.txt" (Ibit_manifest.render m)
   | None -> ());
  write_atomic ~dir "report.json" (Yojson.Safe.pretty_to_string report ^ "\n")
;;

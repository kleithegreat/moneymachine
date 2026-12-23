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

(* The path of an hour, checked again: a staged tree may have been replaced between
   passes. *)
let locate scan =
  let paths = Hashtbl.create 1024 in
  List.iter (fun (f, p) -> Hashtbl.replace paths f p) scan.found;
  fun f ->
    let p = Hashtbl.find paths f in
    let day = Filename.dirname p in
    let base = Filename.dirname day in
    if not (is_dir (Filename.dirname base) && is_dir base && is_dir day && is_file p)
    then raise (Sys_error ("invalid archive path: " ^ p));
    p
;;

let source scan =
  let path = locate scan in
  { Ibit_handoff.files = List.map fst scan.found; read = (fun f -> read_file (path f)) }
;;

(* The same files as a bounded hour source: one buffer and one line in memory. *)
let hours scan =
  let path = locate scan in
  let module S = Ibit_source in
  let chunks f each =
    In_channel.with_open_bin (path f) (fun ic ->
      let b = Bytes.create 65_536 in
      let rec go () =
        match In_channel.input ic b 0 (Bytes.length b) with
        | 0 -> ()
        | n ->
          each b n;
          go ()
      in
      go ())
  in
  let read f line =
    let sp = S.Splitter.create line in
    match
      chunks f (fun b n -> S.Splitter.feed sp b 0 n);
      S.Splitter.finish sp
    with
    | logical, lines -> Ok { S.path = S.canonical_path f; logical; lines; stored = None }
    | exception S.Splitter.Over m ->
      Error { S.where = S.canonical_path f; fault = S.Too_large m }
  in
  let recheck f (before : S.summary) =
    match read f (fun _ _ -> ()) with
    | Ok s when s.logical = before.logical -> Ok ()
    | Ok _ -> Error { S.where = before.path; fault = S.Changed "bytes differ" }
    | Error e -> Error e
  in
  S.make ~hours:(List.map fst scan.found) ~iter:read ~recheck
;;

(* What the tree looked like: one line per hour file with its size. *)
let listing scan =
  String.concat
    ""
    (List.map
       (fun (f, p) ->
          Printf.sprintf "%s\t%d\n" (Ibit_handoff.canonical_path f) (Unix.stat p).st_size)
       scan.found)
;;

(* Write [name] under [dir] by renaming a completed temporary file, so an interrupted
   run never leaves a partial output under the final name. *)
let write_atomic ~dir name contents =
  let final = Filename.concat dir name in
  let tmp = final ^ ".tmp" in
  Out_channel.with_open_bin tmp (fun oc ->
    Out_channel.output_string oc contents;
    Out_channel.flush oc;
    Unix.fsync (Unix.descr_of_out_channel oc));
  Sys.rename tmp final
;;

let outputs = [ "report.json"; "manifest.txt"; "source.json" ]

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

let with_field k v = function
  | `Assoc l -> `Assoc (l @ [ k, v ])
  | j -> j
;;

let write ?(volumes = []) ~dir (o : Ibit_handoff.outcome) ~skipped =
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
  (* The report last: a report on disk always has the other files beside it. *)
  (match o.manifest with
   | Some m -> write_atomic ~dir "manifest.txt" (Ibit_manifest.render m)
   | None -> ());
  let volumes =
    `List
      (List.map
         (fun (v : Ibit_archive.volume) ->
            `Assoc
              [ "file", `String v.file
              ; "bytes", `Int v.bytes
              ; ( "sha256"
                , match v.sha256 with
                  | Some s -> `String s
                  | None -> `Null )
              ])
         volumes)
  in
  write_atomic
    ~dir
    "source.json"
    (Yojson.Safe.pretty_to_string (with_field "volumes" volumes o.provenance) ^ "\n");
  write_atomic ~dir "report.json" (Yojson.Safe.pretty_to_string report ^ "\n")
;;

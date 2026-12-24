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

let sync_dir dir =
  let fd = Unix.openfile dir [ O_RDONLY; O_CLOEXEC ] 0 in
  Fun.protect ~finally:(fun () -> Unix.close fd) (fun () -> Unix.fsync fd)
;;

(* What only the freeze step writes ([Ibit_freeze_cli], which depends on this library). It
   writes the record last, so the other two still tell a freeze that has lost it. *)
let markers = [ "pretarget.json"; "freeze.json"; "freeze.md" ]
let outputs = [ "report.json"; "manifest.txt"; "source.json" ]

(* Anything under this name, a dangling link included. A name that cannot be looked up
   counts as taken. *)
let taken p =
  match Unix.lstat p with
  | _ -> true
  | exception Unix.Unix_error (ENOENT, _, _) -> false
  | exception Unix.Unix_error _ -> true
;;

(* The freeze markers in [dir]. A marker counts whatever it is, even empty, broken, a link
   or a directory: a damaged freeze is still evidence. *)
let sealed ~dir = List.filter (fun n -> taken (Filename.concat dir n)) markers

let sealed_text ~dir l =
  Printf.sprintf "%s holds %s: a freeze is never written to" dir (String.concat ", " l)
;;

let sha256 s = Digestif.SHA256.(to_hex (digest_string s))
let hash_field = "output_sha256"
let render l = Yojson.Safe.pretty_to_string (`Assoc l) ^ "\n"

(* A JSON output: its last field is the SHA-256 of the text without that field, the form
   every later H-1 step uses ([Ibit_outputs], which this library can't depend on). It
   finds accidents and edits; anyone can compute it. *)
let sealed_json l = render (l @ [ hash_field, `String (sha256 (render l)) ])

(* The fields of a JSON output with this schema whose text still has its hash. Writing the
   fields again also finds what parsing forgives: comments, spacing, text after the
   object. *)
let own_json schema text =
  match Yojson.Safe.from_string text with
  | `Assoc l ->
    let fields = List.filter (fun (k, _) -> k <> hash_field) l in
    if
      List.filter (fun (k, _) -> k = "schema") fields = [ "schema", `String schema ]
      && sealed_json fields = text
    then Ok fields
    else Error ()
  | _ -> Error ()
;;

(* The manifest digest that an earlier output [name] with this text belongs to ([None]: a
   run without a manifest), or [Error] when the text is not, to the byte, what this tool
   wrote. *)
let run_of name text =
  match name with
  | "manifest.txt" ->
    (match Ibit_manifest.parse text with
     | Ok m when Ibit_manifest.render m = text -> Ok (Some (Ibit_manifest.digest m))
     | _ -> Error ())
  | "report.json" ->
    Result.bind (own_json "mm-ibit-handoff/1" text) (fun l ->
      match List.assoc_opt "manifest" l with
      | Some `Null -> Ok None
      | Some (`Assoc (("digest", `String d) :: _)) -> Ok (Some d)
      | _ -> Error ())
  | "source.json" ->
    Result.bind (own_json "mm-ibit-source/1" text) (fun l ->
      match List.assoc_opt "manifest" l with
      | Some `Null -> Ok None
      | Some (`String d) -> Ok (Some d)
      | _ -> Error ())
  | _ -> Error ()
;;

(* Why the outputs may not be replaced in [dir], empty when they may: the directory is a
   freeze, by whatever path; or an output name is taken by a link, by anything but
   a regular file, or by a file that is not wholly this tool's; or the files are of
   different runs, which no run or interruption leaves. Any part of one run's set is
   accepted, as an interrupted publication or cleanup leaves it, but not a manifest alone:
   a valid manifest doesn't show who left it here, and {!write} and {!clear} never leave
   one without its source.json. *)
let refusals ~dir =
  match sealed ~dir with
  | _ :: _ as l -> [ sealed_text ~dir l ]
  | [] ->
    let found =
      List.filter_map
        (fun n ->
           let p = Filename.concat dir n in
           match Unix.lstat p with
           | exception Unix.Unix_error (ENOENT, _, _) -> None
           | { st_kind = S_REG; _ } ->
             Some
               ( n
               , match run_of n (read_file p) with
                 | r -> r
                 | exception _ -> Error () )
           | _ | (exception Unix.Unix_error _) -> Some (n, Error ()))
        outputs
    in
    (match List.filter (fun (_, r) -> Result.is_error r) found with
     | _ :: _ as l ->
       [ Printf.sprintf
           "%s holds files that are not this tool's: %s"
           dir
           (String.concat ", " (List.map fst l))
       ]
     | [] ->
       (match List.sort_uniq compare (List.map snd found) with
        | [ _ ] when List.map fst found = [ "manifest.txt" ] ->
          [ Printf.sprintf
              "%s holds a manifest.txt with neither source.json nor report.json beside \
               it to show whose it is"
              dir
          ]
        | [] | [ _ ] -> []
        | _ ->
          [ Printf.sprintf
              "%s holds files of different runs: %s"
              dir
              (String.concat ", " (List.map fst found))
          ]))
;;

(* Remove an earlier run's outputs before a new one starts: a run that then stops leaves
   no report that could be mistaken for its own. Raises [Sys_error] and removes nothing
   if {!refusals} has any. *)
let clear ?(on_event = ignore) ~dir () =
  (match refusals ~dir with
   | [] -> ()
   | l -> raise (Sys_error (String.concat "; " l)));
  let remove n =
    let p = Filename.concat dir n in
    if taken p then Sys.remove p;
    on_event (Filename.remove_extension n ^ " removed")
  in
  remove "report.json";
  remove "manifest.txt";
  (* source.json shows whose the manifest is, so it goes only once the manifest is gone
     for good. *)
  sync_dir dir;
  on_event "cleanup synced";
  remove "source.json";
  sync_dir dir
;;

let write_synced path contents =
  let oc =
    Unix.out_channel_of_descr
      (Unix.openfile path [ O_WRONLY; O_CREAT; O_TRUNC; O_CLOEXEC ] 0o644)
  in
  Fun.protect
    ~finally:(fun () -> close_out_noerr oc)
    (fun () ->
       output_string oc contents;
       flush oc;
       Unix.fsync (Unix.descr_of_out_channel oc))
;;

let fields = function
  | `Assoc l -> l
  | _ -> invalid_arg "Ibit_handoff_fs: an output that is not an object"
;;

(* Outputs are written and synced under temporary names ([stage], on the same file
   system), then renamed, then their directory is synced: a file's own fsync does not make
   its new name durable. source.json goes first, so a manifest
   on disk always has beside it what shows whose it is. The report goes last and after the
   others are durable, so a report on disk always has them beside it. On return everything survives a power loss.

   {!clear} left the names free, so one that is taken now is someone else's: [Sys_error],
   and it is kept. *)
let write
      ?(volumes = [])
      ?(on_event = ignore)
      ?stage
      ~dir
      (o : Ibit_handoff.outcome)
      ~skipped
  =
  let stage =
    Option.value stage ~default:(fun name -> Filename.concat dir (name ^ ".tmp"))
  in
  let put (name, contents) = write_synced (stage name) contents in
  let vacant names =
    match List.filter (fun n -> taken (Filename.concat dir n)) (markers @ names) with
    | [] -> ()
    | l ->
      raise
        (Sys_error
           (Printf.sprintf "%s: appeared during the run: %s" dir (String.concat ", " l)))
  in
  let publish (name, _) =
    vacant [ name ];
    Sys.rename (stage name) (Filename.concat dir name)
  in
  let skipped =
    `List
      (List.map
         (fun (p, why) -> `Assoc [ "path", `String p; "reason", `String why ])
         skipped)
  in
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
  let source =
    "source.json", sealed_json (fields o.provenance @ [ "volumes", volumes ])
  in
  let manifest =
    match o.manifest with
    | Some m -> [ "manifest.txt", Ibit_manifest.render m ]
    | None -> []
  in
  let report = "report.json", sealed_json (fields o.report @ [ "skipped", skipped ]) in
  on_event "outputs write";
  List.iter put ((source :: manifest) @ [ report ]);
  on_event "outputs rename";
  vacant outputs;
  publish source;
  sync_dir dir;
  on_event "source synced";
  List.iter publish manifest;
  sync_dir dir;
  on_event "others synced";
  publish report;
  on_event "report renamed";
  sync_dir dir;
  on_event "outputs synced"
;;

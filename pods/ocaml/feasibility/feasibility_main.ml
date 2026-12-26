(* Command line over Fz_report. It opens only the files it is given. *)

let usage () =
  prerr_endline
    "usage: feasibility report --events FILE [--events FILE ...] [--assume FILE]\n\
    \                         [--evidence FILE] [--json FILE]\n\
    \       feasibility calibrate --events FILE     dependence check by simulation\n\
    \       feasibility fixtures DIR                write the invented event files\n\
    \       feasibility format                      print the three header rows";
  exit 2
;;

let read file = In_channel.with_open_bin file In_channel.input_all

let write file text =
  Out_channel.with_open_gen
    [ Open_wronly; Open_creat; Open_excl; Open_binary ]
    0o644
    file
    (fun oc -> Out_channel.output_string oc text)
;;

type options =
  { events : string list
  ; assume : string option
  ; evidence : string option
  ; json : string option
  }

let rec options o = function
  | [] -> { o with events = List.rev o.events }
  | "--events" :: f :: tl -> options { o with events = f :: o.events } tl
  | "--assume" :: f :: tl when o.assume = None -> options { o with assume = Some f } tl
  | "--evidence" :: f :: tl when o.evidence = None ->
    options { o with evidence = Some f } tl
  | "--json" :: f :: tl when o.json = None -> options { o with json = Some f } tl
  | _ -> usage ()
;;

let load args =
  let o = options { events = []; assume = None; evidence = None; json = None } args in
  if o.events = [] then usage ();
  o, Fz_event.join (List.map (fun f -> Fz_event.read ~file:f (read f)) o.events)
;;

let report args =
  let o, { Fz_event.events; excluded } = load args in
  let profile =
    match o.assume with
    | None -> Fz_profile.get
    | Some f -> Fz_profile.override ~file:f (read f) Fz_profile.get
  in
  let evidence =
    match o.evidence with
    | None -> []
    | Some f -> Fz_evidence.parse ~file:f (read f)
  in
  let sections = Fz_report.sections ~excluded profile events evidence in
  print_string (Fz_report.render sections);
  Option.iter
    (fun f -> write f (Yojson.Safe.pretty_to_string (Fz_report.to_json sections) ^ "\n"))
    o.json
;;

let calibrate args =
  let _, { Fz_event.events; excluded = _ } = load args in
  List.iter
    (fun h ->
       match List.filter (fun (e : Fz_event.t) -> e.hypothesis = h) events with
       | [] -> ()
       | mine ->
         Printf.printf
           "== %s, %d events\n%s\n"
           (Fz_event.name h)
           (List.length mine)
           (Fz_calibrate.render (Fz_calibrate.table ~seed:27 ~draws:20_000 mine)))
    Fz_event.all
;;

let fixtures dir =
  if not (Sys.file_exists dir) then Sys.mkdir dir 0o755;
  List.iter
    (fun (name, events) ->
       write
         (Filename.concat dir (name ^ ".tsv"))
         (String.concat "\n" (Fz_event.header :: List.map Fz_event.to_line events) ^ "\n"))
    Fz_fixture.all
;;

let () =
  try
    match List.tl (Array.to_list Sys.argv) with
    | "report" :: args -> report args
    | "calibrate" :: args -> calibrate args
    | [ "fixtures"; dir ] -> fixtures dir
    | [ "format" ] ->
      List.iter print_endline [ Fz_event.header; Fz_evidence.header; Fz_profile.header ]
    | _ -> usage ()
  with
  | Fz_event.Refused why ->
    prerr_endline ("refused: " ^ why);
    exit 1
  | Sys_error why ->
    prerr_endline ("error: " ^ why);
    exit 1
;;

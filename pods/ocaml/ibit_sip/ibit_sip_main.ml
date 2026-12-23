(* ibit_sip: plan historical SIP quote requests, and normalize saved responses. Local
   files only; it opens no connection and prints no price. Usage and layouts are in
   wiki/systems/ibit-sip.md. Exit codes: 0 plan written or every session ready, 3 HOLD
   (no plan; or report written), 2 bad arguments or operator files, 1 the fetch record is unreadable
   or contradicts itself (nothing written). *)

module S = Ibit_sip
module F = Ibit_freeze_report

let usage =
  "ibit_sip plan --config FILE --manifest FILE --frozen-digest HEX --rights-resolved \
   --out DIR\n\
   ibit_sip normalize --config FILE --sessions FILE --log FILE --pages DIR --out DIR \
   --rev SHA --target .#ATTR --license TAG --source-manifest SHA256 [--supplement FILE] \
   [--events DIR] [--dirty]\n\
   ibit_sip questions"
;;

let fail code msg =
  prerr_endline ("ibit_sip: " ^ msg);
  exit code
;;

let read path = In_channel.with_open_bin path In_channel.input_all

let read_arg path =
  match read path with
  | s -> s
  | exception Sys_error e -> fail 2 e
;;

let ok_arg path = function
  | Ok v -> v
  | Error e -> fail 2 (path ^ ": " ^ e)
;;

(* Whole files appear under their final name or not at all. *)
let write path s =
  let tmp = path ^ ".tmp" in
  Out_channel.with_open_bin tmp (fun o -> output_string o s);
  Sys.rename tmp path
;;

let parse_args argv spec =
  let current = ref 0 in
  match
    Arg.parse_argv
      ~current
      argv
      (Arg.align spec)
      (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
      usage
  with
  | () -> ()
  | exception Arg.Bad m -> fail 2 m
  | exception Arg.Help m ->
    print_string m;
    exit 0
;;

let required l =
  List.iter (fun (name, v) -> if !v = "" then fail 2 ("missing " ^ name ^ "\n" ^ usage)) l
;;

let load_plan config sessions =
  let c = ok_arg config (S.parse_config (read_arg config)) in
  let w = ok_arg sessions (S.parse_sessions (read_arg sessions)) in
  match S.plan c w with
  | Ok p -> p
  | Error l -> fail 2 (String.concat "\n" l)
;;

let json j = Yojson.Safe.pretty_to_string j ^ "\n"

(* Requests are planned only for a frozen source run that every pre-target gate clears, so
   a run without support stops here, before anything could be fetched. *)
let plan argv =
  let config = ref ""
  and manifest = ref ""
  and digest = ref ""
  and rights = ref false
  and out = ref "" in
  parse_args
    argv
    [ "--config", Arg.Set_string config, "FILE provider names and limits"
    ; "--manifest", Arg.Set_string manifest, "FILE manifest.txt from ibit_handoff"
    ; "--frozen-digest", Arg.Set_string digest, "HEX digest recorded at the freeze"
    ; ( "--rights-resolved"
      , Arg.Set rights
      , " a human has recorded that this target data may be used" )
    ; "--out", Arg.Set_string out, "DIR for requests.jsonl and sessions.txt"
    ];
  required
    [ "--config", config
    ; "--manifest", manifest
    ; "--frozen-digest", digest
    ; "--out", out
    ];
  if not (Sys.file_exists !out && Sys.is_directory !out)
  then fail 2 ("--out is not a directory: " ^ !out);
  let c = ok_arg !config (S.parse_config (read_arg !config)) in
  let m = ok_arg !manifest (Ibit_manifest.parse (read_arg !manifest)) in
  let days =
    match F.clear ~rights_resolved:!rights ~frozen_digest:!digest m with
    | Ok cleared -> F.sessions cleared
    | Error l ->
      List.iter (fun e -> print_endline ("hold " ^ e)) l;
      exit 3
  in
  let windows = List.map S.regular_session days in
  let p =
    match S.plan c windows with
    | Ok p -> p
    | Error l -> fail 2 (String.concat "\n" l)
  in
  let line (r : S.request) =
    Yojson.Safe.to_string
      (`Assoc
          [ "request", `String r.id
          ; "start", `String (S.rfc3339_of_ns r.window.start_ns)
          ; "end", `String (S.rfc3339_of_ns r.window.end_ns)
          ; "query", `String r.query
          ])
    ^ "\n"
  in
  let rs = S.requests p in
  let date (w : S.window) = String.sub (S.rfc3339_of_ns w.start_ns) 0 10 ^ "\n" in
  (try
     write
       (Filename.concat !out "sessions.txt")
       (String.concat "" (List.map date windows));
     write (Filename.concat !out "requests.jsonl") (String.concat "" (List.map line rs))
   with
   | Sys_error e -> fail 1 e);
  Printf.printf "%d requests\n" (List.length rs)
;;

(* One attempt a line. [body] names a plain file in --pages. *)
let parse_attempt ~pages n line =
  let bad k = fail 1 (Printf.sprintf "log line %d: bad %s" n k) in
  match Yojson.Safe.from_string line with
  | exception Yojson.Json_error _ -> bad "JSON"
  | `Assoc l ->
    let keys = List.sort compare (List.map fst l) in
    let body_keys =
      [ "attempt"; "body"; "done_ms"; "page"; "request"; "sent_ms"; "status" ]
    in
    let timeout_keys =
      [ "attempt"; "done_ms"; "page"; "request"; "sent_ms"; "timeout" ]
    in
    let int k =
      match List.assoc_opt k l with
      | Some (`Int i) when i >= 0 -> i
      | _ -> bad k
    in
    let str k =
      match List.assoc_opt k l with
      | Some (`String s) -> s
      | _ -> bad k
    in
    let outcome =
      if keys = timeout_keys && List.assoc "timeout" l = `Bool true
      then fun () -> S.Fetch.Timeout
      else if keys = body_keys
      then (
        let status = int "status" in
        let name = str "body" in
        if Filename.basename name <> name || name = "." || name = ".." || name = ""
        then bad "body name"
        else
          fun () -> S.Fetch.Response { status; body = read (Filename.concat pages name) })
      else bad "keys"
    in
    { S.request_id = str "request"
    ; page = int "page"
    ; attempt = int "attempt"
    ; sent_ms = int "sent_ms"
    ; done_ms = int "done_ms"
    ; outcome
    }
  | _ -> bad "object"
;;

let enforcement_name = function
  | S.Held -> "held"
  | S.Configured -> "configured"
  | S.Reported -> "reported"
;;

let question_json (i : S.item) =
  `Assoc
    [ "name", `String i.name
    ; "enforcement", `String (enforcement_name i.enforcement)
    ; "evidence", `String i.evidence
    ; "resolution", `String i.resolution
    ]
;;

let summary_json (s : S.summary) =
  let c = s.coverage in
  let time = function
    | None -> `Null
    | Some t -> `String (S.rfc3339_of_ns t)
  in
  `Assoc
    [ "request", `String s.request.id
    ; "start", `String (S.rfc3339_of_ns s.request.window.start_ns)
    ; "state", `String (if s.holds = [] then "ready" else "hold")
    ; ( "holds"
      , `List
          (List.map
             (fun (h : S.hold) ->
                `Assoc
                  [ "kind", `String (S.hold_name h.kind)
                  ; "count", `Int h.count
                  ; "first", `String h.first
                  ])
             s.holds) )
    ; "events", `Int s.events
    ; "events_sha256", Option.fold ~none:`Null ~some:(fun s -> `String s) s.events_sha256
    ; ( "coverage"
      , `Assoc
          [ "pages", `Int c.pages
          ; "rows", `Int c.rows
          ; "quotes", `Int c.quotes
          ; "locked_or_crossed", `Int c.locked_or_crossed
          ; "absent_sides", `Int c.absent_sides
          ; "identical_ties", `Int c.identical_ties
          ; "ambiguous_groups", `Int c.ambiguous_groups
          ; "ambiguous_quotes", `Int c.ambiguous_quotes
          ; "ambiguous_ms", `Int c.ambiguous_ms
          ; "undated", `Int c.undated
          ; "first", time c.first_ns
          ; "last", time c.last_ns
          ; "gaps", `Int c.gaps
          ; "longest_gap_ns", `Int c.longest_gap_ns
          ; "uncovered_ns", `Int c.uncovered_ns
          ] )
    ]
;;

let normalize argv =
  let config = ref ""
  and sessions = ref ""
  and log = ref ""
  and pages = ref ""
  and out = ref ""
  and rev = ref ""
  and target = ref ""
  and license = ref ""
  and source = ref ""
  and supplement = ref ""
  and events = ref ""
  and dirty = ref false in
  parse_args
    argv
    [ "--config", Arg.Set_string config, "FILE provider names and limits"
    ; "--sessions", Arg.Set_string sessions, "FILE one session a line"
    ; "--log", Arg.Set_string log, "FILE one attempt a line, JSON lines"
    ; "--pages", Arg.Set_string pages, "DIR response bodies named in the log"
    ; "--out", Arg.Set_string out, "DIR for report.json and provenance.txt"
    ; "--rev", Arg.Set_string rev, "SHA 40-hex commit of the code"
    ; "--target", Arg.Set_string target, ".#ATTR Git-filtered flake target"
    ; "--license", Arg.Set_string license, "TAG license tag of the responses"
    ; ( "--source-manifest"
      , Arg.Set_string source
      , "SHA256 digest of the frozen source-side manifest" )
    ; "--supplement", Arg.Set_string supplement, "FILE documented supplements"
    ; ( "--events"
      , Arg.Set_string events
      , "DIR to write ready sessions' quotes for ibit_judge: ends the blind audit" )
    ; "--dirty", Arg.Set dirty, " the working tree has uncommitted changes"
    ];
  required
    [ "--config", config
    ; "--sessions", sessions
    ; "--log", log
    ; "--pages", pages
    ; "--out", out
    ; "--rev", rev
    ; "--target", target
    ; "--license", license
    ; "--source-manifest", source
    ];
  List.iter
    (fun (name, d) ->
       if d <> "" && not (Sys.file_exists d && Sys.is_directory d)
       then fail 2 (name ^ " is not a directory: " ^ d))
    [ "--out", !out; "--events", !events ];
  let plan = load_plan !config !sessions in
  let sup, supplement_sha256 =
    if !supplement = ""
    then S.nothing_documented, None
    else (
      let s = read_arg !supplement in
      ok_arg !supplement (S.parse_supplement s), Some (S.sha256 s))
  in
  let report = Filename.concat !out "report.json"
  and provenance = Filename.concat !out "provenance.txt" in
  let attempts =
    String.split_on_char '\n' (read_arg !log)
    |> List.mapi (fun i l -> i + 1, l)
    |> List.filter (fun (_, l) -> String.trim l <> "")
    |> List.map (fun (n, l) -> parse_attempt ~pages:!pages n l)
  in
  (* Quote files of this run: they exist only beside the provenance that names them. *)
  let written = ref [] in
  let abandon code msg =
    List.iter (fun p -> if Sys.file_exists p then Sys.remove p) !written;
    fail code msg
  in
  try
    (* No earlier result may survive a run that does not finish. *)
    List.iter (fun p -> if Sys.file_exists p then Sys.remove p) [ report; provenance ];
    let day_file (s : S.session) =
      Filename.concat !events (Ibit_quote_file.file_name s.request.window.date)
    in
    if !events <> ""
    then
      List.iter
        (fun (r : S.request) ->
           let p = Filename.concat !events (Ibit_quote_file.file_name r.window.date) in
           if Sys.file_exists p then fail 2 ("already there: " ^ p))
        (S.requests plan);
    let on_session (s : S.session) =
      if !events <> "" && s.holds = []
      then (
        written := day_file s :: !written;
        write
          (day_file s)
          (String.concat
             ""
             (List.map (fun e -> Ibit_quote_file.to_line e ^ "\n") s.events)))
    in
    match S.replay plan sup (List.to_seq attempts) ~on_session with
    | Error e -> abandon 1 e
    | Ok run ->
      let prov =
        { S.code = { Ibit_manifest.rev = !rev; target = !target; dirty = !dirty }
        ; license = !license
        ; source_manifest = !source
        ; supplement_sha256
        }
      in
      (match S.render_provenance prov plan sup run with
       | Error l -> abandon 2 (String.concat ", " l)
       | Ok text ->
         let ready = S.ready run in
         write provenance text;
         write
           report
           (json
              (`Assoc
                  [ "schema", `String "mm-ibit-sip-report/1"
                  ; "state", `String (if ready then "ready" else "hold")
                  ; "provenance_sha256", `String (S.sha256 text)
                  ; "sessions", `List (List.map summary_json run.sessions)
                  ; "questions", `List (List.map question_json S.unresolved)
                  ]));
         List.iter
           (fun (s : S.summary) ->
              List.iter
                (fun (h : S.hold) ->
                   Printf.printf
                     "hold %s %s: %d, first at %s\n"
                     (String.sub (S.rfc3339_of_ns s.request.window.start_ns) 0 10)
                     (S.hold_name h.kind)
                     h.count
                     h.first)
                s.holds)
           run.sessions;
         print_endline (if ready then "ready" else "hold");
         exit (if ready then 0 else 3))
  with
  | Sys_error e -> abandon 1 e
;;

let () =
  match Array.to_list Sys.argv with
  | exe :: "plan" :: rest -> plan (Array.of_list (exe :: rest))
  | exe :: "normalize" :: rest -> normalize (Array.of_list (exe :: rest))
  | [ _; "questions" ] ->
    print_string (json (`List (List.map question_json S.unresolved)))
  | _ -> fail 2 usage
;;

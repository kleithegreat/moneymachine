(* The ibit_sip command; contract in ibit_sip_cli.mli. *)

module S = Ibit_sip
module P = Ibit_pretarget
module A = Ibit_blind_audit
module O = Ibit_outputs

let usage =
  "ibit_sip plan --freeze DIR --approval FILE --out DIR\n\
   ibit_sip normalize --freeze DIR --approval FILE --log FILE --pages DIR --out DIR \
   --rev SHA --target .#ATTR --license TAG [--supplement FILE] [--dirty]\n\
   ibit_sip export (the same arguments) --audit FILE --events DIR\n\
   ibit_sip questions"
;;

exception Stop of int

let fail code msg =
  prerr_endline ("ibit_sip: " ^ msg);
  raise (Stop code)
;;

let hold l =
  List.iter (fun e -> print_endline ("hold " ^ e)) l;
  raise (Stop 3)
;;

let read_arg read path =
  match read path with
  | s -> s
  | exception Sys_error e -> fail 2 e
;;

let ok_arg path = function
  | Ok v -> v
  | Error e -> fail 2 (path ^ ": " ^ e)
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
    raise (Stop 0)
;;

let required l =
  List.iter (fun (name, v) -> if !v = "" then fail 2 ("missing " ^ name ^ "\n" ^ usage)) l
;;

let directory (name, d) =
  if not (Sys.file_exists d && Sys.is_directory d)
  then fail 2 (name ^ " is not a directory: " ^ d)
;;

(* Before anything is written or removed. *)
let may_write ~freeze ~dir names =
  match O.survey ~freeze:(Some freeze) ~dir names with
  | Ok held -> held
  | Error l -> fail 2 (String.concat "\n" l)
;;

(* The inputs have been read by now, so a file that arrived meanwhile makes the run a failed
   one. *)
let in_time = function
  | Ok () -> ()
  | Error l -> fail 1 (String.concat "\n" l)
;;

(* Ahead of any target data in every command: nothing else is read unless the freeze still stands. *)
let load ~read freeze approval =
  match P.load ~read ~dir:freeze ~approval with
  | Ok c -> c
  | Error l -> hold l
;;

let json j = Yojson.Safe.pretty_to_string j ^ "\n"

let plan ~read argv =
  let freeze = ref ""
  and approval = ref ""
  and out = ref "" in
  parse_args
    argv
    [ "--freeze", Arg.Set_string freeze, "DIR written by ibit_freeze_report"
    ; "--approval", Arg.Set_string approval, "FILE a person's approval of pretarget.json"
    ; "--out", Arg.Set_string out, "DIR for requests.jsonl and sessions.txt"
    ];
  required [ "--freeze", freeze; "--approval", approval; "--out", out ];
  directory ("--out", !out);
  let c = load ~read !freeze !approval in
  let rs = S.requests (P.plan c) in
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
  let date (r : S.request) = S.date_name r.window.date ^ "\n" in
  (* Neither format names its writer, and a list of dates may be the operator's own: only
     the same bytes are taken for an earlier plan. *)
  let files =
    [ "sessions.txt", String.concat "" (List.map date rs)
    ; "requests.jsonl", String.concat "" (List.map line rs)
    ]
  in
  let held =
    may_write ~freeze:!freeze ~dir:!out (List.map (fun (n, s) -> n, String.equal s) files)
  in
  (try in_time (O.publish ~freeze:(Some !freeze) ~dir:!out held files) with
   | Sys_error e -> fail 1 e);
  Printf.printf "%d requests\n" (List.length rs)
;;

(* One attempt a line. [body] names a plain file in --pages. *)
let parse_attempt ~read ~pages n line =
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
    ; "file_sha256", Option.fold ~none:`Null ~some:(fun s -> `String s) s.file_sha256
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

(* What normalize and export share: the same inputs, read in the same order. *)
type inputs =
  { cleared : P.cleared
  ; plan : S.plan
  ; sup : S.supplement
  ; attempts : S.attempt list
  ; prov : S.provenance
  ; out : string
  }

let inputs ~read ~more ~outputs argv =
  let freeze = ref ""
  and approval = ref ""
  and log = ref ""
  and pages = ref ""
  and out = ref ""
  and rev = ref ""
  and target = ref ""
  and license = ref ""
  and supplement = ref ""
  and dirty = ref false in
  parse_args
    argv
    ([ "--freeze", Arg.Set_string freeze, "DIR written by ibit_freeze_report"
     ; "--approval", Arg.Set_string approval, "FILE a person's approval of pretarget.json"
     ; "--log", Arg.Set_string log, "FILE one attempt a line, JSON lines"
     ; "--pages", Arg.Set_string pages, "DIR response bodies named in the log"
     ; "--out", Arg.Set_string out, "DIR for report.json and provenance.txt"
     ; "--rev", Arg.Set_string rev, "SHA 40-hex commit of the code"
     ; "--target", Arg.Set_string target, ".#ATTR Git-filtered flake target"
     ; "--license", Arg.Set_string license, "TAG license tag of the responses"
     ; "--supplement", Arg.Set_string supplement, "FILE documented supplements"
     ; "--dirty", Arg.Set dirty, " the working tree has uncommitted changes"
     ]
     @ List.map (fun (k, r, d) -> k, Arg.Set_string r, d) more);
  required
    ([ "--freeze", freeze
     ; "--approval", approval
     ; "--log", log
     ; "--pages", pages
     ; "--out", out
     ; "--rev", rev
     ; "--target", target
     ; "--license", license
     ]
     @ List.map (fun (k, r, _) -> k, r) more);
  directory ("--out", !out);
  directory ("--pages", !pages);
  let held = may_write ~freeze:!freeze ~dir:!out outputs in
  let cleared = load ~read !freeze !approval in
  let approved = P.approval cleared in
  let rest () =
    let sup, supplement_sha256 =
      if !supplement = ""
      then S.nothing_documented, None
      else (
        let s = read_arg read !supplement in
        ok_arg !supplement (S.parse_supplement s), Some (S.sha256 s))
    in
    let attempts =
      String.split_on_char '\n' (read_arg read !log)
      |> List.mapi (fun i l -> i + 1, l)
      |> List.filter (fun (_, l) -> String.trim l <> "")
      |> List.map (fun (n, l) -> parse_attempt ~read ~pages:!pages n l)
    in
    if
      List.exists
        (fun (a : S.attempt) -> a.sent_ms * 1_000_000 < approved.approved_at_ns)
        attempts
    then hold [ "a request was sent before the approval" ];
    { cleared
    ; plan = P.plan cleared
    ; sup
    ; attempts
    ; prov =
        { S.code = { Ibit_manifest.rev = !rev; target = !target; dirty = !dirty }
        ; license = !license
        ; source_manifest = P.manifest_digest cleared
        ; pretarget_sha256 = P.identity_of cleared
        ; approval_sha256 = approved.sha256
        ; supplement_sha256
        }
    ; out = !out
    }
  in
  rest, cleared, !out, !freeze, held
;;

let report_path out = Filename.concat out "report.json"
let provenance_path out = Filename.concat out "provenance.txt"

let replay i ~on_session =
  match S.replay i.plan i.sup (List.to_seq i.attempts) ~on_session with
  | Error e -> fail 1 e
  | Ok run ->
    (match S.render_provenance i.prov i.plan i.sup run with
     | Error l -> fail 2 (String.concat ", " l)
     | Ok text -> run, text)
;;

let normalize ~read argv =
  let rest, _, _, freeze, held =
    inputs
      ~read
      ~more:[]
      ~outputs:
        [ "report.json", O.own_json "mm-ibit-sip-report/1"
        ; "provenance.txt", S.own_provenance
        ]
      argv
  in
  let i = rest () in
  let freeze = Some freeze
  and dir = i.out in
  try
    (* No earlier result may survive a run that does not finish. *)
    in_time (O.clear ~freeze ~dir held [ "report.json"; "provenance.txt" ]);
    let run, text = replay i ~on_session:ignore in
    let ready = S.ready run in
    let files =
      [ "provenance.txt", text
      ; ( "report.json"
        , O.json
            [ "schema", `String "mm-ibit-sip-report/1"
            ; "state", `String (if ready then "ready" else "hold")
            ; "provenance_sha256", `String (S.sha256 text)
            ; "sessions", `List (List.map summary_json run.sessions)
            ; "questions", `List (List.map question_json S.unresolved)
            ] )
      ]
    in
    in_time (O.publish ~freeze ~dir O.nothing files);
    List.iter
      (fun (s : S.summary) ->
         List.iter
           (fun (h : S.hold) ->
              Printf.printf
                "hold %s %s: %d, first at %s\n"
                (S.date_name s.request.window.date)
                (S.hold_name h.kind)
                h.count
                h.first)
           s.holds)
      run.sessions;
    print_endline (if ready then "ready" else "hold");
    if not ready then raise (Stop 3)
  with
  | Sys_error e -> fail 1 e
;;

(* The signature comes before any page: the export only repeats, byte for byte, what was
   audited, and gives its files their names once it has. *)
let export ~read argv =
  let audit = ref ""
  and events = ref "" in
  let rest, cleared, dir, freeze, _ =
    inputs
      ~read
      ~more:
        [ "--audit", audit, "FILE a person's signature on --out's two files"
        ; "--events", events, "DIR for the ready sessions' quotes, for ibit_judge"
        ]
      ~outputs:[]
      argv
  in
  directory ("--events", !events);
  let held = may_write ~freeze ~dir:!events [] in
  let signed =
    let get p =
      match read p with
      | s -> s
      | exception Sys_error e -> hold [ "cannot read " ^ e ]
    in
    match
      A.verify
        cleared
        ~audit:(get !audit)
        ~report:(get (report_path dir))
        ~provenance:(get (provenance_path dir))
    with
    | Ok s -> s
    | Error l -> hold l
  in
  let final (r : S.request) =
    Filename.concat !events (Ibit_quote_file.file_name r.window.date)
  in
  List.iter
    (fun p -> if O.taken p then fail 2 ("already there: " ^ p))
    (List.concat_map
       (fun r -> [ final r; final r ^ ".part" ])
       (S.requests (P.plan cleared)));
  let i = rest () in
  let written = ref [] in
  let drop () = List.iter (fun (p, sha) -> O.remove_written p sha) !written in
  let on_session (s : S.session) =
    Option.iter
      (fun bytes ->
         let p = final s.request ^ ".part" in
         O.create p bytes;
         written := (p, S.sha256 bytes) :: !written)
      (S.export s)
  in
  match
    let _, text = replay i ~on_session in
    if text <> A.provenance signed
    then
      hold [ "the pages, log, supplement or code are not those the audit was signed for" ];
    let parts = !written in
    in_time (O.publish ~freeze:(Some freeze) ~dir:!events held []);
    List.iter
      (fun (p, sha) ->
         let name = Filename.chop_suffix p ".part" in
         if O.taken name then fail 1 ("already there: " ^ name);
         Sys.rename p name;
         written := (name, sha) :: List.remove_assoc p !written)
      parts
  with
  | () -> Printf.printf "%d sessions exported\n" (List.length !written)
  | exception Sys_error e ->
    drop ();
    fail 1 e
  | exception e ->
    drop ();
    raise e
;;

let command ~read argv =
  match Array.to_list argv with
  | exe :: "plan" :: rest -> plan ~read (Array.of_list (exe :: rest))
  | exe :: "normalize" :: rest -> normalize ~read (Array.of_list (exe :: rest))
  | exe :: "export" :: rest -> export ~read (Array.of_list (exe :: rest))
  | [ _; "questions" ] ->
    print_string (json (`List (List.map question_json S.unresolved)))
  | _ -> fail 2 usage
;;

let default_read path = In_channel.with_open_bin path In_channel.input_all

let run ?(read = default_read) argv =
  match command ~read argv with
  | () -> 0
  | exception Stop code -> code
;;

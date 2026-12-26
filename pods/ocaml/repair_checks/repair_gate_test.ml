(* Items 3 and 5: nothing after the freeze reads a log, page or quote file unless the whole
   pre-target record, its approval and, for quotes, the audit still stand. *)

open Repair_kit
open Repair_path

let m = Fx.build Fx.default
let r = Random.State.make [| 2026; 12; 23 |]
let intact = source_run m

let tree t =
  List.concat_map
    (fun d ->
       List.map (fun f -> d // f, sha (read (d // f))) (Array.to_list (Sys.readdir d)))
    [ t.freeze; t.normalized; t.events; t.planned; t.pages ]
  |> List.sort compare
;;

(* With the files in [change] replaced ([None]: removed), every command stops with exit 3,
   opens nothing of the provider's and leaves the directories as they were. *)
let stops ?(commands = commands) t change =
  let kept = List.map (fun (p, _) -> p, read p) change in
  let same = List.for_all (fun (p, c) -> c = Some (read p)) change in
  List.iter
    (function
      | p, Some s -> write p s
      | p, None -> Sys.remove p)
    change;
  let faults =
    List.filter_map
      (fun (name, run) ->
         let before = tree t in
         let code, reads = run t in
         if code = 3 && reads = [] && tree t = before then None else Some name)
      commands
  in
  List.iter (fun (p, s) -> write p s) kept;
  if same then failwith "nothing was changed";
  faults
;;

let refused ?commands t name change = check name (stops ?commands t change = [])

(* ---- The reported cases ---- *)

let witness_edits t =
  let report = t.freeze // "report.json" in
  let set k v =
    match Yojson.Safe.from_string (read report) with
    | `Assoc l ->
      let w =
        match List.assoc "witness" l with
        | `Assoc w -> `Assoc (List.map (fun (k', v') -> k', if k' = k then v else v') w)
        | _ -> assert false
      in
      Yojson.Safe.pretty_to_string
        (`Assoc (List.map (fun (k, v) -> k, if k = "witness" then w else v) l))
      ^ "\n"
    | _ -> assert false
  in
  refused t "witness.matches set to 0" [ report, Some (set "matches" (`Int 0)) ];
  List.iter
    (fun k ->
       refused t ("witness." ^ k ^ " raised") [ report, Some (set k (`Int 999_999)) ])
    [ "matches"; "dates"; "buys"; "sells"; "fast"; "slow" ];
  refused
    t
    "a disagreement added"
    [ report, Some (set "discrepancies" (`Assoc [ "px", `Int 1 ])) ];
  (* The same edits before sealing: no record is made at all. *)
  List.iter
    (fun k ->
       let out = temp () in
       let code = seal { intact with report = set k (`Int 0) } ~out in
       check
         (Printf.sprintf
            "witness.%s of 0 is a HOLD in the freeze report and seals nothing"
            k)
         (code = 3 && not (Sys.file_exists (out // "pretarget.json"))))
    [ "matches"; "dates"; "buys"; "slow" ]
;;

(* ---- Any byte, any file ---- *)

let random_edits t =
  let files =
    t.approval
    :: List.map
         (( // ) t.freeze)
         [ "manifest.txt"; "report.json"; "source.json"; "config.json"; "pretarget.json" ]
  in
  let bad = ref [] in
  List.iter
    (fun p ->
       let s = read p in
       for _ = 1 to 6 do
         let i = Random.State.int r (String.length s) in
         let b = Bytes.of_string s in
         let c = Char.chr (32 + Random.State.int r 95) in
         Bytes.set b i (if c = s.[i] then '~' else c);
         let edited = Bytes.to_string b in
         (* The approval's free text may change; that is another approval, and quotes made
            under the first one no longer pass. *)
         let commands =
           if p = t.approval
           then List.filter (fun (n, _) -> n = "export" || n = "judge") commands
           else commands
         in
         if edited <> s && stops ~commands t [ p, Some edited ] <> []
         then bad := Printf.sprintf "%s byte %d" (Filename.basename p) i :: !bad
       done;
       if stops t [ p, None ] <> [] then bad := (p ^ " missing") :: !bad;
       if stops t [ p, Some (String.sub s 0 (String.length s / 2)) ] <> []
       then bad := (p ^ " cut") :: !bad)
    files;
  List.iter print_endline !bad;
  check
    "every random edit, cut or removal of the six gate files stops all commands"
    (!bad = [])
;;

(* ---- Whole freezes ---- *)

let other_freezes t =
  let all files =
    List.map
      (fun (n, s) -> t.freeze // n, Some s)
      [ "manifest.txt", files.Ibit_pretarget.manifest
      ; "report.json", files.report
      ; "source.json", files.source
      ]
  in
  (* A HOLD run made to look whole, with the signed approval left as it is. *)
  let held = Fx.build { Fx.default with holds = [ "witness_hold", "2026-04-07" ] } in
  refused t "a whole HOLD run beside the old record" (all (T.files held));
  let another = Fx.build { Fx.default with keep_r = (fun d -> d mod 5 <> 0) } in
  refused t "another clean run beside the old record" (all (T.files another));
  let out = temp () in
  check
    "that other run seals by itself"
    (seal
       { intact with
         report = (T.files another).report
       ; manifest = (T.files another).manifest
       ; source = (T.files another).source
       }
       ~out
     = 0);
  refused
    t
    "another run's sealed freeze under this approval"
    (List.filter_map
       (fun n ->
          let s = read (out // n) in
          if s = read (t.freeze // n) then None else Some (t.freeze // n, Some s))
       [ "manifest.txt"; "report.json"; "source.json"; "config.json"; "pretarget.json" ]);
  (* Costs chosen again, sealed properly, with the first approval. *)
  let out = temp () in
  check
    "another cost choice seals"
    (seal intact ~costs:[ "--addition"; "venue=1" ] ~out = 0);
  refused
    t
    "another cost choice under this approval"
    [ t.freeze // "pretarget.json", Some (read (out // "pretarget.json")) ]
;;

let approvals t =
  let id = identity t in
  let doc change = Some (approval ~change id) in
  let twice =
    (* A refusal followed by an approval of the same name. *)
    let s = approval id in
    Some ("{\"decision\":\"rejected\"," ^ String.sub s 1 (String.length s - 1))
  in
  List.iter
    (fun (name, v) -> refused t name [ t.approval, v ])
    [ "no approval", None
    ; "a rejection", doc [ "decision", Some (`String "rejected") ]
    ; "a decision given twice", twice
    ; "rights open", doc [ "rights_resolved", Some (`Bool false) ]
    ; "rights as text", doc [ "rights_resolved", Some (`String "true") ]
    ; "no name", doc [ "approved_by", None ]
    ; "the manifest's digest in place of the identity", Some (approval (Mf.digest m))
    ; "the identity in capitals", Some (approval (String.uppercase_ascii id))
    ]
;;

(* ---- Quotes ---- *)

let quoted = List.filter (fun (n, _) -> n = "export" || n = "judge") commands

let audits t =
  let report = t.normalized // "report.json"
  and provenance = t.normalized // "provenance.txt" in
  refused ~commands:quoted t "no blind audit" [ t.audit, None ];
  refused ~commands:quoted t "the approval as audit" [ t.audit, Some (read t.approval) ];
  refused
    ~commands:quoted
    t
    "a failed audit"
    [ ( t.audit
      , Some
          (T.audit
             ~change:[ "decision", Some (`String "failed") ]
             ~identity:(identity t)
             ~report:(read report)
             ~provenance:(read provenance)
             ()) )
    ];
  refused ~commands:quoted t "no provenance" [ provenance, None ];
  refused
    ~commands:quoted
    t
    "a provenance touched later"
    [ provenance, Some (read provenance ^ "\n") ];
  refused ~commands:quoted t "a report touched later" [ report, Some (read report ^ " ") ]
;;

(* Quote files of the right shape that are not the exported ones. *)
let quote_files t =
  let day = List.nth Fx.sessions 40 in
  let p = t.events // Ibit_quote_file.file_name day in
  let refusal name change =
    let kept = read p in
    (match change kept with
     | Some s -> write p s
     | None -> Sys.remove p);
    let code, _ = judge t in
    let refused = field t [ "target"; "sessions_refused" ] in
    write p kept;
    check name (code = 3 && refused = `Int 1)
  in
  let days = Result.get_ok (Ibit_quote_file.of_bytes (read p)) in
  let shaped events =
    String.concat
      ""
      (List.map2
         (fun e event_ns -> Ibit_quote_file.to_line ~event_ns e ^ "\n")
         events
         days.event_ns)
  in
  check "the exported file is its own canonical form" (shaped days.events = read p);
  refusal "a hand-made quote file with one other size is refused" (fun _ ->
    Some
      (shaped
         (List.mapi
            (fun i (e : Ibit_quotes.event) ->
               match e.kind with
               | Ibit_quotes.Quote q when i = 3 ->
                 { e with kind = Quote { q with ask_size = Some 299 } }
               | _ -> e)
            days.events)));
  refusal "a last quote cut off is refused" (fun s ->
    Some (String.sub s 0 (String.rindex_from s (String.length s - 2) '\n' + 1)));
  refusal "a missing file is refused" (Fun.const None)
;;

(* The provider's time says when a quote was made, not when it could be known. *)
let undated t =
  let sup = read t.supplement
  and normalized =
    read (t.normalized // "report.json"), read (t.normalized // "provenance.txt")
  and signed = read t.audit in
  (match Yojson.Safe.from_string sup with
   | `Assoc l ->
     write
       t.supplement
       (Yojson.Safe.to_string
          (`Assoc (List.map (fun (k, v) -> k, if k = "availability" then `Null else v) l)))
   | _ -> assert false);
  let code, _ = normalize t in
  let j = Yojson.Safe.from_string (read (t.normalized // "report.json")) in
  let states =
    Yojson.Safe.Util.(to_list (member "sessions" j) |> List.map (member "state"))
  in
  check
    "with no documented availability every session is a HOLD"
    (code = 3 && List.for_all (( = ) (`String "hold")) states && List.length states = 137);
  let kept = Array.map (fun f -> f, read (t.events // f)) (Sys.readdir t.events) in
  Array.iter (fun (f, _) -> Sys.remove (t.events // f)) kept;
  sign t;
  let _ = export t in
  check "and even a signature exports no quote" (Sys.readdir t.events = [||]);
  Array.iter (fun (f, s) -> write (t.events // f) s) kept;
  let code, reads = judge t in
  check "or lets the judge open one" (code = 3 && reads = []);
  write t.supplement sup;
  write (t.normalized // "report.json") (fst normalized);
  write (t.normalized // "provenance.txt") (snd normalized);
  write t.audit signed
;;

(* The sealed freeze and other people's files share names with the outputs. *)
let own_files t =
  let all () = tree t, read t.approval, read t.audit, read_opt t.verdict in
  let untouched name run =
    let before = all () in
    let code, _ = run () in
    check (name ^ " is refused, nothing changed") (code = 2 && all () = before)
  in
  untouched "normalize into the freeze" (fun () -> normalize ~out:t.freeze t);
  let link = t.root // "link" in
  Unix.symlink t.freeze link;
  untouched "normalize into the freeze through a link" (fun () -> normalize ~out:link t);
  untouched "normalize into the freeze by a longer path" (fun () ->
    normalize ~out:(t.normalized // ".." // "freeze" // ".") t);
  untouched "a plan into the freeze" (fun () -> plan { t with planned = link });
  untouched "an export into the freeze" (fun () -> export { t with events = t.freeze });
  untouched "a verdict over the sealed report" (fun () ->
    judge { t with verdict = t.freeze // "report.json" });
  untouched "a verdict over the audit" (fun () -> judge { t with verdict = t.audit });
  (* The source run's own output directory: the likeliest slip. *)
  let out = temp () in
  put out intact;
  let code, _ = normalize ~out t in
  check
    "normalize into the source run's outputs leaves its report"
    (code = 2 && read (out // "report.json") = intact.report);
  check "an earlier normalize is still replaced" (fst (normalize t) = 0)
;;

(* A name a command needs, held by a file that only looks like its own: exit 2 and the
   file as it was. *)
let look_alikes t =
  let version = Ibit_sip.normalizer_version in
  let whole n = read (t.normalized // n) in
  let two schema = Printf.sprintf {|{"schema":"desktop-summary/1","schema":"%s"}|} schema
  and two' schema = Printf.sprintf {|{"schema":"%s","schema":"desktop-summary/1"}|} schema
  and inner schema =
    Printf.sprintf {|{"schema":"desktop-summary/1","input_schema":"%s"}|} schema
  and noted schema = Printf.sprintf {|{"schema":"%s","notes":"keep"}|} schema
  and commented schema = Printf.sprintf "/* notes: keep */ {\"schema\":\"%s\"}" schema in
  let json schema =
    [ "mentions the schema", inner schema
    ; "names two schemas, ours last", two schema
    ; "names two schemas, ours first", two' schema
    ; "holds somebody's notes", noted schema
    ; "holds a comment", commented schema
    ]
  in
  let try_one command name file (what, text) run =
    let out = temp () in
    write (out // file) text;
    let code, _ = run out in
    let same = Sys.readdir out = [| file |] && read (out // file) = text in
    if not (code = 2 && same)
    then Printf.printf "     exit %d, %s\n" code (if same then "kept" else "replaced");
    check (Printf.sprintf "%s: a %s that %s is kept" command name what) (code = 2 && same)
  in
  let sip = "mm-ibit-sip-report/1" in
  List.iter
    (fun case ->
       try_one "normalize" "report.json" "report.json" case (fun out -> normalize ~out t))
    (json sip @ [ "is one with a note after it", whole "report.json" ^ "notes: keep\n" ]);
  List.iter
    (fun case ->
       try_one "normalize" "provenance.txt" "provenance.txt" case (fun out ->
         normalize ~out t))
    [ "mentions the version", "backup of " ^ version ^ "\nnotes: keep\n"
    ; "is its first line and prose", version ^ "\nnotes: keep\n"
    ; "is one with a note after it", whole "provenance.txt" ^ "notes: keep\n"
    ; "is half of one", String.sub (whole "provenance.txt") 0 2_000
    ];
  List.iter
    (fun case ->
       try_one "ibit_judge" "verdict" "verdict.json" case (fun out ->
         judge { t with verdict = out // "verdict.json" }))
    (json "mm-ibit-judge/1");
  let freeze out = seal intact ~out, [] in
  List.iter
    (fun case -> try_one "ibit_freeze_report" "freeze.json" "freeze.json" case freeze)
    (json "mm-ibit-freeze/1");
  let summary = read (t.freeze // "freeze.md") in
  List.iter
    (fun case -> try_one "ibit_freeze_report" "freeze.md" "freeze.md" case freeze)
    [ "is its title and prose", "# H-1 source freeze\nnotes: keep\n"
    ; "is one with a note after it", summary ^ "\nnotes: keep\n"
    ];
  List.iter
    (fun (n, _) ->
       List.iter
         (fun case ->
            try_one "ibit_sip plan" n n case (fun out -> plan { t with planned = out }))
         [ "is somebody's list", "2026-04-06\n"
         ; "is one with a note after it", read (t.planned // n) ^ "notes: keep\n"
         ])
    [ "sessions.txt", (); "requests.jsonl", () ];
  (* Another run's sealed freeze is evidence too. *)
  let other = temp () in
  if seal intact ~costs:[ "--addition"; "venue=1" ] ~out:other <> 0
  then failwith "not sealed";
  List.iter
    (fun (name, run) ->
       let before = snapshot other in
       let code, _ = run () in
       check
         (name ^ " into another sealed freeze: refused, unchanged")
         (code = 2 && snapshot other = before))
    [ ("normalize", fun () -> normalize ~out:other t)
    ; ("plan", fun () -> plan { t with planned = other })
    ; ("export", fun () -> export { t with events = other })
    ; ("ibit_judge", fun () -> judge { t with verdict = other // "verdict.json" })
    ; ("ibit_freeze_report", fun () -> seal intact ~out:other, [])
    ]
;;

(* An audited file without its closing hash, or with a wrong one, is not what normalize
   wrote. A fresh signature over it changes nothing. *)
let closing_hash t =
  let kept = List.map (fun n -> t.normalized // n, read (t.normalized // n)) in
  let files = kept [ "report.json"; "provenance.txt" ] in
  let signed = read t.audit in
  let without p s =
    let lines = List.filter (( <> ) "") (String.split_on_char '\n' s) in
    let n = List.length lines in
    if Filename.basename p = "provenance.txt"
    then String.concat "\n" (List.filteri (fun i _ -> i < n - 2) lines) ^ "\n"
    else
      Yojson.Safe.pretty_to_string
        (`Assoc
            (List.remove_assoc
               "output_sha256"
               (Yojson.Safe.Util.to_assoc (Yojson.Safe.from_string s))))
      ^ "\n"
  and wrong _ s =
    (* The last digit of the last hash. *)
    let i = ref (String.length s - 1) in
    while
      not
        (match s.[!i] with
         | '0' .. '9' | 'a' .. 'f' -> true
         | _ -> false)
    do
      decr i
    done;
    String.mapi (fun j c -> if j = !i then if c = '0' then '1' else '0' else c) s
  in
  check
    "both audited files end with a hash"
    (List.for_all
       (fun (p, s) -> without p s <> s && String.length (without p s) < String.length s)
       files);
  List.iter
    (fun (p, s) ->
       List.iter
         (fun (what, edit) ->
            write p (edit p s);
            (* The report names its provenance; keep that true, so only the hash is off. *)
            let report = t.normalized // "report.json"
            and provenance = t.normalized // "provenance.txt" in
            if p = provenance
            then (
              let l = Yojson.Safe.Util.to_assoc (Yojson.Safe.from_string (read report)) in
              let l =
                List.filter_map
                  (fun (k, v) ->
                     if k = "output_sha256"
                     then None
                     else
                       Some
                         ( k
                         , if k = "provenance_sha256"
                           then `String (sha (read provenance))
                           else v ))
                  l
              in
              write report (Ibit_outputs.json l));
            sign t;
            List.iter
              (fun (name, run) ->
                 let code, reads = run t in
                 check
                   (Printf.sprintf
                      "%s with %s hash, signed again: %s stops"
                      (Filename.basename p)
                      what
                      name)
                   (code = 3 && reads = []))
              quoted;
            List.iter (fun (p, s) -> write p s) files)
         [ "no", without; "a wrong", wrong ])
    files;
  write t.audit signed;
  let code, reads = judge t in
  check "the files as written still judge" (code = 3 && List.length reads = 137);
  (* The verdict and the freeze's explanation close the same way. *)
  check
    "the verdict and the explanation are recognised whole and not otherwise"
    (List.for_all
       (fun (p, own) -> own (read p) && not (own (read p ^ " ")))
       [ t.verdict, Ibit_outputs.own_json "mm-ibit-judge/1"
       ; t.freeze // "freeze.json", Ibit_outputs.own_json "mm-ibit-freeze/1"
       ; t.freeze // "freeze.md", Ibit_outputs.own_markdown
       ])
;;

let () =
  let t = make () in
  check "the clean run seals" (seal intact ~out:t.freeze = 0);
  check "without an approval nothing is planned" (plan t = (3, []));
  write t.approval (approval (identity t));
  let code, reads = plan t in
  check "then 137 requests are planned" (code = 0 && reads = []);
  respond t m ~age_ns:(fun _ _ -> 1_000_000_000);
  check "saved pages normalize" (fst (normalize t) = 0);
  check
    "but export waits for the audit"
    (export t = (3, []) && Sys.readdir t.events = [||]);
  check "and so does the judge" (judge t = (3, []));
  sign t;
  (* A page changed after the audit: nothing is left behind. *)
  let page = t.pages // "p60.json" in
  let kept = read page in
  let i = String.index kept '3' in
  write page (String.mapi (fun j c -> if j = i then '4' else c) kept);
  let code, _ = export t in
  check
    "a page edited after the audit exports nothing"
    (code <> 0 && Sys.readdir t.events = [||]);
  write page kept;
  check
    "the audited pages export"
    (fst (export t) = 0 && Array.length (Sys.readdir t.events) = 137);
  let _, reads = judge t in
  check
    "the judge reads the 137 files and refuses none"
    (List.length reads = 137 && field t [ "target"; "sessions_refused" ] = `Int 0);
  witness_edits t;
  random_edits t;
  other_freezes t;
  approvals t;
  audits t;
  quote_files t;
  closing_hash t;
  undated t;
  own_files t;
  look_alikes t;
  finish ()
;;

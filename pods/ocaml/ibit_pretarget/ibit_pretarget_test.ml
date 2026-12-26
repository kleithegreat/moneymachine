(* The whole path from a frozen source run to a verdict, through the commands: a freeze
   that is sealed, a person's approval, planning, saved pages, a person's blind audit,
   export and judging. Every file read is counted, so a refusal can be shown to come before
   any log, page or quote file. Pages, quotes and signatures are invented. *)

module P = Ibit_pretarget
module B = Ibit_blind_audit
module Fx = Ibit_design_fixture
module T = Ibit_pretarget_fixture
module Mf = Ibit_manifest
module Q_ = Ibit_quotes
module Qf = Ibit_quote_file
module S = Ibit_sip

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let ( / ) = Filename.concat
let read path = In_channel.with_open_bin path In_channel.input_all
let write path s = Out_channel.with_open_bin path (fun o -> output_string o s)

let rec remove p =
  if (Unix.lstat p).st_kind = S_DIR
  then (
    Array.iter (fun f -> remove (p / f)) (Sys.readdir p);
    Sys.rmdir p)
  else Sys.remove p
;;

let empty_dir p =
  if Sys.file_exists p then remove p;
  Sys.mkdir p 0o700
;;

let contains s sub =
  let n = String.length sub in
  let rec go i = i + n <= String.length s && (String.sub s i n = sub || go (i + 1)) in
  go 0
;;

let replace_first s a b =
  let n = String.length a in
  let rec go i =
    if i + n > String.length s
    then failwith ("not in the file: " ^ a)
    else if String.sub s i n = a
    then String.sub s 0 i ^ b ^ String.sub s (i + n) (String.length s - i - n)
    else go (i + 1)
  in
  go 0
;;

(* ---- Counted reads ---- *)

let seen = ref []

let counted path =
  seen := path :: !seen;
  read path
;;

let with_reads f =
  seen := [];
  let code = f () in
  code, !seen
;;

let sip_exe = Filename.concat (Sys.getcwd ()) "../ibit_sip/ibit_sip_main.exe"
let root = Filename.temp_dir "ibit_pretarget" ""
let freeze = root / "freeze"
let approval = root / "approval.json"
let audit = root / "audit.json"
let out = root / "normalized"
let pages = root / "pages"
let events = root / "events"
let plan_dir = root / "plan"
let log = root / "log.jsonl"
let supplement = root / "supplement.json"
let verdict = root / "verdict.json"

(* Reads of anything but the freeze, the approval and the audited files. *)
let target_reads l =
  List.filter
    (fun p ->
       List.exists
         (fun d -> String.starts_with ~prefix:d p)
         [ log; supplement; pages; events ])
    l
;;

let sip args =
  with_reads (fun () ->
    Ibit_sip_cli.run ~read:counted (Array.of_list ("ibit_sip" :: args)))
;;

let frozen = [ "--freeze"; freeze; "--approval"; approval ]
let plan () = sip (("plan" :: frozen) @ [ "--out"; plan_dir ])

let inputs =
  frozen
  @ [ "--log"
    ; log
    ; "--pages"
    ; pages
    ; "--out"
    ; out
    ; "--rev"
    ; String.make 40 'a'
    ; "--target"
    ; ".#mmpods"
    ; "--license"
    ; "synthetic"
    ; "--supplement"
    ; supplement
    ]
;;

let normalize () = sip ("normalize" :: inputs)
let export () = sip (("export" :: inputs) @ [ "--audit"; audit; "--events"; events ])

let judge ?(args = []) () =
  with_reads (fun () ->
    Ibit_judge_cli.run
      ~read:counted
      (Array.of_list
         (("ibit_judge" :: frozen)
          @ [ "--normalized"
            ; out
            ; "--audit"
            ; audit
            ; "--quotes"
            ; events
            ; "--out"
            ; verdict
            ]
          @ args)))
;;

let identity () = S.sha256 (read (freeze / P.record_name))

(* ---- The freeze ---- *)

let m = Fx.build Fx.default

(* With fields of a real run that the manifest does not hold. *)
let with_unheld (f : P.files) =
  let compressed = `Assoc [ "sha256", `String (S.sha256 ""); "bytes", `Int 1 ] in
  let more = function
    | "witness", `Assoc l -> "witness", `Assoc (l @ [ "explained_order_pairs", `Int 0 ])
    | "hours", `List hours ->
      let more = function
        | `Assoc l -> `Assoc (l @ [ "compressed", compressed ])
        | j -> j
      in
      "hours", `List (List.map more hours)
    | x -> x
  in
  let fields text =
    Yojson.Safe.(Util.to_assoc (from_string text))
    |> List.remove_assoc "output_sha256"
    |> List.map more
  in
  let options = "options", `Assoc [ "license", `String "synthetic" ] in
  { f with
    report = Ibit_outputs.json (fields f.report @ [ options ])
  ; source = Ibit_outputs.json (fields f.source)
  }
;;

let source_run ?matches m =
  let dir = root / "source" in
  empty_dir dir;
  let f = with_unheld (T.files ?matches m) in
  write (dir / "manifest.txt") f.manifest;
  write (dir / "report.json") f.report;
  write (dir / "source.json") f.source;
  write (dir / "config.json") f.config;
  dir
;;

let seal_from dir ~out ~costs =
  Ibit_freeze_cli.run
    (Array.of_list
       ([ "ibit_freeze_report"
        ; "--manifest"
        ; dir / "manifest.txt"
        ; "--report"
        ; dir / "report.json"
        ; "--source"
        ; dir / "source.json"
        ; "--config"
        ; dir / "config.json"
        ; "--out"
        ; out
        ]
        @ costs))
;;

let seal ?matches ?(costs = [ "--no-additions" ]) m =
  seal_from (source_run ?matches m) ~out:freeze ~costs
;;

let approve ?change () = write approval (T.approval ?change (identity ()))

let sign ?change () =
  write
    audit
    (T.audit
       ?change
       ~identity:(identity ())
       ~report:(read (out / "report.json"))
       ~provenance:(read (out / "provenance.txt"))
       ())
;;

let test_seal () =
  let record = freeze / P.record_name in
  let unsealed name code =
    check ("no record is sealed: " ^ name) (code <> 0 && not (Sys.file_exists record));
    empty_dir freeze
  in
  empty_dir freeze;
  unsealed "a report with no witness match" (seal ~matches:0 m);
  unsealed "a source HOLD" (seal (Fx.build { Fx.default with holds = [ "x", "y" ] }));
  unsealed
    "too few pairs"
    (seal (Fx.build { Fx.default with keep_r = (fun d -> d mod 4 = 0) }));
  unsealed "no choice of extra costs" (seal ~costs:[] m);
  unsealed "a negative extra cost" (seal ~costs:[ "--addition"; "venue=-1" ] m);
  check "a ready run seals" (seal m = 0 && Sys.file_exists record);
  check
    "and no approval is written"
    (List.sort compare (Array.to_list (Sys.readdir freeze))
     = List.sort compare ("freeze.json" :: "freeze.md" :: P.file_names));
  let kept = read record in
  check
    "a sealed freeze is never replaced"
    (seal ~costs:[ "--addition"; "venue=1" ] m = 2 && read record = kept)
;;

(* ---- Saved pages ---- *)

let quick = { T.positive with drop = (fun d t -> not (T.near_a_mark d t)) }

let save_pages () =
  let days = List.map (fun d -> d, T.day_quotes quick d) Fx.sessions in
  let plan =
    Result.get_ok
      (S.plan
         (Result.get_ok (S.parse_config T.config))
         (List.map S.regular_session Fx.sessions))
  in
  empty_dir pages;
  write
    log
    (T.log
       ~sent_ms:(Int.div (Option.get (S.ns_of_rfc3339 "2027-03-02T00:00:00Z")) 1_000_000)
       ~body:(fun name s -> write (pages / name) s)
       (List.map
          (fun (r : S.request) -> r, T.pages (List.assoc r.window.date days))
          (S.requests plan)));
  write supplement (T.supplement days)
;;

(* ---- Tampering ---- *)

(* Runs [f] with one file changed and puts the file back. *)
let changed path edit f =
  let kept = read path in
  (match edit kept with
   | Some s -> write path s
   | None -> Sys.remove path);
  f ();
  write path kept
;;

let commands =
  [ "plan", plan; "normalize", normalize; "export", export; "judge", judge ?args:None ]
;;

let outputs () =
  List.concat_map
    (fun d ->
       List.map (fun f -> d / f, S.sha256 (read (d / f))) (Array.to_list (Sys.readdir d)))
    [ plan_dir; out; events ]
  |> List.sort compare
;;

let refused ?(commands = commands) name path edit =
  changed path edit (fun () ->
    List.iter
      (fun (c, run) ->
         let before = outputs () in
         let code, reads = run () in
         check
           (Printf.sprintf "%s: %s stops with no log, page or quote read" name c)
           (code = 3 && target_reads reads = [] && outputs () = before))
      commands)
;;

let some f s = Some (f s)
let swap a b = some (fun s -> replace_first s a b)

let test_tampered_freeze () =
  let at n = freeze / n in
  (* The reported case: only the witness count in the handoff report is edited. *)
  refused
    "witness.matches set to 0"
    (at "report.json")
    (swap {|"matches": 12000|} {|"matches": 0|});
  refused
    "a stale report that would still pass its gates"
    (at "report.json")
    (swap {|"matches": 12000|} {|"matches": 12001|});
  refused
    "a report whose replay found an issue"
    (at "report.json")
    (swap {|"validity": []|} {|"validity": [ "conflict" ]|});
  refused "a respaced report" (at "report.json") (some (fun s -> s ^ " "));
  refused "no report" (at "report.json") (Fun.const None);
  refused
    "another run's manifest"
    (at "manifest.txt")
    (Fun.const (Some (Mf.render (Fx.edit m Mf.Matches List.tl))));
  refused
    "a HOLD manifest"
    (at "manifest.txt")
    (Fun.const
       (Some (Mf.render (Fx.build { Fx.default with holds = [ "witness_hold", "x" ] }))));
  refused "another archive hash" (at "source.json") (swap {|"path": "|} {|"path": "x|});
  refused
    "another request configuration"
    (at "config.json")
    (swap {|"calls_per_minute":200|} {|"calls_per_minute":100|});
  let record = at P.record_name in
  refused
    "a cost added to the record"
    record
    (swap {|"additions": []|} {|"additions": [ { "label": "venue", "bps": "1" } ]|});
  refused
    "a lower fixed cost"
    record
    (swap {|"slippage_bps": "4"|} {|"slippage_bps": "3"|});
  refused
    "a wider quote age"
    record
    (swap {|"max_quote_age_ms": 2000|} {|"max_quote_age_ms": 9000|});
  refused "no record" record (Fun.const None)
;;

let test_approval () =
  let other name change =
    refused name approval (Fun.const (Some (T.approval ~change (identity ()))))
  in
  refused "no approval" approval (Fun.const None);
  refused
    "an approval of another record"
    approval
    (Fun.const (Some (T.approval (S.sha256 "another"))));
  other "rights unresolved" [ "rights_resolved", Some (`Bool false) ];
  other "rights not mentioned" [ "rights_resolved", None ];
  other "a decision that is not approval" [ "decision", Some (`String "pending") ];
  other "nobody's approval" [ "approved_by", Some (`String " ") ];
  other "an undated approval" [ "approved_at", Some (`String "today") ];
  other "an unknown field" [ "waived", Some (`Bool true) ]
;;

let test_audit () =
  let commands = [ "export", export; "judge", judge ?args:None ] in
  let refused name path edit = refused ~commands name path edit in
  let other name change =
    refused
      name
      audit
      (Fun.const
         (Some
            (T.audit
               ~change
               ~identity:(identity ())
               ~report:(read (out / "report.json"))
               ~provenance:(read (out / "provenance.txt"))
               ())))
  in
  refused "no blind audit" audit (Fun.const None);
  refused
    "the approval in place of the audit"
    audit
    (Fun.const (Some (T.approval (identity ()))));
  other "a failed audit" [ "decision", Some (`String "failed") ];
  other "nobody's audit" [ "signed_by", Some (`String "") ];
  other "an audit of another freeze" [ "pretarget_sha256", Some (`String (S.sha256 "")) ];
  other
    "an audit of another provenance"
    [ "provenance_sha256", Some (`String (S.sha256 "")) ];
  other "an audit of another report" [ "report_sha256", Some (`String (S.sha256 "")) ];
  refused
    "a report changed after the audit"
    (out / "report.json")
    (some (fun s -> s ^ "\n"));
  refused
    "a provenance changed after the audit"
    (out / "provenance.txt")
    (swap "synthetic" "licensed");
  (* Nor does a signature make an edited report one that normalize wrote. *)
  let signed = read audit
  and report = out / "report.json" in
  List.iter
    (fun (name, edit) ->
       changed report edit (fun () ->
         sign ();
         List.iter
           (fun (c, run) ->
              let code, reads = run () in
              check
                (Printf.sprintf "signed over %s: %s stops" name c)
                (code = 3 && target_reads reads = []))
           commands))
    [ "a report with a state edited", swap {q|"state": "ready"|q} {q|"state": "hold"|q}
    ; ( "a report with another hash"
      , swap {q|"output_sha256": "|q} {q|"output_sha256": "0|q} )
    ; "a report without its hash", swap "output_sha256" "output_sha"
    ; "a report with a note after it", some (fun s -> s ^ "\n")
    ];
  write audit signed;
  (* Re-signing does not help a provenance made under another approval. *)
  let kept = read approval, read audit in
  approve ~change:[ "rights_reference", Some (`String "another synthetic one") ] ();
  sign ();
  List.iter
    (fun (c, run) ->
       let code, reads = run () in
       check
         (Printf.sprintf "normalized under another approval: %s stops" c)
         (code = 3 && target_reads reads = []))
    commands;
  write approval (fst kept);
  write audit (snd kept)
;;

(* ---- From pages to verdict ---- *)

let quote_file d = events / Qf.file_name d
let d0 = List.hd Fx.sessions

let test_export () =
  let nothing name run code =
    let got, _ = run () in
    check name (got = code && Sys.readdir events = [||])
  in
  let first_page = pages / (S.date_name d0 ^ "-0.json") in
  changed first_page (swap {|"as":500|} {|"as":400|}) (fun () ->
    nothing "a page changed after the audit exports nothing" export 3);
  changed
    log
    (some (fun s -> replace_first s {|"done_ms":|} {|"done_ms":1|}))
    (fun () ->
       let code, _ = export () in
       check
         "a log changed after the audit exports nothing"
         (code <> 0 && Sys.readdir events = [||]));
  nothing
    "another build exports nothing"
    (fun () ->
       sip
         (("export"
           :: List.map
                (fun s -> if s = String.make 40 'a' then String.make 40 'b' else s)
                inputs)
          @ [ "--audit"; audit; "--events"; events ]))
    3;
  let code, reads = export () in
  check
    "an audited run exports every session"
    (code = 0 && Array.length (Sys.readdir events) = 137 && target_reads reads <> []);
  check "and does not replace them" (fst (export ()) = 2)
;;

let string_at k =
  Yojson.Safe.Util.(to_string (member k (Yojson.Safe.from_string (read verdict))))
;;

let test_judge () =
  let code, reads = judge () in
  let quote_reads l = List.filter (String.starts_with ~prefix:events) l in
  check
    "the positive world passes from its pages"
    (code = 0 && string_at "verdict" = "ARCHIVE PASS (independent review only)");
  check "each quote file read once" (List.length (quote_reads reads) = 137);
  check
    "the verdict names the record and both signatures"
    (string_at "pretarget_sha256" = identity ()
     && string_at "approval_sha256" = S.sha256 (read approval)
     && string_at "audit_sha256" = S.sha256 (read audit)
     && string_at "provenance_sha256" = S.sha256 (read (out / "provenance.txt")));
  let held name edit =
    changed (quote_file d0) edit (fun () ->
      let code, _ = judge ~args:[ "--reps"; "99" ] () in
      check name (code = 3 && contains (read verdict) (Qf.file_name d0)))
  in
  held
    "a quote file that is not the audited one is a HOLD"
    (swap {|"ask_size":500|} {|"ask_size":499|});
  held "so is one that is missing" (Fun.const None);
  (* Another valid session's file under this name. *)
  held "and one swapped for another day's" (Fun.const (Some (read (quote_file (d0 + 3)))));
  let code, _ = judge ~args:[ "--addition"; "venue=1" ] () in
  check "costs cannot be chosen at judging" (code = 2)
;;

let test_before_audit () =
  check
    "a cleared freeze plans every session"
    (fst (plan ()) = 0
     && List.length (String.split_on_char '\n' (read (plan_dir / "requests.jsonl"))) = 138
    );
  (* A page fetched before the approval was fetched without it. *)
  let kept = read approval in
  approve ~change:[ "approved_at", Some (`String "2027-03-02T00:00:02Z") ] ();
  let code, reads = normalize () in
  check
    "a request sent before the approval stops normalize before any page"
    (code = 3 && not (List.exists (String.starts_with ~prefix:pages) reads));
  write approval kept;
  let code, reads = normalize () in
  check
    "a cleared freeze normalizes the saved pages"
    (code = 0
     && List.length (List.filter (String.starts_with ~prefix:pages) reads)
        = Array.length (Sys.readdir pages));
  check
    "normalize exports nothing"
    (Sys.readdir events = [||]
     && List.sort compare (Array.to_list (Sys.readdir out))
        = [ "provenance.txt"; "report.json" ]);
  check
    "and has no way to"
    (fst (sip (("normalize" :: inputs) @ [ "--events"; events ])) = 2);
  check
    "the provenance names the record and the approval"
    (let p = read (out / "provenance.txt") in
     contains p (identity ()) && contains p (S.sha256 kept))
;;

(* ---- Operator files ---- *)

let test_operator_files () =
  let report = out / "report.json" in
  let kept = read report, read (out / "provenance.txt") in
  let first_ask =
    match (List.hd (T.day_quotes quick d0)).kind with
    | Q_.Quote q -> Printf.sprintf "%.4f" (float (Ibit_cost.micros q.ask) *. 1e-6)
    | _ -> assert false
  in
  check
    "no audited file holds a price"
    (contains (read (pages / (S.date_name d0 ^ "-0.json"))) first_ask
     && not (contains (fst kept) first_ask || contains (snd kept) first_ask));
  let bare = List.filteri (fun i _ -> i < List.length inputs - 2) inputs in
  check
    "without a supplement normalize is a HOLD"
    (fst (sip ("normalize" :: bare)) = 3 && contains (read report) {q|"state": "hold"|q});
  check "a dirty tree is refused" (fst (sip (("normalize" :: inputs) @ [ "--dirty" ])) = 2);
  let stops name edit =
    ignore (normalize ());
    changed log edit (fun () ->
      check
        (name ^ " stops the run and leaves no earlier report")
        (fst (normalize ()) = 1 && not (Sys.file_exists report)))
  in
  let first s = String.sub s 0 (String.index s '\n' + 1) in
  stops "a record that repeats an attempt" (some (fun s -> s ^ first s));
  stops
    "a record that skips one"
    (some (fun s ->
       let n = String.length (first s) in
       String.sub s n (String.length s - n)));
  changed
    log
    (swap ({q|"body":"|q} ^ S.date_name d0) ({q|"body":"../|q} ^ S.date_name d0))
    (fun () ->
       check "body names cannot leave the pages directory" (fst (normalize ()) = 1));
  check "unknown commands are refused" (fst (sip [ "fetch" ]) = 2);
  check
    "the same inputs give the same two files"
    (fst (normalize ()) = 0 && (read report, read (out / "provenance.txt")) = kept)
;;

(* ---- Other files ---- *)

let rec tree p =
  match (Unix.lstat p).st_kind with
  | S_DIR ->
    Sys.readdir p
    |> Array.to_list
    |> List.sort compare
    |> List.concat_map (fun f -> tree (p / f))
  | S_LNK -> [ p, "-> " ^ Unix.readlink p ]
  | _
    when List.exists
           (fun d -> String.starts_with ~prefix:d p)
           [ pages; events; log; supplement ] ->
    (* Too many bytes to hash for every case. *)
    let s = Unix.lstat p in
    [ p, Printf.sprintf "%d %d %.6f" s.st_ino s.st_size s.st_mtime ]
  | _ -> [ p, S.sha256 (read p) ]
;;

let rec with_arg k v = function
  | k' :: _ :: rest when k' = k -> k :: v :: rest
  | a :: rest -> a :: with_arg k v rest
  | [] -> [ k; v ]
;;

(* A wrong output directory costs nothing: exit 2, and every file under [root] is as it
   was. Runs with the freeze sealed and every step's outputs in place. *)
let test_other_files () =
  let untouched name run =
    let before = tree root in
    let code, reads = with_reads run in
    check
      ("refused, nothing changed: " ^ name)
      (code = 2 && target_reads reads = [] && tree root = before)
  in
  let sip args () = Ibit_sip_cli.run ~read:counted (Array.of_list ("ibit_sip" :: args)) in
  let judge_to path () =
    Ibit_judge_cli.run
      ~read:counted
      (Array.of_list
         (("ibit_judge" :: frozen)
          @ [ "--normalized"
            ; out
            ; "--audit"
            ; audit
            ; "--quotes"
            ; events
            ; "--out"
            ; path
            ; "--reps"
            ; "99"
            ]))
  in
  let normalize_to dir = sip ("normalize" :: with_arg "--out" dir inputs) in
  let plan_to dir = sip (("plan" :: frozen) @ [ "--out"; dir ]) in
  let export_to dir =
    sip (("export" :: inputs) @ [ "--audit"; audit; "--events"; dir ])
  in
  let explain dir () =
    let s = root / "source" in
    Ibit_freeze_cli.run
      [| "ibit_freeze_report"
       ; "--manifest"
       ; s / "manifest.txt"
       ; "--report"
       ; s / "report.json"
       ; "--out"
       ; dir
      |]
  in
  let link = root / "link" in
  Unix.symlink freeze link;
  List.iter
    (fun (name, dir) ->
       untouched ("normalize into " ^ name) (normalize_to dir);
       untouched ("plan into " ^ name) (plan_to dir);
       untouched ("export into " ^ name) (export_to dir);
       untouched ("a verdict into " ^ name) (judge_to (dir / "judge.json")))
    [ "the freeze", freeze
    ; "a link to it", link
    ; "it by another path", out / ".." / "freeze"
    ];
  ignore (source_run m);
  untouched "normalize into the handoff's directory" (normalize_to (root / "source"));
  untouched "a freeze report into a sealed freeze" (explain freeze);
  List.iter
    (fun (name, path) -> untouched ("a verdict over " ^ name) (judge_to path))
    [ "the sealed report", freeze / "report.json"
    ; "the approval", approval
    ; "the audit", audit
    ; "the audited report", out / "report.json"
    ; "a quote file", quote_file d0
    ; "a directory", pages
    ];
  let other = root / "other" in
  let with_other make name run =
    empty_dir other;
    make ();
    untouched name run
  in
  let foreign n () = write (other / n) "mine\n" in
  let linked n target () = Unix.symlink target (other / n) in
  with_other
    (foreign "report.json")
    "normalize over someone's report.json"
    (normalize_to other);
  with_other
    (foreign "provenance.txt")
    "normalize over someone's provenance.txt"
    (normalize_to other);
  with_other
    (linked "report.json" (out / "report.json"))
    "normalize through a link to its own report"
    (normalize_to other);
  with_other (foreign "sessions.txt") "plan over someone's sessions.txt" (plan_to other);
  with_other
    (foreign "requests.jsonl")
    "plan over someone's requests.jsonl"
    (plan_to other);
  with_other
    (linked "sessions.txt" (root / "nowhere"))
    "plan through a dangling link"
    (plan_to other);
  let day = Qf.file_name d0 in
  with_other (foreign day) "export over someone's quote file" (export_to other);
  with_other
    (foreign (day ^ ".part"))
    "export over someone's partial file"
    (export_to other);
  with_other
    (linked day (root / "nowhere"))
    "export through a dangling link"
    (export_to other);
  with_other
    (linked "judge.json" verdict)
    "a verdict through a link to an earlier one"
    (judge_to (other / "judge.json"));
  with_other
    (foreign "freeze.json")
    "a freeze report over someone's freeze.json"
    (explain other);
  with_other
    (foreign "freeze.md")
    "a freeze report over someone's freeze.md"
    (explain other);
  (* A command's own earlier output is replaced, and nothing beside it is. *)
  let mine = "mine\n" in
  let beside = List.map (fun n -> other / (n ^ ".tmp")) in
  let replaces name files run =
    empty_dir other;
    let strangers = beside files in
    List.iter (fun p -> write p mine) strangers;
    let first = run () in
    let second = run () in
    check
      (name ^ " replaces its own output and keeps files beside it")
      (first <> 2
       && second = first
       && List.for_all (fun p -> read p = mine) strangers
       && List.length (tree other) = 2 * List.length files)
  in
  replaces "plan" [ "sessions.txt"; "requests.jsonl" ] (plan_to other);
  replaces "normalize" [ "report.json"; "provenance.txt" ] (normalize_to other);
  replaces "a freeze report" [ "freeze.json"; "freeze.md" ] (explain other);
  replaces "a verdict" [ "judge.json" ] (judge_to (other / "judge.json"));
  (* Only a whole, unedited output is this tool's own: a marker anywhere in a file, its
     first line included, says nothing about the rest. *)
  let edits text =
    let n = String.length text in
    [ "one with a note after it", text ^ "notes: keep\n"
    ; "one with a note before it", "notes: keep\n" ^ text
    ; "one with a comment", "/* keep */" ^ text
    ; "half of one", String.sub text 0 (Int.div n 2)
    ; "one without its last byte", String.sub text 0 (n - 1)
    ; "one given twice", text ^ text
    ; "one with other line ends", String.concat "\r\n" (String.split_on_char '\n' text)
    ; ( "one with a byte changed"
      , String.mapi
          (fun i c -> if i = Int.div n 3 then if c = 'x' then 'y' else 'x' else c)
          text )
    ; "an empty file", ""
    ]
  in
  let marked schema =
    [ "its schema and notes", Printf.sprintf {q|{"schema":"%s","notes":"keep"}|q} schema
    ; "its schema named second", Printf.sprintf {q|{"schema":"x","schema":"%s"}|q} schema
    ; "its schema named first", Printf.sprintf {q|{"schema":"%s","schema":"x"}|q} schema
    ; "its schema inside", Printf.sprintf {q|{"schema":"x","input_schema":"%s"}|q} schema
    ]
  in
  let look_alikes what file run others =
    empty_dir other;
    let code = run () in
    let own = read (other / file) in
    let kept =
      List.filter
        (fun (name, text) ->
           empty_dir other;
           write (other / file) text;
           let before = tree root in
           let code, reads = with_reads run in
           let ok = code = 2 && target_reads reads = [] && tree root = before in
           if not ok then Printf.printf "     %s over %s: exit %d\n" what name code;
           ok)
        (edits own @ others)
    in
    check
      (Printf.sprintf "%s keeps every look-alike of its %s" what file)
      (code <> 2 && List.length kept = List.length (edits own @ others))
  in
  let note first = [ "its first line and notes", first ^ "\nnotes: keep\n" ] in
  look_alikes
    "normalize"
    "report.json"
    (normalize_to other)
    (marked "mm-ibit-sip-report/1");
  look_alikes
    "normalize"
    "provenance.txt"
    (normalize_to other)
    (note S.normalizer_version);
  look_alikes
    "a verdict"
    "judge.json"
    (judge_to (other / "judge.json"))
    (marked "mm-ibit-judge/1");
  look_alikes "a freeze report" "freeze.json" (explain other) (marked "mm-ibit-freeze/1");
  look_alikes "a freeze report" "freeze.md" (explain other) (note "# H-1 source freeze");
  look_alikes "plan" "sessions.txt" (plan_to other) [ "a list of dates", "2026-04-06\n" ];
  look_alikes "plan" "requests.jsonl" (plan_to other) [];
  (* Any sealed freeze, not only the one in use, and however its record looks. *)
  let record = other / P.record_name in
  List.iter
    (fun (state, make) ->
       List.iter
         (fun (name, run) ->
            with_other make (Printf.sprintf "%s beside %s" name state) run)
         [ "normalize", normalize_to other
         ; "plan", plan_to other
         ; "export", export_to other
         ; "a verdict", judge_to (other / "judge.json")
         ; "a freeze report", explain other
         ])
    [ ("another freeze's record", fun () -> write record (read (freeze / P.record_name)))
    ; ("a malformed record", fun () -> write record "{")
    ; ("a record that is a broken link", fun () -> Unix.symlink (root / "nowhere") record)
    ; ("a record that is a directory", fun () -> Sys.mkdir record 0o700)
    ];
  (* A freeze that lost its record is still evidence. *)
  let damaged () =
    List.iter
      (fun f -> if f <> P.record_name then write (other / f) (read (freeze / f)))
      (Array.to_list (Sys.readdir freeze))
  in
  List.iter
    (fun (name, run) ->
       with_other damaged (name ^ " into a freeze without its record") run)
    [ "normalize", normalize_to other
    ; "plan", plan_to other
    ; "export", export_to other
    ; "a verdict", judge_to (other / "judge.json")
    ; "a freeze report", explain other
    ];
  check
    "the handoff knows a freeze by the same names"
    (List.sort compare Ibit_handoff_fs.markers = List.sort compare Ibit_outputs.markers);
  let l = [ "schema", `String "x/1"; "n", `List [ `Int 1; `Null ] ] in
  check
    "the handoff closes its JSON files the same way"
    (Ibit_handoff_fs.sealed_json l = Ibit_outputs.json l);
  (* A file that arrives while a command runs is no more its own than one found at the
     start. *)
  let late name ~on ~arrives run =
    empty_dir other;
    let came = ref false in
    let hooked path =
      if (not !came) && String.starts_with ~prefix:on path
      then (
        came := true;
        write (other / arrives) mine);
      read path
    in
    let code = run hooked in
    check
      ("kept, and the run fails: a file that arrives during " ^ name)
      (!came
       && code = 1
       && Sys.readdir other = [| arrives |]
       && read (other / arrives) = mine)
  in
  let sip_with args hooked =
    Ibit_sip_cli.run ~read:hooked (Array.of_list ("ibit_sip" :: args))
  in
  let judge_with hooked =
    Ibit_judge_cli.run
      ~read:hooked
      (Array.of_list
         (("ibit_judge" :: frozen)
          @ [ "--normalized"
            ; out
            ; "--audit"
            ; audit
            ; "--quotes"
            ; events
            ; "--out"
            ; other / "judge.json"
            ; "--reps"
            ; "99"
            ]))
  in
  let into = sip_with ("normalize" :: with_arg "--out" other inputs) in
  late "normalize" ~on:pages ~arrives:"report.json" into;
  late "normalize, sealing its directory" ~on:pages ~arrives:P.record_name into;
  late
    "export"
    ~on:pages
    ~arrives:day
    (sip_with (("export" :: inputs) @ [ "--audit"; audit; "--events"; other ]));
  late "judging" ~on:events ~arrives:"judge.json" judge_with;
  (* [normalize] clears its earlier outputs once its inputs are read, however long that
     took. [change] happens during the read; whatever it leaves must stay, all of it. *)
  let during ?(start = []) name change run =
    empty_dir other;
    List.iter (fun (n, s) -> write (other / n) s) start;
    let left = ref [] in
    let code =
      run (fun () ->
        change ();
        left := tree other)
    in
    let ok = code = 1 && !left <> [] && tree other = !left in
    if not ok
    then Printf.printf "     exit %d, %d files left\n" code (List.length (tree other));
    check ("kept, and the run fails: during the read, " ^ name) ok
  in
  (* As a slow reader meets it: the log is a pipe, and the change comes after the command
     has opened it and before it sees the end. *)
  let fifo = root / "fifo" in
  Unix.mkfifo fifo 0o600;
  let through_fifo change =
    let args = with_arg "--log" fifo (with_arg "--out" other inputs) in
    let null = Unix.openfile "/dev/null" [ O_RDWR ] 0 in
    let pid =
      Unix.create_process
        sip_exe
        (Array.of_list (sip_exe :: "normalize" :: args))
        null
        null
        null
    in
    Unix.close null;
    let exit_code = function
      | _, Unix.WEXITED code -> code
      | _ -> -1
    in
    (* A writer can open the pipe only once a reader has; a command that stops before that
       must not leave the test waiting. *)
    let rec attach () =
      match Unix.openfile fifo [ O_WRONLY; O_NONBLOCK ] 0 with
      | hold ->
        change ();
        Unix.close hold;
        exit_code (Unix.waitpid [] pid)
      | exception Unix.Unix_error (ENXIO, _, _) ->
        (match Unix.waitpid [ WNOHANG ] pid with
         | 0, _ ->
           Unix.sleepf 0.01;
           attach ()
         | ended -> exit_code ended)
    in
    attach ()
  in
  let hooked ~on change =
    let came = ref false in
    into (fun path ->
      if (not !came) && String.starts_with ~prefix:on path
      then (
        came := true;
        change ());
      read path)
  in
  let put files () = List.iter (fun (n, s) -> write (other / n) s) files in
  let sealed =
    List.map (fun f -> f, read (freeze / f)) (Array.to_list (Sys.readdir freeze))
  in
  let audited =
    List.map (fun f -> f, read (out / f)) [ "report.json"; "provenance.txt" ]
  in
  let foreign = [ "report.json", {q|{"schema":"desktop-summary/1"}|q} ^ "\n" ] in
  check "a sealed freeze is seven files" (List.length sealed = 7);
  during "a whole freeze, through a pipe" (put sealed) through_fifo;
  during "someone's report.json, through a pipe" (put foreign) through_fifo;
  List.iter
    (fun (input, on) ->
       let run = hooked ~on in
       let during ?start name = during ?start (Printf.sprintf "%s (%s)" name input) in
       during "a whole freeze" (put sealed) run;
       during "someone's report.json" (put foreign) run;
       during "someone's provenance.txt" (put [ "provenance.txt", mine ]) run;
       (* Another run's genuine pair may be the one that was signed. *)
       during "another run's two files" (put audited) run;
       during ~start:audited "a freeze over earlier outputs" (put sealed) run;
       List.iter
         (fun n ->
            during ~start:audited (n ^ " beside earlier outputs") (put [ n, mine ]) run)
         Ibit_outputs.markers;
       List.iter
         (fun (n, s) ->
            during
              ~start:audited
              ("an edit of the earlier " ^ n)
              (put [ n, s ^ mine ])
              run;
            during
              ~start:audited
              ("a link in place of the earlier " ^ n)
              (fun () ->
                 Sys.remove (other / n);
                 Unix.symlink (out / n) (other / n))
              run)
         audited)
    [ "log", log; "supplement", supplement ];
  empty_dir other;
  put audited ();
  let code = through_fifo ignore in
  check
    "earlier outputs that nobody touched are still replaced"
    (code = 3
     && read (other / "report.json") <> List.assoc "report.json" audited
     && List.length (tree other) = 2);
  (* The other long runs, with a genuine output of another run. *)
  let verdict_of_another = read verdict in
  empty_dir other;
  let came = ref false in
  let code =
    judge_with (fun path ->
      if (not !came) && String.starts_with ~prefix:events path
      then (
        came := true;
        write (other / "judge.json") verdict_of_another);
      read path)
  in
  check
    "kept, and the run fails: another run's verdict that arrives during judging"
    (!came && code = 1 && read (other / "judge.json") = verdict_of_another);
  (* A failed export removes what it wrote, not what has taken its place. *)
  empty_dir other;
  let part = day ^ ".part" in
  let later = pages / S.date_name (List.nth Fx.sessions 5) in
  let code =
    sip_with
      (("export" :: inputs) @ [ "--audit"; audit; "--events"; other ])
      (fun path ->
         if String.starts_with ~prefix:later path
         then List.iter (fun n -> write (other / n) mine) [ day; part ];
         read path)
  in
  check
    "kept, and the run fails: a file that takes the place of a partial export"
    (code = 1
     && List.sort compare (Array.to_list (Sys.readdir other)) = [ day; part ]
     && read (other / part) = mine
     && read (other / day) = mine)
;;

(* ---- Costs ---- *)

let test_costs () =
  let id costs =
    match P.make (T.files m) ~additions:costs with
    | Ok t -> P.identity t
    | Error _ -> ""
  in
  let bp s = Q.of_string s in
  let venue = { Ibit_cost.label = "venue"; bp = bp "3/10" } in
  check
    "the cost choice is part of the identity"
    (id [] <> "" && id [ venue ] <> "" && id [] <> id [ venue ]);
  let f = T.files m in
  let t = Result.get_ok (P.make f ~additions:[ venue ]) in
  match P.clear f ~record:(P.render t) ~approval:(T.approval (P.identity t)) with
  | Ok c -> check "and is read back exactly" (P.additions c = [ venue ])
  | Error l -> check (String.concat "; " l) false
;;

(* ---- Age ---- *)

(* The adapter's label and the judge's, from the exported file, on the same page: one quote
   whose exact age at the entry mark is 2 s plus [ns]. *)
let test_age () =
  let decision_ms = Fx.am_s d0 in
  let entry = decision_ms + Q_.primary_latency_ms in
  let exit = entry + Q_.primary_horizon_ms in
  let at t =
    match T.day_quotes T.positive d0 with
    | e :: _ -> { e with event_ms = t; avail_ms = None }
    | [] -> assert false
  in
  let quotes = [ at (entry - Q_.quote_stale_ms); at (exit - 1_000) ] in
  let schedule =
    { Q_.decision_ms
    ; latency_ms = Q_.primary_latency_ms
    ; horizon_ms = Q_.primary_horizon_ms
    }
  in
  let plan =
    Result.get_ok
      (S.plan (Result.get_ok (S.parse_config T.config)) [ S.regular_session d0 ])
  in
  let r = List.hd (S.requests plan) in
  let both older_by =
    let ns t = if t < exit - 1_000 then -older_by else 0 in
    let body = List.hd (T.pages ~ns quotes) in
    let avail ns_ = Some (ns_ + 1_000_000) in
    let evidence = { S.doc = "synthetic document"; sha256 = String.make 64 'e' } in
    let covering =
      Some
        { S.evidence
        ; value = { S.from_ns = r.window.start_ns; to_ns = r.window.end_ns; list = [] }
        }
    in
    let sup =
      { S.nbbo = Some evidence
      ; time_semantics = Some evidence
      ; tie_order = None
      ; absent_side = None
      ; conditions = Some { S.evidence; value = [ ("C", "X"), S.Firm ] }
      ; availability = Some { S.evidence; value = avail }
      ; halts = covering
      ; corrections =
          Some
            { S.evidence
            ; value =
                { S.from_ns = r.window.start_ns; to_ns = r.window.end_ns; list = [] }
            }
      }
    in
    let t0 = Int.div r.window.end_ns 1_000_000 + 86_400_000 in
    let attempt =
      { S.request_id = r.id
      ; page = 0
      ; attempt = 1
      ; sent_ms = t0
      ; done_ms = t0 + 5
      ; outcome = (fun () -> S.Fetch.Response { status = 200; body })
      }
    in
    let got = ref None in
    let run =
      S.replay plan sup (Seq.return attempt) ~on_session:(fun s -> got := Some s)
    in
    let s = if Result.is_ok run then Option.get !got else failwith "replay" in
    let adapter =
      match S.label (Result.get_ok (S.join s)) ~additions:[] schedule with
      | Ok l -> l
      | Error _ -> failwith "label"
    in
    let day = Result.get_ok (Qf.of_bytes (Option.get (S.export s))) in
    let feed = Result.get_ok (Q_.feed day.events) in
    let judged =
      Q_.label Q_.Receipt_causal feed ~additions:[] schedule
      |> Result.get_ok
      |> Q_.exact_age ~time_ns:(Qf.time_ns day)
    in
    adapter, judged
  in
  let filled = function
    | Q_.Complete _ -> true
    | _ -> false
  in
  List.iter
    (fun (ns, fills) ->
       let a, j = both ns in
       check
         (Printf.sprintf
            "2 s and %d ns: adapter and judge agree, %s"
            ns
            (if fills then "filled" else "stale"))
         (a = j && filled j = fills))
    [ 0, true; 1, false; 999_999, false; 1_000_000, false; -1, true ]
;;

(* ---- Edited source runs ---- *)

(* The source run's two JSON files with one value edited, and their closing hash left as it
   was. The manifest is intact. *)

let rec set keys v j =
  match keys, j with
  | [], _ -> v
  | "0" :: tl, `List (x :: rest) -> `List (set tl v x :: rest)
  | k :: tl, `Assoc l when List.mem_assoc k l ->
    `Assoc (List.map (fun (n, x) -> n, if n = k then set tl v x else x) l)
  | k :: _, _ -> failwith ("no field " ^ k)
;;

let on_json f text =
  Yojson.Safe.pretty_to_string (f (Yojson.Safe.from_string text)) ^ "\n"
;;

let edited keys v = on_json (set keys v)

let without_hash =
  on_json (function
    | `Assoc l -> `Assoc (List.remove_assoc "output_sha256" l)
    | j -> j)
;;

let source_edits =
  let hash = "output_sha256" in
  let zero = `String (String.make 64 '0') in
  [ "report.json", "its license", edited [ "options"; "license" ] (`String "local-use")
  ; "report.json", "a witness count", edited [ "witness"; "buys" ] (`Int 6_001)
  ; ( "report.json"
    , "a witness count the manifest does not hold"
    , edited [ "witness"; "explained_order_pairs" ] (`Int 1) )
  ; "source.json", "an archive hash", edited [ "hours"; "0"; "compressed"; "sha256" ] zero
  ; ( "source.json"
    , "an archive byte count"
    , edited [ "hours"; "0"; "compressed"; "bytes" ] (`Int 0) )
  ; "source.json", "a logical hash", edited [ "hours"; "0"; "logical"; "sha256" ] zero
  ; ( "source.json"
    , "a logical byte count"
    , edited [ "hours"; "0"; "logical"; "bytes" ] (`Int 0) )
  ; "source.json", "the witness digest", edited [ "witness"; "match_digest" ] zero
  ]
  @ List.concat_map
      (fun file ->
         [ file, "no closing hash", without_hash
         ; file, "another closing hash", edited [ hash ] zero
         ; file, "a closing hash that is not one", edited [ hash ] (`String "none")
         ; file, "a null closing hash", edited [ hash ] `Null
         ; (file, "a space after it", fun s -> s ^ " ")
         ])
      [ "report.json"; "source.json" ]
;;

(* What sealing made of a run edited before it checked the closing hash: a record of the
   edited files, approved, normalized and audited as it stood. Everything is put back. *)
let with_sealed_edit (file, _, edit) f =
  let record = freeze / P.record_name
  and report = out / "report.json"
  and provenance = out / "provenance.txt" in
  let kept =
    List.map
      (fun p -> p, read p)
      [ freeze / file; record; approval; report; provenance; audit ]
  in
  let was = identity ()
  and signed = S.sha256 (read approval) in
  let text = edit (read (freeze / file)) in
  write (freeze / file) text;
  let j = Yojson.Safe.from_string (read record) in
  let j = set [ Filename.chop_extension file ^ "_sha256" ] (`String (S.sha256 text)) j in
  let j =
    if file = "report.json"
    then
      set
        [ "witness" ]
        (Yojson.Safe.Util.member "witness" (Yojson.Safe.from_string text))
        j
    else j
  in
  write record (Yojson.Safe.pretty_to_string ~std:true j ^ "\n");
  approve ();
  let p = replace_first (read provenance) was (identity ()) in
  let p = replace_first p signed (S.sha256 (read approval)) in
  let closing h = "section output\t1\nsha256\t" ^ h ^ "\n" in
  let body = String.sub p 0 (String.length p - String.length (closing (S.sha256 ""))) in
  write provenance (body ^ closing (S.sha256 body));
  (match
     Yojson.Safe.from_string (without_hash (read report))
     |> set [ "provenance_sha256" ] (`String (S.sha256 (read provenance)))
   with
   | `Assoc l -> write report (Ibit_outputs.json l)
   | _ -> assert false);
  sign ();
  f ();
  List.iter (fun (p, s) -> write p s) kept
;;

let test_edited_source_run () =
  let other = root / "edited"
  and costs = [ "--no-additions" ] in
  empty_dir other;
  check "a whole run seals" (seal_from (source_run m) ~out:other ~costs = 0);
  check
    "into the same freeze as before"
    (List.for_all
       (fun n -> read (other / n) = read (freeze / n))
       (Array.to_list (Sys.readdir freeze)));
  let to_other k run = sip (with_arg k other run) in
  let commands =
    [ ("plan", fun () -> sip (("plan" :: frozen) @ [ "--out"; other ]))
    ; "normalize", normalize
    ; ( "export"
      , fun () -> to_other "--events" (("export" :: inputs) @ [ "--audit"; audit ]) )
    ; "judge", judge ?args:None
    ]
  in
  (* With nothing edited, the freeze made by hand here goes through every command. *)
  with_sealed_edit ("report.json", "", Fun.id) (fun () ->
    let before = outputs () in
    List.iter
      (fun (c, run) ->
         empty_dir other;
         let code, _ = run () in
         check ("a whole run goes through: " ^ c) (code = 0 && outputs () = before))
      commands);
  List.iter
    (fun ((file, what, edit) as e) ->
       let name = Printf.sprintf "%s with %s" file what in
       empty_dir other;
       let dir = source_run m in
       write (dir / file) (edit (read (dir / file)));
       let code = seal_from dir ~out:other ~costs in
       check
         (name ^ ": not sealed, nothing written")
         (code = 3 && Sys.readdir other = [||]);
       with_sealed_edit e (fun () ->
         (match P.load ~read ~dir:freeze ~approval with
          | Ok _ -> check (name ^ ": the reason names the file") false
          | Error l ->
            check
              (name ^ ": the reason names the file")
              (List.exists (fun s -> contains s file && contains s "output_sha256") l));
         let before = outputs () in
         List.iter
           (fun (c, run) ->
              empty_dir other;
              let code, reads = run () in
              check
                (Printf.sprintf "%s, sealed earlier: %s stops" name c)
                (code = 3
                 && target_reads reads = []
                 && outputs () = before
                 && Sys.readdir other = [||]))
           commands))
    source_edits;
  (* An earlier explanation stays when sealing is refused. *)
  empty_dir other;
  let dir = source_run m in
  let explained =
    Ibit_freeze_cli.run
      [| "ibit_freeze_report"
       ; "--manifest"
       ; dir / "manifest.txt"
       ; "--report"
       ; dir / "report.json"
       ; "--out"
       ; other
      |]
  in
  let before = tree other in
  write (dir / "source.json") (without_hash (read (dir / "source.json")));
  check
    "a refused seal changes nothing in a directory with an explanation"
    (explained = 0
     && List.length before = 2
     && seal_from dir ~out:other ~costs = 3
     && tree other = before);
  ignore (source_run m);
  remove other
;;

let () =
  Fun.protect
    ~finally:(fun () -> remove root)
    (fun () ->
       List.iter empty_dir [ out; events; plan_dir ];
       test_age ();
       test_costs ();
       test_seal ();
       approve ();
       save_pages ();
       test_before_audit ();
       test_operator_files ();
       sign ();
       test_tampered_freeze ();
       test_approval ();
       test_audit ();
       test_export ();
       test_judge ();
       test_other_files ();
       test_edited_source_run ();
       (* The same tampering once quotes exist. *)
       test_tampered_freeze ();
       test_audit ());
  if !failures > 0 then exit 1;
  print_endline "all ibit_pretarget checks passed"
;;

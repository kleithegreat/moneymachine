(* The ibit_handoff command; contract in ibit_handoff_cli.mli. *)

module Hd = Ibit_handoff
module Fs = Ibit_handoff_fs
module Ck = Ibit_checkpoint
module Sp = Ibit_spill

let usage =
  "ibit_handoff (--root DIR | --tar PART[,PART...] ... [--sums FILE]) --sessions FILE \
   --out DIR --rev SHA --target .#ATTR --license TAG [--coin BTC] [--lag-ms 0] \
   [--documented FILE] [--reuse FILE] [--pool-step-ms 60000] [--dirty] [--leading-legs \
   refuse|exclude] [--work DIR [--resume | --restart] [--checkpoint-hours 24]] \
   [--witness bounded|memory] [--spill 131072] [--fan-in 64]"
;;

exception Stop of int

let fail code msg =
  prerr_endline ("ibit_handoff: " ^ msg);
  raise (Stop code)
;;

type form =
  | Tree of Fs.scan
  | Archive of Ibit_archive.t

let command ~on_event argv =
  let root = ref "" in
  let tars = ref [] in
  let sums = ref "" in
  let sessions = ref "" in
  let out = ref "" in
  let rev = ref "" in
  let target = ref "" in
  let license = ref "" in
  let coin = ref "BTC" in
  let lag_ms = ref 0 in
  let documented = ref "" in
  let reuse = ref "" in
  let pool_step = ref Ibit_design.default_pool.step_ms in
  let dirty = ref false in
  let leading = ref "refuse" in
  let work = ref "" in
  let resume = ref false in
  let restart = ref false in
  let every = ref 24 in
  let witness = ref "bounded" in
  let spill = ref Sp.default_run in
  let fan_in = ref Sp.default_fan_in in
  let spec =
    [ "--root", Arg.Set_string root, "DIR with fills/ and books/ day directories"
    ; ( "--tar"
      , Arg.String (fun s -> tars := String.split_on_char ',' s :: !tars)
      , "PARTS of one compressed archive tar, in order, comma-separated; repeatable" )
    ; "--sums", Arg.Set_string sums, "FILE sha256sum list that the parts must match"
    ; "--sessions", Arg.Set_string sessions, "FILE of full NYSE sessions, YYYY-MM-DD"
    ; "--out", Arg.Set_string out, "DIR for report.json, manifest.txt and source.json"
    ; "--rev", Arg.Set_string rev, "SHA 40-hex commit of the code"
    ; "--target", Arg.Set_string target, ".#ATTR Git-filtered flake target"
    ; "--license", Arg.Set_string license, "TAG license tag of the input files"
    ; "--coin", Arg.Set_string coin, "COIN (default BTC)"
    ; "--lag-ms", Arg.Set_int lag_ms, "MS injected source lag (default 0)"
    ; "--documented", Arg.Set_string documented, "FILE of retransmitted blocks"
    ; "--reuse", Arg.Set_string reuse, "FILE of documented tid reuse"
    ; ( "--pool-step-ms"
      , Arg.Set_int pool_step
      , "MS clock-placebo pool spacing (default 60000; open convention)" )
    ; "--dirty", Arg.Set dirty, " the working tree has uncommitted changes"
    ; ( "--leading-legs"
      , Arg.Symbol ([ "refuse"; "exclude" ], ( := ) leading)
      , " legs dated 2026-04-02 in the first file (default refuse)" )
    ; "--work", Arg.Set_string work, "DIR for checkpoints and spill files"
    ; "--resume", Arg.Set resume, " continue from the checkpoint in --work"
    ; "--restart", Arg.Set restart, " discard the checkpoint in --work and start again"
    ; "--checkpoint-hours", Arg.Set_int every, "N archive hours between checkpoints"
    ; ( "--witness"
      , Arg.Symbol ([ "bounded"; "memory" ], ( := ) witness)
      , " bounded (default) or the in-memory reference" )
    ; "--spill", Arg.Set_int spill, "N legs held in memory by the bounded witness"
    ; "--fan-in", Arg.Set_int fan_in, "N spill files merged at once"
    ]
  in
  (try
     Arg.parse_argv
       ~current:(ref 0)
       argv
       spec
       (fun a -> fail 2 ("unexpected argument " ^ a))
       usage
   with
   | Arg.Bad m -> fail 2 m
   | Arg.Help m ->
     print_string m;
     raise (Stop 0));
  List.iter
    (fun (name, v) -> if !v = "" then fail 2 ("missing " ^ name ^ "\n" ^ usage))
    [ "--sessions", sessions
    ; "--out", out
    ; "--rev", rev
    ; "--target", target
    ; "--license", license
    ];
  let bad cond msg = if cond then fail 2 (msg ^ "\n" ^ usage) in
  bad (!root = "" && !tars = []) "missing --root or --tar";
  bad (!root <> "" && !tars <> []) "--root and --tar exclude each other";
  bad (!sums <> "" && !tars = []) "--sums needs --tar";
  bad (!work = "" && (!resume || !restart)) "--resume and --restart need --work";
  bad (!resume && !restart) "--resume and --restart exclude each other";
  bad (!every < 1) "--checkpoint-hours must be at least 1";
  bad (!spill < 1) "--spill must be at least 1";
  bad (!fan_in < 2) "--fan-in must be at least 2";
  bad (!work <> "" && !work = !out) "--work and --out must differ";
  let read_text path =
    try Fs.read_file path with
    | Sys_error e -> fail 2 e
  in
  let read_opt parse path =
    if path = ""
    then [], "none"
    else (
      let text = read_text path in
      match parse text with
      | Ok v -> v, Digestif.SHA256.(to_hex (digest_string text))
      | Error e -> fail 2 (path ^ ": " ^ e))
  in
  let candidates, sessions_id = read_opt Hd.parse_sessions !sessions in
  let documented, documented_id = read_opt Hd.parse_documented !documented in
  let reuse, reuse_id = read_opt Hd.parse_reuse !reuse in
  if not (Fs.is_dir !out) then fail 2 ("--out is not a directory: " ^ !out);
  if !work <> "" && not (Fs.is_dir !work)
  then fail 2 ("--work is not a directory: " ^ !work);
  (* A refused --resume must not cost the outputs of a run killed while it was deleting
     its checkpoint: those are complete. *)
  if not !resume then Fs.clear ~dir:!out;
  let refused code r = fail code (Ibit_source.refusal_name r) in
  let form =
    if !root <> ""
    then (
      match Fs.scan ~root:!root with
      | Ok s -> Tree s
      | Error l -> fail 2 (String.concat "\n" l))
    else (
      match Ibit_archive.open_tars ~coin:!coin (List.rev !tars) with
      | Error r -> refused 2 r
      | Ok a when !sums = "" -> Archive a
      | Ok a ->
        (match Ibit_archive.verify_volumes a ~sums:(read_text !sums) with
         | Ok a -> Archive a
         | Error r -> refused 2 r))
  in
  let source, listing, skipped, volumes =
    match form with
    | Tree s ->
      (match Fs.hours s with
       | Ok src -> src, Fs.listing s, s.skipped, []
       | Error r -> refused 2 r)
    | Archive a -> Ibit_archive.(source a, listing a, skipped a, volumes a)
  in
  let options =
    { Hd.coin = !coin
    ; lag_ms = !lag_ms
    ; documented
    ; reuse
    ; candidates
    ; code = { Ibit_manifest.rev = !rev; target = !target; dirty = !dirty }
    ; license = !license
    }
  in
  let sha s = Digestif.SHA256.(to_hex (digest_string s)) in
  let binding =
    [ "stage", "ibit_handoff/1"
    ; "executable", Ck.executable_sha256 ()
    ; "rev", !rev
    ; "target", !target
    ; "dirty", string_of_bool !dirty
    ; ("input form", if !root <> "" then "tree" else "tar")
    ; "input listing", sha listing
    ; ( "input part hashes"
      , match volumes with
        | [] -> "none"
        | l ->
          sha
            (String.concat
               " "
               (List.map
                  (fun (v : Ibit_archive.volume) ->
                     Option.value ~default:"unverified" v.sha256)
                  l)) )
    ; "sessions", sessions_id
    ; "documented", documented_id
    ; "reuse", reuse_id
    ; "coin", !coin
    ; "lag_ms", string_of_int !lag_ms
    ; "license", !license
    ; "pool step ms", string_of_int !pool_step
    ; "leading legs", !leading
    ; "witness", !witness
    ; "spill", string_of_int !spill
    ; "fan-in", string_of_int !fan_in
    ]
  in
  let refused_work r = fail 2 (!work ^ ": " ^ Ck.refusal_name r) in
  let checkpoint =
    if !work = ""
    then None
    else if !resume
    then (
      match Ck.resume ~on_event ~dir:!work binding with
      | Ok (c, payload) -> Some (c, payload)
      | Error r -> refused_work r)
    else (
      if !restart
      then (
        match Ck.clear ~dir:!work with
        | Ok () -> ()
        | Error r -> refused_work r);
      match Ck.start ~on_event ~dir:!work binding with
      | Ok c -> Some (c, "")
      | Error (Ck.Occupied _ as r) ->
        fail
          2
          (Printf.sprintf
             "%s: %s; continue it with --resume or discard it with --restart"
             !work
             (Ck.refusal_name r))
      | Error r -> refused_work r)
  in
  if !resume then Fs.clear ~dir:!out;
  (* Without --work the spill files live, and die, under --out. *)
  let spool =
    match checkpoint with
    | Some (c, _) -> Ck.spool c
    | None -> Filename.concat !out "spool"
  in
  let drop_spool () =
    if checkpoint = None && Fs.is_dir spool
    then (
      Array.iter
        (fun n ->
           if Filename.check_suffix n ".run" then Sys.remove (Filename.concat spool n))
        (Sys.readdir spool);
      Sys.rmdir spool)
  in
  (try
     drop_spool ();
     if checkpoint = None then Sys.mkdir spool 0o700
   with
   | Sys_error e -> fail 2 e);
  let store = Sp.Store.create ~on_event ~durable:(checkpoint <> None) spool in
  let resume =
    match checkpoint with
    | None | Some (_, "") -> None
    | Some (_, payload) -> Some (Hd.decode_progress payload)
  in
  (match resume with
   | None -> Sp.Store.sweep store ~keep:[]
   | Some p ->
     List.iter
       (fun r ->
          match Sp.Store.check store r with
          | Ok () -> ()
          | Error e -> fail 2 (Printf.sprintf "%s: damaged spill file %s" !work e))
       (Hd.progress_runs p);
     Sp.Store.sweep store ~keep:(Hd.progress_runs p);
     prerr_endline ("ibit_handoff: resuming, " ^ Hd.progress_note p));
  let save =
    Option.map
      (fun (c, _) p ->
         Ck.save c (Hd.encode_progress p);
         Sp.Store.commit store;
         prerr_endline ("ibit_handoff: checkpoint, " ^ Hd.progress_note p))
      checkpoint
  in
  let plan =
    { Hd.witness_mode =
        (if !witness = "memory"
         then Hd.In_memory
         else Hd.Bounded { store; spill = !spill; fan_in = !fan_in })
    ; leading = (if !leading = "exclude" then Hd.Exclude_leading else Hd.Refuse_leading)
    ; every_hours = !every
    ; save
    ; resume
    }
  in
  (* The run could not finish. Progress already saved stays for --resume. *)
  let stopped msg =
    (try drop_spool () with
     | Sys_error _ -> ());
    if checkpoint <> None
    then prerr_endline ("ibit_handoff: progress is kept in " ^ !work ^ " for --resume");
    fail 1 msg
  in
  let pool = { Ibit_design.default_pool with step_ms = !pool_step } in
  match Hd.run_source ~plan ~pool options source with
  | Error (Hd.Bad_options _ as e) ->
    (match checkpoint with
     | Some (c, "") -> Ck.finish c
     | _ -> drop_spool ());
    fail 2 (Hd.error_name e)
  | Error e -> stopped (Hd.error_name e)
  | exception Sys_error e -> stopped e
  | exception Unix.Unix_error (e, f, p) ->
    stopped (Printf.sprintf "%s %s: %s" f p (Unix.error_message e))
  | exception (Ibit_codec.Corrupt e | Ibit_codec.Truncated e) ->
    stopped ("spill file: " ^ e)
  | Ok o ->
    on_event "outputs";
    Fs.write ~volumes ~dir:!out o ~skipped;
    Option.iter (fun (c, _) -> Ck.finish c) checkpoint;
    drop_spool ();
    (match o.stage with
     | Hd.Ready_for_target_join ->
       print_endline "ready_for_target_join";
       0
     | Hd.Hold hs ->
       List.iter
         (fun h -> Printf.printf "hold %s: %s\n" (Hd.hold_name h) (Hd.hold_detail h))
         hs;
       3)
;;

let run ?(on_event = ignore) argv =
  match command ~on_event argv with
  | code -> code
  | exception Stop code -> code
;;

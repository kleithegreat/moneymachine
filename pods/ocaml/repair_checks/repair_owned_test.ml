(* What ibit_handoff may replace in --out: its own three outputs, whole and unedited, in a
   directory that no freeze was sealed in. Written from the December 23 report of files
   replaced because they mentioned a schema. Everything else is refused with exit 2 before
   any byte of --out or --work changes; interrupted runs of its own still recover. *)

open Repair_kit

let exe = Sys.argv.(1)
let day = date 2026 4 6
let days = [ day; day + 1 ]
let sessions = sessions [ day ]
let names = [ "report.json"; "manifest.txt"; "source.json" ]
let quiet = store Plain days (fun _ -> [])

let busy =
  store Plain days (fun h ->
    if h.kind = Ibit_replay.Fills
    then (
      let start = (h.date * day_ms) + (h.hour * 3_600_000) in
      List.init 800 (fun i ->
        let e = start + (i * 4_000) in
        block ~number:(e / 1000) ~k:(e + 100) ~e [ trade ~sz:"0.1" e ((e / 1000) + i) ]))
    else [])
;;

let args ?(input = quiet) out = input @ identity ~sessions ~out

let finished ?input () =
  let out = temp () in
  let r = run exe (args ?input out) in
  if r.code <> 3 then failwith r.err;
  out
;;

let ours = finished ()
let own n = read (ours // n)

let copy ?(except = []) from =
  let d = temp () in
  Array.iter
    (fun n -> if not (List.mem n except) then write (d // n) (read (from // n)))
    (Sys.readdir from);
  d
;;

(* A real checkpoint: a run of [busy] killed after its first save. *)
let interrupted () =
  let out = temp ()
  and work = temp ()
  and d = temp () in
  let flags = [ "--work"; work; "--checkpoint-hours"; "2" ] in
  let pid = start exe (args ~input:busy out @ flags) ~out:(d // "o") ~err:(d // "e") in
  while not (Sys.file_exists (work // "checkpoint")) do
    Unix.sleepf 0.002
  done;
  Unix.kill pid Sys.sigkill;
  if snd (Unix.waitpid [] pid) <> WSIGNALED Sys.sigkill then failwith "ended too soon";
  work, flags
;;

type mode =
  | Plain_run
  | New_work
  | Resume
  | Restart

let mode_name = function
  | Plain_run -> "plain"
  | New_work -> "with a new --work"
  | Resume -> "--resume"
  | Restart -> "--restart"
;;

(* [out] as the command sees it may be another name for [dir]. *)
let kept ?(mode = Plain_run) ?(also = []) ?out name dir =
  let out = Option.value ~default:dir out in
  let work, a =
    match mode with
    | Plain_run -> [], args out
    | New_work ->
      let w = temp () in
      [ w ], args out @ [ "--work"; w ]
    | Resume | Restart ->
      let w, flags = interrupted () in
      ( [ w ]
      , args ~input:busy out
        @ flags
        @ [ (if mode = Resume then "--resume" else "--restart") ] )
  in
  let dirs = (dir :: work) @ also in
  let shot () = List.map snapshot dirs in
  let before = shot () in
  let r = run exe a in
  let same = before = shot () in
  if not (r.code = 2 && same)
  then
    Printf.printf
      "     exit %d, %s\n"
      r.code
      (if same then "nothing changed" else "files changed");
  check
    (Printf.sprintf "%s, %s: exit 2, nothing changed" name (mode_name mode))
    (r.code = 2 && same)
;;

let all_modes = [ Plain_run; New_work; Resume; Restart ]

let holding files =
  let d = temp () in
  List.iter (fun (n, s) -> write (d // n) s) files;
  d
;;

(* ---- The reported files, word for word ---- *)

let reported =
  [ ( "report.json"
    , {|{"schema":"desktop-summary/1","input_schema":"mm-ibit-handoff/1"}|} ^ "\n" )
  ; ( "source.json"
    , {|{"schema":"desktop-summary/1","input_schema":"mm-ibit-source/1"}|} ^ "\n" )
  ; "manifest.txt", "backup of mm-ibit-manifest/1\nnotes: keep\n"
  ]
;;

let test_reported () =
  List.iter
    (fun mode -> kept ~mode "the three reported files" (holding reported))
    all_modes;
  List.iter
    (fun (n, s) -> kept ("the reported " ^ n ^ " alone") (holding [ n, s ]))
    reported
;;

(* ---- Files that mention, contain or once were an output ---- *)

let doubtful n =
  let s = own n in
  let half = String.sub s 0 (String.length s / 2) in
  let common =
    [ "empty", ""
    ; "cut in half", half
    ; "with a note after it", s ^ "notes: keep\n"
    ; "with a note before it", "notes: keep\n" ^ s
    ; "given twice", s ^ s
    ; "with Windows line ends", String.concat "\r\n" (String.split_on_char '\n' s)
    ; ( "another output under its name"
      , own (if n = "report.json" then "source.json" else "report.json") )
    ]
  in
  match n with
  | "manifest.txt" ->
    common
    @ [ "its first line only", "mm-ibit-manifest/1\n"
      ; ( "its first line and prose"
        , "mm-ibit-manifest/1\nis the format of the file I lost\n" )
      ]
  | _ ->
    let schema = if n = "report.json" then "mm-ibit-handoff/1" else "mm-ibit-source/1" in
    let body = String.sub s 1 (String.length s - 1) in
    let f fmt = Printf.sprintf fmt schema in
    common
    @ [ "the schema one level down", f {|{"about":{"schema":"%s"}}|}
      ; "the schema in a list", f {|[{"schema":"%s"}]|}
      ; "the schema alone as text", f {|"%s"|}
      ; "the schema as a key", f {|{"%s":"schema"}|}
      ; "a later version of the schema", f {|{"schema":"%s0"}|}
      ; ( "two schemas, ours first"
        , {|{"schema":"|} ^ schema ^ {|","schema":"desktop-summary/1"}|} )
      ; ( "two schemas, ours last"
        , {|{"schema":"desktop-summary/1","schema":"|} ^ schema ^ {|"}|} )
      ; "whole, with a second schema", {|{"schema":"desktop-summary/1",|} ^ body
      ; "behind a comment", "// notes: keep\n" ^ s
      ; "around a comment", "{ /* notes: keep */" ^ body
      ; "not closed", f {|{"schema":"%s",|}
      ; "the schema and somebody's notes", f {|{"schema":"%s","notes":"keep"}|}
      ]
;;

let test_doubtful () =
  List.iter
    (fun n ->
       List.iter
         (fun (what, s) ->
            let d = copy ours in
            write (d // n) s;
            kept (n ^ ": " ^ what) d)
         (doubtful n))
    names;
  List.iter
    (fun n ->
       let d = copy ~except:[ n ] ours in
       Sys.mkdir (d // n) 0o755;
       write (d // n // "notes.txt") "keep\n";
       kept (n ^ " is a directory") d)
    names
;;

(* ---- Sealed freezes ---- *)

let sealed =
  lazy
    (let out = temp () in
     let m = Ibit_design_fixture.(build default) in
     if Repair_path.(seal (source_run m) ~out) <> 0 then failwith "not sealed";
     out)
;;

let test_sealed () =
  let f = Lazy.force sealed in
  check
    "the freeze holds its record and the source run's three files"
    (List.for_all (fun n -> Sys.file_exists (f // n)) ("pretarget.json" :: names));
  List.iter (fun mode -> kept ~mode "a sealed freeze" (copy f)) all_modes;
  let d = copy f in
  let link = temp () // "link" in
  Unix.symlink d link;
  List.iter
    (fun (what, out) -> kept ~out ("a sealed freeze " ^ what) d)
    [ "through a link", link
    ; "through a link with a slash", link ^ "/"
    ; "through a link and a dot", link // "."
    ; "through its parent", d // ".." // Filename.basename d
    ];
  List.iter
    (fun mode -> kept ~mode ~out:(link // ".") "a sealed freeze by a link" d)
    [ Resume; Restart ];
  (* As --work it is a stranger's directory. *)
  List.iter
    (fun extra ->
       let out = temp () in
       let before = snapshot d in
       let r = run exe (args out @ [ "--work"; d ] @ extra) in
       check
         ("a sealed freeze as --work " ^ String.concat " " extra ^ ": refused, unchanged")
         (r.code = 2 && snapshot d = before && Sys.readdir out = [||]))
    [ []; [ "--resume" ]; [ "--restart" ] ]
;;

(* The record's name is enough, whatever is under it: this command never writes one. The
   three outputs beside it are a real run's. *)
let test_markers () =
  let f = Lazy.force sealed in
  let elsewhere = holding [ "record", read (f // "pretarget.json") ] in
  let marks =
    [ ("a sealed record", fun p -> write p (read (f // "pretarget.json")))
    ; ("a malformed record", fun p -> write p "{\"schema\":")
    ; ("an empty record", fun p -> write p "")
    ; ("a record of another kind", fun p -> write p "notes: keep\n")
    ; ("a linked record", fun p -> Unix.symlink (elsewhere // "record") p)
    ; ("a record that is a broken link", fun p -> Unix.symlink "/nonexistent/record" p)
    ; ("a record that is a directory", fun p -> Sys.mkdir p 0o755)
    ]
  in
  List.iter
    (fun (what, mark) ->
       let d = copy ours in
       mark (d // "pretarget.json");
       kept ~also:[ elsewhere ] (what ^ " beside real outputs") d)
    marks;
  let mark_only = temp () in
  write (mark_only // "pretarget.json") (read (f // "pretarget.json"));
  kept "a record with nothing beside it" mark_only;
  List.iter
    (fun mode ->
       let d = copy ours in
       write (d // "pretarget.json") "{\"schema\":";
       kept ~mode "a malformed record beside real outputs" d)
    [ New_work; Resume; Restart ];
  (* The record lost, the rest of the freeze still there: evidence all the same. *)
  kept "a freeze whose record is missing" (copy ~except:[ "pretarget.json" ] f)
;;

(* ---- Put there while a run is under way ---- *)

(* The real run takes hours. What appears in --out meanwhile is not the run's either. *)
let during name files =
  let out = temp ()
  and work = temp ()
  and d = temp () in
  let flags = [ "--work"; work; "--checkpoint-hours"; "2" ] in
  let pid = start exe (args ~input:busy out @ flags) ~out:(d // "o") ~err:(d // "e") in
  while not (Sys.file_exists (work // "checkpoint")) do
    Unix.sleepf 0.002
  done;
  List.iter (fun (n, s) -> write (out // n) s) files;
  let early = fst (Unix.waitpid [ WNOHANG ] pid) = 0 in
  let code = code_of (snd (Unix.waitpid [] pid)) in
  if not early then failwith "the run ended too soon";
  let same = List.for_all (fun (n, s) -> read_opt (out // n) = Some s) files in
  if code = 3 || not same
  then
    Printf.printf
      "     exit %d, %s\n"
      code
      (if same then "files kept" else "files replaced");
  check
    (name ^ " during a run: kept, and the run doesn't claim to have finished")
    (code <> 3 && same);
  (* Nothing of the run is lost: moved away, --resume finishes it. *)
  List.iter (fun (n, _) -> if Sys.file_exists (out // n) then Sys.remove (out // n)) files;
  let r = run exe (args ~input:busy out @ flags @ [ "--resume" ]) in
  check
    (name ^ " moved away: --resume finishes")
    (r.code = 3 && List.for_all (fun (_, s) -> s <> None) (outputs out))
;;

let test_during () =
  let f = Lazy.force sealed in
  during
    "a freeze sealed"
    (List.map (fun n -> n, read (f // n)) (Array.to_list (Sys.readdir f)));
  during "the reported files put there" reported
;;

(* ---- Recovery that must keep working ---- *)

let test_recovery () =
  let whole = finished ~input:busy () in
  let good out =
    List.for_all (fun n -> read_opt (out // n) = Some (read (whole // n))) names
    && List.length (Array.to_list (Sys.readdir out)) = 3
  in
  let states =
    [ "all three", []
    ; "no report yet", [ "report.json" ]
    ; "only source.json", [ "report.json"; "manifest.txt" ]
    ; "only manifest.txt", [ "report.json"; "source.json" ]
    ; "no manifest", [ "manifest.txt" ]
    ; "none", names
    ]
  in
  List.iter
    (fun (what, except) ->
       List.iter
         (fun mode ->
            let out = copy ~except whole in
            let a =
              match mode with
              | Plain_run -> args ~input:busy out
              | New_work -> args ~input:busy out @ [ "--work"; temp () ]
              | Resume | Restart ->
                let _, flags = interrupted () in
                args ~input:busy out
                @ flags
                @ [ (if mode = Resume then "--resume" else "--restart") ]
            in
            let r = run exe a in
            if r.code <> 3 then Printf.printf "     exit %d %s\n" r.code r.err;
            check
              (Printf.sprintf
                 "own outputs, %s, %s: same bytes again"
                 what
                 (mode_name mode))
              (r.code = 3 && good out))
         (if except = [] || except = [ "report.json" ]
          then all_modes
          else [ Plain_run; Resume ]))
    states;
  (* Its outputs in every form it writes them. *)
  let tar = store Compressed days (fun _ -> []) in
  let out = finished ~input:tar () in
  let r = run exe (args ~input:tar out) in
  check "outputs of a compressed archive are its own" (r.code = 3);
  let r = run exe (args ~input:quiet out @ [ "--leading-legs"; "exclude" ]) in
  check "outputs of other options and another archive are its own" (r.code = 3);
  let out = finished ~input:busy () in
  let r = run exe (args ~input:quiet out) in
  check "and so are those of a run with trades" (r.code = 3);
  write (out // "notes.txt") "keep\n";
  let r = run exe (args out) in
  check
    "an unrelated file beside them neither stops the run nor changes"
    (r.code = 3 && read (out // "notes.txt") = "keep\n")
;;

let () =
  test_reported ();
  test_doubtful ();
  test_sealed ();
  test_markers ();
  test_during ();
  test_recovery ();
  finish ()
;;

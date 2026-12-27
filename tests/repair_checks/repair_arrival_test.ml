(* Files that arrive in normalize's --out while it reads its inputs. An input is a named
   pipe, so the moment is exact: once the command has it open, the files are put there,
   and only then does the input end. They must all survive. Reported on December 24. *)

open Repair_kit
open Repair_path

let exe = Sys.argv.(1)
let t = make ()

let () =
  let m = Fx.build Fx.default in
  if seal (source_run m) ~out:t.freeze <> 0 then failwith "not sealed";
  write t.approval (approval (identity t));
  if fst (plan t) <> 0 then failwith "not planned";
  respond t m ~age_ns:(fun _ _ -> 1_000_000_000)
;;

let command out = "normalize" :: responses ~out t

(* Runs normalize on [out] with the input file [path] turned into a pipe; [arrive] runs
   while the command waits on it, then the pipe gives [text]. *)
let through path ~text ~out arrive =
  let kept = read path
  and d = temp () in
  Sys.remove path;
  Unix.mkfifo path 0o600;
  let pid = start exe (command out) ~out:(d // "o") ~err:(d // "e") in
  (* Returns when the command has opened its end. *)
  let oc = open_out_bin path in
  arrive ();
  let before = snapshot out in
  output_string oc text;
  close_out oc;
  let code = code_of (snd (Unix.waitpid [] pid)) in
  Sys.remove path;
  write path kept;
  code, before, d
;;

let survives name ?(first = ignore) ?(path = t.log) ?text files =
  let out = temp () in
  first out;
  let text = Option.value text ~default:(read path) in
  let code, before, d = through path ~text ~out (fun () -> files out) in
  let after = snapshot out in
  if before <> after || code = 0 || code = 3
  then (
    Printf.printf "     exit %d %s\n" code (String.trim (read (d // "e")));
    List.iter
      (fun (p, s) ->
         match List.assoc_opt p after with
         | None -> Printf.printf "     deleted: %s\n" p
         | Some s' when s' <> s -> Printf.printf "     replaced: %s\n" p
         | Some _ -> ())
      before);
  check
    (name ^ ": every file kept, the run fails")
    (before = after && code <> 0 && code <> 3)
;;

let freeze_files out =
  Array.iter (fun n -> write (out // n) (read (t.freeze // n))) (Sys.readdir t.freeze)
;;

let one n s out = write (out // n) s

let () =
  check "the sealed freeze has seven files" (Array.length (Sys.readdir t.freeze) = 7);
  (* The two reported cases: an empty log, then a good one. *)
  let mine = "{\"schema\":\"desktop-summary/1\"}\n" in
  survives "a sealed freeze arriving, the log empty" ~text:"" freeze_files;
  survives "a sealed freeze arriving, the log whole" freeze_files;
  survives
    "an unrelated report.json arriving, the log empty"
    ~text:""
    (one "report.json" mine);
  survives "an unrelated report.json arriving, the log whole" (one "report.json" mine);
  (* Near them. *)
  survives "an unrelated provenance.txt arriving" (one "provenance.txt" "notes: keep\n");
  survives "both names arriving" (fun out ->
    one "report.json" mine out;
    one "provenance.txt" "notes: keep\n" out);
  survives "a broken log and an unrelated report.json" ~text:"{" (one "report.json" mine);
  survives "a lone pretarget.json arriving" (one "pretarget.json" "{");
  survives "report.json arriving as a link" (fun out ->
    Unix.symlink (t.freeze // "report.json") (out // "report.json"));
  survives "report.json arriving as a directory" (fun out ->
    Sys.mkdir (out // "report.json") 0o700;
    write (out // "report.json" // "notes.txt") "keep\n");
  survives
    "a sealed freeze arriving while the supplement is read"
    ~path:t.supplement
    freeze_files;
  survives
    "an unrelated report.json arriving while a page is read"
    ~path:(t.pages // "p60.json")
    (one "report.json" mine);
  (* Its own earlier outputs, changed or joined by a freeze meanwhile. *)
  let earlier out =
    let r = run exe (command out) in
    if r.code <> 0 then failwith (r.out ^ r.err)
  in
  survives "its own report edited meanwhile" ~first:earlier (fun out ->
    let p = out // "report.json" in
    write p (read p ^ "notes: keep\n"));
  survives "its own provenance edited meanwhile" ~first:earlier (fun out ->
    let p = out // "provenance.txt" in
    write p ("notes: keep\n" ^ read p));
  survives "a freeze record arriving beside its own outputs" ~first:earlier (fun out ->
    one "pretarget.json" (read (t.freeze // "pretarget.json")) out);
  (* What must keep working. *)
  let out = temp () in
  let code, _, _ = through t.log ~text:(read t.log) ~out ignore in
  let fresh = snapshot out in
  check "a slow log with nothing arriving normalizes" (code = 0 && List.length fresh = 3);
  let code, _, _ = through t.log ~text:(read t.log) ~out ignore in
  check
    "and its own earlier outputs are replaced by the same bytes"
    (code = 0 && snapshot out = fresh);
  let code, _, _ =
    through t.log ~text:(read t.log) ~out (fun () -> write (out // "notes.txt") "keep\n")
  in
  check
    "an unrelated name arriving neither stops it nor changes"
    (code = 0 && read_opt (out // "notes.txt") = Some "keep\n");
  finish ()
;;

(* Brief 3 step 5a test 4, sandbox part (C2, W1): streaming mm2 finish publishes
   report.tsv and trace.tsv byte-identical to the in-process machine, with the
   same summary line, only when the run succeeds; a rejecting, protected or
   corrupt run exits nonzero and leaves neither output nor either private spool
   (.report.tsv.spool, .trace.tsv.spool). The constant-RSS run over ~250 MB of
   state is a local measurement, not run here. All inputs are synthetic. *)

open Events_support

let spools = [ ".report.tsv.spool"; ".trace.tsv.spool" ]
let outputs = [ "report.tsv"; "trace.tsv" ]

let with_directory body =
  with_file ".dir" (fun sentinel ->
    let directory = sentinel ^ "-files" in
    Unix.mkdir directory 0o700;
    let rec remove_owned path =
      match (Unix.lstat path).st_kind with
      | Unix.S_DIR ->
        Array.iter
          (fun name -> remove_owned (Filename.concat path name))
          (Sys.readdir path);
        Unix.rmdir path
      | _ -> Unix.unlink path
    in
    Fun.protect ~finally:(fun () -> remove_owned directory) (fun () -> body directory))
;;

let captured executable arguments =
  with_file ".stdout" (fun stdout_path ->
    with_file ".stderr" (fun stderr_path ->
      let stdout = Unix.openfile stdout_path [ Unix.O_WRONLY; Unix.O_TRUNC ] 0o600 in
      let stderr = Unix.openfile stderr_path [ Unix.O_WRONLY; Unix.O_TRUNC ] 0o600 in
      let pid =
        Unix.create_process
          executable
          (Array.of_list (executable :: arguments))
          Unix.stdin
          stdout
          stderr
      in
      Unix.close stdout;
      Unix.close stderr;
      let _, status = Unix.waitpid [] pid in
      status, read stdout_path, read stderr_path))
;;

let exits name expected (status, out, err) =
  check (name ^ ": unexpected exit\n" ^ out ^ err) (status = Unix.WEXITED expected);
  out
;;

let fails name (status, out, err) =
  check (name ^ ": must exit nonzero\n" ^ out ^ err) (status <> Unix.WEXITED 0);
  out
;;

let nothing_left name dir =
  List.iter
    (fun file ->
       check (name ^ ": left " ^ file) (not (Sys.file_exists (Filename.concat dir file))))
    (outputs @ spools)
;;

let no_spools name dir =
  Array.iter
    (fun entry ->
       check
         (name ^ ": leftover spool " ^ entry)
         (not (Filename.check_suffix entry ".spool")))
    (Sys.readdir dir)
;;

(* The pre-streaming CLI printed M.finish's summary and wrote the concatenated
   rows of every feed and finish; the same calls in-process are the oracle. *)
let expected_run ?(market = header ()) groups =
  let state, rows = feed_chunks (get (M.start program market)) (List.map chunk groups) in
  let last, summary = M.finish state in
  append rows last, summary
;;

let feed_text exe dir text =
  let chunk_path = Filename.concat dir "chunk.json" in
  write chunk_path text;
  let out =
    exits "feed" 0 (captured exe [ "feed"; Filename.concat dir "state"; chunk_path ])
  in
  check "feed prints status only" (out = "{\"ok\":true}\n");
  Sys.remove chunk_path
;;

let prepare ?(market = header ()) exe dir groups =
  let path = Filename.concat dir in
  write (path "program") program;
  write (path "header") market;
  ignore
    (exits
       "start"
       0
       (captured exe [ "start"; path "program"; path "header"; path "state" ])
     : string);
  List.iter (fun group -> feed_text exe dir (chunk_json (chunk group))) groups
;;

let finish exe dir = captured exe [ "finish"; Filename.concat dir "state"; dir ]

let streaming exe =
  let events =
    List.init 1200 (fun i ->
      let time = at (i * 100) in
      [ trade time i; quote ~bid:(string_of_int (90 + (i mod 10))) time ])
    |> List.concat
  in
  let rec groups_of size = function
    | [] -> []
    | events ->
      let group = List.filteri (fun i _ -> i < size) events in
      group :: groups_of size (List.filteri (fun i _ -> i >= size) events)
  in
  (* One chunk far larger than a channel buffer, an empty chunk, then 267 small
     chunks that split same-timestamp trades from their quotes. *)
  let big = List.filteri (fun i _ -> i < 1600) events in
  let rest = List.filteri (fun i _ -> i >= 1600) events in
  let groups = big :: [] :: groups_of 3 rest in
  check "many chunks" (List.length groups > 250);
  let rows, summary = expected_run groups in
  success (json summary);
  check "oracle run has trace rows" (rows.trace <> "");
  with_directory (fun dir ->
    prepare exe dir groups;
    check
      "state holds a section larger than a channel buffer"
      (String.length (chunk_json (chunk big)) > 65_536);
    (* A second finish proves the spools were consumed and the outputs replaced. *)
    for round = 1 to 2 do
      let name = Printf.sprintf "streaming finish %d" round in
      let status, out, err = finish exe dir in
      check (name ^ ": exit 0\n" ^ err) (status = Unix.WEXITED 0);
      check (name ^ ": quiet stderr") (err = "");
      check (name ^ ": summary bytes") (out = summary ^ "\n");
      check
        (name ^ ": report bytes")
        (read (Filename.concat dir "report.tsv") = rows.report);
      check (name ^ ": trace bytes") (read (Filename.concat dir "trace.tsv") = rows.trace);
      List.iter
        (fun file ->
           check
             (name ^ ": private " ^ file)
             ((Unix.stat (Filename.concat dir file)).st_perm land 0o077 = 0))
        outputs;
      no_spools name dir
    done)
;;

let rejecting exe =
  let groups =
    [ [ quote base ]; [ quote (at 2); trade (at 1) 1 ]; [ quote ~coin:1 (at 100_000) ] ]
  in
  let _, summary = expected_run groups in
  check "oracle rejects" (field "ok" (json summary) <> `Bool true);
  check "oracle names the rejection" (field "error" (json summary) <> `Null);
  with_directory (fun dir ->
    prepare exe dir groups;
    let out = exits "rejecting finish" 1 (finish exe dir) in
    check "rejecting summary bytes" (out = summary ^ "\n");
    nothing_left "rejecting finish" dir)
;;

let corrupt exe =
  let groups =
    [ [ quote base; trade (at 1) 1 ]; [ quote (at 1000) ]; [ trade (at 2000) 2 ] ]
  in
  let state dir = Filename.concat dir "state" in
  let rewrite edit dir = write (state dir) (edit (read (state dir))) in
  let drop n text = String.sub text 0 (String.length text - n) in
  List.iter
    (fun (name, damage) ->
       with_directory (fun dir ->
         prepare exe dir groups;
         damage exe dir;
         let out = fails name (finish exe dir) in
         check (name ^ ": no summary for a corrupt state") (out = "");
         nothing_left name dir))
    [ ("truncated chunk", fun _ -> rewrite (drop 10))
    ; ("unterminated chunk", fun _ -> rewrite (fun text -> drop 1 text ^ "x"))
    ; ("missing final newline", fun _ -> rewrite (drop 1))
    ; ("corrupt section length", fun _ -> rewrite (fun text -> text ^ "1x\n{}\n"))
    ; ("length past end", fun _ -> rewrite (fun text -> text ^ "999\n{}\n"))
    ; ( "invalid records hex"
      , fun exe dir -> feed_text exe dir {|{"records":"zz","integers":[],"doubles":[]}|}
      )
    ; ( "odd records hex"
      , fun exe dir -> feed_text exe dir {|{"records":"abc","integers":[],"doubles":[]}|}
      )
    ];
  with_directory (fun dir ->
    prepare exe dir groups;
    let foreign = Filename.concat dir ".report.tsv.spool" in
    write foreign "not this run's spool";
    ignore (fails "existing spool" (finish exe dir) : string);
    check
      "a spool this run did not create is untouched"
      (read foreign = "not this run's spool");
    List.iter
      (fun file ->
         check
           ("existing spool: left " ^ file)
           (not (Sys.file_exists (Filename.concat dir file))))
      (".trace.tsv.spool" :: outputs);
    Sys.remove foreign;
    ignore (exits "finish after removing the stale spool" 0 (finish exe dir) : string);
    no_spools "finish after removing the stale spool" dir);
  with_directory (fun dir ->
    ignore (fails "missing state" (finish exe dir) : string);
    nothing_left "missing state" dir)
;;

let protected exe =
  List.iter
    (fun (name, market, groups) ->
       let _, summary = expected_run ~market groups in
       check
         (name ^ ": oracle R_PROTECTED")
         (text_field "error" (json summary) = "R_PROTECTED");
       with_directory (fun dir ->
         prepare ~market exe dir groups;
         let out = exits name 1 (finish exe dir) in
         check (name ^ ": summary bytes") (out = summary ^ "\n");
         nothing_left name dir))
    [ "protected one chunk", header (), [ [ quote base; quote protected_start ] ]
    ; "protected later chunk", header (), [ [ quote base ]; [ quote protected_start ] ]
    ; ( "protected before horizon"
      , header ~first:protected_end ~last:(Int64.add protected_end 1000L) ()
      , [ [ quote (Int64.sub protected_end 1L) ]; [ quote base ] ] )
    ];
  with_directory (fun dir ->
    let path = Filename.concat dir in
    let first = protected_start in
    write (path "program") program;
    write (path "header") (header ~first ~last:(Int64.add first 120_000L) ());
    let out =
      exits
        "protected horizon start"
        1
        (captured exe [ "start"; path "program"; path "header"; path "state" ])
    in
    check "protected horizon refused" (text_field "error" (json out) = "R_PROTECTED");
    ignore (fails "finish after refused start" (finish exe dir) : string);
    nothing_left "finish after refused start" dir)
;;

let () =
  check "usage: finish_stream_test MM2" (Array.length Sys.argv = 2);
  let exe = Sys.argv.(1) in
  streaming exe;
  rejecting exe;
  corrupt exe;
  protected exe;
  print_endline "step5a streaming finish: test 4 (sandbox) passed"
;;

(* ingest/tests/test_live.py and the live.py examples of test_recorder_spec.py, against the OCaml Live. *)

open Support
module L = Ingest.Live

let n i : Yojson.Safe.t = `Assoc [ "n", `Int i ]

(* Child modes: this program run again by the tests below, before any test runs. *)
let pad : Yojson.Safe.t = `Assoc [ "pad", `String (String.make 5000 'y') ]

let () =
  match Sys.argv with
  | [| _; "append-pad"; dir |] ->
    exit
      (try
         L.append dir "x" 0 pad;
         0
       with
       | Unix.Unix_error _ -> 3)
  | [| _; "hold"; dir |] ->
    let r = L.recording dir in
    print_endline "LOCKED";
    exit (if L.wait r 30. then 0 else 5)
  | [| _; "take"; dir |] ->
    ignore (L.recording dir : L.recording);
    exit 0
  | _ -> ()
;;

let jsonl dir =
  Sys.readdir dir
  |> Array.to_list
  |> List.filter (fun f -> Filename.check_suffix f ".jsonl")
;;

let () =
  let dir = tmp_dir () in
  List.iteri
    (fun i t ->
       let before =
         List.map (fun f -> f, read_file (Filename.concat dir f)) (jsonl dir)
       in
       L.append dir "poll" t (n i);
       expect
         (Printf.sprintf "append at %d keeps every earlier byte" t)
         (List.for_all
            (fun (f, data) ->
               String.starts_with ~prefix:data (read_file (Filename.concat dir f)))
            before))
    [ -1; 0; 86_399_999; 172_800_000 ];
  expect
    "UTC days: 1969-12-31, 1970-01-01 twice, 1970-01-03"
    (List.sort compare (jsonl dir)
     = [ "poll-19691231.jsonl"; "poll-19700101.jsonl"; "poll-19700103.jsonl" ]);
  expect
    "one line each, two on Jan 1"
    (List.sort
       compare
       (List.map
          (fun f ->
             List.length (String.split_on_char '\n' (read_file (Filename.concat dir f)))
             - 1)
          (jsonl dir))
     = [ 1; 1; 2 ]);
  expect "read gives the rows in order" (L.read dir "poll" = List.init 4 n);
  expect "an absent prefix reads nothing" (L.read dir "absent" = [])
;;

let () =
  List.iter
    (fun tail ->
       let dir = tmp_dir () in
       L.append dir "poll" 0 (n 1);
       let path = Filename.concat dir "poll-19700101.jsonl" in
       let prefix = read_file path ^ tail in
       write_file path prefix;
       L.append dir "poll" 0 (n 2);
       expect
         (Printf.sprintf "torn %S: old bytes survive" tail)
         (String.starts_with ~prefix (read_file path));
       let rows, err = capture_stderr (fun () -> L.read dir "poll") in
       expect (Printf.sprintf "torn %S: both rows read" tail) (rows = [ n 1; n 2 ]);
       expect
         (Printf.sprintf "torn %S: the file is named" tail)
         (contains err "poll-19700101.jsonl"))
    [ "{\"cut\":"; "{\"cut\":\n" ]
;;

(* test_recorder_spec.py's strict xfail: live.py raises on a cut UTF-8 sequence. The port skips it. *)
let () =
  let dir = tmp_dir () in
  write_file
    (Filename.concat dir "poll-synthetic.jsonl")
    "{\"n\":1}\n{\"text\":\"\xc3\n{\"n\":2}\n";
  let rows, err = capture_stderr (fun () -> L.read dir "poll") in
  expect "a torn UTF-8 record is skipped" (rows = [ n 1; n 2 ]);
  expect "and named" (contains err "poll-synthetic.jsonl")
;;

let () =
  let dir = tmp_dir () in
  write_file (Filename.concat dir "x-19700101.jsonl") "{\"n\":1}";
  L.append dir "x" 0 (n 2);
  expect "a record that lost only its newline is kept" (L.read dir "x" = [ n 1; n 2 ]);
  let dir = tmp_dir () in
  write_file (Filename.concat dir "x-19700101.jsonl") "{";
  L.append dir "x" 0 (n 1);
  expect
    "a torn record of one byte is separated"
    (fst (capture_stderr (fun () -> L.read dir "x")) = [ n 1 ])
;;

(* A write cut short by a file size limit, as on a full disk: the next append starts its own line. The child
   is this program again, under [ulimit -f] with SIGXFSZ ignored. *)
let () =
  let dir = tmp_dir () in
  L.append dir "x" 0 (n 1);
  let code =
    Sys.command
      (Printf.sprintf
         "trap '' XFSZ; ulimit -f 1; exec %s append-pad %s"
         (Filename.quote Sys.executable_name)
         (Filename.quote dir))
  in
  expect "the limited write fails" (code = 3);
  let path = Filename.concat dir "x-19700101.jsonl" in
  expect "the record is torn" (not (String.ends_with ~suffix:"\n" (read_file path)));
  let rows, _ = capture_stderr (fun () -> L.read dir "x") in
  expect "a torn tail does not stop a read" (rows = [ n 1 ]);
  L.append dir "x" 0 (n 2);
  let rows, err = capture_stderr (fun () -> L.read dir "x") in
  expect "an append after a torn record starts on its own line" (rows = [ n 1; n 2 ]);
  expect "the torn line is named" (contains err "x-19700101.jsonl:2")
;;

(* One writer per directory, and SIGTERM wakes the owner's wait without killing it. The directory is nested
   and absent, as data/datalayer is on a fresh volume: the recorder creates it, parents included. *)
let () =
  let dir = Filename.concat (tmp_dir ()) "data/datalayer" in
  let out_r, out_w = Unix.pipe ~cloexec:true () in
  let pid =
    Unix.create_process
      Sys.executable_name
      [| Sys.executable_name; "hold"; dir |]
      Unix.stdin
      out_w
      Unix.stderr
  in
  Unix.close out_w;
  let ic = Unix.in_channel_of_descr out_r in
  expect "the first writer takes the lock" (input_line ic = "LOCKED");
  expect "the nested directory is created" (Sys.is_directory dir);
  let _, err =
    capture_stderr (fun () ->
      let other =
        Unix.create_process
          Sys.executable_name
          [| Sys.executable_name; "take"; dir |]
          Unix.stdin
          Unix.stdout
          Unix.stderr
      in
      expect "a second writer exits" (snd (Unix.waitpid [] other) <> Unix.WEXITED 0))
  in
  expect "and says why" (contains err "has a running writer");
  Unix.kill pid Sys.sigterm;
  expect
    "SIGTERM wakes the owner, which exits cleanly"
    (snd (Unix.waitpid [] pid) = Unix.WEXITED 0);
  close_in ic
;;

(* fold streams what read lists. *)
let () =
  let dir = tmp_dir () in
  List.iter (fun i -> L.append dir "s" (i * 86_400_000) (n i)) [ 0; 1; 2 ];
  expect
    "fold visits every record in file order"
    (List.rev (L.fold dir "s" ~init:[] ~f:(fun acc v -> v :: acc)) = List.init 3 n)
;;

let () = finish ()

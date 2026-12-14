(* Exercise the real copy, link and compression path with a tiny synthetic
   refmm. No archived programs, reference outputs or SSH involved. *)
open Local_support

let write file text =
  mkdir_p (Filename.dirname file);
  Out_channel.with_open_bin file (fun oc -> output_string oc text)
;;

let sums dir manifest files =
  in_dir dir (fun () ->
    write manifest (capture "sha256sum" files);
    String.sub (capture "sha256sum" [ manifest ]) 0 64)
;;

let expect_error exe args message =
  let argv = Array.of_list (exe :: args) in
  let log = Filename.temp_file "expected-error" ".log" in
  let fd = Unix.openfile log [ Unix.O_WRONLY ] 0o600 in
  let pid = Unix.create_process exe argv Unix.stdin Unix.stdout fd in
  Unix.close fd;
  let status = snd (Unix.waitpid [] pid) in
  let errors = In_channel.with_open_bin log In_channel.input_lines in
  Sys.remove log;
  if
    status <> Unix.WEXITED 2
    || not (List.mem (Printf.sprintf "Fatal error: exception Failure(%S)" message) errors)
  then failwith ("missing rejection: " ^ message ^ "\n" ^ String.concat "\n" errors)
;;

let () =
  if Sys.getenv_opt "NIX_BUILD_TOP" <> Some (Sys.getcwd ())
  then failwith "run via the mm2-local-tools sandbox";
  write "valid" ("123456789" ^ String.make 500000 'x');
  let frame = capture "zstd" [ "-q"; "-c"; "--check"; "valid" ] in
  write "verdict.zst" frame;
  if zstd_prefix "verdict.zst" 9 <> "123456789" then failwith "incorrect verdict prefix";
  write "truncated.zst" (String.sub frame 0 (String.length frame - 1));
  (match zstd_prefix "truncated.zst" 9 with
   | exception Failure _ -> ()
   | _ -> failwith "accepted truncated reference");
  let test name = path (kernel ()) ("ocaml/_build/default/test/" ^ name ^ ".exe") in
  let reference = test "x4_reference_local" in
  let source = "mock source"
  and old = "old"
  and fresh = "new copy" in
  write
    (path source "lakefile.toml")
    "name = \"fixture\"\n[[lean_exe]]\nname = \"refmm\"\nroot = \"Main\"\n";
  write
    (path source "Main.lean")
    {|def main (args : List String) : IO Unit := do
  let ["run", _, market, dir] := args | throw (IO.userError "bad arguments")
  IO.FS.writeFile (dir ++ "/0.json") (← IO.FS.readFile market)
  IO.FS.writeFile (dir ++ "/0.bin") "stream"
|};
  let pin = sums source "SOURCE_SHA256SUMS" [ "Main.lean"; "lakefile.toml" ] in
  let markets = [ "N1"; "N2"; "N3" ] in
  let exports =
    List.map
      (fun name ->
         let file = "out/" ^ name ^ "/mk-data.json" in
         write (path old file) (Printf.sprintf "%S" name);
         file)
      markets
  in
  write (path old "raw-sha256.json") "{}";
  let old_hash = sums old "SHA256SUMS" ("raw-sha256.json" :: exports) in
  let corpus = "c64-corpus.jsonl" in
  write corpus {|{"name":"case","markets":["N1","N2","N3"],"program":"{}"}|};
  let corpus_hash = String.sub (capture "sha256sum" [ corpus ]) 0 64 in
  write "c64-manifest.json" (Printf.sprintf {|{"corpus_sha256":"%s"}|} corpus_hash);
  let args hash = [ source; hash; old; fresh; "." ] in
  expect_error reference (args old_hash) "externally pinned frozen source";
  run reference (args pin);
  expect_error reference (args pin) "new reference directory must be fresh";
  verify source "SOURCE_SHA256SUMS";
  verify old "SHA256SUMS";
  verify fresh "SHA256SUMS";
  List.iter
    (fun market ->
       let unpack ext =
         capture "zstd" [ "-dc"; path fresh ("out/" ^ market ^ "/case." ^ ext ^ ".zst") ]
       in
       if unpack "json" <> Printf.sprintf "%S" market || unpack "bin" <> "stream"
       then failwith "wrong archived output")
    markets;
  expect_error
    (test "x4_local")
    [ "--hosts"; "same"; "same"; "/invalid"; pin; "results" ]
    "distinct hosts required";
  B4_local_synthetic.test ();
  print_endline "synthetic reference build and recovery passed"
;;

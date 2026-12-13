(* Desktop-only checks; see wiki/research/confirmation-wall/index.md. *)
open Local_support

let speed fd =
  let root = path (kernel ()) "ocaml" in
  let tests = [ "test/scale_test.exe"; "test/strings_scale_test.exe" ] in
  let dune = run ~stdout:fd ~stderr:fd "dune" in
  dune ([ "build"; "--root"; root ] @ tests);
  List.iter (fun test -> dune [ "exec"; "--root"; root; test ]) tests
;;

let readings root archive out reference old audit =
  let repo = Unix.realpath root in
  let archive = Unix.realpath archive in
  let reference = Unix.realpath reference in
  let old = Unix.realpath old in
  let audit = Unix.realpath audit in
  Unix.mkdir out 0o700;
  let out = Unix.realpath out in
  Unix.chdir repo;
  let project = path (kernel ()) "ocaml" in
  let log name = output (path out (name ^ ".log")) in
  let logged name exe args = log name (fun fd -> run ~stdout:fd ~stderr:fd exe args) in
  let test name exe args =
    logged name "dune" ([ "exec"; "--root"; project; "test/" ^ exe ^ ".exe"; "--" ] @ args)
  in
  logged
    "suite"
    "dune"
    [ "build"; "--force"; "--root"; project; "@test/step3-fast-readings" ];
  test "archive" "archive_local" [ archive; repo ];
  test "b4" "b4_local" [ reference; old; audit ];
  test "day" "scale_local" [ "--day"; archive; repo; path out "day.json" ];
  log "speed" speed;
  logged "axioms" "proof-check" [ path (kernel ()) "lean" ];
  let lines = In_channel.with_open_text (path out "axioms.log") In_channel.input_lines in
  List.iter
    (fun law ->
       let prefix = "Engine.Laws." ^ law ^ ":" in
       match List.find_opt (String.starts_with ~prefix) lines with
       | Some line -> print_endline line
       | None -> failwith ("missing " ^ prefix))
    [ "X2"; "C1"; "C2"; "X3_readBits"; "X3_onGrid"; "X1"; "R1"; "S1"; "X4"; "X5" ];
  Out_channel.with_open_text (path out "passed") (fun oc ->
    output_string
      oc
      "step 3 test 7: step 5 orders and MPFR B4 included; X3/X2/C1/C2/X1/R1/S1/X4/X5 \
       listed under the admitted axioms\n")
;;

let () =
  match Array.to_list Sys.argv with
  | [ _; "speed" ] -> speed Unix.stdout
  | [ _; "speed"; repo ] -> in_dir repo (fun () -> speed Unix.stdout)
  | [ _; "readings"; repo; archive; out; reference; old ] ->
    readings repo archive out reference old (path repo "audit/stage6")
  | [ _; "readings"; repo; archive; out; reference; old; audit ] ->
    readings repo archive out reference old audit
  | _ ->
    failwith
      "usage: local_gate.exe speed [REPO] | readings REPO ARCHIVE NEW_OUT MPFR OLD \
       [AUDIT]"
;;

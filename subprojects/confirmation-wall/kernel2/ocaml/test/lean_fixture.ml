(* Run Lean fixtures from the same Lake build Dune links. Shared fixtures
   need the MPFR externs; the exact grid fixture does not. *)

let absolute file =
  if Filename.is_relative file then Filename.concat (Sys.getcwd ()) file else file
;;

let run program arguments =
  let pid =
    Unix.create_process
      program
      (Array.of_list (program :: arguments))
      Unix.stdin
      Unix.stdout
      Unix.stderr
  in
  match snd (Unix.waitpid [] pid) with
  | Unix.WEXITED 0 -> ()
  | Unix.WEXITED code -> exit code
  | Unix.WSIGNALED _ | Unix.WSTOPPED _ -> exit 1
;;

let () =
  let mode, fixture =
    match Sys.argv with
    | [| _; ("exact" | "shared") as mode; fixture |] -> mode, absolute fixture
    | _ ->
      prerr_endline "usage: lean_fixture.exe (exact|shared) FIXTURE";
      exit 2
  in
  let library =
    match Sys.getenv_opt "MM2_ENGINE_LIB" with
    | Some library when library <> "" -> absolute library
    | Some _ | None ->
      prerr_endline "MM2_ENGINE_LIB: same engine archive required";
      exit 2
  in
  let up = Filename.dirname in
  Unix.chdir (up (up (up (up library))));
  match mode, Sys.getenv_opt "MM2_ENGINE_SHARED" with
  | "exact", Some _ -> run "lean" [ fixture ]
  | "exact", _ -> run "lake" [ "env"; "lean"; fixture ]
  | _, Some shared -> run "lean" [ "--load-dynlib=" ^ shared; fixture ]
  | _, None ->
    run "lake" [ "build"; "Engine:shared" ];
    run
      "lake"
      [ "env"; "lean"; "--load-dynlib=.lake/build/lib/libengine_Engine.so"; fixture ]
;;

let write file flags =
  Out_channel.with_open_text file (fun out ->
    Printf.fprintf out "(%s)\n" (String.concat " " (List.map (Printf.sprintf "%S") flags)))
;;

let () =
  let input = Unix.open_process_args_in "lean" [| "lean"; "--print-prefix" |] in
  let prefix = String.trim (In_channel.input_all input) in
  if Unix.close_process_in input <> Unix.WEXITED 0 || prefix = ""
  then failwith "lean --print-prefix";
  let engine = Sys.getenv "MM2_ENGINE_LIB" in
  write "c-flags.sexp" [ "-I"; prefix ^ "/include"; "-O2"; "-fPIC" ];
  (* Only group the mutually dependent Lean archives. Resume dynamic linkage
     after the pinned C++ runtime so libc is not pulled in statically. *)
  write
    "libs.sexp"
    (List.concat_map
       (fun flag -> [ "-cclib"; flag ])
       [ engine
       ; "-L" ^ prefix ^ "/lib/lean"
       ; "-L" ^ prefix ^ "/lib"
       ; "-Wl,--start-group"
       ; "-lInit"
       ; "-lleanrt"
       ; "-Wl,--end-group"
       ; "-lmpfr"
       ; "-lgmp"
       ; "-luv"
       ; "-Wl,-Bstatic"
       ; "-lc++"
       ; "-lc++abi"
       ; "-lunwind"
       ; "-Wl,-Bdynamic"
       ; "-lpthread"
       ; "-ldl"
       ; "-lm"
       ])
;;

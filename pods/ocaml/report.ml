let () =
  try
    let report = Selection.summarize "audit/control-1" in
    print_endline (Yojson.Safe.pretty_to_string report)
  with
  | Selection.Invalid message | Yojson.Json_error message | Sys_error message ->
    prerr_endline message;
    exit 1
;;

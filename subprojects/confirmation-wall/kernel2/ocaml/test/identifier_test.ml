(* Brief 3 step 5a test 5: strict [a-z][a-z0-9_]{0,31} identifier restriction
   across params, let, slots, probes and sources via `mm2 check`. *)

open Events_support

let program_for section name =
  let quoted = Yojson.Basic.to_string (`String name) in
  let base_sources =
    if section = "sources"
    then Printf.sprintf {|[{"name":%s,"unit":"1"}]|} quoted
    else "[]"
  in
  let base_params =
    if section = "params"
    then Printf.sprintf {|[{"name":%s,"value":1,"unit":"1"}]|} quoted
    else "[]"
  in
  let base_let =
    if section = "let"
    then Printf.sprintf {|[{"name":%s,"is":{"const":1,"unit":"1"}}]|} quoted
    else "[]"
  in
  let base_slots =
    if section = "slots"
    then
      Printf.sprintf
        {|[{"name":%s,"side":"buy","when":{"op":"gt","args":[{"exact":"1","unit":"1"},{"exact":"0","unit":"1"}]},"price":{"exact":"100","unit":"usd/coin"},"size":{"exact":"1","unit":"coin"},"tif":"gtc","reduce_only":false}]|}
        quoted
    else "[]"
  in
  let base_probes =
    if section = "probes"
    then Printf.sprintf {|[{"name":%s,"is":{"const":1,"unit":"1"}}]|} quoted
    else "[]"
  in
  Printf.sprintf
    {|{"version":2,"tick":1,"decide_every":1,"leverage":1,"sources":%s,"params":%s,"let":%s,"slots":%s,"probes":%s}|}
    base_sources
    base_params
    base_let
    base_slots
    base_probes
;;

let check_verdict exe path program =
  write path program;
  let status, output = command exe [ "check"; path ] in
  let line =
    match String.split_on_char '\n' output with
    | [ line; "" ] -> line
    | _ -> failwith ("expected one verdict line, got: " ^ output)
  in
  status, json line
;;

let () =
  check "usage: identifier_test MM2" (Array.length Sys.argv = 2);
  let exe = Sys.argv.(1) in
  let sections = [ "params"; "let"; "slots"; "probes"; "sources" ] in
  let invalid_names = [ "a 1"; "a/1"; "a(1)"; "A"; "1a"; ""; String.make 33 'a' ] in
  let valid_names = [ "a"; "step_1"; String.make 32 'a' ] in
  with_file ".prog" (fun path ->
    List.iter
      (fun section ->
         List.iter
           (fun name ->
              let label = Printf.sprintf "%s invalid %S" section name in
              let status, verdict = check_verdict exe path (program_for section name) in
              check (label ^ ": exit 1") (status = Unix.WEXITED 1);
              check (label ^ ": E_PARSE") (text_field "error" verdict = "E_PARSE"))
           invalid_names;
         List.iter
           (fun name ->
              let label = Printf.sprintf "%s valid %S" section name in
              let status, verdict = check_verdict exe path (program_for section name) in
              check (label ^ ": exit 0") (status = Unix.WEXITED 0);
              check (label ^ ": ok=true") (verdict = `Assoc [ "ok", `Bool true ]))
           valid_names)
      sections);
  print_endline "step5a identifier restriction: test 5 passed"
;;

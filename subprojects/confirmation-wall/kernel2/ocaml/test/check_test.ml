let () =
  let run args expected =
    let status, output = Events_support.command Sys.argv.(1) args in
    if status <> Unix.WEXITED expected
    then failwith ("unexpected exit: " ^ String.concat " " args);
    output
  in
  let verdict file expected =
    let text = run [ "check"; "fixtures/" ^ file ] expected in
    match String.split_on_char '\n' text with
    | [ line; "" ] -> Yojson.Safe.from_string line
    | _ -> failwith ("expected one verdict line: " ^ file)
  in
  assert (verdict "ok.prog" 0 = `Assoc [ "ok", `Bool true ]);
  assert (Yojson.Safe.Util.member "error" (verdict "bad.prog" 1) = `String "E_PARSE");
  assert (run [ "check"; "fixtures/does-not-exist.prog" ] 2 = "");
  assert (run [] 2 = "");
  print_endline "check: ok"
;;

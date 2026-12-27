(* Mirrors test_stopped_trial_excludes_unpaired_search_and_preserves_a_miss
   without IO: a counting source shows the unpaired searcher row is never pulled. *)

let manifest = {|{"markets":["first","unused"]}|}

let results =
  {|{"id":"first","ended":"killed","searcher_earns":false,"agent_earns":false}|}
;;

let trial id =
  let step evaluation pick earns =
    `Assoc [ "evaluation", `Int evaluation; "pick", `String pick; "earns", `Bool earns ]
  in
  Yojson.Safe.to_string
    (`Assoc
        [ "id", `String id
        ; "earns", `Bool false
        ; "pick", `String "b"
        ; "evaluations", `Int 100
        ; "earlier", `List [ step 1 "a" true; step 3 "b" false ]
        ])
;;

let source rows =
  let pending = ref rows
  and pulled = ref 0 in
  let next () =
    match !pending with
    | [] -> None
    | row :: rest ->
      pending := rest;
      incr pulled;
      Some row
  in
  next, pulled
;;

let rejects ~prefix ~results rows =
  let next_search, _ = source rows in
  match Selection.summarize_lines ~manifest ~results ~next_search with
  | _ -> failwith ("accepted input expected to fail with: " ^ prefix)
  | exception Selection.Invalid msg -> assert (String.starts_with ~prefix msg)
;;

let () =
  let next_search, pulled = source [ trial "first"; {|{"id":"unused","earns":true}|} ] in
  let report = Selection.summarize_lines ~manifest ~results ~next_search in
  let get key = Yojson.Safe.Util.member key report in
  assert (get "completed" = `Int 0 && get "judged" = `Int 1);
  assert (get "median_evaluations" = `Null);
  assert (get "g100_displaced" = `List [ `String "first" ]);
  assert (get "g100_final_earned" = `Int 0);
  assert (get "g100_best_fixed_budgets" = `List [ `Int 1; `Int 2 ]);
  assert (!pulled = 1);
  rejects ~prefix:"unpaired" ~results [ trial "wrong" ];
  rejects ~prefix:"unpaired" ~results [];
  rejects ~prefix:"judged rows" ~results:"" [ trial "first" ];
  print_endline "selection_test: ok"
;;

(* mm13ffamily: point-in-time 13F manager families from a local fact TSV (thirteenf_family.mli). No network.

   mm13ffamily --facts F.tsv --ciks C.txt --known-at T [--valid-at V] --out O.jsonl

   C.txt holds one CIK per line, the filer universe. T and V are YYYY-MM-DDTHH:MM:SSZ. Writes one JSON line per
   CIK, {"cik": ..., "family": ...}, sorted by CIK, and prints counts by status. Exit 0 on success, 2 when the input
   is refused (an unreadable fact, a protected-window time) or an argument is wrong. The output goes to
   [<path>.partial] and is renamed only on success. *)

module F = Thirteenf_family

let usage =
  "mm13ffamily --facts F.tsv --ciks C.txt --known-at T [--valid-at V] --out O.jsonl"
;;

let () =
  let facts = ref ""
  and ciks = ref ""
  and known = ref ""
  and valid = ref ""
  and out = ref "" in
  Arg.parse
    [ "--facts", Arg.Set_string facts, "fact TSV (Thirteenf_family.fact_columns)"
    ; "--ciks", Arg.Set_string ciks, "filer CIKs, one per line"
    ; "--known-at", Arg.Set_string known, "decision time, YYYY-MM-DDTHH:MM:SSZ"
    ; "--valid-at", Arg.Set_string valid, "valid instant (default: the decision time)"
    ; "--out", Arg.Set_string out, "families JSONL"
    ]
    (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
    usage;
  let fail m =
    prerr_endline ("mm13ffamily: " ^ m);
    exit 2
  in
  if List.exists (( = ) "") [ !facts; !ciks; !known; !out ] then fail usage;
  let time s =
    match F.parse_utc s with
    | Some t -> t
    | None -> fail ("not YYYY-MM-DDTHH:MM:SSZ: " ^ s)
  in
  let known_at = time !known in
  let valid_at = if !valid = "" then known_at else time !valid in
  let partial = !out ^ ".partial" in
  try
    let g =
      In_channel.with_open_text !facts (fun ic ->
        F.build (F.load_facts (Thirteenf.source_of_channel ic)))
    in
    let universe =
      In_channel.with_open_text !ciks In_channel.input_lines
      |> List.map String.trim
      |> List.filter (( <> ) "")
      |> List.map (fun c ->
        if
          String.length c <= 10
          && c <> ""
          && String.for_all (fun ch -> ch >= '0' && ch <= '9') c
        then Printf.sprintf "%010d" (int_of_string c)
        else raise (F.Invalid_fact ("CIK list: not a CIK: " ^ c)))
      |> List.sort_uniq compare
    in
    let counts = Hashtbl.create 3 in
    Out_channel.with_open_text partial (fun oc ->
      List.iter
        (fun (c, fam) ->
           let status =
             match fam with
             | F.Assigned _ -> "assigned"
             | F.Ambiguous _ -> "ambiguous"
             | F.Invalid _ -> "invalid"
           in
           Hashtbl.replace
             counts
             status
             (1 + Option.value (Hashtbl.find_opt counts status) ~default:0);
           Out_channel.output_string
             oc
             (Yojson.Safe.to_string
                (`Assoc [ "cik", `String c; "family", F.family_to_json fam ]));
           Out_channel.output_char oc '\n')
        (F.families_at g ~known_at ~valid_at universe));
    Sys.rename partial !out;
    print_endline
      (Yojson.Safe.to_string
         (`Assoc
             (List.map
                (fun s -> s, `Int (Option.value (Hashtbl.find_opt counts s) ~default:0))
                [ "assigned"; "ambiguous"; "invalid" ])))
  with
  | (Thirteenf.Fatal _ | F.Invalid_fact _ | Sys_error _) as e ->
    (try Sys.remove partial with
     | Sys_error _ -> ());
    fail
      (match e with
       | Thirteenf.Fatal m -> "refused: " ^ m
       | F.Invalid_fact m -> "invalid fact: " ^ m
       | e -> Printexc.to_string e)
;;

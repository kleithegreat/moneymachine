(* mm13freconcile: the 2025 development reconciliation on mm13fextract's output (thirteenf_develop.mli). No network.

   mm13freconcile --data DIR --period P --prior P0 --walk NAME[,NAME...] --issuers cusip|cusip6|FILE.tsv
                  [--convention NAME=FILE.json] [--family-policy K=V,K=V,K=V,K=V] [--no-isolate]
                  --out R.json --summary R.md

   A convention file is an object with one code per dimension, as the "convention" of a step. Exit 0 when written,
   2 when refused. *)

module D = Thirteenf_data
module V = Thirteenf_develop
module R = Thirteenf_reconcile
module Rel = Thirteenf_relations

let usage =
  "mm13freconcile --data DIR --period P --prior P0 --walk NAME[,NAME...] --issuers \
   cusip|cusip6|FILE.tsv [--convention NAME=FILE.json] [--family-policy K=V,...] \
   [--no-isolate] --out R.json --summary R.md"
;;

let fail m =
  prerr_endline ("mm13freconcile: " ^ m);
  exit 2
;;

let split_pair what s =
  match String.index_opt s '=' with
  | Some i -> String.sub s 0 i, String.sub s (i + 1) (String.length s - i - 1)
  | None -> fail (Printf.sprintf "%s: expected NAME=VALUE, got %S" what s)
;;

let codes_of_file path =
  match Yojson.Safe.from_file path with
  | `Assoc l ->
    List.map
      (function
        | k, `String v -> k, v
        | k, _ -> fail (Printf.sprintf "%s: %s is not a string" path k))
      l
  | _ -> fail (path ^ ": not an object")
  | exception Yojson.Json_error m -> fail (path ^ ": " ^ m)
;;

let () =
  let data = ref ""
  and period = ref ""
  and prior = ref ""
  and walk = ref ""
  and issuers = ref ""
  and custom = ref []
  and policy = ref ""
  and isolate = ref true
  and out = ref ""
  and summary = ref "" in
  Arg.parse
    [ "--data", Arg.Set_string data, "mm13fextract output directory"
    ; "--period", Arg.Set_string period, "screened report period, YYYY-MM-DD"
    ; ( "--prior"
      , Arg.Set_string prior
      , "the quarter end just before it; any other is refused" )
    ; ( "--walk"
      , Arg.Set_string walk
      , "conventions in order: "
        ^ String.concat ", " (List.map (fun (n, _, _) -> n) V.profiles) )
    ; "--issuers", Arg.Set_string issuers, "cusip, cusip6, or a dated TSV"
    ; ( "--convention"
      , Arg.String (fun s -> custom := split_pair "--convention" s :: !custom)
      , "a further named convention" )
    ; ( "--family-policy"
      , Arg.Set_string policy
      , "family links, needed by supplied_families: shared_crd, notice_manager, \
         included_manager, shared_discretion" )
    ; "--no-isolate", Arg.Clear isolate, "skip the interaction check"
    ; "--out", Arg.Set_string out, "report JSON"
    ; "--summary", Arg.Set_string summary, "short table, Markdown"
    ]
    (fun a -> raise (Arg.Bad ("unexpected argument " ^ a)))
    usage;
  if List.exists (( = ) "") [ !data; !period; !prior; !walk; !issuers; !out; !summary ]
  then fail usage;
  let custom =
    List.map
      (fun (name, path) ->
         if V.profile name <> None then fail (name ^ " is a built-in profile");
         match R.convention_of_codes (codes_of_file path) with
         | Ok c -> name, c
         | Error m -> fail (path ^ ": " ^ m))
      !custom
  in
  let walk =
    List.map
      (fun n ->
         match V.profile n, List.assoc_opt n custom with
         | Some c, _ | None, Some c -> n, c
         | None, None -> fail ("unknown convention " ^ n))
      (String.split_on_char ',' !walk)
  in
  let write path text =
    let partial = path ^ ".partial" in
    Out_channel.with_open_bin partial (fun oc -> output_string oc text);
    Sys.rename partial path
  in
  (* Millions of short-lived rows: fewer, larger collections. *)
  Gc.set { (Gc.get ()) with minor_heap_size = 4_194_304; space_overhead = 200 };
  let started = Unix.gettimeofday () in
  let progress fmt =
    Printf.ksprintf
      (fun m -> Printf.eprintf "%6.1f s  %s\n%!" (Unix.gettimeofday () -. started) m)
      fmt
  in
  try
    let issuers =
      match !issuers with
      | "cusip" -> V.Security
      | "cusip6" -> V.Cusip6
      | f ->
        V.Dated
          (In_channel.with_open_bin f (fun ic ->
             V.load_dated (Thirteenf.source_of_channel ic)))
    in
    D.require_adjacent ~period:!period ~prior:!prior;
    let d = D.load !data ~periods:[ !period; !prior ] in
    progress "loaded %d rows of the two periods" d.kept_rows;
    let families =
      if !policy = ""
      then None
      else (
        match
          Rel.policy_of_codes
            (List.map (split_pair "--family-policy") (String.split_on_char ',' !policy))
        with
        | Error m -> fail m
        | Ok p ->
          let facts, _ = Rel.facts p d.submissions d.other_managers ~shared:d.shared in
          Some (Thirteenf_family.build facts))
    in
    let r =
      V.reconcile
        ~isolate:!isolate
        ~progress:(progress "%s")
        (V.prepare d ~period:!period ~prior:!prior ~issuers ~families)
        walk
    in
    let json =
      match V.to_json r with
      | `Assoc l ->
        `Assoc
          (l
           @ [ "inputs", `Assoc (List.map (fun (f, s) -> f, `String s) d.digests)
             ; "ingest_exclusions", `Assoc (List.map (fun (k, n) -> k, `Int n) d.excluded)
             ])
      | j -> j
    in
    write !out (Yojson.Safe.pretty_to_string json ^ "\n");
    write !summary (V.to_markdown r);
    print_string (V.to_markdown r)
  with
  | D.Refused m | Invalid_argument m | Sys_error m -> fail m
  | Thirteenf.Fatal m -> fail ("refused: " ^ m)
  | Thirteenf_family.Invalid_fact m -> fail ("family facts: " ^ m)
;;

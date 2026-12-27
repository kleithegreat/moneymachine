(* Two programs written apart, on random markets with thousands of votes. With the reconstruction set to what
   mm13freconcile does beyond the record, every stage it exposes must agree; under the record's plain reading they
   must part. *)

open Thirteenf_rebuild

let failures = ref 0

let check what ok =
  if not ok
  then (
    incr failures;
    prerr_endline ("FAIL " ^ what))
;;

let as_reconcile =
  List.fold_left
    (fun o (k, v) -> Recipe.set k v o)
    Recipe.reference
    [ "original_form", "and_cover_report"
    ; "early_filing", "reselected"
    ; "words", "fold_case"
    ; "title", "fold_case"
    ; "cusip", "well_formed"
    ; "zero_rows", "counted"
    ]
;;

let () =
  let root = Filename.temp_dir "agreement13f" "" in
  let decided = ref 0
  and parted = ref [] in
  List.iter
    (fun (seed, period, decimals) ->
       let dir name = Filename.concat root (Printf.sprintf "%d-%s" seed name) in
       let data = dir "data" in
       Sys.mkdir data 0o755;
       Market.write ~seed ~dir:data { managers = 200; rows = 110; cusips = 900; decimals };
       let theirs = Reconcile_stages.load ~data ~period in
       let input = Input.load ~data ~period:(Option.get (Day.of_string period)) in
       List.iter
         (fun (c : Recipe.convention) ->
            let name what = Printf.sprintf "seed %d %s: %s" seed c.name what in
            let left = dir ("theirs-" ^ c.name) in
            let events, d, _, _, _ =
              Reconcile_stages.write
                theirs
                ~convention:c.name
                ~inputs:"synthetic"
                ~dir:left
            in
            decided := !decided + d;
            check (name "has events") (events >= 20 && d > 0);
            let against label o =
              let right = dir (label ^ c.name) in
              ignore (Stages.write ~dir:right ~inputs:"synthetic" (Core.run input o c));
              Stages.compare_dirs left right
            in
            let same = against "same-" as_reconcile in
            check
              (name
                 (Printf.sprintf
                    "agreement, but %s differs"
                    (Option.value same.first ~default:"nothing")))
              (same.first = None);
            check
              (name "six stages compared")
              (List.length
                 (List.filter (fun (s : Stages.stage_report) -> s.exposed) same.compared)
               = 6);
            let plain = against "plain-" Recipe.reference in
            if plain.first <> None then parted := c.name :: !parted)
         Recipe.conventions)
    [ 1, "2025-06-30", false
    ; 2, "2025-06-30", false
    ; 3, "2025-06-30", false
    ; 4, "2025-03-31", false
    ; 5, "2025-06-30", true
    ; 6, "2025-03-31", true
    ];
  List.iter
    (fun (c : Recipe.convention) ->
       check
         (c.name ^ ": the plain reading parts on some market")
         (List.mem c.name !parted))
    Recipe.conventions;
  if !failures > 0
  then (
    Printf.eprintf "%d failures\n" !failures;
    exit 1);
  Printf.printf "agreement with mm13freconcile on %d decided events\n" !decided
;;

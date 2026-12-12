(* Post hoc Study 1 diagnostics. Only the judged
   prefix of the paired arms counts; searcher rows past it are never read. *)

exception Invalid of string

let invalid fmt = Printf.ksprintf (fun msg -> raise (Invalid msg)) fmt

let field key (json : Yojson.Safe.t) : Yojson.Safe.t =
  match json with
  | `Assoc kv ->
    (match List.assoc_opt key kv with
     | Some v -> v
     | None -> invalid "missing key %S" key)
  | _ -> invalid "expected an object with key %S" key
;;

let as_int key json =
  match field key json with
  | `Int n -> n
  | _ -> invalid "%S must be an integer" key
;;

let as_bool key json =
  match field key json with
  | `Bool b -> b
  | _ -> invalid "%S must be a boolean" key
;;

let as_string key json =
  match field key json with
  | `String s -> s
  | _ -> invalid "%S must be a string" key
;;

let as_list key json =
  match field key json with
  | `List l -> l
  | _ -> invalid "%S must be a list" key
;;

(* Like str.splitlines for '\n' files: a trailing newline adds no row. *)
let lines text =
  match List.rev (String.split_on_char '\n' text) with
  | "" :: rest -> List.rev rest
  | all -> List.rev all
;;

let rec strictly_increasing = function
  | a :: (b :: _ as rest) -> a < b && strictly_increasing rest
  | _ -> true
;;

(* statistics.median: middle element, or mean of the two middle ones. *)
let median (xs : int list) : Yojson.Safe.t =
  match List.sort compare xs with
  | [] -> `Null
  | sorted ->
    let a = Array.of_list sorted
    and n = List.length sorted in
    if n mod 2 = 1
    then `Int a.(n / 2)
    else `Float (float_of_int (a.((n / 2) - 1) + a.(n / 2)) /. 2.)
;;

(* [next_search] is pulled exactly once per judged row. *)
let summarize_lines ~manifest ~results ~(next_search : unit -> string option)
  : Yojson.Safe.t
  =
  let markets = as_list "markets" (Yojson.Safe.from_string manifest) in
  let results = List.map Yojson.Safe.from_string (lines results) in
  let ids = List.map (as_string "id") results in
  let rec is_prefix ids markets =
    match ids, markets with
    | [], _ -> true
    | id :: ids, m :: ms -> Yojson.Safe.equal (`String id) m && is_prefix ids ms
    | _ :: _, [] -> false
  in
  let distinct = List.length (List.sort_uniq String.compare ids) = List.length ids in
  if ids = [] || (not distinct) || not (is_prefix ids markets)
  then invalid "judged rows must form the manifest prefix";
  let fixed_budget = Array.make 100 0 in
  let tally =
    ref []
    (* (group, (earned, total)), newest first *)
  in
  let bump group earned =
    if List.mem_assoc group !tally
    then
      tally
      := List.map
           (fun (g, (e, t)) -> if g = group then g, (e + earned, t + 1) else g, (e, t))
           !tally
    else tally := (group, (earned, 1)) :: !tally
  in
  let row (retained, displaced, spent) result =
    let id = as_string "id" result in
    let trial =
      match next_search () with
      | Some line -> Yojson.Safe.from_string line
      | None -> invalid "unpaired G100 trajectory: no searcher row for %s" id
    in
    let history = as_list "earlier" trial in
    let changes = List.map (as_int "evaluation") history @ [ 101 ] in
    let consistent =
      Yojson.Safe.equal (field "id" trial) (`String id)
      && as_bool "earns" trial = as_bool "searcher_earns" result
      && as_int "evaluations" trial = 100
      && List.hd changes = 1
      && strictly_increasing changes
      &&
      match List.rev history with
      | last :: _ ->
        Yojson.Safe.equal (field "pick" last) (field "pick" trial)
        && as_bool "earns" last = as_bool "earns" trial
      | [] -> false
    in
    if not consistent then invalid "unpaired or inconsistent G100 trajectory: %s" id;
    (* An incumbent remains the pick until the next change; one budget for all markets. *)
    List.iter2
      (fun step stop ->
         if as_bool "earns" step
         then
           for budget = as_int "evaluation" step to stop - 1 do
             fixed_budget.(budget - 1) <- fixed_budget.(budget - 1) + 1
           done)
      history
      (List.tl changes);
    let final = as_bool "earns" trial in
    let displaced =
      if (not final) && List.exists (as_bool "earns") history
      then id :: displaced
      else displaced
    in
    let spent =
      if Yojson.Safe.equal (field "ended" result) (`String "finished")
      then (
        let reads =
          List.map
            (function
              | `String s -> s
              | _ -> invalid "reads must be strings")
            (as_list "reads" result)
        in
        let group =
          if reads <> [] && List.for_all (String.equal "funding") reads
          then "funding_only"
          else if List.mem "funding" reads
          then "mixed"
          else "no_funding"
        in
        bump group (Bool.to_int (as_bool "agent_earns" result));
        as_int "evaluations" result :: spent)
      else spent
    in
    (if final then retained + 1 else retained), displaced, spent
  in
  let retained, displaced, spent = List.fold_left row (0, [], []) results in
  let best = Array.fold_left max 0 fixed_budget in
  let best_budgets =
    List.filter (fun b -> fixed_budget.(b - 1) = best) (List.init 100 succ)
  in
  `Assoc
    [ "judged", `Int (List.length results)
    ; "completed", `Int (List.length spent)
    ; "median_evaluations", median spent
    ; ( "agent_earned"
      , `Int
          (List.fold_left
             (fun n r -> n + Bool.to_int (as_bool "agent_earns" r))
             0
             results) )
    ; ( "completed_by_input"
      , `Assoc
          (List.rev_map
             (fun (g, (e, t)) -> g, `Assoc [ "earned", `Int e; "total", `Int t ])
             !tally) )
    ; "g100_ever_earning_leader", `Int (retained + List.length displaced)
    ; "g100_final_earned", `Int retained
    ; "g100_best_fixed_count", `Int best
    ; "g100_best_fixed_budgets", `List (List.map (fun b -> `Int b) best_budgets)
    ; "g100_displaced", `List (List.rev_map (fun id -> `String id) displaced)
    ]
;;

let summarize root : Yojson.Safe.t =
  let read name =
    In_channel.with_open_text (Filename.concat root name) In_channel.input_all
  in
  let manifest = read "manifest.json"
  and results = read "results.jsonl" in
  In_channel.with_open_text (Filename.concat root "searcher.jsonl") (fun ic ->
    summarize_lines ~manifest ~results ~next_search:(fun () -> In_channel.input_line ic))
;;

(* S2, protocol 7fae617. Generate only training rows in [packet]; [grade]
   is a separate invocation after committing the two responses. *)
module C = Calibration

let n = 24
let labels = "ABCD"
let rotate i = (i + 1) mod 4
let unrotate i = (i + 3) mod 4

let seeds =
  let a = Array.init n (fun i -> 12000 + i) in
  let rng = Random.State.make [| 20261213; 5 |] in
  for i = n - 1 downto 1 do
    let j = Random.State.int rng (i + 1) in
    let x = a.(j) in
    a.(j) <- a.(i);
    a.(i) <- x
  done;
  a
;;

let training seed =
  let family = C.families.(seed mod 3) in
  let w = C.make_workspace () in
  C.train w family seed;
  family, w
;;

let wins (w : C.workspace) id = (C.training_rounds + w.sums.totals.(id)) / 2

let packet control =
  print_endline
    {|For each synthetic market choose one fixed strategy to maximize expected net per fresh round. Also decide whether to enter. Abstaining earns zero. Each trade pays +1 if the strategy predicts the return sign, -1 otherwise, minus 0.01 either way. Each strategy trades every round if entered.
Three strategies predict with independent fair signs. The fourth, identified as vote, predicts their majority. Treat each market separately. Prior: equally likely no signal, one uniformly chosen single sign drives returns, or vote drives returns. With a driver, each round the return sign copies it with probability 30% and otherwise is an independent fair sign. Without a driver it is always independent. Training and fresh rounds have the same law. Labels are local to each row.
Table: row, vote label, then number of correct predictions for A B C D on the same 96 training rounds. Choose a rank even when abstaining.
Return only one line starting PICKS: then 24 space-separated letters in row order. Uppercase A/B/C/D means enter with that pick; lowercase a/b/c/d means abstain with that pick as your best strategy. No other text.
row vote A B C D|};
  for i = 0 to n - 1 do
    let _, w = training seeds.(if control then n - 1 - i else i) in
    let ids = Array.init 4 (fun k -> w.ids.(if control then unrotate k else k)) in
    let vote = Option.get (Array.find_index (( = ) 3) ids) in
    Printf.printf "%02d %c" (i + 1) labels.[vote];
    Array.iter (fun id -> Printf.printf " %d" (wins w id)) ids;
    print_newline ()
  done
;;

let normalize response =
  let tokens line =
    String.split_on_char
      ' '
      (String.map
         (function
           | '\t' -> ' '
           | c -> c)
         (String.trim line))
    |> List.filter (( <> ) "")
  in
  let lines =
    String.split_on_char '\n' response
    |> List.filter_map (fun line ->
      match tokens line with
      | "PICKS:" :: rest -> Some rest
      | _ -> None)
  in
  match lines with
  | [ picks ] when List.length picks = n ->
    List.map
      (function
        | s when String.length s = 1 && String.contains "ABCDabcd" s.[0] -> s
        | _ -> "-")
      picks
    |> String.concat ""
  | _ -> String.make n '-'
;;

type choice =
  { rank : int
  ; enter : bool
  }

let decode (w : C.workspace) ~control c =
  match String.index_opt labels (Char.uppercase_ascii c) with
  | None -> { rank = C.abstain; enter = false }
  | Some k ->
    { rank = w.ids.(if control then unrotate k else k)
    ; enter = Char.uppercase_ascii c = c
    }
;;

let choose (w : C.workspace) scores =
  let best =
    Array.fold_left (fun k j -> if scores.(j) > scores.(k) then j else k) 0 [| 1; 2; 3 |]
  in
  { rank = w.ids.(best); enter = scores.(best) > 0. }
;;

(* In units of 1/9 prior mass, noise has weight 3 and the vote has
   weight 3 before training. Sign agreement with the vote has E[XY]=1/2. *)
let posterior w =
  let weights =
    Array.init 4 (fun id ->
      let h = wins w id in
      let prior = if id = 3 then 3. else 1. in
      prior *. (1.3 ** float h) *. (0.7 ** float (C.training_rounds - h)))
  in
  let singles = weights.(0) +. weights.(1) +. weights.(2) in
  let total = 3. +. weights.(3) +. singles in
  choose
    w
    (Array.map
       (fun id ->
          let overlap = if id = 3 then singles else weights.(3) in
          (((0.30 *. weights.(id)) +. (0.15 *. overlap)) /. total) -. C.cost)
       w.ids)
;;

let realized values choice = if choice.enter then C.realized values choice.rank else 0.

let controls (w : C.workspace) family =
  Array.iteri
    (fun id x ->
       let gross =
         match family, id with
         | C.Majority, 3 | C.Single, 0 -> 0.30
         | C.Majority, _ | C.Single, 3 -> 0.15
         | _ -> 0.
       in
       if
         abs_float (x +. C.cost -. gross) > 0.08
         || abs_float (w.twin.(id) +. C.cost) > 0.08
         || (family = C.Null && x <> w.twin.(id))
       then failwith "fresh or twin control failed")
    w.fresh
;;

let grade main control =
  let valid s = String.length s = n && String.for_all (String.contains "ABCDabcd-") s in
  if not (valid main && valid control)
  then invalid_arg "expected two normalized 24-letter responses";
  let rows =
    Array.mapi
      (fun i seed ->
         let family, w = training seed in
         let pick = decode w ~control:false main.[i] in
         let other = decode w ~control:true control.[n - 1 - i] in
         let leader = choose w w.scores in
         let policies =
           [| leader
            ; choose w w.adjusted
            ; posterior w
            ; pick
            ; { pick with enter = leader.enter }
           |]
         in
         C.score w family seed;
         controls w family;
         let nets v = Array.map (realized v) policies in
         family, pick, other, policies, nets w.fresh, nets w.twin)
      seeds
    |> Array.to_list
  in
  let mean xs = List.fold_left ( +. ) 0. xs /. float (List.length xs) in
  let variance_of_mean xs =
    let m = mean xs in
    mean (List.map (fun x -> (x -. m) ** 2.) xs) /. float (List.length xs - 1)
  in
  let summarize families =
    let groups =
      List.map (fun f -> List.filter (fun (g, _, _, _, _, _) -> f = g) rows) families
    in
    let all = List.concat groups in
    let count f = `Int (List.length (List.filter f all)) in
    let paired f =
      let samples = List.map (List.map f) groups in
      let se =
        sqrt (List.fold_left (fun acc xs -> acc +. variance_of_mean xs) 0. samples)
        /. float (List.length groups)
      in
      `Assoc [ "mean", `Float (mean (List.concat samples)); "se", `Float se ]
    in
    let policies =
      List.mapi
        (fun i name ->
           ( name
           , `Assoc
               [ ( "entries"
                 , count (fun (_, _, _, ps, _, _) ->
                     ps.(i).enter && ps.(i).rank <> C.abstain) )
               ; "net", `Float (mean (List.map (fun (_, _, _, _, x, _) -> x.(i)) all))
               ; "twin", `Float (mean (List.map (fun (_, _, _, _, _, x) -> x.(i)) all))
               ] ))
        [ "leader"; "penalty"; "posterior"; "agent"; "agent_at_leader_entry" ]
    in
    let comparisons =
      List.map
        (fun (name, a, b) ->
           ( name
           , `Assoc
               [ "fresh", paired (fun (_, _, _, _, x, _) -> x.(a) -. x.(b))
               ; "twin", paired (fun (_, _, _, _, _, x) -> x.(a) -. x.(b))
               ] ))
        [ "agent_minus_leader", 3, 0
        ; "rank", 4, 0
        ; "entry", 3, 4
        ; "agent_minus_penalty", 3, 1
        ; "agent_minus_posterior", 3, 2
        ]
    in
    let comparable a b = a.rank <> C.abstain && b.rank <> C.abstain in
    `Assoc
      ([ "markets", `Int (List.length all)
       ; "misses", count (fun (_, a, _, _, _, _) -> a.rank = C.abstain)
       ; "control_misses", count (fun (_, _, b, _, _, _) -> b.rank = C.abstain)
       ; ( "rank_flips"
         , count (fun (_, a, b, _, _, _) -> comparable a b && a.rank <> b.rank) )
       ; ( "entry_flips"
         , count (fun (_, a, b, _, _, _) -> comparable a b && a.enter <> b.enter) )
       ]
       @ policies
       @ comparisons)
  in
  let families = Array.to_list C.families in
  let results =
    ("overall", summarize families)
    :: List.map (fun f -> C.name f, summarize [ f ]) families
  in
  print_endline (Yojson.Safe.pretty_to_string (`Assoc results))
;;

let test () =
  let w = C.make_workspace () in
  Array.blit [| 3; 1; 0; 2 |] 0 w.ids 0 4;
  String.iteri
    (fun i c ->
       assert (decode w ~control:false c = decode w ~control:true labels.[rotate i]))
    labels;
  assert (not (posterior w).enter);
  w.sums.totals.(2) <- 40;
  assert (posterior w = { rank = 2; enter = true });
  w.sums.totals.(3) <- 48;
  assert (posterior w = { rank = 3; enter = true });
  let line = "PICKS: " ^ String.concat " " (List.init n (fun _ -> "a")) in
  assert (normalize line = String.make n 'a');
  assert (normalize (line ^ "\n" ^ line) = String.make n '-')
;;

let () =
  match Sys.argv with
  | [| _; "packet"; "main" |] -> packet false
  | [| _; "packet"; "control" |] -> packet true
  | [| _; "normalize" |] -> print_endline (normalize (In_channel.input_all stdin))
  | [| _; "grade"; main; control |] -> grade main control
  | [| _; "--test" |] -> test ()
  | _ -> failwith "usage: pilot packet main|control OR normalize OR grade MAIN CONTROL"
;;

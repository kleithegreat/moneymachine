(* Selector v2. The training search can see neither the fresh seed stream nor
   its results. All four candidates are specified before generating any rows. *)
type family =
  | Single
  | Majority
  | Null

let families = [| Majority; Null; Single |]

let name = function
  | Single -> "single"
  | Majority -> "majority"
  | Null -> "null"
;;

let sign rng = if Random.State.bool rng then 1 else -1
let label i = Char.escaped (Char.chr (65 + i))

let positions rng =
  let a = sign rng in
  let b = sign rng in
  let c = sign rng in
  [| a; b; c; Int.compare (a + b + c) 0 |]
;;

let sample family seed phase n =
  let rng = Random.State.make [| 20261211; seed; phase |] in
  let totals = Array.make 4 0
  and twins = Array.make 4 0 in
  for _ = 1 to n do
    let x = positions rng in
    let noise = sign rng in
    let y =
      if Random.State.int rng 10 >= 3
      then noise
      else (
        match family with
        | Single -> x.(0)
        | Majority -> x.(3)
        | Null -> noise)
    in
    Array.iteri
      (fun i p ->
         totals.(i) <- totals.(i) + (p * y);
         twins.(i) <- twins.(i) + (p * noise))
      x
  done;
  let mean = Array.map (fun total -> (Float.of_int total /. Float.of_int n) -. 0.01) in
  mean totals, mean twins
;;

let order seed =
  let rng = Random.State.make [| 99; seed |] in
  let ids = Array.init 4 Fun.id in
  for i = 3 downto 1 do
    let j = Random.State.int rng (i + 1) in
    let old = ids.(i) in
    ids.(i) <- ids.(j);
    ids.(j) <- old
  done;
  ids
;;

let best scores =
  Array.fold_left (fun k i -> if scores.(i) > scores.(k) then i else k) 0 [| 1; 2; 3 |]
;;

let training index =
  let family = families.(index) in
  let rec seek attempt =
    if attempt > 10000 then failwith "no training disagreement";
    let seed = (attempt * 3) + index in
    let ids = order seed in
    let means, _ = sample family seed 0 96 in
    let sharpe i =
      let gross = means.(i) +. 0.01 in
      means.(i) /. sqrt (1. -. (gross *. gross))
    in
    let scores = Array.map sharpe ids in
    let adjusted =
      Array.mapi
        (fun k score ->
           let inputs = if ids.(k) = 3 then 3. else 1. in
           score -. sqrt (inputs /. 96.))
        scores
    in
    let leader = best scores
    and simple = best adjusted in
    if leader <> simple && Array.for_all Float.is_finite scores
    then seed, ids, scores, leader, simple
    else seek (attempt + 1)
  in
  seek 1
;;

let packet index =
  let _, ids, scores, _, _ = training index in
  print_endline
    "Choose ONE strategy for highest expected net return on new independent rounds. \
     Three independent fair signs X,Y,Z are observed before a +/-1 return. All \
     strategies below were fixed before training. Each takes a unit position and costs \
     0.01 per round. A vote takes the majority sign. Training shows per-round net Sharpe \
     on the same 96 rounds. There may be no signal. Reply only with the chosen letter A, \
     B, C or D.";
  Array.iteri
    (fun k id ->
       Printf.printf
         "%s: %s %.6f\n"
         (label k)
         [| "X"; "Y"; "Z"; "vote(X,Y,Z)" |].(id)
         scores.(k))
    ids
;;

let grade index pick =
  let seed, ids, _, leader, simple = training index in
  let family = families.(index) in
  let fresh, twin = sample family seed 1 4096 in
  Printf.printf
    "%d %s seed=%d leader=%s penalized=%s agent=%s\n"
    (index + 1)
    (name family)
    seed
    (label leader)
    (label simple)
    pick;
  Array.iteri
    (fun k id -> Printf.printf "%s net=%+.5f null=%+.5f\n" (label k) fresh.(id) twin.(id))
    ids
;;

let () =
  match Sys.argv with
  | [| _; "packet"; ("1" | "2" | "3") as n |] -> packet (int_of_string n - 1)
  | [| _; "grade"; a; b; c |]
    when List.for_all (fun s -> List.mem s [ "A"; "B"; "C"; "D"; "miss" ]) [ a; b; c ] ->
    Array.iteri grade [| a; b; c |]
  | _ ->
    prerr_endline "usage: probe packet 1|2|3 OR probe grade PICK1 PICK2 PICK3";
    exit 2
;;

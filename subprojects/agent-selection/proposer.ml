(* S4a, frozen at 70d6c55. The discovery routine sees row sums only.
   Monomials are indexed by the bitmask of signs in their product. *)
let singles = List.init 8 (fun i -> 1 lsl i)

let pairs =
  List.concat_map
    (fun i -> List.filter_map (fun j -> if i < j then Some (i lor j) else None) singles)
    singles
;;

let library = singles @ pairs
let first_four xs = List.init 4 (List.nth xs)

let sums rng driver n =
  let scores = Array.make 256 0 in
  for _ = 1 to n do
    let bits = Random.State.int rng 256 in
    let rec sign mask = if mask = 0 then 1 else -sign (mask land (mask - 1)) in
    let ret =
      if driver <> 0 && Random.State.int rng 10 < 3
      then sign (driver land bits)
      else if Random.State.bool rng
      then 1
      else -1
    in
    List.iter
      (fun mask -> scores.(mask) <- scores.(mask) + (ret * sign (mask land bits)))
      library
  done;
  scores
;;

let screen discovery =
  List.stable_sort (fun i j -> compare discovery.(j) discovery.(i)) pairs |> first_four
;;

let select scores additions =
  let best =
    List.fold_left
      (fun i j -> if scores.(j) > scores.(i) then j else i)
      1
      (singles @ additions)
  in
  if 5 * scores.(best) > 96 then best else 0
;;

type result =
  { entered : bool
  ; hit : bool
  ; net : float
  }

let grade driver pick =
  let entered = pick <> 0 in
  let hit = entered && pick = driver in
  { entered; hit; net = (if not entered then 0. else if hit then 0.29 else -0.01) }
;;

let packet stratum index =
  let rng = Random.State.make [| 70401; stratum; index |] in
  let draw xs = List.nth xs (Random.State.int rng (List.length xs)) in
  let driver =
    match stratum with
    | 0 -> draw pairs
    | 1 -> draw singles
    | _ -> 0
  in
  let discovery = sums rng driver 64 in
  let proposal = screen discovery in
  let selection = sums rng driver 96 in
  Array.map
    (fun additions -> grade driver (select selection additions))
    [| []; first_four pairs; proposal; pairs |]
;;

let summarize stratum name =
  let n = 2000 in
  let rows = Array.init n (packet stratum) in
  let mean f = Array.fold_left (fun s row -> s +. f row) 0. rows /. float n in
  let count f = Array.fold_left (fun s row -> if f row then s + 1 else s) 0 rows in
  let names = [| "base"; "fixed"; "screen"; "full" |] in
  Array.iteri
    (fun i arm ->
       Printf.printf
         "%s %s net=%.8f entries=%d hits=%d n=%d\n"
         name
         arm
         (mean (fun r -> r.(i).net))
         (count (fun r -> r.(i).entered))
         (count (fun r -> r.(i).hit))
         n)
    names;
  let contrast a b =
    let diff r = r.(a).net -. r.(b).net in
    let delta = mean diff in
    let se = sqrt (mean (fun r -> (diff r -. delta) ** 2.) /. float (n - 1)) in
    Printf.printf "%s %s-%s delta=%.8f se=%.8f\n" name names.(a) names.(b) delta se;
    delta
  in
  ignore (contrast 1 0);
  let screen_base = contrast 2 0 in
  let full_base = contrast 3 0 in
  let screen_fixed = contrast 2 1 in
  if stratum = 0 then full_base >= 0.05 && screen_fixed >= 0.02 else screen_base >= -0.005
;;

let () =
  if Sys.argv = [| Sys.argv.(0); "--test" |]
  then (
    assert (List.length pairs = 28 && first_four pairs = [ 3; 5; 9; 17 ]);
    let scores = Array.make 256 0 in
    scores.(1) <- 18;
    scores.(192) <- 20;
    assert (screen scores = [ 192; 3; 5; 9 ]);
    assert (select scores [] = 0);
    assert (select scores (screen scores) = 192);
    scores.(2) <- 20;
    assert (select scores pairs = 2);
    assert ((grade 0 0).net = 0. && (not (grade 0 0).hit) && (grade 0 2).net = -0.01))
  else if Array.length Sys.argv = 1
  then (
    let pass = Array.mapi summarize [| "pair"; "single"; "noise" |] in
    print_endline (if Array.for_all Fun.id pass then "design-only" else "stop"))
  else failwith "usage: proposer [--test]"
;;

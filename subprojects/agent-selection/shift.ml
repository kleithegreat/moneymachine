(* S3a, 9d8cb87. Selectors get a table in displayed label order; the scoring
   key, including the identity of the driving single, never enters the fit. *)
module C = Calibration

let packets = 1000
let size = 16
let mean xs = Array.fold_left ( +. ) 0. xs /. float (Array.length xs)
let map_mean f xs = mean (Array.map f xs)
let third = 1. /. 3.
let fixed = [| third; third; third |]
let mix dominant = Array.init 3 (fun i -> if i = dominant then 0.8 else 0.1)

type row =
  { vote : int
  ; likelihood : float array
  }

let observe vote wins =
  let ratio w = (1.3 ** float w) *. (0.7 ** float (C.training_rounds - w)) in
  { vote; likelihood = Array.map ratio wins }
;;

(* Vote, null and single, in Calibration.families order. *)
let posterior prior row =
  let mass =
    Array.mapi
      (fun i l -> l *. if i = row.vote then prior.(0) else prior.(2) /. 3.)
      row.likelihood
  in
  let singles = Array.mapi (fun i x -> if i = row.vote then 0. else x) mass in
  let s = Array.fold_left ( +. ) 0. singles in
  let v = mass.(row.vote) in
  let total = v +. prior.(1) +. s in
  let families = Array.map (fun x -> x /. total) [| v; prior.(1); s |] in
  let nets =
    Array.mapi
      (fun i x ->
         let overlap = if i = row.vote then s else v in
         (((0.30 *. x) +. (0.15 *. overlap)) /. total) -. C.cost)
      mass
  in
  families, nets
;;

let fit rows =
  let rec update n prior =
    if n = 0
    then prior
    else (
      let counts = Array.make 3 1. in
      Array.iter
        (fun row ->
           let probabilities, _ = posterior prior row in
           Array.iteri (fun i p -> counts.(i) <- counts.(i) +. p) probabilities)
        rows;
      update (n - 1) (Array.map (fun x -> x /. float (Array.length rows + 3)) counts))
  in
  update 32 fixed
;;

let choose prior row = C.select (snd (posterior prior row))

let payoff driver pick =
  if pick = C.abstain
  then 0.
  else (
    let gross =
      match driver, pick with
      | C.Majority, 3 | C.Single, 0 -> 0.30
      | C.Majority, _ | C.Single, 3 -> 0.15
      | _ -> 0.
    in
    gross -. C.cost)
;;

type result =
  { picks : int array
  ; net : float
  }

let packet dominant replicate =
  let p = (3 * replicate) + dominant in
  let rng = Random.State.make [| 20261214; p |] in
  let rows, keys =
    Array.init size (fun i ->
      let offset = max 0 (Random.State.int rng 10 - 7) in
      let driver = C.families.((dominant + offset) mod 3) in
      let w = C.make_workspace () in
      C.train w driver (200000 + (size * p) + i);
      let vote = Option.get (Array.find_index (( = ) 3) w.ids) in
      let wins =
        Array.map (fun id -> (C.training_rounds + w.sums.totals.(id)) / 2) w.ids
      in
      observe vote wins, (driver, w.ids))
    |> Array.split
  in
  let choices =
    Array.map
      (fun prior -> Array.map (choose prior) rows)
      [| fixed; fit rows; mix dominant |]
  in
  Array.map
    (fun picks ->
       let net =
         Array.mapi
           (fun i k ->
              let driver, ids = keys.(i) in
              payoff driver (if k = C.abstain then k else ids.(k)))
           picks
         |> mean
       in
       { picks; net })
    choices
;;

let variance_of_mean xs =
  let m = mean xs in
  map_mean (fun x -> (x -. m) ** 2.) xs /. float (Array.length xs - 1)
;;

let flips a b =
  Array.fold_left
    (fun (entry, rank) (x, y) ->
       if x = y
       then entry, rank
       else if x = C.abstain || y = C.abstain
       then entry + 1, rank
       else entry, rank + 1)
    (0, 0)
    (Array.combine a b)
;;

let average strata f = map_mean (map_mean f) strata
let delta i j r = r.(i).net -. r.(j).net
let changes i j r = flips r.(i).picks r.(j).picks

let summary strata =
  let average = average strata in
  let policy name i =
    let coverage r = map_mean (fun k -> if k = C.abstain then 0. else 1.) r.(i).picks in
    ( name
    , `Assoc
        [ "net", `Float (average (fun r -> r.(i).net))
        ; "coverage", `Float (average coverage)
        ] )
  in
  let contrast name i j =
    let variance =
      map_mean (fun group -> variance_of_mean (Array.map (delta i j) group)) strata
      /. float (Array.length strata)
    in
    ( name
    , `Assoc
        [ "net", `Float (average (delta i j))
        ; "packet_se", `Float (sqrt variance)
        ; "entry_flips", `Float (average (fun r -> float (fst (changes i j r))))
        ; "active_rank_flips", `Float (average (fun r -> float (snd (changes i j r))))
        ] )
  in
  `Assoc
    [ "packets", `Int (Array.length strata.(0) * Array.length strata)
    ; policy "fixed" 0
    ; policy "adaptive" 1
    ; policy "privileged" 2
    ; contrast "adaptive_minus_fixed" 1 0
    ; contrast "privileged_minus_fixed" 2 0
    ; contrast "privileged_minus_adaptive" 2 1
    ]
;;

let run () =
  let groups = Array.init 3 (fun i -> Array.init packets (packet i)) in
  let overall = summary groups in
  let changed r =
    let entry, rank = changes 2 0 r in
    float (entry + rank)
  in
  let proceed = average groups (delta 2 0) >= 0.005 && average groups changed >= 1. in
  let by_family =
    List.mapi (fun i f -> C.name f, summary [| groups.(i) |]) (Array.to_list C.families)
  in
  `Assoc
    (("markets_per_packet", `Int size)
     :: ("clear_both_thresholds", `Bool proceed)
     :: ("overall", overall)
     :: by_family)
  |> Yojson.Safe.pretty_to_string
  |> print_endline
;;

let test () =
  let noise = observe 1 [| 40; 40; 40; 40 |] in
  let single = observe 1 [| 42; 51; 70; 40 |] in
  let vote = observe 2 [| 50; 51; 70; 52 |] in
  assert (choose fixed noise = C.abstain);
  assert (choose fixed single = 2 && choose fixed vote = 2);
  assert (choose [| 0.; 1.; 0. |] single = C.abstain);
  assert (choose [| 1.; 0.; 0. |] single = 1);
  List.iteri
    (fun i row ->
       let prior = fit (Array.make size row) in
       assert (prior.(i) > 0.88);
       assert (abs_float (Array.fold_left ( +. ) 0. prior -. 1.) < 1e-12))
    [ vote; noise; single ];
  assert (flips [| -1; 0; 1; 2; -1 |] [| -1; 1; -1; 2; 3 |] = (2, 1));
  assert (variance_of_mean [| 1.; 3. |] = 1.);
  assert (payoff C.Null C.abstain = 0. && payoff C.Null 3 = -.C.cost);
  assert (payoff C.Majority 1 = payoff C.Single 3);
  assert (payoff C.Single 1 = -.C.cost)
;;

let () =
  match Sys.argv with
  | [| _ |] -> run ()
  | [| _; "--test" |] -> test ()
  | _ -> invalid_arg "usage: shift"
;;

(* S4b readiness: fixed public development calibration, no agents. Grammar
   order is positives then negatives; within each, singles, pairs, triple
   products and 3-sign majorities, each over lexicographic index sets. Index
   0-7 (positive singles) is the base; 8-295 is the expansion. Sign i is -1
   when bit i is set. Discovery and selection follow S4a. No gate here. *)
type expr =
  { neg : bool
  ; maj : bool
  ; mask : int
  }

let rec popcount m = if m = 0 then 0 else 1 + popcount (m land (m - 1))

(* k-subsets of {lo..7} in lexicographic order, as bitmasks *)
let rec subsets k lo =
  if k = 0
  then [ 0 ]
  else
    List.concat_map
      (fun i -> List.map (fun rest -> (1 lsl i) lor rest) (subsets (k - 1) (i + 1)))
      (List.init (max 0 (8 - lo)) (fun d -> lo + d))
;;

let positives =
  List.concat_map
    (fun k -> List.map (fun mask -> { neg = false; maj = false; mask }) (subsets k 0))
    [ 1; 2; 3 ]
  @ List.map (fun mask -> { neg = false; maj = true; mask }) (subsets 3 0)
;;

let grammar =
  Array.of_list (positives @ List.map (fun e -> { e with neg = true }) positives)
;;

let size = Array.length grammar
let base = List.init 8 Fun.id
let expansion = List.init (size - 8) (fun i -> i + 8)
let take4 xs = List.filteri (fun i _ -> i < 4) xs
let fixed = take4 expansion

let eval e bits =
  let k = popcount (bits land e.mask) in
  let v = if e.maj then if k <= 1 then 1 else -1 else if k land 1 = 0 then 1 else -1 in
  if e.neg then -v else v
;;

let vals = Array.map (fun e -> Array.init 256 (eval e)) grammar

(* Exact inner product over the 256 equally likely sign states *)
let corr d e =
  let c = ref 0 in
  for b = 0 to 255 do
    c := !c + (vals.(d).(b) * vals.(e).(b))
  done;
  !c
;;

let pools =
  let where p =
    Array.of_list (List.filter (fun i -> p grammar.(i)) (List.init size Fun.id))
  in
  [| where (fun e -> e.neg && (not e.maj) && popcount e.mask = 2)
   ; where (fun e -> (not e.maj) && popcount e.mask = 3)
   ; where (fun e -> e.maj)
   ; where (fun e -> (not e.neg) && (not e.maj) && popcount e.mask = 1)
   ; [||]
  |]
;;

let strata =
  [| "negative-pair"
   ; "signed-triple"
   ; "signed-majority"
   ; "positive-single"
   ; "no-signal"
  |]
;;

(* Row sums of return times expression value, for all 296 expressions *)
let sums rng driver n =
  let scores = Array.make size 0 in
  for _ = 1 to n do
    let bits = Random.State.int rng 256 in
    let ret =
      match driver with
      | Some d when Random.State.int rng 10 < 3 -> vals.(d).(bits)
      | _ -> if Random.State.bool rng then 1 else -1
    in
    Array.iteri (fun e v -> scores.(e) <- scores.(e) + (ret * v.(bits))) vals
  done;
  scores
;;

let ranked discovery =
  List.stable_sort (fun i j -> compare discovery.(j) discovery.(i)) expansion
;;

let screen discovery = take4 (ranked discovery)

(* Compare only to other additions. Comparing to Base would ban every majority. *)
let diverse discovery =
  let rec pick chosen = function
    | _ when List.length chosen = 4 -> List.rev chosen
    | [] -> failwith "not enough independent additions"
    | i :: rest ->
      if List.for_all (fun j -> abs (corr i j) < 128) chosen
      then pick (i :: chosen) rest
      else pick chosen rest
  in
  pick [] (ranked discovery)
;;

let random_four rng =
  let a = Array.of_list expansion in
  for i = 0 to 3 do
    let j = i + Random.State.int rng (Array.length a - i) in
    let t = a.(i) in
    a.(i) <- a.(j);
    a.(j) <- t
  done;
  Array.to_list (Array.sub a 0 4)
;;

let oracle = function
  | Some d when d >= 8 -> [ d ]
  | _ -> []
;;

(* Base first, then additions in grammar order; first maximum wins; enter
   only if the mean over 96 selection rows strictly exceeds .20. *)
let select scores additions =
  let best =
    List.fold_left
      (fun i j -> if scores.(j) > scores.(i) then j else i)
      0
      (base @ List.sort_uniq compare additions)
  in
  if 5 * scores.(best) > 96 then Some best else None
;;

let grade driver pick =
  match pick, driver with
  | None, _ -> 0.
  | Some _, None -> -0.01
  | Some e, Some d -> (0.30 *. float (corr d e) /. 256.) -. 0.01
;;

let development stratum index =
  let rng phase = Random.State.make [| 80401; stratum; index; phase |] in
  let pool = pools.(stratum) in
  let driver =
    if pool = [||] then None else Some pool.(Random.State.int (rng 0) (Array.length pool))
  in
  let discovery = sums (rng 1) driver 64 in
  let selection = sums (rng 2) driver 96 in
  driver, discovery, selection, rng 3
;;

let packet stratum index =
  let driver, discovery, selection, random = development stratum index in
  Array.map
    (fun additions ->
       let pick = select selection additions in
       pick <> None, grade driver pick)
    [| []; fixed; random_four random; screen discovery; expansion; oracle driver |]
;;

let names = [| "base"; "fixed"; "random"; "screen"; "full"; "oracle" |]
let contrasts = [ 3, 0; 3, 1; 3, 2; 4, 3; 5, 3 ]
let n = 1000

(* Post-calibration diagnostic, outside the frozen six-arm report. *)
let diversity () =
  Array.iteri
    (fun stratum name ->
       let changed = ref 0 in
       let deltas =
         Array.init n (fun index ->
           let driver, discovery, selection, _ = development stratum index in
           let a = screen discovery
           and b = diverse discovery in
           if a <> b then incr changed;
           let net additions = grade driver (select selection additions) in
           net b -. net a)
       in
       let mean = Array.fold_left ( +. ) 0. deltas /. float n in
       let ss = Array.fold_left (fun s d -> s +. ((d -. mean) ** 2.)) 0. deltas in
       Printf.printf
         "%s diverse-screen changed=%d/%d delta=%.8f se=%.8f\n"
         name
         !changed
         n
         mean
         (sqrt (ss /. float (n * (n - 1)))))
    strata
;;

let summarize stratum name =
  let rows = Array.init n (packet stratum) in
  let mean f = Array.fold_left (fun s r -> s +. f r) 0. rows /. float n in
  let arms =
    Array.mapi
      (fun a arm ->
         let net = mean (fun r -> snd r.(a)) in
         let entries = Array.fold_left (fun c r -> c + Bool.to_int (fst r.(a))) 0 rows in
         Printf.printf "%s %s net=%.8f entries=%d n=%d\n" name arm net entries n;
         net, float entries)
      names
  in
  let diffs =
    List.map
      (fun (a, b) ->
         let diff r = snd r.(a) -. snd r.(b) in
         let delta = mean diff in
         let sd =
           sqrt (mean (fun r -> (diff r -. delta) ** 2.) *. float n /. float (n - 1))
         in
         let se = sd /. sqrt (float n) in
         let label = names.(a) ^ "-" ^ names.(b) in
         Printf.printf "%s %s delta=%.8f sd=%.8f se=%.8f\n" name label delta sd se;
         delta, se)
      contrasts
  in
  arms, diffs
;;

(* Equal weights over the first three strata; strata are independent, so
   the SE is sqrt (sum of squared stratum SEs) / 3. *)
let run () =
  Printf.printf "s4b-readiness development seed=80401 packets=%d\n" n;
  let first3 = Array.sub (Array.mapi summarize strata) 0 3 in
  let avg f = Array.fold_left (fun s r -> s +. f r) 0. first3 /. 3. in
  Array.iteri
    (fun a arm ->
       Printf.printf
         "equal3 %s net=%.8f entries=%.3f\n"
         arm
         (avg (fun (arms, _) -> fst arms.(a)))
         (avg (fun (arms, _) -> snd arms.(a))))
    names;
  List.iteri
    (fun c (a, b) ->
       let delta = avg (fun (_, d) -> fst (List.nth d c)) in
       let se = sqrt (3. *. avg (fun (_, d) -> snd (List.nth d c) ** 2.)) /. 3. in
       Printf.printf "equal3 %s-%s delta=%.8f se=%.8f\n" names.(a) names.(b) delta se)
    contrasts
;;

(* Hand checks only; no study seed is drawn here. *)
let test () =
  let near a b = Float.abs (a -. b) < 1e-12 in
  let e neg maj mask = { neg; maj; mask } in
  let all = List.init size Fun.id in
  assert (size = 296 && List.length expansion = 288 && fixed = [ 8; 9; 10; 11 ]);
  assert (List.map (fun k -> List.length (subsets k 0)) [ 1; 2; 3 ] = [ 8; 28; 56 ]);
  assert (List.map (List.nth (subsets 3 0)) [ 0; 1; 55 ] = [ 7; 11; 224 ]);
  assert (List.map (List.nth (subsets 2 0)) [ 0; 1; 7 ] = [ 3; 5; 6 ]);
  assert (grammar.(0) = e false false 1 && grammar.(11) = e false false 17);
  assert (grammar.(36) = e false false 7 && grammar.(92) = e false true 7);
  assert (grammar.(148) = e true false 1 && grammar.(295) = e true true 224);
  assert (Array.map Array.length pools = [| 28; 112; 112; 8; 0 |]);
  assert (pools.(0).(0) = 156 && pools.(3) = Array.of_list base);
  (* every expression is balanced; distinct monomials are orthogonal *)
  assert (List.for_all (fun i -> Array.fold_left ( + ) 0 vals.(i) = 0) all);
  let mono = List.filter (fun i -> not grammar.(i).maj) all in
  List.iter
    (fun d ->
       List.iter
         (fun f ->
            let c = corr d f
            and x = grammar.(d)
            and y = grammar.(f) in
            assert (
              if x.mask <> y.mask
              then c = 0
              else if x.neg = y.neg
              then c = 256
              else c = -256))
         mono)
    mono;
  (* maj(0,1,2) against singles, pair 01, triple 012, itself, maj(0,1,3) *)
  assert (
    List.map (corr 92) [ 0; 1; 2; 3; 8; 36; 184; 92; 93; 240; 147 ]
    = [ 128; 128; 128; 0; 0; -128; 128; 256; 128; -256; 0 ]);
  (* null costs and exact fresh net *)
  assert (grade None None = 0. && grade None (Some 5) = -0.01 && grade (Some 0) None = 0.);
  assert (near (grade (Some 0) (Some 8)) (-0.01) && near (grade (Some 0) (Some 0)) 0.29);
  assert (near (grade (Some 0) (Some 148)) (-0.31));
  assert (near (grade (Some 92) (Some 0)) 0.14 && near (grade (Some 92) (Some 184)) 0.14);
  assert (near (grade (Some 92) (Some 36)) (-0.16));
  (* strict threshold, ties in grammar order, base first *)
  let s = Array.make size 0 in
  s.(0) <- 19;
  assert (select s [] = None && select s expansion = None);
  s.(3) <- 20;
  s.(5) <- 20;
  assert (select s [] = Some 3 && select s fixed = Some 3);
  s.(200) <- 25;
  s.(100) <- 25;
  assert (select s [ 200; 100 ] = Some 100 && select s [ 200 ] = Some 200);
  let d = Array.make size 0 in
  d.(0) <- 99;
  d.(50) <- 9;
  d.(20) <- 9;
  d.(9) <- 4;
  assert (screen d = [ 20; 50; 9; 8 ]);
  let overlap = Array.make size 0 in
  (* M(ABC), M(ABD) and ABC: shared signs and a negative correlation
     both hit the boundary. -M(ABC) is the exact opposite. *)
  List.iteri (fun k i -> overlap.(i) <- 12 - (2 * k)) [ 92; 93; 36; 240; 8 ];
  assert (screen overlap = [ 92; 93; 36; 240 ]);
  assert (diverse overlap = [ 92; 8; 9; 10 ]);
  assert (oracle None = [] && oracle (Some 3) = [] && oracle (Some 92) = [ 92 ]);
  for k = 0 to 99 do
    let r = random_four (Random.State.make [| k |]) in
    assert (List.length (List.sort_uniq compare r) = 4 && List.for_all (fun i -> i >= 8) r)
  done;
  print_endline "readiness tests ok"
;;

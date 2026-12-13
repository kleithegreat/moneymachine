(* Project F: what can knowledge of the public generator buy without learning?
   Reuse only S4b development packets. See wiki/research/learned-discovery/. *)
open Readiness

(* Equal mass per stratum, uniform within it. Positive singles already belong
   to Base. Noise has no expression. Preserve grammar order for ties. *)
let eligible =
  let counts = Array.make size 0 in
  Array.iter
    (fun pool -> Array.iter (fun i -> counts.(i) <- Array.length pool) pool)
    pools;
  List.filter_map
    (fun i -> if counts.(i) = 0 then None else Some (i, counts.(i)))
    expansion
;;

(* Rank individual driver probabilities, not the utility of the selected set.
   The likelihood ratio versus noise is 1.3^wins * 0.7^(64-wins). *)
let propose ~weighted scores =
  let key (i, count) =
    let penalty = if weighted then log (float count) else 0. in
    (0.5 *. float scores.(i) *. log (13. /. 7.)) -. penalty
  in
  eligible
  |> List.map (fun item -> fst item, key item)
  |> List.stable_sort (fun (_, a) (_, b) -> Float.compare b a)
  |> take4
  |> List.map fst
;;

let test () =
  (* M(ABC) = (A+B+C-ABC)/2 pointwise, also for the other 55 triples. *)
  Array.iteri
    (fun i e ->
       if e.maj && not e.neg
       then (
         let singles = List.filter (fun j -> e.mask land (1 lsl j) <> 0) base in
         let triple = Array.find_index (fun x -> x = { e with maj = false }) grammar in
         let product = vals.(Option.get triple) in
         Array.iteri
           (fun b value ->
              let sum = List.fold_left (fun s j -> s + vals.(j).(b)) 0 singles in
              assert (2 * value = sum - product.(b)))
           vals.(i)))
    grammar;
  assert (List.length eligible = 252);
  let s = Array.make size 0 in
  s.(8) <- 64;
  s.(156) <- 20;
  s.(36) <- 24;
  (* A negative pair has four times a signed triple's prior mass.
     Two extra matches cannot offset this, but three can. *)
  assert (List.hd (screen s) = 8);
  assert (List.hd (propose ~weighted:false s) = 36);
  assert (List.hd (propose ~weighted:true s) = 156);
  s.(36) <- 26;
  assert (List.hd (propose ~weighted:true s) = 36);
  print_endline "discovery probe checks passed"
;;

let summarize stratum name =
  let rows =
    Array.init n (fun index ->
      let driver, scores, selection, _ = development stratum index in
      let net additions = grade driver (select selection additions) in
      let a = net (screen scores)
      and b = net (propose ~weighted:false scores)
      and c = net (propose ~weighted:true scores) in
      a, b, c)
  in
  let mean f = Array.fold_left (fun sum r -> sum +. f r) 0. rows /. float n in
  let delta (a, _, c) = c -. a in
  let gain = mean delta in
  let variance = mean (fun r -> (delta r -. gain) ** 2.) /. float (n - 1) in
  Printf.printf
    "%s screen=%.8f support=%.8f posterior=%.8f posterior-screen=%.8f se=%.8f\n"
    name
    (mean (fun (a, _, _) -> a))
    (mean (fun (_, b, _) -> b))
    (mean (fun (_, _, c) -> c))
    gain
    (sqrt variance);
  gain, variance
;;

let run () =
  Printf.printf "S4b development seed=80401 packets per stratum=%d\n" n;
  let results = Array.mapi summarize strata in
  let report k =
    let sum f = Array.fold_left (fun acc r -> acc +. f r) 0. (Array.sub results 0 k) in
    Printf.printf
      "equal%d posterior-screen=%.8f se=%.8f\n"
      k
      (sum fst /. float k)
      (sqrt (sum snd) /. float k)
  in
  report 3;
  report 5
;;

let () =
  match Sys.argv with
  | [| _ |] -> run ()
  | [| _; "--test" |] -> test ()
  | _ -> failwith "usage: discovery-probe [--test]"
;;

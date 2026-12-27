(* Determinism and bounded growth of the 13F modules on synthetic workloads (task 21E). Only promises the .mli files
   make are asserted: repeat runs agree; Thirteenf_family.build ignores input order and families_at sorts by CIK;
   Thirteenf_gates.evaluate ignores order within a window; Thirteenf_pairs' exclusions are independent of input
   order. Growth checks guard workloads that scale near-linearly today (families_at and label_lookup at one
   instant are promised one pass over the facts): 4x the size must take under 10x the time, from a size whose
   time is over 50 ms. Quadratic workloads found by the audit are left to thirteenf_perf_bench. *)

open Support
module W = Thirteenf_perf_workloads
module Gen = Thirteenf_perf_gen

let digest name n = (W.measure (W.find name) n).digest

let () =
  List.iter
    (fun (name, n) ->
       expect
         (Printf.sprintf "%s n=%d: repeat run identical" name n)
         (digest name n = digest name n))
    [ "pairs_spread", 2000
    ; "pairs_pair", 2000
    ; "family_families_at", 2000
    ; "family_duplicate_portfolios", 1000
    ; "reconcile_spread", 200
    ; "gates_evaluate", 2000
    ]
;;

let () =
  List.iter
    (fun (perm, n) ->
       let w = W.find perm in
       let base = Option.get w.perm_of in
       expect
         (Printf.sprintf "%s n=%d: same output as %s" perm n base)
         (digest perm n = digest base n))
    [ "family_families_at_perm", 2000; "gates_evaluate_perm", 2000 ];
  (* The ?family_changes fast path must give the per-instant path's output. *)
  List.iter
    (fun (fast, slow, n) ->
       expect
         (Printf.sprintf "%s n=%d: same output as %s" fast n slow)
         (digest fast n = digest slow n))
    [ "pairs_hot_minimal_increase", "pairs_hot_minimal_increase_slow", 500
    ; "pairs_graph_lookup", "pairs_graph_lookup_slow", 2000
    ];
  let i = W.pairs_spread_input 4000 in
  let shuffled =
    { Gen.disclosures = Gen.shuffle 11 i.disclosures; labels = Gen.shuffle 12 i.labels }
  in
  let a = Gen.exclusion_lines (Gen.pairs_build i)
  and b = Gen.exclusion_lines (Gen.pairs_build shuffled) in
  expect "pairs exclusions: some to compare" (List.length a > 100);
  expect "pairs exclusions: independent of input order" (a = b)
;;

(* 4x the size under 10x the time. The base size doubles (at most three times) until its run passes 50 ms, so a
   faster machine still compares sizes above timer noise; one re-measurement of both sizes, keeping the faster,
   absorbs a noisy run. *)
let growth name n =
  let t m = (W.measure (W.find name) m).seconds in
  let rec base n k =
    let t1 = t n in
    if t1 > 0.05 || k = 0 then n, t1 else base (2 * n) (k - 1)
  in
  let n, t1 = base n 3 in
  let t4 = t (4 * n) in
  let t1, t4 = if t4 < 10. *. t1 then t1, t4 else min t1 (t n), min t4 (t (4 * n)) in
  Printf.printf
    "growth %s: n=%d %.3f s, n=%d %.3f s (x%.2f)\n%!"
    name
    n
    t1
    (4 * n)
    t4
    (t4 /. t1);
  expect (Printf.sprintf "%s: 1x run over 50 ms" name) (t1 > 0.05);
  expect (Printf.sprintf "%s: 4x size under 10x time" name) (t4 < 10. *. t1)
;;

let () =
  growth "pairs_spread" 16000;
  growth "pairs_hot_minimal_increase" 32000;
  growth "family_families_at" 16000;
  growth "family_label_lookup_one_instant" 16000;
  growth "gates_evaluate" 8000;
  finish ()
;;

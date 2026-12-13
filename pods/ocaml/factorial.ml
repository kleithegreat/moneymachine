(* S1: cross the entry decision with the ranking decision. No model calls, no
   data. Calibration's generator, keys, candidates, cost, rounds, noise twins
   and zero-cost abstention are reused unchanged.
   - Fresh markets 2000..3999 per family (seeds 6000..11999); the old run used
     markets 0..1999 (seeds 0..5999).
   - Entry e in {raw, adjusted}: enter iff the largest training score under e
     is > 0, else abstain. One mask per rule, shared by both ranks.
   - Rank r in {raw, adjusted}: given entry, take the highest score under r even
     if all are negative. First label in seeded order breaks ties, as in
     Calibration.select. (raw, raw) and (adjusted, adjusted) are the old leader
     and penalized policies. Every market is retained in all four cells. *)

module C = Calibration

let fresh_first = C.markets_per_family
let rules = [| "raw"; "adjusted" |]
let cell_name c = "entry_" ^ rules.(c / 2) ^ "__rank_" ^ rules.(c mod 2)

(* (name, a, b): paired difference cell a minus cell b; cell = 2 * entry + rank. *)
let contrasts =
  [ "rank_at_raw_entry", 1, 0
  ; "rank_at_adjusted_entry", 3, 2
  ; "entry_at_raw_rank", 2, 0
  ; "entry_at_adjusted_rank", 3, 1
  ; "diagonal_penalized_minus_leader", 3, 0
  ]
;;

let diagonal = 4

type stat =
  { mutable n : int
  ; mutable mean : float
  ; mutable m2 : float
  }

let stat () = { n = 0; mean = 0.; m2 = 0. }

(* Welford, in the same update order as Calibration.summarize. *)
let add s x =
  s.n <- s.n + 1;
  let d = x -. s.mean in
  s.mean <- s.mean +. (d /. Float.of_int s.n);
  s.m2 <- s.m2 +. (d *. (x -. s.mean))
;;

let sd s = if s.n > 1 then sqrt (s.m2 /. Float.of_int (s.n - 1)) else Float.nan
let se s = sd s /. sqrt (Float.of_int s.n)

(* Calibration.select without the zero floor: first label on ties. *)
let argmax a =
  let k = ref 0 in
  for i = 1 to Array.length a - 1 do
    if a.(i) > a.(!k) then k := i
  done;
  !k
;;

let scores (ws : C.workspace) rule = if rule = 0 then ws.C.scores else ws.C.adjusted

let choices (ws : C.workspace) =
  let enter = Array.init 2 (fun e -> (scores ws e).(argmax (scores ws e)) > 0.) in
  let pick = Array.init 2 (fun r -> ws.C.ids.(argmax (scores ws r))) in
  Array.init 4 (fun c -> if enter.(c / 2) then pick.(c mod 2) else C.abstain)
;;

type acc =
  { markets : int
  ; cover : int array
  ; net : stat array
  ; noise : stat array
  ; dnet : stat array
  ; dnoise : stat array
  ; one_abstained : int array
  ; different_active : int array
  ; mutable mismatch : int (* diagonal cells differ from ws.leader/penalized *)
  ; mutable adjusted_only : int (* adjusted entry without raw entry *)
  }

let run ~first ~markets index =
  let family = C.families.(index) in
  let ws = C.make_workspace () in
  let k = List.length contrasts in
  let stats n = Array.init n (fun _ -> stat ()) in
  let a =
    { markets
    ; cover = Array.make 4 0
    ; net = stats 4
    ; noise = stats 4
    ; dnet = stats k
    ; dnoise = stats k
    ; one_abstained = Array.make k 0
    ; different_active = Array.make k 0
    ; mismatch = 0
    ; adjusted_only = 0
    }
  in
  for market = first to first + markets - 1 do
    let seed = C.seed ~index market in
    C.train ws family seed;
    C.score ws family seed;
    let ch = choices ws in
    if ch.(0) <> ws.C.leader || ch.(3) <> ws.C.penalized then a.mismatch <- a.mismatch + 1;
    if ch.(2) <> C.abstain && ch.(0) = C.abstain
    then a.adjusted_only <- a.adjusted_only + 1;
    let f = Array.map (C.realized ws.C.fresh) ch
    and t = Array.map (C.realized ws.C.twin) ch in
    for c = 0 to 3 do
      if ch.(c) <> C.abstain then a.cover.(c) <- a.cover.(c) + 1;
      add a.net.(c) f.(c);
      add a.noise.(c) t.(c)
    done;
    List.iteri
      (fun i (_, x, y) ->
         add a.dnet.(i) (f.(x) -. f.(y));
         add a.dnoise.(i) (t.(x) -. t.(y));
         if ch.(x) <> ch.(y)
         then
           if ch.(x) = C.abstain || ch.(y) = C.abstain
           then a.one_abstained.(i) <- a.one_abstained.(i) + 1
           else a.different_active.(i) <- a.different_active.(i) + 1)
      contrasts
  done;
  a
;;

let coverage a c = Float.of_int a.cover.(c) /. Float.of_int a.markets

let stat_json s : Yojson.Safe.t =
  `Assoc [ "mean", C.number s.mean; "sample_sd", C.number (sd s); "se", C.number (se s) ]
;;

let family_json index a : Yojson.Safe.t =
  let cell c =
    `Assoc
      [ "cell", `String (cell_name c)
      ; "coverage", C.number (coverage a c)
      ; "fresh_net", stat_json a.net.(c)
      ; "twin_net", stat_json a.noise.(c)
      ]
  and contrast i (name, x, y) =
    `Assoc
      [ "contrast", `String name
      ; "difference", `String (cell_name x ^ " - " ^ cell_name y)
      ; "fresh", stat_json a.dnet.(i)
      ; "twin", stat_json a.dnoise.(i)
      ; "one_abstained", `Int a.one_abstained.(i)
      ; "different_active_picks", `Int a.different_active.(i)
      ]
  in
  `Assoc
    [ "family", `String (C.name C.families.(index))
    ; "markets", `Int a.markets
    ; "cells", `List (List.init 4 cell)
    ; "paired", `List (List.mapi contrast contrasts)
    ; "diagonal_mismatches", `Int a.mismatch
    ; "adjusted_only_entries", `Int a.adjusted_only
    ]
;;

let design : Yojson.Safe.t =
  `Assoc
    [ "kind", `String "S1 synthetic entry x rank factorial; no model calls; no data"
    ; "generator", `String "Calibration unchanged (keys, candidates, rounds, twins)"
    ; "markets", `String "2000..3999 per family; seed = 3 * market + family_index"
    ; "cost_per_round", `Float C.cost
    ; "entry", `String "enter iff max score under entry rule > 0; else abstain, net 0"
    ; "rank", `String "argmax under rank rule given entry, even if negative"
    ; "ties", `String "first label in seeded label order"
    ; "uncertainty", `String "sample SD over markets; SE = SD / sqrt(markets)"
    ]
;;

let report () : Yojson.Safe.t =
  let fam i = family_json i (run ~first:fresh_first ~markets:C.markets_per_family i) in
  `Assoc [ "design", design; "families", `List (List.init (Array.length C.families) fam) ]
;;

(* Published old calibration (wiki/research/agenda.md), by family index: paired
   mean, paired SD, one abstained, different active picks. *)
let published =
  [| -0.05733, 0.07990, 65, 656; 0.00465, 0.01198, 962, 61; -0.00010, 0.04893, 43, 93 |]
;;

let test () =
  let failures = ref 0 in
  let check name ok =
    if not ok
    then (
      incr failures;
      Printf.printf "FAIL %s\n" name)
  in
  let close ?(tol = 1e-12) x y = Float.abs (x -. y) <= tol in
  let control name ids raw adjusted expected =
    let ws = C.make_workspace () in
    Array.blit ids 0 ws.C.ids 0 4;
    Array.blit raw 0 ws.C.scores 0 4;
    Array.blit adjusted 0 ws.C.adjusted 0 4;
    check name (choices ws = expected);
    List.iter
      (fun s ->
         let k = argmax s in
         check (name ^ " select") ((if s.(k) > 0. then k else C.abstain) = C.select s))
      [ raw; adjusted ]
  in
  let x = C.abstain in
  control
    "negative ranking"
    [| 2; 0; 3; 1 |]
    [| 0.3; 0.1; -0.2; 0.2 |]
    [| -0.1; -0.05; -0.4; -0.3 |]
    [| 2; 0; x; x |];
  control
    "ties"
    [| 3; 1; 0; 2 |]
    [| 0.2; 0.2; 0.1; 0.2 |]
    [| 0.; 0.1; 0.1; -0.1 |]
    [| 3; 1; 3; 1 |];
  control
    "zero abstains"
    [| 0; 1; 2; 3 |]
    [| 0.; -0.1; -0.2; -0.3 |]
    [| -0.1; -0.2; -0.3; -0.4 |]
    [| x; x; x; x |];
  check "abstain realizes zero" (C.realized [| 1.; 1.; 1.; 1. |] x = 0.);
  check
    "fresh seeds disjoint"
    (C.seed ~index:0 fresh_first > C.seed ~index:2 (C.markets_per_family - 1));
  Array.iteri
    (fun i (mean, psd, abst, active) ->
       let n = C.name C.families.(i) ^ " " in
       let s = C.summarize i
       and a = run ~first:0 ~markets:C.markets_per_family i in
       let m = Float.of_int a.markets in
       let d = a.dnet.(diagonal)
       and t = a.dnoise.(diagonal) in
       let dis = a.one_abstained.(diagonal) + a.different_active.(diagonal) in
       let open C in
       check (n ^ "per-market diagonal") (a.mismatch = 0);
       check (n ^ "adjusted entry implies raw") (a.adjusted_only = 0);
       check
         (n ^ "coverage")
         (close s.leader_coverage (coverage a 0)
          && close s.penalized_coverage (coverage a 3));
       check (n ^ "disagreement") (close s.disagreement (Float.of_int dis /. m));
       check
         (n ^ "fresh")
         (close s.leader_fresh a.net.(0).mean && close s.penalized_fresh a.net.(3).mean);
       check
         (n ^ "twin")
         (close s.leader_twin a.noise.(0).mean && close s.penalized_twin a.noise.(3).mean);
       check (n ^ "paired") (close s.diff_mean d.mean && close s.diff_sd (sd d));
       check
         (n ^ "twin paired")
         (close s.twin_diff_mean t.mean && close s.twin_diff_sd (sd t));
       check
         (n ^ "published")
         (close ~tol:5.000001e-6 mean d.mean
          && close ~tol:5.000001e-6 psd (sd d)
          && a.one_abstained.(diagonal) = abst
          && a.different_active.(diagonal) = active);
       if s.family = Null
       then
         check
           (n ^ "twin equals fresh")
           (Array.for_all2 (fun p q -> p.mean = q.mean && p.m2 = q.m2) a.net a.noise
            && Array.for_all2 (fun p q -> p.mean = q.mean) a.dnet a.dnoise))
    published;
  !failures
;;

let () =
  match List.tl (Array.to_list Sys.argv) with
  | [] -> print_endline (Yojson.Safe.to_string (report ()))
  | [ "--test" ] -> if test () = 0 then print_endline "ok" else exit 1
  | _ ->
    prerr_endline "usage: factorial [--test]";
    exit 2
;;

(* Unscreened synthetic calibration of the selector v2 policy pair. No model
   calls, no data. Design frozen on 2026-12-11 before drawing any sample:

   - Families single, majority and null in v2's index order, seeds interleaved
     as in v2 (seed = 3 * market + index), 2000 markets per family. Every
     generated market is retained; nothing is screened.
   - Seed keys [namespace; seed; phase] and [namespace; seed; order_stream]
     with namespace 20261212. v2 used [20261211; seed; phase] and [99; seed],
     so no key is shared with v2.
   - v2's generator and four fixed candidates X, Y, Z, vote(X,Y,Z); unit
     positions; cost 0.01 per round; 96 training rounds; 4096 fresh rounds
     each paired with a twin that replaces the return by its independent noise.
   - Both policies may abstain at zero cost with score zero: abstain unless the
     best score is > 0. Leader scores by training Sharpe; penalized scores by
     Sharpe - sqrt(inputs / 96). Seeded label shuffle; first label breaks ties.
   - [train] sees only phase-0 rows. Fresh rows and twins are drawn by [score]
     alone, after the decision is fixed. *)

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

let namespace = 20261212
let markets_per_family = 2000
let training_rounds = 96
let fresh_rounds = 4096
let cost = 0.01
let candidates = [| "X"; "Y"; "Z"; "vote(X,Y,Z)" |]
let inputs = [| 1.; 1.; 1.; 3. |]
let abstain = -1
let training_phase = 0
let fresh_phase = 1
let order_stream = 2
let minimum_effect = 0.01
let z_alpha = 1.959963984540054 (* two-sided 5% *)
let z_power = 0.8416212335729143 (* 80% *)
let seed ~index market = (3 * market) + index

(* Sums over rounds of position * return and position * noise, by candidate. *)
type sums =
  { totals : int array
  ; twins : int array
  }

type workspace =
  { sums : sums
  ; ids : int array (* label position -> candidate id *)
  ; scores : float array (* by label position *)
  ; adjusted : float array (* by label position *)
  ; fresh : float array (* mean net per round, by candidate id *)
  ; twin : float array (* mean net per round on paired noise, by candidate id *)
  ; mutable leader : int (* candidate id or [abstain] *)
  ; mutable penalized : int
  }

let make_workspace () =
  { sums = { totals = Array.make 4 0; twins = Array.make 4 0 }
  ; ids = Array.init 4 Fun.id
  ; scores = Array.make 4 0.
  ; adjusted = Array.make 4 0.
  ; fresh = Array.make 4 0.
  ; twin = Array.make 4 0.
  ; leader = abstain
  ; penalized = abstain
  }
;;

let[@inline] sign rng = if Random.State.bool rng then 1 else -1

(* Same per-round draw order as v2. Local int refs stay unboxed: the round loop
   allocates nothing. *)
let draw_rounds family seed phase n s =
  let rng = Random.State.make [| namespace; seed; phase |] in
  let t0 = ref 0
  and t1 = ref 0
  and t2 = ref 0
  and t3 = ref 0 in
  let w0 = ref 0
  and w1 = ref 0
  and w2 = ref 0
  and w3 = ref 0 in
  for _ = 1 to n do
    let a = sign rng in
    let b = sign rng in
    let c = sign rng in
    let v = Int.compare (a + b + c) 0 in
    let noise = sign rng in
    let y =
      if Random.State.int rng 10 >= 3
      then noise
      else (
        match family with
        | Single -> a
        | Majority -> v
        | Null -> noise)
    in
    t0 := !t0 + (a * y);
    t1 := !t1 + (b * y);
    t2 := !t2 + (c * y);
    t3 := !t3 + (v * y);
    w0 := !w0 + (a * noise);
    w1 := !w1 + (b * noise);
    w2 := !w2 + (c * noise);
    w3 := !w3 + (v * noise)
  done;
  s.totals.(0) <- !t0;
  s.totals.(1) <- !t1;
  s.totals.(2) <- !t2;
  s.totals.(3) <- !t3;
  s.twins.(0) <- !w0;
  s.twins.(1) <- !w1;
  s.twins.(2) <- !w2;
  s.twins.(3) <- !w3
;;

let shuffle ids seed =
  let rng = Random.State.make [| namespace; seed; order_stream |] in
  for i = 0 to 3 do
    ids.(i) <- i
  done;
  for i = 3 downto 1 do
    let j = Random.State.int rng (i + 1) in
    let old = ids.(i) in
    ids.(i) <- ids.(j);
    ids.(j) <- old
  done
;;

let sharpe mean =
  let gross = mean +. cost in
  mean /. sqrt (1. -. (gross *. gross))
;;

(* Label position of the best score, first label on ties; abstain unless > 0. *)
let select scores =
  let k = ref 0 in
  for i = 1 to Array.length scores - 1 do
    if scores.(i) > scores.(!k) then k := i
  done;
  if scores.(!k) > 0. then !k else abstain
;;

type drawer = family -> int -> int -> int -> sums -> unit

let train ?(draw : drawer = draw_rounds) ws family seed =
  draw family seed training_phase training_rounds ws.sums;
  shuffle ws.ids seed;
  let n = Float.of_int training_rounds in
  for k = 0 to 3 do
    let id = ws.ids.(k) in
    let s = sharpe ((Float.of_int ws.sums.totals.(id) /. n) -. cost) in
    ws.scores.(k) <- s;
    ws.adjusted.(k) <- s -. sqrt (inputs.(id) /. n)
  done;
  let pick k = if k = abstain then abstain else ws.ids.(k) in
  ws.leader <- pick (select ws.scores);
  ws.penalized <- pick (select ws.adjusted)
;;

let score ws family seed =
  draw_rounds family seed fresh_phase fresh_rounds ws.sums;
  let n = Float.of_int fresh_rounds in
  for id = 0 to 3 do
    ws.fresh.(id) <- (Float.of_int ws.sums.totals.(id) /. n) -. cost;
    ws.twin.(id) <- (Float.of_int ws.sums.twins.(id) /. n) -. cost
  done
;;

let realized means choice = if choice = abstain then 0. else means.(choice)

type summary =
  { family : family
  ; markets : int
  ; leader_coverage : float
  ; penalized_coverage : float
  ; disagreement : float
  ; leader_fresh : float
  ; penalized_fresh : float
  ; leader_twin : float
  ; penalized_twin : float
  ; diff_mean : float (* penalized - leader, fresh *)
  ; diff_sd : float
  ; twin_diff_mean : float
  ; twin_diff_sd : float
  ; markets_needed : int option
  }

(* Normal approximation for a paired mean difference of [minimum_effect]. *)
let markets_needed sd =
  if Float.is_finite sd && sd > 0.
  then (
    let n = ((z_alpha +. z_power) *. sd /. minimum_effect) ** 2. in
    Some (int_of_float (Float.ceil n)))
  else None
;;

let summarize ?(markets = markets_per_family) index =
  let family = families.(index) in
  let ws = make_workspace () in
  let lc = ref 0
  and pc = ref 0
  and dis = ref 0 in
  let lf = ref 0.
  and pf = ref 0.
  and lt = ref 0.
  and pt = ref 0. in
  let dm = ref 0.
  and dq = ref 0.
  and tm = ref 0.
  and tq = ref 0. in
  for market = 0 to markets - 1 do
    let seed = seed ~index market in
    train ws family seed;
    score ws family seed;
    if ws.leader <> abstain then incr lc;
    if ws.penalized <> abstain then incr pc;
    if ws.leader <> ws.penalized then incr dis;
    let l = realized ws.fresh ws.leader
    and p = realized ws.fresh ws.penalized
    and l' = realized ws.twin ws.leader
    and p' = realized ws.twin ws.penalized in
    lf := !lf +. l;
    pf := !pf +. p;
    lt := !lt +. l';
    pt := !pt +. p';
    (* Welford *)
    let k = Float.of_int (market + 1) in
    let d = p -. l in
    let delta = d -. !dm in
    dm := !dm +. (delta /. k);
    dq := !dq +. (delta *. (d -. !dm));
    let d' = p' -. l' in
    let delta' = d' -. !tm in
    tm := !tm +. (delta' /. k);
    tq := !tq +. (delta' *. (d' -. !tm))
  done;
  let m = Float.of_int markets in
  let sd q = if markets > 1 then sqrt (q /. (m -. 1.)) else Float.nan in
  let diff_sd = sd !dq in
  { family
  ; markets
  ; leader_coverage = Float.of_int !lc /. m
  ; penalized_coverage = Float.of_int !pc /. m
  ; disagreement = Float.of_int !dis /. m
  ; leader_fresh = !lf /. m
  ; penalized_fresh = !pf /. m
  ; leader_twin = !lt /. m
  ; penalized_twin = !pt /. m
  ; diff_mean = !dm
  ; diff_sd
  ; twin_diff_mean = !tm
  ; twin_diff_sd = sd !tq
  ; markets_needed = markets_needed diff_sd
  }
;;

(* Mean fresh and twin net returns by candidate id, without any selection. *)
let candidate_means ~markets index =
  let family = families.(index) in
  let ws = make_workspace () in
  let fresh = Array.make 4 0.
  and twin = Array.make 4 0. in
  for market = 0 to markets - 1 do
    score ws family (seed ~index market);
    for id = 0 to 3 do
      fresh.(id) <- fresh.(id) +. ws.fresh.(id);
      twin.(id) <- twin.(id) +. ws.twin.(id)
    done
  done;
  let m = Float.of_int markets in
  Array.map (fun x -> x /. m) fresh, Array.map (fun x -> x /. m) twin
;;

let number x = if Float.is_finite x then `Float x else `Null
let pair l p = `Assoc [ "leader", number l; "penalized", number p ]

let summary_json s : Yojson.Safe.t =
  `Assoc
    [ "family", `String (name s.family)
    ; "markets", `Int s.markets
    ; "coverage", pair s.leader_coverage s.penalized_coverage
    ; "training_selector_disagreement", number s.disagreement
    ; "fresh_mean_net", pair s.leader_fresh s.penalized_fresh
    ; "twin_mean_net", pair s.leader_twin s.penalized_twin
    ; ( "paired_difference_penalized_minus_leader"
      , `Assoc
          [ "fresh", `Assoc [ "mean", number s.diff_mean; "sample_sd", number s.diff_sd ]
          ; ( "twin"
            , `Assoc
                [ "mean", number s.twin_diff_mean; "sample_sd", number s.twin_diff_sd ] )
          ] )
    ; ( "planning_markets_for_0.01_paired_gain"
      , match s.markets_needed with
        | Some n -> `Int n
        | None -> `Null )
    ]
;;

let design_json : Yojson.Safe.t =
  `Assoc
    [ "kind", `String "synthetic unscreened calibration; no model calls; no data"
    ; "families", `List (Array.to_list (Array.map (fun f -> `String (name f)) families))
    ; "markets_per_family", `Int markets_per_family
    ; "seed", `String "3 * market + family_index"
    ; ( "rng_keys"
      , `String
          "[20261212; seed; 0|1] for training|fresh rows, [20261212; seed; 2] for label \
           order; v2 used [20261211; seed; phase] and [99; seed]" )
    ; "candidates", `List (Array.to_list (Array.map (fun c -> `String c) candidates))
    ; "cost_per_round", `Float cost
    ; "training_rounds", `Int training_rounds
    ; "fresh_rounds", `Int fresh_rounds
    ; "twin", `String "same fresh rows with the return replaced by its noise"
    ; "abstain", `String "zero cost, zero score, zero return; chosen when best score <= 0"
    ; "leader", `String "training Sharpe mean / sqrt(1 - gross^2)"
    ; "penalized", `String "training Sharpe - sqrt(inputs / 96)"
    ; "screening", `String "none; all markets retained"
    ; "returns", `String "per-round mean net of cost per market, averaged over markets"
    ; ( "planning_heuristic"
      , `String
          "ceil(((z_0.975 + z_0.8) * paired_sd / 0.01)^2) independent markets; normal \
           approximation for resolving a 0.01 paired gain at two-sided 5% with 80% \
           power. A planning heuristic, not a power analysis of any model." )
    ]
;;

let report () : Yojson.Safe.t =
  `Assoc
    [ "design", design_json
    ; ( "families"
      , `List (List.init (Array.length families) (fun i -> summary_json (summarize i))) )
    ]
;;

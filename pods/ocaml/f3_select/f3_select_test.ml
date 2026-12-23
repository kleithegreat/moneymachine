(* Synthetic tests for the F3 selectors. No fixture is market data. *)

open F3_select
module G = F3_guard

let checks = ref 0

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  incr checks
;;

let expect_s name got want =
  if got <> want then failwith (Printf.sprintf "FAIL %s: got %s want %s" name got want);
  incr checks
;;

let ok = function
  | Ok x -> x
  | Error _ -> failwith "FAIL unexpected Error"
;;

let make
      ?(name = "t")
      ?(rule = Opposing_signs)
      ?(pairs = 1)
      ?(infeasible = Substitute)
      ?(abstention = Always_trade)
      ?(leg_usd = 20_000.)
      ?max_participation
      ?(frozen = true)
      ()
  =
  contract ~name ~rule ~pairs ~infeasible ~abstention ~leg_usd ~max_participation ~frozen
;;

let market ?(price = 100.) ?(dollar_adv = 1e9) ?(buy = Allowed) ?(sell_short = Allowed) u =
  { m_underlying = u; price; dollar_adv; buy; sell_short }
;;

(* One +2 fund on $1B ADV with [naive], [structural] and radius [j], all in
   units of ADV: A = 50 j ADV, r_late from the naive score, the rest as flow. *)
let leg ?(j = 0.001) u ~naive ~structural =
  let adv = 1e9 in
  let a0 = 50. *. j *. adv in
  let r_late = naive *. adv /. (2. *. a0) in
  let df = (structural -. naive) *. adv /. 2. in
  F3_stress.synthetic
    ~underlying:u
    ~adv
    ~r_a:0.
    ~r_late
    ~innov:[ u ^ "2", { F3_reset.dm = 0.; df; dk = 0. } ]
    [ { F3_reset.ticker = u ^ "2"; lev = 2.; a0; beta0 = 2. } ]
;;

let run c names scores = decide c (List.map market names) scores
let legs_of xs = List.map (fun (u, naive, structural) -> leg u ~naive ~structural) xs
let decide_xs c xs = run c (List.map (fun (u, _, _) -> u) xs) (legs_of xs)

let test_contract () =
  let bad r =
    match r with
    | Ok _ -> false
    | Error _ -> true
  in
  expect "blank name" (bad (make ~name:" " ()));
  expect "no pairs" (bad (make ~pairs:0 ()));
  expect "nan size" (bad (make ~leg_usd:nan ()));
  expect "negative limit" (bad (make ~max_participation:(-0.1) ()));
  expect "valid" (not (bad (make ())))
;;

(* A rank reversal is not executable disagreement; executable disagreement
   needs different positions. *)
let test_rank_is_not_trade () =
  let c = ok (make ()) in
  (* B and C swap ranks, but neither is held. *)
  let xs = [ "A", 0.05, 0.05; "B", 0.02, 0.01; "C", 0.01, 0.02; "D", -0.05, -0.05 ] in
  let d = ok (decide_xs c xs) in
  let q = rank_counts (legs_of xs) in
  expect "unheld names reverse" (q.num = 1 && q.den = 6);
  expect "same positions" (d.disagreement = Same_positions);
  expect "no executable disagreement" (not (executable_disagreement d));
  (* A and B swap inside the long side of a two-pair book. *)
  let c2 = ok (make ~pairs:2 ()) in
  let xs =
    [ "A", 0.05, 0.04
    ; "B", 0.04, 0.05
    ; "C", 0.001, 0.001
    ; "D", -0.05, -0.05
    ; "E", -0.04, -0.04
    ]
  in
  let d = ok (decide_xs c2 xs) in
  expect "held names reverse" ((rank_counts (legs_of xs)).num = 1);
  expect "reversal inside one side is not a trade" (d.disagreement = Same_positions);
  (* The certificate agrees and still sees a surviving reversal nowhere. *)
  (match d.certificate.execution with
   | Not_executable [ Identical_positions ] -> expect "certificate identical" true
   | _ -> expect "certificate identical" false);
  (* The same reversal at the boundary is one. *)
  let d = ok (decide_xs c [ "A", 0.05, 0.03; "B", 0.04, 0.05; "D", -0.05, -0.05 ]) in
  (match d.disagreement with
   | Different { kind = Different_names; differing = [ "A"; "B" ]; differing_pairs = 1 }
     -> expect "boundary reversal trades" true
   | _ -> expect "boundary reversal trades" false);
  expect "and is robust" (robust_disagreement d);
  let unfrozen = ok (make ~frozen:false ()) in
  let d =
    ok (decide_xs unfrozen [ "A", 0.05, 0.03; "B", 0.04, 0.05; "D", -0.05, -0.05 ])
  in
  expect "an unfrozen contract never counts" (not (executable_disagreement d))
;;

(* Section 1.4 table 2 with a third name: a creation flips X's sign. *)
let test_sign_flip () =
  let xs = [ "X", 0.0120, -0.0080; "Y", 0.0100, 0.0100; "Z", -0.0010, -0.0010 ] in
  let d = ok (decide_xs (ok (make ())) xs) in
  expect_s "naive book" (choice_to_string d.naive) "trade L=X S=Z";
  expect_s "structural book" (choice_to_string d.structural) "trade L=Y S=X";
  (match d.disagreement with
   | Different { kind = Opposite_side; differing; differing_pairs = 1 } ->
     expect "three names differ" (differing = [ "X"; "Y"; "Z" ])
   | _ -> expect "opposite side" false);
  let q = sign_counts (legs_of xs) in
  expect "q_sign 1/3" (q.num = 1 && q.den = 3);
  (* Rank_extremes trades even when every score has one sign. *)
  let one_sided = [ "X", 0.03, 0.03; "Y", 0.02, 0.02; "Z", 0.01, 0.01 ] in
  let d = ok (decide_xs (ok (make ())) one_sided) in
  expect_s "no opposing signal" (choice_to_string d.naive) "flat no_opposing_signs";
  let d = ok (decide_xs (ok (make ~rule:Rank_extremes ())) one_sided) in
  expect_s "extremes trade" (choice_to_string d.naive) "trade L=X S=Z"
;;

let test_constraints () =
  let xs = [ "A", 0.05, 0.05; "B", 0.04, 0.04; "D", -0.05, -0.05; "E", -0.03, -0.03 ] in
  let legs = legs_of xs in
  let ms ?(d = Allowed) ?(a = Allowed) () =
    [ market "A" ~buy:a; market "B"; market "D" ~sell_short:d; market "E" ]
  in
  let sub = ok (make ())
  and aside = ok (make ~infeasible:Stand_aside ()) in
  let no = Refused "no borrow" in
  expect_s
    "substitute takes the next short"
    (choice_to_string (ok (decide sub (ms ~d:no ()) legs)).naive)
    "trade L=A S=E";
  expect_s
    "stand aside is flat"
    (choice_to_string (ok (decide aside (ms ~d:no ()) legs)).naive)
    "flat leg_not_executable D";
  expect_s
    "a refused leg that is not chosen changes nothing"
    (choice_to_string
       (ok (decide aside [ market "A"; market "B" ~buy:no; market "D"; market "E" ] legs))
         .naive)
    "trade L=A S=D";
  (match decide sub (ms ~d:(Unknown "no answer") ()) legs with
   | Error [ Unknown_permission { underlying = "D"; side = "sell_short"; _ } ] ->
     expect "unknown borrow holds" true
   | _ -> expect "unknown borrow holds" false);
  let capped = ok (make ~max_participation:1e-6 ()) in
  (match (ok (decide capped (ms ()) legs)).naive with
   | Flat No_opposing_signs -> expect "participation limit binds both books" true
   | _ -> expect "participation limit binds both books" false);
  let d =
    ok (decide sub [ market "A" ~price:333.; market "B"; market "D"; market "E" ] legs)
  in
  expect "whole shares" (d.positions.naive_positions = [ "A", 60; "D", -200 ]);
  let bad ms =
    match decide sub ms legs with
    | Error (Bad_market _ :: _) -> true
    | _ -> false
  in
  expect "missing market" (bad (List.tl (ms ())));
  expect "duplicate market" (bad (market "A" :: ms ()));
  expect
    "an ADV the leg was not scored with"
    (bad (market "A" ~dollar_adv:2e9 :: List.tl (ms ())));
  expect "bad price" (bad (market "A" ~price:0. :: List.tl (ms ())))
;;

let test_ties () =
  let c = ok (make ()) in
  (match decide_xs c [ "A", 0.05, 0.05; "B", 0.05, 0.02; "D", -0.05, -0.05 ] with
   | Error [ Tied { view = Naive; _ } ] -> expect "naive tie holds" true
   | _ -> expect "naive tie holds" false);
  (* A tie away from the boundary does not matter. *)
  expect
    "tie outside the book is ignored"
    (match
       decide_xs
         c
         [ "A", 0.05, 0.05; "B", 0.02, 0.02; "C", 0.02, 0.02; "D", -0.05, -0.05 ]
     with
     | Ok _ -> true
     | Error _ -> false)
;;

let test_abstention () =
  let xs = [ "A", 0.05, 0.05; "B", 0.0495, 0.0495; "D", -0.05, -0.05 ] in
  let always = ok (decide_xs (ok (make ())) xs)
  and flat = ok (decide_xs (ok (make ~abstention:Flat_unless_robust ())) xs) in
  expect "same scores, not robust" ((not always.robust) && not flat.robust);
  expect "always trades the same book" (always.disagreement = Same_positions);
  (match flat.disagreement with
   | Different { kind = Structural_flat; differing_pairs = 1; _ } ->
     expect "abstaining alone creates a position difference" true
   | _ -> expect "abstaining alone creates a position difference" false);
  expect "but never a robust one" (not (robust_disagreement flat));
  expect
    "and it is counted apart"
    (abstention_disagreement flat && not (abstention_disagreement always))
;;

(* {2 Generated checks} *)

let rng = Random.State.make [| 23; 8 |]
let u lo hi = lo +. Random.State.float rng (hi -. lo)
let pick xs = List.nth xs (Random.State.int rng (List.length xs))
let names n = List.init n (fun i -> String.make 1 (Char.chr (65 + i)))

let random_contract () =
  ok
    (make
       ~rule:(pick [ Opposing_signs; Rank_extremes ])
       ~pairs:(1 + Random.State.int rng 2)
       ~infeasible:(pick [ Substitute; Stand_aside ])
       ())
;;

let random_side () = if Random.State.int rng 5 = 0 then Refused "x" else Allowed

(* [required] survives exactly when no point of the box changes the structural
   book: checked at every corner and at every point where two names move
   adversely and the rest stay put. *)
let as_sets = function
  | Trade b ->
    Trade { longs = List.sort compare b.longs; shorts = List.sort compare b.shorts }
  | flat -> flat
;;

let test_required_is_exact () =
  let robust_n = ref 0
  and fragile_n = ref 0
  and flat_robust = ref 0 in
  for _ = 1 to 4000 do
    let us = names (3 + Random.State.int rng 3) in
    let ms =
      List.map (fun n -> market n ~buy:(random_side ()) ~sell_short:(random_side ())) us
    in
    let xs = List.map (fun n -> n, u (-0.01) 0.01, u 0.0001 0.004) us in
    let legs shift =
      List.map
        (fun (n, s, j) -> leg n ~j ~naive:s ~structural:(s +. (0.999999 *. j *. shift n)))
        xs
    in
    let c = random_contract () in
    match decide c ms (legs (fun _ -> 0.)) with
    | Error _ -> ()
    | Ok d ->
      let book shift =
        match decide c ms (legs shift) with
        | Ok d' -> Some (as_sets d'.structural_ranked)
        | Error _ -> None
      in
      let same shift = book shift = Some (as_sets d.structural_ranked) in
      let n = List.length us in
      let corner b =
        let index x = Char.code x.[0] - 65 in
        fun x -> if (b lsr index x) land 1 = 1 then 1. else -1.
      in
      let corners = List.init (1 lsl n) corner in
      let two =
        List.concat_map
          (fun a ->
             List.map (fun b x -> if x = a then -1. else if x = b then 1. else 0.) us)
          us
      in
      let all_same = List.for_all same (corners @ two) in
      let trades =
        match d.structural_ranked with
        | Trade _ -> true
        | Flat _ -> false
      in
      if d.robust
      then (
        if trades then incr robust_n else incr flat_robust;
        expect "robust book is the same over the box" all_same)
      else if trades
      then (
        incr fragile_n;
        expect "a fragile book changes somewhere in the box" (not all_same))
  done;
  expect "both cases exercised" (!robust_n > 200 && !fragile_n > 200 && !flat_robust > 20)
;;

(* The stress certificate reaches the same verdict from the same comparisons. *)
let test_certificate_agrees () =
  for _ = 1 to 2000 do
    let us = names 5 in
    let xs = List.map (fun n -> n, u (-0.01) 0.01, u (-0.01) 0.01) us in
    let ms = List.map (fun n -> market n ~sell_short:(random_side ())) us in
    let c = random_contract () in
    let legs =
      List.map (fun (n, a, b) -> leg n ~j:(u 0.0001 0.002) ~naive:a ~structural:b) xs
    in
    match decide c ms legs with
    | Error _ -> ()
    | Ok d ->
      let shuffled = decide c (List.rev ms) (List.rev legs) in
      expect "input order does not matter" (shuffled = Ok d);
      if d.required <> []
      then
        expect
          "certificate = robust disagreement"
          (d.certificate.execution = Executable = robust_disagreement d);
      expect "synthetic stays synthetic" (d.certificate.provenance = Synthetic)
  done
;;

(* Without flows, a robust disagreement needs [zero_flow_reach] above 1%. *)
let test_zero_flow_bound () =
  let differ = ref 0
  and robust = ref 0 in
  for _ = 1 to 20_000 do
    let us = names 7 in
    let wild = Random.State.bool rng in
    let reach = ref 0. in
    let legs =
      List.map
        (fun n ->
           let r_a = if wild then u (-0.5) 0.5 else u (-0.05) 0.05
           and r_late = if wild then u (-0.2) 0.2 else u (-0.01) 0.01 in
           let fund t lev =
             { F3_reset.ticker = n ^ t
             ; lev
             ; a0 = 1e7 *. (10. ** u 0. 2.5)
             ; beta0 = lev *. u 0.997 1.003
             }
           in
           let funds =
             if Random.State.int rng 4 = 0
             then [ fund "b" (-1.) ]
             else [ fund "u" 2.; fund "b" (-1.) ]
           in
           reach := Float.max !reach (zero_flow_reach ~r_a ~r_late funds);
           F3_stress.synthetic
             ~underlying:n
             ~adv:(1e9 *. (10. ** u 0. 1.5))
             ~r_a
             ~r_late
             funds)
        us
    in
    let ms =
      List.map2 (fun n l -> market n ~dollar_adv:(F3_stress.dollar_adv l)) us legs
    in
    match decide (random_contract ()) ms legs with
    | Error _ -> ()
    | Ok d ->
      if executable_disagreement d then incr differ;
      if robust_disagreement d
      then (
        incr robust;
        expect
          "zero-flow reach bounds a robust disagreement"
          (!reach > F3_reset.shock_fraction))
  done;
  expect "bound is not vacuous" (!differ > 100 && !robust > 10)
;;

let test_invariant_within () =
  let xs = [ "A", 0.05, 0.05; "B", 0.04, 0.04; "D", -0.05, -0.05 ] in
  let c = ok (make ())
  and ms = List.map market [ "A"; "B"; "D" ] in
  let within r = invariant_within c ms (legs_of xs) ~radius:(fun _ -> G.exact r) in
  expect "inside" (within 0.0049);
  expect "outside" (not (within 0.0051))
;;

let () =
  test_contract ();
  test_rank_is_not_trade ();
  test_sign_flip ();
  test_constraints ();
  test_ties ();
  test_abstention ();
  test_required_is_exact ();
  test_certificate_agrees ();
  test_zero_flow_bound ();
  test_invariant_within ();
  Printf.printf "f3_select: %d checks passed\n" !checks
;;

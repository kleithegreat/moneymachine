(* Synthetic checks for Ibit_cost: the registered 5.76 bp example, exact identities,
   no double-counted spread, and input validation. Quote marks are constructed here. *)

open Ibit_cost

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let p s =
  match price_of_string s with
  | Ok x -> x
  | Error e -> failwith (price_error_name e)
;;

let mk b a = { bid = p b; ask = p a }
let entry = mk "99.99" "100.01"
let exit_ = mk "100.11" "100.13"

let get = function
  | Ok x -> x
  | Error e -> failwith (cost_error_name e)
;;

let q_eq a b = Q.equal a b
let dec q = to_decimal ~digits:2 q

let test_registered_example () =
  let b = get (round_trip ~entry ~exit:exit_ ~additions:[]) in
  check "touch is exactly 10 bp" (q_eq b.touch (Q.of_int 10));
  check "net is exactly 5.76 bp" (q_eq b.net (Q.of_ints 576 100));
  check "net renders 5.76" (dec b.net = "5.76");
  check "gross midpoint return is 12 bp" (q_eq b.gross_mid (Q.of_int 12));
  check "spread crossed is 2 bp" (q_eq b.spread (Q.of_int 2));
  (* Counterexample: the float formula misses 5.76 by rounding. *)
  let naive = (10000. *. (100.11 -. 100.01) /. 100.00) -. 4.00 -. 0.24 in
  check "naive float formula is not exactly 5.76" (naive <> 5.76);
  (* Mutant: subtracting the spread again from the touch return double-counts it. *)
  let double = Q.sub b.net b.spread in
  check "double-counted spread would give 3.76, not 5.76" (dec double = "3.76");
  check "gross - spread = touch" (q_eq (Q.sub b.gross_mid b.spread) b.touch);
  check
    "touch - 4.00 - 0.24 = net"
    (q_eq (Q.sub (Q.sub b.touch slippage_bp) regulatory_bp) b.net)
;;

let test_additions () =
  let add = [ { label = "verified extra"; bp = Q.of_ints 1 2 } ] in
  let b = get (round_trip ~entry ~exit:exit_ ~additions:add) in
  check "additions subtract once" (q_eq b.net (Q.of_ints 526 100));
  check "additional total recorded" (q_eq b.additional (Q.of_ints 1 2));
  (match
     round_trip ~entry ~exit:exit_ ~additions:[ { label = "rebate"; bp = Q.minus_one } ]
   with
   | Error (Negative_addition "rebate") -> check "negative addition (rebate) refused" true
   | _ -> check "negative addition (rebate) refused" false);
  let t = get (touch_only ~entry ~exit:exit_ ~additions:[]) in
  check "touch-only sensitivity keeps the 0.24 bp sale cost" (dec t.net = "9.76");
  check "touch-only removes only slippage" (q_eq t.slippage Q.zero)
;;

let test_losses () =
  let flat = get (round_trip ~entry ~exit:entry ~additions:[]) in
  check "flat market loses the spread and costs" (dec flat.net = "-6.24");
  check "flat touch is minus the spread" (dec flat.touch = "-2.00")
;;

let test_quotes () =
  let bad m = round_trip ~entry:m ~exit:exit_ ~additions:[] in
  check "locked entry refused" (bad (mk "100.00" "100.00") = Error Bad_entry_quote);
  check "crossed entry refused" (bad (mk "100.02" "100.01") = Error Bad_entry_quote);
  check
    "crossed exit refused"
    (round_trip ~entry ~exit:(mk "100.13" "100.11") ~additions:[] = Error Bad_exit_quote)
;;

let test_prices () =
  check "six decimals exact" (micros (p "38.123456") = 38_123_456);
  check "integer price" (micros (p "40") = 40_000_000);
  let err s = Result.is_error (price_of_string s) in
  check
    "seven decimals refused, not rounded"
    (price_of_string "1.0000001" = Error (Too_precise "1.0000001"));
  check "zero refused" (price_of_string "0.000" = Error (Not_positive "0.000"));
  check "negative refused" (err "-1.00");
  check "bare fraction refused" (err ".50");
  check "exponent refused" (err "1e2");
  check "empty refused" (err "");
  check "$10,000 accepted" (micros (p "10000") = max_micros);
  check "$10,000.000000 accepted" (micros (p "010000.000000") = max_micros);
  check
    "one micro above $10,000 refused"
    (price_of_string "10000.000001" = Error (Too_large "10000.000001"));
  check
    "nine-digit price refused as too large"
    (price_of_string "999999999.99" = Error (Too_large "999999999.99"));
  check
    "ten-digit price refused as too large"
    (price_of_string "1234567890" = Error (Too_large "1234567890"))
;;

(* At the price bound the native-int cost key still equals exact Z arithmetic, in both
   directions; without the bound a $230M difference would wrap around. *)
let test_bound () =
  let lo = "0.000001"
  and lo2 = "0.000002"
  and hi = "10000" in
  let below_hi = "9999.999999" in
  let exact ~(e : mark) ~(x : mark) =
    let z = Z.of_int in
    Q.sub
      (Q.make
         (Z.mul (z 20_000) (Z.sub (z (micros x.bid)) (z (micros e.ask))))
         (Z.add (z (micros e.bid)) (z (micros e.ask))))
      (Q.of_ints 424 100)
  in
  let case name e x =
    let r = get (round_trip ~entry:e ~exit:x ~additions:[]) in
    check
      name
      (Q.equal r.net (exact ~e ~x) && Q.equal (Q.sub r.gross_mid r.spread) r.touch)
  in
  case "widest gain at the bound is exact" (mk lo lo2) (mk below_hi hi);
  case "widest loss at the bound is exact" (mk below_hi hi) (mk lo lo2)
;;

let test_rendering () =
  check "half rounds away from zero" (to_decimal ~digits:2 (Q.of_ints 1 200) = "0.01");
  check "negative half rounds away" (to_decimal ~digits:2 (Q.of_ints (-1) 200) = "-0.01");
  check
    "small renders with leading zero"
    (to_decimal ~digits:3 (Q.of_ints 7 1000) = "0.007");
  check "no negative zero" (to_decimal ~digits:2 (Q.of_ints (-1) 1000) = "0.00")
;;

(* Identities hold exactly on generated penny marks. *)
let test_identities () =
  let rs = Random.State.make [| 516 |] in
  let ok = ref true in
  for _ = 1 to 2000 do
    let cents lo = lo + Random.State.int rs 2000 in
    let b1 = cents 3500 in
    let a1 = b1 + 1 + Random.State.int rs 5 in
    let b2 = cents 3500 in
    let a2 = b2 + 1 + Random.State.int rs 5 in
    let m b a =
      { bid = p (Printf.sprintf "%d.%02d" (b / 100) (b mod 100))
      ; ask = p (Printf.sprintf "%d.%02d" (a / 100) (a mod 100))
      }
    in
    let e = m b1 a1
    and x = m b2 a2 in
    let r = get (round_trip ~entry:e ~exit:x ~additions:[]) in
    let expect =
      Q.sub
        (Q.make (Z.of_int (20_000 * (b2 - a1))) (Z.of_int (b1 + a1)))
        (Q.of_ints 424 100)
    in
    if
      not
        (Q.equal r.net expect
         && Q.equal (Q.sub r.gross_mid r.spread) r.touch
         && Q.gt r.spread Q.zero)
    then ok := false
  done;
  check "exact identities on 2,000 generated round trips" !ok
;;

let () =
  test_registered_example ();
  test_additions ();
  test_losses ();
  test_quotes ();
  test_prices ();
  test_bound ();
  test_rendering ();
  test_identities ();
  if !failures > 0
  then (
    Printf.printf "%d FAIL\n" !failures;
    exit 1)
  else print_endline "all ibit_cost checks passed"
;;

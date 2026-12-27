(* Tests for the scale-aware comparison guard. Synthetic numbers only. *)

open F3_guard

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  Printf.printf "  ok %s\n" name
;;

let i = input

let test_ties () =
  expect "raw: 0.1 + 0.2 > 0.3 in floats" (0.1 +. 0.2 > 0.3);
  expect
    "guarded: 0.1 + 0.2 is not greater than 0.3"
    (not (greater (add (i 0.1) (i 0.2)) (i 0.3)));
  expect
    "guarded: 0.1 + 0.2 - 0.3 is a tie"
    (sign (sub (add (i 0.1) (i 0.2)) (i 0.3)) = Within_guard);
  (* The F3 exact tie in miniature: (0.4 * 0.004 + 0.2 * 0.017) vs 0.005. *)
  let gap = sub (add (mul (i 0.4) (i 0.004)) (mul (i 0.2) (i 0.017))) (i 0.005) in
  expect "guarded: F3 tie shape is within guard" (sign gap = Within_guard);
  expect "exact 0 is within guard" (sign (exact 0.) = Within_guard)
;;

let test_separation () =
  expect "1 > 0.999999 survives" (greater (i 1.) (i 0.999999));
  expect "0.999999 < 1 is negative" (sign (sub (i 0.999999) (i 1.)) = Negative);
  (* The same relative margin passes at every scale: the bound is scale-aware. *)
  List.iter
    (fun s ->
       expect
         (Printf.sprintf "relative margin 1e-9 survives at scale %g" s)
         (greater (i (s *. (1. +. 1e-9))) (i s)))
    [ 1e-12; 1e-3; 1.; 1e9; 1e15 ];
  (* One unit in the last place is never certified. *)
  List.iter
    (fun s ->
       expect
         (Printf.sprintf "one ulp is within guard at scale %g" s)
         (sign (sub (i (Float.succ s)) (i s)) = Within_guard))
    [ 1e-12; 1.; 1e9 ]
;;

(* Rounding of each operation is in the bound, not only input conversion:
   with exact inputs, 1e16 + 1 rounds to 1e16, so (1e16 + 1) - 1e16 - 0.5 is
   -0.5 in floats but +0.5 exactly. The sign must not be certified. *)
let test_operation_rounding () =
  let e = exact in
  let x = sub (sub (add (e 1e16) (e 1.)) (e 1e16)) (e 0.5) in
  expect "raw: absorbed addend gives -0.5" (x.value = -0.5);
  expect "guarded: absorbed addend is not certified negative" (sign x = Within_guard);
  (* (1 + eps)^2 rounds to 1 + 2 eps, dropping +eps^2; the float is -eps^2/2
     below the true value's sign. *)
  let p = Float.succ 1. in
  let eps2 = epsilon_float *. epsilon_float in
  let y =
    sub (sub (mul (e p) (e p)) (e (1. +. (2. *. epsilon_float)))) (e (eps2 /. 2.))
  in
  expect "raw: product rounding gives a negative float" (y.value < 0.);
  expect "guarded: product rounding is not certified negative" (sign y = Within_guard);
  (* fl(1/3) is about 1.85e-17 below 1/3. *)
  let z = sub (sub (div (e 1.) (e 3.)) (e (1. /. 3.))) (e 1e-17) in
  expect "raw: quotient rounding gives a negative float" (z.value < 0.);
  expect "guarded: quotient rounding is not certified negative" (sign z = Within_guard);
  (* 1 / [1 +/- 0.5] lies in [2/3, 2], so 1.2 cannot be ordered against it. *)
  let q = div (e 1.) (with_error ~value:1. ~err:0.5) in
  expect
    "guarded: divisor bound reaches the quotient"
    (sign (sub q (e 1.2)) = Within_guard)
;;

let test_values_unchanged () =
  let a = 1e8
  and b = 2.
  and c = 0.004
  and d = 1e9 in
  let plain = a *. b *. c /. d in
  let g = div (mul (mul (i a) (exact b)) (i c)) (i d) in
  expect "value is bit-identical to plain float code" (Float.equal g.value plain);
  let xs = [ 0.1; 0.2; 0.3; -0.7 ] in
  expect
    "sum folds in List.fold_left order"
    (Float.equal (sum (List.map i xs)).value (List.fold_left ( +. ) 0. xs))
;;

(* Deterministic property check against exact integer arithmetic. Inputs are
   k / 1000; a*b - c*d has the exact numerator i*j - k*l over 10^6, so its true
   sign is known. A guarded sign must never contradict it, and constructed
   exact ties must always be within guard. *)
let test_soundness () =
  let state = ref 0x2545F491 in
  let next () =
    state := ((!state * 1103515245) + 12345) land 0x3FFFFFFF;
    !state
  in
  let pick () = (next () mod 199_999) - 99_999 in
  let dec n = float_of_int n /. 1000. in
  let expr p q r s = sub (mul (i (dec p)) (i (dec q))) (mul (i (dec r)) (i (dec s))) in
  let wrong = ref 0
  and tie_escaped = ref 0
  and decided = ref 0 in
  for _ = 1 to 20_000 do
    let p = pick ()
    and q = pick ()
    and r = pick ()
    and s = pick () in
    let num = (p * q) - (r * s) in
    (match sign (expr p q r s), compare num 0 with
     | Positive, c when c <= 0 -> incr wrong
     | Negative, c when c >= 0 -> incr wrong
     | Within_guard, _ -> ()
     | _ -> incr decided);
    (* Exact tie: (a*b)(c*d) = (a*c)(b*d), scaled into range. *)
    let a = 1 + (abs p mod 300)
    and b = 1 + (abs q mod 300)
    and c = 1 + (abs r mod 300)
    and d = 1 + (abs s mod 300) in
    if sign (expr (a * b) (c * d) (a * c) (b * d)) <> Within_guard then incr tie_escaped
  done;
  expect "no guarded sign contradicts the exact sign" (!wrong = 0);
  expect "every constructed exact tie is within guard" (!tie_escaped = 0);
  expect "the guard still decides most random comparisons" (!decided > 19_000)
;;

(* Lean review (PR 40): when the quotient underflows, |a/b| can exceed the
   rounded |value| by up to eta/2, so propagating with |value| alone could
   understate the bound. Here a = eta and b may be as small as 0.125, so the
   exact quotient may be 8 eta while the rounded one is 0. *)
let test_div_underflow () =
  let eta = Float.succ 0. in
  let q = div (exact eta) (with_error ~value:2. ~err:1.875) in
  expect "underflowed quotient rounds to 0" (q.value = 0.);
  expect
    "underflowed quotient's bound covers the largest consistent quotient (8 eta)"
    (q.value +. q.err >= 8. *. eta);
  let scaled =
    sub (mul q (exact (Float.ldexp 1. 1000))) (exact (3. *. Float.ldexp 1. (-73)))
  in
  expect
    "scaled-up underflowed quotient is not certified negative"
    (sign scaled <> Negative)
;;

(* Numerics audit (PR 39, D5): a sum of rows must not depend on their order.
   sum_exact rounds the exact sum once, so every order gives the same bits. *)
let test_sum_exact () =
  let bits (x : t) = Int64.bits_of_float x.value, Int64.bits_of_float x.err in
  let state = ref 12345 in
  let next bound =
    state := ((!state * 1103515245) + 12345) land 0x3fffffff;
    (!state lsr 7) mod bound
  in
  (* Integers m * 2^k with |m| < 2^20, k <= 35: each float is exact and the
     exact sum of up to 8 fits in an int, so Float.of_int gives the correctly
     rounded (nearest-even) sum to compare against. *)
  let case () =
    List.init
      (1 + next 8)
      (fun _ ->
         let m = next (1 lsl 20) - (1 lsl 19) in
         m lsl next 36)
  in
  let ok_rounded = ref true
  and ok_sound = ref true
  and ok_order = ref true in
  for _ = 1 to 20_000 do
    let ints = case () in
    let xs = List.map (fun n -> exact (float_of_int n)) ints in
    let total = List.fold_left ( + ) 0 ints in
    let r = sum_exact xs in
    if not (Float.equal r.value (float_of_int total)) then ok_rounded := false;
    (* Exact soundness: |total - value| <= err, compared in integers when the
       value is an integer that fits. *)
    let v = r.value in
    if Float.abs v < 4e18
    then (
      let dist = Float.abs (float_of_int (total - int_of_float v)) in
      if dist > r.err then ok_sound := false);
    let rev = sum_exact (List.rev xs) in
    let rot = sum_exact (List.tl xs @ [ List.hd xs ]) in
    if bits rev <> bits r || bits rot <> bits r then ok_order := false
  done;
  expect "sum_exact equals the correctly rounded exact sum (20,000 cases)" !ok_rounded;
  expect "sum_exact's bound contains the exact sum" !ok_sound;
  expect "sum_exact gives identical bits in reversed and rotated order" !ok_order;
  (* The audit's rows: [1e16; 1; -1e16] and [1e16; -1e16; 1] after 1e9. *)
  let rows l = sum_exact (List.map input (1e9 :: l)) in
  let perms =
    [ [ 1e16; 1.; -1e16 ]
    ; [ 1e16; -1e16; 1. ]
    ; [ 1.; 1e16; -1e16 ]
    ; [ 1.; -1e16; 1e16 ]
    ; [ -1e16; 1e16; 1. ]
    ; [ -1e16; 1.; 1e16 ]
    ]
  in
  expect
    "audit rows: every order gives 1e9 + 1 with the same bound"
    (List.for_all (fun l -> bits (rows l) = bits (rows (List.hd perms))) perms
     && Float.equal (rows (List.hd perms)).value (1e9 +. 1.));
  expect
    "plain sum depends on order here (the defect)"
    ((sum (List.map input [ 1e9; 1e16; 1.; -1e16 ])).value
     <> (sum (List.map input [ 1e9; 1e16; -1e16; 1. ])).value);
  expect
    "halfway case rounds once: 1e16 + 1 + 1e-16 = 10000000000000002"
    (Float.equal
       (sum_exact (List.map exact [ 1e16; 1.; 1e-16 ])).value
       10000000000000002.);
  expect
    "empty sum_exact is exact 0"
    (let z = sum_exact [] in
     Float.equal z.value 0. && Float.equal z.err 0.);
  expect
    "input bounds are carried"
    ((sum_exact [ with_error ~value:1. ~err:0.25; with_error ~value:2. ~err:0.5 ]).err
     >= 0.75);
  expect
    "overflowing sum_exact is never certified"
    (sign (sum_exact (List.map exact [ max_float; max_float; -.max_float ]))
     = Within_guard)
;;

let test_away_from_zero () =
  expect "1 is away from zero" (away_from_zero (i 1.));
  expect "exact 0 is not" (not (away_from_zero (exact 0.)));
  expect "a subnormal input is not" (not (away_from_zero (i (Float.succ 0.))));
  expect
    "a value equal to its bound is not"
    (not (away_from_zero (with_error ~value:1. ~err:1.)));
  (* div accepts exactly the divisors away_from_zero accepts. *)
  List.iter
    (fun b ->
       let raises =
         match div (i 1.) b with
         | _ -> false
         | exception Invalid_argument _ -> true
       in
       expect
         (Printf.sprintf "div agrees with away_from_zero at err %g" b.err)
         (raises = not (away_from_zero b)))
    [ i 1.
    ; with_error ~value:1. ~err:(Float.pred 1.)
    ; with_error ~value:1. ~err:1.
    ; i (Float.succ 0.)
    ]
;;

let test_mean () =
  let xs = [ 1e9 +. 0.37; 1e9 -. 0.11; 9.5e8; 1.05e9 ] in
  let m = mean (List.map i xs) in
  expect
    "mean value is sum / n in float order"
    (Float.equal m.value (List.fold_left ( +. ) 0. xs /. 4.));
  expect "mean bound is positive" (m.err > 0.);
  expect
    "mean of an empty list raises"
    (match mean [] with
     | _ -> false
     | exception Invalid_argument _ -> true)
;;

let test_edges () =
  expect "NaN is never positive" (sign (i nan) = Within_guard);
  expect "infinity is never positive" (sign (i infinity) = Within_guard);
  expect
    "division by a value whose bound reaches zero raises"
    (match div (i 1.) (with_error ~value:1e-20 ~err:1e-20) with
     | _ -> false
     | exception Invalid_argument _ -> true);
  expect
    "negative error bound raises"
    (match with_error ~value:1. ~err:(-1.) with
     | _ -> false
     | exception Invalid_argument _ -> true);
  expect "neg keeps the bound" ((neg (i 0.3)).err = (i 0.3).err);
  expect
    "sign codes"
    (List.map sign_code [ Positive; Within_guard; Negative ]
     = [ "positive"; "within_guard"; "negative" ])
;;

let () =
  print_endline "f3_guard: scale-aware comparison guard (synthetic)";
  test_ties ();
  test_separation ();
  test_operation_rounding ();
  test_values_unchanged ();
  test_soundness ();
  test_away_from_zero ();
  test_div_underflow ();
  test_sum_exact ();
  test_mean ();
  test_edges ()
;;

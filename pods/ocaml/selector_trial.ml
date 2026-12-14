(* Selector packet v1 replay (formerly `pods/selector_trial.py`): print only
   training packets until picks have been locked, then grade them.

   The packets and grades are frozen in `audit/context/2026-12-11-selector.md`,
   so every byte depends on CPython 3.13 semantics, mirrored here:
   - `random.Random(str)`: SHA-512 seeding, MT19937 `init_by_array`,
     `getrandbits`, rejection `_randbelow`, `random()` and `shuffle`;
   - `statistics.fmean` (correctly rounded `math.fsum`) and `statistics.pstdev`
     (exact rational variance, correctly rounded square root);
   - `round(x, n)`, `f"{x:.6f}"`, tuple repr and `json.dumps` float repr. *)

let trials = [ 1; 2 ]
let features = 7
let cost = 0.01
let sha256 s = Digestif.SHA256.(to_hex (digest_string s))

(* CPython `random.Random` (Mersenne Twister, version-2 string seeding). *)
module Py_random = struct
  let n = 624
  let m = 397
  let mask = 0xffffffff

  type t =
    { mt : int array
    ; mutable i : int
    }

  let init_genrand s =
    let mt = Array.make n 0 in
    mt.(0) <- s land mask;
    for k = 1 to n - 1 do
      let p = mt.(k - 1) in
      mt.(k) <- ((1812433253 * (p lxor (p lsr 30))) + k) land mask
    done;
    mt
  ;;

  let init_by_array key =
    let mt = init_genrand 19650218 in
    let len = Array.length key in
    let i = ref 1
    and j = ref 0 in
    let wrap () =
      if !i >= n
      then (
        mt.(0) <- mt.(n - 1);
        i := 1)
    in
    for _ = 1 to max n len do
      let p = mt.(!i - 1) in
      mt.(!i) <- ((mt.(!i) lxor (p lxor (p lsr 30) * 1664525)) + key.(!j) + !j) land mask;
      incr i;
      incr j;
      wrap ();
      if !j >= len then j := 0
    done;
    for _ = 1 to n - 1 do
      let p = mt.(!i - 1) in
      mt.(!i) <- ((mt.(!i) lxor (p lxor (p lsr 30) * 1566083941)) - !i) land mask;
      incr i;
      wrap ()
    done;
    mt.(0) <- 0x80000000;
    { mt; i = n }
  ;;

  (* `int.from_bytes(s + sha512(s))` split into 32-bit words, least significant
     first. The seed strings here are non-empty ASCII, so the leading byte is
     non-zero and the word count is the byte count rounded up to whole words. *)
  let of_string s =
    let b = s ^ Digestif.SHA512.(to_raw_string (digest_string s)) in
    let len = String.length b in
    let key =
      Array.init
        ((len + 3) / 4)
        (fun w ->
           let byte k =
             let pos = len - 1 - ((4 * w) + k) in
             if pos < 0 then 0 else Char.code b.[pos]
           in
           byte 0 lor (byte 1 lsl 8) lor (byte 2 lsl 16) lor (byte 3 lsl 24))
    in
    init_by_array key
  ;;

  let twist g =
    let mt = g.mt in
    for k = 0 to n - 1 do
      let y = mt.(k) land 0x80000000 lor (mt.((k + 1) mod n) land 0x7fffffff) in
      let mag = if y land 1 = 0 then 0 else 0x9908b0df in
      mt.(k) <- mt.((k + m) mod n) lxor (y lsr 1) lxor mag
    done;
    g.i <- 0
  ;;

  let uint32 g =
    if g.i >= n then twist g;
    let y = g.mt.(g.i) in
    g.i <- g.i + 1;
    let y = y lxor (y lsr 11) in
    let y = y lxor ((y lsl 7) land 0x9d2c5680) in
    let y = y lxor ((y lsl 15) land 0xefc60000) in
    y lxor (y lsr 18) land mask
  ;;

  (* Only k <= 32 is needed here; CPython then uses one word. *)
  let getrandbits g k = uint32 g lsr (32 - k)

  let below g bound =
    let rec bits v = if v = 0 then 0 else 1 + bits (v lsr 1) in
    let k = bits bound in
    let rec draw () =
      let r = getrandbits g k in
      if r >= bound then draw () else r
    in
    draw ()
  ;;

  let random g =
    let a = uint32 g lsr 5 in
    let b = uint32 g lsr 6 in
    ((float_of_int a *. 67108864.) +. float_of_int b) /. 9007199254740992.
  ;;

  let choice g xs = xs.(below g (Array.length xs))

  let shuffle g xs =
    for i = Array.length xs - 1 downto 1 do
      let j = below g (i + 1) in
      let t = xs.(i) in
      xs.(i) <- xs.(j);
      xs.(j) <- t
    done
  ;;
end

(* CPython `math.fsum` (Shewchuk partials with half-even correction). *)
let fsum xs =
  let p = ref (Array.make 16 0.)
  and n = ref 0 in
  List.iter
    (fun x0 ->
       let x = ref x0
       and i = ref 0 in
       for j = 0 to !n - 1 do
         let y = !p.(j) in
         let x', y' = if Float.abs !x < Float.abs y then y, !x else !x, y in
         let hi = x' +. y' in
         let lo = y' -. (hi -. x') in
         if lo <> 0.
         then (
           !p.(!i) <- lo;
           incr i);
         x := hi
       done;
       n := !i;
       if !x <> 0.
       then (
         if !n = Array.length !p then p := Array.append !p !p;
         !p.(!n) <- !x;
         incr n))
    xs;
  let p = !p in
  if !n = 0
  then 0.
  else (
    let n = ref (!n - 1) in
    let hi = ref p.(!n)
    and lo = ref 0.
    and exact = ref true in
    while !exact && !n > 0 do
      let x = !hi in
      decr n;
      let y = p.(!n) in
      hi := x +. y;
      lo := y -. (!hi -. x);
      if !lo <> 0. then exact := false
    done;
    if !n > 0 && ((!lo < 0. && p.(!n - 1) < 0.) || (!lo > 0. && p.(!n - 1) > 0.))
    then (
      let y = !lo *. 2. in
      let x = !hi +. y in
      if y = x -. !hi then hi := x);
    !hi)
;;

let fmean xs = fsum xs /. float_of_int (List.length xs)

(* `statistics._float_sqrt_of_frac`: sqrt(num/den) correctly rounded, via a
   109-bit round-to-odd integer square root. *)
let float_sqrt_of_frac num den =
  let rto n m =
    let a = Z.sqrt (Z.div n m) in
    if Z.equal (Z.mul (Z.mul a a) m) n then a else Z.logor a Z.one
  in
  let q = (Z.numbits num - Z.numbits den - 109) asr 1 in
  if q >= 0
  then Z.to_float (Z.shift_left (rto num (Z.shift_left den (2 * q))) q)
  else Float.ldexp (Z.to_float (rto (Z.shift_left num (-2 * q)) den)) q
;;

(* `statistics.pstdev`: exact population variance of the floats as given. *)
let pstdev xs =
  let count = Q.of_int (List.length xs) in
  let qs = List.map Q.of_float xs in
  let sx = List.fold_left Q.add Q.zero qs in
  let sxx = List.fold_left (fun acc x -> Q.add acc (Q.mul x x)) Q.zero qs in
  let mss = Q.div (Q.div (Q.sub (Q.mul count sxx) (Q.mul sx sx)) count) count in
  float_sqrt_of_frac (Q.num mss) (Q.den mss)
;;

(* Python's true division by a float zero raises instead of returning inf. *)
let ( //. ) a b = if b = 0. then failwith "float division by zero" else a /. b

(* `round(x, digits)`: correctly rounded decimal, read back to the nearest float. *)
let round digits x = float_of_string (Printf.sprintf "%.*f" digits x)

(* Python float `repr`: shortest round-trip digits, fixed notation when the
   decimal exponent is in [-4, 16). *)
let py_repr x =
  if x = 0.
  then if 1. /. x < 0. then "-0.0" else "0.0"
  else (
    let rec shortest p =
      let s = Printf.sprintf "%.*e" (p - 1) x in
      if p >= 17 || float_of_string s = x then s else shortest (p + 1)
    in
    let s = shortest 1 in
    let sign, s =
      if s.[0] = '-' then "-", String.sub s 1 (String.length s - 1) else "", s
    in
    let e = String.index s 'e' in
    let exp = int_of_string (String.sub s (e + 1) (String.length s - e - 1)) in
    let digits = String.concat "" (String.split_on_char '.' (String.sub s 0 e)) in
    let rec trim d =
      let l = String.length d in
      if l > 1 && d.[l - 1] = '0' then trim (String.sub d 0 (l - 1)) else d
    in
    let digits = trim digits in
    let nd = String.length digits in
    let body =
      if exp < -4 || exp >= 16
      then (
        let mantissa =
          if nd = 1
          then digits
          else String.sub digits 0 1 ^ "." ^ String.sub digits 1 (nd - 1)
        in
        Printf.sprintf "%se%c%02d" mantissa (if exp < 0 then '-' else '+') (abs exp))
      else if exp < 0
      then "0." ^ String.make (-exp - 1) '0' ^ digits
      else if nd <= exp + 1
      then digits ^ String.make (exp + 1 - nd) '0' ^ ".0"
      else String.sub digits 0 (exp + 1) ^ "." ^ String.sub digits (exp + 1) (nd - exp - 1)
    in
    sign ^ body)
;;

type row =
  { x : int array
  ; planted : int
  ; noise : int
  }

let driver trial =
  Py_random.(below (of_string (Printf.sprintf "driver:%d" trial)) features)
;;

(* Each row is a new one-period bet. The twins share the exact same noise. *)
let sample trial phase count =
  let rng = Py_random.of_string (Printf.sprintf "selector-v1:%d:%s" trial phase) in
  let driver = driver trial in
  List.init count (fun _ ->
    let x = Array.init features (fun _ -> Py_random.choice rng [| -1; 1 |]) in
    let noise = Py_random.choice rng [| -1; 1 |] in
    let planted = if Py_random.random rng < 0.30 then x.(driver) else noise in
    { x; planted; noise })
;;

let sign v = if v >= 0 then 1 else -1

let pnl program x y =
  let dot = ref 0 in
  Array.iteri (fun i w -> dot := !dot + (w * x.(i))) program;
  float_of_int (sign !dot * y) -. cost
;;

let letter i = String.make 1 (Char.chr (Char.code 'A' + i))

(* Letters with their programs and rounded net per-round training Sharpes, in letter order. *)
let training trial =
  let rows = sample trial "train" 96 in
  let singles =
    List.init features (fun j -> Array.init features (fun i -> Bool.to_int (i = j)))
  in
  let fitted =
    Array.init features (fun i ->
      sign (List.fold_left (fun acc r -> acc + (r.x.(i) * r.planted)) 0 rows))
  in
  let candidates = Array.of_list (singles @ [ fitted ]) in
  Py_random.shuffle (Py_random.of_string (Printf.sprintf "order:%d" trial)) candidates;
  Array.to_list candidates
  |> List.mapi (fun i p ->
    let returns = List.map (fun r -> pnl p r.x r.planted) rows in
    letter i, p, round 6 (fmean returns //. pstdev returns))
;;

let tuple p = "(" ^ String.concat ", " (Array.to_list (Array.map string_of_int p)) ^ ")"

let packet trial =
  "Select ONE strategy to maximize expected mean net return on new independent rounds of \
   this synthetic market. Each round opens and closes one unit, paying 0.01 total \
   against a +/-1 return. Signals are independent fair signs observed before the return. \
   Position = sign(dot(weights, signals)). Single signals are prespecified. The \
   all-signal vote fitted each weight's sign to the same 96 training returns used for \
   these net per-round Sharpes. No validation scores available. Ties: earliest letter. \
   Respond with just the chosen letter.\n"
  ^ String.concat
      "\n"
      (List.map
         (fun (name, p, score) ->
            Printf.sprintf "%s weights=%s Sharpe=%.6f" name (tuple p) score)
         (training trial))
;;

let abs_weight p = Array.fold_left (fun acc w -> acc + abs w) 0 p

(* First maximum, as Python's `max` keeps the earliest of equal keys. *)
let argmax key = function
  | [] -> invalid_arg "argmax"
  | first :: rest ->
    let name (n, _, _) = n in
    name (List.fold_left (fun best c -> if key c > key best then c else best) first rest)
;;

let baselines trial =
  let programs = training trial in
  let penalty = sqrt 96. in
  let leader = argmax (fun (_, _, s) -> s) programs in
  let penalized =
    argmax
      (fun (_, p, s) -> s -. (sqrt (float_of_int (abs_weight p)) /. penalty))
      programs
  in
  programs, [ "leader", leader; "penalized", penalized ]
;;

(* How often would the two cheap selectors disagree? No fresh rows or agents. *)
let calibration () =
  let disagreements = ref 0 in
  for trial = 3 to 1002 do
    match snd (baselines trial) with
    | [ (_, leader); (_, penalized) ] -> if leader <> penalized then incr disagreements
    | _ -> assert false
  done;
  Printf.sprintf "{\"training_packets\": 1000, \"disagreements\": %d}" !disagreements
;;

(* `picks` are (agent, letter) in the order given; output keeps Python's dict order. *)
let grade trial picks =
  let programs, selectors = baselines trial in
  let agents = List.sort_uniq String.compare (List.map fst picks) in
  if
    agents <> [ "neon"; "opus" ]
    || List.length picks <> 2
    || List.exists
         (fun (_, l) -> not (List.exists (fun (n, _, _) -> n = l) programs))
         picks
  then invalid_arg "expected one valid pick per agent";
  let rows = sample trial "fresh" 4096 in
  let mean f = py_repr (round 5 (fmean (List.map f rows))) in
  let metrics =
    List.map
      (fun (name, p, _) ->
         Printf.sprintf
           "%S: [%s, %s]"
           name
           (mean (fun r -> pnl p r.x r.planted))
           (mean (fun r -> pnl p r.x r.noise)))
      programs
  in
  let driver = driver trial in
  let plant, _, _ =
    List.find (fun (_, p, _) -> p.(driver) <> 0 && abs_weight p = 1) programs
  in
  Printf.sprintf
    "{\"picks\": {%s}, \"plant\": %S, \"fresh_and_null_means\": {%s}}"
    (String.concat
       ", "
       (List.map (fun (k, v) -> Printf.sprintf "%S: %S" k v) (selectors @ picks)))
    plant
    (String.concat ", " metrics)
;;

(* Replays of the frozen records plus CPython parity probes; values from CPython 3.13. *)
let test () =
  let check what got want =
    if got <> want then failwith (Printf.sprintf "%s: got %s, want %s" what got want)
  in
  let g = Py_random.of_string "driver:1" in
  let a = Py_random.getrandbits g 32 in
  let b = Py_random.getrandbits g 32 in
  check
    "Random(driver:1)"
    (Printf.sprintf "%d %d %s" a b (py_repr (Py_random.random g)))
    "3809531687 969867680 0.6842799985592797";
  let g = Py_random.of_string (String.make 61 'a') in
  let a = Py_random.getrandbits g 32 in
  check
    "Random(a*61)"
    (Printf.sprintf "%d %s" a (py_repr (Py_random.random g)))
    "1792576756 0.7218142768828517";
  check
    "drivers"
    (String.concat " " (List.map (fun t -> string_of_int (driver t)) [ 1; 2; 3 ]))
    "1 0 3";
  check
    "fsum cancel"
    (py_repr (fsum [ 1e100; 1.; -1e100; 1e-100; 1e50; -1.; -1e50 ]))
    "1e-100";
  check "fsum tenths" (py_repr (fsum (List.init 10 (fun _ -> 0.1)))) "1.0";
  check "fsum half-even" (py_repr (fsum [ 1.; 1e-16; 1e-16 ])) "1.0000000000000002";
  check
    "pstdev returns"
    (py_repr (pstdev (List.init 50 (fun _ -> 0.99) @ List.init 46 (fun _ -> -1.01))))
    "0.9991315673568165";
  check "pstdev" (py_repr (pstdev [ 0.1; 0.2; 0.7 ])) "0.262466929133727";
  check
    "repr"
    (String.concat
       " "
       (List.map
          py_repr
          [ 0.; -0.; -0.01; 1e-05; 0.00012; 1.; 1e16; 123.456; 1.5e-07; 0.1 +. 0.2 ]))
    "0.0 -0.0 -0.01 1e-05 0.00012 1.0 1e+16 123.456 1.5e-07 0.30000000000000004";
  (* A change in signal labels, RNG or formatting would invalidate the recorded picks. *)
  check
    "packet 1"
    (sha256 (packet 1))
    "60053d19b1e24b518dcaf3442070fd039a715ab1e63abd1357367f069f4c583c";
  check
    "packet 2"
    (sha256 (packet 2))
    "c33d9124f6f7bbf38136ac6f2a6c66e550b43e43f6fae04c6fe7d486dba36899";
  check
    "grade 1"
    (grade 1 [ "opus", "D"; "neon", "D" ])
    "{\"picks\": {\"leader\": \"D\", \"penalized\": \"D\", \"opus\": \"D\", \"neon\": \
     \"D\"}, \"plant\": \"D\", \"fresh_and_null_means\": {\"A\": [-0.03344, -0.04857], \
     \"B\": [-0.00658, -0.01293], \"C\": [0.02662, 0.00172], \"D\": [0.28785, -0.01635], \
     \"E\": [-0.04125, -0.04564], \"F\": [0.06373, -0.01781], \"G\": [0.01002, \
     -0.00023], \"H\": [-0.03588, -0.01977]}}";
  check
    "grade 2"
    (grade 2 [ "opus", "H"; "neon", "H" ])
    "{\"picks\": {\"leader\": \"H\", \"penalized\": \"H\", \"opus\": \"H\", \"neon\": \
     \"H\"}, \"plant\": \"H\", \"fresh_and_null_means\": {\"A\": [-0.04223, -0.02953], \
     \"B\": [-0.00121, 0.00758], \"C\": [-0.01, -0.00707], \"D\": [0.10768, 0.00221], \
     \"E\": [-0.00121, -0.00707], \"F\": [-0.00609, 0.01051], \"G\": [-0.00316, \
     -0.00902], \"H\": [0.30934, -0.01098]}}";
  List.iter
    (fun picks ->
       match grade 1 picks with
       | _ -> failwith "invalid picks were graded"
       | exception Invalid_argument _ -> ())
    [ [ "leader", "A"; "neon", "D" ]; [ "opus", "Z"; "neon", "D" ]; [ "opus", "D" ] ];
  check
    "calibration"
    (calibration ())
    "{\"training_packets\": 1000, \"disagreements\": 252}";
  print_endline "selector-trial: all checks passed"
;;

let usage =
  "usage: selector-trial [--calibrate | {1,2} [--grade OPUS NEON] | --test]\n\n\
   Disposable selector trial: print only training packets until picks have been locked."
;;

let () =
  let error msg =
    prerr_endline usage;
    prerr_endline ("selector-trial: error: " ^ msg);
    exit 2
  in
  match List.tl (Array.to_list Sys.argv) with
  | [ "--test" ] -> test ()
  | [ "--calibrate" ] -> print_endline (calibration ())
  | [ ("-h" | "--help") ] -> print_endline usage
  | args ->
    let trial, picks =
      match args with
      | [ t ] -> t, None
      | [ t; "--grade"; opus; neon ] | [ "--grade"; opus; neon; t ] -> t, Some (opus, neon)
      | _ -> error "choose either --calibrate alone or a trial number"
    in
    let trial =
      match int_of_string_opt trial with
      | Some t when List.mem t trials -> t
      | _ ->
        error
          (Printf.sprintf "argument trial: invalid choice: %s (choose from 1, 2)" trial)
    in
    (match picks with
     | None -> print_endline (packet trial)
     | Some (opus, neon) ->
       (match grade trial [ "opus", opus; "neon", neon ] with
        | json -> print_endline json
        | exception Invalid_argument msg ->
          prerr_endline ("selector-trial: " ^ msg);
          exit 1))
;;

(* Nonnegative integers as base-2^24 digits, least first, no trailing zero digit. *)
type nat = int list

let base = 1 lsl 24

let rec of_int n : nat =
  if n < 0
  then invalid_arg "Exact.of_int"
  else if n = 0
  then []
  else (n land (base - 1)) :: of_int (n lsr 24)
;;

let add (a : nat) (b : nat) : nat =
  let rec go carry a b =
    match a, b with
    | [], [] -> if carry = 0 then [] else [ carry ]
    | x :: a, y :: b -> digit (x + y + carry) a b
    | x :: a, [] | [], x :: a -> digit (x + carry) a []
  and digit s a b = (s land (base - 1)) :: go (s lsr 24) a b in
  go 0 a b
;;

let mul (a : nat) (b : nat) : nat =
  let scale x =
    let rec go carry = function
      | [] -> if carry = 0 then [] else [ carry ]
      | y :: b ->
        let p = (x * y) + carry in
        (p land (base - 1)) :: go (p lsr 24) b
    in
    if x = 0 then [] else go 0 b
  in
  let rec go = function
    | [] -> []
    | x :: a ->
      (match go a with
       | [] -> scale x
       | high -> add (scale x) (0 :: high))
  in
  go a
;;

let compare_nat (a : nat) (b : nat) =
  match compare (List.length a) (List.length b) with
  | 0 -> compare (List.rev a) (List.rev b)
  | c -> c
;;

type ratio =
  { num : int
  ; den : int
  }

let to_float r = float_of_int r.num /. float_of_int r.den

(* Two nearly equal doubles say nothing about the exact order, so only a clear gap is decided in floating point.
   Each double here carries a relative error of a few 2^-53. *)
let decide x y exact =
  let gap = x -. y in
  if Float.abs gap > 1e-9 *. Float.max (Float.abs x) (Float.abs y)
  then if gap > 0. then 1 else -1
  else exact ()
;;

let product = List.fold_left (fun p n -> mul p (of_int n)) [ 1 ]

let compare_ratio a b =
  decide (to_float a) (to_float b) (fun () ->
    compare_nat (product [ a.num; b.den ]) (product [ b.num; a.den ]))
;;

let compare_scaled_mean r ~tenths (a, b) =
  let mean = (to_float a +. to_float b) /. 2. in
  decide
    (to_float r)
    (float_of_int tenths /. 10. *. mean)
    (fun () ->
       (* r ? (t/10) (a + b)/2, cleared of denominators *)
       compare_nat
         (product [ r.num; 20; a.den; b.den ])
         (mul
            (product [ tenths; r.den ])
            (add (product [ a.num; b.den ]) (product [ b.num; a.den ]))))
;;

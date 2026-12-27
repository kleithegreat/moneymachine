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

let to_int (a : nat) =
  match a with
  | [] -> Some 0
  | [ x ] -> Some x
  | [ x; y ] -> Some (x + (y lsl 24))
  | [ x; y; z ] when z < 1 lsl 13 -> Some (x + (y lsl 24) + (z lsl 48))
  | _ -> None
;;

let nat_to_float a =
  match to_int a with
  | Some n -> float_of_int n
  | None -> List.fold_right (fun x f -> (f *. float_of_int base) +. float_of_int x) a 0.
;;

let of_digits s =
  let step n c = add (mul n [ 10 ]) (of_int (Char.code c - 48)) in
  if String.length s <= 18 then of_int (int_of_string s) else String.fold_left step [] s
;;

let to_digits (a : nat) =
  (* quotient and remainder by a million, most significant digit first *)
  let split a =
    let q, r =
      List.fold_right
        (fun x (q, r) ->
           let v = (r * base) + x in
           (if q = [] && v < 1_000_000 then [] else (v / 1_000_000) :: q), v mod 1_000_000)
        a
        ([], 0)
    in
    q, r
  in
  let rec go a tail =
    match to_int a with
    | Some n -> string_of_int n ^ tail
    | None ->
      let q, r = split a in
      go q (Printf.sprintf "%06d" r ^ tail)
  in
  go a ""
;;

(* --- Quantities ---------------------------------------------------------------------------------------- *)

type quantity =
  { mantissa : nat
  ; scale : int (* decimal places *)
  }

let whole n = { mantissa = of_int n; scale = 0 }

let strip_zeros s =
  let rec last i = if i > 0 && s.[i - 1] = '0' then last (i - 1) else i in
  String.sub s 0 (last (String.length s))
;;

let quantity_of_string s =
  let digits x = x <> "" && String.for_all (fun c -> c >= '0' && c <= '9') x in
  match String.split_on_char '.' s with
  | [ w ] when digits w -> Some { mantissa = of_digits w; scale = 0 }
  | [ w; f ] when digits w && digits f ->
    let f = strip_zeros f in
    Some { mantissa = of_digits (w ^ f); scale = String.length f }
  | _ -> None
;;

let rec power_of_ten n = if n = 0 then [ 1 ] else mul (power_of_ten (n - 1)) [ 10 ]

let at_scale s q =
  if s = q.scale then q.mantissa else mul q.mantissa (power_of_ten (s - q.scale))
;;

let add_quantity a b =
  let s = max a.scale b.scale in
  { mantissa = add (at_scale s a) (at_scale s b); scale = s }
;;

let is_zero q = q.mantissa = []

let quantity_to_string q =
  let d = to_digits q.mantissa in
  if q.scale = 0
  then d
  else (
    let d =
      if String.length d <= q.scale
      then String.make (q.scale + 1 - String.length d) '0' ^ d
      else d
    in
    let cut = String.length d - q.scale in
    match strip_zeros (String.sub d cut q.scale) with
    | "" -> String.sub d 0 cut
    | f -> String.sub d 0 cut ^ "." ^ f)
;;

let quantity_to_float q =
  if q.scale = 0 then nat_to_float q.mantissa else float_of_string (quantity_to_string q)
;;

(* --- Ratios -------------------------------------------------------------------------------------------- *)

type ratio =
  { num : nat
  ; den : nat
  }

let ratio a b =
  let s = max a.scale b.scale in
  if is_zero b then invalid_arg "Exact.ratio: zero";
  { num = at_scale s a; den = at_scale s b }
;;

let to_float r = nat_to_float r.num /. nat_to_float r.den

let mean a b =
  { num = add (mul a.num b.den) (mul b.num a.den); den = mul [ 2 ] (mul a.den b.den) }
;;

let ratio_to_string r =
  let rec gcd a b = if b = 0 then a else gcd b (a mod b) in
  match to_int r.num, to_int r.den with
  | Some n, Some d ->
    let g = gcd n d in
    Printf.sprintf "%d/%d" (n / g) (d / g)
  | _ -> to_digits r.num ^ "/" ^ to_digits r.den
;;

let ratio_of_string s =
  let digits x = x <> "" && String.for_all (fun c -> c >= '0' && c <= '9') x in
  match String.split_on_char '/' s with
  | [ n; d ] when digits n && digits d ->
    let den = of_digits d in
    if den = [] then None else Some { num = of_digits n; den }
  | _ -> None
;;

let equal_ratio a b = compare_nat (mul a.num b.den) (mul b.num a.den) = 0

(* Two nearly equal doubles say nothing about the exact order, so only a clear gap is decided in floating point.
   Each double here carries a relative error of a few 2^-53. *)
let decide x y exact =
  let gap = x -. y in
  if Float.abs gap > 1e-9 *. Float.max (Float.abs x) (Float.abs y)
  then if gap > 0. then 1 else -1
  else exact ()
;;

let compare_ratio a b =
  decide (to_float a) (to_float b) (fun () ->
    compare_nat (mul a.num b.den) (mul b.num a.den))
;;

let compare_scaled r ~tenths m =
  decide
    (to_float r)
    (float_of_int tenths /. 10. *. to_float m)
    (fun () ->
       (* r ? (t/10) m, cleared of denominators *)
       compare_nat (mul [ 10 ] (mul r.num m.den)) (mul [ tenths ] (mul r.den m.num)))
;;

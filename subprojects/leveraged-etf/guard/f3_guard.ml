(* Running error bounds; see f3_guard.mli. Invariant: [err] bounds
   |value - exact| for the exact real expression over exact inputs, and every
   bound is rounded upward by [up] so its own rounding never shrinks it. *)

type t =
  { value : float
  ; err : float
  }

let u = epsilon_float /. 2.
let eta = Float.succ 0.

(* Inflate a nonnegative bound computed in a few rounded operations; NaN
   becomes infinity so it can never certify a sign. *)
let up x =
  if Float.is_nan x then infinity else (x *. (1. +. (8. *. epsilon_float))) +. eta
;;

let rounding v = (u *. Float.abs v) +. eta
let exact value = { value; err = 0. }
let input value = { value; err = up (u *. Float.abs value) }

let with_error ~value ~err =
  if Float.is_nan err || err < 0.
  then invalid_arg "F3_guard.with_error: error bound must be >= 0";
  { value; err }
;;

let add a b =
  let value = a.value +. b.value in
  { value; err = up (a.err +. b.err +. rounding value) }
;;

let neg a = { value = -.a.value; err = a.err }

let sub a b =
  let value = a.value -. b.value in
  { value; err = up (a.err +. b.err +. rounding value) }
;;

(* |ab - xy| <= |x| eb + |y| ea + ea eb for |a - x| <= ea, |b - y| <= eb. *)
let mul a b =
  let value = a.value *. b.value in
  let prop =
    (Float.abs a.value *. b.err) +. (Float.abs b.value *. a.err) +. (a.err *. b.err)
  in
  { value; err = up (prop +. rounding value) }
;;

let away_from_zero x = Float.abs x.value -. x.err > 0.

(* |a/b - x/y| <= (ea + |x/y| eb) / (|y| - eb) when |y| > eb. *)
let div a b =
  if not (away_from_zero b)
  then invalid_arg "F3_guard.div: divisor not bounded away from zero";
  let d = Float.abs b.value -. b.err in
  let value = a.value /. b.value in
  (* |a/b| <= |value| + eta even when the quotient underflows (Lean review,
     PR 40), so the propagated term uses that bound, not |value| alone. *)
  let prop =
    (a.err +. ((Float.abs value +. eta) *. b.err)) /. (d *. (1. -. (4. *. epsilon_float)))
  in
  { value; err = up (prop +. rounding value) }
;;

let sum xs = List.fold_left add (exact 0.) xs

(* Correctly rounded sum of finite floats (Shewchuk's algorithm, as in Python's
   math.fsum). [partials] holds nonoverlapping floats, smallest magnitude first,
   whose exact sum is the exact sum of the inputs so far; each two-sum below is
   error-free. The final pass rounds that exact sum once to nearest-even, so the
   result does not depend on input order. [None] on intermediate overflow. *)
let fsum xs =
  let add_one (partials, overflow) x0 =
    let x, kept =
      List.fold_left
        (fun (x, kept) y0 ->
           let x, y = if Float.abs x < Float.abs y0 then y0, x else x, y0 in
           let hi = x +. y in
           let lo = y -. (hi -. x) in
           hi, if lo <> 0. then lo :: kept else kept)
        (x0, [])
        partials
    in
    List.rev (x :: kept), overflow || not (Float.is_finite x)
  in
  let partials, overflow = List.fold_left add_one ([], false) xs in
  if overflow
  then None
  else (
    (* Largest first. Add down until the sum of the rest is not exact. *)
    match List.rev partials with
    | [] -> Some 0.
    | top :: rest ->
      let rec down hi = function
        | [] -> hi, 0., []
        | y :: rest ->
          let s = hi +. y in
          let lo = y -. (s -. hi) in
          if lo <> 0. then s, lo, rest else down s rest
      in
      let hi, lo, rest = down top rest in
      (* Half-way correction: if the rest pushes in the same direction as lo,
         round away from the tie that nearest-even chose. *)
      (match rest with
       | next :: _ when (lo < 0. && next < 0.) || (lo > 0. && next > 0.) ->
         let y = lo *. 2. in
         let x = hi +. y in
         if Float.equal y (x -. hi) then Some x else Some hi
       | _ -> Some hi))
;;

let sum_exact = function
  | [] -> exact 0.
  | xs ->
    (match fsum (List.map (fun x -> x.value) xs), fsum (List.map (fun x -> x.err) xs) with
     | Some value, Some errs -> { value; err = up (errs +. rounding value) }
     | _ -> { value = Float.nan; err = infinity })
;;

(* [float_of_int n] is exact for every list length that fits in memory. *)
let mean = function
  | [] -> invalid_arg "F3_guard.mean: empty list"
  | xs -> div (sum xs) (exact (float_of_int (List.length xs)))
;;

type sign =
  | Positive
  | Within_guard
  | Negative

let sign x =
  if x.value > x.err && Float.is_finite x.err
  then Positive
  else if -.x.value > x.err && Float.is_finite x.err
  then Negative
  else Within_guard
;;

let strictly_positive x = sign x = Positive
let greater a b = strictly_positive (sub a b)

let sign_code = function
  | Positive -> "positive"
  | Within_guard -> "within_guard"
  | Negative -> "negative"
;;

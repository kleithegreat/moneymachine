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

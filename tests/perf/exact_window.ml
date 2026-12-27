(* Proposal for PR 19 (not wired into the detector): an exact sliding-window sum whose
   push and evict cost O(P), P the number of Shewchuk partials (at most about 40 for
   finite doubles), instead of refolding every entry still in the window.

   The partials always hold the exact sum of the entries currently in the window: adding
   [x] on push and [-x] on eviction is exact (two-sum is error-free and the partials are
   non-overlapping), so an evicted trade leaves no residue. [total] rounds that exact
   value once, correctly (round to nearest, ties to even, as Python's math.fsum), so the
   result depends only on the window's contents, never on its history or entry order. *)

type t = { mutable ps : float list (* non-overlapping, increasing magnitude *) }

let create () = { ps = [] }

(* Same inner loop as PR 19's fsum: carry [x] through the partials, keep the nonzero
   round-off terms. *)
let add t x0 =
  let x, keep =
    List.fold_left
      (fun (x, keep) y ->
         let a, b = if Float.abs x < Float.abs y then y, x else x, y in
         let hi = a +. b in
         let lo = b -. (hi -. a) in
         hi, if lo <> 0. then lo :: keep else keep)
      (x0, [])
      t.ps
  in
  t.ps <- List.rev (if x <> 0. then x :: keep else keep)
;;

let remove t x = add t (-.x)

(* Correctly rounded value of the exact sum (math.fsum's final step, including its
   half-way correction). *)
let total t =
  match List.rev t.ps with
  | [] -> 0.
  | hi :: rest ->
    let rec go hi = function
      | [] -> hi, 0., []
      | y :: more ->
        let x = hi in
        let hi = x +. y in
        let lo = y -. (hi -. x) in
        if lo <> 0. then hi, lo, more else go hi more
    in
    let hi, lo, more = go hi rest in
    (match more with
     | p :: _ when (lo < 0. && p < 0.) || (lo > 0. && p > 0.) ->
       let y = lo *. 2. in
       let x = hi +. y in
       if y = x -. hi then x else hi
     | _ -> hi)
;;

let partials t = List.length t.ps

(* An intermediate sum can overflow only when entries are near [max_float]; it leaves an
   infinite or NaN partial, and the partials no longer hold the exact sum. The detector
   then rebuilds them from the entries still in the window, as the refold does on every
   change, so the result matches the refold and recovers once the huge entry leaves. *)
let finite t = List.for_all Float.is_finite t.ps

let rebuild t xs =
  t.ps <- [];
  List.iter (add t) xs
;;

(* Exact copy of PR 19's [fsum] at 6c1dc84 (hl_flow_shock.ml), for the differential
   test and the bench: refolding every window entry on each change. *)
let pr19_fsum xs =
  let partials =
    List.fold_left
      (fun ps x0 ->
         let x, keep =
           List.fold_left
             (fun (x, keep) y ->
                let a, b = if Float.abs x < Float.abs y then y, x else x, y in
                let hi = a +. b in
                let lo = b -. (hi -. a) in
                hi, if lo <> 0. then lo :: keep else keep)
             (x0, [])
             ps
         in
         List.rev (x :: keep))
      []
      xs
  in
  List.fold_left ( +. ) 0. (List.rev partials)
;;

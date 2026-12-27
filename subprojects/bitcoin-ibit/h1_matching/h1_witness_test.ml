(* The desktop's counterexample of December 26, seed 731: with no drift and a coin for S and
   R, S beats the registered nearest B0, B1 and R, and does not beat the first later one.
   Paired comparisons in one null world. They are not the judge's false-positive rate. *)

open H1_worlds
module S = H1_study

let failures = ref 0

let check name ok =
  if not ok then incr failures;
  Printf.printf "%s %s\n%!" (if ok then "ok  " else "FAIL") name
;;

let () =
  (* Large minor heaps halve the time: the domains stop together for each collection. *)
  Gc.set { (Gc.get ()) with minor_heap_size = 4 * 1024 * 1024 };
  let world =
    { name = "linked, S and R by coin"
    ; path = martingale
    ; signal = None
    ; s_rule = Coin_label
    }
  in
  let a = sessions ~full:false world ~seed:731 ~n:6000 in
  let t name f =
    let b = Option.get (S.overall (S.Paired f) a) in
    Printf.printf "     %-26s %+.2f bp (se %.2f)\n%!" name b.mean b.se;
    b.mean /. b.se
  in
  let s = t "S alone" (fun s -> List.map (fun p -> p.pay) s.events) in
  check "S alone earns nothing" (Float.abs s < 2.);
  List.iter
    (fun (name, side) ->
       let diff pick s = List.map S.diff (pick (side s)) in
       let nearest = t ("S minus nearest " ^ name) (diff (fun x -> x.registered))
       and first = t ("S minus first later " ^ name) (diff (fun x -> x.first_later)) in
       check ("the registered match favors S over " ^ name) (nearest > 2.);
       check ("the first later match does not, " ^ name) (first < 2.))
    [ ("B0", fun s -> s.b0); ("B1", fun s -> s.b1); ("R", fun s -> s.r) ];
  if !failures > 0 then exit 1
;;

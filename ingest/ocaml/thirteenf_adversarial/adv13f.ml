(* The pods adversarial harness (pods/ocaml/adversarial/adv.ml) cut down for the separate ingest dune project:
   seeded generators and a report that keeps known open defects apart from new failures. *)

let failures = ref 0
let known_open = ref 0
let strict = Sys.getenv_opt "ADV_STRICT" <> None

let check name ok =
  if not ok
  then (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

(* A defect already reported on its owning PR: XFAIL while open, XPASS once fixed. *)
let known ~pr name ok =
  if ok
  then Printf.printf "XPASS %s (%s)\n%!" name pr
  else (
    incr known_open;
    if strict then incr failures;
    Printf.printf "XFAIL %s (%s)\n%!" name pr)
;;

let info fmt = Printf.printf (fmt ^^ "\n%!")

let finish suite =
  Printf.printf
    "%s: %d failure(s), %d known open defect(s)\n%!"
    suite
    !failures
    !known_open;
  if !failures > 0 then exit 1
;;

(* One stream per suite and name, so adding a case never moves another case's draws. *)
let rng name = Random.State.make [| 0x21b; Hashtbl.hash name |]

let shuffle st l =
  let a = Array.of_list l in
  for i = Array.length a - 1 downto 1 do
    let j = Random.State.int st (i + 1) in
    let t = a.(i) in
    a.(i) <- a.(j);
    a.(j) <- t
  done;
  Array.to_list a
;;

let pick st l = List.nth l (Random.State.int st (List.length l))

(* [f ()] either returns or raises an exception [allowed] accepts. *)
let raises_only allowed f =
  match f () with
  | _ -> true
  | exception e -> allowed e
;;

let hostile_ints = [ min_int; min_int + 1; -1; 0; 1; max_int - 1; max_int ]

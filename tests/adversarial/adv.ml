(* Shared harness for the 21B generated adversarial fixtures; see wiki/systems/adversarial-fixtures.md.

   Every generator draws from one [Random.State] seeded per suite, so a case reproduces from
   the suite name and its index alone. A [known] case is a confirmed defect owned by another
   PR: it is reported, never fixed here, and does not fail the build until [ADV_STRICT] is
   set, so the owner can flip it into a regression test. *)

let failures = ref 0
let known_open = ref 0

let check name ok =
  if ok
  then Printf.printf "ok    %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL  %s\n" name)
;;

let strict = Sys.getenv_opt "ADV_STRICT" <> None

(* [ok] is the behavior the owning spec requires. While it fails the case is an open
   defect (XFAIL); once it passes the owner has fixed it (XPASS) and may delete the entry. *)
let known ~pr name ok =
  if ok
  then Printf.printf "XPASS %s [%s]\n" name pr
  else (
    incr known_open;
    if strict then incr failures;
    Printf.printf "XFAIL %s [%s]\n" name pr)
;;

(* Exceptions are machinery failures, never a parse or validation verdict. *)
let no_raise f =
  match f () with
  | _ -> true
  | exception (Out_of_memory | Stack_overflow) -> false
  | exception _ -> false
;;

let rng name = Random.State.make [| 0x21b; Hashtbl.hash name |]

(* Fisher-Yates with the suite's state. *)
let shuffle st xs =
  let a = Array.of_list xs in
  for i = Array.length a - 1 downto 1 do
    let j = Random.State.int st (i + 1) in
    let x = a.(i) in
    a.(i) <- a.(j);
    a.(j) <- x
  done;
  Array.to_list a
;;

let pick st xs = List.nth xs (Random.State.int st (List.length xs))

(* Each element once or twice, adjacent copies kept together. *)
let duplicate_some st xs =
  List.concat_map (fun x -> if Random.State.bool st then [ x; x ] else [ x ]) xs
;;

(* Every proper prefix of [s], including the empty string. *)
let prefixes s = List.init (String.length s) (fun n -> String.sub s 0 n)

(* Numbers a JSON field may carry that no price, size or clock should accept. *)
let hostile_numbers =
  [ {|"NaN"|}
  ; {|"nan"|}
  ; {|"inf"|}
  ; {|"Infinity"|}
  ; {|"-Infinity"|}
  ; {|"1e309"|}
  ; {|"-1e309"|}
  ; {|"-1.0"|}
  ; {|"0"|}
  ; {|"-0"|}
  ; {|"0.0"|}
  ; {|"1e-400"|}
  ; {|""|}
  ; {|" "|}
  ; {|null|}
  ; {|true|}
  ; {|[]|}
  ; {|{}|}
  ; {|1e999|}
  ; {|-1e999|}
  ]
;;

(* Integers past the native range, or not integers at all. *)
let hostile_ints =
  [ "99999999999999999999"
  ; "-99999999999999999999"
  ; "4611686018427387904"
  ; "9223372036854775807"
  ; "1.5"
  ; "1e3"
  ; {|"1"|}
  ; "null"
  ; "true"
  ]
;;

let finish suite =
  Printf.printf
    "%s: %d failure(s), %d known open defect(s)%s\n"
    suite
    !failures
    !known_open
    (if strict then " (strict)" else "");
  if !failures > 0 then exit 1
;;

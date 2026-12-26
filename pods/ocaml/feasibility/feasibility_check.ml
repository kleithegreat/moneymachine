let checks = ref 0
let failures = ref 0

let check name ok =
  incr checks;
  if not ok
  then (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let finish () =
  Printf.printf "feasibility: %d checks, %d failures\n" !checks !failures;
  if !failures > 0 then exit 1
;;

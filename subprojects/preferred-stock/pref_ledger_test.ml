(* The two clocks, the file format and its refusals. All fixtures are invented. *)

open Pref_ledger

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  print_endline ("  ok " ^ name)
;;

let sha = String.make 64 'a'

let row
      ?(entity = "series:A")
      ?(field = "liquidation")
      ?(value = "25.00")
      ?(effective = "2026-06-01")
      ?(known = "2026-06-01T12:00:00Z")
      ?(source = "doc")
      ?(sha = sha)
      ()
  =
  String.concat "\t" [ entity; field; value; effective; known; source; sha; "clause 1" ]
;;

let refused name r = expect ("refused: " ^ name) (Result.is_error (parse r))

let get r =
  match parse r with
  | Ok f -> f
  | Error e -> failwith e
;;

let () =
  let known s = (get (row ~known:s ())).known in
  (* EDT is four hours behind UTC and EST five. *)
  expect
    "a bare date is known at midnight New York that night, in summer"
    (known "2026-07-09" = known "2026-07-10T04:00:00Z");
  expect "and in winter" (known "2026-01-09" = known "2026-01-10T05:00:00Z");
  expect
    "counts are taken at 09:00 New York"
    (decision (day "2026-07-10") = known "2026-07-10T13:00:00Z"
     && decision (day "2026-01-10") = known "2026-01-10T14:00:00Z");
  expect
    "the day after a clock change too"
    (decision (day "2026-03-08") = known "2026-03-08T13:00:00Z");
  refused "published at the start of the window" (row ~known:"2026-11-01T00:00:00Z" ());
  refused "published on the last evening of October" (row ~known:"2026-10-31" ());
  refused "published after the window" (row ~known:"2027-03-01" ());
  expect
    "a date in the window that was announced earlier is a term, not an observation"
    (Result.is_ok (parse (row ~field:"first_call" ~value:"2026-12-15" ())));
  refused "February 30" (row ~effective:"2026-02-30" ());
  refused "a time without a zone" (row ~known:"2026-06-01T12:00:00" ());
  refused "a blank value" (row ~value:"" ());
  refused "an unknown field" (row ~field:"price" ());
  refused "a series field on an issuer" (row ~entity:"issuer:A" ());
  refused "a sub-cent preference" (row ~value:"25.001" ());
  refused "a signed number" (row ~value:"-25.00" ());
  refused "a short hash" (row ~sha:"abc" ());
  refused "no source" (row ~source:"" ());
  refused "a coupon without a benchmark" (row ~field:"coupon" ~value:"floating:3.10" ());
  refused "nine columns" (row () ^ "\textra");
  expect "an old header" (Result.is_error (of_lines [ "entity\tfield"; row () ]));
  expect
    "the error names the line"
    (match of_lines [ header; row (); ""; row ~field:"price" () ] with
     | Error e -> String.starts_with ~prefix:"line 4:" e
     | Ok _ -> false)
;;

let () =
  let facts = List.concat_map (fun c -> c.Pref_cases.facts) Pref_cases.all in
  expect
    (Printf.sprintf "%d facts survive printing and reading" (List.length facts))
    (List.for_all (fun f -> parse (print f) = Ok f) facts);
  let coupons =
    [ "fixed:6.20"; "fixed:0.05"; "reset:UST5Y+3.10"; "floating:SOFR3M+10.00" ]
  in
  expect
    "coupons print as read"
    (List.for_all
       (fun value -> print_value (get (row ~field:"coupon" ~value ())).value = value)
       coupons);
  expect
    "digits aren't read as octal or lost"
    ((get (row ~value:"08.5" ())).value = Liquidation 850
     && (get (row ~value:"1000" ())).value = Liquidation 100000
     && (get (row ~field:"ex_dividend" ~value:"0.3875" ())).value
        = Ex_dividend (Some 3875))
;;

let () =
  let f ?known ?effective value = get (row ?known ?effective ~value ()) in
  let at facts on =
    Option.map
      (fun (s : statement) -> s.answer)
      (in_force
         (of_facts facts)
         (Series "A")
         "liquidation"
         ~on:(day on)
         ~known:(decision (day on)))
  in
  let first = f "25.00" in
  let fix = f ~known:"2026-08-01" "50.00" in
  let later = f ~known:"2026-07-01" ~effective:"2026-09-01" "10.00" in
  let all = [ first; fix; later ] in
  let value c = Some (Known (Liquidation c)) in
  expect "before a correction" (at all "2026-08-01" = value 2500);
  expect "after it, for the same effective date" (at all "2026-08-02" = value 5000);
  expect "a scheduled change waits for its date" (at all "2026-08-31" = value 5000);
  expect
    "and then outranks a correction published later but effective earlier"
    (at all "2026-09-01" = value 1000);
  expect "nothing before the first publication" (at all "2026-05-31" = None);
  expect
    "row order doesn't matter"
    (List.for_all
       (fun on -> at all on = at (List.rev all) on)
       [ "2026-06-02"; "2026-08-02"; "2026-09-02" ]);
  expect
    "simultaneous disagreement is a conflict in either order"
    (at [ first; f "50.00" ] "2026-06-02" = Some (Unknown Conflict)
     && at [ f "50.00"; first ] "2026-06-02" = Some (Unknown Conflict));
  expect
    "a repeat is not a conflict"
    (at [ first; { first with source = "copy" } ] "2026-06-02" = value 2500);
  expect
    "a question mark retracts an older value"
    (at [ first; f ~known:"2026-07-01" "?" ] "2026-07-02" = Some (Unknown Unreadable))
;;

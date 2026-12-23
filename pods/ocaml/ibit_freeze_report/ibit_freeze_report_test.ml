(* Synthetic checks: the gate table against known counts, each blocking case, consistency
   with the handoff report, and that clearance exists only for a run every gate passes. *)

module F = Ibit_freeze_report
module Fx = Ibit_design_fixture
module Mf = Ibit_manifest

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

(* The parts of a handoff report the manifest does not carry. *)
let report
      ?(schema = "mm-ibit-handoff/1")
      ?(matches = 12_000)
      ?(verdict = "pass")
      ?(unexplained = 0)
      digest
  =
  `Assoc
    [ "schema", `String schema
    ; "manifest", `Assoc [ "digest", `String digest ]
    ; ( "witness"
      , `Assoc
          [ "matches", `Int matches
          ; "dates", `Int 137
          ; "buys", `Int 6_000
          ; "sells", `Int 6_000
          ; "fast", `Int 5_000
          ; "slow", `Int 7_000
          ; ( "discrepancies"
            , `Assoc (if unexplained = 0 then [] else [ "side", `Int unexplained ]) )
          ; "verdict", `String verdict
          ] )
    ; "replay", `Assoc [ "validity", `List [] ]
    ; "admissions", `Assoc [ "buys_in_mask", `Int 274 ]
    ]
;;

let make ?schema ?matches ?verdict ?unexplained m =
  F.make m ~report:(report ?schema ?matches ?verdict ?unexplained (Mf.digest m))
;;

let blocked name part = function
  | Ok (t : F.t) ->
    check
      name
      (List.exists
         (fun b ->
            String.length b >= String.length part
            && String.sub b 0 (String.length part) = part)
         t.blocking
       && String.starts_with ~prefix:"# H-1 source freeze\n\n**HOLD" t.summary)
  | Error l -> check (name ^ ": " ^ String.concat "; " l) false
;;

let gate (t : F.t) name = List.find (fun (g : F.gate) -> g.name = name) t.gates

let member path j =
  List.fold_left (fun j k -> Yojson.Safe.Util.member k j) (j : Yojson.Safe.t) path
;;

let () =
  let m = Fx.build Fx.default in
  (match make m with
   | Error l -> check (String.concat "; " l) false
   | Ok t ->
     check "a ready run has nothing blocking" (t.blocking = []);
     check "every gate passes" (List.for_all (fun (g : F.gate) -> g.pass) t.gates);
     check
       "S admissions and margin"
       (let g = gate t "S admissions" in
        g.measured = "274" && g.margin = Some 174.);
     check
       "the session list pins identities"
       (member [ "sessions"; "sha256" ] t.json
        = member [ "sessions"; "registered_sha256" ] t.json
        && Yojson.Safe.Util.to_list (member [ "sessions"; "list" ] t.json)
           |> List.length
           = 137);
     check
       "leverage sums to the rank"
       (member [ "design"; "rank" ] t.json = member [ "design"; "columns" ] t.json);
     (* One control moved changes the match digest and the manifest's. *)
     check "deterministic" ((Result.get_ok (make m)).json = t.json));
  let short = Fx.build { Fx.default with keep_r = (fun d -> d mod 4 = 0) } in
  blocked "too few pairs named with count and rule" "S/R pairs: " (make short);
  blocked
    "one session replaced"
    "registered session identities"
    (make (Fx.build { Fx.default with sessions = List.tl Fx.sessions }));
  blocked
    "a frozen source HOLD blocks"
    "x: y"
    (make (Fx.build { Fx.default with holds = [ "x", "y" ] }));
  blocked "witness shortfall" "witness matches: 9999" (make ~matches:9_999 m);
  blocked "witness disagreement" "witness unexplained" (make ~verdict:"hold" m);
  blocked
    "disagreements counted under a passing verdict"
    "witness unexplained"
    (make ~unexplained:4 m);
  check "another schema is refused" (Result.is_error (make ~schema:"x" m));
  check
    "another run's report is refused"
    (Result.is_error (F.make m ~report:(report (Mf.digest short))));
  check
    "an inconsistent manifest is refused"
    (Result.is_error (make (Fx.edit m Mf.Matches List.tl)));
  (* Clearance. *)
  let clear ?(rights_resolved = true) ?digest m =
    F.clear ~rights_resolved ~frozen_digest:(Option.value ~default:(Mf.digest m) digest) m
  in
  check
    "a ready run clears every registered session"
    (match clear m with
     | Ok c ->
       F.sessions c = Ibit_admit.registered_dates && F.cleared_digest c = Mf.digest m
     | Error _ -> false);
  List.iter
    (fun (name, r) -> check ("not cleared: " ^ name) (Result.is_error r))
    [ "short support", clear short
    ; "rights", clear ~rights_resolved:false m
    ; "digest", clear ~digest:(String.make 64 '0') m
    ; "source HOLD", clear (Fx.build { Fx.default with holds = [ "x", "y" ] })
    ];
  if !failures > 0 then exit 1;
  print_endline "all ibit_freeze_report checks passed"
;;

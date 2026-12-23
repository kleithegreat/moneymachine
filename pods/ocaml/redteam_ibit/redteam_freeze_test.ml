(* Attacks on the freeze report and the gate in front of the quote request: can an edited
   or thin manifest be reported ready, or cleared? Synthetic only; see
   wiki/systems/red-team-w23.md. *)

module F = Ibit_freeze_report
module Fx = Ibit_design_fixture
module Mf = Ibit_manifest
module D = Ibit_design

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let witness =
  `Assoc
    [ "matches", `Int 12_000
    ; "dates", `Int 137
    ; "buys", `Int 6_000
    ; "sells", `Int 6_000
    ; "fast", `Int 5_000
    ; "slow", `Int 7_000
    ; "discrepancies", `Assoc []
    ; "verdict", `String "pass"
    ]
;;

let report ?(witness = witness) digest =
  `Assoc
    [ "schema", `String "mm-ibit-handoff/1"
    ; "manifest", `Assoc [ "digest", `String digest ]
    ; "witness", witness
    ; "replay", `Assoc [ "validity", `List [] ]
    ; "admissions", `Assoc [ "buys_in_mask", `Int 274 ]
    ]
;;

let ready ?witness m =
  match F.make m ~report:(report ?witness (Mf.digest m)) with
  | Ok t -> Some (t.blocking = [])
  | Error _ -> None
;;

let clears ?digest m =
  Result.is_ok
    (F.clear
       ~rights_resolved:true
       ~frozen_digest:(Option.value ~default:(Mf.digest m) digest)
       m)
;;

(* The page a person reads and the gate that lets quotes be requested must agree. *)
let agreement r =
  let seen_ready = ref 0
  and seen_hold = ref 0
  and refused = ref 0
  and split = ref [] in
  for i = 1 to 12 do
    let keep_share = 0.35 +. Random.State.float r 0.65 in
    let step = [| 600_000; 900_000; 1_800_000; 3_600_000; 5_400_000; 7_200_000 |] in
    let salt = Random.State.bits r in
    let m =
      Fx.build
        { Fx.default with
          keep_r =
            (fun d ->
              Random.State.float (Random.State.make [| salt; d |]) 1. < keep_share)
        ; holds = (if Random.State.int r 8 = 0 then [ "x", "y" ] else [])
        ; pool = { D.default_pool with step_ms = step.(Random.State.int r 6) }
        }
    in
    match ready m, clears m with
    | None, false -> incr refused
    | Some true, true -> incr seen_ready
    | Some false, false -> incr seen_hold
    | _ -> split := i :: !split
  done;
  check
    (Printf.sprintf
       "report and gate agree on 12 frozen designs (%d ready, %d held, %d refused)"
       !seen_ready
       !seen_hold
       !refused)
    (!split = [] && !seen_ready > 2 && !seen_hold > 2)
;;

(* One random edit of the frozen text: a line dropped, doubled or swapped, or a digit
   changed. *)
let edit r text =
  let lines = Array.of_list (String.split_on_char '\n' text) in
  let n = Array.length lines - 1 in
  let i = Random.State.int r n
  and j = Random.State.int r n in
  match Random.State.int r 4 with
  | 0 -> List.filteri (fun k _ -> k <> i) (Array.to_list lines) |> String.concat "\n"
  | 1 ->
    Array.to_list lines
    |> List.mapi (fun k l -> if k = i then [ l; l ] else [ l ])
    |> List.concat
    |> String.concat "\n"
  | 2 ->
    let t = lines.(i) in
    lines.(i) <- lines.(j);
    lines.(j) <- t;
    String.concat "\n" (Array.to_list lines)
  | _ ->
    let b = Bytes.of_string text in
    let rec go () =
      let k = Random.State.int r (Bytes.length b) in
      match Bytes.get b k with
      | '0' .. '9' as c ->
        Bytes.set
          b
          k
          (Char.chr (48 + ((Char.code c - 48 + 1 + Random.State.int r 8) mod 10)))
      | _ -> go ()
    in
    go ();
    Bytes.to_string b
;;

let tampering r =
  let m = Fx.build Fx.default in
  let text = Mf.render m in
  let digest = Mf.digest m in
  let changed = ref 0
  and parsed = ref 0
  and cleared = ref 0 in
  for _ = 1 to 150 do
    let t = edit r text in
    if t <> text
    then (
      incr changed;
      match Mf.parse t with
      | Error _ -> ()
      | Ok m' ->
        incr parsed;
        if clears ~digest m' then incr cleared)
  done;
  check
    (Printf.sprintf
       "%d edits of the frozen text, %d still read, %d cleared under the recorded digest"
       !changed
       !parsed
       !cleared)
    (!changed > 100 && !cleared = 0)
;;

let () =
  let r = Random.State.make [| 23; 14 |] in
  agreement r;
  tampering r;
  let m = Fx.build Fx.default in
  check "the fixture is ready and clears" (ready m = Some true && clears m);
  (match witness with
   | `Assoc l ->
     List.iter
       (fun (k, _) ->
          let less = `Assoc (List.filter (fun (k', _) -> k' <> k) l) in
          let ok = ready ~witness:less m in
          (* The count of disagreements is shown; the verdict is what gates. *)
          if k <> "discrepancies"
          then check ("a witness without its " ^ k ^ " is not ready") (ok <> Some true))
       l);
  let contradictory =
    match witness with
    | `Assoc l ->
      `Assoc
        (("discrepancies", `Assoc [ "price", `Int 4 ])
         :: List.remove_assoc "discrepancies" l)
  in
  Printf.printf
    "%s freeze report: a witness that counts disagreements and still says pass is ready\n"
    (if ready ~witness:contradictory m = Some true then "GAP  " else "fixed");
  if !failures > 0 then exit 1
;;

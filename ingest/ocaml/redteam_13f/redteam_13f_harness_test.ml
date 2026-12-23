(* Attacks on the two-stage 13F harness: later filings, edits after the freeze, and worlds
   where nothing predicts anything. Synthetic only; see wiki/systems/red-team-w23.md. *)

open Rt_13f_harness
module D = Thirteenf_data

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let decisions d s =
  List.concat_map (fun (w : H.frozen_window) -> w.f_decisions) (H.freeze d s).f_windows
;;

(* Everything a decision asserts, except which timing stratum it is reported in. *)
let told (x : H.decision) =
  x.d_issuer, x.d_at, x.d_side, List.sort compare x.d_families, x.d_predictions, x.d_score
;;

(* A decision made by [t] must be the one made had nothing after [t] ever been filed. *)
let hindsight name s seeds =
  let compared = ref 0
  and moved = ref 0 in
  List.iter
    (fun seed ->
       with_extract
         { W.default with seed; families = 100; securities = 120; quarters = 4 }
         (fun load ->
            let d = load s in
            let all = decisions d s in
            let ats =
              Array.of_list
                (List.sort_uniq compare (List.map (fun (x : H.decision) -> x.d_at) all))
            in
            let n = Array.length ats in
            List.iter
              (fun k ->
                 let t = ats.(n * k / 6) in
                 let by l =
                   List.sort
                     compare
                     (List.filter_map
                        (fun (x : H.decision) ->
                           if x.d_at <= t then Some (told x) else None)
                        l)
                 in
                 let full = by all
                 and then_ = by (decisions (D.known_by d t) s) in
                 compared := !compared + List.length full;
                 if full <> then_
                 then
                   moved
                   := !moved
                      + List.length (List.filter (fun x -> not (List.mem x then_)) full)
                      + List.length (List.filter (fun x -> not (List.mem x full)) then_))
              [ 1; 2; 3; 4; 5 ]))
    seeds;
  check
    (Printf.sprintf
       "%s: %d decisions are the same without later filings (%d moved)"
       name
       !compared
       !moved)
    (!compared > 100 && !moved = 0)
;;

let replace_first ~sub ~by s =
  let n = String.length sub in
  let rec at i = if String.sub s i n = sub then i else at (i + 1) in
  let i = at 0 in
  String.sub s 0 i ^ by ^ String.sub s (i + n) (String.length s - i - n)
;;

let () =
  let s = settings ~families:R.Supplied_families ~near:true in
  hindsight "disclosed links and copies" s [ 1; 2 ];
  hindsight "every filer a family" (List.assoc "every filer a family" cases) [ 3 ];
  with_extract
    { W.default with families = 100; securities = 120; quarters = 4 }
    (fun load ->
       let d = load s in
       let text = Yojson.Safe.to_string (H.frozen_to_json (H.freeze d s)) in
       let refused d s frozen_text =
         match H.score d s ~frozen_text with
         | (_ : H.report) -> false
         | exception H.Frozen_differs _ -> true
       in
       check "the untouched frozen file is scored" (not (refused d s text));
       check
         "one prediction turned round after the freeze is refused"
         (refused d s (replace_first ~sub:{|"graph":"up"|} ~by:{|"graph":"down"|} text));
       check
         "a setting changed after the freeze is refused"
         (refused d { s with when_silent = H.Abstain } text);
       check
         "a gate convention chosen after the freeze is refused"
         (refused
            d
            { s with
              gates =
                { Thirteenf_gates.unresolved with
                  tie_credit = Some Thirteenf_gates.No_credit
                }
            }
            text);
       check
         "an input file changed after the freeze is refused"
         (refused
            { d with digests = List.map (fun (n, _) -> n, String.make 64 '0') d.digests }
            s
            text));
  (* Two standard errors at about 1,500 decisions are 2.6 points. *)
  let get = run ~seeds:[ 1; 2; 3; 4; 5 ] ~families:300 cases in
  let last = "disclosed links and copies" in
  List.iter
    (fun arm ->
       let c = get last arm in
       let _, _, n = c in
       let a = accuracy c in
       check
         (Printf.sprintf "nothing to find: %s is right %.1f%% of %d" arm a n)
         (n > 1_000 && Float.abs (a -. 50.) < 4.))
    arms_shown;
  if !failures > 0 then exit 1
;;

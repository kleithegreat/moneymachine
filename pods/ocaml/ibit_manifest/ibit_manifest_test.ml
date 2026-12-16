(* Synthetic checks for Ibit_manifest: determinism, injective encoding, section-level change
   detection across a simulated target join, validation of code and input identity, and
   the text round trip. Every value is constructed here; nothing is read from disk. *)

open Ibit_manifest

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

(* Replace the first occurrence of [a] in [s]; [s] unchanged when absent. *)
let replace_first s a b =
  let n = String.length s
  and k = String.length a in
  let rec find i =
    if i + k > n then None else if String.sub s i k = a then Some i else find (i + 1)
  in
  match find 0 with
  | None -> s
  | Some i -> String.sub s 0 i ^ b ^ String.sub s (i + k) (n - i - k)
;;

let hex64 c = String.make 64 c
let rev = String.make 40 'a'
let code0 = { rev; target = ".#mmpods"; dirty = false }
let day = 86_400_000
let t0 = Hl_flow_shock.days_of_civil 2026 6 16 * day

let inp path c =
  { path
  ; sha256 = hex64 c
  ; bytes = 1024
  ; license = "synthetic-cc0"
  ; first_ms = t0
  ; last_ms = t0 + 3_599_999
  }
;;

let inputs0 = [ inp "fills/20260616/00" '1'; inp "books/20260616/00" '2' ]

let given0 =
  [ Config, [ [ "min_usd"; "3000000" ]; [ "ratio_min"; "16" ] ]
  ; Calendar, [ [ "2026-06-16"; "slow"; "week"; "2950" ] ]
  ; Events, [ [ "1"; int_cell (t0 + 50_000); "up" ] ]
  ; Policies, [ [ "b0"; "admitted"; "0" ] ]
  ; Matches, [ [ "1"; "r"; "7" ] ]
  ; Exclusions, []
  ; Design, [ [ "rows"; "1" ] ]
  ]
;;

let ok = function
  | Ok x -> x
  | Error es -> failwith (String.concat "; " (List.map error_name es))
;;

let m0 = ok (make code0 inputs0 given0)

let errs code inputs given =
  match make code inputs given with
  | Ok _ -> []
  | Error es -> List.map error_name es
;;

let replace k rs given = List.map (fun (k', r) -> if k' = k then k', rs else k', r) given

let () =
  (* Determinism and canonical input order. *)
  let m1 = ok (make code0 (List.rev inputs0) (List.rev given0)) in
  check "same content, any argument order: same digest" (digest m0 = digest m1);
  check
    "inputs sorted by path"
    (List.map (fun i -> i.path) (inputs m0) = [ "books/20260616/00"; "fills/20260616/00" ]);
  check "digest is 64 lowercase hex" (String.length (digest m0) = 64);
  check
    "known-answer digest (pins the encoding)"
    (digest m0 = "13f652c5926cbdefad11bf1897e281ac417c74fc71001bec09f4eb378272fdee");
  (* Row order is frozen content. *)
  let swapped =
    replace Config [ [ "ratio_min"; "16" ]; [ "min_usd"; "3000000" ] ] given0
  in
  check
    "row order changes the digest"
    (digest (ok (make code0 inputs0 swapped)) <> digest m0)
;;

let () =
  (* Injectivity of the cell encoding. *)
  let d rs = digest (ok (make code0 inputs0 (replace Exclusions rs given0))) in
  check "cell boundary: [ab;c] vs [a;bc]" (d [ [ "ab"; "c" ] ] <> d [ [ "a"; "bc" ] ]);
  check "empty row vs one empty cell" (d [ [] ] <> d [ [ "" ] ]);
  check "no rows vs one empty row" (d [] <> d [ [] ]);
  check "tab inside a cell vs two cells" (d [ [ "a\tb" ] ] <> d [ [ "a"; "b" ] ]);
  check "newline inside a cell vs two rows" (d [ [ "a\nb" ] ] <> d [ [ "a" ]; [ "b" ] ]);
  check "literal %09 vs tab" (d [ [ "%09" ] ] <> d [ [ "\t" ] ]);
  check "exact float cell" (float_cell 0.1 = Some "0x1.999999999999ap-4");
  check "0.1+0.2 and 0.3 render differently" (float_cell (0.1 +. 0.2) <> float_cell 0.3);
  check
    "nonfinite float refused"
    (float_cell Float.nan = None && float_cell infinity = None)
;;

let () =
  (* Freeze before the target join, verify after: every section is watched. *)
  let f = freeze m0 in
  check "frozen digest is the manifest digest" (frozen_digest f = digest m0);
  check "unchanged run verifies" (verify f m0 = Ok ());
  let mutated k rs = verify f (ok (make code0 inputs0 (replace k rs given0))) in
  check
    "exclusion added after seeing outcomes is caught"
    (mutated Exclusions [ [ "1"; "dropped_after_join" ] ] = Error [ Exclusions ]);
  check
    "match swapped after the join is caught"
    (mutated Matches [ [ "1"; "r"; "8" ] ] = Error [ Matches ]);
  check "event removed is caught" (mutated Events [] = Error [ Events ]);
  check
    "config threshold edited is caught"
    (mutated Config [ [ "min_usd"; "2500000" ]; [ "ratio_min"; "16" ] ] = Error [ Config ]);
  check "calendar edited is caught" (mutated Calendar [] = Error [ Calendar ]);
  check "policy edited is caught" (mutated Policies [] = Error [ Policies ]);
  check "design edited is caught" (mutated Design [] = Error [ Design ]);
  let other_input = [ inp "fills/20260616/00" '3'; inp "books/20260616/00" '2' ] in
  check
    "input bytes changed is caught"
    (verify f (ok (make code0 other_input given0)) = Error [ Inputs ]);
  check
    "code revision changed is caught"
    (verify f (ok (make { code0 with rev = String.make 40 'b' } inputs0 given0))
     = Error [ Code ]);
  check
    "two changes both named, in fixed order"
    (verify f (ok (make code0 inputs0 (replace Design [] (replace Config [] given0))))
     = Error [ Config; Design ])
;;

let () =
  (* Validation. *)
  check
    "dirty tree refused"
    (errs { code0 with dirty = true } inputs0 given0 = [ "dirty_tree" ]);
  check
    "raw path flake reference refused"
    (errs { code0 with target = "path:." } inputs0 given0 = [ "bad_target \"path:.\"" ]);
  check
    "short revision refused"
    (errs { code0 with rev = "abc123" } inputs0 given0 = [ "bad_rev \"abc123\"" ]);
  check
    "uppercase hash refused"
    (errs code0 [ { (inp "x" '1') with sha256 = String.make 64 'A' } ] given0
     = [ "bad_sha256 x" ]);
  check
    "missing license refused"
    (errs code0 [ { (inp "x" '1') with license = " " } ] given0 = [ "missing_license x" ]);
  check
    "negative size refused"
    (errs code0 [ { (inp "x" '1') with bytes = -1 } ] given0 = [ "bad_bytes x" ]);
  check
    "inverted span refused"
    (errs code0 [ { (inp "x" '1') with first_ms = t0 + 1; last_ms = t0 } ] given0
     = [ "bad_span x" ]);
  let e = Hl_flow_shock.embargo_ms in
  check
    "input reaching the protected window refused"
    (errs code0 [ { (inp "x" '1') with last_ms = e } ] given0 = [ "protected_input x" ]);
  check
    "input ending 1 ms before the protected window accepted"
    (errs code0 [ { (inp "x" '1') with last_ms = e - 1 } ] given0 = []);
  check
    "duplicate path refused"
    (errs code0 [ inp "x" '1'; inp "x" '2' ] given0 = [ "duplicate_input x" ]);
  check
    "identical bytes under two paths accepted (empty hours are legitimate)"
    (errs code0 [ inp "x" '1'; inp "y" '1' ] given0 = []);
  check
    "missing section refused"
    (errs code0 inputs0 (List.remove_assoc Design given0) = [ "missing_section design" ]);
  check
    "repeated section refused"
    (errs code0 inputs0 ((Design, []) :: given0) = [ "repeated_section design" ]);
  check
    "reserved section refused"
    (errs code0 inputs0 ((Inputs, []) :: given0) = [ "reserved_section inputs" ]);
  check
    "every error reported at once"
    (List.length (errs { code0 with dirty = true; rev = "x" } [ inp "x" 'Z' ] []) = 10)
;;

let () =
  (* Text round trip. *)
  let tricky =
    replace Exclusions [ [ "100%"; "a\tb"; "line\nbreak\r" ]; []; [ "" ] ] given0
  in
  let m = ok (make code0 inputs0 tricky) in
  (match parse (render m) with
   | Ok m' ->
     check "round trip keeps the digest" (digest m' = digest m);
     check "round trip keeps the rows" (rows m' Exclusions = rows m Exclusions)
   | Error e -> check ("round trip parses: " ^ e) false);
  let text = render m0 in
  let edit a b = replace_first text a b in
  check "unknown escape refused" (Result.is_error (parse (edit "> 1\tr\t7" "> 1%7Fr\t7")));
  check "trailing text refused" (Result.is_error (parse (text ^ "extra\n")));
  check "truncated text refused" (Result.is_error (parse (String.sub text 0 40)));
  check
    "edited protected input refused"
    (Result.is_error
       (parse (edit (int_cell (t0 + 3_599_999)) (int_cell Hl_flow_shock.embargo_ms))));
  check
    "inputs out of canonical order refused"
    (let lines = String.split_on_char '\n' text in
     let books =
       List.find (fun l -> String.length l > 7 && String.sub l 0 7 = "> books") lines
     and fills =
       List.find (fun l -> String.length l > 7 && String.sub l 0 7 = "> fills") lines
     in
     let swapped =
       List.map
         (fun l -> if l = books then fills else if l = fills then books else l)
         lines
     in
     Result.is_error (parse (String.concat "\n" swapped)));
  check
    "non-canonical integer refused"
    (Result.is_error (parse (edit "\t1024\t" "\t0x400\t")));
  check "other format refused" (Result.is_error (parse "mm-ibit-manifest/2\n"));
  (* PR 43 findings: one manifest, one text. *)
  let header =
    List.find
      (fun l -> String.length l > 15 && String.sub l 0 15 = "section config ")
      (String.split_on_char '\n' text)
  in
  let count = String.sub header 15 (String.length header - 15) in
  check "canonical section count parses" (Result.is_ok (parse (edit header header)));
  List.iter
    (fun spelled ->
       check
         ("section count " ^ spelled ^ " refused")
         (Result.is_error (parse (edit header ("section config " ^ spelled)))))
    [ "0x" ^ count
    ; "0b" ^ count
    ; "0o" ^ count
    ; "0u" ^ count
    ; "+" ^ count
    ; "0" ^ count
    ; count ^ "_"
    ; "-0"
    ];
  (* Input-row integers share the reader: bytes 1024 respelled. *)
  List.iter
    (fun spelled ->
       check
         ("input bytes " ^ spelled ^ " refused")
         (Result.is_error (parse (edit "\t1024\t" ("\t" ^ spelled ^ "\t")))))
    [ "0x400"; "0b10000000000"; "0o2000"; "0u1024"; "+1024"; "01024"; "1_024" ];
  List.iter
    (fun target ->
       check
         (Printf.sprintf "target %S refused" target)
         (errs { code0 with target } inputs0 given0
          = [ "bad_target " ^ Printf.sprintf "%S" target ]))
    [ ".#mm\tpods"
    ; ".#mm\npods"
    ; ".#mm\\pods"
    ; ".#mm\rpods"
    ; ".#mm\x7fpods"
    ; ".#mm\xc3\xa9"
    ];
  check
    "plain target with dashes accepted"
    (errs { code0 with target = ".#pod-experiments" } inputs0 given0 = []);
  check
    "canonical digest unchanged by the stricter reader"
    (match parse text with
     | Ok m -> digest m = digest m0
     | Error _ -> false)
;;

let () =
  if !failures > 0
  then (
    Printf.printf "%d ibit_manifest checks failed\n" !failures;
    exit 1)
  else print_endline "all ibit_manifest checks passed"
;;

(* Generated adversarial fixtures for Ibit_manifest (PR 38): random manifests with hostile
   cells, the text round trip, every proper prefix and single-byte edit of a rendering,
   argument order, change naming after random mutations, and hostile code and input
   identities. The owner's tests use one hand-built manifest; these draw many. *)

open Adv
module Mf = Ibit_manifest
module H = Hl_flow_shock

let day = 86_400_000
let t0 = H.days_of_civil 2026 6 16 * day
let caller_kinds = List.filter (fun k -> k <> Mf.Code && k <> Mf.Inputs) Mf.kinds
let hexc = "0123456789abcdef"
let hex st n = String.init n (fun _ -> hexc.[Random.State.int st 16])
let code0 st = { Mf.rev = hex st 40; target = ".#mmpods"; dirty = false }

(* Cells that stress the escaping: its own escape sequences written literally, the four
   escaped bytes, row and section markers, spaces and non-ASCII. *)
let atoms =
  [ ""
  ; " "
  ; "%"
  ; "%25"
  ; "%09"
  ; "%0A"
  ; "%%"
  ; "\t"
  ; "\n"
  ; "\r"
  ; "\r\n"
  ; ">"
  ; "> "
  ; "section Config 1"
  ; "mm-ibit-manifest/1"
  ; "0x1.999999999999ap-4"
  ; "é"
  ; "\000"
  ; "a"
  ; "42"
  ]
;;

let cell st =
  String.concat "" (List.init (Random.State.int st 4) (fun _ -> pick st atoms))
;;

let rows st =
  List.init (Random.State.int st 4) (fun _ ->
    List.init (Random.State.int st 4) (fun _ -> cell st))
;;

let given st = List.map (fun k -> k, rows st) caller_kinds

let input st i =
  let first = t0 + Random.State.full_int st (100 * day) in
  { Mf.path = Printf.sprintf "fills/%d/%s" i (cell st)
  ; sha256 = hex st 64
  ; bytes = Random.State.int st 1_000_000
  ; license = "synthetic-cc0"
  ; first_ms = first
  ; last_ms = first + Random.State.int st 3_600_000
  }
;;

let inputs st = List.init (Random.State.int st 5) (input st)

let make_ok c i g =
  match Mf.make c i g with
  | Ok m -> Some m
  | Error _ -> None
;;

let test_round_trip () =
  let st = rng "manifest-round-trip" in
  let built = ref 0
  and kept = ref 0
  and canonical = ref 0 in
  for _ = 1 to 400 do
    match make_ok (code0 st) (inputs st) (given st) with
    | None -> ()
    | Some m ->
      incr built;
      (match Mf.parse (Mf.render m) with
       | Ok m' ->
         if
           Mf.digest m' = Mf.digest m
           && List.for_all (fun k -> Mf.rows m' k = Mf.rows m k) Mf.kinds
           && Mf.inputs m' = Mf.inputs m
         then incr kept;
         if Mf.render m' = Mf.render m then incr canonical
       | Error _ -> ())
  done;
  check "400 generated manifests are all valid" (!built = 400);
  check "hostile cells survive the text round trip with the same digest" (!kept = !built);
  check "re-rendering a parsed manifest gives the same text" (!canonical = !built)
;;

(* Two different contents never share a digest, and a section's digest moves only with
   its own rows. *)
let test_injective () =
  let st = rng "manifest-injective" in
  let c = code0 st in
  let seen = Hashtbl.create 1024 in
  let collisions = ref 0 in
  for _ = 1 to 600 do
    let g = given st in
    match make_ok c [] g with
    | None -> ()
    | Some m ->
      let key = List.map (fun k -> Mf.rows m k) caller_kinds in
      (match Hashtbl.find_opt seen (Mf.digest m) with
       | Some key' when key' <> key -> incr collisions
       | _ -> Hashtbl.replace seen (Mf.digest m) key)
  done;
  check "600 random contents: equal digests only for equal rows" (!collisions = 0);
  let swapped = ref 0 in
  for _ = 1 to 200 do
    let g = given st in
    let k = pick st caller_kinds in
    let rs = List.assoc k g in
    let rs' = shuffle st rs in
    if rs' <> rs
    then (
      let g' = List.map (fun (k', r) -> if k' = k then k', rs' else k', r) g in
      match make_ok c [] g, make_ok c [] g' with
      | Some a, Some b -> if Mf.digest a = Mf.digest b then incr swapped
      | _ -> incr swapped)
  done;
  check "reordering a section's rows always changes the digest" (!swapped = 0)
;;

let test_order () =
  let st = rng "manifest-order" in
  let same = ref true in
  for _ = 1 to 200 do
    let c = code0 st
    and i = inputs st
    and g = given st in
    match make_ok c i g, make_ok c (shuffle st i) (shuffle st g) with
    | Some a, Some b ->
      if Mf.digest a <> Mf.digest b || Mf.render a <> Mf.render b then same := false
    | _ -> same := false
  done;
  check "input and section argument order never changes the manifest" !same
;;

let test_verify () =
  let st = rng "manifest-verify" in
  let exact = ref true in
  for _ = 1 to 300 do
    let c = code0 st
    and i = inputs st
    and g = given st in
    match make_ok c i g with
    | None -> exact := false
    | Some m ->
      let f = Mf.freeze m in
      let chosen = List.filter (fun _ -> Random.State.int st 3 = 0) caller_kinds in
      let g' =
        List.map
          (fun (k, r) -> if List.mem k chosen then k, [ "changed" ] :: r else k, r)
          g
      in
      let c', code_changed =
        if Random.State.int st 4 = 0
        then { c with Mf.rev = hex st 40 }, true
        else c, false
      in
      let i', inputs_changed =
        match i with
        | x :: tl when Random.State.int st 4 = 0 ->
          { x with Mf.bytes = x.Mf.bytes + 1 } :: tl, true
        | _ -> i, false
      in
      let expected =
        List.filter
          (fun k ->
             List.mem k chosen
             || (k = Mf.Code && code_changed)
             || (k = Mf.Inputs && inputs_changed))
          Mf.kinds
      in
      (match make_ok c' i' g' with
       | None -> exact := false
       | Some m' ->
         let got =
           match Mf.verify f m' with
           | Ok () -> []
           | Error ks -> ks
         in
         if List.sort compare got <> List.sort compare expected then exact := false)
  done;
  check "verify names exactly the sections that changed, over 300 mutations" !exact
;;

(* Every proper prefix is refused, and every single-byte edit is either refused or names a
   section that changed; a parsed edit never carries an invalid input or a dirty tree. *)
let test_damage () =
  let st = rng "manifest-damage" in
  let c = code0 st in
  let i = [ input st 0; input st 1 ] in
  let g = given st in
  match make_ok c i g with
  | None -> check "damage fixture builds" false
  | Some m ->
    let text = Mf.render m in
    check
      "every proper prefix of a rendering is refused"
      (List.for_all (fun p -> Result.is_error (Mf.parse p)) (prefixes text));
    let f = Mf.freeze m in
    let raised = ref 0
    and silent = ref 0
    and invalid = ref 0 in
    let bytes = [ '\t'; '\n'; '\r'; '%'; ' '; '>'; '0'; '9'; 'a'; 'f'; 'x'; '-'; '+' ] in
    String.iteri
      (fun pos ch ->
         List.iter
           (fun b ->
              if b <> ch
              then (
                let edited = Bytes.of_string text in
                Bytes.set edited pos b;
                match Mf.parse (Bytes.to_string edited) with
                | exception _ -> incr raised
                | Error _ -> ()
                | Ok m' ->
                  if Mf.verify f m' = Ok () && Mf.render m' <> text then incr silent;
                  if
                    (Mf.code m').Mf.dirty
                    || List.exists
                         (fun x -> x.Mf.last_ms >= H.embargo_ms || x.Mf.first_ms < 0)
                         (Mf.inputs m')
                  then incr invalid))
           bytes)
      text;
    check "no single-byte edit makes the parser raise" (!raised = 0);
    check "no accepted edit leaves every section digest unchanged" (!silent = 0);
    check "no accepted edit carries an invalid input or a dirty tree" (!invalid = 0)
;;

(* Section counts are written as plain decimals; [int_of_string] also reads [0x], [0b],
   [0o], [0u], [+] and [_] forms, so an edited count can carry a different text for the
   same manifest. Digests are unaffected (they are computed from rows), so this is about
   [parse] being the exact inverse of [render], not about change detection. *)
let test_counts () =
  let st = rng "manifest-counts" in
  match make_ok (code0 st) [] (List.map (fun k -> k, [ [ "x" ] ]) caller_kinds) with
  | None -> check "count fixture builds" false
  | Some m ->
    let text = Mf.render m in
    let variants = [ "0x1"; "0b1"; "0o1"; "0u1"; "+1"; "1_"; "01" ] in
    let accepted =
      List.filter
        (fun v ->
           let edited =
             String.concat
               "\n"
               (List.map
                  (fun l -> if l = "section Config 1" then "section Config " ^ v else l)
                  (String.split_on_char '\n' text))
           in
           Result.is_ok (Mf.parse edited))
        variants
    in
    known
      ~pr:"PR38"
      ("row counts must be plain decimals; also accepted: " ^ String.concat " " accepted)
      (accepted = [])
;;

let test_hostile_identity () =
  let st = rng "manifest-identity" in
  let base = input st 0 in
  let g = given st in
  let c = code0 st in
  let e = H.embargo_ms in
  check
    "input ending 1 ms before the protected window is accepted"
    (Result.is_ok (Mf.make c [ { base with Mf.first_ms = e - 10; last_ms = e - 1 } ] g));
  List.iter
    (fun (label, first, last) ->
       let r = Mf.make c [ { base with Mf.first_ms = first; last_ms = last } ] g in
       check
         ("input " ^ label ^ " is refused as protected")
         (match r with
          | Error es ->
            List.exists
              (function
                | Mf.Protected_input _ -> true
                | _ -> false)
              es
          | Ok _ -> false))
    [ "ending at the window start", e - 10, e
    ; "inside the window", e + day, e + (2 * day)
    ; "ending at max_int", t0, max_int
    ];
  let all_fail xs mk =
    List.for_all (fun x -> Result.is_error (Mf.make c [ mk x ] g)) xs
  in
  check
    "malformed digests are refused"
    (all_fail
       [ ""
       ; String.make 63 'a'
       ; String.make 65 'a'
       ; String.make 64 'A'
       ; String.make 64 'g'
       ; String.make 63 'a' ^ " "
       ; String.make 63 'a' ^ "\n"
       ]
       (fun s -> { base with Mf.sha256 = s }));
  check
    "blank licenses are refused"
    (all_fail [ ""; " "; "\t"; "\n"; " \r\n " ] (fun l -> { base with Mf.license = l }));
  check
    "negative sizes and spans are refused"
    (all_fail
       [ { base with Mf.bytes = -1 }
       ; { base with Mf.bytes = min_int }
       ; { base with Mf.first_ms = -1 }
       ; { base with Mf.first_ms = min_int; last_ms = min_int }
       ; { base with Mf.first_ms = base.Mf.last_ms + 1 }
       ]
       Fun.id);
  check
    "a repeated path is refused"
    (match Mf.make c [ base; { base with Mf.sha256 = hex st 64 } ] g with
     | Error es ->
       List.exists
         (function
           | Mf.Duplicate_input _ -> true
           | _ -> false)
         es
     | Ok _ -> false);
  let bad_code =
    [ { c with Mf.rev = "" }
    ; { c with Mf.rev = String.make 39 'a' }
    ; { c with Mf.rev = String.make 40 'A' }
    ; { c with Mf.rev = String.make 40 'z' }
    ; { c with Mf.target = "path:." }
    ; { c with Mf.target = "path:./x#mmpods" }
    ; { c with Mf.target = "." }
    ; { c with Mf.target = "" }
    ; { c with Mf.target = ".#" }
    ; { c with Mf.target = ".#mm pods" }
    ; { c with Mf.dirty = true }
    ]
  in
  check
    "bad revisions, raw-path or malformed targets and dirty trees are refused"
    (List.for_all (fun c -> Result.is_error (Mf.make c [] g)) bad_code);
  let odd_targets =
    [ ".#mm\tpods"; ".#mm\npods"; ".#mm\rpods"; ".#\000"; ".#mm\\pods" ]
  in
  let accepted =
    List.filter
      (fun t -> Result.is_ok (Mf.make { c with Mf.target = t } [] g))
      odd_targets
  in
  known
    ~pr:"PR38"
    ("targets with control characters or backslashes are refused; accepted: "
     ^ String.concat " " (List.map String.escaped accepted))
    (accepted = []);
  let sections =
    [ List.tl g; g @ [ List.hd g ]; (Mf.Code, []) :: g; (Mf.Inputs, []) :: g; [] ]
  in
  check
    "missing, repeated or reserved sections are refused"
    (List.for_all (fun g -> Result.is_error (Mf.make c [] g)) sections);
  check
    "hostile identities never make make raise"
    (List.for_all (fun c -> no_raise (fun () -> Mf.make c [ base ] g)) (c :: bad_code))
;;

let test_cells () =
  let st = rng "manifest-cells" in
  let exact = ref true in
  for _ = 1 to 2000 do
    let x = Int64.float_of_bits (Random.State.bits64 st) in
    match Mf.float_cell x with
    | None -> if Float.is_finite x then exact := false
    | Some s ->
      if not (Float.is_finite x)
      then exact := false
      else (
        match float_of_string_opt s with
        | Some y -> if Int64.bits_of_float y <> Int64.bits_of_float x then exact := false
        | None -> exact := false)
  done;
  check "float cells read back bit-exactly; non-finite floats have no cell" !exact;
  check "-0.0 and 0.0 get different cells" (Mf.float_cell (-0.0) <> Mf.float_cell 0.0);
  check
    "int cells read back at the native extremes"
    (List.for_all
       (fun n -> int_of_string (Mf.int_cell n) = n)
       [ 0; -1; max_int; min_int; 1 lsl 53; -(1 lsl 53) ])
;;

let () =
  test_round_trip ();
  test_injective ();
  test_order ();
  test_verify ();
  test_damage ();
  test_counts ();
  test_hostile_identity ();
  test_cells ();
  finish "adv_manifest"
;;

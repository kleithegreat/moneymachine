(* Thirteenf_family on synthetic fixtures only: invented CIKs, CRDs, file numbers, names and CUSIPs; no SEC data. *)

open Support
open Thirteenf_family

let cik n = Printf.sprintf "%010d" n
let a = cik 1001
let b = cik 1002
let c = cik 1003
let d = cik 1004
let e = cik 1005

(* 2025-01-01T00:00:00Z plus whole days. *)
let day n = 1735689600 + (n * 86400)
let pt t = { Thirteenf.basis = Thirteenf.Local_receipt; lo = t; hi = t }
let proxy lo hi = { Thirteenf.basis = Thirteenf.Filing_date_proxy; lo; hi }

let fact ?(from = day 0) ?until ?(known = pt (day 1)) id relation =
  { id; relation; valid_from = from; valid_until = until; known; source = "synthetic" }
;;

let shared ?from ?until ?known id x y =
  fact ?from ?until ?known id (Shared_discretion { a = x; b = y })
;;

let members = function
  | Assigned m -> Some m.members
  | Ambiguous _ | Invalid _ -> None
;;

let fam ?valid_at g t x = family_at g ~known_at:t ?valid_at x

let test_basic () =
  let g = build [ shared "s1" a b ] in
  expect "basic: linked after known" (members (fam g (day 2) a) = Some [ a; b ]);
  expect "basic: unlinked CIK is a family of one" (members (fam g (day 2) c) = Some [ c ]);
  (match fam g (day 2) c with
   | Assigned m ->
     expect "basic: a family of one has no evidence" (m.evidence = [] && m.label = c)
   | _ -> expect "basic: singleton assigned" false);
  (match fam g (day 2) b with
   | Assigned m ->
     expect "basic: label is the smallest member" (m.label = a && m.evidence = [ "s1" ])
   | _ -> expect "basic: b assigned" false);
  let ok, other = labels_at g ~known_at:(day 2) [ c; b; a ] in
  expect "basic: labels sorted" (ok = [ a, a; b, a; c, c ] && other = [])
;;

let test_late_link () =
  (* Valid from day 0, disclosed on day 30 (interval [day 25, day 30] when proxy-dated). *)
  let g = build [ shared ~known:(pt (day 30)) "s1" a b ] in
  expect "late: unknown before disclosure" (members (fam g (day 10) a) = Some [ a ]);
  expect "late: known at hi (inclusive)" (members (fam g (day 30) a) = Some [ a; b ]);
  expect "late: one second before" (members (fam g (day 30 - 1) a) = Some [ a ]);
  expect
    "late: retrospective view after disclosure"
    (members (fam ~valid_at:(day 10) g (day 31) a) = Some [ a; b ]);
  let g = build [ shared ~known:(proxy (day 25) (day 30)) "s1" a b ] in
  (match fam g (day 27) a with
   | Assigned m ->
     expect
       "late: interval straddling t is possibly known, not applied"
       (m.members = [ a ] && m.possibly_known = [ "s1" ])
   | _ -> expect "late: proxy assigned" false);
  match fam g (day 24) a with
  | Assigned m -> expect "late: before lo, not even possibly known" (m.possibly_known = [])
  | _ -> expect "late: before lo assigned" false
;;

let test_valid_boundary () =
  let g = build [ shared ~from:(day 5) ~until:(day 20) "s1" a b ] in
  expect
    "valid: before from"
    (members (fam ~valid_at:(day 5 - 1) g (day 30) a) = Some [ a ]);
  expect "valid: at from" (members (fam ~valid_at:(day 5) g (day 30) a) = Some [ a; b ]);
  expect
    "valid: last second"
    (members (fam ~valid_at:(day 20 - 1) g (day 30) a) = Some [ a; b ]);
  expect
    "valid: until is exclusive"
    (members (fam ~valid_at:(day 20) g (day 30) a) = Some [ a ])
;;

let test_rename () =
  let g =
    build
      [ fact "n1" (Name { cik = a; name = "ALPHA CAPITAL" })
      ; fact
          ~from:(day 10)
          ~known:(pt (day 12))
          "n2"
          (Name { cik = a; name = "BETA CAPITAL" })
      ; fact "n3" (Name { cik = b; name = "BETA CAPITAL" })
      ]
  in
  expect "rename: old name" (name_at g ~known_at:(day 5) a = Named "ALPHA CAPITAL");
  expect
    "rename: rename not yet known"
    (name_at g ~known_at:(day 11) a = Named "ALPHA CAPITAL");
  expect "rename: new name" (name_at g ~known_at:(day 12) a = Named "BETA CAPITAL");
  expect
    "rename: retrospective old name"
    (name_at g ~known_at:(day 12) ~valid_at:(day 5) a = Named "ALPHA CAPITAL");
  expect "rename: unnamed" (name_at g ~known_at:(day 12) c = Unnamed);
  expect "rename: a shared name never links" (members (fam g (day 20) a) = Some [ a ]);
  let g =
    build
      [ fact "n1" (Name { cik = a; name = "ALPHA" })
      ; fact "n2" (Name { cik = a; name = "GAMMA" })
      ]
  in
  expect
    "rename: two names from one instant conflict"
    (name_at g ~known_at:(day 2) a
     = Conflicting_names { names = [ "ALPHA"; "GAMMA" ]; facts = [ "n1"; "n2" ] })
;;

let test_split_and_retract () =
  let g =
    build
      [ shared "s1" a b
      ; fact ~known:(pt (day 60)) "e1" (End { target = "s1"; at = day 50 })
      ; shared "s2" c d
      ; fact ~known:(pt (day 70)) "r1" (Retract { target = "s2" })
      ]
  in
  expect "split: end not yet known" (members (fam g (day 55) a) = Some [ a; b ]);
  expect "split: end known" (members (fam g (day 61) a) = Some [ a ]);
  expect
    "split: before the end, still linked"
    (members (fam ~valid_at:(day 45) g (day 61) a) = Some [ a; b ]);
  expect
    "retract: not backdated"
    (members (fam ~valid_at:(day 45) g (day 69) c) = Some [ c; d ]);
  expect
    "retract: never true once known"
    (members (fam ~valid_at:(day 45) g (day 70) c) = Some [ c ]);
  let g =
    build
      [ shared "s1" a b
      ; fact ~known:(pt (day 10)) "e1" (End { target = "s1"; at = day 20 })
      ; fact ~known:(pt (day 11)) "e2" (End { target = "s1"; at = day 30 })
      ; fact ~known:(pt (day 12)) "e3" (End { target = "s1"; at = day 20 })
      ]
  in
  expect
    "end: agreeing ends are fine"
    (members (fam ~valid_at:(day 5) g (day 10) a) = Some [ a; b ]);
  expect
    "end: conflicting ends are an error"
    (fam g (day 11) a
     = Invalid [ Conflicting_end { target = "s1"; ends = [ "e1"; "e2" ] } ]);
  expect "end: unrelated CIK unaffected" (members (fam g (day 11) c) = Some [ c ])
;;

let test_merger () =
  let g = build [ fact ~from:(day 10) "m1" (Merger { absorbed = a; successor = b }) ] in
  expect
    "merger: before effective"
    (members (fam ~valid_at:(day 5) g (day 20) a) = Some [ a ]);
  expect "merger: effective" (members (fam g (day 20) a) = Some [ a; b ]);
  let g =
    build
      [ fact "m1" (Merger { absorbed = a; successor = b })
      ; fact "m2" (Merger { absorbed = b; successor = c })
      ; fact ~known:(pt (day 5)) "m3" (Merger { absorbed = c; successor = a })
      ; shared "s1" d e
      ]
  in
  expect "merger: chain before cycle" (members (fam g (day 4) a) = Some [ a; b; c ]);
  expect "merger: cycle" (fam g (day 5) b = Invalid [ Merger_cycle [ a; b; c ] ]);
  expect "merger: cycle stays local" (members (fam g (day 5) d) = Some [ d; e ]);
  let g =
    build
      [ fact "m1" (Merger { absorbed = a; successor = b })
      ; fact "m2" (Merger { absorbed = a; successor = c })
      ]
  in
  expect
    "merger: two successors"
    (fam g (day 2) c
     = Invalid
         [ Conflicting_successor
             { absorbed = a; successors = [ b; c ]; facts = [ "m1"; "m2" ] }
         ])
;;

let test_separation () =
  let g =
    build
      [ fact "x1" (Separate { a; b = c })
      ; shared "s1" a b
      ; shared ~known:(pt (day 9)) "s2" b c
      ]
  in
  expect
    "separate: consistent before the joining link"
    (members (fam g (day 8) a) = Some [ a; b ]);
  expect
    "separate: contradicted by a path"
    (fam g (day 9) a
     = Invalid [ Conflicting_separation { separate = "x1"; path = [ "s1"; "s2" ] } ]);
  expect
    "separate: ends with its validity"
    (let g = build [ fact ~until:(day 5) "x1" (Separate { a; b }); shared "s1" a b ] in
     members (fam ~valid_at:(day 6) g (day 9) a) = Some [ a; b ])
;;

let test_identifiers () =
  let id ?known name x scheme value =
    fact ?known name (Identifier { cik = x; scheme; value })
  in
  let g = build [ id "i1" a Crd "777"; id "i2" b Crd "777" ] in
  (match fam g (day 2) a with
   | Assigned m ->
     expect "crd: shared CRD links" (m.members = [ a; b ] && m.evidence = [ "i1"; "i2" ])
   | _ -> expect "crd: assigned" false);
  let g = build [ id "i1" a File_number "028-1"; id "i2" b File_number "028-1" ] in
  (match fam g (day 2) a with
   | Ambiguous { partial; issues } ->
     expect
       "file number: collision is ambiguous and never a link"
       (partial.members = [ a ]
        && issues
           = [ Identifier_collision
                 { scheme = File_number
                 ; value = "028-1"
                 ; ciks = [ a; b ]
                 ; facts = [ "i1"; "i2" ]
                 }
             ])
   | _ -> expect "file number: ambiguous" false);
  let g =
    build
      [ id "i1" d File_number "028-9"
      ; fact "o1" (Other_manager { filer = c; other = Ref_id (File_number, "028-9") })
      ; fact "o2" (Other_manager { filer = e; other = Ref_id (File_number, "028-404") })
      ; id ~known:(pt (day 20)) "i2" b File_number "028-404"
      ]
  in
  expect
    "other manager: resolved by file number"
    (members (fam g (day 2) c) = Some [ c; d ]);
  (match fam g (day 2) e with
   | Ambiguous { partial; issues } ->
     expect
       "other manager: unresolved reference is ambiguous"
       (partial.members = [ e ]
        && issues
           = [ Unresolved_reference
                 { fact = "o2"; reference = Ref_id (File_number, "028-404") }
             ])
   | _ -> expect "other manager: ambiguous" false);
  expect
    "other manager: resolves once the identifier is known"
    (members (fam g (day 20) e) = Some [ b; e ]);
  let g =
    build
      [ id "i1" a File_number "028-1"
      ; id "i2" b File_number "028-1"
      ; fact "o1" (Other_manager { filer = c; other = Ref_id (File_number, "028-1") })
      ]
  in
  (match fam g (day 2) c with
   | Ambiguous { issues; _ } ->
     expect
       "other manager: colliding file number is an ambiguous reference"
       (issues
        = [ Ambiguous_reference
              { fact = "o1"; reference = Ref_id (File_number, "028-1"); ciks = [ a; b ] }
          ])
   | _ -> expect "other manager: ambiguous reference" false);
  let g = build [ fact "o1" (Other_manager { filer = a; other = Ref_cik b }) ] in
  expect "other manager: by CIK" (members (fam g (day 2) b) = Some [ a; b ])
;;

let test_build_rejects () =
  let invalid name facts =
    expect
      name
      (match build facts with
       | _ -> false
       | exception Invalid_fact _ -> true)
  in
  invalid "build: duplicate id" [ shared "s1" a b; shared "s1" a c ];
  invalid "build: malformed CIK" [ shared "s1" "1001" b ];
  invalid "build: self-link" [ shared "s1" a a ];
  invalid "build: self-merger" [ fact "m1" (Merger { absorbed = a; successor = a }) ];
  invalid
    "build: self other-manager"
    [ fact "o1" (Other_manager { filer = a; other = Ref_cik a }) ];
  invalid "build: missing target" [ fact "r1" (Retract { target = "nope" }) ];
  invalid
    "build: meta target"
    [ shared "s1" a b
    ; fact "r1" (Retract { target = "s1" })
    ; fact "r2" (Retract { target = "r1" })
    ];
  invalid "build: empty valid interval" [ shared ~from:(day 5) ~until:(day 5) "s1" a b ];
  invalid "build: inverted known" [ shared ~known:(proxy (day 5) (day 4)) "s1" a b ];
  invalid
    "build: empty identifier"
    [ fact "i1" (Identifier { cik = a; scheme = Crd; value = "" }) ];
  let fatal name f =
    expect
      name
      (match f () with
       | _ -> false
       | exception Thirteenf.Fatal _ -> true)
  in
  (* 2026-10-31T10:00:00Z: 2026-11-01 00:00 at UTC+14. *)
  let protected = 1793440800 in
  fatal "embargo: known" (fun () -> build [ shared ~known:(pt protected) "s1" a b ]);
  fatal "embargo: valid until" (fun () -> build [ shared ~until:protected "s1" a b ]);
  fatal "embargo: end" (fun () ->
    build [ shared "s1" a b; fact "e1" (End { target = "s1"; at = protected }) ]);
  fatal "embargo: query" (fun () -> family_at (build []) ~known_at:protected a);
  expect
    "embargo: one second before is readable"
    (members
       (family_at
          (build [ shared ~known:(pt (protected - 1)) "s1" a b ])
          ~known_at:(protected - 1)
          a)
     = Some [ a; b ])
;;

let test_duplicates () =
  let g = build [ shared "s1" d e ] in
  let family x = family_at g ~known_at:(day 2) x in
  let p = [ "AAAAAAAA8", "100"; "BBBBBBBB6", "50" ] in
  let found =
    duplicate_portfolios
      ~family
      [ a, p
      ; b, List.rev p
      ; c, [ "AAAAAAAA8", "101"; "BBBBBBBB6", "50" ]
      ; d, [ "CCCCCCCC4", "1" ]
      ; e, [ "CCCCCCCC4", "1" ]
      ; cik 1006, []
      ; cik 1007, []
      ]
  in
  expect
    "duplicates: exact and same-CUSIP groups across families; one family and empty \
     skipped"
    (found
     = [ { exact = true; ciks = [ a; b ]; families = [ a; b ]; positions = 2 }
       ; { exact = false; ciks = [ a; b; c ]; families = [ a; b; c ]; positions = 2 }
       ])
;;

(* A deterministic generator: the same cases on every run. *)
let rng = ref 12345

let rand n =
  rng := ((!rng * 1103515245) + 12345) land 0x3fffffff;
  !rng mod n
;;

let random_fact i ~t_min ~t_max =
  let x () = cik (2000 + rand 12) in
  let pair () =
    let p = x () in
    let rec q () =
      let v = x () in
      if v = p then q () else v
    in
    p, q ()
  in
  let lo = t_min + rand (t_max - t_min) in
  let hi = lo + rand (3 * 86400) in
  let known = { Thirteenf.basis = Thirteenf.Filing_date_proxy; lo; hi } in
  let from = day (rand 40) in
  let until = if rand 3 = 0 then Some (from + 86400 + rand (30 * 86400)) else None in
  let id = Printf.sprintf "f%04d" i in
  let relation =
    match rand 6 with
    | 0 ->
      let p, q = pair () in
      Shared_discretion { a = p; b = q }
    | 1 ->
      let p, q = pair () in
      Merger { absorbed = p; successor = q }
    | 2 -> Identifier { cik = x (); scheme = Crd; value = string_of_int (rand 4) }
    | 3 -> Identifier { cik = x (); scheme = File_number; value = string_of_int (rand 4) }
    | 4 ->
      Other_manager { filer = x (); other = Ref_id (File_number, string_of_int (rand 6)) }
    | _ ->
      let p, q = pair () in
      Separate { a = p; b = q }
  in
  { id; relation; valid_from = from; valid_until = until; known; source = "generated" }
;;

let universe = List.init 12 (fun i -> cik (2000 + i))

let snapshot_json g ~known_at ~valid_at =
  `List (List.map (fun x -> family_to_json (family_at g ~known_at ~valid_at x)) universe)
  |> Yojson.Safe.to_string
;;

let test_future_mutation () =
  let ok = ref true in
  for trial = 1 to 200 do
    let t = day 30 in
    let early =
      List.init (5 + rand 15) (fun i -> random_fact i ~t_min:(day 0) ~t_max:(day 35))
    in
    (* Strictly later facts: known.lo > t, ids not clashing. *)
    let late =
      List.init
        (1 + rand 10)
        (fun i -> random_fact (1000 + i) ~t_min:(t + 1) ~t_max:(day 60))
    in
    (* A later retraction or end of an early fact. *)
    let late =
      match early with
      | f :: _ when trial mod 2 = 0 ->
        { (random_fact 9999 ~t_min:(t + 1) ~t_max:(day 60)) with
          relation = End { target = f.id; at = f.valid_from + 1 }
        }
        :: late
      | f :: _ ->
        { (random_fact 9999 ~t_min:(t + 1) ~t_max:(day 60)) with
          relation = Retract { target = f.id }
        }
        :: late
      | [] -> late
    in
    List.iter
      (fun valid_at ->
         let before = snapshot_json (build early) ~known_at:t ~valid_at in
         let after = snapshot_json (build (early @ late)) ~known_at:t ~valid_at in
         let shuffled =
           snapshot_json (build (List.rev (late @ early))) ~known_at:t ~valid_at
         in
         if before <> after || before <> shuffled then ok := false)
      [ day 5; day 20; t ]
  done;
  expect "future mutation: later facts and input order change no query at t" !ok
;;

(* An independent oracle for shared-discretion-only graphs: reachability by repeated closure. *)
let test_oracle () =
  let ok = ref true in
  for _ = 1 to 200 do
    let edges =
      List.init (rand 14) (fun _ ->
        let p = cik (2000 + rand 12) in
        let q = cik (2000 + rand 12) in
        p, q)
      |> List.filter (fun (p, q) -> p <> q)
    in
    let facts = List.mapi (fun i (p, q) -> shared (Printf.sprintf "s%d" i) p q) edges in
    let g = build facts in
    List.iter
      (fun x ->
         let rec close set =
           let next =
             List.fold_left
               (fun s (p, q) ->
                  if List.mem p s && not (List.mem q s)
                  then q :: s
                  else if List.mem q s && not (List.mem p s)
                  then p :: s
                  else s)
               set
               edges
           in
           if List.length next = List.length set then set else close next
         in
         let expected = List.sort compare (close [ x ]) in
         if members (family_at g ~known_at:(day 2) x) <> Some expected then ok := false)
      universe
  done;
  expect "oracle: components match repeated closure" !ok
;;

(* families_at (one snapshot) agrees with family_at (one per CIK) on generated graphs. *)
let test_families_at () =
  let ok = ref true in
  for _ = 1 to 100 do
    let facts =
      List.init (5 + rand 20) (fun i -> random_fact i ~t_min:(day 0) ~t_max:(day 35))
    in
    let g = build facts in
    let t = day 30 in
    List.iter
      (fun (x, f) -> if f <> family_at g ~known_at:t x then ok := false)
      (families_at g ~known_at:t universe)
  done;
  expect "families_at: one snapshot agrees with per-CIK queries" !ok
;;

(* A size smoke test, not a benchmark: one 20,000-CIK chain and 20,000 singletons in one snapshot. Per-CIK
   recomputation of the large family would be quadratic here. *)
let test_scale () =
  let n = 20_000 in
  let facts =
    List.init (n - 1) (fun i ->
      shared (Printf.sprintf "c%05d" i) (cik (100_000 + i)) (cik (100_001 + i)))
  in
  let g = build facts in
  let universe = List.init (2 * n) (fun i -> cik (100_000 + i)) in
  let fs = families_at g ~known_at:(day 2) universe in
  let size = function
    | _, Assigned m -> List.length m.members
    | _ -> -1
  in
  expect
    "scale: chain is one family, the rest singletons"
    (List.length fs = 2 * n
     && List.for_all (fun x -> size x = n) (List.filteri (fun i _ -> i < n) fs)
     && List.for_all (fun x -> size x = 1) (List.filteri (fun i _ -> i >= n) fs))
;;

(* Sizes at which the quadratic paths found by the 21E benches (PR 46) took many seconds each: they check results,
   not time, so a regression shows as a slow test rather than a flaky one. *)
let test_perf_scale () =
  (* 40,000 CIKs holding one CRD: one family whose evidence is every holder's fact. *)
  let n = 40_000 in
  let crd =
    List.init n (fun i ->
      fact
        (Printf.sprintf "c%06d" i)
        (Identifier { cik = cik (300_000 + i); scheme = Crd; value = "777" }))
  in
  (match family_at (build crd) ~known_at:(day 2) (cik 300_000) with
   | Assigned m ->
     expect
       "perf: 40,000 CIKs sharing a CRD are one family with every holder as evidence"
       (List.length m.members = n && List.length m.evidence = n)
   | _ -> expect "perf: shared CRD family assigned" false);
  (* 40,000 one-position portfolios. *)
  let single c =
    Assigned { cik = c; label = c; members = [ c ]; evidence = []; possibly_known = [] }
  in
  let ps distinct =
    List.init n (fun i ->
      ( cik (400_000 + i)
      , [ (if distinct then Printf.sprintf "%08dD" i else "00000000D"), "1" ] ))
  in
  expect
    "perf: 40,000 distinct portfolios have no duplicates"
    (duplicate_portfolios ~family:single (ps true) = []);
  expect
    "perf: 40,000 identical portfolios are one exact group"
    (match duplicate_portfolios ~family:single (ps false) with
     | [ d ] -> d.exact && List.length d.ciks = n && d.positions = 1
     | _ -> false);
  (* label_lookup asked at 500 interleaved instants, twenty passes, two CIKs each: 4,000 CIKs in families of four,
     every link known at its own second, and a file-number collision known mid-way, so the answers change across
     epochs. *)
  let m = 4_000 in
  let c i = cik (500_000 + i) in
  let links =
    List.filter_map
      (fun i ->
         if i mod 4 = 3
         then None
         else
           Some
             (shared
                ~known:(pt (day 1 + (i * 2_000)))
                (Printf.sprintf "l%05d" i)
                (c i)
                (c (i + 1))))
      (List.init (m - 1) Fun.id)
  in
  let fnum i =
    fact
      ~known:(pt (day 40))
      (Printf.sprintf "f%05d" i)
      (Identifier { cik = c i; scheme = File_number; value = "028-1" })
  in
  let g = build (fnum 8 :: fnum 1_000 :: links) in
  let lookup = label_lookup g in
  let label_of = function
    | Assigned a -> Label a.label
    | Ambiguous x -> Unlabeled (Ambiguous x)
    | Invalid _ as f -> Unlabeled f
  in
  let instant k = day 1 + (k * 16_000) in
  let ask k =
    lookup ~known_at:(instant k) (c (8 * k)), lookup ~known_at:(instant k) (c 8)
  in
  let first = Array.init 500 ask in
  let stable = ref true in
  for _ = 2 to 20 do
    for k = 0 to 499 do
      if ask k <> first.(k) then stable := false
    done
  done;
  expect "perf: 20,000 interleaved lookups give the first pass's answers" !stable;
  Random.init 46;
  let agree = ref true in
  for _ = 1 to 400 do
    let t = day 0 + Random.int (100 * 86_400) in
    let x = c (Random.int m) in
    if lookup ~known_at:t x <> label_of (family_at g ~known_at:t x) then agree := false
  done;
  expect "perf: random instants across many epochs agree with family_at" !agree;
  expect
    "perf: answers change across epochs"
    (Array.exists (fun (_, l) -> l <> snd first.(0)) first
     && Array.exists
          (function
            | _, Unlabeled _ -> true
            | _, Label _ -> false)
          first)
;;

let fact_header = String.concat "\t" fact_columns

let row
      ?(until = "")
      ?(basis = "local_receipt")
      ?(lo = "2025-01-02T00:00:00Z")
      ?hi
      id
      kind
      s
      o
  =
  let hi = Option.value hi ~default:lo in
  String.concat
    "\t"
    [ id; kind; s; o; "2025-01-01T00:00:00Z"; until; basis; lo; hi; "synthetic" ]
;;

let tsv rows = String.concat "\n" (fact_header :: rows) ^ "\n"

let test_load () =
  let load s = load_facts (Thirteenf.source_of_string s) in
  let facts =
    load
      (tsv
         [ row "s1" "shared_discretion" "1001" "1002"
         ; row "i1" "identifier_file_number" "0000001003" "028-9"
         ; row "o1" "other_manager_file_number" "1004" "028-9"
         ; row ~lo:"2025-01-05T00:00:00Z" "r1" "retract" "" "s1"
         ; row
             ~basis:"filing_date_proxy"
             ~hi:"2025-01-03T00:00:00Z"
             "n1"
             "name"
             "1001"
             "ALPHA"
         ])
  in
  let g = build facts in
  expect "load: CIKs zero-padded, links read" (members (fam g (day 2) a) = Some [ a; b ]);
  expect "load: file-number reference resolved" (members (fam g (day 2) d) = Some [ c; d ]);
  expect
    "load: retraction applies from its own known time"
    (members (fam g (day 4) a) = Some [ a ]);
  expect "load: proxy name" (name_at g ~known_at:(day 2) a = Named "ALPHA");
  let refused name s =
    expect
      name
      (match load s with
       | _ -> false
       | exception Invalid_fact _ -> true)
  in
  refused "load: extra column" (String.concat "\t" (fact_columns @ [ "VALUE" ]) ^ "\n");
  refused "load: missing column" (String.concat "\t" (List.tl fact_columns) ^ "\n");
  refused "load: unknown kind" (tsv [ row "s1" "same_name" "1001" "1002" ]);
  refused "load: bad CIK" (tsv [ row "s1" "shared_discretion" "1001x" "1002" ]);
  refused
    "load: bad time"
    (tsv [ row ~lo:"2025-02-30T00:00:00Z" "s1" "shared_discretion" "1001" "1002" ]);
  refused
    "load: point basis with an interval"
    (tsv [ row ~hi:"2025-01-03T00:00:00Z" "s1" "shared_discretion" "1001" "1002" ]);
  refused "load: short row" (tsv [ "s1\tshared_discretion" ]);
  expect "parse: valid" (parse_utc "2025-01-01T00:00:00Z" = Some (day 0));
  expect
    "parse: leap day"
    (parse_utc "2024-02-29T23:59:59Z" = Some (day 0 - (86400 * 306) - 1));
  expect "parse: hour 24" (parse_utc "2025-01-01T24:00:00Z" = None);
  expect "parse: trailing text" (parse_utc "2025-01-01T00:00:00Zx" = None)
;;

let test_cli () =
  let dir = tmp_dir () in
  let path n = Filename.concat dir n in
  write_file
    (path "f.tsv")
    (tsv
       [ row "s1" "shared_discretion" "1001" "1002"
       ; row "o1" "other_manager_file_number" "1005" "028-404"
       ]);
  write_file
    (path "late.tsv")
    (tsv [ row ~lo:"2026-11-02T00:00:00Z" "s1" "shared_discretion" "1001" "1002" ]);
  write_file (path "c.txt") "1001\n1002\n1003\n1005\n";
  let cmd facts out =
    Sys.command
      (Filename.quote_command
         "./mm13ffamily.exe"
         ~stdout:(path "stdout")
         ~stderr:(path "err")
         [ "--facts"
         ; path facts
         ; "--ciks"
         ; path "c.txt"
         ; "--known-at"
         ; "2025-01-03T00:00:00Z"
         ; "--out"
         ; path out
         ])
  in
  expect "cli: runs" (cmd "f.tsv" "ok.jsonl" = 0);
  let lines = In_channel.with_open_text (path "ok.jsonl") In_channel.input_lines in
  expect "cli: one line per CIK" (List.length lines = 4);
  expect
    "cli: counts"
    (String.trim (read_file (path "stdout"))
     = {|{"assigned":3,"ambiguous":1,"invalid":0}|});
  expect "cli: protected window refused with exit 2" (cmd "late.tsv" "bad.jsonl" = 2);
  expect
    "cli: nothing left behind on refusal"
    (not
       (Sys.file_exists (path "bad.jsonl") || Sys.file_exists (path "bad.jsonl.partial")))
;;

(* Regressions for the independent review's counterexamples. *)
let test_review () =
  let possibly g x =
    match fam g (day 10) x with
    | Assigned m -> m.possibly_known
    | Ambiguous { partial; _ } -> partial.possibly_known
    | Invalid _ -> [ "invalid" ]
  in
  (* A retraction possibly known before its target is known must not reveal the target's CIKs. *)
  let with_target other =
    build
      [ shared ~known:(pt (day 100)) "l1" a other
      ; fact ~known:(proxy (day 5) (day 20)) "r1" (Retract { target = "l1" })
      ]
  in
  expect
    "review: unknown target's CIKs not read through a possibly known retraction"
    (possibly (with_target b) b = [] && possibly (with_target c) b = []);
  expect
    "review: a possibly known identifier shows on the family it could join"
    (let g =
       build
         [ fact "i1" (Identifier { cik = a; scheme = Crd; value = "7" })
         ; fact
             ~known:(proxy (day 5) (day 20))
             "i2"
             (Identifier { cik = b; scheme = Crd; value = "7" })
         ]
     in
     possibly g a = [ "i2" ]);
  expect
    "review: a CRD reference links every holder"
    (let g =
       build
         [ fact "i1" (Identifier { cik = a; scheme = Crd; value = "777" })
         ; fact "i2" (Identifier { cik = b; scheme = Crd; value = "777" })
         ; fact "o1" (Other_manager { filer = c; other = Ref_id (Crd, "777") })
         ]
     in
     members (fam g (day 2) c) = Some [ a; b; c ]);
  let invalid name facts =
    expect
      name
      (match build facts with
       | _ -> false
       | exception Invalid_fact _ -> true)
  in
  invalid
    "review: a name cannot be ended"
    [ fact "n1" (Name { cik = a; name = "ALPHA" })
    ; fact "e1" (End { target = "n1"; at = day 5 })
    ];
  invalid
    "review: an end at or before valid_from"
    [ shared ~from:(day 5) "s1" a b; fact "e1" (End { target = "s1"; at = day 5 }) ];
  invalid
    "review: an end at or after valid_until"
    [ shared ~until:(day 9) "s1" a b; fact "e1" (End { target = "s1"; at = day 9 }) ];
  expect
    "review: a name can still be retracted"
    (let g =
       build
         [ fact "n1" (Name { cik = a; name = "ALPHA" })
         ; fact ~known:(pt (day 3)) "r1" (Retract { target = "n1" })
         ]
     in
     name_at g ~known_at:(day 3) a = Unnamed);
  List.iter
    (fun s -> expect ("review: parse refuses " ^ s) (parse_utc s = None))
    [ "2020-01-01T-1:00:00Z"
    ; "2020-01-01T+1:00:00Z"
    ; "2020-01-01T1_:00:00Z"
    ; "2020-01-01T00:-5:00Z"
    ; "2020-01-01T00:00:-9Z"
    ; "+020-01-01T00:00:00Z"
    ];
  let refused name s =
    expect
      name
      (match load_facts (Thirteenf.source_of_string s) with
       | _ -> false
       | exception Invalid_fact _ -> true)
  in
  refused
    "review: a row of blank fields is refused, not skipped"
    (tsv [ String.make 9 '\t' ]);
  refused
    "review: retract takes no subject"
    (tsv [ row "s1" "shared_discretion" "1001" "1002"; row "r1" "retract" "1001" "s1" ]);
  refused
    "review: end takes no valid_until"
    (tsv
       [ row "s1" "shared_discretion" "1001" "1002"
       ; row ~until:"2025-02-01T00:00:00Z" "e1" "end" "" "s1"
       ]);
  expect
    "review: name_at checks the CIK"
    (match name_at (build []) ~known_at:(day 2) "1001" with
     | _ -> false
     | exception Invalid_argument _ -> true)
;;

(* The per-decision lookup PR 23 asks at every instant: a link documented later never changes an earlier
   answer, in whatever order the instants are asked. *)
let test_label_lookup () =
  let facts =
    [ shared ~known:(pt (day 1)) "s1" a b
    ; shared ~from:(day 0) ~known:(pt (day 40)) "late" b c
    ]
  in
  let lookup = label_lookup (build facts) in
  let decide t = lookup ~known_at:t c, lookup ~known_at:t b in
  expect
    "lookup: later-documented link absent at the earlier decision"
    (decide (day 10) = (Label c, Label a));
  expect "lookup: present once documented" (decide (day 40) = (Label a, Label a));
  expect
    "lookup: earlier decision asked after a later one is unchanged"
    (decide (day 10) = (Label c, Label a));
  let without_late = label_lookup (build [ List.hd facts ]) in
  expect
    "lookup: same answers as a graph that never had the later link"
    (lookup ~known_at:(day 39) c = without_late ~known_at:(day 39) c);
  expect
    "lookup: ambiguous family is unlabeled"
    (let g =
       build
         [ fact "o1" (Other_manager { filer = d; other = Ref_id (File_number, "028-1") })
         ]
     in
     match label_lookup g ~known_at:(day 2) d with
     | Unlabeled (Ambiguous _) -> true
     | _ -> false);
  (* Agreement with family_at at shuffled instants on generated graphs. *)
  let ok = ref true in
  for _ = 1 to 50 do
    let g =
      build
        (List.init (5 + rand 20) (fun i -> random_fact i ~t_min:(day 0) ~t_max:(day 50)))
    in
    let lookup = label_lookup g in
    for _ = 1 to 30 do
      let t = day (rand 55) in
      let x = List.nth universe (rand (List.length universe)) in
      let expected =
        match family_at g ~known_at:t x with
        | Assigned m -> Label m.label
        | f -> Unlabeled f
      in
      if lookup ~known_at:t x <> expected then ok := false
    done
  done;
  expect "lookup: agrees with family_at at random instants" !ok;
  (* Sparse graphs over many CIKs, every fact kind: answers read from one part of the graph agree with family_at
     on the whole graph, payload included. *)
  let built = ref 0
  and asked = ref 0
  and ok = ref true in
  for trial = 1 to 300 do
    let base = 3000 + (trial mod 7 * 100) in
    let x () = cik (base + rand 40) in
    let pair () =
      let p = x () in
      let rec q () =
        let v = x () in
        if v = p then q () else v
      in
      p, q ()
    in
    let known () =
      let lo = day (rand 50) in
      { Thirteenf.basis = Thirteenf.Filing_date_proxy; lo; hi = lo + rand (3 * 86400) }
    in
    let plain i =
      let from = day (rand 40) in
      let until = if rand 3 = 0 then Some (from + 86400 + rand (30 * 86400)) else None in
      let relation =
        match rand 9 with
        | 0 ->
          let p, q = pair () in
          Shared_discretion { a = p; b = q }
        | 1 ->
          let p, q = pair () in
          Merger { absorbed = p; successor = q }
        | 2 -> Identifier { cik = x (); scheme = Crd; value = string_of_int (rand 6) }
        | 3 ->
          Identifier { cik = x (); scheme = File_number; value = string_of_int (rand 6) }
        | 4 ->
          Other_manager
            { filer = x (); other = Ref_id (File_number, string_of_int (rand 8)) }
        | 5 ->
          Other_manager { filer = x (); other = Ref_id (Crd, string_of_int (rand 8)) }
        | 6 ->
          let p, q = pair () in
          Other_manager { filer = p; other = Ref_cik q }
        | 7 -> Name { cik = x (); name = "n" ^ string_of_int (rand 3) }
        | _ ->
          let p, q = pair () in
          Separate { a = p; b = q }
      in
      { id = Printf.sprintf "p%03d" i
      ; relation
      ; valid_from = from
      ; valid_until = until
      ; known = known ()
      ; source = "generated"
      }
    in
    let plains = List.init (10 + rand 30) plain in
    let meta i =
      let t = List.nth plains (rand (List.length plains)) in
      let relation =
        if rand 2 = 0
        then Retract { target = t.id }
        else (
          let span = Option.value t.valid_until ~default:(t.valid_from + (20 * 86400)) in
          End { target = t.id; at = t.valid_from + 1 + rand (span - t.valid_from - 1) })
      in
      { id = Printf.sprintf "m%03d" i
      ; relation
      ; valid_from = day 0
      ; valid_until = None
      ; known = known ()
      ; source = "generated"
      }
    in
    match build (plains @ List.init (rand 8) meta) with
    | exception Invalid_fact _ -> ()
    | g ->
      incr built;
      let lookup = label_lookup g in
      for _ = 1 to 40 do
        let t = day (rand 55) + rand 86400 in
        let c = x () in
        incr asked;
        let expected =
          match family_at g ~known_at:t c with
          | Assigned m -> Label m.label
          | f -> Unlabeled f
        in
        if lookup ~known_at:t c <> expected then ok := false
      done
  done;
  expect
    "lookup: agrees with family_at on sparse graphs with every fact kind"
    (!ok && !built >= 150 && !asked >= 6000)
;;

let test_json () =
  let g = build [ shared "s1" a b ] in
  expect
    "json: assigned"
    (Yojson.Safe.to_string (family_to_json (fam g (day 2) a))
     = {|{"status":"assigned","cik":"0000001001","label":"0000001001","members":["0000001001","0000001002"],"evidence":["s1"],"possibly_known":[]}|}
    )
;;

let test_refusal_order () =
  (* Adversarial finding (PR 43): the error [build] raises must not depend on fact order. *)
  let outcome facts =
    match build facts with
    | _ -> "accepted"
    | exception Thirteenf.Fatal m -> "fatal: " ^ m
    | exception Invalid_fact m -> "invalid: " ^ m
  in
  let same name facts =
    let o = outcome facts in
    expect name (o <> "accepted" && o = outcome (List.rev facts))
  in
  let protected = 1793440800 in
  let p = shared ~known:(pt protected) "p" (cik 1) (cik 2) in
  let q = shared "q" (cik 1) (cik 1) in
  expect
    "order: a protected fact beside a malformed one is refused as protected either way"
    (String.starts_with ~prefix:"fatal: fact p" (outcome [ p; q ])
     && outcome [ p; q ] = outcome [ q; p ]);
  same
    "order: two malformed facts name the same one either way"
    [ shared "z" a a; shared "m" a "12" ];
  same "order: a duplicate id is reported the same way" [ shared "d" a b; shared "d" a c ];
  same
    "order: a protected end beside a missing target"
    [ fact "e" (End { target = "s1"; at = protected })
    ; shared "s1" a b
    ; fact "r" (Retract { target = "nope" })
    ];
  Random.init 21;
  let bad =
    [ p
    ; q
    ; shared "a1" a "x"
    ; shared ~known:(pt (protected + 60)) "zz" c d
    ; fact "r" (Retract { target = "nope" })
    ; shared "d" a b
    ; shared "d" b c
    ; shared "ok" d e
    ]
  in
  let shuffle l =
    List.map (fun x -> Random.bits (), x) l |> List.sort compare |> List.map snd
  in
  let o = outcome bad in
  let stable = ref true in
  for _ = 1 to 200 do
    if outcome (shuffle bad) <> o then stable := false
  done;
  expect
    "order: 200 shuffles of several bad facts raise one error"
    (!stable && o <> "accepted");
  (* The accepted inputs are unchanged: a valid graph still builds in any order. *)
  expect
    "order: valid facts still build"
    (outcome [ shared "s1" a b; shared "s2" b c ] = "accepted")
;;

let () =
  test_basic ();
  test_late_link ();
  test_valid_boundary ();
  test_rename ();
  test_split_and_retract ();
  test_merger ();
  test_separation ();
  test_identifiers ();
  test_build_rejects ();
  test_duplicates ();
  test_future_mutation ();
  test_oracle ();
  test_families_at ();
  test_scale ();
  test_perf_scale ();
  test_load ();
  test_cli ();
  test_review ();
  test_label_lookup ();
  test_refusal_order ();
  test_json ();
  finish ()
;;

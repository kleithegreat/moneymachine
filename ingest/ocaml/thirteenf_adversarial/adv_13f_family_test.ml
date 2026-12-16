(* Thirteenf_family (PR30) under generated synthetic link facts: invented CIKs, CRDs and times in 2024-2025. A
   family is a function of the facts known by the query instant, so fact order, query order and the lookup's
   cache must not move it; plain links must give the connected components a separate union-find computes;
   malformed and protected facts must be refused with the typed exceptions. *)

open Adv13f
module T = Thirteenf
module F = Thirteenf_family

let day = 86400
let et date h = Result.get_ok (T.utc_of_eastern date h 0 0)
let t0 = et "2025-01-06" 9
let v0 = et "2024-01-02" 0
let cik i = Printf.sprintf "%010d" i
let point t = { T.basis = T.Local_receipt; lo = t; hi = t }

let fact ?(valid_until = None) ?(known = point t0) ?(valid_from = v0) id relation =
  { F.id; relation; valid_from; valid_until; known; source = "synthetic" }
;;

(* Random facts over CIKs 1..n: links, identifiers, mergers that only absorb a higher CIK into a lower one,
   occasional separations, retractions and ends. *)
let gen ?(plain = false) st =
  let n = 4 + Random.State.int st 9 in
  let two () =
    let a = 1 + Random.State.int st n in
    let b = 1 + ((a + Random.State.int st (n - 1)) mod n) in
    a, b
  in
  let known () =
    let lo = t0 + Random.State.int st (60 * day) in
    if (not plain) && Random.State.int st 4 = 0
    then { T.basis = T.Filing_date_proxy; lo; hi = lo + Random.State.int st (3 * day) }
    else point lo
  in
  let facts = ref [] in
  for k = 1 to 3 + Random.State.int st 14 do
    let id = Printf.sprintf "f%03d" k in
    let a, b = two () in
    let rel =
      match if plain then Random.State.int st 2 else Random.State.int st 10 with
      | 0 -> F.Shared_discretion { a = cik a; b = cik b }
      | 1 -> F.Other_manager { filer = cik a; other = F.Ref_cik (cik b) }
      | 2 | 3 ->
        F.Identifier
          { cik = cik a
          ; scheme = F.Crd
          ; value = Printf.sprintf "CRD%d" (1 + Random.State.int st 3)
          }
      | 4 -> F.Merger { absorbed = cik (max a b); successor = cik (min a b) }
      | 5 -> F.Separate { a = cik a; b = cik b }
      | 6 ->
        F.Name
          { cik = cik a; name = Printf.sprintf "SYNTHETIC %d" (Random.State.int st 3) }
      | 7 ->
        F.Other_manager
          { filer = cik a
          ; other =
              F.Ref_id
                ( pick st [ F.Crd; F.File_number ]
                , Printf.sprintf "CRD%d" (1 + Random.State.int st 4) )
          }
      | _ ->
        let targets =
          List.filter
            (fun (f : F.fact) ->
               match f.relation with
               | F.Retract _ | F.End _ -> false
               | _ -> true)
            !facts
        in
        (match targets with
         | [] -> F.Shared_discretion { a = cik a; b = cik b }
         | _ ->
           let g = pick st targets in
           (match g.relation with
            | F.Name _ -> F.Retract { target = g.id }
            | _ ->
              if Random.State.bool st
              then F.Retract { target = g.id }
              else
                F.End
                  { target = g.id
                  ; at = g.valid_from + 1 + Random.State.int st (400 * day)
                  }))
    in
    facts := fact ~known:(known ()) id rel :: !facts
  done;
  n, List.rev !facts
;;

let instants st = List.init 6 (fun _ -> t0 - day + Random.State.int st (70 * day))

let order () =
  let st = rng "order" in
  let kinds = Hashtbl.create 4 in
  let note = function
    | F.Assigned a ->
      Hashtbl.replace kinds (if List.length a.members > 1 then "linked" else "single") ()
    | F.Ambiguous _ -> Hashtbl.replace kinds "ambiguous" ()
    | F.Invalid _ -> Hashtbl.replace kinds "invalid" ()
  in
  let bad = ref 0
  and asked = ref 0 in
  for _ = 1 to 300 do
    let n, facts = gen st in
    let g = F.build facts
    and g' = F.build (shuffle st facts) in
    List.iter
      (fun t ->
         List.iter
           (fun i ->
              incr asked;
              let a = F.family_at g ~known_at:t (cik i) in
              note a;
              if F.family_at g' ~known_at:t (cik i) <> a then incr bad)
           (List.init n succ))
      (instants st)
  done;
  check
    (Printf.sprintf "fact order changes no family (%d of %d answers differ)" !bad !asked)
    (!bad = 0);
  info
    "kinds seen: %s"
    (String.concat
       ", "
       (List.sort compare (Hashtbl.fold (fun k () a -> k :: a) kinds [])))
;;

(* The lookup keeps the last instant's snapshot: interleaved instants, asked in any order, must answer as a fresh
   graph asked once would, and as family_at does. *)
let lookup () =
  let st = rng "lookup" in
  let bad_cache = ref 0
  and bad_agree = ref 0
  and asked = ref 0 in
  for _ = 1 to 200 do
    let n, facts = gen st in
    let g = F.build facts in
    let queries =
      List.concat_map (fun t -> List.init n (fun i -> t, cik (i + 1))) (instants st)
      |> shuffle st
    in
    List.iter
      (fun (t, c) ->
         incr asked;
         let cached = F.label_lookup g ~known_at:t c in
         let fresh = F.label_lookup (F.build facts) ~known_at:t c in
         if cached <> fresh then incr bad_cache;
         let agrees =
           match cached, F.family_at g ~known_at:t c with
           | F.Label l, F.Assigned a -> l = a.label
           | F.Unlabeled f, f' -> f = f'
           | F.Label _, _ -> false
         in
         if not agrees then incr bad_agree)
      queries
  done;
  check
    (Printf.sprintf
       "label_lookup answers do not depend on query order (%d of %d differ)"
       !bad_cache
       !asked)
    (!bad_cache = 0);
  check
    (Printf.sprintf
       "label_lookup agrees with family_at (%d of %d differ)"
       !bad_agree
       !asked)
    (!bad_agree = 0)
;;

(* Plain links known at points: the family is the connected component over links known by t. *)
let components () =
  let st = rng "components" in
  let bad = ref 0
  and asked = ref 0
  and linked = ref 0 in
  for _ = 1 to 300 do
    let n, facts = gen ~plain:true st in
    let g = F.build facts in
    List.iter
      (fun t ->
         let parent = Array.init (n + 1) Fun.id in
         let rec find i = if parent.(i) = i then i else find parent.(i) in
         List.iter
           (fun (f : F.fact) ->
              if f.known.hi <= t
              then (
                let a, b =
                  match f.relation with
                  | F.Shared_discretion { a; b } -> a, b
                  | F.Other_manager { filer; other = F.Ref_cik c } -> filer, c
                  | _ -> assert false
                in
                let ra = find (int_of_string a)
                and rb = find (int_of_string b) in
                if ra <> rb then parent.(ra) <- rb))
           facts;
         for i = 1 to n do
           incr asked;
           let expect =
             List.filter (fun j -> find j = find i) (List.init n succ) |> List.map cik
           in
           if List.length expect > 1 then incr linked;
           match F.family_at g ~known_at:t (cik i) with
           | F.Assigned a when a.members = expect -> ()
           | _ -> incr bad
         done)
      (instants st)
  done;
  info "union-find: %d of %d answers in a linked family" !linked !asked;
  check
    (Printf.sprintf "plain links give connected components (%d of %d differ)" !bad !asked)
    (!bad = 0)
;;

let boundary () =
  let b = (et "2026-10-30" 12 / day * day) + day + (10 * 3600) in
  check
    "the boundary instant is 2026-10-31T10:00:00Z"
    (T.iso_of_utc b = "2026-10-31T10:00:00Z");
  let link = F.Shared_discretion { a = cik 1; b = cik 2 } in
  let base = fact "base" link in
  let fatal f =
    match f () with
    | _ -> false
    | exception T.Fatal _ -> true
  in
  let invalid f =
    match f () with
    | _ -> false
    | exception F.Invalid_fact _ -> true
  in
  check
    "a link known one second before the boundary is accepted"
    (not (fatal (fun () -> F.build [ fact "x" ~known:(point (b - 1)) link ])));
  check
    "a link known at the boundary is refused"
    (fatal (fun () -> F.build [ fact "x" ~known:(point b) link ]));
  check
    "a link valid from the boundary is refused"
    (fatal (fun () -> F.build [ fact "x" ~valid_from:b link ]));
  check
    "an end at the boundary is refused"
    (fatal (fun () -> F.build [ base; fact "e" (F.End { target = "base"; at = b }) ]));
  let g = F.build [ base ] in
  check
    "a query at the boundary is refused"
    (fatal (fun () -> F.family_at g ~known_at:b (cik 1)));
  check
    "a lookup at the boundary is refused"
    (fatal (fun () -> F.label_lookup g ~known_at:b (cik 1)));
  check
    "a query one second before the boundary is answered"
    (not (fatal (fun () -> F.label_lookup g ~known_at:(b - 1) (cik 1))));
  let malformed =
    [ fact "x" (F.Shared_discretion { a = cik 1; b = cik 1 })
    ; fact "x" (F.Shared_discretion { a = "1"; b = cik 2 })
    ; fact "x" (F.Shared_discretion { a = "00000000001"; b = cik 2 })
    ; fact "x" (F.Shared_discretion { a = "000000000a"; b = cik 2 })
    ; fact "x" (F.Identifier { cik = cik 1; scheme = F.Crd; value = "" })
    ; fact "x" (F.Name { cik = cik 1; name = "" })
    ; fact "x" (F.Merger { absorbed = cik 3; successor = cik 3 })
    ; fact "x" ~known:{ T.basis = T.Filing_date_proxy; lo = t0 + 1; hi = t0 } link
    ; fact "x" ~valid_until:(Some v0) link
    ; fact "x" (F.Retract { target = "missing" })
    ; fact "x" (F.End { target = "base"; at = v0 })
    ; fact "x" (F.End { target = "x"; at = v0 + 1 })
    ; fact "base" link
    ; fact "" link
    ]
  in
  check
    "malformed facts are refused with Invalid_fact"
    (List.for_all (fun f -> invalid (fun () -> F.build [ base; f ])) malformed);
  let protected = fact "p" ~known:(point b) link
  and bad = fact "q" (F.Shared_discretion { a = cik 1; b = cik 1 }) in
  let kind facts =
    match F.build facts with
    | _ -> "accepted"
    | exception T.Fatal _ -> "fatal"
    | exception F.Invalid_fact _ -> "invalid"
  in
  known
    ~pr:"PR30 family"
    "a protected fact beside a malformed one is refused the same way in either order"
    (kind [ protected; bad ] = kind [ bad; protected ]);
  let ok_exn = function
    | Invalid_argument _ | T.Fatal _ -> true
    | _ -> false
  in
  check
    "label_lookup refuses malformed CIKs only with Invalid_argument"
    (List.for_all
       (fun c -> raises_only ok_exn (fun () -> F.label_lookup g ~known_at:t0 c))
       [ ""; "1"; "00000000001"; "abcdefghij"; "-000000001"; " 000000001" ]);
  check
    "queries at extreme instants raise only Invalid_argument or Fatal"
    (List.for_all
       (fun t ->
          raises_only ok_exn (fun () -> F.family_at g ~known_at:t (cik 1))
          && raises_only ok_exn (fun () -> F.label_lookup g ~known_at:t (cik 1)))
       hostile_ints)
;;

let () =
  order ();
  lookup ();
  components ();
  boundary ();
  finish "adv_13f_family"
;;

(* Hand-worked and brute-force checks for 27C's arithmetic. Synthetic only. *)

module S = Shared_ownership

let checks = ref 0
let failures = ref 0

let check name ok =
  incr checks;
  if not ok
  then (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let near a b = Float.abs (a -. b) <= 1e-9 *. Float.max 1. (Float.abs b)

let raises f =
  match f () with
  | _ -> false
  | exception Invalid_argument _ -> true
;;

let fund ?family ?(kind = S.Narrow) series : S.fund = { series; family; kind }

let known issuer out : S.security =
  { issuer = Some issuer; sector = Some "s"; outstanding = Some out }
;;

let build rows =
  let t = S.create () in
  List.iter (fun (f, security, shares) -> S.add t f ~security ~shares) rows;
  t
;;

let find (c : S.cross_section) issuer =
  List.find (fun (o : S.owned) -> o.issuer = issuer) (Array.to_list c.owned)
;;

let by_hand () =
  let a1 = fund ~family:"A" "a1"
  and a2 = fund ~family:"A" "a2"
  and b1 = fund ~family:"B" "b1"
  and nobody = fund "n1"
  and wide = fund ~family:"A" ~kind:Wide "w1"
  and unclear = fund ~family:"B" ~kind:Unclassified "u1" in
  let t =
    build
      [ a1, "X", 50.
      ; a2, "X", 40.
      ; b1, "X", 60.
      ; nobody, "X", 10.
      ; wide, "X", 500.
      ; unclear, "X", 5.
      ; b1, "X2", 30.
      ; a1, "Y", 80.
      ; a1, "NOISSUER", 1.
      ; b1, "NOCOUNT", 1.
      ; a1, "TOOMANY", 60.
      ; b1, "TOOMANY", 60.
      ]
  in
  let lookup = function
    | "X" -> known "x" 1000.
    | "X2" -> known "x" 200.
    | "Y" -> known "y" 1000.
    | "NOISSUER" -> { S.issuer = None; sector = None; outstanding = Some 10. }
    | "NOCOUNT" -> { S.issuer = Some "z"; sector = None; outstanding = None }
    | "TOOMANY" -> known "t" 100.
    | _ -> assert false
  in
  let c = S.cross_section t ~lookup in
  let x = find c "x" in
  (* X: family A holds 9%, plus 1.5% that could be its own. X2: B holds 15%. *)
  check
    "the issuer takes its most concentrated share class"
    (near x.least 0.15 && x.family = Some "B");
  let y = find c "y" in
  check "one family, one fund" (near y.least 0.08 && near y.most 0.08);
  check "three securities cannot be read" (c.unresolved = 3);
  check
    "funds are counted by kind"
    ((c.narrow_funds, c.wide_funds, c.unclassified_funds, c.unknown_family) = (4, 1, 1, 1));
  let n = S.issuers_above c 0.08 in
  check "exactly 8% counts" (n.least = 2);
  check "every unreadable security could be another issuer" (n.most = 5);
  let only_x =
    S.cross_section
      (build [ a1, "X", 50.; a2, "X", 40.; nobody, "X", 10.; unclear, "X", 5. ])
      ~lookup
  in
  let x = find only_x "x" in
  check "funds of one family add up" (near x.least 0.09);
  check "unknown funds only raise the upper end" (near x.most 0.105);
  let wide_only = S.cross_section (build [ wide, "X", 500. ]) ~lookup in
  check "broad funds never create concentration" (Array.length wide_only.owned = 0);
  check
    "a fund cannot hold a security twice"
    (raises (fun () -> build [ a1, "X", 1.; a1, "X", 1. ]));
  check
    "a fund cannot change family"
    (raises (fun () -> build [ a1, "X", 1.; fund ~family:"B" "a1", "Y", 1. ]));
  check "a short or empty holding is refused" (raises (fun () -> build [ a1, "X", 0. ]))
;;

let gates () =
  let world n ~unreadable =
    let f = fund ~family:"A" "a" in
    let t =
      build
        (List.init n (fun i -> f, Printf.sprintf "K%d" i, 8.)
         @ List.init unreadable (fun i -> f, Printf.sprintf "U%d" i, 8.))
    in
    S.gate
      (S.cross_section t ~lookup:(fun s ->
         if s.[0] = 'K'
         then known s 100.
         else { issuer = Some s; sector = None; outstanding = None }))
  in
  check "100 issuers clear" (world 100 ~unreadable:0 = Clears);
  check "99 fail" (world 99 ~unreadable:0 = Fails);
  check "99 and one unreadable is open" (world 99 ~unreadable:1 = Open);
  check "unreadable names alone never clear" (world 0 ~unreadable:500 = Open)
;;

(* Recomputes overlap from full vectors, for random worlds. *)
let overlaps () =
  let state = Random.State.make [| 7 |] in
  for world = 1 to 20 do
    let n = 12
    and m = 15 in
    let holdings =
      Array.init n (fun _ ->
        Array.init m (fun _ ->
          if Random.State.int state 3 = 0
          then float_of_int (1 + Random.State.int state 9)
          else 0.))
    in
    let family i = if i = 0 then None else Some (string_of_int (i mod 4)) in
    let rows =
      List.concat
        (List.init n (fun i ->
           List.concat
             (List.init m (fun j ->
                if holdings.(i).(j) = 0.
                then []
                else
                  [ ( fund ?family:(family i) (Printf.sprintf "f%02d" i)
                    , Printf.sprintf "s%02d" j
                    , holdings.(i).(j) )
                  ]))))
    in
    let out j = 200. +. (50. *. float_of_int j) in
    let lookup s = known s (out (int_of_string ("0u" ^ String.sub s 1 2))) in
    let o = S.overlap (build rows) ~lookup in
    let vector i = Array.mapi (fun j x -> x /. out j) holdings.(i) in
    let dot a b = Array.fold_left ( +. ) 0. (Array.map2 ( *. ) a b) in
    let live =
      List.filter (fun i -> dot (vector i) (vector i) > 0.) (List.init n Fun.id)
    in
    let cos i j =
      let a = vector i
      and b = vector j in
      dot a b /. sqrt (dot a a *. dot b b)
    in
    let sum f =
      List.fold_left
        (fun acc i -> List.fold_left (fun acc j -> acc +. f i j) acc live)
        0.
        live
    in
    let k = float_of_int (List.length live) in
    check
      (Printf.sprintf "world %d: independent baskets" world)
      (near o.independent (k *. k /. sum (fun i j -> cos i j ** 2.)));
    let mean p =
      let pairs = sum (fun i j -> if i < j && p i j then 1. else 0.) in
      if pairs = 0.
      then 0.
      else sum (fun i j -> if i < j && p i j then cos i j else 0.) /. pairs
    in
    let same i j = family i <> None && family i = family j in
    check
      (Printf.sprintf "world %d: inside a family" world)
      (near o.same_family (mean same));
    check
      (Printf.sprintf "world %d: across families" world)
      (near
         o.across
         (mean (fun i j -> family i <> None && family j <> None && not (same i j))))
  done;
  let a = fund ~family:"A" "a"
  and b = fund ~family:"B" "b" in
  let lookup s = known s 100. in
  let twins =
    S.overlap (build [ a, "X", 10.; a, "Y", 20.; b, "X", 1.; b, "Y", 2. ]) ~lookup
  in
  check
    "a small copy of a fund is the same basket"
    (near twins.independent 1. && near twins.across 1.);
  let apart = S.overlap (build [ a, "X", 10.; b, "Y", 20. ]) ~lookup in
  check
    "funds with nothing in common are two"
    (near apart.independent 2. && apart.across = 0.)
;;

let percent_near x want = Float.abs ((100. *. x) -. want) < 0.05

let pressure () =
  let percent f = Float.round (1000. *. f) /. 10. in
  List.iter
    (fun (capture, n_eff, memo) ->
       check
         (Printf.sprintf "24F's table: capture %g, %g observations" capture n_eff)
         (Float.abs (percent (S.to_confirm (S.wave24 ~capture ~n_eff)) -. memo) < 0.11))
    [ 1., 200., 12.9; 1., 400., 7.9; 0.5, 200., 51.6; 0.5, 400., 31.7 ];
  let a = S.wave24 ~capture:1. ~n_eff:400. in
  check "paying the cost alone needs 0.9%" (near (S.to_pay a) 0.009);
  check
    "a trade ten times larger needs a tenth of the ownership"
    (near (S.to_confirm { a with flow = 0.2 }) (S.to_confirm a /. 10.))
;;

let against_24h () =
  let level = S.to_confirm (S.wave24 ~capture:1. ~n_eff:400.) in
  let trade = S.matching_trade ~turnover:0.008 ~level in
  check "a 2.2% trim of the position is enough for 24H" (percent_near trade 2.2);
  check "it moves 22% of a day's volume" (near (trade *. level /. 0.008) 0.22)
;;

let output () =
  let a = fund ~family:"A" "a"
  and b = fund "b" in
  let t = build [ a, "X", 10.; b, "X", 5.; a, "Y", 1. ] in
  let c = S.cross_section t ~lookup:(fun s -> known (String.lowercase_ascii s) 100.) in
  let rows level =
    S.event_rows
      c
      ~label:"q1"
      ~flow_days:[ "2024-05-07"; "2024-05-14" ]
      ~next_session:(fun d -> d ^ "+1")
      ~flow:(0.005, 0.02)
      ~turnover:(0.004, 0.02)
      ~cost:(30., 45.)
      ~level
  in
  check "one row an issuer and day" (List.length (rows 0.) = 4);
  check "the level applies to what could be held" (List.length (rows 0.12) = 2);
  check
    "a row, in full"
    (List.hd (rows 0.12)
     = String.concat
         "\t"
         [ "q1-2024-05-07-x"
         ; "24F"
         ; "x"
         ; "A"
         ; "s"
         ; "q1-A-2024-05-07"
         ; "2024-05-07"
         ; "2024-05-07+1"
         ; "2024-05-07"
         ; "3"
         ; "0.025000"
         ; "0.750000"
         ; "?"
         ; "?"
         ; "1"
         ; "1"
         ; "30.0"
         ; "45.0"
         ; "yes"
         ; "yes"
         ]);
  check
    "rows match the header"
    (List.length (String.split_on_char '\t' (List.hd (rows 0.)))
     = List.length (String.split_on_char '\t' S.event_header));
  let beyond = S.beyond c ~level:0.01 ~theirs:(String.equal "x") in
  check "issuers 24H already has" (beyond = { shared = 1; only_here = 1 });
  check "one family behind both" (near (S.independent_families c 0.) 1.)
;;

let () =
  by_hand ();
  gates ();
  overlaps ();
  pressure ();
  against_24h ();
  output ();
  Printf.printf "shared_ownership: %d checks, %d failures\n" !checks !failures;
  if !failures > 0 then exit 1
;;

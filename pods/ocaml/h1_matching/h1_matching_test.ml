(* Wave 26E: the mechanism behind the matching bias, checked exactly on each match, and the
   study arithmetic against the registered code. Fixed seeds, invented prices. *)

open H1_worlds
module S = H1_study
module I = Ibit_infer
module M = Ibit_match

let failures = ref 0

let check name ok =
  if not ok then incr failures;
  Printf.printf "%s %s\n%!" (if ok then "ok  " else "FAIL") name
;;

let own = { name = ""; path = martingale; signal = None; s_rule = Random_time }
let all pick a = List.concat_map pick (Array.to_list a)
let mean l = List.fold_left ( +. ) 0. l /. float (List.length l)

let () =
  check
    "the fast grids are the registered ones"
    (List.for_all
       (fun path ->
          List.for_all
            (fun seed -> List.for_all (fun (a, b) -> a = b && a <> []) (grids path ~seed))
            [ 1; 2 ])
       [ martingale; { drift = 0.05; vol_sd = 0.5 } ])
;;

(* A control before S is the last chance before S's holding: nothing eligible lies between
   the two, which is only known at S. A control after S is the first chance after S's exit,
   known when it comes. *)
let () =
  let w = { own with s_rule = First_rise 0.5 } in
  let ok_earlier = ref 0
  and ok_later = ref 0
  and bad = ref 0 in
  for i = 0 to 39 do
    let s = session w ~seed:3 i in
    let holds t = List.exists (fun e -> abs (t - e.t) <= M.holding_ms) s.events in
    List.iter
      (fun (side : side) ->
         List.iter
           (fun (l : leg) ->
              let e = List.find (fun e -> e.pay = l.s) s.events in
              let c = e.t + l.gap_ms in
              let between p =
                p.am = e.am
                && p.bin = e.bin
                && (not (holds p.t))
                && if l.gap_ms < 0 then p.t > c && p.t < e.t else p.t > e.t && p.t < c
              in
              if List.exists between side.candidates
              then incr bad
              else incr (if l.gap_ms < 0 then ok_earlier else ok_later))
           side.registered)
      [ s.b0; s.b1 ]
  done;
  Printf.printf "     %d earlier and %d later controls\n" !ok_earlier !ok_later;
  check
    "an earlier control is the last candidate before S, a later one the first after"
    (!bad = 0 && !ok_earlier > 30 && !ok_later > 30)
;;

(* Eight steps of +1 or -1, S at 4, a trade at t pays step t + 1. A candidate follows a rise
   and must not overlap S: 1, 2, 6 or 7. Nearest first, the earlier on a tie, as the
   registered matching: 2, 6, 1, 7. Then 1 is taken only if step 2 fell, and step 2 is its
   pay. All 256 paths. From the desktop review of December 26. *)
let () =
  let pay x t = if x land (1 lsl t) <> 0 then 1 else -1 in
  let rose x t = pay x (t - 1) = 1 in
  let total pick =
    List.fold_left
      (fun (sum, n) x ->
         match pick x with
         | None -> sum, n
         | Some c -> sum + pay x 4 - pay x c, n + 1)
      (0, 0)
      (List.init 256 Fun.id)
  in
  let nearest x = List.find_opt (rose x) [ 2; 6; 1; 7 ] in
  let first x =
    H1_causal.first_after
      ~holding:1
      ~events:[ 4 ]
      ~candidates:(List.filter (rose x) [ 1; 2; 3; 4; 5; 6; 7 ])
      ~time:Fun.id
      ~eligible:(fun _ _ -> true)
    |> function
    | [ (4, c) ] -> Some c
    | _ -> None
  in
  check
    "256 paths: S minus nearest sums to 32 over 240 matches"
    (total nearest = (32, 240));
  let sum, n = total first in
  check "256 paths: S minus first later sums to zero" (sum = 0 && n = 192)
;;

let () =
  let first ?(eligible = fun _ _ -> true) events candidates =
    H1_causal.first_after ~holding:10 ~events ~candidates ~time:Fun.id ~eligible
  in
  check "S's own holding is closed" (first [ 0 ] [ 10; 11 ] = [ 0, 11 ]);
  check "nothing before S" (first [ 20 ] [ 1; 5 ] = []);
  check "controls do not overlap" (first [ 0; 12 ] [ 23; 33; 34 ] = [ 0, 23; 12, 34 ]);
  check
    "a later S excludes nothing before it is decided"
    (first [ 0; 15 ] [ 12; 26 ] = [ 0, 12; 15, 26 ]);
  check "but its holding does once it is" (first [ 0; 15 ] [ 20; 26 ] = [ 0, 26 ]);
  check
    "an ineligible candidate is left for the next event"
    (first ~eligible:(fun d c -> d <> 0 || c > 30) [ 0; 5 ] [ 16; 31 ] = [ 0, 31; 5, 16 ])
;;

(* The difference between the two matchings, on the registered code: redraw every price
   after a control's decision. The first later control stands, whatever comes. The nearest
   one often does not, so the future had a say in choosing it. *)
let () =
  let w = { own with s_rule = Coin_label } in
  let tried = ref 0
  and moved = ref 0
  and near_tried = ref 0
  and near_moved = ref 0 in
  for i = 0 to 5 do
    let s = session ~full:false w ~seed:731 i in
    List.iter
      (fun (side : session -> side) ->
         let stands pick (l : leg) =
           let future = l.at + l.gap_ms, 1000 + i in
           let s' = session ~full:false ~future w ~seed:731 i in
           List.exists
             (fun (l' : leg) -> l'.at = l.at && l'.gap_ms = l.gap_ms)
             (pick (side s'))
         in
         let count tried moved pick =
           List.iter
             (fun l ->
                incr tried;
                if not (stands pick l) then incr moved)
             (pick (side s))
         in
         count tried moved (fun x -> x.first_later);
         count near_tried near_moved (fun x -> x.registered))
      [ (fun s -> s.b0); (fun s -> s.b1); (fun s -> s.r) ]
  done;
  Printf.printf
    "     redrawn futures: first later moved %d of %d, nearest %d of %d\n"
    !moved
    !tried
    !near_moved
    !near_tried;
  check "no first later control depends on what follows it" (!moved = 0 && !tried > 25);
  check "some registered controls do" (!near_moved > 0)
;;

let pool = sessions { own with s_rule = Coin_label } ~seed:5 ~n:120

let () =
  check
    "sessions do not depend on the number of domains"
    (sessions ~domains:1 own ~seed:9 ~n:5 = sessions ~domains:3 own ~seed:9 ~n:5);
  (* Large enough to show at this size: about 30 bp. *)
  let early (s : side) = List.filter (fun l -> l.gap_ms < 0) s.earlier in
  let control = mean (all (fun s -> List.map (fun (l : leg) -> l.c) (early s.b0)) pool) in
  let same = mean (all (fun s -> List.map S.diff s.b0.foreign_pay) pool) in
  Printf.printf
    "     earlier controls pay %+.1f bp; matches paid by an unrelated price %+.1f\n"
    control
    same;
  check "earlier controls lose on a price that goes nowhere" (control < -10.)
;;

(* The study bound is the registered one. *)
let () =
  let monday = Hl_flow_shock.days_of_civil 2026 4 6 in
  let days = List.init 100 (fun i -> monday + (i / 5 * 7) + (i mod 5)) in
  let study = List.mapi (fun i d -> d, pool.(i)) days in
  let f s = List.map S.diff s.b1.registered in
  let obs =
    List.concat_map
      (fun (d, s) ->
         List.map (fun z -> { I.z; day = d; week = I.week_of_day d; era = I.Slow }) (f s))
      study
  in
  match S.bound (S.Paired f) study, I.mean_inference obs with
  | Some a, Ok b ->
    let near x y = Float.abs (x -. y) < 1e-9 in
    check
      "same mean, error and bound as Ibit_infer"
      (a.n = b.n && near a.mean b.mean && near a.se b.se_star && near a.lcb b.lcb95);
    let shifted = Option.get (S.bound ~edge:7. (S.Paired f) study) in
    check
      "an added edge moves the mean and the bound alike"
      (near shifted.mean (a.mean +. 7.) && near shifted.lcb (a.lcb +. 7.))
  | _ -> check "bounds exist" false
;;

(* The pooled comparison against its definition, on made-up numbers. *)
let () =
  let side strata =
    { registered = []
    ; foreign_pay = []
    ; earlier = []
    ; later = []
    ; washed = []
    ; first_later = []
    ; no_bin = []
    ; recentred = []
    ; candidates = []
    ; strata
    }
  in
  let point bin pay = { t = 0; bin; am = true; pay } in
  let s events strata =
    let b0 = side strata in
    { events; cells = (0., 0.), (0., 0.); b0; b1 = b0; r = b0 }
  in
  let monday = Hl_flow_shock.days_of_civil 2026 4 6 in
  let k bin = stratum (point bin 0.) in
  let study =
    [ monday, s [ point 3 10. ] [ k 3, 6., 2 ]
    ; monday + 1, s [ point 3 4.; point 4 1. ] [ k 3, 0., 1; k 4, 20., 4 ]
    ; monday + 7, s [ point 5 100. ] [ k 3, 3., 3 ]
    ]
  in
  (* Stratum 3 pays 9/6, stratum 4 pays 5; the event in stratum 5 has nothing to meet. *)
  let want = (10. -. 1.5 +. (4. -. 1.5) +. (1. -. 5.)) /. 3. in
  match S.bound (S.Pooled (fun s -> s.b0)) study with
  | Some b -> check "pooled mean by strata" (b.n = 3 && Float.abs (b.mean -. want) < 1e-12)
  | None -> check "pooled mean by strata" false
;;

let () = if !failures > 0 then exit 1

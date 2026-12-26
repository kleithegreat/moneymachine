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

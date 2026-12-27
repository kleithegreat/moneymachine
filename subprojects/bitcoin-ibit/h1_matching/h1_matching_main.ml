(* [h1_matching_main SESSIONS [WORLD [SEED]]]: the tables of wiki/systems/h1-diagnostics.md.
   [OCAMLRUNPARAM=s=4M] halves the time. *)

open H1_worlds
module S = H1_study

let own = { name = ""; path = martingale; signal = None; s_rule = Random_time }

(* One mechanism at a time, then together. *)
let worlds =
  [ { own with name = "nothing linked"; signal = Some martingale }
  ; { own with
      name = "signal persists, unlinked"
    ; signal = Some { drift = 0.05; vol_sd = 0.5 }
    }
  ; { own with
      name = "S after first rise, signal unlinked"
    ; signal = Some martingale
    ; s_rule = First_rise 0.5
    }
  ; { own with name = "signal linked, S at random" }
  ; { own with name = "linked, volatility clusters"; path = { drift = 0.; vol_sd = 0.5 } }
  ; { own with name = "linked, S after first rise"; s_rule = First_rise 0.5 }
  ; { own with name = "linked, S first in block"; s_rule = First_rise 0. }
  ; { own with name = "linked, S and R by coin"; s_rule = Coin_label }
  ; { own with name = "linked, returns persist"; path = { drift = 0.05; vol_sd = 0. } }
  ]
;;

let mean l = List.fold_left ( +. ) 0. l /. float (max 1 (List.length l))

let pr name e a =
  match S.overall e a with
  | None -> Printf.printf "    %-34s -\n%!" name
  | Some b ->
    let r = S.rate ~reps:2000 e a
    and found = S.rate ~edge:10. ~reps:500 e a in
    Printf.printf
      "    %-34s %+6.2f (se %.2f)  bound>0 %5.1f%%  at +10 bp %5.1f%%  events %5.1f\n%!"
      name
      b.mean
      b.se
      r.positive
      found.positive
      r.events
;;

let paired side pick = S.Paired (fun s -> List.map S.diff (pick (side s)))

(* Where a registered difference comes from: each leg's own pay, by side and by the clear
   time between the two holdings. The truth is zero for every entry. *)
let legs name side a =
  let all = List.concat_map (fun s -> (side s).registered) (Array.to_list a) in
  let n = float (List.length all) in
  let clear l = abs l.gap_ms - Ibit_match.holding_ms in
  List.iter
    (fun (label, keep) ->
       let l = List.filter keep all in
       if List.length l > 50
       then
         Printf.printf
           "    %-34s share %4.1f%%  S leg %+6.2f  control leg %+6.2f\n"
           (name ^ " " ^ label)
           (100. *. float (List.length l) /. n)
           (mean (List.map (fun l -> l.s) l))
           (mean (List.map (fun l -> l.c) l)))
    [ ("earlier, under 1 min clear", fun l -> l.gap_ms < 0 && clear l < 60_000)
    ; ( "earlier, 1 to 5 min clear"
      , fun l -> l.gap_ms < 0 && clear l >= 60_000 && clear l < 300_000 )
    ; ("earlier, over 5 min clear", fun l -> l.gap_ms < 0 && clear l >= 300_000)
    ; ("later, under 1 min clear", fun l -> l.gap_ms > 0 && clear l < 60_000)
    ; ("later, over 1 min clear", fun l -> l.gap_ms > 0 && clear l >= 60_000)
    ]
;;

let sides = [ ("B0", fun s -> s.b0); ("B1", fun s -> s.b1); ("R", fun s -> s.r) ]

let () =
  let n = int_of_string Sys.argv.(1) in
  let only = if Array.length Sys.argv > 2 then Some Sys.argv.(2) else None in
  let seed = if Array.length Sys.argv > 3 then int_of_string Sys.argv.(3) else 1 in
  List.iter
    (fun w ->
       if Option.fold ~none:true ~some:(( = ) w.name) only
       then (
         Printf.printf "%s\n%!" w.name;
         let a = sessions w ~seed ~n in
         pr "S alone" (S.Paired (fun s -> List.map (fun p -> p.pay) s.events)) a;
         List.iter
           (fun (name, side) ->
              if name <> "R" || w.s_rule = Coin_label
              then (
                pr (name ^ " registered") (paired side (fun x -> x.registered)) a;
                (* With an unlinked signal the other price is the signal's own. *)
                if w.signal = None
                then pr (name ^ " unrelated pay") (paired side (fun x -> x.foreign_pay)) a;
                pr (name ^ " earlier only") (paired side (fun x -> x.earlier)) a;
                pr (name ^ " later only") (paired side (fun x -> x.later)) a;
                pr (name ^ " later, look-back clear") (paired side (fun x -> x.washed)) a;
                pr (name ^ " first later") (paired side (fun x -> x.first_later)) a;
                if name <> "R"
                then (
                  pr (name ^ " no volatility bin") (paired side (fun x -> x.no_bin)) a;
                  pr (name ^ " recentred") (paired side (fun x -> x.recentred)) a);
                pr (name ^ " pooled") (S.Pooled side) a;
                legs name side a))
           sides;
         let cell f =
           S.Paired
             (fun s ->
               let x, y = f s.cells in
               [ x -. y ])
         in
         pr "B0 policy per block" (cell fst) a;
         pr "B1 policy per block" (cell snd) a))
    worlds
;;

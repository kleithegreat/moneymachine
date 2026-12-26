(* The universes that pass the issuer screen, the arithmetic, and 27H's rows. *)

open Pref_world
module E = Pref_economics
module S = Pref_screen

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  print_endline ("  ok " ^ name)
;;

let studies = List.map study all
let get u = List.find (fun s -> s.universe = u) studies

let () =
  expect
    "every universe passes the 105 screen with the same count"
    (List.for_all
       (fun s ->
          s.count.families = { S.low = 120; high = 120 }
          && S.screen ~threshold:105 s.count.families = S.At_or_above)
       studies);
  expect
    "only the control offers a trade"
    (List.for_all (fun s -> s.tradable > 0 = (s.universe = Tradable)) studies);
  let one = get One_series in
  expect "no pairs" (one.with_pair = 0 && one.slots = 0 && one.quoted = 0);
  let ex = get Ex_dates in
  expect
    "ex-dates: quoted gaps, none left after accrual"
    (ex.with_pair = 120 && ex.quoted > 100 && ex.screened = 0);
  let stuck = get Permanent in
  expect
    "permanent: one gap an issuer, none closes"
    (stuck.quoted = 120 && stuck.screened = 120 && stuck.closing = 0);
  let small = get Small_gaps in
  expect
    "small gaps: they close, none covers the lowest cost"
    (small.closing > 100 && small.paying = 0);
  let thin = get Illiquid
  and control = get Tradable in
  expect
    "illiquid: the control's gaps without its volume"
    (thin.paying > 100 && thin.paying = control.paying && thin.tradable = 0);
  expect
    "stages only remove events"
    (List.for_all
       (fun s ->
          s.screened >= s.closing && s.closing >= s.paying && s.paying >= s.tradable)
       studies);
  expect
    "even the control is short of 582 effective observations"
    (match control.n_eff, control.n_eff_shared with
     | Some a, Some b -> b < a && a < 582.
     | _ -> false)
;;

let () =
  let near a b = Float.abs (a -. b) < 0.5 in
  let gap cost half_life = E.required_gap ~cost ~half_life ~hold:3. in
  expect
    "the memo's break-even gaps"
    (near (gap 40. 1.) 46.
     && near (gap 40. 5.) 118.
     && near (gap 60. 10.) 320.
     && near (gap 85. 20.) 861.);
  expect
    "the memo's effective sample sizes"
    (List.for_all
       (fun (issuers, want) -> near (E.n_eff (E.memo ~issuers)) want)
       [ 60., 217.; 80., 259.; 105., 300.; 130., 333. ]);
  (* Endless events per issuer, with nothing else shared, give G / 0.18. *)
  let endless =
    { (E.memo ~issuers:105.) with
      per_issuer = 1e9
    ; blocks = 1e18
    ; weeks = 1e18
    ; sectors = 1.
    }
  in
  expect "105 issuers reach 583 only with endless events" (near (E.n_eff endless) 583.3);
  let d = { (E.memo ~issuers:105.) with per_issuer = 5.2 } in
  expect
    "the issuers needed are the fewest that suffice"
    (match E.issuers_needed d ~target:582. with
     | None -> false
     | Some n ->
       let at g = E.n_eff { d with issuers = float_of_int g } in
       n > 105 && at n >= 582. && at (n - 1) < 582.);
  expect
    "a shock shared by each entry date puts 582 out of reach"
    (E.issuers_needed { d with shared_shock = true } ~target:582. = None);
  expect "a permanent gap recovers nothing" (E.recovered ~half_life:infinity ~hold:3. = 0.);
  expect "the memo's 14 bp" (near (E.mde ~sigma:70. ~n_eff:300.) 14.)
;;

let () =
  List.iter
    (fun u ->
       match events u with
       | [] -> failwith "FAIL no header"
       | h :: rows ->
         let cells = List.map (String.split_on_char '\t') rows in
         let ids = List.map List.hd cells in
         expect
           (Printf.sprintf "%s: %d rows in format v1" (name u) (List.length rows))
           (h = events_header
            && List.length rows = (get u).quoted
            && List.length (List.sort_uniq compare ids) = List.length ids
            && List.for_all
                 (fun row ->
                    List.length row = 20
                    && List.for_all (( <> ) "") row
                    && List.nth row 8 > List.nth row 7
                    && List.nth row 8 < "2026-11-01"
                    && float_of_string (List.nth row 12)
                       <= float_of_string (List.nth row 13)
                    && List.nth row 19 = "yes")
                 cells))
    all
;;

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

(* {2 Uneven groups} *)

(* Straight from the definition: every ordered pair of events adds one weight for
   each key it shares, and [n_eff] is [N^2] over the total. *)
let by_pairs ~shared_shock events =
  let shared (a : E.event) (b : E.event) =
    let on w same = if same then w else 0. in
    on 0.18 (a.issuer = b.issuer)
    +. on 0.01 (a.entry = b.entry)
    +. on 0.04 (a.entry = b.entry && a.sector = b.sector)
    +. on 0.003 ((a.exit + 3) / 7 = (b.exit + 3) / 7)
    +. on 0.05 (shared_shock && a.entry = b.entry)
  in
  let xs = Array.of_list events in
  let total = ref 0. in
  Array.iteri
    (fun i a ->
       Array.iteri (fun j b -> total := !total +. if i = j then 1. else shared a b) xs)
    xs;
  let n = float_of_int (Array.length xs) in
  n *. n /. !total
;;

let close a b = Float.abs (a -. b) < 1e-9 *. Float.max 1. (Float.abs b)

let () =
  let event issuer k =
    { E.issuer; sector = "s"; entry = 20_000 + (7 * k); exit = 20_003 + (7 * k) }
  in
  (* Three events from A and one from B, nothing else shared: 10 / 4 - 1 = 1.5
     others on average, where the plain average group of two says 1. *)
  let uneven = [ event "A" 0; event "A" 1; event "A" 2; event "B" 3 ] in
  let n = E.n_eff_of_events ~shared_shock:false uneven in
  expect
    "three events and one are worth 4 / 1.27, not 4 / 1.18"
    (close n (4. /. 1.27) && close n (by_pairs ~shared_shock:false uneven));
  let even = [ event "A" 0; event "A" 1; event "B" 2; event "B" 3 ] in
  expect
    "two and two are worth 4 / 1.18"
    (close (E.n_eff_of_events ~shared_shock:false even) (4. /. 1.18));
  expect "no events are worth nothing" (E.n_eff_of_events ~shared_shock:true [] = 0.);
  let rng = Random.State.make [| 173 |] in
  expect
    "200 lopsided event sets agree with the pair-by-pair sum"
    (List.for_all
       (fun _ ->
          let skew n = Random.State.int rng (1 + Random.State.int rng n) in
          let events =
            List.init
              (1 + Random.State.int rng 60)
              (fun _ ->
                 let entry = 20_000 + skew 30 in
                 { E.issuer = string_of_int (skew 12)
                 ; sector = string_of_int (skew 4)
                 ; entry
                 ; exit = entry + 3
                 })
          in
          List.for_all
            (fun shared_shock ->
               close
                 (E.n_eff_of_events ~shared_shock events)
                 (by_pairs ~shared_shock events))
            [ false; true ])
       (List.init 200 Fun.id))
;;

let () =
  (* The control, recounted from the rows 27H reads. *)
  let rows =
    List.filter_map
      (fun row ->
         match String.split_on_char '\t' row with
         | _ :: _ :: issuer :: _ :: sector :: _ :: _ :: entry :: exit :: _ ->
           Some
             { E.issuer
             ; sector
             ; entry = Pref_ledger.day entry
             ; exit = Pref_ledger.day exit
             }
         | _ -> None)
      (List.tl (events Tradable))
  in
  let c = get Tradable in
  let same shared_shock = function
    | Some x -> close x (by_pairs ~shared_shock rows)
    | None -> false
  in
  expect
    "the control is worth 173, or 119 with shared shocks"
    (same false c.n_eff
     && same true c.n_eff_shared
     && Option.map Float.round c.n_eff = Some 173.
     && Option.map Float.round c.n_eff_shared = Some 119.)
;;

let () =
  (* Random arrival: an event expects [mean - chance] others in its group. *)
  let slots = 20
  and p = 0.26 in
  let rec choose n k =
    if k = 0 then 1. else choose (n - 1) (k - 1) *. float_of_int n /. float_of_int k
  in
  let moment f =
    List.fold_left
      (fun acc k ->
         acc
         +. (f (float_of_int k)
             *. choose slots k
             *. (p ** float_of_int k)
             *. ((1. -. p) ** float_of_int (slots - k))))
      0.
      (List.init (slots + 1) Fun.id)
  in
  let mean = moment Fun.id in
  expect
    "random arrivals give mean less chance"
    (close ((moment (fun k -> k *. k) /. mean) -. 1.) (mean -. p));
  let d = { (E.memo ~issuers:105.) with per_issuer = 5.2 } in
  let needed chance = E.issuers_needed { d with chance } ~target:582. in
  expect
    "so random arrivals need more issuers than an even spread"
    (match needed 1., needed p with
     | Some even, Some random -> random > even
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

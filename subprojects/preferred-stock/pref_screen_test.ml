(* Every event case, then properties of the ranges on random ledgers. *)

open Pref_ledger
open Pref_screen

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  print_endline ("  ok " ^ name)
;;

let () =
  List.iter
    (fun c ->
       match Pref_cases.failures c with
       | [] -> print_endline ("  ok case " ^ c.name)
       | fs -> failwith ("FAIL case " ^ c.name ^ ": " ^ String.concat "; " fs))
    Pref_cases.all;
  (* The case runner itself can fail. *)
  let c = List.hd Pref_cases.all in
  expect
    "a wrong expectation is reported"
    (Pref_cases.failures { c with checks = [ Independent (day "2026-07-09", 0, 0) ] }
     <> [])
;;

let from = "2026-06-01"
let on = day "2026-06-20"

let () =
  let issuers n =
    List.concat
      (List.init n (fun i ->
         let k = Printf.sprintf "I%03d" i in
         Pref_cases.clean_issuer ~from k
         @ Pref_cases.clean_series ~issuer:k ~from (k ^ ".A")))
  in
  let families facts = (count (of_facts facts) provisional Any_par ~on).families in
  let verdict n = screen ~threshold:105 (families (issuers n)) in
  expect "104 issuers are below 105" (verdict 104 = Below);
  expect "105 are not" (verdict 105 = At_or_above);
  let straddle =
    issuers 104
    @ Pref_cases.clean_issuer ~from "J"
    @ List.filter
        (fun f -> f.field <> "conversion")
        (Pref_cases.clean_series ~issuer:"J" ~from "J.A")
  in
  expect
    "one unsettled issuer leaves it open"
    (screen ~threshold:105 (families straddle) = Unresolved);
  (* 105 issuer keys under 53 parents. *)
  let paired =
    List.concat
      (List.init 105 (fun i ->
         let k = Printf.sprintf "I%03d" i in
         let parent = if i mod 2 = 0 then "self" else Printf.sprintf "I%03d" (i - 1) in
         Pref_cases.clean_issuer ~parent ~from k
         @ Pref_cases.clean_series ~issuer:k ~from (k ^ ".A")))
  in
  let c = count (of_facts paired) provisional Any_par ~on in
  expect
    "subsidiaries don't add independent issuers"
    (c.filers = { low = 105; high = 105 }
     && c.families = { low = 53; high = 53 }
     && screen ~threshold:105 c.families = Below)
;;

let () =
  (* Three alike and one junior: three overlapping pairs, one without overlap. *)
  let ks = [ "A", "senior"; "B", "senior"; "C", "senior"; "D", "junior" ] in
  let t =
    of_facts
      (Pref_cases.clean_issuer ~from "acme"
       @ List.concat_map
           (fun (k, rank) -> Pref_cases.clean_series ~issuer:"acme" ~from ~rank k)
           ks)
  in
  let s = List.assoc Equal_rank (count t provisional Any_par ~on).siblings in
  let one n = { low = n; high = n } in
  expect
    "overlapping pairs are not independent ones"
    (s = { issuers = one 1; pairs = one 3; disjoint = one 1 })
;;

let () =
  let parents ps =
    of_facts
      (List.map (fun (i, p) -> Pref_cases.fact from from ("issuer:" ^ i) "parent" p) ps)
  in
  let t =
    parents [ "a", "b"; "b", "c"; "c", "self"; "x", "y"; "y", "z"; "z", "y"; "q", "r" ]
  in
  let f = family t ~on in
  expect "a chain ends at its top" (f "a" = ("c", true) && f "c" = ("c", true));
  expect
    "a loop is one unsettled family from any entry"
    (f "x" = ("y", false) && f "y" = ("y", false) && f "z" = ("y", false));
  expect "a chain with no documented top is unsettled" (f "q" = ("r", false))
;;

(* {2 Random ledgers} *)

let pick rng xs = List.nth xs (Random.State.int rng (List.length xs))
let random_day rng = show_day (day from + Random.State.int rng 120)

let random_fact rng =
  let i = "i" ^ string_of_int (Random.State.int rng 4) in
  let k = "s" ^ string_of_int (Random.State.int rng 8) in
  let field, value =
    pick
      rng
      [ "issuer", i
      ; "listing", pick rng [ "listed:NYSE"; "otc"; "absent"; "?" ]
      ; "conversion", pick rng [ "none"; "convertible"; "?" ]
      ; "dividends", pick rng [ "paying"; "paying"; "suspended"; "?" ]
      ; "redemption", pick rng [ "full"; "partial"; "withdrawn"; "?" ]
      ; "notices", "searched"
      ; "rank", pick rng [ "senior"; "junior"; "?" ]
      ; "terms", "amended"
      ; "successor", "s9"
      ; "liquidation", pick rng [ "25.00"; "50.00" ]
      ; "coupon", pick rng [ "fixed:6.00"; "reset:UST5Y+3.00"; "?" ]
      ; "parent", pick rng [ "self"; "i0"; "i1"; "?" ]
      ; "bankruptcy", pick rng [ "none"; "none"; "petition"; "?" ]
      ]
  in
  let entity =
    if List.mem field [ "parent"; "bankruptcy" ] then "issuer:" ^ i else "series:" ^ k
  in
  Pref_cases.fact (random_day rng) (random_day rng) entity field value
;;

let base =
  List.concat
    (List.init 4 (fun i ->
       let k = "i" ^ string_of_int i in
       Pref_cases.clean_issuer ~from k
       @ List.concat
           (List.init 2 (fun j ->
              Pref_cases.clean_series ~issuer:k ~from ("s" ^ string_of_int ((2 * i) + j))))))
;;

let tiers = [ Equal_rank; Comparable; Quiet ]

let () =
  let rng = Random.State.make [| 105 |] in
  let moved = ref 0
  and wide = ref 0 in
  for _ = 1 to 1500 do
    let facts = base @ List.init 12 (fun _ -> random_fact rng) in
    let on = day (random_day rng) in
    let get facts = count (of_facts facts) provisional Par_25 ~on in
    let c = get facts in
    (* Later publications can't reach back. *)
    let early = List.filter (fun (f : fact) -> f.known <= decision on) facts in
    if c <> get early then failwith "FAIL a later fact changed an earlier count";
    if get facts <> get (List.rev facts) then failwith "FAIL row order changed a count";
    let ordered r = r.low <= r.high in
    if
      not
        (ordered c.series
         && ordered c.families
         && ordered c.filers
         && c.families.low <= c.filers.low
         && c.families.high <= c.filers.high
         && List.for_all
              (fun (_, s) -> ordered s.issuers && ordered s.pairs && ordered s.disjoint)
              c.siblings)
    then failwith "FAIL a range is inverted";
    let level tier = List.assoc tier c.siblings in
    if
      not
        ((level Quiet).pairs.low <= (level Comparable).pairs.low
         && (level Comparable).pairs.low <= (level Equal_rank).pairs.low)
    then failwith "FAIL a stricter tier found more pairs";
    if c.series.low < c.series.high then incr wide;
    (* Losing the reading of any one fact widens the range. *)
    let n = Random.State.int rng (List.length facts) in
    let victim = List.nth facts n in
    if victim.field <> "ex_dividend"
    then (
      let blurred =
        List.map
          (fun (f : fact) ->
             if
               f.entity = victim.entity
               && f.field = victim.field
               && f.effective = victim.effective
             then { f with value = Unstated }
             else f)
          facts
      in
      let b = get blurred in
      let widens inner outer = outer.low <= inner.low && outer.high >= inner.high in
      if
        not
          (widens c.series b.series
           && widens c.families b.families
           && widens c.filers b.filers
           && List.for_all
                (fun tier ->
                   widens
                     (List.assoc tier c.siblings).issuers
                     (List.assoc tier b.siblings).issuers)
                tiers)
      then
        failwith
          (Printf.sprintf
             "FAIL blurring %s narrowed a range on %s"
             (print victim)
             (show_day on));
      if b <> c then incr moved)
  done;
  expect
    (Printf.sprintf
       "1,500 random ledgers: no lookahead, no inverted or narrowed range (%d blurs \
        moved a count, %d started wide)"
       !moved
       !wide)
    (!moved > 100 && !wide > 100)
;;

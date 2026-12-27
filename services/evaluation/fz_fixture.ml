let day s = Option.get (Fz_event.day_of_string s)
let some x : Fz_event.range = { low = Some x; high = Some x }
let between a b : Fz_event.range = { low = Some a; high = Some b }
let unknown : Fz_event.range = { low = None; high = None }

let base hypothesis i : Fz_event.t =
  { id = Printf.sprintf "fixture-%s-%04d" (Fz_event.name hypothesis) i
  ; hypothesis
  ; issuer = Some (Printf.sprintf "issuer%d" i)
  ; family = Some "family0"
  ; sector = Some (Printf.sprintf "sector%d" (i mod 8))
  ; batch = Some (Printf.sprintf "shock%d" i)
  ; known = Date (day "2020-01-01")
  ; entry = day "2020-01-06"
  ; event = Some (day "2020-01-10")
  ; hold = Some 1
  ; size = unknown
  ; ceiling = unknown
  ; fill = some 1.
  ; cost = some 25.
  ; executable = Yes
  ; synthetic = true
  }
;;

(* 300 rows on ten dates, from 60 fund-dates that share 90 issuers. *)
let rebalance =
  List.init 300 (fun i ->
    let quarter = i mod 10 in
    let event = day "2023-03-17" + (91 * quarter) in
    { (base H24H i) with
      issuer = Some (Printf.sprintf "issuer%d" (i * 7 mod 90))
    ; family = Some (Printf.sprintf "provider%d" (i / 10 mod 6))
    ; batch = Some (Printf.sprintf "rebalance%d-%d" quarter (i / 10 mod 6))
    ; known = Date (event - 14)
    ; entry = event - 1
    ; event = Some event
    ; size =
        (let q = 0.02 *. float_of_int (1 + (i * 13 mod 20)) in
         between (q /. 2.) q)
    ; cost = between 19. 35.
    })
;;

(* A two percent flow never moves enough of these stocks to pay the cost. *)
let creation =
  List.init 400 (fun i ->
    let event = day "2022-01-03" + (7 * (i / 20)) in
    { (base H24F i) with
      issuer = Some (Printf.sprintf "issuer%d" (i mod 20))
    ; batch = Some (Printf.sprintf "fundday%d" (i / 20))
    ; known = Date event
    ; entry = event + 1
    ; event = Some event
    ; hold = Some 3
    ; size = between 0.002 0.012
    ; cost = between 30. 45.
    })
;;

(* 120 issuers clear the 105 screen. No gap between siblings pays for two legs. *)
let preferred =
  List.init 360 (fun i ->
    let event = day "2021-01-04" + (i * 3) in
    { (base H24B i) with
      issuer = Some (Printf.sprintf "issuer%d" (i mod 120))
    ; known = Date (event - 1)
    ; entry = event
    ; event = Some event
    ; hold = Some 3
    ; ceiling = between 5. 35.
    ; cost = between 40. 85.
    })
;;

(* 210 offers clear the 200 screen, from 25 sponsors, with wide proration. *)
let tenders =
  List.init 210 (fun i ->
    let event = day "2016-02-01" + (i * 17) in
    { (base H24C i) with
      issuer = Some (Printf.sprintf "fund%d" (i * 11 mod 140))
    ; family = Some (Printf.sprintf "sponsor%d" (i * i mod 25))
    ; known = Instant (((event - 30) * 86400) + (21 * 3600))
    ; entry = event - 29
    ; event = Some event
    ; hold = Some 22
    ; ceiling = between 200. (300. +. float_of_int (i mod 5 * 50))
    ; fill = between 0.1 (0.4 +. (0.1 *. float_of_int (i mod 6)))
    ; cost = between 60. 116.
    })
;;

(* Plans that do not say where the shares come from: the size is unknown. *)
let plans =
  List.init 160 (fun i ->
    let event = day "2024-01-02" + (30 * (i / 40)) in
    { (base H24D i) with
      issuer = Some (Printf.sprintf "issuer%d" (i mod 40))
    ; family = (if i mod 4 = 0 then None else Some (Printf.sprintf "agent%d" (i mod 3)))
    ; known = (if i mod 5 = 0 then Unknown_time else Date (event - 20))
    ; entry = event - 1
    ; event = Some event
    ; hold = Some 2
    ; size = (if i mod 4 = 0 then unknown else between 0.01 0.12)
    ; cost = between 15. 31.
    })
;;

let all =
  [ "24B-count-passes-cost-fails", preferred
  ; "24C-proration", tenders
  ; "24D-unknown-share-source", plans
  ; "24F-flow-too-small", creation
  ; "24H-ten-dates", rebalance
  ]
;;

let get name = List.assoc name all

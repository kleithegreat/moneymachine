(* Invented histories; see pref_cases.mli. *)

open Pref_ledger
open Pref_screen

type check =
  | Series_is of day * string * status
  | Par_25_is of day * string * status
  | Independent of day * int * int
  | Tier of day * tier * int * int
  | Accrual_gap of day * string * string * float
  | Unaffected_before of day

type case =
  { name : string
  ; about : string
  ; facts : fact list
  ; checks : check list
  }

let sha s = Digestif.SHA256.(to_hex (digest_string s))

let fact ?(source = "synthetic") known effective entity field value =
  let row =
    String.concat
      "\t"
      [ entity; field; value; effective; known; source; sha source; "synthetic" ]
  in
  match parse row with
  | Ok f -> f
  | Error e -> invalid_arg ("Pref_cases.fact: " ^ e ^ " in " ^ row)
;;

let clean_series
      ?(coupon = "fixed:6.20")
      ?(rank = "senior")
      ?(first_call = "2029-06-15")
      ?(ex = [ "2026-06-01"; "2026-09-01"; "2026-12-01" ])
      ~issuer
      ~from
      key
  =
  let f = fact ~source:("prospectus-" ^ key) from from ("series:" ^ key) in
  [ f "issuer" issuer
  ; f "kind" "preferred"
  ; f "listing" "listed:NYSE"
  ; f "conversion" "none"
  ; f "dividends" "paying"
  ; f "notices" "searched"
  ; f "liquidation" "25.00"
  ; f "rank" rank
  ; f "cumulative" "yes"
  ; f "coupon" coupon
  ; f "first_call" first_call
  ]
  @ List.map
      (fun d ->
         fact ~source:("prospectus-" ^ key) from d ("series:" ^ key) "ex_dividend" "?")
      ex
;;

let clean_issuer ?(parent = "self") ?(sector = "bank") ~from key =
  let f = fact ~source:("annual-" ^ key) from from ("issuer:" ^ key) in
  [ f "parent" parent; f "sector" sector; f "bankruptcy" "none" ]
;;

let refresh ~issuer ~days key =
  List.concat_map
    (fun d ->
       let f = fact ~source:("report-" ^ issuer ^ "-" ^ d) d d in
       [ f ("series:" ^ key) "listing" "listed:NYSE"
       ; f ("series:" ^ key) "dividends" "paying"
       ; f ("series:" ^ key) "notices" "searched"
       ; f ("issuer:" ^ issuer) "bankruptcy" "none"
       ])
    days
;;

let from = "2026-06-01"
let d = day
let monthly = [ "2026-07-01"; "2026-08-01"; "2026-09-01"; "2026-10-01" ]
let issuer = clean_issuer ~from "acme"
let a = clean_series ~issuer:"acme" ~from "A" @ refresh ~issuer:"acme" ~days:monthly "A"
let b = clean_series ~issuer:"acme" ~from "B" @ refresh ~issuer:"acme" ~days:monthly "B"

(* [facts] with every statement of one series field replaced. *)
let without key field =
  List.filter (fun f -> not (f.entity = Series key && f.field = field))
;;

let open_ f g = Undecided [ f, g ]

let all =
  [ { name = "called"
    ; about =
        "A notice at 17:10 on July 9 redeems A on August 10. The July 9 count keeps A. A \
         has since left the current lists"
    ; facts =
        issuer
        @ a
        @ [ fact
              ~source:"notice-A"
              "2026-07-09T21:10:00Z"
              "2026-08-10"
              "series:A"
              "redemption"
              "full"
          ; fact "2026-08-11" "2026-08-11" "series:A" "listing" "absent"
          ]
    ; checks =
        [ Series_is (d "2026-07-09", "A", Eligible)
        ; Series_is (d "2026-07-10", "A", Excluded Called)
        ; Series_is (d "2026-08-10", "A", Excluded Redeemed)
        ; Independent (d "2026-07-09", 1, 1)
        ; Independent (d "2026-08-12", 0, 0)
        ; Unaffected_before (d "2026-07-09")
        ]
    }
  ; { name = "partial-and-withdrawn-calls"
    ; about =
        "A partial redemption leaves A outstanding. A rescinded full call restores B"
    ; facts =
        issuer
        @ a
        @ b
        @ [ fact "2026-07-02" "2026-08-03" "series:A" "redemption" "partial"
          ; fact "2026-07-02" "2026-08-03" "series:B" "redemption" "full"
          ; fact "2026-07-20" "2026-08-03" "series:B" "redemption" "withdrawn"
          ]
    ; checks =
        [ Series_is (d "2026-07-10", "A", Eligible)
        ; Series_is (d "2026-07-10", "B", Excluded Called)
        ; Series_is (d "2026-08-10", "A", Eligible)
        ; Series_is (d "2026-08-10", "B", Eligible)
        ]
    }
  ; { name = "unclear-calls"
    ; about =
        "A's notice can't be read and two documents disagree on B's, so neither is \
         eligible. C's call moves from August 3 to September 3"
    ; facts =
        issuer
        @ a
        @ b
        @ clean_series ~issuer:"acme" ~from "C"
        @ refresh ~issuer:"acme" ~days:monthly "C"
        @ [ fact "2026-07-02" "2026-08-03" "series:A" "redemption" "?"
          ; fact "2026-07-02" "2026-08-03" "series:B" "redemption" "full"
          ; fact
              ~source:"other"
              "2026-07-02"
              "2026-08-03"
              "series:B"
              "redemption"
              "partial"
          ; fact "2026-07-02" "2026-08-03" "series:C" "redemption" "full"
          ; fact "2026-07-20" "2026-08-03" "series:C" "redemption" "withdrawn"
          ; fact "2026-07-20" "2026-09-03" "series:C" "redemption" "full"
          ]
    ; checks =
        [ Series_is (d "2026-07-10", "A", open_ "redemption" Unreadable)
        ; Series_is (d "2026-07-10", "B", open_ "redemption" Conflict)
        ; Series_is (d "2026-08-10", "C", Excluded Called)
        ; Series_is (d "2026-09-03", "C", Excluded Redeemed)
        ; Independent (d "2026-07-10", 0, 1)
        ]
    }
  ; { name = "reset"
    ; about =
        "A's prospectus fixes the rate until September 15 and resets it after. Its fixed \
         sibling stops being comparable that day"
    ; facts =
        issuer @ a @ b @ [ fact from "2026-09-15" "series:A" "coupon" "reset:UST5Y+3.10" ]
    ; checks =
        [ Tier (d "2026-09-14", Comparable, 1, 1)
        ; Tier (d "2026-09-15", Comparable, 0, 0)
        ; Tier (d "2026-09-15", Equal_rank, 1, 1)
        ]
    }
  ; { name = "floating-conversion"
    ; about =
        "A floats over a retired benchmark from August 3. The fallback is published on \
         July 20 and restates that date. B already floats"
    ; facts =
        issuer
        @ without "A" "coupon" a
        @ without "B" "coupon" b
        @ [ fact from from "series:A" "coupon" "fixed:6.20"
          ; fact from "2026-08-03" "series:A" "coupon" "?"
          ; fact "2026-07-20" "2026-08-03" "series:A" "coupon" "floating:SOFR3M+3.26"
          ; fact from from "series:B" "coupon" "floating:SOFR3M+3.10"
          ]
    ; checks =
        [ Tier (d "2026-07-15", Comparable, 0, 0)
        ; Tier (d "2026-08-03", Comparable, 1, 1)
        ; Unaffected_before (d "2026-07-19")
        ]
    }
  ; { name = "ex-dates"
    ; about =
        "Identical siblings whose ex-dates fall 20 days apart. Accrual alone puts them \
         122 bp apart on September 10, with nothing mispriced"
    ; facts =
        issuer
        @ (clean_series
             ~issuer:"acme"
             ~from
             ~ex:[ "2026-06-21"; "2026-09-21"; "2026-12-21" ]
             "A"
           @ refresh ~issuer:"acme" ~days:monthly "A")
        @ b
    ; checks =
        [ Series_is (d "2026-09-10", "A", Eligible)
        ; Series_is (d "2026-09-10", "B", Eligible)
        ; Accrual_gap (d "2026-09-10", "A", "B", 620. *. (81. -. 9.) /. 365.)
        ; Accrual_gap (d "2026-09-24", "A", "B", 620. *. (3. -. 23.) /. 365.)
        ; Tier (d "2026-09-10", Quiet, 1, 1)
        ; Tier (d "2026-09-15", Quiet, 1, 1)
        ; Tier (d "2026-09-16", Comparable, 1, 1)
        ; Tier (d "2026-09-16", Quiet, 0, 0)
        ]
    }
  ; { name = "same-ex-date"
    ; about = "Both legs go ex on the same day inside the hold, so the pair stays quiet"
    ; facts = issuer @ a @ b
    ; checks =
        [ Tier (d "2026-08-28", Quiet, 1, 1); Accrual_gap (d "2026-08-28", "A", "B", 0.) ]
    }
  ; { name = "liquidation-preference"
    ; about =
        "The memo's screen takes any par. The $25 one drops B at $1,000 and can't settle \
         C"
    ; facts =
        issuer
        @ a
        @ without "B" "liquidation" b
        @ [ fact from from "series:B" "liquidation" "1000.00" ]
        @ without "C" "liquidation" (clean_series ~issuer:"acme" ~from "C")
        @ refresh ~issuer:"acme" ~days:monthly "C"
    ; checks =
        [ Series_is (d "2026-07-10", "B", Eligible)
        ; Series_is (d "2026-07-10", "C", Eligible)
        ; Par_25_is (d "2026-07-10", "A", Eligible)
        ; Par_25_is (d "2026-07-10", "B", Excluded Other_par)
        ; Par_25_is (d "2026-07-10", "C", open_ "liquidation" Missing)
        ; Tier (d "2026-07-10", Comparable, 0, 1)
        ]
    }
  ; { name = "suspended"
    ; about = "Dividends stop on July 15 and resume on September 10"
    ; facts =
        issuer
        @ clean_series ~issuer:"acme" ~from "A"
        @ List.concat_map (fun x -> [ fact x x "series:A" "notices" "searched" ]) monthly
        @ [ fact "2026-07-15" "2026-07-15" "series:A" "dividends" "suspended"
          ; fact "2026-09-10" "2026-09-10" "series:A" "dividends" "paying"
          ]
    ; checks =
        [ Series_is (d "2026-07-15", "A", Eligible)
        ; Series_is (d "2026-07-16", "A", Excluded Suspended)
        ; Series_is (d "2026-09-11", "A", Eligible)
        ]
    }
  ; { name = "bankruptcy"
    ; about = "The issuer files a petition on August 5 while its series is still listed"
    ; facts =
        clean_issuer ~from "acme"
        @ clean_series ~issuer:"acme" ~from "A"
        @ List.concat_map (fun x -> [ fact x x "series:A" "notices" "searched" ]) monthly
        @ [ fact "2026-08-05T11:00:00Z" "2026-08-05" "issuer:acme" "bankruptcy" "petition"
          ]
    ; checks =
        [ Series_is (d "2026-08-04", "A", Eligible)
        ; Series_is (d "2026-08-05", "A", Excluded Bankrupt)
        ; Series_is (d "2026-10-05", "A", Excluded Bankrupt)
        ]
    }
  ; { name = "convertibility"
    ; about =
        "A converts only after a change of control and counts. B converts at any time \
         and doesn't. C's text doesn't say"
    ; facts =
        issuer
        @ without "A" "conversion" a
        @ without "B" "conversion" b
        @ without "C" "conversion" (clean_series ~issuer:"acme" ~from "C")
        @ refresh ~issuer:"acme" ~days:monthly "C"
        @ [ fact from from "series:A" "conversion" "change_of_control_only"
          ; fact from from "series:B" "conversion" "convertible"
          ; fact from from "series:C" "conversion" "?"
          ]
    ; checks =
        [ Series_is (d "2026-07-10", "A", Eligible)
        ; Series_is (d "2026-07-10", "B", Excluded Converts)
        ; Series_is (d "2026-07-10", "C", open_ "conversion" Unreadable)
        ]
    }
  ; { name = "delisted"
    ; about = "A leaves its exchange on August 20 and trades over the counter"
    ; facts =
        issuer
        @ clean_series ~issuer:"acme" ~from "A"
        @ List.concat_map (fun x -> [ fact x x "series:A" "notices" "searched" ]) monthly
        @ [ fact "2026-08-07" "2026-08-20" "series:A" "listing" "otc" ]
    ; checks =
        [ Series_is (d "2026-08-19", "A", Eligible)
        ; Series_is (d "2026-08-20", "A", Excluded Not_listed)
        ]
    }
  ; { name = "successor"
    ; about =
        "A merger on August 14 swaps acme's A for bolt's A2. Its terms don't carry over \
         unless a document restates them"
    ; facts =
        issuer
        @ a
        @ clean_issuer ~from "bolt"
        @ [ fact "2026-08-14" "2026-08-14" "series:A" "successor" "A2" ]
        @ without "A2" "rank" (clean_series ~issuer:"bolt" ~from:"2026-08-14" "A2")
        @ refresh ~issuer:"bolt" ~days:[ "2026-09-01" ] "A2"
    ; checks =
        [ Independent (d "2026-08-13", 1, 1)
        ; Series_is (d "2026-08-17", "A", Excluded Replaced)
        ; Series_is (d "2026-08-17", "A2", Eligible)
        ; Independent (d "2026-08-17", 1, 1)
        ; Unaffected_before (d "2026-08-13")
        ]
    }
  ; { name = "issuer-merger"
    ; about =
        "bolt becomes acme's subsidiary, documented on August 3. Two independent issuers \
         become one, and no pair forms across them"
    ; facts =
        issuer
        @ a
        @ clean_issuer ~from "bolt"
        @ clean_series ~issuer:"bolt" ~from "Z"
        @ refresh ~issuer:"bolt" ~days:monthly "Z"
        @ [ fact "2026-08-03" "2026-08-03" "issuer:bolt" "parent" "acme" ]
    ; checks =
        [ Independent (d "2026-08-03", 2, 2)
        ; Independent (d "2026-08-04", 1, 1)
        ; Tier (d "2026-08-04", Equal_rank, 0, 0)
        ]
    }
  ; { name = "stale-terms"
    ; about =
        "An amendment on July 8 makes A's older terms stale until each is restated. Its \
         listing also expires without a newer report"
    ; facts =
        issuer
        @ clean_series ~issuer:"acme" ~from "A"
        @ List.concat_map (fun x -> [ fact x x "series:A" "notices" "searched" ]) monthly
        @ [ fact "2026-07-08" "2026-07-08" "series:A" "terms" "amended"
          ; fact "2026-07-22" "2026-07-08" "series:A" "conversion" "none"
          ]
    ; checks =
        [ Series_is (d "2026-07-08", "A", Eligible)
        ; Series_is (d "2026-07-09", "A", open_ "conversion" Stale)
        ; Series_is (d "2026-07-23", "A", Eligible)
        ; Par_25_is (d "2026-07-23", "A", open_ "liquidation" Stale)
        ; Series_is
            ( d "2026-10-30"
            , "A"
            , Undecided [ "listing", Stale; "dividends", Stale; "bankruptcy", Stale ] )
        ]
    }
  ; { name = "unsearched-notices"
    ; about = "Nobody has searched for notices since June 1, so none found means nothing"
    ; facts = issuer @ clean_series ~issuer:"acme" ~from "A"
    ; checks =
        [ Series_is (d "2026-06-30", "A", Eligible)
        ; Series_is (d "2026-07-02", "A", open_ "redemption" Stale)
        ; Independent (d "2026-07-02", 0, 1)
        ]
    }
  ; { name = "conflict-and-correction"
    ; about =
        "Two documents published together disagree on seniority. One is corrected on \
         August 10, which doesn't settle earlier days"
    ; facts =
        issuer
        @ a
        @ b
        @ [ fact ~source:"other-document" from from "series:B" "rank" "junior"
          ; fact "2026-08-10" from "series:B" "rank" "senior"
          ]
    ; checks =
        [ Tier (d "2026-08-10", Equal_rank, 0, 1)
        ; Tier (d "2026-08-11", Equal_rank, 1, 1)
        ; Unaffected_before (d "2026-08-10")
        ]
    }
  ; { name = "seniority-and-kind"
    ; about = "A senior and a junior series make no pair. Listed debt isn't preferred"
    ; facts =
        issuer
        @ a
        @ clean_series ~issuer:"acme" ~from ~rank:"junior" "B"
        @ refresh ~issuer:"acme" ~days:monthly "B"
        @ without "N" "kind" (clean_series ~issuer:"acme" ~from "N")
        @ refresh ~issuer:"acme" ~days:monthly "N"
        @ [ fact from from "series:N" "kind" "exchange_traded_debt" ]
    ; checks =
        [ Tier (d "2026-07-10", Equal_rank, 0, 0)
        ; Series_is (d "2026-07-10", "N", Excluded Not_preferred)
        ]
    }
  ; { name = "unknown-issuer"
    ; about = "Nothing says who issued Q. It could be a new issuer or A's sibling"
    ; facts =
        issuer
        @ a
        @ without "Q" "issuer" (clean_series ~issuer:"unknown" ~from "Q")
        @ List.filter
            (fun f -> f.entity = Series "Q")
            (refresh ~issuer:"unknown" ~days:monthly "Q")
    ; checks =
        [ Independent (d "2026-07-10", 1, 2); Tier (d "2026-07-10", Equal_rank, 0, 1) ]
    }
  ]
;;

let failures case =
  let t = of_facts case.facts in
  let c = provisional in
  let status_check convention on key want =
    let got = status t c convention ~on key in
    if got = want
    then None
    else
      Some
        (Printf.sprintf
           "%s on %s is %s, want %s"
           key
           (show_day on)
           (status_name got)
           (status_name want))
  in
  let range_check what on (r : range) low high =
    if r = { low; high }
    then None
    else
      Some
        (Printf.sprintf
           "%s on %s is %d-%d, want %d-%d"
           what
           (show_day on)
           r.low
           r.high
           low
           high)
  in
  List.filter_map
    (function
      | Series_is (on, k, want) -> status_check Any_par on k want
      | Par_25_is (on, k, want) -> status_check Par_25 on k want
      | Independent (on, l, h) ->
        range_check "independent issuers" on (count t c Any_par ~on).families l h
      | Tier (on, tier, l, h) ->
        let s = List.assoc tier (count t c Any_par ~on).siblings in
        range_check "issuers with a pair" on s.issuers l h
      | Accrual_gap (on, x, y, want) ->
        (match accrued_bp t ~on x, accrued_bp t ~on y with
         | Some x, Some y when Float.abs (x -. y -. want) < 1e-9 -> None
         | _ -> Some ("accrual gap on " ^ show_day on))
      | Unaffected_before on ->
        let early =
          of_facts (List.filter (fun (f : fact) -> f.known <= decision on) case.facts)
        in
        if
          count t c Any_par ~on = count early c Any_par ~on
          && count t c Par_25 ~on = count early c Par_25 ~on
        then None
        else Some ("later facts changed the count for " ^ show_day on))
    case.checks
;;

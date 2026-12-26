(* The audit verdict at the command line, on the desktop review's invented sample of December 26:
   35 closed-end funds, 15 BDCs and 50 other payers, all dated. *)

open Support

let exe = Filename.concat (Sys.getcwd ()) Sys.argv.(1)

type fund =
  { source : string (** switch, market or issue *)
  ; bought : (int * string) option
    (** shares for the period, and payments on the buying side *)
  }

let outstanding = 1_000_000

(* 40% of a day's volume for each of four payments, at 1% turnover. *)
let large = 4 * 4 * outstanding / 1000

let run funds =
  let d = tmp_dir () in
  let path = Filename.concat d in
  let table name rows =
    write_file
      (path name)
      (String.concat "" (List.map (fun r -> String.concat "\t" r ^ "\n") rows))
  in
  let id i = Printf.sprintf "f%03d" i in
  let stratum i =
    if i < 35 then "closed_end_fund" else if i < 50 then "bdc" else "other"
  in
  let all = List.init 100 Fun.id in
  let source i =
    if i < 50
    then (List.nth funds i).source
    else if i mod 2 = 0
    then "market"
    else "issue"
  in
  table
    "sample"
    ([ "stratum"; "rank"; "use"; "issuer_key"; "doc_id" ]
     :: List.map
          (fun i -> [ stratum i; string_of_int (i + 1); "read"; "i" ^ id i; id i ])
          all);
  table
    "labels"
    ([ "doc_id"; "field"; "value"; "quote" ]
     :: List.concat_map
          (fun i ->
             let row f v = [ id i; f; v; "q" ] in
             [ row "doc_class" "plan"
             ; row "source" (source i)
             ; row "effective_date" "2020-01-01"
             ]
             @
             if source i = "switch"
             then
               [ row "below_nav" "market"; row "at_nav" "issue"; row "above_nav" "issue" ]
             else [])
          all);
  table
    "purchases"
    ([ "doc_id"
     ; "period_end"
     ; "shares_bought"
     ; "dividends"
     ; "buy_side_payments"
     ; "shares_outstanding"
     ; "quote"
     ]
     :: List.concat
          (List.mapi
             (fun i f ->
                match f.bought with
                | None -> []
                | Some (n, side) ->
                  [ [ id i
                    ; "2025-06-30"
                    ; string_of_int n
                    ; "4"
                    ; side
                    ; string_of_int outstanding
                    ; "q"
                    ]
                  ])
             funds));
  let out = path "out" in
  let code =
    Sys.command
      (Filename.quote_command
         exe
         ~stdout:out
         ~stderr:(path "err")
         [ "verdict"
         ; "--labels"
         ; path "labels"
         ; "--sample"
         ; path "sample"
         ; "--purchases"
         ; path "purchases"
         ; "--funds"
         ; "closed_end_fund,bdc"
         ])
  in
  code, read_file out ^ read_file (path "err")
;;

let verdict text =
  List.find
    (String.starts_with ~prefix:"Switching version")
    (String.split_on_char '\n' text)
;;

let check name funds expected code =
  let c, text = run funds in
  if c = 2 then prerr_string text;
  let v = verdict text in
  let v =
    String.sub v (String.rindex v ':' + 2) (String.length v - String.rindex v ':' - 2)
  in
  expect
    (Printf.sprintf "%s: %s (got %s, exit %d)" name expected v c)
    (v = expected && c = code);
  text
;;

let has text a n =
  List.exists
    (fun l ->
       match List.filter (( <> ) "") (String.split_on_char ' ' l) with
       | words -> String.concat " " words = Printf.sprintf "%s %d" a n)
    (String.split_on_char '\n' text)
;;

let () =
  let fund source bought = { source; bought } in
  let many n f = List.init n (fun _ -> f) in
  let switches =
    check "all 50 switch and buy" (many 50 (fund "switch" (Some (large, "?")))) "PASS" 0
  in
  let always =
    check "all 50 always buy" (many 50 (fund "market" (Some (large, "?")))) "KILL" 1
  in
  expect "the two are told apart" (switches <> always);
  expect "50 switch" (has switches "switches between market and issue" 50);
  expect "50 always buy" (has always "always buys in the market" 50);
  let buying = many 16 (fund "switch" (Some (large, "?"))) in
  let zero =
    check
      "16 buy, 34 disclose zero"
      (buying @ many 34 (fund "switch" (Some (0, "?"))))
      "NOT SETTLED"
      0
  in
  let missing =
    check
      "16 buy, 34 disclose nothing"
      (buying @ many 34 (fund "switch" None))
      "NOT SETTLED"
      0
  in
  expect "zero and nothing are told apart" (zero <> missing);
  expect "34 zeros" (has zero "an explicit zero" 34 && has zero "none" 0);
  expect "34 without" (has missing "an explicit zero" 0 && has missing "none" 34);
  ignore
    (check
       "34 zeros in periods known to be above NAV"
       (buying @ many 34 (fund "switch" (Some (0, "0"))))
       "NOT SETTLED"
       0);
  let known =
    check
      "34 zeros though payments fell below NAV"
      (buying @ many 34 (fund "switch" (Some (0, "4"))))
      "KILL"
      1
  in
  expect
    "136 payments on a known side, all buying"
    (has known "on a known side of the rule" 136
     && has known "of those, on the side that buys" 136);
  (* The same total over one buying payment instead of four is four times the size. *)
  let quarter = large / 4 in
  ignore
    (check
       "a quarter of it, side unknown"
       (many 50 (fund "switch" (Some (quarter, "?"))))
       "NOT SETTLED"
       0);
  ignore
    (check
       "a quarter of it, on one payment"
       (many 50 (fund "switch" (Some (quarter, "1"))))
       "PASS"
       0);
  ignore (check "next to nothing" (many 50 (fund "switch" (Some (10, "?")))) "KILL" 1);
  let code, _ = run (many 50 (fund "switch" (Some (large, "0")))) in
  expect "shares bought on no buying payment are refused" (code = 2);
  let code, _ = run (many 50 (fund "switch" (Some (large, "5")))) in
  expect "more buying payments than payments are refused" (code = 2);
  finish ()
;;

(* Generated hostile cases for the H-1 archive witness (Ibit_witness): random leg sets with
   repeats, retransmissions, missing legs and side inversions under permutation, and
   overflowing, truncated or nonnumeric fields. Every leg is constructed here. *)

open Adv
open Ibit_witness

let day_ms = 86_400_000
let slow_day = days_of_civil 2026 6 22
let src day line pos = { date = Printf.sprintf "%08d" day; hour = 0; line; pos }

let pair ?(sign = Buy) ms n =
  let day = utc_day_of_ms ms in
  let tside, tdir, mside, mdir =
    match sign with
    | Buy -> "B", "Open Long", "A", "Close Long"
    | Sell -> "A", "Open Short", "B", "Close Short"
  in
  let t =
    { coin = "BTC"
    ; user = "0xtaker"
    ; oid = string_of_int ((2 * n) + 1)
    ; block_number = string_of_int (1000 + n)
    ; block_time = Printf.sprintf "bt%d" n
    ; side = tside
    ; dir = tdir
    ; crossed = true
    ; px = "100000.5"
    ; sz = "0.01"
    ; time = string_of_int ms
    ; tid = string_of_int (7000 + n)
    ; hash = Printf.sprintf "0xh%d" n
    ; receipt_ms = Some (ms + 40)
    ; source = src day n 0
    }
  in
  ( t
  , { t with
      user = "0xmaker"
    ; oid = string_of_int ((2 * n) + 2)
    ; side = mside
    ; dir = mdir
    ; crossed = false
    ; source = src day n 1
    } )
;;

let run_ok ls =
  match run h1_config ls with
  | Ok r -> r
  | Error e -> failwith (error_name e)
;;

(* A random archive slice: clean pairs, plus with small probability an exact copy from
   another line, a dropped leg, an inverted pair or a content conflict. *)
let slice st =
  let n = 20 + Random.State.int st 60 in
  List.concat
    (List.init n (fun i ->
       let ms = (slow_day * day_ms) + (i * 1_000) + Random.State.int st 999 in
       let t, m = pair ~sign:(if Random.State.bool st then Buy else Sell) ms i in
       match Random.State.int st 30 with
       | 0 -> [ t; m; { t with source = src slow_day (5000 + i) 0 } ]
       | 1 -> [ t ]
       | 2 -> [ { t with side = m.side }; { m with side = t.side } ]
       | 3 -> [ t; m; { m with sz = "0.02"; source = src slow_day (6000 + i) 0 } ]
       | _ -> [ t; m ]))
;;

let test_permutation () =
  let st = rng "witness-permutation" in
  let cases = List.init 300 (fun _ -> slice st) in
  check
    "300 generated slices: the report does not depend on input order"
    (List.for_all (fun ls -> run h1_config ls = run h1_config (shuffle st ls)) cases);
  check
    "300 generated slices: a slice with any planted fault holds"
    (List.for_all
       (fun ls ->
          let r = run_ok ls in
          let clean = List.length ls = 2 * List.length r.matches in
          clean || r.discrepancies <> [])
       cases)
;;

let test_inversion () =
  let st = rng "witness-inversion" in
  check
    "200 slices: inverting both legs' sides of every trade leaves no match"
    (List.for_all
       (fun _ ->
          let ls =
            List.concat
              (List.init 30 (fun i ->
                 let t, m =
                   pair
                     ~sign:(if Random.State.bool st then Buy else Sell)
                     ((slow_day * day_ms) + (i * 1000))
                     i
                 in
                 [ { t with side = m.side }; { m with side = t.side } ]))
          in
          let r = run_ok ls in
          r.matches = [] && r.verdict <> Pass)
       (List.init 200 Fun.id))
;;

let test_hostile_fields () =
  let t, m = pair ((slow_day * day_ms) + 5_000) 1 in
  let malformed ls =
    no_raise (fun () -> run h1_config ls)
    &&
    match run h1_config ls with
    | Ok r -> r.matches = [] && r.verdict <> Pass
    | Error _ -> true
  in
  List.iter
    (fun v ->
       check
         (Printf.sprintf "time %S on both legs: no match, never an exception" v)
         (malformed [ { t with time = v }; { m with time = v } ]))
    [ "99999999999999999999"; "-1"; "1.5"; ""; " 1"; "1e12"; "0x10"; "+1"; "NaN" ];
  check
    "dir and side with trailing space: no match"
    (malformed [ { t with dir = "Open Long " }; m ]);
  check
    "empty side strings: no match"
    (malformed [ { t with side = "" }; { m with side = "" } ]);
  (* The parsers' embargo guard covers receipts: a record known at or after 2026-11-01 is
     a protected-window observation whatever its event time. *)
  let late = (days_of_civil 2026 10 31 * day_ms) + 86_399_000 in
  let lt, lm = pair late 2 in
  known
    ~pr:"PR28 ibit-witness"
    "a leg received at the embargo is refused, like the parsers do"
    (match run h1_config [ { lt with receipt_ms = Some (embargo_day * day_ms) }; lm ] with
     | Error _ -> true
     | Ok r -> r.matches = [])
;;

let () =
  test_permutation ();
  test_inversion ();
  test_hostile_fields ();
  finish "adv_witness"
;;

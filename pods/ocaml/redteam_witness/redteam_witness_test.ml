(* Wave 23N differential attack on the bounded witness. The generator draws every field
   from a handful of values, so keys, blocks and order pairs collide constantly; the
   owner's generator uses realistic widths, where they rarely do. Synthetic only. *)

module W = Ibit_witness
module S = Ibit_witness_stream
module Store = Ibit_spill.Store

let t0 = 1_781_611_200_000 (* 2026-06-16T12:00Z: a few hours past the era change *)
let pick st a = a.(Random.State.int st (Array.length a))

(* [noise]: chance in ten that a field departs from a coherent trade. *)
let leg ~noise st i =
  let or_else d a = if Random.State.int st 10 < noise then pick st a else d in
  let e = t0 + pick st [| 0; 1; 2; -86_400_000 |] in
  let block = pick st [| "7"; "8"; "9" |] in
  let side = pick st [| "B"; "A" |] in
  { W.coin = pick st [| "BTC"; "BTC"; "ETH" |]
  ; user = pick st [| "u1"; "u2" |]
  ; oid = pick st [| "1"; "2"; "3" |]
  ; block_number = block
  ; block_time = or_else ("t" ^ block) [| "t0"; "t7" |]
  ; side
  ; dir =
      or_else
        (if side = "B" then "Open Long" else "Open Short")
        [| "Open Long"; "Close Long"; "Open Short"; "Close Short"; "Spot" |]
  ; crossed = Random.State.bool st
  ; px = or_else "100" [| "100.0" |]
  ; sz = or_else "1" [| "2" |]
  ; time = string_of_int e
  ; tid = or_else (string_of_int i) [| "1"; "2"; "3"; "10" |]
  ; hash = or_else "h" [| "k" |]
  ; receipt_ms =
      (if Random.State.int st 40 < noise
       then None
       else Some (e + (7 * Random.State.int st 9)))
  ; source = { W.date = "20260616"; hour = 12; line = i / 3; pos = i mod 3 }
  }
;;

let shuffle st l =
  List.map snd (List.sort compare (List.map (fun x -> Random.State.bits st, x) l))
;;

let config =
  { W.h1_config with
    documented = [ "8", "t8" ]
  ; criteria = { W.min_matches = 1; min_dates = 1; min_per_sign = 0; both_eras = false }
  }
;;

let clear dir = Array.iter (fun f -> Sys.remove (Filename.concat dir f)) (Sys.readdir dir)

(* Random order, run size, fan-in, and one save and restore in the middle. *)
let streamed st dir legs =
  clear dir;
  let store = Store.create dir in
  let spill = 1 + Random.State.int st 7
  and fan_in = 2 + Random.State.int st 3 in
  let w = ref (S.create ~spill ~fan_in store config) in
  let cut = Random.State.int st (List.length legs + 1) in
  List.iteri
    (fun i l ->
       if i = cut then w := S.restore ~spill ~fan_in store config (S.save !w);
       S.add !w l)
    (shuffle st legs);
  S.finish !w
;;

let () =
  let dir = Filename.temp_dir "rt_witness" "" in
  let bad = ref 0
  and matches = ref 0
  and faults = ref 0 in
  let cases = 3_000 in
  for seed = 1 to cases do
    let st = Random.State.make [| seed; 2318 |] in
    let noise = seed mod 6 in
    let legs = List.init (1 + Random.State.int st 14) (leg ~noise st) in
    (* Clean pairs beside the noise, so both sides of the verdict occur. *)
    let legs =
      List.concat_map
        (fun (l : W.leg) ->
           if Random.State.int st 2 = 0
           then [ l ]
           else (
             let other =
               { l with
                 crossed = not l.crossed
               ; side = (if l.side = "B" then "A" else "B")
               ; dir = (if l.side = "B" then "Open Short" else "Open Long")
               ; oid = (if l.oid = "1" then "2" else "1")
               ; source = { l.source with line = l.source.line + 50 }
               }
             in
             [ l; other ]))
        legs
    in
    match W.run config legs, streamed st dir legs with
    | Ok r, Ok (s, _) ->
      let want = S.summarize r in
      matches := !matches + want.matches;
      faults := !faults + List.length want.discrepancies;
      if want <> s
      then (
        incr bad;
        if !bad <= 3 then Printf.printf "seed %d differs\n" seed)
    | Error _, Error _ -> ()
    | _ ->
      incr bad;
      if !bad <= 3 then Printf.printf "seed %d: one side refused\n" seed
  done;
  clear dir;
  Sys.rmdir dir;
  Printf.printf
    "%s bounded witness equals the in-memory one on %d colliding worlds (%d matches, %d \
     kinds of fault seen)\n"
    (if !bad = 0 then "ok  " else "FAIL")
    cases
    !matches
    !faults;
  if !bad > 0 || !matches = 0 then exit 1
;;

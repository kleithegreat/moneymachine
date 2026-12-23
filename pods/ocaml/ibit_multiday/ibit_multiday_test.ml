(* Multi-day checks of the H-1 replay, detector, admission and matching tape: known time
   against file date and exchange time, identities across files and dates, the UTC
   midnight reset, exact boundaries, ties, future mutation and calendar identity.

   Expected values are worked by hand or come from [Ref], a quadratic restatement of
   Phase 2 §2.3 and H-1 in integers (sizes in thousandths, so USD in thousandths) that
   shares no code with the detector. Checks named "open question" pin what the code does
   today where the registered text does not decide; they are not endorsements. Every
   record is invented. *)

module H = Hl_flow_shock
module R = Ibit_replay
module A = Ibit_admit
module M = Ibit_match

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

(* ---- Time ---- *)

let day_ms = 86_400_000
let date m d = H.days_of_civil 2026 m d
let at ?(ms = 0) dt h m s = (dt * day_ms) + (((((h * 60) + m) * 60) + s) * 1000) + ms
let date_of t = t / day_ms

(* Thursday to Tuesday: a weekend, a Monday and the fast/slow change on June 16. *)
let thu = date 6 11
let fri = thu + 1
let sat = thu + 2
let mon = thu + 4
let tue = thu + 5

(* June is EDT: ET = UTC - 4 h. *)
let et ?ms dt h m s = at ?ms dt (h + 4) m s

let iso t =
  let y, m, d = H.civil_of_days (date_of t) in
  let r = t mod day_ms in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ"
    y
    m
    d
    (r / 3_600_000)
    (r / 60_000 mod 60)
    (r / 1000 mod 60)
    (r mod 1000)
;;

(* ---- Records and lines ---- *)

type payload =
  | Fill of
      { tid : int
      ; px : int
      ; mil : int (* size in thousandths *)
      ; buy : bool
      }
  | Snap of
      { bids : (int * int) list (* price, size in thousandths; best first *)
      ; asks : (int * int) list
      }

type item =
  { file : R.file
  ; e : int (* exchange time *)
  ; r : int (* receipt *)
  ; p : payload
  ; line : string
  }

let known i = max i.e i.r

let render e r = function
  | Fill { tid; px; mil; buy } ->
    let leg side crossed =
      Printf.sprintf
        {|["0xu",{"coin":"BTC","px":"%d.0","sz":"%d.%03d","side":"%s","time":%d,"startPosition":"0.0","dir":"%s","closedPnl":"0.0","hash":"0x1","oid":%d,"crossed":%b,"fee":"0","tid":%d,"feeToken":"USDC","twapId":null}]|}
        px
        (mil / 1000)
        (mil mod 1000)
        (if side then "B" else "A")
        e
        (if side then "Open Long" else "Open Short")
        ((2 * tid) + Bool.to_int crossed)
        crossed
        tid
    in
    Printf.sprintf
      {|{"local_time":"%s","block_time":"%s","block_number":%d,"events":[%s,%s]}|}
      (iso r)
      (iso e)
      (e / 100)
      (leg buy true)
      (leg (not buy) false)
  | Snap { bids; asks } ->
    let side l =
      String.concat
        ","
        (List.map
           (fun (px, mil) ->
              Printf.sprintf
                {|{"px":"%d.0","sz":"%d.%03d","n":1}|}
                px
                (mil / 1000)
                (mil mod 1000))
           l)
    in
    Printf.sprintf
      {|{"time":"%s","ver_num":1,"raw":{"channel":"l2Book","data":{"coin":"BTC","time":%d,"levels":[[%s],[%s]]}}}|}
      (iso r)
      e
      (side bids)
      (side asks)
;;

(* Filed under the hour of [filed], by default its exchange time's. *)
let item ?filed ~e ~r p =
  let f = Option.value filed ~default:e in
  let kind =
    match p with
    | Fill _ -> R.Fills
    | Snap _ -> R.Books
  in
  { file = { kind; date = date_of f; hour = f mod day_ms / 3_600_000 }
  ; e
  ; r
  ; p
  ; line = render e r p
  }
;;

let tids = ref 0

let next_tid () =
  incr tids;
  !tids
;;

let fill ?filed ?tid ?(px = 100_000) ?(buy = true) ?(mil = 32_000) ~e ~r () =
  let tid = Option.value tid ~default:(next_tid ()) in
  item ?filed ~e ~r (Fill { tid; px; mil; buy })
;;

(* Five levels a side around 100,000, each at one size. *)
let snap ?filed ?(n = 5) ~e ~r ~bid ~ask () =
  item
    ?filed
    ~e
    ~r
    (Snap
       { bids = List.init n (fun i -> 99_999 - i, bid)
       ; asks = List.init n (fun i -> 100_001 + i, ask)
       })
;;

(* A buy episode with trigger [u]: prior ask depth about $150,000, $3.2M bought at [u], a
   check at [u + chk] with a third of the prior depth. [tail] closes an expired check. *)
let episode
      ?(prior_k = -61_000)
      ?(prior_e = -61_500)
      ?(chk = 11_000)
      ?(age = 500)
      ?(chk_ask = 100)
      ?(chk_bid = 1_000)
      ?(burst = fun u -> [ fill ~e:(u - 30) ~r:u () ])
      ?(tail = true)
      u
  =
  [ snap ~e:(u - 121_000) ~r:(u - 120_000) ~bid:1_000 ~ask:1_000 ()
  ; snap ~e:(u + prior_e) ~r:(u + prior_k) ~bid:1_000 ~ask:300 ()
  ]
  @ burst u
  @ [ snap ~e:(u + chk - age) ~r:(u + chk) ~bid:chk_bid ~ask:chk_ask () ]
  @ if tail then [ snap ~e:(u + 40_000) ~r:(u + 40_100) ~bid:1_000 ~ask:1_000 () ] else []
;;

(* ---- Running the replay ---- *)

(* Lines by file, files and lines in list order. *)
let by_file items =
  let order = ref [] in
  let tbl = Hashtbl.create 64 in
  List.iter
    (fun i ->
       match Hashtbl.find_opt tbl i.file with
       | Some l -> l := i.line :: !l
       | None ->
         order := i.file :: !order;
         Hashtbl.replace tbl i.file (ref [ i.line ]))
    items;
  List.rev_map (fun f -> f, List.rev !(Hashtbl.find tbl f)) !order
;;

let get = function
  | Ok x -> x
  | Error e -> failwith (R.error_name e)
;;

let batch ?documented ?reuse items = get (R.batch ?documented ?reuse (by_file items))

let stream ?documented ?reuse ?(rev = false) items =
  let t = R.create ?documented ?reuse () in
  by_file items
  |> List.sort (fun ((a : R.file), _) ((b : R.file), _) ->
    let c = compare (a.date, a.hour) (b.date, b.hour) in
    if c <> 0 then c else if rev then compare b a else compare a b)
  |> List.iter (fun (f, ls) -> List.iter (fun l -> get (R.push t f l)) ls);
  get (R.finish t)
;;

let same (a : R.report) (b : R.report) =
  let norm (r : R.report) =
    let tables h =
      Hashtbl.fold (fun k v l -> (k, v) :: l) h [] |> List.sort (fun a b -> compare a b)
    in
    r.days, r.tally, r.signals, r.validity, r.cross_midnight, tables r.shadow_levels
  in
  norm a = norm b
;;

let valid (r : R.report) = r.validity = Ok ()
let day (r : R.report) dt = List.find (fun (d : R.day) -> d.date = dt) r.days
let outcomes r dt = List.map (fun (t : R.trigger) -> t.outcome) (day r dt).registered

let decisions (r : R.report) =
  List.map (fun (s : R.signal) -> s.shock.decision_ms) r.signals
;;

let conflicts (r : R.report) =
  match r.validity with
  | Ok () -> 0
  | Error l ->
    List.fold_left
      (fun n i ->
         match i with
         | R.Conflicts c -> n + List.length c
         | _ -> n)
      0
      l
;;

(* ---- Reference oracle ----

   No horizon: a fill is its (event time, tid), counted once at the earliest known time of
   any copy anywhere in the input. Each UTC known-date stands alone. *)

module Ref = struct
  type res =
    | Shock of bool (* true: depleted *)
    | Refilled
    | Misaligned
    | Stale
    | Cross
    | Expired
    | Open

  type trig =
    { u : int
    ; sign : int
    ; flow : int
    ; b0 : int
    ; d : int option
    ; res : res
    }

  let usd l = List.fold_left (fun a (px, mil) -> a + (px * mil)) 0 l

  (* [(known, event, signed usd)] of every distinct fill, and [(known, event, position,
     bid, ask)] of every valid book in H-1 order. *)
  let distinct items =
    let best = Hashtbl.create 256 in
    let books = ref [] in
    List.iteri
      (fun pos i ->
         match i.p with
         | Fill f ->
           let id = i.e, f.tid in
           let v = known i, i.e, (if f.buy then 1 else -1) * f.px * f.mil in
           (match Hashtbl.find_opt best id with
            | Some old when old <= v -> ()
            | _ -> Hashtbl.replace best id v)
         | Snap s ->
           let good = List.length s.bids = 5 && List.length s.asks = 5 in
           books := (known i, i.e, pos, good, usd s.bids, usd s.asks) :: !books)
      items;
    ( List.sort compare (Hashtbl.fold (fun _ v l -> v :: l) best [])
    , List.sort compare !books )
  ;;

  let canonical items =
    List.stable_sort
      (fun a b -> compare (a.file.date, a.file.hour) (b.file.date, b.file.hour))
      items
  ;;

  let run_day ~shadow ~cooldown fills books dt =
    let on k = date_of k = dt in
    let fills = List.filter (fun (k, _, _) -> on k) fills in
    let all_books = List.filter (fun (k, _, _, _, _, _) -> on k) books in
    let books = List.filter (fun (_, _, _, good, _, _) -> good) all_books in
    let times =
      List.sort_uniq
        compare
        (List.map (fun (k, _, _) -> k) fills
         @ List.map (fun (k, _, _, _, _, _) -> k) all_books)
    in
    let first = List.hd times in
    let pending = ref None
    and cool = ref min_int
    and out = ref [] in
    let close ?d res =
      let t, _ = Option.get !pending in
      pending := None;
      out := { t with d; res } :: !out
    in
    List.iter
      (fun k ->
         (match !pending with
          | Some (t, _) when k > t.u + 16_000 -> close Expired
          | _ -> ());
         List.iter
           (fun (bk, e, _, _, bid, ask) ->
              match !pending with
              | Some (t, prior) when bk = k && k >= t.u + 10_000 ->
                let opp, same = if t.sign > 0 then ask, bid else bid, ask in
                let depleted = 5 * opp < 4 * prior in
                let aligned = 5 * (same - opp) >= same + opp in
                close
                  ~d:k
                  (if not (on e)
                   then Cross
                   else if k - e > 6_000
                   then Stale
                   else if (not depleted) && not shadow
                   then Refilled
                   else if not aligned
                   then Misaligned
                   else (
                     cool := k + cooldown;
                     Shock depleted))
              | _ -> ())
           books;
         let now = List.exists (fun (fk, _, _) -> fk = k) fills in
         if now && !pending = None && k >= !cool && k - first >= 60_000
         then (
           let flow =
             List.fold_left
               (fun a (fk, _, v) -> if fk > k - 60_000 && fk <= k then a + v else a)
               0
               fills
           in
           let known_prior =
             List.filter (fun (bk, _, _, _, _, _) -> bk <= k - 60_000) books
           in
           match List.rev known_prior with
           | (b0, e, _, _, bid, ask) :: _
             when abs flow >= 3_000_000_000 && k - 60_000 - e <= 6_000 && on e ->
             let opp = if flow > 0 then ask else bid in
             if abs flow >= 16 * opp
             then
               pending
               := Some
                    ({ u = k; sign = compare flow 0; flow; b0; d = None; res = Open }, opp)
           | _ -> ()))
      times;
    if !pending <> None then close Open;
    List.rev !out
  ;;

  let run ~shadow items =
    let fills, books = distinct (canonical items) in
    let dates =
      List.sort_uniq
        compare
        (List.map (fun (k, _, _) -> date_of k) fills
         @ List.map (fun (k, _, _, _, _, _) -> date_of k) books)
    in
    let cooldown = if shadow then 60_000 else 900_000 in
    List.concat_map (run_day ~shadow ~cooldown fills books) dates
  ;;

  (* The replay's trigger in the same terms; flow to the nearest thousandth. *)
  let of_replay (t : R.trigger) =
    { u = t.u
    ; sign = t.sign
    ; flow = int_of_float (Float.round (t.flow_usd *. 1e3))
    ; b0 = t.b0_known
    ; d = Option.map (fun (c : R.check) -> c.d) t.check
    ; res =
        (match t.outcome with
         | R.Event R.S -> Shock true
         | Event R.R -> Shock false
         | Refilled -> Refilled
         | Misaligned -> Misaligned
         | Stale_check -> Stale
         | Cross_day_check -> Cross
         | Expired -> Expired
         | Day_reset _ -> Open
         | Conflict_dropped -> failwith "conflict in an oracle fixture")
    }
  ;;

  let agrees items (r : R.report) =
    let all f = List.concat_map (fun d -> List.map of_replay (f d)) r.days in
    run ~shadow:false items = all (fun (d : R.day) -> d.registered)
    && run ~shadow:true items = all (fun (d : R.day) -> d.shadow)
  ;;
end

(* Batch, both stream orders and the oracle, on one input. *)
let agreed ?reuse name items =
  let r = batch ?reuse items in
  check
    (name ^ ": batch = stream = reversed files = oracle")
    (same r (stream ?reuse items)
     && same r (stream ?reuse ~rev:true items)
     && same r (get (R.batch ?reuse (List.rev (by_file items))))
     && Ref.agrees items r);
  r
;;

(* ---- 1. File date, exchange time and known time ---- *)

let () =
  let m = at fri 0 0 0 in
  (* Known times straddle midnight by one millisecond; all are filed on Thursday 23:00. *)
  let one ~e ~r = batch [ fill ~filed:(m - 1) ~e ~r () ] in
  let lands r dt cross =
    List.map (fun (d : R.day) -> d.date) r.R.days = [ dt ] && r.cross_midnight = cross
  in
  check
    "clock: known 23:59:59.999 belongs to its file date"
    (lands (one ~e:(m - 900) ~r:(m - 1)) thu 0);
  check
    "clock: known 00:00:00.000 belongs to the next date, whatever its file"
    (lands (one ~e:(m - 900) ~r:m) fri 1);
  check
    "clock: an exchange time past midnight moves an earlier receipt with it"
    (lands (one ~e:m ~r:(m - 100)) fri 1);
  let sub = fill ~filed:(m - 1) ~e:(m - 900) ~r:(m - 1) () in
  let sub ns =
    let line =
      Str.global_replace
        (Str.regexp_string (iso (m - 1)))
        (Printf.sprintf "2026-06-11T23:59:59.999%sZ" ns)
        sub.line
    in
    batch [ { sub with line } ]
  in
  check
    "clock: a receipt 100 ns after 23:59:59.999 rounds up into the next date"
    (lands (sub "0000") thu 0 && lands (sub "0001") fri 1)
;;

let () =
  (* A burst filed on Thursday but received ten hours late is Friday's flow, at its known
     time, and never Thursday's. *)
  let u = at fri 9 0 0 in
  let r =
    agreed
      "late receipt"
      (episode
         ~burst:(fun u -> [ fill ~filed:(at thu 23 0 0) ~e:(at thu 23 0 5) ~r:u () ])
         u)
  in
  check
    "late receipt: triggers on the known date at the known time"
    (valid r
     && r.cross_midnight = 1
     && List.map (fun (t : R.trigger) -> t.u) (day r fri).registered = [ u ]
     && List.length r.signals = 1)
;;

(* ---- 2. Retransmissions and identities across files and dates ---- *)

(* Half the needed flow is genuine at [u]; the other half exists only if [copy] of an
   earlier fill is counted a second time. *)
let half = 16_000

let with_copy ~first ~copy_filed u =
  let tid = next_tid () in
  let e = fst first in
  [ fill ~tid ~mil:half ~e ~r:(snd first) () ]
  @ episode
      ~burst:(fun u ->
        [ fill ~mil:half ~e:(u - 500) ~r:(u - 400) ()
        ; fill ~filed:copy_filed ~tid ~mil:half ~e ~r:u ()
        ])
      u
;;

let () =
  let u = et fri 10 0 0 in
  let next_day =
    agreed
      "retransmission, next date"
      (with_copy ~first:(at thu 13 0 0, at ~ms:200 thu 13 0 0) ~copy_filed:u u)
  in
  check
    "retransmission: 25 hours later in the next file date, counted once"
    (valid next_day && next_day.tally.dup_tid = 1 && (day next_day fri).registered = []);
  (* A chain: each copy is at most one file date after the last. *)
  let tid = next_tid () in
  let e = at thu 13 0 0 in
  let u = et sat 10 0 0 in
  let chain =
    agreed
      "retransmission, chain"
      ([ fill ~tid ~mil:half ~e ~r:(e + 200) ()
       ; fill ~filed:(at fri 13 0 0) ~tid ~mil:half ~e ~r:(at fri 13 0 0) ()
       ]
       @ episode
           ~burst:(fun u ->
             [ fill ~mil:half ~e:(u - 500) ~r:(u - 400) ()
             ; fill ~filed:u ~tid ~mil:half ~e ~r:u ()
             ])
           u)
  in
  check
    "retransmission: a daily chain is caught on every date"
    (valid chain && chain.tally.dup_tid = 2 && (day chain sat).registered = [])
;;

let () =
  (* Read order against known order across midnight: the copy read first is known on
     Friday, the copy read second on Thursday. The fill happened once, on Thursday. *)
  let tid = next_tid () in
  let e = at thu 23 40 0 in
  let u = at fri 0 5 0 in
  let other = next_tid () in
  let items ~swap =
    let a = fill ~filed:e ~tid ~mil:half ~e ~r:u () in
    let b = fill ~filed:e ~tid ~mil:half ~e ~r:(e + 300) () in
    (if swap then [ b; a ] else [ a; b ])
    @ episode
        ~burst:(fun u -> [ fill ~tid:other ~mil:half ~e:(u - 500) ~r:(u - 400) () ])
        u
  in
  let r = agreed "earliest copy read second" (items ~swap:false) in
  let r' = agreed "earliest copy read first" (items ~swap:true) in
  check
    "earliest copy: known Thursday, so Friday's flow never holds it, in either read order"
    (valid r
     && (day r fri).registered = []
     && (day r thu).flow.trades = 1
     && (day r fri).flow.trades = 1
     && r.tally.dup_tid = 1
     && r.cross_midnight = 0
     && List.map (fun (d : R.day) -> d.flow) r.days
        = List.map (fun (d : R.day) -> d.flow) r'.days);
  (* Three copies, each read later and known on an earlier date than the last. *)
  let tid = next_tid () in
  let c r = fill ~filed:e ~tid ~mil:half ~e ~r () in
  let r = agreed "three copies" [ c (at sat 1 0 0); c (at fri 1 0 0); c (e + 9) ] in
  check
    "earliest copy: three known dates collapse to the first"
    (List.map (fun (d : R.day) -> d.date, d.flow.trades) r.days = [ thu, 1 ]
     && r.tally.dup_tid = 2)
;;

let () =
  (* Conflicts, and tid reuse, across midnight. *)
  let e = at thu 23 59 0 in
  let tid = 900_001 in
  let two ?reuse ?(e2 = e) ?(px = 100_000) filed =
    batch
      ?reuse
      [ fill ~tid ~e ~r:(e + 100) (); fill ~filed ~tid ~px ~e:e2 ~r:(filed + 100) () ]
  in
  let fri1 = at fri 1 0 0
  and sat1 = at sat 1 0 0 in
  check
    "identity: a repeat with another price in the next file date is a conflict"
    (conflicts (two ~px:100_001 fri1) > 0);
  check
    "identity: a tid under a second exchange time in the next file date is a conflict"
    (conflicts (two ~e2:fri1 fri1) > 0);
  let key e = { H.kcoin = "BTC"; kevent_ms = e; ktid = tid } in
  let r = two ~reuse:[ key e; key fri1 ] ~e2:fri1 fri1 in
  check
    "identity: documented reuse across midnight is two fills, one per date"
    (valid r && List.map (fun (d : R.day) -> d.flow.trades) r.days = [ 1; 1 ]);
  check
    "identity: documenting only one of the two does not waive the conflict"
    (conflicts (two ~reuse:[ key e ] ~e2:fri1 fri1) > 0);
  (* Open question (c). The table spans two file dates, so nothing is compared across a
     whole date without a copy. *)
  check
    "open question: a conflicting copy two file dates later is not detected"
    (valid (two ~px:100_001 sat1));
  check
    "open question: undocumented reuse two file dates later is not detected"
    (valid (two ~e2:sat1 sat1))
;;

let () =
  (* Open question (c), quantified: one $1.6M fill repeated [gap] file dates later beside
     $1.6M of genuine flow. Counted twice it manufactures a shock. *)
  let run gap =
    let u = et (thu + gap) 10 0 0 in
    let first = at thu 13 0 0, at ~ms:200 thu 13 0 0 in
    let items = with_copy ~first ~copy_filed:u u in
    items, batch items
  in
  let fate gap =
    let _, r = run gap in
    List.length r.signals, r.tally.dup_tid, valid r
  in
  check
    "open question: gaps of 0 and 1 file dates are caught, 2 and 4 count twice, silently"
    (List.map fate [ 0; 1; 2; 4 ] = [ 0, 1, true; 0, 1, true; 1, 0, true; 1, 0, true ]);
  let items, r = run 2 in
  check
    "open question: the reference with no horizon has no such shock"
    (Ref.run ~shadow:false items = [] && List.length r.signals = 1);
  (* The whole-archive witness has no horizon. It holds unless the block is documented,
     so a complete run is exposed only through documented retransmissions. *)
  let module W = Ibit_witness in
  let legs =
    List.concat_map
      (fun i ->
         match i.p with
         | Snap _ -> []
         | Fill _ ->
           let y, m, d = H.civil_of_days i.file.date in
           (match
              Ibit_handoff.legs_of_fill_line
                ~coin:"BTC"
                ~date:(Printf.sprintf "%04d%02d%02d" y m d)
                ~hour:i.file.hour
                ~line:0
                i.line
            with
            | Ok l -> l
            | Error _ -> failwith "legs"))
      items
  in
  let repeats documented =
    match W.run { W.h1_config with documented } legs with
    | Error _ -> failwith "witness"
    | Ok w ->
      ( List.length
          (List.filter
             (function
               | W.Repeat _ -> true
               | _ -> false)
             w.discrepancies)
      , List.length w.matches )
  in
  let e = at thu 13 0 0 in
  check "open question: the witness sees the same repeat at any gap" (fst (repeats []) > 0);
  check
    "open question: documented, the witness counts two fills where the replay counts \
     three"
    (repeats [ string_of_int (e / 100), iso e ] = (0, 2)
     && List.fold_left (fun n (d : R.day) -> n + d.flow.trades) 0 r.days = 3)
;;

let () =
  (* H-1: a documented retransmission counts once, at its earliest known time. With its
     block listed the horizon no longer matters. *)
  let e = at thu 13 0 0 in
  let documented = [ string_of_int (e / 100), iso e ] in
  let fate gap =
    let u = et (thu + gap) 10 0 0 in
    let items = with_copy ~first:(e, at ~ms:200 thu 13 0 0) ~copy_filed:u u in
    let r = batch ~documented items in
    ( List.length r.signals
    , r.tally.dup_tid
    , r.late_copies
    , valid r && same r (stream ~documented items) )
  in
  check
    "documented copy: gaps of 0, 1, 2 and 4 file dates all count once"
    (List.map fate [ 0; 1; 2; 4 ]
     = [ 0, 1, 0, true; 0, 1, 0, true; 0, 1, 1, true; 0, 1, 1, true ]);
  let tid = 900_002 in
  let sat1 = at sat 1 0 0 in
  let r =
    batch
      ~documented
      [ fill ~tid ~e ~r:(e + 100) (); fill ~filed:sat1 ~tid ~px:100_001 ~e ~r:sat1 () ]
  in
  check
    "documented copy: another price two file dates later is a conflict"
    (conflicts r > 0)
;;

let () =
  (* Random copies filed up to six dates after the original, some received late, all
     documented. Expected by definition: each fill once, at the least known time of any of
     its copies. The session tape must rebuild every date from two dates of files. *)
  let bad = ref 0
  and late = ref 0 in
  for seed = 1 to 150 do
    let rand = Random.State.make [| seed |] in
    let int n = Random.State.int rand n in
    let fills =
      List.init 12 (fun _ ->
        let e = at (thu + int 3) (int 24) (int 60) (int 60) in
        let tid = next_tid () in
        let copies =
          List.init
            (1 + int 4)
            (fun i ->
               let filed = if i = 0 then e else e + (int 7 * day_ms) + int 3_600_000 in
               let slow = if int 5 = 0 then int (3 * day_ms) else int 5_000 in
               fill ~filed ~tid ~mil:(1 + int 40) ~e ~r:(filed + slow) ())
        in
        match copies with
        | [] -> []
        | first :: rest ->
          (* One content for all copies. *)
          first
          :: List.map
               (fun c -> { c with p = first.p; line = render c.e c.r first.p })
               rest)
    in
    let items = List.concat fills in
    let documented =
      List.map (fun l -> string_of_int ((List.hd l).e / 100), iso (List.hd l).e) fills
    in
    let want =
      List.map (fun l -> List.fold_left (fun m i -> min m (known i)) max_int l) fills
      |> List.map date_of
      |> List.sort compare
    in
    let r = stream ~documented items in
    let got =
      List.concat_map
        (fun (d : R.day) -> List.init d.flow.trades (fun _ -> d.date))
        r.days
    in
    late := !late + r.late_copies;
    let tapes =
      List.for_all
        (fun (d : R.day) ->
           let files =
             List.filter
               (fun ((f : R.file), _) -> f.date = d.date || f.date = d.date - 1)
               (by_file items)
           in
           match
             R.session_trades ~documented ~earlier:r.documented_trades ~date:d.date files
           with
           | Error _ -> false
           | Ok (_, flow) ->
             (* A first copy filed earlier still and received today is out of reach: the
                hash then differs and the handoff holds. *)
             flow = d.flow
             || List.exists
                  (fun i -> date_of (known i) = d.date && i.file.date < d.date - 1)
                  items)
        r.days
    in
    if not (valid r && List.sort compare got = want && tapes) then incr bad
  done;
  check
    (Printf.sprintf
       "150 random archives with documented copies (%d filed late): each fill counts once"
       !late)
    (!bad = 0 && !late > 500)
;;

(* ---- 3. Exact boundaries, on the third of four days ---- *)

let four_days = [ thu; fri; mon; tue ]
let u_of dt = et dt 10 0 0

(* The other days hold the plain episode, so any state that leaked would show. *)
let on_monday name items expected =
  let all =
    List.concat_map
      (fun dt -> if dt = mon then items (u_of dt) else episode (u_of dt))
      four_days
  in
  let r = agreed name all in
  check
    (name ^ ": only Monday changes")
    (valid r
     && List.map (outcomes r) four_days
        = [ [ Event S ]; [ Event S ]; expected; [ Event S ] ]);
  day r mon
;;

let () =
  let s = [ R.Event S ] in
  let go name items expected = ignore (on_monday name items expected) in
  go "check at u+9.999 s is too early" (episode ~chk:9_999) [ Expired ];
  go "check at u+10 s" (episode ~chk:10_000) s;
  go "check at u+16 s" (episode ~chk:16_000) s;
  go "check at u+16.001 s is too late" (episode ~chk:16_001) [ Expired ];
  go "check aged 6 s" (episode ~age:6_000) s;
  go "check aged 6.001 s" (episode ~age:6_001) [ Stale_check ];
  go "prior known at u-60 s" (episode ~prior_k:(-60_000)) s;
  go "prior aged 6 s at u-60 s" (episode ~prior_e:(-66_000)) s;
  let d = on_monday "prior aged 6.001 s at u-60 s" (episode ~prior_e:(-66_001)) [] in
  check "prior too old is counted" (d.dtally.stale_prior = 1);
  let d = on_monday "prior known at u-59.999 s" (episode ~prior_k:(-59_999)) [] in
  check "prior too late is counted" (d.dtally.stale_prior = 1);
  let split back u =
    [ fill ~mil:half ~e:(u - back - 30) ~r:(u - back) ()
    ; fill ~mil:half ~e:(u - 30) ~r:u ()
    ]
  in
  go "flow known at u-59.999 s is in the window" (episode ~burst:(split 59_999)) s;
  go "flow known at u-60 s is not" (episode ~burst:(split 60_000)) [];
  let sized mil u = [ fill ~mil ~e:(u - 30) ~r:u () ] in
  go "flow of exactly $3M" (episode ~burst:(sized 30_000)) s;
  go "flow of $2,999,900" (episode ~burst:(sized 29_999)) [];
  (* 5 asks at 0.3 and at 0.24: 0.80 of the prior depth to the cent. *)
  go "check at exactly 0.80 of prior depth" (episode ~chk_ask:240) [ Refilled ];
  go "check just below 0.80" (episode ~chk_ask:239) s
;;

(* ---- 4. First definitive confirmation, never retried ---- *)

let () =
  let again u = [ snap ~e:(u + 14_500) ~r:(u + 15_000) ~bid:1_000 ~ask:100 () ] in
  let go name first expected =
    ignore (on_monday ("first check " ^ name) (fun u -> first u @ again u) [ expected ])
  in
  go "stale, a good book follows" (episode ~age:6_001) R.Stale_check;
  go "refilled, a good book follows" (episode ~chk_ask:300) Refilled;
  go "misaligned, a good book follows" (episode ~chk_bid:110) Misaligned;
  ignore
    (on_monday
       "first check: an invalid book is not a check"
       (fun u ->
          episode ~chk:15_000 u
          @ [ snap ~n:4 ~e:(u + 10_900) ~r:(u + 11_000) ~bid:9 ~ask:9 () ])
       [ Event S ]);
  (* Pending across midnight: the check known at 00:00:00.000 is another day's record. *)
  let u = at thu 23 59 45 in
  let run chk = agreed "check near midnight" (episode ~tail:false ~chk u) in
  let r = run 14_999 in
  check "midnight: a check known at 23:59:59.999 confirms" (outcomes r thu = [ Event S ]);
  let r = run 15_000 in
  check
    "midnight: a check known at 00:00:00.000 does not, and is not carried over"
    (outcomes r thu = [ Day_reset { deadline_passed = false } ]
     && (day r fri).registered = []
     && (day r thu).dtally.pending_at_end = 1
     && r.signals = [])
;;

(* ---- 5. Reset and warm-up ---- *)

let () =
  let m = at fri 0 0 0 in
  let run ?(e = m) ?(first = m) u =
    agreed
      "warm-up"
      (episode (at thu 23 58 0)
       @ [ snap ~filed:e ~e ~r:first ~bid:1_000 ~ask:300 ()
         ; fill ~e:(u - 30) ~r:u ()
         ; snap ~e:(u + 10_500) ~r:(u + 11_000) ~bid:1_000 ~ask:100 ()
         ])
  in
  let r = run (m + 60_000) in
  check
    "warm-up: 60.000 s after the day's first record a trigger counts"
    (outcomes r fri = [ Event S ]);
  check
    "reset: Thursday's 23:58 shock starts no cooldown on Friday"
    (outcomes r thu = [ Event S ] && List.length r.signals = 2);
  let r = run (m + 59_999) in
  check
    "warm-up: 59.999 s after it nothing is evaluated"
    (let d = (day r fri).dtally in
     d.candidates = 0 && d.stale_prior = 0 && d.cross_day_prior = 0);
  let r = run ~e:(m - 100) (m + 60_000) in
  check
    "warm-up: a first record filed on Thursday starts Friday's, but is no prior"
    ((day r fri).registered = [] && (day r fri).dtally.cross_day_prior = 1);
  let r = run ~first:(m + 20_000) ~e:(m + 19_900) (m + 80_000) in
  check
    "warm-up: runs from the first record, not from midnight"
    (outcomes r fri = [ Event S ])
;;

let () =
  (* Flow does not cross the reset, and the shadow's own reset loses nothing: a retained
     check's 60 s cooldown always ends within the next day's 60 s warm-up. *)
  let m = at fri 0 0 0 in
  let r =
    agreed
      "flow across midnight"
      ([ snap ~e:(m - 500) ~r:(m - 400) ~bid:1_000 ~ask:300 ()
       ; fill ~mil:half ~e:(m - 100) ~r:(m - 1) ()
       ; snap ~e:m ~r:m ~bid:1_000 ~ask:300 ()
       ]
       @ [ fill ~mil:half ~e:(m + 59_900) ~r:(m + 60_000) () ])
  in
  check "reset: Thursday's flow is not in Friday's window" ((day r fri).registered = []);
  check
    "reset: shadow cooldown is no longer than the flow warm-up"
    (R.shadow_config.cooldown_ms <= R.h1_config.window_ms
     && M.shadow_cooldown_ms = R.shadow_config.cooldown_ms)
;;

(* ---- 6. Admission blocks, cooldown and the pre-market question ---- *)

let universe l = Result.get_ok (A.universe l)
let rth = [ thu; fri; mon; tue ]
let admit r = Result.get_ok (A.admit (universe rth) (R.confirmations r))

(* The episode whose check is known exactly at [d]. *)
let deciding d = episode (d - 11_000)

let () =
  let blocks d =
    let r = agreed "block edge" (deciding d) in
    ( decisions r = [ d ]
    , List.map (fun (a : A.admission) -> a.session, a.block) (admit r).admitted )
  in
  let is name d want = check ("block: " ^ name) (blocks d = (true, want)) in
  is "09:34:59.999 is outside" (et ~ms:999 mon 9 34 59) [];
  is "09:35:00.000 opens AM" (et mon 9 35 0) [ mon, A.Am ];
  is "12:39:59.999 is AM" (et ~ms:999 mon 12 39 59) [ mon, A.Am ];
  is "12:40:00.000 is PM" (et mon 12 40 0) [ mon, A.Pm ];
  is "15:44:59.999 is PM" (et ~ms:999 mon 15 44 59) [ mon, A.Pm ];
  is "15:45:00.000 is outside" (et mon 15 45 0) []
;;

let () =
  let d = et mon 10 0 0 in
  let second dt = agreed "cooldown" (deciding d @ episode (d + dt)) in
  check "cooldown: no trigger at +899.999 s" (List.length (second 899_999).signals = 1);
  check "cooldown: a trigger at +900 s" (List.length (second 900_000).signals = 2)
;;

(* A session's tape from the fills of [items] as the replay admits them. *)
let tape_of ~date (trades : (int * H.trade) list) =
  let lo, hi = M.required_span date in
  let ticks =
    List.filter_map (fun (_, t) -> M.tick_of_trade ~lag_ms:0 t) trades
    |> List.filter (fun (t : M.tick) -> t.tk >= lo && t.tk <= hi)
  in
  Result.get_ok (M.tape ~lo ~hi ticks)
;;

let session_trades ?reuse ~date items =
  get (R.session_trades ?reuse ~date (by_file items))
;;

let fills_of ~dates items =
  List.filter (fun i -> i.file.kind = R.Fills && List.mem i.file.date dates) items
;;

(* The tape of file date [date] alone, which is what the desktop run reads today. *)
let own_files ~date items = session_trades ~date (fills_of ~dates:[ date ] items)

let two_files ~date items =
  session_trades ~date (fills_of ~dates:[ date - 1; date ] items)
;;

let b1 ~date items =
  let trades, _ = two_files ~date items in
  fst (Result.get_ok (M.grid M.B1 (tape_of ~date trades) ~day:date))
;;

let () =
  (* Open question (a). The same $3.2M burst at 09:34:30 ET, then another at 09:40. *)
  let u1 = et mon 9 34 30
  and u2 = et mon 9 40 0 in
  let items = episode u1 @ episode u2 in
  let r = agreed "pre-market" items in
  check
    "open question: S confirmed at 09:34:41 is refused and silences S until 09:49:41"
    (decisions r = [ u1 + 11_000 ] && (admit r).admitted = []);
  let pts = b1 ~date:mon items in
  let pol = Result.get_ok (M.policy M.registered.policy_cooldown (universe rth) pts) in
  check
    "open question: B1 qualifies from 09:34:30 too, but its cooldown starts at 09:35:00"
    (List.map (fun (a : A.admission) -> a.conf.decision_ms) pol.admitted
     = [ et mon 9 35 0 ]);
  check
    "pre-market: the grid itself starts at 09:35:00.000, window (t-60 s, t]"
    (List.map (fun (p : M.point) -> p.t) pts
     = List.init 30 (fun i -> et mon 9 35 i) @ List.init 60 (fun i -> u2 + (i * 1000)))
;;

let () =
  (* The same for B0: one 2 bp step at 09:34:30 ET on an otherwise flat price. *)
  let lo, hi = M.required_span mon in
  let step = et mon 9 34 30 in
  let tick tk =
    { M.tk; px = (if tk < step then 1e5 else 100_020.); usd = 1.; aggr = 1 }
  in
  let n = (et mon 9 45 0 - lo) / 5_000 in
  let ticks = List.init n (fun i -> tick (lo + (i * 5_000))) in
  let tp = Result.get_ok (M.tape ~lo ~hi ticks) in
  let pts, _ = Result.get_ok (M.grid M.B0 tp ~day:mon) in
  let pol = Result.get_ok (M.policy M.registered.policy_cooldown (universe rth) pts) in
  check
    "open question: B0's cooldown also starts at 09:35:00, not at the 09:34:30 move"
    (List.map (fun (a : A.admission) -> a.conf.decision_ms) pol.admitted
     = [ et mon 9 35 0 ]
     && List.for_all (fun (p : M.point) -> p.t < step + 65_000) pts)
;;

(* ---- 7. Ties ---- *)

let () =
  (* Open question (b): equal decision times go by input order. The detector itself cannot
     produce two shocks at one time. *)
  let c cid : A.confirmation = { cid; decision_ms = et mon 10 0 0; sign = A.Up } in
  let first l =
    match A.admit (universe rth) l with
    | Ok a -> List.map (fun (a : A.admission) -> a.conf.cid) a.admitted
    | Error _ -> []
  in
  check
    "open question: of two decisions at one time the first listed is admitted"
    (first [ c 1; c 2 ] = [ 1 ] && first [ c 2; c 1 ] = [ 2 ])
;;

let () =
  (* A book and a trade received together: the book is seen first, so it can answer an
     earlier trigger but never the one raised at its own time. *)
  let u = u_of mon in
  let tie = u + 10_000 in
  let r =
    agreed
      "tie, book and trade"
      (episode ~chk:10_000 ~chk_ask:300 u
       @ [ snap ~e:(u - 50_500) ~r:(u - 50_000) ~bid:1_000 ~ask:300 ()
         ; fill ~mil:10_000 ~e:(tie - 5) ~r:tie ()
         ])
  in
  check
    "tie: the check at u+10 s resolves before the trade tied with it re-triggers"
    (match (day r mon).registered with
     | [ a; b ] -> a.outcome = Refilled && a.u = u && b.u = tie
     | _ -> false);
  (* Two books received together: exchange time decides which is first. *)
  let late_good = snap ~e:(u + 10_900) ~r:(u + 11_000) ~bid:1_000 ~ask:100 () in
  let early_bad = snap ~e:(u + 10_800) ~r:(u + 11_000) ~bid:1_000 ~ask:300 () in
  let base = episode ~chk:20_000 u in
  let both a b = outcomes (agreed "tie, two books" (base @ [ a; b ])) mon in
  check
    "tie: of two books received together the earlier exchange time is definitive"
    (both late_good early_bad = [ Refilled ] && both early_bad late_good = [ Refilled ]);
  let same_e = snap ~e:(u + 10_900) ~r:(u + 11_000) ~bid:1_000 ~ask:300 () in
  check
    "tie: with equal exchange times, line order decides"
    (both late_good same_e = [ Event S ] && both same_e late_good = [ Refilled ]);
  (* Trades received together are one observation: a buy and its offset never trigger. *)
  let buy = fill ~e:(u - 30) ~r:u ()
  and sell = fill ~buy:false ~e:(u - 20) ~r:u () in
  let net l = outcomes (agreed "tie, offset" (episode ~burst:(fun _ -> l) u)) mon in
  check
    "tie: offsetting trades received together net to zero in either order"
    (net [ buy; sell ] = [] && net [ sell; buy ] = [])
;;

let () =
  (* B1 and the detector read one flow, so they must agree at exactly $3M whatever the
     order of tied fills. These six come to $3,000,000.00, but a left-to-right float sum
     gives $2,999,999.9999999995 in one direction. *)
  let six =
    [ 99_997, 4_318
    ; 99_993, 3_459
    ; 100_000, 4_443
    ; 99_998, 5_626
    ; 99_990, 5_966
    ; 99_969, 6_191
    ]
  in
  let usd (px, mil) = float_of_int px *. (float_of_int mil /. 1e3) in
  let naive l = List.fold_left (fun a x -> a +. usd x) 0. l in
  let u = et mon 11 0 0 in
  let run l =
    let burst u = List.map (fun (px, mil) -> fill ~px ~mil ~e:(u - 30) ~r:u ()) l in
    let items = episode ~burst u in
    let r = batch items in
    let trades, _ = two_files ~date:mon items in
    ( List.map (fun (t : R.trigger) -> t.flow_usd) (day r mon).registered
    , M.f60 (tape_of ~date:mon trades) u
    , List.length (b1 ~date:mon items) )
  in
  check
    "tie: at exactly $3M, B1 and the detector agree under either order of tied fills"
    (naive six < 3e6
     && naive (List.rev six) = 3e6
     && run six = ([ 3e6 ], 3e6, 60)
     && run (List.rev six) = ([ 3e6 ], 3e6, 60));
  (* Open question: each price times size is a rounded float, so a few exact decimal
     totals of $3M land one step below it, for the detector and B1 alike. *)
  let seven =
    List.map (fun mil -> 100_000, mil) [ 100; 200; 300; 700; 1_100; 9_700; 17_900 ]
  in
  check
    "open question: these seven fills total $3,000,000 in decimals and do not trigger"
    (List.fold_left (fun a (px, mil) -> a + (px * mil)) 0 seven = 3_000_000_000
     && run seven = ([], Float.pred 3e6, 0))
;;

(* ---- 8. The matching tape against the replay ---- *)

let f_at ~date (trades, _) t = M.f60 (tape_of ~date trades) t

let () =
  let u = u_of fri in
  (* A fill of Thursday's file received inside Friday's session. *)
  let late =
    episode ~burst:(fun u -> [ fill ~filed:(at thu 23 0 0) ~e:(at thu 23 5 0) ~r:u () ]) u
  in
  let r = agreed "tape, late record" late in
  let flow = (day r fri).flow in
  check
    "tape: Friday's files alone miss a Thursday fill received in the session"
    (f_at ~date:fri (own_files ~date:fri late) u = 0.
     && snd (own_files ~date:fri late) <> flow);
  check
    "tape: with Thursday's files the tape is the detector's flow"
    (f_at ~date:fri (two_files ~date:fri late) u = 3_200_000.
     && snd (two_files ~date:fri late) = flow);
  (* A Friday repeat of a fill first filed on Thursday. *)
  let copy = with_copy ~first:(at thu 13 0 0, at ~ms:200 thu 13 0 0) ~copy_filed:u u in
  let r = agreed "tape, repeated record" copy in
  let flow = (day r fri).flow in
  check
    "tape: Friday's files alone count a repeat of Thursday's fill, enough for a B1 point"
    (f_at ~date:fri (own_files ~date:fri copy) u = 3_200_000.
     && (day r fri).registered = []
     && snd (own_files ~date:fri copy) <> flow);
  check
    "tape: with Thursday's files it does not"
    (f_at ~date:fri (two_files ~date:fri copy) u = 1_600_000.
     && snd (two_files ~date:fri copy) = flow
     && b1 ~date:fri copy = []);
  (* Friday's own fill received on Saturday is outside the session either way. *)
  let after = episode u @ [ fill ~e:(at fri 23 59 59) ~r:(at sat 0 0 1) () ] in
  let r = agreed "tape, received next day" after in
  check
    "tape: a fill received the next day is in neither the session's tape nor its flow"
    (snd (own_files ~date:fri after) = (day r fri).flow
     && (day r fri).flow.trades = 1
     && (day r sat).flow.trades = 1);
  (* What two dates of files cannot rebuild is refused by the hash, not used. *)
  let older =
    episode
      ~burst:(fun u -> [ fill ~filed:(at thu 13 0 0) ~e:(at thu 13 0 0) ~r:u () ])
      (u_of sat)
  in
  let r = agreed "tape, two dates late" older in
  check
    "tape: a fill filed two dates before its receipt shows as a flow mismatch"
    (snd (two_files ~date:sat older) <> (day r sat).flow)
;;

let () =
  (* Tied receipts: the last price is by exchange time, then line, as the replay orders. *)
  let u = u_of fri in
  let hi = fill ~px:100_010 ~mil:1 ~e:(u - 10) ~r:u ()
  and lo = fill ~px:99_990 ~mil:1 ~e:(u - 20) ~r:u () in
  let price l = M.price (tape_of ~date:fri (fst (own_files ~date:fri l))) u in
  check
    "tape: of tied receipts the latest exchange time sets the price, in either line order"
    (price [ hi; lo ] = Some 100_010. && price [ lo; hi ] = Some 100_010.);
  (* Conflicting copies: the replay blocks and is invalid; the tape drops both alike. *)
  let tid = next_tid () in
  let c px r = fill ~tid ~px ~mil:half ~e:(u - 500) ~r () in
  let items l = episode ~burst:(fun _ -> l) u in
  let tied = items [ c 100_000 u; c 100_001 u ] in
  let later = items [ c 100_000 (u - 400); c 100_001 u ] in
  let ok i =
    let r = batch i in
    conflicts r > 0
    && (day r fri).registered = []
    && snd (two_files ~date:fri i) = (day r fri).flow
  in
  check
    "tape: conflicting copies leave the same trades in tape and flow"
    (ok tied && ok later);
  (* Documented reuse on both sides of midnight keeps both fills in both. *)
  let tid = next_tid () in
  let e1 = at thu 23 59 59
  and e2 = u - 30 in
  let i =
    [ fill ~tid ~e:e1 ~r:e1 () ] @ episode ~burst:(fun u -> [ fill ~tid ~e:e2 ~r:u () ]) u
  in
  let key e = { H.kcoin = "BTC"; kevent_ms = e; ktid = tid } in
  let reuse = [ key e1; key e2 ] in
  let r = batch ~reuse i in
  let trades, id = session_trades ~reuse ~date:fri (fills_of ~dates:[ thu; fri ] i) in
  check
    "tape: documented reuse is one fill per date in both"
    (valid r
     && id = (day r fri).flow
     && List.length trades = 1
     && List.length r.signals = 1)
;;

let () =
  let inside d =
    let lo, hi = M.required_span d in
    date_of lo = d && date_of hi = d && H.et_day lo = d && H.et_day hi = d
  in
  check
    "tape: a session's span is one UTC date, so the midnight reset cannot cut it"
    (List.for_all inside (List.init 211 (fun i -> date 4 3 + i)))
;;

(* ---- 9. Calendar identity ---- *)

let () =
  let r =
    agreed
      "calendar"
      (List.concat_map (fun dt -> deciding (et dt 10 0 0)) [ thu; fri; sat; mon; tue ]
       (* 20:30 ET on Monday is Tuesday in UTC. *)
       @ deciding (et mon 20 30 0))
  in
  let a = admit r in
  check
    "calendar: signals carry the UTC date of the decision, in order"
    (List.map (fun (s : R.signal) -> s.cid, s.date) r.signals
     = [ 0, thu; 1, fri; 2, sat; 3, mon; 4, tue; 5, tue ]);
  check
    "calendar: sessions are ET days; a Saturday and an ET evening are never admitted"
    (List.map (fun (x : A.admission) -> x.session, x.conf.cid) a.admitted
     = [ thu, 0; fri, 1; mon, 3; tue, 5 ]
     && List.map (fun ((c : A.confirmation), w) -> c.cid, w) a.refused
        = [ 2, A.Outside_universe; 4, A.Outside_blocks ]);
  check
    "calendar: in a session the ET day, UTC date and signal date are one"
    (List.for_all
       (fun (x : A.admission) ->
          x.session = date_of x.conf.decision_ms
          && x.session = H.et_day x.conf.decision_ms)
       a.admitted);
  check
    "calendar: Monday starts a week, Sunday ends it"
    (let w = A.week_of_date in
     w thu = w (thu + 3) && w mon = w thu + 1 && w tue = w mon && H.weekday mon = 1);
  check
    "calendar: June 15 is fast and June 16 slow"
    (A.era_of_date mon = Some Fast && A.era_of_date tue = Some Slow);
  let m = R.slow_measurement r a in
  check
    "calendar: slow counts take the UTC date of the trigger, not its ET day"
    (m.accepted_triggers = 2 && m.admitted = 1)
;;

(* ---- 10. Random six-day streams against the oracle ---- *)

(* Episodes crowd midnight, the block edges and the pre-market; times are jittered by a
   millisecond around every rule's edge. A third of the fills repeat, in the same file or
   the next date's, in either known order, never more than a file date after the last. *)
let random_days seed =
  let st = Random.State.make [| 0x23e; seed |] in
  let int n = Random.State.int st n in
  let pick l = List.nth l (int (List.length l)) in
  let jit () = pick [ -1; 0; 0; 1 ] in
  let out = ref [] in
  let add i = out := i :: !out in
  let last = at (tue + 1) 0 0 0 in
  let fill_at ~buy ~mil ~e ~r =
    let tid = next_tid () in
    let px = 99_990 + int 20 in
    let put ?filed r = add (fill ?filed ~tid ~px ~mil ~buy ~e ~r ()) in
    match int 9 with
    | 0 ->
      put r;
      put ~filed:r (r + int 90_000)
    | 1 ->
      put r;
      let r' = r + day_ms - 3_600_000 + int 3_600_000 in
      if r' < last then put ~filed:r' r'
    | 2 ->
      (* read first, known later: sometimes past midnight *)
      put ~filed:e (r + int 40_000);
      put ~filed:e r
    | _ -> put r
  in
  let around u =
    let buy = int 4 > 0 in
    let book ?n ~e ~r ~opp ~same () =
      let bid, ask = if buy then same, opp else opp, same in
      add (snap ?n ~e ~r ~bid ~ask ())
    in
    let prior = 200 + int 150 in
    let pk = u - 60_000 - pick [ 0; 0; 1; 900; -1 ] in
    book ~e:(u - 125_000) ~r:(u - 124_000 - int 900) ~opp:1_000 ~same:1_000 ();
    book
      ~e:(min pk (u - 66_000 + pick [ 0; 1; -1; 3_000; 5_000 ]))
      ~r:pk
      ~opp:prior
      ~same:1_000
      ();
    let n = 1 + int 3 in
    let total = pick [ 28_000; 31_000; 34_000; 60_000 ] in
    for i = 1 to n do
      let back = if i = n then 0 else pick [ 59_999; 60_000; int 50_000 ] in
      fill_at ~buy ~mil:(total / n) ~e:(u - back - int 400) ~r:(u - back)
    done;
    if int 3 = 0 then fill_at ~buy:(not buy) ~mil:(int 9_000 + 1) ~e:(u - 5) ~r:u;
    if int 2 = 0
    then book ~n:(4 + int 2) ~e:(u + 5_000) ~r:(u + 5_100) ~opp:200 ~same:900 ();
    for _ = 1 to 1 + int 2 do
      let k = u + pick [ 10_000; 16_000; 11_000 + int 4_000 ] + jit () in
      let e = k - pick [ 6_000; 6_001; int 5_000; int 5_000 ] in
      book
        ~e
        ~r:k
        ~opp:(pick [ 60; prior * 4 / 5; prior; 150 ])
        ~same:(pick [ 80; 900 ])
        ()
    done;
    if int 2 = 0 then fill_at ~buy ~mil:20_000 ~e:(u + 30_000) ~r:(u + 30_000 + int 9_000)
  in
  List.iter
    (fun dt ->
       let m = dt * day_ms in
       List.iter
         (fun base ->
            if int 5 > 0 then around (m + base + pick [ 0; int 20_000; jit () ]))
         [ 60_000
         ; 130_000
         ; 47_990_000 (* 09:19:50 ET *)
         ; 48_889_000 (* checks land on 09:35:00 *)
         ; 59_989_000 (* and on 12:40:00 *)
         ; 60_300_000
         ; 71_089_000 (* and on 15:45:00 *)
         ; 86_355_000
         ; 86_384_000
         ])
    [ thu; fri; sat; sat + 1; mon; tue ];
  (* Nothing may be known past the last file date's end here; drop what would be. *)
  let l = List.filter (fun i -> known i < last) (List.rev !out) in
  let arr = Array.of_list l in
  for i = Array.length arr - 1 downto 1 do
    let j = int (i + 1) in
    let x = arr.(i) in
    arr.(i) <- arr.(j);
    arr.(j) <- x
  done;
  Array.to_list arr
;;

(* One self-resetting detector over every raw record, copies included. *)
let one_detector items =
  let records =
    List.concat_map
      (fun i ->
         match H.parse_line ~coin:"BTC" i.line with
         | Ok l -> l
         | Error _ -> failwith "parse")
      (Ref.canonical items)
  in
  fst (H.detect R.h1_config records)
;;

(* What was settled by [cut]: checks known by then, signals, admissions, B1 points. *)
let settled cut items =
  let r = batch items in
  let done_ (t : R.trigger) =
    match t.check, t.outcome with
    | Some c, _ -> c.d <= cut
    | None, Expired -> t.u + 40_000 <= cut
    | None, Day_reset _ -> ((date_of t.u + 1) * day_ms) - 1 <= cut
    | None, _ -> false
  in
  let trig f = List.concat_map (fun d -> List.filter done_ (f d)) r.days in
  let adm =
    List.filter (fun (a : A.admission) -> a.conf.decision_ms <= cut) (admit r).admitted
  in
  let points =
    List.concat_map
      (fun date -> List.filter (fun (p : M.point) -> p.t <= cut) (b1 ~date items))
      rth
  in
  ( trig (fun (d : R.day) -> d.registered)
  , trig (fun (d : R.day) -> d.shadow)
  , List.filter (fun (s : R.signal) -> s.shock.decision_ms <= cut) r.signals
  , adm
  , points )
;;

(* Drop everything known after [cut]; put back sweeps, thin books, repeats and conflicting
   copies of earlier fills, all known later. *)
let mutate cut items =
  let past = List.filter (fun i -> known i <= cut) items in
  let copies =
    List.filteri (fun i _ -> i mod 7 = 0) past
    |> List.filter_map (fun i ->
      match i.p with
      | Fill f when cut + 1 >= i.e ->
        let mil = if i.r mod 2 = 0 then f.mil else f.mil + 1 in
        Some (item ~filed:(cut + 1) ~e:i.e ~r:(cut + 1) (Fill { f with mil }))
      | _ -> None)
  in
  past
  @ copies
  @ [ fill ~buy:false ~mil:900_000 ~e:(cut + 1) ~r:(cut + 1) ()
    ; snap ~e:(cut + 1) ~r:(cut + 1) ~bid:1 ~ask:9_000 ()
    ]
  @ episode (cut + 200_000)
;;

let () =
  let seen = Hashtbl.create 16 in
  let evenings = ref 0
  and repeats = ref 0
  and moved = ref 0 in
  List.iter
    (fun seed ->
       let items = random_days seed in
       let name = Printf.sprintf "random %d" seed in
       let r = agreed name items in
       check
         (name ^ ": valid, and one detector over all raw copies gives the same shocks")
         (valid r
          && one_detector items = List.concat_map (fun (d : R.day) -> d.shocks) r.days);
       check
         (name ^ ": every session's tape is the detector's flow")
         (List.for_all
            (fun date ->
               let trades, id = two_files ~date items in
               let tp = tape_of ~date trades in
               let lo, hi = M.required_span date in
               id = (day r date).flow
               && List.for_all
                    (fun (t : R.trigger) ->
                       t.u < lo + 60_000 || t.u > hi || M.f60 tp t.u = t.flow_usd)
                    ((day r date).registered @ (day r date).shadow))
            [ fri; mon; tue ]);
       repeats := !repeats + r.tally.dup_tid;
       moved := !moved + r.cross_midnight;
       List.iter
         (fun (t : R.trigger) ->
            Hashtbl.replace seen t.outcome ();
            if date_of t.u <> H.et_day t.u then incr evenings)
         (List.concat_map (fun (d : R.day) -> d.registered @ d.shadow) r.days);
       (* Cuts at midnights, at decisions and triggers, and one millisecond before. *)
       let marks =
         [ at fri 0 0 0; at mon 0 0 0 ]
         @ List.filteri (fun i _ -> i mod 5 = 0) (decisions r)
         @ (List.concat_map (fun (d : R.day) -> d.registered) r.days
            |> List.filteri (fun i _ -> i mod 11 = 0)
            |> List.map (fun (t : R.trigger) -> t.u))
       in
       let cuts = List.concat_map (fun t -> [ t - 1; t ]) marks in
       if seed <= 3
       then
         check
           (Printf.sprintf
              "%s: nothing settled by any of %d cuts moves"
              name
              (List.length cuts))
           (List.for_all (fun c -> settled c items = settled c (mutate c items)) cuts))
    [ 1; 2; 3; 4; 5; 6; 7; 8 ];
  check
    "random: every outcome, repeats and cross-midnight records occur"
    (List.for_all
       (Hashtbl.mem seen)
       [ R.Event S
       ; Event R
       ; Refilled
       ; Misaligned
       ; Stale_check
       ; Expired
       ; Day_reset { deadline_passed = false }
       ]
     && !repeats > 50
     && !moved > 5
     && !evenings > 5)
;;

let () =
  if !failures > 0
  then (
    Printf.printf "%d FAILED\n" !failures;
    exit 1)
  else print_endline "all ibit_multiday checks passed"
;;

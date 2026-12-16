(* Generated hostile archive streams for the H-1 replay (Ibit_replay): random worlds written
   as hour files, then cut, damaged, duplicated, reordered and retransmitted across
   midnight; plus file and clock boundary errors. Every line is invented here. *)

open Adv
open Adv_hl
module R = Ibit_replay

let iso t =
  let z = t / day in
  let y, m, d = H.civil_of_days z in
  let r = t - (z * day) in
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

let file_of kind k = { R.kind; date = k / day; hour = k mod day / 3_600_000 }

let levels a =
  String.concat
    ","
    (Array.to_list
       (Array.map
          (fun (l : H.level) ->
             Printf.sprintf {|{"px":"%.4f","sz":"%.9f","n":1}|} l.lpx l.lsz)
          a))
;;

let book_line (b : H.book) k =
  ( file_of R.Books k
  , Printf.sprintf
      {|{"time":"%s","ver_num":1,"raw":{"channel":"l2Book","data":{"coin":"BTC","time":%d,"levels":[[%s],[%s]]}}}|}
      (iso k)
      b.bevent_ms
      (levels b.bids)
      (levels b.asks) )
;;

let fill_ev ~side ~crossed (t : H.trade) =
  Printf.sprintf
    {|["0xuser",{"coin":"BTC","px":"%.4f","sz":"%.9f","side":"%s","time":%d,"startPosition":"0.0","dir":"Open Long","closedPnl":"0.0","hash":"0x1","oid":1,"crossed":%b,"fee":"0.01","tid":%d,"feeToken":"USDC","twapId":null}]|}
    t.px
    t.sz
    side
    t.event_ms
    crossed
    t.tid
;;

let fills_line ts k =
  let evs =
    List.concat_map
      (fun (t : H.trade) ->
         let a, b = if t.aggressor = H.Buy then "B", "A" else "A", "B" in
         [ fill_ev ~side:a ~crossed:true t; fill_ev ~side:b ~crossed:false t ])
      ts
  in
  let e = (List.hd ts : H.trade).event_ms in
  ( file_of R.Fills k
  , Printf.sprintf
      {|{"local_time":"%s","block_time":"%s","block_number":1,"events":[%s]}|}
      (iso k)
      (iso e)
      (String.concat "," evs) )
;;

(* A world as archive lines: one line per known book, one per known fills block (prints
   sharing event time and receipt). Never-known records have no line. *)
let lines_of rs =
  let blocks = Hashtbl.create 64 in
  let out = ref [] in
  List.iter
    (function
      | H.Book ({ breceipt_ms = Some k; _ } as b) -> out := book_line b k :: !out
      | H.Trade ({ receipt_ms = Some k; _ } as t) ->
        let key = t.event_ms, k in
        Hashtbl.replace
          blocks
          key
          (t :: Option.value ~default:[] (Hashtbl.find_opt blocks key))
      | _ -> ())
    rs;
  Hashtbl.iter (fun (_, k) ts -> out := fills_line (List.rev ts) k :: !out) blocks;
  List.sort compare !out
;;

let by_file items =
  let tbl = Hashtbl.create 8 in
  List.iter
    (fun (f, l) ->
       Hashtbl.replace tbl f (l :: Option.value ~default:[] (Hashtbl.find_opt tbl f)))
    items;
  Hashtbl.fold (fun f ls acc -> (f, List.rev ls) :: acc) tbl [] |> List.sort compare
;;

let get = function
  | Ok x -> x
  | Error e -> failwith (R.error_name e)
;;

let batch items = R.batch (by_file items)

(* Streaming with hours ascending and, inside an hour, a random interleaving of the
   hour's files that keeps each file's own line order. *)
let stream st items =
  let t = R.create () in
  let files = by_file items in
  let hours =
    List.sort_uniq compare (List.map (fun ((f : R.file), _) -> f.date, f.hour) files)
  in
  let res = ref (Ok ()) in
  List.iter
    (fun h ->
       let qs =
         ref
           (List.filter_map
              (fun ((f : R.file), ls) ->
                 if (f.date, f.hour) = h then Some (f, ls) else None)
              files)
       in
       while !qs <> [] do
         let i = Random.State.int st (List.length !qs) in
         let f, ls = List.nth !qs i in
         (match ls with
          | l :: _ -> if !res = Ok () then res := R.push t f l
          | [] -> ());
         qs
         := List.filteri (fun j _ -> j <> i) !qs
            @
            match ls with
            | _ :: (_ :: _ as tl) -> [ f, tl ]
            | _ -> []
       done)
    hours;
  match !res with
  | Error e -> Error e
  | Ok () -> R.finish t
;;

let signals (r : R.report) = List.map (fun (s : R.signal) -> s.shock) r.signals
let shocks (r : R.report) = List.concat_map (fun (d : R.day) -> d.shocks) r.days

let malformed (r : R.report) =
  match r.validity with
  | Ok () -> 0
  | Error is ->
    List.fold_left
      (fun a -> function
         | R.Malformed_lines n -> a + n
         | _ -> a)
      0
      is
;;

let n_worlds = 12

(* Worlds of 100 minutes from 12:30 UTC, so every world spans two hour boundaries. *)
let worlds =
  let st = rng "replay-worlds" in
  List.init n_worlds (fun i ->
    let start = utc 2026 4 6 12 30 + (2 * i * day) in
    lines_of (world st ~start ~span:6_000_000))
;;

let base = List.map (fun ls -> ls, get (batch ls)) worlds

let test_coverage () =
  let n = List.fold_left (fun a (_, r) -> a + List.length r.R.signals) 0 base in
  Printf.printf "info %d worlds as archive lines: %d signals\n" n_worlds n;
  check
    "the generated archive lines produce signals and replay validly"
    (n > 0 && List.for_all (fun (_, r) -> r.R.validity = Ok ()) base)
;;

let test_stream () =
  let st = rng "replay-stream" in
  check
    "random interleaving of an hour's files: streaming equals batch"
    (List.for_all
       (fun (ls, r) ->
          match stream st ls with
          | Ok s -> signals s = signals r && shocks s = shocks r
          | Error _ -> false)
       base);
  check
    "batch input with files and lines listed in reverse file order: same report"
    (List.for_all
       (fun (ls, r) ->
          match R.batch (List.rev (by_file ls)) with
          | Ok s -> signals s = signals r && s.validity = r.validity
          | Error _ -> false)
       base)
;;

(* Truncated copies of real lines inserted beside the originals: each is counted as
   malformed and nothing else changes. *)
let test_damage () =
  let st = rng "replay-damage" in
  check
    "truncated line copies: signals unchanged and each copy counted malformed"
    (List.for_all
       (fun (ls, r) ->
          let extra = ref 0 in
          let damaged =
            List.concat_map
              (fun ((f, l) as x) ->
                 if Random.State.int st 40 = 0
                 then (
                   incr extra;
                   [ x; f, String.sub l 0 (Random.State.int st (String.length l)) ])
                 else [ x ])
              ls
          in
          match batch damaged with
          | Ok d -> signals d = signals r && malformed d = !extra
          | Error _ -> false)
       base);
  check
    "a stream cut mid-line at the end of its last file: refused line counted, rest kept"
    (List.for_all
       (fun (ls, r) ->
          let last_f, last_l = List.nth ls (List.length ls - 1) in
          let cut = List.filteri (fun i _ -> i < List.length ls - 1) ls in
          match
            batch (cut @ [ last_f, String.sub last_l 0 (String.length last_l / 2) ])
          with
          | Ok d -> malformed d = 1 && List.length d.R.signals <= List.length r.R.signals
          | Error _ -> false)
       base);
  check
    "exact duplicate lines inside the same file: signals unchanged"
    (List.for_all
       (fun (ls, r) ->
          let dup =
            List.concat_map
              (fun x -> if Random.State.int st 15 = 0 then [ x; x ] else [ x ])
              ls
          in
          match batch dup with
          | Ok d -> signals d = signals r
          | Error _ -> false)
       base)
;;

(* A fills block known just before midnight, and a retransmission of the same block that
   another node received just after midnight, so it lands in the next date's hour-0 file.
   Same event time, same tids: one trade. *)
let test_midnight_retransmission () =
  let d0 = H.days_of_civil 2026 6 22 in
  let mid = (d0 + 1) * day in
  let tr k =
    { H.coin = "BTC"
    ; px = 100.
    ; sz = 1e5
    ; aggressor = H.Buy
    ; event_ms = mid - 900
    ; receipt_ms = Some k
    ; tid = 4242
    ; tsource = H.Archive_fills
    }
  in
  let before = fills_line [ tr (mid - 300) ] (mid - 300) in
  let after = fills_line [ tr (mid + 400) ] (mid + 400) in
  let trades_in (r : R.report) =
    List.fold_left (fun a (d : R.day) -> a + d.dtally.H.trades) 0 r.days
  in
  match batch [ before ], batch [ before; after ] with
  | Ok one, Ok two ->
    known
      ~pr:"PR34 ibit-replay"
      "a retransmitted fills block filed after midnight still counts as the same trade"
      (trades_in two = trades_in one)
  | _ -> check "midnight retransmission inputs replay" false
;;

let test_errors () =
  let f = { R.kind = R.Books; date = H.days_of_civil 2026 6 22; hour = 13 } in
  let ok_line =
    snd
      (book_line
         { H.bcoin = "BTC"
         ; bevent_ms = (f.date * day) + (13 * 3_600_000) + 10
         ; breceipt_ms = None
         ; bids = five 99. (-1.) 1e6
         ; asks = five 101. 1. 1e6
         ; bsource = H.Archive_book
         }
         ((f.date * day) + (13 * 3_600_000) + 20))
  in
  let is_err name = function
    | Error e -> R.error_name e = name
    | Ok _ -> false
  in
  let name = function
    | Error e -> R.error_name e
    | Ok _ -> "ok"
  in
  List.iter
    (fun h ->
       check
         (Printf.sprintf "hour %d is refused as a bad file" h)
         (match R.push (R.create ()) { f with hour = h } ok_line with
          | Error (R.Bad_file _) -> true
          | _ -> false))
    [ -1; 24; max_int; min_int ];
  let emb = H.days_of_civil 2026 11 1 in
  check
    "a file dated at the embargo is refused"
    (match R.push (R.create ()) { f with date = emb; hour = 0 } ok_line with
     | Error (R.Bad_file _) -> true
     | _ -> false);
  check
    "a file dated max_int is refused, not wrapped"
    (match R.push (R.create ()) { f with date = max_int } ok_line with
     | Error (R.Bad_file _) -> true
     | _ -> false);
  let t = R.create () in
  ignore (R.push t f ok_line);
  ignore (R.push t { f with hour = 14 } ok_line);
  let back = R.push t f ok_line in
  check
    "returning to a closed hour is refused"
    (match back with
     | Error (R.Hour_regressed _) -> true
     | _ -> false);
  check
    "after an error every later push repeats it"
    (name (R.push t { f with hour = 15 } ok_line) = name back);
  check
    "after an error finish repeats it"
    (match R.finish t with
     | Error e -> R.error_name e = name back
     | Ok _ -> false);
  let t = R.create () in
  ignore (R.push t { f with hour = 14 } ok_line);
  check
    "a record known before its file's hour is refused at the boundary when the hour \
     closes"
    (match R.finish t with
     | Error (R.Boundary _) -> true
     | _ -> false);
  let t = R.create () in
  ignore (R.push t f ok_line);
  ignore (R.finish t);
  check
    "input after finish is refused"
    (is_err (R.error_name R.Finished) (R.push t f ok_line));
  (* A record in the last archival hour, received at the embargo. *)
  let last = { f with date = emb - 1; hour = 23 } in
  let e = (emb * day) - 500 in
  let late =
    snd
      (book_line
         { H.bcoin = "BTC"
         ; bevent_ms = e
         ; breceipt_ms = None
         ; bids = five 99. (-1.) 1e6
         ; asks = five 101. 1. 1e6
         ; bsource = H.Archive_book
         }
         (emb * day))
  in
  check
    "a line received at the embargo in the last archival file is counted embargoed, \
     never used"
    (match R.batch [ last, [ late ] ] with
     | Ok r ->
       (match r.validity with
        | Error is ->
          List.exists
            (function
              | R.Embargoed_lines n -> n = 1
              | _ -> false)
            is
        | Ok () -> false)
       && List.for_all (fun (d : R.day) -> d.dtally.H.books = 0) r.days
     | Error _ -> true)
;;

let () =
  test_coverage ();
  test_stream ();
  test_damage ();
  test_midnight_retransmission ();
  test_errors ();
  finish "adv_replay"
;;

(* Astra Run 4 lead #1 machinery. Interface and contract: hl_flow_shock.mli. Feasibility
   audit: audit/context/2026-12-15-hl-ibit-bip-feasibility.md. *)

let day_ms = 86_400_000
let hour_ms = 3_600_000

(* ---- Calendar (Hinnant's civil-day algorithms) ---- *)

let days_of_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let mp = (m + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146_097) + doe - 719_468
;;

let civil_of_days z =
  let z = z + 719_468 in
  let era = (if z >= 0 then z else z - 146_096) / 146_097 in
  let doe = z - (era * 146_097) in
  let yoe = (doe - (doe / 1460) + (doe / 36_524) - (doe / 146_096)) / 365 in
  let y = yoe + (era * 400) in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let d = doy - (((153 * mp) + 2) / 5) + 1 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  (if m <= 2 then y + 1 else y), m, d
;;

let weekday z = (((z + 4) mod 7) + 7) mod 7

let floor_div a b =
  let q = a / b in
  if a mod b <> 0 && a < 0 <> (b < 0) then q - 1 else q
;;

let digits s pos len =
  let rec go i acc =
    if i = pos + len
    then Some acc
    else (
      match s.[i] with
      | '0' .. '9' as c -> go (i + 1) ((acc * 10) + Char.code c - 48)
      | _ -> None)
  in
  if pos + len > String.length s then None else go pos 0
;;

(* Some day only if (y, m, d) is a real date. *)
let checked_day y m d =
  if m < 1 || m > 12 || d < 1 || d > 31
  then None
  else (
    let z = days_of_civil y m d in
    if civil_of_days z = (y, m, d) then Some z else None)
;;

let days_of_date s =
  let ( let* ) = Option.bind in
  match String.length s with
  | 8 ->
    let* y = digits s 0 4 in
    let* m = digits s 4 2 in
    let* d = digits s 6 2 in
    checked_day y m d
  | 10 when s.[4] = '-' && s.[7] = '-' ->
    let* y = digits s 0 4 in
    let* m = digits s 5 2 in
    let* d = digits s 8 2 in
    checked_day y m d
  | _ -> None
;;

let ms_of_iso s =
  let ( let* ) = Option.bind in
  let n = String.length s in
  if
    n < 19
    || s.[4] <> '-'
    || s.[7] <> '-'
    || (s.[10] <> 'T' && s.[10] <> ' ')
    || s.[13] <> ':'
    || s.[16] <> ':'
  then None
  else
    let* day = days_of_date (String.sub s 0 10) in
    let* hh = digits s 11 2 in
    let* mm = digits s 14 2 in
    let* ss = digits s 17 2 in
    if hh > 23 || mm > 59 || ss > 60
    then None
    else (
      let base = (day * day_ms) + (((hh * 3600) + (mm * 60) + ss) * 1000) in
      (* Fraction: first three digits are ms; any later nonzero digit rounds up. *)
      let rec frac i ms k up =
        if i < n && s.[i] >= '0' && s.[i] <= '9'
        then (
          let v = Char.code s.[i] - 48 in
          if k < 3
          then frac (i + 1) ((ms * 10) + v) (k + 1) up
          else frac (i + 1) ms k (up || v <> 0))
        else
          ( i
          , (ms
             *
             match k with
             | 0 -> 1000
             | 1 -> 100
             | 2 -> 10
             | _ -> 1)
          , up )
      in
      let i, ms, up =
        if n > 19 && s.[19] = '.'
        then (
          let i, ms, up = frac 20 0 0 false in
          if i = 20 then n + 1, 0, false else i, ms, up)
        else 19, 0, false
      in
      let rest = if i <= n then String.sub s i (n - i) else "!" in
      if rest = "" || rest = "Z" then Some (base + ms + if up then 1 else 0) else None)
;;

let embargo_day = days_of_civil 2026 11 1
let embargo_ms = embargo_day * day_ms

let embargo_check t =
  if t >= embargo_ms
  then Error (Printf.sprintf "timestamp %d ms is at or after 2026-11-01T00:00:00Z" t)
  else Ok ()
;;

let date_allowed s =
  match days_of_date s with
  | Some d -> d < embargo_day
  | None -> false
;;

let first_sunday_on_or_after z = z + ((7 - weekday z) mod 7)

let et_offset_ms t =
  let y, _, _ = civil_of_days (floor_div t day_ms) in
  let start = first_sunday_on_or_after (days_of_civil y 3 1) + 7 in
  let stop = first_sunday_on_or_after (days_of_civil y 11 1) in
  let start_ms = (start * day_ms) + (7 * hour_ms)
  and stop_ms = (stop * day_ms) + (6 * hour_ms) in
  if t >= start_ms && t < stop_ms then -4 * hour_ms else -5 * hour_ms
;;

let et_day t = floor_div (t + et_offset_ms t) day_ms

let et_minute t =
  let local = t + et_offset_ms t in
  (local - (floor_div local day_ms * day_ms)) / 60_000
;;

let nyse_2026_closed =
  List.map
    (fun (m, d) -> days_of_civil 2026 m d)
    [ 1, 1; 1, 19; 2, 16; 4, 3; 5, 25; 6, 19; 7, 3; 9, 7 ]
;;

(* ---- Records ---- *)

type side =
  | Buy
  | Sell

type source =
  | Mmrec
  | Archive_book
  | Archive_fills

type trade =
  { coin : string
  ; px : float
  ; sz : float
  ; aggressor : side
  ; event_ms : int
  ; receipt_ms : int option
  ; tid : int
  ; tsource : source
  }

type level =
  { lpx : float
  ; lsz : float
  }

type book =
  { bcoin : string
  ; bevent_ms : int
  ; breceipt_ms : int option
  ; bids : level array
  ; asks : level array
  ; bsource : source
  }

type record =
  | Trade of trade
  | Book of book

let keep_levels = 5

type reject =
  | Embargoed of int
  | Malformed of string
  | Ignored of string

(* ---- JSON helpers ---- *)

let ( let* ) = Result.bind
let malformed fmt = Printf.ksprintf (fun s -> Error (Malformed s)) fmt

let member k = function
  | `Assoc l -> List.assoc_opt k l
  | _ -> None
;;

let has k j = Option.is_some (member k j)

let int_of_json = function
  | `Int i -> Some i
  | `Intlit s -> int_of_string_opt s
  | _ -> None
;;

let num_of_json j =
  let f =
    match j with
    | `String s -> float_of_string_opt s
    | `Float f -> Some f
    | `Int i -> Some (float_of_int i)
    | _ -> None
  in
  match f with
  | Some x when Float.is_finite x -> Some x
  | _ -> None
;;

let req what f k j =
  match Option.bind (member k j) f with
  | Some v -> Ok v
  | None -> malformed "%s: missing or bad %S" what k
;;

let req_int what = req what int_of_json
let req_num what = req what num_of_json

let req_str what =
  req what (function
    | `String s -> Some s
    | _ -> None)
;;

let req_iso what k j =
  let* s = req_str what k j in
  match ms_of_iso s with
  | Some t -> Ok t
  | None -> malformed "%s: bad timestamp %S" what s
;;

let guard t = if t >= embargo_ms then Error (Embargoed t) else Ok ()

let rec guard_all = function
  | [] -> Ok ()
  | t :: rest ->
    let* () = guard t in
    guard_all rest
;;

let json_of line =
  match Yojson.Safe.from_string line with
  | j -> Ok j
  | exception Yojson.Json_error e -> malformed "json: %s" e
;;

let side_of = function
  | "B" -> Ok Buy
  | "A" -> Ok Sell
  | s -> malformed "side %S" s
;;

let parse_side what j =
  let* s = req_str what "side" j in
  side_of s
;;

let rec take n = function
  | x :: rest when n > 0 -> x :: take (n - 1) rest
  | _ -> []
;;

let parse_levels j =
  let level l =
    match num_of_json (Option.value ~default:`Null (member "px" l)) with
    | None -> malformed "level px"
    | Some px ->
      (match num_of_json (Option.value ~default:`Null (member "sz" l)) with
       | None -> malformed "level sz"
       | Some sz when px > 0. && sz >= 0. -> Ok { lpx = px; lsz = sz }
       | Some _ -> malformed "level out of range")
  in
  let side = function
    | `List ls ->
      List.fold_right
        (fun l acc ->
           let* acc = acc in
           let* l = level l in
           Ok (l :: acc))
        (take keep_levels ls)
        (Ok [])
      |> Result.map Array.of_list
    | _ -> malformed "levels side"
  in
  match member "levels" j with
  | Some (`List [ b; a ]) ->
    let* bids = side b in
    let* asks = side a in
    Ok (bids, asks)
  | _ -> malformed "levels"
;;

(* A book's data object; [extra] are the line's other stamps, checked first. *)
let book_of_data ~coin ~receipt ~source ~extra data =
  let* t = req_int "l2Book" "time" data in
  let* () = guard_all (t :: extra) in
  let* c = req_str "l2Book" "coin" data in
  if c <> coin
  then Ok []
  else
    let* bids, asks = parse_levels data in
    Ok
      [ Book
          { bcoin = c
          ; bevent_ms = t
          ; breceipt_ms = Some receipt
          ; bids
          ; asks
          ; bsource = source
          }
      ]
;;

let mmrec_of_json ~coin j =
  let* recv = req_int "mmrec" "recv" j in
  let* () = guard recv in
  match member "msg" j with
  | Some (`Assoc _ as msg) ->
    (match member "channel" msg with
     | Some (`String "trades") ->
       (match member "data" msg with
        | Some (`List items) ->
          let* times =
            List.fold_right
              (fun it acc ->
                 let* acc = acc in
                 let* t = req_int "trade" "time" it in
                 Ok (t :: acc))
              items
              (Ok [])
          in
          let* () = guard_all times in
          List.fold_right
            (fun it acc ->
               let* acc = acc in
               let* c = req_str "trade" "coin" it in
               if c <> coin
               then Ok acc
               else
                 let* aggressor = parse_side "trade" it in
                 let* px = req_num "trade" "px" it in
                 let* sz = req_num "trade" "sz" it in
                 let* t = req_int "trade" "time" it in
                 let* tid = req_int "trade" "tid" it in
                 if px <= 0. || sz <= 0.
                 then malformed "trade px/sz out of range"
                 else
                   Ok
                     (Trade
                        { coin = c
                        ; px
                        ; sz
                        ; aggressor
                        ; event_ms = t
                        ; receipt_ms = Some recv
                        ; tid
                        ; tsource = Mmrec
                        }
                      :: acc))
            items
            (Ok [])
        | _ -> malformed "trades: data")
     | Some (`String "l2Book") ->
       (match member "data" msg with
        | Some (`Assoc _ as data) ->
          book_of_data ~coin ~receipt:recv ~source:Mmrec ~extra:[] data
        | _ -> malformed "l2Book: data")
     | Some (`String c) -> Error (Ignored ("channel " ^ c))
     | _ -> Error (Ignored "no channel"))
  | _ -> malformed "mmrec: msg"
;;

let archive_book_of_json ~coin j =
  let* receipt = req_iso "archive book" "time" j in
  let* () = guard receipt in
  match member "raw" j with
  | Some raw ->
    (match member "channel" raw, member "data" raw with
     | Some (`String "l2Book"), Some (`Assoc _ as data) ->
       book_of_data ~coin ~receipt ~source:Archive_book ~extra:[] data
     | Some (`String c), _ when c <> "l2Book" -> Error (Ignored ("channel " ^ c))
     | _ -> malformed "archive book: raw")
  | None -> malformed "archive book: raw"
;;

let fills_of_json ~coin j =
  let* local = req_iso "fills" "local_time" j in
  let* block = req_iso "fills" "block_time" j in
  let* () = guard_all [ local; block ] in
  match member "events" j with
  | Some (`List evs) ->
    let fill = function
      | `List [ _user; (`Assoc _ as f) ] -> Ok f
      | _ -> malformed "fills: event shape"
    in
    let* fills =
      List.fold_right
        (fun e acc ->
           let* acc = acc in
           let* f = fill e in
           Ok (f :: acc))
        evs
        (Ok [])
    in
    let* times =
      List.fold_right
        (fun f acc ->
           let* acc = acc in
           let* t = req_int "fill" "time" f in
           Ok (t :: acc))
        fills
        (Ok [])
    in
    let* () = guard_all times in
    (* Every crossed copy is kept in source order: deduplication and conflict reporting
       happen once, on the (coin, event time, tid) identity, in {!admit_trades}. *)
    let* out =
      List.fold_left
        (fun acc f ->
           let* acc = acc in
           match member "coin" f, member "crossed" f with
           | Some (`String c), Some (`Bool true) when c = coin ->
             let* tid = req_int "fill" "tid" f in
             let* aggressor = parse_side "fill" f in
             let* px = req_num "fill" "px" f in
             let* sz = req_num "fill" "sz" f in
             let* t = req_int "fill" "time" f in
             if px <= 0. || sz <= 0.
             then malformed "fill px/sz out of range"
             else
               Ok
                 (Trade
                    { coin = c
                    ; px
                    ; sz
                    ; aggressor
                    ; event_ms = t
                    ; receipt_ms = Some local
                    ; tid
                    ; tsource = Archive_fills
                    }
                  :: acc)
           | Some (`String _), Some (`Bool _) -> Ok acc
           | _ -> malformed "fill: coin/crossed")
        (Ok [])
        fills
    in
    Ok (List.rev out)
  | _ -> malformed "fills: events"
;;

let parse_with f ~coin line =
  let* j = json_of line in
  f ~coin j
;;

let parse_mmrec = parse_with mmrec_of_json
let parse_archive_book = parse_with archive_book_of_json
let parse_fills_block = parse_with fills_of_json

let parse_line ~coin line =
  let* j = json_of line in
  if has "events" j && has "block_time" j
  then fills_of_json ~coin j
  else if has "raw" j
  then archive_book_of_json ~coin j
  else if has "recv" j && has "msg" j
  then mmrec_of_json ~coin j
  else malformed "unknown schema"
;;

let block_identity line =
  let text = function
    | Some (`String s) | Some (`Intlit s) -> Some s
    | Some (`Int n) -> Some (string_of_int n)
    | _ -> None
  in
  match json_of line with
  | Error _ -> None
  | Ok j ->
    (match text (member "block_number" j), text (member "block_time" j) with
     | Some n, Some t -> Some (n, t)
     | _ -> None)
;;

let event_of = function
  | Trade t -> t.event_ms
  | Book b -> b.bevent_ms
;;

let receipt_of = function
  | Trade t -> t.receipt_ms
  | Book b -> b.breceipt_ms
;;

let known_ms ~lag_ms r =
  Option.map (fun rc -> max (event_of r) rc + lag_ms) (receipt_of r)
;;

let order_by_known ~lag_ms rs =
  rs
  |> List.mapi (fun i r -> i, r)
  |> List.filter_map (fun (i, r) ->
    Option.map (fun k -> (k, event_of r, i), r) (known_ms ~lag_ms r))
  |> List.stable_sort (fun (a, _) (b, _) -> compare a b)
  |> List.map snd
;;

(* ---- Trade identity ---- *)

type trade_key =
  { kcoin : string
  ; kevent_ms : int
  ; ktid : int
  }

type conflict_kind =
  | Content
  | Event_time

type conflict =
  { key : trade_key
  ; kind : conflict_kind
  ; copies : trade list
  }

let trade_key tr = { kcoin = tr.coin; kevent_ms = tr.event_ms; ktid = tr.tid }

(* Receipt and source are neither identity nor content: one fill may reach us from two
   feeds. *)
let same_copy a b =
  a.event_ms = b.event_ms
  && Float.equal a.px b.px
  && Float.equal a.sz b.sz
  && a.aggressor = b.aggressor
;;

let known0 tr =
  match tr.receipt_ms with
  | Some r -> max tr.event_ms r
  | None -> max_int
;;

(* Indexed by (coin, tid), so a tid seen under a second event time is caught too. Per
   index, one copy of each distinct (event time, content), oldest first: the copy known
   earliest among its exact repeats. [reuse] holds composite identities documented as
   distinct fills that share a tid: two of them may coexist under different event times.
   Nothing else is waived. *)
type dedup =
  { copies_of : (string * int, trade list) Hashtbl.t
  ; reuse : (trade_key, unit) Hashtbl.t
  }

let new_dedup ?(reuse = []) () =
  let r = Hashtbl.create 16 in
  List.iter (fun k -> Hashtbl.replace r k ()) reuse;
  { copies_of = Hashtbl.create 4096; reuse = r }
;;

let dedup_size dd = Hashtbl.length dd.copies_of

let dedup_has dd tr =
  match Hashtbl.find_opt dd.copies_of (tr.coin, tr.tid) with
  | None -> false
  | Some l -> List.exists (fun c -> c.event_ms = tr.event_ms) l
;;

(* Two distinct copies of one (coin, tid) may coexist only as documented reuse: different
   event times, both composite identities documented. Same event time with different
   content is always a conflict. *)
let clash dd a b =
  if a.event_ms = b.event_ms
  then Some Content
  else if Hashtbl.mem dd.reuse (trade_key a) && Hashtbl.mem dd.reuse (trade_key b)
  then None
  else Some Event_time
;;

type admitted =
  { fresh : trade list
  ; conflicted : trade list
  ; earlier : trade list
  ; repeats : int
  ; conflicts : conflict list
  }

(* (coin, tid) in order of first appearance, each with its copies in batch order. *)
let by_key ts =
  let order = ref [] in
  let tbl = Hashtbl.create 16 in
  List.iter
    (fun tr ->
       let k = tr.coin, tr.tid in
       match Hashtbl.find_opt tbl k with
       | Some l -> Hashtbl.replace tbl k (tr :: l)
       | None ->
         order := k :: !order;
         Hashtbl.replace tbl k [ tr ])
    ts;
  List.rev_map (fun k -> k, List.rev (Hashtbl.find tbl k)) !order
;;

(* [l] without its first element physically equal to [x], if any. *)
let rec remove_first x = function
  | [] -> None
  | y :: rest when y == x -> Some rest
  | y :: rest -> Option.map (fun r -> y :: r) (remove_first x rest)
;;

(* Elements of [xs] that are in [keep], in [xs] order, each kept element taken once even
   if the same value appears twice in [xs]. *)
let take_in_order keep xs ~elt =
  let _, out =
    List.fold_left
      (fun (keep, out) x ->
         match elt x with
         | None -> keep, x :: out
         | Some e ->
           (match remove_first e keep with
            | Some keep -> keep, x :: out
            | None -> keep, out))
      (keep, [])
      xs
  in
  List.rev out
;;

let admit_trades (dd : dedup) ts =
  let fresh = ref []
  and conflicted = ref []
  and earlier = ref []
  and repeats = ref 0
  and conflicts = ref [] in
  List.iter
    (fun (k, copies) ->
       let prior = Option.value (Hashtbl.find_opt dd.copies_of k) ~default:[] in
       let n_prior = List.length prior in
       (* An exact repeat known earlier than the stored copy replaces it; when the stored
          copy came from an earlier batch, the repeat is reported in [earlier]. *)
       let known =
         List.fold_left
           (fun known tr ->
              match List.find_index (same_copy tr) known with
              | Some i ->
                let old = List.nth known i in
                if known0 tr < known0 old
                then (
                  if i < n_prior then earlier := tr :: !earlier else incr repeats;
                  List.mapi (fun j x -> if j = i then tr else x) known)
                else (
                  incr repeats;
                  known)
              | None -> known @ [ tr ])
           prior
           copies
       in
       Hashtbl.replace dd.copies_of k known;
       let added = List.filteri (fun i _ -> i >= n_prior) known in
       (* Every clash that involves a newly added copy, by kind. *)
       let clashes_of x =
         List.filter_map
           (fun y -> if y == x then None else Option.map (fun c -> c, y) (clash dd x y))
           known
       in
       let report kind =
         let involved =
           List.filter
             (fun x ->
                List.exists
                  (fun a ->
                     List.exists
                       (fun (c, y) -> c = kind && (x == a || x == y))
                       (clashes_of a))
                  added)
             known
         in
         match involved with
         | first :: _ ->
           conflicts := { key = trade_key first; kind; copies = involved } :: !conflicts
         | [] -> ()
       in
       List.iter
         (fun x ->
            if clashes_of x = []
            then fresh := x :: !fresh
            else conflicted := x :: !conflicted)
         added;
       report Content;
       report Event_time)
    (by_key ts);
  { fresh = take_in_order !fresh ts ~elt:Option.some
  ; conflicted = take_in_order !conflicted ts ~elt:Option.some
  ; earlier = take_in_order !earlier ts ~elt:Option.some
  ; repeats = !repeats
  ; conflicts = List.rev !conflicts
  }
;;

(* ---- Ingest ---- *)

type tally =
  { mutable lines : int
  ; mutable records : int
  ; mutable embargoed : int
  ; mutable malformed : int
  ; mutable ignored : int
  ; mutable dup_tid : int
  ; mutable conflicts : conflict list
  }

let new_tally () =
  { lines = 0
  ; records = 0
  ; embargoed = 0
  ; malformed = 0
  ; ignored = 0
  ; dup_tid = 0
  ; conflicts = []
  }
;;

(* Exact repeats are dropped, unless known earlier than the copy already passed: that one
   is passed on too, so the detector (which sees known order) keeps the earliest and the
   read order of sources cannot delay a fill. Conflicting copies are recorded first and
   then passed on, so the detector sees the conflict and can block on it; the replay is
   invalid ({!replay_check}). *)
let ingest_parsed t ~dedup parsed =
  t.lines <- t.lines + 1;
  match parsed with
  | Error (Embargoed _) ->
    t.embargoed <- t.embargoed + 1;
    []
  | Error (Malformed _) ->
    t.malformed <- t.malformed + 1;
    []
  | Error (Ignored _) ->
    t.ignored <- t.ignored + 1;
    []
  | Ok rs ->
    let a =
      admit_trades
        dedup
        (List.filter_map
           (function
             | Trade tr -> Some tr
             | Book _ -> None)
           rs)
    in
    t.conflicts <- List.rev_append a.conflicts t.conflicts;
    t.dup_tid <- t.dup_tid + a.repeats;
    let keep =
      take_in_order
        (a.fresh @ a.conflicted @ a.earlier)
        rs
        ~elt:(function
          | Trade tr -> Some tr
          | Book _ -> None)
    in
    t.records <- t.records + List.length keep;
    keep
;;

let ingest ~coin t ~dedup line = ingest_parsed t ~dedup (parse_line ~coin line)

(* ---- Detector ---- *)

type config =
  { window_ms : int
  ; ratio_min : float
  ; min_usd : float
  ; imbalance_min : float
  ; refill_ms : int
  ; refill_frac : float
  ; stale_ms : int
  ; cooldown_ms : int
  ; lag_ms : int
  }

let default_config =
  { window_ms = 60_000
  ; ratio_min = 1.0
  ; min_usd = 250_000.
  ; imbalance_min = 0.2
  ; refill_ms = 5_000
  ; refill_frac = 0.8
  ; stale_ms = 2_000
  ; cooldown_ms = 900_000
  ; lag_ms = 0
  }
;;

let validate c =
  if c.window_ms <= 0
  then Error "window_ms must be positive"
  else if c.refill_ms <= 0
  then Error "refill_ms must be positive"
  else if c.stale_ms < 0 || c.lag_ms < 0 || c.cooldown_ms < 0
  then Error "stale_ms, lag_ms and cooldown_ms must be nonnegative"
  else if not (Float.is_finite c.ratio_min && c.ratio_min > 0.)
  then Error "ratio_min must be positive"
  else if not (Float.is_finite c.min_usd && c.min_usd >= 0.)
  then Error "min_usd must be nonnegative"
  else if not (c.imbalance_min >= -1. && c.imbalance_min <= 1.)
  then Error "imbalance_min must be in [-1, 1]"
  else if not (c.refill_frac > 0. && c.refill_frac <= 1.)
  then Error "refill_frac must be in (0, 1]"
  else Ok ()
;;

type shock =
  { decision_ms : int
  ; trigger_ms : int
  ; sign : int
  ; signed_usd : float
  ; ratio : float
  ; opp_prior_usd : float
  ; opp_now_usd : float
  ; imbalance_now : float
  ; mid : float
  ; spread_bps : float
  }

type dtally =
  { mutable trades : int
  ; mutable books : int
  ; mutable never_known : int
  ; mutable out_of_order : int
  ; mutable bad_book : int
  ; mutable bad_trade : int
  ; mutable stale_prior : int
  ; mutable candidates : int
  ; mutable refilled : int
  ; mutable not_aligned : int
  ; mutable no_check_book : int
  ; mutable pending_at_end : int
  ; mutable cross_day_prior : int
  ; mutable cross_day_check : int
  ; mutable day_resets : int
  ; mutable shocks : int
  ; mutable groups : int
  ; mutable dup_tid : int
  ; mutable dup_conflict : int
  ; mutable ambiguous : int
  ; mutable conflicts : conflict list
  }

type summary =
  { s_known : int
  ; s_event : int
  ; bid_usd : float
  ; ask_usd : float
  ; s_mid : float
  ; s_spread_bps : float
  ; s_bids : level array (* the best five, for the exact refill test *)
  ; s_asks : level array
  }

(* Depth is the best [keep_levels] (five) levels, as the parser keeps them. *)
let top side = Array.sub side 0 (min keep_levels (Array.length side))
let usd side = Array.fold_left (fun a l -> a +. (l.lpx *. l.lsz)) 0. (top side)

(* Spec §2.2-2.3: five levels per side, each finite and positive, prices strictly better
   toward the touch (bids descending, asks ascending). Levels past the fifth are not
   used. A book failing this is not eligible. *)
let valid_side ~better side =
  let side = top side in
  let ok l = Float.is_finite l.lpx && Float.is_finite l.lsz && l.lpx > 0. && l.lsz > 0. in
  Array.length side = keep_levels
  && Array.for_all ok side
  &&
  let rec ordered i =
    i + 1 >= Array.length side || (better side.(i).lpx side.(i + 1).lpx && ordered (i + 1))
  in
  ordered 0
;;

let summarize b ~known =
  if not (valid_side ~better:( > ) b.bids && valid_side ~better:( < ) b.asks)
  then None
  else (
    let bb = b.bids.(0).lpx
    and ba = b.asks.(0).lpx in
    let bu = usd b.bids
    and au = usd b.asks in
    if bb >= ba || bu <= 0. || au <= 0. || not (Float.is_finite (bu +. au))
    then None
    else (
      let mid = (bb +. ba) /. 2. in
      Some
        { s_known = known
        ; s_event = b.bevent_ms
        ; bid_usd = bu
        ; ask_usd = au
        ; s_mid = mid
        ; s_spread_bps = (ba -. bb) /. mid *. 1e4
        ; s_bids = top b.bids
        ; s_asks = top b.asks
        }))
;;

(* Exported for replays that must judge books exactly as the detector does. *)
let book_depth b = Option.map (fun s -> s.bid_usd, s.ask_usd) (summarize b ~known:0)
let book_valid b = Option.is_some (book_depth b)

(* Growable FIFO with random access from the front. *)
module Fifo = struct
  type 'a t =
    { mutable a : 'a option array
    ; mutable head : int
    ; mutable len : int
    }

  let create () = { a = Array.make 64 None; head = 0; len = 0 }
  let length q = q.len

  let get q i =
    match q.a.((q.head + i) mod Array.length q.a) with
    | Some x -> x
    | None -> invalid_arg "Fifo.get"
  ;;

  let push q x =
    if q.len = Array.length q.a
    then (
      let b = Array.make (2 * q.len) None in
      for i = 0 to q.len - 1 do
        b.(i) <- q.a.((q.head + i) mod q.len)
      done;
      q.a <- b;
      q.head <- 0);
    q.a.((q.head + q.len) mod Array.length q.a) <- Some x;
    q.len <- q.len + 1
  ;;

  let drop q =
    q.a.(q.head) <- None;
    q.head <- (q.head + 1) mod Array.length q.a;
    q.len <- q.len - 1
  ;;
end

type pending =
  { p_trigger : int
  ; p_sign : int
  ; p_usd : float
  ; p_ratio : float
  ; p_opp_prior : float
  ; p_opp_levels : level array (* prior's opposite side, for the exact refill test *)
  ; p_prior_known : int
  ; p_prior_event : int
  }

type check_result =
  | Confirmed
  | Refilled
  | Not_aligned
  | Stale_check
  | Cross_day_check
  | No_book_by_deadline
  | Cancelled_by_conflict
  | Open_at_end

type trace =
  { trigger_ms : int
  ; trigger_sign : int
  ; prior_known_ms : int
  ; prior_event_ms : int
  ; check_known_ms : int option
  ; check_event_ms : int option
  ; result : check_result
  }

(* Exact sliding-window sum. The partials (Shewchuk's, non-overlapping, increasing
   magnitude) always hold the exact sum of the entries still in the window: an entry is
   added on push and its negation on eviction, both exactly, so an evicted trade leaves no
   residue. Each change costs O(partials), not O(window). [total] rounds once, correctly
   (math.fsum's final step with its half-way correction), so the result depends only on
   the window's contents. *)
module Exact_sum = struct
  type t = float list

  let empty = []

  let add ps x0 =
    let x, keep =
      List.fold_left
        (fun (x, keep) y ->
           let a, b = if Float.abs x < Float.abs y then y, x else x, y in
           let hi = a +. b in
           let lo = b -. (hi -. a) in
           hi, if lo <> 0. then lo :: keep else keep)
        (x0, [])
        ps
    in
    List.rev (if x <> 0. then x :: keep else keep)
  ;;

  let of_list xs = List.fold_left add empty xs

  (* An intermediate sum overflows only with entries near [max_float]; it leaves a
     non-finite partial, and the caller rebuilds from the window's entries. *)
  let finite ps = List.for_all Float.is_finite ps

  let total ps =
    match List.rev ps with
    | [] -> 0.
    | hi :: rest ->
      let rec go hi = function
        | [] -> hi, 0., []
        | y :: more ->
          let x = hi in
          let hi = x +. y in
          let lo = y -. (hi -. x) in
          if lo <> 0. then hi, lo, more else go hi more
      in
      let hi, lo, more = go hi rest in
      (match more with
       | p :: _ when (lo < 0. && p < 0.) || (lo > 0. && p > 0.) ->
         let y = lo *. 2. in
         let x = hi +. y in
         if y = x -. hi then x else hi
       | _ -> hi)
  ;;
end

(* Records arrive one at a time but are evaluated per known-time group: every record with
   the same known time [k] (typically one fills block) is buffered until a record known
   later, or [flush], shows the group is complete. [sealed] is the latest completed group's
   known time; nothing known at or before it may be added. *)
type detector =
  { cfg : config
  ; t : dtally
  ; flow : (int * float) Fifo.t
  ; mutable flow_sum : float
  ; mutable flow_ps : Exact_sum.t (* exact partials of [flow]'s values *)
  ; hist : summary Fifo.t
  ; mutable group_k : int option
  ; mutable group : record list (* newest first *)
  ; mutable sealed : int
  ; mutable first_known : int option
  ; mutable pending : pending option
  ; mutable cooldown_until : int
  ; dedup : dedup
  ; mutable ambiguous_until : int
    (* no trigger before this: a conflicting duplicate is in the flow window *)
  ; mutable traces : trace list (* newest first; observation only *)
  ; mutable day : int option (* UTC day of the latest group's known time *)
  }

let detector ?(reuse = []) cfg =
  { cfg
  ; t =
      { trades = 0
      ; books = 0
      ; never_known = 0
      ; out_of_order = 0
      ; bad_book = 0
      ; bad_trade = 0
      ; stale_prior = 0
      ; candidates = 0
      ; refilled = 0
      ; not_aligned = 0
      ; no_check_book = 0
      ; pending_at_end = 0
      ; cross_day_prior = 0
      ; cross_day_check = 0
      ; day_resets = 0
      ; shocks = 0
      ; groups = 0
      ; dup_tid = 0
      ; dup_conflict = 0
      ; ambiguous = 0
      ; conflicts = []
      }
  ; flow = Fifo.create ()
  ; flow_sum = 0.
  ; flow_ps = Exact_sum.empty
  ; hist = Fifo.create ()
  ; group_k = None
  ; group = []
  ; sealed = min_int
  ; first_known = None
  ; pending = None
  ; cooldown_until = min_int
  ; dedup = new_dedup ~reuse ()
  ; ambiguous_until = min_int
  ; traces = []
  ; day = None
  }
;;

let dtally d = d.t
let traces d = List.rev d.traces

(* Record how a pending check ended. Called exactly where its counter is bumped. *)
let note d p ?check result =
  d.traces
  <- { trigger_ms = p.p_trigger
     ; trigger_sign = p.p_sign
     ; prior_known_ms = p.p_prior_known
     ; prior_event_ms = p.p_prior_event
     ; check_known_ms = Option.map (fun s -> s.s_known) check
     ; check_event_ms = Option.map (fun s -> s.s_event) check
     ; result
     }
     :: d.traces
;;

(* Keep only the latest summary known by [p] and those after it: [p] never decreases. *)
let evict_hist d p =
  while Fifo.length d.hist >= 2 && (Fifo.get d.hist 1).s_known <= p do
    Fifo.drop d.hist
  done
;;

(* A book belongs to trigger [u]'s UTC day only if both its event and known times do. The
   detector itself never resets at midnight (see the mli); this guard only removes
   confirmations, so behaviour within one day is unchanged. *)
let same_utc_day s u =
  let day t = floor_div t day_ms in
  day s.s_event = day u && day s.s_known = day u
;;

let prior d p =
  if Fifo.length d.hist = 0
  then None
  else (
    let s = Fifo.get d.hist 0 in
    if s.s_known <= p && p - s.s_event <= d.cfg.stale_ms then Some s else None)
;;

(* Sum of floats with no intermediate rounding (Shewchuk's partials, as in Python's
   math.fsum), rounded once and correctly at the end: offsetting values cancel exactly
   whatever their size or order. Same rule as the window total. *)
let fsum xs = Exact_sum.total (Exact_sum.of_list xs)

(* [flow_sum] is always the correctly rounded exact sum of the entries still in the
   window, updated whenever the window changes. A plain running sum would keep an evicted
   entry's rounding residue, so a trade that has left the window could still move the
   [min_usd] gate; the exact partials keep none. *)
let refold_flow d =
  if not (Exact_sum.finite d.flow_ps)
  then
    d.flow_ps
    <- Exact_sum.of_list
         (List.init (Fifo.length d.flow) (fun i -> snd (Fifo.get d.flow i)));
  d.flow_sum <- Exact_sum.total d.flow_ps
;;

let evict_flow d k =
  let dropped = ref false in
  while Fifo.length d.flow > 0 && fst (Fifo.get d.flow 0) <= k - d.cfg.window_ms do
    d.flow_ps <- Exact_sum.add d.flow_ps (-.snd (Fifo.get d.flow 0));
    Fifo.drop d.flow;
    dropped := true
  done;
  if !dropped then refold_flow d
;;

(* Spec §2.1 values are [px * sz] of real prints: a price or size that is not finite and
   positive, or a value that overflows, is not one and is refused before deduplication.
   No size cap: an absurd but finite print is summed exactly ({!fsum}). *)
let trade_ok tr =
  Float.is_finite tr.px
  && Float.is_finite tr.sz
  && tr.px > 0.
  && tr.sz > 0.
  && Float.is_finite (tr.px *. tr.sz)
;;

let maybe_trigger d k =
  let c = d.cfg in
  let warm =
    match d.first_known with
    | Some f -> k - f >= c.window_ms
    | None -> false
  in
  if
    d.pending = None
    && k >= d.cooldown_until
    && warm
    && Float.is_finite d.flow_sum
    && Float.abs d.flow_sum >= c.min_usd
    && d.flow_sum <> 0.
  then (
    let sign = if d.flow_sum > 0. then 1 else -1 in
    match prior d (k - c.window_ms) with
    | _ when k < d.ambiguous_until -> d.t.ambiguous <- d.t.ambiguous + 1
    | None -> d.t.stale_prior <- d.t.stale_prior + 1
    | Some pr when not (same_utc_day pr k) ->
      d.t.cross_day_prior <- d.t.cross_day_prior + 1
    | Some pr ->
      let opp = if sign > 0 then pr.ask_usd else pr.bid_usd in
      let ratio = Float.abs d.flow_sum /. opp in
      if ratio >= c.ratio_min
      then (
        d.t.candidates <- d.t.candidates + 1;
        d.pending
        <- Some
             { p_trigger = k
             ; p_sign = sign
             ; p_usd = d.flow_sum
             ; p_ratio = ratio
             ; p_opp_prior = opp
             ; p_opp_levels = (if sign > 0 then pr.s_asks else pr.s_bids)
             ; p_prior_known = pr.s_known
             ; p_prior_event = pr.s_event
             }))
;;

(* Spec §2.3 and Kevin's ruling: a check confirms only if D_opp(b1) < 0.80 D_opp(b0),
   strictly; exactly 0.80 is replenished. Depths are sums of decimal exchange quantities,
   so the test is decided on those decimals exactly, with no tolerance: each price and size
   is read back as the shortest decimal that parses to the same float (the exchange's own
   string whenever it has at most 15 significant digits), and the products, sums and the
   comparison are exact rationals. [refill_frac] is read the same way (0.8 is 4/5). *)
let decimal x =
  let rec go p =
    let s = Printf.sprintf "%.*e" (p - 1) x in
    if p >= 17 || Float.equal (float_of_string s) x then s else go (p + 1)
  in
  let s = go 1 in
  let i = String.index s 'e' in
  let mant = String.sub s 0 i in
  let ex = String.sub s (i + 1) (String.length s - i - 1) in
  let ex =
    int_of_string (if ex.[0] = '+' then String.sub ex 1 (String.length ex - 1) else ex)
  in
  let frac =
    match String.index_opt mant '.' with
    | Some j -> String.length mant - j - 1
    | None -> 0
  in
  let z = Z.of_string (String.concat "" (String.split_on_char '.' mant)) in
  let e = ex - frac in
  if e >= 0
  then Q.of_bigint (Z.mul z (Z.pow (Z.of_int 10) e))
  else Q.make z (Z.pow (Z.of_int 10) (-e))
;;

let exact_depth side =
  Array.fold_left
    (fun a l -> Q.add a (Q.mul (decimal l.lpx) (decimal l.lsz)))
    Q.zero
    (top side)
;;

let depleted c ~opp ~prior =
  Q.lt (exact_depth opp) (Q.mul (decimal c.refill_frac) (exact_depth prior))
;;

let resolve d k s =
  let c = d.cfg in
  match d.pending with
  | Some p when k >= p.p_trigger + c.refill_ms ->
    d.pending <- None;
    if not (same_utc_day s p.p_trigger)
    then (
      d.t.cross_day_check <- d.t.cross_day_check + 1;
      note d p ~check:s Cross_day_check;
      None)
    else if k - s.s_event > c.stale_ms
    then (
      d.t.no_check_book <- d.t.no_check_book + 1;
      note d p ~check:s Stale_check;
      None)
    else (
      let opp, same =
        if p.p_sign > 0 then s.ask_usd, s.bid_usd else s.bid_usd, s.ask_usd
      in
      let imb = (same -. opp) /. (same +. opp) in
      let opp_levels = if p.p_sign > 0 then s.s_asks else s.s_bids in
      if not (depleted c ~opp:opp_levels ~prior:p.p_opp_levels)
      then (
        d.t.refilled <- d.t.refilled + 1;
        note d p ~check:s Refilled;
        None)
      else if imb < c.imbalance_min
      then (
        d.t.not_aligned <- d.t.not_aligned + 1;
        note d p ~check:s Not_aligned;
        None)
      else (
        d.t.shocks <- d.t.shocks + 1;
        note d p ~check:s Confirmed;
        d.cooldown_until <- k + c.cooldown_ms;
        Some
          { decision_ms = k
          ; trigger_ms = p.p_trigger
          ; sign = p.p_sign
          ; signed_usd = p.p_usd
          ; ratio = p.p_ratio
          ; opp_prior_usd = p.p_opp_prior
          ; opp_now_usd = opp
          ; imbalance_now = imb
          ; mid = s.s_mid
          ; spread_bps = s.s_spread_bps
          }))
  | _ -> None
;;

let signed_usd tr =
  let sgn =
    match tr.aggressor with
    | Buy -> 1.
    | Sell -> -1.
  in
  sgn *. tr.px *. tr.sz
;;

(* Books keep their chronological source order: by event time, ties in arrival order
   (never by content). Trades are put in a canonical order (identity, then content) so
   input order cannot change which copy is kept or the float sum order. *)
let order_books bs = List.stable_sort (fun a b -> compare a.bevent_ms b.bevent_ms) bs

let order_trades ts =
  List.stable_sort (fun a b -> compare (trade_key a, a) (trade_key b, b)) ts
;;

(* {!admit_trades} on one group. Exact repeats, here or earlier, are dropped. A conflict
   is recorded, then every copy not already admitted is dropped and the whole flow window
   becomes ambiguous: no copy can be chosen without guessing, and dropping one side could
   manufacture a one-sided flow. An admitted copy stays (the past is not rewritten).
   Returns the admitted trades and whether a conflict was seen. *)
let admit d ts =
  let a = admit_trades d.dedup ts in
  d.t.conflicts <- List.rev_append a.conflicts d.t.conflicts;
  (* Groups arrive in known order, so an [earlier] copy is just another repeat here. *)
  d.t.dup_tid <- d.t.dup_tid + a.repeats + List.length a.earlier;
  d.t.dup_conflict <- d.t.dup_conflict + List.length a.conflicted;
  a.fresh, a.conflicts <> []
;;

(* One complete known-time group. Books first: a confirmation answers a trigger from an
   earlier group (it needs [k >= trigger + refill_ms]), never one raised at [k]. Then the
   group's trades enter the flow as one entry and the trigger is evaluated once, on the
   net flow of everything known by [k]. *)
(* Spec §3.1, reset at UTC midnight, on known time (what the detector can know): when a
   group is known on a later UTC day, a pending check is dropped as at {!finish}, and the
   flow window, book history, warm-up, cooldown and conflict block start over, exactly as
   a fresh detector per UTC day would. Deduplication alone carries over: identities with
   an event time on the previous UTC date or later are kept, so a late copy of a
   pre-midnight print is still caught, and older ones are dropped to bound memory. *)
let new_day d today =
  (match d.pending with
   | Some p ->
     d.pending <- None;
     d.t.pending_at_end <- d.t.pending_at_end + 1;
     note d p Open_at_end
   | None -> ());
  while Fifo.length d.flow > 0 do
    Fifo.drop d.flow
  done;
  d.flow_ps <- Exact_sum.empty;
  d.flow_sum <- 0.;
  while Fifo.length d.hist > 0 do
    Fifo.drop d.hist
  done;
  d.first_known <- None;
  d.cooldown_until <- min_int;
  d.ambiguous_until <- min_int;
  d.t.day_resets <- d.t.day_resets + 1;
  let keep_from = (today - 1) * day_ms in
  Hashtbl.filter_map_inplace
    (fun _ ts ->
       match List.filter (fun t -> t.event_ms >= keep_from) ts with
       | [] -> None
       | l -> Some l)
    d.dedup.copies_of
;;

let process_group d k rs =
  let today = floor_div k day_ms in
  (match d.day with
   | Some dy when today > dy -> new_day d today
   | _ -> ());
  d.day <- Some today;
  d.t.groups <- d.t.groups + 1;
  if d.first_known = None then d.first_known <- Some k;
  (match d.pending with
   | Some p when k > p.p_trigger + d.cfg.refill_ms + d.cfg.stale_ms ->
     d.pending <- None;
     d.t.no_check_book <- d.t.no_check_book + 1;
     note d p No_book_by_deadline
   | _ -> ());
  evict_hist d (k - d.cfg.window_ms);
  evict_flow d k;
  let books, trades =
    List.partition_map
      (function
        | Book b -> Left b
        | Trade t -> Right t)
      rs
  in
  let shock =
    List.fold_left
      (fun acc b ->
         d.t.books <- d.t.books + 1;
         match summarize b ~known:k with
         | None ->
           d.t.bad_book <- d.t.bad_book + 1;
           acc
         | Some s ->
           Fifo.push d.hist s;
           let r = resolve d k s in
           if acc = None then r else acc)
      None
      (order_books books)
  in
  d.t.trades <- d.t.trades + List.length trades;
  let trades, bad = List.partition trade_ok trades in
  d.t.bad_trade <- d.t.bad_trade + List.length bad;
  let kept, conflict = admit d (order_trades trades) in
  if conflict
  then (
    d.ambiguous_until <- max d.ambiguous_until (k + d.cfg.window_ms);
    match d.pending with
    | Some p ->
      d.pending <- None;
      d.t.ambiguous <- d.t.ambiguous + 1;
      note d p Cancelled_by_conflict
    | None -> ());
  (match kept with
   | [] -> ()
   | ts ->
     (* one entry per trade, so the window total is exact across groups too *)
     List.iter
       (fun tr ->
          let v = signed_usd tr in
          Fifo.push d.flow (k, v);
          d.flow_ps <- Exact_sum.add d.flow_ps v)
       ts;
     refold_flow d;
     maybe_trigger d k);
  shock
;;

let close_group d =
  match d.group_k with
  | None -> None
  | Some k ->
    let rs = List.rev d.group in
    d.group_k <- None;
    d.group <- [];
    d.sealed <- k;
    process_group d k rs
;;

let step d r =
  match known_ms ~lag_ms:d.cfg.lag_ms r with
  | None ->
    d.t.never_known <- d.t.never_known + 1;
    None
  | Some k ->
    (match d.group_k with
     | _ when k <= d.sealed ->
       d.t.out_of_order <- d.t.out_of_order + 1;
       None
     | Some g when k < g ->
       d.t.out_of_order <- d.t.out_of_order + 1;
       None
     | Some g when k = g ->
       d.group <- r :: d.group;
       None
     | Some _ ->
       let shock = close_group d in
       d.group_k <- Some k;
       d.group <- [ r ];
       shock
     | None ->
       d.group_k <- Some k;
       d.group <- [ r ];
       None)
;;

let flush d = close_group d

(* End of replay: the open group first (it can still confirm or raise a check). A check
   left pending then can never confirm, so it is counted apart from [no_check_book] and
   dropped. [flush] alone is a chunk boundary and keeps it. *)
let finish d =
  let shock = close_group d in
  (match d.pending with
   | Some p ->
     d.pending <- None;
     d.t.pending_at_end <- d.t.pending_at_end + 1;
     note d p Open_at_end
   | None -> ());
  shock
;;

let identities d = dedup_size d.dedup

let replay_check (it : tally) (dt : dtally) =
  match List.rev_append it.conflicts (List.rev dt.conflicts) with
  | [] -> Ok ()
  | cs -> Error cs
;;

let run ?reuse cfg rs =
  let d = detector ?reuse cfg in
  let n_never = List.length (List.filter (fun r -> known_ms ~lag_ms:0 r = None) rs) in
  d.t.never_known <- n_never;
  let shocks = List.filter_map (step d) (order_by_known ~lag_ms:cfg.lag_ms rs) in
  let last = Option.to_list (finish d) in
  shocks @ last, d
;;

let detect ?reuse cfg rs =
  let shocks, d = run ?reuse cfg rs in
  shocks, d.t
;;

let detect_traced ?reuse cfg rs =
  let shocks, d = run ?reuse cfg rs in
  shocks, d.t, traces d
;;

(* ---- Sessions and cadence ---- *)

type session =
  | Rth_equity of int list
  | Weekly_24_5
  | Always

let is_weekday z =
  let w = weekday z in
  w >= 1 && w <= 5
;;

(* ET trade date of the 24/5 session: ET shifted 6 h later, so 18:00 ET opens a day. *)
let shifted t = t + et_offset_ms t + (6 * hour_ms)

let is_session_day s z =
  match s with
  | Rth_equity closed -> is_weekday z && not (List.mem z closed)
  | Weekly_24_5 -> is_weekday z
  | Always -> true
;;

let session_id s t =
  match s with
  | Rth_equity _ ->
    let z = et_day t
    and m = et_minute t in
    if is_session_day s z && m >= 570 && m < 960 then Some z else None
  | Weekly_24_5 ->
    let u = shifted t in
    let z = floor_div u day_ms in
    if is_weekday z && u - (z * day_ms) < 23 * hour_ms then Some z else None
  | Always -> Some (floor_div t day_ms)
;;

(* UTC ms at which session [z] ends; exits exactly at the close are allowed. *)
let session_end s z =
  let local_close minute =
    let approx = (z * day_ms) + (minute * 60_000) in
    approx - et_offset_ms (approx + (5 * hour_ms))
  in
  match s with
  | Rth_equity _ -> local_close 960
  | Weekly_24_5 -> local_close (17 * 60)
  | Always -> (z + 1) * day_ms
;;

type cadence =
  { sessions_observed : int
  ; n_shocks : int
  ; outside : int
  ; per_session : (int * int) list
  ; mean : float
  ; variance : float
  ; max : int
  ; sessions_with_shock : int
  ; n_eff_independent : float
  ; n_eff_astra : float
  ; n_eff_session : float
  }

let cadence s ~observed shocks =
  let ids = List.sort_uniq compare (List.filter (is_session_day s) observed) in
  let counts = Hashtbl.create 256 in
  List.iter (fun z -> Hashtbl.replace counts z 0) ids;
  let outside = ref 0 in
  List.iter
    (fun sh ->
       match session_id s sh.decision_ms with
       | Some z when Hashtbl.mem counts z ->
         Hashtbl.replace counts z (Hashtbl.find counts z + 1)
       | _ -> incr outside)
    shocks;
  let per = List.map (fun z -> z, Hashtbl.find counts z) ids in
  let g = List.length per in
  let n = List.fold_left (fun a (_, k) -> a + k) 0 per in
  let mean = if g = 0 then nan else float_of_int n /. float_of_int g in
  let variance =
    if g < 2
    then nan
    else
      List.fold_left
        (fun a (_, k) ->
           let e = float_of_int k -. mean in
           a +. (e *. e))
        0.
        per
      /. float_of_int (g - 1)
  in
  let with_shock = List.length (List.filter (fun (_, k) -> k > 0) per) in
  { sessions_observed = g
  ; n_shocks = n
  ; outside = !outside
  ; per_session = per
  ; mean
  ; variance
  ; max = List.fold_left (fun a (_, k) -> max a k) 0 per
  ; sessions_with_shock = with_shock
  ; n_eff_independent = float_of_int n
  ; n_eff_astra = float_of_int n /. 1.5
  ; n_eff_session = float_of_int with_shock
  }
;;

(* ---- Evaluator ---- *)

type quote =
  { q_event_ms : int
  ; q_receipt_ms : int option
  ; bid : float
  ; ask : float
  }

let quote_of_bar ~close_ms ~delay_ms ~half_spread_bps ~close =
  let h = close *. half_spread_bps /. 1e4 in
  { q_event_ms = close_ms
  ; q_receipt_ms = Some (close_ms + delay_ms)
  ; bid = close -. h
  ; ask = close +. h
  }
;;

type direction =
  | Long_only
  | Long_short

type costs =
  { fee_bps_per_side : float
  ; fixed_usd_per_side : float
  ; notional_usd : float
  ; slippage_bps_per_side : float
  }

type eval_config =
  { session : session
  ; direction : direction
  ; latency_ms : int
  ; horizon_ms : int
  ; quote_stale_ms : int
  ; settle_ms : int
  ; costs : costs
  ; min_coverage : float
  ; min_n_eff : float
  ; z_survive : float
  }

let ibit_eval_config =
  { session = Rth_equity nyse_2026_closed
  ; direction = Long_only
  ; latency_ms = 500
  ; horizon_ms = 720_000
  ; quote_stale_ms = 2_000
  ; settle_ms = 1_000
  ; costs =
      { fee_bps_per_side = 0.12
      ; fixed_usd_per_side = 0.
      ; notional_usd = 5_000.
      ; slippage_bps_per_side = 2.
      }
  ; min_coverage = 0.95
  ; min_n_eff = 50.
  ; z_survive = 1.645
  }
;;

type exclusion =
  | Out_of_session
  | Exit_outside_session
  | Short_not_allowed
  | Overlap
  | Missing_entry_quote
  | Stale_entry_quote
  | Missing_exit_quote
  | Stale_exit_quote
  | Bad_quote

let all_exclusions =
  [ Out_of_session
  ; Exit_outside_session
  ; Short_not_allowed
  ; Overlap
  ; Missing_entry_quote
  ; Stale_entry_quote
  ; Missing_exit_quote
  ; Stale_exit_quote
  ; Bad_quote
  ]
;;

let counts_against_coverage = function
  | Out_of_session | Exit_outside_session | Short_not_allowed | Overlap -> false
  | Missing_entry_quote
  | Stale_entry_quote
  | Missing_exit_quote
  | Stale_exit_quote
  | Bad_quote -> true
;;

let exclusion_name = function
  | Out_of_session -> "out_of_session"
  | Exit_outside_session -> "exit_outside_session"
  | Short_not_allowed -> "short_not_allowed"
  | Overlap -> "overlap"
  | Missing_entry_quote -> "missing_entry_quote"
  | Stale_entry_quote -> "stale_entry_quote"
  | Missing_exit_quote -> "missing_exit_quote"
  | Stale_exit_quote -> "stale_exit_quote"
  | Bad_quote -> "bad_quote"
;;

type result =
  { shock : shock
  ; day : int
  ; side_sign : int
  ; entry_ms : int
  ; exit_ms : int
  ; gross_mid_bps : float
  ; cost_bps : float
  ; net_bps : float
  ; baseline_net_bps : float
  ; paired_bps : float
  }

type verdict =
  | Machinery_failure of string
  | Inconclusive_insufficient_n
  | Kill_no_signal
  | Kill_cost_floor
  | Kill_baseline
  | Inconclusive_underpowered
  | Survives_to_review

let verdict_name = function
  | Machinery_failure m -> "machinery_failure: " ^ m
  | Inconclusive_insufficient_n -> "inconclusive_insufficient_n"
  | Kill_no_signal -> "kill_no_signal"
  | Kill_cost_floor -> "kill_cost_floor"
  | Kill_baseline -> "kill_baseline"
  | Inconclusive_underpowered -> "inconclusive_underpowered"
  | Survives_to_review -> "survives_to_review"
;;

type evaluation =
  { n_shocks : int
  ; excluded : (exclusion * int) list
  ; n_in_scope : int
  ; n_traded : int
  ; coverage : float
  ; n_days : int
  ; mean_gross_bps : float
  ; mean_cost_bps : float
  ; mean_net_bps : float
  ; mean_paired_bps : float
  ; sd_paired_bps : float
  ; se_paired_bps : float option
  ; n_eff : float
  ; mde_bps : float
  ; verdict : verdict
  ; results : result list
  }

let cost_floor_bps c ~spread_bps =
  spread_bps
  +. (2. *. (c.fee_bps_per_side +. c.slippage_bps_per_side))
  +. (2. *. c.fixed_usd_per_side /. c.notional_usd *. 1e4)
;;

(* (quote, known) sorted by event then known. *)
let prepare_quotes qs =
  let a =
    qs
    |> List.filter_map (fun q ->
      Option.map (fun r -> q, max q.q_event_ms r) q.q_receipt_ms)
    |> Array.of_list
  in
  Array.stable_sort
    (fun (a, ka) (b, kb) -> compare (a.q_event_ms, ka) (b.q_event_ms, kb))
    a;
  a
;;

let last_at_or_before book t =
  let lo = ref 0
  and hi = ref (Array.length book) in
  while !lo < !hi do
    let m = (!lo + !hi) / 2 in
    if (fst book.(m)).q_event_ms <= t then lo := m + 1 else hi := m
  done;
  !lo - 1
;;

(* Latest quote with event <= max_event among those known by cutoff. *)
let lookup book ~max_event ~cutoff =
  let rec go i =
    if i < 0
    then None
    else (
      let q, k = book.(i) in
      if k <= cutoff then Some q else go (i - 1))
  in
  go (last_at_or_before book max_event)
;;

let valid_quote q =
  Float.is_finite q.bid && Float.is_finite q.ask && q.bid > 0. && q.ask >= q.bid
;;

let mid q = (q.bid +. q.ask) /. 2.

(* Executable return in bp of holding [sign] from [qe] to [qx], before fees. *)
let exec_bps sign qe qx =
  if sign > 0
  then (qx.bid -. qe.ask) /. qe.ask *. 1e4
  else (qe.bid -. qx.ask) /. qe.bid *. 1e4
;;

let fees_bps c =
  (2. *. (c.fee_bps_per_side +. c.slippage_bps_per_side))
  +. (2. *. c.fixed_usd_per_side /. c.notional_usd *. 1e4)
;;

(* Day-cluster robust SE of the mean, as in Imbalance.block. *)
let cluster_se per_day =
  let sums =
    List.filter_map
      (function
        | [] -> None
        | xs -> Some (List.length xs, List.fold_left ( +. ) 0. xs))
      per_day
  in
  let n = List.fold_left (fun a (k, _) -> a + k) 0 sums in
  let g = List.length sums in
  if n = 0 || g < 2
  then None
  else (
    let m = List.fold_left (fun a (_, s) -> a +. s) 0. sums /. float_of_int n in
    let ss =
      List.fold_left
        (fun a (k, s) ->
           let r = s -. (float_of_int k *. m) in
           a +. (r *. r))
        0.
        sums
    in
    Some (sqrt (float_of_int g /. float_of_int (g - 1) *. ss) /. float_of_int n))
;;

let mean_of xs =
  match xs with
  | [] -> nan
  | _ -> List.fold_left ( +. ) 0. xs /. float_of_int (List.length xs)
;;

let sd_of xs =
  let n = List.length xs in
  if n < 2
  then nan
  else (
    let m = mean_of xs in
    sqrt
      (List.fold_left
         (fun a x ->
            let e = x -. m in
            a +. (e *. e))
         0.
         xs
       /. float_of_int (n - 1)))
;;

let evaluate c ~target shocks =
  let book = prepare_quotes target in
  let ex = Hashtbl.create 8 in
  let bump e =
    Hashtbl.replace ex e (1 + Option.value ~default:0 (Hashtbl.find_opt ex e))
  in
  let quote_at ~at ~cutoff ~missing ~stale =
    match lookup book ~max_event:at ~cutoff with
    | None -> Error missing
    | Some q when at - q.q_event_ms > c.quote_stale_ms -> Error stale
    | Some q when not (valid_quote q) -> Error Bad_quote
    | Some q -> Ok q
  in
  let fee = fees_bps c.costs in
  let last_exit = ref min_int in
  let shocks = List.stable_sort (fun a b -> compare a.decision_ms b.decision_ms) shocks in
  let results =
    List.filter_map
      (fun sh ->
         let entry = sh.decision_ms + c.latency_ms in
         let exit = entry + c.horizon_ms in
         let r =
           if c.direction = Long_only && sh.sign < 0
           then Error Short_not_allowed
           else (
             match session_id c.session entry with
             | None -> Error Out_of_session
             | Some z when exit > session_end c.session z -> Error Exit_outside_session
             | Some _ when entry < !last_exit -> Error Overlap
             | Some z ->
               let* qe =
                 quote_at
                   ~at:entry
                   ~cutoff:entry
                   ~missing:Missing_entry_quote
                   ~stale:Stale_entry_quote
               in
               let* qx =
                 quote_at
                   ~at:exit
                   ~cutoff:(exit + c.settle_ms)
                   ~missing:Missing_exit_quote
                   ~stale:Stale_exit_quote
               in
               Ok (z, qe, qx))
         in
         match r with
         | Error e ->
           bump e;
           None
         | Ok (z, qe, qx) ->
           last_exit := exit;
           let s = sh.sign in
           let gross = float_of_int s *. (mid qx -. mid qe) /. mid qe *. 1e4 in
           let net = exec_bps s qe qx -. fee in
           (* Own-momentum baseline: sign of the target's mid change over the prior
              horizon, known by entry; flat when unknown, unchanged or short-only. *)
           let baseline =
             match
               quote_at
                 ~at:(entry - c.horizon_ms)
                 ~cutoff:entry
                 ~missing:Missing_entry_quote
                 ~stale:Stale_entry_quote
             with
             | Error _ -> 0.
             | Ok qp ->
               let m = if mid qe > mid qp then 1 else if mid qe < mid qp then -1 else 0 in
               if m = 0 || (c.direction = Long_only && m < 0)
               then 0.
               else exec_bps m qe qx -. fee
           in
           Some
             { shock = sh
             ; day = z
             ; side_sign = s
             ; entry_ms = entry
             ; exit_ms = exit
             ; gross_mid_bps = gross
             ; cost_bps = gross -. net
             ; net_bps = net
             ; baseline_net_bps = baseline
             ; paired_bps = net -. baseline
             })
      shocks
  in
  let excluded =
    List.map (fun e -> e, Option.value ~default:0 (Hashtbl.find_opt ex e)) all_exclusions
  in
  let n_traded = List.length results in
  let data_fail =
    List.fold_left
      (fun a (e, k) -> if counts_against_coverage e then a + k else a)
      0
      excluded
  in
  let n_in_scope = n_traded + data_fail in
  let coverage =
    if n_in_scope = 0 then nan else float_of_int n_traded /. float_of_int n_in_scope
  in
  let days = List.sort_uniq compare (List.map (fun r -> r.day) results) in
  let per_day =
    List.map
      (fun z ->
         List.filter_map (fun r -> if r.day = z then Some r.paired_bps else None) results)
      days
  in
  let paired = List.map (fun r -> r.paired_bps) results in
  let sd = sd_of paired in
  let se = cluster_se per_day in
  let n = float_of_int n_traded in
  let n_eff =
    match se with
    | Some s when s > 0. && Float.is_finite sd -> Float.min n (sd *. sd /. (s *. s))
    | _ -> n
  in
  let mde = 2.80 *. sd /. sqrt n_eff in
  let mg = mean_of (List.map (fun r -> r.gross_mid_bps) results)
  and mc = mean_of (List.map (fun r -> r.cost_bps) results)
  and mn = mean_of (List.map (fun r -> r.net_bps) results)
  and mp = mean_of paired in
  let verdict =
    if n_in_scope = 0
    then Machinery_failure "no in-scope shocks"
    else if coverage < c.min_coverage
    then
      Machinery_failure
        (Printf.sprintf "paired coverage %.3f < %.3f" coverage c.min_coverage)
    else if n_eff < c.min_n_eff
    then Inconclusive_insufficient_n
    else if not (mg > 0.)
    then Kill_no_signal
    else if not (mn > 0.)
    then Kill_cost_floor
    else if not (mp > 0.)
    then Kill_baseline
    else (
      match se with
      | Some s when s > 0. && mp /. s >= c.z_survive -> Survives_to_review
      | _ -> Inconclusive_underpowered)
  in
  { n_shocks = List.length shocks
  ; excluded
  ; n_in_scope
  ; n_traded
  ; coverage
  ; n_days = List.length days
  ; mean_gross_bps = mg
  ; mean_cost_bps = mc
  ; mean_net_bps = mn
  ; mean_paired_bps = mp
  ; sd_paired_bps = sd
  ; se_paired_bps = se
  ; n_eff
  ; mde_bps = mde
  ; verdict
  ; results
  }
;;

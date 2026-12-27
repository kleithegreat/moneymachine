(* Pre-score inventory, one coin and stream. A timestamp is a conservative
   grouping key, not a claim that an exchange timestamps every update uniquely. *)
type row =
  { event : int
  ; recv : int option
  ; digest : string
  }

let cutoff = 1_793_491_200_000

let timestamp = function
  | `Int n when n >= 1_000_000_000_000 && n < cutoff -> n
  | _ -> invalid_arg "expected pre-window epoch milliseconds"
;;

let field name = function
  | `Assoc fields ->
    (match List.filter_map (fun (k, v) -> if k = name then Some v else None) fields with
     | [] -> `Null
     | [ v ] -> v
     | _ -> invalid_arg "ambiguous field")
  | _ -> invalid_arg "expected object"
;;

(* Hash the exchange data without connection or local receipt. No prices,
   outcomes or digests are returned to the caller. *)
let parse ~coin ~multiplexed line =
  let obj = Yojson.Safe.from_string line in
  let msg = field "msg" obj in
  let data = field "data" msg in
  if field "channel" msg <> `String "l2Book" then invalid_arg "wrong channel";
  let event = timestamp (field "time" data) in
  let recv =
    match field "recv" obj with
    | `Null -> None
    | x -> Some (timestamp x)
  in
  match field "coin" data with
  | `String symbol when symbol = coin ->
    Some { event; recv; digest = Cas.sha256_hex (Yojson.Safe.to_string data) }
  | `String symbol when multiplexed && String.trim symbol <> "" -> None
  | _ -> invalid_arg "wrong stream"
;;

let count p rows = List.fold_left (fun n x -> if p x then n + 1 else n) 0 rows

let lag_stats received =
  let lags = Array.of_list (List.map (fun (r, e) -> r - e) received) in
  Array.sort Int.compare lags;
  let n = Array.length lags in
  let rank pct = if n = 0 then `Null else `Int lags.((((pct * n) + 99) / 100) - 1) in
  `Assoc
    [ "n", `Int n
    ; ("min", if n = 0 then `Null else `Int lags.(0))
    ; "p50", rank 50
    ; "p95", rank 95
    ; "max", rank 100
    ]
;;

(* Sort tied receipts by increasing event: ties alone never imply disorder. *)
let out_of_order received =
  List.sort compare received
  |> List.fold_left (fun (mx, n) (_, e) -> if e < mx then mx, n + 1 else e, n) (min_int, 0)
  |> snd
;;

let report ?(multiplexed = false) ~coin ~start_ms ~stop_ms ~gap_ms lines : Yojson.Safe.t =
  if
    String.trim coin = ""
    || start_ms < 1_000_000_000_000
    || stop_ms > cutoff
    || stop_ms <= start_ms
    || gap_ms <= 0
  then invalid_arg "expected coin, pre-window [start,stop) epoch ms and positive gap";
  let rows = ref 0
  and other_coins = ref 0
  and missing = ref 0
  and outside = ref 0 in
  let groups = Hashtbl.create 256 in
  Seq.iter
    (fun line ->
       incr rows;
       match parse ~coin ~multiplexed line with
       | None -> incr other_coins
       | Some r when r.event < start_ms || r.event >= stop_ms -> incr outside
       | Some r ->
         if r.recv = None then incr missing;
         let old = Option.value (Hashtbl.find_opt groups r.event) ~default:[] in
         Hashtbl.replace groups r.event (r :: old))
    lines;
  let events = ref []
  and received = ref []
  and conflicts = ref 0
  and conflict_rows = ref 0 in
  Hashtbl.iter
    (fun event group ->
       let first = List.hd group in
       if List.exists (fun r -> r.digest <> first.digest) group
       then (
         incr conflicts;
         conflict_rows := !conflict_rows + List.length group)
       else (
         events := event :: !events;
         let earliest =
           List.fold_left
             (fun t r -> min t (Option.value r.recv ~default:max_int))
             max_int
             group
         in
         if earliest <> max_int then received := (earliest, event) :: !received))
    groups;
  let known = List.map (fun (r, e) -> max r e) !received in
  let available, late = List.partition (fun t -> t < stop_ms) known in
  let gaps times =
    let rec walk prev mx over = function
      | [] ->
        `Assoc
          [ "points", `Int (List.length times)
          ; "max_gap_ms", `Int mx
          ; "gaps_over", `Int over
          ]
      | t :: rest ->
        let d = t - prev in
        walk t (max d mx) (if d > gap_ms then over + 1 else over) rest
    in
    walk start_ms 0 0 (List.sort Int.compare (stop_ms :: times))
  in
  `Assoc
    [ "coin", `String coin
    ; "start_ms", `Int start_ms
    ; "stop_ms", `Int stop_ms
    ; "gap_ms", `Int gap_ms
    ; "rows", `Int !rows
    ; "other_coins", `Int !other_coins
    ; "outside_window", `Int !outside
    ; "missing_receipt_rows", `Int !missing
    ; "duplicate_excess", `Int (!rows - !other_coins - !outside - Hashtbl.length groups)
    ; "conflicting_events", `Int !conflicts
    ; "conflicting_rows", `Int !conflict_rows
    ; "events_without_receipt", `Int (List.length !events - List.length !received)
    ; "negative_skew", `Int (count (fun (r, e) -> r < e) !received)
    ; "out_of_order", `Int (out_of_order !received)
    ; "late_known", `Int (List.length late)
    ; "lag_ms", lag_stats !received
    ; "event_gaps", gaps !events
    ; "known_gaps", gaps available
    ]
;;

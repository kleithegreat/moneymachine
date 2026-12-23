let quote_stale_ms = 2_000
let settle_ms = 0
let order_shares = 100
let primary_latency_ms = 2_000
let primary_horizon_ms = 720_000
let latency_ladder_ms = [ 500; 2_000; 5_000 ]
let horizons_ms = [ 300_000; 720_000; 1_800_000 ]

type quote =
  { bid : Ibit_cost.price
  ; ask : Ibit_cost.price
  ; bid_size : int option
  ; ask_size : int option
  ; executable : bool
  }

type kind =
  | Quote of quote
  | Withdrawal
  | Halt
  | Resume
  | Correction of
      { target : int
      ; replacement : quote option
      }

type event =
  { seq : int
  ; event_ms : int
  ; avail_ms : int option
  ; kind : kind
  }

(* A time-sorted index over a subset of events: [times] ascending, and [best.(i)] the
   feed position of the latest-[seq] event among the first [i + 1] entries. Feed positions
   follow [seq], so the largest position is the latest event. *)
type index =
  { times : int array
  ; best : int array
  }

type feed =
  { events : event array
  ; receipt : index (* state events with availability, by [max(event, avail)] *)
  ; unknown : index (* state events without availability, by [event_ms] *)
  ; proxy : index (* every state event, by [event_ms] *)
  ; halt_receipt : index (* [Halt] and [Resume], as [receipt] and [proxy] *)
  ; halt_proxy : index
  ; undated_halts : index (* [Halt] without availability, by [event_ms] *)
  ; undated_resumes : index (* [Resume] without availability, by [event_ms] *)
  ; corrections : (int, int list) Hashtbl.t (* target seq -> feed positions *)
  }

type feed_error =
  | Unsorted_seq of int
  | Negative_time of int
  | Embargoed_event of int
  | Unknown_target of
      { seq : int
      ; target : int
      }
  | Negative_size of int

let feed_error_name = function
  | Unsorted_seq s -> Printf.sprintf "unsorted_seq %d" s
  | Negative_time s -> Printf.sprintf "negative_time %d" s
  | Embargoed_event s -> Printf.sprintf "embargoed_event %d" s
  | Unknown_target { seq; target } -> Printf.sprintf "unknown_target %d->%d" seq target
  | Negative_size s -> Printf.sprintf "negative_size %d" s
;;

let receipt_known e =
  match e.avail_ms with
  | Some a -> Some (max e.event_ms a)
  | None -> None
;;

let build_index events keep time =
  let entries = ref [] in
  Array.iteri
    (fun i e ->
       match if keep e then time e else None with
       | Some t -> entries := (t, i) :: !entries
       | None -> ())
    events;
  let sorted = Array.of_list (List.rev !entries) in
  Array.stable_sort (fun (a, _) (b, _) -> compare a b) sorted;
  let times = Array.map fst sorted in
  let best = Array.make (Array.length sorted) 0 in
  Array.iteri
    (fun i (_, pos) -> best.(i) <- (if i = 0 then pos else max pos best.(i - 1)))
    sorted;
  { times; best }
;;

(* Feed position of the latest event whose index time is at or before [x]. *)
let latest_at idx x =
  let lo = ref 0
  and hi = ref (Array.length idx.times) in
  while !lo < !hi do
    let mid = (!lo + !hi) / 2 in
    if idx.times.(mid) <= x then lo := mid + 1 else hi := mid
  done;
  if !lo = 0 then None else Some idx.best.(!lo - 1)
;;

let is_state e =
  match e.kind with
  | Correction _ -> false
  | Quote _ | Withdrawal | Halt | Resume -> true
;;

let is_halt_status e =
  match e.kind with
  | Halt | Resume -> true
  | Quote _ | Withdrawal | Correction _ -> false
;;

let quote_sizes_ok q =
  let ok = function
    | None -> true
    | Some n -> n >= 0
  in
  ok q.bid_size && ok q.ask_size
;;

let feed events =
  let events = Array.of_list events in
  let errors = ref [] in
  let err e = errors := e :: !errors in
  let quotes = Hashtbl.create 1024 in
  let corrections = Hashtbl.create 64 in
  Array.iteri
    (fun i e ->
       if i > 0 && e.seq <= events.(i - 1).seq then err (Unsorted_seq e.seq);
       let times = e.event_ms :: Option.to_list e.avail_ms in
       if List.exists (fun t -> t < 0) times then err (Negative_time e.seq);
       if List.exists (fun t -> Result.is_error (Hl_flow_shock.embargo_check t)) times
       then err (Embargoed_event e.seq);
       match e.kind with
       | Quote q ->
         if not (quote_sizes_ok q) then err (Negative_size e.seq);
         Hashtbl.replace quotes e.seq ()
       | Correction { target; replacement } ->
         (match replacement with
          | Some q when not (quote_sizes_ok q) -> err (Negative_size e.seq)
          | _ -> ());
         if Hashtbl.mem quotes target
         then (
           let prev = Option.value ~default:[] (Hashtbl.find_opt corrections target) in
           Hashtbl.replace corrections target (i :: prev))
         else err (Unknown_target { seq = e.seq; target })
       | Withdrawal | Halt | Resume -> ())
    events;
  match List.rev !errors with
  | _ :: _ as es -> Error es
  | [] ->
    Ok
      { events
      ; receipt = build_index events is_state receipt_known
      ; unknown =
          build_index
            events
            (fun e -> is_state e && e.avail_ms = None)
            (fun e -> Some e.event_ms)
      ; proxy = build_index events is_state (fun e -> Some e.event_ms)
      ; halt_receipt = build_index events is_halt_status receipt_known
      ; halt_proxy = build_index events is_halt_status (fun e -> Some e.event_ms)
      ; undated_halts =
          build_index
            events
            (fun e -> e.kind = Halt && e.avail_ms = None)
            (fun e -> Some e.event_ms)
      ; undated_resumes =
          build_index
            events
            (fun e -> e.kind = Resume && e.avail_ms = None)
            (fun e -> Some e.event_ms)
      ; corrections
      }
;;

type clock =
  | Receipt_causal
  | Exchange_time_proxy

let clock_name = function
  | Receipt_causal -> "receipt_causal"
  | Exchange_time_proxy -> "exchange_time_proxy"
;;

(* When an event is known under a clock; [None]: availability missing, never imputed. *)
let known clock e =
  match clock with
  | Receipt_causal -> receipt_known e
  | Exchange_time_proxy -> Some e.event_ms
;;

type side =
  | Bid
  | Ask

let side_name = function
  | Bid -> "bid"
  | Ask -> "ask"
;;

type refusal =
  | No_quote_known
  | Availability_unknown of int
  | Withdrawn
  | Halted
  | Awaiting_quote
  | Invalidated of int
  | Stale of int
  | Not_two_sided
  | Not_executable
  | Size_unknown of side
  | Insufficient_size of
      { side : side
      ; shown : int
      }

let refusal_name = function
  | No_quote_known -> "no_quote_known"
  | Availability_unknown s -> Printf.sprintf "availability_unknown %d" s
  | Withdrawn -> "withdrawn"
  | Halted -> "halted"
  | Awaiting_quote -> "awaiting_quote"
  | Invalidated s -> Printf.sprintf "invalidated %d" s
  | Stale a -> Printf.sprintf "stale %dms" a
  | Not_two_sided -> "not_two_sided"
  | Not_executable -> "not_executable"
  | Size_unknown s -> "size_unknown " ^ side_name s
  | Insufficient_size { side; shown } ->
    Printf.sprintf "insufficient_size %s %d" (side_name side) shown
;;

type mark =
  { clock : clock
  ; at_ms : int
  ; quote : quote
  ; quote_seq : int
  ; corrected_by : int option
  ; known_ms : int
  ; age_ms : int
  }

let ( let* ) = Result.bind

(* Under [Receipt_causal], an event of [unknown] dated at or before [x] without
   availability may already have been known; if it is later in feed order than [selected]
   it could have superseded it, so the state cannot be determined. *)
let check_unknown clock feed unknown x selected =
  match clock with
  | Exchange_time_proxy -> Ok ()
  | Receipt_causal ->
    (match latest_at unknown x with
     | Some u when Option.fold ~none:true ~some:(fun s -> u > s) selected ->
       Error (Availability_unknown feed.events.(u).seq)
     | _ -> Ok ())
;;

(* The latest correction of the quote at feed position [pos] known by [x]. A correction
   dated at or before [x] without availability that is later than it could supersede it. *)
let applied_correction clock feed pos x =
  let candidates =
    Option.value ~default:[] (Hashtbl.find_opt feed.corrections feed.events.(pos).seq)
  in
  let later c = function
    | Some (best, _) -> c > best
    | None -> true
  in
  let applied, unknown =
    List.fold_left
      (fun (applied, unknown) c ->
         let e = feed.events.(c) in
         match known clock e with
         | Some k when k <= x && later c applied -> Some (c, k), unknown
         | None when e.event_ms <= x && later c unknown -> applied, Some (c, e.event_ms)
         | _ -> applied, unknown)
      (None, None)
      candidates
  in
  match unknown with
  | Some (u, _) when later u applied -> Error (Availability_unknown feed.events.(u).seq)
  | _ -> Ok applied
;;

let validate side q =
  let size, name = if side = Ask then q.ask_size, Ask else q.bid_size, Bid in
  if Ibit_cost.micros q.ask <= Ibit_cost.micros q.bid
  then Error Not_two_sided
  else if not q.executable
  then Error Not_executable
  else (
    match size with
    | None -> Error (Size_unknown name)
    | Some n when n < order_shares -> Error (Insufficient_size { side = name; shown = n })
    | Some _ -> Ok ())
;;

let mark_at clock feed ~side x =
  let idx =
    match clock with
    | Receipt_causal -> feed.receipt
    | Exchange_time_proxy -> feed.proxy
  in
  let selected = latest_at idx x in
  let* () = check_unknown clock feed feed.unknown x selected in
  (* A halt lasts until a known [Resume], whatever quotes arrive in between. *)
  let halt_idx =
    match clock with
    | Receipt_causal -> feed.halt_receipt
    | Exchange_time_proxy -> feed.halt_proxy
  in
  let status = latest_at halt_idx x in
  let halted =
    Option.fold ~none:false ~some:(fun h -> feed.events.(h).kind = Halt) status
  in
  (* An undated status event matters only if knowing it would flip the halt: a later
     [Resume] while halted, or a later [Halt] while not. *)
  let flips = if halted then feed.undated_resumes else feed.undated_halts in
  let* () = check_unknown clock feed flips x status in
  match selected with
  | None -> Error No_quote_known
  | Some _ when halted -> Error Halted
  | Some pos ->
    let e = feed.events.(pos) in
    (match e.kind with
     | Withdrawal -> Error Withdrawn
     | Halt -> Error Halted
     | Resume -> Error Awaiting_quote
     | Correction _ -> assert false (* corrections are never indexed as state *)
     | Quote original ->
       let* applied = applied_correction clock feed pos x in
       let* quote, corrected_by, known_ms =
         match applied with
         | None -> Ok (original, None, Option.get (known clock e))
         | Some (c, k) ->
           (match feed.events.(c).kind with
            | Correction { replacement = None; _ } ->
              Error (Invalidated feed.events.(c).seq)
            | Correction { replacement = Some q; _ } -> Ok (q, Some feed.events.(c).seq, k)
            | Quote _ | Withdrawal | Halt | Resume -> assert false)
       in
       let age_ms = x - e.event_ms in
       if age_ms > quote_stale_ms + settle_ms
       then Error (Stale age_ms)
       else
         let* () = validate side quote in
         Ok { clock; at_ms = x; quote; quote_seq = e.seq; corrected_by; known_ms; age_ms })
;;

let cost_mark m = { Ibit_cost.bid = m.quote.bid; ask = m.quote.ask }

type schedule =
  { decision_ms : int
  ; latency_ms : int
  ; horizon_ms : int
  }

let entry_ms s = s.decision_ms + s.latency_ms
let exit_ms s = s.decision_ms + s.latency_ms + s.horizon_ms

type label =
  | Complete of
      { entry : mark
      ; exit : mark
      ; primary : Ibit_cost.breakdown
      ; touch_only : Ibit_cost.breakdown
      }
  | No_fill of refusal
  | Unresolved_exit of
      { entry : mark
      ; refusal : refusal
      }

type label_error =
  | Bad_schedule
  | Embargoed_mark of int
  | Cost of Ibit_cost.cost_error

let label_error_name = function
  | Bad_schedule -> "bad_schedule"
  | Embargoed_mark t -> Printf.sprintf "embargoed_mark %d" t
  | Cost e -> "cost " ^ Ibit_cost.cost_error_name e
;;

let label clock feed ~additions s =
  let cost f ~entry ~exit =
    Result.map_error (fun e -> Cost e) (f ~entry ~exit ~additions)
  in
  (* Range checks before any sum, so [exit_ms] cannot wrap past the embargo test. *)
  let e = Hl_flow_shock.embargo_ms in
  if
    s.decision_ms < 0
    || s.latency_ms < 0
    || s.horizon_ms < 0
    || s.latency_ms > e
    || s.horizon_ms > e
  then Error Bad_schedule
  else if s.decision_ms >= e
  then Error (Embargoed_mark s.decision_ms)
  else if Result.is_error (Hl_flow_shock.embargo_check (exit_ms s))
  then Error (Embargoed_mark (exit_ms s))
  else (
    match mark_at clock feed ~side:Ask (entry_ms s) with
    | Error r -> Ok (No_fill r)
    | Ok entry ->
      (match mark_at clock feed ~side:Bid (exit_ms s) with
       | Error refusal -> Ok (Unresolved_exit { entry; refusal })
       | Ok exit ->
         let e = cost_mark entry
         and x = cost_mark exit in
         let* primary = cost Ibit_cost.round_trip ~entry:e ~exit:x in
         let* touch_only = cost Ibit_cost.touch_only ~entry:e ~exit:x in
         Ok (Complete { entry; exit; primary; touch_only })))
;;

let exact_age ~time_ns label =
  let limit = quote_stale_ms * 1_000_000 in
  let stale (m : mark) =
    let age = (m.at_ms * 1_000_000) - time_ns m.quote_seq in
    if age > limit then Some (Stale ((age + 999_999) / 1_000_000)) else None
  in
  match label with
  | Complete { entry; exit; _ } ->
    (match stale entry, stale exit with
     | Some r, _ -> No_fill r
     | None, Some refusal -> Unresolved_exit { entry; refusal }
     | None, None -> label)
  | Unresolved_exit { entry; _ } ->
    Option.fold ~none:label ~some:(fun r -> No_fill r) (stale entry)
  | No_fill _ -> label
;;

let opportunity_bp = function
  | Complete { primary; _ } -> Some primary.net
  | No_fill _ -> Some Q.zero
  | Unresolved_exit _ -> None
;;

let ladder clock feed ~additions ~decision_ms =
  List.concat_map
    (fun latency_ms ->
       List.map
         (fun horizon_ms ->
            ( (latency_ms, horizon_ms)
            , label clock feed ~additions { decision_ms; latency_ms; horizon_ms } ))
         horizons_ms)
    latency_ladder_ms
;;

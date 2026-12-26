(* Archive witness for the historical IBIT registration; contract and conventions in
   ibit_witness.mli. *)

type source =
  { date : string
  ; hour : int
  ; line : int
  ; pos : int
  }

type leg =
  { coin : string
  ; user : string
  ; oid : string
  ; block_number : string
  ; block_time : string
  ; side : string
  ; dir : string
  ; crossed : bool
  ; px : string
  ; sz : string
  ; time : string
  ; tid : string
  ; hash : string
  ; receipt_ms : int option
  ; source : source
  }

type criteria =
  { min_matches : int
  ; min_dates : int
  ; min_per_sign : int
  ; both_eras : bool
  }

let h1_criteria =
  { min_matches = 10_000; min_dates = 3; min_per_sign = 1_000; both_eras = true }
;;

type config =
  { lag_ms : int
  ; documented : (string * string) list
  ; criteria : criteria
  }

let h1_config = { lag_ms = 0; documented = []; criteria = h1_criteria }

(* Civil date to days since 1970-01-01 (proleptic Gregorian). *)
let days_of_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let mp = (m + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146_097) + doe - 719_468
;;

let day_ms = 86_400_000
let utc_day_of_ms ms = if ms >= 0 then ms / day_ms else ((ms + 1) / day_ms) - 1
let first_day = days_of_civil 2026 4 3
let slow_from = days_of_civil 2026 6 16
let embargo_day = days_of_civil 2026 11 1

type era =
  | Fast
  | Slow

let era_of_day d = if d < slow_from then Fast else Slow

type direction =
  | Buy
  | Sell

let decode_dir = function
  | "Open Long" | "Close Short" -> Some Buy
  | "Open Short" | "Close Long" -> Some Sell
  | _ -> None
;;

let side_direction = function
  | "B" -> Some Buy
  | "A" -> Some Sell
  | _ -> None
;;

type trade_key =
  { k_coin : string
  ; k_time : string
  ; k_tid : string
  }

type pair_fault =
  | Same_side
  | Price
  | Size
  | Block_differs
  | Same_oid

type discrepancy =
  | Malformed of
      { source : source
      ; reason : string
      }
  | Never_known of source
  | Repeat of
      { key : trade_key
      ; crossed : bool
      ; within_line : bool
      ; copy : source
      }
  | Content_conflict of
      { key : trade_key
      ; crossed : bool
      ; sources : source list
      }
  | Missing_leg of
      { key : trade_key
      ; present_crossed : bool
      }
  | Pair_mismatch of
      { key : trade_key
      ; fault : pair_fault
      }
  | Side_disagreement of
      { key : trade_key
      ; crossed : bool
      ; dir : string
      ; side : string
      }
  | Repeated_order_pair of
      { kept : trade_key
      ; repeat : trade_key
      }

let discrepancy_name = function
  | Malformed _ -> "malformed"
  | Never_known _ -> "never_known"
  | Repeat { within_line = true; _ } -> "repeat_within_line"
  | Repeat _ -> "repeat_across_lines"
  | Content_conflict _ -> "content_conflict"
  | Missing_leg _ -> "missing_leg"
  | Pair_mismatch { fault = Same_side; _ } -> "pair_same_side"
  | Pair_mismatch { fault = Price; _ } -> "pair_price"
  | Pair_mismatch { fault = Size; _ } -> "pair_size"
  | Pair_mismatch { fault = Block_differs; _ } -> "pair_block"
  | Pair_mismatch { fault = Same_oid; _ } -> "pair_same_oid"
  | Side_disagreement _ -> "side_disagreement"
  | Repeated_order_pair _ -> "repeated_order_pair"
;;

type witness_match =
  { key : trade_key
  ; sign : direction
  ; known_ms : int
  ; day : int
  ; era : era
  }

type shortfall =
  | Too_few_matches of int
  | Too_few_dates of int
  | Too_few_buys of int
  | Too_few_sells of int
  | Missing_era of era

type verdict =
  | Pass
  | Hold of
      { unexplained : int
      ; shortfalls : shortfall list
      }

type report =
  { legs : int
  ; matches : witness_match list
  ; buys : int
  ; sells : int
  ; dates : int list
  ; fast : int
  ; slow : int
  ; explained_retransmissions : int
  ; explained_order_pairs : int
  ; late_taker_copies : int
  ; other_actions : (string * int) list
  ; tid_reuse : (string * string) list
  ; order_pairs_across_blocks : int
  ; discrepancies : discrepancy list
  ; verdict : verdict
  }

type error =
  | Outside_archive of
      { source : source
      ; day : int
      }
  | Known_in_protected_window of
      { source : source
      ; ms : int
      }

let error_name = function
  | Outside_archive { day; _ } ->
    if day >= embargo_day then "embargoed_leg" else "before_archive"
  | Known_in_protected_window _ -> "embargoed_receipt"
;;

(* ---- validation ---- *)

let is_digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s

(* Positive decimal in native form: digits, optionally one point with digits after. *)
let is_positive_decimal s =
  match String.split_on_char '.' s with
  | [ i ] -> is_digits i && String.exists (fun c -> c <> '0') i
  | [ i; f ] ->
    is_digits i && is_digits f && String.exists (fun c -> c <> '0' && c <> '.') s
  | _ -> false
;;

(* A validated leg with its event and known times. *)
type valid =
  { leg : leg
  ; event_ms : int
  ; known : int
  ; vday : int
  }

let event_ms_of leg =
  (* At most 15 digits keeps the value well inside a 63-bit int. *)
  if is_digits leg.time && String.length leg.time <= 15
  then Some (int_of_string leg.time)
  else None
;;

let structural_fault leg =
  if leg.coin = ""
  then Some "empty coin"
  else if leg.user = ""
  then Some "empty user"
  else if not (is_digits leg.oid)
  then Some "oid not decimal"
  else if not (is_digits leg.tid)
  then Some "tid not decimal"
  else if not (is_digits leg.block_number)
  then Some "block number not decimal"
  else if leg.block_time = ""
  then Some "empty block time"
  else if side_direction leg.side = None
  then Some "side not B or A"
  else if leg.dir = ""
  then Some "empty dir"
  else if not (is_positive_decimal leg.px)
  then Some "px not a positive decimal"
  else if not (is_positive_decimal leg.sz)
  then Some "sz not a positive decimal"
  else if leg.hash = ""
  then Some "empty hash"
  else None
;;

let compare_source a b =
  compare (a.date, a.hour, a.line, a.pos) (b.date, b.hour, b.line, b.pos)
;;

let filed_day s =
  match int_of_string_opt s.date with
  | Some n -> days_of_civil (n / 10_000) (n / 100 mod 100) (n mod 100)
  | None -> 0
;;

let files_apart = 2

(* Copies, in source order, filed [files_apart] or more dates after the one before. *)
let count_late copies =
  let rec go n = function
    | a :: (b :: _ as rest) ->
      go
        (if filed_day b.leg.source - filed_day a.leg.source >= files_apart
         then n + 1
         else n)
        rest
    | _ -> n
  in
  go 0 (List.sort (fun a b -> compare_source a.leg.source b.leg.source) copies)
;;

let same_line a b = a.date = b.date && a.hour = b.hour && a.line = b.line

(* Earliest known, then event time, then source order. *)
let compare_valid a b =
  compare (a.known, a.event_ms) (b.known, b.event_ms)
  |> function
  | 0 -> compare_source a.leg.source b.leg.source
  | c -> c
;;

(* Every recorded field except position and receipt. *)
let content l =
  ( l.coin
  , l.user
  , l.oid
  , l.block_number
  , l.block_time
  , l.side
  , l.dir
  , l.crossed
  , l.px
  , l.sz
  , l.time
  , l.tid
  , l.hash )
;;

let key_of l = { k_coin = l.coin; k_time = l.time; k_tid = l.tid }

(* ---- one role (crossed or resting) of one trade key ---- *)

(* Returns the representative copy, or None after a content conflict, plus discrepancies
   and the number of explained retransmissions. *)
let reduce_role config key crossed copies =
  match List.sort compare_valid copies with
  | [] -> None, [], 0
  | [ v ] -> Some v, [], 0
  | rep :: rest as all ->
    if List.exists (fun v -> content v.leg <> content rep.leg) rest
    then
      ( None
      , [ Content_conflict
            { key
            ; crossed
            ; sources = List.sort compare_source (List.map (fun v -> v.leg.source) all)
            }
        ]
      , 0 )
    else (
      let documented =
        List.mem (rep.leg.block_number, rep.leg.block_time) config.documented
      in
      let discrepancies, explained =
        List.fold_left
          (fun (ds, n) v ->
             (* A repeat shares a line with some other copy: never a block retransmission. *)
             let within_line =
               List.exists (fun w -> w != v && same_line w.leg.source v.leg.source) all
             in
             if documented && not within_line
             then ds, n + 1
             else Repeat { key; crossed; within_line; copy = v.leg.source } :: ds, n)
          ([], 0)
          rest
      in
      Some rep, List.rev discrepancies, explained)
;;

type paired =
  { pkey : trade_key
  ; taker : valid
  ; maker : valid
  ; pknown : int
  }

let pair_fault (t : leg) (m : leg) =
  if t.side = m.side
  then Some Same_side
  else if t.px <> m.px
  then Some Price
  else if t.sz <> m.sz
  then Some Size
  else if t.block_number <> m.block_number || t.block_time <> m.block_time
  then Some Block_differs
  else if t.oid = m.oid
  then Some Same_oid
  else None
;;

let sort_uniq_ints l = List.sort_uniq compare l

type checked =
  | Refused of error
  | Unusable of discrepancy
  | Usable of
      { event_ms : int
      ; known_ms : int
      ; day : int
      }

let error_source = function
  | Outside_archive { source; _ } | Known_in_protected_window { source; _ } -> source
;;

let later_error a b =
  if compare_source (error_source a) (error_source b) >= 0 then a else b
;;

(* Dating comes first so protected legs refuse the input whatever else: a receipt or known
   time at or after the embargo instant refuses even when the event itself is earlier
   (equality refuses). *)
let check_leg ~lag_ms leg =
  let embargo_ms = embargo_day * day_ms in
  let source = leg.source in
  match leg.receipt_ms with
  | Some r when r >= embargo_ms -> Refused (Known_in_protected_window { source; ms = r })
  | _ ->
    (match event_ms_of leg with
     | None -> Unusable (Malformed { source; reason = "time not decimal ms" })
     | Some e ->
       let d = utc_day_of_ms e in
       if d < first_day || d >= embargo_day
       then Refused (Outside_archive { source; day = d })
       else (
         match structural_fault leg, leg.receipt_ms with
         | Some reason, _ -> Unusable (Malformed { source; reason })
         | None, None -> Unusable (Never_known source)
         | None, Some r ->
           let known = max e r + lag_ms in
           if known >= embargo_ms
           then Refused (Known_in_protected_window { source; ms = known })
           else Usable { event_ms = e; known_ms = known; day = d }))
;;

let shortfalls c ~matches ~dates ~buys ~sells ~fast ~slow =
  List.concat
    [ (if matches < c.min_matches then [ Too_few_matches matches ] else [])
    ; (if dates < c.min_dates then [ Too_few_dates dates ] else [])
    ; (if buys < c.min_per_sign then [ Too_few_buys buys ] else [])
    ; (if sells < c.min_per_sign then [ Too_few_sells sells ] else [])
    ; (if c.both_eras && fast = 0 then [ Missing_era Fast ] else [])
    ; (if c.both_eras && slow = 0 then [ Missing_era Slow ] else [])
    ]
;;

let verdict_of ~unexplained shortfalls =
  if unexplained = 0 && shortfalls = [] then Pass else Hold { unexplained; shortfalls }
;;

let run config legs =
  let n_legs = List.length legs in
  (* Validate every leg. The reported refusal is that of the last refused leg in source
     order, whatever the order of the list. *)
  let valid, early, refused =
    List.fold_left
      (fun (valid, early, refused) leg ->
         match check_leg ~lag_ms:config.lag_ms leg with
         | Refused e ->
           ( valid
           , early
           , Some
               (match refused with
                | None -> e
                | Some e' -> later_error e e') )
         | Unusable d -> valid, d :: early, refused
         | Usable { event_ms; known_ms; day } ->
           { leg; event_ms; known = known_ms; vday = day } :: valid, early, refused)
      ([], [], None)
      legs
  in
  match refused with
  | Some e -> Error e
  | None ->
    (* Group by trade key in a deterministic order: by each group's earliest source. *)
    let groups = Hashtbl.create 1024 in
    List.iter
      (fun v ->
         let k = key_of v.leg in
         Hashtbl.replace
           groups
           k
           (v :: Option.value ~default:[] (Hashtbl.find_opt groups k)))
      valid;
    let first_source vs =
      List.fold_left
        (fun acc v -> if compare_source v.leg.source acc < 0 then v.leg.source else acc)
        (List.hd vs).leg.source
        vs
    in
    let group_list =
      Hashtbl.fold (fun k vs acc -> (first_source vs, k, vs) :: acc) groups []
      |> List.sort (fun (a, _, _) (b, _, _) -> compare_source a b)
    in
    let explained = ref 0 in
    let explained_pairs = ref 0 in
    let late = ref 0 in
    let ds = ref [] in
    let add d = ds := d :: !ds in
    let paired =
      List.filter_map
        (fun (_, key, vs) ->
           let takers, makers = List.partition (fun v -> v.leg.crossed) vs in
           let t, dt, et = reduce_role config key true takers in
           let m, dm, em = reduce_role config key false makers in
           List.iter add (dt @ dm);
           late := !late + count_late takers;
           explained := !explained + et + em;
           let conflicted = (takers <> [] && t = None) || (makers <> [] && m = None) in
           match t, m with
           | Some t, Some m ->
             (match pair_fault t.leg m.leg with
              | Some fault ->
                add (Pair_mismatch { key; fault });
                None
              | None ->
                Some { pkey = key; taker = t; maker = m; pknown = max t.known m.known })
           | Some _, None when not conflicted ->
             add (Missing_leg { key; present_crossed = true });
             None
           | None, Some _ when not conflicted ->
             add (Missing_leg { key; present_crossed = false });
             None
           | _ -> None)
        group_list
    in
    (* Order-pair audit across blocks. *)
    let compare_paired a b =
      match compare (a.pknown, a.taker.event_ms) (b.pknown, b.taker.event_ms) with
      | 0 -> compare_source a.taker.leg.source b.taker.leg.source
      | c -> c
    in
    let paired = List.sort compare_paired paired in
    let by_pair = Hashtbl.create 1024 in
    List.iter
      (fun p ->
         let k = p.taker.leg.coin, p.taker.leg.oid, p.maker.leg.oid in
         Hashtbl.replace
           by_pair
           k
           (p :: Option.value ~default:[] (Hashtbl.find_opt by_pair k)))
      paired;
    let dropped = Hashtbl.create 16 in
    let across = ref 0 in
    let block p = p.taker.leg.block_number, p.taker.leg.block_time in
    let economics p =
      p.taker.leg.user, p.maker.leg.user, p.taker.leg.side, p.taker.leg.px, p.taker.leg.sz
    in
    List.iter
      (fun p ->
         let k = p.taker.leg.coin, p.taker.leg.oid, p.maker.leg.oid in
         match Hashtbl.find_opt by_pair k with
         | None -> ()
         | Some ps ->
           Hashtbl.remove by_pair k;
           let ps = List.sort compare_paired ps in
           if List.length (List.sort_uniq compare (List.map block ps)) > 1
           then incr across;
           (* Within an order pair, keep the earliest of each identical-economics class;
              a later copy in another block is a repeat. *)
           ignore
             (List.fold_left
                (fun kept q ->
                   match
                     List.find_opt
                       (fun r -> economics r = economics q && block r <> block q)
                       kept
                   with
                   | Some r ->
                     if List.mem (block q) config.documented
                     then (
                       incr explained;
                       incr explained_pairs)
                     else add (Repeated_order_pair { kept = r.pkey; repeat = q.pkey });
                     Hashtbl.replace dropped q.pkey ();
                     kept
                   | None -> q :: kept)
                []
                ps))
      paired;
    let paired = List.filter (fun p -> not (Hashtbl.mem dropped p.pkey)) paired in
    (* Direction witness. *)
    let others = Hashtbl.create 8 in
    let matches =
      List.filter_map
        (fun p ->
           let disagrees (v : valid) =
             match decode_dir v.leg.dir with
             | Some d when Some d <> side_direction v.leg.side ->
               add
                 (Side_disagreement
                    { key = p.pkey
                    ; crossed = v.leg.crossed
                    ; dir = v.leg.dir
                    ; side = v.leg.side
                    });
               true
             | _ -> false
           in
           let bad_t = disagrees p.taker in
           let bad_m = disagrees p.maker in
           match decode_dir p.taker.leg.dir with
           | None ->
             let a = p.taker.leg.dir in
             Hashtbl.replace
               others
               a
               (1 + Option.value ~default:0 (Hashtbl.find_opt others a));
             None
           | Some sign when not (bad_t || bad_m) ->
             Some
               { key = p.pkey
               ; sign
               ; known_ms = p.pknown
               ; day = p.taker.vday
               ; era = era_of_day p.taker.vday
               }
           | Some _ -> None)
        paired
    in
    (* Bare tid reuse at distinct times: reported, never merged. *)
    let tid_times = Hashtbl.create 1024 in
    List.iter
      (fun v ->
         let k = v.leg.coin, v.leg.tid in
         let ts = Option.value ~default:[] (Hashtbl.find_opt tid_times k) in
         if not (List.mem v.leg.time ts)
         then Hashtbl.replace tid_times k (v.leg.time :: ts))
      valid;
    let tid_reuse =
      Hashtbl.fold
        (fun k ts acc -> if List.length ts > 1 then k :: acc else acc)
        tid_times
        []
      |> List.sort compare
    in
    let count f = List.length (List.filter f matches) in
    let buys = count (fun m -> m.sign = Buy) in
    let sells = count (fun m -> m.sign = Sell) in
    let fast = count (fun m -> m.era = Fast) in
    let slow = count (fun m -> m.era = Slow) in
    let dates = sort_uniq_ints (List.map (fun m -> m.day) matches) in
    let discrepancies = List.rev early @ List.rev !ds in
    let verdict =
      verdict_of
        ~unexplained:(List.length discrepancies)
        (shortfalls
           config.criteria
           ~matches:(List.length matches)
           ~dates:(List.length dates)
           ~buys
           ~sells
           ~fast
           ~slow)
    in
    Ok
      { legs = n_legs
      ; matches
      ; buys
      ; sells
      ; dates
      ; fast
      ; slow
      ; explained_retransmissions = !explained
      ; explained_order_pairs = !explained_pairs
      ; late_taker_copies = !late
      ; other_actions =
          Hashtbl.fold (fun a n acc -> (a, n) :: acc) others [] |> List.sort compare
      ; tid_reuse
      ; order_pairs_across_blocks = !across
      ; discrepancies
      ; verdict
      }
;;

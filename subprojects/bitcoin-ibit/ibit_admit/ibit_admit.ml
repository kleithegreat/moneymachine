module H = Hl_flow_shock

let expected_sessions = 137
let max_admissions = 2 * expected_sessions
let horizon_latency_ms = 5_000
let horizon_ms = 720_000
let minute_ms = 60_000
let day_ms = 86_400_000

(* UTC ms of an ET wall-clock minute on an ET day. The offset is read at the naive UTC
   guess; RTH minutes are hours away from the 02:00 local DST switch, so it is exact. *)
let et_wall_ms et_day minute =
  let naive = (et_day * day_ms) + (minute * minute_ms) in
  naive - H.et_offset_ms (naive + (5 * 3_600_000))
;;

let session_open_ms d = et_wall_ms d ((9 * 60) + 30)
let session_close_ms d = et_wall_ms d (16 * 60)

type universe = int list

type universe_error =
  | Duplicate_session of int
  | Not_weekday of int
  | Exchange_closed of int
  | Embargoed_session of int
  | Wrong_session_count of
      { expected : int
      ; got : int
      }

let universe_error_name = function
  | Duplicate_session d -> Printf.sprintf "duplicate_session %d" d
  | Not_weekday d -> Printf.sprintf "not_weekday %d" d
  | Exchange_closed d -> Printf.sprintf "exchange_closed %d" d
  | Embargoed_session d -> Printf.sprintf "embargoed_session %d" d
  | Wrong_session_count { expected; got } ->
    Printf.sprintf "wrong_session_count expected=%d got=%d" expected got
;;

let universe days =
  let sorted = List.sort compare days in
  let rec dups acc = function
    | a :: (b :: _ as tl) -> dups (if a = b then Duplicate_session a :: acc else acc) tl
    | _ -> List.rev acc
  in
  let per_day d =
    let wd = H.weekday d in
    (if wd = 0 || wd = 6 then [ Not_weekday d ] else [])
    @ (if List.mem d H.nyse_2026_closed then [ Exchange_closed d ] else [])
    @ if session_close_ms d >= H.embargo_ms then [ Embargoed_session d ] else []
  in
  let errs = dups [] sorted @ List.concat_map per_day (List.sort_uniq compare days) in
  if errs = [] then Ok (List.sort_uniq compare days) else Error errs
;;

let registered_universe days =
  let n = List.length days in
  let count =
    if n = expected_sessions
    then []
    else [ Wrong_session_count { expected = expected_sessions; got = n } ]
  in
  match universe days with
  | Ok u when count = [] -> Ok u
  | Ok _ -> Error count
  | Error e -> Error (e @ count)
;;

let sessions u = u

type era =
  | Fast
  | Slow

let fast_lo = H.days_of_civil 2026 4 3
let slow_lo = H.days_of_civil 2026 6 16
let archive_end = H.days_of_civil 2026 11 1

let era_of_date d =
  if d >= fast_lo && d < slow_lo
  then Some Fast
  else if d >= slow_lo && d < archive_end
  then Some Slow
  else None
;;

(* 1970-01-01 was a Thursday, so day 4 (1970-01-05) is the first Monday. *)
let week_of_date d =
  let x = d - 4 in
  if x >= 0 then x / 7 else -((-x + 6) / 7)
;;

type inventory =
  { dates : int list
  ; fast : int
  ; slow : int
  ; weeks : int
  ; dropped : (int * string) list
  }

let intersect ~fill_days ~book_days ~candidates =
  let classify d =
    if era_of_date d = None
    then Error "outside_archival_interval"
    else if not (List.mem d fill_days)
    then Error "incomplete_fill_day"
    else if not (List.mem d book_days)
    then Error "incomplete_book_day"
    else Ok d
  in
  let results = List.map (fun d -> d, classify d) (List.sort_uniq compare candidates) in
  let dates = List.filter_map (fun (_, r) -> Result.to_option r) results in
  let count e = List.length (List.filter (fun d -> era_of_date d = Some e) dates) in
  { dates
  ; fast = count Fast
  ; slow = count Slow
  ; weeks = List.length (List.sort_uniq compare (List.map week_of_date dates))
  ; dropped =
      List.filter_map
        (fun (d, r) ->
           match r with
           | Error why -> Some (d, why)
           | Ok _ -> None)
        results
  }
;;

type inventory_error =
  | Inventory_mismatch of
      { field : string
      ; expected : int
      ; got : int
      }
  | Session_identity of
      { missing : int list
      ; extra : int list
      }

let iso d =
  let y, m, dd = H.civil_of_days d in
  Printf.sprintf "%04d-%02d-%02d" y m dd
;;

let inventory_error_name = function
  | Inventory_mismatch { field; expected; got } ->
    Printf.sprintf "%s expected %d got %d" field expected got
  | Session_identity { missing; extra } ->
    let l = function
      | [] -> "none"
      | ds ->
        let shown = List.filteri (fun i _ -> i < 5) ds in
        Printf.sprintf
          "%d (%s%s)"
          (List.length ds)
          (String.concat " " (List.map iso shown))
          (if List.length ds > 5 then " ..." else "")
    in
    Printf.sprintf "dates missing %s, unexpected %s" (l missing) (l extra)
;;

(* H-1's own construction: weekdays of the interval less the five closures, less the
   weekdays with a missing book hour. *)
let registered_dates =
  let first = H.days_of_civil 2026 4 3
  and last = H.days_of_civil 2026 10 31 in
  let no_books =
    List.map
      (fun (m, d) -> H.days_of_civil 2026 m d)
      [ 7, 8; 7, 13; 7, 14; 7, 15; 7, 16; 7, 17; 8, 24; 9, 4; 9, 17 ]
  in
  List.init (last - first + 1) (fun i -> first + i)
  |> List.filter (fun d ->
    let w = H.weekday d in
    w <> 0 && w <> 6 && (not (List.mem d H.nyse_2026_closed)) && not (List.mem d no_books))
;;

let registered_inventory inv =
  let want field expected got =
    if expected = got then [] else [ Inventory_mismatch { field; expected; got } ]
  in
  let errs =
    want "dates" expected_sessions (List.length inv.dates)
    @ want "fast" 50 inv.fast
    @ want "slow" 87 inv.slow
    @ want "weeks" 29 inv.weeks
    @
    if inv.dates = registered_dates
    then []
    else (
      let without a b = List.filter (fun d -> not (List.mem d b)) a in
      [ Session_identity
          { missing = without registered_dates inv.dates
          ; extra = without inv.dates registered_dates
          }
      ])
  in
  if errs <> []
  then Error (`Inventory errs)
  else (
    match registered_universe inv.dates with
    | Ok u -> Ok u
    | Error e -> Error (`Universe e))
;;

type sign =
  | Up
  | Down

type confirmation =
  { cid : int
  ; decision_ms : int
  ; sign : sign
  }

type block =
  | Am
  | Pm

let block_name = function
  | Am -> "AM"
  | Pm -> "PM"
;;

let block_bounds = function
  | Am -> (9 * 60) + 35, (12 * 60) + 40
  | Pm -> (12 * 60) + 40, (15 * 60) + 45
;;

let block_start_ms d b = et_wall_ms d (fst (block_bounds b))

let block_of t =
  let d = H.et_day t in
  let inside b =
    let lo, hi = block_bounds b in
    et_wall_ms d lo <= t && t < et_wall_ms d hi
  in
  if inside Am then Some Am else if inside Pm then Some Pm else None
;;

type refusal =
  | Not_buy
  | Outside_universe
  | Outside_blocks
  | Crosses_close
  | Block_filled

let all_refusals =
  [ Not_buy; Outside_universe; Outside_blocks; Crosses_close; Block_filled ]
;;

let refusal_name = function
  | Not_buy -> "not_buy"
  | Outside_universe -> "outside_universe"
  | Outside_blocks -> "outside_blocks"
  | Crosses_close -> "crosses_close"
  | Block_filled -> "block_filled"
;;

let removed_by_cap = function
  | Block_filled -> true
  | Not_buy | Outside_universe | Outside_blocks | Crosses_close -> false
;;

type input_error =
  | Unsorted of int
  | Embargoed_decision of int

let input_error_name = function
  | Unsorted c -> Printf.sprintf "unsorted cid=%d" c
  | Embargoed_decision c -> Printf.sprintf "embargoed_decision cid=%d" c
;;

type overlap =
  { earlier : confirmation
  ; later : confirmation
  }

type admission =
  { conf : confirmation
  ; session : int
  ; block : block
  ; offset_ms : int
  }

type report =
  { confirmations : int
  ; buys_in_mask : int
  ; admitted : admission list
  ; refused : (confirmation * refusal) list
  ; refusal_counts : (refusal * int) list
  ; removed_by_cap : int
  ; per_session : (int * int) list
  ; zero_event_sessions : int
  ; overlaps : overlap list
  }

let latest_exit d = d + horizon_latency_ms + horizon_ms

(* Compared as [d < close_ms - span] so a decision near [max_int] cannot wrap [d + span]
   negative and pass; the subtraction cannot wrap once [close_ms >= min_int + span]. *)
let fits_before_close ~close_ms d =
  let span = horizon_latency_ms + horizon_ms in
  close_ms >= min_int + span && d < close_ms - span
;;

let validate confs =
  let rec go prev = function
    | [] -> Ok ()
    | c :: tl ->
      if c.decision_ms >= H.embargo_ms
      then Error (Embargoed_decision c.cid)
      else if c.decision_ms < prev
      then Error (Unsorted c.cid)
      else go c.decision_ms tl
  in
  go min_int confs
;;

let admit u confs =
  match validate confs with
  | Error e -> Error e
  | Ok () ->
    (* One left-to-right pass: each decision reads only admissions already made. *)
    let step (adm, refd, in_mask) c =
      let refuse r = adm, (c, r) :: refd, in_mask in
      let d = H.et_day c.decision_ms in
      let in_universe = List.mem d u in
      let blk = if in_universe then block_of c.decision_ms else None in
      match c.sign, blk with
      | Down, _ -> refuse Not_buy
      | Up, _ when not in_universe -> refuse Outside_universe
      | Up, None -> refuse Outside_blocks
      | Up, Some b ->
        let in_mask = in_mask + 1 in
        let refuse r = adm, (c, r) :: refd, in_mask in
        if not (fits_before_close ~close_ms:(session_close_ms d) c.decision_ms)
        then refuse Crosses_close
        else if List.exists (fun a -> a.session = d && a.block = b) adm
        then refuse Block_filled
        else (
          let a =
            { conf = c
            ; session = d
            ; block = b
            ; offset_ms = c.decision_ms - block_start_ms d b
            }
          in
          a :: adm, refd, in_mask)
    in
    let adm, refd, in_mask = List.fold_left step ([], [], 0) confs in
    let admitted = List.rev adm
    and refused = List.rev refd in
    let count r = List.length (List.filter (fun (_, r') -> r' = r) refused) in
    (* Overlap is reported, not enforced: it never changes [admitted]. *)
    let overlaps =
      let rec go acc = function
        | [] -> List.rev acc
        | a :: tl ->
          let hits =
            List.filter_map
              (fun e ->
                 if
                   e.conf.decision_ms < a.conf.decision_ms
                   && a.conf.decision_ms <= latest_exit e.conf.decision_ms
                 then Some { earlier = e.conf; later = a.conf }
                 else None)
              admitted
          in
          go (List.rev_append hits acc) tl
      in
      go [] admitted
    in
    let per_session =
      List.map (fun d -> d, List.length (List.filter (fun a -> a.session = d) admitted)) u
    in
    Ok
      { confirmations = List.length confs
      ; buys_in_mask = in_mask
      ; admitted
      ; refused
      ; refusal_counts = List.map (fun r -> r, count r) all_refusals
      ; removed_by_cap = count Block_filled
      ; per_session
      ; zero_event_sessions = List.length (List.filter (fun (_, n) -> n = 0) per_session)
      ; overlaps
      }
;;

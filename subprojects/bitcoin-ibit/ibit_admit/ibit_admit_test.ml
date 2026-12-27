(* Synthetic checks for Ibit_admit: block bounds, first-eligible admission without
   replacement, the strict close guard, the overlap diagnostic, universe validation, DST and causal
   prefix invariance. No real data: every timestamp is constructed here. *)

open Ibit_admit
module H = Hl_flow_shock

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let day y m d = H.days_of_civil y m d

(* UTC ms of an ET wall time on a session day. *)
let at d hh mm ss ms =
  session_open_ms d + (((((hh * 60) + mm - 570) * 60) + ss) * 1000) + ms
;;

let up cid t = { cid; decision_ms = t; sign = Up }
let down cid t = { cid; decision_ms = t; sign = Down }
let mon = day 2026 6 22
let tue = day 2026 6 23

let get = function
  | Ok x -> x
  | Error _ -> failwith "unexpected error"
;;

let u2 = get (universe [ mon; tue ])
let run confs = get (admit u2 confs)
let cids r = List.map (fun a -> a.conf.cid) r.admitted
let refusal_of r cid = List.assoc_opt cid (List.map (fun (c, x) -> c.cid, x) r.refused)

(* Reference mutant: a block keeps its last eligible buy (retrospective replacement). *)
let replacing confs =
  let tbl = Hashtbl.create 8 in
  List.iter
    (fun c ->
       match c.sign, block_of c.decision_ms with
       | Up, Some b -> Hashtbl.replace tbl (H.et_day c.decision_ms, b) c.cid
       | _ -> ())
    confs;
  List.sort compare (Hashtbl.fold (fun _ v acc -> v :: acc) tbl [])
;;

let test_constants () =
  check "137 registered sessions" (expected_sessions = 137);
  check "274 maximum admissions" (max_admissions = 274);
  check "horizon is decision + 5 s + 12 min" (horizon_latency_ms + horizon_ms = 725_000)
;;

let test_blocks () =
  let b t = block_of t in
  check "09:34:59.999 outside" (b (at mon 9 34 59 999) = None);
  check "09:35:00.000 AM" (b (at mon 9 35 0 0) = Some Am);
  check "12:39:59.999 AM" (b (at mon 12 39 59 999) = Some Am);
  check "12:40:00.000 PM" (b (at mon 12 40 0 0) = Some Pm);
  check "15:44:59.999 PM" (b (at mon 15 44 59 999) = Some Pm);
  check "15:45:00.000 outside" (b (at mon 15 45 0 0) = None);
  check
    "EDT session opens 13:30Z"
    (session_open_ms mon = (mon * 86_400_000) + (13 * 3_600_000) + (30 * 60_000));
  check
    "EDT session closes 20:00Z"
    (session_close_ms mon = (mon * 86_400_000) + (20 * 3_600_000))
;;

let test_dst () =
  let fri_est = day 2026 3 6
  and mon_edt = day 2026 3 9 in
  check
    "EST session opens 14:30Z"
    (session_open_ms fri_est = (fri_est * 86_400_000) + (14 * 3_600_000) + (30 * 60_000));
  check
    "EDT session opens 13:30Z after the March switch"
    (session_open_ms mon_edt = (mon_edt * 86_400_000) + (13 * 3_600_000) + (30 * 60_000));
  let z d = (d * 86_400_000) + (14 * 3_600_000) in
  check "14:00Z is 09:00 EST: outside blocks" (block_of (z fri_est) = None);
  check "14:00Z is 10:00 EDT: AM" (block_of (z mon_edt) = Some Am);
  let u = get (universe [ fri_est; mon_edt ]) in
  let r = get (admit u [ up 1 (z fri_est); up 2 (z mon_edt) ]) in
  check "DST: only the EDT 10:00 buy is admitted" (cids r = [ 2 ]);
  check "DST: EST 09:00 refused outside blocks" (refusal_of r 1 = Some Outside_blocks)
;;

let test_first_eligible () =
  let confs =
    [ up 1 (at mon 9 40 0 0)
    ; up 2 (at mon 10 30 0 0)
    ; up 3 (at mon 11 30 0 0)
    ; up 4 (at mon 13 0 0 0)
    ; up 5 (at mon 14 0 0 0)
    ]
  in
  let r = run confs in
  check "first eligible buy per block admitted" (cids r = [ 1; 4 ]);
  check "later AM buy refused as block_filled" (refusal_of r 2 = Some Block_filled);
  check "later PM buy refused as block_filled" (refusal_of r 5 = Some Block_filled);
  check "removed by cap counts block_filled" (r.removed_by_cap = 3);
  check "block_filled is removal by cap" (removed_by_cap Block_filled);
  check
    "mutant: replacement keeps the last buy, so this test would catch it"
    (replacing confs = [ 3; 5 ] && replacing confs <> cids r);
  check
    "admission offsets from block start"
    (List.map (fun a -> a.offset_ms) r.admitted = [ 5 * 60_000; 20 * 60_000 ]);
  check "buys in mask" (r.buys_in_mask = 5);
  check
    "no AM-to-PM transfer: empty AM leaves PM alone"
    (cids (run [ up 9 (at mon 13 0 0 0) ]) = [ 9 ])
;;

let test_signs () =
  let r = run [ down 1 (at mon 9 40 0 0); up 2 (at mon 10 0 0 0) ] in
  check "down confirmation never admitted" (refusal_of r 1 = Some Not_buy);
  check "down does not consume the block" (cids r = [ 2 ]);
  check "down is not in the buy mask" (r.buys_in_mask = 1)
;;

let test_close () =
  let close = session_close_ms mon in
  let d_eq = close - 725_000 in
  check "exit exactly at close refused" (not (fits_before_close ~close_ms:close d_eq));
  check "exit 1 ms before close fits" (fits_before_close ~close_ms:close (d_eq - 1));
  check "exit after close refused" (not (fits_before_close ~close_ms:close (d_eq + 1)));
  let last = at mon 15 44 59 999 in
  let r = run [ up 1 last ] in
  check "latest PM instant fits a full session" (cids r = [ 1 ]);
  (* Half-day: the same guard against a 13:00 close refuses a 12:50 decision. *)
  let half = at mon 13 0 0 0 in
  check
    "12:48 decision against a 13:00 close refused"
    (not (fits_before_close ~close_ms:half (at mon 12 48 0 0)));
  check
    "12:47:54.999 decision against a 13:00 close fits"
    (fits_before_close ~close_ms:half (at mon 12 47 54 999));
  (* PR 43 finding: [d + span] wrapped negative near [max_int] and passed. *)
  check
    "decision near max_int refused"
    (not (fits_before_close ~close_ms:close (max_int - 1000)));
  check "max_int decision refused" (not (fits_before_close ~close_ms:close max_int));
  check "max_int close admits a real decision" (fits_before_close ~close_ms:max_int d_eq);
  check "min_int close refuses" (not (fits_before_close ~close_ms:min_int d_eq));
  check
    "close near min_int refuses min_int"
    (not (fits_before_close ~close_ms:(min_int + 10) min_int))
;;

let test_overlap () =
  let am = at mon 12 39 0 0 in
  let edge = am + 725_000 in
  let pair o = o.earlier.cid, o.later.cid in
  (* Section 5 registers no overlap rule: the PM buy at the AM latest exit is admitted
     and only reported. *)
  let r = run [ up 1 am; up 2 edge; up 3 (edge + 1) ] in
  check "PM decision at the AM latest exit admitted" (cids r = [ 1; 2 ]);
  check "overlap at the latest exit reported" (List.map pair r.overlaps = [ 1, 2 ]);
  check "later PM buy is block_filled" (refusal_of r 3 = Some Block_filled);
  check "overlap is not a refusal kind" (List.length r.refusal_counts = 5);
  let r = run [ up 1 am; up 3 (edge + 1) ] in
  check "PM decision 1 ms after the latest exit admitted" (cids r = [ 1; 3 ]);
  check "no overlap 1 ms after the latest exit" (r.overlaps = []);
  let r = run [ up 1 (at mon 9 40 0 0); up 2 (at mon 12 50 0 0) ] in
  check "separated admissions report no overlap" (r.overlaps = [])
;;

let test_universe () =
  let sat = day 2026 6 27
  and memorial = day 2026 5 25
  and nov = day 2026 11 2 in
  (match universe [ mon; mon; sat; memorial; nov ] with
   | Ok _ -> check "invalid universe rejected" false
   | Error es ->
     check "duplicate session reported" (List.mem (Duplicate_session mon) es);
     check "weekend reported" (List.mem (Not_weekday sat) es);
     check "closure reported" (List.mem (Exchange_closed memorial) es);
     check "embargoed session reported" (List.mem (Embargoed_session nov) es));
  (match registered_universe [ mon; tue ] with
   | Error [ Wrong_session_count { expected = 137; got = 2 } ] ->
     check "registered universe needs 137" true
   | _ -> check "registered universe needs 137" false);
  let r = run [ up 1 (at (day 2026 6 24) 10 0 0 0) ] in
  check "weekday outside universe refused" (refusal_of r 1 = Some Outside_universe);
  check "per-session zeros kept" (r.per_session = [ mon, 0; tue, 0 ]);
  check "zero-event sessions" (r.zero_event_sessions = 2)
;;

let weekdays_from start n =
  let rec go d acc k =
    if k = 0
    then List.rev acc
    else (
      let wd = H.weekday d in
      if wd = 0 || wd = 6 || List.mem d H.nyse_2026_closed
      then go (d + 1) acc k
      else go (d + 1) (d :: acc) (k - 1))
  in
  go start [] n
;;

let test_cap () =
  let days = weekdays_from (day 2026 4 6) 137 in
  let u = get (registered_universe days) in
  let confs =
    List.concat_map
      (fun d ->
         [ up (d * 10) (at d 9 35 0 0)
         ; up ((d * 10) + 1) (at d 11 0 0 0)
         ; up ((d * 10) + 2) (at d 13 0 0 0)
         ; up ((d * 10) + 3) (at d 15 0 0 0)
         ])
      days
  in
  let r = get (admit u confs) in
  check "137 sessions accepted as registered" (List.length (sessions u) = 137);
  check "admissions reach but never exceed 274" (List.length r.admitted = max_admissions);
  check "at most two per session" (List.for_all (fun (_, n) -> n <= 2) r.per_session);
  check "274 later buys removed by cap" (r.removed_by_cap = 274)
;;

let test_input () =
  (match admit u2 [ up 1 (at mon 10 0 0 0); up 2 (at mon 9 50 0 0) ] with
   | Error (Unsorted 2) -> check "unsorted input rejected, not reordered" true
   | _ -> check "unsorted input rejected, not reordered" false);
  let t = at mon 10 0 0 0 in
  check "equal times keep input order" (cids (run [ up 7 t; up 8 t ]) = [ 7 ]);
  match admit u2 [ up 1 H.embargo_ms ] with
  | Error (Embargoed_decision 1) -> check "embargoed decision rejected" true
  | _ -> check "embargoed decision rejected" false
;;

let test_inventory () =
  check
    "2026-06-15 fast, 06-16 slow"
    (era_of_date (day 2026 6 15) = Some Fast && era_of_date (day 2026 6 16) = Some Slow);
  check
    "2026-04-02 and 2026-11-01 outside"
    (era_of_date (day 2026 4 2) = None && era_of_date (day 2026 11 1) = None);
  check
    "Monday-start weeks"
    (week_of_date mon = week_of_date (mon + 6)
     && week_of_date (mon + 7) = week_of_date mon + 1);
  let candidates =
    weekdays_from (day 2026 4 1) 200 |> List.filter (fun d -> d < day 2026 11 1)
  in
  let all = List.init 220 (fun i -> day 2026 4 1 + i) in
  (* Synthetic gaps: one whole slow week of books plus four scattered slow book days. *)
  let gap_week = List.init 5 (fun i -> day 2026 8 10 + i) in
  let scattered = [ day 2026 7 7; day 2026 8 25; day 2026 9 15; day 2026 10 6 ] in
  let book_days = List.filter (fun d -> not (List.mem d (gap_week @ scattered))) all in
  let inv = intersect ~fill_days:all ~book_days ~candidates in
  check "synthetic inventory: 137 dates" (List.length inv.dates = 137);
  check "synthetic inventory: 50 fast, 87 slow" (inv.fast = 50 && inv.slow = 87);
  check "synthetic inventory: 29 weeks" (inv.weeks = 29);
  check
    "incomplete book days reported"
    (List.assoc_opt (day 2026 8 10) inv.dropped = Some "incomplete_book_day");
  check
    "pre-interval candidates reported"
    (List.assoc_opt (day 2026 4 1) inv.dropped = Some "outside_archival_interval");
  (* The same counts on other dates are not the registered sessions. *)
  check
    "137/50/87/29 on other dates refused"
    (match registered_inventory inv with
     | Error (`Inventory [ Session_identity { missing; extra } ]) ->
       List.mem (day 2026 8 25) missing && List.mem (day 2026 7 13) extra
     | _ -> false);
  let no_books =
    [ 7, 8; 7, 12; 7, 13; 7, 14; 7, 15; 7, 16; 7, 17; 7, 11; 8, 24; 9, 4; 9, 13; 9, 17 ]
    |> List.map (fun (m, d) -> day 2026 m d)
  in
  let real =
    intersect
      ~fill_days:all
      ~book_days:(List.filter (fun d -> not (List.mem d no_books)) all)
      ~candidates
  in
  check
    "registered session identities accepted"
    (real.dates = registered_dates && Result.is_ok (registered_inventory real));
  let fill_days = List.filter (fun d -> d <> day 2026 6 1) all in
  let short = intersect ~fill_days ~book_days ~candidates in
  check
    "missing fill day dropped, not inferred"
    (List.assoc_opt (day 2026 6 1) short.dropped = Some "incomplete_fill_day");
  match registered_inventory short with
  | Error (`Inventory es) ->
    check
      "136 dates / 49 fast refused"
      (List.mem (Inventory_mismatch { field = "dates"; expected = 137; got = 136 }) es
       && List.mem (Inventory_mismatch { field = "fast"; expected = 50; got = 49 }) es)
  | _ -> check "136 dates / 49 fast refused" false
;;

(* Causality: appending or changing later confirmations never changes an earlier fate. *)
let test_prefix () =
  let rs = Random.State.make [| 20261216 |] in
  let ok = ref true in
  for _ = 1 to 200 do
    let n = 1 + Random.State.int rs 12 in
    let ts =
      List.sort
        compare
        (List.init n (fun _ ->
           let d = if Random.State.bool rs then mon else tue in
           at d 9 30 0 0 + Random.State.int rs (7 * 3_600_000)))
    in
    let confs =
      List.mapi (fun i t -> if Random.State.int rs 4 = 0 then down i t else up i t) ts
    in
    let full = run confs in
    let k = Random.State.int rs (n + 1) in
    let prefix = List.filteri (fun i _ -> i < k) confs in
    let pre = run prefix in
    let mutated =
      prefix
      @ List.map (fun c -> { c with sign = Up }) (List.filteri (fun i _ -> i >= k) confs)
    in
    let mut = run mutated in
    let keep r = List.filter (fun c -> c < k) (cids r) in
    if keep full <> cids pre || keep mut <> cids pre then ok := false
  done;
  check "future confirmations never change earlier admissions" !ok
;;

let () =
  test_constants ();
  test_blocks ();
  test_dst ();
  test_first_eligible ();
  test_signs ();
  test_close ();
  test_overlap ();
  test_universe ();
  test_cap ();
  test_input ();
  test_prefix ();
  test_inventory ();
  if !failures > 0
  then (
    Printf.printf "%d FAIL\n" !failures;
    exit 1)
  else print_endline "all ibit_admit checks passed"
;;

(* Hand-made tables and planted worlds for F3_flow. Synthetic only. *)

module C = F3_flow
module S = F3_flow_sim

let failures = ref 0

let check name ok =
  if not ok
  then (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let near ?(tol = 1e-9) a b = Float.abs (a -. b) <= tol
let day s = Result.get_ok (C.day_of_string s)
let refuses text = Result.is_error (C.read text)
let compare_rows ?checks rows = Result.get_ok (C.compare_rows ?checks C.provisional rows)

let measures (r : C.report) =
  match r.outcome with
  | C.Too_little m | Judged (m, _, _) -> m
  | Held _ -> failwith "held"
;;

let world name = List.find (fun (w : S.world) -> w.name = name) S.worlds

let rows ?(funds = 5) ?(seed = 1) ?(sessions = 120) w =
  (S.run ~funds ~seed ~sessions w).rows
;;

(* {2 Dates and text} *)

let () =
  check "epoch" (day "1970-01-01" = 0 && C.string_of_day 0 = "1970-01-01");
  check "leap" (day "2024-03-01" - day "2024-02-28" = 2);
  check "century" (C.string_of_day (day "2000-02-29" + 1) = "2000-03-01");
  List.iter
    (fun s -> check ("bad date " ^ s) (Result.is_error (C.day_of_string s)))
    [ "2025-02-29"
    ; "2025-13-01"
    ; "2025-1-01"
    ; "20250101"
    ; "2025-01-32"
    ; ""
    ; "2025-01-+1"
    ];
  check "t" (near ~tol:4e-3 (C.t95 4) 2.1318 && near ~tol:1e-3 (C.t95 9) 1.8331);
  check "t 29" (near ~tol:1e-4 (C.t95 29) 1.6991)
;;

let () =
  let rs = rows (world "two-way") in
  let text = C.to_text rs in
  check "round trip" (C.read text = Ok rs);
  let one
        ?(date = "2025-06-02")
        ?(known = "2025-06-03")
        ?(shares = "1000000")
        ?(signed = "10")
        ()
    =
    C.header
    ^ "\n"
    ^ String.concat
        "\t"
        [ date; "XXXL"; "2"; shares; known; "1"; "0"; "20"; "20"; "0.01"; "100"; signed ]
    ^ "\n"
  in
  check "plain row" (Result.is_ok (C.read (one ())));
  check
    "gap"
    (match C.read (one ~shares:"" ()) with
     | Ok [ r ] -> r.shares = None
     | _ -> false);
  let at d = one ~date:d ~known:d () in
  check "last day before the window" (Result.is_ok (C.read (at "2026-10-31")));
  check "first day of the window" (refuses (at "2026-11-01"));
  check "last day of the window" (refuses (at "2027-01-30"));
  check "first day after the window" (Result.is_ok (C.read (at "2027-01-31")));
  check
    "published inside the window"
    (refuses (one ~date:"2026-10-30" ~known:"2026-11-02" ()));
  check "published before its session" (refuses (one ~known:"2025-06-01" ()));
  check "signed above volume" (refuses (one ~signed:"-101" ()));
  List.iter
    (fun s -> check ("number " ^ s) (refuses (one ~shares:s ())))
    [ "nan"; "inf"; "0x10"; "1_000"; "0"; "-5"; " 5" ];
  check "header" (refuses ("date\n" ^ text));
  check "short row" (refuses (C.header ^ "\n2025-06-02\tXXXL\n"));
  (* The same guard protects callers that skip the text. *)
  let inside = List.map (fun (r : C.row) -> { r with known = day "2026-11-02" }) rs in
  check "window, typed rows" (Result.is_error (C.compare_rows C.provisional inside))
;;

(* {2 Arithmetic, against the planted truth} *)

let () =
  let r = S.run ~funds:5 ~seed:3 ~sessions:120 (world "two-way") in
  let m = measures (compare_rows r.rows) in
  let judged =
    List.concat (List.init 60 (fun i -> Array.to_list r.true_change.(60 + i)))
  in
  let count f = List.length (List.filter f judged) in
  check "rows" (m.rows = 300 && m.lag = 0);
  check "creations" (m.creations = count (fun c -> c > 0.));
  check "redemptions" (m.redemptions = count (fun c -> c < 0.));
  let table = Hashtbl.create 1000 in
  List.iter (fun (q : C.row) -> Hashtbl.replace table (q.ticker, q.date) q) r.rows;
  let dates =
    Array.of_list (List.sort_uniq compare (List.map (fun (q : C.row) -> q.date) r.rows))
  in
  let funds = List.sort_uniq compare (List.map (fun (q : C.row) -> q.ticker) r.rows) in
  let removed = ref 0.
  and total = ref 0.
  and up = ref (0, 0)
  and down = ref (0, 0)
  and box = ref 0
  and pairs = ref [] in
  for i = 60 to 119 do
    List.iter
      (fun f ->
         let now : C.row = Hashtbl.find table (f, dates.(i))
         and prior : C.row = Hashtbl.find table (f, dates.(i - 1)) in
         let s0 = Option.get prior.shares in
         let c = (Option.get now.shares -. s0) /. s0
         and x = now.signed /. s0 in
         removed := !removed +. ((c -. x) ** 2.);
         total := !total +. (c *. c);
         pairs := (dates.(i), c, x) :: !pairs;
         if Float.abs (c -. x) <= 0.01 then incr box;
         let tally side right =
           let k, n = !side in
           side := (if right then k + 1 else k), n + 1
         in
         if c > 0. then tally up (x > 0.) else if c < 0. then tally down (x < 0.))
      funds
  done;
  let rate (k, n) = float_of_int k /. float_of_int n in
  check "skill" (near m.skill.estimate (1. -. (!removed /. !total)));
  check "sign" (near (Option.get m.sign).estimate ((rate !up +. rate !down) /. 2.));
  check "box" (near m.within_proxy (float_of_int !box /. 300.));
  (* The bound again: residuals summed by Monday-start week. *)
  let monday = day "2024-01-01" in
  let theta = 1. -. (!removed /. !total) in
  let weeks =
    List.init 12 (fun k ->
      let from = monday + (7 * (12 + k)) in
      List.fold_left
        (fun a (d, c, x) ->
           if d >= from && d < from + 7
           then a +. (((1. -. theta) *. c *. c) -. ((c -. x) ** 2.))
           else a)
        0.
        !pairs)
  in
  let se =
    sqrt (List.fold_left (fun a v -> a +. (v *. v)) 0. weeks *. 12. /. 11.) /. !total
  in
  check "twelve judged weeks" (m.weeks = 12);
  check "upper bound" (near m.skill.upper (theta +. (C.t95 11 *. se)));
  check "lower bound" (near m.skill.lower (theta -. (C.t95 11 *. se)))
;;

(* An exact linear law is recovered, and the proxy adds what the law says. *)
let () =
  let rs = rows ~sessions:160 (world "market making") in
  let last = Hashtbl.create 8 in
  let planted =
    List.map
      (fun (r : C.row) ->
         let shares =
           match Hashtbl.find_opt last r.ticker with
           | None -> 1e9
           | Some s -> s *. (1. +. (0.25 *. r.signed /. r.volume *. 0.1))
         in
         let before = Option.value (Hashtbl.find_opt last r.ticker) ~default:shares in
         Hashtbl.replace last r.ticker shares;
         let volume = 0.2 *. before in
         { r with
           shares = Some shares
         ; volume
         ; signed = r.signed /. r.volume *. 0.1 *. before
         })
      rs
  in
  let m = measures (compare_rows planted) in
  check "scale" (near ~tol:1e-9 m.scale 0.25);
  check "gain of an exact law" (m.gain.estimate > 0.999999);
  check "face value of a quarter law" (near ~tol:1e-6 m.skill.estimate (1. -. 9.))
;;

(* {2 Faults} *)

let faults rs =
  match (compare_rows rs).outcome with
  | C.Held fs ->
    List.sort_uniq
      compare
      (List.map (fun f -> List.hd (String.split_on_char ' ' (C.fault_name f))) fs)
  | _ -> []
;;

(* Re-express one fund in new shares from session [from] on. *)
let split_from ?(declare = true) ratio from fund rs =
  List.map
    (fun (r : C.row) ->
       if r.ticker <> fund || r.date < from
       then r
       else
         { r with
           shares = Option.map (fun s -> s *. ratio) r.shares
         ; volume = r.volume *. ratio
         ; signed = r.signed *. ratio
         ; nav = r.nav /. ratio
         ; nav_base = r.nav_base /. ratio
         ; split = (if declare && r.date = from then ratio else r.split)
         })
    rs
;;

let () =
  let rs = rows (world "two-way") in
  let mid = (List.nth rs (List.length rs * 3 / 4)).date in
  let plain = measures (compare_rows rs) in
  List.iter
    (fun ratio ->
       let name = Printf.sprintf "split %g" ratio in
       let m = measures (compare_rows (split_from ratio mid "NVDL" rs)) in
       check (name ^ " declared") (near ~tol:1e-9 m.skill.estimate plain.skill.estimate);
       check
         (name ^ " declared, gain")
         (near ~tol:1e-6 m.gain.estimate plain.gain.estimate);
       check
         (name ^ " hidden")
         (List.mem
            "split_mismatch"
            (faults (split_from ~declare:false ratio mid "NVDL" rs))))
    [ 2.; 0.1; 1.5; 20. ];
  check "clean" (faults rs = []);
  check "old NAV" (List.mem "base_mismatch" (faults (rows (world "old NAV"))));
  check
    "hidden splits"
    (List.mem "split_mismatch" (faults (rows (world "hidden splits"))));
  let repeated =
    let last = Hashtbl.create 8 in
    List.map
      (fun (r : C.row) ->
         let nav = if r.date = mid then Hashtbl.find last r.ticker else r.nav in
         Hashtbl.replace last r.ticker r.nav;
         { r with nav })
      rs
  in
  check "repeated NAV" (List.mem "repeated_nav" (faults repeated));
  let changed =
    List.map
      (fun (r : C.row) -> if r.date >= mid then { r with lev = r.lev /. 2. } else r)
      rs
  in
  check "changed leverage" (List.mem "changed_leverage" (faults changed));
  (* A distribution lowers the base the proxy must start from. *)
  let paid declare =
    List.map
      (fun (r : C.row) ->
         if r.date = mid
         then
           { r with
             nav_base = r.nav_base -. 0.5
           ; distribution = (if declare then 0.5 else 0.)
           ; nav = r.nav *. (r.nav_base -. 0.5) /. r.nav_base
           }
         else r)
      rs
  in
  let on_day rs = List.filter (fun (r : C.row) -> r.date <= mid) rs in
  check "distribution declared" (faults (on_day (paid true)) = []);
  check "distribution hidden" (faults (on_day (paid false)) = [ "base_mismatch" ])
;;

(* {2 What must not matter, and what must} *)

let () =
  let rs = rows (world "two-way") in
  let base = compare_rows rs in
  check "row order" (compare_rows (List.rev rs) = base);
  let r = List.nth rs 200 in
  let draft =
    { r with shares = Option.map (fun s -> s *. 3.) r.shares; known = r.date }
  in
  let revised = compare_rows (draft :: rs) in
  check "an earlier version is replaced" (measures revised = measures base);
  check "and counted" (revised.revisions = 1 && base.revisions = 0);
  check
    "two versions at once"
    (Result.is_error
       (C.compare_rows C.provisional ({ draft with known = r.known } :: rs)));
  let gap =
    compare_rows (List.map (fun q -> if q == r then { q with C.shares = None } else q) rs)
  in
  check "a gap costs two fund-days" (gap.gaps = 2);
  (* Nothing judged reaches the fit. *)
  let half = (List.nth rs (List.length rs / 2)).date in
  let altered =
    List.map
      (fun (q : C.row) ->
         if q.date >= half then { q with signed = -0.3 *. q.signed } else q)
      rs
  in
  let a = measures (compare_rows altered)
  and b = measures base in
  check "scale from the first half only" (a.scale = b.scale && a.lag = b.lag);
  check "judged half matters" (a.skill <> b.skill);
  (* With counts dated late, the first judged count belongs to the last fitted
     trading day and must stay out of the fit. *)
  let late = rows (world "next-day date") in
  let half = (List.nth late (List.length late / 2)).date in
  let jumped =
    List.map
      (fun (q : C.row) ->
         if q.date >= half
         then { q with shares = Option.map (fun s -> s *. 1.3) q.shares }
         else q)
      late
  in
  check
    "the lag does not leak"
    ((measures (compare_rows jumped)).scale = (measures (compare_rows late)).scale);
  (* Creations never feed the proxy. *)
  let w = world "two-way" in
  let ratio rows =
    let last = Hashtbl.create 8 in
    List.filter_map
      (fun (q : C.row) ->
         let before = Hashtbl.find_opt last q.ticker in
         Hashtbl.replace last q.ticker (Option.get q.shares);
         Option.map (fun s -> q.signed /. s) before)
      rows
  in
  check
    "proxy blind to creations"
    (List.for_all2
       (near ~tol:1e-9)
       (ratio (rows w))
       (ratio (rows { w with passed_on = 0.; unrelated = 0.03 })))
;;

(* {2 Planted worlds} *)

let verdict ?seed ?(sessions = 240) name =
  C.outcome_name (compare_rows (rows ~funds:6 ?seed ~sessions (world name))).outcome
;;

let () =
  let starts p s =
    String.length s >= String.length p && String.sub s 0 (String.length p) = p
  in
  check "one-way survives" (starts "SURVIVES" (verdict "one-way"));
  List.iter
    (fun n -> check (n ^ " rejected") (starts "REJECT" (verdict n)))
    [ "slow creation"; "partly netted"; "secondary only"; "market making"; "slow moods" ];
  let sided = rows (world "one-way") in
  let flipped = List.map (fun (r : C.row) -> { r with signed = -.r.signed }) sided in
  check
    "the opposite sign is worse than nothing"
    (match (compare_rows flipped).outcome with
     | Judged (m, Worse_than_no_flow, _) -> (Option.get m.sign).upper < 0.5
     | _ -> false);
  let silent = List.map (fun (r : C.row) -> { r with signed = 0. }) sided in
  check
    "a silent proxy equals no flow"
    (match (compare_rows silent).outcome with
     | Judged (m, Size_not_shown, None_worth_using) -> m.skill.estimate = 0.
     | _ -> false);
  let m = measures (compare_rows (rows (world "next-day date"))) in
  check "late dating found" (m.lag = 1 && (Option.get m.sign).lower > 0.7);
  check
    "a short file decides nothing"
    (starts "INCONCLUSIVE" (verdict ~sessions:60 "market making"));
  (* False survivals with unrelated creations. *)
  let survived =
    List.concat_map
      (fun n -> List.init 30 (fun i -> verdict ~seed:(i + 10) ~sessions:120 n))
      [ "secondary only"; "slow moods" ]
    |> List.filter (starts "SURVIVES")
  in
  check "no false survival" (survived = []);
  (* A bound that includes the line decides nothing. *)
  let seen =
    List.init 40 (fun i -> compare_rows (rows ~funds:3 ~seed:(i + 1) (world "two-way")))
    @ List.init 20 (fun i -> compare_rows (rows ~funds:3 ~seed:(i + 1) (world "chasing")))
  in
  let unsure f =
    List.exists
      (fun (r : C.report) ->
         match r.outcome with
         | Judged (m, a, b) -> f m a b
         | _ -> false)
      seen
  in
  check
    "a point below zero is not a rejection"
    (unsure (fun m a _ ->
       m.skill.estimate < 0. && m.skill.upper > 0. && a = Size_not_shown));
  check
    "little gain is not no gain"
    (unsure (fun m _ b ->
       m.gain.lower < 0. && m.gain.upper > 0.1 && b = Information_not_shown))
;;

(* A growing fund: always answering "creation" is right most days and must not
   pass as reading the direction. *)
let () =
  let grown ?(side = 1.) every =
    let last = Hashtbl.create 8
    and n = ref 0 in
    List.map
      (fun (r : C.row) ->
         let before = Option.value (Hashtbl.find_opt last r.ticker) ~default:1e9 in
         incr n;
         let c = side *. if !n mod every = 0 then -0.01 else 0.01 in
         let shares = before *. (1. +. c) in
         Hashtbl.replace last r.ticker shares;
         { r with shares = Some shares; volume = before; signed = side *. 0.01 *. before })
      (rows ~sessions:240 (world "two-way"))
  in
  check
    "always answering creation shows no direction"
    (match (compare_rows (grown 9)).outcome with
     | Judged (m, Size_not_shown, _) -> m.skill.lower > 0.
     | _ -> false);
  check
    "eleven redemptions are too few"
    (match (compare_rows (grown 53)).outcome with
     | Too_little m -> m.redemptions < 20 && m.redemptions > 0
     | _ -> false);
  check
    "eleven creations are too few"
    (match (compare_rows (grown ~side:(-1.) 53)).outcome with
     | Too_little m -> m.creations < 20 && m.creations > 0
     | _ -> false)
;;

let () =
  let whole name = S.run ~seed:1 ~sessions:120 (world name) in
  let clean = whole "one-way" in
  let b = S.books clean in
  check "every book decided" (b.decided = 120);
  check "a true flow gives the true book" (b.proxy_right * 10 > b.proxy_differs * 9);
  let exact = List.map (fun (l : S.late) -> { l with proxied = l.flow }) in
  let b = S.books { clean with late = Array.map exact clean.late } in
  check "the flow itself is always right" (b.proxy_right = b.proxy_differs);
  let blind = whole "blind late" in
  check
    "a daily pass says nothing of the last minutes"
    (match (compare_rows blind.rows).outcome with
     | Judged (_, Better_than_no_flow, Some_information) -> S.late_skill blind < -1.
     | _ -> false)
;;

(* The desktop review's three worlds: one late proxy, equally good in each, and
   three daily verdicts that depend only on the rest of the day. *)
let () =
  let starts p s =
    String.length s >= String.length p && String.sub s 0 (String.length p) = p
  in
  let bare (d : S.split_day) =
    List.map (fun (r : C.row) -> { r with signed = 0. }) d.day_rows
  in
  for seed = 1 to 10 do
    let world outside = S.split_day ~seed ~sessions:120 outside in
    let silent = world S.Silent in
    let name what = Printf.sprintf "%s, seed %d" what seed in
    check (name "the late proxy is good") (silent.late_removed > 0.94);
    List.iter
      (fun (what, outside, verdict) ->
         let d = world outside in
         check (name (what ^ ": same late window")) (d.late_removed = silent.late_removed);
         check (name (what ^ ": only signed volume differs")) (bare d = bare silent);
         check
           (name (what ^ ": " ^ verdict))
           (starts verdict (C.outcome_name (compare_rows d.day_rows).outcome)))
      [ "silent", S.Silent, "SURVIVES the daily"
      ; "noise", Noise 0.15, "REJECT the daily"
      ; "opposing", Opposing 0.03, "REJECT the daily"
      ]
  done;
  (* No verdict is printed or saved without its scope, and each names the day. *)
  let has text part =
    let n = String.length part in
    let rec go i =
      i + n <= String.length text && (String.sub text i n = part || go (i + 1))
    in
    go 0
  in
  List.iter
    (fun outside ->
       let r = compare_rows (S.split_day ~seed:1 ~sessions:120 outside).day_rows in
       check "scope printed" (List.mem C.scope (C.render C.provisional r));
       check
         "scope saved"
         (has
            (Yojson.Safe.to_string (C.to_json C.provisional r))
            "not a result about 15:25");
       check "verdict names the day" (has (C.outcome_name r.outcome) "daily"))
    [ S.Silent; Noise 0.15; Opposing 0.03 ]
;;

let () = if !failures > 0 then exit 1 else print_endline "f3_flow: all checks pass"

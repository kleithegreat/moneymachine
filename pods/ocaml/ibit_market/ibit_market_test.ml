(* The synthetic market: determinism, formats, inventory, quote feeds, and short runs
   through the production handoff. A short run must HOLD on inventory and support by
   itself; each altered archive must raise its own machinery reason. *)

module Mk = Ibit_market
module H = Hl_flow_shock
module R = Ibit_replay
module A = Ibit_admit
module Hd = Ibit_handoff
module Q = Ibit_quotes

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let p = Mk.default
let date = H.days_of_civil

let options =
  { Hd.coin = "BTC"
  ; lag_ms = 0
  ; documented = []
  ; reuse = []
  ; candidates = Mk.candidates
  ; code = { Ibit_manifest.rev = String.make 40 '0'; target = ".#mmpods"; dirty = false }
  ; license = "synthetic-market"
  }
;;

let run src =
  match Hd.run options src with
  | Ok o -> o
  | Error e -> failwith (Hd.error_name e)
;;

let detail name (o : Hd.outcome) =
  match o.stage with
  | Hd.Ready_for_target_join -> None
  | Hd.Hold l ->
    List.find_opt (fun h -> Hd.hold_name h = name) l |> Option.map Hd.hold_detail
;;

let contains s sub =
  let n = String.length sub in
  let rec go i = i + n <= String.length s && (String.sub s i n = sub || go (i + 1)) in
  go 0
;;

let says name sub o =
  match detail name o with
  | Some d -> contains d sub
  | None -> false
;;

let num (o : Hd.outcome) path =
  let module U = Yojson.Safe.Util in
  U.to_int (List.fold_left (fun j k -> U.member k j) o.report path)
;;

let test_inventory () =
  let complete kind =
    List.filter (fun (f : R.file) -> f.kind = kind) Mk.files
    |> List.fold_left
         (fun m (f : R.file) ->
            let n = Option.value ~default:0 (List.assoc_opt f.date m) in
            (f.date, n + 1) :: List.remove_assoc f.date m)
         []
    |> List.filter_map (fun (d, n) -> if n = 24 then Some d else None)
    |> List.sort compare
  in
  let fill_days = complete R.Fills in
  let book_days = complete R.Books in
  check
    "212 fill days, 200 book days"
    (List.length fill_days = 212 && List.length book_days = 200);
  check
    "the registered inventory"
    (Result.is_ok
       (A.registered_inventory
          (A.intersect ~fill_days ~book_days ~candidates:Mk.candidates)));
  check "4,905 book hours" (List.length Mk.files = 5_088 + 4_905)
;;

let test_archive () =
  let a = Mk.archive p
  and b = Mk.archive p in
  let f kind hour = { R.kind; date = date 2026 7 21; hour } in
  let fills = a.read (f R.Fills 15) in
  let books = a.read (f R.Books 15) in
  (* Another day in between empties the cache. *)
  ignore (a.read { (f R.Fills 3) with date = date 2026 7 22 });
  check
    "a second read and a fresh source agree"
    (a.read (f R.Fills 15) = fills
     && b.read (f R.Books 15) = books
     && b.read (f R.Fills 15) = fills);
  check
    "another seed differs"
    ((Mk.archive { p with seed = 1 }).read (f R.Fills 15) <> fills);
  let lines s = List.filter (( <> ) "") (String.split_on_char '\n' s) in
  let hour_of t = t / 3_600_000 mod 24 in
  check
    "every fill line gives takers of its own hour, received later"
    (List.for_all
       (fun l ->
          match H.parse_fills_block ~coin:"BTC" l with
          | Ok [ H.Trade t ] ->
            hour_of t.event_ms = 15 && Option.get t.receipt_ms > t.event_ms
          | _ -> false)
       (lines fills));
  check
    "every book line is an eligible book"
    (List.for_all
       (fun l ->
          match H.parse_archive_book ~coin:"BTC" l with
          | Ok [ H.Book b ] -> H.book_valid b && hour_of b.bevent_ms = 15
          | _ -> false)
       (lines books));
  let m = Mk.metaorders p ~day:(date 2026 7 21) in
  check
    "metaorders differ and do not touch"
    (List.length m > 5
     && List.exists (fun (x : Mk.metaorder) -> x.buy) m
     && List.exists (fun (x : Mk.metaorder) -> not x.buy) m
     && fst
          (List.fold_left
             (fun (ok, last) (x : Mk.metaorder) -> ok && x.start_ms > last, x.end_ms)
             (true, 0)
             m));
  check "none on a weekend" (Mk.metaorders p ~day:(date 2026 7 25) = [])
;;

let test_quotes () =
  let day = date 2026 7 21 in
  let world n = List.find (fun (w : Mk.world) -> w.name = n) Mk.worlds in
  List.iter
    (fun (w : Mk.world) ->
       let qs = Mk.quotes p w ~day in
       check
         (w.name ^ " is a valid feed inside the session")
         (Result.is_ok (Q.feed qs)
          && List.length qs > 5_000
          && List.for_all
               (fun (e : Q.event) ->
                  e.event_ms >= A.session_open_ms day
                  && e.event_ms < A.session_close_ms day + 600_000)
               qs))
    Mk.worlds;
  check "no quotes off session" (Mk.quotes p (world "null") ~day:(date 2026 7 25) = []);
  let quotes n =
    List.filter_map
      (fun (e : Q.event) ->
         match e.kind with
         | Q.Quote q -> Some (e.event_ms, q)
         | _ -> None)
      (Mk.quotes p (world n) ~day)
  in
  let mid (q : Q.quote) = Ibit_cost.(micros q.bid + micros q.ask) in
  let null = quotes "null" in
  let first (l : Mk.metaorder list) =
    List.find (fun (m : Mk.metaorder) -> m.stays_thin) l
  in
  let m = first (Mk.metaorders p ~day) in
  check
    "worlds agree until the first thin metaorder's drift starts"
    (let before = List.filter (fun (t, _) -> t < m.end_ms + 10_000) in
     before (quotes "wrong_sign") = before (quotes "positive"));
  check
    "worlds share quote times and differ in price"
    (List.map fst null = List.map fst (quotes "positive")
     && List.exists2 (fun (_, a) (_, b) -> mid a <> mid b) null (quotes "positive"))
;;

let test_runs () =
  let d = date 2026 6 16 in
  let src = Mk.between d (d + 2) (Mk.archive p) in
  let o = run src in
  let again = run (Mk.between d (d + 2) (Mk.archive p)) in
  check "the same bytes out" (o.report = again.report);
  check
    "events emerge"
    (num o [ "replay"; "signals" ] > 0 && num o [ "matching"; "s_events" ] > 0);
  check "the witness finds nothing unexplained" (says "witness_hold" "unexplained=0" o);
  check "short of inventory" (says "inventory_mismatch" "dates expected 137 got 3" o);
  check "short of support" (says "support_hold" "few_admissions" o);
  check "the replay is valid" (detail "replay_invalid" o = None);
  (* The archive's last hours, next to the protected window. *)
  let last = date 2026 10 31 in
  let o = run (Mk.between last last (Mk.archive p)) in
  check
    "nothing reaches the protected window"
    (num o [ "replay"; "ingest"; "embargoed" ] = 0
     && detail "witness_outside_archive" o = None
     && detail "witness_rejected_lines" o = None);
  let file kind = { R.kind; date = d; hour = 15 } in
  let one fault = run (Mk.with_fault fault (Mk.between d d (Mk.archive p))) in
  let o = one (Mk.Missing_file (file R.Books)) in
  check "a missing hour drops its day" (num o [ "inventory"; "sessions" ] = 0);
  let o = one (Mk.Swapped_sides d) in
  check
    "swapped sides fail the witness"
    (detail "witness_hold" o <> None && not (says "witness_hold" "unexplained=0" o));
  let o = one (Mk.Protected_fill (file R.Fills)) in
  check
    "a protected time is refused by witness and replay"
    (says "witness_rejected_lines" "embargoed=1" o
     && num o [ "replay"; "ingest"; "embargoed" ] = 1
     && detail "replay_invalid" o <> None);
  let o = one (Mk.Conflicting_copy (file R.Fills)) in
  check
    "a conflicting copy invalidates replay and witness"
    (detail "replay_invalid" o <> None && not (says "witness_hold" "unexplained=0" o));
  let o = one (Mk.Truncated_line (file R.Fills)) in
  check
    "a cut line is refused by both"
    (says "witness_rejected_lines" "not_json=1" o && detail "replay_invalid" o <> None)
;;

let () =
  test_inventory ();
  test_archive ();
  test_quotes ();
  test_runs ();
  if !failures > 0
  then (
    Printf.printf "%d failures\n" !failures;
    exit 1)
;;

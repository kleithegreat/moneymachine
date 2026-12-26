(* The development reconciliation from raw synthetic archives, against an independent reading of the desktop's
   recorded recipe. Invented filings only. *)

open Support
module T = Thirteenf
module D = Thirteenf_data
module P = Thirteenf_pairs
module R = Thirteenf_reconcile
module V = Thirteenf_develop
module W = Thirteenf_world

let extract config =
  let dir = tmp_dir () in
  let paths = W.write ~zip:false (W.generate config) dir in
  let out = tmp_dir () in
  ignore (Thirteenf_extract.run ~receipts:(Filename.concat dir "receipts.tsv") ~out paths);
  out
;;

let small seed =
  { W.default with W.seed; families = 60; herds = 4; securities = 100; quarters = 3 }
;;

let spring = "2025-03-31"
let summer = "2025-06-30"

(* --- The desktop's recipe, read from its record (audit/context/2026-12-15-wave18-local.md) ---------------

   Original HR per CIK and period (earliest filing date then accession); prior must have filed earlier. Positive
   shares, SH, no option, sole discretion, no other manager. Current 20 to 300 qualifying rows, prior 1 to 1,000,
   summed by CUSIP, at least 15 continuing. Ratios against 0.9 and 1.1 times the median, strict. First daily
   cumulative breadth reaching 2 on days 1 to 42, scored against the next seven calendar days. Entries +1 and
   exits -1 unless continuing-only.

   Written from that paragraph on the raw TSVs, with floats and lists, sharing no code with the modules. *)

type recipe =
  { events : (string * int) list (* CUSIP, day *)
  ; decided : int
  ; adjusted : int
  ; raw : int
  ; ties : int
  }

let table path =
  match String.split_on_char '\n' (read_file path) with
  | [] -> []
  | h :: rows ->
    let h = String.split_on_char '\t' h in
    List.filter_map
      (fun l ->
         if l = "" then None else Some (List.combine h (String.split_on_char '\t' l)))
      rows
;;

let months =
  [ "JAN"; "FEB"; "MAR"; "APR"; "MAY"; "JUN"; "JUL"; "AUG"; "SEP"; "OCT"; "NOV"; "DEC" ]
;;

(* Days since 2024-01-01 of a DD-MON-YYYY date. *)
let day s =
  let d = int_of_string (String.sub s 0 2)
  and m = Option.get (List.find_index (( = ) (String.sub s 3 3)) months)
  and y = int_of_string (String.sub s 7 4) in
  let len y k =
    List.nth
      [ 31; (if y = 2024 then 29 else 28); 31; 30; 31; 30; 31; 31; 30; 31; 30; 31 ]
      k
  in
  ((y - 2024) * 365)
  + (if y > 2024 then 1 else 0)
  + List.fold_left (fun a k -> a + len y k) 0 (List.init m Fun.id)
  + d
;;

let recipe subs rows_of ~period ~prior ~com ~moves =
  let get = List.assoc in
  let originals p =
    List.filter
      (fun s ->
         get "PERIODOFREPORT" s = p
         && get "SUBMISSIONTYPE" s = "13F-HR"
         && get "ISAMENDMENT" s = "N")
      subs
    |> List.sort (fun a b ->
      compare
        (day (get "FILING_DATE" a), get "ACCESSION_NUMBER" a)
        (day (get "FILING_DATE" b), get "ACCESSION_NUMBER" b))
  in
  let first p cik = List.find_opt (fun s -> get "CIK" s = cik) (originals p) in
  let qualifying s =
    List.filter
      (fun h ->
         get "SSHPRNAMTTYPE" h = "SH"
         && get "PUTCALL" h = ""
         && get "INVESTMENTDISCRETION" h = "SOLE"
         && get "OTHERMANAGER" h = ""
         && float_of_string (get "SSHPRNAMT" h) > 0.
         && ((not com) || contains (get "TITLEOFCLASS" h) "COM"))
      (rows_of (get "ACCESSION_NUMBER" s))
  in
  let summed rows =
    let t = Hashtbl.create 64 in
    List.iter
      (fun h ->
         let c = get "CUSIP" h in
         Hashtbl.replace
           t
           c
           (float_of_string (get "SSHPRNAMT" h)
            +. Option.value (Hashtbl.find_opt t c) ~default:0.))
      rows;
    t
  in
  let end_ = day period in
  let ciks = List.sort_uniq compare (List.map (get "CIK") (originals period)) in
  let votes = ref [] in
  (* CUSIP, day, adjusted, raw *)
  List.iter
    (fun cik ->
       match first period cik, first prior cik with
       | Some cur, Some before
         when day (get "FILING_DATE" before) < day (get "FILING_DATE" cur) ->
         let q = qualifying cur
         and q0 = qualifying before in
         let n = List.length q
         and n0 = List.length q0 in
         if n >= 20 && n <= 300 && n0 >= 1 && n0 <= 1000
         then (
           let now = summed q
           and was = summed q0 in
           let ratios =
             Hashtbl.fold
               (fun c x l ->
                  match Hashtbl.find_opt was c with
                  | Some w -> (c, x /. w) :: l
                  | None -> l)
               now
               []
           in
           if List.length ratios >= 15
           then (
             let sorted = Array.of_list (List.sort compare (List.map snd ratios)) in
             let k = Array.length sorted in
             let median =
               if k mod 2 = 1
               then sorted.(k / 2)
               else (sorted.((k / 2) - 1) +. sorted.(k / 2)) /. 2.
             in
             let against m r =
               if r > 1.1 *. m then 1 else if r < 0.9 *. m then -1 else 0
             in
             let d = day (get "FILING_DATE" cur) - end_ in
             List.iter
               (fun (c, r) -> votes := (c, d, against median r, against 1. r) :: !votes)
               ratios;
             if moves
             then (
               Hashtbl.iter
                 (fun c _ ->
                    if not (Hashtbl.mem was c) then votes := (c, d, 1, 1) :: !votes)
                 now;
               Hashtbl.iter
                 (fun c _ ->
                    if not (Hashtbl.mem now c) then votes := (c, d, -1, -1) :: !votes)
                 was)))
       | _ -> ())
    ciks;
  let r = ref { events = []; decided = 0; adjusted = 0; raw = 0; ties = 0 } in
  List.iter
    (fun c ->
       let mine = List.filter (fun (c', _, _, _) -> c' = c) !votes in
       let through d pick =
         List.fold_left
           (fun a (_, d', x, y) -> if d' <= d then a + pick (x, y) else a)
           0
           mine
       in
       match
         List.find_opt (fun d -> abs (through d fst) >= 2) (List.init 42 (fun i -> i + 1))
       with
       | None -> ()
       | Some d ->
         let later =
           List.fold_left
             (fun a (_, d', x, _) -> if d' > d && d' <= d + 7 then a + x else a)
             0
             mine
         in
         let hit n = Bool.to_int (n * later > 0) in
         let raw = through d snd in
         r
         := { events = (c, d) :: !r.events
            ; decided = !r.decided + Bool.to_int (later <> 0)
            ; adjusted = !r.adjusted + hit (through d fst)
            ; raw = !r.raw + hit raw
            ; ties = !r.ties + Bool.to_int (later <> 0 && raw = 0)
            })
    (List.sort_uniq compare (List.map (fun (c, _, _, _) -> c) !votes));
  { !r with events = List.sort compare !r.events }
;;

let test_desktop_recipe () =
  let cases = ref 0
  and events = ref 0
  and bad = ref 0 in
  List.iter
    (fun seed ->
       let dir = extract (small seed) in
       let subs = table (Filename.concat dir "submissions.tsv") in
       let rows = Hashtbl.create 1024 in
       List.iter
         (fun h -> Hashtbl.add rows (List.assoc "ACCESSION_NUMBER" h) h)
         (table (Filename.concat dir "holdings.tsv"));
       let data = D.load dir ~periods:[ summer; spring; "2024-12-31" ] in
       List.iter
         (fun (period, prior, p, p0) ->
            let prepared =
              V.prepare data ~period ~prior ~issuers:V.Security ~families:None
            in
            List.iter
              (fun (name, com, moves) ->
                 incr cases;
                 let expected =
                   recipe subs (Hashtbl.find_all rows) ~period:p ~prior:p0 ~com ~moves
                 in
                 let r =
                   V.reconcile
                     ~isolate:false
                     prepared
                     [ name, Option.get (V.profile name) ]
                 in
                 let s = (List.hd r.steps).result in
                 let found =
                   match s.report.strata with
                   | [] -> { events = []; decided = 0; adjusted = 0; raw = 0; ties = 0 }
                   | x :: _ ->
                     { events =
                         List.sort
                           compare
                           (List.map
                              (fun (e : P.event) ->
                                 let y, m, d =
                                   Scanf.sscanf e.filing_day "%d-%d-%d" (fun y m d ->
                                     y, m, d)
                                 in
                                 ( e.issuer
                                 , day
                                     (Printf.sprintf
                                        "%02d-%s-%d"
                                        d
                                        (List.nth months (m - 1))
                                        y)
                                   - day p ))
                              s.events)
                     ; decided = x.positive + x.negative
                     ; adjusted = x.a.correct
                     ; raw = x.b.correct
                     ; ties = x.b.abstain
                     }
                 in
                 events := !events + List.length found.events;
                 if found <> expected
                 then (
                   incr bad;
                   Printf.eprintf
                     "seed %d %s %s: %d events, expected %d; decided %d, %d; adjusted \
                      %d, %d; raw %d, %d\n"
                     seed
                     period
                     name
                     (List.length found.events)
                     (List.length expected.events)
                     found.decided
                     expected.decided
                     found.adjusted
                     expected.adjusted
                     found.raw
                     expected.raw))
              [ "desktop_all", false, true
              ; "desktop_com", true, true
              ; "desktop_continuing", false, false
              ; "desktop_both", true, false
              ])
         [ summer, spring, "30-JUN-2025", "31-MAR-2025"
         ; spring, "2024-12-31", "31-MAR-2025", "31-DEC-2024"
         ])
    [ 1; 2; 3; 4 ];
  Printf.printf "     %d runs, %d decisions\n" !cases !events;
  expect
    "desktop: its four conventions equal an independent reading of its record"
    (!bad = 0 && !events > 1000)
;;

(* --- Rows of zero shares ------------------------------------------------------------------------------- *)

(* The same recipe where some filers list positions at zero shares: 290 such rows for one filing in nine, which
   passes 300 with them, and three in place of all but 18 rows for another, which needs them to reach 20. *)
let with_zero_rows dir =
  let path = Filename.concat dir "holdings.tsv" in
  let lines = List.filter (( <> ) "") (String.split_on_char '\n' (read_file path)) in
  let header, rows = List.hd lines, List.tl lines in
  let names = String.split_on_char '\t' header in
  let zero l i =
    String.concat
      "\t"
      (List.map2
         (fun n v ->
            match n with
            | "SSHPRNAMT" -> "0"
            | "CUSIP" -> Printf.sprintf "Z%08d" i
            | "SSHPRNAMTTYPE" -> "SH"
            | "PUTCALL" | "OTHERMANAGER" -> ""
            | "INVESTMENTDISCRETION" -> "SOLE"
            | "TITLEOFCLASS" -> "COM"
            | _ -> v)
         names
         (String.split_on_char '\t' l))
  in
  let accession l = String.sub l 0 (String.index l '\t') in
  let rec group k = function
    | [] -> []
    | l :: _ as rows ->
      let mine, rest = List.partition (fun x -> accession x = accession l) rows in
      let mine =
        match k mod 9 with
        | 0 -> mine @ List.init 290 (zero l)
        | 1 -> List.filteri (fun i _ -> i < 18) mine @ List.init 3 (zero l)
        | _ -> mine
      in
      mine @ group (k + 1) rest
  in
  write_file path (String.concat "\n" (header :: group 0 rows) ^ "\n")
;;

let test_positive_rows () =
  let same = ref 0
  and differ = ref 0 in
  List.iter
    (fun seed ->
       let dir = extract (small seed) in
       with_zero_rows dir;
       let subs = table (Filename.concat dir "submissions.tsv") in
       let rows = Hashtbl.create 1024 in
       List.iter
         (fun h -> Hashtbl.add rows (List.assoc "ACCESSION_NUMBER" h) h)
         (table (Filename.concat dir "holdings.tsv"));
       let data = D.load dir ~periods:[ summer; spring; "2024-12-31" ] in
       List.iter
         (fun (period, prior, p, p0) ->
            let prepared =
              V.prepare data ~period ~prior ~issuers:V.Security ~families:None
            in
            List.iter
              (fun (name, com, moves) ->
                 let r =
                   recipe subs (Hashtbl.find_all rows) ~period:p ~prior:p0 ~com ~moves
                 in
                 let found name =
                   let s =
                     (List.hd
                        (V.reconcile
                           ~isolate:false
                           prepared
                           [ name, Option.get (V.profile name) ])
                          .steps)
                       .result
                   in
                   match s.report.strata with
                   | [] -> 0, 0, 0, 0, 0
                   | x :: _ ->
                     ( x.events
                     , x.positive + x.negative
                     , x.a.correct
                     , x.b.correct
                     , x.b.abstain )
                 in
                 let expected =
                   List.length r.events, r.decided, r.adjusted, r.raw, r.ties
                 in
                 if found (name ^ "_positive_rows") = expected then incr same;
                 if found name <> expected then incr differ)
              [ "desktop_all", false, true
              ; "desktop_com", true, true
              ; "desktop_continuing", false, false
              ; "desktop_both", true, false
              ])
         [ summer, spring, "30-JUN-2025", "31-MAR-2025"
         ; spring, "2024-12-31", "31-MAR-2025", "31-DEC-2024"
         ])
    [ 1; 2 ];
  Printf.printf "     the older conventions differ in %d of 16\n" !differ;
  expect
    "zero-share rows: the positive-row conventions equal the record's recipe in 16 of 16"
    (!same = 16);
  expect "zero-share rows: the older conventions do not" (!differ >= 12);
  let codes n = R.codes (Option.get (V.profile n)) in
  expect
    "positive rows: each twin differs from its convention in the row count alone"
    (List.for_all
       (fun n ->
          List.filter
            (fun ((_, a), (_, b)) -> a <> b)
            (List.combine (codes n) (codes (n ^ "_positive_rows")))
          = [ ( ("row_count_basis", "qualifying_rows")
              , ("row_count_basis", "qualifying_positive_rows") )
            ])
       [ "desktop_all"; "desktop_com"; "desktop_continuing"; "desktop_both" ])
;;

(* --- Accounting ---------------------------------------------------------------------------------------- *)

let test_accounting () =
  let data = D.load (extract (small 7)) ~periods:[ summer; spring ] in
  let prepared =
    V.prepare data ~period:summer ~prior:spring ~issuers:V.Cusip6 ~families:None
  in
  let get n = n, Option.get (V.profile n) in
  let r =
    V.reconcile prepared [ get "desktop_all"; get "desktop_both"; get "point_in_time" ]
  in
  let a, a0 = r.accessions in
  let adds (x : V.accessions) =
    x.filed
    = x.first_originals
      + x.further_originals
      + x.notices
      + x.restatements
      + x.new_holdings
      + x.other_amendments
  in
  expect "accounting: every accession has one class" (adds a && adds a0 && a.filed > 60);
  expect
    "accounting: every row has one class"
    (r.rows.r_rows
     = r.rows.r_principal
       + r.rows.r_option
       + r.rows.r_not_sole
       + r.rows.r_other_manager
       + r.rows.r_zero
       + r.rows.r_kept
     && r.rows.r_principal > 0
     && r.rows.r_option > 0
     && r.rows.r_not_sole > 0);
  expect
    "accounting: the first step starts the walk and each later one changes one dimension"
    (List.for_all2
       (fun i (s : V.step) ->
          i = 0 = (s.result.changed = None) && i = 0 = (s.change = None))
       (List.init (List.length r.steps) Fun.id)
       r.steps);
  let issuers (s : V.step) =
    List.sort compare (List.map (fun (e : P.event) -> e.issuer) s.result.events)
  in
  let rec balanced = function
    | (x : V.step) :: (y :: _ as rest) ->
      let c = Option.get y.change in
      List.sort
        compare
        (List.filter (fun i -> not (List.mem i c.lost)) (issuers x) @ c.gained)
      = issuers y
      && c.same
         + List.length c.moved
         + List.length c.flipped
         + List.length c.relabelled
         + List.length c.gained
         = List.length (issuers y)
      && List.length x.result.screened + y.managers_in - y.managers_out
         = List.length y.result.screened
      && balanced rest
    | _ -> true
  in
  expect
    "accounting: each step is the last plus what it gained less what it lost"
    (balanced r.steps);
  let n k = List.length (List.nth r.steps k).result.events in
  let share = List.find (fun (i : V.isolated) -> i.dimension = "clock") r.isolated in
  expect
    "accounting: moved alone, a dimension keeps the walk's ends"
    (List.length r.isolated > 5 && fst share.at_start > 0 && n 0 > 0);
  let again =
    V.reconcile prepared [ get "desktop_all"; get "desktop_both"; get "point_in_time" ]
  in
  expect
    "accounting: the report is a function of its input"
    (Yojson.Safe.to_string (V.to_json r) = Yojson.Safe.to_string (V.to_json again));
  expect
    "accounting: recorded figures are compared, and synthetic filings do not match them"
    (r.comparisons <> [] && List.for_all (fun c -> not (V.equal c)) r.comparisons)
;;

(* Double every share count of one CUSIP in the later quarter, as an unadjusted two-for-one split would. *)
let test_split_suspects () =
  let config = { (small 9) with W.irregular = false } in
  let data = D.load (extract config) ~periods:[ summer; spring ] in
  let run data =
    V.reconcile
      ~isolate:false
      (V.prepare data ~period:summer ~prior:spring ~issuers:V.Security ~families:None)
      [ "desktop_all", Option.get (V.profile "desktop_all") ]
  in
  let before = run data in
  let target = "00002X105" in
  let shares = Hashtbl.create 64 in
  let each f =
    List.iter (fun (cik, l) ->
      List.iter
        (fun (s, rows) ->
           List.iter (fun (h : T.holding) -> if h.cusip = target then f cik s h) rows)
        l)
  in
  each (fun cik _ h -> Hashtbl.replace shares cik h.shares) (D.filings data spring);
  let table = Hashtbl.find data.by_period summer in
  Hashtbl.filter_map_inplace
    (fun cik l ->
       Some
         (List.map
            (fun (s, rows) ->
               ( s
               , List.map
                   (fun (h : T.holding) ->
                      match Hashtbl.find_opt shares cik with
                      | Some n when h.cusip = target ->
                        { h with shares = string_of_int (2 * int_of_string n) }
                      | _ -> h)
                   rows ))
            l))
    table;
  let after = run data in
  let on (r : V.t) =
    List.filter (fun (x : V.split_suspect) -> x.x_cusip = target) r.suspects
  in
  expect "splits: none before" (on before = []);
  expect
    "splits: a unanimous doubling is named with its ratio, and whether it made a decision"
    (match on after with
     | [ x ] -> x.x_ratio = "2/1" && 2 * x.x_holders >= x.x_of && x.x_decided
     | _ -> false)
;;

let split_on sep s =
  let k = String.length sep in
  let rec go from i acc =
    if i + k > String.length s
    then List.rev (String.sub s from (String.length s - from) :: acc)
    else if String.sub s i k = sep
    then go (i + k) (i + k) (String.sub s from (i - from) :: acc)
    else go from (i + 1) acc
  in
  go 0 0 []
;;

let test_loader () =
  let dir = extract (small 3) in
  let refused f =
    match f () with
    | _ -> false
    | exception D.Refused _ -> true
  in
  (* An absent file or archive is refused too: only the message says that the reservation did it. *)
  let reserved dir periods =
    match D.load dir ~periods with
    | _ -> false
    | exception D.Refused m -> contains m "reserved for the 2026 validation windows"
  in
  expect
    "loader: a 2026 validation period is refused before anything is read"
    (reserved "/nonexistent" [ "2025-12-31" ]
     && reserved dir [ "2026-03-31" ]
     && reserved dir [ summer; "2025-12-31" ]
     && refused (fun () -> D.load dir ~periods:[ "31-MAR-2025" ]));
  (* The same with the reserved quarter's filings on disk, so that no other check can be what refuses it. *)
  let there = tmp_dir () in
  List.iter
    (fun f ->
       write_file
         (Filename.concat there f)
         (String.concat
            "31-DEC-2025"
            (split_on "30-JUN-2025" (read_file (Filename.concat dir f)))))
    [ "submissions.tsv"; "holdings.tsv"; "other_managers.tsv" ];
  expect
    "loader: a reserved period with its filings on disk is refused as reserved"
    (reserved there [ "2025-12-31" ] && reserved there [ spring; "2025-12-31" ]);
  expect
    "data: a period whose archive was not extracted is refused, not read as empty"
    (refused (fun () -> D.load dir ~periods:[ summer; "2023-06-30" ]));
  let amendments_only =
    let d = tmp_dir () in
    let is_original l = contains l "13F-HR\t" && contains l "30-JUN-2025" in
    List.iter
      (fun f ->
         let lines = String.split_on_char '\n' (read_file (Filename.concat dir f)) in
         write_file
           (Filename.concat d f)
           (String.concat
              "\n"
              (if f = "submissions.tsv"
               then List.filter (fun l -> not (is_original l)) lines
               else lines)))
      [ "submissions.tsv"; "holdings.tsv"; "other_managers.tsv" ];
    d
  in
  expect
    "data: late amendments alone do not make a period"
    (contains
       (read_file (Filename.concat amendments_only "submissions.tsv"))
       "30-JUN-2025"
     && refused (fun () -> D.load amendments_only ~periods:[ summer ]));
  let d = D.load dir ~periods:[ summer ] in
  expect
    "loader: a period not loaded is not an empty one"
    (refused (fun () -> D.filings d spring) && D.filings d summer <> []);
  let cut = Result.get_ok (T.utc_of_eastern "2025-08-01" 0 0 0) in
  let e = D.known_by d cut in
  expect
    "loader: known_by keeps exactly the filings known"
    (e.submissions
     = List.filter (fun (s : T.submission) -> s.availability.hi <= cut) d.submissions
     && List.length (D.filings e summer) < List.length (D.filings d summer));
  let dated s = V.load_dated (T.source_of_string ("CUSIP\tISSUER\tKNOWN_AT\n" ^ s)) in
  expect
    "loader: a dated issuer file is read whole or refused"
    (List.length (dated "a1\tX\t2025-01-01T00:00:00Z\n") = 1
     && refused (fun () -> dated "a1\tX\t2025-01-01\n")
     && refused (fun () -> dated "a1\t\t2025-01-01T00:00:00Z\n"))
;;

(* The walk between the four desktop conventions passes through steps of its own. Only the steps that finish a
   named convention answer for that convention's recorded counts. *)
let test_named_steps () =
  let data = D.load (extract (small 7)) ~periods:[ summer; spring ] in
  let r =
    V.reconcile
      ~isolate:false
      (V.prepare data ~period:summer ~prior:spring ~issuers:V.Security ~families:None)
      (List.map
         (fun n -> n, Option.get (V.profile n))
         [ "desktop_all"
         ; "desktop_com"
         ; "desktop_continuing"
         ; "desktop_both"
         ; "point_in_time"
         ])
  in
  let compared =
    List.filter_map
      (fun (c : V.comparison) ->
         if String.starts_with ~prefix:"desktop" c.figure.r_label
         then Some (c.at_step, c.figure.r_label)
         else None)
      r.comparisons
  in
  expect
    "named: the desktop's four figures are compared at steps 0, 1, 3 and 4, once each"
    (compared
     = [ 0, "desktop_all"; 1, "desktop_com"; 3, "desktop_continuing"; 4, "desktop_both" ]
    );
  let names = List.map (fun (s : V.step) -> s.names) r.steps in
  expect
    "named: each step carries the convention it completes, and a step on the way none"
    (List.filteri (fun i _ -> i < 5) names
     = [ [ "desktop_all" ]
       ; [ "desktop_com" ]
       ; []
       ; [ "desktop_continuing" ]
       ; [ "desktop_both" ]
       ]
     && List.nth names (List.length names - 1) = [ "point_in_time" ]
     && List.length (List.concat names) = 5);
  let md = V.to_markdown r in
  expect
    "named: the summary's rows say so"
    (contains md "| 0 | desktop_all | start |"
     && contains md "| 1 | desktop_com | share_class ="
     && contains md "| 2 | - | share_class ="
     && contains md "| 3 | desktop_continuing | entries_exits ="
     && contains md "| 4 | desktop_both | share_class =");
  let all = Option.get (V.profile "desktop_all") in
  let r =
    V.reconcile
      ~isolate:false
      (V.prepare data ~period:summer ~prior:spring ~issuers:V.Security ~families:None)
      [ "desktop_all", all; "again", all ]
  in
  expect
    "named: a second name for one convention shares its step"
    (List.map (fun (s : V.step) -> s.names) r.steps = [ [ "desktop_all"; "again" ] ])
;;

(* June against December skips a quarter: every change would be a two-quarter change. *)
let test_adjacent_quarters () =
  let dir = extract (small 5) in
  let data = D.load dir ~periods:[ summer; spring; "2024-12-31" ] in
  let refused period prior =
    match V.prepare data ~period ~prior ~issuers:V.Security ~families:None with
    | _ -> false
    | exception D.Refused _ -> true
  in
  expect
    "adjacent: only the quarter just before can be the prior one"
    (refused summer "2024-12-31"
     && refused summer summer
     && refused spring summer
     && not (refused summer spring || refused spring "2024-12-31"));
  let out = tmp_dir () in
  let run prior =
    Sys.command
      (Filename.quote_command
         ~stdout:"/dev/null"
         ~stderr:(Filename.concat out "err")
         "./mm13freconcile.exe"
         [ "--data"
         ; dir
         ; "--period"
         ; summer
         ; "--prior"
         ; prior
         ; "--walk"
         ; "desktop_all"
         ; "--issuers"
         ; "cusip"
         ; "--no-isolate"
         ; "--out"
         ; Filename.concat out "r.json"
         ; "--summary"
         ; Filename.concat out "r.md"
         ])
  in
  expect
    "adjacent: the command refuses 2025-06-30 against 2024-12-31 and writes nothing"
    (run "2024-12-31" = 2
     && contains (read_file (Filename.concat out "err")) "2025-03-31"
     && (not (Sys.file_exists (Filename.concat out "r.json")))
     && run spring = 0)
;;

let test_cli () =
  let dir = extract (small 5) in
  let out = tmp_dir () in
  let run ?(period = summer) ?(walk = "desktop_all,mine") ?(more = []) () =
    Sys.command
      (Filename.quote_command
         ~stdout:"/dev/null"
         ~stderr:"/dev/null"
         "./mm13freconcile.exe"
         ([ "--data"
          ; dir
          ; "--period"
          ; period
          ; "--prior"
          ; spring
          ; "--walk"
          ; walk
          ; "--issuers"
          ; "cusip"
          ; "--no-isolate"
          ; "--out"
          ; Filename.concat out "r.json"
          ; "--summary"
          ; Filename.concat out "r.md"
          ]
          @ more))
  in
  let mine = Filename.concat out "mine.json" in
  let c =
    { (Option.get (V.profile "desktop_all")) with R.families = R.Supplied_families }
  in
  write_file
    mine
    (Yojson.Safe.to_string (`Assoc (List.map (fun (k, v) -> k, `String v) (R.codes c))));
  let policy =
    "shared_crd=link,notice_manager=any_listing,included_manager=any_listing,shared_discretion=no_link"
  in
  let named = [ "--convention"; "mine=" ^ mine; "--family-policy"; policy ] in
  expect "cli: a walk to a named convention with families" (run ~more:named () = 0);
  expect
    "cli: the report binds its inputs"
    (contains (read_file (Filename.concat out "r.json")) "\"holdings.tsv\"");
  expect
    "cli: an unknown convention, a bad policy and a reserved period are refused"
    (run () = 2
     && run
          ~more:[ "--convention"; "mine=" ^ mine; "--family-policy"; "shared_crd=link" ]
          ()
        = 2
     && run ~period:"2025-12-31" ~more:named () = 2)
;;

let () =
  test_desktop_recipe ();
  test_positive_rows ();
  test_accounting ();
  test_split_suspects ();
  test_loader ();
  test_named_steps ();
  test_adjacent_quarters ();
  test_cli ();
  finish ()
;;

(* The counts are worked out by hand in examples.ml; nothing here is compared with another 13F program. *)

open Thirteenf_rebuild

let failures = ref 0

let check what ok =
  if not ok
  then (
    incr failures;
    prerr_endline ("FAIL " ^ what))
;;

let fresh =
  let n = ref 0 in
  let root = Filename.temp_dir "rebuild13f" "" in
  fun () ->
    incr n;
    Filename.concat root (string_of_int !n)
;;

let new_dir () =
  let d = fresh () in
  Sys.mkdir d 0o755;
  d
;;

let load world =
  let d = new_dir () in
  Examples.write d world;
  Input.load ~data:d ~period:(Option.get (Day.of_string Examples.period))
;;

let convention n =
  List.find (fun (c : Recipe.convention) -> c.name = n) Recipe.conventions
;;

let counts r =
  let t = Core.totals r in
  t.events, t.decided, t.adjusted_correct, t.raw_correct, t.raw_ties
;;

let show (a, b, c, d, e) = Printf.sprintf "%d %d %d %d %d" a b c d e

let expect what want r =
  let got = counts r in
  check (Printf.sprintf "%s: %s, expected %s" what (show got) (show want)) (got = want)
;;

let write r =
  let dir = fresh () in
  ignore (Stages.write ~dir ~inputs:"synthetic" r);
  dir
;;

let test_examples () =
  List.iter
    (fun (e : Examples.example) ->
       let name = Examples.name e in
       let input = load e.world
       and c = convention e.convention in
       let reference = Core.run input Recipe.reference c in
       expect (name ^ " reference") e.reference reference;
       match e.change with
       | None ->
         let r = Stages.compare_dirs (write reference) (write reference) in
         check "a run agrees with itself" (r.first = None)
       | Some (k, v) ->
         let changed = Core.run input (Recipe.set k v Recipe.reference) c in
         expect (name ^ " changed") e.changed changed;
         let r = Stages.compare_dirs (write reference) (write changed) in
         check
           (Printf.sprintf
              "%s first differs at %s, expected %s"
              name
              (Option.value r.first ~default:"none")
              e.stage)
           (r.first = Some e.stage);
         List.iter
           (fun (s : Stages.stage_report) ->
              check
                (Printf.sprintf "%s: an untraced difference at %s" name s.stage)
                (s.new_here = 0 || s.stage = e.stage))
           r.compared)
    Examples.all;
  let covered = List.filter_map (fun (e : Examples.example) -> e.change) Examples.all in
  List.iter
    (fun (k, v, _, _) ->
       check (Printf.sprintf "%s=%s has an example" k v) (List.mem (k, v) covered))
    (Recipe.changes_from Recipe.reference)
;;

(* A second cause, in another manager and security, must still be reported once the first is traced. *)
let test_second_cause () =
  let input =
    let find k =
      List.find (fun (e : Examples.example) -> e.change = Some k) Examples.all
    in
    let first = (find ("archives", "window_pair")).world
    and second = (find ("cuts", "inclusive")).world in
    let move (r : Examples.report) =
      let swap = String.map (fun c -> if c = '1' then '7' else c) in
      { r with
        cik = swap r.cik
      ; accession = "0000000777" ^ String.sub r.accession 10 10
      ; rows =
          List.map (fun (h : Examples.row) -> { h with cusip = "Z" ^ h.cusip }) r.rows
      }
    in
    load (first @ List.map move second)
  in
  let c = convention "all" in
  let both =
    Recipe.reference
    |> Recipe.set "archives" "window_pair"
    |> Recipe.set "cuts" "inclusive"
  in
  let r =
    Stages.compare_dirs
      (write (Core.run input Recipe.reference c))
      (write (Core.run input both c))
  in
  let at s = List.find (fun (x : Stages.stage_report) -> x.stage = s) r.compared in
  check "the first cause comes first" (r.first = Some "1-managers");
  check "one manager differs" ((at "1-managers").new_here = 1);
  check "the second cause is new at the votes" ((at "5-votes").new_here = 1);
  check "breadth adds none" ((at "6-breadth").new_here = 0)
;;

(* Against a recount in integers small enough for exact products. *)
let test_exact () =
  let state = Random.State.make [| 13 |] in
  let pick () = 1 + Random.State.int state 60 in
  let ratio (n, d) = Exact.(ratio (whole n) (whole d)) in
  for _ = 1 to 20_000 do
    let r () = pick (), pick () in
    let ((xn, xd) as x) = r ()
    and ((an, ad) as a) = r ()
    and ((bn, bd) as b) = r () in
    let tenths = if Random.State.bool state then 11 else 9 in
    let want = compare (xn * 20 * ad * bd) (tenths * xd * ((an * bd) + (bn * ad))) in
    if want <> Exact.compare_scaled (ratio x) ~tenths (Exact.mean (ratio a) (ratio b))
    then check "exact cut" false;
    if compare (an * bd) (bn * ad) <> Exact.compare_ratio (ratio a) (ratio b)
    then check "exact order" false
  done;
  (* doubles cannot separate these: n/(n-1) against (n+1)/n *)
  let n = 100_000_000_000_000_000 in
  let x = ratio (n, n - 1)
  and y = ratio (n + 1, n) in
  check "large shares" (Exact.compare_ratio x y = 1 && Exact.compare_ratio y x = -1);
  check
    "large cut"
    (Exact.compare_scaled (ratio (11 * n, 10 * (n - 1))) ~tenths:11 (Exact.mean y y) = 1);
  check
    "a fraction survives its text"
    (Exact.equal_ratio x (Option.get (Exact.ratio_of_string (Exact.ratio_to_string x))));
  check "unreduced fractions" (Exact.equal_ratio (ratio (2, 4)) (ratio (1, 2)));
  List.iter
    (fun s -> check ("no fraction: " ^ s) (Exact.ratio_of_string s = None))
    [ "1"; "1.5"; "1/0"; "1/"; "-1/2"; "1/2/3"; "nan" ]
;;

let test_quantities () =
  List.iter
    (fun (s, want) ->
       check
         ("quantity " ^ s)
         (Option.map Exact.quantity_to_string (Exact.quantity_of_string s) = want))
    [ "12.34567", Some "12.34567"
    ; "12.000", Some "12"
    ; "0012.50", Some "12.5"
    ; "0.00001", Some "0.00001"
    ; "0.0", Some "0"
    ; "123456789012345678901234567890", Some "123456789012345678901234567890"
    ; "100000000000000000000000000.000001", Some "100000000000000000000000000.000001"
    ; "", None
    ; ".5", None
    ; "5.", None
    ; "-5", None
    ; "1e3", None
    ; "1,000", None
    ];
  let q s = Option.get (Exact.quantity_of_string s) in
  check "sum" Exact.(quantity_to_string (add_quantity (q "0.75") (q "1.250")) = "2");
  check "ratio" Exact.(ratio_to_string (ratio (q "1.5") (q "0.25")) = "6/1")
;;

let test_days () =
  let day s = Option.get (Day.of_string s) in
  check "SEC form" (Day.of_string "30-JUN-2025" = Some (day "2025-06-30"));
  check "no such day" (Day.of_string "2025-06-31" = None);
  check "junk" (Day.of_string "20250630" = None);
  List.iter
    (fun (a, b) ->
       check a (Option.map Day.to_string (Day.previous_quarter_end (day a)) = b))
    [ "2025-03-31", Some "2024-12-31"
    ; "2025-06-30", Some "2025-03-31"
    ; "2025-09-30", Some "2025-06-30"
    ; "2024-12-31", Some "2024-09-30"
    ; "2025-06-29", None
    ; "2025-05-31", None
    ];
  let first, last =
    Day.archive_window ~prior:(day "2024-12-31") ~period:(day "2025-03-31")
  in
  check
    "spring archives"
    (Day.to_string first = "2024-12-01" && Day.to_string last = "2025-05-31");
  for t = Day.of_ymd 1999 1 1 to Day.of_ymd 2030 1 1 do
    if Day.of_string (Day.to_string t) <> Some t then check "round trip" false
  done
;;

(* Both conventions of a raw tie: on every event, and on decided events only. *)
let test_raw_tie () =
  (* A doubles its book and keeps X: adjusted sells, raw is flat. So do B and C, and D after them. *)
  let grower cik filed =
    [ Examples.
        { cik = "0000000" ^ cik
        ; accession = Printf.sprintf "0000000%s-25-000001" cik
        ; filed = "2025-05-12"
        ; period = "2025-03-31"
        ; form = "13F-HR"
        ; cover = "N"
        ; cover_report = "13F HOLDINGS REPORT"
        ; rows = []
        }
    ; Examples.
        { cik = "0000000" ^ cik
        ; accession = Printf.sprintf "0000000%s-25-000002" cik
        ; filed
        ; period = "2025-06-30"
        ; form = "13F-HR"
        ; cover = "N"
        ; cover_report = "13F HOLDINGS REPORT"
        ; rows = []
        }
    ]
    |> List.mapi (fun i (r : Examples.report) ->
      let row cusip n =
        Examples.
          { title = "COM"
          ; cusip
          ; shares = string_of_int n
          ; share_type = "SH"
          ; option = ""
          ; discretion = "SOLE"
          ; other = ""
          }
      in
      { r with
        rows =
          row "X" 100
          :: List.init 20 (fun k -> row (Printf.sprintf "%s-%d" cik k) (100 * (i + 1)))
      })
  in
  let world days =
    List.concat (List.mapi (fun i d -> grower (string_of_int (201 + i)) d) days)
  in
  let run days =
    Core.run (load (world days)) Recipe.reference (convention "continuing")
  in
  expect "raw tie" (1, 1, 1, 0, 1) (run [ "2025-07-10"; "2025-07-11"; "2025-07-18" ]);
  expect
    "outcome ends after day seven"
    (1, 0, 0, 0, 0)
    (run [ "2025-07-10"; "2025-07-11"; "2025-07-19" ]);
  expect
    "July 1 is day 1"
    (1, 1, 1, 0, 1)
    (run [ "2025-07-01"; "2025-07-01"; "2025-07-02" ]);
  expect
    "June 30 is not"
    (1, 0, 0, 0, 0)
    (run [ "2025-06-30"; "2025-07-01"; "2025-07-02" ])
;;

let row cusip shares : Examples.row =
  { title = "COM"
  ; cusip
  ; shares
  ; share_type = "SH"
  ; option = ""
  ; discretion = "SOLE"
  ; other = ""
  }
;;

let filing cik n filed period rows : Examples.report =
  { cik = "0000000" ^ cik
  ; accession = Printf.sprintf "0000000%s-25-%06d" cik n
  ; filed
  ; period
  ; form = "13F-HR"
  ; cover = "N"
  ; cover_report = "13F HOLDINGS REPORT"
  ; rows
  }
;;

(* Two managers who double X on July 11 and 14, so a first buyer on the 10th makes one decided event. *)
let two_buyers =
  List.concat_map
    (fun (cik, filed) ->
       let book n =
         row "X" n :: List.init 20 (fun k -> row (Printf.sprintf "%s-%d" cik k) "100")
       in
       [ filing cik 1 "2025-05-12" "2025-03-31" (book "100")
       ; filing cik 2 filed "2025-06-30" (book "200")
       ])
    [ "302", "2025-07-11"; "303", "2025-07-14" ]
;;

(* The desktop's counterexample of 2026-12-26: the medians 1.0000000005 and 1 differ by less than one part in 1e9
   and the exact vote on 1.1000000001 sees it. *)
let test_close_medians () =
  let book now =
    row "X" (if now then "11000000001" else "10000000000")
    :: List.init 19 (fun k ->
      row
        (Printf.sprintf "A%d" k)
        (if now && k >= 10 then "10000000010" else "10000000000"))
  in
  let input =
    load
      (filing "301" 1 "2025-05-12" "2025-03-31" (book false)
       :: filing "301" 2 "2025-07-10" "2025-06-30" (book true)
       :: two_buyers)
  in
  let c = convention "all" in
  let mean = Core.run input Recipe.reference c
  and lower = Core.run input (Recipe.set "median" "lower" Recipe.reference) c in
  expect "mean of close middles" (1, 0, 0, 0, 0) mean;
  expect "lower of close middles" (1, 1, 1, 1, 0) lower;
  let r = Stages.compare_dirs (write mean) (write lower) in
  let at s = List.find (fun (x : Stages.stage_report) -> x.stage = s) r.compared in
  check "the median comes first" (r.first = Some "4-medians");
  check "one median differs" ((at "4-medians").changed = [ "median", 1 ]);
  check "the vote is traced to it" ((at "5-votes").new_here = 0);
  check "nothing earlier is unseen" (r.unseen = [])
;;

(* The desktop's other one: 300 whole rows, one of 12.34567 shares and ten of none is 301 positive rows. *)
let test_decimal_shares () =
  let c = convention "all" in
  let world extra =
    let book now =
      (row "X" (if now then "200" else "100")
       :: List.init 299 (fun k -> row (Printf.sprintf "A%d" k) "100"))
      @
      if now then extra @ List.init 10 (fun k -> row (Printf.sprintf "Z%d" k) "0") else []
    in
    load
      (filing "301" 1 "2025-05-12" "2025-03-31" (book false)
       :: filing "301" 2 "2025-07-10" "2025-06-30" (book true)
       :: two_buyers)
  in
  expect "300 positive rows" (1, 1, 1, 1, 0) (Core.run (world []) Recipe.reference c);
  let r = Core.run (world [ row "D" "12.34567" ]) Recipe.reference c in
  expect "a decimal row counts" (1, 0, 0, 0, 0) r;
  let m = List.hd r.prepared.managers in
  check "301 rows" (m.current_rows = 301 && m.status = Core.Current_rows);
  check
    "nothing unreadable"
    (List.assoc "rows.current.unreadable" r.prepared.exclusions = 0);
  let r = Core.run (world [ row "D" "0.000" ]) Recipe.reference c in
  expect "zero with decimals is zero" (1, 1, 1, 1, 0) r;
  let r =
    Core.run
      (world [ row "D" "-5" ])
      (Recipe.set "zero_rows" "counted" Recipe.reference)
      c
  in
  check
    "a sign is unreadable and never counted"
    (List.assoc "rows.current.unreadable" r.prepared.exclusions = 1
     && (List.hd r.prepared.managers).current_rows = 310)
;;

let refused f =
  match f () with
  | _ -> false
  | exception (Input.Refused _ | Stages.Refused _) -> true
;;

let test_refusals () =
  let base = (List.hd Examples.all).world in
  let edit f = List.map f base in
  check
    "protected date"
    (refused (fun () ->
       load
         (edit (fun r ->
            if r.cik = "0000000101" then { r with filed = "2026-11-01" } else r))));
  check
    "reserved period"
    (refused (fun () ->
       let d = new_dir () in
       Examples.write d base;
       Input.load ~data:d ~period:(Day.of_ymd 2025 12 31)));
  check
    "a missing quarter"
    (refused (fun () ->
       load (List.filter (fun (r : Examples.report) -> r.period = "2025-06-30") base)));
  let rewrite f =
    refused (fun () ->
      let d = new_dir () in
      Examples.write d base;
      let p = Filename.concat d "holdings.tsv" in
      let lines = In_channel.with_open_bin p In_channel.input_lines in
      Out_channel.with_open_bin p (fun oc ->
        List.iter (fun l -> output_string oc (l ^ "\n")) (f lines));
      Input.load ~data:d ~period:(Day.of_ymd 2025 6 30))
  in
  check "unsorted holdings" (rewrite (fun l -> List.hd l :: List.rev (List.tl l)));
  check "a VALUE column" (rewrite (List.map (fun l -> l ^ "\tVALUE")));
  check "unchanged holdings load" (not (rewrite Fun.id));
  let r = Core.run (load base) Recipe.reference (convention "all") in
  let other = Core.run (load base) Recipe.reference (convention "com") in
  check
    "two conventions"
    (refused (fun () -> Stages.compare_dirs (write r) (write other)));
  let d = write r in
  check
    "an existing output"
    (refused (fun () -> Stages.write ~dir:d ~inputs:"synthetic" r))
;;

(* What another program does not expose is reported as such and never as agreement or difference. *)
let test_hidden () =
  let r =
    Core.run (load (List.hd Examples.all).world) Recipe.reference (convention "all")
  in
  let left = write r
  and right = write r in
  Sys.remove (Filename.concat right "2-holdings.tsv");
  let p = Filename.concat right "1-managers.tsv" in
  let lines = In_channel.with_open_bin p In_channel.input_lines in
  Out_channel.with_open_bin p (fun oc ->
    List.iteri
      (fun i l ->
         let f = String.split_on_char '\t' l in
         let f = if i = 0 then f else List.mapi (fun j v -> if j = 6 then "-" else v) f in
         output_string oc (String.concat "\t" f ^ "\n"))
      lines);
  let c = Stages.compare_dirs left right in
  let at s = List.find (fun (x : Stages.stage_report) -> x.stage = s) c.compared in
  check "nothing differs" (c.first = None);
  check "three hidden row counts" ((at "1-managers").hidden_values = 3);
  check "holdings not exposed" (not (at "2-holdings").exposed);
  let e =
    List.find
      (fun (e : Examples.example) -> e.change = Some ("cuts", "inclusive"))
      Examples.all
  in
  let input = load e.world in
  let other =
    write
      (Core.run input (Recipe.set "cuts" "inclusive" Recipe.reference) (convention "all"))
  in
  Sys.remove (Filename.concat other "4-medians.tsv");
  let c =
    Stages.compare_dirs (write (Core.run input Recipe.reference (convention "all"))) other
  in
  check
    "an unseen earlier stage is named"
    (c.first = Some "5-votes" && c.unseen = [ "4-medians" ]);
  Sys.remove (Filename.concat other "0-about.tsv");
  check "an unfinished directory" (refused (fun () -> Stages.compare_dirs left other))
;;

(* The commands of the wiki page: a sweep around a base other than the reference, and a comparison whose counts-only
   report carries no identifier. *)
let test_commands () =
  let run l =
    Sys.command (Filename.quote_command "./mm13frebuild.exe" ~stdout:"/dev/null" l) = 0
  in
  let e =
    List.find
      (fun (e : Examples.example) -> e.change = Some ("cuts", "inclusive"))
      Examples.all
  in
  let data = new_dir () in
  Examples.write data e.world;
  let common = [ "--data"; data; "--period"; Examples.period ] in
  let table = fresh () in
  check
    "sweep around a base"
    (run (("sweep" :: common) @ [ "--set"; "cuts=inclusive"; "--out"; table ]));
  let lines = In_channel.with_open_bin table In_channel.input_lines in
  check
    "the sweep's base row"
    (List.exists (String.starts_with ~prefix:"base\t-\t-\tall\t1\t1\t1\t1\t0\t") lines);
  check
    "the sweep puts the base option back"
    (List.exists
       (String.starts_with ~prefix:"cuts\tstrict\treference\tall\t1\t0\t0\t0\t0\t")
       lines);
  let left = fresh ()
  and right = fresh ()
  and report = fresh () in
  check "stages" (run (("stages" :: common) @ [ "--out"; left ]));
  check
    "stages with an option"
    (run (("stages" :: common) @ [ "--set"; "cuts=inclusive"; "--out"; right ]));
  check
    "compare"
    (run
       [ "compare"
       ; "--left"
       ; Filename.concat left "all"
       ; "--right"
       ; Filename.concat right "all"
       ; "--out"
       ; report
       ]);
  let text = In_channel.with_open_bin report In_channel.input_all in
  check
    "the first disagreement"
    (Input.contains ~sub:{|"first_disagreement": "5-votes"|} text);
  check
    "no identifier in the report"
    (not (Input.contains ~sub:"X00000001" text || Input.contains ~sub:"0000000101" text))
;;

(* No output replaces a file, whatever name it is given, and a refusal leaves nothing behind. *)
let test_outputs () =
  let run l =
    Sys.command
      (Filename.quote_command
         "./mm13frebuild.exe"
         ~stdout:"/dev/null"
         ~stderr:"/dev/null"
         l)
  in
  let base = (List.hd Examples.all).world in
  let left = write (Core.run (load base) Recipe.reference (convention "all")) in
  let right = write (Core.run (load base) Recipe.reference (convention "all")) in
  let compare_to out detail =
    run [ "compare"; "--left"; left; "--right"; right; "--out"; out; "--detail"; detail ]
  in
  let dir = new_dir () in
  let at = Filename.concat dir in
  let put p = Out_channel.with_open_bin p (fun oc -> output_string oc "keep") in
  let kept p = In_channel.with_open_bin p In_channel.input_all = "keep" in
  let listing () = List.sort compare (Array.to_list (Sys.readdir dir)) in
  put (at "old");
  put (at "new.partial");
  let before = listing () in
  let refuses what out detail =
    check what (compare_to out detail = 2 && listing () = before && kept (at "old"))
  in
  refuses "an existing report" (at "old") (at "d");
  refuses "an existing detail" (at "new") (at "old");
  refuses "one path twice" (at "new") (at "new");
  refuses "one path spelled two ways" (at "new") (Filename.concat (at ".") "new");
  Unix.symlink dir (dir ^ "-link");
  refuses "one path through a link" (at "new") (Filename.concat (dir ^ "-link") "new");
  Unix.symlink (at "nowhere") (at "dangling");
  check "a dangling link" (compare_to (at "dangling") (at "d") = 2);
  Sys.remove (at "dangling");
  refuses "no such folder" (at "none/new") (at "d");
  check "inside an input" (compare_to (Filename.concat left "new") (at "d") = 2);
  check "a new report" (compare_to (at "new") (at "d") = 0);
  check "another program's .partial is untouched" (kept (at "new.partial"));
  let data = new_dir () in
  Examples.write data base;
  let common = [ "--data"; data; "--period"; Examples.period; "--out" ] in
  check "sweep" (run (("sweep" :: common) @ [ at "old" ]) = 2 && kept (at "old"));
  check "stages" (run (("stages" :: common) @ [ at "old" ]) = 2 && kept (at "old"));
  check "sweep to a new file" (run (("sweep" :: common) @ [ at "table" ]) = 0);
  let last p = List.hd (List.rev (In_channel.with_open_bin p In_channel.input_lines)) in
  check
    "both tables say they are complete"
    (last (at "table") = "# complete" && last (at "d") = "# complete")
;;

let () =
  test_days ();
  test_exact ();
  test_quantities ();
  test_close_medians ();
  test_decimal_shares ();
  test_examples ();
  test_second_cause ();
  test_raw_tie ();
  test_refusals ();
  test_hidden ();
  test_commands ();
  test_outputs ();
  if !failures > 0
  then (
    Printf.eprintf "%d failures\n" !failures;
    exit 1);
  print_endline "thirteenf_rebuild: all pass"
;;

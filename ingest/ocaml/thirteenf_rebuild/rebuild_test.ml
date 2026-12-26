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
  for _ = 1 to 20_000 do
    let r () = { Exact.num = pick (); den = pick () } in
    let x = r ()
    and a = r ()
    and b = r () in
    let tenths = if Random.State.bool state then 11 else 9 in
    let want =
      compare
        (x.num * 20 * a.den * b.den)
        (tenths * x.den * ((a.num * b.den) + (b.num * a.den)))
    in
    if compare want 0 <> Exact.compare_scaled_mean x ~tenths (a, b)
    then check "exact cut" false;
    if compare (a.num * b.den) (b.num * a.den) <> Exact.compare_ratio a b
    then check "exact order" false
  done;
  (* doubles cannot separate these: n/(n-1) against (n+1)/n *)
  let n = 100_000_000_000_000_000 in
  let x = { Exact.num = n; den = n - 1 }
  and y = { Exact.num = n + 1; den = n } in
  check "large shares" (Exact.compare_ratio x y = 1 && Exact.compare_ratio y x = -1);
  check
    "large cut"
    (Exact.compare_scaled_mean { num = 11 * n; den = 10 * (n - 1) } ~tenths:11 (y, y) = 1)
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

(* Decimal counts are exact, in the least power of ten that holds them all, and are printed as filed. *)
let test_decimals () =
  let base = (List.hd Examples.all).world in
  let with_first text =
    let first = ref true in
    List.map
      (fun (r : Examples.report) ->
         { r with
           rows =
             List.map
               (fun (h : Examples.row) ->
                  if !first
                  then (
                    first := false;
                    { h with shares = text })
                  else h)
               r.rows
         })
      base
  in
  let scale text = (load (with_first text)).scale in
  check "whole counts keep a scale of one" (scale "7" = 1 && scale "0007.000" = 1);
  check "the scale is the least that fits" (scale "7.25" = 100 && scale "7.2500" = 100);
  let plain = Core.run (load base) Recipe.reference (convention "all") in
  let run text = Core.run (load (with_first text)) Recipe.reference (convention "all") in
  let holdings r =
    In_channel.with_open_bin
      (Filename.concat (write r) "2-holdings.tsv")
      In_channel.input_all
  in
  let decimal = holdings (run "1234.05670") in
  check
    "holdings are printed in shares, whatever the scale"
    (Input.contains ~sub:"\t1234.0567\n" decimal
     && List.length
          (List.filter
             (fun l -> not (List.mem l (String.split_on_char '\n' (holdings plain))))
             (String.split_on_char '\n' decimal))
        = 1);
  check
    "a count that cannot be held exactly refuses the run"
    (List.for_all
       (fun text -> refused (fun () -> load (with_first text)))
       [ "1000000000000000000"; "0.0000000000000000001"; "123456789012.12345678" ]);
  check
    "the largest count is read"
    (not (refused (fun () -> load (with_first "999999999999999999"))))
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
  check "holdings not exposed" (not (at "2-holdings").exposed)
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

let () =
  test_days ();
  test_exact ();
  test_examples ();
  test_second_cause ();
  test_raw_tie ();
  test_refusals ();
  test_decimals ();
  test_hidden ();
  test_commands ();
  if !failures > 0
  then (
    Printf.eprintf "%d failures\n" !failures;
    exit 1);
  print_endline "thirteenf_rebuild: all pass"
;;

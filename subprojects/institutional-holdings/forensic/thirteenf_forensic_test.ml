(* The probe against the merged program, and one smallest case per reading. Invented filings. *)

open Support
module D = Thirteenf_data
module F = Thirteenf_forensic
module P = Thirteenf_pairs
module V = Thirteenf_develop
module W = Thirteenf_world

(* --- The merged program on the same extract ------------------------------------------------------------ *)

let merged_program ?(edit = Fun.id) ?(suffix = "") dir (w : F.window) : F.figures =
  let period, prior =
    match w with
    | Spring -> "2025-03-31", "2024-12-31"
    | Summer -> "2025-06-30", "2025-03-31"
  in
  let data = D.load dir ~periods:[ period; prior ] in
  let prepared = V.prepare data ~period ~prior ~issuers:V.Security ~families:None in
  Array.map
    (fun name ->
       let name = "desktop_" ^ name ^ suffix in
       let r =
         V.reconcile ~isolate:false prepared [ name, edit (Option.get (V.profile name)) ]
       in
       match (List.hd r.steps).result.report.strata with
       | [] -> { F.events = 0; decided = 0; adjusted = 0; raw = 0; ties = 0 }
       | (x : P.stratum) :: _ ->
         { F.events = x.events
         ; decided = x.positive + x.negative
         ; adjusted = x.a.correct
         ; raw = x.b.correct
         ; ties = x.b.abstain
         })
    F.conventions
;;

(* The independent rebuild with the options the desktop reported (wiki/systems/thirteenf-rebuild.md). *)
let rebuild_program dir (w : F.window) : F.figures =
  let open Thirteenf_rebuild in
  let period =
    match w with
    | Spring -> Day.of_ymd 2025 3 31
    | Summer -> Day.of_ymd 2025 6 30
  in
  let input = Input.load ~data:dir ~period in
  let options =
    List.fold_left
      (fun o (k, v) -> Recipe.set k v o)
      Recipe.reference
      [ "cusip", "upper"
      ; "title", "fold_case"
      ; "words", "fold_case"
      ; "original_form", "and_cover"
      ]
  in
  Array.map
    (fun name ->
       let c =
         List.find (fun (c : Recipe.convention) -> c.name = name) Recipe.conventions
       in
       let t = Core.totals (Core.run input options c) in
       { F.events = t.events
       ; decided = t.decided
       ; adjusted = t.adjusted_correct
       ; raw = t.raw_correct
       ; ties = t.raw_ties
       })
    F.conventions
;;

let show (f : F.figures) =
  Array.to_list f
  |> List.map (fun (c : F.counts) ->
    Printf.sprintf "%d,%d,%d,%d,%d" c.events c.decided c.adjusted c.raw c.ties)
  |> String.concat " | "
;;

let world_extract (config : W.config) =
  let dir = tmp_dir () in
  let paths = W.write ~zip:false (W.generate config) dir in
  let out = tmp_dir () in
  ignore (Thirteenf_extract.run ~out paths);
  out
;;

let world seed =
  { W.default with W.seed; families = 200; herds = 6; securities = 900; quarters = 3 }
;;

let test_equals_merged () =
  let events = ref 0 in
  let ok =
    List.for_all
      (fun seed ->
         let dir = world_extract (world seed) in
         let t = F.load dir in
         List.for_all
           (fun w ->
              let mine = (F.run t w F.merged).figures
              and theirs = merged_program dir w in
              Array.iter (fun (c : F.counts) -> events := !events + c.events) mine;
              if mine <> theirs
              then
                Printf.eprintf "seed %d: %s, merged %s\n" seed (show mine) (show theirs);
              mine = theirs)
           [ F.Spring; F.Summer ])
      [ 1; 2; 3 ]
  in
  expect
    "the probe's default reading gives the merged program's twenty counts"
    (ok && !events > 1000)
;;

(* Counting a small change as a zero vote cannot move a count while each filer is its own family and files once. *)
let test_zero_votes () =
  let dir = world_extract (world 4) in
  let edit c = { c with Thirteenf_reconcile.below_threshold = Zero_vote } in
  expect
    "omitted and zero votes give the same twenty counts"
    (List.for_all
       (fun w -> merged_program ~edit dir w = merged_program dir w)
       [ F.Spring; F.Summer ])
;;

(* --- Smallest cases ------------------------------------------------------------------------------------ *)

type row =
  { cusip : string
  ; shares : int
  ; discretion : string
  ; other : string
  }

type report =
  { filer : int
  ; period : string
  ; filed : string
  ; number : int (* orders accessions filed the same day *)
  ; form : string
  ; marker : string
  ; kind : string
  ; rows : row list
  }

let q4 = "31-DEC-2024"
let q1 = "31-MAR-2025"
let q2 = "30-JUN-2025"
let row cusip shares = { cusip; shares; discretion = "SOLE"; other = "" }

let report
      ?(number = 0)
      ?(form = "13F-HR")
      ?(marker = "N")
      ?(kind = "13F HOLDINGS REPORT")
      filer
      period
      filed
      rows
  =
  { filer; period; filed; number; form; marker; kind; rows }
;;

let extract reports =
  let dir = tmp_dir () in
  let accession r =
    Printf.sprintf
      "%010d-25-%06d"
      (match String.sub r.period 3 3 with
       | "DEC" -> 1
       | "MAR" -> 2
       | _ -> 3)
      ((r.number * 1000) + r.filer)
  in
  let reports = List.sort (fun a b -> compare (accession a) (accession b)) reports in
  let lines f = String.concat "" (List.map (fun l -> l ^ "\n") f) in
  write_file
    (Filename.concat dir "submissions.tsv")
    (lines
       ("ACCESSION_NUMBER\tFILING_DATE\tSUBMISSIONTYPE\tCIK\tPERIODOFREPORT\tREPORTCALENDARORQUARTER\tISAMENDMENT\tAMENDMENTNO\tAMENDMENTTYPE\tREPORTTYPE\tFORM13FFILENUMBER\tCRDNUMBER\tACCEPTANCE_DATETIME\tRECEIVED_AT"
        :: List.map
             (fun r ->
                String.concat
                  "\t"
                  [ accession r
                  ; r.filed
                  ; r.form
                  ; Printf.sprintf "%010d" r.filer
                  ; r.period
                  ; r.period
                  ; r.marker
                  ; ""
                  ; ""
                  ; r.kind
                  ; ""
                  ; ""
                  ; ""
                  ; ""
                  ])
             reports));
  write_file
    (Filename.concat dir "holdings.tsv")
    (lines
       ("ACCESSION_NUMBER\tINFOTABLE_SK\tNAMEOFISSUER\tTITLEOFCLASS\tCUSIP\tFIGI\tSSHPRNAMT\tSSHPRNAMTTYPE\tPUTCALL\tINVESTMENTDISCRETION\tOTHERMANAGER"
        :: List.concat_map
             (fun r ->
                List.mapi
                  (fun i h ->
                     String.concat
                       "\t"
                       [ accession r
                       ; string_of_int i
                       ; "N"
                       ; "COM"
                       ; h.cusip
                       ; ""
                       ; string_of_int h.shares
                       ; "SH"
                       ; ""
                       ; h.discretion
                       ; h.other
                       ])
                  r.rows)
             reports));
  write_file
    (Filename.concat dir "other_managers.tsv")
    "SOURCE_TABLE\tACCESSION_NUMBER\tSEQUENCENUMBER\tCIK\tFORM13FFILENUMBER\tCRDNUMBER\tNAME\n";
  dir
;;

let filing_day n =
  if n <= 31
  then Printf.sprintf "%02d-JUL-2025" n
  else Printf.sprintf "%02d-AUG-2025" (n - 31)
;;

let x = "XAAAAAAAA"

(* [n] positions nobody else holds, unchanged between quarters: they give the filer its rows and a median of one. *)
let own ?(shares = 100) filer n =
  List.init n (fun i -> row (Printf.sprintf "%02d%04d000" filer i) shares)
;;

(* Filer 1 votes on [x] on day 5 and filer 3 on [late]; the odd filer 2 decides whether day 6 has the crossing that
   filer 3 then confirms. Counted: one decided, correct event. Not counted: a crossing on filer 3's own day with
   nobody left to confirm it. In spring all three are ordinary, so spring never tells the readings apart. *)
let counted = 1, 1, 1, 1, 0
let not_counted = 1, 0, 0, 0, 0
let none = 0, 0, 0, 0, 0

let ordinary ?(ratio = 2) filer day_q2 =
  [ report filer q4 "10-FEB-2025" (row x 100 :: own filer 30)
  ; report filer q1 "10-APR-2025" (row x 200 :: own filer 30)
  ; report
      filer
      q2
      (filing_day day_q2)
      (row x (if ratio = 2 then 400 else 100) :: own filer 30)
  ]
;;

let around ?ratio ?(late = 10) odd =
  extract (ordinary ?ratio 1 5 @ odd @ ordinary ?ratio 3 late)
;;

(* Filer 2's reports: ordinary until summer's. *)
let q4_2 = report 2 q4 "10-FEB-2025" (row x 100 :: own 2 30)
let q1_2 = report 2 q1 "10-APR-2025" (row x 200 :: own 2 30)
let up = row x 400 :: own 2 30
let flat = row x 200 :: own 2 30
let two ?(filed = filing_day 6) rows = [ q4_2; q1_2; report 2 q2 filed rows ]

(* Exact tenths of a median that doubles place above the line: found by search, not by hand. *)
let rounding above =
  let rec go a b =
    if b > 400
    then failwith "no rounding case"
    else if a > 400
    then go 1 (b + 1)
    else (
      let m = float_of_int (10 * a) /. float_of_int (10 * b)
      and r = float_of_int (11 * a) /. float_of_int (10 * b) in
      if a > b && above r m then a, b else go (a + 1) b)
  in
  go 1 1
;;

let rounded above =
  let a, b = rounding above in
  [ q4_2
  ; report 2 q1 "10-APR-2025" (row x (10 * b) :: own ~shares:(10 * b) 2 30)
  ; report 2 q2 (filing_day 6) (row x (11 * a) :: own ~shares:(10 * a) 2 30)
  ]
;;

(* Reading, extract, then the first convention's summer counts for the merged program and for the reading. *)
let cases =
  let repeat n r = List.init n (fun _ -> r) in
  [ ( "positive_rows_only"
    , "zero-share rows push a filer past 300"
    , (fun () ->
        around (two (up @ List.map (fun r -> { r with shares = 0 }) (own 9 290))))
    , not_counted
    , counted )
  ; ( "positive_rows_only"
    , "zero-share rows lift a filer to 20"
    , (fun () ->
        around
          (two
             ((row x 400 :: own 2 17)
              @ List.map (fun r -> { r with shares = 0 }) (own 9 2))))
    , counted
    , not_counted )
  ; ( "distinct_securities"
    , "many lots of few securities"
    , (fun () -> around (two (up @ repeat 290 (List.hd (own 2 1)))))
    , not_counted
    , counted )
  ; ( "other_manager_none"
    , "other-manager field reads 0"
    , (fun () ->
        let zero = List.map (fun r -> { r with other = "0" }) in
        around
          [ q4_2
          ; report 2 q1 "10-APR-2025" (zero flat)
          ; report 2 q2 (filing_day 6) (zero up)
          ])
    , not_counted
    , counted )
  ; ( "rows_21"
    , "exactly 20 rows"
    , (fun () -> around (two (row x 400 :: own 2 19)))
    , counted
    , not_counted )
  ; ( "rows_299"
    , "exactly 300 rows"
    , (fun () -> around (two (up @ own 9 269)))
    , counted
    , not_counted )
  ; ( "prior_999"
    , "exactly 1,000 prior rows"
    , (fun () ->
        around
          [ q4_2
          ; report 2 q1 "10-APR-2025" (flat @ own 9 969)
          ; report 2 q2 (filing_day 6) up
          ])
    , counted
    , not_counted )
  ; ( "continuing_16"
    , "exactly 15 continuing"
    , (fun () -> around (two ((row x 400 :: own 2 14) @ own 9 10)))
    , counted
    , not_counted )
  ; ( "inclusive_10"
    , "a change of exactly 10%"
    , (fun () -> around (two (row x 220 :: own 2 30)))
    , not_counted
    , counted )
  ; ( "excess_over_median"
    , "median 2, one position at 2.15"
    , (fun () -> around (two (row x 430 :: own ~shares:200 2 30)))
    , not_counted
    , counted )
  ; ( "float_product"
    , "exactly 1.1 times a median that rounds"
    , (fun () -> around (rounded (fun r m -> r > 1.1 *. m)))
    , not_counted
    , counted )
  ; ( "float_quotient"
    , "exactly 1.1 times a median that rounds"
    , (fun () -> around (rounded (fun r m -> r /. m > 1.1)))
    , not_counted
    , counted )
  ; ( "float_percent"
    , "a change of exactly 10%"
    , (fun () -> around (two (row x 220 :: own 2 30)))
    , not_counted
    , counted )
  ; ( "median_lower"
    , "half at 1, half at 1.2"
    , (fun () ->
        around
          (two
             (row x 240
              :: List.mapi
                   (fun i r -> if i < 15 then r else { r with shares = 120 })
                   (own 2 29))))
    , not_counted
    , counted )
  ; ( "median_upper"
    , "half at 1, half at 1.2"
    , (fun () ->
        around
          ~ratio:1
          (two
             (row x 200
              :: List.mapi
                   (fun i r -> if i < 14 then r else { r with shares = 120 })
                   (own 2 29))))
    , not_counted
    , counted )
  ; ( "prior_any_quarter"
    , "no March report, one for December"
    , (fun () -> around [ q4_2; report 2 q2 (filing_day 6) up ])
    , not_counted
    , counted )
  ; ( "prior_own_archive"
    , "March report filed in June"
    , (fun () ->
        around [ q4_2; report 2 q1 "10-JUN-2025" flat; report 2 q2 (filing_day 6) up ])
    , counted
    , not_counted )
  ; ( "prior_same_day"
    , "March and June reports filed the same day"
    , (fun () ->
        around [ q4_2; report 2 q1 (filing_day 6) flat; report 2 q2 (filing_day 6) up ])
    , not_counted
    , counted )
  ; ( "prior_any_day"
    , "March report filed after June's"
    , (fun () ->
        around [ q4_2; report 2 q1 (filing_day 8) flat; report 2 q2 (filing_day 6) up ])
    , not_counted
    , counted )
  ; ( "prior_latest"
    , "two March originals"
    , (fun () ->
        around
          [ q4_2
          ; q1_2
          ; report ~number:1 2 q1 "20-APR-2025" up
          ; report 2 q2 (filing_day 6) up
          ])
    , counted
    , not_counted )
  ; ( "current_same_day_last"
    , "two June originals the same day"
    , (fun () -> around (two up @ [ report ~number:1 2 q2 (filing_day 6) flat ]))
    , counted
    , not_counted )
  ; ( "current_latest"
    , "a second June original later"
    , (fun () -> around (two up @ [ report ~number:1 2 q2 (filing_day 20) up ]))
    , counted
    , not_counted )
  ; ( "form_type_only"
    , "a 13F-HR marked as an amendment"
    , (fun () -> around [ q4_2; q1_2; report ~marker:"Y" 2 q2 (filing_day 6) up ])
    , not_counted
    , counted )
  ; ( "form_type_only"
    , "a 13F-HR whose cover is a notice, then the holdings"
    , (fun () ->
        around
          [ q4_2
          ; q1_2
          ; report ~kind:"13F NOTICE" 2 q2 (filing_day 4) []
          ; report ~number:1 2 q2 (filing_day 6) up
          ])
    , counted
    , not_counted )
  ; ( "report_type_ignored"
    , "a 13F-HR whose cover is a notice, then the holdings"
    , (fun () ->
        around
          [ q4_2
          ; q1_2
          ; report ~kind:"13F NOTICE" 2 q2 (filing_day 4) []
          ; report ~number:1 2 q2 (filing_day 6) up
          ])
    , counted
    , not_counted )
  ; ( "early_report_wins"
    , "a report for June dated 10 June"
    , (fun () -> around (two up @ [ report ~number:1 2 q2 "10-JUN-2025" up ]))
    , counted
    , not_counted )
  ; ( "early_report_opens"
    , "the same, so day 5 already crosses"
    , (fun () -> around ~late:13 (two up @ [ report ~number:1 2 q2 "10-JUN-2025" up ]))
    , counted
    , not_counted )
  ; ( "days_to_41"
    , "a crossing on day 42"
    , (fun () -> around ~late:45 (two ~filed:(filing_day 42) up))
    , counted
    , none )
  ; ( "days_to_43"
    , "a crossing on day 43"
    , (fun () -> around ~late:45 (two ~filed:(filing_day 43) up))
    , none
    , counted )
  ; ( "outcome_6"
    , "seven days later"
    , (fun () -> around ~late:13 (two up))
    , counted
    , not_counted )
  ; ( "outcome_8"
    , "eight days later"
    , (fun () -> around ~late:14 (two up))
    , not_counted
    , counted )
  ; ( "within_day"
    , "an up and a down vote the same day"
    , (fun () ->
        around
          (two up
           @ [ report 4 q1 "10-APR-2025" (row x 200 :: own 4 30)
             ; report 4 q2 (filing_day 6) (row x 100 :: own 4 30)
             ]))
    , not_counted
    , counted )
  ; ( "exit_if_unlisted"
    , "a position moved to shared discretion"
    , (fun () ->
        around ~ratio:1 (two ({ (row x 200) with discretion = "DFND" } :: own 2 30)))
    , counted
    , not_counted )
  ; ( "duplicates_once"
    , "one position on two equal rows"
    , (fun () -> around (two (row x 200 :: flat)))
    , counted
    , not_counted )
  ; ( "duplicates_last"
    , "one position on two equal rows"
    , (fun () -> around (two (row x 200 :: flat)))
    , counted
    , not_counted )
  ; ( "identifier_as_filed"
    , "June identifiers in small letters"
    , (fun () ->
        around
          (two (List.map (fun r -> { r with cusip = String.lowercase_ascii r.cusip }) up)))
    , counted
    , none )
  ; ( "identifier_any_shape"
    , "a crossing on a CUSIP of eight characters"
    , (fun () ->
        let short r = if r.cusip = x then { r with cusip = "XAAAAAAA" } else r in
        let all l = List.map (fun r -> { r with rows = List.map short r.rows }) l in
        extract (all (ordinary 1 5 @ two up @ ordinary 3 10)))
    , none
    , counted )
  ; ( "identifier_first_six"
    , "another class of the same issuer"
    , (fun () ->
        let other = "XAAAAAB11" in
        around
          [ q4_2
          ; report 2 q1 "10-APR-2025" (row other 200 :: own 2 30)
          ; report 2 q2 (filing_day 6) (row other 400 :: own 2 30)
          ])
    , not_counted
    , counted )
  ; ( "identifier_no_placeholder"
    , "a crossing on 000000000"
    , (fun () ->
        let zero r = if r.cusip = x then { r with cusip = "000000000" } else r in
        let all l = List.map (fun r -> { r with rows = List.map zero r.rows }) l in
        extract (all (ordinary 1 5 @ two up @ ordinary 3 10)))
    , counted
    , none )
  ]
;;

let test_cases () =
  List.iter
    (fun (key, name, build, merged, reading) ->
       let dir = build () in
       let t = F.load dir in
       let o = (List.find (fun (r : F.reading) -> r.key = key) F.readings).options in
       let first (r : F.run) =
         let c = r.figures.(0) in
         c.events, c.decided, c.adjusted, c.raw, c.ties
       in
       let base = F.run t Summer F.merged
       and changed = F.run t Summer o in
       let spring = F.run t Spring F.merged in
       let same_spring =
         (* These change identifiers in every quarter. *)
         (String.starts_with ~prefix:"identifier_" key && key <> "identifier_as_filed")
         || ((F.run t Spring o).figures = spring.figures && first spring <> none)
       in
       let program = merged_program dir Summer in
       (* The merged program's positive-row conventions are this probe's positive_rows_only. *)
       let twin =
         key <> "positive_rows_only"
         || List.for_all
              (fun w ->
                 merged_program ~suffix:"_positive_rows" dir w = (F.run t w o).figures)
              [ F.Summer; F.Spring ]
       in
       let rebuilt =
         List.for_all
           (fun w -> rebuild_program dir w = (F.run t w F.rebuilt).figures)
           [ F.Summer; F.Spring ]
       in
       if not rebuilt then Printf.eprintf "%s: the rebuild gives other counts\n" name;
       let ok =
         twin
         && rebuilt
         && first base = merged
         && first changed = reading
         && base.figures = program
         && spring.figures = merged_program dir Spring
         && same_spring
       in
       if not ok
       then
         Printf.eprintf
           "%s: merged %s (program %s), reading %s, spring same %b\n"
           name
           (show base.figures)
           (show program)
           (show changed.figures)
           same_spring;
       expect (Printf.sprintf "%s: %s" key name) ok)
    cases;
  expect
    "every reading has a smallest case"
    (List.for_all
       (fun (r : F.reading) -> List.exists (fun (k, _, _, _, _) -> k = r.key) cases)
       F.readings)
;;

(* A reading of entries and exits alone leaves both continuing-only conventions as they are. *)
let test_moves_only () =
  let t = F.load (world_extract (world 5)) in
  let o =
    (List.find (fun (r : F.reading) -> r.key = "exit_if_unlisted") F.readings).options
  in
  let d = F.sub (F.run t Summer o).figures (F.run t Summer F.merged).figures in
  let zero = { F.events = 0; decided = 0; adjusted = 0; raw = 0; ties = 0 } in
  expect
    "exit_if_unlisted moves nothing in the continuing-only conventions"
    (d.(0) <> zero && d.(2) = zero && d.(3) = zero)
;;

(* --- Refusals and output ------------------------------------------------------------------------------- *)

let test_output () =
  let dir = around (two up) in
  let t = F.load dir in
  let r = F.report t in
  let text = F.to_markdown t r ^ Yojson.Safe.to_string (F.to_json t r) in
  expect
    "the reports name no filer, accession or security"
    (not (List.exists (contains text) [ "0000000002"; "-25-"; x ]));
  expect
    "sixteen sets of departures, from the merged program to the rebuild"
    (List.length r.subsets = 16
     && (List.hd r.subsets).keys = []
     && (List.hd r.subsets).summer = (F.run t Summer F.merged).figures
     && (List.nth r.subsets 15).keys = F.departures
     && (List.nth r.subsets 15).summer = (F.run t Summer F.rebuilt).figures
     && List.length
          (List.sort_uniq compare (List.map (fun (e : F.tested) -> e.keys) r.subsets))
        = 16);
  let holdings = Filename.concat dir "holdings.tsv" in
  write_file
    holdings
    (String.split_on_char '\t' (read_file holdings)
     |> List.map (fun s -> if s = "400" then "400.5" else s)
     |> String.concat "\t");
  expect "a fractional share count rescales the rest" ((F.load dir).scale = 10);
  raises "a protected date is refused" (fun () ->
    F.load (extract [ report 1 q2 "01-NOV-2026" (own 1 3) ]))
;;

(* Replaces, in one accession, the share count of its first row on [cusip]. *)
let rewrite_shares dir ~accession ~cusip text =
  let path = Filename.concat dir "holdings.tsv" in
  let edit l =
    match String.split_on_char '\t' l with
    | acc :: a :: b :: c :: id :: figi :: _ :: rest when acc = accession && id = cusip ->
      String.concat "\t" (acc :: a :: b :: c :: id :: figi :: text :: rest)
    | _ -> l
  in
  write_file
    path
    (String.concat "\n" (List.map edit (String.split_on_char '\n' (read_file path))))
;;

let positive_rows =
  (List.find (fun (r : F.reading) -> r.key = "positive_rows_only") F.readings).options
;;

(* The three programs' first convention under the recipe's row rule: probe, mm13freconcile, rebuild. *)
let three dir w =
  let t = F.load dir in
  let first (f : F.figures) = f.(0) in
  ( first (F.run t w positive_rows).figures
  , first (merged_program ~suffix:"_positive_rows" dir w)
  , first (rebuild_program dir w)
  , first (F.run t w F.rebuilt).figures )
;;

let agree (a, b, c, d) = a = b && b = c && c = d

(* The desktop's row of 12.34567 shares (audit/context/2026-12-26-wave26-desktop.md): the 301st positive row beside
   300 whole ones and ten zeros. The filer is over the limit whichever program reads it. *)
let test_decimals () =
  let june = "0000000003-25-000002" in
  let zeros = List.map (fun r -> { r with shares = 0 }) (own 9 10) in
  let summer whole =
    around (two ((row x 400 :: own 2 (whole - 1)) @ (row "ZAAAAAAAA" 7 :: zeros)))
  in
  let with_count whole text =
    let dir = summer whole in
    rewrite_shares dir ~accession:june ~cusip:"ZAAAAAAAA" text;
    dir
  in
  let figures (a, _, _, _) =
    let (c : F.counts) = a in
    c.events, c.decided
  in
  List.iter
    (fun text ->
       let over = three (with_count 300 text) Summer
       and inside = three (with_count 299 text) Summer in
       expect
         (Printf.sprintf
            "a 301st row of %s shares excludes the filer in every program"
            text)
         (agree over && figures over = (1, 0));
       expect
         (Printf.sprintf "a 300th row of %s shares keeps the filer in every program" text)
         (agree inside && figures inside = (1, 1)))
    [ "12.34567"; "0.00001"; "12.5"; "7.000000"; "007" ];
  List.iter
    (fun text ->
       let r = three (with_count 300 text) Summer in
       expect
         (Printf.sprintf "a 301st row of %S does not count in any program" text)
         (agree r && figures r = (1, 1)))
    [ "0.00000"; "-5"; "12."; ".5"; "1,000"; "1e3"; "" ];
  (* 440.00001 against a median of one and 400 before is just over 1.1; 440 is a tie with the cut. *)
  let near text =
    let dir = around (two (row x 220 :: own 2 30)) in
    rewrite_shares dir ~accession:june ~cusip:x text;
    three dir Summer
  in
  expect
    "a hundred-thousandth of a share decides a vote in every program"
    (let above = near "220.00001"
     and at = near "220" in
     agree above && agree at && figures above = (1, 1) && figures at = (1, 0));
  (* The other two hold any number of digits; the probe holds eighteen, and says so rather than drop the row. *)
  List.iter
    (fun (name, text) ->
       let dir = with_count 300 text in
       expect
         ("the probe refuses " ^ name)
         (match F.load dir with
          | _ -> false
          | exception F.Refused m -> contains m "too many digits");
       let reconcile = (merged_program ~suffix:"_positive_rows" dir Summer).(0)
       and rebuild = (rebuild_program dir Summer).(0) in
       expect
         ("the other two programs count " ^ name ^ " alike")
         (reconcile = rebuild && (rebuild.events, rebuild.decided) = (1, 0)))
    [ "a count too large to hold", "9999999999999999999"
    ; "more decimals than fit", "0.1234567890123456789"
    ]
;;

(* The desktop's three output findings, on the program itself. *)
let test_program () =
  let data = around (two up) in
  let dir = tmp_dir () in
  let at = Filename.concat dir in
  let run out summary =
    Sys.command
      (Filename.quote_command
         "./mm13fforensic.exe"
         ~stdout:"/dev/null"
         ~stderr:"/dev/null"
         [ "--data"; data; "--out"; out; "--summary"; summary ])
  in
  let entries () = List.sort compare (Array.to_list (Sys.readdir dir)) in
  expect "equal report paths are refused" (run (at "r") (at "r") = 2 && entries () = []);
  expect
    "one file under two names is refused"
    (run (at "r") (Filename.concat (at ".") "r") = 2 && entries () = []);
  expect
    "a summary named as the JSON's partial is refused"
    (run (at "r") (at "r.partial") = 2 && entries () = []);
  write_file (at "r.json") "kept";
  expect
    "an existing JSON is kept"
    (run (at "r.json") (at "r.md") = 2
     && read_file (at "r.json") = "kept"
     && entries () = [ "r.json" ]);
  write_file (at "s.md.partial") "kept";
  expect
    "an existing partial is kept"
    (run (at "s.json") (at "s.md") = 2
     && read_file (at "s.md.partial") = "kept"
     && entries () = [ "r.json"; "s.md.partial" ]);
  expect
    "two new reports are written"
    (run (at "t.json") (at "t.md") = 0
     && entries () = [ "r.json"; "s.md.partial"; "t.json"; "t.md" ])
;;

let () =
  test_equals_merged ();
  test_zero_votes ();
  test_cases ();
  test_moves_only ();
  test_output ();
  test_decimals ();
  test_program ();
  finish ()
;;

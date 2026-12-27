(* Thirteenf (PR20) under generated synthetic extracts: invented accessions, CIKs, CUSIPs and share counts, all
   dated in early 2025. Reordering, truncation, byte damage and hostile fields must leave the result unchanged or
   end in a typed exclusion or Fatal; the clock and date readers must agree with independent oracles. *)

open Adv13f
module T = Thirteenf

let sub_header =
  "ACCESSION_NUMBER\tFILING_DATE\tSUBMISSIONTYPE\tCIK\tPERIODOFREPORT\tISAMENDMENT\tAMENDMENTNO\tAMENDMENTTYPE\tREPORTTYPE\tACCEPTANCE_DATETIME\tRECEIVED_AT"
;;

let hold_header =
  "ACCESSION_NUMBER\tINFOTABLE_SK\tNAMEOFISSUER\tTITLEOFCLASS\tCUSIP\tSSHPRNAMT\tSSHPRNAMTTYPE\tPUTCALL\tINVESTMENTDISCRETION\tOTHERMANAGER"
;;

(* The standard CUSIP check digit, written from the published rule rather than copied from Thirteenf. *)
let with_check base =
  let v ch =
    match ch with
    | '0' .. '9' -> Char.code ch - 48
    | c -> Char.code c - 55
  in
  let sum = ref 0 in
  String.iteri
    (fun i ch ->
       let x = v ch * if i mod 2 = 1 then 2 else 1 in
       sum := !sum + (x / 10) + (x mod 10))
    base;
  base ^ string_of_int ((10 - (!sum mod 10)) mod 10)
;;

let cusips = List.init 10 (fun i -> with_check (Printf.sprintf "Q%dSYN%03d" i (7 * i)))

type filing =
  { acc : string
  ; fields : string list (* submission row after the accession *)
  ; rows : string list (* holdings rows *)
  }

let tsv header rows = String.concat "\n" (header :: rows) ^ "\n"

let gen st n =
  let sk = ref 0 in
  List.init n (fun k ->
    let acc = Printf.sprintf "0009999999-25-%06d" (k + 1) in
    let cik = string_of_int (1000001 + Random.State.int st 6) in
    let d = 3 + Random.State.int st 20 in
    let fd = Printf.sprintf "%02d-FEB-2025" d in
    let amend = Random.State.int st 4 = 0 in
    let ty, isa, ano, aty =
      if amend
      then
        ( "13F-HR/A"
        , "Y"
        , string_of_int (1 + Random.State.int st 3)
        , pick st [ "RESTATEMENT"; "NEW HOLDINGS"; "" ] )
      else "13F-HR", "N", "", ""
    in
    let acc_dt, recv =
      match Random.State.int st 3 with
      | 0 -> "", ""
      | 1 ->
        ( Printf.sprintf
            "202502%02d1%d3000"
            (d + Random.State.int st 2)
            (Random.State.int st 9)
        , "" )
      | _ -> "", Printf.sprintf "2025-02-%02dT2%d:00:00Z" (d + 1) (Random.State.int st 4)
    in
    let fields =
      [ fd; ty; cik; "31-DEC-2024"; isa; ano; aty; "13F HOLDINGS REPORT"; acc_dt; recv ]
    in
    let rows =
      List.init
        (1 + Random.State.int st 6)
        (fun _ ->
           incr sk;
           String.concat
             "\t"
             [ acc
             ; string_of_int !sk
             ; "SYNTHETIC ISSUER"
             ; "COM"
             ; pick st cusips
             ; (if Random.State.int st 12 = 0
                then "12x"
                else string_of_int (1 + Random.State.int st 100_000))
             ; "SH"
             ; ""
             ; pick st [ "SOLE"; "DFND"; "OTR" ]
             ; ""
             ])
    in
    { acc; fields; rows })
;;

let sub_rows fs = List.map (fun f -> String.concat "\t" (f.acc :: f.fields)) fs
let hold_rows fs = List.concat_map (fun f -> f.rows) fs

(* Load both inputs. Exclusions lose their line numbers, which name input positions and so move with reordering. *)
let run subs holds =
  let xs = ref [] in
  let on_exclusion (x : T.exclusion) = xs := { x with x_line = 0; detail = "" } :: !xs in
  let s = T.load_submissions (T.source_of_string subs) ~on_exclusion in
  let hs = ref [] in
  ignore
    (T.stream_holdings
       s
       (T.source_of_string holds)
       ~on_holding:(fun h -> hs := { h with T.line = 0 } :: !hs)
       ~on_exclusion);
  List.sort compare (T.submission_list s), List.sort compare !hs, List.sort compare !xs
;;

let fatal_or_ok f =
  raises_only
    (function
      | T.Fatal _ -> true
      | _ -> false)
    f
;;

let reorder () =
  let st = rng "reorder" in
  let nh = ref 0
  and nx = ref 0
  and nf = ref 0 in
  for w = 1 to 60 do
    let fs = gen st (3 + Random.State.int st 10) in
    let base = run (tsv sub_header (sub_rows fs)) (tsv hold_header (hold_rows fs)) in
    let _, bh, bx = base in
    nh := !nh + List.length bh;
    nx := !nx + List.length bx;
    nf := !nf + List.fold_left (fun a (h : T.holding) -> a + List.length h.flags) 0 bh;
    let subs' = tsv sub_header (shuffle st (sub_rows fs)) in
    check
      (Printf.sprintf "world %d: submission row order changes nothing" w)
      (run subs' (tsv hold_header (hold_rows fs)) = base);
    let inner = List.concat_map (fun f -> shuffle st f.rows) fs |> tsv hold_header in
    check
      (Printf.sprintf "world %d: row order within an accession changes nothing" w)
      (run (tsv sub_header (sub_rows fs)) inner = base);
    let groups = shuffle st fs |> hold_rows |> tsv hold_header in
    check
      (Printf.sprintf
         "world %d: reordered accession groups give Fatal or the same result"
         w)
      (match run (tsv sub_header (sub_rows fs)) groups with
       | r -> r = base
       | exception T.Fatal _ -> true);
    let dup = sub_rows fs @ [ List.hd (sub_rows fs) ] in
    check
      (Printf.sprintf
         "world %d: a verbatim repeated submission row is flagged, nothing else moves"
         w)
      (let subs, hs, xs = run (tsv sub_header dup) (tsv hold_header (hold_rows fs)) in
       let bs, bh, bx = base in
       let drop (s : T.submission) =
         { s with s_flags = List.filter (( <> ) T.Duplicate_submission_row) s.s_flags }
       in
       let excluded =
         List.exists
           (fun (x : T.exclusion) ->
              x.stage = "submission" && x.x_accession = (List.hd fs).acc)
           bx
       in
       List.map drop subs = bs
       && List.length hs = List.length bh
       &&
       if excluded
       then List.for_all (fun x -> List.mem x xs) bx && List.length xs > List.length bx
       else
         xs = bx
         && List.exists
              (fun (s : T.submission) -> List.mem T.Duplicate_submission_row s.s_flags)
              subs)
  done;
  info "60 worlds: %d holdings kept, %d flags on them, %d exclusions" !nh !nf !nx
;;

(* Every damaged input either loads or raises Fatal. *)
let damage () =
  let st = rng "damage" in
  let fs = gen st 12 in
  let subs = tsv sub_header (sub_rows fs)
  and holds = tsv hold_header (hold_rows fs) in
  let cut s = String.sub s 0 (Random.State.int st (String.length s + 1)) in
  let poke s =
    let b = Bytes.of_string s in
    let i = Random.State.int st (Bytes.length b) in
    Bytes.set b i (pick st [ '\t'; '\n'; '\r'; '\000'; '\255'; '"'; '-'; '9'; ' '; 'Z' ]);
    Bytes.to_string b
  in
  let bad = ref 0 in
  for _ = 1 to 300 do
    let s' = if Random.State.bool st then cut subs else poke subs in
    let h' = if Random.State.bool st then cut holds else poke holds in
    if not (fatal_or_ok (fun () -> run s' h')) then incr bad
  done;
  check
    (Printf.sprintf
       "300 truncated or byte-damaged inputs: %d raised other than Fatal"
       !bad)
    (!bad = 0)
;;

(* One field of one filing replaced by a hostile value; [must_fatal] when the value reaches the protected window. *)
let hostile_fields () =
  let st = rng "hostile" in
  let fs = gen st 4 in
  let cases =
    [ 0, "31-APR-2025", false
    ; 0, "29-FEB-2025", false
    ; 0, "00-FEB-2025", false
    ; 0, "2025-02-30", false
    ; 0, "14-FEB-99999", false
    ; 0, "01-NOV-2026", true
    ; 0, "2026-11-01", true
    ; 0, "31-JAN-2027", true
    ; 2, "", false
    ; 2, "99999999999", false
    ; 2, "-5", false
    ; 3, "01-NOV-2026", true
    ; 3, "30-SEP-2026", false
    ; 5, "1" ^ String.make 30 '0', false
    ; 5, "-1", false
    ; 5, "1e3", false
    ; 5, "0", false
    ; 8, "20250309023000", false (* skipped spring hour *)
    ; 8, "20241103013000", false (* repeated autumn hour *)
    ; 8, "20251301000000", false
    ; 8, "20261101000000", true
    ; 9, "2025-02-14T25:00:00Z", false
    ; 9, "2026-11-01T00:00:00Z", true
    ; 9, "2025-02-14T12:00:00", false
    ]
  in
  List.iter
    (fun (col, v, must_fatal) ->
       let f = List.hd fs in
       let f' =
         { f with fields = List.mapi (fun i x -> if i = col then v else x) f.fields }
       in
       let fs' = f' :: List.tl fs in
       let go () =
         run (tsv sub_header (sub_rows fs')) (tsv hold_header (hold_rows fs'))
       in
       let name = Printf.sprintf "submission column %d = %S" (col + 1) v in
       if must_fatal
       then
         check
           (name ^ " is refused with Fatal")
           (match go () with
            | _ -> false
            | exception T.Fatal _ -> true)
       else check (name ^ " loads or raises Fatal") (fatal_or_ok go))
    cases;
  let shares =
    [ ""; "-1"; "1e9"; "nan"; "1.2.3"; "."; String.make 400 '9'; "0"; "0.000000001" ]
  in
  List.iter
    (fun v ->
       let f = List.hd fs in
       let row = String.split_on_char '\t' (List.hd f.rows) in
       let row = String.concat "\t" (List.mapi (fun i x -> if i = 5 then v else x) row) in
       let fs' = { f with rows = row :: List.tl f.rows } :: List.tl fs in
       check
         (Printf.sprintf "SSHPRNAMT %S loads or raises Fatal" v)
         (fatal_or_ok (fun () ->
            run (tsv sub_header (sub_rows fs')) (tsv hold_header (hold_rows fs')))))
    shares
;;

(* Day validity from the Gregorian rule, independent of Thirteenf's own calendar. *)
let leap y = (y mod 4 = 0 && y mod 100 <> 0) || y mod 400 = 0

let days_in y m =
  match m with
  | 2 -> if leap y then 29 else 28
  | 4 | 6 | 9 | 11 -> 30
  | _ -> 31
;;

let months =
  [| "JAN"; "FEB"; "MAR"; "APR"; "MAY"; "JUN"; "JUL"; "AUG"; "SEP"; "OCT"; "NOV"; "DEC" |]
;;

let dates () =
  let st = rng "dates" in
  let bad = ref 0 in
  for _ = 1 to 400 do
    let y = pick st [ 1900; 1999; 2000; 2004; 2023; 2024; 2025; 2100; 2400 ] in
    let m = 1 + Random.State.int st 12 in
    let d = Random.State.int st 33 in
    let expect = d >= 1 && d <= days_in y m in
    let iso = Printf.sprintf "%04d-%02d-%02d" y m d in
    let a = T.parse_date iso
    and b = T.parse_date (Printf.sprintf "%02d-%s-%04d" d months.(m - 1) y) in
    if a <> None <> expect || a <> b || (expect && a <> Some iso) then incr bad
  done;
  check
    (Printf.sprintf
       "parse_date matches the Gregorian rule on 400 dates (%d disagree)"
       !bad)
    (!bad = 0);
  let hostile =
    [ ""
    ; "-"
    ; "--"
    ; "2025-02"
    ; "2025-2-3"
    ; "+025-02-03"
    ; "2025-02-03x"
    ; "03-FEB-25"
    ; "03-FEBRUARY-2025"
    ; "03-feb-2025"
    ; "0x7E9-02-03"
    ; "2025-0x-03"
    ; String.make 10_000 '9'
    ; "\0002025-02-03"
    ]
  in
  check
    "parse_date never raises on hostile strings"
    (List.for_all
       (fun s -> raises_only (fun _ -> false) (fun () -> T.parse_date s))
       hostile)
;;

(* Eastern wall clock: within a day valid hours increase by 3600 s, except one hour skipped in spring and one
   repeated in autumn, which are refused; out-of-range fields are refused, never raised. *)
let clock () =
  let st = rng "clock" in
  let bad = ref 0
  and days = ref 0 in
  for _ = 1 to 500 do
    let y = 2007 + Random.State.int st 19 in
    let m = 1 + Random.State.int st 12 in
    let d = 1 + Random.State.int st (days_in y m) in
    let date = Printf.sprintf "%04d-%02d-%02d" y m d in
    incr days;
    let hrs = List.init 24 (fun h -> T.utc_of_eastern date h 0 0) in
    let ok = List.filter_map Result.to_option hrs in
    let errors = 24 - List.length ok in
    let rec steps = function
      | a :: (b :: _ as tl) -> (b - a) :: steps tl
      | _ -> []
    in
    let gaps = steps ok in
    let fine =
      errors <= 1
      && List.for_all (fun g -> g = 3600 || (errors = 1 && g = 7200)) gaps
      && (errors = 0 || List.mem 7200 gaps || List.length ok = 23)
    in
    if not fine then incr bad
  done;
  check
    (Printf.sprintf
       "Eastern hours step by an hour on %d sampled days (%d odd days)"
       !days
       !bad)
    (!bad = 0);
  let refused (h, mi, s) =
    match T.utc_of_eastern "2025-02-14" h mi s with
    | Error _ -> true
    | Ok _ | (exception _) -> false
  in
  let out = [ -1; 60; 61; min_int; max_int ] in
  check
    "utc_of_eastern refuses out-of-range fields without raising"
    (List.for_all
       refused
       (List.map (fun h -> h, 0, 0) (24 :: out)
        @ List.map (fun m -> 0, m, 0) out
        @ List.map (fun s -> 0, 0, s) out));
  check
    "utc_of_eastern refuses hostile dates without raising"
    (List.for_all
       (fun s ->
          match T.utc_of_eastern s 12 0 0 with
          | Error _ -> true
          | Ok _ -> false
          | exception _ -> false)
       [ ""; "2025-02-30"; "2006-06-01"; "14-FEB-2025x"; "9999999999-01-01" ]);
  check
    "iso_of_utc gives a 20-character instant across 2007-2026"
    (List.for_all
       (fun t -> String.length (T.iso_of_utc t) = 20)
       (List.init 200 (fun _ -> 1_167_609_600 + Random.State.int st 620_000_000)));
  let raised =
    List.filter
      (fun t -> not (raises_only (fun _ -> false) (fun () -> T.iso_of_utc t)))
      hostile_ints
  in
  info
    "iso_of_utc on extreme ints: %d of %d raise"
    (List.length raised)
    (List.length hostile_ints)
;;

(* view_at reads a set of filings: listing them in another order gives the same view. *)
let views () =
  let st = rng "views" in
  let bad = ref 0
  and n = ref 0 in
  for _ = 1 to 80 do
    let fs = gen st 10 in
    let fs =
      List.map
        (fun f ->
           { f with
             fields = List.mapi (fun i x -> if i = 2 then "1000001" else x) f.fields
           })
        fs
    in
    let s =
      T.load_submissions
        (T.source_of_string (tsv sub_header (sub_rows fs)))
        ~on_exclusion:ignore
    in
    let by = Hashtbl.create 16 in
    ignore
      (T.stream_holdings
         s
         (T.source_of_string (tsv hold_header (hold_rows fs)))
         ~on_holding:(fun h ->
           Hashtbl.replace
             by
             h.sub.accession
             (h :: Option.value ~default:[] (Hashtbl.find_opt by h.sub.accession)))
         ~on_exclusion:ignore);
    let filings =
      List.map
        (fun (x : T.submission) ->
           x, List.rev (Option.value ~default:[] (Hashtbl.find_opt by x.accession)))
        (T.submission_list s)
    in
    if filings <> []
    then
      List.iter
        (fun (x : T.submission) ->
           List.iter
             (fun t ->
                incr n;
                let v = T.view_at t filings in
                if T.view_at t (shuffle st filings) <> v then incr bad)
             [ x.availability.lo - 1
             ; x.availability.lo
             ; x.availability.hi
             ; x.availability.hi + 1
             ])
        (T.submission_list s)
  done;
  check
    (Printf.sprintf
       "view_at ignores the order of filings (%d of %d views differ)"
       !bad
       !n)
    (!bad = 0)
;;

let () =
  reorder ();
  damage ();
  hostile_fields ();
  dates ();
  clock ();
  views ();
  finish "adv_13f_ingest"
;;

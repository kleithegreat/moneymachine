(* Price-blind 13F ingestion: thirteenf.mli. Every check here is on what was filed; nothing reads a price. *)

let embargo_start = "2026-11-01"

exception Fatal of string

let fatal fmt = Printf.ksprintf (fun m -> raise (Fatal m)) fmt

(* --- Time ---------------------------------------------------------------------------------------------- *)

type basis =
  | Local_receipt
  | Edgar_acceptance
  | Filing_date_proxy

type availability =
  { basis : basis
  ; lo : int
  ; hi : int
  }

type order =
  | Before
  | After
  | Tie
  | Unordered

let compare_availability a b =
  if a.hi < b.lo
  then Before
  else if b.hi < a.lo
  then After
  else if a.lo = a.hi && b.lo = b.hi && a.lo = b.lo
  then Tie
  else Unordered
;;

let is_leap y = (y mod 4 = 0 && y mod 100 <> 0) || y mod 400 = 0

let days_in_month y = function
  | 2 -> if is_leap y then 29 else 28
  | 4 | 6 | 9 | 11 -> 30
  | _ -> 31
;;

(* Days since 1970-01-01 of a proleptic Gregorian date, and back (H. Hinnant's civil-date algorithms). *)
let days_from_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let mp = (m + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

let civil_from_days z =
  let z = z + 719468 in
  let era = (if z >= 0 then z else z - 146096) / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let d = doy - (((153 * mp) + 2) / 5) + 1 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  (yoe + (era * 400) + if m <= 2 then 1 else 0), m, d
;;

let iso_date (y, m, d) = Printf.sprintf "%04d-%02d-%02d" y m d

(* [s] is a date [parse_date] returned. *)
let ymd s = Scanf.sscanf s "%4d-%2d-%2d" (fun y m d -> y, m, d)

let day_number s =
  let y, m, d = ymd s in
  days_from_civil y m d
;;

let add_days s n = iso_date (civil_from_days (day_number s + n))
let all_digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s

let months =
  [ "JAN"; "FEB"; "MAR"; "APR"; "MAY"; "JUN"; "JUL"; "AUG"; "SEP"; "OCT"; "NOV"; "DEC" ]
;;

let parse_date s =
  let valid y m d =
    if y >= 1900 && m >= 1 && m <= 12 && d >= 1 && d <= days_in_month y m
    then Some (iso_date (y, m, d))
    else None
  in
  let digits n s = String.length s = n && all_digits s in
  match String.split_on_char '-' (String.trim s) with
  | [ y; m; d ] when digits 4 y && digits 2 m && digits 2 d ->
    valid (int_of_string y) (int_of_string m) (int_of_string d)
  | [ d; mon; y ] when digits 2 d && digits 4 y ->
    let mon = String.uppercase_ascii mon in
    let rec index i = function
      | [] -> None
      | x :: _ when x = mon -> Some i
      | _ :: tl -> index (i + 1) tl
    in
    Option.bind (index 1 months) (fun m -> valid (int_of_string y) m (int_of_string d))
  | _ -> None
;;

(* 0 is Sunday; 1970-01-01 was a Thursday. *)
let weekday days = ((((days mod 7) + 7) mod 7) + 4) mod 7

let nth_sunday y m n =
  let first = days_from_civil y m 1 in
  first + ((7 - weekday first) mod 7) + (7 * (n - 1))
;;

(* US Eastern since 2007: daylight time from 02:00 on the second Sunday of March to 02:00 on the first Sunday of
   November, local. *)
let utc_of_eastern date h mi se =
  match parse_date date with
  | None -> Error "invalid date"
  | Some iso ->
    let y, m, d = ymd iso in
    if h < 0 || h > 23 || mi < 0 || mi > 59 || se < 0 || se > 59
    then Error "invalid time"
    else if y < 2007
    then Error "Eastern daylight rules before 2007 are not modelled"
    else (
      let local = (days_from_civil y m d * 86400) + (h * 3600) + (mi * 60) + se in
      let spring = (nth_sunday y 3 2 * 86400) + 7200 in
      let autumn = (nth_sunday y 11 1 * 86400) + 7200 in
      if local >= spring && local < spring + 3600
      then Error "local time skipped by the change to daylight time"
      else if local >= autumn - 3600 && local < autumn
      then Error "local time repeated by the change to standard time"
      else (
        let daylight = local >= spring + 3600 && local < autumn - 3600 in
        Ok (local + if daylight then 4 * 3600 else 5 * 3600)))
;;

let iso_of_utc t =
  let days = if t >= 0 then t / 86400 else ((t + 1) / 86400) - 1 in
  let s = t - (days * 86400) in
  let y, m, d = civil_from_days days in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02dZ"
    y
    m
    d
    (s / 3600)
    (s / 60 mod 60)
    (s mod 60)
;;

let eastern_midnight iso = utc_of_eastern iso 0 0 0

(* --- Columns and lines --------------------------------------------------------------------------------- *)

let submission_columns =
  ( [ "ACCESSION_NUMBER"
    ; "FILING_DATE"
    ; "SUBMISSIONTYPE"
    ; "CIK"
    ; "PERIODOFREPORT"
    ; "ISAMENDMENT"
    ; "AMENDMENTNO"
    ; "AMENDMENTTYPE"
    ; "REPORTTYPE"
    ]
  , [ "REPORTCALENDARORQUARTER"
    ; "FORM13FFILENUMBER"
    ; "CRDNUMBER"
    ; "ACCEPTANCE_DATETIME"
    ; "RECEIVED_AT"
    ] )
;;

let holding_columns =
  ( [ "ACCESSION_NUMBER"
    ; "INFOTABLE_SK"
    ; "NAMEOFISSUER"
    ; "TITLEOFCLASS"
    ; "CUSIP"
    ; "SSHPRNAMT"
    ; "SSHPRNAMTTYPE"
    ; "PUTCALL"
    ; "INVESTMENTDISCRETION"
    ; "OTHERMANAGER"
    ]
  , [ "FIGI" ] )
;;

let split_columns = [ "CUSIP"; "EX_DATE"; "RATIO_NUM"; "RATIO_DEN" ], []

type source = unit -> string option

let strip_cr l =
  let n = String.length l in
  if n > 0 && l.[n - 1] = '\r' then String.sub l 0 (n - 1) else l
;;

let bom = "\xEF\xBB\xBF"

let cleaned next =
  let first = ref true in
  fun () ->
    Option.map
      (fun l ->
         let l = strip_cr l in
         if !first && String.starts_with ~prefix:bom l
         then (
           first := false;
           String.sub l 3 (String.length l - 3))
         else (
           first := false;
           l))
      (next ())
;;

let source_of_channel ic = cleaned (fun () -> In_channel.input_line ic)

let source_of_string s =
  let lines = ref (String.split_on_char '\n' s) in
  cleaned (fun () ->
    match !lines with
    | [] | [ "" ] -> None
    | l :: tl ->
      lines := tl;
      Some l)
;;

(* A reader over a validated header: the next non-blank row as trimmed fields, with its 1-based line number. *)
type reader =
  { src : source
  ; width : int
  ; index : (string, int) Hashtbl.t
  ; mutable line : int
  }

let open_reader ~what (required, optional) src =
  match src () with
  | None -> fatal "%s: empty input, no header" what
  | Some h ->
    let names =
      List.map
        (fun c -> String.uppercase_ascii (String.trim c))
        (String.split_on_char '\t' h)
    in
    let index = Hashtbl.create 16 in
    List.iteri
      (fun i n ->
         if n = "VALUE"
         then
           fatal "%s: VALUE (market value) column present; strip it before ingestion" what
         else if not (List.mem n required || List.mem n optional)
         then fatal "%s: column %S is not allowlisted" what n
         else if Hashtbl.mem index n
         then fatal "%s: column %S repeats" what n
         else Hashtbl.replace index n i)
      names;
    List.iter
      (fun n ->
         if not (Hashtbl.mem index n) then fatal "%s: required column %S missing" what n)
      required;
    { src; width = List.length names; index; line = 1 }
;;

(* [`Row (line, get, accession_field)] or [`Short (line, first_field)] for a row of the wrong width. *)
let rec next_row r =
  match r.src () with
  | None -> None
  | Some l ->
    r.line <- r.line + 1;
    if String.trim l = ""
    then next_row r
    else (
      let cols = Array.of_list (String.split_on_char '\t' l) in
      if Array.length cols <> r.width
      then Some (`Short (r.line, String.trim cols.(0)))
      else
        Some
          (`Row
              ( r.line
              , fun n ->
                  match Hashtbl.find_opt r.index n with
                  | Some i -> String.trim cols.(i)
                  | None -> "" )))
;;

(* --- Records ------------------------------------------------------------------------------------------- *)

type amendment_kind =
  | Restatement
  | New_holdings
  | Unspecified of string

type amendment =
  | Original
  | Amendment of
      { number : int option
      ; kind : amendment_kind
      }

type report_type =
  | Holdings_report
  | Notice
  | Combination_report

type flag =
  | Unknown_receipt
  | Availability_tie
  | Simultaneous_filing
  | Is_amendment
  | Amendment_ambiguous
  | Amendment_without_prior_original
  | Multiple_originals
  | Report_type_mismatch
  | Period_mismatch
  | Period_not_quarter_end
  | Duplicate_submission_row
  | Cusip_check_digit
  | Cusip_placeholder
  | Duplicate_row
  | Duplicate_key
  | Duplicate_row_id
  | Identity_conflict
  | Other_manager_unparsed
  | Split_uncertain
  | Split_unchecked

let flag_code = function
  | Unknown_receipt -> "unknown_receipt"
  | Availability_tie -> "availability_tie"
  | Simultaneous_filing -> "simultaneous_filing"
  | Is_amendment -> "amendment"
  | Amendment_ambiguous -> "amendment_ambiguous"
  | Amendment_without_prior_original -> "amendment_without_prior_original"
  | Multiple_originals -> "multiple_originals"
  | Report_type_mismatch -> "report_type_mismatch"
  | Period_mismatch -> "period_mismatch"
  | Period_not_quarter_end -> "period_not_quarter_end"
  | Duplicate_submission_row -> "duplicate_submission_row"
  | Cusip_check_digit -> "cusip_check_digit"
  | Cusip_placeholder -> "cusip_placeholder"
  | Duplicate_row -> "duplicate_row"
  | Duplicate_key -> "duplicate_key"
  | Duplicate_row_id -> "duplicate_row_id"
  | Identity_conflict -> "identity_conflict"
  | Other_manager_unparsed -> "other_manager_unparsed"
  | Split_uncertain -> "split_uncertain"
  | Split_unchecked -> "split_unchecked"
;;

(* Constant constructors compare in declaration order, so flag lists stay in one canonical order. *)
let norm_flags l = List.sort_uniq compare l

type submission =
  { accession : string
  ; cik : string
  ; submission_type : string
  ; period : string
  ; filing_date : string
  ; report_type : report_type
  ; amendment : amendment
  ; file_number : string
  ; crd : string
  ; availability : availability
  ; edgar_accepted : int option
  ; local_received : int option
  ; s_flags : flag list
  }

type put_call =
  | No_option
  | Put
  | Call

type discretion =
  | Sole
  | Defined
  | Other

type holding =
  { sub : submission
  ; line : int
  ; row_sk : string
  ; issuer : string
  ; class_title : string
  ; cusip : string
  ; figi : string
  ; shares : string
  ; principal : bool
  ; put_call : put_call
  ; discretion : discretion
  ; other_managers_raw : string
  ; other_managers : int list option
  ; flags : flag list
  }

type reason =
  | Malformed_row
  | Bad_accession
  | Bad_cik
  | Bad_date
  | Submission_type_unsupported
  | Report_type_unsupported
  | Filed_before_period_end
  | Acceptance_inconsistent
  | Receipt_inconsistent
  | Conflicting_submission_rows
  | Unknown_accession
  | Submission_excluded
  | Holdings_on_notice
  | Cusip_malformed
  | Shares_malformed
  | Share_type_malformed
  | Put_call_malformed
  | Discretion_malformed
  | Split_malformed
  | Amendment_number_out_of_range

let reason_code = function
  | Malformed_row -> "malformed_row"
  | Bad_accession -> "bad_accession"
  | Bad_cik -> "bad_cik"
  | Bad_date -> "bad_date"
  | Submission_type_unsupported -> "submission_type_unsupported"
  | Report_type_unsupported -> "report_type_unsupported"
  | Filed_before_period_end -> "filed_before_period_end"
  | Acceptance_inconsistent -> "acceptance_inconsistent"
  | Receipt_inconsistent -> "receipt_inconsistent"
  | Conflicting_submission_rows -> "conflicting_submission_rows"
  | Unknown_accession -> "unknown_accession"
  | Submission_excluded -> "submission_excluded"
  | Holdings_on_notice -> "holdings_on_notice"
  | Cusip_malformed -> "cusip_malformed"
  | Shares_malformed -> "shares_malformed"
  | Share_type_malformed -> "share_type_malformed"
  | Put_call_malformed -> "put_call_malformed"
  | Discretion_malformed -> "discretion_malformed"
  | Split_malformed -> "split_malformed"
  | Amendment_number_out_of_range -> "amendment_number_out_of_range"
;;

type exclusion =
  { stage : string
  ; x_line : int
  ; x_accession : string
  ; reason : reason
  ; detail : string
  }

let exclusion_to_json x =
  `Assoc
    [ "stage", `String x.stage
    ; "line", `Int x.x_line
    ; "accession", `String x.x_accession
    ; "reason", `String (reason_code x.reason)
    ; "detail", `String x.detail
    ]
;;

(* --- Submissions --------------------------------------------------------------------------------------- *)

let valid_accession a =
  String.length a = 20
  && a.[10] = '-'
  && a.[13] = '-'
  && all_digits (String.sub a 0 10)
  && all_digits (String.sub a 11 2)
  && all_digits (String.sub a 14 6)
;;

(* Refuse the whole input on a protected-window date; the message carries the line, never the row. *)
let guard ~what line d =
  if d >= embargo_start
  then
    fatal
      "%s line %d: date in the protected forward window (on or after %s); filter the \
       input before ingestion"
      what
      line
      embargo_start
;;

(* EDGAR acceptance, Eastern: [YYYYMMDDHHMMSS] or [YYYY-MM-DD HH:MM:SS] (or with [T]). *)
let parse_acceptance s =
  let ok d h mi se =
    match parse_date d with
    | Some iso -> Some (iso, h, mi, se)
    | None -> None
  in
  match String.length s with
  | 14 when all_digits s ->
    let n i k = int_of_string (String.sub s i k) in
    ok
      (Printf.sprintf "%s-%s-%s" (String.sub s 0 4) (String.sub s 4 2) (String.sub s 6 2))
      (n 8 2)
      (n 10 2)
      (n 12 2)
  | 19 when (s.[10] = ' ' || s.[10] = 'T') && s.[13] = ':' && s.[16] = ':' ->
    let n i = String.sub s i 2 in
    if all_digits (n 11) && all_digits (n 14) && all_digits (n 17)
    then
      ok
        (String.sub s 0 10)
        (int_of_string (n 11))
        (int_of_string (n 14))
        (int_of_string (n 17))
    else None
  | _ -> None
;;

(* Local receipt, UTC: [YYYY-MM-DDTHH:MM:SSZ]. *)
let parse_receipt s =
  if String.length s = 20 && s.[10] = 'T' && s.[13] = ':' && s.[16] = ':' && s.[19] = 'Z'
  then (
    let n i = String.sub s i 2 in
    match parse_date (String.sub s 0 10) with
    | Some iso when all_digits (n 11) && all_digits (n 14) && all_digits (n 17) ->
      let h = int_of_string (n 11)
      and mi = int_of_string (n 14)
      and se = int_of_string (n 17) in
      if h > 23 || mi > 59 || se > 59
      then None
      else Some (iso, (day_number iso * 86400) + (h * 3600) + (mi * 60) + se)
    | _ -> None)
  else None
;;

let quarter_end p =
  match String.sub p 5 5 with
  | "03-31" | "06-30" | "09-30" | "12-31" -> true
  | _ -> false
;;

(* One submission row: [Ok (normalized fields, submission without contextual flags)] or [Error]. *)
let parse_submission line get =
  let ( let* ) = Result.bind in
  let err r fmt = Printf.ksprintf (fun d -> Error (r, d)) fmt in
  let guard = guard ~what:"submissions" line in
  let acc = get "ACCESSION_NUMBER" in
  (* Dates first, so every protected-window row refuses the input before any other check. *)
  let fd = parse_date (get "FILING_DATE") in
  let per = parse_date (get "PERIODOFREPORT") in
  Option.iter guard fd;
  Option.iter guard per;
  let acc_raw = get "ACCEPTANCE_DATETIME" in
  let acceptance = if acc_raw = "" then None else Some (parse_acceptance acc_raw) in
  Option.iter (Option.iter (fun (d, _, _, _) -> guard d)) acceptance;
  let recv_raw = get "RECEIVED_AT" in
  let receipt = if recv_raw = "" then None else Some (parse_receipt recv_raw) in
  Option.iter (Option.iter (fun (d, _) -> guard d)) receipt;
  let* () = if valid_accession acc then Ok () else err Bad_accession "accession %S" acc in
  let cik_raw = get "CIK" in
  let* cik =
    if all_digits cik_raw && String.length cik_raw <= 10
    then Ok (Printf.sprintf "%010d" (int_of_string cik_raw))
    else err Bad_cik "CIK %S" cik_raw
  in
  let* fd = Option.to_result ~none:(Bad_date, "FILING_DATE") fd in
  let* per = Option.to_result ~none:(Bad_date, "PERIODOFREPORT") per in
  let* () =
    if fd > per then Ok () else err Filed_before_period_end "filed %s, period %s" fd per
  in
  let ty = String.uppercase_ascii (get "SUBMISSIONTYPE") in
  let* () =
    match ty with
    | "13F-HR" | "13F-HR/A" | "13F-NT" | "13F-NT/A" -> Ok ()
    | _ -> err Submission_type_unsupported "type %S" ty
  in
  let* report_type =
    match String.uppercase_ascii (get "REPORTTYPE") with
    | "13F HOLDINGS REPORT" -> Ok Holdings_report
    | "13F NOTICE" -> Ok Notice
    | "13F COMBINATION REPORT" -> Ok Combination_report
    | r -> err Report_type_unsupported "report type %S" r
  in
  (* Availability: the proxy window always (it also bounds receipt), then the best known point. *)
  let* proxy =
    match eastern_midnight (add_days fd (-7)), eastern_midnight (add_days fd 1) with
    | Ok lo, Ok next -> Ok { basis = Filing_date_proxy; lo; hi = next - 1 }
    | _ -> err Bad_date "filing date %s outside the modelled Eastern calendar" fd
  in
  let* accepted =
    match acceptance with
    | None -> Ok None
    | Some None -> err Acceptance_inconsistent "malformed %S" acc_raw
    | Some (Some (d, h, mi, se)) ->
      if d > fd || d < add_days fd (-7)
      then err Acceptance_inconsistent "accepted %s, filing date %s" d fd
      else (
        match utc_of_eastern d h mi se with
        | Ok t -> Ok (Some t)
        | Error e -> err Acceptance_inconsistent "%s" e)
  in
  let* received =
    match receipt with
    | None -> Ok None
    | Some None -> err Receipt_inconsistent "malformed %S" recv_raw
    | Some (Some (_, t)) ->
      (match accepted with
       | Some a when t < a -> err Receipt_inconsistent "received before EDGAR acceptance"
       | _ when t < proxy.lo ->
         err Receipt_inconsistent "received before the filing-date window"
       | _ -> Ok (Some t))
  in
  let availability =
    match received, accepted with
    | Some t, _ -> { basis = Local_receipt; lo = t; hi = t }
    | None, Some t -> { basis = Edgar_acceptance; lo = t; hi = t }
    | None, None -> proxy
  in
  let is_a = String.ends_with ~suffix:"/A" ty in
  let marker = String.uppercase_ascii (get "ISAMENDMENT") in
  let number_raw = get "AMENDMENTNO" in
  (* Bounded before conversion: an all-digit field longer than an int would make [int_of_string] raise. Leading
     zeros are padding, not size. *)
  let* number =
    if not (all_digits number_raw)
    then Ok None
    else (
      let n = String.length number_raw in
      let rec first i = if i < n - 1 && number_raw.[i] = '0' then first (i + 1) else i in
      let i = first 0 in
      if n - i > 9
      then
        err Amendment_number_out_of_range "AMENDMENTNO has %d significant digits" (n - i)
      else Ok (Some (int_of_string (String.sub number_raw i (n - i)))))
  in
  let kind_raw = String.uppercase_ascii (get "AMENDMENTTYPE") in
  let marker_conflict =
    match marker with
    | "Y" -> not is_a
    | "N" -> is_a
    | "" -> false
    | _ -> true
  in
  let amended = is_a || marker = "Y" in
  let amendment, a_flags =
    if amended
    then (
      let kind =
        match kind_raw with
        | "RESTATEMENT" -> Restatement
        | "NEW HOLDINGS" -> New_holdings
        | k -> Unspecified k
      in
      let ambiguous =
        marker_conflict
        || (number_raw <> "" && number = None)
        ||
        match kind with
        | Unspecified _ -> true
        | _ -> false
      in
      ( Amendment { number; kind }
      , Is_amendment :: (if ambiguous then [ Amendment_ambiguous ] else []) ))
    else
      ( Original
      , if marker_conflict || kind_raw <> "" || number_raw <> ""
        then [ Amendment_ambiguous ]
        else [] )
  in
  let notice_type = String.starts_with ~prefix:"13F-NT" ty in
  let period_cal = get "REPORTCALENDARORQUARTER" in
  let flags =
    a_flags
    @ (if notice_type <> (report_type = Notice) then [ Report_type_mismatch ] else [])
    @ (if period_cal <> "" && parse_date period_cal <> Some per
       then [ Period_mismatch ]
       else [])
    @ (if quarter_end per then [] else [ Period_not_quarter_end ])
    @ if availability.basis = Filing_date_proxy then [ Unknown_receipt ] else []
  in
  let normalized =
    String.concat "\t" (List.map get (fst submission_columns @ snd submission_columns))
  in
  Ok
    ( normalized
    , { accession = acc
      ; cik
      ; submission_type = ty
      ; period = per
      ; filing_date = fd
      ; report_type
      ; amendment
      ; file_number = get "FORM13FFILENUMBER"
      ; crd = get "CRDNUMBER"
      ; availability
      ; edgar_accepted = accepted
      ; local_received = received
      ; s_flags = flags
      } )
;;

type submissions =
  { by_acc : (string, submission) Hashtbl.t
  ; excluded : (string, unit) Hashtbl.t
  ; ordered : submission list
  ; sub_exclusions : (string, int) Hashtbl.t
  }

let bump tbl k =
  Hashtbl.replace tbl k (1 + Option.value ~default:0 (Hashtbl.find_opt tbl k))
;;

let by_availability a b =
  compare
    (a.availability.lo, a.availability.hi, a.accession)
    (b.availability.lo, b.availability.hi, b.accession)
;;

(* Flags that look at other filings use only filings not certainly later than the flagged one. *)
let contextual_flags subs =
  let extra = Hashtbl.create 64 in
  let add s f =
    Hashtbl.replace
      extra
      s.accession
      (f :: Option.value ~default:[] (Hashtbl.find_opt extra s.accession))
  in
  (* Simultaneous filings: another filing's point availability is the same second. Proxy intervals are left out:
     their order against anything nearby is already uncertain, and [Unknown_receipt] says so. *)
  let points = Hashtbl.create 64 in
  List.iter
    (fun s -> if s.availability.lo = s.availability.hi then bump points s.availability.lo)
    subs;
  List.iter
    (fun s ->
       let a = s.availability in
       if a.lo = a.hi && Hashtbl.find points a.lo > 1 then add s Simultaneous_filing)
    subs;
  let groups = Hashtbl.create 64 in
  List.iter
    (fun s ->
       let k = s.cik, s.period in
       Hashtbl.replace groups k (s :: Option.value ~default:[] (Hashtbl.find_opt groups k)))
    subs;
  (* Within one CIK and period. Each check asks whether some other filing of the group meets a bound, so it is
     answered from the extreme values of the other filings: sorted for ties, the two least per class otherwise.
     Comparing every pair was quadratic in the group (wiki/systems/thirteenf-scale.md). Positions stand for
     accessions, which are unique among loaded submissions. *)
  Hashtbl.iter
    (fun _ group ->
       let a = Array.of_list group in
       let n = Array.length a in
       let lo i = a.(i).availability.lo
       and hi i = a.(i).availability.hi in
       (* Availability_tie: another filing neither certainly before nor certainly after, i.e. with lo <= this hi
          and hi >= this lo. Sorted by lo, the candidates are a prefix; keep the two largest hi of each prefix. *)
       let order = Array.init n Fun.id in
       Array.stable_sort (fun i j -> compare (lo i) (lo j)) order;
       let best = Array.make n (-1)
       and second = Array.make n (-1) in
       for k = 0 to n - 1 do
         let p = order.(k) in
         let b, s = if k = 0 then -1, -1 else best.(k - 1), second.(k - 1) in
         if b < 0 || hi p > hi b
         then (
           best.(k) <- p;
           second.(k) <- b)
         else if s < 0 || hi p > hi s
         then (
           best.(k) <- b;
           second.(k) <- p)
         else (
           best.(k) <- b;
           second.(k) <- s)
       done;
       let upto x =
         (* how many filings have lo <= x *)
         let rec go l h =
           if l >= h
           then l
           else (
             let m = (l + h) / 2 in
             if lo order.(m) <= x then go (m + 1) h else go l m)
         in
         go 0 n
       in
       let tied i =
         let c = upto (hi i) in
         c > 0
         &&
         let o = if best.(c - 1) <> i then best.(c - 1) else second.(c - 1) in
         o >= 0 && hi o >= lo i
       in
       (* The two least lo per class (None for originals, Some k for amendments numbered k), for "another such filing not
          certainly later", and the least hi of the originals, for "an original certainly earlier". *)
       let least = Hashtbl.create 16 in
       let min_original_hi = ref max_int in
       Array.iteri
         (fun i s ->
            let key =
              match s.amendment with
              | Original ->
                min_original_hi := min !min_original_hi (hi i);
                Some None
              | Amendment { number = Some k; _ } -> Some (Some k)
              | Amendment { number = None; _ } -> None
            in
            Option.iter
              (fun key ->
                 match Hashtbl.find_opt least key with
                 | None -> Hashtbl.replace least key (i, -1)
                 | Some (b, t) ->
                   if lo i < lo b
                   then Hashtbl.replace least key (i, b)
                   else if t < 0 || lo i < lo t
                   then Hashtbl.replace least key (b, i))
              key)
         a;
       let another_not_later key i =
         match Hashtbl.find_opt least key with
         | None -> false
         | Some (b, t) ->
           let o = if b <> i then b else t in
           o >= 0 && lo o <= hi i
       in
       Array.iteri
         (fun i s ->
            if tied i then add s Availability_tie;
            match s.amendment with
            | Original -> if another_not_later None i then add s Multiple_originals
            | Amendment { number; _ } ->
              if not (!min_original_hi < lo i) then add s Amendment_without_prior_original;
              if number <> None && another_not_later number i
              then add s Amendment_ambiguous)
         a)
    groups;
  List.map
    (fun s ->
       match Hashtbl.find_opt extra s.accession with
       | None -> { s with s_flags = norm_flags s.s_flags }
       | Some fs -> { s with s_flags = norm_flags (fs @ s.s_flags) })
    subs
;;

let load_submissions src ~on_exclusion =
  let r = open_reader ~what:"submissions" submission_columns src in
  let sub_exclusions = Hashtbl.create 8 in
  let exclude line acc reason detail =
    bump sub_exclusions (reason_code reason);
    on_exclusion
      { stage = "submission"; x_line = line; x_accession = acc; reason; detail }
  in
  (* accession -> rows in input order: (line, normalized fields, submission) *)
  let rows = Hashtbl.create 1024 in
  let bad = Hashtbl.create 16 in
  let order = ref [] in
  let rec loop () =
    match next_row r with
    | None -> ()
    | Some (`Short (line, first)) ->
      exclude
        line
        (if valid_accession first then first else "")
        Malformed_row
        "wrong number of columns";
      if valid_accession first then Hashtbl.replace bad first ();
      loop ()
    | Some (`Row (line, get)) ->
      let acc = get "ACCESSION_NUMBER" in
      (match parse_submission line get with
       | Error (reason, detail) ->
         exclude line (if valid_accession acc then acc else "") reason detail;
         if valid_accession acc then Hashtbl.replace bad acc ()
       | Ok (norm, s) ->
         if not (Hashtbl.mem rows acc) then order := acc :: !order;
         Hashtbl.replace
           rows
           acc
           ((line, norm, s) :: Option.value ~default:[] (Hashtbl.find_opt rows acc)));
      loop ()
  in
  loop ();
  let excluded = Hashtbl.create 16 in
  Hashtbl.iter (fun a () -> Hashtbl.replace excluded a ()) bad;
  let kept =
    List.filter_map
      (fun acc ->
         let rs = List.rev (Hashtbl.find rows acc) in
         let _, norm0, s0 = List.hd rs in
         if Hashtbl.mem bad acc || List.exists (fun (_, n, _) -> n <> norm0) rs
         then (
           Hashtbl.replace excluded acc ();
           List.iter
             (fun (line, _, _) ->
                exclude
                  line
                  acc
                  Conflicting_submission_rows
                  "one accession, rows that differ or fail to parse")
             rs;
           None)
         else if List.length rs > 1
         then Some { s0 with s_flags = Duplicate_submission_row :: s0.s_flags }
         else Some s0)
      (List.rev !order)
  in
  let kept = List.sort by_availability (contextual_flags kept) in
  let by_acc = Hashtbl.create 1024 in
  List.iter (fun s -> Hashtbl.replace by_acc s.accession s) kept;
  { by_acc; excluded; ordered = kept; sub_exclusions }
;;

let find t a = Hashtbl.find_opt t.by_acc a
let submission_list t = t.ordered

(* --- Splits -------------------------------------------------------------------------------------------- *)

type split =
  { s_cusip : string
  ; ex_date : string
  ; ratio_num : int
  ; ratio_den : int
  }

let cusip_char c =
  (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c = '*' || c = '@' || c = '#'
;;

let cusip_shape c = String.length c = 9 && String.for_all cusip_char c

let load_splits src ~on_exclusion =
  let r = open_reader ~what:"splits" split_columns src in
  let out = ref [] in
  let rec loop () =
    match next_row r with
    | None -> ()
    | Some (`Short (line, _)) ->
      on_exclusion
        { stage = "split"
        ; x_line = line
        ; x_accession = ""
        ; reason = Split_malformed
        ; detail = "wrong number of columns"
        };
      loop ()
    | Some (`Row (line, get)) ->
      let d = parse_date (get "EX_DATE") in
      Option.iter (guard ~what:"splits" line) d;
      let c = String.uppercase_ascii (get "CUSIP") in
      let ratio k =
        let v = get k in
        if all_digits v && String.length v <= 9 && int_of_string v > 0
        then Some (int_of_string v)
        else None
      in
      (match d, ratio "RATIO_NUM", ratio "RATIO_DEN" with
       | Some ex_date, Some ratio_num, Some ratio_den when cusip_shape c ->
         out := { s_cusip = c; ex_date; ratio_num; ratio_den } :: !out
       | _ ->
         on_exclusion
           { stage = "split"
           ; x_line = line
           ; x_accession = ""
           ; reason = Split_malformed
           ; detail = "CUSIP, date or ratio"
           });
      loop ()
  in
  loop ();
  List.rev !out
;;

(* --- Holdings ------------------------------------------------------------------------------------------ *)

(* The CUSIP check digit: the "double-add-double" sum over the first eight characters. *)
let cusip_check_ok c =
  let v ch =
    match ch with
    | '0' .. '9' -> Char.code ch - Char.code '0'
    | 'A' .. 'Z' -> Char.code ch - Char.code 'A' + 10
    | '*' -> 36
    | '@' -> 37
    | _ -> 38
  in
  let sum = ref 0 in
  for i = 0 to 7 do
    let x = v c.[i] * if i mod 2 = 1 then 2 else 1 in
    sum := !sum + (x / 10) + (x mod 10)
  done;
  let check = (10 - (!sum mod 10)) mod 10 in
  c.[8] = Char.chr (Char.code '0' + check)
;;

let decimal s =
  match String.split_on_char '.' s with
  | [ i ] -> all_digits i
  | [ i; f ] -> all_digits i && all_digits f
  | _ -> false
;;

let parse_other_managers raw =
  if raw = ""
  then Some []
  else (
    let parts =
      String.split_on_char ',' raw
      |> List.concat_map (String.split_on_char ';')
      |> List.concat_map (String.split_on_char ' ')
      |> List.filter (( <> ) "")
    in
    if
      parts <> []
      && List.for_all
           (fun p -> all_digits p && String.length p <= 4 && int_of_string p > 0)
           parts
    then Some (List.sort compare (List.map int_of_string parts))
    else None)
;;

let parse_holding sub line get =
  let ( let* ) = Result.bind in
  let err r fmt = Printf.ksprintf (fun d -> Error (r, d)) fmt in
  let cusip = String.uppercase_ascii (get "CUSIP") in
  let* () = if cusip_shape cusip then Ok () else err Cusip_malformed "CUSIP %S" cusip in
  let shares = get "SSHPRNAMT" in
  let* () =
    if decimal shares then Ok () else err Shares_malformed "SSHPRNAMT %S" shares
  in
  let* principal =
    match String.uppercase_ascii (get "SSHPRNAMTTYPE") with
    | "SH" -> Ok false
    | "PRN" -> Ok true
    | t -> err Share_type_malformed "SSHPRNAMTTYPE %S" t
  in
  let* put_call =
    match String.uppercase_ascii (get "PUTCALL") with
    | "" -> Ok No_option
    | "PUT" -> Ok Put
    | "CALL" -> Ok Call
    | p -> err Put_call_malformed "PUTCALL %S" p
  in
  let* discretion =
    match String.uppercase_ascii (get "INVESTMENTDISCRETION") with
    | "SOLE" -> Ok Sole
    | "DFND" -> Ok Defined
    | "OTR" -> Ok Other
    | d -> err Discretion_malformed "INVESTMENTDISCRETION %S" d
  in
  let other_managers_raw = get "OTHERMANAGER" in
  let other_managers = parse_other_managers other_managers_raw in
  let flags =
    sub.s_flags
    @ (if cusip_check_ok cusip then [] else [ Cusip_check_digit ])
    @ (if String.for_all (( = ) '0') cusip then [ Cusip_placeholder ] else [])
    @ if other_managers = None then [ Other_manager_unparsed ] else []
  in
  Ok
    { sub
    ; line
    ; row_sk = get "INFOTABLE_SK"
    ; issuer = get "NAMEOFISSUER"
    ; class_title = get "TITLEOFCLASS"
    ; cusip
    ; figi = get "FIGI"
    ; shares
    ; principal
    ; put_call
    ; discretion
    ; other_managers_raw
    ; other_managers
    ; flags
    }
;;

let norm_text s =
  String.uppercase_ascii s
  |> String.split_on_char ' '
  |> List.filter (( <> ) "")
  |> String.concat " "
;;

(* Distinct values seen under one key. A key nearly always has one value, so a set is allocated only for a
   second; a list per key made a filing with tens of thousands of rows at one key quadratic
   (wiki/systems/thirteenf-scale.md). Equality is structural, as List.mem's was. *)
type 'v distinct_values =
  { first : 'v
  ; mutable others : ('v, unit) Hashtbl.t option (* never holds [first] *)
  }

let note_distinct tbl k v =
  match Hashtbl.find_opt tbl k with
  | None -> Hashtbl.replace tbl k { first = v; others = None }
  | Some d when v = d.first -> ()
  | Some ({ others = Some s; _ } : _ distinct_values) -> Hashtbl.replace s v ()
  | Some d ->
    let s = Hashtbl.create 16 in
    Hashtbl.replace s v ();
    d.others <- Some s
;;

let distinct_count d =
  match d.others with
  | None -> 1
  | Some s -> 1 + Hashtbl.length s
;;

let distinct_list d =
  match d.others with
  | None -> [ d.first ]
  | Some s -> Hashtbl.fold (fun v () acc -> v :: acc) s [ d.first ]
;;

(* Within one filing: duplicate rows, duplicate keys, repeated row ids and identity conflicts. *)
let group_flags (rows : holding list) =
  let count key =
    let t = Hashtbl.create 64 in
    List.iter (fun h -> bump t (key h)) rows;
    fun h -> Hashtbl.find t (key h)
  in
  let full (h : holding) =
    ( h.cusip
    , h.issuer
    , h.class_title
    , h.shares
    , h.principal
    , h.put_call
    , h.discretion
    , h.other_managers_raw
    , h.figi )
  in
  let position (h : holding) =
    h.cusip, h.put_call, h.discretion, h.other_managers, h.principal
  in
  let full_n = count full in
  let id_n = count (fun h -> h.row_sk) in
  let distinct key value =
    let t = Hashtbl.create 64 in
    List.iter (fun h -> note_distinct t (key h) (value h)) rows;
    fun h -> distinct_count (Hashtbl.find t (key h))
  in
  let variants_at_position = distinct position full in
  let names = distinct (fun h -> h.cusip) (fun h -> norm_text h.issuer) in
  let classes = distinct (fun h -> h.cusip) (fun h -> norm_text h.class_title) in
  List.map
    (fun (h : holding) ->
       let fs =
         (if full_n h > 1 then [ Duplicate_row ] else [])
         @ (if variants_at_position h > 1 then [ Duplicate_key ] else [])
         @ (if id_n h > 1 then [ Duplicate_row_id ] else [])
         @ if names h > 1 || classes h > 1 then [ Identity_conflict ] else []
       in
       { h with flags = h.flags @ fs })
    rows
;;

type summary =
  { subs : submissions
  ; mutable accepted : int
  ; x_counts : (string, int) Hashtbl.t
  ; f_counts : (string, int) Hashtbl.t
  ; seen : (string, unit) Hashtbl.t
  ; class_variants : (string, string distinct_values) Hashtbl.t
  ; split_calendar : bool
  }

let stream_holdings subs ?splits src ~on_holding ~on_exclusion =
  let r = open_reader ~what:"holdings" holding_columns src in
  let split_index = Hashtbl.create 64 in
  Option.iter (List.iter (fun s -> Hashtbl.add split_index s.s_cusip s)) splits;
  let split_flag (h : holding) =
    match splits with
    | None -> Some Split_unchecked
    | Some _ ->
      if
        List.exists
          (fun s ->
             s.ex_date > h.sub.period
             &&
             match eastern_midnight s.ex_date with
             | Ok t -> t <= h.sub.availability.hi
             | Error _ -> true)
          (Hashtbl.find_all split_index h.cusip)
      then Some Split_uncertain
      else None
  in
  let summary =
    { subs
    ; accepted = 0
    ; x_counts = Hashtbl.create 16
    ; f_counts = Hashtbl.create 16
    ; seen = Hashtbl.create 1024
    ; class_variants = Hashtbl.create 1024
    ; split_calendar = splits <> None
    }
  in
  let exclude line acc reason detail =
    bump summary.x_counts (reason_code reason);
    on_exclusion { stage = "holding"; x_line = line; x_accession = acc; reason; detail }
  in
  let emit (h : holding) =
    let h =
      match split_flag h with
      | Some f -> { h with flags = h.flags @ [ f ] }
      | None -> h
    in
    let h = { h with flags = norm_flags h.flags } in
    summary.accepted <- summary.accepted + 1;
    List.iter (fun f -> bump summary.f_counts (flag_code f)) h.flags;
    note_distinct summary.class_variants h.cusip (norm_text h.class_title);
    on_holding h
  in
  let finished = Hashtbl.create 1024 in
  let current = ref None in
  let buffer = ref [] in
  let flush () =
    Option.iter
      (fun a ->
         Hashtbl.replace finished a ();
         List.iter emit (group_flags (List.rev !buffer));
         buffer := [];
         current := None)
      !current
  in
  let rec loop () =
    match next_row r with
    | None -> flush ()
    | Some (`Short (line, first)) ->
      exclude
        line
        (if valid_accession first then first else "")
        Malformed_row
        "wrong number of columns";
      loop ()
    | Some (`Row (line, get)) ->
      let acc = get "ACCESSION_NUMBER" in
      if !current <> Some acc
      then (
        flush ();
        if Hashtbl.mem finished acc
        then
          fatal
            "holdings line %d: accession seen earlier in another group; sort by \
             ACCESSION_NUMBER before ingestion"
            line;
        current := Some acc);
      Hashtbl.replace summary.seen acc ();
      (match find subs acc with
       | None ->
         if Hashtbl.mem subs.excluded acc
         then exclude line acc Submission_excluded "its submission row was excluded"
         else
           exclude
             line
             (if valid_accession acc then acc else "")
             Unknown_accession
             "no submission row"
       | Some s when s.report_type = Notice ->
         exclude line acc Holdings_on_notice "13F notice with holdings rows"
       | Some s ->
         (match parse_holding s line get with
          | Ok h -> buffer := h :: !buffer
          | Error (reason, detail) -> exclude line acc reason detail));
      loop ()
  in
  loop ();
  summary
;;

let counts t =
  `Assoc
    (Hashtbl.fold (fun k v acc -> (k, `Int v) :: acc) t []
     |> List.sort (fun (a, _) (b, _) -> compare a b))
;;

type overlap =
  { any : int
  ; same_second : int
  ; within_group : int
  }

(* Input-wide overlap, reported as counts and never as a row flag: with filing-date proxies nearly every filing
   overlaps some other manager's, which says nothing about any one row. Sorted by [lo], filing [i] meets an earlier
   one iff the running maximum [hi] reaches its [lo], and a later one iff the next [lo] is within its [hi]. *)
let overlap subs =
  let a = Array.of_list (List.map (fun s -> s.availability) subs) in
  Array.sort (fun x y -> compare (x.lo, x.hi) (y.lo, y.hi)) a;
  let n = Array.length a in
  let any = ref 0 in
  let max_hi = ref min_int in
  for i = 0 to n - 1 do
    if !max_hi >= a.(i).lo || (i + 1 < n && a.(i + 1).lo <= a.(i).hi) then incr any;
    max_hi := max !max_hi a.(i).hi
  done;
  let count f = List.length (List.filter (fun s -> List.mem f s.s_flags) subs) in
  { any = !any
  ; same_second = count Simultaneous_filing
  ; within_group = count Availability_tie
  }
;;

let summary_to_json s =
  let without_rows =
    List.filter_map
      (fun x ->
         if x.report_type <> Notice && not (Hashtbl.mem s.seen x.accession)
         then Some (`String x.accession)
         else None)
      s.subs.ordered
  in
  let variants =
    Hashtbl.fold
      (fun c d acc ->
         if distinct_count d > 1
         then (
           let cls = List.sort compare (distinct_list d) in
           (c, `List (List.map (fun x -> `String x) cls)) :: acc)
         else acc)
      s.class_variants
      []
    |> List.sort (fun (a, _) (b, _) -> compare a b)
  in
  let basis b =
    List.length (List.filter (fun x -> x.availability.basis = b) s.subs.ordered)
  in
  `Assoc
    [ "schema", `String "thirteenf/2"
    ; "embargo_start", `String embargo_start
    ; "submissions", `Int (List.length s.subs.ordered)
    ; ( "availability_basis"
      , `Assoc
          [ "local_receipt", `Int (basis Local_receipt)
          ; "edgar_acceptance", `Int (basis Edgar_acceptance)
          ; "filing_date_proxy", `Int (basis Filing_date_proxy)
          ] )
    ; "public_dissemination", `String "not_observed"
    ; ( "availability_overlap"
      , let o = overlap s.subs.ordered in
        `Assoc
          [ "filings_overlapping_another_filing", `Int o.any
          ; "filings_sharing_a_point_second", `Int o.same_second
          ; "filings_unordered_within_cik_period", `Int o.within_group
          ] )
    ; "submission_exclusions", counts s.subs.sub_exclusions
    ; "holdings_accepted", `Int s.accepted
    ; "holding_exclusions", counts s.x_counts
    ; "flags", counts s.f_counts
    ; "split_calendar", `Bool s.split_calendar
    ; "holdings_reports_without_rows", `List without_rows
    ; "cusip_class_variants", `Assoc variants
    ]
;;

(* --- Output -------------------------------------------------------------------------------------------- *)

let holding_header =
  String.concat
    "\t"
    [ "accession"
    ; "cik"
    ; "submission_type"
    ; "period"
    ; "filing_date"
    ; "report_type"
    ; "amendment"
    ; "amendment_number"
    ; "amendment_kind"
    ; "file_number"
    ; "crd"
    ; "availability_basis"
    ; "available_from"
    ; "known_at"
    ; "edgar_accepted_at"
    ; "local_received_at"
    ; "row_sk"
    ; "cusip"
    ; "issuer"
    ; "class_title"
    ; "figi"
    ; "shares"
    ; "share_type"
    ; "put_call"
    ; "discretion"
    ; "other_managers"
    ; "flags"
    ]
;;

let holding_to_tsv (h : holding) =
  let s = h.sub in
  let amendment, number, kind =
    match s.amendment with
    | Original -> "original", "", ""
    | Amendment { number; kind } ->
      ( "amendment"
      , Option.fold ~none:"" ~some:string_of_int number
      , (match kind with
         | Restatement -> "restatement"
         | New_holdings -> "new_holdings"
         | Unspecified k -> "unspecified:" ^ k) )
  in
  String.concat
    "\t"
    [ s.accession
    ; s.cik
    ; s.submission_type
    ; s.period
    ; s.filing_date
    ; (match s.report_type with
       | Holdings_report -> "holdings"
       | Notice -> "notice"
       | Combination_report -> "combination")
    ; amendment
    ; number
    ; kind
    ; s.file_number
    ; s.crd
    ; (match s.availability.basis with
       | Local_receipt -> "local_receipt"
       | Edgar_acceptance -> "edgar_acceptance"
       | Filing_date_proxy -> "filing_date_proxy")
    ; iso_of_utc s.availability.lo
    ; iso_of_utc s.availability.hi
    ; Option.fold ~none:"" ~some:iso_of_utc s.edgar_accepted
    ; Option.fold ~none:"" ~some:iso_of_utc s.local_received
    ; h.row_sk
    ; h.cusip
    ; h.issuer
    ; h.class_title
    ; h.figi
    ; h.shares
    ; (if h.principal then "PRN" else "SH")
    ; (match h.put_call with
       | No_option -> ""
       | Put -> "PUT"
       | Call -> "CALL")
    ; (match h.discretion with
       | Sole -> "SOLE"
       | Defined -> "DFND"
       | Other -> "OTR")
    ; h.other_managers_raw
    ; String.concat "," (List.map flag_code h.flags)
    ]
;;

(* --- What was known ------------------------------------------------------------------------------------ *)

type view =
  | Nothing_known of { possibly_known : string list }
  | Known of
      { rows : holding list
      ; used : string list
      ; possibly_known : string list
      }
  | Ambiguous of string

let view_at t (filings : (submission * holding list) list) =
  (match filings with
   | [] -> ()
   | (s0, _) :: rest ->
     if List.exists (fun (s, _) -> s.cik <> s0.cik || s.period <> s0.period) rest
     then invalid_arg "Thirteenf.view_at: filings of more than one CIK and period");
  let possibly_known =
    List.filter_map
      (fun (s, _) ->
         if s.availability.lo <= t && t < s.availability.hi
         then Some s.accession
         else None)
      filings
    |> List.sort compare
  in
  (* Only filings certainly known at [t]; a correction never reaches back before its own availability. *)
  let known =
    List.filter (fun (s, _) -> s.availability.hi <= t) filings
    |> List.stable_sort (fun (a, _) (b, _) -> by_availability a b)
  in
  let rec ordered = function
    | (a, _) :: ((b, _) :: _ as tl) ->
      compare_availability a.availability b.availability = Before && ordered tl
    | _ -> true
  in
  match known with
  | [] -> Nothing_known { possibly_known }
  | _ when not (ordered known) -> Ambiguous "availability_order"
  | (o, _) :: _ when o.amendment <> Original -> Ambiguous "amendment_before_original"
  | (o, _) :: _ when List.mem Amendment_ambiguous o.s_flags ->
    Ambiguous "amendment_ambiguous"
  | (o, rows) :: amendments ->
    let step acc (s, r) =
      Result.bind acc (fun (rows, used, last) ->
        match s.amendment with
        | Original -> Error "multiple_originals"
        | Amendment _ when List.mem Amendment_ambiguous s.s_flags ->
          Error "amendment_ambiguous"
        | Amendment { kind = Unspecified _; _ } -> Error "amendment_kind_unknown"
        | Amendment { number; kind } ->
          (match last, number with
           | Some l, Some n when n <= l -> Error "amendment_number_order"
           | _ ->
             let last = if number = None then last else number in
             let rows = if kind = Restatement then r else rows @ r in
             Ok (rows, s.accession :: used, last)))
    in
    (match List.fold_left step (Ok (rows, [ o.accession ], None)) amendments with
     | Error e -> Ambiguous e
     | Ok (rows, used, _) -> Known { rows; used = List.rev used; possibly_known })
;;

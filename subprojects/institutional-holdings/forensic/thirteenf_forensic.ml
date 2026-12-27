(* See thirteenf_forensic.mli. *)

module T = Thirteenf

exception Refused of string

let refuse fmt = Printf.ksprintf (fun m -> raise (Refused m)) fmt

(* --- Dates --------------------------------------------------------------------------------------------- *)

let day_of_iso s =
  Scanf.sscanf s "%4d-%2d-%2d" (fun y m d ->
    let y = if m <= 2 then y - 1 else y in
    let era = y / 400 in
    let yoe = y - (era * 400) in
    let doy = (((153 * ((m + 9) mod 12)) + 2) / 5) + d - 1 in
    (era * 146097) + (yoe * 365) + (yoe / 4) - (yoe / 100) + doy - 719468)
;;

type window =
  | Spring
  | Summer

let q4 = day_of_iso "2024-12-31"
let q1 = day_of_iso "2025-03-31"
let q2 = day_of_iso "2025-06-30"

(* Report period, the quarter before it, and the last filing day of that quarter's own archive. *)
let dates = function
  | Spring -> q1, q4, day_of_iso "2025-02-28"
  | Summer -> q2, q1, day_of_iso "2025-05-31"
;;

(* --- Input --------------------------------------------------------------------------------------------- *)

type rows =
  { cusip : int array
  ; shares : int array
  ; bits : int array
  }

let bit_qualifies = 1
let bit_com = 2
let bit_no_other = 4

type filing =
  { accession : string
  ; cik : string
  ; day : int
  ; period : int
  ; form_original : bool
  ; cover_original : bool
  ; marker_original : bool
  ; rows : rows
  }

type t =
  { filings : filing list
  ; names : string array
  ; scale : int
  ; census : (string * int) list
  }

let no_rows = { cusip = [||]; shares = [||]; bits = [||] }
let digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s

let contains s sub =
  let n = String.length s
  and m = String.length sub in
  let rec go i = i + m <= n && (String.sub s i m = sub || go (i + 1)) in
  go 0
;;

(* The header's positions, then each row's fields by name. *)
let rows_of path f =
  In_channel.with_open_bin path (fun ic ->
    let next = T.source_of_channel ic in
    match next () with
    | None -> refuse "%s is empty" path
    | Some h ->
      let names = String.split_on_char '\t' h in
      let at n =
        match List.find_index (( = ) n) names with
        | Some i -> i
        | None -> refuse "%s: no column %s" (Filename.basename path) n
      in
      let row = f at in
      let width = List.length names in
      let rec go line =
        match next () with
        | None -> ()
        | Some "" -> go (line + 1)
        | Some l ->
          let a = Array.of_list (String.split_on_char '\t' l) in
          if Array.length a = width then row line (Array.map String.trim a);
          go (line + 1)
      in
      go 2)
;;

let rec pow10 k = if k = 0 then 1 else 10 * pow10 (k - 1)

(* A share count times [scale]: the merged program reads any whole or decimal number exactly, so one that would not
   fit is [`Too_long] and refuses the run. Only what is no number there is [`Bad] here. *)
let parse_shares scale s =
  let rec drop keep s =
    let n = String.length s in
    match keep with
    | `Front when String.starts_with ~prefix:"0" s -> drop keep (String.sub s 1 (n - 1))
    | `Back when String.ends_with ~suffix:"0" s -> drop keep (String.sub s 0 (n - 1))
    | _ -> s
  in
  let read whole decimals =
    let decimals = drop `Back decimals in
    let k = String.length decimals in
    if k > 17
    then `Too_long
    else if pow10 k > scale
    then `Decimals k
    else (
      let digits = drop `Front (whole ^ decimals) in
      let factor = scale / pow10 k in
      if digits = ""
      then `Ok 0
      else if String.length digits > 18 || int_of_string digits > max_int / factor
      then `Too_long
      else `Ok (int_of_string digits * factor))
  in
  match String.split_on_char '.' s with
  | [ w ] when digits w -> read w ""
  | [ w; f ] when digits w && digits f -> read w f
  | _ -> `Bad
;;

exception Needs_scale of int

let load_scaled scale dir =
  let counts = Hashtbl.create 32 in
  let count k =
    Hashtbl.replace counts k (1 + Option.value (Hashtbl.find_opt counts k) ~default:0)
  in
  let guarded line s =
    match T.parse_date s with
    | Some d when d >= T.embargo_start ->
      refuse "submissions line %d: date in the protected window" line
    | Some d -> Some (day_of_iso d)
    | None -> None
  in
  let kept = Hashtbl.create 16384 in
  let order = ref [] in
  rows_of (Filename.concat dir "submissions.tsv") (fun at ->
    let acc = at "ACCESSION_NUMBER"
    and filed = at "FILING_DATE"
    and form = at "SUBMISSIONTYPE"
    and cik = at "CIK"
    and period = at "PERIODOFREPORT"
    and marker = at "ISAMENDMENT"
    and report = at "REPORTTYPE" in
    fun line a ->
      match guarded line a.(filed), guarded line a.(period) with
      | Some day, Some p when p <= q2 && digits a.(cik) ->
        let upper i = String.uppercase_ascii a.(i) in
        let form_original = upper form = "13F-HR" in
        let holdings =
          List.mem (upper report) [ "13F HOLDINGS REPORT"; "13F COMBINATION REPORT" ]
        in
        let hr = List.mem (upper form) [ "13F-HR"; "13F-NT" ] in
        let cover_original = hr && holdings && upper marker <> "Y" in
        if form_original && not cover_original
        then count "filings: 13F-HR that the cover page calls an amendment or a notice";
        if cover_original && not form_original
        then count "filings: 13F-NT whose cover page says holdings report";
        if day <= p then count "filings: dated on or before their report period";
        if not (Hashtbl.mem kept a.(acc)) then order := a.(acc) :: !order;
        Hashtbl.replace
          kept
          a.(acc)
          { accession = a.(acc)
          ; cik = Printf.sprintf "%010d" (int_of_string a.(cik))
          ; day
          ; period = p
          ; form_original
          ; cover_original
          ; marker_original = form_original && upper marker <> "Y"
          ; rows = no_rows
          }
      | _ -> count "filings: skipped (later period or unreadable)");
  let ids = Hashtbl.create 65536 in
  let id s =
    match Hashtbl.find_opt ids s with
    | Some i -> i
    | None ->
      let i = Hashtbl.length ids in
      Hashtbl.replace ids s i;
      i
  in
  let current = ref ""
  and buffer = ref [] in
  let flush () =
    (match Hashtbl.find_opt kept !current with
     | Some f when !buffer <> [] ->
       if Array.length f.rows.cusip > 0
       then refuse "holdings.tsv is not grouped by accession";
       let a = Array.of_list (List.rev !buffer) in
       let rows =
         { cusip = Array.map (fun (c, _, _) -> c) a
         ; shares = Array.map (fun (_, s, _) -> s) a
         ; bits = Array.map (fun (_, _, b) -> b) a
         }
       in
       Hashtbl.replace kept !current { f with rows }
     | _ -> ());
    buffer := []
  in
  rows_of (Filename.concat dir "holdings.tsv") (fun at ->
    let acc = at "ACCESSION_NUMBER"
    and title = at "TITLEOFCLASS"
    and cusip = at "CUSIP"
    and shares = at "SSHPRNAMT"
    and kind = at "SSHPRNAMTTYPE"
    and option = at "PUTCALL"
    and discretion = at "INVESTMENTDISCRETION"
    and other = at "OTHERMANAGER" in
    fun line a ->
      if a.(acc) <> !current
      then (
        flush ();
        current := a.(acc));
      if Hashtbl.mem kept !current
      then (
        let upper i = String.uppercase_ascii a.(i) in
        let n, readable =
          match parse_shares scale a.(shares) with
          | `Ok n -> n, true
          | `Decimals k -> raise (Needs_scale k)
          | `Too_long ->
            refuse
              "holdings line %d: a share count with too many digits to hold exactly \
               beside the others"
              line
          | `Bad ->
            count "rows: unreadable share count";
            0, false
        in
        let base =
          readable
          && upper kind = "SH"
          && a.(option) = ""
          && upper discretion = "SOLE"
          && a.(cusip) <> ""
        in
        let blank = a.(other) = "" in
        let none = List.mem (upper other) [ "0"; "NONE"; "NA"; "N/A" ] in
        let when_ b k v =
          if b
          then (
            Option.iter count k;
            v)
          else 0
        in
        if base && blank && n = 0 then count "rows: qualifying, zero shares";
        if base && blank && String.uppercase_ascii a.(cusip) <> a.(cusip)
        then count "rows: qualifying, identifier not in capitals";
        if base && blank && String.length a.(cusip) <> 9
        then count "rows: qualifying, identifier not nine characters";
        buffer
        := ( id a.(cusip)
           , n
           , when_ (base && blank) None bit_qualifies
             lor when_ (contains (upper title) "COM") None bit_com
             lor when_
                   (base && none)
                   (Some "rows: would qualify, other manager says none")
                   bit_no_other )
           :: !buffer));
  flush ();
  let names = Array.make (Hashtbl.length ids) "" in
  Hashtbl.iter (fun s i -> names.(i) <- s) ids;
  { filings = List.rev_map (Hashtbl.find kept) !order
  ; names
  ; scale
  ; census = List.sort compare (Hashtbl.fold (fun k n l -> (k, n) :: l) counts [])
  }
;;

let load dir =
  let rec go k =
    match load_scaled (pow10 k) dir with
    | t -> t
    | exception Needs_scale k' when k' > k -> go k'
  in
  go 0
;;

(* --- Readings ------------------------------------------------------------------------------------------ *)

type identifier =
  | Upper
  | As_filed
  | Any_shape
  | First_six
  | No_placeholder

type early =
  | Not_original
  | Original_outside
  | Original_opening

type choice =
  | Earliest
  | Earliest_day_last_accession
  | Latest

type before =
  | Earlier_day
  | Earlier_day_or_accession
  | Any_day

type arithmetic =
  | Exact
  | Product
  | Quotient
  | Percent

type median =
  | Mean
  | Lower
  | Upper_middle

type duplicates =
  | Sum
  | Once
  | Last_row

type options =
  { zero_rows : bool
  ; distinct : bool
  ; other_none : bool
  ; identifier : identifier
  ; form_only : bool
  ; report_type : bool
  ; early : early
  ; current : choice
  ; prior : choice
  ; before : before
  ; any_quarter : bool
  ; own_archive : bool
  ; arithmetic : arithmetic
  ; median : median
  ; inclusive : bool
  ; excess : bool
  ; min_rows : int
  ; max_rows : int
  ; max_prior : int
  ; min_continuing : int
  ; duplicates : duplicates
  ; listed : bool
  ; last_day : int
  ; outcome_last : int
  ; per_filing : bool
  }

let merged =
  { zero_rows = true
  ; distinct = false
  ; other_none = false
  ; identifier = Upper
  ; form_only = false
  ; report_type = true
  ; early = Not_original
  ; current = Earliest
  ; prior = Earliest
  ; before = Earlier_day
  ; any_quarter = false
  ; own_archive = false
  ; arithmetic = Exact
  ; median = Mean
  ; inclusive = false
  ; excess = false
  ; min_rows = 20
  ; max_rows = 300
  ; max_prior = 1000
  ; min_continuing = 15
  ; duplicates = Sum
  ; listed = false
  ; last_day = 42
  ; outcome_last = 7
  ; per_filing = false
  }
;;

type reading =
  { key : string
  ; subject : string
  ; record : string
  ; options : options
  ; on_rebuilt : options
  }

(* Each reading with its change as a function, so several can be applied together. *)
let changes =
  let silent = "silent" in
  [ ( "positive_rows_only"
    , "manager eligibility"
    , "requires positive shares of a qualifying row, then 20-300 of them; the merged \
       program counts zero-share rows toward both limits"
    , fun o -> { o with zero_rows = false } )
  ; ( "distinct_securities"
    , "manager eligibility"
    , "says rows, not securities"
    , fun o -> { o with distinct = true } )
  ; ( "other_manager_none"
    , "manager eligibility"
    , "says no other manager; does not say how a field reading 0 or NONE was taken"
    , fun o -> { o with other_none = true } )
  ; ( "rows_21"
    , "threshold arithmetic"
    , "says 20-300; end points not stated"
    , fun o -> { o with min_rows = 21 } )
  ; ("rows_299", "threshold arithmetic", "same", fun o -> { o with max_rows = 299 })
  ; ( "prior_999"
    , "threshold arithmetic"
    , "says 1-1,000"
    , fun o -> { o with max_prior = 999 } )
  ; ( "continuing_16"
    , "threshold arithmetic"
    , "says at least 15"
    , fun o -> { o with min_continuing = 16 } )
  ; ( "inclusive_10"
    , "threshold arithmetic"
    , "says strict"
    , fun o -> { o with inclusive = true } )
  ; ( "excess_over_median"
    , "threshold arithmetic"
    , "says 0.9 and 1.1 times the median"
    , fun o -> { o with excess = true } )
  ; ( "float_product"
    , "floating point"
    , "silent: ratio against 1.1 *. median in doubles"
    , fun o -> { o with arithmetic = Product } )
  ; ( "float_quotient"
    , "floating point"
    , "silent: ratio /. median against 1.1 in doubles"
    , fun o -> { o with arithmetic = Quotient } )
  ; ( "float_percent"
    , "floating point"
    , "silent: ratio /. median -. 1 against 0.1 in doubles"
    , fun o -> { o with arithmetic = Percent } )
  ; ("median_lower", "median", silent, fun o -> { o with median = Lower })
  ; ("median_upper", "median", silent, fun o -> { o with median = Upper_middle })
  ; ( "prior_any_quarter"
    , "prior filings"
    , "says prior must have filed earlier; does not say the prior report is the quarter \
       just before"
    , fun o -> { o with any_quarter = true } )
  ; ( "prior_own_archive"
    , "prior filings"
    , "silent: the prior report looked up only in its own quarter's ZIP"
    , fun o -> { o with own_archive = true } )
  ; ( "prior_same_day"
    , "same-day ordering"
    , "says earlier, ordered by filing date then accession; a prior report filed the \
       same day with a lower accession could pass"
    , fun o -> { o with before = Earlier_day_or_accession } )
  ; ( "prior_any_day"
    , "prior filings"
    , "says earlier"
    , fun o -> { o with before = Any_day } )
  ; ("prior_latest", "prior filings", "says earliest", fun o -> { o with prior = Latest })
  ; ( "current_same_day_last"
    , "same-day ordering"
    , "says then accession"
    , fun o -> { o with current = Earliest_day_last_accession } )
  ; ( "current_latest"
    , "same-day ordering"
    , "says earliest"
    , fun o -> { o with current = Latest } )
  ; ( "form_type_only"
    , "manager eligibility"
    , "SUBMISSION columns 1-5 only, so the driver saw no cover page"
    , fun o -> { o with form_only = true } )
  ; ( "report_type_ignored"
    , "manager eligibility"
    , "silent: the amendment marker is read, but not whether the cover says holdings or \
       notice"
    , fun o -> { o with report_type = false } )
  ; ( "early_report_wins"
    , "date boundaries"
    , "silent: a report dated on or before its own period end is the earliest original, \
       and votes outside days 1-42"
    , fun o -> { o with early = Original_outside } )
  ; ( "early_report_opens"
    , "date boundaries"
    , "silent: the same, with its votes in the opening balance"
    , fun o -> { o with early = Original_opening } )
  ; ("days_to_41", "date boundaries", "says days 1-42", fun o -> { o with last_day = 41 })
  ; ("days_to_43", "date boundaries", "says days 1-42", fun o -> { o with last_day = 43 })
  ; ( "outcome_6"
    , "date boundaries"
    , "says seven days"
    , fun o -> { o with outcome_last = 6 } )
  ; ( "outcome_8"
    , "date boundaries"
    , "says seven days"
    , fun o -> { o with outcome_last = 8 } )
  ; ( "within_day"
    , "same-day ordering"
    , "says daily cumulative; here each filing in accession order"
    , fun o -> { o with per_filing = true } )
  ; ( "exit_if_unlisted"
    , "missing positions"
    , "silent: a security still listed on a row that does not qualify is neither an \
       entry nor an exit"
    , fun o -> { o with listed = true } )
  ; ( "duplicates_once"
    , "duplicate aggregation"
    , "says sum by CUSIP; equal rows counted once"
    , fun o -> { o with duplicates = Once } )
  ; ( "duplicates_last"
    , "duplicate aggregation"
    , "says sum by CUSIP; the last row wins"
    , fun o -> { o with duplicates = Last_row } )
  ; ( "identifier_as_filed"
    , "universe construction"
    , "says nonblank CUSIP; the merged program also capitalizes and wants nine characters"
    , fun o -> { o with identifier = As_filed } )
  ; ( "identifier_any_shape"
    , "universe construction"
    , "says nonblank CUSIP; capitalized, but not dropped for its length or characters"
    , fun o -> { o with identifier = Any_shape } )
  ; ( "identifier_first_six"
    , "universe construction"
    , "says CUSIP"
    , fun o -> { o with identifier = First_six } )
  ; ( "identifier_no_placeholder"
    , "universe construction"
    , "silent: an all-zero CUSIP dropped"
    , fun o -> { o with identifier = No_placeholder } )
  ]
;;

let combined keys =
  List.fold_left
    (fun acc k ->
       Result.bind acc (fun o ->
         match List.find_opt (fun (k', _, _, _) -> k = k') changes with
         | Some (_, _, _, f) -> Ok (f o)
         | None -> Error ("unknown reading " ^ k)))
    (Ok merged)
    keys
;;

let departures =
  [ "positive_rows_only"
  ; "report_type_ignored"
  ; "early_report_wins"
  ; "identifier_any_shape"
  ]
;;

let rebuilt = Result.get_ok (combined departures)

let readings =
  List.map
    (fun (key, subject, record, f) ->
       { key; subject; record; options = f merged; on_rebuilt = f rebuilt })
    changes
;;

(* --- Exact comparison ---------------------------------------------------------------------------------- *)

(* Naturals as little-endian base-2^30 digits without high zeros: enough for products of a few 62-bit integers. *)
module Big = struct
  let base = 1 lsl 30
  let rec of_int n = if n = 0 then [] else (n land (base - 1)) :: of_int (n lsr 30)

  let rec add_carry a b c =
    match a, b with
    | [], [] -> if c = 0 then [] else [ c ]
    | x :: a, [] | [], x :: a ->
      let s = x + c in
      (s land (base - 1)) :: add_carry a [] (s lsr 30)
    | x :: a, y :: b ->
      let s = x + y + c in
      (s land (base - 1)) :: add_carry a b (s lsr 30)
  ;;

  let add a b = add_carry a b 0

  let rec digit a k c =
    match a with
    | [] -> if c = 0 then [] else [ c ]
    | x :: a ->
      let p = (x * k) + c in
      (p land (base - 1)) :: digit a k (p lsr 30)
  ;;

  let rec mul a = function
    | [] -> []
    | k :: b -> add (digit a k 0) (if a = [] then [] else 0 :: mul a b)
  ;;

  let strip a =
    let rec go = function
      | 0 :: r -> go r
      | r -> r
    in
    go (List.rev a)
  ;;

  let compare a b =
    let a = strip a
    and b = strip b in
    match compare (List.length a) (List.length b) with
    | 0 -> compare a b
    | c -> c
  ;;

  let product l = List.fold_left (fun a n -> mul a (of_int n)) [ 1 ] l
end

(* A ratio of positive integers, and its double for a first look. *)
type ratio =
  { n : int
  ; d : int
  ; f : float
  }

let compare_ratio a b =
  if Float.abs (a.f -. b.f) > 1e-9 *. a.f
  then compare a.f b.f
  else Big.compare (Big.product [ a.n; b.d ]) (Big.product [ b.n; a.d ])
;;

(* The median as an exact fraction. *)
type middle =
  { mn : int list
  ; md : int list
  ; mf : float
  }

let middle_of r = { mn = Big.of_int r.n; md = Big.of_int r.d; mf = r.f }

let median how (sorted : ratio array) =
  let k = Array.length sorted in
  if k mod 2 = 1
  then middle_of sorted.(k / 2)
  else (
    let a = sorted.((k / 2) - 1)
    and b = sorted.(k / 2) in
    match how with
    | Lower -> middle_of a
    | Upper_middle -> middle_of b
    | Mean ->
      { mn = Big.add (Big.product [ a.n; b.d ]) (Big.product [ b.n; a.d ])
      ; md = Big.product [ 2; a.d; b.d ]
      ; mf = (a.f +. b.f) /. 2.
      })
;;

let one = { mn = [ 1 ]; md = [ 1 ]; mf = 1. }

(* +1, -1 or 0 for ratio [r] against middle [m]. *)
let direction o m r =
  match o.arithmetic with
  | Product -> if r.f > 1.1 *. m.mf then 1 else if r.f < 0.9 *. m.mf then -1 else 0
  | Quotient ->
    let q = r.f /. m.mf in
    if q > 1.1 then 1 else if q < 0.9 then -1 else 0
  | Percent ->
    let q = (r.f /. m.mf) -. 1. in
    if q > 0.1 then 1 else if q < -0.1 then -1 else 0
  | Exact ->
    (* r against (k/10) m, or against m + (k - 10)/10. *)
    let against k =
      let edge =
        if o.excess
        then m.mf +. (float_of_int (k - 10) /. 10.)
        else float_of_int k /. 10. *. m.mf
      in
      if Float.abs (r.f -. edge) > 1e-9 *. (r.f +. Float.abs edge)
      then compare r.f edge
      else if not o.excess
      then
        Big.compare
          (Big.mul (Big.product [ r.n; 10 ]) m.md)
          (Big.mul (Big.product [ r.d; k ]) m.mn)
      else (
        (* 10 rn md + (10 - k) rd md against 10 mn rd, moving a negative term across. *)
        let l = Big.mul (Big.product [ r.n; 10 ]) m.md
        and x = Big.mul (Big.product [ r.d; 10 ]) m.mn
        and t = Big.mul (Big.product [ r.d; abs (k - 10) ]) m.md in
        if k >= 10 then Big.compare l (Big.add x t) else Big.compare (Big.add l t) x)
    in
    let up = against 11
    and down = against 9 in
    if up > 0 || (o.inclusive && up = 0)
    then 1
    else if down < 0 || (o.inclusive && down = 0)
    then -1
    else 0
;;

(* --- One filer's votes --------------------------------------------------------------------------------- *)

type vote =
  { c : int (* identifier *)
  ; a : int (* adjusted *)
  ; r : int (* raw *)
  }

type votes =
  { v_day : int (* days after the report period's end *)
  ; v_accession : string
  ; continuing : vote list
  ; moves : vote list (* entries and exits *)
  }

(* Identifier numbers under one reading: [-1] drops the row. New texts get numbers after the filed ones. *)
let mapping (t : t) how =
  let ids = Hashtbl.create (2 * Array.length t.names) in
  Array.iteri (fun i s -> Hashtbl.replace ids s i) t.names;
  let id s =
    match Hashtbl.find_opt ids s with
    | Some i -> i
    | None ->
      let i = Hashtbl.length ids in
      Hashtbl.replace ids s i;
      i
  in
  let shape s =
    String.length s = 9
    && String.for_all
         (fun c ->
            (c >= 'A' && c <= 'Z')
            || (c >= '0' && c <= '9')
            || c = '*'
            || c = '@'
            || c = '#')
         s
  in
  let of_name s =
    let u = String.uppercase_ascii s in
    match how with
    | As_filed -> if s = "" then -1 else id s
    | Any_shape -> if s = "" then -1 else id u
    | _ when not (shape u) -> -1
    | Upper -> id u
    | First_six -> id (String.sub u 0 6)
    | No_placeholder -> if String.for_all (( = ) '0') u then -1 else id u
  in
  let m = Array.map of_name t.names in
  m, Hashtbl.length ids
;;

(* Summed positive shares by identifier, the rows counted toward the limits, and every identifier listed. *)
let positions o map ~com (rows : rows) =
  let sums = Hashtbl.create 256
  and listed = Hashtbl.create (if o.listed then 256 else 1)
  and seen = Hashtbl.create (if o.duplicates = Once then 256 else 1)
  and counted = ref 0 in
  let want = if o.other_none then bit_qualifies lor bit_no_other else bit_qualifies in
  Array.iteri
    (fun i cusip ->
       let c = map.(cusip)
       and n = rows.shares.(i)
       and b = rows.bits.(i) in
       if c >= 0
       then (
         if o.listed then Hashtbl.replace listed c ();
         if
           b land want <> 0
           && ((not com) || b land bit_com <> 0)
           && not
                (o.duplicates = Once
                 && (Hashtbl.mem seen (cusip, n, b)
                     ||
                     (Hashtbl.replace seen (cusip, n, b) ();
                      false)))
         then (
           if n > 0 || o.zero_rows then incr counted;
           if n > 0
           then
             Hashtbl.replace
               sums
               c
               (match o.duplicates, Hashtbl.find_opt sums c with
                | (Sum | Once), Some old ->
                  if old > max_int - n then refuse "share counts overflow";
                  old + n
                | _ -> n))))
    rows.cusip;
  sums, (if o.distinct then Hashtbl.length sums else !counted), listed
;;

(* [None] when the filer does not pass. *)
let read_votes o map ~com ~end_ (cur : filing) (before : filing) =
  let quick (f : filing) = Array.length f.rows.cusip in
  if quick cur = 0 || quick before = 0
  then None
  else (
    let now, n, listed = positions o map ~com cur.rows in
    if n < o.min_rows || n > o.max_rows
    then None
    else (
      let was, n0, listed0 = positions o map ~com before.rows in
      if n0 < 1 || n0 > o.max_prior
      then None
      else (
        let shared =
          Hashtbl.fold
            (fun c x l ->
               match Hashtbl.find_opt was c with
               | Some w ->
                 (c, { n = x; d = w; f = float_of_int x /. float_of_int w }) :: l
               | None -> l)
            now
            []
        in
        let k = List.length shared in
        if k < o.min_continuing
        then None
        else (
          let a = Array.of_list (List.map snd shared) in
          Array.sort compare_ratio a;
          let m = median o.median a in
          let continuing =
            List.map
              (fun (c, r) -> { c; a = direction o m r; r = direction o one r })
              shared
          in
          let only x y also sign =
            Hashtbl.fold
              (fun c _ l ->
                 if Hashtbl.mem y c || (o.listed && Hashtbl.mem also c)
                 then l
                 else { c; a = sign; r = sign } :: l)
              x
              []
          in
          Some
            { v_day = cur.day - end_
            ; v_accession = cur.accession
            ; continuing
            ; moves = only now was listed0 1 @ only was now listed (-1)
            }))))
;;

let order (a : filing) (b : filing) = compare (a.day, a.accession) (b.day, b.accession)

let choose how l =
  match how, List.sort order l with
  | _, [] -> None
  | Earliest, f :: _ -> Some f
  | Latest, l -> Some (List.nth l (List.length l - 1))
  | Earliest_day_last_accession, (f :: _ as l) ->
    let same = List.filter (fun (g : filing) -> g.day = f.day) l in
    Some (List.nth same (List.length same - 1))
;;

let pair_of o w filings =
  let period, prior, archive_end = dates w in
  let original (f : filing) =
    if o.form_only
    then f.form_original
    else if o.report_type
    then f.cover_original
    else f.marker_original
  in
  let late_enough (f : filing) = o.early <> Not_original || f.day > f.period in
  let of_period p =
    List.filter (fun f -> f.period = p && original f && late_enough f) filings
  in
  match choose o.current (of_period period) with
  | None -> None
  | Some cur ->
    let ok (f : filing) =
      match o.before with
      | Earlier_day -> f.day < cur.day
      | Earlier_day_or_accession -> order f cur < 0
      | Any_day -> true
    in
    let candidates =
      if o.any_quarter
      then (
        let l =
          List.filter
            (fun (f : filing) -> f.period < period && original f && late_enough f && ok f)
            filings
        in
        let last = List.fold_left (fun a (f : filing) -> max a f.period) min_int l in
        List.filter (fun (f : filing) -> f.period = last) l)
      else
        List.filter
          (fun (f : filing) -> ok f && ((not o.own_archive) || f.day <= archive_end))
          (of_period prior)
    in
    Option.map (fun p -> cur, p) (choose o.prior candidates)
;;

let by_filer (t : t) =
  let h = Hashtbl.create 16384 in
  List.iter
    (fun (f : filing) ->
       Hashtbl.replace h f.cik (f :: Option.value (Hashtbl.find_opt h f.cik) ~default:[]))
    t.filings;
  List.sort compare (Hashtbl.fold (fun k _ l -> k :: l) h [])
  |> List.map (fun k -> k, Hashtbl.find h k)
;;

(* --- Counts -------------------------------------------------------------------------------------------- *)

type counts =
  { events : int
  ; decided : int
  ; adjusted : int
  ; raw : int
  ; ties : int
  }

type figures = counts array

let conventions = [| "all"; "com"; "continuing"; "both" |]
let zero = { events = 0; decided = 0; adjusted = 0; raw = 0; ties = 0 }

let plus s a b =
  { events = a.events + (s * b.events)
  ; decided = a.decided + (s * b.decided)
  ; adjusted = a.adjusted + (s * b.adjusted)
  ; raw = a.raw + (s * b.raw)
  ; ties = a.ties + (s * b.ties)
  }
;;

let sub a b = Array.map2 (plus (-1)) a b
let list c = [ c.events; c.decided; c.adjusted; c.raw; c.ties ]

let figures l : figures =
  Array.of_list
    (List.map
       (fun (events, decided, adjusted, raw, ties) ->
          { events; decided; adjusted; raw; ties })
       l)
;;

let recorded = function
  | Spring ->
    figures
      [ 4796, 3250, 1972, 1959, 40
      ; 3041, 2029, 1156, 1146, 34
      ; 3089, 2009, 1236, 1196, 68
      ; 1870, 1179, 671, 644, 49
      ]
  | Summer ->
    figures
      [ 4751, 3153, 1934, 1921, 31
      ; 3000, 1986, 1120, 1103, 25
      ; 3020, 1901, 1124, 1109, 37
      ; 1853, 1167, 641, 619, 35
      ]
;;

let reported = function
  | Spring -> recorded Spring
  | Summer ->
    figures
      [ 4740, 3153, 1935, 1922, 31
      ; 3000, 1986, 1120, 1103, 25
      ; 3021, 1905, 1127, 1112, 37
      ; 1853, 1166, 640, 618, 35
      ]
;;

let agree a b =
  let n = ref 0 in
  Array.iteri
    (fun i x -> List.iter2 (fun u v -> if u = v then incr n) (list x) (list b.(i)))
    a;
  !n
;;

let threshold = 2

let outcome ~side ~raw ~later =
  { events = 1
  ; decided = Bool.to_int (later <> 0)
  ; adjusted = Bool.to_int (side * later > 0)
  ; raw = Bool.to_int (raw * later > 0)
  ; ties = Bool.to_int (raw = 0 && later <> 0)
  }
;;

(* One security: its votes as (day, accession, adjusted, raw). *)
let decide o l =
  let l =
    if o.early = Original_outside then List.filter (fun (d, _, _, _) -> d >= 1) l else l
  in
  let l = List.sort compare l in
  let later d =
    List.fold_left
      (fun s (d', _, a, _) -> if d' > d && d' <= d + o.outcome_last then s + a else s)
      0
      l
  in
  (* The opening balance (nothing, unless early reports open it) stands at the start of day 1. *)
  let rec go a r = function
    | [] -> None
    | (d, _, _, _) :: _ when d > o.last_day -> None
    | (d, k, a', r') :: rest ->
      let a = a + a'
      and r = r + r' in
      let closes =
        match rest with
        | (d', k', _, _) :: _ ->
          if d < 1 then d' >= 1 else d' <> d || (o.per_filing && k' <> k)
        | [] -> true
      in
      if closes && abs a >= threshold
      then Some (outcome ~side:a ~raw:r ~later:(later (max d 1)))
      else go a r rest
  in
  Option.value (go 0 0 l) ~default:zero
;;

type run =
  { figures : figures
  ; screened : (string, int * int) Hashtbl.t array
  }

let hash (v : votes) =
  List.fold_left
    (fun h x -> h + Hashtbl.hash (x.c, x.a, x.r))
    0
    (List.rev_append v.moves v.continuing)
;;

let run_filers t filers w o =
  let map, n = mapping t o.identifier in
  let end_, _, _ = dates w in
  let figures = Array.make 4 zero in
  let screened =
    Array.init 2 (fun k ->
      let com = k = 1 in
      let table = Hashtbl.create 8192 in
      let all = Array.make n []
      and cont = Array.make n [] in
      List.iter
        (fun (cik, filings) ->
           match pair_of o w filings with
           | None -> ()
           | Some (cur, prior) ->
             (match read_votes o map ~com ~end_ cur prior with
              | None -> ()
              | Some v ->
                Hashtbl.replace table cik (v.v_day, hash v);
                let put into x =
                  if x.a <> 0 || x.r <> 0
                  then into.(x.c) <- (v.v_day, v.v_accession, x.a, x.r) :: into.(x.c)
                in
                List.iter
                  (fun x ->
                     put all x;
                     put cont x)
                  v.continuing;
                List.iter (put all) v.moves))
        filers;
      let total = Array.fold_left (fun s l -> plus 1 s (decide o l)) zero in
      figures.(k) <- total all;
      figures.(k + 2) <- total cont;
      table)
  in
  { figures; screened }
;;

let run t w o = run_filers t (by_filer t) w o

type tested =
  { keys : string list
  ; spring : figures
  ; summer : figures
  ; touched : int * int
  }

let touched (a : run) (b : run) =
  let n = ref 0 in
  Array.iteri
    (fun i x ->
       let y = b.screened.(i) in
       Hashtbl.iter (fun k v -> if Hashtbl.find_opt y k <> Some v then incr n) x;
       Hashtbl.iter (fun k _ -> if not (Hashtbl.mem x k) then incr n) y)
    a.screened;
  !n
;;

(* The two windows at once: each run only reads the filings. *)
let both t filers o =
  let summer = Domain.spawn (fun () -> run_filers t filers Summer o) in
  let spring = run_filers t filers Spring o in
  spring, Domain.join summer
;;

type report =
  { subsets : tested list
  ; changes : tested list
  }

let subsets_of l =
  List.fold_right (fun x acc -> acc @ List.map (fun s -> x :: s) acc) (List.rev l) [ [] ]
  |> List.map (fun s -> List.filter (fun k -> List.mem k s) l)
  |> List.stable_sort (fun a b -> compare (List.length a) (List.length b))
;;

let report ?(progress = ignore) t =
  let filers = by_filer t in
  let against (spring0, summer0) keys o =
    let spring, summer = both t filers o in
    progress (if keys = [] then "start" else String.concat " " keys);
    { keys
    ; spring = spring.figures
    ; summer = summer.figures
    ; touched = touched spring0 spring, touched summer0 summer
    }
  in
  let from = both t filers merged in
  let subsets =
    List.map
      (fun keys -> against from keys (Result.get_ok (combined keys)))
      (subsets_of departures)
  in
  let from = both t filers rebuilt in
  let changes =
    List.filter_map
      (fun r ->
         if List.mem r.key departures
         then None
         else Some (against from [ r.key ] r.on_rebuilt))
      readings
  in
  { subsets; changes }
;;

(* --- Output -------------------------------------------------------------------------------------------- *)

let forty e = agree e.spring (recorded Spring) + agree e.summer (recorded Summer)

let figures_json (f : figures) =
  `Assoc
    (List.mapi
       (fun i c ->
          ( conventions.(i)
          , `Assoc
              [ "events", `Int c.events
              ; "decided", `Int c.decided
              ; "adjusted_correct", `Int c.adjusted
              ; "raw_correct", `Int c.raw
              ; "raw_ties", `Int c.ties
              ] ))
       (Array.to_list f))
;;

let tested_json e =
  `Assoc
    [ "readings", `List (List.map (fun k -> `String k) e.keys)
    ; "spring", figures_json e.spring
    ; "summer", figures_json e.summer
    ; "spring_equal", `Int (agree e.spring (recorded Spring))
    ; "summer_equal", `Int (agree e.summer (recorded Summer))
    ; "spring_filers_touched", `Int (fst e.touched)
    ; "summer_filers_touched", `Int (snd e.touched)
    ]
;;

let statement =
  "Equal counts show what a lost program may have done. They are no reason to adopt a \
   reading, and several readings can give the same counts."
;;

let to_json (t : t) r =
  `Assoc
    [ "schema", `String "thirteenf_forensic/1"
    ; "statement", `String statement
    ; "census", `Assoc (List.map (fun (k, n) -> k, `Int n) t.census)
    ; "from_merged", `List (List.map tested_json r.subsets)
    ; "from_rebuilt", `List (List.map tested_json r.changes)
    ]
;;

let to_markdown (t : t) r =
  let b = Buffer.create 8192 in
  let pr fmt = Printf.bprintf b fmt in
  let merged = List.hd r.subsets
  and rebuilt = List.nth r.subsets (List.length r.subsets - 1) in
  pr "# 13F summer gap probe\n\n%s\n\n" statement;
  pr
    "- Merged program's reading: %d/40 of its reported counts, %d/40 of the recorded ones.\n"
    (agree merged.spring (reported Spring) + agree merged.summer (reported Summer))
    (forty merged);
  pr "- With all four departures: %d/40 of the recorded counts.\n" (forty rebuilt);
  pr "\n| Rows and filings, all periods | Count |\n|---|---:|\n";
  List.iter (fun (k, n) -> pr "| %s | %d |\n" k n) t.census;
  let table (base : tested) l =
    pr
      "| Reading | Spring equal | Summer equal | Filers touched, spring and summer | |\n\
       |---|---:|---:|---:|---|\n";
    List.iter
      (fun e ->
         pr
           "| %s | %d | %d | %d, %d | %s |\n"
           (if e.keys = []
            then "none"
            else String.concat " + " (List.map (fun k -> "`" ^ k ^ "`") e.keys))
           (agree e.spring (recorded Spring))
           (agree e.summer (recorded Summer))
           (fst e.touched)
           (snd e.touched)
           (if forty e = 40
            then "all 40"
            else if
              e.keys <> base.keys
              && e.touched = (0, 0)
              && e.spring = base.spring
              && e.summer = base.summer
            then "no effect"
            else ""))
      l
  in
  pr
    "\n\
     ## Merged program, with each set of its departures from the rebuild removed\n\n\
     A filer is counted once for all shares and once for COM.\n\n";
  table merged r.subsets;
  pr "\n## Rebuild, with one further choice changed\n\n";
  table rebuilt r.changes;
  Buffer.contents b
;;

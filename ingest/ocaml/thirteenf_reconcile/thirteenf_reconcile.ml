(* Denominator waterfall for the 13F disclosure-cascade screen: thirteenf_reconcile.mli. *)

module T = Thirteenf
module P = Thirteenf_pairs
module SM = Map.Make (String)
module SS = Set.Make (String)

(* --- Exact naturals ------------------------------------------------------------------------------------ *)

(* Share counts are exact decimals and ratios of them are compared with products that overflow 63-bit
   integers, so a small natural-number type: little-endian base-10^9 digits, no high zeros, [] is zero.
   A digit product plus carry stays below 2 x 10^18, inside 63 bits, and most share counts are one digit. *)
module N = struct
  type t = int list

  let base = 1_000_000_000

  let rec of_int n =
    if n < 0
    then invalid_arg "N.of_int"
    else if n = 0
    then []
    else (n mod base) :: of_int (n / base)
  ;;

  let norm l =
    let rec strip = function
      | 0 :: r -> strip r
      | r -> r
    in
    List.rev (strip (List.rev l))
  ;;

  let add a b =
    let rec go a b carry =
      match a, b with
      | [], [] -> if carry = 0 then [] else [ carry ]
      | x :: a, [] | [], x :: a ->
        let s = x + carry in
        (s mod base) :: go a [] (s / base)
      | x :: a, y :: b ->
        let s = x + y + carry in
        (s mod base) :: go a b (s / base)
    in
    go a b 0
  ;;

  let mul_small a k =
    if k < 0 || k >= base then invalid_arg "N.mul_small";
    let rec go a carry =
      match a with
      | [] -> if carry = 0 then [] else [ carry ]
      | x :: a ->
        let p = (x * k) + carry in
        (p mod base) :: go a (p / base)
    in
    norm (go a 0)
  ;;

  let mul a b =
    let rec go acc shift = function
      | [] -> acc
      | y :: b -> go (add acc (shift @ mul_small a y)) (0 :: shift) b
    in
    norm (go [] [] b)
  ;;

  let compare a b =
    let la = List.length a
    and lb = List.length b in
    if la <> lb then compare la lb else compare (List.rev a) (List.rev b)
  ;;

  let is_zero a = a = []

  let pow10 k =
    List.fold_left (fun acc _ -> mul_small acc 10) (of_int 1) (List.init k Fun.id)
  ;;

  (* Decimal digits, most significant first: nine at a time from the right. *)
  let of_digits s =
    let rec go hi =
      if hi <= 0
      then []
      else (
        let lo = max 0 (hi - 9) in
        let d = ref 0 in
        for i = lo to hi - 1 do
          d := (10 * !d) + Char.code s.[i] - Char.code '0'
        done;
        !d :: go lo)
    in
    norm (go (String.length s))
  ;;
end

(* An exact decimal quantity: [mantissa / 10^scale]. *)
type qty =
  { mant : N.t
  ; scale : int
  }

(* Thirteenf keeps shares as filed: digits with an optional fraction. *)
let qty_of_shares s =
  let digits x = x <> "" && String.for_all (fun c -> c >= '0' && c <= '9') x in
  match String.split_on_char '.' s with
  | [ w ] when digits w -> { mant = N.of_digits w; scale = 0 }
  | [ w; f ] when digits w && digits f ->
    { mant = N.of_digits (w ^ f); scale = String.length f }
  | _ -> invalid_arg ("Thirteenf_reconcile: shares " ^ s)
;;

let rescale q s = if s = q.scale then q.mant else N.mul q.mant (N.pow10 (s - q.scale))

let add_qty a b =
  let s = max a.scale b.scale in
  { mant = N.add (rescale a s) (rescale b s); scale = s }
;;

(* A nonnegative rational with a positive denominator. *)
type ratio =
  { n : N.t
  ; d : N.t
  }

let ratio_of cur prior =
  let s = max cur.scale prior.scale in
  { n = rescale cur s; d = rescale prior s }
;;

let compare_ratio a b = N.compare (N.mul a.n b.d) (N.mul b.n a.d)

(* --- Conventions --------------------------------------------------------------------------------------- *)

type share_class =
  | Sh_no_option
  | Sh_no_option_titles of string list
  | Sh_no_option_title_contains of string list

type row_filter =
  | Sole_blank_other
  | Sole_any_other
  | Any_discretion

type row_count_basis =
  | Qualifying_cusips
  | Qualifying_rows
  | Qualifying_positive_rows
  | All_filed_rows

type prior_baseline =
  | Prior_original
  | Prior_as_known

type entries_exits =
  | Continuing_only
  | Entries_only
  | Exits_only
  | Entries_exits

type original_choice =
  | Certain_order
  | Filing_date_then_accession

type prior_rows =
  | Any_prior_rows
  | Prior_rows_at_most of int

type duplicate_rows =
  | Sum_as_filed
  | Count_once

type outcome_window =
  | Elapsed_seconds
  | Eastern_days

type even_median =
  | Mean_of_middle
  | Lower_middle
  | Upper_middle

type change_rule =
  | Excess_over_median
  | Ratio_to_median

type boundary =
  | Strict
  | Inclusive

type below_threshold =
  | Zero_vote
  | Omitted

type families =
  | Cik_is_family
  | Supplied_families

type tie_credit =
  | Tie_wrong
  | Tie_half
  | Tie_dropped

type convention =
  { share_class : share_class
  ; row_filter : row_filter
  ; row_count_basis : row_count_basis
  ; duplicate_rows : duplicate_rows
  ; original_choice : original_choice
  ; prior_baseline : prior_baseline
  ; prior_rows : prior_rows
  ; entries_exits : entries_exits
  ; even_median : even_median
  ; change_rule : change_rule
  ; boundary : boundary
  ; below_threshold : below_threshold
  ; clock : P.clock
  ; outcome_window : outcome_window
  ; families : families
  ; tie_credit : tie_credit
  }

type status =
  | Fixed of string
  | Rules_out of string list
  | Step_required
  | Open

type dimension =
  { key : string
  ; variants : string list
  ; status : status
  ; governs : string
  ; source : string
  ; note : string
  }

let run3 = "audit/context/2026-12-15-astra-run3-nonkalshi.md"
let src line = Printf.sprintf "%s:%d" run3 line

let screen_text =
  "The preliminary screen used original holdings reports, common-share rows, sole \
   investment discretion, blank other-manager fields, 20-300 qualifying holding rows, at \
   least 15 continuing positions and a 10% position-change threshold relative to the \
   manager's median continuing-position change."
;;

(* Class titles as compared: trimmed, upper-cased, sorted, without repeats. *)
let norm_titles l =
  List.sort_uniq compare (List.map (fun t -> String.uppercase_ascii (String.trim t)) l)
;;

(* Each field of [convention], in the order [path] changes them: the screen's inputs first, the scoring last. *)
let fields
  : (string * string list * status * string * string * string * (convention -> string))
      list
  =
  [ ( "share_class"
    , [ "sh_no_option"; "sh_no_option_titles"; "sh_no_option_title_contains" ]
    , Step_required
    , screen_text
    , src 158
    , "Common-share rows are required; how a row is classified as common is not stated. \
       sh_no_option keeps every SH row without an option whatever its title (preferred \
       shares and funds included), so it is the weakest classifier, not a common-share \
       test. sh_no_option_title_contains is a substring test, as the 2025 desktop runs \
       used for COM."
    , fun c ->
        match c.share_class with
        | Sh_no_option -> "sh_no_option"
        | Sh_no_option_titles l ->
          "sh_no_option_titles[" ^ String.concat "|" (norm_titles l) ^ "]"
        | Sh_no_option_title_contains l ->
          "sh_no_option_title_contains[" ^ String.concat "|" (norm_titles l) ^ "]" )
  ; ( "row_filter"
    , [ "sole_blank_other"; "sole_any_other"; "any_discretion" ]
    , Fixed "sole_blank_other"
    , screen_text
    , src 158
    , "Sole investment discretion and blank other-manager fields."
    , fun c ->
        match c.row_filter with
        | Sole_blank_other -> "sole_blank_other"
        | Sole_any_other -> "sole_any_other"
        | Any_discretion -> "any_discretion" )
  ; ( "row_count_basis"
    , [ "qualifying_cusips"
      ; "qualifying_rows"
      ; "qualifying_positive_rows"
      ; "all_filed_rows"
      ]
    , Rules_out [ "all_filed_rows" ]
    , screen_text
    , src 158
    , "The bounds 20-300 and 15 are fixed; 'qualifying' rows are the filtered ones, so \
       counting every filed row departs; whether they are counted per CUSIP or per row \
       is not stated, nor whether a row of zero shares is one. qualifying_rows counts \
       it; qualifying_positive_rows does not."
    , fun c ->
        match c.row_count_basis with
        | Qualifying_cusips -> "qualifying_cusips"
        | Qualifying_rows -> "qualifying_rows"
        | Qualifying_positive_rows -> "qualifying_positive_rows"
        | All_filed_rows -> "all_filed_rows" )
  ; ( "duplicate_rows"
    , [ "sum_as_filed"; "count_once" ]
    , Open
    , screen_text
    , src 158
    , "Whether rows of one filing that repeat every reported field are separate lots or \
       one lot reported twice is not stated. count_once keeps the first of each."
    , fun c ->
        match c.duplicate_rows with
        | Sum_as_filed -> "sum_as_filed"
        | Count_once -> "count_once" )
  ; ( "original_choice"
    , [ "certain_order"; "filing_date_then_accession" ]
    , Open
    , screen_text
    , src 158
    , "Which original is screened when a filer has two for one period is not stated. \
       certain_order needs the first to be certainly first and excludes the filer \
       otherwise; filing_date_then_accession is what the 2025 desktop runs used, and \
       orders the prior report by filing date too."
    , fun c ->
        match c.original_choice with
        | Certain_order -> "certain_order"
        | Filing_date_then_accession -> "filing_date_then_accession" )
  ; ( "prior_baseline"
    , [ "prior_original"; "prior_as_known" ]
    , Open
    , screen_text
    , src 158
    , "Original holdings reports are screened; whether the prior-quarter baseline \
       applies amendments known by the current filing is not stated. Amendments are \
       never backdated under either."
    , fun c ->
        match c.prior_baseline with
        | Prior_original -> "prior_original"
        | Prior_as_known -> "prior_as_known" )
  ; ( "prior_rows"
    , [ "any"; "at_most" ]
    , Open
    , screen_text
    , src 158
    , "The bounds are stated for the qualifying rows of the screened report only. The \
       2025 desktop runs also bounded the prior report at 1,000 qualifying rows."
    , fun c ->
        match c.prior_rows with
        | Any_prior_rows -> "any"
        | Prior_rows_at_most n -> Printf.sprintf "at_most[%d]" n )
  ; ( "entries_exits"
    , [ "continuing_only"; "entries_only"; "exits_only"; "entries_exits" ]
    , Open
    , screen_text
    , src 158
    , "Continuing positions set the median; whether new and closed positions are \
       disclosures is not stated."
    , fun c ->
        match c.entries_exits with
        | Continuing_only -> "continuing_only"
        | Entries_only -> "entries_only"
        | Exits_only -> "exits_only"
        | Entries_exits -> "entries_exits" )
  ; ( "even_median"
    , [ "mean_of_middle"; "lower_middle"; "upper_middle" ]
    , Open
    , screen_text
    , src 158
    , "The median of an even number of continuing positions is not defined in the text."
    , fun c ->
        match c.even_median with
        | Mean_of_middle -> "mean_of_middle"
        | Lower_middle -> "lower_middle"
        | Upper_middle -> "upper_middle" )
  ; ( "change_rule"
    , [ "excess_over_median"; "ratio_to_median" ]
    , Step_required
    , screen_text
    , src 158
    , "A 10% threshold relative to the median change is fixed in words; its arithmetic \
       (difference or ratio) is not."
    , fun c ->
        match c.change_rule with
        | Excess_over_median -> "excess_over_median"
        | Ratio_to_median -> "ratio_to_median" )
  ; ( "boundary"
    , [ "strict"; "inclusive" ]
    , Open
    , screen_text
    , src 158
    , "Whether a change of exactly 10% passes the threshold is not stated."
    , fun c ->
        match c.boundary with
        | Strict -> "strict"
        | Inclusive -> "inclusive" )
  ; ( "below_threshold"
    , [ "zero_vote"; "omitted" ]
    , Open
    , "1,781 signals; 1,111 with nonzero subsequent imbalance."
    , src 163
    , "Whether a held position below the threshold makes its manager 'disclosed' (a zero \
       vote) is not stated, and it moves both the outcome and the zero-imbalance count."
    , fun c ->
        match c.below_threshold with
        | Zero_vote -> "zero_vote"
        | Omitted -> "omitted" )
  ; ( "clock"
    , [ "known_at"; "filing_day" ]
    , Open
    , "The first daily net breadth crossing of +-2 within the first 42 calendar days \
       (2025); 'Replay early disclosures chronologically' (2026)."
    , src 160 ^ ", " ^ src 176
    , "The 2025 screen crossed daily; the 2026 replay's clock is not stated. Known_at is \
       the point-in-time clock; Filing_day is a separate stratum. Reproducing the 2025 \
       figures points to filing_day, since they crossed daily."
    , fun c ->
        match c.clock with
        | P.Known_at -> "known_at"
        | P.Filing_day -> "filing_day" )
  ; ( "outcome_window"
    , [ "elapsed_seconds"; "eastern_days" ]
    , Open
    , "Predict the net direction of independent managers still undisclosed over the \
       subsequent seven calendar days."
    , src 177
    , "On the filing_day clock both are the seven Eastern filing dates after the \
       decision's (settled 2026-12-22). On known_at, elapsed_seconds ends 7 x 86,400 s \
       after the decision and eastern_days at the end of the seventh Eastern date after \
       it; which one is meant is not stated."
    , fun c ->
        match c.outcome_window with
        | Elapsed_seconds -> "elapsed_seconds"
        | Eastern_days -> "eastern_days" )
  ; ( "families"
    , [ "cik_is_family"; "supplied_families" ]
    , Step_required
    , "Reconstruct manager families from CIK, CRD, other-manager and shared-discretion \
       relationships."
    , src 173
    , "Required for the 2026 test, not described for the 2025 screen; how families are \
       built is wave 20E's question, supplied here as labels."
    , fun c ->
        match c.families with
        | Cik_is_family -> "cik_is_family"
        | Supplied_families -> "supplied_families" )
  ; ( "tie_credit"
    , [ "tie_wrong"; "tie_half"; "tie_dropped" ]
    , Rules_out [ "tie_dropped" ]
    , "Compare against raw breadth on identical events."
    , src 178
    , "How a raw-breadth tie is scored is not stated; dropping ties gives raw breadth \
       another denominator than adjusted breadth, which identical events rule out. \
       608.5/1111 (half credit) and 608/1110 (one tie dropped) both round to 54.77%; no \
       integer out of 1,111 does."
    , fun c ->
        match c.tie_credit with
        | Tie_wrong -> "tie_wrong"
        | Tie_half -> "tie_half"
        | Tie_dropped -> "tie_dropped" )
  ]
;;

let dimensions =
  List.map
    (fun (key, variants, status, governs, source, note, _) ->
       { key; variants; status; governs; source; note })
    fields
;;

let threshold = 2
let decide_days = 42
let outcome_days = 7
let min_rows = 20
let max_rows = 300
let min_continuing = 15

let fixed_settings =
  [ "current_report", "original holdings reports only", src 158
  ; "row_bounds", "20-300 qualifying holding rows", src 158
  ; "continuing_positions", "at least 15", src 158
  ; "change_magnitude", "10% relative to the manager's median continuing change", src 158
  ; "breadth_threshold", "net +-2, first crossing per security", src 160
  ; "decision_window", "the first 42 calendar days", src 160
  ; "outcome_window", "the subsequent seven calendar days", src 177
  ; ( "zero_outcomes"
    , "scored separately, never dropped; the accuracy denominator is decided outcomes"
    , src 178 )
  ]
;;

let held_open =
  [ ( "decision_window_anchor"
    , "the 42 days start the day after the period end, US Eastern calendar days \
       (Filing_day: filing dates)" )
  ; ( "outcome_direction"
    , "outcomes use the adjusted direction rule, as Thirteenf_pairs builds them" )
  ; ( "current_amendments"
    , "current-period amendments are not screened and not passed to Thirteenf_pairs" )
  ; "zero_share_rows", "a CUSIP whose summed shares are zero is not a position"
  ; ( "continuing_definition"
    , "positive summed shares in both quarters after the same filters" )
  ; ( "ratio_rule_down"
    , "under ratio_to_median, down is below 9/10 of the median, not below 10/11" )
  ]
;;

let codes c = List.map (fun (key, _, _, _, _, _, f) -> key, f c) fields

let departures c =
  List.filter_map
    (fun (key, _, status, _, _, _, f) ->
       match status with
       | Fixed v when f c <> v -> Some key
       | Rules_out l when List.mem (f c) l -> Some key
       | _ -> None)
    fields
;;

(* --- Input and screen ---------------------------------------------------------------------------------- *)

type filing = T.submission * T.holding list

type manager =
  { cik : string
  ; current : filing list
  ; prior : filing list
  }

type input =
  { period_end : string
  ; managers : manager list
  ; issuers : (string * string) list
  ; family_at : P.families option
  ; family_changes : int list option
  }

type manager_reason =
  | No_current_original
  | Multiple_current_originals
  | No_prior
  | Prior_not_yet_known
  | Prior_ambiguous
  | Prior_rows_out_of_bounds
  | Too_few_rows
  | Too_many_rows
  | Too_few_continuing

let all_reasons =
  [ No_current_original
  ; Multiple_current_originals
  ; No_prior
  ; Prior_not_yet_known
  ; Prior_ambiguous
  ; Prior_rows_out_of_bounds
  ; Too_few_rows
  ; Too_many_rows
  ; Too_few_continuing
  ]
;;

let manager_reason_code = function
  | No_current_original -> "no_current_original"
  | Multiple_current_originals -> "multiple_current_originals"
  | No_prior -> "no_prior"
  | Prior_not_yet_known -> "prior_not_yet_known"
  | Prior_ambiguous -> "prior_ambiguous"
  | Prior_rows_out_of_bounds -> "prior_rows_out_of_bounds"
  | Too_few_rows -> "too_few_rows"
  | Too_many_rows -> "too_many_rows"
  | Too_few_continuing -> "too_few_continuing"
;;

type screen =
  { managers : int
  ; excluded : (manager_reason * int) list
  ; eligible : int
  ; continuing : int
  ; entries : int
  ; exits : int
  ; later_originals : int
  ; adjusted : int * int * int
  ; raw : int * int * int
  ; disclosures : int
  }

type score =
  { num2 : int
  ; den2 : int
  ; percent : string option
  }

type stratum_score =
  { timing : P.timing
  ; adjusted : score
  ; raw : score
  }

type issuer_mapping =
  | Undated_issuers
  | Dated_issuers

type step =
  { convention : convention
  ; screened : string list
  ; issuer_mapping : issuer_mapping
  ; changed : (string * string * string) option
  ; departs : string list
  ; screen : screen
  ; pairs_exclusions : int
  ; before_window : int
  ; no_crossing : int
  ; raw_unreadable_dates : int
  ; report : P.report
  ; events : P.event list
  ; arms : (string * (string * P.prediction) list) list
  ; scores : stratum_score list
  }

let contains s sub =
  let n = String.length s
  and m = String.length sub in
  let rec go i = i + m <= n && (String.sub s i m = sub || go (i + 1)) in
  go 0
;;

let keeps_row c =
  let title (h : T.holding) = String.uppercase_ascii (String.trim h.class_title) in
  let title_ok =
    match c.share_class with
    | Sh_no_option -> fun _ -> true
    | Sh_no_option_titles l ->
      let l = norm_titles l in
      fun h -> List.mem (title h) l
    | Sh_no_option_title_contains l ->
      let l = List.filter (( <> ) "") (norm_titles l) in
      fun h ->
        let t = title h in
        List.exists (contains t) l
  in
  fun (h : T.holding) ->
    (not h.principal)
    && h.put_call = T.No_option
    && title_ok h
    &&
    match c.row_filter with
    | Sole_blank_other -> h.discretion = T.Sole && String.trim h.other_managers_raw = ""
    | Sole_any_other -> h.discretion = T.Sole
    | Any_discretion -> true
;;

(* The rows a filing contributes: with [Count_once], the first of each set of rows equal in every reported field
   (INFOTABLE_SK, a row number, aside). *)
let filed_rows c rows =
  match c.duplicate_rows with
  | Sum_as_filed -> rows
  | Count_once ->
    let seen = Hashtbl.create 64 in
    List.filter
      (fun (h : T.holding) ->
         let k =
           ( (h.issuer, h.class_title, h.cusip, h.figi)
           , (h.shares, h.principal, h.put_call, h.discretion, h.other_managers_raw) )
         in
         if Hashtbl.mem seen k
         then false
         else (
           Hashtbl.replace seen k ();
           true))
      rows
;;

(* Positive positions by CUSIP: shares of the kept rows, summed exactly. *)
let positions c rows =
  let keeps = keeps_row c in
  List.fold_left
    (fun m (h : T.holding) ->
       if keeps h
       then (
         let q = qty_of_shares h.shares in
         SM.update
           h.cusip
           (function
             | None -> Some q
             | Some p -> Some (add_qty p q))
           m)
       else m)
    SM.empty
    rows
  |> SM.filter (fun _ q -> not (N.is_zero q.mant))
;;

let held_cusips c rows = List.map fst (SM.bindings (positions c (filed_rows c rows)))

let median c ratios =
  let a = Array.of_list (List.sort compare_ratio ratios) in
  let k = Array.length a in
  if k mod 2 = 1
  then a.(k / 2)
  else (
    let lo = a.((k / 2) - 1)
    and hi = a.(k / 2) in
    match c.even_median with
    | Lower_middle -> lo
    | Upper_middle -> hi
    | Mean_of_middle ->
      { n = N.add (N.mul lo.n hi.d) (N.mul hi.n lo.d)
      ; d = N.mul_small (N.mul lo.d hi.d) 2
      })
;;

let one = { n = N.of_int 1; d = N.of_int 1 }

(* The direction of [rho] against [m]: [Excess_over_median] compares [rho - m] with +-1/10 and
   [Ratio_to_median] compares [rho / m] with 11/10 and 9/10, as products of naturals. With [m = 1] both are
   raw breadth's [rho] against 11/10 and 9/10. *)
let direction c m rho =
  let s = N.mul_small in
  let up, down =
    match c.change_rule with
    | Excess_over_median ->
      ( N.compare (s (N.mul rho.n m.d) 10) (N.mul rho.d (N.add (s m.n 10) m.d))
      , N.compare (N.mul (N.add (s rho.n 10) rho.d) m.d) (s (N.mul rho.d m.n) 10) )
    | Ratio_to_median ->
      ( N.compare (s (N.mul rho.n m.d) 10) (s (N.mul rho.d m.n) 11)
      , N.compare (s (N.mul rho.n m.d) 10) (s (N.mul rho.d m.n) 9) )
  in
  match c.boundary with
  | Strict -> if up > 0 then P.Increase else if down < 0 then P.Decrease else P.Unchanged
  | Inclusive ->
    if up >= 0 then P.Increase else if down <= 0 then P.Decrease else P.Unchanged
;;

type screened =
  { cur : T.submission
  ; cont : int
  ; n_entries : int
  ; n_exits : int
  ; later : int
  ; dirs : (string * P.direction * P.direction) list (* CUSIP, adjusted, raw *)
  }

type manager_result =
  | Excluded of manager_reason
  | Screened of screened

(* A holdings (or combination) report that amends nothing. A notice carries no holdings, so it is never the
   original report, whatever its form type says. *)
let is_original ((s : T.submission), _) =
  s.amendment = T.Original && s.report_type <> T.Notice
;;

(* The current original: the earliest, which must be certainly before every other original of the period. A
   later original is not screened and never removes the manager after the fact; it is counted in
   [later_originals]. With [Filing_date_then_accession] the least filing date, then accession, is first. On the
   [Known_at] clock it is first among the reports in hand when the filer's first one is: a report dated earlier
   but received later neither replaces that one nor removes the filer, since either would revise a decision. *)
let first_original c filings =
  let key ((s : T.submission), _) =
    match c.original_choice, c.clock with
    | Certain_order, _ -> s.availability.lo, "", s.accession
    | Filing_date_then_accession, P.Known_at ->
      s.availability.hi, s.filing_date, s.accession
    | Filing_date_then_accession, P.Filing_day -> 0, s.filing_date, s.accession
  in
  match
    List.sort (fun a b -> compare (key a) (key b)) (List.filter is_original filings)
  with
  | [] -> Error No_current_original
  | ((first : T.submission), _) :: rest as all ->
    if
      c.original_choice = Certain_order
      && List.exists
           (fun ((s : T.submission), _) -> s.availability.lo <= first.availability.hi)
           rest
    then Error Multiple_current_originals
    else Ok (List.hd all, List.length rest)
;;

let prior_original c (cur : T.submission) prior =
  let originals = List.filter is_original prior in
  let none_yet = if originals = [] then Error No_prior else Error Prior_not_yet_known in
  match c.original_choice with
  | Certain_order ->
    let t = cur.availability.lo in
    (* Only prior originals that may have been known by [t] bear on the baseline. *)
    (match
       List.filter (fun ((s : T.submission), _) -> s.availability.lo <= t) originals
     with
     | [] -> none_yet
     | _ :: _ :: _ -> Error Prior_ambiguous
     | [ (s, rows) ] ->
       if s.availability.hi <= t then Ok rows else Error Prior_not_yet_known)
  | Filing_date_then_accession ->
    (match
       List.sort
         (fun ((a : T.submission), _) ((b : T.submission), _) ->
            compare (a.filing_date, a.accession) (b.filing_date, b.accession))
         (List.filter
            (fun ((s : T.submission), _) ->
               s.filing_date < cur.filing_date
               && (c.clock = P.Filing_day || s.availability.hi <= cur.availability.lo))
            originals)
     with
     | [] -> none_yet
     | (_, rows) :: _ -> Ok rows)
;;

let screen_manager c (m : manager) =
  match first_original c m.current with
  | Error r -> Excluded r
  | Ok ((cur, cur_rows), later) ->
    let prior =
      match c.prior_baseline with
      | Prior_original -> prior_original c cur m.prior
      | Prior_as_known ->
        if m.prior = []
        then Error No_prior
        else (
          match T.view_at cur.availability.lo m.prior with
          | T.Known { rows; _ } -> Ok rows
          | T.Nothing_known _ -> Error Prior_not_yet_known
          | T.Ambiguous _ -> Error Prior_ambiguous)
    in
    (match prior with
     | Error r -> Excluded r
     | Ok prior_rows ->
       let cur_rows = filed_rows c cur_rows
       and prior_rows = filed_rows c prior_rows in
       let now = positions c cur_rows
       and before = positions c prior_rows in
       let count rows positive =
         match c.row_count_basis with
         | Qualifying_cusips -> SM.cardinal positive
         | Qualifying_rows -> List.length (List.filter (keeps_row c) rows)
         | Qualifying_positive_rows ->
           let keeps = keeps_row c in
           List.length
             (List.filter
                (fun (h : T.holding) ->
                   keeps h && not (N.is_zero (qty_of_shares h.shares).mant))
                rows)
         | All_filed_rows -> List.length rows
       in
       let n_rows = count cur_rows now in
       let prior_ok =
         match c.prior_rows with
         | Any_prior_rows -> true
         | Prior_rows_at_most k ->
           let n = count prior_rows before in
           n >= 1 && n <= k
       in
       let continuing =
         SM.fold
           (fun cusip q acc ->
              match SM.find_opt cusip before with
              | Some p -> (cusip, ratio_of q p) :: acc
              | None -> acc)
           now
           []
       in
       let entries = SM.filter (fun k _ -> not (SM.mem k before)) now in
       let exits = SM.filter (fun k _ -> not (SM.mem k now)) before in
       if not prior_ok
       then Excluded Prior_rows_out_of_bounds
       else if n_rows < min_rows
       then Excluded Too_few_rows
       else if n_rows > max_rows
       then Excluded Too_many_rows
       else if List.length continuing < min_continuing
       then Excluded Too_few_continuing
       else (
         let m = median c (List.map snd continuing) in
         let cont_dirs =
           List.map
             (fun (cusip, rho) -> cusip, direction c m rho, direction c one rho)
             continuing
         in
         let ins =
           List.map (fun (k, _) -> k, P.Increase, P.Increase) (SM.bindings entries)
         and outs =
           List.map (fun (k, _) -> k, P.Decrease, P.Decrease) (SM.bindings exits)
         in
         let moves =
           match c.entries_exits with
           | Continuing_only -> []
           | Entries_only -> ins
           | Exits_only -> outs
           | Entries_exits -> ins @ outs
         in
         Screened
           { cur
           ; cont = List.length continuing
           ; n_entries = SM.cardinal entries
           ; n_exits = SM.cardinal exits
           ; later
           ; dirs = List.sort compare (cont_dirs @ moves)
           }))
;;

(* --- Dates --------------------------------------------------------------------------------------------- *)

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
  let y = yoe + (era * 400) + if m <= 2 then 1 else 0 in
  Printf.sprintf "%04d-%02d-%02d" y m d
;;

let day_number s =
  match T.parse_date s with
  | Some iso when iso = s ->
    Scanf.sscanf iso "%4d-%2d-%2d" (fun y m d -> Some (days_from_civil y m d))
  | _ -> None
;;

(* The [Filing_day] clock's label for a filing date, read strictly: an impossible date such as 2025-09-31 is no
   date (the disclosure is not placed), never rolled to the next day. *)
let filing_day_label s = Option.map (fun dn -> dn * 86400) (day_number s)

let embargo_day =
  match day_number T.embargo_start with
  | Some d -> d
  | None -> invalid_arg "Thirteenf_reconcile: embargo start"
;;

(* The earliest instant of the embargo date in any zone: its UTC midnight less 14 hours (UTC+14). *)
let embargo_utc = (embargo_day * 86400) - (14 * 3600)

(* The rule Thirteenf_pairs applies to the filings it is given (it keeps that check private): the filing date as a
   parsed day, in any spelling {!Thirteenf.parse_date} reads, never compared as a string, and the availability
   against the embargo's earliest instant. Here it runs over every filing, including ones only the raw arm reads,
   which Thirteenf_pairs never sees. A filing date that names no real day is not a date: the filing is set aside
   (as Thirteenf_pairs excludes it), never refused for it, though its availability is still checked. *)
let refuse_protected (s : T.submission) =
  let reaches = function
    | Some dn -> dn >= embargo_day
    | None -> false
  in
  if
    reaches (Option.bind (T.parse_date s.filing_date) day_number)
    || s.availability.hi >= embargo_utc
  then
    raise
      (T.Fatal (Printf.sprintf "accession %s reaches the protected window" s.accession))
;;

let eastern_midnight dn =
  match T.utc_of_eastern (civil_from_days dn) 0 0 0 with
  | Ok t -> t
  | Error e -> invalid_arg ("Thirteenf_reconcile: " ^ e)
;;

(* Decision window: the 42 calendar days after the period end. *)
let pairs_config c pe =
  let first = pe + 1 in
  let decide_from, decide_until =
    match c.clock with
    | P.Known_at -> eastern_midnight first, eastern_midnight (first + decide_days) - 1
    | P.Filing_day -> first * 86400, (first + decide_days - 1) * 86400
  in
  { P.clock = c.clock
  ; threshold
  ; decide_from
  ; decide_until
  ; outcome_span = outcome_days * 86400
  }
;;

(* --- Raw arm ------------------------------------------------------------------------------------------- *)

let combine = function
  | [] -> None
  | v :: rest -> Some (if List.for_all (( = ) v) rest then v else `Split)
;;

let vote = function
  | P.Increase -> `Up
  | P.Decrease -> `Down
  | P.Unchanged -> `Zero
;;

(* Raw breadth at [t]: the families, as known at [t], of raw disclosures certainly known by [t] (as
   [Thirteenf_pairs] counts the decision side), each one vote from its managers, each manager one vote from its
   rows. A filer with no single family at [t] does not vote. *)
let raw_prediction c ~(families : P.families) (raw : P.disclosure list) t =
  (* As Thirteenf_pairs places a disclosure: one whose filing date is no real [YYYY-MM-DD] day is set aside on
     either clock, so both arms count the same filings. *)
  let time (d : P.disclosure) =
    match c.clock, filing_day_label d.sub.filing_date with
    | _, None -> None
    | P.Known_at, Some _ -> Some d.sub.availability.hi
    | P.Filing_day, label -> label
  in
  let fams =
    List.fold_left
      (fun m (d : P.disclosure) ->
         match time d, families ~known_at:t d.sub.cik with
         | Some hi, P.Family family when hi <= t ->
           let mgrs = Option.value (SM.find_opt family m) ~default:SM.empty in
           let rows = Option.value (SM.find_opt d.sub.cik mgrs) ~default:[] in
           SM.add family (SM.add d.sub.cik (vote d.direction :: rows) mgrs) m
         | _ -> m)
      SM.empty
      raw
  in
  let net =
    SM.fold
      (fun _ mgrs acc ->
         let mv = SM.fold (fun _ rows l -> Option.get (combine rows) :: l) mgrs [] in
         match Option.get (combine mv) with
         | `Up -> acc + 1
         | `Down -> acc - 1
         | `Zero | `Split -> acc)
      fams
      0
  in
  if net > 0 then P.Predict_up else if net < 0 then P.Predict_down else P.Abstain
;;

(* --- Run ----------------------------------------------------------------------------------------------- *)

type position_change =
  { p_cusip : string
  ; p_adjusted : P.direction
  ; p_raw : P.direction
  }

type screened_manager =
  { s_cik : string
  ; result : (T.submission * position_change list, manager_reason) result
  }

let screen_managers c managers =
  List.map
    (fun (m : manager) ->
       { s_cik = m.cik
       ; result =
           (match screen_manager c m with
            | Excluded r -> Error r
            | Screened s ->
              Ok
                ( s.cur
                , List.map
                    (fun (p_cusip, p_adjusted, p_raw) -> { p_cusip; p_adjusted; p_raw })
                    s.dirs ))
       })
    managers
;;

let validate (input : input) pe =
  let ciks = List.map (fun (m : manager) -> m.cik) input.managers in
  if List.length (List.sort_uniq compare ciks) <> List.length ciks
  then invalid_arg "Thirteenf_reconcile.run: repeated CIK";
  (* Every filing, including ones no arm would use, before anything else reads it. *)
  List.iter
    (fun (m : manager) ->
       List.iter (fun (s, _) -> refuse_protected s) (m.current @ m.prior))
    input.managers;
  List.iter
    (fun (m : manager) ->
       let all = m.current @ m.prior in
       if List.exists (fun ((s : T.submission), _) -> s.cik <> m.cik) all
       then invalid_arg ("Thirteenf_reconcile.run: filing of another CIK under " ^ m.cik);
       if
         List.exists
           (fun ((s : T.submission), _) -> s.period <> input.period_end)
           m.current
       then
         invalid_arg
           ("Thirteenf_reconcile.run: current filing of another period, " ^ m.cik);
       match
         List.sort_uniq
           compare
           (List.map (fun ((s : T.submission), _) -> s.period) m.prior)
       with
       | [] -> ()
       | [ p ] ->
         (match day_number p with
          | Some d when d < pe -> ()
          | _ ->
            invalid_arg
              ("Thirteenf_reconcile.run: prior period not before current, " ^ m.cik))
       | _ ->
         invalid_arg
           ("Thirteenf_reconcile.run: prior filings of several periods, " ^ m.cik))
    input.managers
;;

let score_of_tally tc (t : P.tally) =
  let decided = t.correct + t.wrong + t.abstain in
  let num2, den2 =
    match tc with
    | Tie_wrong -> 2 * t.correct, 2 * decided
    | Tie_half -> (2 * t.correct) + t.abstain, 2 * decided
    | Tie_dropped -> 2 * t.correct, 2 * (decided - t.abstain)
  in
  { num2; den2; percent = (if den2 = 0 then None else Some (P.percent num2 den2)) }
;;

type dated_issuer =
  { d_cusip : string
  ; d_issuer : string
  ; d_known_at : int
  }

let issuer_mapping_code = function
  | Undated_issuers -> "undated"
  | Dated_issuers -> "dated"
;;

(* One lookup for both forms. Two issuers for one CUSIP (at one time) are refused: any choice between them would
   be a guess, and picking by list order made the result depend on it. *)
let issuer_of ?dated_issuers (input : input) =
  match dated_issuers with
  | None ->
    let m =
      List.fold_left
        (fun m (cusip, issuer) ->
           match SM.find_opt cusip m with
           | Some i when i <> issuer ->
             invalid_arg
               (Printf.sprintf
                  "Thirteenf_reconcile.run: CUSIP %s is mapped to two issuers"
                  cusip)
           | _ -> SM.add cusip issuer m)
        SM.empty
        input.issuers
    in
    fun cusip _ -> SM.find_opt cusip m
  | Some dated ->
    if input.issuers <> []
    then invalid_arg "Thirteenf_reconcile.run: both dated and undated issuers";
    let m =
      List.fold_left
        (fun m d ->
           SM.update d.d_cusip (fun l -> Some (d :: Option.value l ~default:[])) m)
        SM.empty
        dated
      |> SM.map (fun l ->
        let l = List.sort (fun a b -> compare b.d_known_at a.d_known_at) l in
        ignore
          (List.fold_left
             (fun prev d ->
                (match prev with
                 | Some p when p.d_known_at = d.d_known_at && p.d_issuer <> d.d_issuer ->
                   invalid_arg
                     (Printf.sprintf
                        "Thirteenf_reconcile.run: CUSIP %s is mapped to two issuers at \
                         one time"
                        d.d_cusip)
                 | _ -> ());
                Some d)
             None
             l);
        l)
    in
    fun cusip (s : T.submission) ->
      Option.bind (SM.find_opt cusip m) (fun l ->
        Option.map
          (fun d -> d.d_issuer)
          (List.find_opt (fun d -> d.d_known_at <= s.availability.lo) l))
;;

let run ?dated_issuers (input : input) c =
  let pe =
    match day_number input.period_end with
    | Some d -> d
    | None -> invalid_arg ("Thirteenf_reconcile.run: period end " ^ input.period_end)
  in
  validate input pe;
  let issuer_of = issuer_of ?dated_issuers input in
  let results = List.map (fun (m : manager) -> screen_manager c m) input.managers in
  let excluded =
    List.map
      (fun r -> r, List.length (List.filter (( = ) (Excluded r)) results))
      all_reasons
  in
  let screened =
    List.filter_map
      (function
        | Screened s -> Some s
        | Excluded _ -> None)
      results
  in
  let tri dirs =
    List.fold_left
      (fun (u, d, z) x ->
         match x with
         | P.Increase -> u + 1, d, z
         | P.Decrease -> u, d + 1, z
         | P.Unchanged -> u, d, z + 1)
      (0, 0, 0)
      dirs
  in
  let used = List.concat_map (fun s -> List.map (fun x -> s.cur, x) s.dirs) screened in
  let keep dir = not (dir = P.Unchanged && c.below_threshold = Omitted) in
  let disclosure cur cusip direction =
    { P.sub = cur; cusip; issuer = issuer_of cusip cur; direction }
  in
  let adjusted_ds =
    List.filter_map
      (fun (cur, (cusip, a, _)) -> if keep a then Some (disclosure cur cusip a) else None)
      used
  in
  let raw_ds =
    List.filter_map
      (fun (cur, (cusip, _, r)) -> if keep r then Some (disclosure cur cusip r) else None)
      used
  in
  (* A CIK is itself at every instant, so the identity lookup knows nothing early. *)
  let families, family_changes =
    match c.families, input.family_at with
    | Cik_is_family, _ -> (fun ~known_at:_ cik -> P.Family cik), Some []
    | Supplied_families, Some f -> f, input.family_changes
    | Supplied_families, None ->
      invalid_arg "Thirteenf_reconcile.run: supplied_families needs input.family_at"
  in
  let outcome_end =
    match c.outcome_window, c.clock with
    | Eastern_days, P.Known_at -> Some (P.eastern_days_after outcome_days)
    | Eastern_days, P.Filing_day | Elapsed_seconds, _ -> None
  in
  let built =
    P.build ?family_changes ?outcome_end (pairs_config c pe) ~families adjusted_ds
  in
  (* Raw disclosures with a mapped CUSIP; their families are asked at each decision, as the adjusted side's. *)
  let raw_by_issuer =
    List.fold_left
      (fun m (d : P.disclosure) ->
         match d.issuer with
         | Some issuer ->
           SM.update issuer (fun l -> Some (d :: Option.value l ~default:[])) m
         | None -> m)
      SM.empty
      raw_ds
  in
  let preds_a =
    List.map
      (fun (e : P.event) ->
         e.issuer, if e.side = P.Up then P.Predict_up else P.Predict_down)
      built.events
  in
  let preds_b =
    List.map
      (fun (e : P.event) ->
         let raw = Option.value (SM.find_opt e.issuer raw_by_issuer) ~default:[] in
         e.issuer, raw_prediction c ~families raw e.decided_at)
      built.events
  in
  let report =
    match
      P.pair built.events ~a:("adjusted_breadth", preds_a) ~b:("raw_breadth", preds_b)
    with
    | Ok r -> r
    | Error _ -> failwith "Thirteenf_reconcile.run: one prediction per decision"
  in
  let screen =
    { managers = List.length input.managers
    ; excluded
    ; eligible = List.length screened
    ; continuing = List.fold_left (fun a s -> a + s.cont) 0 screened
    ; entries = List.fold_left (fun a s -> a + s.n_entries) 0 screened
    ; exits = List.fold_left (fun a s -> a + s.n_exits) 0 screened
    ; later_originals = List.fold_left (fun a s -> a + s.later) 0 screened
    ; adjusted = tri (List.map (fun (_, (_, a, _)) -> a) used)
    ; raw = tri (List.map (fun (_, (_, _, r)) -> r) used)
    ; disclosures = List.length adjusted_ds
    }
  in
  { convention = c
  ; screened = List.map (fun s -> s.cur.T.cik) screened
  ; issuer_mapping = (if dated_issuers = None then Undated_issuers else Dated_issuers)
  ; changed = None
  ; departs = departures c
  ; screen
  ; pairs_exclusions = List.length built.exclusions
  ; before_window = List.length built.before_window
  ; no_crossing = List.length built.no_crossing
  ; raw_unreadable_dates =
      List.length
        (List.filter
           (fun (d : P.disclosure) ->
              d.issuer <> None && filing_day_label d.sub.filing_date = None)
           raw_ds)
  ; report
  ; events = built.events
  ; arms = [ "adjusted_breadth", preds_a; "raw_breadth", preds_b ]
  ; scores =
      List.map
        (fun (s : P.stratum) ->
           { timing = s.s_timing
           ; adjusted = score_of_tally c.tie_credit s.a
           ; raw = score_of_tally c.tie_credit s.b
           })
        report.strata
  }
;;

(* --- Waterfall ----------------------------------------------------------------------------------------- *)

(* [target]'s value of one field placed into [c]. *)
let set key c target =
  match key with
  | "share_class" -> { c with share_class = target.share_class }
  | "row_filter" -> { c with row_filter = target.row_filter }
  | "row_count_basis" -> { c with row_count_basis = target.row_count_basis }
  | "duplicate_rows" -> { c with duplicate_rows = target.duplicate_rows }
  | "original_choice" -> { c with original_choice = target.original_choice }
  | "prior_baseline" -> { c with prior_baseline = target.prior_baseline }
  | "prior_rows" -> { c with prior_rows = target.prior_rows }
  | "outcome_window" -> { c with outcome_window = target.outcome_window }
  | "entries_exits" -> { c with entries_exits = target.entries_exits }
  | "even_median" -> { c with even_median = target.even_median }
  | "change_rule" -> { c with change_rule = target.change_rule }
  | "boundary" -> { c with boundary = target.boundary }
  | "below_threshold" -> { c with below_threshold = target.below_threshold }
  | "clock" -> { c with clock = target.clock }
  | "families" -> { c with families = target.families }
  | "tie_credit" -> { c with tie_credit = target.tie_credit }
  | k -> invalid_arg ("Thirteenf_reconcile: unknown dimension " ^ k)
;;

(* Keys on which two conventions differ, by their codes: a title list differs only as a normalized set. *)
let differing a b =
  List.filter_map
    (fun (key, _, _, _, _, _, f) -> if f a = f b then None else Some key)
    fields
;;

let convention_of_codes l =
  let ( let* ) = Result.bind in
  let keys = List.map (fun (k, _, _, _, _, _, _) -> k) fields in
  let get key =
    match List.filter (fun (k, _) -> k = key) l with
    | [ (_, v) ] -> Ok v
    | [] -> Error ("no value for " ^ key)
    | _ -> Error (key ^ " is given twice")
  in
  let* () =
    match List.find_opt (fun (k, _) -> not (List.mem k keys)) l with
    | Some (k, _) -> Error ("unknown dimension " ^ k)
    | None -> Ok ()
  in
  let pick key choices =
    let* v = get key in
    match List.assoc_opt v choices with
    | Some x -> Ok x
    | None -> Error (Printf.sprintf "%s: unknown variant %s" key v)
  in
  let bracketed v name =
    let p = name ^ "[" in
    if String.starts_with ~prefix:p v && String.ends_with ~suffix:"]" v
    then (
      let k = String.length p in
      Some (String.sub v k (String.length v - k - 1)))
    else None
  in
  let titles v name =
    Option.map
      (fun inner ->
         List.filter (( <> ) "") (norm_titles (String.split_on_char '|' inner)))
      (bracketed v name)
  in
  let* share_class =
    let* v = get "share_class" in
    match v, titles v "sh_no_option_titles", titles v "sh_no_option_title_contains" with
    | "sh_no_option", _, _ -> Ok Sh_no_option
    | _, Some (_ :: _ as l), _ -> Ok (Sh_no_option_titles l)
    | _, _, Some (_ :: _ as l) -> Ok (Sh_no_option_title_contains l)
    | _ -> Error ("share_class: unknown variant " ^ v)
  in
  let* prior_rows =
    let* v = get "prior_rows" in
    match v, Option.bind (bracketed v "at_most") int_of_string_opt with
    | "any", _ -> Ok Any_prior_rows
    | _, Some n when n >= 1 -> Ok (Prior_rows_at_most n)
    | _ -> Error ("prior_rows: unknown variant " ^ v)
  in
  let* row_filter =
    pick
      "row_filter"
      [ "sole_blank_other", Sole_blank_other
      ; "sole_any_other", Sole_any_other
      ; "any_discretion", Any_discretion
      ]
  in
  let* row_count_basis =
    pick
      "row_count_basis"
      [ "qualifying_cusips", Qualifying_cusips
      ; "qualifying_rows", Qualifying_rows
      ; "qualifying_positive_rows", Qualifying_positive_rows
      ; "all_filed_rows", All_filed_rows
      ]
  in
  let* duplicate_rows =
    pick "duplicate_rows" [ "sum_as_filed", Sum_as_filed; "count_once", Count_once ]
  in
  let* original_choice =
    pick
      "original_choice"
      [ "certain_order", Certain_order
      ; "filing_date_then_accession", Filing_date_then_accession
      ]
  in
  let* prior_baseline =
    pick
      "prior_baseline"
      [ "prior_original", Prior_original; "prior_as_known", Prior_as_known ]
  in
  let* entries_exits =
    pick
      "entries_exits"
      [ "continuing_only", Continuing_only
      ; "entries_only", Entries_only
      ; "exits_only", Exits_only
      ; "entries_exits", Entries_exits
      ]
  in
  let* even_median =
    pick
      "even_median"
      [ "mean_of_middle", Mean_of_middle
      ; "lower_middle", Lower_middle
      ; "upper_middle", Upper_middle
      ]
  in
  let* change_rule =
    pick
      "change_rule"
      [ "excess_over_median", Excess_over_median; "ratio_to_median", Ratio_to_median ]
  in
  let* boundary = pick "boundary" [ "strict", Strict; "inclusive", Inclusive ] in
  let* below_threshold =
    pick "below_threshold" [ "zero_vote", Zero_vote; "omitted", Omitted ]
  in
  let* clock = pick "clock" [ "known_at", P.Known_at; "filing_day", P.Filing_day ] in
  let* outcome_window =
    pick
      "outcome_window"
      [ "elapsed_seconds", Elapsed_seconds; "eastern_days", Eastern_days ]
  in
  let* families =
    pick
      "families"
      [ "cik_is_family", Cik_is_family; "supplied_families", Supplied_families ]
  in
  let* tie_credit =
    pick
      "tie_credit"
      [ "tie_wrong", Tie_wrong; "tie_half", Tie_half; "tie_dropped", Tie_dropped ]
  in
  Ok
    { share_class
    ; row_filter
    ; row_count_basis
    ; duplicate_rows
    ; original_choice
    ; prior_baseline
    ; prior_rows
    ; entries_exits
    ; even_median
    ; change_rule
    ; boundary
    ; below_threshold
    ; clock
    ; outcome_window
    ; families
    ; tie_credit
    }
;;

let path base target =
  let rec go c acc = function
    | [] -> List.rev acc
    | key :: rest ->
      let c' = set key c target in
      go c' (c' :: acc) rest
  in
  go base [ base ] (differing base target)
;;

let code_of key c = List.assoc key (codes c)

let waterfall ?dated_issuers input = function
  | [] -> invalid_arg "Thirteenf_reconcile.waterfall: no conventions"
  | first :: rest ->
    let s0 = run ?dated_issuers input first in
    let _, steps =
      List.fold_left
        (fun (prev, acc) c ->
           match differing prev c with
           | [ key ] ->
             let s = run ?dated_issuers input c in
             c, { s with changed = Some (key, code_of key prev, code_of key c) } :: acc
           | _ ->
             invalid_arg
               "Thirteenf_reconcile.waterfall: consecutive conventions must differ in \
                one dimension")
        (first, [ s0 ])
        rest
    in
    List.rev steps
;;

(* --- Published figures --------------------------------------------------------------------------------- *)

type published =
  { label : string
  ; events : int option
  ; decided : int option
  ; percents : (string * string) list
  }

type reproduction =
  { r_events : bool option
  ; r_decided : bool option
  ; r_percents : (string * bool option) list
  }

let reproduces (p : published) (s : step) =
  match s.report.strata, s.scores with
  | [ st ], [ sc ] ->
    let decided = st.positive + st.negative in
    { r_events = Option.map (( = ) st.events) p.events
    ; r_decided = Option.map (( = ) decided) p.decided
    ; r_percents =
        List.map
          (fun (arm, pct) ->
             let sc =
               match arm with
               | "adjusted_breadth" -> Some sc.adjusted
               | "raw_breadth" -> Some sc.raw
               | _ -> None
             in
             arm, Option.bind sc (fun sc -> Option.map (( = ) pct) sc.percent))
          p.percents
    }
  | _ ->
    { r_events = None
    ; r_decided = None
    ; r_percents = List.map (fun (arm, _) -> arm, None) p.percents
    }
;;

(* --- JSON ---------------------------------------------------------------------------------------------- *)

let timing_code = function
  | P.Received_known_at -> "received_known_at"
  | P.Acceptance_time -> "acceptance_time"
  | P.Interval_unresolved -> "interval_unresolved"
  | P.Filing_day_only -> "filing_day_only"
;;

let status_json = function
  | Fixed v -> `Assoc [ "status", `String "fixed"; "variant", `String v ]
  | Rules_out l ->
    `Assoc
      [ "status", `String "rules_out"
      ; "variants", `List (List.map (fun v -> `String v) l)
      ]
  | Step_required -> `Assoc [ "status", `String "step_required" ]
  | Open -> `Assoc [ "status", `String "open" ]
;;

let convention_json c =
  `Assoc
    (List.map (fun (k, v) -> k, `String v) (codes c)
     @
     match c.share_class with
     | Sh_no_option_titles l ->
       [ "share_class_titles", `List (List.map (fun t -> `String t) l) ]
     | Sh_no_option_title_contains l ->
       [ "share_class_title_contains", `List (List.map (fun t -> `String t) l) ]
     | Sh_no_option -> [])
;;

let tri_json (u, d, z) =
  `Assoc [ "increase", `Int u; "decrease", `Int d; "unchanged", `Int z ]
;;

let half n2 =
  if n2 mod 2 = 0 then string_of_int (n2 / 2) else Printf.sprintf "%d.5" (n2 / 2)
;;

let score_json s =
  `Assoc
    [ "numerator", `String (half s.num2)
    ; "denominator", `String (half s.den2)
    ; ( "percent"
      , match s.percent with
        | Some p -> `String p
        | None -> `Null )
    ]
;;

let opt_bool = function
  | Some b -> `Bool b
  | None -> `Null
;;

let reproduction_json r =
  `Assoc
    [ "events", opt_bool r.r_events
    ; "decided", opt_bool r.r_decided
    ; "percents", `Assoc (List.map (fun (a, b) -> a, opt_bool b) r.r_percents)
    ]
;;

let step_to_json ?published s =
  let sc = s.screen in
  `Assoc
    ([ "convention", convention_json s.convention
     ; "issuer_mapping", `String (issuer_mapping_code s.issuer_mapping)
     ; ( "changed"
       , match s.changed with
         | None -> `Null
         | Some (k, a, b) ->
           `Assoc [ "dimension", `String k; "from", `String a; "to", `String b ] )
     ; "departs_from_fixed", `List (List.map (fun k -> `String k) s.departs)
     ; ( "screen"
       , `Assoc
           [ "managers", `Int sc.managers
           ; ( "excluded"
             , `Assoc (List.map (fun (r, n) -> manager_reason_code r, `Int n) sc.excluded)
             )
           ; "eligible", `Int sc.eligible
           ; "continuing", `Int sc.continuing
           ; "entries", `Int sc.entries
           ; "exits", `Int sc.exits
           ; "later_originals", `Int sc.later_originals
           ; "adjusted", tri_json sc.adjusted
           ; "raw", tri_json sc.raw
           ; "disclosures", `Int sc.disclosures
           ] )
     ; "pairs_exclusions", `Int s.pairs_exclusions
     ; "before_window", `Int s.before_window
     ; "no_crossing", `Int s.no_crossing
     ; "raw_unreadable_dates", `Int s.raw_unreadable_dates
     ; "pairs", P.report_to_json s.report
     ; "events", `List (List.map P.event_to_json s.events)
     ; ( "scores"
       , `List
           (List.map
              (fun x ->
                 `Assoc
                   [ "timing", `String (timing_code x.timing)
                   ; "adjusted_breadth", score_json x.adjusted
                   ; "raw_breadth", score_json x.raw
                   ])
              s.scores) )
     ]
     @
     match published with
     | None -> []
     | Some p -> [ "reproduces", reproduction_json (reproduces p s) ])
;;

let waterfall_to_json ?published steps =
  `Assoc
    ([ "format", `String "thirteenf_reconcile/1"
     ; ( "dimensions"
       , `List
           (List.map
              (fun d ->
                 `Assoc
                   [ "key", `String d.key
                   ; "variants", `List (List.map (fun v -> `String v) d.variants)
                   ; "status", status_json d.status
                   ; "governs", `String d.governs
                   ; "source", `String d.source
                   ; "note", `String d.note
                   ])
              dimensions) )
     ; ( "fixed_settings"
       , `List
           (List.map
              (fun (k, v, s) ->
                 `Assoc [ "name", `String k; "value", `String v; "source", `String s ])
              fixed_settings) )
     ; ( "held_open"
       , `List
           (List.map
              (fun (k, v) -> `Assoc [ "name", `String k; "setting", `String v ])
              held_open) )
     ]
     @ (match published with
        | None -> []
        | Some p ->
          [ ( "published"
            , `Assoc
                [ "label", `String p.label
                ; ( "events"
                  , match p.events with
                    | Some n -> `Int n
                    | None -> `Null )
                ; ( "decided"
                  , match p.decided with
                    | Some n -> `Int n
                    | None -> `Null )
                ; "percents", `Assoc (List.map (fun (a, v) -> a, `String v) p.percents)
                ; ( "caution"
                  , `String
                      "A match is exact equality with this figure. It is no evidence \
                       that the convention is the one used or the right one; read \
                       departs_from_fixed first." )
                ] )
          ])
     @ [ "steps", `List (List.map (step_to_json ?published) steps) ])
;;

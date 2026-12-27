(* See thirteenf_develop.mli. *)

module T = Thirteenf
module D = Thirteenf_data
module P = Thirteenf_pairs
module R = Thirteenf_reconcile
module SM = Map.Make (String)
module SS = Set.Make (String)

(* --- Recorded figures ---------------------------------------------------------------------------------- *)

type window =
  | Spring_2025
  | Summer_2025

type recorded =
  { r_label : string
  ; r_window : window
  ; r_events : int
  ; r_decided : int
  ; r_adjusted_correct : int option
  ; r_raw_correct : int option
  ; r_raw_ties : int option
  ; r_percents : (string * string) list
  ; r_source : string
  }

let run3 = "audit/context/2026-12-15-astra-run3-nonkalshi.md:162"
let run3_label = "run3"

let recorded =
  let published w events decided adjusted raw =
    { r_label = run3_label
    ; r_window = w
    ; r_events = events
    ; r_decided = decided
    ; r_adjusted_correct = None
    ; r_raw_correct = None
    ; r_raw_ties = None
    ; r_percents = [ "adjusted_breadth", adjusted; "raw_breadth", raw ]
    ; r_source = run3
    }
  in
  let desktop label (e1, e2) (d1, d2) (a1, a2) (r1, r2) (t1, t2) =
    let one w e d a r t =
      { r_label = label
      ; r_window = w
      ; r_events = e
      ; r_decided = d
      ; r_adjusted_correct = Some a
      ; r_raw_correct = Some r
      ; r_raw_ties = Some t
      ; r_percents = []
      ; r_source =
          "audit/context/2026-12-15-wave18-local.md, 13F preliminary reproduction"
      }
    in
    [ one Spring_2025 e1 d1 a1 r1 t1; one Summer_2025 e2 d2 a2 r2 t2 ]
  in
  [ published Spring_2025 1787 1143 "58.18" "58.01"
  ; published Summer_2025 1781 1111 "54.46" "54.77"
  ]
  @ desktop "desktop_all" (4796, 4751) (3250, 3153) (1972, 1934) (1959, 1921) (40, 31)
  @ desktop "desktop_com" (3041, 3000) (2029, 1986) (1156, 1120) (1146, 1103) (34, 25)
  @ desktop
      "desktop_continuing"
      (3089, 3020)
      (2009, 1901)
      (1236, 1124)
      (1196, 1109)
      (68, 37)
  @ desktop "desktop_both" (1870, 1853) (1179, 1167) (671, 641) (644, 619) (49, 35)
;;

(* --- Profiles ------------------------------------------------------------------------------------------ *)

let desktop_all =
  { R.share_class = R.Sh_no_option
  ; row_filter = R.Sole_blank_other
  ; row_count_basis = R.Qualifying_rows
  ; duplicate_rows = R.Sum_as_filed
  ; original_choice = R.Filing_date_then_accession
  ; prior_baseline = R.Prior_original
  ; prior_rows = R.Prior_rows_at_most 1000
  ; entries_exits = R.Entries_exits
  ; even_median = R.Mean_of_middle
  ; change_rule = R.Ratio_to_median
  ; boundary = R.Strict
  ; below_threshold = R.Omitted
  ; clock = P.Filing_day
  ; outcome_window = R.Elapsed_seconds
  ; families = R.Cik_is_family
  ; tie_credit = R.Tie_wrong
  }
;;

let com = R.Sh_no_option_title_contains [ "COM" ]

let point_in_time =
  { desktop_all with
    row_count_basis = R.Qualifying_cusips
  ; original_choice = R.Certain_order
  ; prior_baseline = R.Prior_as_known
  ; prior_rows = R.Any_prior_rows
  ; below_threshold = R.Zero_vote
  ; clock = P.Known_at
  ; outcome_window = R.Eastern_days
  }
;;

let positive_suffix = "_positive_rows"

let profiles =
  let positive c = { c with R.row_count_basis = R.Qualifying_positive_rows } in
  let median =
    "the record does not say how an even number of positions was halved: mean of the \
     middle two assumed"
  in
  let desktop =
    [ "desktop_all", "all qualifying shares; " ^ median, desktop_all
    ; ( "desktop_com"
      , "class title contains COM; " ^ median
      , { desktop_all with share_class = com } )
    ; ( "desktop_continuing"
      , "no entries or exits; " ^ median
      , { desktop_all with entries_exits = R.Continuing_only } )
    ; ( "desktop_both"
      , "both restrictions; " ^ median
      , { desktop_all with share_class = com; entries_exits = R.Continuing_only } )
    ]
  in
  desktop
  @ List.map
      (fun (name, note, c) ->
         ( name ^ positive_suffix
         , note ^ "; rows of zero shares do not count toward the row limits"
         , positive c ))
      desktop
  @ [ ( "point_in_time"
      , "only certain knowledge: known-at clock, certain originals, the prior report as \
         amended by then"
      , point_in_time )
    ]
;;

let profile name =
  List.find_map (fun (n, _, c) -> if n = name then Some c else None) profiles
;;

(* --- Inputs -------------------------------------------------------------------------------------------- *)

type issuers =
  | Security
  | Cusip6
  | Dated of R.dated_issuer list

let issuers_code = function
  | Security -> "cusip"
  | Cusip6 -> "cusip6"
  | Dated _ -> "dated"
;;

let load_dated (next : T.source) =
  let bad line m = raise (D.Refused (Printf.sprintf "issuers line %d: %s" line m)) in
  (match next () with
   | Some "CUSIP\tISSUER\tKNOWN_AT" -> ()
   | _ -> bad 1 "header must be CUSIP, ISSUER, KNOWN_AT");
  let rec go line acc =
    match next () with
    | None -> List.rev acc
    | Some l ->
      (match String.split_on_char '\t' l with
       | [ c; i; k ] when c <> "" && i <> "" ->
         (match Thirteenf_family.parse_utc k with
          | Some t ->
            go
              (line + 1)
              ({ R.d_cusip = String.uppercase_ascii c; d_issuer = i; d_known_at = t }
               :: acc)
          | None -> bad line "KNOWN_AT is not YYYY-MM-DDTHH:MM:SSZ")
       | _ -> bad line "three nonblank fields expected")
  in
  go 2 []
;;

type prepared =
  { period : string
  ; prior : string
  ; input : R.input
  ; dated : R.dated_issuer list option
  ; mapping : issuers
  ; current_filings : (string * D.filing list) list
  ; prior_filings : (string * D.filing list) list
  }

let prepare data ~period ~prior ~issuers ~families =
  D.require_adjacent ~period ~prior;
  let current_filings = D.filings data period
  and prior_filings = D.filings data prior in
  let before = List.fold_left (fun m (cik, l) -> SM.add cik l m) SM.empty prior_filings in
  let managers =
    List.map
      (fun (cik, current) ->
         { R.cik; current; prior = Option.value (SM.find_opt cik before) ~default:[] })
      current_filings
  in
  let mapped f =
    let seen = Hashtbl.create 16384 in
    let note l =
      List.iter
        (fun (_, filings) ->
           List.iter
             (fun (_, rows) ->
                List.iter (fun (h : T.holding) -> Hashtbl.replace seen h.cusip ()) rows)
             filings)
        l
    in
    note current_filings;
    note prior_filings;
    Hashtbl.fold (fun c () l -> (c, f c) :: l) seen []
  in
  let list, dated =
    match issuers with
    | Security -> mapped Fun.id, None
    | Cusip6 -> mapped (fun c -> String.sub c 0 (min 6 (String.length c))), None
    | Dated l -> [], Some l
  in
  { period
  ; prior
  ; dated
  ; mapping = issuers
  ; current_filings
  ; prior_filings
  ; input =
      { R.period_end = period
      ; managers
      ; issuers = list
      ; family_at = Option.map Thirteenf_family_pairs.families families
      ; family_changes = Option.map Thirteenf_family_pairs.change_instants families
      }
  }
;;

(* --- Accounting ---------------------------------------------------------------------------------------- *)

type accessions =
  { a_period : string
  ; filed : int
  ; first_originals : int
  ; further_originals : int
  ; notices : int
  ; restatements : int
  ; new_holdings : int
  ; other_amendments : int
  ; filers : int
  ; empty_originals : int
  }

let is_original (s : T.submission) = s.amendment = T.Original && s.report_type <> T.Notice

let first_original (filings : D.filing list) =
  List.filter (fun (s, _) -> is_original s) filings
  |> List.sort (fun ((a : T.submission), _) ((b : T.submission), _) ->
    compare (a.filing_date, a.accession) (b.filing_date, b.accession))
  |> function
  | [] -> None
  | f :: _ -> Some f
;;

let accessions period (l : (string * D.filing list) list) =
  let zero =
    { a_period = period
    ; filed = 0
    ; first_originals = 0
    ; further_originals = 0
    ; notices = 0
    ; restatements = 0
    ; new_holdings = 0
    ; other_amendments = 0
    ; filers = List.length l
    ; empty_originals = 0
    }
  in
  List.fold_left
    (fun a (_, filings) ->
       let a =
         match first_original filings with
         | Some (_, []) -> { a with empty_originals = a.empty_originals + 1 }
         | _ -> a
       in
       let first =
         Option.map (fun ((s : T.submission), _) -> s.accession) (first_original filings)
       in
       List.fold_left
         (fun a ((s : T.submission), _) ->
            let a = { a with filed = a.filed + 1 } in
            match s.amendment, s.report_type with
            | T.Original, T.Notice -> { a with notices = a.notices + 1 }
            | T.Original, _ ->
              if first = Some s.accession
              then { a with first_originals = a.first_originals + 1 }
              else { a with further_originals = a.further_originals + 1 }
            | ( T.Amendment { kind = T.Restatement; _ }
              , (T.Holdings_report | T.Combination_report) ) ->
              { a with restatements = a.restatements + 1 }
            | ( T.Amendment { kind = T.New_holdings; _ }
              , (T.Holdings_report | T.Combination_report) ) ->
              { a with new_holdings = a.new_holdings + 1 }
            | T.Amendment _, _ -> { a with other_amendments = a.other_amendments + 1 })
         a
         filings)
    zero
    l
;;

type rows =
  { r_rows : int
  ; r_principal : int
  ; r_option : int
  ; r_not_sole : int
  ; r_other_manager : int
  ; r_zero : int
  ; r_kept : int
  ; r_titles : (string * int * int) list
  }

let is_zero s = String.for_all (fun c -> c = '0' || c = '.') s

let row_census l =
  let titles = Hashtbl.create 256 in
  let r =
    ref
      { r_rows = 0
      ; r_principal = 0
      ; r_option = 0
      ; r_not_sole = 0
      ; r_other_manager = 0
      ; r_zero = 0
      ; r_kept = 0
      ; r_titles = []
      }
  in
  List.iter
    (fun (_, filings) ->
       match first_original filings with
       | None -> ()
       | Some (_, rows) ->
         List.iter
           (fun (h : T.holding) ->
              let a = { !r with r_rows = !r.r_rows + 1 } in
              r
              := if h.principal
                 then { a with r_principal = a.r_principal + 1 }
                 else if h.put_call <> T.No_option
                 then { a with r_option = a.r_option + 1 }
                 else if h.discretion <> T.Sole
                 then { a with r_not_sole = a.r_not_sole + 1 }
                 else if String.trim h.other_managers_raw <> ""
                 then { a with r_other_manager = a.r_other_manager + 1 }
                 else if is_zero h.shares
                 then { a with r_zero = a.r_zero + 1 }
                 else (
                   let t = String.uppercase_ascii (String.trim h.class_title) in
                   let n, cusips =
                     match Hashtbl.find_opt titles t with
                     | Some x -> x
                     | None ->
                       let x = ref 0, Hashtbl.create 16 in
                       Hashtbl.replace titles t x;
                       x
                   in
                   incr n;
                   Hashtbl.replace cusips h.cusip ();
                   { a with r_kept = a.r_kept + 1 }))
           rows)
    l;
  let ranked =
    Hashtbl.fold (fun t (n, c) acc -> (t, !n, Hashtbl.length c) :: acc) titles []
    |> List.sort (fun (a, x, _) (b, y, _) -> compare (y, a) (x, b))
  in
  { !r with r_titles = List.filteri (fun i _ -> i < 40) ranked }
;;

type change =
  { gained : string list
  ; lost : string list
  ; moved : string list
  ; flipped : string list
  ; relabelled : string list
  ; same : int
  }

let by_issuer (events : P.event list) =
  List.fold_left (fun m (e : P.event) -> SM.add e.issuer e m) SM.empty events
;;

let change (a : R.step) (b : R.step) =
  let ma = by_issuer a.events
  and mb = by_issuer b.events in
  let only x y = List.map fst (SM.bindings (SM.filter (fun k _ -> not (SM.mem k y)) x)) in
  let both = SM.filter (fun k _ -> SM.mem k mb) ma in
  let pick f =
    List.filter_map
      (fun (k, x) -> if f x (SM.find k mb) then Some k else None)
      (SM.bindings both)
  in
  let flipped = pick (fun (x : P.event) (y : P.event) -> x.side <> y.side) in
  let moved =
    pick (fun (x : P.event) (y : P.event) ->
      x.side = y.side && x.decided_at <> y.decided_at)
  in
  let relabelled =
    pick (fun (x : P.event) (y : P.event) ->
      x.side = y.side && x.decided_at = y.decided_at && x.outcome <> y.outcome)
  in
  { gained = only mb ma
  ; lost = only ma mb
  ; moved
  ; flipped
  ; relabelled
  ; same =
      SM.cardinal both - List.length flipped - List.length moved - List.length relabelled
  }
;;

type step =
  { result : R.step
  ; names : string list
  ; change : change option
  ; managers_in : int
  ; managers_out : int
  ; ties : int
  }

type isolated =
  { dimension : string
  ; from_ : string
  ; to_ : string
  ; at_start : int * int
  ; at_end : int * int
  }

type split_suspect =
  { x_cusip : string
  ; x_ratio : string
  ; x_holders : int
  ; x_of : int
  ; x_decided : bool
  }

type comparison =
  { at_step : int
  ; figure : recorded
  ; counts : (string * string * string) list
  }

let equal c = List.for_all (fun (_, a, b) -> a = b) c.counts

type t =
  { window : string * string
  ; mapping : string
  ; accessions : accessions * accessions
  ; rows : rows
  ; steps : step list
  ; isolated : isolated list
  ; suspects : split_suspect list
  ; comparisons : comparison list
  }

(* --- Split suspects ------------------------------------------------------------------------------------ *)

let split_ratios =
  List.concat_map
    (fun (n, d) -> [ n, d; d, n ])
    [ 2, 1; 3, 1; 4, 1; 5, 1; 6, 1; 8, 1; 10, 1; 15, 1; 20, 1; 25, 1; 30, 1; 50, 1; 3, 2 ]
;;

let min_split_holders = 5

let suspects (p : prepared) decided =
  let shares filings =
    match first_original filings with
    | None -> SM.empty
    | Some (_, rows) ->
      List.fold_left
        (fun m (h : T.holding) ->
           if h.principal || h.put_call <> T.No_option
           then m
           else (
             match int_of_string_opt h.shares with
             | Some n when n > 0 && n < 1 lsl 40 ->
               SM.update h.cusip (fun o -> Some (n + Option.value o ~default:0)) m
             | _ -> m))
        SM.empty
        rows
  in
  let before =
    List.fold_left (fun m (cik, l) -> SM.add cik l m) SM.empty p.prior_filings
  in
  let tally = Hashtbl.create 4096 in
  List.iter
    (fun (cik, filings) ->
       match SM.find_opt cik before with
       | None -> ()
       | Some prior ->
         let was = shares prior in
         SM.iter
           (fun cusip n ->
              match SM.find_opt cusip was with
              | None -> ()
              | Some w ->
                let total, at =
                  match Hashtbl.find_opt tally cusip with
                  | Some x -> x
                  | None ->
                    let x = ref 0, Hashtbl.create 2 in
                    Hashtbl.replace tally cusip x;
                    x
                in
                incr total;
                List.iter
                  (fun (a, b) ->
                     if abs ((n * b) - (w * a)) * 100 <= w * a
                     then
                       Hashtbl.replace
                         at
                         (a, b)
                         (1 + Option.value (Hashtbl.find_opt at (a, b)) ~default:0))
                  split_ratios)
           (shares filings))
    p.current_filings;
  let decided = SS.of_list decided in
  let undated = Hashtbl.create 1024 in
  List.iter (fun (c, i) -> Hashtbl.replace undated c i) p.input.issuers;
  let issuer cusip =
    match p.dated with
    | None -> Hashtbl.find_opt undated cusip
    | Some l ->
      List.filter (fun (d : R.dated_issuer) -> d.d_cusip = cusip) l
      |> List.sort (fun (a : R.dated_issuer) b -> compare b.d_known_at a.R.d_known_at)
      |> (function
       | [] -> None
       | d :: _ -> Some d.d_issuer)
  in
  Hashtbl.fold
    (fun cusip (total, at) acc ->
       Hashtbl.fold
         (fun (a, b) n acc ->
            if n >= min_split_holders && 2 * n >= !total
            then
              { x_cusip = cusip
              ; x_ratio = Printf.sprintf "%d/%d" a b
              ; x_holders = n
              ; x_of = !total
              ; x_decided =
                  (match issuer cusip with
                   | Some i -> SS.mem i decided
                   | None -> false)
              }
              :: acc
            else acc)
         at
         acc)
    tally
    []
  |> List.sort compare
;;

(* --- Reconcile ----------------------------------------------------------------------------------------- *)

let decided_of (s : R.step) =
  List.fold_left (fun a (x : P.stratum) -> a + x.positive + x.negative) 0 s.report.strata
;;

let raw_ties (s : R.step) =
  List.fold_left (fun a (x : P.stratum) -> a + x.b.abstain) 0 s.report.strata
;;

let compare_with at_step (figure : recorded) (s : R.step) =
  let found =
    match s.report.strata with
    | [] -> Some (0, 0, 0, 0, 0)
    | [ x ] ->
      Some (x.events, x.positive + x.negative, x.a.correct, x.b.correct, x.b.abstain)
    | _ -> None
  in
  let count name recorded pick =
    ( name
    , string_of_int recorded
    , match found with
      | Some f -> string_of_int (pick f)
      | None -> "" )
  in
  let opt name recorded pick =
    Option.to_list (Option.map (fun r -> count name r pick) recorded)
  in
  { at_step
  ; figure
  ; counts =
      [ count "events" figure.r_events (fun (e, _, _, _, _) -> e)
      ; count "decided" figure.r_decided (fun (_, d, _, _, _) -> d)
      ]
      @ opt "adjusted_correct" figure.r_adjusted_correct (fun (_, _, a, _, _) -> a)
      @ opt "raw_correct" figure.r_raw_correct (fun (_, _, _, r, _) -> r)
      @ opt "raw_ties" figure.r_raw_ties (fun (_, _, _, _, t) -> t)
      @ List.map
          (fun (arm, percent) ->
             ( arm ^ "_percent"
             , percent
             , match s.scores with
               | [ x ] ->
                 Option.value
                   (if arm = "raw_breadth" then x.raw else x.adjusted).percent
                   ~default:""
               | _ -> "" ))
          figure.r_percents
  }
;;

let reconcile ?(isolate = true) ?(progress = ignore) (p : prepared) walk =
  let memo = Hashtbl.create 32 in
  let run c =
    let k = R.codes c in
    match Hashtbl.find_opt memo k with
    | Some s -> s
    | None ->
      let s = R.run ?dated_issuers:p.dated p.input c in
      Hashtbl.replace memo k s;
      progress
        (Printf.sprintf
           "ran convention %d: %d decisions"
           (Hashtbl.length memo)
           (List.length s.events));
      s
  in
  let conventions =
    match walk with
    | [] -> invalid_arg "Thirteenf_develop.reconcile: empty walk"
    | (name, first) :: rest ->
      (* Reversed: a convention and the names it completes. One equal to the last adds a name, not a step. *)
      let _, l =
        List.fold_left
          (fun (at, acc) (name, next) ->
             let on_the_way = List.map (fun c -> c, []) (List.tl (R.path at next)) in
             match List.rev_append on_the_way acc with
             | (c, names) :: l -> next, (c, names @ [ name ]) :: l
             | [] -> assert false)
          (first, [ first, [ name ] ])
          rest
      in
      List.rev l
  in
  let changed a b =
    List.find_map
      (fun ((k, x), (_, y)) -> if x = y then None else Some (k, x, y))
      (List.combine (R.codes a) (R.codes b))
  in
  let _, steps =
    List.fold_left
      (fun (prev, acc) (c, names) ->
         let result = run c in
         let who = SS.of_list result.R.screened in
         let step =
           match prev with
           | None ->
             { result
             ; names
             ; change = None
             ; managers_in = 0
             ; managers_out = 0
             ; ties = raw_ties result
             }
           | Some (c0, (s0 : R.step), who0) ->
             { result = { result with changed = changed c0 c }
             ; names
             ; change = Some (change s0 result)
             ; managers_in = SS.cardinal (SS.diff who who0)
             ; managers_out = SS.cardinal (SS.diff who0 who)
             ; ties = raw_ties result
             }
         in
         Some (c, result, who), step :: acc)
      (None, [])
      conventions
  in
  let steps = List.rev steps in
  let first = fst (List.hd conventions)
  and last = fst (List.nth conventions (List.length conventions - 1)) in
  let isolated =
    if not isolate
    then []
    else (
      let with_one base key v =
        match
          R.convention_of_codes
            (List.map (fun (k, x) -> k, if k = key then v else x) (R.codes base))
        with
        | Ok c -> c
        | Error m -> invalid_arg ("Thirteenf_develop.reconcile: " ^ m)
      in
      let counts c =
        let s = run c in
        List.length s.R.events, decided_of s
      in
      List.filter_map
        (fun ((k, x), (_, y)) ->
           if x = y
           then None
           else
             Some
               { dimension = k
               ; from_ = x
               ; to_ = y
               ; at_start = counts (with_one first k y)
               ; at_end = counts (with_one last k x)
               })
        (List.combine (R.codes first) (R.codes last)))
  in
  let window =
    match p.period, p.prior with
    | "2025-03-31", "2024-12-31" -> Some Spring_2025
    | "2025-06-30", "2025-03-31" -> Some Summer_2025
    | _ -> None
  in
  let comparisons =
    List.concat
      (List.mapi
         (fun i s ->
            let c = s.result.R.convention in
            List.filter_map
              (fun (f : recorded) ->
                 if
                   Some f.r_window = window
                   && (f.r_label = run3_label
                       || (s.names <> []
                           && List.exists
                                (fun name ->
                                   Option.map R.codes (profile name) = Some (R.codes c))
                                [ f.r_label; f.r_label ^ positive_suffix ]))
                 then Some (compare_with i f s.result)
                 else None)
              recorded)
         steps)
  in
  let final = List.nth steps (List.length steps - 1) in
  { window = p.period, p.prior
  ; mapping = issuers_code p.mapping
  ; accessions = accessions p.period p.current_filings, accessions p.prior p.prior_filings
  ; rows = row_census p.current_filings
  ; steps
  ; isolated
  ; suspects = suspects p (List.map (fun (e : P.event) -> e.issuer) final.result.R.events)
  ; comparisons
  }
;;

(* --- Output -------------------------------------------------------------------------------------------- *)

let strings l = `List (List.map (fun s -> `String s) l)

let accessions_json a =
  `Assoc
    [ "period", `String a.a_period
    ; "filed", `Int a.filed
    ; "first_originals", `Int a.first_originals
    ; "further_originals", `Int a.further_originals
    ; "notices", `Int a.notices
    ; "restatements", `Int a.restatements
    ; "new_holdings", `Int a.new_holdings
    ; "other_amendments", `Int a.other_amendments
    ; "filers", `Int a.filers
    ; "empty_originals", `Int a.empty_originals
    ]
;;

let to_json t =
  let period, prior = t.window in
  `Assoc
    [ "schema", `String "thirteenf_develop/2"
    ; "period", `String period
    ; "prior", `String prior
    ; "issuer_mapping", `String t.mapping
    ; ( "statement"
      , `String
          "Development reconciliation of disclosure directions. No step is recommended, \
           and equality with a recorded figure is not evidence for a convention." )
    ; ( "accessions"
      , `List [ accessions_json (fst t.accessions); accessions_json (snd t.accessions) ] )
    ; ( "rows"
      , `Assoc
          [ "rows", `Int t.rows.r_rows
          ; "principal", `Int t.rows.r_principal
          ; "options", `Int t.rows.r_option
          ; "not_sole", `Int t.rows.r_not_sole
          ; "other_manager", `Int t.rows.r_other_manager
          ; "zero_shares", `Int t.rows.r_zero
          ; "kept", `Int t.rows.r_kept
          ; ( "class_titles"
            , `List
                (List.map
                   (fun (title, rows, cusips) ->
                      `Assoc
                        [ "title", `String title
                        ; "rows", `Int rows
                        ; "cusips", `Int cusips
                        ])
                   t.rows.r_titles) )
          ] )
    ; ( "steps"
      , `List
          (List.map
             (fun s ->
                `Assoc
                  [ "conventions", strings s.names
                  ; "step", R.step_to_json s.result
                  ; "managers_in", `Int s.managers_in
                  ; "managers_out", `Int s.managers_out
                  ; "raw_ties_on_decided", `Int s.ties
                  ; ( "change"
                    , match s.change with
                      | None -> `Null
                      | Some c ->
                        `Assoc
                          [ "gained", strings c.gained
                          ; "lost", strings c.lost
                          ; "moved", strings c.moved
                          ; "flipped", strings c.flipped
                          ; "relabelled", strings c.relabelled
                          ; "same", `Int c.same
                          ] )
                  ])
             t.steps) )
    ; ( "isolated"
      , `List
          (List.map
             (fun i ->
                let pair (e, d) = `Assoc [ "events", `Int e; "decided", `Int d ] in
                `Assoc
                  [ "dimension", `String i.dimension
                  ; "from", `String i.from_
                  ; "to", `String i.to_
                  ; "changed_alone_at_start", pair i.at_start
                  ; "put_back_alone_at_end", pair i.at_end
                  ])
             t.isolated) )
    ; ( "split_suspects"
      , `List
          (List.map
             (fun x ->
                `Assoc
                  [ "cusip", `String x.x_cusip
                  ; "ratio", `String x.x_ratio
                  ; "holders", `Int x.x_holders
                  ; "of", `Int x.x_of
                  ; "decided", `Bool x.x_decided
                  ])
             t.suspects) )
    ; ( "comparisons"
      , `List
          (List.map
             (fun c ->
                `Assoc
                  [ "step", `Int c.at_step
                  ; "figure", `String c.figure.r_label
                  ; "source", `String c.figure.r_source
                  ; "equal", `Bool (equal c)
                  ; ( "counts"
                    , `List
                        (List.map
                           (fun (n, a, b) ->
                              `Assoc
                                [ "name", `String n
                                ; "recorded", `String a
                                ; "found", `String b
                                ])
                           c.counts) )
                  ])
             t.comparisons) )
    ]
;;

let to_markdown t =
  let b = Buffer.create 4096 in
  let pr fmt = Printf.bprintf b fmt in
  let period, prior = t.window in
  let a, a0 = t.accessions in
  pr "# 13F development reconciliation, %s against %s\n\n" period prior;
  pr
    "Issuers: %s. Disclosure directions only: no returns, no recommended convention.\n\n"
    t.mapping;
  pr "| Filings | %s | %s |\n|---|---:|---:|\n" a.a_period a0.a_period;
  List.iter
    (fun (name, f) -> pr "| %s | %d | %d |\n" name (f a) (f a0))
    [ ("accepted", fun x -> x.filed)
    ; ("first original per filer", fun x -> x.first_originals)
    ; ("further originals", fun x -> x.further_originals)
    ; ("notices", fun x -> x.notices)
    ; ("restatements", fun x -> x.restatements)
    ; ("new holdings", fun x -> x.new_holdings)
    ; ("other amendments", fun x -> x.other_amendments)
    ];
  pr
    "\n\
     Rows of first originals: %d = %d principal + %d options + %d not sole + %d with \
     another manager + %d zero + %d kept.\n\n"
    t.rows.r_rows
    t.rows.r_principal
    t.rows.r_option
    t.rows.r_not_sole
    t.rows.r_other_manager
    t.rows.r_zero
    t.rows.r_kept;
  pr
    "| Step | Convention | Changed | Managers | In | Out | Events | Gained | Lost | \
     Moved | Flipped | Decided | Adjusted correct | Raw correct | Raw ties |\n";
  pr "|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|\n";
  List.iteri
    (fun i s ->
       let r = s.result in
       let sum f =
         List.fold_left (fun n (x : P.stratum) -> n + f x) 0 r.R.report.strata
       in
       let n f =
         match s.change with
         | None -> "-"
         | Some c -> string_of_int (List.length (f c))
       in
       pr
         "| %d | %s | %s | %d | %d | %d | %d | %s | %s | %s | %s | %d | %d | %d | %d |\n"
         i
         (match s.names with
          | [] -> "-"
          | l -> String.concat ", " l)
         (match r.changed with
          | None -> "start"
          | Some (k, _, v) ->
            k ^ " = " ^ String.map (fun c -> if c = '|' then '/' else c) v)
         r.screen.eligible
         s.managers_in
         s.managers_out
         (List.length r.events)
         (n (fun c -> c.gained))
         (n (fun c -> c.lost))
         (n (fun c -> c.moved))
         (n (fun c -> c.flipped))
         (decided_of r)
         (sum (fun x -> x.a.correct))
         (sum (fun x -> x.b.correct))
         s.ties)
    t.steps;
  pr
    "\n\
     A row without a convention is a step on the way to the next one and is no \
     convention of its own.\n";
  if t.isolated <> []
  then (
    pr "\nEach change alone (events / decided):\n\n";
    pr "| Dimension | Changed at the start | Put back at the end |\n|---|---:|---:|\n";
    List.iter
      (fun i ->
         pr
           "| %s | %d / %d | %d / %d |\n"
           i.dimension
           (fst i.at_start)
           (snd i.at_start)
           (fst i.at_end)
           (snd i.at_end))
      t.isolated);
  if t.comparisons <> []
  then (
    pr "\nRecorded figures, by exact equality:\n\n";
    pr "| Step | Figure | Equal | Differences (recorded, found) |\n|---:|---|---|---|\n";
    List.iter
      (fun c ->
         pr
           "| %d | %s | %s | %s |\n"
           c.at_step
           c.figure.r_label
           (if equal c then "yes" else "no")
           (String.concat
              "; "
              (List.filter_map
                 (fun (n, x, y) ->
                    if x = y
                    then None
                    else
                      Some
                        (Printf.sprintf
                           "%s %s, %s"
                           n
                           x
                           (if y = "" then "several strata" else y)))
                 c.counts)))
      t.comparisons);
  pr
    "\n\
     Split suspects: %d CUSIPs, %d of them on a decided issuer. No split calendar is \
     applied.\n"
    (List.length t.suspects)
    (List.length (List.filter (fun x -> x.x_decided) t.suspects));
  Buffer.contents b
;;

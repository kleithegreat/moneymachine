(* Checked decision boundary for F3; see f3_input.mli for the contract. The
   invariant this file keeps: a [checked] value exists only when every frozen
   roster fund and every roster underlying's ADV appeared exactly once, with
   issuer-consistent signed exposure, prior-close dating and a receipt at or
   before the decision. *)

type issuer = F3_reset.issuer =
  | Graniteshares
  | Direxion

type roster_entry =
  { ticker : string
  ; issuer : issuer
  ; underlying : string
  ; lev : float
  }

let gs ticker underlying = { ticker; issuer = Graniteshares; underlying; lev = 2. }
let bull ticker underlying = { ticker; issuer = Direxion; underlying; lev = 2. }
let bear ticker underlying = { ticker; issuer = Direxion; underlying; lev = -1. }

(* Reconciliation row 1: +2 x9, -1 x6, no -2 fund. *)
let frozen_roster =
  [ gs "NVDL" "NVDA"
  ; gs "TSLR" "TSLA"
  ; gs "CONL" "COIN"
  ; bull "NVDU" "NVDA"
  ; bear "NVDD" "NVDA"
  ; bull "TSLL" "TSLA"
  ; bear "TSLS" "TSLA"
  ; bull "AAPU" "AAPL"
  ; bear "AAPD" "AAPL"
  ; bull "MSFU" "MSFT"
  ; bear "MSFD" "MSFT"
  ; bull "AMZU" "AMZN"
  ; bear "AMZD" "AMZN"
  ; bull "GGLL" "GOOGL"
  ; bear "GGLS" "GOOGL"
  ]
;;

let roster_underlyings =
  List.fold_left
    (fun acc e -> if List.mem e.underlying acc then acc else acc @ [ e.underlying ])
    []
    frozen_roster
;;

let header_underlying_count = 6

type date =
  { year : int
  ; month : int
  ; day : int
  }

type instant = int

type swap_field =
  | Nport_val_usd
  | Nport_notional_amt
  | Gs_daily_market_notional
  | Dx_daily_market_value

type swap_amount =
  { field : swap_field
  ; amount : float
  }

type dating =
  | Dated of
      { as_of : date
      ; effective : date
      }
  | Unverified_dating of string

type fund_input =
  { f_ticker : string
  ; f_issuer : issuer
  ; f_underlying : string
  ; f_lev : float
  ; net_assets : float
  ; direct_equity : float
  ; swaps : swap_amount list
  ; dating : dating
  ; received : instant option
  }

type adv_input =
  { adv_underlying : string
  ; adv : float
  ; adv_window_end : date
  ; adv_received : instant option
  }

type decision =
  { session : date
  ; prior_close : date
  ; at : instant
  }

type field_problem =
  | Fair_value
  | Inception_notional
  | Unresolved_semantics
  | Other_issuer_field

type issue =
  | Invalid_decision of string
  | Unknown_ticker of string
  | Duplicate_ticker of string
  | Missing_fund of string
  | Wrong_issuer of
      { ticker : string
      ; expected : issuer
      ; got : issuer
      }
  | Wrong_underlying of
      { ticker : string
      ; expected : string
      ; got : string
      }
  | Wrong_leverage of
      { ticker : string
      ; expected : float
      ; got : float
      }
  | Invalid_net_assets of
      { ticker : string
      ; value : float
      }
  | Invalid_amount of
      { ticker : string
      ; value : float
      }
  | Rejected_exposure_field of
      { ticker : string
      ; field : swap_field
      ; problem : field_problem
      }
  | Mixed_exposure_fields of
      { ticker : string
      ; fields : swap_field list
      }
  | Exposure_sign_mismatch of
      { ticker : string
      ; lev : float
      ; exposure : float
      }
  | Unverified_dates of
      { ticker : string
      ; note : string
      }
  | Invalid_date of
      { ticker : string
      ; date : date
      }
  | As_of_mismatch of
      { ticker : string
      ; as_of : date
      ; expected : date
      }
  | Effective_mismatch of
      { ticker : string
      ; effective : date
      ; expected : date
      }
  | Unknown_receipt of string
  | Received_after_decision of
      { subject : string
      ; received : instant
      ; decision : instant
      }
  | Unknown_adv_underlying of string
  | Duplicate_adv of string
  | Missing_adv of string
  | Invalid_adv of
      { underlying : string
      ; value : float
      }
  | Adv_window_mismatch of
      { underlying : string
      ; window_end : date
      ; expected : date
      }
  | Invalid_adv_error of
      { underlying : string
      ; value : float
      }
  | Unknown_adv_error of string
  | Duplicate_adv_error of string

type note =
  | Header_underlying_count_mismatch of
      { header : int
      ; rows : int
      ; underlyings : string list
      }
  | Adv_window_length_unspecified

(* Read-only records of a checked roster. Built only by [check], after every
   identity, exposure-field, dating and receipt check has passed. *)
type checked_fund =
  { cf_ticker : string
  ; cf_issuer : issuer
  ; cf_underlying : string
  ; cf_lev : float
  ; cf_net_assets : F3_guard.t
  ; cf_exposure : F3_guard.t
  ; cf_exposure_field : swap_field option
  ; cf_as_of : date
  ; cf_effective : date
  ; cf_received : instant
  }

type checked_adv =
  { ca_underlying : string
  ; ca_dollar_adv : F3_guard.t
  ; ca_window_end : date
  ; ca_received : instant
  }

type checked =
  { decision : decision
  ; funds : checked_fund list (* roster order, so sums do not depend on input order *)
  ; advs : checked_adv list (* roster_underlyings order *)
  ; notes : note list
  }

(* ---- Rendering ---- *)

let issuer_name = function
  | Graniteshares -> "graniteshares"
  | Direxion -> "direxion"
;;

let field_name = function
  | Nport_val_usd -> "nport_val_usd"
  | Nport_notional_amt -> "nport_notional_amt"
  | Gs_daily_market_notional -> "gs_daily_market_notional"
  | Dx_daily_market_value -> "dx_daily_market_value"
;;

let problem_name = function
  | Fair_value -> "fair_value"
  | Inception_notional -> "inception_notional"
  | Unresolved_semantics -> "unresolved_semantics"
  | Other_issuer_field -> "other_issuer_field"
;;

let date_string d = Printf.sprintf "%04d-%02d-%02d" d.year d.month d.day
let g = Printf.sprintf "%.17g"

let issue_code = function
  | Invalid_decision _ -> "invalid_decision"
  | Unknown_ticker _ -> "unknown_ticker"
  | Duplicate_ticker _ -> "duplicate_ticker"
  | Missing_fund _ -> "missing_fund"
  | Wrong_issuer _ -> "wrong_issuer"
  | Wrong_underlying _ -> "wrong_underlying"
  | Wrong_leverage _ -> "wrong_leverage"
  | Invalid_net_assets _ -> "invalid_net_assets"
  | Invalid_amount _ -> "invalid_amount"
  | Rejected_exposure_field _ -> "rejected_exposure_field"
  | Mixed_exposure_fields _ -> "mixed_exposure_fields"
  | Exposure_sign_mismatch _ -> "exposure_sign_mismatch"
  | Unverified_dates _ -> "unverified_dates"
  | Invalid_date _ -> "invalid_date"
  | As_of_mismatch _ -> "as_of_mismatch"
  | Effective_mismatch _ -> "effective_mismatch"
  | Unknown_receipt _ -> "unknown_receipt"
  | Received_after_decision _ -> "received_after_decision"
  | Unknown_adv_underlying _ -> "unknown_adv_underlying"
  | Duplicate_adv _ -> "duplicate_adv"
  | Missing_adv _ -> "missing_adv"
  | Invalid_adv _ -> "invalid_adv"
  | Adv_window_mismatch _ -> "adv_window_mismatch"
  | Invalid_adv_error _ -> "invalid_adv_error"
  | Unknown_adv_error _ -> "unknown_adv_error"
  | Duplicate_adv_error _ -> "duplicate_adv_error"
;;

let subject_detail = function
  | Invalid_decision s -> "decision", s
  | Unknown_ticker t | Duplicate_ticker t | Missing_fund t -> t, ""
  | Wrong_issuer { ticker; expected; got } ->
    ticker, Printf.sprintf "expected=%s got=%s" (issuer_name expected) (issuer_name got)
  | Wrong_underlying { ticker; expected; got } ->
    ticker, Printf.sprintf "expected=%s got=%s" expected got
  | Wrong_leverage { ticker; expected; got } ->
    ticker, Printf.sprintf "expected=%s got=%s" (g expected) (g got)
  | Invalid_net_assets { ticker; value } | Invalid_amount { ticker; value } ->
    ticker, "value=" ^ g value
  | Rejected_exposure_field { ticker; field; problem } ->
    ticker, Printf.sprintf "field=%s problem=%s" (field_name field) (problem_name problem)
  | Mixed_exposure_fields { ticker; fields } ->
    ticker, "fields=" ^ String.concat "," (List.map field_name fields)
  | Exposure_sign_mismatch { ticker; lev; exposure } ->
    ticker, Printf.sprintf "lev=%s exposure=%s" (g lev) (g exposure)
  | Unverified_dates { ticker; note } -> ticker, note
  | Invalid_date { ticker; date } ->
    ticker, Printf.sprintf "date=%d-%d-%d" date.year date.month date.day
  | As_of_mismatch { ticker; as_of; expected } ->
    ( ticker
    , Printf.sprintf "as_of=%s expected=%s" (date_string as_of) (date_string expected) )
  | Effective_mismatch { ticker; effective; expected } ->
    ( ticker
    , Printf.sprintf
        "effective=%s expected=%s"
        (date_string effective)
        (date_string expected) )
  | Unknown_receipt s -> s, ""
  | Received_after_decision { subject; received; decision } ->
    subject, Printf.sprintf "received=%d decision=%d" received decision
  | Unknown_adv_underlying u | Duplicate_adv u | Missing_adv u -> u, ""
  | Invalid_adv { underlying; value } -> underlying, "value=" ^ g value
  | Invalid_adv_error { underlying; value } -> underlying, "err=" ^ g value
  | Unknown_adv_error u | Duplicate_adv_error u -> u, ""
  | Adv_window_mismatch { underlying; window_end; expected } ->
    ( underlying
    , Printf.sprintf
        "window_end=%s expected=%s"
        (date_string window_end)
        (date_string expected) )
;;

(* Tabs and newlines inside caller-supplied strings would break the TSV. *)
let clean s = String.map (fun c -> if c = '\t' || c = '\n' || c = '\r' then ' ' else c) s

let issue_to_tsv i =
  let subject, detail = subject_detail i in
  String.concat "\t" [ issue_code i; clean subject; clean detail ]
;;

let note_to_tsv = function
  | Header_underlying_count_mismatch { header; rows; underlyings } ->
    String.concat
      "\t"
      [ "header_underlying_count_mismatch"
      ; "roster"
      ; Printf.sprintf
          "header=%d rows=%d underlyings=%s"
          header
          rows
          (String.concat "," underlyings)
      ]
  | Adv_window_length_unspecified ->
    String.concat
      "\t"
      [ "adv_window_length_unspecified"; "adv"; "only the window end is checked" ]
;;

(* ---- Checks ---- *)

let compare_date a b = compare (a.year, a.month, a.day) (b.year, b.month, b.day)
let leap y = (y mod 4 = 0 && y mod 100 <> 0) || y mod 400 = 0

let valid_date d =
  let days =
    match d.month with
    | 1 | 3 | 5 | 7 | 8 | 10 | 12 -> 31
    | 4 | 6 | 9 | 11 -> 30
    | 2 -> if leap d.year then 29 else 28
    | _ -> 0
  in
  d.year >= 1 && d.day >= 1 && d.day <= days
;;

(* ---- Decision instant and protected window ---- *)

(* Days since 1970-01-01 (H. Hinnant's days_from_civil). *)
let days_of d =
  let y = if d.month <= 2 then d.year - 1 else d.year in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let mp = (d.month + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + d.day - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146_097) + doe - 719_468
;;

(* Day number of the [n]th Sunday of [month]; Sunday = 0, 1970-01-01 a Thursday.
   Only called for years from 2007, where day numbers are positive. *)
let nth_sunday year month n =
  let first = days_of { year; month; day = 1 } in
  let weekday = ((first mod 7) + 11) mod 7 in
  first + ((7 - weekday) mod 7) + (7 * (n - 1))
;;

let protected_start = { year = 2026; month = 11; day = 1 }
let protected_end = { year = 2027; month = 1; day = 31 }

let in_protected_window d =
  compare_date protected_start d <= 0 && compare_date d protected_end < 0
;;

(* US rule since 2007: EDT from the second Sunday of March to the first Sunday of
   November. 15:25 is never in a transition hour, so the session date decides. *)
let instant_1525_et session =
  let d = days_of session in
  let edt = d >= nth_sunday session.year 3 2 && d < nth_sunday session.year 11 1 in
  (d * 86_400) + (((if edt then 19 else 20) * 3600) + (25 * 60))
;;

(* Problems with a decision's dates, in a fixed order; [at] is checked when given.
   The window refusal covers any decision whose [prior_close, session] span meets
   [2026-11-01, 2027-01-31): its rows would reflect or be received in the window. *)
let decision_problems ~session ~prior_close at =
  let ok_session = valid_date session
  and ok_prior = valid_date prior_close in
  let both = ok_session && ok_prior in
  List.filter_map
    (fun (bad, msg) -> if Lazy.force bad then Some (Lazy.force msg) else None)
    [ lazy (not ok_session), lazy "session is not a calendar date"
    ; lazy (not ok_prior), lazy "prior_close is not a calendar date"
    ; ( lazy (both && compare_date prior_close session >= 0)
      , lazy "prior_close is not before session" )
    ; ( lazy
          (both
           && compare_date prior_close protected_end < 0
           && compare_date session protected_start >= 0)
      , lazy "session or prior close is in the protected window [2026-11-01, 2027-01-31)"
      )
    ; ( lazy (ok_session && session.year < 2007)
      , lazy "daylight-saving rule before 2007 not implemented" )
    ; ( lazy
          (match at with
           | Some t -> ok_session && session.year >= 2007 && t <> instant_1525_et session
           | None -> false)
      , lazy
          (Printf.sprintf
             "at=%d is not 15:25 ET on session (expected %d)"
             (Option.get at)
             (instant_1525_et session)) )
    ]
;;

let decision_at_1525_et ~session ~prior_close =
  match decision_problems ~session ~prior_close None with
  | [] -> Ok { session; prior_close; at = instant_1525_et session }
  | m :: _ -> Error m
;;

(* Issuer-specific meaning of each field (reconciliation section 3 and row 3).
   Ok means the amount is signed underlying exposure in USD. *)
let field_status issuer field =
  match issuer, field with
  | Graniteshares, (Nport_val_usd | Gs_daily_market_notional) -> Ok ()
  | Graniteshares, Nport_notional_amt -> Error Inception_notional
  | Graniteshares, Dx_daily_market_value -> Error Other_issuer_field
  | Direxion, Nport_notional_amt -> Ok ()
  | Direxion, Nport_val_usd -> Error Fair_value
  | Direxion, Dx_daily_market_value -> Error Unresolved_semantics
  | Direxion, Gs_daily_market_notional -> Error Other_issuer_field
;;

let sign x = if x > 0. then 1 else if x < 0. then -1 else 0
let find_roster t = List.find_opt (fun e -> e.ticker = t) frozen_roster

let counts key xs =
  let h = Hashtbl.create 16 in
  List.iter
    (fun x ->
       let k = key x in
       Hashtbl.replace h k (1 + Option.value (Hashtbl.find_opt h k) ~default:0))
    xs;
  h
;;

(* Direct equity plus every swap amount, rounded once from the exact sum, so
   the order of a fund's swap rows cannot change its exposure or beta0
   (numerics audit, PR 39 D5). *)
let exposure_of f =
  F3_guard.sum_exact
    (List.map F3_guard.input (f.direct_equity :: List.map (fun s -> s.amount) f.swaps))
;;

(* Positive, finite and bounded away from zero by its own conversion bound, so
   the guarded division by it ([beta0], every score's / ADV) cannot raise. A
   subnormal value is positive but fails this. *)
let positive_amount v =
  Float.is_finite v && v > 0. && F3_guard.away_from_zero (F3_guard.input v)
;;

(* The guarded ADV a checked roster stores: the float's conversion bound plus
   any supplied bound. Shared by validation and construction so they agree. *)
let guarded_adv adv supplied =
  let conversion = F3_guard.input adv in
  match supplied with
  | None -> conversion
  | Some e -> F3_guard.with_error ~value:adv ~err:(conversion.err +. e)
;;

let check_fund d add (e : roster_entry) f =
  let t = f.f_ticker in
  if f.f_issuer <> e.issuer
  then add (Wrong_issuer { ticker = t; expected = e.issuer; got = f.f_issuer });
  if f.f_underlying <> e.underlying
  then
    add (Wrong_underlying { ticker = t; expected = e.underlying; got = f.f_underlying });
  if not (Float.equal f.f_lev e.lev)
  then add (Wrong_leverage { ticker = t; expected = e.lev; got = f.f_lev });
  if not (positive_amount f.net_assets)
  then add (Invalid_net_assets { ticker = t; value = f.net_assets });
  let finite = ref true
  and accepted = ref true in
  let amount v =
    if not (Float.is_finite v)
    then (
      finite := false;
      add (Invalid_amount { ticker = t; value = v }))
  in
  amount f.direct_equity;
  List.iter
    (fun s ->
       amount s.amount;
       (* Map by the roster issuer: a mislabelled issuer must not unlock the
          other issuer's field semantics. *)
       match field_status e.issuer s.field with
       | Ok () -> ()
       | Error problem ->
         accepted := false;
         add (Rejected_exposure_field { ticker = t; field = s.field; problem }))
    f.swaps;
  let fields = List.sort_uniq compare (List.map (fun s -> s.field) f.swaps) in
  let single = List.length fields <= 1 in
  if not single then add (Mixed_exposure_fields { ticker = t; fields });
  if !finite && !accepted && single
  then (
    (* A sum whose sign cannot be told from zero within its rounding bound
       (for example 0.1 + 0.2 - 0.3) is ambiguous and rejected. *)
    let x = exposure_of f in
    let s =
      match F3_guard.sign x with
      | Positive -> 1
      | Negative -> -1
      | Within_guard -> 0
    in
    if s <> sign e.lev
    then add (Exposure_sign_mismatch { ticker = t; lev = e.lev; exposure = x.value }));
  (match f.dating with
   | Unverified_dating note -> add (Unverified_dates { ticker = t; note })
   | Dated { as_of; effective } ->
     let ok_as_of = valid_date as_of
     and ok_effective = valid_date effective in
     if not ok_as_of then add (Invalid_date { ticker = t; date = as_of });
     if not ok_effective then add (Invalid_date { ticker = t; date = effective });
     if ok_as_of && compare_date as_of d.prior_close <> 0
     then add (As_of_mismatch { ticker = t; as_of; expected = d.prior_close });
     if ok_effective && compare_date effective d.session <> 0
     then add (Effective_mismatch { ticker = t; effective; expected = d.session }));
  match f.received with
  | None -> add (Unknown_receipt t)
  | Some r ->
    if r > d.at
    then add (Received_after_decision { subject = t; received = r; decision = d.at })
;;

let check_adv d add a =
  let u = a.adv_underlying in
  if not (List.mem u roster_underlyings)
  then add (Unknown_adv_underlying u)
  else (
    if not (positive_amount a.adv)
    then add (Invalid_adv { underlying = u; value = a.adv });
    let subject = "ADV " ^ u in
    if not (valid_date a.adv_window_end)
    then add (Invalid_date { ticker = subject; date = a.adv_window_end })
    else if compare_date a.adv_window_end d.prior_close <> 0
    then
      add
        (Adv_window_mismatch
           { underlying = u; window_end = a.adv_window_end; expected = d.prior_close });
    match a.adv_received with
    | None -> add (Unknown_receipt subject)
    | Some r ->
      if r > d.at
      then add (Received_after_decision { subject; received = r; decision = d.at }))
;;

let header_notes =
  let rows = List.length roster_underlyings in
  (if rows = header_underlying_count
   then []
   else
     [ Header_underlying_count_mismatch
         { header = header_underlying_count; rows; underlyings = roster_underlyings }
     ])
  @ [ Adv_window_length_unspecified ]
;;

(* A supplied ADV error bound must be finite and nonnegative, and the ADV must
   stay bounded away from zero with it added, or the guarded division by the
   ADV would raise at scoring time. An invalid ADV is reported on its own. *)
let check_adv_errors add advs adv_errors =
  let errs = counts fst adv_errors in
  Hashtbl.iter (fun u n -> if n > 1 then add (Duplicate_adv_error u)) errs;
  List.iter
    (fun (u, e) ->
       match List.filter (fun a -> a.adv_underlying = u) advs with
       | [] -> add (Unknown_adv_error u)
       | a :: _ ->
         if
           positive_amount a.adv
           && not
                (Float.is_finite e
                 && e >= 0.
                 && F3_guard.away_from_zero (guarded_adv a.adv (Some e)))
         then add (Invalid_adv_error { underlying = u; value = e }))
    adv_errors
;;

let check ?(adv_errors = []) d funds advs =
  let issues = ref [] in
  let add i = issues := i :: !issues in
  List.iter
    (fun m -> add (Invalid_decision m))
    (decision_problems ~session:d.session ~prior_close:d.prior_close (Some d.at));
  let tickers = counts (fun f -> f.f_ticker) funds in
  Hashtbl.iter (fun t n -> if n > 1 then add (Duplicate_ticker t)) tickers;
  List.iter
    (fun e -> if not (Hashtbl.mem tickers e.ticker) then add (Missing_fund e.ticker))
    frozen_roster;
  List.iter
    (fun f ->
       match find_roster f.f_ticker with
       | None -> add (Unknown_ticker f.f_ticker)
       | Some e -> check_fund d add e f)
    funds;
  let underlyings = counts (fun a -> a.adv_underlying) advs in
  Hashtbl.iter
    (fun u n -> if n > 1 && List.mem u roster_underlyings then add (Duplicate_adv u))
    underlyings;
  List.iter
    (fun u -> if not (Hashtbl.mem underlyings u) then add (Missing_adv u))
    roster_underlyings;
  List.iter (check_adv d add) advs;
  check_adv_errors add advs adv_errors;
  match !issues with
  | [] ->
    (* No issue means every field below is known: dated rows match the
       decision, receipts are present and not late, fields are single. *)
    let known = function
      | Some x -> x
      | None -> invalid_arg "F3_input.check: unchecked row"
    in
    let funds =
      List.map
        (fun (e : roster_entry) ->
           let f = List.find (fun f -> f.f_ticker = e.ticker) funds in
           let as_of, effective =
             match f.dating with
             | Dated { as_of; effective } -> as_of, effective
             | Unverified_dating _ -> invalid_arg "F3_input.check: unchecked dating"
           in
           { cf_ticker = e.ticker
           ; cf_issuer = e.issuer
           ; cf_underlying = e.underlying
           ; cf_lev = e.lev
           ; cf_net_assets = F3_guard.input f.net_assets
           ; cf_exposure = exposure_of f
           ; cf_exposure_field =
               (match f.swaps with
                | [] -> None
                | s :: _ -> Some s.field)
           ; cf_as_of = as_of
           ; cf_effective = effective
           ; cf_received = known f.received
           })
        frozen_roster
    and advs =
      List.map
        (fun u ->
           let a = List.find (fun a -> a.adv_underlying = u) advs in
           let dollar_adv = guarded_adv a.adv (List.assoc_opt u adv_errors) in
           { ca_underlying = u
           ; ca_dollar_adv = dollar_adv
           ; ca_window_end = a.adv_window_end
           ; ca_received = known a.adv_received
           })
        roster_underlyings
    in
    Ok { decision = d; funds; advs; notes = header_notes }
  | issues ->
    let keyed = List.map (fun i -> issue_to_tsv i, i) issues in
    Error (List.map snd (List.sort_uniq (fun (a, _) (b, _) -> compare a b) keyed))
;;

let unresolved c = c.notes
let decision_of c = c.decision
let second_mark (d : decision) = d.at + (20 * 60)

(* ---- Read-only access and ranking on checked input only ---- *)

let fund c t =
  match List.find_opt (fun (f : checked_fund) -> f.cf_ticker = t) c.funds with
  | Some f -> f
  | None -> invalid_arg ("F3_input: ticker outside the roster: " ^ t)
;;

let adv_of c u =
  match List.find_opt (fun (a : checked_adv) -> a.ca_underlying = u) c.advs with
  | Some a -> a
  | None -> invalid_arg ("F3_input: underlying outside the roster: " ^ u)
;;

let net_assets c t = (fund c t).cf_net_assets.value
let dollar_adv c u = (adv_of c u).ca_dollar_adv.value

let funds_of c u =
  ignore (adv_of c u);
  List.filter (fun (f : checked_fund) -> f.cf_underlying = u) c.funds
;;

(* beta0 = E / A, the same division F3_reset receives. *)
let beta0_guarded (f : checked_fund) = F3_guard.div f.cf_exposure f.cf_net_assets
let beta0 c t = (beta0_guarded (fund c t)).value

let reset_funds c u =
  List.map
    (fun (f : checked_fund) ->
       { F3_reset.ticker = f.cf_ticker
       ; lev = f.cf_lev
       ; a0 = f.cf_net_assets.value
       ; beta0 = (beta0_guarded f).value
       })
    (funds_of c u)
;;

let finite_returns name ~r_a ~r_late =
  if not (Float.is_finite r_a && Float.is_finite r_late)
  then invalid_arg ("F3_input." ^ name ^ ": non-finite return")
;;

open struct
  module G = F3_guard
end

(* Each guarded expression repeats F3_reset's operations in its order, so
   [.value] is the float F3_reset returns (tested bit for bit). *)
let delta_s_guarded c u ~r_a ~r_late =
  finite_returns "delta_s_guarded" ~r_a ~r_late;
  let adv = (adv_of c u).ca_dollar_adv in
  let one_plus_ra = G.add (G.exact 1.) (G.input r_a)
  and r_late = G.input r_late in
  let term (f : checked_fund) =
    G.mul
      (G.mul
         (G.mul
            (G.mul f.cf_net_assets (beta0_guarded f))
            (G.sub (G.exact f.cf_lev) (G.exact 1.)))
         one_plus_ra)
      r_late
  in
  G.div (G.sum (List.map term (funds_of c u))) adv
;;

let stress_radius_guarded c u =
  let adv = (adv_of c u).ca_dollar_adv in
  let term (f : checked_fund) = G.mul (G.exact (Float.abs f.cf_lev)) f.cf_net_assets in
  G.div
    (G.mul (G.input F3_reset.shock_fraction) (G.sum (List.map term (funds_of c u))))
    adv
;;

let naive_guarded c u ~r_late =
  finite_returns "naive_guarded" ~r_a:0. ~r_late;
  let adv = (adv_of c u).ca_dollar_adv
  and r_late = G.input r_late in
  let term (f : checked_fund) =
    G.mul
      (G.mul
         (G.mul f.cf_net_assets (G.exact f.cf_lev))
         (G.sub (G.exact f.cf_lev) (G.exact 1.)))
      r_late
  in
  G.div (G.sum (List.map term (funds_of c u))) adv
;;

let delta_s c u ~r_a ~r_late =
  finite_returns "delta_s" ~r_a ~r_late;
  F3_reset.delta_s ~adv:(dollar_adv c u) ~r_a ~r_late (reset_funds c u)
;;

let stress_radius c u = F3_reset.stress_radius ~adv:(dollar_adv c u) (reset_funds c u)

let naive c u ~r_late =
  finite_returns "naive" ~r_a:0. ~r_late;
  F3_reset.naive ~adv:(dollar_adv c u) ~r_late (reset_funds c u)
;;

type leg =
  { leg_underlying : string
  ; r_a : float
  ; r_late : float
  }

let rank_gap c ~x ~y =
  if x.leg_underlying = y.leg_underlying
  then invalid_arg "F3_input.rank_gap: both legs reference one underlying";
  let ds l = delta_s_guarded c l.leg_underlying ~r_a:l.r_a ~r_late:l.r_late in
  G.sub
    (G.sub (ds x) (ds y))
    (G.add
       (stress_radius_guarded c x.leg_underlying)
       (stress_radius_guarded c y.leg_underlying))
;;

let rank_survives c ~x ~y = G.strictly_positive (rank_gap c ~x ~y)

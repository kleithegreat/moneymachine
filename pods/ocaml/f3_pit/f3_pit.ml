(* Point-in-time selection of F3 inputs; see f3_pit.mli for the contract. The
   invariant this file keeps: every value it returns, and every gap or issue it
   reports, is computed from records whose receipt is known and at or before
   the decision, plus untimed records that could describe a target close.
   Nothing known later is read. *)

type date = F3_input.date =
  { year : int
  ; month : int
  ; day : int
  }

type instant = F3_input.instant

type dating =
  | As_of of date
  | Unverified of
      { claimed : date
      ; note : string
      }

type 'a body =
  | Value of 'a
  | Retraction

type 'a record =
  { id : string
  ; subject : string
  ; dating : dating
  ; known : instant option
  ; body : 'a body
  }

type holdings =
  { issuer : F3_input.issuer
  ; underlying : string
  ; lev : float
  ; direct_equity : float
  ; swaps : F3_input.swap_amount list
  ; effective : date
  }

type holdings_record = holdings record
type aum_record = float record
type volume_record = float record

type subject =
  | Holdings of string
  | Aum of string
  | Volume of
      { underlying : string
      ; session : date
      }

type gap =
  | Missing of subject
  | Stale_only of
      { subject : subject
      ; latest_as_of : date
      }
  | Retracted of
      { subject : subject
      ; known : instant
      }
  | Conflicting_versions of
      { subject : subject
      ; known : instant
      ; ids : string list
      }
  | Untimed of
      { subject : subject
      ; ids : string list
      }
  | Unverified_dating of
      { subject : subject
      ; ids : string list
      ; notes : string list
      }

type issue =
  | Invalid_decision of string
  | Invalid_window of string
  | Invalid_record_date of
      { id : string
      ; date : date
      }
  | Unknown_ticker of
      { id : string
      ; ticker : string
      }
  | Unknown_underlying of
      { id : string
      ; underlying : string
      }
  | Dated_after_prior_close of
      { id : string
      ; date : date
      }
  | Invalid_volume of
      { id : string
      ; underlying : string
      ; session : date
      ; value : float
      }

type provenance =
  { p_subject : subject
  ; p_ids : string list
  ; p_known : instant
  }

type selection =
  { funds : F3_input.fund_input list
  ; advs : F3_input.adv_input list
  ; adv_guarded : (string * F3_guard.t) list
  ; provenance : provenance list
  ; gaps : gap list
  ; issues : issue list
  }

type failure =
  { gaps : gap list
  ; issues : issue list
  ; check_issues : F3_input.issue list
  }

(* Calendar arithmetic (proleptic Gregorian). *)

let leap y = (y mod 4 = 0 && y mod 100 <> 0) || y mod 400 = 0

let days_in_month y m =
  match m with
  | 2 -> if leap y then 29 else 28
  | 4 | 6 | 9 | 11 -> 30
  | _ -> 31
;;

let valid_date d =
  d.year >= 1
  && d.year <= 9999
  && d.month >= 1
  && d.month <= 12
  && d.day >= 1
  && d.day <= days_in_month d.year d.month
;;

(* Days since 1970-01-01 (H. Hinnant's days_from_civil). *)
let days_of d =
  let y = if d.month <= 2 then d.year - 1 else d.year in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let mp = (d.month + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + d.day - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

let compare_date a b = compare (days_of a) (days_of b)

(* Sunday = 0; 1970-01-01 was a Thursday. *)
let weekday days = ((days mod 7) + 11) mod 7

(* Day number of the [n]th Sunday of [month]. *)
let nth_sunday year month n =
  let first = days_of { year; month; day = 1 } in
  first + ((7 - weekday first) mod 7) + (7 * (n - 1))
;;

let decision_at_1525_et ~session ~prior_close =
  if not (valid_date session)
  then Error "session is not a calendar date"
  else if not (valid_date prior_close)
  then Error "prior_close is not a calendar date"
  else if session.year < 2007
  then Error "daylight-saving rule before 2007 not implemented"
  else if compare_date prior_close session >= 0
  then Error "prior_close is not before session"
  else (
    let d = days_of session in
    (* 15:25 is never in a transition hour, so the date alone decides. *)
    let edt = d >= nth_sunday session.year 3 2 && d < nth_sunday session.year 11 1 in
    let offset = if edt then 4 else 5 in
    let at = (d * 86400) + (((15 + offset) * 3600) + (25 * 60)) in
    Ok { F3_input.session; prior_close; at })
;;

(* Formatting. *)

let date_s d = Printf.sprintf "%04d-%02d-%02d" d.year d.month d.day
let ids_s ids = String.concat "," ids

let subject_to_string = function
  | Holdings t -> "holdings:" ^ t
  | Aum t -> "aum:" ^ t
  | Volume { underlying; session } ->
    Printf.sprintf "volume:%s:%s" underlying (date_s session)
;;

let gap_to_tsv g =
  let line code s detail = String.concat "\t" [ code; subject_to_string s; detail ] in
  match g with
  | Missing s -> line "missing" s ""
  | Stale_only { subject; latest_as_of } ->
    line "stale_only" subject ("latest_as_of=" ^ date_s latest_as_of)
  | Retracted { subject; known } ->
    line "retracted" subject (Printf.sprintf "known=%d" known)
  | Conflicting_versions { subject; known; ids } ->
    line
      "conflicting_versions"
      subject
      (Printf.sprintf "known=%d ids=%s" known (ids_s ids))
  | Untimed { subject; ids } -> line "untimed" subject ("ids=" ^ ids_s ids)
  | Unverified_dating { subject; ids; notes } ->
    line
      "unverified_dating"
      subject
      (Printf.sprintf "ids=%s notes=%s" (ids_s ids) (String.concat "|" notes))
;;

let issue_to_tsv i =
  let line code subj detail = String.concat "\t" [ code; subj; detail ] in
  match i with
  | Invalid_decision m -> line "invalid_decision" "" m
  | Invalid_window m -> line "invalid_window" "" m
  | Invalid_record_date { id; date } -> line "invalid_record_date" id (date_s date)
  | Unknown_ticker { id; ticker } -> line "unknown_ticker" id ticker
  | Unknown_underlying { id; underlying } -> line "unknown_underlying" id underlying
  | Dated_after_prior_close { id; date } ->
    line "dated_after_prior_close" id (date_s date)
  | Invalid_volume { id; underlying; session; value } ->
    line
      "invalid_volume"
      id
      (Printf.sprintf "%s %s %.17g" underlying (date_s session) value)
;;

let sort_by f xs = List.sort_uniq (fun a b -> compare (f a) (f b)) xs

(* Selection of one subject at one target close. *)

type 'a choice =
  | Chosen of 'a * string list * instant
  | Blocked of gap list

let visible at r =
  match r.known with
  | Some k -> k <= at
  | None -> false
;;

(* [next] is the session after [target]: under a D+1 convention a record
   claiming [next] describes [target]. *)
let choose ~at ~subject ~target ~next ~stale recs =
  let describes = function
    | As_of d -> compare_date d target = 0
    | Unverified { claimed; _ } ->
      compare_date claimed target = 0 || compare_date claimed next = 0
  in
  let untimed = List.filter (fun r -> r.known = None && describes r.dating) recs in
  let seen = List.filter (visible at) recs in
  let unverified =
    List.filter
      (fun r ->
         match r.dating with
         | Unverified _ -> describes r.dating
         | As_of _ -> false)
      seen
  in
  let blocking =
    (match untimed with
     | [] -> []
     | rs -> [ Untimed { subject; ids = sort_by Fun.id (List.map (fun r -> r.id) rs) } ])
    @
    match unverified with
    | [] -> []
    | rs ->
      [ Unverified_dating
          { subject
          ; ids = sort_by Fun.id (List.map (fun r -> r.id) rs)
          ; notes =
              sort_by
                Fun.id
                (List.filter_map
                   (fun r ->
                      match r.dating with
                      | Unverified { note; _ } -> Some note
                      | As_of _ -> None)
                   rs)
          }
      ]
  in
  let at_target =
    List.filter
      (fun r ->
         match r.dating with
         | As_of d -> compare_date d target = 0
         | Unverified _ -> false)
      seen
  in
  let receipt r = Option.get r.known in
  match at_target with
  | [] ->
    if blocking <> []
    then Blocked blocking
    else (
      let earlier =
        List.filter_map
          (fun r ->
             match r.dating with
             | As_of d when compare_date d target < 0 -> Some d
             | As_of _ | Unverified _ -> None)
          seen
      in
      match stale, earlier with
      | true, d :: ds ->
        let latest =
          List.fold_left (fun a b -> if compare_date b a > 0 then b else a) d ds
        in
        Blocked [ Stale_only { subject; latest_as_of = latest } ]
      | _ -> Blocked [ Missing subject ])
  | r0 :: rest ->
    let k = List.fold_left (fun a r -> max a (receipt r)) (receipt r0) rest in
    let top = List.filter (fun r -> receipt r = k) at_target in
    let ids = sort_by Fun.id (List.map (fun r -> r.id) top) in
    let bodies = List.sort_uniq compare (List.map (fun r -> r.body) top) in
    let outcome =
      match bodies with
      | [ Value v ] -> `Value v
      | [ Retraction ] -> `Gap (Retracted { subject; known = k })
      | _ -> `Gap (Conflicting_versions { subject; known = k; ids })
    in
    (match outcome, blocking with
     | `Value v, [] -> Chosen (v, ids, k)
     | `Value _, gs -> Blocked gs
     | `Gap g, gs -> Blocked (gs @ [ g ]))
;;

(* Window: non-empty, valid, strictly increasing, ending at the prior close. *)
let window_problem (decision : F3_input.decision) window =
  let rec increasing = function
    | a :: (b :: _ as tl) -> compare_date a b < 0 && increasing tl
    | [ _ ] | [] -> true
  in
  match List.rev window with
  | [] -> Some "adv window is empty"
  | last :: _ ->
    if not (List.for_all valid_date window)
    then Some "adv window has a non-calendar date"
    else if not (increasing window)
    then Some "adv window is not strictly increasing"
    else if compare_date last decision.prior_close <> 0
    then Some ("adv window ends at " ^ date_s last ^ ", not the prior close")
    else None
;;

let empty =
  { funds = []; advs = []; adv_guarded = []; provenance = []; gaps = []; issues = [] }
;;

let select (decision : F3_input.decision) ~adv_window ~holdings ~aum ~volume =
  let session = decision.session
  and prior = decision.prior_close
  and at = decision.at in
  let invalid =
    if not (valid_date session)
    then Some "session is not a calendar date"
    else if not (valid_date prior)
    then Some "prior_close is not a calendar date"
    else if compare_date prior session >= 0
    then Some "prior_close is not before session"
    else None
  in
  match invalid with
  | Some m -> { empty with issues = [ Invalid_decision m ] }
  | None ->
    let issues = ref [] in
    let add i = issues := i :: !issues in
    let tickers =
      List.map (fun (e : F3_input.roster_entry) -> e.ticker) F3_input.frozen_roster
    in
    let underlyings = F3_input.roster_underlyings in
    (* Screen records: visible ones are validated (and reported); untimed ones
       are kept only if well formed, since they cannot be placed in time. *)
    let screen ~known_subjects ~unknown recs =
      List.filter
        (fun r ->
           let d =
             match r.dating with
             | As_of d -> d
             | Unverified { claimed; _ } -> claimed
           in
           let limit =
             match r.dating with
             | As_of _ -> prior
             | Unverified _ -> session
           in
           let ok_subject = List.mem r.subject known_subjects in
           let ok_date = valid_date d in
           let ok_time = (not ok_date) || compare_date d limit <= 0 in
           if visible at r
           then (
             if not ok_subject then add (unknown r);
             if not ok_date then add (Invalid_record_date { id = r.id; date = d });
             if not ok_time then add (Dated_after_prior_close { id = r.id; date = d }));
           (visible at r || r.known = None) && ok_subject && ok_date && ok_time)
        recs
    in
    let unknown_ticker r = Unknown_ticker { id = r.id; ticker = r.subject } in
    let holdings = screen ~known_subjects:tickers ~unknown:unknown_ticker holdings in
    let aum = screen ~known_subjects:tickers ~unknown:unknown_ticker aum in
    let volume =
      screen
        ~known_subjects:underlyings
        ~unknown:(fun r -> Unknown_underlying { id = r.id; underlying = r.subject })
        volume
    in
    let of_subject s recs = List.filter (fun r -> r.subject = s) recs in
    let gaps = ref [] in
    let prov = ref [] in
    let take = function
      | Chosen (v, ids, k), subject ->
        prov := { p_subject = subject; p_ids = ids; p_known = k } :: !prov;
        Some (v, ids, k)
      | Blocked gs, _ ->
        gaps := gs @ !gaps;
        None
    in
    let fund (e : F3_input.roster_entry) =
      let pick subject recs =
        take
          ( choose
              ~at
              ~subject
              ~target:prior
              ~next:session
              ~stale:true
              (of_subject e.ticker recs)
          , subject )
      in
      let h = pick (Holdings e.ticker) holdings in
      let a = pick (Aum e.ticker) aum in
      match h, a with
      | Some (h, _, kh), Some (a, _, ka) ->
        Some
          { F3_input.f_ticker = e.ticker
          ; f_issuer = h.issuer
          ; f_underlying = h.underlying
          ; f_lev = h.lev
          ; net_assets = a
          ; direct_equity = h.direct_equity
          ; swaps = h.swaps
          ; dating = Dated { as_of = prior; effective = h.effective }
          ; received = Some (max kh ka)
          }
      | _ -> None
    in
    let funds = List.filter_map fund F3_input.frozen_roster in
    let window_ok =
      match window_problem decision adv_window with
      | Some m ->
        add (Invalid_window m);
        false
      | None -> true
    in
    let adv u =
      (* Index by date so a long window stays linear; a record can describe
         its own date or, unverified, the session before it. *)
      let by_day = Hashtbl.create 64 in
      List.iter
        (fun r ->
           let key =
             match r.dating with
             | As_of d | Unverified { claimed = d; _ } -> days_of d
           in
           Hashtbl.add by_day key r)
        (of_subject u volume);
      let around w next =
        Hashtbl.find_all by_day (days_of w) @ Hashtbl.find_all by_day (days_of next)
      in
      let rec days = function
        | [] -> []
        | w :: tl ->
          let next =
            match tl with
            | n :: _ -> n
            | [] -> session
          in
          let subject = Volume { underlying = u; session = w } in
          let c =
            take
              (choose ~at ~subject ~target:w ~next ~stale:false (around w next), subject)
          in
          (w, c) :: days tl
      in
      let picked = days adv_window in
      if List.exists (fun (_, c) -> c = None) picked
      then None
      else (
        let picked = List.map (fun (w, c) -> w, Option.get c) picked in
        let bad =
          List.filter (fun (_, (v, _, _)) -> not (Float.is_finite v && v >= 0.)) picked
        in
        List.iter
          (fun (w, (v, ids, _)) ->
             add
               (Invalid_volume { id = ids_s ids; underlying = u; session = w; value = v }))
          bad;
        if bad <> []
        then None
        else (
          (* Mean in window order; the guard carries its rounding bound. *)
          let g =
            F3_guard.mean (List.map (fun (_, (v, _, _)) -> F3_guard.input v) picked)
          in
          let k = List.fold_left (fun a (_, (_, _, k)) -> max a k) min_int picked in
          Some
            ( { F3_input.adv_underlying = u
              ; adv = g.value
              ; adv_window_end = prior
              ; adv_received = Some k
              }
            , (u, g) )))
    in
    let advs = if window_ok then List.filter_map adv underlyings else [] in
    { funds
    ; advs = List.map fst advs
    ; adv_guarded = List.map snd advs
    ; provenance = List.rev !prov
    ; gaps = sort_by gap_to_tsv !gaps
    ; issues = sort_by issue_to_tsv !issues
    }
;;

let check decision ~adv_window ~holdings ~aum ~volume =
  let sel = select decision ~adv_window ~holdings ~aum ~volume in
  let adv_errors = List.map (fun (u, (g : F3_guard.t)) -> u, g.err) sel.adv_guarded in
  match F3_input.check ~adv_errors decision sel.funds sel.advs, sel.gaps, sel.issues with
  | Ok c, [], [] -> Ok (c, sel)
  | r, gaps, issues ->
    let check_issues =
      match r with
      | Ok _ -> []
      | Error is -> is
    in
    Error { gaps; issues; check_issues }
;;

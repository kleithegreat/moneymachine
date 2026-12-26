(* One F3 observation; see f3_observe.mli. Invariant: every value comes from a
   record whose receipt is known and at or before that value's cutoff. *)

module G = F3_guard

type date = F3_input.date
type instant = F3_input.instant

type 'a stamped =
  { at : instant
  ; received : instant option
  ; value : 'a
  }

type bar =
  { b_underlying : string
  ; b_session : date
  ; close : float
  ; dollar_volume : float
  }

type quote =
  { q_underlying : string
  ; q_price : float
  }

type report =
  | New
  | Correction_of of string
  | Cancellation_of of string

type trade =
  { t_id : string
  ; t_report : report
  ; t_ticker : string
  ; t_price : float
  ; t_shares : float
  }

type action =
  | Underlying_split of
      { underlying : string
      ; new_shares : int
      ; old_shares : int
      }
  | Cash_dividend of
      { underlying : string
      ; usd : float
      }
  | Fund_split of
      { ticker : string
      ; new_shares : int
      ; old_shares : int
      }

type actions =
  { a_session : date
  ; items : action list
  }

type execution =
  { e_underlying : string
  ; halted : bool
  ; shortable : bool
  }

type archive =
  { files : F3_issuer.version list
  ; bars : bar stamped list
  ; actions : actions stamped list
  ; quotes : quote stamped list
  ; trades : trade stamped list
  ; execution : execution stamped list
  }

type flow =
  | Zero_flow
  | Turnover_proxy
  | Scaled_proxy of float

type config =
  { conventions : F3_issuer.conventions
  ; flow : flow
  ; adv_sessions : int
  ; quote_max_age : int
  ; execution_max_age : int
  ; contract : F3_select.contract
  }

type hold =
  | No_action_snapshot
  | Conflicting of string
  | Ambiguous_action of string
  | Missing_close of string
  | Missing_quote of
      { underlying : string
      ; mark : string
      }
  | Stale_quote of
      { underlying : string
      ; mark : string
      ; age : int
      }
  | No_trade_feed
  | Unpriced_trade of string
  | Unsupported_trade of
      { ticker : string
      ; problem : string
      }
  | No_execution_answer of string
  | Stale_execution of
      { underlying : string
      ; age : int
      }
  | Selection of F3_select.hold

type stage =
  | Unreadable of string list
  | Refused of F3_pit.failure
  | Held of hold list
  | Decided of F3_select.decision

type scored =
  { checked : F3_input.checked
  ; pit : F3_pit.selection
  ; returns : F3_input.leg list
  ; innovations : (string * F3_reset.innovation) list
  ; legs : F3_stress.scored list
  ; markets : F3_select.market list
  }

type t =
  { session : date
  ; config : config
  ; stage : stage
  ; inputs : (F3_input.checked * F3_pit.selection) option
  ; scored : scored option
  }

(* {2 Rendering} *)

let hold_code = function
  | No_action_snapshot -> "no_action_snapshot"
  | Conflicting _ -> "conflicting"
  | Ambiguous_action _ -> "ambiguous_action"
  | Missing_close _ -> "missing_close"
  | Missing_quote _ -> "missing_quote"
  | Stale_quote _ -> "stale_quote"
  | No_trade_feed -> "no_trade_feed"
  | Unpriced_trade _ -> "unpriced_trade"
  | Unsupported_trade _ -> "unsupported_trade"
  | No_execution_answer _ -> "no_execution_answer"
  | Stale_execution _ -> "stale_execution"
  | Selection h -> F3_select.hold_code h
;;

let hold_to_tsv h =
  match h with
  | Selection h -> F3_select.hold_to_tsv h
  | No_action_snapshot | No_trade_feed -> hold_code h ^ "\t\t"
  | Conflicting s
  | Ambiguous_action s
  | Missing_close s
  | Unpriced_trade s
  | No_execution_answer s -> String.concat "\t" [ hold_code h; s; "" ]
  | Missing_quote { underlying; mark } ->
    String.concat "\t" [ hold_code h; underlying; mark ]
  | Unsupported_trade { ticker; problem } ->
    String.concat "\t" [ hold_code h; ticker; problem ]
  | Stale_execution { underlying; age } ->
    String.concat "\t" [ hold_code h; underlying; Printf.sprintf "age=%d" age ]
  | Stale_quote { underlying; mark; age } ->
    String.concat "\t" [ hold_code h; underlying; Printf.sprintf "%s age=%d" mark age ]
;;

let flow_code = function
  | Zero_flow -> "zero"
  | Turnover_proxy -> "turnover_proxy"
  | Scaled_proxy x -> Printf.sprintf "turnover_proxy*%g" x
;;

let stage_code = function
  | Unreadable _ -> "unreadable"
  | Refused _ -> "refused"
  | Held _ -> "held"
  | Decided _ -> "decided"
;;

let date_s (d : date) = Printf.sprintf "%04d-%02d-%02d" d.year d.month d.day

(* {2 Point-in-time choice} *)

let seen cutoff x =
  match x.received with
  | Some r -> r <= cutoff && x.at <= cutoff
  | None -> false
;;

let receipt x = Option.value x.received ~default:min_int

(* The latest event, then its latest receipt. Two different values there are a
   conflict, never a choice. *)
let latest cutoff keep xs =
  let best =
    List.fold_left
      (fun acc x ->
         if not (seen cutoff x && keep x.value)
         then acc
         else (
           match acc with
           | [] -> [ x ]
           | b :: _ ->
             let c = compare (x.at, receipt x) (b.at, receipt b) in
             if c > 0 then [ x ] else if c = 0 then x :: acc else acc))
      []
      xs
  in
  match List.sort_uniq compare (List.map (fun x -> x.value) best) with
  | [] -> `None
  | [ v ] -> `One (List.hd best, v)
  | _ -> `Conflict
;;

(* {2 Corporate actions} *)

type adjust =
  { split : float (** new shares per old *)
  ; dividend : float
  }

let no_adjust = { split = 1.; dividend = 0. }

let adjustments items =
  let subject = function
    | Underlying_split { underlying; _ } | Cash_dividend { underlying; _ } -> underlying
    | Fund_split { ticker; _ } -> ticker
  in
  let subjects = List.map subject items in
  let ambiguous =
    List.sort_uniq
      compare
      (List.filter
         (fun s -> List.length (List.filter (String.equal s) subjects) > 1)
         subjects)
  in
  let value = function
    | Underlying_split { new_shares; old_shares; _ }
    | Fund_split { new_shares; old_shares; _ } ->
      if new_shares < 1 || old_shares < 1
      then None
      else
        Some { split = float_of_int new_shares /. float_of_int old_shares; dividend = 0. }
    | Cash_dividend { usd; _ } ->
      if Float.is_finite usd && usd >= 0.
      then Some { split = 1.; dividend = usd }
      else None
  in
  let malformed =
    List.filter_map (fun i -> if value i = None then Some (subject i) else None) items
  in
  match List.sort_uniq compare (ambiguous @ malformed) with
  | [] ->
    Ok
      (fun s ->
        match List.find_opt (fun i -> subject i = s) items with
        | None -> no_adjust
        | Some i -> Option.get (value i))
  | bad -> Error (List.map (fun s -> Ambiguous_action s) bad)
;;

(* {2 The observation} *)

let second_mark = F3_input.second_mark
let session_open (d : F3_input.decision) = d.at - ((5 * 3600) + (55 * 60))
let session_midnight (d : F3_input.decision) = d.at - ((15 * 3600) + (25 * 60))
let positive v = Float.is_finite v && v > 0.
let sort_holds hs = List.sort_uniq (fun a b -> compare (hold_to_tsv a) (hold_to_tsv b)) hs

let session_only (d : F3_input.decision) xs =
  let from = session_open d in
  List.filter (fun x -> x.at >= from && x.at <= second_mark d) xs
;;

let price_at quotes ~cutoff ~max_age ~mark u =
  match latest cutoff (fun q -> q.q_underlying = u) quotes with
  | `None -> Error (Missing_quote { underlying = u; mark })
  | `Conflict -> Error (Conflicting (u ^ " quote"))
  | `One (_, q) when not (positive q.q_price) ->
    Error (Missing_quote { underlying = u; mark })
  | `One (x, q) ->
    let age = cutoff - x.at in
    if age > max_age
    then Error (Stale_quote { underlying = u; mark; age })
    else Ok (q.q_price, receipt x)
;;

(* The day's countable trades, one per identity with its first receipt, or the
   reports that forbid counting. Invariant: a report that could have been known
   by the second mark either is an exact repeat, cannot touch a counted trade,
   or holds the session. Identities are compared within one ET date only. *)
let trades_once (d : F3_input.decision) trades =
  let b = second_mark d
  and midnight = session_midnight d in
  let could_know x =
    match x.received with
    | Some r -> r <= b
    | None -> x.at <= b
  in
  let today =
    List.filter
      (fun x -> x.at >= midnight && x.at < midnight + 86400 && could_know x)
      trades
  in
  let in_roster x =
    List.exists
      (fun (e : F3_input.roster_entry) -> e.ticker = x.value.t_ticker)
      F3_input.frozen_roster
  in
  let counts x =
    x.value.t_report = New && in_roster x && x.at >= session_open d && seen b x
  in
  let first = Hashtbl.create 1024 in
  List.iter
    (fun x ->
       match Hashtbl.find_opt first x.value.t_id with
       | Some y when receipt y <= receipt x -> ()
       | _ -> Hashtbl.replace first x.value.t_id x)
    (List.filter counts today);
  let reused = Hashtbl.create 16 in
  List.iter
    (fun x ->
       match Hashtbl.find_opt first x.value.t_id with
       | Some y
         when x.value.t_report = New && compare (x.at, x.value) (y.at, y.value) <> 0 ->
         Hashtbl.replace reused x.value.t_id ()
       | _ -> ())
    today;
  let problem x =
    let revises target =
      in_roster x || Hashtbl.mem first target || Hashtbl.mem first x.value.t_id
    in
    match x.value.t_report with
    | Correction_of id -> if revises id then Some "correction" else None
    | Cancellation_of id -> if revises id then Some "cancellation" else None
    | New ->
      if counts x && String.trim x.value.t_id = ""
      then Some "no_identity"
      else if counts x && not (positive x.value.t_price && positive x.value.t_shares)
      then Some "price_or_size"
      else if Hashtbl.mem reused x.value.t_id
      then Some "reused_identity"
      else None
  in
  let bad =
    List.filter_map
      (fun x ->
         Option.map
           (fun problem -> Unsupported_trade { ticker = x.value.t_ticker; problem })
           (problem x))
      today
  in
  if bad <> []
  then Error (sort_holds bad)
  else
    Ok
      (List.sort
         (fun x y -> compare (x.at, x.value.t_id) (y.at, y.value.t_id))
         (Hashtbl.fold (fun _ x acc -> x :: acc) first []))
;;

(* Premium-signed turnover of one fund up to [cutoff], valued with the NAV and
   exposure known at 15:25 (section 1.3). Each trade is signed against the
   underlying price at its own time. *)
let proxy ~cutoff ~quotes ~trades ~base ~n0 ~beta0 ~ticker ~underlying =
  let qs =
    List.filter (fun q -> seen cutoff q && q.value.q_underlying = underlying) quotes
    |> List.sort (fun a b -> compare (a.at, receipt a) (b.at, receipt b))
    |> Array.of_list
  in
  let return_at t =
    (* last quote at or before [t] *)
    let rec go lo hi =
      if lo >= hi
      then lo
      else (
        let mid = (lo + hi) / 2 in
        if qs.(mid).at <= t then go (mid + 1) hi else go lo mid)
    in
    match go 0 (Array.length qs) with
    | 0 -> None
    | k -> Some ((qs.(k - 1).value.q_price /. base) -. 1.)
  in
  let mine = List.filter (fun x -> seen cutoff x && x.value.t_ticker = ticker) trades in
  let priced = List.map (fun x -> x, return_at x.at) mine in
  if Array.length qs = 0 || List.exists (fun (_, r) -> r = None) priced
  then Error (if mine = [] then Unpriced_trade underlying else Unpriced_trade ticker)
  else (
    let r_now = (qs.(Array.length qs - 1).value.q_price /. base) -. 1. in
    let _, f_hat, _ =
      F3_reset.ap_proxy
        ~n0
        ~beta0
        ~r_now
        (List.map
           (fun (x, r) ->
              { F3_reset.price = x.value.t_price
              ; size = x.value.t_shares
              ; r_under = Option.get r
              })
           priced)
    in
    Ok f_hat)
;;

let scale = function
  | Zero_flow -> 0.
  | Turnover_proxy -> 1.
  | Scaled_proxy x -> x
;;

let collect rs =
  let ok, bad =
    List.partition_map
      (function
        | Ok v -> Either.Left v
        | Error e -> Either.Right e)
      rs
  in
  if bad = [] then Ok ok else Error bad
;;

(* NAV per share of the file version whose AUM F3_pit selected, found by id and
   receipt: an issuer may reuse a file name for a later version. *)
let selected_nav files (pit : F3_pit.selection) ticker =
  let navs =
    List.concat_map
      (fun (p : F3_pit.provenance) ->
         if p.p_subject = F3_pit.Aum ticker
         then
           List.filter_map
             (fun (v : F3_issuer.version) ->
                if v.received = Some p.p_known && List.mem v.id p.p_ids
                then F3_issuer.nav_of v
                else None)
             files
         else [])
      pit.provenance
  in
  match List.sort_uniq compare navs with
  | [ nav ] -> Ok nav
  | _ -> Error (Conflicting (ticker ^ " NAV"))
;;

let score config (d : F3_input.decision) archive checked (pit : F3_pit.selection) =
  let ( let* ) = Result.bind in
  let a = d.at
  and b = second_mark d in
  let* adjust, actions_known =
    match latest a (fun (s : actions) -> s.a_session = d.session) archive.actions with
    | `None -> Error [ No_action_snapshot ]
    | `Conflict -> Error [ Conflicting "corporate actions" ]
    | `One (x, s) -> Result.map (fun f -> f, receipt x) (adjustments s.items)
  in
  let quotes = session_only d archive.quotes in
  let* trades = if config.flow = Zero_flow then Ok [] else trades_once d archive.trades in
  let underlying u =
    let base =
      match
        latest a (fun x -> x.b_underlying = u && x.b_session = d.prior_close) archive.bars
      with
      | `Conflict -> Error (Conflicting (u ^ " close"))
      | `None -> Error (Missing_close u)
      | `One (r, x) ->
        let adj = adjust u in
        let p = (x.close -. adj.dividend) /. adj.split in
        if positive p then Ok (p, receipt r) else Error (Missing_close u)
    in
    let at cutoff mark = price_at quotes ~cutoff ~max_age:config.quote_max_age ~mark u in
    match base, at a "15:25", at b "15:45" with
    | Ok (p0, k0), Ok (pa, ka), Ok (pb, kb) ->
      let first = max actions_known (max k0 ka) in
      Ok (u, (p0, pa, pb), { F3_stress.first; late = max first kb })
    | x, y, z ->
      Error
        (List.concat_map
           (function
             | Ok _ -> []
             | Error e -> [ e ])
           [ x; y; z ])
  in
  let* prices =
    Result.map_error
      List.concat
      (collect (List.map underlying F3_input.roster_underlyings))
  in
  let price u =
    let _, p, _ = List.find (fun (u', _, _) -> u' = u) prices in
    p
  in
  let* () =
    if config.flow <> Zero_flow && not (List.exists (seen b) trades)
    then Error [ No_trade_feed ]
    else Ok ()
  in
  let innovation (e : F3_input.roster_entry) =
    if config.flow = Zero_flow
    then Ok (e.ticker, F3_reset.no_innovation)
    else
      let* nav = selected_nav archive.files pit e.ticker in
      let base, _, _ = price e.underlying in
      let n0 = nav /. (adjust e.ticker).split in
      let at cutoff =
        proxy
          ~cutoff
          ~quotes
          ~trades
          ~base
          ~n0
          ~beta0:(F3_input.beta0 checked e.ticker)
          ~ticker:e.ticker
          ~underlying:e.underlying
      in
      match at a, at b with
      | Ok fa, Ok fb ->
        Ok (e.ticker, { F3_reset.dm = 0.; df = scale config.flow *. (fb -. fa); dk = 0. })
      | Error e, _ | _, Error e -> Error e
  in
  let* innovations = collect (List.map innovation F3_input.frozen_roster) in
  let returns =
    List.map
      (fun (u, (p0, pa, pb), _) ->
         { F3_input.leg_underlying = u
         ; r_a = (pa /. p0) -. 1.
         ; r_late = (pb /. pa) -. 1.
         })
      prices
  in
  let legs =
    List.map2
      (fun (l : F3_input.leg) (_, _, (known : F3_stress.known)) ->
         let mine =
           List.filter
             (fun (t, _) ->
                List.exists
                  (fun (f : F3_input.checked_fund) -> f.cf_ticker = t)
                  (F3_input.funds_of checked l.leg_underlying))
             innovations
         in
         (* Every trade the proxy read was received by the second mark. *)
         let late =
           List.fold_left
             (fun acc x ->
                if seen b x && List.mem_assoc x.value.t_ticker mine
                then max acc (receipt x)
                else acc)
             known.late
             trades
         in
         F3_stress.of_checked ~known:{ known with late } checked ~innov:mine l)
      returns
      prices
  in
  let market u =
    match latest b (fun e -> e.e_underlying = u) (session_only d archive.execution) with
    | `None -> Error (No_execution_answer u)
    | `Conflict -> Error (Conflicting (u ^ " execution"))
    | `One (x, _) when b - x.at > config.execution_max_age ->
      Error (Stale_execution { underlying = u; age = b - x.at })
    | `One (_, e) ->
      let _, _, pb = price u in
      let side ok reason =
        if e.halted
        then F3_select.Refused "halted"
        else if ok
        then Allowed
        else Refused reason
      in
      Ok
        { F3_select.m_underlying = u
        ; price = pb
        ; dollar_adv = F3_input.dollar_adv checked u
        ; buy = side true ""
        ; sell_short = side e.shortable "no borrow"
        }
  in
  let* markets = collect (List.map market F3_input.roster_underlyings) in
  Ok { checked; pit; returns; innovations; legs; markets }
;;

let rec window (cal : F3_issuer.calendar) last n acc =
  if n = 0 then acc else window cal (cal.previous_session last) (n - 1) (last :: acc)
;;

let date_key (d : date) = d.year, d.month, d.day

(* Versions knowable at [d.at], translated. An older version matters only for
   telling "stale" from "missing", so an unreadable one is dropped; one that
   could describe the prior close blocks. *)
let readable conventions cal (d : F3_input.decision) versions =
  let known (v : F3_issuer.version) =
    match v.received with
    | None -> true
    | Some r -> r <= d.at
  in
  let current (v : F3_issuer.version) =
    let claimed =
      match v.content with
      | Published (Gs f) -> f.file_date
      | Published (Dx f) -> f.trade_date
      | Withdrawn w -> w.close
    in
    date_key claimed >= date_key d.prior_close
  in
  let current, older = List.partition current (List.filter known versions) in
  Result.map
    (fun (h, a) ->
       let old =
         List.filter_map
           (fun v -> Result.to_option (F3_issuer.records conventions cal [ v ]))
           older
       in
       h @ List.concat_map fst old, a @ List.concat_map snd old)
    (F3_issuer.records conventions cal current)
;;

let observe config (cal : F3_issuer.calendar) ~session archive =
  let prior_close = cal.previous_session session in
  match F3_input.decision_at_1525_et ~session ~prior_close with
  | Error m -> Error m
  | Ok _ when config.adv_sessions < 1 -> Error "adv_sessions must be at least 1"
  | Ok _ when config.quote_max_age < 0 || config.execution_max_age < 0 ->
    Error "maximum ages must not be negative"
  | Ok _ when not (Float.is_finite (scale config.flow) && scale config.flow >= 0.) ->
    Error "proxy scale must be finite and not negative"
  | Ok d ->
    let result ?inputs stage scored = Ok { session; config; stage; inputs; scored } in
    (match readable config.conventions cal d archive.files with
     | Error es -> result (Unreadable es) None
     | Ok (holdings, aum) ->
       let volume =
         List.map
           (fun x ->
              { F3_pit.id = x.value.b_underlying ^ ":" ^ date_s x.value.b_session
              ; subject = x.value.b_underlying
              ; dating = F3_pit.As_of x.value.b_session
              ; known = x.received
              ; body = F3_pit.Value x.value.dollar_volume
              })
           archive.bars
       in
       let adv_window = window cal prior_close config.adv_sessions [] in
       (match F3_pit.check d ~adv_window ~holdings ~aum ~volume with
        | Error f -> result (Refused f) None
        | Ok (checked, pit) ->
          (match score config d archive checked pit with
           | Error hs -> result ~inputs:(checked, pit) (Held (sort_holds hs)) None
           | Ok s ->
             (match F3_select.decide config.contract s.markets s.legs with
              | Ok decision -> result ~inputs:(checked, pit) (Decided decision) (Some s)
              | Error hs ->
                result
                  ~inputs:(checked, pit)
                  (Held (sort_holds (List.map (fun h -> Selection h) hs)))
                  (Some s)))))
;;

let to_feasibility phase t =
  let inputs =
    match t.inputs, t.stage with
    | Some i, _ -> F3_feasibility.Pit (Ok i)
    | None, Refused f -> Pit (Error f)
    | None, (Unreadable _ | Held _ | Decided _) ->
      (* No row reached the point-in-time stage; every fund is missing. *)
      Pit
        (Error
           { F3_pit.gaps =
               List.map
                 (fun (e : F3_input.roster_entry) -> F3_pit.Missing (Holdings e.ticker))
                 F3_input.frozen_roster
           ; issues = []
           ; check_issues = []
           })
  in
  let selection, legs =
    match t.stage, t.scored with
    | Decided d, Some s -> Some d.selection, F3_stress.zero Checked :: s.legs
    | _ -> None, []
  in
  { F3_feasibility.label = date_s t.session
  ; phase
  ; session = t.session
  ; inputs
  ; selection
  ; legs
  }
;;

let exposure_radius s ~error u =
  let l = List.find (fun (l : F3_input.leg) -> l.leg_underlying = u) s.returns in
  let move =
    G.mul
      (G.with_error
         ~value:(Float.abs (1. +. l.r_a))
         ~err:(4. *. epsilon_float *. Float.abs (1. +. l.r_a)))
      (G.input (Float.abs l.r_late))
  in
  let term (f : F3_input.checked_fund) =
    G.mul f.cf_net_assets (G.exact (Float.abs (f.cf_lev -. 1.)))
  in
  G.div
    (G.mul
       (G.mul (G.sum (List.map term (F3_input.funds_of s.checked u))) move)
       (G.input error))
    (F3_input.adv_of s.checked u).ca_dollar_adv
;;

let g17 = Printf.sprintf "%.17g"

let to_tsv t =
  let line k v = String.concat "\t" [ date_s t.session; k; v ] in
  let scores =
    match t.scored with
    | None -> []
    | Some s ->
      List.map
        (fun (l : F3_input.leg) ->
           line
             "return"
             (String.concat "\t" [ l.leg_underlying; g17 l.r_a; g17 l.r_late ]))
        s.returns
      @ List.map
          (fun (k, (i : F3_reset.innovation)) -> line "flow" (k ^ "\t" ^ g17 i.df))
          s.innovations
      @ List.map
          (fun l ->
             line
               "score"
               (String.concat
                  "\t"
                  [ F3_stress.underlying l
                  ; g17 (F3_stress.naive l)
                  ; g17 (F3_stress.delta_s l)
                  ; g17 (F3_stress.stress_radius l)
                  ]))
          s.legs
  in
  let stage =
    match t.stage with
    | Unreadable es -> List.map (line "unreadable") es
    | Refused f ->
      List.map (fun g -> line "gap" (F3_pit.gap_to_tsv g)) f.gaps
      @ List.map (fun i -> line "issue" (F3_pit.issue_to_tsv i)) f.issues
      @ List.map (fun i -> line "check" (F3_input.issue_to_tsv i)) f.check_issues
    | Held hs -> List.map (fun h -> line "hold" (hold_to_tsv h)) hs
    | Decided d ->
      let side name xs =
        line
          name
          (String.concat " " (List.map (fun (u, q) -> Printf.sprintf "%s:%d" u q) xs))
      in
      [ line "naive" (F3_select.choice_to_string d.naive)
      ; line "structural" (F3_select.choice_to_string d.structural)
      ; side "naive_shares" d.positions.naive_positions
      ; side "structural_shares" d.positions.structural_positions
      ; line "robust" (string_of_bool d.robust)
      ]
  in
  (line "stage" (stage_code t.stage) :: scores) @ stage
;;

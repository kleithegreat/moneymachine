(* Issuer files to F3_pit records; see f3_issuer.mli. Invariant: a Direxion
   swap value or date reaches a usable field only through a named assumption. *)

type date = F3_input.date
type instant = F3_input.instant

type gs_row =
  { asset_group : string
  ; identifier : string
  ; shares_par : float
  ; market_notional : float
  }

type gs_file =
  { gs_ticker : string
  ; position_date : date
  ; file_date : date
  ; gs_shares_outstanding : float
  ; gs_nav : float
  ; gs_rows : gs_row list
  }

type dx_row =
  { stock_ticker : string
  ; description : string
  ; shares : float
  ; row_price : float
  ; market_value : float
  }

type dx_file =
  { dx_ticker : string
  ; trade_date : date
  ; dx_shares_outstanding : float
  ; dx_nav : float
  ; dx_rows : dx_row list
  }

type file =
  | Gs of gs_file
  | Dx of dx_file

type dx_exposure =
  | Exposure_unresolved
  | Assume_market_value_is_notional
  | Assume_shares_times_price

type dx_dating =
  | Dating_unresolved
  | Assume_trade_date_is_close
  | Assume_trade_date_is_next_session

type conventions =
  { exposure : dx_exposure
  ; dating : dx_dating
  }

let unresolved = { exposure = Exposure_unresolved; dating = Dating_unresolved }

let conventions_to_string c =
  Printf.sprintf
    "direxion_exposure=%s direxion_dating=%s"
    (match c.exposure with
     | Exposure_unresolved -> "unresolved"
     | Assume_market_value_is_notional -> "assumed_market_value_is_notional"
     | Assume_shares_times_price -> "assumed_shares_times_price")
    (match c.dating with
     | Dating_unresolved -> "unresolved"
     | Assume_trade_date_is_close -> "assumed_trade_date_is_close"
     | Assume_trade_date_is_next_session -> "assumed_trade_date_is_next_session")
;;

type version =
  { id : string
  ; received : instant option
  ; content : content
  }

and content =
  | Published of file
  | Withdrawn of
      { ticker : string
      ; close : date
      }

type calendar =
  { next_session : date -> date
  ; previous_session : date -> date
  }

let roster ticker =
  List.find_opt
    (fun (e : F3_input.roster_entry) -> e.ticker = ticker)
    F3_input.frozen_roster
;;

let contains_word word s =
  let up = String.uppercase_ascii s in
  List.mem
    word
    (String.split_on_char
       ' '
       (String.map (fun c -> if c = '-' || c = '/' then ' ' else c) up))
;;

type dx_kind =
  | Swap
  | Direct
  | Cash

(* A swap row says so in its description; only then may the ticker be blank. *)
let dx_kind (e : F3_input.roster_entry) r =
  if contains_word "SWAP" r.description
  then
    if r.stock_ticker = "" || r.stock_ticker = e.underlying
    then Ok Swap
    else Error ("swap row names " ^ r.stock_ticker)
  else if r.stock_ticker = e.underlying
  then Ok Direct
  else if r.stock_ticker = "" && contains_word "CASH" r.description
  then Ok Cash
  else Error (Printf.sprintf "unrecognized row %S %S" r.stock_ticker r.description)
;;

let partition f xs =
  List.partition_map
    (fun x ->
       match f x with
       | Ok v -> Either.Left v
       | Error e -> Either.Right e)
    xs
;;

let gs_holdings (e : F3_input.roster_entry) f =
  let swaps, errors =
    partition
      (fun r ->
         match r.asset_group with
         | "SW" when r.identifier = e.underlying ->
           Ok
             (Some
                { F3_input.field = Gs_daily_market_notional; amount = r.market_notional })
         | "CU" -> Ok None
         | g -> Error (Printf.sprintf "unrecognized row %S %S" g r.identifier))
      f.gs_rows
  in
  match errors with
  | [] ->
    Ok
      { F3_pit.issuer = e.issuer
      ; underlying = e.underlying
      ; lev = e.lev
      ; direct_equity = 0.
      ; swaps = List.filter_map Fun.id swaps
      ; effective = f.position_date
      }
  | es -> Error es
;;

let dx_holdings c (e : F3_input.roster_entry) ~effective f =
  let rows, errors =
    partition (fun r -> Result.map (fun k -> k, r) (dx_kind e r)) f.dx_rows
  in
  match errors with
  | [] ->
    let amount (r : dx_row) =
      match c.exposure with
      | Exposure_unresolved ->
        { F3_input.field = Dx_daily_market_value; amount = r.market_value }
      | Assume_market_value_is_notional ->
        { F3_input.field = Nport_notional_amt; amount = r.market_value }
      | Assume_shares_times_price ->
        { F3_input.field = Nport_notional_amt; amount = r.shares *. r.row_price }
    in
    let of_kind k =
      List.filter_map (fun (k', r) -> if k' = k then Some r else None) rows
    in
    Ok
      { F3_pit.issuer = e.issuer
      ; underlying = e.underlying
      ; lev = e.lev
      ; direct_equity =
          List.fold_left (fun a r -> a +. (r.shares *. r.row_price)) 0. (of_kind Direct)
      ; swaps = List.map amount (of_kind Swap)
      ; effective
      }
  | es -> Error es
;;

let ticker_of = function
  | Published (Gs f) -> f.gs_ticker
  | Published (Dx f) -> f.dx_ticker
  | Withdrawn w -> w.ticker
;;

(* The close a file reflects and the session it applies to. *)
let dx_dates c cal trade_date =
  match c.dating with
  | Dating_unresolved ->
    ( F3_pit.Unverified { claimed = trade_date; note = "Direxion TradeDate: D or D+1" }
    , cal.next_session trade_date )
  | Assume_trade_date_is_close -> As_of trade_date, cal.next_session trade_date
  | Assume_trade_date_is_next_session ->
    As_of (cal.previous_session trade_date), trade_date
;;

let translate c cal v =
  let ticker = ticker_of v.content in
  let fail es = Error (List.map (fun m -> v.id ^ "\t" ^ m) es) in
  match roster ticker with
  | None -> fail [ "unknown ticker " ^ ticker ]
  | Some e ->
    let build dating holdings aum =
      let record body =
        { F3_pit.id = v.id; subject = ticker; dating; known = v.received; body }
      in
      Ok (record holdings, record aum)
    in
    (match v.content, e.issuer with
     | Withdrawn w, _ -> build (As_of w.close) F3_pit.Retraction F3_pit.Retraction
     | Published (Gs f), Graniteshares ->
       (match gs_holdings e f with
        | Error es -> fail es
        | Ok h ->
          build
            (As_of f.file_date)
            (Value h)
            (Value (f.gs_shares_outstanding *. f.gs_nav)))
     | Published (Dx f), Direxion ->
       let dating, effective = dx_dates c cal f.trade_date in
       (match dx_holdings c e ~effective f with
        | Error es -> fail es
        | Ok h -> build dating (Value h) (Value (f.dx_shares_outstanding *. f.dx_nav)))
     | Published (Gs _), Direxion | Published (Dx _), Graniteshares ->
       fail [ "file format of the other issuer" ])
;;

let records c cal versions =
  let ok, errors = partition (translate c cal) versions in
  match List.concat errors with
  | [] -> Ok (List.map fst ok, List.map snd ok)
  | es -> Error (List.sort_uniq compare es)
;;

let nav_of v =
  match v.content with
  | Published (Gs f) -> Some f.gs_nav
  | Published (Dx f) -> Some f.dx_nav
  | Withdrawn _ -> None
;;

type dx_evidence =
  { target : float
  ; from_market_value : float
  ; from_shares_times_price : float
  }

let dx_evidence f =
  match roster f.dx_ticker with
  | None -> Error ("unknown ticker " ^ f.dx_ticker)
  | Some e when e.issuer <> Direxion -> Error (f.dx_ticker ^ " is not a Direxion fund")
  | Some e ->
    let read exposure =
      Result.map
        (fun (h : F3_pit.holdings) ->
           List.fold_left
             (fun a (s : F3_input.swap_amount) -> a +. s.amount)
             h.direct_equity
             h.swaps
           /. (f.dx_shares_outstanding *. f.dx_nav))
        (dx_holdings { exposure; dating = Dating_unresolved } e ~effective:f.trade_date f)
    in
    (match read Assume_market_value_is_notional, read Assume_shares_times_price with
     | Ok a, Ok b ->
       Ok { target = e.lev; from_market_value = a; from_shares_times_price = b }
     | Error es, _ | _, Error es -> Error (String.concat "; " es))
;;

type swap =
  { inception_notional : float
  ; unrealized : float
  }

let nport_line issuer s =
  let current = s.inception_notional +. s.unrealized in
  match (issuer : F3_reset.issuer) with
  | Graniteshares ->
    { F3_reset.val_usd = current
    ; notional = s.inception_notional
    ; unrealized = s.unrealized
    }
  | Direxion ->
    { F3_reset.val_usd = s.unrealized; notional = current; unrealized = s.unrealized }
;;

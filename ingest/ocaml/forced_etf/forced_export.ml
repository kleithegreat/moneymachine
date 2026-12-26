(* See forced_export.mli. *)

module D = Forced_decision
module P = Forced_power
module R = Nport_refs

let header =
  String.concat
    "\t"
    [ "event_id"
    ; "hypothesis"
    ; "issuer_key"
    ; "family_key"
    ; "sector"
    ; "batch_key"
    ; "known_at"
    ; "entry_date"
    ; "event_date"
    ; "hold_sessions"
    ; "size_over_volume_low"
    ; "size_over_volume_high"
    ; "ceiling_bp_low"
    ; "ceiling_bp_high"
    ; "fill_low"
    ; "fill_high"
    ; "cost_bp_low"
    ; "cost_bp_high"
    ; "executable"
    ; "synthetic"
    ]
;;

type context =
  { funds : R.funds
  ; securities : R.securities
  ; shares_out : R.shares_out
  ; actions : R.actions
  ; synthetic : bool
  ; lead : int
  }

let cost_bp = 19., 35.

let line c ~id ~issuer ~family ~sector ~batch ~known_at ~date ~size =
  let num = Printf.sprintf "%.6g" in
  let low, high =
    match size with
    | Some (l, h) -> num l, num h
    | None -> "?", "?"
  in
  String.concat
    "\t"
    [ id
    ; "24H"
    ; issuer
    ; Option.value ~default:"?" family
    ; Option.value ~default:"?" sector
    ; batch
    ; Thirteenf.iso_of_utc known_at
    ; D.entry_date ~lead:c.lead date
    ; date
    ; string_of_int c.lead
    ; low
    ; high
    ; "?"
    ; "?" (* A small order in the closing auction is assumed to fill. *)
    ; "1"
    ; "1"
    ; num (fst cost_bp)
    ; num (snd cost_bp)
    ; (if c.synthetic then "yes" else "?")
    ; (if c.synthetic then "yes" else "no")
    ]
;;

let family c ~at series =
  Option.map (fun (f : R.fund) -> f.family) (R.fund c.funds ~at series)
;;

let prospects c (a : P.assumptions) candidates =
  let tbl = Hashtbl.create 1024 in
  List.iter
    (fun (x : D.candidate) ->
       let k = x.trade_date, x.security in
       Hashtbl.replace tbl k (x :: Option.value ~default:[] (Hashtbl.find_opt tbl k)))
    candidates;
  (* One line per issuer and date: its class with the largest possible trade. *)
  let best = Hashtbl.create 1024 in
  Hashtbl.iter
    (fun (date, security) l ->
       let l =
         List.sort
           (fun (x : D.candidate) (y : D.candidate) ->
              compare (y.held, x.series) (x.held, y.series))
           l
       in
       let lead = List.hd l in
       let at = lead.decided_at in
       let info = R.security c.securities ~at security in
       let issuer =
         match info with
         | Some i -> i.issuer
         | None -> "security:" ^ security
       in
       let size =
         Option.map
           (fun out ->
              let add f = List.fold_left (fun s x -> s +. f x) 0. l in
              let part (x : D.candidate) = float x.held /. float out in
              ( add (fun x -> part x *. x.share_low /. float x.sessions) /. a.turnover_high
              , add (fun x -> part x *. x.share_high) /. a.turnover_low ))
           (P.outstanding
              c.shares_out
              ~actions:c.actions
              ~at
              ~on:date
              ~units_on:date
              security)
       in
       let row =
         line
           c
           ~id:(Printf.sprintf "24H-p-%s-%s" date security)
           ~issuer
           ~family:(family c ~at lead.series)
           ~sector:
             (match info with
              | Some { sector = "?"; _ } | None -> None
              | Some i -> Some i.sector)
           ~batch:(lead.series ^ "@" ^ date)
           ~known_at:(List.fold_left (fun m (x : D.candidate) -> max m x.known_at) 0 l)
           ~date
           ~size
       in
       let rank = Option.map snd size, security in
       match Hashtbl.find_opt best (date, issuer) with
       | Some (r, _) when r >= rank -> ()
       | _ -> Hashtbl.replace best (date, issuer) (rank, row))
    tbl;
  Hashtbl.fold (fun k (_, row) acc -> (k, row) :: acc) best []
  |> List.sort compare
  |> List.map snd
;;

let measured c a ~at (r : Forced_measure.report) =
  let public = Hashtbl.create 1024 in
  List.iter
    (fun (d : Forced_measure.difference) ->
       let k = d.trade_date, d.security in
       Hashtbl.replace
         public
         k
         (max d.both_public (Option.value ~default:0 (Hashtbl.find_opt public k))))
    r.differences;
  let t =
    P.events
      a
      ~securities:c.securities
      ~shares_out:c.shares_out
      ~actions:c.actions
      ~at
      r.differences
  in
  List.map
    (fun (e : P.event) ->
       line
         c
         ~id:(Printf.sprintf "24H-m-%s-%s" e.trade_date e.security)
         ~issuer:e.issuer
         ~family:(family c ~at e.lead_fund)
         ~sector:e.sector
         ~batch:(e.lead_fund ^ "@" ^ e.trade_date)
         ~known_at:(Hashtbl.find public (e.trade_date, e.security))
         ~date:e.trade_date
         ~size:(Some (e.size_low, e.size_high)))
    t.events
;;

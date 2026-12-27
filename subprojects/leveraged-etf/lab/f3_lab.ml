(* Synthetic F3 runs; see f3_lab.mli. *)

module M = F3_market
module O = F3_observe
module S = F3_select
module D = F3_diagnostics
module P = F3_power

type cell =
  { label : string
  ; market : M.params
  ; config : O.config
  }

type size =
  { seeds : int
  ; sessions : int
  }

type economics =
  { mean_structural : float
  ; mean_difference : float
  ; sd_when_different : float
  ; z_difference : float
  }

type result =
  { cell : cell
  ; summary : D.summary
  ; economics : economics
  }

let ok = function
  | Ok x -> x
  | Error m -> invalid_arg ("F3_lab: " ^ m)
;;

let contract
      ?(rule = S.Opposing_signs)
      ?(pairs = 2)
      ?(infeasible = S.Substitute)
      ?(abstention = S.Always_trade)
      ()
  =
  ok
    (S.contract
       ~name:
         (Printf.sprintf
            "%s/%d/%s/%s"
            (S.rule_code rule)
            pairs
            (S.infeasible_code infeasible)
            (S.abstention_code abstention))
       ~rule
       ~pairs
       ~infeasible
       ~abstention
       ~leg_usd:20_000.
       ~max_participation:None
       ~frozen:true)
;;

let base_contract = contract ()

let base_config =
  { O.conventions = M.matching_conventions M.concentrated.truth
  ; flow = O.Turnover_proxy
  ; adv_sessions = 20
  ; quote_max_age = 60
  ; execution_max_age = 120
  ; contract = base_contract
  }
;;

let exposure_errors = [ 0.003; 0.01; 0.05 ]
let cost_bp = 12.

let observe_world config w =
  List.map
    (fun session ->
       ok
         (O.observe
            config
            M.calendar
            ~session
            (M.archive_for w ~session ~adv_sessions:config.O.adv_sessions)))
    (M.scheduled w ~adv_sessions:config.O.adv_sessions)
;;

let pnl w (t : O.t) =
  match t.stage, t.scored with
  | Decided d, Some s ->
    let returns = M.outcome w ~session:t.session in
    let one = D.pnl_bp ~cost_bp d.contract s.markets ~returns in
    let structural = one d.positions.structural_positions in
    Some (structural, structural -. one d.positions.naive_positions, d.disagreement)
  | _ -> None
;;

let economics_of rows =
  let n = float_of_int (List.length rows) in
  let mean xs = List.fold_left ( +. ) 0. xs /. float_of_int (max 1 (List.length xs)) in
  let sd xs =
    let m = mean xs in
    sqrt (mean (List.map (fun x -> (x -. m) *. (x -. m)) xs))
  in
  let d = List.map (fun (_, d, _) -> d) rows in
  let differing =
    List.filter_map (fun (_, d, k) -> if k = S.Same_positions then None else Some d) rows
  in
  { mean_structural = mean (List.map (fun (s, _, _) -> s) rows)
  ; mean_difference = mean d
  ; sd_when_different = sd differing
  ; z_difference =
      (let s = sd d in
       if s > 0. then mean d /. s *. sqrt n else 0.)
  }
;;

let run size cell =
  let worlds =
    List.init size.seeds (fun k ->
      let w = M.build { cell.market with seed = k + 1; sessions = size.sessions } in
      w, observe_world cell.config w)
  in
  { cell
  ; summary = D.summarize ~exposure_errors (List.concat_map snd worlds)
  ; economics =
      economics_of (List.concat_map (fun (w, ts) -> List.filter_map (pnl w) ts) worlds)
  }
;;

let run_all ~jobs size cells =
  let cells = Array.of_list cells in
  let out = Array.make (Array.length cells) None in
  let next = Atomic.make 0 in
  let rec work () =
    let i = Atomic.fetch_and_add next 1 in
    if i < Array.length cells
    then (
      out.(i) <- Some (run size cells.(i));
      work ())
  in
  let others = List.init (max 0 (jobs - 1)) (fun _ -> Domain.spawn work) in
  work ();
  List.iter Domain.join others;
  List.map Option.get (Array.to_list out)
;;

(* {2 Tables} *)

type table =
  { title : string
  ; note : string
  ; cells : cell list
  }

let cell ?(market = M.concentrated) ?(config = base_config) label =
  { label; market; config }
;;

let flow_table =
  let sizes = [ "concentrated", M.concentrated; "equal", M.equal_sizes ] in
  { title = "A. Flow source and fund sizes"
  ; note =
      "Turnover is ETF dollar volume per session over net assets; no creation is real in \
       these worlds."
  ; cells =
      List.concat_map
        (fun (name, market) ->
           cell ~market ~config:{ base_config with flow = Zero_flow } (name ^ ", no flow")
           :: List.map
                (fun t ->
                   cell
                     ~market:(M.with_turnover t market)
                     (Printf.sprintf "%s, turnover %g%%" name (100. *. t)))
                [ 0.02; 0.05; 0.15; 0.40 ])
        sizes
  }
;;

let contract_table =
  let borrow = { M.concentrated with hazards = { M.no_hazards with no_borrow = 0.1 } } in
  let with_contract c = { base_config with contract = c } in
  let row ?market c = cell ?market ~config:(with_contract c) c.S.name in
  { title =
      "B. Contract conventions (concentrated, turnover 15%, 10% chance of no borrow per \
       stock)"
  ; note = "name = rule / pairs / ineligible leg / abstention"
  ; cells =
      List.concat_map
        (fun rule ->
           List.map (fun pairs -> row ~market:borrow (contract ~rule ~pairs ())) [ 1; 2 ])
        [ S.Opposing_signs; S.Rank_extremes ]
      @ [ row ~market:borrow (contract ~infeasible:Stand_aside ())
        ; row ~market:borrow (contract ~abstention:Flat_unless_robust ())
        ; cell
            ~market:borrow
            ~config:
              { (with_contract (contract ~abstention:Flat_unless_robust ())) with
                flow = Zero_flow
              }
            "no flow, opposing_signs/2/substitute/flat_unless_robust"
        ]
  }
;;

let share_table =
  { title = "C. Share of the proxy used (concentrated, turnover 15%)"
  ; note = "The proxy counts all premium-signed turnover as creations; a share scales it."
  ; cells =
      List.map
        (fun x ->
           cell
             ~config:{ base_config with flow = Scaled_proxy x }
             (Printf.sprintf "share %g" x))
        [ 1.; 0.5; 0.25; 0.1; 0. ]
  }
;;

let missing_table =
  let bad r =
    { M.concentrated with
      hazards = { M.no_hazards with late = r /. 2.; missing = r /. 2. }
    }
  in
  { title = "D. Late or missing files (chance per file per session)"
  ; note =
      "The universe is frozen, so one missing fund of fifteen refuses the session. The \
       last two rows leave both Direxion questions open, and read a fair-value file as \
       notional."
  ; cells =
      List.map
        (fun r -> cell ~market:(bad r) (Printf.sprintf "%g%% per file" (100. *. r)))
        [ 0.; 0.001; 0.01; 0.05 ]
      @ [ cell
            ~config:{ base_config with conventions = F3_issuer.unresolved }
            "open Direxion fields"
        ; cell
            ~market:
              { M.concentrated with
                truth = { M.concentrated.truth with market_value_is_notional = false }
              }
            "fair value read as notional"
        ]
  }
;;

let economics_table =
  let world creation_fidelity impact =
    { M.concentrated with creation_fidelity; impact }
  in
  { title = "E. Planted price impact (concentrated, turnover 15%, 12 bp per pair)"
  ; note =
      "impact = return per unit of true remaining reset over ADV; real = share of the \
       proxy that becomes creations. P&L in bp of one leg."
  ; cells =
      List.map
        (fun (f, i) -> cell ~market:(world f i) (Printf.sprintf "real %g, impact %g" f i))
        [ 0., 0.; 1., 0.; 0., 0.5; 0.5, 0.5; 1., 0.5; 0., 2.; 1., 2. ]
  }
;;

let box_table =
  let louder k p =
    { p with
      M.stocks = List.map (fun (s : M.stock) -> { s with vol = s.vol *. k }) p.M.stocks
    }
  in
  let one = { base_config with contract = contract ~pairs:1 () } in
  let one_way t p =
    M.with_turnover t { p with M.imbalance = 1.; premium_persistence = 1. }
  in
  { title = "F. What survives the 1% flow box (concentrated)"
  ; note =
      "one-way = every ETF trade of a session on the same side of NAV, the most the \
       proxy can show at that turnover."
  ; cells =
      List.concat_map
        (fun (name, config) ->
           List.map
             (fun (label, market) -> cell ~market ~config (name ^ ", " ^ label))
             [ "volatility x1", M.concentrated
             ; "volatility x3", louder 3. M.concentrated
             ; "one-way 40%", one_way 0.4 M.concentrated
             ; "one-way 100%", one_way 1. M.concentrated
             ; "one-way 200%", one_way 2. M.concentrated
             ])
        [ "1 pair", one; "2 pairs", base_config ]
  }
;;

let tables =
  [ flow_table; contract_table; share_table; missing_table; economics_table; box_table ]
;;

(* {2 Rendering} *)

let pct num den =
  if den = 0
  then "-"
  else Printf.sprintf "%.1f%%" (100. *. float_of_int num /. float_of_int den)
;;

let columns =
  [ "scheduled"
  ; "checked"
  ; "decided"
  ; "q_rank"
  ; "q_sign"
  ; "q_trade"
  ; "abstained"
  ; "robust"
  ; "robust book"
  ; "pairs"
  ; "rank only"
  ; "reach>1%"
  ; "flow/A p50"
  ]
;;

let values r =
  let s = r.summary in
  [ string_of_int s.scheduled
  ; string_of_int s.checked
  ; string_of_int s.decided
  ; pct s.q_rank.num s.q_rank.den
  ; pct s.q_sign.num s.q_sign.den
  ; pct s.executable s.scheduled
  ; pct s.abstained s.scheduled
  ; pct s.robust s.scheduled
  ; pct s.robust_books s.decided
  ; pct s.pairs_differing s.pairs_scheduled
  ; pct s.reversed_same_positions s.decided
  ; string_of_int s.reach_above_shock
  ; (match s.flow_over_assets with
     | [] -> "-"
     | xs -> Printf.sprintf "%.2f%%" (100. *. D.quantile xs 0.5))
  ]
;;

let align rows =
  let width c =
    List.fold_left (fun a row -> max a (String.length (List.nth row c))) 0 rows
  in
  let n = List.length (List.hd rows) in
  let widths = List.init n width in
  List.map
    (fun row ->
       String.concat
         "  "
         (List.mapi
            (fun c v ->
               let w = List.nth widths c in
               let pad = String.make (w - String.length v) ' ' in
               if c = 0 then v ^ pad else pad ^ v)
            row))
    rows
;;

let render t results =
  let body =
    align (("cell" :: columns) :: List.map (fun r -> r.cell.label :: values r) results)
  in
  let extra =
    if t.title = contract_table.title
    then
      List.map
        (fun r ->
           Printf.sprintf
             "  %s: %s"
             r.cell.label
             (String.concat
                ", "
                (List.map (fun (k, n) -> Printf.sprintf "%s %d" k n) r.summary.kinds)))
        results
    else if t.title = economics_table.title
    then
      align
        ([ "cell"; "structural"; "difference"; "sd if different"; "z" ]
         :: List.map
              (fun r ->
                 let e = r.economics in
                 r.cell.label
                 :: List.map
                      (Printf.sprintf "%.2f")
                      [ e.mean_structural
                      ; e.mean_difference
                      ; e.sd_when_different
                      ; e.z_difference
                      ])
              results)
    else if t.title = flow_table.title
    then
      align
        ((("cell"
           :: List.map
                (fun e -> Printf.sprintf "book fixed, beta err %g" e)
                exposure_errors)
          @ List.map (fun e -> Printf.sprintf "robust + err %g" e) exposure_errors)
         :: List.map
              (fun r ->
                 let s = r.summary in
                 (r.cell.label
                  :: List.map (fun (_, n) -> pct n s.decided) s.fixed_by_exposure)
                 @ List.map (fun (_, n) -> pct n s.scheduled) s.robust_with_exposure)
              results)
    else []
  in
  ((t.title :: ("  " ^ t.note) :: "" :: body) @ if extra = [] then [] else "" :: extra)
  @ [ "" ]
;;

let result_to_json r =
  let e = r.economics in
  `Assoc
    [ "label", `String r.cell.label
    ; "synthetic", `Bool true
    ; "contract", `String r.cell.config.contract.name
    ; "flow", `String (O.flow_code r.cell.config.flow)
    ; "conventions", `String (F3_issuer.conventions_to_string r.cell.config.conventions)
    ; "adv_sessions", `Int r.cell.config.adv_sessions
    ; "summary", D.to_json r.summary
    ; ( "economics_bp"
      , `Assoc
          [ "cost_per_pair", `Float cost_bp
          ; "mean_structural", `Float e.mean_structural
          ; "mean_difference", `Float e.mean_difference
          ; "sd_when_different", `Float e.sd_when_different
          ; "z_difference", `Float e.z_difference
          ] )
    ]
;;

let power_report () =
  let sigma = 40. in
  let qs = [ 0.08; 0.10; 0.15; 0.25; 0.50; 1. ] in
  let n_effs = [ 35.; 69.; 70.; 138. ] in
  let mde n_eff q =
    match P.conditional_mde ~n_eff ~q ~sigma with
    | None -> "none"
    | Some m -> Printf.sprintf "%.0f" m
  in
  let threshold = F3_reset.q_min 138. in
  let collection =
    { P.checked_share = 1.
    ; units_per_session = 1.
    ; design_effect = 1.
    ; unchecked = Excluded
    }
  in
  let q_label q = Printf.sprintf "q %g%%" (100. *. q) in
  let sessions180 = P.sessions_in_days 180. in
  List.concat
    [ [ "P1. Smallest mean difference (bp of one leg) on the sessions that differ"
      ; "  40 bp standard deviation there (the registration's planning value); N_eff \
         supplied, not measured"
      ; ""
      ]
    ; align
        (("N_eff" :: List.map q_label qs)
         :: List.map (fun n -> Printf.sprintf "%.0f" n :: List.map (mde n) qs) n_effs)
    ; [ ""
      ; "P2. Scheduled sessions needed for a true mean difference, one independent \
         observation per session"
      ; "  40 bp standard deviation when different; every input checked"
      ; ""
      ]
    ; align
        (("mean bp" :: List.map q_label qs)
         :: List.map
              (fun mean ->
                 Printf.sprintf "%.0f" mean
                 :: List.map
                      (fun q ->
                         Printf.sprintf
                           "%.0f"
                           (P.sessions_needed collection ~q ~mean ~sigma))
                      qs)
              [ 10.; 20.; 40.; 80. ])
    ; [ ""
      ; Printf.sprintf
          "P3. Best-case frequency ceiling after 180 calendar days (%.0f sessions)"
          sessions180
      ; "  units = observations per session, D = observations per effective observation"
      ; ""
      ]
    ; align
        ([ "units, D"; "N_eff"; "q needed" ]
         :: List.map
              (fun (units_per_session, design_effect) ->
                 let c = { collection with units_per_session; design_effect } in
                 [ Printf.sprintf "%g, %g" units_per_session design_effect
                 ; Printf.sprintf
                     "%.0f"
                     (sessions180 *. units_per_session /. design_effect)
                 ; Printf.sprintf "%.2f%%" (100. *. P.q_min_after c ~sessions:sessions180)
                 ])
              [ 1., 1.; 1., 1.5; 1., 2.; 2., 1.; 2., 2.; 2., 4. ])
    ; [ ""
      ; Printf.sprintf
          "P4. The registered frequency screen: at least %.2f%% of 30 sessions (%d of 30)"
          (100. *. threshold)
          (P.count_reaching ~n:30 ~threshold)
      ; ""
      ]
    ; align
        (("true q"
          :: List.map
               (fun q -> Printf.sprintf "%g%%" (100. *. q))
               [ 0.02; 0.05; 0.0777; 0.1; 0.15; 0.25 ])
         :: [ "passes"
              :: List.map
                   (fun q ->
                      Printf.sprintf
                        "%.0f%%"
                        (100. *. P.pass_probability ~n:30 ~threshold ~q))
                   [ 0.02; 0.05; 0.0777; 0.1; 0.15; 0.25 ]
            ])
    ; [ Printf.sprintf
          "  %d straight agreeing sessions reject a true frequency of %.2f%% at 5%%."
          (P.agreeing_run_to_reject ~threshold ~level:0.05)
          (100. *. threshold)
      ; ""
      ]
    ]
;;

let session_report ~seed ~index =
  let w = M.build { M.concentrated with seed; sessions = M.max_sessions } in
  match List.nth_opt (M.scheduled w ~adv_sessions:base_config.adv_sessions) index with
  | None -> Error "no such scheduled session"
  | Some session ->
    Ok
      (("synthetic\tseed "
        ^ string_of_int seed
        ^ "\t"
        ^ F3_issuer.conventions_to_string base_config.conventions)
       :: O.to_tsv
            (ok
               (O.observe
                  base_config
                  M.calendar
                  ~session
                  (M.archive_for w ~session ~adv_sessions:base_config.adv_sessions))))
;;

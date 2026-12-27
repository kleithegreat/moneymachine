module Qt = Ibit_quotes
module I = Ibit_infer
module V = Ibit_verdict
module Sp = Ibit_support
module Mf = Ibit_manifest
module H = Hl_flow_shock

type arm =
  | S
  | B0
  | B1
  | R
  | Sell

let arm_name = function
  | S -> "S"
  | B0 -> "B0"
  | B1 -> "B1"
  | R -> "R"
  | Sell -> "sell"
;;

type expected =
  | Expect_hold
  | Expect_kill
  | Expect_inconclusive
  | Expect_pass

let expected_name = function
  | Expect_hold -> "HOLD"
  | Expect_kill -> "ARCHIVE KILL"
  | Expect_inconclusive -> "INCONCLUSIVE HOLD"
  | Expect_pass -> "ARCHIVE PASS"
;;

type source =
  | Planted_ready
  | Handoff_empty_day

type ramp =
  | Over_holding
  | Within of int

type scenario =
  { name : string
  ; planted : string
  ; expected : expected
  ; keep_every : int option
  ; gross_bp : arm -> float
  ; noise_bp : arm -> float
  ; ramp : ramp
  ; best_week_bp : float
  ; quote_delay_ms : int
  ; drop_exit_every : int option
  ; source : source
  ; rights_resolved : bool
  ; mutate_after_freeze : bool
  }

(* ---- Policy comparison --- *)

let policy_difference days =
  let value = Option.value ~default:(Some 0.) in
  let ds = List.map (fun (s, c) -> value s, value c) days in
  if ds = [] || List.exists (fun (s, c) -> s = None || c = None) ds
  then None
  else (
    let total =
      List.fold_left (fun t (s, c) -> t +. Option.get s -. Option.get c) 0. ds
    in
    Some (total /. float_of_int (2 * List.length ds)))
;;

(* ---- Calendar ------------------------------------------------------------- *)

let day_ms = 86_400_000
let hour_ms = 3_600_000

(* Every session is in EDT (the archival interval ends before 2026-11-01's change), so
   ET = UTC - 4 h and an ET session's UTC date is its ET date. *)
let et day h m s = (day * day_ms) + ((h + 4) * hour_ms) + (m * 60_000) + (s * 1000)

let sessions keep_every =
  let first = H.days_of_civil 2026 4 6
  and last = H.days_of_civil 2026 10 30 in
  let rec go d k acc =
    if d > last
    then List.rev acc
    else (
      let dow =
        (d + 3) mod 7
        (* 0 = Monday; 1970-01-01 was a Thursday *)
      in
      if dow >= 5
      then go (d + 1) k acc
      else (
        let keep =
          match keep_every with
          | None -> dow <> 2
          | Some n -> k mod n = 0
        in
        go (d + 1) (k + 1) (if keep then d :: acc else acc)))
  in
  go first 0 []
;;

let era_of day =
  match Sp.era_of_date day with
  | Some Ibit_admit.Fast -> I.Fast
  | Some Ibit_admit.Slow -> I.Slow
  | None -> invalid_arg "rehearsal session outside the archival interval"
;;

let best_week = I.week_of_day (H.days_of_civil 2026 8 10)

(* ---- Deterministic noise -------------------------------------------------- *)

(* An approximately standard normal draw (sum of twelve uniforms) from SHA-256 of a fixed
   label: identical on every platform, and the same across scenarios. *)
let normal label =
  let h =
    Digestif.SHA256.(to_raw_string (digest_string ("mm-ibit-rehearsal|" ^ label)))
  in
  let s = ref 0. in
  for i = 0 to 11 do
    let v = (Char.code h.[2 * i] lsl 8) lor Char.code h.[(2 * i) + 1] in
    s := !s +. ((float v +. 0.5) /. 65536.)
  done;
  !s -. 6.
;;

(* ---- Design --------------------------------------------------------------- *)

type session =
  { day : int
  ; era : I.era
  ; week : int
  ; k : int (** index within its era; [k] and [k + half] are antithetic partners *)
  ; partner : int (** [k mod half]: shared by both partners *)
  ; has_r : bool
  ; j : bool (** strict source-quality indicator, planted on slow-era pairs *)
  }

(* Antithetic partners share R matching, J and control values, so every subset the
   endpoints use keeps planted means exact up to price rounding. *)
let design days =
  let by_era e = List.filter (fun d -> era_of d = e) days in
  List.concat_map
    (fun e ->
       let ds = by_era e in
       let half = List.length ds / 2 in
       List.mapi
         (fun k day ->
            let partner = if half = 0 then k else k mod half in
            { day
            ; era = e
            ; week = I.week_of_day day
            ; k
            ; partner
            ; has_r = partner mod 7 <> 6
            ; j = e = I.Slow && partner mod 2 = 0
            })
         ds)
    [ I.Fast; I.Slow ]
  |> List.sort (fun a b -> compare a.day b.day)
;;

let sign_of s n =
  let half = n / 2 in
  if s.k < half then 1. else if s.k < 2 * half then -1. else 0.
;;

(* ET decision times inside the AM block (and PM for the wrong-sign arm). Distinct
   second offsets keep every mark at least 2.5 s from any other mark. *)
let decision s = function
  | S -> et s.day 10 0 7
  | B0 -> et s.day 10 20 17
  | B1 -> et s.day 10 40 27
  | R -> et s.day 11 0 37
  | Sell -> et s.day 13 0 47
;;

let primary_lat = Qt.primary_latency_ms
let primary_hor = Qt.primary_horizon_ms

(* Clock-placebo pool: AM-block timestamps on a 10-minute grid whose primary holding does
   not overlap the S holding and ends inside the block. *)
let pool s =
  let t_s = decision s S in
  let s_lo = t_s + primary_lat
  and s_hi = t_s + primary_lat + primary_hor in
  let block_end = et s.day 12 40 0 in
  let rec go p acc =
    let lo = p + primary_lat
    and hi = p + primary_lat + primary_hor in
    if hi >= block_end
    then List.rev acc
    else go (p + 600_000) (if hi < s_lo || lo > s_hi then p :: acc else acc)
  in
  go (et s.day 9 35 57) []
;;

type event =
  { arm : arm
  ; ses : session
  ; t : int
  ; g : float (** planted move in bp, noise included *)
  }

let events sc ses =
  let counts =
    List.map
      (fun e -> e, List.length (List.filter (fun s -> s.era = e) ses))
      [ I.Fast; I.Slow ]
  in
  let move arm s =
    let n = List.assoc s.era counts in
    let z =
      normal
        (Printf.sprintf
           "%s|%s|%d"
           (arm_name arm)
           I.(
             match s.era with
             | Fast -> "fast"
             | Slow -> "slow")
           s.partner)
    in
    let extra =
      if arm = S && s.era = I.Slow && s.week = best_week then sc.best_week_bp else 0.
    in
    sc.gross_bp arm +. (sc.noise_bp arm *. sign_of s n *. z) +. extra
  in
  List.concat_map
    (fun s ->
       List.filter_map
         (fun arm ->
            if arm = R && not s.has_r
            then None
            else Some { arm; ses = s; t = decision s arm; g = move arm s })
         [ S; B0; B1; R; Sell ])
    ses
;;

(* Raw control differences X_S - X_R for the structural regression: antithetic, so the
   intercept equals the mean pair difference. *)
let dx s n =
  let c i =
    sign_of s n
    *. normal (Printf.sprintf "dx%d|%d|%d" i (if s.era = I.Fast then 0 else 1) s.partner)
  in
  [| 0.3 *. c 1; 0.2 *. c 2 |]
;;

(* ---- Price path and quote feed --------------------------------------------- *)

let ramp_of sc e =
  match sc.ramp with
  | Over_holding -> e.t + primary_lat, e.t + primary_lat + primary_hor
  | Within ms -> e.t, e.t + ms
;;

(* Log-mid path of one session: the sum of every event's planted move, each laid out by its
   ramp; $50.00 at the open. *)
let mid_micros sc evs x =
  let l =
    List.fold_left
      (fun acc e ->
         let lo, hi = ramp_of sc e in
         let f =
           if x <= lo
           then 0.
           else if x >= hi
           then 1.
           else float (x - lo) /. float (hi - lo)
         in
         acc +. (e.g *. f /. 10_000.))
      0.
      evs
  in
  Float.to_int (Float.round (50_000_000. *. exp l))
;;

let price m =
  Ibit_cost.price_of_string (Printf.sprintf "%d.%06d" (m / 1_000_000) (m mod 1_000_000))
;;

let quote_at m =
  match price (m - 5_000), price (m + 5_000) with
  | Ok bid, Ok ask ->
    Qt.Quote { bid; ask; bid_size = Some 500; ask_size = Some 500; executable = true }
  | _ -> invalid_arg "rehearsal price out of range"
;;

(* One quote 200 ms before every mark a label or placebo will read. *)
let feed sc evs ses =
  let by_day = Hashtbl.create 256 in
  List.iter (fun e -> Hashtbl.add by_day e.ses.day e) evs;
  let marks =
    List.concat_map
      (fun s ->
         let mine = Hashtbl.find_all by_day s.day in
         let ladder =
           List.concat_map
             (fun e ->
                let dropped =
                  match sc.drop_exit_every with
                  | Some n -> e.arm = S && s.k mod n = n - 1
                  | None -> false
                in
                List.concat_map
                  (fun lat ->
                     List.concat_map
                       (fun hor ->
                          let entry = e.t + lat
                          and exit = e.t + lat + hor in
                          if dropped && hor = primary_hor
                          then [ entry ]
                          else [ entry; exit ])
                       Qt.horizons_ms)
                  Qt.latency_ladder_ms)
             mine
         in
         let placebo =
           List.concat_map
             (fun p -> [ p + primary_lat; p + primary_lat + primary_hor ])
             (pool s)
         in
         List.map (fun x -> x - 200, mine) (ladder @ placebo))
      ses
  in
  let marks = List.sort_uniq (fun (a, _) (b, _) -> compare a b) marks in
  List.mapi
    (fun seq (x, mine) ->
       { Qt.seq
       ; event_ms = x
       ; avail_ms = Some (x + sc.quote_delay_ms)
       ; kind = quote_at (mid_micros sc mine x)
       })
    marks
;;

(* ---- Manifest --------------------------------------------------------------- *)

let code = { Mf.rev = String.make 40 '1'; target = ".#mmpods"; dirty = false }

let manifest sc ses evs =
  let i = Mf.int_cell in
  let rows arm = List.filter (fun e -> e.arm = arm) evs in
  let calendar =
    List.map
      (fun s ->
         [ i s.day
         ; (if s.era = I.Fast then "fast" else "slow")
         ; i s.week
         ; (if s.j then "J" else "-")
         ])
      ses
  in
  let ev_rows arm = List.map (fun e -> [ arm_name arm; i e.ses.day; i e.t ]) (rows arm) in
  let n_of e = List.length (List.filter (fun s -> s.era = e) ses) in
  let design =
    List.filter_map
      (fun s ->
         if s.has_r
         then (
           let d = dx s (n_of s.era) in
           Some [ i s.day; Printf.sprintf "%h" d.(0); Printf.sprintf "%h" d.(1) ])
         else None)
      ses
  in
  let text =
    String.concat
      "\n"
      (List.map (fun r -> String.concat "," r) (calendar @ ev_rows S @ design))
  in
  let first = List.fold_left (fun a e -> min a e.t) max_int evs
  and last = List.fold_left (fun a e -> max a e.t) 0 evs in
  let input =
    { Mf.path = "synthetic/" ^ sc.name ^ ".design"
    ; sha256 = Digestif.SHA256.(to_hex (digest_string text))
    ; bytes = String.length text
    ; license = "synthetic-rehearsal"
    ; first_ms = first
    ; last_ms = last + primary_lat + primary_hor
    }
  in
  Mf.make
    code
    [ input ]
    [ ( Mf.Config
      , [ [ "primary_latency_ms"; i primary_lat ]
        ; [ "primary_horizon_ms"; i primary_hor ]
        ; [ "pool_grid_ms"; "600000" ]
        ; [ "seed"; I.parent_seed ]
        ] )
    ; Mf.Calendar, calendar
    ; Mf.Events, ev_rows S @ ev_rows Sell
    ; Mf.Policies, ev_rows B0 @ ev_rows B1
    ; Mf.Matches, ev_rows R
    ; Mf.Exclusions, []
    ; Mf.Design, design
    ]
;;

(* ---- Source stage from a real handoff run ----------------------------------- *)

let handoff_stage =
  lazy
    (let day = H.days_of_civil 2026 6 10 in
     let files =
       List.concat_map
         (fun kind -> List.init 24 (fun hour -> { Ibit_replay.kind; date = day; hour }))
         [ Ibit_replay.Fills; Ibit_replay.Books ]
     in
     let options =
       { Ibit_handoff.coin = "BTC"
       ; lag_ms = 0
       ; documented = []
       ; reuse = []
       ; candidates = [ day ]
       ; code
       ; license = "synthetic-rehearsal"
       }
     in
     match Ibit_handoff.run options { files; read = (fun _ -> "") } with
     | Ok o -> Ok o.stage
     | Error e -> Error (Ibit_handoff.error_name e))
;;

(* ---- Findings --------------------------------------------------------------- *)

let finding tier name outcome detail = { V.tier; name; outcome; detail }

let of_status tier name = function
  | I.Met -> finding tier name V.Pass "met"
  | I.Not_met r -> finding tier name V.Fail (String.concat "; " r)
  | I.Unmeasurable r -> finding tier name V.Unmeasurable (String.concat "; " r)
;;

let positive tier name what = function
  | None -> finding tier name V.Unmeasurable (what ^ ": no complete observations")
  | Some m when not (Float.is_finite m) ->
    finding tier name V.Unmeasurable (what ^ ": non-finite")
  | Some m ->
    finding
      tier
      name
      (if m > 0. then V.Pass else V.Fail)
      (Printf.sprintf "%s %.4f bp" what m)
;;

let mean = function
  | [] -> None
  | xs -> Some (List.fold_left ( +. ) 0. xs /. float (List.length xs))
;;

let fq = Q.to_float

type result =
  { scenario : scenario
  ; decision : V.decision
  ; matches : bool
  ; economics_diagnostic : V.finding list
  ; proxy_net_s : float option
  }

let kind_matches e (v : V.verdict) =
  match e, v with
  | Expect_hold, V.Hold _
  | Expect_kill, V.Archive_kill _
  | Expect_inconclusive, V.Inconclusive_hold _
  | Expect_pass, V.Archive_pass -> true
  | _ -> false
;;

let run ?(reps = I.replications) sc =
  let ses = design (sessions sc.keep_every) in
  let n_of e = List.length (List.filter (fun s -> s.era = e) ses) in
  let evs = events sc ses in
  let frozen = Result.map Mf.freeze (manifest sc ses evs) in
  (* The design actually labelled: identical unless the scenario moves an S decision after
     the freeze, as a target-dependent edit would. *)
  let evs =
    if sc.mutate_after_freeze
    then (
      let moved = ref false in
      List.map
        (fun e ->
           if e.arm = S && not !moved
           then (
             moved := true;
             { e with t = e.t + 60_000 })
           else e)
        evs)
    else evs
  in
  let fd = Qt.feed (feed sc evs ses) in
  let label clock ~lat ~hor e =
    match fd with
    | Error es -> Error (String.concat ", " (List.map Qt.feed_error_name es))
    | Ok f ->
      Qt.label
        clock
        f
        ~additions:[]
        { decision_ms = e.t; latency_ms = lat; horizon_ms = hor }
      |> Result.map_error Qt.label_error_name
  in
  let labels = Hashtbl.create 4096 in
  let lab ?(clock = Qt.Receipt_causal) ~lat ~hor e =
    let key = clock, e.arm, e.t, lat, hor in
    match Hashtbl.find_opt labels key with
    | Some l -> l
    | None ->
      let l = label clock ~lat ~hor e in
      Hashtbl.add labels key l;
      l
  in
  let arm a = List.filter (fun e -> e.arm = a) evs in
  let on_day a s = List.find_opt (fun e -> e.arm = a && e.ses.day = s.day) evs in
  let net ?clock ~lat e =
    match lab ?clock ~lat ~hor:primary_hor e with
    | Ok (Qt.Complete c) -> Some (fq c.primary.net)
    | _ -> None
  in
  let obs s z = { I.z; day = s.day; week = s.week; era = s.era } in
  (* Complete paired observations at a latency: S alone, or S minus a control. *)
  let ys ~lat = List.filter_map (fun e -> Option.map (obs e.ses) (net ~lat e)) (arm S) in
  let paired ~lat c ?(keep = fun _ -> true) () =
    List.filter_map
      (fun s ->
         if not (keep s)
         then None
         else (
           match on_day S s, on_day c s with
           | Some e, Some x ->
             (match net ~lat e, net ~lat x with
              | Some a, Some b -> Some (obs s (a -. b))
              | _ -> None)
           | _ -> None))
      ses
  in
  let zs os = List.map (fun (o : I.obs) -> o.z) os in
  let y_s = ys ~lat:primary_lat in
  let d0 = paired ~lat:primary_lat B0 ()
  and d1 = paired ~lat:primary_lat B1 ()
  and dr = paired ~lat:primary_lat R () in
  let sells =
    List.filter_map (fun e -> Option.map (obs e.ses) (net ~lat:primary_lat e)) (arm Sell)
  in
  let pairs =
    List.filter_map
      (fun s ->
         match on_day S s, on_day R s with
         | Some e, Some x ->
           (match net ~lat:primary_lat e, net ~lat:primary_lat x with
            | Some a, Some b ->
              Some
                { I.d = a -. b
                ; dx = dx s (n_of s.era)
                ; pday = s.day
                ; pweek = s.week
                ; pera = s.era
                }
            | _ -> None)
         | _ -> None)
      ses
  in
  let inference os =
    match I.mean_inference os with
    | Ok m -> Ok m
    | Error f -> Error (I.failure_to_string f)
  in
  let regression =
    lazy (Result.map_error I.failure_to_string (I.structural_regression pairs))
  in
  let placebos =
    lazy
      (match I.week_sign_flip ~reps pairs, I.wild_bootstrap ~reps pairs with
       | Ok sf, Ok w -> Ok (sf, w)
       | Error f, _ | _, Error f -> Error (I.failure_to_string f))
  in
  let machinery =
    lazy
      (let source =
         match sc.source with
         | Planted_ready ->
           finding
             V.Machinery
             "source_stage"
             V.Pass
             "planted: the fixture starts after the source stage"
         | Handoff_empty_day ->
           (match Lazy.force handoff_stage with
            | Ok Ibit_handoff.Ready_for_target_join ->
              finding V.Machinery "source_stage" V.Pass "handoff ready"
            | Ok (Ibit_handoff.Hold hs) ->
              finding
                V.Machinery
                "source_stage"
                V.Fail
                ("handoff HOLD: "
                 ^ String.concat ", " (List.map Ibit_handoff.hold_name hs))
            | Error e ->
              finding V.Machinery "source_stage" V.Unmeasurable ("handoff error: " ^ e))
       in
       let rights =
         if sc.rights_resolved
         then finding V.Machinery "rights" V.Pass "synthetic-rehearsal tag recorded"
         else finding V.Machinery "rights" V.Fail "target-data rights unresolved"
       in
       let freeze =
         match frozen, manifest sc ses evs with
         | Ok fz, Ok now ->
           (match Mf.verify fz now with
            | Ok () ->
              finding V.Machinery "freeze" V.Pass ("verified " ^ Mf.frozen_digest fz)
            | Error ks ->
              finding
                V.Machinery
                "freeze"
                V.Fail
                ("changed after freeze: " ^ String.concat ", " (List.map Mf.kind_name ks)))
         | Error es, _ | _, Error es ->
           finding
             V.Machinery
             "freeze"
             V.Unmeasurable
             (String.concat ", " (List.map Mf.error_name es))
       in
       let clock = finding V.Machinery "target_clock" V.Pass "receipt-causal marks" in
       let ladder =
         List.concat_map
           (fun e ->
              List.map
                (fun lat -> e, lat, lab ~lat ~hor:primary_hor e)
                Qt.latency_ladder_ms)
           evs
       in
       let errors =
         List.filter_map
           (fun (_, _, l) -> Result.fold ~ok:(fun _ -> None) ~error:Option.some l)
           ladder
       in
       let coverage =
         if errors <> []
         then
           finding
             V.Machinery
             "coverage"
             V.Unmeasurable
             (Printf.sprintf
                "%d label errors, first: %s"
                (List.length errors)
                (List.hd errors))
         else (
           let comparison = function
             | S -> "net"
             | B0 -> "S-B0"
             | B1 -> "S-B1"
             | R -> "S-R"
             | Sell -> "buy-sell"
           in
           let cells =
             List.concat_map
               (fun a ->
                  List.concat_map
                    (fun lat ->
                       List.map
                         (fun era ->
                            let mine =
                              List.filter
                                (fun (e, l, _) -> e.arm = a && l = lat && e.ses.era = era)
                                ladder
                            in
                            { I.arm = arm_name a
                            ; comparison = comparison a
                            ; latency_ms = lat
                            ; cell_era = era
                            ; eligible = List.length mine
                            ; complete =
                                List.length
                                  (List.filter
                                     (fun (_, _, l) ->
                                        match l with
                                        | Ok (Qt.Complete _) -> true
                                        | _ -> false)
                                     mine)
                            })
                         [ I.Fast; I.Slow ])
                    Qt.latency_ladder_ms)
               [ S; B0; B1; R; Sell ]
           in
           of_status V.Machinery "coverage" (I.coverage_gate cells))
       in
       let open_exits =
         let n =
           List.length
             (List.filter
                (fun (_, _, l) ->
                   match l with
                   | Ok (Qt.Unresolved_exit _) -> true
                   | _ -> false)
                ladder)
         in
         finding
           V.Machinery
           "open_exits"
           (if n = 0 then V.Pass else V.Fail)
           (Printf.sprintf "%d unresolved exits" n)
       in
       let unavailable =
         List.length
           (List.filter
              (fun s ->
                 not
                   (List.exists
                      (fun p ->
                         match
                           lab
                             ~lat:primary_lat
                             ~hor:primary_hor
                             { arm = S; ses = s; t = p; g = 0. }
                         with
                         | Ok (Qt.Complete _) -> true
                         | _ -> false)
                      (pool s)))
              ses)
       in
       let pool_f =
         finding
           V.Machinery
           "clock_pool"
           (if unavailable * 20 <= List.length ses then V.Pass else V.Fail)
           (Printf.sprintf
              "%d of %d S events lack a matched pool"
              unavailable
              (List.length ses))
       in
       [ source; rights; freeze; clock; coverage; open_exits; pool_f ])
  in
  let support =
    lazy
      (let slow = List.filter (fun s -> s.era = I.Slow) ses in
       let measurement =
         { Sp.accepted_triggers = 2 * List.length slow
         ; timely_fresh = List.length slow + 1
         ; admitted = List.length slow
         ; admitted_j = List.length (List.filter (fun s -> s.j) slow)
         }
       in
       let sp_events =
         List.mapi
           (fun i s ->
              { Sp.eid = i
              ; date = s.day
              ; b0 = Option.is_some (on_day B0 s)
              ; b1 = Option.is_some (on_day B1 s)
              ; r = s.has_r
              })
           ses
       in
       let source =
         match (Sp.assess measurement sp_events).verdict with
         | Sp.Support_adequate -> finding V.Support "source_support" V.Pass "adequate"
         | Sp.Hold hs ->
           finding
             V.Support
             "source_support"
             V.Fail
             (String.concat ", " (List.map Sp.hold_name hs))
       in
       let gate ~structural name os =
         match inference os with
         | Ok m -> of_status V.Support name (I.support_gate ~structural name m)
         | Error e -> finding V.Support name V.Unmeasurable e
       in
       let design =
         match Lazy.force regression with
         | Ok r -> of_status V.Support "design_rank" (I.design_gate r.design)
         | Error e -> finding V.Support "design_rank" V.Unmeasurable e
       in
       [ source
       ; gate ~structural:false "support_net_s" y_s
       ; gate ~structural:false "support_s_minus_b0" d0
       ; gate ~structural:false "support_s_minus_b1" d1
       ; gate ~structural:true "support_s_minus_r" dr
       ; design
       ])
  in
  let economics =
    lazy
      (let e = V.Economics in
       let gross =
         mean
           (List.filter_map
              (fun ev ->
                 match lab ~lat:primary_lat ~hor:primary_hor ev with
                 | Ok (Qt.Complete c) -> Some (fq c.primary.gross_mid)
                 | _ -> None)
              (arm S))
       in
       let opp ev =
         match lab ~lat:primary_lat ~hor:primary_hor ev with
         | Ok l -> Qt.opportunity_bp l |> Option.map fq
         | Error _ -> None
       in
       let policy c =
         let cell a s = Option.map opp (on_day a s) in
         policy_difference (List.map (fun s -> cell S s, cell c s) ses)
       in
       let opps = List.map opp (arm S) in
       [ positive e "gross_mid" "mean gross midpoint S" gross
       ; positive e "net_s" "mean net S" (mean (zs y_s))
       ; positive e "policy_vs_b0" "S minus B0 per cell" (policy B0)
       ; positive e "policy_vs_b1" "S minus B1 per cell" (policy B1)
       ; positive e "s_minus_b0" "mean S-B0" (mean (zs d0))
       ; positive e "s_minus_b1" "mean S-B1" (mean (zs d1))
       ; positive e "s_minus_r" "mean S-R" (mean (zs dr))
       ; (match Lazy.force regression with
          | Ok r -> positive e "beta" "beta_hat" (Some r.beta)
          | Error m -> finding e "beta" V.Unmeasurable m)
       ; positive
           e
           "opportunity_net"
           "opportunity portfolio net"
           (if List.mem None opps then None else mean (List.map Option.get opps))
       ])
  in
  let falsifiers =
    lazy
      (let f = V.Falsifier in
       let half = 500 in
       let latency =
         match mean (zs (ys ~lat:half)), mean (zs (paired ~lat:half B1 ())) with
         | Some a, Some b ->
           finding
             f
             "latency_half_second"
             (if a > 0. && b > 0. then V.Pass else V.Fail)
             (Printf.sprintf "+0.5 s net S %.4f bp, S-B1 %.4f bp" a b)
         | _ ->
           finding
             f
             "latency_half_second"
             V.Unmeasurable
             "+0.5 s: no complete observations"
       in
       let quality =
         let qs = paired ~lat:primary_lat R ~keep:(fun s -> s.j && s.era = I.Slow) () in
         let dates =
           List.length (List.sort_uniq compare (List.map (fun (o : I.obs) -> o.day) qs))
         in
         if dates < I.min_slow_dates
         then
           finding
             f
             "slow_quality_s_minus_r"
             V.Pass
             (Printf.sprintf "not required: %d J slow dates" dates)
         else positive f "slow_quality_s_minus_r" "J slow-era S-R" (mean (zs qs))
       in
       let wrong =
         match I.difference_inference ~a:y_s ~b:sells with
         | Ok d -> positive f "wrong_sign_point" "buy minus sell" (Some d.theta)
         | Error x -> finding f "wrong_sign_point" V.Unmeasurable (I.failure_to_string x)
       in
       let median a =
         let a = Array.copy a in
         Array.sort compare a;
         let n = Array.length a in
         if n = 0
         then nan
         else if n mod 2 = 1
         then a.(n / 2)
         else (a.((n / 2) - 1) +. a.(n / 2)) /. 2.
       in
       let structural =
         match Lazy.force placebos with
         | Ok (sf, w) ->
           let m1 = median sf.draws
           and m2 = median w.week_coef.draws in
           finding
             f
             "structural_median"
             (if sf.stat > m1 && w.week_coef.stat > m2 then V.Pass else V.Fail)
             (Printf.sprintf
                "sign-flip %.4f vs null median %.4f; wild %.4f vs %.4f"
                sf.stat
                m1
                w.week_coef.stat
                m2)
         | Error m -> finding f "structural_median" V.Unmeasurable m
       in
       [ latency
       ; of_status f "concentration_net_s" (I.concentration_gate "net S" y_s)
       ; of_status f "concentration_s_minus_r" (I.concentration_gate "S-R" dr)
       ; quality
       ; wrong
       ; structural
       ])
  in
  let inference_tier =
    lazy
      (let t = V.Inference in
       let lcb name os =
         match inference os with
         | Ok m -> of_status t name (I.lcb_gate name m.lcb95)
         | Error e -> finding t name V.Unmeasurable e
       in
       (* Clock placebo: per replication, each S event draws its pool member with the
          smallest frozen rank key; only complete pool executions are eligible, matching
          the complete-pair rule for S. *)
       let tested =
         List.filter_map
           (fun s ->
              match on_day S s with
              | None -> None
              | Some e ->
                (match net ~lat:primary_lat e with
                 | None -> None
                 | Some y ->
                   let members =
                     List.filter_map
                       (fun p ->
                          Option.map
                            (fun v -> p, v)
                            (net ~lat:primary_lat { e with t = p }))
                       (pool s)
                   in
                   Some (s, y, members)))
           ses
       in
       let available = List.filter (fun (_, _, m) -> m <> []) tested in
       let clock =
         match available with
         | [] -> finding t "p_clock" V.Unmeasurable "no S event with a pool"
         | _ ->
           let actual = Option.get (mean (List.map (fun (_, y, _) -> y) available)) in
           let draws =
             Array.init reps (fun r ->
               let rep = r + 1 in
               let total =
                 List.fold_left
                   (fun acc (s, _, members) ->
                      let _, v, _ =
                        List.fold_left
                          (fun ((_, _, best) as cur) (p, v) ->
                             let k = I.rank_key ~placebo:"clock" ~rep ~session:s.day p in
                             match best with
                             | Some b when b <= k -> cur
                             | _ -> p, v, Some k)
                          (0, 0., None)
                          members
                      in
                      acc +. v)
                   0.
                   available
               in
               total /. float (List.length available))
           in
           let p = I.plus_one_p ~actual draws in
           let st =
             I.clock_gate
               ~p
               ~draws:(Array.length draws)
               ~tested:(List.length tested)
               ~pool_unavailable:(List.length tested - List.length available)
           in
           let f = of_status t "p_clock" st in
           { f with detail = Printf.sprintf "p_clock %.4f (%s)" p f.detail }
       in
       let structural =
         match Lazy.force placebos with
         | Ok (sf, w) ->
           let f = of_status t "p_structural" (I.structural_gate ~sign_flip:sf ~wild:w) in
           { f with
             detail =
               Printf.sprintf "sign-flip %.4f, wild %.4f (%s)" sf.p w.p_wild f.detail
           }
         | Error m -> finding t "p_structural" V.Unmeasurable m
       in
       [ lcb "lcb_net_s" y_s
       ; lcb "lcb_s_minus_b0" d0
       ; lcb "lcb_s_minus_b1" d1
       ; lcb "lcb_s_minus_r" dr
       ; (match Lazy.force regression with
          | Ok r -> of_status t "lcb_beta" (I.lcb_gate "beta" r.reg_lcb95)
          | Error m -> finding t "lcb_beta" V.Unmeasurable m)
       ; clock
       ; structural
       ; (match I.difference_inference ~a:y_s ~b:sells with
          | Ok d ->
            of_status
              t
              "wrong_sign_lcb"
              (I.lcb_gate "buy minus sell (day)" d.diff_day.lcb)
          | Error x -> finding t "wrong_sign_lcb" V.Unmeasurable (I.failure_to_string x))
       ])
  in
  let decision =
    V.decide { machinery; support; economics; falsifiers; inference = inference_tier }
  in
  let economics_diagnostic =
    if List.mem V.Economics decision.not_judged then Lazy.force economics else []
  in
  let proxy_net_s =
    mean
      (List.filter_map
         (fun e -> net ~clock:Qt.Exchange_time_proxy ~lat:primary_lat e)
         (arm S))
  in
  { scenario = sc
  ; decision
  ; matches = kind_matches sc.expected decision.verdict
  ; economics_diagnostic
  ; proxy_net_s
  }
;;

(* ---- Scenarios -------------------------------------------------------------- *)

let flat _ = 0.

let base =
  { name = ""
  ; planted = ""
  ; expected = Expect_pass
  ; keep_every = None
  ; gross_bp =
      (function
        | S -> 30.
        | B0 | B1 | R -> 10.
        | Sell -> 0.)
  ; noise_bp = (fun _ -> 25.)
  ; ramp = Over_holding
  ; best_week_bp = 0.
  ; quote_delay_ms = 0
  ; drop_exit_every = None
  ; source = Planted_ready
  ; rights_resolved = true
  ; mutate_after_freeze = false
  }
;;

let scenarios =
  [ { base with
      name = "positive"
    ; planted = "S +30 bp, controls +10 bp, sell shocks 0, noise 25 bp: every gate passes"
    ; expected = Expect_pass
    }
  ; { base with
      name = "null"
    ; planted = "no move anywhere: gross 0, so net is minus the cost floor"
    ; expected = Expect_kill
    ; gross_bp = flat
    }
  ; { base with
      name = "wrong_sign"
    ; planted = "sell shocks rise +35 bp, more than S's +30 bp: generic co-movement"
    ; expected = Expect_kill
    ; gross_bp =
        (function
          | S -> 30.
          | B0 | B1 | R -> 10.
          | Sell -> 35.)
    }
  ; { base with
      name = "delayed"
    ; planted =
        "positive moves, but every quote becomes available 3 s after its event time"
    ; expected = Expect_hold
    ; quote_delay_ms = 3_000
    }
  ; { base with
      name = "sparse"
    ; planted = "positive moves on one weekday in four: too few dates for support"
    ; expected = Expect_hold
    ; keep_every = Some 4
    }
  ; { base with
      name = "concentrated"
    ; planted = "S +5 bp (below cost) plus +80 bp in one slow-era week; controls flat"
    ; expected = Expect_kill
    ; gross_bp =
        (function
          | S -> 5.
          | B0 | B1 | R | Sell -> 0.)
    ; best_week_bp = 80.
    }
  ; { base with
      name = "stale"
    ; planted = "positive moves, but every eighth S exit has no fresh quote"
    ; expected = Expect_hold
    ; drop_exit_every = Some 8
    }
  ; { base with
      name = "confounded"
    ; planted = "B0 momentum controls rise +32 bp, more than S's +30 bp"
    ; expected = Expect_kill
    ; gross_bp =
        (function
          | S -> 30.
          | B0 -> 32.
          | B1 | R -> 10.
          | Sell -> 0.)
    }
  ; { base with
      name = "weak"
    ; planted =
        "S +9 bp, controls +6 bp, sell +4 bp, noise 20 bp: positive points, wide bounds"
    ; expected = Expect_inconclusive
    ; gross_bp =
        (function
          | S -> 9.
          | B0 | B1 | R -> 6.
          | Sell -> 4.)
    ; noise_bp = (fun _ -> 20.)
    }
  ; { base with
      name = "fast_decay"
    ; planted =
        "S +40 bp priced within 1.5 s of the decision: the +2 s primary entry misses it"
    ; expected = Expect_kill
    ; gross_bp =
        (function
          | S -> 40.
          | B0 | B1 | R | Sell -> 0.)
    ; noise_bp = (fun _ -> 10.)
    ; ramp = Within 1_500
    }
  ; { base with
      name = "source_hold"
    ; planted = "positive moves, source stage from a real handoff run on one empty day"
    ; expected = Expect_hold
    ; source = Handoff_empty_day
    }
  ; { base with
      name = "rights_unresolved"
    ; planted = "positive moves, target-data rights unresolved"
    ; expected = Expect_hold
    ; rights_resolved = false
    }
  ; { base with
      name = "mutated_after_freeze"
    ; planted = "positive moves, one S decision moved a minute after the freeze"
    ; expected = Expect_hold
    ; mutate_after_freeze = true
    }
  ; { base with
      name = "null_and_source_hold"
    ; planted = "no move anywhere and a source HOLD: the HOLD wins, no KILL is judged"
    ; expected = Expect_hold
    ; gross_bp = flat
    ; source = Handoff_empty_day
    }
  ]
;;

(* ---- Report ------------------------------------------------------------------ *)

let finding_json (f : V.finding) =
  `Assoc
    [ "tier", `String (V.tier_name f.tier)
    ; "name", `String f.name
    ; "outcome", `String (V.outcome_name f.outcome)
    ; "detail", `String f.detail
    ]
;;

let blocking = function
  | V.Hold fs | V.Archive_kill fs | V.Inconclusive_hold fs -> fs
  | V.Archive_pass -> []
;;

let report rs =
  `Assoc
    [ "schema", `String "mm-ibit-rehearsal/1"
    ; ( "evidence"
      , `String "synthetic fixtures only: no verdict here is evidence about any market" )
    ; ( "scenarios"
      , `List
          (List.map
             (fun r ->
                `Assoc
                  [ "name", `String r.scenario.name
                  ; "planted", `String r.scenario.planted
                  ; "expected", `String (expected_name r.scenario.expected)
                  ; "verdict", `String (V.verdict_name r.decision.verdict)
                  ; "matches", `Bool r.matches
                  ; ( "decided_by"
                    , `List (List.map finding_json (blocking r.decision.verdict)) )
                  ; "judged", `List (List.map finding_json r.decision.judged)
                  ; ( "not_judged"
                    , `List
                        (List.map
                           (fun t -> `String (V.tier_name t))
                           r.decision.not_judged) )
                  ; ( "economics_diagnostic_not_judged"
                    , `List (List.map finding_json r.economics_diagnostic) )
                  ; ( "proxy_clock_net_s_diagnostic"
                    , match r.proxy_net_s with
                      | Some x -> `Float x
                      | None -> `Null )
                  ])
             rs) )
    ]
;;

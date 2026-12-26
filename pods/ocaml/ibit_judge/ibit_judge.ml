module Q_ = Ibit_quotes
module Qf = Ibit_quote_file
module D = Ibit_design
module I = Ibit_infer
module V = Ibit_verdict
module Sp = Ibit_support
module A = Ibit_admit
module Mf = Ibit_manifest
module H = Hl_flow_shock

type attestation =
  { rights_resolved : bool
  ; additions : Ibit_cost.addition list
  }

let finding tier name outcome detail = { V.tier; name; outcome; detail }

let of_status tier name = function
  | I.Met -> finding tier name V.Pass "met"
  | I.Not_met r -> finding tier name V.Fail (String.concat "; " r)
  | I.Unmeasurable r -> finding tier name V.Unmeasurable (String.concat "; " r)
;;

(* ---- Before any target ---- *)

type gate =
  { found : (D.frozen, string list) Stdlib.result
  ; machinery : V.finding list (* the four machinery findings that need no quote *)
  ; support : V.finding list (* source support and design rank *)
  ; pool : V.finding (* the clock pool as frozen; quotes can only shrink it *)
  }

let pool_finding ~lacking ~of_ detail =
  finding
    V.Machinery
    "clock_pool"
    (if of_ > 0 && lacking * 20 <= of_ then V.Pass else V.Fail)
    (Printf.sprintf "%d of %d S events lack %s" lacking of_ detail)
;;

let gate ~clock att ~frozen_digest m =
  let found = D.of_manifest m in
  let machinery = finding V.Machinery
  and support = finding V.Support in
  let source =
    match found with
    | Error es ->
      let shown = List.filteri (fun i _ -> i < 5) es in
      machinery
        "source_stage"
        V.Unmeasurable
        (Printf.sprintf
           "%d inconsistencies in the manifest: %s"
           (List.length es)
           (String.concat "; " shown))
    | Ok { holds = _ :: _ as hs; _ } ->
      machinery
        "source_stage"
        V.Fail
        ("source HOLD: "
         ^ String.concat ", " (List.map (fun (k, d) -> k ^ " (" ^ d ^ ")") hs))
    | Ok { inventory = Error l; _ } ->
      machinery "source_stage" V.Fail ("inventory: " ^ String.concat ", " l)
    | Ok _ -> machinery "source_stage" V.Pass "ready; design re-derived from the manifest"
  in
  let rights =
    if att.rights_resolved
    then machinery "rights" V.Pass "attested by the operator"
    else machinery "rights" V.Fail "target-data rights not attested"
  in
  let freeze =
    let d = Mf.digest m in
    if d = frozen_digest
    then machinery "freeze" V.Pass ("manifest digest " ^ d)
    else
      machinery
        "freeze"
        V.Fail
        (Printf.sprintf "manifest digest %s is not the frozen %s" d frozen_digest)
  in
  let clock =
    match clock with
    | Q_.Receipt_causal -> machinery "target_clock" V.Pass "receipt-causal marks"
    | Q_.Exchange_time_proxy ->
      machinery "target_clock" V.Unmeasurable "target availability timestamps unverified"
  in
  let support =
    match found with
    | Error _ ->
      List.map
        (fun n -> support n V.Unmeasurable "manifest not readable")
        [ "source_support"; "design_rank" ]
    | Ok f ->
      [ (match f.support.verdict with
         | Sp.Support_adequate -> support "source_support" V.Pass "adequate"
         | Sp.Hold hs ->
           support "source_support" V.Fail (String.concat ", " (List.map Sp.hold_name hs)))
      ; (match f.design with
         | Error e -> support "design_rank" V.Unmeasurable e
         | Ok d -> of_status V.Support "design_rank" (I.design_gate d))
      ]
  in
  let pool =
    match found with
    | Error _ -> machinery "clock_pool" V.Unmeasurable "manifest not readable"
    | Ok f ->
      pool_finding
        ~lacking:(List.length (List.filter (fun (e : D.s_event) -> e.pool = []) f.s))
        ~of_:(List.length f.s)
        "a frozen pool"
  in
  { found; machinery = [ source; rights; freeze; clock ]; support; pool }
;;

let blocking g =
  List.filter
    (fun (f : V.finding) -> f.outcome <> V.Pass)
    (g.machinery @ g.support @ [ g.pool ])
;;

let cleared g =
  match blocking g, g.found with
  | [], Ok f -> Ok f
  | l, _ -> Error l
;;

let pre_target ?(clock = Q_.Receipt_causal) att ~frozen_digest m =
  cleared (gate ~clock att ~frozen_digest m)
;;

(* ---- Marks ---- *)

type arm =
  | S
  | B0
  | B1
  | R
  | Sell
  | Policy_b0
  | Policy_b1
  | Pool

let arm_name = function
  | S -> "S"
  | B0 -> "B0"
  | B1 -> "B1"
  | R -> "R"
  | Sell -> "sell"
  | Policy_b0 -> "policy_B0"
  | Policy_b1 -> "policy_B1"
  | Pool -> "pool"
;;

let comparison = function
  | S -> "net"
  | B0 -> "S-B0"
  | B1 -> "S-B1"
  | R -> "S-R"
  | Sell -> "buy-sell"
  | Policy_b0 -> "policy S-B0"
  | Policy_b1 -> "policy S-B1"
  | Pool -> "clock"
;;

(* A label reduced to what the evidence uses, so a session's feed can be dropped. *)
type leg =
  | Done of
      { gross : float
      ; spread : float
      ; net : float
      ; touch_net : float
      }
  | Missed of string
  | Open of string
  | Broken of string

type key =
  { arm : arm
  ; at : int (* decision ms *)
  ; lat : int
  ; hor : int
  }

let primary_lat = Q_.primary_latency_ms
let primary_hor = Q_.primary_horizon_ms
let latencies = Q_.latency_ladder_ms
let secondary_horizons = List.filter (fun h -> h <> primary_hor) Q_.horizons_ms

(* The decisions of one session with the (latency, horizon) settings each is read at. *)
let session_keys (f : D.frozen) day =
  let ladder arm at =
    List.map (fun lat -> { arm; at; lat; hor = primary_hor }) latencies
  in
  let once arm at = [ { arm; at; lat = primary_lat; hor = primary_hor } ] in
  let close = A.session_close_ms day in
  let ev = List.filter (fun (e : D.s_event) -> e.session = day) f.s in
  let control arm c =
    Option.fold ~none:[] ~some:(fun (c : D.control) -> ladder arm c.time) c
  in
  let adm arm keys l =
    List.concat_map
      (fun (a : D.admission) -> if a.a_session = day then keys arm a.at_ms else [])
      l
  in
  List.concat_map
    (fun (e : D.s_event) ->
       ladder S e.decision_ms
       @ List.filter_map
           (fun hor ->
              if e.decision_ms + primary_lat + hor < close
              then Some { arm = S; at = e.decision_ms; lat = primary_lat; hor }
              else None)
           secondary_horizons
       @ control B0 e.b0
       @ control B1 e.b1
       @ control R e.r
       @ List.concat_map (once Pool) e.pool)
    ev
  @ adm Sell ladder f.sells
  @ adm Policy_b0 once f.b0_policy
  @ adm Policy_b1 once f.b1_policy
  |> List.sort_uniq compare
;;

let fq = Q.to_float

let leg_of = function
  | Error e -> Broken (Q_.label_error_name e)
  | Ok (Q_.No_fill r) -> Missed (Q_.refusal_name r)
  | Ok (Q_.Unresolved_exit { refusal; _ }) -> Open (Q_.refusal_name refusal)
  | Ok (Q_.Complete { primary; touch_only; _ }) ->
    Done
      { gross = fq primary.gross_mid
      ; spread = fq primary.spread
      ; net = fq primary.net
      ; touch_net = fq touch_only.net
      }
;;

type target =
  { legs : (key, leg) Hashtbl.t
  ; feed_errors : (int * string) list
  ; provenance : (int * string) list (* session, sha256 of its quote file *)
  }

let acquire ~clock ~additions (f : D.frozen) quotes =
  let legs = Hashtbl.create 65536 in
  let errors = ref []
  and provenance = ref [] in
  List.iter
    (fun day ->
       match session_keys f day with
       | [] -> ()
       | keys ->
         let refuse e =
           errors := (day, e) :: !errors;
           List.iter (fun k -> Hashtbl.replace legs k (Broken e)) keys
         in
         (match quotes day with
          | Error e -> refuse e
          | Ok (d : Qf.day) ->
            provenance := (day, d.sha256) :: !provenance;
            (match
               List.find_opt (fun (e : Q_.event) -> H.et_day e.event_ms <> day) d.events
             with
             | Some e ->
               refuse (Printf.sprintf "event seq %d is dated on another day" e.seq)
             | None ->
               (match Q_.feed d.events with
                | Error es ->
                  refuse
                    (Printf.sprintf
                       "%d feed errors, first %s"
                       (List.length es)
                       (Q_.feed_error_name (List.hd es)))
                | Ok feed ->
                  let time_ns = Qf.time_ns d in
                  let exact = Result.map (Q_.exact_age ~time_ns) in
                  List.iter
                    (fun k ->
                       Hashtbl.replace
                         legs
                         k
                         (leg_of
                            (exact
                               (Q_.label
                                  clock
                                  feed
                                  ~additions
                                  { Q_.decision_ms = k.at
                                  ; latency_ms = k.lat
                                  ; horizon_ms = k.hor
                                  }))))
                    keys))))
    f.sessions;
  { legs; feed_errors = List.rev !errors; provenance = List.rev !provenance }
;;

(* ---- Clock placebo ---- *)

let holding_ms = A.horizon_latency_ms + A.horizon_ms

(* Ibit_infer.rank_key's message is "seed|placebo|rep|session|ms": everything before the
   last field is shared by a session's members, so it is absorbed once. *)
let draw_range ~reps_from ~reps_to sessions (out : float array) =
  let module Sha = Digestif.SHA256 in
  let head = Sha.feed_string Sha.empty (I.parent_seed ^ "|clock|") in
  let n = float (List.fold_left (fun s (_, evs) -> s + List.length evs) 0 sessions) in
  let sessions =
    List.map
      (fun (ses, evs) ->
         ( "|" ^ string_of_int ses ^ "|"
         , List.map (Array.map (fun (t, v) -> string_of_int t, t, v)) evs ))
      sessions
  in
  let exception Exhausted in
  try
    for rep = reps_from to reps_to do
      let at_rep = Sha.feed_string head (string_of_int rep) in
      let total = ref 0. in
      List.iter
        (fun (ses, evs) ->
           let ctx = Sha.feed_string at_rep ses in
           ignore
             (List.fold_left
                (fun chosen members ->
                   let best = ref ""
                   and value = ref 0.
                   and time = ref 0 in
                   Array.iter
                     (fun (text, t, v) ->
                        let free =
                          List.for_all
                            (fun c -> t > c + holding_ms || c > t + holding_ms)
                            chosen
                        in
                        if free
                        then (
                          let k =
                            Sha.to_raw_string (Sha.get (Sha.feed_string ctx text))
                          in
                          if !best = "" || String.compare k !best < 0
                          then (
                            best := k;
                            value := v;
                            time := t)))
                     members;
                   if !best = "" then raise Exhausted;
                   total := !total +. !value;
                   !time :: chosen)
                []
                evs))
        sessions;
      out.(rep - 1) <- !total /. n
    done;
    true
  with
  | Exhausted -> false
;;

let clock_draws ?domains ~reps sessions =
  let domains =
    match domains with
    | Some d -> max 1 d
    | None -> min 8 (Domain.recommended_domain_count ())
  in
  let out = Array.make reps 0. in
  let chunk = (reps + domains - 1) / domains in
  let range i = (i * chunk) + 1, min reps ((i + 1) * chunk) in
  let work i =
    let reps_from, reps_to = range i in
    draw_range ~reps_from ~reps_to sessions out
  in
  let others = List.init (domains - 1) (fun i -> Domain.spawn (fun () -> work (i + 1))) in
  let first = work 0 in
  let rest = List.map Domain.join others in
  if List.for_all Fun.id (first :: rest) then Some out else None
;;

(* ---- Evidence ---- *)

type result =
  { decision : V.decision
  ; targets_requested : bool
  ; report : Yojson.Safe.t
  }

let mean = function
  | [] -> None
  | xs -> Some (List.fold_left ( +. ) 0. xs /. float (List.length xs))
;;

let positive tier name what = function
  | None -> finding tier name V.Unmeasurable (what ^ ": not measurable")
  | Some m when not (Float.is_finite m) ->
    finding tier name V.Unmeasurable (what ^ ": non-finite")
  | Some m ->
    finding
      tier
      name
      (if m > 0. then V.Pass else V.Fail)
      (Printf.sprintf "%s %.4f bp" what m)
;;

let era_of day =
  match A.era_of_date day with
  | Some A.Fast -> I.Fast
  | Some A.Slow -> I.Slow
  | None -> invalid_arg "Ibit_judge: session outside the archive"
;;

let obs day z = { I.z; day; week = I.week_of_day day; era = era_of day }
let zs os = List.map (fun (o : I.obs) -> o.z) os

(* Everything the tiers and the report read, computed only on demand. *)
type measured =
  { f : D.frozen
  ; t : target
  ; reps : int
  ; domains : int option
  ; regression : (I.regression, string) Stdlib.result Lazy.t
  ; placebos : (I.placebo * I.wild, string) Stdlib.result Lazy.t
  ; clock_p : (float * int * int, string) Stdlib.result Lazy.t
    (* p, tested events, events without a pool *)
  }

let leg m arm ?(hor = primary_hor) ~lat at =
  Option.value
    ~default:(Broken "mark not read")
    (Hashtbl.find_opt m.t.legs { arm; at; lat; hor })
;;

let net m arm ?hor ~lat at =
  match leg m arm ?hor ~lat at with
  | Done d -> Some d.net
  | _ -> None
;;

let common (e : D.s_event) = Option.is_some e.b0 && Option.is_some e.b1

let s_net m ~lat =
  List.filter_map
    (fun (e : D.s_event) -> Option.map (obs e.session) (net m S ~lat e.decision_ms))
    m.f.s
;;

(* S minus a baseline over events matched to both baselines, all three legs complete. *)
let s_minus m ~lat pick =
  List.filter_map
    (fun (e : D.s_event) ->
       match e.b0, e.b1 with
       | Some b0, Some b1 ->
         (match
            net m S ~lat e.decision_ms, net m B0 ~lat b0.time, net m B1 ~lat b1.time
          with
          | Some s, Some x0, Some x1 -> Some (obs e.session (s -. pick x0 x1))
          | _ -> None)
       | _ -> None)
    m.f.s
;;

let s_minus_b0 m ~lat = s_minus m ~lat (fun x _ -> x)
let s_minus_b1 m ~lat = s_minus m ~lat (fun _ x -> x)

let r_pairs m =
  List.filter_map
    (fun (e : D.s_event) ->
       match e.r, e.dx with
       | Some r, Some dx ->
         (match
            net m S ~lat:primary_lat e.decision_ms, net m R ~lat:primary_lat r.time
          with
          | Some a, Some b ->
            Some
              ( e
              , { I.d = a -. b
                ; dx
                ; pday = e.session
                ; pweek = I.week_of_day e.session
                ; pera = era_of e.session
                } )
          | _ -> None)
       | _ -> None)
    m.f.s
;;

let s_minus_r ?(keep = fun _ -> true) m =
  List.filter_map
    (fun ((e : D.s_event), (p : I.pair)) ->
       if keep e then Some (obs e.session p.d) else None)
    (r_pairs m)
;;

(* Buy and sell shocks on session x block cells holding one admission of each, both
   complete. *)
let wrong_sign m =
  let both =
    List.filter_map
      (fun (e : D.s_event) ->
         match
           List.find_opt
             (fun (a : D.admission) -> a.a_session = e.session && a.a_block = e.block)
             m.f.sells
         with
         | None -> None
         | Some a ->
           (match
              net m S ~lat:primary_lat e.decision_ms, net m Sell ~lat:primary_lat a.at_ms
            with
            | Some x, Some y -> Some (obs e.session x, obs e.session y)
            | _ -> None))
      m.f.s
  in
  I.difference_inference ~a:(List.map fst both) ~b:(List.map snd both)
;;

let blocks = [ A.Am; A.Pm ]

let cells (f : D.frozen) =
  List.concat_map (fun d -> List.map (fun b -> d, b) blocks) f.sessions
;;

(* Opportunity value of a policy in one cell: zero when it abstains or misses its entry,
   [None] when a position is unresolved or its label failed. *)
let opportunity m arm at =
  match leg m arm ~lat:primary_lat at with
  | Done d -> Some d.net
  | Missed _ -> Some 0.
  | Open _ | Broken _ -> None
;;

let cell_mean l = if List.mem None l then None else mean (List.map Option.get l)

let s_cell m (d, b) =
  match List.find_opt (fun (e : D.s_event) -> e.session = d && e.block = b) m.f.s with
  | None -> Some 0.
  | Some e -> opportunity m S e.decision_ms
;;

let policy_cell m arm (d, b) =
  let l = if arm = Policy_b0 then m.f.b0_policy else m.f.b1_policy in
  match List.find_opt (fun (a : D.admission) -> a.a_session = d && a.a_block = b) l with
  | None -> Some 0.
  | Some a -> opportunity m arm a.at_ms
;;

let policy_difference m arm =
  cell_mean
    (List.map
       (fun c ->
          match s_cell m c, policy_cell m arm c with
          | Some a, Some b -> Some (a -. b)
          | _ -> None)
       (cells m.f))
;;

let is_done = function
  | Done _ -> true
  | _ -> false
;;

let coverage_cells m =
  List.concat_map
    (fun arm ->
       List.concat_map
         (fun lat ->
            List.map
              (fun era ->
                 let here d = era_of d = era in
                 let s_done (e : D.s_event) = is_done (leg m S ~lat e.decision_ms) in
                 let pairs keep control =
                   List.filter_map
                     (fun (e : D.s_event) ->
                        if here e.session && keep e
                        then
                          Some
                            (s_done e
                             && Option.fold
                                  ~none:false
                                  ~some:(fun (c : D.control) ->
                                    is_done (leg m arm ~lat c.time))
                                  (control e))
                        else None)
                     m.f.s
                 in
                 let eligible =
                   match arm with
                   | B0 -> pairs common (fun e -> e.b0)
                   | B1 -> pairs common (fun e -> e.b1)
                   | R -> pairs (fun e -> Option.is_some e.r) (fun e -> e.r)
                   | Sell ->
                     List.filter_map
                       (fun (a : D.admission) ->
                          if here a.a_session
                          then Some (is_done (leg m Sell ~lat a.at_ms))
                          else None)
                       m.f.sells
                   | _ ->
                     List.filter_map
                       (fun (e : D.s_event) ->
                          if here e.session then Some (s_done e) else None)
                       m.f.s
                 in
                 { I.arm = arm_name arm
                 ; comparison = comparison arm
                 ; latency_ms = lat
                 ; cell_era = era
                 ; eligible = List.length eligible
                 ; complete = List.length (List.filter Fun.id eligible)
                 })
              [ I.Fast; I.Slow ])
         latencies)
    [ S; B0; B1; R; Sell ]
;;

let pool_values m (e : D.s_event) =
  List.filter_map
    (fun t -> Option.map (fun v -> t, v) (net m Pool ~lat:primary_lat t))
    e.pool
;;

let clock_placebo ~reps ~domains m =
  let tested =
    List.filter_map
      (fun (e : D.s_event) ->
         Option.map
           (fun y -> e, y, Array.of_list (pool_values m e))
           (net m S ~lat:primary_lat e.decision_ms))
      m.f.s
  in
  let available = List.filter (fun (_, _, p) -> Array.length p > 0) tested in
  match mean (List.map (fun (_, y, _) -> y) available) with
  | None -> Error "no complete S event with a pool"
  | Some actual ->
    let sessions =
      List.filter_map
        (fun d ->
           match
             List.filter_map
               (fun ((e : D.s_event), _, p) -> if e.session = d then Some p else None)
               available
           with
           | [] -> None
           | ps -> Some (d, ps))
        m.f.sessions
    in
    (match clock_draws ?domains ~reps sessions with
     | None -> Error "a replication ran out of non-overlapping pool members"
     | Some draws ->
       Ok
         ( I.plus_one_p ~actual draws
         , List.length tested
         , List.length tested - List.length available ))
;;

let measure ~reps ~domains f t =
  let rec m =
    { f
    ; t
    ; reps
    ; domains
    ; regression =
        lazy
          (Result.map_error
             I.failure_to_string
             (I.structural_regression (List.map snd (r_pairs m))))
    ; placebos =
        lazy
          (let pairs = List.map snd (r_pairs m) in
           match I.week_sign_flip ~reps pairs, I.wild_bootstrap ~reps pairs with
           | Ok sf, Ok w -> Ok (sf, w)
           | Error e, _ | _, Error e -> Error (I.failure_to_string e))
    ; clock_p = lazy (clock_placebo ~reps ~domains m)
    }
  in
  m
;;

let target_findings m =
  let mach = finding V.Machinery in
  let coverage =
    match m.t.feed_errors with
    | (d, e) :: _ as l ->
      mach
        "coverage"
        V.Unmeasurable
        (Printf.sprintf
           "%d session feeds refused, first %s: %s"
           (List.length l)
           (Qf.file_name d)
           e)
    | [] -> of_status V.Machinery "coverage" (I.coverage_gate (coverage_cells m))
  in
  let count p = Hashtbl.fold (fun k l n -> if p k l then n + 1 else n) m.t.legs 0 in
  let required k = k.arm <> Pool && k.hor = primary_hor in
  let broken =
    count (fun k l ->
      required k
      &&
      match l with
      | Broken _ -> true
      | _ -> false)
  in
  let opened =
    count (fun k l ->
      required k
      &&
      match l with
      | Open _ -> true
      | _ -> false)
  in
  let exits =
    if broken > 0
    then mach "open_exits" V.Unmeasurable (Printf.sprintf "%d label errors" broken)
    else
      mach
        "open_exits"
        (if opened = 0 then V.Pass else V.Fail)
        (Printf.sprintf "%d unresolved exits" opened)
  in
  let n = List.length m.f.s in
  let lacking = List.length (List.filter (fun e -> pool_values m e = []) m.f.s) in
  [ coverage; exits; pool_finding ~lacking ~of_:n "a complete pool" ]
;;

let support_findings m =
  let g ~structural name os =
    match I.mean_inference os with
    | Ok i -> of_status V.Support name (I.support_gate ~structural name i)
    | Error e -> finding V.Support name V.Unmeasurable (I.failure_to_string e)
  in
  let lat = primary_lat in
  [ g ~structural:false "support_net_s" (s_net m ~lat)
  ; g ~structural:false "support_s_minus_b0" (s_minus_b0 m ~lat)
  ; g ~structural:false "support_s_minus_b1" (s_minus_b1 m ~lat)
  ; g ~structural:true "support_s_minus_r" (s_minus_r m)
  ]
;;

(* Rank must survive the coverage exclusions, not only the freeze. *)
let design_after m (frozen : V.finding) =
  if frozen.outcome <> V.Pass
  then frozen
  else (
    match I.design_of (List.map (fun (_, (p : I.pair)) -> p.dx) (r_pairs m)) with
    | Ok d -> of_status V.Support "design_rank" (I.design_gate d)
    | Error e -> finding V.Support "design_rank" V.Unmeasurable (I.failure_to_string e))
;;

let economics m =
  let e = V.Economics in
  let lat = primary_lat in
  let gross =
    mean
      (List.filter_map
         (fun (x : D.s_event) ->
            match leg m S ~lat x.decision_ms with
            | Done d -> Some d.gross
            | _ -> None)
         m.f.s)
  in
  [ positive e "gross_mid" "mean gross midpoint S" gross
  ; positive e "net_s" "mean net S" (mean (zs (s_net m ~lat)))
  ; positive e "policy_vs_b0" "S minus B0 per cell" (policy_difference m Policy_b0)
  ; positive e "policy_vs_b1" "S minus B1 per cell" (policy_difference m Policy_b1)
  ; positive e "s_minus_b0" "mean S-B0" (mean (zs (s_minus_b0 m ~lat)))
  ; positive e "s_minus_b1" "mean S-B1" (mean (zs (s_minus_b1 m ~lat)))
  ; positive e "s_minus_r" "mean S-R" (mean (zs (s_minus_r m)))
  ; (match Lazy.force m.regression with
     | Ok r -> positive e "beta" "beta_hat" (Some r.beta)
     | Error x -> finding e "beta" V.Unmeasurable x)
  ; positive
      e
      "opportunity_net"
      "opportunity net per cell"
      (cell_mean (List.map (s_cell m) (cells m.f)))
  ]
;;

let median a =
  let a = Array.copy a in
  Array.sort compare a;
  let n = Array.length a in
  if n = 0
  then nan
  else if n mod 2 = 1
  then a.(n / 2)
  else (a.((n / 2) - 1) +. a.(n / 2)) /. 2.
;;

let falsifiers m =
  let f = V.Falsifier in
  let half = 500 in
  let latency =
    match mean (zs (s_net m ~lat:half)), mean (zs (s_minus_b1 m ~lat:half)) with
    | Some a, Some b ->
      finding
        f
        "latency_half_second"
        (if a > 0. && b > 0. then V.Pass else V.Fail)
        (Printf.sprintf "+0.5 s net S %.4f bp, S-B1 %.4f bp" a b)
    | _ -> finding f "latency_half_second" V.Unmeasurable "+0.5 s: not measurable"
  in
  let quality =
    let qs =
      s_minus_r m ~keep:(fun (e : D.s_event) -> e.j && era_of e.session = I.Slow)
    in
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
    match wrong_sign m with
    | Ok d -> positive f "wrong_sign_point" "buy minus sell" (Some d.theta)
    | Error x -> finding f "wrong_sign_point" V.Unmeasurable (I.failure_to_string x)
  in
  let structural =
    match Lazy.force m.placebos with
    | Error x -> finding f "structural_median" V.Unmeasurable x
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
  in
  [ latency
  ; of_status
      f
      "concentration_net_s"
      (I.concentration_gate "net S" (s_net m ~lat:primary_lat))
  ; of_status f "concentration_s_minus_r" (I.concentration_gate "S-R" (s_minus_r m))
  ; quality
  ; wrong
  ; structural
  ]
;;

let inference m =
  let t = V.Inference in
  let lat = primary_lat in
  let lcb name os =
    match I.mean_inference os with
    | Ok i -> of_status t name (I.lcb_gate name i.lcb95)
    | Error e -> finding t name V.Unmeasurable (I.failure_to_string e)
  in
  [ lcb "lcb_net_s" (s_net m ~lat)
  ; lcb "lcb_s_minus_b0" (s_minus_b0 m ~lat)
  ; lcb "lcb_s_minus_b1" (s_minus_b1 m ~lat)
  ; lcb "lcb_s_minus_r" (s_minus_r m)
  ; (match Lazy.force m.regression with
     | Ok r -> of_status t "lcb_beta" (I.lcb_gate "beta" r.reg_lcb95)
     | Error x -> finding t "lcb_beta" V.Unmeasurable x)
  ; (match Lazy.force m.clock_p with
     | Error x -> finding t "p_clock" V.Unmeasurable x
     | Ok (p, tested, pool_unavailable) ->
       let f =
         of_status t "p_clock" (I.clock_gate ~p ~draws:m.reps ~tested ~pool_unavailable)
       in
       { f with detail = Printf.sprintf "p_clock %.4f (%s)" p f.detail })
  ; (match Lazy.force m.placebos with
     | Error x -> finding t "p_structural" V.Unmeasurable x
     | Ok (sf, w) ->
       let f = of_status t "p_structural" (I.structural_gate ~sign_flip:sf ~wild:w) in
       { f with
         detail = Printf.sprintf "sign-flip %.4f, wild %.4f (%s)" sf.p w.p_wild f.detail
       })
  ; (match wrong_sign m with
     | Ok d ->
       of_status t "wrong_sign_lcb" (I.lcb_gate "buy minus sell (day)" d.diff_day.lcb)
     | Error x -> finding t "wrong_sign_lcb" V.Unmeasurable (I.failure_to_string x))
  ]
;;

(* ---- Report ---- *)

let jstr s = `String s
let jint n = `Int n
let jf x = if Float.is_finite x then `Float x else `Null

let finding_json (f : V.finding) =
  `Assoc
    [ "tier", jstr (V.tier_name f.tier)
    ; "name", jstr f.name
    ; "outcome", jstr (V.outcome_name f.outcome)
    ; "detail", jstr f.detail
    ]
;;

let era_name = function
  | I.Fast -> "fast"
  | I.Slow -> "slow"
;;

let coverage_json m =
  `List
    (List.map
       (fun (c : I.coverage_cell) ->
          `Assoc
            [ "strategy", jstr c.arm
            ; "comparison", jstr c.comparison
            ; "latency_ms", jint c.latency_ms
            ; "era", jstr (era_name c.cell_era)
            ; "eligible_pairs", jint c.eligible
            ; "executed_pairs", jint c.complete
            ])
       (coverage_cells m))
;;

let refusals_json m =
  let t = Hashtbl.create 32 in
  Hashtbl.iter
    (fun k l ->
       (* Reasons without their event numbers or ages. *)
       let word s = List.hd (String.split_on_char ' ' s) in
       let add kind s =
         if k.hor = primary_hor
         then (
           let key = arm_name k.arm ^ " " ^ kind ^ " " ^ word s in
           Hashtbl.replace t key (1 + Option.value ~default:0 (Hashtbl.find_opt t key)))
       in
       match l with
       | Done _ -> ()
       | Missed s -> add "entry" s
       | Open s -> add "exit" s
       | Broken s -> add "error" s)
    m.t.legs;
  `Assoc (Hashtbl.fold (fun k n acc -> (k, jint n) :: acc) t [] |> List.sort compare)
;;

(* §14's per-strategy rows: leg means by era and latency at the primary horizon. *)
let table_json m =
  let times arm =
    match arm with
    | S -> List.map (fun (e : D.s_event) -> e.session, e.decision_ms) m.f.s
    | B0 | B1 | R ->
      List.filter_map
        (fun (e : D.s_event) ->
           let c = if arm = B0 then e.b0 else if arm = B1 then e.b1 else e.r in
           Option.map (fun (c : D.control) -> e.session, c.time) c)
        m.f.s
    | _ -> List.map (fun (a : D.admission) -> a.a_session, a.at_ms) m.f.sells
  in
  `List
    (List.concat_map
       (fun arm ->
          List.concat_map
            (fun lat ->
               List.map
                 (fun era ->
                    let ts =
                      List.filter
                        (fun (d, _) ->
                           Option.fold ~none:true ~some:(( = ) (era_of d)) era)
                        (times arm)
                    in
                    let ds =
                      List.filter_map
                        (fun (_, at) ->
                           match leg m arm ~lat at with
                           | Done { gross; spread; net; touch_net } ->
                             Some (gross, spread, net, touch_net)
                           | _ -> None)
                        ts
                    in
                    let avg f =
                      match mean (List.map f ds) with
                      | Some x -> jf x
                      | None -> `Null
                    in
                    `Assoc
                      [ "instrument", jstr "IBIT"
                      ; "strategy", jstr (arm_name arm)
                      ; "era", jstr (Option.fold ~none:"combined" ~some:era_name era)
                      ; "horizon_ms", jint primary_hor
                      ; "latency_ms", jint lat
                      ; "admitted_signals", jint (List.length ts)
                      ; "executed", jint (List.length ds)
                      ; "gross_mid_bps", avg (fun (g, _, _, _) -> g)
                      ; "spread_bps", avg (fun (_, s, _, _) -> s)
                      ; "slippage_bps", jf (fq Ibit_cost.slippage_bp)
                      ; "net_bps", avg (fun (_, _, n, _) -> n)
                      ; "touch_only_net_bps", avg (fun (_, _, _, n) -> n)
                      ])
                 [ None; Some I.Fast; Some I.Slow ])
            latencies)
       [ S; B0; B1; R; Sell ])
;;

(* 5- and 30-minute diagnostics for S: a later entry is suppressed while an earlier one is
   still open, and an exit at or after the close is out of support. *)
let horizons_json m =
  `List
    (List.map
       (fun hor ->
          let _, suppressed, late, values, missing =
            List.fold_left
              (fun (until, sup, late, vs, miss) (e : D.s_event) ->
                 let entry = e.decision_ms + primary_lat in
                 if entry + hor >= A.session_close_ms e.session
                 then until, sup, late + 1, vs, miss
                 else if entry <= until
                 then until, sup + 1, late, vs, miss
                 else (
                   match net m S ~hor ~lat:primary_lat e.decision_ms with
                   | Some v -> entry + hor, sup, late, v :: vs, miss
                   | None -> entry + hor, sup, late, vs, miss + 1))
              (min_int, 0, 0, [], 0)
              m.f.s
          in
          `Assoc
            [ "horizon_ms", jint hor
            ; "latency_ms", jint primary_lat
            ; "executed", jint (List.length values)
            ; "suppressed_while_open", jint suppressed
            ; "exit_past_close", jint late
            ; "incomplete", jint missing
            ; ( "net_bps"
              , match mean values with
                | Some x -> jf x
                | None -> `Null )
            ])
       secondary_horizons)
;;

let endpoints_json m =
  let lat = primary_lat in
  let row name os =
    match I.mean_inference os with
    | Error e -> name, `Assoc [ "error", jstr (I.failure_to_string e) ]
    | Ok i ->
      ( name
      , `Assoc
          [ "n", jint i.n
          ; "dates", jint i.dates
          ; "weeks", jint i.weeks
          ; "slow_dates", jint i.slow_dates
          ; "mean_bps", jf i.mean
          ; "sd_paired_bps", jf i.sd
          ; "se_day_bps", jf i.by_day.se
          ; "se_week_bps", jf i.by_week.se
          ; "n_eff", jf i.n_eff
          ; "mde_bps", jf i.mde_bps
          ; "lcb95_bps", jf i.lcb95
          ] )
  in
  `Assoc
    [ row "net_s" (s_net m ~lat)
    ; row "delta_b0" (s_minus_b0 m ~lat)
    ; row "delta_b1" (s_minus_b1 m ~lat)
    ; row "delta_refilled" (s_minus_r m)
    ; ( "structural_beta"
      , match Lazy.force m.regression with
        | Error e -> `Assoc [ "error", jstr e ]
        | Ok r ->
          `Assoc
            [ "beta_bps", jf r.beta
            ; "se_day_bps", jf r.reg_day.se
            ; "se_week_bps", jf r.reg_week.se
            ; "lcb95_bps", jf r.reg_lcb95
            ; "resid_sd_bps", jf r.resid_sd
            ; "condition", jf r.design.condition
            ; "max_leverage", jf r.design.max_leverage
            ; "negative_weight_sum", jf r.design.negative_weight_sum
            ] )
    ; ( "wrong_sign"
      , match wrong_sign m with
        | Error e -> `Assoc [ "error", jstr (I.failure_to_string e) ]
        | Ok d ->
          `Assoc
            [ "difference_bps", jf d.theta
            ; "n_buy", jint d.n_a
            ; "n_sell", jint d.n_b
            ; "lcb95_day_bps", jf d.diff_day.lcb
            ] )
    ]
;;

(* H-1 asks for controls decided before and after S apart: matching to a later control can
   select on the return in between. Diagnostics, never a gate. *)
let sides_json m =
  let lat = primary_lat in
  let diff arm control keep =
    List.filter_map
      (fun (e : D.s_event) ->
         match control e with
         | Some (c : D.control) when keep (c.time < e.decision_ms) ->
           (match net m S ~lat e.decision_ms, net m arm ~lat c.time with
            | Some a, Some b -> Some (a -. b)
            | _ -> None)
         | _ -> None)
      m.f.s
  in
  let one name arm control =
    let side keep =
      let l = diff arm control keep in
      `Assoc
        [ "n", jint (List.length l)
        ; ( "mean_bps"
          , match mean l with
            | Some x -> jf x
            | None -> `Null )
        ]
    in
    name, `Assoc [ "earlier", side Fun.id; "later", side not ]
  in
  `Assoc
    [ one "delta_b0" B0 (fun e -> e.b0)
    ; one "delta_b1" B1 (fun e -> e.b1)
    ; one "delta_refilled" R (fun e -> e.r)
    ]
;;

let placebos_json m =
  `Assoc
    [ ( "p_clock"
      , match Lazy.force m.clock_p with
        | Ok (p, _, _) -> jf p
        | Error _ -> `Null )
    ; ( "p_structural_sign_flip"
      , match Lazy.force m.placebos with
        | Ok (sf, _) -> jf sf.p
        | Error _ -> `Null )
    ; ( "p_structural_wild"
      , match Lazy.force m.placebos with
        | Ok (_, w) -> jf w.p_wild
        | Error _ -> `Null )
    ; "replications", jint m.reps
    ]
;;

let judged_tier (d : V.decision) t = not (List.mem t d.not_judged)

(* Costs are the operator's statement at judgment, not part of the frozen manifest. *)
let costs_json additions =
  `Assoc
    [ "slippage_bps", jf (fq Ibit_cost.slippage_bp)
    ; "regulatory_bps", jf (fq Ibit_cost.regulatory_bp)
    ; ( "additions"
      , `List
          (List.map
             (fun (a : Ibit_cost.addition) ->
                `Assoc [ "label", jstr a.label; "bps", jstr (Q.to_string a.bp) ])
             additions) )
    ]
;;

let report ~clock ~additions ~frozen_digest ~manifest (g : gate) measured (d : V.decision)
  =
  let requested = Option.is_some measured in
  let when_judged tier f =
    match measured with
    | Some m when judged_tier d tier -> f m
    | _ -> `Null
  in
  let blind f =
    match measured with
    | Some m -> f m
    | None -> `Null
  in
  let decided_by =
    match d.verdict with
    | V.Hold l | V.Archive_kill l | V.Inconclusive_hold l -> l
    | V.Archive_pass -> []
  in
  let target =
    match measured with
    | None -> `Null
    | Some m ->
      let text =
        String.concat
          ""
          (List.map (fun (d, s) -> Qf.file_name d ^ " " ^ s ^ "\n") m.t.provenance)
      in
      `Assoc
        [ "sessions_read", jint (List.length m.t.provenance)
        ; "sessions_refused", jint (List.length m.t.feed_errors)
        ; "sha256", jstr Digestif.SHA256.(to_hex (digest_string text))
        ]
  in
  `Assoc
    [ "schema", jstr "mm-ibit-judge/1"
    ; "manifest", jstr (Mf.digest manifest)
    ; "frozen_digest", jstr frozen_digest
    ; "clock", jstr (Q_.clock_name clock)
    ; "costs", costs_json additions
    ; "targets_requested", `Bool requested
    ; "target", target
    ; "verdict", jstr (V.verdict_name d.verdict)
    ; "decided_by", `List (List.map finding_json decided_by)
    ; "pre_target", `List (List.map finding_json (g.machinery @ g.support @ [ g.pool ]))
    ; "judged", `List (List.map finding_json d.judged)
    ; "not_judged", `List (List.map (fun t -> jstr (V.tier_name t)) d.not_judged)
    ; ( "source"
      , match g.found with
        | Error _ -> `Null
        | Ok f ->
          `Assoc
            [ "eligible_sessions", jint (List.length f.sessions)
            ; ( "sessions_with_events"
              , jint
                  (List.length
                     (List.sort_uniq
                        compare
                        (List.map (fun (e : D.s_event) -> e.session) f.s))) )
            ; "admitted_signals", jint (List.length f.s)
            ; "sell_admissions", jint (List.length f.sells)
            ; "pool_step_ms", jint f.pool_options.step_ms
            ; ( "pool_members"
              , jint
                  (List.fold_left (fun n (e : D.s_event) -> n + List.length e.pool) 0 f.s)
              )
            ] )
    ; "coverage", blind coverage_json
    ; "refusals", blind refusals_json
    ; ( "economics_withheld"
      , if requested && judged_tier d V.Economics
        then `Null
        else jstr "the economics tier was not judged" )
    ; "endpoints", when_judged V.Economics endpoints_json
    ; "by_control_side", when_judged V.Economics sides_json
    ; "results", when_judged V.Economics table_json
    ; "secondary_horizons", when_judged V.Economics horizons_json
    ; "placebos", when_judged V.Inference placebos_json
    ]
;;

let run
      ?(reps = I.replications)
      ?domains
      ?(clock = Q_.Receipt_causal)
      att
      ~frozen_digest
      manifest
      ~quotes
  =
  let g = gate ~clock att ~frozen_digest manifest in
  let measured =
    match cleared g with
    | Error _ -> None
    | Ok f ->
      Some (measure ~reps ~domains f (acquire ~clock ~additions:att.additions f quotes))
  in
  let withheld tier names =
    let why =
      String.concat
        "; "
        (List.map (fun (f : V.finding) -> f.name ^ ": " ^ f.detail) (blocking g))
    in
    List.map
      (fun n -> finding tier n V.Unmeasurable ("targets not requested; " ^ why))
      names
  in
  let after tier names f =
    lazy
      (match measured with
       | None -> withheld tier names
       | Some m -> f m)
  in
  let evidence =
    { V.machinery =
        lazy
          (g.machinery
           @ Lazy.force
               (after
                  V.Machinery
                  [ "coverage"; "open_exits"; "clock_pool" ]
                  target_findings))
    ; support =
        after V.Support (V.required V.Support) (fun m ->
          match g.support with
          | [ s; rank ] -> (s :: support_findings m) @ [ design_after m rank ]
          | l -> l)
    ; economics = after V.Economics (V.required V.Economics) economics
    ; falsifiers = after V.Falsifier (V.required V.Falsifier) falsifiers
    ; inference = after V.Inference (V.required V.Inference) inference
    }
  in
  let decision = V.decide evidence in
  { decision
  ; targets_requested = Option.is_some measured
  ; report =
      report ~clock ~additions:att.additions ~frozen_digest ~manifest g measured decision
  }
;;

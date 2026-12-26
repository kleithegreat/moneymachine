type verdict =
  | Impossible_if_favorable of string
  | Insufficient_evidence of string list
  | Empirically_rejected of Fz_evidence.rejection

type section =
  { profile : Fz_profile.t
  ; events : Fz_event.t list
  ; excluded : (string * int) list
  ; synthetic : bool
  ; verdict : verdict
  ; favourable : Fz_screen.outcome
  ; planning : Fz_screen.outcome
  ; daily : Fz_screen.outcome
  ; adverse : Fz_screen.outcome
  ; needed : float option
  ; not_admitted : (Fz_evidence.t * string) list
  }

let verdict_name = function
  | Impossible_if_favorable _ -> "impossible under favorable assumptions"
  | Insufficient_evidence _ -> "insufficient evidence"
  | Empirically_rejected _ -> "empirically rejected"
;;

let sprintf = Printf.sprintf
let power_wanted = 0.9
let total excluded = List.fold_left (fun n (_, k) -> n + k) 0 excluded

let judge ?(excluded = []) (profile : Fz_profile.t) events evidence =
  let excluded =
    List.filter_map
      (fun (x : Fz_event.exclusion) ->
         if x.family = profile.hypothesis then Some (x.reason, x.count) else None)
      excluded
  in
  let run case = Fz_screen.run profile case events in
  let favourable = run Fz_screen.best
  and planning = run Fz_screen.likely_best
  and daily = run Fz_screen.by_day
  and adverse = run Fz_screen.worst in
  let needed = Fz_screen.least_needed profile events in
  let synthetic = List.exists (fun (e : Fz_event.t) -> e.synthetic) events in
  let rejection, not_admitted =
    List.fold_left
      (fun (found, refused) (e : Fz_evidence.t) ->
         if e.hypothesis <> profile.hypothesis
         then found, refused
         else (
           let admitted =
             (* Exclusions alone do not say whether the file was invented. *)
             if events = [] && excluded <> []
             then Error "the event file has no row that says whether it is synthetic"
             else Fz_evidence.admit ~events e
           in
           match admitted, found with
           | Ok r, None -> Some r, refused
           | Ok _, Some _ -> found, refused
           | Error why, _ -> found, (e, why) :: refused))
      (None, [])
      evidence
  in
  let impossible =
    (* An undated row, or one left out of the file, might be the one that pays. *)
    if favourable.offered = 0 || favourable.undated > 0 || excluded <> []
    then None
    else (
      let left_out = List.length events - favourable.offered in
      let scope =
        if left_out = 0
        then ""
        else sprintf ", with %d left out as public too late or not tradable" left_out
      in
      match needed, profile.max_events with
      | None, _ ->
        Some
          (sprintf
             "no event in this file can pay its own cost: the best one nets %.0f bp%s"
             (Float.max
                (Fz_screen.run profile { Fz_screen.best with sigma = Bad } events).top
                favourable.top)
             scope)
      | Some n, Some most when n > most ->
        Some
          (sprintf
             "if every event paid like the best one, a study would need %.0f independent \
              events, and at most %.0f can exist%s"
             n
             most
             scope)
      | Some _, _ -> None)
  in
  let reasons () =
    let open Fz_screen in
    let some ok text = if ok then [ text ] else [] in
    let unknown_time =
      List.length
        (List.filter (fun (e : Fz_event.t) -> e.known = Fz_event.Unknown_time) events)
    and unclear_time =
      List.length
        (List.filter
           (fun (e : Fz_event.t) ->
              e.known <> Fz_event.Unknown_time
              && Fz_event.known_in_time profile.clock e = Unknown)
           events)
    and oversized =
      List.length
        (List.filter
           (fun (e : Fz_event.t) ->
              e.ceiling.low = None
              && e.ceiling.high = None
              && Option.fold ~none:false ~some:(fun q -> q > 1.) e.size.high)
           events)
    and outside_hold =
      List.length
        (List.filter
           (fun (e : Fz_event.t) -> profile.trade_in_hold && Fz_event.outside_hold e)
           events)
    and unknown_route =
      List.length
        (List.filter (fun (e : Fz_event.t) -> e.executable = Fz_event.Unknown) events)
    in
    [ "no outcome has been measured" ]
    @ some
        (excluded <> [])
        (sprintf
           "%d events were left out of the file, so it cannot show that something is \
            impossible"
           (total excluded))
    @ some synthetic "the events are synthetic, so nothing here is about a market"
    @ some (favourable.offered = 0) "no event was both public in time and tradable"
    @ some
        (favourable.unbounded > 0)
        (sprintf
           "%d events have no upper limit on what they could pay"
           favourable.unbounded)
    @ some
        (favourable.undated > 0)
        (sprintf
           "%d events have no event date or hold: they are counted, and never priced"
           favourable.undated)
    @ some
        (unclear_time > 0)
        (sprintf
           "%d events became public on the entry date, at an hour that may or may not be \
            before the entry"
           unclear_time)
    @ some (unknown_time > 0) (sprintf "%d events have no publication time" unknown_time)
    @ some (unknown_route > 0) (sprintf "%d events may not be tradable" unknown_route)
    @ some
        (outside_hold > 0)
        (sprintf
           "%d events date the forced trade outside the hold, by weekdays: the payoff \
            printed for them needs another argument"
           outside_hold)
    @ some
        (oversized > 0)
        (sprintf
           "%d events could trade more than a full day's volume, where the impact form \
            is a guess"
           oversized)
    @ some
        (planning.used > 0 && planning.power < power_wanted)
        (sprintf
           "with every other assumption favourable, dependence alone leaves power at \
            %.0f%%"
           (100. *. planning.power))
    @ some
        (planning.power >= power_wanted && adverse.power < power_wanted)
        (sprintf
           "the answer depends on the assumptions: power runs from %.0f%% to %.0f%%"
           (100. *. adverse.power)
           (100. *. planning.power))
    @ some
        (planning.used > 0 && planning.n_eff < 30.)
        (sprintf
           "only %.0f effective observations, too few for the normal approximation used \
            here"
           planning.n_eff)
  in
  let verdict =
    match rejection, impossible with
    | Some r, _ -> Empirically_rejected r
    | None, Some why -> Impossible_if_favorable why
    | None, None -> Insufficient_evidence (reasons ())
  in
  { profile
  ; events
  ; excluded
  ; synthetic
  ; verdict
  ; favourable
  ; planning
  ; daily
  ; adverse
  ; needed
  ; not_admitted = List.rev not_admitted
  }
;;

let sections ?(excluded = []) profile events evidence =
  List.filter_map
    (fun h ->
       match List.filter (fun (e : Fz_event.t) -> e.hypothesis = h) events with
       | [] ->
         if
           List.exists (fun (e : Fz_evidence.t) -> e.hypothesis = h) evidence
           || List.exists (fun (x : Fz_event.exclusion) -> x.family = h) excluded
         then Some (judge ~excluded (profile h) [] evidence)
         else None
       | mine -> Some (judge ~excluded (profile h) mine evidence))
    Fz_event.all
;;

let count p l = List.length (List.filter p l)

let bp x =
  if Float.is_finite x then sprintf "%.0f" x else if x > 0. then "no limit" else "none"
;;

let access (s : section) =
  let tri f v = count (fun e -> f e = v) s.events in
  let line name f =
    sprintf
      "  %-28s yes %d, no %d, unknown %d"
      name
      (tri f Fz_event.Yes)
      (tri f Fz_event.No)
      (tri f Fz_event.Unknown)
  in
  let mean pick default =
    let v =
      List.map (fun (e : Fz_event.t) -> Option.value (pick e.fill) ~default) s.events
    in
    if v = [] then 0. else List.fold_left ( +. ) 0. v /. float_of_int (List.length v)
  in
  [ line "public before entry" (Fz_event.known_in_time s.profile.clock)
  ; line "tradable by a US account" (fun e -> e.executable)
  ; sprintf
      "  %-28s event date on %d, hold on %d"
      "unknown"
      (count (fun (e : Fz_event.t) -> e.event = None) s.events)
      (count (fun (e : Fz_event.t) -> e.hold = None) s.events)
  ; sprintf
      "  %-28s %.0f%% to %.0f%% of the position on average"
      "filled or accepted"
      (100. *. mean (fun r -> r.low) 0.)
      (100. *. mean (fun r -> r.high) 1.)
  ]
;;

let floors (s : section) =
  let costs pick =
    List.sort
      Float.compare
      (List.filter_map (fun (e : Fz_event.t) -> pick e.cost) s.events)
  in
  let median = function
    | [] -> "unknown"
    | l -> bp (List.nth l (List.length l / 2)) ^ " bp"
  in
  [ sprintf
      "  median cost, low and high    %s, %s (unknown on %d events)"
      (median (costs (fun r -> r.low)))
      (median (costs (fun r -> r.high)))
      (count (fun (e : Fz_event.t) -> e.cost.high = None) s.events)
  ; (if s.favourable.offered = 0
     then "  best single event, net       none can be used"
     else if s.favourable.undated = s.favourable.offered
     then "  best single event, net       none has a date and a hold"
     else if s.favourable.unbounded > 0
     then
       sprintf
         "  best single event, net       no limit is known on %d events"
         s.favourable.unbounded
     else sprintf "  best single event, net       %s bp" (bp s.favourable.top))
  ; (match s.needed with
     | _ when s.favourable.unbounded > 0 || s.favourable.offered = s.favourable.undated ->
       "  events needed at that payoff cannot be stated"
     | None -> "  events needed at that payoff no number of these is enough"
     | Some n -> sprintf "  events needed at that payoff %.0f independent" n)
  ]
;;

let case name (o : Fz_screen.outcome) =
  sprintf
    "  %-34s %6d %7.0f %9s %9s %7.0f%%"
    name
    o.used
    o.n_eff
    (bp o.mean)
    (if o.used = 0 then "-" else bp o.mde)
    (100. *. o.power)
;;

let span name unit_ (x : Fz_profile.span) =
  if x.least = x.most
  then sprintf "  %-10s %g%s. %s" name x.most unit_ x.why
  else sprintf "  %-10s %g to %g%s. %s" name x.least x.most unit_ x.why
;;

let render_one (s : section) =
  let p = s.profile in
  let n = List.length s.events in
  let concentration =
    List.map
      (fun key ->
         let c = Fz_depend.concentration key s.events in
         if c.groups = 0
         then
           sprintf "  %-14s %6s %8d  nothing known" (Fz_depend.key_name key) "?" c.unknown
         else
           sprintf
             "  %-14s %6d %8d %8.0f%% %7.0f%% %10.1f"
             (Fz_depend.key_name key)
             c.groups
             c.unknown
             (100. *. c.largest)
             (100. *. c.top5)
             c.effective)
      Fz_depend.keys
  in
  let pieces, biggest = Fz_depend.components s.events in
  let issuers = (Fz_depend.concentration Issuer s.events).groups in
  let verdict =
    match s.verdict with
    | Impossible_if_favorable why -> [ "  " ^ why ]
    | Insufficient_evidence why -> List.map (fun w -> "  - " ^ w) why
    | Empirically_rejected r ->
      let r = (r :> Fz_evidence.t) in
      [ sprintf
          "  %s: measured %g against a gate of %g frozen in %s"
          r.claim
          r.value
          r.gate
          r.registration
      ]
  in
  String.concat
    "\n"
    ([ sprintf
         "== %s: %s (%s events)"
         (Fz_event.name p.hypothesis)
         p.title
         (if n = 0 then "no" else if s.synthetic then "synthetic" else "real")
     ; sprintf "Verdict: %s" (verdict_name s.verdict)
     ]
     @ verdict
     @ List.map
         (fun ((e : Fz_evidence.t), why) ->
            sprintf "  evidence not admitted (%s): %s" e.claim why)
         s.not_admitted
     @ (if s.excluded = []
        then []
        else
          sprintf
            "Left out of the file by its writer: %d events, in no figure below"
            (total s.excluded)
          :: List.map (fun (why, k) -> sprintf "  %-28s %d" why k) s.excluded)
     @
     if n = 0
     then []
     else
       [ sprintf "Who pays: %s" p.payer
       ; sprintf "Baseline to beat: %s" p.baseline
       ; sprintf "Its own provisional gate: %s. Here: %s" p.gate (p.gate_check s.events)
       ; (let usable = Fz_screen.usable p s.events in
          if List.length usable = n
          then "  every event was public in time and tradable, or may have been"
          else
            sprintf
              "  public in time and tradable, or maybe: %d of %d. Among them: %s"
              (List.length usable)
              n
              (p.gate_check usable))
       ; ""
       ; "Assumptions of this hypothesis only"
       ; (let show m = sprintf "%d:%02d" (m / 60) (m mod 60) in
          if p.clock.earliest = p.clock.latest
          then sprintf "  %-10s %s New York. %s" "entry" (show p.clock.latest) p.clock_why
          else
            sprintf
              "  %-10s between %s and %s New York: %s"
              "entry"
              (show p.clock.earliest)
              (show p.clock.latest)
              p.clock_why)
       ; span "volatility" " bp a day" p.sigma
       ; span "capture" "" p.capture
       ; span "impact Y" "" p.impact
       ; span "sent back" " bp" p.returned
       ; (match p.max_events with
          | None -> "  most events that can exist: not stated"
          | Some m -> sprintf "  most events that can exist: %.0f" m)
       ; ""
       ; sprintf "Independence of %d events" n
       ; "  shared key     groups  unknown  largest    top 5  worth at most*"
       ]
       @ concentration
       @ [ "  * if events that share the key were a single observation"
         ; sprintf
             "  chained by issuer or shock: separate pieces %d, the largest holds %.0f%%"
             pieces
             (100. *. biggest)
         ; sprintf
             "  %d issuers cap effective observations at %.0f with Run 3's unverified \
              0.18"
             issuers
             (float_of_int issuers /. 0.18)
         ; ""
         ; "Can it be traded"
         ]
       @ access s
       @ [ ""; "Cost floor and payoff ceiling" ]
       @ floors s
       @ [ ""
         ; "Power to confirm (3.41 standard errors)"
         ; "  case                                 used   n_eff  net mean  smallest    \
            power"
         ; case "everything favourable, independent" s.favourable
         ; case "favourable, planning dependence" s.planning
         ; case "favourable, one shock a day" s.daily
         ; case "everything adverse" s.adverse
         ; "  payoffs are ceilings: high power says a study could be run, not that it \
            would find anything"
         ]
       @
       if s.planning.power <= 0.
       then []
       else
         [ ""; "Power when one assumption alone turns bad" ]
         @ List.map
             (fun (name, (o : Fz_screen.outcome)) ->
                sprintf "  %-40s %4.0f%%" name (100. *. o.power))
             (Fz_screen.one_at_a_time p s.events))
;;

let render sections =
  String.concat
    "\n\n"
    ([ "Feasibility and power, one section per hypothesis. Sections are not comparable: \
        each has its own assumptions and gate, all provisional. Nothing here is a \
        return."
     ]
     @
     if sections = []
     then [ "No events in the files given. That is a count of zero, not a verdict." ]
     else List.map render_one sections)
  ^ "\n"
;;

let to_json sections =
  let num x = if Float.is_finite x then `Float x else `Null in
  let outcome (o : Fz_screen.outcome) =
    `Assoc
      [ "offered", `Int o.offered
      ; "undated", `Int o.undated
      ; "unbounded", `Int o.unbounded
      ; "used", `Int o.used
      ; "n_eff", num o.n_eff
      ; "net_mean_bp", num o.mean
      ; "smallest_detectable_bp", num o.mde
      ; "power", num o.power
      ; "sigma_bp_day", num o.sigma_used
      ]
  in
  let span (x : Fz_profile.span) =
    `Assoc [ "low", num x.least; "high", num x.most; "source", `String x.why ]
  in
  `Assoc
    [ "schema", `String "feasibility-v1"
    ; ( "sections"
      , `List
          (List.map
             (fun s ->
                let p = s.profile in
                `Assoc
                  [ "hypothesis", `String (Fz_event.name p.hypothesis)
                  ; "verdict", `String (verdict_name s.verdict)
                  ; ( "reasons"
                    , `List
                        (List.map
                           (fun r -> `String r)
                           (match s.verdict with
                            | Impossible_if_favorable why -> [ why ]
                            | Insufficient_evidence why -> why
                            | Empirically_rejected r -> [ (r :> Fz_evidence.t).claim ])) )
                  ; "synthetic", `Bool s.synthetic
                  ; "events", `Int (List.length s.events)
                  ; "excluded", `Assoc (List.map (fun (why, k) -> why, `Int k) s.excluded)
                  ; ( "assumptions"
                    , `Assoc
                        [ "sigma_bp_day", span p.sigma
                        ; "capture", span p.capture
                        ; "impact_y", span p.impact
                        ; "returned_bp", span p.returned
                        ; ( "max_events"
                          , match p.max_events with
                            | None -> `Null
                            | Some m -> num m )
                        ] )
                  ; ( "independence"
                    , `Assoc
                        (List.map
                           (fun key ->
                              let c = Fz_depend.concentration key s.events in
                              ( Fz_depend.key_name key
                              , `Assoc
                                  [ "groups", `Int c.groups
                                  ; "unknown", `Int c.unknown
                                  ; "largest_share", num c.largest
                                  ; "top5_share", num c.top5
                                  ; "effective", num c.effective
                                  ] ))
                           Fz_depend.keys) )
                  ; ( "events_needed"
                    , match s.needed with
                      | None -> `Null
                      | Some n -> num n )
                  ; "favourable", outcome s.favourable
                  ; "planning", outcome s.planning
                  ; "one_a_day", outcome s.daily
                  ; "adverse", outcome s.adverse
                  ])
             sections) )
    ]
;;

(* milestones.ml - Wave 7 B: public disclosure label-clock feasibility probe.
   OCaml 5.4.1, Stdlib only, pure functions; main runs synthetic assertions.
   All timetable metadata below is invented. Labels describe PUBLIC DISCLOSURE
   timing only. They are not medical or completion outcomes.

   CONVENTIONS
   - Time is integer minutes since a synthetic epoch, already expressed as
     America/New_York wall time. Day 0 is a Monday.
   - Snapshot rule: day k's snapshot is at 10:00 NY. A record is visible at
     day k iff both posting and receipt precede 10:00 on day k.
     Withdrawal clocks also denote the later of publication and receipt.
   - Live at k: visible at k and not withdrawn as of k (same 10:00 rule).
   - Single origin o: the first Monday in [0,364] that meets all of these.
     (a) The latest live timetable has deadline d with 30 <= d-o <= 45,
         both bounds inclusive.
     (b) No live Change, Delivery or Exit exists.
     (c) No live timetable has an earlier deadline. That would be a known
         deferral.
     The origin is then locked. Later Mondays never re-enter.
   - Grace end gr = d+45 (snapshot day). Endpoint e = o+90. Because
     d-o <= 45, gr <= e always holds, and this is asserted.
   - Events visible in (o, gr] decide the label. These are an explicit change
     (a Change record, a timetable revision with a deadline later than d, or
     withdrawal of the origin timetable), an exit (acquisition or
     bankruptcy), or a delivery. The earliest event wins. On a same-day tie,
     priority is Change > Exit > Delivery.
   - A record withdrawn by e is void. A withdrawal after e is ignored. A
     record visible in (gr, e] cannot alter the label. A record after e is
     invisible.
   - Silent public miss requires no event AND monitoring coverage of every
     day in [o, gr]. Otherwise the label is unknown. An event preceded by a
     coverage gap is also unknown, because the gap could hide an earlier
     change. A silent miss means no public report. It is never proof of
     noncompletion.
   - A withdrawal timestamp earlier than its posting timestamp makes the
     label unknown (time-travel record).
   - A same-deadline restatement counts as formatting-only and is ignored.

   LIMITS
   - Records are assumed pre-linked to one milestone. Sponsor/alias linking,
     SIC, phase, market-cap and imprecise-guidance filters are out of scope.
   - There is no DST or timezone conversion and no interval-censored posting
     times (one timestamp per record).
   - Coverage is asserted input, not measured.
   - There is no text extraction and no forecasting. Only the label and the
     risk set are built.
   - Delivery in grace does not establish timely achievement. *)

let day_min = 1440
let at d h m = (d * day_min) + (h * 60) + m

let avail t =
  let d = t / day_min in
  if t mod day_min < 600 then d else d + 1
;;

type kind =
  | Guidance of int
  | Delivery
  | Change
  | Exit

type r =
  { kind : kind
  ; posted : int
  ; received : int
  ; wd : int option
  }

type ms =
  { id : string
  ; recs : r list
  ; cov : (int * int) list
  }

type label =
  | Delivered of int
  | Changed of int
  | Exited of int
  | Silent_miss
  | Unknown of string

let visible r = avail (max r.posted r.received)

let live k r =
  visible r <= k
  &&
  match r.wd with
  | None -> true
  | Some w -> avail w > k
;;

let withdrawn_by e r =
  match r.wd with
  | Some w -> avail w <= e
  | None -> false
;;

let deadline r =
  match r.kind with
  | Guidance d -> d
  | _ -> invalid_arg "deadline"
;;

let guidance_at k recs =
  List.fold_left
    (fun acc r ->
       match r.kind, acc with
       | Guidance _, Some b when live k r && b.posted > r.posted -> acc
       | Guidance _, _ when live k r -> Some r
       | _ -> acc)
    None
    recs
;;

let eligible k m =
  k >= 0
  && k mod 7 = 0
  &&
  match guidance_at k m.recs with
  | None -> false
  | Some g ->
    let d = deadline g in
    d - k >= 30
    && d - k <= 45
    && not
         (List.exists
            (fun r ->
               live k r
               &&
               match r.kind with
               | Guidance d' -> d' < d
               | Change | Delivery | Exit -> true)
            m.recs)
;;

let lock_origin ?(first = 0) ?(last = 364) m =
  let rec go k =
    if k > last
    then None
    else if eligible k m
    then Option.map (fun g -> k, g) (guidance_at k m.recs)
    else go (k + 7)
  in
  go (first + ((7 - (first mod 7)) mod 7))
;;

let covered cov a b =
  let rec ok k =
    k > b || (List.exists (fun (x, y) -> x <= k && k <= y) cov && ok (k + 1))
  in
  ok a
;;

let label m (o, g) =
  let d = deadline g
  and e = o + 90 in
  let gr = d + 45 in
  assert (o < d && gr <= e);
  let vis = List.filter (fun r -> visible r <= e) m.recs in
  if
    List.exists
      (fun r ->
         match r.wd with
         | Some w -> w < r.posted
         | None -> false)
      vis
  then Unknown "time-travel record"
  else (
    let ev r =
      let t = visible r in
      if t <= o || t > gr || withdrawn_by e r
      then None
      else (
        match r.kind with
        | Change -> Some (t, 0, Changed t)
        | Guidance d' when d' > d -> Some (t, 0, Changed t)
        | Guidance _ -> None
        | Exit -> Some (t, 1, Exited t)
        | Delivery -> Some (t, 2, Delivered t))
    in
    let evs = List.filter_map ev vis in
    let evs =
      match g.wd with
      | Some w when avail w > o && avail w <= gr -> (avail w, 0, Changed (avail w)) :: evs
      | _ -> evs
    in
    match List.sort compare evs with
    | (t, _, l) :: _ -> if covered m.cov o t then l else Unknown "gap before event"
    | [] -> if covered m.cov o gr then Silent_miss else Unknown "incomplete monitoring")
;;

(* Keep only what was knowable at snapshot day k. *)
let truncate k m =
  { m with
    recs =
      List.filter_map
        (fun r ->
           if visible r > k
           then None
           else
             Some
               { r with
                 wd =
                   (match r.wd with
                    | Some w when avail w > k -> None
                    | x -> x)
               })
        m.recs
  }
;;

let run m = Option.map (fun (o, g) -> o, deadline g, label m (o, g)) (lock_origin m)

let show = function
  | Delivered t -> Printf.sprintf "delivery@%d" t
  | Changed t -> Printf.sprintf "explicit-change@%d" t
  | Exited t -> Printf.sprintf "exit@%d" t
  | Silent_miss -> "silent-public-miss"
  | Unknown s -> "unknown(" ^ s ^ ")"
;;

(* Invented fixture: "ACME-301 topline" timetable posted day 1, deadline day 50.
   Expected: o=7, gr=95, e=97. *)
let full = [ 0, 400 ]

let rc ?wd ?received kind posted =
  { kind; posted; received = Option.value ~default:posted received; wd }
;;

let g0 = rc (Guidance 50) (at 1 8 0)
let mk ?(cov = full) ?(base = [ g0 ]) id extra = { id; recs = base @ extra; cov }
let s7 l = Some (7, 50, l)

let cases =
  [ ( mk ~base:[ rc ~received:(at 7 10 0) (Guidance 50) (at 1 8 0) ] "delayed-origin" []
    , Some (14, 50, Silent_miss) )
  ; ( mk "earlier-guidance" [ rc (Guidance 45) (at 9 10 0); rc Delivery (at 45 8 0) ]
    , s7 (Delivered 45) )
  ; mk "late-receipt" [ rc ~received:(at 50 8 0) Change (at 3 8 0) ], s7 (Changed 50)
  ; mk "on-time-delivery" [ rc Delivery (at 50 8 0) ], s7 (Delivered 50)
  ; mk "late-filing-in-grace" [ rc Delivery (at 95 9 59) ], s7 (Delivered 95)
  ; mk "late-filing-after-grace" [ rc Delivery (at 95 10 0) ], s7 Silent_miss
  ; mk "silent-miss-monitored" [], s7 Silent_miss
  ; mk ~cov:[ 0, 59; 61, 400 ] "missing-coverage" [], s7 (Unknown "incomplete monitoring")
  ; ( mk ~cov:[ 0, 30; 45, 400 ] "gap-before-event" [ rc Delivery (at 50 8 0) ]
    , s7 (Unknown "gap before event") )
  ; mk "explicit-extension" [ rc (Guidance 120) (at 40 8 0) ], s7 (Changed 40)
  ; ( mk "formatting-only-update" [ rc (Guidance 50) (at 30 8 0); rc Delivery (at 50 8 0) ]
    , s7 (Delivered 50) )
  ; ( mk ~base:[ { g0 with wd = Some (at 60 8 0) } ] "timetable-withdrawn" []
    , s7 (Changed 60) )
  ; mk "delivery-withdrawn" [ rc ~wd:(at 70 8 0) Delivery (at 50 8 0) ], s7 Silent_miss
  ; ( mk "withdrawal-post-cutoff" [ rc ~wd:(at 120 8 0) Delivery (at 50 8 0) ]
    , s7 (Delivered 50) )
  ; mk "change-after-grace" [ rc Change (at 96 8 0) ], s7 Silent_miss
  ; ( mk
        "post-cutoff-noise"
        [ rc Delivery (at 50 8 0); rc Change (at 100 8 0); rc Exit (at 150 8 0) ]
    , s7 (Delivered 50) )
  ; mk "exit-acquired" [ rc Exit (at 60 8 0) ], s7 (Exited 60)
  ; ( mk "tie-exit-vs-delivery" [ rc Delivery (at 60 8 0); rc Exit (at 60 9 0) ]
    , s7 (Exited 60) )
  ; ( mk "time-travel-record" [ rc ~wd:(at 40 8 0) Delivery (at 50 8 0) ]
    , s7 (Unknown "time-travel record") )
  ; mk "backdated-change" [ rc Change (at 10 12 0) ], s7 (Changed 11)
  ; mk "known-delay-at-origin" [ rc Change (at 3 8 0) ], None
  ; mk "deferred-before-origin" [ rc (Guidance 100) (at 3 8 0) ], None
  ; ( mk
        ~base:[ rc (Guidance 100) (at 1 8 0); rc (Guidance 50) (at 3 8 0) ]
        "pulled-in-superseded"
        []
    , s7 Silent_miss )
  ; ( mk
        ~base:[ g0; rc ~wd:(at 5 8 0) (Guidance 40) (at 2 8 0) ]
        "withdrawn-erroneous-timetable"
        []
    , s7 Silent_miss )
  ; ( mk ~base:[ rc (Guidance 52) (at 7 10 0) ] "posted-at-10:00" []
    , Some (14, 52, Silent_miss) )
  ; ( mk ~base:[ rc (Guidance 52) (at 7 9 59) ] "posted-at-09:59" []
    , Some (7, 52, Silent_miss) )
  ; mk ~base:[] "no-timetable" [], None
  ]
;;

let () =
  (* Eligibility bounds: 30 and 45 days are inclusive; only Mondays qualify. *)
  let gm d = mk ~base:[ rc (Guidance d) (at 1 8 0) ] "b" [] in
  assert (eligible 7 (gm 37) && eligible 7 (gm 52));
  assert (
    (not (eligible 7 (gm 36))) && (not (eligible 7 (gm 53))) && not (eligible 8 (gm 52)));
  (* One locked origin, even when later Mondays are also eligible. *)
  assert (eligible 14 (mk "r" []) && Option.map fst (lock_origin (mk "r" [])) = Some 7);
  let noisy m =
    { m with recs = m.recs @ [ rc Exit (at 200 8 0); rc (Guidance 999) (at 300 8 0) ] }
  in
  List.iter
    (fun (m, exp) ->
       let got = run m in
       (match got with
        | None -> Printf.printf "%-30s not-at-risk\n" m.id
        | Some (o, d, l) ->
          Printf.printf
            "%-30s o=%d d=%d grace_end=%d end=%d %s\n"
            m.id
            o
            d
            (d + 45)
            (o + 90)
            (show l));
       if got <> exp then failwith ("expectation failed: " ^ m.id);
       (* Records after the endpoint cannot change the risk set or the label. *)
       if run (noisy m) <> got then failwith ("post-cutoff leak: " ^ m.id);
       match lock_origin m with
       | None -> ()
       | Some (o, g) ->
         (match lock_origin (truncate o m) with
          | Some (o', g') when o' = o && deadline g' = deadline g -> ()
          | _ -> failwith ("risk set uses future data: " ^ m.id));
         if run (truncate (o + 90) m) <> got
         then failwith ("label uses post-endpoint data: " ^ m.id))
    cases;
  let count p = List.length (List.filter (fun (m, _) -> p (run m)) cases) in
  let is f = function
    | Some (_, _, l) -> f l
    | None -> false
  in
  Printf.printf
    "summary: %d cases ok | delivery=%d change=%d silent=%d exit=%d unknown=%d \
     not-at-risk=%d\n"
    (List.length cases)
    (count
       (is (function
          | Delivered _ -> true
          | _ -> false)))
    (count
       (is (function
          | Changed _ -> true
          | _ -> false)))
    (count
       (is (function
          | Silent_miss -> true
          | _ -> false)))
    (count
       (is (function
          | Exited _ -> true
          | _ -> false)))
    (count
       (is (function
          | Unknown _ -> true
          | _ -> false)))
    (count (fun x -> x = None));
  print_endline
    "conventions: origin=first Monday, 30<=d-o<=45; grace_end=d+45<=o+90; both posted \
     and received <10:00 NY"
;;

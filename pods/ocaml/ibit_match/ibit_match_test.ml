(* Synthetic checks for Ibit_match: exact bins and labels, point-in-time features, the B0
   and B1 grids and policies, the shadow cohort, and chronological matching with its
   rejection funnel. Every tape, trigger and grid point is constructed here. *)

open Ibit_match
module A = Ibit_admit
module H = Hl_flow_shock

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

(* One-level book side worth [x] USD, and a five-level one at price [x], size 1 each. *)
let side x = [| { lpx = x; lsz = 1. } |]
let side5 x = Array.init 5 (fun _ -> { lpx = x; lsz = 1. })

let get = function
  | Ok x -> x
  | Error _ -> failwith "unexpected Error"
;;

let day = H.days_of_civil 2026 7 7 (* a Tuesday, slow era, EDT *)
let am = A.block_start_ms day A.Am
let pm = A.block_start_ms day A.Pm
let lo, hi = required_span day
let p0 = 100_000.

(* One tick per second at whole seconds. Default path: price alternates each minute between
   p0 and p0 e^(10 bp), so M60 = +/-10 bp and v = 10 bp (bin 3) everywhere. *)
let zigzag t = if t / 60_000 mod 2 = 0 then 10. else 0.

let make_tape ?(path = zigzag) ?(usd = fun _ -> 1_000.) ?(aggr = fun _ -> 1) () =
  let rec go t acc =
    if t > hi
    then List.rev acc
    else
      go
        (t + 1_000)
        ({ tk = t; px = p0 *. Float.exp (path t /. 1e4); usd = usd t; aggr = aggr t }
         :: acc)
  in
  get (tape ~lo ~hi (go lo []))
;;

let base = make_tape ()

let test_exact () =
  check "bin of 0.3 bp is 0 (floored at 1 bp)" (vol_bin 0.3 = 0);
  check "bin of 1 bp is 0" (vol_bin 1. = 0);
  check "bin just below 2 bp is 0" (vol_bin (Float.pred 2.) = 0);
  check "bin of 2 bp is 1" (vol_bin 2. = 1);
  check "bin of 1024 bp is 10" (vol_bin 1024. = 10);
  check "bin just below 1024 bp is 9" (vol_bin (Float.pred 1024.) = 9);
  let s =
    { sid = 0
    ; u = 0
    ; d = 1
    ; ssign = A.Up
    ; flow_usd = 1.
    ; ratio = 1.
    ; opp_prior = side 100.
    ; opp_now = side 80.
    ; fresh = true
    ; aligned = true
    }
  in
  check "ratio exactly 0.80 is replenished" (label s = Replenished);
  check
    "ratio just under 0.80 is depleted"
    (label { s with opp_now = side (Float.pred 80.) } = Depleted);
  check
    "ratio one rounding step above 0.80 is replenished"
    (label { s with opp_now = side (Float.succ 80.) } = Replenished);
  check
    "non-integer depths at exactly 0.80 are replenished"
    (label { s with opp_now = side 0.5; opp_prior = side 0.625 } = Replenished);
  (* The rounded product 0.8 x prior is just below 4/5 x prior here, so a rule that
     compares against that product would call this depth replenished; the exact rule, and
     PR 19's detector on the same case, call it depleted. *)
  let b = 0x1.43d70a3d70a26p+1 in
  check
    "label uses exact 4/5, not the rounded product 0.8 x prior"
    (label { s with opp_now = side5 (0.8 *. b); opp_prior = side5 b } = Depleted);
  check "zero refill is depleted" (label { s with opp_now = [||] } = Depleted);
  (* PR 19's own fixture (hl_flow_shock_test, asks_prior/asks_check at 4321aca): every
     check size is 0.80 of the prior size in decimal, so the depths are exactly 4/5, but
     the float sums land just below 4/5. The detector calls this replenished; so must the
     label. *)
  let lv lpx lsz = { lpx; lsz } in
  let asks_prior =
    [| lv 1018.53 9.720
     ; lv 1026.15 8.740
     ; lv 1041.45 6.365
     ; lv 1079.74 6.250
     ; lv 1091.42 0.110
    |]
  and asks_check =
    [| lv 1018.53 7.776
     ; lv 1026.15 6.992
     ; lv 1041.45 5.092
     ; lv 1079.74 5.000
     ; lv 1091.42 0.088
    |]
  in
  let fsum = Array.fold_left (fun a l -> a +. (l.lpx *. l.lsz)) 0. in
  check
    "decimal 4/5 book whose float sums fall below 4/5 is replenished (as PR 19)"
    (Float.fma 5. (fsum asks_check) (-4. *. fsum asks_prior) < 0.
     && label { s with opp_now = asks_check; opp_prior = asks_prior } = Replenished);
  let scale f = Array.map (fun l -> { l with lsz = l.lsz *. f }) asks_prior in
  let first_pred =
    Array.mapi
      (fun i l -> if i = 0 then { l with lsz = Float.pred l.lsz } else l)
      asks_check
  in
  let lab now = label { s with opp_now = now; opp_prior = asks_prior } in
  check
    "PR 19 cases: 0.79 and one size step below depleted, 0.81 and equal replenished"
    (lab (scale 0.79) = Depleted
     && lab first_pred = Depleted
     && lab (scale 0.81) = Replenished
     && lab asks_prior = Replenished);
  check
    "depth uses the best five levels only"
    (label
       { s with
         opp_now = Array.append asks_check [| lv 2000. 100. |]
       ; opp_prior = Array.append asks_prior [| lv 1. 1. |]
       }
     = Replenished
     && label { s with opp_now = Array.sub asks_check 0 4; opp_prior = asks_prior }
        = Depleted);
  (* Exact decimal cross-check: random two-decimal prices and three-decimal sizes, with the
     check at 0.80 of the prior in decimal (size x 4/5 exact in thousandths), or one
     thousandth either side. *)
  Random.init 19;
  let agree = ref true in
  for _ = 1 to 2_000 do
    let px () =
      float_of_string (Printf.sprintf "%d.%02d" (1000 + Random.int 200) (Random.int 100))
    in
    let pxs = Array.init 5 (fun _ -> px ()) in
    let k = Array.init 5 (fun _ -> 5 * (1 + Random.int 2000)) in
    let shift = Random.int 3 - 1 in
    let th n = float_of_string (Printf.sprintf "%d.%03d" (n / 1000) (n mod 1000)) in
    let prior = Array.mapi (fun i p -> lv p (th k.(i))) pxs in
    let now =
      Array.mapi (fun i p -> lv p (th ((k.(i) * 4 / 5) + if i = 0 then shift else 0))) pxs
    in
    let l = label { s with opp_now = now; opp_prior = prior } in
    if l <> if shift < 0 then Depleted else Replenished then agree := false
  done;
  check "label decides 2,000 decimal books at and beside 0.80 exactly" !agree
;;

let test_features () =
  let t = am + 600_500 in
  check
    "price uses the last tick known by t"
    (price base t = Some (p0 *. Float.exp (zigzag (t - 500) /. 1e4)));
  check
    "zigzag momentum is 10 bp in magnitude"
    (match m60 base t with
     | Some m -> Float.abs (Float.abs m -. 10.) < 1e-9
     | None -> false);
  check
    "zigzag volatility is 10 bp, bin 3"
    (match vol base t with
     | Some v -> Float.abs (v -. 10.) < 1e-9 && vol_bin v = 3
     | None -> false);
  check
    "price outside the declared span is None"
    (price base (lo - 1) = None && price base (hi + 1) = None);
  (* A tape with one tick: age 6 s inclusive, then stale. *)
  let one =
    get (tape ~lo:0 ~hi:100_000 [ { tk = 10_000; px = 5.; usd = 1.; aggr = 1 } ])
  in
  check "price aged exactly 6 s is fresh" (price one 16_000 = Some 5.);
  check "price aged 6.001 s is stale" (price one 16_001 = None);
  check "price before the first tick is None" (price one 9_999 = None);
  (* Window (t - 60 s, t]: a tick at t - 60 s is out, at t is in. *)
  let w =
    get
      (tape
         ~lo:0
         ~hi:200_000
         [ { tk = 40_000; px = 1.; usd = 7.; aggr = 1 }
         ; { tk = 100_000; px = 1.; usd = 3.; aggr = -1 }
         ])
  in
  check "flow excludes t - 60 s and includes t" (f60 w 100_000 = -3.);
  check "flow includes a tick just inside the window" (f60 w 99_999 = 7.);
  check "imbalance is F/A" (v60 w 100_000 = Some (-1.));
  check "imbalance with no notional is None" (v60 w 170_000 = None);
  (* Volatility needs all 15 one-minute returns: remove 10 s of ticks 7 minutes back. *)
  let gap = am + 3_600_000 in
  let holed =
    let ticks =
      List.filter
        (fun x -> x.tk < gap - (7 * 60_000) - 10_000 || x.tk > gap - (7 * 60_000))
        (List.init
           (((hi - lo) / 1_000) + 1)
           (fun i ->
              let t = lo + (i * 1_000) in
              { tk = t; px = p0 *. Float.exp (zigzag t /. 1e4); usd = 1_000.; aggr = 1 }))
    in
    get (tape ~lo ~hi ticks)
  in
  check "one missing minute return voids v" (vol holed gap = None);
  check "the same instant has v on the full tape" (Option.is_some (vol base gap));
  (* Flat price: v = 0, so normalization uses the 1 bp floor. *)
  let flat = make_tape ~path:(fun _ -> 0.) () in
  check "flat tape has v = 0" (vol flat (am + 60_000) = Some 0.);
  check "vol_floor 0 = 1" (vol_floor 0. = 1.);
  let sx =
    { sid = 1
    ; u = am + 600_000
    ; d = am + 612_000
    ; ssign = A.Up
    ; flow_usd = 4e6
    ; ratio = 32.
    ; opp_prior = side 10.
    ; opp_now = side 1.
    ; fresh = true
    ; aligned = true
    }
  in
  (match structural_features flat sx with
   | Some f ->
     check
       "trigger quantities use max(v(u), 1 bp)"
       (f.mom = 0. && f.ret = 0. && f.dbin = 0)
   | None -> check "flat structural features exist" false);
  let errs =
    [ tape
        ~lo:0
        ~hi:10
        [ { tk = 5; px = 1.; usd = 1.; aggr = 1 }
        ; { tk = 4; px = 1.; usd = 1.; aggr = 1 }
        ]
    ; tape ~lo:0 ~hi:10 [ { tk = 5; px = Float.nan; usd = 1.; aggr = 1 } ]
    ; tape ~lo:0 ~hi:10 [ { tk = 5; px = 1.; usd = 1.; aggr = 0 } ]
    ; tape ~lo:0 ~hi:10 [ { tk = 11; px = 1.; usd = 1.; aggr = 1 } ]
    ; tape ~lo:0 ~hi:H.embargo_ms []
    ]
  in
  check
    "tape rejects unsorted, nonfinite, unsigned, out-of-span and embargoed input"
    (List.map
       (function
         | Error e -> tape_error_name e
         | Ok _ -> "ok")
       errs
     = [ "unsorted_tick index=1"
       ; "bad_tick index=0"
       ; "bad_tick index=0"
       ; "outside_span index=0"
       ; "bad_span"
       ])
;;

(* Momentum and volatility measured at u and at d can disagree: a large one-minute return
   enters the trailing volatility between them. *)
let test_decision_time_bin () =
  let u = am + 3_600_000 in
  let d = u + 12_000 in
  let jump = u - 60_000 + 6_000 in
  (* Price steps up 400 bp at [jump] for one minute; M60(d - 60 s) sees it, M60(u - 60 s)
     does not, and no later lag up to 15 minutes reaches past the step before u. *)
  let path t = zigzag t +. if t >= jump && t < jump + 60_000 then 400. else 0. in
  let tp = make_tape ~path () in
  let vu = Option.get (vol tp u)
  and vd = Option.get (vol tp d) in
  check "trailing volatility differs in bin between u and d" (vol_bin vu <> vol_bin vd);
  let sx =
    { sid = 7
    ; u
    ; d
    ; ssign = A.Up
    ; flow_usd = 4e6
    ; ratio = 20.
    ; opp_prior = side 100.
    ; opp_now = side 10.
    ; fresh = true
    ; aligned = true
    }
  in
  let f = Option.get (structural_features tp sx) in
  check "structural bin is the decision-time bin" (f.dbin = vol_bin vd);
  check
    "momentum is normalized by max(v(u), 1 bp)"
    (f.mom = Option.get (m60 tp u) /. vol_floor vu);
  (* Grid candidates in each bin: only the decision-time bin matches. *)
  let c_u = { t = d - 2_000_000; sign = A.Up; bin = Some (vol_bin vu) } in
  let c_d = { t = d + 3_000_000; sign = A.Up; bin = Some (vol_bin vd) } in
  let r =
    get (match_session registered tp ~day ~s:[ sx ] ~b0:[ c_u; c_d ] ~b1:[] ~r:[])
  in
  let x = List.hd r.results in
  check
    "B0 matches the candidate in the decision-time bin"
    (match x.b0.pairing with
     | Matched m -> m.ctime = c_d.t
     | Unmatched _ -> false)
;;

let test_grid () =
  (* An upward step of 50 bp at 11:00 ET: B0 qualifies (|M60| = 60 >= v) for the next
     minute only in the up direction. *)
  let step = am + (85 * 60_000) in
  let path t = zigzag t +. if t >= step then 50. else 0. in
  let tp = make_tape ~path () in
  let pts, tl = get (grid B0 tp ~day) in
  check "grid evaluates every second of both blocks" (tl.evaluated = 2 * 11_100);
  check
    "grid tally partitions the seconds"
    (tl.evaluated
     = tl.no_momentum + tl.no_vol + tl.below_rule + tl.qualifying_up + tl.qualifying_down
    );
  check "warm-up is covered by the required span" (tl.no_momentum = 0 && tl.no_vol = 0);
  check
    "B0 fires up after the step"
    (List.exists (fun p -> p.t = step && p.sign = A.Up) pts);
  check "B0 points carry a bin" (List.for_all (fun p -> Option.is_some p.bin) pts);
  check "B0 points lie inside blocks" (List.for_all (fun p -> A.block_of p.t <> None) pts);
  (* B1 threshold: 60 ticks per window; $50,000 each is exactly $3M. *)
  let at usd = make_tape ~usd:(fun _ -> usd) () in
  let _, t3 = get (grid B1 (at 50_000.) ~day) in
  check "B1 at exactly $3M qualifies" (t3.qualifying_up = t3.evaluated);
  let _, t2 = get (grid B1 (at 49_999.99) ~day) in
  check "B1 just below $3M does not" (t2.below_rule = t2.evaluated);
  let ps, _ =
    get (grid B1 (make_tape ~usd:(fun _ -> 50_000.) ~aggr:(fun _ -> -1) ()) ~day)
  in
  check "B1 sell flow is a Down point" (List.for_all (fun p -> p.sign = A.Down) ps);
  let short = get (tape ~lo:(lo + 1_000) ~hi []) in
  check
    "grid refuses a tape short of the required span"
    (Result.is_error (grid B0 short ~day))
;;

let test_policy () =
  let u = get (A.universe [ day ]) in
  let dn = { t = am + 1_000_000; sign = A.Down; bin = Some 3 } in
  let up = { t = am + 1_300_000; sign = A.Up; bin = Some 3 } in
  let up2 = { t = am + 2_200_000; sign = A.Up; bin = Some 3 } in
  let adm pc =
    List.map
      (fun (a : A.admission) -> a.conf.decision_ms)
      (get (policy pc u [ dn; up; up2 ])).admitted
  in
  check
    "all-sign cooldown: a sell point blocks the buy 5 minutes later"
    (adm All_sign = [ up2.t ]);
  check "buy-only cooldown admits that buy" (adm Buy_only = [ up.t ]);
  let pm1 = { t = pm + 60_000; sign = A.Up; bin = None } in
  check
    "first buy per block, no replacement"
    (List.length
       (get (policy All_sign u [ up2; pm1; { pm1 with t = pm + 2_000_000 } ])).admitted
     = 2)
;;

let trig ?(fresh = true) ?(aligned = true) ?(flow = 4e6) ?(ratio = 20.) ?(now = 90.) sid u
  =
  { sid
  ; u
  ; d = u + 12_000
  ; ssign = A.Up
  ; flow_usd = flow
  ; ratio
  ; opp_prior = side 100.
  ; opp_now = side now
  ; fresh
  ; aligned
  }
;;

let test_shadow () =
  let t0 = am + 1_000_000 in
  let xs =
    [ trig 1 t0
    ; trig 2 (t0 + 30_000) (* inside cooldown either way *)
    ; trig 3 (t0 + 65_000) (* cooldown from u ends at +60 s, from d at +72 s *)
    ; trig ~fresh:false 4 (t0 + 200_000)
    ; trig 5 (t0 + 201_000) ~now:80. (* stale check above did not start a cooldown *)
    ; trig ~aligned:false 6 (t0 + 400_000)
    ; trig ~flow:2_999_999. 7 (t0 + 500_000)
    ; trig ~ratio:15.99 8 (t0 + 600_000)
    ; trig 9 (t0 + 700_000) ~now:79.
    ]
  in
  let kept, dropped = get (shadow Anchor_check xs) in
  check
    "anchor at check: retained 1, 5, 9"
    (List.map (fun (s, _) -> s.sid) kept = [ 1; 5; 9 ]);
  check
    "drops carry reasons"
    (List.map (fun (s, w) -> s.sid, shadow_drop_name w) dropped
     = [ 2, "suppressed"
       ; 3, "suppressed"
       ; 4, "not_fresh"
       ; 6, "not_aligned"
       ; 7, "below_trigger"
       ; 8, "below_trigger"
       ]);
  check
    "labels: 0.90 and 0.80 replenished, 0.79 depleted"
    (List.map snd kept = [ Replenished; Replenished; Depleted ]);
  let kept_t, _ = get (shadow Anchor_trigger xs) in
  check
    "anchor at trigger also retains 3"
    (List.map (fun (s, _) -> s.sid) kept_t = [ 1; 3; 5; 9 ]);
  check
    "unsorted triggers are an error"
    (shadow Anchor_check [ trig 1 t0; trig 2 (t0 - 1) ] = Error (Shadow_unsorted 2));
  check
    "nonpositive depth is an error"
    (shadow Anchor_check [ { (trig 1 t0) with opp_prior = side 0. } ]
     = Error (Bad_structural 1));
  check
    "empty prior side is an error"
    (shadow Anchor_check [ { (trig 1 t0) with opp_prior = [||] } ]
     = Error (Bad_structural 1))
;;

let s_ev ?(ratio = 20.) ?(flow = 4e6) sid d =
  { sid
  ; u = d - 12_000
  ; d
  ; ssign = A.Up
  ; flow_usd = flow
  ; ratio
  ; opp_prior = side 100.
  ; opp_now = side 40.
  ; fresh = true
  ; aligned = true
  }
;;

let r_ev ?(ratio = 20.) ?(flow = 4e6) sid d =
  { (s_ev ~ratio ~flow sid d) with opp_now = side 95. }
;;

let pt t = { t; sign = A.Up; bin = Some 3 }

let matched_t c =
  match c.pairing with
  | Matched m -> Some m.ctime
  | Unmatched _ -> None
;;

let reason c =
  match c.pairing with
  | Unmatched w -> unmatched_name w
  | Matched _ -> "matched"
;;

let run ?(cfg = registered) ?(b0 = []) ?(b1 = []) ?(r = []) s =
  get (match_session cfg base ~day ~s ~b0 ~b1 ~r)
;;

let test_baseline_matching () =
  let d = am + 5_000_000 in
  let h = holding_ms in
  (* Equidistant candidates just outside the holding interval: earlier wins. *)
  let rep = run ~b0:[ pt (d + h + 1); pt (d - h - 1) ] [ s_ev 1 d ] in
  let x = List.hd rep.results in
  check "equal clock distance: earlier control wins" (matched_t x.b0 = Some (d - h - 1));
  check
    "earlier control is reported as Earlier"
    (rep.b0_counts.earlier = 1 && rep.b0_counts.later = 0);
  (* Candidates touching the closed holding interval overlap it. *)
  let rep = run ~b0:[ pt (d + h); pt (d - h); pt (d + 100) ] [ s_ev 1 d ] in
  check
    "touching or inside the S holding is excluded"
    (reason (List.hd rep.results).b0 = "emptied_at_overlap");
  (* No reuse and no overlap with earlier matches within a comparator. *)
  let d2 = d + 2_000_000 in
  let c = d + 1_000_000 in
  let rep = run ~b0:[ pt c ] [ s_ev 1 d; s_ev 2 d2 ] in
  check
    "a matched control is not reused"
    (List.map (fun x -> reason x.b0) rep.results = [ "matched"; "emptied_at_reuse" ]);
  let rep = run ~b0:[ pt c; pt (c + 60_000) ] [ s_ev 1 d; s_ev 2 d2 ] in
  check
    "a control overlapping an earlier match is excluded"
    (List.map (fun x -> reason x.b0) rep.results = [ "matched"; "emptied_at_overlap" ]);
  (* All S holdings versus the S event's own. *)
  let near_s2 = d2 - 200_000 in
  let rep = run ~b0:[ pt near_s2 ] [ s_ev 1 d; s_ev 2 d2 ] in
  check
    "all-S convention excludes a control inside another S holding"
    (matched_t (List.hd rep.results).b0 = None);
  let rep =
    run
      ~cfg:{ registered with s_overlap = Own_holding }
      ~b0:[ pt near_s2 ]
      [ s_ev 1 d; s_ev 2 d2 ]
  in
  check
    "own-holding convention allows it"
    (matched_t (List.hd rep.results).b0 = Some near_s2);
  (* Cell and bin filters. *)
  let rep = run ~b0:[ pt (pm + 100_000) ] [ s_ev 1 d ] in
  check
    "other block: emptied at cell"
    (reason (List.hd rep.results).b0 = "emptied_at_cell");
  let rep = run ~b0:[ { (pt (d + 2_000_000)) with sign = A.Down } ] [ s_ev 1 d ] in
  check
    "other direction: emptied at cell"
    (reason (List.hd rep.results).b0 = "emptied_at_cell");
  let rep = run ~b0:[ { (pt (d + 2_000_000)) with bin = Some 4 } ] [ s_ev 1 d ] in
  check "other bin: emptied at bin" (reason (List.hd rep.results).b0 = "emptied_at_bin");
  let rep = run ~b1:[ { (pt (d + 2_000_000)) with bin = None } ] [ s_ev 1 d ] in
  check
    "unbinned B1 point never matches"
    (reason (List.hd rep.results).b1 = "emptied_at_bin");
  let x =
    List.hd (run ~b0:[ pt (d + 2_000_000); pt (d - 3_000_000) ] [ s_ev 1 d ]).results
  in
  check
    "funnel counts survivors"
    (x.b0.funnel
     = { in_cell = 2; in_bin = 2; unused = 2; non_overlapping = 2; within_calipers = 2 });
  check "nearest clock distance wins" (matched_t x.b0 = Some (d + 2_000_000))
;;

let test_r_matching () =
  let d = am + 5_000_000 in
  (* Same phase of the two-minute zigzag as the S event, so momentum and the
     trigger-to-check return are identical and only flow, ratio and clock differ. *)
  let align t = t + ((((d - t) mod 120_000) + 120_000) mod 120_000) in
  let same = align (d + 3_000_000) in
  let near = align (d - 1_000_000) in
  let rep = run ~r:[ r_ev 10 same ~flow:8e6 ] [ s_ev 1 d ] in
  check
    "flow exactly 2x is within the caliper"
    (matched_t (List.hd rep.results).r = Some same);
  let rep = run ~r:[ r_ev 10 same ~flow:(Float.succ 8e6) ] [ s_ev 1 d ] in
  check
    "flow just over 2x fails the caliper"
    (reason (List.hd rep.results).r = "emptied_at_caliper");
  let rep = run ~r:[ r_ev 10 same ~ratio:40. ] [ s_ev 1 d ] in
  check
    "ratio exactly 2x is within the caliper"
    (matched_t (List.hd rep.results).r = Some same);
  let rep = run ~r:[ r_ev 10 same ~ratio:9.99 ] [ s_ev 1 d ] in
  check
    "ratio under half fails the caliper"
    (reason (List.hd rep.results).r = "emptied_at_caliper");
  (* The opposite zigzag phase flips normalized momentum: a difference of 2 > 1. *)
  let rep = run ~r:[ r_ev 10 (same + 60_000) ] [ s_ev 1 d ] in
  check
    "momentum difference 2 fails the caliper"
    (reason (List.hd rep.results).r = "emptied_at_caliper");
  let rep = run ~r:[ r_ev 10 same ] [ s_ev 1 d ] in
  check "equal momentum passes" (matched_t (List.hd rep.results).r = Some same);
  (* Distance: the closer flow beats the closer clock. *)
  let rep = run ~r:[ r_ev 10 near ~flow:7e6; r_ev 11 same ~flow:4.1e6 ] [ s_ev 1 d ] in
  check "smallest H-1 distance wins" (matched_t (List.hd rep.results).r = Some same);
  (* Exact tie: mirror-image clock offsets (20 zigzag cycles) with identical features. *)
  let a = d - 2_400_000
  and b = d + 2_400_000 in
  let rep = run ~r:[ r_ev 11 b; r_ev 10 a ] [ s_ev 1 d ] in
  let x = List.hd rep.results in
  check "distance tie: earlier control wins" (matched_t x.r = Some a);
  check
    "R distance is the clock term alone"
    (match x.r.pairing with
     | Matched m ->
       Float.abs (m.dist -. ((2_400_000. /. float_of_int block_ms) ** 2.)) < 1e-12
     | Unmatched _ -> false);
  check
    "R ids are echoed"
    (match x.r.pairing with
     | Matched m -> m.cid = 10
     | Unmatched _ -> false);
  (* R candidates also obey reuse and the S holdings. *)
  let rep = run ~r:[ r_ev 10 same ] [ s_ev 1 d; s_ev 2 (d + 6_000_000) ] in
  check
    "an R control is not reused"
    (List.map (fun x -> reason x.r) rep.results = [ "matched"; "emptied_at_reuse" ]);
  let rep = run ~r:[ r_ev 10 (align (d + 200_000)) ] [ s_ev 1 d ] in
  check
    "an R control inside the S holding is excluded"
    (reason (List.hd rep.results).r = "emptied_at_overlap");
  (* Errors. *)
  let bad = match_session registered base ~day in
  check
    "R input must be replenished"
    (bad ~s:[ s_ev 1 d ] ~b0:[] ~b1:[] ~r:[ s_ev 9 same ] = Error (R_not_replenished 9));
  check
    "S input must be depleted"
    (bad ~s:[ r_ev 1 d ] ~b0:[] ~b1:[] ~r:[] = Error (S_not_depleted 1));
  check
    "S input must be a buy"
    (bad ~s:[ { (s_ev 1 d) with ssign = A.Down } ] ~b0:[] ~b1:[] ~r:[]
     = Error (S_not_buy 1));
  check
    "S input must be sorted"
    (bad ~s:[ s_ev 1 d; s_ev 2 (d - 1) ] ~b0:[] ~b1:[] ~r:[] = Error (S_unsorted 2));
  check
    "duplicate S ids are an error"
    (bad ~s:[ s_ev 1 d; s_ev 1 (d + 1) ] ~b0:[] ~b1:[] ~r:[] = Error (Duplicate_sid 1));
  check
    "S outside the session is an error"
    (bad ~s:[ s_ev 1 (am - 1) ] ~b0:[] ~b1:[] ~r:[] = Error (S_outside_session 1));
  check
    "grid point outside blocks is an error"
    (bad ~s:[] ~b0:[ pt (pm + block_ms) ] ~b1:[] ~r:[]
     = Error (Point_outside_session (pm + block_ms)));
  let short = get (tape ~lo:(lo + 1_000) ~hi []) in
  check
    "matching refuses a tape short of the required span"
    (match_session registered short ~day ~s:[] ~b0:[] ~b1:[] ~r:[]
     = Error (Tape_short_for day))
;;

(* B0 and B1 never see depth, ratio or depletion: changing them on S leaves the baseline
   matches unchanged, while R matching, which uses flow and ratio, moves. *)
let test_isolation () =
  let d = am + 5_000_000 in
  let align t = t + ((((d - t) mod 120_000) + 120_000) mod 120_000) in
  let b0 = [ pt (d + 2_000_000); pt (d - 2_500_000) ]
  and b1 = [ pt (d - 900_000); pt (d + 4_000_000) ] in
  let r10 = align (d + 1_800_000)
  and r11 = align (d + 3_000_000) in
  let r = [ r_ev 10 r10 ~ratio:20.; r_ev 11 r11 ~ratio:39. ] in
  let one s = List.hd (run ~b0 ~b1 ~r [ s ]).results in
  let a = one (s_ev 1 d) in
  let z =
    one { (s_ev 1 d ~ratio:38. ~flow:3.1e6) with opp_prior = side 9e9; opp_now = side 1. }
  in
  check "baseline matches ignore S depth, ratio and flow" (a.b0 = z.b0 && a.b1 = z.b1);
  check
    "R matching uses flow and ratio"
    (matched_t a.r = Some r10 && matched_t z.r = Some r11);
  let rep = run ~b0 ~b1 ~r [ s_ev 1 d ] in
  check
    "support event mirrors the pairings"
    (rep.support
     = [ { Ibit_support.eid = 1; date = day; b0 = true; b1 = true; r = true } ]);
  check
    "counts total the S events"
    (rep.r_counts.matched = 1 && rep.b0_counts.later = 1 && rep.b1_counts.earlier = 1);
  check "unmatched reasons list every kind" (List.length rep.r_counts.unmatched = 7);
  (* S whose decision-time volatility is missing: every comparator says so. *)
  let gap_tape =
    let d' = d in
    let ticks =
      List.init (((hi - lo) / 1_000) + 1) (fun i -> lo + (i * 1_000))
      |> List.filter (fun t -> t < d' - 420_000 - 10_000 || t > d' - 420_000)
      |> List.map (fun t ->
        { tk = t; px = p0 *. Float.exp (zigzag t /. 1e4); usd = 1_000.; aggr = 1 })
    in
    get (tape ~lo ~hi ticks)
  in
  let x =
    List.hd
      (get (match_session registered gap_tape ~day ~s:[ s_ev 1 d ] ~b0 ~b1 ~r)).results
  in
  check
    "unbinned S is reported for every comparator"
    (List.map reason [ x.b0; x.b1; x.r ] = [ "s_unbinned"; "s_unbinned"; "s_unbinned" ])
;;

let () =
  check "block length is 185 minutes" (pm - am = block_ms);
  check "holding is 5 s + 12 min" (holding_ms = 725_000);
  test_exact ();
  test_features ();
  test_decision_time_bin ();
  test_grid ();
  test_policy ();
  test_shadow ();
  test_baseline_matching ();
  test_r_matching ();
  test_isolation ();
  if !failures > 0
  then (
    Printf.printf "%d FAILED\n" !failures;
    exit 1)
;;

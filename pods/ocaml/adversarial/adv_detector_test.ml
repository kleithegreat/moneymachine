(* Generated metamorphic cases for the registered shock detector (Hl_flow_shock) under the
   H-1 configuration: random synthetic books and fills blocks with delayed, reordered and
   missing receipts, then input permutation, exact and later-known duplicates, never-known
   copies, chunk flushes and whole-day translation, each of which must leave the shocks and
   per-trigger traces unchanged. Hostile values fed past the parser close the file. *)
open Adv
open Adv_hl

let test_coverage () =
  let cands, shocks, stale, refilled =
    List.fold_left
      (fun (c, s, st, r) w ->
         let _, _, (t : H.dtally) = detect w in
         ( c + t.candidates
         , s + t.shocks
         , st + t.stale_prior + t.no_check_book
         , r + t.refilled ))
      (0, 0, 0, 0)
      worlds
  in
  Printf.printf
    "info  %d worlds: %d candidates, %d shocks, %d stale outcomes, %d refilled\n"
    n_worlds
    cands
    shocks
    stale
    refilled;
  check
    "generated worlds exercise triggers, confirmations, staleness and refills"
    (cands >= 50 && shocks >= 10 && stale >= 10 && refilled >= 5)
;;

let all_worlds name f =
  let bad = List.filteri (fun _ w -> not (f w)) worlds in
  check
    (Printf.sprintf "%s (%d/%d worlds)" name (n_worlds - List.length bad) n_worlds)
    (bad = [])
;;

let test_metamorphic () =
  let st = rng "detector-metamorphic" in
  all_worlds "any input permutation gives the same shocks and traces" (fun w ->
    let base = result w in
    List.for_all (fun _ -> result (shuffle st w) = base) [ 1; 2; 3 ]);
  all_worlds "exact copies of fills give the same shocks and traces" (fun w ->
    result (shuffle st (w @ trades w)) = result w);
  all_worlds
    "random adjacent duplicates of any record give the same shocks and traces"
    (fun w -> result (duplicate_some st w) = result w);
  (* A copy known after the world's last record would extend the stream past a pending
     deadline, which is new information; copies stay inside the observed span. *)
  all_worlds
    "later-known retransmissions of fills give the same shocks and traces"
    (fun w ->
       let last =
         List.fold_left
           (fun m r -> Option.fold ~none:m ~some:(max m) (H.known_ms ~lag_ms:0 r))
           min_int
           w
       in
       let late =
         List.filter_map
           (function
             | H.Trade t ->
               Option.bind t.receipt_ms (fun r ->
                 let k = max t.event_ms r + 1 + Random.State.int st 30_000 in
                 if k < last then Some (H.Trade { t with receipt_ms = Some k }) else None)
             | H.Book _ -> None)
           w
       in
       result (w @ late) = result w);
  all_worlds "never-known copies of every record change nothing" (fun w ->
    let ghost =
      List.map
        (function
          | H.Trade t -> H.Trade { t with receipt_ms = None }
          | H.Book b -> H.Book { b with breceipt_ms = None })
        w
    in
    result (shuffle st (w @ ghost)) = result w);
  all_worlds "flushing at random group boundaries equals one detect" (fun w ->
    let s, tr = chunked st w in
    (s, tr) = result w);
  all_worlds "translating by whole UTC days translates shocks and traces" (fun w ->
    let k = (1 + Random.State.int st 30) * day in
    let s, tr = result w in
    result (List.map (shift_record k) w)
    = (List.map (shift_shock k) s, List.map (shift_trace k) tr))
;;

let finite_shock (s : H.shock) =
  List.for_all
    Float.is_finite
    [ s.signed_usd
    ; s.ratio
    ; s.opp_prior_usd
    ; s.opp_now_usd
    ; s.imbalance_now
    ; s.mid
    ; s.spread_bps
    ]
;;

(* Hostile values handed straight to [detect] (the parsers refuse them, so these are
   defense in depth): a shock must never carry a nonfinite quantity, and a single poisoned
   print must not stop the detector from seeing a later, clean window. *)
let test_hostile_records () =
  let poisoned px sz at =
    match trade at (Some at) 999_999 H.Buy 0. with
    | H.Trade t -> H.Trade { t with px; sz }
    | r -> r
  in
  let with_shocks =
    List.filter
      (fun w ->
         let s, _, _ = detect w in
         s <> [])
      worlds
  in
  List.iter
    (fun (name, px, sz, owned) ->
       let finite =
         List.for_all
           (fun w ->
              match detect w with
              | (s : H.shock) :: _, _, _ ->
                let shocks, _, _ = detect (w @ [ poisoned px sz (s.trigger_ms - 1) ]) in
                List.for_all finite_shock shocks
              | [], _, _ -> true)
           with_shocks
       in
       let n = Printf.sprintf "%s print fed directly: every shock finite" name in
       if owned then known ~pr:"PR19 hl-detector" n finite else check n finite)
    [ "NaN price", nan, 1., false
    ; "NaN size", 100., nan, false
    ; "infinite size", 100., infinity, true
    ; "negative size", 100., -1e9, false
    ; "zero price", 0., 1e9, false
    ; "huge size", 100., 1e300, false
    ];
  (* A NaN print five minutes before a shock: once it has left the 60 s window the later
     shock must be seen as without it. *)
  let survives =
    List.for_all
      (fun w ->
         match detect w with
         | (s : H.shock) :: _, _, _ ->
           let shocks, _, _ = detect (w @ [ poisoned nan 1. (s.trigger_ms - 300_000) ]) in
           List.exists (fun (x : H.shock) -> x.decision_ms = s.decision_ms) shocks
         | [], _, _ -> true)
      with_shocks
  in
  known
    ~pr:"PR19 hl-detector"
    "a NaN print fed directly 5 min earlier does not hide a later shock"
    survives;
  let rel a b = Float.abs (a -. b) <= 1e-9 *. Float.max 1. (Float.abs b) in
  let same_shocks a b =
    List.length a = List.length b
    && List.for_all2
         (fun (x : H.shock) (y : H.shock) ->
            x.decision_ms = y.decision_ms
            && x.trigger_ms = y.trigger_ms
            && x.sign = y.sign
            && rel x.signed_usd y.signed_usd
            && rel x.ratio y.ratio)
         a
         b
  in
  (* +X and -X added to the trigger's own block leave the spec's net flow, and the set of
     evaluated groups, unchanged for any finite X. *)
  List.iter
    (fun x ->
       let ok =
         List.for_all
           (fun w ->
              match detect w with
              | [], _, _ -> true
              | (s : H.shock) :: _, _, _ ->
                let u = s.trigger_ms in
                let pair =
                  [ trade (u - 100) (Some u) 900_001 H.Buy x
                  ; trade (u - 100) (Some u) 900_002 H.Sell x
                  ]
                in
                same_shocks (fst (result (w @ pair))) (fst (result w)))
           worlds
       in
       let name =
         Printf.sprintf "offsetting $%g pair in the trigger block changes no shock" x
       in
       if x <= 1e12 then check name ok else known ~pr:"PR19 hl-detector" name ok)
    [ 1e9; 1e12; 1e22; 1e300 ];
  let zero_book =
    match book (utc 2026 6 1 14 0) (Some (utc 2026 6 1 14 0)) ~bid:1e6 ~ask:1e6 with
    | H.Book b ->
      H.Book
        { b with
          bids = Array.mapi (fun i l -> if i = 0 then { l with H.lsz = 0. } else l) b.bids
        }
    | r -> r
  in
  let _, _, t = detect [ zero_book ] in
  check "a zero-size best level makes the book bad_book" (t.bad_book = 1)
;;

let () =
  test_coverage ();
  test_metamorphic ();
  test_hostile_records ();
  finish "adv_detector"
;;

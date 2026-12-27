(* Thirteenf_pairs (PR23) under generated synthetic disclosures: invented CIKs, CUSIPs, issuers and families, all
   filed in early 2025. Decisions are a function of the set of disclosures and the family lookup, so reordering,
   exact copies, mirrored directions and renamed families must move them only in the ways stated; the percent
   check must agree with brute force; the protected-window boundary must hold to the second. *)

open Adv13f
module T = Thirteenf
module P = Thirteenf_pairs

let day = 86400
let et date h = Result.get_ok (T.utc_of_eastern date h 0 0)
let t0 = et "2025-02-10" 10
let issuers = [ "ISS-1"; "ISS-2"; "ISS-3"; "ISS-4" ]

let cusip_of iss alt =
  Printf.sprintf "C%s%s0000" (String.sub iss 4 1) (if alt then "B" else "A")
;;

let acc_n = ref 0

let sub ?(amend = false) ~cik ~lo ~hi () =
  incr acc_n;
  let basis = if lo = hi then T.Local_receipt else T.Filing_date_proxy in
  { T.accession = Printf.sprintf "0009999999-25-%06d" !acc_n
  ; cik = Printf.sprintf "%010d" cik
  ; submission_type = (if amend then "13F-HR/A" else "13F-HR")
  ; period = "2024-12-31"
  ; filing_date = String.sub (T.iso_of_utc hi) 0 10
  ; report_type = T.Holdings_report
  ; amendment =
      (if amend then T.Amendment { number = Some 1; kind = T.Restatement } else T.Original)
  ; file_number = ""
  ; crd = ""
  ; availability = { T.basis; lo; hi }
  ; edgar_accepted = None
  ; local_received = (if basis = T.Local_receipt then Some lo else None)
  ; s_flags = []
  }
;;

type world =
  { ds : P.disclosure list
  ; fams : (string * string) list
  }

let gen st =
  let n = 8 + Random.State.int st 17 in
  let nf = 2 + Random.State.int st 6 in
  let fams =
    List.init n (fun i ->
      Printf.sprintf "%010d" (i + 1), Printf.sprintf "F%d" (1 + Random.State.int st nf))
  in
  let dir () = pick st [ P.Increase; P.Increase; P.Decrease; P.Decrease; P.Unchanged ] in
  let filing ?amend cik =
    let lo = t0 + Random.State.int st (20 * day) in
    let hi = if Random.State.int st 5 = 0 then lo + Random.State.int st day else lo in
    let s = sub ?amend ~cik ~lo ~hi () in
    List.concat_map
      (fun iss ->
         if Random.State.int st 10 < 6
         then (
           let d = dir () in
           let row alt =
             { P.sub = s; cusip = cusip_of iss alt; issuer = Some iss; direction = d }
           in
           if Random.State.int st 6 = 0 then [ row false; row true ] else [ row false ])
         else [])
      issuers
  in
  let ds =
    List.concat
      (List.init n (fun i ->
         filing (i + 1)
         @ if Random.State.int st 8 = 0 then filing ~amend:true (i + 1) else []))
  in
  { ds; fams }
;;

let cfg ?(clock = P.Known_at) () =
  { P.clock
  ; threshold = 2
  ; decide_from = t0 - day
  ; decide_until = t0 + (42 * day)
  ; outcome_span = 7 * day
  }
;;

let build ?clock w =
  P.build (cfg ?clock ()) ~families:(P.families_known_since ~known_at:min_int w.fams) w.ds
;;

(* An event with its row counts erased: what exact copies of rows may change. *)
let no_rows (e : P.event) =
  { e with rows = 0; families = List.map (fun f -> { f with P.f_rows = 0 }) e.families }
;;

let swap_votes (v : P.votes) = { v with up = v.down; down = v.up }

let mirror_dir = function
  | P.Increase -> P.Decrease
  | P.Decrease -> P.Increase
  | P.Unchanged -> P.Unchanged
;;

let mirror_event (e : P.event) =
  { e with
    side =
      (match e.side with
       | P.Up -> P.Down
       | P.Down -> P.Up)
  ; breadth = swap_votes e.breadth
  ; outcome =
      (match e.outcome with
       | P.Positive -> P.Negative
       | P.Negative -> P.Positive
       | o -> o)
  ; outcome_votes = swap_votes e.outcome_votes
  ; families =
      List.map
        (fun f ->
           { f with
             P.f_vote =
               (match f.P.f_vote with
                | P.Vote_up -> P.Vote_down
                | P.Vote_down -> P.Vote_up
                | v -> v)
           })
        e.families
  }
;;

let unlabeled (e : P.event) =
  { e with
    families =
      List.sort compare (List.map (fun f -> { f with P.f_label = "" }) e.families)
  }
;;

let worlds () =
  let st = rng "worlds" in
  let events = ref 0
  and decided = ref 0 in
  for w = 1 to 150 do
    let wd = gen st in
    List.iter
      (fun clock ->
         let tag = if clock = P.Known_at then "known-at" else "filing-day" in
         let name s = Printf.sprintf "world %d %s: %s" w tag s in
         let b = build ~clock wd in
         if clock = P.Known_at
         then (
           events := !events + List.length b.events;
           decided
           := !decided
              + List.length
                  (List.filter
                     (fun (e : P.event) ->
                        e.outcome = P.Positive || e.outcome = P.Negative)
                     b.events));
         check
           (name "disclosure order changes nothing")
           (build ~clock { wd with ds = shuffle st wd.ds } = b);
         check
           (name "family list order changes nothing")
           (build ~clock { wd with fams = shuffle st wd.fams } = b);
         let copies = List.filter (fun _ -> Random.State.int st 3 = 0) wd.ds in
         let b' = build ~clock { wd with ds = shuffle st (wd.ds @ copies) } in
         check
           (name "exact copies of rows change no vote or decision")
           (List.map no_rows b'.events = List.map no_rows b.events
            && b'.before_window = b.before_window
            && b'.no_crossing = b.no_crossing);
         let m =
           build
             ~clock
             { wd with
               ds =
                 List.map
                   (fun d -> { d with P.direction = mirror_dir d.P.direction })
                   wd.ds
             }
         in
         check
           (name "mirrored directions mirror every event")
           (List.map mirror_event b.events = m.events && m.no_crossing = b.no_crossing);
         let perm = shuffle st (List.init 8 succ) in
         let rename l =
           Scanf.sscanf l "F%d" (fun k -> Printf.sprintf "G%d" (List.nth perm (k - 1)))
         in
         let r =
           build ~clock { wd with fams = List.map (fun (c, l) -> c, rename l) wd.fams }
         in
         check
           (name "renamed families change only labels")
           (List.map unlabeled r.events = List.map unlabeled b.events
            && r.exclusions = b.exclusions))
      [ P.Known_at; P.Filing_day ]
  done;
  info "150 worlds: %d known-at events, %d with a decided outcome" !events !decided
;;

(* [pair] scores a set of predictions: their order cannot matter, and swapping the arms swaps the tallies. *)
let pairing () =
  let st = rng "pair" in
  let bad_order = ref 0
  and bad_swap = ref 0
  and n = ref 0 in
  for _ = 1 to 150 do
    let b = build (gen st) in
    if b.events <> []
    then (
      incr n;
      let preds () =
        List.map
          (fun (e : P.event) ->
             e.issuer, pick st [ P.Predict_up; P.Predict_down; P.Abstain ])
          b.events
      in
      let a = preds ()
      and c = preds () in
      let r = P.pair b.events ~a:("arm_a", a) ~b:("arm_c", c) in
      if P.pair b.events ~a:("arm_a", shuffle st a) ~b:("arm_c", shuffle st c) <> r
      then incr bad_order;
      match r, P.pair b.events ~a:("arm_c", c) ~b:("arm_a", a) with
      | Ok r1, Ok r2 ->
        let swapped (s : P.stratum) =
          { s with
            a = s.b
          ; b = s.a
          ; a_zero = s.b_zero
          ; b_zero = s.a_zero
          ; a_only = s.b_only
          ; b_only = s.a_only
          }
        in
        if List.map swapped r1.strata <> r2.strata then incr bad_swap
      | _ -> incr bad_swap)
  done;
  check
    (Printf.sprintf "pair ignores prediction order (%d of %d differ)" !bad_order !n)
    (!bad_order = 0);
  check
    (Printf.sprintf "pair is symmetric in its arms (%d of %d differ)" !bad_swap !n)
    (!bad_swap = 0)
;;

(* [n] can be reported as [p] (decimal string) out of [den] when |100 n / den - p| is at most half a unit of p's
   last digit: |100 n 10^d - P den| * 2 <= den 10^0, written in integers. *)
let brute ~percent ~den =
  let whole, frac =
    match String.split_on_char '.' percent with
    | [ w ] -> w, ""
    | [ w; f ] -> w, f
    | _ -> assert false
  in
  let d = String.length frac in
  let scale = int_of_float (10. ** float_of_int d) in
  let p = int_of_string (whole ^ frac) in
  List.filter
    (fun n -> 2 * abs ((100 * n * scale) - (p * den)) <= den)
    (List.init (den + 1) Fun.id)
;;

let percents () =
  let st = rng "percent" in
  let bad = ref 0
  and own = ref 0 in
  for _ = 1 to 3000 do
    let den = 1 + Random.State.int st 1500 in
    let d = Random.State.int st 4 in
    let p =
      if d = 0
      then string_of_int (Random.State.int st 102)
      else
        Printf.sprintf
          "%d.%0*d"
          (Random.State.int st 101)
          d
          (Random.State.int st (int_of_float (10. ** float_of_int d)))
    in
    if P.consistent_numerators ~percent:p ~denominator:den <> brute ~percent:p ~den
    then incr bad;
    let num = Random.State.int st (den + 1) in
    if
      not
        (List.mem
           num
           (P.consistent_numerators ~percent:(P.percent num den) ~denominator:den))
    then incr own
  done;
  check
    (Printf.sprintf
       "consistent_numerators agrees with brute force (%d of 3000 differ)"
       !bad)
    (!bad = 0);
  check
    (Printf.sprintf
       "every percent string admits its own numerator (%d of 3000 do not)"
       !own)
    (!own = 0);
  check
    "no count out of 1,111 is 54.77%"
    (P.consistent_numerators ~percent:"54.77" ~denominator:1111 = []);
  let invalid f =
    raises_only
      (function
        | Invalid_argument _ -> true
        | _ -> false)
      f
  in
  let hostile =
    [ ""
    ; "."
    ; "-1"
    ; "+5"
    ; " 5"
    ; "5."
    ; ".5"
    ; "1e2"
    ; "nan"
    ; "inf"
    ; "0x10"
    ; "5,5"
    ; "1.2.3"
    ; "1234567"
    ; "1." ^ String.make 10 '0'
    ; String.make 40 '9'
    ; "54.77\000"
    ]
  in
  check
    "consistent_numerators refuses hostile percents only with Invalid_argument"
    (List.for_all
       (fun p -> invalid (fun () -> P.consistent_numerators ~percent:p ~denominator:1111))
       hostile);
  check
    "consistent_numerators refuses hostile denominators only with Invalid_argument"
    (List.for_all
       (fun den ->
          invalid (fun () -> P.consistent_numerators ~percent:"50" ~denominator:den))
       (10_000_001 :: hostile_ints));
  check
    "percent refuses impossible counts only with Invalid_argument"
    (List.for_all
       (fun (n, d) -> invalid (fun () -> P.percent n d))
       [ -1, 5; 6, 5; 0, 0; max_int, max_int; min_int, 1; 1, min_int ])
;;

(* The protected window starts at 2026-11-01 00:00 in UTC+14, 2026-10-31T10:00Z. *)
let boundary () =
  let b =
    (Result.get_ok (T.utc_of_eastern "2026-10-30" 12 0 0) / day * day) + day + (10 * 3600)
  in
  check
    "the boundary instant is 2026-10-31T10:00:00Z"
    (T.iso_of_utc b = "2026-10-31T10:00:00Z");
  let cfg_near until span =
    { P.clock = P.Known_at
    ; threshold = 1
    ; decide_from = until - (30 * day)
    ; decide_until = until
    ; outcome_span = span
    }
  in
  let one hi =
    let s = { (sub ~cik:1 ~lo:(hi - 60) ~hi ()) with filing_date = "2026-10-30" } in
    [ { P.sub = s
      ; cusip = cusip_of "ISS-1" false
      ; issuer = Some "ISS-1"
      ; direction = P.Increase
      }
    ]
  in
  let fams =
    P.families_known_since ~known_at:min_int [ Printf.sprintf "%010d" 1, "F1" ]
  in
  let fatal f =
    match f () with
    | _ -> false
    | exception T.Fatal _ -> true
  in
  let safe = cfg_near (b - (8 * day)) day in
  check
    "a filing known one second before the boundary is read"
    (not (fatal (fun () -> P.build safe ~families:fams (one (b - 1)))));
  check
    "a filing known at the boundary is refused"
    (fatal (fun () -> P.build safe ~families:fams (one b)));
  check
    "an outcome window ending one second before the boundary is accepted"
    (not
       (fatal (fun () ->
          P.build (cfg_near (b - day) (day - 1)) ~families:fams (one (b - (5 * day))))));
  check
    "an outcome window reaching the boundary is refused"
    (fatal (fun () ->
       P.build (cfg_near (b - day) day) ~families:fams (one (b - (5 * day)))));
  check
    "a filing dated 2026-11-01 is refused whatever its instants"
    (fatal (fun () ->
       let d = List.hd (one (b - (5 * day))) in
       P.build
         safe
         ~families:fams
         [ { d with P.sub = { d.P.sub with filing_date = "2026-11-01" } } ]));
  let ok_exn = function
    | Invalid_argument _ | T.Fatal _ -> true
    | _ -> false
  in
  check
    "hostile windows and thresholds raise only Invalid_argument or Fatal"
    (List.for_all
       (fun (th, from, until, span) ->
          raises_only ok_exn (fun () ->
            P.build
              { P.clock = P.Known_at
              ; threshold = th
              ; decide_from = from
              ; decide_until = until
              ; outcome_span = span
              }
              ~families:fams
              (one (t0 + day))))
       [ 0, t0, t0 + day, day
       ; -1, t0, t0 + day, day
       ; max_int, t0, t0 + day, day
       ; 1, t0 + day, t0, day
       ; 1, t0, t0 + day, -1
       ; 1, t0, t0 + day, max_int
       ; 1, min_int, t0 + day, day
       ; 1, t0, max_int, 0
       ; 1, min_int, max_int, max_int
       ])
;;

let () =
  worlds ();
  pairing ();
  percents ();
  boundary ();
  finish "adv_13f_pairs"
;;

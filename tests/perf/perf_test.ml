(* 21E checks, quick enough for the default test run (synthetic data only):
   - Exact_window, the incremental exact window sum proposed for PR 19, against an exact
     rational reference: after every push and eviction its total is the correctly
     rounded sum of the window's entries; PR 19's refold is compared on the same states
     and its disagreements with the correctly rounded value are counted (not asserted);
   - the busy-stream generator and the detector are deterministic across runs. *)

module H = Hl_flow_shock
module W = Exact_window

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

(* [f] is the round-to-nearest-even value of the rational [s]. *)
let correctly_rounded s f =
  Float.is_finite f
  &&
  let d x = Q.abs (Q.sub s (Q.of_float x)) in
  let df = d f in
  let up = Float.succ f
  and dn = Float.pred f in
  let beats g =
    (* [g] is strictly closer, or as close and even while [f] is odd *)
    Float.is_finite g
    &&
    let c = Q.compare (d g) df in
    c < 0 || (c = 0 && Int64.logand (Int64.bits_of_float f) 1L = 1L)
  in
  not (beats up || beats dn)
;;

(* Window states from a random schedule: values of mixed magnitude and sign, including
   exact offsets and near-cancelling pairs, pushed and evicted FIFO. *)
let differential ~seed ~steps =
  let st = Random.State.make [| seed |] in
  let q = Queue.create () in
  let w = W.create () in
  let exact = ref Q.zero in
  let bad_inc = ref 0
  and bad_pr19 = ref 0
  and differ = ref 0
  and max_ulps = ref 0L
  and max_p = ref 0 in
  let value () =
    match Random.State.int st 6 with
    | 0 -> Random.State.float st 1e6 -. 5e5
    | 1 -> ldexp (Random.State.float st 1.) (Random.State.int st 120 - 60)
    | 2 -> -.ldexp (Random.State.float st 1.) (Random.State.int st 120 - 60)
    | 3 ->
      (* the negation of an entry still in the window *)
      if Queue.is_empty q then 1. else -.Queue.peek q
    | 4 -> 1e16 *. if Random.State.bool st then 1. else -1.
    | _ -> Random.State.float st 1. *. 3e5
  in
  for _ = 1 to steps do
    if Queue.length q > 200 || (Queue.length q > 0 && Random.State.int st 3 = 0)
    then (
      let x = Queue.take q in
      W.remove w x;
      exact := Q.sub !exact (Q.of_float x))
    else (
      let x = value () in
      Queue.add x q;
      W.add w x;
      exact := Q.add !exact (Q.of_float x));
    max_p := max !max_p (W.partials w);
    let inc = W.total w in
    let pr19 = W.pr19_fsum (List.of_seq (Queue.to_seq q)) in
    if not (correctly_rounded !exact inc) then incr bad_inc;
    if not (correctly_rounded !exact pr19) then incr bad_pr19;
    if Int64.bits_of_float inc <> Int64.bits_of_float pr19
    then (
      incr differ;
      (* same sign here, so the bit patterns' distance is the gap in ulps *)
      let g =
        Int64.abs (Int64.sub (Int64.bits_of_float inc) (Int64.bits_of_float pr19))
      in
      if Float.sign_bit inc = Float.sign_bit pr19 && g > !max_ulps then max_ulps := g)
  done;
  !bad_inc, !bad_pr19, !differ, !max_ulps, !max_p
;;

let () =
  List.iter
    (fun seed ->
       let bad_inc, bad_pr19, differ, ulps, max_p = differential ~seed ~steps:6_000 in
       Printf.printf
         "info seed %d: incremental not correctly rounded %d, PR 19 refold not correctly \
          rounded %d, bitwise differences %d (largest %Ld ulp), max partials %d\n"
         seed
         bad_inc
         bad_pr19
         differ
         ulps
         max_p;
       check
         (Printf.sprintf "exact window seed %d: every total correctly rounded" seed)
         (bad_inc = 0);
       check
         (Printf.sprintf "exact window seed %d: partials stay small" seed)
         (max_p <= 64))
    [ 1; 2; 3 ]
;;

(* An evicted entry leaves no residue: push 1e16, 1, -1e16, evict all three. *)
let () =
  let w = W.create () in
  List.iter (W.add w) [ 1e16; 1.; -1e16 ];
  check "exact window: 1e16 + 1 - 1e16 = 1" (W.total w = 1.);
  List.iter (W.remove w) [ 1e16; 1. ];
  check "exact window: after evicting 1e16 and 1, total is -1e16" (W.total w = -1e16);
  W.remove w (-1e16);
  check "exact window: empty window sums to exactly 0" (W.total w = 0. && W.partials w = 0)
;;

(* Overflow: entries near max_float. After each push or eviction the proposal rebuilds
   from the window contents whenever a partial is non-finite; it must then be non-finite
   exactly when PR 19's refold is, equal to it otherwise, and recover once the huge entry
   leaves. *)
let () =
  let w = W.create () in
  let win = Queue.create () in
  let agree = ref true in
  let step () =
    let xs = List.of_seq (Queue.to_seq win) in
    if not (W.finite w) then W.rebuild w xs;
    let a = W.total w
    and b = W.pr19_fsum xs in
    let ok = if Float.is_finite b then a = b else not (Float.is_finite a) in
    if not ok then agree := false
  in
  let push x =
    Queue.add x win;
    W.add w x;
    step ()
  and evict () =
    W.remove w (Queue.take win);
    step ()
  in
  push 1e308;
  push 1e308;
  push (-1e308);
  evict ();
  check "exact window overflow: non-finite while both huge entries are in" !agree;
  push 5.;
  check "exact window overflow: recovers to the exact sum" (W.finite w && W.total w = 5.);
  evict ();
  evict ();
  push 1.;
  check
    "exact window overflow: agrees with the refold throughout"
    (!agree && W.total w = 6.)
;;

let busy = { Perf_gen.hours = 0.25; block_ms = 100; per_block = 2; seed = 3 }

let run_detector () =
  let d = H.detector Ibit_replay.h1_config in
  let shocks = List.filter_map (H.step d) (Perf_gen.busy_records busy) in
  let shocks = shocks @ Option.to_list (H.finish d) in
  let t = H.dtally d in
  shocks, (t.groups, t.trades, t.books, t.candidates, H.identities d)
;;

let () =
  let a = run_detector ()
  and b = run_detector () in
  check "detector on the busy stream: identical across runs" (a = b);
  let _, (groups, trades, _, _, ids) = a in
  check "busy stream: identities = distinct trades" (ids = trades && groups > 0)
;;

let () =
  let lines = Perf_gen.busy_lines { busy with hours = 0.1 } in
  let run () =
    let t = Ibit_replay.create () in
    List.iter (fun (f, l) -> ignore (Ibit_replay.push t f l)) lines;
    match Ibit_replay.finish t with
    | Ok r -> Some (r.max_buffered, List.length r.signals, r.validity = Ok ())
    | Error _ -> None
  in
  let a = run () in
  check
    "replay on busy lines: finishes, valid"
    (Option.map (fun (_, _, v) -> v) a = Some true);
  check "replay on busy lines: identical across runs" (a = run ())
;;

let () = if !failures > 0 then exit 1

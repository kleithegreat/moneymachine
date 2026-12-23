(* Synthetic checks of the target join: the gate before any quote, planted quote worlds
   over the hand-made frozen design, missing and withdrawn quotes, the clock placebo
   against its definition, and the quote file format. Invented values only. *)

module J = Ibit_judge
module D = Ibit_design
module F = Ibit_design_fixture
module Q_ = Ibit_quotes
module Qf = Ibit_quote_file
module V = Ibit_verdict
module I = Ibit_infer
module Mf = Ibit_manifest
module A = Ibit_admit

let failures = ref 0

let check name ok =
  if not ok
  then (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let att = { J.rights_resolved = true; additions = [] }
let never _ = failwith "quotes requested"

let run ?reps ?clock ?(att = att) ?digest m quotes =
  J.run
    ?reps
    ?clock
    att
    ~frozen_digest:(Option.value ~default:(Mf.digest m) digest)
    m
    ~quotes
;;

let blocking (r : J.result) =
  match r.decision.verdict with
  | V.Hold l | V.Archive_kill l | V.Inconclusive_hold l -> l
  | V.Archive_pass -> []
;;

let blocks r name = List.exists (fun (f : V.finding) -> f.name = name) (blocking r)

let is_hold (r : J.result) =
  match r.decision.verdict with
  | V.Hold _ -> true
  | _ -> false
;;

let is_kill (r : J.result) =
  match r.decision.verdict with
  | V.Archive_kill _ -> true
  | _ -> false
;;

let verdict (r : J.result) = V.verdict_name r.decision.verdict

let show name r =
  Printf.printf "%s: %s\n%!" name (verdict r);
  List.iter
    (fun (f : V.finding) -> Printf.printf "    %s: %s\n%!" f.name f.detail)
    (blocking r)
;;

let member k (r : J.result) = Yojson.Safe.Util.member k r.report
let m = F.build F.default

(* ---- Nothing is requested unless every source-side gate passes ---- *)

let test_gate () =
  let held name r =
    check (name ^ " holds") (is_hold r);
    check (name ^ " requested no target") (not r.J.targets_requested);
    check (name ^ " reports no economics") (member "endpoints" r = `Null)
  in
  held "source hold" (run (F.build { F.default with holds = [ "x", "y" ] }) never);
  let kept = List.filteri (fun i _ -> i < 38) F.sessions in
  let short = F.build { F.default with keep_r = (fun d -> List.mem d kept) } in
  let r = run short never in
  held "76 pairs on 38 dates" r;
  check
    "the short support is named"
    (List.exists
       (fun (f : V.finding) ->
          let has s sub =
            let n = String.length sub in
            let rec go i =
              i + n <= String.length s && (String.sub s i n = sub || go (i + 1))
            in
            go 0
          in
          has f.detail "few_pair_dates 38<50")
       (blocking r));
  held
    "missing session"
    (run (F.build { F.default with sessions = List.tl F.sessions }) never);
  held "changed digest" (run ~digest:(String.make 64 '0') m never);
  held "rights not attested" (run ~att:{ att with rights_resolved = false } m never);
  held "exchange-time clock" (run ~clock:Q_.Exchange_time_proxy m never);
  held
    "edited manifest"
    (run (F.edit m Mf.Matches (fun rows -> List.tl (List.rev rows))) never);
  (* Two judgments under different costs must not read alike. *)
  let costs additions =
    member "costs" (run ~att:{ J.rights_resolved = false; additions } m never)
  in
  check
    "the report names the extra costs applied"
    (costs [ { Ibit_cost.label = "venue"; bp = Q.of_string "0.3" } ]
     = `Assoc
         [ "slippage_bps", `Float 4.
         ; "regulatory_bps", `Float 0.24
         ; ( "additions"
           , `List [ `Assoc [ "label", `String "venue"; "bps", `String "3/10" ] ] )
         ]
     && costs [] <> `Null);
  check
    "pre_target clears the good manifest"
    (Result.is_ok (J.pre_target att ~frozen_digest:(Mf.digest m) m))
;;

(* ---- Quote worlds ---- *)

let px micros =
  Result.get_ok
    (Ibit_cost.price_of_string
       (Printf.sprintf "%d.%06d" (micros / 1_000_000) (micros mod 1_000_000)))
;;

(* Planted midpoint moves in bp over each event's primary holding, one quote every two seconds
   with 200 ms availability. *)
type world =
  { bp : [ `S | `B0 | `B1 | `R | `Sell ] -> float
  ; noise : float
  ; avail : int -> int option
  ; drop : int -> int -> bool (** day, ms *)
  }

let positive =
  { bp =
      (function
        | `S -> 40.
        | `B0 | `B1 | `R -> 8.
        | `Sell -> 0.)
  ; noise = 15.
  ; avail = (fun t -> Some (t + 200))
  ; drop = (fun _ _ -> false)
  }
;;

let day_quotes w day =
  let ramps =
    List.concat_map
      (fun (k, ts) ->
         List.map
           (fun t ->
              let z = Float.sqrt 12. *. (F.unit (Printf.sprintf "z%d" t) -. 0.5) in
              t + 2_000, w.bp k +. (w.noise *. z))
           ts)
      [ `S, [ F.am_s day; F.pm_s day ]
      ; `B0, [ F.am_b0 day; F.pm_b0 day ]
      ; `B1, [ F.am_b1 day; F.pm_b1 day ]
      ; `R, [ F.am_r day; F.pm_r day ]
      ; `Sell, [ F.am_sell day; F.pm_sell day ]
      ]
  in
  let mid t =
    let l =
      List.fold_left
        (fun acc (from, g) ->
           acc +. (g *. Float.max 0. (Float.min 1. (float (t - from) /. 720_000.))))
        0.
        ramps
    in
    Float.to_int (Float.round (5e7 *. exp (l *. 1e-4)))
  in
  let first = F.et day 9 34 50 in
  List.init 11_550 (fun i -> first + (i * 2_000))
  |> List.filter (fun t -> not (w.drop day t))
  |> List.mapi (fun seq t ->
    let c = mid t in
    { Q_.seq
    ; event_ms = t
    ; avail_ms = w.avail t
    ; kind =
        Q_.Quote
          { bid = px (c - 5_000)
          ; ask = px (c + 5_000)
          ; bid_size = Some 500
          ; ask_size = Some 500
          ; executable = true
          }
    })
;;

(* The digest of an 11,550-line file is not what these worlds test. *)
let world w day = Ok { Qf.events = day_quotes w day; sha256 = String.make 64 'a' }

let test_worlds () =
  let seen = Hashtbl.create 137 in
  let r =
    run m (fun d ->
      check "each session read once" (not (Hashtbl.mem seen d));
      Hashtbl.replace seen d ();
      world positive d)
  in
  show "positive" r;
  check "positive world passes" (r.decision.verdict = V.Archive_pass);
  check "137 sessions read" (Hashtbl.length seen = 137);
  check "economics reported once judged" (member "endpoints" r <> `Null);
  check "placebos reported once judged" (member "placebos" r <> `Null);
  let quick = run ~reps:99 in
  let r = quick m (world positive) in
  check "99 replications cannot decide" (is_hold r);
  let r = quick m (world { positive with bp = (fun _ -> 0.) }) in
  show "null" r;
  check "null world is killed" (is_kill r && blocks r "net_s");
  let r =
    quick
      m
      (world
         { positive with
           bp =
             (function
               | `S -> 40.
               | `B0 -> 45.
               | _ -> 8.)
         })
  in
  check
    "momentum explains it: killed, and only by B0"
    (is_kill r && blocks r "s_minus_b0" && not (blocks r "s_minus_b1"));
  let r =
    quick
      m
      (world
         { positive with
           bp =
             (function
               | `S -> 40.
               | `B1 -> 45.
               | _ -> 8.)
         })
  in
  check
    "raw flow explains it: killed, and only by B1"
    (is_kill r && blocks r "s_minus_b1" && not (blocks r "s_minus_b0"));
  let r =
    quick
      m
      (world
         { positive with
           bp =
             (function
               | `S -> 40.
               | `Sell -> 60.
               | _ -> 8.)
         })
  in
  check "wrong sign: killed" (is_kill r && blocks r "wrong_sign_point");
  (* A provider without availability times: every mark is refused, a HOLD and not a KILL. *)
  let r = quick m (world { positive with avail = (fun _ -> None) }) in
  check "no availability holds" (is_hold r && blocks r "coverage");
  check "and withholds economics" (member "endpoints" r = `Null);
  (* One exit gap after a fill is an unresolved position. *)
  let d0 = List.hd F.sessions in
  let exit = F.am_s d0 + 722_000 in
  let r =
    quick
      m
      (world
         { positive with drop = (fun d t -> d = d0 && t > exit - 9_000 && t <= exit) })
  in
  check "one open exit holds" (is_hold r && blocks r "open_exits");
  (* §6.6A: a cell in which a policy stands aside, or misses its entry, earns zero and
     still counts. With no B0 admission at all S minus B0 is S's own opportunity return,
     and one missed S entry among 274 scales that by 273/274. *)
  let idle =
    F.edit m Mf.Policies (List.filter (fun row -> List.hd row <> "b0_admitted"))
  in
  let entry = F.am_s d0 + 2_000 in
  let r =
    quick
      idle
      (world
         { positive with drop = (fun d t -> d = d0 && t > entry - 9_000 && t <= entry) })
  in
  let value name =
    match List.find_opt (fun (f : V.finding) -> f.name = name) r.decision.judged with
    | None -> nan
    | Some f ->
      (match List.rev (String.split_on_char ' ' f.detail) with
       | "bp" :: x :: _ -> Option.value ~default:nan (float_of_string_opt x)
       | _ -> nan)
  in
  let opportunity = value "opportunity_net" in
  check "abstentions earn zero" (value "policy_vs_b0" = opportunity);
  check
    "a missed entry earns zero"
    (Float.abs (opportunity -. (value "net_s" *. 273. /. 274.)) < 1e-3);
  (* A quote dated on another day is refused with its session. *)
  let r =
    quick m (fun d -> if d = d0 then world positive (d + 1) else world positive d)
  in
  check "foreign day holds" (is_hold r && blocks r "coverage");
  let r = quick m (fun d -> if d = d0 then Error "no quote file" else world positive d) in
  check "missing file holds" (is_hold r && blocks r "coverage")
;;

(* ---- Clock placebo ---- *)

let test_clock () =
  let hold = A.horizon_latency_ms + A.horizon_ms in
  let t0 = 1_780_000_000_000 in
  let ev n off = Array.init n (fun i -> t0 + off + (i * 60_000), float (i * 7 mod 11)) in
  let sessions = [ 20_600, [ ev 30 0; ev 30 (20 * 60_000) ]; 20_601, [ ev 17 0 ] ] in
  let reps = 200 in
  let slow =
    Array.init reps (fun r ->
      let total =
        List.fold_left
          (fun acc (session, evs) ->
             let _, s =
               List.fold_left
                 (fun (chosen, s) a ->
                    let best =
                      Array.to_list a
                      |> List.filter (fun (t, _) ->
                        List.for_all (fun c -> abs (t - c) > hold) chosen)
                      |> List.map (fun (t, v) ->
                        I.rank_key ~placebo:"clock" ~rep:(r + 1) ~session t, t, v)
                      |> List.sort compare
                      |> List.hd
                    in
                    let _, t, v = best in
                    t :: chosen, s +. v)
                 ([], 0.)
                 evs
             in
             acc +. s)
          0.
          sessions
      in
      total /. 3.)
  in
  check "draws follow rank_key" (J.clock_draws ~domains:1 ~reps sessions = Some slow);
  check "domains do not matter" (J.clock_draws ~domains:3 ~reps sessions = Some slow);
  check
    "an exhausted pool is not a draw"
    (J.clock_draws ~domains:1 ~reps:1 [ 1, [ ev 1 0; ev 1 60_000 ] ] = None);
  let big = List.init 20 (fun s -> s, [ ev 100 0 ]) in
  let t = Unix.gettimeofday () in
  ignore (J.clock_draws ~domains:1 ~reps:200 big);
  Printf.printf
    "clock placebo: %.2f M hashes/s per domain\n"
    (0.4 /. (Unix.gettimeofday () -. t))
;;

(* ---- Files ---- *)

let test_files () =
  let q =
    { Q_.bid = px 43_120_000
    ; ask = px 43_130_500
    ; bid_size = Some 500
    ; ask_size = None
    ; executable = true
    }
  in
  let events =
    List.mapi
      (fun i kind ->
         { Q_.seq = i
         ; event_ms = 1000 + i
         ; avail_ms = (if i = 1 then None else Some 5)
         ; kind
         })
      [ Q_.Quote q
      ; Q_.Withdrawal
      ; Q_.Halt
      ; Q_.Resume
      ; Q_.Correction { target = 0; replacement = None }
      ; Q_.Correction { target = 0; replacement = Some { q with executable = false } }
      ]
  in
  let bytes = String.concat "" (List.map (fun e -> Qf.to_line e ^ "\n") events) in
  check "round trip" (Qf.of_bytes bytes = Ok (Qf.of_events events));
  let refused s = check ("refused: " ^ s) (Result.is_error (Qf.of_line s)) in
  refused "{}";
  refused {|{"seq":1,"event_ms":1,"kind":"halt"}|};
  refused {|{"seq":1,"event_ms":1,"avail_ms":null,"kind":"halt","x":1}|};
  refused {|{"seq":1,"event_ms":1.5,"avail_ms":null,"kind":"halt"}|};
  refused
    {|{"seq":1,"event_ms":1,"avail_ms":null,"kind":"quote","bid":43.1,"ask":"43.2","bid_size":1,"ask_size":1,"executable":true}|};
  check "file name" (Qf.file_name 20_613 = "2026-06-09.jsonl")
;;

let () =
  test_files ();
  test_clock ();
  test_gate ();
  test_worlds ();
  if !failures > 0 then exit 1;
  print_endline "ibit_judge: all tests passed"
;;

(* Wave 26F: the bounds against their definitions, the frozen study against the judge's own
   numbers, and the command from sealed files to report. Invented values only. *)

module S = H1_sens
module F = H1_frozen
module I = Ibit_infer
module Fx = Ibit_design_fixture
module T = Ibit_pretarget_fixture
module Q_ = Ibit_quotes
module Qf = Ibit_quote_file
module Mf = Ibit_manifest
module J = Ibit_judge
module P = Ibit_pretarget
module Sip = Ibit_sip

let failures = ref 0

let check name ok =
  if not ok then incr failures;
  Printf.printf "%s %s\n%!" (if ok then "ok  " else "FAIL") name
;;

let near ?(tol = 1e-6) a b = Float.abs (a -. b) <= tol
let monday = Hl_flow_shock.days_of_civil 2026 4 6

let obs day z =
  { I.z
  ; day
  ; week = I.week_of_day day
  ; era = (if day < monday + 70 then I.Fast else I.Slow)
  }
;;

(* 120 outcomes over 24 weeks. *)
let sample ~mean =
  List.init 120 (fun i ->
    let day = monday + (i / 5 * 7) + (i mod 5) in
    obs day (mean +. (40. *. (Fx.unit (Printf.sprintf "h1%d" i) -. 0.5))))
;;

let lcb os = (Result.get_ok (I.mean_inference os)).lcb95

(* ---- Definitions ---- *)

let test_bounds () =
  let os = sample ~mean:6. in
  let r = Result.get_ok (S.registered os) in
  check "the registered bound is the registered bound" (r.lcb = lcb os && r.lcb > 0.);
  let below =
    Result.get_ok (S.registered (List.map (fun o -> { o with I.z = -.o.I.z }) os))
  in
  check "the upper bound mirrors the lower" (near below.ucb (-.r.lcb));
  let brute rho g =
    let s = ref 0. in
    for i = 0 to g - 1 do
      for j = 0 to g - 1 do
        s := !s +. (rho ** float (abs (i - j)))
      done
    done;
    !s /. float g
  in
  check
    "inflation is the sum of every pair of weeks"
    (List.for_all
       (fun rho -> near (S.inflation ~weeks:24 rho) (brute rho 24))
       [ 0.; 0.3; 0.9 ]);
  let w = Result.get_ok (S.weeks os) in
  let m = Result.get_ok (I.mean_inference os) in
  (match w.rho_tip with
   | None -> check "a week correlation that breaks the bound exists" false
   | Some rho ->
     let t = I.t_quantile ~df:(m.weeks - 1) 0.975 in
     check
       "at that correlation the bound is zero"
       (near (m.mean -. (t *. m.by_week.se *. sqrt (S.inflation ~weeks:m.weeks rho))) 0.));
  let days = [ monday; monday + 1; monday + 50 ] in
  let extra v = os @ List.map (fun d -> obs d v) days in
  let v = Option.get (S.tip S.Bound os days) in
  check "outcomes at the tipping point put the bound at zero" (near (lcb (extra v)) 0.);
  check "a little better keeps it" (lcb (extra (v +. 1.)) > 0.);
  let v = Option.get (S.tip S.Mean os days) in
  check
    "and likewise the mean"
    (near (List.fold_left (fun a (o : I.obs) -> a +. o.z) 0. (extra v)) 0.);
  let low = List.map (fun (o : I.obs) -> { o with z = o.z -. 5.9 }) os in
  check "a bound below zero has no tipping point" (S.tip S.Bound low days = None);
  let ms = S.missing { obs = os; missing = days } in
  let zs = List.sort compare (List.map (fun (o : I.obs) -> o.z) os) in
  check "missing set to the worst" (ms.if_least = Some (lcb (extra (List.hd zs))));
  check
    "nothing missing, nothing said"
    ((S.missing { obs = os; missing = [] }).tip_mean = None);
  let t = Result.get_ok (S.tails os) in
  check
    "3 in n unseen losses of that size cancel the mean"
    (near (m.mean +. (3. /. float m.n *. Option.get t.rare_loss)) 0.);
  check "a bound that outlives a tenth of its best outcomes says so" (t.drop_best = None);
  let os = sample ~mean:3. in
  let k = Option.get (Result.get_ok (S.tails os)).drop_best in
  let sorted = List.sort (fun (a : I.obs) b -> compare b.z a.z) os in
  let without k = List.filteri (fun i _ -> i >= k) sorted in
  check
    "dropping the best outcomes: that many and no fewer"
    (lcb (without k) <= 0. && lcb (without (k - 1)) > 0.)
;;

let test_leverage () =
  let pair i (o : I.obs) =
    { I.d = o.z
    ; dx =
        [| Fx.unit (Printf.sprintf "a%d" i) -. 0.5
         ; (if i = 7 then 30. else Fx.unit (Printf.sprintf "b%d" i))
        |]
    ; pday = o.day
    ; pweek = o.week
    ; pera = o.era
    }
  in
  let ps = List.mapi pair (sample ~mean:8.) in
  let l = Result.get_ok (S.leverage ps) in
  let r = Result.get_ok (I.structural_regression ps) in
  check "the registered regression" (l.beta = r.beta && l.lcb = r.reg_lcb95);
  let betas =
    List.sort_uniq compare (List.map (fun (p : I.pair) -> p.pweek) ps)
    |> List.map (fun w ->
      (Result.get_ok
         (I.structural_regression (List.filter (fun (p : I.pair) -> p.pweek <> w) ps)))
        .beta)
  in
  check
    "the range without one week"
    (l.week_range
     = Some
         ( List.fold_left Float.min infinity betas
         , List.fold_left Float.max neg_infinity betas ));
  check "shares of weeks" (l.effective_weeks > 1. && l.effective_weeks <= 24.);
  check
    "too few pairs to refit is said, not guessed"
    ((Result.get_ok (S.leverage (List.filteri (fun i _ -> i < 10) ps))).jackknife = None)
;;

(* ---- The frozen study ---- *)

let m = Fx.build Fx.default
let quick = { T.positive with drop = (fun d t -> not (T.near_a_mark d t)) }
let world w day = Ok (Qf.of_events ~sha256:(String.make 64 'a') (T.day_quotes w day))

(* Without the quotes of one entry mark, or of one exit mark. *)
let gap w day mark =
  { w with
    T.drop = (fun d t -> w.T.drop d t || (d = day && t > mark - 9_000 && t <= mark))
  }
;;

let judge w =
  J.run
    ~reps:99
    { J.rights_resolved = true; additions = [] }
    ~frozen_digest:(Mf.digest m)
    m
    ~quotes:(world w)
;;

let never _ = failwith "quotes requested"
let d0 = List.hd Fx.sessions

let read ?(judge = fun j -> j) (r : J.result) quotes =
  F.read m ~judge:(judge r.report) ~additions:[] ~quotes
;;

let test_frozen () =
  let entry = Fx.am_s d0 + Q_.primary_latency_ms in
  let w = gap quick d0 entry in
  let r = judge w in
  (match read r (world w) with
   | Error l -> check (String.concat "; " l) false
   | Ok t ->
     check
       "one missed S entry is missing from every comparison"
       (List.for_all
          (fun (s : S.study) -> s.missing = [ d0 ])
          [ t.net_s; t.s_b0; t.s_b1; t.s_r ]);
     check
       "every match has two paid legs"
       (List.length t.legs_b0 = List.length t.s_b0.obs
        && List.length t.legs_r = List.length t.r_pairs);
     let fields = H1_report.fields ~judge:r.report ~judge_sha256:"x" (Ok t) in
     let registered = List.assoc "registered" fields in
     check
       "the verdict and its reasons are the judge's own"
       (List.for_all
          (fun k ->
             Yojson.Safe.Util.member k registered = Yojson.Safe.Util.member k r.report)
          [ "verdict"; "decided_by"; "judged"; "not_judged" ]);
     let text = H1_report.markdown fields in
     let says part =
       let n = String.length part in
       List.exists
         (fun i -> String.sub text i n = part)
         (List.init (max 0 (String.length text - n + 1)) Fun.id)
     in
     check "the text says the verdict" (says "**Registered verdict: ");
     check "it warns that the nearest control favours S" (says "later prices help choose");
     let judged = Yojson.Safe.Util.(to_list (member "judged" r.report)) in
     check
       "and copies the judge's per-block comparisons"
       (List.for_all
          (fun k ->
             match
               List.find_opt
                 (fun f -> Yojson.Safe.Util.member "name" f = `String k)
                 judged
             with
             | None -> false
             | Some f ->
               Yojson.Safe.Util.(
                 member k (List.assoc "matching" fields) = member "detail" f))
          [ "policy_vs_b0"; "policy_vs_b1" ]));
  let edited (j : Yojson.Safe.t) =
    let rec go = function
      | `Assoc l ->
        `Assoc
          (List.map
             (fun (k, v) ->
                match k, v with
                | "mean_bps", `Float x -> k, `Float (x +. 0.001)
                | _ -> k, go v)
             l)
      | j -> j
    in
    go j
  in
  check
    "outcomes that are not the judged ones are refused"
    (Result.is_error (read ~judge:edited r (world w)));
  (* An unresolved exit is a HOLD before the economics: no outcome is read. *)
  let held = judge (gap quick d0 (entry + Q_.primary_horizon_ms)) in
  check
    "a HOLD stays blind"
    (match read held never with
     | Error [ why ] -> String.starts_with ~prefix:"the judge did not reach" why
     | _ -> false);
  let blind = H1_report.fields ~judge:held.report ~judge_sha256:"x" (read held never) in
  check
    "and its report says why and shows no outcome"
    (List.mem_assoc "withheld" blind && not (List.mem_assoc "endpoints" blind));
  check
    "another manifest is refused before any quote"
    (Result.is_error
       (F.read
          (Fx.build { Fx.default with keep_s = (fun d -> d <> d0) })
          ~judge:r.report
          ~additions:[]
          ~quotes:never))
;;

(* ---- The command ---- *)

let ( / ) = Filename.concat
let load p = In_channel.with_open_bin p In_channel.input_all
let save p s = Out_channel.with_open_bin p (fun o -> output_string o s)

let test_command () =
  let root = Filename.temp_dir "h1_sensitivity" "" in
  let dir n =
    Sys.mkdir (root / n) 0o700;
    root / n
  in
  let source = dir "source"
  and freeze = dir "freeze"
  and out = dir "normalized"
  and pages = dir "pages"
  and events = dir "events"
  and report = dir "sensitivity" in
  let approval = root / "approval.json"
  and audit = root / "audit.json"
  and verdict = root / "judge.json" in
  let ok name code =
    if code <> 0 then failwith (Printf.sprintf "%s: exit %d" name code)
  in
  let f = T.files m in
  List.iter
    (fun (n, s) -> save (source / n) s)
    [ "manifest.txt", f.manifest
    ; "report.json", f.report
    ; "source.json", f.source
    ; "config.json", f.config
    ];
  ok
    "seal"
    (Ibit_freeze_cli.run
       [| "ibit_freeze_report"
        ; "--manifest"
        ; source / "manifest.txt"
        ; "--report"
        ; source / "report.json"
        ; "--source"
        ; source / "source.json"
        ; "--config"
        ; source / "config.json"
        ; "--no-additions"
        ; "--out"
        ; freeze
       |]);
  let identity = Sip.sha256 (load (freeze / P.record_name)) in
  save approval (T.approval identity);
  let days = List.map (fun d -> d, T.day_quotes quick d) Fx.sessions in
  let plan =
    Result.get_ok
      (Sip.plan
         (Result.get_ok (Sip.parse_config T.config))
         (List.map Sip.regular_session Fx.sessions))
  in
  save
    (root / "log.jsonl")
    (T.log
       ~sent_ms:
         (Int.div (Option.get (Sip.ns_of_rfc3339 "2027-03-02T00:00:00Z")) 1_000_000)
       ~body:(fun name s -> save (pages / name) s)
       (List.map
          (fun (r : Sip.request) -> r, T.pages (List.assoc r.window.date days))
          (Sip.requests plan)));
  save (root / "supplement.json") (T.supplement days);
  let frozen = [ "--freeze"; freeze; "--approval"; approval ] in
  let inputs =
    frozen
    @ [ "--log"
      ; root / "log.jsonl"
      ; "--pages"
      ; pages
      ; "--out"
      ; out
      ; "--rev"
      ; String.make 40 'a'
      ; "--target"
      ; ".#mmpods"
      ; "--license"
      ; "synthetic"
      ; "--supplement"
      ; root / "supplement.json"
      ]
  in
  let sip l = Ibit_sip_cli.run (Array.of_list ("ibit_sip" :: l)) in
  ok "normalize" (sip ("normalize" :: inputs));
  save
    audit
    (T.audit
       ~identity
       ~report:(load (out / "report.json"))
       ~provenance:(load (out / "provenance.txt"))
       ());
  ok "export" (sip (("export" :: inputs) @ [ "--audit"; audit; "--events"; events ]));
  let same = frozen @ [ "--normalized"; out; "--audit"; audit; "--quotes"; events ] in
  let judged extra =
    Ibit_judge_cli.run
      (Array.of_list (("ibit_judge" :: same) @ [ "--out"; verdict ] @ extra))
  in
  ignore (judged [ "--reps"; "99" ]);
  let kept = load verdict in
  let seen = ref [] in
  let run ?(judge = verdict) ?(out = report) () =
    seen := [];
    H1_sensitivity_cli.run
      ~read:(fun p ->
        seen := p :: !seen;
        load p)
      (Array.of_list (("h1_sensitivity" :: same) @ [ "--judge"; judge; "--out"; out ]))
  in
  let read_quotes () = List.exists (String.starts_with ~prefix:events) !seen in
  check "reported" (run () = 0 && read_quotes ());
  check "the judge's file is untouched" (load verdict = kept);
  let first = load (report / "sensitivity.json") in
  check
    "a second run writes the same bytes"
    (run () = 0 && load (report / "sensitivity.json") = first);
  check
    "it names the judge's report"
    (Yojson.Safe.Util.member "judge_sha256" (Yojson.Safe.from_string first)
     = `String (Sip.sha256 kept));
  check "never into the freeze" (run ~out:freeze () = 2 && not (read_quotes ()));
  let edited = root / "edited.json" in
  save edited (String.map (fun c -> if c = '7' then '8' else c) kept);
  check
    "an edited judgment is refused unread"
    (run ~judge:edited () = 3 && not (read_quotes ()));
  (* The clock that can only HOLD: the judge stops, and so does this. *)
  ignore (judged [ "--reps"; "99"; "--clock"; "exchange-proxy" ]);
  check "a HOLD is reported unread" (run () = 3 && not (read_quotes ()));
  check
    "with its verdict and the reason"
    (let j = Yojson.Safe.from_string (load (report / "sensitivity.json")) in
     Yojson.Safe.Util.(
       member "verdict" (member "registered" j) = `String "HOLD"
       && member "withheld" j <> `Null
       && member "endpoints" j = `Null))
;;

let () =
  test_bounds ();
  test_leverage ();
  test_frozen ();
  test_command ();
  if !failures > 0 then exit 1
;;

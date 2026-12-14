(* Synthetic-only unit and integration tests for Paired_brier, Manifest, and
   Ablation_ledger. No real data, no network calls; all SQLite files live in a
   private temporary directory removed on exit. *)

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let approx ?(tol = 1e-12) a b = Float.abs (a -. b) <= tol

let approx_opt ?(tol = 1e-12) actual expected =
  match actual with
  | Some v -> approx ~tol v expected
  | None -> false
;;

let ok_exn to_str label = function
  | Ok v -> v
  | Error e -> failwith (label ^ ": " ^ to_str e)
;;

let expect_err name to_str pred = function
  | Ok _ -> check (name ^ " (unexpectedly succeeded)") false
  | Error e -> check (if pred e then name else name ^ " (got: " ^ to_str e ^ ")") (pred e)
;;

let time s =
  match Ledger.Time.of_iso s with
  | Ok t -> t
  | Error m -> failwith m
;;

let make_pair
      ?(audit_status = Paired_brier.Passed)
      ?(resolved_at = Some "2026-02-01T00:00:00+00:00")
      ~id
      ~week
      ~pr
      ~pa
      ~outcome
      ()
  : Paired_brier.pair
  =
  { pair_id = id
  ; registration_week = week
  ; p_reading = pr
  ; p_ablation = pa
  ; outcome
  ; audit_status
  ; resolved_at
  }
;;

let status_count (r : Paired_brier.report) st =
  match List.assoc_opt st r.status_counts with
  | Some c -> c
  | None -> -1
;;

(* 1. Paired_brier unit tests and negative controls *)

let test_paired_brier_hand_calc () =
  (* 4 pairs across 2 weeks:
     w=10: p1 (0.8 vs 0.5, o=1): br=0.04, ba=0.25, d1=-0.21
           p2 (0.2 vs 0.5, o=0): br=0.04, ba=0.25, d2=-0.21
     w=11: p3 (0.6 vs 0.5, o=1): br=0.16, ba=0.25, d3=-0.09
           p4 (0.4 vs 0.5, o=0): br=0.16, ba=0.25, d4=-0.09
     mean_brier_reading = 0.10, mean_brier_ablation = 0.25, mean_d = -0.15
     deviations: -0.06, -0.06 (w10 sum = -0.12); +0.06, +0.06 (w11 sum = +0.12)
     se = sqrt((-0.12)^2 + 0.12^2) / 4 = 0.12 * sqrt(2) / 4 = 0.03 * sqrt(2)
     se_iid = sqrt(4 * 0.06^2) / 4 = 0.12 / 4 = 0.03
     Notice positive within-week correlation inflates se = sqrt(2) * se_iid! *)
  let pairs =
    [ make_pair ~id:"p1" ~week:10 ~pr:(Some 0.8) ~pa:(Some 0.5) ~outcome:(Some 1) ()
    ; make_pair ~id:"p2" ~week:10 ~pr:(Some 0.2) ~pa:(Some 0.5) ~outcome:(Some 0) ()
    ; make_pair ~id:"p3" ~week:11 ~pr:(Some 0.6) ~pa:(Some 0.5) ~outcome:(Some 1) ()
    ; make_pair ~id:"p4" ~week:11 ~pr:(Some 0.4) ~pa:(Some 0.5) ~outcome:(Some 0) ()
    ]
  in
  let registered = [ "p1"; "p2"; "p3"; "p4" ] in
  let r =
    ok_exn Paired_brier.error_to_string "hand calc" (Paired_brier.score ~registered pairs)
  in
  let expected_se = 0.03 *. Float.sqrt 2.0 in
  let expected_se_iid = 0.03 in
  let expected_z = -0.15 /. expected_se in
  let expected_p2 = Float.erfc (Float.abs expected_z /. Float.sqrt 2.0) in
  let expected_p1 = Paired_brier.normal_cdf expected_z in
  check "hand calc n_pairs and n_clusters" (r.n_pairs = 4 && r.n_clusters = 2);
  check "hand calc inference Clustered" (r.inference = Paired_brier.Clustered);
  check "hand calc mean_brier_reading" (approx r.mean_brier_reading 0.10);
  check "hand calc mean_brier_ablation" (approx r.mean_brier_ablation 0.25);
  check "hand calc mean_d = -0.15" (approx r.mean_d (-0.15));
  check
    "hand calc differences order & values"
    (List.length r.differences = 4
     && approx (List.assoc "p1" r.differences) (-0.21)
     && approx (List.assoc "p2" r.differences) (-0.21)
     && approx (List.assoc "p3" r.differences) (-0.09)
     && approx (List.assoc "p4" r.differences) (-0.09));
  check "hand calc clustered se" (approx_opt r.se expected_se);
  check "hand calc naive iid se" (approx_opt r.se_iid expected_se_iid);
  check
    "positive within-week correlation: clustered SE > naive iid SE"
    (match r.se, r.se_iid with
     | Some s, Some si -> s > si && approx (s /. si) (Float.sqrt 2.0)
     | _ -> false);
  check "hand calc z-stat" (approx_opt r.z expected_z);
  check "hand calc two-sided p-value" (approx_opt r.p_two_sided expected_p2);
  check "hand calc one-sided p-value" (approx_opt r.p_one_sided expected_p1);
  check "hand calc 1-look adjusted p = raw p" (approx_opt r.p_adjusted expected_p2);
  check "hand calc alpha_per_look = 0.05" (approx r.alpha_per_look 0.05);
  check "hand calc rejects at alpha=0.05" r.reject;
  (* One pair per week: clustered SE equals naive i.i.d. SE exactly. *)
  let singleton_weeks =
    List.mapi
      (fun i (p : Paired_brier.pair) -> { p with registration_week = 100 + i })
      pairs
  in
  let rs =
    ok_exn
      Paired_brier.error_to_string
      "singleton weeks"
      (Paired_brier.score ~registered singleton_weeks)
  in
  check
    "one pair per week: clustered SE equals naive iid SE"
    (rs.n_clusters = 4
     &&
     match rs.se, rs.se_iid with
     | Some s, Some si -> approx s si
     | _ -> false)
;;

let test_paired_brier_bonferroni () =
  (* Construct 4 weeks with mean_d = -0.05 and SE = 0.024 -> z = -2.083333...
     Two-sided p ≈ 0.03722: rejects at looks=1 (p <= 0.05), does NOT reject at
     looks=2 (p_adjusted = 2 * p ≈ 0.07444 > 0.05, alpha_per_look = 0.025).
     To get exact d_i:
       With p_abl = 0.5, o = 1: ba = 0.25, d = (p_r - 1)^2 - 0.25.
       Want d1 = d2 = -0.098 -> (1-p)^2 = 0.152 -> p = 1 - sqrt(0.152)
       Want d3 = d4 = -0.002 -> (1-p)^2 = 0.248 -> p = 1 - sqrt(0.248)
       mean_d = -0.05, deviations = -0.048, -0.048, +0.048, +0.048
       4 separate weeks: se = sqrt(4 * 0.048^2) / 4 = 0.024
       z = -0.05 / 0.024 = -2.0833333333333335 *)
  let p_good = 1.0 -. Float.sqrt 0.152 in
  let p_flat = 1.0 -. Float.sqrt 0.248 in
  let pairs =
    [ make_pair ~id:"b1" ~week:1 ~pr:(Some p_good) ~pa:(Some 0.5) ~outcome:(Some 1) ()
    ; make_pair ~id:"b2" ~week:2 ~pr:(Some p_good) ~pa:(Some 0.5) ~outcome:(Some 1) ()
    ; make_pair ~id:"b3" ~week:3 ~pr:(Some p_flat) ~pa:(Some 0.5) ~outcome:(Some 1) ()
    ; make_pair ~id:"b4" ~week:4 ~pr:(Some p_flat) ~pa:(Some 0.5) ~outcome:(Some 1) ()
    ]
  in
  let registered = [ "b1"; "b2"; "b3"; "b4" ] in
  let r1 =
    ok_exn
      Paired_brier.error_to_string
      "1-look"
      (Paired_brier.score ~looks:1 ~registered pairs)
  in
  let r2 =
    ok_exn
      Paired_brier.error_to_string
      "2-look"
      (Paired_brier.score ~looks:2 ~registered pairs)
  in
  check "bonferroni z ≈ -2.0833" (approx_opt ~tol:1e-9 r1.z (-0.05 /. 0.024));
  check "bonferroni 1-look rejects (p ≈ 0.0372 <= 0.05)" (r1.reject && r1.looks = 1);
  check
    "bonferroni 2-look does not reject (2*p ≈ 0.0744 > 0.05)"
    ((not r2.reject) && r2.looks = 2 && approx r2.alpha_per_look 0.025);
  check
    "bonferroni p_adjusted = 2 * p_two_sided"
    (match r2.p_two_sided, r2.p_adjusted with
     | Some p, Some pa -> approx pa (2.0 *. p)
     | _ -> false);
  check
    "bonferroni helper clamps at 1.0"
    (Paired_brier.bonferroni ~looks:2 0.7 = Ok 1.0
     && Paired_brier.bonferroni ~looks:1 0.3 = Ok 0.3);
  expect_err
    "bonferroni rejects looks=3"
    Paired_brier.error_to_string
    (( = ) (Paired_brier.Bad_looks 3))
    (Paired_brier.bonferroni ~looks:3 0.02);
  expect_err
    "score rejects looks=0"
    Paired_brier.error_to_string
    (( = ) (Paired_brier.Bad_looks 0))
    (Paired_brier.score ~looks:0 ~registered pairs);
  expect_err
    "score rejects alpha=0"
    Paired_brier.error_to_string
    (function
      | Paired_brier.Bad_alpha _ -> true
      | _ -> false)
    (Paired_brier.score ~alpha:0.0 ~registered pairs);
  expect_err
    "score rejects alpha=1"
    Paired_brier.error_to_string
    (function
      | Paired_brier.Bad_alpha _ -> true
      | _ -> false)
    (Paired_brier.score ~alpha:1.0 ~registered pairs);
  expect_err
    "score rejects alpha=NaN"
    Paired_brier.error_to_string
    (function
      | Paired_brier.Bad_alpha _ -> true
      | _ -> false)
    (Paired_brier.score ~alpha:Float.nan ~registered pairs)
;;

let test_paired_brier_anti_selection_and_edges () =
  let p_pass =
    make_pair
      ~audit_status:Paired_brier.Passed
      ~id:"s1"
      ~week:1
      ~pr:(Some 0.9)
      ~pa:(Some 0.5)
      ~outcome:(Some 1)
      ()
  in
  let p_denied =
    make_pair
      ~audit_status:Paired_brier.Denied
      ~id:"s2"
      ~week:2
      ~pr:(Some 0.1)
      ~pa:(Some 0.5)
      ~outcome:(Some 1)
      ()
  in
  let p_early =
    make_pair
      ~audit_status:Paired_brier.Early_exit
      ~id:"s3"
      ~week:3
      ~pr:(Some 0.2)
      ~pa:(Some 0.5)
      ~outcome:(Some 1)
      ()
  in
  let p_failed =
    make_pair
      ~audit_status:Paired_brier.Failed
      ~id:"s4"
      ~week:4
      ~pr:(Some 0.3)
      ~pa:(Some 0.5)
      ~outcome:(Some 1)
      ()
  in
  let full = [ p_pass; p_denied; p_early; p_failed ] in
  let reg = [ "s1"; "s2"; "s3"; "s4" ] in
  (* Attempting to filter out Denied / Early_exit / Failed pairs MUST fail. *)
  expect_err
    "anti-selection refuses dropping Denied/Early_exit/Failed pairs"
    Paired_brier.error_to_string
    (( = ) (Paired_brier.Dropped_pair "s2"))
    (Paired_brier.score ~registered:reg [ p_pass ]);
  expect_err
    "anti-selection refuses dropping even one Failed pair"
    Paired_brier.error_to_string
    (( = ) (Paired_brier.Dropped_pair "s4"))
    (Paired_brier.score ~registered:reg [ p_pass; p_denied; p_early ]);
  (* Including every pair scores all 4 and reports exact status tallies. *)
  let r =
    ok_exn
      Paired_brier.error_to_string
      "full cohort"
      (Paired_brier.score ~registered:reg full)
  in
  check
    "all audit statuses included in scored cohort"
    (r.n_pairs = 4
     && status_count r Paired_brier.Passed = 1
     && status_count r Paired_brier.Denied = 1
     && status_count r Paired_brier.Early_exit = 1
     && status_count r Paired_brier.Failed = 1
     && status_count r Paired_brier.Unknown = 0
     && r.mean_d > 0.0);
  (* W = 1 single-cluster handling: never silently claim significance. *)
  let one_week =
    [ make_pair ~id:"w1" ~week:5 ~pr:(Some 0.9) ~pa:(Some 0.1) ~outcome:(Some 1) ()
    ; make_pair ~id:"w2" ~week:5 ~pr:(Some 0.95) ~pa:(Some 0.05) ~outcome:(Some 1) ()
    ]
  in
  let r_one =
    ok_exn
      Paired_brier.error_to_string
      "single cluster"
      (Paired_brier.score ~registered:[ "w1"; "w2" ] one_week)
  in
  check
    "W=1 reports Single_cluster with SE=None and reject=false"
    (r_one.n_clusters = 1
     && r_one.inference = Paired_brier.Single_cluster
     && r_one.se = None
     && r_one.z = None
     && r_one.p_two_sided = None
     && r_one.p_adjusted = None
     && not r_one.reject);
  (* Zero_variance across 3 weeks with non-dyadic constant difference (-0.27). *)
  let const_pairs =
    [ make_pair ~id:"z1" ~week:1 ~pr:(Some 0.7) ~pa:(Some 0.4) ~outcome:(Some 1) ()
    ; make_pair ~id:"z2" ~week:2 ~pr:(Some 0.7) ~pa:(Some 0.4) ~outcome:(Some 1) ()
    ; make_pair ~id:"z3" ~week:3 ~pr:(Some 0.7) ~pa:(Some 0.4) ~outcome:(Some 1) ()
    ]
  in
  let r_zero =
    ok_exn
      Paired_brier.error_to_string
      "zero variance"
      (Paired_brier.score ~registered:[ "z1"; "z2"; "z3" ] const_pairs)
  in
  check
    "constant non-dyadic d across 3 weeks yields Zero_variance (no fake z)"
    (r_zero.n_clusters = 3
     && r_zero.inference = Paired_brier.Zero_variance
     && r_zero.se = Some 0.0
     && r_zero.z = None
     && not r_zero.reject);
  (* Negative controls: empty cohort, missing arms, unresolved, bad probs/outcomes. *)
  expect_err
    "empty cohort rejected"
    Paired_brier.error_to_string
    (( = ) Paired_brier.Empty_cohort)
    (Paired_brier.score ~registered:[] []);
  expect_err
    "empty pair_id rejected"
    Paired_brier.error_to_string
    (( = ) Paired_brier.Empty_pair_id)
    (Paired_brier.score
       ~registered:[ "" ]
       [ make_pair ~id:"" ~week:1 ~pr:(Some 0.5) ~pa:(Some 0.5) ~outcome:(Some 1) () ]);
  expect_err
    "duplicate registration rejected"
    Paired_brier.error_to_string
    (( = ) (Paired_brier.Duplicate_registration "d1"))
    (Paired_brier.score ~registered:[ "d1"; "d1" ] [ p_pass ]);
  expect_err
    "duplicate pair rejected"
    Paired_brier.error_to_string
    (( = ) (Paired_brier.Duplicate_pair "s1"))
    (Paired_brier.score ~registered:[ "s1" ] [ p_pass; p_pass ]);
  expect_err
    "unregistered pair rejected"
    Paired_brier.error_to_string
    (( = ) (Paired_brier.Unregistered_pair "s2"))
    (Paired_brier.score ~registered:[ "s1" ] [ p_pass; p_denied ]);
  expect_err
    "missing reading arm rejected"
    Paired_brier.error_to_string
    (( = ) (Paired_brier.Missing_arm ("m1", Paired_brier.Reading)))
    (Paired_brier.score
       ~registered:[ "m1" ]
       [ make_pair ~id:"m1" ~week:1 ~pr:None ~pa:(Some 0.5) ~outcome:(Some 1) () ]);
  expect_err
    "missing ablation arm rejected"
    Paired_brier.error_to_string
    (( = ) (Paired_brier.Missing_arm ("m2", Paired_brier.Ablation)))
    (Paired_brier.score
       ~registered:[ "m2" ]
       [ make_pair ~id:"m2" ~week:1 ~pr:(Some 0.5) ~pa:None ~outcome:(Some 1) () ]);
  expect_err
    "unresolved pair rejected"
    Paired_brier.error_to_string
    (( = ) (Paired_brier.Unresolved "u1"))
    (Paired_brier.score
       ~registered:[ "u1" ]
       [ make_pair ~id:"u1" ~week:1 ~pr:(Some 0.5) ~pa:(Some 0.5) ~outcome:None () ]);
  List.iter
    (fun bad_p ->
       expect_err
         (Printf.sprintf "invalid reading prob %g rejected" bad_p)
         Paired_brier.error_to_string
         (function
           | Paired_brier.Bad_probability ("bp", Paired_brier.Reading, _) -> true
           | _ -> false)
         (Paired_brier.score
            ~registered:[ "bp" ]
            [ make_pair
                ~id:"bp"
                ~week:1
                ~pr:(Some bad_p)
                ~pa:(Some 0.5)
                ~outcome:(Some 1)
                ()
            ]);
       expect_err
         (Printf.sprintf "invalid ablation prob %g rejected" bad_p)
         Paired_brier.error_to_string
         (function
           | Paired_brier.Bad_probability ("ba", Paired_brier.Ablation, _) -> true
           | _ -> false)
         (Paired_brier.score
            ~registered:[ "ba" ]
            [ make_pair
                ~id:"ba"
                ~week:1
                ~pr:(Some 0.5)
                ~pa:(Some bad_p)
                ~outcome:(Some 0)
                ()
            ]))
    [ Float.nan; -0.001; 1.001; Float.infinity; Float.neg_infinity ];
  List.iter
    (fun bad_o ->
       expect_err
         (Printf.sprintf "invalid outcome %d rejected" bad_o)
         Paired_brier.error_to_string
         (( = ) (Paired_brier.Bad_outcome ("bo", bad_o)))
         (Paired_brier.score
            ~registered:[ "bo" ]
            [ make_pair
                ~id:"bo"
                ~week:1
                ~pr:(Some 0.5)
                ~pa:(Some 0.5)
                ~outcome:(Some bad_o)
                ()
            ]))
    [ -1; 2; 99 ];
  (* UTC Monday week boundaries *)
  check
    "week_index: 1970-01-01 (Thu) is week 0"
    (Paired_brier.week_index (time "1970-01-01T00:00:00Z") = 0);
  check
    "week_index: 1969-12-28 (Sun) is week -1, 1969-12-29 (Mon) is week 0"
    (Paired_brier.week_index (time "1969-12-28T23:59:59Z") = -1
     && Paired_brier.week_index (time "1969-12-29T00:00:00Z") = 0);
  check
    "week_index: Sunday 23:59:59 and Monday 00:00:00 sit in adjacent weeks"
    (Paired_brier.week_index (time "2026-01-05T00:00:00Z")
     - Paired_brier.week_index (time "2026-01-04T23:59:59.999999Z")
     = 1)
;;

(* 2. Manifest scientific vs. operational identity split tests *)

let test_manifest_identity_split () =
  let sci : Manifest.scientific =
    { model = "gemini-4-neon"
    ; briefs = [ "reading", "sha256:aaa111"; "ablation", "sha256:bbb222" ]
    ; tool_surface = [ "Read"; "Bash"; "Write" ]
    ; scoring = "paired-brier-weekly-cluster-v1"
    ; allowlist = [ "api.fiscaldata.treasury.gov"; "www.federalreserve.gov" ]
    }
  in
  let op1 : Manifest.operational =
    { commit = "7182f67a00000000000000000000000000000001"
    ; image = "ghcr.io/lab/moneymachine@sha256:111111"
    }
  in
  let op2 : Manifest.operational =
    { commit = "9999999b00000000000000000000000000000002"
    ; image = "ghcr.io/lab/moneymachine@sha256:222222"
    }
  in
  let m1 : Manifest.t = { scientific = sci; operational = op1 } in
  let m2 : Manifest.t = { scientific = sci; operational = op2 } in
  let d1 = ok_exn Manifest.error_to_string "digest m1" (Manifest.digest m1) in
  let d2 = ok_exn Manifest.error_to_string "digest m2" (Manifest.digest m2) in
  let d_sci =
    ok_exn Manifest.error_to_string "scientific_digest" (Manifest.scientific_digest sci)
  in
  let sci_raw =
    ok_exn Manifest.error_to_string "scientific_json" (Manifest.scientific_json sci)
  in
  let op1_raw =
    ok_exn Manifest.error_to_string "operational_json 1" (Manifest.operational_json op1)
  in
  let op2_raw =
    ok_exn Manifest.error_to_string "operational_json 2" (Manifest.operational_json op2)
  in
  check
    "scientific_digest is 64-char sha256 of canonical JSON"
    (d_sci = Ledger.Impl.sha256_hex sci_raw && String.length d_sci = 64);
  check
    "changing commit and image preserves scientific_digest byte-for-byte"
    (d1 = d2 && d1 = d_sci);
  check "operational_json reflects operational changes separately" (op1_raw <> op2_raw);
  check
    "same_scientific_identity true across operational patch"
    (Manifest.same_scientific_identity m1 m2 = Ok true);
  (* Order of briefs, tool_surface, allowlist is canonicalized. *)
  let sci_permuted : Manifest.scientific =
    { sci with
      briefs = List.rev sci.briefs
    ; tool_surface = List.rev sci.tool_surface
    ; allowlist = List.rev sci.allowlist
    }
  in
  check
    "canonical sorting makes field permutations preserve scientific_digest"
    (Manifest.scientific_digest sci_permuted = Ok d_sci);
  (* Changing ANY scientific field MUST change scientific_digest. *)
  let mutations =
    [ "model", { sci with model = "claude-opus-5-5" }
    ; ( "briefs"
      , { sci with briefs = [ "reading", "sha256:aaa112"; "ablation", "sha256:bbb222" ] }
      )
    ; "tool_surface", { sci with tool_surface = [ "Read"; "Write" ] }
    ; "scoring", { sci with scoring = "paired-brier-weekly-cluster-v2" }
    ; "allowlist", { sci with allowlist = [ "api.fiscaldata.treasury.gov" ] }
    ; "empty allowlist", { sci with allowlist = [] }
    ]
  in
  List.iter
    (fun (field, mutated) ->
       let dm =
         ok_exn
           Manifest.error_to_string
           ("mutated " ^ field)
           (Manifest.scientific_digest mutated)
       in
       check ("changing scientific." ^ field ^ " changes scientific_digest") (dm <> d_sci);
       check
         ("same_scientific_identity false when " ^ field ^ " changes")
         (Manifest.same_scientific_identity m1 { scientific = mutated; operational = op1 }
          = Ok false))
    mutations;
  (* JSON round-trip and tamper detection. *)
  let j1 = ok_exn Manifest.error_to_string "to_json" (Manifest.to_json m1) in
  let parsed = ok_exn Manifest.error_to_string "of_json" (Manifest.of_json j1) in
  check
    "manifest to_json/of_json round-trip preserves digest and operational"
    (Manifest.digest parsed = Ok d1 && parsed.operational = op1);
  let tampered_json =
    match j1 with
    | `Assoc kv ->
      `Assoc
        (List.map
           (fun (k, v) ->
              if k = "scientific_digest" then k, `String (String.make 64 '0') else k, v)
           kv)
    | _ -> failwith "expected assoc"
  in
  expect_err
    "of_json rejects mismatched scientific_digest"
    Manifest.error_to_string
    (function
      | Manifest.Invalid_manifest _ -> true
      | _ -> false)
    (Manifest.of_json tampered_json);
  (* Validation negative controls. *)
  expect_err
    "empty operational.commit rejected"
    Manifest.error_to_string
    (( = ) (Manifest.Empty_field "commit"))
    (Manifest.digest { scientific = sci; operational = { op1 with commit = "  " } });
  expect_err
    "empty operational.image rejected"
    Manifest.error_to_string
    (( = ) (Manifest.Empty_field "image"))
    (Manifest.digest { scientific = sci; operational = { op1 with image = "" } });
  expect_err
    "empty scientific.model rejected"
    Manifest.error_to_string
    (( = ) (Manifest.Empty_field "model"))
    (Manifest.scientific_digest { sci with model = "" });
  expect_err
    "empty scientific.scoring rejected"
    Manifest.error_to_string
    (( = ) (Manifest.Empty_field "scoring"))
    (Manifest.scientific_digest { sci with scoring = " " });
  expect_err
    "empty scientific.briefs rejected"
    Manifest.error_to_string
    (( = ) Manifest.Empty_briefs)
    (Manifest.scientific_digest { sci with briefs = [] });
  expect_err
    "duplicate allowlist entry rejected"
    Manifest.error_to_string
    (( = ) (Manifest.Duplicate_entry ("allowlist", "a.example")))
    (Manifest.scientific_digest { sci with allowlist = [ "a.example"; "a.example" ] });
  expect_err
    "duplicate brief key rejected"
    Manifest.error_to_string
    (( = ) (Manifest.Duplicate_entry ("briefs", "reading")))
    (Manifest.scientific_digest
       { sci with briefs = [ "reading", "h1"; "reading", "h2" ] });
  expect_err
    "invalid UTF-8 in model rejected via canonical_json"
    Manifest.error_to_string
    (function
      | Manifest.Canonical_error (Ledger.Unsupported _) -> true
      | _ -> false)
    (Manifest.scientific_digest { sci with model = "bad\xe9" })
;;

(* 3. End-to-end disposable SQLite ledger + Ablation_ledger + Paired_brier tests *)

let read_file_bytes path =
  let ic = open_in_bin path in
  Fun.protect
    ~finally:(fun () -> close_in ic)
    (fun () -> really_input_string ic (in_channel_length ic))
;;

let with_temp_dir f =
  let dir = Filename.temp_dir "ablation_test" "" in
  Fun.protect
    ~finally:(fun () ->
      Array.iter (fun file -> Sys.remove (Filename.concat dir file)) (Sys.readdir dir);
      Sys.rmdir dir)
    (fun () -> f dir)
;;

let test_ledger_end_to_end () =
  with_temp_dir (fun dir ->
    let db_path = Filename.concat dir "ablation.db" in
    let now = ref (time "2026-01-05T10:00:00Z") in
    let ledger =
      ok_exn
        Ledger.error_to_string
        "open simulation ledger"
        (Ledger.open_ledger (Ledger.Simulation (fun () -> !now)) db_path)
    in
    let sci : Manifest.scientific =
      { model = "gemini-4-neon"
      ; briefs = [ "reading", "sha256:r1"; "ablation", "sha256:a1" ]
      ; tool_surface = [ "Read"; "Bash" ]
      ; scoring = "paired-brier-v1"
      ; allowlist = [ "api.fiscaldata.treasury.gov" ]
      }
    in
    let sci_digest =
      ok_exn Manifest.error_to_string "sci digest" (Manifest.scientific_digest sci)
    in
    let op_v1 : Manifest.operational = { commit = "aaa1111"; image = "img:v1" } in
    let op_v2 : Manifest.operational = { commit = "bbb2222"; image = "img:v2" } in
    (* Submit an unrelated non-paired forecast first to prove linkage ignores it. *)
    ignore
      (ok_exn
         Ledger.error_to_string
         "submit unpaired control"
         (Ledger.submit_forecast
            ledger
            (Ledger.forecast
               ~forecast_id:"control-unpaired"
               ~pod_id:"baseline"
               ~entity_id:"CONTROL"
               ~target_event:"UNPAIRED_EVENT"
               ~horizon_end:(time "2026-01-06T00:00:00Z")
               ~prob_estimate:0.5
               ~rationale_citations:[ `Assoc [ "note", `String "standalone" ] ]
               ())));
    let submit_pair ~ts ~horizon ~pair_id ~entity ~event ~pr ~pa ~status ~op =
      now := time ts;
      let horizon_end = time horizon in
      let r_cit =
        Ablation_ledger.linkage_citation
          ~audit_status:status
          ~scientific_digest:sci_digest
          ~operational:op
          ~pair_id
          ~arm:Paired_brier.Reading
          ()
      in
      let a_cit =
        Ablation_ledger.linkage_citation
          ~audit_status:Paired_brier.Passed
          ~scientific_digest:sci_digest
          ~operational:op
          ~pair_id
          ~arm:Paired_brier.Ablation
          ()
      in
      let r_entry =
        ok_exn
          Ledger.error_to_string
          ("submit reading " ^ pair_id)
          (Ledger.submit_forecast
             ledger
             (Ledger.forecast
                ~forecast_id:(pair_id ^ "-reading")
                ~pod_id:"reading"
                ~entity_id:entity
                ~target_event:event
                ~horizon_end
                ~prob_estimate:pr
                ~rationale_citations:
                  [ r_cit; `Assoc [ "doc_sha256", `String (Ledger.sha256_hex pair_id) ] ]
                ()))
      in
      let a_entry =
        ok_exn
          Ledger.error_to_string
          ("submit ablation " ^ pair_id)
          (Ledger.submit_forecast
             ledger
             (Ledger.forecast
                ~forecast_id:(pair_id ^ "-ablation")
                ~pod_id:"ablation"
                ~entity_id:entity
                ~target_event:event
                ~horizon_end
                ~prob_estimate:pa
                ~rationale_citations:[ a_cit ]
                ()))
      in
      r_entry, a_entry
    in
    (* Two pairs in week 1 (2026-01-05..11), two pairs in week 2 (2026-01-12..18),
       matching the exact hand-calculated Brier example above, while exercising
       Denied/Early_exit/Failed audit statuses and an operational commit/image bump
       in week 2 without changing scientific_digest! *)
    let _ =
      submit_pair
        ~ts:"2026-01-05T12:00:00Z"
        ~horizon:"2026-01-08T00:00:00Z"
        ~pair_id:"pair-01"
        ~entity:"E1"
        ~event:"EV1"
        ~pr:0.8
        ~pa:0.5
        ~status:Paired_brier.Passed
        ~op:op_v1
    in
    let _ =
      submit_pair
        ~ts:"2026-01-07T12:00:00Z"
        ~horizon:"2026-01-09T00:00:00Z"
        ~pair_id:"pair-02"
        ~entity:"E2"
        ~event:"EV2"
        ~pr:0.2
        ~pa:0.5
        ~status:Paired_brier.Early_exit
        ~op:op_v1
    in
    let _ =
      submit_pair
        ~ts:"2026-01-12T12:00:00Z"
        ~horizon:"2026-01-15T00:00:00Z"
        ~pair_id:"pair-03"
        ~entity:"E3"
        ~event:"EV3"
        ~pr:0.6
        ~pa:0.5
        ~status:Paired_brier.Failed
        ~op:op_v2
    in
    let _ =
      submit_pair
        ~ts:"2026-01-14T12:00:00Z"
        ~horizon:"2026-01-16T00:00:00Z"
        ~pair_id:"pair-04"
        ~entity:"E4"
        ~event:"EV4"
        ~pr:0.4
        ~pa:0.5
        ~status:Paired_brier.Denied
        ~op:op_v2
    in
    (* Before resolution: score_db must refuse with Unresolved. *)
    expect_err
      "e2e score_db rejects unresolved cohort"
      Ablation_ledger.error_to_string
      (function
        | Ablation_ledger.Scoring_error (Paired_brier.Unresolved "pair-01") -> true
        | _ -> false)
      (Ablation_ledger.score_db ~scientific_digest:sci_digest db_path);
    (* Resolve only reading arm of pair-01 -> still unresolved. *)
    now := time "2026-01-20T00:00:00Z";
    let ev = Ledger.sha256_hex "settlement-evidence" in
    ok_exn
      Ledger.error_to_string
      "resolve pair-01 reading"
      (Ledger.resolve_forecast
         ledger
         ~forecast_id:"pair-01-reading"
         ~outcome:1
         ~evidence_hash:ev);
    expect_err
      "e2e score_db rejects partially resolved pair (only reading resolved)"
      Ablation_ledger.error_to_string
      (function
        | Ablation_ledger.Scoring_error (Paired_brier.Unresolved "pair-01") -> true
        | _ -> false)
      (Ablation_ledger.score_db ~scientific_digest:sci_digest db_path);
    (* Resolve remaining arms. *)
    List.iter
      (fun (fid, outcome) ->
         ok_exn
           Ledger.error_to_string
           ("resolve " ^ fid)
           (Ledger.resolve_forecast ledger ~forecast_id:fid ~outcome ~evidence_hash:ev))
      [ "pair-01-ablation", 1
      ; "pair-02-reading", 0
      ; "pair-02-ablation", 0
      ; "pair-03-reading", 1
      ; "pair-03-ablation", 1
      ; "pair-04-reading", 0
      ; "pair-04-ablation", 0
      ];
    check "e2e ledger chain verifies" (Ledger.verify_chain ledger = Ok true);
    (* Snapshot DB bytes and directory files to verify read-only behavior. *)
    let bytes_before = read_file_bytes db_path in
    let dir_before = Array.to_list (Sys.readdir dir) |> List.sort String.compare in
    let matched =
      ok_exn
        Ablation_ledger.error_to_string
        "read_pairs"
        (Ablation_ledger.read_pairs db_path)
    in
    check
      "e2e read_pairs extracts 4 pairs and ignores standalone control"
      (List.length matched = 4
       && List.map (fun (m : Ablation_ledger.matched_pair) -> m.pair_id) matched
          = [ "pair-01"; "pair-02"; "pair-03"; "pair-04" ]);
    let report =
      ok_exn
        Ablation_ledger.error_to_string
        "score_db"
        (Ablation_ledger.score_db ~scientific_digest:sci_digest db_path)
    in
    let bytes_after = read_file_bytes db_path in
    let dir_after = Array.to_list (Sys.readdir dir) |> List.sort String.compare in
    check
      "e2e read_pairs and score_db are strictly read-only (bytes & dir unchanged)"
      (bytes_before = bytes_after && dir_before = dir_after);
    check
      "e2e score_db matches exact hand-calculated mean_d, SE, clusters, statuses"
      (report.n_pairs = 4
       && report.n_clusters = 2
       && approx report.mean_d (-0.15)
       && approx_opt report.se (0.03 *. Float.sqrt 2.0)
       && approx_opt report.se_iid 0.03
       && status_count report Paired_brier.Passed = 1
       && status_count report Paired_brier.Early_exit = 1
       && status_count report Paired_brier.Failed = 1
       && status_count report Paired_brier.Denied = 1
       && report.reject);
    (* Wrong scientific_digest must fail (never pool scientific versions). *)
    expect_err
      "e2e score_db rejects wrong expected scientific_digest"
      Ablation_ledger.error_to_string
      (( = ) (Ablation_ledger.Mismatched_scientific_digest "pair-01"))
      (Ablation_ledger.score_db ~scientific_digest:(String.make 64 'f') db_path);
    (* Explicit registered list catches missing/dropped pair. *)
    expect_err
      "e2e score_db catches missing registered pair"
      Ablation_ledger.error_to_string
      (( = ) (Ablation_ledger.Scoring_error (Paired_brier.Dropped_pair "pair-05")))
      (Ablation_ledger.score_db
         ~registered:[ "pair-01"; "pair-02"; "pair-03"; "pair-04"; "pair-05" ]
         db_path);
    (* Tampered SQLite database must be rejected by score_db. *)
    let db = Sqlite3.db_open db_path in
    Fun.protect
      ~finally:(fun () -> ignore (Sqlite3.db_close db))
      (fun () ->
         ignore (Sqlite3.exec db "DROP TRIGGER forecasts_no_update");
         ignore
           (Sqlite3.exec
              db
              "UPDATE forecasts SET prob_estimate = 0.99 WHERE forecast_id = \
               'pair-01-reading'"));
    expect_err
      "e2e score_db rejects tampered hash chain"
      Ablation_ledger.error_to_string
      (function
        | Ablation_ledger.Tampered_ledger _ -> true
        | _ -> false)
      (Ablation_ledger.score_db db_path))
;;

let test_ledger_negative_controls () =
  (* Plain {pair_id, arm} citation interoperability + negative controls. *)
  with_temp_dir (fun dir ->
    let ev = Ledger.sha256_hex "ev" in
    (* A. Plain citation without "kind" works cleanly. *)
    let plain_db = Filename.concat dir "plain.db" in
    let now = ref (time "2026-02-02T00:00:00Z") in
    let l_plain =
      ok_exn
        Ledger.error_to_string
        "open plain"
        (Ledger.open_ledger (Ledger.Simulation (fun () -> !now)) plain_db)
    in
    let submit_plain fid arm prob week_ts =
      now := time week_ts;
      ignore
        (ok_exn
           Ledger.error_to_string
           ("submit " ^ fid)
           (Ledger.submit_forecast
              l_plain
              (Ledger.forecast
                 ~forecast_id:fid
                 ~pod_id:arm
                 ~entity_id:"ENT"
                 ~target_event:"EVT"
                 ~horizon_end:(time "2026-03-01T00:00:00Z")
                 ~prob_estimate:prob
                 ~rationale_citations:
                   [ `Assoc
                       [ "pair_id", `String (String.sub fid 0 2); "arm", `String arm ]
                   ]
                 ())))
    in
    submit_plain "p1-r" "reading" 0.8 "2026-02-02T00:00:00Z";
    submit_plain "p1-a" "ablation" 0.5 "2026-02-02T00:01:00Z";
    submit_plain "p2-r" "reading" 0.6 "2026-02-09T00:00:00Z";
    submit_plain "p2-a" "ablation" 0.5 "2026-02-09T00:01:00Z";
    now := time "2026-03-02T00:00:00Z";
    List.iter
      (fun fid ->
         ok_exn
           Ledger.error_to_string
           ("resolve " ^ fid)
           (Ledger.resolve_forecast l_plain ~forecast_id:fid ~outcome:1 ~evidence_hash:ev))
      [ "p1-r"; "p1-a"; "p2-r"; "p2-a" ];
    let r_plain =
      ok_exn
        Ablation_ledger.error_to_string
        "score plain"
        (Ablation_ledger.score_db plain_db)
    in
    check
      "plain {pair_id, arm} citations score cleanly across 2 weeks"
      (r_plain.n_pairs = 2 && r_plain.n_clusters = 2 && approx r_plain.mean_d (-0.15));
    (* B. Missing ablation arm rejected. *)
    let missing_db = Filename.concat dir "missing.db" in
    let now_m = ref (time "2026-02-02T00:00:00Z") in
    let l_miss =
      ok_exn
        Ledger.error_to_string
        "open missing"
        (Ledger.open_ledger (Ledger.Simulation (fun () -> !now_m)) missing_db)
    in
    ignore
      (ok_exn
         Ledger.error_to_string
         "submit orphan reading"
         (Ledger.submit_forecast
            l_miss
            (Ledger.forecast
               ~forecast_id:"orphan-r"
               ~pod_id:"reading"
               ~entity_id:"E"
               ~target_event:"T"
               ~horizon_end:(time "2026-02-05T00:00:00Z")
               ~prob_estimate:0.7
               ~rationale_citations:
                 [ Ablation_ledger.linkage_citation
                     ~pair_id:"orphan"
                     ~arm:Paired_brier.Reading
                     ()
                 ]
               ())));
    expect_err
      "ledger missing ablation arm rejected"
      Ablation_ledger.error_to_string
      (( = )
         (Ablation_ledger.Scoring_error
            (Paired_brier.Missing_arm ("orphan", Paired_brier.Ablation))))
      (Ablation_ledger.score_db missing_db);
    (* C. Duplicate arm for same pair_id rejected. *)
    ignore
      (ok_exn
         Ledger.error_to_string
         "submit dup reading"
         (Ledger.submit_forecast
            l_miss
            (Ledger.forecast
               ~forecast_id:"orphan-r2"
               ~pod_id:"reading"
               ~entity_id:"E"
               ~target_event:"T"
               ~horizon_end:(time "2026-02-05T00:00:00Z")
               ~prob_estimate:0.6
               ~rationale_citations:
                 [ Ablation_ledger.linkage_citation
                     ~pair_id:"orphan"
                     ~arm:Paired_brier.Reading
                     ()
                 ]
               ())));
    expect_err
      "ledger duplicate arm rejected"
      Ablation_ledger.error_to_string
      (( = ) (Ablation_ledger.Duplicate_arm ("orphan", Paired_brier.Reading)))
      (Ablation_ledger.read_pairs missing_db);
    (* D. Mismatched target between reading and ablation arms rejected. *)
    let mismatch_db = Filename.concat dir "mismatch.db" in
    let now_x = ref (time "2026-02-02T00:00:00Z") in
    let l_mis =
      ok_exn
        Ledger.error_to_string
        "open mismatch"
        (Ledger.open_ledger (Ledger.Simulation (fun () -> !now_x)) mismatch_db)
    in
    ignore
      (ok_exn
         Ledger.error_to_string
         "submit r mismatch"
         (Ledger.submit_forecast
            l_mis
            (Ledger.forecast
               ~forecast_id:"m-r"
               ~pod_id:"reading"
               ~entity_id:"E1"
               ~target_event:"T1"
               ~horizon_end:(time "2026-02-05T00:00:00Z")
               ~prob_estimate:0.7
               ~rationale_citations:
                 [ Ablation_ledger.linkage_citation
                     ~pair_id:"m1"
                     ~arm:Paired_brier.Reading
                     ()
                 ]
               ())));
    ignore
      (ok_exn
         Ledger.error_to_string
         "submit a mismatch"
         (Ledger.submit_forecast
            l_mis
            (Ledger.forecast
               ~forecast_id:"m-a"
               ~pod_id:"ablation"
               ~entity_id:"E1"
               ~target_event:"T2"
               ~horizon_end:(time "2026-02-05T00:00:00Z")
               ~prob_estimate:0.5
               ~rationale_citations:
                 [ Ablation_ledger.linkage_citation
                     ~pair_id:"m1"
                     ~arm:Paired_brier.Ablation
                     ()
                 ]
               ())));
    expect_err
      "ledger mismatched pair target rejected"
      Ablation_ledger.error_to_string
      (( = ) (Ablation_ledger.Mismatched_pair_target "m1"))
      (Ablation_ledger.score_db mismatch_db);
    (* E. Conflicting outcomes between arms rejected. *)
    let conflict_db = Filename.concat dir "conflict.db" in
    let now_c = ref (time "2026-02-02T00:00:00Z") in
    let l_con =
      ok_exn
        Ledger.error_to_string
        "open conflict"
        (Ledger.open_ledger (Ledger.Simulation (fun () -> !now_c)) conflict_db)
    in
    ignore
      (ok_exn
         Ledger.error_to_string
         "submit c-r"
         (Ledger.submit_forecast
            l_con
            (Ledger.forecast
               ~forecast_id:"c-r"
               ~pod_id:"reading"
               ~entity_id:"E1"
               ~target_event:"T1"
               ~horizon_end:(time "2026-02-05T00:00:00Z")
               ~prob_estimate:0.7
               ~rationale_citations:
                 [ Ablation_ledger.linkage_citation
                     ~pair_id:"c1"
                     ~arm:Paired_brier.Reading
                     ()
                 ]
               ())));
    ignore
      (ok_exn
         Ledger.error_to_string
         "submit c-a"
         (Ledger.submit_forecast
            l_con
            (Ledger.forecast
               ~forecast_id:"c-a"
               ~pod_id:"ablation"
               ~entity_id:"E1"
               ~target_event:"T1"
               ~horizon_end:(time "2026-02-05T00:00:00Z")
               ~prob_estimate:0.5
               ~rationale_citations:
                 [ Ablation_ledger.linkage_citation
                     ~pair_id:"c1"
                     ~arm:Paired_brier.Ablation
                     ()
                 ]
               ())));
    now_c := time "2026-02-06T00:00:00Z";
    ok_exn
      Ledger.error_to_string
      "resolve c-r"
      (Ledger.resolve_forecast l_con ~forecast_id:"c-r" ~outcome:1 ~evidence_hash:ev);
    ok_exn
      Ledger.error_to_string
      "resolve c-a"
      (Ledger.resolve_forecast l_con ~forecast_id:"c-a" ~outcome:0 ~evidence_hash:ev);
    expect_err
      "ledger conflicting arm outcomes rejected"
      Ablation_ledger.error_to_string
      (( = ) (Ablation_ledger.Conflicting_outcomes "c1"))
      (Ablation_ledger.score_db conflict_db))
;;

let () =
  test_paired_brier_hand_calc ();
  test_paired_brier_bonferroni ();
  test_paired_brier_anti_selection_and_edges ();
  test_manifest_identity_split ();
  test_ledger_end_to_end ();
  test_ledger_negative_controls ();
  if !failures > 0
  then (
    Printf.eprintf "%d failure(s)\n" !failures;
    exit 1)
  else Printf.printf "all ablation checks passed\n"
;;

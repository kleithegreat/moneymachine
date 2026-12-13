open Core

let default_view : Mmfabric.Pit.pod_view =
  { allowed_sources = None
  ; allowed_licenses = None
  ; min_quality = 0
  ; polarity_filter = None
  }
;;

let make_obs
      ?(entity = "USA")
      ?(source = "fred")
      ?(metric = "payems")
      ~event_time
      ~known_at
      ~revision_id
      ?(obs_id = revision_id)
      ?(state = Mmfabric.Pit.Original)
      ?(polarity = Mmfabric.Pit.Obs)
      ?(quality = 100)
      ?(license = "PUBLIC_DOMAIN")
      ()
  : Mmfabric.Pit.obs
  =
  { key = { entity; source; metric; event_time; polarity }
  ; known_at
  ; revision_id
  ; obs_id
  ; state
  ; quality
  ; license
  }
;;

let%expect_test
    "PIT retractions never resurrect earlier revisions and exclude future rows"
  =
  let key : Mmfabric.Pit.obs_key =
    { entity = "USA"
    ; source = "fred"
    ; metric = "payems"
    ; event_time = 100
    ; polarity = Obs
    }
  in
  let v1 = make_obs ~event_time:100 ~known_at:110 ~revision_id:1 ~state:Original () in
  let v2 = make_obs ~event_time:100 ~known_at:150 ~revision_id:2 ~state:Restated () in
  let v3 = make_obs ~event_time:100 ~known_at:200 ~revision_id:3 ~state:Retracted () in
  let rows = [ v1; v2; v3 ] in
  let at ts =
    match Mmfabric.Pit.pit_latest rows default_view ~as_of:ts key with
    | None -> "none"
    | Some o -> sprintf "rev=%d" o.revision_id
  in
  printf "t105=%s t120=%s t160=%s t210=%s\n" (at 105) (at 120) (at 160) (at 210);
  [%expect {| t105=none t120=rev=1 t160=rev=2 t210=none |}]
;;

let%test_unit "no fallback past a low-quality winner or across polarity" =
  let original = make_obs ~event_time:0 ~known_at:1 ~revision_id:1 () in
  let forecast = make_obs ~event_time:0 ~known_at:2 ~revision_id:1 ~polarity:Fcst () in
  let view = { default_view with min_quality = 50 } in
  let latest rows = Mmfabric.Pit.pit_latest rows view ~as_of:5 original.key in
  assert (
    Option.equal Mmfabric.Pit.equal_obs (latest [ original; forecast ]) (Some original));
  List.iter [ Mmfabric.Pit.Retracted; Restated ] ~f:(fun state ->
    let later = make_obs ~event_time:0 ~known_at:3 ~revision_id:2 ~quality:0 ~state () in
    assert (Option.is_none (latest [ original; later; forecast ])))
;;

let%expect_test "ASOF join selects latest visible event_time <= left_event_time" =
  let r1 = make_obs ~metric:"yield" ~event_time:90 ~known_at:95 ~revision_id:1 () in
  let r2 = make_obs ~metric:"yield" ~event_time:102 ~known_at:300 ~revision_id:2 () in
  let match_t200 =
    Mmfabric.Pit.asof_match [ r1; r2 ] default_view ~as_of:200 ~left_event_time:105
  in
  let rev_str =
    Option.value_map match_t200 ~default:"none" ~f:(fun r ->
      sprintf "ev=%d" r.key.event_time)
  in
  print_endline rev_str;
  [%expect {| ev=90 |}]
;;

let%test_unit "indexed ASOF agrees with per-row PIT, including simultaneous events" =
  let open Mmfabric.Pit in
  let a = make_obs ~event_time:10 ~known_at:11 ~revision_id:1 () in
  let b = { a with key = { a.key with entity = "other" } } in
  let rows =
    [ a
    ; b
    ; { a with state = Retracted }
    ; { a with known_at = 12; quality = 0 }
    ; { b with known_at = 12; license = "hidden" }
    ; { b with known_at = 13; state = Retracted }
    ; make_obs ~event_time:9 ~known_at:9 ~revision_id:1 ()
    ]
  in
  let view =
    { default_view with min_quality = 1; allowed_licenses = Some [ "PUBLIC_DOMAIN" ] }
  in
  List.iter
    [ rows; List.rev rows; [ b; a ]; [ a; b ] ]
    ~f:(fun rows ->
      List.iter [ 8; 9; 10 ] ~f:(fun left_event_time ->
        List.iter [ 8; 9; 11; 12; 13 ] ~f:(fun as_of ->
          let expected =
            List.fold rows ~init:None ~f:(fun best r ->
              if
                r.key.event_time <= left_event_time
                && Option.equal equal_obs (pit_latest rows view ~as_of r.key) (Some r)
                && Option.for_all best ~f:(fun prev ->
                  prev.key.event_time <= r.key.event_time)
              then Some r
              else best)
          in
          assert (
            Option.equal equal_obs expected (asof_match rows view ~as_of ~left_event_time)))))
;;

let assert_same what got expect =
  if not (Option.equal Mmfabric.Pit.equal_obs got expect)
  then
    raise_s
      [%message
        "index differs from scan"
          (what : string)
          (got : Mmfabric.Pit.obs option)
          (expect : Mmfabric.Pit.obs option)]
;;

let%test_unit "index keeps rightmost ties, duplicates and no-fallback semantics" =
  let open Mmfabric.Pit in
  let a = make_obs ~event_time:10 ~known_at:11 ~revision_id:1 () in
  let b = { a with key = { a.key with entity = "other" } } in
  let early = make_obs ~event_time:5 ~known_at:6 ~revision_id:1 () in
  let check rows ~as_of ~left expected =
    let got =
      Index.asof_match (Index.build rows default_view ~as_of) ~left_event_time:left
    in
    assert_same "expected" got expected;
    assert_same "scan" got (asof_match rows default_view ~as_of ~left_event_time:left)
  in
  (* Different keys at the same event time: the rightmost winner wins. *)
  check [ early; a; b ] ~as_of:20 ~left:10 (Some b);
  check [ early; b; a ] ~as_of:20 ~left:10 (Some a);
  (* An equal-rank duplicate replaces its predecessor; an unusable one hides it. *)
  let a_dup = { a with license = "other" } in
  check [ early; a; a_dup ] ~as_of:20 ~left:10 (Some a_dup);
  check [ early; a_dup; a ] ~as_of:20 ~left:10 (Some a);
  check [ early; a; { a with quality = -1 } ] ~as_of:20 ~left:10 (Some early);
  check [ early; a; { a with state = Retracted } ] ~as_of:20 ~left:10 (Some early);
  (* A retraction received after the cutoff is invisible. *)
  check
    [ early; a; { a with known_at = 21; state = Retracted } ]
    ~as_of:20
    ~left:10
    (Some a);
  check [ early; a ] ~as_of:20 ~left:9 (Some early);
  check [ early; a ] ~as_of:20 ~left:4 None;
  check [ early; a ] ~as_of:10 ~left:10 (Some early)
;;

let%test_unit "an index answers only for its own view and cutoff" =
  let open Mmfabric.Pit in
  let fred = make_obs ~event_time:10 ~known_at:11 ~revision_id:1 () in
  let bls = make_obs ~source:"bls" ~event_time:12 ~known_at:13 ~revision_id:1 () in
  let late = make_obs ~event_time:14 ~known_at:30 ~revision_id:1 () in
  let rows = [ fred; bls; late ] in
  let only_fred = { default_view with allowed_sources = Some [ "fred" ] } in
  let index = Index.build rows only_fred ~as_of:20 in
  let everything = Index.build rows default_view ~as_of:20 in
  assert_same "own view" (Index.asof_match index ~left_event_time:100) (Some fred);
  assert_same "other view" (Index.pit_latest index bls.key) None;
  assert_same "future" (Index.pit_latest index late.key) None;
  assert_same "all" (Index.asof_match everything ~left_event_time:100) (Some bls);
  assert_same "unchanged" (Index.asof_match index ~left_event_time:100) (Some fred);
  assert (Index.as_of index = 20 && equal_pod_view (Index.view index) only_fred)
;;

module Gen = Base_quickcheck.Generator

(* Tiny domains force key collisions, rank ties, equal event times and exact
   duplicates; every polarity, revision state and boundary quality occurs. *)
let adversarial_obs : Mmfabric.Pit.obs Gen.t =
  let open Gen.Let_syntax in
  let%map entity = Gen.of_list [ "a"; "b" ]
  and source = Gen.of_list [ "s"; "t" ]
  and event_time = Gen.int_inclusive 0 5
  and polarity = Mmfabric.Pit.quickcheck_generator_polarity
  and known_at = Gen.int_inclusive 0 6
  and revision_id = Gen.int_inclusive 0 2
  and obs_id = Gen.int_inclusive 0 1
  and state = Mmfabric.Pit.quickcheck_generator_revision_state
  and quality = Gen.int_inclusive 0 3
  and license = Gen.of_list [ "p"; "q" ] in
  { Mmfabric.Pit.key = { entity; source; metric = "m"; event_time; polarity }
  ; known_at
  ; revision_id
  ; obs_id
  ; state
  ; quality
  ; license
  }
;;

let adversarial_view : Mmfabric.Pit.pod_view Gen.t =
  let open Gen.Let_syntax in
  let%map allowed_sources = Gen.option (Gen.list_filtered [ "s"; "t" ])
  and allowed_licenses = Gen.option (Gen.list_filtered [ "p"; "q" ])
  and min_quality = Gen.int_inclusive 0 3
  and polarity_filter = Gen.option Mmfabric.Pit.quickcheck_generator_polarity in
  { Mmfabric.Pit.allowed_sources; allowed_licenses; min_quality; polarity_filter }
;;

module Adversarial = struct
  type t = Mmfabric.Pit.obs list * Mmfabric.Pit.pod_view [@@deriving sexp_of]

  let quickcheck_generator =
    let open Gen.Let_syntax in
    let%bind rows = Gen.list adversarial_obs in
    let%bind duplicates = Gen.list_filtered rows in
    let%map rows = Gen.list_permutations (rows @ duplicates)
    and view = adversarial_view in
    rows, view
  ;;

  let quickcheck_shrinker = Base_quickcheck.Shrinker.atomic
end

let%test_unit "index equals the scans for every cutoff, key and left time" =
  let open Mmfabric.Pit in
  Base_quickcheck.Test.run_exn
    (module Adversarial)
    ~config:{ Base_quickcheck.Test.default_config with test_count = 300 }
    ~f:(fun (rows, view) ->
      let absent =
        { entity = "c"; source = "s"; metric = "m"; event_time = 0; polarity = Obs }
      in
      let keys = absent :: List.map rows ~f:(fun r -> r.key) in
      (* Future copies of every row, interleaved, must not change any answer. *)
      let with_future =
        List.concat_map rows ~f:(fun r -> [ { r with known_at = r.known_at + 8 }; r ])
      in
      for as_of = -1 to 7 do
        let index = Index.build rows view ~as_of in
        let padded = Index.build with_future view ~as_of in
        List.iter keys ~f:(fun key ->
          let latest = latest_revision rows view ~as_of key in
          let pit = pit_latest rows view ~as_of key in
          assert_same "latest_revision" (Index.latest_revision index key) latest;
          assert_same "pit_latest" (Index.pit_latest index key) pit;
          assert_same "future pit_latest" (Index.pit_latest padded key) pit);
        for left_event_time = -1 to 6 do
          let got = Index.asof_match index ~left_event_time in
          assert_same "asof_match" got (asof_match rows view ~as_of ~left_event_time);
          assert_same "future asof_match" (Index.asof_match padded ~left_event_time) got;
          Option.iter got ~f:(fun r ->
            assert (
              admits view r
              && r.known_at <= as_of
              && r.key.event_time <= left_event_time
              && not (equal_revision_state r.state Retracted)))
        done
      done)
;;

let%test_unit "pit_latest future non-interference (quickcheck)" =
  Base_quickcheck.Test.run_exn
    ~config:{ Base_quickcheck.Test.default_config with test_count = 200 }
    (module struct
      type t =
        Mmfabric.Pit.obs list
        * Mmfabric.Pit.obs
        * Mmfabric.Pit.pod_view
        * int
        * Mmfabric.Pit.obs_key
      [@@deriving sexp_of, quickcheck]
    end)
    ~f:(fun (rows, future, view, as_of, key) ->
      if (future : Mmfabric.Pit.obs).known_at > as_of
      then
        assert (
          Option.equal
            Mmfabric.Pit.equal_obs
            (Mmfabric.Pit.pit_latest (future :: rows) view ~as_of key)
            (Mmfabric.Pit.pit_latest rows view ~as_of key)))
;;

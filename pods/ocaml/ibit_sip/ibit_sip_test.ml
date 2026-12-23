(* Synthetic checks for Ibit_sip: request bounds, the fetch state machine, strict pages,
   every hold, the registered label with and without documented supplements, provenance and
   the command line. Every endpoint, name, code, document and quote here is invented; no
   provider was contacted.

   [ibit_sip_test.exe bench K N] measures K synthetic sessions of N quotes. *)

module S = Ibit_sip
module F = Ibit_sip.Fetch
module Qt = Ibit_quotes
module H = Hl_flow_shock

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let get = function
  | Ok v -> v
  | Error e -> failwith e
;;

let ns s =
  match S.ns_of_rfc3339 s with
  | Some t -> t
  | None -> failwith ("time " ^ s)
;;

let contains s sub =
  let n = String.length sub in
  let rec go i = i + n <= String.length s && (String.sub s i n = sub || go (i + 1)) in
  go 0
;;

(* ---- Invented provider ---- *)

let hex c = String.make 64 c

let wire =
  { S.doc_sha256 = hex 'd'
  ; endpoint = "https://quotes.example.invalid/v0/IBIT/tape"
  ; symbol_param = None
  ; sort_param = "ordering"
  ; sort_ascending = "up"
  ; limit_param = "rows_max"
  ; page_limit = 1_000
  ; token_param = "resume"
  ; quotes_key = "rows"
  ; symbol_key = "sym"
  ; next_token_key = "more"
  }
;;

let policy = { S.calls_per_minute = 200; backoff_ms = [ 1_000; 4_000 ]; max_pages = 50 }
let config = { S.wire; policy }
let day y m d = H.days_of_civil y m d
let d1 = day 2026 6 1
let d2 = day 2026 6 2
let win = S.regular_session d1

let plan_of ?(config = config) ws =
  get (Result.map_error (String.concat ",") (S.plan config ws))
;;

let plan1 = plan_of [ win ]
let req1 = List.hd (S.requests plan1)

(* 10:00:00 ET on the synthetic day, in ns and ms. *)
let t0 = ns "2026-06-01T14:00:00Z"
let t0_ms = t0 / 1_000_000
let ms x = x * 1_000_000

let row_at
      ?(bp = "99.99")
      ?(ap = "100.01")
      ?(bs = "300")
      ?(as_ = "300")
      ?(c = {|["X"]|})
      ?(z = {|"C"|})
      ?(extra = "")
      t
  =
  Printf.sprintf
    {|{"t":%s,"ax":"V","ap":%s,"as":%s,"bx":"W","bp":%s,"bs":%s,"c":%s,"z":%s%s}|}
    t
    ap
    as_
    bp
    bs
    c
    z
    extra
;;

let stamp t = Printf.sprintf "%S" (S.rfc3339_of_ns t)
let row ?bp ?ap ?bs ?as_ ?c ?z ?extra t = row_at ?bp ?ap ?bs ?as_ ?c ?z ?extra (stamp t)

let page ?next rows =
  Printf.sprintf
    {|{"rows":[%s],"sym":"IBIT","more":%s}|}
    (String.concat "," rows)
    (Option.fold ~none:"null" ~some:(Printf.sprintf "%S") next)
;;

let ok200 body = F.Response { status = 200; body }

(* A fetcher that obeys the machine: each outcome takes 5 ms, waits are honoured. *)
let simulate ?(from = t0_ms + (30 * 86_400_000)) plan outcomes =
  let rec go t now outcomes acc =
    match F.next t ~now_ms:now, outcomes with
    | F.Wait_until u, _ -> go t u outcomes acc
    | (F.Finished | Stopped _), _ | Send _, [] -> t, List.rev acc
    | Send c, o :: tl ->
      let done_ms = now + 5 in
      (match F.record t c ~sent_ms:now ~done_ms o with
       | Error m -> failwith (F.misuse_name m)
       | Ok (t, _) ->
         let a =
           { S.request_id = c.request.id
           ; page = c.page
           ; attempt = c.attempt
           ; sent_ms = now
           ; done_ms
           ; outcome = (fun () -> o)
           }
         in
         go t done_ms tl (a :: acc))
  in
  go (F.start plan) from outcomes []
;;

let run_with ?(plan = plan1) sup outcomes =
  let _, attempts = simulate plan outcomes in
  let got = ref [] in
  let run =
    get (S.replay plan sup (List.to_seq attempts) ~on_session:(fun s -> got := s :: !got))
  in
  run, List.rev !got
;;

let session ?plan sup outcomes = List.hd (snd (run_with ?plan sup outcomes))

(* ---- Invented documents ---- *)

let ev = { S.doc = "synthetic document"; sha256 = hex 'e' }
let doc value = { S.evidence = ev; value }
let covering list = doc { S.from_ns = win.start_ns; to_ns = win.end_ns; list }

let documented =
  { S.nbbo = Some ev
  ; time_semantics = Some ev
  ; tie_order = None
  ; absent_side = None
  ; conditions =
      Some
        (doc
           [ ("C", "X"), S.Firm
           ; ("C", "I"), Non_firm
           ; ("C", "W"), Withdraws
           ; ("C", "H"), Halts
           ])
  ; availability = Some (doc (fun t -> Some (t + 1_000)))
  ; halts = Some (covering [])
  ; corrections = Some (covering [])
  }
;;

let kinds (s : S.session) = List.map (fun (h : S.hold) -> h.kind) s.holds
let holds_only s l = List.sort compare (kinds s) = List.sort compare l

(* ---- Time ---- *)

let test_time () =
  let t = ns "2026-06-01T14:00:00.123456789Z" in
  check
    "nanoseconds survive exactly"
    (t mod 1_000_000_000 = 123_456_789
     && S.rfc3339_of_ns t = "2026-06-01T14:00:00.123456789Z");
  check "short fractions scale" (ns "2026-06-01T14:00:00.5Z" = t0 + 500_000_000);
  check
    "offsets are applied"
    (ns "2026-06-01T10:00:00-04:00" = t0 && ns "2026-06-01T19:30:00+05:30" = t0);
  check
    "malformed times are refused"
    (List.for_all
       (fun s -> S.ns_of_rfc3339 s = None)
       [ "2026-06-01T14:00:00"
       ; "2026-06-01T14:00:00.Z"
       ; "2026-06-01T14:00:00.1234567891Z"
       ; "2026-06-31T14:00:00Z"
       ; "2026-06-01T24:00:00Z"
       ; "2026-06-01T14:00:60Z"
       ; "2026-06-01 14:00:00Z"
       ; "2026-06-01T14:00:00z"
       ; "2026-06-01T14:00:00ZZ"
       ; "2026-06-01T14:00:00+0400"
       ; "2263-01-01T00:00:00Z"
       ; "1969-12-31T23:59:59Z"
       ; ""
       ]);
  check
    "rounding is up, and exact ms are kept"
    (S.ceil_ms t0 = t0_ms && S.ceil_ms (t0 + 1) = t0_ms + 1);
  check
    "rounding never changes which side of a whole-ms mark a quote is on"
    (List.for_all
       (fun d -> S.ceil_ms (t0 + d) <= t0_ms = (t0 + d <= t0))
       [ -1_000_001; -1_000_000; -999_999; -1; 0; 1; 999_999; 1_000_000 ])
;;

(* ---- Windows, configuration, requests ---- *)

let test_windows () =
  check
    "regular session is 09:30 ET to one ns before 16:00 ET, inclusive"
    (S.rfc3339_of_ns win.start_ns = "2026-06-01T13:30:00.000000000Z"
     && S.rfc3339_of_ns win.end_ns = "2026-06-01T19:59:59.999999999Z");
  check "a full session has no fault" (S.window_faults win = []);
  let has w f = List.mem f (S.window_faults w) in
  let ends e = { win with end_ns = e } in
  check
    "the cutoff itself is never an inclusive end"
    (S.rfc3339_of_ns S.cutoff_ns = "2026-11-01T00:00:00.000000000Z"
     && has (ends S.cutoff_ns) Reaches_cutoff
     && has (ends (S.cutoff_ns + 1)) Reaches_cutoff);
  check
    "one ns before the cutoff does not reach it"
    (not (has (ends (S.cutoff_ns - 1)) Reaches_cutoff));
  let starts s = { win with start_ns = s } in
  check
    "the archive start is inclusive"
    (has (starts (S.archive_start_ns - 1)) Before_archive
     && not (has (starts S.archive_start_ns) Before_archive));
  check
    "a window before 2025-11-03 would give round lots"
    (has (starts (S.shares_since_ns - 1)) Round_lot_era
     && not (has (starts S.shares_since_ns) Round_lot_era));
  check
    "reversed, wrong-day, weekend and closed windows"
    (has (ends (win.start_ns - 1)) Reversed
     && has { win with date = d2 } Not_that_day
     && has (S.regular_session (day 2026 6 6)) Not_a_session
     && has (S.regular_session (day 2026 5 25)) Not_a_session);
  let refused ws =
    match S.plan config ws with
    | Error _ -> true
    | Ok _ -> false
  in
  check
    "unsorted, repeated or empty session lists are refused"
    (refused [ S.regular_session d2; win ] && refused [ win; win ] && refused []);
  check
    "one bad window refuses the plan and is named"
    (S.plan config [ win; ends S.cutoff_ns ]
     = Error
         [ "window 2: reaches_cutoff"
         ; "window 2: not_that_day"
         ; "window 2: not_after_previous"
         ]);
  check
    "session files: plain dates and explicit bounds"
    (S.parse_sessions
       "# synthetic\n\
        2026-06-01\n\n\
        2026-06-02\t2026-06-02T14:00:00Z\t2026-06-02T15:00:00.000000001Z\n"
     = Ok
         [ win
         ; { date = d2
           ; start_ns = ns "2026-06-02T14:00:00Z"
           ; end_ns = ns "2026-06-02T15:00:00.000000001Z"
           }
         ]);
  check
    "malformed session lines are refused"
    (List.for_all
       (fun s -> Result.is_error (S.parse_sessions s))
       [ "20260601"; "2026-06-01\t2026-06-01T14:00:00Z"; "x"; "2026-02-30" ])
;;

let test_requests () =
  check
    "canonical query: explicit SIP, sorted, encoded, no adjustment"
    (req1.query
     = "https://quotes.example.invalid/v0/IBIT/tape?end=2026-06-01T19%3A59%3A59.999999999Z&feed=sip&ordering=up&rows_max=1000&start=2026-06-01T13%3A30%3A00.000000000Z"
    );
  check "the id is the query's SHA-256" (req1.id = S.sha256 req1.query);
  let by_param =
    plan_of
      ~config:
        { config with
          wire =
            { wire with
              endpoint = "https://quotes.example.invalid/v0/tape"
            ; symbol_param = Some "symbol"
            }
        }
      [ win ]
  in
  check
    "the symbol can be a parameter"
    (contains (List.hd (S.requests by_param)).query "&symbol=IBIT");
  let bad f = S.config_faults (f config) <> [] in
  let w f c = { c with S.wire = f c.S.wire } in
  let p f c = { c with S.policy = f c.S.policy } in
  check
    "unsafe or unstated configuration is refused"
    (List.for_all
       bad
       [ w (fun w -> { w with endpoint = "http://quotes.example.invalid/IBIT" })
       ; w (fun w -> { w with endpoint = "https://user@quotes.example.invalid/IBIT" })
       ; w (fun w -> { w with endpoint = wire.endpoint ^ "?feed=iex" })
       ; w (fun w -> { w with endpoint = "https://quotes.example.invalid/OTHER" })
       ; w (fun w -> { w with sort_param = "feed" })
       ; w (fun w -> { w with token_param = "a b" })
       ; w (fun w -> { w with page_limit = 0 })
       ; w (fun w -> { w with next_token_key = "rows" })
       ; w (fun w -> { w with doc_sha256 = "" })
       ; p (fun p -> { p with calls_per_minute = 0 })
       ; p (fun p -> { p with calls_per_minute = 201 })
       ; p (fun p -> { p with backoff_ms = [ -1 ] })
       ; p (fun p -> { p with max_pages = 0 })
       ])
;;

let config_text =
  Printf.sprintf
    {|{"doc_sha256":"%s","endpoint":"https://quotes.example.invalid/v0/IBIT/tape",
"symbol_param":null,"sort_param":"ordering","sort_ascending":"up","limit_param":"rows_max",
"page_limit":1000,"token_param":"resume","quotes_key":"rows","symbol_key":"sym",
"next_token_key":"more","calls_per_minute":200,"backoff_ms":[1000,4000],"max_pages":50}|}
    (hex 'd')
;;

let replace_first s a b =
  let n = String.length a in
  let rec go i =
    if i + n > String.length s
    then failwith ("no " ^ a)
    else if String.sub s i n = a
    then String.sub s 0 i ^ b ^ String.sub s (i + n) (String.length s - i - n)
    else go (i + 1)
  in
  go 0
;;

let test_config () =
  check "configuration file" (S.parse_config config_text = Ok config);
  check
    "no key has a default, none is ignored, none repeats"
    (List.for_all
       (fun (a, b) -> Result.is_error (S.parse_config (replace_first config_text a b)))
       [ {|"max_pages":50|}, {|"max_page":50|}
       ; {|,"max_pages":50|}, ""
       ; {|"max_pages":50|}, {|"max_pages":50,"api_key":"x"|}
       ; {|"max_pages":50|}, {|"max_pages":50,"max_pages":50|}
       ; {|"max_pages":50|}, {|"max_pages":50.0|}
       ; {|"backoff_ms":[1000,4000]|}, {|"backoff_ms":null|}
       ])
;;

(* ---- Fetch ---- *)

let send t now =
  match F.next t ~now_ms:now with
  | F.Send c -> c
  | _ -> failwith "expected Send"
;;

let step t now o =
  match F.record t (send t now) ~sent_ms:now ~done_ms:now o with
  | Ok (t, p) -> t, p
  | Error m -> failwith (F.misuse_name m)
;;

let outcome_of ?(plan = plan1) outcomes =
  let t, _ = simulate plan outcomes in
  F.status t (List.hd (S.requests plan)), t
;;

let test_fetch () =
  let t = F.start plan1 in
  let old = S.ceil_ms win.end_ns + (15 * 60_000) in
  check
    "nothing is sent until the window's end is 15 minutes old"
    (F.next t ~now_ms:(old - 1) = Wait_until old
     && F.next t ~now_ms:old
        = Send { request = req1; page = 0; attempt = 1; token = None; query = req1.query }
    );
  let now = old in
  let t1, p = step t now (Response { status = 429; body = "slow down" }) in
  check
    "429 is retried after the declared wait"
    (p = Retry && F.next t1 ~now_ms:now = Wait_until (now + 1_000));
  check
    "an early retry is a contradiction, not a retry"
    (let c = send t1 (now + 1_000) in
     F.record t1 c ~sent_ms:(now + 999) ~done_ms:(now + 999) Timeout
     = Error (Sent_too_early (now + 1_000)));
  let t2, p = step t1 (now + 1_000) (Response { status = 503; body = "" }) in
  check
    "5xx waits the second backoff"
    (p = Retry && F.next t2 ~now_ms:(now + 1_000) = Wait_until (now + 5_000));
  let t3, p = step t2 (now + 5_000) Timeout in
  check
    "the last attempt's failure is final and is not an empty session"
    (p = Failed Retries_exhausted
     && F.status t3 req1 = Failed_request Retries_exhausted
     && F.next t3 ~now_ms:(now + 5_000) = Finished);
  check
    "every attempt is in the ledger with its body hash"
    (List.map
       (fun (e : F.entry) -> e.attempt, e.result, e.bytes, e.disposition)
       (F.ledger t3)
     = [ 1, "429", 9, "retry"
       ; 2, "503", 0, "retry"
       ; 3, "timeout", 0, "failed retries_exhausted"
       ]
     && (List.hd (F.ledger t3)).body_sha256 = Some (S.sha256 "slow down")
     && (List.nth (F.ledger t3) 2).body_sha256 = None);
  let t4, _ = step t2 (now + 5_000) (ok200 (page [ row t0 ])) in
  check "a retry can succeed" (F.status t4 req1 = Complete 1);
  check
    "misuse: wrong call, clock running back, nothing due"
    (let c = send t now in
     F.record t { c with page = 1 } ~sent_ms:now ~done_ms:now Timeout
     = Error Not_the_due_call
     && F.record t c ~sent_ms:now ~done_ms:(now - 1) Timeout = Error Clock_regression
     && (let t, _ = step t now (ok200 (page ~next:"a" [ row t0 ])) in
         F.record t (send t now) ~sent_ms:(now - 1) ~done_ms:now Timeout
         = Error Clock_regression)
     && F.record t4 c ~sent_ms:(now + 9_000) ~done_ms:(now + 9_000) Timeout
        = Error Nothing_due);
  check
    "a cut transfer (200, not JSON) is retried"
    (fst (outcome_of [ ok200 {|{"rows":[|}; ok200 (page [ row t0 ]) ]) = Complete 1);
  let plan2 = plan_of [ win; S.regular_session d2 ] in
  let r2 = List.nth (S.requests plan2) 1 in
  let s, t = outcome_of ~plan:plan2 [ Response { status = 403; body = "{}" }; Timeout ] in
  check
    "a 4xx stops the plan; the next session is not attempted, not empty"
    (s = Failed_request (Client_error 403)
     && F.status t r2 = Not_attempted
     && F.next t ~now_ms:max_int = Stopped (Client_error 403)
     && List.length (F.ledger t) = 1);
  check
    "other statuses fail the request only"
    (let s, t = outcome_of ~plan:plan2 [ Response { status = 302; body = "" } ] in
     s = Failed_request (Unexpected_status 302)
     &&
     match F.next t ~now_ms:max_int with
     | Send c -> c.request = r2
     | _ -> false)
;;

let test_rate_limit () =
  let config = { config with policy = { policy with calls_per_minute = 2 } } in
  let plan = plan_of ~config [ win ] in
  let now = S.ceil_ms win.end_ns + (15 * 60_000) in
  let t, _ = step (F.start plan) now (ok200 (page ~next:"a" [ row t0 ])) in
  let t, _ = step t (now + 10) (ok200 (page ~next:"b" [ row (t0 + 1) ])) in
  check
    "the third call waits until the first is more than 60 s old"
    (F.next t ~now_ms:(now + 11) = Wait_until (now + 60_001));
  let t, _ = step t (now + 60_001) Timeout in
  check
    "refused and timed-out attempts count; the later of limit and backoff binds"
    (F.next t ~now_ms:(now + 60_001) = Wait_until (now + 61_001));
  check
    "an attempt inside the limit is a contradiction"
    (let c = send t (now + 61_001) in
     F.record t c ~sent_ms:(now + 60_012) ~done_ms:(now + 60_012) Timeout
     = Error (Sent_too_early (now + 61_001)))
;;

let test_pagination () =
  let a = row t0
  and b = row (t0 + 10)
  and c = row (t0 + 20) in
  let st l = fst (outcome_of (List.map ok200 l)) in
  let s, t = outcome_of [ ok200 (page ~next:"k/1+" [ a ]); ok200 (page [ b; c ]) ] in
  check "a chain ends at the null token" (s = Complete 2);
  check
    "the ledger keeps the token's hash, never the token"
    ((List.nth (F.ledger t) 1).token_sha256 = Some (S.sha256 "k/1+"));
  let t1, _ = simulate plan1 [ ok200 (page ~next:"k/1+" [ a ]) ] in
  check
    "tokens are percent-encoded after the canonical query"
    (match F.next t1 ~now_ms:max_int with
     | Send c -> c.query = req1.query ^ "&resume=k%2F1%2B" && c.token = Some "k/1+"
     | _ -> false);
  check "a chain that stops early is truncated" (F.status t1 req1 = Truncated 1);
  let failed f l = st l = Failed_request f in
  check
    "token loops"
    (failed Token_loop [ page ~next:"a" [ a ]; page ~next:"a" [ b ] ]
     && failed
          Token_loop
          [ page ~next:"a" [ a ]; page ~next:"b" [ b ]; page ~next:"a" [ c ] ]);
  check
    "an empty page that names a further page"
    (failed Empty_page_with_token [ page ~next:"a" [] ]);
  check
    "an empty last page is a normal end"
    (st [ page ~next:"a" [ a ]; page [] ] = Complete 2);
  check
    "a repeated body"
    (failed Duplicate_page [ page ~next:"a" [ a ]; page ~next:"a" [ a ] ]);
  check "pages out of order" (failed Page_regression [ page ~next:"a" [ b ]; page [ a ] ]);
  check
    "overlapping pages"
    (failed Page_overlap [ page ~next:"a" [ a; b ]; page [ b; c ] ]
     && failed
          Page_overlap
          [ page ~next:"a" [ b ]
          ; page ~next:"b" [ row ~bp:"99.98" (t0 + 10) ]
          ; page [ b ]
          ]);
  check
    "a different quote at the previous page's last instant is not an overlap"
    (st [ page ~next:"a" [ a; b ]; page [ row ~bp:"99.98" (t0 + 10) ] ] = Complete 2);
  check
    "more rows than were asked for"
    (let config = { config with wire = { wire with page_limit = 1 } } in
     fst (outcome_of ~plan:(plan_of ~config [ win ]) [ ok200 (page [ a; b ]) ])
     = Failed_request Over_page_limit);
  check
    "a chain past the declared page bound"
    (let config = { config with policy = { policy with max_pages = 1 } } in
     fst (outcome_of ~plan:(plan_of ~config [ win ]) [ ok200 (page ~next:"a" [ a ]) ])
     = Failed_request Too_many_pages);
  check
    "quotes outside the window, both inclusive ends allowed"
    (failed Outside_window [ page [ row (win.start_ns - 1) ] ]
     && failed Outside_window [ page [ row (win.end_ns + 1) ] ]
     && st [ page [ row win.start_ns; row win.end_ns ] ] = Complete 1);
  let plan2 = plan_of [ win; S.regular_session d2 ] in
  check
    "a quote at the cutoff stops the whole plan, even in a row broken otherwise"
    (List.for_all
       (fun r ->
          let _, t = outcome_of ~plan:plan2 [ ok200 (page [ a; r ]); Timeout ] in
          F.next t ~now_ms:max_int = Stopped Protected_quote)
       [ row S.cutoff_ns; row ~bp:"null" ~extra:{|,"q":1|} S.cutoff_ns ])
;;

let test_envelope () =
  let bad body f =
    fst (outcome_of [ ok200 body ]) = Failed_request (Invalid_page (Envelope f))
  in
  check
    "envelope faults"
    (bad "[]" Not_an_object
     && bad {|{"rows":[],"sym":"IBIT"}|} (Missing_field "more")
     && bad {|{"rows":[],"more":null}|} (Missing_field "sym")
     && bad {|{"rows":[],"sym":"IBTI","more":null}|} Wrong_symbol
     && bad {|{"rows":null,"sym":"IBIT","more":null}|} (Bad_field "rows")
     && bad {|{"rows":[],"sym":"IBIT","more":""}|} (Bad_field "more")
     && bad {|{"rows":[],"sym":"IBIT","more":7}|} (Bad_field "more")
     && bad {|{"rows":[],"sym":"IBIT","more":null,"note":1}|} (Unknown_field "note")
     && bad {|{"rows":[],"rows":[],"sym":"IBIT","more":null}|} (Duplicate_key "rows"))
;;

(* ---- Rows ---- *)

let parse1 r =
  match S.parse_page wire (page [ r ]) with
  | Ok { rows = [| r |]; _ } -> r
  | _ -> failwith "page"
;;

let test_rows () =
  (match parse1 (row ~bp:"99.990000" ~ap:"100.010001" (t0 + 1)) with
   | Ok r ->
     check
       "prices are exact decimals and the time text is kept"
       ((match r.bid, r.ask with
         | Price b, Price a ->
           Ibit_cost.micros b = 99_990_000 && Ibit_cost.micros a = 100_010_001
         | _ -> false)
        && r.raw_time = "2026-06-01T14:00:00.000000001Z"
        && r.time_ns = t0 + 1)
   | Error _ -> check "a good row" false);
  let bad r f = parse1 r = Error f in
  let without k =
    (* Renames a key: the old one goes missing, so the new one is unknown first. *)
    replace_first (row t0) (Printf.sprintf "%S:" k) "\"zz\":"
  in
  check
    "every field is required, and an unlisted one is never skipped"
    (List.for_all
       (fun k -> bad (without k) (Unknown_field "zz"))
       [ "t"; "ax"; "ap"; "as"; "bx"; "bp"; "bs"; "c"; "z" ]
     && bad (replace_first (row t0) {|"bs":300,|} "") (Missing_field "bs")
     && bad (replace_first (row t0) {|"as":300,|} "") (Missing_field "as")
     && bad (replace_first (row t0) {|"bp":99.99,|} "") (Missing_field "bp")
     && bad (replace_first (row t0) {|"c":["X"],|} "") (Missing_field "c")
     && bad (row ~extra:{|,"seq":7|} t0) (Unknown_field "seq"));
  check
    "prices: null, text, negative, exponent, seven decimals, NaN"
    (List.for_all
       (fun bp -> bad (row ~bp t0) (Bad_field "bp"))
       [ "null"; {|"99.99"|}; "-99.99"; "9.999e1"; "99.9900001"; "NaN" ]);
  check
    "sizes: null, negative, fractional, text"
    (List.for_all
       (fun bs -> bad (row ~bs t0) (Bad_field "bs"))
       [ "null"; "-1"; "100.0"; {|"100"|} ]);
  check
    "zero price and zero size are kept as such, not as faults"
    (match parse1 (row ~bp:"0.00" ~bs:"0" t0) with
     | Ok { bid = Zero; bid_size = 0; _ } -> true
     | _ -> false);
  check
    "times, conditions and tape"
    (bad (row_at {|"2026-06-01T14:00:00"|}) (Bad_field "t")
     && bad (row_at "1780322400000") (Bad_field "t")
     && bad (row ~c:"null" t0) (Bad_field "c")
     && bad (row ~c:{|"X"|} t0) (Bad_field "c")
     && bad (row ~c:"[1]" t0) (Bad_field "c")
     && bad (row ~c:{|[""]|} t0) (Bad_field "c")
     && bad (row ~z:{|"D"|} t0) Unknown_tape);
  check
    "duplicate keys, wrong symbol and wrong message type"
    (bad (row ~extra:{|,"bp":99.99|} t0) (Duplicate_key "bp")
     && bad (row ~extra:{|,"S":"IBTI"|} t0) Wrong_symbol
     && bad (row ~extra:{|,"T":"t"|} t0) (Bad_field "T")
     && Result.is_ok (parse1 (row ~extra:{|,"S":"IBIT","T":"q"|} t0))
     && bad "7" Not_an_object);
  let s = session documented [ ok200 (page [ row t0; row ~bp:"null" (t0 + 1) ]) ] in
  check
    "one bad row holds the session, placed by page and row, with no price in it"
    (s.holds = [ { kind = Row (Bad_field "bp"); count = 1; first = "page 0 row 1" } ]
     && s.events = [])
;;

(* ---- Sessions ---- *)

let schedule = { Qt.decision_ms = t0_ms; latency_ms = 2_000; horizon_ms = 720_000 }
let entry_row = row ~bp:"99.99" ~ap:"100.01" (t0 + ms 1_500)
let exit_row = row ~bp:"100.11" ~ap:"100.13" (t0 + ms 721_500)
let example = [ ok200 (page ~next:"n" [ entry_row ]); ok200 (page [ exit_row ]) ]

let label_of ?(schedule = schedule) sup outcomes =
  match S.join (session sup outcomes) with
  | Error _ -> None
  | Ok j -> Result.to_option (S.label j ~additions:[] schedule)
;;

let net = function
  | Some (Qt.Complete { primary; _ }) -> Some primary.net
  | _ -> None
;;

let test_registered_label () =
  let run, sessions = run_with documented example in
  let s = List.hd sessions in
  check "documented synthetic response is ready" (S.ready run && s.holds = []);
  match S.join s with
  | Error _ -> check "joins" false
  | Ok j ->
    (match S.label j ~additions:[] schedule with
     | Ok (Qt.Complete { primary; entry; exit; _ }) ->
       check
         "entry 99.99/100.01, exit 100.11/100.13: 10 bp touch, 5.76 bp net"
         (Q.equal primary.touch (Q.of_int 10) && Q.equal primary.net (Q.of_ints 576 100));
       check
         "both marks are on the receipt-causal clock"
         (entry.clock = Qt.Receipt_causal
          && exit.clock = Qt.Receipt_causal
          && entry.at_ms = t0_ms + 2_000
          && exit.at_ms = t0_ms + 722_000)
     | _ -> check "labels" false);
    check
      "a mark after the requested window is an error, not a stale quote"
      (S.label
         j
         ~additions:[]
         { schedule with decision_ms = S.ceil_ms win.end_ns - 722_000 }
       = Error (S.Mark_outside_window (S.ceil_ms win.end_ns)))
;;

(* The registered coverage gate over one opportunity, every key alike. *)
let coverage_status label =
  let complete = if net label <> None then 1 else 0 in
  Ibit_infer.coverage_gate
    [ { arm = "S"
      ; comparison = "B0"
      ; latency_ms = 2_000
      ; cell_era = Fast
      ; eligible = 1
      ; complete
      }
    ]
;;

let test_undocumented () =
  let run, sessions = run_with S.nothing_documented example in
  let s = List.hd sessions in
  check
    "with nothing documented the same response is a HOLD naming each gap"
    ((not (S.ready run))
     && holds_only
          s
          [ Undocumented Nbbo
          ; Undocumented Time_semantics
          ; Undocumented Halt_status
          ; Undocumented Corrections
          ; Undocumented Availability
          ; Condition { tape = "C"; code = "X" }
          ]
     && s.events = []
     && Result.is_error (S.join s));
  List.iter
    (fun (name, sup, kind) ->
       let s = session sup example in
       check
         (name ^ " alone undocumented holds")
         (holds_only s [ kind ] && Result.is_error (S.join s)))
    [ "nbbo", { documented with nbbo = None }, S.Undocumented Nbbo
    ; ( "time semantics"
      , { documented with time_semantics = None }
      , Undocumented Time_semantics )
    ; "halts", { documented with halts = None }, Undocumented Halt_status
    ; "corrections", { documented with corrections = None }, Undocumented Corrections
    ; ( "condition codes"
      , { documented with conditions = None }
      , Condition { tape = "C"; code = "X" } )
    ; "availability", { documented with availability = None }, Undocumented Availability
    ];
  (* The label-clock question: everything but availability is documented. *)
  let s = session { documented with availability = None } example in
  let feed =
    match Qt.feed s.events with
    | Ok f -> f
    | Error _ -> failwith "feed"
  in
  check
    "missing availability is None on every event, never the event or retrieval time"
    (List.length s.events = 2
     && List.for_all (fun (e : Qt.event) -> e.avail_ms = None) s.events
     && s.coverage.undated = 2);
  let causal = Qt.label Qt.Receipt_causal feed ~additions:[] schedule in
  check
    "the registered clock then refuses the entry"
    (causal = Ok (Qt.No_fill (Availability_unknown 1)));
  check
    "and the registered 95% coverage gate is not met: HOLD"
    (match coverage_status (Result.to_option causal) with
     | Ibit_infer.Not_met _ -> true
     | _ -> false);
  check
    "the same gate is met on the documented fixture"
    (match coverage_status (label_of documented example) with
     | Ibit_infer.Met -> true
     | _ -> false);
  check
    "event time alone would label it, but only as the exploratory proxy"
    (match Qt.label Qt.Exchange_time_proxy feed ~additions:[] schedule with
     | Ok (Qt.Complete { primary; entry; _ }) ->
       Q.equal primary.net (Q.of_ints 576 100) && entry.clock = Exchange_time_proxy
     | _ -> false);
  let partial =
    { documented with
      availability = Some (doc (fun t -> if t = t0 + ms 1_500 then Some t else None))
    }
  in
  let s = session partial example in
  check
    "one quote without documented availability holds the session"
    (s.holds = [ { kind = Undocumented Availability; count = 1; first = "page 1 row 0" } ]);
  let late d = { documented with availability = Some (doc (fun t -> Some (t + ms d))) } in
  check
    "documented availability moves the label clock, to the ms"
    (net (label_of (late 500) example) = Some (Q.of_ints 576 100)
     && label_of (late 501) example = Some (Qt.No_fill No_quote_known));
  check
    "availability before the event contradicts itself"
    (holds_only
       (session (late (-1)) example)
       [ Supplement "a quote available before it happened" ])
;;

let test_exact_age () =
  let at d = [ ok200 (page [ row (t0 + d); exit_row ]) ] in
  check
    "a quote exactly 2 s old is used"
    (net (label_of documented (at 0)) = Some (Q.of_ints 576 100));
  let s = session documented (at (-1)) in
  check
    "rounding makes a quote 2 s + 1 ns old look 2,000 ms old"
    (match
       Result.map
         (fun f -> Qt.label Qt.Receipt_causal f ~additions:[] schedule)
         (Qt.feed s.events)
     with
     | Ok (Ok (Qt.Complete { entry; _ })) -> entry.age_ms = 2_000
     | _ -> false);
  check
    "the exact age refuses it"
    (label_of documented (at (-1)) = Some (Qt.No_fill (Stale 2_001)));
  let exit_at d = [ ok200 (page [ entry_row; row (t0 + ms 720_000 + d) ]) ] in
  check
    "an exit too old by 1 ns is an open position, never filled"
    (net (label_of documented (exit_at 0)) <> None
     &&
     match label_of documented (exit_at (-1)) with
     | Some (Qt.Unresolved_exit { refusal = Stale 2_001; _ }) -> true
     | _ -> false);
  (* 1 ns after the mark rounds to 1 ms after it: the earlier quote still answers. *)
  let two =
    [ ok200
        (page [ entry_row; row ~bp:"100.00" ~ap:"100.02" (t0 + ms 2_000 + 1); exit_row ])
    ]
  in
  check
    "a quote 1 ns after the mark is not used"
    (net (label_of documented two) = Some (Q.of_ints 576 100));
  let same_ms =
    [ ok200
        (page
           [ row ~bp:"99.90" ~ap:"99.92" (t0 + ms 1_500 - 2)
           ; row (t0 + ms 1_500 - 1)
           ; exit_row
           ])
    ]
  in
  let s = session documented same_ms in
  check
    "two quotes in one rounded millisecond keep nanosecond order"
    (List.map (fun (e : Qt.event) -> e.seq, e.event_ms) s.events
     = [ 1, t0_ms + 1_500; 2, t0_ms + 1_500; 3, t0_ms + 721_500 ]
     && s.origins.(0).time_ns = t0 + ms 1_500 - 2
     && net (label_of documented same_ms) = Some (Q.of_ints 576 100))
;;

let test_sequence () =
  let t = t0 + ms 1_000 in
  let a = row t
  and b = row ~bp:"99.98" t
  and later = row (t + ms 3) in
  let s = session documented [ ok200 (page [ a; a; later ]) ] in
  check
    "identical quotes at one instant are the same state in either order"
    (s.holds = [] && s.coverage.identical_ties = 1 && List.length s.events = 3);
  let s = session documented [ ok200 (page [ a; b; a; later ]) ] in
  check
    "differing quotes at one instant have no order: the session is held"
    (holds_only s [ Undocumented Tie_order ] && s.events = []);
  check
    "both counts: the instant's quotes, and the whole-ms marks that would read it"
    (s.coverage.ambiguous_groups = 1
     && s.coverage.ambiguous_quotes = 3
     && s.coverage.ambiguous_ms = 3);
  let s = session documented [ ok200 (page [ a; b ]) ] in
  check
    "an instant is read for at most the 2 s age limit"
    (s.coverage.ambiguous_ms = 2_001);
  let s =
    session
      documented
      [ ok200 (page [ row (t + 1); row ~bp:"99.98" (t + 1); row (t + 2) ]) ]
  in
  check
    "an ambiguity replaced within its own millisecond touches no mark, and still holds"
    (s.coverage.ambiguous_ms = 0 && holds_only s [ Undocumented Tie_order ]);
  let split = [ ok200 (page ~next:"n" [ a ]); ok200 (page [ b; later ]) ] in
  check
    "a tie across a page break is still one tie"
    ((session documented split).coverage.ambiguous_quotes = 2);
  let s =
    session { documented with tie_order = Some ev } [ ok200 (page [ a; b; later ]) ]
  in
  check
    "a documented row order resolves it"
    (s.holds = [] && s.coverage.ambiguous_groups = 0 && List.length s.events = 3);
  let s = session documented [ ok200 (page [ later; a ]) ] in
  check "time running back within a page" (holds_only s [ Order_regression ])
;;

let test_states () =
  let states r sup = session sup [ ok200 (page [ r; exit_row ]) ] in
  let t = t0 + ms 1_500 in
  let first_kind (s : S.session) = (List.hd s.events).kind in
  List.iter
    (fun (name, r) ->
       check
         (name ^ ": meaning undocumented")
         (let s = states r documented in
          holds_only s [ Undocumented Absent_side ] && s.coverage.absent_sides = 1);
       check
         (name ^ ": documented as no quote, it withdraws and nothing older is used")
         (let sup = { documented with absent_side = Some ev } in
          first_kind (states r sup) = Withdrawal
          && label_of sup [ ok200 (page [ row (t - 5); r; exit_row ]) ]
             = Some (Qt.No_fill Withdrawn)))
    [ "zero bid", row ~bp:"0" ~bs:"0" t
    ; "zero ask", row ~ap:"0.0" t
    ; "zero size", row ~as_:"0" t
    ; "both sides zero", row ~bp:"0" ~ap:"0" ~bs:"0" ~as_:"0" t
    ];
  let refused r = label_of documented [ ok200 (page [ row (t - 5); r; exit_row ]) ] in
  check
    "locked and crossed quotes are refused by the engine and counted"
    (refused (row ~bp:"100.01" t) = Some (Qt.No_fill Not_two_sided)
     && refused (row ~bp:"100.02" t) = Some (Qt.No_fill Not_two_sided)
     && (states (row ~bp:"100.02" t) documented).coverage.locked_or_crossed = 1);
  check
    "99 shares are not 100"
    (refused (row ~as_:"99" t)
     = Some (Qt.No_fill (Insufficient_size { side = Ask; shown = 99 })));
  check
    "documented codes: non-firm, withdrawing, halting"
    (refused (row ~c:{|["I"]|} t) = Some (Qt.No_fill Not_executable)
     && refused (row ~c:{|["X","I"]|} t) = Some (Qt.No_fill Not_executable)
     && refused (row ~c:{|["W"]|} t) = Some (Qt.No_fill Withdrawn)
     && refused (row ~c:{|["H"]|} t) = Some (Qt.No_fill Halted));
  check
    "a halting code ends only with a documented resumption"
    (label_of documented [ ok200 (page [ row ~c:{|["H"]|} (t - 5); row t; exit_row ]) ]
     = Some (Qt.No_fill Halted));
  check
    "unknown codes hold, listed by tape and code"
    (holds_only
       (states (row ~c:{|["X","?"]|} t) documented)
       [ Condition { tape = "C"; code = "?" } ]
     && holds_only
          (states (row ~c:"[]" t) documented)
          [ Condition { tape = "C"; code = "" } ]);
  check
    "a code is read on its own tape, and a second tape holds"
    (holds_only
       (states (row ~z:{|"A"|} t) documented)
       [ Condition { tape = "A"; code = "X" }; Mixed_tape ])
;;

let test_supplements () =
  let t = t0 + ms 1_500 in
  let base = [ ok200 (page [ row (t - 5); entry_row; exit_row ]) ] in
  let status at_ns status = { S.at_ns; avail_ns = Some at_ns; status } in
  let halts l = { documented with halts = Some (covering l) } in
  let corr l = { documented with corrections = Some (covering l) } in
  check
    "a documented halt refuses the mark, and its end needs a new quote"
    (label_of (halts [ status (t + 1) Halted ]) base = Some (Qt.No_fill Halted)
     && label_of (halts [ status (t + 1) Halted; status (t + 2) Resumed ]) base
        = Some (Qt.No_fill Awaiting_quote)
     && net (label_of (halts [ status (t - 4) Halted; status (t - 3) Resumed ]) base)
        = Some (Q.of_ints 576 100));
  let before l =
    { documented with
      halts =
        Some (doc { S.from_ns = win.start_ns - ms 60_000; to_ns = win.end_ns; list = l })
    }
  in
  let early = win.start_ns - ms 30_000 in
  check
    "a halt in force at the open is carried in, an ended one is not"
    (label_of (before [ status early Halted ]) base = Some (Qt.No_fill Halted)
     && net (label_of (before [ status early Halted; status (early + 1) Resumed ]) base)
        = Some (Q.of_ints 576 100));
  let quote bid ask =
    let p s = Result.get_ok (Ibit_cost.price_of_string s) in
    { Qt.bid = p bid
    ; ask = p ask
    ; bid_size = Some 300
    ; ask_size = Some 300
    ; executable = true
    }
  in
  let fix ?(avail = 1) replacement =
    { S.target_ns = t; at_ns = t + 1; avail_ns = Some (t + avail); replacement }
  in
  check
    "a known cancellation invalidates the quote with no fallback"
    (label_of (corr [ fix None ]) base = Some (Qt.No_fill (Invalidated 3)));
  check
    "a known correction replaces the quote"
    (match label_of (corr [ fix (Some (quote "100.00" "100.02")) ]) base with
     | Some (Qt.Complete { entry; _ }) ->
       entry.corrected_by = Some 3 && Ibit_cost.micros entry.quote.ask = 100_020_000
     | _ -> false);
  check
    "a correction available after the mark is not backdated"
    (net (label_of (corr [ fix ~avail:(ms 501) None ]) base) = Some (Q.of_ints 576 100));
  check
    "a correction with no availability holds the session"
    (holds_only
       (session (corr [ { (fix None) with avail_ns = None } ]) base)
       [ Undocumented Availability ]);
  let held sup kind = List.mem kind (kinds (session sup base)) in
  check
    "contradictory supplements hold"
    (held
       (halts [ status t Halted ])
       (Supplement "a status shares an instant with a quote")
     && held
          (halts [ status (t + 2) Halted; status (t + 1) Resumed ])
          (Supplement "halts not strictly ascending")
     && held
          (corr [ { (fix None) with target_ns = t - 1 } ])
          (Supplement "a correction names no single quote")
     && held
          (corr [ { (fix None) with at_ns = t - 1 } ])
          (Supplement "a correction before its quote")
     && held
          (corr [ fix None; fix (Some (quote "100.00" "100.02")) ])
          (Supplement "two corrections of one quote at one instant")
     && held
          { documented with nbbo = Some { ev with sha256 = "x" } }
          (Supplement "nbbo evidence"));
  let short f =
    Some (doc { S.from_ns = win.start_ns; to_ns = win.end_ns - 1; list = f })
  in
  check
    "a halt or correction list must cover the session: silence is not evidence"
    (held
       { documented with halts = short [] }
       (Supplement "halts do not cover the session")
     && held
          { documented with
            halts =
              Some (doc { S.from_ns = win.start_ns + 1; to_ns = win.end_ns; list = [] })
          }
          (Supplement "halts do not cover the session")
     && held
          { documented with corrections = short [] }
          (Supplement "corrections do not cover the session"))
;;

let test_missingness () =
  let last = S.regular_session (d2 + 1) in
  let plan = plan_of [ win; S.regular_session d2; last ] in
  let through (w : S.window) list =
    Some (doc { S.from_ns = win.start_ns; to_ns = w.end_ns; list })
  in
  let run, l =
    run_with
      ~plan
      { documented with halts = through last []; corrections = through last [] }
      [ ok200 (page []); ok200 (page ~next:"n" [ row (t0 + ms 86_400_000) ]) ]
  in
  check
    "empty, truncated and never attempted are three different holds"
    (List.map kinds l
     = [ [ Empty_session ]; [ Fetch (Truncated 1) ]; [ Fetch Not_attempted ] ]);
  check
    "every request is reported, in plan order"
    (List.map (fun (s : S.summary) -> s.request.index) run.sessions = [ 0; 1; 2 ]
     && not (S.ready run));
  let s = session documented [ Response { status = 404; body = "" } ] in
  check
    "a failed request is its own hold"
    (kinds s = [ Fetch (Failed_request (Client_error 404)) ]);
  let w = { S.date = d1; start_ns = t0; end_ns = t0 + ms 10_000 } in
  let sup =
    { documented with
      halts = Some (doc { S.from_ns = t0; to_ns = w.end_ns; list = [] })
    ; corrections = Some (doc { S.from_ns = t0; to_ns = w.end_ns; list = [] })
    }
  in
  let s =
    session
      ~plan:(plan_of [ w ])
      sup
      [ ok200 (page [ row (t0 + ms 1_000); row (t0 + ms 3_000); row (t0 + ms 6_500) ]) ]
  in
  let c = s.coverage in
  check
    "gaps are measured, not filled, and do not hold a session"
    (s.holds = []
     && c.gaps = 1
     && c.longest_gap_ns = ms 3_500
     && c.uncovered_ns = ms (1_000 + 1_500 + 1_500)
     && c.first_ns = Some (t0 + ms 1_000)
     && c.last_ns = Some (t0 + ms 6_500)
     && List.length s.events = 3);
  check
    "an empty session is uncovered throughout"
    ((List.hd l).coverage.uncovered_ns = win.end_ns - win.start_ns + 1)
;;

(* ---- Replay and provenance ---- *)

let prov =
  { S.code =
      { Ibit_manifest.rev = String.make 40 'a'; target = ".#mmpods"; dirty = false }
  ; license = "synthetic"
  ; source_manifest = hex 'b'
  ; supplement_sha256 = None
  }
;;

let test_provenance () =
  let render outcomes =
    let run, _ = run_with documented outcomes in
    get
      (Result.map_error
         (String.concat ",")
         (S.render_provenance prov plan1 documented run))
  in
  let text = render example in
  check "provenance is deterministic" (text = render example);
  let has = contains text in
  check
    "it names the version, source manifest, license, request, page hash and documents"
    (String.starts_with ~prefix:(S.normalizer_version ^ "\n") text
     && has ("source_manifest\t" ^ hex 'b')
     && has "license\tsynthetic"
     && has req1.id
     && has (S.sha256 (page [ exit_row ]))
     && has ("nbbo\tsynthetic document\t" ^ hex 'e'));
  check "it holds no price" (not (has "100.1" || has "99.99" || has "100110000"));
  let moved =
    [ ok200 (page ~next:"n" [ entry_row ])
    ; ok200 (page [ row ~bp:"100.11" ~ap:"100.14" (t0 + ms 721_500) ])
    ]
  in
  check "one changed price changes it" (text <> render moved);
  let respelled =
    [ ok200 (page ~next:"n" [ entry_row ])
    ; ok200 (page [ row ~bp:"100.110" ~ap:"100.13" (t0 + ms 721_500) ])
    ]
  in
  let digest o = (session documented o).events_sha256 in
  check
    "respelling a price changes the raw hash but not the event digest"
    (text <> render respelled
     && digest example = digest respelled
     && digest example <> digest moved
     && digest example <> None);
  let run, _ = run_with documented example in
  let refused p = Result.is_error (S.render_provenance p plan1 documented run) in
  check
    "provenance needs clean code, a license and the frozen source manifest"
    (refused { prov with license = " " }
     && refused { prov with source_manifest = "" }
     && refused { prov with code = { prov.code with dirty = true } }
     && refused { prov with code = { prov.code with rev = "main" } }
     && refused { prov with supplement_sha256 = Some "x" });
  let _, attempts = simulate plan1 example in
  let bad f =
    Result.is_error
      (S.replay plan1 documented (List.to_seq (f attempts)) ~on_session:ignore)
  in
  check
    "a fetch record that contradicts the state machine is refused"
    (bad List.rev
     && bad (List.map (fun (a : S.attempt) -> { a with request_id = hex '0' }))
     && bad (List.map (fun (a : S.attempt) -> { a with attempt = 2 }))
     && bad (List.map (fun (a : S.attempt) -> { a with sent_ms = 0 }))
     && bad (fun l -> l @ [ List.nth l 1 ]))
;;

let test_questions () =
  let names = List.map (fun (i : S.item) -> i.name) S.unresolved in
  check
    "open questions are listed once each, the label clock first"
    (List.hd names = "label_clock"
     && List.length (List.sort_uniq compare names) = List.length names
     && List.for_all
          (fun (i : S.item) ->
             i.name = S.capability_name i.capability
             && i.evidence <> ""
             && i.resolution <> "")
          S.unresolved)
;;

(* ---- Supplement file and command line ---- *)

let supplement_text =
  let e = Printf.sprintf {|"doc":"synthetic document","sha256":"%s"|} (hex 'e') in
  let span = {|"from":"2026-06-01T13:30:00Z","to":"2026-06-01T19:59:59.999999999Z"|} in
  Printf.sprintf
    {|{"nbbo":{%s},"time_semantics":{%s},"tie_order":null,"absent_side":null,
"conditions":{%s,"rows":[{"tape":"C","code":"X","meaning":"firm"}]},
"availability":{%s,"rows":[["2026-06-01T14:00:01.5Z","2026-06-01T14:00:01.6Z"],
["2026-06-01T14:12:01.5Z","2026-06-01T14:12:01.6Z"]]},
"halts":{%s,%s,"rows":[{"at":"2026-06-01T18:00:00Z","avail":null,"status":"halted"}]},
"corrections":{%s,%s,"rows":[{"target":"2026-06-01T14:00:01.5Z","at":"2026-06-01T14:00:03Z",
"avail":"2026-06-01T14:00:03Z","replacement":{"bp":99.98,"bs":100,"ap":100.01,"as":100,"firm":true}}]}}|}
    e
    e
    e
    e
    e
    span
    e
    span
;;

let clean_supplement_text =
  replace_first
    (replace_first
       supplement_text
       {|{"at":"2026-06-01T18:00:00Z","avail":null,"status":"halted"}|}
       "")
    {|{"target":"2026-06-01T14:00:01.5Z","at":"2026-06-01T14:00:03Z",
"avail":"2026-06-01T14:00:03Z","replacement":{"bp":99.98,"bs":100,"ap":100.01,"as":100,"firm":true}}|}
    ""
;;

let test_supplement_file () =
  let s = get (S.parse_supplement supplement_text) in
  check
    "supplement file"
    ((match s.halts with
      | Some { value = { list = [ h ]; _ }; _ } -> h.status = Halted && h.avail_ns = None
      | _ -> false)
     && (match s.corrections with
         | Some { value = { list = [ { replacement = Some q; _ } ]; _ }; _ } ->
           Ibit_cost.micros q.bid = 99_980_000
         | _ -> false)
     &&
     match s.availability with
     | Some a -> a.value (t0 + ms 1_500) = Some (t0 + ms 1_600) && a.value t0 = None
     | None -> false);
  check
    "every key must be stated, null included"
    (List.for_all
       (fun (a, b) ->
          Result.is_error (S.parse_supplement (replace_first supplement_text a b)))
       [ {|"tie_order":null,|}, ""
       ; {|"meaning":"firm"|}, {|"meaning":"probably"|}
       ; {|"status":"halted"|}, {|"status":"paused"|}
       ; {|"doc":"synthetic document",|}, ""
       ; {|"2026-06-01T14:12:01.5Z","2026|}, {|"2026-06-01T14:00:01.5Z","2026|}
       ])
;;

let write path s = Out_channel.with_open_bin path (fun o -> output_string o s)
let read path = In_channel.with_open_bin path In_channel.input_all

let test_cli () =
  let dir = Filename.temp_dir "ibit_sip" "" in
  let ( / ) = Filename.concat in
  let sh args =
    Sys.command
      (Filename.quote_command
         "./ibit_sip_main.exe"
         ~stdout:(dir / "stdout")
         ~stderr:(dir / "stderr")
         args)
  in
  write (dir / "config.json") config_text;
  write (dir / "sessions.txt") "2026-06-01\n";
  write (dir / "supplement.json") clean_supplement_text;
  Sys.mkdir (dir / "pages") 0o700;
  Sys.mkdir (dir / "out") 0o700;
  let _, attempts = simulate plan1 (F.Timeout :: example) in
  let lines =
    List.mapi
      (fun i (a : S.attempt) ->
         let tail =
           match a.outcome () with
           | F.Timeout -> {|"timeout":true|}
           | Response { status; body } ->
             let name = Printf.sprintf "p%d.json" i in
             write (dir / "pages" / name) body;
             Printf.sprintf {|"status":%d,"body":"%s"|} status name
         in
         Printf.sprintf
           {|{"request":"%s","page":%d,"attempt":%d,"sent_ms":%d,"done_ms":%d,%s}|}
           a.request_id
           a.page
           a.attempt
           a.sent_ms
           a.done_ms
           tail)
      attempts
  in
  let log = String.concat "\n" lines ^ "\n" in
  write (dir / "log.jsonl") log;
  let common = [ "--config"; dir / "config.json"; "--sessions"; dir / "sessions.txt" ] in
  (* Planning starts from a frozen source run, never from a bare session list. *)
  let module Fx = Ibit_design_fixture in
  let requests = dir / "plan" / "requests.jsonl" in
  Sys.mkdir (dir / "plan") 0o700;
  let plan ?digest ?(rights = [ "--rights-resolved" ]) m =
    write (dir / "manifest.txt") (Ibit_manifest.render m);
    sh
      ([ "plan"
       ; "--config"
       ; dir / "config.json"
       ; "--manifest"
       ; dir / "manifest.txt"
       ; "--frozen-digest"
       ; Option.value ~default:(Ibit_manifest.digest m) digest
       ; "--out"
       ; dir / "plan"
       ]
       @ rights)
  in
  let ready = Fx.build Fx.default in
  let stopped name code =
    check ("no request is planned: " ^ name) (code = 3 && not (Sys.file_exists requests))
  in
  stopped
    "too few replenished pairs"
    (plan (Fx.build { Fx.default with keep_r = (fun d -> d mod 4 = 0) }));
  stopped "source HOLD" (plan (Fx.build { Fx.default with holds = [ "x", "y" ] }));
  stopped "another digest" (plan ~digest:(hex '0') ready);
  stopped "rights not attested" (plan ~rights:[] ready);
  check
    "a cleared freeze plans every registered session, with each id and query"
    (plan ready = 0
     && List.length (String.split_on_char '\n' (read requests)) = 138
     && contains (read requests) req1.id
     && contains (read requests) req1.query
     && contains (read (dir / "plan" / "sessions.txt")) "2026-06-01\n");
  let normalize =
    ("normalize" :: common)
    @ [ "--log"
      ; dir / "log.jsonl"
      ; "--pages"
      ; dir / "pages"
      ; "--out"
      ; dir / "out"
      ; "--rev"
      ; String.make 40 'a'
      ; "--target"
      ; ".#mmpods"
      ; "--license"
      ; "synthetic"
      ; "--source-manifest"
      ; hex 'b'
      ]
  in
  let report () = read (dir / "out" / "report.json") in
  check
    "normalize without a supplement exits 3 and says why"
    (sh normalize = 3
     && contains (report ()) {|"state": "hold"|}
     && contains (read (dir / "stdout")) "hold 2026-06-01 undocumented availability: 2");
  check
    "with one it is ready"
    (sh (normalize @ [ "--supplement"; dir / "supplement.json" ]) = 0
     && contains (report ()) {|"state": "ready"|}
     && contains (report ()) (S.sha256 (read (dir / "out" / "provenance.txt"))));
  Sys.mkdir (dir / "events") 0o700;
  let events = [ "--events"; dir / "events" ] in
  let day_file = dir / "events" / "2026-06-01.jsonl" in
  let supplied = normalize @ [ "--supplement"; dir / "supplement.json" ] @ events in
  check
    "a refused run leaves no events behind"
    (sh (supplied @ [ "--dirty" ]) = 2 && not (Sys.file_exists day_file));
  write (dir / "log.jsonl") (log ^ List.hd lines ^ "\n");
  check
    "nor does one whose record contradicts itself later"
    (sh supplied = 1 && not (Sys.file_exists day_file));
  write (dir / "log.jsonl") log;
  check
    "a held session writes no events"
    (sh (normalize @ events) = 3 && not (Sys.file_exists day_file));
  check
    "a ready one writes the file ibit_judge reads, once"
    (let args = normalize @ [ "--supplement"; dir / "supplement.json" ] @ events in
     sh args = 0 && Result.is_ok (Ibit_quote_file.of_bytes (read day_file)) && sh args = 2);
  check
    "with a supplement and no --events it is ready again"
    (sh (normalize @ [ "--supplement"; dir / "supplement.json" ]) = 0);
  check
    "no output holds a price"
    (List.for_all
       (fun f ->
          not (contains (read (dir / f)) "100.1" || contains (read (dir / f)) "99.99"))
       [ "stdout"; "out" / "report.json"; "out" / "provenance.txt" ]);
  write (dir / "sessions.txt") "2026-06-01\t2026-06-01T14:00:00Z\t2026-11-01T00:00:00Z\n";
  check "a window ending at the cutoff is refused as an argument error" (sh normalize = 2);
  write (dir / "sessions.txt") "2026-06-01\n";
  write (dir / "log.jsonl") (List.nth lines 1 ^ "\n");
  check
    "a record that skips an attempt stops the run and leaves no earlier report"
    (sh normalize = 1 && not (Sys.file_exists (dir / "out" / "report.json")));
  write (dir / "log.jsonl") (replace_first log "p1.json" "../p1.json");
  check "body names cannot leave the pages directory" (sh normalize = 1);
  check "unknown commands are refused" (sh [ "fetch" ] = 2);
  let rec remove p =
    if Sys.is_directory p
    then (
      Array.iter (fun f -> remove (p / f)) (Sys.readdir p);
      Sys.rmdir p)
    else Sys.remove p
  in
  remove dir
;;

(* ---- Benchmark ---- *)

let peak_rss_kb () =
  match read "/proc/self/status" with
  | exception Sys_error _ -> 0
  | s ->
    List.fold_left
      (fun acc l ->
         try Scanf.sscanf l "VmHWM: %d" Fun.id with
         | _ -> acc)
      0
      (String.split_on_char '\n' s)
;;

(* [k] sessions of [n] evenly spaced quotes, normalized from page files and labelled. *)
let measure ~sessions:k n =
  let limit = 10_000 in
  let config = { config with wire = { wire with page_limit = limit } } in
  let windows = List.init k (fun i -> S.regular_session (d1 + i)) in
  let plan = plan_of ~config windows in
  let last = List.nth windows (k - 1) in
  let through list = Some (doc { S.from_ns = win.start_ns; to_ns = last.end_ns; list }) in
  let sup =
    { documented with
      availability = Some (doc (fun t -> Some t))
    ; halts = through []
    ; corrections = through []
    }
  in
  let gap = (win.end_ns - win.start_ns) / n in
  let pages = (n + limit - 1) / limit in
  let body (r : S.request) p =
    let rows =
      List.init
        (min limit (n - (p * limit)))
        (fun i ->
           let i = (p * limit) + i in
           let cents = i * 7919 mod 50 in
           row
             ~bp:(Printf.sprintf "99.%02d" cents)
             ~ap:(Printf.sprintf "99.%02d" (cents + 1))
             ~bs:(string_of_int (100 + (i mod 900)))
             (r.window.start_ns + (i * gap)))
    in
    page ?next:(if p + 1 < pages then Some (Printf.sprintf "p%d" p) else None) rows
  in
  let dir = Filename.temp_dir "ibit_sip_bench" "" in
  let calls =
    List.concat_map
      (fun (r : S.request) ->
         List.init pages (fun p ->
           let file = Filename.concat dir (Printf.sprintf "%d-%d" r.index p) in
           write file (body r p);
           r, p, file))
      (S.requests plan)
  in
  Gc.compact ();
  let start = S.ceil_ms last.end_ns + (15 * 60_000) in
  let attempts =
    List.mapi
      (fun i ((r : S.request), page, file) ->
         let at = start + (i * 400) in
         { S.request_id = r.id
         ; page
         ; attempt = 1
         ; sent_ms = at
         ; done_ms = at
         ; outcome = (fun () -> ok200 (read file))
         })
      calls
  in
  let before = peak_rss_kb () in
  let c0 = Unix.gettimeofday () in
  let marks = ref 0 in
  let labels = ref 0. in
  let run =
    get
      (S.replay plan sup (List.to_seq attempts) ~on_session:(fun s ->
         let c = Unix.gettimeofday () in
         (match S.join s with
          | Error _ -> ()
          | Ok j ->
            let open_ms = S.ceil_ms s.request.window.start_ns in
            for i = 0 to 9_999 do
              let decision_ms = open_ms + (i * 1_500) in
              match S.label j ~additions:[] { schedule with decision_ms } with
              | Ok (Qt.Complete _) -> incr marks
              | _ -> ()
            done);
         labels := !labels +. (Unix.gettimeofday () -. c)))
  in
  let total = Unix.gettimeofday () -. c0 in
  List.iter (fun (_, _, file) -> Sys.remove file) calls;
  Sys.rmdir dir;
  run, !marks, total -. !labels, !labels, before
;;

let test_streaming () =
  let run, marks, _, _, _ = measure ~sessions:2 25_000 in
  check
    "two 25,000-quote sessions in three pages each are ready and label"
    (S.ready run
     && List.map (fun (s : S.summary) -> s.events, s.coverage.pages) run.sessions
        = [ 25_000, 3; 25_000, 3 ]
     && marks = 20_000)
;;

let bench ~sessions n =
  let run, marks, normalize, label, before = measure ~sessions n in
  Printf.printf
    "%d x %d quotes, ready %b: normalize %.2f s, feeds and %d labels %.2f s, peak RSS %d \
     MB (%d MB before)\n"
    sessions
    n
    (S.ready run)
    normalize
    marks
    label
    (peak_rss_kb () / 1024)
    (before / 1024)
;;

let () =
  match Sys.argv with
  | [| _; "bench"; k; n |] -> bench ~sessions:(int_of_string k) (int_of_string n)
  | _ ->
    test_time ();
    test_windows ();
    test_requests ();
    test_config ();
    test_fetch ();
    test_rate_limit ();
    test_pagination ();
    test_envelope ();
    test_rows ();
    test_registered_label ();
    test_undocumented ();
    test_exact_age ();
    test_sequence ();
    test_states ();
    test_supplements ();
    test_missingness ();
    test_provenance ();
    test_questions ();
    test_supplement_file ();
    test_cli ();
    test_streaming ();
    if !failures > 0
    then (
      Printf.printf "%d ibit_sip checks FAILED\n" !failures;
      exit 1)
    else print_endline "all ibit_sip checks passed"
;;

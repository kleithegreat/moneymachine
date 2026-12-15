open Core
module Capture_b = Mmfabric.Capture_b
module Poll = Mmfabric.Capture_b_poll

let with_temp_dir f =
  let base =
    Filename.concat
      Filename.temp_dir_name
      (sprintf
         "mmfabric-capb-poll-%d-%f"
         (Core_unix.getpid () |> Pid.to_int)
         (Core_unix.gettimeofday ()))
  in
  Core_unix.mkdir_p base;
  Exn.protect
    ~f:(fun () -> f base)
    ~finally:(fun () ->
      ignore
        (Core_unix.system (sprintf "rm -rf %s" (Filename.quote base))
         : Core_unix.Exit_or_signal.t))
;;

let ts s = Capture_b.parse_timestamp_utc_ns s |> Result.ok_or_failwith
let spec s = Poll.target_of_spec s |> Result.ok_or_failwith

(* A lab clock that advances one second per reading. *)
let clock_from s =
  let t = ref (ts s) in
  fun () ->
    let v = !t in
    (t := Int64.(!t + 1_000_000_000L));
    v
;;

let entry acc =
  sprintf
    {|<entry>
    <title>8-K - ACME BIOPHARMA (USA) INC (0001234567) (Filer)</title>
    <link rel="alternate" type="text/html" href="https://www.sec.gov/Archives/edgar/data/1234567/x-index.htm"/>
    <updated>2026-10-19T09:44:12-04:00</updated>
    <category scheme="https://www.sec.gov/" label="form type" term="8-K"/>
    <id>urn:tag:sec.gov,2008:accession-number=%s</id>
  </entry>|}
    acc
;;

let feed accs =
  sprintf
    {|<?xml version="1.0" encoding="ISO-8859-1" ?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <updated>2026-10-19T10:01:05-04:00</updated>
  %s
</feed>|}
    (String.concat ~sep:"\n" (List.map accs ~f:entry))
;;

let study nct =
  sprintf
    {|{"protocolSection": {"identificationModule": {"nctId": "%s", "briefTitle": "Synthetic"},
       "statusModule": {"overallStatus": "RECRUITING",
         "lastUpdatePostDateStruct": {"date": "2026-10-19", "type": "ACTUAL"}}}}|}
    nct
;;

let ok body = Ok { Poll.status = 200; body; date = Some "Mon, 19 Oct 2026 14:00:00 GMT" }

(* Serves queued responses in order and records each URL requested. *)
let scripted responses =
  let q = Queue.of_list responses in
  let seen = Queue.create () in
  let fetch ~url =
    Queue.enqueue seen url;
    match Queue.dequeue q with
    | Some r -> r
    | None -> failwith "scripted fetch exhausted"
  in
  fetch, seen
;;

let show (r : Poll.receipt) =
  let o =
    match r.outcome with
    | Ingested { rows; next_page_token; possible_overflow } ->
      sprintf
        "ingested rows=%d next=%s overflow=%b"
        rows
        (Option.value next_page_token ~default:"-")
        possible_overflow
    | Identical -> "identical"
    | Http_error c -> sprintf "http_error %d" c
    | Transport { stage; reason } -> sprintf "transport %s: %s" stage reason
    | Rejected why -> "rejected: " ^ String.prefix why 40
  in
  printf
    "%s p%d %s bytes=%d dt=%Ld status=%s ok=%b\n"
    r.target
    r.page
    o
    r.bytes
    Int64.((r.lab_receipt_complete_utc_ns - r.lab_fetch_start_utc_ns) / 1_000_000_000L)
    (Option.value_map r.http_status ~default:"-" ~f:Int.to_string)
    (Poll.is_success r)
;;

let%expect_test "target specs round-trip and reject malformed input" =
  let s =
    "name=ctgov-monday,kind=ctgov_page,every=3600,window=09:45-10:00,days=mon,lookback=7,url=https://clinicaltrials.gov/api/v2/studies?query.term=AREA[LastUpdatePostDate]RANGE[{since},MAX]&pageSize=1000"
  in
  let t = spec s in
  print_endline (Poll.target_to_spec t);
  print_s [%sexp (String.equal s (Poll.target_to_spec t) : bool)];
  List.iter
    [ "name=x,kind=edgar_getcurrent,every=60"
    ; "name=x,kind=edgar_getcurrent,every=0,url=https://a/"
    ; "name=x,kind=nope,every=60,url=https://a/"
    ; "name=x,kind=edgar_getcurrent,every=60,url=http://a/"
    ; "name=x y,kind=edgar_getcurrent,every=60,url=https://a/"
    ; "name=x,kind=edgar_getcurrent,every=60,window=22:00-06:00,url=https://a/"
    ; "name=x,kind=edgar_getcurrent,every=60,days=funday,url=https://a/"
    ; "name=x,kind=edgar_getcurrent,every=60,colour=red,url=https://a/"
    ; "name=x,name=y,kind=edgar_getcurrent,every=60,url=https://a/"
    ; "name=x,kind=edgar_getcurrent,every=60,url=https://a/?since={since}"
    ]
    ~f:(fun s ->
      match Poll.target_of_spec s with
      | Ok _ -> print_endline "accepted?!"
      | Error e -> print_endline e);
  [%expect
    {|
    name=ctgov-monday,kind=ctgov_page,every=3600,window=09:45-10:00,days=mon,lookback=7,url=https://clinicaltrials.gov/api/v2/studies?query.term=AREA[LastUpdatePostDate]RANGE[{since},MAX]&pageSize=1000
    true
    spec needs a trailing url=...
    every="0" is not a positive integer
    unknown kind "nope"
    url "http://a/" is not an https URL
    invalid name "x y"
    window "22:00-06:00" is empty or wraps midnight
    invalid weekday "funday"
    unknown field colour
    field name given twice
    {since} is only for ctgov_page targets
    |}]
;;

let%expect_test "schedule follows New York wall time across the DST change" =
  let t =
    spec
      "name=edgar,kind=edgar_getcurrent,every=60,window=05:55-22:05,days=mon+tue+wed+thu+fri,url=https://www.sec.gov/x"
  in
  List.iter
    [ "2026-03-06T10:00:00Z" (* Fri 05:00 EST: before the window *)
    ; "2026-03-06T11:00:00Z" (* Fri 06:00 EST *)
    ; "2026-03-09T10:00:00Z" (* Mon 06:00 EDT *)
    ; "2026-03-09T02:04:00Z" (* Sun 22:04 EDT: weekend *)
    ; "2026-03-10T02:04:00Z" (* Mon 22:04 EDT *)
    ; "2026-03-10T02:05:00Z" (* Mon 22:05 EDT: window end is exclusive *)
    ]
    ~f:(fun s -> printf "%s %b\n" s (Poll.active t ~utc_ns:(ts s)));
  let now = ts "2026-03-09T10:00:00Z" in
  let ago n = Some Int64.(now - (of_int n * 1_000_000_000L)) in
  printf
    "due: never=%b 59s=%b 60s=%b\n"
    (Poll.due t ~now_utc_ns:now ~last_start_utc_ns:None)
    (Poll.due t ~now_utc_ns:now ~last_start_utc_ns:(ago 59))
    (Poll.due t ~now_utc_ns:now ~last_start_utc_ns:(ago 60));
  [%expect
    {|
    2026-03-06T10:00:00Z false
    2026-03-06T11:00:00Z true
    2026-03-09T10:00:00Z true
    2026-03-09T02:04:00Z false
    2026-03-10T02:04:00Z true
    2026-03-10T02:05:00Z false
    due: never=true 59s=false 60s=true
    |}]
;;

let%expect_test "request URLs substitute the ET date and encode page tokens" =
  let t =
    spec
      "name=ct,kind=ctgov_page,every=86400,lookback=2,url=https://clinicaltrials.gov/api/v2/studies?query.term=AREA[LastUpdatePostDate]RANGE[{since},MAX]"
  in
  (* 03:00Z on the 19th is still the 18th in New York. *)
  let at = ts "2026-10-19T03:00:00Z" in
  print_endline (Poll.request_url t ~fetch_start_utc_ns:at ~page_token:None);
  print_endline (Poll.request_url t ~fetch_start_utc_ns:at ~page_token:(Some "a b+c/="));
  let v =
    spec
      "name=v,kind=ctgov_version,every=900,url=https://clinicaltrials.gov/api/v2/version"
  in
  print_endline (Poll.request_url v ~fetch_start_utc_ns:at ~page_token:(Some "t"));
  [%expect
    {|
    https://clinicaltrials.gov/api/v2/studies?query.term=AREA[LastUpdatePostDate]RANGE[2026-10-16,MAX]
    https://clinicaltrials.gov/api/v2/studies?query.term=AREA[LastUpdatePostDate]RANGE[2026-10-16,MAX]&pageToken=a%20b%2Bc%2F%3D
    https://clinicaltrials.gov/api/v2/version?pageToken=t
    |}]
;;

let%expect_test "every request leaves a receipt, whatever happened" =
  with_temp_dir (fun dir ->
    let root = dir ^/ "cas"
    and ledger_path = dir ^/ "ledger.jsonl"
    and receipts_path = dir ^/ "receipts.jsonl" in
    let t =
      spec
        "name=edgar-8k,kind=edgar_getcurrent,every=60,url=https://www.sec.gov/cgi-bin/browse-edgar?action=getcurrent&type=8-K&count=2&output=atom"
    in
    let f1 = feed [ "0001234567-26-000001"; "0001234567-26-000002" ] in
    let f2 = feed [ "0001234567-26-000002"; "0001234567-26-000003" ] in
    let f3 = feed [ "0001234567-26-000004"; "0001234567-26-000005" ] in
    let fetch, _ =
      scripted
        [ ok f1
        ; ok f1
        ; Ok { status = 503; body = "busy"; date = None }
        ; Error { Poll.stage = "timeout"; reason = "timed out after 60000 ms" }
        ; ok "<html>not a feed</html>"
        ; ok f2
        ; ok f3
        ]
    in
    let clock = clock_from "2026-10-19T14:00:00Z" in
    let memory = Poll.fresh_memory () in
    for _ = 1 to 7 do
      Poll.poll ~clock ~fetch ~root ~ledger_path ~receipts_path ~memory t
      |> Result.ok_or_failwith
      |> List.iter ~f:show
    done;
    let logged = Poll.read_receipts ~path:receipts_path |> Result.ok_or_failwith in
    let ledger = Capture_b.read_ledger ~path:ledger_path |> Result.ok_or_failwith in
    printf "receipts=%d ledger_rows=%d\n" (List.length logged) (List.length ledger);
    printf
      "last_start=%s\n"
      (Poll.last_start (Poll.memory_of_receipts logged) ~target:"edgar-8k"
       |> Option.value_map ~default:"-" ~f:Capture_b.format_utc_ns_iso));
  [%expect
    {|
    edgar-8k p0 ingested rows=2 next=- overflow=false bytes=940 dt=1 status=200 ok=true
    edgar-8k p0 identical bytes=940 dt=1 status=200 ok=true
    edgar-8k p0 http_error 503 bytes=4 dt=1 status=503 ok=false
    edgar-8k p0 transport timeout: timed out after 60000 ms bytes=0 dt=1 status=- ok=false
    edgar-8k p0 rejected: expected <feed> root element, got <html> bytes=23 dt=1 status=200 ok=false
    edgar-8k p0 ingested rows=2 next=- overflow=false bytes=940 dt=1 status=200 ok=true
    edgar-8k p0 ingested rows=2 next=- overflow=true bytes=940 dt=1 status=200 ok=true
    receipts=7 ledger_rows=6
    last_start=2026-10-19T14:00:12Z
    |}]
;;

let%expect_test "a sweep follows nextPageToken, one receipt per page" =
  with_temp_dir (fun dir ->
    let root = dir ^/ "cas"
    and ledger_path = dir ^/ "ledger.jsonl"
    and receipts_path = dir ^/ "receipts.jsonl" in
    let t =
      spec
        "name=ct-daily,kind=ctgov_page,every=86400,lookback=2,url=https://clinicaltrials.gov/api/v2/studies?query.term=AREA[LastUpdatePostDate]RANGE[{since},MAX]&pageSize=2"
    in
    let p1 =
      sprintf
        {|{"studies": [%s, %s], "nextPageToken": "NF0g5JGBlA"}|}
        (study "NCT00000001")
        (study "NCT00000002")
    in
    let p2 = sprintf {|{"studies": [%s]}|} (study "NCT00000003") in
    let fetch, seen = scripted [ ok p1; ok p2; ok p1; ok p1 ] in
    let clock = clock_from "2026-10-19T10:30:00Z" in
    let memory = Poll.fresh_memory () in
    Poll.poll ~clock ~fetch ~root ~ledger_path ~receipts_path ~memory t
    |> Result.ok_or_failwith
    |> List.iter ~f:show;
    (* A page cap ends a sweep early; the receipts show where it stopped. *)
    Poll.poll ~max_pages:2 ~clock ~fetch ~root ~ledger_path ~receipts_path ~memory t
    |> Result.ok_or_failwith
    |> List.iter ~f:show;
    Queue.iter seen ~f:print_endline);
  [%expect
    {|
    ct-daily p0 ingested rows=2 next=NF0g5JGBlA overflow=false bytes=514 dt=1 status=200 ok=true
    ct-daily p1 ingested rows=1 next=- overflow=false bytes=248 dt=1 status=200 ok=true
    ct-daily p0 ingested rows=2 next=NF0g5JGBlA overflow=false bytes=514 dt=1 status=200 ok=true
    ct-daily p1 ingested rows=2 next=NF0g5JGBlA overflow=false bytes=514 dt=1 status=200 ok=true
    https://clinicaltrials.gov/api/v2/studies?query.term=AREA[LastUpdatePostDate]RANGE[2026-10-17,MAX]&pageSize=2
    https://clinicaltrials.gov/api/v2/studies?query.term=AREA[LastUpdatePostDate]RANGE[2026-10-17,MAX]&pageSize=2&pageToken=NF0g5JGBlA
    https://clinicaltrials.gov/api/v2/studies?query.term=AREA[LastUpdatePostDate]RANGE[2026-10-17,MAX]&pageSize=2
    https://clinicaltrials.gov/api/v2/studies?query.term=AREA[LastUpdatePostDate]RANGE[2026-10-17,MAX]&pageSize=2&pageToken=NF0g5JGBlA
    |}]
;;

let%expect_test "an unwritable receipt log stops the poll" =
  with_temp_dir (fun dir ->
    let t =
      spec
        "name=v,kind=ctgov_version,every=900,url=https://clinicaltrials.gov/api/v2/version"
    in
    let fetch, _ =
      scripted [ ok {|{"apiVersion": "2.0.5", "dataTimestamp": "2026-12-11T10:00:07"}|} ]
    in
    Core_unix.mkdir_p (dir ^/ "receipts.jsonl");
    match
      Poll.poll
        ~clock:(clock_from "2026-10-19T10:30:00Z")
        ~fetch
        ~root:(dir ^/ "cas")
        ~ledger_path:(dir ^/ "ledger.jsonl")
        ~receipts_path:(dir ^/ "receipts.jsonl")
        ~memory:(Poll.fresh_memory ())
        t
    with
    | Ok _ -> print_endline "wrote?!"
    | Error e -> print_endline (String.substr_replace_all e ~pattern:dir ~with_:"DIR"));
  [%expect {| open(DIR/receipts.jsonl): Is a directory |}]
;;

let receipt ~target ~at ~ok =
  { Poll.target
  ; kind = Edgar_getcurrent
  ; url = "https://www.sec.gov/x"
  ; page = 0
  ; lab_fetch_start_utc_ns = ts at
  ; lab_receipt_complete_utc_ns = ts at
  ; http_status = Some (if ok then 200 else 503)
  ; bytes = 0
  ; body_sha256 = None
  ; http_date = None
  ; outcome = (if ok then Identical else Http_error 503)
  }
;;

let%expect_test "gaps count only active time without a successful receipt" =
  let t =
    spec
      "name=e,kind=edgar_getcurrent,every=60,window=05:55-22:05,url=https://www.sec.gov/x"
  in
  let receipts =
    [ receipt ~target:"e" ~at:"2026-10-19T14:00:00Z" ~ok:true
    ; receipt ~target:"e" ~at:"2026-10-19T14:01:00Z" ~ok:true
    ; receipt ~target:"e" ~at:"2026-10-19T14:02:00Z" ~ok:false
    ; receipt ~target:"e" ~at:"2026-10-19T14:03:00Z" ~ok:false
    ; receipt ~target:"e" ~at:"2026-10-19T14:04:00Z" ~ok:false
    ; receipt ~target:"e" ~at:"2026-10-19T14:05:00Z" ~ok:true
    ; receipt ~target:"other" ~at:"2026-10-19T14:30:00Z" ~ok:true
    ; receipt ~target:"e" ~at:"2026-10-20T01:59:00Z" ~ok:true (* 21:59 EDT *)
    ; receipt ~target:"e" ~at:"2026-10-20T10:00:00Z" ~ok:true (* 06:00 EDT next day *)
    ]
  in
  Poll.gaps
    t
    ~receipts
    ~from_utc_ns:(ts "2026-10-19T14:00:00Z")
    ~to_utc_ns:(ts "2026-10-20T10:01:00Z")
  |> List.iter ~f:(fun g -> print_endline (Yojson.Safe.to_string (Poll.gap_to_yojson g)));
  [%expect
    {|
    {"target":"e","from_utc":"2026-10-19T14:01:00Z","to_utc":"2026-10-19T14:05:00Z","from_utc_ns":1792418460000000000,"to_utc_ns":1792418700000000000,"active_s":180}
    {"target":"e","from_utc":"2026-10-19T14:05:00Z","to_utc":"2026-10-20T01:59:00Z","from_utc_ns":1792418700000000000,"to_utc_ns":1792461540000000000,"active_s":42780}
    {"target":"e","from_utc":"2026-10-20T01:59:00Z","to_utc":"2026-10-20T10:00:00Z","from_utc_ns":1792461540000000000,"to_utc_ns":1792490400000000000,"active_s":600}
    |}]
;;

let%expect_test "receipts survive a JSON round trip" =
  let rs =
    [ receipt ~target:"e" ~at:"2026-10-19T14:00:00Z" ~ok:true
    ; { (receipt ~target:"e" ~at:"2026-10-19T14:01:00Z" ~ok:false) with
        outcome = Transport { stage = "tls"; reason = "bad cert" }
      ; http_status = None
      }
    ; { (receipt ~target:"e" ~at:"2026-10-19T14:02:00Z" ~ok:true) with
        outcome =
          Ingested { rows = 3; next_page_token = Some "t"; possible_overflow = true }
      ; body_sha256 = Some (String.make 64 'a')
      ; http_date = Some "Mon, 19 Oct 2026 14:02:00 GMT"
      }
    ; { (receipt ~target:"e" ~at:"2026-10-19T14:03:00Z" ~ok:false) with
        outcome = Rejected "bad"
      }
    ]
  in
  List.iter rs ~f:(fun r ->
    let back =
      Poll.receipt_of_yojson (Poll.receipt_to_yojson r) |> Result.ok_or_failwith
    in
    print_s
      [%sexp (Sexp.equal (Poll.sexp_of_receipt r) (Poll.sexp_of_receipt back) : bool)]);
  [%expect
    {|
    true
    true
    true
    true
    |}]
;;

let print_gaps t receipts ~from_ ~to_ =
  match Poll.gaps t ~receipts ~from_utc_ns:(ts from_) ~to_utc_ns:(ts to_) with
  | [] -> print_endline "no gaps"
  | gs ->
    List.iter gs ~f:(fun (g : Poll.gap) ->
      printf
        "gap %s -> %s active_s=%d\n"
        (Capture_b.format_utc_ns_iso g.from_utc_ns)
        (Capture_b.format_utc_ns_iso g.to_utc_ns)
        g.active_s)
;;

let sweep_ok ~target at = { (receipt ~target ~at ~ok:true) with kind = Ctgov_page }

let%expect_test "missed daily sweeps and Monday sweeps show as gaps within days" =
  let daily =
    spec
      "name=d,kind=ctgov_page,every=86400,window=06:30-08:30,lookback=2,url=https://clinicaltrials.gov/x?s={since}"
  in
  let on days = List.map days ~f:(fun at -> sweep_ok ~target:"d" at) in
  (* 06:30 EDT is 10:30Z. One missed day is tolerated, two are not. *)
  print_gaps
    daily
    (on [ "2026-10-19T10:30:00Z"; "2026-10-20T10:30:00Z" ])
    ~from_:"2026-10-19T10:30:00Z"
    ~to_:"2026-10-20T10:31:00Z";
  print_gaps
    daily
    (on [ "2026-10-19T10:30:00Z"; "2026-10-21T10:30:00Z" ])
    ~from_:"2026-10-19T10:30:00Z"
    ~to_:"2026-10-21T10:31:00Z";
  print_gaps
    daily
    (on [ "2026-10-19T10:30:00Z"; "2026-10-22T10:30:00Z" ])
    ~from_:"2026-10-19T10:30:00Z"
    ~to_:"2026-10-22T10:31:00Z";
  let monday =
    spec
      "name=m,kind=ctgov_page,every=3600,window=09:45-10:00,days=mon,lookback=7,url=https://clinicaltrials.gov/x?s={since}"
  in
  let on days = List.map days ~f:(fun at -> sweep_ok ~target:"m" at) in
  (* 09:45 ET is 13:45Z before the 1 November DST change and 14:45Z after. *)
  print_gaps
    monday
    (on [ "2026-10-19T13:45:00Z"; "2026-10-26T13:45:00Z" ])
    ~from_:"2026-10-19T13:45:00Z"
    ~to_:"2026-10-26T13:46:00Z";
  print_gaps
    monday
    (on [ "2026-10-19T13:45:00Z"; "2026-11-09T14:45:00Z" ])
    ~from_:"2026-10-19T13:45:00Z"
    ~to_:"2026-11-09T14:46:00Z";
  [%expect
    {|
    no gaps
    no gaps
    gap 2026-10-19T10:30:00Z -> 2026-10-22T10:30:00Z active_s=21540
    no gaps
    gap 2026-10-19T13:45:00Z -> 2026-11-09T14:45:00Z active_s=2640
    |}]
;;

let%expect_test "a sweep counts only when its last page completes" =
  let ok = sweep_ok ~target:"d" in
  let page n at outcome = { (ok at) with page = n; outcome } in
  let more =
    Poll.Ingested { rows = 2; next_page_token = Some "t"; possible_overflow = false }
  in
  let last =
    Poll.Ingested { rows = 1; next_page_token = None; possible_overflow = false }
  in
  let receipts =
    [ page 0 "2026-10-19T10:30:00Z" more
    ; page 1 "2026-10-19T10:30:02Z" last (* complete *)
    ; page 0 "2026-10-20T10:30:00Z" more
    ; page 1 "2026-10-20T10:30:02Z" (Http_error 503) (* failed part-way *)
    ; page 0 "2026-10-21T10:30:00Z" more (* cut short with a token left *)
    ; page 0 "2026-10-22T10:30:00Z" last (* one page *)
    ]
  in
  Poll.sweeps receipts ~target:"d"
  |> List.iter ~f:(fun (start, ok) ->
    printf "%s %b\n" (Capture_b.format_utc_ns_iso start) ok);
  let memory = Poll.memory_of_receipts (List.take receipts 4) in
  printf "last_failed after the 503 sweep: %b\n" (Poll.last_failed memory ~target:"d");
  [%expect
    {|
    2026-10-19T10:30:00Z true
    2026-10-20T10:30:00Z false
    2026-10-21T10:30:00Z false
    2026-10-22T10:30:00Z true
    last_failed after the 503 sweep: true
    |}]
;;

let%expect_test "a failed poll retries within its window" =
  let daily =
    spec
      "name=d,kind=ctgov_page,every=86400,window=06:30-08:30,url=https://clinicaltrials.gov/x"
  in
  let now = ts "2026-10-19T10:40:00Z" in
  let last = Some (ts "2026-10-19T10:30:00Z") in
  printf
    "after success: %b, after failure: %b (retry_s=%d)\n"
    (Poll.due daily ~now_utc_ns:now ~last_start_utc_ns:last)
    (Poll.due ~last_failed:true daily ~now_utc_ns:now ~last_start_utc_ns:last)
    Poll.retry_s;
  [%expect {| after success: false, after failure: true (retry_s=300) |}]
;;

let%expect_test "pages share the first page's {since}, pause between, and stop on request"
  =
  with_temp_dir (fun dir ->
    let t =
      spec
        "name=ct,kind=ctgov_page,every=86400,lookback=1,url=https://clinicaltrials.gov/api/v2/studies?d={since}&pageSize=1"
    in
    let page tok nct =
      ok
        (sprintf
           {|{"studies": [%s]%s}|}
           (study nct)
           (Option.value_map tok ~default:"" ~f:(sprintf {|, "nextPageToken": "%s"|})))
    in
    let fetch, seen =
      scripted
        [ page (Some "p2") "NCT00000001"
        ; page (Some "p3") "NCT00000002"
        ; page None "NCT00000003"
        ; page (Some "p2") "NCT00000001"
        ]
    in
    let pauses = ref 0 in
    let run ?should_stop clock =
      Poll.poll
        ~between_pages:(fun () -> incr pauses)
        ?should_stop
        ~clock
        ~fetch
        ~root:(dir ^/ "cas")
        ~ledger_path:(dir ^/ "ledger.jsonl")
        ~receipts_path:(dir ^/ "receipts.jsonl")
        ~memory:(Poll.fresh_memory ())
        t
      |> Result.ok_or_failwith
      |> List.iter ~f:show
    in
    (* The sweep starts at 23:59:58 EDT and crosses midnight on page 2. *)
    run (clock_from "2026-10-20T03:59:58Z");
    printf "pauses=%d\n" !pauses;
    run ~should_stop:(fun () -> !pauses >= 3) (clock_from "2026-10-21T10:30:00Z");
    printf "pauses=%d\n" !pauses;
    Queue.iter seen ~f:print_endline);
  [%expect
    {|
    ct p0 ingested rows=1 next=p2 overflow=false bytes=271 dt=1 status=200 ok=true
    ct p1 ingested rows=1 next=p3 overflow=false bytes=271 dt=1 status=200 ok=true
    ct p2 ingested rows=1 next=- overflow=false bytes=248 dt=1 status=200 ok=true
    pauses=2
    ct p0 ingested rows=1 next=p2 overflow=false bytes=271 dt=1 status=200 ok=true
    pauses=3
    https://clinicaltrials.gov/api/v2/studies?d=2026-10-18&pageSize=1
    https://clinicaltrials.gov/api/v2/studies?d=2026-10-18&pageSize=1&pageToken=p2
    https://clinicaltrials.gov/api/v2/studies?d=2026-10-18&pageSize=1&pageToken=p3
    https://clinicaltrials.gov/api/v2/studies?d=2026-10-20&pageSize=1
    |}]
;;

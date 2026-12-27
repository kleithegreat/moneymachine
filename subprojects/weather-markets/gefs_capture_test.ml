(* Synthetic-only checks for gefs_capture: no network, no real weather data, no
   dates touching the sealed forward window. *)

open Gefs_capture

let fail fmt = Printf.ksprintf failwith fmt
let check label b = if not b then fail "FAIL [%s]" label

let expect_ok label = function
  | Ok v -> v
  | Error e -> fail "FAIL [%s]: unexpected error: %s" label e
;;

let expect_err label ~mentions = function
  | Ok _ -> fail "FAIL [%s]: expected an error" label
  | Error e ->
    let n = String.length mentions in
    let rec has i =
      i + n <= String.length e && (String.sub e i n = mentions || has (i + 1))
    in
    if not (has 0) then fail "FAIL [%s]: error %S does not mention %S" label e mentions
;;

let cycle = expect_ok "cycle" (parse_cycle ~date:"20261015" ~hour:12)
let fhours = Gefs_idx.required_fhours
let tmp () = Filename.temp_dir "gefs-capture-test" ""
let at ~h ~m = cycle_start_ms { cycle with hour = 0 } + (((h * 60) + m) * 60_000)
let start_ms = at ~h:15 ~m:50

let run
      ?(server_skew_ms = 0)
      ?(faults = [])
      ?objects
      ?(deadline_ms = at ~h:22 ~m:0)
      ~root
      members
  =
  let objects =
    match objects with
    | Some o -> o
    | None -> synthetic_objects ~cycle ~members ~fhours
  in
  let server = Synthetic.make ~server_skew_ms ~start_ms objects faults in
  expect_ok
    "capture"
    (capture
       ~root
       ~transport:(Synthetic.transport server)
       ~run_id:(synthetic_run_id ~cycle ~members ~fhours ~start_ms)
       ~config:(default_config ~deadline_ms)
       (plan ~cycle ~members ~fhours))
;;

let captured r =
  match r.outcome with
  | Captured c -> c
  | Failed f ->
    fail "FAIL: %s f%03d not captured: %s" r.target.member r.target.fhour f.reason
;;

let find rs member fhour =
  List.find (fun r -> r.target.member = member && r.target.fhour = fhour) rs
;;

let verify_ok label root = expect_ok label (verify ~root ~skew_tolerance_ms:2_000)

let manifest ?(lock = default_lock_utc cycle) root member =
  window_manifest ~root ~skew_tolerance_ms:2_000 ~cycle ~member ~decision_lock_utc:lock
;;

let test_time () =
  let lm = "Thu, 15 Oct 2026 15:56:04 GMT" in
  let ms = expect_ok "http date" (ms_of_http_date lm) in
  check "http date value" (ms = 1_792_079_764_000);
  check "http date roundtrip" (http_date_of_ms ms = lm);
  check "iso" (iso_of_ms (ms + 7) = "2026-10-15T15:56:04.007Z");
  expect_err
    "weekday"
    ~mentions:"weekday"
    (ms_of_http_date "Fri, 15 Oct 2026 15:56:04 GMT");
  expect_err
    "feb 30"
    ~mentions:"unparseable"
    (ms_of_http_date "Mon, 30 Feb 2026 00:00:00 GMT");
  check "ceil" (ceil_s_of_ms 1_000 = 1 && ceil_s_of_ms 1_001 = 2 && ceil_s_of_ms (-1) = 0);
  List.iter
    (fun days ->
       let y, m, d = civil_from_days days in
       check "civil roundtrip" (days_from_civil y m d = days))
    [ -719468; -1; 0; 59; 20_741; 20_742; 2_932_896 ]
;;

let test_plan () =
  let ts = plan ~cycle ~members:all_members ~fhours in
  check "124 targets" (List.length ts = 124);
  let t = List.hd ts in
  (* Same key the Wave 10 probe fetched. *)
  check
    "idx key"
    (idx_key t = "gefs.20261015/12/atmos/pgrb2sp25/gec00.t12z.pgrb2s.0p25.f024.idx");
  check "grib key" (idx_key t = grib_key t ^ ".idx");
  let guard date hour =
    check_unprotected
      ~cycle:(expect_ok "guard cycle" (parse_cycle ~date ~hour))
      ~max_fhour:42
  in
  expect_ok "20261029" (guard "20261029" 12);
  expect_err "20261030 reaches Nov 1" ~mentions:"sealed" (guard "20261030" 12);
  expect_err "20261201" ~mentions:"sealed" (guard "20261201" 0);
  expect_err "20270130" ~mentions:"sealed" (guard "20270130" 18);
  expect_ok "20270131" (guard "20270131" 0);
  expect_err "bad date" ~mentions:"calendar" (parse_cycle ~date:"20261032" ~hour:12);
  expect_err "bad hour" ~mentions:"00/06/12/18" (parse_cycle ~date:"20261015" ~hour:3)
;;

let test_grib_framing () =
  let m = grib2_message ~seed:7 ~len:64 in
  expect_ok "framing ok" (check_grib2_message m);
  expect_err "truncated" ~mentions:"7777" (check_grib2_message (String.sub m 0 63));
  expect_err
    "two messages"
    ~mentions:"declared length"
    (check_grib2_message (String.sub m 0 60 ^ "7777" ^ "7777"));
  let b = Bytes.of_string m in
  Bytes.set b 7 '\001';
  expect_err "edition 1" ~mentions:"edition" (check_grib2_message (Bytes.to_string b))
;;

(* Full 31-member capture: every target captured once, receipt after
   Last-Modified and within one poll interval of it, ledger verifies,
   manifests build for every member, and reruns are byte-identical. *)
let test_nominal () =
  let root = tmp () in
  let rs = run ~root all_members in
  check "124 receipts" (List.length rs = 124);
  List.iter
    (fun r ->
       let c = captured r in
       check "receipt after LM" (c.client_receipt_ms > c.s3_last_modified_ms);
       check "receipt within a poll" (c.client_receipt_ms - c.s3_last_modified_ms < 62_000);
       check "slice offset" (c.slice.slice_offset = 900 && c.slice.slice_length = 1400);
       check "range" (c.slice.slice_http_range = "bytes=900-2299");
       check "skew 0" (r.max_clock_skew_ms = Some 0))
    rs;
  let s = verify_ok "nominal verify" root in
  check
    "summary"
    (s.records = 124 && s.captured = 124 && s.failed = 0 && s.clock_flagged = 0);
  List.iter
    (fun member ->
       let m = expect_ok ("manifest " ^ member) (manifest root member) in
       check "4 slices" (List.length m.slices = 4);
       check "receipt < lock" (m.max_client_receipt_utc < m.decision_lock_utc))
    all_members;
  let root2 = tmp () in
  ignore (run ~root:root2 all_members);
  check
    "deterministic ledger"
    (read_file (ledger_path ~root) = read_file (ledger_path ~root:root2));
  (* A later run appends to the same chain. *)
  ignore (run ~root [ "gec00" ]);
  let s = verify_ok "appended verify" root in
  check "appended" (s.records = 128)
;;

let test_late_publication () =
  let root = tmp () in
  let members = [ "gec00"; "gep05" ] in
  let objects =
    List.map
      (fun (o : Synthetic.obj) ->
         if o.key = idx_key { cycle; member = "gep05"; fhour = 42 }
         then { o with published_ms = at ~h:22 ~m:30 }
         else o)
      (synthetic_objects ~cycle ~members ~fhours)
  in
  let rs = run ~root ~objects members in
  (match (find rs "gep05" 42).outcome with
   | Failed f -> check "deadline reason" (String.length f.reason > 0)
   | Captured _ -> fail "FAIL: late object captured");
  let s = verify_ok "late verify" root in
  check "1 failed" (s.failed = 1 && s.captured = 7);
  expect_ok "gec00 unaffected" (manifest root "gec00") |> ignore;
  expect_err "gep05 incomplete" ~mentions:"incomplete" (manifest root "gep05");
  expect_err
    "lock before receipts"
    ~mentions:"decision_lock"
    (manifest ~lock:((at ~h:15 ~m:58 / 1000) + 30) root "gec00")
;;

(* The .idx can land before its GRIB2 object: HEAD 404 must defer, never
   record a receipt earlier than the GRIB2 Last-Modified. *)
let test_idx_before_grib () =
  let root = tmp () in
  let members = [ "gec00" ] in
  let objects =
    List.map
      (fun (o : Synthetic.obj) ->
         if Filename.check_suffix o.key ".idx"
         then { o with published_ms = o.published_ms - 180_000 }
         else o)
      (synthetic_objects ~cycle ~members ~fhours)
  in
  let rs = run ~root ~objects members in
  List.iter
    (fun r ->
       let c = captured r in
       let grib_lm =
         List.fold_left
           (fun acc x ->
              if x.x_meth = "HEAD" && x.x_status = 200
              then Option.value x.x_last_modified_ms ~default:acc
              else acc)
           0
           r.exchanges
       in
       check
         "HEAD 404 seen"
         (List.exists (fun x -> x.x_meth = "HEAD" && x.x_status = 404) r.exchanges);
       check "receipt after grib LM" (c.client_receipt_ms > grib_lm))
    rs;
  ignore (verify_ok "idx-first verify" root)
;;

(* NOAA rewrites an object between our HEAD and range GET: If-Match gets 412,
   the target restarts from a fresh .idx, and the record names the new bytes. *)
let test_etag_change () =
  let root = tmp () in
  let members = [ "gec00" ] in
  let t = { cycle; member = "gec00"; fhour = 24 } in
  let grib2, idx2 = synthetic_grib_and_idx ~lengths:[ 800; 1500; 1300; 700 ] ~seed:99 t in
  (* First visible pass is 15:57:00; HEAD is served at +60 ms, the range GET at +100 ms. *)
  let swap = at ~h:15 ~m:57 + 90 in
  let faults =
    [ Synthetic.Replace { key = grib_key t; at_ms = swap; body = grib2 }
    ; Synthetic.Replace { key = idx_key t; at_ms = swap; body = idx2 }
    ]
  in
  let rs = run ~root ~faults members in
  let r = find rs "gec00" 24 in
  let c = captured r in
  check "one restart" (r.etag_restarts = 1);
  check "412 logged" (List.exists (fun x -> x.x_status = 412) r.exchanges);
  check "new slice" (c.slice.slice_offset = 800 && c.slice.slice_length = 1500);
  check "new bytes" (c.slice_sha256 = sha256_hex (String.sub grib2 800 1500));
  check "new etag" (c.grib_etag = Synthetic.etag_of grib2);
  ignore (verify_ok "etag verify" root);
  ignore (expect_ok "etag manifest" (manifest root "gec00"))
;;

let test_clock_skew () =
  (* Local clock 5 s behind the server: kept in the ledger, flagged, refused. *)
  let root = tmp () in
  let rs = run ~root ~server_skew_ms:5_000 [ "gec00" ] in
  List.iter
    (fun r ->
       match r.max_clock_skew_ms with
       | Some s -> check "skew bound" (s >= 4_000 && s <= 5_000)
       | None -> fail "FAIL: no skew bound")
    rs;
  let s = verify_ok "skew verify" root in
  check "flagged" (s.clock_flagged = 4);
  expect_err "skewed manifest" ~mentions:"clock" (manifest root "gec00");
  (* 1.5 s behind: within tolerance, but receipts shift later by the proven lag. *)
  let root = tmp () in
  let rs = run ~root ~server_skew_ms:1_500 [ "gec00" ] in
  let m = expect_ok "small skew manifest" (manifest root "gec00") in
  let raw_max =
    List.fold_left (fun acc r -> max acc (captured r).client_receipt_ms) 0 rs
  in
  check "shifted later" (m.max_client_receipt_utc * 1000 >= raw_max + 480);
  check "still after LM" (m.max_client_receipt_utc > m.max_s3_last_modified_utc);
  (* Local clock ahead: no shift. *)
  let root = tmp () in
  let rs = run ~root ~server_skew_ms:(-1_500) [ "gec00" ] in
  let m = expect_ok "ahead manifest" (manifest root "gec00") in
  let raw_max =
    List.fold_left (fun acc r -> max acc (captured r).client_receipt_ms) 0 rs
  in
  check "not shifted" (m.max_client_receipt_utc = ceil_s_of_ms raw_max)
;;

let test_faults () =
  let root = tmp () in
  let members = [ "gec00" ] in
  let t24 = { cycle; member = "gec00"; fhour = 24 } in
  let t30 = { cycle; member = "gec00"; fhour = 30 } in
  let t36 = { cycle; member = "gec00"; fhour = 36 } in
  let faults =
    [ Synthetic.Corrupt_range { key = grib_key t24 }
    ; Synthetic.Server_error { key = idx_key t30; count = 2 }
    ; Synthetic.Server_error { key = grib_key t36; count = 10 }
    ]
  in
  let rs = run ~root ~faults members in
  (match (find rs "gec00" 24).outcome with
   | Failed f -> check "corrupt reason" (String.sub f.reason 0 19 = "TMAX slice rejected")
   | Captured _ -> fail "FAIL: corrupt slice accepted");
  let bad = find rs "gec00" 24 in
  check
    "corrupt bytes kept"
    (match List.rev bad.exchanges with
     | x :: _ -> x.x_sha256 <> None
     | [] -> false);
  ignore (captured (find rs "gec00" 30));
  (match (find rs "gec00" 36).outcome with
   | Failed f -> check "5xx reason" (String.length f.reason > 0)
   | Captured _ -> fail "FAIL: persistent 5xx captured");
  ignore (captured (find rs "gec00" 42));
  let s = verify_ok "faults verify" root in
  check "2 failed" (s.failed = 2 && s.captured = 2)
;;

let replace_first ~sub ~by s =
  let n = String.length sub in
  let rec go i =
    if i + n > String.length s
    then fail "FAIL: %S not found" sub
    else if String.sub s i n = sub
    then String.sub s 0 i ^ by ^ String.sub s (i + n) (String.length s - i - n)
    else go (i + 1)
  in
  go 0
;;

(* Replaces every integer value of [field] with null. *)
let null_ints ~field s =
  let key = Printf.sprintf "\"%s\":" field in
  let n = String.length key in
  let b = Buffer.create (String.length s) in
  let rec go i =
    if i >= String.length s
    then ()
    else if i + n <= String.length s && String.sub s i n = key
    then (
      Buffer.add_string b key;
      let j = ref (i + n) in
      while !j < String.length s && s.[!j] >= '0' && s.[!j] <= '9' do
        incr j
      done;
      if !j > i + n then Buffer.add_string b "null";
      go !j)
    else (
      Buffer.add_char b s.[i];
      go (i + 1))
  in
  go 0;
  Buffer.contents b
;;

let test_tamper () =
  let root = tmp () in
  ignore (run ~root [ "gec00" ]);
  let path = ledger_path ~root in
  let orig = read_file path in
  let write s =
    Out_channel.with_open_bin path (fun oc -> Out_channel.output_string oc s)
  in
  let lines = String.split_on_char '\n' orig |> List.filter (( <> ) "") in
  let first = List.hd lines in
  let rest = List.tl lines in
  let c = captured (List.hd (expect_ok "load" (load_receipts ~root))) in
  (* Backdating only the epoch field leaves the ISO copy behind. *)
  let backdate_ms line =
    replace_first
      ~sub:(Printf.sprintf "\"client_receipt_utc_ms\":%d" c.client_receipt_ms)
      ~by:(Printf.sprintf "\"client_receipt_utc_ms\":%d" (c.client_receipt_ms - 60_000))
      line
  in
  write (String.concat "\n" (backdate_ms first :: rest) ^ "\n");
  expect_err
    "backdated ms"
    ~mentions:"serialization"
    (verify ~root ~skew_tolerance_ms:2_000);
  (* Backdating both copies contradicts the range GET it claims to be. *)
  let backdated =
    replace_first
      ~sub:
        (Printf.sprintf "\"client_receipt_utc\":\"%s\"" (iso_of_ms c.client_receipt_ms))
      ~by:
        (Printf.sprintf
           "\"client_receipt_utc\":\"%s\""
           (iso_of_ms (c.client_receipt_ms - 60_000)))
      (backdate_ms first)
  in
  write (String.concat "\n" (backdated :: rest) ^ "\n");
  expect_err "backdated" ~mentions:"range GET" (verify ~root ~skew_tolerance_ms:2_000);
  expect_err "manifest refuses" ~mentions:"failed verification" (manifest root "gec00");
  (* Stripping every Last-Modified must not let a receipt through. *)
  write (String.concat "\n" (null_ints ~field:"last_modified_utc_ms" first :: rest) ^ "\n");
  expect_err "no LM" ~mentions:"Last-Modified" (verify ~root ~skew_tolerance_ms:2_000);
  (* Digests read from the ledger can neither crash nor escape the store. *)
  List.iter
    (fun bad ->
       let forged =
         replace_first
           ~sub:(Printf.sprintf "\"idx_sha256\":\"%s\"" c.idx_sha256)
           ~by:(Printf.sprintf "\"idx_sha256\":\"%s\"" bad)
           first
       in
       write (String.concat "\n" (forged :: rest) ^ "\n");
       expect_err
         ("digest " ^ bad)
         ~mentions:"invalid SHA-256"
         (verify ~root ~skew_tolerance_ms:2_000))
    [ ""; "../../../etc/passwd"; String.make 64 'A' ];
  (* Any other edit breaks the next line's link. *)
  let edited = replace_first ~sub:"\"poll_attempts\":" ~by:"\"poll_attempts\":1" first in
  write (String.concat "\n" (edited :: rest) ^ "\n");
  expect_err "edited" ~mentions:"chain" (verify ~root ~skew_tolerance_ms:2_000);
  expect_err
    "manifest refuses edit"
    ~mentions:"failed verification"
    (manifest root "gec00");
  (* Dropping a line breaks the sequence. *)
  write (String.concat "\n" (List.hd lines :: List.tl (List.tl lines)) ^ "\n");
  expect_err "dropped" ~mentions:"seq" (verify ~root ~skew_tolerance_ms:2_000);
  (* A swapped CAS blob is caught by its hash. *)
  write orig;
  let blob = expect_ok "cas_path" (cas_path ~root c.slice_sha256) in
  let body = read_file blob in
  Out_channel.with_open_bin blob (fun oc -> Out_channel.output_string oc "GRIB");
  expect_err "blob" ~mentions:"hash mismatch" (verify ~root ~skew_tolerance_ms:2_000);
  (* Write-once: re-storing the true bytes reports the damage, never overwrites. *)
  expect_err "cas_put" ~mentions:"corrupt" (cas_put ~root body);
  check "not overwritten" (read_file blob = "GRIB")
;;

(* Review hardening: missing headers, protected cycles, missing ledger, CAS
   digests, and parser edge cases. *)
let test_hardening () =
  let t24 = { cycle; member = "gec00"; fhour = 24 } in
  let t30 = { cycle; member = "gec00"; fhour = 30 } in
  (* A response without Last-Modified fails the target instead of capturing it. *)
  let root = tmp () in
  let faults =
    [ Synthetic.Drop_header { key = grib_key t24; name = "last-modified" }
    ; Synthetic.Drop_header { key = idx_key t30; name = "last-modified" }
    ]
  in
  let rs = run ~root ~faults [ "gec00" ] in
  List.iter
    (fun t ->
       match (find rs t.member t.fhour).outcome with
       | Failed f -> expect_err "no LM reason" ~mentions:"Last-Modified" (Error f.reason)
       | Captured _ -> fail "FAIL: captured without Last-Modified")
    [ t24; t30 ];
  ignore (captured (find rs "gec00" 36));
  ignore (verify_ok "no-LM verify" root);
  expect_err
    "s3_last_modified_of"
    ~mentions:"Last-Modified"
    (s3_last_modified_of
       (List.map
          (fun x -> { x with x_last_modified_ms = None })
          (find rs "gec00" 36).exchanges));
  (* No Date header: the clock was never checked, so the manifest refuses. *)
  let root = tmp () in
  let faults =
    List.concat_map
      (fun t ->
         [ Synthetic.Drop_header { key = idx_key t; name = "date" }
         ; Synthetic.Drop_header { key = grib_key t; name = "date" }
         ])
      (plan ~cycle ~members:[ "gec00" ] ~fhours)
  in
  let rs = run ~root ~faults [ "gec00" ] in
  check "no skew bound" (List.for_all (fun r -> r.max_clock_skew_ms = None) rs);
  ignore (verify_ok "no-date verify" root);
  expect_err "no-date manifest" ~mentions:"no Date header" (manifest root "gec00");
  (* The library refuses protected cycles itself, before any request. *)
  let sealed = expect_ok "sealed cycle" (parse_cycle ~date:"20261201" ~hour:12) in
  let server = Synthetic.make ~start_ms [] [] in
  expect_err
    "capture sealed"
    ~mentions:"sealed"
    (capture
       ~root:(tmp ())
       ~transport:(Synthetic.transport server)
       ~run_id:"x"
       ~config:(default_config ~deadline_ms:(start_ms + 60_000))
       (plan ~cycle:sealed ~members:[ "gec00" ] ~fhours:[ 24 ]));
  expect_err
    "manifest sealed"
    ~mentions:"sealed"
    (window_manifest
       ~root
       ~skew_tolerance_ms:2_000
       ~cycle:sealed
       ~member:"gec00"
       ~decision_lock_utc:(default_lock_utc sealed));
  (* A missing ledger is an error, not an empty success. *)
  expect_err
    "no ledger"
    ~mentions:"no ledger"
    (verify ~root:(tmp ()) ~skew_tolerance_ms:2_000);
  (* Digest validation. *)
  List.iter
    (fun bad ->
       expect_err ("cas_get " ^ bad) ~mentions:"invalid SHA-256" (cas_get ~root bad))
    [ ""; "ab"; "../" ^ String.make 61 'a'; String.make 63 'a' ^ "/" ];
  (* Signed or short time fields. *)
  List.iter
    (fun d -> expect_err ("http date " ^ d) ~mentions:"unparseable" (ms_of_http_date d))
    [ "Thu, 15 Oct 2026 -1:-2:-3 GMT"
    ; "Thu, 15 Oct 2026 15:56:4 GMT"
    ; "Thu, +5 Oct 2026 15:56:04 GMT"
    ; "Thu, 15 Oct 2026 15:56:0x GMT"
    ];
  check "digits" (digits ~width:2 "-5" = None && digits ~width:2 "05" = Some 5);
  (* A 64-bit length whose top bit is set must not wrap to the slice size. *)
  let m = Bytes.of_string (grib2_message ~seed:3 ~len:64) in
  Bytes.set m 8 '\x80';
  expect_err
    "high-bit length"
    ~mentions:"declared length"
    (check_grib2_message (Bytes.to_string m))
;;

let () =
  test_time ();
  test_plan ();
  test_grib_framing ();
  test_nominal ();
  test_late_publication ();
  test_idx_before_grib ();
  test_etag_change ();
  test_clock_skew ();
  test_faults ();
  test_tamper ();
  test_hardening ();
  print_endline
    "gefs_capture_test OK: time, plan/guard, GRIB2 framing, 124-target capture, late \
     publication, idx-before-grib, ETag restart, clock skew, faults, tamper, hardening"
;;

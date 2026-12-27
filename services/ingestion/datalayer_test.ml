(* ingest/tests/test_datalayer.py and the datalayer examples of test_recorder_spec.py, against the OCaml
   Datalayer, with a fake transport in place of httpx's MockTransport; then the real transport against a
   local server. *)

open Support
module D = Ingest.Datalayer
module L = Ingest.Live

(* test_datalayer.py's BODY: 3.6 MB that compresses to more than 4 KiB. *)
let big_body =
  let b = Buffer.create 3_600_000 in
  for i = 0 to 199_999 do
    for _ = 1 to 7 do
      Buffer.add_char b (Char.chr (i mod 251));
      Buffer.add_char b (Char.chr (i mod 241))
    done;
    Buffer.add_int32_be b (Int32.of_int i)
  done;
  Buffer.contents b
;;

let ecb =
  { D.name = "ecb-exr"
  ; every_h = Some 6.
  ; url = Some "https://data-api.ecb.europa.eu/service/data/EXR/x"
  ; discover = None
  ; accept = None
  ; auth = None
  }
;;

let respond body : D.http = fun _ _ -> { D.status = Some 200; body }
let clock () = Ingest.Live.now_ms
let ctx ?(now = clock ()) http out_dir = { D.http; out_dir; now }
let fetch_again out = D.poll ~keys:[] (ctx (respond big_body) out) ecb

(* Child mode: poll [big_body] in a loop under a file size limit until a write fails. *)
let () =
  match Sys.argv with
  | [| _; "poll-loop"; out |] ->
    let rec go () =
      match fetch_again out with
      | _ -> go ()
      | exception (Unix.Unix_error _ | Sys_error _ | Gzip.Error _) -> exit 3
    in
    go ()
  | _ -> ()
;;

let spec_of json =
  let dir = tmp_dir () in
  let path = Filename.concat dir "f.json" in
  write_file path json;
  D.feeds ~path ()
;;

let real_feeds () = D.feeds ~path:(in_repo "venue/sources/datalayer.json") ()
let gdelt () = List.find (fun f -> f.D.name = "gdelt-events") (real_feeds ()).feeds

let path_of url =
  let rest = String.sub url 8 (String.length url - 8) in
  let rest =
    match String.index_opt rest '/' with
    | Some i -> String.sub rest i (String.length rest - i)
    | None -> "/"
  in
  match String.index_opt rest '?' with
  | Some i -> String.sub rest 0 i
  | None -> rest
;;

let feeds_of_rows out =
  List.map
    (fun r -> Yojson.Safe.Util.(member "feed" r |> to_string))
    (L.read out "datalayer")
;;

let rows out =
  List.map
    (fun r ->
       Yojson.Safe.Util.(
         ( member "feed" r |> to_string
         , member "url" r |> to_string
         , member "status" r |> to_option to_int )))
    (L.read out "datalayer")
;;

let () =
  expect "every declared feed has a valid HTTPS url" ((real_feeds ()).feeds <> []);
  let spec =
    spec_of
      {|{"user_agent": "x", "feeds": [{"name": "x", "source": "unregistered_source", "every_h": 1, "url": "https://example.org/data"}]}|}
  in
  expect "an unregistered source is accepted" ((List.hd spec.feeds).name = "x");
  List.iter
    (fun bad ->
       raises ("refused: " ^ bad) (fun () ->
         spec_of
           (Printf.sprintf
              {|{"user_agent": "x", "feeds": [{"name": "x", "source": "ecb", "every_h": 1, "url": "%s"}]}|}
              bad)))
    [ "http://example.org/data"; "ftp://example.org/data"; "https:///no-host" ];
  List.iter
    (fun ok -> expect ("accepted: " ^ ok) (D.validate_url "x" ok = ()))
    [ "HTTPS://Example.org/x"
    ; "https://u:p@h.example:8443/x?y#z"
    ; "https://[::1]/x"
    ; "https://h?x"
    ]
;;

let () =
  let out = tmp_dir () in
  let r = D.poll ~keys:[] (ctx (respond "<data/>") out) ecb in
  expect "the body is kept by its hash" (D.body out r.sha256 = "<data/>");
  expect "status and times" (r.status = Some 200 && r.sent <= r.recv);
  expect "one row" (feeds_of_rows out = [ "ecb-exr" ]);
  expect "last poll" (Hashtbl.find_opt (D.last_polls out) "ecb-exr" = Some r.sent)
;;

let lastupdate stamp =
  Printf.sprintf "1 ab http://data.gdeltproject.org/gdeltv2/%s.export.CSV.zip\n" stamp
;;

let release stamp =
  Printf.sprintf "https://data.gdeltproject.org/gdeltv2/%s.export.CSV.zip" stamp
;;

let () =
  let out = tmp_dir () in
  let http url _ =
    { D.status = Some 200
    ; body =
        (match path_of url with
         | "/gdeltv2/lastupdate.txt" -> lastupdate "20261023184500"
         | _ -> "zip")
    }
  in
  let r = D.poll ~keys:[] (ctx http out) (gdelt ()) in
  expect "discover: the release URL" (r.url = release "20261023184500");
  expect "discover: its body" (D.body out r.sha256 = "zip");
  expect
    "discover: index then release"
    (feeds_of_rows out = [ "gdelt-events/index"; "gdelt-events" ]);
  expect
    "discover: one last poll"
    (List.of_seq (Hashtbl.to_seq_keys (D.last_polls out)) = [ "gdelt-events" ])
;;

let x_feed =
  { D.name = "x"
  ; every_h = Some 1.
  ; url = None
  ; discover =
      Some
        { index_url = "https://data.gdeltproject.org/i"
        ; pattern = "(x)"
        ; template = "http://example.org/{}"
        }
  ; accept = None
  ; auth = None
  }
;;

let () =
  let out = tmp_dir () in
  raises "a discovered non-HTTPS url is refused" (fun () ->
    D.poll ~keys:[] (ctx (respond "x") out) x_feed)
;;

let () =
  let out = tmp_dir () in
  let seen = ref [] in
  let http url headers =
    seen := (url, headers) :: !seen;
    { D.status = Some 200; body = "{}" }
  in
  let k =
    { D.name = "k"
    ; every_h = Some 1.
    ; url = Some "https://api.example.org/v1/x?series=A"
    ; discover = None
    ; accept = None
    ; auth = Some (Param ("api_key", "K"))
    }
  in
  let r = D.poll ~keys:[ "K", "s3cret" ] (ctx http out) k in
  expect
    "the credential is a query parameter"
    (fst (List.hd !seen) = "https://api.example.org/v1/x?series=A&api_key=s3cret");
  let ua =
    { k with
      name = "u"
    ; url = Some "https://api.example.org/v1/y"
    ; auth = Some (Header ("User-Agent", "U"))
    }
  in
  ignore (D.poll ~keys:[ "U", "Name name@example.org" ] (ctx http out) ua : D.record);
  expect
    "the credential is a header"
    (List.assoc_opt "User-Agent" (snd (List.hd !seen)) = Some "Name name@example.org");
  let echo =
    { k with
      name = "e"
    ; url = Some "https://api.example.org/v1/z"
    ; auth = Some (Param ("key", "K"))
    }
  in
  let stored =
    D.body
      out
      (D.poll ~keys:[ "K", "s3cret" ] (ctx (respond {|{"UserID": "s3cret"}|}) out) echo)
        .sha256
  in
  expect "an echoed credential is redacted" (stored = {|{"UserID": "<credential>"}|});
  let logged =
    Sys.readdir out
    |> Array.to_list
    |> List.filter (fun f -> Filename.check_suffix f ".jsonl")
    |> List.map (fun f -> read_file (Filename.concat out f))
    |> String.concat ""
  in
  expect
    "no credential is logged"
    ((not (contains logged "s3cret"))
     && (not (contains logged "name@example.org"))
     && r.url = "https://api.example.org/v1/x?series=A")
;;

let () =
  let dir = tmp_dir () in
  let path = Filename.concat dir "k.env" in
  write_file path "# keys\nA=1\n\nB=x=y\n";
  expect "secrets" (List.sort compare (D.secrets ~path ()) = [ "A", "1"; "B", "x=y" ]);
  expect "no secrets file" (D.secrets ~path:(Filename.concat dir "none") () = [])
;;

(* GPT's bug hunt (audit/reviews/2026-11-02-gpt-hunt-recorders.md), findings 1 and 2. *)
let () =
  let out = tmp_dir () in
  let code =
    Sys.command
      (Printf.sprintf
         "trap '' XFSZ; ulimit -f 8; exec %s poll-loop %s"
         (Filename.quote Sys.executable_name)
         (Filename.quote out))
  in
  expect "a body write fails at the size limit" (code = 3);
  expect
    "a later poll of the same body stores it whole"
    (D.body out (fetch_again out).sha256 = big_body)
;;

let () =
  let out = tmp_dir () in
  let r = fetch_again out in
  let log =
    Sys.readdir out
    |> Array.to_list
    |> List.find (fun f -> String.starts_with ~prefix:"datalayer-" f)
  in
  Out_channel.with_open_gen
    [ Open_append; Open_wronly ]
    0o644
    (Filename.concat out log)
    (fun oc -> output_string oc {|{"feed":"ecb-exr","sent":|});
  let last, _ = capture_stderr (fun () -> D.last_polls out) in
  expect
    "a torn log line does not stop a restart"
    (Hashtbl.find_opt last "ecb-exr" = Some r.sent)
;;

(* GPT's review of the bundle (audit/reviews/2026-11-02-gpt-thesis-fixes.md), F8: a body the old writer
   damaged. *)
let gzip_string s =
  let dir = tmp_dir () in
  let p = Filename.concat dir "x.gz" in
  let gz = Gzip.open_out ~level:9 p in
  Gzip.output_substring gz s 0 (String.length s);
  Gzip.close_out gz;
  read_file p
;;

let damaged_on_disk out =
  let raw = D.raw_path out (D.sha256_hex big_body) in
  D.mkdir_p (Filename.dirname raw);
  let bad = String.sub (gzip_string big_body) 0 4096 in
  write_file raw bad;
  raw, bad
;;

let repairs out = L.read out "repairs"
let str k r = Yojson.Safe.Util.(member k r |> to_string)

let () =
  let out = tmp_dir () in
  ignore (damaged_on_disk out : string * string);
  expect
    "a truncated final body is rewritten"
    (D.body out (fetch_again out).sha256 = big_body);
  let out = tmp_dir () in
  let raw, bad = damaged_on_disk out in
  ignore (fetch_again out : D.record);
  (match repairs out with
   | [ repair ] ->
     expect
       "the repair names the body and the damaged bytes' hash"
       (str "sha256" repair = Filename.chop_suffix (Filename.basename raw) ".gz"
        && str "damaged_sha256" repair = D.sha256_hex bad);
     expect
       "the damaged bytes are kept"
       (read_file (Filename.concat (Filename.dirname raw) (str "kept" repair)) = bad
        && str "feed" repair = "ecb-exr"
        && Yojson.Safe.Util.(member "bytes" repair |> to_int) = String.length bad)
   | _ -> expect "exactly one repair" false);
  let out = tmp_dir () in
  let raw, _ = damaged_on_disk out in
  write_file raw (gzip_string "something else");
  expect
    "a body with other content under its name is repaired"
    (D.body out (fetch_again out).sha256 = big_body);
  let out = tmp_dir () in
  ignore (fetch_again out : D.record);
  let raw = D.raw_path out (D.sha256_hex big_body) in
  let before = (Unix.stat raw).st_mtime in
  ignore (fetch_again out : D.record);
  expect
    "an intact body is left alone"
    ((Unix.stat raw).st_mtime = before && repairs out = [])
;;

let () =
  let out = tmp_dir () in
  let index = {|<a href="file-7.csv">|} in
  let raw = D.raw_path out (D.sha256_hex index) in
  D.mkdir_p (Filename.dirname raw);
  write_file raw (String.sub (gzip_string index) 0 6);
  let http url _ =
    { D.status = Some 200; body = (if contains url "index" then index else "csv") }
  in
  let feed =
    { x_feed with
      name = "d"
    ; discover =
        Some
          { index_url = "https://api.example.org/index"
          ; pattern = {|file-(\d+)\.csv|}
          ; template = "https://api.example.org/file-{}.csv"
          }
    }
  in
  expect
    "a damaged discovery index does not stop the poll"
    (String.ends_with ~suffix:"file-7.csv" (D.poll ~keys:[] (ctx http out) feed).url)
;;

let () =
  let out = tmp_dir () in
  let feed = gdelt () in
  let replies =
    ref
      [ { D.status = Some 404; body = "missing" }; { D.status = Some 200; body = "zip" } ]
  in
  let http url _ =
    if path_of url = "/gdeltv2/lastupdate.txt"
    then { D.status = Some 200; body = lastupdate "20261023184500" }
    else (
      let r = List.hd !replies in
      replies := List.tl !replies;
      r)
  in
  let c = ctx http out in
  let pending = Hashtbl.create 4 in
  let r = D.poll_with_retries c [] pending feed in
  expect "retry: a 404 release" (r.status = Some 404);
  expect
    "retry: pending"
    (Hashtbl.find_opt pending "gdelt-events"
     = Some (release "20261023184500", D.max_discover_retries));
  D.retry_pending c [] pending [ feed ];
  expect "retry: resolved" (Hashtbl.length pending = 0);
  let index_url = (Option.get feed.discover).index_url in
  expect
    "retry: rows in order"
    (rows out
     = [ "gdelt-events/index", index_url, Some 200
       ; "gdelt-events", release "20261023184500", Some 404
       ; "gdelt-events", release "20261023184500", Some 200
       ]);
  expect
    "retry: the body"
    (D.body
       out
       Yojson.Safe.Util.(
         List.nth (L.read out "datalayer") 2 |> member "sha256" |> to_string)
     = "zip")
;;

let () =
  let out = tmp_dir () in
  let feed = gdelt () in
  let fetches = ref 0 in
  let http url _ =
    if path_of url = "/gdeltv2/lastupdate.txt"
    then { D.status = Some 200; body = lastupdate "20261023190000" }
    else (
      incr fetches;
      { D.status = Some 404; body = "missing" })
  in
  let c = ctx http out in
  let pending = Hashtbl.create 4 in
  ignore (D.poll_with_retries c [] pending feed : D.record);
  expect "exhaust: one fetch" (!fetches = 1);
  let ok = ref true in
  for left = D.max_discover_retries downto 1 do
    if Hashtbl.find_opt pending "gdelt-events" <> Some (release "20261023190000", left)
    then ok := false;
    D.retry_pending c [] pending [ feed ]
  done;
  expect "exhaust: the count goes down" !ok;
  expect "exhaust: nothing pending" (Hashtbl.length pending = 0);
  expect "exhaust: every attempt made" (!fetches = 1 + D.max_discover_retries);
  D.retry_pending c [] pending [ feed ];
  expect "exhaust: no more" (!fetches = 1 + D.max_discover_retries)
;;

let () =
  let out = tmp_dir () in
  let feed = gdelt () in
  let index_replies =
    ref
      [ { D.status = Some 200; body = lastupdate "20261023191500" }
      ; { D.status = Some 503; body = "down" }
      ; { D.status = Some 200; body = "no match here" }
      ; { D.status = Some 200; body = lastupdate "20261023193000" }
      ; { D.status = Some 200; body = lastupdate "20261023194500" }
      ]
  in
  let http url _ =
    match path_of url with
    | "/gdeltv2/lastupdate.txt" ->
      let r = List.hd !index_replies in
      index_replies := List.tl !index_replies;
      r
    | "/gdeltv2/20261023194500.export.CSV.zip" -> { D.status = Some 200; body = "zip3" }
    | _ -> { D.status = Some 404; body = "missing" }
  in
  let c = ctx http out in
  let pending = Hashtbl.create 4 in
  let is url =
    Hashtbl.find_opt pending "gdelt-events" = Some (url, D.max_discover_retries)
  in
  ignore (D.poll_with_retries c [] pending feed : D.record);
  expect "supersede: first release pending" (is (release "20261023191500"));
  ignore (D.poll_with_retries c [] pending feed : D.record);
  expect "supersede: a failed index keeps it" (is (release "20261023191500"));
  ignore (D.poll_with_retries c [] pending feed : D.record);
  expect "supersede: an index without a match keeps it" (is (release "20261023191500"));
  ignore (D.poll_with_retries c [] pending feed : D.record);
  expect "supersede: a newer release replaces it" (is (release "20261023193000"));
  let r = D.poll_with_retries c [] pending feed in
  expect
    "supersede: a fetched release clears it"
    (r.url = release "20261023194500" && r.status = Some 200);
  expect "supersede: nothing pending" (Hashtbl.length pending = 0)
;;

let () =
  List.iter
    (fun status ->
       let out = tmp_dir () in
       let feed = gdelt () in
       let http url _ =
         if path_of url = "/gdeltv2/lastupdate.txt"
         then { D.status = Some 200; body = lastupdate "20261023200000" }
         else { D.status = Some status; body = "refused" }
       in
       let c = ctx http out in
       let pending = Hashtbl.create 4 in
       Hashtbl.replace
         pending
         "gdelt-events"
         ("https://data.gdeltproject.org/gdeltv2/old.export.CSV.zip", 4);
       let r = D.poll_with_retries c [] pending feed in
       expect (Printf.sprintf "%d: recorded" status) (r.status = Some status);
       expect (Printf.sprintf "%d: not pending" status) (Hashtbl.length pending = 0);
       Hashtbl.replace pending "gdelt-events" (release "20261023200000", 5);
       D.retry_pending c [] pending [ feed ];
       expect (Printf.sprintf "%d: a retry stops" status) (Hashtbl.length pending = 0))
    [ 400; 403 ]
;;

let () =
  let out = tmp_dir () in
  let feed = gdelt () in
  let attempts = ref 0 in
  let http url _ =
    if path_of url = "/gdeltv2/lastupdate.txt"
    then { D.status = Some 200; body = lastupdate "20261023201500" }
    else (
      incr attempts;
      if !attempts = 1
      then raise (D.Transport_error "timed out")
      else { D.status = Some 200; body = "zip-after-timeout" })
  in
  let c = ctx http out in
  let pending = Hashtbl.create 4 in
  let r = D.poll_with_retries c [] pending feed in
  expect "network error: no status" (r.status = None);
  expect
    "network error: pending"
    (Hashtbl.find_opt pending "gdelt-events"
     = Some (release "20261023201500", D.max_discover_retries));
  D.retry_pending c [] pending [ feed ];
  expect "network error: resolved" (Hashtbl.length pending = 0);
  expect
    "network error: statuses"
    (List.map (fun (_, _, s) -> s) (rows out) = [ Some 200; None; Some 200 ]);
  expect
    "network error: the body"
    (D.body
       out
       Yojson.Safe.Util.(
         List.nth (L.read out "datalayer") 2 |> member "sha256" |> to_string)
     = "zip-after-timeout")
;;

let () =
  let out = tmp_dir () in
  let seen = ref [] in
  let http url _ =
    seen := url :: !seen;
    { D.status = Some 200; body = "x" }
  in
  let c = ctx http out in
  let pending = Hashtbl.create 4 in
  raises "an invalid discovered URL raises" (fun () ->
    D.poll_with_retries c [] pending x_feed);
  expect
    "before fetching it"
    (!seen = [ "https://data.gdeltproject.org/i" ] && Hashtbl.length pending = 0);
  seen := [];
  Hashtbl.replace pending "x" ("http://example.org/x", 3);
  raises "an invalid pending URL raises" (fun () ->
    D.retry_pending c [] pending [ x_feed ]);
  expect "before fetching it" (!seen = [])
;;

(* The loop: retries ride on ticks without delaying the index's schedule or other feeds. *)
let () =
  let out = tmp_dir () in
  let gdelt = gdelt () in
  let fake_now = ref 1_000_000_000 in
  let ticks = ref 0 in
  let stopped = ref false in
  let stop =
    { D.is_set = (fun () -> !stopped)
    ; wait =
        (fun timeout ->
          fake_now := !fake_now + int_of_float (timeout *. 1000.);
          if timeout = D.tick
          then (
            incr ticks;
            if !ticks >= 16 then stopped := true);
          !stopped)
    }
  in
  let index_calls = ref 0 in
  let url1_attempts = ref 0 in
  let http url _ =
    match path_of url with
    | "/gdeltv2/lastupdate.txt" ->
      incr index_calls;
      { D.status = Some 200
      ; body =
          lastupdate (if !index_calls = 1 then "20261023203000" else "20261023204500")
      }
    | "/gdeltv2/20261023203000.export.CSV.zip" ->
      incr url1_attempts;
      if !url1_attempts < 3
      then { D.status = Some 404; body = "missing" }
      else { D.status = Some 200; body = "z1" }
    | "/gdeltv2/20261023204500.export.CSV.zip" -> { D.status = Some 200; body = "z2" }
    | _ -> { D.status = Some 200; body = "<ecb/>" }
  in
  let c = { D.http; out_dir = out; now = (fun () -> !fake_now) } in
  ignore (D.run c stop { user_agent = "test"; feeds = [ gdelt; ecb ] } [] : unit);
  let index_url = (Option.get gdelt.discover).index_url in
  let url1 = release "20261023203000"
  and url2 = release "20261023204500" in
  expect
    "loop: rows"
    (rows out
     = [ "gdelt-events/index", index_url, Some 200
       ; "gdelt-events", url1, Some 404
       ; "ecb-exr", Option.get ecb.url, Some 200
       ; "gdelt-events", url1, Some 404
       ; "gdelt-events", url1, Some 200
       ; "gdelt-events/index", index_url, Some 200
       ; "gdelt-events", url2, Some 200
       ]);
  let r = Array.of_list (L.read out "datalayer") in
  let sent i = Yojson.Safe.Util.(member "sent" r.(i) |> to_int) in
  let sha i = Yojson.Safe.Util.(member "sha256" r.(i) |> to_string) in
  expect
    "loop: sent times increase"
    (sent 1 < sent 2 && sent 2 < sent 3 && sent 3 < sent 4 && sent 4 < sent 5);
  expect
    "loop: the index keeps its 15 minutes"
    (sent 5 - sent 1 >= 900_000 && sent 5 - sent 1 < 960_000);
  expect "loop: bodies" (D.body out (sha 4) = "z1" && D.body out (sha 6) = "z2")
;;

let () =
  let out = tmp_dir () in
  let feed = gdelt () in
  let ticks = ref [ 100_000; 100_010; 100_050; 100_060; 700_000; 700_050 ] in
  let now () =
    let t = List.hd !ticks in
    ticks := List.tl !ticks;
    t
  in
  let attempts = ref 0 in
  let http url _ =
    if path_of url = "/gdeltv2/lastupdate.txt"
    then { D.status = Some 200; body = lastupdate "20261023210000" }
    else (
      incr attempts;
      if !attempts = 1
      then { D.status = Some 404; body = "missing" }
      else { D.status = Some 200; body = "zip" })
  in
  let c = { D.http; out_dir = out; now } in
  let pending = Hashtbl.create 4 in
  ignore (D.poll_with_retries c [] pending feed : D.record);
  D.retry_pending c [] pending [ feed ];
  expect
    "last_polls ignores retry timestamps after an index poll"
    (Hashtbl.find_opt (D.last_polls out) "gdelt-events" = Some 100_000);
  expect
    "the retry is on the log"
    (List.exists (fun (_, u, _) -> u = release "20261023210000") (rows out))
;;

(* test_recorder_spec.py: synthetic responses; SHA256("abc") is the published test vector. *)
let get_body ?(content = "abc") ?(status = 200) ?(auth = [], []) out =
  let times = ref [ 100; 160 ] in
  let now () =
    match !times with
    | t :: rest ->
      times := rest;
      t
    | [] -> 160
  in
  D.get
    { D.http = (fun _ _ -> { D.status = Some status; body = content })
    ; out_dir = out
    ; now
    }
    "synthetic"
    "https://example.invalid/feed"
    None
    auth
;;

let () =
  let out = tmp_dir () in
  let r = get_body out in
  expect
    "abc's digest"
    (r.sha256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
  expect
    "recorder clocks and size"
    ((r.sent, r.recv, r.status, r.bytes) = (100, 160, Some 200, 3));
  expect "the body is readable" (D.body out r.sha256 = "abc");
  expect
    "the row is the record, byte for byte as Python wrote it"
    (read_file (Filename.concat out "datalayer-19700101.jsonl")
     = {|{"feed":"synthetic","url":"https://example.invalid/feed","sent":100,"recv":160,"status":200,"sha256":"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad","bytes":3}|}
       ^ "\n");
  List.iter
    (fun (content, status) ->
       let out = tmp_dir () in
       let r = get_body ~content ~status out in
       expect
         (Printf.sprintf "%d %S is recorded" status content)
         (r.status = Some status
          && r.bytes = String.length content
          && D.body out r.sha256 = content))
    [ "", 200; "unavailable", 503 ];
  let out = tmp_dir () in
  let r =
    get_body ~content:"token=private-secret" ~auth:([ "key", "private-secret" ], []) out
  in
  expect
    "credentials are removed before hashing"
    (D.body out r.sha256 = "token=<credential>");
  expect
    "and logging"
    (not
       (contains
          (read_file (Filename.concat out "datalayer-19700101.jsonl"))
          "private-secret"));
  let out = tmp_dir () in
  let r = get_body out in
  let raw = D.raw_path out r.sha256 in
  write_file raw "damaged gzip";
  ignore (get_body out : D.record);
  expect "a corrupted body is repaired" (D.body out r.sha256 = "abc");
  expect
    "its bytes are kept"
    (Sys.readdir (Filename.dirname raw)
     |> Array.exists (fun f ->
       read_file (Filename.concat (Filename.dirname raw) f) = "damaged gzip"));
  expect "one repair" (List.length (repairs out) = 1)
;;

(* The real transport, against a local plain-HTTP server (feeds themselves are HTTPS only). *)
let serve handler =
  let sock = Unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
  Unix.setsockopt sock Unix.SO_REUSEADDR true;
  Unix.bind sock (Unix.ADDR_INET (Unix.inet_addr_loopback, 0));
  Unix.listen sock 8;
  let port =
    match Unix.getsockname sock with
    | Unix.ADDR_INET (_, p) -> p
    | _ -> assert false
  in
  let requests = ref [] in
  let rec loop () =
    let c, _ = Unix.accept sock in
    let buf = Buffer.create 1024 in
    let chunk = Bytes.create 1024 in
    let rec head () =
      if not (contains (Buffer.contents buf) "\r\n\r\n")
      then (
        let n = Unix.read c chunk 0 1024 in
        if n > 0
        then (
          Buffer.add_subbytes buf chunk 0 n;
          head ()))
    in
    head ();
    let request = Buffer.contents buf in
    requests := request :: !requests;
    let status, headers, body = handler request in
    let reply =
      Printf.sprintf
        "HTTP/1.1 %s\r\n%sContent-Length: %d\r\nConnection: close\r\n\r\n%s"
        status
        (String.concat "" (List.map (fun h -> h ^ "\r\n") headers))
        (String.length body)
        body
    in
    ignore (Unix.write_substring c reply 0 (String.length reply) : int);
    Unix.close c;
    loop ()
  in
  ignore (Thread.create loop () : Thread.t);
  port, requests
;;

let () =
  let zipped = gzip_string "hello gzip" in
  let port, requests =
    serve (fun request ->
      let line = List.hd (String.split_on_char '\r' request) in
      if contains line "/gzip"
      then "200 OK", [ "Content-Encoding: gzip" ], zipped
      else if contains line "/redirect"
      then "302 Found", [ "Location: /plain" ], "moved"
      else if contains line "/missing"
      then "404 Not Found", [], "nope"
      else "200 OK", [], "hello")
  in
  let http = D.curl_http ~allow_http:true ~user_agent:"mm-test/1" () in
  let base = Printf.sprintf "http://127.0.0.1:%d" port in
  let r = http (base ^ "/plain?a=1") [] in
  expect "transport: a body" (r = { D.status = Some 200; body = "hello" });
  let req = List.hd !requests in
  expect
    "transport: the target"
    (String.starts_with ~prefix:"GET /plain?a=1 HTTP/1.1\r\n" req);
  expect
    "transport: the client's User-Agent"
    (contains req "\r\nUser-Agent: mm-test/1\r\n");
  expect "transport: Accept */*" (contains req "\r\nAccept: */*\r\n");
  expect
    "transport: Accept-Encoding as httpx sends it"
    (contains req "\r\nAccept-Encoding: gzip, deflate\r\n");
  ignore
    (http
       (base ^ "/plain")
       [ "User-Agent", "Name name@example.org"; "Accept", "text/csv" ]
     : D.response);
  let req = List.hd !requests in
  expect
    "transport: a credential User-Agent replaces the client's"
    (contains req "\r\nUser-Agent: Name name@example.org\r\n"
     && not (contains req "mm-test/1"));
  expect
    "transport: a declared Accept"
    (contains req "\r\nAccept: text/csv\r\n" && not (contains req "*/*"));
  expect
    "transport: gzip is undone"
    (http (base ^ "/gzip") [] = { D.status = Some 200; body = "hello gzip" });
  expect
    "transport: a redirect is recorded, not followed"
    (http (base ^ "/redirect") [] = { D.status = Some 302; body = "moved" });
  expect
    "transport: a 404 keeps its body"
    (http (base ^ "/missing") [] = { D.status = Some 404; body = "nope" });
  let closed =
    let s = Unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
    Unix.bind s (Unix.ADDR_INET (Unix.inet_addr_loopback, 0));
    let p =
      match Unix.getsockname s with
      | Unix.ADDR_INET (_, p) -> p
      | _ -> assert false
    in
    Unix.close s;
    p
  in
  raises "transport: no server is a transport error" (fun () ->
    http (Printf.sprintf "http://127.0.0.1:%d/x" closed) []);
  let https_only = D.curl_http ~user_agent:"x" () in
  raises "transport: plain HTTP is refused outside the tests" (fun () ->
    https_only (base ^ "/plain") [])
;;

let () = finish ()

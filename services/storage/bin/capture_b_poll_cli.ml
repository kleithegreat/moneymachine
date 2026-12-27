(* The Study B prospective capture workload (ops/capture-b.nix): a scheduler around
   Capture_b_poll with the one piece that touches the network, an HTTP GET over
   libcurl. Nothing runs against the network unless `run` or `once` is called. *)
open Core
module Poll = Mmfabric.Capture_b_poll

let die ?(code = 1) msg =
  eprintf "error: %s\n%!" msg;
  exit code
;;

let or_die ?code = function
  | Ok x -> x
  | Error msg -> die ?code msg
;;

let max_body = 64 * 1024 * 1024
let timeout_ms = 60_000

let ca_file () =
  Option.value (Sys.getenv "SSL_CERT_FILE") ~default:"/etc/ssl/certs/ca-certificates.crt"
;;

let stage_of_curl = function
  | Curl.CURLE_OPERATION_TIMEOUTED -> "timeout"
  | CURLE_COULDNT_RESOLVE_PROXY | CURLE_COULDNT_RESOLVE_HOST | CURLE_COULDNT_CONNECT ->
    "connect"
  | CURLE_SSL_CONNECT_ERROR
  | CURLE_SSL_PEER_CERTIFICATE
  | CURLE_SSL_CERTPROBLEM
  | CURLE_SSL_CIPHER
  | CURLE_SSL_CACERT
  | CURLE_SSL_CACERT_BADFILE
  | CURLE_USE_SSL_FAILED -> "tls"
  | CURLE_FILESIZE_EXCEEDED | CURLE_WRITE_ERROR -> "body"
  | _ -> "transfer"
;;

(* The contact identity goes only to SEC, which requires one (venue/sources.toml,
   [sec]); other hosts see the recorder's generic agent
   (venue/sources/datalayer.json). *)
let generic_agent = "moneymachine-research-recorder (read-only)"

let agent_for ~contact url =
  if String.is_prefix url ~prefix:"https://www.sec.gov/" then contact else generic_agent
;;

(* One GET: HTTPS only, no redirects, verified TLS, decoded content coding,
   bounded size and time. *)
let curl_fetch ~contact : Poll.fetch =
  fun ~url ->
  let h = Curl.init () in
  let buf = Buffer.create 65536 in
  let dates = ref [] in
  let too_large = ref false in
  let on_header line =
    (match String.lsplit2 line ~on:':' with
     | Some (name, value) when String.Caseless.equal (String.strip name) "date" ->
       dates := String.strip value :: !dates
     | _ -> ());
    String.length line
  in
  let on_write chunk =
    if Buffer.length buf + String.length chunk > max_body
    then (
      too_large := true;
      0)
    else (
      Buffer.add_string buf chunk;
      String.length chunk)
  in
  Exn.protect
    ~finally:(fun () -> Curl.cleanup h)
    ~f:(fun () ->
      Curl.set_url h url;
      Curl.set_protocols h [ Curl.CURLPROTO_HTTPS ];
      Curl.set_redirprotocols h [ Curl.CURLPROTO_HTTPS ];
      Curl.set_followlocation h false;
      Curl.set_nosignal h true;
      Curl.set_timeoutms h timeout_ms;
      Curl.set_connecttimeoutms h 15_000;
      Curl.set_sslverifypeer h true;
      Curl.set_sslverifyhost h Curl.SSLVERIFYHOST_HOSTNAME;
      Curl.set_cainfo h (ca_file ());
      Curl.set_encoding h Curl.CURL_ENCODING_ANY;
      Curl.set_useragent h (agent_for ~contact url);
      Curl.set_httpheader h [ "Expect:" ];
      Curl.set_headerfunction h on_header;
      Curl.set_writefunction h on_write;
      match Curl.perform h with
      | () ->
        Ok
          { Poll.status = Curl.get_responsecode h
          ; body = Buffer.contents buf
          ; date = List.hd !dates
          }
      | exception Curl.CurlException (code, _, msg) ->
        let reason = if !too_large then sprintf "body over %d bytes" max_body else msg in
        Error { Poll.stage = stage_of_curl code; reason })
;;

(* The contact identity lives in the cluster's keys file, never in the repo
   (venue/sources.toml, [sec]): a `SEC_USER_AGENT=...` line. *)
let user_agent_of_keys path =
  let line =
    try
      In_channel.read_lines path
      |> List.find_map ~f:(fun l ->
        match String.lsplit2 (String.strip l) ~on:'=' with
        | Some ("SEC_USER_AGENT", v) ->
          Some (String.strip v |> String.strip ~drop:(fun c -> Char.equal c '"'))
        | _ -> None)
    with
    | Sys_error msg -> die ~code:2 msg
  in
  match line with
  | Some ua
    when String.mem ua '@'
         && not
              (String.exists ua ~f:(fun c ->
                 Char.is_whitespace c && not (Char.equal c ' '))) -> ua
  | Some _ -> die ~code:2 (sprintf "SEC_USER_AGENT in %s names no contact address" path)
  | None -> die ~code:2 (sprintf "no SEC_USER_AGENT line in %s" path)
;;

let now () = Time_ns.now () |> Time_ns.to_int63_ns_since_epoch |> Int63.to_int64

let targets_param =
  let open Command.Param in
  flag
    "--target"
    (listed string)
    ~doc:"SPEC name=,kind=,every=[,window=][,days=][,lookback=],url= (repeatable)"
  |> map ~f:(fun specs ->
    let ts = List.map specs ~f:(fun s -> Poll.target_of_spec s |> or_die ~code:2) in
    (match
       List.find_a_dup ts ~compare:(fun a b -> String.compare a.Poll.name b.Poll.name)
     with
     | Some t -> die ~code:2 (sprintf "target %s given twice" t.name)
     | None -> ());
    if List.is_empty ts then die ~code:2 "no --target given";
    ts)
;;

let store_params =
  let%map_open.Command dir =
    flag
      "--dir"
      (required string)
      ~doc:"DIR capture directory (cas/, ledger.jsonl, receipts.jsonl)"
  and level = flag "--level" (optional int) ~doc:"N zstd compression level"
  and max_pages =
    flag "--max-pages" (optional_with_default 500 int) ~doc:"N page cap per sweep"
  in
  dir, level, max_pages
;;

let paths dir = dir ^/ "cas", dir ^/ "ledger.jsonl", dir ^/ "receipts.jsonl"

let print_receipts rs =
  List.iter rs ~f:(fun r ->
    print_endline (Yojson.Safe.to_string (Poll.receipt_to_yojson r)))
;;

let stop = ref false

(* Client guides put the ClinicalTrials.gov limit near 50 requests a minute per
   IP (not confirmed in its own docs); 1.5 s between pages stays under it. *)
let page_pause () = Core_unix.nanosleep 1.5 |> (ignore : float -> unit)

let run_cmd =
  Command.basic
    ~summary:
      "poll every target on its schedule until SIGTERM, logging a receipt per request"
    (let%map_open.Command targets = targets_param
     and dir, level, max_pages = store_params
     and keys =
       flag "--keys" (required string) ~doc:"FILE keys file holding SEC_USER_AGENT"
     in
     fun () ->
       let user_agent = user_agent_of_keys keys in
       let root, ledger_path, receipts_path = paths dir in
       let memory =
         Poll.memory_of_receipts (Poll.read_receipts ~path:receipts_path |> or_die)
       in
       List.iter [ Signal.term; Signal.int ] ~f:(fun s ->
         Signal.Expert.handle s (fun _ -> stop := true));
       let fetch = curl_fetch ~contact:user_agent in
       eprintf "capture-b-poll: %d targets, writing %s\n%!" (List.length targets) dir;
       while not !stop do
         List.iter targets ~f:(fun t ->
           if
             (not !stop)
             && Poll.due
                  ~last_failed:(Poll.last_failed memory ~target:t.name)
                  t
                  ~now_utc_ns:(now ())
                  ~last_start_utc_ns:(Poll.last_start memory ~target:t.name)
           then
             Poll.poll
               ~max_pages
               ~between_pages:page_pause
               ~should_stop:(fun () -> !stop)
               ?level
               ~clock:now
               ~fetch
               ~root
               ~ledger_path
               ~receipts_path
               ~memory
               t
             |> or_die
             |> print_receipts);
         if not !stop then Core_unix.sleep 1
       done;
       eprintf "capture-b-poll: stopped\n%!")
;;

let once_cmd =
  Command.basic
    ~summary:"poll the named targets once now, ignoring their schedule"
    (let%map_open.Command targets = targets_param
     and dir, level, max_pages = store_params
     and keys =
       flag "--keys" (required string) ~doc:"FILE keys file holding SEC_USER_AGENT"
     and only = anon (sequence ("NAME" %: string)) in
     fun () ->
       let user_agent = user_agent_of_keys keys in
       let root, ledger_path, receipts_path = paths dir in
       let memory =
         Poll.memory_of_receipts (Poll.read_receipts ~path:receipts_path |> or_die)
       in
       let fetch = curl_fetch ~contact:user_agent in
       List.iter only ~f:(fun n ->
         match List.find targets ~f:(fun t -> String.equal t.name n) with
         | None -> die ~code:2 (sprintf "no target %s" n)
         | Some t ->
           Poll.poll
             ~max_pages
             ~between_pages:page_pause
             ?level
             ~clock:now
             ~fetch
             ~root
             ~ledger_path
             ~receipts_path
             ~memory
             t
           |> or_die
           |> print_receipts))
;;

let plan_cmd =
  Command.basic
    ~summary:"check the target specs and print them back, one per line (no network)"
    (let%map_open.Command targets = targets_param in
     fun () -> List.iter targets ~f:(fun t -> print_endline (Poll.target_to_spec t)))
;;

let gaps_cmd =
  Command.basic
    ~summary:"report stretches of active schedule with no successful receipt (no network)"
    (let%map_open.Command targets = targets_param
     and receipts = flag "--receipts" (required string) ~doc:"PATH receipt log"
     and from_ = flag "--from" (required string) ~doc:"TS ISO-8601 start"
     and to_ = flag "--to" (required string) ~doc:"TS ISO-8601 end"
     and tolerance =
       flag
         "--tolerance"
         (optional_with_default 2 int)
         ~doc:"K allowed multiples of every"
     in
     fun () ->
       let ts s = Mmfabric.Capture_b.parse_timestamp_utc_ns s |> or_die ~code:2 in
       let from_utc_ns = ts from_
       and to_utc_ns = ts to_ in
       let receipts = Poll.read_receipts ~path:receipts |> or_die in
       List.iter targets ~f:(fun t ->
         Poll.gaps ~tolerance t ~receipts ~from_utc_ns ~to_utc_ns
         |> List.iter ~f:(fun g ->
           print_endline (Yojson.Safe.to_string (Poll.gap_to_yojson g)))))
;;

let () =
  Command_unix.run
    ~version:"0.1.0"
    (Command.group
       ~summary:"Study B prospective capture: scheduled fetches with receipt logging"
       [ "run", run_cmd; "once", once_cmd; "plan", plan_cmd; "gaps", gaps_cmd ])
;;

(* The multi-source data layer recorder (ingest/datalayer.py, wiki/systems/ingest-ocaml.md): polls each feed
   of [venue/sources/datalayer.json] on its cadence and keeps every response body gzip-compressed under
   [<out_dir>/raw/<sha256 of the body>.gz] beside a day-JSONL poll log
   [{"feed", "url", "sent", "recv", "status", "sha256", "bytes"}]. A body is on disk before its row. A stored
   body is checked before it is reused: a damaged one is moved aside, never deleted, and rewritten, on a
   day-JSONL [repairs] log. A feed whose file name changes per release declares [discover]; transient
   failures on the discovered URL are retried on later ticks up to [max_discover_retries] times. A feed may
   declare [auth]: the value from [.keys.env] is sent as that query parameter or header, never logged, and
   replaced by [<credential>] in the stored body before it is hashed. *)

let feeds_path = "venue/sources/datalayer.json"
let keys_path = ".keys.env"
let redacted = "<credential>"
let tick = 60.

(* Seconds after each poll, so a burst of due feeds never hammers one host. *)
let spacing = 1.
let retry_statuses = [ None; Some 404; Some 429; Some 500; Some 502; Some 503; Some 504 ]
let max_discover_retries = 10

exception Invalid_url of string

type auth =
  | Param of string * string (* parameter, environment name *)
  | Header of string * string

type discover =
  { index_url : string
  ; pattern : string
  ; template : string
  }

type feed =
  { name : string
  ; every_h : float option
  ; url : string option
  ; discover : discover option
  ; accept : string option
  ; auth : auth option
  }

type spec =
  { user_agent : string
  ; feeds : feed list
  }

type response =
  { status : int option
  ; body : string
  }

(* One GET: the URL and the request's own headers; [Transport_error] when no response arrived. *)
type http = string -> (string * string) list -> response

exception Transport_error of string

type record =
  { feed : string
  ; url : string
  ; sent : int
  ; recv : int
  ; status : int option
  ; sha256 : string
  ; bytes : int
  }

type ctx =
  { http : http
  ; out_dir : string
  ; now : unit -> int
  }

let record_json r : Yojson.Safe.t =
  `Assoc
    [ "feed", `String r.feed
    ; "url", `String r.url
    ; "sent", `Int r.sent
    ; "recv", `Int r.recv
    ; "status", Option.fold ~none:`Null ~some:(fun s -> `Int s) r.status
    ; "sha256", `String r.sha256
    ; "bytes", `Int r.bytes
    ]
;;

(* [urllib.parse.urlsplit]'s scheme and hostname, as datalayer.py checks them. *)
let validate_url name url =
  let bad () =
    raise
      (Invalid_url
         (Printf.sprintf "%s: invalid or non-HTTPS url %s" name (Pyjson.repr_string url)))
  in
  match String.index_opt url ':' with
  | None -> bad ()
  | Some i ->
    if String.lowercase_ascii (String.sub url 0 i) <> "https" then bad ();
    let rest = String.sub url (i + 1) (String.length url - i - 1) in
    if not (String.starts_with ~prefix:"//" rest) then bad ();
    let rest = String.sub rest 2 (String.length rest - 2) in
    let stop =
      String.fold_left
        (fun (j, found) c ->
           if found || c = '/' || c = '?' || c = '#' then j, true else j + 1, false)
        (0, false)
        rest
      |> fst
    in
    let netloc = String.sub rest 0 stop in
    let hostport =
      match String.rindex_opt netloc '@' with
      | Some k -> String.sub netloc (k + 1) (String.length netloc - k - 1)
      | None -> netloc
    in
    let host =
      if String.starts_with ~prefix:"[" hostport
      then (
        match String.index_opt hostport ']' with
        | Some k -> String.sub hostport 1 (k - 1)
        | None -> bad ())
      else (
        match String.index_opt hostport ':' with
        | Some k -> String.sub hostport 0 k
        | None -> hostport)
    in
    if host = "" then bad ()
;;

let member k = function
  | `Assoc kv -> List.assoc_opt k kv
  | _ -> None
;;

let string_field what k j =
  match member k j with
  | Some (`String s) -> s
  | _ -> failwith (Printf.sprintf "%s: field %S must be a string" what k)
;;

let opt_string k j =
  match member k j with
  | Some (`String s) -> Some s
  | _ -> None
;;

let feed_of_json j =
  let name = string_field "feed" "name" j in
  let discover =
    Option.map
      (fun d ->
         { index_url = string_field name "url" d
         ; pattern = string_field name "pattern" d
         ; template = string_field name "template" d
         })
      (member "discover" j)
  in
  let auth =
    Option.map
      (fun a ->
         let env = string_field name "env" a in
         match opt_string "param" a with
         | Some p -> Param (p, env)
         | None -> Header (string_field name "header" a, env))
      (member "auth" j)
  in
  let every_h =
    match member "every_h" j with
    | Some (`Int i) -> Some (float_of_int i)
    | Some (`Float f) -> Some f
    | _ -> None
  in
  let url = if Option.is_some discover then None else Some (string_field name "url" j) in
  { name; every_h; url; discover; accept = opt_string "accept" j; auth }
;;

(* The declared feeds, each validated as a well-formed HTTPS endpoint. *)
let feeds ?(path = feeds_path) () =
  let j = Yojson.Safe.from_file path in
  let feeds =
    match member "feeds" j with
    | Some (`List l) -> List.map feed_of_json l
    | _ -> failwith (path ^ ": no feeds")
  in
  List.iter
    (fun f ->
       match f.discover, f.url with
       | Some d, _ -> validate_url f.name d.index_url
       | None, Some u -> validate_url f.name u
       | None, None -> ())
    feeds;
  { user_agent = string_field path "user_agent" j; feeds }
;;

(* The [.keys.env] values, by name. *)
let secrets ?(path = keys_path) () =
  if not (Sys.file_exists path)
  then []
  else
    In_channel.with_open_bin path In_channel.input_all
    |> String.split_on_char '\n'
    |> List.map String.trim
    |> List.filter (fun l -> l <> "" && not (String.starts_with ~prefix:"#" l))
    |> List.map (fun l ->
      match String.index_opt l '=' with
      | Some i -> String.sub l 0 i, String.sub l (i + 1) (String.length l - i - 1)
      | None -> failwith (path ^ ": a line without '='"))
    (* Later lines win, as in the Python dict. *)
    |> List.rev
    |> List.fold_left
         (fun acc (k, v) -> if List.mem_assoc k acc then acc else (k, v) :: acc)
         []
;;

(* (query parameters, headers) carrying the feed's declared credential. *)
let credentials feed keys =
  match feed.auth with
  | None -> [], []
  | Some ((Param (p, env) | Header (p, env)) as a) ->
    let value =
      match List.assoc_opt env keys with
      | Some v -> v
      | None -> failwith (Printf.sprintf "%s: no key %s" feed.name env)
    in
    (match a with
     | Param _ -> [ p, value ], []
     | Header _ -> [], [ p, value ])
;;

let raw_dir out_dir = Filename.concat out_dir "raw"
let raw_path out_dir digest = Filename.concat (raw_dir out_dir) (digest ^ ".gz")

let gunzip path =
  let ic = Gzip.open_in path in
  Fun.protect
    ~finally:(fun () -> Gzip.close_in ic)
    (fun () ->
       let buf = Buffer.create 65536 in
       let chunk = Bytes.create 65536 in
       let rec go () =
         let n = Gzip.input ic chunk 0 65536 in
         if n > 0
         then (
           Buffer.add_subbytes buf chunk 0 n;
           go ())
       in
       go ();
       Buffer.contents buf)
;;

(* A recorded response body by its sha256. *)
let body out_dir digest = gunzip (raw_path out_dir digest)

(* Whether a stored body decompresses to [content]. *)
let intact raw content =
  match gunzip raw with
  | s -> s = content
  | exception (Gzip.Error _ | End_of_file | Sys_error _) -> false
;;

let sha256_hex s = Digestif.SHA256.(to_hex (digest_string s))

(* Move a damaged body aside, its bytes kept under their own hash, so its content can be written again. The
   repair is on the record before the move, so a kill between them leaves the body damaged in place and the
   next poll repairs it again. *)
let quarantine ctx raw name url =
  let t = ctx.now () in
  let bad = In_channel.with_open_bin raw In_channel.input_all in
  let damaged = sha256_hex bad in
  let kept = Printf.sprintf "%s.damaged-%s" (Filename.basename raw) damaged in
  Live.append
    ctx.out_dir
    "repairs"
    t
    (`Assoc
        [ "t", `Int t
        ; "feed", `String name
        ; "url", `String url
        ; "sha256", `String (Filename.chop_suffix (Filename.basename raw) ".gz")
        ; "kept", `String kept
        ; "damaged_sha256", `String damaged
        ; "bytes", `Int (String.length bad)
        ]);
  Unix.rename raw (Filename.concat (Filename.dirname raw) kept)
;;

(* Each feed's last scheduled poll time, ignoring later retry attempts on indexed feeds. *)
let last_polls out_dir =
  let last = Hashtbl.create 64 in
  let indexed = Hashtbl.create 4 in
  List.iter
    (fun p ->
       match member "feed" p, member "sent" p with
       | Some (`String feed), Some (`Int sent) ->
         if String.ends_with ~suffix:"/index" feed
         then (
           let base = String.sub feed 0 (String.length feed - 6) in
           Hashtbl.replace indexed base ();
           Hashtbl.replace last base sent)
         else if not (Hashtbl.mem indexed feed)
         then Hashtbl.replace last feed sent
       | _ -> failwith "a poll row without its feed or sent time")
    (Live.read out_dir "datalayer");
  last
;;

let replace_all s ~sub ~by =
  if sub = ""
  then s
  else (
    let b = Buffer.create (String.length s) in
    let n = String.length s
    and m = String.length sub in
    let rec go i =
      if i > n - m
      then Buffer.add_substring b s i (n - i)
      else if String.sub s i m = sub
      then (
        Buffer.add_string b by;
        go (i + m))
      else (
        Buffer.add_char b s.[i];
        go (i + 1))
    in
    go 0;
    Buffer.contents b)
;;

let mkdir_p dir =
  let rec go d =
    if not (Sys.file_exists d)
    then (
      go (Filename.dirname d);
      try Unix.mkdir d 0o755 with
      | Unix.Unix_error (Unix.EEXIST, _, _) -> ())
  in
  go dir
;;

let write_gzip_durably path content =
  let gz = Gzip.open_out ~level:9 path in
  (match Gzip.output_substring gz content 0 (String.length content) with
   | () -> Gzip.close_out gz
   | exception e ->
     (try Gzip.close_out gz with
      | Sys_error _ | Gzip.Error _ -> ());
     raise e);
  let fd = Unix.openfile path [ Unix.O_WRONLY; Unix.O_CLOEXEC ] 0o644 in
  Fun.protect ~finally:(fun () -> Unix.close fd) (fun () -> Unix.fsync fd)
;;

(* One GET of [url], logged and stored without the credential [auth] adds. *)
let get ctx name url accept (params, headers) =
  let sent = ctx.now () in
  let target = Httpq.merge_params url params in
  let request_headers =
    headers @ Option.fold ~none:[] ~some:(fun a -> [ "Accept", a ]) accept
  in
  let { status; body } =
    match ctx.http target request_headers with
    | r -> r
    | exception Transport_error e -> { status = None; body = e }
  in
  let body =
    List.fold_left
      (fun b (_, secret) -> replace_all b ~sub:secret ~by:redacted)
      body
      (params @ headers)
  in
  let digest = sha256_hex body in
  let raw = raw_path ctx.out_dir digest in
  if Sys.file_exists raw && not (intact raw body) then quarantine ctx raw name url;
  if not (Sys.file_exists raw)
  then (
    mkdir_p (raw_dir ctx.out_dir);
    let tmp = Filename.concat (raw_dir ctx.out_dir) (digest ^ ".tmp") in
    write_gzip_durably tmp body;
    Unix.rename tmp raw);
  let r =
    { feed = name
    ; url
    ; sent
    ; recv = ctx.now ()
    ; status
    ; sha256 = digest
    ; bytes = String.length body
    }
  in
  Live.append ctx.out_dir "datalayer" sent (record_json r);
  r
;;

(* [str.format] of a one-field template; a group that took no part is Python's [None]. *)
let fill template group =
  match String.split_on_char '{' template with
  | [ before; after ] when String.starts_with ~prefix:"}" after ->
    before ^ group ^ String.sub after 1 (String.length after - 1)
  | _ -> failwith (Printf.sprintf "template %S must hold exactly one {}" template)
;;

(* Python decodes the index with [errors="replace"] before searching it. *)
let decode_replace s =
  let b = Buffer.create (String.length s) in
  let rec go i =
    if i < String.length s
    then (
      let d = String.get_utf_8_uchar s i in
      Buffer.add_utf_8_uchar b (Uchar.utf_decode_uchar d);
      go (i + Uchar.utf_decode_length d))
  in
  go 0;
  Buffer.contents b
;;

(* Fetch the feed once (its index first, if it declares one); returns the last record. *)
let poll ?keys ctx feed =
  let auth =
    credentials
      feed
      (match keys with
       | Some k -> k
       | None -> secrets ())
  in
  match feed.discover, feed.url with
  | None, Some url -> get ctx feed.name url feed.accept auth
  | None, None -> failwith (feed.name ^ ": no url")
  | Some d, _ ->
    let index = get ctx (feed.name ^ "/index") d.index_url None auth in
    let re = Re.compile (Re.Perl.re d.pattern) in
    let found = Re.exec_opt re (decode_replace (body ctx.out_dir index.sha256)) in
    (match found with
     | Some m when index.status = Some 200 ->
       let group = Option.value (Re.Group.get_opt m 1) ~default:"None" in
       let url = fill d.template group in
       validate_url feed.name url;
       get ctx feed.name url feed.accept auth
     | _ -> index)
;;

type pending = (string, string * int) Hashtbl.t

(* Poll [feed] once and track transient failures on discovered releases in [pending]. *)
let poll_with_retries ctx keys (pending : pending) feed =
  let r = poll ~keys ctx feed in
  if Option.is_some feed.discover && r.feed = feed.name
  then
    if List.mem r.status retry_statuses && max_discover_retries > 0
    then Hashtbl.replace pending feed.name (r.url, max_discover_retries)
    else Hashtbl.remove pending feed.name;
  r
;;

type stop =
  { is_set : unit -> bool
  ; wait : float -> bool
  }

(* Retry pending discovered URLs once for feeds not polled in the current tick. *)
let retry_pending ?(polled = []) ?stop ctx keys (pending : pending) held =
  if Hashtbl.length pending > 0
  then (
    let rec go = function
      | [] -> ()
      | _ when Option.fold ~none:false ~some:(fun s -> s.is_set ()) stop -> ()
      | f :: rest ->
        (match Hashtbl.find_opt pending f.name with
         | Some _ when List.mem f.name polled -> ()
         | None -> ()
         | Some (_, left) when left <= 0 -> Hashtbl.remove pending f.name
         | Some (url, left) ->
           validate_url f.name url;
           let r = get ctx f.name url f.accept (credentials f keys) in
           if (not (List.mem r.status retry_statuses)) || left <= 1
           then Hashtbl.remove pending f.name
           else Hashtbl.replace pending f.name (url, left - 1);
           Option.iter (fun s -> ignore (s.wait spacing : bool)) stop);
        go rest
    in
    go held)
;;

(* The polling loop over [spec]'s feeds that have their keys, until [stop]. *)
let run ctx stop spec keys =
  let held =
    List.filter
      (fun f ->
         match f.auth with
         | None -> true
         | Some (Param (_, env) | Header (_, env)) -> List.mem_assoc env keys)
      spec.feeds
  in
  print_endline
    ("not polled here, no key: "
     ^ Pyjson.repr_list
         (List.filter_map
            (fun f -> if List.memq f held then None else Some f.name)
            spec.feeds));
  let last = last_polls ctx.out_dir in
  let pending : pending = Hashtbl.create 4 in
  while not (stop.is_set ()) do
    let polled = ref [] in
    let rec each = function
      | [] -> ()
      | _ when stop.is_set () -> ()
      | f :: rest ->
        let every_h =
          match f.every_h with
          | Some h -> h
          | None -> failwith (f.name ^ ": no every_h")
        in
        let since = ctx.now () - Option.value (Hashtbl.find_opt last f.name) ~default:0 in
        if float_of_int since >= every_h *. 3_600_000.
        then (
          Hashtbl.replace last f.name (poll_with_retries ctx keys pending f).sent;
          polled := f.name :: !polled;
          ignore (stop.wait spacing : bool));
        each rest
    in
    each held;
    retry_pending ~polled:!polled ~stop ctx keys pending held;
    ignore (stop.wait tick : bool)
  done
;;

let ca_file () =
  Option.value
    (Sys.getenv_opt "SSL_CERT_FILE")
    ~default:"/etc/ssl/certs/ca-certificates.crt"
;;

let has_header name headers =
  List.exists
    (fun (k, _) -> String.lowercase_ascii k = String.lowercase_ascii name)
    headers
;;

(* The transport httpx gave datalayer.py: HTTPS over HTTP/1.1, redirects not followed, 120 s connect and
   read timeouts, the client's User-Agent unless the request carries one, [Accept: */*] unless the feed
   declares one, gzip and deflate accepted and undone so that the stored body is the entity. *)
let curl_http ?(allow_http = false) ~user_agent () : http =
  fun url headers ->
  let h = Curl.init () in
  Fun.protect
    ~finally:(fun () -> Curl.cleanup h)
    (fun () ->
       let buf = Buffer.create 65536 in
       let headers =
         (if has_header "User-Agent" headers then [] else [ "User-Agent", user_agent ])
         @ (if has_header "Accept" headers then [] else [ "Accept", "*/*" ])
         @ headers
       in
       Curl.set_url h url;
       (* Plain HTTP only for the tests' local server: every feed URL is validated as HTTPS. *)
       Curl.set_protocols
         h
         (Curl.CURLPROTO_HTTPS :: (if allow_http then [ Curl.CURLPROTO_HTTP ] else []));
       Curl.set_httpversion h Curl.HTTP_VERSION_1_1;
       Curl.set_followlocation h false;
       Curl.set_nosignal h true;
       Curl.set_connecttimeout h 120;
       Curl.set_lowspeedlimit h 1;
       Curl.set_lowspeedtime h 120;
       Curl.set_sslverifypeer h true;
       Curl.set_sslverifyhost h Curl.SSLVERIFYHOST_HOSTNAME;
       Curl.set_cainfo h (ca_file ());
       Curl.set_encoding h Curl.CURL_ENCODING_GZIP;
       Curl.set_httpheader
         h
         (("Accept-Encoding: gzip, deflate"
           :: List.map (fun (k, v) -> k ^ ": " ^ v) headers)
          @ [ "Expect:" ]);
       Curl.set_writefunction h (fun s ->
         Buffer.add_string buf s;
         String.length s);
       match Curl.perform h with
       | () -> { status = Some (Curl.get_responsecode h); body = Buffer.contents buf }
       | exception Curl.CurlException (code, n, msg) ->
         raise
           (Transport_error
              (Printf.sprintf "CurlException(%d, %S, %S)" n (Curl.strerror code) msg)))
;;

(* The recorder: hold [out_dir]'s writer lock and poll until SIGTERM. *)
let main ?(feeds_path = feeds_path) ?(keys_path = keys_path) out_dir =
  let r = Live.recording out_dir in
  let spec = feeds ~path:feeds_path () in
  let keys = secrets ~path:keys_path () in
  let ctx =
    { http = curl_http ~user_agent:spec.user_agent (); out_dir; now = Live.now_ms }
  in
  run ctx { is_set = (fun () -> Live.stopped r); wait = Live.wait r } spec keys
;;

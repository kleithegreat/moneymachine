(* GEFS TMAX capture core with client receipt-time logging (Study D prerequisite).

   S3 Last-Modified is the server's object write time. A forecast is only usable
   from the moment its bytes are in hand on our side, so every capture records the
   local clock around each HTTP exchange, the server Date header as an
   independent clock check, and the raw bytes (content-addressed) behind every
   claim. Records go to an append-only, hash-chained JSONL ledger.

   The network sits behind [transport]. Only the synthetic S3 server below is
   implemented: live capture needs Study D to be reopened and a recording host
   approved. See wiki/research/weather-markets/index.md. *)

(* ---------- Time: integer milliseconds since the Unix epoch, UTC ---------- *)

let days_from_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let mp = (m + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

let civil_from_days z =
  let z = z + 719468 in
  let era = (if z >= 0 then z else z - 146096) / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let y = yoe + (era * 400) in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let d = doy - (((153 * mp) + 2) / 5) + 1 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  (if m <= 2 then y + 1 else y), m, d
;;

let ms_of_civil ~y ~mo ~d ~h ~mi ~s =
  ((((((days_from_civil y mo d * 24) + h) * 60) + mi) * 60) + s) * 1000
;;

(* Floor division so pre-1970 instants still map to the right day. *)
let fdiv a b = if a >= 0 then a / b else -((-a + b - 1) / b)
let ceil_div a b = -(fdiv (-a) b)
let ceil_s_of_ms ms = ceil_div ms 1000

let split_ms ms =
  let days = fdiv ms 86_400_000 in
  let rem = ms - (days * 86_400_000) in
  let y, mo, d = civil_from_days days in
  days, y, mo, d, rem / 3_600_000, rem / 60_000 mod 60, rem / 1000 mod 60, rem mod 1000
;;

let iso_of_ms ms =
  let _, y, mo, d, h, mi, s, frac = split_ms ms in
  Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ" y mo d h mi s frac
;;

let weekdays = [| "Sun"; "Mon"; "Tue"; "Wed"; "Thu"; "Fri"; "Sat" |]

let months =
  [| "Jan"; "Feb"; "Mar"; "Apr"; "May"; "Jun"; "Jul"; "Aug"; "Sep"; "Oct"; "Nov"; "Dec" |]
;;

(* RFC 7231 IMF-fixdate, the form S3 uses for Date and Last-Modified. *)
let http_date_of_ms ms =
  let days, y, mo, d, h, mi, s, _ = split_ms ms in
  let wd = ((days mod 7) + 7 + 4) mod 7 in
  Printf.sprintf
    "%s, %02d %s %04d %02d:%02d:%02d GMT"
    weekdays.(wd)
    d
    months.(mo - 1)
    y
    h
    mi
    s
;;

let index_of arr x =
  let rec go i =
    if i >= Array.length arr then None else if arr.(i) = x then Some i else go (i + 1)
  in
  go 0
;;

let valid_civil y mo d =
  mo >= 1
  && mo <= 12
  && d >= 1
  && d <= 31
  && civil_from_days (days_from_civil y mo d) = (y, mo, d)
;;

(* Exactly [width] ASCII digits; rejects signs, "0x", and "_" that
   [int_of_string] would accept. *)
let digits ~width str =
  if String.length str = width && String.for_all (fun c -> c >= '0' && c <= '9') str
  then Some (int_of_string str)
  else None
;;

let ms_of_http_date str =
  let fail () = Error (Printf.sprintf "unparseable HTTP date %S" str) in
  match String.split_on_char ' ' (String.trim str) with
  | [ wd; dd; mon; yyyy; hms; "GMT" ] ->
    (match
       ( index_of weekdays (String.sub wd 0 (max 0 (String.length wd - 1)))
       , digits ~width:2 dd
       , index_of months mon
       , digits ~width:4 yyyy
       , String.split_on_char ':' hms )
     with
     | Some wdi, Some d, Some moi, Some y, [ hh; mm; ss ]
       when String.length wd = 4 && wd.[3] = ',' && valid_civil y (moi + 1) d ->
       (match digits ~width:2 hh, digits ~width:2 mm, digits ~width:2 ss with
        | Some h, Some mi, Some s when h < 24 && mi < 60 && s < 60 ->
          let days = days_from_civil y (moi + 1) d in
          if ((days mod 7) + 7 + 4) mod 7 <> wdi
          then Error (Printf.sprintf "weekday does not match date in %S" str)
          else Ok (ms_of_civil ~y ~mo:(moi + 1) ~d ~h ~mi ~s)
        | _ -> fail ())
     | _ -> fail ())
  | _ -> fail ()
;;

(* ---------- Targets ---------- *)

let bucket_url = "https://noaa-gefs-pds.s3.amazonaws.com/"
let license_tag = "NOAA NODD open data; attribution requested; unaltered bytes"
let all_members = "gec00" :: List.init 30 (fun i -> Printf.sprintf "gep%02d" (i + 1))

type cycle =
  { date : string (* YYYYMMDD *)
  ; hour : int (* 0, 6, 12 or 18 UTC *)
  }

type target =
  { cycle : cycle
  ; member : string
  ; fhour : int
  }

let cycle_start_ms c =
  let y = int_of_string (String.sub c.date 0 4) in
  let mo = int_of_string (String.sub c.date 4 2) in
  let d = int_of_string (String.sub c.date 6 2) in
  ms_of_civil ~y ~mo ~d ~h:c.hour ~mi:0 ~s:0
;;

let parse_cycle ~date ~hour =
  let digits = String.for_all (fun ch -> ch >= '0' && ch <= '9') date in
  if String.length date <> 8 || not digits
  then Error (Printf.sprintf "cycle date %S is not YYYYMMDD" date)
  else if not (List.mem hour [ 0; 6; 12; 18 ])
  then Error (Printf.sprintf "cycle hour %d is not one of 00/06/12/18" hour)
  else (
    let y = int_of_string (String.sub date 0 4) in
    let mo = int_of_string (String.sub date 4 2) in
    let d = int_of_string (String.sub date 6 2) in
    if valid_civil y mo d
    then Ok { date; hour }
    else Error (Printf.sprintf "cycle date %S is not a calendar date" date))
;;

let cycle_tag c = Printf.sprintf "%s%02d" c.date c.hour

(* The .idx object is literally the GRIB2 object's key plus ".idx". *)
let grib_key t =
  Printf.sprintf
    "gefs.%s/%02d/atmos/pgrb2sp25/%s.t%02dz.pgrb2s.0p25.f%03d"
    t.cycle.date
    t.cycle.hour
    t.member
    t.cycle.hour
    t.fhour
;;

let idx_key t = grib_key t ^ ".idx"

let plan ~cycle ~members ~fhours =
  List.concat_map
    (fun fhour -> List.map (fun member -> { cycle; member; fhour }) members)
    fhours
;;

(* Forward window [2026-11-01, 2027-01-31) is sealed. A cycle is refused when any
   instant from its issue time to its last valid hour falls in that window. *)
let protected_start_ms = ms_of_civil ~y:2026 ~mo:11 ~d:1 ~h:0 ~mi:0 ~s:0
let protected_end_ms = ms_of_civil ~y:2027 ~mo:1 ~d:31 ~h:0 ~mi:0 ~s:0

let check_unprotected ~cycle ~max_fhour =
  let lo = cycle_start_ms cycle in
  let hi = lo + (max_fhour * 3_600_000) in
  if hi >= protected_start_ms && lo < protected_end_ms
  then
    Error
      (Printf.sprintf
         "cycle %s (valid to %s) touches the sealed forward window [2026-11-01, \
          2027-01-31)"
         (cycle_tag cycle)
         (iso_of_ms hi))
  else Ok ()
;;

(* ---------- Transport ---------- *)

type meth =
  | Get
  | Head

type request =
  { meth : meth
  ; url : string
  ; range : (int * int) option (* inclusive byte range *)
  ; if_match : string option
  }

type response =
  { status : int
  ; headers : (string * string) list (* names lower-cased *)
  ; body : string
  }

(* [sent_ms] is read just before the request leaves and [done_ms] just after the
   last body byte arrives, both from [clock_source]. *)
type exchange =
  { req : request
  ; sent_ms : int
  ; done_ms : int
  ; result : (response, string) result
  }

type transport =
  { clock_source : string
  ; now_ms : unit -> int
  ; sleep_until_ms : int -> unit
  ; perform : request -> exchange
  }

let header r name = List.assoc_opt name r.headers

(* ---------- Synthetic S3 server ---------- *)

module Synthetic = struct
  type obj =
    { key : string
    ; body : string
    ; published_ms : int (* object becomes visible; Last-Modified is this, truncated *)
    ; etag : string
    }

  type fault =
    | Replace of
        { key : string
        ; at_ms : int
        ; body : string
        }
      (* a newer object version appears at [at_ms] *)
    | Corrupt_range of { key : string } (* range GETs on [key] return flipped bytes *)
    | Server_error of
        { key : string
        ; count : int
        }
      (* first [count] requests on [key] return 503 *)
    | Drop_header of
        { key : string
        ; name : string
        }
  (* responses for [key] omit header [name] *)

  type t =
    { mutable clock_ms : int
    ; mutable objects : obj list
    ; mutable faults : fault list
    ; server_skew_ms : int (* server clock minus client clock *)
    ; base_latency_ms : int
    ; bytes_per_ms : int
    ; errors_served : (string, int) Hashtbl.t
    }

  let etag_of body = "\"" ^ Digest.to_hex (Digest.string body) ^ "\""

  let make
        ?(server_skew_ms = 0)
        ?(base_latency_ms = 40)
        ?(bytes_per_ms = 20_000)
        ~start_ms
        objects
        faults
    =
    { clock_ms = start_ms
    ; objects
    ; faults
    ; server_skew_ms
    ; base_latency_ms
    ; bytes_per_ms
    ; errors_served = Hashtbl.create 8
    }
  ;;

  let obj ~key ~body ~published_ms = { key; body; published_ms; etag = etag_of body }

  let key_of_url url =
    let n = String.length bucket_url in
    if String.length url > n && String.sub url 0 n = bucket_url
    then Some (String.sub url n (String.length url - n))
    else None
  ;;

  (* Latest visible version of [key] at server time [now]. *)
  let visible t key now =
    let base = List.find_opt (fun o -> o.key = key && o.published_ms <= now) t.objects in
    List.fold_left
      (fun acc f ->
         match f with
         | Replace r when r.key = key && r.at_ms <= now ->
           Some (obj ~key ~body:r.body ~published_ms:r.at_ms)
         | _ -> acc)
      base
      t.faults
  ;;

  let s3_error status code =
    { status; headers = [ "content-type", "application/xml" ]; body = code }
  ;;

  let serve_raw t (req : request) =
    let now = t.clock_ms + t.server_skew_ms in
    let date = [ "date", http_date_of_ms now ] in
    let with_date r = { r with headers = date @ r.headers } in
    match key_of_url req.url with
    | None -> with_date (s3_error 400 "InvalidURI")
    | Some key ->
      let injected =
        List.exists
          (function
            | Server_error e when e.key = key ->
              let n = Option.value ~default:0 (Hashtbl.find_opt t.errors_served key) in
              if n < e.count
              then (
                Hashtbl.replace t.errors_served key (n + 1);
                true)
              else false
            | _ -> false)
          t.faults
      in
      if injected
      then with_date (s3_error 503 "SlowDown")
      else (
        match visible t key now with
        | None -> with_date (s3_error 404 "NoSuchKey")
        | Some o ->
          let meta =
            [ "last-modified", http_date_of_ms o.published_ms
            ; "etag", o.etag
            ; "accept-ranges", "bytes"
            ]
          in
          let size = String.length o.body in
          (match req.if_match with
           | Some e when e <> o.etag -> with_date (s3_error 412 "PreconditionFailed")
           | _ ->
             (match req.meth, req.range with
              | Head, _ ->
                with_date
                  { status = 200
                  ; headers = ("content-length", string_of_int size) :: meta
                  ; body = ""
                  }
              | Get, None ->
                with_date
                  { status = 200
                  ; headers = ("content-length", string_of_int size) :: meta
                  ; body = o.body
                  }
              | Get, Some (a, b) ->
                if a < 0 || a > b || a >= size
                then with_date (s3_error 416 "InvalidRange")
                else (
                  let b = min b (size - 1) in
                  let part = String.sub o.body a (b - a + 1) in
                  let part =
                    if
                      List.exists
                        (function
                          | Corrupt_range c -> c.key = key
                          | _ -> false)
                        t.faults
                    then String.map (fun c -> Char.chr (Char.code c lxor 0xff)) part
                    else part
                  in
                  with_date
                    { status = 206
                    ; headers =
                        ("content-length", string_of_int (String.length part))
                        :: ("content-range", Printf.sprintf "bytes %d-%d/%d" a b size)
                        :: meta
                    ; body = part
                    }))))
  ;;

  let serve t (req : request) =
    let r = serve_raw t req in
    match key_of_url req.url with
    | None -> r
    | Some key ->
      let dropped =
        List.filter_map
          (function
            | Drop_header d when d.key = key -> Some d.name
            | _ -> None)
          t.faults
      in
      { r with headers = List.filter (fun (n, _) -> not (List.mem n dropped)) r.headers }
  ;;

  let transport t =
    let perform req =
      let sent_ms = t.clock_ms in
      (* The server answers half-way through the round trip. *)
      t.clock_ms <- t.clock_ms + (t.base_latency_ms / 2);
      let resp = serve t req in
      t.clock_ms
      <- t.clock_ms
         + (t.base_latency_ms - (t.base_latency_ms / 2))
         + (String.length resp.body / t.bytes_per_ms);
      { req; sent_ms; done_ms = t.clock_ms; result = Ok resp }
    in
    { clock_source = "synthetic"
    ; now_ms = (fun () -> t.clock_ms)
    ; sleep_until_ms = (fun ms -> if ms > t.clock_ms then t.clock_ms <- ms)
    ; perform
    }
  ;;
end

(* ---------- Synthetic GRIB2 fixtures ---------- *)

(* Minimal GRIB2 framing: section 0 ("GRIB", reserved, discipline, edition 2,
   64-bit big-endian total length), deterministic filler, and "7777". Only the
   framing is meaningful; nothing decodes the filler. *)
let grib2_message ~seed ~len =
  if len < 20 then invalid_arg "grib2_message: len < 20";
  let b = Bytes.make len '\000' in
  Bytes.blit_string "GRIB" 0 b 0 4;
  Bytes.set b 7 '\002';
  for i = 0 to 7 do
    Bytes.set b (8 + i) (Char.chr ((len lsr (8 * (7 - i))) land 0xff))
  done;
  let state = ref (seed land 0x3fffffff) in
  for i = 16 to len - 5 do
    state := ((!state * 1103515245) + 12345) land 0x3fffffff;
    Bytes.set b i (Char.chr ((!state lsr 16) land 0xff))
  done;
  Bytes.blit_string "7777" 0 b (len - 4) 4;
  Bytes.to_string b
;;

(* Checks one complete GRIB2 message: start/end markers, edition, and declared
   total length equal to the bytes received. *)
let check_grib2_message s =
  let n = String.length s in
  if n < 20
  then Error (Printf.sprintf "GRIB2 slice too short (%d bytes)" n)
  else if String.sub s 0 4 <> "GRIB"
  then Error "GRIB2 slice does not start with \"GRIB\""
  else if Char.code s.[7] <> 2
  then Error (Printf.sprintf "GRIB edition %d, expected 2" (Char.code s.[7]))
  else if String.sub s (n - 4) 4 <> "7777"
  then Error "GRIB2 slice does not end with \"7777\""
  else (
    (* Section 0 carries an unsigned 64-bit length: decode it as Int64 so a high
       bit cannot be shifted out of OCaml's 63-bit int. *)
    let declared = ref 0L in
    for i = 8 to 15 do
      declared
      := Int64.logor (Int64.shift_left !declared 8) (Int64.of_int (Char.code s.[i]))
    done;
    if !declared <> Int64.of_int n
    then
      Error
        (Printf.sprintf "GRIB2 declared length %Lu but slice has %d bytes" !declared n)
    else Ok ())
;;

(* A GRIB2 object and its .idx, with offsets taken from the actual message
   boundaries. Message layout follows the real pgrb2s files around TMAX (message
   13): TMP, TMAX, TMIN, DPT. *)
let synthetic_grib_and_idx ?(lengths = [ 900; 1400; 1300; 700 ]) ~seed t =
  let range_s =
    match Gefs_idx.expected_fcst_range t.fhour with
    | Ok s -> s
    | Error _ -> Printf.sprintf "%d-%d hour max fcst" (t.fhour - 6) t.fhour
  in
  let ens_tag =
    if t.member = "gec00"
    then "ENS=low-res ctl"
    else "ENS=+" ^ string_of_int (int_of_string (String.sub t.member 3 2))
  in
  let fields =
    [ "TMP", Printf.sprintf "%d hour fcst" t.fhour
    ; "TMAX", range_s
    ; "TMIN", range_s
    ; "DPT", Printf.sprintf "%d hour fcst" t.fhour
    ]
  in
  let cycle = "d=" ^ cycle_tag t.cycle in
  let buf = Buffer.create 4096 in
  let lines =
    List.mapi
      (fun i ((var, rng), len) ->
         let off = Buffer.length buf in
         Buffer.add_string buf (grib2_message ~seed:(seed + i) ~len);
         Printf.sprintf
           "%d:%d:%s:%s:2 m above ground:%s:%s"
           (12 + i)
           off
           cycle
           var
           rng
           ens_tag)
      (List.combine fields lengths)
  in
  Buffer.contents buf, String.concat "\n" lines ^ "\n"
;;

(* ---------- Content-addressed store ---------- *)

let sha256_hex s = Digestif.SHA256.(to_hex (digest_string s))

let rec mkdir_p dir =
  if not (Sys.file_exists dir)
  then (
    mkdir_p (Filename.dirname dir);
    try Sys.mkdir dir 0o755 with
    | Sys_error _ when Sys.file_exists dir -> ())
;;

let read_file path = In_channel.with_open_bin path In_channel.input_all

let is_sha256_hex hex =
  String.length hex = 64
  && String.for_all (fun c -> (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) hex
;;

(* Only a 64-character lower-case hex digest names a blob, so a value read from
   a ledger can neither crash the lookup nor point outside the store. *)
let cas_path ~root hex =
  if not (is_sha256_hex hex)
  then Error (Printf.sprintf "invalid SHA-256 digest %S" hex)
  else
    Ok
      (Filename.concat
         root
         (String.concat
            Filename.dir_sep
            [ "cas"; "sha256"; String.sub hex 0 2; String.sub hex 2 2; hex ]))
;;

(* Write-once: an existing blob is checked, never overwritten. *)
let cas_put ~root body =
  let hex = sha256_hex body in
  let path = Result.get_ok (cas_path ~root hex) in
  if Sys.file_exists path
  then
    if sha256_hex (read_file path) = hex
    then Ok hex
    else Error ("CAS blob corrupt: " ^ path)
  else (
    mkdir_p (Filename.dirname path);
    let tmp = path ^ ".tmp" in
    Out_channel.with_open_bin tmp (fun oc -> Out_channel.output_string oc body);
    Sys.rename tmp path;
    Ok hex)
;;

let cas_get ~root hex =
  match cas_path ~root hex with
  | Error _ as e -> e
  | Ok path ->
    if not (Sys.file_exists path)
    then Error ("CAS blob missing: " ^ hex)
    else (
      let body = read_file path in
      if sha256_hex body = hex then Ok body else Error ("CAS blob hash mismatch: " ^ hex))
;;

(* ---------- Receipt records ---------- *)

type exchange_log =
  { x_url : string
  ; x_meth : string
  ; x_range : string option
  ; x_sent_ms : int
  ; x_done_ms : int
  ; x_status : int (* 0 = transport failure *)
  ; x_server_date_ms : int option
  ; x_last_modified_ms : int option
  ; x_etag : string option
  ; x_content_length : int option
  ; x_content_range : string option
  ; x_bytes : int
  ; x_sha256 : string option (* CAS digest of the body, when stored *)
  }

(* Bounds on (local clock - server clock), from a second-resolution Date header
   stamped somewhere inside [sent, done]. A positive lower bound means the local
   clock runs ahead; a negative upper bound means it runs behind. *)
let skew_bounds_ms x =
  match x.x_server_date_ms with
  | None -> None
  | Some d -> Some (x.x_sent_ms - (d + 999), x.x_done_ms - d)
;;

(* Smallest |skew| consistent with the exchange; 0 when the Date header could
   have been stamped by a clock agreeing with ours. *)
let min_abs_skew_ms x =
  match skew_bounds_ms x with
  | None -> None
  | Some (lo, hi) -> Some (if lo > 0 then lo else if hi < 0 then -hi else 0)
;;

(* How far the local clock is proven to run behind the server's, over all
   exchanges of a record. Receipts are shifted later by this much before any
   comparison with Last-Modified, so they are never early in server time. *)
let local_behind_ms xs =
  List.fold_left
    (fun acc x ->
       match skew_bounds_ms x with
       | Some (_, hi) when hi < 0 -> max acc (-hi)
       | _ -> acc)
    0
    xs
;;

type captured =
  { idx_sha256 : string
  ; slice : Gefs_idx.tmax_slice
  ; slice_sha256 : string
  ; grib_size : int
  ; grib_etag : string
  ; client_receipt_ms : int (* completion of the TMAX range GET, local clock *)
  ; s3_last_modified_ms : int (* latest Last-Modified among 2xx exchanges *)
  }

type outcome =
  | Captured of captured
  | Failed of { reason : string }

type receipt =
  { target : target
  ; run_id : string
  ; clock_source : string
  ; poll_attempts : int
  ; first_poll_ms : int
  ; etag_restarts : int
  ; exchanges : exchange_log list (* in order *)
  ; max_clock_skew_ms : int option
  ; outcome : outcome
  }

let schema = "gefs-capture/receipt/v1"

(* ---------- JSON ---------- *)

let opt f = function
  | None -> `Null
  | Some v -> f v
;;

let json_of_exchange x : Yojson.Safe.t =
  `Assoc
    [ "url", `String x.x_url
    ; "method", `String x.x_meth
    ; "range", opt (fun s -> `String s) x.x_range
    ; "sent_utc_ms", `Int x.x_sent_ms
    ; "done_utc_ms", `Int x.x_done_ms
    ; "status", `Int x.x_status
    ; "server_date_utc_ms", opt (fun v -> `Int v) x.x_server_date_ms
    ; "last_modified_utc_ms", opt (fun v -> `Int v) x.x_last_modified_ms
    ; "etag", opt (fun s -> `String s) x.x_etag
    ; "content_length", opt (fun v -> `Int v) x.x_content_length
    ; "content_range", opt (fun s -> `String s) x.x_content_range
    ; "bytes", `Int x.x_bytes
    ; "sha256", opt (fun s -> `String s) x.x_sha256
    ]
;;

let json_of_receipt ~seq ~prev r : Yojson.Safe.t =
  let outcome =
    match r.outcome with
    | Captured c ->
      [ "outcome", `String "captured"
      ; "client_receipt_utc_ms", `Int c.client_receipt_ms
      ; "client_receipt_utc", `String (iso_of_ms c.client_receipt_ms)
      ; "s3_last_modified_utc_ms", `Int c.s3_last_modified_ms
      ; "idx_sha256", `String c.idx_sha256
      ; "grib_size", `Int c.grib_size
      ; "grib_etag", `String c.grib_etag
      ; ( "tmax"
        , `Assoc
            [ "fcst_range", `String c.slice.slice_fcst_range
            ; "cycle", `String c.slice.slice_cycle
            ; "ens_tag", `String c.slice.slice_ens_tag
            ; "offset", `Int c.slice.slice_offset
            ; "length", `Int c.slice.slice_length
            ; "sha256", `String c.slice_sha256
            ] )
      ]
    | Failed f -> [ "outcome", `String "failed"; "reason", `String f.reason ]
  in
  `Assoc
    ([ "schema", `String schema
     ; "seq", `Int seq
     ; "prev", `String prev
     ; "run_id", `String r.run_id
     ; "cycle", `String (cycle_tag r.target.cycle)
     ; "member", `String r.target.member
     ; "fhour", `Int r.target.fhour
     ; "license", `String license_tag
     ; "clock_source", `String r.clock_source
     ; "poll_attempts", `Int r.poll_attempts
     ; "first_poll_utc_ms", `Int r.first_poll_ms
     ; "etag_restarts", `Int r.etag_restarts
     ; "max_clock_skew_ms", opt (fun v -> `Int v) r.max_clock_skew_ms
     ]
     @ outcome
     @ [ "exchanges", `List (List.map json_of_exchange r.exchanges) ])
;;

module J = struct
  let field k = function
    | `Assoc kv -> List.assoc_opt k kv
    | _ -> None
  ;;

  let ( let* ) = Result.bind

  let get k conv j =
    match Option.bind (field k j) conv with
    | Some v -> Ok v
    | None -> Error (Printf.sprintf "missing or ill-typed field %S" k)
  ;;

  let int = function
    | `Int v -> Some v
    | _ -> None
  ;;

  let str = function
    | `String v -> Some v
    | _ -> None
  ;;

  let nullable conv = function
    | `Null -> Some None
    | j -> Option.map Option.some (conv j)
  ;;

  let list = function
    | `List l -> Some l
    | _ -> None
  ;;
end

let exchange_of_json j =
  let open J in
  let* x_url = get "url" str j in
  let* x_meth = get "method" str j in
  let* x_range = get "range" (nullable str) j in
  let* x_sent_ms = get "sent_utc_ms" int j in
  let* x_done_ms = get "done_utc_ms" int j in
  let* x_status = get "status" int j in
  let* x_server_date_ms = get "server_date_utc_ms" (nullable int) j in
  let* x_last_modified_ms = get "last_modified_utc_ms" (nullable int) j in
  let* x_etag = get "etag" (nullable str) j in
  let* x_content_length = get "content_length" (nullable int) j in
  let* x_content_range = get "content_range" (nullable str) j in
  let* x_bytes = get "bytes" int j in
  let* x_sha256 = get "sha256" (nullable str) j in
  Ok
    { x_url
    ; x_meth
    ; x_range
    ; x_sent_ms
    ; x_done_ms
    ; x_status
    ; x_server_date_ms
    ; x_last_modified_ms
    ; x_etag
    ; x_content_length
    ; x_content_range
    ; x_bytes
    ; x_sha256
    }
;;

let rec all_ok = function
  | [] -> Ok []
  | Ok x :: rest -> Result.map (fun xs -> x :: xs) (all_ok rest)
  | (Error _ as e) :: _ -> e
;;

let receipt_of_json j =
  let open J in
  let* s = get "schema" str j in
  let* () = if s = schema then Ok () else Error ("unknown schema " ^ s) in
  let* cyc = get "cycle" str j in
  let* cycle =
    match String.length cyc, int_of_string_opt (String.sub cyc 8 2) with
    | 10, Some hour -> parse_cycle ~date:(String.sub cyc 0 8) ~hour
    | _ -> Error ("bad cycle " ^ cyc)
    | exception Invalid_argument _ -> Error ("bad cycle " ^ cyc)
  in
  let* member = get "member" str j in
  let* fhour = get "fhour" int j in
  let* run_id = get "run_id" str j in
  let* clock_source = get "clock_source" str j in
  let* poll_attempts = get "poll_attempts" int j in
  let* first_poll_ms = get "first_poll_utc_ms" int j in
  let* etag_restarts = get "etag_restarts" int j in
  let* max_clock_skew_ms = get "max_clock_skew_ms" (nullable int) j in
  let* xs = get "exchanges" list j in
  let* exchanges = all_ok (List.map exchange_of_json xs) in
  let* outcome =
    let* o = get "outcome" str j in
    match o with
    | "failed" ->
      let* reason = get "reason" str j in
      Ok (Failed { reason })
    | "captured" ->
      let* client_receipt_ms = get "client_receipt_utc_ms" int j in
      let* s3_last_modified_ms = get "s3_last_modified_utc_ms" int j in
      let* idx_sha256 = get "idx_sha256" str j in
      let* grib_size = get "grib_size" int j in
      let* grib_etag = get "grib_etag" str j in
      let* tm = get "tmax" Option.some j in
      let* slice_fcst_range = get "fcst_range" str tm in
      let* slice_cycle = get "cycle" str tm in
      let* slice_ens_tag = get "ens_tag" str tm in
      let* slice_offset = get "offset" int tm in
      let* slice_length = get "length" int tm in
      let* slice_sha256 = get "sha256" str tm in
      let slice : Gefs_idx.tmax_slice =
        { slice_fhour = fhour
        ; slice_cycle
        ; slice_ens_tag
        ; slice_fcst_range
        ; slice_offset
        ; slice_length
        ; slice_http_range =
            Printf.sprintf "bytes=%d-%d" slice_offset (slice_offset + slice_length - 1)
        }
      in
      Ok
        (Captured
           { idx_sha256
           ; slice
           ; slice_sha256
           ; grib_size
           ; grib_etag
           ; client_receipt_ms
           ; s3_last_modified_ms
           })
    | o -> Error ("unknown outcome " ^ o)
  in
  Ok
    { target = { cycle; member; fhour }
    ; run_id
    ; clock_source
    ; poll_attempts
    ; first_poll_ms
    ; etag_restarts
    ; exchanges
    ; max_clock_skew_ms
    ; outcome
    }
;;

(* ---------- Append-only, hash-chained ledger ---------- *)

let genesis = String.make 64 '0'

(* One writer per root: concurrent captures must use separate roots. *)
let ledger_path ~root = Filename.concat root "receipts.jsonl"

let read_lines path =
  if not (Sys.file_exists path)
  then []
  else
    In_channel.with_open_bin path In_channel.input_all
    |> String.split_on_char '\n'
    |> List.filter (fun l -> l <> "")
;;

(* Returns (next seq, hash of the last line). Does not verify the chain. *)
let ledger_tail ~root =
  let lines = read_lines (ledger_path ~root) in
  match List.rev lines with
  | [] -> 0, genesis
  | last :: _ -> List.length lines, sha256_hex last
;;

let append_receipts ~root receipts =
  mkdir_p root;
  let seq0, prev0 = ledger_tail ~root in
  let oc =
    open_out_gen
      [ Open_wronly; Open_append; Open_creat; Open_binary ]
      0o644
      (ledger_path ~root)
  in
  Fun.protect
    ~finally:(fun () -> close_out oc)
    (fun () ->
       ignore
         (List.fold_left
            (fun (seq, prev) r ->
               let line = Yojson.Safe.to_string (json_of_receipt ~seq ~prev r) in
               output_string oc line;
               output_char oc '\n';
               flush oc;
               seq + 1, sha256_hex line)
            (seq0, prev0)
            receipts))
;;

(* ---------- Capture ---------- *)

type config =
  { poll_interval_ms : int
  ; deadline_ms : int (* stop polling for targets not yet published *)
  ; max_server_errors : int (* per target, 5xx or transport failures *)
  ; max_etag_restarts : int
  ; skew_tolerance_ms : int (* records beyond this are kept but flagged *)
  }

let default_config ~deadline_ms =
  { poll_interval_ms = 60_000
  ; deadline_ms
  ; max_server_errors = 3
  ; max_etag_restarts = 2
  ; skew_tolerance_ms = 2_000
  }
;;

let url_of key = bucket_url ^ key

let log_exchange ?sha256 (ex : exchange) =
  let meth =
    match ex.req.meth with
    | Get -> "GET"
    | Head -> "HEAD"
  in
  let range = Option.map (fun (a, b) -> Printf.sprintf "bytes=%d-%d" a b) ex.req.range in
  let base =
    { x_url = ex.req.url
    ; x_meth = meth
    ; x_range = range
    ; x_sent_ms = ex.sent_ms
    ; x_done_ms = ex.done_ms
    ; x_status = 0
    ; x_server_date_ms = None
    ; x_last_modified_ms = None
    ; x_etag = None
    ; x_content_length = None
    ; x_content_range = None
    ; x_bytes = 0
    ; x_sha256 = sha256
    }
  in
  match ex.result with
  | Error _ -> base
  | Ok r ->
    let date h =
      Option.bind (header r h) (fun v -> Result.to_option (ms_of_http_date v))
    in
    { base with
      x_status = r.status
    ; x_server_date_ms = date "date"
    ; x_last_modified_ms = date "last-modified"
    ; x_etag = header r "etag"
    ; x_content_length = Option.bind (header r "content-length") int_of_string_opt
    ; x_content_range = header r "content-range"
    ; x_bytes = String.length r.body
    }
;;

let last_modified_ms r =
  Option.bind (header r "last-modified") (fun v -> Result.to_option (ms_of_http_date v))
;;

(* The server write time a receipt is compared against: the latest
   Last-Modified among successful exchanges. Every successful exchange must
   carry one, or there is nothing to separate the receipt from. *)
let s3_last_modified_of xs =
  let ok = List.filter (fun x -> x.x_status / 100 = 2) xs in
  if ok = []
  then Error "no successful exchange"
  else if List.exists (fun x -> x.x_last_modified_ms = None) ok
  then Error "a successful exchange lacks a valid Last-Modified"
  else
    Ok
      (List.fold_left (fun acc x -> max acc (Option.get x.x_last_modified_ms)) min_int ok)
;;

let max_skew_ms xs =
  List.fold_left
    (fun acc x ->
       match min_abs_skew_ms x, acc with
       | None, _ -> acc
       | Some v, None -> Some v
       | Some v, Some a -> Some (max a v))
    None
    xs
;;

type pending =
  { p_target : target
  ; mutable attempts : int
  ; mutable first_poll : int option
  ; mutable restarts : int
  ; mutable server_errors : int
  ; mutable log : exchange_log list (* newest first *)
  }

type step =
  | Not_yet
  | Done of receipt
  | Retry_later (* object changed under us or a transient error *)

type reply =
  | Transient of string (* transport failure or 5xx: worth retrying *)
  | Reply of response

let classify (ex : exchange) =
  match ex.result with
  | Error e -> Transient e
  | Ok r when r.status >= 500 -> Transient (Printf.sprintf "HTTP %d" r.status)
  | Ok r -> Reply r
;;

(* One attempt at a target: GET .idx; if present, HEAD the GRIB2 object, then GET
   the TMAX byte range pinned to the HEAD's ETag. The receipt instant is when the
   range body finished arriving: before that the forecast was not usable. *)
let attempt ~root ~(transport : transport) ~run_id ~config p =
  let t = p.p_target in
  let record ex ?sha256 () = p.log <- log_exchange ?sha256 ex :: p.log in
  let finish outcome =
    Done
      { target = t
      ; run_id
      ; clock_source = transport.clock_source
      ; poll_attempts = p.attempts
      ; first_poll_ms = Option.value p.first_poll ~default:0
      ; etag_restarts = p.restarts
      ; exchanges = List.rev p.log
      ; max_clock_skew_ms = max_skew_ms p.log
      ; outcome
      }
  in
  let fail reason = finish (Failed { reason }) in
  let transient what last =
    p.server_errors <- p.server_errors + 1;
    if p.server_errors > config.max_server_errors
    then
      fail (Printf.sprintf "%s: %d transient errors (last: %s)" what p.server_errors last)
    else Retry_later
  in
  let changed what =
    p.restarts <- p.restarts + 1;
    if p.restarts > config.max_etag_restarts
    then fail (Printf.sprintf "%s: object kept changing (%d restarts)" what p.restarts)
    else Retry_later
  in
  let get ?range ?if_match meth key =
    transport.perform { meth; url = url_of key; range; if_match }
  in
  p.attempts <- p.attempts + 1;
  let idx_ex = get Get (idx_key t) in
  if p.first_poll = None then p.first_poll <- Some idx_ex.sent_ms;
  match classify idx_ex with
  | Transient e ->
    record idx_ex ();
    transient ".idx GET" e
  | Reply r when r.status = 404 || r.status = 403 ->
    record idx_ex ();
    Not_yet
  | Reply r when r.status <> 200 ->
    record idx_ex ();
    fail (Printf.sprintf ".idx GET returned HTTP %d" r.status)
  | Reply r when last_modified_ms r = None ->
    record idx_ex ();
    fail ".idx GET lacks a valid Last-Modified"
  | Reply idx_resp ->
    (match cas_put ~root idx_resp.body with
     | Error e ->
       record idx_ex ();
       fail e
     | Ok idx_sha ->
       record idx_ex ~sha256:idx_sha ();
       let head_ex = get Head (grib_key t) in
       record head_ex ();
       (match classify head_ex with
        | Transient e -> transient "GRIB2 HEAD" e
        | Reply r when r.status = 404 || r.status = 403 ->
          (* .idx is visible before its GRIB2 object: try again next pass. *)
          Retry_later
        | Reply r when r.status <> 200 ->
          fail (Printf.sprintf "GRIB2 HEAD returned HTTP %d" r.status)
        | Reply head ->
          (match
             ( Option.bind (header head "content-length") int_of_string_opt
             , header head "etag"
             , last_modified_ms head )
           with
           | Some size, Some etag, Some _ when size > 0 ->
             (match
                Gefs_idx.extract_tmax_slice ~fhour:t.fhour ~grb2_size:size idx_resp.body
              with
              | Error e -> fail e
              | Ok slice ->
                let last = slice.slice_offset + slice.slice_length - 1 in
                let range_ex =
                  get ~range:(slice.slice_offset, last) ~if_match:etag Get (grib_key t)
                in
                (match classify range_ex with
                 | Transient e ->
                   record range_ex ();
                   transient "TMAX range GET" e
                 | Reply r when r.status = 412 ->
                   record range_ex ();
                   changed "GRIB2 ETag"
                 | Reply r when r.status <> 206 ->
                   record range_ex ();
                   fail
                     (Printf.sprintf
                        "TMAX range GET returned HTTP %d, expected 206"
                        r.status)
                 | Reply r ->
                   let expect_cr =
                     Printf.sprintf "bytes %d-%d/%d" slice.slice_offset last size
                   in
                   let check =
                     if header r "content-range" <> Some expect_cr
                     then
                       Error
                         (Printf.sprintf
                            "Content-Range %s, expected %S"
                            (Option.value ~default:"absent" (header r "content-range"))
                            expect_cr)
                     else if header r "etag" <> Some etag
                     then Error "TMAX range ETag differs from HEAD"
                     else if last_modified_ms r = None
                     then Error "TMAX range GET lacks a valid Last-Modified"
                     else check_grib2_message r.body
                   in
                   (match check with
                    | Error e ->
                      (* Keep the evidence of what was served. *)
                      let sha = Result.to_option (cas_put ~root r.body) in
                      record range_ex ?sha256:sha ();
                      fail ("TMAX slice rejected: " ^ e)
                    | Ok () ->
                      (match cas_put ~root r.body with
                       | Error e ->
                         record range_ex ();
                         fail e
                       | Ok slice_sha ->
                         record range_ex ~sha256:slice_sha ();
                         (match s3_last_modified_of p.log with
                          | Error e -> fail e
                          | Ok lm ->
                            finish
                              (Captured
                                 { idx_sha256 = idx_sha
                                 ; slice
                                 ; slice_sha256 = slice_sha
                                 ; grib_size = size
                                 ; grib_etag = etag
                                 ; client_receipt_ms = range_ex.done_ms
                                 ; s3_last_modified_ms = lm
                                 }))))))
           | _ ->
             fail
               "GRIB2 HEAD lacks a positive Content-Length, an ETag or a valid \
                Last-Modified")))
;;

(* Round-robin polling: each pass tries every pending target once, so a target
   published early is not held back behind one published late. *)
let capture ~root ~(transport : transport) ~run_id ~config targets =
  let cycles = List.sort_uniq compare (List.map (fun t -> t.cycle) targets) in
  match
    all_ok
      (List.map
         (fun cycle ->
            check_unprotected
              ~cycle
              ~max_fhour:
                (List.fold_left
                   (fun acc t -> if t.cycle = cycle then max acc t.fhour else acc)
                   0
                   targets))
         cycles)
  with
  | Error _ as e -> e
  | Ok _ ->
    let pending =
      ref
        (List.map
           (fun t ->
              { p_target = t
              ; attempts = 0
              ; first_poll = None
              ; restarts = 0
              ; server_errors = 0
              ; log = []
              })
           targets)
    in
    let out = ref [] in
    let emit r =
      append_receipts ~root [ r ];
      out := r :: !out
    in
    while !pending <> [] do
      let pass_start = transport.now_ms () in
      pending
      := List.filter
           (fun p ->
              match attempt ~root ~transport ~run_id ~config p with
              | Done r ->
                emit r;
                false
              | Not_yet | Retry_later -> true)
           !pending;
      let next = pass_start + config.poll_interval_ms in
      if !pending <> [] && next > config.deadline_ms
      then (
        List.iter
          (fun p ->
             let last =
               match p.log with
               | x :: _ -> Printf.sprintf "last HTTP %d" x.x_status
               | [] -> "never polled"
             in
             emit
               { target = p.p_target
               ; run_id
               ; clock_source = transport.clock_source
               ; poll_attempts = p.attempts
               ; first_poll_ms = Option.value p.first_poll ~default:0
               ; etag_restarts = p.restarts
               ; exchanges = List.rev p.log
               ; max_clock_skew_ms = max_skew_ms p.log
               ; outcome =
                   Failed
                     { reason =
                         Printf.sprintf
                           "not captured by deadline %s (%s)"
                           (iso_of_ms config.deadline_ms)
                           last
                     }
               })
          !pending;
        pending := [])
      else if !pending <> []
      then transport.sleep_until_ms next
    done;
    Ok (List.rev !out)
;;

(* ---------- Ledger verification ---------- *)

type verify_summary =
  { records : int
  ; captured : int
  ; failed : int
  ; clock_flagged : int
  }

(* Re-derives every receipt claim from the ledger and CAS: hash chain and
   sequence, each line equal to the serialization of what it parses to (so
   derived fields cannot drift), exchange URLs, ordering and blob hashes,
   skew bound, TMAX slice position from the stored .idx, GRIB2 framing, and
   that receipt, digests, ETag, size and Last-Modified are the ones the
   exchanges show. Receipt-after-Last-Modified is a decision gate, checked by
   [window_manifest], not a ledger invariant. *)
let verify ~root ~skew_tolerance_ms =
  let ( let* ) = Result.bind in
  let path = ledger_path ~root in
  let* lines =
    if Sys.file_exists path then Ok (read_lines path) else Error ("no ledger at " ^ path)
  in
  let rec go i prev acc = function
    | [] -> Ok acc
    | line :: rest ->
      let where e = Error (Printf.sprintf "ledger line %d: %s" (i + 1) e) in
      let res =
        let* j =
          try Ok (Yojson.Safe.from_string line) with
          | Yojson.Json_error e -> Error e
        in
        let* seq = J.get "seq" J.int j in
        let* p = J.get "prev" J.str j in
        let* () =
          if seq = i then Ok () else Error (Printf.sprintf "seq %d, expected %d" seq i)
        in
        let* () = if p = prev then Ok () else Error "hash chain broken" in
        let* r = receipt_of_json j in
        let* () =
          if Yojson.Safe.to_string (json_of_receipt ~seq ~prev r) = line
          then Ok ()
          else Error "line differs from the serialization of its record"
        in
        let idx_url = url_of (idx_key r.target) in
        let grib_url = url_of (grib_key r.target) in
        let* () =
          if List.for_all (fun x -> x.x_url = idx_url || x.x_url = grib_url) r.exchanges
          then Ok ()
          else Error "exchange URL is not this target's .idx or GRIB2 object"
        in
        let* () =
          if r.max_clock_skew_ms = max_skew_ms r.exchanges
          then Ok ()
          else Error "max_clock_skew_ms does not match the exchanges"
        in
        let* () =
          if List.for_all (fun x -> x.x_sent_ms <= x.x_done_ms) r.exchanges
          then Ok ()
          else Error "exchange finished before it was sent"
        in
        let rec ordered = function
          | a :: (b :: _ as rest) -> a.x_done_ms <= b.x_sent_ms && ordered rest
          | _ -> true
        in
        let* () =
          if ordered r.exchanges
          then Ok ()
          else Error "exchanges overlap or are out of order"
        in
        let* () =
          List.fold_left
            (fun acc x ->
               let* () = acc in
               match x.x_sha256 with
               | None -> Ok ()
               | Some h ->
                 let* body = cas_get ~root h in
                 if String.length body = x.x_bytes
                 then Ok ()
                 else Error ("byte count mismatch for " ^ h))
            (Ok ())
            r.exchanges
        in
        let flagged =
          match r.max_clock_skew_ms with
          | Some s -> s > skew_tolerance_ms
          | None -> false
        in
        let* () =
          match r.outcome with
          | Failed _ -> Ok ()
          | Captured c ->
            let* idx_body = cas_get ~root c.idx_sha256 in
            let* slice =
              Gefs_idx.extract_tmax_slice
                ~fhour:r.target.fhour
                ~grb2_size:c.grib_size
                idx_body
            in
            let* () =
              if slice = c.slice
              then Ok ()
              else Error "TMAX slice does not match stored .idx"
            in
            let* () =
              if c.slice.slice_cycle = "d=" ^ cycle_tag r.target.cycle
              then Ok ()
              else Error "TMAX slice is from another cycle"
            in
            let latest pred = List.find_opt pred (List.rev r.exchanges) in
            let* () =
              match latest (fun x -> x.x_url = idx_url && x.x_status = 200) with
              | Some x when x.x_sha256 = Some c.idx_sha256 -> Ok ()
              | _ -> Error "idx_sha256 is not the last .idx GET's body"
            in
            let* () =
              match latest (fun x -> x.x_meth = "HEAD" && x.x_status = 200) with
              | Some x
                when x.x_etag = Some c.grib_etag && x.x_content_length = Some c.grib_size
                -> Ok ()
              | _ -> Error "grib_etag or grib_size is not the last GRIB2 HEAD's"
            in
            let* body = cas_get ~root c.slice_sha256 in
            let* () = check_grib2_message body in
            let* () =
              if String.length body = c.slice.slice_length
              then Ok ()
              else Error "slice length mismatch"
            in
            let last = List.nth_opt (List.rev r.exchanges) 0 in
            let* () =
              match last with
              | Some x
                when x.x_sha256 = Some c.slice_sha256
                     && x.x_done_ms = c.client_receipt_ms
                     && x.x_status = 206
                     && x.x_url = grib_url
                     && x.x_etag = Some c.grib_etag -> Ok ()
              | _ -> Error "client receipt is not the completion of the TMAX range GET"
            in
            let* lm = s3_last_modified_of r.exchanges in
            if lm <> c.s3_last_modified_ms
            then Error "s3_last_modified does not match the exchanges"
            else Ok ()
        in
        Ok (r, flagged)
      in
      (match res with
       | Error e -> where e
       | Ok (r, flagged) ->
         let acc =
           { records = acc.records + 1
           ; captured =
               (acc.captured
                +
                match r.outcome with
                | Captured _ -> 1
                | Failed _ -> 0)
           ; failed =
               (acc.failed
                +
                match r.outcome with
                | Failed _ -> 1
                | Captured _ -> 0)
           ; clock_flagged = (acc.clock_flagged + if flagged then 1 else 0)
           }
         in
         go (i + 1) (sha256_hex line) acc rest)
  in
  go 0 genesis { records = 0; captured = 0; failed = 0; clock_flagged = 0 } lines
;;

let load_receipts ~root =
  let rec go acc = function
    | [] -> Ok (List.rev acc)
    | line :: rest ->
      (match
         try receipt_of_json (Yojson.Safe.from_string line) with
         | Yojson.Json_error e -> Error e
       with
       | Ok r -> go (r :: acc) rest
       | Error e -> Error e)
  in
  go [] (read_lines (ledger_path ~root))
;;

(* ---------- Window manifest from receipts ---------- *)

(* Default lock: 17:00 CST on the cycle date, i.e. 23:00 UTC. *)
let default_lock_utc cycle = (cycle_start_ms { cycle with hour = 0 } / 1000) + (23 * 3600)

(* Feeds captured receipts to the same gate gefs-probe tests: the earliest
   successful capture per forecast hour. The receipt is shifted by any proven
   local clock lag and rounded up to a whole second, so it is never earlier
   than measured. Clock-flagged receipts are refused rather than trusted. *)
let window_manifest ~root ~skew_tolerance_ms ~cycle ~member ~decision_lock_utc =
  let ( let* ) = Result.bind in
  let* () =
    check_unprotected ~cycle ~max_fhour:(List.fold_left max 0 Gefs_idx.required_fhours)
  in
  let* _ =
    Result.map_error
      (fun e -> "ledger failed verification: " ^ e)
      (verify ~root ~skew_tolerance_ms)
  in
  let* receipts = load_receipts ~root in
  let mine =
    List.filter_map
      (fun r ->
         match r.outcome with
         | Captured c when r.target.cycle = cycle && r.target.member = member ->
           Some (r, c)
         | _ -> None)
      receipts
  in
  let* inputs =
    all_ok
      (List.filter_map
         (fun fhour ->
            let cands = List.filter (fun (r, _) -> r.target.fhour = fhour) mine in
            let earliest =
              List.fold_left
                (fun acc ((_, c) as rc) ->
                   match acc with
                   | Some (_, c0) when c0.client_receipt_ms <= c.client_receipt_ms -> acc
                   | _ -> Some rc)
                None
                cands
            in
            Option.map
              (fun (r, c) ->
                 match r.max_clock_skew_ms with
                 | Some s when s > skew_tolerance_ms ->
                   Error
                     (Printf.sprintf
                        "%s f%03d: local clock off by at least %d ms; receipt not trusted"
                        member
                        fhour
                        s)
                 | None ->
                   Error
                     (Printf.sprintf
                        "%s f%03d: no Date header, so the local clock was never checked"
                        member
                        fhour)
                 | Some _ ->
                   let* idx_body = cas_get ~root c.idx_sha256 in
                   Ok
                     { Gefs_idx.fhour
                     ; grb2_size = c.grib_size
                     ; s3_last_modified_utc = c.s3_last_modified_ms / 1000
                     ; client_receipt_utc =
                         Some
                           (ceil_s_of_ms
                              (c.client_receipt_ms + local_behind_ms r.exchanges))
                     ; idx_body
                     })
              earliest)
         Gefs_idx.required_fhours)
  in
  Gefs_idx.build_cst_window_manifest ~member_id:member ~decision_lock_utc inputs
;;

(* ---------- Synthetic universe ---------- *)

(* Publication times follow the Wave 10 probe of 12Z cycles: GRIB2 objects land
   3h56m to ~4h10m after the cycle starts, staggered by member and forecast hour,
   with each .idx written two seconds after its GRIB2 object. *)
let synthetic_objects ~cycle ~members ~fhours =
  List.concat_map
    (fun t ->
       let mi =
         match index_of (Array.of_list all_members) t.member with
         | Some i -> i
         | None -> 0
       in
       let grib_pub =
         cycle_start_ms cycle
         + (((3 * 3600) + (56 * 60)) * 1000)
         + ((t.fhour - 24) / 6 * 100_000)
         + (mi * 17_000)
       in
       let grib, idx =
         synthetic_grib_and_idx
           ~seed:((mi * 1000) + t.fhour + int_of_string t.cycle.date)
           t
       in
       [ Synthetic.obj ~key:(grib_key t) ~body:grib ~published_ms:grib_pub
       ; Synthetic.obj ~key:(idx_key t) ~body:idx ~published_ms:(grib_pub + 2_000)
       ])
    (plan ~cycle ~members ~fhours)
;;

let synthetic_run_id ~cycle ~members ~fhours ~start_ms =
  let desc =
    Printf.sprintf
      "synthetic|%s|%s|%s|%d"
      (cycle_tag cycle)
      (String.concat "," members)
      (String.concat "," (List.map string_of_int fhours))
      start_ms
  in
  "syn-" ^ String.sub (sha256_hex desc) 0 16
;;

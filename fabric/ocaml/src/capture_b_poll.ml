module Posix = Unix
open Core

type kind =
  | Ctgov_version
  | Ctgov_page
  | Edgar_getcurrent
[@@deriving sexp_of, equal, compare]

let kind_to_string = function
  | Ctgov_version -> "ctgov_version"
  | Ctgov_page -> "ctgov_page"
  | Edgar_getcurrent -> "edgar_getcurrent"
;;

let kind_of_string = function
  | "ctgov_version" -> Ok Ctgov_version
  | "ctgov_page" -> Ok Ctgov_page
  | "edgar_getcurrent" -> Ok Edgar_getcurrent
  | other -> Error (sprintf "unknown kind %S" other)
;;

type window =
  { start_min : int
  ; end_min : int
  }
[@@deriving sexp_of, equal, compare]

type target =
  { name : string
  ; kind : kind
  ; every_s : int
  ; window : window option
  ; days : Day_of_week.t list
  ; lookback_days : int
  ; url : string
  }
[@@deriving sexp_of, equal, compare]

(* ---- target specs ---- *)

let parse_hhmm s =
  match String.split s ~on:':' with
  | [ h; m ] when String.length h = 2 && String.length m = 2 ->
    (match Int.of_string_opt h, Int.of_string_opt m with
     | Some h, Some m when h >= 0 && h <= 24 && m >= 0 && m < 60 && (h * 60) + m <= 1440
       -> Ok ((h * 60) + m)
     | _ -> Error (sprintf "invalid time %S" s))
  | _ -> Error (sprintf "invalid time %S (want HH:MM)" s)
;;

let parse_window s =
  let open Result.Let_syntax in
  match String.lsplit2 s ~on:'-' with
  | None -> Error (sprintf "invalid window %S (want HH:MM-HH:MM)" s)
  | Some (a, b) ->
    let%bind start_min = parse_hhmm a in
    let%bind end_min = parse_hhmm b in
    if start_min < end_min
    then Ok { start_min; end_min }
    else Error (sprintf "window %S is empty or wraps midnight" s)
;;

let day_names =
  Day_of_week.
    [ "sun", Sun; "mon", Mon; "tue", Tue; "wed", Wed; "thu", Thu; "fri", Fri; "sat", Sat ]
;;

let day_to_string d =
  List.find_map_exn day_names ~f:(fun (n, d') ->
    Option.some_if (Day_of_week.equal d d') n)
;;

let parse_days s =
  String.split s ~on:'+'
  |> List.map ~f:(fun n ->
    match List.Assoc.find day_names ~equal:String.equal (String.lowercase n) with
    | Some d -> Ok d
    | None -> Error (sprintf "invalid weekday %S" n))
  |> Result.all
  |> Result.map ~f:(List.dedup_and_sort ~compare:Day_of_week.compare)
;;

let valid_name n =
  (not (String.is_empty n))
  && String.for_all n ~f:(fun c ->
    Char.is_alphanum c || Char.equal c '-' || Char.equal c '_')
;;

let target_of_spec spec =
  let open Result.Let_syntax in
  let head, url =
    match String.substr_index spec ~pattern:"url=" with
    | Some i when i = 0 || Char.equal spec.[i - 1] ',' ->
      String.prefix spec (max 0 (i - 1)), Some (String.drop_prefix spec (i + 4))
    | _ -> spec, None
  in
  let%bind url =
    match url with
    | Some u
      when String.is_prefix u ~prefix:"https://"
           && not (String.exists u ~f:Char.is_whitespace) -> Ok u
    | Some u -> Error (sprintf "url %S is not an https URL" u)
    | None -> Error "spec needs a trailing url=..."
  in
  let%bind fields =
    if String.is_empty head
    then Ok []
    else
      String.split head ~on:','
      |> List.map ~f:(fun kv ->
        match String.lsplit2 kv ~on:'=' with
        | Some (k, v) -> Ok (k, v)
        | None -> Error (sprintf "field %S is not key=value" kv))
      |> Result.all
  in
  let%bind () =
    match List.find_a_dup (List.map fields ~f:fst) ~compare:String.compare with
    | Some k -> Error (sprintf "field %s given twice" k)
    | None -> Ok ()
  in
  let%bind () =
    match
      List.find fields ~f:(fun (k, _) ->
        not
          (List.mem
             [ "name"; "kind"; "every"; "window"; "days"; "lookback" ]
             k
             ~equal:String.equal))
    with
    | Some (k, _) -> Error (sprintf "unknown field %s" k)
    | None -> Ok ()
  in
  let find k = List.Assoc.find fields ~equal:String.equal k in
  let required k = Result.of_option (find k) ~error:(sprintf "spec needs %s=" k) in
  let positive k v =
    match Int.of_string_opt v with
    | Some n when n > 0 -> Ok n
    | _ -> Error (sprintf "%s=%S is not a positive integer" k v)
  in
  let%bind name = required "name" in
  let%bind () =
    if valid_name name then Ok () else Error (sprintf "invalid name %S" name)
  in
  let%bind kind = required "kind" >>= kind_of_string in
  let%bind every_s = required "every" >>= positive "every" in
  let%bind window =
    match find "window" with
    | None -> Ok None
    | Some w -> parse_window w >>| Option.some
  in
  let%bind days =
    match find "days" with
    | None -> Ok []
    | Some d -> parse_days d
  in
  let%bind lookback_days =
    match find "lookback" with
    | None -> Ok 0
    | Some v ->
      (match Int.of_string_opt v with
       | Some n when n >= 0 -> Ok n
       | _ -> Error (sprintf "lookback=%S is not a non-negative integer" v))
  in
  let%bind () =
    match String.is_substring url ~substring:"{since}", kind with
    | true, Ctgov_page | false, _ -> Ok ()
    | true, _ -> Error "{since} is only for ctgov_page targets"
  in
  Ok { name; kind; every_s; window; days; lookback_days; url }
;;

let target_to_spec t =
  let hhmm m = sprintf "%02d:%02d" (m / 60) (m % 60) in
  [ Some ("name=" ^ t.name)
  ; Some ("kind=" ^ kind_to_string t.kind)
  ; Some (sprintf "every=%d" t.every_s)
  ; Option.map t.window ~f:(fun w ->
      sprintf "window=%s-%s" (hhmm w.start_min) (hhmm w.end_min))
  ; (if List.is_empty t.days
     then None
     else Some ("days=" ^ String.concat ~sep:"+" (List.map t.days ~f:day_to_string)))
  ; (if t.lookback_days = 0 then None else Some (sprintf "lookback=%d" t.lookback_days))
  ; Some ("url=" ^ t.url)
  ]
  |> List.filter_opt
  |> String.concat ~sep:","
;;

(* ---- schedule ---- *)

let ns_per_sec = 1_000_000_000L

let active t ~utc_ns =
  let date, hour, minute, _, _, _ = Capture_b.utc_ns_to_et utc_ns in
  let m = (hour * 60) + minute in
  (List.is_empty t.days
   || List.mem t.days (Date.day_of_week date) ~equal:Day_of_week.equal)
  &&
  match t.window with
  | None -> true
  | Some w -> m >= w.start_min && m < w.end_min
;;

let due t ~now_utc_ns ~last_start_utc_ns =
  active t ~utc_ns:now_utc_ns
  &&
  match last_start_utc_ns with
  | None -> true
  | Some last -> Int64.(now_utc_ns - last >= of_int t.every_s * ns_per_sec)
;;

(* RFC 3986 unreserved characters pass; everything else is percent-encoded. *)
let percent_encode s =
  String.concat_map s ~f:(fun c ->
    if Char.is_alphanum c || String.mem "-._~" c
    then String.of_char c
    else sprintf "%%%02X" (Char.to_int c))
;;

let request_url t ~fetch_start_utc_ns ~page_token =
  let base =
    if String.is_substring t.url ~substring:"{since}"
    then (
      let date, _, _, _, _, _ = Capture_b.utc_ns_to_et fetch_start_utc_ns in
      let since = Date.add_days date (-t.lookback_days) |> Date.to_string in
      String.substr_replace_all t.url ~pattern:"{since}" ~with_:since)
    else t.url
  in
  match page_token with
  | None -> base
  | Some tok ->
    sprintf
      "%s%cpageToken=%s"
      base
      (if String.mem base '?' then '&' else '?')
      (percent_encode tok)
;;

(* ---- receipts ---- *)

type response =
  { status : int
  ; body : string
  ; date : string option
  }

type failure =
  { stage : string
  ; reason : string
  }
[@@deriving sexp_of]

type fetch = url:string -> (response, failure) Result.t

type outcome =
  | Ingested of
      { rows : int
      ; next_page_token : string option
      ; possible_overflow : bool
      }
  | Identical
  | Http_error of int
  | Transport of failure
  | Rejected of string
[@@deriving sexp_of]

type receipt =
  { target : string
  ; kind : kind
  ; url : string
  ; page : int
  ; lab_fetch_start_utc_ns : int64
  ; lab_receipt_complete_utc_ns : int64
  ; http_status : int option
  ; bytes : int
  ; body_sha256 : string option
  ; http_date : string option
  ; outcome : outcome
  }
[@@deriving sexp_of]

let is_success r =
  match r.outcome with
  | Ingested _ | Identical -> true
  | Http_error _ | Transport _ | Rejected _ -> false
;;

let int64_json n =
  match Int64.to_int n with
  | Some i -> `Int i
  | None -> `Intlit (Int64.to_string n)
;;

let opt f = function
  | None -> `Null
  | Some x -> f x
;;

let outcome_to_yojson = function
  | Ingested { rows; next_page_token; possible_overflow } ->
    `Assoc
      [ "result", `String "ingested"
      ; "rows", `Int rows
      ; "next_page_token", opt (fun s -> `String s) next_page_token
      ; "possible_overflow", `Bool possible_overflow
      ]
  | Identical -> `Assoc [ "result", `String "identical" ]
  | Http_error code -> `Assoc [ "result", `String "http_error"; "status", `Int code ]
  | Transport { stage; reason } ->
    `Assoc
      [ "result", `String "transport"; "stage", `String stage; "reason", `String reason ]
  | Rejected reason -> `Assoc [ "result", `String "rejected"; "reason", `String reason ]
;;

let receipt_to_yojson r =
  `Assoc
    [ "target", `String r.target
    ; "kind", `String (kind_to_string r.kind)
    ; "url", `String r.url
    ; "page", `Int r.page
    ; "lab_fetch_start_utc_ns", int64_json r.lab_fetch_start_utc_ns
    ; "lab_receipt_complete_utc_ns", int64_json r.lab_receipt_complete_utc_ns
    ; "http_status", opt (fun i -> `Int i) r.http_status
    ; "bytes", `Int r.bytes
    ; "body_sha256", opt (fun s -> `String s) r.body_sha256
    ; "http_date", opt (fun s -> `String s) r.http_date
    ; "outcome", outcome_to_yojson r.outcome
    ]
;;

let receipt_of_yojson json =
  let open Result.Let_syntax in
  let%bind fields =
    match json with
    | `Assoc kvs -> Ok kvs
    | _ -> Error "receipt is not a JSON object"
  in
  let field ?(obj = fields) k =
    Result.of_option (List.Assoc.find obj ~equal:String.equal k) ~error:("missing " ^ k)
  in
  let str ?obj k =
    match%bind field ?obj k with
    | `String s -> Ok s
    | _ -> Error (k ^ " is not a string")
  in
  let int ?obj k =
    match%bind field ?obj k with
    | `Int i -> Ok i
    | _ -> Error (k ^ " is not an integer")
  in
  let i64 k =
    match%bind field k with
    | `Int i -> Ok (Int64.of_int i)
    | `Intlit s ->
      Result.try_with (fun () -> Int64.of_string s) |> Result.map_error ~f:(fun _ -> k)
    | _ -> Error (k ^ " is not an integer")
  in
  let opt_ ?obj k f =
    match List.Assoc.find (Option.value obj ~default:fields) ~equal:String.equal k with
    | None | Some `Null -> Ok None
    | Some v -> f v >>| Option.some
  in
  let as_str k = function
    | `String s -> Ok s
    | _ -> Error (k ^ " is not a string")
  in
  let as_int k = function
    | `Int i -> Ok i
    | _ -> Error (k ^ " is not an integer")
  in
  let%bind target = str "target" in
  let%bind kind = str "kind" >>= kind_of_string in
  let%bind url = str "url" in
  let%bind page = int "page" in
  let%bind lab_fetch_start_utc_ns = i64 "lab_fetch_start_utc_ns" in
  let%bind lab_receipt_complete_utc_ns = i64 "lab_receipt_complete_utc_ns" in
  let%bind http_status = opt_ "http_status" (as_int "http_status") in
  let%bind bytes = int "bytes" in
  let%bind body_sha256 = opt_ "body_sha256" (as_str "body_sha256") in
  let%bind http_date = opt_ "http_date" (as_str "http_date") in
  let%bind o =
    match%bind field "outcome" with
    | `Assoc kvs -> Ok kvs
    | _ -> Error "outcome is not an object"
  in
  let%bind outcome =
    match%bind str ~obj:o "result" with
    | "ingested" ->
      let%bind rows = int ~obj:o "rows" in
      let%bind next_page_token =
        opt_ ~obj:o "next_page_token" (as_str "next_page_token")
      in
      let%bind possible_overflow =
        match%bind field ~obj:o "possible_overflow" with
        | `Bool b -> Ok b
        | _ -> Error "possible_overflow is not a boolean"
      in
      Ok (Ingested { rows; next_page_token; possible_overflow })
    | "identical" -> Ok Identical
    | "http_error" -> int ~obj:o "status" >>| fun c -> Http_error c
    | "transport" ->
      let%bind stage = str ~obj:o "stage" in
      let%bind reason = str ~obj:o "reason" in
      Ok (Transport { stage; reason })
    | "rejected" -> str ~obj:o "reason" >>| fun r -> Rejected r
    | other -> Error (sprintf "unknown result %S" other)
  in
  Ok
    { target
    ; kind
    ; url
    ; page
    ; lab_fetch_start_utc_ns
    ; lab_receipt_complete_utc_ns
    ; http_status
    ; bytes
    ; body_sha256
    ; http_date
    ; outcome
    }
;;

(* One line per receipt, appended under an exclusive lock and fsynced before the
   poll moves on, as Capture_b.append_ledger_rows does for ledger rows. *)
let append_receipt ~path r =
  try
    Core_unix.mkdir_p (Filename.dirname path);
    let line = Yojson.Safe.to_string (receipt_to_yojson r) ^ "\n" in
    let fd =
      Posix.openfile
        path
        [ Posix.O_WRONLY; Posix.O_CREAT; Posix.O_APPEND; Posix.O_CLOEXEC ]
        0o644
    in
    Exn.protect
      ~finally:(fun () -> Posix.close fd)
      ~f:(fun () ->
        Core_unix.flock_blocking fd Core_unix.Flock_command.lock_exclusive;
        let rec write_all off remaining =
          if remaining > 0
          then (
            let n = Posix.write_substring fd line off remaining in
            write_all (off + n) (remaining - n))
        in
        write_all 0 (String.length line);
        Posix.fsync fd);
    Ok ()
  with
  | Sys_error msg -> Error msg
  | Core_unix.Unix_error (err, fn, arg) ->
    Error (sprintf "%s(%s): %s" fn arg (Core_unix.Error.message err))
  | Posix.Unix_error (err, fn, arg) ->
    Error (sprintf "%s(%s): %s" fn arg (Posix.error_message err))
;;

let read_receipts ~path =
  match Sys_unix.file_exists ~follow_symlinks:true path with
  | `No -> Ok []
  | `Unknown -> Error (sprintf "cannot stat receipt log: %s" path)
  | `Yes ->
    (try
       In_channel.read_lines path
       |> List.filter_mapi ~f:(fun i line ->
         let line = String.strip line in
         if String.is_empty line
         then None
         else
           Some
             (match Yojson.Safe.from_string line with
              | exception Yojson.Json_error msg ->
                Error (sprintf "%s:%d: %s" path (i + 1) msg)
              | json ->
                receipt_of_yojson json
                |> Result.map_error ~f:(sprintf "%s:%d: %s" path (i + 1))))
       |> Result.all
     with
     | Sys_error msg -> Error msg)
;;

(* ---- polling ---- *)

type slot =
  { mutable last_start : int64 option
  ; mutable last_body : string option (* sha256 of the last ingested or identical body *)
  ; mutable last_keys :
      String.Set.t option (* EDGAR accessions of the last ingested feed *)
  }

type memory = slot String.Table.t

let fresh_memory () = String.Table.create ()

let slot memory name =
  Hashtbl.find_or_add memory name ~default:(fun () ->
    { last_start = None; last_body = None; last_keys = None })
;;

let memory_of_receipts receipts =
  let m = fresh_memory () in
  List.iter receipts ~f:(fun r ->
    let s = slot m r.target in
    if r.page = 0
    then
      s.last_start
      <- Some
           (match s.last_start with
            | Some t -> Int64.max t r.lab_fetch_start_utc_ns
            | None -> r.lab_fetch_start_utc_ns);
    if is_success r then s.last_body <- r.body_sha256);
  m
;;

let last_start memory ~target =
  Option.bind (Hashtbl.find memory target) ~f:(fun s -> s.last_start)
;;

(* getcurrent shows the newest [count] filings (SEC's default is 40). *)
let edgar_count url =
  match String.substr_index url ~pattern:"count=" with
  | None -> 40
  | Some i ->
    String.drop_prefix url (i + 6)
    |> String.take_while ~f:Char.is_digit
    |> Int.of_string_opt
    |> Option.value ~default:40
;;

let ingest ?level ~root ~ledger_path ~start ~complete ~slot ~kind body =
  let open Result.Let_syntax in
  let lab_fetch_start_utc_ns = start
  and lab_receipt_complete_utc_ns = complete in
  match kind with
  | Ctgov_version ->
    let%map _row, _ =
      Capture_b.capture_ctgov_version
        ?level
        ~root
        ~ledger_path
        ~lab_fetch_start_utc_ns
        ~lab_receipt_complete_utc_ns
        body
    in
    Ingested { rows = 1; next_page_token = None; possible_overflow = false }
  | Ctgov_page ->
    let%bind page = Capture_b.parse_ctgov_studies_page body in
    let%map rows, _ =
      Capture_b.capture_ctgov_studies_page
        ?level
        ~root
        ~ledger_path
        ~lab_fetch_start_utc_ns
        ~lab_receipt_complete_utc_ns
        body
    in
    Ingested
      { rows = List.length rows
      ; next_page_token = page.next_page_token
      ; possible_overflow = false
      }
  | Edgar_getcurrent ->
    let%bind feed = Capture_b.parse_edgar_atom body in
    let%map rows, _ =
      Capture_b.capture_edgar_feed
        ?level
        ~root
        ~ledger_path
        ~lab_fetch_start_utc_ns
        ~lab_receipt_complete_utc_ns
        body
    in
    let keys = String.Set.of_list (List.map feed.entries ~f:(fun e -> e.accession)) in
    let possible_overflow =
      Set.length keys > 0
      &&
      match slot.last_keys with
      | None -> false
      | Some prev -> Set.is_empty (Set.inter prev keys)
    in
    slot.last_keys <- Some keys;
    Ingested { rows = List.length rows; next_page_token = None; possible_overflow }
;;

let poll
      ?(max_pages = 500)
      ?level
      ~clock
      ~(fetch : fetch)
      ~root
      ~ledger_path
      ~receipts_path
      ~memory
      (t : target)
  =
  let open Result.Let_syntax in
  let slot = slot memory t.name in
  let rec go page page_token acc =
    let start = clock () in
    if page = 0 then slot.last_start <- Some start;
    let url = request_url t ~fetch_start_utc_ns:start ~page_token in
    let result = fetch ~url in
    let complete = clock () in
    let receipt ~http_status ~body ~date outcome =
      { target = t.name
      ; kind = t.kind
      ; url
      ; page
      ; lab_fetch_start_utc_ns = start
      ; lab_receipt_complete_utc_ns = complete
      ; http_status
      ; bytes = Option.value_map body ~default:0 ~f:String.length
      ; body_sha256 = Option.map body ~f:Cas.sha256_hex
      ; http_date = date
      ; outcome
      }
    in
    let r =
      match result with
      | Error f -> receipt ~http_status:None ~body:None ~date:None (Transport f)
      | Ok { status; body; date } when status <> 200 ->
        receipt ~http_status:(Some status) ~body:(Some body) ~date (Http_error status)
      | Ok { status; body; date } ->
        let sha = Cas.sha256_hex body in
        let identical =
          (not (equal_kind t.kind Ctgov_page))
          && Option.equal String.equal slot.last_body (Some sha)
        in
        let outcome =
          if identical
          then Identical
          else (
            match
              ingest ?level ~root ~ledger_path ~start ~complete ~slot ~kind:t.kind body
            with
            | Ok o -> o
            | Error msg -> Rejected msg)
        in
        let outcome =
          match outcome with
          | Ingested ({ possible_overflow = true; _ } as i)
            when equal_kind t.kind Edgar_getcurrent ->
            (* An overflow is only telling when the feed came back full. *)
            let full =
              match Capture_b.parse_edgar_atom body with
              | Ok feed -> List.length feed.entries >= edgar_count url
              | Error _ -> false
            in
            Ingested { i with possible_overflow = full }
          | o -> o
        in
        (match outcome with
         | Ingested _ | Identical -> slot.last_body <- Some sha
         | Http_error _ | Transport _ | Rejected _ -> ());
        receipt ~http_status:(Some status) ~body:(Some body) ~date outcome
    in
    let%bind () = append_receipt ~path:receipts_path r in
    let acc = r :: acc in
    match r.outcome with
    | Ingested { next_page_token = Some tok; _ } when page + 1 < max_pages ->
      go (page + 1) (Some tok) acc
    | _ -> Ok (List.rev acc)
  in
  go 0 None []
;;

(* ---- coverage gaps ---- *)

type gap =
  { gap_target : string
  ; from_utc_ns : int64
  ; to_utc_ns : int64
  ; active_s : int
  }
[@@deriving sexp_of, equal]

let ns_per_min = Int64.(60L * ns_per_sec)

(* Seconds of [t]'s active time in (a, b), sampled at each whole UTC minute
   strictly after [a]: the minute of a successful fetch is not missing time. *)
let active_seconds t a b =
  let first = Int64.(((a / ns_per_min) + 1L) * ns_per_min) in
  let rec count m acc =
    if Int64.(m >= b)
    then acc
    else count Int64.(m + ns_per_min) (if active t ~utc_ns:m then acc + 60 else acc)
  in
  count first 0
;;

let gaps ?(tolerance = 2) t ~receipts ~from_utc_ns ~to_utc_ns =
  let starts =
    List.filter_map receipts ~f:(fun r ->
      Option.some_if
        (String.equal r.target t.name
         && r.page = 0
         && is_success r
         && Int64.(r.lab_fetch_start_utc_ns >= from_utc_ns)
         && Int64.(r.lab_fetch_start_utc_ns < to_utc_ns))
        r.lab_fetch_start_utc_ns)
    |> List.dedup_and_sort ~compare:Int64.compare
  in
  let bounds = (from_utc_ns :: starts) @ [ to_utc_ns ] in
  let limit = tolerance * t.every_s in
  let rec walk acc = function
    | a :: (b :: _ as rest) ->
      let s = active_seconds t a b in
      let acc =
        if s > limit
        then { gap_target = t.name; from_utc_ns = a; to_utc_ns = b; active_s = s } :: acc
        else acc
      in
      walk acc rest
    | [ _ ] | [] -> List.rev acc
  in
  walk [] bounds
;;

let gap_to_yojson g =
  `Assoc
    [ "target", `String g.gap_target
    ; "from_utc", `String (Capture_b.format_utc_ns_iso g.from_utc_ns)
    ; "to_utc", `String (Capture_b.format_utc_ns_iso g.to_utc_ns)
    ; "from_utc_ns", int64_json g.from_utc_ns
    ; "to_utc_ns", int64_json g.to_utc_ns
    ; "active_s", `Int g.active_s
    ]
;;

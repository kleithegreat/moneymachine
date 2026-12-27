module H = Hl_flow_shock
module Q = Ibit_quotes

let ( let* ) = Result.bind
let sha256 s = Digestif.SHA256.(to_hex (digest_string s))
let symbol = "IBIT"

(* ---- Time ---- *)

let ns_per_s = 1_000_000_000
let ns_per_ms = 1_000_000
let day_ns = 86_400 * ns_per_s

let ns_of_rfc3339 s =
  let n = String.length s in
  let digit i = i < n && s.[i] >= '0' && s.[i] <= '9' in
  let rec num i k acc =
    if k = 0
    then Some acc
    else if digit i
    then num (i + 1) (k - 1) ((acc * 10) + Char.code s.[i] - 48)
    else None
  in
  let at i c = i < n && s.[i] = c in
  let ( let* ) = Option.bind in
  if n < 20 || not (at 4 '-' && at 7 '-' && at 10 'T' && at 13 ':' && at 16 ':')
  then None
  else
    let* year = num 0 4 0 in
    let* day = H.days_of_date (String.sub s 0 10) in
    let* hh = num 11 2 0 in
    let* mm = num 14 2 0 in
    let* ss = num 17 2 0 in
    let* frac, i =
      if not (at 19 '.')
      then Some (0, 19)
      else (
        let rec stop i = if digit i then stop (i + 1) else i in
        let e = stop 20 in
        let k = e - 20 in
        if k = 0 || k > 9
        then None
        else
          let* v = num 20 k 0 in
          let rec scale v k = if k = 9 then v else scale (v * 10) (k + 1) in
          Some (scale v k, e))
    in
    let* offset =
      if i = n - 1 && at i 'Z'
      then Some 0
      else if i = n - 6 && (at i '+' || at i '-') && at (i + 3) ':'
      then
        let* oh = num (i + 1) 2 0 in
        let* om = num (i + 4) 2 0 in
        if oh > 23 || om > 59
        then None
        else Some ((if at i '-' then -1 else 1) * ((oh * 60) + om) * 60)
      else None
    in
    if year < 1970 || year > 2261 || hh > 23 || mm > 59 || ss > 59
    then None
    else (
      let t =
        (((day * 86_400) + (hh * 3600) + (mm * 60) + ss - offset) * ns_per_s) + frac
      in
      if t < 0 then None else Some t)
;;

let rfc3339_of_ns t =
  let y, m, d = H.civil_of_days (t / day_ns) in
  let r = t mod day_ns in
  let s = r / ns_per_s in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d.%09dZ"
    y
    m
    d
    (s / 3600)
    (s / 60 mod 60)
    (s mod 60)
    (r mod ns_per_s)
;;

let ceil_ms t = (t + ns_per_ms - 1) / ns_per_ms
let archive_start_ns = H.days_of_civil 2026 4 3 * day_ns
let cutoff_ns = H.embargo_ms * ns_per_ms
let shares_since_ns = H.days_of_civil 2025 11 3 * day_ns

(* The registered 2 s age limit, on exact time. *)
let stale_ns = Q.quote_stale_ms * ns_per_ms

(* The historical endpoint needs the window's end to be this old. *)
let min_age_ms = 15 * 60_000

(* ---- Sessions ---- *)

type window =
  { date : int
  ; start_ns : int
  ; end_ns : int
  }

type window_fault =
  | Reversed
  | Before_archive
  | Reaches_cutoff
  | Round_lot_era
  | Not_that_day
  | Not_a_session
  | Not_after_previous

let window_fault_name = function
  | Reversed -> "reversed"
  | Before_archive -> "before_archive"
  | Reaches_cutoff -> "reaches_cutoff"
  | Round_lot_era -> "round_lot_era"
  | Not_that_day -> "not_that_day"
  | Not_a_session -> "not_a_session"
  | Not_after_previous -> "not_after_previous"
;;

let regular_session date =
  let utc minute =
    let local = (date * 86_400_000) + (minute * 60_000) in
    (* Offsets change at 02:00 local, so the offset near midday holds all session. *)
    (local - H.et_offset_ms ((date * 86_400_000) + (17 * 3_600_000))) * ns_per_ms
  in
  { date; start_ns = utc ((9 * 60) + 30); end_ns = utc (16 * 60) - 1 }
;;

let window_faults w =
  let day t = H.et_day (t / ns_per_ms) in
  let wd = H.weekday w.date in
  List.filter_map
    (fun (bad, f) -> if bad then Some f else None)
    [ w.start_ns > w.end_ns, Reversed
    ; w.start_ns < archive_start_ns, Before_archive
    ; w.end_ns >= cutoff_ns, Reaches_cutoff
    ; w.start_ns < shares_since_ns, Round_lot_era
    ; day w.start_ns <> w.date || day w.end_ns <> w.date, Not_that_day
    ; wd = 0 || wd = 6 || List.mem w.date H.nyse_2026_closed, Not_a_session
    ]
;;

let date_name d =
  let y, m, d = H.civil_of_days d in
  Printf.sprintf "%04d-%02d-%02d" y m d
;;

let parse_sessions text =
  let day s = if String.length s = 10 then H.days_of_date s else None in
  let parse i line =
    let line = String.trim line in
    if line = "" || line.[0] = '#'
    then Ok None
    else (
      let bad = Error (Printf.sprintf "line %d: bad session" (i + 1)) in
      match String.split_on_char '\t' line with
      | [ d ] ->
        (match day d with
         | Some d -> Ok (Some (regular_session d))
         | None -> bad)
      | [ d; a; b ] ->
        (match day d, ns_of_rfc3339 a, ns_of_rfc3339 b with
         | Some date, Some start_ns, Some end_ns -> Ok (Some { date; start_ns; end_ns })
         | _ -> bad)
      | _ -> bad)
  in
  let rec go i acc = function
    | [] -> Ok (List.rev acc)
    | l :: tl ->
      let* w = parse i l in
      go (i + 1) (Option.to_list w @ acc) tl
  in
  go 0 [] (String.split_on_char '\n' text)
;;

(* ---- Strict JSON ---- *)

(* A JSON string's contents. Literals without an escape need no second parse. *)
let text (v : Yojson.Raw.t) =
  match v with
  | `Stringlit lit ->
    if String.contains lit '\\'
    then (
      match Yojson.Safe.from_string lit with
      | `String s -> Some s
      | _ | (exception _) -> None)
    else Some (String.sub lit 1 (String.length lit - 2))
  | _ -> None
;;

let natural (v : Yojson.Raw.t) =
  match v with
  | `Intlit s
    when String.length s <= 15 && String.for_all (fun c -> c >= '0' && c <= '9') s ->
    int_of_string_opt s
  | _ -> None
;;

let rec first_duplicate = function
  | [] -> None
  | (k, _) :: tl -> if List.mem_assoc k tl then Some k else first_duplicate tl
;;

(* An object with exactly [keys], for the operator's own files. *)
let exact_object what keys (v : Yojson.Raw.t) =
  match v with
  | `Assoc l ->
    let* () =
      match first_duplicate l with
      | Some k -> Error (Printf.sprintf "%s: duplicate key %S" what k)
      | None -> Ok ()
    in
    let* () =
      match List.find_opt (fun k -> not (List.mem_assoc k l)) keys with
      | Some k -> Error (Printf.sprintf "%s: missing key %S" what k)
      | None -> Ok ()
    in
    (match List.find_opt (fun (k, _) -> not (List.mem k keys)) l with
     | Some (k, _) -> Error (Printf.sprintf "%s: unknown key %S" what k)
     | None -> Ok (fun k -> List.assoc k l))
  | _ -> Error (what ^ ": want an object")
;;

let want what name = function
  | Some v -> Ok v
  | None -> Error (Printf.sprintf "%s: bad %S" what name)
;;

let raw_json what s =
  match Yojson.Raw.from_string s with
  | j -> Ok j
  | exception _ -> Error (what ^ ": not JSON")
;;

let map_list f l =
  let rec go acc = function
    | [] -> Ok (List.rev acc)
    | x :: tl ->
      let* y = f x in
      go (y :: acc) tl
  in
  go [] l
;;

(* ---- Requests ---- *)

type wire =
  { doc_sha256 : string
  ; endpoint : string
  ; symbol_param : string option
  ; sort_param : string
  ; sort_ascending : string
  ; limit_param : string
  ; page_limit : int
  ; token_param : string
  ; quotes_key : string
  ; symbol_key : string
  ; next_token_key : string
  }

type policy =
  { calls_per_minute : int
  ; backoff_ms : int list
  ; max_pages : int
  }

let documented_calls_per_minute = 200

type config =
  { wire : wire
  ; policy : policy
  }

let is_sha256 s =
  String.length s = 64
  && String.for_all (fun c -> (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) s
;;

let is_name s =
  s <> ""
  && String.for_all
       (fun c ->
          (c >= 'a' && c <= 'z')
          || (c >= 'A' && c <= 'Z')
          || (c >= '0' && c <= '9')
          || c = '_')
       s
;;

let rec distinct = function
  | [] -> true
  | x :: tl -> (not (List.mem x tl)) && distinct tl
;;

let day_ms = 86_400_000

let config_faults { wire = w; policy = p } =
  let params =
    [ w.sort_param; w.limit_param; w.token_param ] @ Option.to_list w.symbol_param
  in
  let keys = [ w.quotes_key; w.symbol_key; w.next_token_key ] in
  let plain c = c > ' ' && c <= '~' && not (String.contains "?#@%\\\"" c) in
  let prefix = "https://" in
  let k = String.length prefix in
  let endpoint_ok =
    String.length w.endpoint > k
    && String.sub w.endpoint 0 k = prefix
    && String.for_all plain w.endpoint
  in
  List.filter_map
    (fun (ok, name) -> if ok then None else Some name)
    [ is_sha256 w.doc_sha256, "doc_sha256"
    ; endpoint_ok, "endpoint"
    ; ( w.symbol_param <> None || List.mem symbol (String.split_on_char '/' w.endpoint)
      , "endpoint names no symbol" )
    ; List.for_all is_name params, "parameter names"
    ; distinct (params @ [ "feed"; "start"; "end" ]), "repeated parameter"
    ; is_name w.sort_ascending, "sort_ascending"
    ; w.page_limit > 0, "page_limit"
    ; List.for_all is_name keys && distinct keys, "response keys"
    ; ( p.calls_per_minute > 0 && p.calls_per_minute <= documented_calls_per_minute
      , "calls_per_minute" )
    ; List.for_all (fun b -> b >= 0 && b <= day_ms) p.backoff_ms, "backoff_ms"
    ; p.max_pages > 0, "max_pages"
    ]
;;

let parse_config s =
  let what = "config" in
  let* j = raw_json what s in
  let* f =
    exact_object
      what
      [ "doc_sha256"
      ; "endpoint"
      ; "symbol_param"
      ; "sort_param"
      ; "sort_ascending"
      ; "limit_param"
      ; "page_limit"
      ; "token_param"
      ; "quotes_key"
      ; "symbol_key"
      ; "next_token_key"
      ; "calls_per_minute"
      ; "backoff_ms"
      ; "max_pages"
      ]
      j
  in
  let str k = want what k (text (f k)) in
  let int k = want what k (natural (f k)) in
  let* doc_sha256 = str "doc_sha256" in
  let* endpoint = str "endpoint" in
  let* symbol_param =
    match f "symbol_param" with
    | `Null -> Ok None
    | _ -> Result.map Option.some (str "symbol_param")
  in
  let* sort_param = str "sort_param" in
  let* sort_ascending = str "sort_ascending" in
  let* limit_param = str "limit_param" in
  let* page_limit = int "page_limit" in
  let* token_param = str "token_param" in
  let* quotes_key = str "quotes_key" in
  let* symbol_key = str "symbol_key" in
  let* next_token_key = str "next_token_key" in
  let* calls_per_minute = int "calls_per_minute" in
  let* backoff_ms =
    match f "backoff_ms" with
    | `List l -> map_list (fun v -> want what "backoff_ms" (natural v)) l
    | _ -> Error "config: bad \"backoff_ms\""
  in
  let* max_pages = int "max_pages" in
  let c =
    { wire =
        { doc_sha256
        ; endpoint
        ; symbol_param
        ; sort_param
        ; sort_ascending
        ; limit_param
        ; page_limit
        ; token_param
        ; quotes_key
        ; symbol_key
        ; next_token_key
        }
    ; policy = { calls_per_minute; backoff_ms; max_pages }
    }
  in
  match config_faults c with
  | [] -> Ok c
  | l -> Error ("config: bad " ^ String.concat ", " l)
;;

type request =
  { index : int
  ; window : window
  ; query : string
  ; id : string
  }

type plan =
  { config : config
  ; requests : request list
  }

let requests p = p.requests

let encode s =
  let b = Buffer.create (String.length s) in
  String.iter
    (fun c ->
       match c with
       | 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '_' | '.' | '~' ->
         Buffer.add_char b c
       | c -> Buffer.add_string b (Printf.sprintf "%%%02X" (Char.code c)))
    s;
  Buffer.contents b
;;

let query_of w win =
  let params =
    [ "feed", "sip"
    ; "start", rfc3339_of_ns win.start_ns
    ; "end", rfc3339_of_ns win.end_ns
    ; w.sort_param, w.sort_ascending
    ; w.limit_param, string_of_int w.page_limit
    ]
    @ List.map (fun p -> p, symbol) (Option.to_list w.symbol_param)
  in
  w.endpoint
  ^ "?"
  ^ String.concat
      "&"
      (List.map (fun (k, v) -> k ^ "=" ^ encode v) (List.sort compare params))
;;

let plan config windows =
  let faults = List.map (fun f -> "config: " ^ f) (config_faults config) in
  let _, _, rev_faults, rev_requests =
    List.fold_left
      (fun (i, prev, faults, reqs) w ->
         let fs =
           window_faults w
           @
           match prev with
           | Some p when w.date <= p.date || w.start_ns <= p.end_ns ->
             [ Not_after_previous ]
           | _ -> []
         in
         let faults =
           List.rev_append
             (List.map
                (fun f -> Printf.sprintf "window %d: %s" (i + 1) (window_fault_name f))
                fs)
             faults
         in
         let query = query_of config.wire w in
         ( i + 1
         , Some w
         , faults
         , { index = i; window = w; query; id = sha256 query } :: reqs ))
      (0, None, [], [])
      windows
  in
  match faults @ List.rev rev_faults with
  | _ :: _ as l -> Error l
  | [] when windows = [] -> Error [ "no sessions" ]
  | [] -> Ok { config; requests = List.rev rev_requests }
;;

(* ---- Pages ---- *)

type side_price =
  | Zero
  | Price of Ibit_cost.price

type row =
  { raw_time : string
  ; time_ns : int
  ; bid : side_price
  ; ask : side_price
  ; bid_size : int
  ; ask_size : int
  ; bid_exchange : string
  ; ask_exchange : string
  ; conditions : string list
  ; tape : string
  }

type row_fault =
  | Not_an_object
  | Duplicate_key of string
  | Missing_field of string
  | Bad_field of string
  | Unknown_field of string
  | Wrong_symbol
  | Unknown_tape
  | Protected_time

(* Names come from the response, so they are quoted and cut. *)
let quoted s =
  Printf.sprintf "%S" (if String.length s > 32 then String.sub s 0 32 ^ "..." else s)
;;

let row_fault_name = function
  | Not_an_object -> "not_an_object"
  | Duplicate_key k -> "duplicate_key " ^ quoted k
  | Missing_field k -> "missing_field " ^ quoted k
  | Bad_field k -> "bad_field " ^ quoted k
  | Unknown_field k -> "unknown_field " ^ quoted k
  | Wrong_symbol -> "wrong_symbol"
  | Unknown_tape -> "unknown_tape"
  | Protected_time -> "protected_time"
;;

type page =
  { rows : (row, row_fault) result array
  ; next_token : string option
  }

type page_fault =
  | Not_json
  | Envelope of row_fault

let quote_keys = [ "t"; "ax"; "ap"; "as"; "bx"; "bp"; "bs"; "c"; "z"; "S"; "T" ]

let price (v : Yojson.Raw.t) =
  match v with
  | `Intlit s | `Floatlit s ->
    if s.[0] = '0' && String.for_all (fun c -> c = '0' || c = '.') s
    then Some Zero
    else (
      match Ibit_cost.price_of_string s with
      | Ok p -> Some (Price p)
      | Error _ -> None)
  | _ -> None
;;

let parse_row (v : Yojson.Raw.t) =
  match v with
  | `Assoc l ->
    let field k conv =
      match List.assoc_opt k l with
      | None -> Error (Missing_field k)
      | Some v -> Option.to_result ~none:(Bad_field k) (conv v)
    in
    (* The boundary comes before any other fault can hide it. *)
    let* () =
      let protected (k, v) =
        k = "t"
        && Option.fold
             ~none:false
             ~some:(fun t -> t >= cutoff_ns)
             (Option.bind (text v) ns_of_rfc3339)
      in
      if List.exists protected l then Error Protected_time else Ok ()
    in
    let* () =
      match first_duplicate l with
      | Some k -> Error (Duplicate_key k)
      | None -> Ok ()
    in
    let* () =
      match List.find_opt (fun (k, _) -> not (List.mem k quote_keys)) l with
      | Some (k, _) -> Error (Unknown_field k)
      | None -> Ok ()
    in
    let* () =
      match List.assoc_opt "S" l with
      | Some v when text v <> Some symbol -> Error Wrong_symbol
      | _ -> Ok ()
    in
    let* () =
      match List.assoc_opt "T" l with
      | Some v when text v <> Some "q" -> Error (Bad_field "T")
      | _ -> Ok ()
    in
    let* raw_time = field "t" text in
    let* time_ns = Option.to_result ~none:(Bad_field "t") (ns_of_rfc3339 raw_time) in
    let* ask_exchange = field "ax" text in
    let* ask = field "ap" price in
    let* ask_size = field "as" natural in
    let* bid_exchange = field "bx" text in
    let* bid = field "bp" price in
    let* bid_size = field "bs" natural in
    let* conditions =
      field "c" (function
        | `List cs ->
          let ts = List.filter_map text cs in
          if List.compare_lengths ts cs = 0 && not (List.mem "" ts) then Some ts else None
        | _ -> None)
    in
    let* tape = field "z" text in
    if not (List.mem tape [ "A"; "B"; "C" ])
    then Error Unknown_tape
    else
      Ok
        { raw_time
        ; time_ns
        ; bid
        ; ask
        ; bid_size
        ; ask_size
        ; bid_exchange
        ; ask_exchange
        ; conditions
        ; tape
        }
  | _ -> Error Not_an_object
;;

let parse_page w body =
  match Yojson.Raw.from_string body with
  | exception _ -> Error Not_json
  | `Assoc l ->
    let env r = Result.map_error (fun f -> Envelope f) r in
    let field k = env (Option.to_result ~none:(Missing_field k) (List.assoc_opt k l)) in
    let* () =
      env
        (match first_duplicate l with
         | Some k -> Error (Duplicate_key k)
         | None -> Ok ())
    in
    let known = [ w.quotes_key; w.symbol_key; w.next_token_key ] in
    let* () =
      env
        (match List.find_opt (fun (k, _) -> not (List.mem k known)) l with
         | Some (k, _) -> Error (Unknown_field k)
         | None -> Ok ())
    in
    let* s = field w.symbol_key in
    let* () = if text s = Some symbol then Ok () else env (Error Wrong_symbol) in
    let* next = field w.next_token_key in
    let* next_token =
      match next with
      | `Null -> Ok None
      | v ->
        (match text v with
         | Some t when t <> "" -> Ok (Some t)
         | _ -> env (Error (Bad_field w.next_token_key)))
    in
    let* quotes = field w.quotes_key in
    (match quotes with
     | `List qs -> Ok { rows = Array.map parse_row (Array.of_list qs); next_token }
     | _ -> env (Error (Bad_field w.quotes_key)))
  | _ -> Error (Envelope Not_an_object)
;;

(* Every field but the raw time text, which may spell one instant two ways. *)
let same_quote a b = { a with raw_time = "" } = { b with raw_time = "" }

(* ---- Fetch ---- *)

module Fetch = struct
  module Names = Set.Make (String)
  module Ints = Map.Make (Int)

  type call =
    { request : request
    ; page : int
    ; attempt : int
    ; token : string option
    ; query : string
    }

  type failure =
    | Retries_exhausted
    | Client_error of int
    | Unexpected_status of int
    | Invalid_page of page_fault
    | Token_loop
    | Empty_page_with_token
    | Duplicate_page
    | Page_regression
    | Page_overlap
    | Over_page_limit
    | Too_many_pages
    | Outside_window
    | Protected_quote

  let failure_name = function
    | Retries_exhausted -> "retries_exhausted"
    | Client_error s -> Printf.sprintf "client_error %d" s
    | Unexpected_status s -> Printf.sprintf "unexpected_status %d" s
    | Invalid_page Not_json -> "invalid_page not_json"
    | Invalid_page (Envelope f) -> "invalid_page " ^ row_fault_name f
    | Token_loop -> "token_loop"
    | Empty_page_with_token -> "empty_page_with_token"
    | Duplicate_page -> "duplicate_page"
    | Page_regression -> "page_regression"
    | Page_overlap -> "page_overlap"
    | Over_page_limit -> "over_page_limit"
    | Too_many_pages -> "too_many_pages"
    | Outside_window -> "outside_window"
    | Protected_quote -> "protected_quote"
  ;;

  type action =
    | Send of call
    | Wait_until of int
    | Finished
    | Stopped of failure

  type status =
    | Not_attempted
    | Truncated of int
    | Complete of int
    | Failed_request of failure

  type entry =
    { request_id : string
    ; page : int
    ; attempt : int
    ; token_sha256 : string option
    ; result : string
    ; sent_ms : int
    ; done_ms : int
    ; bytes : int
    ; body_sha256 : string option
    ; disposition : string
    }

  type t =
    { plan : plan
    ; todo : request list (* the current request first *)
    ; done_ : status Ints.t
    ; page : int
    ; attempt : int
    ; token : string option
    ; seen_tokens : Names.t (* of the current request, hashed *)
    ; seen_bodies : Names.t
    ; tail : row list (* the current request's rows at its last instant *)
    ; not_before : int (* backoff *)
    ; sends : int list (* newest first, at most [calls_per_minute] *)
    ; clock : int
    ; stopped : failure option
    ; entries : entry list (* newest first *)
    }

  let start plan =
    { plan
    ; todo = plan.requests
    ; done_ = Ints.empty
    ; page = 0
    ; attempt = 1
    ; token = None
    ; seen_tokens = Names.empty
    ; seen_bodies = Names.empty
    ; tail = []
    ; not_before = 0
    ; sends = []
    ; clock = 0
    ; stopped = None
    ; entries = []
    }
  ;;

  let status t r =
    match Ints.find_opt r.index t.done_ with
    | Some s -> s
    | None ->
      (match t.todo with
       | cur :: _ when cur.index = r.index && (t.page > 0 || t.attempt > 1) ->
         Truncated t.page
       | _ -> Not_attempted)
  ;;

  let ledger t = List.rev t.entries

  (* Any 60 s interval holds at most the limit, wherever the provider starts its minute;
     the extra millisecond covers send times cut to whole milliseconds. *)
  let rate_ready t =
    match List.nth_opt t.sends (t.plan.config.policy.calls_per_minute - 1) with
    | Some oldest -> oldest + 60_001
    | None -> 0
  ;;

  let next t ~now_ms =
    match t.stopped, t.todo with
    | Some f, _ -> Stopped f
    | None, [] -> Finished
    | None, request :: _ ->
      let ready =
        max (max t.not_before (rate_ready t)) (ceil_ms request.window.end_ns + min_age_ms)
      in
      if now_ms < ready
      then Wait_until ready
      else (
        let query =
          match t.token with
          | None -> request.query
          | Some k ->
            request.query ^ "&" ^ t.plan.config.wire.token_param ^ "=" ^ encode k
        in
        Send { request; page = t.page; attempt = t.attempt; token = t.token; query })
  ;;

  type outcome =
    | Response of
        { status : int
        ; body : string
        }
    | Timeout

  type progress =
    | Page of
        { call : call
        ; page : page
        ; last : bool
        }
    | Retry
    | Failed of failure

  type misuse =
    | Clock_regression
    | Sent_too_early of int
    | Not_the_due_call
    | Nothing_due

  let misuse_name = function
    | Clock_regression -> "clock_regression"
    | Sent_too_early u -> Printf.sprintf "sent_too_early before %d" u
    | Not_the_due_call -> "not_the_due_call"
    | Nothing_due -> "nothing_due"
  ;;

  let rec take n = function
    | x :: tl when n > 0 -> x :: take (n - 1) tl
    | _ -> []
  ;;

  let close t r status =
    { t with
      todo = List.tl t.todo
    ; done_ = Ints.add r.index status t.done_
    ; page = 0
    ; attempt = 1
    ; token = None
    ; seen_tokens = Names.empty
    ; seen_bodies = Names.empty
    ; tail = []
    ; not_before = 0
    }
  ;;

  let good_rows (page : page) = List.filter_map Result.to_option (Array.to_list page.rows)

  (* What a page contradicts, given what this request already received. *)
  let page_failure t r (page : page) body_sha rows =
    let win = r.window in
    let any f = List.exists f rows in
    let prev =
      match t.tail with
      | [] -> min_int
      | p :: _ -> p.time_ns
    in
    let checks =
      [ (fun () -> Array.mem (Error Protected_time) page.rows), Protected_quote
      ; ( (fun () -> any (fun q -> q.time_ns < win.start_ns || q.time_ns > win.end_ns))
        , Outside_window )
      ; (fun () -> Names.mem body_sha t.seen_bodies), Duplicate_page
      ; ( (fun () -> Array.length page.rows > t.plan.config.wire.page_limit)
        , Over_page_limit )
      ; ( (fun () -> page.next_token <> None && Array.length page.rows = 0)
        , Empty_page_with_token )
      ; ( (fun () ->
            match page.next_token with
            | Some k -> Names.mem (sha256 k) t.seen_tokens
            | None -> false)
        , Token_loop )
      ; (fun () -> any (fun q -> q.time_ns < prev)), Page_regression
      ; ( (fun () -> any (fun q -> q.time_ns = prev && List.exists (same_quote q) t.tail))
        , Page_overlap )
      ; ( (fun () ->
            page.next_token <> None && t.page + 1 >= t.plan.config.policy.max_pages)
        , Too_many_pages )
      ]
    in
    Option.map snd (List.find_opt (fun (bad, _) -> bad ()) checks)
  ;;

  let new_tail t rows =
    let last = List.fold_left (fun m q -> max m q.time_ns) min_int rows in
    let here = List.filter (fun q -> q.time_ns = last) rows in
    match t.tail with
    | [] -> here
    | p :: _ when rows = [] || p.time_ns > last -> t.tail
    | p :: _ -> if p.time_ns = last then here @ t.tail else here
  ;;

  let judge t c ~done_ms outcome =
    let r = c.request in
    let retry () =
      match List.nth_opt t.plan.config.policy.backoff_ms (c.attempt - 1) with
      | Some b -> { t with attempt = t.attempt + 1; not_before = done_ms + b }, Retry
      | None -> close t r (Failed_request Retries_exhausted), Failed Retries_exhausted
    in
    let fail f =
      let t = close t r (Failed_request f) in
      let stopped =
        match f with
        | Client_error _ | Protected_quote -> Some f
        | _ -> None
      in
      { t with stopped }, Failed f
    in
    match outcome with
    | Timeout -> retry ()
    | Response { status = 200; body } ->
      (match parse_page t.plan.config.wire body with
       | Error Not_json -> retry ()
       | Error f -> fail (Invalid_page f)
       | Ok page ->
         let body_sha = sha256 body in
         let rows = good_rows page in
         (match page_failure t r page body_sha rows with
          | Some f -> fail f
          | None ->
            (match page.next_token with
             | None ->
               close t r (Complete (t.page + 1)), Page { call = c; page; last = true }
             | Some k ->
               ( { t with
                   page = t.page + 1
                 ; attempt = 1
                 ; token = Some k
                 ; seen_tokens = Names.add (sha256 k) t.seen_tokens
                 ; seen_bodies = Names.add body_sha t.seen_bodies
                 ; tail = new_tail t rows
                 ; not_before = 0
                 }
               , Page { call = c; page; last = false } ))))
    | Response { status; _ } ->
      if status = 429 || (status >= 500 && status <= 599)
      then retry ()
      else if status >= 400 && status <= 499
      then fail (Client_error status)
      else fail (Unexpected_status status)
  ;;

  let record t (c : call) ~sent_ms ~done_ms outcome =
    if sent_ms < t.clock || done_ms < sent_ms
    then Error Clock_regression
    else (
      match next t ~now_ms:sent_ms with
      | Finished | Stopped _ -> Error Nothing_due
      | Wait_until u -> Error (Sent_too_early u)
      | Send due when due <> c -> Error Not_the_due_call
      | Send _ ->
        let limit = t.plan.config.policy.calls_per_minute in
        let t = { t with sends = take limit (sent_ms :: t.sends); clock = done_ms } in
        let t, progress = judge t c ~done_ms outcome in
        let result, body =
          match outcome with
          | Timeout -> "timeout", None
          | Response { status; body } -> string_of_int status, Some body
        in
        let entry =
          { request_id = c.request.id
          ; page = c.page
          ; attempt = c.attempt
          ; token_sha256 = Option.map sha256 c.token
          ; result
          ; sent_ms
          ; done_ms
          ; bytes = Option.fold ~none:0 ~some:String.length body
          ; body_sha256 = Option.map sha256 body
          ; disposition =
              (match progress with
               | Page { last = true; _ } -> "last_page"
               | Page _ -> "page"
               | Retry -> "retry"
               | Failed f -> "failed " ^ failure_name f)
          }
        in
        Ok ({ t with entries = entry :: t.entries }, progress))
  ;;
end

(* ---- Supplements ---- *)

type evidence =
  { doc : string
  ; sha256 : string
  }

type 'a documented =
  { evidence : evidence
  ; value : 'a
  }

type meaning =
  | Firm
  | Non_firm
  | Withdraws
  | Halts

type status =
  | Halted
  | Resumed

type status_event =
  { at_ns : int
  ; avail_ns : int option
  ; status : status
  }

type correction =
  { target_ns : int
  ; at_ns : int
  ; avail_ns : int option
  ; replacement : Q.quote option
  }

type 'a covering =
  { from_ns : int
  ; to_ns : int
  ; list : 'a list
  }

type supplement =
  { nbbo : evidence option
  ; time_semantics : evidence option
  ; tie_order : evidence option
  ; absent_side : evidence option
  ; conditions : ((string * string) * meaning) list documented option
  ; availability : (int -> int option) documented option
  ; halts : status_event covering documented option
  ; corrections : correction covering documented option
  }

let nothing_documented =
  { nbbo = None
  ; time_semantics = None
  ; tie_order = None
  ; absent_side = None
  ; conditions = None
  ; availability = None
  ; halts = None
  ; corrections = None
  }
;;

let meaning_name = function
  | Firm -> "firm"
  | Non_firm -> "non_firm"
  | Withdraws -> "withdraws"
  | Halts -> "halts"
;;

let parse_supplement s =
  let what = "supplement" in
  let* j = raw_json what s in
  let* f =
    exact_object
      what
      [ "nbbo"
      ; "time_semantics"
      ; "tie_order"
      ; "absent_side"
      ; "conditions"
      ; "availability"
      ; "halts"
      ; "corrections"
      ]
      j
  in
  let time what k v = want what k (Option.bind (text v) ns_of_rfc3339) in
  let opt_time what k = function
    | `Null -> Ok None
    | v -> Result.map Option.some (time what k v)
  in
  let evidence_of what g =
    let* doc = want what "doc" (text (g "doc")) in
    let* sha256 = want what "sha256" (text (g "sha256")) in
    Ok { doc; sha256 }
  in
  let optional k parse =
    match f k with
    | `Null -> Ok None
    | v -> Result.map Option.some (parse v)
  in
  let evidence k =
    optional k (fun v ->
      let* g = exact_object k [ "doc"; "sha256" ] v in
      evidence_of k g)
  in
  let rows what g parse =
    match g "rows" with
    | `List l -> map_list parse l
    | _ -> Error (what ^ ": bad \"rows\"")
  in
  let covering k parse =
    optional k (fun v ->
      let* g = exact_object k [ "doc"; "sha256"; "from"; "to"; "rows" ] v in
      let* evidence = evidence_of k g in
      let* from_ns = time k "from" (g "from") in
      let* to_ns = time k "to" (g "to") in
      let* list = rows k g parse in
      Ok { evidence; value = { from_ns; to_ns; list } })
  in
  let* nbbo = evidence "nbbo" in
  let* time_semantics = evidence "time_semantics" in
  let* tie_order = evidence "tie_order" in
  let* absent_side = evidence "absent_side" in
  let* conditions =
    optional "conditions" (fun v ->
      let k = "conditions" in
      let* g = exact_object k [ "doc"; "sha256"; "rows" ] v in
      let* evidence = evidence_of k g in
      let* value =
        rows k g (fun v ->
          let* c = exact_object k [ "tape"; "code"; "meaning" ] v in
          let* tape = want k "tape" (text (c "tape")) in
          let* code = want k "code" (text (c "code")) in
          let* m = want k "meaning" (text (c "meaning")) in
          let* meaning =
            want
              k
              "meaning"
              (List.find_opt
                 (fun x -> meaning_name x = m)
                 [ Firm; Non_firm; Withdraws; Halts ])
          in
          Ok ((tape, code), meaning))
      in
      Ok { evidence; value })
  in
  let* availability =
    optional "availability" (fun v ->
      let k = "availability" in
      let* g = exact_object k [ "doc"; "sha256"; "rows" ] v in
      let* evidence = evidence_of k g in
      let* pairs =
        rows k g (function
          | `List [ a; b ] ->
            let* a = time k "rows" a in
            let* b = time k "rows" b in
            Ok (a, b)
          | _ -> Error "availability: bad \"rows\"")
      in
      let h = Hashtbl.create 1024 in
      let* () =
        List.fold_left
          (fun acc (a, b) ->
             let* () = acc in
             if Hashtbl.mem h a
             then Error "availability: an event time is listed twice"
             else (
               Hashtbl.add h a b;
               Ok ()))
          (Ok ())
          pairs
      in
      Ok { evidence; value = Hashtbl.find_opt h })
  in
  let* halts =
    covering "halts" (fun v ->
      let k = "halts" in
      let* g = exact_object k [ "at"; "avail"; "status" ] v in
      let* at_ns = time k "at" (g "at") in
      let* avail_ns = opt_time k "avail" (g "avail") in
      let* status =
        match text (g "status") with
        | Some "halted" -> Ok Halted
        | Some "resumed" -> Ok Resumed
        | _ -> Error "halts: bad \"status\""
      in
      Ok { at_ns; avail_ns; status })
  in
  let* corrections =
    covering "corrections" (fun v ->
      let k = "corrections" in
      let* g = exact_object k [ "target"; "at"; "avail"; "replacement" ] v in
      let* target_ns = time k "target" (g "target") in
      let* at_ns = time k "at" (g "at") in
      let* avail_ns = opt_time k "avail" (g "avail") in
      let* replacement =
        match g "replacement" with
        | `Null -> Ok None
        | v ->
          let* q = exact_object k [ "bp"; "bs"; "ap"; "as"; "firm" ] v in
          let side p =
            match price (q p) with
            | Some (Price x) -> Ok x
            | _ -> Error (Printf.sprintf "corrections: bad %S" p)
          in
          let* bid = side "bp" in
          let* ask = side "ap" in
          let* bs = want k "bs" (natural (q "bs")) in
          let* as_ = want k "as" (natural (q "as")) in
          let* executable =
            match q "firm" with
            | `Bool b -> Ok b
            | _ -> Error "corrections: bad \"firm\""
          in
          Ok (Some { Q.bid; ask; bid_size = Some bs; ask_size = Some as_; executable })
      in
      Ok { target_ns; at_ns; avail_ns; replacement })
  in
  Ok
    { nbbo
    ; time_semantics
    ; tie_order
    ; absent_side
    ; conditions
    ; availability
    ; halts
    ; corrections
    }
;;

(* ---- Open questions ---- *)

type capability =
  | Label_clock
  | Availability
  | Nbbo
  | Time_semantics
  | Tie_order
  | Corrections
  | Halt_status
  | Condition_codes
  | Absent_side
  | Response_schema
  | Request_parameters
  | History
  | Rate_limit
  | Rounded_age
  | Size_unit
  | Rights

type enforcement =
  | Held
  | Configured
  | Reported

type item =
  { capability : capability
  ; name : string
  ; evidence : string
  ; resolution : string
  ; enforcement : enforcement
  }

let capability_name = function
  | Label_clock -> "label_clock"
  | Availability -> "availability"
  | Nbbo -> "nbbo"
  | Time_semantics -> "time_semantics"
  | Tie_order -> "tie_order"
  | Corrections -> "corrections"
  | Halt_status -> "halts"
  | Condition_codes -> "condition_codes"
  | Absent_side -> "absent_side"
  | Response_schema -> "response_schema"
  | Request_parameters -> "request_parameters"
  | History -> "history"
  | Rate_limit -> "rate_limit"
  | Rounded_age -> "rounded_age"
  | Size_unit -> "size_unit"
  | Rights -> "rights"
;;

let unresolved =
  let item capability enforcement evidence resolution =
    { capability; name = capability_name capability; evidence; resolution; enforcement }
  in
  [ item
      Label_clock
      Reported
      "H-1 replaces the parent's 5.1-5.2 and marks on documented event/sequence order, \
       but says never to represent event time as client receipt; parent 5.2 calls event \
       time alone an exploratory proxy and 12.3 requires documented availability."
      "Human registration decision before any request: is the SIP timestamp alone the \
       H-1 label clock, or must each quote's historical availability be documented?"
  ; item
      Availability
      Held
      "None in the recorded schema: nanoseconds specify precision, not availability or \
       receipt."
      "A documented historical dissemination time per quote. A retrieval time is not \
       one. If none exists, only the label_clock decision can lift this."
  ; item
      Nbbo
      Held
      "feed=sip and separate bid and ask exchange fields; no record says that each row \
       is the consolidated best bid and offer rather than one venue's quote."
      "Provider documentation of what one historical quote row is."
  ; item
      Time_semantics
      Held
      "RFC-3339 with nanoseconds. No record says whether t is the participant's, the \
       processor's or the vendor's time."
      "Provider documentation of t (closeout: check timestamp semantics)."
  ; item
      Tie_order
      Held
      "No sequence field in the recorded schema and no statement on the order of rows \
       that share a timestamp."
      "Documentation that response order is dissemination order, or a sequence field."
  ; item
      Corrections
      Held
      "Correction and cancel messages are recorded for streamed trades only. Nothing \
       says how quote corrections appear, or whether history shows quotes as first \
       published."
      "The provider's quote revision policy, with a complete correction list or a \
       documented absence, and when each became available."
  ; item
      Halt_status
      Held
      "No halt or resume record in the quote schema. Silence is not evidence of trading."
      "A documented halt source covering each session, with availability times."
  ; item
      Condition_codes
      Held
      "Quotes carry a list c. No quote code, and no empty list, is defined in the \
       records."
      "The provider's quote condition table by tape, as applicable in April-October 2026."
  ; item
      Absent_side
      Held
      "No statement on what a zero price or a zero size means."
      "Documentation of how one-sided and withdrawn quotes are represented."
  ; item
      Response_schema
      Configured
      "Quote fields are recorded for the stream, not for the historical response. Its \
       envelope keys and the mark of a last page are not recorded."
      "Read them from the pinned schema document into the configuration. An unlisted \
       field holds the session until this adapter is changed for it."
  ; item
      Request_parameters
      Configured
      "Recorded: feed=sip, inclusive start and end. Not recorded: endpoint path, symbol, \
       sort, limit and its maximum, page token."
      "Read them from the pinned schema document into the configuration."
  ; item
      History
      Reported
      "General history since 2016. No IBIT quote coverage established."
      "The blind coverage audit of Gate 1B (H5). An empty complete response is held."
  ; item
      Rate_limit
      Configured
      "Basic: 200 historical calls per minute. Not recorded: how the minute is counted, \
       whether refused calls count, any wait hint on a refusal."
      "Provider documentation. Until then every attempt counts in any 60 s interval."
  ; item
      Rounded_age
      Reported
      "H-1 rounds sub-ms times upward and requires age <= 2 s. Rounded age alone would \
       admit a quote up to 1 ms too old."
      "This adapter applies 2 s to exact nanoseconds. Confirm that reading."
  ; item
      Size_unit
      Reported
      "The historical schema document gives shares since 2025-11-03; the streaming \
       record says round lots. Every permitted window is after that date."
      "Confirm that the historical document governs this endpoint."
  ; item
      Rights
      Reported
      "Support supports personal, non-commercial storage of SIP history. That is not the \
       signed agreement or an entitlement test."
      "H3, H4 and H12 human review before any request."
  ]
;;

(* ---- Normalized sessions ---- *)

type hold_kind =
  | Undocumented of capability
  | Condition of
      { tape : string
      ; code : string
      }
  | Row of row_fault
  | Order_regression
  | Mixed_tape
  | Empty_session
  | Fetch of Fetch.status
  | Supplement of string

let hold_name = function
  | Undocumented c -> "undocumented " ^ capability_name c
  | Condition { tape; code } ->
    Printf.sprintf "condition_code tape %s code %s" tape (quoted code)
  | Row f -> "row " ^ row_fault_name f
  | Order_regression -> "order_regression"
  | Mixed_tape -> "mixed_tape"
  | Empty_session -> "empty_session"
  | Fetch (Fetch.Not_attempted : Fetch.status) -> "fetch not_attempted"
  | Fetch (Truncated n) -> Printf.sprintf "fetch truncated after %d pages" n
  | Fetch (Complete _) -> "fetch complete"
  | Fetch (Failed_request f) -> "fetch failed " ^ Fetch.failure_name f
  | Supplement s -> "supplement " ^ s
;;

type hold =
  { kind : hold_kind
  ; count : int
  ; first : string
  }

type coverage =
  { pages : int
  ; rows : int
  ; quotes : int
  ; locked_or_crossed : int
  ; absent_sides : int
  ; identical_ties : int
  ; ambiguous_groups : int
  ; ambiguous_quotes : int
  ; ambiguous_ms : int
  ; undated : int
  ; first_ns : int option
  ; last_ns : int option
  ; gaps : int
  ; longest_gap_ns : int
  ; uncovered_ns : int
  }

let empty_coverage =
  { pages = 0
  ; rows = 0
  ; quotes = 0
  ; locked_or_crossed = 0
  ; absent_sides = 0
  ; identical_ties = 0
  ; ambiguous_groups = 0
  ; ambiguous_quotes = 0
  ; ambiguous_ms = 0
  ; undated = 0
  ; first_ns = None
  ; last_ns = None
  ; gaps = 0
  ; longest_gap_ns = 0
  ; uncovered_ns = 0
  }
;;

type origin =
  { page : int
  ; row : int
  ; raw_time : string
  ; time_ns : int
  }

type session =
  { request : request
  ; holds : hold list
  ; coverage : coverage
  ; events : Q.event list
  ; origins : origin array
  ; events_sha256 : string option
  ; file_sha256 : string option
  }

(* Supplement events for one session, still to be merged with its quotes. *)
type pending =
  | Status of status_event
  | Correct of correction

let pending_ns = function
  | Status (s : status_event) -> s.at_ns
  | Correct (c : correction) -> c.at_ns
;;

(* One session being built. Rows arrive in page order; each instant's rows wait in [group]
   until a later instant shows the group is whole. *)
type builder =
  { win : window
  ; sup : supplement
  ; meanings : (string * string, meaning) Hashtbl.t
  ; kinds : (hold_kind, int ref * string) Hashtbl.t
  ; mutable kind_order : hold_kind list (* newest first *)
  ; mutable broken : bool (* a hold that leaves no usable event list *)
  ; targets : (int, int option) Hashtbl.t
    (* corrected instants: [None] until seen, then the seq *)
  ; mutable pending : pending list (* ascending *)
  ; mutable group : (int * int * row) list (* page, row, newest first *)
  ; mutable tape_seen : string option
  ; mutable seq : int
  ; mutable out : (Q.event * origin) list (* newest first *)
  ; mutable cov : coverage
  }

let hold b kind first =
  if kind <> Undocumented Availability then b.broken <- true;
  match Hashtbl.find_opt b.kinds kind with
  | Some (n, _) -> incr n
  | None ->
    Hashtbl.add b.kinds kind (ref 1, first);
    b.kind_order <- kind :: b.kind_order
;;

let place page row = Printf.sprintf "page %d row %d" page row

let rec strictly_ascending = function
  | a :: (b :: _ as tl) -> a < b && strictly_ascending tl
  | _ -> true
;;

let evidence_list s =
  let doc name (e : evidence option) = Option.map (fun e -> name, e) e in
  let of_ d = Option.map (fun ({ evidence; _ } : _ documented) -> evidence) d in
  List.filter_map
    Fun.id
    [ doc "nbbo" s.nbbo
    ; doc "time_semantics" s.time_semantics
    ; doc "tie_order" s.tie_order
    ; doc "absent_side" s.absent_side
    ; doc "conditions" (of_ s.conditions)
    ; doc "availability" (of_ s.availability)
    ; doc "halts" (of_ s.halts)
    ; doc "corrections" (of_ s.corrections)
    ]
;;

let builder sup request =
  let win = request.window in
  let b =
    { win
    ; sup
    ; meanings = Hashtbl.create 16
    ; kinds = Hashtbl.create 16
    ; kind_order = []
    ; broken = false
    ; targets = Hashtbl.create 16
    ; pending = []
    ; group = []
    ; tape_seen = None
    ; seq = 0
    ; out = []
    ; cov = empty_coverage
    }
  in
  let bad s = hold b (Supplement s) "supplement" in
  let need c = hold b (Undocumented c) "session" in
  List.iter
    (fun (name, (e : evidence)) ->
       if String.trim e.doc = "" || not (is_sha256 e.sha256) then bad (name ^ " evidence"))
    (evidence_list sup);
  if sup.nbbo = None then need Nbbo;
  if sup.time_semantics = None then need Time_semantics;
  Option.iter
    (fun d ->
       if not (distinct (List.map fst d.value)) then bad "conditions repeat a code";
       List.iter (fun (k, m) -> Hashtbl.replace b.meanings k m) d.value)
    sup.conditions;
  let covers c = c.from_ns <= win.start_ns && c.to_ns >= win.end_ns in
  let dated name at avail =
    Option.iter
      (fun a -> if a < at then bad (name ^ " available before it happened"))
      avail
  in
  let status =
    match sup.halts with
    | None ->
      need Halt_status;
      []
    | Some { value = c; _ } ->
      if not (covers c) then bad "halts do not cover the session";
      if not (strictly_ascending (List.map (fun (s : status_event) -> s.at_ns) c.list))
      then bad "halts not strictly ascending";
      let before, rest =
        List.partition (fun (s : status_event) -> s.at_ns < win.start_ns) c.list
      in
      (* A halt still in force at the open is part of the session's state. *)
      let carried =
        match List.rev before with
        | ({ status = Halted; _ } as s) :: _ -> [ s ]
        | _ -> []
      in
      carried @ List.filter (fun (s : status_event) -> s.at_ns <= win.end_ns) rest
  in
  let corrections =
    match sup.corrections with
    | None ->
      need Corrections;
      []
    | Some { value = c; _ } ->
      if not (covers c) then bad "corrections do not cover the session";
      let here =
        List.filter
          (fun c ->
             c.target_ns >= win.start_ns
             && c.target_ns <= win.end_ns
             && c.at_ns <= win.end_ns)
          c.list
      in
      if List.exists (fun c -> c.at_ns < c.target_ns) here
      then bad "a correction before its quote";
      if not (distinct (List.map (fun c -> c.target_ns, c.at_ns) here))
      then bad "two corrections of one quote at one instant";
      here
  in
  List.iter (fun (s : status_event) -> dated "a status" s.at_ns s.avail_ns) status;
  List.iter (fun (c : correction) -> dated "a correction" c.at_ns c.avail_ns) corrections;
  List.iter (fun c -> Hashtbl.replace b.targets c.target_ns None) corrections;
  b.pending
  <- List.stable_sort
       (fun a b -> compare (pending_ns a) (pending_ns b))
       (List.map (fun s -> Status s) status @ List.map (fun c -> Correct c) corrections);
  b
;;

let emit b kind ~avail origin =
  let avail_ms = Option.map ceil_ms avail in
  if avail = None
  then (
    hold
      b
      (Undocumented Availability)
      (if origin.page < 0 then "supplement event" else place origin.page origin.row);
    b.cov <- { b.cov with undated = b.cov.undated + 1 });
  b.seq <- b.seq + 1;
  if not b.broken
  then (
    let e = { Q.seq = b.seq; event_ms = ceil_ms origin.time_ns; avail_ms; kind } in
    b.out <- (e, origin) :: b.out)
  else b.out <- []
;;

let emit_pending b p =
  let origin t = { page = -1; row = -1; raw_time = rfc3339_of_ns t; time_ns = t } in
  match p with
  | Status s ->
    let kind =
      match s.status with
      | Halted -> Q.Halt
      | Resumed -> Q.Resume
    in
    emit b kind ~avail:s.avail_ns (origin s.at_ns)
  | Correct c ->
    (match Hashtbl.find b.targets c.target_ns with
     | None ->
       hold
         b
         (Supplement "a correction names no single quote")
         (rfc3339_of_ns c.target_ns)
     | Some target ->
       emit
         b
         (Q.Correction { target; replacement = c.replacement })
         ~avail:c.avail_ns
         (origin c.at_ns))
;;

(* Emits supplement events dated before [t], or at [t] too when [inclusive]. *)
let rec release b ~inclusive t =
  match b.pending with
  | p :: tl when pending_ns p < t || (inclusive && pending_ns p = t) ->
    b.pending <- tl;
    emit_pending b p;
    release b ~inclusive t
  | _ -> ()
;;

let kind_of_row b page index r =
  let where = place page index in
  let meanings =
    List.filter_map
      (fun code ->
         let m = Hashtbl.find_opt b.meanings (r.tape, code) in
         if m = None then hold b (Condition { tape = r.tape; code }) where;
         m)
      (if r.conditions = [] then [ "" ] else r.conditions)
  in
  let sides =
    match r.bid, r.ask with
    | Price bid, Price ask when r.bid_size > 0 && r.ask_size > 0 -> Some (bid, ask)
    | _ -> None
  in
  if sides = None
  then (
    b.cov <- { b.cov with absent_sides = b.cov.absent_sides + 1 };
    if b.sup.absent_side = None then hold b (Undocumented Absent_side) where);
  match sides with
  | _ when List.mem Halts meanings -> Q.Halt
  | None -> Q.Withdrawal
  | Some _ when List.mem Withdraws meanings -> Q.Withdrawal
  | Some (bid, ask) ->
    if Ibit_cost.micros ask <= Ibit_cost.micros bid
    then b.cov <- { b.cov with locked_or_crossed = b.cov.locked_or_crossed + 1 };
    Q.Quote
      { bid
      ; ask
      ; bid_size = Some r.bid_size
      ; ask_size = Some r.ask_size
      ; executable = not (List.mem Non_firm meanings)
      }
;;

(* Closes the waiting instant. [until] is the next quote's time, if any. *)
let flush b ~until =
  match List.rev b.group with
  | [] -> ()
  | (page, index, r) :: rest as group ->
    b.group <- [];
    let t = r.time_ns in
    let differs = List.exists (fun (_, _, q) -> not (same_quote r q)) rest in
    if not differs
    then b.cov <- { b.cov with identical_ties = b.cov.identical_ties + List.length rest }
    else if b.sup.tie_order = None
    then (
      hold b (Undocumented Tie_order) (place page index);
      (* Whole-ms marks that would read this instant's state. *)
      let last =
        let next = Option.fold ~none:max_int ~some:(fun u -> ceil_ms u - 1) until in
        min next (min (t + stale_ns) b.win.end_ns / ns_per_ms)
      in
      b.cov
      <- { b.cov with
           ambiguous_groups = b.cov.ambiguous_groups + 1
         ; ambiguous_quotes = b.cov.ambiguous_quotes + List.length group
         ; ambiguous_ms = b.cov.ambiguous_ms + max 0 (last - ceil_ms t + 1)
         });
    release b ~inclusive:false t;
    (match b.pending with
     | Status s :: _ when s.at_ns = t ->
       hold b (Supplement "a status shares an instant with a quote") (place page index)
     | _ -> ());
    let avail = Option.bind b.sup.availability (fun d -> d.value t) in
    Option.iter
      (fun a ->
         if a < t
         then
           hold b (Supplement "a quote available before it happened") (place page index))
      avail;
    List.iter
      (fun (page, row, r) ->
         let kind = kind_of_row b page row r in
         emit b kind ~avail { page; row; raw_time = r.raw_time; time_ns = t };
         if rest = [] && Hashtbl.mem b.targets t
         then (
           match kind with
           | Q.Quote _ -> Hashtbl.replace b.targets t (Some b.seq)
           | _ -> ()))
      group;
    release b ~inclusive:true t
;;

let add_row b page index r =
  let where = place page index in
  let c = b.cov in
  b.cov <- { c with quotes = c.quotes + 1 };
  (match b.tape_seen with
   | None -> b.tape_seen <- Some r.tape
   | Some t -> if t <> r.tape then hold b Mixed_tape where);
  match c.last_ns with
  | Some last when r.time_ns < last -> hold b Order_regression where
  | Some last when r.time_ns = last -> b.group <- (page, index, r) :: b.group
  | last ->
    flush b ~until:(Some r.time_ns);
    b.group <- [ page, index, r ];
    let from = Option.value ~default:b.win.start_ns last in
    let gap = r.time_ns - from in
    let late = if last = None then gap else gap - stale_ns in
    b.cov
    <- { b.cov with
         first_ns = (if last = None then Some r.time_ns else c.first_ns)
       ; last_ns = Some r.time_ns
       ; gaps = (c.gaps + if last <> None && gap > stale_ns then 1 else 0)
       ; longest_gap_ns = (if last = None then 0 else max c.longest_gap_ns gap)
       ; uncovered_ns = c.uncovered_ns + max 0 late
       }
;;

let add_page b number (page : page) =
  b.cov
  <- { b.cov with pages = b.cov.pages + 1; rows = b.cov.rows + Array.length page.rows };
  Array.iteri
    (fun i r ->
       match r with
       | Ok r -> add_row b number i r
       | Error f -> hold b (Row f) (place number i))
    page.rows
;;

let quote_cells (q : Q.quote) =
  let size = Option.fold ~none:"" ~some:string_of_int in
  [ string_of_int (Ibit_cost.micros q.bid)
  ; size q.bid_size
  ; string_of_int (Ibit_cost.micros q.ask)
  ; size q.ask_size
  ; string_of_bool q.executable
  ]
;;

let event_cells ((e : Q.event), origin) =
  let opt = Option.fold ~none:"" ~some:string_of_int in
  [ string_of_int e.seq
  ; string_of_int origin.time_ns
  ; string_of_int e.event_ms
  ; opt e.avail_ms
  ; string_of_int origin.page
  ; string_of_int origin.row
  ]
  @
  match e.kind with
  | Q.Quote q -> "quote" :: quote_cells q
  | Withdrawal -> [ "withdrawal" ]
  | Halt -> [ "halt" ]
  | Resume -> [ "resume" ]
  | Correction { target; replacement } ->
    "correction"
    :: string_of_int target
    :: Option.fold ~none:[ "cancel" ] ~some:quote_cells replacement
;;

let digest_events events =
  Digestif.SHA256.to_hex
    (Digestif.SHA256.get
       (List.fold_left
          (fun ctx e ->
             Digestif.SHA256.feed_string ctx (String.concat "\t" (event_cells e) ^ "\n"))
          Digestif.SHA256.empty
          events))
;;

let export_lines out =
  List.map
    (fun ((e : Q.event), o) -> Ibit_quote_file.to_line ~event_ns:o.time_ns e ^ "\n")
    out
;;

let finish b request (status : Fetch.status) =
  flush b ~until:None;
  release b ~inclusive:true b.win.end_ns;
  (match status with
   | Complete _ -> if b.cov.rows = 0 then hold b Empty_session "session"
   | s -> hold b (Fetch s) "session");
  let c = b.cov in
  let tail =
    match c.last_ns with
    | Some l -> max 0 (b.win.end_ns - l - stale_ns)
    | None -> b.win.end_ns - b.win.start_ns + 1
  in
  let out = if b.broken then [] else List.rev b.out in
  b.out <- [];
  { request
  ; holds =
      List.rev_map
        (fun kind ->
           let n, first = Hashtbl.find b.kinds kind in
           { kind; count = !n; first })
        b.kind_order
  ; coverage = { c with uncovered_ns = c.uncovered_ns + tail }
  ; events = List.map fst out
  ; origins = Array.of_list (List.map snd out)
  ; events_sha256 = (if out = [] then None else Some (digest_events out))
  ; file_sha256 =
      (if out = [] || b.kind_order <> []
       then None
       else
         Some
           Digestif.SHA256.(
             to_hex
               (get
                  (List.fold_left (fun c s -> feed_string c s) empty (export_lines out)))))
  }
;;

let export (s : session) =
  if s.holds <> [] || s.events = []
  then None
  else
    Some
      (String.concat "" (export_lines (List.combine s.events (Array.to_list s.origins))))
;;

(* ---- Labels ---- *)

type joined =
  { session : session
  ; feed : Q.feed
  }

let hold_line h = Printf.sprintf "%s: %d, first at %s" (hold_name h.kind) h.count h.first

let join (session : session) =
  match session.holds with
  | _ :: _ as l -> Error (List.map hold_line l)
  | [] ->
    (match Q.feed session.events with
     | Ok feed -> Ok { session; feed }
     | Error l -> Error (List.map Q.feed_error_name l))
;;

type label_error =
  | Mark_outside_window of int
  | Quotes of Q.label_error

let label j ~additions schedule =
  let* l =
    Result.map_error
      (fun e -> Quotes e)
      (Q.label Q.Receipt_causal j.feed ~additions schedule)
  in
  (* [Q.label] has range-checked the schedule, so these sums are safe. *)
  let win = j.session.request.window in
  let outside x = x * ns_per_ms < win.start_ns || x * ns_per_ms > win.end_ns in
  let entry = Q.entry_ms schedule
  and exit = Q.exit_ms schedule in
  if outside entry
  then Error (Mark_outside_window entry)
  else if outside exit
  then Error (Mark_outside_window exit)
  else Ok (Q.exact_age ~time_ns:(fun seq -> j.session.origins.(seq - 1).time_ns) l)
;;

(* ---- Replay ---- *)

type attempt =
  { request_id : string
  ; page : int
  ; attempt : int
  ; sent_ms : int
  ; done_ms : int
  ; outcome : unit -> Fetch.outcome
  }

type summary =
  { request : request
  ; holds : hold list
  ; coverage : coverage
  ; events : int
  ; events_sha256 : string option
  ; file_sha256 : string option
  }

type run =
  { fetch : Fetch.t
  ; sessions : summary list
  }

let replay plan sup attempts ~on_session =
  let finish_session b fetch request =
    let s = finish b request (Fetch.status fetch request) in
    on_session s;
    { request
    ; holds = s.holds
    ; coverage = s.coverage
    ; events = Array.length s.origins
    ; events_sha256 = s.events_sha256
    ; file_sha256 = s.file_sha256
    }
  in
  (* [cur] is the builder of the first request in [todo]. *)
  let rec go n fetch todo cur acc attempts =
    match Seq.uncons attempts with
    | None ->
      let rec rest cur acc = function
        | [] -> List.rev acc
        | r :: tl ->
          let b =
            match cur with
            | Some b -> b
            | None -> builder sup r
          in
          rest None (finish_session b fetch r :: acc) tl
      in
      Ok { fetch; sessions = rest cur acc todo }
    | Some (a, attempts) ->
      let bad m = Error (Printf.sprintf "attempt %d: %s" n (Fetch.misuse_name m)) in
      (match Fetch.next fetch ~now_ms:a.sent_ms with
       | Finished | Stopped _ -> bad Nothing_due
       | Wait_until u -> bad (Sent_too_early u)
       | Send c
         when c.request.id <> a.request_id || c.page <> a.page || c.attempt <> a.attempt
         -> bad Not_the_due_call
       | Send c ->
         (match
            Fetch.record fetch c ~sent_ms:a.sent_ms ~done_ms:a.done_ms (a.outcome ())
          with
          | Error m -> bad m
          | Ok (fetch, progress) ->
            let r = c.request in
            let b =
              match cur with
              | Some b -> b
              | None -> builder sup r
            in
            (match progress with
             | Page { page; _ } -> add_page b c.page page
             | Retry | Failed _ -> ());
            (match Fetch.status fetch r with
             | Complete _ | Failed_request _ ->
               let s = finish_session b fetch r in
               go (n + 1) fetch (List.tl todo) None (s :: acc) attempts
             | Truncated _ | Not_attempted -> go (n + 1) fetch todo (Some b) acc attempts)))
  in
  go 1 (Fetch.start plan) plan.requests None [] attempts
;;

let ready run = List.for_all (fun (s : summary) -> s.holds = []) run.sessions

(* ---- Provenance ---- *)

type provenance =
  { code : Ibit_manifest.code
  ; license : string
  ; source_manifest : string
  ; pretarget_sha256 : string
  ; approval_sha256 : string
  ; supplement_sha256 : string option
  }

let normalizer_version = "mm-ibit-sip-target/3"
let provenance_seal text = "section output\t1\nsha256\t" ^ sha256 text ^ "\n"
let seal_provenance text = text ^ provenance_seal text

let own_provenance text =
  let n = String.length text - String.length (provenance_seal "") in
  String.starts_with ~prefix:(normalizer_version ^ "\n") text
  && n >= 0
  && seal_provenance (String.sub text 0 n) = text
;;

let escape s =
  if String.exists (fun c -> c = '%' || c = '\t' || c = '\n' || c = '\r') s
  then (
    let b = Buffer.create (String.length s + 8) in
    String.iter
      (function
        | '%' -> Buffer.add_string b "%25"
        | '\t' -> Buffer.add_string b "%09"
        | '\n' -> Buffer.add_string b "%0A"
        | '\r' -> Buffer.add_string b "%0D"
        | c -> Buffer.add_char b c)
      s;
    Buffer.contents b)
  else s
;;

let coverage_cells c =
  let opt = Option.fold ~none:"" ~some:string_of_int in
  List.map
    string_of_int
    [ c.pages
    ; c.rows
    ; c.quotes
    ; c.locked_or_crossed
    ; c.absent_sides
    ; c.identical_ties
    ; c.ambiguous_groups
    ; c.ambiguous_quotes
    ; c.ambiguous_ms
    ; c.undated
    ; c.gaps
    ; c.longest_gap_ns
    ; c.uncovered_ns
    ]
  @ [ opt c.first_ns; opt c.last_ns ]
;;

let render_provenance p plan sup run =
  (* The manifest's own identity checks; its section errors do not apply here. *)
  let code_errors =
    match Ibit_manifest.make p.code [] [] with
    | Ok _ -> []
    | Error l ->
      List.filter_map
        (fun e ->
           match (e : Ibit_manifest.error) with
           | Bad_rev _ | Bad_target _ | Dirty_tree -> Some (Ibit_manifest.error_name e)
           | _ -> None)
        l
  in
  let faults =
    code_errors
    @ (if String.trim p.license = "" then [ "missing_license" ] else [])
    @ (if is_sha256 p.source_manifest then [] else [ "bad_source_manifest" ])
    @ (if is_sha256 p.pretarget_sha256 then [] else [ "bad_pretarget_sha256" ])
    @ (if is_sha256 p.approval_sha256 then [] else [ "bad_approval_sha256" ])
    @
    if Option.fold ~none:true ~some:is_sha256 p.supplement_sha256
    then []
    else [ "bad_supplement_sha256" ]
  in
  if faults <> []
  then Error faults
  else (
    let b = Buffer.create 65_536 in
    let line cells =
      Buffer.add_string b (String.concat "\t" (List.map escape cells));
      Buffer.add_char b '\n'
    in
    let section name rows =
      line [ "section " ^ name; string_of_int (List.length rows) ];
      List.iter line rows
    in
    let { wire = w; policy = pol } = plan.config in
    let opt = Option.value ~default:"" in
    line [ normalizer_version ];
    section
      "identity"
      [ [ "rev"; p.code.rev ]
      ; [ "target"; p.code.target ]
      ; [ "license"; p.license ]
      ; [ "source_manifest"; p.source_manifest ]
      ; [ "pretarget_sha256"; p.pretarget_sha256 ]
      ; [ "approval_sha256"; p.approval_sha256 ]
      ; [ "supplement_sha256"; opt p.supplement_sha256 ]
      ; [ "symbol"; symbol ]
      ; [ "feed"; "sip" ]
      ; [ "sequence"; "absent in schema; seq is file order" ]
      ; [ "receipt"; "absent in schema; done_ms is retrieval" ]
      ; [ "rounding"; "ns up to ms; age on exact ns" ]
      ];
    section
      "config"
      [ [ "doc_sha256"; w.doc_sha256 ]
      ; [ "endpoint"; w.endpoint ]
      ; [ "symbol_param"; opt w.symbol_param ]
      ; [ "sort_param"; w.sort_param ]
      ; [ "sort_ascending"; w.sort_ascending ]
      ; [ "limit_param"; w.limit_param ]
      ; [ "page_limit"; string_of_int w.page_limit ]
      ; [ "token_param"; w.token_param ]
      ; [ "quotes_key"; w.quotes_key ]
      ; [ "symbol_key"; w.symbol_key ]
      ; [ "next_token_key"; w.next_token_key ]
      ; [ "calls_per_minute"; string_of_int pol.calls_per_minute ]
      ; "backoff_ms" :: List.map string_of_int pol.backoff_ms
      ; [ "max_pages"; string_of_int pol.max_pages ]
      ];
    section
      "documents"
      (List.map (fun (n, (e : evidence)) -> [ n; e.doc; e.sha256 ]) (evidence_list sup));
    section
      "conditions"
      (match sup.conditions with
       | None -> []
       | Some d ->
         List.map (fun ((tape, code), m) -> [ tape; code; meaning_name m ]) d.value);
    section
      "requests"
      (List.map
         (fun r ->
            [ r.id
            ; date_name r.window.date
            ; rfc3339_of_ns r.window.start_ns
            ; rfc3339_of_ns r.window.end_ns
            ; r.query
            ])
         plan.requests);
    section
      "attempts"
      (List.map
         (fun (e : Fetch.entry) ->
            [ e.request_id
            ; string_of_int e.page
            ; string_of_int e.attempt
            ; opt e.token_sha256
            ; e.result
            ; string_of_int e.sent_ms
            ; string_of_int e.done_ms
            ; string_of_int e.bytes
            ; opt e.body_sha256
            ; e.disposition
            ])
         (Fetch.ledger run.fetch));
    section
      "sessions"
      (List.map
         (fun (s : summary) ->
            [ date_name s.request.window.date
            ; s.request.id
            ; (if s.holds = [] then "ready" else "hold")
            ; string_of_int s.events
            ; opt s.events_sha256
            ; opt s.file_sha256
            ]
            @ coverage_cells s.coverage)
         run.sessions);
    section
      "holds"
      (List.concat_map
         (fun (s : summary) ->
            List.map
              (fun h ->
                 [ date_name s.request.window.date
                 ; hold_name h.kind
                 ; string_of_int h.count
                 ; h.first
                 ])
              s.holds)
         run.sessions);
    Ok (seal_provenance (Buffer.contents b)))
;;

type recorded =
  { r_manifest : string
  ; r_pretarget : string
  ; r_approval : string
  ; r_sessions : (string * recorded_session) list
  }

and recorded_session =
  | Ready of string
  | On_hold

(* Reads only text that {!render_provenance} wrote and a signature covers, so its shape is
   checked but its cells are not reinterpreted. *)
let read_provenance text =
  let exception Bad of string in
  let bad s = raise (Bad s) in
  let rec sections acc = function
    | [] | [ "" ] -> List.rev acc
    | l :: rest ->
      (match String.split_on_char '\t' l with
       | [ s; n ] when String.starts_with ~prefix:"section " s ->
         let n =
           match int_of_string_opt n with
           | Some n when n >= 0 -> n
           | _ -> bad "bad section count"
         in
         let rec take k rows = function
           | rest when k = 0 -> List.rev rows, rest
           | [] | [ "" ] -> bad (s ^ " is cut short")
           | r :: rest -> take (k - 1) (String.split_on_char '\t' r :: rows) rest
         in
         let rows, rest = take n [] rest in
         sections ((String.sub s 8 (String.length s - 8), rows) :: acc) rest
       | _ -> bad "a line outside its section")
  in
  match String.split_on_char '\n' text with
  | v :: rest when v = normalizer_version && own_provenance text ->
    (try
       let all = sections [] rest in
       let section n =
         match List.filter (fun (m, _) -> m = n) all with
         | [ (_, rows) ] -> rows
         | _ -> bad ("not one section " ^ n)
       in
       let identity k =
         match List.filter (fun r -> List.hd r = k) (section "identity") with
         | [ [ _; v ] ] when is_sha256 v -> v
         | _ -> bad ("bad " ^ k)
       in
       let sessions =
         List.map
           (function
             | date :: _ :: "ready" :: _ :: _ :: file :: _ when is_sha256 file ->
               date, Ready file
             | date :: _ :: "hold" :: _ -> date, On_hold
             | _ -> bad "bad session row")
           (section "sessions")
       in
       let dates = List.map fst sessions in
       if List.length (List.sort_uniq compare dates) <> List.length dates
       then bad "repeated session";
       Ok
         { r_manifest = identity "source_manifest"
         ; r_pretarget = identity "pretarget_sha256"
         ; r_approval = identity "approval_sha256"
         ; r_sessions = sessions
         }
     with
     | Bad e -> Error e)
  | _ -> Error ("not a whole, unedited " ^ normalizer_version)
;;

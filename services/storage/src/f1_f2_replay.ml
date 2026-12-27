open Core
module W = Alpaca_wire
module G = Alpaca_wire.Receipt_gate
module F1 = F1_exhaustion
module F2 = F2_options

let ns_per_min = 60 * W.ns_per_s
let ns_per_day = 24 * 60 * ns_per_min

(* ---- Base64 ---- *)

module Base64 = struct
  let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

  let encode s =
    let n = String.length s in
    let buf = Buffer.create ((n + 2) / 3 * 4) in
    let byte i = if i < n then Char.to_int s.[i] else 0 in
    let rec go i =
      if i < n
      then (
        let v = (byte i lsl 16) lor (byte (i + 1) lsl 8) lor byte (i + 2) in
        let digit k = alphabet.[(v lsr (18 - (6 * k))) land 63] in
        Buffer.add_char buf (digit 0);
        Buffer.add_char buf (digit 1);
        Buffer.add_char buf (if i + 1 < n then digit 2 else '=');
        Buffer.add_char buf (if i + 2 < n then digit 3 else '=');
        go (i + 3))
    in
    go 0;
    Buffer.contents buf
  ;;

  let value = function
    | 'A' .. 'Z' as c -> Some (Char.to_int c - Char.to_int 'A')
    | 'a' .. 'z' as c -> Some (Char.to_int c - Char.to_int 'a' + 26)
    | '0' .. '9' as c -> Some (Char.to_int c - Char.to_int '0' + 52)
    | '+' -> Some 62
    | '/' -> Some 63
    | _ -> None
  ;;

  let decode s =
    let n = String.length s in
    if n % 4 <> 0
    then Error "base64: length is not a multiple of 4"
    else (
      let pad =
        if n > 0 && Char.equal s.[n - 1] '='
        then if Char.equal s.[n - 2] '=' then 2 else 1
        else 0
      in
      let buf = Buffer.create (n / 4 * 3) in
      let rec go i =
        if i >= n
        then Ok (Buffer.contents buf)
        else (
          let last = i + 4 = n in
          let quad_pad = if last then pad else 0 in
          let digits =
            List.init (4 - quad_pad) ~f:(fun k -> value s.[i + k]) |> Option.all
          in
          match digits with
          | None -> Error "base64: bad character or padding"
          | Some ds ->
            let v =
              List.foldi ds ~init:0 ~f:(fun k acc d -> acc lor (d lsl (18 - (6 * k))))
            in
            let bytes = 3 - quad_pad in
            (* Canonical form: the bits below the last whole byte must be zero. *)
            let spare = (v lsr (8 * (3 - bytes))) lsl (8 * (3 - bytes)) in
            if spare <> v
            then Error "base64: nonzero trailing bits"
            else (
              for b = 0 to bytes - 1 do
                Buffer.add_char buf (Char.of_int_exn ((v lsr (16 - (8 * b))) land 0xff))
              done;
              go (i + 4)))
      in
      go 0)
  ;;
end

(* ---- Envelopes ---- *)

let field fields key = List.Assoc.find fields ~equal:String.equal key

module Envelope = struct
  type t =
    { recv_ms : int
    ; conn : int
    ; recv_ns : int
    ; mono_ns : int
    ; payload : string
    }
  [@@deriving sexp_of, equal]

  type storage =
    | Msg
    | Bin

  let msg_key = {|,"msg":|}

  let line storage t =
    let head =
      sprintf
        {|{"recv":%d,"conn":%d,"recv_ns":%d,"mono_ns":%d|}
        t.recv_ms
        t.conn
        t.recv_ns
        t.mono_ns
    in
    match storage with
    | Msg -> String.concat [ head; msg_key; t.payload; "}\n" ]
    | Bin ->
      sprintf
        {|%s,"len":%d,"bin":"%s"}|}
        head
        (String.length t.payload)
        (Base64.encode t.payload)
      ^ "\n"
  ;;

  let read line =
    let line = String.chop_suffix_if_exists line ~suffix:"\n" in
    match Yojson.Safe.from_string line with
    | exception Yojson.Json_error e -> Error ("not JSON: " ^ e)
    | `Assoc fields ->
      (match
         ( field fields "recv"
         , field fields "conn"
         , field fields "recv_ns"
         , field fields "mono_ns" )
       with
       | Some (`Int recv_ms), Some (`Int conn), Some (`Int recv_ns), Some (`Int mono_ns)
         ->
         if recv_ms <> recv_ns / 1_000_000
         then Error "recv disagrees with recv_ns"
         else (
           let payload =
             match field fields "bin", field fields "len", field fields "msg" with
             | Some (`String encoded), Some (`Int len), None ->
               Result.bind (Base64.decode encoded) ~f:(fun p ->
                 if String.length p = len then Ok p else Error "len disagrees with bin")
             | None, None, Some _ ->
               (* The head holds only numbers, so the first [,"msg":] is the splice's;
                  with [msg] last and the line ending in its brace, the rest is the
                  frame. *)
               (match String.substr_index line ~pattern:msg_key with
                | _ when not (String.is_suffix line ~suffix:"}") ->
                  Error "msg line does not end in }"
                | _
                  when not
                         (match List.last fields with
                          | Some ("msg", _) -> true
                          | _ -> false) -> Error "msg must be the last field"
                | None -> Error "msg is not spliced after the head"
                | Some at ->
                  let from = at + String.length msg_key in
                  Ok (String.sub line ~pos:from ~len:(String.length line - from - 1)))
             | _ -> Error "want exactly one of msg or len+bin"
           in
           Result.map payload ~f:(fun payload ->
             { recv_ms; conn; recv_ns; mono_ns; payload }))
       | _ -> Error "missing integer recv, conn, recv_ns or mono_ns")
    | _ -> Error "not a JSON object"
  ;;
end

module Health = struct
  type t =
    { utc_ns : int
    ; feed : string
    ; kind : string
    }
  [@@deriving sexp_of, equal]

  let read line =
    match Yojson.Safe.from_string line with
    | exception Yojson.Json_error e -> Error ("not JSON: " ^ e)
    | `Assoc fields ->
      (match field fields "utc_ms", field fields "feed", field fields "kind" with
       | Some (`Int ms), Some (`String feed), Some (`String kind) ->
         Ok { utc_ns = ms * 1_000_000; feed; kind }
       | _ -> Error "missing utc_ms, feed or kind")
    | _ -> Error "not a JSON object"
  ;;
end

(* ---- Replay ---- *)

type feed =
  | Sip
  | Opra
[@@deriving sexp_of, equal]

let feed_names = function
  | Sip -> [ "sip"; "test" ]
  | Opra -> [ "opra" ]
;;

let feed_to_string = function
  | Sip -> "sip"
  | Opra -> "opra"
;;

type session =
  { open_ns : int
  ; close_ns : int
  }
[@@deriving sexp_of, equal]

let regular_session ~open_ns = { open_ns; close_ns = open_ns + (390 * ns_per_min) }

type tally =
  { lines : int
  ; envelopes : int
  ; malformed_envelopes : int
  ; undecodable_frames : int
  ; quotes : int
  ; trades : int
  ; corrections : int
  ; cancels : int
  ; controls : int
  ; server_errors : (int * int) list
  ; disconnects : int
  ; outside_sessions : int
  ; mono_regressions : int
  ; subscribed_quotes : int option
  }
[@@deriving sexp_of, equal]

type stream =
  { feed : feed
  ; quotes : W.quote_obs list
  ; trades : W.trade_obs list
  ; health : G.stats
  ; tally : tally
  ; problems : string list
  }

let max_problems = 20

let opra_code : W.Opra.error_code -> int = function
  | Symbol_limit_exceeded -> 405
  | Slow_client -> 407
  | Wildcard_not_allowed -> 413
  | Other_error n -> n
;;

let distinct_count l = List.dedup_and_sort l ~compare:String.compare |> List.length

let sip_subscribed raw =
  match Yojson.Safe.from_string raw with
  | `Assoc fields ->
    (match field fields "quotes" with
     | Some (`List l) ->
       Some
         (distinct_count
            (List.filter_map l ~f:(function
               | `String s -> Some s
               | _ -> None)))
     | _ -> None)
  | (exception Yojson.Json_error _) | _ -> None
;;

let opra_subscribed : W.Msgpack.t -> int option = function
  | Map kvs ->
    List.find_map kvs ~f:(function
      | Str "quotes", Array l ->
        Some
          (distinct_count
             (List.filter_map l ~f:(function
                | W.Msgpack.Str s -> Some s
                | _ -> None)))
      | _ -> None)
  | _ -> None
;;

type decoded =
  | Ev of G.event
  | Correction
  | Cancel
  | Subscribed of int option

let decode feed ~receipt_ns payload =
  match feed with
  | Sip ->
    Result.map (W.Sip.parse_frame payload) ~f:(fun msgs ->
      List.map msgs ~f:(function
        | W.Sip.Trade t -> Ev (Trade (W.trade_obs_of_sip t ~receipt_ns))
        | Quote q -> Ev (Quote (W.quote_obs_of_sip q ~receipt_ns))
        | Correction _ -> Correction
        | Cancel_error _ -> Cancel
        | Success _ -> Ev Control
        | Subscription raw -> Subscribed (sip_subscribed raw)
        | Error { code; _ } -> Ev (Error code)))
  | Opra ->
    Result.map (W.Opra.parse_frame payload) ~f:(fun msgs ->
      List.map msgs ~f:(function
        | W.Opra.Trade t -> Ev (Trade (W.trade_obs_of_opra t ~receipt_ns))
        | Quote q -> Ev (Quote (W.quote_obs_of_opra q ~receipt_ns))
        | Success _ -> Ev Control
        | Subscription v -> Subscribed (opra_subscribed v)
        | Error { code; _ } -> Ev (Error (opra_code code))))
;;

(* Session gates merge into one record; a missing edge is a gap of its own. *)
let merge_stats (a : G.stats) (b : G.stats) : G.stats =
  { messages = a.messages + b.messages
  ; quotes = a.quotes + b.quotes
  ; trades = a.trades + b.trades
  ; aligned_trades = a.aligned_trades + b.aligned_trades
  ; aligned_volume = a.aligned_volume + b.aligned_volume
  ; trade_volume = a.trade_volume + b.trade_volume
  ; quote_age_violations = a.quote_age_violations + b.quote_age_violations
  ; missing_quote = a.missing_quote + b.missing_quote
  ; slow_client_407 = a.slow_client_407 + b.slow_client_407
  ; subscription_errors = a.subscription_errors + b.subscription_errors
  ; other_errors = a.other_errors + b.other_errors
  ; disconnects = a.disconnects + b.disconnects
  ; gaps = a.gaps + b.gaps
  ; max_gap_ns = Int.max a.max_gap_ns b.max_gap_ns
  ; max_backlog_ns = Int.max a.max_backlog_ns b.max_backlog_ns
  ; backlog_violations = a.backlog_violations + b.backlog_violations
  ; receipt_regressions = a.receipt_regressions + b.receipt_regressions
  }
;;

type session_gate =
  { session : session
  ; gate : G.t
  ; mutable first : int option
  ; mutable last : int option
  }

let edge_gaps ~gap_ns sg =
  let s = G.stats sg.gate in
  let silences =
    match sg.first, sg.last with
    | Some first, Some last -> [ first - sg.session.open_ns; sg.session.close_ns - last ]
    | _ -> [ sg.session.close_ns - sg.session.open_ns ]
  in
  List.fold silences ~init:s ~f:(fun (s : G.stats) silence ->
    if silence > gap_ns
    then { s with gaps = s.gaps + 1; max_gap_ns = Int.max s.max_gap_ns silence }
    else s)
;;

let replay
      ?(max_quote_age_ns = W.ns_per_s)
      ?(gap_ns = 5 * W.ns_per_s)
      feed
      ~sessions
      ~(health : Health.t list)
      lines
  =
  let gates =
    List.map sessions ~f:(fun session ->
      { session; gate = G.create ~max_quote_age_ns ~gap_ns (); first = None; last = None })
  in
  let quotes = ref []
  and trades = ref []
  and problems = Queue.create ()
  and errors = Int.Table.create () in
  let t =
    ref
      { lines = 0
      ; envelopes = 0
      ; malformed_envelopes = 0
      ; undecodable_frames = 0
      ; quotes = 0
      ; trades = 0
      ; corrections = 0
      ; cancels = 0
      ; controls = 0
      ; server_errors = []
      ; disconnects = 0
      ; outside_sessions = 0
      ; mono_regressions = 0
      ; subscribed_quotes = None
      }
  in
  let problem fmt =
    ksprintf
      (fun msg -> if Queue.length problems < max_problems then Queue.enqueue problems msg)
      fmt
  in
  (* Outside sessions silence is expected, but a server error, a disconnect or a
     clock stepping back still counts: a 405 usually arrives at subscribe time,
     before the open. *)
  let off = ref (G.stats (G.create ())) in
  let off_last = ref None in
  let observe_off ~receipt_ns (ev : G.event) =
    let o = !off in
    let o =
      match !off_last with
      | Some last when receipt_ns < last ->
        { o with receipt_regressions = o.receipt_regressions + 1 }
      | _ -> o
    in
    off_last
    := Some (Option.value_map !off_last ~default:receipt_ns ~f:(Int.max receipt_ns));
    off
    := match ev with
       | Error 407 -> { o with slow_client_407 = o.slow_client_407 + 1 }
       | Error (405 | 413) -> { o with subscription_errors = o.subscription_errors + 1 }
       | Error _ -> { o with other_errors = o.other_errors + 1 }
       | Disconnect -> { o with disconnects = o.disconnects + 1 }
       | Quote _ | Trade _ | Control -> o
  in
  let observe ~receipt_ns ev =
    match
      List.find gates ~f:(fun sg ->
        receipt_ns >= sg.session.open_ns && receipt_ns < sg.session.close_ns)
    with
    | None ->
      t := { !t with outside_sessions = !t.outside_sessions + 1 };
      observe_off ~receipt_ns ev
    | Some sg ->
      if Option.is_none sg.first then sg.first <- Some receipt_ns;
      sg.last
      <- Some (Option.value_map sg.last ~default:receipt_ns ~f:(Int.max receipt_ns));
      G.observe sg.gate ~receipt_ns ev
  in
  let disconnects =
    List.filter health ~f:(fun h ->
      String.equal h.kind "disconnect"
      && List.mem (feed_names feed) h.feed ~equal:String.equal)
    |> List.map ~f:(fun h -> h.utc_ns)
    |> List.sort ~compare:Int.compare
    |> ref
  in
  let flush_disconnects ~upto =
    let due, later = List.split_while !disconnects ~f:(fun d -> d <= upto) in
    disconnects := later;
    List.iter due ~f:(fun d ->
      t := { !t with disconnects = !t.disconnects + 1 };
      observe ~receipt_ns:d Disconnect)
  in
  let last_mono = Int.Table.create () in
  List.iteri lines ~f:(fun i line ->
    t := { !t with lines = !t.lines + 1 };
    if not (String.is_empty (String.strip line))
    then (
      match Envelope.read line with
      | Error e ->
        t := { !t with malformed_envelopes = !t.malformed_envelopes + 1 };
        problem "line %d: bad envelope: %s" (i + 1) e
      | Ok env ->
        t := { !t with envelopes = !t.envelopes + 1 };
        (match Hashtbl.find last_mono env.conn with
         | Some m when env.mono_ns < m ->
           t := { !t with mono_regressions = !t.mono_regressions + 1 }
         | _ -> ());
        Hashtbl.set last_mono ~key:env.conn ~data:env.mono_ns;
        flush_disconnects ~upto:(env.recv_ns - 1);
        let receipt_ns = env.recv_ns in
        (match decode feed ~receipt_ns env.payload with
         | Error e ->
           t := { !t with undecodable_frames = !t.undecodable_frames + 1 };
           problem "line %d: undecodable %s frame: %s" (i + 1) (feed_to_string feed) e
         | Ok items ->
           List.iter items ~f:(function
             | Ev ev ->
               (match ev with
                | Quote q ->
                  quotes := q :: !quotes;
                  t := { !t with quotes = !t.quotes + 1 }
                | Trade tr ->
                  trades := tr :: !trades;
                  t := { !t with trades = !t.trades + 1 }
                | Error code ->
                  Hashtbl.update errors code ~f:(fun n -> 1 + Option.value n ~default:0)
                | Control -> t := { !t with controls = !t.controls + 1 }
                | Disconnect -> ());
               observe ~receipt_ns ev
             | Correction ->
               t := { !t with corrections = !t.corrections + 1 };
               observe ~receipt_ns Control
             | Cancel ->
               t := { !t with cancels = !t.cancels + 1 };
               observe ~receipt_ns Control
             | Subscribed n ->
               t := { !t with controls = !t.controls + 1; subscribed_quotes = n };
               observe ~receipt_ns Control))));
  flush_disconnects ~upto:Int.max_value;
  let health =
    List.fold (List.map gates ~f:(edge_gaps ~gap_ns)) ~init:!off ~f:merge_stats
  in
  { feed
  ; quotes = List.rev !quotes
  ; trades = List.rev !trades
  ; health
  ; tally =
      { !t with
        server_errors =
          Hashtbl.to_alist errors |> List.sort ~compare:[%compare: int * int]
      }
  ; problems = Queue.to_list problems
  }
;;

let replay_ok s = s.tally.malformed_envelopes = 0 && s.tally.undecodable_frames = 0

external zstd_decompress : string -> string = "mmfabric_zstd_decompress"

let read_lines path =
  match In_channel.read_all path with
  | exception Sys_error e -> Error e
  | raw ->
    let text =
      if String.is_suffix path ~suffix:".zst"
      then (
        try Ok (zstd_decompress raw) with
        | exn -> Error (sprintf "%s: %s" path (Exn.to_string exn)))
      else Ok raw
    in
    Result.map text ~f:(fun text ->
      String.split_lines text |> List.filter ~f:(fun l -> not (String.is_empty l)))
;;

(* ---- Plans ---- *)

type evidence_input =
  { borrow : (string * F1.evidence) list
  ; execution_capacity : F1.evidence
  }

type f1_plan =
  { sessions : session list
  ; params : F1.params
  ; vbar : (string * float) list
  ; risk_scale : (string * float) list
  ; evidence : evidence_input
  }

type f2_plan =
  { sessions : session list
  ; pairs : (string * string) list
  ; contracts : F2.contract list
  ; notional : float
  }

open Result.Let_syntax

let member key = function
  | `Assoc fields -> field fields key
  | _ -> None
;;

let require key j =
  match member key j with
  | Some v -> Ok v
  | None -> Error (sprintf "missing %S" key)
;;

let to_float key = function
  | `Int n -> Ok (Float.of_int n)
  | `Float f when Float.is_finite f -> Ok f
  | _ -> Error (sprintf "%S: want a finite number" key)
;;

let to_string key = function
  | `String s -> Ok s
  | _ -> Error (sprintf "%S: want a string" key)
;;

let num key j = Result.bind (require key j) ~f:(to_float key)
let str key j = Result.bind (require key j) ~f:(to_string key)

let time key j =
  let%bind s = str key j in
  Result.map_error (W.parse_rfc3339 s) ~f:(fun e -> sprintf "%S: %s" key e)
;;

let list key j =
  match require key j with
  | Ok (`List l) -> Ok l
  | Ok _ -> Error (sprintf "%S: want a list" key)
  | Error e -> Error e
;;

let all l = Result.all l

let sessions_of j =
  let%bind l = list "sessions" j in
  let%bind sessions =
    all
      (List.map l ~f:(fun s ->
         let%bind open_ns = time "open" s in
         match member "close" s with
         | None -> Ok (regular_session ~open_ns)
         | Some _ ->
           let%bind close_ns = time "close" s in
           if close_ns > open_ns
           then Ok { open_ns; close_ns }
           else Error "close before open"))
  in
  let sorted = List.sort sessions ~compare:(fun a b -> Int.compare a.open_ns b.open_ns) in
  let rec disjoint = function
    | a :: (b :: _ as rest) -> a.close_ns <= b.open_ns && disjoint rest
    | _ -> true
  in
  if List.is_empty sorted
  then Error "no sessions"
  else if not (disjoint sorted)
  then Error "sessions overlap"
  else Ok sorted
;;

let by_symbol key j ~f =
  match require key j with
  | Ok (`Assoc kvs) ->
    all
      (List.map kvs ~f:(fun (k, v) -> Result.map (f (key ^ "." ^ k) v) ~f:(fun x -> k, x)))
  | Ok _ -> Error (sprintf "%S: want an object" key)
  | Error e -> Error e
;;

let evidence_of key = function
  | `String "verified" -> Ok F1.Verified
  | `String "unverified" -> Ok F1.Unverified
  | _ -> Error (sprintf "%S: want \"verified\" or \"unverified\"" key)
;;

let params_of j : (F1.params, string) result =
  let%bind p = require "params" j in
  let n k = num k p in
  let%bind half_life_s = n "half_life_s" in
  let%bind kappa = n "kappa" in
  let%bind kappa_f = n "kappa_f" in
  let%bind lambda_a = n "lambda_a" in
  let%bind lambda_e = n "lambda_e" in
  let%bind sigma_a = n "sigma_a" in
  let%bind sigma_e = n "sigma_e" in
  let%bind sigma_f = n "sigma_f" in
  let%bind theta_a = n "theta_a" in
  let%bind theta_e = n "theta_e" in
  let%bind theta_f = n "theta_f" in
  let%bind r_a = n "r_a" in
  let%bind r_e = n "r_e" in
  let%bind r_f = n "r_f" in
  Ok
    { F1.half_life_s
    ; kappa
    ; kappa_f
    ; lambda_a
    ; lambda_e
    ; sigma_a
    ; sigma_e
    ; sigma_f
    ; theta_a
    ; theta_e
    ; theta_f
    ; r_a
    ; r_e
    ; r_f
    }
;;

let per_stock key j =
  let%bind kvs = by_symbol key j ~f:to_float in
  match
    List.find F1.universe ~f:(fun (p : F1.pair) ->
      not (List.Assoc.mem kvs ~equal:String.equal p.stock))
  with
  | Some p -> Error (sprintf "%S: missing %s" key p.stock)
  | None -> Ok kvs
;;

let f1_plan_of_json j =
  let%bind sessions = sessions_of j in
  let%bind params = params_of j in
  let%bind vbar = per_stock "vbar" j in
  let%bind risk_scale = per_stock "risk_scale" j in
  let%bind borrow =
    match member "borrow" j with
    | None -> Ok []
    | Some _ -> by_symbol "borrow" j ~f:evidence_of
  in
  let%bind execution_capacity =
    match member "execution_capacity" j with
    | None -> Ok F1.Unverified
    | Some v -> evidence_of "execution_capacity" v
  in
  Ok { sessions; params; vbar; risk_scale; evidence = { borrow; execution_capacity } }
;;

let contract_of c : (F2.contract, string) result =
  let%bind symbol = str "symbol" c in
  let%bind underlying = str "underlying" c in
  let%bind strike = num "strike" c in
  let%bind expiry_ns = time "expiry" c in
  let%bind right =
    match member "right" c with
    | Some (`String "call") -> Ok F2.Call
    | Some (`String "put") -> Ok F2.Put
    | _ -> Error "\"right\": want \"call\" or \"put\""
  in
  let%bind multiplier = num "multiplier" c in
  if Float.(strike <= 0. || multiplier <= 0.)
  then Error (sprintf "contract %s: strike and multiplier must be positive" symbol)
  else Ok { F2.symbol; underlying; strike; expiry_ns; right; multiplier }
;;

let f2_plan_of_json j =
  let%bind sessions = sessions_of j in
  let%bind () =
    if List.length sessions = 2 then Ok () else Error "F2 needs exactly two sessions"
  in
  let%bind pairs =
    let%bind l = list "pairs" j in
    all
      (List.map l ~f:(fun p ->
         let%bind u = str "underlying" p in
         let%bind e = str "etf" p in
         Ok (u, e)))
  in
  let%bind contracts =
    let%bind l = list "contracts" j in
    all (List.map l ~f:contract_of)
  in
  let%bind notional =
    match member "notional" j with
    | None -> Ok 10_000.
    | Some v -> to_float "notional" v
  in
  if List.is_empty pairs || List.is_empty contracts
  then Error "F2 needs pairs and contracts"
  else if Float.(notional <= 0.)
  then Error "notional must be positive"
  else Ok { sessions; pairs; contracts; notional }
;;

let f2_windows cfg (plan : f2_plan) session =
  List.concat_map plan.pairs ~f:(fun (underlying, etf) ->
    List.init 26 ~f:(fun k ->
      F2.make_window cfg ~t0:(session.open_ns + (k * 15 * ns_per_min)) ~underlying ~etf))
  |> List.filter ~f:(fun (w : F2.window) -> w.exit_ <= session.close_ns)
  |> List.sort ~compare:(fun (a : F2.window) b -> Int.compare a.t0 b.t0)
;;

(* ---- JSON ---- *)

let jnum f = if Float.is_finite f then `Float f else `Null
let jopt o ~f = Option.value_map o ~default:`Null ~f
let jtime ns = `String (W.format_rfc3339 ns)

let stats_json (s : G.stats) =
  `Assoc
    [ "messages", `Int s.messages
    ; "quotes", `Int s.quotes
    ; "trades", `Int s.trades
    ; "aligned_trades", `Int s.aligned_trades
    ; "aligned_volume", `Int s.aligned_volume
    ; "trade_volume", `Int s.trade_volume
    ; "quote_age_violations", `Int s.quote_age_violations
    ; "missing_quote", `Int s.missing_quote
    ; "slow_client_407", `Int s.slow_client_407
    ; "subscription_errors", `Int s.subscription_errors
    ; "other_errors", `Int s.other_errors
    ; "disconnects", `Int s.disconnects
    ; "gaps", `Int s.gaps
    ; "max_gap_ns", `Int s.max_gap_ns
    ; ( "max_backlog_ns"
      , if s.max_backlog_ns = Int.min_value then `Null else `Int s.max_backlog_ns )
    ; "backlog_violations", `Int s.backlog_violations
    ; "receipt_regressions", `Int s.receipt_regressions
    ; "healthy", `Bool (G.healthy s)
    ]
;;

let stream_json s =
  let t = s.tally in
  `Assoc
    [ "feed", `String (feed_to_string s.feed)
    ; "ok", `Bool (replay_ok s)
    ; ( "tally"
      , `Assoc
          [ "lines", `Int t.lines
          ; "envelopes", `Int t.envelopes
          ; "malformed_envelopes", `Int t.malformed_envelopes
          ; "undecodable_frames", `Int t.undecodable_frames
          ; "quotes", `Int t.quotes
          ; "trades", `Int t.trades
          ; "corrections", `Int t.corrections
          ; "cancels", `Int t.cancels
          ; "controls", `Int t.controls
          ; ( "server_errors"
            , `Assoc (List.map t.server_errors ~f:(fun (c, n) -> Int.to_string c, `Int n))
            )
          ; "disconnects", `Int t.disconnects
          ; "outside_sessions", `Int t.outside_sessions
          ; "mono_regressions", `Int t.mono_regressions
          ; "subscribed_quotes", jopt t.subscribed_quotes ~f:(fun n -> `Int n)
          ] )
    ; "health", stats_json s.health
    ; "problems", `List (List.map s.problems ~f:(fun p -> `String p))
    ]
;;

let sessions_json sessions =
  `List
    (List.map sessions ~f:(fun s ->
       `Assoc [ "open", jtime s.open_ns; "close", jtime s.close_ns ]))
;;

type outcome =
  | Pass
  | Kill
  | Machinery_failed

let outcome_to_string = function
  | Pass -> "pass"
  | Kill -> "kill"
  | Machinery_failed -> "machinery_failed"
;;

let evidence_string = function
  | F1.Verified -> "verified"
  | Unverified -> "unverified"
;;

let session_index sessions ns =
  List.foldi sessions ~init:0 ~f:(fun i acc s -> if s.open_ns <= ns then i else acc)
;;

(* Whole calendar days from the first open through the last session's day. *)
let elapsed_days sessions =
  match sessions, List.last sessions with
  | first :: _, Some last ->
    Float.of_int (((last.open_ns - first.open_ns) / ns_per_day) + 1)
  | _ -> 1.
;;

(* One [Live_eval.obs]. *)
let obs_json
      ~session
      ~cluster
      ~challenger
      ~baseline
      ~challenger_risk
      ~baseline_risk
      ~challenger_active
      ~baseline_active
      ~positions_differ
      ~complete
  =
  `Assoc
    [ "session", `Int session
    ; "cluster", `Int cluster
    ; "challenger", jnum challenger
    ; "baseline", jnum baseline
    ; "challenger_risk", jnum challenger_risk
    ; "baseline_risk", jnum baseline_risk
    ; "challenger_active", `Bool challenger_active
    ; "baseline_active", `Bool baseline_active
    ; "positions_differ", `Bool positions_differ
    ; "complete", `Bool complete
    ]
;;

let live_eval_json ~normalization ~matching ~sessions ~obs ~attestations =
  `Assoc
    [ "stage", `String "48h_gate"
    ; ( "config"
      , `Assoc [ "normalization", `String normalization; "matching", `String matching ] )
    ; ( "sample"
      , `Assoc
          [ "obs", `List obs
          ; "sessions", `List [ `Int 0; `Int (List.length sessions) ]
          ; "elapsed_days", jnum (elapsed_days sessions)
          ; ( "attestations"
            , `List
                (List.map attestations ~f:(fun (name, v) ->
                   `Assoc [ "name", `String name; "value", jopt v ~f:(fun b -> `Bool b) ]))
            )
          ] )
    ]
;;

(* ---- F1 ---- *)

type f1_report =
  { gate_episodes : F1.gate_episode list
  ; verdict : F1.verdict
  ; outcome : outcome
  ; json : Yojson.Safe.t
  }

(* Cluster ids by merging overlapping closed [a, exit] intervals, as
   [F1.distinct_clusters] counts them. *)
let cluster_ids intervals =
  let order =
    List.mapi intervals ~f:(fun i iv -> i, iv)
    |> List.sort ~compare:(fun (_, (a1, _)) (_, (a2, _)) -> Int.compare a1 a2)
  in
  let ids = Array.create ~len:(List.length intervals) 0 in
  let (_ : int * int option) =
    List.fold order ~init:(-1, None) ~f:(fun (id, reach) (i, (lo, hi)) ->
      let id, reach =
        match reach with
        | Some r when lo <= r -> id, Int.max r hi
        | _ -> id + 1, hi
      in
      ids.(i) <- id;
      id, Some reach)
  in
  Array.to_list ids
;;

let params_json (p : F1.params) =
  `Assoc
    [ "half_life_s", jnum p.half_life_s
    ; "kappa", jnum p.kappa
    ; "kappa_f", jnum p.kappa_f
    ; "lambda_a", jnum p.lambda_a
    ; "lambda_e", jnum p.lambda_e
    ; "sigma_a", jnum p.sigma_a
    ; "sigma_e", jnum p.sigma_e
    ; "sigma_f", jnum p.sigma_f
    ; "theta_a", jnum p.theta_a
    ; "theta_e", jnum p.theta_e
    ; "theta_f", jnum p.theta_f
    ; "r_a", jnum p.r_a
    ; "r_e", jnum p.r_e
    ; "r_f", jnum p.r_f
    ]
;;

let floats kvs = `Assoc (List.map kvs ~f:(fun (k, v) -> k, jnum v))

let f1_gate ?(config = F1.default_config) (plan : f1_plan) ~sip =
  let feed = F1.feed_of_obs sip.quotes sip.trades in
  let minutes =
    List.concat_map plan.sessions ~f:(fun s ->
      F1.schedule ~session_open_ns:s.open_ns |> List.filter ~f:(fun m -> m < s.close_ns))
  in
  let lookup kvs (pair : F1.pair) =
    List.Assoc.find_exn kvs ~equal:String.equal pair.stock
  in
  let borrow (ep : F1.episode) =
    List.Assoc.find plan.evidence.borrow ~equal:String.equal ep.pair.hedge
    |> Option.value ~default:F1.Unverified
  in
  let gate_episodes, verdict =
    F1.run_gate
      config
      ~params:plan.params
      feed
      ~minutes
      ~vbar:(lookup plan.vbar)
      ~risk_scale:(fun ep -> lookup plan.risk_scale ep.pair)
      ~borrow
      ~execution_capacity:plan.evidence.execution_capacity
  in
  let feed_healthy = G.healthy sip.health in
  let ok = replay_ok sip in
  let outcome =
    if (not ok) || not feed_healthy
    then Machinery_failed
    else if verdict.killed
    then Kill
    else Pass
  in
  let selected (g : F1.gate_episode) =
    Option.value_map g.diagnostics ~default:false ~f:F1.challenger_selects
  in
  let clusters =
    cluster_ids (List.map gate_episodes ~f:(fun g -> g.episode.a, g.episode.exit_ns))
  in
  let episode_json (g : F1.gate_episode) cluster =
    let ep = g.episode in
    `Assoc
      [ "stock", `String ep.pair.stock
      ; "hedge", `String ep.pair.hedge
      ; "t0", jtime ep.t0
      ; "entry", jtime ep.entry_ns
      ; "exit", jtime ep.exit_ns
      ; "cluster", `Int cluster
      ; "outcome", `String (Sexp.to_string (F1.sexp_of_outcome ep.outcome))
      ; "d_t0", jnum ep.d_t0
      ; "d_d", jopt ep.d_d ~f:jnum
      ; ( "execution"
        , jopt g.execution ~f:(fun (e : F1.execution) ->
            floats
              [ "d_u", e.d_u
              ; "d_v", e.d_v
              ; "gross", e.gross
              ; "spread_cost", e.spread_cost
              ; "fixed_commission", e.fixed_commission
              ; "optimistic_net", e.optimistic_net
              ]) )
      ; ( "diagnostics"
        , jopt g.diagnostics ~f:(fun (d : F1.diagnostics) ->
            `Assoc
              [ "c_slow", jopt d.c_slow ~f:jnum
              ; "delta_r", jopt d.delta_r ~f:jnum
              ; "c_impact", jopt d.c_impact ~f:jnum
              ; "p_exhausted", jnum d.p_exhausted
              ; "i_e_d", jnum d.i_e_d
              ; "g_e", jnum d.g_e
              ]) )
      ; "selected", `Bool (selected g)
      ; "risk_scale", jnum g.risk_scale
      ; "borrow", `String (evidence_string g.borrow)
      ]
  in
  let obs =
    List.map2_exn gate_episodes clusters ~f:(fun g cluster ->
      let ep = g.episode in
      let entered = F1.equal_outcome ep.outcome Entered in
      let chosen = entered && selected g in
      let y = Option.value_map g.execution ~default:0. ~f:(fun e -> e.optimistic_net) in
      let complete =
        match ep.outcome with
        | Entered -> Option.is_some g.execution && Option.is_some g.diagnostics
        | Unstable -> true
        | Invalid_at_d -> false
      in
      obs_json
        ~session:(session_index plan.sessions ep.t0)
        ~cluster
        ~challenger:(if chosen then y else 0.)
        ~baseline:(if entered then y else 0.)
        ~challenger_risk:(if chosen then g.risk_scale else 0.)
        ~baseline_risk:(if entered then g.risk_scale else 0.)
        ~challenger_active:chosen
        ~baseline_active:entered
          (* The challenger only filters the baseline: when both trade, they hold the
           same position. *)
        ~positions_differ:(Bool.( <> ) chosen entered)
        ~complete)
  in
  let entered_borrow =
    List.filter gate_episodes ~f:(fun g -> F1.equal_outcome g.episode.outcome Entered)
    |> List.map ~f:(fun g -> F1.equal_evidence g.borrow Verified)
  in
  let attestations =
    [ ( "borrow"
      , if List.is_empty entered_borrow
        then None
        else Some (List.exists entered_borrow ~f:Fn.id) )
    ; ( "execution_capacity"
      , Some (F1.equal_evidence plan.evidence.execution_capacity Verified) )
    ; "identifiability", Some (Result.is_ok (F1.validate plan.params))
    ; "feed_health", Some feed_healthy
    ; "replay_integrity", Some ok
    ]
  in
  let json =
    `Assoc
      [ "schema", `String "f1_f2_replay/1"
      ; "finalist", `String "F1"
      ; "outcome", `String (outcome_to_string outcome)
      ; ( "plan"
        , `Assoc
            [ "sessions", sessions_json plan.sessions
            ; "params", params_json plan.params
            ; "vbar", floats plan.vbar
            ; "risk_scale", floats plan.risk_scale
            ; ( "borrow"
              , `Assoc
                  (List.map plan.evidence.borrow ~f:(fun (k, e) ->
                     k, `String (evidence_string e))) )
            ; ( "execution_capacity"
              , `String (evidence_string plan.evidence.execution_capacity) )
            ] )
      ; "minutes", `Int (List.length minutes)
      ; "replay", `Assoc [ "sip", stream_json sip ]
      ; "episodes", `List (List.map2_exn gate_episodes clusters ~f:episode_json)
      ; ( "gate"
        , `Assoc
            [ ( "tests"
              , `List
                  (List.map verdict.tests ~f:(fun (t : F1.test) ->
                     `Assoc
                       [ "name", `String t.name
                       ; "passed", `Bool t.passed
                       ; "detail", `String t.detail
                       ])) )
            ; "killed", `Bool verdict.killed
            ] )
      ; ( "live_eval"
        , live_eval_json
            ~normalization:"per_challenger_trade"
            ~matching:"risk_matched"
            ~sessions:plan.sessions
            ~obs
            ~attestations )
      ]
  in
  { gate_episodes; verdict; outcome; json }
;;

(* ---- F2 ---- *)

type f2_report =
  { gates : F2.gate list
  ; outcome : outcome
  ; json : Yojson.Safe.t
  }

let window_json (w : F2.window) =
  `Assoc
    [ "underlying", `String w.underlying
    ; "etf", `String w.etf
    ; "t0", jtime w.t0
    ; "t1", jtime w.t1
    ; "entry", jtime w.entry
    ; "exit", jtime w.exit_
    ]
;;

let bucket_string b = Sexp.to_string (F2.sexp_of_bucket b)

let row_json (r : F2.bucket_row) =
  `Assoc
    [ "count", `Int r.count
    ; "volume", `Int r.volume
    ; "abs_dollar_delta", jnum r.abs_dollar_delta
    ; "bound_exposure", jnum r.bound_exposure
    ]
;;

let keyed_rows rows =
  `List
    (List.map rows ~f:(fun ((k, b), r) ->
       `Assoc [ "key", `String k; "bucket", `String (bucket_string b); "row", row_json r ]))
;;

let gate_json (g : F2.gate) =
  `Assoc
    [ "name", `String g.name
    ; "passed", `Bool g.passed
    ; "reasons", `List (List.map g.reasons ~f:(fun r -> `String r))
    ]
;;

let observed_json (o : F2.observed) =
  `Assoc
    [ "window", window_json o.window
    ; ( "by_shift"
      , `List
          (List.map o.by_shift ~f:(fun (m : F2.marked) ->
             `Assoc
               [ "shift_ns", `Int m.shift_ns
               ; "d", jnum m.d
               ; "g", jnum m.g
               ; "a", jnum m.a
               ; "d_base", jnum m.d_base
               ; "eligible_volume", `Int m.eligible_volume
               ; "aligned_volume", `Int m.aligned_volume
               ])) )
    ; ( "responses"
      , jopt o.responses ~f:(fun (r : F2.responses) ->
          floats [ "r_obs", r.r_obs; "r_wait", r.r_wait; "r_post", r.r_post ]) )
    ; "cost_entry", jopt o.cost_entry ~f:jnum
    ; "cost_observed", jopt o.cost_observed ~f:jnum
    ]
;;

let f2_gate_windows
      ?(config = F2.default_config)
      (plan : f2_plan)
      ~session1
      ~session2
      ~sip
      ~opra
  =
  let feed = F2.feed_of_obs (sip.quotes @ opra.quotes) (sip.trades @ opra.trades) in
  let observe ws =
    List.map ws ~f:(fun w ->
      w, F2.observe config feed ~contracts:plan.contracts ~notional:plan.notional w)
  in
  let o1 = observe session1
  and o2 = observe session2 in
  let observed l = List.filter_map l ~f:snd in
  let all_observed = observed o1 @ observed o2 in
  let subscribed = Option.value opra.tally.subscribed_quotes ~default:0 in
  let gate_a =
    F2.gate_a config ~opra:opra.health ~sip:sip.health ~subscribed all_observed
  in
  let gate_b, distribution = F2.gate_b config all_observed in
  let gate_c, calibration, _ =
    F2.gate_c config ~session1:(observed o1) ~session2:(observed o2)
  in
  let gates = [ gate_a; gate_b; gate_c ] in
  let ok = replay_ok sip && replay_ok opra in
  let outcome =
    if not ok
    then Machinery_failed
    else if List.for_all gates ~f:(fun g -> g.passed)
    then Pass
    else Kill
  in
  let decision_json (d : F2.decision) =
    `Assoc
      [ "window", window_json d.window
      ; "direction", `Int d.direction
      ; "j_hat", jnum d.j_hat
      ; "base_direction", `Int d.base_direction
      ; "structural_net", jnum d.structural_net
      ; "baseline_net", jnum d.baseline_net
      ; "post_gross", jnum d.post_gross
      ]
  in
  (* Every scheduled session-two window is one observation; an unobserved or
     undecided window is flat and incomplete. *)
  let decisions =
    List.map o2 ~f:(fun (w, o) -> w, Option.bind o ~f:(F2.decide config calibration))
  in
  let obs =
    List.mapi decisions ~f:(fun i (_, d) ->
      let session = 1 in
      match d with
      | None ->
        obs_json
          ~session
          ~cluster:i
          ~challenger:0.
          ~baseline:0.
          ~challenger_risk:0.
          ~baseline_risk:0.
          ~challenger_active:false
          ~baseline_active:false
          ~positions_differ:false
          ~complete:false
      | Some d ->
        let ch_active = d.direction <> 0
        and base_active = d.base_direction <> 0 in
        obs_json
          ~session
          ~cluster:i
          ~challenger:d.structural_net
          ~baseline:d.baseline_net
          ~challenger_risk:(if ch_active then 1. else 0.)
          ~baseline_risk:(if base_active then 1. else 0.)
          ~challenger_active:ch_active
          ~baseline_active:base_active
            (* Equal directions are equal unit positions with equal net P&L. *)
          ~positions_differ:(d.direction <> d.base_direction)
          ~complete:true)
  in
  let healthy = G.healthy opra.health && G.healthy sip.health in
  let attestations =
    [ "feed_health", Some healthy
    ; "subscribed_all", Some (subscribed >= config.intended_contracts)
    ; "replay_integrity", Some ok
    ]
  in
  let unobserved l = List.count l ~f:(fun (_, o) -> Option.is_none o) in
  let json =
    `Assoc
      [ "schema", `String "f1_f2_replay/1"
      ; "finalist", `String "F2"
      ; "outcome", `String (outcome_to_string outcome)
      ; ( "plan"
        , `Assoc
            [ "sessions", sessions_json plan.sessions
            ; ( "pairs"
              , `List
                  (List.map plan.pairs ~f:(fun (u, e) ->
                     `Assoc [ "underlying", `String u; "etf", `String e ])) )
            ; ( "contracts"
              , `List
                  (List.map plan.contracts ~f:(fun (c : F2.contract) ->
                     `Assoc
                       [ "symbol", `String c.symbol
                       ; "underlying", `String c.underlying
                       ; "strike", jnum c.strike
                       ; "expiry", jtime c.expiry_ns
                       ; ( "right"
                         , `String
                             (match c.right with
                              | Call -> "call"
                              | Put -> "put") )
                       ; "multiplier", jnum c.multiplier
                       ])) )
            ; "notional", jnum plan.notional
            ] )
      ; ( "windows"
        , `Assoc
            [ "session1", `Int (List.length session1)
            ; "session2", `Int (List.length session2)
            ; "unobserved_session1", `Int (unobserved o1)
            ; "unobserved_session2", `Int (unobserved o2)
            ] )
      ; "replay", `Assoc [ "sip", stream_json sip; "opra", stream_json opra ]
      ; "subscribed", `Int subscribed
      ; "observed", `List (List.map all_observed ~f:observed_json)
      ; "gates", `List (List.map gates ~f:gate_json)
      ; ( "distribution"
        , `Assoc
            [ ( "overall"
              , `List
                  (List.map distribution.overall ~f:(fun (b, r) ->
                     `Assoc [ "bucket", `String (bucket_string b); "row", row_json r ])) )
            ; "by_venue", keyed_rows distribution.by_venue
            ; "by_underlying", keyed_rows distribution.by_underlying
            ] )
      ; ( "calibration"
        , floats
            [ "lambda_total", calibration.lambda_total
            ; "lambda_post", calibration.lambda_post
            ] )
      ; ( "decisions"
        , `List
            (List.filter_map decisions ~f:(fun (_, d) -> Option.map d ~f:decision_json)) )
      ; ( "live_eval"
        , live_eval_json
            ~normalization:"per_observation"
            ~matching:"unit"
            ~sessions:plan.sessions
            ~obs
            ~attestations )
      ]
  in
  { gates; outcome; json }
;;

let f2_gate ?(config = F2.default_config) (plan : f2_plan) ~sip ~opra =
  match plan.sessions with
  | [ s1; s2 ] ->
    f2_gate_windows
      ~config
      plan
      ~session1:(f2_windows config plan s1)
      ~session2:(f2_windows config plan s2)
      ~sip
      ~opra
  | _ -> invalid_arg "F1_f2_replay.f2_gate: F2 needs exactly two sessions"
;;

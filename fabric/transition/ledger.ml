(* Storage and compatibility limits: wiki/systems/ledger.md. *)

module Time : sig
  type t

  val of_unix_us : int -> (t, string) result
  val to_unix_us : t -> int
  val add_us : t -> int -> (t, string) result
  val of_iso : string -> (t, string) result
  val to_iso : t -> string
  val compare : t -> t -> int
end = struct
  type t = int

  let day_us = 86_400_000_000
  let fdiv a b = if a >= 0 then a / b else -((-a + b - 1) / b)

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

  let is_leap y = (y mod 4 = 0 && y mod 100 <> 0) || y mod 400 = 0

  let days_in_month y m =
    match m with
    | 2 -> if is_leap y then 29 else 28
    | 4 | 6 | 9 | 11 -> 30
    | _ -> 31
  ;;

  let min_us = days_from_civil 1 1 1 * day_us
  let max_us = ((days_from_civil 9999 12 31 + 1) * day_us) - 1

  let of_unix_us us =
    if us < min_us || us > max_us
    then Error (Printf.sprintf "instant outside years 0001-9999 (%d us)" us)
    else Ok us
  ;;

  let to_unix_us t = t
  let add_us t d = of_unix_us (t + d)
  let compare = Int.compare

  let to_iso us =
    let day = fdiv us day_us in
    let rem = us - (day * day_us) in
    let y, m, d = civil_from_days day in
    let secs = rem / 1_000_000
    and frac = rem mod 1_000_000 in
    let base =
      Printf.sprintf
        "%04d-%02d-%02dT%02d:%02d:%02d"
        y
        m
        d
        (secs / 3600)
        (secs / 60 mod 60)
        (secs mod 60)
    in
    (if frac = 0 then base else Printf.sprintf "%s.%06d" base frac) ^ "+00:00"
  ;;

  let pow10 = [| 1; 10; 100; 1_000; 10_000; 100_000; 1_000_000 |]

  let of_iso s =
    let n = String.length s in
    let bad () = raise_notrace Exit in
    let is_digit k =
      k < n
      &&
      match s.[k] with
      | '0' .. '9' -> true
      | _ -> false
    in
    let num i len =
      if i + len > n then bad ();
      let rec go k acc =
        if k = i + len
        then acc
        else if is_digit k
        then go (k + 1) ((acc * 10) + Char.code s.[k] - 48)
        else bad ()
      in
      go i 0
    in
    let expect i c = if i >= n || s.[i] <> c then bad () in
    let parse () =
      let y = num 0 4 in
      expect 4 '-';
      let mo = num 5 2 in
      expect 7 '-';
      let d = num 8 2 in
      expect 10 'T';
      let hh = num 11 2 in
      expect 13 ':';
      let mi = num 14 2 in
      expect 16 ':';
      let ss = num 17 2 in
      let frac_end =
        if n > 19 && s.[19] = '.'
        then (
          let rec scan k = if is_digit k then scan (k + 1) else k in
          scan 20)
        else 19
      in
      let frac =
        if frac_end = 19
        then 0
        else (
          let len = frac_end - 20 in
          if len < 1 || len > 6 then bad ();
          num 20 len * pow10.(6 - len))
      in
      let offset_min =
        if frac_end = n
        then 0
        else if s.[frac_end] = 'Z' && frac_end + 1 = n
        then 0
        else if (s.[frac_end] = '+' || s.[frac_end] = '-') && frac_end + 6 = n
        then (
          let oh = num (frac_end + 1) 2 in
          expect (frac_end + 3) ':';
          let om = num (frac_end + 4) 2 in
          if oh > 23 || om > 59 then bad ();
          (if s.[frac_end] = '-' then -1 else 1) * ((oh * 60) + om))
        else bad ()
      in
      if
        y < 1
        || mo < 1
        || mo > 12
        || d < 1
        || d > days_in_month y mo
        || hh > 23
        || mi > 59
        || ss > 59
      then bad ();
      let local_s = (days_from_civil y mo d * 86_400) + (hh * 3600) + (mi * 60) + ss in
      (local_s * 1_000_000) + frac - (offset_min * 60_000_000)
    in
    match parse () with
    | us ->
      (match of_unix_us us with
       | Ok t -> Ok t
       | Error _ -> Error ("timestamp out of range: " ^ s))
    | exception Exit -> Error ("unsupported ISO-8601 timestamp: " ^ s)
  ;;
end

type clock = unit -> Time.t

(* [Live] has no clock parameter, so live callers cannot supply a timestamp. *)
type mode =
  | Live
  | Simulation of clock

type error =
  | Bad_probability of string * float
  | Bad_outcome of int
  | Bad_evidence_hash
  | Invalid_timestamp of string
  | Unsupported of string
  | Separate_databases
  | Clock_backwards
  | Horizon_not_after_submission
  | Resolution_window
  | Unknown_forecast
  | Legacy_forecast
  | Constraint of string (* SQLite UNIQUE/CHECK/trigger: Python IntegrityError *)
  | Sqlite of string
  | Io of string

let error_to_string = function
  | Bad_probability (name, v) -> Printf.sprintf "%s must lie in [0, 1], got %.17g" name v
  | Bad_outcome o -> Printf.sprintf "outcome must be 0 or 1, got %d" o
  | Bad_evidence_hash -> "evidence_hash must be a SHA-256 hex digest"
  | Invalid_timestamp m -> m
  | Unsupported m -> "unsupported by the OCaml ledger port: " ^ m
  | Separate_databases -> "live and simulation ledgers must use separate databases"
  | Clock_backwards -> "ledger clock moved backwards"
  | Horizon_not_after_submission -> "horizon_end must be strictly after submission"
  | Resolution_window -> "resolution requires submitted_at < horizon_end <= resolved_at"
  | Unknown_forecast -> "unknown forecast_id"
  | Legacy_forecast -> "legacy forecast has no trusted submission time"
  | Constraint m -> "integrity constraint: " ^ m
  | Sqlite m -> "sqlite: " ^ m
  | Io m -> "io: " ^ m
;;

type forecast =
  { pod_id : string
  ; entity_id : string
  ; target_event : string
  ; horizon_end : Time.t
  ; prob_estimate : float
  ; crowd_baseline : float option
  ; rationale_citations : Yojson.Safe.t list (* each must be `Assoc *)
  ; forecast_id : string option (* None or Some "" -> random UUIDv4, as in Python *)
  }

type entry =
  { seq : int
  ; forecast_id : string
  ; pod_id : string
  ; submitted_at : string
  ; entity_id : string
  ; target_event : string
  ; horizon_end : string
  ; prob_estimate : float
  ; crowd_baseline : float option
  ; rationale_citations : Yojson.Safe.t list
  ; prev_hash : string
  ; entry_hash : string
  }

type summary =
  { total_forecasts : int
  ; resolved_count : int
  ; excluded_count : int
  ; simulation : bool
  ; mean_brier : float option
  ; mean_log_loss : float option
  ; crowd_mean_brier : float option
  ; brier_skill_vs_crowd : float option
  }

(* Read-only migration audit (wiki/systems/ledger.md). A finding counts rows; one row
   may appear under several findings. *)
type finding =
  { count : int
  ; sample_ids : string list (* first ten in table order; "seq:N" if not UTF-8 text *)
  }

type audit =
  { schema_valid : bool
  ; schema_errors : string list
  ; simulation_origin : bool option (* None without a ledger_origin row *)
  ; legacy_cutoff : int
  ; legacy_cutoff_implied : bool (* no origin row: the next open marks every row legacy *)
  ; total_rows : int
  ; legacy_rows : int
  ; chained_rows : int
  ; resolution_rows : int
  ; unsupported_timestamps : finding
  ; negative_zero_probs : finding
  ; lone_surrogates : finding
  ; ordering_violations : finding (* chained rows and their resolutions *)
  ; hash_mismatches : finding (* chained rows: link or content *)
  ; unsupported_payloads : finding (* text or JSON the native encoder rejects *)
  ; legacy_hash_mismatches : finding (* informational: legacy rows are untrusted *)
  ; legacy_ordering_anomalies : finding (* informational *)
  ; chain_verdict : bool option (* verify_chain from genesis; None = Unsupported *)
  ; cutover_safe : bool
  }

module Impl : sig
  type t

  val genesis_hash : string

  val forecast
    :  ?crowd_baseline:float
    -> ?forecast_id:string
    -> pod_id:string
    -> entity_id:string
    -> target_event:string
    -> horizon_end:Time.t
    -> prob_estimate:float
    -> rationale_citations:Yojson.Safe.t list
    -> unit
    -> forecast

  val open_ledger : mode -> string -> (t, error) result

  (** Rebinds a cutoff that [open_ledger] returned, without writing. Every access
      re-checks it against [ledger_origin]. *)
  val attach : mode -> string -> legacy_seq:int -> t

  val path : t -> string
  val is_simulation : t -> bool
  val legacy_seq : t -> int
  val submit_forecast : t -> forecast -> (entry, error) result

  val resolve_forecast
    :  t
    -> forecast_id:string
    -> outcome:int
    -> evidence_hash:string
    -> (unit, error) result

  val verify_chain : t -> (bool, error) result
  val count_forecasts : ?pod_id:string -> t -> (int, error) result
  val score_summary : ?pod_id:string -> t -> (summary, error) result

  (** Opens [path] read-only and never writes to it. *)
  val audit_db : string -> (audit, error) result

  val canonical_json : Yojson.Safe.t -> (string, error) result

  val hash_payload
    :  forecast_id:string
    -> pod_id:string
    -> submitted_at:string
    -> entity_id:string
    -> target_event:string
    -> horizon_end:string
    -> prob_estimate:float
    -> crowd_baseline:float option
    -> rationale_json:string
    -> prev_hash:string
    -> (string, error) result

  val sha256_hex : string -> string
end = struct
  type t =
    { path : string
    ; mode : mode
    ; legacy_seq : int
    }

  exception Fail of error

  let fail e = raise (Fail e)
  let genesis_hash = String.make 64 '0'
  let sha256_hex s = Digestif.SHA256.(to_hex (digest_string s))

  let run f =
    match f () with
    | v -> Ok v
    | exception Fail e -> Error e
    | exception (Sqlite3.SqliteError m | Sqlite3.Error m) -> Error (Sqlite m)
    | exception Unix.Unix_error (e, fn, arg) ->
      Error (Io (Printf.sprintf "%s(%s): %s" fn arg (Unix.error_message e)))
  ;;

  module Canonical = struct
    [@@@warning "-11"]

    let unsupported m = fail (Unsupported m)

    (* Python float repr for the supported subset; see the header constraints. *)
    let float_repr f =
      if not (Float.is_finite f)
      then unsupported "non-finite float"
      else if f = 0.0
      then if Float.sign_bit f then "-0.0" else "0.0"
      else (
        let a = Float.abs f in
        (* (digits, exp): value = 0.d1d2..dp * 10^(exp+1), exactly p digits. *)
        let nearest p =
          let s = Printf.sprintf "%.*e" (p - 1) a in
          let e = String.index s 'e' in
          ( String.concat "" (String.split_on_char '.' (String.sub s 0 e))
          , int_of_string (String.sub s (e + 1) (String.length s - e - 1)) )
        in
        let value (d, exp) =
          float_of_string (Printf.sprintf "%se%d" d (exp - String.length d + 1))
        in
        (* Add one unit in the last place, keeping p digits. *)
        let up (d, exp) =
          let b = Bytes.of_string d in
          let rec carry i =
            if i < 0
            then false
            else if Bytes.get b i = '9'
            then (
              Bytes.set b i '0';
              carry (i - 1))
            else (
              Bytes.set b i (Char.chr (Char.code (Bytes.get b i) + 1));
              true)
          in
          if carry (Bytes.length b - 1)
          then Bytes.to_string b, exp
          else "1" ^ String.make (Bytes.length b - 1) '0', exp + 1
        in
        (* d0 is the nearest p-digit decimal. If it misses below x, the only other
           p-digit decimal that can round-trip is its upward neighbour, and only
           when the gap below x is narrower than the gap above (x a power of two). *)
        let rec shortest p =
          if p > 17
          then unsupported (Printf.sprintf "no round-trip repr found for %h" f)
          else (
            let d0 = nearest p in
            let v0 = value d0 in
            if v0 = a
            then d0
            else if v0 < a && value (up d0) = a
            then up d0
            else shortest (p + 1))
        in
        let raw, exp = shortest 1 in
        let rec strip d =
          let l = String.length d in
          if l > 1 && d.[l - 1] = '0' then strip (String.sub d 0 (l - 1)) else d
        in
        let digits = strip raw in
        let nd = String.length digits in
        let body =
          if exp < -4 || exp > 15
          then
            String.sub digits 0 1
            ^ (if nd > 1 then "." ^ String.sub digits 1 (nd - 1) else "")
            ^ Printf.sprintf "e%c%02d" (if exp < 0 then '-' else '+') (abs exp)
          else if exp < 0
          then "0." ^ String.make (-exp - 1) '0' ^ digits
          else if nd > exp + 1
          then
            String.sub digits 0 (exp + 1)
            ^ "."
            ^ String.sub digits (exp + 1) (nd - exp - 1)
          else digits ^ String.make (exp + 1 - nd) '0' ^ ".0"
        in
        (if f < 0.0 then "-" else "") ^ body)
    ;;

    (* json.dumps default ensure_ascii escaping of strictly validated UTF-8. *)
    let add_string buf s =
      let n = String.length s in
      let u16 c = Printf.bprintf buf "\\u%04x" c in
      let rec go i =
        if i < n
        then (
          let b = Char.code s.[i] in
          if b < 0x80
          then (
            (match s.[i] with
             | '"' -> Buffer.add_string buf "\\\""
             | '\\' -> Buffer.add_string buf "\\\\"
             | '\n' -> Buffer.add_string buf "\\n"
             | '\r' -> Buffer.add_string buf "\\r"
             | '\t' -> Buffer.add_string buf "\\t"
             | '\b' -> Buffer.add_string buf "\\b"
             | '\012' -> Buffer.add_string buf "\\f"
             | c when b < 0x20 || b = 0x7f -> u16 (Char.code c)
             | c -> Buffer.add_char buf c);
            go (i + 1))
          else (
            let decoded = String.get_utf_8_uchar s i in
            if not (Uchar.utf_decode_is_valid decoded) then unsupported "invalid UTF-8";
            let cp = Uchar.to_int (Uchar.utf_decode_uchar decoded) in
            if cp < 0x10000
            then u16 cp
            else (
              let v = cp - 0x10000 in
              u16 (0xd800 lor (v lsr 10));
              u16 (0xdc00 lor (v land 0x3ff)));
            go (i + Uchar.utf_decode_length decoded)))
      in
      Buffer.add_char buf '"';
      go 0;
      Buffer.add_char buf '"'
    ;;

    (* Python's default sys.int_info.default_max_str_digits. *)
    let max_int_digits = 4300

    (* Emit an integer literal only if it already is Python's int repr. *)
    let add_intlit buf s =
      let n = String.length s in
      let digits = if n > 0 && s.[0] = '-' then String.sub s 1 (n - 1) else s in
      let nd = String.length digits in
      if
        nd = 0
        || not
             (String.for_all
                (function
                  | '0' .. '9' -> true
                  | _ -> false)
                digits)
      then unsupported "malformed integer literal"
      else if nd > 1 && digits.[0] = '0'
      then unsupported "integer literal with a leading zero"
      else if digits = "0" && nd < n
      then unsupported "negative zero integer literal"
      else if nd > max_int_digits
      then
        unsupported
          (Printf.sprintf
             "integer literal with %d digits (Python limit %d)"
             nd
             max_int_digits)
      else Buffer.add_string buf s
    ;;

    let rec add buf (j : Yojson.Safe.t) =
      match j with
      | `Null -> Buffer.add_string buf "null"
      | `Bool b -> Buffer.add_string buf (if b then "true" else "false")
      | `Int i -> Buffer.add_string buf (string_of_int i)
      | `Intlit s -> add_intlit buf s
      | `Float f -> Buffer.add_string buf (float_repr f)
      | `String s -> add_string buf s
      | `List l ->
        Buffer.add_char buf '[';
        List.iteri
          (fun i x ->
             if i > 0 then Buffer.add_char buf ',';
             add buf x)
          l;
        Buffer.add_char buf ']'
      | `Assoc kv ->
        let sorted = List.stable_sort (fun (a, _) (b, _) -> String.compare a b) kv in
        let rec dup = function
          | (a, _) :: ((b, _) :: _ as rest) -> a = b || dup rest
          | _ -> false
        in
        if dup sorted then unsupported "duplicate JSON object key";
        Buffer.add_char buf '{';
        List.iteri
          (fun i (k, v) ->
             if i > 0 then Buffer.add_char buf ',';
             add_string buf k;
             Buffer.add_char buf ':';
             add buf v)
          sorted;
        Buffer.add_char buf '}'
      | _ -> unsupported "non-standard Yojson constructor"
    ;;

    let to_string j =
      let buf = Buffer.create 256 in
      add buf j;
      Buffer.contents buf
    ;;
  end

  let canonical_json j = run (fun () -> Canonical.to_string j)

  let text_of = function
    | Sqlite3.Data.TEXT s | Sqlite3.Data.BLOB s -> s
    | _ -> fail (Sqlite "expected a TEXT column")
  ;;

  let int_of = function
    | Sqlite3.Data.INT i -> Int64.to_int i
    | _ -> fail (Sqlite "expected an INTEGER column")
  ;;

  let float_of = function
    | Sqlite3.Data.FLOAT f -> f
    | Sqlite3.Data.INT i -> Int64.to_float i
    | _ -> fail (Sqlite "expected a REAL column")
  ;;

  let float_opt = function
    | Sqlite3.Data.NULL | Sqlite3.Data.NONE -> None
    | d -> Some (float_of d)
  ;;

  let parse_time s =
    match Time.of_iso s with
    | Ok t -> t
    | Error m -> fail (Invalid_timestamp m)
  ;;

  let is_sha256 s =
    String.length s = 64
    && String.for_all
         (function
           | '0' .. '9' | 'a' .. 'f' | 'A' .. 'F' -> true
           | _ -> false)
         s
  ;;

  (* SQLite plumbing: one connection per operation, as in the Python writer. *)
  let sql_fail db rc =
    let msg = Sqlite3.errmsg db in
    match rc with
    | Sqlite3.Rc.CONSTRAINT -> fail (Constraint msg)
    | rc -> fail (Sqlite (Sqlite3.Rc.to_string rc ^ ": " ^ msg))
  ;;

  let exec db sql =
    match Sqlite3.exec db sql with
    | Sqlite3.Rc.OK -> ()
    | rc -> sql_fail db rc
  ;;

  let iter_rows db sql params f =
    let stmt = Sqlite3.prepare db sql in
    Fun.protect
      ~finally:(fun () -> ignore (Sqlite3.finalize stmt))
      (fun () ->
         List.iteri
           (fun i d ->
              match Sqlite3.bind stmt (i + 1) d with
              | Sqlite3.Rc.OK -> ()
              | rc -> sql_fail db rc)
           params;
         let rec loop () =
           match Sqlite3.step stmt with
           | Sqlite3.Rc.ROW ->
             f (Array.init (Sqlite3.data_count stmt) (Sqlite3.column stmt));
             loop ()
           | Sqlite3.Rc.DONE -> ()
           | rc -> sql_fail db rc
         in
         loop ())
  ;;

  let query db sql params =
    let acc = ref [] in
    iter_rows db sql params (fun row -> acc := row :: !acc);
    List.rev !acc
  ;;

  let with_db path f =
    let db = Sqlite3.db_open path in
    Fun.protect
      ~finally:(fun () -> ignore (Sqlite3.db_close db))
      (fun () ->
         Sqlite3.busy_timeout db 5000;
         exec db "PRAGMA foreign_keys = ON;";
         f db)
  ;;

  let transaction db begin_sql f =
    exec db begin_sql;
    match f () with
    | v ->
      (match exec db "COMMIT" with
       | () -> v
       | exception e ->
         ignore (Sqlite3.exec db "ROLLBACK");
         raise e)
    | exception e ->
      ignore (Sqlite3.exec db "ROLLBACK");
      raise e
  ;;

  let rec mkdir_p dir =
    if not (Sys.file_exists dir)
    then (
      mkdir_p (Filename.dirname dir);
      try Unix.mkdir dir 0o755 with
      | Unix.Unix_error (Unix.EEXIST, _, _) -> ())
  ;;

  (* Byte-identical to the retired Python writer's script (5256d1b:fabric/ledger.py),
     which existing databases hold in sqlite_master.sql. *)
  let schema_sql =
    {|
                CREATE TABLE IF NOT EXISTS forecasts (
                    seq INTEGER PRIMARY KEY AUTOINCREMENT,
                    forecast_id TEXT UNIQUE NOT NULL,
                    pod_id TEXT NOT NULL,
                    submitted_at TEXT NOT NULL,
                    entity_id TEXT NOT NULL,
                    target_event TEXT NOT NULL,
                    horizon_end TEXT NOT NULL,
                    prob_estimate REAL NOT NULL CHECK (prob_estimate >= 0.0 AND prob_estimate <= 1.0),
                    crowd_baseline REAL CHECK (crowd_baseline IS NULL OR (crowd_baseline >= 0.0 AND crowd_baseline <= 1.0)),
                    rationale_citations TEXT NOT NULL,
                    prev_hash TEXT NOT NULL,
                    entry_hash TEXT UNIQUE NOT NULL
                );
                CREATE TABLE IF NOT EXISTS resolutions (
                    seq INTEGER PRIMARY KEY AUTOINCREMENT,
                    forecast_id TEXT UNIQUE NOT NULL REFERENCES forecasts(forecast_id),
                    resolved_at TEXT NOT NULL,
                    outcome INTEGER NOT NULL CHECK (outcome IN (0, 1)),
                    evidence_hash TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS ledger_origin (
                    singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
                    simulation INTEGER NOT NULL,
                    legacy_seq INTEGER NOT NULL
                );
                CREATE TRIGGER IF NOT EXISTS forecasts_no_update
                BEFORE UPDATE ON forecasts
                BEGIN
                    SELECT RAISE(ABORT, 'append-only ledger: UPDATE on forecasts forbidden');
                END;
                CREATE TRIGGER IF NOT EXISTS forecasts_no_delete
                BEFORE DELETE ON forecasts
                BEGIN
                    SELECT RAISE(ABORT, 'append-only ledger: DELETE on forecasts forbidden');
                END;
                CREATE TRIGGER IF NOT EXISTS resolutions_no_update
                BEFORE UPDATE ON resolutions
                BEGIN
                    SELECT RAISE(ABORT, 'append-only ledger: UPDATE on resolutions forbidden');
                END;
                CREATE TRIGGER IF NOT EXISTS resolutions_no_delete
                BEFORE DELETE ON resolutions
                BEGIN
                    SELECT RAISE(ABORT, 'append-only ledger: DELETE on resolutions forbidden');
                END;
                |}
  ;;

  let attach mode path ~legacy_seq = { path; mode; legacy_seq }
  let path t = t.path
  let legacy_seq t = t.legacy_seq

  let is_simulation t =
    match t.mode with
    | Live -> false
    | Simulation _ -> true
  ;;

  let forecast
        ?crowd_baseline
        ?forecast_id
        ~pod_id
        ~entity_id
        ~target_event
        ~horizon_end
        ~prob_estimate
        ~rationale_citations
        ()
    : forecast
    =
    { pod_id
    ; entity_id
    ; target_event
    ; horizon_end
    ; prob_estimate
    ; crowd_baseline
    ; rationale_citations
    ; forecast_id
    }
  ;;

  (* Older writers accepted arbitrary timestamps. Their chain is preserved, but those
     rows are never certified as prospectively recorded. *)
  let in_immediate db = transaction db "BEGIN IMMEDIATE"

  let open_ledger mode path =
    run (fun () ->
      mkdir_p (Filename.dirname path);
      let simulation =
        match mode with
        | Live -> 0
        | Simulation _ -> 1
      in
      with_db path (fun db ->
        in_immediate db (fun () ->
          exec db schema_sql;
          ignore
            (query
               db
               "INSERT OR IGNORE INTO ledger_origin SELECT 1, ?, COALESCE(MAX(seq), 0) \
                FROM forecasts"
               [ Sqlite3.Data.INT (Int64.of_int simulation) ]);
          match query db "SELECT simulation, legacy_seq FROM ledger_origin" [] with
          | [ [| stored; legacy |] ] ->
            let legacy_seq = int_of legacy in
            if int_of stored <> simulation || (simulation = 1 && legacy_seq <> 0)
            then fail Separate_databases;
            { path; mode; legacy_seq }
          | _ -> fail (Sqlite "ledger_origin must hold exactly one row"))))
  ;;

  (* Each call reopens the path. A restored database must never inherit a
     previous handle's simulation clock or legacy cutoff. *)
  let access ?(write = false) t f =
    with_db t.path (fun db ->
      transaction
        db
        (if write then "BEGIN IMMEDIATE" else "BEGIN")
        (fun () ->
           match query db "SELECT simulation, legacy_seq FROM ledger_origin" [] with
           | [ [| stored; legacy |] ]
             when int_of stored = Bool.to_int (is_simulation t)
                  && int_of legacy = t.legacy_seq -> f db
           | _ -> fail Separate_databases))
  ;;

  (* Read the clock only once the write lock is held, and reject rollback past the
     newest trusted write. *)
  let write_time t db =
    let now =
      match t.mode with
      | Simulation clock -> clock ()
      | Live ->
        (match Time.of_unix_us (Float.to_int (Unix.gettimeofday () *. 1e6)) with
         | Ok n -> n
         | Error m -> fail (Invalid_timestamp m))
    in
    let legacy = Sqlite3.Data.INT (Int64.of_int t.legacy_seq) in
    let latest =
      query
        db
        "SELECT (SELECT submitted_at FROM forecasts WHERE seq > ? ORDER BY seq DESC \
         LIMIT 1), (SELECT r.resolved_at FROM resolutions r JOIN forecasts f USING \
         (forecast_id) WHERE f.seq > ? ORDER BY r.seq DESC LIMIT 1)"
        [ legacy; legacy ]
    in
    let later = function
      | Sqlite3.Data.NULL | Sqlite3.Data.NONE -> false
      | d ->
        let s = text_of d in
        s <> "" && Time.compare (parse_time s) now > 0
    in
    (match latest with
     | [ [| a; b |] ] -> if later a || later b then fail Clock_backwards
     | _ -> fail (Sqlite "unexpected clock query shape"));
    now
  ;;

  let check_prob name p =
    if not (p >= 0.0 && p <= 1.0) then fail (Bad_probability (name, p));
    (* See the signed-zero constraint in the header: REAL storage drops the sign. *)
    if Float.sign_bit p
    then
      fail
        (Unsupported (name ^ " is negative zero; SQLite REAL storage would not re-hash it"))
  ;;

  let payload_string
        ~forecast_id
        ~pod_id
        ~submitted_at
        ~entity_id
        ~target_event
        ~horizon_end
        ~prob_estimate
        ~crowd_baseline
        ~rationale
        ~prev_hash
    =
    Canonical.to_string
      (`Assoc
          [ "forecast_id", `String forecast_id
          ; "pod_id", `String pod_id
          ; "submitted_at", `String submitted_at
          ; "entity_id", `String entity_id
          ; "target_event", `String target_event
          ; "horizon_end", `String horizon_end
          ; "prob_estimate", `Float prob_estimate
          ; ( "crowd_baseline"
            , match crowd_baseline with
              | None -> `Null
              | Some c -> `Float c )
          ; "rationale_citations", rationale
          ; "prev_hash", `String prev_hash
          ])
  ;;

  let parse_rationale s =
    match Yojson.Safe.from_string s with
    | j -> j
    | exception Yojson.Json_error m ->
      fail (Unsupported ("rationale_citations is not JSON: " ^ m))
  ;;

  let hash_payload
        ~forecast_id
        ~pod_id
        ~submitted_at
        ~entity_id
        ~target_event
        ~horizon_end
        ~prob_estimate
        ~crowd_baseline
        ~rationale_json
        ~prev_hash
    =
    run (fun () ->
      payload_string
        ~forecast_id
        ~pod_id
        ~submitted_at
        ~entity_id
        ~target_event
        ~horizon_end
        ~prob_estimate
        ~crowd_baseline
        ~rationale:(parse_rationale rationale_json)
        ~prev_hash)
  ;;

  let rng = lazy (Random.State.make_self_init ())

  let uuid4 () =
    let st = Lazy.force rng in
    let b = Bytes.init 16 (fun _ -> Char.chr (Random.State.int st 256)) in
    Bytes.set b 6 (Char.chr (Char.code (Bytes.get b 6) land 0x0f lor 0x40));
    Bytes.set b 8 (Char.chr (Char.code (Bytes.get b 8) land 0x3f lor 0x80));
    let hex i j =
      String.concat
        ""
        (List.init (j - i) (fun k ->
           Printf.sprintf "%02x" (Char.code (Bytes.get b (i + k)))))
    in
    String.concat "-" [ hex 0 4; hex 4 6; hex 6 8; hex 8 10; hex 10 16 ]
  ;;

  let submit_forecast t (f : forecast) =
    run (fun () ->
      check_prob "prob_estimate" f.prob_estimate;
      Option.iter (check_prob "crowd_baseline") f.crowd_baseline;
      let forecast_id =
        match f.forecast_id with
        | Some id when id <> "" -> id
        | _ -> uuid4 ()
      in
      List.iter
        (fun (name, v) ->
           if String.contains v '\000' then fail (Unsupported (name ^ " contains NUL")))
        [ "forecast_id", forecast_id
        ; "pod_id", f.pod_id
        ; "entity_id", f.entity_id
        ; "target_event", f.target_event
        ];
      let citations =
        List.map
          (fun (c : Yojson.Safe.t) ->
             match c with
             | `Assoc _ -> c
             | _ -> fail (Unsupported "each rationale citation must be a JSON object"))
          f.rationale_citations
      in
      let rationale_json = Canonical.to_string (`List citations) in
      let horizon_end = Time.to_iso f.horizon_end in
      let payload ~submitted_at ~prev_hash =
        payload_string
          ~forecast_id
          ~pod_id:f.pod_id
          ~submitted_at
          ~entity_id:f.entity_id
          ~target_event:f.target_event
          ~horizon_end
          ~prob_estimate:f.prob_estimate
          ~crowd_baseline:f.crowd_baseline
          ~rationale:(`List citations)
          ~prev_hash
      in
      (* Reject unsupported text or floats before taking the write lock. *)
      ignore (payload ~submitted_at:horizon_end ~prev_hash:genesis_hash);
      access ~write:true t (fun db ->
        let now = write_time t db in
        if Time.compare f.horizon_end now <= 0 then fail Horizon_not_after_submission;
        let submitted_at = Time.to_iso now in
        let prev_hash =
          match
            query db "SELECT entry_hash FROM forecasts ORDER BY seq DESC LIMIT 1" []
          with
          | [] -> genesis_hash
          | [ [| h |] ] -> text_of h
          | _ -> fail (Sqlite "unexpected chain head")
        in
        let entry_hash = sha256_hex (payload ~submitted_at ~prev_hash) in
        let crowd =
          match f.crowd_baseline with
          | None -> Sqlite3.Data.NULL
          | Some c -> Sqlite3.Data.FLOAT c
        in
        ignore
          (query
             db
             "INSERT INTO forecasts (forecast_id, pod_id, submitted_at, entity_id, \
              target_event, horizon_end, prob_estimate, crowd_baseline, \
              rationale_citations, prev_hash, entry_hash) VALUES (?, ?, ?, ?, ?, ?, ?, \
              ?, ?, ?, ?)"
             [ Sqlite3.Data.TEXT forecast_id
             ; Sqlite3.Data.TEXT f.pod_id
             ; Sqlite3.Data.TEXT submitted_at
             ; Sqlite3.Data.TEXT f.entity_id
             ; Sqlite3.Data.TEXT f.target_event
             ; Sqlite3.Data.TEXT horizon_end
             ; Sqlite3.Data.FLOAT f.prob_estimate
             ; crowd
             ; Sqlite3.Data.TEXT rationale_json
             ; Sqlite3.Data.TEXT prev_hash
             ; Sqlite3.Data.TEXT entry_hash
             ]);
        { seq = Int64.to_int (Sqlite3.last_insert_rowid db)
        ; forecast_id
        ; pod_id = f.pod_id
        ; submitted_at
        ; entity_id = f.entity_id
        ; target_event = f.target_event
        ; horizon_end
        ; prob_estimate = f.prob_estimate
        ; crowd_baseline = f.crowd_baseline
        ; rationale_citations = citations
        ; prev_hash
        ; entry_hash
        }))
  ;;

  let resolve_forecast t ~forecast_id ~outcome ~evidence_hash =
    run (fun () ->
      if outcome <> 0 && outcome <> 1 then fail (Bad_outcome outcome);
      if not (is_sha256 evidence_hash) then fail Bad_evidence_hash;
      access ~write:true t (fun db ->
        match
          query
            db
            "SELECT seq, submitted_at, horizon_end FROM forecasts WHERE forecast_id = ?"
            [ Sqlite3.Data.TEXT forecast_id ]
        with
        | [] -> fail Unknown_forecast
        | [ [| seq; submitted; horizon |] ] ->
          if int_of seq <= t.legacy_seq then fail Legacy_forecast;
          let now = write_time t db in
          let submitted = parse_time (text_of submitted) in
          let horizon = parse_time (text_of horizon) in
          if not (Time.compare submitted horizon < 0 && Time.compare horizon now <= 0)
          then fail Resolution_window;
          ignore
            (query
               db
               "INSERT INTO resolutions (forecast_id, resolved_at, outcome, \
                evidence_hash) VALUES (?, ?, ?, ?)"
               [ Sqlite3.Data.TEXT forecast_id
               ; Sqlite3.Data.TEXT (Time.to_iso now)
               ; Sqlite3.Data.INT (Int64.of_int outcome)
               ; Sqlite3.Data.TEXT (String.lowercase_ascii evidence_hash)
               ])
        | _ -> fail (Sqlite "forecast_id is not unique")))
  ;;

  let verify_chain t =
    run (fun () ->
      let rows =
        access t (fun db ->
          query
            db
            "SELECT forecast_id, pod_id, submitted_at, entity_id, target_event, \
             horizon_end, prob_estimate, crowd_baseline, rationale_citations, prev_hash, \
             entry_hash FROM forecasts ORDER BY seq ASC"
            [])
      in
      let step expected row =
        match expected, row with
        | None, _ -> None
        | Some prev, [| fid; pod; sub; ent; tgt; hor; p; cb; rat; prev_hash; entry_hash |]
          ->
          if text_of prev_hash <> prev
          then None
          else (
            let h =
              sha256_hex
                (payload_string
                   ~forecast_id:(text_of fid)
                   ~pod_id:(text_of pod)
                   ~submitted_at:(text_of sub)
                   ~entity_id:(text_of ent)
                   ~target_event:(text_of tgt)
                   ~horizon_end:(text_of hor)
                   ~prob_estimate:(float_of p)
                   ~crowd_baseline:(float_opt cb)
                   ~rationale:(parse_rationale (text_of rat))
                   ~prev_hash:prev)
            in
            if text_of entry_hash = h then Some h else None)
        | Some _, _ -> fail (Sqlite "unexpected forecasts row shape")
      in
      Option.is_some (List.fold_left step (Some genesis_hash) rows))
  ;;

  let count_forecasts ?pod_id t =
    run (fun () ->
      let sql, params =
        match pod_id with
        | None -> "SELECT COUNT(*) FROM forecasts", []
        | Some p ->
          "SELECT COUNT(*) FROM forecasts WHERE pod_id = ?", [ Sqlite3.Data.TEXT p ]
      in
      match access t (fun db -> query db sql params) with
      | [ [| n |] ] -> int_of n
      | _ -> 0)
  ;;

  (* Scores trusted settlements only. Counts still include untrusted legacy forecasts. *)
  let score_summary ?pod_id t =
    run (fun () ->
      let where, params =
        match pod_id with
        | None -> "", []
        | Some p -> "WHERE f.pod_id = ? ", [ Sqlite3.Data.TEXT p ]
      in
      let rows =
        access t (fun db ->
          query
            db
            ("SELECT f.seq, f.prob_estimate, f.crowd_baseline, f.submitted_at, \
              f.horizon_end, r.outcome, r.resolved_at, r.evidence_hash FROM forecasts f \
              LEFT JOIN resolutions r ON f.forecast_id = r.forecast_id "
             ^ where
             ^ "ORDER BY f.seq ASC")
            params)
      in
      let time_opt = function
        | Sqlite3.Data.TEXT s -> Result.to_option (Time.of_iso s)
        | _ -> None
      in
      let classify = function
        | [| seq; p; cb; sub; hor; outcome; res; ev |] ->
          if int_of seq <= t.legacy_seq
          then `Excluded
          else (
            match outcome with
            | Sqlite3.Data.NULL | Sqlite3.Data.NONE -> `Open
            | o ->
              let valid =
                match time_opt sub, time_opt hor, time_opt res, ev with
                | Some s, Some h, Some r, Sqlite3.Data.TEXT e ->
                  Time.compare s h < 0 && Time.compare h r <= 0 && is_sha256 e
                | _ -> false
              in
              if valid then `Scored (float_of p, float_opt cb, float_of o) else `Excluded)
        | _ -> fail (Sqlite "unexpected score row shape")
      in
      let classified = List.map classify rows in
      let excluded =
        List.length
          (List.filter
             (function
               | `Excluded -> true
               | _ -> false)
             classified)
      in
      let scored =
        List.filter_map
          (function
            | `Scored s -> Some s
            | `Excluded | `Open -> None)
          classified
      in
      let sq x = x *. x in
      let mean l = List.fold_left ( +. ) 0.0 l /. float_of_int (List.length l) in
      let eps = 1e-15 in
      let briers = List.map (fun (p, _, y) -> sq (p -. y)) scored in
      let losses =
        List.map
          (fun (p, _, y) ->
             let q = Float.min (Float.max p eps) (1.0 -. eps) in
             -.((y *. log q) +. ((1.0 -. y) *. log (1.0 -. q))))
          scored
      in
      let paired =
        List.filter_map
          (fun (p, cb, y) -> Option.map (fun c -> sq (p -. y), sq (c -. y)) cb)
          scored
      in
      let n = List.length scored in
      let crowd_mean =
        if n > 0 && paired <> [] then Some (mean (List.map snd paired)) else None
      in
      { total_forecasts = List.length rows
      ; resolved_count = n
      ; excluded_count = excluded
      ; simulation = is_simulation t
      ; mean_brier = (if n > 0 then Some (mean briers) else None)
      ; mean_log_loss = (if n > 0 then Some (mean losses) else None)
      ; crowd_mean_brier = crowd_mean
      ; brier_skill_vs_crowd =
          Option.map
            (fun c -> if c > 0.0 then 1.0 -. (mean (List.map fst paired) /. c) else 0.0)
            crowd_mean
      })
  ;;

  (* Migration audit. Every check reads the stored values exactly as either writer
     would; nothing is normalized, repaired or written back. *)

  let audit_sample_limit = 10

  type tally =
    { mutable n : int
    ; mutable samples : string list
    ; mutable last : string (* key of the last counted row: one count per row *)
    }

  let tally () = { n = 0; samples = []; last = "" }

  let note tl ~key ~id =
    if tl.last <> key
    then (
      tl.last <- key;
      tl.n <- tl.n + 1;
      if tl.n <= audit_sample_limit then tl.samples <- id :: tl.samples)
  ;;

  let finding tl = { count = tl.n; sample_ids = List.rev tl.samples }

  let sample_id ~fallback = function
    | Sqlite3.Data.TEXT s when String.is_valid_utf_8 s && String.length s <= 256 -> s
    | _ -> fallback
  ;;

  (* UTF-8 encoding of U+D800..U+DFFF (CESU-8 style), which no valid UTF-8 contains. *)
  let has_encoded_surrogate s =
    let n = String.length s in
    let rec go i =
      i + 2 < n
      && ((s.[i] = '\xed'
           && Char.code s.[i + 1] >= 0xa0
           && Char.code s.[i + 1] <= 0xbf
           && Char.code s.[i + 2] >= 0x80
           && Char.code s.[i + 2] <= 0xbf)
          || go (i + 1))
    in
    go 0
  ;;

  (* A \uXXXX escape in stored JSON that is not half of a UTF-16 pair. Python's
     json.loads accepts it and re-hashes it; the native encoder cannot. *)
  let has_lone_surrogate_escape s =
    let n = String.length s in
    let hex c =
      match c with
      | '0' .. '9' -> Some (Char.code c - 48)
      | 'a' .. 'f' -> Some (Char.code c - 87)
      | 'A' .. 'F' -> Some (Char.code c - 55)
      | _ -> None
    in
    let escape i =
      if i + 6 > n || s.[i] <> '\\' || s.[i + 1] <> 'u'
      then None
      else (
        let rec go k acc =
          if k = i + 6
          then Some acc
          else (
            match hex s.[k] with
            | Some d -> go (k + 1) ((acc * 16) + d)
            | None -> None)
        in
        go (i + 2) 0)
    in
    let rec scan i =
      if i >= n
      then false
      else if s.[i] <> '\\'
      then scan (i + 1)
      else (
        match escape i with
        | Some u when u >= 0xd800 && u <= 0xdbff ->
          (match escape (i + 6) with
           | Some l when l >= 0xdc00 && l <= 0xdfff -> scan (i + 12)
           | _ -> true)
        | Some u when u >= 0xdc00 && u <= 0xdfff -> true
        | Some _ -> scan (i + 6)
        | None -> scan (i + 2) (* any other escape, including an escaped backslash *))
    in
    scan 0
  ;;

  let audit_time = function
    | Sqlite3.Data.TEXT s -> Result.to_option (Time.of_iso s)
    | _ -> None
  ;;

  (* Python float() and the native float_of accept INTEGER and REAL storage. *)
  let audit_float = function
    | Sqlite3.Data.FLOAT f -> Some f
    | Sqlite3.Data.INT i -> Some (Int64.to_float i)
    | _ -> None
  ;;

  let forecast_columns =
    [ "seq"
    ; "forecast_id"
    ; "pod_id"
    ; "submitted_at"
    ; "entity_id"
    ; "target_event"
    ; "horizon_end"
    ; "prob_estimate"
    ; "crowd_baseline"
    ; "rationale_citations"
    ; "prev_hash"
    ; "entry_hash"
    ]
  ;;

  let resolution_columns =
    [ "seq"; "forecast_id"; "resolved_at"; "outcome"; "evidence_hash" ]
  ;;

  let required_triggers =
    [ "forecasts_no_update"
    ; "forecasts_no_delete"
    ; "resolutions_no_update"
    ; "resolutions_no_delete"
    ]
  ;;

  let audit_snapshot db =
    let errors = ref [] in
    let schema_error fmt = Printf.ksprintf (fun m -> errors := m :: !errors) fmt in
    let columns table =
      List.map
        (fun r -> text_of r.(0))
        (query db "SELECT name FROM pragma_table_info(?)" [ Sqlite3.Data.TEXT table ])
    in
    let complete table required =
      match columns table with
      | [] ->
        schema_error "%s: table missing" table;
        false
      | cols ->
        let missing = List.filter (fun c -> not (List.mem c cols)) required in
        List.iter (fun c -> schema_error "%s: column %s missing" table c) missing;
        missing = []
    in
    let forecasts_ok = complete "forecasts" forecast_columns in
    let resolutions_ok = complete "resolutions" resolution_columns in
    let triggers =
      List.map
        (fun r -> text_of r.(0))
        (query db "SELECT name FROM sqlite_master WHERE type = 'trigger'" [])
    in
    List.iter
      (fun t -> if not (List.mem t triggers) then schema_error "trigger %s missing" t)
      required_triggers;
    let max_seq =
      if not forecasts_ok
      then 0
      else (
        match query db "SELECT COALESCE(MAX(seq), 0) FROM forecasts" [] with
        | [ [| n |] ] -> int_of n
        | _ -> fail (Sqlite "unexpected MAX(seq) shape"))
    in
    (* Mirrors open_ledger: an absent or empty origin is filled with MAX(seq). *)
    let simulation_origin, legacy_cutoff, legacy_cutoff_implied =
      match columns "ledger_origin" with
      | [] -> None, max_seq, true
      | cols when not (List.mem "simulation" cols && List.mem "legacy_seq" cols) ->
        schema_error "ledger_origin: columns simulation, legacy_seq required";
        None, max_seq, true
      | _ ->
        (match query db "SELECT simulation, legacy_seq FROM ledger_origin" [] with
         | [] -> None, max_seq, true
         | [ [| Sqlite3.Data.INT s; Sqlite3.Data.INT l |] ] ->
           let s = Int64.to_int s
           and l = Int64.to_int l in
           if s <> 0 && s <> 1 then schema_error "ledger_origin: simulation is %d" s;
           if l < 0 || l > max_seq
           then schema_error "ledger_origin: legacy_seq %d outside [0, %d]" l max_seq;
           if s = 1 && l <> 0
           then schema_error "ledger_origin: simulation with legacy rows";
           Some (s = 1), l, false
         | _ ->
           schema_error "ledger_origin: expected one integer row";
           None, max_seq, true)
    in
    let unsupported_timestamps = tally ()
    and negative_zero_probs = tally ()
    and lone_surrogates = tally ()
    and ordering_violations = tally ()
    and hash_mismatches = tally ()
    and unsupported_payloads = tally ()
    and legacy_hash_mismatches = tally ()
    and legacy_ordering_anomalies = tally () in
    let total = ref 0
    and legacy_n = ref 0
    and resolutions = ref 0
    and verdict = ref `Pending in
    let check_text flag = function
      | Sqlite3.Data.TEXT s ->
        if has_encoded_surrogate s
        then flag lone_surrogates
        else if not (String.is_valid_utf_8 s)
        then flag unsupported_payloads
      | _ -> flag unsupported_payloads
    in
    let later_than last t =
      match !last with
      | Some l when Time.compare t l < 0 -> false
      | _ ->
        last := Some t;
        true
    in
    if forecasts_ok
    then (
      let prev_seq = ref 0
      and prev_entry = ref (Some genesis_hash)
      and last_sub = ref None in
      iter_rows
        db
        "SELECT seq, forecast_id, pod_id, submitted_at, entity_id, target_event, \
         horizon_end, prob_estimate, crowd_baseline, rationale_citations, prev_hash, \
         entry_hash FROM forecasts ORDER BY seq ASC"
        []
        (function
        | [| seq; fid; pod; sub; ent; tgt; hor; p; cb; rat; prev; entry |] ->
          let seq = int_of seq in
          let legacy = seq <= legacy_cutoff in
          incr total;
          if legacy then incr legacy_n;
          let key = "f" ^ string_of_int seq
          and id = sample_id ~fallback:(Printf.sprintf "seq:%d" seq) fid in
          let flag tl = note tl ~key ~id in
          let sub_t = audit_time sub
          and hor_t = audit_time hor in
          if Option.is_none sub_t || Option.is_none hor_t then flag unsupported_timestamps;
          List.iter (check_text flag) [ fid; pod; sub; ent; tgt; hor; rat; prev; entry ];
          (match rat with
           | Sqlite3.Data.TEXT s when has_lone_surrogate_escape s -> flag lone_surrogates
           | _ -> ());
          let p_v = audit_float p in
          let cb_v =
            match cb with
            | Sqlite3.Data.NULL | Sqlite3.Data.NONE -> Some None
            | d -> Option.map Option.some (audit_float d)
          in
          let neg_zero f = f = 0.0 && Float.sign_bit f in
          if
            Option.fold ~none:false ~some:neg_zero p_v
            || Option.fold ~none:false ~some:(Option.fold ~none:false ~some:neg_zero) cb_v
          then flag negative_zero_probs;
          let link_ok =
            match !prev_entry, prev with
            | Some expected, Sqlite3.Data.TEXT s -> s = expected
            | _ -> false
          in
          let content =
            match fid, pod, sub, ent, tgt, hor, p_v, cb_v, rat, prev, entry with
            | ( Sqlite3.Data.TEXT forecast_id
              , Sqlite3.Data.TEXT pod_id
              , Sqlite3.Data.TEXT submitted_at
              , Sqlite3.Data.TEXT entity_id
              , Sqlite3.Data.TEXT target_event
              , Sqlite3.Data.TEXT horizon_end
              , Some p
              , Some cb
              , Sqlite3.Data.TEXT rationale
              , Sqlite3.Data.TEXT prev_hash
              , Sqlite3.Data.TEXT stored ) ->
              let hash p cb =
                match
                  payload_string
                    ~forecast_id
                    ~pod_id
                    ~submitted_at
                    ~entity_id
                    ~target_event
                    ~horizon_end
                    ~prob_estimate:p
                    ~crowd_baseline:cb
                    ~rationale:(parse_rationale rationale)
                    ~prev_hash
                with
                | payload -> Some (sha256_hex payload)
                | exception Fail (Unsupported _) -> None
              in
              (match hash p cb with
               | None -> `Unsupported
               | Some h when h = stored -> `Match
               | Some _ ->
                 (* REAL storage turned a hashed -0.0 into 0: try the signed spellings. *)
                 let signs x = if x = 0.0 then [ 0.0; -0.0 ] else [ x ] in
                 let cbs =
                   match cb with
                   | None -> [ None ]
                   | Some c -> List.map Option.some (signs c)
                 in
                 if
                   List.exists
                     (fun p' -> List.exists (fun cb' -> hash p' cb' = Some stored) cbs)
                     (signs p)
                 then flag negative_zero_probs;
                 `Mismatch)
            | _ -> `Unsupported
          in
          if content = `Unsupported then flag unsupported_payloads;
          (* verify_chain checks the link before encoding and stops at the first failure. *)
          if !verdict = `Pending
          then
            if not link_ok
            then verdict := `False
            else if content = `Mismatch
            then verdict := `False
            else if content = `Unsupported
            then verdict := `Unsupported;
          let hash_bad = (not link_ok) || content = `Mismatch in
          let window_bad =
            match sub_t, hor_t with
            | Some s, Some h -> Time.compare s h >= 0
            | _ -> false
          in
          if legacy
          then (
            if hash_bad then flag legacy_hash_mismatches;
            if window_bad || seq <> !prev_seq + 1 then flag legacy_ordering_anomalies)
          else (
            if hash_bad then flag hash_mismatches;
            if window_bad || seq <> !prev_seq + 1 then flag ordering_violations;
            Option.iter
              (fun s -> if not (later_than last_sub s) then flag ordering_violations)
              sub_t);
          prev_seq := seq;
          prev_entry
          := (match entry with
               | Sqlite3.Data.TEXT s -> Some s
               | _ -> None)
        | _ -> fail (Sqlite "unexpected forecasts row shape")));
    if forecasts_ok && resolutions_ok
    then (
      let last_res = ref None in
      iter_rows
        db
        "SELECT r.seq, r.forecast_id, r.resolved_at, f.seq, f.submitted_at, \
         f.horizon_end FROM resolutions r LEFT JOIN forecasts f ON f.forecast_id = \
         r.forecast_id ORDER BY r.seq ASC"
        []
        (function
        | [| rseq; fid; res; fseq; sub; hor |] ->
          incr resolutions;
          let rseq = int_of rseq in
          let key = "r" ^ string_of_int rseq
          and id = sample_id ~fallback:(Printf.sprintf "resolution:%d" rseq) fid in
          let flag tl = note tl ~key ~id in
          let res_t = audit_time res in
          if Option.is_none res_t then flag unsupported_timestamps;
          List.iter (check_text flag) [ fid; res ];
          let window_bad =
            match audit_time sub, audit_time hor, res_t with
            | Some s, Some h, Some r -> not (Time.compare s h < 0 && Time.compare h r <= 0)
            | _ -> false
          in
          (match fseq with
           | Sqlite3.Data.INT fs when Int64.to_int fs > legacy_cutoff ->
             if window_bad then flag ordering_violations;
             Option.iter
               (fun r -> if not (later_than last_res r) then flag ordering_violations)
               res_t
           | Sqlite3.Data.INT _ -> if window_bad then flag legacy_ordering_anomalies
           | _ -> flag ordering_violations (* settles no stored forecast *))
        | _ -> fail (Sqlite "unexpected resolutions row shape")));
    let schema_valid = !errors = [] in
    { schema_valid
    ; schema_errors = List.rev !errors
    ; simulation_origin
    ; legacy_cutoff
    ; legacy_cutoff_implied
    ; total_rows = !total
    ; legacy_rows = !legacy_n
    ; chained_rows = !total - !legacy_n
    ; resolution_rows = !resolutions
    ; unsupported_timestamps = finding unsupported_timestamps
    ; negative_zero_probs = finding negative_zero_probs
    ; lone_surrogates = finding lone_surrogates
    ; ordering_violations = finding ordering_violations
    ; hash_mismatches = finding hash_mismatches
    ; unsupported_payloads = finding unsupported_payloads
    ; legacy_hash_mismatches = finding legacy_hash_mismatches
    ; legacy_ordering_anomalies = finding legacy_ordering_anomalies
    ; chain_verdict =
        (if not forecasts_ok
         then None
         else (
           match !verdict with
           | `Pending -> Some true
           | `False -> Some false
           | `Unsupported -> None))
    ; cutover_safe =
        schema_valid
        && List.for_all
             (fun tl -> tl.n = 0)
             [ unsupported_timestamps
             ; negative_zero_probs
             ; lone_surrogates
             ; ordering_violations
             ; hash_mismatches
             ; unsupported_payloads
             ]
    }
  ;;

  (* READONLY plus query_only: neither the file nor a journal is ever written. *)
  let audit_db path =
    run (fun () ->
      if not (Sys.file_exists path) then fail (Io (path ^ ": no such file"));
      if Sys.is_directory path then fail (Io (path ^ ": is a directory"));
      let db = Sqlite3.db_open ~mode:`READONLY path in
      Fun.protect
        ~finally:(fun () -> ignore (Sqlite3.db_close db))
        (fun () ->
           Sqlite3.busy_timeout db 5000;
           exec db "PRAGMA query_only = ON";
           transaction db "BEGIN" (fun () -> audit_snapshot db)))
  ;;
end

include Impl

let audit_to_json (a : audit) : Yojson.Safe.t =
  let finding (f : finding) =
    `Assoc
      [ "count", `Int f.count
      ; "sample_ids", `List (List.map (fun s -> `String s) f.sample_ids)
      ]
  in
  let opt_bool = function
    | None -> `Null
    | Some b -> `Bool b
  in
  `Assoc
    [ "schema", `String "ledger-audit/1"
    ; "schema_valid", `Bool a.schema_valid
    ; "schema_errors", `List (List.map (fun s -> `String s) a.schema_errors)
    ; "simulation", opt_bool a.simulation_origin
    ; "legacy_seq", `Int a.legacy_cutoff
    ; ( "legacy_seq_source"
      , `String (if a.legacy_cutoff_implied then "implied" else "ledger_origin") )
    ; "total_rows", `Int a.total_rows
    ; "legacy_rows", `Int a.legacy_rows
    ; "chained_rows", `Int a.chained_rows
    ; "resolution_rows", `Int a.resolution_rows
    ; "unsupported_timestamps", finding a.unsupported_timestamps
    ; "negative_zero_probs", finding a.negative_zero_probs
    ; "lone_surrogates", finding a.lone_surrogates
    ; "ordering_violations", finding a.ordering_violations
    ; "hash_mismatches", finding a.hash_mismatches
    ; "unsupported_payloads", finding a.unsupported_payloads
    ; "legacy_hash_mismatches", finding a.legacy_hash_mismatches
    ; "legacy_ordering_anomalies", finding a.legacy_ordering_anomalies
    ; "verify_chain", opt_bool a.chain_verdict
    ; "cutover_safe", `Bool a.cutover_safe
    ]
;;

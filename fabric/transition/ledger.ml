(* Prospective forecast ledger transitions: OCaml 5 port of fabric/ledger.py.

   Not a production switch. Nothing here replaces callers of fabric/ledger.py.

   What is preserved
   - The same SQLite schema text, append-only triggers and ledger_origin semantics.
   - Open, submit and resolve run in BEGIN IMMEDIATE transactions. The clock is read
     after the write lock is held, and every failure rolls back.
   - Live and simulation databases stay separate. Legacy rows (seq <= legacy_seq) are
     kept but never trusted. Clock rollback is rejected. The horizon must be strictly
     after submission, and resolution needs submitted_at < horizon_end <= resolved_at.
     Evidence must be a SHA-256 hex digest, stored lowercased.

   Explicit constraints (rejected with [Unsupported], never approximated)
   - Canonical hash JSON matches Python json.dumps(sort_keys=True,
     separators=(",", ":"), ensure_ascii=True) only for: valid UTF-8 strings,
     ints, bools, null and finite floats (-0.0 prints "-0.0", as repr does).
     Ints: OCaml-range ints print as Python does. Out-of-range literals (Yojson
     `Intlit) are emitted verbatim only if already in Python int-repr spelling,
     no leading zero or "-0", and at most 4300 digits (Python's default
     int_max_str_digits; json.dumps/json.loads raise beyond it). Anything else is
     rejected; no literal is ever converted through a float.
     Strings: non-ASCII is escaped as lowercase \uXXXX, astral code points as UTF-16
     surrogate pairs, as Python does. Invalid UTF-8 (stray or truncated bytes,
     overlong forms, encoded surrogates, > U+10FFFF) is rejected. Object keys sort
     by UTF-8 bytes, which is Python's code-point order.
     Floats: Python repr = shortest round-trip digits, nearest among those (dtoa
     mode 0). For each length p the correctly rounded printf %e candidate d0 is
     checked with strtod; if d0 < x fails, its upward p-digit neighbour is also
     tried. That neighbour can only win at a power of two, whose gap below is half
     the gap above; elsewhere it is provably no closer than d0 and also fails.
     Fixed notation for decimal exponents in [-4, 15], otherwise d[.ddd]e+XX /
     e-XX. If nothing round-trips by 17 digits the float is rejected.
   - Signed zero. Rationale JSON is a TEXT column: Python json.loads/json.dumps and
     Yojson/this encoder both keep "-0.0" verbatim, so -0.0 citations are accepted.
     prob_estimate and crowd_baseline are SQLite REAL columns. REAL affinity stores
     integral values as integers, so -0.0 reads back as +0.0. Both writers
     reject such probability inputs. A legacy Python row hashed over "-0.0"
     fails verify_chain here too, because reading it back yields "0.0".
   - Stored rationale JSON containing lone surrogates (Python can write them) is
     rejected when re-read, so verify_chain returns an error rather than a verdict.
   - forecast_id, pod_id, entity_id and target_event must not contain NUL.
   - Timestamps are abstract UTC instants in microseconds, years 0001-9999.
     Accepted ISO input: YYYY-MM-DDTHH:MM:SS[.f{1,6}][Z|+HH:MM|-HH:MM]. A timestamp
     with no offset is read as UTC. Output matches Python datetime.isoformat() in UTC.
   - Live mode reads Unix.gettimeofday. No operation takes a caller-supplied
     submitted_at or resolved_at. A simulation clock is accepted only on a database
     whose ledger_origin row records simulation. *)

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

  let query db sql params =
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
         let rec loop acc =
           match Sqlite3.step stmt with
           | Sqlite3.Rc.ROW ->
             loop (Array.init (Sqlite3.data_count stmt) (Sqlite3.column stmt) :: acc)
           | Sqlite3.Rc.DONE -> List.rev acc
           | rc -> sql_fail db rc
         in
         loop [])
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

  (* Byte-identical to the executescript text in fabric/ledger.py (sqlite_master.sql). *)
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
end

include Impl

(* Read-only paired-arm linkage over Ledger SQLite databases. Interface: ablation_ledger.mli. *)

type arm_record =
  { seq : int
  ; forecast_id : string
  ; pod_id : string
  ; submitted_at : Ledger.Time.t
  ; entity_id : string
  ; target_event : string
  ; horizon_end : Ledger.Time.t
  ; prob_estimate : float
  ; audit_status : Paired_brier.audit_status
  ; scientific_digest : string option
  ; operational : Manifest.operational option
  ; outcome : int option
  ; resolved_at : Ledger.Time.t option
  ; evidence_hash : string option
  }

type matched_pair =
  { pair_id : string
  ; reading : arm_record option
  ; ablation : arm_record option
  }

type error =
  | Ledger_error of Ledger.error
  | Tampered_ledger of string
  | Legacy_pair_row of string
  | Malformed_citation of string * string
  | Duplicate_arm of string * Paired_brier.arm
  | Invalid_resolution of string
  | Mismatched_pair_target of string
  | Conflicting_outcomes of string
  | Mismatched_scientific_digest of string
  | Scoring_error of Paired_brier.error

let error_to_string = function
  | Ledger_error e -> "ledger: " ^ Ledger.error_to_string e
  | Tampered_ledger msg -> "tampered ledger: " ^ msg
  | Legacy_pair_row fid -> "paired forecast is a legacy untrusted row: " ^ fid
  | Malformed_citation (fid, msg) ->
    Printf.sprintf "forecast %s has malformed ablation linkage: %s" fid msg
  | Duplicate_arm (pid, arm) ->
    Printf.sprintf "pair %s has duplicate %s arm" pid (Paired_brier.arm_to_string arm)
  | Invalid_resolution fid -> "forecast has invalid resolution metadata: " ^ fid
  | Mismatched_pair_target pid ->
    "reading and ablation arms disagree on target/entity/horizon: " ^ pid
  | Conflicting_outcomes pid ->
    "reading and ablation arms have conflicting outcomes: " ^ pid
  | Mismatched_scientific_digest pid -> "scientific_digest mismatch on pair: " ^ pid
  | Scoring_error e -> "scoring: " ^ Paired_brier.error_to_string e
;;

let linkage_kind = "ablation_pair"

let linkage_citation ?audit_status ?scientific_digest ?operational ~pair_id ~arm () =
  let fields =
    [ "kind", `String linkage_kind
    ; "pair_id", `String pair_id
    ; "arm", `String (Paired_brier.arm_to_string arm)
    ]
  in
  let fields =
    match audit_status with
    | None -> fields
    | Some st ->
      ("audit_status", `String (Paired_brier.audit_status_to_string st)) :: fields
  in
  let fields =
    match scientific_digest with
    | None -> fields
    | Some d -> ("scientific_digest", `String d) :: fields
  in
  let fields =
    match operational with
    | None -> fields
    | Some (op : Manifest.operational) ->
      ("operational", `Assoc [ "commit", `String op.commit; "image", `String op.image ])
      :: fields
  in
  `Assoc fields
;;

type linkage =
  { link_pair_id : string
  ; link_arm : Paired_brier.arm
  ; link_audit_status : Paired_brier.audit_status
  ; link_scientific_digest : string option
  ; link_operational : Manifest.operational option
  }

let arm_of_string = function
  | "reading" -> Some Paired_brier.Reading
  | "ablation" -> Some Paired_brier.Ablation
  | _ -> None
;;

let parse_operational_opt fid kv =
  match List.assoc_opt "operational" kv with
  | None | Some `Null -> Ok None
  | Some (`Assoc op_kv) ->
    (match List.assoc_opt "commit" op_kv, List.assoc_opt "image" op_kv with
     | Some (`String commit), Some (`String image)
       when String.trim commit <> "" && String.trim image <> "" ->
       Ok (Some ({ Manifest.commit; image } : Manifest.operational))
     | _ ->
       Error
         (Malformed_citation
            (fid, "operational must contain non-empty commit and image strings")))
  | Some _ -> Error (Malformed_citation (fid, "operational must be a JSON object"))
;;

let parse_linkage_object fid kv =
  let has_kind = List.assoc_opt "kind" kv = Some (`String linkage_kind) in
  let has_pair = List.mem_assoc "pair_id" kv in
  let has_arm = List.mem_assoc "arm" kv in
  if (not has_kind) && (not has_pair) && not has_arm
  then Ok None
  else if (not has_kind) && not (has_pair && has_arm)
  then Error (Malformed_citation (fid, "citation specifies only one of pair_id or arm"))
  else (
    match List.assoc_opt "pair_id" kv, List.assoc_opt "arm" kv with
    | Some (`String pid), Some (`String arm_s) when String.trim pid <> "" ->
      (match arm_of_string arm_s with
       | None -> Error (Malformed_citation (fid, "unknown arm: " ^ arm_s))
       | Some link_arm ->
         let audit_res =
           match List.assoc_opt "audit_status" kv with
           | None | Some `Null -> Ok Paired_brier.Unknown
           | Some (`String s) ->
             (match Paired_brier.audit_status_of_string s with
              | Some st -> Ok st
              | None -> Error (Malformed_citation (fid, "unknown audit_status: " ^ s)))
           | Some _ -> Error (Malformed_citation (fid, "audit_status must be a string"))
         in
         let digest_res =
           match List.assoc_opt "scientific_digest" kv with
           | None | Some `Null -> Ok None
           | Some (`String d) when String.trim d <> "" -> Ok (Some d)
           | Some _ ->
             Error
               (Malformed_citation (fid, "scientific_digest must be a non-empty string"))
         in
         (match audit_res, digest_res, parse_operational_opt fid kv with
          | Ok link_audit_status, Ok link_scientific_digest, Ok link_operational ->
            Ok
              (Some
                 { link_pair_id = pid
                 ; link_arm
                 ; link_audit_status
                 ; link_scientific_digest
                 ; link_operational
                 })
          | (Error _ as e), _, _ | _, (Error _ as e), _ | _, _, (Error _ as e) -> e))
    | _ ->
      Error
        (Malformed_citation
           (fid, "ablation linkage requires non-empty string pair_id and arm")))
;;

let extract_linkage fid rationale_raw =
  match Yojson.Safe.from_string rationale_raw with
  | exception Yojson.Json_error msg ->
    Error (Malformed_citation (fid, "invalid JSON: " ^ msg))
  | `List items ->
    let rec go found = function
      | [] -> Ok found
      | `Assoc kv :: rest ->
        (match parse_linkage_object fid kv with
         | Error _ as e -> e
         | Ok None -> go found rest
         | Ok (Some link) ->
           (match found with
            | None -> go (Some link) rest
            | Some _ ->
              Error
                (Malformed_citation
                   (fid, "multiple ablation linkage citations on one forecast"))))
      | _ :: _ ->
        Error (Malformed_citation (fid, "rationale_citations entry is not an object"))
    in
    go None items
  | _ -> Error (Malformed_citation (fid, "rationale_citations is not a JSON list"))
;;

let is_sha256 s =
  String.length s = 64
  && String.for_all
       (function
         | '0' .. '9' | 'a' .. 'f' | 'A' .. 'F' -> true
         | _ -> false)
       s
;;

exception Abort of error

let abort e = raise_notrace (Abort e)

let text_of = function
  | Sqlite3.Data.TEXT s | Sqlite3.Data.BLOB s -> s
  | _ -> abort (Ledger_error (Sqlite "expected TEXT column"))
;;

let int_of = function
  | Sqlite3.Data.INT i -> Int64.to_int i
  | _ -> abort (Ledger_error (Sqlite "expected INTEGER column"))
;;

let float_of = function
  | Sqlite3.Data.FLOAT f -> f
  | Sqlite3.Data.INT i -> Int64.to_float i
  | _ -> abort (Ledger_error (Sqlite "expected REAL column"))
;;

let exec db sql =
  match Sqlite3.exec db sql with
  | Sqlite3.Rc.OK -> ()
  | rc ->
    abort (Ledger_error (Sqlite (Sqlite3.Rc.to_string rc ^ ": " ^ Sqlite3.errmsg db)))
;;

let query db sql =
  let stmt = Sqlite3.prepare db sql in
  Fun.protect
    ~finally:(fun () -> ignore (Sqlite3.finalize stmt))
    (fun () ->
       let acc = ref [] in
       let rec loop () =
         match Sqlite3.step stmt with
         | Sqlite3.Rc.ROW ->
           let row = Array.init (Sqlite3.data_count stmt) (Sqlite3.column stmt) in
           acc := row :: !acc;
           loop ()
         | Sqlite3.Rc.DONE -> List.rev !acc
         | rc ->
           abort
             (Ledger_error (Sqlite (Sqlite3.Rc.to_string rc ^ ": " ^ Sqlite3.errmsg db)))
       in
       loop ())
;;

let parse_time fid label s =
  match Ledger.Time.of_iso s with
  | Ok t -> t
  | Error msg ->
    abort (Ledger_error (Invalid_timestamp (Printf.sprintf "%s (%s): %s" fid label msg)))
;;

let read_legacy_cutoff db =
  match
    query
      db
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'ledger_origin'"
  with
  | [] ->
    (match query db "SELECT COALESCE(MAX(seq), 0) FROM forecasts" with
     | [ [| max_seq |] ] -> int_of max_seq
     | _ -> 0)
  | _ ->
    (match query db "SELECT legacy_seq FROM ledger_origin WHERE singleton = 1" with
     | [ [| legacy |] ] -> int_of legacy
     | _ ->
       (match query db "SELECT COALESCE(MAX(seq), 0) FROM forecasts" with
        | [ [| max_seq |] ] -> int_of max_seq
        | _ -> 0))
;;

let read_pairs_from_db db =
  let legacy_cutoff = read_legacy_cutoff db in
  let rows =
    query
      db
      "SELECT f.seq, f.forecast_id, f.pod_id, f.submitted_at, f.entity_id, \
       f.target_event, f.horizon_end, f.prob_estimate, f.rationale_citations, r.outcome, \
       r.resolved_at, r.evidence_hash FROM forecasts f LEFT JOIN resolutions r ON \
       f.forecast_id = r.forecast_id ORDER BY f.seq ASC"
  in
  let table : (string, matched_pair) Hashtbl.t = Hashtbl.create 32 in
  let order = ref [] in
  List.iter
    (fun row ->
       let seq = int_of row.(0) in
       let forecast_id = text_of row.(1) in
       let rationale_raw = text_of row.(8) in
       match extract_linkage forecast_id rationale_raw with
       | Error e -> abort e
       | Ok None -> ()
       | Ok (Some link) ->
         if seq <= legacy_cutoff then abort (Legacy_pair_row forecast_id);
         let pod_id = text_of row.(2) in
         let submitted_at = parse_time forecast_id "submitted_at" (text_of row.(3)) in
         let entity_id = text_of row.(4) in
         let target_event = text_of row.(5) in
         let horizon_end = parse_time forecast_id "horizon_end" (text_of row.(6)) in
         let prob_estimate = float_of row.(7) in
         if Ledger.Time.compare submitted_at horizon_end >= 0
         then abort (Invalid_resolution forecast_id);
         let outcome, resolved_at, evidence_hash =
           match row.(9), row.(10), row.(11) with
           | Sqlite3.Data.NULL, Sqlite3.Data.NULL, Sqlite3.Data.NULL -> None, None, None
           | o_d, r_d, ev_d ->
             let o = int_of o_d in
             let rt = parse_time forecast_id "resolved_at" (text_of r_d) in
             let ev = text_of ev_d in
             if
               (o <> 0 && o <> 1)
               || Ledger.Time.compare horizon_end rt > 0
               || not (is_sha256 ev)
             then abort (Invalid_resolution forecast_id);
             Some o, Some rt, Some ev
         in
         let record =
           { seq
           ; forecast_id
           ; pod_id
           ; submitted_at
           ; entity_id
           ; target_event
           ; horizon_end
           ; prob_estimate
           ; audit_status = link.link_audit_status
           ; scientific_digest = link.link_scientific_digest
           ; operational = link.link_operational
           ; outcome
           ; resolved_at
           ; evidence_hash
           }
         in
         let pid = link.link_pair_id in
         let current =
           match Hashtbl.find_opt table pid with
           | Some mp -> mp
           | None ->
             order := pid :: !order;
             { pair_id = pid; reading = None; ablation = None }
         in
         let updated =
           match link.link_arm with
           | Paired_brier.Reading ->
             if Option.is_some current.reading
             then abort (Duplicate_arm (pid, Paired_brier.Reading));
             { current with reading = Some record }
           | Paired_brier.Ablation ->
             if Option.is_some current.ablation
             then abort (Duplicate_arm (pid, Paired_brier.Ablation));
             { current with ablation = Some record }
         in
         Hashtbl.replace table pid updated)
    rows;
  List.rev_map (Hashtbl.find table) !order
;;

let read_pairs path =
  try
    if not (Sys.file_exists path)
    then Error (Ledger_error (Io (path ^ ": no such file")))
    else if Sys.is_directory path
    then Error (Ledger_error (Io (path ^ ": is a directory")))
    else (
      let db = Sqlite3.db_open ~mode:`READONLY path in
      Fun.protect
        ~finally:(fun () -> ignore (Sqlite3.db_close db))
        (fun () ->
           Sqlite3.busy_timeout db 5000;
           exec db "PRAGMA query_only = ON";
           exec db "BEGIN";
           let result =
             Fun.protect
               ~finally:(fun () -> ignore (Sqlite3.exec db "ROLLBACK"))
               (fun () -> read_pairs_from_db db)
           in
           Ok result))
  with
  | Abort e -> Error e
  | Sqlite3.SqliteError m | Sqlite3.Error m -> Error (Ledger_error (Sqlite m))
  | Unix.Unix_error (e, fn, arg) ->
    Error (Ledger_error (Io (Printf.sprintf "%s(%s): %s" fn arg (Unix.error_message e))))
;;

let status_severity = function
  | Paired_brier.Denied -> 4
  | Paired_brier.Failed -> 3
  | Paired_brier.Early_exit -> 2
  | Paired_brier.Unknown -> 1
  | Paired_brier.Passed -> 0
;;

let combine_status a b = if status_severity a >= status_severity b then a else b

let check_expected_digest pid expected arm_opt =
  match expected, arm_opt with
  | None, _ | _, None -> Ok ()
  | Some exp, Some (r : arm_record) ->
    (match r.scientific_digest with
     | Some d when d = exp -> Ok ()
     | _ -> Error (Mismatched_scientific_digest pid))
;;

let ( let* ) = Result.bind

let to_brier_pair ?expected_scientific_digest (mp : matched_pair) =
  let* () = check_expected_digest mp.pair_id expected_scientific_digest mp.reading in
  let* () = check_expected_digest mp.pair_id expected_scientific_digest mp.ablation in
  match mp.reading, mp.ablation with
  | Some r, Some a ->
    if
      r.entity_id <> a.entity_id
      || r.target_event <> a.target_event
      || Ledger.Time.compare r.horizon_end a.horizon_end <> 0
    then Error (Mismatched_pair_target mp.pair_id)
    else
      let* () =
        match r.scientific_digest, a.scientific_digest with
        | Some dr, Some da when dr <> da ->
          Error (Mismatched_scientific_digest mp.pair_id)
        | _ -> Ok ()
      in
      let* outcome, resolved_at =
        match r.outcome, a.outcome with
        | Some o1, Some o2 when o1 <> o2 -> Error (Conflicting_outcomes mp.pair_id)
        | Some o, Some _ ->
          let resolved =
            match r.resolved_at, a.resolved_at with
            | Some t1, Some t2 ->
              let latest = if Ledger.Time.compare t1 t2 >= 0 then t1 else t2 in
              Some (Ledger.Time.to_iso latest)
            | Some t, None | None, Some t -> Some (Ledger.Time.to_iso t)
            | None, None -> None
          in
          Ok (Some o, resolved)
        | _ -> Ok (None, None)
      in
      Ok
        { Paired_brier.pair_id = mp.pair_id
        ; registration_week = Paired_brier.week_index r.submitted_at
        ; p_reading = Some r.prob_estimate
        ; p_ablation = Some a.prob_estimate
        ; outcome
        ; audit_status = combine_status r.audit_status a.audit_status
        ; resolved_at
        }
  | Some r, None ->
    Ok
      { Paired_brier.pair_id = mp.pair_id
      ; registration_week = Paired_brier.week_index r.submitted_at
      ; p_reading = Some r.prob_estimate
      ; p_ablation = None
      ; outcome = None
      ; audit_status = r.audit_status
      ; resolved_at = None
      }
  | None, Some a ->
    Ok
      { Paired_brier.pair_id = mp.pair_id
      ; registration_week = Paired_brier.week_index a.submitted_at
      ; p_reading = None
      ; p_ablation = Some a.prob_estimate
      ; outcome = None
      ; audit_status = a.audit_status
      ; resolved_at = None
      }
  | None, None -> Error (Scoring_error (Missing_arm (mp.pair_id, Reading)))
;;

let score_db ?looks ?alpha ?scientific_digest ?registered path =
  let* audit =
    match Ledger.audit_db path with
    | Ok a -> Ok a
    | Error e -> Error (Ledger_error e)
  in
  if not audit.schema_valid
  then Error (Tampered_ledger (String.concat "; " audit.schema_errors))
  else if audit.chain_verdict <> Some true
  then Error (Tampered_ledger "hash chain verification failed")
  else
    let* matched = read_pairs path in
    let rec convert acc = function
      | [] -> Ok (List.rev acc)
      | mp :: rest ->
        let* bp = to_brier_pair ?expected_scientific_digest:scientific_digest mp in
        convert (bp :: acc) rest
    in
    let* pairs = convert [] matched in
    let registered =
      match registered with
      | Some ids -> ids
      | None -> List.map (fun (p : Paired_brier.pair) -> p.pair_id) pairs
    in
    match Paired_brier.score ?looks ?alpha ~registered pairs with
    | Ok report -> Ok report
    | Error e -> Error (Scoring_error e)
;;

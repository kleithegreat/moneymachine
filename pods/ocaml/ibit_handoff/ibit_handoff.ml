(* Desktop source-only run for H-1 (W19 19K). See ibit_handoff.mli and
   wiki/systems/ibit-handoff.md. *)

module H = Hl_flow_shock
module R = Ibit_replay
module A = Ibit_admit
module W = Ibit_witness
module M = Ibit_match
module S = Ibit_support
module Mf = Ibit_manifest

let ( let* ) = Result.bind
let day_ms = 86_400_000
let hour_ms = 3_600_000

(* ---- Layout ---- *)

let digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s

let yyyymmdd d =
  let y, m, dd = H.civil_of_days d in
  Printf.sprintf "%04d%02d%02d" y m dd
;;

let iso_date d =
  let y, m, dd = H.civil_of_days d in
  Printf.sprintf "%04d-%02d-%02d" y m dd
;;

let day_of_dir name =
  let compact =
    match String.length name with
    | 8 when digits name -> Some name
    | 10
      when name.[4] = '-'
           && name.[7] = '-'
           && digits (String.sub name 0 4)
           && digits (String.sub name 5 2)
           && digits (String.sub name 8 2) ->
      Some (String.sub name 0 4 ^ String.sub name 5 2 ^ String.sub name 8 2)
    | _ -> None
  in
  match compact with
  | None -> None
  | Some c ->
    (* Reject dates that only exist after normalization, such as 20260230. *)
    (match H.days_of_date c with
     | Some d when yyyymmdd d = c -> Some d
     | _ -> None)
;;

let hour_of_name name =
  let suffix = ".jsonl" in
  let n = String.length name - String.length suffix in
  if n < 1 || n > 2 || String.sub name n (String.length suffix) <> suffix
  then None
  else (
    let stem = String.sub name 0 n in
    if not (digits stem)
    then None
    else (
      let h = int_of_string stem in
      if h <= 23 then Some h else None))
;;

let admissible_day d = d >= W.first_day && d < W.embargo_day

let kind_dir = function
  | R.Fills -> "fills"
  | R.Books -> "books"
;;

let canonical_path (f : R.file) =
  Printf.sprintf "%s/%s/%02d.jsonl" (kind_dir f.kind) (yyyymmdd f.date) f.hour
;;

(* Canonical order: date, hour, fills before books. *)
let file_order (a : R.file) (b : R.file) =
  let rank = function
    | R.Fills -> 0
    | R.Books -> 1
  in
  compare (a.date, a.hour, rank a.kind) (b.date, b.hour, rank b.kind)
;;

(* ---- Fill legs ---- *)

type leg_reject =
  | Not_json
  | Leg_embargoed
  | Bad_shape of string

let leg_reject_name = function
  | Not_json -> "not_json"
  | Leg_embargoed -> "embargoed"
  | Bad_shape f -> "bad_shape:" ^ f
;;

(* A JSON string's contents or a number's literal, exactly as recorded. *)
let native (v : Yojson.Raw.t) =
  match v with
  | `Stringlit lit ->
    (match Yojson.Safe.from_string lit with
     | `String s -> Some s
     | _ -> None
     | exception _ -> None)
  | `Intlit s | `Floatlit s -> Some s
  | _ -> None
;;

let assoc_field k (v : Yojson.Raw.t) =
  match v with
  | `Assoc l -> List.assoc_opt k l
  | _ -> None
;;

let req_text name o =
  match Option.bind o native with
  | Some s -> Ok s
  | None -> Error (Bad_shape name)
;;

let iso_ms name s =
  match H.ms_of_iso s with
  | Some t -> Ok t
  | None -> Error (Bad_shape name)
;;

let map_result f l =
  List.fold_right
    (fun x acc ->
       let* acc = acc in
       let* y = f x in
       Ok (y :: acc))
    l
    (Ok [])
;;

let legs_of_fill_line ~coin ~date ~hour ~line s =
  match Yojson.Raw.from_string s with
  | exception _ -> Error Not_json
  | `Assoc _ as j ->
    let field k = assoc_field k j in
    let* block_number = req_text "block_number" (field "block_number") in
    let* block_time = req_text "block_time" (field "block_time") in
    let* block_ms = iso_ms "block_time" block_time in
    let* receipt_ms =
      match field "local_time" with
      | None -> Ok None
      | Some v ->
        let* t = req_text "local_time" (Some v) in
        let* ms = iso_ms "local_time" t in
        Ok (Some ms)
    in
    let* events =
      match field "events" with
      | Some (`List l) -> Ok l
      | _ -> Error (Bad_shape "events")
    in
    let* fills =
      map_result
        (fun (e : Yojson.Raw.t) ->
           match e with
           | `List [ u; (`Assoc _ as f) ] ->
             let* user = req_text "user" (Some u) in
             let* time = req_text "time" (assoc_field "time" f) in
             (match int_of_string_opt time with
              | Some t when digits time -> Ok (user, f, time, t)
              | _ -> Error (Bad_shape "time"))
           | _ -> Error (Bad_shape "event"))
        events
    in
    let times = List.map (fun (_, _, _, t) -> t) fills in
    if
      List.exists
        (fun t -> t >= H.embargo_ms)
        ((block_ms :: Option.to_list receipt_ms) @ times)
    then Error Leg_embargoed
    else
      let* kept =
        map_result
          (fun (pos, (user, f, time, _)) ->
             let fld k = assoc_field k f in
             let* c = req_text "coin" (fld "coin") in
             if c <> coin
             then Ok None
             else
               let* crossed =
                 match fld "crossed" with
                 | Some (`Bool b) -> Ok b
                 | _ -> Error (Bad_shape "crossed")
               in
               let* oid = req_text "oid" (fld "oid") in
               let* side = req_text "side" (fld "side") in
               let* dir = req_text "dir" (fld "dir") in
               let* px = req_text "px" (fld "px") in
               let* sz = req_text "sz" (fld "sz") in
               let* tid = req_text "tid" (fld "tid") in
               let* hash = req_text "hash" (fld "hash") in
               Ok
                 (Some
                    { W.coin = c
                    ; user
                    ; oid
                    ; block_number
                    ; block_time
                    ; side
                    ; dir
                    ; crossed
                    ; px
                    ; sz
                    ; time
                    ; tid
                    ; hash
                    ; receipt_ms
                    ; source = { W.date; hour; line; pos }
                    }))
          (List.mapi (fun i x -> i, x) fills)
      in
      Ok (List.filter_map Fun.id kept)
  | _ -> Error (Bad_shape "line")
;;

(* ---- Options ---- *)

type options =
  { coin : string
  ; lag_ms : int
  ; documented : (string * string) list
  ; reuse : H.trade_key list
  ; candidates : int list
  ; code : Mf.code
  ; license : string
  }

type source =
  { files : R.file list
  ; read : R.file -> string
  }

let lines_of_option_file s =
  String.split_on_char '\n' s
  |> List.mapi (fun i l -> i + 1, String.trim l)
  |> List.filter (fun (_, l) -> l <> "" && l.[0] <> '#')
;;

let parse_sessions s =
  map_result
    (fun (n, l) ->
       match day_of_dir l with
       | Some d -> Ok d
       | None -> Error (Printf.sprintf "line %d: not a YYYY-MM-DD date" n))
    (lines_of_option_file s)
;;

let parse_documented s =
  map_result
    (fun (n, l) ->
       match String.split_on_char '\t' l with
       | [ bn; bt ] when bn <> "" && bt <> "" -> Ok (bn, bt)
       | _ -> Error (Printf.sprintf "line %d: expected block_number<TAB>block_time" n))
    (lines_of_option_file s)
;;

let parse_reuse s =
  map_result
    (fun (n, l) ->
       match String.split_on_char '\t' l with
       | [ c; e; t ] when c <> "" && digits e && digits t ->
         (match int_of_string_opt e, int_of_string_opt t with
          | Some kevent_ms, Some ktid -> Ok { H.kcoin = c; kevent_ms; ktid }
          | _ -> Error (Printf.sprintf "line %d: number out of range" n))
       | _ -> Error (Printf.sprintf "line %d: expected coin<TAB>event_ms<TAB>tid" n))
    (lines_of_option_file s)
;;

(* ---- Verdict ---- *)

type hold =
  | Witness_rejected_lines of (string * int) list
  | Witness_outside_archive of string
  | Witness_hold of
      { unexplained : int
      ; shortfalls : string list
      }
  | Replay_invalid of string list
  | Inventory_mismatch of string list
  | Admission_error of string
  | Shadow_disagreement of int
  | Session_error of int * string
  | Policy_error of string
  | Support_hold of string list
  | Manifest_error of string list

let hold_name = function
  | Witness_rejected_lines _ -> "witness_rejected_lines"
  | Witness_outside_archive _ -> "witness_outside_archive"
  | Witness_hold _ -> "witness_hold"
  | Replay_invalid _ -> "replay_invalid"
  | Inventory_mismatch _ -> "inventory_mismatch"
  | Admission_error _ -> "admission_error"
  | Shadow_disagreement _ -> "shadow_disagreement"
  | Session_error _ -> "session_error"
  | Policy_error _ -> "policy_error"
  | Support_hold _ -> "support_hold"
  | Manifest_error _ -> "manifest_error"
;;

let hold_detail = function
  | Witness_rejected_lines l ->
    String.concat "," (List.map (fun (r, n) -> Printf.sprintf "%s=%d" r n) l)
  | Witness_outside_archive s | Admission_error s | Policy_error s -> s
  | Witness_hold { unexplained; shortfalls } ->
    String.concat "," (Printf.sprintf "unexplained=%d" unexplained :: shortfalls)
  | Replay_invalid l | Inventory_mismatch l | Support_hold l | Manifest_error l ->
    String.concat "," l
  | Shadow_disagreement n -> string_of_int n
  | Session_error (d, s) -> iso_date d ^ ":" ^ s
;;

type stage =
  | Ready_for_target_join
  | Hold of hold list

type error =
  | Replay_error of string
  | Input_changed of string
  | Bad_options of string list

let error_name = function
  | Replay_error s -> "replay_error: " ^ s
  | Input_changed p -> "input_changed: " ^ p
  | Bad_options l -> "bad_options: " ^ String.concat "; " l
;;

type outcome =
  { stage : stage
  ; manifest : Mf.t option
  ; report : Yojson.Safe.t
  }

(* ---- Helpers ---- *)

let sha256 s = Digestif.SHA256.(to_hex (digest_string s))

(* Lines of a file; a final newline ends the last line rather than starting an empty
   one. *)
let split_lines s =
  match String.split_on_char '\n' s with
  | [] -> []
  | l ->
    (match List.rev l with
     | "" :: rest -> List.rev rest
     | _ -> l)
;;

let count_by name l =
  let tbl = Hashtbl.create 8 in
  List.iter
    (fun x ->
       let k = name x in
       Hashtbl.replace tbl k (1 + Option.value ~default:0 (Hashtbl.find_opt tbl k)))
    l;
  Hashtbl.fold (fun k n acc -> (k, n) :: acc) tbl [] |> List.sort compare
;;

let fc x = Option.value ~default:"nonfinite" (Mf.float_cell x)
let ic = Mf.int_cell
let sign_up s = if s > 0 then A.Up else A.Down

let sign_name = function
  | A.Up -> "up"
  | A.Down -> "down"
;;

let era_name = function
  | A.Fast -> "fast"
  | A.Slow -> "slow"
;;

let side_name = function
  | M.Earlier -> "earlier"
  | M.Later -> "later"
;;

exception Stop of error

(* A trace trigger with its definitive check, as Ibit_match sees the check stage. *)
let structural_of cfg rep ~shadow ~sid (tr : R.trigger) (c : R.check) =
  (* Ibit_match labels on the exchange's own levels, as the replay's traces do. Every
     checked trigger has them; a miss is a replay defect, not data. *)
  let to_m = Array.map (fun (l : H.level) -> { M.lpx = l.lpx; lsz = l.lsz }) in
  let prior, now =
    match R.check_levels rep ~shadow tr.u with
    | Some (p, n) -> to_m p, to_m n
    | None -> raise (Stop (Replay_error "check_levels_missing"))
  in
  { M.sid
  ; u = tr.u
  ; d = c.d
  ; ssign = sign_up tr.sign
  ; flow_usd = Float.abs tr.flow_usd
  ; ratio = tr.ratio
  ; opp_prior = prior
  ; opp_now = now
  ; fresh = R.timely_fresh cfg tr
  ; aligned = c.imbalance >= cfg.H.imbalance_min
  }
;;

(* The BTC taker tape of one UTC file date: every crossed fill once, at the earliest
   known time of its identity (coin, event time, tid), as the detector keeps it. Lines
   the parser rejects are the replay's to report. *)
let ticks_of_lines ~coin ~lag_ms lines =
  let best = Hashtbl.create 4096 in
  let seq = ref 0 in
  List.iter
    (fun line ->
       match H.parse_fills_block ~coin line with
       | Error _ -> ()
       | Ok records ->
         List.iter
           (function
             | H.Book _ -> ()
             | H.Trade t ->
               incr seq;
               (match M.tick_of_trade ~lag_ms t with
                | None -> ()
                | Some tk ->
                  let key = H.trade_key t in
                  (match Hashtbl.find_opt best key with
                   | Some (k, _, _) when k <= tk.M.tk -> ()
                   | _ -> Hashtbl.replace best key (tk.M.tk, !seq, tk))))
           records)
    lines;
  Hashtbl.fold (fun _ v acc -> v :: acc) best []
  |> List.sort (fun (k1, s1, _) (k2, s2, _) -> compare (k1, s1) (k2, s2))
  |> List.map (fun (_, _, tk) -> tk)
;;

type session_out =
  { day : int
  ; b0_tally : M.grid_tally option
  ; b1_tally : M.grid_tally option
  ; b0_points : M.point list
  ; b1_points : M.point list
  ; matched : M.report option
  ; design : Ibit_design.part option
  }

(* ---- JSON ---- *)

let jint n = `Int n
let jstr s = `String s
let jcounts l = `Assoc (List.map (fun (k, n) -> k, jint n) l)

(* ---- Run ---- *)

let caller_kinds = Mf.[ Config; Calendar; Events; Policies; Matches; Exclusions; Design ]

let check_options o src =
  let code_errors =
    match Mf.make o.code [] (List.map (fun k -> k, []) caller_kinds) with
    | Ok _ -> []
    | Error l -> List.map Mf.error_name l
  in
  let dup =
    let sorted = List.sort file_order src.files in
    let rec go = function
      | a :: (b :: _ as rest) ->
        if file_order a b = 0 then [ canonical_path a ] else go rest
      | _ -> []
    in
    go sorted |> List.map (fun p -> "duplicate file " ^ p)
  in
  let outside =
    List.filter_map
      (fun (f : R.file) ->
         if admissible_day f.date && f.hour >= 0 && f.hour <= 23
         then None
         else Some ("file outside the archival interval " ^ canonical_path f))
      src.files
  in
  let errs =
    code_errors
    @ dup
    @ outside
    @ (if o.coin = "" then [ "empty coin" ] else [])
    @ (if o.lag_ms < 0 then [ "negative lag" ] else [])
    @ if String.trim o.license = "" then [ "empty license" ] else []
  in
  if errs = [] then Ok () else Error (Bad_options errs)
;;

let run ?(pool = Ibit_design.default_pool) o src =
  let* () = check_options o src in
  let* () =
    if pool.step_ms > 0 && pool.step_ms mod 1_000 = 0
    then Ok ()
    else Error (Bad_options [ "pool step is not a positive multiple of 1000 ms" ])
  in
  let cfg = { R.h1_config with lag_ms = o.lag_ms } in
  let shadow_cfg = { R.shadow_config with lag_ms = o.lag_ms } in
  let files = List.sort file_order src.files in
  try
    (* Pass 1: hash every file, stream it through the replay, read fill legs. *)
    let rp = R.create ~reuse:o.reuse ~config:cfg () in
    let hashes = Hashtbl.create 1024 in
    let inputs = ref [] in
    let legs = ref [] in
    let rejects = ref [] in
    let total_bytes = ref 0 in
    List.iter
      (fun (f : R.file) ->
         let bytes = src.read f in
         let sha = sha256 bytes in
         Hashtbl.replace hashes f sha;
         total_bytes := !total_bytes + String.length bytes;
         let first_ms = (f.date * day_ms) + (f.hour * hour_ms) in
         inputs
         := { Mf.path = canonical_path f
            ; sha256 = sha
            ; bytes = String.length bytes
            ; license = o.license
            ; first_ms
            ; last_ms = first_ms + hour_ms - 1
            }
            :: !inputs;
         let lines = split_lines bytes in
         List.iter
           (fun l ->
              match R.push rp f l with
              | Ok () -> ()
              | Error e -> raise (Stop (Replay_error (R.error_name e))))
           lines;
         match f.kind with
         | R.Books -> ()
         | R.Fills ->
           let date = yyyymmdd f.date in
           List.iteri
             (fun line l ->
                match legs_of_fill_line ~coin:o.coin ~date ~hour:f.hour ~line l with
                | Ok ls -> legs := List.rev_append ls !legs
                | Error e -> rejects := leg_reject_name e :: !rejects)
             lines)
      files;
    let rep =
      match R.finish rp with
      | Ok r -> r
      | Error e -> raise (Stop (Replay_error (R.error_name e)))
    in
    let holds = ref [] in
    let hold h = holds := h :: !holds in
    (* Witness. *)
    let rejected = count_by Fun.id !rejects in
    if rejected <> [] then hold (Witness_rejected_lines rejected);
    let witness =
      W.run { W.h1_config with lag_ms = o.lag_ms; documented = o.documented } !legs
    in
    (match witness with
     | Error e -> hold (Witness_outside_archive (W.error_name e))
     | Ok { verdict = W.Pass; _ } -> ()
     | Ok { verdict = W.Hold { unexplained; shortfalls }; _ } ->
       let name = function
         | W.Too_few_matches n -> Printf.sprintf "too_few_matches=%d" n
         | W.Too_few_dates n -> Printf.sprintf "too_few_dates=%d" n
         | W.Too_few_buys n -> Printf.sprintf "too_few_buys=%d" n
         | W.Too_few_sells n -> Printf.sprintf "too_few_sells=%d" n
         | W.Missing_era W.Fast -> "missing_fast_era"
         | W.Missing_era W.Slow -> "missing_slow_era"
       in
       hold (Witness_hold { unexplained; shortfalls = List.map name shortfalls }));
    (* Replay validity. *)
    (match rep.validity with
     | Ok () -> ()
     | Error issues -> hold (Replay_invalid (List.map R.issue_name issues)));
    (* Complete days and the registered inventory. *)
    let complete kind =
      List.filter (fun (f : R.file) -> f.kind = kind) files
      |> List.map (fun (f : R.file) -> f.date)
      |> count_by Fun.id
      |> List.filter_map (fun (d, n) -> if n = 24 then Some d else None)
    in
    let fill_days = complete R.Fills in
    let book_days = complete R.Books in
    let inv = A.intersect ~fill_days ~book_days ~candidates:o.candidates in
    let registered = A.registered_inventory inv in
    let universe =
      match registered with
      | Ok u -> Some u
      | Error err ->
        let names =
          match err with
          | `Inventory l ->
            List.map
              (fun (A.Inventory_mismatch { field; expected; got }) ->
                 Printf.sprintf "%s expected %d got %d" field expected got)
              l
          | `Universe l -> List.map A.universe_error_name l
        in
        hold (Inventory_mismatch names);
        (* Diagnostics continue on the sessions found; the verdict stays HOLD. *)
        (match A.universe inv.dates with
         | Ok u -> Some u
         | Error l ->
           hold (Inventory_mismatch (List.map A.universe_error_name l));
           None)
    in
    let signals = Hashtbl.create 256 in
    List.iter (fun (s : R.signal) -> Hashtbl.replace signals s.cid s) rep.signals;
    let admit =
      match universe with
      | None -> None
      | Some u ->
        (match A.admit u (R.confirmations rep) with
         | Ok ar -> Some ar
         | Error e ->
           hold (Admission_error (A.input_error_name e));
           None)
    in
    let measurement = Option.map (R.slow_measurement ~config:cfg rep) admit in
    (* Shadow cohort: Ibit_match's selection over the shadow trace's checked triggers
       must retain exactly the checks the replay's shadow trace retained. *)
    let shadow_e_b1 = Hashtbl.create 256 in
    let shadow_in =
      List.concat_map (fun (d : R.day) -> d.shadow) rep.days
      |> List.filter_map (fun (tr : R.trigger) ->
        match tr.check with
        | Some c when c.d > tr.u -> Some (tr, c)
        | _ -> None)
      |> List.mapi (fun sid (tr, (c : R.check)) ->
        Hashtbl.replace shadow_e_b1 sid c.e_b1;
        structural_of shadow_cfg rep ~shadow:true ~sid tr c)
    in
    let shadow =
      match M.shadow M.registered.shadow_anchor shadow_in with
      | Ok r -> Some r
      | Error e ->
        hold (Policy_error ("shadow: " ^ M.shadow_error_name e));
        None
    in
    let shadow_diff =
      match shadow with
      | None -> 0
      | Some (kept, _) ->
        let ours =
          List.map (fun ((s : M.structural), l) -> s.u, (l = M.Replenished : bool)) kept
        in
        let theirs =
          List.map (fun (_, l, (tr : R.trigger)) -> tr.u, l = R.R) (R.shadow_events rep)
        in
        let missing a b = List.length (List.filter (fun x -> not (List.mem x b)) a) in
        missing ours theirs + missing theirs ours
    in
    if shadow_diff > 0 then hold (Shadow_disagreement shadow_diff);
    let r_checks =
      match shadow with
      | None -> []
      | Some (kept, _) ->
        List.filter_map (fun (s, l) -> if l = M.Replenished then Some s else None) kept
    in
    (* Pass 2: per registered session, the tape, the grids and the matching. *)
    let s_of_admission (ad : A.admission) =
      match Hashtbl.find_opt signals ad.conf.cid with
      | Some { trace = { check = Some c; _ } as tr; _ } ->
        Some (structural_of cfg rep ~shadow:false ~sid:ad.conf.cid tr c)
      | _ -> None
    in
    let s_check sid =
      match Hashtbl.find_opt signals sid with
      | Some ({ trace = { check = Some c; _ }; _ } as sg) ->
        Some (c.e_b1, S.strict_j (R.check_times sg))
      | _ -> None
    in
    let sessions =
      match universe, admit with
      | Some u, Some ar ->
        List.map
          (fun day ->
             let day_files =
               List.filter (fun (f : R.file) -> f.kind = R.Fills && f.date = day) files
             in
             let lines =
               List.concat_map
                 (fun f ->
                    let bytes = src.read f in
                    if Some (sha256 bytes) <> Hashtbl.find_opt hashes f
                    then raise (Stop (Input_changed (canonical_path f)));
                    split_lines bytes)
                 day_files
             in
             let lo, hi = M.required_span day in
             let ticks =
               ticks_of_lines ~coin:o.coin ~lag_ms:o.lag_ms lines
               |> List.filter (fun (t : M.tick) -> t.tk >= lo && t.tk <= hi)
             in
             let empty =
               { day
               ; b0_tally = None
               ; b1_tally = None
               ; b0_points = []
               ; b1_points = []
               ; matched = None
               ; design = None
               }
             in
             match M.tape ~lo ~hi ticks with
             | Error e ->
               hold (Session_error (day, "tape: " ^ M.tape_error_name e));
               empty
             | Ok tp ->
               (match M.grid M.B0 tp ~day, M.grid M.B1 tp ~day with
                | Ok (b0, t0), Ok (b1, t1) ->
                  let ads =
                    List.filter (fun (ad : A.admission) -> ad.session = day) ar.admitted
                  in
                  let s = List.filter_map s_of_admission ads in
                  if List.length s <> List.length ads
                  then hold (Session_error (day, "admitted signal without a check"));
                  let matched =
                    match M.match_session M.registered tp ~day ~s ~b0 ~b1 ~r:r_checks with
                    | Ok mr -> Some mr
                    | Error e ->
                      hold (Session_error (day, M.match_error_name e));
                      None
                  in
                  let design =
                    Option.bind matched (fun mr ->
                      match
                        Ibit_design.session
                          pool
                          tp
                          ~s_check
                          ~r_e_b1:(Hashtbl.find_opt shadow_e_b1)
                          ~r:r_checks
                          mr
                      with
                      | Ok part -> Some part
                      | Error e ->
                        hold (Session_error (day, "design: " ^ e));
                        None)
                  in
                  { day
                  ; b0_tally = Some t0
                  ; b1_tally = Some t1
                  ; b0_points = b0
                  ; b1_points = b1
                  ; matched
                  ; design
                  }
                | Error (M.Tape_short { day = d }), _
                | _, Error (M.Tape_short { day = d }) ->
                  hold (Session_error (d, "tape_short"));
                  empty))
          (A.sessions u)
      | _ -> []
    in
    let policy pts =
      match universe with
      | None -> None
      | Some u ->
        (match M.policy M.registered.policy_cooldown u pts with
         | Ok r -> Some r
         | Error e ->
           hold (Policy_error (A.input_error_name e));
           None)
    in
    let b0_policy = policy (List.concat_map (fun s -> s.b0_points) sessions) in
    let b1_policy = policy (List.concat_map (fun s -> s.b1_points) sessions) in
    let results =
      List.concat_map
        (fun s ->
           match s.matched with
           | Some mr -> mr.results
           | None -> [])
        sessions
    in
    let events =
      List.concat_map
        (fun s ->
           match s.matched with
           | Some mr -> mr.support
           | None -> [])
        sessions
    in
    let support = Option.map (fun m -> S.assess m events) measurement in
    (match support with
     | Some { verdict = S.Hold l; _ } -> hold (Support_hold (List.map S.hold_name l))
     | Some { verdict = S.Support_adequate; _ } -> ()
     | None -> hold (Support_hold [ "not_assessed" ]));
    (* ---- Manifest ---- *)
    let config_rows =
      [ [ "coin"; o.coin ]
      ; [ "lag_ms"; ic o.lag_ms ]
      ; [ "window_ms"; ic cfg.window_ms ]
      ; [ "ratio_min"; fc cfg.ratio_min ]
      ; [ "min_usd"; fc cfg.min_usd ]
      ; [ "imbalance_min"; fc cfg.imbalance_min ]
      ; [ "refill_ms"; ic cfg.refill_ms ]
      ; [ "refill_frac"; fc cfg.refill_frac ]
      ; [ "stale_ms"; ic cfg.stale_ms ]
      ; [ "cooldown_ms"; ic cfg.cooldown_ms ]
      ; [ "shadow_cooldown_ms"; ic shadow_cfg.cooldown_ms ]
      ; [ "witness_min_matches"; ic W.h1_criteria.min_matches ]
      ; [ "witness_min_dates"; ic W.h1_criteria.min_dates ]
      ; [ "witness_min_per_sign"; ic W.h1_criteria.min_per_sign ]
      ; [ "witness_both_eras"; string_of_bool W.h1_criteria.both_eras ]
      ; [ "match_s_overlap"
        ; (match M.registered.s_overlap with
           | M.All_s_holdings -> "all_s_holdings"
           | M.Own_holding -> "own_holding")
        ]
      ; [ "match_shadow_anchor"
        ; (match M.registered.shadow_anchor with
           | M.Anchor_check -> "check"
           | M.Anchor_trigger -> "trigger")
        ]
      ; [ "match_policy_cooldown"
        ; (match M.registered.policy_cooldown with
           | M.All_sign -> "all_sign"
           | M.Buy_only -> "buy_only")
        ]
      ]
      @ List.map (fun (bn, bt) -> [ "documented"; bn; bt ]) o.documented
      @ List.map
          (fun (k : H.trade_key) -> [ "reuse"; k.kcoin; ic k.kevent_ms; ic k.ktid ])
          o.reuse
    in
    let calendar_rows =
      List.map (fun d -> [ "candidate"; iso_date d ]) (List.sort compare o.candidates)
      @ List.map (fun d -> [ "fill_day"; iso_date d ]) fill_days
      @ List.map (fun d -> [ "book_day"; iso_date d ]) book_days
      @ List.map
          (fun d ->
             [ "session"
             ; iso_date d
             ; (match A.era_of_date d with
                | Some e -> era_name e
                | None -> "none")
             ; ic (A.week_of_date d)
             ])
          inv.dates
    in
    let event_rows =
      List.map
        (fun (s : R.signal) ->
           let tr = s.trace in
           let c f =
             match tr.check with
             | Some ch -> f ch
             | None -> "none"
           in
           [ "signal"
           ; ic s.cid
           ; iso_date s.date
           ; ic s.shock.decision_ms
           ; ic tr.u
           ; ic tr.sign
           ; fc tr.flow_usd
           ; fc tr.ratio
           ; fc tr.opp_prior_usd
           ; ic tr.e_b0
           ; c (fun ch -> ic ch.d)
           ; c (fun ch -> ic ch.e_b1)
           ; c (fun ch -> fc ch.opp_now_usd)
           ; c (fun ch -> fc ch.imbalance)
           ])
        rep.signals
      @
      match admit with
      | None -> []
      | Some ar ->
        List.map
          (fun (ad : A.admission) ->
             [ "admitted"
             ; ic ad.conf.cid
             ; iso_date ad.session
             ; A.block_name ad.block
             ; ic ad.offset_ms
             ])
          ar.admitted
    in
    let policy_rows name pr tallies =
      List.map
        (fun (day, (t : M.grid_tally)) ->
           [ name ^ "_grid"
           ; iso_date day
           ; ic t.evaluated
           ; ic t.no_momentum
           ; ic t.no_vol
           ; ic t.below_rule
           ; ic t.qualifying_up
           ; ic t.qualifying_down
           ; ic t.unbinned
           ])
        tallies
      @
      match pr with
      | None -> []
      | Some (ar : A.report) ->
        List.map
          (fun (ad : A.admission) ->
             [ name ^ "_admitted"
             ; ic ad.conf.decision_ms
             ; iso_date ad.session
             ; A.block_name ad.block
             ])
          ar.admitted
    in
    let tallies f =
      List.filter_map
        (fun s ->
           match f s with
           | Some t -> Some (s.day, t)
           | None -> None)
        sessions
    in
    let policies_rows =
      policy_rows "b0" b0_policy (tallies (fun s -> s.b0_tally))
      @ policy_rows "b1" b1_policy (tallies (fun s -> s.b1_tally))
    in
    let comparison_row sid name (c : M.comparison) =
      let f = c.funnel in
      let funnel =
        [ ic f.in_cell
        ; ic f.in_bin
        ; ic f.unused
        ; ic f.non_overlapping
        ; ic f.within_calipers
        ]
      in
      match c.pairing with
      | M.Matched m ->
        [ "match"
        ; ic sid
        ; name
        ; "matched"
        ; ic m.cid
        ; ic m.ctime
        ; side_name m.side
        ; fc m.dist
        ]
        @ funnel
      | M.Unmatched u ->
        [ "match"; ic sid; name; "unmatched"; M.unmatched_name u ] @ funnel
    in
    let matches_rows =
      (match shadow with
       | None -> []
       | Some (kept, _) ->
         List.map
           (fun ((s : M.structural), l) ->
              [ "shadow"
              ; ic s.sid
              ; ic s.u
              ; ic s.d
              ; sign_name s.ssign
              ; (match l with
                 | M.Depleted -> "S"
                 | M.Replenished -> "R")
              ])
           kept)
      @ List.concat_map
          (fun (r : M.s_result) ->
             [ comparison_row r.s.sid "b0" r.b0
             ; comparison_row r.s.sid "b1" r.b1
             ; comparison_row r.s.sid "r" r.r
             ])
          results
    in
    let witness_counts =
      match witness with
      | Ok w -> count_by W.discrepancy_name w.discrepancies
      | Error _ -> []
    in
    let exclusion_rows =
      List.map (fun (d, why) -> [ "candidate_dropped"; iso_date d; why ]) inv.dropped
      @ List.map (fun (r, n) -> [ "witness_rejected_line"; r; ic n ]) rejected
      @ List.map (fun (r, n) -> [ "witness_discrepancy"; r; ic n ]) witness_counts
      @ (match rep.validity with
         | Ok () -> []
         | Error l -> List.map (fun i -> [ "replay_issue"; R.issue_name i ]) l)
      @ [ [ "never_known"; ic rep.never_known ]
        ; [ "cross_midnight"; ic rep.cross_midnight ]
        ]
      @ (match admit with
         | None -> []
         | Some ar ->
           List.map
             (fun ((c : A.confirmation), r) -> [ "refused"; ic c.cid; A.refusal_name r ])
             ar.refused)
      @
      match shadow with
      | None -> []
      | Some (_, dropped) ->
        List.map
          (fun ((s : M.structural), why) ->
             [ "shadow_dropped"; ic s.sid; ic s.u; M.shadow_drop_name why ])
          dropped
    in
    let design_rows =
      List.map
        (fun (e : S.event) ->
           [ "event"
           ; ic e.eid
           ; iso_date e.date
           ; ic (A.week_of_date e.date)
           ; (match A.era_of_date e.date with
              | Some x -> era_name x
              | None -> "none")
           ; string_of_bool e.b0
           ; string_of_bool e.b1
           ; string_of_bool e.r
           ])
        events
      @ (match measurement with
         | None -> []
         | Some m ->
           [ [ "slow_measurement"
             ; ic m.accepted_triggers
             ; ic m.timely_fresh
             ; ic m.admitted
             ; ic m.admitted_j
             ]
           ])
      @
      match support with
      | None -> []
      | Some sr ->
        List.map
          (fun (e : S.endpoint_support) ->
             [ "endpoint"
             ; S.endpoint_name e.endpoint
             ; ic e.n
             ; ic e.dates
             ; ic e.weeks
             ; ic e.slow_dates
             ])
          sr.endpoints
    in
    (* What the target join needs, frozen with the run: control vectors, placebo pools,
       sell admissions, design diagnostics and the source stage itself. *)
    let sells =
      Option.bind universe (fun u ->
        Result.to_option (Ibit_design.admit_sells u (R.confirmations rep)))
    in
    let design_rows =
      design_rows
      @ Ibit_design.rows
          pool
          ~holds:(List.rev_map (fun h -> hold_name h, hold_detail h) !holds)
          ~sells
          (List.filter_map (fun s -> s.design) sessions)
    in
    let manifest =
      match
        Mf.make
          o.code
          !inputs
          Mf.
            [ Config, config_rows
            ; Calendar, calendar_rows
            ; Events, event_rows
            ; Policies, policies_rows
            ; Matches, matches_rows
            ; Exclusions, exclusion_rows
            ; Design, design_rows
            ]
      with
      | Ok m -> Some m
      | Error l ->
        hold (Manifest_error (List.map Mf.error_name l));
        None
    in
    let holds = List.rev !holds in
    let stage = if holds = [] then Ready_for_target_join else Hold holds in
    (* ---- Report ---- *)
    let witness_json =
      match witness with
      | Error e -> `Assoc [ "error", jstr (W.error_name e) ]
      | Ok w ->
        `Assoc
          [ "legs", jint w.legs
          ; "matches", jint (List.length w.matches)
          ; "buys", jint w.buys
          ; "sells", jint w.sells
          ; "dates", jint (List.length w.dates)
          ; "fast", jint w.fast
          ; "slow", jint w.slow
          ; "explained_retransmissions", jint w.explained_retransmissions
          ; "other_actions", jcounts w.other_actions
          ; "tid_reuse", jint (List.length w.tid_reuse)
          ; "order_pairs_across_blocks", jint w.order_pairs_across_blocks
          ; "discrepancies", jcounts witness_counts
          ; ( "verdict"
            , jstr
                (match w.verdict with
                 | W.Pass -> "pass"
                 | W.Hold _ -> "hold") )
          ]
    in
    let expiries p =
      let e = R.expiries p rep in
      `Assoc
        [ "stale_check", jint e.stale_check
        ; "expired", jint e.expired
        ; "conflict_dropped", jint e.conflict_dropped
        ; "day_reset_open", jint e.day_reset_open
        ; "day_reset_closed", jint e.day_reset_closed
        ]
    in
    let t = rep.tally in
    let replay_json =
      `Assoc
        [ "days", jint (List.length rep.days)
        ; "signals", jint (List.length rep.signals)
        ; "never_known", jint rep.never_known
        ; "cross_midnight", jint rep.cross_midnight
        ; "max_buffered", jint rep.max_buffered
        ; ( "ingest"
          , `Assoc
              [ "lines", jint t.lines
              ; "records", jint t.records
              ; "embargoed", jint t.embargoed
              ; "malformed", jint t.malformed
              ; "ignored", jint t.ignored
              ; "dup_tid", jint t.dup_tid
              ; "conflicts", jint (List.length t.conflicts)
              ] )
        ; ( "validity"
          , match rep.validity with
            | Ok () -> `List []
            | Error l -> `List (List.map (fun i -> jstr (R.issue_name i)) l) )
        ; "expiries_registered", expiries R.Registered
        ; "expiries_shadow", expiries R.Shadow
        ]
    in
    let admissions_json =
      match admit with
      | None -> `Null
      | Some ar ->
        `Assoc
          [ "confirmations", jint ar.confirmations
          ; "buys_in_mask", jint ar.buys_in_mask
          ; "admitted", jint (List.length ar.admitted)
          ; "removed_by_cap", jint ar.removed_by_cap
          ; "zero_event_sessions", jint ar.zero_event_sessions
          ; "overlaps", jint (List.length ar.overlaps)
          ; ( "refusals"
            , jcounts (List.map (fun (r, n) -> A.refusal_name r, n) ar.refusal_counts) )
          ]
    in
    let counts_json (c : M.counts) =
      `Assoc
        [ "matched", jint c.matched
        ; "earlier", jint c.earlier
        ; "later", jint c.later
        ; ( "unmatched"
          , jcounts (List.map (fun (u, n) -> M.unmatched_name u, n) c.unmatched) )
        ]
    in
    let sum_counts f =
      let all =
        List.filter_map
          (fun s ->
             match s.matched with
             | Some mr -> Some (f mr)
             | None -> None)
          sessions
      in
      let add (a : M.counts) (b : M.counts) =
        { M.matched = a.matched + b.matched
        ; earlier = a.earlier + b.earlier
        ; later = a.later + b.later
        ; unmatched =
            List.map
              (fun (u, n) ->
                 u, n + Option.value ~default:0 (List.assoc_opt u b.unmatched))
              a.unmatched
        }
      in
      match all with
      | [] -> `Null
      | x :: rest -> counts_json (List.fold_left add x rest)
    in
    let policy_json = function
      | None -> `Null
      | Some (ar : A.report) ->
        `Assoc
          [ "points", jint ar.confirmations
          ; "admitted", jint (List.length ar.admitted)
          ; "removed_by_cap", jint ar.removed_by_cap
          ]
    in
    let report =
      `Assoc
        [ "schema", jstr "mm-ibit-handoff/1"
        ; "complete", `Bool true
        ; ( "stage"
          , jstr
              (match stage with
               | Ready_for_target_join -> "ready_for_target_join"
               | Hold _ -> "hold") )
        ; ( "holds"
          , `List
              (List.map
                 (fun h ->
                    `Assoc [ "kind", jstr (hold_name h); "detail", jstr (hold_detail h) ])
                 holds) )
        ; ( "options"
          , `Assoc
              [ "coin", jstr o.coin
              ; "lag_ms", jint o.lag_ms
              ; "documented", jint (List.length o.documented)
              ; "reuse", jint (List.length o.reuse)
              ; "candidates", jint (List.length o.candidates)
              ; "license", jstr o.license
              ; "rev", jstr o.code.rev
              ; "target", jstr o.code.target
              ] )
        ; ( "files"
          , `Assoc
              [ ( "fills"
                , jint
                    (List.length
                       (List.filter (fun (f : R.file) -> f.kind = R.Fills) files)) )
              ; ( "books"
                , jint
                    (List.length
                       (List.filter (fun (f : R.file) -> f.kind = R.Books) files)) )
              ; "bytes", jint !total_bytes
              ] )
        ; ( "inventory"
          , `Assoc
              [ "fill_days", jint (List.length fill_days)
              ; "book_days", jint (List.length book_days)
              ; "sessions", jint (List.length inv.dates)
              ; "fast", jint inv.fast
              ; "slow", jint inv.slow
              ; "weeks", jint inv.weeks
              ; "registered", `Bool (Result.is_ok registered)
              ; ( "dropped"
                , `List
                    (List.map
                       (fun (d, why) ->
                          `Assoc [ "date", jstr (iso_date d); "reason", jstr why ])
                       inv.dropped) )
              ] )
        ; "witness_rejected_lines", jcounts rejected
        ; "witness", witness_json
        ; "replay", replay_json
        ; "admissions", admissions_json
        ; ( "slow_quality"
          , match measurement with
            | None -> `Null
            | Some m ->
              `Assoc
                [ "accepted_triggers", jint m.accepted_triggers
                ; "timely_fresh", jint m.timely_fresh
                ; "admitted", jint m.admitted
                ; "admitted_j", jint m.admitted_j
                ] )
        ; ( "shadow"
          , match shadow with
            | None -> `Null
            | Some (kept, dropped) ->
              `Assoc
                [ ( "retained_s"
                  , jint (List.length (List.filter (fun (_, l) -> l = M.Depleted) kept)) )
                ; ( "retained_r"
                  , jint
                      (List.length (List.filter (fun (_, l) -> l = M.Replenished) kept)) )
                ; ( "dropped"
                  , jcounts (count_by (fun (_, w) -> M.shadow_drop_name w) dropped) )
                ; "disagreement", jint shadow_diff
                ] )
        ; ( "matching"
          , `Assoc
              [ "sessions", jint (List.length sessions)
              ; "s_events", jint (List.length results)
              ; "b0", sum_counts (fun mr -> mr.b0_counts)
              ; "b1", sum_counts (fun mr -> mr.b1_counts)
              ; "r", sum_counts (fun mr -> mr.r_counts)
              ] )
        ; "policies", `Assoc [ "b0", policy_json b0_policy; "b1", policy_json b1_policy ]
        ; ( "support"
          , match support with
            | None -> `Null
            | Some sr ->
              `Assoc
                [ ( "verdict"
                  , jstr
                      (match sr.verdict with
                       | S.Support_adequate -> "support_adequate"
                       | S.Hold _ -> "hold") )
                ; ( "holds"
                  , match sr.verdict with
                    | S.Support_adequate -> `List []
                    | S.Hold l -> `List (List.map (fun h -> jstr (S.hold_name h)) l) )
                ; ( "endpoints"
                  , `List
                      (List.map
                         (fun (e : S.endpoint_support) ->
                            `Assoc
                              [ "endpoint", jstr (S.endpoint_name e.endpoint)
                              ; "n", jint e.n
                              ; "dates", jint e.dates
                              ; "weeks", jint e.weeks
                              ; "slow_dates", jint e.slow_dates
                              ])
                         sr.endpoints) )
                ] )
        ; ( "manifest"
          , match manifest with
            | None -> `Null
            | Some m ->
              `Assoc
                [ "digest", jstr (Mf.digest m)
                ; ( "sections"
                  , `Assoc
                      (List.map
                         (fun (k, d) -> Mf.kind_name k, jstr d)
                         (Mf.section_digests m)) )
                ] )
        ]
    in
    Ok { stage; manifest; report }
  with
  | Stop e -> Error e
;;

module Mk = Ibit_market
module Hd = Ibit_handoff
module Mf = Ibit_manifest
module F = Ibit_freeze_report
module J = Ibit_judge
module V = Ibit_verdict
module Qf = Ibit_quote_file
module Q_ = Ibit_quotes
module S = Ibit_sip
module H = Hl_flow_shock
module R = Ibit_replay
module Ar = Ibit_archive
module Sp = Ibit_spill
module P = Ibit_pretarget
module T = Ibit_pretarget_fixture

type archive =
  | Clean
  | Sparse
  | Faulty of Mk.fault

type target =
  | Events of string
  | Responses of
      { world : string
      ; documented : bool
      }

type expected =
  | Pass
  | Kill
  | Inconclusive
  | Hold_after_target
  | Hold_before_target

type case =
  { name : string
  ; about : string
  ; archive : archive
  ; target : target
  ; rights_resolved : bool
  ; edit_after_freeze : bool
  ; expected : expected
  }

let expected_name = function
  | Pass -> "ARCHIVE PASS"
  | Kill -> "ARCHIVE KILL"
  | Inconclusive -> "INCONCLUSIVE HOLD"
  | Hold_after_target -> "HOLD"
  | Hold_before_target -> "HOLD before any target request"
;;

(* ---- Cases ---- *)

let base =
  { name = ""
  ; about = ""
  ; archive = Clean
  ; target = Events "positive"
  ; rights_resolved = true
  ; edit_after_freeze = false
  ; expected = Pass
  }
;;

let fault_day = H.days_of_civil 2026 6 10
let file kind = { R.kind; date = fault_day; hour = 15 }
let world name about expected = { base with name; about; target = Events name; expected }

let faulty name about fault =
  { base with name; about; archive = Faulty fault; expected = Hold_before_target }
;;

let cases =
  [ { base with
      name = "positive"
    ; about = "+45 bp after buying that leaves the ask thin; quotes from documented pages"
    ; target = Responses { world = "positive"; documented = true }
    }
  ; world "null" "metaorders say nothing about later IBIT prices" Kill
  ; world "generic" "the same move whether or not the ask refills" Kill
  ; world "wrong_sign" "selling lifts IBIT more than buying does" Kill
  ; world "weak" "a move near the costs: right sign, wide bounds" Inconclusive
  ; world "delayed" "every quote available 3 s late" Hold_after_target
  ; world "outages" "six 5-minute quote outages a session" Hold_after_target
  ; world "halts" "two 5-minute trading halts a session" Hold_after_target
  ; { base with
      name = "undocumented_provider"
    ; about = "the positive world's pages with none of the provider's gaps documented"
    ; target = Responses { world = "positive"; documented = false }
    ; expected = Hold_after_target
    }
  ; { base with
      name = "rights_unresolved"
    ; about = "nobody has attested the target data's rights"
    ; rights_resolved = false
    ; expected = Hold_before_target
    }
  ; { base with
      name = "edited_after_freeze"
    ; about = "one admitted event removed from the frozen manifest"
    ; edit_after_freeze = true
    ; expected = Hold_before_target
    }
  ; { base with
      name = "sparse"
    ; about = "three metaorders a session instead of twenty"
    ; archive = Sparse
    ; expected = Hold_before_target
    }
  ; faulty
      "missing_hour"
      "one book hour of one session absent"
      (Mk.Missing_file (file R.Books))
  ; faulty
      "swapped_sides"
      "both legs' side inverted on one date"
      (Mk.Swapped_sides fault_day)
  ; faulty
      "protected_fill"
      "one fill dated at the protected window's start"
      (Mk.Protected_fill (file R.Fills))
  ; faulty
      "conflicting_copy"
      "one trade recorded twice with different sizes"
      (Mk.Conflicting_copy (file R.Fills))
  ; faulty "truncated_line" "one fill line cut in half" (Mk.Truncated_line (file R.Fills))
  ]
;;

(* ---- Source stage ---- *)

type source =
  { manifest : string
  ; digest : string
  ; handoff : Yojson.Safe.t
  ; provenance : Yojson.Safe.t
  ; ready : bool
  ; seconds : float
  }

let timed f =
  let t = Unix.gettimeofday () in
  let v = f () in
  v, Unix.gettimeofday () -. t
;;

(* The archive as the exchange stores it: hour objects compressed one by one inside split
   tars, read back in place with the bounded witness. *)
let through_tars ~dir options (src : Hd.source) =
  let tars =
    Ibit_archive_synth.write
      ~part_bytes:(64 * 1024 * 1024)
      ~dir
      ~coin:"BTC"
      ~hours:src.files
      src.read
  in
  let spool = Filename.concat dir "spool" in
  let drop () = List.iter (List.iter Sys.remove) tars in
  match Ar.open_tars ~coin:"BTC" tars with
  | Error r ->
    drop ();
    Error (Ibit_source.refusal_name r)
  | Ok a ->
    Sys.mkdir spool 0o700;
    Fun.protect
      ~finally:(fun () ->
        Ar.close a;
        drop ();
        Array.iter (fun n -> Sys.remove (Filename.concat spool n)) (Sys.readdir spool);
        Sys.rmdir spool)
      (fun () ->
         let store = Sp.Store.create spool in
         let witness_mode =
           Hd.Bounded { store; spill = Sp.default_run; fan_in = Sp.default_fan_in }
         in
         Hd.run_source ~plan:{ Hd.plain with witness_mode } options (Ar.source a)
         |> Result.map_error Hd.error_name)
;;

let source ?fast_gap_s ?tar_dir archive =
  let sized (p : Mk.params) =
    match fast_gap_s with
    | None -> p
    | Some g -> { p with book_gap_fast_s = g }
  in
  let src =
    match archive with
    | Clean -> Mk.archive (sized Mk.default)
    | Sparse -> Mk.archive (sized Mk.sparse)
    | Faulty f -> Mk.with_fault f (Mk.archive (sized Mk.default))
  in
  let options =
    { Hd.coin = "BTC"
    ; lag_ms = 0
    ; documented = []
    ; reuse = []
    ; candidates = Mk.candidates
    ; code = { Mf.rev = String.make 40 '0'; target = ".#mmpods"; dirty = false }
    ; license = "synthetic-market"
    }
  in
  let r, seconds =
    timed (fun () ->
      match tar_dir with
      | None -> Result.map_error Hd.error_name (Hd.run options src)
      | Some dir -> through_tars ~dir options src)
  in
  match r with
  | Error e -> Error e
  | Ok { manifest = None; stage; _ } ->
    Error
      ("no manifest: "
       ^
       match stage with
       | Hd.Hold l -> String.concat ", " (List.map Hd.hold_name l)
       | Hd.Ready_for_target_join -> "ready")
  | Ok { manifest = Some m; stage; report; provenance } ->
    Ok
      { manifest = Mf.render m
      ; digest = Mf.digest m
      ; handoff = report
      ; provenance
      ; ready = stage = Hd.Ready_for_target_join
      ; seconds
      }
;;

(* ---- A world as provider responses ---- *)

let hex c = String.make 64 c

(* The configuration sealed into every case's pre-target record. *)
let config = Result.get_ok (S.parse_config T.config)
let ns ms = ms * 1_000_000

let price p =
  let m = Ibit_cost.micros p in
  Printf.sprintf "%d.%06d" (m / 1_000_000) (m mod 1_000_000)
;;

let pages events =
  let row (e : Q_.event) (q : Q_.quote) =
    Printf.sprintf
      {|{"t":"%s","ax":"V","ap":%s,"as":%d,"bx":"W","bp":%s,"bs":%d,"c":["R"],"z":"C"}|}
      (S.rfc3339_of_ns (ns e.event_ms))
      (price q.ask)
      (Option.value ~default:0 q.ask_size)
      (price q.bid)
      (Option.value ~default:0 q.bid_size)
  in
  let rows =
    List.filter_map
      (fun (e : Q_.event) ->
         match e.kind with
         | Q_.Quote q -> Some (row e q)
         | _ -> None)
      events
  in
  let limit = config.wire.page_limit in
  let rec split i = function
    | [] -> []
    | l ->
      let here = List.filteri (fun i _ -> i < limit) l
      and rest = List.filteri (fun i _ -> i >= limit) l in
      let next = if rest = [] then "null" else Printf.sprintf {|"page%d"|} (i + 1) in
      Printf.sprintf
        {|{"rows":[%s],"sym":"IBIT","more":%s}|}
        (String.concat "," here)
        next
      :: split (i + 1) rest
  in
  split 0 rows
;;

(* What the quote schema does not carry, as invented documents would state it. *)
let supplement (w : S.window) events =
  let evidence = { S.doc = "synthetic document"; sha256 = hex 'e' } in
  let doc value = { S.evidence; value } in
  let covering list = doc { S.from_ns = w.start_ns; to_ns = w.end_ns; list } in
  let at = Hashtbl.create 65536
  and avail = Hashtbl.create 65536 in
  List.iter
    (fun (e : Q_.event) ->
       match e.kind with
       | Q_.Quote _ ->
         Hashtbl.replace at e.seq (ns e.event_ms);
         Hashtbl.replace avail (ns e.event_ms) (Option.map ns e.avail_ms)
       | _ -> ())
    events;
  let halts =
    List.filter_map
      (fun (e : Q_.event) ->
         let status status =
           Some { S.at_ns = ns e.event_ms; avail_ns = Option.map ns e.avail_ms; status }
         in
         match e.kind with
         | Q_.Halt -> status S.Halted
         | Q_.Resume -> status S.Resumed
         | _ -> None)
      events
  and corrections =
    List.filter_map
      (fun (e : Q_.event) ->
         match e.kind with
         | Q_.Correction { target; replacement } ->
           Some
             { S.target_ns = Hashtbl.find at target
             ; at_ns = ns e.event_ms
             ; avail_ns = Option.map ns e.avail_ms
             ; replacement
             }
         | _ -> None)
      events
  in
  { S.nbbo = Some evidence
  ; time_semantics = Some evidence
  ; tie_order = Some evidence
  ; absent_side = Some evidence
  ; conditions = Some (doc [ ("C", "R"), S.Firm ])
  ; availability = Some (doc (fun t -> Option.join (Hashtbl.find_opt avail t)))
  ; halts = Some (covering halts)
  ; corrections = Some (covering corrections)
  }
;;

(* One session through the adapter, as a fetch that finished a month after it. *)
let through_adapter ~documented day events =
  let ( let* ) = Result.bind in
  let w = S.regular_session day in
  let* plan = Result.map_error (String.concat ", ") (S.plan config [ w ]) in
  let request = List.hd (S.requests plan) in
  let t0 = (w.end_ns / 1_000_000) + (30 * 86_400_000) in
  let attempts =
    List.mapi
      (fun page body ->
         { S.request_id = request.id
         ; page
         ; attempt = 1
         ; sent_ms = t0 + (page * 1_000)
         ; done_ms = t0 + (page * 1_000) + 5
         ; outcome = (fun () -> S.Fetch.Response { status = 200; body })
         })
      (pages events)
  in
  let got = ref None in
  let sup = if documented then supplement w events else S.nothing_documented in
  let* _ =
    S.replay plan sup (List.to_seq attempts) ~on_session:(fun s -> got := Some s)
  in
  match !got with
  | None -> Error "no session"
  | Some (s : S.session) ->
    if s.holds = []
    then Ok s.events
    else
      Error
        ("quote adapter HOLD: "
         ^ String.concat ", " (List.map (fun (h : S.hold) -> S.hold_name h.kind) s.holds)
        )
;;

(* ---- Judging ---- *)

type outcome =
  { case : case
  ; verdict : string
  ; targets_requested : bool
  ; sessions_requested : int
  ; matches : bool
  ; decided_by : (string * string) list
  ; clearance : (string, string list) result
  ; freeze : Yojson.Safe.t option
  ; judge : Yojson.Safe.t
  ; seconds : float
  }

(* Drop the first admitted S event's row, as an edit of the file would. *)
let drop_event text =
  let dropped = ref false in
  String.split_on_char '\n' text
  |> List.filter (fun l ->
    if (not !dropped) && String.starts_with ~prefix:"> admitted\t" l
    then (
      dropped := true;
      false)
    else true)
  |> List.map (fun l ->
    match String.split_on_char ' ' l with
    | [ "section"; "events"; n ] ->
      Printf.sprintf "section events %d" (int_of_string n - 1)
    | _ -> l)
  |> String.concat "\n"
;;

(* The gate in front of every later command, on the same files: the record is sealed from
   the source run as it was, then cleared against the files as they are now. The approval is
   synthetic and says so. *)
let clearance (src : source) case text =
  let ( let* ) = Result.bind in
  let json j = Yojson.Safe.pretty_to_string j ^ "\n" in
  let files =
    { P.manifest = src.manifest
    ; report = json src.handoff
    ; source = json src.provenance
    ; config = T.config
    }
  in
  let* sealed = P.make files ~additions:[] in
  let approval =
    T.approval
      ~change:[ "rights_resolved", Some (`Bool case.rights_resolved) ]
      (P.identity sealed)
  in
  P.clear { files with manifest = text } ~record:(P.render sealed) ~approval
  |> Result.map P.identity_of
;;

let judge ?reps ?domains (src : source) case =
  let text = if case.edit_after_freeze then drop_event src.manifest else src.manifest in
  let clearance = clearance src case text in
  let m =
    match Mf.parse text with
    | Ok m -> m
    | Error e -> failwith ("manifest does not read back: " ^ e)
  in
  let requested = ref 0 in
  let find name = List.find (fun (w : Mk.world) -> w.name = name) Mk.worlds in
  let quotes day =
    incr requested;
    match case.target with
    | Events name -> Ok (Qf.of_events (Mk.quotes Mk.default (find name) ~day))
    | Responses { world; documented } ->
      Mk.quotes Mk.default (find world) ~day
      |> through_adapter ~documented day
      |> Result.map Qf.of_events
  in
  let r, seconds =
    timed (fun () ->
      J.run
        ?reps
        ?domains
        { J.rights_resolved = case.rights_resolved; additions = [] }
        ~frozen_digest:src.digest
        m
        ~quotes)
  in
  let decided_by =
    match r.decision.verdict with
    | V.Hold l | V.Archive_kill l | V.Inconclusive_hold l ->
      List.map (fun (f : V.finding) -> f.name, f.detail) l
    | V.Archive_pass -> []
  in
  let matches =
    Result.is_ok clearance = (case.expected <> Hold_before_target)
    &&
    match case.expected, r.decision.verdict with
    | Pass, V.Archive_pass | Kill, V.Archive_kill _ | Inconclusive, V.Inconclusive_hold _
      -> r.targets_requested
    | Hold_after_target, V.Hold _ -> r.targets_requested && !requested > 0
    | Hold_before_target, V.Hold _ -> (not r.targets_requested) && !requested = 0
    | _ -> false
  in
  { case
  ; verdict = V.verdict_name r.decision.verdict
  ; targets_requested = r.targets_requested
  ; sessions_requested = !requested
  ; matches
  ; decided_by
  ; clearance
  ; freeze =
      (match F.make m ~report:src.handoff with
       | Ok t -> Some t.json
       | Error _ -> None)
  ; judge = r.report
  ; seconds
  }
;;

let outcome_json o =
  `Assoc
    [ "case", `String o.case.name
    ; "about", `String o.case.about
    ; "expected", `String (expected_name o.case.expected)
    ; "verdict", `String o.verdict
    ; "matches", `Bool o.matches
    ; "targets_requested", `Bool o.targets_requested
    ; "sessions_requested", `Int o.sessions_requested
    ; ( "decided_by"
      , `List
          (List.map
             (fun (n, d) -> `Assoc [ "name", `String n; "detail", `String d ])
             o.decided_by) )
    ; ( "clearance"
      , match o.clearance with
        | Ok id -> `Assoc [ "pretarget_sha256", `String id ]
        | Error l -> `Assoc [ "refused", `List (List.map (fun s -> `String s) l) ] )
    ; "seconds", `Float o.seconds
    ; "judge", o.judge
    ]
;;

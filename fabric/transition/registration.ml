(* Pod D plumbing probe. Constructed signals and answers, no model calls. *)
open Ledger

let get = function
  | Ok x -> x
  | Error e -> failwith (error_to_string e)
;;

let time text =
  match Time.of_iso text with
  | Ok t -> t
  | Error e -> failwith e
;;

let cutoff = time "2020-03-02T12:00:00Z"
let deadline = time "2020-03-02T12:05:00Z"
let release = time "2020-03-02T12:30:00Z"
let prior = 100
let target = "synthetic-index:2020-02:first-release>100"

type document =
  { received : Time.t
  ; raw : string
  }

let register ledger ~now ~arm docs =
  if Time.compare !now deadline >= 0 then failwith "registration closed";
  let eligible = List.filter (fun d -> Time.compare d.received cutoff <= 0) docs in
  let choice =
    match arm, eligible with
    | "baseline", [] -> Some (0.5, [])
    | "reading", [] -> None
    | "reading", [ d ] ->
      let citation =
        `Assoc
          [ "sha256", `String (sha256_hex d.raw)
          ; "received", `String (Time.to_iso d.received)
          ; "license", `String "synthetic"
          ]
      in
      Some ((if int_of_string d.raw > prior then 0.75 else 0.25), [ citation ])
    | _ -> failwith "unexpected packet"
  in
  Option.map
    (fun (prob_estimate, rationale_citations) ->
       let f =
         forecast
           ~forecast_id:arm
           ~pod_id:arm
           ~entity_id:"synthetic-index"
           ~target_event:target
           ~horizon_end:release
           ~prob_estimate
           ~rationale_citations
           ()
       in
       let entry = get (submit_forecast ledger f) in
       if Time.compare (time entry.submitted_at) deadline >= 0 then failwith "late entry";
       entry)
    choice
;;

let run path =
  let now = ref cutoff in
  let ledger = get (open_ledger (Simulation (fun () -> !now)) path) in
  let late = { received = deadline; raw = "90" } in
  let early = { received = cutoff; raw = "102" } in
  let submit = register ledger ~now in
  if submit ~arm:"reading" [ late ] <> None || get (count_forecasts ledger) <> 0
  then failwith "late-only packet must abstain";
  let baseline = Option.get (submit ~arm:"baseline" []) in
  let reading = Option.get (submit ~arm:"reading" [ late; early ]) in
  if (not (get (verify_chain ledger))) || (get (score_summary ledger)).resolved_count <> 0
  then failwith "invalid registration";
  now := time "2020-03-02T12:31:00Z";
  let evidence =
    {|{"target":"synthetic-index:2020-02:first-release>100","vintage":1,"value":101}|}
  in
  let digest = sha256_hex evidence in
  let archive = [ digest, evidence ] in
  let settle (entry : entry) =
    let raw = List.assoc digest archive in
    let open Yojson.Safe.Util in
    let obs = Yojson.Safe.from_string raw in
    if
      sha256_hex raw <> digest
      || to_string (member "target" obs) <> entry.target_event
      || to_int (member "vintage" obs) <> 1
    then failwith "wrong settlement evidence";
    let outcome = Bool.to_int (to_int (member "value" obs) > prior) in
    get
      (resolve_forecast
         ledger
         ~forecast_id:entry.forecast_id
         ~outcome
         ~evidence_hash:digest)
  in
  List.iter settle [ baseline; reading ];
  let db = Sqlite3.db_open ~mode:`READONLY path in
  Fun.protect
    ~finally:(fun () -> ignore (Sqlite3.db_close db))
    (fun () ->
       let lookup row =
         let key = Option.get row.(0) in
         if sha256_hex (List.assoc key archive) <> key
         then failwith "evidence hash mismatch"
       in
       Sqlite3.Rc.check
         (Sqlite3.exec_no_headers db ~cb:lookup "SELECT evidence_hash FROM resolutions"));
  let brier pod_id = (get (score_summary ~pod_id ledger)).mean_brier in
  if
    brier "baseline" <> Some 0.25
    || brier "reading" <> Some 0.0625
    || (get (score_summary ledger)).resolved_count <> 2
  then failwith "unexpected scores";
  Printf.printf "Synthetic Pod D: 2 on time, 1 late-only abstention, 2 resolved.\n";
  Printf.printf "Brier: baseline 0.25, reading 0.0625. Evidence SHA-256: %s\n" digest
;;

let () =
  let dir = Filename.temp_dir "registration" "" in
  Fun.protect
    ~finally:(fun () ->
      Array.iter (fun file -> Sys.remove (Filename.concat dir file)) (Sys.readdir dir);
      Sys.rmdir dir)
    (fun () -> run (Filename.concat dir "simulation.db"))
;;

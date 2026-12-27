(* Test support: one synthetic freeze taken through the commands in this process, with
   every file they read recorded. Pages come from {!Repair_quotes}, so every quote is as
   old at its mark as the caller asks. *)

open Repair_kit
module Fx = Ibit_design_fixture
module T = Ibit_pretarget_fixture
module Mf = Ibit_manifest
module RQ = Repair_quotes
module S = Ibit_sip

let sha = S.sha256

type t =
  { root : string
  ; freeze : string
  ; approval : string
  ; normalized : string
  ; audit : string
  ; pages : string
  ; events : string
  ; log : string
  ; supplement : string
  ; planned : string
  ; verdict : string
  }

let make () =
  let root = temp () in
  let dir n =
    Sys.mkdir (root // n) 0o700;
    root // n
  in
  { root
  ; freeze = dir "freeze"
  ; approval = root // "approval.json"
  ; normalized = dir "normalized"
  ; audit = root // "audit.json"
  ; pages = dir "pages"
  ; events = dir "events"
  ; log = root // "log.jsonl"
  ; supplement = root // "supplement.json"
  ; planned = dir "planned"
  ; verdict = root // "verdict.json"
  }
;;

(* ---- Commands ---- *)

let seen = ref []

let counted p =
  seen := p :: !seen;
  read p
;;

(* Exit code, and what was read of the log, the supplement, the pages and the quotes. *)
let watch t f =
  seen := [];
  let code = f () in
  ( code
  , List.filter
      (fun p ->
         List.exists
           (fun d -> String.starts_with ~prefix:d p)
           [ t.log; t.supplement; t.pages; t.events ])
      !seen )
;;

let sip t args =
  watch t (fun () -> Ibit_sip_cli.run ~read:counted (Array.of_list ("ibit_sip" :: args)))
;;

let gate t = [ "--freeze"; t.freeze; "--approval"; t.approval ]
let plan t = sip t (("plan" :: gate t) @ [ "--out"; t.planned ])

let responses ?out t =
  gate t
  @ [ "--log"
    ; t.log
    ; "--pages"
    ; t.pages
    ; "--out"
    ; Option.value ~default:t.normalized out
    ; "--rev"
    ; String.make 40 'a'
    ; "--target"
    ; ".#mmpods"
    ; "--license"
    ; "synthetic"
    ; "--supplement"
    ; t.supplement
    ]
;;

let normalize ?out t = sip t ("normalize" :: responses ?out t)

let export t =
  sip t (("export" :: responses t) @ [ "--audit"; t.audit; "--events"; t.events ])
;;

let judge t =
  watch t (fun () ->
    Ibit_judge_cli.run
      ~read:counted
      (Array.of_list
         (("ibit_judge" :: gate t)
          @ [ "--normalized"
            ; t.normalized
            ; "--audit"
            ; t.audit
            ; "--quotes"
            ; t.events
            ; "--out"
            ; t.verdict
            ; "--reps"
            ; "9"
            ; "--domains"
            ; "1"
            ])))
;;

let commands =
  [ "plan", plan; "normalize", normalize ?out:None; "export", export; "judge", judge ]
;;

(* ---- Files ---- *)

let put dir (f : Ibit_pretarget.files) =
  write (dir // "manifest.txt") f.manifest;
  write (dir // "report.json") f.report;
  write (dir // "source.json") f.source;
  write (dir // "config.json") f.config
;;

let source_run m = { (T.files m) with config = RQ.config_text }

let seal ?(costs = [ "--no-additions" ]) files ~out =
  let dir = temp () in
  put dir files;
  Ibit_freeze_cli.run
    (Array.of_list
       ([ "ibit_freeze_report"; "--out"; out ]
        @ List.concat_map
            (fun k ->
               [ "--" ^ k; (dir // if k = "manifest" then k ^ ".txt" else k ^ ".json") ])
            [ "manifest"; "report"; "source"; "config" ]
        @ costs))
;;

let identity t = sha (read (t.freeze // "pretarget.json"))

(* Before the first request of {!Repair_quotes.log}. *)
let approval ?(change = []) id =
  T.approval ~change:(("approved_at", Some (`String "2026-11-30T00:00:00Z")) :: change) id
;;

let sign ?change t =
  write
    t.audit
    (T.audit
       ?change
       ~identity:(identity t)
       ~report:(read (t.normalized // "report.json"))
       ~provenance:(read (t.normalized // "provenance.txt"))
       ())
;;

let frozen (m : Mf.t) =
  match Ibit_freeze_report.make m ~report:(T.report m) with
  | Ok f -> f.frozen
  | Error l -> failwith (String.concat "; " l)
;;

(* Pages for every session, each quote [age_ns day mark] old at its mark. *)
let respond t m ~age_ns =
  let f = frozen m in
  let quotes = List.map (fun day -> RQ.quotes f ~age_ns:(age_ns day) day) Fx.sessions in
  List.iteri
    (fun i ts -> write (t.pages // Printf.sprintf "p%d.json" i) (RQ.page ts))
    quotes;
  write t.log (RQ.log (RQ.request_ids (read (t.planned // "requests.jsonl"))));
  write t.supplement (RQ.supplement (List.concat quotes))
;;

(* ---- Reading the verdict ---- *)

let field t keys = at (Yojson.Safe.from_string (read t.verdict)) keys

(* Done legs in all coverage cells of the judge's report, and how many were due. *)
let coverage m ~age_ns =
  let t = make () in
  let ok name (code, _) =
    if code <> 0 then failwith (Printf.sprintf "%s: exit %d" name code)
  in
  ok "freeze" (seal (source_run m) ~out:t.freeze, []);
  write t.approval (approval (identity t));
  ok "plan" (plan t);
  respond t m ~age_ns;
  ok "normalize" (normalize t);
  sign t;
  ok "export" (export t);
  let _ = judge t in
  if field t [ "target"; "sessions_refused" ] <> `Int 0
  then failwith "a session was refused";
  Yojson.Safe.Util.(
    to_list (field t [ "coverage" ])
    |> List.map (fun c ->
      let i k = to_int (member k c) in
      ( (to_string (member "strategy" c), i "latency_ms")
      , (i "eligible_pairs", i "executed_pairs") )))
;;

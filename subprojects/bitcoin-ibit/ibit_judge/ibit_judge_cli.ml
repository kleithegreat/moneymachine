(* The ibit_judge command; contract in ibit_judge_cli.mli. *)

module J = Ibit_judge
module P = Ibit_pretarget
module A = Ibit_blind_audit
module V = Ibit_verdict

let usage =
  "ibit_judge --freeze DIR --approval FILE --normalized DIR --audit FILE --quotes DIR \
   --out FILE [--clock receipt|exchange-proxy] [--reps 9999] [--domains N]"
;;

exception Stop of int

let fail code msg =
  prerr_endline ("ibit_judge: " ^ msg);
  raise (Stop code)
;;

let own = Ibit_outputs.own_json "mm-ibit-judge/1"

let write ~freeze ~held path fields =
  let dir = Filename.dirname path
  and file = Filename.basename path, Ibit_outputs.json fields in
  match Ibit_outputs.publish ~freeze:(Some freeze) ~dir held [ file ] with
  | Ok () -> ()
  | Error l -> fail 1 (String.concat "\n" l)
  | exception Sys_error e -> fail 1 e
;;

let show (l : V.finding list) =
  List.iter
    (fun (f : V.finding) ->
       Printf.printf "  %s %s: %s\n" (V.outcome_name f.outcome) f.name f.detail)
    l
;;

(* Stopped before any quote file: the freeze, the approval or the signature does not hold. *)
let refused ~freeze ~held ~out l =
  let jstr s = `String s in
  write
    ~freeze
    ~held
    out
    [ "schema", jstr "mm-ibit-judge/1"
    ; "verdict", jstr "HOLD"
    ; "targets_requested", `Bool false
    ; "refused", `List (List.map jstr l)
    ];
  print_endline "HOLD\n  targets not requested";
  List.iter (fun e -> print_endline ("  " ^ e)) l;
  raise (Stop 3)
;;

let command ~read argv =
  let freeze = ref ""
  and approval = ref ""
  and normalized = ref ""
  and audit = ref ""
  and quotes = ref ""
  and out = ref ""
  and clock = ref Ibit_quotes.Receipt_causal
  and reps = ref None
  and domains = ref None in
  let spec =
    [ "--freeze", Arg.Set_string freeze, "DIR written by ibit_freeze_report"
    ; "--approval", Arg.Set_string approval, "FILE a person's approval of pretarget.json"
    ; ( "--normalized"
      , Arg.Set_string normalized
      , "DIR with ibit_sip normalize's report.json and provenance.txt" )
    ; "--audit", Arg.Set_string audit, "FILE a person's signature on those two files"
    ; "--quotes", Arg.Set_string quotes, "DIR written by ibit_sip export"
    ; "--out", Arg.Set_string out, "FILE for the mm-ibit-judge/1 report"
    ; ( "--clock"
      , Arg.Symbol
          ( [ "receipt"; "exchange-proxy" ]
          , fun s -> if s <> "receipt" then clock := Ibit_quotes.Exchange_time_proxy )
      , " availability clock (default receipt; the proxy can only HOLD)" )
    ; "--reps", Arg.Int (fun n -> reps := Some n), "N replications (default 9999)"
    ; "--domains", Arg.Int (fun n -> domains := Some n), "N parallel domains"
    ]
  in
  (try
     Arg.parse_argv
       ~current:(ref 0)
       argv
       spec
       (fun a -> fail 2 ("unexpected argument " ^ a))
       usage
   with
   | Arg.Bad m -> fail 2 m
   | Arg.Help m ->
     print_string m;
     raise (Stop 0));
  List.iter
    (fun (n, v) -> if !v = "" then fail 2 ("missing " ^ n ^ "\n" ^ usage))
    [ "--freeze", freeze
    ; "--approval", approval
    ; "--normalized", normalized
    ; "--audit", audit
    ; "--quotes", quotes
    ; "--out", out
    ];
  if Option.fold ~none:false ~some:(fun n -> n < 1) !reps then fail 2 "--reps below 1";
  let held =
    match
      Ibit_outputs.survey
        ~freeze:(Some !freeze)
        ~dir:(Filename.dirname !out)
        [ Filename.basename !out, own ]
    with
    | Ok held -> held
    | Error l -> fail 2 (String.concat "\n" l)
  in
  let refused l = refused ~freeze:!freeze ~held ~out:!out l in
  let cleared =
    match P.load ~read ~dir:!freeze ~approval:!approval with
    | Ok c -> c
    | Error l -> refused l
  in
  let signed =
    let get p =
      match read p with
      | s -> s
      | exception Sys_error e -> refused [ "cannot read " ^ e ]
    in
    let inside n = get (Filename.concat !normalized n) in
    let report = inside "report.json" in
    let provenance = inside "provenance.txt" in
    match A.verify cleared ~audit:(get !audit) ~report ~provenance with
    | Ok s -> s
    | Error l -> refused l
  in
  let day d =
    A.day signed d ~read:(fun () ->
      read (Filename.concat !quotes (Ibit_quote_file.file_name d)))
  in
  let r =
    J.run
      ?reps:!reps
      ?domains:!domains
      ~clock:!clock
      { J.rights_resolved = true; additions = P.additions cleared }
      ~frozen_digest:(P.manifest_digest cleared)
      (P.manifest cleared)
      ~quotes:day
  in
  let identity =
    [ "pretarget_sha256", P.identity_of cleared
    ; "approval_sha256", (P.approval cleared).sha256
    ; "provenance_sha256", A.provenance_sha256 signed
    ; "audit_sha256", A.audit_sha256 signed
    ]
  in
  write
    ~freeze:!freeze
    ~held
    !out
    (Yojson.Safe.Util.to_assoc r.report @ List.map (fun (k, v) -> k, `String v) identity);
  print_endline (V.verdict_name r.decision.verdict);
  if not r.targets_requested then print_endline "  targets not requested";
  match r.decision.verdict with
  | V.Archive_pass -> 0
  | V.Hold l ->
    show l;
    3
  | V.Archive_kill l ->
    show l;
    4
  | V.Inconclusive_hold l ->
    show l;
    5
;;

let default_read path = In_channel.with_open_bin path In_channel.input_all

let run ?(read = default_read) argv =
  match command ~read argv with
  | code -> code
  | exception Stop code -> code
;;

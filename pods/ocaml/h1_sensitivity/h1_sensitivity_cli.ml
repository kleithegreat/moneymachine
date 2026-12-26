module P = Ibit_pretarget
module A = Ibit_blind_audit
module O = Ibit_outputs

let usage =
  "h1_sensitivity --freeze DIR --approval FILE --normalized DIR --audit FILE --quotes \
   DIR --judge FILE --out DIR"
;;

exception Stop of int

let fail code l =
  List.iter (fun m -> prerr_endline ("h1_sensitivity: " ^ m)) l;
  raise (Stop code)
;;

let command ~read argv =
  let arg name doc = name, ref "", doc in
  let freeze = arg "--freeze" "DIR written by ibit_freeze_report"
  and approval = arg "--approval" "FILE a person's approval of pretarget.json"
  and normalized = arg "--normalized" "DIR written by ibit_sip normalize"
  and audit = arg "--audit" "FILE a person's signature on its two files"
  and quotes = arg "--quotes" "DIR written by ibit_sip export"
  and judge = arg "--judge" "FILE written by ibit_judge"
  and out = arg "--out" "DIR for sensitivity.json and sensitivity.md" in
  let all = [ freeze; approval; normalized; audit; quotes; judge; out ] in
  (try
     Arg.parse_argv
       ~current:(ref 0)
       argv
       (List.map (fun (n, r, d) -> n, Arg.Set_string r, d) all)
       (fun a -> fail 2 [ "unexpected argument " ^ a ])
       usage
   with
   | Arg.Bad m -> fail 2 [ m ]
   | Arg.Help m ->
     print_string m;
     raise (Stop 0));
  List.iter (fun (n, r, _) -> if !r = "" then fail 2 [ "missing " ^ n; usage ]) all;
  let value (_, r, _) = !r in
  let get p =
    match read p with
    | s -> s
    | exception Sys_error e -> fail 3 [ "cannot read " ^ e ]
  in
  let dir = value out
  and freeze = value freeze in
  let held =
    match
      O.survey
        ~freeze:(Some freeze)
        ~dir
        [ "sensitivity.json", O.own_json "mm-h1-sensitivity/1"
        ; "sensitivity.md", O.own_markdown
        ]
    with
    | Ok h -> h
    | Error l -> fail 2 l
  in
  let ok = function
    | Ok x -> x
    | Error l -> fail 3 l
  in
  let cleared = ok (P.load ~read ~dir:freeze ~approval:(value approval)) in
  let inside n = get (Filename.concat (value normalized) n) in
  let report = inside "report.json" in
  let provenance = inside "provenance.txt" in
  let signed = ok (A.verify cleared ~audit:(get (value audit)) ~report ~provenance) in
  let text = get (value judge) in
  if not (O.own_json "mm-ibit-judge/1" text)
  then fail 3 [ "not a whole, unedited report of ibit_judge" ];
  let j = Yojson.Safe.from_string text in
  (* The judge writes which sealed record, approval and audit it ran under. *)
  List.iter
    (fun (k, v) ->
       if Yojson.Safe.Util.member k j <> `String v
       then fail 3 [ "the judge ran under another " ^ k ])
    [ "pretarget_sha256", P.identity_of cleared
    ; "approval_sha256", (P.approval cleared).sha256
    ; "provenance_sha256", A.provenance_sha256 signed
    ; "audit_sha256", A.audit_sha256 signed
    ];
  let study =
    H1_frozen.read
      (P.manifest cleared)
      ~judge:j
      ~additions:(P.additions cleared)
      ~quotes:(fun d ->
        A.day signed d ~read:(fun () ->
          read (Filename.concat (value quotes) (Ibit_quote_file.file_name d))))
  in
  let fields = H1_report.fields ~judge:j ~judge_sha256:(Ibit_sip.sha256 text) study in
  (match
     O.publish
       ~freeze:(Some freeze)
       ~dir
       held
       [ "sensitivity.json", O.json fields
       ; "sensitivity.md", O.markdown (H1_report.markdown fields)
       ]
   with
   | Ok () -> ()
   | Error l -> fail 1 l
   | exception Sys_error e -> fail 1 [ e ]);
  match study with
  | Ok _ -> 0
  | Error l ->
    List.iter prerr_endline l;
    3
;;

let default_read path = In_channel.with_open_bin path In_channel.input_all

let run ?(read = default_read) argv =
  match command ~read argv with
  | code -> code
  | exception Stop code -> code
;;

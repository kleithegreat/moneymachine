module S = Ibit_sip
module F = Ibit_freeze_report
module J = Ibit_judge
module Mf = Ibit_manifest
module Q_ = Ibit_quotes

let ( let* ) = Result.bind

type files =
  { manifest : string
  ; report : string
  ; source : string
  ; config : string
  }

type t =
  { text : string
  ; m : Mf.t
  ; days : int list
  ; requests : S.plan
  ; extra : Ibit_cost.addition list
  }

let render t = t.text
let identity t = S.sha256 t.text
let jstr s = `String s
let jint n = `Int n

let json what text =
  match Yojson.Safe.from_string text with
  | j -> Ok j
  | exception Yojson.Json_error _ -> Error [ what ^ " is not JSON" ]
;;

let rec at keys j =
  match keys, j with
  | [], _ -> j
  | k :: tl, `Assoc l -> at tl (Option.value ~default:`Null (List.assoc_opt k l))
  | _ -> `Null
;;

(* [source.json] is the manifest's own companion: its hours are the manifest's inputs. *)
let source_faults m j =
  let hours =
    match at [ "hours" ] j with
    | `List l ->
      List.map
        (fun h ->
           at [ "path" ] h, at [ "logical"; "sha256" ] h, at [ "logical"; "bytes" ] h)
        l
    | _ -> []
  in
  let inputs =
    List.map
      (fun (i : Mf.input) -> jstr i.path, jstr i.sha256, jint i.bytes)
      (Mf.inputs m)
  in
  let digest =
    List.filter_map
      (function
        | [ "witness_match_digest"; d ] -> Some (jstr d)
        | _ -> None)
      (Mf.rows m Mf.Exclusions)
  in
  let need ok what = if ok then [] else [ "source.json: " ^ what ] in
  need (at [ "schema" ] j = jstr "mm-ibit-source/1") "not mm-ibit-source/1"
  @ need (at [ "manifest" ] j = jstr (Mf.digest m)) "names another manifest"
  @ need (List.sort compare hours = inputs) "its hours are not the manifest's inputs"
  @ need ([ at [ "witness"; "match_digest" ] j ] = digest) "its witness is another one"
;;

let addition_faults l =
  let labels = List.map (fun (a : Ibit_cost.addition) -> String.trim a.label) l in
  let bad (a : Ibit_cost.addition) =
    match Q.classify a.bp with
    | Q.ZERO | Q.NZERO -> Q.sign a.bp < 0
    | Q.INF | Q.MINF | Q.UNDEF -> true
  in
  (if List.mem "" labels then [ "an extra cost without a label" ] else [])
  @ (if List.length (List.sort_uniq compare labels) < List.length l
     then [ "an extra cost given twice" ]
     else [])
  @ if List.exists bad l then [ "an extra cost that is negative or not finite" ] else []
;;

let costs_json additions =
  `Assoc
    [ "slippage_bps", jstr (Q.to_string Ibit_cost.slippage_bp)
    ; "regulatory_bps", jstr (Q.to_string Ibit_cost.regulatory_bp)
    ; ( "additions"
      , `List
          (List.map
             (fun (a : Ibit_cost.addition) ->
                `Assoc [ "label", jstr a.label; "bps", jstr (Q.to_string a.bp) ])
             additions) )
    ]
;;

(* The manifest covers only part of what these two files say, so nothing in them is used
   unless each still ends with the hash of its whole text. *)
let edited files =
  let whole name schema text =
    if Ibit_outputs.own_json schema text
    then []
    else [ name ^ ": not a whole, unedited output of ibit_handoff (output_sha256)" ]
  in
  whole "report.json" "mm-ibit-handoff/1" files.report
  @ whole "source.json" "mm-ibit-source/1" files.source
;;

let make files ~additions =
  let* () = if edited files = [] then Ok () else Error (edited files) in
  let* m =
    Result.map_error (fun e -> [ "manifest.txt: " ^ e ]) (Mf.parse files.manifest)
  in
  let* report = json "report.json" files.report in
  let* source = json "source.json" files.source in
  let* freeze = F.make m ~report in
  let faults = freeze.blocking @ source_faults m source @ addition_faults additions in
  let* () = if faults = [] then Ok () else Error faults in
  let* config =
    Result.map_error (fun e -> [ "config.json: " ^ e ]) (S.parse_config files.config)
  in
  let days = freeze.frozen.sessions in
  let* requests = S.plan config (List.map S.regular_session days) in
  let lines l = S.sha256 (String.concat "" (List.map (fun s -> s ^ "\n") l)) in
  let rs = S.requests requests in
  let row tag =
    List.concat_map
      (function
        | t :: cells when t = tag -> cells
        | _ -> [])
      (Mf.rows m Mf.Exclusions)
  in
  let ints l = `List (List.map jint l) in
  let record =
    `Assoc
      [ "schema", jstr "mm-ibit-pretarget/1"
      ; "manifest_digest", jstr (Mf.digest m)
      ; "manifest_sha256", jstr (S.sha256 files.manifest)
      ; "report_sha256", jstr (S.sha256 files.report)
      ; "source_sha256", jstr (S.sha256 files.source)
      ; "config_sha256", jstr (S.sha256 files.config)
      ; "code", `Assoc [ "rev", jstr (Mf.code m).rev; "target", jstr (Mf.code m).target ]
      ; "witness", at [ "witness" ] report
      ; "replay", jstr (String.concat "," (row "replay"))
      ; ( "gates"
        , `List
            (List.map
               (fun (g : F.gate) ->
                  `Assoc
                    [ "name", jstr g.name
                    ; "measured", jstr g.measured
                    ; "required", jstr g.required
                    ])
               freeze.gates) )
      ; ( "sessions"
        , `Assoc
            [ "count", jint (List.length days)
            ; ( "sha256"
              , jstr
                  (lines (List.map (fun (r : S.request) -> S.date_name r.window.date) rs))
              )
            ] )
      ; ( "requests"
        , `Assoc
            [ "count", jint (List.length rs)
            ; "sha256", jstr (lines (List.map (fun (r : S.request) -> r.id) rs))
            ] )
      ; "costs", costs_json additions
      ; ( "labels"
        , `Assoc
            [ "clock", jstr (Q_.clock_name Q_.Receipt_causal)
            ; "max_quote_age_ms", jint Q_.quote_stale_ms
            ; "settle_ms", jint Q_.settle_ms
            ; "shares", jint Q_.order_shares
            ; "latencies_ms", ints Q_.latency_ladder_ms
            ; "horizons_ms", ints Q_.horizons_ms
            ] )
      ; "pool_step_ms", jint freeze.frozen.pool_options.step_ms
      ]
  in
  Ok
    { text = Yojson.Safe.pretty_to_string ~std:true record ^ "\n"
    ; m
    ; days
    ; requests
    ; extra = additions
    }
;;

(* ---- Approval ---- *)

type approval =
  { approved_by : string
  ; approved_at_ns : int
  ; rights_reference : string
  ; sha256 : string
  }

let parse_approval ~identity text =
  let* r =
    Ibit_signed_record.parse
      ~what:"approval.json"
      ~schema:"mm-ibit-approval/1"
      ~hashes:[ "pretarget_sha256", identity ]
      ~decision:"approved"
      ~by:"approved_by"
      ~at:"approved_at"
      ~texts:[ "rights_reference" ]
      ~flags:[ "rights_resolved" ]
      text
  in
  Ok
    { approved_by = r.by
    ; approved_at_ns = r.at_ns
    ; rights_reference = List.assoc "rights_reference" r.texts
    ; sha256 = S.sha256 text
    }
;;

(* ---- Clearance ---- *)

type cleared =
  { t : t
  ; approved : approval
  }

(* The only part of the record that is a choice made at the freeze rather than a function
   of the files. *)
let recorded_additions j =
  match at [ "costs"; "additions" ] j with
  | `List l ->
    List.fold_right
      (fun a acc ->
         let* acc = acc in
         match a with
         | `Assoc [ ("label", `String label); ("bps", `String bp) ] ->
           (match Q.of_string bp with
            | bp -> Ok ({ Ibit_cost.label; bp } :: acc)
            | exception _ -> Error [ "pretarget.json: bad extra cost" ])
         | _ -> Error [ "pretarget.json: bad extra cost" ])
      l
      (Ok [])
  | _ -> Error [ "pretarget.json: no cost choices" ]
;;

let clear files ~record ~approval =
  let* j = json "pretarget.json" record in
  let* additions = recorded_additions j in
  let* t = make files ~additions in
  let* () =
    if t.text = record
    then Ok ()
    else (
      let now = Yojson.Safe.from_string t.text in
      let keys = function
        | `Assoc l -> List.map fst l
        | _ -> []
      in
      let differ =
        List.filter
          (fun k -> at [ k ] now <> at [ k ] j)
          (List.sort_uniq compare (keys now @ keys j))
      in
      Error
        [ ("pretarget.json is not the record of these files: "
           ^ if differ = [] then "spelling" else String.concat ", " differ)
        ])
  in
  let* approved = parse_approval ~identity:(identity t) approval in
  (* The judge's own gate, on the same manifest. *)
  match
    J.pre_target
      { J.rights_resolved = true; additions }
      ~frozen_digest:(Mf.digest t.m)
      t.m
  with
  | Ok _ -> Ok { t; approved }
  | Error l ->
    Error (List.map (fun (f : Ibit_verdict.finding) -> f.name ^ ": " ^ f.detail) l)
;;

let identity_of c = identity c.t
let approval c = c.approved
let manifest c = c.t.m
let manifest_digest c = Mf.digest c.t.m
let sessions c = c.t.days
let plan c = c.t.requests
let additions c = c.t.extra

(* ---- Files ---- *)

let record_name = Ibit_outputs.seal
let sources = [ "manifest.txt"; "report.json"; "source.json"; "config.json" ]
let file_names = sources @ [ record_name ]

let load ~read ~dir ~approval =
  let get path =
    match read path with
    | s -> Ok s
    | exception Sys_error e -> Error e
  in
  let all = List.map get (List.map (Filename.concat dir) file_names @ [ approval ]) in
  match all with
  | [ Ok manifest; Ok report; Ok source; Ok config; Ok record; Ok approval ] ->
    clear { manifest; report; source; config } ~record ~approval
  | l ->
    Error
      (List.filter_map
         (function
           | Ok _ -> None
           | Error e -> Some ("cannot read " ^ e))
         l)
;;

module S = Ibit_sip
module P = Ibit_pretarget

let ( let* ) = Result.bind

type signed =
  { audit : string
  ; text : string
  ; sessions : (string * S.recorded_session) list
  }

let verify cleared ~audit ~report ~provenance =
  let* _ =
    Ibit_signed_record.parse
      ~what:"audit.json"
      ~schema:"mm-ibit-blind-audit/1"
      ~hashes:
        [ "pretarget_sha256", P.identity_of cleared
        ; "report_sha256", S.sha256 report
        ; "provenance_sha256", S.sha256 provenance
        ]
      ~decision:"passed"
      ~by:"signed_by"
      ~at:"signed_at"
      ~texts:[]
      ~flags:[]
      audit
  in
  let* r =
    Result.map_error (fun e -> [ "provenance.txt: " ^ e ]) (S.read_provenance provenance)
  in
  let need ok what = if ok then [] else [ "provenance.txt: " ^ what ] in
  let planned =
    List.map
      (fun (q : S.request) -> S.date_name q.window.date)
      (S.requests (P.plan cleared))
  in
  let named =
    match Yojson.Safe.from_string report with
    | `Assoc l -> List.assoc_opt "provenance_sha256" l
    | _ | (exception Yojson.Json_error _) -> None
  in
  match
    need (r.r_pretarget = P.identity_of cleared) "made for another pre-target record"
    @ need (r.r_approval = (P.approval cleared).sha256) "made under another approval"
    @ need (r.r_manifest = P.manifest_digest cleared) "names another manifest"
    @ need (List.map fst r.r_sessions = planned) "covers other sessions"
    @ (if named = Some (`String (S.sha256 provenance))
       then []
       else [ "report.json: names another provenance" ])
    @
    if Ibit_outputs.own_json "mm-ibit-sip-report/1" report
    then []
    else [ "report.json: not a whole, unedited report of ibit_sip normalize" ]
  with
  | [] -> Ok { audit = S.sha256 audit; text = provenance; sessions = r.r_sessions }
  | l -> Error l
;;

let audit_sha256 s = s.audit
let provenance_sha256 s = S.sha256 s.text
let provenance s = s.text

let day s d ~read =
  match List.assoc_opt (S.date_name d) s.sessions with
  | None -> Error "session not in the signed provenance"
  | Some S.On_hold -> Error "session held by the quote adapter"
  | Some (S.Ready want) ->
    (match read () with
     | exception Sys_error _ -> Error "no quote file"
     | bytes when S.sha256 bytes <> want ->
       Error "quote file is not the one the signed provenance records"
     | bytes -> Ibit_quote_file.of_bytes bytes)
;;

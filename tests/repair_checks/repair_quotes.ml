(* Test support: an invented provider's saved pages for every quote the judge needs, each
   at an exact age. The marks are recomputed here from the frozen design. *)

open Repair_kit
module D = Ibit_design
module A = Ibit_admit
module Q = Ibit_quotes
module S = Ibit_sip

let hex c = String.make 64 c

let config_text =
  Printf.sprintf
    {|{"doc_sha256":"%s","endpoint":"https://quotes.example.invalid/v0/IBIT/tape",
"symbol_param":null,"sort_param":"ordering","sort_ascending":"up","limit_param":"rows_max",
"page_limit":10000,"token_param":"resume","quotes_key":"rows","symbol_key":"sym",
"next_token_key":"more","calls_per_minute":200,"backoff_ms":[1000],"max_pages":5}|}
    (hex 'd')
;;

(* Every instant (ms) at which some position is entered or left, by session. *)
let marks (f : D.frozen) =
  let ladder at =
    List.concat_map
      (fun lat -> [ at + lat; at + lat + Q.primary_horizon_ms ])
      Q.latency_ladder_ms
  in
  let once at =
    [ at + Q.primary_latency_ms; at + Q.primary_latency_ms + Q.primary_horizon_ms ]
  in
  let tbl = Hashtbl.create 200 in
  let add day ts =
    Hashtbl.replace tbl day (ts @ Option.value ~default:[] (Hashtbl.find_opt tbl day))
  in
  List.iter
    (fun (e : D.s_event) ->
       add e.session (ladder e.decision_ms);
       add
         e.session
         (List.filter_map
            (fun h ->
               let x = e.decision_ms + Q.primary_latency_ms + h in
               if x < A.session_close_ms e.session then Some x else None)
            Q.horizons_ms);
       List.iter
         (Option.iter (fun (c : D.control) -> add e.session (ladder c.time)))
         [ e.b0; e.b1; e.r ];
       List.iter (fun t -> add e.session (once t)) e.pool)
    f.s;
  List.iter (fun (a : D.admission) -> add a.a_session (ladder a.at_ms)) f.sells;
  List.iter
    (fun (a : D.admission) -> add a.a_session (once a.at_ms))
    (f.b0_policy @ f.b1_policy);
  fun day -> List.sort_uniq compare (Option.value ~default:[] (Hashtbl.find_opt tbl day))
;;

(* One quote for each mark (ms), [age_ns mark] old when it is read, unless a later mark's quote is
   nearer: then that one serves both. *)
let quotes f ~age_ns day =
  List.map (fun x -> (x * 1_000_000) - age_ns x) (marks f day) |> List.sort_uniq compare
;;

let row t =
  Printf.sprintf
    {|{"t":"%s","ax":"V","ap":50.01,"as":300,"bx":"W","bp":50.00,"bs":300,"c":["X"],"z":"C"}|}
    (S.rfc3339_of_ns t)
;;

let page ts =
  Printf.sprintf
    {|{"rows":[%s],"sym":"IBIT","more":null}|}
    (String.concat "," (List.map row ts))
;;

(* Everything documented; each quote available [late] ns after it is stamped. *)
let supplement ?(late = 1_000) ts =
  let e = Printf.sprintf {|"doc":"synthetic document","sha256":"%s"|} (hex 'e') in
  let span = {|"from":"2026-04-03T00:00:00Z","to":"2026-10-31T00:00:00Z"|} in
  Printf.sprintf
    {|{"nbbo":{%s},"time_semantics":{%s},"tie_order":null,"absent_side":null,
"conditions":{%s,"rows":[{"tape":"C","code":"X","meaning":"firm"}]},
"availability":{%s,"rows":[%s]},"halts":{%s,%s,"rows":[]},"corrections":{%s,%s,"rows":[]}}|}
    e
    e
    e
    e
    (String.concat
       ","
       (List.map
          (fun t ->
             Printf.sprintf
               {|["%s","%s"]|}
               (S.rfc3339_of_ns t)
               (S.rfc3339_of_ns (t + late)))
          ts))
    e
    span
    e
    span
;;

(* The log of one successful call a request, in order, long after every window. *)
let log requests =
  let from = date 2026 12 1 * day_ms in
  String.concat
    ""
    (List.mapi
       (fun i id ->
          let at = from + (i * 400) in
          Printf.sprintf
            {|{"request":"%s","page":0,"attempt":1,"sent_ms":%d,"done_ms":%d,"status":200,"body":"p%d.json"}|}
            id
            at
            (at + 5)
            i
          ^ "\n")
       requests)
;;

let request_ids text =
  String.split_on_char '\n' text
  |> List.filter (( <> ) "")
  |> List.map (fun l ->
    Yojson.Safe.(Util.to_string (Util.member "request" (from_string l))))
;;

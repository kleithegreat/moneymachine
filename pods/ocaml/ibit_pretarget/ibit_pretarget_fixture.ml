module Fx = Ibit_design_fixture
module Q_ = Ibit_quotes
module S = Ibit_sip
module Mf = Ibit_manifest

type world =
  { bp : [ `S | `B0 | `B1 | `R | `Sell ] -> float
  ; noise : float
  ; avail : int -> int option
  ; drop : int -> int -> bool
  }

let positive =
  { bp =
      (function
        | `S -> 40.
        | `B0 | `B1 | `R -> 8.
        | `Sell -> 0.)
  ; noise = 15.
  ; avail = (fun t -> Some (t + 200))
  ; drop = (fun _ _ -> false)
  }
;;

let px micros =
  Result.get_ok
    (Ibit_cost.price_of_string
       (Printf.sprintf "%d.%06d" (micros / 1_000_000) (micros mod 1_000_000)))
;;

let day_quotes w day =
  let ramps =
    List.concat_map
      (fun (k, ts) ->
         List.map
           (fun t ->
              let z = Float.sqrt 12. *. (Fx.unit (Printf.sprintf "z%d" t) -. 0.5) in
              t + 2_000, w.bp k +. (w.noise *. z))
           ts)
      [ `S, [ Fx.am_s day; Fx.pm_s day ]
      ; `B0, [ Fx.am_b0 day; Fx.pm_b0 day ]
      ; `B1, [ Fx.am_b1 day; Fx.pm_b1 day ]
      ; `R, [ Fx.am_r day; Fx.pm_r day ]
      ; `Sell, [ Fx.am_sell day; Fx.pm_sell day ]
      ]
  in
  let mid t =
    let l =
      List.fold_left
        (fun acc (from, g) ->
           acc +. (g *. Float.max 0. (Float.min 1. (float (t - from) /. 720_000.))))
        0.
        ramps
    in
    Float.to_int (Float.round (5e7 *. exp (l *. 1e-4)))
  in
  let first = Fx.et day 9 34 50 in
  List.init 11_550 (fun i -> first + (i * 2_000))
  |> List.filter (fun t -> not (w.drop day t))
  |> List.mapi (fun seq t ->
    let c = mid t in
    { Q_.seq
    ; event_ms = t
    ; avail_ms = w.avail t
    ; kind =
        Q_.Quote
          { bid = px (c - 5_000)
          ; ask = px (c + 5_000)
          ; bid_size = Some 500
          ; ask_size = Some 500
          ; executable = true
          }
    })
;;

(* Decisions fall on whole minutes or 7 s after one, pool points on a 10-minute step from
   9:35 or 12:40; a mark is that plus a latency and at most a horizon, in whole minutes. *)
let near_a_mark day t =
  let minute = (t - Fx.et day 9 30 0) / 60_000
  and into = (t - Fx.et day 9 30 0) mod 60_000 in
  let decision m = m mod 5 = 0 in
  into <= 12_000
  && (decision minute
      || List.exists (fun h -> decision (minute - (h / 60_000))) Q_.horizons_ms)
;;

(* ---- Files ---- *)

let jstr s = `String s

let digest_of m tag =
  List.find_map
    (function
      | [ t; d ] when t = tag -> Some d
      | _ -> None)
    (Mf.rows m Mf.Exclusions)
  |> Option.get
;;

let report ?(matches = 12_000) m =
  let holds =
    List.filter_map
      (function
        | "hold" :: _ -> Some ()
        | _ -> None)
      (Mf.rows m Mf.Exclusions)
  in
  `Assoc
    [ "schema", jstr "mm-ibit-handoff/1"
    ; "stage", jstr (if holds = [] then "ready_for_target_join" else "hold")
    ; "manifest", `Assoc [ "digest", jstr (Mf.digest m) ]
    ; ( "witness"
      , `Assoc
          [ "matches", `Int matches
          ; "dates", `Int 137
          ; "buys", `Int 6_000
          ; "sells", `Int 6_000
          ; "fast", `Int 5_000
          ; "slow", `Int 7_000
          ; "discrepancies", `Assoc []
          ; "explained_order_pairs", `Int 0
          ; "verdict", jstr "pass"
          ] )
    ; "replay", `Assoc [ "validity", `List [] ]
    ; "options", `Assoc [ "license", jstr "synthetic" ]
    ; "admissions", `Assoc [ "buys_in_mask", `Int 274 ]
    ]
;;

let json j = Ibit_outputs.json (Yojson.Safe.Util.to_assoc j)

let source m =
  json
  @@ `Assoc
       [ "schema", jstr "mm-ibit-source/1"
       ; "manifest", jstr (Mf.digest m)
       ; "witness", `Assoc [ "match_digest", jstr (digest_of m "witness_match_digest") ]
       ; ( "hours"
         , `List
             (List.map
                (fun (i : Mf.input) ->
                   `Assoc
                     [ "path", jstr i.path
                     ; ( "logical"
                       , `Assoc [ "sha256", jstr i.sha256; "bytes", `Int i.bytes ] )
                     ; ( "compressed"
                       , `Assoc [ "sha256", jstr (S.sha256 i.sha256); "bytes", `Int 1 ] )
                     ])
                (Mf.inputs m)) )
       ]
;;

let page_limit = 1_000

let config =
  Printf.sprintf
    {|{"doc_sha256":"%s","endpoint":"https://quotes.example.invalid/v0/IBIT/tape",
"symbol_param":null,"sort_param":"ordering","sort_ascending":"up","limit_param":"rows_max",
"page_limit":%d,"token_param":"resume","quotes_key":"rows","symbol_key":"sym",
"next_token_key":"more","calls_per_minute":200,"backoff_ms":[1000,4000],"max_pages":50}
|}
    (String.make 64 'd')
    page_limit
;;

let files ?matches m =
  { Ibit_pretarget.manifest = Mf.render m
  ; report = json (report ?matches m)
  ; source = source m
  ; config
  }
;;

(* ---- Signatures ---- *)

let signed ?(change = []) fields =
  let kept =
    List.filter_map
      (fun (k, v) ->
         match List.assoc_opt k change with
         | None -> Some (k, v)
         | Some v -> Option.map (fun v -> k, v) v)
      fields
  and added =
    List.filter_map
      (fun (k, v) ->
         if List.mem_assoc k fields then None else Option.map (fun v -> k, v) v)
      change
  in
  Yojson.Safe.pretty_to_string (`Assoc (kept @ added)) ^ "\n"
;;

let approval ?change identity =
  signed
    ?change
    [ "schema", jstr "mm-ibit-approval/1"
    ; "pretarget_sha256", jstr identity
    ; "decision", jstr "approved"
    ; "rights_resolved", `Bool true
    ; "rights_reference", jstr "SYNTHETIC TEST: invented quotes, no provider"
    ; "approved_by", jstr "SYNTHETIC TEST, not a person"
    ; "approved_at", jstr "2027-03-01T00:00:00Z"
    ]
;;

let audit ?change ~identity ~report ~provenance () =
  signed
    ?change
    [ "schema", jstr "mm-ibit-blind-audit/1"
    ; "pretarget_sha256", jstr identity
    ; "report_sha256", jstr (S.sha256 report)
    ; "provenance_sha256", jstr (S.sha256 provenance)
    ; "decision", jstr "passed"
    ; "signed_by", jstr "SYNTHETIC TEST, not a person"
    ; "signed_at", jstr "2027-03-03T00:00:00Z"
    ]
;;

(* ---- Responses ---- *)

let quote_ns ?(ns = Fun.const 0) t = (t * 1_000_000) + ns t

let pages ?ns events =
  let price p =
    let m = Ibit_cost.micros p in
    Printf.sprintf "%d.%06d" (m / 1_000_000) (m mod 1_000_000)
  in
  let rows =
    List.filter_map
      (fun (e : Q_.event) ->
         match e.kind with
         | Q_.Quote q ->
           Some
             (Printf.sprintf
                {|{"t":"%s","ax":"V","ap":%s,"as":%d,"bx":"W","bp":%s,"bs":%d,"c":["X"],"z":"C"}|}
                (S.rfc3339_of_ns (quote_ns ?ns e.event_ms))
                (price q.ask)
                (Option.value ~default:0 q.ask_size)
                (price q.bid)
                (Option.value ~default:0 q.bid_size))
         | _ -> None)
      events
  in
  let rec split n l =
    let here = List.filteri (fun i _ -> i < page_limit) l
    and rest = List.filteri (fun i _ -> i >= page_limit) l in
    let more = if rest = [] then "null" else Printf.sprintf {|"after%d"|} n in
    Printf.sprintf {|{"rows":[%s],"sym":"IBIT","more":%s}|} (String.concat "," here) more
    :: (if rest = [] then [] else split (n + 1) rest)
  in
  split 1 rows
;;

let supplement days =
  let e =
    Printf.sprintf {|"doc":"synthetic document","sha256":"%s"|} (String.make 64 'e')
  in
  let edge f pick =
    let l = List.map (fun (d, _) -> f (S.regular_session d)) days in
    S.rfc3339_of_ns (List.fold_left pick (List.hd l) l)
  in
  let span =
    Printf.sprintf
      {|"from":"%s","to":"%s"|}
      (edge (fun w -> w.S.start_ns) min)
      (edge (fun w -> w.S.end_ns) max)
  in
  let avail =
    List.concat_map
      (fun (_, events) ->
         List.map
           (fun (q : Q_.event) ->
              let at = S.rfc3339_of_ns (quote_ns q.event_ms)
              and known = S.rfc3339_of_ns (quote_ns (q.event_ms + 200)) in
              Printf.sprintf {|["%s","%s"]|} at known)
           events)
      days
  in
  Printf.sprintf
    {|{"nbbo":{%s},"time_semantics":{%s},"tie_order":null,"absent_side":null,
"conditions":{%s,"rows":[{"tape":"C","code":"X","meaning":"firm"}]},
"availability":{%s,"rows":[%s]},
"halts":{%s,%s,"rows":[]},"corrections":{%s,%s,"rows":[]}}
|}
    e
    e
    e
    e
    (String.concat "," avail)
    e
    span
    e
    span
;;

let log ~sent_ms ~body fetched =
  let sent = ref sent_ms in
  List.concat_map
    (fun ((r : S.request), pages) ->
       List.mapi
         (fun page text ->
            let name = Printf.sprintf "%s-%d.json" (S.date_name r.window.date) page in
            body name text;
            sent := !sent + 1_000;
            Printf.sprintf
              {|{"request":"%s","page":%d,"attempt":1,"sent_ms":%d,"done_ms":%d,"status":200,"body":"%s"}|}
              r.id
              page
              !sent
              (!sent + 5)
              name
            ^ "\n")
         pages)
    fetched
  |> String.concat ""
;;

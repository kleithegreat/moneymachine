(* Which version governs, the audit arithmetic and the refusals, on invented rows. *)

open Plan_terms
module L = Plan_ledger
open Support

let day s = Option.get (Plan_date.of_string s)
let at s = Option.get (Plan_date.instant_of_string (s ^ "T21:00:00Z"))

let doc ?(cls = "plan") ?(fields = []) ?eff doc_id accepted source =
  { L.doc_id
  ; issuer = "F"
  ; accepted = at accepted
  ; fields =
      [ "doc_class", cls; "source", source ]
      @ (match eff with
         | None -> []
         | Some e -> [ "effective_date", e ])
      @ fields
  }
;;

let dividend ?declared ?(known = "2020-01-02") ?decision ?nav record payment =
  { L.event_id = "e"
  ; issuer = "F"
  ; declared = Option.map day declared
  ; record = day record
  ; payment = day payment
  ; known_at = at known
  ; decision = at (Option.value decision ~default:payment)
  ; nav = Option.map (fun (s, d) -> s, at d) nav
  }
;;

let show (r : L.result) =
  match r.answer with
  | Abstain why -> "abstain:" ^ why
  | a -> L.answer_name a
;;

let check name docs v expected hindsight =
  let a = show (L.at_decision docs v)
  and h = show (L.in_hindsight docs v) in
  expect (Printf.sprintf "%s: %s (got %s)" name expected a) (a = expected);
  expect (Printf.sprintf "%s, in hindsight: %s (got %s)" name hindsight h) (h = hindsight)
;;

let () =
  let a = doc "a" "2019-01-10" ~eff:"2019-01-01" "market" in
  let b = doc "b" "2021-03-20" ~eff:"2021-04-01" "issue" in
  let v = dividend in
  check
    "an amendment leaves an older dividend alone"
    [ a; b ]
    (v "2020-06-10" "2020-06-30")
    "market"
    "market";
  check "and governs from its date" [ a; b ] (v "2021-04-05" "2021-04-30") "issue" "issue";
  check
    "boundary between record and payment"
    [ a; b ]
    (v "2021-03-25" "2021-04-15")
    "abstain:boundary"
    "abstain:boundary";
  let b' = { b with fields = ("applies_to", "payment") :: b.fields } in
  check
    "a stated basis settles the boundary"
    [ a; b' ]
    (v "2021-03-25" "2021-04-15")
    "issue"
    "issue";
  let late = doc "l" "2021-09-01" ~eff:"2021-04-01" "issue" in
  check
    "a version filed late is unknown at the decision"
    [ a; late ]
    (v "2021-04-05" "2021-04-30")
    "market"
    "issue";
  let c = doc "c" "2021-03-25" ~eff:"2021-04-01" "market" in
  check
    "two versions of one date"
    [ a; b; c ]
    (v "2021-04-05" "2021-04-30")
    "abstain:same_day"
    "abstain:same_day";
  let u = doc "u" "2020-03-01" "issue" in
  check
    "a later undated change"
    [ a; u ]
    (v "2020-06-10" "2020-06-30")
    "abstain:undated_change"
    "abstain:undated_change";
  check
    "an undated document before the governing one"
    [ doc "u" "2018-03-01" "issue"; a ]
    (v "2020-06-10" "2020-06-30")
    "market"
    "market";
  check
    "only undated"
    [ u ]
    (v "2020-06-10" "2020-06-30")
    "abstain:no_version"
    "abstain:no_version";
  let m = doc "m" "2020-02-01" ~cls:"amendment" ~eff:"2020-03-01" "abstain_silent" in
  let m' = { m with fields = ("other_terms", "unchanged") :: m.fields } in
  check
    "a silent amendment"
    [ a; m ]
    (v "2020-06-10" "2020-06-30")
    "abstain:amendment_silent"
    "abstain:amendment_silent";
  check
    "a silent amendment that keeps the rest"
    [ a; m' ]
    (v "2020-06-10" "2020-06-30")
    "market"
    "market";
  let r = doc "r" "2020-06-15" ~eff:"2020-01-01" "market_for_now" in
  check
    "a choice in use now, later dividend"
    [ r ]
    (v "2020-06-10" "2020-06-30")
    "abstain:revocable"
    "abstain:revocable";
  check
    "a choice in use now, dividend before the document"
    [ r ]
    (v "2020-05-10" "2020-05-30" ~decision:"2020-06-20")
    "market"
    "market";
  let t = doc "t" "2020-02-01" ~cls:"termination" ~eff:"2020-03-01" "abstain_silent" in
  check "ended" [ a; t ] (v "2020-06-10" "2020-06-30") "cash" "cash";
  let s =
    doc
      "s"
      "2019-01-10"
      ~eff:"2019-01-01"
      "switch"
      ~fields:[ "below_nav", "market"; "at_nav", "open"; "above_nav", "issue" ]
  in
  check
    "below NAV"
    [ s ]
    (v "2020-06-10" "2020-06-30" ~nav:(L.Below, "2020-06-29"))
    "market"
    "market";
  check
    "above NAV"
    [ s ]
    (v "2020-06-10" "2020-06-30" ~nav:(L.Above, "2020-06-29"))
    "issue"
    "issue";
  check
    "at NAV, left open"
    [ s ]
    (v "2020-06-10" "2020-06-30" ~nav:(L.At, "2020-06-29"))
    "abstain:side_open"
    "abstain:side_open";
  check
    "NAV published after the decision"
    [ s ]
    (v "2020-06-10" "2020-06-30" ~nav:(L.Below, "2020-07-01"))
    "abstain:nav_unknown"
    "market";
  check
    "dividend announced after the decision"
    [ a ]
    (v "2020-06-10" "2020-06-30" ~known:"2020-07-02")
    "abstain:dividend_unknown"
    "market";
  expect
    "undated descriptions on both sides"
    (L.bracketed
       [ doc "x" "2020-01-01" "switch"; doc "y" "2021-01-01" "switch" ]
       (v "2020-06-10" "2020-06-30")
     = Some "switch");
  expect
    "no bracket when they differ"
    (L.bracketed
       [ doc "x" "2020-01-01" "market"; doc "y" "2021-01-01" "switch" ]
       (v "2020-06-10" "2020-06-30")
     = None);
  (* Dates. *)
  let ok = ref true in
  for i = -20000 to 60000 do
    if Plan_date.of_string (Plan_date.to_string i) <> Some i then ok := false
  done;
  expect "dates round-trip" !ok;
  expect "no February 29, 2021" (Plan_date.of_string "2021-02-29" = None);
  (* Refusals, before any file is opened. *)
  let head = String.concat "\t" Plan_events.manifest_header ^ "\n" in
  let row at file =
    head ^ String.concat "\t" [ "d"; "F"; "N-CSR"; at; "?"; file ] ^ "\n"
  in
  raises "a filing in the protected window" (fun () ->
    Plan_events.manifest (row "2026-11-02T12:00:00Z" "f"));
  raises "a filing that is already November 1 in UTC+14" (fun () ->
    Plan_events.manifest (row "2026-10-31T10:00:00Z" "f"));
  expect
    "the last instant before it"
    (List.length (Plan_events.manifest (row "2026-10-31T09:59:59Z" "f")) = 1);
  raises "a path out of the directory" (fun () ->
    Plan_events.manifest (row "2020-01-01T00:00:00Z" "../f"));
  raises "a blank field" (fun () -> Plan_events.manifest (row "2020-01-01T00:00:00Z" ""));
  let d = tmp_dir () in
  List.iter
    (fun p -> Unix.mkdir (Filename.concat d p) 0o755)
    [ "data"; "data/holdout"; "embargo" ];
  raises "a holdout directory" (fun () ->
    Plan_events.safe_dir (Filename.concat d "data/holdout"));
  Unix.symlink (Filename.concat d "embargo") (Filename.concat d "link");
  raises "a link into an embargo tree" (fun () ->
    Plan_events.safe_dir (Filename.concat d "link"));
  (* Extraction output is checked against the file, and a changed file is refused. *)
  let text =
    "Dividend Reinvestment Plan. Dividends will be reinvested by the Plan Agent in the \
     open market. Each participant is enrolled automatically.\n"
  in
  write_file (Filename.concat d "f") text;
  let entries = Plan_events.manifest (row "2020-01-01T00:00:00Z" "f") in
  let fields = Plan_events.extract ~dir:d entries in
  expect "clauses verified" (Plan_events.verify ~dir:d entries fields >= 3);
  write_file (Filename.concat d "f") (text ^ " ");
  raises "a changed file" (fun () -> Plan_events.verify ~dir:d entries fields);
  (* Event rows: only purchases certain at the decision, dated by the last fact that made them so. *)
  let sw =
    { s with
      fields = ("window_days", "0..10b") :: ("participation_pct", "6 shares") :: s.fields
    }
  in
  let below = dividend "2020-06-10" "2020-06-30" ~nav:(L.Below, "2020-06-29") in
  let above = { below with event_id = "f"; nav = Some (L.Above, at "2020-06-29") } in
  let economics =
    String.concat "\t" Plan_events.economics_header
    ^ "\ne\tsponsor\tmuni\t0.01\t0.02\t36\t76\tyes\n"
  in
  let band low high = { Plan_events.low; high } in
  let rows =
    Plan_events.events
      ~docs:[ sw ]
      ~economics
      ~participation:(band 0.03 0.12)
      ~turnover:(band 0.003 0.01)
      ~synthetic:true
      [ below; above ]
    |> (fun (w : Plan_events.written) -> w.rows)
    |> String.split_on_char '\n'
    |> List.map (String.split_on_char '\t')
  in
  (match rows with
   | [ _; r; [ "" ] ] ->
     let f = List.nth r in
     expect "known when NAV was" (f 6 = "2020-06-29T21:00:00Z");
     (* 2% x 6% / 0.3% inside the hold. 1% x 6% / 1%, of which 80 minutes in 11 sessions fall inside. *)
     let low = 0.06 *. 80. /. 390. /. 11. in
     expect
       "largest and smallest size"
       (f 11 = "0.4" && Float.abs (float_of_string (f 10) -. low) < 1e-8)
   | _ -> expect "one event row" false);
  (* The desktop review's case: paid Monday 2025-07-14, buying from the second business day, so the
     hold that ends Tuesday morning holds none of it. *)
  let monday = dividend "2025-07-01" "2025-07-14" in
  let plan window =
    doc "w" "2025-01-10" ~eff:"2025-01-02" "market" ~fields:[ "window_days", window ]
  in
  let export window =
    Plan_events.events
      ~docs:[ plan window ]
      ~economics:
        (String.concat "\t" Plan_events.economics_header
         ^ "\ne\tsponsor\tmuni\t0.02\t0.02\t15\t31\tyes\n")
      ~participation:(band 0.03 0.12)
      ~turnover:(band 0.003 0.01)
      ~synthetic:true
      [ monday ]
  in
  let w = export "2b..25" in
  expect "buying after the exit writes no event" (w.written = 0 && w.after_exit = 1);
  expect
    "and still resolves to market"
    (show (L.at_decision [ plan "2b..25" ] monday) = "market");
  expect "from the next session it does" ((export "1b..25").written = 1);
  expect "buying over before the payment date" ((export "-5b..-1b").before_entry = 1);
  (* Its three wordings, read from text and resolved for the same payment. *)
  let from_text id accepted text =
    { L.doc_id = id
    ; issuer = "F"
    ; accepted = at accepted
    ; fields =
        List.map
          (fun (f : Plan_extract.field) -> f.name, f.value)
          (Plan_extract.run (Plan_text.of_string text))
    }
  in
  let on side = dividend "2025-07-01" "2025-07-14" ~nav:(side, "2025-07-13") in
  let from_2025 = " These terms are effective as of January 2, 2025." in
  let except =
    from_text
      "x"
      "2025-01-10"
      ("Dividend Reinvestment Plan. The Agent buys shares in the open market for \
        participants, except when the market price is above net asset value, when the \
        Fund issues new shares."
       ^ from_2025)
  in
  check "bought except above NAV, price above" [ except ] (on L.Above) "issue" "issue";
  check "bought except above NAV, price below" [ except ] (on L.Below) "market" "market";
  let fee =
    from_text
      "y"
      "2025-05-10"
      "Amendment No. 1 to the Dividend Reinvestment Plan. Effective June 1, 2025, the \
       commission on shares purchased in the open market is reduced to $0.03 per share. \
       All other terms of the Plan remain unchanged."
  in
  expect "the amendment is dated" (L.get fee "effective_date" = "2025-06-01");
  check
    "a commission amendment with no plan"
    [ fee ]
    (on L.Above)
    "abstain:no_version"
    "abstain:no_version";
  check "the same on top of its plan" [ except; fee ] (on L.Above) "issue" "issue";
  let silent_at =
    from_text
      "z"
      "2025-01-10"
      ("Dividend Reinvestment Plan. If the market price is above net asset value, the \
        Fund will issue new shares. If the market price is below net asset value, the \
        Agent will buy shares in the open market. Open market purchases will be made \
        within 30 days after the payment date."
       ^ from_2025)
  in
  check
    "equality left unsaid"
    [ silent_at ]
    (on L.At)
    "abstain:side_open"
    "abstain:side_open";
  let overlap p w = Plan_events.overlap ~payment:(day p) w in
  let inside = function
    | Plan_events.Inside _ -> true
    | _ -> false
  in
  expect
    "two calendar days after a Friday is Monday"
    (inside (overlap "2025-07-11" "2..25"));
  expect
    "two calendar days after a Monday is not"
    (overlap "2025-07-14" "2..25" = After_exit);
  expect "over July 4: Wednesday to Monday" (inside (overlap "2025-07-03" "1b..5b"));
  expect
    "over Good Friday, which is a business day"
    (inside (overlap "2025-04-17" "2b..9b"));
  expect
    "an unstated start can't be ruled out"
    (overlap "2025-07-14" "?..30" = Inside None);
  expect "nor can an unstated window" (overlap "2025-07-14" "not_stated" = Inside None);
  expect "all of one session" (overlap "2025-07-14" "0..0" = Inside (Some (20. /. 390.)));
  let year y =
    List.length
      (List.filter
         Plan_date.session
         (List.init 366 (fun i -> day (y ^ "-01-01") + i)
          |> List.filter (fun t -> String.sub (Plan_date.to_string t) 0 4 = y)))
  in
  List.iter
    (fun (y, n) ->
       expect (Printf.sprintf "%s has %d sessions (got %d)" y n (year y)) (year y = n))
    [ "2016", 252
    ; "2017", 251
    ; "2018", 251
    ; "2019", 252
    ; "2020", 253
    ; "2021", 252
    ; "2022", 251
    ; "2023", 250
    ; "2024", 252
    ; "2025", 250
    ];
  (* Audit arithmetic. *)
  let c issuer doc_id = { Plan_audit.issuer; stratum = "s"; doc_id } in
  let frame =
    List.concat_map
      (fun i ->
         let i = string_of_int i in
         [ c i (i ^ "x"); c i (i ^ "y") ])
      (List.init 30 Fun.id)
  in
  let draw f = Plan_audit.sample ~seed:"1" ~quota:[ "s", 10 ] f in
  let l = draw frame in
  expect
    "ten to read and ten in reserve"
    (List.length l = 20
     && List.length (List.filter (fun (p : Plan_audit.pick) -> not p.reserve) l) = 10);
  expect
    "one document an issuer"
    (List.length
       (List.sort_uniq compare (List.map (fun (p : Plan_audit.pick) -> p.doc.issuer) l))
     = 20);
  expect "input order doesn't matter" (draw (List.rev frame) = l);
  let po, k = Plan_audit.agreement [ "a", "a"; "a", "a"; "b", "b"; "a", "b" ] in
  expect
    "agreement 3 of 4, kappa 0.5"
    (po = 0.75 && Float.abs (Option.get k -. 0.5) < 1e-12);
  let lo, hi = Plan_audit.interval ~k:0 ~n:10 ~alpha:0.1 in
  expect "0 of 10" (lo = 0. && Float.abs (hi -. (1. -. (0.05 ** 0.1))) < 1e-9);
  let lo, hi = Plan_audit.interval ~k:5 ~n:10 ~alpha:0.05 in
  expect
    "5 of 10: 0.187 to 0.813"
    (Float.abs (lo -. 0.18709) < 1e-4 && Float.abs (hi -. 0.81291) < 1e-4);
  let call f u = Plan_audit.call ~favourable:f ~unfavourable:u ~n:50 ~cut:(1. /. 3.) in
  expect
    "kill, pass and neither"
    (call 16 16 = Kill && call 17 17 = Pass && call 17 16 = Unsettled);
  let t, kind =
    Plan_score.add Plan_score.zero ~field:"source" ~label:"abstain_choice" ~got:"market"
  in
  expect
    "an answer where the reader abstained is invented"
    (kind = "invented" && t.wrong = 0);
  finish ()
;;

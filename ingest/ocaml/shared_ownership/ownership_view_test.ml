(* 27C on real ledger segments built from invented archives: what was public,
   what changed since, and what must stay unknown. *)

open Support
module S = Shared_ownership
module V = Ownership_view
module W = Nport_world

let ( // ) = Filename.concat
let clock s = Nport_io.known_at ~name:"test" ~line:0 s
let near a b = Float.abs (a -. b) < 1e-9

let table path header rows =
  Out_channel.with_open_bin path (fun oc ->
    List.iter
      (fun row -> Out_channel.output_string oc (String.concat "\t" row ^ "\n"))
      (header :: rows))
;;

let x = "0000001X1"
let y = "0000002Y2"
let z = "0000003Z3"

type case =
  { reports : W.report list
  ; funds : string list list
  ; actions : string list list
  ; events : string list list
  ; counts : string list list
  }

let serial = ref 0

let report
      ?(form = "NPORT-P")
      ?(final = false)
      ?(date = "2024-03-31")
      ?(filed = "2024-05-29")
      series
      holdings
  : W.report
  =
  incr serial;
  { accession = Printf.sprintf "0000000009-24-%06d" !serial
  ; form
  ; filed
  ; report_date = date
  ; series
  ; cik = "9"
  ; final
  ; holdings = List.map (fun (c, n) -> W.stock c n) holdings
  }
;;

let s n = Printf.sprintf "S%09d" n
let fund ?(known = "2024-01-02") n family kind = [ s n; family; kind; known; "t" ]

let base =
  { reports = []
  ; funds =
      [ fund 1 "A" "thematic"
      ; fund 2 "A" "sector"
      ; fund 3 "B" "thematic"
      ; fund 4 "A" "broad"
      ]
  ; actions = []
  ; events = []
  ; counts =
      [ [ x; "2024-02-01"; "1000"; "2024-02-10"; "t" ]
      ; [ y; "2024-02-01"; "2000"; "2024-02-10"; "t" ]
      ]
  }
;;

let write_refs dir c =
  Sys.mkdir dir 0o755;
  table (dir // "funds.tsv") [ "series"; "family"; "kind"; "known_at"; "source" ] c.funds;
  table
    (dir // "securities.tsv")
    [ "security"; "issuer"; "sector"; "known_at"; "source" ]
    [ [ x; "ix"; "tech"; "2024-01-02"; "t" ]
    ; [ y; "iy"; "tech"; "2024-01-02"; "t" ]
    ; [ z; "iz"; "?"; "2024-01-02"; "t" ]
    ];
  table
    (dir // "shares_out.tsv")
    [ "security"; "as_of"; "shares"; "known_at"; "source" ]
    c.counts;
  if c.actions <> []
  then
    table
      (dir // "actions.tsv")
      [ "security"; "kind"; "new_security"; "ratio"; "effective"; "known_at"; "source" ]
      c.actions;
  if c.events <> []
  then
    table
      (dir // "fund_events.tsv")
      [ "series"; "kind"; "successor"; "effective"; "known_at"; "source" ]
      c.events
;;

let build ?count_age c at =
  let dir = tmp_dir () in
  W.write ~dir:(dir // "a") (List.to_seq c.reports);
  ignore (Nport_ingest.run ~ledger:(dir // "l") (dir // "a") : Yojson.Safe.t);
  write_refs (dir // "refs") c;
  V.build
    ?count_age
    (Nport_ledger.open_dir (dir // "l"))
    (V.load_refs (dir // "refs"))
    ~at:(clock at)
;;

let owned (v : V.t) issuer =
  match
    List.find_opt (fun (o : S.owned) -> o.issuer = issuer) (Array.to_list v.section.owned)
  with
  | Some o -> o.least, o.most
  | None -> -1., -1.
;;

let is name v issuer (least, most) =
  let l, m = owned v issuer in
  expect (Printf.sprintf "%s (%.4f, %.4f)" name l m) (near l least && near m most)
;;

let plain =
  { base with
    reports =
      [ report (s 1) [ x, "50"; y, "10" ]
      ; report (s 2) [ x, "40" ]
      ; report (s 3) [ x, "60" ]
      ; report (s 4) [ x, "300" ]
      ]
  }
;;

let june = "2024-06-14"

let () =
  let v = build plain june in
  is "narrow funds of one family add up" v "ix" (0.09, 0.09);
  is "one small holding" v "iy" (0.005, 0.005);
  expect "one report a fund" (v.tally.reports = 4);
  let early = build plain "2024-05-20" in
  expect
    "nothing is visible before publication"
    (Array.length early.section.owned = 0 && early.tally.not_public = 4)
;;

let () =
  (* Later facts leave an earlier answer alone. *)
  let later =
    { reports =
        plain.reports
        @ [ report ~form:"NPORT-P/A" ~filed:"2024-07-10" (s 1) [ x, "500" ]
          ; report ~date:"2024-06-30" ~filed:"2024-08-29" (s 3) [ x, "900" ]
          ]
    ; actions = [ [ x; "split"; ""; "2:1"; "2024-07-01"; "2024-06-20"; "t" ] ]
    ; events = [ [ s 2; "closure"; ""; "2024-07-01"; "2024-06-25"; "t" ] ]
    ; counts = base.counts @ [ [ x; "2024-06-01"; "1500"; "2024-06-28"; "t" ] ]
    ; funds = base.funds @ [ fund ~known:"2024-07-01" 1 "B" "thematic" ]
    }
  in
  let a = build plain june
  and b = build later june in
  expect "no later record changes an earlier view" (a.section = b.section);
  expect
    "but each does change a later one"
    ((build later "2024-07-15").section <> a.section)
;;

let () =
  let split date known =
    { plain with actions = [ [ x; "split"; ""; "4:1"; date; known; "t" ] ] }
  in
  is
    "a split after both dates scales both"
    (build (split "2024-05-01" "2024-04-20") june)
    "ix"
    (0.09, 0.09);
  is
    "a split between the count and the report scales only the count"
    (build (split "2024-03-01" "2024-02-20") june)
    "ix"
    (0.0225, 0.0225);
  let changed =
    { plain with
      actions = [ [ x; "identifier_change"; z; "1:1"; "2024-05-01"; "2024-04-20"; "t" ] ]
    ; counts = base.counts @ [ [ z; "2024-05-15"; "1000"; "2024-05-20"; "t" ] ]
    }
  in
  let v = build changed june in
  is "a new identifier is followed" v "iz" (0.09, 0.09);
  is "and the old one is gone" v "ix" (-1., -1.);
  let unknown_count = { plain with counts = [ List.nth base.counts 1 ] } in
  let v = build unknown_count june in
  expect "no share count leaves the stock unresolved" (v.section.unresolved = 1);
  let old_count =
    { plain with
      counts = [ [ x; "2023-01-01"; "1000"; "2023-02-01"; "t" ]; List.nth base.counts 1 ]
    }
  in
  expect "so does one older than 400 days" ((build old_count june).section.unresolved = 1);
  expect
    "unless the caller accepts it"
    ((build ~count_age:600 old_count june).section.unresolved = 0);
  let delisted =
    { plain with
      actions = [ [ x; "delisting"; ""; ""; "2024-05-01"; "2024-04-20"; "t" ] ]
    }
  in
  let v = build delisted june in
  expect
    "a delisted stock is counted as gone"
    (v.tally.gone = 3 && fst (owned v "ix") = -1.)
;;

let () =
  let closed =
    { plain with events = [ [ s 2; "closure"; ""; "2024-05-01"; "2024-04-20"; "t" ] ] }
  in
  let v = build closed june in
  is "a closed fund holds nothing" v "ix" (0.06, 0.06);
  expect "and is counted" (v.tally.closed = 1);
  let final =
    { plain with
      reports =
        report ~final:true (s 2) [ x, "40" ]
        :: List.filter (fun (r : W.report) -> r.series <> s 2) plain.reports
    }
  in
  is "so is one that said this is its last report" (build final june) "ix" (0.06, 0.06);
  is "an old report only raises the upper end" (build plain "2024-12-01") "ix" (0., 0.15)
;;

let () =
  let renamed ~reported =
    { plain with
      funds = base.funds @ [ fund 5 "A" "thematic" ]
    ; events = [ [ s 1; "successor"; s 5; "2024-05-01"; "2024-04-20"; "t" ] ]
    ; reports =
        (plain.reports
         @
         if reported
         then [ report ~date:"2024-04-30" ~filed:"2024-06-10" (s 5) [ x, "55" ] ]
         else [])
    }
  in
  is
    "a renamed fund counts once, under its old report"
    (build (renamed ~reported:false) june)
    "ix"
    (0.09, 0.09);
  (* The new report is public from 2024-06-29, sixty days after its date. *)
  let v = build (renamed ~reported:true) "2024-07-05" in
  is "then under its new one" v "ix" (0.095, 0.095);
  expect "the old series is dropped" (v.tally.replaced = 1);
  let merged =
    { plain with events = [ [ s 1; "merger"; s 3; "2024-05-01"; "2024-04-20"; "t" ] ] }
  in
  let v = build merged june in
  is
    "a merged fund's shares could be anyone's until the successor reports"
    v
    "ix"
    (0.06, 0.11);
  expect "it is doubtful" (v.tally.doubtful = 1)
;;

let () =
  let missing = { plain with funds = List.tl base.funds } in
  let v = build missing june in
  is "a fund with no family only raises the upper end" v "ix" (0.06, 0.11);
  expect "it is unclassified" (v.section.unclassified_funds = 1);
  let late =
    { plain with funds = fund ~known:"2024-06-20" 1 "A" "thematic" :: List.tl base.funds }
  in
  is "a label published later is not used early" (build late june) "ix" (0.06, 0.11);
  let twice =
    { plain with
      reports = plain.reports @ [ report ~filed:"2024-05-29" (s 1) [ x, "70" ] ]
    }
  in
  let v = build twice june in
  expect "two originals that differ are doubtful" (v.tally.doubtful = 1);
  let unreadable =
    { plain with reports = report (s 1) [ x, "50"; y, "junk" ] :: List.tl plain.reports }
  in
  let v = build unreadable june in
  expect "a row that could not be read is counted" (v.tally.incomplete = 1);
  expect "the count would fail" (S.gate v.section = Fails);
  expect "so the gate stays open" (V.gate v = Open);
  expect "a clean book fails outright" (V.gate (build plain june) = Fails);
  expect
    "the protected window is refused"
    (match build plain "2026-11-05" with
     | _ -> false
     | exception Nport_io.Refused _ -> true)
;;

let () =
  let world spec =
    let dir = tmp_dir () // "w" in
    So_world.write ~dir spec;
    V.build
      (Nport_ledger.open_dir (dir // "ledger"))
      (V.load_refs (dir // "refs"))
      ~at:(clock "2024-09-10")
  in
  let small = world So_world.small in
  List.iter
    (fun level ->
       let n = S.issuers_above small.section level in
       let truth = So_world.truth So_world.small level in
       expect
         (Printf.sprintf "planted ownership at %g: %d" level truth)
         (n.least = truth && n.most = truth))
    [ 0.01; 0.02; 0.08; 0.1; 0.11 ];
  expect "40 concentrated issuers fail the 100 gate" (V.gate small = Fails);
  let many = { So_world.small with concentrated = 120; seed = 2 } in
  expect "120 clear it" (V.gate (world many) = Clears)
;;

let () = finish ()

(* The December 26 desktop review of the ledger (audit/context/2026-12-26-wave27-desktop.md, "#56"), as tests. *)

open Support
module W = Nport_world
module I = Nport_ingest
module L = Nport_ledger

let ( // ) = Filename.concat
let clock s = Nport_io.known_at ~name:"test" ~line:0 s
let acc n = Printf.sprintf "0000000001-25-%06d" n
let series = "S000000001"
let name = "00000AAA1"
let other = "00000BBB2"

let report ?(form = "NPORT-P/A") n filed holdings =
  { W.accession = acc n
  ; form
  ; filed
  ; report_date = "2025-03-31"
  ; series
  ; cik = "77"
  ; final = false
  ; holdings = List.map (fun (s, x) -> W.stock s x) holdings
  }
;;

(* One archive a filing, so that a delayed one can arrive afterwards. Receipts are accession, accepted, public. *)
let ledger ?(receipts = []) reports =
  let root = tmp_dir () in
  let rc = root // "receipts.tsv" in
  write_file
    rc
    (String.concat
       "\n"
       ("ACCESSION_NUMBER\tACCEPTED_AT\tPUBLIC_AT"
        :: List.map (fun (n, a, p) -> String.concat "\t" [ acc n; a; p ]) receipts)
     ^ "\n");
  let l = root // "ledger" in
  List.iteri
    (fun i r ->
       let d = root // Printf.sprintf "a%d" i in
       W.write ~dir:d (Seq.return r);
       ignore (I.run ~receipts:rc ~ledger:l d))
    reports;
  l
;;

(* Balance of [name] in the version kept, and whether the ledger says it is in doubt. *)
let seen l at =
  let out = ref None in
  ignore
    (L.iter_as_of (L.open_dir l) ~at:(clock at) (fun s ->
       let shares =
         Array.fold_left
           (fun n (h : L.holding) ->
              if h.security = name then h.shares / 1_000_000 else n)
           0
           s.holdings
       in
       out := Some (shares, s.conflict)));
  !out
;;

let () =
  let first = report 1 "2025-06-02" [ name, "1500" ]
  and second = report 2 "2025-06-10" [ name, "1200" ] in
  let reversed =
    [ 1, "2025-06-02T15:00:00Z", "2025-06-20T15:00:00Z"
    ; 2, "2025-06-10T15:00:00Z", "2025-06-10T18:00:00Z"
    ]
  and ordinary =
    [ 1, "2025-06-02T15:00:00Z", "2025-06-02T18:00:00Z"
    ; 2, "2025-06-10T15:00:00Z", "2025-06-10T18:00:00Z"
    ]
  in
  let late = ledger ~receipts:reversed [ second; first ] in
  expect
    "June 15: the only amendment out is in force"
    (seen late "2025-06-15" = Some (1200, false));
  expect
    "June 21: filing order and publication order disagree, so the report is in doubt"
    (match seen late "2025-06-21" with
     | Some (_, doubt) -> doubt
     | None -> false);
  let plain = ledger ~receipts:ordinary [ first; second ] in
  expect
    "in ordinary order the later amendment settles it"
    (seen plain "2025-06-21" = Some (1200, false));
  (* Both filed June 10, at distinct times, released in the other order. *)
  let day = report 1 "2025-06-10" [ name, "1500" ] in
  let l =
    ledger
      ~receipts:
        [ 1, "2025-06-10T14:00:00Z", "2025-06-20T15:00:00Z"
        ; 2, "2025-06-10T15:00:00Z", "2025-06-10T18:00:00Z"
        ]
      [ second; day ]
  in
  expect
    "the same with one filing date and two acceptance times"
    (match seen l "2025-06-21" with
     | Some (_, doubt) -> doubt
     | None -> false);
  let l =
    ledger
      ~receipts:
        [ 1, "2025-06-10T14:00:00Z", "2025-06-10T18:00:00Z"
        ; 2, "2025-06-10T15:00:00Z", "2025-06-10T19:00:00Z"
        ]
      [ day; second ]
  in
  expect
    "acceptance times that agree with release settle one filing date"
    (seen l "2025-06-21" = Some (1200, false));
  let same = report 1 "2025-06-02" [ name, "1200" ] in
  expect
    "two versions that say the same are no conflict"
    (seen (ledger ~receipts:reversed [ second; same ]) "2025-06-21" = Some (1200, false))
;;

let () =
  (* Clocks that contradict each other. The original is filed June 10 in every case. *)
  let r = report ~form:"NPORT-P" 1 "2025-06-10" [ name, "10" ] in
  let l = ledger ~receipts:[ 1, "2025-06-20T15:00:00Z", "" ] [ r ] in
  expect
    "not visible before its stated acceptance"
    (seen l "2025-06-15" = None && seen l "2025-06-20T14:59:59Z" = None);
  let l = ledger ~receipts:[ 1, "", "2025-04-04T15:00:00Z" ] [ r ] in
  expect
    "an April public time does not open a June filing"
    (seen l "2025-05-31" = None && seen l "2025-06-09" = None);
  expect
    "without receipts, from the filing day on"
    (seen (ledger [ r ]) "2025-06-10" = Some (10, false))
;;

let () =
  (* A filing dated by contradictory clocks is not put before or after another. *)
  let original = report ~form:"NPORT-P" 1 "2025-05-30" [ name, "10" ]
  and amended = report 2 "2025-06-10" [ name, "11" ] in
  let doubt receipts =
    Option.map snd (seen (ledger ~receipts [ original; amended ]) "2025-06-30")
  in
  expect "sound clocks: the amendment settles it" (doubt [] = Some false);
  expect
    "not when the original's clocks disagree"
    (doubt [ 1, "2025-06-05T15:00:00Z", "" ] = Some true);
  expect
    "nor when the amendment's do"
    (doubt [ 2, "2025-06-15T15:00:00Z", "" ] = Some true)
;;

let () =
  (* Historical public coverage is quarterly. Reports a month apart are counted, not trusted as history. *)
  let month n date =
    { (report ~form:"NPORT-P" n (Nport_io.add_days date 60) [ name, "10" ]) with
      report_date = date
    }
  in
  let gaps dates =
    let l = ledger (List.mapi (fun i d -> month (i + 1) d) dates) in
    let c = L.iter_as_of (L.open_dir l) ~at:(clock "2026-06-30") ignore in
    c.under_a_quarter, c.missing_quarters
  in
  expect "quarterly reports" (gaps [ "2025-03-31"; "2025-06-30"; "2025-09-30" ] = (0, 0));
  expect
    "a monthly report among them"
    (gaps [ "2025-03-31"; "2025-04-30"; "2025-06-30" ] = (2, 0));
  expect "a quarter left out" (gaps [ "2025-03-31"; "2025-09-30" ] = (0, 1))
;;

let () =
  (* An amendment is a complete form: a name it leaves out is no longer held. *)
  let l =
    ledger
      [ report ~form:"NPORT-P" 1 "2025-05-30" [ name, "10"; other, "20" ]
      ; report 2 "2025-06-10" [ name, "11" ]
      ]
  in
  let names = ref [] in
  ignore
    (L.iter_as_of (L.open_dir l) ~at:(clock "2025-06-30") (fun s ->
       names := Array.to_list (Array.map (fun (h : L.holding) -> h.security) s.holdings)));
  expect "an amendment replaces the whole report" (!names = [ name ]);
  finish ()
;;

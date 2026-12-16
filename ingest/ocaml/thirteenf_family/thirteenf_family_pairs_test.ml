(* Thirteenf_family_pairs on synthetic fixtures only: invented accessions, CIKs, CUSIPs, issuers and links; no SEC
   data, no prices, nothing on or after the protected window. *)

open Support
module T = Thirteenf
module P = Thirteenf_pairs
module F = Thirteenf_family

let et date h = Result.get_ok (T.utc_of_eastern date h 0 0)
let day = 86400
let cik n = Printf.sprintf "%010d" n
let acc_n = ref 0

let sub ~cik:n at =
  incr acc_n;
  { T.accession = Printf.sprintf "0009999999-25-%06d" !acc_n
  ; cik = cik n
  ; submission_type = "13F-HR"
  ; period = "2024-12-31"
  ; filing_date = "2025-02-14"
  ; report_type = T.Holdings_report
  ; amendment = T.Original
  ; file_number = ""
  ; crd = ""
  ; availability = { T.basis = T.Local_receipt; lo = at; hi = at }
  ; edgar_accepted = None
  ; local_received = Some at
  ; s_flags = []
  }
;;

let one ~cik at direction =
  { P.sub = sub ~cik at; cusip = "AAAAAAAA8"; issuer = Some "ISSUER-A"; direction }
;;

let ta = et "2025-02-10" 10
let tb = et "2025-02-11" 10
let tc = et "2025-02-12" 10

let cfg =
  { P.clock = P.Known_at
  ; threshold = 2
  ; decide_from = ta - day
  ; decide_until = ta + (42 * day)
  ; outcome_span = 7 * day
  }
;;

(* Managers 1, 2 and 3 buy on 2025-02-10, 11 and 12 at 10:00 ET; manager 4 sells in the outcome window. With
   1 and 2 separate families the threshold of two is crossed at [tb]; with them one family, at [tc]. *)
let input =
  [ one ~cik:1 ta P.Increase
  ; one ~cik:2 tb P.Increase
  ; one ~cik:3 tc P.Increase
  ; one ~cik:4 (tc + day) P.Decrease
  ]
;;

let pt t = { T.basis = T.Local_receipt; lo = t; hi = t }

(* A shared-discretion link valid since 2024, first documented at [known]. *)
let link ?(id = "s12") ~known x y =
  { F.id
  ; relation = F.Shared_discretion { a = cik x; b = cik y }
  ; valid_from = et "2024-01-02" 0
  ; valid_until = None
  ; known = pt known
  ; source = "synthetic"
  }
;;

(* Every build of these tests runs twice, with and without [~family_changes] from the adapter; a difference is
   counted and reported by [test_change_instants]. *)
let builds = ref 0
let differ = ref 0

let both ?(c = cfg) ?(input = input) g =
  let fams () = Thirteenf_family_pairs.families g in
  let plain = P.build c ~families:(fams ()) input in
  let swept =
    P.build
      ~family_changes:(Thirteenf_family_pairs.change_instants g)
      c
      ~families:(fams ())
      input
  in
  incr builds;
  if plain <> swept then incr differ;
  plain
;;

let run facts = both (F.build facts)

let fields (b : P.built) =
  List.map
    (fun (e : P.event) ->
       ( e.decided_at
       , e.side
       , e.timing
       , e.breadth
       , e.rows
       , e.cusips
       , e.managers
       , e.outcome
       , e.outcome_votes
       , e.families
       , e.filing_day ))
    b.events
;;

let decided (b : P.built) = List.map (fun (e : P.event) -> e.decided_at) b.events
let json (b : P.built) = List.map P.event_to_json b.events

let test_as_of () =
  let none = run [] in
  expect "no links: decided at 2025-02-11" (decided none = [ tb ]);
  (* Documented the day after the decision: the decision and its outcome are those of a graph without it. *)
  let late = run [ link ~known:(tb + day) 1 2 ] in
  expect
    "a link documented after the decision leaves it at 2025-02-11"
    (decided late = [ tb ]);
  expect
    "a link documented after the decision changes no decision or outcome field"
    (fields late = fields none && fields none <> []);
  expect
    "a link documented after the decision changes no event JSON"
    (json late = json none);
  (* One second after the decision instant is still later: only facts known by [known_at] apply. *)
  let next = run [ link ~known:(tb + 1) 1 2 ] in
  expect
    "a link documented one second after the decision changes nothing"
    (json next = json none);
  (* Documented before the decision: 1 and 2 are one family, so the crossing moves to [tc]. *)
  let early = run [ link ~known:(tb - 3600) 1 2 ] in
  expect
    "a link documented before the decision moves it to 2025-02-12"
    (decided early = [ tc ]);
  (* Documented exactly at the decision instant: known by it, so applied. *)
  expect
    "a link documented at the decision instant applies"
    (decided (run [ link ~known:tb 1 2 ]) = [ tc ]);
  (* An outcome-window link between voter 1 and seller 4, documented after the decision, leaves 4 an outcome
     vote; the same link documented before the decision makes 4's family a voter. *)
  let o_late = run [ link ~id:"s14" ~known:(tc + (2 * day)) 1 4 ] in
  expect
    "outcome: a link documented after the decision leaves the outcome vote"
    (fields o_late = fields none);
  let o_early = run [ link ~id:"s14" ~known:(ta - day) 1 4 ] in
  expect
    "outcome: a link documented before the decision changes the outcome votes"
    (fields o_early <> fields none)
;;

let test_unlabeled () =
  (* A file number shared by managers 2 and 5 is a collision: 2's family is ambiguous, never labeled, so
     Thirteenf_pairs sets 2 aside (no crossing until 3 buys at [tc]). *)
  let fn x =
    { F.id = Printf.sprintf "fn%d" x
    ; relation = F.Identifier { cik = cik x; scheme = F.File_number; value = "028-99999" }
    ; valid_from = et "2024-01-02" 0
    ; valid_until = None
    ; known = pt (et "2024-06-03" 0)
    ; source = "synthetic"
    }
  in
  let g = F.build [ fn 2; fn 5 ] in
  let fams = Thirteenf_family_pairs.families g in
  expect "ambiguous family is Unlabeled" (fams ~known_at:tb (cik 2) = P.Unlabeled);
  expect "assigned family is its label" (fams ~known_at:tb (cik 1) = P.Family (cik 1));
  let b = both g in
  expect "ambiguous manager does not vote: decided at 2025-02-12" (decided b = [ tc ]);
  expect
    "ambiguous manager is excluded as unlabeled"
    (List.exists
       (fun (x : P.exclusion) -> x.x_cik = cik 2 && x.reason = P.Unlabeled_manager)
       b.exclusions);
  raises "malformed CIK refused" (fun () -> fams ~known_at:tb "12");
  raises "protected window refused" (fun () -> fams ~known_at:(et "2026-11-02" 0) (cik 1))
;;

let test_random () =
  (* Random links and documentation times: every decision equals the decision built from only the links
     documented by that decision's instant (the graph never reads ahead). *)
  Random.init 2026;
  for trial = 1 to 100 do
    let facts =
      List.init
        (1 + Random.int 4)
        (fun i ->
           let x = 1 + Random.int 4 in
           let y = 1 + ((x + Random.int 3) mod 4) in
           let y = if y = x then (x mod 4) + 1 else y in
           link ~id:(Printf.sprintf "r%d" i) ~known:(ta - day + Random.int (4 * day)) x y)
    in
    let b = run facts in
    let ok =
      List.for_all
        (fun (e : P.event) ->
           let known =
             List.filter (fun (f : F.fact) -> f.known.hi <= e.decided_at) facts
           in
           decided (run known) |> List.mem e.decided_at)
        b.events
    in
    if not ok then expect (Printf.sprintf "random trial %d" trial) false
  done;
  expect "random: decisions read only links documented by them" true
;;

let test_change_instants () =
  (* Links that start, end and are retracted inside the decision and outcome windows, on both clocks: the result
     with the adapter's change instants is the result without them. *)
  Random.init 2027;
  let t_in () = ta - (2 * day) + Random.int (12 * day) in
  for _ = 1 to 150 do
    let facts =
      List.concat
        (List.init
           (1 + Random.int 4)
           (fun i ->
              let x = 1 + Random.int 4 in
              let y = (x mod 4) + 1 in
              let from = if Random.bool () then et "2024-01-02" 0 else t_in () in
              let until =
                if Random.int 3 = 0 then Some (from + 1 + Random.int (6 * day)) else None
              in
              let l =
                { (link ~id:(Printf.sprintf "c%d" i) ~known:(t_in ()) x y) with
                  valid_from = from
                ; valid_until = until
                }
              in
              match Random.int 6 with
              | 0 ->
                [ l
                ; { l with
                    id = l.id ^ "r"
                  ; relation = F.Retract { target = l.id }
                  ; known = pt (t_in ())
                  }
                ]
              | 1 when until = None ->
                [ l
                ; { l with
                    id = l.id ^ "e"
                  ; relation =
                      F.End { target = l.id; at = from + 1 + Random.int (6 * day) }
                  ; known = pt (t_in ())
                  }
                ]
              | _ -> [ l ]))
    in
    let g = F.build facts in
    ignore (both g);
    ignore (both ~c:{ cfg with clock = P.Filing_day } g)
  done;
  expect
    (Printf.sprintf
       "change instants: identical results with and without them (%d builds)"
       !builds)
    (!differ = 0 && !builds > 300);
  (* The valid bounds count, not only the known times: a link known early but valid only from an hour before the
     second filing merges 1 and 2 then, so the crossing moves to 2025-02-12, and its valid start is listed. *)
  let g =
    F.build [ { (link ~known:(ta - (5 * day)) 1 2) with valid_from = tb - 3600 } ]
  in
  expect
    "change instants: a link valid from inside the window is a change"
    (List.mem (tb - 3600) (Thirteenf_family_pairs.change_instants g)
     && decided (both g) = [ tc ]);
  (* Exactly the certain known times, valid bounds and end times; an earliest possible known time is not listed. *)
  let l =
    { (link ~known:0 1 2) with
      known = { T.basis = T.Filing_date_proxy; lo = ta - (9 * day); hi = ta - (8 * day) }
    ; valid_from = ta - (7 * day)
    ; valid_until = Some (tc + day)
    }
  in
  let e =
    { l with
      id = "e"
    ; relation = F.End { target = l.id; at = tb + 5 }
    ; known = pt (tc + 7)
    ; valid_until = None
    }
  in
  expect
    "change instants: known.hi, valid bounds and end times, sorted, without known.lo"
    (Thirteenf_family_pairs.change_instants (F.build [ l; e ])
     = [ ta - (8 * day); ta - (7 * day); tb + 5; tc + 7; tc + day ])
;;

let () =
  test_as_of ();
  test_unlabeled ();
  test_random ();
  test_change_instants ();
  finish ()
;;

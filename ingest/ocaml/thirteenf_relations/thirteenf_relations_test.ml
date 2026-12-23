(* Thirteenf_relations on synthetic filings only: invented CIKs, numbers and portfolios. *)

open Support
module T = Thirteenf
module F = Thirteenf_family
module L = Thirteenf_relations

let et date h = Result.get_ok (T.utc_of_eastern date h 0 0)
let cik n = Printf.sprintf "%010d" n
let a = cik 101
let b = cik 102
let c = cik 103
let s = cik 200
let q1 = "2024-12-31"
let q2 = "2025-03-31"
let q3 = "2025-06-30"

type spec =
  { sub : T.submission
  ; lists : (L.table * bool * string * string) list
    (* table, cited with shared discretion, CIK or "", file number or "" *)
  }

let filing
      ?(amend = false)
      ?(notice = false)
      ?(crd = "")
      ?(file = "")
      ?(lists = [])
      ~acc
      who
      period
      at
  =
  { sub =
      { T.accession = acc
      ; cik = who
      ; submission_type = (if amend then "13F-HR/A" else "13F-HR")
      ; period
      ; filing_date = String.sub (T.iso_of_utc at) 0 10
      ; report_type = (if notice then T.Notice else T.Holdings_report)
      ; amendment =
          (if amend
           then T.Amendment { number = Some 1; kind = T.Restatement }
           else T.Original)
      ; file_number = file
      ; crd
      ; availability = { T.basis = T.Local_receipt; lo = at; hi = at }
      ; edgar_accepted = None
      ; local_received = Some at
      ; s_flags = []
      }
  ; lists
  }
;;

let graph policy specs =
  let rows =
    List.concat_map
      (fun x ->
         List.mapi
           (fun i (table, _, cik, file) ->
              { L.line = i
              ; table
              ; accession = x.sub.accession
              ; seq = (if table = L.Included_in_report then Some (i + 1) else None)
              ; cik = (if cik = "" then None else Some cik)
              ; file_number = (if file = "" then None else Some file)
              ; crd = None
              ; name = "INVENTED"
              })
           x.lists)
      specs
  in
  let shared acc =
    match List.find_opt (fun x -> x.sub.accession = acc) specs with
    | None -> []
    | Some x ->
      List.concat
        (List.mapi (fun i (_, cited, _, _) -> if cited then [ i + 1 ] else []) x.lists)
  in
  let facts, report = L.facts policy (List.map (fun x -> x.sub) specs) rows ~shared in
  F.build facts, report, facts
;;

let none =
  { L.shared_crd = false
  ; notice_manager = L.No_link
  ; included_manager = L.No_link
  ; shared_discretion = L.No_link
  }
;;

let members g t who =
  match F.family_at g ~known_at:t who with
  | F.Assigned x -> x.members
  | F.Ambiguous _ -> [ "ambiguous" ]
  | F.Invalid _ -> [ "invalid" ]
;;

let policy_all rule =
  { L.shared_crd = true
  ; notice_manager = rule
  ; included_manager = rule
  ; shared_discretion = rule
  }
;;

(* An acquired adviser reports its acquirer's CRD number from its next filing on. *)
let test_acquisition () =
  let specs =
    [ filing ~acc:"a1" ~crd:"000500" a q1 (et "2025-02-10" 9)
    ; filing ~acc:"b1" ~crd:"600" b q1 (et "2025-02-12" 9)
    ; filing ~acc:"a2" ~crd:"500" a q2 (et "2025-05-10" 9)
    ; filing ~acc:"b2" ~crd:"500" b q2 (et "2025-05-12" 9)
    ]
  in
  let g, _, _ = graph { none with shared_crd = true } specs in
  expect
    "acquisition: apart until the acquired filer's own filing says so"
    (members g (et "2025-05-11" 9) a = [ a ] && members g (et "2025-05-11" 9) b = [ b ]);
  expect
    "acquisition: together from that second on"
    (members g (et "2025-05-12" 9) a = [ a; b ]
     && members g (et "2025-05-12" 9 - 1) b = [ b ]);
  let g, _, _ = graph none specs in
  expect
    "acquisition: with no CRD link the filings show nothing"
    (members g (et "2025-06-01" 9) a = [ a ]);
  (* a merger known only from elsewhere is a caller's fact *)
  let merger =
    { F.id = "m"
    ; relation = F.Merger { absorbed = b; successor = a }
    ; valid_from = et "2025-01-02" 0
    ; valid_until = None
    ; known =
        { T.basis = T.Local_receipt; lo = et "2025-04-01" 9; hi = et "2025-04-01" 9 }
    ; source = "synthetic"
    }
  in
  let _, _, facts = graph none specs in
  let g = F.build (merger :: facts) in
  expect
    "merger: in force for months, applied only once known"
    (members g (et "2025-03-31" 9) b = [ b ] && members g (et "2025-04-01" 9) b = [ a; b ])
;;

(* A joint report and a subadviser look alike in one filing. *)
let test_joint_and_subadviser () =
  let inc ?(cited = false) who = L.Included_in_report, cited, who, "" in
  let joint =
    [ filing ~acc:"a1" ~lists:[ inc b ] a q1 (et "2025-02-10" 9)
    ; filing ~acc:"b1" ~lists:[ inc a ] b q1 (et "2025-02-11" 9)
    ]
  and advised =
    [ filing ~acc:"a1" ~lists:[ inc ~cited:true s ] a q1 (et "2025-02-10" 9)
    ; filing ~acc:"c1" ~lists:[ inc ~cited:true s ] c q1 (et "2025-02-11" 9)
    ; filing ~acc:"s1" s q1 (et "2025-02-12" 9)
    ]
  in
  let t = et "2025-02-20" 9 in
  let fam specs policy who =
    let g, _, _ = graph policy specs in
    members g t who
  in
  let any = policy_all L.Any_listing
  and mutual = policy_all L.Mutual_listing in
  expect
    "joint report: one family under either listing rule, none without"
    (fam joint any a = [ a; b ]
     && fam joint mutual a = [ a; b ]
     && fam joint none a = [ a ]);
  let g, _, _ = graph mutual joint in
  expect
    "joint report: mutual links only once both listings are known"
    (members g (et "2025-02-10" 12) a = [ a ]
     && members g (et "2025-02-11" 9) a = [ a; b ]);
  expect
    "subadviser: one-sided listings join two unrelated clients through it"
    (fam advised any a = [ a; c; s ]);
  expect
    "subadviser: mutual listing keeps all three apart"
    (fam advised mutual a = [ a ] && fam advised mutual s = [ s ]);
  expect
    "subadviser: or its own rule does, leaving joint reports linked"
    (fam advised { any with shared_discretion = L.No_link } a = [ a ]
     && fam joint { any with shared_discretion = L.No_link } a = [ a; b ])
;;

let test_notice_and_file_numbers () =
  let specs =
    [ filing ~acc:"a1" ~file:"028-00077" a q1 (et "2025-02-10" 9)
    ; filing
        ~acc:"b1"
        ~notice:true
        ~lists:[ L.Reports_for_filer, false, "", "28-77" ]
        b
        q1
        (et "2025-02-11" 9)
    ]
  in
  let g, r, _ = graph { none with notice_manager = L.Any_listing } specs in
  expect
    "notice: the manager reporting for the filer, found by file number"
    (members g (et "2025-02-12" 9) b = [ a; b ] && List.assoc "notice" r.links = 1);
  let g, _, _ = graph { none with notice_manager = L.Any_listing } [ List.nth specs 1 ] in
  expect
    "notice: a number nobody is known to hold leaves the family ambiguous, not guessed"
    (members g (et "2025-02-12" 9) b = [ "ambiguous" ])
;;

let test_ends () =
  let inc who = L.Included_in_report, false, who, "" in
  let specs last =
    [ filing ~acc:"a1" ~lists:[ inc b ] a q1 (et "2025-02-10" 9)
    ; filing ~acc:"a2" ~lists:last a q2 (et "2025-05-10" 9)
    ]
  in
  let any = policy_all L.Any_listing in
  let g, r, _ = graph any (specs []) in
  expect
    "ends: a dropped listing ends, known from the later filing"
    (members g (et "2025-05-10" 9 - 1) a = [ a; b ]
     && members g (et "2025-05-10" 9) a = [ a ]
     && r.ended = 1);
  (* the third quarter's report arrives before the second's: the first known silence ends the link *)
  let g, _, _ =
    graph
      any
      [ filing ~acc:"a1" ~lists:[ inc b ] a q1 (et "2025-02-10" 9)
      ; filing ~acc:"a3" a q3 (et "2025-08-05" 9)
      ; filing ~acc:"a2" a q2 (et "2025-08-20" 9)
      ]
  in
  expect
    "ends: of two silences the one known first ends it, though its quarter is the later"
    (members g (et "2025-08-05" 9 - 1) a = [ a; b ]
     && members g (et "2025-08-05" 9) a = [ a ]
     && members g (et "2025-08-21" 9) a = [ a ]);
  let g, r, _ = graph any (specs [ inc b ]) in
  expect
    "ends: a repeated listing is one unbroken relationship"
    (members g (et "2025-05-10" 9) a = [ a; b ] && r.ended = 0);
  let g, _, _ =
    graph
      any
      (specs []
       @ [ filing ~acc:"a2x" ~amend:true ~lists:[ inc b ] a q2 (et "2025-06-20" 9) ])
  in
  expect
    "ends: an amendment that restores it counts from the amendment"
    (members g (et "2025-06-20" 9 - 1) a = [ a ]
     && members g (et "2025-06-20" 9) a = [ a; b ])
;;

(* Whatever is filed after [t], the families at [t] are those of the filings known by [t]. *)
let test_late_filings_only_add () =
  let st = Random.State.make [| 23; 12 |] in
  let int n = Random.State.int st n in
  let who = [| a; b; c; s; cik 201 |] in
  let periods = [| q1; q2; q3 |] in
  let base = et "2025-02-01" 9 in
  let rules = [| L.No_link; L.Any_listing; L.Mutual_listing |] in
  let bad = ref 0
  and linked = ref 0
  and asked = ref 0 in
  for world = 1 to 400 do
    let specs =
      List.init
        (4 + int 10)
        (fun i ->
           let p = int 3 in
           filing
             ~acc:(Printf.sprintf "w%d-%02d" world i)
             ~amend:(int 4 = 0)
             ~notice:(int 6 = 0)
             ~crd:(if int 3 = 0 then "" else string_of_int (500 + int 3))
             ~file:(if int 3 = 0 then "" else Printf.sprintf "028-%d" (1 + int 5))
             ~lists:
               (List.init (int 3) (fun _ ->
                  ( (if int 4 = 0 then L.Reports_for_filer else L.Included_in_report)
                  , int 3 = 0
                  , (if int 3 = 0 then "" else who.(int 5))
                  , if int 2 = 0 then "" else Printf.sprintf "28-%d" (1 + int 5) )))
             who.(int 5)
             periods.(p)
             (base + (((p * 90) + int 120) * 86400) + int 86400))
    in
    let policy =
      { L.shared_crd = int 2 = 0
      ; notice_manager = rules.(int 3)
      ; included_manager = rules.(int 3)
      ; shared_discretion = rules.(int 3)
      }
    in
    let full, _, _ = graph policy specs in
    List.iter
      (fun x ->
         let t = x.sub.T.availability.hi + if int 2 = 0 then 0 else int 1_000_000 in
         let then_, _, _ =
           graph policy (List.filter (fun y -> y.sub.T.availability.hi <= t) specs)
         in
         Array.iter
           (fun w ->
              incr asked;
              let now = members full t w in
              if List.length now > 1 then incr linked;
              if now <> members then_ t w then incr bad)
           who)
      specs
  done;
  Printf.printf "     %d answers, %d in a linked family\n" !asked !linked;
  expect "late filings: no earlier family changes" (!bad = 0 && !linked > 1000)
;;

(* --- Near-identical portfolios ------------------------------------------------------------------------- *)

let portfolio ?(at = et "2025-02-10" 9) ?(period = q1) who holdings =
  { L.p_sub = (filing ~acc:("p" ^ who) who period at).sub; holdings }
;;

let test_near_identical () =
  let rule measure = { L.measure; num = 9; den = 10; min_positions = 10 } in
  let hold k f = List.init k (fun i -> Printf.sprintf "C%03d" i, f i) in
  let base = hold 20 (fun i -> string_of_int (100 + i)) in
  let copy = List.map (fun (c, n) -> c, n ^ ".0") base in
  let index = hold 20 (fun i -> string_of_int (7 * (i + 1))) in
  let linked r l = List.length (L.near_identical_facts r l) in
  let shares = rule L.Same_cusips_and_shares
  and names = rule L.Same_cusips in
  expect
    "near-identical: a copy with the same share counts links under both measures"
    (linked shares [ portfolio a base; portfolio b copy ] = 1
     && linked names [ portfolio a base; portfolio b copy ] = 1);
  expect
    "near-identical: two funds on one index link only when share counts are ignored"
    (linked shares [ portfolio a base; portfolio c index ] = 0
     && linked names [ portfolio a base; portfolio c index ] = 1);
  let drop k = List.filteri (fun i _ -> i >= k) base in
  expect
    "near-identical: 18 of 20 is exactly nine tenths, 17 is below"
    (linked shares [ portfolio a base; portfolio b (drop 2) ] = 1
     && linked shares [ portfolio a base; portfolio b (drop 3) ] = 0);
  expect
    "near-identical: small portfolios are never compared"
    (linked { shares with min_positions = 21 } [ portfolio a base; portfolio b copy ] = 0);
  let late = et "2025-02-14" 9 in
  let g =
    F.build
      (L.near_identical_facts shares [ portfolio a base; portfolio ~at:late b copy ])
  in
  expect
    "near-identical: known once both filings are"
    (members g (late - 1) a = [ a ] && members g late a = [ a; b ])
;;

(* Against every pair, by hand: the same groups at every instant. *)
let test_near_identical_differential () =
  let st = Random.State.make [| 5 |] in
  let int n = Random.State.int st n in
  let bad = ref 0
  and links = ref 0 in
  for _ = 1 to 150 do
    let n = 3 + int 7 in
    let seeds =
      Array.init 3 (fun _ ->
        List.init (4 + int 6) (fun _ -> int 14) |> List.sort_uniq compare)
    in
    let ps =
      List.init n (fun i ->
        let own = seeds.(int 3) in
        let own = if int 2 = 0 then own else List.sort_uniq compare (int 14 :: own) in
        portfolio
          ~at:(et "2025-02-01" 9 + (int 10 * 86400))
          (cik (300 + i))
          (List.map (fun k -> Printf.sprintf "C%02d" k, "5") own))
    in
    let r =
      { L.measure = L.Same_cusips; num = 1 + int 4; den = 4 + int 2; min_positions = 1 }
    in
    let g = F.build (L.near_identical_facts r ps) in
    let near (x : L.portfolio) (y : L.portfolio) =
      let sx = List.map fst x.holdings
      and sy = List.map fst y.holdings in
      let inter = List.length (List.filter (fun k -> List.mem k sy) sx) in
      inter * r.den >= r.num * (List.length sx + List.length sy - inter)
    in
    List.iter
      (fun (p : L.portfolio) ->
         let t = p.p_sub.availability.hi in
         let known =
           List.filter (fun (q : L.portfolio) -> q.p_sub.availability.hi <= t) ps
         in
         let rec grow set =
           let more =
             List.filter
               (fun q -> (not (List.memq q set)) && List.exists (near q) set)
               known
           in
           if more = [] then set else grow (more @ set)
         in
         let expected =
           List.sort
             compare
             (List.map (fun (q : L.portfolio) -> q.p_sub.cik) (grow [ p ]))
         in
         if List.length expected > 1 then incr links;
         if members g t p.p_sub.cik <> expected then incr bad)
      ps
  done;
  expect
    "near-identical: prefix filter and forest equal every pair"
    (!bad = 0 && !links > 300)
;;

let test_rows_and_codes () =
  let header =
    "SOURCE_TABLE\tACCESSION_NUMBER\tSEQUENCENUMBER\tCIK\tFORM13FFILENUMBER\tCRDNUMBER\tNAME\n"
  in
  let load body = L.load_rows (T.source_of_string (header ^ body)) in
  (match
     load "OTHERMANAGER2\tx\t2\t0\t028-00012\t000\tN\nOTHERMANAGER\ty\t\t42\tN/A\t7\tM\n"
   with
   | [ p; q ] ->
     expect
       "rows: zeros and N/A are no identifier; numbers are normalized"
       (p.cik = None
        && p.file_number = Some "28-12"
        && p.crd = None
        && p.seq = Some 2
        && q.cik = Some (cik 42)
        && q.file_number = None
        && q.crd = Some "7")
   | _ -> expect "rows: two rows" false);
  let refused body =
    match load body with
    | _ -> false
    | exception L.Invalid_row _ -> true
  in
  expect
    "rows: an unreadable row refuses the file"
    (refused "OTHERMANAGER2\tx\t\t1\t\t\tN\n"
     && refused "WRONG\tx\t1\t1\t\t\tN\n"
     && refused "OTHERMANAGER\tx\n");
  let p = { (policy_all L.Mutual_listing) with notice_manager = L.No_link } in
  expect
    "codes: a policy reads back, a partial one is refused"
    (L.policy_of_codes (L.policy_codes p) = Ok p
     && Result.is_error (L.policy_of_codes (List.tl (L.policy_codes p))));
  let _, _, facts =
    graph
      (policy_all L.Any_listing)
      [ filing
          ~acc:"a1"
          ~crd:"5"
          ~file:"028-9"
          ~lists:[ L.Included_in_report, false, b, "" ]
          a
          q1
          (et "2025-02-10" 9)
      ; filing ~acc:"a2" a q2 (et "2025-05-10" 9)
      ]
  in
  expect
    "facts: the TSV reads back as the same facts"
    (F.load_facts (T.source_of_string (L.facts_to_tsv facts)) = facts)
;;

let () =
  test_acquisition ();
  test_joint_and_subadviser ();
  test_notice_and_file_numbers ();
  test_ends ();
  test_late_filings_only_add ();
  test_near_identical ();
  test_near_identical_differential ();
  test_rows_and_codes ();
  finish ()
;;

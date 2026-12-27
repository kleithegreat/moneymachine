(* Scale, streaming and equivalence checks for ../thirteenf on generated synthetic inputs (synth13f.mli). No SEC
   data. Sizes stay at test-suite scale; bench13f is the benchmark.

   MM13F names the mm13f under test (default: the one built beside this test). Pointing it at another build runs
   the same equivalence checks against that build. *)

open Support

let mm13f =
  match Sys.getenv_opt "MM13F" with
  | Some p -> p
  | None -> "../../../services/filings/thirteenf/mm13f.exe"
;;

let sha256 s = Digestif.SHA256.(to_hex (digest_string s))

type outputs =
  { holdings : string
  ; exclusions : string
  ; summary : string
  }

let digests o = sha256 o.holdings, sha256 o.exclusions, sha256 o.summary

let run_mm13f ?(splits = true) dir =
  let p n = Filename.concat dir n in
  let cmd =
    Filename.quote_command
      mm13f
      ([ "--submissions"; p "submissions.tsv"; "--holdings"; p "holdings.tsv" ]
       @ (if splits then [ "--splits"; p "splits.tsv" ] else [])
       @ [ "--out-holdings"
         ; p "o.tsv"
         ; "--out-exclusions"
         ; p "x.jsonl"
         ; "--out-summary"
         ; p "s.json"
         ])
  in
  let code = Sys.command cmd in
  if code <> 0
  then failwith (Printf.sprintf "mm13f exited %d on %s" code dir)
  else
    { holdings = read_file (p "o.tsv")
    ; exclusions = read_file (p "x.jsonl")
    ; summary = read_file (p "s.json")
    }
;;

let run_pipeline ?splits ~submissions ~holdings () =
  let h = Buffer.create 4096
  and x = Buffer.create 4096
  and s = Buffer.create 4096 in
  Pipeline13f.run
    ?splits
    ~submissions
    ~holdings
    { holdings = Buffer.add_string h
    ; exclusions = Buffer.add_string x
    ; summary = Buffer.add_string s
    };
  { holdings = Buffer.contents h
  ; exclusions = Buffer.contents x
  ; summary = Buffer.contents s
  }
;;

let with_file path f =
  In_channel.with_open_text path (fun ic -> f (Thirteenf.source_of_channel ic))
;;

let lines s = List.filter (( <> ) "") (String.split_on_char '\n' s)

(* Exclusions as a sorted multiset with the input line number dropped: what a reordering may change. *)
let exclusions_without_lines s =
  lines s
  |> List.map (fun l ->
    match Yojson.Safe.from_string l with
    | `Assoc kv -> Yojson.Safe.to_string (`Assoc (List.remove_assoc "line" kv))
    | j -> Yojson.Safe.to_string j)
  |> List.sort compare
;;

let generate ?crlf ?bom cfg =
  let d = tmp_dir () in
  ignore (Synth13f.write_files ?crlf ?bom cfg d);
  d
;;

(* Configurations whose outputs are pinned below. *)
let g1 =
  { Synth13f.seed = 1
  ; managers = 300
  ; quarters = 6
  ; mean_rows = 40
  ; max_rows = 2_000
  ; cusips = 5_003
  ; anomalies = true
  ; amendment_overflow = false
  }
;;

let g2 = { g1 with seed = 7; managers = 200; quarters = 4; anomalies = false }

(* Anomalies with amendment numbers too large for an int (out of range at 1508ee6). *)
let g3 = { g1 with seed = 3; managers = 200; quarters = 4; amendment_overflow = true }

let chain n =
  let d = tmp_dir () in
  Synth13f.write_amendment_chain n d;
  d
;;

(* One holdings report whose [n] rows are crafted by [row i] (fields after the accession). *)
let single_filing n row =
  let d = tmp_dir () in
  let acc = "0009999999-25-000001" in
  write_file
    (Filename.concat d "submissions.tsv")
    (String.concat
       "\n"
       [ "ACCESSION_NUMBER\tFILING_DATE\tSUBMISSIONTYPE\tCIK\tPERIODOFREPORT\tISAMENDMENT\tAMENDMENTNO\tAMENDMENTTYPE\tREPORTTYPE"
       ; acc ^ "\t14-FEB-2025\t13F-HR\t1000001\t31-DEC-2024\tN\t\t\t13F HOLDINGS REPORT"
       ]
     ^ "\n");
  Out_channel.with_open_bin (Filename.concat d "holdings.tsv") (fun oc ->
    Out_channel.output_string
      oc
      "ACCESSION_NUMBER\tINFOTABLE_SK\tNAMEOFISSUER\tTITLEOFCLASS\tCUSIP\tSSHPRNAMT\tSSHPRNAMTTYPE\tPUTCALL\tINVESTMENTDISCRETION\tOTHERMANAGER\n";
    for i = 1 to n do
      Out_channel.output_string oc (acc ^ "\t" ^ row i ^ "\n")
    done);
  d
;;

(* Every row at one position (same CUSIP, option, discretion, managers, share type) with its own share count. *)
let one_position i =
  Printf.sprintf "%d\tEXAMPLE ONE INC\tCOM\tAAAAAAAA8\t%d\tSH\t\tSOLE\t" i i
;;

(* One CUSIP under a different class title on every row, at distinct positions. *)
let many_titles i =
  Printf.sprintf
    "%d\tEXAMPLE ONE INC\tCLASS %d\tAAAAAAAA8\t100\tSH\t\tSOLE\t%d"
    i
    i
    ((i mod 9000) + 1)
;;

(* sha256 of (holdings, exclusions, summary) written by mm13f at bf569e7 (PR 20's head, before the 20G changes)
   for the inputs above. A change here means the output changed: update only when that is intended. *)
let pinned =
  [ ( "g1"
    , ( "f1b492708fc98155421e7d2f3aa56aaad972f38be3578319ad15aaa2f178974f"
      , "95351cd1dcda488eb374f7771a6a91a1e94d0d5513f0ee7dcf60c60c9229c789"
      , "4f7d51d598c4854e429d0fd9aada9b162720b391a6445ee88277d6ff7293ec41" ) )
  ; ( "g2"
    , ( "57d6722733ed8127c5345468d1dd89898c6edb0a142d0fa5b38a91f5d3e0ec09"
      , "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
      , "744e79b589f4d71130172d33b01e7311ecb58bfa71cbdad2c9574c6a157dafbc" ) )
  ; ( "one_position"
    , ( "43e6719f3090eada26311c96d7a52d8070cdaee57309f9dbe6f613c320eab313"
      , "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
      , "3a9f6a8284586353042f8b62d9c4bf9ffb8bb76e165c20b0dc1be5e41a35187f" ) )
  ; ( "many_titles"
    , ( "632cbe575df29aac8829e2785a3e0eb129ad04c7cc5e72f946ece39add33dd61"
      , "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
      , "0abbe89ff9d4dc3268290c570d60e6ab928a472e38d80c6e590556317c488c42" ) )
  ]
;;

(* The same, for inputs that bf569e7 could not load: taken from mm13f at 1508ee6 (PR 20 after its fix for oversized
   amendment numbers), before the 20G change to the amendment checks. *)
let pinned_1508ee6 =
  [ ( "g3"
    , ( "6d7424462f5ce8c91c026a0a22e2af4eb0a5d46cafcdf37af0a6cd090e2ade5a"
      , "e77c467968725b9c8aac7c7b1152bf0097f31bf36f2fa2138d8b2646c0a3804c"
      , "9413ff3d1cdd4ba1b203dc7fa422b3a2747204582d600aedf2fff32275fbf4e2" ) )
  ; ( "chain"
    , ( "32ab8304c48c88d67886567fbed713eefcf5d9bbe050d41e7a0a1f8a0429a86a"
      , "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
      , "74910e353e7981a66616feb4021db2416fde7ad7f3dc10b3175a49ca7864c0d2" ) )
  ]
;;

let check_pinned ?(at = "bf569e7") name o =
  let h, x, s = digests o in
  let eh, ex, es = List.assoc name (if at = "bf569e7" then pinned else pinned_1508ee6) in
  expect (Printf.sprintf "%s: holdings bytes as at %s" name at) (h = eh);
  expect (Printf.sprintf "%s: exclusions bytes as at %s" name at) (x = ex);
  expect (Printf.sprintf "%s: summary bytes as at %s" name at) (s = es);
  if (h, x, s) <> (eh, ex, es) then Printf.eprintf "     %s now: %s %s %s\n%!" name h x s
;;

let json_field path j = List.fold_left (fun j k -> Yojson.Safe.Util.member k j) j path

let () =
  (* --- The generator is deterministic and its two pull sources match its files. --------------------------- *)
  let d1 = generate g1 in
  let d1' = generate g1 in
  let read d n = read_file (Filename.concat d n) in
  List.iter
    (fun n -> expect ("generator: same config, same " ^ n) (read d1 n = read d1' n))
    [ "submissions.tsv"; "holdings.tsv"; "splits.tsv" ];
  let other = generate { g1 with seed = 2 } in
  expect
    "generator: another seed, other holdings"
    (read other "holdings.tsv" <> read d1 "holdings.tsv");
  let drain src =
    let b = Buffer.create 4096 in
    let rec go () =
      match src () with
      | None -> Buffer.contents b
      | Some l ->
        Buffer.add_string b l;
        Buffer.add_char b '\n';
        go ()
    in
    go ()
  in
  expect
    "generator: submission source equals the file"
    (drain (Synth13f.submission_source g1) = read d1 "submissions.tsv");
  expect
    "generator: holding source equals the file"
    (drain (Synth13f.holding_source g1) = read d1 "holdings.tsv");
  (* --- The pipeline is mm13f: the same bytes from the executable, from files, and from the generator. -------- *)
  let o1 = run_mm13f d1 in
  let from_files =
    with_file (Filename.concat d1 "submissions.tsv") (fun submissions ->
      with_file (Filename.concat d1 "holdings.tsv") (fun holdings ->
        with_file (Filename.concat d1 "splits.tsv") (fun splits ->
          run_pipeline ~splits ~submissions ~holdings ())))
  in
  let in_process =
    run_pipeline
      ~splits:(Thirteenf.source_of_string (read d1 "splits.tsv"))
      ~submissions:(Synth13f.submission_source g1)
      ~holdings:(Synth13f.holding_source g1)
      ()
  in
  expect "pipeline: files give mm13f's bytes" (from_files = o1);
  expect "pipeline: generator sources give mm13f's bytes" (in_process = o1);
  check_pinned "g1" o1;
  (* --- Coverage: the anomaly run reaches every flag (split_unchecked needs no calendar) and these reasons. ----- *)
  let summary = Yojson.Safe.from_string o1.summary in
  let flag_count f =
    match json_field [ "flags"; f ] summary with
    | `Int n -> n
    | _ -> 0
  in
  List.iter
    (fun f -> expect ("coverage: flag " ^ f) (flag_count f > 0))
    [ "unknown_receipt"
    ; "availability_tie"
    ; "simultaneous_filing"
    ; "amendment"
    ; "amendment_ambiguous"
    ; "amendment_without_prior_original"
    ; "multiple_originals"
    ; "report_type_mismatch"
    ; "period_mismatch"
    ; "period_not_quarter_end"
    ; "duplicate_submission_row"
    ; "cusip_check_digit"
    ; "cusip_placeholder"
    ; "duplicate_row"
    ; "duplicate_key"
    ; "duplicate_row_id"
    ; "identity_conflict"
    ; "other_manager_unparsed"
    ; "split_uncertain"
    ];
  let reasons_of o =
    List.sort_uniq
      compare
      (List.map
         (fun l -> json_field [ "reason" ] (Yojson.Safe.from_string l))
         (lines o.exclusions))
  in
  let reasons = reasons_of o1 in
  List.iter
    (fun r -> expect ("coverage: exclusion " ^ r) (List.mem (`String r) reasons))
    [ "malformed_row"
    ; "bad_accession"
    ; "bad_cik"
    ; "filed_before_period_end"
    ; "acceptance_inconsistent"
    ; "receipt_inconsistent"
    ; "report_type_unsupported"
    ; "conflicting_submission_rows"
    ; "unknown_accession"
    ; "submission_excluded"
    ; "holdings_on_notice"
    ; "cusip_malformed"
    ; "shares_malformed"
    ; "share_type_malformed"
    ; "put_call_malformed"
    ; "discretion_malformed"
    ; "split_malformed"
    ];
  (* A clean run without a calendar: nothing excluded, every row split_unchecked. *)
  let d2 = generate g2 in
  let o2 = run_mm13f ~splits:false d2 in
  check_pinned "g2" o2;
  let s2 = Yojson.Safe.from_string o2.summary in
  expect "clean: no exclusions" (o2.exclusions = "");
  expect
    "clean: every accepted row is split_unchecked"
    (json_field [ "flags"; "split_unchecked" ] s2 = json_field [ "holdings_accepted" ] s2);
  (* Oversized amendment numbers: excluded with their own reason, the rest as before. *)
  let d3 = generate g3 in
  let o3 = run_mm13f d3 in
  check_pinned ~at:"1508ee6" "g3" o3;
  expect
    "coverage: exclusion amendment_number_out_of_range"
    (List.mem (`String "amendment_number_out_of_range") (reasons_of o3));
  expect
    "g3: generator sources give mm13f's bytes"
    (run_pipeline
       ~splits:(Thirteenf.source_of_string (read d3 "splits.tsv"))
       ~submissions:(Synth13f.submission_source g3)
       ~holdings:(Synth13f.holding_source g3)
       ()
     = o3);
  (* --- Line ends and a byte-order mark change nothing. -------------------------------------------------------- *)
  let crlf = generate ~crlf:true ~bom:true g1 in
  expect "CR LF and BOM: the same bytes out" (run_mm13f crlf = o1);
  (* --- Reordering: submission rows in reverse, holdings accession groups in reverse. -------------------------- *)
  let reversed_submissions =
    let d = tmp_dir () in
    (match lines (read d1 "submissions.tsv") with
     | header :: rows ->
       write_file
         (Filename.concat d "submissions.tsv")
         (String.concat "\n" (header :: List.rev rows) ^ "\n")
     | [] -> ());
    List.iter
      (fun n -> write_file (Filename.concat d n) (read d1 n))
      [ "holdings.tsv"; "splits.tsv" ];
    run_mm13f d
  in
  expect
    "submissions reversed: holdings bytes"
    (reversed_submissions.holdings = o1.holdings);
  expect "submissions reversed: summary bytes" (reversed_submissions.summary = o1.summary);
  expect
    "submissions reversed: the same exclusions"
    (exclusions_without_lines reversed_submissions.exclusions
     = exclusions_without_lines o1.exclusions);
  let reversed_groups =
    let d = tmp_dir () in
    (match lines (read d1 "holdings.tsv") with
     | header :: rows ->
       let acc l = List.hd (String.split_on_char '\t' l) in
       let groups =
         List.fold_left
           (fun gs l ->
              match gs with
              | (a, ls) :: tl when a = acc l -> (a, l :: ls) :: tl
              | _ -> (acc l, [ l ]) :: gs)
           []
           rows
       in
       (* [groups] is already in reverse input order; each group's rows are reversed back. *)
       write_file
         (Filename.concat d "holdings.tsv")
         (String.concat
            "\n"
            (header :: List.concat_map (fun (_, ls) -> List.rev ls) groups)
          ^ "\n")
     | [] -> ());
    List.iter
      (fun n -> write_file (Filename.concat d n) (read d1 n))
      [ "submissions.tsv"; "splits.tsv" ];
    run_mm13f d
  in
  expect
    "groups reversed: the same holdings rows"
    (List.sort compare (lines reversed_groups.holdings)
     = List.sort compare (lines o1.holdings));
  expect "groups reversed: summary bytes" (reversed_groups.summary = o1.summary);
  expect
    "groups reversed: the same exclusions"
    (exclusions_without_lines reversed_groups.exclusions
     = exclusions_without_lines o1.exclusions);
  (* --- Crafted filings that once took quadratic time; small ones pinned, large ones timed. ------------------- *)
  check_pinned "one_position" (run_mm13f ~splits:false (single_filing 3_000 one_position));
  check_pinned "many_titles" (run_mm13f ~splits:false (single_filing 3_000 many_titles));
  let timed name n row =
    let d = single_filing n row in
    let t0 = Unix.gettimeofday () in
    let o = run_mm13f ~splits:false d in
    let dt = Unix.gettimeofday () -. t0 in
    (* At bf569e7 these took about 100 s (one position) and 70 s (titles); linear work is about a second. *)
    expect (Printf.sprintf "%s: %d rows in %.1f s (limit 20 s)" name n dt) (dt < 20.);
    expect (name ^ ": every row accepted") (List.length (lines o.holdings) = n + 1)
  in
  timed "one position" 80_000 one_position;
  timed "many titles" 80_000 many_titles;
  (* One CIK and period amended many times over: the amendment checks compare within the group. *)
  check_pinned ~at:"1508ee6" "chain" (run_mm13f (chain 3_000));
  let t0 = Unix.gettimeofday () in
  let o = run_mm13f (chain 50_000) in
  let dt = Unix.gettimeofday () -. t0 in
  (* At 1508ee6 this took about 45 s; after the change, about a second. *)
  expect
    (Printf.sprintf "amendment chain: 50000 filings in %.1f s (limit 20 s)" dt)
    (dt < 20.);
  expect
    "amendment chain: one row per filing out"
    (List.length (lines o.holdings) = 50_001);
  (* --- Bounded memory: eight times the rows over the same filings leaves the peak heap where it was. -------- *)
  let bench args =
    let out = Filename.temp_file "bench13f" ".json" in
    let code =
      Sys.command
        (Filename.quote_command "./bench13f.exe" ~stdout:out ("--no-splits" :: args))
    in
    let j = Yojson.Safe.from_file out in
    Sys.remove out;
    if code <> 0 then failwith "bench13f failed";
    j
  in
  let base =
    [ "--managers"; "150"; "--quarters"; "4"; "--max-rows"; "1500"; "--cusips"; "3001" ]
  in
  let small = bench ("--mean-rows" :: "50" :: base)
  and large = bench ("--mean-rows" :: "400" :: base) in
  let num path j = Yojson.Safe.Util.to_number (json_field path j) in
  let peak = num [ "heap_mib_peak" ] in
  let rows j = num [ "holdings_out_lines" ] j in
  expect
    "memory: the large run has at least five times the rows"
    (rows large > 5. *. rows small);
  expect
    (Printf.sprintf
       "memory: peak heap %.1f MiB for %.0f rows against %.1f MiB for %.0f"
       (peak large)
       (rows large)
       (peak small)
       (rows small))
    (peak large <= (1.5 *. peak small) +. 8.);
  (* --- The generator never overwrites: one existing name refuses the whole write, library and CLI. ---------- *)
  let refuses name existing write =
    let d = tmp_dir () in
    let p n = Filename.concat d n in
    write_file (p existing) "real data\n";
    let raised =
      match write d with
      | _ -> false
      | exception Sys_error _ -> true
    in
    expect (name ^ ": raises Sys_error") raised;
    expect (name ^ ": existing file untouched") (read_file (p existing) = "real data\n");
    expect
      (name ^ ": nothing else written")
      (List.for_all
         (fun n -> n = existing || not (Sys.file_exists (p n)))
         [ "submissions.tsv"; "holdings.tsv"; "splits.tsv" ])
  in
  let small_cfg = { g1 with managers = 2; quarters = 1 } in
  refuses "write_files" "holdings.tsv" (fun d ->
    ignore (Synth13f.write_files small_cfg d));
  refuses "write_files" "splits.tsv" (fun d -> ignore (Synth13f.write_files small_cfg d));
  refuses "write_amendment_chain" "submissions.tsv" (Synth13f.write_amendment_chain 10);
  refuses "write_amendment_chain" "splits.tsv" (Synth13f.write_amendment_chain 10);
  let d = tmp_dir () in
  write_file (Filename.concat d "splits.tsv") "real data\n";
  let gen args =
    Sys.command
      (Filename.quote_command
         "./gen13f.exe"
         ~stdout:Filename.null
         ~stderr:Filename.null
         ([ "--out"; d ] @ args))
  in
  expect
    "gen13f: exits 2 on an existing file"
    (gen [ "--managers"; "2"; "--quarters"; "1" ] = 2);
  expect
    "gen13f --amendment-chain: exits 2 on an existing file"
    (gen [ "--amendment-chain"; "10" ] = 2);
  expect
    "gen13f: existing file untouched, nothing else written"
    (read_file (Filename.concat d "splits.tsv") = "real data\n"
     && not (Sys.file_exists (Filename.concat d "submissions.tsv")));
  finish ()
;;

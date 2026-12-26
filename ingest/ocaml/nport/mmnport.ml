(* mmnport: the N-PORT holdings ledger from the command line. Offline and price-free. wiki/systems/nport-ledger.md *)

open Nport_io

let usage =
  {|mmnport schema ARCHIVE                     header lines against the assumed layout (exit 3 when it differs)
mmnport ingest --ledger DIR [--series FILE] [--receipts FILE] [--budget-mib N] ARCHIVE...
mmnport verify --ledger DIR                recompute every hash
mmnport asof   --ledger DIR --at TIME [--latest] [--out FILE]
                                           holdings public at TIME (a date, usable the next day, or a UTC second)
mmnport funds  --ledger DIR --at TIME [--out FILE]
                                           one row per visible report: age, gaps and closures
Exit codes: 0 done, 2 refused or bad arguments, 3 the layout differs from the assumed one.|}
;;

let peak_rss_kib () =
  In_channel.with_open_text "/proc/self/status" (fun ic ->
    let rec go () =
      match In_channel.input_line ic with
      | None -> `Null
      | Some l when String.starts_with ~prefix:"VmHWM:" l ->
        `Int (Scanf.sscanf l "VmHWM: %d kB" Fun.id)
      | Some _ -> go ()
    in
    go ())
;;

let print j = print_endline (Yojson.Safe.pretty_to_string j)

let coverage_json (c : Nport_ledger.coverage) =
  `Assoc
    [ "series", `Int c.series
    ; "snapshots", `Int c.snapshots
    ; "filings_not_yet_public", `Int c.hidden
    ; "superseded", `Int c.superseded
    ; "conflicts", `Int c.conflicts
    ; "clock_conflicts", `Int c.clock_conflicts
    ; "missing_quarters", `Int c.missing_quarters
    ; "reports_under_a_quarter_apart", `Int c.under_a_quarter
    ; "closed", `Int c.closed
    ; "vanished", `Int c.vanished
    ; "peak_rss_kib", peak_rss_kib ()
    ]
;;

let shares n =
  if n mod 1_000_000 = 0
  then string_of_int (n / 1_000_000)
  else Printf.sprintf "%d.%06d" (n / 1_000_000) (n mod 1_000_000)
;;

let run args =
  let ledger = ref ""
  and series = ref ""
  and receipts = ref ""
  and at = ref ""
  and out = ref ""
  and budget = ref 48
  and latest = ref false
  and rest = ref [] in
  let command = if Array.length args > 1 then args.(1) else "" in
  let spec =
    [ "--ledger", Arg.Set_string ledger, ""
    ; "--series", Arg.Set_string series, ""
    ; "--receipts", Arg.Set_string receipts, ""
    ; "--at", Arg.Set_string at, ""
    ; "--out", Arg.Set_string out, ""
    ; "--budget-mib", Arg.Set_int budget, ""
    ; "--latest", Arg.Set latest, ""
    ]
  in
  (try Arg.parse_argv ~current:(ref 1) args spec (fun a -> rest := a :: !rest) usage with
   | Arg.Bad _ | Arg.Help _ -> refuse "bad arguments\n%s" usage);
  let opt r = if !r = "" then None else Some !r in
  let need name r = if !r = "" then refuse "%s is needed\n%s" name usage else !r in
  let clock () = known_at ~name:"--at" ~line:0 (need "--at" at) in
  let output header f =
    match opt out with
    | None ->
      print_endline header;
      f print_endline
    | Some p ->
      if Sys.file_exists p then refuse "%s already exists" p;
      let w = create p in
      write_line w header;
      let r = f (write_line w) in
      ignore (finish w);
      r
  in
  match command, List.rev !rest with
  | "schema", [ a ] ->
    let ok, j = Nport_ingest.schema a in
    print j;
    if not ok then exit 3
  | "ingest", (_ :: _ as archives) ->
    if !budget < 1 || !budget > 4096 then refuse "--budget-mib must be 1 to 4096";
    List.iter
      (fun a ->
         let m =
           Nport_ingest.run
             ?series:(opt series)
             ?receipts:(opt receipts)
             ~budget:(!budget * 1024 * 1024)
             ~ledger:(need "--ledger" ledger)
             a
         in
         print (`Assoc [ "manifest", m; "peak_rss_kib", peak_rss_kib () ]))
      archives
  | "verify", [] ->
    let l = Nport_ledger.open_dir (need "--ledger" ledger) in
    Nport_ledger.verify l;
    print (`Assoc [ "segments", `Int (Nport_ledger.segments l); "verified", `Bool true ])
  | "asof", [] ->
    let l = Nport_ledger.open_dir (need "--ledger" ledger) in
    let at = clock () in
    let cov =
      output
        "series\treport_date\taccession\tknown_at\tbasis\tclock_conflict\treading\tof_readings\tunreadable_rows\tsecurity\tshares\tlots"
        (fun put ->
           let readings (s : Nport_ledger.snapshot) =
             let all =
               (s.filing, s.holdings)
               :: List.map
                    (fun (v : Nport_ledger.version) -> v.v_filing, v.v_holdings)
                    s.alternatives
             in
             List.mapi (fun i (f, h) -> i + 1, List.length all, f, h) all
           in
           let one (i, n, (f : Nport_ledger.filing), holdings) =
             let head =
               String.concat
                 "\t"
                 [ f.series
                 ; f.report_date
                 ; f.accession
                 ; Thirteenf.iso_of_utc f.known_at
                 ; Nport_ledger.basis_code f.basis
                 ; (if f.clock_conflict = "" then "none" else f.clock_conflict)
                 ; string_of_int i
                 ; string_of_int n
                 ; string_of_int f.unreadable_rows
                 ]
             in
             Array.iter
               (fun (h : Nport_ledger.holding) ->
                  put
                    (Printf.sprintf
                       "%s\t%s\t%s\t%d"
                       head
                       h.security
                       (shares h.shares)
                       h.lots))
               holdings
           in
           if !latest
           then
             Nport_ledger.iter_latest l ~at (fun s ~age_days:_ ->
               List.iter one (readings s))
           else Nport_ledger.iter_as_of l ~at (fun s -> List.iter one (readings s)))
    in
    prerr_endline (Yojson.Safe.to_string (coverage_json cov))
  | "funds", [] ->
    let l = Nport_ledger.open_dir (need "--ledger" ledger) in
    let at = clock () in
    let previous = ref ("", "") in
    let cov =
      output
        "series\treport_date\taccession\tfiled\tknown_at\tamendment\tfinal_filing\treadings\tclock_conflict\tsecurities\tdays_since_previous\tage_days"
        (fun put ->
           Nport_ledger.iter_as_of l ~at (fun s ->
             let f = s.filing in
             put
               (String.concat
                  "\t"
                  [ f.series
                  ; f.report_date
                  ; f.accession
                  ; f.filed
                  ; Thirteenf.iso_of_utc f.known_at
                  ; string_of_bool f.amendment
                  ; string_of_bool f.final_filing
                  ; string_of_int (1 + List.length s.alternatives)
                  ; (if f.clock_conflict = "" then "none" else f.clock_conflict)
                  ; string_of_int (Array.length s.holdings)
                  ; (if fst !previous = f.series
                     then string_of_int (days_between (snd !previous) f.report_date)
                     else "?")
                  ; string_of_int (days_between f.report_date (eastern_date at))
                  ]);
             previous := f.series, f.report_date))
    in
    prerr_endline (Yojson.Safe.to_string (coverage_json cov))
  | _ -> refuse "%s" usage
;;

let () =
  match run Sys.argv with
  | () -> ()
  | exception (Refused m | Sys_error m) ->
    prerr_endline ("refused: " ^ m);
    exit 2
;;

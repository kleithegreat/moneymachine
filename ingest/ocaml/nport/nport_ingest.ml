(* See nport_ingest.mli. *)

module T = Thirteenf
module S = Nport_schema
open Nport_io

let public_delay_days = 60

let filing_columns =
  [ "accession"
  ; "cik"
  ; "registrant"
  ; "series"
  ; "series_name"
  ; "amendment"
  ; "report_date"
  ; "fiscal_end"
  ; "filed"
  ; "accepted_at"
  ; "known_at"
  ; "basis"
  ; "clock_conflict"
  ; "final_filing"
  ; "rows"
  ; "unreadable_rows"
  ; "content"
  ]
;;

type filing =
  { accession : string
  ; cik : string
  ; registrant : string
  ; series : string
  ; series_name : string
  ; amendment : bool
  ; report_date : string
  ; fiscal_end : string
  ; filed : string
  ; accepted_at : string
  ; known_at : int
  ; receipt : bool
  ; clock_conflict : string (* "" when the stated clocks agree *)
  ; final : bool
  ; mutable rank : int
  ; mutable unreadable : int
  }

module Count = struct
  type t = (string, int) Hashtbl.t

  let make () : t = Hashtbl.create 32
  let add t k = Hashtbl.replace t k (1 + Option.value ~default:0 (Hashtbl.find_opt t k))

  let json t =
    `Assoc (List.sort compare (Hashtbl.fold (fun k n acc -> (k, `Int n) :: acc) t []))
  ;;
end

let accession_ok a =
  String.length a = 20
  && a.[10] = '-'
  && a.[13] = '-'
  && String.for_all (fun c -> (c >= '0' && c <= '9') || c = '-') a
;;

let clean s = String.map (fun c -> if c < ' ' then ' ' else c) s

let read_series path =
  let tbl = Hashtbl.create 1024 in
  let _, sha =
    with_file path (fun next ->
      table ~name:"series list" ~need:[ "SERIES" ] ~want:[] next (fun line get _ ->
        if get "SERIES" = "" then refuse "series list line %d: blank" line;
        Hashtbl.replace tbl (get "SERIES") ()))
  in
  if Hashtbl.length tbl = 0 then refuse "series list: empty";
  tbl, sha
;;

let read_receipts path =
  let tbl = Hashtbl.create 1024 in
  let _, sha =
    with_file path (fun next ->
      table
        ~name:"receipts"
        ~need:[ "ACCESSION_NUMBER"; "ACCEPTED_AT"; "PUBLIC_AT" ]
        ~want:[]
        next
        (fun line get ok ->
           let a = get "ACCESSION_NUMBER" in
           if (not ok) || not (accession_ok a)
           then refuse "receipts line %d: malformed row" line;
           if Hashtbl.mem tbl a then refuse "receipts line %d: repeated accession" line;
           let time c =
             match get c with
             | "" -> None
             | s when String.length s = 10 ->
               refuse "receipts line %d: %s needs a time, not a date" line c
             | s -> Some (known_at ~name:"receipts" ~line s)
           in
           let accepted = time "ACCEPTED_AT"
           and public = time "PUBLIC_AT" in
           Hashtbl.replace tbl a (accepted, public)))
  in
  tbl, sha
;;

(* CUSIP: nine letters or digits, not all one character (000000000 is filed for "none"). *)
let cusip raw =
  let s = String.uppercase_ascii raw in
  if
    String.length s = 9
    && String.for_all (fun c -> (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z')) s
    && String.exists (fun c -> c <> s.[0]) s
  then Some s
  else None
;;

(* A US or Canadian ISIN carries the CUSIP, so one security does not get two names. *)
let of_isin raw =
  let s = String.uppercase_ascii raw in
  if
    String.length s = 12
    && String.for_all (fun c -> (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z')) s
    && s.[0] >= 'A'
    && s.[1] >= 'A'
    && s.[11] <= '9'
  then (
    match String.sub s 0 2 with
    | "US" | "CA" -> cusip (String.sub s 2 9)
    | _ -> Some s)
  else None
;;

(* When a filing may be used, whether a public receipt says so, and what is wrong with the stated clocks. Clocks that
   contradict each other date nothing: such a filing waits for the latest of them and stays marked. *)
let availability ~filed ~report_date ~accepted ~public =
  let start d = end_of_day (add_days d (-1)) in
  let floor = end_of_day (max filed (add_days report_date public_delay_days)) in
  let wrong =
    match accepted, public with
    | Some a, _ when a >= end_of_day filed -> "accepted_after_filing_date"
    | Some a, _ when a < start (add_days filed (-7)) -> "accepted_long_before_filing_date"
    | Some a, Some p when p < a -> "public_before_acceptance"
    | _, Some p when p < start filed -> "public_before_filing_date"
    | _ -> ""
  in
  match public with
  | Some p when wrong = "" -> p, true, ""
  | _ ->
    let later = Option.fold ~none:floor ~some:(max floor) in
    max (later accepted) (later public), false, wrong
;;

let segments ledger = Filename.concat ledger "segments"

let schema path =
  let archive = open_archive path in
  Fun.protect ~finally:(fun () -> close_archive archive)
  @@ fun () ->
  let ok = ref true in
  let one (m : S.member) =
    if not (has_member archive m.name)
    then (
      if m.required then ok := false;
      `Assoc
        [ "member", `String m.name; "present", `Bool false; "required", `Bool m.required ])
    else (
      let header, _ =
        read_member archive m.name (fun next -> Option.value ~default:"" (next ()))
      in
      let cols =
        List.map
          (fun c -> String.uppercase_ascii (String.trim c))
          (String.split_on_char '\t' header)
      in
      let strings l = `List (List.map (fun s -> `String s) l) in
      let missing = List.filter (fun c -> not (List.mem c cols)) in
      if missing m.need <> [] then ok := false;
      `Assoc
        [ "member", `String m.name
        ; "present", `Bool true
        ; "missing_needed", strings (missing m.need)
        ; "missing_optional", strings (missing m.want)
        ; ( "never_read"
          , strings (List.filter (fun c -> not (List.mem c (m.need @ m.want))) cols) )
        ])
  in
  let found = List.map one S.members in
  let others =
    List.filter
      (fun n -> not (List.exists (fun (m : S.member) -> m.name = n) S.members))
      (member_names archive)
  in
  ( !ok
  , `Assoc
      [ "matches", `Bool !ok
      ; "members", `List found
      ; "members_never_opened", `List (List.map (fun n -> `String n) others)
      ] )
;;

let rec rm_rf p =
  if Sys.file_exists p
  then
    if Sys.is_directory p
    then (
      Array.iter (fun f -> rm_rf (Filename.concat p f)) (Sys.readdir p);
      Sys.rmdir p)
    else Sys.remove p
;;

let mkdir p = if not (Sys.file_exists p) then Sys.mkdir p 0o755

let archive_id path =
  if Sys.is_directory path
  then (
    let archive = open_archive path in
    Digestif.SHA256.(
      to_hex
        (digest_string
           (String.concat
              "\n"
              (List.filter_map
                 (fun (m : S.member) ->
                    if has_member archive m.name
                    then
                      Some (m.name ^ " " ^ snd (read_member archive m.name (fun _ -> ())))
                    else None)
                 S.members)))))
  else sha256_file path
;;

let run ?series ?receipts ?(budget = 48 * 1024 * 1024) ~ledger path =
  if not (Sys.file_exists path) then refuse "%s does not exist" (Filename.basename path);
  let source = archive_id path in
  mkdir ledger;
  mkdir (segments ledger);
  let final_dir = Filename.concat (segments ledger) (String.sub source 0 16) in
  if Sys.file_exists final_dir
  then refuse "%s is already in the ledger" (Filename.basename path);
  let tmp =
    Filename.concat
      (segments ledger)
      (Printf.sprintf ".partial-%s-%d" (String.sub source 0 16) (Unix.getpid ()))
  in
  Sys.mkdir tmp 0o755;
  let archive = open_archive path in
  let old = Sys.signal Sys.sigpipe Sys.Signal_ignore in
  Fun.protect ~finally:(fun () ->
    Sys.set_signal Sys.sigpipe old;
    close_archive archive;
    rm_rf tmp)
  @@ fun () ->
  let wanted = Option.map read_series series in
  let receipts = Option.map read_receipts receipts in
  let left_out = Count.make ()
  and filings_out = Count.make ()
  and notes = Count.make () in
  let member_report = ref [] in
  let read (m : S.member) f =
    let (rows, ignored), sha =
      read_member archive m.name (fun next ->
        table ~name:m.name ~need:m.need ~want:m.want next f)
    in
    member_report
    := `Assoc
         [ "name", `String m.name
         ; "sha256", `String sha
         ; "rows", `Int rows
         ; "columns_never_read", `List (List.map (fun c -> `String c) ignored)
         ]
       :: !member_report
  in
  (* --- Filings: SUBMISSION joined to REGISTRANT and FUND_REPORTED_INFO on accession --- *)
  let one_per_accession what tbl a row =
    match Hashtbl.find_opt tbl a with
    | None -> Hashtbl.replace tbl a (Some row)
    | Some (Some r) when r = row -> Count.add notes (what ^ "_repeated")
    | Some _ -> Hashtbl.replace tbl a None (* two different rows: neither is chosen *)
  in
  let subs = Hashtbl.create 4096
  and regs = Hashtbl.create 4096
  and funds = Hashtbl.create 4096 in
  read S.submission (fun line get ok ->
    let a = get "ACCESSION_NUMBER" in
    let date c =
      match guarded_date ~name:S.submission.name ~line (get c) with
      | Ok d -> d
      | Error () -> ""
    in
    if (not ok) || not (accession_ok a)
    then Count.add filings_out "malformed_row"
    else
      one_per_accession
        "submission"
        subs
        a
        ( String.uppercase_ascii (get "SUB_TYPE")
        , date "FILING_DATE"
        , date "REPORT_DATE"
        , clean (get "REPORT_ENDING_PERIOD")
        , List.mem
            (String.uppercase_ascii (get "IS_LAST_FILING"))
            [ "Y"; "YES"; "TRUE"; "1" ] ));
  read S.registrant (fun _ get ok ->
    if ok
    then
      one_per_accession
        "registrant"
        regs
        (get "ACCESSION_NUMBER")
        (get "CIK", clean (get "REGISTRANT_NAME"))
    else Count.add notes "registrant_malformed_row");
  read S.fund (fun _ get ok ->
    if ok
    then
      one_per_accession
        "fund"
        funds
        (get "ACCESSION_NUMBER")
        (get "SERIES_ID", clean (get "SERIES_NAME"))
    else Count.add notes "fund_malformed_row");
  let filings = Hashtbl.create 4096 in
  let excluded = Hashtbl.create 64 in
  Hashtbl.iter
    (fun accession row ->
       let out why =
         Hashtbl.replace excluded accession ();
         Count.add filings_out why
       in
       match
         ( row
         , Hashtbl.find_opt regs accession
         , Option.value ~default:(Some ("", "")) (Hashtbl.find_opt funds accession) )
       with
       | None, _, _ -> out "conflicting_submission_rows"
       | _, None, _ -> out "no_registrant"
       | _, Some None, _ -> out "conflicting_registrant_rows"
       | _, _, None -> out "conflicting_fund_rows"
       | ( Some (form, filed, report_date, fiscal_end, final)
         , Some (Some (cik, registrant))
         , Some (sid, series_name) ) ->
         let digits =
           cik <> ""
           && String.length cik <= 10
           && String.for_all (fun c -> c >= '0' && c <= '9') cik
         in
         let series = if sid = "" then "CIK:" ^ cik else String.uppercase_ascii sid in
         if form <> "NPORT-P" && form <> "NPORT-P/A"
         then out "form_not_public_nport"
         else if filed = "" || report_date = ""
         then out "unreadable_date"
         else if report_date > filed
         then out "report_after_filing"
         else if not digits
         then out "unreadable_cik"
         else if
           match wanted with
           | Some (w, _) -> not (Hashtbl.mem w series)
           | None -> false
         then out "series_not_listed"
         else (
           let accepted, public =
             match receipts with
             | Some (r, _) ->
               Option.value ~default:(None, None) (Hashtbl.find_opt r accession)
             | None -> None, None
           in
           let known_at, receipt, clock_conflict =
             availability ~filed ~report_date ~accepted ~public
           in
           if clock_conflict <> "" then Count.add notes ("clock_" ^ clock_conflict);
           if known_at >= embargo
           then out "public_only_in_protected_window"
           else
             Hashtbl.replace
               filings
               accession
               { accession
               ; cik
               ; registrant
               ; series
               ; series_name
               ; amendment = form = "NPORT-P/A"
               ; report_date
               ; fiscal_end
               ; filed
               ; accepted_at =
                   (match accepted with
                    | Some t -> T.iso_of_utc t
                    | None -> "")
               ; known_at
               ; receipt
               ; clock_conflict
               ; final
               ; rank = 0
               ; unreadable = 0
               }))
    subs;
  (* An accession in two segments means overlapping archives. *)
  Array.iter
    (fun seg ->
       if seg.[0] <> '.'
       then (
         let f = Filename.concat (Filename.concat (segments ledger) seg) "filings.tsv" in
         ignore
           (with_file f (fun next ->
              table ~name:(seg ^ "/filings.tsv") ~need:[ "ACCESSION" ] ~want:[] next
              @@ fun _ get _ ->
              if Hashtbl.mem filings (get "ACCESSION")
              then refuse "accession %s is already in segment %s" (get "ACCESSION") seg))))
    (Sys.readdir (segments ledger));
  let ordered =
    List.sort
      (fun a b ->
         compare
           (a.series, a.report_date, a.known_at, a.amendment, a.filed, a.accession)
           (b.series, b.report_date, b.known_at, b.amendment, b.filed, b.accession))
      (Hashtbl.fold (fun _ f acc -> f :: acc) filings [])
  in
  List.iteri (fun i f -> f.rank <- i) ordered;
  (* --- Holdings --- *)
  let share = budget / 3 in
  let rows = Sort.create ~dir:tmp ~budget:share
  and unnamed = Sort.create ~dir:tmp ~budget:share
  and isins = Sort.create ~dir:tmp ~budget:share in
  let with_ids = has_member archive S.identifiers.name in
  let unread f why =
    f.unreadable <- f.unreadable + 1;
    Count.add left_out why
  in
  let row f security micro = Printf.sprintf "%08d\t%s\t%d" f.rank security micro in
  read S.holding (fun _ get ok ->
    match Hashtbl.find_opt filings (get "ACCESSION_NUMBER") with
    | None ->
      Count.add
        left_out
        (if Hashtbl.mem excluded (get "ACCESSION_NUMBER")
         then "filing_left_out"
         else "no_such_filing")
    | Some f ->
      let up c = String.uppercase_ascii (get c) in
      if not ok
      then unread f "malformed_row"
      else if not (List.mem (up "ASSET_CAT") [ "EC"; "EP" ])
      then Count.add left_out "not_equity"
      else if not (List.mem (up "DERIVATIVE_CAT") [ ""; "N/A" ])
      then Count.add left_out "derivative"
      else if up "UNIT" <> "NS"
      then Count.add left_out "not_in_shares"
      else if up "PAYOFF_PROFILE" <> "LONG"
      then Count.add left_out "not_long"
      else (
        match micro (get "BALANCE") with
        | None -> unread f "unreadable_balance"
        | Some (n, _) when n < 0 -> unread f "negative_long_balance"
        | Some (0, _) -> Count.add left_out "zero_balance"
        | Some (n, cut) ->
          if cut then Count.add notes "balance_cut_to_millionths";
          (match cusip (get "ISSUER_CUSIP") with
           | Some c -> Sort.add rows (row f c n)
           | None ->
             if with_ids && get "HOLDING_ID" <> ""
             then
               Sort.add
                 unnamed
                 (Printf.sprintf "%s\t%08d\t%d" (get "HOLDING_ID") f.rank n)
             else unread f "no_identifier")));
  let by_rank = Array.of_list ordered in
  if with_ids
  then (
    read S.identifiers (fun _ get ok ->
      let id = get "HOLDING_ID" in
      if ok && id <> ""
      then (
        match of_isin (get "IDENTIFIER_ISIN") with
        | Some s -> Sort.add isins (id ^ "\t" ^ s)
        | None -> ()));
    (* Merge join on HOLDING_ID through one more pass: "id TAB 0 TAB name" sorts before "id TAB 1 TAB row". *)
    let both = Sort.create ~dir:tmp ~budget:share in
    let tag c l =
      let i = String.index l '\t' in
      String.sub l 0 (i + 1) ^ c ^ String.sub l i (String.length l - i)
    in
    Sort.drain isins (fun l -> Sort.add both (tag "0" l));
    Sort.drain unnamed (fun l -> Sort.add both (tag "1" l));
    let id = ref ""
    and name = ref `None
    and seen = ref false in
    Sort.drain both (fun l ->
      match String.split_on_char '\t' l with
      | [ i; "0"; s ] ->
        if i <> !id
        then (
          id := i;
          name := `One s;
          seen := false)
        else if !name <> `One s
        then name := `Many
      | [ i; "1"; rank; n ] ->
        let f = by_rank.(int_of_string rank) in
        if i <> !id
        then (
          id := i;
          name := `None;
          seen := false);
        (match !name with
         | `One s when not !seen -> Sort.add rows (row f s (int_of_string n))
         | `One _ -> unread f "holding_id_repeated"
         | `Many -> unread f "conflicting_identifiers"
         | `None -> unread f "no_identifier");
        seen := true
      | _ -> assert false));
  (* --- Output: one row per security per filing, and a digest of each filing's holdings --- *)
  let hw = create (Filename.concat tmp "holdings.tsv") in
  write_line hw "filing\tsecurity\tshares_micro\tlots";
  let n_filings = Array.length by_rank in
  let counts = Array.make n_filings 0
  and digests = Array.make n_filings "" in
  let open Digestif.SHA256 in
  let ctx = ref empty
  and current = ref (-1)
  and pending = ref None
  and total = ref 0 in
  let put () =
    match !pending with
    | None -> ()
    | Some (rank, security, micro, lots) ->
      if rank <> !current
      then (
        if !current >= 0 then digests.(!current) <- to_hex (get !ctx);
        current := rank;
        ctx := empty);
      let body = Printf.sprintf "%s\t%d" security micro in
      ctx := feed_string (feed_string !ctx body) "\n";
      write_line hw (Printf.sprintf "%d\t%s\t%d" rank body lots);
      counts.(rank) <- counts.(rank) + 1;
      incr total
  in
  Sort.drain rows (fun l ->
    match String.split_on_char '\t' l with
    | [ rank; security; micro ] ->
      let rank = int_of_string rank
      and micro = int_of_string micro in
      (match !pending with
       | Some (r, s, m, lots) when r = rank && s = security ->
         if m > max_int - micro
         then refuse "filing %s: balance too large" by_rank.(r).accession;
         pending := Some (r, s, m + micro, lots + 1)
       | _ ->
         put ();
         pending := Some (rank, security, micro, 1))
    | _ -> assert false);
  put ();
  if !current >= 0 then digests.(!current) <- to_hex (get !ctx);
  let hsha, hbytes = finish hw in
  let fw = create (Filename.concat tmp "filings.tsv") in
  write_line fw (String.concat "\t" filing_columns);
  let yes b = if b then "1" else "0" in
  Array.iteri
    (fun i f ->
       write_line
         fw
         (String.concat
            "\t"
            [ f.accession
            ; f.cik
            ; f.registrant
            ; f.series
            ; f.series_name
            ; yes f.amendment
            ; f.report_date
            ; f.fiscal_end
            ; f.filed
            ; f.accepted_at
            ; T.iso_of_utc f.known_at
            ; (if f.receipt then "public_receipt" else "filing_day_floor")
            ; f.clock_conflict
            ; yes f.final
            ; string_of_int counts.(i)
            ; string_of_int f.unreadable
            ; (if digests.(i) = "" then "empty" else digests.(i))
            ]))
    by_rank;
  let fsha, fbytes = finish fw in
  let file name sha bytes =
    `Assoc [ "name", `String name; "sha256", `String sha; "bytes", `Int bytes ]
  in
  let sha_of = function
    | Some (_, s) -> `String s
    | None -> `Null
  in
  let opened = List.map (fun (m : S.member) -> m.name) S.members in
  let manifest =
    `Assoc
      [ "schema", `String "nport-segment/2"
      ; "source_sha256", `String source
      ; "source_name", `String (Filename.basename path)
      ; "series_list_sha256", sha_of wanted
      ; "receipts_sha256", sha_of receipts
      ; "public_delay_days", `Int public_delay_days
      ; "filings", `Int n_filings
      ; "holdings", `Int !total
      ; "filings_left_out", Count.json filings_out
      ; "holdings_left_out", Count.json left_out
      ; "notes", Count.json notes
      ; "members", `List (List.rev !member_report)
      ; ( "members_never_opened"
        , `List
            (List.filter_map
               (fun n -> if List.mem n opened then None else Some (`String n))
               (member_names archive)) )
      ; "files", `List [ file "filings.tsv" fsha fbytes; file "holdings.tsv" hsha hbytes ]
      ]
  in
  let mw = create (Filename.concat tmp "manifest.json") in
  write_line mw (Yojson.Safe.pretty_to_string manifest);
  ignore (finish mw);
  Sys.rename tmp final_dir;
  manifest
;;

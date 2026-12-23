(* See thirteenf_extract.mli. INFOTABLE is spooled once, already projected, with an index of contiguous accession
   runs; the output then copies the runs in accession order, so rows are never held in memory. *)

module T = Thirteenf

exception Refused of string

let refuse fmt = Printf.ksprintf (fun m -> raise (Refused m)) fmt

let dropped_holding_columns =
  [ "VALUE"; "VOTING_AUTH_SOLE"; "VOTING_AUTH_SHARED"; "VOTING_AUTH_NONE" ]
;;

let other_manager_columns =
  [ "SOURCE_TABLE"
  ; "ACCESSION_NUMBER"
  ; "SEQUENCENUMBER"
  ; "CIK"
  ; "FORM13FFILENUMBER"
  ; "CRDNUMBER"
  ; "NAME"
  ]
;;

type archive_report =
  { path : string
  ; sha256 : string option
  ; members : (string * string * int) list
  ; first_filed : string
  ; last_filed : string
  }

type report =
  { archives : archive_report list
  ; submissions : int
  ; holdings : int
  ; other_managers : int
  ; submissions_without_cover : int
  ; covers_without_submission : int
  ; malformed_cover_rows : int
  ; malformed_other_manager_rows : int
  ; malformed_holding_rows : int
  ; holdings_without_submission : int
  ; receipts_applied : int
  ; outputs : (string * string) list
  }

(* --- Members ------------------------------------------------------------------------------------------- *)

module H = Digestif.SHA256

let sha256_file path =
  In_channel.with_open_bin path (fun ic ->
    let buf = Bytes.create 65536 in
    let rec go ctx =
      match In_channel.input ic buf 0 65536 with
      | 0 -> H.to_hex (H.get ctx)
      | n -> go (H.feed_bytes ctx ~len:n buf)
    in
    go H.empty)
;;

(* Runs [f] on a member's lines (CR before LF and a leading byte-order mark dropped) and returns its result with
   the sha256 of the member's bytes. *)
let with_lines ic f =
  let ctx = ref H.empty in
  let buf = Bytes.create 65536 in
  let pos = ref 0
  and len = ref 0
  and eof = ref false
  and first = ref true in
  let line = Buffer.create 256 in
  let refill () =
    let n = In_channel.input ic buf 0 65536 in
    if n = 0
    then eof := true
    else (
      ctx := H.feed_bytes !ctx ~len:n buf;
      pos := 0;
      len := n)
  in
  let finish () =
    let s = Buffer.contents line in
    Buffer.clear line;
    let s =
      if String.ends_with ~suffix:"\r" s then String.sub s 0 (String.length s - 1) else s
    in
    if !first
    then (
      first := false;
      if String.starts_with ~prefix:"\xEF\xBB\xBF" s
      then String.sub s 3 (String.length s - 3)
      else s)
    else s
  in
  let rec next () =
    if !pos >= !len && not !eof then refill ();
    if !eof
    then if Buffer.length line = 0 then None else Some (finish ())
    else (
      match Bytes.index_from_opt buf !pos '\n' with
      | Some i when i < !len ->
        Buffer.add_subbytes line buf !pos (i - !pos);
        pos := i + 1;
        Some (finish ())
      | _ ->
        Buffer.add_subbytes line buf !pos (!len - !pos);
        pos := !len;
        next ())
  in
  let r = f next in
  while not !eof do
    refill ()
  done;
  r, H.to_hex (H.get !ctx)
;;

type archive =
  | Zip_file of string * Zip.in_file
  | Folder of string

let member_names =
  [ "SUBMISSION.TSV", true
  ; "COVERPAGE.TSV", true
  ; "INFOTABLE.TSV", true
  ; "OTHERMANAGER.TSV", false
  ; "OTHERMANAGER2.TSV", false
  ]
;;

let base_upper n = String.uppercase_ascii (Filename.basename n)

(* One member by base name; two of one name are refused rather than chosen between. *)
let find_member archive name =
  let all =
    match archive with
    | Zip_file (_, z) ->
      List.filter_map
        (fun (e : Zip.entry) ->
           if (not e.is_directory) && base_upper e.filename = name
           then Some (`Entry (z, e))
           else None)
        (Zip.entries z)
    | Folder d ->
      List.filter_map
        (fun f ->
           if base_upper f = name then Some (`File (Filename.concat d f)) else None)
        (List.sort compare (Array.to_list (Sys.readdir d)))
  in
  match all with
  | [] -> None
  | [ m ] -> Some m
  | _ -> refuse "two members named %s" name
;;

(* A ZIP entry is decompressed by a thread into a pipe, so no unpacked copy (which would hold VALUE) is written. *)
let read_member m f =
  match m with
  | `File p -> In_channel.with_open_bin p (fun ic -> with_lines ic f)
  | `Entry (z, e) ->
    let r, w = Unix.pipe ~cloexec:true () in
    let failed = ref None in
    let th =
      Thread.create
        (fun () ->
           let oc = Unix.out_channel_of_descr w in
           (try Zip.copy_entry_to_channel z e oc with
            | exn -> failed := Some exn);
           try close_out oc with
           | Sys_error _ as exn -> if !failed = None then failed := Some exn)
        ()
    in
    let ic = Unix.in_channel_of_descr r in
    let result =
      match with_lines ic f with
      | v -> Ok v
      | exception exn -> Error exn
    in
    close_in_noerr ic;
    Thread.join th;
    (match result, !failed with
     | Error exn, _ -> raise exn
     | Ok _, Some exn ->
       refuse "%s: %s" (Filename.basename e.filename) (Printexc.to_string exn)
     | Ok v, None -> v)
;;

(* --- Rows ---------------------------------------------------------------------------------------------- *)

let header name next =
  match next () with
  | None -> refuse "%s: empty" name
  | Some h ->
    let cols =
      List.map
        (fun c -> String.uppercase_ascii (String.trim c))
        (String.split_on_char '\t' h)
    in
    if List.length (List.sort_uniq compare cols) <> List.length cols
    then refuse "%s: a repeated column" name;
    cols
;;

let index name cols c =
  match List.find_index (( = ) c) cols with
  | Some i -> i
  | None -> refuse "%s: no column %s" name c
;;

let accession_shape a =
  String.length a = 20
  && a.[10] = '-'
  && a.[13] = '-'
  && String.for_all (fun c -> (c >= '0' && c <= '9') || c = '-') a
;;

let guard name line raw =
  match T.parse_date raw with
  | Some d when d >= T.embargo_start ->
    refuse
      "%s line %d: date in the protected forward window (on or after %s)"
      name
      line
      T.embargo_start
  | d -> d
;;

let submission_fields =
  [ "ACCESSION_NUMBER"; "FILING_DATE"; "SUBMISSIONTYPE"; "CIK"; "PERIODOFREPORT" ]
;;

let cover_fields =
  [ "REPORTCALENDARORQUARTER"
  ; "ISAMENDMENT"
  ; "AMENDMENTNO"
  ; "AMENDMENTTYPE"
  ; "REPORTTYPE"
  ; "FORM13FFILENUMBER"
  ; "CRDNUMBER"
  ]
;;

let receipt_fields = [ "ACCEPTANCE_DATETIME"; "RECEIVED_AT" ]
let submission_header = submission_fields @ cover_fields @ receipt_fields

(* mm13f's columns, INFOTABLE's order; FIGI is optional in the sets and in the output. *)
let holding_required, holding_optional = T.holding_columns

let fold_rows next f =
  let line = ref 1 in
  let rec go n =
    match next () with
    | None -> n
    | Some "" ->
      incr line;
      go n
    | Some l ->
      incr line;
      f !line (Array.of_list (String.split_on_char '\t' l));
      go (n + 1)
  in
  go 0
;;

let field a i = if i < Array.length a then String.trim a.(i) else ""

let report_to_json r =
  `Assoc
    [ ( "archives"
      , `List
          (List.map
             (fun a ->
                `Assoc
                  [ "name", `String a.path
                  ; ( "sha256"
                    , match a.sha256 with
                      | Some s -> `String s
                      | None -> `Null )
                  ; ( "members"
                    , `List
                        (List.map
                           (fun (n, s, rows) ->
                              `Assoc
                                [ "name", `String n
                                ; "sha256", `String s
                                ; "rows", `Int rows
                                ])
                           a.members) )
                  ; "first_filed", `String a.first_filed
                  ; "last_filed", `String a.last_filed
                  ])
             r.archives) )
    ; "submissions", `Int r.submissions
    ; "holdings", `Int r.holdings
    ; "other_managers", `Int r.other_managers
    ; "submissions_without_cover", `Int r.submissions_without_cover
    ; "covers_without_submission", `Int r.covers_without_submission
    ; "malformed_cover_rows", `Int r.malformed_cover_rows
    ; "malformed_other_manager_rows", `Int r.malformed_other_manager_rows
    ; "malformed_holding_rows", `Int r.malformed_holding_rows
    ; "holdings_without_submission", `Int r.holdings_without_submission
    ; "receipts_applied", `Int r.receipts_applied
    ; "outputs", `Assoc (List.map (fun (f, s) -> f, `String s) r.outputs)
    ]
;;

(* --- Run ----------------------------------------------------------------------------------------------- *)

let read_receipts path =
  let tbl = Hashtbl.create 1024 in
  In_channel.with_open_bin path (fun ic ->
    fst
      (with_lines ic (fun next ->
         let cols = header "receipts" next in
         List.iter
           (fun c ->
              if not (List.mem c ("ACCESSION_NUMBER" :: receipt_fields))
              then refuse "receipts: unknown column %s" c)
           cols;
         let ia = index "receipts" cols "ACCESSION_NUMBER" in
         let is = List.map (index "receipts" cols) receipt_fields in
         ignore
           (fold_rows next (fun line a ->
              let acc = field a ia in
              if Array.length a <> List.length cols || not (accession_shape acc)
              then refuse "receipts line %d: malformed row" line;
              if Hashtbl.mem tbl acc
              then refuse "receipts line %d: repeated accession" line;
              Hashtbl.replace tbl acc (List.map (field a) is))))));
  tbl
;;

let run ?receipts ~out paths =
  if paths = [] then refuse "no archive given";
  if not (Sys.file_exists out && Sys.is_directory out)
  then refuse "output directory %s does not exist" out;
  let outputs =
    [ "submissions.tsv"; "holdings.tsv"; "other_managers.tsv"; "extract.json" ]
  in
  List.iter
    (fun f ->
       if Sys.file_exists (Filename.concat out f) then refuse "%s already exists" f)
    outputs;
  let partial f = Filename.concat out (f ^ ".partial") in
  let spool = Filename.concat out "holdings.spool.partial" in
  let created = ref [] in
  let open_out_partial p =
    created := p :: !created;
    open_out_gen [ Open_wronly; Open_creat; Open_excl; Open_binary ] 0o644 p
  in
  let archives = ref [] in
  let old_sigpipe = Sys.signal Sys.sigpipe Sys.Signal_ignore in
  Fun.protect ~finally:(fun () ->
    Sys.set_signal Sys.sigpipe old_sigpipe;
    List.iter
      (function
        | Zip_file (_, z) -> Zip.close_in z
        | Folder _ -> ())
      !archives;
    List.iter
      (fun p ->
         try Sys.remove p with
         | Sys_error _ -> ())
      !created)
  @@ fun () ->
  archives
  := List.map
       (fun p ->
          if Sys.is_directory p
          then Folder p
          else (
            match Zip.open_in p with
            | z -> Zip_file (p, z)
            | exception (Zip.Error _ | End_of_file | Failure _ | Invalid_argument _) ->
              refuse "%s is not a readable ZIP" (Filename.basename p)))
       paths;
  let receipts = Option.map read_receipts receipts in
  let applied = ref 0 in
  (* accession -> submission fields; the archive index rejects one accession in two sets *)
  let subs : (string, int * string list list) Hashtbl.t = Hashtbl.create 16384 in
  let covers : (string, int * string list list) Hashtbl.t = Hashtbl.create 16384 in
  let others = ref [] in
  let bad_cover = ref 0
  and bad_other = ref 0
  and bad_holding = ref 0
  and n_holdings = ref 0 in
  let add what tbl k acc row =
    match Hashtbl.find_opt tbl acc with
    | None -> Hashtbl.replace tbl acc (k, [ row ])
    | Some (k', _) when k' <> k -> refuse "%s: accession %s is in two archives" what acc
    (* repeats inside one set stay: Thirteenf flags verbatim ones and excludes conflicting ones *)
    | Some (_, rows) -> Hashtbl.replace tbl acc (k, row :: rows)
  in
  let spool_oc = open_out_partial spool in
  let runs = ref [] in
  let holding_accs = Hashtbl.create 16384 in
  let columns = ref None in
  let archive_report k archive =
    let get name required =
      match find_member archive name with
      | Some m -> Some m
      | None -> if required then refuse "no member named %s" name else None
    in
    let first = ref ""
    and last = ref "" in
    let read name m =
      let label = String.lowercase_ascii (Filename.remove_extension name) in
      read_member m (fun next ->
        let cols = header label next in
        let width = List.length cols in
        let ix = index label cols in
        match name with
        | "SUBMISSION.TSV" ->
          let is = List.map ix submission_fields in
          let i_filed = ix "FILING_DATE"
          and i_period = ix "PERIODOFREPORT" in
          fold_rows next (fun line a ->
            (match guard label line (field a i_filed) with
             | Some d ->
               if !first = "" || d < !first then first := d;
               if d > !last then last := d
             | None -> ());
            ignore (guard label line (field a i_period));
            let row = List.map (field a) is in
            add label subs k (List.hd row) row)
        | "COVERPAGE.TSV" ->
          let ia = ix "ACCESSION_NUMBER"
          and is = List.map ix cover_fields in
          let need = List.fold_left max ia is in
          fold_rows next (fun _ a ->
            let acc = field a ia in
            if Array.length a <= need || not (accession_shape acc)
            then incr bad_cover
            else add label covers k acc (List.map (field a) is))
        | "OTHERMANAGER.TSV" | "OTHERMANAGER2.TSV" ->
          let table = Filename.remove_extension name in
          let ia = ix "ACCESSION_NUMBER" in
          let seq =
            if table = "OTHERMANAGER2" then Some (ix "SEQUENCENUMBER") else None
          in
          let is = List.map ix [ "CIK"; "FORM13FFILENUMBER"; "CRDNUMBER"; "NAME" ] in
          fold_rows next (fun line a ->
            let acc = field a ia in
            if Array.length a <> width || not (accession_shape acc)
            then incr bad_other
            else
              others
              := ( acc
                 , table
                 , k
                 , line
                 , (match seq with
                    | Some i -> field a i
                    | None -> "")
                   :: List.map (field a) is )
                 :: !others)
        | _ ->
          let keep =
            List.filter (fun c -> List.mem c cols) (holding_required @ holding_optional)
          in
          List.iter (fun c -> ignore (ix c)) holding_required;
          List.iter
            (fun c ->
               if not (List.mem c keep || List.mem c dropped_holding_columns)
               then refuse "%s: unknown column %s" label c)
            cols;
          (match !columns with
           | None -> columns := Some keep
           | Some k when k = keep -> ()
           | Some _ -> refuse "%s: archives carry different holding columns" label);
          let is = List.map ix keep in
          let ia = ix "ACCESSION_NUMBER" in
          let run_acc = ref ""
          and run_start = ref 0 in
          let close_run () =
            if !run_acc <> "" || pos_out spool_oc > !run_start
            then (
              runs
              := (!run_acc, List.length !runs, !run_start, pos_out spool_oc - !run_start)
                 :: !runs;
              run_start := pos_out spool_oc)
          in
          run_start := pos_out spool_oc;
          let first_row = ref true in
          let n =
            fold_rows next (fun _ a ->
              let acc = field a ia in
              if !first_row || acc <> !run_acc
              then (
                if not !first_row then close_run ();
                first_row := false;
                run_acc := acc;
                match Hashtbl.find_opt holding_accs acc with
                | Some k' when k' <> k ->
                  refuse "%s: accession %s is in two archives" label acc
                | _ -> Hashtbl.replace holding_accs acc k);
              incr n_holdings;
              if Array.length a <> width
              then (
                incr bad_holding;
                output_string spool_oc acc)
              else output_string spool_oc (String.concat "\t" (List.map (field a) is));
              output_char spool_oc '\n')
          in
          if not !first_row then close_run ();
          n)
    in
    let members =
      List.filter_map
        (fun (name, required) ->
           Option.map
             (fun m ->
                let rows, sha = read name m in
                name, sha, rows)
             (get name required))
        member_names
    in
    { path =
        Filename.basename
          (match archive with
           | Zip_file (p, _) | Folder p -> p)
    ; sha256 =
        (match archive with
         | Zip_file (p, _) -> Some (sha256_file p)
         | Folder _ -> None)
    ; members
    ; first_filed = !first
    ; last_filed = !last
    }
  in
  let reports = List.mapi archive_report !archives in
  close_out spool_oc;
  (* submissions *)
  let no_cover = ref 0 in
  let write name f =
    let oc = open_out_partial (partial name) in
    f oc;
    close_out oc
  in
  let sorted_keys tbl =
    List.sort compare (Hashtbl.fold (fun acc _ l -> acc :: l) tbl [])
  in
  let n_subs = ref 0 in
  write "submissions.tsv" (fun oc ->
    output_string oc (String.concat "\t" submission_header ^ "\n");
    List.iter
      (fun acc ->
         let _, rows = Hashtbl.find subs acc in
         let cover_rows =
           match Hashtbl.find_opt covers acc with
           | Some (_, l) -> List.rev l
           | None ->
             incr no_cover;
             [ List.map (fun _ -> "") cover_fields ]
         in
         let receipt =
           match Option.bind receipts (fun t -> Hashtbl.find_opt t acc) with
           | Some r ->
             incr applied;
             r
           | None -> List.map (fun _ -> "") receipt_fields
         in
         (* every pairing of repeated rows, so a conflict stays visible to Thirteenf *)
         List.iter
           (fun row ->
              List.iter
                (fun cover ->
                   incr n_subs;
                   output_string oc (String.concat "\t" (row @ cover @ receipt) ^ "\n"))
                cover_rows)
           (List.rev rows))
      (sorted_keys subs));
  (* holdings: runs in accession order, first run first *)
  write "holdings.tsv" (fun oc ->
    let cols = Option.value !columns ~default:holding_required in
    output_string oc (String.concat "\t" cols ^ "\n");
    In_channel.with_open_bin spool (fun ic ->
      let buf = Bytes.create 65536 in
      List.iter
        (fun (_, _, start, len) ->
           In_channel.seek ic (Int64.of_int start);
           let left = ref len in
           while !left > 0 do
             let n = In_channel.input ic buf 0 (min 65536 !left) in
             if n = 0 then refuse "holdings spool ended early";
             output oc buf 0 n;
             left := !left - n
           done)
        (List.sort (fun (a, i, _, _) (b, j, _, _) -> compare (a, i) (b, j)) !runs)));
  let others =
    List.sort
      (fun (a, t, k, l, _) (b, u, k', l', _) -> compare (a, t, k, l) (b, u, k', l'))
      !others
  in
  write "other_managers.tsv" (fun oc ->
    output_string oc (String.concat "\t" other_manager_columns ^ "\n");
    List.iter
      (fun (acc, table, _, _, fields) ->
         output_string oc (String.concat "\t" (table :: acc :: fields) ^ "\n"))
      others);
  let count_missing tbl =
    Hashtbl.fold (fun acc _ n -> if Hashtbl.mem subs acc then n else n + 1) tbl 0
  in
  let hashed =
    List.map
      (fun f -> f, sha256_file (partial f))
      [ "submissions.tsv"; "holdings.tsv"; "other_managers.tsv" ]
  in
  let report =
    { archives = reports
    ; submissions = !n_subs
    ; holdings = !n_holdings
    ; other_managers = List.length others
    ; submissions_without_cover = !no_cover
    ; covers_without_submission = count_missing covers
    ; malformed_cover_rows = !bad_cover
    ; malformed_other_manager_rows = !bad_other
    ; malformed_holding_rows = !bad_holding
    ; holdings_without_submission = count_missing holding_accs
    ; receipts_applied = !applied
    ; outputs = hashed
    }
  in
  write "extract.json" (fun oc ->
    output_string oc (Yojson.Safe.pretty_to_string (report_to_json report) ^ "\n"));
  List.iter (fun f -> Sys.rename (partial f) (Filename.concat out f)) outputs;
  report
;;

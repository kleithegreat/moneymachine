module T = Thirteenf
module C = Thirteenf_clock
module S = Thirteenf_clock_sources
module D = C.Dissemination

exception Refused of string

let refuse fmt = Printf.ksprintf (fun m -> raise (Refused m)) fmt

type export =
  | Live_receipts
  | Acceptance_as_if_public

type inputs =
  { submissions : string
  ; headers : string list
  ; api : string list
  ; index : string list
  ; log : string option
  ; zone : S.api_zone
  ; policy : C.Convert.policy option
  ; export : export option
  }

let policy_of_string s =
  let ( let* ) = Result.bind in
  let parts =
    List.map
      (fun p ->
         match String.index_opt p '=' with
         | Some i -> String.sub p 0 i, String.sub p (i + 1) (String.length p - i - 1)
         | None -> p, "")
      (String.split_on_char ',' s)
  in
  let* () =
    if List.sort compare (List.map fst parts) = [ "cutoff"; "delay"; "name"; "release" ]
    then Ok ()
    else Error "a policy is name=NAME,cutoff=HH:MM,release=HH:MM,delay=SECONDS"
  in
  let number s =
    if s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s
    then int_of_string_opt s
    else None
  in
  let clock k =
    let v = List.assoc k parts in
    let part i = number (String.sub v i 2) in
    let read () =
      match part 0, part 3 with
      | Some h, Some m when h < 24 && m < 60 -> Ok ((h * 3600) + (m * 60))
      | _ -> Error (k ^ " is not HH:MM")
    in
    if String.length v = 5 && v.[2] = ':' then read () else Error (k ^ " is not HH:MM")
  in
  let* cutoff = clock "cutoff" in
  let* release = clock "release" in
  let* delay =
    Option.to_result
      ~none:"delay is not a number of seconds"
      (number (List.assoc "delay" parts))
  in
  C.Convert.check_policy { name = List.assoc "name" parts; cutoff; release; delay }
;;

let sha256 s = Digestif.SHA256.(to_hex (digest_string s))

let clock_columns =
  [ "ACCESSION_NUMBER"
  ; "CIK"
  ; "SUBMISSIONTYPE"
  ; "PERIODOFREPORT"
  ; "FILING_DATE"
  ; "ACCEPTANCE_STATE"
  ; "ACCEPTED_EASTERN"
  ; "ACCEPTED_UTC"
  ; "ACCEPTANCE_SOURCES"
  ; "PUBLIC_NOT_BEFORE"
  ; "PUBLIC_NOT_BEFORE_BASIS"
  ; "PUBLIC_NOT_AFTER"
  ; "PUBLIC_NOT_AFTER_BASIS"
  ; "ASSUMED_PUBLIC_NOT_BEFORE"
  ; "ASSUMED_PUBLIC_NOT_AFTER"
  ; "LIVE_RECEIPT_UTC"
  ; "BACKFILL_UTC"
  ; "PROBLEMS"
  ]
;;

let basis_text = function
  | D.Seen_in_listing -> "listing"
  | D.Not_before_acceptance -> "acceptance"
  | D.Not_after_receipt -> "receipt"
  | D.Assumed n -> "assumed:" ^ n
;;

let time = Option.fold ~none:"" ~some:(fun t -> T.iso_of_utc t)
let bound b = time (Option.map fst b)
let basis b = Option.fold ~none:"" ~some:(fun (_, b) -> basis_text b) b
let receipt r = time (Option.map C.Receipt.utc r)

let clock_row (c : C.clocks) =
  let f = c.filing in
  let sources l = String.concat "," (List.map C.source_name l) in
  let state, eastern, utc, from =
    match c.acceptance with
    | C.Known (a, l) ->
      "known", C.Acceptance.to_eastern a, T.iso_of_utc (C.Acceptance.utc a), sources l
    | C.Conflicting l ->
      ( "conflicting"
      , ""
      , ""
      , String.concat
          ";"
          (List.map (fun (a, s) -> C.Acceptance.to_eastern a ^ " " ^ sources s) l) )
    | C.Missing -> "missing", "", "", ""
  in
  let lo = D.not_before c.dissemination
  and hi = D.not_after c.dissemination in
  let assumed g = bound (Option.bind c.assumed g) in
  String.concat
    "\t"
    [ f.f_accession
    ; f.f_cik
    ; f.f_form
    ; f.f_period
    ; f.f_filing_date
    ; state
    ; eastern
    ; utc
    ; from
    ; bound lo
    ; basis lo
    ; bound hi
    ; basis hi
    ; assumed D.not_before
    ; assumed D.not_after
    ; receipt c.live_receipt
    ; receipt c.backfill
    ; String.concat "," (List.map C.problem_code c.problems)
    ]
;;

let bases =
  [ C.On_live_receipt
  ; C.On_observed_dissemination
  ; C.On_assumed_dissemination
  ; C.On_acceptance_as_if_public
  ]
;;

let history_columns =
  [ "CIK"; "PERIODOFREPORT"; "ORIGINALS"; "AMENDMENTS"; "OTHER" ]
  @ List.map
      (fun b -> "FIRST_ORIGINAL_ON_" ^ String.uppercase_ascii (C.basis_name b))
      bases
;;

let of_form p (h : C.history) =
  List.filter (fun (c : C.clocks) -> p c.filing.f_form) h.h_filings
;;

let originals = of_form (( = ) "13F-HR")
let amendments = of_form (( = ) "13F-HR/A")

let history_row (h : C.history) =
  let ids l =
    String.concat "," (List.map (fun (c : C.clocks) -> c.filing.f_accession) l)
  in
  let first b =
    match C.first_original b h with
    | C.No_original -> ""
    | C.Original a -> a
    | C.Unordered_originals _ -> "unordered"
  in
  String.concat
    "\t"
    ([ h.h_cik
     ; h.h_period
     ; ids (originals h)
     ; ids (amendments h)
     ; ids (of_form (fun f -> f <> "13F-HR" && f <> "13F-HR/A") h)
     ]
     @ List.map first bases)
;;

let export_columns = [ "ACCESSION_NUMBER"; "ACCEPTANCE_DATETIME"; "RECEIVED_AT" ]

let export_row kind (c : C.clocks) =
  let accepted =
    match c.acceptance with
    | C.Known (a, _) ->
      (* The column holds Eastern text, which names no single second in the hour that daylight time repeats. *)
      let text = C.Acceptance.to_eastern a in
      (match C.Acceptance.of_eastern text with
       | Ok b when C.Acceptance.equal a b -> Some text
       | _ -> None)
    | C.Conflicting _ | C.Missing -> None
  in
  let row a r = Some (String.concat "\t" [ c.filing.f_accession; a; r ]) in
  if List.exists C.disqualifies c.problems
  then None
  else (
    match kind, c.live_receipt, accepted with
    | Live_receipts, Some r, a ->
      row (Option.value a ~default:"") (T.iso_of_utc (C.Receipt.utc r))
    | Live_receipts, None, _ | Acceptance_as_if_public, _, None -> None
    | Acceptance_as_if_public, _, Some a -> row a "")
;;

let tally key l =
  let t = Hashtbl.create 16 in
  List.iter
    (fun x ->
       List.iter
         (fun k ->
            Hashtbl.replace t k (1 + Option.value (Hashtbl.find_opt t k) ~default:0))
         (key x))
    l;
  `Assoc
    (List.sort compare (Hashtbl.fold (fun k n a -> (k, n) :: a) t [])
     |> List.map (fun (k, n) -> k, `Int n))
;;

(* What reading acceptance as release would do, under the stated policy: how many filings a decision could use on an
   earlier Eastern day than the policy allows. *)
let early_use clocks =
  let pairs =
    List.filter_map
      (fun (c : C.clocks) ->
         match c.acceptance, Option.bind c.assumed D.not_after with
         | C.Known (a, _), Some (hi, _) -> Some (a, hi)
         | _ -> None)
      clocks
  in
  let day t = String.sub (C.Acceptance.to_eastern t) 0 10 in
  let day_of_utc t =
    match C.Acceptance.of_utc (T.iso_of_utc t) with
    | Ok a -> day a
    | Error e -> invalid_arg e
  in
  let gaps =
    List.sort compare (List.map (fun (a, hi) -> hi - C.Acceptance.utc a) pairs)
    |> Array.of_list
  in
  let n = Array.length gaps in
  let at q = if n = 0 then `Null else `Int gaps.(min (n - 1) (q * n / 100)) in
  `Assoc
    [ "filings", `Int n
    ; ( "assumed_public_on_a_later_eastern_day"
      , `Int (List.length (List.filter (fun (a, hi) -> day_of_utc hi > day a) pairs)) )
    ; "seconds_median", at 50
    ; "seconds_90th", at 90
    ; ("seconds_longest", if n = 0 then `Null else `Int gaps.(n - 1))
    ]
;;

let zone_text = function
  | S.Utc -> "utc"
  | S.Eastern_marked_z -> "eastern_marked_z"
  | S.Undecided -> "undecided"
;;

(* Anything under the name, a dangling link included. *)
let taken path =
  match Unix.lstat path with
  | _ -> true
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> false
  | exception Unix.Unix_error (error, _, _) ->
    refuse "cannot look at %s: %s" (Filename.basename path) (Unix.error_message error)
;;

let partial path = path ^ ".partial"

(* Every file is created new and published by a link, and neither step replaces or follows what is there, even if it
   appeared after the first check. On failure only files made here are removed. *)
let publish ~out outputs =
  let made = ref [] in
  let remove path =
    try Unix.unlink path with
    | Unix.Unix_error _ -> ()
  in
  try
    let write (name, text) =
      let path = Filename.concat out name in
      let fd =
        Unix.openfile
          (partial path)
          [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_EXCL; Unix.O_CLOEXEC ]
          0o644
      in
      made := partial path :: !made;
      let oc = Unix.out_channel_of_descr fd in
      Fun.protect
        ~finally:(fun () -> close_out_noerr oc)
        (fun () ->
           set_binary_mode_out oc true;
           output_string oc text;
           close_out oc);
      path
    in
    let paths = List.map write outputs in
    List.iter
      (fun path ->
         Unix.link (partial path) path;
         made := path :: !made)
      paths;
    List.iter (fun path -> remove (partial path)) paths
  with
  | e ->
    List.iter remove !made;
    (match e with
     | Unix.Unix_error (Unix.EEXIST, _, path) ->
       refuse "%s appeared while running" (Filename.basename path)
     | Unix.Unix_error (error, _, path) ->
       refuse "cannot write %s: %s" (Filename.basename path) (Unix.error_message error)
     | Sys_error m -> refuse "cannot write: %s" m
     | e -> raise e)
;;

let run i ~out =
  let digests = ref [] in
  let read ?(note = fun d -> digests := d :: !digests) path =
    let text =
      try In_channel.with_open_bin path In_channel.input_all with
      | Sys_error _ -> refuse "cannot read %s" (Filename.basename path)
    in
    note (Filename.basename path, sha256 text);
    text
  in
  let ok = function
    | Ok v -> v
    | Error m -> raise (Refused m)
  in
  let names = [ "clocks.tsv"; "histories.tsv"; "receipts.tsv"; "report.json" ] in
  if not (Sys.file_exists out && Sys.is_directory out)
  then refuse "the output directory does not exist";
  (* Before any input is read. An input under one of these names is refused here too. *)
  List.iter
    (fun n -> if taken (Filename.concat out n) then refuse "%s already exists" n)
    (names @ List.map partial names);
  let filings =
    ok (S.filings ~name:(Filename.basename i.submissions) (read i.submissions))
  in
  let expand p =
    if Sys.file_exists p && Sys.is_directory p
    then
      Sys.readdir p |> Array.to_list |> List.sort compare |> List.map (Filename.concat p)
    else [ p ]
  in
  (* One small file per filing: one digest over all of them, in path order. *)
  let header_digests = ref [] in
  let note (n, d) = header_digests := (n ^ " " ^ d) :: !header_digests in
  let headers =
    List.concat_map expand i.headers
    |> List.map (fun p -> ok (S.header ~name:(Filename.basename p) (read ~note p)))
  in
  let api =
    List.concat_map
      (fun a ->
         let cik, path =
           match String.index_opt a '=' with
           | Some k when k <= 10 ->
             Some (String.sub a 0 k), String.sub a (k + 1) (String.length a - k - 1)
           | _ -> None, a
         in
         ok
           (S.submissions_api
              ~zone:i.zone
              ?cik
              ~name:(Filename.basename path)
              (read path)))
      i.api
  in
  let index =
    List.concat_map
      (fun p -> ok (S.master_index ~name:(Filename.basename p) (read p)))
      i.index
  in
  let log =
    Option.fold
      ~none:[]
      ~some:(fun p -> ok (S.own_log ~name:(Filename.basename p) (read p)))
      i.log
  in
  let evidence = headers @ api @ index @ log in
  let j =
    try C.join ?policy:i.policy filings evidence with
    | Invalid_argument m -> refuse "%s" m
  in
  let histories = C.histories j in
  let several =
    List.filter (fun (h : C.history) -> List.length h.h_filings > 1) histories
  in
  let table columns rows =
    String.concat "\n" (String.concat "\t" columns :: rows) ^ "\n"
  in
  let exported = Option.map (fun k -> List.filter_map (export_row k) j.clocks) i.export in
  let outputs =
    [ "clocks.tsv", table clock_columns (List.map clock_row j.clocks)
    ; "histories.tsv", table history_columns (List.map history_row several)
    ]
    @ Option.fold
        ~none:[]
        ~some:(fun rows -> [ "receipts.tsv", table export_columns rows ])
        exported
  in
  let indexed = Hashtbl.create 1024 in
  List.iter (fun (e : C.evidence) -> Hashtbl.replace indexed e.accession ()) index;
  let hex l = `Assoc (List.sort compare l |> List.map (fun (n, d) -> n, `String d)) in
  let unordered b =
    List.length
      (List.filter
         (fun h ->
            match C.first_original b h with
            | C.Unordered_originals _ -> true
            | _ -> false)
         several)
  in
  let report =
    `Assoc
      [ "schema", `String "thirteenf_clock/1"
      ; "sec_layouts", `String "assumed, not verified"
      ; "inputs", hex !digests
      ; "header_files", `Int (List.length headers)
      ; ( "header_files_sha256"
        , `String (sha256 (String.concat "\n" (List.rev !header_digests))) )
      ; "api_zone", `String (zone_text i.zone)
      ; ( "policy"
        , Option.fold
            ~none:`Null
            ~some:(fun (p : C.Convert.policy) ->
              `Assoc
                [ "name", `String p.name
                ; "cutoff_seconds", `Int p.cutoff
                ; "release_seconds", `Int p.release
                ; "delay_seconds", `Int p.delay
                ])
            i.policy )
      ; "filings", `Int (List.length filings)
      ; "evidence", tally (fun (e : C.evidence) -> [ C.source_name e.source ]) evidence
      ; "accessions_with_evidence_but_no_13f_filing", `Int j.orphans
      ; ( "filings_missing_from_the_index"
        , if index = []
          then `Null
          else
            `Int
              (List.length
                 (List.filter
                    (fun (f : C.filing) -> not (Hashtbl.mem indexed f.f_accession))
                    filings)) )
      ; ( "acceptance"
        , tally
            (fun (c : C.clocks) ->
               [ (match c.acceptance with
                  | C.Known _ -> "known"
                  | C.Conflicting _ -> "conflicting"
                  | C.Missing -> "missing")
               ])
            j.clocks )
      ; ( "receipts"
        , tally
            (fun (c : C.clocks) ->
               [ (match c.live_receipt, c.backfill with
                  | Some _, _ -> "live"
                  | None, Some _ -> "backfill_only"
                  | None, None -> "none")
               ])
            j.clocks )
      ; ( "problems"
        , tally (fun (c : C.clocks) -> List.map C.problem_code c.problems) j.clocks )
      ; ( "api_zone_against_headers"
        , `Assoc
            [ "compared", `Int j.zone.compared
            ; "utc_matches", `Int j.zone.utc_matches
            ; "eastern_matches", `Int j.zone.eastern_matches
            ; "neither", `Int j.zone.neither
            ] )
      ; "acceptance_read_as_release", early_use j.clocks
      ; ( "histories"
        , `Assoc
            [ "filer_periods", `Int (List.length histories)
            ; ( "with_several_originals"
              , `Int
                  (List.length
                     (List.filter (fun h -> List.length (originals h) > 1) several)) )
            ; ( "with_amendments"
              , `Int (List.length (List.filter (fun h -> amendments h <> []) several)) )
            ; ( "first_original_unordered"
              , `Assoc (List.map (fun b -> C.basis_name b, `Int (unordered b)) bases) )
            ] )
      ; ( "export"
        , match i.export, exported with
          | Some k, Some rows ->
            `Assoc
              [ ( "clock"
                , `String
                    (match k with
                     | Live_receipts -> "live_receipt"
                     | Acceptance_as_if_public -> "acceptance_as_if_public") )
              ; "rows", `Int (List.length rows)
              ; "left_out", `Int (List.length filings - List.length rows)
              ]
          | _ -> `Null )
      ; "outputs", hex (List.map (fun (n, t) -> n, sha256 t) outputs)
      ]
  in
  (* The report last: a directory without one was not finished. *)
  publish ~out (outputs @ [ "report.json", Yojson.Safe.pretty_to_string report ^ "\n" ]);
  report
;;

let questions () =
  String.concat
    "\n"
    ("# SEC assumptions awaiting verification\n"
     :: List.map
          (fun (a : S.assumption) ->
             Printf.sprintf
               "## %s\n\nAssumed: %s\n\nQuestion: %s\n\nIf wrong: %s\n"
               a.id
               a.assumed
               a.question
               a.if_wrong)
          S.assumptions)
;;

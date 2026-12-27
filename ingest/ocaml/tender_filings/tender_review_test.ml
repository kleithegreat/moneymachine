(* The desktop review's counterexamples to the first draft
   (audit/context/2026-12-26-wave27-desktop.md), run against the installed command.

   tender_review_test.exe [NAME...]. TENDER_PROGRAM names another mmtender to test. *)

module W = Tender_world

let failures = ref 0

let equal label want got =
  if want <> got
  then (
    incr failures;
    Printf.printf "  FAIL %s: wanted %s, got %s\n" label want got)
;;

let program =
  Option.value
    ~default:(Filename.concat (Filename.dirname Sys.executable_name) "mmtender.exe")
    (Sys.getenv_opt "TENDER_PROGRAM")
;;

let ( / ) = Filename.concat
let temp = Filename.temp_dir "tender_review" ""

let rec remove path =
  if Sys.is_directory path
  then (
    Array.iter (fun f -> remove (path / f)) (Sys.readdir path);
    Sys.rmdir path)
  else Sys.remove path
;;

let () = at_exit (fun () -> remove temp)
let serial = ref 0

let fresh () =
  incr serial;
  temp / string_of_int !serial
;;

let read_file path = In_channel.with_open_bin path In_channel.input_all

let accession filed =
  incr serial;
  Printf.sprintf "0000770000-%s-%06d" (String.sub filed 2 2) !serial
;;

let fund i : W.party =
  Printf.sprintf "%010d" (7000000 + i), Printf.sprintf "INVENTED FUND %d" i, None
;;

let filing ?(time = "101500") (party : W.party) form filed body : W.filing =
  { accession = accession filed
  ; form
  ; filed
  ; accepted = Some (W.compact filed ^ time)
  ; subjects = [ party ]
  ; filers = [ party ]
  ; documents = [ form, body ]
  }
;;

let row (cik, name, _) form filed = cik, name, form, filed, accession filed

let rec weekdays from until =
  if from > until
  then []
  else
    row ("0000000042", "UNRELATED CO", None) "8-K" from
    :: weekdays (Clock.next_weekday from) until
;;

(* [extra] is appended to the last index as it stands. *)
let world ?(extra = "") ?(missing = []) rows filings =
  let dir = fresh () in
  W.write ~dir { rows = rows @ List.concat_map W.rows_of (filings @ missing); filings };
  if extra <> ""
  then (
    let last = List.fold_left max "" (Array.to_list (Sys.readdir (dir / "index"))) in
    Out_channel.with_open_gen
      [ Open_append; Open_binary ]
      0o644
      (dir / "index" / last)
      (fun oc -> output_string oc extra));
  dir
;;

let count ?at ?cost dir =
  let out = fresh () in
  let args =
    [ "count"; "--synthetic"; "--docs"; dir / "docs"; "--out"; out ]
    @ (match at with
       | None -> []
       | Some t -> [ "--at"; t ])
    @ (match cost with
       | None -> []
       | Some c -> [ "--cost"; c ])
    @ [ dir / "index" ]
  in
  let code =
    Sys.command
      (Filename.quote_command
         program
         ~stdout:Filename.null
         ~stderr:(temp / "stderr")
         args)
  in
  if code <> 0 then failwith (read_file (temp / "stderr"));
  out
;;

let summary out =
  let open Yojson.Safe.Util in
  let j = Yojson.Safe.from_file (out / "summary.json") in
  Printf.sprintf
    "%d %d %s"
    (to_int (member "certain" j))
    (to_int (member "possible_at_most" j))
    (to_string (member "verdict" j))
;;

let notes path =
  String.split_on_char '\n' (read_file path)
  |> List.filter (String.starts_with ~prefix:"#")
;;

(* A table as its rows of named cells, without its notes. *)
let table path =
  match
    String.split_on_char '\n' (read_file path)
    |> List.filter (fun l -> l <> "" && l.[0] <> '#')
  with
  | [] -> []
  | header :: rows ->
    let names = String.split_on_char '\t' header in
    List.map (fun r -> List.combine names (String.split_on_char '\t' r)) rows
;;

let statement ?(size = "25") ?(more = "") party filed ending =
  filing
    party
    "SC TO-I"
    filed
    (Printf.sprintf
       "Invented Fund, Inc. is a closed-end management investment company. It offers to \
        purchase up to %s%% of its outstanding common shares at a price equal to 98%% of \
        net asset value per share. %sThe common shares are listed on the New York Stock \
        Exchange. %s"
       size
       ending
       more)
;;

let offer ?(size = 25) ?more party filed expiry =
  statement
    ~size:(string_of_int size)
    ?more
    party
    filed
    (Printf.sprintf
       "The offer will expire at 5:00 p.m., New York City time, on %s. "
       (W.long expiry))
;;

(* The same statement without the sentence on its end. *)
let silent ?size party filed = statement ?size party filed ""
let amendment ?time party filed body = filing ?time party "SC TO-I/A" filed body

(* {2 Rows filed after the cutoff} *)

let lookahead () =
  let a = fund 1
  and b = fund 2 in
  let of_a = offer a "2025-02-10" "2025-03-14"
  and of_b = offer b "2025-02-11" "2025-03-14" in
  let base = List.map (row b "10-Q") [ "2024-05-10"; "2024-08-09"; "2024-11-08" ] in
  let at = "2025-04-30T23:59:59" in
  let answer ?extra more =
    count ~at (world ?extra ~missing:[ of_b ] (base @ more) [ of_a ])
  in
  let before = answer [] in
  let same label out =
    equal label (summary before) (summary out);
    List.iter
      (fun f -> equal (label ^ ", " ^ f) (read_file (before / f)) (read_file (out / f)))
      [ "events.tsv"; "events-27h.tsv"; "unlinked.tsv"; "abstentions.tsv" ]
  in
  equal "before" "0 1 Undecided" (summary before);
  same "A's later 10-K" (answer [ row a "10-K" "2025-12-10" ]);
  same "B's later N-CSR" (answer [ row b "N-CSR" "2025-12-10" ]);
  same
    "a later malformed tender row"
    (answer
       ~extra:"7000009|INVENTED|SC TO-I|2025-12-10|broken\n"
       [ row (fund 9) "8-K" "2025-12-09" ]);
  same
    "a later name"
    (answer
       [ (let cik, _, _ = a in
          row (cik, "RENAMED FUND", None) "N-CSR" "2025-12-10")
       ]);
  (* A complete index up to the cutoff is complete, whatever follows. *)
  let days = weekdays "2016-01-01" "2025-04-30" in
  let short = count ~at (world days []) in
  equal "complete at the cutoff" "0 0 Below the provisional threshold" (summary short);
  equal
    "and with later days"
    (summary short)
    (summary (count ~at (world (days @ weekdays "2025-05-01" "2026-10-30") [])))
;;

(* {2 One sentence must not cost an offer} *)

let counting () =
  let days = weekdays "2016-01-01" "2026-10-30" in
  let answer ?(more = "") ?april () =
    let filings =
      List.concat
        (List.init 100 (fun i ->
           let f = fund i in
           let second =
             match april with
             | Some body when i = 40 -> filing f "SC TO-I" "2025-04-07" body
             | _ -> offer ~more:(if i = 40 then more else "") f "2025-04-07" "2025-05-06"
           in
           [ offer f "2025-01-06" "2025-02-04"; second ]))
    in
    let reports = List.init 100 (fun i -> row (fund i) "N-CSR" "2024-09-05") in
    summary (count (world (days @ reports) filings))
  in
  let past = "The Fund's most recent tender offer expired on February 4, 2025." in
  equal "without the sentence" "200 200 At or above the provisional threshold" (answer ());
  equal "with it" "200 200 At or above the provisional threshold" (answer ~more:past ());
  (* No terms of its own and no word about which statement it amends: it may be a new offer. *)
  equal "a statement that only looks back" "199 200 Undecided" (answer ~april:past ());
  equal
    "a final amendment that names its statement"
    "199 199 Below the provisional threshold"
    (answer
       ~april:
         ("This final amendment amends the Schedule TO originally filed on January 6, \
           2025. "
          ^ past)
       ())
;;

(* {2 What the feasibility export knew at entry} *)

let reports f = List.map (row f "N-CSR") [ "2015-03-05"; "2015-09-04" ]

let entry_terms () =
  let f = fund 1 in
  let first = offer ~size:15 f "2016-01-15" "2016-02-19" in
  let refer = "This amends the Schedule TO originally filed on January 15, 2016. " in
  let extension ?(size = "") () =
    amendment
      f
      "2016-02-17"
      (refer
       ^ "The Fund has extended the offer until 5:00 p.m., New York City time, on \
          February 26, 2016. "
       ^ size)
  in
  let export ?at filings =
    read_file (count ?at (world (reports f) filings) / "events-27h.tsv")
  in
  let entry = "2016-01-19T09:29:59" in
  let known = export ~at:entry [ first ] in
  equal "the extension" known (export [ first; extension () ]);
  equal
    "a larger offer"
    known
    (export
       [ first
       ; extension
           ~size:"It now offers to purchase up to 25% of its outstanding common shares."
           ()
       ]);
  equal
    "a later cancellation"
    known
    (export
       [ first; amendment f "2016-02-01" (refer ^ "The Fund has terminated the Offer.") ]);
  equal
    "a result"
    known
    (export
       [ first
       ; amendment
           f
           "2016-02-22"
           (refer ^ "The offer expired on February 19, 2016. The proration factor is 40%.")
       ]);
  let cells filings =
    List.hd (table (count (world (reports f) filings) / "events-27h.tsv"))
  in
  let get r k = List.assoc k r in
  let r = cells [ first ] in
  equal "expiry at entry" "2016-02-19" (get r "event_date");
  (* Any offer can still be cancelled, so none has a positive floor. *)
  equal "no guaranteed fill" "0" (get r "fill_low");
  (* A change before the opening is known at entry, and moves known_at. *)
  let early =
    cells
      [ first
      ; amendment
          ~time:"170000"
          f
          "2016-01-15"
          (refer
           ^ "The Fund has extended the offer until 5:00 p.m., New York City time, on \
              February 26, 2016.")
      ]
  in
  equal
    "a change before entry"
    "2016-02-26 2016-01-15T22:00:00Z"
    (get early "event_date" ^ " " ^ get early "known_at");
  let gone =
    cells
      [ first
      ; amendment
          ~time:"170000"
          f
          "2016-01-15"
          (refer ^ "The Fund has terminated the Offer.")
      ]
  in
  equal
    "cancelled before entry"
    "no 0 0"
    (String.concat " " (List.map (get gone) [ "executable"; "fill_low"; "fill_high" ]))
;;

(* The same over a mixed population: every exported row equals the one an entry-time run gives. *)
let entry_population () =
  let w, _ = W.population ~seed:35 ~issuers:60 in
  let dir = fresh () in
  W.write ~dir w;
  let full = count dir in
  let exported = table (full / "events-27h.tsv") in
  let id r = List.assoc "event_id" r in
  let changed =
    List.filter
      (fun r ->
         List.assoc "changed_after_entry" r <> "?"
         && List.exists (fun x -> id x = id r) exported)
      (table (full / "outcomes.tsv"))
  in
  let certain =
    List.length
      (List.filter
         (fun r -> List.assoc "counted" r = "certain")
         (table (full / "events.tsv")))
  in
  equal
    "every certain offer is exported"
    (string_of_int certain)
    (string_of_int (List.length exported));
  List.iteri
    (fun i r ->
       if i < 8
       then (
         let id = List.assoc "event_id" r in
         let mine t = List.find_opt (fun x -> List.assoc "event_id" x = id) t in
         let row = Option.get (mine exported) in
         let at = List.assoc "entry_date" row ^ "T09:29:59" in
         let then_ = mine (table (count ~at dir / "events-27h.tsv")) in
         equal
           ("row of " ^ id)
           (String.concat " " (List.map snd row))
           (match then_ with
            | None -> "none"
            | Some x -> String.concat " " (List.map snd x))))
    changed;
  equal
    "some offers change after entry"
    "true"
    (string_of_bool (List.length changed >= 8));
  Printf.printf "  %d of %d offers changed after entry\n" (List.length changed) certain
;;

(* {2 An offer that doesn't say when it ends} *)

(* Three listed offers: a complete one, one that is silent on its end, and one whose end is only
   announced after entry. The files in missing_expiry/ are this command's own output, for readers in
   other packages. *)
let missing_expiry () =
  let refer = "This amends the Schedule TO originally filed on January 15, 2016. " in
  let numbered n (f : W.filing) =
    { f with accession = Printf.sprintf "0000770000-16-%06d" n }
  in
  let three =
    [ numbered 900001 (offer (fund 1) "2016-01-15" "2016-02-19")
    ; numbered 900002 (silent (fund 2) "2016-01-15")
    ; numbered 900003 (silent (fund 3) "2016-01-15")
    ; numbered
        900004
        (amendment
           (fund 3)
           "2016-02-10"
           (refer
            ^ "The Fund has extended the offer until 5:00 p.m., New York City time, on \
               February 26, 2016."))
    ]
  in
  let world filings =
    world (List.concat_map (fun i -> reports (fund i)) [ 1; 2; 3 ]) filings
  in
  let out = count ~cost:"96,136" (world three) in
  List.iter
    (fun f -> equal f (read_file ("missing_expiry" / f)) (read_file (out / f)))
    [ "events.tsv"; "entry.tsv"; "outcomes.tsv"; "events-27h.tsv" ];
  equal "all are counted" "3 3 Undecided" (summary out);
  let cells file column =
    String.concat " " (List.map (List.assoc column) (table (out / file)))
  in
  equal "event dates" "2016-02-19 ? ?" (cells "events-27h.tsv" "event_date");
  equal "holds" "30 ? ?" (cells "events-27h.tsv" "hold_sessions");
  equal "at entry" "2016-02-19T17:00 ? ?" (cells "entry.tsv" "expiry");
  equal
    "in the end"
    "2016-02-19T17:00 ? 2016-02-26T17:00"
    (cells "outcomes.tsv" "final_expiry");
  equal
    "the gap is reported"
    "expiry not_stated, expiry not_stated"
    (String.concat
       ", "
       (List.filter_map
          (fun r ->
             if List.assoc "field" r = "expiry"
             then Some ("expiry " ^ List.assoc "reason" r)
             else None)
          (table (out / "abstentions.tsv"))));
  (* With no known end, a count of shares is a result only if the text says that the offer is over. *)
  let result body =
    let out =
      count
        (world
           [ silent (fund 2) "2016-01-15"
           ; amendment (fund 2) "2016-02-10" (refer ^ body)
           ])
    in
    let r = List.hd (table (out / "events.tsv")) in
    List.assoc "tendered" r ^ " " ^ List.assoc "accept_rate" r
  in
  equal
    "a count without an end"
    "? ?"
    (result
       "As of February 9, 2016, approximately 1,200,000 common shares had been tendered.");
  equal
    "a year isn't a count"
    "1200000 ?"
    (result
       "The offer expired on February 9, 2016. As of February 9, 2016, approximately \
        1,200,000 common shares had been tendered.");
  equal
    "a result"
    "? 0.4"
    (result "The offer expired on February 9, 2016. The proration factor is 40%.")
;;

(* {2 Numbers another program must read} *)

let plain_numbers () =
  let f = fund 1 in
  let out =
    count
      ~cost:"0.00001,1234567.5"
      (world (reports f) [ statement ~size:"0.00002" f "2016-01-15" "" ])
  in
  let r = List.hd (table (out / "events-27h.tsv")) in
  equal
    "costs"
    "0.00001 1234567.5"
    (List.assoc "cost_bp_low" r ^ " " ^ List.assoc "cost_bp_high" r);
  equal
    "a tiny offer's floor is above zero"
    "0.0000002"
    (List.assoc
       "floor_if_completed_and_equal_priority"
       (List.hd (table (out / "entry.tsv"))));
  List.iter
    (fun cost ->
       equal
         ("cost " ^ cost)
         "refused"
         (match count ~cost (world (reports f) []) with
          | _ -> "accepted"
          | exception Failure _ -> "refused"))
    [ "0,inf"; "0x10,0x20"; "nan,nan"; "1_0,2_0"; "2,1" ]
;;

(* {2 The whole modeled hold and the protected window} *)

let counts out key =
  let open Yojson.Safe.Util in
  Yojson.Safe.from_file (out / "summary.json")
  |> member key
  |> to_assoc
  |> List.map (fun (k, v) -> k ^ "=" ^ string_of_int (to_int v))
  |> String.concat ", "
;;

(* Ten counted offers around November 1, 2026. The files in protected_window/ are this command's own
   output. *)
let protected_window () =
  let number = ref 910000 in
  let numbered (f : W.filing) =
    incr number;
    { f with
      accession = Printf.sprintf "0000770000-%s-%06d" (String.sub f.filed 2 2) !number
    }
  in
  let extend ?time f filed first until =
    amendment
      ?time
      f
      filed
      (Printf.sprintf
         "This amends the Schedule TO originally filed on %s. The Fund has extended the \
          offer until 5:00 p.m., New York City time, on %s."
         (W.long first)
         (W.long until))
  in
  let cases =
    [ (* Friday, October 23: the fifth weekday after it is Friday, October 30. *)
      "the last that fits", [ offer (fund 1) "2026-09-21" "2026-10-23" ], "yes"
    ; ( "settles on November 2"
      , [ offer (fund 2) "2026-09-21" "2026-10-26" ]
      , "settlement_protected" )
    ; ( "ends on October 29"
      , [ offer (fund 3) "2026-09-28" "2026-10-29" ]
      , "settlement_protected" )
    ; "ends in November", [ offer (fund 4) "2026-10-12" "2026-11-12" ], "expiry_protected"
    ; ( "ends after the window"
      , [ offer (fund 5) "2026-10-12" "2027-02-16" ]
      , "expiry_protected" )
    ; ( "bought on November 2"
      , [ offer (fund 6) "2026-10-30" "2026-12-01" ]
      , "entry_protected" )
    ; ( "extended into November before the entry"
      , [ offer (fund 7) "2026-09-18" "2026-10-19"
        ; extend ~time:"170000" (fund 7) "2026-09-18" "2026-09-18" "2026-11-04"
        ]
      , "expiry_protected" )
    ; ( "extended into November after the entry"
      , [ offer (fund 8) "2026-09-14" "2026-10-15"
        ; extend (fund 8) "2026-10-14" "2026-09-14" "2026-11-04"
        ]
      , "yes" )
    ; "silent on its end, in October", [ silent (fund 9) "2026-10-05" ], "yes"
    ; "silent on its end, in 2016", [ silent (fund 10) "2016-01-15" ], "yes"
    ]
  in
  let worlds which =
    let filings = List.concat_map (fun (_, l, _) -> List.map numbered l) which in
    let listed =
      List.concat_map
        (fun (f : W.filing) ->
           let y = int_of_string (String.sub f.filed 0 4) in
           [ row (List.hd f.subjects) "N-CSR" (Printf.sprintf "%d-12-01" (y - 1)) ])
        filings
    in
    count ~cost:"96,136" (world listed filings)
  in
  let out = worlds cases in
  List.iter
    (fun f -> equal f (read_file ("protected_window" / f)) (read_file (out / f)))
    [ "entry.tsv"; "events-27h.tsv"; "sample.tsv"; "sample_later.tsv" ];
  equal "every offer is counted" "10 10 Undecided" (summary out);
  let entries = table (out / "entry.tsv")
  and exported = table (out / "events-27h.tsv") in
  let cik r = snd (List.hd r) |> String.split_on_char ':' |> List.rev |> List.hd in
  List.iteri
    (fun i (name, _, want) ->
       let id = Printf.sprintf "%010d" (7000001 + i) in
       let mine = List.filter (fun r -> cik r = id) in
       equal name want (List.assoc "in_events_27h" (List.hd (mine entries)));
       equal
         (name ^ ", rows")
         (if want = "yes" then "1" else "0")
         (string_of_int (List.length (mine exported))))
    cases;
  equal
    "the file says what is missing"
    "#excluded\t24C\tentry_protected\t1\n\
     #excluded\t24C\texpiry_protected\t3\n\
     #excluded\t24C\tsettlement_protected\t2"
    (String.concat "\n" (notes (out / "events-27h.tsv")));
  equal
    "and so does the summary"
    "rows=4, left out: entry_protected=1, left out: expiry_protected=3, left out: \
     settlement_protected=2, kept with no known expiry=2, of these, launched late enough \
     to reach the window=1, kept, though a later extension reaches the window=1"
    (counts out "events_27h");
  let only = worlds [ List.nth cases 2 ] in
  equal
    "a file with nothing but the exclusion"
    "2 0"
    (Printf.sprintf
       "%d %d"
       (List.length
          (List.filter
             (( <> ) "")
             (String.split_on_char '\n' (read_file (only / "events-27h.tsv")))))
       (List.length (table (only / "events-27h.tsv"))));
  equal
    "no note without an exclusion"
    "0"
    (string_of_int (List.length (notes (worlds [ List.hd cases ] / "events-27h.tsv"))))
;;

(* {2 The readability review} *)

let readability () =
  let w, _ = W.population ~seed:1035 ~issuers:230 in
  let run (w : W.world) =
    let dir = fresh () in
    W.write ~dir w;
    count dir
  in
  let out = run w in
  let ids file =
    List.fold_left
      (fun acc r ->
         match acc with
         | id :: _ when id = snd (List.hd r) -> acc
         | _ -> snd (List.hd r) :: acc)
      []
      (table (out / file))
    |> List.rev
  in
  equal
    "the ids and their order are the first draft's"
    "f646b3005a784c5f580e9df01424f0e2"
    (String.concat "\n" (ids "sample.tsv") |> Digest.string |> Digest.to_hex);
  equal
    "both files list the same offers"
    (String.concat " " (ids "sample.tsv"))
    (String.concat " " (ids "sample_later.tsv"));
  (* A reviewer can learn nothing of the amendments: without them the file is the same. *)
  let amended (f : W.filing) = f.form = "SC TO-I/A" in
  let without =
    run
      { filings = List.filter (fun f -> not (amended f)) w.filings
      ; rows = List.filter (fun (_, _, form, _, _) -> form <> "SC TO-I/A") w.rows
      }
  in
  equal
    "nothing of a later amendment"
    (read_file (without / "sample.tsv"))
    (read_file (out / "sample.tsv"));
  equal
    "at entry"
    "offers=50, expiry read=50, price read=50, proration rule read=34, all three read=34"
    (counts out "sample");
  equal
    "later"
    "expiry changed=7, cancelled=9, final acceptance found=41"
    (counts out "sample_later");
  (* The rule is read exactly where the filing states one. *)
  List.iter
    (fun r ->
       let id = List.assoc "event_id" r in
       let accession = List.hd (String.split_on_char ':' id) in
       let f = List.find (fun (f : W.filing) -> f.accession = accession) w.filings in
       let text = String.concat " " (List.map snd f.documents) in
       let stated =
         let says s =
           match Str.search_forward (Str.regexp_string s) text 0 with
           | _ -> true
           | exception Not_found -> false
         in
         says "pro rata basis" || says "in proportion to"
       in
       equal
         ("rule of " ^ id)
         (if stated then "pro_rata" else "?")
         (List.assoc "proration_rule" r))
    (table (out / "sample.tsv"))
;;

(* {2 Clause suppression in real count and allowlisted offline pilot} *)

let contains haystack needle =
  match Str.search_forward (Str.regexp_string needle) haystack 0 with
  | _ -> true
  | exception Not_found -> false
;;

let save_file path s = Out_channel.with_open_bin path (fun oc -> output_string oc s)

let run_cmd args =
  let out_file = fresh ()
  and err_file = fresh () in
  let code =
    Sys.command (Filename.quote_command program ~stdout:out_file ~stderr:err_file args)
  in
  code, read_file out_file, read_file err_file
;;

let count_clause_suppression () =
  let f = fund 1 in
  let t : W.terms =
    { fund = "Invented Fund 1, Inc."
    ; exchange = Some "New York Stock Exchange"
    ; percent_nav = "98"
    ; size = "25% of its"
    ; expires = "February 19, 2016"
    ; adviser = "House A Advisers"
    }
  in
  let orig : W.filing =
    { accession = "0000770000-16-810001"
    ; form = "SC TO-I"
    ; filed = "2016-01-15"
    ; accepted = Some "20160115101500"
    ; subjects = [ f ]
    ; filers = [ f ]
    ; documents = W.offer ~style:0 t
    }
  in
  let ext =
    amendment
      f
      "2016-02-10"
      "This amends the Schedule TO originally filed on January 15, 2016. The Fund has \
       extended the offer until 5:00 p.m., New York City time, on February 26, 2016. \
       POISON_LATER_TEXT $9.86."
  in
  let dir = world (reports f) [ orig; ext ] in
  let real_out = fresh () in
  let code, _, stderr =
    run_cmd [ "count"; "--docs"; dir / "docs"; "--out"; real_out; dir / "index" ]
  in
  equal "real count exit" "0" (string_of_int code);
  equal "real count stderr" "" stderr;
  let real_sample = read_file (real_out / "sample.tsv")
  and real_later = read_file (real_out / "sample_later.tsv")
  and real_history = read_file (real_out / "history.tsv") in
  let real_all = real_sample ^ "\n" ^ real_later ^ "\n" ^ real_history in
  List.iter
    (fun bad ->
       equal ("real count hides " ^ bad) "false" (string_of_bool (contains real_all bad)))
    [ "$9.86"; "$10.72"; "8.0%"; "closing price"; "POISON_LATER_TEXT" ];
  let sample_row = List.hd (table (real_out / "sample.tsv")) in
  equal
    "real sample keeps proration_rule"
    "pro_rata"
    (List.assoc "proration_rule" sample_row);
  equal
    "real sample suppresses expiry_clause"
    "suppressed"
    (List.assoc "expiry_clause" sample_row);
  equal
    "real sample suppresses price_clause"
    "suppressed"
    (List.assoc "price_clause" sample_row);
  equal
    "real sample suppresses proration_rule_clause"
    "suppressed"
    (List.assoc "proration_rule_clause" sample_row);
  let later_row = List.hd (table (real_out / "sample_later.tsv")) in
  equal "real sample_later suppresses clause" "suppressed" (List.assoc "clause" later_row);
  let hist_rows = table (real_out / "history.tsv") in
  equal "real history non-empty" "true" (string_of_bool (hist_rows <> []));
  equal
    "real history suppresses every clause"
    "true"
    (string_of_bool
       (List.for_all (fun r -> List.assoc "clause" r = "suppressed") hist_rows));
  (* Synthetic count preserves clause snippets for existing synthetic tests and fixtures. *)
  let syn_out = count dir in
  equal
    "synthetic sample retains adjacent closing price fixture"
    "true"
    (string_of_bool (contains (read_file (syn_out / "sample.tsv")) "$9.86"));
  equal
    "synthetic history retains clause"
    "true"
    (string_of_bool (contains (read_file (syn_out / "history.tsv")) "$9.86"));
  equal
    "synthetic sample_later retains clause"
    "true"
    (string_of_bool
       (contains (read_file (syn_out / "sample_later.tsv")) "POISON_LATER_TEXT"))
;;

let pilot_allowlist () =
  let root = fresh () in
  let docs = root / "POISON_DOCS_DIR"
  and idx_dir = root / "POISON_INDEX_DIR" in
  List.iter (fun d -> Sys.mkdir d 0o755) [ root; docs; idx_dir ];
  let p1 : W.party = "0007000001", "POISON_CO_ALPHA FUND", None
  and p2 : W.party = "0007000002", "POISON_CO_BETA FUND", None
  and p3 : W.party = "0007000003", "POISON_CO_GAMMA CORP", Some "3990" in
  let make_filing acc party form filed body : W.filing =
    { accession = acc
    ; form
    ; filed
    ; accepted = Some (W.compact filed ^ "101500")
    ; subjects = [ party ]
    ; filers = [ party ]
    ; documents = [ form, body ]
    }
  in
  let f1 =
    make_filing
      "0000770000-19-800001"
      p1
      "SC TO-I"
      "2019-04-15"
      "POISON_CO_ALPHA Fund, Inc. is a closed-end management investment company. It \
       offers to purchase up to 25% of its outstanding common shares at a price equal to \
       98% of net asset value per share. The offer will expire at 5:00 p.m., New York \
       City time, on May 17, 2019. Holders of odd lots will have priority and will not \
       be subject to proration. If more Shares are duly tendered than the Fund offers to \
       purchase, the Fund will purchase Shares on a pro rata basis. The Shares are \
       listed and traded on the New York Stock Exchange under the symbol \"ZZZ\". On the \
       last trading day the closing price was $9.86 per Share, a discount of 8.0% to the \
       net asset value of $10.72 per Share. POISON_FREE_TEXT. POISON_ADVISER (the \
       \"Adviser\") manages the portfolio."
  in
  let f2 =
    make_filing
      "0000770000-19-800002"
      p2
      "SC TO-I"
      "2019-04-15"
      "POISON_CO_BETA Fund, Inc. is a closed-end management investment company. It \
       offers to purchase up to 25% of its outstanding common shares at a price equal to \
       98% of net asset value per share. It also offers to purchase up to 10% of its \
       outstanding preferred shares at a price equal to 97% of net asset value per \
       share. The offer will expire at 5:00 p.m., New York City time, on May 17, 2019. \
       The offer will expire at 5:00 p.m., New York City time, on May 24, 2019. The \
       common shares are listed on the New York Stock Exchange. The common shares are \
       not listed on any securities exchange. If more shares are tendered than sought, \
       the Fund will purchase shares on a pro rata basis. All shares tendered will be \
       bought and the Offer is not subject to proration. The Fund will not give priority \
       to odd lots."
  in
  let f3 =
    make_filing
      "0000770000-19-800003"
      p1
      "SC TO-I"
      "2019-04-15"
      "POISON_UNKNOWN_TEXT The issuer filed a notice with no offer terms stated."
  in
  let f4 =
    make_filing
      "0000770000-19-800004"
      p3
      "SC TO-I"
      "2019-04-15"
      "POISON_CO_GAMMA Corp., a Delaware corporation, offers to purchase up to 4,628,000 \
       of its outstanding common shares at a purchase price of $12.34 per share. The \
       offer will expire at 5:00 p.m., New York City time, on May 17, 2015. The common \
       shares are listed on the New York Stock Exchange."
  in
  let f5 =
    make_filing
      "0000770000-19-800005"
      p1
      "SC TO-I/A"
      "2019-05-20"
      "This amends the Schedule TO originally filed on April 15, 2019. Final results: \
       5,000,000 common shares were properly tendered. The Fund accepted 2,500,000 \
       shares for payment, a proration factor of 45.3%. POISON_RESULT_AMEND."
  in
  let f6_wrong_acc =
    make_filing
      "POISON_ACC_999"
      p1
      "SC TO-I"
      "2019-04-15"
      "POISON_WRONG_ACC Fund, Inc. is a closed-end management investment company."
  in
  let f7_date_mismatch =
    make_filing
      "0000770000-19-800007"
      p1
      "SC TO-I"
      "2019-04-15"
      "POISON_CO_ALPHA Fund, Inc. is a closed-end management investment company. It \
       offers to purchase up to 25% of its outstanding common shares at a price equal to \
       98% of net asset value per share. The offer will expire at 5:00 p.m. on May 17, \
       2019. The common shares are listed on the New York Stock Exchange."
  in
  let f8_not_in_index =
    make_filing
      "0000770000-19-800008"
      p1
      "SC TO-I"
      "2019-04-15"
      "POISON_CO_ALPHA Fund, Inc. is a closed-end management investment company. It \
       offers to purchase up to 25% of its outstanding common shares at a price equal to \
       98% of net asset value per share. The offer will expire at 5:00 p.m. on May 17, \
       2019. The common shares are listed on the New York Stock Exchange."
  in
  List.iter
    (fun (name, body) -> save_file (docs / name) body)
    [ "0000770000-19-800001.txt", W.submission f1
    ; "0000770000-19-800002.txt", W.submission f2
    ; "0000770000-19-800003.txt", W.submission f3
    ; "0000770000-19-800003.txt.gz", "POISON_DUPLICATE_GZIP $9.86"
    ; "0000770000-19-800004.txt", W.submission f4
    ; "0000770000-19-800005.txt", W.submission f5
    ; "0000770000-19-800006.txt", W.submission f6_wrong_acc
    ; "0000770000-19-800007.txt", W.submission f7_date_mismatch
    ; "0000770000-19-800008.txt", W.submission f8_not_in_index
    ; "0000770000-19-800009.txt", "<html>POISON_NO_HEADER $9.86</html>"
    ; ( "0000770000-19-800010.txt"
      , "<SEC-HEADER>\n\
         ACCESSION NUMBER: 0000770000-19-800010\n\
         </SEC-HEADER>\n\
         POISON_NO_DATE" )
    ; "0000770000-19-800011.txt.gz", "POISON_BAD_GZIP $9.86"
    ; "POISON_FILENAME_$9.86.txt", "POISON_NON_ACC_BODY"
    ];
  let idx_rows =
    [ row p1 "N-CSR" "2019-03-05"
    ; row p2 "N-CSR" "2019-03-05"
    ; row p3 "10-K" "2019-03-05"
    ; ( "0007000001"
      , "POISON_CO_ALPHA FUND"
      , "SC TO-I"
      , "2019-04-16"
      , "0000770000-19-800007" )
    ]
    @ List.concat_map W.rows_of [ f1; f2; f3; f4; f5 ]
  in
  let idx_file = idx_dir / "POISON_INDEX_FILE.idx" in
  save_file idx_file (W.index idx_rows);
  let out1 = root / "POISON_OUT_1"
  and out2 = root / "POISON_OUT_2" in
  let code1, stdout1, stderr1 =
    run_cmd [ "pilot"; "--docs"; docs; "--out"; out1; idx_file ]
  in
  equal "pilot exit" "0" (string_of_int code1);
  equal "pilot stderr empty" "" stderr1;
  let code2, stdout2, stderr2 =
    run_cmd [ "pilot"; "--docs"; docs; "--out"; out2; idx_file ]
  in
  equal "pilot second exit" "0" (string_of_int code2);
  equal "pilot second stderr empty" "" stderr2;
  equal "pilot stdout deterministic" stdout1 stdout2;
  equal
    "pilot.json deterministic"
    (read_file (out1 / "pilot.json"))
    (read_file (out2 / "pilot.json"));
  equal
    "pilot.tsv deterministic"
    (read_file (out1 / "pilot.tsv"))
    (read_file (out2 / "pilot.tsv"));
  let all_text =
    String.concat
      "\n"
      [ stdout1
      ; stderr1
      ; read_file (out1 / "pilot.json")
      ; read_file (out1 / "pilot.tsv")
      ]
  in
  List.iter
    (fun bad ->
       equal ("pilot leaks no " ^ bad) "false" (string_of_bool (contains all_text bad)))
    [ "POISON"
    ; "$9.86"
    ; "9.86"
    ; "$10.72"
    ; "10.72"
    ; "8.0%"
    ; "98%"
    ; "0.98"
    ; "97%"
    ; "0.97"
    ; "12.34"
    ; "4628000"
    ; "4,628,000"
    ; "5000000"
    ; "2500000"
    ; "45.3"
    ; "0.453"
    ; "25%"
    ; "10%"
    ; "ZZZ"
    ; "NYSE"
    ; "closing price"
    ; "pro rata basis"
    ; ".idx"
    ; ".txt"
    ];
  let j = Yojson.Safe.from_file (out1 / "pilot.json") in
  let open Yojson.Safe.Util in
  equal "pilot schema" "tender-pilot-v1" (to_string (member "schema" j));
  equal
    "pilot selected_accessions"
    "11"
    (string_of_int (to_int (member "selected_accessions" j)));
  equal
    "pilot ignored_non_accession_entries"
    "1"
    (string_of_int (to_int (member "ignored_non_accession_entries" j)));
  equal
    "pilot duplicate_accession_files"
    "1"
    (string_of_int (to_int (member "duplicate_accession_files" j)));
  let rows = table (out1 / "pilot.tsv") in
  equal "pilot.tsv rows" "11" (string_of_int (List.length rows));
  (* Freeze the public field order independently of the writer. *)
  let expected_category_fields =
    [ "header_status"
    ; "header_form"
    ; "accession_match"
    ; "issuer_match"
    ; "readable_docs"
    ; "security_evidence"
    ; "fund_evidence"
    ; "listing_evidence"
    ; "group_class"
    ; "expiry_clause"
    ; "price_formula"
    ; "size_clause"
    ; "proration_clause"
    ; "priority_clause"
    ]
  in
  equal
    "pilot.tsv header"
    (String.concat "\t" ("accession" :: expected_category_fields))
    (In_channel.with_open_bin (out1 / "pilot.tsv") input_line);
  let json_keys = List.map fst (to_assoc j) in
  let expected_json_keys =
    [ "schema"
    ; "synthetic"
    ; "index_files"
    ; "index_rows"
    ; "malformed_index_rows"
    ; "selected_accessions"
    ; "ignored_non_accession_entries"
    ; "duplicate_accession_files"
    ]
    @ expected_category_fields
  in
  equal
    "pilot.json exact keys and order"
    (String.concat "," expected_json_keys)
    (String.concat "," json_keys);
  let json_text = read_file (out1 / "pilot.json") in
  List.iter
    (fun row ->
       if contains json_text (List.assoc "accession" row)
       then failwith "pilot.json contains an accession")
    rows;
  let tally_tsv col =
    let values = List.map (List.assoc col) rows in
    let count v = List.length (List.filter (String.equal v) values) in
    `Assoc (List.map (fun v -> v, `Int (count v)) (List.sort_uniq String.compare values))
  in
  List.iter
    (fun col ->
       equal
         ("pilot.json counts match TSV for " ^ col)
         (Yojson.Safe.to_string (tally_tsv col))
         (Yojson.Safe.to_string (member col j)))
    expected_category_fields;
  let find_row acc = List.find (fun r -> List.assoc "accession" r = acc) rows in
  let check_row acc want =
    let r = find_row acc in
    List.iter (fun (k, v) -> equal (acc ^ " " ^ k) v (List.assoc k r)) want
  in
  check_row
    "0000770000-19-800001"
    [ "header_status", "ok"
    ; "header_form", "tender_original"
    ; "accession_match", "match"
    ; "issuer_match", "matched"
    ; "readable_docs", "present"
    ; "security_evidence", "common"
    ; "fund_evidence", "closed_end"
    ; "listing_evidence", "listed"
    ; "group_class", "listed_closed_end_fund"
    ; "expiry_clause", "stated"
    ; "price_formula", "nav_formula"
    ; "size_clause", "percent"
    ; "proration_clause", "pro_rata"
    ; "priority_clause", "odd_lots_priority"
    ];
  check_row
    "0000770000-19-800002"
    [ "header_status", "ok"
    ; "issuer_match", "matched"
    ; "security_evidence", "conflict"
    ; "fund_evidence", "closed_end"
    ; "listing_evidence", "conflict"
    ; "group_class", "unresolved"
    ; "expiry_clause", "conflict"
    ; "price_formula", "conflict"
    ; "size_clause", "conflict"
    ; "proration_clause", "conflict"
    ; "priority_clause", "none"
    ];
  check_row
    "0000770000-19-800003"
    [ "header_status", "ok"
    ; "issuer_match", "matched"
    ; "security_evidence", "unknown"
    ; "fund_evidence", "unknown"
    ; "listing_evidence", "unknown"
    ; "group_class", "unresolved"
    ; "expiry_clause", "unknown"
    ; "price_formula", "unknown"
    ; "size_clause", "unknown"
    ; "proration_clause", "unknown"
    ; "priority_clause", "unknown"
    ];
  check_row
    "0000770000-19-800004"
    [ "header_status", "ok"
    ; "issuer_match", "matched"
    ; "security_evidence", "common"
    ; "fund_evidence", "unknown"
    ; "listing_evidence", "listed"
    ; "group_class", "operating_company"
    ; "expiry_clause", "implausible"
    ; "price_formula", "fixed_usd"
    ; "size_clause", "shares"
    ];
  check_row
    "0000770000-19-800005"
    [ "header_status", "ok"
    ; "header_form", "tender_amendment"
    ; "issuer_match", "not_original"
    ; "security_evidence", "not_read"
    ; "price_formula", "not_read"
    ; "proration_clause", "not_read"
    ];
  check_row
    "0000770000-19-800006"
    [ "header_status", "ok"
    ; "accession_match", "mismatch"
    ; "issuer_match", "accession_mismatch"
    ; "security_evidence", "not_read"
    ; "price_formula", "not_read"
    ];
  check_row
    "0000770000-19-800007"
    [ "header_status", "ok"
    ; "issuer_match", "header_index_mismatch"
    ; "group_class", "not_read"
    ; "price_formula", "nav_formula"
    ];
  check_row
    "0000770000-19-800008"
    [ "header_status", "ok"
    ; "issuer_match", "not_in_index"
    ; "group_class", "not_read"
    ; "price_formula", "nav_formula"
    ];
  check_row
    "0000770000-19-800009"
    [ "header_status", "no_header"
    ; "issuer_match", "not_read"
    ; "price_formula", "not_read"
    ];
  check_row
    "0000770000-19-800010"
    [ "header_status", "no_filing_date"
    ; "issuer_match", "not_read"
    ; "price_formula", "not_read"
    ];
  check_row
    "0000770000-19-800011"
    [ "header_status", "damaged_gzip"
    ; "issuer_match", "not_read"
    ; "price_formula", "not_read"
    ]
;;

let pilot_refusals () =
  let root = fresh () in
  Sys.mkdir root 0o755;
  let f = fund 1 in
  let ok_idx = root / "POISON_OK.idx" in
  save_file ok_idx (W.index [ row f "N-CSR" "2026-09-01" ]);
  let ok_docs = root / "POISON_OK_DOCS" in
  Sys.mkdir ok_docs 0o755;
  let check_refused label want_err ?out args =
    let code, stdout, stderr = run_cmd args in
    equal (label ^ " exit") "2" (string_of_int code);
    equal (label ^ " stdout") "" stdout;
    equal (label ^ " stderr") ("mmtender pilot: " ^ want_err ^ "\n") stderr;
    equal
      (label ^ " no poison")
      "false"
      (string_of_bool (contains (stdout ^ stderr) "POISON"));
    Option.iter
      (fun o ->
         equal (label ^ " no out dir") "false" (string_of_bool (Sys.file_exists o)))
      out
  in
  (* Protected date in index *)
  let late_idx = root / "POISON_LATE.idx" in
  save_file late_idx (W.index [ row f "SC TO-I" "2026-11-02" ]);
  let out = root / "POISON_OUT_LATE_IDX" in
  check_refused
    "protected index"
    "refused_protected_window"
    ~out
    [ "pilot"; "--docs"; ok_docs; "--out"; out; late_idx ];
  (* Protected filed date in document *)
  let late_docs = root / "POISON_LATE_DOCS" in
  Sys.mkdir late_docs 0o755;
  let late_filing = offer f "2026-11-02" "2026-12-01" in
  save_file (late_docs / (late_filing.accession ^ ".txt")) (W.submission late_filing);
  let out = root / "POISON_OUT_LATE_DOC" in
  check_refused
    "protected doc filed"
    "refused_protected_window"
    ~out
    [ "pilot"; "--docs"; late_docs; "--out"; out; ok_idx ];
  (* Protected accepted date in document *)
  let late_acc_docs = root / "POISON_LATE_ACC_DOCS" in
  Sys.mkdir late_acc_docs 0o755;
  let late_acc_filing =
    { (offer f "2026-10-30" "2026-12-01") with accepted = Some "20261101101500" }
  in
  save_file
    (late_acc_docs / (late_acc_filing.accession ^ ".txt"))
    (W.submission late_acc_filing);
  let out = root / "POISON_OUT_LATE_ACC" in
  check_refused
    "protected doc accepted"
    "refused_protected_window"
    ~out
    [ "pilot"; "--docs"; late_acc_docs; "--out"; out; ok_idx ];
  (* Malformed index without header *)
  let bad_idx = root / "POISON_BAD_HDR.idx" in
  save_file bad_idx "<html>POISON_BLOCKED $9.86</html>";
  let out = root / "POISON_OUT_BAD_IDX" in
  check_refused
    "bad index header"
    "refused_index_format"
    ~out
    [ "pilot"; "--docs"; ok_docs; "--out"; out; bad_idx ];
  (* Missing index path *)
  let out = root / "POISON_OUT_MISSING_IDX" in
  check_refused
    "missing index"
    "refused_index_input"
    ~out
    [ "pilot"; "--docs"; ok_docs; "--out"; out; root / "POISON_NO_SUCH.idx" ];
  (* Missing docs dir *)
  let out = root / "POISON_OUT_MISSING_DOCS" in
  check_refused
    "missing docs"
    "refused_docs_dir"
    ~out
    [ "pilot"; "--docs"; root / "POISON_NO_DOCS"; "--out"; out; ok_idx ];
  (* Non-empty output dir *)
  let nonempty = root / "POISON_NONEMPTY" in
  Sys.mkdir nonempty 0o755;
  save_file (nonempty / "keep") "x";
  check_refused
    "non-empty out"
    "refused_output_dir"
    [ "pilot"; "--docs"; ok_docs; "--out"; nonempty; ok_idx ];
  (* Unknown or unsupported CLI flags with poison *)
  check_refused
    "unknown flag"
    "invalid_arguments"
    [ "pilot"; "--POISON_FLAG"; "--docs"; ok_docs; "--out"; root / "POISON_U"; ok_idx ];
  check_refused
    "unsupported --at"
    "invalid_arguments"
    [ "pilot"
    ; "--at"
    ; "2020-01-01T00:00:00"
    ; "--docs"
    ; ok_docs
    ; "--out"
    ; root / "POISON_AT"
    ; ok_idx
    ]
;;

let cases =
  [ "lookahead", lookahead
  ; "counting", counting
  ; "entry_terms", entry_terms
  ; "entry_population", entry_population
  ; "missing_expiry", missing_expiry
  ; "plain_numbers", plain_numbers
  ; "protected_window", protected_window
  ; "readability", readability
  ; "count_clause_suppression", count_clause_suppression
  ; "pilot_allowlist", pilot_allowlist
  ; "pilot_refusals", pilot_refusals
  ]
;;

let () =
  let wanted = List.tl (Array.to_list Sys.argv) in
  if List.exists (fun n -> not (List.mem_assoc n cases)) wanted
  then (
    prerr_endline ("cases: " ^ String.concat " " (List.map fst cases));
    exit 2);
  List.iter
    (fun (name, f) ->
       if wanted = [] || List.mem name wanted
       then (
         print_endline name;
         f ()))
    cases;
  if !failures > 0
  then (
    Printf.printf "%d failures\n" !failures;
    exit 1)
;;

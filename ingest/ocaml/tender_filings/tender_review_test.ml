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

(* A table as its rows of named cells. *)
let table path =
  match String.split_on_char '\n' (read_file path) |> List.filter (( <> ) "") with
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

let cases =
  [ "lookahead", lookahead
  ; "counting", counting
  ; "entry_terms", entry_terms
  ; "entry_population", entry_population
  ; "missing_expiry", missing_expiry
  ; "plain_numbers", plain_numbers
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

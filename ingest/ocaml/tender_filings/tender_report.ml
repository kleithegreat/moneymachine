module E = Tender_events
module C = Clauses
module I = Edgar_index

exception Refused of string

let refuse fmt = Printf.ksprintf (fun m -> raise (Refused m)) fmt

type interval =
  { from : string
  ; until : string
  }

let counted = { from = "2016-01-01"; until = "2026-10-31" }
let provisional_threshold = 200

type verdict =
  | Reached
  | Below
  | Undecided

let verdict ~threshold ~certain ~possible ~complete =
  if certain >= threshold
  then Reached
  else if complete && possible < threshold
  then Below
  else Undecided
;;

let ( / ) = Filename.concat
let inside i d = d >= i.from && d <= i.until

type loaded =
  { issuers : E.issuer list
  ; files : (string * string) list (* name, SHA-256 *)
  ; stats : I.stats
  ; gaps : (string * string) list
  ; interval_notices : int
  }

let sha256_file path =
  In_channel.with_open_bin path (fun ic ->
    let b = Bytes.create 65536 in
    let rec go ctx =
      match input ic b 0 (Bytes.length b) with
      | 0 -> Digestif.SHA256.(to_hex (get ctx))
      | n -> go (Digestif.SHA256.feed_bytes ctx ~off:0 ~len:n b)
    in
    go Digestif.SHA256.empty)
;;

let expand paths =
  List.concat_map
    (fun p ->
       if Sys.is_directory p
       then
         Sys.readdir p
         |> Array.to_list
         |> List.sort compare
         |> List.filter (fun f -> f.[0] <> '.')
         |> List.map (( / ) p)
       else [ p ])
    paths
;;

let load interval paths =
  let files = expand paths in
  if files = [] then refuse "no index files";
  let coverage = I.Coverage.create () in
  let wanted = Hashtbl.create 4096 in
  let notices = Hashtbl.create 4096 in
  let stats =
    List.fold_left
      (fun (a : I.stats) f ->
         let s =
           I.scan f (fun r ->
             I.Coverage.add coverage r.filed;
             match I.kind r.form with
             | Some (Tender_original | Tender_amendment | Pre_commencement) ->
               Hashtbl.replace wanted r.cik ()
             | Some Interval_notice when inside interval r.filed ->
               Hashtbl.replace notices r.accession ()
             | _ -> ())
         in
         { I.rows = a.rows + s.rows
         ; malformed = a.malformed + s.malformed
         ; malformed_tender = a.malformed_tender + s.malformed_tender
         })
      { I.rows = 0; malformed = 0; malformed_tender = 0 }
      files
  in
  let rows = Hashtbl.create 4096 in
  let seen = Hashtbl.create 65536 in
  List.iter
    (fun f ->
       ignore
         (I.scan f (fun r ->
            (* A filing can stand in a quarterly and a daily index. *)
            if
              Hashtbl.mem wanted r.cik
              && I.kind r.form <> None
              && not (Hashtbl.mem seen (r.cik, r.accession))
            then (
              Hashtbl.add seen (r.cik, r.accession) ();
              Hashtbl.replace
                rows
                r.cik
                (r :: Option.value ~default:[] (Hashtbl.find_opt rows r.cik))))
          : I.stats))
    files;
  let issuers =
    Hashtbl.fold
      (fun cik (rs : I.row list) acc ->
         let rs = List.sort compare rs in
         let latest =
           List.fold_left
             (fun (m : I.row) r -> if r.I.filed > m.filed then r else m)
             (List.hd rs)
             rs
         in
         { E.cik; company = latest.company; rows = rs } :: acc)
      rows
      []
    |> List.sort (fun (a : E.issuer) (b : E.issuer) -> compare a.cik b.cik)
  in
  { issuers
  ; files = List.map (fun f -> Filename.basename f, sha256_file f) files
  ; stats
  ; gaps = I.Coverage.gaps coverage ~from:interval.from ~until:interval.until
  ; interval_notices = Hashtbl.length notices
  }
;;

(* {2 Output} *)

let clean s =
  String.map (fun c -> if Char.code c < 32 || Char.code c > 126 then ' ' else c) s
  |> String.trim
;;

let cell s = if s = "" then "?" else clean s

let prepare out =
  if Sys.file_exists out
  then (
    if not (Sys.is_directory out && Sys.readdir out = [||])
    then refuse "%s exists and is not an empty directory" out)
  else Sys.mkdir out 0o755
;;

let save path s = Out_channel.with_open_bin path (fun oc -> output_string oc s)

let table path columns rows =
  Out_channel.with_open_bin path (fun oc ->
    let line cells = output_string oc (String.concat "\t" cells ^ "\n") in
    line columns;
    List.iter (fun r -> line (List.map cell r)) rows)
;;

let strings l = `List (List.map (fun s -> `String s) l)

let inputs (l : loaded) =
  [ ( "indexes"
    , `List
        (List.map
           (fun (n, h) -> `Assoc [ "name", `String n; "sha256", `String h ])
           l.files) )
  ; "index_rows", `Int l.stats.rows
  ; "malformed_rows", `Int l.stats.malformed
  ; "malformed_tender_rows", `Int l.stats.malformed_tender
  ; "date_gaps", strings (List.map (fun (a, b) -> a ^ ".." ^ b) l.gaps)
  ]
;;

(* {2 Planning} *)

(* Operating companies are left out only on positive evidence. *)
let may_be_fund (i : E.issuer) =
  let has k = List.exists (fun (r : I.row) -> I.kind r.form = Some k) i.rows in
  has Fund_report || has Interval_notice || has Bdc_election || not (has Operating_report)
;;

let plan interval l ~out =
  prepare out;
  let lead = Clock.add_days interval.from (-200) in
  let funds, others = List.partition may_be_fund l.issuers in
  let tender (i : E.issuer) =
    List.filter
      (fun (r : I.row) ->
         match I.kind r.form with
         | Some (Tender_original | Tender_amendment | Pre_commencement) ->
           r.filed >= lead && r.filed <= interval.until
         | _ -> false)
      i.rows
  in
  let fetch =
    List.concat_map tender funds
    |> List.sort_uniq (fun (a : I.row) (b : I.row) -> compare a.accession b.accession)
  in
  let originals is =
    List.concat_map tender is
    |> List.filter (fun (r : I.row) ->
      I.kind r.form = Some Tender_original && inside interval r.filed)
    |> List.length
  in
  table
    (out / "fetch.tsv")
    [ "accession"; "form"; "filed"; "path" ]
    (List.map
       (fun (r : I.row) ->
          [ r.accession
          ; r.form
          ; r.filed
          ; Printf.sprintf "edgar/data/%d/%s.txt" (int_of_string r.cik) r.accession
          ])
       fetch);
  let bound = originals funds + l.stats.malformed_tender in
  let complete = l.gaps = [] in
  let json =
    `Assoc
      ([ "schema", `String "tender-plan-v1"
       ; "from", `String interval.from
       ; "until", `String interval.until
       ; "to_fetch", `Int (List.length fetch)
       ; "originals_by_possible_funds", `Int bound
       ; "originals_by_operating_companies", `Int (originals others)
       ; "interval_fund_notices", `Int l.interval_notices
       ; "provisional_threshold", `Int provisional_threshold
       ; ( "already_below_threshold"
         , `Bool
             (verdict
                ~threshold:provisional_threshold
                ~certain:0
                ~possible:bound
                ~complete
              = Below) )
       ]
       @ inputs l)
  in
  save (out / "plan.json") (Yojson.Safe.pretty_to_string json ^ "\n");
  json
;;

(* {2 Counting} *)

type options =
  { at : string option
  ; synthetic : bool
  ; cost_bp : (float * float) option
  }

type standing =
  | Counted
  | Possible
  | Excluded

let standing (e : E.event) =
  match e.group with
  | Listed_fund _ -> Counted
  | Unresolved { could_be_listed = true; _ } -> Possible
  | _ -> Excluded
;;

let detail (e : E.event) =
  match e.group with
  | Listed_fund x | Business_development x -> x
  | Unresolved { reason; could_be_listed } ->
    if could_be_listed then reason else reason ^ "/not_listed"
  | _ -> ""
;;

let get e f = Option.value ~default:"" (E.value e f)

let columns : C.field list =
  [ Expiry
  ; Price
  ; Nav_reference
  ; Size_percent
  ; Size_shares
  ; Size_usd
  ; Minimum
  ; Conditions
  ; Odd_lots
  ; Adviser
  ; Tendered
  ; Accepted
  ; Accept_rate
  ; Result_stage
  ; Cancelled
  ]
;;

let clock_name = function
  | Submission.Accepted -> "accepted"
  | Next_morning -> "next_morning"
  | Filing_day -> "filing_day"
;;

let is_nav e = String.starts_with ~prefix:"nav:" (get e C.Price)

let is_partial e =
  match float_of_string_opt (get e C.Size_percent) with
  | Some p -> p < 100.
  | None -> E.value e Size_shares <> None || E.value e Size_usd <> None
;;

let proration_readable e =
  E.value e C.Accept_rate <> None
  || (E.value e Accepted <> None && E.value e Tendered <> None)
;;

let tally values =
  let t = Hashtbl.create 16 in
  List.iter
    (fun v -> Hashtbl.replace t v (1 + Option.value ~default:0 (Hashtbl.find_opt t v)))
    values;
  Hashtbl.fold (fun k n acc -> (k, n) :: acc) t [] |> List.sort compare
;;

let counts l = `Assoc (List.map (fun (k, n) -> k, `Int n) l)

let batch e =
  match E.value e C.Adviser with
  | None -> "?"
  | Some a -> a ^ "|" ^ String.sub e.launched 0 7
;;

(* Weekdays from the expiration until payment or return of the shares. ASSUMPTION. *)
let settlement_weekdays = 5

let power_columns =
  [ "event_id"
  ; "hypothesis"
  ; "issuer_key"
  ; "family_key"
  ; "sector"
  ; "batch_key"
  ; "known_at"
  ; "entry_date"
  ; "event_date"
  ; "hold_sessions"
  ; "size_over_volume_low"
  ; "size_over_volume_high"
  ; "ceiling_bp_low"
  ; "ceiling_bp_high"
  ; "fill_low"
  ; "fill_high"
  ; "cost_bp_low"
  ; "cost_bp_high"
  ; "executable"
  ; "synthetic"
  ]
;;

(* The premium needs a price, so the ceiling stays unknown. If every holder tenders, the share
   taken equals the size sought: that is the lowest fill an offer can have. *)
let power_row o (e : E.event) =
  let entry = Clock.next_weekday (Clock.date_of e.usable) in
  let expiry = Option.map (fun s -> String.sub s 0 10) (E.value e C.Expiry) in
  let hold =
    match expiry with
    | Some x when x >= entry ->
      string_of_int (1 + Clock.weekdays_between entry x + settlement_weekdays)
    | _ -> "?"
  in
  let floor =
    match float_of_string_opt (get e C.Size_percent) with
    | Some p -> C.fraction_of_percent p
    | None -> "?"
  in
  let bp v = Printf.sprintf "%g" v in
  let low, high =
    match o.cost_bp with
    | Some (a, b) -> bp a, bp b
    | None -> "?", "?"
  in
  [ e.id
  ; "24C"
  ; e.cik
  ; get e C.Adviser
  ; "?"
  ; batch e
  ; (if e.clock = Filing_day then e.launched else Clock.to_utc e.usable)
  ; entry
  ; Option.value ~default:"?" expiry
  ; hold
  ; "?"
  ; "?"
  ; "?"
  ; "?"
  ; floor
  ; "1"
  ; low
  ; high
  ; "yes"
  ; (if o.synthetic then "yes" else "no")
  ]
;;

let sample_size = 50

(* A fixed order that nobody chose: the hash of the event's identity. *)
let sample events =
  List.map (fun (e : E.event) -> Digestif.SHA256.(to_hex (digest_string e.id)), e) events
  |> List.sort compare
  |> List.filteri (fun i _ -> i < sample_size)
  |> List.map snd
;;

let markdown json =
  let open Yojson.Safe.Util in
  let i k = to_int (member k json)
  and s k = to_string (member k json) in
  let b = Buffer.create 2048 in
  let line fmt = Printf.ksprintf (fun s -> Buffer.add_string b (s ^ "\n")) fmt in
  line "# Listed closed-end fund tender offers, %s to %s\n" (s "from") (s "until");
  if to_bool (member "synthetic" json)
  then line "**Synthetic input. Not evidence about a market.**\n";
  line
    "**%s.** Certain: %d. Possible at most: %d. The threshold of %d is PROVISIONAL.\n"
    (s "verdict")
    (i "certain")
    (i "possible_at_most")
    (i "provisional_threshold");
  let section title key =
    line "| %s | Count |\n|---|---:|" title;
    List.iter (fun (k, v) -> line "| %s | %d |" k (to_int v)) (to_assoc (member key json));
    line ""
  in
  section "Group" "groups";
  section "Certain offers, by launch year" "by_year";
  section "Certain offers, detail" "certain_detail";
  section "Abstentions, certain offers" "abstentions";
  section "Unresolved, by reason" "unresolved";
  section "Input problems" "input_problems";
  let gaps = to_list (member "date_gaps" json) in
  if gaps <> []
  then
    line
      "**Index gaps:** %s. A result below the threshold is not reported while any remain."
      (String.concat ", " (List.map to_string gaps));
  Buffer.contents b
;;

let count interval o l ~docs ~out =
  prepare out;
  let sources = Hashtbl.create 1024 in
  let memo = Hashtbl.create 1024 in
  let read accession =
    match Hashtbl.find_opt memo accession with
    | Some r -> r
    | None ->
      let plain = docs / (accession ^ ".txt") in
      let path = if Sys.file_exists plain then plain else plain ^ ".gz" in
      let r =
        if not (Sys.file_exists path)
        then Error E.Missing
        else (
          match Submission.read path with
          | s ->
            Hashtbl.replace sources accession (s.sha256, Submission.usable s.header);
            (match E.facts s with
             | Some x -> Ok x
             | None -> Error (E.Unreadable "form_differs_from_index"))
          | exception Submission.Refused m -> Error (E.Unreadable m)
          | exception (Gzip.Error _ | End_of_file) -> Error (E.Unreadable "damaged_gzip"))
      in
      Hashtbl.replace memo accession r;
      r
  in
  let considered = List.filter may_be_fund l.issuers in
  let outcome = E.build ?until:o.at considered read in
  let events =
    List.filter (fun (e : E.event) -> inside interval e.launched) outcome.events
  in
  let certain = List.filter (fun e -> standing e = Counted) events in
  let possible = List.filter (fun e -> standing e = Possible) events in
  let in_interval (_, d, _) = inside interval d in
  let orphans = List.filter in_interval outcome.orphans in
  let unread = List.filter (fun (_, d, _, _) -> inside interval d) outcome.unread in
  let is_original (cik, _, accession, _) =
    List.exists
      (fun (i : E.issuer) ->
         i.cik = cik
         && List.exists
              (fun (r : I.row) ->
                 r.accession = accession && I.kind r.form = Some Tender_original)
              i.rows)
      considered
  in
  let unread_originals = List.filter is_original unread in
  let at_most =
    List.length certain
    + List.length possible
    + List.length orphans
    + List.length unread_originals
    + l.stats.malformed_tender
  in
  let complete = l.gaps = [] in
  let v =
    verdict
      ~threshold:provisional_threshold
      ~certain:(List.length certain)
      ~possible:at_most
      ~complete
  in
  let word (e : E.event) =
    match standing e with
    | Counted -> "certain"
    | Possible -> "possible"
    | Excluded -> "no"
  in
  table
    (out / "events.tsv")
    ([ "event_id"
     ; "cik"
     ; "company"
     ; "group"
     ; "detail"
     ; "counted"
     ; "launched"
     ; "usable_et"
     ; "clock"
     ; "announced_et"
     ; "deregistered"
     ; "filings"
     ]
     @ List.map C.name columns)
    (List.map
       (fun (e : E.event) ->
          [ e.id
          ; e.cik
          ; e.company
          ; E.group_name e.group
          ; detail e
          ; word e
          ; e.launched
          ; e.usable
          ; clock_name e.clock
          ; Option.value ~default:"" e.announced
          ; Option.value ~default:"" e.deregistered
          ; string_of_int (1 + List.length e.folded)
          ]
          @ List.map (get e) columns)
       events);
  table
    (out / "history.tsv")
    [ "event_id"
    ; "field"
    ; "value"
    ; "usable_et"
    ; "accession"
    ; "document"
    ; "offset"
    ; "clause"
    ]
    (List.concat_map
       (fun (e : E.event) ->
          List.map
            (fun (h : E.entry) ->
               [ e.id
               ; C.name h.field
               ; h.value
               ; h.usable
               ; h.accession
               ; h.cite.doc_type
               ; string_of_int h.cite.offset
               ; h.cite.clause
               ])
            e.history)
       events);
  table
    (out / "abstentions.tsv")
    [ "event_id"; "field"; "reason"; "accession" ]
    (List.concat_map
       (fun (e : E.event) ->
          List.map
            (fun (a : E.abstention) -> [ e.id; a.what; a.why; a.source ])
            e.abstentions)
       events);
  table
    (out / "unlinked.tsv")
    [ "cik"; "filed"; "accession"; "reason" ]
    (List.map (fun (c, d, a) -> [ c; d; a; "amendment_fits_no_single_offer" ]) orphans
     @ List.map
         (fun (c, d, a, why) ->
            [ c
            ; d
            ; a
            ; (match (why : E.unread) with
               | Missing -> "document_missing"
               | Unreadable m -> m)
            ])
         unread);
  table
    (out / "sources.tsv")
    [ "accession"; "sha256"; "usable_et" ]
    (Hashtbl.fold (fun a (h, u) acc -> [ a; h; u ] :: acc) sources [] |> List.sort compare);
  let chosen = sample certain in
  table
    (out / "sample.tsv")
    [ "event_id"
    ; "launched"
    ; "expiry"
    ; "price"
    ; "accept_rate"
    ; "expiry_ok"
    ; "price_ok"
    ; "proration_ok"
    ]
    (List.map
       (fun (e : E.event) ->
          [ e.id; e.launched; get e Expiry; get e Price; get e Accept_rate; ""; ""; "" ])
       chosen);
  table (out / "events-27h.tsv") power_columns (List.map (power_row o) certain);
  let n p = List.length (List.filter p certain) in
  let share p l = List.length (List.filter p l) in
  let distinct f = List.length (List.sort_uniq compare (List.map f certain)) in
  let json =
    `Assoc
      ([ "schema", `String "tender-count-v1"
       ; "from", `String interval.from
       ; "until", `String interval.until
       ; ( "known_at"
         , match o.at with
           | None -> `Null
           | Some t -> `String t )
       ; "synthetic", `Bool o.synthetic
       ; ( "verdict"
         , `String
             (match v with
              | Reached -> "At or above the provisional threshold"
              | Below -> "Below the provisional threshold"
              | Undecided -> "Undecided") )
       ; "provisional_threshold", `Int provisional_threshold
       ; "certain", `Int (List.length certain)
       ; "possible_at_most", `Int at_most
       ; ( "groups"
         , counts (tally (List.map (fun (e : E.event) -> E.group_name e.group) events)) )
       ; ( "by_year"
         , counts
             (tally (List.map (fun (e : E.event) -> String.sub e.launched 0 4) certain)) )
       ; ( "certain_detail"
         , counts
             [ "distinct issuers", distinct (fun (e : E.event) -> e.cik)
             ; "distinct advisers named", distinct (fun e -> get e Adviser)
             ; "distinct adviser-months", distinct batch
             ; "price is a share of NAV", n is_nav
             ; ( "and only part of the shares is sought"
               , n (fun e -> is_nav e && is_partial e) )
             ; "cancelled", n (fun e -> E.value e Cancelled <> None)
             ; ( "extended"
               , n (fun e ->
                   List.length
                     (List.filter (fun (h : E.entry) -> h.field = Expiry) e.history)
                   > 1) )
             ; "final acceptance found", n proration_readable
             ; "fund deregistered later", n (fun e -> e.deregistered <> None)
             ; "no acceptance time", n (fun e -> e.clock = Filing_day)
             ] )
       ; ( "abstentions"
         , counts
             (tally
                (List.concat_map
                   (fun (e : E.event) ->
                      List.map
                        (fun (a : E.abstention) -> a.what ^ ": " ^ a.why)
                        e.abstentions)
                   certain)) )
       ; ( "unresolved"
         , counts
             (tally
                (List.filter_map
                   (fun (e : E.event) ->
                      match e.group with
                      | Unresolved _ -> Some (detail e)
                      | _ -> None)
                   events)) )
       ; ( "input_problems"
         , counts
             [ "originals missing or unreadable", List.length unread_originals
             ; ( "amendments missing or unreadable"
               , List.length unread - List.length unread_originals )
             ; "amendments that fit no single offer", List.length orphans
             ; "announced, never offered", outcome.announced_only
             ; "interval fund notices, not tender statements", l.interval_notices
             ; ( "companies left out as operating companies"
               , List.length l.issuers - List.length considered )
             ; "malformed index rows", l.stats.malformed
             ] )
       ; ( "sample"
         , counts
             [ "offers", List.length chosen
             ; "expiry read", share (fun e -> E.value e C.Expiry <> None) chosen
             ; "price read", share (fun e -> E.value e C.Price <> None) chosen
             ; "proration read", share proration_readable chosen
             ] )
       ]
       @ inputs l)
  in
  save (out / "summary.json") (Yojson.Safe.pretty_to_string json ^ "\n");
  save (out / "summary.md") (markdown json);
  json
;;

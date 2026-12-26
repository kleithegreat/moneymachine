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
  ; coverage : I.Coverage.t
  ; notices : (string, string) Hashtbl.t (* accession to filing date *)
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
               Hashtbl.replace notices r.accession r.filed
             | _ -> ())
         in
         { I.rows = a.rows + s.rows
         ; malformed = a.malformed + s.malformed
         ; malformed_tender = s.malformed_tender @ a.malformed_tender
         })
      { I.rows = 0; malformed = 0; malformed_tender = [] }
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
  ; coverage
  ; notices
  }
;;

(* {2 What an answer may use at an instant} *)

(* The index of a day is out by the next day. *)
let last_day interval = function
  | None -> interval.until
  | Some t -> min interval.until (Clock.add_days (Clock.date_of t) (-1))
;;

let gaps interval ~at l =
  I.Coverage.gaps l.coverage ~from:interval.from ~until:(last_day interval at)
;;

let notices interval ~at l =
  let last = last_day interval at in
  Hashtbl.fold (fun _ d n -> if d <= last then n + 1 else n) l.notices 0
;;

(* A malformed row without a date could belong anywhere, so it counts. *)
let malformed_tender interval ~at l =
  let last = last_day interval at in
  List.length
    (List.filter
       (Option.fold ~none:true ~some:(fun d -> d >= interval.from && d <= last))
       l.stats.malformed_tender)
;;

(* {2 Output} *)

let clean s =
  String.map (fun c -> if Char.code c < 32 || Char.code c > 126 then ' ' else c) s
  |> String.trim
;;

let cell s =
  match clean s with
  | "" -> "?"
  | s -> s
;;

let prepare out =
  if Sys.file_exists out
  then (
    if not (Sys.is_directory out && Sys.readdir out = [||])
    then refuse "%s exists and is not an empty directory" out)
  else Sys.mkdir out 0o755
;;

let save path s = Out_channel.with_open_bin path (fun oc -> output_string oc s)

(* [notes] go between the header and the rows. *)
let table ?(notes = []) path columns rows =
  Out_channel.with_open_bin path (fun oc ->
    let line cells = output_string oc (String.concat "\t" cells ^ "\n") in
    line columns;
    List.iter line notes;
    List.iter (fun r -> line (List.map cell r)) rows)
;;

let strings l = `List (List.map (fun s -> `String s) l)

let inputs interval ~at (l : loaded) =
  [ ( "indexes"
    , `List
        (List.map
           (fun (n, h) -> `Assoc [ "name", `String n; "sha256", `String h ])
           l.files) )
  ; "index_rows", `Int l.stats.rows
  ; "malformed_rows", `Int l.stats.malformed
  ; "malformed_tender_rows", `Int (malformed_tender interval ~at l)
  ; "date_gaps", strings (List.map (fun (a, b) -> a ^ ".." ^ b) (gaps interval ~at l))
  ]
;;

(* {2 Planning} *)

(* A company is skipped only when every original it filed came from an operating company on the
   evidence of its day, as [count] will judge it. *)
let plan interval l ~out =
  prepare out;
  let at = None in
  let lead = Clock.add_days interval.from (-200) in
  let tender (i : E.issuer) =
    List.filter
      (fun (r : I.row) ->
         match I.kind r.form with
         | Some (Tender_original | Tender_amendment | Pre_commencement) ->
           r.filed >= lead && r.filed <= interval.until
         | _ -> false)
      i.rows
  in
  let operating (i : E.issuer) (r : I.row) =
    E.clearly_operating ~rows:i.rows ~before:r.filed
  in
  let fetch =
    List.concat_map
      (fun i ->
         let rows = tender i in
         if List.for_all (operating i) rows then [] else rows)
      l.issuers
    |> List.sort_uniq (fun (a : I.row) (b : I.row) -> compare a.accession b.accession)
  in
  let of_operating, of_others =
    List.concat_map
      (fun i ->
         tender i
         |> List.filter (fun (r : I.row) ->
           I.kind r.form = Some Tender_original && inside interval r.filed)
         |> List.map (operating i))
      l.issuers
    |> List.partition Fun.id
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
  let bound = List.length of_others + malformed_tender interval ~at l in
  let complete = gaps interval ~at l = [] in
  let json =
    `Assoc
      ([ "schema", `String "tender-plan-v1"
       ; "from", `String interval.from
       ; "until", `String interval.until
       ; "to_fetch", `Int (List.length fetch)
       ; "originals_by_possible_funds", `Int bound
       ; "originals_by_operating_companies", `Int (List.length of_operating)
       ; "interval_fund_notices", `Int (notices interval ~at l)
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
       @ inputs interval ~at l)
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

(* The share of tendered stock that was finally taken. A rule for taking it is [Proration_rule]. *)
let acceptance_found e =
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

(* {2 At entry, and afterwards} *)

(* The design buys at the open of the first weekday after the statement could be used. *)
type entry =
  { date : string
  ; decided : string (** the last second before that open, New York time *)
  }

let entry (e : E.event) =
  let date = Clock.next_weekday (Clock.date_of e.usable) in
  { date; decided = date ^ "T09:29:59" }
;;

let at_entry e f = E.value ~at:(entry e).decided e f

(* When the last of the terms that stand at entry became usable. *)
let terms_known (e : E.event) =
  let n = entry e in
  List.fold_left
    (fun m (h : E.entry) -> if h.usable <= n.decided then max m h.usable else m)
    e.usable
    e.history
;;

let terms : C.field list =
  [ Expiry; Price; Nav_reference; Size_percent; Size_shares; Size_usd; Minimum ]
;;

(* An "odd lots first" clause names no quantity. Until someone reads one, the floor below treats
   every holder alike, which is too kind to an ordinary holder. *)
let priority e =
  match at_entry e C.Odd_lots with
  | Some "no" -> "none"
  | Some _ -> "odd_lots_first_quantity_unknown"
  | None -> "not_stated"
;;

(* If every holder tenders and all are treated alike, the share taken equals the size sought. *)
let floor_if_completed e =
  match Option.bind (at_entry e C.Size_percent) float_of_string_opt with
  | Some p when at_entry e C.Cancelled = None -> C.fraction_of_percent (min p 100.)
  | _ -> "?"
;;

(* {2 The protected window}

   The modeled hold runs from the entry through the expiry to the last settlement day, all as known at
   entry. An offer whose hold has a day in the window stays in every count and is left out of
   events-27h.tsv, whatever the reader there can see in its columns. *)

let rec settled day n = if n = 0 then day else settled (Clock.next_weekday day) (n - 1)
let reaches day = settled day settlement_weekdays >= Clock.protected_from
let date_at_entry e = Option.map (fun s -> String.sub s 0 10) (at_entry e C.Expiry)

(* The first reason that applies. The entry is always before the window's end, so an expiry beyond it
   leaves the whole window inside the hold. An unknown expiry gives no reason. *)
let left_out e =
  let day = (entry e).date in
  if day >= Clock.protected_from
  then Some "entry_protected"
  else (
    match date_at_entry e with
    | Some x when x >= Clock.protected_from -> Some "expiry_protected"
    | Some x when reaches (max x day) -> Some "settlement_protected"
    | _ -> None)
;;

let reasons = [ "entry_protected"; "expiry_protected"; "settlement_protected" ]

let entry_columns =
  [ "event_id"
  ; "group"
  ; "counted"
  ; "launched"
  ; "entry_date"
  ; "decided_et"
  ; "terms_known_et"
  ]
  @ List.map C.name terms
  @ [ "adviser"
    ; "cancelled"
    ; "priority"
    ; "floor_if_completed_and_equal_priority"
    ; "proration_rule"
    ; "in_events_27h"
    ]
;;

let entry_row word e =
  let get f = Option.value ~default:"" (at_entry e f) in
  let n = entry e in
  [ e.E.id; E.group_name e.group; word e; e.launched; n.date; n.decided; terms_known e ]
  @ List.map get terms
  @ [ get Adviser
    ; get Cancelled
    ; priority e
    ; floor_if_completed e
    ; get Proration_rule
    ; (if standing e = Counted
       then Option.value ~default:"yes" (left_out e)
       else "not_counted")
    ]
;;

let outcome_columns =
  [ "event_id"
  ; "changed_after_entry"
  ; "final_expiry"
  ; "final_expiry_known_et"
  ; "cancelled"
  ; "cancelled_known_et"
  ; "accept_rate"
  ; "accept_rate_known_et"
  ; "result_stage"
  ; "deregistered"
  ]
;;

let outcome_row (e : E.event) =
  let n = entry e in
  let known f =
    List.fold_left
      (fun m (h : E.entry) -> if h.field = f then h.usable else m)
      ""
      e.history
  in
  let changed =
    List.filter
      (fun f ->
         List.exists (fun (h : E.entry) -> h.field = f && h.usable > n.decided) e.history)
      terms
  in
  [ e.id
  ; String.concat "," (List.map C.name changed)
  ; get e Expiry
  ; known Expiry
  ; get e Cancelled
  ; known Cancelled
  ; get e Accept_rate
  ; known Accept_rate
  ; get e Result_stage
  ; Option.value ~default:"" e.deregistered
  ]
;;

(* Only what stood at entry. An offer cancelled later keeps its row, unmarked, because nobody could
   have left it out. The premium needs a price, so the ceiling stays unknown. The lowest fill is
   zero: until it ends, any offer can be cancelled. *)
let power_row o (e : E.event) =
  let n = entry e in
  let expiry = date_at_entry e in
  let hold =
    match expiry with
    | Some x when x >= n.date ->
      string_of_int (1 + Clock.weekdays_between n.date x + settlement_weekdays)
    | _ -> "?"
  in
  let low, high =
    match o.cost_bp with
    | Some (a, b) -> C.decimal a, C.decimal b
    | None -> "?", "?"
  in
  let gone = at_entry e C.Cancelled <> None in
  let known = terms_known e in
  [ e.id
  ; "24C"
  ; e.cik
  ; Option.value ~default:"" (at_entry e C.Adviser)
  ; "?"
  ; batch e
  ; (if e.clock = Filing_day && known = e.usable then e.launched else Clock.to_utc known)
  ; n.date
  ; Option.value ~default:"?" expiry
  ; hold
  ; "?"
  ; "?"
  ; "?"
  ; "?"
  ; "0"
  ; (if gone then "0" else "1")
  ; low
  ; high
  ; (if gone then "no" else "yes")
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

(* What a reviewer sees of an offer: terms as they stood at entry, each with its place in the filing.
   Whatever came later is in a file of its own, so that it can't steer the reading. *)
let reviewed : C.field list = [ Expiry; Price; Proration_rule ]

let sample_columns =
  [ "event_id"; "launched"; "entry_date"; "decided_et" ]
  @ List.concat_map
      (fun f ->
         C.name f
         :: List.map
              (fun s -> C.name f ^ s)
              [ "_accession"; "_document"; "_offset"; "_clause" ])
      reviewed
  @ List.map (fun f -> C.name f ^ "_ok") reviewed
;;

let sample_row (e : E.event) =
  let n = entry e in
  let standing f =
    List.fold_left
      (fun last (h : E.entry) ->
         if h.field = f && h.usable <= n.decided then Some h else last)
      None
      e.history
  in
  [ e.id; e.launched; n.date; n.decided ]
  @ List.concat_map
      (fun f ->
         match standing f with
         | None -> [ ""; ""; ""; ""; "" ]
         | Some h ->
           [ h.value
           ; h.accession
           ; h.cite.doc_type
           ; string_of_int h.cite.offset
           ; h.cite.clause
           ])
      reviewed
  @ List.map (fun _ -> "") reviewed
;;

let sample_later_columns =
  [ "event_id"
  ; "field"
  ; "value"
  ; "known_et"
  ; "accession"
  ; "document"
  ; "offset"
  ; "clause"
  ]
;;

(* Every id has a row, so that both files list the same offers. *)
let sample_later_rows (e : E.event) =
  let n = entry e in
  match List.filter (fun (h : E.entry) -> h.usable > n.decided) e.history with
  | [] -> [ [ e.id; "nothing_later"; ""; ""; ""; ""; ""; "" ] ]
  | later ->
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
      later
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
  section "`events-27h.tsv`" "events_27h";
  if
    List.exists
      (fun r -> to_int (member ("left out: " ^ r) (member "events_27h" json)) > 0)
      reasons
  then
    line
      "The offers left out are in every count above. Their modeled hold has a day in the \
       protected window, so the power file says nothing about them.\n";
  section "Readability sample, terms at entry (the memo's second test)" "sample";
  section "The same offers after entry (not part of that test)" "sample_later";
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
  let outcome = E.build ?until:o.at l.issuers read in
  let events =
    List.filter (fun (e : E.event) -> inside interval e.launched) outcome.events
  in
  let certain = List.filter (fun e -> standing e = Counted) events in
  let possible = List.filter (fun e -> standing e = Possible) events in
  let in_interval (_, d, _) = inside interval d in
  let rows_of =
    let t = Hashtbl.create 1024 in
    List.iter (fun (i : E.issuer) -> Hashtbl.replace t i.cik i.rows) l.issuers;
    fun cik -> Option.value ~default:[] (Hashtbl.find_opt t cik)
  in
  (* What a filer was is judged by rows older than the filing, so later rows change nothing. *)
  let operating cik filed = E.clearly_operating ~rows:(rows_of cik) ~before:filed in
  let orphans =
    List.filter
      (fun ((cik, d, _) as x) -> in_interval x && not (operating cik d))
      outcome.orphans
  in
  let is_original cik accession =
    List.exists
      (fun (r : I.row) -> r.accession = accession && I.kind r.form = Some Tender_original)
      (rows_of cik)
  in
  let of_operating, unread =
    List.filter (fun (_, d, _, _) -> inside interval d) outcome.unread
    |> List.partition (fun (cik, d, _, _) -> operating cik d)
  in
  let unread_originals = List.filter (fun (cik, _, a, _) -> is_original cik a) unread in
  let at_most =
    List.length certain
    + List.length possible
    + List.length orphans
    + List.length unread_originals
    + malformed_tender interval ~at:o.at l
  in
  let complete = gaps interval ~at:o.at l = [] in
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
  table (out / "sample.tsv") sample_columns (List.map sample_row chosen);
  table
    (out / "sample_later.tsv")
    sample_later_columns
    (List.concat_map sample_later_rows chosen);
  table (out / "entry.tsv") entry_columns (List.map (entry_row word) events);
  table (out / "outcomes.tsv") outcome_columns (List.map outcome_row events);
  let kept = List.filter (fun e -> left_out e = None) certain in
  let dropped =
    List.map
      (fun r -> r, List.length (List.filter (fun e -> left_out e = Some r) certain))
      reasons
  in
  table
    (out / "events-27h.tsv")
    power_columns
    (List.map (power_row o) kept)
    ~notes:
      (List.filter_map
         (fun (r, n) ->
            if n > 0 then Some [ "#excluded"; "24C"; r; string_of_int n ] else None)
         dropped);
  let n p = List.length (List.filter p certain) in
  let share p l = List.length (List.filter p l) in
  let undated e = date_at_entry e = None in
  let read_at_entry f e = at_entry e f <> None in
  let after_entry f (e : E.event) =
    List.exists
      (fun (h : E.entry) -> h.field = f && h.usable > (entry e).decided)
      e.history
  in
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
             ; "proration rule stated", n (read_at_entry C.Proration_rule)
             ; "final acceptance found", n acceptance_found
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
             ; "interval fund notices, not tender statements", notices interval ~at:o.at l
             ; "filings by operating companies, not read", List.length of_operating
             ; "malformed index rows", l.stats.malformed
             ] )
       ; ( "events_27h"
         , counts
             ([ "rows", List.length kept ]
              @ List.map (fun (r, n) -> "left out: " ^ r, n) dropped
              @ [ "kept with no known expiry", share undated kept
                ; ( "of these, launched late enough to reach the window"
                  , share
                      (fun e ->
                         undated e && reaches (Clock.add_days e.launched E.longest_days))
                      kept )
                ; ( "kept, though a later extension reaches the window"
                  , share
                      (fun e ->
                         after_entry C.Expiry e
                         && Option.fold
                              ~none:false
                              ~some:(fun s -> reaches (String.sub s 0 10))
                              (E.value e C.Expiry))
                      kept )
                ]) )
       ; ( "sample"
         , counts
             [ "offers", List.length chosen
             ; "expiry read", share (read_at_entry C.Expiry) chosen
             ; "price read", share (read_at_entry C.Price) chosen
             ; "proration rule read", share (read_at_entry C.Proration_rule) chosen
             ; ( "all three read"
               , share
                   (fun e -> List.for_all (fun f -> read_at_entry f e) reviewed)
                   chosen )
             ] )
       ; ( "sample_later"
         , counts
             [ "expiry changed", share (after_entry C.Expiry) chosen
             ; "cancelled", share (after_entry C.Cancelled) chosen
             ; "final acceptance found", share acceptance_found chosen
             ] )
       ]
       @ inputs interval ~at:o.at l)
  in
  save (out / "summary.json") (Yojson.Safe.pretty_to_string json ^ "\n");
  save (out / "summary.md") (markdown json);
  json
;;

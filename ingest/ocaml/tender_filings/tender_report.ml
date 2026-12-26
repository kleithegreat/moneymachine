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

(* Real filings can carry trading prices adjacent to matched clauses, so suppress all raw snippets
   outside synthetic runs. *)
let clause_cell ~synthetic clause = if synthetic then clause else "suppressed"

let sample_row ~synthetic (e : E.event) =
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
           ; clause_cell ~synthetic h.cite.clause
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
let sample_later_rows ~synthetic (e : E.event) =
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
         ; clause_cell ~synthetic h.cite.clause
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
               ; clause_cell ~synthetic:o.synthetic h.cite.clause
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
    sample_columns
    (List.map (sample_row ~synthetic:o.synthetic) chosen);
  table
    (out / "sample_later.tsv")
    sample_later_columns
    (List.concat_map (sample_later_rows ~synthetic:o.synthetic) chosen);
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

(* {2 Offline pilot}

   Pilot outputs are constructed solely from validated accessions, closed categorical variants and
   integer counts so that free text, clauses, company names, filenames, exception strings, results
   and numeric economic values cannot cross the boundary. *)

exception Pilot_refused of string

let pilot_refuse code = raise (Pilot_refused code)

let is_digit = function
  | '0' .. '9' -> true
  | _ -> false
;;

let valid_accession s =
  String.length s = 20
  && s.[10] = '-'
  && s.[13] = '-'
  && String.for_all is_digit (String.sub s 0 10)
  && String.for_all is_digit (String.sub s 11 2)
  && String.for_all is_digit (String.sub s 14 6)
;;

let accession_of_filename f =
  let base =
    if Filename.check_suffix f ".txt.gz"
    then Some (Filename.chop_suffix f ".txt.gz", `Gz)
    else if Filename.check_suffix f ".txt"
    then Some (Filename.chop_suffix f ".txt", `Plain)
    else None
  in
  match base with
  | Some (acc, kind) when valid_accession acc -> Some (acc, kind)
  | _ -> None
;;

let select_pilot_docs docs =
  let entries =
    try
      if not (Sys.file_exists docs && Sys.is_directory docs)
      then pilot_refuse "refused_docs_dir";
      Sys.readdir docs |> Array.to_list |> List.sort compare
    with
    | Pilot_refused _ as e -> raise e
    | _ -> pilot_refuse "refused_docs_dir"
  in
  let by_acc = Hashtbl.create 32 in
  let ignored = ref 0 in
  let duplicates = ref 0 in
  List.iter
    (fun f ->
       match accession_of_filename f with
       | None -> incr ignored
       | Some (acc, kind) ->
         let path = docs / f in
         (match Hashtbl.find_opt by_acc acc with
          | None -> Hashtbl.replace by_acc acc (kind, path)
          | Some (prev_kind, _) ->
            incr duplicates;
            if prev_kind = `Gz && kind = `Plain
            then Hashtbl.replace by_acc acc (kind, path)))
    entries;
  let selected =
    Hashtbl.fold (fun acc (_, path) acc_list -> (acc, path) :: acc_list) by_acc []
    |> List.sort (fun (a, _) (b, _) -> compare a b)
  in
  selected, !ignored, !duplicates
;;

type pilot_header_status =
  | P_ok
  | P_no_header
  | P_no_filing_date
  | P_too_large
  | P_damaged_gzip
  | P_unreadable

let pilot_header_status_name = function
  | P_ok -> "ok"
  | P_no_header -> "no_header"
  | P_no_filing_date -> "no_filing_date"
  | P_too_large -> "too_large"
  | P_damaged_gzip -> "damaged_gzip"
  | P_unreadable -> "unreadable"
;;

type pilot_form =
  | P_tender_original
  | P_tender_amendment
  | P_pre_commencement
  | P_other_form
  | P_form_not_read

let pilot_form_name = function
  | P_tender_original -> "tender_original"
  | P_tender_amendment -> "tender_amendment"
  | P_pre_commencement -> "pre_commencement"
  | P_other_form -> "other"
  | P_form_not_read -> "not_read"
;;

type pilot_accession_match =
  | P_acc_match
  | P_acc_mismatch
  | P_acc_missing
  | P_acc_not_read

let pilot_accession_match_name = function
  | P_acc_match -> "match"
  | P_acc_mismatch -> "mismatch"
  | P_acc_missing -> "missing"
  | P_acc_not_read -> "not_read"
;;

type pilot_issuer_match =
  | P_issuer_matched
  | P_issuer_matched_multi
  | P_issuer_not_in_index
  | P_issuer_no_subject
  | P_issuer_mismatch
  | P_issuer_header_index_mismatch
  | P_issuer_accession_mismatch
  | P_issuer_not_original
  | P_issuer_not_read

let pilot_issuer_match_name = function
  | P_issuer_matched -> "matched"
  | P_issuer_matched_multi -> "matched_multi_issuer"
  | P_issuer_not_in_index -> "not_in_index"
  | P_issuer_no_subject -> "no_subject_company"
  | P_issuer_mismatch -> "issuer_mismatch"
  | P_issuer_header_index_mismatch -> "header_index_mismatch"
  | P_issuer_accession_mismatch -> "accession_mismatch"
  | P_issuer_not_original -> "not_original"
  | P_issuer_not_read -> "not_read"
;;

type pilot_docs_status =
  | P_docs_present
  | P_docs_none
  | P_docs_not_read

let pilot_docs_status_name = function
  | P_docs_present -> "present"
  | P_docs_none -> "none"
  | P_docs_not_read -> "not_read"
;;

type pilot_security =
  | P_sec_common
  | P_sec_non_common
  | P_sec_unknown
  | P_sec_conflict
  | P_sec_not_read

let pilot_security_name = function
  | P_sec_common -> "common"
  | P_sec_non_common -> "non_common"
  | P_sec_unknown -> "unknown"
  | P_sec_conflict -> "conflict"
  | P_sec_not_read -> "not_read"
;;

type pilot_fund =
  | P_fund_closed_end
  | P_fund_bdc
  | P_fund_interval
  | P_fund_unknown
  | P_fund_conflict
  | P_fund_not_read

let pilot_fund_name = function
  | P_fund_closed_end -> "closed_end"
  | P_fund_bdc -> "bdc"
  | P_fund_interval -> "interval"
  | P_fund_unknown -> "unknown"
  | P_fund_conflict -> "conflict"
  | P_fund_not_read -> "not_read"
;;

type pilot_listing =
  | P_list_listed
  | P_list_not_listed
  | P_list_unknown
  | P_list_conflict
  | P_list_not_read

let pilot_listing_name = function
  | P_list_listed -> "listed"
  | P_list_not_listed -> "not_listed"
  | P_list_unknown -> "unknown"
  | P_list_conflict -> "conflict"
  | P_list_not_read -> "not_read"
;;

type pilot_group =
  | P_grp_listed_cef
  | P_grp_interval
  | P_grp_unlisted
  | P_grp_bdc
  | P_grp_operating
  | P_grp_other_security
  | P_grp_unresolved
  | P_grp_conflict
  | P_grp_not_read

let pilot_group_name = function
  | P_grp_listed_cef -> "listed_closed_end_fund"
  | P_grp_interval -> "interval_fund"
  | P_grp_unlisted -> "unlisted_fund"
  | P_grp_bdc -> "business_development_company"
  | P_grp_operating -> "operating_company"
  | P_grp_other_security -> "other_security"
  | P_grp_unresolved -> "unresolved"
  | P_grp_conflict -> "conflict"
  | P_grp_not_read -> "not_read"
;;

type pilot_expiry =
  | P_exp_stated
  | P_exp_implausible
  | P_exp_unknown
  | P_exp_conflict
  | P_exp_not_read

let pilot_expiry_name = function
  | P_exp_stated -> "stated"
  | P_exp_implausible -> "implausible"
  | P_exp_unknown -> "unknown"
  | P_exp_conflict -> "conflict"
  | P_exp_not_read -> "not_read"
;;

type pilot_price =
  | P_price_nav_formula
  | P_price_nav_less_fee
  | P_price_fixed_usd
  | P_price_dutch
  | P_price_unknown
  | P_price_conflict
  | P_price_not_read

let pilot_price_name = function
  | P_price_nav_formula -> "nav_formula"
  | P_price_nav_less_fee -> "nav_less_fee"
  | P_price_fixed_usd -> "fixed_usd"
  | P_price_dutch -> "dutch"
  | P_price_unknown -> "unknown"
  | P_price_conflict -> "conflict"
  | P_price_not_read -> "not_read"
;;

type pilot_size =
  | P_size_percent
  | P_size_shares
  | P_size_usd
  | P_size_multiple
  | P_size_unknown
  | P_size_conflict
  | P_size_not_read

let pilot_size_name = function
  | P_size_percent -> "percent"
  | P_size_shares -> "shares"
  | P_size_usd -> "usd"
  | P_size_multiple -> "multiple"
  | P_size_unknown -> "unknown"
  | P_size_conflict -> "conflict"
  | P_size_not_read -> "not_read"
;;

type pilot_proration =
  | P_pro_rata
  | P_pro_none
  | P_pro_unknown
  | P_pro_conflict
  | P_pro_not_read

let pilot_proration_name = function
  | P_pro_rata -> "pro_rata"
  | P_pro_none -> "none"
  | P_pro_unknown -> "unknown"
  | P_pro_conflict -> "conflict"
  | P_pro_not_read -> "not_read"
;;

type pilot_priority =
  | P_prio_odd_lots
  | P_prio_none
  | P_prio_unknown
  | P_prio_conflict
  | P_prio_not_read

let pilot_priority_name = function
  | P_prio_odd_lots -> "odd_lots_priority"
  | P_prio_none -> "none"
  | P_prio_unknown -> "unknown"
  | P_prio_conflict -> "conflict"
  | P_prio_not_read -> "not_read"
;;

let reading_of readings f = Option.value ~default:C.Absent (List.assoc_opt f readings)

let classify_security readings =
  match reading_of readings C.Security with
  | C.Found ("common", _) -> P_sec_common
  | C.Found (_, _) -> P_sec_non_common
  | C.Absent -> P_sec_unknown
  | C.Conflict _ -> P_sec_conflict
;;

let classify_fund readings =
  match reading_of readings C.Fund with
  | C.Found ("closed_end", _) -> P_fund_closed_end
  | C.Found ("bdc", _) -> P_fund_bdc
  | C.Found ("interval", _) -> P_fund_interval
  | C.Found (_, _) | C.Absent -> P_fund_unknown
  | C.Conflict _ -> P_fund_conflict
;;

let classify_listing readings =
  match reading_of readings C.Listing with
  | C.Found ("not_listed", _) -> P_list_not_listed
  | C.Found (v, _) when String.starts_with ~prefix:"listed:" v -> P_list_listed
  | C.Found (_, _) | C.Absent -> P_list_unknown
  | C.Conflict _ -> P_list_conflict
;;

let plausible_expiry launched v =
  String.length v >= 10
  &&
  match Clock.day (String.sub v 0 10), Clock.day launched with
  | Some _, Some _ ->
    let n = Clock.days_between launched (String.sub v 0 10) in
    n >= 0 && n <= E.longest_days
  | _ -> false
;;

let classify_expiry ~launched readings =
  match reading_of readings C.Expiry with
  | C.Found (v, _) ->
    if plausible_expiry launched v then P_exp_stated else P_exp_implausible
  | C.Absent -> P_exp_unknown
  | C.Conflict _ -> P_exp_conflict
;;

let classify_price readings =
  match reading_of readings C.Price with
  | C.Found ("nav_less_fee", _) -> P_price_nav_less_fee
  | C.Found ("dutch", _) -> P_price_dutch
  | C.Found (v, _) when String.starts_with ~prefix:"nav:" v -> P_price_nav_formula
  | C.Found (v, _) when String.starts_with ~prefix:"usd:" v -> P_price_fixed_usd
  | C.Found (_, _) | C.Absent -> P_price_unknown
  | C.Conflict _ -> P_price_conflict
;;

let classify_size readings =
  let p = reading_of readings C.Size_percent
  and s = reading_of readings C.Size_shares
  and u = reading_of readings C.Size_usd in
  match p, s, u with
  | C.Conflict _, _, _ | _, C.Conflict _, _ | _, _, C.Conflict _ -> P_size_conflict
  | C.Found _, C.Absent, C.Absent -> P_size_percent
  | C.Absent, C.Found _, C.Absent -> P_size_shares
  | C.Absent, C.Absent, C.Found _ -> P_size_usd
  | C.Absent, C.Absent, C.Absent -> P_size_unknown
  | _ -> P_size_multiple
;;

let classify_proration readings =
  match reading_of readings C.Proration_rule with
  | C.Found ("pro_rata", _) -> P_pro_rata
  | C.Found ("none", _) -> P_pro_none
  | C.Found (_, _) | C.Absent -> P_pro_unknown
  | C.Conflict _ -> P_pro_conflict
;;

let classify_priority readings =
  match reading_of readings C.Odd_lots with
  | C.Found ("yes", _) -> P_prio_odd_lots
  | C.Found ("no", _) -> P_prio_none
  | C.Found (_, _) | C.Absent -> P_prio_unknown
  | C.Conflict _ -> P_prio_conflict
;;

let classify_group = function
  | E.Listed_fund _ -> P_grp_listed_cef
  | E.Interval_fund -> P_grp_interval
  | E.Unlisted_fund -> P_grp_unlisted
  | E.Business_development _ -> P_grp_bdc
  | E.Operating_company -> P_grp_operating
  | E.Other_security _ -> P_grp_other_security
  | E.Unresolved _ -> P_grp_unresolved
;;

let is_protected_submission_refusal m =
  String.ends_with ~suffix:(": dated " ^ Clock.protected_from ^ " or later") m
;;

let classify_submission_refusal m =
  if is_protected_submission_refusal m
  then pilot_refuse "refused_protected_window"
  else if String.ends_with ~suffix:": no EDGAR header" m
  then P_no_header
  else if String.ends_with ~suffix:": no filing date in the header" m
  then P_no_filing_date
  else if String.ends_with ~suffix:" bytes" m
  then P_too_large
  else P_unreadable
;;

let is_protected_index_refusal m =
  String.ends_with
    ~suffix:
      (Printf.sprintf
         " is dated %s or later. Use daily indexes that stop before it."
         Clock.protected_from)
    m
;;

let load_for_pilot index_paths =
  try load counted index_paths with
  | Edgar_index.Refused m ->
    if is_protected_index_refusal m
    then pilot_refuse "refused_protected_window"
    else if String.ends_with ~suffix:": no master index header" m
    then pilot_refuse "refused_index_format"
    else pilot_refuse "refused_index_input"
  | Refused _ -> pilot_refuse "refused_index_input"
  | Gzip.Error _ | End_of_file -> pilot_refuse "refused_index_format"
  | Sys_error _ -> pilot_refuse "refused_index_input"
  | _ -> pilot_refuse "refused_internal_error"
;;

type pilot_row =
  { accession : string
  ; header_status : pilot_header_status
  ; header_form : pilot_form
  ; accession_match : pilot_accession_match
  ; issuer_match : pilot_issuer_match
  ; readable_docs : pilot_docs_status
  ; security : pilot_security
  ; fund : pilot_fund
  ; listing : pilot_listing
  ; group : pilot_group
  ; expiry : pilot_expiry
  ; price : pilot_price
  ; size : pilot_size
  ; proration : pilot_proration
  ; priority : pilot_priority
  }

let empty_pilot_row accession header_status =
  { accession
  ; header_status
  ; header_form = P_form_not_read
  ; accession_match = P_acc_not_read
  ; issuer_match = P_issuer_not_read
  ; readable_docs = P_docs_not_read
  ; security = P_sec_not_read
  ; fund = P_fund_not_read
  ; listing = P_list_not_read
  ; group = P_grp_not_read
  ; expiry = P_exp_not_read
  ; price = P_price_not_read
  ; size = P_size_not_read
  ; proration = P_pro_not_read
  ; priority = P_prio_not_read
  }
;;

let analyze_pilot_doc by_accession (acc, path) =
  let is_dir =
    try Sys.is_directory path with
    | Sys_error _ -> false
  in
  if is_dir
  then empty_pilot_row acc P_unreadable
  else (
    match Submission.read path with
    | exception Submission.Refused m ->
      empty_pilot_row acc (classify_submission_refusal m)
    | exception (Gzip.Error _ | End_of_file) -> empty_pilot_row acc P_damaged_gzip
    | exception Sys_error _ -> empty_pilot_row acc P_unreadable
    | s ->
      let form_kind = I.kind s.header.form in
      let header_form =
        match form_kind with
        | Some I.Tender_original -> P_tender_original
        | Some I.Tender_amendment -> P_tender_amendment
        | Some I.Pre_commencement -> P_pre_commencement
        | _ -> P_other_form
      in
      let accession_match =
        if s.header.accession = ""
        then P_acc_missing
        else if s.header.accession = acc
        then P_acc_match
        else P_acc_mismatch
      in
      let index_entries = Option.value ~default:[] (Hashtbl.find_opt by_accession acc) in
      let subject_ciks =
        List.map (fun (p : Submission.party) -> p.cik) s.header.subjects
      in
      let issuer_match, matched_issuers =
        if accession_match <> P_acc_match
        then P_issuer_accession_mismatch, []
        else if form_kind <> Some I.Tender_original
        then P_issuer_not_original, []
        else if s.header.subjects = []
        then P_issuer_no_subject, []
        else if index_entries = []
        then P_issuer_not_in_index, []
        else (
          let matched =
            List.filter
              (fun ((i : E.issuer), _) -> List.mem i.cik subject_ciks)
              index_entries
          in
          if matched = []
          then P_issuer_mismatch, []
          else if
            List.for_all
              (fun (_, (r : I.row)) ->
                 r.accession = s.header.accession
                 && r.filed = s.header.filed
                 && I.kind r.form = Some I.Tender_original)
              matched
          then
            ( (if List.length matched > 1 then P_issuer_matched_multi else P_issuer_matched)
            , List.map fst matched )
          else P_issuer_header_index_mismatch, [])
      in
      let readable_docs = if s.documents = [] then P_docs_none else P_docs_present in
      let base =
        { (empty_pilot_row acc P_ok) with
          header_form
        ; accession_match
        ; issuer_match
        ; readable_docs
        }
      in
      if
        accession_match <> P_acc_match
        || form_kind <> Some I.Tender_original
        || s.documents = []
      then base
      else (
        let docs =
          List.map (fun (d : Submission.document) -> d.doc_type, d.text) s.documents
        in
        let readings = C.read C.Original docs in
        let group =
          match matched_issuers with
          | [] -> P_grp_not_read
          | issuers ->
            let facts : E.facts =
              { header = s.header
              ; sha256 = s.sha256
              ; kind = I.Tender_original
              ; as_original = readings
              ; as_amendment = []
              }
            in
            let groups =
              List.map
                (fun (i : E.issuer) ->
                   classify_group
                     (E.group ~rows:i.rows ~launched:s.header.filed facts ~cik:i.cik))
                issuers
              |> List.sort_uniq compare
            in
            (match groups with
             | [ g ] -> g
             | _ -> P_grp_conflict)
        in
        { base with
          security = classify_security readings
        ; fund = classify_fund readings
        ; listing = classify_listing readings
        ; group
        ; expiry = classify_expiry ~launched:s.header.filed readings
        ; price = classify_price readings
        ; size = classify_size readings
        ; proration = classify_proration readings
        ; priority = classify_priority readings
        }))
;;

let pilot_columns =
  [ "accession"
  ; "header_status"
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
;;

let pilot_row_cells (r : pilot_row) =
  [ r.accession
  ; pilot_header_status_name r.header_status
  ; pilot_form_name r.header_form
  ; pilot_accession_match_name r.accession_match
  ; pilot_issuer_match_name r.issuer_match
  ; pilot_docs_status_name r.readable_docs
  ; pilot_security_name r.security
  ; pilot_fund_name r.fund
  ; pilot_listing_name r.listing
  ; pilot_group_name r.group
  ; pilot_expiry_name r.expiry
  ; pilot_price_name r.price
  ; pilot_size_name r.size
  ; pilot_proration_name r.proration
  ; pilot_priority_name r.priority
  ]
;;

let pilot ?(synthetic = false) ~docs ~out index_paths =
  (try
     if Sys.file_exists out
     then
       if not (Sys.is_directory out && Sys.readdir out = [||])
       then pilot_refuse "refused_output_dir"
   with
   | Pilot_refused _ as e -> raise e
   | _ -> pilot_refuse "refused_output_dir");
  let selected, ignored, duplicates = select_pilot_docs docs in
  let l = load_for_pilot index_paths in
  let selected_set = Hashtbl.create 64 in
  List.iter (fun (acc, _) -> Hashtbl.replace selected_set acc ()) selected;
  let by_accession = Hashtbl.create 64 in
  List.iter
    (fun (issuer : E.issuer) ->
       List.iter
         (fun (r : I.row) ->
            if Hashtbl.mem selected_set r.accession
            then (
              let prev =
                Option.value ~default:[] (Hashtbl.find_opt by_accession r.accession)
              in
              Hashtbl.replace by_accession r.accession ((issuer, r) :: prev)))
         issuer.rows)
    l.issuers;
  let rows = List.map (analyze_pilot_doc by_accession) selected in
  let tally_field f = counts (tally (List.map f rows)) in
  let json =
    `Assoc
      [ "schema", `String "tender-pilot-v1"
      ; "synthetic", `Bool synthetic
      ; "index_files", `Int (List.length l.files)
      ; "index_rows", `Int l.stats.rows
      ; "malformed_index_rows", `Int l.stats.malformed
      ; "selected_accessions", `Int (List.length rows)
      ; "ignored_non_accession_entries", `Int ignored
      ; "duplicate_accession_files", `Int duplicates
      ; ( "header_status"
        , tally_field (fun (r : pilot_row) -> pilot_header_status_name r.header_status) )
      ; "header_form", tally_field (fun (r : pilot_row) -> pilot_form_name r.header_form)
      ; ( "accession_match"
        , tally_field (fun (r : pilot_row) ->
            pilot_accession_match_name r.accession_match) )
      ; ( "issuer_match"
        , tally_field (fun (r : pilot_row) -> pilot_issuer_match_name r.issuer_match) )
      ; ( "readable_docs"
        , tally_field (fun (r : pilot_row) -> pilot_docs_status_name r.readable_docs) )
      ; ( "security_evidence"
        , tally_field (fun (r : pilot_row) -> pilot_security_name r.security) )
      ; "fund_evidence", tally_field (fun (r : pilot_row) -> pilot_fund_name r.fund)
      ; ( "listing_evidence"
        , tally_field (fun (r : pilot_row) -> pilot_listing_name r.listing) )
      ; "group_class", tally_field (fun (r : pilot_row) -> pilot_group_name r.group)
      ; "expiry_clause", tally_field (fun (r : pilot_row) -> pilot_expiry_name r.expiry)
      ; "price_formula", tally_field (fun (r : pilot_row) -> pilot_price_name r.price)
      ; "size_clause", tally_field (fun (r : pilot_row) -> pilot_size_name r.size)
      ; ( "proration_clause"
        , tally_field (fun (r : pilot_row) -> pilot_proration_name r.proration) )
      ; ( "priority_clause"
        , tally_field (fun (r : pilot_row) -> pilot_priority_name r.priority) )
      ]
  in
  (try
     prepare out;
     table (out / "pilot.tsv") pilot_columns (List.map pilot_row_cells rows);
     save (out / "pilot.json") (Yojson.Safe.pretty_to_string json ^ "\n")
   with
   | Refused _ | Sys_error _ -> pilot_refuse "refused_output_dir"
   | _ -> pilot_refuse "refused_internal_error");
  json
;;

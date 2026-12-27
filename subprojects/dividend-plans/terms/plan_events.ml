module T = Plan_text
module L = Plan_ledger

type entry =
  { doc_id : string
  ; issuer : string
  ; form : string
  ; accepted : int
  ; sha256 : string option
  ; file : string
  }

let refuse = Plan_tsv.refuse
let manifest_header = [ "doc_id"; "issuer_key"; "form"; "accepted_at"; "sha256"; "file" ]

let fields_header =
  [ "doc_id"
  ; "sha256"
  ; "field"
  ; "value"
  ; "why"
  ; "start"
  ; "stop"
  ; "clause_sha256"
  ; "quote"
  ]
;;

let dividends_header =
  [ "event_id"
  ; "issuer_key"
  ; "declared"
  ; "record"
  ; "payment"
  ; "known_at"
  ; "decision_at"
  ; "nav_side"
  ; "nav_known_at"
  ]
;;

let economics_header =
  [ "event_id"
  ; "family_key"
  ; "sector"
  ; "yield_low"
  ; "yield_high"
  ; "cost_bp_low"
  ; "cost_bp_high"
  ; "executable"
  ]
;;

let label_header = [ "doc_id"; "field"; "value"; "quote" ]

let answers_header =
  [ "event_id"
  ; "answer"
  ; "reason"
  ; "governing_doc"
  ; "source_doc"
  ; "hindsight_answer"
  ; "hindsight_doc"
  ; "bracketed"
  ]
;;

let sha s = Digestif.SHA256.(to_hex (digest_string s))

let manifest text =
  let rows = Plan_tsv.parse ~what:"manifest" ~header:manifest_header ~key:[ 0 ] text in
  List.mapi
    (fun i c ->
       let what = Printf.sprintf "manifest line %d" (i + 2) in
       let file = c.(5) in
       if
         (not (Filename.is_relative file))
         || List.mem ".." (String.split_on_char '/' file)
       then refuse "%s: the file must be a path inside the directory" what;
       { doc_id = c.(0)
       ; issuer = c.(1)
       ; form = c.(2)
       ; accepted = Plan_tsv.instant ~what c.(3)
       ; sha256 = (if c.(4) = "?" then None else Some c.(4))
       ; file
       })
    rows
;;

let protected_path p =
  let parts = String.split_on_char '/' p in
  let rec go = function
    | "data" :: "holdout" :: _ -> true
    | "embargo" :: _ -> true
    | _ :: r -> go r
    | [] -> false
  in
  go parts
;;

let safe_dir d =
  let real =
    match Unix.realpath d with
    | r -> r
    | exception Unix.Unix_error _ -> refuse "no such directory: %s" d
  in
  if protected_path real then refuse "the directory is in a protected tree";
  real
;;

let load ~dir e =
  let path = Filename.concat dir e.file in
  let real =
    match Unix.realpath path with
    | r -> r
    | exception Unix.Unix_error _ -> refuse "%s: file missing" e.doc_id
  in
  if protected_path real then refuse "%s: the file is in a protected tree" e.doc_id;
  if (Unix.stat real).st_size > T.max_bytes
  then refuse "%s: over %d bytes" e.doc_id T.max_bytes;
  let raw = In_channel.with_open_bin real In_channel.input_all in
  let h = sha raw in
  (match e.sha256 with
   | Some x when x <> h -> refuse "%s: the file does not match its SHA-256" e.doc_id
   | _ -> ());
  raw, h
;;

let extract ~dir entries =
  let dir = safe_dir dir in
  let b = Buffer.create 65536 in
  Buffer.add_string b (Plan_tsv.row fields_header);
  List.iter
    (fun e ->
       let raw, h = load ~dir e in
       let t = T.of_string raw in
       List.iter
         (fun (f : Plan_extract.field) ->
            let base = [ e.doc_id; h; f.name; f.value; f.why ] in
            match f.evidence with
            | [] -> Buffer.add_string b (Plan_tsv.row (base @ [ "?"; "?"; "?"; "?" ]))
            | l ->
              List.iter
                (fun at ->
                   let r = T.raw_span t at in
                   let clause = String.sub raw r.start (r.stop - r.start) in
                   Buffer.add_string
                     b
                     (Plan_tsv.row
                        (base
                         @ [ string_of_int r.start
                           ; string_of_int r.stop
                           ; sha clause
                           ; T.squeeze (T.sub t at)
                           ])))
                l)
         (Plan_extract.run t))
    entries;
  Buffer.contents b
;;

let field_rows text =
  Plan_tsv.parse ~what:"fields" ~header:fields_header ~key:[ 0; 2; 5; 6 ] text
;;

let verify ~dir entries text =
  let dir = safe_dir dir in
  let rows = field_rows text in
  let n = ref 0 in
  List.iter
    (fun e ->
       let raw, h = load ~dir e in
       let t = T.of_string raw in
       List.iter
         (fun c ->
            if c.(0) = e.doc_id
            then (
              if c.(1) <> h then refuse "%s: the file changed after extraction" e.doc_id;
              if c.(5) <> "?"
              then (
                let a = int_of_string c.(5)
                and z = int_of_string c.(6) in
                if a < 0 || z > String.length raw || a >= z
                then refuse "%s %s: clause out of range" e.doc_id c.(2);
                let clause = String.sub raw a (z - a) in
                if sha clause <> c.(7) || T.text_at t { T.start = a; stop = z } <> c.(8)
                then refuse "%s %s: the clause is not in the file" e.doc_id c.(2);
                incr n)))
         rows)
    entries;
  !n
;;

let values text =
  let h = Hashtbl.create 256 in
  List.iter
    (fun c ->
       match Hashtbl.find_opt h (c.(0), c.(2)) with
       | Some v when v <> c.(3) -> refuse "fields: two values for %s %s" c.(0) c.(2)
       | _ -> Hashtbl.replace h (c.(0), c.(2)) c.(3))
    (field_rows text);
  h
;;

let labels text =
  let h = Hashtbl.create 256 in
  List.iteri
    (fun i c ->
       if not (List.mem c.(1) Plan_extract.names)
       then refuse "labels line %d: no such field" (i + 2);
       Hashtbl.replace h (c.(0), c.(1)) c.(2))
    (Plan_tsv.parse ~what:"labels" ~header:label_header ~key:[ 0; 1 ] text);
  h
;;

let docs entries text =
  let h = values text in
  List.map
    (fun e ->
       { L.doc_id = e.doc_id
       ; issuer = e.issuer
       ; accepted = e.accepted
       ; fields =
           List.filter_map
             (fun n -> Option.map (fun v -> n, v) (Hashtbl.find_opt h (e.doc_id, n)))
             Plan_extract.names
       })
    entries
;;

(* What the consumer of the event file reads as a number: digits and a dot. *)
let plain s =
  if s <> "" && String.for_all (fun c -> (c >= '0' && c <= '9') || c = '.') s
  then
    Option.bind (float_of_string_opt s) (fun x ->
      if Float.is_finite x then Some x else None)
  else None
;;

let dividends text =
  List.mapi
    (fun i c ->
       let what = Printf.sprintf "dividends line %d" (i + 2) in
       let nav =
         match c.(7), c.(8) with
         | "?", "?" -> None
         | s, at ->
           let nav =
             match s, plain s with
             | "below", _ -> L.Side Below
             | "at", _ -> L.Side At
             | "above", _ -> L.Side Above
             (* A ratio such as 0.97 is refused, not read as 0.97%. *)
             | _, Some p when p >= 10. && p <= 1000. -> L.Price p
             | _ ->
               refuse
                 "%s: nav_side is below, at, above, ? or the price as a percentage of NAV"
                 what
           in
           Some (nav, Plan_tsv.instant ~what at)
       in
       let v =
         { L.event_id = c.(0)
         ; issuer = c.(1)
         ; declared = (if c.(2) = "?" then None else Some (Plan_tsv.date ~what c.(2)))
         ; record = Plan_tsv.date ~what c.(3)
         ; payment = Plan_tsv.date ~what c.(4)
         ; known_at = Plan_tsv.instant ~what c.(5)
         ; decision = Plan_tsv.instant ~what c.(6)
         ; nav
         }
       in
       if v.record > v.payment then refuse "%s: paid before its record date" what;
       v)
    (Plan_tsv.parse ~what:"dividends" ~header:dividends_header ~key:[ 0 ] text)
;;

let id = function
  | None -> "?"
  | Some (d : L.doc) -> d.doc_id
;;

let answers docs events =
  let b = Buffer.create 4096 in
  Buffer.add_string b (Plan_tsv.row answers_header);
  List.iter
    (fun (v : L.dividend) ->
       let r = L.at_decision docs v
       and h = L.in_hindsight docs v in
       Buffer.add_string
         b
         (Plan_tsv.row
            [ v.event_id
            ; L.answer_name r.answer
            ; (match r.answer with
               | L.Abstain why -> why
               | _ -> "?")
            ; id r.governing
            ; id r.from_
            ; L.answer_name h.answer
            ; id h.governing
            ; Option.value (L.bracketed docs v) ~default:"?"
            ]))
    events;
  Buffer.contents b
;;

type band =
  { low : float
  ; high : float
  }

type written =
  { rows : string
  ; written : int
  ; before_entry : int
  ; after_exit : int
  ; entry_protected : int
  ; exit_protected : int
  }

let event_header =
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

type overlap =
  | Before_entry
  | After_exit
  | Inside of float option

(* The 24D hold: in at 15:40 on the payment date, out at 10:30 the next session. *)
let entry_minutes = 20.
let exit_minutes = 60.
let day_minutes = 390.
let entry payment = Plan_date.session_from payment

(* One end of a window as a date. Business days are counted, whichever way. *)
let window_end payment s =
  let n = String.length s in
  if n > 1 && s.[n - 1] = 'b'
  then
    Option.map
      (fun k ->
         let step = if k < 0 then -1 else 1 in
         let rec go t left =
           if left = 0
           then t
           else (
             let t = t + step in
             go t (if Plan_date.business t then left - 1 else left))
         in
         go payment (abs k))
      (int_of_string_opt (String.sub s 0 (n - 1)))
  else Option.map (fun k -> payment + k) (int_of_string_opt s)
;;

let overlap ~payment window =
  let first = entry payment in
  let next = Plan_date.session_from (first + 1) in
  match Re.split_delim (Re.compile (Re.str "..")) window with
  | [ a; b ] ->
    (match window_end payment a, window_end payment b with
     | Some a, _ when a > next -> After_exit
     | _, Some b when b < first -> Before_entry
     | Some a, Some b when a <= b ->
       let sessions = ref 0 in
       for t = a to b do
         if Plan_date.session t then incr sessions
       done;
       let minutes t m = if a <= t && t <= b then m else 0. in
       let held = minutes first entry_minutes +. minutes next exit_minutes in
       if !sessions = 0 || held = 0.
       then if a > first then After_exit else Before_entry
       else Inside (Some (held /. day_minutes /. float_of_int !sessions))
     | _ -> Inside None)
  | _ -> Inside None
;;

let number what s =
  if s = "?"
  then None
  else (
    match plain s with
    | Some x -> Some x
    | None -> refuse "%s: not a plain number of 0 or more" what)
;;

(* Six significant digits and never an exponent, which the consumer refuses. Above zero stays above
   zero, however small. *)
let decimal x =
  if not (Float.is_finite x && x >= 0.)
  then refuse "a size or cost is not a finite number";
  if x = 0.
  then "0"
  else (
    let places = max 0 (5 - int_of_float (Float.floor (Float.log10 x))) in
    let s = Printf.sprintf "%.*f" places x in
    if places = 0
    then s
    else (
      let n = ref (String.length s) in
      while s.[!n - 1] = '0' do
        decr n
      done;
      if s.[!n - 1] = '.' then decr n;
      String.sub s 0 !n))
;;

(* What the consumer would refuse a whole file for, refused here with the event's name. *)
let checked what c =
  let ordered name i =
    match number what c.(i), number what c.(i + 1) with
    | Some l, Some h when l > h -> refuse "%s: %s low is above high" what name
    | _ -> ()
  in
  ordered "yield" 3;
  ordered "cost" 5;
  if not (List.mem c.(7) [ "yes"; "no"; "?" ])
  then refuse "%s: executable is yes, no or ?" what
;;

let events ~docs ~economics ~participation ~turnover ~synthetic events =
  let table = Hashtbl.create 64 in
  List.iter
    (fun c -> Hashtbl.replace table c.(0) c)
    (Plan_tsv.parse ~what:"economics" ~header:economics_header ~key:[ 0 ] economics);
  let b = Buffer.create 4096 in
  let early = ref 0
  and late = ref 0
  and entries = ref 0
  and exits = ref 0
  and written = ref 0 in
  List.iter
    (fun (v : L.dividend) ->
       let r = L.at_decision docs v in
       match r.answer, r.governing, r.from_ with
       | L.Market, Some g, Some src ->
         let c =
           match Hashtbl.find_opt table v.event_id with
           | Some c -> c
           | None -> refuse "economics: no row for an event"
         in
         let what = "economics, " ^ v.event_id in
         checked what c;
         let num i = number what c.(i) in
         let stated =
           (* Only a share of the shares outstanding measures buying. A share of holders does not. *)
           match String.split_on_char ' ' (L.get g "participation_pct") with
           | [ p; "shares" ] ->
             Option.map
               (fun p -> { low = p /. 100.; high = p /. 100. })
               (float_of_string_opt p)
           | _ -> None
         in
         let part = Option.value stated ~default:participation in
         let window =
           match L.get g "window_days" with
           | "not_stated" -> L.get src "window_days"
           | w -> w
         in
         let show = function
           | None -> "?"
           | Some x -> decimal x
         in
         let write share =
           (* High: all of it inside the hold. Low: spread evenly over the stated window, and only the
              minutes inside the hold. Unknown when a side of the window is. *)
           let high = Option.map (fun y -> y *. part.high /. turnover.low) (num 4) in
           let low =
             match num 3, share with
             | Some y, Some share -> Some (y *. part.low /. turnover.high *. share)
             | _ -> None
           in
           (match low, high with
            | Some l, Some h when l > h -> refuse "%s: size low is above high" what
            | _ -> ());
           if
             v.event_id = "?"
             || List.exists
                  (fun s -> s <> String.trim s)
                  [ v.event_id; v.issuer; c.(1); c.(2) ]
           then refuse "%s: an unknown or padded name" what;
           let day = Plan_date.to_string v.payment in
           (* The purchase is only certain once the dividend, the terms and the side of NAV all are. *)
           let known =
             List.fold_left
               max
               v.known_at
               (g.accepted
                :: src.accepted
                ::
                (match v.nav with
                 | Some (_, at) when L.get src "source" = "switch" -> [ at ]
                 | _ -> []))
           in
           (* The hold ends the next session, which the consumer can't see in the columns. *)
           let day_in = entry v.payment in
           if day_in >= Plan_date.protected_from
           then incr entries
           else if Plan_date.session_from (day_in + 1) >= Plan_date.protected_from
           then incr exits
           else (
             incr written;
             Buffer.add_string
               b
               (Plan_tsv.row
                  [ v.event_id
                  ; "24D"
                  ; v.issuer
                  ; c.(1)
                  ; c.(2)
                  ; (if c.(1) = "?" then "?" else c.(1) ^ "@" ^ day)
                  ; Plan_date.instant_to_string known
                  ; Plan_date.to_string (entry v.payment)
                  ; day
                  ; "1"
                  ; show low
                  ; show high
                  ; "?"
                  ; "?"
                  ; "1"
                  ; "1"
                  ; show (num 5)
                  ; show (num 6)
                  ; c.(7)
                  ; (if synthetic then "yes" else "no")
                  ]))
         in
         (match overlap ~payment:v.payment window with
          | Before_entry -> incr early
          | After_exit -> incr late
          | Inside share -> write share)
       | _ -> ())
    events;
  let excluded reason n =
    if n = 0 then "" else Plan_tsv.row [ "#excluded"; "24D"; reason; string_of_int n ]
  in
  { rows =
      Plan_tsv.row event_header
      ^ excluded "entry_protected" !entries
      ^ excluded "exit_protected" !exits
      ^ Buffer.contents b
  ; written = !written
  ; before_entry = !early
  ; after_exit = !late
  ; entry_protected = !entries
  ; exit_protected = !exits
  }
;;

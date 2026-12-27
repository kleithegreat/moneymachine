type field =
  | Security
  | Listing
  | Fund
  | Expiry
  | Price
  | Nav_reference
  | Size_percent
  | Size_shares
  | Size_usd
  | Minimum
  | Conditions
  | Odd_lots
  | Proration_rule
  | Adviser
  | Tendered
  | Accepted
  | Accept_rate
  | Result_stage
  | Cancelled
  | Expired
  | Restated_expiry
  | Original_filed

let names =
  [ Security, "security"
  ; Listing, "listing"
  ; Fund, "fund"
  ; Expiry, "expiry"
  ; Price, "price"
  ; Nav_reference, "nav_reference"
  ; Size_percent, "size_percent"
  ; Size_shares, "size_shares"
  ; Size_usd, "size_usd"
  ; Minimum, "minimum"
  ; Conditions, "conditions"
  ; Odd_lots, "odd_lots"
  ; Proration_rule, "proration_rule"
  ; Adviser, "adviser"
  ; Tendered, "tendered"
  ; Accepted, "accepted"
  ; Accept_rate, "accept_rate"
  ; Result_stage, "result_stage"
  ; Cancelled, "cancelled"
  ; Expired, "expired"
  ; Restated_expiry, "restated_expiry"
  ; Original_filed, "original_filed"
  ]
;;

let fields = List.map fst names
let name f = List.assoc f names

type cite =
  { doc_type : string
  ; offset : int
  ; clause : string
  }

type reading =
  | Found of string * cite
  | Absent
  | Conflict of string list

type mode =
  | Original
  | Amendment

(* {2 Pattern pieces} *)

(* Text inside one sentence: a full stop counts only when it ends one. *)
let within lo hi = Printf.sprintf "(?:[^.;]|\\.[0-9]|[ap]\\.m\\.|Inc\\.){%d,%d}?" lo hi

let month =
  "(january|february|march|april|may|june|july|august|september|october|november|december)"
;;

let date = month ^ " ([0-9]{1,2}), ?([0-9]{4})"
let time = "(?:([0-9]{1,2}):([0-9]{2}) ?([ap])\\.? ?m\\.?|(midnight))"
let shares = "(?:common |tendered |outstanding )*(?:shares|stock|units|interests)"

let exchange =
  "(new york stock exchange|nyse[a-z0-9 ]{0,14}|nasdaq[a-z ]{0,24}|cboe[a-z ]{0,8})"
;;

let nav = "(?:net asset value|nav)\\b"

(* Most sentences of a long document hold none of a pattern's words, so each pattern names some:
   one word of every list must stand in the sentence before the pattern runs on it. *)
type pattern =
  { source : Re.t
  ; mutable re : Re.re
  ; need : int list (* one bit for each list, as in [groups] *)
  }

let groups : (string list, int) Hashtbl.t = Hashtbl.create 64

let bit any =
  match Hashtbl.find_opt groups any with
  | Some b -> b
  | None ->
    let b = 1 lsl Hashtbl.length groups in
    assert (Hashtbl.length groups < 62);
    Hashtbl.add groups any b;
    b
;;

let patterns = ref []

let pattern ?(opts = [ `Caseless ]) need p =
  let source = Re.Perl.re ~opts p in
  let p = { source; re = Re.compile source; need = List.map bit need } in
  patterns := p :: !patterns;
  p
;;

type sentence =
  { from : int
  ; length : int
  ; mask : int
  }

type doc =
  { kind : string
  ; text : string
  ; sentences : sentence list
  }

type hit =
  { doc : doc
  ; g : Re.Group.t
  }

(* A compiled pattern remembers every state it has met. Start again now and then, so that memory
   does not grow with the number of filings. *)
let documents_read = ref 0

let forget_states () =
  incr documents_read;
  if !documents_read mod 32 = 0
  then List.iter (fun p -> p.re <- Re.compile p.source) !patterns
;;

let all p doc =
  List.concat_map
    (fun s ->
       if List.for_all (fun b -> b land s.mask <> 0) p.need
       then
         List.map (fun g -> { doc; g }) (Re.all p.re ~pos:s.from ~len:s.length doc.text)
       else [])
    doc.sentences
;;

let get h i = Re.Group.get_opt h.g i
let start h = Re.Group.start h.g 0
let stop h = Re.Group.stop h.g 0
let low = String.lowercase_ascii

let has s sub =
  let n = String.length s
  and m = String.length sub in
  let rec same i k = k = m || (s.[i + k] = sub.[k] && same i (k + 1)) in
  let rec go i =
    match String.index_from_opt s i sub.[0] with
    | Some i when i + m <= n -> same i 1 || go (i + 1)
    | _ -> false
  in
  go 0
;;

let any s = List.exists (has s)

let ends_with_abbreviation s from i =
  let word_start =
    let rec back j = if j < from || s.[j] = ' ' then j + 1 else back (j - 1) in
    back (i - 1)
  in
  match String.sub s word_start (i - word_start) with
  | "p.m"
  | "a.m"
  | "inc"
  | "corp"
  | "co"
  | "ltd"
  | "no"
  | "u.s"
  | "l.p"
  | "l.l.c"
  | "n.a"
  | "st"
  | "mr"
  | "ms"
  | "dr" -> true
  | w -> String.length w = 1
;;

(* Cut at full stops and semicolons that a space follows, unless they end an abbreviation. *)
let document kind text =
  let l = low text in
  let n = String.length text in
  let rec go from i acc =
    if i >= n
    then close from n acc
    else if
      (l.[i] = '.' || l.[i] = ';')
      && (i + 1 >= n || l.[i + 1] = ' ')
      && not (l.[i] = '.' && ends_with_abbreviation l from i)
    then go (min n (i + 2)) (i + 2) (close from (i + 1) acc)
    else go from (i + 1) acc
  and close from stop acc =
    if stop <= from
    then acc
    else (
      let part = String.sub l from (stop - from) in
      let mask = Hashtbl.fold (fun g b m -> if any part g then m lor b else m) groups 0 in
      { from; length = stop - from; mask } :: acc)
  in
  { kind; text; sentences = List.rev (go 0 0 []) }
;;

(* Up to [k] characters before the hit, cut at the last sentence end. *)
let before k h =
  let a = max 0 (start h - k) in
  let s = low (String.sub h.doc.text a (start h - a)) in
  let rec cut i =
    if i < 1
    then s
    else if
      s.[i] = ' '
      && (s.[i - 1] = '.' || s.[i - 1] = ';')
      && not
           (i >= 4 && (String.sub s (i - 4) 4 = "p.m." || String.sub s (i - 4) 4 = "a.m."))
    then String.sub s i (String.length s - i)
    else cut (i - 1)
  in
  cut (String.length s - 1)
;;

(* Up to [k] characters after the hit, cut at the first sentence end. *)
let past k h =
  let s =
    low (String.sub h.doc.text (stop h) (min k (String.length h.doc.text - stop h)))
  in
  let n = String.length s in
  let rec cut i =
    if i + 1 >= n
    then s
    else if
      (s.[i] = '.' || s.[i] = ';')
      && s.[i + 1] = ' '
      && not
           (i >= 3 && (String.sub s (i - 3) 4 = "p.m." || String.sub s (i - 3) 4 = "a.m."))
    then String.sub s 0 i
    else cut (i + 1)
  in
  cut 0
;;

(* "may" as a permission. Before a digit it is the month. *)
let may s =
  let n = String.length s in
  let rec go i =
    i + 4 <= n
    && ((String.sub s i 4 = "may "
         && (i = 0 || s.[i - 1] = ' ')
         && not (i + 4 < n && s.[i + 4] >= '0' && s.[i + 4] <= '9'))
        || go (i + 1))
  in
  go 0
;;

let matched h = low (Re.Group.get h.g 0)

let cite h =
  let n = String.length h.doc.text in
  let a = max 0 (start h - 40) in
  { doc_type = h.doc.kind
  ; offset = start h
  ; clause = String.sub h.doc.text a (min 240 (n - a))
  }
;;

let settle values =
  match List.sort_uniq compare (List.map fst values) with
  | [] -> Absent
  | [ v ] -> Found (v, snd (List.find (fun (w, _) -> w = v) values))
  | vs -> Conflict vs
;;

let earlier_offer s =
  any
    s
    [ "prior tender"
    ; "prior offer"
    ; "previous tender"
    ; "previous offer"
    ; "last tender"
    ; "last offer"
    ; "earlier offer"
    ; "earlier tender"
    ; "completed a tender"
    ; "completed tender"
    ]
;;

let pick ?(historical = fun h -> earlier_offer (before 160 h)) docs r value =
  List.concat_map
    (fun d ->
       List.filter_map
         (fun h ->
            match value h with
            | Some v when not (historical h) -> Some (v, cite h)
            | _ -> None)
         (all r d))
    docs
;;

(* A security match may start at "tender offer for", inside a historical reference. *)
let operative docs r value =
  let historical h =
    let prefix = before 200 h in
    let prefix =
      if
        any
          prefix
          [ "but for the present offer"; "but in this offer"; "but under this offer" ]
      then ""
      else prefix
    in
    let context = prefix ^ matched h in
    earlier_offer context
    || any
         context
         [ "prior buyback"
         ; "previous buyback"
         ; "earlier buyback"
         ; "past tender"
         ; "older tender"
         ; "prior self-tender"
         ; "abandoned proposal"
         ; "previously offered"
         ; "offered to exchange"
         ; "offered to purchase"
         ; "prior repurchase"
         ; "earlier repurchase"
         ; "previous repurchase"
         ; "prior exchange offer"
         ; "previous exchange offer"
         ; "completed its tender"
         ]
  in
  pick ~historical docs r value
;;

(* {2 Numbers and dates} *)

let trim_decimal s =
  if String.contains s '.'
  then (
    let n = ref (String.length s) in
    while s.[!n - 1] = '0' do
      decr n
    done;
    if s.[!n - 1] = '.' then decr n;
    String.sub s 0 !n)
  else s
;;

let plain s = String.concat "" (String.split_on_char ',' s)

let number s =
  let s = plain s in
  let s =
    if String.ends_with ~suffix:"." s then String.sub s 0 (String.length s - 1) else s
  in
  Option.map (fun f -> f, trim_decimal s) (float_of_string_opt s)
;;

let decimal f =
  if f = 0.
  then "0"
  else (
    let digits = max 0 (11 - int_of_float (floor (log10 (abs_float f)))) in
    trim_decimal (Printf.sprintf "%.*f" digits f))
;;

let fraction_of_percent f = decimal (f /. 100.)

let months =
  String.split_on_char '|' (String.sub month 1 (String.length month - 2))
  |> List.mapi (fun i m -> m, i + 1)
;;

let date_at h i =
  match get h i, get h (i + 1), get h (i + 2) with
  | Some m, Some d, Some y ->
    Clock.parse_date
      (Printf.sprintf "%s-%02d-%02d" y (List.assoc (low m) months) (int_of_string d))
  | _ -> None
;;

(* "12:00 midnight" on a date means the end of that date. *)
let time_at h i =
  match get h i, get h (i + 1), get h (i + 2), get h (i + 3) with
  | _, _, _, Some _ -> Some "24:00"
  | Some hour, Some minute, Some half, _ ->
    let hour = int_of_string hour mod 12 in
    let pm = low half = "p" in
    if (not pm) && hour = 0 && minute = "00"
    then Some "24:00"
    else if hour > 12 || int_of_string minute > 59
    then None
    else Some (Printf.sprintf "%02d:%s" (if pm then hour + 12 else hour) minute)
  | _ -> None
;;

(* A bare date agrees with the same date and a time. *)
let settle_dates values =
  let dates = List.sort_uniq compare (List.map (fun ((d, _), _) -> d) values) in
  let times = List.sort_uniq compare (List.filter_map (fun ((_, t), _) -> t) values) in
  match dates, times with
  | [], _ -> Absent
  | [ d ], ([] | [ _ ]) ->
    let v, c =
      Option.value
        ~default:(List.hd values)
        (List.find_opt (fun ((_, t), _) -> t <> None) values)
    in
    Found (d ^ Option.fold ~none:"" ~some:(fun t -> "T" ^ t) (snd v), c)
  | ds, ts ->
    Conflict
      (if List.length ds > 1 then ds else List.map (fun t -> List.hd ds ^ "T" ^ t) ts)
;;

(* {2 Fields} *)

let dollars = "[0-9]+(?:\\.[0-9]+)?"
let cash_each amount = "offers? \\$ ?" ^ amount ^ " (?:in cash )?for each share"

let security_re =
  pattern
    [ [ "offer"; "seeks to"; "proposes to"; "invit"; "tendering to"; "dutch auction" ]
    ; [ "purchase"
      ; "repurchase"
      ; "buy"
      ; "exchange"
      ; "acquire"
      ; "offer seeks"
      ; "tender"
      ; "auction for"
      ; "for each share"
      ]
    ]
    ("\\b(?:(?:offer(?:s|ing|ed)?|seeks|proposes|tendering)\\b"
     ^ "(?:[^.;]|\\.[0-9]|(?:Inc|Corp|Co)\\.){0,200}?"
     ^ "\\bto (?:purchase|repurchase|buy|exchange|acquire)|tender offer for|offer \
        seeks|invit(?:es|ing) (?:tenders|holders) of|dutch auction for|"
     ^ cash_each dollars
     ^ ")\\b"
     ^ within 0 300
     ^ "\\b((?:shares of (?:its |our |the )?(?:series [a-z0-9-]+ \
        )?(?:(?:cumulative|redeemable|convertible|perpetual) ){0,4})?preferred|auction[- \
        ](?:rate|market|preferred)|convertible "
     ^ within 0 30
     ^ "notes|(?:senior|subordinated) "
     ^ within 0 30
     ^ "notes|debentures|notes due|debt notes|stock options|options to \
        purchase|warrants|common shares|common stock|units|interests|shares of \
        beneficial interest|shares)\\b")
;;

let security docs =
  let value h =
    Option.map
      (fun s ->
         let s = low s in
         if any s [ "auction"; "preferred" ]
         then "preferred"
         else if any s [ "notes"; "debentures" ]
         then "debt"
         else if has s "options"
         then "options"
         else if has s "warrants"
         then "warrants"
         else if s = "units" || s = "interests"
         then "units"
         else "common")
      (get h 1)
  in
  let offered h =
    let invitation = String.starts_with ~prefix:"invites holders" (matched h) in
    if
      any (before 80 h) [ "neither an "; "not an "; "does not "; "no intention to " ]
      || (invitation && not (has (past 120 h) "to tender"))
    then None
    else value h
  in
  settle (operative docs security_re offered)
;;

(* The subject must be the offered shares: "securities listed on" describes a portfolio. *)
let listed_re =
  pattern
    [ [ "shares"; "common stock" ]
    ; [ "listed"; "trade" ]
    ; [ "nyse"; "new york"; "nasdaq"; "cboe" ]
    ]
    ("\\b(?:shares|common stock)\\b"
     ^ within 0 120
     ^ "\\b(?:(?:are|is)\\b"
     ^ within 0 40
     ^ "\\b(?:listed|traded)|trades?|, (?:listed|traded))\\b"
     ^ within 0 60
     ^ "\\bon (?:the )?"
     ^ exchange
     ^ "|\\b(nyse|nasdaq|cboe)-listed common (?:shares|stock)\\b")
;;

let unlisted_re =
  pattern
    [ [ "listed"; "traded"; "market" ] ]
    ("(?:\\bnot (?:currently |presently )?(?:listed|traded)|\\bno (?:established |public \
      |secondary )+(?:trading )?market|\\bnot be listed|\\bis not listed)"
     ^ within 0 40)
;;

let listing docs =
  let context h =
    let prefix = before 200 h in
    let local =
      match String.rindex_opt prefix ',' with
      | None -> prefix
      | Some i -> String.sub prefix (i + 1) (String.length prefix - i - 1)
    in
    local ^ matched h ^ past 40 h
  in
  let yes h =
    let s = context h in
    if
      any
        s
        [ " not "
        ; "no longer"
        ; "delisted"
        ; "preferred"
        ; "notes"
        ; "companies"
        ; "issuers"
        ; "portfolio"
        ; "underlying"
        ; "holdings in "
        ; "holdings of "
        ; "whose shares"
        ; "third-party"
        ]
    then None
    else
      Option.map
        (fun e ->
           let e = low e in
           "listed:"
           ^
           if has e "american" || has e "mkt"
           then "NYSE_AMERICAN"
           else if has e "arca"
           then "NYSE_ARCA"
           else if String.starts_with ~prefix:"n" e && not (has e "nasdaq")
           then "NYSE"
           else if has e "nasdaq"
           then "NASDAQ"
           else "CBOE")
        (match get h 1 with
         | Some _ as e -> e
         | None -> get h 2)
  in
  let no h =
    let s = context h in
    if
      any
        s
        [ "preferred"; "notes"; "companies"; "issuers"; "portfolio"; "securities that" ]
    then None
    else Some "not_listed"
  in
  settle (operative docs listed_re yes @ operative docs unlisted_re no)
;;

let closed_end_re =
  pattern
    [ [ "closed-end" ] ]
    ("\\b(?:fund|trust|inc|company|corporation|corp|llc|l\\.p|partnership)\\b[.\")]{0,3},? \
      ?(?:\\((?:the )?\"[a-z ]{2,20}\"\\),? )?(?:is )?an? "
     ^ within 0 80
     ^ "closed-end|\\bregistered under the (?:investment company|1940) act\\b"
     ^ within 0 60
     ^ "\\bas an? "
     ^ within 0 60
     ^ "closed-end")
;;

let bdc_re =
  pattern
    [ [ "business development" ] ]
    "elected to be (?:regulated|treated) as an? business development company"
;;

let interval_re =
  pattern
    [ [ "interval fund"; "23c-3" ] ]
    ("(?:operates as an? |is an? |as an )\"?interval fund|(?:pursuant to|under|in \
      reliance on) rule 23c-3"
     ^ within 0 1)
;;

let fund docs =
  let unless h v = if has (before 60 h ^ matched h) " not " then None else Some v in
  let bdc = pick docs bdc_re (fun h -> unless h "bdc") in
  let interval = pick docs interval_re (fun h -> unless h "interval") in
  (* Both are closed-end by law, so the narrower statement wins. *)
  settle
    (if bdc <> [] || interval <> []
     then bdc @ interval
     else pick docs closed_end_re (fun h -> unless h "closed_end"))
;;

let expires =
  "\\b(?:will expire|expires|expire|expiring|expiration date\"? (?:is|of|means)|will \
   terminate|terminates|remain open until)\\b"
;;

let expiry_time_first =
  pattern
    [ [ "expir"; "terminat"; "remain open" ]; [ "m."; "midnight"; " am"; " pm" ] ]
    (expires ^ within 0 80 ^ "\\b" ^ time ^ within 0 60 ^ "\\b" ^ date)
;;

let expiry_date_first =
  pattern
    [ [ "expir"; "terminat"; "remain open" ] ]
    (expires ^ "(?: on)?" ^ within 0 20 ^ "\\b" ^ date ^ "(?:,? at " ^ time ^ ")?")
;;

let extension_re =
  pattern
    [ [ "exten" ]; [ "until"; "through"; " to " ] ]
    ("\\bexten(?:d|ds|ded|ding|sion)\\b"
     ^ within 0 260
     ^ "\\b(?:to|until|through) (?:"
     ^ time
     ^ within 0 60
     ^ "\\b)?"
     ^ date)
;;

let expired_re =
  pattern
    [ [ "offer" ]; [ "expired"; "terminated" ] ]
    "\\b(?:offer|tender offer)\\b[^.;]{0,60}\\b(?:expired|terminated) (?:at|on)\\b"
;;

let old_expiry h =
  any
    (before 60 h ^ matched h)
    [ "previously"
    ; "originally"
    ; "was scheduled"
    ; "had been scheduled"
    ; "prior to the ext"
    ]
;;

let about_the_offer h = any (before 120 h ^ matched h) [ "offer"; "expiration" ]

(* "The Offer will now expire at": the same groups as [extension_re]. *)
let now_expires_re =
  pattern
    [ [ "will now expire"; "now expires"; "new expiration date" ] ]
    ("\\b(?:will now expire|now expires|new expiration date)\\b"
     ^ within 0 60
     ^ "\\b(?:"
     ^ time
     ^ within 0 60
     ^ "\\b)?"
     ^ date)
;;

let extension docs =
  let new_date r =
    pick docs r (fun h ->
      if about_the_offer h && not (has (before 40 h) "right to" || may (before 40 h))
      then Option.map (fun d -> d, time_at h 1) (date_at h 5)
      else None)
  in
  settle_dates (new_date extension_re @ new_date now_expires_re)
;;

let stated_expiry docs =
  let read r ~time ~date =
    pick docs r (fun h ->
      if about_the_offer h && not (old_expiry h)
      then Option.map (fun d -> d, time_at h time) (date_at h date)
      else None)
  in
  settle_dates
    (read expiry_time_first ~time:1 ~date:5 @ read expiry_date_first ~time:4 ~date:1)
;;

let percent_of_nav =
  pattern
    [ [ "%"; "percent" ]; [ "nav"; "net asset value" ] ]
    ("([0-9]{1,3}(?:\\.[0-9]+)?) ?(?:%|percent) of (?:the |its |their )?"
     ^ "(?:[a-z']+ ){0,3}?"
     ^ nav)
;;

let at_nav =
  pattern
    [ [ "price" ]; [ "nav"; "net asset value" ] ]
    ("\\bprice (?:per (?:common )?share )?equal to (?:100% of )?(?:the |its |their )?"
     ^ "(?:[a-z']+ ){0,3}?"
     ^ nav)
;;

let fixed_price =
  let amount = "(" ^ dollars ^ ")" in
  pattern
    [ [ "price"; "per share"; "per option"; "for each share" ]; [ "$" ] ]
    ("\\b(?:(?:purchase|offer|tender) price (?:for this offer )?(?:of|is)|at a (?:fixed \
      )?(?:cash |purchase )?price of) \\$ ?"
     ^ amount
     ^ "|\\b(?:at|for) \\$ ?"
     ^ amount
     ^ " (?:in cash )?per (?:share|option)\\b|\\b"
     ^ cash_each amount
     ^ "\\b")
;;

(* The first dollar amount can be one end of a range. Only a separate auction
   clause can establish that the mechanism is a Dutch auction. *)
let range_suffix =
  Re.compile
    (Re.Perl.re
       "^(?: per share)? *(?:(?:-|to |or |through |and ) *\\$? *[0-9]|or \
        (?:more|less|higher|lower|greater)\\b)")
;;

let dutch_re =
  pattern
    [ [ "less than"; "dutch" ] ]
    "\\bnot (?:greater|more|higher) than \\$ ?[0-9.]+ (?:per share )?(?:nor|and not|or) \
     less than|dutch auction"
;;

let fee_re =
  pattern
    [ [ "less" ]; [ "fee" ] ]
    ("\\bless\\b" ^ within 0 30 ^ "\\b(?:repurchase|processing|redemption|tender) fee")
;;

let price docs =
  let fraction h =
    match Option.bind (get h 1) number with
    | Some (f, _) when f >= 50. && f <= 110. ->
      let b = before 90 h in
      if
        (not (any b [ "price"; " at "; "cash"; "offer" ]))
        || any
             b
             [ "trading"
             ; "traded"
             ; "trades"
             ; "market price"
             ; "average"
             ; "discount"
             ; "invest"
             ; "advisory fee"
             ]
      then None
      else Some ("nav:" ^ fraction_of_percent f)
    | _ -> None
  in
  let par h =
    if any (matched h) [ "less than" ] || has (before 30 h) "market"
    then None
    else Some "nav:1"
  in
  let usd h =
    let context = before 240 h in
    let v = List.find_map (get h) [ 1; 2; 3 ] in
    if
      Re.execp range_suffix (past 60 h)
      || any
           context
           [ "exercise price"
           ; "strike price"
           ; "option plan"
           ; "options exercisable"
           ; "portfolio securities"
           ; "trading "
           ; "last traded"
           ; "closing price"
           ; "market price"
           ; "traded at "
           ; "traded for "
           ; "closed "
           ; "par value of"
           ; "exercisable "
           ; "option exercise"
           ]
      || (get h 2 <> None
          && not (any context [ "offer"; "to purchase"; "repurchase"; "tender" ]))
      || (has (matched h) "per option" && not (has context "options"))
    then None
    else Option.map (fun (_, s) -> "usd:" ^ s) (Option.bind v number)
  in
  let found =
    operative docs percent_of_nav fraction
    @ operative docs at_nav par
    @ operative docs fixed_price usd
    @ operative docs dutch_re (fun h ->
      if has (before 20 h) " not a" then None else Some "dutch")
  in
  match settle found with
  | Found (v, c)
    when String.starts_with ~prefix:"nav:" v && pick docs fee_re (fun _ -> Some "") <> []
    -> Found ("nav_less_fee", c)
  | r -> r
;;

let nav_as_of =
  pattern
    [ [ "nav"; "net asset value" ]; [ "as of"; "determined"; "calculated"; "computed" ] ]
    (nav
     ^ within 0 120
     ^ "\\b(?:as of|determined|calculated|computed)\\b"
     ^ within 0 100
     ^ "\\b(?:((?:business |trading )?day (?:immediately |next \
        )*(?:following|after))|((?:day|date) (?:on which|that|of|the offer|the \
        tender)|expiration date)|"
     ^ date
     ^ ")")
;;

let nav_reference docs =
  let value h =
    let tail = past 90 h in
    let ends = any (matched h ^ tail) [ "expir"; "terminat"; "remain open" ] in
    match get h 1, get h 2, date_at h 3 with
    | Some _, _, _ when ends -> Some "day_after_expiry"
    | _, Some _, _ when ends && not (has (matched h) "business day") -> Some "expiry_day"
    | _, _, Some d -> Some ("date:" ^ d)
    | _ -> None
  in
  settle (pick docs nav_as_of value)
;;

let up_to = "\\bup to (?:an aggregate of |approximately )?"

let size_percent_re =
  pattern
    [ [ "up to" ]; [ "%"; "percent" ]; [ "outstanding" ] ]
    (up_to
     ^ "([0-9]{1,3}(?:\\.[0-9]+)?) ?(?:%|percent) (?:\\([^)]{0,40}\\) )?of \
        (?:its|the|our)\\b"
     ^ within 0 60
     ^ "\\boutstanding")
;;

let size_shares_re =
  pattern
    [ [ "up to" ]; [ "shares"; "stock"; "units"; "interests" ] ]
    (up_to ^ "([0-9][0-9,]{3,}) (?:of its |of the )?" ^ within 0 60 ^ "\\b" ^ shares)
;;

(* "4,628,000 of its outstanding shares", without "up to", and "up to 10% (11,234,567) of". *)
let size_shares_bare_re =
  pattern
    [ [ "purchase"; "for cash"; "up to" ]; [ "outstanding" ] ]
    ("\\b(?:to purchase|for cash|up to [0-9.]+ ?%) \\(?([0-9][0-9,]{3,})\\)? of \
      (?:its|the)\\b"
     ^ within 0 60
     ^ "\\boutstanding")
;;

(* "which represents approximately 25% of the Fund's outstanding shares". *)
let size_represents_re =
  pattern
    [ [ "represent" ]; [ "outstanding" ] ]
    ("\\brepresent(?:s|ing) (?:approximately |about )?([0-9]{1,3}(?:\\.[0-9]+)?) \
      ?(?:%|percent) of (?:its|the)\\b"
     ^ within 0 60
     ^ "\\boutstanding")
;;

let size_usd_re =
  pattern [ [ "up to" ]; [ "$" ] ] (up_to ^ "\\$ ?([0-9][0-9,]*(?:\\.[0-9]+)?)( million)?")
;;

let is_the_offer h =
  let b = before 240 h in
  any (b ^ matched h) [ "offer"; "purchase"; "tender" ]
  && (not
        (any
           (before 60 h)
           [ "additional"
           ; "increase"
           ; "borrow"
           ; "credit"
           ; "issue "
           ; "beneficially"
           ; " owns"
           ; " owned"
           ]))
  && not (String.ends_with ~suffix:"by " b)
;;

let size docs rs transform =
  settle
    (List.concat_map
       (fun r -> pick docs r (fun h -> if is_the_offer h then transform h else None))
       rs)
;;

let minimum_none =
  pattern
    [ [ "minimum" ]; [ "condition"; "contingent" ] ]
    ("\\bnot (?:conditioned|contingent) (?:up)?on" ^ within 0 60 ^ "\\bminimum")
;;

let minimum_some =
  pattern
    [ [ "at least" ]; [ "condition"; "contingent" ] ]
    ("\\b(?:conditioned|contingent|condition)\\b"
     ^ within 0 100
     ^ "\\bat least ([0-9][0-9,]*(?:\\.[0-9]+)?) ?(%|percent)?"
     ^ within 0 40
     ^ "\\b"
     ^ shares)
;;

let minimum docs =
  let some h =
    if has (before 30 h) "not "
    then None
    else
      Option.map
        (fun (_, s) -> (if get h 2 <> None then "percent:" else "shares:") ^ s)
        (Option.bind (get h 1) number)
  in
  settle (pick docs minimum_none (fun _ -> Some "none") @ pick docs minimum_some some)
;;

let conditions_re =
  pattern
    [ [ "condition" ] ]
    "\\bsubject to (?:[a-z]+ ){0,4}conditions|\\bconditions (?:of|to) the (?:tender \
     )?offer"
;;

(* Require an allocation clause. "First" and "before" also occur in instructions
   for sending forms. A preference says nothing about this holder's eligibility. *)
let odd_words = [ "odd lot"; "odd-lot"; "fewer than 100"; "less than 100" ]
let odd_holder = "\\bodd[ -]lots?(?: (?:holdings|tenders|(?:share|stock)?holders?))?\\b"
let threshold = "(?:fewer|less) than 100 shares"

let qualifying_lots =
  "(?:"
  ^ odd_holder
  ^ "(?:(?: of | from holders of | owning )"
  ^ threshold
  ^ "| holding 99 or fewer shares)?"
  ^ "(?: properly tendered at or below the (?:selected )?purchase price)?"
  ^ "(?: by holders tendering all (?:of )?their shares| who tender all (?:of )?their \
     shares| who tender all shares they own)?"
  ^ "|\\bshares (?:properly |validly )?(?:tendered by |from )(?:holders|owners) of "
  ^ threshold
  ^ ")"
;;

let small_holder =
  "\\b(?:share|stock)?holders (?:who (?:beneficially )?own|owning) "
  ^ threshold
  ^ " (?:and |who )tender(?:ing)? all (?:(?:of )?their|such) shares"
;;

let preference = "(?:(?:first |purchase )?priority|preference|preferential treatment)"

let first_purchase =
  "(?:buy|purchase|accept(?: for payment)?) (?:all )?(?:(?:properly|validly) tendered )?"
;;

let odd_yes =
  pattern
    [ odd_words ]
    (qualifying_lots
     ^ " (?:(?:will|shall) (?:(?:have|receive|be given) "
     ^ preference
     ^ "|be (?:exempt from proration|(?:accepted|purchased|bought)(?: for purchase)? \
        (?:first|(?:in full )?(?:without|before|prior to) (?:any )?proration)))|(?:will \
        not be|are not) subject to proration|are exempt from proration)\\b"
     ^ "|\\bwill grant preferential acceptance to (?:small )?"
     ^ small_holder
     ^ "|\\btenders of "
     ^ threshold
     ^ " will be accepted in full ahead of all other tenders\\b"
     ^ "|\\b(?:will|shall) (?:purchase|accept) shares in the following order(?: of \
        priority)?: first, from (?:all )?"
     ^ odd_holder
     ^ "|\\bwith odd[ -]lot priority for holders of "
     ^ threshold
     ^ "|\\b(?:will|shall) give (?:priority|preference) to "
     ^ odd_holder
     ^ "|\\b(?:(?:will|shall) first |first, (?:we|the company) will )"
     ^ first_purchase
     ^ "(?:"
     ^ odd_holder
     ^ "|shares (?:properly |validly )?tendered by (?:"
     ^ odd_holder
     ^ "|"
     ^ small_holder
     ^ "))"
     ^ "|"
     ^ small_holder
     ^ " will (?:be (?:accepted|purchased) (?:without proration|first)|not be subject to \
        proration|receive priority)\\b")
;;

let odd_no =
  pattern
    [ odd_words ]
    (qualifying_lots
     ^ " (?:(?:(?:will|shall) not (?:have|receive|be given)|are not given) (?:any )?"
     ^ preference
     ^ "|will receive no (?:priority|preference)|will not be exempt from proration)\\b"
     ^ "|\\b(?:there is no odd[ -]lot priority in this offer|no odd[ -]lot priority will \
        be provided|will not grant preferential acceptance to "
     ^ odd_holder
     ^ ")\\b"
     ^ "|\\b(?:with no odd[ -]lot priority|no odd[ -]lot (?:priority will be given(?: to \
        any (?:tendering )?stockholder)?|exemption from proration is available(?: in \
        this offer)?)|will not apply (?:a separate )?odd[ -]lot priority)\\b"
     ^ "|\\b(?:(?:will|shall) (?:not give (?:priority|preference)|give no \
        (?:priority|preference))|no (?:priority(?: or preferential \
        treatment)?|preference) (?:will be|is) given|(?:priority|preference) will not be \
        given) to "
     ^ odd_holder)
;;

let odd_lots docs =
  let allocation value h =
    let after = past 100 h
    and prior = before 160 h in
    if
      String.ends_with ~suffix:"non-" prior
      || String.ends_with ~suffix:"non " prior
      || may prior
      || any
           prior
           [ "no assurance"
           ; "cannot guarantee"
           ; "no guarantee"
           ; "incorrect to"
           ; "if we amend"
           ; "if approved"
           ; "if adopted"
           ; "if the offer is amended"
           ; "hypothetical"
           ; "whether "
           ; "could "
           ; "might "
           ; "reserves the right"
           ; "at our discretion"
           ; "cannot assure"
           ]
      || any after [ "notice"; "mailing"; "forms"; "notification"; "delivery" ]
      || List.exists
           (fun prefix -> String.starts_with ~prefix after)
           [ " in "
           ; " for "
           ; " to "
           ; " only for "
           ; " if approved"
           ; " if we amend"
           ; " if authorized"
           ]
    then None
    else Some value
  in
  settle
    (operative docs odd_yes (allocation "yes") @ operative docs odd_no (allocation "no"))
;;

let proration_re =
  pattern
    [ [ "pro rata"; "pro-rata"; "prorat"; "pro-rat"; "ratabl"; "in proportion" ] ]
    "\\bpro[ -]?rata\\b|\\bpro-?rat(?:ed|ion)\\b|\\bratabl[ey]\\b|\\bin proportion to\\b"
;;

(* How shares are taken if too many are tendered. A rule looks ahead. What an earlier offer took is
   not one, and neither is an exemption for small holders alone. *)
let proration_rule docs =
  let value h =
    let near = before 30 h in
    let s = before 400 h ^ matched h ^ past 400 h in
    if any near [ "not subject to "; "not be subject to "; "no "; "without " ]
    then if any s odd_words then None else Some "none"
    else if
      any
        s
        [ "was oversubscribed"
        ; "were purchased"
        ; "were accepted"
        ; "was accepted"
        ; "fund purchased"
        ; "fund accepted"
        ; "trust purchased"
        ; "trust accepted"
        ]
    then None
    else if
      String.ends_with ~suffix:"subject to " near
      || (any
            s
            [ "if more"
            ; "exceed"
            ; "in excess of"
            ; "oversubscribed"
            ; "over-subscribed"
            ; "greater than"
            ; "greater number"
            ; "more shares"
            ]
          && any s [ " will "; " shall "; " would " ])
    then Some "pro_rata"
    else None
  in
  settle (pick docs proration_re value)
;;

(* Capitalized words. A full stop ends the name unless it belongs to a company suffix. *)
let adviser_re =
  let word =
    "(?:L\\.P\\.|L\\.L\\.C\\.|Inc\\.|Co\\.|Corp\\.|Ltd\\.|[A-Z]\\.|[A-Z][A-Za-z&'-]*)"
  in
  pattern
    ~opts:[]
    [ [ "adviser"; "advisor"; "manager" ] ]
    ("("
     ^ word
     ^ "(?:,? (?:"
     ^ word
     ^ "|of|and|&)){1,8}) \\((?:the )?\"(?:Investment )?(?:Adviser|Advisor|Manager)\"\\)"
    )
;;

let adviser docs =
  settle
    (List.concat_map
       (fun d ->
          List.filter_map
            (fun h ->
               Option.map
                 (fun s ->
                    let s =
                      String.concat
                        ""
                        (String.split_on_char
                           '.'
                           (String.concat "" (String.split_on_char ',' s)))
                    in
                    String.uppercase_ascii s, cite h)
                 (get h 1))
            (all adviser_re d))
       docs)
;;

(* {2 Results, read from amendments only} *)

(* Four bare digits that read as a year are one: "as of February 9, 2016, 1,200,000 shares". *)
let count =
  "\\b([0-9]{1,3}(?:,[0-9]{3})+|[0-9]{3}|[0-9]{5,}|(?:1[0-8]|2[1-9]|[3-9][0-9])[0-9]{2})"
;;

let tendered_re =
  pattern
    [ [ "tender" ]; [ "shares"; "stock"; "units"; "interests" ] ]
    (count
     ^ " "
     ^ within 0 40
     ^ "\\b"
     ^ shares
     ^ "\\b"
     ^ within 0 80
     ^ "\\b(?:were|was|had been|have been) (?:(?:properly|validly|duly) )?(?:and not \
        (?:properly |validly )?withdrawn )?tendered|\\b(?:tenders of|tendered) (?:a \
        total of )?"
     ^ count
     ^ " "
     ^ shares)
;;

let accepted_re =
  pattern
    [ [ "accepted"; "purchased" ]; [ "shares"; "stock"; "units"; "interests" ] ]
    ("\\b(?:has |have )?(?:accepted|purchased)\\b"
     ^ within 0 60
     ^ "\\b"
     ^ count
     ^ " "
     ^ within 0 60
     ^ "\\b"
     ^ shares)
;;

let factor_re =
  pattern
    [ [ "ration" ] ]
    ("\\bpro-? ?ration (?:factor|percentage|rate)\\b"
     ^ within 0 50
     ^ " ([0-9]*\\.?[0-9]+) ?(%|percent)?")
;;

let share_taken_re =
  pattern
    [ [ "accepted"; "purchased" ]; [ "%"; "percent" ]; [ "tendered" ] ]
    ("\\b(?:accepted|purchased)\\b"
     ^ within 0 60
     ^ "\\b([0-9]{1,3}(?:\\.[0-9]+)?) ?(?:%|percent) of (?:the |each |all )?"
     ^ within 0 60
     ^ "\\btendered")
;;

(* "37.5% of the Shares so tendered by each holder have been accepted". *)
let taken_share_re =
  pattern
    [ [ "accepted"; "purchased" ]; [ "%"; "percent" ]; [ "tendered" ] ]
    ("\\b([0-9]{1,3}(?:\\.[0-9]+)?) ?(?:%|percent) of (?:the |all )?"
     ^ within 0 40
     ^ "\\btendered\\b"
     ^ within 0 80
     ^ "\\b(?:have been|were|will be|has been) (?:accepted|purchased)")
;;

let all_taken_re =
  pattern
    [ [ "accepted"; "purchased" ]; [ "tendered" ] ]
    ("\\b(?:accepted|purchased) (?:for (?:payment|purchase) )?all (?:of the |of such \
      |such )?"
     ^ shares
     ^ within 0 60
     ^ "\\btendered|\\ball "
     ^ shares
     ^ within 0 40
     ^ "\\btendered\\b"
     ^ within 0 40
     ^ "\\b(?:were|have been) (?:accepted|purchased)")
;;

let shares_count h =
  let v =
    if get h 1 <> None then get h 1 else if Re.Group.test h.g 2 then get h 2 else None
  in
  Option.map snd (Option.bind v number)
;;

let accepted_count h = Option.map snd (Option.bind (get h 1) number)

(* Rates printed with different rounding are one statement: keep the most precise. *)
let settle_rates values =
  let precision s = String.length s in
  match List.sort (fun (a, _) (b, _) -> compare (precision b) (precision a)) values with
  | [] -> Absent
  | (best, c) :: rest ->
    let agrees (v, _) =
      let digits = max 0 (precision v - 2) in
      abs_float (float_of_string best -. float_of_string v)
      <= (0.51 *. (10. ** float_of_int (-digits))) +. 1e-9
    in
    if List.for_all agrees rest
    then Found (best, c)
    else Conflict (List.sort_uniq compare (List.map fst values))
;;

let accept_rate docs =
  let rate ~percent s =
    match number s with
    | Some (f, _) when percent && f > 0. && f <= 100. -> Some (fraction_of_percent f)
    (* A bare factor above one is a percent without its sign, or something else. *)
    | Some (f, s) when (not percent) && f > 0. && f <= 1. ->
      Some (if String.starts_with ~prefix:"." s then "0" ^ s else s)
    | _ -> None
  in
  settle_rates
    (pick docs factor_re (fun h ->
       Option.bind (get h 1) (rate ~percent:(get h 2 <> None)))
     @ pick docs share_taken_re (fun h -> Option.bind (get h 1) (rate ~percent:true))
     @ pick docs taken_share_re (fun h -> Option.bind (get h 1) (rate ~percent:true))
     @ pick docs all_taken_re (fun h ->
       if has (before 30 h) "not " then None else Some "1"))
;;

let preliminary_re =
  pattern
    [ [ "preliminary" ] ]
    "\\bpreliminary (?:results|count|basis|information|number|pro-?ration)"
;;

let final_re =
  pattern [ [ "final" ] ] "\\bfinal (?:results|count|number|pro-?ration|amendment)"
;;

let cancelled_re =
  pattern
    [ [ "offer" ]; [ "terminat"; "withdraw"; "cancel" ] ]
    "\\b(?:has|have) (?:determined to |elected to |decided to \
     )?(?:terminated?|withdrawn?|cancell?(?:ed)?) (?:the |its )?(?:[a-z]+ \
     ){0,2}?offer\\b|\\boffer (?:has been|was|is being|is hereby|is) \
     (?:terminated|withdrawn|cancell?ed)\\b"
;;

let cancelled docs =
  let value h =
    let tail = past 12 h in
    if
      has (before 40 h ^ matched h) " not "
      || any (before 40 h) [ " if "; " unless "; "event " ]
      || may (before 40 h)
      || List.exists
           (fun p -> String.starts_with ~prefix:p tail)
           [ " at 1"; " at 5"; " at 4"; " at 6"; " at m" ]
    then None
    else Some "yes"
  in
  settle (pick docs cancelled_re value)
;;

let original_filed_re =
  pattern [ [ "filed" ] ] ("\\bfiled\\b" ^ within 0 100 ^ "\\bon " ^ date)
;;

let original_filed docs =
  let value h =
    if
      any (before 160 h) [ "schedule to"; "tender offer statement" ]
      && any
           (before 160 h ^ matched h)
           [ "originally"; "initially"; "amends"; "amendment" ]
    then date_at h 1
    else None
  in
  settle (pick docs original_filed_re value)
;;

let read mode docs =
  forget_states ();
  let docs = List.map (fun (kind, text) -> document kind text) docs in
  let result f = if mode = Amendment then f () else Absent in
  let value = function
    | Security -> security docs
    | Listing -> listing docs
    | Fund -> fund docs
    | Expiry -> if mode = Original then stated_expiry docs else extension docs
    | Restated_expiry -> result (fun () -> stated_expiry docs)
    | Price -> price docs
    | Nav_reference -> nav_reference docs
    | Size_percent ->
      let rs =
        size_percent_re :: (if mode = Original then [ size_represents_re ] else [])
      in
      size docs rs (fun h -> Option.map snd (Option.bind (get h 1) number))
    | Size_shares ->
      size docs [ size_shares_re; size_shares_bare_re ] (fun h ->
        Option.map snd (Option.bind (get h 1) number))
    | Size_usd ->
      size docs [ size_usd_re ] (fun h ->
        Option.map
          (fun (f, s) -> if get h 2 <> None then Printf.sprintf "%.0f" (f *. 1e6) else s)
          (Option.bind (get h 1) number))
    | Minimum -> minimum docs
    | Conditions -> settle (pick docs conditions_re (fun _ -> Some "yes"))
    | Odd_lots -> odd_lots docs
    | Proration_rule -> if mode = Original then proration_rule docs else Absent
    | Adviser -> adviser docs
    | Tendered -> result (fun () -> settle (pick docs tendered_re shares_count))
    | Accepted -> result (fun () -> settle (pick docs accepted_re accepted_count))
    | Accept_rate -> result (fun () -> accept_rate docs)
    | Result_stage ->
      result (fun () ->
        match pick docs preliminary_re (fun _ -> Some "preliminary") with
        | [] -> settle (pick docs final_re (fun _ -> Some "final"))
        | p -> settle p)
    | Cancelled -> result (fun () -> cancelled docs)
    | Expired -> settle (pick docs expired_re (fun _ -> Some "yes"))
    | Original_filed -> result (fun () -> original_filed docs)
  in
  List.map (fun f -> f, value f) fields
;;

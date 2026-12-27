module C = Clauses
module I = Edgar_index

type facts =
  { header : Submission.header
  ; sha256 : string
  ; kind : I.kind
  ; as_original : (C.field * C.reading) list
  ; as_amendment : (C.field * C.reading) list
  }

let facts (s : Submission.t) =
  match I.kind s.header.form with
  | Some ((Tender_original | Tender_amendment | Pre_commencement) as kind) ->
    let docs =
      List.map (fun (d : Submission.document) -> d.doc_type, d.text) s.documents
    in
    let as_original = if kind = Tender_original then C.read Original docs else [] in
    let ended = List.assoc_opt C.Expired as_original in
    Some
      { header = s.header
      ; sha256 = s.sha256
      ; kind
      ; as_original
      ; as_amendment =
          (match kind with
           | Tender_amendment -> C.read Amendment docs
           (* A final amendment is sometimes filed under the original's form. *)
           | Tender_original when ended <> Some C.Absent -> C.read Amendment docs
           | _ -> [])
      }
  | _ -> None
;;

type unread =
  | Missing
  | Unreadable of string

type group =
  | Listed_fund of string
  | Interval_fund
  | Unlisted_fund
  | Business_development of string
  | Operating_company
  | Other_security of string
  | Unresolved of
      { reason : string
      ; could_be_listed : bool
      }

let group_name = function
  | Listed_fund _ -> "listed_closed_end_fund"
  | Interval_fund -> "interval_fund"
  | Unlisted_fund -> "unlisted_fund"
  | Business_development _ -> "business_development_company"
  | Operating_company -> "operating_company"
  | Other_security s -> "other_security_" ^ s
  | Unresolved _ -> "unresolved"
;;

type entry =
  { field : C.field
  ; value : string
  ; accession : string
  ; usable : string
  ; cite : C.cite
  }

type abstention =
  { what : string
  ; why : string
  ; source : string
  }

type event =
  { id : string
  ; cik : string
  ; company : string
  ; launched : string
  ; usable : string
  ; clock : Submission.clock
  ; announced : string option
  ; group : group
  ; history : entry list
  ; abstentions : abstention list
  ; folded : string list
  ; deregistered : string option
  }

type outcome =
  { events : event list
  ; orphans : (string * string * string) list
  ; announced_only : int
  ; unread : (string * string * string * unread) list
  }

type issuer =
  { cik : string
  ; company : string
  ; rows : I.row list
  }

let lookback_days = 400

let recent rows ~before kind =
  List.exists
    (fun (r : I.row) ->
       I.kind r.form = Some kind
       && r.filed < before
       && Clock.days_between r.filed before <= lookback_days)
    rows
;;

let clearly_operating ~rows ~before =
  recent rows ~before I.Operating_report
  && not
       (List.exists
          (fun (r : I.row) ->
             r.filed < before
             &&
             match I.kind r.form with
             | Some (Fund_report | Interval_notice | Bdc_election) -> true
             | _ -> false)
          rows)
;;

(* An index row can be used from the day after its filing date. A tender row stays until its own
   header has been asked for the time. *)
let visible ~until (r : I.row) =
  match until with
  | None -> true
  | Some t ->
    (match I.kind r.form with
     | Some (Tender_original | Tender_amendment | Pre_commencement) ->
       r.filed <= Clock.date_of t
     | _ -> Clock.add_days r.filed 1 ^ "T00:00:00" <= t)
;;

let latest_name rows ~default =
  List.fold_left
    (fun (d, n) (r : I.row) -> if r.filed > d then r.filed, r.company else d, n)
    ("", default)
    rows
  |> snd
;;

let reading readings f = Option.value ~default:C.Absent (List.assoc_opt f readings)

let group ~rows ~launched facts ~cik =
  let kinds =
    List.filter_map
      (fun (r : I.row) -> Option.map (fun k -> k, r.filed) (I.kind r.form))
      rows
  in
  let recent = recent rows ~before:launched
  and last k =
    List.fold_left
      (fun m (k', d) -> if k = k' && d < launched then max m d else m)
      ""
      kinds
  in
  let get = reading facts.as_original in
  let listing = get Listing
  and subject =
    List.find_opt (fun (p : Submission.party) -> p.cik = cik) facts.header.subjects
  in
  let unresolved reason =
    Unresolved
      { reason
      ; could_be_listed =
          (match listing with
           | Found ("not_listed", _) -> false
           | _ -> true)
      }
  in
  let registered = last Exchange_registration
  and removed = last Exchange_removal in
  let bdc = last Bdc_election <> "" && last Bdc_election > last Bdc_withdrawal in
  let common () =
    match get Fund with
    | Conflict _ -> unresolved "fund_kind_conflict"
    | Found ("bdc", _) when bdc || not (recent Fund_report) ->
      Business_development
        (match listing with
         | Found ("not_listed", _) -> "unlisted"
         | Found _ -> "listed"
         | _ -> "unknown")
    | _ when bdc -> unresolved "business_development_in_index_only"
    | Absent when recent Fund_report -> unresolved "fund_not_stated"
    | Absent
      when recent Operating_report
           || Option.is_some (Option.bind subject (fun p -> p.sic)) -> Operating_company
    | Absent -> unresolved "no_issuer_evidence"
    | Found _ when recent Operating_report -> unresolved "fund_files_operating_reports"
    | Found _ when not (recent Fund_report) -> unresolved "fund_not_in_index"
    | Found (kind, _) ->
      let interval = kind = "interval" || recent Interval_notice in
      (match listing with
       | Conflict _ -> unresolved "listing_conflict"
       | Absent -> if interval then Interval_fund else unresolved "listing_not_stated"
       | Found ("not_listed", _) ->
         if interval
         then Interval_fund
         else if registered > removed
         then
           (* The registration may be for preferred shares or notes, so it settles nothing. *)
           Unresolved { reason = "unlisted_but_registered"; could_be_listed = true }
         else Unlisted_fund
       | Found (exchange, _) ->
         if interval
         then unresolved "listed_with_interval_notices"
         else if removed <> "" && removed >= registered
         then unresolved "listed_after_removal"
         else Listed_fund (String.sub exchange 7 (String.length exchange - 7)))
  in
  match get Security with
  | Found ((("preferred" | "debt" | "options" | "warrants") as s), _) -> Other_security s
  | Found _ -> common ()
  | Conflict _ -> unresolved "security_conflict"
  | Absent -> unresolved "security_not_stated"
;;

let value ?at (e : event) field =
  List.fold_left
    (fun last (x : entry) ->
       if x.field = field && Option.fold ~none:true ~some:(fun t -> x.usable <= t) at
       then Some x.value
       else last)
    None
    e.history
;;

let expiry_date e = Option.map (fun s -> String.sub s 0 10) (value e C.Expiry)
let closed e = value e C.Cancelled <> None

(* {2 Taking one filing} *)

let add_entry (e : event) f v cite (x : facts) =
  if value e f = Some v
  then e
  else
    { e with
      history =
        e.history
        @ [ { field = f
            ; value = v
            ; accession = x.header.accession
            ; usable = Submission.usable x.header
            ; cite
            }
          ]
    }
;;

let abstain (e : event) what why (x : facts) =
  { e with abstentions = e.abstentions @ [ { what; why; source = x.header.accession } ] }
;;

let longest_days = 400

let plausible_expiry launched v =
  let d = String.sub v 0 10 in
  let n = Clock.days_between launched d in
  n >= 0 && n <= longest_days
;;

(* Terms an original should state. Their absence is an abstention, not a "no". *)
let expected : C.field list =
  [ Expiry; Price; Nav_reference; Minimum; Conditions; Proration_rule; Adviser ]
;;

let take_original (e : event) x =
  let e =
    List.fold_left
      (fun e (f, r) ->
         match (f : C.field), (r : C.reading) with
         | (Expired | Restated_expiry | Original_filed), _ -> e
         | Expiry, Found (v, _) when not (plausible_expiry e.launched v) ->
           abstain e "expiry" "implausible" x
         | f, Found (v, c) -> add_entry e f v c x
         | f, Conflict _ -> abstain e (C.name f) "conflict" x
         | f, Absent ->
           if List.mem f expected then abstain e (C.name f) "not_stated" x else e)
      e
      x.as_original
  in
  let size =
    List.exists (fun f -> value e f <> None) [ C.Size_percent; Size_shares; Size_usd ]
  in
  if size then e else abstain e "size" "not_stated" x
;;

let results : C.field list = [ Tendered; Accepted; Accept_rate; Result_stage ]

let take_amendment (e : event) x =
  (* A statement that extends the offer is not its end, even when it is filed on the old last day. *)
  let over =
    reading x.as_amendment Expiry = Absent
    &&
    match expiry_date e with
    | Some d -> Clock.date_of (Submission.usable x.header) >= d
    (* With no known end, only the filing itself can say that the offer is over. *)
    | None -> reading x.as_amendment Expired <> Absent
  in
  List.fold_left
    (fun e (f, r) ->
       match (f : C.field), (r : C.reading) with
       (* What the issuer is, and which security it wants, is settled at the launch. *)
       | ( ( Security
           | Listing
           | Fund
           | Adviser
           | Original_filed
           | Conditions
           | Odd_lots
           | Proration_rule )
         , _ ) -> e
       | _, Absent -> e
       | Restated_expiry, Found (v, _) ->
         (match expiry_date e with
          | Some d
            when String.sub v 0 10 <> d
                 && reading x.as_amendment Expiry = Absent
                 (* An old date repeated after an extension is not news. *)
                 && not
                      (List.exists
                         (fun (h : entry) ->
                            h.field = Expiry
                            && String.sub h.value 0 10 = String.sub v 0 10)
                         e.history) -> abstain e "expiry" "restated_differently" x
          | _ -> e)
       | Restated_expiry, Conflict _ -> e
       | f, Conflict _ -> abstain e (C.name f) "conflict" x
       | Expiry, Found (v, _) when not (plausible_expiry e.launched v) ->
         abstain e "expiry" "implausible" x
       | f, Found _ when List.mem f results && not over ->
         (* Extension notices report how many shares are in so far. *)
         abstain
           e
           (C.name f)
           (if expiry_date e = None then "no_known_expiry" else "before_expiry")
           x
       | f, Found (v, c) -> add_entry e f v c x)
    e
    x.as_amendment
;;

let compatible a b =
  match a, b with
  | Some x, Some y -> x = y
  | _ -> true
;;

let found readings f =
  match reading readings f with
  | Found (v, _) -> Some v
  | _ -> None
;;

let link events x =
  let filed = x.header.filed in
  let live (e : event) =
    let last =
      match expiry_date e with
      | Some d -> Clock.add_days d 120
      | None -> Clock.add_days e.launched 300
    in
    e.launched <= filed
    && filed <= last
    && compatible (value e C.Security) (found x.as_amendment C.Security)
  in
  let live = List.filter live events in
  match found x.as_amendment C.Original_filed with
  | None -> live
  | Some d ->
    (* The text may give the acceptance date, up to a long weekend before EDGAR's filing date. *)
    let within n (e : event) =
      let k = Clock.days_between d e.launched in
      k >= 0 && k <= n
    in
    (match List.filter (within 0) live with
     | [] -> List.filter (within 4) live
     | l -> l)
;;

(* Two statements are one offer only when every term reads the same, unread ones included. *)
let same_offer (e : event) x =
  let get = found x.as_original in
  get C.Expiry <> None
  && value e C.Expiry = get C.Expiry
  && List.for_all
       (fun f -> value e f = get f)
       [ C.Security; Price; Size_percent; Size_shares; Size_usd ]
;;

type filed_as =
  | New_offer
  | Closing_amendment (** it names the statement it amends *)
  | Unclear (** it looks back at an ended offer, and states no live term of its own *)

(* Sentences about an earlier offer are common in new ones, so "expired" alone settles nothing. *)
let filed_as events x =
  if reading x.as_original Expired = Absent
  then New_offer
  else (
    let live =
      match found x.as_original C.Expiry with
      | Some v -> String.sub v 0 10 >= x.header.filed
      | None -> false
    in
    if live
    then New_offer
    else (
      match found x.as_amendment C.Original_filed, link events x with
      | Some _, [ _ ] -> Closing_amendment
      | _ -> Unclear))
;;

let build_issuer until (issuer : issuer) read =
  let in_time t = Option.fold ~none:true ~some:(fun u -> t <= u) until in
  let issuer =
    let rows = List.filter (visible ~until) issuer.rows in
    { issuer with rows; company = latest_name rows ~default:issuer.company }
  in
  let unread = ref []
  and orphans = ref [] in
  let seen = Hashtbl.create 16 in
  let filings =
    List.filter_map
      (fun (r : I.row) ->
         match I.kind r.form with
         | Some ((Tender_original | Tender_amendment | Pre_commencement) as kind)
           when not (Hashtbl.mem seen r.accession) ->
           Hashtbl.add seen r.accession ();
           let missing why =
             if in_time (Clock.add_days r.filed 1 ^ "T00:00:00")
             then
               if kind = Pre_commencement
               then
                 Some
                   ( Clock.add_days r.filed 1 ^ "T00:00:00"
                   , r.accession
                   , `Announced r.filed )
               else (
                 unread := (issuer.cik, r.filed, r.accession, why) :: !unread;
                 None)
             else None
           in
           (match read r.accession with
            | Error why -> missing why
            | Ok x
              when x.header.accession <> r.accession
                   || x.header.filed <> r.filed
                   || x.kind <> kind -> missing (Unreadable "header_differs_from_index")
            | Ok x ->
              let subject =
                List.exists
                  (fun (p : Submission.party) -> p.cik = issuer.cik)
                  x.header.subjects
              in
              if x.header.subjects = []
              then missing (Unreadable "no_subject_company")
              else if not subject
              then None (* indexed under its filer or parent as well *)
              else (
                let u = Submission.usable x.header in
                if not (in_time u)
                then None
                else if kind = Pre_commencement
                then Some (u, r.accession, `Announced r.filed)
                else Some (u, r.accession, `Offer x)))
         | _ -> None)
      issuer.rows
    |> List.sort (fun (a, b, _) (c, d, _) -> compare (a, b) (c, d))
  in
  let replace events (e : event) =
    List.map (fun (o : event) -> if o.id = e.id then e else o) events
  in
  let fold_in (e : event) x = { e with folded = e.folded @ [ x.header.accession ] } in
  (* An original that could not be read may be the one an amendment means. *)
  let hidden_since (e : event) x =
    found x.as_amendment C.Original_filed = None
    && List.exists
         (fun (_, filed, accession, _) ->
            filed >= e.launched
            && filed <= x.header.filed
            && List.exists
                 (fun (r : I.row) ->
                    r.accession = accession && I.kind r.form = Some Tender_original)
                 issuer.rows)
         !unread
  in
  let amend events x =
    match link events x with
    | [ e ] when not (hidden_since e x) -> replace events (fold_in (take_amendment e x) x)
    | _ ->
      orphans := (issuer.cik, x.header.filed, x.header.accession) :: !orphans;
      events
  in
  let step (events, pending, lone) (usable, accession, what) =
    let fresh, stale =
      List.partition
        (fun (d, _) -> Clock.days_between d (Clock.date_of usable) <= 120)
        pending
    in
    let lone = lone + List.length stale in
    match what with
    | `Announced filed -> events, fresh @ [ filed, usable ], lone
    | `Offer x when x.kind = Tender_amendment -> amend events x, fresh, lone
    | `Offer x ->
      let filed_as = filed_as events x in
      let open_same =
        List.filter
          (fun (e : event) ->
             (not (closed e))
             && compatible (value e C.Security) (found x.as_original C.Security)
             && Option.fold
                  ~none:false
                  ~some:(fun d -> d >= x.header.filed)
                  (expiry_date e))
          events
      in
      (match List.find_opt (fun e -> same_offer e x) open_same with
       | _ when filed_as = Closing_amendment -> amend events x, fresh, lone
       | Some e -> replace events (fold_in e x), fresh, lone
       | None ->
         let g = group ~rows:issuer.rows ~launched:x.header.filed x ~cik:issuer.cik in
         let g =
           match g with
           | Listed_fund _ when filed_as = Unclear ->
             Unresolved { reason = "may_close_an_earlier_offer"; could_be_listed = true }
           | Unresolved _ when filed_as = Unclear ->
             (* Its text gives no terms, so it says nothing on what it is. *)
             Unresolved { reason = "may_close_an_earlier_offer"; could_be_listed = true }
           | Listed_fund _ when open_same <> [] ->
             Unresolved { reason = "overlaps_open_offer"; could_be_listed = true }
           | g -> g
         in
         let e =
           { id = accession ^ ":" ^ issuer.cik
           ; cik = issuer.cik
           ; company = issuer.company
           ; launched = x.header.filed
           ; usable
           ; clock = Submission.clock x.header
           ; announced =
               (match fresh with
                | [] -> None
                | (_, u) :: _ -> Some u)
           ; group = g
           ; history = []
           ; abstentions = []
           ; folded = []
           ; deregistered = None
           }
         in
         events @ [ take_original e x ], [], lone)
  in
  let events, pending, lone = List.fold_left step ([], [], 0) filings in
  let dereg (e : event) =
    List.fold_left
      (fun m (r : I.row) ->
         if
           I.kind r.form = Some Deregistration
           && r.filed > e.launched
           && in_time (Clock.add_days r.filed 1 ^ "T00:00:00")
         then Some (Option.fold ~none:r.filed ~some:(min r.filed) m)
         else m)
      None
      issuer.rows
  in
  let events = List.map (fun (e : event) -> { e with deregistered = dereg e }) events in
  events, !orphans, lone + List.length pending, !unread
;;

let build ?until issuers read =
  let events, orphans, announced_only, unread =
    List.fold_left
      (fun (es, os, a, us) i ->
         let e, o, n, u = build_issuer until i read in
         List.rev_append e es, List.rev_append o os, a + n, List.rev_append u us)
      ([], [], 0, [])
      issuers
  in
  { events =
      List.sort
        (fun (a : event) (b : event) -> compare (a.usable, a.id) (b.usable, b.id))
        events
  ; orphans = List.sort compare orphans
  ; announced_only
  ; unread = List.sort compare unread
  }
;;

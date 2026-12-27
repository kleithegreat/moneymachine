(* Rank 3 selling rules; the contract and rule definitions are in form4_sell.mli. Parsing is Form4's. *)

open Form4

type holding =
  { h_derivative : bool
  ; h_security : string
  ; h_shares : float option
  ; h_ownership : ownership
  }

type sfiling =
  { f : filing
  ; holdings : holding list
  }

(* Small text helpers. Form4 keeps its own private, so the few needed here are restated. *)

let num s =
  let b = Buffer.create (String.length s) in
  String.iter
    (function
      | ',' | '$' | ' ' | '\n' | '\r' | '\t' -> ()
      | c -> Buffer.add_char b c)
    s;
  match Buffer.contents b with
  | "" -> None
  | t -> Float.of_string_opt t
;;

let decode s =
  List.fold_left
    (fun s (e, r) -> Re.replace_string (Re.compile (Re.str e)) ~by:r s)
    s
    [ "&lt;", "<"; "&gt;", ">"; "&quot;", "\""; "&apos;", "'"; "&amp;", "&" ]
;;

(* The bodies between <tag> and </tag>, in order; holding rows do not nest. *)
let blocks tag s =
  let opn = Re.compile (Re.str ("<" ^ tag ^ ">"))
  and cls = Re.compile (Re.str ("</" ^ tag ^ ">")) in
  List.filter_map
    (fun g ->
       let a = Re.Group.stop g 0 in
       match Re.exec_opt ~pos:a cls s with
       | Some h -> Some (String.sub s a (Re.Group.start h 0 - a))
       | None -> None)
    (Re.all opn s)
;;

let field tag s =
  let re = Re.Perl.compile_pat ("<" ^ tag ^ ">\\s*(<value>\\s*)?([^<]*)") in
  match Re.exec_opt re s with
  | Some g -> String.trim (decode (Re.Group.get g 2))
  | None -> ""
;;

let holdings_of_submission s =
  let row derivative b =
    let ownership =
      match field "directOrIndirectOwnership" b with
      | "I" -> Indirect (field "natureOfOwnership" b)
      | _ -> Direct
    in
    let owned = num (field "sharesOwnedFollowingTransaction" b) in
    { h_derivative = derivative
    ; h_security = field "securityTitle" b
    ; h_shares =
        (if derivative
         then (
           match num (field "underlyingSecurityShares" b) with
           | Some u -> Some u
           | None -> owned)
         else owned)
    ; h_ownership = ownership
    }
  in
  List.map (row false) (blocks "nonDerivativeHolding" s)
  @ List.map (row true) (blocks "derivativeHolding" s)
;;

let load s = { f = parse_submission s; holdings = holdings_of_submission s }

type bundle =
  { b_issuer : string
  ; b_name : string
  ; b_ticker : string
  ; b_filings : sfiling list
  }

let embargo_start = "20261101000000"

let guard ~first ~last sf =
  let f = sf.f in
  let fail why = failwith (Printf.sprintf "Form4_sell.guard: %s %s" f.accession why) in
  if f.form_type <> "4" && f.form_type <> "4/A" then fail ("form " ^ f.form_type);
  if f.filed < first || f.filed > last then fail ("filed " ^ f.filed);
  if String.length f.accepted <> 14 then fail ("acceptance " ^ f.accepted);
  if f.accepted >= embargo_start then fail ("accepted " ^ f.accepted)
;;

let is_sale t = (not t.derivative) && t.code = "S"
let order_key sf = sf.f.accepted, sf.f.accession

let ordered sfs =
  List.sort_uniq (fun a b -> compare a.f.accession b.f.accession) sfs
  |> List.sort (fun a b -> compare (order_key a) (order_key b))
;;

let frame ~first ~last sfs =
  List.iter (guard ~first ~last) sfs;
  List.fold_left
    (fun acc sf ->
       if List.exists is_sale sf.f.txns && not (List.mem_assoc sf.f.issuer_cik acc)
       then (sf.f.issuer_cik, sf.f.accepted) :: acc
       else acc)
    []
    (ordered sfs)
  |> List.rev
;;

let sample ~n ~first ~last sfs =
  let all = ordered sfs in
  frame ~first ~last all
  |> List.filteri (fun i _ -> i < n)
  |> List.map (fun (cik, _) ->
    let fs = List.filter (fun sf -> sf.f.issuer_cik = cik) all in
    let f0 = (List.hd fs).f in
    { b_issuer = cik; b_name = f0.issuer_name; b_ticker = f0.ticker; b_filings = fs })
;;

(* Row classification. Every text flag reads only the footnotes the row itself references. *)

let re_any pats = Re.Perl.compile_pat ~opts:[ `Caseless ] (String.concat "|" pats)

(* "10b5-1", "10b-5-1", "10b5 1" and the en dash (three UTF-8 bytes), as in Form4. *)
let plan_pat = "10b-?5[^0-9a-z]{1,4}1"
let plan_re = re_any [ plan_pat ]
let neg_re = re_any [ "\\bnot\\b[^.]{0,80}" ^ plan_pat ]
let notes_match re t = List.exists (Re.execp re) t.footnotes
let plan_flagged f t = f.aff10b5one || notes_match plan_re t
let positive n = Re.execp plan_re n && not (Re.execp neg_re n)
let plan_pos t = List.exists positive t.footnotes

(* Remarks that name a plan positively stand in for the checkbox, as plan_dates also reads them. *)
let plan_row f t =
  plan_pos t
  || ((f.aff10b5one || positive f.remarks)
      && (not (notes_match neg_re t))
      && not (List.exists (fun u -> is_sale u && plan_pos u) f.txns))
;;

let days_of_ymd y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let mp = (m + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

let ymd s =
  if String.length s < 10
  then None
  else (
    match
      ( int_of_string_opt (String.sub s 0 4)
      , int_of_string_opt (String.sub s 5 2)
      , int_of_string_opt (String.sub s 8 2) )
    with
    | Some y, Some m, Some d when m >= 1 && m <= 12 && d >= 1 && d <= 31 ->
      Some (days_of_ymd y m d)
    | _ -> None)
;;

let days_between a b =
  match ymd a, ymd b with
  | Some x, Some y -> Some (y - x)
  | _ -> None
;;

let iso y m d =
  if y >= 2000 && y <= 2099 && m >= 1 && m <= 12 && d >= 1 && d <= 31
  then Some (Printf.sprintf "%04d-%02d-%02d" y m d)
  else None
;;

let months =
  [ "jan", 1
  ; "feb", 2
  ; "mar", 3
  ; "apr", 4
  ; "may", 5
  ; "jun", 6
  ; "jul", 7
  ; "aug", 8
  ; "sep", 9
  ; "oct", 10
  ; "nov", 11
  ; "dec", 12
  ]
;;

let date_re =
  re_any
    [ "\\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\\.?\\s+([0-9]{1,2})(st|nd|rd|th)?,?\\s+([0-9]{4})"
    ; "\\b([0-9]{1,2})/([0-9]{1,2})/([0-9]{2,4})\\b"
    ; "\\b([0-9]{4})-([0-9]{2})-([0-9]{2})\\b"
    ; "\\b([0-9]{1,2})-([0-9]{1,2})-([0-9]{4})\\b" (* MM-DD-YYYY (W16 fix: LSCC) *)
    ]
;;

let date_of_group g =
  let get i = Re.Group.get_opt g i in
  let int i = Option.bind (get i) int_of_string_opt in
  match get 1, get 5, get 8, get 11 with
  | Some mon, _, _, _ ->
    (match List.assoc_opt (String.lowercase_ascii mon) months, int 2, int 4 with
     | Some m, Some d, Some y -> iso y m d
     | _ -> None)
  | None, Some _, _, _ ->
    (match int 5, int 6, int 7 with
     | Some m, Some d, Some y -> iso (if y < 100 then 2000 + y else y) m d
     | _ -> None)
  | None, None, Some _, _ ->
    (match int 8, int 9, int 10 with
     | Some y, Some m, Some d -> iso y m d
     | _ -> None)
  | None, None, None, Some _ ->
    (match int 11, int 12, int 13 with
     | Some m, Some d, Some y -> iso y m d
     | _ -> None)
  | None, None, None, None -> None
;;

let first_date s = Option.bind (Re.exec_opt date_re s) date_of_group
let plan_kw = re_any [ "adopt"; "entered into"; "establish"; "modif"; "amend"; "dated" ]

(* A date written before the verb ("On June 10, 2026, Mr. Doe adopted a 10b5-1 Plan"; W16 fix: DXCM) counts only
   when no date follows the verb, it is the last date in the 100 characters before it, no sentence ends in between
   (a word of four or more characters followed by [.] or [;], so "Mr." does not end one), and no sale word sits
   just before the date or between it and the verb (so "sold on <date> under a plan adopted by" is not read as an
   adoption date). *)
let sale_word_re =
  re_any
    [ "\\bsold\\b"
    ; "\\bsales?\\b"
    ; "\\bpurchas"
    ; "\\btransactions?\\b"
    ; "\\beffected\\b"
    ; "\\bexecuted\\b"
    ; "\\btrades?\\b"
    ]
;;

let sentence_end_re = Re.Perl.compile_pat "^\\s*[.;]|[A-Za-z0-9]{4,}[.;](\\s|$)"

let date_before note k =
  let a = max 0 (k - 100) in
  let w = String.sub note a (k - a) in
  match List.rev (Re.all date_re w) with
  | [] -> None
  | g :: _ ->
    let between =
      String.sub w (Re.Group.stop g 0) (String.length w - Re.Group.stop g 0)
    in
    let s0 = Re.Group.start g 0 in
    let lead = String.sub w (max 0 (s0 - 40)) (s0 - max 0 (s0 - 40)) in
    if
      Re.execp sentence_end_re between
      || Re.execp sale_word_re between
      || Re.execp sale_word_re lead
    then None
    else date_of_group g
;;

let dates_in note =
  List.filter_map
    (fun g ->
       let a = Re.Group.stop g 0 in
       match first_date (String.sub note a (min 100 (String.length note - a))) with
       | Some d -> Some d
       | None -> date_before note (Re.Group.start g 0))
    (Re.all plan_kw note)
;;

let plan_dates f t =
  let notes =
    match List.filter positive t.footnotes with
    | [] -> List.filter positive f.all_footnotes
    | ns -> ns
  in
  let day = if String.length t.date >= 10 then String.sub t.date 0 10 else t.date in
  let keep ds = List.filter (fun d -> d <= day) ds |> List.sort_uniq compare in
  (* Remarks are the last resort: they are filing-wide, so they speak only when no footnote dates the plan
     (W16 fix: BNTX). *)
  match keep (List.concat_map dates_in notes) with
  | [] when positive f.remarks -> keep (dates_in f.remarks)
  | ds -> ds
;;

let fresh_plan_days = 180

let cover_re =
  re_any
    [ "sell[- ]to[- ]cover"
    ; "sold to cover"
    ; "(satisfy|cover|pay|fund|meet)[^.]{0,60}(tax|withholding)"
    ; "tax withholding"
    ; "withholding obligation"
    ; "non-?discretionary"
    ; "automatic sale"
    ; "mandatory sale"
    ]
;;

let forced_re =
  re_any
    [ "margin call"
    ; "forced sale"
    ; "foreclos"
    ; "pledgee"
    ; "lender (sold|exercised|foreclosed)"
    ; "sold by (the |a )?(lender|pledgee|broker)"
    ; "involuntar"
    ; "court order"
    ; "domestic relations"
    ; "divorce"
    ; "\\bestate of\\b"
    ; "\\bdeceased\\b"
    ; "death of"
    ; "\\bexecut(or|rix)\\b"
    ; "bankruptcy"
      (* A gift only when the text says the shares came by gift; a bare "gift" also names trusts ("JRH Gift
         Trust" in a holdings footnote; W16 fix: SPT). *)
    ; "\\bdonee\\b"
    ; "\\b(as|by) (a )?(bona fide )?gift\\b"
    ; "\\bgifted\\b"
    ]
;;

let is_sell_to_cover t = notes_match cover_re t
let is_forced t = notes_match forced_re t

(* An acquisition by vesting or settlement (not a grant of unvested stock). *)
let vest_re =
  re_any [ "upon (the )?vesting"; "vesting of"; "settle"; "\\bvested\\b"; "\\bearned\\b" ]
;;

let alert_dollars = 500_000.
let alert_frac = 0.20
let alert_unit_dollars = 100_000.

let alert total units =
  total >= alert_dollars
  || List.exists (fun (d, fr) -> d >= alert_unit_dollars && fr >= alert_frac) units
;;

type leg_kind =
  | Disc_open
  | Disc_fresh_plan of int
  | Mech_plan of int option
  | Mech_cover
  | Mech_forced
  | Mech_exercise
  | Duplicate

type leg =
  { l_accession : string
  ; l_group : string
  ; l_owner : string
  ; l_date : string
  ; l_shares : float
  ; l_dollars : float
  ; l_kind : leg_kind
  }

type label =
  | Signal
  | Mechanical
  | Below_threshold

type verdict =
  { v_issuer : string
  ; v_name : string
  ; v_ticker : string
  ; v_accessions : string list
  ; n_dollars : float
  ; n_frac : float
  ; n_alert : bool
  ; k_dollars : float
  ; k_frac : float
  ; k_alert : bool
  ; v2_dollars : float
  ; v2_frac : float
  ; v2_alert : bool
  ; s_dollars : float
  ; s_frac : float
  ; s_alert : bool
  ; label : label
  ; persons : int
  ; groups : int
  ; legs : leg list
  }

let shares t = Option.value t.shares ~default:0.

let lead f =
  match f.owners with
  | o :: _ -> o.cik
  | [] -> "acc:" ^ f.accession
;;

let add tbl k v =
  Hashtbl.replace tbl k (v +. Option.value (Hashtbl.find_opt tbl k) ~default:0.)
;;

let own_key who = function
  | Direct -> "D:" ^ who
  | Indirect n -> "I:" ^ String.lowercase_ascii (String.trim n)
;;

let frac sold post = if sold <= 0. then 0. else sold /. (sold +. post)

(* Per-person sizing shared by both baselines: (person, shares sold, dollars, row) rows in acceptance order give
   each person's dollars and shares / (shares + post-transaction shares on the lines sold from). *)
let per_person rows =
  let sold = Hashtbl.create 8
  and dollars = Hashtbl.create 8
  and post = Hashtbl.create 8 in
  List.iter
    (fun (who, sh, d, t) ->
       add sold who sh;
       add dollars who d;
       let lines = Option.value (Hashtbl.find_opt post who) ~default:[] in
       let k = own_key who t.ownership in
       let v = Option.value t.owned_after ~default:0. in
       Hashtbl.replace post who ((k, v) :: List.remove_assoc k lines))
    rows;
  let total = List.fold_left (fun acc (_, _, d, _) -> acc +. d) 0. rows in
  let units =
    Hashtbl.fold
      (fun who s acc ->
         let p =
           List.fold_left
             (fun a (_, v) -> a +. v)
             0.
             (Option.value (Hashtbl.find_opt post who) ~default:[])
         in
         (Hashtbl.find dollars who, frac s p) :: acc)
      sold
      []
  in
  total, List.fold_left (fun m (_, fr) -> Float.max m fr) 0. units, alert total units
;;

let sale_rows b keep =
  List.concat_map
    (fun sf ->
       List.filter_map
         (fun t -> if is_sale t && keep sf.f t then Some (sf.f, t) else None)
         sf.f.txns)
    b.b_filings
;;

(* The naive baseline: every open-market sale, as filed. *)
let naive b =
  per_person
    (List.map
       (fun (f, t) -> lead f, shares t, gross t, t)
       (sale_rows b (fun _ _ -> true)))
;;

(* The strong 20-line baseline: drop 10b5-1 rows (checkbox or footnote); within one filing and one date, sales up to
   the shares acquired by option exercise (non-derivative M) are exercise-and-sell, scaled out pro rata. *)
let strong_dropping drop b =
  let rows = sale_rows b (fun f t -> not (plan_flagged f t || drop t)) in
  let scale (f, t) =
    let same u = u.date = t.date && not u.derivative in
    let ex =
      List.fold_left
        (fun a u ->
           if same u && u.code = "M" && u.acq_disp = "A" then a +. shares u else a)
        0.
        f.txns
    in
    let sold =
      List.fold_left
        (fun a (g, u) -> if g == f && same u then a +. shares u else a)
        0.
        rows
    in
    if sold <= 0. then 1. else Float.max 0. (sold -. ex) /. sold
  in
  per_person
    (List.map
       (fun ((f, t) as r) ->
          let s = scale r in
          lead f, s *. shares t, s *. gross t, t)
       rows)
;;

let strong = strong_dropping (fun _ -> false)

(* V2 (Astra Run 2 Phase 2, lines 14-15 of its 20-line comparator): V1 minus rows whose own footnotes say
   sell-to-cover or automatic tax sale. Only transaction-linked text suppresses a sale, so remarks do not. *)
let v2 = strong_dropping is_sell_to_cover

(* Economic groups: union-find over reporting-owner CIKs, local to one bundle. *)
let make_uf () =
  let parent = Hashtbl.create 16 in
  let rec find x =
    match Hashtbl.find_opt parent x with
    | None -> x
    | Some p when p = x -> x
    | Some p ->
      let r = find p in
      Hashtbl.replace parent x r;
      r
  in
  let union a b =
    let ra = find a
    and rb = find b in
    if ra <> rb then Hashtbl.replace parent (max ra rb) (min ra rb)
  in
  find, union
;;

(* Owner-name matching, restated from Form4 (private there): an owner is named in a text when its whole name
   appears as a phrase, or all its distinctive words do; a lone distinctive word needs six letters. *)
let stop_words =
  [ "LLC"
  ; "INC"
  ; "CORP"
  ; "THE"
  ; "AND"
  ; "TRUST"
  ; "FUND"
  ; "CAPITAL"
  ; "PARTNERS"
  ; "HOLDINGS"
  ; "MANAGEMENT"
  ; "GROUP"
  ; "LTD"
  ; "COMPANY"
  ; "FAMILY"
  ; "FOUNDATION"
  ; "INVESTMENTS"
  ; "INVESTMENT"
  ; "ADVISORS"
  ; "LIMITED"
  ; "PARTNERSHIP"
  ; "REVOCABLE"
  ; "IRREVOCABLE"
  ; "JR"
  ; "SR"
  ; "III"
  ; "MASTER"
  ; "OFFSHORE"
  ; "GLOBAL"
  ; "FBO"
  ; "IRA"
  ]
;;

let words s =
  String.map
    (fun c ->
       match Char.uppercase_ascii c with
       | ('A' .. 'Z' | '0' .. '9') as c -> c
       | _ -> ' ')
    s
  |> String.split_on_char ' '
  |> List.filter (( <> ) "")
;;

let contains s sub =
  let n = String.length sub in
  let rec go i = i + n <= String.length s && (String.sub s i n = sub || go (i + 1)) in
  go 0
;;

let names_in owner_name text_words =
  let name = words owner_name in
  let phrase ws = " " ^ String.concat " " ws ^ " " in
  (List.length name >= 2 && contains (phrase text_words) (phrase name))
  ||
  match
    List.filter (fun w -> String.length w >= 3 && not (List.mem w stop_words)) name
  with
  | [] -> false
  | [ w ] when String.length w < 6 -> false
  | ws -> List.for_all (fun w -> List.mem w text_words) ws
;;

let groups_of b =
  let find, union = make_uf () in
  let fs = List.map (fun sf -> sf.f) b.b_filings in
  List.iter (fun f -> List.iter (fun o -> union (lead f) o.cik) f.owners) fs;
  let all_owners = List.concat_map (fun f -> f.owners) fs in
  List.iter
    (fun f ->
       let natures =
         List.filter_map
           (fun t ->
              match t.ownership with
              | Indirect n -> Some n
              | Direct -> None)
           f.txns
       in
       let ws = words (String.concat " " (natures @ f.all_footnotes)) in
       List.iter (fun o -> if names_in o.name ws then union (lead f) o.cik) all_owners)
    fs;
  fun f -> find (lead f)
;;

let exercise_codes = [ "M"; "X"; "C" ]

(* A net exercise or settlement whose footnote states the shares actually issued ("exercised 22,396 options on a net
   basis ... resulting in the issuance of 3,877 shares"; W16 fix: ZIM) can fund at most those shares. *)
let net_re =
  re_any
    [ "\\bnet (basis|exercise|settle|share settle)"
    ; "withheld to (cover|pay|satisfy)[^.]{0,40}exercise price"
    ]
;;

let issued_re =
  re_any
    [ "(issuance of|resulting in|received|issued)\\s+(an aggregate \
       of\\s+)?([0-9][0-9,]*)\\s+(net\\s+)?([a-z]+\\s+)?shares"
    ]
;;

let net_issued t =
  List.find_map
    (fun n ->
       if Re.execp net_re n
       then Option.bind (Re.exec_opt issued_re n) (fun g -> num (Re.Group.get g 3))
       else None)
    t.footnotes
;;

let capped t base =
  match net_issued t with
  | Some n -> Float.min n base
  | None -> base
;;

(* Shares a filing acquired by exercise, conversion or vesting settlement, by date. Non-derivative rows when the
   filing has them; otherwise the derivative rows' underlying shares (one exercise appears in both tables). *)
let acquisitions f =
  let nd =
    List.filter_map
      (fun t ->
         if
           (not t.derivative)
           && t.acq_disp = "A"
           && (List.mem t.code exercise_codes || (t.code = "A" && notes_match vest_re t))
         then Some (t.date, capped t (shares t))
         else None)
      f.txns
  in
  if nd <> []
  then nd
  else
    List.filter_map
      (fun t ->
         if t.derivative && List.mem t.code exercise_codes
         then
           Some (t.date, capped t (Option.value t.underlying_shares ~default:(shares t)))
         else None)
      f.txns
;;

let dup_key t =
  Printf.sprintf "%s|%.4f|%.4f" t.date (shares t) (Option.value t.price ~default:0.)
;;

(* Total exposure of a group after the bundle: the last reported position on every line (holdings, then
   transaction rows, in acceptance order), derivative lines in underlying shares. *)
let exposure group b g =
  let pos = Hashtbl.create 16 in
  List.iter
    (fun sf ->
       let f = sf.f in
       if group f = g
       then (
         let who = lead f in
         List.iter
           (fun h ->
              match h.h_shares with
              | Some v ->
                Hashtbl.replace
                  pos
                  ( h.h_derivative
                  , String.lowercase_ascii h.h_security
                  , own_key who h.h_ownership )
                  v
              | None -> ())
           sf.holdings;
         List.iter
           (fun t ->
              match t.owned_after with
              | Some v ->
                let ratio =
                  match t.underlying_shares, t.shares with
                  | Some u, Some s when t.derivative && u > 0. && s > 0. -> u /. s
                  | _ -> 1.
                in
                Hashtbl.replace
                  pos
                  ( t.derivative
                  , String.lowercase_ascii t.security
                  , own_key who t.ownership )
                  (v *. ratio)
              | None -> ())
           f.txns))
    b.b_filings;
  Hashtbl.fold (fun _ v a -> a +. v) pos 0.
;;

let judge b =
  let n_dollars, n_frac, n_alert = naive b in
  let k_dollars, k_frac, k_alert = strong b in
  let v2_dollars, v2_frac, v2_alert = v2 b in
  let group = groups_of b in
  (* 1. Duplicates: one sale (date, shares, price) reported again by a filer of the same group. *)
  let seen = Hashtbl.create 16 in
  let rows = sale_rows b (fun _ _ -> true) in
  let leg f t kind sh =
    let whole = shares t in
    let d = if whole > 0. then gross t *. sh /. whole else 0. in
    { l_accession = f.accession
    ; l_group = group f
    ; l_owner = lead f
    ; l_date = t.date
    ; l_shares = sh
    ; l_dollars = d
    ; l_kind = kind
    }
  in
  let dups, rest =
    List.partition_map
      (fun (f, t) ->
         let k = group f, dup_key t in
         match Hashtbl.find_opt seen k with
         | Some acc when acc <> f.accession -> Either.Left (leg f t Duplicate (shares t))
         | _ ->
           Hashtbl.replace seen k f.accession;
           Either.Right (f, t))
      rows
  in
  (* 2. Text and plan legs; what remains is a candidate for exercise matching. *)
  let fixed, candidates =
    List.partition_map
      (fun (f, t) ->
         let mk k = Either.Left (leg f t k (shares t)) in
         if is_forced t
         then mk Mech_forced
         else if is_sell_to_cover t
         then mk Mech_cover
         else if plan_row f t
         then (
           let age =
             match List.rev (plan_dates f t) with
             | d :: _ -> days_between d t.date
             | [] -> None
           in
           match age with
           | Some a when a < fresh_plan_days -> mk (Disc_fresh_plan a)
           | _ -> mk (Mech_plan age))
         else Either.Right (f, t))
      rest
  in
  (* 3. Same-group exercise, conversion or vesting acquisitions within five days absorb open-market sales. *)
  let budget =
    List.concat_map
      (fun sf -> List.map (fun (d, s) -> group sf.f, d, ref s) (acquisitions sf.f))
      b.b_filings
  in
  let matched =
    List.concat_map
      (fun (f, t) ->
         let want = ref (shares t) in
         List.iter
           (fun (g, d, left) ->
              match days_between d t.date with
              | Some gap when g = group f && abs gap <= 5 && !want > 0. ->
                let take = Float.min !left !want in
                left := !left -. take;
                want := !want -. take
              | _ -> ())
           budget;
         let ex = shares t -. !want in
         (if ex > 0. then [ leg f t Mech_exercise ex ] else [])
         @ if !want > 0. || shares t = 0. then [ leg f t Disc_open !want ] else [])
      candidates
  in
  let legs = dups @ fixed @ matched in
  let disc l =
    match l.l_kind with
    | Disc_open | Disc_fresh_plan _ -> true
    | _ -> false
  in
  let gd = Hashtbl.create 8
  and gs = Hashtbl.create 8 in
  List.iter
    (fun l ->
       if disc l
       then (
         add gd l.l_group l.l_dollars;
         add gs l.l_group l.l_shares))
    legs;
  let units =
    Hashtbl.fold
      (fun g d acc ->
         let s = Hashtbl.find gs g in
         (d, frac s (exposure group b g)) :: acc)
      gd
      []
  in
  let s_dollars = List.fold_left (fun a (d, _) -> a +. d) 0. units in
  let s_alert = alert s_dollars units in
  let mech =
    List.fold_left
      (fun a l ->
         match l.l_kind with
         | Mech_plan _ | Mech_cover | Mech_forced | Mech_exercise -> a +. l.l_dollars
         | _ -> a)
      0.
      legs
  in
  let persons =
    List.concat_map
      (fun sf ->
         if List.exists is_sale sf.f.txns
         then List.map (fun o -> o.cik) sf.f.owners
         else [])
      b.b_filings
    |> List.sort_uniq compare
    |> List.length
  in
  { v_issuer = b.b_issuer
  ; v_name = b.b_name
  ; v_ticker = b.b_ticker
  ; v_accessions = List.map (fun sf -> sf.f.accession) b.b_filings
  ; n_dollars
  ; n_frac
  ; n_alert
  ; k_dollars
  ; k_frac
  ; k_alert
  ; v2_dollars
  ; v2_frac
  ; v2_alert
  ; s_dollars
  ; s_frac = List.fold_left (fun m (_, fr) -> Float.max m fr) 0. units
  ; s_alert
  ; label =
      (if s_alert
       then Signal
       else if n_dollars > 0. && mech >= 0.5 *. n_dollars
       then Mechanical
       else Below_threshold)
  ; persons
  ; groups = Hashtbl.length gd
  ; legs
  }
;;

let same_kind a b =
  match a, b with
  | Disc_fresh_plan _, Disc_fresh_plan _ | Mech_plan _, Mech_plan _ -> true
  | a, b -> a = b
;;

let kind_dollars v k =
  List.fold_left
    (fun a l -> if same_kind l.l_kind k then a +. l.l_dollars else a)
    0.
    v.legs
;;

let switch_naive v = v.n_alert <> v.s_alert
let switch_strong v = v.k_alert <> v.s_alert
let switch_v2 v = v.v2_alert <> v.s_alert
let veto_naive v = v.n_alert && not v.s_alert
let veto_strong v = v.k_alert && not v.s_alert
let veto_v2 v = v.v2_alert && not v.s_alert
let first_trade_days = 91, 96

let first_trade_fresh v =
  let lo, hi = first_trade_days in
  List.exists
    (fun l ->
       match l.l_kind with
       | Disc_fresh_plan a -> a >= lo && a <= hi
       | _ -> false)
    v.legs
;;

let string_of_label = function
  | Signal -> "SIGNAL"
  | Mechanical -> "MECHANICAL"
  | Below_threshold -> "BELOW"
;;

let string_of_kind = function
  | Disc_open -> "disc"
  | Disc_fresh_plan a -> Printf.sprintf "disc-fresh-plan(%dd)" a
  | Mech_plan (Some a) -> Printf.sprintf "mech-plan(%dd)" a
  | Mech_plan None -> "mech-plan(undated)"
  | Mech_cover -> "mech-cover"
  | Mech_forced -> "mech-forced"
  | Mech_exercise -> "mech-exercise"
  | Duplicate -> "duplicate"
;;

let reasons v =
  let money label k =
    let x = kind_dollars v k in
    if x > 0. then [ Printf.sprintf "%s $%.0f" label x ] else []
  in
  money "duplicate" Duplicate
  @ money "sell-to-cover" Mech_cover
  @ money "forced" Mech_forced
  @ money "exercise-linked" Mech_exercise
  @ money "seasoned/undated plan" (Mech_plan None)
  @ money "fresh plan (kept)" (Disc_fresh_plan 0)
;;

let render_tsv vs =
  let yn b = if b then "alert" else "-" in
  let row v =
    String.concat
      "\t"
      [ v.v_issuer
      ; v.v_ticker
      ; v.v_name
      ; Printf.sprintf "%.0f" v.n_dollars
      ; Printf.sprintf "%.3f" v.n_frac
      ; yn v.n_alert
      ; Printf.sprintf "%.0f" v.k_dollars
      ; Printf.sprintf "%.3f" v.k_frac
      ; yn v.k_alert
      ; Printf.sprintf "%.0f" v.v2_dollars
      ; Printf.sprintf "%.3f" v.v2_frac
      ; yn v.v2_alert
      ; Printf.sprintf "%.0f" v.s_dollars
      ; Printf.sprintf "%.3f" v.s_frac
      ; yn v.s_alert
      ; string_of_label v.label
      ; (if switch_naive v then "SW" else "")
      ; (if switch_strong v then "SW" else "")
      ; (if switch_v2 v then "SW" else "")
      ; String.concat "; " (reasons v)
      ; String.concat "," v.v_accessions
      ]
  in
  String.concat
    "\n"
    ("issuer_cik\tticker\tissuer\tn_dollars\tn_frac\tnaive\tk_dollars\tk_frac\tstrong\tv2_dollars\tv2_frac\tv2\ts_dollars\ts_frac\tstructural\tlabel\tsw_naive\tsw_strong\tsw_v2\treasons\taccessions"
     :: List.map row vs)
  ^ "\n"
;;

let render_detail b v =
  let buf = Buffer.create 4096 in
  let p fmt = Printf.bprintf buf fmt in
  let opt = function
    | Some x -> Printf.sprintf "%.4g" x
    | None -> "-"
  in
  let own = function
    | Direct -> "D"
    | Indirect n -> "I(" ^ n ^ ")"
  in
  p "== %s %s (%s)\n" v.v_issuer v.v_ticker v.v_name;
  p
    "naive $%.0f frac %.3f %b | strong $%.0f frac %.3f %b | v2 $%.0f frac %.3f %b | \
     structural $%.0f frac %.3f %b %s\n"
    v.n_dollars
    v.n_frac
    v.n_alert
    v.k_dollars
    v.k_frac
    v.k_alert
    v.v2_dollars
    v.v2_frac
    v.v2_alert
    v.s_dollars
    v.s_frac
    v.s_alert
    (string_of_label v.label);
  List.iter
    (fun sf ->
       let f = sf.f in
       p
         "-- %s form %s filed %s accepted %s checkbox %b\n"
         f.accession
         f.form_type
         f.filed
         f.accepted
         f.aff10b5one;
       List.iter
         (fun o ->
            p
              "   owner %s %s%s%s%s%s %s\n"
              o.cik
              o.name
              (if o.director then " dir" else "")
              (if o.officer then " off" else "")
              (if o.ten_pct then " 10%" else "")
              (if o.other then " other" else "")
              o.title)
         f.owners;
       List.iter
         (fun t ->
            p
              "   %s %s %s %s sh %s px %s %s after %s %s%s\n"
              (if t.derivative then "DER" else "ND ")
              t.code
              t.date
              t.security
              (opt t.shares)
              (opt t.price)
              t.acq_disp
              (opt t.owned_after)
              (own t.ownership)
              (if t.derivative then " und " ^ opt t.underlying_shares else "");
            List.iter (fun n -> p "      fn: %s\n" n) t.footnotes)
         f.txns;
       List.iter
         (fun h ->
            p
              "   HOLD %s %s %s %s\n"
              (if h.h_derivative then "DER" else "ND ")
              h.h_security
              (opt h.h_shares)
              (own h.h_ownership))
         sf.holdings;
       if f.remarks <> "" then p "   remarks: %s\n" f.remarks)
    b.b_filings;
  List.iter
    (fun l ->
       p
         "   LEG %s grp %s %s %s sh %.0f $%.0f %s\n"
         l.l_accession
         l.l_group
         l.l_owner
         l.l_date
         l.l_shares
         l.l_dollars
         (string_of_kind l.l_kind))
    v.legs;
  Buffer.contents buf
;;

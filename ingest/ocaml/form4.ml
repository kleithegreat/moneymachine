(* Form 4 parser and Rank 5 rules; the contract and rule definitions are in form4.mli. *)

type owner =
  { cik : string
  ; name : string
  ; director : bool
  ; officer : bool
  ; ten_pct : bool
  ; other : bool
  ; title : string
  }

type ownership =
  | Direct
  | Indirect of string

type txn =
  { derivative : bool
  ; security : string
  ; date : string
  ; code : string
  ; equity_swap : bool
  ; shares : float option
  ; price : float option
  ; acq_disp : string
  ; owned_after : float option
  ; ownership : ownership
  ; underlying_shares : float option
  ; footnotes : string list
  }

type filing =
  { accession : string
  ; form_type : string
  ; filed : string
  ; accepted : string
  ; period : string
  ; issuer_cik : string
  ; issuer_name : string
  ; ticker : string
  ; aff10b5one : bool
  ; owners : owner list
  ; txns : txn list
  ; all_footnotes : string list
  ; remarks : string
  }

(* A minimal element tree: Form 4 documents are small, so a whole-document tree keeps the queries simple. *)
type xml =
  | E of string * (string * string) list * xml list
  | D of string

let tree_of_string ?enc s =
  let entity = function
    | "nbsp" -> Some " "
    | _ -> Some ""
  in
  let i = Xmlm.make_input ?enc ~strip:true ~entity (`String (0, s)) in
  let rec element name attrs acc =
    match Xmlm.input i with
    | `El_start ((_, n), a) ->
      let child = element n (List.map (fun ((_, k), v) -> k, v) a) [] in
      element name attrs (child :: acc)
    | `Data d -> element name attrs (D d :: acc)
    | `El_end -> E (name, attrs, List.rev acc)
    | `Dtd _ -> element name attrs acc
  in
  let rec root () =
    match Xmlm.input i with
    | `Dtd _ | `Data _ | `El_end -> root ()
    | `El_start ((_, n), a) -> element n (List.map (fun ((_, k), v) -> k, v) a) []
  in
  root ()
;;

(* EDGAR documents sometimes declare encodings Xmlm does not know (e.g. windows-1252); Latin-1 reads them. *)
let tree_of_string s =
  try tree_of_string s with
  | Xmlm.Error _ -> tree_of_string ~enc:(Some `ISO_8859_1) s
;;

let kids name = function
  | E (_, _, cs) ->
    List.filter
      (function
        | E (n, _, _) -> n = name
        | D _ -> false)
      cs
  | D _ -> []
;;

let kid name x =
  match kids name x with
  | c :: _ -> Some c
  | [] -> None
;;

let rec text = function
  | D d -> d
  | E (_, _, cs) -> String.concat "" (List.map text cs)
;;

let trim_text x = String.trim (text x)

let rec path names x =
  match names with
  | [] -> Some x
  | n :: rest -> Option.bind (kid n x) (path rest)
;;

let str names x =
  match path names x with
  | Some e -> trim_text e
  | None -> ""
;;

(* Form 4 wraps most leaves as <field><value>v</value><footnoteId/></field>. *)
let value names x =
  match path names x with
  | None -> ""
  | Some e ->
    (match kid "value" e with
     | Some v -> trim_text v
     | None -> trim_text e)
;;

let flag s =
  match String.lowercase_ascii (String.trim s) with
  | "1" | "true" | "y" | "yes" -> true
  | _ -> false
;;

let num s =
  let b = Buffer.create (String.length s) in
  String.iter
    (fun c ->
       match c with
       | ',' | '$' | ' ' -> ()
       | c -> Buffer.add_char b c)
    s;
  match Buffer.contents b with
  | "" -> None
  | t -> Float.of_string_opt t
;;

let strip_zeros s =
  let n = String.length s in
  let rec go i = if i < n - 1 && s.[i] = '0' then go (i + 1) else i in
  if n = 0 then s else String.sub s (go 0) (n - go 0)
;;

let rec footnote_ids = function
  | D _ -> []
  | E ("footnoteId", attrs, _) ->
    (match List.assoc_opt "id" attrs with
     | Some id -> [ id ]
     | None -> [])
  | E (_, _, cs) -> List.concat_map footnote_ids cs
;;

let parse_owner o =
  let r k = flag (str [ "reportingOwnerRelationship"; k ] o) in
  let officer_title = str [ "reportingOwnerRelationship"; "officerTitle" ] o in
  let other_text = str [ "reportingOwnerRelationship"; "otherText" ] o in
  { cik = strip_zeros (str [ "reportingOwnerId"; "rptOwnerCik" ] o)
  ; name = str [ "reportingOwnerId"; "rptOwnerName" ] o
  ; director = r "isDirector"
  ; officer = r "isOfficer"
  ; ten_pct = r "isTenPercentOwner"
  ; other = r "isOther"
  ; title = (if officer_title <> "" then officer_title else other_text)
  }
;;

let parse_txn notes ~derivative t =
  let ids = List.sort_uniq compare (footnote_ids t) in
  let ownership =
    match value [ "ownershipNature"; "directOrIndirectOwnership" ] t with
    | "I" -> Indirect (value [ "ownershipNature"; "natureOfOwnership" ] t)
    | _ -> Direct
  in
  { derivative
  ; security = value [ "securityTitle" ] t
  ; date = value [ "transactionDate" ] t
  ; code = str [ "transactionCoding"; "transactionCode" ] t
  ; equity_swap = flag (str [ "transactionCoding"; "equitySwapInvolved" ] t)
  ; shares = num (value [ "transactionAmounts"; "transactionShares" ] t)
  ; price = num (value [ "transactionAmounts"; "transactionPricePerShare" ] t)
  ; acq_disp = value [ "transactionAmounts"; "transactionAcquiredDisposedCode" ] t
  ; owned_after =
      num (value [ "postTransactionAmounts"; "sharesOwnedFollowingTransaction" ] t)
  ; ownership
  ; underlying_shares = num (value [ "underlyingSecurity"; "underlyingSecurityShares" ] t)
  ; footnotes = List.filter_map (fun id -> List.assoc_opt id notes) ids
  }
;;

let parse_xml ?(accession = "") ?form_type ?(filed = "") ?(accepted = "") s =
  let doc = tree_of_string s in
  (match doc with
   | E ("ownershipDocument", _, _) -> ()
   | _ -> failwith "Form4.parse_xml: not an ownershipDocument");
  let notes =
    match kid "footnotes" doc with
    | None -> []
    | Some fs ->
      List.filter_map
        (function
          | E ("footnote", attrs, _) as f ->
            Option.map (fun id -> id, trim_text f) (List.assoc_opt "id" attrs)
          | _ -> None)
        (kids "footnote" fs)
  in
  let table name row derivative =
    match kid name doc with
    | None -> []
    | Some t -> List.map (parse_txn notes ~derivative) (kids row t)
  in
  { accession
  ; form_type =
      (match form_type with
       | Some f -> f
       | None -> str [ "documentType" ] doc)
  ; filed
  ; accepted
  ; period = str [ "periodOfReport" ] doc
  ; issuer_cik = strip_zeros (str [ "issuer"; "issuerCik" ] doc)
  ; issuer_name = str [ "issuer"; "issuerName" ] doc
  ; ticker = str [ "issuer"; "issuerTradingSymbol" ] doc
  ; aff10b5one = flag (str [ "aff10b5One" ] doc)
  ; owners = List.map parse_owner (kids "reportingOwner" doc)
  ; txns =
      table "nonDerivativeTable" "nonDerivativeTransaction" false
      @ table "derivativeTable" "derivativeTransaction" true
  ; all_footnotes = List.map snd notes
  ; remarks = str [ "remarks" ] doc
  }
;;

let header_field key s =
  let re = Re.Perl.compile_pat (key ^ "[ \\t]*([^\\s<]+)") in
  match Re.exec_opt re s with
  | Some g -> Re.Group.get g 1
  | None -> ""
;;

let find_from s sub start =
  let n = String.length sub in
  let rec go i =
    if i + n > String.length s
    then None
    else if String.sub s i n = sub
    then Some i
    else go (i + 1)
  in
  go start
;;

let parse_submission s =
  let xml =
    match find_from s "<XML>" 0 with
    | None -> failwith "Form4.parse_submission: no <XML> document"
    | Some a ->
      let a = a + 5 in
      (match find_from s "</XML>" a with
       | None -> failwith "Form4.parse_submission: unterminated <XML>"
       | Some b -> String.trim (String.sub s a (b - a)))
  in
  parse_xml
    ~accession:(header_field "ACCESSION NUMBER:" s)
    ~form_type:(header_field "CONFORMED SUBMISSION TYPE:" s)
    ~filed:(header_field "FILED AS OF DATE:" s)
    ~accepted:(header_field "<ACCEPTANCE-DATETIME>" s)
    xml
;;

type idx_row =
  { form : string
  ; company : string
  ; row_cik : string
  ; date_filed : string
  ; file : string
  }

let all_digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s

(* Rows are fixed-width but form types contain single spaces ("SC 13D"): take the last three fields from the right,
   then split form from company at the first run of two or more spaces. *)
let parse_form_idx body =
  let two_spaces = Re.Perl.compile_pat "\\s{2,}" in
  List.filter_map
    (fun line ->
       let toks =
         String.split_on_char ' ' (String.trim line) |> List.filter (( <> ) "")
       in
       match List.rev toks with
       | file :: date :: cik :: _
         when String.length file > 11
              && String.sub file 0 11 = "edgar/data/"
              && String.length date = 8
              && all_digits date
              && all_digits cik ->
         let line = String.trim line in
         let cut =
           Re.exec_opt (Re.Perl.compile_pat ("\\s+" ^ cik ^ "\\s+" ^ date)) line
         in
         let head =
           match cut with
           | Some g -> String.trim (String.sub line 0 (Re.Group.start g 0))
           | None -> ""
         in
         (match Re.exec_opt two_spaces head with
          | Some g ->
            Some
              { form = String.sub head 0 (Re.Group.start g 0)
              ; company =
                  (let stop = Re.Group.stop g 0 in
                   String.trim (String.sub head stop (String.length head - stop)))
              ; row_cik = cik
              ; date_filed = date
              ; file
              }
          | None -> None)
       | _ -> None)
    (String.split_on_char '\n' body)
;;

let accession_of_file f = Filename.remove_extension (Filename.basename f)

(* Classification. Each rule reads only the footnotes the row itself references. *)

let re_any pats = Re.Perl.compile_pat ~opts:[ `Caseless ] (String.concat "|" pats)

let plan_re =
  re_any
    [ (* "10b5-1", "10b-5-1", "10b5 1" and the en dash (three UTF-8 bytes) *)
      "10b-?5[^0-9a-z]{1,4}1"
    ; "dividend reinvestment"
    ; "employee stock purchase"
    ; "\\bespp\\b"
    ; "401\\s*\\(k\\)"
    ]
;;

let offering_re =
  re_any
    [ "offering"
    ; "private placement"
    ; "registered direct"
    ; "underwrit"
    ; "subscription agreement"
    ; "securities purchase agreement"
    ; "stock purchase agreement"
    ; "purchase agreement with the (issuer|company)"
    ; "directly from the (issuer|company)"
    ; "from the (issuer|company) (in|pursuant)"
    ; "\\bPIPE\\b"
    ]
;;

let financed_re =
  re_any
    [ "\\bloans?\\b"
    ; "\\bmargin\\b"
    ; "financed"
    ; "financing"
    ; "borrow"
    ; "promissory note"
    ]
;;

let notes_match re t = List.exists (Re.execp re) t.footnotes
let is_plan f t = f.aff10b5one || notes_match plan_re t
let is_offering t = notes_match offering_re t
let is_financed t = notes_match financed_re t
let put_re = re_any [ "\\bputs?\\b" ]
let call_re = re_any [ "\\bcalls?\\b" ]

let is_hedge t =
  t.equity_swap
  || (t.derivative && t.code = "K")
  || (t.derivative && t.acq_disp = "A" && Re.execp put_re t.security)
  || (t.derivative && t.acq_disp = "D" && Re.execp call_re t.security)
;;

let gross t =
  match t.shares, t.price with
  | Some s, Some p -> s *. p
  | _ -> 0.
;;

type packet =
  { p_issuer : string
  ; p_name : string
  ; p_ticker : string
  ; filings : filing list
  }

let is_buy t = (not t.derivative) && t.code = "P"
let is_sale t = (not t.derivative) && t.code = "S"
let order_key f = f.accepted, f.accession

let sample ~n ~frame_date filings =
  let filings =
    List.sort_uniq (fun a b -> compare a.accession b.accession) filings
    |> List.sort (fun a b -> compare (order_key a) (order_key b))
  in
  let frame =
    List.fold_left
      (fun acc f ->
         if
           f.filed = frame_date
           && List.exists is_buy f.txns
           && not (List.mem f.issuer_cik acc)
         then f.issuer_cik :: acc
         else acc)
      []
      filings
    |> List.rev
  in
  List.filteri (fun i _ -> i < n) frame
  |> List.map (fun cik ->
    let fs = List.filter (fun f -> f.issuer_cik = cik) filings in
    let f0 = List.hd fs in
    { p_issuer = cik; p_name = f0.issuer_name; p_ticker = f0.ticker; filings = fs })
;;

let entry_dollars = 100_000.
let entry_owners = 3

type verdict =
  { v_issuer : string
  ; v_name : string
  ; v_ticker : string
  ; v_accessions : string list
  ; b_dollars : float
  ; b_owners : int
  ; b_enter : bool
  ; s_dollars : float
  ; s_groups : int
  ; s_enter : bool
  ; dup_dollars : float
  ; offering_dollars : float
  ; financing_dollars : float
  ; cluster_dollars : float
  ; sale_offset_dollars : float
  ; hedge_dollars : float
  }

let enter dollars owners = dollars >= entry_dollars || owners >= entry_owners

(* The dumb baseline, kept to about 20 lines on purpose: count every non-plan open-market purchase row in every
   filing (so a fund, its GP and its manager reporting one purchase count three times) and every reporting person
   on a filing with such a row. *)
let baseline p =
  let rows =
    List.concat_map
      (fun f ->
         List.filter_map
           (fun t -> if is_buy t && not (is_plan f t) then Some (f, t) else None)
           f.txns)
      p.filings
  in
  let dollars = List.fold_left (fun acc (_, t) -> acc +. gross t) 0. rows in
  let owners =
    List.concat_map (fun (f, _) -> List.map (fun o -> o.cik) f.owners) rows
    |> List.sort_uniq compare
    |> List.length
  in
  dollars, owners, enter dollars owners
;;

(* Union-find over reporting-owner CIKs, local to one packet. *)
let make_uf () =
  let parent = Hashtbl.create 16 in
  let rec find x =
    match Hashtbl.find_opt parent x with
    | None | Some "" -> x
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

(* An owner is named in a text when its whole name appears as a phrase ("Doe Family Trust"), or when all its
   distinctive words appear ("SMITH JOHN A" in "the John Smith Revocable Trust"). A lone distinctive word must be
   at least six letters long. *)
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

let dup_key t =
  Printf.sprintf
    "%s|%.4f|%.4f"
    t.date
    (Option.value t.shares ~default:0.)
    (Option.value t.price ~default:0.)
;;

let judge p =
  let b_dollars, b_owners, b_enter = baseline p in
  let find, union = make_uf () in
  let lead f =
    match f.owners with
    | o :: _ -> o.cik
    | [] -> "acc:" ^ f.accession
  in
  (* 1. Joint filers are one economic group. *)
  List.iter (fun f -> List.iter (fun o -> union (lead f) o.cik) f.owners) p.filings;
  (* 2. A filing whose ownership text or footnotes name another reporting person links the two. *)
  let all_owners = List.concat_map (fun f -> f.owners) p.filings in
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
    p.filings;
  (* 3. The same purchase (date, shares, price) reported in two filings is one purchase; its reporters are one
     group. Rows inside a single filing stay distinct. *)
  let buys =
    List.concat_map
      (fun f -> List.filter_map (fun t -> if is_buy t then Some (f, t) else None) f.txns)
      p.filings
  in
  let seen = Hashtbl.create 16 in
  let unique =
    List.filter
      (fun (f, t) ->
         let k = dup_key t in
         match Hashtbl.find_opt seen k with
         | Some f0 when f0.accession <> f.accession ->
           union (lead f0) (lead f);
           false
         | _ ->
           Hashtbl.replace seen k f;
           true)
      buys
  in
  let dup_dollars =
    List.fold_left
      (fun acc (f, t) ->
         if List.memq t (List.map snd unique) || is_plan f t then acc else acc +. gross t)
      0.
      buys
  in
  let group f = find (lead f) in
  let discretionary = List.filter (fun (f, t) -> not (is_plan f t)) unique in
  (* 4. Three or more unrelated groups buying on one date at one exact price is a bundled sale, not the market. *)
  let cluster = Hashtbl.create 16 in
  List.iter
    (fun (f, t) ->
       match t.price with
       | Some px when px > 0. ->
         let k = t.date, px in
         let gs = Option.value (Hashtbl.find_opt cluster k) ~default:[] in
         if not (List.mem (group f) gs) then Hashtbl.replace cluster k (group f :: gs)
       | _ -> ())
    discretionary;
  let clustered t =
    match t.price with
    | Some px when px > 0. ->
      List.length (Option.value (Hashtbl.find_opt cluster (t.date, px)) ~default:[]) >= 3
    | _ -> false
  in
  let offering = ref 0.
  and financing = ref 0.
  and clustered_d = ref 0. in
  let cash = Hashtbl.create 16 in
  let add tbl k v =
    Hashtbl.replace tbl k (v +. Option.value (Hashtbl.find_opt tbl k) ~default:0.)
  in
  List.iter
    (fun (f, t) ->
       let g = gross t in
       if is_offering t
       then offering := !offering +. g
       else if is_financed t
       then financing := !financing +. g
       else if clustered t
       then clustered_d := !clustered_d +. g
       else add cash (group f) g)
    discretionary;
  (* 5. Same-group open-market sales and derivative offsets reconcile what is left. *)
  let sales = Hashtbl.create 16 in
  let hedged = Hashtbl.create 16 in
  List.iter
    (fun f ->
       List.iter
         (fun t ->
            if is_sale t then add sales (group f) (gross t);
            if is_hedge t then Hashtbl.replace hedged (group f) ())
         f.txns)
    p.filings;
  let sale_offset = ref 0.
  and hedge = ref 0.
  and s_dollars = ref 0.
  and s_groups = ref 0 in
  Hashtbl.iter
    (fun g c ->
       if Hashtbl.mem hedged g
       then hedge := !hedge +. c
       else (
         let s = Option.value (Hashtbl.find_opt sales g) ~default:0. in
         let net = Float.max 0. (c -. s) in
         sale_offset := !sale_offset +. (c -. net);
         if net > 0.
         then (
           s_dollars := !s_dollars +. net;
           incr s_groups)))
    cash;
  { v_issuer = p.p_issuer
  ; v_name = p.p_name
  ; v_ticker = p.p_ticker
  ; v_accessions = List.map (fun f -> f.accession) p.filings
  ; b_dollars
  ; b_owners
  ; b_enter
  ; s_dollars = !s_dollars
  ; s_groups = !s_groups
  ; s_enter = enter !s_dollars !s_groups
  ; dup_dollars
  ; offering_dollars = !offering
  ; financing_dollars = !financing
  ; cluster_dollars = !clustered_d
  ; sale_offset_dollars = !sale_offset
  ; hedge_dollars = !hedge
  }
;;

let switch v = v.b_enter <> v.s_enter

let reasons v =
  let money label x = if x > 0. then [ Printf.sprintf "%s $%.0f" label x ] else [] in
  (if v.s_groups < v.b_owners
   then
     [ Printf.sprintf
         "%d reporting persons -> %d groups with independent cash"
         v.b_owners
         v.s_groups
     ]
   else [])
  @ money "duplicate reports collapsed" v.dup_dollars
  @ money "offering-linked" v.offering_dollars
  @ money "financed" v.financing_dollars
  @ money "same-price cluster" v.cluster_dollars
  @ money "netted against same-group sales" v.sale_offset_dollars
  @ money "derivative offset" v.hedge_dollars
;;

let rank_switches k vs =
  let top f =
    List.stable_sort (fun a b -> compare (f b) (f a)) vs
    |> List.filteri (fun i _ -> i < k)
    |> List.map (fun v -> v.v_issuer)
  in
  let b = top (fun v -> v.b_dollars)
  and s = top (fun v -> v.s_dollars) in
  List.length (List.filter (fun x -> not (List.mem x s)) b)
;;

let render_tsv vs =
  let row v =
    String.concat
      "\t"
      [ v.v_issuer
      ; v.v_ticker
      ; v.v_name
      ; Printf.sprintf "%.0f" v.b_dollars
      ; string_of_int v.b_owners
      ; (if v.b_enter then "enter" else "pass")
      ; Printf.sprintf "%.0f" v.s_dollars
      ; string_of_int v.s_groups
      ; (if v.s_enter then "enter" else "pass")
      ; (if switch v then "SWITCH" else "")
      ; String.concat "; " (reasons v)
      ; String.concat "," v.v_accessions
      ]
  in
  String.concat
    "\n"
    ("issuer_cik\tticker\tissuer\tb_dollars\tb_owners\tb\ts_dollars\ts_groups\ts\tswitch\treasons\taccessions"
     :: List.map row vs)
  ^ "\n"
;;

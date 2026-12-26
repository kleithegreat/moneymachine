type party = string * string * string option

type filing =
  { accession : string
  ; form : string
  ; filed : string
  ; accepted : string option
  ; subjects : party list
  ; filers : party list
  ; documents : (string * string) list
  }

type row = string * string * string * string * string

type world =
  { rows : row list
  ; filings : filing list
  }

let compact d = String.concat "" (String.split_on_char '-' d)

let submission f =
  let b = Buffer.create 4096 in
  let line fmt = Printf.ksprintf (fun s -> Buffer.add_string b (s ^ "\n")) fmt in
  line "<SEC-DOCUMENT>%s.txt : %s" f.accession (compact f.filed);
  line "<SEC-HEADER>%s.hdr.sgml : %s" f.accession (compact f.filed);
  Option.iter (line "<ACCEPTANCE-DATETIME>%s") f.accepted;
  line "ACCESSION NUMBER:\t\t%s" f.accession;
  line "CONFORMED SUBMISSION TYPE:\t%s" f.form;
  line "PUBLIC DOCUMENT COUNT:\t\t%d" (List.length f.documents);
  line "FILED AS OF DATE:\t\t%s" (compact f.filed);
  line "DATE AS OF CHANGE:\t\t%s" (compact f.filed);
  let party role (cik, name, sic) =
    line "\n%s:\t\n\n\tCOMPANY DATA:\t" role;
    line "\t\tCOMPANY CONFORMED NAME:\t\t\t%s" name;
    line "\t\tCENTRAL INDEX KEY:\t\t\t%s" cik;
    Option.iter (line "\t\tSTANDARD INDUSTRIAL CLASSIFICATION:\tINVENTED TRADE [%s]") sic;
    line
      "\n\tFILING VALUES:\n\t\tFORM TYPE:\t\t%s\n\t\tSEC FILE NUMBER:\t005-00000"
      f.form
  in
  List.iter (party "SUBJECT COMPANY") f.subjects;
  List.iter (party "FILED BY") f.filers;
  line "</SEC-HEADER>";
  List.iteri
    (fun i (kind, body) ->
       line
         "<DOCUMENT>\n<TYPE>%s\n<SEQUENCE>%d\n<FILENAME>d%d.htm\n<TEXT>"
         kind
         (i + 1)
         (i + 1);
       line "<HTML><HEAD><STYLE>p { margin: 98%% of nav }</STYLE></HEAD><BODY>";
       line "%s" body;
       line "</BODY></HTML>\n</TEXT>\n</DOCUMENT>")
    f.documents;
  line "</SEC-DOCUMENT>";
  Buffer.contents b
;;

let index rows =
  let b = Buffer.create 4096 in
  Buffer.add_string
    b
    "Description:           Master Index of EDGAR Dissemination Feed\n\
     Last Data Received:    invented\n\
     Comments:              synthetic\n\n\
     CIK|Company Name|Form Type|Date Filed|Filename\n";
  Buffer.add_string b (String.make 80 '-' ^ "\n");
  List.iter
    (fun (cik, name, form, filed, accession) ->
       let short = string_of_int (int_of_string cik) in
       Buffer.add_string
         b
         (Printf.sprintf
            "%s|%s|%s|%s|edgar/data/%s/%s.txt\n"
            short
            name
            form
            filed
            short
            accession))
    rows;
  Buffer.contents b
;;

let rows_of f =
  let parties = f.subjects @ f.filers in
  List.sort_uniq
    compare
    (List.map (fun (cik, name, _) -> cik, name, f.form, f.filed, f.accession) parties)
;;

type terms =
  { fund : string
  ; exchange : string option
  ; percent_nav : string
  ; size : string
  ; expires : string
  ; adviser : string
  }

let p s = "<P STYLE=\"margin:0\"><FONT SIZE=\"2\">" ^ s ^ "</FONT></P>\n"

let offer ~style t =
  let short e = if e = "New York Stock Exchange" then "NYSE" else e in
  match style with
  | 0 ->
    [ ( "SC TO-I"
      , p "SCHEDULE TO. TENDER OFFER STATEMENT UNDER SECTION 14(d)(1) OR 13(e)(1)."
        ^ p (t.fund ^ " (Name of Subject Company (Issuer))")
        ^ p
            "Items 1 through 9. The information in the Offer to Purchase is incorporated \
             by reference." )
    ; ( "EX-99.(A)(1)(I)"
      , p
          (Printf.sprintf
             "OFFER TO PURCHASE FOR CASH UP TO %s OUTSTANDING COMMON SHARES AT %s%% OF \
              NET ASSET VALUE PER SHARE"
             (String.uppercase_ascii t.size)
             t.percent_nav)
        ^ p
            (Printf.sprintf
               "THE OFFER AND WITHDRAWAL RIGHTS WILL EXPIRE AT 5:00 P.M., NEW YORK CITY \
                TIME, ON %s, UNLESS THE OFFER IS EXTENDED."
               (String.uppercase_ascii t.expires))
        ^ p
            (Printf.sprintf
               "%s, a diversified, closed-end management investment company (the \
                &#8220;Fund&#8221;), is offering to purchase up to %s outstanding common \
                shares (the &#8220;Shares&#8221;) for cash at a price equal to %s%% of \
                the Fund&rsquo;s net asset value per Share determined as of the close of \
                regular trading on the business day immediately following the day the \
                Offer expires."
               t.fund
               t.size
               t.percent_nav)
        ^ p
            "The Offer is not conditioned upon any minimum number of Shares being \
             tendered. The Offer is subject to certain other conditions. The Fund will \
             not give priority to odd lots. If more Shares are duly tendered than the \
             Fund offers to purchase, the Fund will purchase Shares on a pro rata basis."
        ^ p
            (match t.exchange with
             | Some e ->
               Printf.sprintf
                 "The Shares are listed and traded on the %s under the symbol \
                  &#8220;ZZZ&#8221;. On the last trading day the closing price was $9.86 \
                  per Share, a discount of 8.0%% to the net asset value of $10.72 per \
                  Share."
                 e
             | None ->
               "The Shares are not listed on any securities exchange and there is no \
                established public trading market for them.")
        ^ p
            (Printf.sprintf
               "%s (the &#8220;Adviser&#8221;) manages the Fund&#8217;s portfolio, which \
                includes securities listed on the New York Stock Exchange."
               t.adviser) )
    ]
  | 1 ->
    [ ( "SC TO-I"
      , p
          (Printf.sprintf
             "This statement relates to an offer by %s, a closed-end, non-diversified \
              management investment company (the \"Fund\"), to purchase for cash up to \
              %s issued and outstanding shares of common stock, par value $0.001 per \
              share (the \"Shares\"), at a price per Share equal to %s percent of the \
              Fund's net asset value per Share calculated as of the close of ordinary \
              trading on the New York Stock Exchange on the date the Offer expires."
             t.fund
             t.size
             t.percent_nav) )
    ; ( "EX-99.(a)(1)(A)"
      , p
          (Printf.sprintf
             "The Offer is scheduled to expire on %s at 11:59 p.m., Eastern time, unless \
              extended."
             t.expires)
        ^ p
            "The Offer is not contingent upon a minimum number of Shares being tendered. \
             The Fund may purchase up to an additional 2% of its outstanding Shares \
             without extending the Offer. If the number of Shares tendered exceeds the \
             number sought, Shares will be accepted in proportion to the number that \
             each holder tendered. Conditions of the Offer are described in Section 5."
        ^ p
            (match t.exchange with
             | Some e ->
               Printf.sprintf
                 "The Fund's Shares currently trade on the %s under the ticker ZZQ. The \
                  Shares have traded at an average price of 91%% of net asset value."
                 (short e)
             | None ->
               "No public market exists for the Shares, and no public market is expected.")
        ^ p
            (Printf.sprintf
               "Investment advice is given by %s (the \"Investment Adviser\")."
               t.adviser) )
    ]
  | _ ->
    [ ( "SC TO-I"
      , p
          (Printf.sprintf
             "%s is a closed-end investment company registered under the Investment \
              Company Act of 1940. %s (the \"Manager\") is its investment manager."
             t.fund
             t.adviser)
        ^ p
            (Printf.sprintf
               "The Trust offers to purchase up to %s outstanding common shares of \
                beneficial interest at %s%% of NAV per share, in cash, NAV being \
                determined as of the close of business on the expiration date."
               t.size
               t.percent_nav)
        ^ p (Printf.sprintf "The offer will expire at 12:00 midnight on %s." t.expires)
        ^ p "The offer is subject to customary conditions."
        ^ p
            (match t.exchange with
             | Some e ->
               Printf.sprintf "The Trust's common shares are listed on the %s." (short e)
             | None ->
               "The common shares are not traded on an exchange. There is no secondary \
                market for them.") )
    ]
;;

(* {2 A mixed population} *)

type truth =
  { event : string
  ; kind : string
  ; expiry : string
  ; rate : string option
  ; cancelled : bool
  }

let long_months =
  [| "January"
   ; "February"
   ; "March"
   ; "April"
   ; "May"
   ; "June"
   ; "July"
   ; "August"
   ; "September"
   ; "October"
   ; "November"
   ; "December"
  |]
;;

let long d =
  Printf.sprintf
    "%s %d, %s"
    long_months.(int_of_string (String.sub d 5 2) - 1)
    (int_of_string (String.sub d 8 2))
    (String.sub d 0 4)
;;

let weekday_from d = if Clock.is_weekday d then d else Clock.next_weekday d

let population ~seed ~issuers =
  let rng = Random.State.make [| seed |] in
  let pick n = Random.State.int rng n in
  let filings = ref []
  and rows = ref []
  and truth = ref []
  and serial = ref 0 in
  let accession filed =
    incr serial;
    Printf.sprintf "0000990000-%s-%06d" (String.sub filed 2 2) !serial
  in
  let bare cik name form filed =
    rows := (cik, name, form, filed, accession filed) :: !rows
  in
  let file ?(late = false) (cik, name, sic) form filed documents =
    let filed = weekday_from filed in
    let a = accession filed in
    (* Late filings were accepted on the evening before their filing date. *)
    let accepted =
      if late
      then (
        let rec back d = if Clock.is_weekday d then d else back (Clock.add_days d (-1)) in
        compact (back (Clock.add_days filed (-1))) ^ "183000")
      else compact filed ^ "101500"
    in
    let f =
      { accession = a
      ; form
      ; filed
      ; accepted = Some accepted
      ; subjects = [ cik, name, sic ]
      ; filers = [ cik, name, sic ]
      ; documents
      }
    in
    filings := f :: !filings;
    rows := rows_of f @ !rows;
    a, filed
  in
  for i = 1 to issuers do
    let cik = Printf.sprintf "%010d" (7000000 + i) in
    let adviser = Printf.sprintf "House %c Advisers" (Char.chr (65 + pick 12)) in
    let kind =
      match pick 20 with
      | 0 | 1 | 2 | 3 | 4 | 5 | 6 -> "listed_closed_end_fund"
      | 7 | 8 | 9 | 10 | 11 -> "unlisted_fund"
      | 12 | 13 -> "interval_fund"
      | 14 | 15 | 16 -> "operating_company"
      | 17 -> "other_security_preferred"
      | 18 -> "business_development_company"
      | _ -> "unresolved"
    in
    let operating = kind = "operating_company" in
    let name =
      Printf.sprintf
        "INVENTED %s %d"
        (if operating then "INDUSTRIES" else "INCOME FUND")
        i
    in
    let first = 2016 + pick 8 in
    for year = first - 1 to first + 2 do
      List.iter
        (fun md ->
           let d = weekday_from (Printf.sprintf "%d-%s" year md) in
           if kind = "business_development_company" || operating
           then bare cik name "10-Q" d
           else bare cik name "N-CSR" d;
           if kind = "interval_fund" then bare cik name "N-23C3A" (Clock.next_weekday d))
        [ "03-01"; "08-30" ]
    done;
    if kind = "business_development_company"
    then bare cik name "N-54A" (Printf.sprintf "%d-02-03" (first - 1));
    let party = cik, name, if operating then Some "3990" else None in
    let offers = 1 + pick 3 in
    for k = 0 to offers - 1 do
      let filed =
        weekday_from
          (Printf.sprintf "%d-%02d-%02d" (first + k) (1 + pick 9) (1 + pick 28))
      in
      let expiry = weekday_from (Clock.add_days filed (29 + pick 8)) in
      let listed =
        match kind with
        | "listed_closed_end_fund" | "other_security_preferred" ->
          Some "New York Stock Exchange"
        | _ -> None
      in
      let style = pick 3 in
      let fraction = 90 + pick 10 in
      let sought = 5 * (1 + pick 6) in
      let t =
        { fund = Printf.sprintf "Invented Income Fund %d, Inc." i
        ; exchange = listed
        ; percent_nav = string_of_int fraction
        ; size = Printf.sprintf "%d%% of its" sought
        ; expires = long expiry
        ; adviser
        }
      in
      let documents =
        match kind with
        | "operating_company" ->
          [ ( "SC TO-I"
            , p
                (Printf.sprintf
                   "Invented Industries %d, a Delaware corporation, offers to purchase \
                    up to 4,000,000 shares of its common stock at a price of $12.50 per \
                    share. The offer will expire at 5:00 p.m., New York City time, on \
                    %s. The shares are listed on the New York Stock Exchange."
                   i
                   (long expiry)) )
          ]
        | "other_security_preferred" ->
          [ ( "SC TO-I"
            , p
                (Printf.sprintf
                   "Invented Income Fund %d, Inc., a closed-end management investment \
                    company, offers to purchase up to 100%% of its outstanding auction \
                    rate preferred shares at 95%% of the liquidation preference. The \
                    offer will expire at 5:00 p.m., New York City time, on %s. The \
                    Fund's common shares are listed on the New York Stock Exchange."
                   i
                   (long expiry)) )
          ]
        | "business_development_company" ->
          [ ( "SC TO-I"
            , p
                (Printf.sprintf
                   "Invented Income Fund %d, Inc. is a closed-end investment company \
                    that has elected to be regulated as a business development company. \
                    It offers to purchase up to 5%% of its outstanding shares of common \
                    stock at a price equal to the net asset value per share. The offer \
                    will expire at 5:00 p.m., New York City time, on %s. No public \
                    market exists for the shares."
                   i
                   (long expiry)) )
          ]
        | "unresolved" ->
          (* The listing sentence is simply missing. *)
          List.map
            (fun (kind, body) ->
               ( kind
               , String.concat
                   "The register is kept by the transfer agent."
                   (Str.split_delim
                      (Str.regexp
                         "The Shares are not listed[^.]*\\.\\|No public \
                          market[^.]*\\.\\|The common shares are not traded[^.]*\\. \
                          There is no secondary[^.]*\\.")
                      body) ))
            (offer ~style t)
        | _ -> offer ~style t
      in
      let first_accession, launched =
        file ~late:(pick 4 = 0) party "SC TO-I" filed documents
      in
      if pick 8 = 0
      then
        (* The same statement filed twice. *)
        ignore (file party "SC TO-I" (Clock.next_weekday launched) documents);
      let amend d body = ignore (file party "SC TO-I/A" d [ "SC TO-I/A", p body ]) in
      let opening =
        Printf.sprintf
          "This Amendment amends the Schedule TO originally filed on %s. "
          (long launched)
      in
      let cancelled = pick 12 = 0 in
      let extended = (not cancelled) && pick 5 = 0 in
      let last =
        if not extended
        then expiry
        else (
          let new_expiry = weekday_from (Clock.add_days expiry (7 + pick 10)) in
          amend
            (weekday_from (Clock.add_days expiry (-2)))
            (opening
             ^ Printf.sprintf
                 "The expiration of the Offer, which was scheduled for 5:00 p.m. on %s, \
                  has been extended until 5:00 p.m., New York City time, on %s. As of \
                  that date 1,204,300 Shares had been tendered."
                 (long expiry)
                 (long new_expiry));
          new_expiry)
      in
      (* If everyone tenders, the rate equals the size sought. It cannot be lower. *)
      let rate =
        if kind = "other_security_preferred" then 100 else sought + pick (100 - sought)
      in
      if cancelled
      then
        amend
          (weekday_from (Clock.add_days launched 10))
          (opening ^ "The Fund has terminated the Offer because a condition was not met.")
      else
        amend
          (Clock.next_weekday last)
          (opening
           ^ Printf.sprintf
               "The Offer expired at 5:00 p.m. on %s. Final results: the Fund accepted \
                for payment approximately %d%% of the Shares properly tendered."
               (long last)
               rate);
      let time =
        if
          extended
          || operating
          || kind = "other_security_preferred"
          || kind = "business_development_company"
        then "17:00"
        else (
          match style with
          | 0 -> "17:00"
          | 1 -> "23:59"
          | _ -> "24:00")
      in
      truth
      := { event = first_accession ^ ":" ^ cik
         ; kind
         ; expiry = last ^ "T" ^ time
         ; rate =
             (if cancelled
              then None
              else Some (Clauses.fraction_of_percent (float_of_int rate)))
         ; cancelled
         }
         :: !truth
    done;
    if (not operating) && pick 5 = 0
    then bare cik name "N-8F" (weekday_from (Printf.sprintf "%d-11-20" (first + 2)))
  done;
  { rows = List.rev !rows; filings = List.rev !filings }, List.rev !truth
;;

let quarter d = ((int_of_string (String.sub d 5 2) - 1) / 3) + 1

let write ~dir w =
  let ( / ) = Filename.concat in
  List.iter (fun d -> Sys.mkdir d 0o755) [ dir; dir / "index"; dir / "docs" ];
  let save path s = Out_channel.with_open_bin path (fun oc -> output_string oc s) in
  let by = Hashtbl.create 64 in
  List.iter
    (fun ((_, _, _, d, _) as r : row) ->
       let k = Printf.sprintf "master-%sQ%d.idx" (String.sub d 0 4) (quarter d) in
       Hashtbl.replace by k (r :: Option.value ~default:[] (Hashtbl.find_opt by k)))
    w.rows;
  Hashtbl.iter (fun k rs -> save (dir / "index" / k) (index (List.rev rs))) by;
  List.iter
    (fun f -> save (dir / "docs" / (f.accession ^ ".txt")) (submission f))
    w.filings
;;

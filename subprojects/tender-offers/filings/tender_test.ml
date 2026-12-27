(* Offline checks of the tender reader on invented filings.

   tender_test.exe            every case
   tender_test.exe NAME...    only these; an unknown name lists them all *)

module E = Tender_events
module C = Clauses
module W = Tender_world

let failures = ref 0

let check label ok =
  if not ok
  then (
    incr failures;
    Printf.printf "  FAIL %s\n" label)
;;

let equal label want got =
  if want <> got
  then (
    incr failures;
    Printf.printf "  FAIL %s: wanted %s, got %s\n" label want got)
;;

let temp = Filename.concat (Filename.get_temp_dir_name ()) "tender_test"
let () = if not (Sys.file_exists temp) then Sys.mkdir temp 0o755

let save name s =
  let path = Filename.concat temp name in
  Out_channel.with_open_bin path (fun oc -> output_string oc s);
  path
;;

let read_filing (f : W.filing) =
  let path = save (f.accession ^ ".txt") (W.submission f) in
  let s = Submission.read path in
  Sys.remove path;
  s
;;

let issuers (w : W.world) =
  let by = Hashtbl.create 16 in
  List.iter
    (fun (cik, company, form, filed, accession) ->
       let row : Edgar_index.row = { cik; company; form; filed; accession } in
       let old = Option.value ~default:[] (Hashtbl.find_opt by cik) in
       Hashtbl.replace by cik (row :: old))
    w.rows;
  Hashtbl.fold
    (fun cik rows acc ->
       { E.cik; company = (List.hd rows : Edgar_index.row).company; rows = List.rev rows }
       :: acc)
    by
    []
  |> List.sort compare
;;

let reader (w : W.world) =
  let facts = Hashtbl.create 64 in
  List.iter
    (fun (f : W.filing) ->
       Option.iter (Hashtbl.replace facts f.accession) (E.facts (read_filing f)))
    w.filings;
  fun a ->
    match Hashtbl.find_opt facts a with
    | Some x -> Ok x
    | None -> Error E.Missing
;;

let run ?until w = E.build ?until (issuers w) (reader w)
let text e f = Option.value ~default:"?" (E.value e f)

(* {2 One fund, spelled out} *)

let cik = "0007000001"
let party : W.party = cik, "INVENTED INCOME FUND", None
let n = ref 0

let filing ?(accepted = "101500") ?(form = "SC TO-I/A") ?(who = [ party ]) filed documents
  : W.filing
  =
  incr n;
  { accession = Printf.sprintf "0000880000-%s-%06d" (String.sub filed 2 2) !n
  ; form
  ; filed
  ; accepted =
      (if accepted = ""
       then None
       else if String.length accepted = 14
       then Some accepted
       else Some (W.compact filed ^ accepted))
  ; subjects = who
  ; filers = who
  ; documents
  }
;;

let terms : W.terms =
  { fund = "Invented Income Fund, Inc."
  ; exchange = Some "New York Stock Exchange"
  ; percent_nav = "98"
  ; size = "25% of its"
  ; expires = "May 17, 2019"
  ; adviser = "House A Advisers"
  }
;;

let row ?(cik = cik) form filed =
  incr n;
  ( cik
  , "INVENTED INCOME FUND"
  , form
  , filed
  , Printf.sprintf "0000880000-%s-%06d" (String.sub filed 2 2) !n )
;;

let fund_rows = [ row "N-CSR" "2018-09-05"; row "N-CSR" "2019-03-05" ]

let world ?(rows = fund_rows) filings : W.world =
  { rows = rows @ List.concat_map W.rows_of filings; filings }
;;

let original ?accepted ?(style = 0) ?(t = terms) ?(filed = "2019-04-15") () =
  filing ?accepted ~form:"SC TO-I" filed (W.offer ~style t)
;;

let amendment ?accepted ?form filed body =
  filing ?accepted ?form filed [ "SC TO-I/A", body ]
;;

let plain ?(filed = "2019-04-15") body = filing ~form:"SC TO-I" filed [ "SC TO-I", body ]

let one label w =
  let o = run w in
  match o.events with
  | [ e ] -> e
  | es ->
    check (Printf.sprintf "%s: one event, got %d" label (List.length es)) false;
    exit 1
;;

let reason (e : E.event) =
  match e.group with
  | Unresolved { reason; could_be_listed } ->
    reason ^ if could_be_listed then "" else " (not listed)"
  | g -> E.group_name g
;;

(* A closed-end fund whose offer sentence, expiration, price and listing are given. *)
let fund_text
      ?(offer = "offers to purchase up to 25% of its outstanding common shares")
      ?(price = "at a price equal to 98% of net asset value per share")
      ?(expiry =
        "The offer will expire at 5:00 p.m., New York City time, on May 17, 2019.")
      ?(listing = "The common shares are listed on the New York Stock Exchange.")
      ?(more = "")
      ()
  =
  Printf.sprintf
    "Invented Income Fund, Inc. is a closed-end management investment company. It %s %s. \
     %s %s %s"
    offer
    price
    expiry
    listing
    more
;;

let read_original body = one "original" (world [ plain body ])

let styles () =
  List.iteri
    (fun style (expiry, reference, minimum, odd) ->
       let e = one "style" (world [ original ~style () ]) in
       let on f want =
         equal (Printf.sprintf "style %d %s" style (C.name f)) want (text e f)
       in
       equal (Printf.sprintf "style %d group" style) "listed_closed_end_fund" (reason e);
       on Expiry expiry;
       on Price "nav:0.98";
       on Nav_reference reference;
       on Size_percent "25";
       on Minimum minimum;
       on Odd_lots odd;
       on Adviser "HOUSE A ADVISERS";
       on Conditions "yes")
    [ "2019-05-17T17:00", "day_after_expiry", "none", "no"
    ; "2019-05-17T23:59", "expiry_day", "none", "?"
    ; "2019-05-17T24:00", "expiry_day", "?", "?"
    ]
;;

let population () =
  let events = ref 0 in
  List.iter
    (fun seed ->
       let w, truth = W.population ~seed ~issuers:120 in
       let o = run w in
       events := !events + List.length truth;
       equal
         (Printf.sprintf "seed %d events" seed)
         (string_of_int (List.length truth))
         (string_of_int (List.length o.events));
       check "no orphans" (o.orphans = []);
       List.iter
         (fun (t : W.truth) ->
            match List.find_opt (fun (e : E.event) -> e.id = t.event) o.events with
            | None -> check (t.event ^ " found") false
            | Some e ->
              equal (t.event ^ " group") t.kind (E.group_name e.group);
              equal (t.event ^ " expiry") t.expiry (text e Expiry);
              equal
                (t.event ^ " rate")
                (Option.value ~default:"?" t.rate)
                (text e Accept_rate);
              check (t.event ^ " cancelled") (t.cancelled = (E.value e Cancelled <> None)))
         truth)
    [ 1; 2; 3 ];
  Printf.printf "  %d planted events\n" !events
;;

(* {2 Which group} *)

let not_listed = "The common shares are not listed on any securities exchange."

let groups () =
  let on label want body = equal label want (reason (read_original body)) in
  on "listed" "listed_closed_end_fund" (fund_text ());
  on "unlisted" "unlisted_fund" (fund_text ~listing:not_listed ());
  on "no listing sentence" "listing_not_stated" (fund_text ~listing:"" ());
  on
    "the portfolio's listing is not the fund's"
    "listing_not_stated"
    (fund_text
       ~listing:
         "The Fund invests in securities listed on the New York Stock Exchange and in \
          shares of companies that are listed on the Nasdaq Global Market."
       ());
  on
    "only the preferred shares are listed"
    "listing_not_stated"
    (fund_text
       ~listing:
         "The Fund's Series A preferred shares are listed on the New York Stock Exchange."
       ());
  on
    "stated both ways"
    "listing_conflict"
    (fund_text ~more:"The common shares are not listed on an exchange." ());
  on
    "auction preferred"
    "other_security_preferred"
    (fund_text
       ~offer:
         "offers to purchase up to 100% of its outstanding Auction Rate Preferred Shares"
       ());
  on
    "convertible notes"
    "other_security_debt"
    "Invented Corp. offers to purchase any and all of its outstanding Convertible Senior \
     Notes due 2025. The offer will expire at 5:00 p.m. on May 17, 2019.";
  on
    "employee options"
    "other_security_options"
    "Invented Corp. is making an offer to exchange certain outstanding stock options for \
     restricted stock units.";
  on
    "common and preferred together"
    "security_conflict"
    (fund_text
       ~more:"It also offers to purchase up to 10% of its outstanding preferred shares."
       ())
;;

let index_evidence () =
  let body = fund_text () in
  let on label want rows =
    equal label want (reason (one label (world ~rows [ plain body ])))
  in
  on "no index row" "fund_not_in_index" [];
  on "too old" "fund_not_in_index" [ row "N-CSR" "2017-09-05" ];
  on "later row does not count" "fund_not_in_index" [ row "N-CSR" "2019-04-15" ];
  on
    "also files 10-K"
    "fund_files_operating_reports"
    (row "10-K" "2019-03-01" :: fund_rows);
  on
    "interval notices before the offer"
    "listed_with_interval_notices"
    (row "N-23C3A" "2019-01-10" :: fund_rows);
  on
    "became an interval fund later"
    "listed_closed_end_fund"
    (row "N-23C3A" "2020-01-10" :: fund_rows);
  on
    "removed from the exchange before the offer"
    "listed_after_removal"
    (row "25-NSE" "2019-02-01" :: fund_rows);
  on
    "removed, then registered again"
    "listed_closed_end_fund"
    (row "25-NSE" "2018-02-01" :: row "8-A12B" "2018-06-01" :: fund_rows);
  on
    "removed after the offer"
    "listed_closed_end_fund"
    (row "25-NSE" "2019-12-01" :: fund_rows);
  let unlisted rows =
    reason (one "u" (world ~rows [ plain (fund_text ~listing:not_listed ()) ]))
  in
  equal
    "unlisted but registered"
    "unlisted_but_registered"
    (unlisted (row "8-A12B" "2018-06-01" :: fund_rows));
  equal "interval" "interval_fund" (unlisted (row "N-23C3A" "2019-01-10" :: fund_rows));
  let bdc =
    "Invented Lending Corp. has elected to be regulated as a business development \
     company. It offers to purchase up to 5% of its outstanding common stock. No public \
     market exists for the shares."
  in
  equal
    "business development company"
    "business_development_company"
    (reason
       (one
          "b"
          (world
             ~rows:[ row "N-54A" "2015-02-03"; row "10-K" "2019-03-01" ]
             [ plain bdc ])));
  equal
    "dissolved fund stays"
    "listed_closed_end_fund 2020-06-01"
    (let e =
       one "d" (world ~rows:(row "N-8F" "2020-06-01" :: fund_rows) [ plain body ])
     in
     reason e ^ " " ^ Option.value ~default:"?" e.deregistered)
;;

(* {2 Terms} *)

let prices () =
  let on label want body = equal label want (text (read_original body) Price) in
  let price p = fund_text ~price:p () in
  on "percent" "nav:0.98" (price "at a price equal to 98% of net asset value per share");
  on
    "decimals"
    "nav:0.995"
    (price "at a price per share equal to 99.5 percent of the Fund's NAV");
  on "par" "nav:1" (price "at a price equal to the net asset value per share");
  on "fixed" "usd:10.5" (price "at a purchase price of $10.50 per share");
  on "range" "?" (price "at a purchase price of $20 to $22 per share");
  on "range dash" "?" (price "at a purchase price of $20.50-$22.50 per share");
  on "floor" "?" (price "at a purchase price of $20 per share or more");
  on "cash range" "?" (price "for $17 per share to $23 per share");
  on "market quote" "?" (price "with shares trading at $23 per share");
  on "employee exercise" "?" (price "with employee options exercisable at $23 per share");
  on
    "auction range"
    "dutch"
    (price "at a purchase price of $20 to $22 per share in a modified Dutch auction");
  on
    "dutch auction"
    "dutch"
    (price "at a price not greater than $11.00 nor less than $10.00 per share");
  on
    "less a fee"
    "nav_less_fee"
    (price
       "at a price equal to 100% of net asset value per share, less a repurchase fee of \
        2%");
  on
    "market discount is not the price"
    "nav:0.98"
    (fund_text ~more:"The common shares have been trading at 88% of net asset value." ());
  on
    "an earlier offer is not this one"
    "nav:0.98"
    (fund_text
       ~more:
         "In 2017 the Fund completed a tender offer at a price equal to 99% of net asset \
          value."
       ());
  let e =
    read_original
      (fund_text ~more:"Payment will be at a price equal to 97% of net asset value." ())
  in
  equal "two prices" "?" (text e Price);
  check
    "two prices abstain"
    (List.exists
       (fun (a : E.abstention) -> a.what = "price" && a.why = "conflict")
       e.abstentions)
;;

let expiries () =
  let on label want s =
    equal label want (text (read_original (fund_text ~expiry:s ())) Expiry)
  in
  on
    "date first"
    "2019-05-17T17:00"
    "The offer expires on May 17, 2019, at 5:00 p.m., Eastern time.";
  on "no time" "2019-05-17" "The offer will expire on Friday, May 17, 2019.";
  on
    "midnight"
    "2019-05-17T24:00"
    "The offer will expire at 12:00 midnight, Eastern time, at the end of May 17, 2019.";
  on "not a date" "?" "The offer will expire at 5:00 p.m. on February 30, 2019.";
  on "before the launch" "?" "The offer will expire at 5:00 p.m. on May 17, 2018.";
  on
    "two dates"
    "?"
    "The offer will expire at 5:00 p.m. on May 17, 2019. The offer will expire at 5:00 \
     p.m. on May 24, 2019.";
  on
    "an agreement that expires is not the offer"
    "2019-05-17T17:00"
    "The offer will expire at 5:00 p.m., New York City time, on May 17, 2019. The lease \
     expires on June 30, 2021."
;;

let sizes () =
  let on label f want offer =
    equal label want (text (read_original (fund_text ~offer ())) f)
  in
  on
    "percent"
    Size_percent
    "7.5"
    "offers to purchase up to 7.5% of its outstanding common shares";
  on
    "shares"
    Size_shares
    "2512000"
    "offers to purchase up to 2,512,000 of its outstanding common shares";
  on
    "dollars"
    Size_usd
    "50000000"
    "offers to purchase up to $50 million of its outstanding common shares";
  let e =
    read_original
      (fund_text
         ~more:
           "The Fund may increase the number of shares by up to 2% of its outstanding \
            common shares without extending the offer."
         ())
  in
  equal "the 2% allowance is not the size" "25" (text e Size_percent);
  let min more = text (read_original (fund_text ~more ())) Minimum in
  equal
    "minimum"
    "shares:1000000"
    (min "The offer is conditioned upon at least 1,000,000 shares being tendered.");
  equal
    "no minimum"
    "none"
    (min "The offer is not conditioned on any minimum number of shares.")
;;

(* Whole paragraphs in the manner of several sponsors, written after the patterns. *)
(* What an offer will do if too many shares are tendered, apart from what any offer did. *)
let proration_rules () =
  let rule mode text =
    match
      List.assoc C.Proration_rule (C.read mode [ "SC TO-I", Submission.plain_text text ])
    with
    | C.Found (v, _) -> v
    | Absent -> "?"
    | Conflict l -> "conflict " ^ String.concat " " l
  in
  List.iter
    (fun (text, want) -> equal text want (rule C.Original text))
    [ ( "If more than 5,000,000 Shares are duly tendered, the Fund will purchase Shares \
         on a pro rata basis."
      , "pro_rata" )
    ; ( "In the event the Offer is oversubscribed, Shares will be accepted pro rata, \
         disregarding fractions."
      , "pro_rata" )
    ; "The Fund will purchase up to 25% of its Shares, subject to proration.", "pro_rata"
    ; ( "If the number of Shares tendered exceeds the number sought, the Fund will first \
         buy odd lots, which are not subject to proration, and will then buy the rest \
         pro rata."
      , "pro_rata" )
    ; "All Shares tendered will be bought. The Offer is not subject to proration.", "none"
    ; ( "Holders of odd lots will not be subject to proration if more Shares are \
         tendered than the Fund seeks."
      , "?" )
    ; "Odd-lot holders will not be subject to proration.", "?"
    ; ( "In its 2018 tender the Fund purchased 37.5% of the Shares tendered on a pro \
         rata basis, because tenders exceeded the amount sought."
      , "?" )
    ; "The Fund will announce the proration factor after the Offer expires.", "?"
    ; "Expenses are borne in proportion to net assets.", "?"
    ; "The Offer will expire on June 3, 2019.", "?"
    ];
  (* A result states a share that was taken, never the rule. *)
  equal
    "a final amendment"
    "?"
    (rule
       C.Amendment
       "If more Shares are tendered, the Fund will purchase them on a pro rata basis. \
        The proration factor is 40%.")
;;

let odd_lot_priority () =
  let check want s =
    let readings = C.read C.Original [ "SC TO-I", Submission.plain_text s ] in
    let got =
      match List.assoc C.Odd_lots readings with
      | Found (v, _) -> v
      | Absent -> "?"
      | Conflict _ -> "conflict"
    in
    equal s want got
  in
  List.iter
    (check "yes")
    [ "Odd-lot holders will have priority."
    ; "We will give priority to odd lots."
    ; "The Fund will first buy odd lots."
    ; "First, we will purchase all shares properly tendered by odd lot holders."
    ; "We will first accept for payment all validly tendered odd lots."
    ; "Odd lots will be purchased without proration."
    ; "Shareholders owning less than 100 shares who tender all of their shares will \
       receive priority."
    ; "Holders of odd lots will not be subject to proration."
    ; "Holders who beneficially own fewer than 100 shares and tender all their shares \
       will be accepted without proration."
    ];
  List.iter
    (check "no")
    [ "Odd lot holders will not receive priority."
    ; "Odd lots are not given priority."
    ; "Holders of odd lots will not have priority."
    ; "The Fund will not give priority to odd lots."
    ; "No preference will be given to odd-lot holders."
    ; "Priority will not be given to odd lots."
    ; "Odd lot holders will not be exempt from proration."
    ; "Odd lots will receive no preference."
    ];
  List.iter
    (check "?")
    [ "Odd lot holders must submit the form before the deadline."
    ; "Odd lot holders must first complete the election form."
    ; "Odd lot holders may receive priority."
    ; "In the prior offer odd lots were accepted first."
    ; "We may give priority to odd lots."
    ; "Odd lot holders will have priority in receiving notices."
    ; "Odd lots will have priority only for receiving the notice."
    ; "Odd lots will have priority when forms are mailed."
    ; "There is no assurance that odd lot holders will have priority."
    ; "We cannot guarantee that odd lots will be accepted first."
    ; "It is incorrect to say that odd lots will be accepted first."
    ; "If we amend the offer, odd lots will be accepted first."
    ; "We may purchase shares in the following order: first, from odd-lot holders."
    ; "We might announce a tender with odd-lot priority for holders of fewer than 100 \
       shares."
    ; "Odd-lot tenders will be accepted in full before proration if authorized."
    ; "If approved, we could give priority to odd lots."
    ; "We will purchase fewer than 100 shares without proration."
    ; "Non-odd lot holders will have priority."
    ];
  check "conflict" "We will not give priority to odd lots. Odd lots will have priority."
;;

let wording () =
  let read mode text =
    let r = C.read mode [ "SC TO-I", Submission.plain_text text ] in
    fun f ->
      match List.assoc f r with
      | C.Found (v, _) -> v
      | Absent -> "?"
      | Conflict l -> "conflict " ^ String.concat " " l
  in
  let on label mode text wanted =
    let get = read mode text in
    List.iter (fun (f, want) -> equal (label ^ " " ^ C.name f) want (get f)) wanted
  in
  let current =
    "We offer to purchase common shares at $17 per share. The common shares trade on \
     NYSE. Odd lot holders will have priority."
  in
  let terms =
    C.[ Security, "common"; Listing, "listed:NYSE"; Price, "usd:17"; Odd_lots, "yes" ]
  in
  List.iter
    (fun history ->
       on "before current" Original (history ^ " " ^ current) terms;
       on "after current" Original (current ^ " " ^ history) terms)
    [ "Our previous tender offer for preferred shares had a purchase price of $23."
    ; "The prior buyback was an offer to purchase preferred shares at a price of $23."
    ; "Under the employee stock option plan we offered to exchange stock options at a \
       price of $23."
    ; "The exercise price of employee options is set at a price of $23."
    ; "Portfolio companies hold common shares that are listed on NASDAQ."
    ; "In an earlier tender offer odd lots will not be given priority."
    ];
  on
    "active options"
    Original
    "We offer to exchange employee stock options for new options."
    [ Security, "options" ];
  on
    "meeting invitation"
    Original
    "The board invites holders of common stock to attend the annual meeting and receive \
     a tender update."
    [ Security, "?" ];
  on
    "portfolio exchange"
    Original
    "The investment portfolio includes NYSE-listed common stock."
    [ Listing, "?" ];
  on
    "terms change direction"
    Original
    "In the prior tender odd lots will be accepted first, but in this offer odd lots \
     will not have priority."
    [ Odd_lots, "no" ];
  on
    "two current offers"
    Original
    (current ^ " We also offer to purchase preferred shares at a price of $23.")
    [ Security, "conflict common preferred"; Price, "conflict usd:17 usd:23" ];
  on
    "a fixed count"
    Original
    "THE EMBER GROWTH FUND, INC. OFFER TO PURCHASE FOR CASH 4,628,000 OF ITS ISSUED AND \
     OUTSTANDING SHARES OF COMMON STOCK AT 98% OF NET ASSET VALUE PER SHARE. THE OFFER \
     WILL EXPIRE AT 5:00 P.M., NEW YORK CITY TIME, ON MONDAY, JUNE 3, 2019, UNLESS \
     EXTENDED. The Ember Growth Fund, Inc., a Maryland corporation registered under the \
     Investment Company Act of 1940, as amended, as a non-diversified, closed-end \
     management investment company (the \"Fund\"), is offering to purchase 4,628,000 of \
     its issued and outstanding shares of common stock, par value $0.001 per share (the \
     \"Shares\"), which represents approximately 25% of the Fund's outstanding Shares. \
     The offer is for cash at a price equal to 98% of the net asset value (\"NAV\") per \
     Share, determined as of the close of the regular trading session of the New York \
     Stock Exchange (the \"NYSE\") on June 4, 2019. The Shares are traded on the NYSE \
     under the symbol \"EMB\"."
    [ Security, "common"
    ; Listing, "listed:NYSE"
    ; Fund, "closed_end"
    ; Expiry, "2019-06-03T17:00"
    ; Price, "nav:0.98"
    ; Nav_reference, "date:2019-06-04"
    ; Size_shares, "4628000"
    ; Size_percent, "25"
    ];
  on
    "a defined expiration date"
    Original
    "The term \"Expiration Date\" means 5:00 p.m., Eastern Time, on May 17, 2019. The \
     purchase price of the Shares is 99% of their net asset value (NAV) as of the close \
     of regular trading on the NYSE on the first business day following the Expiration \
     Date. Birch High Income Trust (the \"Trust\") is a diversified, closed-end \
     management investment company. The Trust is offering to purchase up to 10% \
     (11,234,567) of its outstanding common shares of beneficial interest. The Trust's \
     common shares are listed on the New York Stock Exchange (NYSE: BHI)."
    [ Expiry, "2019-05-17T17:00"
    ; Price, "nav:0.99"
    ; Nav_reference, "day_after_expiry"
    ; Fund, "closed_end"
    ; Listing, "listed:NYSE"
    ; Size_percent, "10"
    ; Size_shares, "11234567"
    ];
  on
    "an unlisted partnership"
    Original
    "Cedar Private Credit Fund, L.P. (the \"Fund\") is registered under the 1940 Act as \
     a closed-end, non-diversified management investment company. The Fund seeks to \
     purchase up to 5% of the Fund's net assets in Interests at net asset value \
     calculated as of September 30, 2019. The Offer will remain open until 12:00 \
     midnight, Eastern Time, on August 29, 2019. There is no established trading market \
     for the Interests."
    [ Security, "units"
    ; Listing, "not_listed"
    ; Fund, "closed_end"
    ; Expiry, "2019-08-29T24:00"
    ];
  on
    "a result told per holder"
    Amendment
    "The Fund accepted 4,628,000 Shares, representing approximately 25% of its \
     outstanding Shares, for payment on June 7, 2019 at $10.23 per Share. A total of \
     12,345,678 Shares, or approximately 66.7% of the Fund's outstanding Shares, were \
     duly tendered. On a pro rata basis, approximately 37.5% of the Shares so tendered \
     by each tendering stockholder have been accepted for payment."
    [ Accepted, "4628000"; Tendered, "12345678"; Accept_rate, "0.375"; Size_percent, "?" ];
  on
    "a press release"
    Amendment
    "Birch High Income Trust today announced the final results of its cash tender offer. \
     The Trust has accepted 11,234,567 duly tendered and not withdrawn common shares. \
     Shares were accepted on the basis of a pro-ration factor of 23.456789%. 47,896,123 \
     shares were tendered."
    [ Accepted, "11234567"
    ; Tendered, "47896123"
    ; Accept_rate, "0.23456789"
    ; Result_stage, "final"
    ];
  on
    "will now expire"
    Amendment
    "The Offer had been scheduled to expire at 5:00 p.m. on May 17, 2019 and will now \
     expire at 5:00 p.m., Eastern time, on May 31, 2019."
    [ Expiry, "2019-05-31T17:00" ]
;;

(* {2 Amendments} *)

let refer =
  "This amends the Tender Offer Statement on Schedule TO originally filed on April 15, \
   2019. "
;;

let extensions () =
  let ext =
    amendment
      "2019-05-16"
      (refer
       ^ "The Fund has extended the offer, which was scheduled to expire at 5:00 p.m. on \
          May 17, 2019, until 5:00 p.m., New York City time, on June 14, 2019. To date \
          1,000,000 shares had been tendered.")
  in
  let e = one "extension" (world [ original (); ext ]) in
  equal "new expiry" "2019-06-14T17:00" (text e Expiry);
  equal "interim count is not a result" "?" (text e Tendered);
  equal
    "old expiry the day before"
    "2019-05-17T17:00"
    (Option.value ~default:"?" (E.value ~at:"2019-05-16T10:14:59" e Expiry));
  equal
    "new expiry from its second"
    "2019-06-14T17:00"
    (Option.value ~default:"?" (E.value ~at:"2019-05-16T10:15:00" e Expiry));
  let last_day =
    amendment
      "2019-05-17"
      (refer
       ^ "The Fund has extended the offer until 5:00 p.m., New York City time, on June \
          14, 2019. To date 1,000,000 shares had been tendered.")
  in
  equal
    "nor is a count in an extension filed on the last day"
    "?"
    (text (one "last day" (world [ original (); last_day ])) Tendered);
  let routine =
    amendment
      "2019-05-01"
      (refer ^ "The offer will expire at 5:00 p.m., New York City time, on May 24, 2019.")
  in
  let e = one "restated" (world [ original (); routine ]) in
  equal "an unexplained new date is not taken" "2019-05-17T17:00" (text e Expiry);
  check
    "and is reported"
    (List.exists (fun (a : E.abstention) -> a.why = "restated_differently") e.abstentions)
;;

let results () =
  let after body =
    one "result" (world [ original (); amendment "2019-05-20" (refer ^ body) ])
  in
  let e =
    after
      "The offer expired at 5:00 p.m. on May 17, 2019. Based on preliminary results, \
       5,000,000 common shares were properly tendered and not withdrawn. The Fund \
       accepted 2,500,000 shares for payment, a proration factor of 0.5."
  in
  equal "tendered" "5000000" (text e Tendered);
  equal "accepted" "2500000" (text e Accepted);
  equal "rate" "0.5" (text e Accept_rate);
  equal "stage" "preliminary" (text e Result_stage);
  let rate b = text (after b) Accept_rate in
  equal
    "percent"
    "0.453"
    (rate "The Fund purchased 45.3% of the shares properly tendered.");
  equal "all" "1" (rate "The Fund accepted for payment all shares properly tendered.");
  equal "factor without a unit" "?" (rate "The proration factor was 45.3.");
  equal
    "two roundings agree"
    "0.4532"
    (rate
       "The proration factor was 45.32%. The Fund accepted 45% of the shares tendered.");
  equal
    "two rates conflict"
    "?"
    (rate
       "The proration factor was 45.32%. The Fund accepted 55% of the shares tendered.");
  let e =
    one
      "final"
      (world
         [ original ()
         ; amendment
             "2019-05-20"
             (refer ^ "Preliminary results: the proration factor is 50%.")
         ; amendment "2019-05-24" (refer ^ "Final results: the proration factor is 48.1%.")
         ])
  in
  equal "final replaces preliminary" "0.481" (text e Accept_rate);
  equal
    "but not before it is out"
    "0.5"
    (Option.value ~default:"?" (E.value ~at:"2019-05-23T23:59:59" e Accept_rate));
  let e =
    one
      "past"
      (world
         [ plain
             (fund_text
                ~more:
                  "In its last tender offer the Fund accepted 40% of the shares tendered."
                ())
         ])
  in
  equal "an original has no result" "?" (text e Accept_rate)
;;

let cancellations () =
  let on label want body =
    let e = one label (world [ original (); amendment "2019-05-03" (refer ^ body) ]) in
    equal label want (text e Cancelled)
  in
  on "terminated" "yes" "The Fund has terminated the Offer.";
  on "passive" "yes" "The Offer has been withdrawn.";
  on "reserved right" "?" "The Fund may terminate the Offer if a condition is not met.";
  on "hypothetical" "?" "If the Fund has terminated the Offer, shares will be returned.";
  on "denied" "?" "The Fund has not terminated the Offer.";
  on "in May" "yes" "On May 2, 2019 the Fund announced that it has terminated the Offer.";
  on "an agreement" "?" "The Fund has terminated the investment advisory agreement.";
  let e =
    one
      "ended on time"
      (world
         [ original ()
         ; amendment
             "2019-05-20"
             (refer ^ "The offer was terminated at 5:00 p.m. on May 17, 2019.")
         ])
  in
  equal "ended on time" "?" (text e Cancelled)
;;

let count_events label want ?(orphans = 0) w =
  let o = run w in
  equal label (string_of_int want) (string_of_int (List.length o.events));
  equal
    (label ^ ", orphans")
    (string_of_int orphans)
    (string_of_int (List.length o.orphans));
  o
;;

let deduplication () =
  let first = original () in
  ignore
    (count_events
       "same statement filed twice"
       1
       (world [ first; original ~filed:"2019-04-16" () ]));
  let o =
    count_events
      "different terms while one is open"
      2
      (world
         [ first; original ~filed:"2019-04-22" ~t:{ terms with percent_nav = "99" } () ])
  in
  equal
    "the second is not counted as listed"
    "overlaps_open_offer"
    (reason (List.nth o.events 1));
  let next = { terms with expires = "November 15, 2019" } in
  let second = original ~filed:"2019-10-15" ~t:next () in
  let o =
    count_events
      "two offers in a year"
      2
      (world
         [ first
         ; second
         ; amendment
             "2019-11-18"
             "This amends the Schedule TO originally filed on October 15, 2019. The \
              proration factor is 30%."
         ])
  in
  equal
    "result joins the right offer"
    "? 0.3"
    (String.concat " " (List.map (fun e -> text e C.Accept_rate) o.events));
  ignore
    (count_events
       "a final amendment filed as an original"
       1
       (world
          [ first
          ; plain
              ~filed:"2019-05-20"
              (refer ^ "The offer expired at 5:00 p.m. on May 17, 2019.")
          ]));
  ignore
    (count_events
       "an amendment without its original"
       0
       ~orphans:1
       (world [ amendment "2019-05-20" (refer ^ "The offer expired on May 17, 2019.") ]));
  (* Common and preferred at once: the amendment says which it means. *)
  let preferred =
    plain
      ~filed:"2019-04-15"
      (fund_text
         ~offer:"offers to purchase up to 100% of its outstanding preferred shares"
         ~price:"at $25.00 per share"
         ())
  in
  let vague = amendment "2019-05-20" "The proration factor is 30%." in
  ignore
    (count_events
       "an amendment that could be either"
       2
       ~orphans:1
       (world [ first; preferred; vague ]));
  let clear =
    amendment
      "2019-05-20"
      "Results of the offer to purchase up to 25% of its outstanding common shares. The \
       proration factor is 30%."
  in
  ignore
    (count_events "an amendment that says which" 2 (world [ first; preferred; clear ]));
  (* An original that could not be read may be the one a bare amendment means. *)
  let lost =
    original ~filed:"2019-05-13" ~t:{ terms with expires = "June 14, 2019" } ()
  in
  let w = world [ first; lost; amendment "2019-06-17" "The proration factor is 30%." ] in
  let read = reader w in
  let o =
    E.build (issuers w) (fun a -> if a = lost.accession then Error E.Missing else read a)
  in
  equal
    "a bare amendment after a lost original"
    "1 1 ?"
    (Printf.sprintf
       "%d %d %s"
       (List.length o.events)
       (List.length o.orphans)
       (text (List.hd o.events) Accept_rate));
  (* Terms that could not be read are not proof that two statements are one. *)
  let vague =
    plain
      ~filed:"2019-04-16"
      "Invented Income Fund, Inc. makes an offer. The offer will expire at 5:00 p.m., \
       New York City time, on May 17, 2019."
  in
  let o = count_events "same date, terms unread" 2 (world [ first; vague ]) in
  equal "and it stays possible" "security_not_stated" (reason (List.nth o.events 1));
  (* One statement by two funds of a family is two events. *)
  let other : W.party = "0007000002", "INVENTED GROWTH FUND", None in
  let joint = { first with subjects = [ party; other ] } in
  let rows = row ~cik:"0007000002" "N-CSR" "2019-03-05" :: fund_rows in
  let o = count_events "one statement by two funds" 2 (world ~rows [ joint ]) in
  check
    "with different identities"
    (List.length (List.sort_uniq compare (List.map (fun (e : E.event) -> e.id) o.events))
     = 2);
  (* An adviser that files for its fund is indexed too, and has no event. *)
  let adviser : W.party = "0007000009", "HOUSE A ADVISERS", None in
  ignore
    (count_events
       "filed by the adviser"
       1
       (world [ { first with filers = [ adviser ] } ]))
;;

let clocks () =
  let usable ?accepted filed =
    let e = one "clock" (world [ original ?accepted ~filed () ]) in
    e.usable
  in
  equal "accepted in the day" "2019-04-15T10:15:00" (usable "2019-04-15");
  equal
    "accepted the evening before"
    "2019-04-15T06:00:00"
    (usable ~accepted:"20190412184500" "2019-04-15");
  equal "no acceptance time" "2019-04-16T00:00:00" (usable ~accepted:"" "2019-04-15");
  equal "summer" "2019-04-15T14:15:00Z" (Clock.to_utc "2019-04-15T10:15:00");
  equal "winter, next day" "2019-01-16T03:30:00Z" (Clock.to_utc "2019-01-15T22:30:00");
  equal "spring change" "2019-03-10T07:00:00Z" (Clock.to_utc "2019-03-10T03:00:00");
  let announce =
    filing ~form:"SC TO-C" "2019-03-20" [ "SC TO-C", "The Fund plans a tender offer." ]
  in
  let e = one "announced" (world [ announce; original () ]) in
  equal "announced first" "2019-03-20T10:15:00" (Option.value ~default:"?" e.announced);
  let o = run (world [ announce ]) in
  equal
    "announced and never made"
    "0 1"
    (Printf.sprintf "%d %d" (List.length o.events) o.announced_only)
;;

(* Cutting the input at an instant must give exactly what the full run says was known then. *)
let no_lookahead () =
  let w, _ = W.population ~seed:7 ~issuers:60 in
  let read = reader w in
  let is = issuers w in
  let all = E.build is read in
  let times =
    List.concat_map
      (fun (e : E.event) -> List.map (fun (h : E.entry) -> h.usable) e.history)
      all.events
    |> List.sort_uniq compare
  in
  let checked = ref 0 in
  List.iteri
    (fun i t ->
       if i mod 9 = 0
       then (
         let cut = E.build ~until:t is read in
         let known = List.filter (fun (e : E.event) -> e.usable <= t) all.events in
         equal
           ("events at " ^ t)
           (string_of_int (List.length known))
           (string_of_int (List.length cut.events));
         List.iter2
           (fun (a : E.event) b ->
              incr checked;
              check
                (a.id ^ " at " ^ t)
                (List.for_all (fun f -> E.value ~at:t a f = E.value b f) C.fields
                 && a.id = b.id
                 && a.group = b.group
                 && a.announced = b.announced))
           known
           cut.events))
    times;
  Printf.printf "  %d event states compared\n" !checked
;;

(* {2 Refusals} *)

let refused label f =
  match f () with
  | _ -> check (label ^ " refused") false
  | exception (Edgar_index.Refused m | Submission.Refused m) ->
    check
      (label ^ " does not repeat the input")
      (not (C.(fields) = [] || String.length m > 200))
;;

let refusals () =
  let scan rows =
    let path = save "master.idx" (W.index rows) in
    Edgar_index.scan path ignore
  in
  equal
    "last day before the window"
    "1"
    (string_of_int (scan [ row "SC TO-I" "2026-10-30" ]).rows);
  refused "index row in the window" (fun () -> scan [ row "SC TO-I" "2026-11-02" ]);
  let doc accepted filed () =
    read_filing (filing ~accepted ~form:"SC TO-I" filed (W.offer ~style:0 terms))
  in
  refused "document filed in the window" (doc "20261102101500" "2026-11-02");
  refused "document accepted in the window" (doc "20261101101500" "2026-10-30");
  refused "no header" (fun () -> Submission.read (save "x.txt" "<html>blocked</html>"));
  refused "no index header" (fun () ->
    Edgar_index.scan (save "y.idx" "<html>blocked</html>") ignore);
  let path =
    save
      "z.idx"
      (W.index [ row "SC TO-I" "2019-04-15" ]
       ^ "7|X|SC TO-I|2019-13-45|edgar/data/7/x.txt\n8|Y|4|nonsense\n")
  in
  let s = Edgar_index.scan path ignore in
  equal
    "malformed rows are counted"
    "1 2 1"
    (Printf.sprintf "%d %d %d" s.rows s.malformed (List.length s.malformed_tender));
  (* A document that is not the filing the index names. *)
  let f = original () in
  let w = world [ f ] in
  let other = original ~filed:"2019-04-16" () in
  let swap = Option.get (E.facts (read_filing other)) in
  let o = E.build (issuers w) (fun _ -> Ok swap) in
  equal
    "wrong document"
    "0 1"
    (Printf.sprintf "%d %d" (List.length o.events) (List.length o.unread))
;;

let normalization () =
  let on label want s = equal label want (Submission.plain_text s) in
  on "inline tags join" "98% of" "9<B>8</B>% of";
  on "blocks separate" "a b" "<P>a</P><P>b</P>";
  on "entities" "the \"Fund\" & Co" "the &#147;Fund&#148;&nbsp;&amp; Co";
  on "utf-8 quotes" "the \"Fund\"'s" "the \xE2\x80\x9CFund\xE2\x80\x9D\xE2\x80\x99s";
  on "comments and styles" "a b" "a<!-- 98% > x -->\n<style>b{c}</style><br>b";
  on "a bare sign" "x < 5" "x < 5";
  let path = save "gz.idx.gz" "" in
  let oc = Gzip.open_out path in
  let s =
    Bytes.of_string (W.index [ row "SC TO-I" "2019-04-15"; row "N-CSR" "2019-04-16" ])
  in
  Gzip.output oc s 0 (Bytes.length s);
  Gzip.close_out oc;
  equal "gzipped index" "2" (string_of_int (Edgar_index.scan path ignore).rows)
;;

(* A damaged file must be refused or read, never stop a long run. *)
let damage () =
  let rng = Random.State.make [| 4 |] in
  let w = world [ original () ] in
  let texts =
    List.map (fun style -> W.submission (original ~style ())) [ 0; 1; 2 ]
    @ [ W.submission (amendment "2019-05-20" (refer ^ "The proration factor is 30%.")) ]
  in
  let read = ref 0 in
  for i = 1 to 2000 do
    let s = Bytes.of_string (List.nth texts (i mod 4)) in
    for _ = 0 to Random.State.int rng 12 do
      let at = Random.State.int rng (Bytes.length s) in
      match Random.State.int rng 3 with
      | 0 -> Bytes.set s at (Char.chr (Random.State.int rng 256))
      | 1 -> Bytes.set s at "<>&;.%\n\"".[Random.State.int rng 8]
      | _ ->
        let n = min (Random.State.int rng 60) (Bytes.length s - at) in
        Bytes.fill s at n ' '
    done;
    let s =
      Bytes.sub_string
        s
        0
        (max 0 (Bytes.length s - if i mod 5 = 0 then Random.State.int rng 2000 else 0))
    in
    match E.facts (Submission.read (save "damaged.txt" s)) with
    | Some x ->
      incr read;
      ignore (E.build (issuers w) (fun _ -> Ok x))
    | None -> ()
    | exception Submission.Refused _ -> ()
    | exception e -> check (Printf.sprintf "damage %d: %s" i (Printexc.to_string e)) false
  done;
  check "most damaged files are still read" (!read > 1000)
;;

let coverage () =
  let c = Edgar_index.Coverage.create () in
  let rec fill d =
    if d <= "2019-03-29"
    then (
      if
        Clock.is_weekday d
        && (not (d >= "2019-02-11" && d <= "2019-02-13"))
        && d <> "2019-01-21"
      then Edgar_index.Coverage.add c d;
      fill (Clock.add_days d 1))
  in
  fill "2019-01-01";
  equal
    "a holiday is not a gap, three weekdays are"
    "2019-02-11/2019-02-13"
    (String.concat
       " "
       (List.map
          (fun (a, b) -> a ^ "/" ^ b)
          (Edgar_index.Coverage.gaps c ~from:"2019-01-01" ~until:"2019-03-29")))
;;

(* {2 The command} *)

let rec remove path =
  if Sys.is_directory path
  then (
    Array.iter (fun f -> remove (Filename.concat path f)) (Sys.readdir path);
    Sys.rmdir path)
  else Sys.remove path
;;

let fresh name =
  let path = Filename.concat temp name in
  if Sys.file_exists path then remove path;
  path
;;

let read_file path = In_channel.with_open_bin path In_channel.input_all
let program = Filename.concat (Filename.dirname Sys.executable_name) "mmtender.exe"

let verdicts () =
  let on label want ~certain ~possible ~complete =
    check label (want = Tender_report.verdict ~threshold:200 ~certain ~possible ~complete)
  in
  on "200 is enough" Tender_report.Reached ~certain:200 ~possible:200 ~complete:true;
  on "199 and no doubt" Below ~certain:199 ~possible:199 ~complete:true;
  on "199 and one doubt" Undecided ~certain:199 ~possible:200 ~complete:true;
  on "199 with a gap in the index" Undecided ~certain:199 ~possible:199 ~complete:false;
  on "a gap cannot undo 200" Reached ~certain:200 ~possible:250 ~complete:false
;;

let command () =
  let w, truth = W.population ~seed:11 ~issuers:150 in
  let rec daily d acc =
    if d > "2026-10-30"
    then acc
    else
      daily
        (Clock.next_weekday d)
        (("0000000042", "UNRELATED CO", "8-K", d, "0000000042-20-000001") :: acc)
  in
  let dir = fresh "world" in
  W.write ~dir { w with rows = daily "2014-10-01" w.rows };
  let index = Filename.concat dir "index"
  and docs = Filename.concat dir "docs" in
  let run ?(index = index) name args =
    let out = fresh name in
    let code =
      Sys.command
        (Filename.quote_command
           program
           ~stdout:Filename.null
           ~stderr:Filename.null
           (args @ [ "--out"; out; index ]))
    in
    code, out
  in
  let code, a = run "a" [ "count"; "--docs"; docs; "--synthetic" ] in
  equal "exit" "0" (string_of_int code);
  let _, b = run "b" [ "count"; "--docs"; docs; "--synthetic" ] in
  Array.iter
    (fun f ->
       check
         ("same bytes twice: " ^ f)
         (read_file (Filename.concat a f) = read_file (Filename.concat b f)))
    (Sys.readdir a);
  let json dir f = Yojson.Safe.from_file (Filename.concat dir f) in
  let int k j = Yojson.Safe.Util.(to_int (member k j)) in
  let planted k = List.length (List.filter (fun (t : W.truth) -> t.kind = k) truth) in
  let s = json a "summary.json" in
  equal
    "certain"
    (string_of_int (planted "listed_closed_end_fund"))
    (string_of_int (int "certain" s));
  equal
    "possible"
    (string_of_int (planted "listed_closed_end_fund" + planted "unresolved"))
    (string_of_int (int "possible_at_most" s));
  (* Taking a document away moves an offer from certain to possible, never out of sight. *)
  let listed = List.find (fun (t : W.truth) -> t.kind = "listed_closed_end_fund") truth in
  let accession = String.sub listed.event 0 20 in
  Sys.remove (Filename.concat docs (accession ^ ".txt"));
  let _, c = run "c" [ "count"; "--docs"; docs; "--synthetic" ] in
  let t = json c "summary.json" in
  check
    "one document lost"
    (int "certain" t <= int "certain" s
     && int "possible_at_most" t >= int "possible_at_most" s);
  let code, _ = run "p" [ "plan" ] in
  equal "plan" "0" (string_of_int code);
  let code =
    Sys.command
      (Filename.quote_command
         program
         ~stdout:Filename.null
         ~stderr:Filename.null
         [ "plan"; "--out"; a; index ])
  in
  equal "an output directory in use is refused" "2" (string_of_int code);
  let late = save "late.idx" (W.index [ row "SC TO-I" "2026-11-02" ]) in
  let code, out = run ~index:late "late" [ "plan" ] in
  equal
    "the window is refused"
    "2 false"
    (Printf.sprintf "%d %b" code (Sys.file_exists out));
  (* Pilot reads gzipped selected filings and emits only allowlisted flags. *)
  let gz_dir = fresh "pilot_gz" in
  let gz_docs = Filename.concat gz_dir "docs"
  and gz_out = Filename.concat gz_dir "out" in
  Sys.mkdir gz_dir 0o755;
  Sys.mkdir gz_docs 0o755;
  let f = original () in
  let gz_idx = Filename.concat gz_dir "master.idx" in
  Out_channel.with_open_bin gz_idx (fun oc ->
    output_string oc (W.index (fund_rows @ W.rows_of f)));
  let gz_path = Filename.concat gz_docs (f.accession ^ ".txt.gz") in
  let oc = Gzip.open_out gz_path in
  let body = Bytes.of_string (W.submission f) in
  Gzip.output oc body 0 (Bytes.length body);
  Gzip.close_out oc;
  let code =
    Sys.command
      (Filename.quote_command
         program
         ~stdout:Filename.null
         ~stderr:Filename.null
         [ "pilot"; "--docs"; gz_docs; "--out"; gz_out; gz_idx ])
  in
  equal "pilot gzip exit" "0" (string_of_int code);
  let pilot_tsv = read_file (Filename.concat gz_out "pilot.tsv") in
  let pilot_json = json gz_out "pilot.json" in
  equal "pilot gzip selected" "1" (string_of_int (int "selected_accessions" pilot_json));
  let expected_row =
    String.concat
      "\t"
      [ f.accession
      ; "ok"
      ; "tender_original"
      ; "match"
      ; "matched"
      ; "present"
      ; "common"
      ; "closed_end"
      ; "listed"
      ; "listed_closed_end_fund"
      ; "stated"
      ; "nav_formula"
      ; "percent"
      ; "pro_rata"
      ; "none"
      ]
  in
  equal "pilot gzip row" expected_row (List.nth (String.split_on_char '\n' pilot_tsv) 1)
;;

let cases =
  [ "styles", styles
  ; "population", population
  ; "groups", groups
  ; "index_evidence", index_evidence
  ; "prices", prices
  ; "expiries", expiries
  ; "sizes", sizes
  ; "proration_rules", proration_rules
  ; "odd_lot_priority", odd_lot_priority
  ; "wording", wording
  ; "extensions", extensions
  ; "results", results
  ; "cancellations", cancellations
  ; "deduplication", deduplication
  ; "clocks", clocks
  ; "no_lookahead", no_lookahead
  ; "refusals", refusals
  ; "normalization", normalization
  ; "damage", damage
  ; "coverage", coverage
  ; "verdicts", verdicts
  ; "command", command
  ]
;;

let () =
  let wanted = List.tl (Array.to_list Sys.argv) in
  match List.filter (fun n -> not (List.mem_assoc n cases)) wanted with
  | _ :: _ ->
    prerr_endline ("cases: " ^ String.concat " " (List.map fst cases));
    exit 2
  | [] ->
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

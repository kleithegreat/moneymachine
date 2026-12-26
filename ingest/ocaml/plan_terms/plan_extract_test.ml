(* Clause extraction on invented plans written with the rules in view. The independent set is
   ../plan_eval. *)

module T = Plan_terms.Plan_text
module X = Plan_terms.Plan_extract
open Support

let value fields n =
  match List.find_opt (fun (f : X.field) -> f.name = n) fields with
  | Some f -> f.value
  | None -> "-"
;;

let case name text expected =
  let t = T.of_string text in
  let fields = X.run t in
  List.iter
    (fun (n, v) ->
       let got = value fields n in
       expect (Printf.sprintf "%s: %s = %s (got %s)" name n v got) (got = v))
    expected;
  (* Whatever is stated points at raw bytes that fold back to the quoted clause. *)
  List.iter
    (fun (f : X.field) ->
       if
         X.default f.name <> Some f.value
         && f.value <> "abstain_silent"
         && f.value <> "other"
       then expect (Printf.sprintf "%s: %s has a clause" name f.name) (f.evidence <> []);
       List.iter
         (fun e ->
            let r = T.raw_span t e in
            expect
              (Printf.sprintf "%s: %s folds back" name f.name)
              (T.squeeze (T.sub t e) = T.text_at t r))
         f.evidence)
    fields
;;

let fund_switch =
  "Dividend Reinvestment Plan\n\n\
   Unless a shareholder elects to receive cash, all dividends will be automatically \
   reinvested by Harbor Trust, as agent (the \"Plan Agent\").\n\n\
   If, on the payment date, the market price per share plus estimated brokerage \
   commissions is equal to or greater than the net asset value per share, the Plan Agent \
   will invest the dividend in newly issued shares on behalf of the participants. The \
   number of newly issued shares will be determined by dividing the dollar amount of the \
   dividend by the greater of the net asset value per share or 95% of the market price \
   per share. If the net asset value per share is greater than the market price, the \
   Plan Agent will invest the dividend in shares acquired in open-market purchases. The \
   Plan Agent will have until the last business day before the next ex-dividend date or \
   30 days after the payment date, whichever is sooner, to invest the dividend in \
   open-market purchases. If the Plan Agent is unable to invest the full dividend amount \
   in open-market purchases, it may invest the uninvested portion in newly issued \
   shares.\n\n\
   The Fund reserves the right to amend or terminate the Plan upon 60 days' notice to \
   participants.\n\n\
   These terms are effective as of March 1, 2021.\n"
;;

let () =
  case
    "listed fund"
    fund_switch
    [ "doc_class", "plan"
    ; "source", "switch"
    ; "below_nav", "market"
    ; "at_nav", "issue"
    ; "above_nav", "issue"
    ; "switch_line_pct", "100"
    ; "remainder", "issue"
    ; "effective_date", "2021-03-01"
    ; "applies_to", "not_stated"
    ; "discount_pct", "0-5"
    ; "window_days", "?..30"
    ; "enrollment", "automatic"
    ; "notice_days", "60"
    ];
  case
    "always market"
    "The Bank offers a Dividend Reinvestment Plan. Shareholders must enroll by \
     completing an authorization form. All shares purchased under the Plan will be \
     purchased by the Administrator in the open market. The Company will not issue new \
     shares for the Plan. The Administrator has sole discretion as to the time and price \
     of purchases. Purchases will begin on the payment date and will be completed no \
     later than 10 business days after the payment date."
    [ "source", "market"
    ; "enrollment", "opt_in"
    ; "agent_discretion", "yes"
    ; "window_days", "0..10b"
    ; "effective_date", "not_stated"
    ];
  case
    "optional cash differs"
    "Dividend Reinvestment and Stock Purchase Plan.\n\n\
     Shares acquired with reinvested dividends will be newly issued shares purchased \
     directly from the Company at a discount of 3% to the average market price. Shares \
     acquired with optional cash payments will be purchased in the open market without \
     any discount."
    [ "source", "issue"; "discount_pct", "3" ];
  case
    "choice"
    "Our Dividend Reinvestment Plan lets you reinvest dividends. Shares purchased under \
     the plan will be, at our option, newly issued shares, treasury shares or shares \
     purchased in the open market by the plan administrator."
    [ "source", "abstain_choice" ];
  case
    "choice, in use now"
    "Our Dividend Reinvestment Plan lets you reinvest dividends. Shares for the plan may \
     be newly issued or purchased in the open market, at our election. Currently, shares \
     for the plan are being purchased in the open market."
    [ "source", "market_for_now" ];
  case
    "buyback is not a plan source"
    "The Company has a dividend reinvestment plan. Holders are enrolled automatically \
     unless they ask for cash. The Plan Agent credits each participant after every \
     dividend. Under the share repurchase program, the Company purchases its shares in \
     the open market from time to time."
    [ "source", "abstain_silent" ];
  case
    "history"
    "Dividend Reinvestment Plan. Until January 1, 2019, plan shares were purchased in \
     the open market. Dividends reinvested under the Plan are now satisfied with newly \
     issued shares."
    [ "source", "issue" ];
  case
    "conflict"
    "Dividend Reinvestment Plan. Dividends will be reinvested in shares purchased in the \
     open market. Section 9. Dividends will be reinvested only in newly issued shares."
    [ "source", "abstain_conflict" ];
  case
    "right to depart"
    "Under our dividend reinvestment plan, dividends are reinvested unless you opt out. \
     If our shares are trading at or above net asset value, we will issue new shares. If \
     our shares are trading below net asset value, the plan administrator will purchase \
     shares in the open market. However, we reserve the right to issue new shares even \
     if our shares trade below net asset value."
    [ "source", "switch"; "below_nav", "open"; "above_nav", "issue"; "at_nav", "issue" ];
  case
    "postposed and lower line"
    "Dividend Reinvestment Plan. The Plan Agent will purchase shares in the open market \
     if the market price is less than 98% of net asset value, and will use newly issued \
     shares if the market price is equal to or greater than 98% of net asset value."
    [ "source", "switch"
    ; "below_nav", "market"
    ; "above_nav", "issue"
    ; "at_nav", "issue"
    ; "switch_line_pct", "98"
    ];
  case
    "amendment"
    "AMENDMENT NO. 2 TO THE DIVIDEND REINVESTMENT PLAN\n\n\
     Section 4 of the Plan is hereby amended by deleting \"newly issued shares\" and \
     replacing it with \"shares purchased in the open market\". Dividends will be \
     reinvested accordingly. This amendment is effective for dividends payable after \
     March 31, 2022. All other terms of the Plan remain unchanged."
    [ "doc_class", "amendment"
    ; "effective_date", "2022-04-01"
    ; "applies_to", "payment"
    ; "other_terms", "unchanged"
    ];
  case
    "ended"
    "The Board has terminated the Dividend Reinvestment Plan effective June 30, 2020. \
     Dividends will be paid in cash."
    [ "doc_class", "termination"; "effective_date", "2020-06-30" ];
  case
    "html"
    "<html><body><p>Dividend&nbsp;Reinvestment Plan</p><div style=\"display: \
     none\">Dividends will be reinvested in newly issued shares.</div><p>Dividends will \
     be reinvested by the Plan Agent in <b>open&#8209;market</b> purchases. About 6.2% \
     of the Fund&#8217;s outstanding shares participate in the Plan.</p></body></html>"
    [ "source", "market"; "participation_pct", "6.2 shares" ];
  case
    "wrapped lines and a page break"
    "Dividend Reinvestment Plan\n\n\
     Dividends will be reinvested by the Plan Agent in shares purchased in the open-\n\
     market, and participants will be credited\n\n\
     - 12 -\n\n\
     with whole and fractional shares.\n"
    [ "source", "market" ];
  case
    "not a plan"
    "The Company declared a dividend of $0.20 per share."
    [ "doc_class", "other"; "source", "-" ];
  case
    "premium and discount terms"
    "Automatic Dividend Reinvestment Plan. The Fund's Plan Agent serves as agent for \
     shareholders. Whenever the Fund declares a dividend, non-participants will receive \
     cash and participants will receive the equivalent in common shares. The shares will \
     be acquired by the Plan Agent through either (i) receipt of additional unissued but \
     authorized shares from the Fund (\"newly issued shares\") or (ii) purchase of \
     outstanding shares on the open market (\"open-market purchases\") on the New York \
     Stock Exchange or elsewhere. If, on the payment date, the net asset value per share \
     is equal to or less than the market price per share plus estimated brokerage \
     commissions (a \"market premium\"), the Plan Agent will invest the dividend amount \
     in newly issued shares on behalf of the participants. If, on the payment date, the \
     net asset value per share is greater than the market value (a \"market discount\"), \
     the Plan Agent will invest the dividend amount in shares acquired on behalf of the \
     participants in open-market purchases. If, before the Plan Agent has completed its \
     open-market purchases, the market price exceeds the net asset value per share, the \
     average price paid by the Plan Agent may exceed the net asset value."
    [ "source", "switch"; "below_nav", "market"; "above_nav", "issue"; "at_nav", "issue" ];
  case
    "business development company"
    "We have adopted a dividend reinvestment plan that provides for reinvestment of our \
     distributions on behalf of our stockholders, unless a stockholder elects to receive \
     cash. No action is required on the part of a registered stockholder to have their \
     cash dividend reinvested. We intend to use primarily newly issued shares to \
     implement the plan, whether our shares are trading at a premium or at a discount to \
     net asset value. However, we reserve the right to purchase shares in the open \
     market in connection with our implementation of the plan."
    [ "source", "issue_for_now"; "enrollment", "automatic" ];
  case
    "operating company, choice with a notice"
    "Direct Stock Purchase and Dividend Reinvestment Plan. Q. What is the source of \
     shares purchased under the Plan? A. Shares purchased for participants will be \
     either newly issued shares, shares held in our treasury or, at our option, shares \
     purchased in the open market by the independent agent. As of the date of this \
     prospectus, shares purchased with reinvested dividends are being purchased in the \
     open market. We may change the source of shares at any time without notice."
    [ "source", "market_for_now" ];
  case
    "fees and pricing only"
    "Dividend Reinvestment Plan. You are enrolled automatically. The price of shares \
     purchased in the open market will be the weighted average price paid. The price of \
     newly issued shares will be the closing price. Participants pay a commission on \
     open market purchases."
    [ "source", "abstain_unclear" ];
  case
    "otherwise"
    "Dividend Reinvestment Plan. When the market price of the common stock exceeds its \
     net asset value, dividends will be reinvested in newly issued shares; otherwise, \
     the Agent will buy the shares in the open market."
    [ "source", "switch"
    ; "below_nav", "market"
    ; "at_nav", "market"
    ; "above_nav", "issue"
    ];
  case
    "inverted"
    "Dividend Reinvestment Plan. If the shares trade at a discount to net asset value on \
     the payment date, the Fund will issue new shares. If the shares trade at a premium \
     to net asset value, the Agent will purchase shares on the open market."
    [ "source", "switch"; "below_nav", "issue"; "at_nav", "open"; "above_nav", "market" ];
  case
    "general rule with an exception"
    "Dividend Reinvestment Plan. The Agent will purchase shares in the open market for \
     participants. If the market price is above net asset value on the valuation date, \
     however, participants will instead be issued new shares by the Fund."
    [ "source", "switch"; "below_nav", "market"; "above_nav", "issue" ];
  case
    "both sides one source"
    "Dividend Reinvestment Plan. The Agent will buy shares in the open market whether \
     the market price is above or below net asset value."
    [ "source", "market" ];
  case
    "window around the payment date"
    "Dividend Reinvestment Plan. The administrator will purchase shares in the open \
     market beginning not more than five business days before the dividend payment date \
     and ending no later than 30 days after the payment date."
    [ "source", "market"; "window_days", "-5b..30" ];
  (* Written after the first scored run, for the kinds of wording it missed. *)
  case
    "distance from NAV"
    "Dividend Reinvestment Plan. If the shares trade at a discount of at least 3% to net \
     asset value on the payment date, the Agent buys them on the exchange. Otherwise the \
     Fund issues new shares."
    [ "source", "switch"
    ; "switch_line_pct", "97"
    ; "below_nav", "market"
    ; "at_nav", "market"
    ; "above_nav", "issue"
    ];
  case
    "one-sided premium"
    "Dividend Reinvestment Plan. When the stock is quoted at more than a 4% premium to \
     its net asset value, holders receive newly issued stock from the Corporation. In \
     all other cases the bank purchases stock in the open market."
    [ "source", "switch"
    ; "switch_line_pct", "104"
    ; "above_nav", "issue"
    ; "at_nav", "market"
    ; "below_nav", "market"
    ];
  case
    "a captioned rule"
    "Dividend Reinvestment Plan. How dividends are invested. (a) Net asset value above \
     the market price. The Agent buys shares on the open market. (b) Net asset value \
     equal to or below the market price. The Trust issues new shares."
    [ "source", "switch"; "below_nav", "market"; "at_nav", "issue"; "above_nav", "issue" ];
  case
    "table cells"
    "<html><p>Dividend Reinvestment Plan</p><p>The closing price decides the source of \
     shares.</p><table><tr><td>Above net asset value</td><td>New shares from the \
     Fund</td></tr><tr><td>Net asset value or lower</td><td>Shares bought in the open \
     market</td></tr></table></html>"
    [ "source", "switch"
    ; "above_nav", "issue"
    ; "at_nav", "market"
    ; "below_nav", "market"
    ];
  case
    "unless"
    "Dividend Reinvestment Plan. No new shares will be issued to participants unless the \
     market price is at or above net asset value. In any other case the Agent buys in \
     the open market."
    [ "source", "switch"; "above_nav", "issue"; "at_nav", "issue"; "below_nav", "market" ];
  case
    "allowed, not required"
    "Dividend Reinvestment Plan. If the market price is above net asset value, the Fund \
     may issue new shares to participants. If the market price is below net asset value, \
     the Agent will buy shares in the open market."
    [ "source", "switch"; "above_nav", "open"; "below_nav", "market" ];
  case
    "free either way"
    "Dividend Reinvestment Plan. The Company may use new shares or have the agent buy in \
     the open market. It is free to issue new shares when the price is under net asset \
     value and free to buy in the market when the price is above net asset value."
    [ "source", "abstain_choice" ];
  case
    "denied twice"
    "Dividend Reinvestment Plan. In no event will the Agent buy shares on any exchange \
     for participants. The Company supplies them from its treasury."
    [ "source", "issue" ];
  case
    "delivers none"
    "Dividend Reinvestment Plan. The Company provides no shares for the Plan. The Agent \
     goes into the market on each payment date and buys what participants need."
    [ "source", "market" ];
  case
    "past years"
    "Dividend Reinvestment Plan. In 2018 and 2019 we issued 20,000 and 31,000 shares \
     under the plan. Dividends are reinvested in shares that the administrator buys on \
     the New York Stock Exchange."
    [ "source", "market" ];
  case
    "extra money"
    "Dividend Reinvestment Plan. The Fund issues new shares for all reinvested \
     dividends. You may also send in $50 to $2,000 each month. Those contributions are \
     always used to buy shares on the exchange."
    [ "source", "issue" ];
  case
    "switched back"
    "Dividend Reinvestment Plan. The Company has elected to use treasury shares for \
     reinvested dividends. The Company retains the right to elect open market purchases \
     again."
    [ "source", "issue_for_now" ];
  case
    "windows"
    "Dividend Reinvestment Plan. The Agent buys shares on the open market. Buying starts \
     on the second business day after the payment date and must end by the 25th day \
     after it. The Agent has no authority to vary the timing of its orders."
    [ "window_days", "2b..25"; "agent_discretion", "no" ];
  case
    "window within"
    "Dividend Reinvestment Plan. The broker buys the shares on the exchange within eight \
     trading days after the payment date and picks the times at which it buys."
    [ "window_days", "0..8b"; "agent_discretion", "yes" ];
  case
    "restated with an older date"
    "Amended and Restated Dividend Reinvestment Plan. The plan first took effect on May \
     1, 2012. This restatement takes effect on the first day of June 2020. Dividends are \
     reinvested in newly issued shares."
    [ "doc_class", "plan"; "effective_date", "2020-06-01" ];
  case
    "suspension"
    "The Directors voted to suspend the Company's Dividend Reinvestment Plan. The \
     suspension applies to dividends with a record date on or after May 5, 2020, which \
     will be paid in cash."
    [ "doc_class", "termination"; "effective_date", "2020-05-05"; "applies_to", "record" ];
  case
    "supplement"
    "This supplement describes an amendment to our Dividend Reinvestment Plan. With \
     effect from August 1, 2019, shares for reinvested dividends are bought on the \
     exchange. The rest of the plan stays as it is."
    [ "doc_class", "amendment"
    ; "source", "market"
    ; "effective_date", "2019-08-01"
    ; "other_terms", "unchanged"
    ];
  case
    "price terms"
    "Dividend Reinvestment Plan. To join, return the enclosed enrollment card. The \
     Company issues the shares at the average closing price for the five days before the \
     payment date, less 2.5%. The Company may change the Plan on 20 days' notice."
    [ "enrollment", "opt_in"
    ; "discount_pct", "2.5"
    ; "notice_days", "20"
    ; "source", "issue"
    ];
  (* From the desktop review of December 26: each was read as an unconditional purchase, or with the
     sides the wrong way round. *)
  let excepted name text = case name ("Dividend Reinvestment Plan. " ^ text) in
  excepted
    "except when above, when"
    "The Agent buys shares in the open market for participants, except when the market \
     price is above net asset value, when the Fund issues new shares."
    [ "source", "switch"
    ; "below_nav", "market"
    ; "at_nav", "market"
    ; "above_nav", "issue"
    ];
  excepted
    "except that ... if"
    "Dividends are reinvested in shares bought in the open market, except that the Fund \
     issues new shares if the market price is above net asset value."
    [ "source", "switch"
    ; "below_nav", "market"
    ; "at_nav", "market"
    ; "above_nav", "issue"
    ];
  excepted
    "except above"
    "Dividends are reinvested in shares purchased on the open market except above net \
     asset value, when the Fund issues new shares."
    [ "source", "switch"
    ; "below_nav", "market"
    ; "at_nav", "market"
    ; "above_nav", "issue"
    ];
  excepted
    "except, then in that case"
    "The Plan Agent will purchase shares in the open market except when the shares are \
     trading at a premium to net asset value. In that case the Fund will issue new \
     shares."
    [ "source", "switch"
    ; "below_nav", "market"
    ; "at_nav", "market"
    ; "above_nav", "issue"
    ];
  excepted
    "exception first"
    "Except when the shares trade above net asset value, in which case the Fund issues \
     new shares, the Agent buys in the open market."
    [ "source", "switch"
    ; "below_nav", "market"
    ; "at_nav", "market"
    ; "above_nav", "issue"
    ];
  excepted
    "exception from issue"
    "The Fund issues new shares for all dividends, save when the market price is less \
     than net asset value, when the Agent buys on the exchange."
    [ "source", "switch"; "below_nav", "market"; "at_nav", "issue"; "above_nav", "issue" ];
  excepted
    "exception with nothing in its place"
    "The Agent buys shares in the open market except when the market price is above net \
     asset value."
    [ "source", "switch"; "below_nav", "market"; "at_nav", "market"; "above_nav", "open" ];
  excepted
    "exception that isn't a price test"
    "The Agent buys shares in the open market, except for dividends that the Board \
     decides to satisfy otherwise."
    [ "source", "abstain_unclear" ];
  excepted
    "a holder's exception"
    "Dividends are reinvested in shares bought in the open market, except for holders \
     who have asked for cash."
    [ "source", "market" ];
  excepted
    "a price test in no known form"
    "The Agent buys shares in the open market on dates with a market price below net \
     asset value."
    [ "source", "abstain_unclear" ];
  List.iter
    (fun (name, text) ->
       case
         name
         ("Amendment No. 1 to the Dividend Reinvestment Plan. "
          ^ text
          ^ " All other terms of the Plan remain unchanged.")
         [ "doc_class", "amendment"
         ; "source", "abstain_silent"
         ; "other_terms", "unchanged"
         ])
    [ ( "commission only"
      , "The commission on shares purchased in the open market is reduced to $0.03 per \
         share." )
    ; ( "commission charged for purchases"
      , "Effective June 1, 2025, the brokerage commission charged for open market \
         purchases will be $0.02 per share." )
    ; ( "commission for each share"
      , "Participants will pay a commission of 5 cents for each share that the Agent \
         purchases in the open market." )
    ];
  excepted
    "except as described below"
    "Dividends are reinvested in shares bought in the open market except as described \
     below. If the price is above net asset value the Fund issues new shares."
    [ "source", "switch"; "below_nav", "market"; "above_nav", "issue" ];
  excepted
    "a NAV condition that isn't understood"
    "Dividends are reinvested in shares bought in the open market. If net asset value \
     has been passed on that date the Fund issues new shares."
    [ "source", "abstain_unclear" ];
  excepted
    "equality unstated"
    "If the market price is above net asset value, the Fund will issue new shares. If \
     the market price is below net asset value, the Agent will buy shares in the open \
     market. Open market purchases will be made within 30 days after the payment date."
    [ "source", "switch"; "below_nav", "market"; "at_nav", "open"; "above_nav", "issue" ];
  excepted
    "equality unstated beside a plain sentence"
    "When shares trade above net asset value, the Fund issues new shares. When they \
     trade below net asset value, the Agent buys in the open market. The Agent will buy \
     the shares on the exchange within 30 days after the payment date."
    [ "source", "switch"; "below_nav", "market"; "at_nav", "open"; "above_nav", "issue" ];
  (match T.of_string (String.make (T.max_bytes + 1) 'a') with
   | _ -> expect "oversized document refused" false
   | exception T.Refused _ -> expect "oversized document refused" true);
  finish ()
;;

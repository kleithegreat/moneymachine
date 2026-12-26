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
            let slice = String.sub t.raw r.start (r.stop - r.start) in
            expect
              (Printf.sprintf "%s: %s folds back" name f.name)
              (T.squeeze (T.sub t e) = T.fold ~html:t.html slice))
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
  (match T.of_string (String.make (T.max_bytes + 1) 'a') with
   | _ -> expect "oversized document refused" false
   | exception T.Refused _ -> expect "oversized document refused" true);
  finish ()
;;

# Dividend plan audit · 100 documents

**Status: protocol only, NOT RUN.** It tests the first claim of [24D](wave24/24d-dividend-reinvestment.md): that plan documents say where reinvested shares come from. It reads filings, never prices or returns. The programs are described in [dividend plan sources](../systems/dividend-plans.md).

## Reading guide

Two people read each document without seeing the program's answers or each other's. The same guide defined the [synthetic evaluation set](../systems/dividend-plans.md#synthetic-evaluation).

Record one row per field: `doc_id`, `field`, `value`, `quote`. The quote is copied exactly from the document and is the shortest passage that settles the value. Leave out a field that has its default value. Any field whose statements compete takes `unclear`, except `source`, which has its own values. Read only what the document says. Outside knowledge of the issuer, or of how such plans usually work, is not evidence.

**Every field is about reinvested cash dividends.** Terms for optional cash purchases, initial purchases, sales of plan shares, the issuer's own buyback program or a public offering never fill a field. A statement that covers "all shares purchased under the plan" does.

| Field | Values | Default |
|---|---|---|
| `doc_class` | `plan`: states the terms of a dividend reinvestment plan, in full or as a description in a report. `amendment`: changes some terms of a plan. `termination`: ends or suspends reinvestment. `other`: none of these, including a document that only mentions a plan | none, always record |
| `source` | See the next table | none, always record unless `doc_class` is `other` |
| `below_nav`, `at_nav`, `above_nav` | Only when `source` is `switch`. Where shares come from when the market price is below, equal to or above the switching line: `market`, `issue`, or `open` if the text leaves that side to someone's choice or doesn't say | none |
| `switch_line_pct` | Only for `switch`. The price at which the source changes, as a percentage of net asset value (NAV) | `100` |
| `remainder` | What happens to money the agent couldn't spend in the market in time: `issue`, `cash` (paid out) or `carry` (held for the next purchase) | `not_stated` |
| `effective_date` | The day this version of the terms starts, `YYYY-MM-DD`. "After March 31" starts on April 1. Not the date of the filing, the prospectus or an earlier version. `unclear` if two dates compete or it depends on an event | `not_stated` |
| `applies_to` | If the text ties the start to a dividend's `payment`, `record` or `declared` date | `not_stated` |
| `discount_pct` | Discount to the market price on reinvested dividends. `0` if the text says there is none, `3` for a fixed 3%, `0-5` for a range. "The greater of NAV or 95% of the market price" is `0-5`. A discount given only on issued shares counts | `not_stated` |
| `window_days` | First and last day for market purchases, in days after the payment date: `-5..30`, or `?..30` if only the end is given. Add `b` to a number of business or trading days: `-5b..30`, `0..10b`. "Within 30 days after" is `0..30`. If the text gives the earlier of two ends, record the one stated in days | `not_stated` |
| `agent_discretion` | `yes` if the agent or broker decides when, or at what price, to buy in the market. `no` if the text rules that out | `not_stated` |
| `enrollment` | `automatic` if holders are in unless they opt out, `opt_in` if they must join | `not_stated` |
| `participation_pct` | Share enrolled, with its base: `6.2 shares` or `41 holders` | `not_stated` |
| `notice_days` | Days of notice promised before the plan is changed or ended | `not_stated` |
| `other_terms` | `unchanged` if an amendment says that the terms it doesn't mention stay in force | `not_stated` |

| `source` | When |
|---|---|
| `market` | Shares are bought in the market. A new issue used only for an unfilled remainder doesn't change this |
| `issue` | Shares come from the issuer, newly issued or from treasury |
| `switch` | The text names a test of price against NAV that decides between the two |
| `market_for_now`, `issue_for_now` | The issuer or agent may choose, and the text says which one is in use now |
| `abstain_choice` | The issuer or agent may choose, and the text doesn't say which one is in use |
| `abstain_conflict` | Two statements in force at once can't both be true |
| `abstain_silent` | Nothing says where the shares for reinvested dividends come from |
| `abstain_unclear` | Something bears on the source but doesn't settle it, and no line above fits |

A statement about the past ("until 2019, shares were bought in the market") is not a term. Neither is a fee clause that only mentions market purchases. A hedge such as "primarily" or "generally" with one source and no named alternative counts as that source. A right to depart from a switching rule makes the side it covers `open`.

### Which version governs a dividend

These rules decide the answer for one dividend at one decision time: `market`, `issue`, `cash` (reinvestment had ended) or `abstain`.

1. Only documents accepted by the SEC at or before the decision count.
2. A document governs from its effective date. The one with the latest effective date that isn't after the dividend's date governs. That date is the one named by `applies_to`. When none is named, both the record date and the payment date must give the same version, or the answer is `abstain`.
3. A document without a clear effective date never governs. If one accepted after the governing document (and by the decision) states a different `source`, the answer is `abstain`.
4. Two documents with the same effective date and different sources give `abstain`.
5. An amendment that doesn't mention the source keeps the earlier source only if `other_terms` is `unchanged`. Otherwise the answer is `abstain`.
6. `market_for_now` and `issue_for_now` settle dividends paid up to the day the document was accepted. After that the answer is `abstain`.
7. For `switch`, the side comes from the last NAV and price comparison that was public at the decision. Without one the answer is `abstain`. A side marked `open` gives `abstain`.
8. No governing document gives `abstain`.

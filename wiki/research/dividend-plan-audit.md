# Dividend plan audit · 100 documents

**Status: protocol only, NOT RUN.** It tests the first claim of [24D](wave24/24d-dividend-reinvestment.md): that plan documents say where reinvested shares come from. It reads filings, never prices or returns. The programs are described in [dividend plan sources](../systems/dividend-plans.md).

## What it decides

Two versions of the idea can end here, without a price. **Every cut-off is provisional**: they come from the Wave 24 memo or are my proposals, and none is registered.

| Question | Ends the idea | Goes on to the next gate | Otherwise |
|---|---|---|---|
| **General:** do plans name their share source? | Under half of the plan documents, even counting those that only say what is used now | At least half without counting those | Not settled |
| **Switching:** do enough funds switch, and buy a lot when they do? | Under a third of the sampled funds and business development companies (BDCs) could both switch and buy 32% of a day's volume for a payment | At least a third certainly do both, even at the highest assumed turnover (1.0% a day) | Not settled |

**A fund that always buys doesn't count for the switching version,** however much it buys. The idea is a contrast between buying below NAV and issuing above it, and such a fund has none. `verdict` lists it apart. A fund whose source or side stays open counts as one that could switch.

**Little or no disclosed buying ends nothing by itself.** A fund that traded above NAV all period issues shares, reports zero and could still buy a lot below NAV. So `verdict` shows the source, the disclosure (above zero, an explicit zero, none) and the payments on the buying side separately. It rules a fund out only when even its whole disclosed total, bought for one payment at the lowest turnover (0.3%), falls short, or when payments are known to have fallen on the buying side. The cut-offs of a third and 32% are the memo's and haven't moved.

**No verdict on the idea** follows if the two readers disagree too much: under 85% agreement or a kappa under 0.70 on `source`. That is a failed instrument.

Two results don't end anything by themselves but decide whether a historical test is possible:

- **Dates.** An undated plan can't be applied to a past dividend. If under half of the plans carry a start date, a historical test would rest on a biased minority.
- **"For now" sources.** They settle nothing for a later dividend, so they are counted apart.

The sample is small. At 50 of 100 the exact 90% interval is 41% to 59%, and at 17 of 50 it is 23% to 47%. `verdict` prints the interval beside each count. Treat a result whose interval covers the cut-off as weak, whichever way it falls.

## Sampling

1. **Frame.** List every filing accepted from 2016-01-01 to 2026-10-31 that could hold plan terms, from the SEC's form index. Take issuers from the filings and not from today's listings, so dissolved funds and delisted companies stay in. Stop at 2026-10-31T10:00:00Z: later acceptance times are refused, because November 1 has begun somewhere.
2. **Strata.** 35 closed-end funds, 15 BDCs, 50 other payers. The memo asked for strata by yield. A yield needs a price, so this uses the kind of issuer instead.
3. **Draw.** Choose the seed and commit it before the frame exists. `sample` orders issuers by a hash of the seed, then picks one document for each issuer the same way. Rerunning gives the same list, whatever the order of the input.
4. **Replacement.** A document that turns out to be `other` is recorded and replaced by the next reserve in its stratum. Report how many were replaced. A high count means the frame is loose, not that plans are vague.

## Reading

1. Two readers work alone from the [guide](#reading-guide), each in an order of their own. Neither sees the program's answers. They may be two people, or a person and a model that had no part in the program. Two runs of one model aren't two readers.
2. `agree` compares them on every field and lists the differences. A third reader settles those from the document, not from the two answers.
3. For each fund and BDC, one reader records the last disclosed count of shares bought for the plan: `doc_id`, `period_end`, `shares_bought` (0 only if the report says none), `dividends` (payments in that period), `buy_side_payments` (how many of those fell on the side where the plan buys, or `?`), `shares_outstanding`, `quote`. Leave out a document that discloses no count: a missing row and a zero mean different things.
4. Only then is the program scored against the settled labels, with wrong answers, invented answers and abstentions kept apart. Name the reader version that `extract` prints with every score. To claim that under 5% of its `source` answers are wrong, at 95% confidence, it needs about 59 answers with none wrong. Until then use it to find clauses, not to label plans.

## Commands

Build once with `nix build .#mmingest`. Everything runs offline, and nothing here fetches a filing. Keep the working directory outside the repository: quotes from filings stay out of Git.

```bash
M=./result/bin/mmplans; W=~/plan-audit
# frame.tsv: issuer_key, stratum, doc_id, form, accepted_at
$M sample --frame $W/frame.tsv --seed "$SEED" --quota closed_end_fund=35,bdc=15,other=50 --out $W/sample.tsv
$M sheet --sample $W/sample.tsv --reader A --out $W/a.tsv
$M sheet --sample $W/sample.tsv --reader B --out $W/b.tsv
# ... both sheets are filled in, one row per field ...
$M agree --a $W/a.tsv --b $W/b.tsv --sample $W/sample.tsv        # exit 1: reading failed, stop
# ... final.tsv holds the settled labels, purchases.tsv the disclosed counts ...
$M verdict --labels $W/final.tsv --sample $W/sample.tsv --purchases $W/purchases.tsv --funds closed_end_fund,bdc
# manifest.tsv: doc_id, issuer_key, form, accepted_at, sha256, file (inside $W/docs)
$M extract --manifest $W/manifest.tsv --dir $W/docs --out $W/fields.tsv
$M verify  --manifest $W/manifest.tsv --dir $W/docs --fields $W/fields.tsv
$M score   --manifest $W/manifest.tsv --labels $W/final.tsv --fields $W/fields.tsv
```

`verdict` exits 1 on a KILL. Extraction of 100 filings should take under 5 minutes and 2 GB. The rest takes seconds. Reading is the cost: at 5 to 10 minutes a document, each reader needs one to two days. That is my estimate.

These commands were run as written on [invented readers](../../subprojects/dividend-plans/evaluation/audit/expected.txt), except that the two sheets came filled in.

## What it can't show

- Whether the buying moves a price, or whether others buy first. That needs a registered price test.
- How many holders take part, unless the document says so.
- What a plan said between two documents. An amendment that was never filed is invisible.
- Whether the text describes what the agent really did.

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
7. For `switch`, the side comes from the last NAV and price comparison that was public at the decision. Without one the answer is `abstain`. A side marked `open` gives `abstain`. A side belongs to the line it was settled against. If another line governs, compare the price again. With no price, keep the side only where the order of the two lines leaves no doubt, and `abstain` otherwise.
8. No governing document gives `abstain`.

# Dividend plan sources

`mmplans` reads the documents of dividend reinvestment plans and says where reinvested shares come from: the market, the issuer, or a rule that switches between them. It builds the first gate of [24D](../research/wave24/24d-dividend-reinvestment.md). **Every document behind this page is invented. Nothing here is evidence about a real plan or a market.** The later test on real filings has its own [protocol and reading guide](../research/dividend-plan-audit.md).

The code is in [`plan_terms/`](../../ingest/ocaml/plan_terms/plan_extract.mli), the evaluation sets are in [`plan_eval/`](../../ingest/ocaml/plan_eval/dune).

## What it does

| Step | Command | Output |
|---|---|---|
| Read each document | `extract` | One row per field and clause: value, rule that fired, byte range in the original file, SHA-256 of those bytes, quote |
| Check the quotes | `verify` | Reads the files again and finds every clause by its bytes. A changed file is refused |
| Find the version in force | `resolve` | One answer per dividend: market, issue, cash or abstain with its reason |
| Write event rows | `events` | The Wave 27 event format, hypothesis 24D |
| Measure the reader | `score`, `grade` | Right, wrong, invented and missed answers, counted apart |
| Run the audit | `sample`, `sheet`, `agree`, `verdict` | See the [protocol](../research/dividend-plan-audit.md#commands) |

**It is a set of rules, not a model.** A sentence matches a named pattern or it doesn't. If a sentence names the other source and wasn't understood, the answer becomes an abstention. Text about optional cash purchases, buybacks, share sales, fees and earlier versions never settles a source. Hidden HTML is not read.

**A version never reaches back.** It governs from its effective date, and only once it was filed. An undated document never governs. An amendment that is silent on the source keeps the old one only if it says so. If the version changes between a dividend's record and payment dates and the text doesn't say which date counts, the answer is an abstention. The [eight rules](../research/dividend-plan-audit.md#which-version-governs-a-dividend) are written out in the guide. `resolve` also gives the answer in hindsight, to count revisions. Never use that column as a signal.

**Refused before any document is opened:** a filing accepted at or after 2026-10-31T10:00:00Z, a path outside the directory, anything under `data/holdout` or an `embargo` directory, links included. A file over 64 MiB, a wrong hash, a blank field and an existing output file are refused too.

## Synthetic evaluation

Two helpers each wrote one set. They saw the reading guide and nothing of the program. The reader was committed before each set existed, and each set scored it once.

| Share source | First set, 48 documents | Second set, 36 documents |
|---|---:|---:|
| Reader version | `e504d15b` | `673d1adb` |
| Answers given | 21 | 26 |
| Right | 19 | 23 |
| Wrong | 1 | 2 |
| Invented (the text settles nothing) | 1 | 1 |
| Missed (it abstained and shouldn't have) | 13 | 1 |
| Both abstain | 14 | 9 |

**The second column is the only fair score, and it belongs to version 2.** The reader is now version 4, changed after [two](#version-3) [desktop reviews](#version-4), and has no score on unseen plans. After the first run I rewrote much of the reader for the kinds of wording it had missed, with 18 new cases of my own. The first set has been development data since. It now shows 33 right and none wrong, which says little. Version 2 did not change after it met the second set.

**It isn't reliable enough to label plans.** 3 of version 2's 26 answers were not right, and the exact 90% interval for that rate is 3% to 27%. Version 4 still makes the three mistakes:

- `s20`: a termination notice that recalls where shares used to come from was read as a plan that buys in the market.
- `s27`: "none other than shares bought on the exchange", with a clause that NAV makes no difference, was read as a switching rule.
- `s32`: a rule in questions and answers, where the answer is "as a rule it does", was read as market only.

A rule can also be right in kind and wrong on one side. For version 2 on the second set, the side below NAV was missed twice, the side above twice, with one invented, and the case of equality once, with one invented. The weakest other fields are enrollment (8 of 31 missed), notice (4 of 11 missed) and discount (2 wrong, 2 missed, 9 right).

On the 30 dividends of the first set the original reader gave 6 right answers, none wrong, 11 missed. The revised one agrees on all 30, again on development data. The version rules themselves have [their own tests](../../ingest/ocaml/plan_terms/plan_ledger_test.ml).

Limits of the evaluation: both sets were labeled by the helper that wrote them, and both helpers are the same kind of model as the one that wrote the reader. Real filings are longer and messier. The [audit](../research/dividend-plan-audit.md) is the real test.

**To rerun:** `nix build .#mmingest` runs every case and compares both scores with the pinned tables. The score of each first meeting is kept in `first-run/` in each set.

### Version 3

The [desktop review of December 26](https://github.com/kleithegreat/moneymachine/blob/main/audit/context/2026-12-26-wave27-desktop.md#24d--a-switching-plan-must-actually-switch) found three wordings that version 2 resolved to `market` when it shouldn't have. Each is now a regression case that fails on version 2.

| Wording | Version 2 | Version 3 |
|---|---|---|
| Buys in the market **except** when the price is above NAV, when the fund issues | Sides the wrong way round | Market at or below NAV, issue above |
| A dated amendment that only changes the commission on market purchases, with no plan before it | Market | Silent on the source, so no version governs |
| Issue above NAV, buy below, equality not mentioned | Market at NAV | Open at NAV |

The same class of mistake is now closed more widely: if a sentence makes the source depend on NAV or on an exception and the reader can't read it, the answer is an abstention. Before, such a sentence could be ignored beside a plain one. The price is more misses. On the second set, the reader now abstains on two sides of `s07` that it used to get right, and no longer invents one for `s28`. **These are development results, not a new score.** A fair one needs a third set.

The desktop also wrote 16 passages of its own. On source, version 2 had 8 right, 1 wrong, 1 invented, 2 missed and 4 quiet. Those passages aren't in the repository, and neither version 3 nor 4 has been run on them.

### Version 4

One rule is new. An amendment that touches the test of price against NAV without naming a source ("the threshold is lowered from 100% to 95%") was called silent, so with "all other terms remain unchanged" the old line stood. It is now `abstain_unclear`. Both pinned scores are the same as with version 3. An amendment on fees, taxes or enrollment is still silent.

## The side of NAV

A side means nothing without the line it was settled against. The desktop's second review showed it: price at 97% of NAV, line at 100%, so the plan buys. An amendment filed the day after the decision moves the line back to 95% from before the dividend. The decision stays `market`, but in hindsight the plan issues. The program kept the old side and said `market`.

`nav_side` in the dividends table now takes either form:

| `nav_side` | What `resolve` does |
|---|---|
| The price as a percentage of NAV, such as `97` | Compares it with whichever line governs, at the decision and in hindsight. **Prefer this one** |
| `below`, `at` or `above` | Takes every line that was in force and public from the comparison to the decision. Keeps the side only if each implies the same one at the governing line, and otherwise abstains with `nav_line` |

Below 100% is also below 102%, so that side carries over. Below 100% may be above 95%, so that one doesn't. The same holds when an amendment is filed between the comparison and the decision, and when no switching line was public yet. A ratio such as `0.97` is refused.

## Event rows

`events` writes a row only when the answer at the decision is `market`. Abstentions are counted by `resolve`, not written.

- **Only purchases that can fall inside the 24D hold count,** from 15:40 on the payment date to 10:30 the next session. A plan that starts buying after the exit, or is done before the entry, gets no row. `events` prints how many were left out for each reason. Trading ahead of such buying is another idea and needs its own argument.
- **Size, high end:** highest yield × highest enrollment ÷ lowest turnover, all bought inside the hold.
- **Size, low end:** the reverse, spread evenly over the stated window's sessions, counting only the 80 minutes inside the hold. Unknown if the window or its first day isn't stated. An agent with discretion may buy nothing in the hold, so this is an assumption and not a floor.
- **Enrollment** is the share of shares outstanding if the document states one. A share of holders says nothing about size. Otherwise it is an assumed 3% to 12%, and turnover an assumed 0.3% to 1.0% a day, both from the Wave 24 memo and provisional.
- **Numbers** are digits and a dot, six significant digits, never an exponent. Anything above zero stays above zero. What 27H would refuse a file for (a range upside down, an unknown flag) is refused here first, with the event's name.
- **The protected window.** A dividend entered in it, or sold in it the next session, gets no row. Friday, October 30, 2026 is the first payment date left out, because the sale falls on November 2. The number stands under the file's header as `#excluded`, `24D`, then `entry_protected` or `exit_protected`.
- **Known at** is the last of the dividend's announcement, the filing of the terms and, for a switching plan, the last public NAV.

The synthetic world of 120 funds and 12 quarters gives 785 rows out of 1,440 dividends. None is left out, because every invented window starts on the payment date. The two ends of the size range lie a factor of more than a thousand apart, so on assumptions alone the size of the buying is unknown. The [27H diagnostic](https://github.com/kleithegreat/moneymachine/tree/duet/w27-power-hhkzfy/pods/ocaml/feasibility) at `d2068ddd` reads the rows as valid and shows what that costs: its power is 100% in the favourable case and 0% when only the size turns bad. No other single assumption does that. The disclosed purchases in the audit are what would narrow it, so record them first.

The two programs live in projects that can't link. [`plan_eval/events/24D.tsv`](../../ingest/ocaml/plan_eval/events/24D.tsv) is a small file with the sizes that used to break the reader, pinned to what `events` writes. 27H's tests should take those bytes.

**A weakness of the switching idea itself.** The usual rule compares price and NAV on the payment date, after the close. A trade entered at 15:40 that day knows only the previous NAV. For a fund near NAV the forced buyer may not appear. `resolve` uses the last public side and can't see this. A price test would need a margin from NAV, chosen before it runs.

## Assumptions about real filings

All await outside verification. Questions for the external research team, primary sources only, with form types and dates:

1. Which form types and exhibits hold plan terms for closed-end funds, BDCs and operating companies, and since when? The tool assumes that a plan's terms fit in one HTML or text file.
2. Do fund reports state the date from which their plan description applies? How, and how soon, is an amendment disclosed?
3. Where are shares bought in the market for a plan disclosed, by period, and apart from newly issued shares and buybacks?
4. For the ten largest closed-end fund sponsors: is price compared with NAV on the payment date or on an earlier valuation date, at what time, and with or without estimated commissions? The tool ignores commissions in the switching line, and doesn't read an amendment that moves the valuation date instead of the line.
5. Which issuers publish how much of their stock is enrolled?
6. When inside the window do agents usually buy?

## Resources

One core. The 158 short documents take about a second. 96 documents of 2 MiB each took 78 s and 420 MiB on the cloud machine with version 2, and 20 of them took 13 s and 415 MiB with version 3, so allow **5 minutes and 2 GB** for 100 real filings. The other commands take under a second.

## Decisions for Kevin

- **Strata.** The memo asks for a sample stratified by yield, which needs a price. The protocol uses the kind of issuer. Is that acceptable?
- **"For now" sources.** Does a plan that says only what it uses today count as naming its source? `verdict` counts it for the KILL and not for the PASS.
- **Dates.** Should too few dated plans end the historical version? The protocol reports the count and leaves it open.
- **Purchases per payment.** Reports often give one number for a period. `verdict` needs the number of payments that fell on the buying side to size them. Should a reader work that out from published NAV and price? It reads a price, so the protocol leaves it as unknown.
- **Turnover.** `verdict` uses the assumed band. Real volume needs your answer on [volume in a price-blind test](../research/wave24/index.md#decisions-for-kevin).
- **Ordinary payers.** The memo gives a floor of 4% of a day's volume for them, with no share of plans that must reach it. `verdict` doesn't test it.

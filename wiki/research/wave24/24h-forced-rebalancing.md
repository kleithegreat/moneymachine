# 24H · Forced index and portfolio-maintenance trades

**Design, narrowed.** Rules-based thematic and small-cap ETFs must trade announced amounts on announced dates in names where they are a large part of daily volume. This is the best new candidate, and its first test needs only SEC filings. [Wave 24 index](index.md)

**Earlier record.** No prior test. The [data survey](../../../audit/stage8/sources-survey/opus-equities-indices.md) found that broad index membership is licensed, so the design avoids it. [F3](../../../audit/context/2026-12-15-astra-run1-phase2-f3.md) is the daily leveraged version of this mechanism and stays separate. **Machinery:** the [feasibility harness](../forced-etf-feasibility.md) runs the falsifier below and corrects its use of the median.

## Which versions survive

| Version | Decision | Reason |
|---|---|---|
| Broad index additions and deletions | Reject | Few dates, licensed lists, heavily traded. I recall evidence that the effect has mostly faded |
| Annual or semiannual small-cap reconstitution | Reject | One or two dates a year, each one shared shock |
| Month-end stock and bond rebalancing | Reject | Three per window. At σ of 60 bp the MDE is 118 bp |
| Volatility and commodity roll products | Not pursued | One factor, one trade a day, and the comparison is the futures curve |
| Preferred-index month-end trades | Add-on | Same method, but [24B](24b-preferred-relative-value.md) costs apply |
| **Scheduled thematic and rules-based ETF rebalances** | **Advance** | Many separate rule books, small constituents, public dates |

## Mechanism

- **Forced counterparty:** a fund whose rules set new weights on a fixed date. The manager is judged on tracking, so buys and sells near that close whatever the price.
- **Why arbitrage might leave it:** each fund-date is small, rules sit in hundreds of separate documents, and small names are costly to short. Against that, dates are public and dealers may already position early.
- **Instrument and route:** the constituent's common stock against a small-cap or sector ETF. Two forms: buy ahead of forced buying and sell **in the closing auction to the fund**, or fade the move afterwards. The first has the lower hurdle and a natural exit.
- **Needed at the decision:** the rule book in force, last published holdings and share count, prices at the rule's reference date, and trailing volume.

## Flow size

`Q/V = share of the position traded × fund ownership of the issuer ÷ daily turnover`

If a capped fund cuts a holding by 20% and 0.8% of shares trade daily (both assumed), the [flow ceiling](index.md#shared-arithmetic) for a one-day hold needs ownership of only:

| Capture | N_eff 100 | N_eff 200 |
|---|---:|---:|
| All | 0.9% of the issuer | 0.5% |
| Half | 3.5% | 2.1% |

Compare 8–52% for [24F](24f-etf-creation-pressure.md). A rebalance turns over a large part of one position, while a daily flow scales every position slightly. That difference is why 24H advances and 24F does not. It rests on the assumed 20% trade.

## Baseline and competing explanation

- **Baseline:** cap-rule trade × fund assets ÷ volume, plus size, momentum and volatility. F3's warning applies: if the full model reduces to that multiplication, it adds nothing to it. Possible extras are netting across funds, buffer rules and partial replication.
- **Competing explanation:** capped funds sell winners and buy losers, so the trade resembles ordinary reversal. **Compare with same-size names with the same recent return that no fund had to trade on that date.**

## Cost, count and power

Cost is assumed at 25 bp for one day in small names, probably low for the thinnest. Suppose 60 fund-dates a window with five qualifying names each: 300 events on about ten distinct dates. Run 3's weights give a divisor of about 1.7, and issuers held by several funds push it toward 2. That leaves **about 150 effective observations**, an MDE of 56 bp at σ of 200 bp, and a hurdle near 81 bp. Quarterly schedules cluster on the same Fridays, which could cut this further.

## Hazards and leakage counterexamples

- **After-the-fact weights.** Holdings published after the rebalance reveal the trade. Using them to choose names before it is pure lookahead.
- **Current rule book.** Caps and buffers change. Applying the 2026 rule to 2023 invents trades.
- **Spread-out trading.** Differences between quarter-end holdings show the net trade, not that it happened in one auction. They overstate concentration and miss round trips.
- **Fiscal calendars.** As I recall, public N-PORT snapshots follow each fund's own fiscal quarter. Use only pairs that straddle that fund's rebalance date.
- **Closed funds.** Liquidated thematic funds had the worst flows. A current list hides them.
- **Corporate actions.** A split looks like a doubled position. Normalise by the median holding change and drop affected names.

## Cheapest falsifier · NOT RUN

1. From N-PORT, take rules-based equity ETFs, listed at the time, for consecutive quarter-ends from 2023 to June 2026. Use share balances only and discard every value field.
2. For each fund and quarter, divide each holding's share ratio by the fund's median ratio. The median absorbs flows, as in the [13F diagnostic](../../../audit/context/2026-12-15-wave18-local.md#13f-preliminary-reproduction--2206-utc-1706-est). What remains is the rebalance.
3. Sum across funds that share a scheduled date. Scale by shares outstanding from the latest 10-Q or 10-K cover and an assumed turnover band of 0.3–2%.
4. Count issuer-dates by implied `Q/V`, compute `N_eff` at each cut-off, and compare it with the ceiling formula.

**Kill if no cut-off meets the "all impact captured" requirement in both of the last two complete years**, for example fewer than 100 effective observations at 22%. The test assumes everything trades in one day, which favours the idea, so failing is informative. Passing is weak: the next gate is whether the rule book predicts the direction and size of those trades from earlier information alone.

Estimated effort is two desktop days. The parser must be new, though the streaming 13F reader is a useful pattern. A synthetic fixture with a planted cap trade, a flow-only quarter, a split and a closed fund should come first.

## What is known

- **Facts:** the project has read N-PORT filings for F3 and has a median-normalised share-change method for 13F.
- **Assumptions:** 20% trades, turnover, 60 fund-dates, σ, cost and impact form.
- **Unknowns:** ownership distribution, date clustering, how much trades in the closing auction, and how early others position.
- **For the external team:** [questions 1, 2, 4 and 7](index.md#questions-for-the-external-research-team).

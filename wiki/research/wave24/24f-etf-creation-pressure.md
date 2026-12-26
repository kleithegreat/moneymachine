# 24F · ETF creation and redemption pressure

**Reject as a standalone study.** Creations are recorded after the pressure they describe, and the required ownership is rare. The test comes almost free from the [24H ledger](24h-forced-rebalancing.md), so read it there. [Wave 24 index](index.md) · [Tool and answer, December 26](../shared-ownership.md)

**Earlier record.** Not previously proposed as a stock-level study. It overlaps [F3](../../../audit/context/2026-12-15-astra-run1-phase2-f3.md), where unobserved creations are a **nuisance**: a 1% redemption can cancel a leveraged fund's reset. [Hours 0–6](../../../audit/context/2026-12-15-f3-hours0-6-reconciliation.md) found that daily share changes are published only after the close.

## Mechanism

- **Forced counterparty:** funds and authorized participants who must hold the basket when investors move money, whatever the stock is worth.
- **The timing problem.** An investor buys the ETF. A market maker sells it and hedges by buying the basket **at that moment**. The creation order follows later, sometimes days later. The share count then changes after the price pressure has happened. Trading ahead of a reported creation means trading ahead of something that is over.
- **What is left:** the fade. If flow pushed a stock away from value, it may drift back over the next days.
- **Why arbitrage might leave it:** thin names, borrow cost and slow reversal.
- **Instrument and route:** the pressured stock against a sector ETF, entered the session after the flow is published and held about three days.
- **Needed at the decision:** published share counts and holdings with receipt times, plus volume.

## Baseline and competing explanation

The baseline is three-day reversal on the stock's own return and volume. Flow adds something only if it separates uninformed pressure from news. The competing explanation is that investors bought the theme because of real news, in which case there is nothing to fade.

## Cost and break-even

`Q/V = daily fund flow × fund ownership of the issuer ÷ daily turnover`

At a 30 bp cost, s of 200 bp and a three-day hold, the [flow ceiling](index.md#shared-arithmetic) needs `Q/V` of 20–32% with all impact captured and 79–129% with half. Take a 2% one-day flow and 0.8% turnover, both assumed. The fund family must then own:

| Capture | N_eff 200 | N_eff 400 |
|---|---:|---:|
| All | 12.9% of the issuer | 7.9% |
| Half | 51.6% | 31.7% |

Half capture is already generous for a fade. The largest index families do own that much of many companies, but their broad funds should not take in 2% of assets in a day. Only thematic and sector funds plausibly do, and they rarely own so much.

## Count and power

Events are fund-days. Every stock in the basket shares one flow, so Run 3's batch weight limits one fund-day to about 20 effective observations. Flows also persist from day to day. I assume 200–400 effective observations at best.

## Hazards and leakage counterexamples

- **Backdated share counts.** A file dated Tuesday but posted Wednesday morning cannot support a Tuesday close trade.
- **Quarterly holdings used daily.** N-PORT shows a position weeks after it was held.
- **Creation is not demand.** Market makers can create shares to lend or to cover earlier sales.
- **Mechanical link.** Flow measured as asset change minus return contains the return itself, which builds a false reversal. Use share counts, never asset values.

## Cheapest falsifier · NOT RUN

In the 24H ledger, leave out broad cap-weighted funds. For each issuer, compute the largest share held by one family's thematic and sector ETFs. **Kill if fewer than 100 issuers exceed 8%.** That is the generous case, so a failure settles it. Extra effort is about half a day.

**A separate use, not a trade.** N-PORT reports monthly sales and redemptions. For F3's 15 funds that history could show whether its 1% daily stress is mild or severe. It could not measure daily or late-day flow, and it changes no F3 rule.

## What is known

- **Facts:** both F3 issuers' share changes are published after the close. A one-percent flow can reverse the F3 signal.
- **Assumptions:** 2% flow, 0.8% turnover, σ, impact form and effective counts.
- **Unknowns:** the ownership distribution, the creation lag, and reversal speed.
- **For the external team:** [questions 1, 2 and 7](index.md#questions-for-the-external-research-team).

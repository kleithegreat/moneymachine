# 24A · Product-level Wikimedia attention

**Demote.** The [density tool](../../systems/wiki-attention.md) already exists. A parent count costs less than the download it was built for and can kill the idea first. [Wave 24 index](index.md)

**Earlier record.** [Run 3, rank 6](../../../audit/context/2026-12-15-astra-run3-nonkalshi.md), untested. Its gates are 2,100 independent episodes per window and a 10% improvement in predicting parent-page anomalies. This memo keeps both.

## Mechanism

- **Slow counterparty:** retail buyers who notice a product first and find the listed parent hours later. Nobody is forced to trade, which makes this the weakest counterparty of the eight.
- **Why arbitrage might leave it:** mapping brands to parents is tedious, and each episode is small. Commercial attention feeds already sell similar signals, so this protection is thin.
- **Instrument and route:** the parent's common stock against a sector ETF, regular session, through a US broker. Enter after the hourly file arrives and exit the same day.
- **Needed at the decision:** the hourly file's receipt time, redirects and ownership links frozen beforehand, the parent page's recent traffic, and the parent's own return up to the decision.

## Baseline and competing explanation

The strongest simple rule buys the parent when its own page spikes or its price has already moved. The competing story is reverse causality: news moves the stock, coverage follows, and readers look up the product. The product page then echoes a move that already happened.

## Cost and break-even

Run 3 assumes 13–25 bp cost and σ of 160 bp. At its 450 floor the MDE is 26 bp, so an episode must earn **39–51 bp gross in one session**. I recall published attention effects of about 30 bp spread over two weeks, unchecked here. If that is right, this design asks for more than the known effect in a fraction of the time.

## Count and power

Run 3's formula gives a parent count, not a spike count, as the real limit:

| Parents | 5 episodes each | 10 | 20 | 60 |
|---:|---:|---:|---:|---:|
| 80 | 215 | 273 | 314 | 350 |
| 105 | 274 | 345 | 395 | 437 |
| 150 | 374 | 463 | 525 | 576 |
| 220 | 509 | 618 | 693 | 754 |

With 2,100 episodes spread evenly, 450 effective observations need about **130 distinct parents**.

## Hazards and leakage counterexamples

- **Pages picked with hindsight.** Choose product pages from today's encyclopedia and you select products that became famous. A page created in August cannot support a July decision.
- **Ownership learned late.** A brand sold in July but updated in the graph in September sends July spikes to the wrong parent.
- **Reprocessed history.** If bot filtering changed later, today's file differs from the one a trader received.
- **Immaterial products.** A spike for one snack brand says little about a food conglomerate. Require a frozen minimum revenue share.

## Cheapest falsifier · NOT RUN

Freeze a brand-to-parent list as of June 2025. Count listed parents with at least one product that has a page created before that date and accounts for at least 5% of revenue. **Kill below 130 parents.** No pageviews and no prices. If it passes, run the existing density tool before writing anything new.

A fallback, forecasting revenue surprise from quarterly product views, fails on power. One event per parent, 100 parents and an assumed 600 bp earnings-day σ give an MDE of 205 bp.

## What is known

- **Facts:** the density tool passes its synthetic tests, and its 40-parent case gives 183 effective observations from 2,400 episodes. Run 3 records the dumps as CC0.
- **Assumptions:** costs, σ, dependence weights, the 5% revenue share.
- **Unknowns:** publication lag, history revisions, a dated ownership source, and whether attention reaches the parent at all.
- **For the external team:** [questions 7 and 11](index.md#questions-for-the-external-research-team).

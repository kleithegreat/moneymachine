# 24B · Preferred stock relative value

**Hold.** A half-day issuer count can end it. If it survives, trading cost is the real obstacle, not sample size. [Wave 24 index](index.md)

**Earlier record.** [Run 2, rank 8](../../../audit/context/2026-12-15-astra-run2-high-n.md), untested. [Wave 17](../../../audit/context/2026-12-15-wave17-preflight.md#reserves--planning-checks-only) found it needs 32.57% fresh deviations, not 26%, to reach 582 effective observations.

## Mechanism

- **Slow counterparty:** retail holders who sort by current yield. A second group is forced: preferred-stock index funds that trade at scheduled rebalances. That part belongs with [24H](24h-forced-rebalancing.md).
- **Why arbitrage might leave it:** individual series are hard to borrow, trade thinly and carry their own call and reset terms. The rich side cannot be shorted reliably, so only the cheap side is a trade.
- **Instrument and route:** long one listed $25-par series, hedged with a preferred or duration ETF. Compare it with a sibling of the **same issuer and seniority**, which removes credit risk from the comparison.
- **Needed at the decision:** both series' terms as of that day, accrued dividend, next ex-date, any redemption notice, the reference rate, and executable quotes with size.

## Baseline and competing explanation

The strongest simple rule is the sibling yield-to-worst gap against its trailing average. The competing explanation is a permanent liquidity discount: the cheaper series is cheap because it trades less.

## Cost and break-even

Suppose a deviation `D` decays with half-life `H` days. A three-day hold recovers `D (1 − 2^(−3/H))`. Deviation needed just to cover cost, in bp:

| Cost | H = 1 | 3 | 5 | 10 | 20 |
|---:|---:|---:|---:|---:|---:|
| 40 | 46 | 80 | 118 | 213 | 405 |
| 60 | 69 | 120 | 176 | 320 | 608 |
| 85 | 97 | 170 | 250 | 453 | 861 |

With an assumed three-day σ of 70 bp and 300 effective observations, the MDE adds 14 bp. At a five-day half-life the entry gap must then be **159–291 bp, or $0.40–$0.73 on a $25 share**. In units of risk, cost alone is 0.6–1.2σ per trade. More events do not fix that.

## Count and power

Run 2 projects 210 series × 20 blocks × 26% = 1,092 events. Its own factor of 2.35 gives 465 effective observations. Run 3's formula treats issuers as clusters and gives less:

| Distinct issuers | N_eff from 1,092 events | Ceiling at any event count |
|---:|---:|---:|
| 60 | 217 | 333 |
| 80 | 259 | 444 |
| 105 | 300 | 583 |
| 130 | 333 | 722 |

## Hazards and leakage counterexamples

- **Ex-date artefact.** Preferreds are generally quoted with accrued dividend included. A 6% coupon accrues 1.7 bp a day and drops about 150 bp on the ex-date. Two siblings with different ex-dates show a "dislocation" as large as the required signal when nothing is mispriced.
- **Bid-ask bounce.** Last-sale gaps contain up to a full spread, 14–42 bp in Run 2's range. Both legs need quotes.
- **Terms seen late.** Using a redemption notice or benchmark fallback from the final prospectus supplement before it was public turns a known payoff into a false signal.
- **Today's list.** Series that were called have vanished from current directories, and called series are the ones that converged to par.

## Cheapest falsifier · NOT RUN

Count distinct issuers with at least one listed, non-convertible, non-suspended series, using a dated symbol directory and EDGAR prospectuses. **Kill below 105 issuers** as a 0.10σ design. Then count issuers with two siblings of equal seniority. No prices. A pass leads only to a cost check on displayed spreads, which needs approval.

The [offline counter](../../systems/preferred-eligibility.md) is built and has read only invented data. It shows universes that pass 105 and offer nothing to trade.

## What is known

- **Facts:** Run 2 counted 438 non-convertible preferred-name matches in the consolidated symbol directory.
- **Assumptions:** 210 executable series, costs, σ, half-lives and dependence weights.
- **Unknowns:** the issuer count, ex-date alignment, real spreads, and whether deviations revert at all.
- **For the external team:** [question 6](index.md#questions-for-the-external-research-team).

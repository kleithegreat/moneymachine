# 24C · Closed-end fund shadow NAV

**Reject the one-proxy shadow NAV. Keep a different trade in the same funds:** dated tender offers priced off NAV. [Wave 24 index](index.md)

**Since built:** an [offer counter and a separate payoff model](../../systems/tender-feasibility.md). The example below reproduces. Whether a better proration forecast beats a simple baseline depends on how acceptance and the later discount move together, which is unmeasured.

**Earlier record.** [Run 2, rank 6](../../../audit/context/2026-12-15-astra-run2-high-n.md), untested. [Wave 17](../../../audit/context/2026-12-15-wave17-preflight.md#reserves--planning-checks-only) found it needs 35.57% fresh dislocations to reach 582.

## Why the simple shadow NAV has no headroom

Let `p` be the fund's price return, `L` its leverage, `β` its asset exposure, `r` the proxy ETF return and `e` the part of the NAV return the proxy misses. The true discount change is `p − Lβr − e`. Before tonight's NAV appears, `e` is unknown, so the shadow signal is `p − Lβr`. That is **exactly** the hedged short-term reversal rule a 20-line baseline would use with the same `L` and `β`. The two trade identically, their difference is zero every day, and no sample can confirm an increment.

Headroom needs information about `e` before publication, such as fund-level holdings that beat a fitted beta. Those holdings are periodic and late. Otherwise the signal must wait for the published NAV and trade the next session.

## Mechanism

- **Slow counterparty:** income investors trading on distributions, and holders who sell for tax reasons late in the year. Fund managers cannot meet these trades with redemptions.
- **Why arbitrage might leave it:** no daily redemption, scarce borrow, small funds.
- **Instrument and route:** the listed fund, long only, hedged with an asset-class ETF. For tenders, buy the fund and submit shares through the broker.
- **Needed at the decision:** last published NAV and its receipt time, leverage as last reported, ex-dates, and for tenders the offer document, price formula, size and expiry.

## The tender version

A tender at a stated percentage of NAV gives a dated, contractual payoff. Illustration, all assumed: buy at 92% of NAV, tender at 98%, 30% accepted, and the discount on the rest widens by 1.5 points.

`0.30 × 6.5% − 0.70 × 1.6% ≈ 0.8%`, or about **+82 bp before cost.**

Cost is about 56 bp plus 60 bp for a 30-day hold, so this example loses. It breaks even near **34% acceptance**, and a 200-offer archive screen would need about 43% to detect it. The trade therefore rests on forecasting proration, which is a real question with public inputs: offer size, institutional holders and past participation.

**Baseline:** last tender's acceptance rate for the same fund. **Competing explanation:** the market already prices expected acceptance, and the discount left after announcement is fair pay for post-tender widening. Run 4 already noted that [odd-lot priority is optional and capacity-limited](../../../audit/context/2026-12-15-astra-run4-free-data.md), so it is not the thesis.

## Cost, count and power

| Version | Cost | N_eff | σ assumed | MDE | Gross needed |
|---|---:|---:|---:|---:|---:|
| Shadow NAV, 3 days | 36–76 bp | 491 (Run 2) | 120 bp | 19 bp | 55–95 bp |
| Tenders, one window | about 116 bp | 10 | 300 bp | 323 bp | not confirmable |
| Tenders, archive screen | about 116 bp | 200 | 300 bp | 72 bp | 188 bp |

At a five-day half-life the shadow NAV version needs a 162–279 bp entry gap. The tender version can only be screened historically. Prospective confirmation would take years.

## Hazards and leakage counterexamples

- **Late NAV used early.** NAV for day `t` often appears after the close. Using it at 15:45 on day `t` manufactures a perfect reversal signal.
- **Distribution mismatch.** If price goes ex-dividend and the stored NAV does not, a 0.7% monthly payout looks like a 70 bp dislocation.
- **Restated leverage.** A semiannual report's leverage applied from its period end, rather than its filing date, leaks two months.
- **Dead funds.** Funds that liquidated or converted closed their discounts. A current list omits them.
- **Final proration.** Acceptance is announced after expiry. Entry decisions may use only earlier offers.

## Cheapest falsifier · NOT RUN

From the EDGAR form index, January 2016 to October 2026, count issuer tender offers by **exchange-listed** closed-end funds. Exclude interval and unlisted funds, which tender on a schedule and would swamp the count. **Kill the tender version below 200 offers**, or if expiry, price formula and proration cannot be read from the filings for 90% of a 50-offer sample.

## What is known

- **Facts:** the algebra above. Run 2 cites 332 traditional closed-end funds.
- **Assumptions:** every number in the tender example, costs, σ and Run 2's 180 tradable funds.
- **Unknowns:** the tender count, acceptance rates, NAV publication times, and widening after a tender.
- **For the external team:** [questions 3, 7 and 8](index.md#questions-for-the-external-research-team).

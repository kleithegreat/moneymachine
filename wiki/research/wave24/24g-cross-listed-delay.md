# 24G · Cross-listed securities and international information delay

**Reject the price-gap version.** Keep one narrow question: home-language filings released after the home market closes. [Wave 24 index](index.md)

**Earlier record.** No cross-listed study exists. The nearest lesson is [Study E](../../../audit/context/2026-12-15-astra-run1-phase1.md), which failed because the leg carrying the mispricing could not be traded from the US. Here only the US-listed leg is assumed tradable.

## Mechanism

- **Slow counterparty:** US holders who react to the English version of news already filed in Japanese, Korean or Chinese.
- **Why arbitrage might leave it:** when a filing lands after the home close, the US listing is the first place to trade it. The home market cannot correct the price for hours, and the text needs translation. For names that also trade in London or Frankfurt, that protection disappears.
- **Instrument and route:** the exchange-listed ADR against a country or sector ETF, entered after 09:45 ET and closed by 15:55 ET, before the home market reopens.
- **Needed at the decision:** the home filing and its receipt time, the home closing price and limit status, the exchange rate, and the ADR's gap at the open.

## What is rejected

- **Closing gap to ADR drift.** The home close and the exchange rate are known before 09:30. A 20-line parity rule captures the whole signal at the open, so nothing structural is left.
- **Price-level premium.** Where conversion runs one way, a premium can last for years and is not an error.
- **Canadian and other same-hours listings.** These correct within the session, at a speed this project does not compete at.
- **Holidays.** When one market is shut, each holiday is one shock shared by every name from that country. A 90-day window holds a handful. This is the Panama problem: more tickers do not make more shocks.
- **Unlisted ADRs.** The universe is wider, but I assume spreads above 100 bp.

## Baseline and competing explanation

The baseline is the ADR's opening gap against the home close, with country beta and recent momentum. The competing explanation is that the opening auction already contains the filing, because dealers in the home time zone read it at once.

## Cost, count and power

Event cost is 19–35 bp. With an assumed intraday σ of 150 bp:

| Independent filings per window | MDE | Gross needed |
|---:|---:|---:|
| 60 | 66 bp | 85–101 bp |
| 105 | 50 bp | 69–85 bp |

I assume about 90 suitable exchange-listed Asian ADRs with one or two material after-close filings a quarter each, or 90–180 raw events. Earnings-season clustering would cut that, plausibly below 105.

## Hazards and leakage counterexamples

- **Local date confusion.** A filing stamped 16:00 on 12 May in Tokyo is 03:00 ET on 12 May. Read as US time, it lands after the trade it should precede.
- **Form 6-K time used as first release.** The home filing came earlier. Counting from the 6-K credits the strategy with news the market had.
- **Translated later.** A vendor's English summary may be written after the reaction. Only the original text counts.
- **Limit-locked closes.** If the home stock closed at its daily limit, the last price is censored and the "gap" is an artefact. That case is informative, but rare.

## Cheapest falsifier · NOT RUN

For 2025, list exchange-listed ADRs from Japan, Korea, Taiwan and Hong Kong. Count material home filings released after the home close and before 09:30 ET, and note whether an English version appeared at the same time. **Kill if fewer than 105 per window lack a simultaneous English version.** I expect it to fail, since large issuers often publish both together. Use timestamps only, no prices.

## What is known

- **Facts:** none in the repository beyond the execution constraint.
- **Assumptions:** the ADR count, filing rate, σ and costs.
- **Unknowns:** feed access and terms, English coverage, and how much the opening auction absorbs.
- **For the external team:** [question 10](index.md#questions-for-the-external-research-team).

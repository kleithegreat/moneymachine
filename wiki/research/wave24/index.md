# Wave 24 · eight research families

Eight design or rejection memos, written from the repository and reasoning only. No web research, no data retrieval, no prices or returns. **Every falsifier below is NOT RUN**, and no memo claims an edge. [Research agenda](../agenda.md) · [Source gates](../sources.md) · [Six constraints](../astra-live-edge.md#2-the-six-hard-constraints-design-box)

## Result

| Rank | Family | Disposition | Cheapest falsifier ($0, price-blind) |
|---:|---|---|---|
| 1 | [24H · Forced fund rebalancing](24h-forced-rebalancing.md) | **Design, narrowed** to rules-based thematic ETFs. Broad index and month-end versions rejected | Difference two quarters of N-PORT share balances. Kill if too few issuers have a scheduled trade of about 22% of daily volume |
| 2 | [24C · Closed-end fund NAV](24c-cef-shadow-nav.md) | **Shadow NAV rejected in its one-proxy form**, because it equals its baseline. Dated tender events kept | Count listed-fund tender offers in the EDGAR form index, 2016 to October 2026. Kill below 200 |
| 3 | [24B · Preferred relative value](24b-preferred-relative-value.md) | **Hold**. Cost, not sample size, is the binding limit | Count distinct issuers with an executable listed series. Kill below 105 |
| 4 | [24D · Dividend reinvestment](24d-dividend-reinvestment.md) | **Hold**, narrowed to plans that switch between market purchase and new issue | Read 100 plan documents. Kill if they do not name the share source, or documented purchases rarely reach a third of a day's volume |
| 5 | [24F · ETF creation pressure](24f-etf-creation-pressure.md) | **Reject as a standalone study**. Read off the 24H ledger at small extra cost | Issuers with 8% held by one family's thematic or sector funds. Kill below 100 issuers |
| 6 | [24A · Wikimedia attention](24a-wikimedia-attention.md) | **Demote**. Existing density tool stands | Count distinct mapped parents before downloading any pageviews. Kill below 130 |
| 7 | [24G · Cross-listed information delay](24g-cross-listed-delay.md) | **Reject the price-gap version**. One narrow filing-language version kept | Count home-language filings released after the home close. Kill below 105 per window |
| 8 | [24E · Patent families](24e-patent-families.md) | **Reject**. Outcomes are public before the event, and values are too small | Date the first public trace of 100 grants |

Ranks 1 to 4 are close together, and the inputs are my judgments. The split between ranks 1–4 and 5–8 is firmer. [How the ranking was made](#ranking-by-information-per-unit-of-effort).

**What changed against earlier work.** Five families (A, B, C, D, E) already sat in the project as untested reserves from [Run 2](../../../audit/context/2026-12-15-astra-run2-high-n.md) and [Run 3](../../../audit/context/2026-12-15-astra-run3-nonkalshi.md). None is a killed study under a new name. The kills still teach four lessons used throughout:

- **Already public.** Form 4 selling died because [17 of 18 bundles were disclosed earlier](../../../audit/context/2026-12-15-form4-item408-form144-audit.md). This applies to 24E, and to announced trades in 24D and 24H.
- **Too few independent shocks.** Payroll revisions and Panama were [parked for this](../../../audit/context/2026-12-15-astra-run1-phase1.md). This applies to broad index changes, month-end flows and market holidays.
- **Clustering eats density.** [Non-GAAP exclusions](../../../audit/context/2026-12-15-8k202-nongaap-blind-audit.md) fell to 340 and 359 effective observations. This applies to 24A and 24B.
- **The model collapses into its baseline.** This was the named risk for [F3](../../../audit/context/2026-12-15-astra-run1-phase2-f3.md). It applies to 24C and 24H.

## Shared arithmetic

Memos use these conventions. Unless a line cites a repository record, a number is an **assumption**.

**Costs, round trip.** Run 3's unverified planning ranges for a $5,000 stock leg plus a $5,000 hedge: regular liquidity 13–25 bp, event liquidity 19–35 bp, about 2 bp per calendar day held. Run 2's: closed-end funds 36–76 bp, preferreds 40–85 bp.

**Power.** The smallest confirmable net mean is `MDE = 3.41 σ / √N_eff`, Run 1's standard for three preselected candidates (90% power, one-sided 5% familywise). Taking all eight families forward would raise 3.41 to 3.78. The break-even gross move is `cost + MDE`. Confirming a 0.10σ edge within 180 days takes 582 effective observations per 90 days.

**Dependence.** Run 3's planning formula, with unverified weights:
`N_eff = N / (1 + 0.18 k_issuer + 0.01 k_day + 0.04 k_sector-day + 0.003 k_week + 0.05 k_batch)`, where each `k` counts the other observations sharing that key. A window has about 62 sessions and 13 weeks.

**Issuer ceiling.** Take that formula and let events per issuer grow without limit. With `G` equally represented issuers, `N_eff` stays below `G / 0.18`. So 450 effective observations need more than 81 issuers and 582 need at least 105, however many events each one has. Counting issuers can kill a design before any event is collected.

**Flow ceiling.** For forced trades of size `Q` against daily volume `V`, take impact `I = Y s √(Q/V)` with daily volatility `s`. This square-root form is a standard modelling choice, recalled and not checked here. Kill tests use the favourable values: `Y = 1` and all of the impact captured. The base case captures half. The size a design needs is

`Q/V ≥ ((cost + 3.41 s √h / √N_eff) / (capture × s))²` for a hold of `h` days.

| Design | Capture | N_eff 50 | 100 | 200 | 400 |
|---|---|---:|---:|---:|---:|
| Buy ahead, exit in the forced auction (s 200 bp, h 1, cost 25 bp) | all | 37% | 22% | 13% | 9% |
| | half | 148% | 87% | 54% | 35% |
| Fade afterwards (s 200 bp, h 3, cost 30 bp) | all | 97% | 55% | 32% | 20% |
| | half | 388% | 219% | 129% | 79% |

Failing the "all" row is strong evidence against a design under these assumptions. Passing it only earns the next gate.

**Archive route.** The 90-day counts describe prospective confirmation. Alpaca documents [stock history since 2016](../../../audit/context/2026-12-15-wave17-preflight.md#broker-documentation-not-entitlement), and support says delayed SIP history may be used for [personal, non-commercial backtesting](../../../audit/context/2026-12-16-duet-closeout.md#follow-up--alpaca-support). January 2016 to October 2026 is about 43 quarters. Families with dated public events could therefore be screened historically, as H-1 does. That screen could reject a family cheaply. It could not promote one, and any price access needs Kevin's approval first.

**Execution data.** At a $0 budget the live feed is [IEX only](../sources.md#live-edge-source-gates). Every design here decides at a scheduled time and holds from hours to days. None depends on a consolidated live quote as a signal.

## Ranking by information per unit of effort

The question each falsifier informs is whether the family deserves a registered price test. `π` is my prior that it does. `f` is the chance the falsifier passes anyway when it does not. A deserving family is assumed to pass 95% of the time. Information is the mutual information, in bits, between the gate result and the answer. Effort is desktop days. **All of these are judgments, not measurements.**

| Family | π | f | Bits | Days | Bits per day |
|---|---:|---:|---:|---:|---:|
| 24H, with 24F read from the same ledger | 0.12, 0.04 | 0.15, 0.10 | 0.234 + 0.107 | 2.0 + 0.5 | 0.136 |
| 24C, dated tenders | 0.08 | 0.30 | 0.102 | 0.75 | 0.136 |
| 24B | 0.05 | 0.35 | 0.056 | 0.5 | 0.113 |
| 24D | 0.08 | 0.15 | 0.165 | 1.5 | 0.110 |
| 24A | 0.03 | 0.25 | 0.047 | 0.75 | 0.063 |
| 24G | 0.04 | 0.20 | 0.074 | 1.5 | 0.049 |
| 24F, if built alone | 0.04 | 0.10 | 0.107 | 2.25 | 0.047 |
| 24E | 0.02 | 0.10 | 0.055 | 1.5 | 0.037 |

**Sensitivity.** I redrew every `π`, `f` and effort independently, between half and double, 20,000 times, with 24H and 24F priced separately. Each of 24B, 24C, 24D and 24H landed in the top three in 56–68% of draws. No other family exceeded about 25%. So the top group is stable and its internal order is not. 24H goes first because its ledger also answers 24F, supports the preferred-index question in 24B, and gives [F3](../agenda.md#active-priorities) a history of fund flows to set beside its 1% stress. 24F has no standalone case: its rank assumes 24H is done.

## Questions for the external research team

Ordered by how much the answer would change. Primary sources only, with the effective date of each document. No prices or returns.

1. **N-PORT bulk data (24H, 24F).** Does the SEC publish structured N-PORT data sets? Which periods, which fields (share balance, identifiers, monthly sales and redemptions), and when does each quarter become public?
2. **Volume without prices (24D, 24F, 24H).** Does the SEC's market-structure site still publish daily volume by security? Which columns derive from price or volatility and must be dropped? What are the reuse terms?
3. **Tender mechanics (24C).** For listed closed-end funds since 2016: how is the tender price set, when is the pricing NAV published, how is proration announced, and which form types separate listed funds from unlisted interval funds?
4. **Thematic index rules (24H).** For the 30 largest rules-based thematic and small-cap ETFs: reference date, announcement date, effective date, weight caps, buffers, and whether trades must finish in the closing auction. Which funds publish full daily holdings, at what time, with an archive?
5. **Plan purchase terms (24D).** For listed closed-end funds, BDCs and high-yield payers: which plans buy in the open market only when the price is below NAV, over what purchase window, and where are purchased share counts disclosed?
6. **Preferred terms and issuers (24B).** How many distinct US issuers have a listed non-convertible $25 series? For each: call date, reset formula, benchmark fallback, ex-date and accrual convention.
7. **Published evidence.** Summarise the main studies and their reported size and decay for: dividend pay-date effects, ETF flow reversal, index rebalancing after 2015, closed-end fund discount reversal, attention and retail buying, and patent grant returns. I recall literature on all six but have not checked it. A well-documented effect lowers the prior and becomes the baseline.
8. **NAV publication times (24C).** For the ten largest closed-end fund sponsors: daily publication time, correction policy, archive and terms for automated use.
9. **Patent traces (24E).** For a published US application, on what date does each step (allowance, fee payment, issue notification, grant) become publicly visible? Does the current portal need a verified account?
10. **Foreign disclosure feeds (24G).** Do the Japanese, Korean, Taiwanese and Hong Kong disclosure systems give timestamped history, free access and reuse rights? How long before the matching Form 6-K do filings appear?
11. **Wikimedia (24A).** When is each hourly file published after the hour closes? Have files been revised or bot filtering changed since 2025? Is there a dated source for brand ownership?

## Decisions for Kevin

- **Volume in a price-blind test.** [ADR 0008](../../adrs/0008-price-blind-kill-tests-and-embargo.md) excludes prices and returns and does not mention volume. Earlier audits read no volume either. 24D, 24F and 24H need volume at the second step. Their first step can use an assumed turnover band instead.
- **Archive screens.** Whether a dated-event family may use pre-November 2026 SIP history, under its own registration, as H-1 does.
- **Reserve list.** The agenda still carries A to E. This page proposes demoting A and dropping E.

## Data limits that apply to every falsifier

Use only documents accepted before 2026-11-01. N-PORT reports for periods ending 2026-09-30 may be filed inside the protected window, so stop at the period ending 2026-06-30 and check each acceptance time. Duet did not fetch any of this. The counts need EDGAR access on the desktop or an answer from the external team.

# Astra Run 3 · Non-Kalshi, Non-HFT, High-N Frontier Search

- **Timestamp:** `2026-12-15 06:07 UTC` (`2026-12-15 01:07 EST`)
- **Base revision:** `4de24e81`
- **Harness & model:** `opencode run -m openai/gpt-6.3-astra#high` (isolated dir `/tmp/astra-run3-nonkalshi`, `task-523`)
- **Scope:** High-$N_{\text{eff}}$ ($\ge 450+/90\text{d}$), non-HFT, US-executable candidates strictly excluding Kalshi, Run 1 F1–F3/Rank 5, Run 2 Ranks 1–8, and parked Studies A/B/C/E.
- **Note:** All liquidity, borrow, fee, and effective-$N$ assumptions remain `[UNVERIFIED]` planning numbers until Gate 1 verification and `$0` price-blind tests. Prepared EDGAR filing-index manifest (`blind-edgar-index.zip`, sha256 `e35d7a36c62c09ca0910bf30e4e6cdd37bd0b1bec7fda48f7b1dcfc5118a7ec5`, zero market prices/returns, all windows strictly pre-`2026-11-01`) is kept in coordinator scratch outside Git.

---

I found a material counting issue in the SEC archives: 11,608 Schedule 13G/G-A index rows reduced to 5,804 filings, with 1,451 on one day. I’m using deduplicated counts and testing how much density survives clustering before ranking the ideas.
# Run 3 — US-executable structural alpha selection

**Recommendation: advance three candidates to a $0, price-blind Gate 1: management-transition economics, recurring non-GAAP adjustments, and institutional disclosure cascades.** The first two have particularly credible event density. The third has unusually good machine-readable coverage but already shows evidence that a simple implementation is insufficient.

I would not authorize live capital for any candidate yet.

## Methodology and exclusion audit

- Applied all Run 1, Run 2, parked-study and venue exclusions. No excluded market data was used.
- Restricted execution to US-listed common equities and unleveraged US sector ETFs through a US brokerage.
- Downloaded and examined SEC filing indexes, submissions metadata and three historical 13F datasets. **No historical market-price or quote series entered the analysis.**
- Counted distinct issuers and disclosure events rather than treating filing rows, reporting entities or securities within a basket as independent bets.

### Empirical density findings

The following are measured archive counts, before liquidity, semantic and execution filters:

- **8-K Item 5.02, excluding concurrent Item 2.02:** 2,137 and 1,789 distinct issuers in the two 2025 windows; 2,125 and 1,760 in the corresponding 2026 windows.
- **8-K Item 2.02:** 3,802 and 3,762 distinct issuers in 2025; 3,704 and 3,704 in 2026.
- **13F:** 1,787 and 1,781 distinct security-level early disclosure signals in the two 2025 windows under the preliminary filter described below.
- Schedule 13G illustrates why raw density is dangerous: 11,608 index entries collapsed to 5,804 unique filings, of which 1,451 appeared on just one day.

The 90-calendar-day windows are April 1–June 29 and July 1–September 28 of each year. I removed multi-registrant accessions from the reported 8-K issuer counts.

**Prepared research asset:** `blind-edgar-index.zip` (kept in coordinator scratch, sha256 `e35d7a36c62c09ca0910bf30e4e6cdd37bd0b1bec7fda48f7b1dcfc5118a7ec5`, not committed) — eight event manifests plus historical context indexes, containing accession numbers, filing dates, acceptance timestamps and SEC source URLs. No trading prices or returns.

The SEC explicitly permits free access and reuse of EDGAR public filings, provides [machine-readable submissions and bulk downloads](https://www.sec.gov/search-filings/edgar-application-programming-interfaces), and specifies [fair-access requirements](https://www.sec.gov/search-filings/edgar-search-assistance/accessing-edgar-data). See also its [reuse policy](https://www.sec.gov/about/webmaster-frequently-asked-questions).

## Common execution and confirmation assumptions

**Execution:** IBKR Pro, SMART-routed marketable limit orders, regular session. Trade the contemporaneously identified common share against an equal-dollar sector ETF: XLK, XLF, XLE, XLV, XLI, XLY, XLP, XLU, XLB, XLRE or XLC. Use SPY only as a preregistered fallback. Require valid locates; skip restricted or expensive shorts.

**Costs, round trip, per $5,000 stock leg plus $5,000 hedge:**

- Published tiered commission: $0.0035/share, $0.35 minimum; clearing $0.00020/share; modeled liquidity removal $0.003/share. [Broker schedule](https://www.interactivebrokers.com/en/pricing/commissions-stocks.php) · [Exchange schedule](https://www.interactivebrokers.com/en/accounts/fees/INETstkfee.php)
- At illustrative $50 stock/$100 ETF prices, approximately **5.2 bp** in combined round-trip explicit fees, including regulatory charges. [SEC transaction fee](https://www.sec.gov/rules-regulations/fee-rate-advisories/2026-2) · [FINRA schedule](https://www.finra.org/rules-guidance/rule-filings/sr-finra-2024-019/fee-adjustment-schedule)
- **R — regular liquidity:** stock half-spread 2–5 bp, slippage 1–3 bp; ETF half-spread and slippage 0.5–1 bp each, per execution. **13–25 bp all-in intraday [UNVERIFIED].**
- **E — event liquidity:** stock half-spread 4–8 bp, slippage 2–5 bp; same hedge assumptions. **19–35 bp all-in intraday [UNVERIFIED].**
- Overnight add approximately **2 bp/calendar day [UNVERIFIED]** at 6% funding plus 1% borrow, without assuming short-proceeds interest. Exclude dividend crossings and borrow above 3% annualized. Recalculate actual costs from received quotes, share sizes and daily borrow marks.

**Data budget:** IBKR publishes professional Network A/B/C L1 rates of $45/$25/$25, totaling **$95/month** for one subscriber. [Pricing](https://www.interactivebrokers.com/en/pricing/market-data-pricing.php). Permission for this lab's automated non-display processing, retention and shared internal research use at that price is **[UNVERIFIED]**. Obtain confirmation before prospective automated capture; a displayed subscription alone does not establish those rights. All six Gate 1 tests are independent of that subscription.

**Confirmation model:** Planning estimates below use

\[
N_{\rm eff}=\frac{N}{1+0.18k_i+0.01k_d+0.04k_s+0.003k_f+0.05k_b}
\]

where \(k\) is the mean number of other observations sharing issuer, trading day, sector-day, common-factor week and source batch respectively. These residual correlations are explicit **[UNVERIFIED]** planning assumptions. Replace them with prospective multilevel cluster-robust variance estimates.

MDE is the detectable **net** mean at 80% power, two-sided familywise 5% across three selected hypotheses: approximately \(3.24\sigma/\sqrt{N_{\rm eff}}\). The table reports assumed residual volatility and corresponding MDE in basis points. All projected eligible counts, effective sample sizes, volatility and MDE estimates are **[UNVERIFIED]**.

## Unified ranking

| Rank | Candidate & Arena | US-Executable Leg & Venue | Constrained Counterparty / Why It Persists | Est. 90d N_eff (with dependence discount) & Confirmable MDE | Strongest 20-Line Baseline & Structural Headroom | Homelab PIT Capture Feasibility & Terms/Cost | Single Deadliest Kill Assumption & Exact $0 Gate 1 / 48h Falsification Test |
|---:|---|---|---|---|---|---|---|
| **1** | **Management-transition economics** — 8-K 5.02; Arena 1 | Named issuer common, NYSE/Nasdaq, versus sector ETF. Example: CME/ XLF. Long orderly succession; short economically adverse departures. 10:00–15:45 ET. **E: 19–35 bp.** | Governance-sensitive institutions and analysts may need human review before changing positions. Issuers describe economically different separations with nearly identical language. | 850 eligible ÷ 1.37 = **620**; cluster vector (0,16,3,30,0). σ 180 → **23.4 bp**. | Role, resignation words, interim appointment, announcement lag and issuer turnover history. **Increment:** match the outgoing executive to prior proxy compensation, actual severance eligibility, vesting overrides, replacement overlap and board mandate. | $0 EDGAR 8-K, EX-10, DEF 14A. HTML and text. [Actual transition agreements](https://www.sec.gov/Archives/edgar/data/1156375/000119312526273442/d129556d8k.htm). | **Economically distinguishable events are too rare.** Replay both 2026 manifests; deduplicate people and routine updates. Kill below 850 genuinely scoreable issuers/window or 15% structural reclassification. |
| **2** | **Recurring exclusions disguised as adjustments** — 8-K earnings exhibits; Arena 1 | Issuer common versus sector ETF, e.g. TRMB/XLK. Short deteriorating normalized earnings; long genuine improvement. Next regular session 10:00–15:45. **E: 19–35 bp.** | Headline feeds and mandate-driven portfolios often consume management-defined adjusted metrics. Cross-quarter reconciliation definitions move faster than standardized financial models. | 1,450 ÷ 2.40 = **604**; (0,82,10,60,0). σ 240 → **31.6 bp**. | Adjusted EPS growth, GAAP EPS growth, total adjustment gap and historical gap z-score. **Increment:** identify renamed recurring adjustment families, asymmetric gain/loss treatment, changing tax conventions and double-counted reconciliation rows. | $0 EDGAR EX-99 earnings exhibits only. [SEC interpretive guidance](https://www.sec.gov/rules-regulations/staff-guidance/corporation-finance-interpretations/non-gaap-financial-measures) · [Actual reconciliation](https://www.sec.gov/Archives/edgar/data/864749/000086474925000243/a2025q2-8kex991.htm). | **Structural accounting normalization adds no independent information.** Require 1,450 comparable issuer histories/window and ≥5% relative reduction in next-quarter normalized-margin prediction error versus baseline. |
| **3** | **Institutional disclosure cascade** — staggered 13F reporting; Arena 1 | Disclosed common stock versus sector ETF, e.g. MSFT/XLK or JPM/XLF. Follow predicted remaining directional disclosure imbalance. Next session 10:00 to following session 10:00. **R plus carry: 15–31 bp.** | Managers disclose asynchronously under statutory deadlines. Copycat portfolios and investment committees cannot react to undisclosed holdings. Manager families and model portfolios create misleading apparent consensus. | 1,150 ÷ 2.125 = **541**; (0,47,7,75,3). σ 150 → **20.9 bp**. | Net number of early managers increasing versus decreasing shares, adjusted for portfolio-wide changes. **Increment:** reconstruct independent manager families, overlapping discretion, historical reporting order and directional co-positioning graph to forecast still-unreported disclosures. | $0 [SEC 13F structured datasets](https://www.sec.gov/data-research/sec-markets-data/form-13f-data-sets), then live XML accessions. No use of portfolio market values. | **The manager graph cannot beat raw early breadth.** Freeze graph before each 2026 quarter; predict subsequent seven-day disclosure direction. Require ≥3 percentage-point accuracy improvement and 1,150 eligible decisions/window. |
| **4** | **Dividend-payment reinvestment pressure** — corporate actions; Arena 2 | Long ordinary-dividend payer versus sector ETF, e.g. AAPL/XLK. Enter payment-date 15:40, exit next session 10:30. **R plus carry: 15–31 bp.** | Broker reinvestment programs purchase shares after receiving distributed cash. Execution is operationally scheduled rather than valuation-sensitive. | 1,050 ÷ 1.99 = **528**; (0,45,9,60,0). σ 100 → **14.1 bp**. | Dividend yield, payment-date indicator, weekday and previous dividend change. **Increment:** distinguish shareholder reinvestment exposure, direct issuance versus market purchases, declared payment dates and broker-specific processing calendars. | $0 SEC dividend declarations, historical proxies and public plan documents. [IBKR explicitly documents next-morning reinvestment](https://www.interactivebrokers.com/support/faq/content/overview-dividend-reinvestment-program-drip-1163238654). Aggregate enrollment and timing **[UNVERIFIED]**. | **Actual market-purchase exposure is unobservable.** Extract ordinary dividend schedules from 2025–26 8-Ks. Kill below 1,050 independently mapped payer events/window or if contract evidence cannot separate market purchasing from issuance. |
| **5** | **Patent prosecution outcome surprises** — USPTO regulatory dockets; Arena 3 | Issuer common versus sector ETF, e.g. QCOM/XLK or MDT/XLV. Long meaningful allowance, short materially adverse prosecution outcome. Next session intraday. **R: 13–25 bp.** | Product and licensing analysts must interpret legal scope, while generic feeds count grants. Subsidiary ownership and continuation families obscure economic attribution. | 1,750 ÷ 2.48 = **706**; (2,38,10,80,2). σ 175 → **21.3 bp**. | Assignee-normalized allowance/rejection counts, examiner and technology-class historical rates. **Increment:** resolve assignee ownership, continuation families and surviving independent-claim scope against previously public applications. | $0 [USPTO Open Data Portal](https://data.uspto.gov/), daily file-wrapper deltas and document API. [Verified account required](https://data.uspto.gov/support/universal-registration); [rate limits](https://data.uspto.gov/apis/api-rate-limits). Specific commercial reuse interpretation **[UNVERIFIED]**. | **Most apparently new outcomes were already inferable or economically redundant.** Replay 90 days of 2025 deltas; suppress previously public outcomes and family duplicates, cap one issuer decision per five sessions. Kill below 1,750 surviving events or <85% audited ownership precision. |
| **6** | **Retail attention migration through product–parent graphs** — Wikimedia; Arena 4 wildcard | Parent common versus sector ETF, e.g. NKE/XLY or META/XLC. Long accelerating parent-directed attention, exit same session. **R: 13–25 bp.** | Retail attention is constrained by discovery and trading hours. Product publicity frequently precedes recognition of the investable parent; simple ticker feeds miss private subsidiaries and brands. | 2,100 ÷ 2.70 = **778**; (3,47,10,80,1). σ 160 → **18.6 bp**. | Hour-of-week pageview z-score, recent momentum, minimum traffic and company-page spike. **Increment:** historically valid brand/product ownership graph, redirects, cross-language synchronization and product-to-parent attention transfer. | $0 [hourly Wikimedia dumps](https://dumps.wikimedia.org/other/pageviews/) under [CC0](https://dumps.wikimedia.org/other/pageviews/readme.html). Stream-filter compressed files locally. Publication lag and issuer coverage **[UNVERIFIED]**. | **Attention does not propagate to the investable parent.** Freeze ownership mappings at June 2025; replay July–September hourly files. Kill below 2,100 independent episodes or <10% relative improvement predicting next-six-hour parent-page anomalies. |

The vector order is issuer, day, sector-day, factor-week, source-batch. A zero issuer term for the first four assumes one decision per issuer per window.

**Sensitivity:** Doubling every assumed residual correlation reduces the effective counts to approximately **489, 382, 354, 352, 442 and 477**, respectively. Rank 1 is therefore the most attractive combination of density and plausible structural interpretation. Ranks 4–6 have substantially less empirical support for scoreable event density.

The table's MDE is incremental to costs. For example, Rank 1 needs approximately **42–58 bp gross expected movement** to detect a 23 bp net advantage within one window under the stated assumptions. That is a demanding economic hurdle.

## Top-three selection — exact $0 tests to start tonight

### Common protocol

Use April 1–June 29 and July 1–September 28, 2026 as separate validation windows. Use 2025 and earlier documents for development. Freeze rules before opening validation outcomes.

- Download the prepared indexes and retrieve only necessary documents, using a declared organization/contact user agent and a conservative aggregate rate of two SEC requests/second.
- Use the filing's contemporaneous security title, exchange and symbol. Reject ambiguous mappings, OTC securities, warrants, funds and acquisition vehicles. Do not substitute today's surviving ticker universe.
- Mask trading-price fields, market values, prices embedded in compensation tables and subsequent market commentary. Retain accounting amounts, contractual amounts, dates and share quantities.
- Historical timestamps establish document ordering for feasibility tests only. For live evaluation, define `known_at` as successful local receipt and validation of every required input. Log content hash, accession, receipt time, parser version, decision and rejection reason.
- Require both windows to clear the density test separately. A price-blind pass establishes feasibility and structural differentiation, **not trading profitability**.

### 1. Management-transition economics — select first

**Inputs:** `2026/04-01-5.02.tsv`, `2026/07-01-5.02.tsv`, historical context manifests and referenced employment agreements.

**Hours 0–12**

1. Collapse same-issuer decisions within 90 days, keeping the earliest qualifying disclosure.
2. Classify actual departures, appointments, board changes and material compensation amendments.
3. Remove routine annual awards, previously announced effective dates, duplicate announcements and amendments containing no new economics.
4. Match each retained person to their previous proxy or employment arrangement.

**Hours 12–36**

Produce two independent classifications:

- Baseline: role, departure versus appointment, interim language, announced reason and notice period.
- Structural: contractual termination category, severance versus existing entitlement, accelerated versus forfeited vesting, transition-service obligations, permanent replacement coverage and vacancy duration.

Assign the structural direction using only terms knowable at the event. Do not treat the absence of a disclosed disagreement as proof of voluntary departure.

**Hours 36–48 — kill unless all pass:**

- ≥850 scoreable distinct issuers in each window.
- ≥15% directional or material severity reclassification versus baseline.
- ≥90% agreement with independent manual review of 100 deterministically sampled records.
- Recomputed planning \(N_{\rm eff}\ge450\) using actual event clustering.

**Why first:** The 2026 archive already contains enough raw breadth that this candidate can lose roughly half its issuer universe to semantic filtering. Its filing dates are also materially less concentrated than earnings disclosures.

### 2. Recurring non-GAAP adjustments — select second

**Inputs:** Corresponding `2.02.tsv` manifests, exclusively Item 2.02 releases and their earnings exhibits.

**Hours 0–12**

Build rolling five-release issuer histories. Extract GAAP operating income, comparable adjusted operating income or adjusted EBITDA, revenue and reconciliation components. Maintain separate metric families; never compare EBITDA mechanically with operating profit.

**Hours 12–36**

Freeze a component dictionary covering restructuring, integration expenses, acquisition charges, litigation, compensation, impairment and other adjustments.

For each current release:

1. Reconstruct the reconciliation mathematically.
2. Match adjustment families across renamed rows.
3. Identify exclusions occurring in at least two of the preceding four releases.
4. Recalculate normalized profitability after restoring recurring operating expenses.
5. Compare against the simple historical aggregate-gap baseline.

Use 2025 events with subsequent public releases as the labeled accounting test. Use the 2026 windows for frozen extraction and density validation, restricting any labels to those actually published before November 1, 2026.

**Hours 36–48 — kill unless all pass:**

- ≥1,450 comparable issuer histories per window.
- ≥90% reconciliation accuracy within disclosed rounding tolerance.
- ≥15% materially different structural rankings from baseline.
- ≥5% lower out-of-sample median absolute error forecasting next-quarter normalized profitability, with improvement present in both development-year windows.
- Planning \(N_{\rm eff}\ge450\) after measured clustering.

**Why second:** There is genuine document-understanding work here. The [SEC itself identifies repeatedly occurring expenses](https://www.sec.gov/rules-regulations/staff-guidance/corporation-finance-interpretations/non-gaap-financial-measures) as potentially misleading exclusions. The main commercial risk is that specialized earnings-data vendors already normalize the economically important cases.

### 3. Institutional disclosure cascades — select conditionally

This candidate has already received a preliminary price-blind falsification test.

I examined the SEC's December 2024–February 2025, March–May 2025 and June–August 2025 13F archives. The preliminary screen used original holdings reports, common-share rows, sole investment discretion, blank other-manager fields, 20–300 qualifying holding rows, at least 15 continuing positions and a 10% position-change threshold relative to the manager's median continuing-position change.

The first daily net breadth crossing of ±2 within the first 42 calendar days produced:

- **Spring 2025:** 1,787 security signals; 1,143 with nonzero subsequent seven-day disclosure imbalance. Adjusted breadth accuracy **58.18%**, raw breadth **58.01%**.
- **Summer 2025:** 1,781 signals; 1,111 with nonzero subsequent imbalance. Adjusted breadth accuracy **54.46%**, raw breadth **54.77%**.

These are disclosure-direction results, not returns. **The simple portfolio-wide normalization failed to demonstrate repeatable incremental value.**

The remaining hypothesis must be materially stronger.

**Hours 0–12:** Download the official [December 2025–February 2026](https://www.sec.gov/files/structureddata/data/form-13f-data-sets/01dec2025-28feb2026_form13f.zip), [March–May 2026](https://www.sec.gov/files/structureddata/data/form-13f-data-sets/01mar2026-31may2026_form13f.zip) and [June–August 2026](https://www.sec.gov/files/datastandardsinnovation/data/form-13f-data-sets/01jun2026-31aug2026_form13f.zip) archives. Exclude `VALUE` entirely.

**Hours 12–36:**

1. Reconstruct manager families from CIK, CRD, other-manager and shared-discretion relationships.
2. Learn historical reporting order and co-positioning relationships from pre-window reports only.
3. Collapse near-identical manager portfolios into independent voting groups.
4. Replay early disclosures chronologically, retaining one first-threshold event per security.
5. Predict the net direction of independent managers still undisclosed over the subsequent seven calendar days.
6. Compare against raw breadth on identical events. Score zero subsequent imbalance separately rather than silently dropping these decisions.

**Hours 36–48 — kill unless all pass:**

- ≥1,150 uniquely mapped, eligible issuer decisions/window.
- ≥3 percentage-point directional accuracy improvement over baseline in each window.
- Improvement survives removing the five largest manager families and the busiest filing day.
- Planning \(N_{\rm eff}\ge450\) after residual manager-family and date clustering.

**Final selection: prioritize Rank 1, run Rank 2 as the independent challenger, and retain Rank 3 only if the manager-graph test clears its explicit incremental-value hurdle. Spend $0 on market data until those gates close.**

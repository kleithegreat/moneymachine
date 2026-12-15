# Astra Run 4 (Session #3) · $0 Live-Edge Data Sources & Workarounds

- **Timestamp:** `2026-12-15 15:06 UTC` (`2026-12-15 10:06 EST`)
- **Base revision:** `2bd0e498`
- **Harness & model:** `opencode run -m openai/gpt-6.3-astra#high` (isolated dir `/tmp/astra-run4-free-data`, `task-769`)
- **Scope:** Strictly `$0/month` data budget (no `$99/mo` Alpaca feed); **flag-not-kill T&C policy** (`2026-12-15` directive: flag T&C, data-rights, and US-access caveats for human review rather than auto-disqualifying); evaluates free workarounds for `F1`–`F3`/`Form 4`, existing cluster `Hyperliquid` (`mmrec`/`mmvault`) data, personal-account `Kalshi`, and other `$0` US-executable feeds.
- **Note:** Companion scratch notes saved outside Git (`scratch/astra-run4-notes/`). Unverified cost, latency, and `N_eff` estimates remain `[UNVERIFIED]` planning scenarios.

---

I’ll check the feed entitlements, trading costs, and access terms against primary sources. I’ll also separate measured evidence from planning assumptions, especially where thousands of quotes may represent only a handful of independent trades.
I’ll use the same standard for every candidate: compare net P&L against a simple baseline on the same opportunities, and count independent events rather than messages or contracts. The 48-hour tests can rule out bad data or uneconomic fills; they can’t confirm an edge.
The source checks are running in parallel, including Hyperliquid execution routes, Kalshi settlement rules, and free equity-feed alternatives. I’ll consolidate them into one ranked selection with explicit cost assumptions, confirmation thresholds, and three $0 tests.
Alpaca Basic has a useful workaround: historical SIP trades and quotes can audit an IEX decision after the 15-minute cutoff. They can’t recover what the strategy knew live. I also found a potential consolidated Level 1 alternative through Tradier Lite, but its trading-use requirement and inactivity fee make it conditional for this budget.
The F3 schema check passed on seven issuer files covering NVDA and TSLA for one date. I also found a day-92 NVIDIA insider sale that an earlier Form 144 already reported as completed. That makes Form 144 essential to the Item 408 audit: a disclosed plan and a disclosed sale carry different information.
# $0 live-edge selection — December 15, 2026

**Recommendation: prioritize Hyperliquid order-flow toxicity → US-traded IBIT, start F3 daily holdings capture immediately, and finish the Form 4 prior-disclosure audit.** Keep the subscription budget at **$0/month**.

The research produced three particularly useful discoveries:

- **F3 passed a one-day holdings-schema check** across seven actual GraniteShares/Direxion files.
- **Form 4 has a demonstrated information-leakage problem:** an NVIDIA day-92 insider sale was already disclosed through Form 144 before Form 4 appeared.
- **Hyperliquid funding jumps are much less frequent than the hourly settlement schedule suggests:** only nine BTC funding changes ≥0.25 bp across 2,160 observed hourly settlements.

No candidate has demonstrated positive live net expectancy yet.

**Companion report & research notes kept in coordinator scratch (`scratch/astra-run4-notes/`, not committed).**

---

## Part A — Can we replace the $99 Alpaca subscription?

### F1 — Sell-program exhaustion: ❌ No equivalent live substitute

Alpaca Basic provides real-time IEX and historical consolidated SIP trades and quotes outside the latest 15-minute window. This makes **free retrospective validation** possible.

[IEX's Q3 2026 statistics](https://www.iexexchange.io/news#stats) report 4.3% overall and 5.3% intraday market share, somewhat better than the assumed 2%.

But let:

- \(p\) = IEX fraction of consolidated volume.
- \(i\) = IEX signed imbalance.
- \(o\) = remaining venues' signed imbalance.

Then consolidated imbalance is:

\[
I=pi+(1-p)o,\qquad o\in[-1,1]
\]

Even with **100% selling on IEX**, \(i=-1\):

- At 2% coverage, \(I\in[-1,+0.96]\).
- At 5.3% coverage, \(I\in[-1,+0.894]\).

You cannot even identify the direction of consolidated flow from this observation alone.

**Verdict:** Keep the existing F1 implementation for delayed SIP replay. An IEX-native exhaustion strategy is a separate hypothesis requiring validation against consolidated triggers.

### F2 — Persistent options demand: ❌ No equivalent live substitute

[Alpaca's indicative feed](https://docs.alpaca.markets/docs/historical-option-data) delivers delayed trades and modified quotes. Basic provides 200 indicative quote subscriptions rather than 1,000 OPRA quotes.

A $1 option trade could represent:

- Aggressive selling against a $1.00/$1.05 market.
- Aggressive buying against a $0.95/$1.00 market.

Without synchronized genuine quotes, these observations are indistinguishable.

For an exponentially decaying predictive signal with half-life \(H\) minutes, the remaining edge after a 15-minute delay is:

\[
\frac{\alpha_{15}}{\alpha_0}=2^{-15/H}
\]

| Assumed half-life | Remaining edge |
|---|---:|
| 1 minute | 0.003% |
| 3 minutes | 3.125% |
| 5 minutes | 12.5% |
| 15 minutes | 50% |
| 60 minutes | 84.1% |

These are mathematical scenarios, not measured F2 decay rates **[UNVERIFIED]**.

**Verdict:** Free historical OPRA prints can support a slower, unsigned activity experiment. They cannot establish equivalent live signed persistent demand.

### F3 — Leveraged ETF reset: ✅ Conditional PASS

**Actual schema check completed December 15:**

- GraniteShares: NVDL, NVD, TSLR, TSDD — binary XLS, fractional weights, signed swap notionals.
- Direxion: NVDU, NVDD, TSLL — CSV, percentage-point weights, direct stock plus signed swaps, sometimes blank swap tickers.

The expected zero-flow rebalance demand is:

\[
D=A\,L(L-1)r
\]

For a hypothetical +1% NVDA move, the four sampled NVDA funds imply approximately **+$40.99 million of target exposure adjustment**. That does not establish actual dealer stock purchases.

Use fresh IEX prices at 15:25 ET, submit the closing exit before the broker cutoff, and audit execution afterward against delayed SIP.

Critical pitfall: a 1% redemption can cancel a +2 leveraged fund's theoretical rebalance demand following a 1% underlying increase.

[GraniteShares holdings](https://graniteshares.com/etfs/nvdl/) · [Direxion holdings](https://www.direxion.com/holdings/NVDU.csv) · [Federal Reserve rebalance derivation](https://www.federalreserve.gov/econresdata/feds/2014/files/2014106pap.pdf)

### Form 4 Selling: ✅ Feed PASS; novelty unresolved

The 1–3-day holding period is compatible with free EDGAR and equity feeds.

However, an actual regression fixture demonstrates why the pending disclosure check matters:

**NVIDIA / Jensen Huang, 2025**

- March 20: plan adopted.
- May 28: [Item 408 disclosed the plan](https://www.sec.gov/Archives/edgar/data/1045810/000104581025000116/R23.htm).
- June 20: day-92 sale; [Form 144 proposed 50,000 shares](https://www.sec.gov/Archives/edgar/data/1045810/000192109425000709/0001921094-25-000709.txt).
- June 23, 16:25 ET: [subsequent Form 144 reported that completed sale](https://www.sec.gov/Archives/edgar/data/1045810/000192109425000713/0001921094-25-000713.txt).
- June 23, 18:49 ET: [Form 4 arrived](https://www.sec.gov/Archives/edgar/data/1045810/000104581025000143/0001045810-25-000143-index.html).

**Add Form 144 to the Item 408 prior-disclosure check.** Existing knowledge of a plan, proposed execution and confirmed execution are three different information states.

### Remaining free-feed workarounds

- **[Tradier Lite](https://docs.tradier.com/market-data):** strongest conditional alternative discovered. Consolidated real-time Level 1 equities and options at $0/month, subject to trading-at-Tradier requirements, personal-use restrictions and a $50 annual inactivity fee below two trades. Exact OPRA event equivalence and symbol capacity **[UNVERIFIED]**.
- **[IBKR](https://www.interactivebrokers.com/en/pricing/market-data-pricing.php):** complimentary streaming is nonconsolidated. Paper inherits permissions. Regulatory snapshots can incur charges even on paper and exclude ETFs/options. Do not assume the advertised waiver covers the API.
- **Yahoo/Stooq:** useful historical cross-checks; no verified equivalent consolidated live feed. Flag automation, commercial-use and redistribution restrictions.
- **NasdaqTrader:** useful directories, halts and trading calendars. Real-time NOII is subscription-based.
- **[FINRA TRF short volume](https://www.finra.org/finra-data/browse-catalog/short-sale-volume-data/daily-short-sale-volume-files):** useful next-day context. Published by 18:00 ET; neither short interest nor net aggressive selling. Flag website AI/extraction restrictions separately from developer API terms.

---

## Part B — Unified ranking

### Confirmation Wall and cost assumptions

All projected sample counts, signal frequencies, realized slippage, return SDs and resulting MDEs below are **[UNVERIFIED] planning scenarios**. The deliberately conservative ranking considers research costs and execution plausibility alongside sample density.

For a single frozen hypothesis, 80% power and two-sided 5% significance:

\[
N_{\mathrm{eff}}=\frac{N_{\mathrm{eligible}}}{\text{variance inflation}},
\qquad
MDE=\frac{2.80\,\sigma_{\mathrm{paired}}}{\sqrt{N_{\mathrm{eff}}}}
\]

Assumed paired SD: 40 bp for short-horizon crypto/equity trades, 300 bp for Form 4, 500 bp for offerings and 50¢ for $1 binary contracts.

**Execution cost keys:**

- **E — US equities:** illustrative 100 shares × $50, 2¢ spread, 2 bp slippage per leg and applicable regulatory fees → **8.24 bp round trip**, or **6.24 bp** with an auction exit. Actual execution costs **[UNVERIFIED]**. Add borrow, financing, dividends, impact and hedge costs where applicable.
- **K — Kalshi:** standard taker fee \(0.07Cp(1-p)\) dollars, subject to [series overrides and rounding](https://kalshi.com/fee-schedule). A 50¢ purchase requires 51.75¢ expected settlement value. Buying at 50¢ and immediately selling at 49¢ loses approximately **4.5¢** including fees.

| Rank | Candidate | $0 Data Source & Workaround | Execution Venue & All-In Costs | Est. 90d N_eff & MDE | Strong 20-Line Baseline vs. Structural Edge | T&C / Legal / US-Access Caveats (Flagged for Human) | Cheapest $0 48h Test |
|---:|---|---|---|---|---|---|---|
| **1** | **HL BTC toxicity → IBIT** | Existing `mmrec` trades/L2; Alpaca IEX; delayed SIP audit | US long/flat IBIT. E ≈8.24 bp illustrative; no perp funding | **50; 15.8 bp** | BTC/IBIT momentum, QQQ, volatility, spread and clock vs aggressive buying with depleted opposing liquidity and failed refill | HL US interface restriction; data rights; Alpaca nonprofessional/entity classification | Synchronize both feeds; measure executable 12-minute returns at realistic delays |
| **2** | **F3 single-stock ETF reset** | Seven verified issuer files; free IEX; historical SIP | Underlying at 15:26 → primary auction. E ≈6.24 bp plus applicable borrow | **25; 22.4 bp** | Matched momentum, sector, volatility and liquidity vs predicted reset dollars divided by lagged closing volume | Issuer automation/retention; Reg SHO; broker auction deadlines | Capture files twice daily; reconcile exposures; compare pressure against shuffled AUM |
| **3** | **Form 4 Side B novelty** | EDGAR 10-Q/10-K Item 408, 144/144-A, 4/4-A | US equities, 1–3 days. E plus borrow, recalls and financing | **≈3; insufficient** | Frozen strongest existing baseline plus prior plan/sale knowledge vs genuinely new first execution | SEC access policy, reporting exceptions, short-sale eligibility | Blind-check approximately 23 existing disagreements and random agreements |
| **4** | **HL BTC flow → US BIP perpetual futures** | Existing recorder + Coinbase public derivatives book | Coinbase Derivatives via IBKR. **15.90 bp** observed-book estimate; **18.11 bp** stressed, plus funding | **288; 6.6 bp** | Local basis, momentum, depth and funding vs incremental HL liquidity shock | US futures approval; Coinbase algorithm/AI consent; IBKR API entitlement | Mirror candidate #1 continuously, both signs; simulate one-contract sweeps |
| **5** | **Kalshi weather precision** | Free NOAA METAR, NWS forecast vintages and member order book | K; one liquid contract/city-day held to settlement | **129; 12.3¢** | Forecast-residual model and market midpoint vs rounding-aware running-high probabilities | Developer Agreement vs Data Terms; TWC rights; source affiliation and settlement revisions | Record precise temperature reports, false crossings and executable depth at +30/+120s |
| **6** | **Kalshi secondary-league soccer coherence** | Member API: regulation result, totals and spreads | K per leg; include partial fills, unwind and non-atomic execution | **30; 25.6¢** | Normalized three-way prices vs coherent score distribution fitted to non-target lines | Sports geofencing, prohibited participants, abandonment, extra-time and fair-price clauses | Freeze T−30-minute books; simulate synchronized fills and failed-leg unwind |
| **7** | **Priced 424B5 offering rebound** | EDGAR + public issuer pricing announcements | US secondary-market long; E plus small-cap impact and gap risk | **20; 313 bp** | Matched gap-down controls vs primary issuance discount and supply/ADV pressure | Reg M 105, issuer website terms, offering eligibility | Blind-screen 50 consecutive supplements and measure earlier pricing disclosures |

### What the Confirmation Wall actually permits

The illustrative effective counts use:

- IBIT: \(62 \times 24 \times 5\% / 1.5\).
- F3: \(62 \times 50\% / 1.25\).
- Form 4: \(62 \times 1 \times 15.3\% \times 50\% / 1.5\).
- BIP: \(90 \times 96 \times 10\% / 3\).
- Weather: \(90 \times 15 \times 20\% / 2.1\).
- Soccer: \(90 \times 5 \times 10\% / 1.5\).
- Offerings: \(62 \times 0.4 / 1.25\).

At 180 days, assuming stationarity, roughly double those effective counts and divide MDE by \(\sqrt2\).

**The uncomfortable result:** detecting a 5 bp incremental edge at 40 bp paired SD requires approximately **502 independent observations**. BIP is the only ranked scenario approaching that density within 180 days, and its execution hurdle is substantial.

Use chronological holdouts, date/week block bootstrap, issuer clustering, overlapping-position controls and multiplicity-adjusted inference. Require positive stressed net P&L against both cash and the frozen baseline. Missing fills and rejected orders belong in portfolio results.

---

## Why the ranking favors these mechanisms

### Hyperliquid: exploit information rather than reproduce funding

The public API returned 2,160 BTC hourly funding observations from September 16 through December 15:

- **1,362** exactly at the 0.125 bp/hour plateau.
- **102** funding changes ≥0.10 bp.
- **Nine** changes ≥0.25 bp, concentrated on four UTC dates.
- **Zero** changes ≥1 bp.

That is a poor standalone funding-jump confirmation universe.

The tracked vault also returned 2,000 recent fills, of which 1,925 were crossed, with only **four distinct BTC orders**. Its observed short trades contradict its long-only description. Hourly collection is better suited to lagged crowding context than rapid copy/fade.

The preferred feature is therefore:

\[
\text{Shock}=
\frac{\text{signed aggressive USD over 60s}}
{\text{prior opposing top-five-level USD depth}}
\]

Condition on aligned imbalance and failure to replenish over five seconds. Compare against simple BTC returns to establish whether book structure adds information.

Evaluate HIP-3 NVDA/TSLA separately against the US premarket gap and QQQ. Approximately 13 weekends per 90 days is weak confirmation density, and the opening gap itself cannot be captured retrospectively.

**Direct execution economics:** [Hyperliquid base fees](https://hyperliquid.gitbook.io/hyperliquid-docs/trading/fees) imply approximately 3/6/9 bp maker–maker/mixed/taker–taker round trips before spread, adverse selection and funding. At the funding plateau, 72 hours of carry merely covers the taker–taker fee.

**Human review:** [Hyperliquid terms](https://app.hyperliquid.xyz/terms) prohibit US persons from the hosted interface and prohibit evasion. The terms distinguish the protocol from the interface. Direct US execution eligibility and systematic data-use rights remain **[UNVERIFIED]**.

For US alternatives, the observed BIP book was $45,270/$45,280 on December 15. With a 0.01 BTC multiplier and [$0.31 per side through IBKR](https://www.interactivebrokers.com/en/accounts/fees/Coinbase.php):

\[
\frac{\$0.62+\$0.10}{\$452.75}=15.90\text{ bp}
\]

Coinbase Advanced introductory spot taker fees imply approximately 180 bp round trip. CME public quotes are delayed. ETHA is a possible correlated extension; [BTF has liquidated](https://infomemo.theocc.com/infomemos?number=60026).

[Coinbase Market Data Terms §3.5](https://www.coinbase.com/legal/market_data) require particular human review for algorithmic development, validation, automation and AI usage.

### Kalshi: weather wins the personal-account comparison

**Actual December 15 production API cross-section**, approximately 09:53 ET:

- 24 active US city-high events.
- 144 binary strikes.
- 73 two-sided markets.
- Median two-sided spread: **2¢**.
- Median smaller-side displayed depth: **four contracts**.
- At midpoints of 10–90¢ and spreads ≤2¢, 15 cities supported one contract each way; only four cities supported ten.

A subsequent check of ten apparently exceeded temperature brackets found **zero offering ≥2¢ gross upside** from buying NO. Nine had no executable opposing bid.

That substantially weakens the obvious stale-bracket strategy.

The better hypothesis is **false temperature crossings**: [NWS explicitly documents](https://www.weather.gov/lot/weather_observations_faq) how an 80°F measurement can appear as 81°F following whole-Celsius reporting and reconversion.

Use precise METAR remarks, the correct station, local-standard climate day, missing-peak uncertainty and the actual settlement source. The sampled December contracts name [The Weather Company](https://weather.com/kalshi), drawing on NWS climate reports.

**ITF tennis:** December listings specify 50¢ settlements for pre-point withdrawals, while [generic contract terms](https://assets.kalshi.com/contract_terms/TENNISMATCHWINNER.pdf) specify discretionary last fair price. After a point, the official winner governs retirement outcomes. Resolve the contract-specific discrepancy before treating walkovers as mispricing.

**Soccer:** a coherent three-way package is only guaranteed profitable when executable asks plus all costs fall below the minimum joint payout across every applicable settlement state. Abandonment and discretionary fair-price provisions can break the usual $1 floor.

### Kalshi legal and data-use decision for the human

- [Developer Agreement §3](https://assets.kalshi.com/Kalshi-Developer-Agreement.pdf): supports API use and associated storage for the member's own trading.
- [Kalshi Builders](https://kalshi.com/builders): explicitly contemplates private trading bots.
- [Data Terms §§I–II](https://kalshi-public-docs.s3.amazonaws.com/kalshi-data-terms-of-service.pdf): impose broad website automation, analysis, sharing and AI/ML restrictions.
- Precedence between these provisions for systematic API research and institutional reuse is **[UNVERIFIED]**.
- Review personal-account ownership, shared homelab storage, employee access, model training, redistribution, physical-location restrictions, sports-event eligibility and source-agency/MNPI prohibitions separately.

### Other public-market candidates

Odd-lot tender priority is optional and capacity-limited. Schedule 13D activism deserves event-specific investigation but has disclosure lag; 13F is stale for short-horizon trading. ATM authorization does not establish actual issuance. PIPEs and warrant resets introduce financing and borrow complications.

Free MOO/MOC imbalance, VIX settlement and dividend-parity strategies lack verified synchronized executable feeds at the required timing **[UNVERIFIED]**.

Detailed evidence archived in coordinator scratch (`scratch/astra-run4-notes/`, not committed).

---

# Top three immediate $0 recommendations

## 1. Start Hyperliquid → IBIT paired capture

Reuse `mmrec`. Record IBIT and QQQ using Alpaca Basic, with delayed SIP reconciliation. Mirror BIP as the higher-density execution comparison.

- Freeze 15-minute decision intervals and a 12-minute holding horizon.
- Test positive BTC liquidity shocks against the strongest momentum baseline.
- Model measured latency plus 0.5/2/5-second stresses.
- Require ≥95% paired coverage and reliable receipt timestamps.
- Reject if the apparent lead disappears after latency or executable costs.

**Priority: highest potential reusable research infrastructure and US-executable signal.**

## 2. Activate F3 daily holdings collection

The initial schema check has passed. Begin prospective capture immediately to accumulate otherwise difficult-to-reconstruct point-in-time history.

- Archive raw issuer files before open and again by 15:20 ET.
- Validate dates, hashes, signed exposure, NAV, splits and leverage.
- Freeze the decision at 15:25 ET.
- Compare the pressure magnitude against matched momentum and shuffled-AUM controls.

**Priority: most implementation-ready existing equity strategy.**

## 3. Complete Form 4 Side B's blind novelty audit

Use the existing 150-bundle experiment without examining forward returns.

- Recheck approximately 23 disagreements plus randomized agreements.
- Join Item 408, Form 144, amendments and prior actual sales.
- Distinguish disclosed intent, proposed sales and confirmed execution.
- Count genuinely novel, tradable action changes after realistic availability and borrow gates.

**Priority: cheapest decisive falsification. Retire standalone Side B if no novel, executable disagreements survive.**

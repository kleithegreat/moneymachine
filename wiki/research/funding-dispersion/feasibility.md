# E · Feasibility: Cross-Venue Predicted Funding Dispersion

## 1. Field equivalence and qualification

Live venue documentation and REST checks ([Wave 8 field check](../../../audit/context/2026-12-13-funding-fields.md), [Wave 9 review](../../../audit/context/2026-12-13-wave9-sources.md), [Wave 10 REST probe](../../../audit/context/2026-12-13-wave10-probes.md#2-study-e--binance--okx--bybit-public-rest-metadataschema-probe)):
- **Binance:** Direct `developers.binance.com` fetches returned HTTP 202 / 0 bytes, and direct US-host REST calls (`fapi.binance.com` `/fundingInfo`, `/exchangeInfo`, `/premiumIndex`) returned HTTP `451` (CloudFront geo-block under the no-VPN/no-proxy rule). Indexed docs distinguish predicted (`@markPrice@1s` `r`, `premiumIndex.lastFundingRate`) from settled rates (`fundingRate`, `data.binance.vision`), while `/fapi/v1/fundingInfo` omits default 8h symbols, lacks effective-date history, and has no WebSocket stream.
- **OKX:** Public REST (`instruments?instType=SWAP` and `funding-rate?instId=ANY`) returned HTTP 200 across `549` live linear USDT perpetuals (`333` at 8h, `214` at 4h, `2` at 1h; `nextFundingRate` is `""` on all `549`, confirming OKX docs; `ts` lagged HTTP `Date` by `63–64s`, confirming asynchronous ~30–90s updates; `instruments` omits funding interval/rate fields).
- **Bybit:** Direct US-host REST calls (`api.bybit.com/v5/market/instruments-info`, `/tickers`) returned HTTP `403` (CloudFront country-block). A Bybit ticker delta can update without refreshing funding.
- **Tardis / 3-venue overlap:** Because Binance and Bybit are geo-blocked from this US host, 3-venue co-listed symbol overlap and Tardis `derivative_ticker` mappings (whether `predicted_funding_rate` is populated, whether CSV forward-filling masks funding age, and whether historical interval/cap changes are preserved) remain unverified before spend.

`nix run .#funding-probe` ([`funding.ml`](../../../subprojects/funding-dispersion/funding.ml)) exercises the §3 counterexamples, decoupled stress gates, and zero-lookahead causal outages on synthetic feeds.

| Dimension | Binance USDS-M | OKX Perp Swap | Bybit Linear Perp | Tardis Raw / `derivative_ticker` | Fields to Verify |
|---|---|---|---|---|---|
| **Predicted funding** | Lead: `r` (`@markPrice@1s`); REST `lastFundingRate` may be live | `fundingRate` current; `nextFundingRate` unsupported (`""`); exclude `settFundingRate` | `fundingRate` in V5 ticker, cycle meaning unresolved | Lead: `funding_rate` mapped; `predicted_funding_rate` may be blank | Confirm upcoming vs. next-cycle meaning; keep missing as missing; never substitute settled funding. |
| **Interval `N` & scaling** | Lead: interval rules, possible `8/N` scaling | `current_period`; `nextFundingTime - fundingTime`; track `formulaType` | `fundingIntervalHour`, `fundingCap`, `nextFundingTime` | May omit live `N`, caps, rule messages | Verify point-in-time `N`, caps, and whether `rate/N` equates 15m sensitivity across venues. |
| **Clocks & cadence** | Lead: 1s mark/funding updates | Funding channel 30–90s; `ts` data return time (~63s lag observed) | Futures ticker 100ms; `ts` generation time; delta omits unchanged fields | May forward-fill funding on unrelated changes | Separate exchange, vendor-capture, and lab-receipt clocks; never treat settlement time as publication time. |
| **Book, volume, status** | Top-5 book, 30d volume, status | Top-5 book, crosswalk, status | Top-5 book, crosswalk, status | Verify sizes, disconnects, outage flags in purchased format | Verify 3-venue crosswalk and whether raw feeds are required over normalized CSV. |

**Key uncertainties:** (1) Whether `rate/N` normalizes 15m sensitivity if venue interval-scaling rules differ; (2) whether CSV forward-filling hides true funding age; (3) scattered first-of-month samples cannot supply 30d selection volume, continuous 24h volatility, recovery history, or a past-only whole-week placebo, limiting any initial check without warm-up history to schema, clocks, and common coverage.

## 2. Proposed Receipt & Stress-Test Protocol

Require publication, capture, and laboratory receipt before a decision; measure funding age from the original publication, never an unrelated ticker update.

- **Decouple quote-age gating from funding delay:** Applying a +2s full-feed shift under a 2s quote-age cap disqualifies 100% of quotes by construction. Stress funding delays separately (+0.5s, +2s, +10s symmetric; +5s single-peer asymmetric) with unshifted quotes, then measure full-feed attrition under 2s and 1s quote caps.
- **Attrition & failure rule:** Report matched and available counts at every gate. An empty intersection is a machinery or coverage failure, never zero IC.
- **Clock validation & scope:** Flag fallback timestamps; predeclare the parity statistic for a 7-day read-only live clock-parity check. Do not request the sealed `2026-11-01` sample.

## 3. Minimal Synthetic Counterexample (Spurious 15m Rate Change)

Assume $N=8\text{h}$ on Binance and Peer; true funding pressure rises identically on both from $+8\text{ bps}$ (`12:00`) to $+16\text{ bps}$ (`12:15`). True 15m dispersion change is **$0.0\text{ bp/h}$**.

| UTC | Binance ($\text{age} \to \text{bp/h}$) | Peer ($\text{age}$, stale/FF $\to \text{bp/h}$) | Spread ($\text{bp/h}$) |
|---|---|---|---|
| `12:00` | $+8\text{ bps}$ ($1\text{s} \to +1.0$) | $+8\text{ bps}$ ($10\text{s} \to +1.0$) | $0.0$ |
| `12:15` | $+16\text{ bps}$ ($1\text{s} \to +2.0$) | $+8\text{ bps}$ ($90\text{s}$, $<120\text{s} \to +1.0$) | $+1.0$ |

Observed 15m dispersion jumps **$+1.0\text{ bp/h}$** purely from slow peer cadence or CSV forward-filling. *Interval-scaling variant:* if one venue switches $N:8\text{h}\to 4\text{h}$ without scaling its quoted rate ($+8\text{ bps}$), naive $\text{rate}/N$ jumps $+1.0\to +2.0\text{ bp/h}$ without any positioning change.

## 4. Explicit Point-in-Time Exclusion Logic

- **Sealed & warm-up guard:** End the historical sample by October 31, 2026, including all outcomes. Prohibit scattered-day estimation of 30d volume, 24h volatility, recovery history, or whole-week placebos.
- **Causal monthly roster:** Top-20 co-listed USDT linear perpetuals by then-known trailing 30d Binance volume, $\ge 14$ days listed, normal trading, and verified crosswalk. Freeze roster at decision; predefine missing-outcome handling (never rebuild from survivors).
- **Decision-time gates (UTC quarter-hours):** Require Binance and $\ge 1$ valid peer. Exclude if quote age $\ge 2\text{s}$ (stress: $\ge 1\text{s}$), funding publication age $\ge 120\text{s}$, predicted funding is missing (no final-funding substitution), or fallback clocks fail rules.
- **Causal outages & rule changes:** Exclude auctions, active suspensions, disconnects, consecutive errors, or $\ge 5\text{s}$ venue-wide quote silence; require $60\text{s}$ continuous sequenced recovery before re-entry (no lookahead outage knowledge). Isolate interval, cap, or instrument rule changes until reconciliation is verified.

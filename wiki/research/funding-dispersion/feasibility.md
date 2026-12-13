# E · Feasibility: Cross-Venue Predicted Funding Dispersion

## 1. Field Equivalence & Qualification Matrix (Unverified)

All venue and Tardis mappings below include untrusted secondary leads and require verification against official exchange docs, Tardis schemas, and raw/CSV sample fixtures.

| Dimension | Binance USDS-M | OKX Perp Swap | Bybit Linear Perp | Tardis Raw / `derivative_ticker` | Fields to Verify |
|---|---|---|---|---|---|
| **Predicted funding** | Lead: `r` (`@markPrice@1s`); REST `lastFundingRate` may be live | Lead: `fundingRate`; `nextFundingRate` may be null post-2024 | Lead: `fundingRate` (v5 `tickers`, snapshot+delta) | Lead: `funding_rate` mapped; `predicted_funding_rate` may be blank | Confirm upcoming vs next-cycle meaning; keep missing as missing; never substitute settled funding. |
| **Interval `N` & scaling** | Lead: interval rules, possible `8/N` scaling | Lead: `method` (`current_period`/`next_period`), possible `8/N` | Lead: may omit `8/N` divisor on shorter `N` | May omit live `N`, caps, rule messages | Verify point-in-time `N`, caps, and whether `rate/N` equates 15m sensitivity across venues. |
| **Clocks & cadence** | Lead: 1s mark/funding updates | Lead: 30–90s funding cadence | Lead: 60s funding cadence | Emits on any merged-channel change; may forward-fill funding | Separate exchange, vendor-capture, and lab-receipt clocks; never treat settlement time as publication time. |
| **Book, volume, status** | Top-5 book, 30d volume, status | Top-5 book, crosswalk, status | Top-5 book, crosswalk, status | Verify sizes, disconnects, outage flags in purchased format | Verify 3-venue crosswalk and whether raw feeds are required over normalized CSV. |

**Key uncertainties:** (1) Whether `rate/N` normalizes 15m sensitivity if venue interval-scaling rules differ; (2) whether CSV forward-filling hides true funding age; (3) scattered first-of-month samples cannot supply 30d selection volume, continuous 24h volatility, recovery history, or a past-only whole-week placebo (48h breaks weekday), limiting any initial check without separate warm-up history to schema, clocks, and common coverage.

## 2. Proposed Receipt & Stress-Test Protocol

The cadences, delays, caps and mappings above and below are hypotheses or test parameters. Require publication, capture and laboratory receipt before a laboratory decision. Use the original field publication for age, never the last unrelated ticker update. Vendor-clock replay is a separate diagnostic. An interval change can change economic carry even when positioning is unchanged.

- **Decouple quote-age gating from funding delay:** Applying a +2s full-feed shift under a 2s quote-age cap disqualifies 100% of quotes by construction. Stress funding delays separately (+0.5s, +2s, +10s symmetric; +5s single-peer asymmetric) with unshifted quotes, then measure full-feed attrition under 2s and 1s quote caps.
- **Attrition & failure rule:** Report matched and available counts at every gate. An empty intersection is machinery or coverage failure, never zero IC.
- **Clock validation & scope:** Flag fallback timestamps; predeclare the parity statistic for a 7-day read-only live clock-parity check. Do not request the sealed `2026-11-01` sample.

## 3. Minimal Synthetic Counterexample (Spurious 15m Rate Change)

Assume $N=8\text{h}$ on Binance and Peer; true funding pressure rises identically on both from $+8\text{ bps}$ (`12:00`) to $+16\text{ bps}$ (`12:15`). True 15m dispersion change is **$0.0\text{ bp/h}$**.

| UTC | Binance (`age` → `bp/h`) | Peer (`age`, stale/FF → `bp/h`) | Spread (`bp/h`) |
|---|---|---|---|
| `12:00` | `+8 bps` (`1s` → `+1.0`) | `+8 bps` (`10s` → `+1.0`) | `0.0` |
| `12:15` | `+16 bps` (`1s` → `+2.0`) | `+8 bps` (`90s`, `<120s` → `+1.0`) | `+1.0` |

Observed 15m dispersion jumps **`+1.0 bp/h`** purely from slow peer cadence or CSV forward-filling. *Interval-scaling variant:* if one venue switches $N:8\text{h}\to 4\text{h}$ without scaling its quoted rate (`+8 bps`), naive `rate/N` jumps `+1.0→+2.0 bp/h` without identifying any positioning change.

## 4. Explicit Point-in-Time Exclusion Logic

- **Sealed & warm-up guard:** End the historical sample by October 31, 2026, including all outcomes. Prohibit scattered-day estimation of 30d volume, 24h volatility, recovery history, or whole-week placebos.
- **Causal monthly roster:** Top-20 co-listed USDT linear perpetuals by then-known trailing 30d Binance volume, $\ge 14$ days listed, normal trading, and verified crosswalk. Freeze roster at decision; predefine missing-outcome handling (never rebuild from survivors).
- **Decision-time gates (UTC quarter-hours):** Require Binance and $\ge 1$ valid peer. Exclude if quote age $\ge 2\text{s}$ (stress: $\ge 1\text{s}$), funding publication age $\ge 120\text{s}$, predicted funding is missing (no final-funding substitution), or fallback clocks fail rules.
- **Causal outages & rule changes:** Exclude auctions, active suspensions, disconnects, consecutive errors, or $\ge 5\text{s}$ venue-wide quote silence; require $60\text{s}$ continuous sequenced recovery before re-entry (no lookahead outage knowledge). Log and isolate interval, cap, or instrument rule changes until deterministic reconciliation is verified.

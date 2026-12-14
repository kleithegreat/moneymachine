# A · Release/Quote Clock Eligibility, PIT Timeline, and Feasibility

## Calendar Inventory & Uncertainty

- **2023–2025 BLS calendar census (`08:30` Eastern):** The BLS [archive](https://www.bls.gov/bls/news-release/empsit.htm) and calendars for [2023](https://www.bls.gov/schedule/2023/), [2024](https://www.bls.gov/schedule/2024/), and [2025](https://www.bls.gov/schedule/2025/) yield `12 + 12 + 11 = 35` announcement dates (~`0.22`/week). In 2025, [BLS](https://www.bls.gov/bls/2025-lapse-revised-release-dates.htm) rescheduled Oct 3 to Nov 20 and Dec 5 to Dec 16, canceled Nov 7, and omitted October household data (requiring consecutive reference months drops Dec 16 to 34). Use the prior *first-published* rate rather than revised prior-month figures (compare [Nov 20](https://www.bls.gov/news.release/archives/empsit_11202025.htm) vs. [Dec 16](https://www.bls.gov/news.release/archives/empsit_12162025.htm) and [Jan 2024](https://www.bls.gov/news.release/archives/empsit_01052024.htm)); the [April 2025 correction](https://www.bls.gov/bls/errata/cps-corrections-april-2025.htm) shows why static archives alone cannot prove exact `08:45` bytes. **Zero receipt-certified pairs** exist yet; defer a standalone monthly study until prospective receipt capture is running.
- **Date-only archives are insufficient:** ALFRED and Philadelphia Fed real-time vintages cannot establish `< 08:45` ET availability for releases, Table B-1, response rates, or errata.
- **Unverified coverage & pricing:** `ZT` quote coverage is uninventoried, and no timestamped consensus vendor is confirmed (estimated `$1,000–3,000` unquoted). Initial-to-final revision persistence does not establish predictable second vintages or intraday drift.

## Release / Quote Clock Eligibility Matrix (New York Time)

| Element | Eligible Window | Lock / Freshness Rule | Disqualifying / Handling Rule |
| :--- | :--- | :--- | :--- |
| Consensus | `< 08:30:00` | Frozen with pre-release receipt timestamp | Date-only stamp or post-08:30 edit |
| 5/20/60d momentum | Prior closes | Locked before release day | Same-day intraday data |
| BLS release, Table B-1, response rates, notes | `08:30:00`–`< 08:45:00` | Receipt-certified `< 08:45:00` | No receipt proof or arrival $\ge \text{08:45:00}$ |
| Initial `ZT` reaction | `08:29:00`–`< 08:45:00` | Ends strictly before lock; fresh mid quotes | Includes $\ge \text{08:45:00}$ target start quote |
| Target entry `t0` (`ZT`) | $\ge \text{08:45:00}$ | First fresh quote at/after lock within delay cap | Backfilled into features; exceeds cap |
| Target exit `t1` (`ZT`) | $\le \text{15:00:00}$ | Last fresh quote within tolerance; pre-frozen roll, conversion, DV01, sign (higher price $=$ lower yield) | Missing or stale past tolerance |
| Exclusions & 10:00 ET releases | Known $< \text{08:45:00}$ | Primary exclusions limited to pre-lock info | Post-lock emergency news (sensitivity only) |
| BLS errata / corrections | $\ge \text{08:45:00}$ | Ineligible for point-in-time (PIT) features | Overwriting lock snapshot; sensitivity only |

## Synthetic PIT Timeline and Falsification Check

*Synthetic illustration (`nix run .#payroll-probe -- --test`, pre-`2026-11-01`, no real data):*
- **08:20:00:** Consensus snapshot frozen and receipt-stamped.
- **08:29:00–08:44:58:** Reaction window closes strictly `< 08:45:00`; last pre-lock fresh quote at `08:44:58`.
- **08:30:02:** BLS release, Table B-1, and notes receipt-logged; features lock at **08:45:00**.
- **08:45:04 (late entry quote):** No `08:45:00` quote; first fresh quote at `08:45:04` sets `t0` (never backfilled into reaction).
- **09:12:00 (correction):** BLS posts a Table B-1 erratum; PIT regression retains `08:30:02` locked values (erratum logged for sensitivity only).
- **10:00:00:** Scheduled macro release flagged pre-lock for sensitivity check.
- **14:59:59:** Last eligible fresh quote sets `t1` for DV01-normalized yield drift (a `15:00:03` quote cannot fill a gap).

**PIT Regression Falsification Checks:**
1. **Post-lock masking:** Masking or perturbing all $\ge \text{08:45:00}$ fields (`09:12:00` erratum, `08:45:04` quote) must yield bit-identical forecasts; any delta proves lookahead.
2. **Boundary audit:** Assert $\max(\text{feature\_quote\_ts}) < \text{08:45:00} \le t_{0,\text{ts}}$ on every release.
3. **Past-only placebo:** Resample earlier revision features (holding reaction/momentum fixed) and test matched non-release Fridays; positive placebo IC ($p < .10$) flags leakage or misspecification.

## What to Request Before Purchase

Request coverage reports and a small matched sample—not full history—prior to `2026-11-01`:
1. **CME DataMine (`ZT`):** Coverage report plus a multi-day `08:25–15:05` ET sample checking timestamp source, `08:45`/`15:00` quote gaps, roll rules, delivery conversion/DV01 fields, and licensing.
2. **Consensus vendor:** Confirmed vendor, pricing, pre-08:30 snapshot timestamp spec, and 3–5 release-day samples.
3. **BLS receipt inventory:** Proof of `< 08:45:00` ET availability for archived releases, Table B-1, response-rate publication times, and errata timestamps.
4. **Pre-lock calendar:** Pre-lock dates for 10:00 ET releases, FOMC overlaps, benchmarks, and schedule disruptions.
